# tools/mux/model - the model of the terminal multiplexer (`l2 mux`, tools/mux/main.sl):
# sessions of windows of panes, each a program on a pseudo-terminal
#
#   ev_new mux_new let m:Mux in
#       m "work" "/tmp" 23 80 mux_session_new let s:MuxSession in
#           s "" "" -1 mux_window_new let w:MuxWindow in      # a shell
#               w w.active@ MUX_COLUMNS -1 0 "top" "" mux_pane_split drop
#           end
#       end
#       ... m mux_pump
#       m mux_free
#   end
#
# The parts: tools/mux/layout.sl has the tree of a window's panes, tools/mux/keys.sl
# the keys, this file the things there are and their options, tools/mux/draw.sl a
# client's screen (what it shows of them, written as the difference to what
# it showed before), tools/mux/copy.sl the copy mode, tools/mux/commands.sl the commands and
# the keys bound to them, tools/mux/server.sl the server and its clients.
#
# The screens of all panes (stdlib/tui/vt.sl) share one pool of styles, so that
# a cell is the same number in a pane and on a client's screen.
#
# A Mux without a loop (0) starts no programs: what would be written to one
# is kept in the pane's `out`, and vt_feed gives it output.  The tests of
# layouts, keys and commands are made that way.

import stdlib.sl
import hma.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import lang/enum.sl
import lang/quot.sl
import core/linux.sl
import fs.sl
import time.sl
import tz.sl
import process.sl
import pty.sl
import poll.sl
import evloop.sl
import errno.sl
import encoding.sl
import tui/vt.sl
import ./layout.sl
import ./keys.sl
import lang/short_circuit.sl
import lang/is.sl

const MUX_READ 65536            # bytes read of a pane before others have their turn
const MUX_OUT_MAX 16777216      # bytes waiting for a program that does not read
const MUX_CLIP_MAX 1000000     # a longer text is not for the terminals' clipboards
const MUX_ENDING_MS 2000        # a closed pane's programs have so long to end

# ---------------------------------------------------------------------------
#  What there is
# ---------------------------------------------------------------------------

struct Mux
    field pool VtPool*
    field loop ptr
    field sessions List(MuxSession) # dyn_arrs of the addresses
    field panes List(MuxPane)
    field ending ptr            # closed panes' processes: session, foreground group, when
    field buf ptr               # MUX_READ bytes
    field next_session i64
    field next_window i64
    field next_pane i64
    field changes i64           # goes up when all have to be drawn anew
    field uses i64              # goes up with each pane or window that is chosen
    field now i64               # monotonic nanoseconds, when the loop woke up
    field options ptr           # MuxOption each
    field tables ptr            # the key bindings (tools/mux/commands.sl)
    field buffers ptr           # texts copied, the last first: address, length, ...
    field find str              # what a copy mode searched for last
    field config str            # the file of settings, "": none
    field config_said str       # what was wrong in it, for the first who looks
    field jobs List(MuxJob)     # the status line's #(commands): MuxJob each
    field socket str            # what panes get as L2MUX
    field host str
    field host_fg i64           # the terminals' own colours, for programs that ask
    field host_bg i64
    field clients List(MuxClient) # (tools/mux/draw.sl)
    field hooks i64             # the MuxEvents somebody wants to know of, a bit each
    field on_event ptr(... -> ...)     # told of them: what mux_event takes
    field parts List(MuxPart)   # texts for formats, by name (mux_part_set): MuxPart each
    field stop bool
    field undo ptr              # a dyn_arr of MuxUndo that changes are noted in, 0: none
    field told ptr              # a strbuf: what was told without being asked
    field scripts List(MuxScript)
    field on_script ptr(... -> ...)    # reads a file in L2: [k:MuxCall, path:str] -> [], 0: nobody
end

# A script that runs beside the server (tools/mux/scripts.sl), and a call it was given.
enum MuxRun compiling waits running ready over end

struct MuxScript
    field m Mux*
    field id i64
    field path str
    field exe str
    field kept Fd               # holds the program's folder in the cache
    field last bool             # it runs the one that worked last (EXE.last)
    field state MuxRun
    field pid Pid
    field child ptr             # watches the process
    field fd Fd                 # the socket
    field watch ptr
    field said_fd Fd            # what it prints: a pipe
    field said_watch ptr
    field in ptr                # strbufs
    field out ptr
    field full bool             # `out` waits for room
    field said ptr              # printed, and nobody told yet
    field note str              # what is said along with the answer
    field until i64             # when it is ended if nothing comes, 0: never
    field look i64              # when its memory is measured
    field began i64
    field calls List(MuxScriptCall) # MuxScriptCalls it has not answered, the first runs
    field wait MuxWait*         # who asked for it to be read
    field undo List(MuxUndo)    # MuxUndos
    field hooks ptr             # a dyn_arr: MuxEvent, quotation, ...
    field late bool             # events were lost, and that was said
    field stays bool
    field once bool             # `l2 CODE`: its files go when it has run
    field again bool            # it was started again after a crash
    field deep i64              # files that read files
    field busy i64              # in use: not to be freed
    field why str               # why the server ended it
end

struct MuxScriptCall
    field id i64
    field client i64
    field wait MuxWait*
    field failed bool           # it said an error
    field session i64           # what it is about: numbers
    field window i64
    field pane i64
    field deep i64
end

# What happens, for scripts (mux_event_names has their names).
enum MuxEvent
    session_created session_closed session_renamed window_created window_closed window_renamed window_selected
    pane_created pane_closed pane_selected client_attached client_detached client_resized activity bell copied
end

struct MuxPart
    field name str
    field text str
    field owner i64
end

# A command of the shell in the status line.
struct MuxJob
    field m Mux*
    field line str
    field said str              # the last line of what it wrote
    field since i64             # when it was started last, 0: never
    field pid Pid               # 0: it does not run
    field out Fd                # a file in memory
    field watch ptr
end

struct MuxSession
    field m Mux*
    field id i64
    field name str
    field windows List(MuxWindow) # in the order of their numbers
    field cur ptr               # the MuxWindow shown
    field last ptr              # and the one before, or 0
    field created i64           # seconds since 1970
    field used i64
    field cwd str
    field env str               # NAME=value, each ended by a 0
    field own ptr               # its options that are not as for all: MuxOption each, or 0
end

struct MuxWindow
    field s MuxSession*
    field id i64
    field index i64
    field name str
    field auto bool             # the name follows the program
    field root MuxNode*
    field panes List(MuxPane)   # in the order of their numbers
    field active ptr            # MuxPane
    field last ptr
    field zoom bool             # the active one has the window for itself
    field rows i64
    field cols i64
    field layout i64            # the one next-layout chose last, -1
    field changes i64
    field used i64
    field bell bool
    field activity bool
    field together bool         # what is typed goes to all panes
    field own ptr               # its options that are not as for all, or 0
end

struct MuxPane
    field w MuxWindow*
    field id i64
    field vt VT*
    field pid Pid
    field fd Fd                 # -1: closed
    field watch ptr             # evloop's
    field child ptr
    field out ptr               # a strbuf: bytes the program has not read yet
    field sent i64              # and how many of them it has
    field row i64
    field col i64
    field rows i64
    field cols i64
    field shown bool            # 0: another one is zoomed
    field command str
    field cwd str
    field used i64
    field over bool             # the program has ended
    field code i64
    field lacks Err             # why it could not be started, 0
    field copy ptr              # the copy mode's state (tools/mux/copy.sl), or 0
    field told i64              # when an event told of its output last
    field bells i64             # those of the screen that were told of
    field clips i64
    field fed i64               # when its program wrote last
    field held_since i64        # synchronized output holds the picture since then, 0
    field program str           # the name of what runs in it
    field looked i64            # when that was asked for
    field title str
end

# A pane's copy mode (tools/mux/copy.sl).
enum MuxSelection none cells words lines end

struct MuxCopy
    field top i64               # the number of the line at the top
    field line i64              # the cursor's
    field col i64
    field want i64              # the column up and down keep to
    field wheel bool            # started by the mouse: the end of the way down ends it
    field cols i64              # the pane's width when it was looked at last,
    field below i64             # and how far the cursor and the top were from the end
    field top_below i64
    # what is selected: from there to the cursor
    field sel MuxSelection
    field sel_line i64
    field sel_col i64
    field square bool           # as a rectangle
    field mouse bool            # with the mouse
    field mark_line i64         # set-mark's place, -1: none
    field mark_col i64
    # searching
    field find str
    field find_up bool
    field from_line i64         # where a search that is being typed began, -1: none is
    field from_col i64
    field jump i64              # the character f and t went to
    field jump_up bool
    field jump_before bool
    field count i64             # typed before a command
    field hidden bool           # its place is not shown
    field cells ptr             # room for a line that goes over several rows,
    field places ptr            # and where each cell is: line * 65536 + column
    field hits ptr              # a byte for each cell of the view: found there
end

# How a prompt is answered: with Enter, with one key, or it runs its command
# for all that is typed.
enum MuxPrompt plain one running end

enum MuxOver nothing message prompt confirm tree numbers help menu end

# Somebody who looks: a terminal of some size and what it shows.
struct MuxClient
    field m Mux*
    field id i64
    field s MuxSession*         # 0: none (any more)
    field before ptr            # the session before it
    field name str              # its terminal
    field rows i64
    field cols i64
    field colors i64            # 16777216, 256, 16 or 0
    field used i64
    field left str              # why it is to go, "": it stays
    # what it shows: cells of the pool
    field front ptr             # as the terminal has them
    field back ptr              # as they should be
    field seen i64              # m.changes, and the window's, when drawn last
    field seen_window i64
    field window ptr
    field drawn i64             # when that was
    field typed i64             # when a key came that no picture has followed yet, 0
    field at_once bool          # the key itself changed what is to be seen
    field burst i64             # since when pictures are counted, how many they
    field burst_n i64           # were and of how many bytes (mux_picture)
    field burst_bytes i64
    field all bool              # nothing is known of the terminal: draw everything
    field out ptr               # a strbuf: bytes for the terminal
    field attr i64              # as the terminal is set now (-1: unknown)
    field link i64
    field row i64               # its cursor, -1: unknown
    field col i64
    field shown i64
    field shape i64
    field mouse i64
    field title str
    field top i64               # what of a window larger than the screen is seen
    field side i64
    # keys
    field in ptr                # a strbuf: bytes that are no whole key yet
    field in_since i64
    field held i64              # until when they wait for a script at most, 0: they do not
    field table i64             # 0: the panes', 1: after the prefix
    field repeat_until i64
    field paste bool
    # the mouse
    field drag i64              # 0, or what is dragged
    field drag_node ptr
    field drag_kid i64
    field button i64
    field clicks i64
    field clicked i64
    field click_row i64
    field click_col i64
    field drag_row i64          # where the mouse is in the pane it was pressed in
    field drag_col i64
    field select_until i64      # when a selection made with it goes on or ends
    # its terminal (tools/mux/loop.sl)
    field tty Fd                # -1: none
    field sent i64              # the bytes of `out` that it has taken
    field watch ptr
    field full bool             # it takes no more just now
    field sleep bool            # to be given back for a while (suspend-client)
    field was i64 8             # its settings before: a termios
    # what lies over it
    field over MuxOver
    field text str              # the message, the question
    field until i64
    field command str           # what the prompt's answer is put into
    field kind MuxPrompt
    field input ptr             # tui.sl's
    field list ptr              # the tree's lines, or a menu's: name, key, command, ...
    field menu_row i64          # where a menu is, -1: in the middle
    field menu_col i64
    field tabs ptr              # where the status line has windows: id, from, to, ...
    field at i64
    field scroll i64
    field data ptr              # its owner's (tools/mux/server.sl)
end

# ---------------------------------------------------------------------------
#  Options
# ---------------------------------------------------------------------------

enum MuxOpt
    prefix base_index pane_base_index history_limit mouse escape_time repeat_time
    status status_position status_interval status_style status_left status_right
    status_left_length status_right_length status_justify
    window_status_format window_status_current_format
    window_status_style window_status_current_style window_status_bell_style window_status_activity_style
    window_status_separator
    pane_border_style pane_active_border_style message_style mode_style copy_mode_match_style
    mode_keys default_command default_shell default_terminal
    renumber_windows automatic_rename allow_rename display_time display_panes_time
    set_clipboard remain_on_exit main_pane_width main_pane_height
    set_titles set_titles_string monitor_activity visual_bell focus_events exit_empty detach_on_destroy update_environment
    word_separators buffer_limit copy_command
end

enum MuxKind number flag text key choice end

struct MuxOption
    field kind MuxKind
    field value i64
    field text str              # its own copy; of a choice the names it has
    field low i64
    field high i64
    field which MuxOpt          # (in a list of `own`)
end

[*, m:Mux | o:MuxOpt] -> [* | option:MuxOption]
inline word mux_option MuxOption.size * swap Mux.options@ + as MuxOption end

# A number, a flag, a key, or the number of a choice.
[*, m:Mux | o:MuxOpt] -> [* | n:int]
inline word mux_number mux_option MuxOption.value@ end

[*, m:Mux | o:MuxOpt] -> [* | s:str]
inline word mux_text mux_option MuxOption.text@ end

# An option has a value for all, and a session or a window may have its own
# (`set` without -g).  These look there first; for a client its session.

# The one of such a list, or 0.
[*, own:ptr | o:MuxOpt] -> [* | option:MuxOption]
word __own_option
    let own o in
        own if own da_len for i in own i da_get let q:MuxOption in q.which@ o == if q ret end end end end
        0 as MuxOption
    end
end

[*, s:MuxSession | o:MuxOpt] -> [* | option:MuxOption]
word mux_s_option let s:MuxSession o in s.own@ o __own_option let q:MuxOption in q if q else s.m@ o mux_option end end end end

[*, w:MuxWindow | o:MuxOpt] -> [* | option:MuxOption]
word mux_w_option let w:MuxWindow o in w.own@ o __own_option let q:MuxOption in q if q else w mux_mux o mux_option end end end end

[*, c:MuxClient | o:MuxOpt] -> [* | option:MuxOption]
word mux_c_option let c_:MuxClient o in c_.s@ if c_.s@ o mux_s_option else c_.m@ o mux_option end end end

[*, MuxSession | MuxOpt] -> [* | int]
inline word mux_s_number mux_s_option MuxOption.value@ end
[*, MuxSession | MuxOpt] -> [*, ptr | int]
inline word mux_s_text mux_s_option MuxOption.text@ end
[*, MuxWindow | MuxOpt] -> [* | int]
inline word mux_w_number mux_w_option MuxOption.value@ end
[*, MuxWindow | MuxOpt] -> [*, ptr | int]
inline word mux_w_text mux_w_option MuxOption.text@ end
[*, MuxClient | MuxOpt] -> [* | int]
inline word mux_c_number mux_c_option MuxOption.value@ end
[*, MuxClient | MuxOpt] -> [*, ptr | int]
inline word mux_c_text mux_c_option MuxOption.text@ end

enum MuxScope all session window end

# Who may have its own value.
[* | o:MuxOpt] -> [* | scope:MuxScope]
word mux_opt_scope
    match
        [MuxOpt.escape_time | MuxOpt.set_clipboard | MuxOpt.exit_empty | MuxOpt.buffer_limit | MuxOpt.default_terminal | MuxOpt.focus_events | MuxOpt.copy_command] => MuxScope.all
        [MuxOpt.mode_keys | MuxOpt.mode_style | MuxOpt.copy_mode_match_style | MuxOpt.pane_base_index | MuxOpt.pane_border_style | MuxOpt.pane_active_border_style] => MuxScope.window
        [MuxOpt.window_status_format | MuxOpt.window_status_current_format | MuxOpt.window_status_style | MuxOpt.window_status_current_style] => MuxScope.window
        [MuxOpt.window_status_bell_style | MuxOpt.window_status_activity_style | MuxOpt.window_status_separator] => MuxScope.window
        [MuxOpt.automatic_rename | MuxOpt.allow_rename | MuxOpt.remain_on_exit | MuxOpt.main_pane_width | MuxOpt.main_pane_height | MuxOpt.monitor_activity] => MuxScope.window
        [_] => MuxScope.session
    end
end

# A value of its own in the field `own` at that address; option: how it is
# now.
[*, list:ptr, option:MuxOption, o:MuxOpt | text:str] -> [* | ok:bool]
word mux_own_set
    let list from:MuxOption o text:str in
        list @ o __own_option let q:MuxOption in
            q if q text __option_put ret end
            MuxOption.size halloc as MuxOption q!
            q from MuxOption.size memcpy 2drop
            from.text@ str_copy q.text! o q.which!
            q text __option_put not if q __option_free 0 ret end
            list @ 0 == if list 8 da_new ! end
            list list @ q da_push !
        end
        1
    end
end

# As for all again.
[*, list:ptr | o:MuxOpt] -> [*]
word mux_own_drop
    let list o in
        list @ o __own_option let q:MuxOption in
            q if list @ dup q da_find da_remove drop list swap ! q __option_free end
        end
    end
end

[* | q:MuxOption] -> [*]
word __option_free let q:MuxOption in q MuxOption.text.addr __str_done q hfree end end

[* | list:ptr] -> [*]
word __own_free
    let list in
        list @ if list @ da_len for i in list @ i da_get as MuxOption __option_free end list @ da_free list 0 ! end
    end
end

# As tmux writes it (a new string).
[* | o:MuxOpt] -> [* | s:str]
word mux_opt_name MuxOpt.name "_" "-" replace end

# The option of that name, or of the only one that starts so; -1 for none.
[* | name:str] -> [* | o:MuxOpt]
word mux_opt_named
    let name:str in
        -1 let found in
            MuxOpt.count for i in
                i as MuxOpt mux_opt_name let s n in
                    s n name streq s n name starts_with? s n str_free let same starts in
                        same if i as MuxOpt ret end
                        starts name.len 2 > and if found -1 == if i else -2 end found! end
                    end
                end
            end
            found 0 max found 0 < if drop -1 end as MuxOpt
        end
    end
end

[*, m:Mux, o:MuxOpt, value:int, low:int | high:int] -> [*]
word __opt_number
    let m:Mux o value low high in
        m o mux_option let p:MuxOption in MuxKind.number p.kind! value p.value! low p.low! high p.high! end
    end
end

[*, m:Mux, o:MuxOpt | on:bool] -> [*]
word __opt_flag let m:Mux o on in m o mux_option let p:MuxOption in MuxKind.flag p.kind! on p.value! end end end

[*, m:Mux, o:MuxOpt | s:str] -> [*]
word __opt_text let m:Mux o s:str in m o mux_option let p:MuxOption in MuxKind.text p.kind! s str_copy p.text! end end end

[*, m:Mux, o:MuxOpt, names:str | value:int] -> [*]
word __opt_choice
    let m:Mux o names:str value in m o mux_option let p:MuxOption in MuxKind.choice p.kind! names str_copy p.text! value p.value! end end
end

[* | m:Mux] -> [*]
word __mux_defaults
    let m:Mux in
        m MuxOpt.prefix mux_option let p:MuxOption in MuxKind.key p.kind! "C-b" mux_key_parse p.value! end
        m MuxOpt.base_index 0 0 100000 __opt_number
        m MuxOpt.pane_base_index 0 0 100000 __opt_number
        m MuxOpt.history_limit 2000 0 100000000 __opt_number
        m MuxOpt.mouse 1 __opt_flag
        m MuxOpt.escape_time 25 0 10000 __opt_number
        m MuxOpt.repeat_time 500 0 10000 __opt_number
        m MuxOpt.status 1 __opt_flag
        m MuxOpt.status_position "bottom top" 0 __opt_choice
        m MuxOpt.status_interval 15 0 86400 __opt_number
        m MuxOpt.status_style "fg=black,bg=green" __opt_text
        m MuxOpt.status_left "[#S] " __opt_text
        m MuxOpt.status_right " \"#{=21:pane_title}\" %H:%M %d-%b-%y" __opt_text
        m MuxOpt.status_left_length 20 0 1000 __opt_number
        m MuxOpt.status_right_length 40 0 1000 __opt_number
        m MuxOpt.status_justify "left centre right" 0 __opt_choice
        m MuxOpt.window_status_format "#I:#W#F" __opt_text
        m MuxOpt.window_status_current_format "#I:#W#F" __opt_text
        m MuxOpt.window_status_style "" __opt_text
        m MuxOpt.window_status_current_style "" __opt_text
        m MuxOpt.window_status_bell_style "reverse" __opt_text
        m MuxOpt.window_status_activity_style "reverse" __opt_text
        m MuxOpt.window_status_separator " " __opt_text
        m MuxOpt.pane_border_style "" __opt_text
        m MuxOpt.pane_active_border_style "fg=green" __opt_text
        m MuxOpt.message_style "fg=black,bg=yellow" __opt_text
        m MuxOpt.mode_style "fg=black,bg=yellow" __opt_text
        m MuxOpt.copy_mode_match_style "fg=black,bg=cyan" __opt_text
        m MuxOpt.mode_keys "emacs vi" __opt_editor __opt_choice
        m MuxOpt.default_command "" __opt_text
        "SHELL" getenv let s:str given in
            given s.len 0 > and not if "/bin/sh" s! end
            m MuxOpt.default_shell s __opt_text
        end
        m MuxOpt.default_terminal "xterm-256color" __opt_text
        m MuxOpt.renumber_windows 0 __opt_flag
        m MuxOpt.automatic_rename 1 __opt_flag
        m MuxOpt.allow_rename 0 __opt_flag
        m MuxOpt.display_time 750 0 1000000 __opt_number
        m MuxOpt.display_panes_time 1000 0 1000000 __opt_number
        m MuxOpt.set_clipboard "off on external" 2 __opt_choice
        m MuxOpt.remain_on_exit 0 __opt_flag
        m MuxOpt.main_pane_width 80 1 10000 __opt_number
        m MuxOpt.main_pane_height 24 1 10000 __opt_number
        m MuxOpt.set_titles 0 __opt_flag
        m MuxOpt.set_titles_string "#S:#I:#W - \"#T\"" __opt_text
        m MuxOpt.monitor_activity 0 __opt_flag
        m MuxOpt.visual_bell 0 __opt_flag
        m MuxOpt.detach_on_destroy 1 __opt_flag
        m MuxOpt.update_environment "DISPLAY WAYLAND_DISPLAY SSH_AUTH_SOCK SSH_CONNECTION SSH_TTY XAUTHORITY" __opt_text
        m MuxOpt.focus_events 1 __opt_flag
        m MuxOpt.exit_empty 1 __opt_flag
        m MuxOpt.word_separators "!\"#$%&'()*+,-./:;<=>?@[\\]^`{|}~" __opt_text
        m MuxOpt.copy_command "" __opt_text
        m MuxOpt.buffer_limit 50 1 10000 __opt_number
    end
end

# Whether the user's editor has vi's keys, by its name.
[*] -> [* | vi:bool]
word __opt_editor
    "VISUAL" getenv let s:str given in given if s "vi" contains? s "lev" contains? or if 1 ret end end end
    "EDITOR" getenv let s:str given in given and-if s "vi" contains? s "lev" contains? or end end
end

# Its value as `set` takes it (a new string).
[*, m:Mux | o:MuxOpt] -> [* | s:str]
word mux_option_text mux_option mux_option_said end

[* | p:MuxOption] -> [* | s:str]
word mux_option_said
    let p:MuxOption in
        p.kind@ match
            [MuxKind.number] => p.value@ int>str str_copy
            [MuxKind.flag] => p.value@ if "on" else "off" end str_copy
            [MuxKind.text] => p.text@ str_copy
            [MuxKind.key] => p.value@ mux_key_name
            [_] => p.text@ split_ws let l in l p.value@ strlist_get str_copy l strlist_free end
        end
    end
end

[*] -> [* | s:str]
word mux_event_names
    "session-created session-closed session-renamed window-created window-closed window-renamed window-selected pane-created pane-closed pane-selected client-attached client-detached client-resized activity bell copied"
end

# Something happened to these (0: to none), told if anybody wants to know.
[*, m:Mux, what:MuxEvent, s:MuxSession, w:MuxWindow, p:MuxPane | text:str] -> [*]
word mux_event
    let m:Mux what s:MuxSession w:MuxWindow p:MuxPane text:str in
        m.hooks@ what as int shr 1 band if m what s w p text m.on_event@ call end
    end
end

# 0 for none of that name.
[*, m:Mux | name:str] -> [* | q:MuxPart]
word mux_part
    let m:Mux name:str in
        m.parts@ da_len for i in m.parts@ i da_get let q:MuxPart in q.name@ name streq if q ret end end end
        0 as MuxPart
    end
end

# #{name} is this text in every format, with its #[styles].
[*, m:Mux, name:str, text:str | owner:int] -> [*]
word mux_part_set
    let m:Mux name:str text:str owner in
        m name mux_part let q:MuxPart in
            q if
                owner q.owner!
                q.text@ text streq if ret end
                q MuxPart.text.addr text mux_reset_str
            else
                MuxPart.size halloc as MuxPart q!
                name str_copy q.name! text str_copy q.text! owner q.owner!
                m.parts@ q da_push m.parts!
            end
        end
        m mux_changed
    end
end

# All those of one owner, -1: all.
[*, m:Mux | owner:int] -> [*]
word mux_parts_drop
    let m:Mux owner in
        0 let i in
            while i m.parts@ da_len < do
                m.parts@ i da_get let q:MuxPart in
                    owner 0 < q.owner@ owner == or if q.name@ str_free q.text@ str_free q hfree m.parts@ i da_remove drop m.parts! else 1 i+! end
                end
            end
        end
    end
end

[*, w:MuxWindow | name:str] -> [*]
word mux_window_rename
    let w:MuxWindow name:str in
        w MuxWindow.name.addr name mux_reset_str
        w mux_mux let m:Mux in m mux_changed m MuxEvent.window_renamed w.s@ w w.active@ as MuxPane name mux_event end
    end
end

# What a script changed, for the time when it is taken back (mux_undo_all).
struct MuxUndo
    field option i64            # a MuxOpt, -1: a key
    field table str             # the key's
    field key i64
    field had bool              # it was bound before
    field repeat bool
    field before str            # the value, or the command
    field after str             # what the script put there ("" for a key: nothing)
end

# Notes a change while there is a list for it.  Of several to the same thing
# the list keeps how it was before the first.
[*, m:Mux, option:int, table:str, key:int, had:bool, repeat:bool, before:str | after:str] -> [*]
word mux_note
    let m:Mux option table:str key had repeat before:str after:str in
        m.undo@ let l in
            l 0 == if ret end
            l da_len for i in
                l i da_get let u:MuxUndo in
                    u.option@ option == u.key@ key == and if u.table@ table streq if u MuxUndo.after.addr after mux_reset_str ret end end
                end
            end
            MuxUndo.size halloc as MuxUndo let u:MuxUndo in
                option u.option! table str_copy u.table! key u.key! had u.had! repeat u.repeat! before str_copy u.before! after str_copy u.after!
                l u da_push m.undo!
            end
        end
    end
end

# (frees `before`)
[*, m:Mux, o:MuxOpt | before:str] -> [*]
word __note_option
    let m:Mux o before:str in
        m o mux_option mux_option_said let after:str in m o as int "" 0 1 0 before after mux_note after str_free end
        before str_free
    end
end

# As it was when nobody had changed it.
[*, m:Mux | o:MuxOpt] -> [*]
word mux_option_default
    "" let m:Mux o before:str in
        # (all of them made once more, and this one taken)
        m.options@ MuxOpt.count MuxOption.size * halloc let old new in
            new MuxOpt.count MuxOption.size * memzero
            new m.options! m __mux_defaults old m.options!
            m o mux_option let p:MuxOption in
                m o mux_option mux_option_said before!
                new MuxOption.size o as int * + as MuxOption let q:MuxOption in
                    q.value@ p.value!
                    q.text@ p.text@ q.text! p.text!
                end
            end
            MuxOpt.count for i in new MuxOption.size i * + as MuxOption MuxOption.text.addr __str_done end
            new hfree
        end
        m o before __note_option
        m mux_changed
    end
end

# Another value; 0 for one the option cannot have.
[*, m:Mux, o:MuxOpt | text:str] -> [* | ok:bool]
word mux_option_set
    let m:Mux o text:str in
        m o mux_option mux_option_said let before:str in
            m o mux_option text __option_put not if before str_free 0 ret end
            m o before __note_option
        end
        m mux_changed
        1
    end
end

[*, p:MuxOption | text:str] -> [* | ok:bool]
word __option_put
    let p:MuxOption text:str in
        p.kind@ match
            [MuxKind.number] =>
                text parse_int let n ok in ok n p.low@ >= and n p.high@ <= and not if 0 ret end n p.value! end
            [MuxKind.flag] =>
                text match
                    ["on" | "yes" | "1"] => 1 p.value!
                    ["off" | "no" | "0"] => 0 p.value!
                    [""] => p.value@ not p.value!
                    [_] => 0 ret
                end
            [MuxKind.text] => p.text.addr text mux_reset_str
            [MuxKind.key] => text mux_key_parse let k in k 0 == if 0 ret end k p.value! end
            [_] =>
                p.text@ split_ws let l in
                    l text strlist_index_of let i in l strlist_free i 0 < if 0 ret end i p.value! end
                end
        end
        1
    end
end

# ---------------------------------------------------------------------------
#  Small things
# ---------------------------------------------------------------------------

# Everything has to be drawn anew (names, places, the status line).
[* | m:Mux] -> [*]
word mux_changed let m:Mux in 1 m.changes+! end end

# The next number for what was used last.
[* | m:Mux] -> [* | n:int]
word mux_use let m:Mux in m.uses@ 1 + dup m.uses! end end

[* | w:MuxWindow] -> [* | m:Mux]
inline word mux_mux MuxWindow.s@ MuxSession.m@ end

# Another string (a copy) in a field that owns its own.
[*, p:ptr | s:str] -> [*]
word mux_reset_str
    let p s:str in
        s str_copy let new:str in
            p @ if p @ p 8 + @ str_free end
            p new str!
        end
    end
end

# The string of a field freed.
[* | p:ptr] -> [*]
word __str_done let p in p @ if p @ p 8 + @ str_free p 0 ! p 8 + 0 ! end end end

# The string without its control characters (it is freed; a new one).
[* | s:str] -> [* | s:str]
word mux_clean_line
    let s:str in
        s mux_clean_name s str_free
    end
end

# A name for a session or a window: without control characters, and without
# the ones targets are written with when it is a session's (a new string).
[* | s:str] -> [* | s:str]
word mux_clean_name
    let s:str in
        s.len 200 min 16 max strbuf_new let sb in
            0 let i in
                while i s.len 200 min < do
                    s.ptr i + s.len i - utf8_decode let cp used in
                        cp 32 >= cp 127 < and cp 0xa0 >= or if sb cp strbuf_append_utf8 sb! end
                        used i+!
                    end
                end
            end
            sb strbuf_detach
        end
    end
end

# ---------------------------------------------------------------------------
#  Processes
# ---------------------------------------------------------------------------

const __TIOCGPGRP 21519
const __FIONREAD 21531

# What /proc says of a process: its state's letter, group and session.
[* | pid:Pid] -> [*, state:int, group:int, session:int | ok:bool]
word mux_stat
    let pid in
        "/proc/" pid as int int>str str_cat 2dup "/stat" str_cat 2swap str_free let path:str in
            512 halloc let buf in
                defer buf hfree path str_free end
                path buf 511 file_read_into ignore let n in
                    n 0 <= if 0 0 0 0 ret end
                    # (the name may hold anything: the last `)` ends it)
                    buf n ")" last_index_of let at in
                        at 0 < if 0 0 0 0 ret end
                        buf at + 1 + n at - 1 - split_ws let l in
                            defer l strlist_free end
                            l strlist_len 4 < if 0 0 0 0 ret end
                            l 0 strlist_get drop u8@
                            l 2 strlist_get parse_int drop
                            l 3 strlist_get parse_int drop
                            1
                        end
                    end
                end
            end
        end
    end
end

# Whether the process ignores SIGHUP (it was started with nohup).
[* | pid:Pid] -> [* | bool]
word __hup_ignored?
    let pid in
        "/proc/" pid as int int>str str_cat 2dup "/status" str_cat 2swap str_free let path:str in
            path file_read let text:str err in
                path str_free
                text "SigIgn:" index_of let at in
                    0 err 0 == at 0 >= and if drop text.ptr at + 7 + text.len at - 7 - 17 min trim parse_hex drop 1 band end
                    text str_free
                end
            end
        end
    end
end

# The processes of a session (setsid), but for those that ended.
[* | sid:int] -> [* | list:ptr]
word mux_session_pids
    let sid in
        8 da_new let list in
            "/proc" listdir ignore let dl in
                dl not if list ret end
                dl dl_len for i in
                    dl i dl_name parse_int let pid ok in
                        ok pid 0 > and if
                            pid as Pid mux_stat let state group session known in
                                known session sid == and state 'Z' != and if list pid da_push list! end
                            end
                        end
                    end
                end
                dl dl_free
            end
            list
        end
    end
end

# The process group in the foreground of the pane's terminal, 0 for none.
[* | p:MuxPane] -> [* | group:Pid]
word mux_front_group
    let p:MuxPane in
        p.fd@ 0 < if 0 as Pid ret end
        0 let n in
            p.fd@ __TIOCGPGRP &n syscall.ioctl 0 < if 0 else n 0xffffffff band end as Pid
        end
    end
end

# The name of what runs in the foreground (a new string, "" when unknown).
[* | p:MuxPane] -> [* | name:str]
word mux_program
    let p:MuxPane in
        p mux_front_group let group in
            group 0 <= if "" str_copy ret end
            "/proc/" group as int int>str str_cat 2dup "/comm" str_cat 2swap str_free let path:str in
                path file_read let text:str err in
                    path str_free
                    err if text str_free "" str_copy ret end
                    text trim str_copy text str_free
                end
            end
        end
    end
end

# The directory its program is in, or the one it started in (a new string).
[* | p:MuxPane] -> [* | dir:str]
word mux_pane_dir
    let p:MuxPane in
        p mux_front_group let group in
            group 0 > if
                "/proc/" group as int int>str str_cat 2dup "/cwd" str_cat 2swap str_free let path:str in
                    4096 halloc let buf in
                        path 0 _fs_cpath ignore buf 4096 syscall.readlink let n in
                            path str_free
                            n 0 > if buf n str_copy buf hfree ret end
                        end
                        buf hfree
                    end
                end
            end
        end
        p.cwd@ str_copy
    end
end

# ---------------------------------------------------------------------------
#  A pane's program
# ---------------------------------------------------------------------------

# Gives the program what it takes of the bytes waiting for it.
[* | p:MuxPane] -> [*]
word __pane_flush
    let p:MuxPane in
        p.fd@ 0 < if ret end
        begin
            p.out@ strbuf_len p.sent@ - let left in
                left 0 <= if break end
                p.fd@ p.out@ strbuf_data p.sent@ + left 65536 min syscall.write let n in
                    n EINTR neg == if continue end
                    n 0 <= if break end
                    n p.sent+!
                end
            end
        again
        p.sent@ p.out@ strbuf_len >= if p.out@ strbuf_reset drop 0 p.sent! end
        p.watch@ if p.watch@ EPOLLIN p.out@ strbuf_len if EPOLLOUT bor end ev_events end
    end
end

# Bytes for the program, as if typed.
[*, p:MuxPane | s:str] -> [*]
word mux_pane_write
    let p:MuxPane s:str in
        s.len 0 == p.over@ or if ret end
        p.out@ strbuf_len p.sent@ - s.len + MUX_OUT_MAX > if ret end
        p.out@ s strbuf_append p.out!
        p __pane_flush
    end
end

# The bell: for the terminals that show the session, and a mark at the window
# when it is not in sight.
[* | p:MuxPane] -> [*]
word __pane_rang
    let p:MuxPane in
        p.w@ let w:MuxWindow in
            w.s@ let s:MuxSession in
                s.m@ let m:Mux in
                    s.cur@ w != w.bell@ not and if 1 w.bell! m mux_changed end
                    m MuxEvent.bell s w p "" mux_event
                    w.s@ MuxOpt.visual_bell mux_s_number not if
                        m.clients@ da_len for i in
                            m.clients@ i da_get let c_:MuxClient in
                                # (one for each picture is enough)
                                c_.s@ s == c_.out@ strbuf_len 4096 < and if c_.out@ 7 strbuf_append_char c_.out! end
                            end
                        end
                    end
                end
            end
        end
    end
end

[* | p:MuxPane] -> [*]
word mux_copy_free
    let p:MuxPane in
        p.copy@ as MuxCopy let y:MuxCopy in
            y 0 == if ret end
            y.find@ str_free
            y.cells@ if y.cells@ hfree y.places@ hfree end
            y.hits@ if y.hits@ hfree end
            y hfree 0 p.copy!
        end
    end
end

# The text into the clipboards of the terminals that show the session (OSC
# 52), unless the option set-clipboard is off.
[*, s:MuxSession | text:str] -> [*]
word mux_clipboard
    let s:MuxSession text:str in
        s.m@ let m:Mux in
            m MuxOpt.set_clipboard mux_number 0 == text.len MUX_CLIP_MAX > or if ret end
            text base64_encode let code:str in
                m.clients@ da_len for i in
                    m.clients@ i da_get let c_:MuxClient in
                        c_.s@ s == if c_.out@ "\e]52;c;" strbuf_append code strbuf_append "\e\\" strbuf_append c_.out! end
                    end
                end
                code str_free
            end
        end
    end
end

# The program wants a text (in base64) in the clipboard: only with the option
# set-clipboard on, as it may be anybody's program.
[*, p:MuxPane | code:str] -> [*]
word __pane_clip
    let p:MuxPane code:str in
        p.w@ mux_mux MuxOpt.set_clipboard mux_number 1 != if ret end
        code base64_decode let text:str ok in
            ok text.len 0 > and if p.w@ mux_mux text mux_buffer_add p.w@ MuxWindow.s@ text mux_clipboard end
            text str_free
        end
    end
end

# After vt_feed: the screen's answers go to the program, and what else came of
# it is seen to.
[* | p:MuxPane] -> [*]
word mux_pane_fed
    let p:MuxPane in
        p.vt@ vt_take_reply let s:str in p s mux_pane_write s str_free end
        # (nobody asked for these)
        p.vt@ vt_take_requests str_free
        p.w@ let w:MuxWindow in
            w mux_mux let m:Mux in
                1 w.changes+! m.now@ p.fed!
                p.vt@ vt_held? if
                    p.held_since@ 0 == if m.now@ p.held_since! end
                else 0 p.held_since! end
                p.looked@ 0 == if m.now@ 200000000 + p.looked! end
                p.vt@ vt_bells p.bells@ != if p.vt@ vt_bells p.bells! p __pane_rang end
                p.vt@ vt_clipboard let code:str n in n p.clips@ != if n p.clips! p code __pane_clip end end
                p.vt@ vt_title p.title@ streq not if
                    p MuxPane.title.addr p.vt@ vt_title mux_reset_str m mux_changed
                end
                p.vt@ vt_name let s:str in
                    s.len p.w@ MuxOpt.allow_rename mux_w_number and if
                        s mux_clean_name let name:str in
                            name w.name@ streq not if 0 w.auto! w name mux_window_rename end
                            name str_free
                        end
                    end
                end
                w.s@ MuxSession.cur@ w != if
                    w.activity@ not w MuxOpt.monitor_activity mux_w_number and if 1 w.activity! m mux_changed end
                end
                # (once a second is enough to know)
                m.hooks@ if m.now@ p.told@ - 1000000000 >= if m.now@ p.told! m MuxEvent.activity w.s@ w p "" mux_event end end
            end
        end
    end
end

# What its program wrote, up to MUX_READ bytes of it.
[* | p:MuxPane] -> [*]
word __pane_read
    let p:MuxPane in
        p.w@ mux_mux let m:Mux in
            MUX_READ let left in
                begin
                    left 0 <= p.fd@ 0 < or if break end
                    p.fd@ m.buf@ left syscall.read let n in
                        n EINTR neg == if continue end
                        n EAGAIN neg == if break end
                        n 0 <= if
                            # (EIO: nobody has the terminal open any more)
                            p.watch@ if p.watch@ ev_cancel 0 p.watch! end
                            break
                        end
                        p.vt@ m.buf@ n vt_feed
                        left n - left!
                    end
                again
            end
        end
        p mux_pane_fed
    end
end

[*, events:int | p:MuxPane] -> [*]
word __pane_event
    let ev p:MuxPane in
        p.w@ mux_mux monotonic_ns Mux.now!
        ev EPOLLOUT band if p __pane_flush end
        ev EPOLLOUT bnot band if p __pane_read p __pane_over end
    end
end

# Closes the pane when its program has ended and all it wrote was read.
[* | p:MuxPane] -> [*]
word __pane_over
    let p:MuxPane in
        p.over@ not if ret end
        p.fd@ 0 >= if
            0 let n in
                p.watch@ if p.fd@ __FIONREAD &n syscall.ioctl 0 == n 0xffffffff band 0 > and if ret end end
            end
        end
        p.w@ mux_mux let m:Mux in
            p.w@ MuxOpt.remain_on_exit mux_w_number if
                p.watch@ if p.watch@ ev_cancel 0 p.watch! end
                64 strbuf_new "\r\n\e[mThe program has ended (" strbuf_append p.code@ strbuf_append_int "); respawn-pane or kill-pane" strbuf_append let sb in
                    p.vt@ sb strbuf_str vt_feed sb strbuf_free
                end
                p mux_pane_fed
            else
                p mux_pane_close
            end
        end
    end
end

[*, code:int | p:MuxPane] -> [*]
word __pane_ended
    let code p:MuxPane in
        0 p.child! 1 p.over! code p.code!
        # what it wrote last
        begin
            p.watch@ 0 == if break end
            0 let n in p.fd@ __FIONREAD &n syscall.ioctl 0 < n 0xffffffff band 0 == or end if break end
            p __pane_read
        again
        p __pane_over
    end
end

# Starts its program: the command by the shell, or the shell alone.
[* | p:MuxPane] -> [*]
word mux_pane_start
    let p:MuxPane in
        p.w@ let w:MuxWindow in
            w.s@ let s:MuxSession in
                s.m@ let m:Mux in
                    m.loop@ 0 == if ret end
                    p.w@ MuxWindow.s@ MuxOpt.default_shell mux_s_text p.command@ let shell:str command:str in
                        command.len 0 == if p.w@ MuxWindow.s@ MuxOpt.default_command mux_s_text command! end
                        shell cmd_new command.len if "-c" cmd_arg command cmd_arg else "-l" cmd_arg end let cmd in
                            # the environment of the client that made the session, in place of this one
                            s.env@ nip if envp let e in while e @ do cmd e @ dup strlen '=' str_cut drop 2drop cmd_unset_env cmd! 8 e+! end end end
                            0 let at in
                                while at s.env@ nip < do
                                    s.env@ let env:str in
                                        env.ptr at + dup strlen let one:str in
                                            cmd one '=' str_cut if cmd_env cmd! else 2drop 2drop drop end
                                            one.len 1 + at+!
                                        end
                                    end
                                end
                            end
                            cmd "TERM" m MuxOpt.default_terminal mux_text cmd_env
                            "COLORTERM" "truecolor" cmd_env
                            "TERM_PROGRAM" "l2mux" cmd_env
                            "L2MUX" m.socket@ cmd_env
                            "L2MUX_PANE" "%" p.id@ int>str str_cat let id:str in id cmd_env id str_free end
                            "TMUX" cmd_unset_env "TMUX_PANE" cmd_unset_env "TERM_PROGRAM_VERSION" cmd_unset_env
                            "LINES" cmd_unset_env "COLUMNS" cmd_unset_env cmd!
                            p.cwd@ let dir:str in
                                dir is_dir? not if "HOME" getenv drop dir! dir is_dir? not if "/" dir! end end
                                cmd dir cmd_cwd cmd!
                            end
                            cmd p.rows@ p.cols@ pty_spawn let pid fd err in
                                cmd cmd_free
                                err p.lacks!
                                err not if
                                    m.loop@ pid q( p | p __pane_ended ) ev_child let child no in child p.child! no p.lacks! end
                                    # (its end would never be known)
                                    p.lacks@ if pid SIGKILL kill ignore pid wait_code ignore fd close ignore p.lacks@ err! end
                                end
                                err if
                                    p.vt@ "cannot start the program: " err strerror str_cat let text:str in text vt_feed text str_free end
                                    -1 p.fd! 1 p.over! 127 p.code!
                                    ret
                                end
                                pid p.pid! fd p.fd!
                                fd F_SETFL O_RDWR O_NONBLOCK bor syscall.fcntl drop
                                m.loop@ fd EPOLLIN q( p | p __pane_event ) ev_on_fd ignore p.watch!
                            end
                        end
                    end
                end
            end
        end
    end
end

[*, w:MuxWindow, command:str | cwd:str] -> [* | p:MuxPane]
word __pane_new
    let w:MuxWindow command:str cwd:str in
        w mux_mux let m:Mux in
            MuxPane.size halloc dup MuxPane.size memzero as MuxPane let p:MuxPane in
                w p.w! m.next_pane@ dup p.id! 1 + m.next_pane!
                24 80 m.pool@ vt_new_in p.vt!
                p.vt@ p.w@ MuxWindow.s@ MuxOpt.history_limit mux_s_number vt_history_limit
                p.vt@ m.host_fg@ m.host_bg@ vt_host_colors
                -1 p.fd! 24 p.rows! 80 p.cols!
                64 strbuf_new p.out!
                command str_copy p.command! cwd str_copy p.cwd! "" str_copy p.program! m.host@ str_copy p.title!
                m.panes@ p da_push m.panes!
                p
            end
        end
    end
end

# SIGHUP for a process group, which a stopped one gets too.
[* | group:Pid] -> [*]
word __hang_up let group in group 0 > if group neg SIGHUP kill ignore group neg SIGCONT kill ignore end end end

# Tells the programs of a pane to end, if its own one still runs.
[* | p:MuxPane] -> [*]
word __pane_hang_up
    let p:MuxPane in
        p.pid@ p.over@ not and if
            p.w@ mux_mux let m:Mux in
                p mux_front_group let group in
                    group __hang_up p.pid@ __hang_up
                    # (reaped by the loop, whenever it ends)
                    m.loop@ p.pid@ q( drop ) ev_child ignore drop
                    m.ending@ p.pid@ da_push group da_push m.now@ da_push m.ending!
                end
            end
        end
    end
end

# Its programs told to end (a hangup, as a terminal that is gone gives them),
# and the pane freed.  Those that have not ended after MUX_ENDING_MS are
# killed (mux_tick).
[* | p:MuxPane] -> [*]
word __pane_end
    let p:MuxPane in
        p.w@ mux_mux let m:Mux in
            # (not of one that never started)
            p.pid@ if m MuxEvent.pane_closed p.w@ MuxWindow.s@ p.w@ p p.command@ mux_event end
            p.watch@ if p.watch@ ev_cancel end
            p.child@ if p.child@ ev_cancel end
            # (when the shell ended by itself, what it left in the background goes
            # on, as in every terminal)
            p __pane_hang_up
            p.fd@ 0 >= if p.fd@ close ignore end
            m.panes@ dup p da_find da_remove drop m.panes!
        end
        p mux_copy_free
        p.vt@ vt_free p.out@ strbuf_free
        p MuxPane.command.addr __str_done p MuxPane.cwd.addr __str_done p MuxPane.program.addr __str_done p MuxPane.title.addr __str_done
        p hfree
    end
end

# Whether a process may outlive its pane: one started with nohup in the
# background.
[*, pid:Pid | front:int] -> [* | bool]
word __spared?
    let pid front in
        pid __hup_ignored? and-if
            pid mux_stat let state group session known in known group front != and group session != and end
        end
    end
end

# Sees to the sessions of processes whose pane was closed: what is left of
# them after a while is killed.  When to look again, -1: nothing is left.
[* | m:Mux] -> [* | wait_ms:int]
word __mux_endings
    let m:Mux in
        0 let i in
            while i m.ending@ da_len < do
                m.ending@ i da_get m.ending@ i 1 + da_get m.ending@ i 2 + da_get let sid front since in
                    sid mux_session_pids 0 let pids left in
                        pids da_len for j in
                            pids j da_get let pid in
                                pid front __spared? not if
                                    1 left+!
                                    m.now@ since - MUX_ENDING_MS 1000000 * > if pid SIGKILL kill ignore end
                                end
                            end
                        end
                        pids da_free
                        left if 3 i+! else 3 for m.ending@ i da_remove drop m.ending! end end
                    end
                end
            end
        end
        m.ending@ da_len if 100 else -1 end
    end
end

# ---------------------------------------------------------------------------
#  Places
# ---------------------------------------------------------------------------

[* | w:MuxWindow] -> [*]
word mux_window_changed let w:MuxWindow in 1 w.changes+! w mux_mux mux_changed end end

[*, p:MuxPane, rows:int | cols:int] -> [*]
word __pane_size
    let p:MuxPane rows cols in
        rows 1 max rows! cols 1 max cols!
        rows p.rows@ != cols p.cols@ != or if
            rows p.rows! cols p.cols!
            p.vt@ rows cols vt_resize
            p.fd@ 0 >= if p.fd@ rows cols pty_resize ignore end
        end
        # (its first size is what it starts with)
        p.vt@ vt_rows rows != p.vt@ vt_cols cols != or if p.vt@ rows cols vt_resize end
    end
end

# Gives each pane the place its node has, or the whole window to the one
# zoomed.
[* | w:MuxWindow] -> [*]
word mux_arrange
    let w:MuxWindow in
        w.panes@ da_len for i in
            w.panes@ i da_get let p:MuxPane in
                w.zoom@ if
                    p w.active@ == p.shown!
                    p.shown@ if 0 p.row! 0 p.col! p w.rows@ w.cols@ __pane_size end
                else
                    w.root@ p mux_leaf_of let n:MuxNode in
                        1 p.shown! n.row@ p.row! n.col@ p.col! p n.rows@ n.cols@ __pane_size
                    end
                end
            end
        end
        w mux_window_changed
    end
end

[*, w:MuxWindow, rows:int | cols:int] -> [*]
word mux_window_resize
    let w:MuxWindow rows cols in
        rows 1 max VT_MAX_ROWS min rows! cols 1 max VT_MAX_COLS min cols!
        rows w.rows@ == cols w.cols@ == and if ret end
        rows w.rows! cols w.cols!
        w.root@ 0 0 rows cols mux_place
        w mux_arrange
    end
end

# The active pane alone in the window, or all of them again.
[*, w:MuxWindow | on:bool] -> [*]
word mux_zoom
    let w:MuxWindow on in
        on w.panes@ da_len 2 < and if ret end
        on w.zoom@ != if on w.zoom! w mux_arrange end
    end
end

# ---------------------------------------------------------------------------
#  Sessions, windows, panes: made, chosen, closed
# ---------------------------------------------------------------------------

# Nothing yet, with the options as they are when nobody changed them.
[* | loop:ptr] -> [* | m:Mux]
word mux_new
    let loop in
        Mux.size halloc dup Mux.size memzero as Mux let m:Mux in
            loop m.loop! vt_pool_new m.pool!
            8 da_new m.sessions! 8 da_new m.panes! 8 da_new m.ending! 8 da_new m.tables! 8 da_new m.buffers! 8 da_new m.clients!
            MUX_READ halloc m.buf!
            MuxOpt.count MuxOption.size * dup halloc dup rot memzero m.options!
            m __mux_defaults 64 strbuf_new m.told! 4 da_new m.parts!
            "" str_copy m.socket! "" str_copy m.find! "" str_copy m.config! "" str_copy m.config_said! 8 da_new m.jobs!
            "/proc/sys/kernel/hostname" file_read let s:str err in err if "?" else s trim end str_copy m.host! s str_free end
            0xd0d0d0 m.host_fg!
            monotonic_ns m.now!
            m
        end
    end
end

[*, m:Mux | i:int] -> [* | s:MuxSession]
inline word mux_session_at swap Mux.sessions@ swap da_get end

[*, s:MuxSession | i:int] -> [* | w:MuxWindow]
inline word mux_window_at swap MuxSession.windows@ swap da_get end

[*, w:MuxWindow | i:int] -> [* | p:MuxPane]
inline word mux_pane_at swap MuxWindow.panes@ swap da_get end

# The session with that name, 0 for none.
[*, m:Mux | name:str] -> [* | s:MuxSession]
word mux_session_named
    let m:Mux name:str in
        m.sessions@ da_len for i in
            m i mux_session_at let s:MuxSession in s.name@ name streq if s ret end end
        end
        0 as MuxSession
    end
end

# A name for a session: `:` and `.` have a meaning in targets (a new string).
[* | s:str] -> [* | s:str]
word mux_session_name
    mux_clean_name let s:str in
        s.len for i in s.ptr i + u8@ is? [':' | '.'] if s.ptr i + '_' u8! end end
        s
    end
end

# A session without windows; without a name it is called by its number.
[*, m:Mux, name:str | cwd:str] -> [* | s:MuxSession]
word mux_session_new
    let m:Mux name:str cwd:str in
        MuxSession.size halloc dup MuxSession.size memzero as MuxSession let s:MuxSession in
            m s.m! m.next_session@ dup s.id! 1 + m.next_session!
            4 da_new s.windows!
            cwd str_copy s.cwd! "" str_copy s.env!
            realtime drop s.created! m mux_use s.used!
            name mux_session_name s.name!
            s.name@ nip 0 == if
                s MuxSession.name.addr __str_done
                s.id@ begin
                    dup int>str let text:str in m text mux_session_named not if text str_copy s.name! break end end 1 +
                again drop
            end
            m.sessions@ s da_push m.sessions!
            m mux_changed
            m MuxEvent.session_created s 0 as MuxWindow 0 as MuxPane s.name@ mux_event
            s
        end
    end
end

# A variable of an environment (NAME=value, each ended by a 0), "" for none.
[*, env:str | name:str] -> [* | value:str]
word mux_env_get
    let env:str name:str in
        while env.len do
            env.ptr dup strlen let one:str in
                one '=' str_cut drop let n:str value:str in n name streq if value ret end end
                env.ptr one.len + 1 + env.len one.len - 1 - 0 max env!
            end
        end
        ""
    end
end

# A client shows the session: of its environment the variables of the option
# update-environment are the session's from now on, for new panes.
[*, s:MuxSession | env:str] -> [*]
word mux_session_env
    let s:MuxSession env:str in
        s MuxOpt.update_environment mux_s_text let names:str in
            s.env@ nip strbuf_new let sb in
                s.env@ let old:str in
                    while old.len do
                        old.ptr dup strlen let one:str in
                            one '=' str_cut drop 2drop let n:str in names n __in_words? not if sb one strbuf_append 0 strbuf_append_char sb! end end
                            old.ptr one.len + 1 + old.len one.len - 1 - 0 max old!
                        end
                    end
                end
                while env.len do
                    env.ptr dup strlen let one:str in
                        one '=' str_cut drop 2drop let n:str in names n __in_words? if sb one strbuf_append 0 strbuf_append_char sb! end end
                        env.ptr one.len + 1 + env.len one.len - 1 - 0 max env!
                    end
                end
                s MuxSession.env.addr sb strbuf_str mux_reset_str
                sb strbuf_free
            end
        end
    end
end

[*, all:str | name:str] -> [* | bool]
word __in_words?
    let all:str name:str in
        begin
            all.len 0 == if 0 ret end
            all ' ' str_cut drop all! let one:str in one name streq if 1 ret end end
        again
    end
end

# The window of that number, 0 for none.
[*, s:MuxSession | index:int] -> [* | w:MuxWindow]
word mux_window_numbered
    let s:MuxSession index in
        s.windows@ da_len for i in s i mux_window_at let w:MuxWindow in w.index@ index == if w ret end end end
        0 as MuxWindow
    end
end

# The first number from there on that no window has.
[*, s:MuxSession | from:int] -> [* | index:int]
word mux_free_number let s:MuxSession i in while s i mux_window_numbered do 1 i+! end i end end

# The window put among the session's by its number.
[*, s:MuxSession, w:MuxWindow | index:int] -> [*]
word mux_window_put
    let s:MuxSession w:MuxWindow index in
        s w.s! index w.index!
        0 let at in
            while at s.windows@ da_len < and-if s at mux_window_at MuxWindow.index@ index < end do 1 at+! end
            s.windows@ at w da_insert s.windows!
        end
        s.m@ mux_changed
    end
end

# What a window is called that runs it: the program's name (a new string).
[* | command:str] -> [* | name:str]
word mux_command_name
    let command:str in
        command trim ' ' str_cut drop 2drop path_base mux_clean_name
    end
end

# A window with one pane that runs the command (empty: a shell), with that
# number (-1: the first free one) and as large as the one shown.  It is not
# shown yet (mux_window_select).
[*, s:MuxSession, name:str, command:str, cwd:str | index:int] -> [* | w:MuxWindow]
word mux_window_new
    let s:MuxSession name:str command:str cwd:str index in
        MuxWindow.size halloc dup MuxWindow.size memzero as MuxWindow let w:MuxWindow in
            s.m@ let m:Mux in
                m.next_window@ dup w.id! 1 + m.next_window!
                index 0 < if s s MuxOpt.base_index mux_s_number mux_free_number index! end
                s w index mux_window_put
                4 da_new w.panes! -1 w.layout! m mux_use w.used!
                name.len 0 == w.auto!
                name.len if name mux_clean_name
                elif command.len if command mux_command_name
                else w.s@ MuxOpt.default_shell mux_s_text path_base str_copy end w.name!
                s.cur@ as MuxWindow let now:MuxWindow in
                    now if now.rows@ now.cols@ else 24 80 end w.cols! w.rows!
                end
                w command cwd __pane_new let p:MuxPane in
                    w.panes@ p da_push w.panes! p w.active! m mux_use p.used!
                    p mux_leaf w.root!
                    w.root@ 0 0 w.rows@ w.cols@ mux_place
                    w mux_arrange
                    p mux_pane_start
                    m MuxEvent.window_created s w p w.name@ mux_event
                    m MuxEvent.pane_created s w p command mux_event
                end
                s.cur@ 0 == if w s.cur! end
            end
            w
        end
    end
end

# A window with a pane that has none now.
[*, s:MuxSession, name:str | p:MuxPane] -> [* | w:MuxWindow]
word mux_window_with
    let s:MuxSession name:str p:MuxPane in
        MuxWindow.size halloc dup MuxWindow.size memzero as MuxWindow let w:MuxWindow in
            s.m@ let m:Mux in
                p.w@ let from:MuxWindow in from.rows@ w.rows! from.cols@ w.cols! end
                m.next_window@ dup w.id! 1 + m.next_window!
                s w s s MuxOpt.base_index mux_s_number mux_free_number mux_window_put
                4 da_new p da_push w.panes! -1 w.layout! m mux_use w.used!
                name.len 0 == w.auto!
                name.len if name elif p.program@ nip if p.program@ elif p.command@ nip if p.command@ else w.s@ MuxOpt.default_shell mux_s_text path_base end mux_command_name w.name!
                w p.w! p w.active! p mux_leaf w.root!
                w.root@ 0 0 w.rows@ w.cols@ mux_place
                w mux_arrange
                m MuxEvent.window_created s w p w.name@ mux_event
            end
            w
        end
    end
end

# Taken out of its session (which is closed when it was the last), to be put
# into another one.
[* | w:MuxWindow] -> [*]
word mux_window_leaves __window_off end

# The window shown by its session.
[* | w:MuxWindow] -> [*]
word mux_window_select
    let w:MuxWindow in
        w.s@ let s:MuxSession in
            s.cur@ w != if
                # (as large as the one before, until a client says)
                s.cur@ as MuxWindow let before:MuxWindow in before if w before.rows@ before.cols@ mux_window_resize end end
                s.cur@ s.last! w s.cur!
                s.m@ MuxEvent.window_selected s w w.active@ as MuxPane w.name@ mux_event
            end
            0 w.bell! 0 w.activity!
            s.m@ mux_use w.used! s.m@ mux_changed
        end
    end
end

# The window that many places after the one shown, going round.
[*, s:MuxSession | by:int] -> [* | w:MuxWindow]
word mux_window_next
    let s:MuxSession by in
        s.windows@ da_len s.windows@ s.cur@ da_find let n at in
            s at by + n % n + n % mux_window_at
        end
    end
end

# The windows numbered one after the other.
[* | s:MuxSession] -> [*]
word mux_renumber
    let s:MuxSession in
        s MuxOpt.base_index mux_s_number let from in
            s.windows@ da_len for i in s i mux_window_at let w:MuxWindow in from i + w.index! end end
        end
        s.m@ mux_changed
    end
end

# Taken out of its session, which shows another one then, or is closed.
[* | w:MuxWindow] -> [*]
word __window_off
    let w:MuxWindow in
        w.s@ let s:MuxSession in
            s.last@ w == if 0 s.last! end
            s.cur@ w == if
                s.windows@ da_len 1 > if
                    s.last@ if s.last@ else s -1 mux_window_next end as MuxWindow mux_window_select
                    0 s.last!
                else 0 s.cur! end
            end
            s.windows@ dup w da_find da_remove drop s.windows!
            s.m@ mux_changed
            s.windows@ da_len 0 == if s mux_session_close
            elif s MuxOpt.renumber_windows mux_s_number if s mux_renumber end
        end
    end
end

# Its panes' programs ended, and it is gone; with the last one its session.
[* | w:MuxWindow] -> [*]
word mux_window_close
    let w:MuxWindow in
        w mux_mux MuxEvent.window_closed w.s@ w 0 as MuxPane w.name@ mux_event
        w.panes@ da_len for i in w i mux_pane_at __pane_end end
        w.panes@ da_free w.root@ if w.root@ mux_nodes_free end
        w __window_off
        w MuxWindow.name.addr __str_done w MuxWindow.own.addr __own_free w hfree
    end
end

# A session that ends is not shown any more.
[*, c:MuxClient | s:MuxSession] -> [*]
word _mux_client_left
    let c:MuxClient s:MuxSession in
        c.before@ s == if 0 c.before! end
        c.s@ s == if
            0 as MuxSession c.s! 0 c.window!
            # (detach-on-destroy off: on with the one that was used last)
            s MuxOpt.detach_on_destroy mux_s_number not if
                c.m@ Mux.sessions@ let l in
                    l da_len for i in l i da_get let t:MuxSession in c.s@ if t.used@ c.s@ MuxSession.used@ > else 1 end if t c.s! end end end
                end
            end
            c.s@ if 1 c.all! c.m@ mux_changed else c MuxClient.left.addr "exited" mux_reset_str end
        end
    end
end

# Its windows closed, and it is gone; its clients have none then.
[* | s:MuxSession] -> [*]
word mux_session_close
    let s:MuxSession in
        s.m@ let m:Mux in
            # (off the list first: the last window's end closes its session)
            m.sessions@ s da_find let at in
                at 0 < if ret end
                m.sessions@ at da_remove drop m.sessions!
            end
            m MuxEvent.session_closed s 0 as MuxWindow 0 as MuxPane s.name@ mux_event
            while s.windows@ da_len do
                s 0 mux_window_at let w:MuxWindow in
                    w.panes@ da_len for i in w i mux_pane_at __pane_end end
                    w.panes@ da_free w.root@ if w.root@ mux_nodes_free end
                    s.windows@ 0 da_remove drop s.windows!
                    w MuxWindow.name.addr __str_done w MuxWindow.own.addr __own_free w hfree
                end
            end
            m.clients@ da_len for i in m.clients@ i da_get s _mux_client_left end
            s.windows@ da_free
            s MuxSession.name.addr __str_done s MuxSession.cwd.addr __str_done s MuxSession.env.addr __str_done
            s MuxSession.own.addr __own_free s hfree
            m mux_changed
        end
    end
end

# The colours a terminal has when nothing is said (0xRRGGBB, -1: as before).
[*, m:Mux, fg:int | bg:int] -> [*]
word mux_colors
    let m:Mux fg bg in
        fg 0 >= if fg m.host_fg! end bg 0 >= if bg m.host_bg! end
        m.panes@ da_len for i in m.panes@ i da_get MuxPane.vt@ m.host_fg@ m.host_bg@ vt_host_colors end
    end
end

# All of it closed (its loop is not freed, nor are its programs waited for).
[* | m:Mux] -> [*]
word mux_free
    let m:Mux in
        while m.sessions@ da_len do m 0 mux_session_at mux_session_close end
        while m.jobs@ da_len do m.jobs@ da_pop let j:MuxJob in m.jobs! j __job_free end end m.jobs@ da_free
        m.sessions@ da_free m.panes@ da_free m.ending@ da_free m.clients@ da_free
        while m.buffers@ da_len do m.buffers@ da_pop swap da_pop swap m.buffers! swap str_free end
        m.buffers@ da_free m.tables@ da_free
        MuxOpt.count for i in m i as MuxOpt mux_option MuxOption.text.addr __str_done end m.options@ hfree
        m Mux.socket.addr __str_done m Mux.find.addr __str_done m Mux.config.addr __str_done m Mux.config_said.addr __str_done m Mux.host.addr __str_done
        m -1 mux_parts_drop m.parts@ da_free m.told@ strbuf_free m.buf@ hfree m.pool@ vt_pool_free m hfree
    end
end

# The active pane of its window.
[* | p:MuxPane] -> [*]
word mux_pane_select
    let p:MuxPane in
        p.w@ let w:MuxWindow in
            w.active@ p != if
                w.active@ as MuxPane let before:MuxPane in
                    before if before.vt@ 0 vt_focus before mux_pane_fed end
                    before w.last!
                end
                p w.active!
                # (another one is chosen: they are all to be seen)
                w.zoom@ if 0 w.zoom! w mux_arrange end
                p.vt@ 1 vt_focus p mux_pane_fed
                w mux_mux MuxEvent.pane_selected w.s@ w p "" mux_event
            end
            w mux_mux mux_use p.used!
            w mux_window_changed
        end
    end
end

# A pane in the list of the window's, beside another one.
[*, w:MuxWindow, p:MuxPane, after:MuxPane | before:bool] -> [*]
word __pane_joins
    let w:MuxWindow p:MuxPane after:MuxPane before in
        w p.w!
        w.panes@ dup after da_find before if else 1 + end p da_insert w.panes!
    end
end

# Another pane beside one (0: beside all of them), of that many lines or
# columns (-1: half): it runs the command and is not the active one yet.  0
# when there is no room.
[*, w:MuxWindow, at:MuxPane, kind:int, size:int, before:bool, command:str | cwd:str] -> [* | p:MuxPane]
word mux_pane_split
    let w:MuxWindow at:MuxPane kind size before command:str cwd:str in
        w 0 mux_zoom
        w command cwd __pane_new let p:MuxPane in
            w at p kind size before mux_pane_put not if
                p.w@ mux_mux let m:Mux in p __pane_end end
                0 as MuxPane ret
            end
            p mux_pane_start
            w mux_mux MuxEvent.pane_created w.s@ w p command mux_event
            p
        end
    end
end

# Room for a pane that is in no window, as mux_pane_split does it.
[*, w:MuxWindow, at:MuxPane, p:MuxPane, kind:int, size:int | before:bool] -> [* | done:bool]
word mux_pane_put
    let w:MuxWindow at:MuxPane p:MuxPane kind size before in
        at if w.root@ at mux_leaf_of else w.root@ end kind size before p mux_split let leaf:MuxNode in
            leaf 0 == if 0 ret end
            leaf mux_root w.root!
        end
        w p at if at else w before if 0 else w.panes@ da_len 1 - end mux_pane_at end before __pane_joins
        w mux_arrange
        1
    end
end

# Takes the pane out of its window without ending it; whether the window has
# none now (close it, or put another one in).
[* | p:MuxPane] -> [* | last:bool]
word mux_pane_off
    let p:MuxPane in
        p.w@ let w:MuxWindow in
            w.zoom@ if 0 w.zoom! end
            w.root@ p mux_leaf_of mux_cut let root:MuxNode near:MuxNode in
                root w.root!
                w.panes@ dup p da_find da_remove drop w.panes!
                w.last@ p == if 0 w.last! end
                root 0 == if 0 w.active! 1 ret end
                w.active@ p == if
                    # the one before it, or what got its place
                    0 w.active!
                    w.last@ dup if else drop while near.kids@ do near 0 mux_kid near! end near.pane@ end as MuxPane mux_pane_select
                    0 w.last!
                end
                w mux_arrange
                0
            end
        end
    end
end

# Its programs ended, and it is gone; with the last one its window.
[* | p:MuxPane] -> [*]
word mux_pane_close
    let p:MuxPane in
        p.w@ let w:MuxWindow in
            p mux_pane_off let last in
                p __pane_end
                last if w mux_window_close end
            end
        end
    end
end

# The pane beside it: above, below (MUX_ROWS), left or right (MUX_COLUMNS),
# the last used of several, going round at the window's edge; 0 for none.
[*, p:MuxPane, kind:int | after:bool] -> [* | p:MuxPane]
word mux_pane_toward
    let p:MuxPane kind after in
        0 as MuxPane let best:MuxPane in
            p.w@ let w:MuxWindow in
                kind MUX_ROWS == if p.row@ p.rows@ w.rows@ else p.col@ p.cols@ w.cols@ end let from size all in
                    # the line its neighbours start or end at
                    after if from size + 1 + else from 1 - end let edge in
                        after if edge all >= if 0 edge! end elif edge 0 <= if all edge! end
                        w.panes@ da_len for i in
                            w i mux_pane_at let o:MuxPane in
                                kind MUX_ROWS == if o.row@ o.rows@ else o.col@ o.cols@ end let ofrom osize in
                                    o p != after if ofrom edge == else ofrom osize + edge == end and if
                                        kind MUX_ROWS == if
                                            o.col@ p.col@ p.cols@ + <= o.col@ o.cols@ + p.col@ >= and
                                        else
                                            o.row@ p.row@ p.rows@ + <= o.row@ o.rows@ + p.row@ >= and
                                        end if
                                            best if o.used@ best.used@ > else 1 end if o best! end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            best
        end
    end
end

# Each where the other one was (in two windows too).
[*, a:MuxPane | b:MuxPane] -> [*]
word mux_pane_swap
    let a:MuxPane b:MuxPane in
        a b == if ret end
        a.w@ b.w@ let wa:MuxWindow wb:MuxWindow in
            wa 0 mux_zoom wb 0 mux_zoom
            wa.root@ a mux_leaf_of wb.root@ b mux_leaf_of let na:MuxNode nb:MuxNode in b na.pane! a nb.pane! end
            wa.panes@ a da_find wb.panes@ b da_find let ia ib in
                wa.panes@ ia b da_set_at wb.panes@ ib a da_set_at
            end
            wa wb != if
                wb a.w! wa b.w!
                wa.active@ a == if b wa.active! end wb.active@ b == if a wb.active! end
                wa.last@ a == if 0 wa.last! end wb.last@ b == if 0 wb.last! end
                wb mux_arrange
            end
            wa mux_arrange
        end
    end
end

# Its panes laid out as the text says (mux_layout_text): 0, or for how many
# panes it is when it has not so many, -1: it is no layout.
[*, w:MuxWindow | text:str] -> [* | count:int]
word mux_window_as
    let w:MuxWindow text:str in
        text w.panes@ w.rows@ w.cols@ mux_layout_read let root:MuxNode count in
            root 0 == if count ret end
            w 0 mux_zoom
            w.root@ mux_nodes_free root w.root!
            -1 w.layout!
            w mux_arrange
            0
        end
    end
end

# Its panes in one of the layouts there are.
[*, w:MuxWindow | layout:MuxLayout] -> [*]
word mux_window_layout
    let w:MuxWindow layout in
        w 0 mux_zoom
        w mux_mux let m:Mux in
            w.panes@ layout w.rows@ w.cols@ w MuxOpt.main_pane_height mux_w_number w MuxOpt.main_pane_width mux_w_number mux_layout let root:MuxNode in
                w.root@ mux_nodes_free root w.root!
            end
        end
        layout as int w.layout!
        w mux_arrange
    end
end

# Its number in its window.
[* | p:MuxPane] -> [* | n:int]
word mux_pane_number
    let p:MuxPane in p.w@ MuxWindow.panes@ p da_find p.w@ MuxOpt.pane_base_index mux_w_number + end
end

# The pane with that `%` number, 0 for none.
[*, m:Mux | id:int] -> [* | p:MuxPane]
word mux_pane_id
    let m:Mux id in
        m.panes@ da_len for i in m.panes@ i da_get let p:MuxPane in p.id@ id == if p ret end end end
        0 as MuxPane
    end
end

# Its program ended (if it runs) and started anew, on an empty screen; the
# command too, unless it is empty.
[*, p:MuxPane | command:str] -> [*]
word mux_respawn
    let p:MuxPane command:str in
        p.w@ mux_mux let m:Mux in
            p.watch@ if p.watch@ ev_cancel 0 p.watch! end
            p.child@ if p.child@ ev_cancel 0 p.child! end
            p __pane_hang_up
            p.fd@ 0 >= if p.fd@ close ignore end
            -1 p.fd! 0 p.pid! 0 p.over! 0 p.code! p.out@ strbuf_reset drop 0 p.sent!
            command.len if p MuxPane.command.addr command mux_reset_str end
            p.vt@ "\ec" vt_feed
            p mux_pane_start
            p.w@ mux_window_changed
        end
    end
end

# ---------------------------------------------------------------------------
#  Commands in the status line
# ---------------------------------------------------------------------------

const MUX_JOBS 50
const __JOB_READ 4096           # so much of the end of what one wrote is looked at

# A command of the shell in that directory, "": the user's own.
[*, m:Mux, line:str | dir:str] -> [* | cmd:ptr]
word __shell_cmd
    let m:Mux line:str dir:str in
        "/bin/sh" cmd_new "-c" cmd_arg line cmd_arg "L2MUX" m.socket@ cmd_env cmd_group let cmd in
            dir.len 0 == if "HOME" getenv drop dir! end
            dir is_dir? if cmd dir cmd_cwd else cmd end
        end
    end
end

[* | j:MuxJob] -> [*]
word __job_free
    let j:MuxJob in
        j.pid@ if j.watch@ ev_cancel j.pid@ neg SIGTERM kill ignore j.out@ close ignore end
        j MuxJob.line.addr __str_done j MuxJob.said.addr __str_done
        j hfree
    end
end

# It ended: what it wrote is read.
[* | j:MuxJob] -> [*]
word __job_done
    let j:MuxJob in
        0 j.pid! 0 j.watch!
        j.out@ 0 2 syscall.lseek __JOB_READ - 0 max let from in j.out@ from 0 syscall.lseek drop end
        __JOB_READ halloc let buf in
            j.out@ buf __JOB_READ syscall.read 0 max buf swap rtrim let s:str in
                s '\n' last_index_of_byte 1 + let at in s.ptr at + s.len at - s! end
                s j.said@ streq not if j MuxJob.said.addr s mux_reset_str j.m@ mux_changed end
            end
            buf hfree
        end
        j.out@ close ignore
    end
end

[* | j:MuxJob] -> [*]
word __job_start
    let j:MuxJob in
        j.m@ let m:Mux in
            m.now@ j.since!
            m.loop@ 0 == if ret end
            "l2mux" drop 1 syscall.memfd_create let out in
                out 0 < if ret end
                m j.line@ "" __shell_cmd let cmd in
                    "/dev/null" O_RDWR O_CLOEXEC bor 0 open_file if drop -1 as Fd end let null in
                        cmd null out as Fd null cmd_spawn_fds let pid err in
                            err 0 == if
                                pid j.pid! out as Fd j.out!
                                m.loop@ pid q( j | drop j as MuxJob __job_done ) ev_child ignore j.watch!
                            else out as Fd close ignore end
                        end
                        null 0 >= if null close ignore end
                    end
                    cmd cmd_free
                end
            end
        end
    end
end

# What the command of the shell said when it ran last; it is started again
# when that is status-interval ago.
[*, m:Mux | line:str] -> [* | said:str]
word mux_job
    let m:Mux line:str in
        0 as MuxJob let j:MuxJob in
            m.jobs@ da_len for i in m.jobs@ i da_get let one:MuxJob in one.line@ line streq if one j! end end end
            j 0 == if
                m.jobs@ da_len MUX_JOBS >= if
                    # (one that does not run makes room)
                    -1 let old in
                        m.jobs@ da_len for i in m.jobs@ i da_get MuxJob.pid@ 0 == old 0 < and if i old! end end
                        old 0 < if "" ret end
                        m.jobs@ old da_get __job_free m.jobs@ old da_remove drop m.jobs!
                    end
                end
                MuxJob.size halloc dup MuxJob.size memzero as MuxJob j!
                m j.m! line str_copy j.line! "" str_copy j.said!
                m.jobs@ j da_push m.jobs!
            end
            m MuxOpt.status_interval mux_number 1000000000 * let every in
                j.pid@ 0 == if j.since@ 0 == every 0 > m.now@ j.since@ - every >= and or if j __job_start end end
            end
            j.said@
        end
    end
end

# A command of the shell, not waited for: it reads that input, what it writes
# is lost.
[*, m:Mux, line:str, dir:str | input:str] -> [* | ok:bool]
word mux_shell
    let m:Mux line:str dir:str input:str in
        m.loop@ 0 == if 1 ret end
        m line dir __shell_cmd let cmd in
            input.len if cmd input cmd_stdin cmd! end
            "/dev/null" O_RDWR O_CLOEXEC bor 0 open_file if drop -1 as Fd end let null in
                cmd input.len if -1 as Fd else null end null null cmd_spawn_fds let pid err in
                    err 0 == if m.loop@ pid q( drop ) ev_child ignore drop end
                    null 0 >= if null close ignore end
                    cmd cmd_free
                    err 0 ==
                end
            end
        end
    end
end

# Forgets one of the texts copied.
[*, m:Mux | n:int] -> [*]
word mux_buffer_drop
    let m:Mux n in
        n m.buffers@ strlist_len u< if
            m.buffers@ n strlist_get str_free
            2 for m.buffers@ n 2 * da_remove drop m.buffers! end
        end
    end
end

# A text copied: the first one from now on.
[*, m:Mux | text:str] -> [*]
word mux_buffer_add
    let m:Mux text:str in
        text.len 0 == if ret end
        text str_copy let t:str in m.buffers@ 0 t.len da_insert 0 t.ptr da_insert m.buffers! end
        while m.buffers@ strlist_len m MuxOpt.buffer_limit mux_number > do m m.buffers@ strlist_len 1 - mux_buffer_drop end
        m MuxEvent.copied 0 as MuxSession 0 as MuxWindow 0 as MuxPane text.ptr text.len 65536 min mux_event
    end
end

# What is due by m.now: names that follow the programs, the end of closed
# panes.  In how many milliseconds to look again (-1: only when something
# happens).
[* | m:Mux] -> [* | wait_ms:int]
word mux_tick
    let m:Mux in
        m __mux_endings let wait in
            m.panes@ da_len for i in
                m.panes@ i da_get let p:MuxPane in
                    p.looked@ if
                        p.looked@ m.now@ <= if
                            0 p.looked!
                            p mux_program let name:str in
                                name.len name p.program@ streq not and if
                                    p MuxPane.program.addr name mux_reset_str
                                    p.w@ let w:MuxWindow in
                                        w.active@ p == w.auto@ and w MuxOpt.automatic_rename mux_w_number and if
                                            name mux_clean_name let clean:str in
                                                clean w.name@ streq not if w clean mux_window_rename end
                                                clean str_free
                                            end
                                        end
                                    end
                                end
                                name str_free
                            end
                        else
                            p.looked@ m.now@ - 999999 + 1000000 / let ms in wait 0 < ms wait < or if ms wait! end end
                        end
                    end
                end
            end
            wait
        end
    end
end
