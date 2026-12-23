# lev - a modal text editor, in L2 and for L2
#
#   lev [FILE...]                  edit the files (the first one shown)
#   lev +N FILE                    with the cursor on line N
#   lev --screen RxC --keys TEXT [FILE...]
#                                  no terminal: TEXT's keys on a screen of
#                                  R rows and C columns, then the screen
#                                  printed, unless the keys quit (the parts
#                                  of TEXT between newlines are read one
#                                  after the other, so an ESC at the end of
#                                  a part is the Esc key)
#
# :help [TOPIC] (or F1) is the help, in the window: the modes, the keys and
# the commands (listed from the keymaps and the command table), L2 files,
# programs in windows, scripting and the words a script calls.
#
# Three modes, as in vi.  Normal: the keys move and run commands; a count
# before one repeats it (3j, 2dd).  Insert (i a o ... ): the keys type
# text, Esc goes back; Ctrl-N, Ctrl-P complete the word typed (Ctrl-Y,
# Ctrl-E: keep it, back to what was typed; a language server's snippet
# kept with Ctrl-Y: Tab goes to its next place), Ctrl-K shows a server's
# signature help, and in an L2 file the last row shows the effect of the
# word before the cursor.  Visual (v, V): the motions select, an operator
# acts on the selection.
#
# Normal mode:
#   h j k l, arrows        left, down, up, right     w b e W B E  words
#   0 ^ $                  line start, first non-blank, end
#   gg G  {N}G             first line, last, line N  { }  paragraphs
#   f F t T {c}  ; ,       to a character on the line, again, back
#   %                      the matching bracket      H M L  the window's lines
#   / ? {re}  n N  * #     search (a regex) forward, back, again, the word
#   Ctrl-D Ctrl-U Ctrl-F Ctrl-B   half and whole pages   zz zt zb  scroll
#   i a I A o O            insert: before, after, line start, end, below, above
#   d c y > <  {motion}    delete, change, copy (yank), indent, unindent:
#                          dd cc yy >> << for lines, dw, c$, y} ...
#   x X D C s S Y          dl dh d$ c$ cl cc yy
#   p P                    paste after, before      "{a-z}  a register
#   u Ctrl-R               undo, redo (an undo tree: lev keeps every branch)
#   g- g+                  the change before, after, in the order made (any branch)
#   .                      repeat the last change   r{c} ~ J  replace, case, join
#   m{a-z} '{a-z} `{a-z}   set a mark, back to its line, to it
#   Ctrl-O Tab             back, forward in the jump list (G gg / ? n N * #
#                          % { } H M L marks :N gd are jumps)
#   q{a-z} @{a-z} @@       record a macro, play it, again
#   v V Ctrl-V             visual: characters, lines, a block (o: the other end;
#                          O: a block's other side; I A: an insert on each line,
#                          before the block or after it; r{c}: each character;
#                          $: a block to each line's end; p of a block's yank
#                          pastes it as a block)
#   Ctrl-W s v w h j k l c o   windows: split, side by side, next, move, close, only
#   Ctrl-W + - < > _ | =   their sizes: higher, lower, wider, narrower, the most, equal
#   Ctrl-W x r R K J H L   their places: exchange, rotate, to the top, bottom, left, right
#   :                      a command line (Up and Down: the ones before)
#
# Cursors: Ctrl-N selects the word at the cursor, then puts another
# cursor on each next place with it (in visual mode: with the selection's
# text; V or Ctrl-V: one on each line); Ctrl-X skips a place, Ctrl-P lets
# the newest go; Ctrl-Down Ctrl-Up add one below, above; Ctrl- or
# Alt-click one there; :mcall [RE] one at each match.  Every command then
# runs at each cursor (c d y p, insert mode, motions, .; one change for
# u), each with its own selection and unnamed register; Esc twice: one
# cursor again.
#
# Tab pages, each with its own windows: :tabnew [FILE], gt gT (:tabn
# :tabp, a count: that one), :tabclose (:q on its last window too),
# :tabonly, :tabs; their names on the top line while there is more than
# one (a click there goes to one).
#
# The mouse: a click puts the cursor there (its window the current one),
# a drag selects (or moves a status line, a separator), the wheel scrolls
# the window under it; :set nomouse leaves the mouse to the terminal.
#
# Sessions: :mksession [FILE] writes the buffers, the windows and the
# options as an L2 script (Session.sl); lev -S FILE or :source FILE makes
# them again.
#
# Git: in a file git's index has, the gutter marks the lines changed
# since (+ added, ~ changed, _ lines deleted after; :set nogit turns it
# off); ]c [c go to the next change, the one before; :blame (the cursor's
# line), :gdiff (the changes, unsaved ones too), :git ARGS.
#
# Folds (lines shown as one while closed): zf{motion} (zf in visual
# mode, zF, :[range]fold, :folddefs for an L2 file's definitions) makes
# one; zo zc za open and close it (zO zC zA all at the cursor), zR zM all,
# zd zE delete; zj zk go to the next, the one before.  j and k step over a
# closed fold, dd deletes it whole, insert mode opens it.
#
# The picker: Ctrl-P (:files) the files under the working directory,
# :buffers the buffers; typing narrows it (the letters in order), Up Down
# choose, Enter takes one.  pick-from opens one on a script's list.
#
# The quickfix list (places to go through): gr (the word's references),
# :grep RE [PATH...], :cdiag (the diagnostics); :copen :cclose :clist :cn
# :cp :cc [N] :cfirst :clast (Enter on a line of its window goes there).
#
# Commands: :w [FILE]  :q  :q!  :wq  :x  :qa  :wa  :e FILE  :e!  :sp [FILE]
# :earlier [N|Ns|Nm|Nh|Nd]  :later [...]  :undolist (the undo tree's branches)
# :vs [FILE]  :close  :only  :res [N]  :vert CMD  :bn  :bp  :b N  :ls  :N (to line N)
# :[range]s/re/text/[g]  :[range]d  :[range]> :[range]<  :noh  :set ts=N sw=N et noet nu nonu
# ai noai hls nohls is nois.  The last search's matches are highlighted
# (:noh until the next search); while / or ? is typed the matches of what
# is typed so far are, and the cursor shows the next.  A range is N, N,M, . $ or %.
#
# Files ending in .sl are highlighted as L2: comments, strings, numbers,
# the language's keywords and the names being defined.  lev reads them as
# `l2 lsp` does (libs/l2lsp.sl): the stack after the token at the cursor
# is shown under the windows (:set nostack hides it), K shows the word at
# the cursor's effect, place and comment, gd goes to its definition
# (Ctrl-O back), :expand shows what the line's macros expand to, :fix applies the compiler's fix on the line (a name it
# suggests), :rename NEW renames the word at the cursor in the L2
# buffers open, :fmt formats the buffer, and the compiler checks it in the
# background when the typing pauses (:check at once; ]d [d go to the
# diagnostics; --compiler PATH names the compiler, the tree's l2s by
# default).
#
# Programs in windows, on pseudo-terminals (their output drawn on a screen,
# libs/vt.sl, in their colours, the buffer's text the lines that went off
# it and the screen): :term [CMD] (a shell, or sh -c CMD), :repl
# [FILE] (the compiler's REPL), :run (the L2 file built and run), :test
# [ARGS] (`l2 test`); :[range]send types the lines (the definition at the
# cursor without a range) to the REPL's window, starting one.  In such a window i a I A o O type to the program (Esc
# back to normal mode, Ctrl-\ sends an Esc) and Enter on a line naming a
# place (FILE:LINE[:COL], as the compilers' errors do) goes there.  :doc
# [WORD] shows a word's effect, place, comment and source in a window.
#
# Scripting, in L2: lev is built with libl2s's eval and its word table, so
# eval'd code calls the editor's own words.  At start (on a terminal) lev
# evaluates ~/.config/lev/init.sl ($LEV_INIT, or $XDG_CONFIG_HOME/lev/),
# then ~/.config/lev/plugins/*.sl; -u FILE evaluates FILE instead (-u NONE:
# nothing).  :source FILE evaluates a file, :l2 CODE a line; the maps,
# commands and timers a script makes are its own (sourced again, it
# replaces them; :unload FILE, or an error in it, takes them away and puts
# back the ones they replaced).  A script maps keys and defines commands
# with quotations:
#
#   "<C-t>" q( "now" message ) nmap        # nmap vmap omap: normal, visual, motion
#   "hello" q( cmd-arg message ) command   # :hello ARG
#   500 q( ... ) after                     # once, in 500 ms (on a terminal)
#
#   "write" q( ... ) on                    # after a write; "open": a file first shown
#   "win" mode-define                      # a mode: its keys first, then normal mode's
#   "win" "h" q( ... ) mode-map            # (Esc, or mode-leave, leaves it)
#   "<C-w>m" q( "win" mode-enter ) nmap    # mode names the mode; keys types keys
#
# and edits with cursor cursor! insert delete buf-text line-text
# line-count cur-line buf-path message error popup, shows text with pane
# (NAME TEXT) and runs a program with run (CMD), in windows (and any other
# word of the editor's).  What a script prints is shown as a message; an error
# thrown in one (except.sl) is reported and the editor goes on.

flags "--no-dce --word-table -l ../build/libl2.a -l c"

import ../libs/tui.sl
import ../libs/tui_ev.sl
import ../libs/text.sl
import ../libs/vt.sl
import ../libs/l2lsp.sl
import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import diff.sl
import smap.sl
import fs.sl
import hma.sl
import quot.sl
import unicode.sl
import regex.sl
import evloop.sl
import pty.sl
import poll.sl
import except.sl
import time.sl

extern eval 2 0
extern eval_file 2 0
extern l2_eval_last_failed 0 1
extern l2_words_mark 0 1
extern l2_words_forget 2 1
extern setenv 3 1

const M_NORMAL 0
const M_INSERT 1
const M_VISUAL 2
const M_VLINE 3
const M_CMD 4
const M_VBLOCK 5

# What a motion covers with an operator: up to the position (not
# included), up to it and the character there, or whole lines.
const MK_EXCL 0
const MK_INCL 1
const MK_LINE 2

# The keymaps: what keys do in normal mode, the motions (normal and visual
# mode, and after an operator), visual mode's own.
const KM_NORMAL 0
const KM_MOTION 1
const KM_VISUAL 2
const KM_COUNT 3

# How many options :set has.
const OPT_COUNT 21

# The highlighting's classes (L2's lexical ones, a language server's tokens).
const HL_TEXT 0
const HL_COMMENT 1
const HL_STRING 2
const HL_NUMBER 3
const HL_KEYWORD 4
const HL_NAME 5
const HL_EFFECT 6
const HL_MACRO 7
const HL_CT 8
const HL_ASM 9
const HL_LOCAL 10

# A language server's state.
const LS_OFF 0                  # not running (not started yet, or stopped)
const LS_INIT 1                 # started: initialize sent, not answered yet
const LS_READY 2
const LS_DEAD 3                 # it ended: started again after a pause
const LS_FAILED 4               # not found, or ended too often: not started again but by :lsp restart

# What a request was for: what its answer does.
const LQ_INIT 1
const LQ_SYNC 2
const LQ_HOVER 3
const LQ_DEF 4
const LQ_DECL 5
const LQ_REFS 6
const LQ_COMPLETE 7
const LQ_SIG 8
const LQ_RENAME 9
const LQ_ACTION 10
const LQ_RESOLVE 11
const LQ_EXEC 12
const LQ_FORMAT 13
const LQ_HINTS 14
const LQ_SEM 15
const LQ_DSYM 16
const LQ_WSYM 17
const LQ_SHUTDOWN 18

# The modes a map of the : commands (:nmap :inoremap ...) is in: normal,
# visual, after an operator, insert, the command line.
const XM_N 1
const XM_V 2
const XM_O 4
const XM_I 8
const XM_C 16

# Layout nodes: a window, or nodes above one another (rows) or side by
# side (columns).
const NK_WIN 0
const NK_ROWS 1
const NK_COLS 2

# The least height of a window (a line of text and its status line) and
# its least width.
const WIN_MIN_H 2
const WIN_MIN_W 1

struct Buf
    field tb 8                  # the text (text.sl)
    field last 8                # where its last change was: undo puts the cursor there
    field hl_line 8             # the highlighting state cached: a line (-1: none) and its state
    field hl_state 8
    field hl_marks 8            # the states at every 256th line, as far as known (a dyn_arr)
    field hl_dirty 8            # where the first change since is, plus 1 (0: none)
    field marks 8               # a-z, then the last selection's two ends: text.sl marks, 0 for unset (28 cells)
    field vmode 8               # the last selection's visual mode (gv)
    field diags 8               # the compiler's diagnostics (a dyn_arr of Diag records)
    field diag_chg 8            # the changes the text had when they were made, -1 for none
    field term 8                # a terminal's buffer: its Term record (0: a file's buffer)
    field name 8                # a name shown instead of the file's (a string; 0: none)
    field namen 8
    field lastpos 8             # where the cursor was when a window last left it
    field lastins 8             # where insert mode last ended (gi; -1: not yet)
    field ro 8                  # 1: opened with -R (:w refused, :w! writes)
    field rec_seq 8             # the change its recovery copy has (-1: none written)
    field rec_on 8              # 1 while this lev keeps a recovery copy of it
    field dir 8                 # a directory's listing: the directory (an absolute path; 0: not one)
    field dirn 8
    field seen 8                # 1 once a window showed it (the open hooks ran)
    field folds 8               # its folds (a dyn_arr of Fold records; 0: none yet)
    field git_base 8            # its file as git's index has it (a string; 0: not in an index)
    field git_basen 8
    field git_state 8           # 0: git not asked yet; 1: asked
    field git_signs 8           # each line's sign (GS_...; a dyn_arr, 0: none) and the
    field git_chg 8             # ... changes the text had when they were made (-1: none)
    field lsp 8                 # its document in a language server (an Ldoc; 0: none)
end

const GS_ADD 1                  # the line added
const GS_CHANGE 2               # changed
const GS_DEL 3                  # lines deleted after it
const GS_DEL_TOP 4              # lines deleted before it (the first)

# Another cursor (besides the window's): its place, its selection's other
# end (a mark; 0: none), the column j and k keep, its unnamed register (a
# strbuf; 0: the main one's) and that register's kind.
struct Mc
    field pos 8
    field anchor 8
    field want 8
    field reg 8
    field regl 8
end

# A tab page: its windows and their layout, and the current one, while
# another tab page is the editor's.
struct Tab
    field root 8
    field wins 8
    field win 8
end

# A fold: lines shown as one while it is closed, from the line its first
# mark is on to the line its second is on (marks at the lines' starts, so
# they move with the text).
struct Fold
    field m1 8
    field m2 8
    field closed 8
end

# A program on a pseudo-terminal, its output drawn on its screen (vt.sl),
# the buffer's text the lines that went off it, then the screen's.
struct Term
    field pid 8
    field fd 8                  # the master (-1 once its output ended)
    field w 8                   # the loop's watchers of the master and of the program's end
    field cw 8
    field vt 8                  # its screen (vt.sl)
    field hist 8                # where in the buffer the screen's text starts (the lines before went off it)
    field scr 8                 # the screen's text as the buffer has it, and the cursor's offset in it
    field scrn 8
    field scur 8
    field code 8                # the exit code, once it ended (done 1)
    field done 8
    field rows 8                # the size the program was told
    field cols 8
    field wait 8                # without a terminal: the milliseconds to wait for output next
end

# A diagnostic: where (line and column from 0, the length in bytes), how
# bad (1 error, 2 warning, 3 a note) and its message (a string it owns).
struct Diag
    field line 8
    field col 8
    field len 8
    field sev 8
    field msg 8
    field msgn 8
    field fline 8               # the compiler's fix: where (line, column, length) and
    field fcol 8                # what goes there (a string; 0: none)
    field flen 8
    field frep 8
    field frepn 8
end

# An entry of the quickfix list: a place (the file, line and column from
# 1) and its text (strings it owns).
struct Qf
    field path 8
    field pathn 8
    field line 8
    field col 8
    field text 8
    field textn 8
end

# A map the : commands made: keys typed in a mode (XM_...) and the keys
# typed in their place (dyn_arrs), each as written (strings it owns).
struct Xmap
    field mode 8
    field lhs 8
    field rhs 8
    field lt 8
    field ltn 8
    field rt 8
    field rtn 8
    field nore 8                # 1: no map applies to the keys typed in their place
end

struct Win
    field buf 8
    field cur 8                 # the cursor: a mark of the buffer's text
    field want 8                # the column j and k keep (-1: the line's end)
    field top 8                 # the first line shown
    field left 8                # the first column shown
    field row 8                 # where it is on the screen: its text, its status line below
    field col 8
    field h 8
    field w 8
    field node 8                # its layout node
    field alt 8                 # the buffer it showed before (Ctrl-^, :e #; 0: none)
end

struct Node
    field kind 8
    field win 8
    field kids 8                # the children (a dyn_arr), for rows and columns
    field up 8                  # the parent, 0 for the root
    field wt 8                  # its share of the parent's height (rows) or width (columns)
    field row 8                 # where layout put it: its first row and column, its height
    field col 8                 # and its width
    field h 8
    field w 8
end

global g_scr
global g_bufs                   # every buffer (a dyn_arr)
global g_wins                   # every window
global g_win                    # the current one
global g_root                   # the layout's root node
global g_mode
global g_quit
global g_headless
global g_loop
global g_msg                    # the message under the windows (a strbuf)
global g_argx                   # ex-arg's argument with ~ made the home directory (a strbuf)
global g_failed                 # 1 after an error or a motion that could not move (a macro stops)
global g_script_depth           # how many scripts are running, one inside another
global g_play_depth             # how many macros are being played, one inside another
global g_msg_err
global g_cmd                    # the command line (a tui_input)
global g_cmdkind                # ':', '/' or '?'
global g_hist                   # the command lines before (a strlist), and where Up is
global g_hist_at
global g_count                  # the count typed (0: none)
global g_op                     # the operator waiting for a motion (its key), 0 for none
global g_opcount
global g_opreg
global g_pend                   # the keys of a mapping not complete yet (a dyn_arr)
global g_charq                  # the word a character goes to next (f t r m ' " q @), or 0
global g_charq_arg
global g_maps                   # the keymaps: a smap each (keys -> quotation)
global g_prefs                  # each keymap's prefixes (a smap each)
global g_umodes                 # the scripts' modes: name -> keymap (a smap)
global g_umode                  # the script's mode the editor is in (its keymap), or 0
global g_umode_label            # "-- NAME --" (a strbuf)
global g_mkind                  # the motion's kind (MK_...)
global g_keepwant               # 1 after j, k: the column kept
global g_want_end               # 1 after $
global g_regs                   # the registers: unnamed, a-z (strbufs), and their kinds
global g_reglines
global g_regsel                 # the register a command uses ("x), -1 for none
global g_regapp                 # 1: "A-"Z, the register is appended to
global g_yanking                # 1 while a yank puts its text in a register ("0 too)
global g_clip_tool              # the system clipboard's program (clip-tool; 0: not looked for yet)
global g_ic                     # 1: searches ignore case (:set ignorecase), but for a capital
global g_scs                    # ... typed with smartcase
global g_clip_unnamed           # 1: what has no register goes to the clipboard (:set clipboard=unnamed)
global g_keyseq                 # what key-bytes made (a strbuf; 0 until the first)
global g_sub_re                 # :s's last pattern and replacement (strbufs, 0 until the first)
global g_sub_rep
global g_ins_count              # a count before i a I A o O: the text typed that many times (at Esc)
global g_ins_mark               # ... where the typing began (a mark), and how: 0 text, 1 lines
global g_ins_kind
global g_creg                   # 1 after Ctrl-R in insert mode: the next key names a register
global g_cc                     # the command line's completions (a string list of copies; 0: none)
global g_cc_i                   # ... the one shown, where the word they replace starts, and
global g_cc_start               # ... the text after the cursor then (a string)
global g_cc_tail
global g_cc_tailn
global g_cc_pa                  # the prefix the candidates are gathered for
global g_cc_pn
global g_jumped                 # 1 after a jump (jump-push): the folds where it lands opened
global g_layout                 # the files' windows: 0 one, 1 -o, 2 -O, 3 -p
global g_startcmds              # the -c and +CMD commands (a strlist)
global g_first                  # +N's line (-1: none; 0: +, the last)
global g_startpat               # +/PAT's pattern (0: none)
global g_startpatn
global g_argbufs                # the files' buffers, in their order
global g_ro                     # -R
global g_rec_keep               # 1: lev ends on a signal, its recovery copies kept
global g_rec_timer              # the timer that writes the recovery copies after a pause
global g_sort_how               # :sort's flags: 1 n, 2 i, 4 u
global g_sub_flags              # ... and its flags: 1 g, 2 i, 4 I, 8 c, 16 n, 32 e
global g_sub_prev               # (a strbuf: the replacement as it is made)
global g_sub_set                # 1 once there is a :s to do again
global g_sub_count              # :s's count after its flags (0 for none)
global g_sx_one                 # the replacement's case: \u \l (1, 2) for the next byte,
global g_sx_all                 # \U \L for the rest
global g_sc_re                  # while :s with c asks: its regex (0 when it does not)
global g_sc_pos                 # ... where it looks next
global g_sc_l2                  # ... its range's last line
global g_sc_lastl               # ... the line of the last match
global g_sc_cnt                 # ... the replacements and their lines
global g_sc_nl
global g_sc_s                   # ... the match asked about
global g_sc_e
global g_sc_rep                 # ... its replacement (a strbuf)
global g_sc_all                 # ... 1 after a
global g_sc_grp                 # ... 1 when its undo group is open
global g_search                 # the last search (a strbuf) and its direction
global g_sdir
global g_vanchor                # visual mode's other end (a mark)
global g_tabstop
global g_sw
global g_expand                 # spaces for Tab
global g_autoindent
global g_ai_line                # the line autoindent indented in this insert, -1 for none
global g_number
global g_dot                    # the keys of the last change
global g_rec                    # the keys of the command being typed
global g_replay                 # > 0 while . plays keys
global g_isdot                  # 1 while the command is .
global g_changes                # changes made to any text (the listeners count)
global g_keywords               # keyword?'s words (an smap), made when first asked
global g_changes_at             # ... when the command began
global g_group_tb               # the text a command's undo group is open on
global g_incmd                  # 1 between a command's first key and its end
global g_cmds                   # the : commands (a smap: name -> quotation)
global g_ra                     # a : command's range (lines, -1 for none), its !, its argument
global g_rb
global g_bang
global g_arg
global g_argn
global g_last_f                 # the last f F t T and its character, for ; and ,
global g_last_fc
global g_macro                  # the register being recorded into (1-26), 0 for none
global g_macro_keys             # its keys
global g_macros                 # the macros: a dyn_arr of keys per register
global g_last_macro
global g_pasting                # 1 between the paste markers
global g_paste_normal           # 1 while a paste begun in normal mode goes in
global g_hl                     # each byte's class while a line is drawn (a strbuf)
global g_ctrlw                  # 1 after Ctrl-W
global g_vert                   # 1 while :vert runs its command (side by side, the width)
global g_tstart                 # a text object's start (-1: the motion is not one)
global g_compiler               # the compiler the checks run (a path)
global g_compiler_n
global g_ana_buf                # the buffer l2lsp.sl's analysis is of, and its changes then
global g_ana_chg
global g_ana_path               # the path and text it was given (kept while it lives)
global g_ana_pathn
global g_ana_text
global g_ana_textn
global g_popup                  # the text K shows over the windows (a strbuf; empty: none)
global g_owned                  # what scripts registered (maps, commands, timers): records, oldest first
global g_owner                  # the script being sourced (a real path), whose they are; 0 for none
global g_owner_n
global g_jumps                  # the jump list: buffer and mark pairs (a dyn_arr), oldest first
global g_jidx                   # the entry Ctrl-O and Ctrl-I are at (the list's length: none)
global g_jump                   # 1 while a motion that is a jump runs
global g_chk_pid                # the check running: the compiler's pid (0: none), its output
global g_chk_fd
global g_chk_out
global g_chk_buf                # ... the buffer, the changes the text had, the copy checked
global g_chk_chg
global g_chk_path
global g_chk_pathn
global g_chk_code               # ... its exit code
global g_chk_w                  # ... the loop's watchers of its output and its end
global g_chk_cw
global g_changed_at             # when a text last changed (monotonic_ns)
global g_hooks                  # the scripts' hooks (on): records of an event's name and a quotation
global g_stk_timer              # the redraw after a pause, for the stack line of a big text
global g_autocheck              # 1: L2 files are checked as they change (:set check)
global g_eval_ready             # 1 once the eval session has the libraries scripts use
global g_run_out                # where :run builds programs (a path; 0: not yet)
global g_run_out_n
global g_init                   # -u's file (a path; 0: the default; "NONE": none)
global g_init_n
global g_cap_fd                 # while a script runs: the file its output goes to,
global g_cap_out                # ... and the editor's own stdout and stderr
global g_cap_err
global g_cap_depth              # (captures nest: the outermost one reads)
global g_showstack              # 1: the stack at the cursor shown under the windows (:set stack)
global g_stk_text               # the stack shown: its text, and the buffer, changes and position
global g_stk_n
global g_stk_buf
global g_stk_chg
global g_stk_pos
global g_keydocs                # what the keys do, for the help: doc-key's records, in order
global g_cmddocs                # what the : commands do: doc-cmd's records, in order
global g_defkeys                # the keymaps as lev starts with them (a smap each), and the
global g_defcmds                # ... : commands: the help tells the ones a script changed
global g_userdocs               # the scripts' descriptions (key-doc, command-doc): an smap of strbufs
global g_help_topics            # the help's topics: records of a name, a line for the index, a word
global g_help                   # the help's buffer (0: not made yet), and the topic it shows
global g_help_topic
global g_help_hist              # the topics before (Ctrl-O): topic and cursor pairs (a dyn_arr)
global g_help_anchors           # while a topic is made for a lookup: its keys' lines (an smap), or 0
global g_help_win               # the window the help took over (0: none), and what it showed:
global g_help_prev              # ... the buffer, the cursor, the top line, the first column
global g_help_pos               # ... and the column j and k keep
global g_help_top
global g_help_left
global g_help_want
global g_hls                    # 1: the last search's matches highlighted (:set hls)
global g_hls_on                 # 0 after :noh, until the next search
global g_incsearch              # 1: the matches shown, the cursor at the next, while / or ? is typed
global g_is_pos                 # where the cursor was when / or ? began (-1: not searching)
global g_hl_pat                 # the pattern hl-regex compiled (a strbuf), and the regex (0: none)
global g_hl_re
global g_shl                    # the matches on the line being drawn: start and end pairs (a dyn_arr)
global g_bi                     # an insert on many lines (visual block's I A c): 1 while it runs,
global g_bi_l1                  # ... its lines, the column (-1: each line's end),
global g_bi_l2
global g_bi_col
global g_bi_pad                 # ... 1: shorter lines padded with spaces to the column,
global g_bi_start               # ... and where the text typed starts (a mark)
global g_bi_first               # ... 1: at each line's first non-blank
global g_cmp                    # insert mode's completion: the candidates (a strlist; 0: none),
global g_cmp_i                  # ... the one in the text (-1: what was typed),
global g_cmp_start              # ... where the word starts, and what was typed (a strbuf)
global g_cmp_typed
global g_qf                     # the quickfix list: Qf records (a dyn_arr), the entry it is at,
global g_qf_i
global g_qf_buf                 # ... its buffer (0: not made yet), and what made it (a strbuf)
global g_qf_title
global g_mc                     # the other cursors (Mc records), their window and buffer
global g_mc_win
global g_mc_gen                 # counts mc-clear's (a replay stops when they go)
global g_mc_buf
global g_mc_keys                # the keys of the command, to run again at each
global g_mc_mode0               # the mode it started in
global g_mc_grp                 # the text whose group of a command at every cursor is open (0: none)
global g_mc_play                # 1 while the others run it
global g_mc_skip                # 1: the command made or moved cursors (not run again)
global g_mc_pat                 # what Ctrl-N looks for (a strbuf), and 1 for a whole word
global g_mc_whole
global g_mc_word                # the word the main cursor's completion chose
global g_mc_draw                # drawing: 1 in the cursors' window, their places (sorted) and
global g_mc_dpos                # ... their selections (start, end pairs)
global g_mc_dsel
global g_tabs                   # the tab pages (Tab records; empty while there is one) and the
global g_tab                    # ... current one's index
global g_tab_ends               # where each tab's label ends on the tab line (for the mouse)
global g_allw                   # all-wins's list
global g_mouse                  # 1: the mouse clicks, drags and scrolls (:set mouse)
global g_mdrag                  # what the button down drags: 0 nothing, 1 a selection, 2 a status
global g_mdrag_win              # ... line, 3 a separator; and the window
global g_session                # -S's session (a string; 0: none)
global g_session_n
global g_ses                    # a session being made again: the frames of its windows (a dyn_arr)
global g_git                    # 1: the lines changed since git's index marked in the gutter
global g_pick                   # the picker: its candidates (a strlist of new strings; 0: closed),
global g_pick_q                 # ... what was typed (a strbuf), the candidates that match it
global g_pick_hits              # ... (indexes, the best first; a dyn_arr), the one chosen,
global g_pick_sel
global g_pick_fn                # ... the quotation Enter calls with it [*, addr | len] -> [*],
global g_pick_title             # ... and the box's title (a strbuf)
global g_xmaps                  # the maps :map and its kin made (Xmap records, oldest first)
global g_noremap                # > 0 while a nore map's keys are typed: no map applies to them
global g_maprun                 # > 0 while a map's keys are typed: . and q keep the ones typed
global g_xheld                  # 1: g_pend is held for a map (when it is none, typed again without one)
global g_xskip                  # 1: the next key is looked up without the maps
global g_ipend                  # the keys insert mode or the command line holds for a map (a dyn_arr)
global g_map_timer              # ... typed as they are after a second (a watcher; 0: none)
global g_oldcwd                 # the working directory before :cd (a string; 0: none)
global g_oldcwd_n
global g_addr0                  # 1: a : command's last line was given as 0 (:0put: above the first)

#push [*, cell | x] -> [*]
# Pushes x onto the dyn_arr the cell holds (the cell gets the array back:
# it moves as it grows).
word push over @ swap da_push ! end

# ---------------------------------------------------------------------------
#  Messages
# ---------------------------------------------------------------------------

#say [*, addr | len] -> [*]
# Shows the text under the windows.
word say g_msg @ strbuf_reset -rot strbuf_append drop g_msg_err 0 ! end

#say-err [*, addr | len] -> [*]
# Shows the text as an error.
word say-err say g_msg_err 1 ! g_failed 1 ! end

#say-str [*, addr | len] -> [*]
# Shows the text and frees it.
word say-str 2dup say str_free end

#say-err-str [*, addr | len] -> [*]
# Shows the text as an error and frees it.
word say-err-str 2dup say-err str_free end

# ---------------------------------------------------------------------------
#  The current window, its buffer, positions and lines
# ---------------------------------------------------------------------------

#cbuf [*] -> [* | buf]
word cbuf g_win @ Win.buf@ end

#ctb [*] -> [* | tb]
word ctb g_win @ Win.buf@ Buf.tb@ end

#cpos [*] -> [* | pos]
# The cursor.
word cpos g_win @ Win.cur@ tb_mark_pos end

#cpos! [* | pos] -> [*]
# Moves the cursor (kept in the text).
word cpos! 0 max ctb tb_len min g_win @ Win.cur@ swap tb_mark_set end

#tlen [*] -> [* | n]
word tlen ctb tb_len end

#nlines [*] -> [* | n]
# The lines shown: a newline at the very end ends the last line (it does
# not start another).
word nlines
    ctb dup tb_line_count swap
    dup tb_len dup 0 > if 1 - tb_byte 10 == if 1 - end else 2drop end
    1 max
end

#line-of [* | pos] -> [* | line]
word line-of ctb swap tb_line_of end

#lstart [* | line] -> [* | pos]
word lstart ctb swap tb_line_start end

#lend [* | line] -> [* | pos]
# Where the line's text ends (its newline).
word lend ctb swap tb_line_end end

#ltext [* | line] -> [*, addr | len]
# The line's text, a new string.
word ltext ctb swap tb_line end

#cline [*] -> [* | line]
word cline cpos line-of end

#blank-line? [* | line] -> [* | flag]
word blank-line? dup lend swap lstart == end

#visual? [*] -> [* | flag]
# Whether the editor is in visual mode (characters, lines or a block).
word visual? g_mode @ M_VISUAL == g_mode @ M_VLINE == or g_mode @ M_VBLOCK == or end

#count1 [*] -> [* | n]
# The count, 1 for none.
word count1 g_count @ 1 max end

# ---------------------------------------------------------------------------
#  Characters in a line: grapheme clusters, columns
# ---------------------------------------------------------------------------

#g-next [*, addr, len | off] -> [* | off]
# The offset after the character at off (len at the end).
word g-next
    with a n off in
        off @ n @ >= if n @ ret end
        a @ off @ + n @ off @ - grapheme_len off @ +
    end
end

#g-prev [*, addr, len | off] -> [* | off]
# The start of the character before off (0 at the start).
word g-prev
    0 with a n off p in
        off @ 0 <= if 0 ret end
        begin
            a @ n @ p @ g-next
            dup off @ >= if drop p @ ret end
            p swap !
        again
    end
end

#g-width [*, addr, len, off | col] -> [* | w]
# The columns the character at off takes when it starts at col: a tab
# goes to the next tab stop, a control character shows as ^X.
word g-width
    with a n off col in
        a @ off @ + c@
        dup 9 == if drop g_tabstop @ col @ g_tabstop @ % - ret end
        dup 32 < swap 127 == or if 2 ret end
        a @ off @ + a @ n @ off @ g-next off @ - grapheme_width 1 max
    end
end

#off-col [*, addr, len | off] -> [* | col]
# The column the character at off starts at.
word off-col
    0 0 with a n off p col in
        while p @ off @ < p @ n @ < and do
            col a @ n @ p @ col @ g-width col @ + !
            p a @ n @ p @ g-next !
        end
        col @
    end
end

#col-off [*, addr, len | col] -> [* | off]
# The character at column col (the one covering it), n past the end.
word col-off
    0 0 with a n want p col in
        while p @ n @ < do
            a @ n @ p @ col @ g-width col @ +
            dup want @ > if drop p @ ret end
            col swap !
            p a @ n @ p @ g-next !
        end
        n @
    end
end

#cur-col [*] -> [* | col]
# The cursor's column.
word cur-col
    cline dup ltext rot lstart
    with a n ls in a @ n @ cpos ls @ - off-col a @ n @ str_free end
end

#first-nonblank [* | line] -> [* | pos]
# The line's first character that is not a space or a tab.
word first-nonblank
    dup ltext rot lstart
    0 with a n ls i in
        while i @ n @ < do
            a @ i @ + c@ dup 32 != swap 9 != and if break end
            i i @ 1 + !
        end
        a @ n @ str_free
        ls @ i @ +
    end
end

#last-char [* | line] -> [* | pos]
# The start of the line's last character (its start when it is empty).
word last-char
    dup ltext rot lstart
    with a n ls in a @ n @ a @ n @ n @ g-prev ls @ + a @ n @ str_free nip nip end
end

#cur-cluster-width [*, addr, len | off] -> [* | w]
# The columns of the grapheme cluster at off in the line's text (a new
# string, freed; 1 for a control character or the line's end).
word cur-cluster-width
    with a n off in
        off @ n @ < if a @ off @ + c@ 32 >= else 0 end if
            a @ off @ + a @ n @ off @ g-next off @ - grapheme_width 1 max
        else 1 end
        a @ n @ str_free
    end
end

#next-char [* | pos] -> [* | pos]
# The position after the character at pos, in its line (the line's end
# at most).
word next-char
    dup line-of dup ltext rot lstart
    with p a n ls in
        a @ n @ p @ ls @ - g-next ls @ +
        a @ n @ str_free
    end
end

#prev-char [* | pos] -> [* | pos]
# The start of the character before pos in its line (the line's start at
# least).
word prev-char
    dup line-of dup ltext rot lstart
    with p a n ls in
        a @ n @ p @ ls @ - g-prev ls @ +
        a @ n @ str_free
    end
end

#clamp-normal [*] -> [*]
# In normal mode the cursor is on a character: not past the line's last
# one, not past the last line.
word clamp-normal
    cline nlines >= if nlines 1 - last-char cpos! end
    cline dup lstart swap lend
    with ls le in
        cpos le @ >= le @ ls @ > and if cline last-char cpos! end
    end
end

#goto-col [*, line | col] -> [* | pos]
# The position on the line at the column (want: -1 for the line's end),
# on a character outside insert mode.
word goto-col
    with l c in
        l @ ltext l @ lstart
        with a n ls in
            c @ 0 < if n @ else a @ n @ c @ col-off end
            g_mode @ M_INSERT != g_op @ 0 == and if
                dup n @ >= n @ 0 > and if drop a @ n @ n @ g-prev end
            end
            ls @ +
            a @ n @ str_free
        end
    end
end

#set-want [*] -> [*]
# The column j and k keep: the cursor's.
word set-want g_win @ g_want_end @ if -1 else cur-col end Win.want! end

# ---------------------------------------------------------------------------
#  Buffers and windows
# ---------------------------------------------------------------------------

#buf-new [* | tb] -> [* | buf]
# A buffer of the text; its changes counted and the last one's place kept.
word buf-new
    Buf.size halloc
    with tb b in
        b @ tb @ Buf.tb!
        b @ 0 Buf.last!
        b @ 0 Buf.hl_line! b @ 0 Buf.hl_state! b @ 0 Buf.hl_marks! b @ 0 Buf.hl_dirty!
        b @ 240 halloc dup 240 0 memset Buf.marks!
        b @ 4 da_new Buf.diags! b @ -1 Buf.diag_chg!
        b @ 0 Buf.term! b @ 0 Buf.name! b @ 0 Buf.namen! b @ 0 Buf.seen! b @ 0 Buf.folds!
        b @ 0 Buf.dir! b @ 0 Buf.dirn! b @ 0 Buf.lastpos! b @ -1 Buf.lastins! b @ -1 Buf.rec_seq! b @ 0 Buf.rec_on! b @ 0 Buf.ro!
        b @ 0 Buf.git_base! b @ 0 Buf.git_basen! b @ 0 Buf.git_state! b @ 0 Buf.git_signs! b @ -1 Buf.git_chg!
        b @ 0 Buf.lsp!
        b @ buf-listen
        g_bufs b @ push
        b @
    end
end

#buf-listen [* | buf] -> [*]
# The buffer's text tells it of its changes: their place kept, the
# highlighting told, the changes counted.
word buf-listen
    with b in
        b @ Buf.tb@ q( b | b @ Buf.lsp@ if b @ 4 pick 4 pick 4 pick 4 pick lsp-changed end 2drop drop dup b @ swap Buf.last! b @ swap hl-touch g_changes g_changes @ 1 + ! g_changed_at monotonic_ns ! ) tb_listen
    end
end

#buf-retext [*, buf | tb] -> [*]
# The buffer's text replaced by another (the old one freed): the windows
# on it at its start, its marks a-z unset, its places in the jump list
# kept where they were (as far as the new text goes).
word buf-retext
    with b tb in
        all-wins
        with ws in
            ws @ da_len upto
                ws @ swap da_get
                dup Win.buf@ b @ == if dup Win.buf@ Buf.tb@ over Win.cur@ tb_mark_free dup 0 Win.cur! end
                drop
            end
        end
        28 upto 8 * b @ Buf.marks@ + dup @ if b @ Buf.tb@ over @ tb_mark_free end 0 ! end
        # (the jump list's marks go with the old text: new ones in the new)
        g_jumps @ da_len 2 / upto
            2 *
            with i in
                g_jumps @ i @ da_get b @ == if
                    g_jumps @ tb @ g_jumps @ i @ 1 + da_get tb_mark_pos 0 tb_mark_new i @ 1 + da_set
                end
            end
        end
        g_group_tb @ b @ Buf.tb@ == if g_group_tb 0 ! end
        g_mc_buf @ b @ == if mc-clear end
        # (a selection in the old text: let go)
        g_vanchor @ cbuf b @ == and if g_vanchor 0 ! visual? if g_mode M_NORMAL ! end end
        b @ folds-clear
        b @ Buf.tb@ tb_free
        b @ tb @ Buf.tb!
        b @ 1 Buf.hl_dirty!
        b @ buf-listen
        b @ lsp-retext
        g_changes g_changes @ 1 + !
        all-wins
        with ws in
            ws @ da_len upto
                ws @ swap da_get
                dup Win.buf@ b @ == if dup tb @ 0 0 tb_mark_new Win.cur! dup 0 Win.top! dup 0 Win.left! end
                drop
            end
        end
    end
end

#buf-name [* | buf] -> [*, addr | len]
# Its file, "[No Name]" for none.
word buf-name
    dup Buf.name@ if dup Buf.name@ swap Buf.namen@ ret end
    Buf.tb@ tb_path dup 0 == if 2drop "[No Name]" end
end

#buf-find [*, addr | len] -> [* | buf]
# The buffer of the file, 0 for none.
word buf-find
    with a n in
        g_bufs @ da_len upto
            g_bufs @ swap da_get
            dup Buf.tb@ tb_path a @ n @ streq if ret end
            drop
        end
        # (the same file by another path)
        a @ n @ realpath 0 != if 2drop 0 ret end
        with ra rn in
            g_bufs @ da_len upto
                g_bufs @ swap da_get
                dup Buf.tb@ tb_path dup if realpath 0 == else 2drop 0 0 0 end
                if
                    with pa pn in pa @ pn @ ra @ rn @ streq pa @ pn @ str_free end
                    if ra @ rn @ str_free ret end
                else
                    2drop
                end
                drop
            end
            ra @ rn @ str_free
        end
        0
    end
end

#dir? [* | buf] -> [* | flag]
# Whether the buffer is a directory's listing.
word dir? dup if Buf.dir@ 0 != end end

#dir-listing [*, addr | len] -> [*, addr, len | ok]
# A directory's listing as a buffer shows it: ../, the directories (with
# a / after them), then the files, by name; a new string.
word dir-listing
    with a n in
        a @ n @ listdir
        dup 0 < if drop 0 0 0 ret end
        256 strbuf_new "../\n" strbuf_append
        256 strbuf_new
        with dl ds fs in
            dl @ dl_len upto
                with i in
                    dl @ i @ dl_name
                    with na nn in
                        dl @ i @ dl_type
                        dup DT_DIR == if drop 1 else
                            dup DT_UNKNOWN == swap DT_LNK == or if
                                a @ n @ na @ nn @ path_join 2dup is_dir? -rot str_free
                            else 0 end
                        end
                        if ds @ na @ nn @ strbuf_append "/\n" strbuf_append drop
                        else fs @ na @ nn @ strbuf_append 10 strbuf_append_char drop end
                    end
                end
            end
            dl @ dl_free
            ds @ fs @ strbuf_str strbuf_append drop
            fs @ strbuf_free
            ds @ strbuf_detach 1
        end
    end
end

#dir-load [*, buf, addr | len] -> [* | buf]
# The directory's listing (an absolute path) in the buffer (read again),
# or in a new one for 0; 0 when it cannot be read.
word dir-load
    with b a n in
        a @ n @ dir-listing not if 2drop 0 ret end
        with la ln in
            la @ ln @ tb_from dup tb_mark_saved
            b @ if
                b @ Buf.dir@ b @ Buf.dirn@ str_free b @ Buf.name@ b @ Buf.namen@ str_free
                b @ swap buf-retext
            else
                buf-new b swap !
            end
            la @ ln @ str_free
        end
        a @ n @ str_copy b @ swap Buf.dirn! b @ swap Buf.dir!
        a @ n @ "/" ends_with? if a @ n @ str_copy else a @ n @ "/" str_cat end
        b @ swap Buf.namen! b @ swap Buf.name!
        b @
    end
end

#dir-buf [*, addr | len] -> [* | buf]
# The buffer of a directory's listing: the one already made (read again)
# or a new one; when it cannot be read, the current buffer (an empty one
# at the start).
word dir-buf
    path_abs
    with a n in
        0
        g_bufs @ da_len upto
            g_bufs @ swap da_get
            dup dir? if dup Buf.dir@ over Buf.dirn@ a @ n @ streq else 0 end
            if nip break end drop
        end
        a @ n @ dir-load
        dup 0 == if
            drop "cannot read the directory " a @ n @ str_cat say-err-str
            g_win @ if cbuf else "" tb_from buf-new end
        end
        a @ n @ str_free
    end
end

#buf-open [*, addr | len] -> [* | buf]
# The buffer of the file (one already open, or a new one: empty for a file
# that is not there yet, which saving makes).
word buf-open
    2dup is_dir? if dir-buf ret end
    2dup buf-find dup if nip nip ret end
    drop
    2dup tb_open
    with a n tb res in
        res @ -2 == if "\"" a @ n @ str_cat "\" [New]" str_cat say-str end
        res @ 0 < res @ -2 != and if
            "cannot read " a @ n @ str_cat ": " str_cat res @ strerror str_cat say-str
            g_msg_err 1 !
        end
        tb @ buf-new
    end
end

#win-new [* | buf] -> [* | win]
# A window on the buffer, its cursor at the start.
word win-new
    Win.size halloc
    with b w in
        w @ b @ Win.buf!
        w @ b @ Buf.tb@ 0 0 tb_mark_new Win.cur!
        w @ 0 Win.want! w @ 0 Win.top! w @ 0 Win.left!
        w @ 0 Win.row! w @ 0 Win.col! w @ 1 Win.h! w @ 1 Win.w! w @ 0 Win.alt!
        g_wins w @ push
        w @
    end
end

#win-show [*, win | buf] -> [*]
# Shows the buffer in the window, the cursor where it was when a window
# last left it (the buffer it showed: its alternate, Ctrl-^).
word win-show
    with w b in
        w @ Win.buf@ b @ != if
            w @ Win.buf@ w @ Win.cur@ tb_mark_pos Buf.lastpos!
            w @ Win.buf@ dup g_help @ != swap g_qf_buf @ != and if w @ w @ Win.buf@ Win.alt! end
        end
        w @ Win.buf@ Buf.tb@ w @ Win.cur@ tb_mark_free
        w @ b @ Win.buf!
        w @ b @ Buf.tb@ b @ Buf.lastpos@ 0 max b @ Buf.tb@ tb_len min 0 tb_mark_new Win.cur!
        w @ 0 Win.want! w @ 0 Win.top! w @ 0 Win.left!
        w @ buf-shown
        # (its file written by something else meanwhile: read again, or said)
        b @ disk-check
    end
end

#node-new [*, kind | win] -> [* | node]
word node-new
    Node.size halloc
    with k w n in
        n @ k @ Node.kind! n @ w @ Node.win! n @ 4 da_new Node.kids! n @ 0 Node.up!
        n @ 1 Node.wt! n @ 0 Node.row! n @ 0 Node.col! n @ 0 Node.h! n @ 0 Node.w!
        w @ if w @ n @ Win.node! end
        n @
    end
end

#node-replace [*, old | new] -> [*]
# Puts the node new where old is in the layout.
word node-replace
    with o n in
        n @ o @ Node.up@ Node.up!
        o @ Node.up@ 0 == if g_root n @ ! ret end
        o @ Node.up@ Node.kids@
        with kids in kids @ n @ kids @ o @ da_find da_set end
    end
end

#node-ext [*, node | axis] -> [* | n]
# The node's height (NK_ROWS) or width (NK_COLS), as layout gave it.
word node-ext swap dup Node.h@ swap Node.w@ rot NK_ROWS == if drop else nip end end

#node-ext! [*, node, axis | n] -> [*]
word node-ext!
    with n ax v in ax @ NK_ROWS == if n @ v @ Node.h! else n @ v @ Node.w! end end
end

#node-min [*, node | axis] -> [* | n]
# The node's least height (NK_ROWS) or width (NK_COLS): its windows' least
# sizes, and the │ between the ones side by side.
word node-min
    with n ax in
        n @ Node.kind@ NK_WIN == if ax @ NK_ROWS == if WIN_MIN_H else WIN_MIN_W end ret end
        n @ Node.kids@ 0
        with kids m in
            kids @ da_len upto
                kids @ swap da_get ax @ node-min
                n @ Node.kind@ ax @ == if m @ + else m @ max end m swap !
            end
            n @ Node.kind@ NK_COLS == ax @ NK_COLS == and if m @ kids @ da_len 1 - + ret end
            m @
        end
    end
end

#node-count [*, node | axis] -> [* | n]
# The windows the node has one above another (NK_ROWS) or side by side
# (NK_COLS), at the most.
word node-count
    with n ax in
        n @ Node.kind@ NK_WIN == if 1 ret end
        n @ Node.kids@ 0
        with kids m in
            kids @ da_len upto
                kids @ swap da_get ax @ node-count
                n @ Node.kind@ ax @ == if m @ + else m @ max end m swap !
            end
            m @
        end
    end
end

#shares-fix [* | node] -> [*]
# The node's children's shares made the room each has now.
word shares-fix
    with n in
        n @ Node.kind@ NK_WIN == if ret end
        n @ Node.kids@
        with kids in
            kids @ da_len upto kids @ swap da_get dup n @ Node.kind@ node-ext 1 max Node.wt! end
        end
    end
end

#share-mins [*, kids, axis | room] -> [*]
# Each child under its least size raised to it, what that takes taken from
# the others' room over theirs (when the room holds every least size).
word share-mins
    with kids ax room in
        0 kids @ da_len upto kids @ swap da_get ax @ node-min + end
        room @ > if ret end
        kids @ da_len upto
            kids @ swap da_get
            with kid in
                kid @ ax @ node-min kid @ ax @ node-ext -
                with need in
                    need @ 0 > if
                        kid @ ax @ kid @ ax @ node-min node-ext!
                        kids @ da_len upto
                            kids @ swap da_get
                            with o in
                                o @ ax @ node-ext o @ ax @ node-min - need @ min 0 max
                                with t in
                                    o @ ax @ o @ ax @ node-ext t @ - node-ext!
                                    need need @ t @ - !
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#share-out [*, node | room] -> [*]
# The rows' (columns') room shared out among the children as their shares
# say, each given its least size when the room holds them all: each
# child's height (width) set.
word share-out
    with n room in
        n @ Node.kids@ n @ Node.kind@ 0 0 0
        with kids ax tot cum prev in
            kids @ da_len upto kids @ swap da_get Node.wt@ 1 max tot @ + tot swap ! end
            kids @ da_len upto
                kids @ swap da_get
                with kid in
                    cum @ kid @ Node.wt@ 1 max + cum swap !
                    room @ cum @ * tot @ /
                    with to in kid @ ax @ to @ prev @ - node-ext! prev to @ ! end
                end
            end
            kids @ ax @ room @ share-mins
        end
    end
end

#layout [*, node, row, col, h | w] -> [*]
# Gives the node's windows their places: rows share the height (each
# window's last row its status line), columns the width (a column of │
# between two).
word layout
    with n r c h w in
        n @ r @ Node.row! n @ c @ Node.col! n @ h @ Node.h! n @ w @ Node.w!
        n @ Node.kind@ NK_WIN == if
            n @ Node.win@
            with win in
                win @ r @ Win.row! win @ c @ Win.col!
                win @ h @ 1 - 1 max Win.h! win @ w @ 1 max Win.w!
            end
            ret
        end
        n @ Node.kids@
        with kids in
            n @ Node.kind@ NK_ROWS == if
                n @ h @ share-out
                r @
                with at in
                    kids @ da_len upto
                        kids @ swap da_get
                        with kid in
                            kid @ at @ c @ kid @ Node.h@ w @ layout
                            at at @ kid @ Node.h@ + !
                        end
                    end
                end
            else
                n @ w @ kids @ da_len 1 - - 0 max share-out
                c @
                with at in
                    kids @ da_len upto
                        kids @ swap da_get
                        with kid in
                            kid @ r @ at @ h @ kid @ Node.w@ layout
                            at at @ kid @ Node.w@ + 1 + !
                        end
                    end
                end
            end
        end
    end
end

#layout-all [*] -> [*]
# Every window given its place on the screen (all of it but the last row).
word layout-all
    tabs? if g_root @ 1 0 g_scr @ tui_rows 2 - 1 max g_scr @ tui_cols layout ret end
    g_root @ 0 0 g_scr @ tui_rows 1 - 1 max g_scr @ tui_cols layout
end

#node-merge [* | node] -> [*]
# Rows in rows (columns in columns) given up: the node's children put in
# its place in its parent, sharing its share.
word node-merge
    with n in
        n @ Node.kind@ NK_WIN == if ret end
        n @ Node.up@ dup 0 == if drop ret end
        with p in
            p @ Node.kind@ n @ Node.kind@ != if ret end
            n @ Node.kids@ 0
            with kids tot in
                kids @ da_len upto kids @ swap da_get Node.wt@ 1 max tot @ + tot swap ! end
                p @ Node.kids@ dup n @ da_find
                with at in
                    at @ da_remove 2drop
                    kids @ da_len upto
                        with j in
                            kids @ j @ da_get
                            with kid in
                                kid @ kid @ Node.wt@ 1 max n @ Node.wt@ * tot @ / 1 max Node.wt!
                                kid @ p @ Node.up!
                                p @ Node.kids@ at @ j @ + kid @ da_insert p @ swap Node.kids!
                            end
                        end
                    end
                end
                kids @ da_free n @ hfree
            end
        end
    end
end

#node-detach [* | node] -> [*]
# Takes the node (not the root) out of the layout: its room given to the
# next one beside it (the one before for the last), a parent left with one
# child replaced by it.
word node-detach
    layout-all
    with leaf in
        leaf @ Node.up@
        with par in
            par @ shares-fix
            par @ Node.kids@ dup leaf @ da_find
            with kids i in
                kids @ i @ da_remove 2drop
                kids @ i @ kids @ da_len 1 - min da_get
                dup Node.wt@ leaf @ Node.wt@ + par @ Node.kind@ NK_COLS == if 1 + end Node.wt!
            end
            par @ Node.kids@ da_len 1 == if
                par @ Node.kids@ 0 da_get
                with only in
                    only @ par @ Node.wt@ Node.wt!
                    par @ only @ node-replace
                    par @ Node.kids@ da_free par @ hfree
                    only @ node-merge
                end
            end
        end
        leaf @ 0 Node.up!
    end
end

#win-room? [* | kind] -> [* | flag]
# 1 when the current window has room for two above one another (NK_ROWS)
# or side by side.
word win-room?
    with kind in
        layout-all
        g_win @ Win.node@ kind @ node-ext
        kind @ NK_ROWS == if WIN_MIN_H 2 * else WIN_MIN_W 2 * 1 + end >=
    end
end

#win-split [*, kind | buf] -> [*]
# A window on the buffer above the current one (NK_ROWS) or left of it
# (NK_COLS), made the current one, the two sharing its room: its cursor
# where the old one's is when the buffer is the same.  With no room for
# two, the buffer is shown in the current window instead.
word win-split
    layout-all
    with kind b in
        kind @ win-room? not if
            b @ cbuf != if jump-push g_win @ b @ win-show end
            ret
        end
        b @ win-new
        with nw in
            b @ cbuf == if
                nw @ Win.cur@ cpos tb_mark_set nw @ g_win @ Win.top@ Win.top!
                nw @ g_win @ Win.want@ Win.want! nw @ g_win @ Win.left@ Win.left!
            end
            g_win @ Win.node@
            with old in
                old @ kind @ node-ext kind @ NK_COLS == if 1 - end 2 max
                NK_WIN nw @ node-new
                with room leaf in
                    leaf @ room @ 2 / Node.wt!
                    old @ Node.up@ dup if Node.kind@ kind @ == else drop 0 end if
                        old @ Node.up@
                        with par in
                            par @ shares-fix
                            par @ Node.kids@ dup old @ da_find leaf @ da_insert par @ swap Node.kids!
                        end
                        leaf @ old @ Node.up@ Node.up!
                    else
                        kind @ 0 node-new
                        with par in
                            par @ old @ Node.wt@ Node.wt!
                            old @ par @ node-replace
                            par @ Node.kids@ leaf @ da_push old @ da_push par @ swap Node.kids!
                            leaf @ par @ Node.up! old @ par @ Node.up!
                        end
                    end
                    old @ room @ room @ 2 / - Node.wt!
                end
            end
            g_win nw @ !
        end
    end
end

#win-forget [* | win] -> [*]
# A window about to be freed: what points to it let go (the help's, a
# drag's, the other cursors', which go at the next key).
word win-forget
    with w in
        g_help_win @ w @ == if g_help_win 0 ! g_help_prev 0 ! end
        g_mdrag_win @ w @ == if g_mdrag 0 ! g_mdrag_win 0 ! end
        g_mc_win @ w @ == if g_mc_win -1 ! end
    end
end

#node-first-win [* | node] -> [* | win]
# The first window in the node.
word node-first-win
    while dup Node.kind@ NK_WIN != do Node.kids@ 0 da_get end
    Node.win@
end

#win-close [* | win] -> [*]
# Takes the window out of the layout and frees it (not the last one): its
# room given to the one next to it, which becomes the current one when it
# was.
word win-close
    with w in
        g_wins @ da_len 2 < if ret end
        w @ Win.node@
        with leaf in
            # (the window that gets the room)
            leaf @ Node.up@ Node.kids@
            with kids in
                kids @ leaf @ da_find
                dup 1 + kids @ da_len < if 1 + else 1 - end
                kids @ swap da_get node-first-win
            end
            g_win @ w @ == if g_win swap ! else drop end
            leaf @ node-detach
            leaf @ Node.kids@ da_free leaf @ hfree
        end
        g_wins @ dup w @ da_find da_remove 2drop
        w @ win-forget
        w @ Win.buf@ Buf.tb@ w @ Win.cur@ tb_mark_free
        w @ hfree
    end
end

#win-axis-node [*, win | axis] -> [* | node]
# The node in rows (NK_ROWS) or columns (NK_COLS) whose height (width) is
# the window's: its own node, or the columns (rows) it is in; 0 when the
# window has the whole height (width).
word win-axis-node
    with w ax in
        w @ Win.node@
        while dup Node.up@ dup if Node.kind@ ax @ != else drop 0 end do Node.up@ end
        dup Node.up@ if ret end
        drop 0
    end
end

#share-take [*, node, axis | need] -> [* | need]
# Up to need taken from the node's share, down to its least size: the need
# left.
word share-take
    with o ax need in
        o @ Node.wt@ o @ ax @ node-min - need @ min 0 max
        with t in o @ o @ Node.wt@ t @ - Node.wt! need @ t @ - end
    end
end

#node-resize [*, node | n] -> [*]
# The node's height in rows (width in columns) made n, as far as its least
# size and the others' leave it: the room it takes taken from the ones
# after it first, the nearest first, then from the ones before; the room
# it gives up given to the next one (the one before, for the last).
word node-resize
    with c n in
        c @ Node.up@ dup Node.kind@ over Node.kids@
        with p ax kids in
            p @ shares-fix
            kids @ c @ da_find kids @ da_len 0 0
            with i k others tot in
                k @ upto
                    kids @ swap da_get
                    dup Node.wt@ tot @ + tot swap !
                    dup c @ != if ax @ node-min others @ + others swap ! else drop end
                end
                n @ tot @ others @ - min c @ ax @ node-min max
                with to in
                    to @ c @ Node.wt@ -
                    c @ to @ Node.wt!
                    with d in
                        d @ 0 > if
                            k @ i @ 1 + - upto i @ 1 + + kids @ swap da_get ax @ d @ share-take d swap ! end
                            i @ upto i @ 1 - swap - kids @ swap da_get ax @ d @ share-take d swap ! end
                        end
                        d @ 0 < if
                            i @ k @ 1 - < if i @ 1 + else i @ 1 - end kids @ swap da_get
                            dup Node.wt@ d @ - Node.wt!
                        end
                    end
                end
            end
        end
    end
end

#win-resize [*, axis | n] -> [*]
# The current window's height (NK_ROWS: its lines of text) or width made n.
word win-resize
    layout-all
    with ax n in
        g_win @ ax @ win-axis-node
        dup 0 == if drop ret end
        n @ ax @ NK_ROWS == if 1 + end node-resize
    end
end

#win-grow [*, axis | n] -> [*]
# The current window's height (NK_ROWS) or width grown by n (shrunk, n
# below 0).
word win-grow
    layout-all
    with ax n in
        g_win @ ax @ win-axis-node
        dup 0 == if drop ret end
        dup ax @ node-ext n @ + node-resize
    end
end

#node-equalize [* | node] -> [*]
# The windows under the node given the same room, as far as it goes: each
# child's share the windows it has along the node's way.
word node-equalize
    with n in
        n @ Node.kind@ NK_WIN == if ret end
        n @ Node.kids@
        with kids in
            kids @ da_len upto
                kids @ swap da_get
                dup dup n @ Node.kind@ node-count Node.wt!
                node-equalize
            end
        end
    end
end

#win-exchange [* | n] -> [*]
# Ctrl-W x: the current window and the next one in its rows or columns
# (the one before, for the last; the nth with a count) change places and
# sizes, the cursor staying where it was on the screen, in the other one.
# Nothing when that one is split.
word win-exchange
    with n in
        g_win @ Win.node@ dup Node.up@
        with leaf p in
            p @ 0 == if ret end
            p @ Node.kids@ dup leaf @ da_find over da_len
            with kids i k in
                n @ if n @ 1 - else i @ k @ 1 - < if i @ 1 + else i @ 1 - end end
                with j in
                    j @ 0 < j @ k @ >= or j @ i @ == or if ret end
                    kids @ j @ da_get
                    with o in
                        o @ Node.kind@ NK_WIN != if ret end
                        leaf @ Node.win@ o @ Node.win@
                        with a b in
                            leaf @ b @ Node.win! b @ leaf @ Win.node!
                            o @ a @ Node.win! a @ o @ Win.node!
                            g_win b @ !
                        end
                    end
                end
            end
        end
    end
end

#win-rotate [*, dir | n] -> [*]
# Ctrl-W r (dir 1) and R (-1): the windows in the current one's rows or
# columns moved on by one place, n times, the last one becoming the first
# (the first the last), each keeping its size; none of them may be split.
word win-rotate
    with dir n in
        g_win @ Win.node@ Node.up@
        with p in
            p @ 0 == if ret end
            p @ Node.kids@
            with kids in
                kids @ da_len upto
                    kids @ swap da_get Node.kind@ NK_WIN != if "cannot rotate: a window beside it is split" say-err ret end
                end
                n @ 1 max kids @ da_len % upto
                    dir @ 0 > if
                        kids @ da_pop 0 swap da_insert kids swap !
                    else
                        kids @ 0 da_remove da_push kids swap !
                    end
                end
                p @ kids @ Node.kids!
            end
        end
    end
end

#win-to-edge [*, kind | first] -> [*]
# Ctrl-W K J H L: the current window moved to the top (kind NK_ROWS, first
# 1), the bottom, the far left (NK_COLS, first 1) or the far right, the
# whole width (height) its own and half the height (width).
word win-to-edge
    with kind first in
        g_wins @ da_len 2 < if ret end
        g_win @ Win.node@
        with leaf in
            leaf @ node-detach
            g_root @ Node.kind@ kind @ == if
                g_root @ shares-fix
                0 g_root @ Node.kids@ da_len upto g_root @ Node.kids@ swap da_get Node.wt@ + end
                leaf @ swap Node.wt!
                g_root @ Node.kids@ first @ if 0 else dup da_len end leaf @ da_insert g_root @ swap Node.kids!
                leaf @ g_root @ Node.up!
            else
                kind @ 0 node-new
                with par in
                    g_root @
                    with old in
                        leaf @ 1 Node.wt! old @ 1 Node.wt!
                        par @ Node.kids@ first @ if leaf @ da_push old @ da_push else old @ da_push leaf @ da_push end
                        par @ swap Node.kids!
                        leaf @ par @ Node.up! old @ par @ Node.up!
                        g_root par @ !
                    end
                end
            end
        end
        g_count @ if kind @ g_count @ win-resize end
    end
end

#ctrlw-layout [* | key] -> [* | done]
# A key after Ctrl-W that sizes or moves the windows (a count before it
# for how much): 1 when it was one.
word ctrlw-layout
    with k in
        g_count @ 1 max
        with n in
            k @ 43 == if NK_ROWS n @ win-grow 1 ret end
            k @ 45 == if NK_ROWS n @ neg win-grow 1 ret end
            k @ 62 == if NK_COLS n @ win-grow 1 ret end
            k @ 60 == if NK_COLS n @ neg win-grow 1 ret end
            k @ 61 == if g_root @ node-equalize 1 ret end
            k @ 95 == k @ 31 == or if NK_ROWS g_count @ dup 0 == if drop 100000 end win-resize 1 ret end
            k @ 124 == if NK_COLS g_count @ dup 0 == if drop 100000 end win-resize 1 ret end
            k @ 120 == k @ 24 == or if g_count @ win-exchange 1 ret end
            k @ 114 == k @ 18 == or if 1 n @ win-rotate 1 ret end
            k @ 82 == if -1 n @ win-rotate 1 ret end
            k @ 75 == if NK_ROWS 1 win-to-edge 1 ret end
            k @ 74 == if NK_ROWS 0 win-to-edge 1 ret end
            k @ 72 == if NK_COLS 1 win-to-edge 1 ret end
            k @ 76 == if NK_COLS 0 win-to-edge 1 ret end
            0
        end
    end
end

# ---------------------------------------------------------------------------
#  Keymaps
# ---------------------------------------------------------------------------

#keys-enc [* | keys] -> [*, addr | len]
# The keys (a dyn_arr) as a keymap's key, a new string.
word keys-enc
    with ks in
        32 strbuf_new
        ks @ da_len upto ks @ swap da_get strbuf_append_int 44 strbuf_append_char end
        strbuf_detach
    end
end

#key-named [*, addr | len] -> [* | key]
# The key a <name> stands for (without the brackets), its case ignored:
# Esc, CR, Enter, Return, NL, Tab, BS, Del, Insert, Up, Down, Left, Right,
# Home, End, PageUp, PageDown, Space, lt, Bar, Bslash, Leader and
# LocalLeader (\), F1-F12, S-Tab, C-x (Ctrl and a letter), A-x and M-x
# (Alt); 0 for none.
word key-named
    with a n in
        a @ n @ "Esc" streq_ci if TUI_KEY_ESC ret end
        a @ n @ "CR" streq_ci a @ n @ "Enter" streq_ci or a @ n @ "Return" streq_ci or if TUI_KEY_ENTER ret end
        a @ n @ "NL" streq_ci if 10 ret end
        a @ n @ "Tab" streq_ci if TUI_KEY_TAB ret end
        a @ n @ "BS" streq_ci if TUI_KEY_BACKSPACE ret end
        a @ n @ "Del" streq_ci if TUI_KEY_DELETE ret end
        a @ n @ "Insert" streq_ci if TUI_KEY_INSERT ret end
        a @ n @ "Up" streq_ci if TUI_KEY_UP ret end
        a @ n @ "Down" streq_ci if TUI_KEY_DOWN ret end
        a @ n @ "Left" streq_ci if TUI_KEY_LEFT ret end
        a @ n @ "Right" streq_ci if TUI_KEY_RIGHT ret end
        a @ n @ "Home" streq_ci if TUI_KEY_HOME ret end
        a @ n @ "End" streq_ci if TUI_KEY_END ret end
        a @ n @ "PageUp" streq_ci if TUI_KEY_PGUP ret end
        a @ n @ "PageDown" streq_ci if TUI_KEY_PGDN ret end
        a @ n @ "Space" streq_ci if 32 ret end
        a @ n @ "lt" streq_ci if 60 ret end
        a @ n @ "Bar" streq_ci if 124 ret end
        a @ n @ "Bslash" streq_ci a @ n @ "Leader" streq_ci or a @ n @ "LocalLeader" streq_ci or if 92 ret end
        a @ n @ "S-Tab" streq_ci if TUI_KEY_BACKTAB ret end
        # (C- A- M- S- before a named key: C-Down, A-Up, S-Left ...)
        n @ 3 > if a @ 1 + c@ 45 == else 0 end if
            a @ 2 + n @ 2 - key-named
            dup if
                a @ c@ 32 bor
                with m in
                    m @ 99 == if TUI_MOD_CTRL bor ret end
                    m @ 97 == m @ 109 == or if TUI_MOD_ALT bor ret end
                    m @ 115 == if TUI_MOD_SHIFT bor ret end
                end
            end
            drop
        end
        n @ 3 == a @ 1 + c@ 45 == and if
            a @ c@ 32 bor
            with m in
                m @ 99 == if a @ 2 + c@ tui_ctrl ret end
                m @ 97 == m @ 109 == or if a @ 2 + c@ TUI_MOD_ALT bor ret end
            end
        end
        n @ 2 >= a @ c@ 32 bor 102 == and if
            a @ 1 + n @ 1 - parse_int if 1 - TUI_KEY_F1 + ret end
            drop
        end
        0
    end
end

#parse-keys [*, addr | len] -> [* | keys]
# The keys of a notation (dd, gg, <C-w>s, <Esc>): a new dyn_arr.
word parse-keys
    8 da_new
    with a n ks in
        while n @ 0 > do
            a @ c@ 60 == if
                a @ n @ 62 index_of_byte
                dup 1 > if
                    with e in
                        # (<Nop>: no key)
                        a @ 1 + e @ 1 - "Nop" streq_ci if a a @ e @ + 1 + ! n n @ e @ - 1 - ! continue end
                        a @ 1 + e @ 1 - key-named
                        dup if
                            ks swap push
                            a a @ e @ + 1 + ! n n @ e @ - 1 - !
                            continue
                        end
                        drop
                    end
                else
                    drop
                end
            end
            a @ n @ utf8_decode
            with cp size in
                ks cp @ push
                a a @ size @ + ! n n @ size @ - !
            end
        end
        ks @
    end
end

# ---------------------------------------------------------------------------
#  What scripts registered
# ---------------------------------------------------------------------------
#
# A map, a command or a timer a script makes while it is sourced is
# recorded as the script's: :source FILE again, or :unload FILE, takes
# them away (a map or a command back to the one before), and so does an
# error in the script.  A record is 9 cells: the owner (a string), the
# kind, the keymap, the keys or the name (a string), the quotation before
# (0: none), the script's, and a timer's watcher (0 once it ran).

const OW_MAP 0
const OW_CMD 1
const OW_TIMER 2
const OW_HOOK 3
# (the words a script defined: from the mark in the keymap's cell to the
# one in the timer's)
const OW_WORDS 4

#own [*, kind, keymap, key, key_len, prev | new] -> [* | rec]
# A registration recorded as the script's being sourced.
word own
    with k km ka kn pv nw in
        72 halloc
        with r in
            g_owner @ g_owner_n @ str_copy
            with oa on in r @ oa @ ! r @ 8 + on @ ! end
            r @ 16 + k @ ! r @ 24 + km @ !
            ka @ kn @ str_copy
            with sa sn in r @ 32 + sa @ ! r @ 40 + sn @ ! end
            r @ 48 + pv @ ! r @ 56 + nw @ ! r @ 64 + 0 !
            g_owned r @ push
            r @
        end
    end
end

#owned-forget [* | q] -> [*]
# A quotation freed elsewhere: no record keeps it any more.
word owned-forget
    with q in
        g_owned @ da_len upto
            g_owned @ swap da_get
            with r in
                r @ 48 + @ q @ == if r @ 48 + 0 ! end
                r @ 56 + @ q @ == if r @ 56 + 0 ! end
            end
        end
    end
end

#rec-map [* | rec] -> [* | smap]
# The map a map's or a command's record is in.
word rec-map
    dup 16 + @ OW_CMD == if drop g_cmds @ ret end
    24 + @ g_maps @ swap da_get
end

#rec-undo [* | rec] -> [*]
# Takes the registration away: a timer cancelled; a map or a command back
# to the one before, when it is still the script's (else whoever came after
# keeps it, and the one before is theirs to put back).
word rec-undo
    with r in
        r @ 16 + @ OW_TIMER == if r @ 64 + @ dup if ev_cancel else drop end ret end
        r @ 16 + @ OW_HOOK == if r @ 56 + @ hook-remove ret end
        r @ 16 + @ OW_WORDS == if r @ 24 + @ r @ 64 + @ l2_words_forget drop ret end
        r @ 56 + @
        with nw in
            nw @ 0 == if r @ 48 + @ dup if dup owned-forget qfree else drop end ret end
            r @ rec-map r @ 32 + @ r @ 40 + @ smap_get
            with sm cur found in
                found @ cur @ nw @ == and if
                    r @ 48 + @ if
                        sm @ r @ 32 + @ r @ 40 + @ r @ 48 + @ smap_set drop
                    else
                        sm @ r @ 32 + @ r @ 40 + @ smap_remove 2drop
                    end
                else
                    # (who came after it puts the one before back)
                    g_owned @ da_len upto
                        g_owned @ swap da_get
                        dup 48 + @ nw @ == if 48 + r @ 48 + @ ! else drop end
                    end
                end
            end
            nw @ owned-forget
            r @ 16 + @ OW_MAP == if nw @ qfree end
        end
    end
end

#hook-remove [* | hook] -> [*]
# The hook taken away (and freed).
word hook-remove
    with h in
        g_hooks @ da_len upto
            g_hooks @ over da_get h @ == if g_hooks @ swap da_remove drop g_hooks swap ! break else drop end
        end
        h @ @ h @ 8 + @ str_free h @ 16 + @ qfree h @ hfree
    end
end

#hooks-run [*, event | event_len] -> [*]
# The hooks on the event (on), oldest first, in the current window.
word hooks-run
    with ea en in
        g_hooks @ 0 == if ret end
        # (a copy: a hook may add or take away hooks)
        g_hooks @ da_clone
        with hs in
            hs @ da_len upto
                hs @ swap da_get
                with h in
                    # (not one an earlier hook took away)
                    g_hooks @ h @ da_find 0 >= if
                        h @ @ h @ 8 + @ ea @ en @ streq if h @ 16 + @ qcall end
                    end
                end
            end
            hs @ da_free
        end
    end
end

#buf-shown [* | win] -> [*]
# The window shows its buffer: the first time a file's buffer shows, the
# open hooks run on it.
word buf-shown
    dup Win.buf@
    with w b in
        b @ Buf.seen@ b @ term? or if ret end
        b @ 1 Buf.seen!
        b @ Buf.tb@ tb_path nip 0 == if ret end
        b @ lsp-attach
        b @ rec-notice
        g_win @
        with saved in
            g_win w @ ! "open" hooks-run
            # (the window may have gone)
            g_wins @ da_len upto g_wins @ swap da_get saved @ == if g_win saved @ ! end end
        end
    end
end

#unload-owner [*, path | path_len] -> [* | n]
# Takes away what the script registered (the newest first): how many.
word unload-owner
    g_owned @ da_len 0
    with a n i count in
        while i @ 0 > do
            i i @ 1 - !
            g_owned @ i @ da_get
            with r in
                r @ @ r @ 8 + @ a @ n @ streq if
                    r @ rec-undo
                    g_owned @ i @ da_remove drop g_owned swap !
                    r @ @ r @ 8 + @ str_free r @ 32 + @ r @ 40 + @ str_free
                    r @ hfree
                    count count @ 1 + !
                end
            end
        end
        count @
    end
end

#owner-key [*, path | path_len] -> [*, addr | len]
# The name a script's registrations go by: its real path (else the path),
# a new string.
word owner-key
    2dup realpath 0 == if 2swap 2drop ret end
    2drop str_copy
end

#key-map [*, keymap, addr, len | q] -> [*]
# Makes the keys (a notation, as parse-keys reads) run the quotation in the
# keymap (KM_NORMAL, KM_MOTION, KM_VISUAL); a motion's quotation gives a
# position ([*] -> [* | pos], -1 for none).  Keys mapped before are
# mapped again.
word key-map
    with km a n q in
        a @ n @ parse-keys
        with ks in
            ks @ keys-enc
            with ea en in
                g_maps @ km @ da_get ea @ en @ smap_get not if drop 0 end
                with sm prev in
                    # (a script's keeps the one before, to put it back)
                    g_owner @ if
                        OW_MAP km @ ea @ en @ prev @ q @ own drop
                    else
                        prev @ if prev @ owned-forget prev @ qfree end
                    end
                    sm @ ea @ en @ q @ smap_set drop
                end
                ea @ en @ str_free
            end
            # the prefixes, so that the first keys wait for the others
            ks @ da_len 1 - upto
                with i in
                    ks @ 0 i @ 1 + da_slice
                    with pk in
                        pk @ keys-enc
                        with pa pn in g_prefs @ km @ da_get pa @ pn @ 1 smap_set drop pa @ pn @ str_free end
                        pk @ da_free
                    end
                end
            end
            ks @ da_free
        end
    end
end

#km-get [*, keymap, addr | len] -> [*, q | found]
word km-get rot g_maps @ swap da_get -rot smap_get rot drop end

#km-prefix? [*, keymap, addr | len] -> [* | flag]
word km-prefix? rot g_prefs @ swap da_get -rot smap_has? nip end

# ---------------------------------------------------------------------------
#  The maps of the : commands (:map :nmap :inoremap ...)
# ---------------------------------------------------------------------------
#
# A map types keys in place of others, in a mode (XM_...).  The keys typed
# that start one are held until they are one (its keys typed then) or are
# not (typed as they are, the first one with no map); a second with no key
# ends the wait too, on a terminal.  They come before the keymaps (and the
# scripts' maps).  The keys typed for a map are not kept for . or a macro:
# the ones that made it are, and make it again.

#keys-starts? [*, keys | start] -> [* | flag]
# Whether the keys (a dyn_arr) start with the others.
word keys-starts?
    with ks st in
        st @ da_len ks @ da_len > if 0 ret end
        st @ da_len upto dup ks @ swap da_get swap st @ swap da_get != if 0 ret end end
        1
    end
end

#xmap-find [*, mode | keys] -> [*, map | kind]
# The mode's map of the keys (kind 2); else 0 and 1 when the keys start
# one, 0 0 when not.
word xmap-find
    with m ks in
        0
        g_xmaps @ da_len upto
            g_xmaps @ swap da_get
            with r in
                r @ Xmap.mode@ m @ == if
                    r @ Xmap.lhs@ ks @ keys-starts? if
                        r @ Xmap.lhs@ da_len ks @ da_len == if drop r @ 2 ret end
                        drop 1
                    end
                end
            end
        end
        0 swap
    end
end

#xmap-free [* | map] -> [*]
word xmap-free
    with r in
        r @ Xmap.lhs@ da_free r @ Xmap.rhs@ da_free
        r @ Xmap.lt@ r @ Xmap.ltn@ str_free r @ Xmap.rt@ r @ Xmap.rtn@ str_free
        r @ hfree
    end
end

#xmap-remove [*, modes | keys] -> [* | n]
# The maps of the modes (a set of XM_...) whose keys are the keys (all of
# the modes' for 0) taken away: how many.
word xmap-remove
    g_xmaps @ da_len 0
    with m ks i count in
        while i @ 0 > do
            i i @ 1 - !
            g_xmaps @ i @ da_get
            with r in
                r @ Xmap.mode@ m @ band
                ks @ if r @ Xmap.lhs@ ks @ keys-starts? r @ Xmap.lhs@ da_len ks @ da_len == and and end
                if
                    g_xmaps @ i @ da_remove drop g_xmaps swap !
                    r @ xmap-free
                    count count @ 1 + !
                end
            end
        end
        count @
    end
end

#xmap-add [*, mode, lhs, lhs_len, rhs, rhs_len | nore] -> [*]
# A map of the keys written as lhs to the ones written as rhs, in the
# mode (the one it had before replaced).
word xmap-add
    with m la ln ra rn nore in
        Xmap.size halloc
        with r in
            r @ m @ Xmap.mode!
            r @ la @ ln @ parse-keys Xmap.lhs! r @ ra @ rn @ parse-keys Xmap.rhs!
            la @ ln @ str_copy with xa xn in r @ xa @ Xmap.lt! r @ xn @ Xmap.ltn! end
            ra @ rn @ str_copy with xa xn in r @ xa @ Xmap.rt! r @ xn @ Xmap.rtn! end
            r @ nore @ Xmap.nore!
            m @ r @ Xmap.lhs@ xmap-remove drop
            g_xmaps r @ push
        end
    end
end

#xmap-run [* | map] -> [*]
# The map's keys typed (a nore map's, and those that start with its own
# keys, with no map applying to those); an error stops them.
word xmap-run
    g_maprun @ 50 >= if drop "maps nested too deep (a map that types its own keys?)" say-err reset-op ret end
    dup Xmap.rhs@ da_clone
    over Xmap.rhs@ 2 pick Xmap.lhs@ keys-starts? if over Xmap.lhs@ da_len else 0 end
    rot Xmap.nore@
    with ks own nore in
        g_maprun g_maprun @ 1 + ! g_noremap g_noremap @ nore @ + !
        g_failed 0 !
        ks @ da_len upto
            with i in
                g_failed @ not if
                    i @ own @ < if g_noremap g_noremap @ 1 + ! end
                    ks @ i @ da_get handle-one
                    i @ own @ < if g_noremap g_noremap @ 1 - ! end
                end
            end
        end
        g_maprun g_maprun @ 1 - ! g_noremap g_noremap @ nore @ - !
        ks @ da_free
    end
end

#rec-key [* | key] -> [*]
# A key kept for . (not one a map typed).
word rec-key g_maprun @ if drop else g_rec swap push end end

#pend-retype [*] -> [*]
# Normal mode's keys held for a map they turned out not to be: the first
# typed with no map, the others again (kept for . once).
word pend-retype
    g_pend @ da_clone g_pend @ da_clear drop g_xheld 0 !
    with ks in
        g_xskip 1 ! ks @ 0 da_get normal-key g_xskip 0 !
        g_maprun g_maprun @ 1 + !
        ks @ da_len 1 - upto 1 + ks @ swap da_get handle-one end
        g_maprun g_maprun @ 1 - !
        ks @ da_free
    end
end

#typed-plain [* | key] -> [*]
# A key in insert mode or on the command line, with no map.
word typed-plain g_mode @ M_INSERT == if insert-key else cmd-key end end

#ipend-retype [* | all] -> [*]
# The keys insert mode or the command line held for a map they turned out
# not to be: the first typed with no map, the others again (all of them
# with no map, for all).
word ipend-retype
    g_ipend @ da_clone g_ipend @ da_clear drop
    with all ks in
        ks @ 0 da_get typed-plain
        g_maprun g_maprun @ 1 + !
        ks @ da_len 1 - upto
            1 + ks @ swap da_get
            all @ g_mode @ M_INSERT == g_mode @ M_CMD == or and if typed-plain else handle-one end
        end
        g_maprun g_maprun @ 1 - !
        ks @ da_free
    end
end

#typed-key [* | key] -> [*]
# A key in insert mode or on the command line, through the mode's maps
# (:imap :cmap): held while it may start one; not while a paste goes in.
word typed-key
    with k in
        g_noremap @ g_pasting @ or g_ipend @ da_len 0 == and if k @ typed-plain ret end
        g_ipend k @ push
        g_mode @ M_INSERT == if XM_I else XM_C end g_ipend @ xmap-find
        with r kind in
            kind @ 2 == if g_ipend @ da_clear drop r @ xmap-run ret end
            kind @ 1 == if map-wait ret end
        end
        0 ipend-retype
    end
end

#map-wait-end [*] -> [*]
word map-wait-end g_map_timer @ if g_map_timer @ ev_cancel g_map_timer 0 ! end end

#map-wait [*] -> [*]
# Keys held for a map: typed as they are after a second with no other key
# (on a terminal).
word map-wait
    g_headless @ if ret end
    map-wait-end
    g_map_timer g_loop @ 1000 0 q( drop g_map_timer 0 ! map-timeout draw g_scr @ tui_render ) ev_timer !
end

#map-timeout [*] -> [*]
# No key came after keys held for a map: they are typed as they are.
word map-timeout
    g_ipend @ da_len if 1 ipend-retype end
    g_pend @ da_len g_xheld @ and if pend-retype end
    g_incmd @ idle? and if command-end end
end

#xm-letter [* | mode] -> [* | char]
# The letter :map shows for the mode.
word xm-letter
    dup XM_N == if drop 110 ret end
    dup XM_V == if drop 118 ret end
    dup XM_O == if drop 111 ret end
    XM_I == if 105 else 99 end
end

#map-list [*, modes, lhs | lhs_len] -> [*]
# The maps of the modes whose keys start with lhs's, oldest first: the
# mode's letter, the keys, * for a nore map, the keys typed for them.
word map-list
    with m la ln in
        la @ ln @ parse-keys 256 strbuf_new 0
        with ks sb k in
            g_xmaps @ da_len upto
                g_xmaps @ swap da_get
                with r in
                    r @ Xmap.mode@ m @ band r @ Xmap.lhs@ ks @ keys-starts? and if
                        k @ if sb @ 10 strbuf_append_char drop end
                        k k @ 1 + !
                        sb @ r @ Xmap.mode@ xm-letter strbuf_append_char "  " strbuf_append
                        r @ Xmap.lt@ r @ Xmap.ltn@ strbuf_append
                        12 r @ Xmap.ltn@ - 1 max sb-spaces
                        r @ Xmap.nore@ if "* " else "  " end strbuf_append
                        r @ Xmap.rt@ r @ Xmap.rtn@ strbuf_append drop
                    end
                end
            end
            ks @ da_free
            k @ 0 == if sb @ strbuf_free "no maps" say ret end
            sb @ strbuf_detach
            k @ 1 == if say-str else 2dup popup str_free end
        end
    end
end

#map-option [*, addr | len] -> [* | n]
# The length of the <silent> (<nowait> <unique> <buffer> <special>
# <script>) the text starts with, 0 for none.
word map-option
    with a n in
        n @ 0 == if 0 ret end
        a @ c@ 60 != if 0 ret end
        a @ n @ 62 index_of_byte
        with e in
            e @ 0 < if 0 ret end
            a @ 1 + e @ 1 -
            with na nn in
                na @ nn @ "silent" streq_ci na @ nn @ "nowait" streq_ci or na @ nn @ "unique" streq_ci or
                na @ nn @ "buffer" streq_ci or na @ nn @ "special" streq_ci or na @ nn @ "script" streq_ci or
                if e @ 1 + else 0 end
            end
        end
    end
end

#map-arg [*] -> [*, addr | len]
# A map command's argument without the <silent> and the like before it
# (lev's maps are all as those say, or need none of it).
word map-arg
    ex-arg ltrim
    begin
        2dup map-option
        dup 0 == if drop break end
        with k in swap k @ + swap k @ - ltrim end
    again
end

#map-modes [* | modes] -> [* | modes]
# The modes a map command is for: :map's and :unmap's normal, visual and
# after an operator are insert mode and the command line with ! (:map!).
word map-modes
    dup XM_N XM_V bor XM_O bor == g_bang @ and if drop XM_I XM_C bor end
end

#ex-map [*, modes | nore] -> [*]
# :map {lhs} {rhs} and its kin: lhs's keys type rhs's in the modes (with no
# map applying to them, for nore); {lhs} alone lists the maps that start
# with it, nothing all of them.
word ex-map
    swap map-modes swap
    map-arg
    with m nore a n in
        a @ n @ "<expr>" starts_with? if "<expr> maps are not supported" say-err ret end
        0
        while dup n @ < if a @ over + c@ dup 32 != swap 9 != and else 0 end do 1 + end
        with i in
            a @ i @ + n @ i @ - ltrim
            with ra rn in
                rn @ 0 == if m @ a @ i @ map-list ret end
                1
                while dup XM_C <= do
                    dup m @ band if dup a @ i @ ra @ rn @ nore @ xmap-add end
                    2 *
                end
                drop
            end
        end
    end
end

#ex-unmap [* | modes] -> [*]
# :unmap {lhs} and its kin: the modes' maps of lhs's keys taken away.
word ex-unmap
    map-modes
    map-arg
    with m a n in
        n @ 0 == if "unmap: the keys of a map" say-err ret end
        a @ n @ parse-keys
        with ks in
            m @ ks @ xmap-remove 0 == if "no such map: " a @ n @ str_cat say-err-str end
            ks @ da_free
        end
    end
end

#ex-mapclear [* | modes] -> [*]
# :mapclear and its kin: the modes' maps taken away.
word ex-mapclear map-modes 0 xmap-remove drop end

# ---------------------------------------------------------------------------
#  Registers
# ---------------------------------------------------------------------------

#state-path [*, name | name_len] -> [*, addr | len]
# A file in lev's state directory: $XDG_STATE_HOME/lev/NAME, else
# ~/.local/state/lev/NAME (a new string; "" with neither set).
word state-path
    with na nn in
        "XDG_STATE_HOME" getenv drop dup 0 > if
            "lev" path_join
        else
            2drop "HOME" getenv drop dup 0 == if 2drop "" str_copy ret end
            ".local/state/lev" path_join
        end
        2dup na @ nn @ path_join 2swap str_free
    end
end

#clip-internal? [*] -> [* | flag]
# LEV_CLIPBOARD=internal: the clipboard is lev's own, not the system's.
word clip-internal? "LEV_CLIPBOARD" getenv drop "internal" streq end

#clip-tool [*] -> [* | tool]
# The system clipboard's program: 2 wl-copy (Wayland), 3 xclip, 4 xsel
# (X); 1 none (found once).
word clip-tool
    g_clip_tool @ if g_clip_tool @ ret end
    1
    clip-internal? not if
        "WAYLAND_DISPLAY" getenv drop nip 0 > if
            "wl-copy" which if str_free drop 2 else 2drop end
        end
        dup 1 == "DISPLAY" getenv drop nip 0 > and if
            "xclip" which if str_free drop 3 else 2drop end
            dup 1 == if "xsel" which if str_free drop 4 else 2drop end end
        end
    end
    dup g_clip_tool swap !
end

#clip-copy-sh [* | tool] -> [*, addr | len]
# The shell line that puts its stdin on the system clipboard (the
# program's helper left running with its output nowhere).
word clip-copy-sh
    dup 2 == if drop "exec wl-copy >/dev/null 2>&1" ret end
    3 == if "exec xclip -selection clipboard >/dev/null 2>&1" ret end
    "exec xsel --clipboard --input >/dev/null 2>&1"
end

#clip-paste-cmd [* | tool] -> [* | cmd]
# The command that prints the system clipboard.
word clip-paste-cmd
    dup 2 == if drop "wl-paste" cmd_new "--no-newline" cmd_arg ret end
    3 == if "xclip" cmd_new "-selection" cmd_arg "clipboard" cmd_arg "-o" cmd_arg ret end
    "xsel" cmd_new "--clipboard" cmd_arg "--output" cmd_arg
end

#clip-write [*, addr, len | kind] -> [*]
# The text to the clipboard: lev's own file (for the other lev's, with its
# kind: characters, lines, a block), and the system's when there is one
# (else the terminal's, OSC 52).
word clip-write
    with a n l in
        "clipboard" state-path
        with pa pn in
            pn @ if
                pa @ pn @ path_dir mkdir_p drop
                n @ 32 + strbuf_new "lev-clipboard " strbuf_append l @ strbuf_append_int 10 strbuf_append_char
                a @ n @ strbuf_append strbuf_detach
                with ta tn in pa @ pn @ ta @ tn @ file_write_atomic drop ta @ tn @ str_free end
            end
            pa @ pn @ str_free
        end
        clip-tool
        with t in
            t @ 1 == if g_headless @ not clip-internal? not and if a @ n @ tui_clipboard end ret end
            "sh" cmd_new "-c" cmd_arg t @ clip-copy-sh cmd_arg a @ n @ cmd_stdin 2000 cmd_timeout
            dup cmd_run drop cmd_free
        end
    end
end

#clip-system [*] -> [*, addr, len | ok]
# The system clipboard's text (a new string), when there is a system
# clipboard and it has some.
word clip-system
    clip-tool
    with t in
        t @ 1 == if 0 0 0 ret end
        t @ clip-paste-cmd 1000 cmd_timeout
        dup cmd_capture
        with c oa on ea en code in
            ea @ en @ str_free c @ cmd_free
            code @ 0 != on @ 0 == or if oa @ on @ str_free 0 0 0 ret end
            oa @ on @ 1
        end
    end
end

#clip-read [*] -> [*]
# The clipboard register (27) made the clipboard's text: the system's when
# it has some (lines when it ends a line; lev's kind when it is what lev
# put there), else what a lev put in its file, else as it is.
word clip-read
    0 0 -1
    with la ln lk in
        "clipboard" state-path
        with pa pn in
            pn @ if
                pa @ pn @ file_read
                with fa fn ok in
                    ok @ if
                        fa @ fn @ "lev-clipboard " starts_with? if
                            fa @ fn @ 10 index_of_byte
                            with nl in
                                nl @ 14 > if
                                    fa @ nl @ + 1 + fn @ nl @ - 1 - str_copy ln swap ! la swap !
                                    fa @ 14 + nl @ 14 - parse_int not if drop 0 end lk swap !
                                end
                            end
                        end
                        fa @ fn @ str_free
                    end
                end
            end
            pa @ pn @ str_free
        end
        clip-system if
            with sa sn in
                lk @ 0 >= if sa @ sn @ la @ ln @ streq else 0 end
                if
                    sa @ sn @ str_free
                else
                    sn @ 0 > if sa @ sn @ + 1 - c@ 10 == else 0 end lk swap !
                    la @ if la @ ln @ str_free end
                    la sa @ ! ln sn @ !
                end
            end
        else
            2drop
        end
        lk @ 0 >= if
            g_regs @ 27 da_get strbuf_reset la @ ln @ strbuf_append drop
            g_reglines @ lk @ 27 da_set
        end
        la @ if la @ ln @ str_free end
    end
end

#reg-index [* | char] -> [* | index]
# The register a character names: 0 the unnamed one ("), 1-26 a-z (A-Z
# too: appended to), 27 the clipboard (+ and *), 28 the last yank (0), 29
# the black hole (_); -1 for none.
word reg-index
    with c in
        c @ 34 == if 0 ret end
        c @ 97 >= c @ 122 <= and if c @ 96 - ret end
        c @ 65 >= c @ 90 <= and if c @ 64 - ret end
        c @ 43 == c @ 42 == or if 27 ret end
        c @ 48 == if 28 ret end
        c @ 95 == if 29 ret end
        -1
    end
end

#reg-put [*, reg, addr, len | lines] -> [*]
# The text in the register (after what it has, with append).
word reg-put
    with r a n l in
        g_regapp @ r @ 1 >= and r @ 26 <= and g_regs @ r @ da_get strbuf_len 0 > and if
            g_regs @ r @ da_get
            with sb in
                # (lines after characters, or the other way: lines)
                l @ g_reglines @ r @ da_get or
                with k in
                    k @ if
                        sb @ strbuf_len 0 > if sb @ strbuf_str + 1 - c@ 10 != if sb @ 10 strbuf_append_char drop end end
                    end
                    sb @ a @ n @ strbuf_append drop
                    k @ if sb @ strbuf_str + 1 - c@ 10 != if sb @ 10 strbuf_append_char drop end end
                    g_reglines @ k @ 1 min l @ 2 == if drop 2 end r @ da_set
                end
            end
            ret
        end
        g_regs @ r @ da_get strbuf_reset a @ n @ strbuf_append drop
        g_reglines @ l @ r @ da_set
    end
end

#reg-set [*, addr, len | lines] -> [*]
# Puts the text in the register the command names and in the unnamed one
# (a yank in "0 too; the clipboard's on the system's clipboard; "_ keeps
# nothing).  With clipboard=unnamed what has no register goes to the
# clipboard too.
word reg-set
    with a n l in
        g_regsel @
        with r in
            r @ 29 == if ret end
            r @ 0 < g_clip_unnamed @ and if r 27 ! end
            r @ 0 max a @ n @ l @ reg-put
            r @ 27 == if g_regs @ 27 da_get strbuf_str g_reglines @ 27 da_get clip-write end
            # (the unnamed register: what the named one has now)
            r @ 0 > if
                g_regs @ r @ da_get strbuf_str str_copy
                with ca cn in 0 ca @ cn @ g_reglines @ r @ da_get reg-put ca @ cn @ str_free end
            end
            g_yanking @ r @ 0 <= r @ 27 == or and if 28 a @ n @ l @ reg-put end
        end
    end
end

#reg-get [*] -> [*, addr, len | lines]
# The register the command names (borrowed): the clipboard's read from
# the system first; "_ empty.  With clipboard=unnamed no register is the
# clipboard.
word reg-get
    g_regsel @
    dup 29 == if drop "" 0 ret end
    dup 0 < g_clip_unnamed @ and if drop 27 end
    0 max
    dup 27 == if clip-read end
    dup g_regs @ swap da_get strbuf_str rot g_reglines @ swap da_get
end

# ---------------------------------------------------------------------------
#  Changing the text
# ---------------------------------------------------------------------------

#ins [*, pos, addr | len] -> [*]
word ins with p a n in ctb p @ a @ n @ tb_insert end end

#del [*, pos | len] -> [*]
word del dup 0 > if ctb -rot tb_delete else 2drop end end

#slice [*, pos | len] -> [*, addr | len]
# The text from pos, a new string.
word slice ctb -rot tb_slice end

#range-lines [*, from | to] -> [*, start | end]
# The lines from from's to to's, whole: the start of the first and the
# start of the line after the last (the text's end for the last line).
word range-lines
    with a b in
        a @ b @ min line-of lstart
        a @ b @ max line-of 1 + lstart
    end
end

#indent-of [* | line] -> [*, addr | len]
# The line's indentation (its leading spaces and tabs), a new string.
word indent-of
    dup first-nonblank swap lstart tuck - slice
end

#indent-text [* | width] -> [*, addr | len]
# Indentation of the width in columns: tabs and spaces, or spaces alone
# with expandtab (a new string).
word indent-text
    with w in
        32 strbuf_new
        g_expand @ not if w @ g_tabstop @ / upto drop 9 strbuf_append_char end w w @ g_tabstop @ % ! end
        w @ upto drop 32 strbuf_append_char end
        strbuf_detach
    end
end

#indent-width [* | line] -> [* | width]
# The width in columns of the line's indentation.
word indent-width
    dup lstart swap first-nonblank
    with s e in
        0 e @ s @ - 0 max upto
            s @ + ctb swap tb_byte 9 == if g_tabstop @ over g_tabstop @ % - + else 1 + end
        end
    end
end

#shift-lines [*, first, last | dir] -> [*]
# Indents the lines by sw columns (dir 1) or takes up to sw columns of
# indentation away (-1), counting columns (a tab is as wide as it shows),
# the indentation made again of tabs and spaces (spaces with expandtab);
# empty lines stay empty.
word shift-lines
    with l1 l2 d in
        l1 @
        while dup l2 @ <= do
            with l in
                l @ lend l @ lstart > if
                    l @ indent-width
                    with w in
                        d @ 0 > if w @ g_sw @ + else w @ g_sw @ - 0 max end
                        indent-text
                        with ia in_ in
                            l @ lstart l @ first-nonblank l @ lstart - 0 max
                            with s k in ctb s @ k @ ia @ in_ @ tb_replace end
                            ia @ in_ @ str_free
                        end
                    end
                end
                l @ 1 +
            end
        end
        drop
    end
end

# ---------------------------------------------------------------------------
#  Commands: their start and end (undo groups, the repeat)
# ---------------------------------------------------------------------------

#command-start [*] -> [*]
# A command's first key: an undo group opens for its changes, its keys are
# kept for the repeat.
word command-start
    # (a map's keys are a part of the command that typed it)
    g_maprun @ if ret end
    g_incmd 1 !
    g_rec @ da_clear drop
    g_isdot 0 !
    g_changes_at g_changes @ !
    g_replay @ 0 == g_mc_grp @ 0 == and if ctb dup tb_group_begin g_group_tb swap ! end
    g_msg @ strbuf_reset drop
end

#command-end [*] -> [*]
# The command is complete: its group ends; when it changed the text, its
# keys are what . repeats.
word command-end
    g_maprun @ if ret end
    g_incmd 0 !
    g_replay @ 0 == if
        g_group_tb @ g_mc_grp @ 0 == and if g_group_tb @ tb_group_end g_group_tb 0 ! end
        g_changes @ g_changes_at @ != g_isdot @ not and if
            g_dot @ da_clear drop
            g_rec @ da_len upto g_dot g_rec @ rot da_get push end
        end
    end
end

#idle? [*] -> [* | flag]
# 1 when no command is half typed.
word idle?
    g_pend @ da_len 0 == g_op @ 0 == and g_count @ 0 == and g_charq @ 0 == and
    g_regsel @ 0 < and g_ctrlw @ 0 == and
    g_mode @ M_NORMAL == visual? or and
end

#reset-op [*] -> [*]
# Forgets what was half typed.
word reset-op
    g_op 0 ! g_opcount 0 ! g_count 0 ! g_charq 0 ! g_pend @ da_clear drop g_xheld 0 !
    g_regsel -1 ! g_regapp 0 ! g_ctrlw 0 !
end

# ---------------------------------------------------------------------------
#  Operators
# ---------------------------------------------------------------------------

#enter-insert [* | pos] -> [*]
# Insert mode, the cursor at pos.
word enter-insert cpos! g_mode M_INSERT ! g_ai_line -1 ! end

#ai-set [* | indent_len] -> [*]
# The cursor's line counts as autoindented when autoindent gave it an
# indentation (its length): Esc or Enter with nothing after it there
# takes the indentation away.
word ai-set
    g_autoindent @ and if cline else -1 end g_ai_line swap !
end

#ws-line? [* | line] -> [* | flag]
# Whether the line is spaces and tabs only (and not empty).
word ws-line?
    ltext
    with a n in
        n @ 0 == if 0 ret end
        n @ upto a @ swap + c@ dup 32 != swap 9 != and if 0 ret end end
        1
    end
end

#ai-drop [*] -> [*]
# The indentation autoindent gave the cursor's line taken away when the
# line has nothing else.
word ai-drop
    g_ai_line @ cline == if
        cline ws-line? if
            cline lstart
            with s in s @ cline lend s @ - del s @ cpos! end
        end
    end
    g_ai_line -1 !
end

#op-delete [*, start, end | lines] -> [*]
# Deletes the range, put in the register first.
word op-delete
    with s e l in
        s @ e @ s @ - slice
        with a n in
            l @ if
                n @ 0 > a @ n @ + 1 - c@ 10 != and if
                    a @ n @ "\n" str_cat a @ n @ str_free n swap ! a swap !
                end
            end
            a @ n @ l @ reg-set
            a @ n @ str_free
        end
        s @ e @ s @ - del
        s @ cpos!
        l @ if cline first-nonblank cpos! end
    end
end

#op-yank [*, start, end | lines] -> [*]
word op-yank
    with s e l in
        s @ e @ s @ - slice
        with a n in
            l @ n @ 0 > and if
                a @ n @ + 1 - c@ 10 != if a @ n @ "\n" str_cat a @ n @ str_free n swap ! a swap ! end
            end
            g_yanking 1 ! a @ n @ l @ reg-set g_yanking 0 !
            a @ n @ str_free
        end
        # (lines yanked from the cursor's line on: the cursor stays)
        l @ s @ line-of cline == and not if s @ cpos! end
    end
end

#op-change [*, start, end | lines] -> [*]
# Deletes the range and goes to insert mode there; for lines the last
# newline stays (and the first line's indentation, with autoindent).
word op-change
    with s e l in
        l @ if
            e @ tlen < e @ 0 > and if e @ 1 - ctb swap tb_byte 10 == if e e @ 1 - ! end end
            s @ e @ s @ - slice 1 reg-set_lines
            s @ line-of indent-of
            with ia in_ in
                s @ e @ s @ - del
                g_autoindent @ if s @ ia @ in_ @ ins end
                ia @ in_ @ str_free
                s @ in_ @ g_autoindent @ * + enter-insert
                in_ @ ai-set
            end
            ret
        end
        s @ e @ s @ - slice
        with a n in a @ n @ 0 reg-set a @ n @ str_free end
        s @ e @ s @ - del
        s @ enter-insert
    end
end

#reg-set_lines [*, addr, len | lines] -> [*]
# reg-set for a string to free (a newline ended when it holds lines).
word reg-set_lines
    with a n l in
        l @ n @ 0 > and a @ n @ + 1 - c@ 10 != and if
            a @ n @ "\n" str_cat a @ n @ str_free n swap ! a swap !
        end
        a @ n @ l @ reg-set
        a @ n @ str_free
    end
end

#op-case [*, start, end | how] -> [*]
# Changes the case of the range: 0 swaps it, 1 upper, 2 lower.
word op-case
    with s e how in
        s @ e @ s @ - slice
        with a n in
            how @ 1 == if a @ n @ utf8_upper else
                how @ 2 == if a @ n @ utf8_lower else a @ n @ __lev_swapcase end
            end
            with ua un in
                ua @ un @ a @ n @ streq not if s @ n @ ctb -rot ua @ un @ tb_replace end
                ua @ un @ str_free
            end
            a @ n @ str_free
        end
        s @ cpos!
    end
end

#__lev_swapcase [*, addr | len] -> [*, addr | len]
# The text with each letter's case swapped, a new string.
word __lev_swapcase
    with a n in
        n @ strbuf_new
        while n @ 0 > do
            a @ n @ utf8_decode
            with cp size in
                cp @ uc_upper cp @ == if cp @ uc_lower else cp @ uc_upper end
                with c in
                    8 alloc
                    with buf in buf @ c @ utf8_encode buf @ swap strbuf_append buf @ 8 free end
                end
                a a @ size @ + ! n n @ size @ - !
            end
        end
        strbuf_detach
    end
end

#apply-op [*, from, to | kind] -> [*]
# Runs the operator waiting on the text between the positions.
word apply-op
    with a b kind in
        a @ b @ min a @ b @ max
        with s e in
            kind @ MK_LINE == if s @ e @ range-lines e swap ! s swap ! end
            kind @ MK_INCL == if e e @ next-char ! end
            kind @ MK_LINE ==
            with l in
                g_op @
                with op in
                    op @ 100 == if s @ e @ l @ op-delete end
                    op @ 121 == if s @ e @ l @ op-yank end
                    op @ 99 == if s @ e @ l @ op-change end
                    op @ 62 == op @ 60 == or if
                        s @ line-of e @ 1 - s @ max line-of op @ 62 == if 1 else -1 end shift-lines
                        s @ line-of first-nonblank cpos!
                    end
                    op @ 126 == if s @ e @ 0 op-case end
                    op @ 85 == if s @ e @ 1 op-case end
                    op @ 117 == if s @ e @ 2 op-case end
                    op @ 122 == if s @ line-of e @ 1 - s @ max line-of fold-create end
                end
            end
        end
        g_op 0 ! g_opcount 0 ! g_count 0 ! g_regsel -1 ! g_jump 0 !
        g_mode @ M_INSERT != if clamp-normal end
    end
end

#start-op [* | op] -> [*]
# An operator: it waits for a motion (or itself again, for lines).
word start-op
    g_op swap ! g_opcount g_count @ ! g_count 0 !
end

#op-lines [*] -> [*]
# The operator typed twice: count lines from the cursor's.
word op-lines
    g_opcount @ 1 max g_count @ 1 max *
    cline
    with k l in
        cbuf any-closed? if
            # (a closed fold counts as one line, and goes whole)
            cbuf l @ disp-start l swap !
            l @ k @ 1 - upto drop cbuf swap disp-next end
            nlines 1 - min
            cbuf over fold-closed-at if nip nip else 2drop end
            with l2 in l @ lstart l2 @ lstart MK_LINE apply-op end
            ret
        end
        l @ k @ + 1 - nlines 1 - min
        with l2 in l @ lstart l2 @ lstart MK_LINE apply-op end
    end
end

# ---------------------------------------------------------------------------
#  Motions
# ---------------------------------------------------------------------------

#motion-finish [* | pos] -> [*]
# Where a motion went: the operator waiting acts up to there, or the
# cursor moves there.  -1: nowhere (the command is cancelled); -2: the
# motion waits for more (a character, the command line).
word motion-finish
    dup -2 == if drop ret end
    dup 0 < if drop reset-op g_tstart -1 ! g_jump 0 ! g_failed 1 ! ret end
    g_tstart @ 0 >= if g_tstart @ g_tstart -1 ! g_jump 0 ! tobj-finish ret end
    g_op @ if g_jump 0 ! cpos swap g_mkind @ apply-op ret end
    g_jump @ if jump-push g_jump 0 ! end
    cpos!
    g_mode @ M_NORMAL == if clamp-normal end
    g_keepwant @ not if set-want end
    g_count 0 !
end

#mfail? [* | pos] -> [* | pos]
# A motion that moves by a step (h j k l w b e): where it went, a failure
# (a macro stops) when that is where the cursor is.
word mfail?
    dup cpos == g_op @ 0 == and if g_failed 1 ! end
end

#run-motion [* | q] -> [*]
# Runs a motion's quotation (the operator's count and the motion's
# multiplied).
word run-motion
    g_op @ if g_opcount @ g_count @ or if g_count g_opcount @ 1 max g_count @ 1 max * ! end end
    g_mkind MK_EXCL ! g_keepwant 0 ! g_want_end 0 ! g_tstart -1 !
    qcall
    motion-finish
end

#tobj-finish [*, pos | start] -> [*]
# A text object from start to pos: the operator's range, or visual mode's
# selection.
word tobj-finish
    with p st in
        g_op @ if st @ p @ g_mkind @ apply-op ret end
        visual? not if reset-op ret end
        g_mkind @ MK_LINE == if g_mode M_VLINE ! end
        g_vanchor @ st @ tb_mark_set
        g_mkind @ MK_EXCL == p @ st @ > and if
            # (the last byte of the last character)
            p @ 1 -
            while dup st @ > if dup ctb swap tb_byte 192 band 128 == else 0 end do 1 - end
            cpos!
        else
            p @ cpos!
        end
        g_count 0 !
    end
end

#tobj-word [* | around] -> [* | pos]
# iw (0) and aw (1): the word at the cursor (a run of spaces is one too),
# with the spaces after it (or before it, when none follow).
word tobj-word
    ctb tb_text cpos
    with ar a n p in
        p @ n @ >= if a @ n @ str_free g_big 0 ! -1 ret end
        a @ p @ cls-at p @ p @
        with c st e in
            while st @ 0 > if a @ st @ 1 - cls-at c @ == a @ st @ 1 - + c@ 10 != and else 0 end do st st @ 1 - ! end
            while e @ n @ < if a @ e @ cls-at c @ == a @ e @ + c@ 10 != and else 0 end do e e @ 1 + ! end
            ar @ if
                e @
                while e @ n @ < if a @ e @ + c@ dup 32 == swap 9 == or else 0 end do e e @ 1 + ! end
                e @ == if
                    while st @ 0 > if a @ st @ 1 - + c@ dup 32 == swap 9 == or else 0 end do st st @ 1 - ! end
                end
            end
            a @ n @ str_free
            g_big 0 !
            g_tstart st @ ! g_mkind MK_EXCL !
            e @
        end
    end
end

#find-open [*, addr, from, open | close] -> [* | i]
# The open bracket at or before from that is not closed before from, -1
# for none.
word find-open
    0 with a i o c depth in
        while i @ 0 >= do
            a @ i @ + c@ o @ == if depth @ 0 == if i @ ret end depth depth @ 1 - ! end
            a @ i @ + c@ c @ == if depth depth @ 1 + ! end
            i i @ 1 - !
        end
        -1
    end
end

#find-close [*, addr, len, from, open | close] -> [* | i]
# The close bracket that closes an open one just before from, -1 for none.
word find-close
    0 with a n i o c depth in
        while i @ n @ < do
            a @ i @ + c@ c @ == if depth @ 0 == if i @ ret end depth depth @ 1 - ! end
            a @ i @ + c@ o @ == if depth depth @ 1 + ! end
            i i @ 1 + !
        end
        -1
    end
end

#tobj-pair [*, open, close | around] -> [* | pos]
# i( a( and the other brackets: inside the pair around the cursor, or with
# the brackets.
word tobj-pair
    ctb tb_text cpos
    with o c ar a n p in
        p @ n @ < if a @ p @ + c@ c @ == else 0 end if p @ 1 - else p @ end
        a @ swap o @ c @ find-open
        with st in
            st @ 0 < if a @ n @ str_free -1 ret end
            a @ n @ st @ 1 + o @ c @ find-close
            with e in
                a @ n @ str_free
                e @ 0 < if -1 ret end
                g_mkind MK_EXCL !
                ar @ if g_tstart st @ ! e @ 1 + ret end
                # (the lines between when the pair's open ends its line and
                # its close starts one, after the indentation: linewise)
                ctb st @ 1 + tb_byte 10 == e @ line-of first-nonblank e @ == and
                st @ line-of 1 + e @ line-of 1 - <= and if
                    g_mkind MK_LINE !
                    g_tstart st @ line-of 1 + lstart ! e @ line-of 1 - lstart ret
                end
                g_tstart st @ 1 + ! e @
            end
        end
    end
end

#tobj-quote [*, quote | around] -> [* | pos]
# i" a" i' a' i` a`: inside the quotes around the cursor on its line (the
# quotes pair up from the line's start; the first pair after the cursor
# when it is in none), or with them.
word tobj-quote
    cline dup ltext rot lstart cpos
    with qc ar a n ls p in
        p @ ls @ - -1 -1 0
        with off st e i in
            while i @ n @ < e @ 0 < and do
                a @ i @ + c@ qc @ == if i @ 0 > if a @ i @ + 1 - c@ 92 != else 1 end else 0 end if
                    st @ 0 < if st i @ ! else i @ off @ >= if e i @ ! else st -1 ! end end
                end
                i i @ 1 + !
            end
            a @ n @ str_free
            e @ 0 < if -1 ret end
            g_mkind MK_EXCL !
            ar @ if g_tstart ls @ st @ + ! ls @ e @ + 1 + ret end
            g_tstart ls @ st @ + 1 + ! ls @ e @ +
        end
    end
end

#tobj-para [* | around] -> [* | pos]
# ip (0) and ap (1): the paragraph's lines (the empty lines after it too).
word tobj-para
    cline dup
    with ar l1 l2 in
        l1 @ blank-line?
        with b in
            while l1 @ 0 > if l1 @ 1 - blank-line? b @ == else 0 end do l1 l1 @ 1 - ! end
            while l2 @ 1 + nlines < if l2 @ 1 + blank-line? b @ == else 0 end do l2 l2 @ 1 + ! end
            ar @ if
                while l2 @ 1 + nlines < if l2 @ 1 + blank-line? b @ != else 0 end do l2 l2 @ 1 + ! end
            end
        end
        g_mkind MK_LINE !
        g_tstart l1 @ lstart !
        l2 @ lstart
    end
end

#m-left [*] -> [* | pos]
word m-left
    cpos cline lstart
    with p ls in
        count1 p @ ls @ - min upto drop p @ ls @ > if p p @ prev-char ! end end
        p @
    end
end

#m-right [*] -> [* | pos]
# Right, to the line's last character (to its end after an operator).
word m-right
    cpos cline
    with p l in
        l @ lend
        g_op @ 0 == g_mode @ M_NORMAL == and if drop l @ last-char end
        with lim in
            count1 lim @ p @ - 0 max min upto drop p @ lim @ < if p p @ next-char ! end end
            p @ lim @ min
        end
    end
end

#m-down [*] -> [* | pos]
word m-down
    g_mkind MK_LINE ! g_keepwant 1 !
    cbuf any-closed? not if
        cline count1 +
        dup nlines >= if g_op @ if drop -1 ret end drop nlines 1 - end
        g_win @ Win.want@ goto-col ret
    end
    # (a closed fold is one line)
    cline count1 upto drop cbuf swap disp-next end
    dup nlines >= if g_op @ if drop -1 ret end drop nlines 1 - cbuf swap disp-start end
    g_op @ if cbuf over fold-closed-at if nip nip else 2drop end end
    g_win @ Win.want@ goto-col
end

#m-up [*] -> [* | pos]
word m-up
    g_mkind MK_LINE ! g_keepwant 1 !
    cbuf any-closed? not if
        cline count1 -
        dup 0 < if g_op @ if drop -1 ret end drop 0 end
        g_win @ Win.want@ goto-col ret
    end
    cbuf cline disp-start
    dup count1 < if g_op @ if drop -1 ret end end
    count1 upto drop dup 0 > if 1 - cbuf swap disp-start end end
    g_win @ Win.want@ goto-col
end

#m-bol [*] -> [* | pos]
word m-bol cline lstart end

#m-first [*] -> [* | pos]
word m-first cline first-nonblank end

#m-eol [*] -> [* | pos]
# The line's end: its last character (count - 1 lines down).
word m-eol
    g_mkind MK_INCL ! g_want_end 1 !
    cline count1 1 - + nlines 1 - min
    dup lend over lstart == if lstart g_mkind MK_EXCL ! ret end
    g_mode @ M_INSERT == if lend ret end
    last-char
end

#m-line [*] -> [* | pos]
# Line count (G), the last for none.
word m-line
    g_mkind MK_LINE !
    g_count @ if g_count @ 1 - else nlines 1 - end
    0 max nlines 1 - min first-nonblank
end

#m-top [*] -> [* | pos]
# Line count (gg), the first for none.
word m-top
    g_mkind MK_LINE !
    g_count @ if g_count @ 1 - else 0 end
    0 max nlines 1 - min first-nonblank
end

#byte-class [* | byte] -> [* | class]
# For w, b and e: 0 a space, 1 a letter, digit, _ or a byte of a
# character past ASCII, 2 other punctuation.
word byte-class
    with c in
        c @ 32 == c @ 9 == or c @ 10 == or c @ 13 == or if 0 ret end
        c @ 128 >= if 1 ret end
        c @ 48 >= c @ 57 <= and if 1 ret end
        c @ 65 >= c @ 90 <= and if 1 ret end
        c @ 97 >= c @ 122 <= and if 1 ret end
        c @ 95 == if 1 ret end
        2
    end
end

global g_big                    # 1 for W B E: only spaces part words

#cls-at [*, addr | i] -> [* | class]
word cls-at + c@ byte-class dup 0 != g_big @ and if drop 1 end end

#word-fwd [*, addr, len | p] -> [* | p]
# The start of the next word (w): past the word at p, then past spaces,
# stopping at an empty line.
word word-fwd
    with a n p in
        p @ n @ >= if n @ ret end
        a @ p @ cls-at
        with c in
            c @ 0 != if
                while p @ n @ < if a @ p @ cls-at c @ == else 0 end do p p @ 1 + ! end
            end
            while p @ n @ < if a @ p @ cls-at 0 == else 0 end do
                a @ p @ + c@ 10 == p @ 1 + n @ < and if
                    a @ p @ + 1 + c@ 10 == if p @ 1 + ret end
                end
                p p @ 1 + !
            end
            p @
        end
    end
end

#word-end [*, addr, len | p] -> [* | p]
# The end of the word (e): the last character of the next word's run (its
# first byte).
word word-end
    with a n p in
        p p @ 1 + !
        while p @ n @ < if a @ p @ + c@ 192 band 128 == else 0 end do p p @ 1 + ! end
        while p @ n @ < if a @ p @ cls-at 0 == else 0 end do p p @ 1 + ! end
        p @ n @ >= if a @ n @ 1 - 0 max char-start-at ret end
        a @ p @ cls-at
        with c in
            while p @ 1 + n @ < if a @ p @ 1 + cls-at c @ == else 0 end do p p @ 1 + ! end
        end
        a @ p @ char-start-at
    end
end

#word-back [*, addr, len | p] -> [* | p]
# The start of the word before (b).
word word-back
    with a n p in
        p @ 0 <= if 0 ret end
        p p @ 1 - !
        while p @ 0 > if a @ p @ cls-at 0 == else 0 end do p p @ 1 - ! end
        a @ p @ cls-at
        with c in
            while p @ 0 > if a @ p @ 1 - cls-at c @ == else 0 end do p p @ 1 - ! end
        end
        p @
    end
end

#words-in [*, lo, hi | how] -> [* | pos]
# m-words's work on the text from lo to hi.
word words-in
    with lo hi how in
        lo @ hi @ lo @ - slice cpos lo @ - dup
        with a n p q in
            count1 upto
                with i in
                    q p @ !
                    how @ 0 == if a @ n @ p @ word-fwd p swap ! end
                    how @ 1 == if
                        # (cw on a word's last character: that character)
                        i @ 0 == g_op @ 99 == and if a @ n @ p @ 1 - word-end else a @ n @ p @ word-end end
                        p swap !
                    end
                    how @ 2 == if a @ n @ p @ word-back p swap ! end
                    # (nowhere further: the count's rest is the same)
                    p @ q @ == i @ 0 > g_op @ 99 != or how @ 1 != or and if break end
                end
            end
            a @ n @ str_free
            # (an operator with w: when the last word moved over ends its line,
            # the end of that line, not the next line's first word)
            how @ 0 == g_op @ and if
                p @ lo @ + line-of q @ lo @ + line-of > if q @ lo @ + line-of lend lo @ - p swap ! end
            end
            p @ lo @ +
        end
    end
end

#m-words [* | how] -> [* | pos]
# w (0), e (1) or b (2), count times, over the whole text.
word m-words
    # (the lines around the cursor, as far as the count could go; the
    # whole text when the words run off them)
    cline count1 2 + - 0 max lstart
    cline count1 2 + + nlines 1 - min lend
    with how lo hi in
        lo @ hi @ how @ words-in
        dup lo @ <= lo @ 0 > and over hi @ >= hi @ tlen < and or if
            drop 0 tlen how @ words-in
        end
        g_big 0 !
        how @ 1 == if g_mkind MK_INCL ! end
    end
end

#m-w [*] -> [* | pos]
# w; cw is ce on a word.
word m-w
    g_op @ 99 == if
        cpos ctb swap tb_byte byte-class 0 != if g_big @ 1 m-words-big ret end
    end
    0 m-words
end

#m-words-big [*, big | how] -> [* | pos]
word m-words-big swap g_big swap ! m-words end

#char-start-at [*, addr | p] -> [* | p]
# The start of the UTF-8 character whose byte p is.
word char-start-at
    with a p in
        while p @ 0 > if a @ p @ + c@ 192 band 128 == else 0 end do p p @ 1 - ! end
        p @
    end
end

#find-char [*, how | char] -> [* | pos]
# On the line: the count'th char after the cursor (f: 0), before it (F:
# 1), before that one (t: 2), after the one before (T: 3); -1 for none.
# Characters, not bytes: f finds a non-ASCII one too.
word find-char
    with how ch in
        g_last_f how @ ! g_last_fc ch @ !
        cline dup ltext rot lstart
        with a n ls in
            cpos ls @ - count1
            with q k in
                how @ 0 == how @ 2 == or if
                    while k @ 0 > do
                        q @ n @ < if a @ q @ + n @ q @ - utf8_decode nip q @ + q swap ! end
                        q @ n @ >= if a @ n @ str_free -1 ret end
                        a @ q @ + n @ q @ - utf8_decode drop ch @ == if k k @ 1 - ! end
                    end
                    how @ 2 == if a @ q @ 1 - char-start-at q swap ! end
                    a @ n @ str_free
                    g_mkind MK_INCL !
                    q @ ls @ + ret
                end
                while k @ 0 > do
                    q @ 0 <= if a @ n @ str_free -1 ret end
                    a @ q @ 1 - char-start-at q swap !
                    a @ q @ + n @ q @ - utf8_decode drop ch @ == if k k @ 1 - ! end
                end
                how @ 3 == if a @ q @ + n @ q @ - utf8_decode nip q @ + q swap ! end
                a @ n @ str_free
                q @ ls @ +
            end
        end
    end
end

#f-char [* | key] -> [*]
# The character after f F t T: the motion goes on with it.
word f-char g_charq_arg @ swap find-char motion-finish end

#m-fchar [* | how] -> [* | pos]
# f F t T: wait for the character.
word m-fchar g_charq_arg swap ! g_charq &f-char ! -2 end

#m-repeat-f [* | reverse] -> [* | pos]
# ; (0) and , (1): the last f F t T again (the other way for ,).
word m-repeat-f
    g_last_fc @ 0 == if drop -1 ret end
    if g_last_f @ 1 bxor else g_last_f @ end
    g_last_f @ g_last_fc @
    with how lf lc in
        how @ lc @ find-char
        g_last_f lf @ !
    end
end

#m-match [*] -> [* | pos]
# %: the bracket matching the one at the cursor or after it on the line.
word m-match
    g_mkind MK_INCL !
    ctb tb_text cpos cline lend
    with a n p le in
        while p @ le @ < if a @ p @ + c@ "()[]{}" rot index_of_byte 0 < else 0 end do p p @ 1 + ! end
        p @ le @ >= if a @ n @ str_free -1 ret end
        a @ p @ + c@
        with c in
            "([{)]}" c @ index_of_byte
            with k in
                "([{)]}" drop k @ 3 + 6 % + c@
                with mate in
                    k @ 3 < if 1 else -1 end 1
                    with dir depth in
                        while depth @ 0 > do
                            p p @ dir @ + !
                            p @ 0 < p @ n @ >= or if a @ n @ str_free -1 ret end
                            a @ p @ + c@ c @ == if depth depth @ 1 + ! end
                            a @ p @ + c@ mate @ == if depth depth @ 1 - ! end
                        end
                    end
                end
            end
        end
        a @ n @ str_free
        p @
    end
end

#m-para [* | dir] -> [* | pos]
# } (1) and { (-1): the next or previous empty line.
word m-para
    cline
    with d l in
        count1 upto
            drop
            # (past empty lines, then to the next one)
            while l @ d @ + 0 >= l @ d @ + nlines < and if l @ blank-line? else 0 end do l l @ d @ + ! end
            while l @ d @ + 0 >= l @ d @ + nlines < and if l @ d @ + blank-line? not else 0 end do l l @ d @ + ! end
            l l @ d @ + 0 max nlines 1 - min !
        end
        d @ 0 > l @ nlines 1 - == and l @ blank-line? not and if l @ lend ret end
        l @ lstart
    end
end

#m-screen [* | where] -> [* | pos]
# H (0), M (1), L (2): a line of the window.
word m-screen
    g_mkind MK_LINE !
    g_win @ Win.top@ g_win @ Win.h@ nlines g_win @ Win.top@ - min
    with w top h in
        w @ 0 == if top @ count1 1 - + else top @ h @ + count1 - end
        w @ 1 == if drop top @ h @ 1 - 2 / + end
        top @ max top @ h @ + 1 - min first-nonblank
    end
end

# ---------------------------------------------------------------------------
#  Patterns as vim writes them
# ---------------------------------------------------------------------------
#
# / ? :s :g and the like take vim's patterns, 'magic' as vim's default:
# \( \) \| \+ \? \= \{n,m} \{-} \< \> and the classes \a \l \u \x \h ...;
# \v very magic (the operators without backslashes), \m, \M nomagic, \V
# very nomagic; \c \C the case ignored, not.  vre turns one into the regex
# syntax of regex.sl (Python's).

global g_vre_err                # 1 when the last translation failed (\zs \ze)

#vre-class [* | c] -> [*, addr | len]
# What \c is as a regex: a class or a boundary (0 0 for none).
word vre-class
    dup 115 == over 83 == or over 100 == or over 68 == or over 119 == or over 87 == or if
        drop 0 0 ret
    end
    dup 97 == if drop "[A-Za-z]" ret end
    dup 65 == if drop "[^A-Za-z]" ret end
    dup 108 == if drop "[a-z]" ret end
    dup 76 == if drop "[^a-z]" ret end
    dup 117 == if drop "[A-Z]" ret end
    dup 85 == if drop "[^A-Z]" ret end
    dup 120 == if drop "[0-9A-Fa-f]" ret end
    dup 88 == if drop "[^0-9A-Fa-f]" ret end
    dup 104 == if drop "[A-Za-z_]" ret end
    dup 72 == if drop "[^A-Za-z_]" ret end
    dup 111 == if drop "[0-7]" ret end
    dup 79 == if drop "[^0-7]" ret end
    dup 105 == over 107 == or if drop "\\w" ret end
    dup 102 == if drop "[\\w./~+-]" ret end
    dup 112 == if drop "[ -~]" ret end
    dup 60 == over 62 == or if drop "\\b" ret end
    dup 110 == if drop "\\n" ret end
    dup 116 == if drop "\\t" ret end
    dup 101 == if drop "\\x1b" ret end
    dup 114 == if drop "\\r" ret end
    drop 0 0
end

#vre-lit [*, sb | c] -> [* | sb]
# The byte as itself (a backslash before the regex's operators).
word vre-lit
    with sb c in
        "\\.^$|?*+()[]{}" c @ index_of_byte 0 >= if sb @ 92 strbuf_append_char drop end
        sb @ c @ strbuf_append_char
    end
end

#vre-posix [*, addr | len] -> [*, addr | len]
# A [:name:] class's bytes, for inside a set (0 0 for a name not known).
word vre-posix
    with a n in
        a @ n @ "[:alpha:]" streq if "A-Za-z" ret end
        a @ n @ "[:digit:]" streq if "0-9" ret end
        a @ n @ "[:alnum:]" streq if "A-Za-z0-9" ret end
        a @ n @ "[:upper:]" streq if "A-Z" ret end
        a @ n @ "[:lower:]" streq if "a-z" ret end
        a @ n @ "[:space:]" streq if " \\t\\n\\r\\f\\v" ret end
        a @ n @ "[:blank:]" streq if " \\t" ret end
        a @ n @ "[:xdigit:]" streq if "0-9A-Fa-f" ret end
        a @ n @ "[:punct:]" streq if "!-/:-@\\[-`{-~" ret end
        0 0
    end
end

#vre-set [*, sb, addr, len | i] -> [* | i]
# The set [...] at i copied (its [:name:] classes as bytes); where it
# ends.  -1 when it does not end: the [ is a byte then.
word vre-set
    with sb a n i in
        i @ 1 +
        dup n @ < if a @ over + c@ 94 == if 1 + end end
        dup n @ < if a @ over + c@ 93 == if 1 + end end
        begin
            dup n @ >= if drop -1 ret end
            a @ over + c@
            dup 93 == if drop break end
            dup 92 == if drop 2 + continue end
            91 == if
                dup 1 + n @ < if a @ over + 1 + c@ 58 == else 0 end if
                    # ([:name:]: to its :])
                    dup 2 +
                    while dup 1 + n @ < if a @ over + c@ 58 != a @ 2 pick + 1 + c@ 93 != or else 0 end do 1 + end
                    nip 2 +
                    continue
                end
            end
            1 +
        again
        with e in
            sb @ 91 strbuf_append_char drop
            i @ 1 +
            while dup e @ < do
                a @ over + c@ 91 == if dup 1 + e @ < if a @ over + 1 + c@ 58 == else 0 end else 0 end if
                    dup 2 +
                    while dup 1 + e @ < if a @ over + c@ 58 != a @ 2 pick + 1 + c@ 93 != or else 0 end do 1 + end
                    2 +
                    with s t in
                        a @ s @ + t @ s @ - vre-posix
                        dup if sb @ -rot strbuf_append drop else 2drop sb @ a @ s @ + t @ s @ - strbuf_append drop end
                        t @
                    end
                    continue
                end
                a @ over + c@ sb @ swap strbuf_append_char drop
                1 +
            end
            drop
            sb @ 93 strbuf_append_char drop
            e @ 1 +
        end
    end
end

#vre-count [*, sb, addr, len, i | lazy_ok] -> [* | i]
# A count {n,m} from i (after its {; \} or } ends it), as a regex's: {-...}
# the fewest, {} any number.  -1 when it does not end.
word vre-count
    drop
    with sb a n i in
        0 i @
        begin
            dup n @ >= if 2drop -1 ret end
            a @ over + c@ 125 == if break end
            a @ over + c@ 92 == if dup 1 + n @ < if a @ over + 1 + c@ 125 == else 0 end if break end end
            1 +
        again
        with lazy e in
            i @ e @ < if a @ i @ + c@ 45 == else 0 end if lazy 1 ! i i @ 1 + ! end
            e @ i @ == if
                sb @ 42 strbuf_append_char drop
            else
                sb @ 123 strbuf_append_char a @ i @ + e @ i @ - strbuf_append 125 strbuf_append_char drop
            end
            lazy @ if sb @ 63 strbuf_append_char drop end
            a @ e @ + c@ 92 == if e @ 2 + else e @ 1 + end
        end
    end
end

#vre-op? [* | c] -> [* | flag]
# Whether c is one of the operators very magic writes bare and magic with
# a backslash.
word vre-op? "()|+?=" rot index_of_byte 0 >= end

#vre [*, addr | len] -> [*, addr, len | icase]
# The vim pattern as a regex (a new string); icase 1 for \c, 2 for \C, 0
# for neither.  0 0 0 and g_vre_err set for a pattern it cannot take.
word vre
    g_vre_err 0 !
    with a n in
        n @ 2 * 16 + strbuf_new 2 0 0
        with sb m ic i in
            begin
                i @ n @ >= if break end
                a @ i @ + c@
                with c in
                    # (a set: [ in magic and very magic, \[ in the others)
                    c @ 91 == m @ 2 >= and if
                        sb @ a @ n @ i @ vre-set dup 0 >= if i swap ! continue end drop
                        sb @ 91 vre-lit drop i i @ 1 + ! continue
                    end
                    c @ 92 == i @ 1 + n @ < and if
                        a @ i @ + 1 + c@
                        with e in
                            i i @ 2 + !
                            e @ 99 == if ic 1 ! continue end
                            e @ 67 == if ic 2 ! continue end
                            e @ 118 == if m 3 ! continue end
                            e @ 109 == if m 2 ! continue end
                            e @ 77 == if m 1 ! continue end
                            e @ 86 == if m 0 ! continue end
                            e @ 122 == if
                                sb @ strbuf_free g_vre_err 1 !
                                0 0 0 ret
                            end
                            e @ 91 == m @ 2 < and if
                                i i @ 1 - !
                                sb @ a @ n @ i @ vre-set dup 0 >= if i swap ! continue end drop
                                i i @ 1 + ! sb @ 91 vre-lit drop continue
                            end
                            e @ 37 == if
                                i @ n @ < if a @ i @ + c@ 40 == else 0 end if
                                    sb @ "(?:" strbuf_append drop i i @ 1 + ! continue
                                end
                                sb @ 37 vre-lit drop continue
                            end
                            m @ 2 < e @ 46 == e @ 42 == or and if sb @ e @ strbuf_append_char drop continue end
                            e @ 123 == m @ 3 < and if
                                sb @ a @ n @ i @ 1 vre-count dup 0 < if drop sb @ 123 vre-lit drop else i swap ! end
                                continue
                            end
                            e @ vre-op? m @ 3 < and if
                                e @ 61 == if sb @ 63 strbuf_append_char drop else sb @ e @ strbuf_append_char drop end
                                continue
                            end
                            e @ 49 >= e @ 57 <= and if sb @ 92 strbuf_append_char e @ strbuf_append_char drop continue end
                            e @ vre-class dup if sb @ -rot strbuf_append drop continue end 2drop
                            e @ 115 == e @ 83 == or e @ 100 == or e @ 68 == or e @ 119 == or e @ 87 == or if
                                sb @ 92 strbuf_append_char e @ strbuf_append_char drop continue
                            end
                            sb @ e @ vre-lit drop
                        end
                        continue
                    end
                    i i @ 1 + !
                    # (very magic: the operators bare, < > the word's edges)
                    m @ 3 == if
                        c @ 123 == if
                            sb @ a @ n @ i @ 1 vre-count dup 0 < if drop sb @ 123 vre-lit drop else i swap ! end
                            continue
                        end
                        c @ 61 == if sb @ 63 strbuf_append_char drop continue end
                        c @ 60 == c @ 62 == or if sb @ "\\b" strbuf_append drop continue end
                        c @ 37 == i @ n @ < and if a @ i @ + c@ 40 == if sb @ "(?:" strbuf_append drop i i @ 1 + ! continue end end
                        c @ vre-op? c @ 46 == or c @ 42 == or c @ 94 == or c @ 36 == or if sb @ c @ strbuf_append_char drop continue end
                        sb @ c @ vre-lit drop continue
                    end
                    # (magic: . * ^ $ as themselves; nomagic: ^ $ only;
                    # very nomagic: ^ at the start and $ at the end)
                    c @ 94 == m @ 0 > i @ 1 == or and if sb @ 94 strbuf_append_char drop continue end
                    c @ 36 == m @ 0 > i @ n @ == or and if sb @ 36 strbuf_append_char drop continue end
                    c @ 46 == c @ 42 == or m @ 2 >= and if sb @ c @ strbuf_append_char drop continue end
                    sb @ c @ vre-lit drop
                end
            again
            sb @ strbuf_detach ic @
        end
    end
end

#vre-compile [*, addr, len | flags] -> [* | re]
# The vim pattern compiled (0: pat-error says why).
word vre-compile
    with a n f in
        a @ n @ vre
        with ra rn ic in
            g_vre_err @ if 0 ret end
            ic @ 1 == if f f @ REGEX_ICASE bor ! end
            ic @ 2 == if f f @ REGEX_ICASE bnot band ! end
            ra @ rn @ f @ regex_compile
            ra @ rn @ str_free
        end
    end
end

#pat-error [*] -> [*, addr | len]
# Why the last pattern did not compile.
word pat-error
    g_vre_err @ if "\\zs and \\ze are not supported" ret end
    regex_error
end

#search-flags [*, addr | len] -> [* | flags]
# How a search's pattern is compiled: ^ and $ at each line; case ignored
# with ignorecase, but for a pattern with a capital in it with smartcase.
word search-flags
    with a n in
        REGEX_MULTILINE
        g_ic @ if
            0 n @ upto a @ swap + c@ dup 65 >= swap 90 <= and or end
            g_scs @ and not if REGEX_ICASE bor end
        end
    end
end

#line-last-match [*, re, text, text_len, line | limit] -> [* | pos]
# The last match on the line (the text the buffer's) starting before
# limit; -1 for none.  Only the line is searched (and its newline).
word line-last-match
    with re t tn l lim in
        l @ lstart l @ lend 1 + tn @ min -1
        with from le best in
            begin
                from @ le @ > if break end
                re @ t @ le @ from @ regex_search_from not if break end
                re @ 0 regex_group
                with ms me in
                    ms @ lim @ >= ms @ l @ lend > or if break end
                    best ms @ ! from me @ ms @ 1 + max !
                end
            again
            best @
        end
    end
end

#search-back [*, re | pos] -> [*, pos | wrapped]
# The match before pos, line by line back from its line, round the start
# to the last of all (wrapped 1); -1 for none.
word search-back
    ctb tb_text
    with re p t tn in
        p @ line-of
        with pl in
            pl @ 1 + upto
                pl @ swap -
                with l in
                    re @ t @ tn @ l @ l @ pl @ == if p @ else 1 62 shl end line-last-match
                    dup 0 >= if t @ tn @ str_free 0 ret end drop
                end
            end
            nlines pl @ - upto
                nlines 1 - swap -
                with l in
                    re @ t @ tn @ l @ 1 62 shl line-last-match
                    dup 0 >= if t @ tn @ str_free 1 ret end drop
                end
            end
        end
        t @ tn @ str_free -1 0
    end
end

#search-from [*, pos | dir] -> [* | pos]
# The next match of the last search from pos (forward: after it; back:
# before it), round the end; -1 for none.
word search-from
    with p d in
        g_search @ strbuf_len 0 == if "no search yet" say-err -1 ret end
        g_hls_on 1 !
        g_search @ strbuf_str 2dup search-flags vre-compile
        dup 0 == if drop pat-error say-err -1 ret end
        with re in
            d @ 0 > if
                ctb p @ 1 + tlen min re @ tb_regex_find drop
                dup 0 < if drop ctb 0 re @ tb_regex_find drop dup 0 >= if "search hit BOTTOM, continuing at TOP" say end end
            else
                re @ p @ search-back if "search hit TOP, continuing at BOTTOM" say end
            end
            re @ regex_free
            dup 0 < if g_search @ strbuf_str "pattern not found: " 2swap str_cat say-err-str end
        end
    end
end

#m-search-next [* | reverse] -> [* | pos]
# n (0) and N (1).
word m-search-next
    g_sdir @ swap if neg end cpos
    with d p in
        count1 upto
            drop
            p @ 0 >= if p @ d @ search-from p swap ! end
        end
        p @
    end
end

#m-search [* | dir] -> [* | pos]
# / (1) and ? (-1): the command line, then the search.
word m-search
    g_cmdkind over 0 > if 47 else 63 end !
    g_sdir swap !
    g_is_pos cpos !
    g_cmd @ "" tui_input_set
    g_mode @ g_charq_arg swap !
    g_mode M_CMD !
    -2
end

#word-under [*] -> [*, addr | len]
# The word at the cursor, a new string ("" for none).
word word-under
    ctb tb_text cpos
    with a n p in
        # (not on a word: the next one on the line)
        while p @ n @ < if a @ p @ cls-at 1 != a @ p @ + c@ 10 != and else 0 end do p p @ 1 + ! end
        p @ n @ < if a @ p @ cls-at 1 == else 0 end not if a @ n @ str_free "" str_copy ret end
        p @ p @
        with s e in
            while s @ 0 > if a @ s @ 1 - cls-at 1 == else 0 end do s s @ 1 - ! end
            while e @ n @ < if a @ e @ cls-at 1 == else 0 end do e e @ 1 + ! end
            a @ s @ + e @ s @ - str_copy
        end
        a @ n @ str_free
    end
end

#regex-quote [*, addr | len] -> [*, addr | len]
# The text as a vim pattern matching it, a new string.
word regex-quote
    with a n in
        n @ 2 * strbuf_new
        n @ upto
            a @ swap + c@
            dup "\\.^$*[]~/" rot index_of_byte 0 >= if swap 92 strbuf_append_char swap end
            strbuf_append_char
        end
        strbuf_detach
    end
end

#m-star [* | dir] -> [* | pos]
# * (1) and # (-1): the word at the cursor searched as a word.
word m-star
    word-under
    with d a n in
        n @ 0 == if a @ n @ str_free "no word under the cursor" say-err -1 ret end
        a @ n @ regex-quote
        with qa qn in
            g_search @ strbuf_reset "\\<" strbuf_append qa @ qn @ strbuf_append "\\>" strbuf_append drop
            qa @ qn @ str_free
        end
        a @ n @ str_free
        g_sdir d @ !
        0 m-search-next
    end
end

#mark-of [* | char] -> [* | pos]
# Where the mark a-z of the buffer is, -1 for none.
word mark-of
    # ('' and ``: before the last jump)
    dup 39 == over 96 == or if drop ctx-mark ret end
    # ('< and '>: the last selection's start and end)
    dup 60 == over 62 == or if
        cbuf Buf.marks@
        with c m in
            m @ 208 + @ 0 == if -1 ret end
            m @ 208 + @ tb_mark_pos m @ 216 + @ tb_mark_pos
            c @ 60 == if min else max end
        end
        ret
    end
    dup 97 < over 122 > or if drop -1 ret end
    97 - 8 * cbuf Buf.marks@ + @
    dup 0 == if drop -1 ret end
    tb_mark_pos
end

#mark-char [* | key] -> [*]
# The character after ' or `: to the mark (its line's first non-blank
# for ').
word mark-char
    mark-of
    dup 0 < if drop "mark not set" say-err reset-op ret end
    g_charq_arg @ 39 == if line-of first-nonblank g_mkind MK_LINE ! end
    motion-finish
end

#tb-cls [* | pos] -> [* | class]
# byte-class of the text's byte (a WORD's: 1 for any but space with gE).
word tb-cls ctb swap tb_byte byte-class dup 0 != g_big @ and if drop 1 end end

#m-word-end-back [*] -> [* | pos]
# ge and gE: back to the end of the word before (count times; an empty
# line is one).
word m-word-end-back
    cpos
    count1 upto drop
        with p in
            p @ 0 == if 0 else
                p @ tlen < if p @ tb-cls else 0 end
                with c0 in
                    # (out of the word the cursor is in)
                    c0 @ if
                        while p @ 0 > if p @ 1 - tb-cls c0 @ == else 0 end do p p @ 1 - ! end
                    end
                    p @ 0 > if p p @ 1 - ! end
                    # (back over spaces, to an empty line at most)
                    begin
                        p @ 0 == if break end
                        p @ tb-cls 0 != if break end
                        ctb p @ tb_byte 10 == ctb p @ 1 - tb_byte 10 == and if break end
                        p p @ 1 - !
                    again
                    # (a character's first byte)
                    while p @ 0 > if ctb p @ tb_byte 192 band 128 == else 0 end do p p @ 1 - ! end
                    p @
                end
            end
        end
    end
    g_mkind MK_INCL !
end

#ctx-mark [*] -> [* | pos]
# '' and ``: where the cursor was before the last jump in the buffer (the
# latest place on the jump list on another line); -1 for none.
word ctx-mark
    jump-count upto
        jump-count 1 - swap - jump-at
        with b pos in
            b @ cbuf == if pos @ tlen min line-of cline != if pos @ tlen min ret end end
        end
    end
    -1
end

#m-mark [* | how] -> [* | pos]
word m-mark g_charq_arg swap ! g_charq &mark-char ! -2 end

# ---------------------------------------------------------------------------
#  Normal mode's commands
# ---------------------------------------------------------------------------

#ins-count-begin [*, pos | kind] -> [*]
# A count before i a I A o O: where typing begins kept (kind 0 text, 1
# lines), the text typed then put count times at Esc.
word ins-count-begin
    g_ins_mark @ if ctb g_ins_mark @ tb_mark_free g_ins_mark 0 ! end
    count1 mc? if drop 1 end g_ins_count swap !
    g_ins_kind swap !
    g_ins_count @ 1 > if ctb swap 0 tb_mark_new g_ins_mark swap ! else drop end
end

#ins-count-end [*] -> [*]
# Esc after a count: the text typed put count-1 more times.
word ins-count-end
    g_ins_mark @ 0 == if g_ins_count 0 ! ret end
    g_ins_mark @ tb_mark_pos
    ctb g_ins_mark @ tb_mark_free g_ins_mark 0 !
    g_ins_count @ 1 - g_ins_count 0 !
    with st k in
        cpos st @ < g_ins_kind @ not and if ret end
        g_ins_kind @ if
            # (o and O: the line typed, as many times below it)
            ctb cline lstart cline lend over - tb_slice
            with ta tn in
                k @ upto drop cline lend dup "\n" ins 1 + ta @ tn @ ins end
                cline k @ + lend cpos!
                ta @ tn @ str_free
            end
        else
            ctb st @ cpos st @ - tb_slice
            with ta tn in
                k @ upto drop cpos ta @ tn @ ins cpos tn @ + cpos! end
                ta @ tn @ str_free
            end
        end
    end
end

#insert-pos [* | how] -> [* | pos]
# Where i (0) a (1) I (2) A (3) begin typing.
word insert-pos
    with h in
        h @ 0 == if cpos ret end
        h @ 1 == if cpos next-char ret end
        h @ 2 == if cline first-nonblank ret end
        cline lend
    end
end

#c-insert [* | how] -> [*]
# i (0) a (1) I (2) A (3); with a count the text typed that many times.
word c-insert
    insert-pos dup 0 ins-count-begin enter-insert
end

#fold-end-line [*, line | last] -> [* | line]
# The line, or for one in a closed fold the fold's last line (last 1) or
# its first (0).
word fold-end-line
    with l last in
        cbuf l @ fold-closed-at
        if last @ if nip else drop end else 2drop l @ end
    end
end

#c-open [* | below] -> [*]
# o (1) and O (0): a new line below or above, indented as this one (on a
# closed fold: below or above the fold).
word c-open
    cpos 1 ins-count-begin
    cline indent-of
    with b ia in_ in
        cline b @ fold-end-line lstart cpos!
        b @ if
            cline lend
            with p in
                p @ "\n" ins
                g_autoindent @ if p @ 1 + ia @ in_ @ ins end
                p @ 1 + in_ @ g_autoindent @ * + enter-insert
                in_ @ ai-set
            end
        else
            cline lstart
            with p in
                p @ "\n" ins
                g_autoindent @ if p @ ia @ in_ @ ins end
                p @ in_ @ g_autoindent @ * + enter-insert
                in_ @ ai-set
            end
        end
        ia @ in_ @ str_free
    end
end

#c-op-motion [*, op | q] -> [*]
# The operator on the motion (x is d and l).
word c-op-motion swap start-op run-motion end

#c-paste [* | after] -> [*]
# p (1) and P (0): the register's text after or before the cursor (its
# lines below or above the cursor's).
word c-paste
    reg-get
    with af a n l in
        n @ 0 == if ret end
        l @ 2 == if a @ n @ af @ paste-block ret end
        a @ n @ count1 str_repeat
        with ta tn in
            l @ if
                # (on a closed fold: below or above the fold)
                af @ if cline 1 fold-end-line 1 + else cline 0 fold-end-line end
                with tl in
                    tl @ nlines >= if
                        # (after the last line: a newline before it)
                        tlen
                        with e in
                            e @ 0 > if ctb e @ 1 - tb_byte 10 != else 0 end if
                                e @ "\n" ins e @ 1 + ta @ tn @ 1 - ins e @ 1 + line-of first-nonblank cpos!
                            else
                                e @ ta @ tn @ ins e @ line-of first-nonblank cpos!
                            end
                        end
                    else
                        tl @ lstart ta @ tn @ ins tl @ first-nonblank cpos!
                    end
                end
            else
                af @ if cpos next-char else cpos end
                with p in
                    p @ ta @ tn @ ins
                    p @ tn @ + 1 - p @ max cpos!
                    p @ tn @ + prev-char p @ max cpos!
                end
            end
            ta @ tn @ str_free
        end
        clamp-normal
    end
end

#c-undo [* | redo] -> [*]
# u (0) and Ctrl-R (1), count times.
word c-undo
    with r in
        0
        count1 upto
            drop
            r @ if ctb tb_redo else ctb tb_undo end
            dup if swap 1 + swap end
            not if break end
        end
        0 == if r @ if "already at newest change" else "already at oldest change" end say ret end
        cbuf Buf.last@ cpos! clamp-normal set-want
    end
end

#ago [*, strbuf | seconds] -> [* | strbuf]
# How long ago a time was (seconds since 1970), appended: "12 s ago".
word ago
    realtime drop swap - 0 max
    with sb t in
        t @ 60 < if sb @ t @ strbuf_append_int " s ago" strbuf_append ret end
        t @ 3600 < if sb @ t @ 60 / strbuf_append_int " min ago" strbuf_append ret end
        t @ 86400 < if sb @ t @ 3600 / strbuf_append_int " h ago" strbuf_append ret end
        sb @ t @ 86400 / strbuf_append_int " days ago" strbuf_append
    end
end

#say-change [*] -> [*]
# The change the text is at, as the message: its number and when.
word say-change
    ctb tb_undo_seq
    with k in
        64 strbuf_new
        cbuf Buf.tb@ tb_group_end_keep @ 0 == if "the text as opened, " strbuf_append else
            "change #" strbuf_append k @ strbuf_append_int ", " strbuf_append
        end
        ctb k @ tb_undo_time ago strbuf_detach say-str
    end
end

#undo-steps [*, n | dir] -> [*]
# n steps back (dir -1) or on (1) in the order the changes were made, on
# whichever branch (g- g+, :earlier, :later).
word undo-steps
    with n d in
        0
        n @ upto drop ctb d @ tb_undo_step if 1 + else break end end
        0 == if d @ 0 < if "already at oldest change" else "already at newest change" end say ret end
        cbuf Buf.last@ cpos! clamp-normal set-want say-change
    end
end

#c-undo-step [* | dir] -> [*]
# g- (-1) and g+ (1), count times.
word c-undo-step count1 swap undo-steps end

#undo-at-time [* | seconds] -> [*]
# To the last change made at or before the time (seconds since 1970).
word undo-at-time
    # (before the text was opened: the text as opened)
    ctb swap tb_undo_at_time 0 max
    with k in
        k @ ctb tb_undo_seq == if say-change ret end
        ctb k @ tb_undo_goto drop
        cbuf Buf.last@ cpos! clamp-normal set-want say-change
    end
end

#ex-earlier-later [* | dir] -> [*]
# :earlier and :later: N steps (1 without N), or Ns, Nm, Nh, Nd: the
# text as it was that long before the change it is at (or after it).
word ex-earlier-later
    ex-arg
    with d a n in
        n @ 0 == if 1 d @ undo-steps ret end
        a @ n @ + 1 - c@
        with u in
            u @ 115 == u @ 109 == or u @ 104 == or u @ 100 == or if
                a @ n @ 1 - parse_int not if drop "a time: Ns, Nm, Nh or Nd" say-err ret end
                u @ 109 == if 60 * end u @ 104 == if 3600 * end u @ 100 == if 86400 * end
                ctb ctb tb_undo_seq tb_undo_time swap d @ * + undo-at-time
            else
                a @ n @ parse_int not if drop "a count, or Ns, Nm, Nh or Nd" say-err ret end
                d @ undo-steps
            end
        end
    end
end

#ex-undolist [*] -> [*]
# :undolist: the last change of each branch of the undo tree, oldest
# first: its number, the changes from the text as opened, when.
word ex-undolist
    ctb tb_undo_leaves
    with ls in
        ls @ da_len 0 == if "no changes" say ls @ da_free ret end
        128 strbuf_new "number  changes  when" strbuf_append
        ls @ da_len 3 / upto
            3 *
            with i in
                10 strbuf_append_char
                ls @ i @ da_get int>str
                with na nn in na @ nn @ strbuf_append 8 nn @ - 1 max upto drop 32 strbuf_append_char end end
                ls @ i @ 1 + da_get int>str
                with na nn in na @ nn @ strbuf_append 9 nn @ - 1 max upto drop 32 strbuf_append_char end end
                ls @ i @ 2 + da_get ago
            end
        end
        strbuf_detach
        with a n in a @ n @ popup a @ n @ str_free end
        ls @ da_free
    end
end

#c-join [*] -> [*]
# J: count lines (two at least) joined, a space between them.
word c-join
    count1 1 - 1 max
    upto
        drop
        cline 1 + nlines >= if ret end
        cline lend cline 1 + first-nonblank
        with e nb in
            e @ nb @ e @ - del
            # (a space between, but before a ) or after a space, or for an empty line)
            e @ tlen < if ctb e @ tb_byte 10 != else 0 end e @ cline lstart > and if
                ctb e @ tb_byte 41 != ctb e @ 1 - tb_byte 32 != and if e @ " " ins end
            end
            e @ cpos!
        end
    end
    clamp-normal
end

#c-replace-char [* | key] -> [*]
# The character after r: replaces count characters.
word c-replace-char
    with k in
        k @ TUI_KEY_ESC == if ret end
        cpos count1 0
        with p cnt got in
            p @ cnt @ upto drop dup next-char tuck != if got got @ 1 + ! end end
            with e in
                got @ cnt @ < if ret end
                k @ TUI_KEY_ENTER == if ctb p @ e @ p @ - "\n" tb_replace p @ 1 + cpos! ret end
                8 alloc
                with buf in
                    buf @ k @ utf8_encode
                    with bl in
                        buf @ bl @ cnt @ str_repeat
                        with ra rn in
                            ctb p @ e @ p @ - ra @ rn @ tb_replace
                            p @ rn @ + bl @ - cpos!
                            ra @ rn @ str_free
                        end
                    end
                    buf @ 8 free
                end
            end
        end
    end
end

#c-tilde [*] -> [*]
# ~: the case of count characters swapped, the cursor after them.
word c-tilde
    cpos dup count1 upto drop next-char end
    with p e in
        p @ e @ 0 op-case
        e @ cpos! clamp-normal
    end
end

#c-scroll-lines [* | down] -> [*]
# Ctrl-E (1) and Ctrl-Y (0): the window's text count lines up or down,
# the cursor kept in it.
word c-scroll-lines
    scroll-to-cursor
    with d in
        g_win @ Win.top@
        count1 upto drop
            d @ if
                cbuf over disp-next dup nlines < if nip else drop end
            else
                cbuf swap 1 disp-back
            end
        end
        g_win @ swap Win.top!
        # (the cursor on a line still shown)
        cline g_win @ Win.top@ < if g_win @ Win.top@ first-nonblank cpos! ret end
        cbuf g_win @ Win.top@ cline disp-rows g_win @ Win.h@ > if
            g_win @ Win.top@ g_win @ Win.h@ 1 - upto drop cbuf swap disp-next end
            nlines 1 - min first-nonblank cpos!
        end
    end
end

#c-scroll [* | how] -> [*]
# Ctrl-D (0) Ctrl-U (1) Ctrl-F (2) Ctrl-B (3): half a window or a window,
# the cursor moving as much.
word c-scroll
    with h in
        g_win @ Win.h@
        h @ 2 < if 2 / 1 max end
        h @ 1 == h @ 3 == or if neg end
        with k in
            g_win @ g_win @ Win.top@ k @ + nlines 1 - min 0 max Win.top!
            cline k @ + 0 max nlines 1 - min first-nonblank cpos!
        end
    end
end

#c-z [* | how] -> [*]
# zz (0) zt (1) zb (2): the cursor's line in the middle, at the top, at
# the bottom.
word c-z
    with h in
        cline
        h @ 0 == if g_win @ Win.h@ 2 / - end
        h @ 2 == if g_win @ Win.h@ 1 - - end
        0 max g_win @ swap Win.top!
    end
end

#c-visual [* | mode] -> [*]
# v and V: visual mode, or out of it, or the other kind.
word c-visual
    with m in
        g_mode @ m @ == if visual-end clamp-normal ret end
        g_mode @ M_NORMAL == if ctb cpos 0 tb_mark_new g_vanchor swap ! end
        g_mode m @ !
    end
end

#visual-end [*] -> [*]
# Out of visual mode.
word visual-end
    # (the selection kept: '< and '>, gv)
    g_vanchor @ visual? and if
        cbuf Buf.marks@
        with m in
            m @ 208 + @ if ctb m @ 208 + @ tb_mark_free end
            m @ 216 + @ if ctb m @ 216 + @ tb_mark_free end
            m @ 208 + ctb g_vanchor @ tb_mark_pos 0 tb_mark_new !
            m @ 216 + ctb cpos 0 tb_mark_new !
            cbuf g_mode @ Buf.vmode!
        end
    end
    g_vanchor @ if ctb g_vanchor @ tb_mark_free g_vanchor 0 ! end
    visual? if g_mode M_NORMAL ! end
end

#c-gv [*] -> [*]
# gv: the last selection again.
word c-gv
    cbuf Buf.marks@
    with m in
        m @ 208 + @ 0 == if "no selection yet" say-err ret end
        visual? if visual-end end
        ctb m @ 208 + @ tb_mark_pos 0 tb_mark_new g_vanchor swap !
        m @ 216 + @ tb_mark_pos cpos! set-want
        g_mode cbuf Buf.vmode@ !
    end
end

#v-op [* | op] -> [*]
# An operator on the selection.
word v-op
    dup 122 == g_mode @ M_VBLOCK == and if
        drop g_vanchor @ tb_mark_pos line-of cline visual-end fold-create ret
    end
    g_mode @ M_VBLOCK == if blk-op ret end
    g_mode @ M_VLINE == if MK_LINE else MK_INCL end
    g_vanchor @ tb_mark_pos cpos
    with op kind a b in
        visual-end
        g_op op @ !
        a @ b @ kind @ apply-op
    end
end

#pos-col [* | pos] -> [* | col]
# The column of the character at pos.
word pos-col
    dup line-of dup ltext rot lstart
    with p a n ls in a @ n @ p @ ls @ - off-col a @ n @ str_free end
end

#pos-col-end [* | pos] -> [* | col]
# The column after the character at pos (one past its start on an empty
# line or at the line's end).
word pos-col-end
    dup pos-col swap dup next-char
    2dup == if 2drop 1 + else nip pos-col nip end
end

#blk-rect [*] -> [*, line1, line2, col1 | col2]
# Visual block's lines (first, last) and columns (from, to: not included;
# a large number when $ took it to each line's end).
word blk-rect
    g_vanchor @ tb_mark_pos cpos
    with a b in
        a @ line-of b @ line-of 2dup min -rot max
        a @ pos-col b @ pos-col min
        g_win @ Win.want@ 0 < if 1 40 shl else a @ pos-col-end b @ pos-col-end max end
    end
end

#blk-span [*, line, col1 | col2] -> [*, start | end]
# The line's characters between the columns: their positions (the same
# one twice when the line is too short).
word blk-span
    with l c1 c2 in
        l @ ltext l @ lstart
        with a n ls in
            a @ n @ c1 @ col-off ls @ +
            c2 @ 1 40 shl >= if n @ else a @ n @ c2 @ col-off end ls @ +
            a @ n @ str_free
        end
    end
end

#blk-text [*] -> [*, addr | len]
# The block's text: its lines' parts, a newline after each but the last
# (a new string).
word blk-text
    blk-rect
    with l1 l2 c1 c2 in
        64 strbuf_new
        l2 @ l1 @ - 1 + upto
            l1 @ +
            with l in
                l @ l1 @ > if 10 strbuf_append_char end
                l @ c1 @ c2 @ blk-span over - slice
                with ta tn in ta @ tn @ strbuf_append ta @ tn @ str_free end
            end
        end
        strbuf_detach
    end
end

#blk-yank [*] -> [*]
# The block's text into the register, as a block.
word blk-yank blk-text with ta tn in ta @ tn @ 2 reg-set ta @ tn @ str_free end end

#blk-delete [*] -> [*]
# The block's text deleted from each of its lines (into the register,
# as a block), the cursor at its top left.
word blk-delete
    blk-yank
    blk-rect
    with l1 l2 c1 c2 in
        l2 @ l1 @ - 1 + for
            l1 @ r@ 1 - + c1 @ c2 @ blk-span over - del
        end
        l1 @ c1 @ goto-col cpos!
    end
end

#col-pos-pad [*, line, col | pad] -> [* | pos]
# The position at the column on the line; a line too short for it padded
# with spaces up to it (pad 1), or -1 (pad 0).
word col-pos-pad
    with l c pad in
        l @ ltext l @ lstart
        with a n ls in
            a @ n @ n @ off-col
            with w in
                a @ n @ str_free
                w @ c @ >= if l @ ltext 2dup c @ col-off ls @ + -rot str_free ret end
                pad @ not if -1 ret end
                " " c @ w @ - str_repeat
                with pa pn in ls @ n @ + pa @ pn @ ins pa @ pn @ str_free end
                ls @ n @ + c @ w @ - +
            end
        end
    end
end

#bi-start [*, line1, line2, col, pad | pos] -> [*]
# Insert mode at pos, for an insert on many lines: what is typed there
# goes on lines line1 to line2 too, at the column (-1: each line's end)
# when Esc ends it.
word bi-start
    with l1 l2 c pad p in
        g_bi 1 ! g_bi_l1 l1 @ ! g_bi_l2 l2 @ ! g_bi_col c @ ! g_bi_pad pad @ ! g_bi_first 0 !
        ctb p @ 0 tb_mark_new g_bi_start swap !
        p @ enter-insert
    end
end

#bi-finish [*] -> [*]
# Esc after an insert on many lines: the text typed on the first line
# (none when it went past it) on the others too.
word bi-finish
    g_bi 0 !
    g_bi_start @ tb_mark_pos
    with st in
        ctb g_bi_start @ tb_mark_free
        cpos st @ < st @ line-of cline != or if ret end
        st @ cpos st @ - slice
        with ta tn in
            tn @ 0 > if
                g_bi_l2 @ g_bi_l1 @ - for
                    g_bi_l1 @ r@ +
                    with l in
                        g_bi_first @ if l @ first-nonblank else
                            g_bi_col @ 0 < if l @ lend else l @ g_bi_col @ g_bi_pad @ col-pos-pad end
                        end
                        dup 0 >= if ta @ tn @ ins else drop end
                    end
                end
            end
            ta @ tn @ str_free
        end
    end
end

#blk-op [* | op] -> [*]
# An operator on visual block's selection: d y c ~ U u on each line's
# part, > and < on its lines.
word blk-op
    with op in
        blk-rect
        with l1 l2 c1 c2 in
            op @ 100 == if blk-delete visual-end clamp-normal ret end
            op @ 121 == if blk-yank visual-end l1 @ c1 @ goto-col cpos! ret end
            op @ 99 == if
                blk-delete visual-end
                l1 @ l2 @ c1 @ 0 l1 @ c1 @ 1 col-pos-pad bi-start
                ret
            end
            op @ 62 == op @ 60 == or if
                visual-end l1 @ l2 @ op @ 62 == if 1 else -1 end shift-lines l1 @ first-nonblank cpos! ret
            end
            op @ 126 == op @ 85 == or op @ 117 == or if
                op @ 126 == if 0 else op @ 85 == if 1 else 2 end end
                with how in
                    l2 @ l1 @ - 1 + upto l1 @ + c1 @ c2 @ blk-span how @ op-case end
                end
                visual-end l1 @ c1 @ goto-col cpos!
            end
        end
    end
end

#v-insert [* | append] -> [*]
# I (0) and A (1) in visual mode: an insert on each of the selection's
# lines, before the block (I) or after it (A, at each line's end after
# $); for lines and characters at each line's first non-blank (I) or its
# end (A).
word v-insert
    with ap in
        g_mode @ M_VBLOCK == if
            blk-rect
            with l1 l2 c1 c2 in
                visual-end
                ap @ if
                    c2 @ 1 40 shl >= if
                        l1 @ l2 @ -1 0 l1 @ lend bi-start
                    else
                        l1 @ l2 @ c2 @ 1 l1 @ c2 @ 1 col-pos-pad bi-start
                    end
                else
                    l1 @ l2 @ c1 @ 0 l1 @ c1 @ 1 col-pos-pad bi-start
                end
            end
            ret
        end
        g_vanchor @ tb_mark_pos line-of cline 2dup min -rot max
        with l1 l2 in
            visual-end
            ap @ if
                l1 @ l2 @ -1 0 l1 @ lend bi-start
            else
                # (each line's own first non-blank)
                l1 @ l2 @ 0 0 l1 @ first-nonblank bi-start
                g_bi_first 1 !
            end
        end
    end
end

#sel-lines [*] -> [*, first | last]
# The lines the selection is on (visual mode).
word sel-lines g_vanchor @ tb_mark_pos line-of cline 2dup min -rot max end

#sel-span [* | line] -> [*, start | end]
# The selection's part of the line (not its newline): visual block's
# columns, or the characters or lines selected.
word sel-span
    with l in
        g_mode @ M_VBLOCK == if blk-rect with l1 l2 c1 c2 in l @ c1 @ c2 @ blk-span end ret end
        sel-range
        with ss se in ss @ l @ lstart max se @ l @ lend min over max end
    end
end

#v-replace-char [* | key] -> [*]
# r{c} in visual mode: each character selected replaced (newlines kept).
word v-replace-char
    with k in
        k @ TUI_KEY_ESC == k @ TUI_KEY_ENTER == or if visual-end clamp-normal ret end
        sel-lines
        8 alloc
        with l1 l2 buf in
            buf @ k @ utf8_encode
            with bl in
                l2 @ l1 @ - 1 + upto
                    l1 @ + sel-span
                    with ps pe in
                        ps @ pe @ ps @ - slice
                        with ta tn in
                            0 0
                            with cnt p in
                                while p @ tn @ < do ta @ tn @ p @ g-next p swap ! cnt cnt @ 1 + ! end
                                buf @ bl @ cnt @ str_repeat
                                with ra rn in ctb ps @ pe @ ps @ - ra @ rn @ tb_replace ra @ rn @ str_free end
                            end
                            ta @ tn @ str_free
                        end
                    end
                end
            end
            buf @ 8 free
            l1 @ sel-span drop
            visual-end cpos! clamp-normal
        end
    end
end

#blk-other-col [*] -> [*]
# O in visual block mode: the cursor to the other end of its line of the
# block (the anchor to the cursor's column).
word blk-other-col
    g_mode @ M_VBLOCK != if v-other ret end
    g_vanchor @ tb_mark_pos
    with a in
        a @ line-of cur-col goto-col
        cline a @ pos-col goto-col
        with na nc in g_vanchor @ na @ tb_mark_set nc @ cpos! set-want end
    end
end

#blk-paste [*] -> [*]
# p in visual block mode: the block replaced by the register (which gets
# the block).
word blk-paste
    reg-get
    with a n l in
        a @ n @ str_copy l @
        with ca cn cl in
            blk-delete visual-end
            g_regs @ 0 da_get strbuf_str str_copy g_reglines @ 0 da_get
            with da dn dl in
                ca @ cn @ cl @ reg-set
                0 c-paste
                da @ dn @ dl @ reg-set
                da @ dn @ str_free
            end
            ca @ cn @ str_free
        end
    end
end

#paste-block [*, addr, len | after] -> [*]
# A block's text (lines between newlines) pasted at the cursor's column
# (after the cursor's character: after 1), a part on each line from the
# cursor's, lines added at the end and lines too short padded.
word paste-block
    with a n af in
        cline af @ if cpos pos-col-end else cur-col end
        a @ n @ 10 split_char
        with l0 c parts in
            parts @ strlist_len upto
                with i in
                    l0 @ i @ + nlines >= if tlen "\n" ins end
                    l0 @ i @ + c @ 1 col-pos-pad
                    parts @ i @ strlist_get ins
                end
            end
            parts @ strlist_free
            l0 @ c @ goto-col cpos!
        end
    end
end

#v-other [*] -> [*]
# o in visual mode: the cursor to the selection's other end.
word v-other
    g_vanchor @ tb_mark_pos cpos
    with a b in g_vanchor @ b @ tb_mark_set a @ cpos! set-want end
end

#v-paste [*] -> [*]
# p in visual mode: the selection replaced by the register (which gets the
# text replaced).
word v-paste
    g_mode @ M_VBLOCK == if blk-paste ret end
    reg-get
    with a n l in
        # (characters over lines: put as a line of their own)
        g_mode @ M_VLINE == l @ 0 == and if
            n @ 2 + strbuf_new a @ n @ strbuf_append
            n @ 0 > if a @ n @ + 1 - c@ 10 != else 1 end if 10 strbuf_append_char end
            strbuf_detach 1
        else
            a @ n @ str_copy l @
        end
        sel-range
        with ca cn cl ss se in
            # (pasted after the cursor when the selection reached the line's
            # end, or for lines the text's end)
            g_mode @ M_VLINE == if se @ tlen >= else se @ se @ prev-char line-of lend >= end
            with atend in
                100 v-op
                g_regs @ 0 da_get strbuf_str str_copy g_reglines @ 0 da_get
                with da dn dl in
                    ca @ cn @ cl @ reg-set
                    cl @ g_mode @ M_NORMAL == and cl @ not or if atend @ c-paste end
                    da @ dn @ dl @ reg-set
                    da @ dn @ str_free
                end
            end
            ca @ cn @ str_free
        end
    end
end

#count-key? [* | key] -> [* | flag]
# Whether the key is a count's digit (0 only after another).
word count-key? dup 48 >= swap 57 <= and end

#dot-keys [*, keys | count] -> [* | keys]
# The last change's keys with the count in place of theirs (a new
# dyn_arr): the digits before the command, after a register ("x), and
# after an operator (d c y < > =) taken out, the count put first.
word dot-keys
    with ks n in
        16 da_new 0 0
        with out i op in
            n @ int>str
            with ca cn in cn @ upto ca @ swap + c@ out swap push end end
            begin
                i @ ks @ da_len >= if break end
                ks @ i @ da_get
                with k in
                    k @ count-key? i @ 0 == op @ or k @ 48 != and and if
                        i i @ 1 + ! continue
                    end
                    k @ 34 == if
                        out k @ push
                        i @ 1 + ks @ da_len < if out ks @ i @ 1 + da_get push end
                        i i @ 2 + ! continue
                    end
                    out k @ push
                    i i @ 1 + !
                    # (digits right after the first key, an operator: its count)
                    k @ 100 == k @ 99 == or k @ 121 == or k @ 60 == or k @ 62 == or k @ 61 == or op swap !
                    op @ not if
                        # (the rest as it is)
                        while i @ ks @ da_len < do out ks @ i @ da_get push i i @ 1 + ! end
                    end
                    op @ if
                        while i @ ks @ da_len < if ks @ i @ da_get count-key? else 0 end do i i @ 1 + ! end
                        while i @ ks @ da_len < do out ks @ i @ da_get push i i @ 1 + ! end
                    end
                end
            again
            out @
        end
    end
end

#c-dot [*] -> [*]
# .: the last change's keys again; a count given replaces the change's.
word c-dot
    g_isdot 1 !
    g_dot @ da_len 0 == if ret end
    g_count @ g_count 0 !
    with n in
        n @ if g_dot @ n @ dot-keys else g_dot @ da_clone end
    end
    with keys in
        g_replay g_replay @ 1 + !
        # (at the main cursor: the others run the . again)
        keys @ da_len upto keys @ swap da_get handle-one end
        g_replay g_replay @ 1 - !
        keys @ da_free
    end
end

#macro-char [* | key] -> [*]
# The register after q: records the keys into it.
word macro-char
    reg-index
    dup 1 < over 26 > or if drop reset-op ret end
    g_macro swap !
    g_macro_keys @ da_clear drop
end

#c-q [*] -> [*]
# q: the recording ends, or one starts (with the register next).
word c-q
    g_macro @ if
        # (the q that ends it is not part of it)
        g_macro_keys @ dup da_len 0 > if da_pop drop end drop
        g_macros @ g_macro @ da_get da_clear g_macro_keys @ da_data g_macro_keys @ da_len da_extend g_macros @ swap g_macro @ da_set
        g_macro 0 !
        ret
    end
    g_charq &macro-char !
end

#play-char [* | key] -> [*]
# The register after @ (@ again: the last one played): its keys, count
# times.
word play-char
    # (@: the last command line; @@ after it again)
    dup 64 == g_last_macro @ 99 == and if drop 58 end
    dup 58 == if drop g_last_macro 99 ! ex-repeat ret end
    dup 64 == if drop g_last_macro @ else reg-index end
    dup 1 < over 26 > or if drop "no such macro" say-err ret end
    dup g_last_macro swap !
    g_macros @ swap da_get da_clone
    count1 g_count 0 !
    # (one inside another: as deep as 100; an error, or a motion that
    # could not move, stops them all)
    g_play_depth @ 100 >= if drop da_free "macros nested too deep" say-err ret end
    with keys k in
        g_play_depth g_play_depth @ 1 + ! g_failed 0 !
        k @ upto drop
            keys @ da_len upto g_failed @ if drop else keys @ swap da_get handle end end
        end
        g_play_depth g_play_depth @ 1 - !
        keys @ da_free
    end
end

#mark-set-char [* | key] -> [*]
# The letter after m: the mark at the cursor.
word mark-set-char
    dup 97 < over 122 > or if drop ret end
    cpos mark-set-at
end

#mark-set-at [*, char | pos] -> [*]
# Mark a-z at the position.
word mark-set-at
    swap 97 - 8 * cbuf Buf.marks@ +
    dup @ if dup @ ctb swap tb_mark_free end
    ctb rot 0 tb_mark_new !
end

#reg-char [* | key] -> [*]
# The register after ": the next command uses it (A-Z: appended to).
word reg-char
    dup 65 >= over 90 <= and g_regapp swap !
    reg-index dup 0 < if drop reset-op ret end
    g_regsel swap !
end

#c-cmdline [*] -> [*]
# :.
word c-cmdline
    g_cmdkind 58 ! g_cmd @ "" tui_input_set g_charq_arg g_mode @ ! g_mode M_CMD !
    g_hist @ strlist_len g_hist_at swap !
end

#win-at [*, row | col] -> [* | win]
# The window with the cell (its text or its status line), 0 for none.
word win-at
    with r c in
        g_wins @ da_len upto
            g_wins @ swap da_get
            with w in
                r @ w @ Win.row@ >= r @ w @ Win.row@ w @ Win.h@ + <= and
                c @ w @ Win.col@ >= and c @ w @ Win.col@ w @ Win.w@ + < and if w @ ret end
            end
        end
        0
    end
end

#user-split [* | kind] -> [*]
# Ctrl-W s and v: the window split, the buffer in both (refused when there
# is no room for two).
word user-split
    dup win-room? not if drop "not enough room" say-err ret end
    cbuf win-split
end

#ctrlw-char [* | key] -> [*]
# The key after Ctrl-W.
word ctrlw-char
    # (the windows' places as they are now: keys typed ahead come before a draw)
    layout-all
    with k in
        g_win @ dup Win.row@ over Win.col@ rot Win.h@
        with r c h in
            # (a count typed after Ctrl-W)
            k @ 49 >= k @ 57 <= and k @ 48 == g_count @ 0 > and or if
                g_count g_count @ 10 * k @ 48 - + 99999999 min ! g_ctrlw 1 ! ret
            end
            k @ ctrlw-layout if ret end
            k @ 115 == k @ 19 == or k @ 83 == or if NK_ROWS user-split ret end
            k @ 118 == k @ 22 == or if NK_COLS user-split ret end
            k @ 119 == k @ 23 == or if
                g_wins @ g_win @ da_find 1 + g_wins @ da_len % g_wins @ swap da_get g_win swap ! ret
            end
            k @ 99 == k @ 113 == or if
                g_wins @ da_len 1 > if g_win @ win-close else "the last window" say-err end ret
            end
            k @ 111 == if
                while g_wins @ da_len 1 > do
                    g_wins @ 0 da_get dup g_win @ == if drop g_wins @ 1 da_get end win-close
                end
                ret
            end
            0 0
            with dr dc in
                k @ 104 == k @ TUI_KEY_LEFT == or if dr 0 ! dc -2 ! end
                k @ 108 == k @ TUI_KEY_RIGHT == or if dr 0 ! dc g_win @ Win.w@ 1 + ! end
                k @ 106 == k @ TUI_KEY_DOWN == or if dr h @ 1 + ! dc 0 ! end
                k @ 107 == k @ TUI_KEY_UP == or if dr -2 ! dc 0 ! end
                dr @ dc @ or if
                    r @ dr @ + c @ dc @ + win-at dup if g_win swap ! else drop end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Insert mode
# ---------------------------------------------------------------------------

#ins-text [*, addr | len] -> [*]
# Types the text at the cursor.
word ins-text with a n in cpos dup a @ n @ ins n @ + cpos! end end

#ins-newline [*] -> [*]
# Enter: a new line, indented as this one (autoindent, not while pasting).
word ins-newline
    cline indent-of
    ai-drop
    with ia in_ in
        "\n" ins-text
        g_autoindent @ g_pasting @ not and if ia @ in_ @ ins-text in_ @ ai-set end
        ia @ in_ @ str_free
    end
end

#ins-backspace [*] -> [*]
# Backspace: the character before the cursor deleted (the line joined to
# the one above at its start); in indentation of spaces, back to the tab
# stop before with expandtab.
word ins-backspace
    cpos
    with p in
        p @ 0 == if ret end
        cline lstart
        with ls in
            p @ ls @ == if p @ 1 - 1 del p @ 1 - cpos! ret end
            g_expand @ g_pasting @ not and if
                ls @ p @ ls @ - slice
                with a n in
                    a @ n @ trim nip 0 ==
                    with allsp in
                        allsp @ if
                            n @ 1 - g_sw @ / g_sw @ *
                            with to in a @ n @ str_free ls @ to @ + p @ ls @ to @ + - del ls @ to @ + cpos! ret end
                        end
                    end
                    a @ n @ str_free
                end
            end
            p @ prev-char
            with q in q @ p @ q @ - del q @ cpos! end
        end
    end
end

#ins-tab [*] -> [*]
# Tab: spaces to the next stop of sw columns (expandtab), or a tab.
word ins-tab
    g_expand @ not g_pasting @ or if "\t" ins-text ret end
    " " g_sw @ cur-col g_sw @ % - str_repeat
    2dup ins-text str_free
end

#ins-word-back [*] -> [*]
# Ctrl-W: the word before the cursor deleted.
word ins-word-back
    cpos cline lstart
    with p ls in
        p @ ls @ == if ins-backspace ret end
        ctb tb_text
        with a n in
            a @ n @ p @ word-back ls @ max
            a @ n @ str_free
            with q in q @ p @ q @ - del q @ cpos! end
        end
    end
end

#name-byte-in? [*, buf | byte] -> [* | flag]
# Whether the byte goes on a word completion completes: in an L2 file
# anything but a space (an L2 name), else a letter, digit, _ or a byte
# past ASCII.
word name-byte-in?
    byte-class swap l2-file? if 0 != else 1 == end
end

#cmp-prefix-start [*] -> [* | pos]
# Where the word being typed (before the cursor) starts.
word cmp-prefix-start
    cline lstart cpos
    with ls p in
        while p @ ls @ > if cbuf ctb p @ 1 - tb_byte name-byte-in? else 0 end do p p @ 1 - ! end
        p @
    end
end

#cmp-add [*, sm, sl, addr, len, prefix | prefix_len] -> [*, sm | sl]
# The word on the list (once) when it starts with the prefix and is
# longer.
word cmp-add
    with sm sl a n pa pn in
        n @ pn @ > if a @ n @ pa @ pn @ starts_with? else 0 end if
            sm @ a @ n @ smap_get nip not if
                drop
                sm @ a @ n @ 1 smap_set sm swap !
                sl @ a @ n @ str_copy strlist_push sl swap !
            else drop end
        end
        sm @ sl @
    end
end

#cmp-words [*, sm, sl, buf, prefix | prefix_len] -> [*, sm | sl]
# The words of the buffer's text that complete the prefix, on the list.
word cmp-words
    with sm sl b pa pn in
        b @ Buf.tb@ tb_text
        0
        with a n i in
            while i @ n @ < do
                b @ a @ i @ + c@ name-byte-in? if
                    i @
                    with st in
                        while i @ n @ < if b @ a @ i @ + c@ name-byte-in? else 0 end do i i @ 1 + ! end
                        sm @ sl @ a @ st @ + i @ st @ - pa @ pn @ cmp-add sl swap ! sm swap !
                    end
                else
                    i i @ 1 + !
                end
            end
            a @ n @ str_free
        end
        sm @ sl @
    end
end

#cmp-candidates [*, prefix | prefix_len] -> [* | sl]
# What completes the prefix: the current buffer's words, the other
# buffers', then (in an L2 file) the names the analysis knows (the
# stdlib's and the imports'): a list of new strings.
word cmp-candidates
    with pa pn in
        64 smap_new strlist_new
        with sm sl in
            sm @ sl @ cbuf pa @ pn @ cmp-words sl swap ! sm swap !
            g_bufs @ da_len upto
                g_bufs @ swap da_get
                with b in
                    b @ cbuf != b @ term? not and if sm @ sl @ b @ pa @ pn @ cmp-words sl swap ! sm swap ! end
                end
            end
            cbuf l2-file? if
                ana-quick if
                    ll_ndefs upto
                        ll_def_name
                        with da dn in sm @ sl @ da @ dn @ pa @ pn @ cmp-add sl swap ! sm swap ! end
                    end
                end
            end
            sm @ smap_free
            sl @
        end
    end
end

#ana-quick [*] -> [* | ok]
# The current L2 buffer's analysis, made again for a text that changed
# only when it is small (else the one there is, a little old): 1 when
# there is one of the buffer.
word ana-quick
    cbuf l2-file? not if 0 ret end
    ctb tb_len 100000 < if analyse ret end
    g_ana_buf @ cbuf == if 1 ret end
    analyse
end

#cmp-show [*] -> [*]
# The candidate chosen (what was typed for -1) in the text, the cursor
# after it.
word cmp-show
    g_cmp_i @ 0 < if g_cmp_typed @ strbuf_str else g_cmp @ g_cmp_i @ strlist_get end
    with a n in
        ctb g_cmp_start @ cpos g_cmp_start @ - a @ n @ tb_replace
        g_cmp_start @ n @ + cpos!
    end
end

#cmp-end [*] -> [*]
# Completion over: what is in the text stays.
word cmp-end
    lsp-cmp-free
    g_cmp @ 0 == if ret end
    g_cmp @ strlist_len upto g_cmp @ swap strlist_get str_free end
    g_cmp @ strlist_free g_cmp 0 !
end

#cmp-step [* | dir] -> [*]
# Ctrl-N (1) and Ctrl-P (-1): the next or the one before of the
# candidates (round through what was typed), a completion started first.
word cmp-step
    with d in
        g_cmp @ 0 == if
            cmp-prefix-start
            with st in
                st @ cpos st @ - slice
                with pa pn in
                    pa @ pn @ cmp-candidates
                    with sl in
                        sl @ strlist_len 0 == if
                            sl @ strlist_free pa @ pn @ str_free
                            pn @ if "no completion" else "nothing to complete" end say-err ret
                        end
                        g_cmp sl @ ! g_cmp_start st @ ! g_cmp_i -1 !
                        g_cmp_typed @ strbuf_reset pa @ pn @ strbuf_append drop
                    end
                    pa @ pn @ str_free
                end
            end
        end
        g_cmp_i @ d @ + 1 +
        g_cmp @ strlist_len 1 + % dup 0 < if g_cmp @ strlist_len 1 + + end 1 -
        g_cmp_i swap !
        cmp-show
    end
end

#ins-complete [* | dir] -> [*]
# Ctrl-N (1) and Ctrl-P (-1) in insert mode: the language server's
# completion when the buffer has one that completes, else the words'.
word ins-complete
    with d in
        cbuf "completionProvider" lsp-cap
        dup if d @ 0 lsp-complete ret end
        drop d @ cmp-step
    end
end

#cmp-key [* | key] -> [* | done]
# A key while a completion runs: Ctrl-N, Ctrl-P another candidate,
# Ctrl-Y keeps the one chosen, Ctrl-E puts back what was typed (1 for
# those); any other key keeps it and goes on as typed (0).
word cmp-key
    with k in
        k @ 14 == if 1 cmp-step 1 ret end
        k @ 16 == if -1 cmp-step 1 ret end
        k @ 25 == if 1 lsp-cmp-accept cmp-end 1 ret end
        k @ 5 == if g_cmp_i -1 ! cmp-show cmp-end 1 ret end
        0 lsp-cmp-accept cmp-end 0
    end
end

#insert-hint [*] -> [*, addr | len]
# In an L2 file: the word before the cursor (or being typed) and its
# effect, as the analysis knows it (a new string; "" for none).
word insert-hint
    cbuf l2-file? not if "" str_copy ret end
    g_ana_buf @ cbuf != if "" str_copy ret end
    cpos cline lstart
    with p ls in
        while p @ ls @ > if ctb p @ 1 - tb_byte byte-class 0 == else 0 end do p p @ 1 - ! end
        p @
        with e in
            while p @ ls @ > if ctb p @ 1 - tb_byte byte-class 0 != else 0 end do p p @ 1 - ! end
            e @ p @ == if "" str_copy ret end
            p @ e @ p @ - slice
            with a n in
                a @ n @ ll_find
                with d in
                    d @ 0 < if a @ n @ str_free "" str_copy ret end
                    d @ ll_effect
                    with ea en in
                        en @ 0 == if a @ n @ ret end
                        a @ n @ "  " str_cat a @ n @ str_free
                        2dup ea @ en @ str_cat 2swap str_free
                    end
                end
            end
        end
    end
end

#reg-text [* | key] -> [*, addr, len | ok]
# The register a key names (Ctrl-R's), borrowed: ok 0 for none.
word reg-text
    reg-index dup 0 < if drop 0 0 0 ret end
    g_regsel @ swap g_regsel swap !
    reg-get drop
    rot g_regsel swap !
    1
end

#ins-register [* | key] -> [*]
# Ctrl-R {register} in insert mode: its text typed in.
word ins-register
    reg-text not if 2drop ret end
    with a n in
        n @ if cpos a @ n @ ins cpos n @ + cpos! end
    end
end

#cmd-register [* | key] -> [*]
# Ctrl-R {register} on the command line: its text (its first line) put at
# the cursor; Ctrl-R Ctrl-W the word under the cursor.
word cmd-register
    dup 23 == if
        drop
        # (the word at the cursor where the command line began)
        word-under
        with a n in a @ n @ cmd-type a @ n @ str_free end
        ret
    end
    reg-text not if 2drop ret end
    with a n in
        a @ n @ 10 index_of_byte dup 0 < if drop n @ end
        a @ swap cmd-type
    end
end

#cmd-type [*, addr | len] -> [*]
# The text typed on the command line, at its cursor.
word cmd-type
    with a n in
        0
        with i in
            while i @ n @ < do
                a @ i @ + n @ i @ - utf8_decode
                with cp sz in
                    g_cmd @ cp @ tui_input_key drop
                    i i @ sz @ + !
                end
            end
        end
    end
end

#insert-key [* | key] -> [*]
#ins-word-key? [* | key] -> [* | flag]
# Shift or Ctrl with Left or Right.
word ins-word-key?
    TUI_MOD_SHIFT TUI_MOD_CTRL bor bnot band
    dup TUI_KEY_LEFT == swap TUI_KEY_RIGHT == or
end

#ins-word-move [* | key] -> [*]
# In insert mode, Shift or Ctrl with Left, Right: the cursor a word back,
# forward (Ctrl: words between spaces), as in vim.
word ins-word-move
    with k in
        k @ TUI_MOD_CTRL band 0 != g_big swap !
        k @ TUI_MOD_SHIFT TUI_MOD_CTRL bor bnot band TUI_KEY_LEFT == if 2 m-words else 0 m-words end
        dup 0 >= if cpos! else drop end
        g_big 0 !
        set-want
    end
end

# A key in insert mode.
word insert-key
    with k in
        # (Ctrl-C: as Esc, but for a paste's)
        k @ 3 == g_pasting @ not and if k TUI_KEY_ESC ! end
        # (Ctrl-R {register}: its text typed in)
        g_creg @ if g_creg 0 ! k @ 1114112 < if k @ ins-register end ret end
        k @ 18 == g_pasting @ not and if g_creg 1 ! ret end
        g_cmp @ if k @ cmp-key if ret end end
        k @ snip-typing if ret end
        k @ 14 == if 1 ins-complete ret end
        k @ 16 == if -1 ins-complete ret end
        k @ 11 == if cbuf "signatureHelpProvider" lsp-cap dup if lsp-sig-ask else drop end ret end
        k @ TUI_KEY_PASTE_START == if g_pasting 1 ! ret end
        k @ TUI_KEY_PASTE_END == if
            g_pasting 0 !
            # (a paste begun in normal mode: back to it, as Esc)
            g_paste_normal @ if g_paste_normal 0 ! g_rec TUI_KEY_ESC push TUI_KEY_ESC insert-key end
            ret
        end
        k @ TUI_KEY_ESC == if
            snip-end lsp-sig-clear
            g_bi @ if bi-finish end
            g_ins_count @ if ins-count-end end
            cbuf cpos Buf.lastins!
            g_mode M_NORMAL !
            ai-drop
            cpos cline lstart > if cpos prev-char cpos! end
            clamp-normal set-want
            command-end
            ret
        end
        k @ TUI_KEY_ENTER == if ins-newline ret end
        k @ TUI_KEY_BACKSPACE == k @ 8 == or if ins-backspace ret end
        k @ TUI_KEY_TAB == if g_snip @ if g_snip_i @ 1 + snip-go ret end ins-tab ret end
        k @ 23 == if ins-word-back ret end
        k @ 21 == if cline first-nonblank cpos min dup cpos swap - swap dup cpos! swap del ret end
        k @ TUI_KEY_F1 == if TUI_KEY_ESC insert-key "" help-open ret end
        k @ TUI_KEY_DELETE == if
            cpos cline lend < if cpos dup next-char over - del else cpos tlen < if cpos 1 del end end ret
        end
        k @ TUI_KEY_LEFT == if cpos cline lstart > if cpos prev-char cpos! end set-want ret end
        k @ TUI_KEY_RIGHT == if cpos next-char cpos! set-want ret end
        k @ TUI_KEY_UP == if cline 0 > if cline 1 - g_win @ Win.want@ goto-col cpos! end ret end
        k @ TUI_KEY_DOWN == if cline 1 + nlines < if cline 1 + g_win @ Win.want@ goto-col cpos! end ret end
        k @ TUI_KEY_HOME == if cline lstart cpos! set-want ret end
        k @ TUI_KEY_END == if cline lend cpos! g_win @ -1 Win.want! ret end
        k @ ins-word-key? if k @ ins-word-move ret end
        k @ 32 >= k @ 1114112 < and if
            8 alloc
            with buf in buf @ k @ utf8_encode buf @ swap ins-text buf @ 8 free end
            set-want
            k @ lsp-typed
        end
    end
end

# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

#incsearch-show [*] -> [*]
# While / or ? is typed (incsearch): the cursor at the next match of what
# is typed so far, from where the search began (none: it stays there).
word incsearch-show
    g_incsearch @ not if ret end
    g_cmd @ tui_input_text
    with a n in
        n @ 0 == if ret end
        a @ n @ 2dup search-flags vre-compile
        with re in
            re @ 0 == if ret end
            g_sdir @ 0 > if
                ctb g_is_pos @ 1 + tlen min re @ tb_regex_find drop
                dup 0 < if drop ctb 0 re @ tb_regex_find drop end
            else
                # (back: the last match before where it began, round the end)
                re @ g_is_pos @ search-back drop
            end
            dup 0 >= if cpos! else drop end
            re @ regex_free
        end
    end
end

#cmd-done [*] -> [*]
# Back from the command line to the mode before it.
word cmd-done
    g_mode g_charq_arg @ dup M_CMD == if drop M_NORMAL end !
    g_mode @ M_NORMAL == if clamp-normal end
end

#cc-reset [*] -> [*]
# The command line's completions forgotten.
word cc-reset
    g_cc @ 0 == if ret end
    g_cc @ strlist_len upto g_cc @ swap strlist_get str_free end
    g_cc @ strlist_free g_cc 0 !
    g_cc_tail @ if g_cc_tail @ g_cc_tailn @ str_free g_cc_tail 0 ! end
end

#cc-add [*, addr | len] -> [*]
# A candidate (copied) when it starts with the prefix.
word cc-add
    2dup g_cc_pa @ g_cc_pn @ starts_with? if str_copy g_cc @ -rot strlist_push g_cc swap ! else 2drop end
end

#cc-add-cmd [*, addr, len | value] -> [*]
# smap_each's word for the : commands' names.
word cc-add-cmd drop cc-add end

#cc-files [*] -> [*]
# The files and directories the prefix starts the name of (a / after a
# directory's; dot files only for a prefix with a dot there).
word cc-files
    g_cc_pa @ g_cc_pn @
    with a n in
        a @ n @ 47 last_index_of_byte 1 +
        with dl in
            dl @ 0 == if "." str_copy else
                a @ dl @ "~/" starts_with? if
                    "HOME" getenv drop a @ 1 + dl @ 1 - str_cat
                else a @ dl @ str_copy end
            end
            with da dn in
                da @ dn @ listdir
                dup 0 >= if
                    with l in
                        l @ dl_len upto
                            l @ swap dl_name
                            with na nn in
                                a @ dl @ + n @ dl @ -
                                with ba bn in
                                    na @ nn @ ba @ bn @ starts_with?
                                    bn @ 0 > if ba @ c@ 46 == else 0 end na @ c@ 46 != or and if
                                        a @ dl @ na @ nn @ str_cat
                                        da @ dn @ na @ nn @ path_join 2dup is_dir? -rot str_free
                                        if 2dup "/" str_cat 2swap str_free end
                                        g_cc @ -rot strlist_push g_cc swap !
                                    end
                                end
                            end
                        end
                        l @ dl_free
                    end
                else drop end
                da @ dn @ str_free
            end
        end
    end
end

#cc-kind [*, addr | len] -> [* | kind]
# What a command's argument completes: 1 files, 2 buffers, 3 help
# topics, 4 options, 0 nothing.
word cc-kind
    with a n in
        " e edit open sp split vs vsplit tabe tabedit tabnew r read w write wq x source so mksession mks "
        with la ln in
            32 strbuf_new 32 strbuf_append_char a @ n @ strbuf_append 32 strbuf_append_char
            dup strbuf_str la @ ln @ 2swap contains? swap strbuf_free if 1 ret end
        end
        a @ n @ "b" streq a @ n @ "bd" streq or a @ n @ "bdelete" streq or if 2 ret end
        a @ n @ "h" streq a @ n @ "help" streq or if 3 ret end
        a @ n @ "set" streq if 4 ret end
        0
    end
end

#cc-gather [*, kind, addr | len] -> [*]
# The candidates for the prefix (kind 0: the : commands' names).
word cc-gather
    with k a n in
        g_cc_pa a @ ! g_cc_pn n @ !
        strlist_new g_cc swap !
        k @ 0 == if g_cmds @ q( cc-add-cmd ) smap_each g_cc @ strlist_sort drop ret end
        k @ 1 == if cc-files ret end
        k @ 2 == if
            g_bufs @ da_len upto
                g_bufs @ swap da_get buf-name 2dup a @ n @ contains? if str_copy g_cc @ -rot strlist_push g_cc swap ! else 2drop end
            end
            ret
        end
        k @ 3 == if
            g_help_topics @ 0 == if ret end
            g_help_topics @ da_len upto g_help_topics @ swap da_get dup @ swap 8 + @ cc-add end
            ret
        end
        # (options, with no before them too)
        OPT_COUNT upto 1 + opt-name cc-add end
        a @ n @ "no" starts_with? if
            OPT_COUNT upto 1 + opt-name "no" 2swap str_cat 2dup cc-add str_free end
        end
    end
end

#cc-common [*] -> [* | len]
# How long the candidates' common start is.
word cc-common
    g_cc @ 0 strlist_get
    with a n in
        g_cc @ strlist_len upto
            g_cc @ swap strlist_get
            with b m in
                0
                while dup n @ < if dup m @ < else 0 end if a @ over + c@ b @ 2 pick + c@ == else 0 end do 1 + end
                n swap !
            end
        end
        n @
    end
end

#cc-put [*, addr | len] -> [*]
# The command line with the word replaced by the text.
word cc-put
    with a n in
        64 strbuf_new g_cmd @ tui_input_text drop g_cc_start @ strbuf_append
        a @ n @ strbuf_append g_cc_tail @ g_cc_tailn @ strbuf_append
        dup strbuf_str g_cmd @ -rot tui_input_set strbuf_free
    end
end

#cc-show [*] -> [*]
# The candidates over the windows, the one shown marked.
word cc-show
    256 strbuf_new
    g_cc @ strlist_len 30 min upto
        with i in
            i @ g_cc_i @ == if "> " else "  " end strbuf_append
            g_cc @ i @ strlist_get strbuf_append 10 strbuf_append_char
        end
    end
    g_cc @ strlist_len 30 > if "  ..." strbuf_append end
    strbuf_detach 2dup popup str_free
end

#cmd-complete [* | dir] -> [*]
# Tab (1) and Shift-Tab (-1) on the : line: the word at the cursor
# completed (a command's name, a file, a buffer, a help topic, an option),
# the next or the one before on the next.
word cmd-complete
    with d in
        g_cc @ if
            g_cc_i @ d @ + g_cc @ strlist_len + g_cc @ strlist_len % g_cc_i swap !
            g_cc @ g_cc_i @ strlist_get cc-put cc-show ret
        end
        g_cmd @ tui_input_text g_cmd @ tui_input_cursor
        with a n cur in
            # (past the range: . $ % , ; 'x + - digits and spaces)
            0
            begin
                dup cur @ >= if break end
                a @ over + c@
                dup 39 == if drop 2 + continue end
                ".,;$%+- 0123456789" rot index_of_byte 0 < if break end
                1 +
            again
            cur @ min
            dup
            while dup cur @ < if a @ over + c@ over 3 pick > name-byte? else 0 end do 1 + end
            with ns ne in
                ne @ cur @ >= if
                    0 a @ ns @ + ne @ ns @ - ns @
                else
                    a @ ns @ + ne @ ns @ - cc-kind
                    dup 0 == if drop ret end
                    a @ cur @ + 0
                    # (the word's start: after the last space before the cursor)
                    begin dup cur @ ne @ - >= if break end over over 1 + - c@ 32 == if break end 1 + again
                    nip
                    with k wl in
                        k @ a @ cur @ wl @ - + wl @ cur @ wl @ -
                    end
                end
                with k pa pn st in
                    k @ pa @ pn @ str_copy 2dup >r >r cc-gather r> r>
                    st @ g_cc_start swap !
                    a @ cur @ + n @ cur @ - str_copy g_cc_tailn swap ! g_cc_tail swap !
                    with ta tn in
                        g_cc @ strlist_len 0 == if cc-reset ta @ tn @ str_free "no match" say-err ret end
                        g_cc @ strlist_len 1 == if g_cc @ 0 strlist_get cc-put cc-reset ta @ tn @ str_free ret end
                        cc-common
                        dup tn @ > if
                            g_cc @ 0 strlist_get drop swap cc-put cc-reset
                        else
                            drop g_cc_i 0 ! g_cc @ 0 strlist_get cc-put cc-show
                        end
                        ta @ tn @ str_free
                    end
                end
            end
        end
    end
end

#cmd-key [* | key] -> [*]
# A key on the command line.
word cmd-key
    with k in
        k @ TUI_KEY_BACKSPACE == g_cmd @ tui_input_text nip 0 == and if k TUI_KEY_ESC ! end
        # (Ctrl-C as Esc; Ctrl-R {register} or Ctrl-W: its text typed)
        k @ 3 == if k TUI_KEY_ESC ! end
        # (Tab, Shift-Tab: completion; any other key ends it)
        g_cmdkind @ 58 == k @ TUI_KEY_TAB == k @ TUI_KEY_BACKTAB == or and g_creg @ not and if
            k @ TUI_KEY_TAB == if 1 else -1 end cmd-complete ret
        end
        cc-reset
        g_creg @ if g_creg 0 ! k @ 1114112 < if k @ cmd-register end g_is_pos @ 0 >= if incsearch-show end ret end
        k @ 18 == if g_creg 1 ! ret end
        g_cmdkind @ 58 == if
            k @ TUI_KEY_UP == k @ TUI_KEY_DOWN == or if
                g_hist_at @ k @ TUI_KEY_UP == if 1 - else 1 + end 0 max g_hist @ strlist_len min
                dup g_hist_at swap !
                dup g_hist @ strlist_len < if g_hist @ swap strlist_get g_cmd @ -rot tui_input_set else drop g_cmd @ "" tui_input_set end
                ret
            end
        end
        g_cmd @ k @ tui_input_key
        with res in
            # (/ and ?: the cursor back where the search began before it
            # runs, or shown at the match of what is typed so far)
            g_cmdkind @ 58 != g_is_pos @ 0 >= and if
                g_is_pos @ cpos!
                res @ TUI_INPUT_CANCEL == res @ TUI_INPUT_SUBMIT == or if g_is_pos -1 ! else incsearch-show end
            end
            res @ TUI_INPUT_CANCEL == if cmd-done reset-op ret end
            res @ TUI_INPUT_SUBMIT == if
                g_cmd @ tui_input_text str_copy
                with a n in
                    cmd-done
                    g_cmdkind @ 58 == if
                        # (the history keeps a copy of its own)
                        n @ 0 > if g_hist @ a @ n @ str_copy strlist_push g_hist swap ! end
                        a @ n @ ex-run
                    else
                        n @ 0 > if g_search @ strbuf_reset a @ n @ strbuf_append drop end
                        cpos g_sdir @ search-from motion-finish
                    end
                    a @ n @ str_free
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  : commands
# ---------------------------------------------------------------------------

#cmd-define [*, addr, len | q] -> [*]
# Makes :NAME run the quotation (the range, ! and argument in g_ra, g_rb,
# g_bang, g_arg and g_argn).
word cmd-define
    with a n q in
        g_owner @ if
            g_cmds @ a @ n @ smap_get not if drop 0 end
            with sm prev in OW_CMD 0 a @ n @ prev @ q @ own drop end
        end
        g_cmds @ a @ n @ q @ smap_set drop
    end
end

#addr-base [*, addr, len | i] -> [*, line | i]
# A range's line before its offsets: N . $ 'x ('< '> the last
# selection's); -1 and i for none.
word addr-base
    with a n i in
        i @ n @ >= if -1 i @ ret end
        a @ i @ + c@
        with c in
            c @ 46 == if cline i @ 1 + ret end
            c @ 36 == if nlines 1 - i @ 1 + ret end
            c @ 39 == i @ 1 + n @ < and if
                a @ i @ + 1 + c@ mark-of
                dup 0 < if drop -2 i @ 2 + ret end
                line-of i @ 2 + ret
            end
            c @ 48 >= c @ 57 <= and if
                0
                while i @ n @ < if a @ i @ + c@ dup 48 >= swap 57 <= and else 0 end do
                    10 * a @ i @ + c@ 48 - + i i @ 1 + !
                end
                dup 0 == g_addr0 swap !
                1 - 0 max i @ ret
            end
        end
        -1 i @
    end
end

#parse-line-addr [*, addr, len | i] -> [*, line | i]
# A line in a range at i: N . $ 'x, then +N -N + - (none: the cursor's
# line with them); -1 and i for none, -2 for a mark not set.
word parse-line-addr
    with a n i in
        while i @ n @ < if a @ i @ + c@ 32 == else 0 end do i i @ 1 + ! end
        a @ n @ i @ addr-base i swap !
        with l in
            l @ -2 == if -2 i @ ret end
            begin
                while i @ n @ < if a @ i @ + c@ 32 == else 0 end do i i @ 1 + ! end
                i @ n @ < if a @ i @ + c@ dup 43 == swap 45 == or else 0 end not if break end
                a @ i @ + c@ 45 == if -1 else 1 end
                i i @ 1 + !
                l @ 0 < if l cline ! end
                0
                while i @ n @ < if a @ i @ + c@ dup 48 >= swap 57 <= and else 0 end do
                    10 * a @ i @ + c@ 48 - + i i @ 1 + !
                end
                dup 0 == if drop 1 end * l @ + l swap !
            again
            l @ -1 < if 0 else l @ end
            dup 0 >= if nlines 1 - min end
            i @
        end
    end
end

#bar-arg? [*, addr | len] -> [* | flag]
# Whether the command takes | in its argument (:g, :normal, the maps).
word bar-arg?
    with a n in
        a @ n @ "g" streq a @ n @ "global" streq or a @ n @ "v" streq or a @ n @ "vglobal" streq or
        a @ n @ "norm" streq or a @ n @ "normal" streq or a @ n @ "windo" streq or a @ n @ "bufdo" streq or
        a @ n @ "tabdo" streq or a @ n @ "command" streq or a @ n @ "hid" streq or a @ n @ "hide" streq or
        # (a stack effect's |)
        a @ n @ "effect" streq or
        if 1 ret end
        a @ n @ "map" ends_with? a @ n @ "mapclear" ends_with? or
    end
end

#sub-name? [*, addr | len] -> [* | flag]
# Whether the command is :s (its | after its pattern and text).
word sub-name?
    with a n in
        a @ n @ "s" streq a @ n @ "su" streq or a @ n @ "substitute" streq or
    end
end

#sub-skip [*, addr, len | i] -> [*, addr, len | i]
# Past :s's /re/text/ from i (when a delimiter is there).
word sub-skip
    with a n i in
        a @ n @
        i @ n @ < if a @ i @ + c@ sub-delim? else 0 end not if i @ ret end
        a @ i @ + c@ i @ 1 + 0
        with d j k in
            while j @ n @ < k @ 2 < and do
                a @ j @ + c@
                dup 92 == if drop j j @ 2 + ! continue end
                d @ == if k k @ 1 + ! end
                j j @ 1 + !
            end
            j @ n @ min
        end
    end
end

#bar-at [*, addr, len | i] -> [* | at]
# Where | ends the command from i (one after \ is itself; len for none;
# none in an argument that starts with !).
word bar-at
    with a n i in
        i @ n @ < if a @ i @ + c@ 33 == else 0 end if n @ ret end
        i @
        while dup n @ < do
            a @ over + c@
            dup 92 == if drop 2 + continue end
            124 == if ret end
            1 +
        end
        drop n @
    end
end

#ex-run [*, addr | len] -> [*]
# Runs a : command line (commands between | one after another).
word ex-run
    0 with a n i in
        while i @ n @ < if a @ i @ + c@ 32 == else 0 end do i i @ 1 + ! end
        g_ra -1 ! g_rb -1 ! g_addr0 0 !
        i @ n @ < if a @ i @ + c@ 37 == else 0 end if
            g_ra 0 ! g_rb nlines 1 - ! i i @ 1 + !
        else
            a @ n @ i @ parse-line-addr i swap ! g_ra swap !
            g_ra @ -2 == if "mark not set" say-err ret end
            g_ra @ 0 >= if
                g_rb g_ra @ !
                i @ n @ < if a @ i @ + c@ dup 44 == swap 59 == or else 0 end if
                    # (; : the second line counted from the first)
                    a @ i @ + c@ 59 == if g_ra @ first-nonblank cpos! end
                    a @ n @ i @ 1 + parse-line-addr i swap ! g_rb swap !
                    g_rb @ -2 == if "mark not set" say-err ret end
                    g_rb @ 0 < if g_rb g_ra @ ! end
                end
            end
        end
        while i @ n @ < if a @ i @ + c@ 32 == else 0 end do i i @ 1 + ! end
        i @
        # (a name: letters, then letters, digits, - and _)
        while i @ n @ < if a @ i @ + c@ over i @ < name-byte? else 0 end do i i @ 1 + ! end
        with ns in
            # (or > or <, the lines shifted; & and ~, :s again)
            i @ ns @ == i @ n @ < and if
                a @ i @ + c@ dup 62 == over 60 == or over 38 == or over 126 == or swap 61 == or if i i @ 1 + ! end
            end
            # (a name with what follows it at once: :m0 :b2 :ka)
            i @ ns @ > if a @ ns @ + i @ ns @ - cmd-name-fit ns @ + i swap ! end
            a @ ns @ + i @ ns @ -
            with na nn in
                # (! takes what follows it: :!cmd, :%!sort)
                nn @ 0 == i @ n @ < and if a @ i @ + c@ 33 == else 0 end if
                    g_bang 0 ! g_arg a @ i @ + 1 + ! g_argn n @ i @ - 1 - !
                    ex-bang ret
                end
                # (s takes what follows it at once: :s/a/b/)
                nn @ 0 == g_ra @ 0 >= and if jump-push g_rb @ nlines 1 - min first-nonblank cpos! set-want ret end
                nn @ 0 == if
                    i @ n @ < if "not a command: " a @ i @ + n @ i @ - str_cat say-err-str end
                    ret
                end
                g_bang 0 !
                i @ n @ < if a @ i @ + c@ 33 == else 0 end if g_bang 1 ! i i @ 1 + ! end
                while i @ n @ < if a @ i @ + c@ 32 == else 0 end do i i @ 1 + ! end
                # (| ends the command, another after it: not for those that
                # take a command or keys, nor for an argument of !CMD)
                na @ nn @ bar-arg? not if
                    a @ n @ na @ nn @ sub-name? if i @ sub-skip else i @ end bar-at
                else n @ end
                with bar in
                    g_arg a @ i @ + ! g_argn bar @ i @ - !
                    bar @ n @ < if
                        a @ bar @ + 1 + n @ bar @ - 1 - str_copy
                        with ra rn in
                            g_cmds @ na @ nn @ smap_get
                            if nip qcall else 2drop "not a command: " na @ nn @ str_cat say-err-str end
                            ra @ rn @ ex-run
                            ra @ rn @ str_free
                        end
                        ret
                    end
                end
                g_cmds @ na @ nn @ smap_get
                if nip qcall ret end
                2drop
                "not a command: " na @ nn @ str_cat say-err-str
            end
        end
    end
end

#cmd-name-fit [*, addr | len] -> [* | len]
# How much of what a command line's name is read as is the name: all of
# it, or when that is no command, the command it starts with before a
# digit or a - (:m0 :b2 :m-2), k before a mark's letter (:ka).
word cmd-name-fit
    with a n in
        g_cmds @ a @ n @ smap_has? nip if n @ ret end
        n @ 2 == a @ c@ 107 == and if a @ 1 + c@ dup 97 >= swap 122 <= and if 1 ret end end
        1
        with i in
            while i @ n @ < do
                a @ i @ + c@ dup 48 >= over 57 <= and swap 45 == or if
                    g_cmds @ a @ i @ smap_has? nip if i @ ret end
                end
                i i @ 1 + !
            end
        end
        n @
    end
end

#ex-arg [*] -> [*, addr | len]
# The command's argument, its spaces at the end left out.
word ex-arg
    g_arg @ g_argn @ rtrim
    with a n in
        # (~ and ~/...: in the home directory)
        n @ 0 == if a @ n @ ret end
        a @ c@ 126 != if a @ n @ ret end
        n @ 1 > if a @ 1 + c@ 47 != if a @ n @ ret end end
        "HOME" getenv drop
        with ha hn in
            hn @ 0 == if a @ n @ ret end
            g_argx @ strbuf_reset ha @ hn @ strbuf_append a @ 1 + n @ 1 - strbuf_append strbuf_str
        end
    end
end

#count-arg [*] -> [* | n]
# A : command's argument as a count: 1 without one.
word count-arg ex-arg dup 0 == if 2drop 1 ret end parse_int not if drop 1 end end

#write-err [*, path, path_len | errno] -> [*]
# "cannot write PATH: the error's text", said as an error.
word write-err
    with a n e in
        64 strbuf_new "cannot write " strbuf_append a @ n @ strbuf_append ": " strbuf_append
        e @ strerror strbuf_append strbuf_detach say-err-str g_failed 1 !
    end
end

#text-ended [* | tb] -> [*]
# A text that does not end its last line gets the newline that does.
word text-ended
    with tb in
        tb @ tb_len 0 > if tb @ dup tb_len 1 - tb_byte 10 != if tb @ dup tb_len "\n" tb_insert end end
    end
end

#buf-write [* | buf] -> [* | ok]
# The buffer to its file: 1 when written (an error said when not).
word buf-write
    dup Buf.ro@ swap Buf.tb@
    with ro tb in
        tb @ tb_path nip 0 == if "no file name" say-err 0 ret end
        g_bang @ not ro @ and if "opened read-only (-R): :w! writes it" say-err 0 ret end
        # (something else wrote the file since: not written over, but with !)
        g_bang @ not tb @ tb_changed_on_disk? and tb @ tb_path is_file? and if
            tb @ tb_path "the file changed on disk since it was read: " 2swap str_cat " (:w! writes over it, :e! reads it)" str_cat say-err-str 0 ret
        end
        tb @ text-ended
        tb @ tb_save dup 0 < if tb @ tb_path rot write-err 0 ret end
        drop
        # (git asked again: its index may have changed meanwhile)
        g_bufs @ da_len upto g_bufs @ swap da_get dup Buf.tb@ tb @ == if git-forget else drop end end
        1
    end
end

#write-said [*] -> [*]
# "PATH" NL, NB written, of the current buffer.
word write-said
    64 strbuf_new 34 strbuf_append_char ctb tb_path strbuf_append "\" " strbuf_append
    nlines strbuf_append_int "L, " strbuf_append tlen strbuf_append_int "B written" strbuf_append
    strbuf_detach say-str
end

#ex-write [*] -> [* | ok]
# :w's work: the buffer to its file: 1 when written.  :w FILE writes it to
# that file (one there already only with !): the buffer's file from then on
# when it had none, else a copy.
word ex-write
    # (:w !CMD, :w >> FILE, :[range]w FILE)
    ex-arg nip if ex-arg drop c@ 33 == if ex-write-cmd 0 ret end end
    ex-arg ">>" starts_with? if ex-write-lines ret end
    g_ra @ 0 >= if g_ra @ g_rb @ min 0 > g_ra @ g_rb @ max nlines 1 - < or if ex-write-lines ret end end
    cbuf Buf.name@ ex-arg nip 0 == and if "not a file's buffer (:w FILE writes it to one)" say-err 0 ret end
    ex-arg nip 0 > if
        ex-arg str_copy
        with pa pn in
            ctb tb_path pa @ pn @ streq not if
                g_bang @ not pa @ pn @ exists? and if
                    pa @ pn @ str_free "the file exists (add ! to write over it)" say-err 0 ret
                end
                ctb tb_path nip 0 > cbuf Buf.name@ 0 == and if
                    # (a copy: the buffer keeps its file)
                    ctb text-ended
                    ctb tb_text
                    with ta tn in pa @ pn @ ta @ tn @ file_write_atomic ta @ tn @ str_free end
                    dup 0 < if pa @ pn @ rot write-err pa @ pn @ str_free 0 ret end
                    drop
                    64 strbuf_new 34 strbuf_append_char pa @ pn @ strbuf_append "\" " strbuf_append
                    nlines strbuf_append_int "L, " strbuf_append tlen strbuf_append_int "B written" strbuf_append
                    strbuf_detach say-str
                    pa @ pn @ str_free 1 ret
                end
                # (no file yet: this one, once it is written)
                ctb pa @ pn @ tb_set_path
                cbuf buf-write not if ctb "" tb_set_path pa @ pn @ str_free 0 ret end
                cbuf 0 Buf.name!
                pa @ pn @ str_free
                write-said "write" hooks-run check-written 1 ret
            end
            pa @ pn @ str_free
        end
    end
    cbuf buf-write not if 0 ret end
    write-said
    "write" hooks-run
    check-written
    1
end

#modified-elsewhere? [*] -> [* | flag]
# 1 when the current buffer is changed and no other window shows it.
word modified-elsewhere?
    ctb tb_modified? not if 0 ret end
    all-wins
    with ws in 0 ws @ da_len upto ws @ swap da_get Win.buf@ cbuf == if 1 + end end end
    2 <
end

#ex-quit [*] -> [*]
# :q: the window closed (the editor ends with the last one); a buffer
# changed and not saved stops it, but with !.  In the help, the help
# closed.
word ex-quit
    cbuf help? if help-close ret end
    g_bang @ not modified-elsewhere? and if "no write since last change in " cbuf buf-name str_cat " (add ! to override)" str_cat say-err-str ret end
    # (a terminal's program that runs: ended with !, else not left)
    cbuf term-running? if
        g_bang @ not if "the program still runs (:q! ends it)" say-err ret end
        cbuf Buf.term@ Term.pid@ SIGHUP kill drop
    end
    g_wins @ da_len 1 > if g_win @ win-close ret end
    tabs? if g_tab @ tab-close ret end
    g_bang @ not if
        g_bufs @ da_len upto
            g_bufs @ swap da_get dup term? not over Buf.tb@ tb_modified? and if
                buf-name "no write since last change in " 2swap str_cat " (:wa, or :q!)" str_cat say-err-str ret
            end drop
        end
    end
    g_quit 1 !
end

#buf-listed? [* | buf] -> [* | flag]
# Whether the buffer is one of the buffers (not one :bd took away).
word buf-listed? g_bufs @ swap da_find 0 >= end

#c-alternate [*] -> [*]
# Ctrl-^ and :e #: the buffer the window showed before.
word c-alternate
    g_win @ Win.alt@
    dup 0 == if drop "no alternate buffer" say-err ret end
    dup buf-listed? not if drop "the alternate buffer was deleted" say-err ret end
    jump-push g_win @ swap win-show
end

#buf-other [* | buf] -> [* | other]
# What a window that showed the buffer shows when it goes: its window's
# alternate, else the buffer after it in the list (before it for the
# last), else a new empty one.
word buf-other
    with b in
        g_win @ Win.alt@ dup b @ != over buf-listed? and over 0 != and if ret end drop
        g_bufs @ b @ da_find
        with i in
            g_bufs @ da_len 1 > if
                g_bufs @ i @ 1 + g_bufs @ da_len < if i @ 1 + else i @ 1 - end da_get ret
            end
        end
        "" tb_from dup tb_mark_saved buf-new
    end
end

#buf-delete [* | buf] -> [*]
# :bd: the buffer taken off the list (its memory kept: what still names it
# stays valid), its places off the jump list, the windows that showed it
# showing another; a terminal's program sent SIGHUP.
word buf-delete
    with b in
        b @ lsp-detach
        b @ g_asm_src @ == if 0 g_asm_src! end
        b @ buf-other
        with o in
            # (o is in the list before b leaves it)
            g_bufs @ dup b @ da_find da_remove 2drop
            all-wins
            with ws in
                ws @ da_len upto
                    ws @ swap da_get
                    with w in
                        w @ Win.buf@ b @ == if w @ o @ win-show end
                        w @ Win.alt@ b @ == if w @ 0 Win.alt! end
                    end
                end
            end
        end
        # (its jumps, from the last: a removal moves only the ones seen)
        jump-count
        with nj in
            nj @ upto
            nj @ 1 - swap - 2 *
            with i in
                g_jumps @ i @ da_get b @ == if
                    b @ Buf.tb@ g_jumps @ i @ 1 + da_get tb_mark_free
                    g_jumps @ i @ 1 + da_remove 2drop g_jumps @ i @ da_remove 2drop
                    g_jidx @ i @ 2 / > if g_jidx g_jidx @ 1 - ! end
                end
            end
            end
        end
        g_jidx @ jump-count min 0 max g_jidx swap !
        b @ g_mc_buf @ == if mc-clear end
        b @ g_qf_buf @ == if g_qf_buf 0 ! end
        b @ g_help @ == if g_help 0 ! end
        b @ term? if b @ Buf.term@ dup Term.done@ not if Term.pid@ SIGHUP kill drop else drop end end
    end
end

#term-running? [* | buf] -> [* | flag]
# Whether the buffer is a terminal's whose program still runs.
word term-running? dup term? if Buf.term@ Term.done@ not else drop 0 end end

#changed-buf [*] -> [* | buf]
# A buffer with changes not written (not a terminal's), 0 for none.
word changed-buf
    g_bufs @ da_len upto
        g_bufs @ swap da_get
        dup term? not over Buf.tb@ tb_modified? and if ret end drop
    end
    0
end

#running-buf [*] -> [* | buf]
# A terminal's buffer whose program runs, 0 for none.
word running-buf
    g_bufs @ da_len upto g_bufs @ swap da_get dup term-running? if ret end drop end
    0
end

#ex-qall [*] -> [*]
# :qa: lev ends; refused while a buffer has changes not written or a
# terminal's program runs (named), but with !.
word ex-qall
    g_bang @ not if
        changed-buf dup if buf-name "no write since last change in " 2swap str_cat " (:wa, or :qa!)" str_cat say-err-str ret end drop
        running-buf dup if buf-name "a program still runs in " 2swap str_cat " (:qa! ends it)" str_cat say-err-str ret end drop
    end
    g_quit 1 !
end

#ex-bdelete [*] -> [*]
# :bd[!] [N|NAME]: the buffer (the window's without one) deleted; one with
# changes only with !.
word ex-bdelete
    ex-arg nip if
        ex-arg
        with a n in
            a @ n @ parse_int if
                dup 1 < over g_bufs @ da_len > or if drop "no buffer " a @ n @ str_cat say-err-str ret end
                1 - g_bufs @ swap da_get
            else
                drop a @ n @ buf-named
                dup -1 == if drop "no buffer matches " a @ n @ str_cat say-err-str ret end
                dup -2 == if drop "more than one buffer matches " a @ n @ str_cat say-err-str ret end
                g_bufs @ swap da_get
            end
        end
    else
        cbuf
    end
    with b in
        g_bang @ not b @ Buf.tb@ tb_modified? and b @ term? not and if
            "no write since last change in " b @ buf-name str_cat " (add ! to override)" str_cat say-err-str ret
        end
        b @ buf-delete
    end
end

#buf-seq [* | buf] -> [* | n]
# The change its text is at (the same number: the same text).
word buf-seq Buf.tb@ tb_undo_seq end

#rec-path [* | buf] -> [*, addr | len]
# Where its recovery copy goes: the state directory's recover/, the
# file's absolute path with % for / (a new string; "" for a buffer with no
# file, or none of lev's own).
word rec-path
    with b in
        b @ term? b @ dir? or b @ qf? or b @ help? or b @ Buf.name@ 0 != or if "" str_copy ret end
        b @ Buf.tb@ tb_path nip 0 == if "" str_copy ret end
        b @ buf-abs
        with a n in
            n @ upto a @ + dup c@ 47 == if 37 c! else drop end end
            "recover" state-path
            with da dn in
                dn @ 0 == if da @ dn @ a @ n @ str_free ret end
                da @ dn @ a @ n @ ".lev" str_cat 2dup >r >r path_join r> r> str_free
                da @ dn @ str_free
            end
            a @ n @ str_free
        end
    end
end

#rec-read [*, addr | len] -> [*, pid, text, text_len | ok]
# A recovery copy: the pid of the lev that wrote it and its text (a new
# string).
word rec-read
    file_read not if 2drop 0 0 0 0 ret end
    with fa fn in
        fa @ fn @ "lev-recover " starts_with? not if fa @ fn @ str_free 0 0 0 0 ret end
        fa @ fn @ 10 index_of_byte
        with e1 in
            fa @ 12 + e1 @ 12 - parse_int not if drop 0 end
            # (its file's path on the second line, then the text)
            fa @ e1 @ + 1 + fn @ e1 @ - 1 - 10 index_of_byte e1 @ + 1 +
            with e2 in
                fa @ e2 @ + 1 + fn @ e2 @ - 1 - 0 max str_copy
            end
        end
        fa @ fn @ str_free
        1
    end
end

#rec-other? [* | pid] -> [* | flag]
# Whether the pid is another lev's that still runs.
word rec-other? dup getpid != over 0 > and if 0 kill 0 == else drop 0 end end

#rec-write [* | buf] -> [*]
# The buffer's recovery copy written when its text changed since (and it
# has changes not saved), removed when it has none.
word rec-write
    with b in
        b @ Buf.tb@ tb_modified? not if
            b @ Buf.rec_on@ if b @ rec-path 2dup unlink drop str_free b @ 0 Buf.rec_on! b @ -1 Buf.rec_seq! end
            ret
        end
        b @ buf-seq b @ Buf.rec_seq@ == if ret end
        b @ rec-path
        with pa pn in
            pn @ if
                # (another lev's copy of the file left as it is)
                pa @ pn @ rec-read if str_free rec-other? else drop 2drop 0 end
                not if
                    pa @ pn @ path_dir mkdir_p drop
                    b @ Buf.tb@ tb_text
                    with ta tn in
                        tn @ 256 + strbuf_new "lev-recover " strbuf_append getpid strbuf_append_int 10 strbuf_append_char
                        b @ buf-abs 2dup >r >r strbuf_append r> r> str_free 10 strbuf_append_char
                        ta @ tn @ strbuf_append strbuf_detach
                        with ca cn in pa @ pn @ ca @ cn @ file_write_atomic drop ca @ cn @ str_free end
                        ta @ tn @ str_free
                    end
                    b @ 1 Buf.rec_on! b @ b @ buf-seq Buf.rec_seq!
                end
            end
            pa @ pn @ str_free
        end
    end
end

#rec-all [*] -> [*]
# rec-write on every buffer.
word rec-all
    g_bufs @ da_len upto g_bufs @ swap da_get rec-write end
end

#rec-drop-all [*] -> [*]
# The recovery copies this lev wrote removed (lev ends as asked).
word rec-drop-all
    g_bufs @ da_len upto
        g_bufs @ swap da_get
        dup Buf.rec_on@ if rec-path 2dup unlink drop str_free else drop end
    end
end

sized_global g_itimer 32         # setitimer's struct itimerval

#script-timer [* | on] -> [*]
# While a script runs, a SIGALRM every 100 ms (lev-tick): a Ctrl-C typed
# meanwhile stops it.  (Not the terminal's own SIGINT: that would go to
# every process in its foreground, a shell that started lev too.)
word script-timer
    g_headless @ if drop ret end
    if 100000 else 0 end
    with us in
        g_itimer 0 ! g_itimer 8 + us @ ! g_itimer 16 + 0 ! g_itimer 24 + us @ !
        0 g_itimer 0 syscall.setitimer drop
    end
end

#lev-tick [* | sig] -> [*]
# script-timer's signal: a Ctrl-C typed while a script runs stops it (a
# throw to the try it runs in).
word lev-tick
    drop
    g_script_depth @ 0 > if
        tui_take_interrupt if
            SIGALRM sig_unblock drop
            g_script_depth g_script_depth @ 1 - !
            g_script_depth @ 0 == if 0 script-timer end
            "stopped (Ctrl-C)" throw_msg
        end
    end
end
callback void lev-tick(int sig)

#rec-crash [* | sig] -> [* | sig]
# A fault: in a script's code, the script stopped with an error; else
# lev ends, the terminal given back, the recovery copies written first
# and where they are said.
word rec-crash
    g_script_depth @ 0 > if
        dup sig_unblock drop
        # (the hook set again: one that throws does not return to tui)
        &rec-crash tui_on_crash
        g_script_depth g_script_depth @ 1 - !
        g_script_depth @ 0 == if 0 script-timer end
        dup SIGINT == if drop "stopped (Ctrl-C)" throw_msg end
        "it faulted: " rot signal_name str_cat throw_msg
    end
    # (Ctrl-C while a command runs: it ended, lev goes on)
    dup SIGINT == if drop 0 ret end
    tui_restore
    capture-abandon
    rec-all
    "lev: crashed (" ewrite_buf dup signal_name ewrite_buf "); the changes not written are in " ewrite_buf
    "recover" state-path 2dup ewrite_buf str_free " (:recover takes them back)" eputs
end

#arm-recover [*] -> [*]
# The recovery copies written after the next pause of two seconds.
word arm-recover
    g_headless @ if ret end
    g_rec_timer @ if g_rec_timer @ ev_cancel end
    g_rec_timer g_loop @ 2000 0 q( drop g_rec_timer 0 ! rec-all ) ev_timer !
end

#rec-notice [* | buf] -> [*]
# A file opened that has a recovery copy: said (another lev's that runs,
# or one to take with :recover); one with the file's text removed.
word rec-notice
    with b in
        b @ rec-path
        with pa pn in
            pn @ if
                pa @ pn @ rec-read if
                    with pid ta tn in
                        pid @ rec-other? if
                            b @ buf-name "another lev (pid " pid @ int>str str_cat ") has " str_cat 2swap str_cat " open too" str_cat say-err-str
                        else
                            b @ Buf.tb@ tb_text 2dup ta @ tn @ streq -rot str_free
                            if pa @ pn @ unlink drop
                            else b @ buf-name " has a recovery copy (:recover takes it, :recover! drops it)" str_cat say-err-str end
                        end
                        ta @ tn @ str_free
                    end
                else drop 2drop end
            end
            pa @ pn @ str_free
        end
    end
end

#ex-recover [*] -> [*]
# :recover: the buffer's text made its recovery copy's (a change, undone
# with u); :recover! the copy removed.
word ex-recover
    cbuf rec-path
    with pa pn in
        pn @ 0 == if pa @ pn @ str_free "recover: not a file's buffer" say-err ret end
        g_bang @ if
            pa @ pn @ unlink 0 < if "no recovery copy" say-err else "the recovery copy dropped" say end
            pa @ pn @ str_free ret
        end
        pa @ pn @ rec-read not if drop 2drop pa @ pn @ str_free "no recovery copy" say-err ret end
        with pid ta tn in
            ctb 0 tlen ta @ tn @ tb_replace
            0 cpos! set-want
            ta @ tn @ str_free
            "recovered (:w writes it, u takes it back)" say
        end
        pa @ pn @ str_free
    end
end

#buf-reload [* | buf] -> [*]
# The buffer's file read again (its changes dropped), the current
# window's cursor kept on its line.
word buf-reload
    with b in
        b @ Buf.tb@ tb_path str_copy b @ cbuf == if cline else 0 end
        with a n l in
            b @ a @ n @ tb_open drop buf-retext
            a @ n @ str_free
            b @ cbuf == if l @ nlines 1 - min 0 max first-nonblank cpos! set-want end
        end
        g_group_tb 0 !
    end
end

#disk-check [* | buf] -> [*]
# A file's buffer whose file something else wrote: read again when it has
# no changes of its own, else a warning.
word disk-check
    with b in
        b @ 0 == if ret end
        b @ term? b @ dir? or if ret end
        b @ Buf.tb@ tb_changed_on_disk? not if ret end
        b @ Buf.tb@ tb_path is_file? not if ret end
        b @ Buf.tb@ tb_modified? if
            b @ buf-name "the file changed on disk: " 2swap str_cat " (:e! reads it, :w! writes over it)" str_cat say-err-str ret
        end
        b @ buf-reload
        b @ buf-name "read again (it changed on disk): " 2swap str_cat say-str
    end
end

#disk-check-all [*] -> [*]
# disk-check on the buffers the windows show.
word disk-check-all
    all-wins
    with ws in ws @ da_len upto ws @ swap da_get Win.buf@ disk-check end end
end

#ex-edit [*] -> [*]
# :e FILE: the file in the window (:e! reads the file again).
word ex-edit
    ex-arg nip 0 == if
        cbuf dir? if cbuf dup Buf.dir@ over Buf.dirn@ str_copy 2dup >r >r dir-load drop r> r> str_free ret end
        ctb tb_path nip 0 == if "no file name" say-err ret end
        g_bang @ not ctb tb_modified? and if "no write since last change (:e! drops the changes)" say-err ret end
        cbuf buf-reload
        ret
    end
    ex-arg "#" streq if c-alternate ret end
    g_bang @ not modified-elsewhere? and if "no write since last change (add ! to override)" say-err ret end
    ex-arg buf-open
    g_win @ swap win-show
    g_group_tb 0 !
end

#ex-split [* | kind] -> [*]
# :sp and :vs: the window split, the file (or this buffer) in the new one.
word ex-split
    g_vert @ if drop NK_COLS end
    dup win-room? not if drop "not enough room" say-err ret end
    ex-arg nip 0 > if ex-arg buf-open else cbuf end
    win-split
end

#ex-resize [*] -> [*]
# :res [N]: the window's height made N lines, +N and -N grown and shrunk by
# N, without N as high as it goes; the width, after :vert.
word ex-resize
    g_vert @ if NK_COLS else NK_ROWS end
    with ax in
        ex-arg
        with a n in
            n @ 0 == if ax @ 100000 win-resize ret end
            a @ n @ parse_int not if drop "resize: a number" say-err ret end
            a @ c@ 43 == a @ c@ 45 == or if ax @ swap win-grow ret end
            ax @ swap 0 max win-resize
        end
    end
end

#ex-vert [*] -> [*]
# :vert CMD: the command, side by side: :vert sp splits as :vs does, :vert
# res sizes the width.
word ex-vert
    ex-arg dup 0 == if 2drop "vert: a command" say-err ret end
    str_copy
    with a n in
        g_vert 1 ! a @ n @ ex-run g_vert 0 !
        a @ n @ str_free
    end
end

#buf-named [*, addr | len] -> [* | index]
# The buffer whose name has the text in it (the one whose name it is, when
# more do): its index; -1 for none, -2 when more than one have it.
word buf-named
    -1
    with a n found in
        g_bufs @ da_len upto
            with i in
                g_bufs @ i @ da_get buf-name
                2dup a @ n @ streq if 2drop i @ ret end
                a @ n @ contains? if
                    found @ -1 == if found i @ ! else found -2 ! end
                end
            end
        end
        found @
    end
end

#ex-buffer [* | how] -> [*]
# :bn (1), :bp (-1), :b N or :b NAME (0: the buffer with the number, or
# the one whose name has the text in it).
word ex-buffer
    with h in
        h @ 0 == if
            ex-arg
            with a n in
                n @ 0 == if "a buffer's number or name" say-err ret end
                a @ n @ "#" streq if c-alternate ret end
                a @ n @ parse_int if
                    dup 1 < over g_bufs @ da_len > or if drop "no buffer " a @ n @ str_cat say-err-str ret end
                    1 -
                else
                    drop a @ n @ buf-named
                    dup -1 == if drop "no buffer matches " a @ n @ str_cat say-err-str ret end
                    dup -2 == if drop "more than one buffer matches " a @ n @ str_cat say-err-str ret end
                end
                g_win @ g_bufs @ rot da_get win-show
            end
            ret
        end
        g_bufs @ cbuf da_find
        h @ +
        g_bufs @ da_len + g_bufs @ da_len %
        g_win @ g_bufs @ rot da_get win-show
    end
end

#ls-mark [* | buf] -> [*, addr | len]
# :ls's mark of the buffer: % the window's, # its alternate.
word ls-mark
    dup cbuf == if drop "%" ret end
    g_win @ Win.alt@ == if "#" ret end
    " "
end

#ex-ls [*] -> [*]
# :ls: the buffers, the current one marked.
word ex-ls
    64 strbuf_new
    g_bufs @ da_len upto
        with i in
            i @ 0 > if "  " strbuf_append end
            i @ 1 + strbuf_append_int
            g_bufs @ i @ da_get
            with b in
                b @ ls-mark strbuf_append
                b @ Buf.tb@ tb_modified? if "+" else " " end strbuf_append
                b @ buf-name strbuf_append
            end
        end
    end
    strbuf_detach say-str
end

#opt-id [*, addr | len] -> [* | id]
# The option the name (or its short name) is: 1 to OPT_COUNT, 0 for none.
word opt-id
    with a n in
        a @ n @ "expandtab" streq a @ n @ "et" streq or if 1 ret end
        a @ n @ "number" streq a @ n @ "nu" streq or if 2 ret end
        a @ n @ "autoindent" streq a @ n @ "ai" streq or if 3 ret end
        a @ n @ "hlsearch" streq a @ n @ "hls" streq or if 4 ret end
        a @ n @ "incsearch" streq a @ n @ "is" streq or if 5 ret end
        a @ n @ "ignorecase" streq a @ n @ "ic" streq or if 6 ret end
        a @ n @ "smartcase" streq a @ n @ "scs" streq or if 7 ret end
        a @ n @ "check" streq if 8 ret end
        a @ n @ "stack" streq if 9 ret end
        a @ n @ "git" streq if 10 ret end
        a @ n @ "mouse" streq if 11 ret end
        a @ n @ "tabstop" streq a @ n @ "ts" streq or if 12 ret end
        a @ n @ "shiftwidth" streq a @ n @ "sw" streq or if 13 ret end
        a @ n @ "clipboard" streq a @ n @ "cb" streq or if 14 ret end
        a @ n @ "lsp" streq if 15 ret end
        a @ n @ "l2lsp" streq if 16 ret end
        a @ n @ "hints" streq if 17 ret end
        a @ n @ "semantic" streq if 18 ret end
        a @ n @ "stackhints" streq if 19 ret end
        a @ n @ "stackline" streq if 20 ret end
        a @ n @ "wordkinds" streq if 21 ret end
        0
    end
end

#opt-name [* | id] -> [*, addr | len]
word opt-name
    dup 1 == if drop "expandtab" ret end
    dup 2 == if drop "number" ret end
    dup 3 == if drop "autoindent" ret end
    dup 4 == if drop "hlsearch" ret end
    dup 5 == if drop "incsearch" ret end
    dup 6 == if drop "ignorecase" ret end
    dup 7 == if drop "smartcase" ret end
    dup 8 == if drop "check" ret end
    dup 9 == if drop "stack" ret end
    dup 10 == if drop "git" ret end
    dup 11 == if drop "mouse" ret end
    dup 12 == if drop "tabstop" ret end
    dup 13 == if drop "shiftwidth" ret end
    dup 14 == if drop "clipboard" ret end
    dup 15 == if drop "lsp" ret end
    dup 16 == if drop "l2lsp" ret end
    dup 17 == if drop "hints" ret end
    dup 18 == if drop "semantic" ret end
    dup 19 == if drop "stackhints" ret end
    dup 20 == if drop "stackline" ret end
    dup 21 == if drop "wordkinds" ret end
    drop ""
end

#opt-var [* | id] -> [* | var]
# The variable that holds the option.
word opt-var
    dup 1 == if drop g_expand ret end
    dup 2 == if drop g_number ret end
    dup 3 == if drop g_autoindent ret end
    dup 4 == if drop g_hls ret end
    dup 5 == if drop g_incsearch ret end
    dup 6 == if drop g_ic ret end
    dup 7 == if drop g_scs ret end
    dup 8 == if drop g_autocheck ret end
    dup 9 == if drop g_showstack ret end
    dup 10 == if drop g_git ret end
    dup 11 == if drop g_mouse ret end
    dup 12 == if drop g_tabstop ret end
    dup 13 == if drop g_sw ret end
    dup 14 == if drop g_clip_unnamed ret end
    dup 15 == if drop g_lsp_on ret end
    dup 16 == if drop g_lsp_l2 ret end
    dup 17 == if drop g_lsp_hints ret end
    dup 18 == if drop g_lsp_sem ret end
    dup 19 == if drop g_stackhints ret end
    dup 20 == if drop g_stackline ret end
    dup 21 == if drop g_wordkinds ret end
    drop 0
end

#opt-at [* | i] -> [* | id]
# The option listed i-th in the help: tabstop and shiftwidth first, then
# the others as numbered.
word opt-at
    dup 2 < if 12 + ret end
    dup 13 < if 1 - ret end
    dup 13 == if drop 14 ret end
    1 +
end

#opt-short [* | id] -> [*, addr | len]
# The option's short name (its name when it has none).
word opt-short
    dup 1 == if drop "et" ret end
    dup 2 == if drop "nu" ret end
    dup 3 == if drop "ai" ret end
    dup 4 == if drop "hls" ret end
    dup 5 == if drop "is" ret end
    dup 6 == if drop "ic" ret end
    dup 7 == if drop "scs" ret end
    dup 12 == if drop "ts" ret end
    dup 13 == if drop "sw" ret end
    dup 14 == if drop "cb" ret end
    opt-name
end

#opt-show-short [*, sb | id] -> [* | sb]
# opt-show with the short name.
word opt-show-short
    with sb i in
        i @ opt-kind
        with k in
            k @ 0 == if
                sb @ i @ opt-var @ not if "no" strbuf_append end i @ opt-short strbuf_append ret
            end
            sb @ i @ opt-short strbuf_append 61 strbuf_append_char
            k @ 1 == if i @ opt-var @ strbuf_append_int ret end
            i @ opt-var @ if "unnamed" strbuf_append end
        end
    end
end

#opt-kind [* | id] -> [* | kind]
# 0 on or off, 1 a number, 2 a word.
word opt-kind
    dup 12 == if drop 1 ret end
    dup 13 == if drop 1 ret end
    dup 14 == if drop 2 ret end
    drop 0
end

#opt-changed [* | id] -> [*]
# What an option changed sets off.
word opt-changed
    with i in
        i @ 4 == g_hls @ and if g_hls_on 1 ! end
        i @ 10 == if git-forget-all end
        i @ 11 == if g_mouse @ tui_mouse end
        i @ 15 == i @ 16 == or if lsp-reconsider end
        i @ 17 == i @ 18 == or if g_lsp_servers @ da_len upto g_lsp_servers @ swap da_get lsp-docs-dirty end lsp-arm end
    end
end

#opt-show [*, sb | id] -> [* | sb]
# "name=value", or "name" / "noname" for one on or off.
word opt-show
    with sb i in
        i @ opt-kind
        with k in
            k @ 0 == if
                sb @ i @ opt-var @ not if "no" strbuf_append end i @ opt-name strbuf_append ret
            end
            sb @ i @ opt-name strbuf_append 61 strbuf_append_char
            k @ 1 == if i @ opt-var @ strbuf_append_int ret end
            i @ opt-var @ if "unnamed" strbuf_append end
        end
    end
end

#opt-set1 [*, addr | len] -> [* | ok]
# One of :set's words: NAME (on, or shown for a number), noNAME, invNAME
# or NAME! (the other way), NAME? (shown), NAME=VALUE; an error said for
# one that is not an option.
word opt-set1
    with a n in
        # (name=value)
        a @ n @ 61 index_of_byte
        with eq in
            eq @ 0 > if
                a @ eq @ opt-id
                with i in
                    i @ 0 == i @ opt-kind 0 == or if "unknown option: " a @ eq @ str_cat say-err-str 0 ret end
                    a @ eq @ + 1 + n @ eq @ - 1 -
                    with va vn in
                        i @ opt-kind 1 == if
                            va @ vn @ parse_int not if drop "a number: " a @ n @ str_cat say-err-str 0 ret end
                            1 max 32 min i @ opt-var swap !
                        else
                            va @ vn @ "unnamed" streq va @ vn @ "unnamedplus" streq or i @ opt-var swap !
                        end
                    end
                    i @ opt-changed 1 ret
                end
            end
        end
        # (name? and name!)
        n @ 1 > if a @ n @ + 1 - c@ else 0 end
        with last in
            last @ 63 == if
                a @ n @ 1 - opt-id
                with i in
                    i @ 0 == if "unknown option: " a @ n @ 1 - str_cat say-err-str 0 ret end
                    32 strbuf_new i @ opt-show strbuf_detach say-str 1 ret
                end
            end
            last @ 33 == if a @ n @ 1 - opt-id else 0 end
            a @ n @ "inv" starts_with? if drop a @ 3 + n @ 3 - opt-id end
            with t in
                t @ if
                    t @ opt-kind 0 != if "not on or off: " a @ n @ str_cat say-err-str 0 ret end
                    t @ opt-var dup @ not ! t @ opt-changed 1 ret
                end
            end
        end
        a @ n @ opt-id
        with i in
            i @ if
                i @ opt-kind 0 == if i @ opt-var 1 ! i @ opt-changed 1 ret end
                32 strbuf_new i @ opt-show strbuf_detach say-str 1 ret
            end
        end
        a @ n @ "no" starts_with? if a @ 2 + n @ 2 - opt-id else 0 end
        with i in
            i @ if i @ opt-kind 0 == else 0 end if i @ opt-var 0 ! i @ opt-changed 1 ret end
        end
        "unknown option: " a @ n @ str_cat say-err-str 0
    end
end

#ex-set [*] -> [*]
# :set: the options as they are (:set alone); NAME, noNAME, NAME!,
# invNAME, NAME?, NAME=VALUE (see |options|).
word ex-set
    ex-arg nip 0 == if
        64 strbuf_new
        OPT_COUNT upto 1 + opt-show 10 strbuf_append_char end
        strbuf_detach 2dup popup str_free ret
    end
    ex-arg split_ws
    with parts in
        parts @ strlist_len upto
            parts @ swap strlist_get dup if opt-set1 drop else 2drop end
        end
        parts @ strlist_free
    end
end

#name-byte? [*, byte | later] -> [* | flag]
# Whether the byte goes on a command's name (a lowercase letter; after the
# first, also an uppercase one, a digit, - or _).
word name-byte?
    with c later in
        c @ 97 >= c @ 122 <= and if 1 ret end
        later @ not if 0 ret end
        c @ 65 >= c @ 90 <= and c @ 48 >= c @ 57 <= and or c @ 45 == or c @ 95 == or
    end
end

#ex-range [*] -> [*, first | last]
# The command's lines: its range, the cursor's line for none.
word ex-range
    g_ra @ 0 < if cline cline ret end
    g_ra @ g_rb @ min 0 max nlines 1 - min
    g_ra @ g_rb @ max 0 max nlines 1 - min
end

#s-part [*, addr, len, i, delim | sb] -> [* | i]
# A part of :s/re/text/ from i to the delimiter (not one after a
# backslash) into sb: \ before the delimiter dropped, other backslashes
# kept; where the part after the delimiter starts (len at the end).
word s-part
    with a n i d sb in
        begin
            i @ n @ >= if n @ ret end
            a @ i @ + c@
            with c in
                c @ d @ == if i @ 1 + ret end
                c @ 92 == i @ 1 + n @ < and if
                    a @ i @ + 1 + c@ d @ != if sb @ 92 strbuf_append_char drop end
                    sb @ a @ i @ + 1 + c@ strbuf_append_char drop
                    i i @ 2 + !
                else
                    sb @ c @ strbuf_append_char drop
                    i i @ 1 + !
                end
            end
        again
    end
end

#range-or-all [*] -> [*, first | last]
# The command's lines: its range, all of them for none.
word range-or-all
    g_ra @ 0 < if 0 nlines 1 - ret end
    ex-range
end

#lines-text [*, first | last] -> [*, addr | len]
# The lines with their newlines (a new string).
word lines-text
    with l1 l2 in
        ctb l1 @ lstart l2 @ 1 + nlines < if l2 @ 1 + lstart else tlen end l1 @ lstart - tb_slice
    end
end

#lines-replace [*, first, last, addr | len] -> [*]
# The lines (with their newlines) replaced by the text (lines too: a
# newline after the last added when the old ones had one).
word lines-replace
    with l1 l2 a n in
        l1 @ lstart l2 @ 1 + nlines < if l2 @ 1 + lstart else tlen end
        with s e in
            e @ s @ > if ctb e @ 1 - tb_byte 10 == else 0 end
            n @ 0 > if a @ n @ + 1 - c@ 10 != else 0 end and
            if
                ctb s @ e @ s @ - a @ n @ "\n" str_cat 2dup >r >r tb_replace r> r> str_free
            else
                ctb s @ e @ s @ - a @ n @ tb_replace
            end
        end
    end
end

#put-lines-after [*, line, addr | len] -> [*]
# The text put as lines below the line (-1: above the first), the cursor
# on the first of them.
word put-lines-after
    with l a n in
        n @ 0 == if ret end
        n @ 1 + strbuf_new a @ n @ strbuf_append
        a @ n @ + 1 - c@ 10 != if 10 strbuf_append_char end
        strbuf_detach
        with ta tn in
            l @ 1 +
            with tl in
                tl @ nlines >= if
                    tlen
                    with e in
                        e @ 0 > if ctb e @ 1 - tb_byte 10 != else 0 end if
                            e @ "\n" ins e @ 1 + ta @ tn @ 1 - ins
                        else
                            e @ ta @ tn @ ins
                        end
                    end
                else
                    tl @ lstart ta @ tn @ ins
                end
                tl @ nlines 1 - min first-nonblank cpos! set-want
            end
            ta @ tn @ str_free
        end
    end
end

#ex-read [*] -> [*]
# :r FILE: the file's lines below the cursor's (the range's last); :r !CMD
# (or :r!CMD) the command's output.
word ex-read
    ex-arg
    with a n in
        n @ 0 == if "r FILE or r !CMD" say-err ret end
        g_ra @ 0 < if cline else ex-range nip end
        with l in
            g_bang @ a @ c@ 33 == or if
                a @ c@ 33 == if a @ 1 + n @ 1 - else a @ n @ end sh-cmd
                "" cmd_stdin 30000 cmd_timeout
                dup cmd_output
                with c oa on code in
                    c @ cmd_free
                    code @ 0 < on @ 0 == and if oa @ on @ str_free "the command failed: " code @ strerror str_cat say-err-str ret end
                    l @ oa @ on @ put-lines-after
                    oa @ on @ str_free
                end
                ret
            end
            a @ n @ file_read not if
                strerror "cannot read " a @ n @ str_cat ": " str_cat 2swap str_cat say-err-str drop ret
            end
            with fa fn in
                l @ fa @ fn @ put-lines-after
                fa @ fn @ str_free
            end
        end
    end
end

#ex-bang [*] -> [*]
# :!CMD: the command in a terminal's window; :{range}!CMD: the lines given
# to the command and replaced by its output (:%!sort).
word ex-bang
    g_arg @ g_argn @
    with a n in
        n @ 0 == if "!CMD" say-err ret end
        g_ra @ 0 < if
            a @ n @ sh-cmd "[!] " a @ n @ str_cat term-start-named ret
        end
        ex-range
        with l1 l2 in
            l1 @ l2 @ lines-text
            with ta tn in
                a @ n @ sh-cmd ta @ tn @ cmd_stdin 30000 cmd_timeout
                ta @ tn @ str_free
            end
            dup cmd_capture
            with c oa on ea en code in
                c @ cmd_free
                code @ 0 < if
                    oa @ on @ str_free ea @ en @ str_free
                    code @ -110 == if "the command took too long" else "the command failed: " code @ strerror str_cat end
                    say-err-str ret
                end
                # (a command that failed and wrote nothing: the lines kept)
                code @ 0 != on @ 0 == and not if l1 @ l2 @ oa @ on @ lines-replace end
                oa @ on @ str_free
                l1 @ nlines 1 - min first-nonblank cpos! set-want
                en @ if ea @ en @ 10 split_char dup 0 strlist_get str_copy rot strlist_free say-err-str end
                ea @ en @ str_free
                en @ 0 == code @ 0 != and if "the command's exit code: " code @ int>str str_cat say-err-str end
            end
        end
    end
end

#ex-global [* | invert] -> [*]
# :g/re/CMD (:v/re/CMD and :g!, invert 1: the lines it does not match):
# CMD run on each line of the range (all of them without one) the regex
# matches, the cursor on it; without CMD the lines shown.
word ex-global
    g_bang @ if not end
    g_arg @ g_argn @
    with inv a n in
        n @ 2 < if "g/re/CMD" say-err ret end
        a @ c@
        with d in
            32 strbuf_new
            with pb in
                a @ n @ 1 d @ pb @ s-part
                with i in
                    pb @ strbuf_len 0 == if
                        g_search @ strbuf_len 0 == if pb @ strbuf_free "no previous pattern" say-err ret end
                        pb @ g_search @ strbuf_str strbuf_append drop
                    end
                    pb @ strbuf_str 2dup search-flags REGEX_MULTILINE - vre-compile
                    pb @ strbuf_free
                    dup 0 == if drop pat-error say-err ret end
                    a @ i @ + n @ i @ - str_copy
                    range-or-all 16 da_new
                    with re ca cn l1 l2 marks in
                        l2 @ 1 + l1 @ - upto
                            l1 @ +
                            with l in
                                l @ ltext 2dup re @ -rot regex_search -rot str_free
                                inv @ if not end
                                if marks ctb l @ lstart 0 tb_mark_new push end
                            end
                        end
                        re @ regex_free
                        marks @ da_len 0 == if "pattern not found" say-err
                        else
                            cn @ 0 == if
                                # (no command: the lines shown)
                                256 strbuf_new
                                with sb in
                                    marks @ da_len upto
                                        marks @ swap da_get tb_mark_pos line-of
                                        with l in
                                            sb @ l @ 1 + strbuf_append_int 32 strbuf_append_char drop
                                            l @ ltext 2dup sb @ -rot strbuf_append drop str_free
                                            sb @ 10 strbuf_append_char drop
                                        end
                                    end
                                    sb @ strbuf_detach 2dup popup str_free
                                end
                            else
                                -1
                                with last in
                                    marks @ da_len upto
                                        marks @ swap da_get tb_mark_pos
                                        with p in
                                            p @ last @ != if
                                                last p @ !
                                                p @ line-of lstart cpos!
                                                g_ra -1 ! g_rb -1 !
                                                ca @ cn @ ex-run
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        marks @ da_len upto marks @ swap da_get ctb swap tb_mark_free end
                        marks @ da_free
                        ca @ cn @ str_free
                        clamp-normal set-want
                    end
                end
            end
        end
    end
end

#sort-num [*, addr | len] -> [* | n]
# The number the text starts with (a - first: negative).
word sort-num
    with a n in
        0 0
        with i neg in
            n @ 0 > if a @ c@ 45 == if neg 1 ! i 1 ! end end
            0
            while i @ n @ < if a @ i @ + c@ dup 48 >= swap 57 <= and else 0 end do
                10 * a @ i @ + c@ 48 - + i i @ 1 + !
            end
            neg @ if 0 swap - end
        end
    end
end

#sort-key-num [*, addr | len] -> [* | n]
# The first number in the line (the least there is for none: such lines
# first).
word sort-key-num
    with a n in
        0
        with i in
            while i @ n @ < do
                a @ i @ + c@ dup 48 >= swap 57 <= and if
                    i @ 0 > if a @ i @ + 1 - c@ 45 == else 0 end if i i @ 1 - ! end
                    a @ i @ + n @ i @ - sort-num ret
                end
                i i @ 1 + !
            end
        end
        0 1 62 shl -
    end
end

#sort-cmp [*, p | q] -> [* | order]
# :sort's order of two lines (string list entries): by their first
# numbers (n), case ignored (i), else by bytes.
word sort-cmp
    with p q in
        g_sort_how @ 1 band if
            p @ @ p @ 8 + @ sort-key-num q @ @ q @ 8 + @ sort-key-num
            2dup < if 2drop -1 ret end > if 1 ret end
            0 ret
        end
        g_sort_how @ 2 band if
            p @ @ p @ 8 + @ str_copy to_lower! q @ @ q @ 8 + @ str_copy to_lower!
            with a1 n1 a2 n2 in
                a1 @ n1 @ a2 @ n2 @ strcmp
                a1 @ n1 @ str_free a2 @ n2 @ str_free
            end
            ret
        end
        p @ @ p @ 8 + @ q @ @ q @ 8 + @ strcmp
    end
end

#ex-sort [*] -> [*]
# :[range]sort[!] [n] [i] [u]: the lines (all without a range) sorted: by
# their first number (n), case ignored (i), the same ones once (u), the
# other way (!).
word ex-sort
    g_sort_how 0 !
    ex-arg
    with a n in
        n @ upto a @ + c@
            dup 110 == if g_sort_how g_sort_how @ 1 bor ! end
            dup 105 == if g_sort_how g_sort_how @ 2 bor ! end
            117 == if g_sort_how g_sort_how @ 4 bor ! end
        end
    end
    range-or-all
    with l1 l2 in
        l2 @ l1 @ <= if ret end
        strlist_new
        l2 @ l1 @ - 1 + upto l1 @ + ltext strlist_push end
        with sl in
            sl @ da_data sl @ strlist_len 16 q( sort-cmp ) sort_records
            sl @ strlist_len 64 * strbuf_new
            sl @ strlist_len
            with sb k in
                k @ upto
                    g_bang @ if k @ 1 - swap - end
                    with i in
                        # (u: one of each, the ones after it the same in the order)
                        g_sort_how @ 4 band i @ 0 > and if
                            g_bang @ if i @ 1 + else i @ 1 - end
                            sl @ da_data swap 16 * + sl @ da_data i @ 16 * + sort-cmp 0 ==
                        else 0 end
                        g_bang @ g_sort_how @ 4 band and i @ k @ 1 - < and if
                            drop sl @ da_data i @ 1 + 16 * + sl @ da_data i @ 16 * + sort-cmp 0 ==
                        end
                        not if sb @ sl @ i @ strlist_get strbuf_append 10 strbuf_append_char drop end
                    end
                end
                l1 @ l2 @ sb @ strbuf_str lines-replace
                sb @ strbuf_free
            end
            sl @ strlist_len upto sl @ swap strlist_get str_free end
            sl @ strlist_free
        end
        l1 @ first-nonblank cpos! set-want
    end
end

#run-keys [* | keys] -> [*]
# The keys run as typed (as a macro is: an error stops them), then what
# they left half done ended, as Esc ends it.
word run-keys
    g_play_depth @ 100 >= if drop "macros nested too deep" say-err ret end
    with keys in
        g_play_depth g_play_depth @ 1 + ! g_failed 0 !
        keys @ da_len upto g_failed @ if drop else keys @ swap da_get handle end end
        g_play_depth g_play_depth @ 1 - !
        g_mode @ M_NORMAL != if TUI_KEY_ESC handle end
        g_mode @ M_NORMAL != if TUI_KEY_ESC handle end
        reset-op
    end
end

#ex-normal [*] -> [*]
# :[range]normal KEYS: the keys (written as maps write them: <Esc>, <CR>)
# run in normal mode, once on each line of the range (at its start).
word ex-normal
    ex-arg dup 0 == if 2drop "normal KEYS" say-err ret end
    parse-keys
    # (:normal! with no map applying to the keys)
    g_bang @ dup g_noremap @ + g_noremap swap ! swap
    with nb keys in
        g_ra @ 0 < if
            keys @ run-keys
        else
            ex-range 16 da_new
            with l1 l2 marks in
                l2 @ l1 @ - 1 + upto l1 @ + lstart marks ctb rot 0 tb_mark_new push end
                marks @ da_len upto
                    marks @ swap da_get tb_mark_pos line-of lstart cpos!
                    keys @ run-keys
                end
                marks @ da_len upto marks @ swap da_get ctb swap tb_mark_free end
                marks @ da_free
            end
        end
        keys @ da_free
        g_noremap g_noremap @ nb @ - !
    end
end

#ex-repeat [*] -> [*]
# @: : the last command line again (count times).
word ex-repeat
    g_hist @ strlist_len 0 == if "no command line yet" say-err ret end
    g_hist @ dup strlist_len 1 - strlist_get str_copy
    count1 g_count 0 !
    with a n k in
        k @ upto drop a @ n @ ex-run end
        a @ n @ str_free
    end
end

#s-put [*, sb | c] -> [* | sb]
# A byte of the replacement, its case as \u \l \U \L said.
word s-put
    with sb c in
        g_sx_one @ if
            g_sx_one @ 1 == if c @ char_upper else c @ char_lower end c swap !
            g_sx_one 0 !
        else
            g_sx_all @ 1 == if c c @ char_upper ! end
            g_sx_all @ 2 == if c c @ char_lower ! end
        end
        sb @ c @ strbuf_append_char
    end
end

#s-group [*, re, text, sb | i] -> [*]
# The match's group i into sb (none when it took no part).
word s-group
    with re t sb i in
        re @ i @ regex_group
        with s e in
            s @ 0 < if ret end
            e @ s @ - upto s @ + t @ + c@ sb @ swap s-put drop end
        end
    end
end

#s-expand [*, re, text | sb] -> [*]
# The replacement for the match (in text) into sb: & and \0 the match, \1
# ... \9 its groups, \r \n a new line, \t a tab, \u \l the next byte's
# case, \U \L the case until \E (or \e).
word s-expand
    with re t sb in
        g_sx_one 0 ! g_sx_all 0 !
        g_sub_rep @ strbuf_str
        with a n in
            0
            with i in
                while i @ n @ < do
                    a @ i @ + c@
                    with c in
                        i i @ 1 + !
                        c @ 38 == if re @ t @ sb @ 0 s-group continue end
                        c @ 92 == i @ n @ < and if
                            a @ i @ + c@ i i @ 1 + !
                            with e in
                                e @ 48 >= e @ 57 <= and if re @ t @ sb @ e @ 48 - s-group continue end
                                e @ 117 == if g_sx_one 1 ! continue end
                                e @ 108 == if g_sx_one 2 ! continue end
                                e @ 85 == if g_sx_all 1 ! continue end
                                e @ 76 == if g_sx_all 2 ! continue end
                                e @ 69 == e @ 101 == or if g_sx_all 0 ! g_sx_one 0 ! continue end
                                e @ 114 == e @ 110 == or if sb @ 10 strbuf_append_char drop continue end
                                e @ 116 == if sb @ 9 strbuf_append_char drop continue end
                                sb @ e @ s-put drop
                            end
                            continue
                        end
                        sb @ c @ s-put drop
                    end
                end
            end
        end
    end
end

#sub-delim? [* | c] -> [* | flag]
# Whether :s takes c as its delimiter (not a letter, digit, space, \ " | &).
word sub-delim?
    dup 32 <= over 92 == or over 34 == or over 124 == or over 38 == or if drop 0 ret end
    dup 48 >= over 57 <= and if drop 0 ret end
    dup 65 >= over 90 <= and if drop 0 ret end
    dup 97 >= swap 122 <= and not
end

#sub-flag [* | c] -> [* | bit]
# A flag's bit: g 1, i 2, I 4, c 8, n 16, e 32 (r 0: taken, does nothing);
# -1 for another byte.
word sub-flag
    dup 103 == if drop 1 ret end
    dup 105 == if drop 2 ret end
    dup 73 == if drop 4 ret end
    dup 99 == if drop 8 ret end
    dup 110 == if drop 16 ret end
    dup 101 == if drop 32 ret end
    dup 114 == over 32 == or if drop 0 ret end
    drop -1
end

#sub-flags [*, addr | len] -> [* | ok]
# :s's flags after its parts (& first: the last ones kept, more added),
# then a count: the lines from the range's last (g_sub_count, 0 for none).
word sub-flags
    with a n in
        g_sub_count 0 !
        0
        with i in
            n @ 0 > if a @ c@ 38 == else 0 end if i 1 ! else g_sub_flags 0 ! end
            while i @ n @ < do
                a @ i @ + c@
                with c in
                    c @ 48 >= c @ 57 <= and if
                        a @ i @ + n @ i @ - parse_int not if drop "a count after the flags" say-err 0 ret end
                        g_sub_count swap ! 1 ret
                    end
                    c @ sub-flag
                    dup 0 < if drop "unknown flag: " a @ i @ + n @ i @ - str_cat say-err-str 0 ret end
                    g_sub_flags g_sub_flags @ rot bor !
                end
                i i @ 1 + !
            end
            1
        end
    end
end

#sub-parse [*, addr | len] -> [*, addr | len]
# /re/text/ (the delimiter its first byte) into g_sub_re and g_sub_rep (~
# in text the last one's text; an empty re the last search's); what
# follows, the flags.
word sub-parse
    with a n in
        a @ c@
        with d in
            32 strbuf_new 32 strbuf_new
            with pb rb in
                a @ n @ 1 d @ pb @ s-part
                a @ n @ rot d @ rb @ s-part
                with i in
                    # (~: the last replacement; \~ itself)
                    g_sub_prev @ strbuf_reset drop
                    rb @ strbuf_str
                    with ra rn in
                        0
                        with j in
                            while j @ rn @ < do
                                ra @ j @ + c@
                                dup 92 == j @ 1 + rn @ < and if
                                    drop g_sub_prev @ ra @ j @ + 2 strbuf_append drop j j @ 2 + ! continue
                                end
                                dup 126 == if drop g_sub_prev @ g_sub_rep @ strbuf_str strbuf_append drop j j @ 1 + ! continue end
                                g_sub_prev @ swap strbuf_append_char drop
                                j j @ 1 + !
                            end
                        end
                    end
                    g_sub_rep @ strbuf_reset g_sub_prev @ strbuf_str strbuf_append drop
                    rb @ strbuf_free
                    pb @ strbuf_len if
                        g_sub_re @ strbuf_reset pb @ strbuf_str strbuf_append drop
                        g_search @ strbuf_reset pb @ strbuf_str strbuf_append drop g_sdir 1 !
                    else
                        g_search @ strbuf_len 0 == if pb @ strbuf_free "no previous pattern" say-err 0 0 ret end
                        g_sub_re @ strbuf_reset g_search @ strbuf_str strbuf_append drop
                    end
                    pb @ strbuf_free
                    g_sub_set 1 !
                    a @ i @ + n @ i @ -
                end
            end
        end
    end
end

#sub-compile [*, addr | len] -> [* | re]
# The pattern compiled for :s (^ $ at each line; i, I the case; 0 said).
word sub-compile
    2dup search-flags
    g_sub_flags @ 2 band if REGEX_ICASE bor end
    g_sub_flags @ 4 band if REGEX_ICASE bnot band end
    vre-compile
    dup 0 == if pat-error say-err end
end

#sub-range [*] -> [*, first | last]
# :s's lines: the range (the cursor's line without one), or with a count
# that many from its last.
word sub-range
    ex-range
    g_sub_count @ 0 > if nip dup g_sub_count @ + 1 - nlines 1 - min end
end

#sub-say [*, count, lines | matched] -> [*]
# How many: always for n, else past two.
word sub-say
    with c l m in
        m @ not c @ 2 <= and if ret end
        64 strbuf_new c @ strbuf_append_int
        m @ if " match" else " substitution" end strbuf_append
        c @ 1 != if m @ if "es" else "s" end strbuf_append end
        " on " strbuf_append l @ strbuf_append_int " line" strbuf_append l @ 1 != if "s" strbuf_append end
        strbuf_detach say-str
    end
end

#last-nl-cut [*, addr, len | last] -> [*, addr | len]
# The text of lines to last without the buffer's last newline when last
# is its last line (a pattern's \n does not take it).
word last-nl-cut
    with a n l in
        a @ n @
        l @ nlines 1 - >= n @ 0 > and if a @ n @ + 1 - c@ 10 == if 1 - end end
    end
end

#text-lines [*, addr, from, to | line] -> [* | line]
# The line counted on over the new lines from from to to.
word text-lines
    with a f t l in
        t @ f @ - 0 max upto f @ + a @ + c@ 10 == if l l @ 1 + ! end end
        l @
    end
end

#sub-all [*, re, first | last] -> [*]
# Every match of the lines (each line's first without g) replaced, or only
# counted with n: one change from the last match back to the first, so the
# marks between keep their places.
word sub-all
    with re l1 l2 in
        l1 @ lstart
        l1 @ l2 @ lines-text l2 @ last-nl-cut
        with base ta tn in
            16 da_new 0 0 0 -1 0 0
            with edits pos cnt nl lastl lp li in
                begin
                    pos @ tn @ > if break end
                    re @ ta @ tn @ pos @ regex_search_from not if break end
                    re @ 0 regex_group
                    with s e in
                        # (past the range's last newline: the next line's)
                        s @ tn @ == tn @ 0 > and if ta @ tn @ + 1 - c@ 10 == if break end end
                        ta @ lp @ s @ li @ text-lines li swap ! lp s @ !
                        g_sub_flags @ 1 band not li @ lastl @ == and if
                            # (this line done: on at the next)
                            s @ while dup tn @ < if ta @ over + c@ 10 != else 0 end do 1 + end 1 +
                            pos swap ! continue
                        end
                        cnt cnt @ 1 + !
                        li @ lastl @ != if nl nl @ 1 + ! lastl li @ ! end
                        g_sub_flags @ 16 band not if
                            64 strbuf_new
                            with sb in
                                re @ ta @ sb @ s-expand
                                edits s @ push edits e @ push edits sb @ push
                            end
                        end
                        e @ s @ == if s @ 1 + else e @ end pos swap !
                    end
                again
                ta @ tn @ str_free
                cnt @ 0 == if
                    edits @ da_free
                    g_sub_flags @ 32 band not if "pattern not found: " g_sub_re @ strbuf_str str_cat say-err-str end
                    ret
                end
                0 -1
                with delta cur in
                    # (first to last, each at its place moved by the ones
                    # before)
                    edits @ da_len 3 / upto 3 *
                        with k in
                            edits @ k @ da_get base @ + delta @ +
                            edits @ k @ 1 + da_get base @ + delta @ +
                            edits @ k @ 2 + da_get
                            with s e sb in
                                ctb s @ e @ s @ - sb @ strbuf_str tb_replace
                                delta delta @ sb @ strbuf_len + e @ s @ - - !
                                cur s @ !
                                sb @ strbuf_free
                            end
                        end
                    end
                    cur @ 0 >= if cur @ line-of first-nonblank cpos! end
                end
                edits @ da_free
                cnt @ nl @ g_sub_flags @ 16 band sub-say
            end
        end
    end
end

#sc-done [*] -> [*]
# :s's confirming ends: its changes one undo step, the count said.
word sc-done
    g_sc_re @ regex_free g_sc_re 0 !
    g_sc_grp @ if ctb tb_group_end g_sc_grp 0 ! end
    g_msg @ strbuf_reset drop
    g_sc_cnt @ 0 > if g_sc_cnt @ g_sc_nl @ 0 sub-say end
    clamp-normal set-want
end

#sc-apply [*] -> [*]
# The match g_sc_s..g_sc_e replaced by g_sc_rep; on after it.
word sc-apply
    g_sc_grp @ not if ctb tb_group_begin g_sc_grp 1 ! end
    g_sc_s @ g_sc_e @ g_sc_rep @ strbuf_str
    with s e ra rn in
        ctb s @ e @ text-nl-count
        ctb s @ e @ s @ - ra @ rn @ tb_replace
        ra @ rn @ 10 count_byte swap - g_sc_l2 swap g_sc_l2 @ + !
        g_sc_cnt g_sc_cnt @ 1 + !
        s @ line-of g_sc_lastl @ != if g_sc_nl g_sc_nl @ 1 + ! end
        s @ rn @ + dup line-of g_sc_lastl swap !
        rn @ 0 == e @ s @ == and if 1 + end
        g_sc_pos swap !
    end
end

#text-nl-count [*, tb, from | to] -> [* | n]
# The new lines in the text from from to to.
word text-nl-count
    with tb f t in
        0 t @ f @ - upto f @ + tb @ swap tb_byte 10 == if 1 + end end
    end
end

#sc-next [*] -> [*]
# :s's next match asked about (each replaced at once after a); the end
# when there is none.
word sc-next
    begin
        g_sc_pos @ tlen > if sc-done ret end
        g_sc_pos @ line-of g_sc_l2 @ > if sc-done ret end
        g_sc_pos @ line-of
        with l0 in
            l0 @ lstart
            l0 @ g_sc_l2 @ nlines 1 - min lines-text g_sc_l2 @ last-nl-cut
        end
        with base ta tn in
            g_sc_re @ ta @ tn @ g_sc_pos @ base @ - 0 max regex_search_from not if
                ta @ tn @ str_free sc-done ret
            end
            g_sc_re @ 0 regex_group base @ + swap base @ + swap
            with s e in
                s @ line-of
                with l in
                    l @ g_sc_l2 @ > s @ tlen == or if ta @ tn @ str_free sc-done ret end
                    g_sub_flags @ 1 band not l @ g_sc_lastl @ == and if
                        ta @ tn @ str_free
                        l @ 1 + nlines >= if sc-done ret end
                        g_sc_pos l @ 1 + lstart !
                        continue
                    end
                    g_sc_rep @ strbuf_reset drop
                    g_sc_re @ ta @ g_sc_rep @ s-expand
                    ta @ tn @ str_free
                    g_sc_s s @ ! g_sc_e e @ !
                    g_sc_all @ if sc-apply continue end
                    s @ cpos! set-want
                    64 strbuf_new "replace with " strbuf_append g_sc_rep @ strbuf_str strbuf_append
                    " (y/n/a/q/l)?" strbuf_append strbuf_detach say-str
                    ret
                end
            end
        end
    again
end

#sc-key [* | key] -> [*]
# A key while :s confirms: y replaces, n leaves it, a replaces it and the
# rest, l replaces it and stops, q and Esc stop.
word sc-key
    with k in
        k @ 121 == if sc-apply sc-next ret end
        k @ 110 == if
            g_sc_s @ line-of g_sc_lastl swap !
            g_sc_e @ g_sc_s @ == if g_sc_e @ 1 + else g_sc_e @ end g_sc_pos swap !
            sc-next ret
        end
        k @ 97 == if g_sc_all 1 ! sc-apply sc-next ret end
        k @ 108 == if sc-apply sc-done ret end
        k @ 113 == k @ TUI_KEY_ESC == or k @ 3 == or if sc-done ret end
    end
end

#sub-run [* | re] -> [*]
# The compiled pattern over :s's lines, as its flags say (c: each match
# asked about).
word sub-run
    with re in
        sub-range
        with l1 l2 in
            g_sub_flags @ 8 band g_sub_flags @ 16 band not and if
                # (a first match to ask about, or not found)
                l1 @ l2 @ lines-text l2 @ last-nl-cut
                with ta tn in
                    re @ ta @ tn @ regex_search
                    ta @ tn @ str_free
                end
                not if
                    re @ regex_free
                    g_sub_flags @ 32 band not if "pattern not found: " g_sub_re @ strbuf_str str_cat say-err-str end
                    ret
                end
                g_sc_re re @ ! g_sc_pos l1 @ lstart ! g_sc_l2 l2 @ !
                g_sc_lastl -1 ! g_sc_cnt 0 ! g_sc_nl 0 ! g_sc_all 0 ! g_sc_grp 0 !
                sc-next
                ret
            end
            re @ l1 @ l2 @ sub-all
            re @ regex_free
        end
        clamp-normal set-want
    end
end

#sub-init [*] -> [*]
# :s's state made the first time.
word sub-init
    g_sub_re @ if ret end
    32 strbuf_new g_sub_re swap ! 32 strbuf_new g_sub_rep swap !
    32 strbuf_new g_sub_prev swap ! 32 strbuf_new g_sc_rep swap !
end

#sub-again [*, addr, len | search] -> [*]
# The last :s again, with the flags (& first: its flags and these), the
# last search's pattern for search.
word sub-again
    with a n srch in
        g_sub_set @ not if "no previous substitute" say-err ret end
        srch @ if
            g_search @ strbuf_len 0 == if "no previous pattern" say-err ret end
            g_sub_re @ strbuf_reset g_search @ strbuf_str strbuf_append drop
        end
        a @ n @ trim sub-flags not if ret end
        g_sub_re @ strbuf_str sub-compile dup 0 == if drop ret end
        sub-run
    end
end

#ex-subst [*] -> [*]
# :[range]s/re/text/[flags] [count]: the matches of the vim pattern re
# replaced; :s [flags] the last again.
word ex-subst
    sub-init
    ex-arg
    with a n in
        n @ 0 == if a @ n @ 0 sub-again ret end
        a @ c@ sub-delim? not if a @ n @ 0 sub-again ret end
        a @ n @ sub-parse
        over 0 == if 2drop ret end
        sub-flags not if ret end
        g_sub_re @ strbuf_str sub-compile dup 0 == if drop ret end
        sub-run
    end
end

#ex-amp [*] -> [*]
# :[range]&[&][flags] [count]: the last :s again (&&: with its flags).
word ex-amp sub-init ex-arg 0 sub-again end

#ex-tilde [*] -> [*]
# :[range]~[&][flags] [count]: the last :s again with the last search's
# pattern.
word ex-tilde sub-init ex-arg 1 sub-again end

#ex-wall [*] -> [* | ok]
# :wa: every changed buffer of a file written: 1 when they all were (an
# error said for one that was not, or that has no file).
word ex-wall
    1 0
    with ok n in
        g_bufs @ da_len upto
            g_bufs @ swap da_get
            with b in
                b @ Buf.name@ 0 == b @ Buf.tb@ tb_modified? and if
                    b @ Buf.tb@ tb_path nip 0 == if
                        "a changed buffer has no file (:w FILE in it)" say-err ok 0 !
                    else
                        b @ buf-write if n n @ 1 + ! else ok 0 ! end
                    end
                end
            end
        end
        ok @ if n @ int>str " written" str_cat say-str end
        ok @
    end
end

# ---------------------------------------------------------------------------
#  : commands on lines: :y :pu :m :t :j :le :ri :ce :retab
# ---------------------------------------------------------------------------

#ex-reg-count [*] -> [* | count]
# A command's [x] [count] (:d :y): register x the one the command uses
# (A-Z: appended to); the count, 0 without one, -1 for an error (said).
word ex-reg-count
    g_regsel -1 ! g_regapp 0 !
    ex-arg
    with a n in
        n @ 0 > if a @ c@ dup 48 < swap 57 > or else 0 end if
            a @ c@ dup 65 >= over 90 <= and g_regapp swap ! reg-index
            dup 0 < if drop "not a register: " a @ 1 str_cat say-err-str -1 ret end
            g_regsel swap !
            a a @ 1 + ! n n @ 1 - !
        end
        a @ n @ trim dup 0 == if 2drop 0 ret end
        parse_int not over 1 < or if drop "a count, 1 or more" say-err -1 ret end
    end
end

#ex-count-range [* | count] -> [*, first | last]
# The command's lines; with a count, count lines from its range's last.
word ex-count-range
    dup 0 > if ex-range nip tuck + 1 - nlines 1 - min ret end
    drop ex-range
end

#ex-yank [*] -> [*]
# :[range]y[ank] [x] [count]: the lines yanked (into register x); the
# cursor stays.
word ex-yank
    ex-reg-count dup 0 < if drop ret end
    ex-count-range cpos
    with l1 l2 p in
        g_op 121 ! l1 @ lstart l2 @ lstart MK_LINE apply-op
        p @ cpos! clamp-normal
    end
end

#ex-delete [*] -> [*]
# :[range]d [x] [count]: the lines deleted (into register x).
word ex-delete
    ex-reg-count dup 0 < if drop ret end
    ex-count-range
    with l1 l2 in l1 @ lstart l2 @ lstart MK_LINE g_op 100 ! apply-op end
end

#zero-line? [*] -> [* | flag]
# Whether the command's line is 0 (:0put, :0r): above the first.
word zero-line? g_ra @ 0 >= g_addr0 @ and g_rb @ 0 == and end

#lines-put [*, line, addr | len] -> [*]
# put-lines-after, the cursor on the last line put.
word lines-put
    with l a n in
        n @ 0 == if ret end
        l @ a @ n @ put-lines-after
        a @ n @ 10 count_byte a @ n @ + 1 - c@ 10 != if 1 + end
        l @ + nlines 1 - min first-nonblank cpos! set-want
    end
end

#ex-put [*] -> [*]
# :[line]pu[t] [x]: the register's text as lines below the line (the
# cursor's; above it with !, :0put above the first), the cursor on the
# last of them.
word ex-put
    g_regsel -1 !
    ex-arg trim
    with a n in
        n @ if
            a @ c@ reg-index dup 0 < if drop "not a register: " a @ n @ str_cat say-err-str ret end
            g_regsel swap !
        end
    end
    g_ra @ 0 < if cline else ex-range nip end
    g_bang @ zero-line? or if 1 - end
    zero-line? g_bang @ and if drop -1 end
    reg-get drop
    g_regsel -1 !
    with l a n in
        n @ 0 == if "the register is empty" say-err ret end
        # (a copy: the register's text may change as it goes in)
        a @ n @ str_copy
        with ca cn in l @ ca @ cn @ lines-put ca @ cn @ str_free end
    end
end

#ex-dest [*] -> [* | line]
# :m's and :t's address, the line the lines go below (-1: above the first,
# as 0 says); -2 for none, or one that is not an address (said).
word ex-dest
    ex-arg
    with a n in
        n @ 0 == if "an address: the line to put them below (0: above the first)" say-err -2 ret end
        g_addr0 0 !
        a @ n @ 0 parse-line-addr
        with l e in
            l @ -2 == if "mark not set" say-err -2 ret end
            e @ n @ < e @ 0 == or if "not an address: " a @ n @ str_cat say-err-str -2 ret end
            g_addr0 @ if l @ 1 - else l @ end -1 max
        end
    end
end

#ex-move [*] -> [*]
# :[range]m[ove] {address}: the lines moved below the address's line, the
# cursor on the last of them.
word ex-move
    ex-dest dup -2 == if drop ret end
    ex-range
    with d l1 l2 in
        d @ l1 @ >= d @ l2 @ < and if "the lines cannot go inside themselves" say-err ret end
        d @ l2 @ == d @ l1 @ 1 - == or if l2 @ first-nonblank cpos! set-want ret end
        l1 @ l2 @ lines-text
        with ta tn in
            l1 @ lstart l2 @ 1 + nlines < if l2 @ 1 + lstart else tlen end over - del
            d @ l2 @ > if d @ l2 @ l1 @ - 1 + - else d @ end
            ta @ tn @ lines-put
            ta @ tn @ str_free
        end
    end
end

#ex-copy [*] -> [*]
# :[range]t {address} and :co[py]: the lines copied below the address's
# line, the cursor on the last copy.
word ex-copy
    ex-dest dup -2 == if drop ret end
    ex-range lines-text
    with d ta tn in d @ ta @ tn @ lines-put ta @ tn @ str_free end
end

#ex-join [*] -> [*]
# :[range]j[oin][!] [count]: the lines joined as J joins them (the line
# and the next without a range of more than one); with ! nothing put
# between them, nothing taken away.
word ex-join
    ex-arg trim
    with a n in
        0 n @ if drop a @ n @ parse_int not over 1 < or if drop "a count, 1 or more" say-err ret end end
    end
    with k in
        g_ra @ 0 < if cline cline else ex-range end
        with l1 l2 in
            k @ if l2 @ l1 swap ! l1 @ k @ + 1 - l2 swap ! end
            l2 @ l1 @ == if l2 l1 @ 1 + ! end
            l2 @ nlines 1 - min l2 swap !
            l2 @ l1 @ <= if ret end
            l1 @ lstart cpos!
            g_bang @ if
                l2 @ l1 @ - upto drop l1 @ lend dup cpos! 1 del end
                clamp-normal
            else
                l2 @ l1 @ - 1 + g_count swap ! c-join g_count 0 !
            end
        end
    end
end

#line-indent! [*, line | width] -> [*]
# The line's indentation made width columns (tabs and spaces, as > makes
# it).
word line-indent!
    indent-text
    with l ia in_ in
        l @ lstart l @ first-nonblank l @ lstart - 0 max
        with s k in
            ia @ in_ @ s @ k @ slice 2dup >r >r streq r> r> str_free
            not if ctb s @ k @ ia @ in_ @ tb_replace end
        end
        ia @ in_ @ str_free
    end
end

#line-text-width [* | line] -> [* | width]
# The columns of the line's text after its indentation, without the spaces
# at its end.
word line-text-width
    dup ltext
    with l a n in
        n @
        while dup 0 > if a @ over + 1 - c@ dup 32 == swap 9 == or else 0 end do 1 - end
        a @ n @ rot off-col l @ indent-width -
        a @ n @ str_free
    end
end

#ex-align [* | how] -> [*]
# :[range]le[ft] [indent] (how 0), :ri[ght] [width] (1), :ce[nter]
# [width] (2): the lines' indentation made indent, or their text put at
# the width's end, or in its middle (80 columns without a width).
word ex-align
    ex-arg trim
    with h a n in
        h @ if 80 else 0 end
        n @ if drop a @ n @ parse_int not over 0 < or if drop "a number of columns" say-err ret end end
        ex-range
        with w l1 l2 in
            l2 @ 1 + l1 @ - upto
                l1 @ +
                with l in
                    h @ 0 == if l @ w @ line-indent! else
                        l @ line-text-width
                        with tw in
                            tw @ 0 > if
                                l @ w @ tw @ - h @ 2 == if 2 / end 0 max line-indent!
                            end
                        end
                    end
                end
            end
            l1 @ first-nonblank cpos! set-want
        end
    end
end

#retab-run [*, sb, from | to] -> [* | sb]
# White space from column from to column to, with tabstop's tabs (none
# with expandtab) and spaces.
word retab-run
    with sb c e in
        g_expand @ not if
            while c @ g_tabstop @ + c @ g_tabstop @ % - e @ <= do
                sb @ 9 strbuf_append_char drop
                c @ g_tabstop @ + c @ g_tabstop @ % - c swap !
            end
        end
        sb @ e @ c @ - sb-spaces
    end
end

#retab-line [*, line, new | all] -> [*]
# The line's runs of white space that have a tab (with all, of two spaces
# or more too) made again for the tabstop new, so that its text shows
# where it did with tabstop.
word retab-line
    with l nt all in
        l @ ltext
        with a n in
            n @ 16 + strbuf_new 0 0 0 0 0 0
            with sb i col start si tab sp in
                while i @ n @ <= do
                    i @ n @ < if a @ i @ + c@ dup 32 == swap 9 == or else 0 end if
                        tab @ sp @ or not if start col @ ! si i @ ! end
                        a @ i @ + c@ 9 == if tab 1 ! else sp sp @ 1 + ! end
                        col a @ n @ i @ col @ g-width col @ + !
                        i i @ 1 + !
                    else
                        tab @ sp @ or if
                            tab @ all @ sp @ 1 > and or if
                                g_tabstop @ g_tabstop nt @ ! sb @ start @ col @ retab-run drop g_tabstop swap !
                            else
                                sb @ a @ si @ + i @ si @ - strbuf_append drop
                            end
                            tab 0 ! sp 0 !
                        end
                        i @ n @ < if
                            a @ n @ i @ g-next
                            with e in
                                col a @ n @ i @ col @ g-width col @ + !
                                sb @ a @ i @ + e @ i @ - strbuf_append drop
                                i e @ !
                            end
                        else
                            i i @ 1 + !
                        end
                    end
                end
                sb @ strbuf_str a @ n @ streq not if
                    ctb l @ lstart n @ sb @ strbuf_str tb_replace
                end
                sb @ strbuf_free
            end
            a @ n @ str_free
        end
    end
end

#ex-retab [*] -> [*]
# :[range]ret[ab][!] [N]: the white space with tabs in the lines (all
# without a range) made again for tabstop N, the text where it showed
# (spaces alone too with !; only spaces with expandtab); tabstop is N
# then.
word ex-retab
    ex-arg trim
    with a n in
        g_tabstop @
        n @ if drop a @ n @ parse_int not over 1 < or over 32 > or if drop "tabstop: 1 to 32" say-err ret end end
    end
    range-or-all
    with nt l1 l2 in
        l2 @ 1 + l1 @ - upto l1 @ + nt @ g_bang @ retab-line end
        g_tabstop nt @ !
        clamp-normal
    end
end

# ---------------------------------------------------------------------------
#  : commands on marks, registers, the jump list, undo
# ---------------------------------------------------------------------------

#ex-mark [*] -> [*]
# :[line]ma[rk] {a-z} and :k{a-z}: the mark at the line's start (the
# cursor's line without one).
word ex-mark
    ex-arg trim
    with a n in
        n @ 1 != if "mark: a letter, a-z" say-err ret end
        a @ c@ dup 97 < swap 122 > or if "mark: a letter, a-z" say-err ret end
        a @ c@ g_ra @ 0 < if cline else ex-range nip end lstart mark-set-at
    end
end

#mark-row [*, sb, char | pos] -> [* | sb]
# :marks's line of the mark at pos: its name, line, column, the line's
# text.
word mark-row
    with sb c p in
        p @ line-of
        with l in
            sb @ 10 strbuf_append_char 32 strbuf_append_char c @ strbuf_append_char
            l @ 1 + int>str with na nn in 7 nn @ - 1 max sb-spaces na @ nn @ strbuf_append end
            p @ l @ lstart - int>str with na nn in 5 nn @ - 1 max sb-spaces na @ nn @ strbuf_append end
            32 strbuf_append_char
            l @ ltext with ta tn in ta @ tn @ trim 60 min strbuf_append ta @ tn @ str_free end
        end
    end
end

#ex-marks [*] -> [*]
# :marks [CHARS]: the marks set (those of CHARS), over the windows.
word ex-marks
    ex-arg
    with fa fn in
        32 strbuf_new "mark line  col text" strbuf_append 0
        with sb k in
            "'abcdefghijklmnopqrstuvwxyz<>"
            with ca cn in
                cn @ upto
                    ca @ swap + c@
                    with c in
                        fn @ 0 == fa @ fn @ c @ index_of_byte 0 >= or if
                            c @ mark-of
                            dup 0 >= if sb @ c @ rot mark-row drop k k @ 1 + ! else drop end
                        end
                    end
                end
            end
            k @ 0 == if sb @ strbuf_free "no marks set" say-err ret end
            sb @ strbuf_detach 2dup popup str_free
        end
    end
end

#ex-delmarks [*] -> [*]
# :delm[arks] {marks}: the marks taken away (a-z; x-y for a span of them);
# :delm! all of them.
word ex-delmarks
    g_bang @ if 97 122 marks-delete ret end
    ex-arg
    with a n in
        n @ 0 == if "delmarks: the marks (a-z), or ! for all" say-err ret end
        0
        with i in
            while i @ n @ < do
                a @ i @ + c@
                with c in
                    c @ 32 == if i i @ 1 + ! continue end
                    c @ 97 < c @ 122 > or if "not a mark: " a @ i @ + 1 str_cat say-err-str ret end
                    i @ 2 + n @ < if a @ i @ + 1 + c@ 45 == else 0 end if
                        c @ a @ i @ + 2 + c@ marks-delete i i @ 3 + !
                    else
                        c @ c @ marks-delete i i @ 1 + !
                    end
                end
            end
        end
    end
end

#marks-delete [*, from | to] -> [*]
# The buffer's marks from one letter to another taken away.
word marks-delete
    with c1 c2 in
        c2 @ 122 min 1 + c1 @ 97 max - 0 max upto
            c1 @ 97 max + 97 - 8 * cbuf Buf.marks@ +
            dup @ if dup @ ctb swap tb_mark_free 0 ! else drop end
        end
    end
end

#sb-shown [*, sb, addr, len | max] -> [* | sb]
# The text appended as a list shows it: a control character as ^X (a new
# line ^J), max bytes at most.
word sb-shown
    with sb a n mx in
        n @ mx @ min upto
            a @ + c@
            dup 32 < if sb @ 94 strbuf_append_char swap 64 + strbuf_append_char drop else sb @ swap strbuf_append_char drop end
        end
        sb @
    end
end

#reg-kind-char [* | kind] -> [* | char]
# A register's kind as :registers shows it: c (characters), l (lines), b
# (a block).
word reg-kind-char dup 1 == if drop 108 ret end 2 == if 98 else 99 end end

#reg-row [*, sb, char, kind, addr | len] -> [* | sb]
# :registers's line of a register: its kind (c l b), name and text.
word reg-row
    with sb c k a n in
        n @ 0 == if sb @ ret end
        sb @ 10 strbuf_append_char "  " strbuf_append
        k @ reg-kind-char strbuf_append_char
        "  \"" strbuf_append c @ strbuf_append_char "   " strbuf_append
        a @ n @ 60 sb-shown
    end
end

#reg-row-of [*, sb | char] -> [* | sb]
# reg-row of the register the character names (: the last command line, /
# the last search).
word reg-row-of
    with sb c in
        c @ 58 == if
            g_hist @ strlist_len 0 == if sb @ ret end
            sb @ c @ 0 g_hist @ dup strlist_len 1 - strlist_get reg-row ret
        end
        c @ 47 == if sb @ c @ 0 g_search @ strbuf_str reg-row ret end
        c @ reg-index
        with r in sb @ c @ g_reglines @ r @ da_get g_regs @ r @ da_get strbuf_str reg-row end
    end
end

#ex-registers [*] -> [*]
# :reg[isters] [CHARS] and :di[splay]: the registers that have text (those
# of CHARS), over the windows: " 0 a-z + : (the last command line) and /
# (the last search).
word ex-registers
    ex-arg
    with fa fn in
        64 strbuf_new "Type Name Content" strbuf_append
        with sb in
            "\"0abcdefghijklmnopqrstuvwxyz+:/"
            with ca cn in
                cn @ upto
                    ca @ swap + c@
                    with c in
                        fn @ 0 == fa @ fn @ c @ index_of_byte 0 >= or if sb @ c @ reg-row-of drop end
                    end
                end
            end
            sb @ strbuf_str 10 index_of_byte 0 < if sb @ strbuf_free "the registers are empty" say ret end
            sb @ strbuf_detach 2dup popup str_free
        end
    end
end

#ex-jumps [*] -> [*]
# :ju[mps]: the jump list, oldest first: how far each entry is from where
# Ctrl-O and Ctrl-I are (>), its line and column, the line (another
# buffer's name).
word ex-jumps
    64 strbuf_new " jump line  col file/text" strbuf_append
    with sb in
        jump-count upto
            with i in
                i @ jump-at
                with b pos in
                    b @ Buf.tb@ pos @ over tb_len min
                    with tb p in
                        tb @ p @ tb_line_of
                        with l in
                            sb @ 10 strbuf_append_char i @ g_jidx @ == if 62 else 32 end strbuf_append_char
                            g_jidx @ i @ - abs int>str with na nn in 4 nn @ - 1 max sb-spaces na @ nn @ strbuf_append end
                            l @ 1 + int>str with na nn in 5 nn @ - 1 max sb-spaces na @ nn @ strbuf_append end
                            p @ tb @ l @ tb_line_start - int>str with na nn in 5 nn @ - 1 max sb-spaces na @ nn @ strbuf_append end
                            32 strbuf_append_char
                            b @ cbuf == if
                                tb @ l @ tb_line with ta tn in ta @ tn @ trim 60 min strbuf_append ta @ tn @ str_free end
                            else
                                b @ buf-name strbuf_append
                            end
                            drop
                        end
                    end
                end
            end
        end
        g_jidx @ jump-count >= if sb @ "\n>" strbuf_append drop end
        sb @ strbuf_detach 2dup popup str_free
    end
end

#ex-undo [*] -> [*]
# :u[ndo] [N]: undo (to the text as it was after change N, 0: as opened).
word ex-undo
    g_count 0 !
    ex-arg trim dup 0 == if 2drop 0 c-undo ret end
    parse_int not over 0 < or if drop "undo: a change's number" say-err ret end
    with k in
        ctb k @ tb_undo_goto not if "no change " k @ int>str str_cat say-err-str ret end
        cbuf Buf.last@ cpos! clamp-normal set-want say-change
    end
end

# ---------------------------------------------------------------------------
#  : commands on files, buffers and windows
# ---------------------------------------------------------------------------

#file-info [*] -> [*]
# Ctrl-G and :f[ile]: the buffer's name, whether it changed, its lines.
word file-info
    64 strbuf_new 34 strbuf_append_char cbuf buf-name strbuf_append "\" " strbuf_append
    ctb tb_modified? if "[+] " strbuf_append end nlines strbuf_append_int " lines" strbuf_append strbuf_detach say-str
end

#rec-forget [* | buf] -> [*]
# The buffer's recovery copy removed (its file is to be another).
word rec-forget
    with b in
        b @ Buf.rec_on@ if b @ rec-path 2dup unlink drop str_free b @ 0 Buf.rec_on! b @ -1 Buf.rec_seq! end
    end
end

#file-buf? [* | buf] -> [* | flag]
# Whether the buffer may be a file's: not a terminal's, the help, the
# quickfix list or a directory's listing.
word file-buf?
    with b in b @ term? b @ help? or b @ qf? or b @ dir? or b @ asm? or not end
end

#ex-file [*] -> [*]
# :f[ile]: what Ctrl-G says; :f NAME: the buffer's file NAME from then on
# (a file there is written over only with :w!).
word ex-file
    ex-arg nip 0 == if file-info ret end
    cbuf file-buf? not if "not a file's buffer" say-err ret end
    cbuf rec-forget
    ctb ex-arg tb_set_path
    cbuf Buf.name@ if cbuf Buf.name@ cbuf Buf.namen@ str_free cbuf 0 Buf.name! end
    cbuf git-forget
    file-info
end

#ex-saveas [*] -> [*]
# :sav[eas][!] FILE: the buffer written to FILE (one there already only
# with !), the buffer's file from then on.
word ex-saveas
    ex-arg nip 0 == if "saveas FILE" say-err ret end
    cbuf file-buf? not if "not a file's buffer" say-err ret end
    g_bang @ not ex-arg exists? and if "the file exists (add ! to write over it)" say-err ret end
    ctb tb_path str_copy
    with oa on in
        ctb ex-arg tb_set_path
        cbuf buf-write not if ctb oa @ on @ tb_move_path oa @ on @ str_free ret end
        oa @ on @ str_free
    end
    cbuf Buf.name@ if cbuf Buf.name@ cbuf Buf.namen@ str_free cbuf 0 Buf.name! end
    cbuf rec-forget cbuf git-forget
    write-said "write" hooks-run check-written
end

#path-from-cwd [*, addr | len] -> [*, addr | len]
# An absolute path as seen from the working directory: the part under it,
# else the path itself (a new string).
word path-from-cwd
    getcwd
    with a n ca cn in
        n @ cn @ > if a @ n @ ca @ cn @ starts_with? a @ cn @ + c@ 47 == and else 0 end
        ca @ cn @ str_free
        if a @ cn @ + 1 + n @ cn @ - 1 - str_copy ret end
        a @ n @ str_copy
    end
end

#abs-paths [*] -> [* | list]
# The buffers' files' absolute paths, in their order ("" for none), and
# then the quickfix list's (a strlist of new strings).
word abs-paths
    strlist_new
    g_bufs @ da_len upto
        g_bufs @ swap da_get Buf.tb@ tb_path
        dup if path_abs else str_copy end strlist_push
    end
    g_qf @ da_len upto
        g_qf @ swap da_get dup Qf.path@ swap Qf.pathn@ path_abs strlist_push
    end
end

#paths-moved [* | list] -> [*]
# The buffers' and the quickfix list's files given again from the new
# working directory (the list abs-paths made before, freed).
word paths-moved
    with sl in
        g_bufs @ da_len upto
            with i in
                sl @ i @ strlist_get
                with a n in
                    n @ if
                        a @ n @ path-from-cwd
                        with pa pn in g_bufs @ i @ da_get Buf.tb@ pa @ pn @ tb_move_path pa @ pn @ str_free end
                    end
                end
            end
        end
        g_qf @ da_len upto
            with i in
                g_qf @ i @ da_get
                with e in
                    e @ Qf.path@ e @ Qf.pathn@ str_free
                    sl @ g_bufs @ da_len i @ + strlist_get path-from-cwd
                    with pa pn in e @ pa @ Qf.path! e @ pn @ Qf.pathn! end
                end
            end
        end
        sl @ strlist_len upto sl @ swap strlist_get str_free end
        sl @ strlist_free
        g_qf_buf @ if qf-refresh end
    end
end

#ex-cd [*] -> [*]
# :cd [DIR] (:lcd too): the working directory DIR (the home directory
# without one, the one before for -); the files open stay the same files.
word ex-cd
    ex-arg
    with a n in
        n @ 0 == if "HOME" getenv drop n swap ! a swap ! end
        a @ n @ "-" streq if
            g_oldcwd @ 0 == if "no directory before" say-err ret end
            g_oldcwd @ g_oldcwd_n @ n swap ! a swap !
        end
        n @ 0 == if "cd: a directory" say-err ret end
        a @ n @ str_copy
        with da dn in
            # (the tree, the compiler and the files from the new one: absolute)
            ll_root @ ll_root_n @ is_absolute? not if
                ll_root @ ll_root_n @ path_abs ll_root_n swap ! ll_root swap !
                "L2_ROOT" cstr ll_root @ ll_root_n @ cstr 0 setenv drop
            end
            g_compiler @ if
                g_compiler @ g_compiler_n @ is_absolute? not g_compiler @ g_compiler_n @ 47 index_of_byte 0 >= and if
                    g_compiler @ g_compiler_n @ path_abs g_compiler_n swap ! g_compiler swap !
                end
            end
            abs-paths getcwd
            with sl oa on in
                da @ dn @ chdir
                dup 0 < if
                    sl @ strlist_len upto sl @ swap strlist_get str_free end sl @ strlist_free
                    oa @ on @ str_free
                    strerror "cannot go to " da @ dn @ str_cat ": " str_cat 2swap str_cat say-err-str
                    da @ dn @ str_free ret
                end
                drop
                g_oldcwd @ if g_oldcwd @ g_oldcwd_n @ str_free end
                g_oldcwd oa @ ! g_oldcwd_n on @ !
                sl @ paths-moved
            end
            da @ dn @ str_free
        end
    end
    getcwd say-str
end

#ex-write-cmd [*] -> [*]
# :[range]w !CMD: the lines (all without a range) given to the command,
# its output shown.
word ex-write-cmd
    ex-arg 1 - swap 1 + swap ltrim
    with a n in
        n @ 0 == if "w !CMD" say-err ret end
        range-or-all lines-text
        with ta tn in
            a @ n @ sh-cmd ta @ tn @ cmd_stdin 30000 cmd_timeout
            ta @ tn @ str_free
        end
        dup cmd_capture
        with c oa on ea en code in
            c @ cmd_free
            code @ 0 < if
                oa @ on @ str_free ea @ en @ str_free
                code @ -110 == if "the command took too long" else "the command failed: " code @ strerror str_cat end
                say-err-str ret
            end
            oa @ on @ ea @ en @ str_cat
            oa @ on @ str_free ea @ en @ str_free
            with ta tn in
                ta @ tn @ trim nip 0 == code @ 0 != and if
                    ta @ tn @ str_free "the command's exit code: " code @ int>str str_cat say-err-str ret
                end
                ta @ tn @ code @ 0 != show-output
            end
        end
    end
end

#ex-write-lines [*] -> [* | ok]
# :[range]w FILE and :[range]w >> FILE: the lines (all without a range)
# written to the file, or appended to it (the buffer's own without FILE);
# a part of the buffer over its own file only with !.
word ex-write-lines
    range-or-all lines-text
    ex-arg
    with ta tn a n in
        tn @ 0 > if ta @ tn @ + 1 - c@ 10 != else 0 end if
            ta @ tn @ "\n" str_cat ta @ tn @ str_free tn swap ! ta swap !
        end
        a @ n @ ">>" starts_with?
        with app in
            app @ if a @ n @ 2 - swap 2 + swap ltrim n swap ! a swap ! end
            n @ 0 == if ctb tb_path n swap ! a swap ! end
            n @ 0 == if ta @ tn @ str_free "no file name" say-err 0 ret end
            app @ not if
                a @ n @ ctb tb_path streq g_bang @ not and if
                    ta @ tn @ str_free "a part of the buffer: :w! writes it over its file" say-err 0 ret
                end
                g_bang @ not a @ n @ exists? and a @ n @ ctb tb_path streq not and if
                    ta @ tn @ str_free "the file exists (add ! to write over it)" say-err 0 ret
                end
            end
            a @ n @ ta @ tn @ app @ if file_append else file_write_atomic end
            dup 0 < if a @ n @ rot write-err ta @ tn @ str_free 0 ret end
            drop
            64 strbuf_new 34 strbuf_append_char a @ n @ strbuf_append "\" " strbuf_append
            ta @ tn @ 10 count_byte strbuf_append_int "L, " strbuf_append tn @ strbuf_append_int
            app @ if "B appended" else "B written" end strbuf_append
            strbuf_detach say-str
            ta @ tn @ str_free
            1
        end
    end
end

#ex-enew [*] -> [*]
# :ene[w]: a new empty buffer in the window (refused when this one has
# changes no other window shows, but with !).
word ex-enew
    g_bang @ not modified-elsewhere? and if "no write since last change (add ! to override)" say-err ret end
    jump-push "" tb_from buf-new g_win @ swap win-show
end

#ex-new [* | kind] -> [*]
# :new [FILE] and :vne[w] [FILE]: the window split, a new empty buffer (the
# file) in the new one.
word ex-new
    ex-arg nip if ex-split ret end
    g_vert @ if drop NK_COLS end
    dup win-room? not if drop "not enough room" say-err ret end
    "" tb_from buf-new win-split
end

#ex-sview [*] -> [*]
# :sv[iew] FILE: the file in a new window above, read-only (as -R).
word ex-sview
    ex-arg nip 0 == if "sview FILE" say-err ret end
    g_wins @ da_len
    NK_ROWS ex-split
    g_wins @ da_len < if cbuf 1 Buf.ro! end
end

#ex-hide [*] -> [*]
# :hid[e]: the window closed, its buffer kept (changes and all); :hide
# CMD: the command.
word ex-hide
    ex-arg dup if str_copy 2dup ex-run str_free ret end
    2drop
    g_wins @ da_len 1 > if g_win @ win-close else "the last window" say-err end
end

#ex-wincmd [*] -> [*]
# :winc[md] {c}: what Ctrl-W {c} does.
word ex-wincmd
    ex-arg trim
    with a n in
        n @ 1 != if "wincmd: a key, as after Ctrl-W" say-err ret end
        g_count 0 ! a @ c@ ctrlw-char g_ctrlw 0 !
    end
end

#ex-windo [*] -> [*]
# :windo CMD: the command in each window of the tab page, in its order (an
# error stops it); the last one the current one then.
word ex-windo
    ex-arg dup 0 == if 2drop "windo CMD" say-err ret end
    str_copy g_wins @ da_clone
    with a n ws in
        g_failed 0 !
        ws @ da_len upto
            ws @ swap da_get
            with w in
                g_failed @ not g_wins @ w @ da_find 0 >= and if g_win w @ ! a @ n @ ex-run end
            end
        end
        ws @ da_free a @ n @ str_free
    end
end

#ex-bufdo [*] -> [*]
# :bufdo CMD: the command in each buffer of a file (or none), shown in the
# window in turn (an error stops it).
word ex-bufdo
    ex-arg dup 0 == if 2drop "bufdo CMD" say-err ret end
    str_copy g_bufs @ da_clone
    with a n bs in
        g_failed 0 !
        bs @ da_len upto
            bs @ swap da_get
            with b in
                g_failed @ not b @ buf-listed? and b @ file-buf? and if
                    b @ cbuf != if g_win @ b @ win-show end
                    a @ n @ ex-run
                end
            end
        end
        bs @ da_free a @ n @ str_free
    end
end

#ex-tabdo [*] -> [*]
# :tabdo CMD: the command in each tab page (an error stops it).
word ex-tabdo
    ex-arg dup 0 == if 2drop "tabdo CMD" say-err ret end
    str_copy
    with a n in
        g_failed 0 !
        tabs? if g_tabs @ da_len else 1 end
        upto
            with i in
                g_failed @ not tabs? if i @ g_tabs @ da_len < else i @ 0 == end and if
                    i @ tab-go a @ n @ ex-run
                end
            end
        end
        a @ n @ str_free
    end
end

#define-commands [*] -> [*]
# The : commands.
word define-commands
    "w" q( ex-write drop ) cmd-define
    "write" q( ex-write drop ) cmd-define
    "q" &ex-quit quot cmd-define
    "quit" &ex-quit quot cmd-define
    "wq" q( ex-write if ex-quit end ) cmd-define
    "x" q( ctb tb_modified? if ex-write else 1 end if ex-quit end ) cmd-define
    "qa" &ex-qall quot cmd-define
    "qall" &ex-qall quot cmd-define
    "wa" q( ex-wall drop ) cmd-define
    "wqa" q( ex-wall if g_quit 1 ! end ) cmd-define
    "xa" q( ex-wall if g_quit 1 ! end ) cmd-define
    "e" &ex-edit quot cmd-define
    "recover" &ex-recover quot cmd-define
    "open" &ex-open quot cmd-define
    "edit" &ex-edit quot cmd-define
    "sp" q( NK_ROWS ex-split ) cmd-define
    "split" q( NK_ROWS ex-split ) cmd-define
    "vs" q( NK_COLS ex-split ) cmd-define
    "vsplit" q( NK_COLS ex-split ) cmd-define
    "res" &ex-resize quot cmd-define
    "resize" &ex-resize quot cmd-define
    "vert" &ex-vert quot cmd-define
    "vertical" &ex-vert quot cmd-define
    "close" q( g_wins @ da_len 1 > if g_win @ win-close else "the last window" say-err end ) cmd-define
    "only" q( while g_wins @ da_len 1 > do g_wins @ 0 da_get dup g_win @ == if drop g_wins @ 1 da_get end win-close end ) cmd-define
    "bn" q( 1 ex-buffer ) cmd-define
    "bp" q( -1 ex-buffer ) cmd-define
    "b" q( 0 ex-buffer ) cmd-define
    "ls" &ex-ls quot cmd-define
    "r" &ex-read quot cmd-define
    "read" &ex-read quot cmd-define
    "g" q( 0 ex-global ) cmd-define
    "global" q( 0 ex-global ) cmd-define
    "v" q( 1 ex-global ) cmd-define
    "vglobal" q( 1 ex-global ) cmd-define
    "sor" &ex-sort quot cmd-define
    "sort" &ex-sort quot cmd-define
    "norm" &ex-normal quot cmd-define
    "normal" &ex-normal quot cmd-define
    "bd" &ex-bdelete quot cmd-define
    "bdelete" &ex-bdelete quot cmd-define
    "copen" &ex-copen quot cmd-define
    "cclose" &ex-cclose quot cmd-define
    "clist" &ex-clist quot cmd-define
    "cn" q( g_qf_i @ count-arg + qf-go ) cmd-define
    "cnext" q( g_qf_i @ count-arg + qf-go ) cmd-define
    "cp" q( g_qf_i @ count-arg - qf-go ) cmd-define
    "cprev" q( g_qf_i @ count-arg - qf-go ) cmd-define
    "cc" q( ex-arg parse_int if 1 - else drop g_qf_i @ end qf-go ) cmd-define
    "cfirst" q( 0 qf-go ) cmd-define
    "clast" q( g_qf @ da_len 1 - qf-go ) cmd-define
    "grep" &ex-grep quot cmd-define
    "fold" &ex-fold quot cmd-define
    "blame" &ex-blame quot cmd-define
    "mcall" &ex-mcall quot cmd-define
    "tabnew" &ex-tabnew quot cmd-define
    "tabe" &ex-tabnew quot cmd-define
    "tabedit" &ex-tabnew quot cmd-define
    "tabclose" &ex-tabclose quot cmd-define
    "tabc" &ex-tabclose quot cmd-define
    "tabonly" &ex-tabonly quot cmd-define
    "tabo" &ex-tabonly quot cmd-define
    "tabn" q( ex-arg parse_int if 1 - else drop g_tab @ 1 + end tab-go ) cmd-define
    "tabnext" q( ex-arg parse_int if 1 - else drop g_tab @ 1 + end tab-go ) cmd-define
    "tabp" q( g_tab @ count-arg - tab-go ) cmd-define
    "tabprevious" q( g_tab @ count-arg - tab-go ) cmd-define
    "tabfirst" q( 0 tab-go ) cmd-define
    "tablast" q( -1 tab-go ) cmd-define
    "tabs" &ex-tabs quot cmd-define
    "mksession" &ex-mksession quot cmd-define
    "mks" &ex-mksession quot cmd-define
    "gdiff" &ex-gdiff quot cmd-define
    "git" &ex-git quot cmd-define
    "folddefs" &c-folddefs quot cmd-define
    "files" &c-pick-files quot cmd-define
    "buffers" &c-pick-buffers quot cmd-define
    "cdiag" &ex-cdiag quot cmd-define
    "earlier" q( -1 ex-earlier-later ) cmd-define
    "later" q( 1 ex-earlier-later ) cmd-define
    "undolist" &ex-undolist quot cmd-define
    "set" &ex-set quot cmd-define
    "noh" q( g_hls_on 0 ! ) cmd-define
    "d" &ex-delete quot cmd-define
    "s" &ex-subst quot cmd-define
    "su" &ex-subst quot cmd-define
    "substitute" &ex-subst quot cmd-define
    "&" &ex-amp quot cmd-define
    "~" &ex-tilde quot cmd-define
    ">" q( ex-range 1 shift-lines ) cmd-define
    "<" q( ex-range -1 shift-lines ) cmd-define
    "fmt" &c-format quot cmd-define
    "lsp" &ex-lsp quot cmd-define
    "action" &ex-action quot cmd-define
    "asm" &ex-asm quot cmd-define
    "effect" &ex-effect quot cmd-define
    "symbols" &ex-symbols quot cmd-define
    "wsymbols" &ex-wsymbols quot cmd-define
    "check" q( cbuf l2-file? if check-start g_headless @ if diags-say end else "check: not an L2 file" say-err end ) cmd-define
    "stack" q( stack-line dup if say else 2drop "no stack here" say end ) cmd-define
    "source" q( ex-arg dup 0 == if 2drop "source: a file" say-err else str_copy 2dup source drop str_free end ) cmd-define
    "so" q( ex-arg dup 0 == if 2drop "source: a file" say-err else str_copy 2dup source drop str_free end ) cmd-define
    "l2" q( ex-arg str_copy 2dup run-l2 str_free ) cmd-define
    "unload" &ex-unload quot cmd-define
    "term" &ex-term quot cmd-define
    "repl" &ex-repl quot cmd-define
    "run" &ex-build-run quot cmd-define
    "test" &ex-test quot cmd-define
    "doc" &ex-doc quot cmd-define
    "send" &ex-send quot cmd-define
    "rename" &ex-rename quot cmd-define
    "fix" &ex-fix quot cmd-define
    "expand" &ex-expand quot cmd-define
    "docs" &ex-docs quot cmd-define
    "db" &ex-db quot cmd-define
    "break" &ex-break quot cmd-define
    "help" q( ex-arg help-open ) cmd-define
    "h" q( ex-arg help-open ) cmd-define
    # lines
    "y" &ex-yank quot cmd-define
    "yank" &ex-yank quot cmd-define
    "pu" &ex-put quot cmd-define
    "put" &ex-put quot cmd-define
    "m" &ex-move quot cmd-define
    "move" &ex-move quot cmd-define
    "t" &ex-copy quot cmd-define
    "co" &ex-copy quot cmd-define
    "copy" &ex-copy quot cmd-define
    "j" &ex-join quot cmd-define
    "join" &ex-join quot cmd-define
    "le" q( 0 ex-align ) cmd-define
    "left" q( 0 ex-align ) cmd-define
    "ri" q( 1 ex-align ) cmd-define
    "right" q( 1 ex-align ) cmd-define
    "ce" q( 2 ex-align ) cmd-define
    "center" q( 2 ex-align ) cmd-define
    "ret" &ex-retab quot cmd-define
    "retab" &ex-retab quot cmd-define
    "=" q( g_ra @ 0 < if nlines else ex-range nip 1 + end int>str say ) cmd-define
    # marks, registers, undo
    "k" &ex-mark quot cmd-define
    "ma" &ex-mark quot cmd-define
    "mark" &ex-mark quot cmd-define
    "marks" &ex-marks quot cmd-define
    "delm" &ex-delmarks quot cmd-define
    "delmarks" &ex-delmarks quot cmd-define
    "reg" &ex-registers quot cmd-define
    "registers" &ex-registers quot cmd-define
    "di" &ex-registers quot cmd-define
    "display" &ex-registers quot cmd-define
    "ju" &ex-jumps quot cmd-define
    "jumps" &ex-jumps quot cmd-define
    "u" &ex-undo quot cmd-define
    "undo" &ex-undo quot cmd-define
    "red" q( g_count 0 ! 1 c-undo ) cmd-define
    "redo" q( g_count 0 ! 1 c-undo ) cmd-define
    # files
    "up" q( ctb tb_modified? if ex-write drop end ) cmd-define
    "update" q( ctb tb_modified? if ex-write drop end ) cmd-define
    "sav" &ex-saveas quot cmd-define
    "saveas" &ex-saveas quot cmd-define
    "f" &ex-file quot cmd-define
    "file" &ex-file quot cmd-define
    "cd" &ex-cd quot cmd-define
    "lcd" &ex-cd quot cmd-define
    "pwd" q( getcwd say-str ) cmd-define
    # buffers and windows
    "bf" q( g_win @ g_bufs @ 0 da_get win-show ) cmd-define
    "bfirst" q( g_win @ g_bufs @ 0 da_get win-show ) cmd-define
    "bl" q( g_win @ g_bufs @ dup da_len 1 - da_get win-show ) cmd-define
    "blast" q( g_win @ g_bufs @ dup da_len 1 - da_get win-show ) cmd-define
    "ene" &ex-enew quot cmd-define
    "enew" &ex-enew quot cmd-define
    "bw" &ex-bdelete quot cmd-define
    "bwipeout" &ex-bdelete quot cmd-define
    "new" q( NK_ROWS ex-new ) cmd-define
    "vne" q( NK_COLS ex-new ) cmd-define
    "vnew" q( NK_COLS ex-new ) cmd-define
    "sv" &ex-sview quot cmd-define
    "sview" &ex-sview quot cmd-define
    "hid" &ex-hide quot cmd-define
    "hide" &ex-hide quot cmd-define
    "winc" &ex-wincmd quot cmd-define
    "wincmd" &ex-wincmd quot cmd-define
    "windo" &ex-windo quot cmd-define
    "bufdo" &ex-bufdo quot cmd-define
    "tabdo" &ex-tabdo quot cmd-define
    "cw" q( g_qf @ da_len if ex-copen else ex-cclose end ) cmd-define
    "cwindow" q( g_qf @ da_len if ex-copen else ex-cclose end ) cmd-define
    "sh" q( g_argn 0 ! ex-term ) cmd-define
    "shell" q( g_argn 0 ! ex-term ) cmd-define
    # maps
    "map" q( XM_N XM_V bor XM_O bor 0 ex-map ) cmd-define
    "nmap" q( XM_N 0 ex-map ) cmd-define
    "vmap" q( XM_V 0 ex-map ) cmd-define
    "xmap" q( XM_V 0 ex-map ) cmd-define
    "omap" q( XM_O 0 ex-map ) cmd-define
    "imap" q( XM_I 0 ex-map ) cmd-define
    "cmap" q( XM_C 0 ex-map ) cmd-define
    "noremap" q( XM_N XM_V bor XM_O bor 1 ex-map ) cmd-define
    "nnoremap" q( XM_N 1 ex-map ) cmd-define
    "vnoremap" q( XM_V 1 ex-map ) cmd-define
    "xnoremap" q( XM_V 1 ex-map ) cmd-define
    "onoremap" q( XM_O 1 ex-map ) cmd-define
    "inoremap" q( XM_I 1 ex-map ) cmd-define
    "cnoremap" q( XM_C 1 ex-map ) cmd-define
    "unmap" q( XM_N XM_V bor XM_O bor ex-unmap ) cmd-define
    "nunmap" q( XM_N ex-unmap ) cmd-define
    "vunmap" q( XM_V ex-unmap ) cmd-define
    "xunmap" q( XM_V ex-unmap ) cmd-define
    "ounmap" q( XM_O ex-unmap ) cmd-define
    "iunmap" q( XM_I ex-unmap ) cmd-define
    "cunmap" q( XM_C ex-unmap ) cmd-define
    "mapclear" q( XM_N XM_V bor XM_O bor ex-mapclear ) cmd-define
    "nmapclear" q( XM_N ex-mapclear ) cmd-define
    "vmapclear" q( XM_V ex-mapclear ) cmd-define
    "xmapclear" q( XM_V ex-mapclear ) cmd-define
    "omapclear" q( XM_O ex-mapclear ) cmd-define
    "imapclear" q( XM_I ex-mapclear ) cmd-define
    "cmapclear" q( XM_C ex-mapclear ) cmd-define
end

#doc-cmd [*, names, names_len, form, form_len, text | text_len] -> [*]
# What the : commands of the names (a space between) do, shown as form, for
# the help's listing of the commands.
word doc-cmd
    48 halloc
    with na nn fa fl ta tn r in
        r @ na @ ! r @ 8 + nn @ ! r @ 16 + fa @ ! r @ 24 + fl @ ! r @ 32 + ta @ ! r @ 40 + tn @ !
        g_cmddocs r @ push
    end
end

#doc-cmd-head [*, title | title_len] -> [*]
# A heading in the help's listing of the commands.
word doc-cmd-head with ta tn in "" "" ta @ tn @ doc-cmd end end

#define-command-docs [*] -> [*]
# What the : commands do (the help lists each one the table has with what
# is said of it here).
word define-command-docs
    16 da_new g_cmddocs swap !
    "FILES AND QUITTING" doc-cmd-head
    "w write" ":w [FILE]" "write the buffer to its file (to FILE, which it is the buffer of from then on).  A file something else wrote since it was read, or one opened with -R, is written over only with :w!.  :[range]w FILE writes the lines (over the buffer's own file only with !), :w >> FILE appends them, :w !CMD gives them to the command and shows its output" doc-cmd
    "up update" ":up" "write the buffer when it has changes" doc-cmd
    "sav saveas" ":sav[!] FILE" "write the buffer to FILE (one there already only with !), its file from then on" doc-cmd
    "f file" ":f [NAME]" "the buffer's name, whether it changed, its lines (as Ctrl-G); with NAME its file from then on" doc-cmd
    "cd lcd" ":cd [DIR]" "the working directory DIR (the home directory without one, the one before for -); the files open stay the same files.  :lcd does the same" doc-cmd
    "pwd" ":pwd" "the working directory" doc-cmd
    "q quit" ":q" "close the window; the last one quits lev.  Refused while the buffer has changes not written and no other window shows it, and, in the last window, while any buffer has; in a terminal's window while its program runs: :q! closes all the same (and ends the program)" doc-cmd
    "wq" ":wq" "write, then :q" doc-cmd
    "x" ":x" "write when the buffer changed, then :q" doc-cmd
    "qa qall" ":qa" "quit (refused while a buffer has changes not written or a terminal's program runs, which it names: :qa! quits all the same)" doc-cmd
    "wa" ":wa" "write every changed buffer (an error for one without a file)" doc-cmd
    "wqa" ":wqa" "write the changed buffers, then quit (not when one could not be written)" doc-cmd
    "xa" ":xa" "the same as :wqa" doc-cmd
    "e edit" ":e [FILE]" "the file in the window, or a directory's listing; without FILE the buffer's file read again (refused when it has changes, which :e! drops); :e # the buffer the window showed before (Ctrl-^)" doc-cmd
    "recover" ":recover[!]" "the buffer's text made its recovery copy's (kept in ~/.local/state/lev/recover while it has changes not written; lev says when a file opened has one); :recover! drops the copy" doc-cmd
    "r read" ":r FILE, :r !CMD" "the file's lines, or the command's output, below the cursor's line" doc-cmd
    "!" ":!CMD, :{range}!CMD" "the command in a terminal's window; with a range the lines given to it and replaced by its output (:%!sort)" doc-cmd
    "open" ":open [FILE|DIR]" "a new empty buffer in the window; with FILE the file there, with DIR its listing (Enter opens the line's file or directory, - goes up, R reads it again)" doc-cmd
    "WINDOWS AND BUFFERS" doc-cmd-head
    "sp split" ":sp [FILE]" "split the window: the file (or this buffer) in a new one above" doc-cmd
    "vs vsplit" ":vs [FILE]" "split it side by side: the new window on the left" doc-cmd
    "res resize" ":res [N]" "the window's height made N lines (+N, -N: grown, shrunk by N; without N: as high as it goes)" doc-cmd
    "vert vertical" ":vert CMD" "the command side by side: :vert res [N] sizes the width, :vert sp [FILE] splits as :vs" doc-cmd
    "close" ":close" "close the window (not the last one)" doc-cmd
    "only" ":only" "close the other windows" doc-cmd
    "bn" ":bn" "the next buffer in the window" doc-cmd
    "bp" ":bp" "the buffer before" doc-cmd
    "b" ":b N|NAME" "buffer N (as :ls numbers them), or the one whose name has NAME in it" doc-cmd
    "ls" ":ls" "the buffers: % the window's, # its alternate, + one with changes not written" doc-cmd
    "bd bdelete" ":bd[!] [N|NAME]" "the buffer deleted (the window's without N): its windows show another; one with changes only with !" doc-cmd
    "bw bwipeout" ":bw[!] [N|NAME]" "the same as :bd" doc-cmd
    "bf bfirst" ":bf" "the first buffer in the window" doc-cmd
    "bl blast" ":bl" "the last buffer in the window" doc-cmd
    "ene enew" ":ene[!]" "a new empty buffer in the window (refused when this one has changes no other window shows, but with !)" doc-cmd
    "new" ":new [FILE]" "split the window: a new empty buffer (the file) in a new one above" doc-cmd
    "vne vnew" ":vne [FILE]" "the same side by side" doc-cmd
    "sv sview" ":sv FILE" "split the window: the file in the new one, read-only (as -R)" doc-cmd
    "hid hide" ":hid [CMD]" "close the window, its buffer kept with its changes (not the last window); with CMD the command" doc-cmd
    "winc wincmd" ":winc {c}" "what Ctrl-W {c} does (:wincmd j, :wincmd =)" doc-cmd
    "windo" ":windo CMD" "the command in each window of the tab page, in turn (an error stops it)" doc-cmd
    "bufdo" ":bufdo CMD" "the command in each buffer of a file, shown in the window in turn (an error stops it)" doc-cmd
    "tabdo" ":tabdo CMD" "the command in each tab page, in turn (an error stops it)" doc-cmd
    "copen" ":copen" "the quickfix list in a window at the bottom (Enter on a line goes to its place)" doc-cmd
    "cclose" ":cclose" "the quickfix list's window closed" doc-cmd
    "cw cwindow" ":cw" "the quickfix list's window opened when the list has entries, closed when it has none" doc-cmd
    "clist" ":clist" "the quickfix list, over the windows" doc-cmd
    "cn" ":cn [N]" "the quickfix list's next entry (N on)" doc-cmd
    "cnext" ":cnext [N]" "the same as :cn" doc-cmd
    "cp" ":cp [N]" "the quickfix list's entry before (N back)" doc-cmd
    "cprev" ":cprev [N]" "the same as :cp" doc-cmd
    "cc" ":cc [N]" "the quickfix list's entry N (the one it is at again)" doc-cmd
    "cfirst" ":cfirst" "the quickfix list's first entry" doc-cmd
    "clast" ":clast" "the quickfix list's last entry" doc-cmd
    "files" ":files" "the files under the working directory in a picker (as Ctrl-P)" doc-cmd
    "buffers" ":buffers" "the buffers in a picker: Enter shows the one chosen" doc-cmd
    "mksession" ":mksession[!] [FILE]" "the buffers, the tab pages and windows (their files, cursors, sizes; not those of no file), the folds and the options written as a script (Session.sl by default) that lev -S FILE or :source FILE runs" doc-cmd
    "mks" ":mks[!] [FILE]" "the same as :mksession" doc-cmd
    "tabnew" ":tabnew [FILE]" "a tab page after this one, a window on the file (an empty buffer without one)" doc-cmd
    "tabe" ":tabe [FILE]" "the same as :tabnew" doc-cmd
    "tabedit" ":tabedit [FILE]" "the same as :tabnew" doc-cmd
    "tabclose" ":tabclose [N]" "the tab page (tab page N) closed, its windows with it (not the last one)" doc-cmd
    "tabc" ":tabc" "the same as :tabclose" doc-cmd
    "tabonly" ":tabonly" "the other tab pages closed" doc-cmd
    "tabo" ":tabo" "the same as :tabonly" doc-cmd
    "tabn" ":tabn [N]" "the next tab page, or tab page N (as gt)" doc-cmd
    "tabnext" ":tabnext [N]" "the same as :tabn" doc-cmd
    "tabp" ":tabp [N]" "the tab page before, N back (as gT)" doc-cmd
    "tabprevious" ":tabprevious [N]" "the same as :tabp" doc-cmd
    "tabfirst" ":tabfirst" "the first tab page" doc-cmd
    "tablast" ":tablast" "the last tab page" doc-cmd
    "tabs" ":tabs" "the tab pages and their windows' files" doc-cmd
    "mcall" ":mcall [RE]" "a cursor at each match of the pattern (without one: of the word at the cursor, or what Ctrl-N looks for)" doc-cmd
    "blame" ":blame" "who changed the cursor's line last, when, and the commit's summary" doc-cmd
    "gdiff" ":gdiff" "the buffer's changes since git's index (the text as it is now), in a window" doc-cmd
    "git" ":git ARGS" "git ARGS in a window, in the file's directory" doc-cmd
    "fold" ":[range]fold" "a fold over the lines, closed" doc-cmd
    "folddefs" ":folddefs" "in an L2 file, each definition that takes more than its line folded, closed" doc-cmd
    "grep" ":grep RE [PATH...]" "the lines the pattern matches in the files (under the directories; the working directory's without a path) on the quickfix list" doc-cmd
    "cdiag" ":cdiag" "the buffer's diagnostics (from :check) on the quickfix list" doc-cmd
    "earlier" ":earlier [N|Ns|Nm|Nh|Nd]" "N changes back in the order they were made (g-), or the text as it was that long before" doc-cmd
    "later" ":later [N|Ns|Nm|Nh|Nd]" "N changes on (g+), or the text as it was that long after" doc-cmd
    "undolist" ":undolist" "the last change of each branch of the undo tree: its number, how many changes, when" doc-cmd
    "u undo" ":u [N]" "undo (as u); with N the text as it was after change N (0: as opened)" doc-cmd
    "red redo" ":red" "redo (as Ctrl-R)" doc-cmd
    "EDITING" doc-cmd-head
    "s su substitute" ":[range]s/re/text/[flags] [count]" "the matches of re (a vim pattern, as / takes it) replaced by text: in each line the first, each with g; the character after s is the delimiter (\\/ in re: the delimiter itself), an empty re the last search; in text & and \\0 the match, \\1 ... \\9 the groups, ~ the last text, \\r a new line, \\u \\l the next letter's case, \\U \\L the case until \\E; flags: g, c (each asked: y n a q l), n (the matches counted, none replaced), e (no error when none), i and I (case ignored, not), & (the last flags, first); count: that many lines from the range's last; :s [flags] the last again" doc-cmd
    "& ~" ":[range]&[&][flags] [count], :[range]~[&][flags]" "the last :s again on the range (&&: with its flags); ~: with the last search as its pattern" doc-cmd
    "d" ":[range]d [x] [N]" "delete the lines (into register x; N lines from the range's last)" doc-cmd
    "y yank" ":[range]y [x] [N]" "yank the lines (into register x; N lines from the range's last); the cursor stays" doc-cmd
    "pu put" ":[line]pu[!] [x]" "the register's text as lines below the line (above it with !; :0put above the first), the cursor on the last" doc-cmd
    "m move" ":[range]m {line}" "move the lines below the line (0: above the first; :m+1, :m-2, :m$)" doc-cmd
    "t co copy" ":[range]t {line}" "copy the lines below the line (:t. doubles the cursor's line, :t0 puts a copy first)" doc-cmd
    "j join" ":[range]j[!] [N]" "join the lines as J does (the cursor's line and the next without a range; N lines from the range's last); with ! nothing put between them, nothing taken away" doc-cmd
    "le left" ":[range]le [N]" "the lines' indentation made N columns (none without N)" doc-cmd
    "ri right" ":[range]ri [W]" "the lines' text put at the end of W columns (80 without W)" doc-cmd
    "ce center" ":[range]ce [W]" "the lines' text put in the middle of W columns (80 without W)" doc-cmd
    "ret retab" ":[range]ret[!] [N]" "the white space with tabs in the lines (all without a range) made again for tabstop N (spaces alone too with !; spaces only with expandtab), the text where it showed; tabstop is N then" doc-cmd
    "=" ":[range]=" "the number of the last line (of the range's last)" doc-cmd
    "g global" ":[range]g/RE/CMD" "CMD (a : command) on each line RE matches (the whole file without a range); :g! and :v the lines it does not match; without CMD the lines shown" doc-cmd
    "v vglobal" ":[range]v/RE/CMD" "the same as :g!" doc-cmd
    "sor sort" ":[range]sort[!] [n] [i] [u]" "the lines (all without a range) sorted: n by their first number, i case ignored, u the same ones once, ! the other way" doc-cmd
    "norm normal" ":[range]normal KEYS" "the keys (as maps write them: <Esc>, <CR>) run in normal mode, on each line of the range; with ! no map applies to them" doc-cmd
    ">" ":[range]>" "indent the lines by sw columns" doc-cmd
    "<" ":[range]<" "unindent them" doc-cmd
    "set" ":set OPTION..." "set options: see |options|" doc-cmd
    "noh" ":noh" "the search's matches no longer highlighted, until the next search" doc-cmd
    "MARKS AND REGISTERS" doc-cmd-head
    "ma mark" ":[line]ma {a-z}" "the mark at the line's start (the cursor's line without one)" doc-cmd
    "k" ":[line]k{a-z}" "the same as :mark (:ka, :'<k b)" doc-cmd
    "marks" ":marks [CHARS]" "the marks set (those of CHARS): their lines, columns and text" doc-cmd
    "delm delmarks" ":delm {marks}" "the marks taken away (a-z; a-d for a span of them); :delm! all of them" doc-cmd
    "reg registers" ":reg [CHARS]" "the registers that have text (those of CHARS): \" 0 a-z +, : the last command line, / the last search" doc-cmd
    "di display" ":di [CHARS]" "the same as :registers" doc-cmd
    "ju jumps" ":ju" "the jump list, oldest first, > where Ctrl-O and Ctrl-I are" doc-cmd
    "MAPS" doc-cmd-head
    "map nmap vmap xmap omap imap cmap" ":map {lhs} {rhs}" "the keys lhs type rhs's (in the notation :normal reads: <CR>, <Esc>, <C-x>, <Leader> is \\, <Space>, <Nop> none): :nmap in normal mode, :vmap and :xmap in visual mode, :omap after an operator, :map in those three, :imap in insert mode, :cmap on the command line, :map! in those two.  A map's keys may themselves be mapped.  The keys that start a map wait for the rest (a second, on a terminal).  {lhs} alone lists the maps that start with it, nothing all of them; <silent> and the like before {lhs} are taken as said" doc-cmd
    "noremap nnoremap vnoremap xnoremap onoremap inoremap cnoremap" ":noremap {lhs} {rhs}" "the same, rhs's keys with no map applying to them" doc-cmd
    "unmap nunmap vunmap xunmap ounmap iunmap cunmap" ":unmap {lhs}" "the map of lhs taken away (:unmap! insert mode's and the command line's)" doc-cmd
    "mapclear nmapclear vmapclear xmapclear omapclear imapclear cmapclear" ":mapclear" "the maps taken away (:mapclear! insert mode's and the command line's)" doc-cmd
    "L2 FILES" doc-cmd-head
    "check" ":check" "the compiler's check of the L2 file, now (with :set check it runs after each :w too)" doc-cmd
    "stack" ":stack" "the stack after the token at the cursor, as a message" doc-cmd
    "doc" ":doc [WORD]" "the word's effect, place, comment and source (the word at the cursor's without WORD), in a window" doc-cmd
    "expand" ":expand" "what the macros on the cursor's line expand to (the compiler's --macro-preview)" doc-cmd
    "fix" ":fix" "the compiler's fix for the diagnostic on the cursor's line (the name it suggests) applied" doc-cmd
    "rename" ":rename NEW" "the word at the cursor renamed: by its language server (in the buffers and the files on the disk), else in the L2 buffers open (its uses, &NAME, its definition, its effect comment), when the file defining it is one of them" doc-cmd
    "asm" ":asm [-ON] [WORD]" "the machine code of the word at the cursor (or WORD) in a pane at the right, built with -ON (-O2 at first): its size, each line's source line; the cursors there and in the source kept together, built again at :w" doc-cmd
    "effect" ":effect EFFECT" "the words whose stack effect has EFFECT's shape ([* | ptr, int] -> [* | int]: as many inputs and outputs, names ignored) in a picker: those the analysis read, or the L2 server's" doc-cmd
    "fmt" ":fmt" "format the buffer: by its language server (:'<,'>fmt the lines, when it can), else as l2 fmt does (one change, for u)" doc-cmd
    "action" ":action" "the language server's code actions at the cursor (or for the lines) in a menu; the one chosen made" doc-cmd
    "symbols" ":symbols" "the buffer's symbols (its language server's) in a picker; to the one chosen" doc-cmd
    "wsymbols" ":wsymbols [QUERY]" "the project's symbols with QUERY in their names (the language server's) in a picker" doc-cmd
    "lsp" ":lsp [restart|stop|log]" "the language servers (those running, those configured); restart or stop the buffer's, its stderr; :lsp server NAME EXTS CMD..., :lsp root NAME MARKERS configure one" doc-cmd
    "PROGRAMS IN WINDOWS" doc-cmd-head
    "term" ":term [CMD]" "a shell, or sh -c CMD, in a window" doc-cmd
    "sh shell" ":sh" "a shell in a window (as :term)" doc-cmd
    "repl" ":repl [FILE]" "the compiler's REPL in a window (FILE loaded first; the stack shown after each line)" doc-cmd
    "run" ":run" "the L2 file (written first when it changed) built and run, in a window" doc-cmd
    "test" ":test [ARGS]" "l2 test, the project's tests, in a window" doc-cmd
    "send" ":[range]send" "type the lines (without a range: the definition at the cursor) to the REPL's window, starting the REPL when none runs" doc-cmd
    "docs" ":docs [QUERY]" "the documentation explorer, l2docs, in a window; its E opens the entry's file here" doc-cmd
    "db" ":db [ARGS]" "the L2 file built with --debug and run in l2db, in a window that takes the keys; its stops shown in the file's window" doc-cmd
    "break" ":break" "a breakpoint at the cursor's line, in the debugger's window" doc-cmd
    "SCRIPTS" doc-cmd-head
    "source so" ":source FILE" "evaluate the file as a script (:so FILE too)" doc-cmd
    "l2" ":l2 CODE" "evaluate a line of L2; what it prints, and what it leaves on the stack, is shown" doc-cmd
    "unload" ":unload FILE" "take away what the script registered (the maps, commands and words it replaced back)" doc-cmd
    "HELP" doc-cmd-head
    "help h" ":help [TOPIC]" "this help (:h too): a topic, a key, :NAME, a script's word" doc-cmd
end

# ---------------------------------------------------------------------------
#  The keys of normal and visual mode
# ---------------------------------------------------------------------------

#define-keys [*] -> [*]
# The default keymaps.
word define-keys
    # motions
    KM_MOTION "h" q( m-left mfail? ) key-map
    KM_MOTION "<Left>" q( m-left mfail? ) key-map
    KM_MOTION "<BS>" q( m-left ) key-map
    KM_MOTION "l" q( m-right mfail? ) key-map
    KM_MOTION "<Right>" q( m-right mfail? ) key-map
    KM_MOTION "<Space>" q( m-right ) key-map
    KM_MOTION "j" q( m-down mfail? ) key-map
    KM_MOTION "<Down>" q( m-down mfail? ) key-map
    KM_MOTION "<C-n>" q( m-down ) key-map
    KM_MOTION "k" q( m-up mfail? ) key-map
    KM_MOTION "<Up>" q( m-up mfail? ) key-map
    KM_MOTION "<C-p>" q( m-up ) key-map
    KM_MOTION "<CR>" q( m-down g_mkind MK_LINE ! dup 0 >= if line-of first-nonblank end g_keepwant 0 ! ) key-map
    KM_MOTION "+" q( m-down dup 0 >= if line-of first-nonblank end g_keepwant 0 ! ) key-map
    KM_MOTION "-" q( m-up dup 0 >= if line-of first-nonblank end g_keepwant 0 ! ) key-map
    KM_MOTION "0" q( m-bol ) key-map
    KM_MOTION "<Home>" q( m-bol ) key-map
    KM_MOTION "^" q( m-first ) key-map
    KM_MOTION "$" q( m-eol ) key-map
    KM_MOTION "<End>" q( m-eol ) key-map
    KM_MOTION "gg" q( g_jump 1 ! m-top ) key-map
    KM_MOTION "G" q( g_jump 1 ! m-line ) key-map
    KM_MOTION "w" q( m-w mfail? ) key-map
    KM_MOTION "W" q( g_big 1 ! m-w mfail? ) key-map
    KM_MOTION "e" q( 1 m-words mfail? ) key-map
    KM_MOTION "E" q( g_big 1 ! 1 m-words mfail? ) key-map
    KM_MOTION "b" q( 2 m-words mfail? ) key-map
    KM_MOTION "ge" q( m-word-end-back mfail? ) key-map
    KM_MOTION "gE" q( g_big 1 ! m-word-end-back mfail? ) key-map
    KM_MOTION "B" q( g_big 1 ! 2 m-words mfail? ) key-map
    KM_MOTION "<S-Right>" q( m-w mfail? ) key-map
    KM_MOTION "<C-Right>" q( g_big 1 ! m-w mfail? ) key-map
    KM_MOTION "<S-Left>" q( 2 m-words mfail? ) key-map
    KM_MOTION "<C-Left>" q( g_big 1 ! 2 m-words mfail? ) key-map
    KM_MOTION "f" q( 0 m-fchar ) key-map
    KM_MOTION "F" q( 1 m-fchar ) key-map
    KM_MOTION "t" q( 2 m-fchar ) key-map
    KM_MOTION "T" q( 3 m-fchar ) key-map
    KM_MOTION ";" q( 0 m-repeat-f ) key-map
    KM_MOTION "," q( 1 m-repeat-f ) key-map
    KM_MOTION "%" q( g_jump 1 ! m-match ) key-map
    KM_MOTION "}" q( g_jump 1 ! 1 m-para ) key-map
    KM_MOTION "{" q( g_jump 1 ! -1 m-para ) key-map
    KM_MOTION "H" q( g_jump 1 ! 0 m-screen ) key-map
    KM_MOTION "M" q( g_jump 1 ! 1 m-screen ) key-map
    KM_MOTION "L" q( g_jump 1 ! 2 m-screen ) key-map
    KM_MOTION "n" q( g_jump 1 ! 0 m-search-next ) key-map
    KM_MOTION "N" q( g_jump 1 ! 1 m-search-next ) key-map
    KM_MOTION "/" q( g_jump 1 ! 1 m-search ) key-map
    KM_MOTION "?" q( g_jump 1 ! -1 m-search ) key-map
    KM_MOTION "*" q( g_jump 1 ! 1 m-star ) key-map
    KM_MOTION "#" q( g_jump 1 ! -1 m-star ) key-map
    KM_MOTION "'" q( g_jump 1 ! 39 m-mark ) key-map
    # text objects
    KM_MOTION "iw" q( 0 tobj-word ) key-map
    KM_MOTION "aw" q( 1 tobj-word ) key-map
    KM_MOTION "iW" q( g_big 1 ! 0 tobj-word ) key-map
    KM_MOTION "aW" q( g_big 1 ! 1 tobj-word ) key-map
    KM_MOTION "i(" q( 40 41 0 tobj-pair ) key-map
    KM_MOTION "i)" q( 40 41 0 tobj-pair ) key-map
    KM_MOTION "ib" q( 40 41 0 tobj-pair ) key-map
    KM_MOTION "a(" q( 40 41 1 tobj-pair ) key-map
    KM_MOTION "a)" q( 40 41 1 tobj-pair ) key-map
    KM_MOTION "ab" q( 40 41 1 tobj-pair ) key-map
    KM_MOTION "i[" q( 91 93 0 tobj-pair ) key-map
    KM_MOTION "i]" q( 91 93 0 tobj-pair ) key-map
    KM_MOTION "a[" q( 91 93 1 tobj-pair ) key-map
    KM_MOTION "a]" q( 91 93 1 tobj-pair ) key-map
    KM_MOTION "i{" q( 123 125 0 tobj-pair ) key-map
    KM_MOTION "i}" q( 123 125 0 tobj-pair ) key-map
    KM_MOTION "iB" q( 123 125 0 tobj-pair ) key-map
    KM_MOTION "a{" q( 123 125 1 tobj-pair ) key-map
    KM_MOTION "a}" q( 123 125 1 tobj-pair ) key-map
    KM_MOTION "aB" q( 123 125 1 tobj-pair ) key-map
    KM_MOTION "i<lt>" q( 60 62 0 tobj-pair ) key-map
    KM_MOTION "i>" q( 60 62 0 tobj-pair ) key-map
    KM_MOTION "a<lt>" q( 60 62 1 tobj-pair ) key-map
    KM_MOTION "a>" q( 60 62 1 tobj-pair ) key-map
    KM_MOTION "i\"" q( 34 0 tobj-quote ) key-map
    KM_MOTION "a\"" q( 34 1 tobj-quote ) key-map
    KM_MOTION "i'" q( 39 0 tobj-quote ) key-map
    KM_MOTION "a'" q( 39 1 tobj-quote ) key-map
    KM_MOTION "i`" q( 96 0 tobj-quote ) key-map
    KM_MOTION "a`" q( 96 1 tobj-quote ) key-map
    KM_MOTION "ip" q( 0 tobj-para ) key-map
    KM_MOTION "ap" q( 1 tobj-para ) key-map
    KM_MOTION "`" q( g_jump 1 ! 96 m-mark ) key-map
    # commands
    KM_NORMAL "K" &c-hover quot key-map
    KM_NORMAL "gd" &c-definition quot key-map
    KM_NORMAL "gD" &c-declaration quot key-map
    KM_NORMAL "gv" &c-gv quot key-map
    KM_NORMAL "gr" &c-references quot key-map
    KM_NORMAL "gt" q( g_count @ if g_count @ 1 - else g_tab @ 1 + end tab-go g_count 0 ! ) key-map
    KM_NORMAL "gT" q( g_tab @ count1 - tab-go g_count 0 ! ) key-map
    KM_NORMAL "<C-p>" q( mc? if c-mc-back else c-pick-files end ) key-map
    KM_NORMAL "<C-^>" &c-alternate quot key-map
    KM_NORMAL "<C-n>" &c-mc-next quot key-map
    KM_NORMAL "<C-x>" q( mc? if c-mc-skip end ) key-map
    KM_NORMAL "<C-Down>" q( 1 c-mc-line ) key-map
    KM_NORMAL "<C-Up>" q( -1 c-mc-line ) key-map
    KM_VISUAL "<C-n>" &c-mc-next quot key-map
    KM_VISUAL "<C-x>" q( mc? if c-mc-skip end ) key-map
    KM_VISUAL "<C-p>" q( mc? if c-mc-back else q( m-up ) run-motion end ) key-map
    KM_NORMAL "g-" q( -1 c-undo-step ) key-map
    KM_NORMAL "g+" q( 1 c-undo-step ) key-map
    KM_NORMAL "<C-o>" &c-jump-back quot key-map
    KM_NORMAL "<Tab>" &c-jump-forward quot key-map
    KM_NORMAL "]d" q( 1 c-next-diag ) key-map
    KM_MOTION "]c" q( 1 git-hunk ) key-map
    KM_MOTION "[c" q( -1 git-hunk ) key-map
    KM_NORMAL "[d" q( -1 c-next-diag ) key-map
    KM_NORMAL "i" q( 0 c-insert ) key-map
    KM_NORMAL "<Insert>" q( 0 c-insert ) key-map
    KM_NORMAL "a" q( 1 c-insert ) key-map
    KM_NORMAL "I" q( 2 c-insert ) key-map
    KM_NORMAL "A" q( 3 c-insert ) key-map
    KM_NORMAL "o" q( 1 c-open ) key-map
    KM_NORMAL "O" q( 0 c-open ) key-map
    KM_NORMAL "d" q( 100 start-op ) key-map
    KM_NORMAL "c" q( 99 start-op ) key-map
    KM_NORMAL "y" q( 121 start-op ) key-map
    KM_NORMAL ">" q( 62 start-op ) key-map
    KM_NORMAL "<lt>" q( 60 start-op ) key-map
    KM_NORMAL "g~" q( 126 start-op ) key-map
    KM_NORMAL "gU" q( 85 start-op ) key-map
    KM_NORMAL "gu" q( 117 start-op ) key-map
    KM_NORMAL "x" q( 100 q( m-right ) c-op-motion ) key-map
    KM_NORMAL "<Del>" q( 100 q( m-right ) c-op-motion ) key-map
    KM_NORMAL "X" q( 100 q( m-left ) c-op-motion ) key-map
    KM_NORMAL "D" q( 100 q( m-eol ) c-op-motion ) key-map
    KM_NORMAL "C" q( 99 q( m-eol ) c-op-motion ) key-map
    KM_NORMAL "s" q( 99 q( m-right ) c-op-motion ) key-map
    KM_NORMAL "S" q( 99 start-op op-lines ) key-map
    KM_NORMAL "Y" q( 121 start-op op-lines ) key-map
    KM_NORMAL "p" q( 1 c-paste ) key-map
    KM_NORMAL "P" q( 0 c-paste ) key-map
    KM_NORMAL "u" q( 0 c-undo ) key-map
    KM_NORMAL "<C-r>" q( 1 c-undo ) key-map
    KM_NORMAL "J" q( c-join ) key-map
    KM_NORMAL "&" q( sub-init g_ra -1 ! "" 0 sub-again ) key-map
    KM_NORMAL "g&" q( sub-init g_ra 0 ! g_rb nlines 1 - ! "&" 1 sub-again ) key-map
    KM_NORMAL "r" q( g_charq &c-replace-char ! ) key-map
    KM_NORMAL "~" q( c-tilde ) key-map
    KM_NORMAL "." q( c-dot ) key-map
    KM_NORMAL "v" q( M_VISUAL c-visual ) key-map
    KM_NORMAL "V" q( M_VLINE c-visual ) key-map
    KM_NORMAL "<C-v>" q( M_VBLOCK c-visual ) key-map
    KM_NORMAL ":" q( c-cmdline ) key-map
    KM_NORMAL "m" q( g_charq &mark-set-char ! ) key-map
    KM_NORMAL "q" q( c-q ) key-map
    KM_NORMAL "@" q( g_charq &play-char ! ) key-map
    KM_NORMAL "\"" q( g_charq &reg-char ! ) key-map
    KM_VISUAL "\"" q( g_charq &reg-char ! ) key-map
    KM_NORMAL "<C-d>" q( 0 c-scroll ) key-map
    KM_NORMAL "<C-e>" q( 1 c-scroll-lines ) key-map
    KM_NORMAL "<C-y>" q( 0 c-scroll-lines ) key-map
    KM_NORMAL "gi" q( cbuf Buf.lastins@ dup 0 < if drop "no insert yet" say-err ret end tlen min enter-insert ) key-map
    KM_NORMAL "<C-u>" q( 1 c-scroll ) key-map
    KM_NORMAL "<C-f>" q( 2 c-scroll ) key-map
    KM_NORMAL "<PageDown>" q( 2 c-scroll ) key-map
    KM_NORMAL "<S-Down>" q( 2 c-scroll ) key-map
    KM_NORMAL "<S-Up>" q( 3 c-scroll ) key-map
    KM_NORMAL "<C-b>" q( 3 c-scroll ) key-map
    KM_NORMAL "<PageUp>" q( 3 c-scroll ) key-map
    KM_NORMAL "zf" q( 122 start-op ) key-map
    KM_NORMAL "zF" q( cline dup count1 + 1 - fold-create g_count 0 ! ) key-map
    KM_NORMAL "zo" q( 0 c-fold ) key-map
    KM_NORMAL "zc" q( 1 c-fold ) key-map
    KM_NORMAL "za" q( 2 c-fold ) key-map
    KM_NORMAL "zd" q( 3 c-fold ) key-map
    KM_NORMAL "zO" q( 4 c-fold ) key-map
    KM_NORMAL "zC" q( 5 c-fold ) key-map
    KM_NORMAL "zA" q( 6 c-fold ) key-map
    KM_NORMAL "zE" q( cbuf folds-clear ) key-map
    KM_NORMAL "zR" q( 0 folds-all ) key-map
    KM_NORMAL "zM" q( 1 folds-all ) key-map
    KM_MOTION "zj" q( 1 fold-jump ) key-map
    KM_MOTION "zk" q( -1 fold-jump ) key-map
    KM_VISUAL "zf" q( 122 v-op ) key-map
    KM_NORMAL "zz" q( 0 c-z ) key-map
    KM_NORMAL "zt" q( 1 c-z ) key-map
    KM_NORMAL "zb" q( 2 c-z ) key-map
    KM_NORMAL "ZZ" q( "x" ex-run ) key-map
    KM_NORMAL "ZQ" q( "q!" ex-run ) key-map
    KM_NORMAL "<C-w>" q( g_ctrlw 1 ! ) key-map
    KM_NORMAL "<C-g>" &file-info quot key-map
    KM_NORMAL "<C-l>" q( g_headless @ not if g_scr @ tui_invalidate end ) key-map
    KM_NORMAL "<F1>" q( "" help-open ) key-map
    # visual mode
    KM_VISUAL "<Esc>" q( visual-end clamp-normal ) key-map
    KM_VISUAL "v" q( M_VISUAL c-visual ) key-map
    KM_VISUAL "V" q( M_VLINE c-visual ) key-map
    KM_VISUAL "o" q( v-other ) key-map
    KM_VISUAL "O" q( blk-other-col ) key-map
    KM_VISUAL "<C-v>" q( M_VBLOCK c-visual ) key-map
    KM_VISUAL "I" q( 0 v-insert ) key-map
    KM_VISUAL "A" q( 1 v-insert ) key-map
    KM_VISUAL "r" q( g_charq &v-replace-char ! ) key-map
    KM_VISUAL "d" q( 100 v-op ) key-map
    KM_VISUAL "x" q( 100 v-op ) key-map
    KM_VISUAL "<Del>" q( 100 v-op ) key-map
    KM_VISUAL "y" q( 121 v-op ) key-map
    KM_VISUAL "c" q( 99 v-op ) key-map
    KM_VISUAL "s" q( 99 v-op ) key-map
    KM_VISUAL ">" q( 62 v-op ) key-map
    KM_VISUAL "<lt>" q( 60 v-op ) key-map
    KM_VISUAL "~" q( 126 v-op ) key-map
    KM_VISUAL "U" q( 85 v-op ) key-map
    KM_VISUAL "u" q( 117 v-op ) key-map
    KM_VISUAL "J" q( g_vanchor @ tb_mark_pos line-of cline
        with a b in visual-end a @ b @ min cpos! a @ b @ - abs 1 + g_count swap ! c-join end ) key-map
    KM_VISUAL "p" q( v-paste ) key-map
    KM_VISUAL ":" q( visual-end c-cmdline g_cmd @ "'<,'>" tui_input_set ) key-map
    KM_VISUAL "<F1>" q( visual-end clamp-normal "" help-open ) key-map
end

#doc-key [*, keymap, keys, keys_len, text | text_len] -> [*]
# What keys of the keymap do (their notations, a space between: "w W"),
# for the help's listing of the keymap.
word doc-key
    40 halloc
    with km ka kn ta tn r in
        r @ km @ ! r @ 8 + ka @ ! r @ 16 + kn @ ! r @ 24 + ta @ ! r @ 32 + tn @ !
        g_keydocs r @ push
    end
end

#doc-key-head [*, keymap, title | title_len] -> [*]
# A heading in the help's listing of the keymap.
word doc-key-head with km ta tn in km @ "" ta @ tn @ doc-key end end

#define-key-docs [*] -> [*]
# What the keys of define-keys do (the help lists each key the keymaps
# have with what is said of it here; {c} is the character typed next).
word define-key-docs
    16 da_new g_keydocs swap !
    # motions
    KM_MOTION "LEFT, RIGHT, UP, DOWN" doc-key-head
    KM_MOTION "h <Left> <BS>" "left" doc-key
    KM_MOTION "l <Right> <Space>" "right" doc-key
    KM_MOTION "j <Down> <C-n>" "down (the column kept)" doc-key
    KM_MOTION "k <Up> <C-p>" "up" doc-key
    KM_MOTION "<CR> +" "the next line's first non-blank" doc-key
    KM_MOTION "-" "the line above's first non-blank" doc-key
    KM_MOTION "IN THE LINE" doc-key-head
    KM_MOTION "0 <Home>" "the line's start" doc-key
    KM_MOTION "^" "its first non-blank" doc-key
    KM_MOTION "$ <End>" "its end (a count: count - 1 lines down)" doc-key
    KM_MOTION "f F" "f{c}, F{c}: the next c on the line, the one before" doc-key
    KM_MOTION "t T" "t{c}, T{c}: just before the next c, just after the one before" doc-key
    KM_MOTION "; ," "the last f F t T again, the other way" doc-key
    KM_MOTION "WORDS" doc-key-head
    KM_MOTION "w W <S-Right> <C-Right>" "the next word's start (W, <C-Right>: words between spaces)" doc-key
    KM_MOTION "e E" "the word's end" doc-key
    KM_MOTION "b B <S-Left> <C-Left>" "the word's start, back (B, <C-Left>: words between spaces)" doc-key
    KM_MOTION "ge gE" "back to the end of the word before (gE: of words between spaces)" doc-key
    KM_MOTION "IN THE TEXT" doc-key-head
    KM_MOTION "gg" "the first line (with a count: line count)" doc-key
    KM_MOTION "G" "the last line (with a count: line count)" doc-key
    KM_MOTION "{ }" "back, forward to an empty line (paragraphs)" doc-key
    KM_MOTION "]c [c" "the start of the next change since git's index, of the one before" doc-key
    KM_MOTION "zj zk" "the start of the next fold below, the end of the one above" doc-key
    KM_MOTION "%" "the bracket matching the one at the cursor, or after it on the line" doc-key
    KM_MOTION "H M L" "the window's top, middle, bottom line" doc-key
    KM_MOTION "SEARCHING" doc-key-head
    KM_MOTION "/ ?" "/{pat}<CR>, ?{pat}<CR>: the pattern searched forward, back (an empty one: the last again); patterns are vim's: . * [] ^ $, \\( \\) \\| \\+ \\= \\{n,m} \\{-} (the fewest), \\< \\> (a word's edges), \\s \\d \\w \\a \\u \\l \\x, \\n (across lines), \\v (very magic: ( ) | + without \\), \\V (all as typed), \\c \\C (the case ignored, not)" doc-key
    KM_MOTION "n N" "the last search again, the other way" doc-key
    KM_MOTION "* #" "the word at the cursor (or the next one on its line) searched forward, back" doc-key
    KM_MOTION "MARKS" doc-key-head
    KM_MOTION "'" "'{a-z}: the mark's line, its first non-blank (m{a-z} sets a mark)" doc-key
    KM_MOTION "`" "`{a-z}: the mark ('' and ``: where the cursor was before the last jump; '< '>: the last selection's ends)" doc-key
    KM_MOTION "TEXT OBJECTS (AFTER AN OPERATOR, OR IN VISUAL MODE)" doc-key-head
    KM_MOTION "iw aw" "the word (a run of spaces is one too); aw with the spaces after it, else before" doc-key
    KM_MOTION "iW aW" "the same for words between spaces" doc-key
    KM_MOTION "i( a( i) a) ib ab" "inside the ( ) around the cursor; a: with them" doc-key
    KM_MOTION "i[ a[ i] a]" "inside the [ ], with them" doc-key
    KM_MOTION "i{ a{ i} a} iB aB" "inside the { }, with them (inside a block on lines of its own: its lines)" doc-key
    KM_MOTION "i<lt> a<lt> i> a>" "inside the < >, with them" doc-key
    KM_MOTION "i\" a\" i' a' i` a`" "inside the quotes around the cursor on its line, with them" doc-key
    KM_MOTION "ip ap" "the paragraph's lines; ap with the blank lines after it" doc-key
    # normal mode
    KM_NORMAL "INSERTING" doc-key-head
    KM_NORMAL "i <Insert>" "insert before the cursor (with a count, what is typed goes in count times: 3ix<Esc>; a I A o O too)" doc-key
    KM_NORMAL "a" "insert after it" doc-key
    KM_NORMAL "gi" "insert where insert mode last ended in the buffer" doc-key
    KM_NORMAL "I" "insert at the line's first non-blank" doc-key
    KM_NORMAL "A" "insert at the line's end" doc-key
    KM_NORMAL "o" "a new line below, indented as this one, to type on" doc-key
    KM_NORMAL "O" "the same above" doc-key
    KM_NORMAL "OPERATORS: THEN A MOTION OR A TEXT OBJECT, OR AGAIN FOR LINES" doc-key-head
    KM_NORMAL "d" "delete (into the register)" doc-key
    KM_NORMAL "c" "change: delete, then insert" doc-key
    KM_NORMAL "y" "yank: copy into the register" doc-key
    KM_NORMAL "> <lt>" "indent, unindent the lines by sw columns" doc-key
    KM_NORMAL "g~" "swap the case" doc-key
    KM_NORMAL "gU gu" "upper case, lower case" doc-key
    KM_NORMAL "EDITING" doc-key-head
    KM_NORMAL "x <Del>" "delete the character at the cursor (dl)" doc-key
    KM_NORMAL "X" "delete the one before it (dh)" doc-key
    KM_NORMAL "D" "delete to the line's end (d$)" doc-key
    KM_NORMAL "C" "change to the line's end (c$)" doc-key
    KM_NORMAL "s" "change the character (cl)" doc-key
    KM_NORMAL "S" "change the line (cc)" doc-key
    KM_NORMAL "Y" "yank the line (yy)" doc-key
    KM_NORMAL "p P" "paste the register after, before the cursor (lines: below, above)" doc-key
    KM_NORMAL "J" "join count lines (two at least), a space between them" doc-key
    KM_NORMAL "&" "the last :s again on the line (without its flags)" doc-key
    KM_NORMAL "g&" "the last :s again on every line, with its flags and the last search's pattern" doc-key
    KM_NORMAL "r" "r{c}: count characters replaced by c" doc-key
    KM_NORMAL "~" "the case of count characters swapped" doc-key
    KM_NORMAL "." "the last change again (count times)" doc-key
    KM_NORMAL "u" "undo" doc-key
    KM_NORMAL "<C-r>" "redo (the undo tree keeps every branch)" doc-key
    KM_NORMAL "REGISTERS, MARKS, MACROS" doc-key-head
    KM_NORMAL "\"" "\"{c}: the register the next command uses: a-z (A-Z appends), \" the unnamed one, 0 the last yank, _ none, + or * the clipboard (see |registers|)" doc-key
    KM_VISUAL "\"" "\"{c}: the register the operator uses (as in normal mode)" doc-key
    KM_NORMAL "m" "m{a-z}: a mark at the cursor (' and ` go to it)" doc-key
    KM_NORMAL "q" "q{a-z}: the keys recorded into a macro, until q again" doc-key
    KM_NORMAL "@" "@{a-z}: the macro played (count times); @@ the last one again; @: the last : command again" doc-key
    KM_NORMAL "SCROLLING" doc-key-head
    KM_NORMAL "<C-d> <C-u>" "half a window down, up" doc-key
    KM_NORMAL "<C-e> <C-y>" "the text a line (count lines) up, down: the cursor stays on its line while it shows"  doc-key
    KM_NORMAL "<C-f> <PageDown> <S-Down>" "a window down" doc-key
    KM_NORMAL "<C-b> <PageUp> <S-Up>" "a window up" doc-key
    KM_NORMAL "zz zt zb" "the cursor's line in the middle, at the top, at the bottom" doc-key
    KM_NORMAL "zf" "zf{motion}: a fold over its lines, closed (shown as one line)" doc-key
    KM_NORMAL "zF" "a fold over count lines from the cursor's" doc-key
    KM_NORMAL "zo zc za" "the fold at the cursor opened, closed, one or the other" doc-key
    KM_NORMAL "zO zC zA" "every fold at the cursor opened, closed, one or the other" doc-key
    KM_NORMAL "zd zE" "the fold at the cursor deleted, every fold deleted" doc-key
    KM_NORMAL "zR zM" "every fold opened, closed" doc-key
    KM_NORMAL "<C-l>" "the screen drawn again" doc-key
    KM_NORMAL "THE JUMP LIST" doc-key-head
    KM_NORMAL "<C-o>" "back to where the last jump left" doc-key
    KM_NORMAL "<Tab>" "forward again (Ctrl-I)" doc-key
    KM_NORMAL "L2 FILES" doc-key-head
    KM_NORMAL "K" "the word at the cursor's effect, place and comment, in a box (with a language server: its hover)" doc-key
    KM_NORMAL "gd" "to the word's definition (in its file; a server's several: the quickfix list)" doc-key
    KM_NORMAL "gD" "to the declaration, as the language server knows it (else as gd)" doc-key
    KM_NORMAL "<C-n>" "cursors: the word at the cursor selected, then each time another cursor on the next place with it (selected too); a command then runs at every cursor" doc-key
    KM_NORMAL "<C-x>" "with other cursors: the main one to the next place instead" doc-key
    KM_NORMAL "<C-Down> <C-Up>" "another cursor on the line below, above" doc-key
    KM_VISUAL "<C-n>" "another cursor on the next place with the selection's text (V or Ctrl-V: a cursor on each of its lines)" doc-key
    KM_VISUAL "<C-x>" "with other cursors: the main one to the next place instead" doc-key
    KM_VISUAL "<C-p>" "with other cursors: the main one let go (else the line above)" doc-key
    KM_NORMAL "<C-p>" "the files under the working directory in a picker: typing narrows it (the letters in order), Enter opens the one chosen (with other cursors: the main one let go)" doc-key
    KM_NORMAL "gt" "the next tab page (with a count: tab page count)" doc-key
    KM_NORMAL "gT" "the tab page before (count back)" doc-key
    KM_NORMAL "gr" "the places that name the word on the quickfix list (a language server's references; an L2 file: its tokens in the files the analysis read and the L2 buffers; else its whole-word matches in the buffers)" doc-key
    KM_NORMAL "g- g+" "to the change made before, after this one, on whichever branch of the undo tree" doc-key
    KM_NORMAL "]d [d" "the next diagnostic, the one before" doc-key
    KM_NORMAL "MODES, WINDOWS, FILES" doc-key-head
    KM_NORMAL "v V <C-v>" "visual mode: characters, lines, a block (|visual|)" doc-key
    KM_NORMAL "gv" "the last selection again" doc-key
    KM_NORMAL ":" "the command line (|commands|)" doc-key
    KM_NORMAL "<C-w>" "<C-w>{c}: the windows (|windows|)" doc-key
    KM_NORMAL "<C-g>" "the file's name, whether it changed, its lines" doc-key
    KM_NORMAL "<C-^>" "the buffer the window showed before (:e #)" doc-key
    KM_NORMAL "ZZ" "write when it changed, then close (:x)" doc-key
    KM_NORMAL "ZQ" "close without writing (:q!)" doc-key
    KM_NORMAL "<F1>" "this help" doc-key
    # visual mode
    KM_VISUAL "THE SELECTION" doc-key-head
    KM_VISUAL "<Esc>" "back to normal mode" doc-key
    KM_VISUAL "v V <C-v>" "characters, lines, a block (columns of lines; the same one again: back to normal mode)" doc-key
    KM_VISUAL "o" "the cursor to the selection's other end" doc-key
    KM_VISUAL "O" "in a block: the cursor to the other end of its line of it" doc-key
    KM_VISUAL "$" "in a block: to each line's end" doc-key
    KM_VISUAL "OPERATORS ON IT" doc-key-head
    KM_VISUAL "d x <Del>" "delete it" doc-key
    KM_VISUAL "y" "yank it" doc-key
    KM_VISUAL "c s" "change it" doc-key
    KM_VISUAL "> <lt>" "indent, unindent its lines" doc-key
    KM_VISUAL "~ U u" "swap its case, upper case, lower case" doc-key
    KM_VISUAL "J" "join its lines" doc-key
    KM_VISUAL "p" "replace it by the register (which gets the text replaced)" doc-key
    KM_VISUAL "r" "r{c}: each of its characters replaced by c" doc-key
    KM_VISUAL "zf" "a fold over its lines, closed" doc-key
    KM_VISUAL "I A" "insert on each of its lines: before the block, after it (at each line's end after $); for lines and characters at each line's first non-blank, its end" doc-key
    KM_VISUAL ":" "the command line, on the selection's lines ('<,'>)" doc-key
    KM_VISUAL "<F1>" "this help" doc-key
end

# ---------------------------------------------------------------------------
#  Keys: the dispatch
# ---------------------------------------------------------------------------

#normal-key [* | key] -> [*]
# A key in normal or visual mode.
word normal-key
    with k in
        g_charq @ if
            g_charq @ g_charq 0 !
            # (a key that is no character: what was half typed forgotten)
            k @ 1114111 > k @ 32 < k @ 9 != and k @ 13 != and k @ 27 != and or if drop reset-op ret end
            k @ swap call
            ret
        end
        k @ 3 == if k TUI_KEY_ESC ! end
        g_ctrlw @ if g_ctrlw 0 ! k @ ctrlw-char g_ctrlw @ not if g_count 0 ! end ret end
        k @ TUI_KEY_ESC == g_pend @ da_len 0 == and if
            g_op @ g_count @ or g_regsel @ 0 >= or if reset-op ret end
            g_mode @ M_NORMAL != if visual-end clamp-normal ret end
            g_umode @ if mode-leave end
            ret
        end
        # a count
        g_pend @ da_len 0 == if
            k @ 49 >= k @ 57 <= and k @ 48 == g_count @ 0 > and or if
                g_count g_count @ 10 * k @ 48 - + 99999999 min !
                ret
            end
        end
        g_pend k @ push
        # the operator again: lines
        g_op @ if g_pend @ da_len 1 == k @ g_op @ == and if g_pend @ da_clear drop op-lines ret end end
        # (the maps :nmap :vmap :omap made, first: their keys, or held for one)
        g_xskip @ g_xskip 0 ! not g_noremap @ 0 == and if
            g_op @ if XM_O else g_mode @ M_NORMAL == if XM_N else XM_V end end g_pend @ xmap-find
            with r kind in
                kind @ 2 == if g_pend @ da_clear drop g_xheld 0 ! r @ xmap-run ret end
                kind @ 1 == if g_xheld 1 ! map-wait ret end
            end
        end
        g_pend @ keys-enc
        with ea en in
            g_op @ 0 == g_umode @ and g_mode @ M_NORMAL == and if
                g_umode @ ea @ en @ km-get
                if
                    ea @ en @ str_free g_pend @ da_clear drop qcall
                    g_charq @ 0 == g_ctrlw @ not and if g_count 0 ! end
                    ret
                end
                drop
            end
            g_op @ 0 == if
                g_mode @ M_NORMAL == if KM_NORMAL else KM_VISUAL end ea @ en @ km-get
                if
                    ea @ en @ str_free g_pend @ da_clear drop qcall
                    # (a command waiting for a character, or for the key after Ctrl-W, keeps the count for it)
                    g_charq @ 0 == g_ctrlw @ not and if g_count 0 ! end
                    ret
                end
                drop
            end
            KM_MOTION ea @ en @ km-get
            if ea @ en @ str_free g_pend @ da_clear drop run-motion ret end
            drop
            g_op @ 0 == if g_mode @ M_NORMAL == if KM_NORMAL else KM_VISUAL end ea @ en @ km-prefix? else 0 end
            KM_MOTION ea @ en @ km-prefix? or
            g_op @ 0 == g_umode @ and g_mode @ M_NORMAL == and if g_umode @ ea @ en @ km-prefix? or end
            ea @ en @ str_free
            # (keys held for a map that they are not: typed again, the first without the maps)
            if g_xheld 0 ! else g_xheld @ g_pend @ da_len 1 > and if pend-retype else reset-op end end
        end
    end
end

#term-normal-key [* | key] -> [* | done]
# Normal mode in a terminal's buffer: the keys that mean another thing
# there (1 when the key was one).
word term-normal-key
    with k in
        k @ 105 == k @ 97 == or k @ 73 == or k @ 65 == or k @ 111 == or k @ 79 == or if term-insert 1 ret end
        k @ TUI_KEY_ENTER == if c-goto-place 1 ret end
        0
    end
end

#handle [* | key] -> [*]
# A key, in the mode the editor is in (at every cursor, when there are
# more than one).
word handle
    with k in
        g_mc_play @ mc? not or if k @ handle-one else k @ mc-handle end
        # (a jump that landed in a closed fold: the fold opened)
        g_jumped @ if g_jumped 0 ! g_mode @ M_CMD != if cbuf cline folds-open-at end end
        # (the quickfix list, the help and a directory's listing: not to be
        # changed)
        cbuf read-only? if ro-keep end
    end
end

#read-only? [* | buf] -> [* | flag]
# Whether the buffer is the quickfix list's or a directory's listing (the
# help keeps itself as it is).
word read-only? dup qf? over dir? or swap asm? or end

#ro-keep [*] -> [*]
# A read-only buffer's changes undone, insert mode left.
word ro-keep
    g_mode @ M_INSERT == if g_mode M_NORMAL ! "the buffer cannot be changed" say-err end
    ctb tb_modified? not if ret end
    100 upto drop ctb tb_modified? if ctb tb_undo drop end end
    clamp-normal
    "the buffer cannot be changed" say-err
end

#dir-show [*, addr | len] -> [*]
# The directory's (or the file's) buffer in the window, a jump to come
# back to; the cursor on the line of NAME when the buffer lists it.
word dir-show
    jump-push
    buf-open
    dup cbuf != if g_win @ swap win-show else drop end
end

#dir-find-line [*, addr | len] -> [*]
# The cursor to the line that is the text, when there is one.
word dir-find-line
    with a n in
        nlines upto
            with l in
                l @ ltext 2dup a @ n @ streq -rot str_free
                if l @ lstart cpos! set-want ret end
            end
        end
    end
end

#dir-up [*] -> [*]
# -: the directory above, the cursor on the one it came from.
word dir-up
    cbuf Buf.dir@ cbuf Buf.dirn@ str_copy
    with a n in
        a @ n @ path_dir dir-show
        a @ n @ path_base "/" str_cat 2dup dir-find-line str_free
        a @ n @ str_free
    end
end

#dir-enter [*] -> [*]
# Enter in a directory's listing: the file or directory on the line in
# the window (../ the one above).
word dir-enter
    cline ltext dup
    with a on n in
        n @ 0 > if a @ n @ + 1 - c@ 47 == else 0 end if n n @ 1 - ! end
        n @ 0 == if a @ on @ str_free ret end
        a @ n @ ".." streq if a @ on @ str_free dir-up ret end
        cbuf Buf.dir@ cbuf Buf.dirn@ a @ n @ path_join
        2dup dir-show str_free
        a @ on @ str_free
    end
end

#dir-key [* | key] -> [* | done]
# A key in a directory's listing, in normal mode with nothing half typed:
# Enter opens the line's file or directory, - goes up, R reads it again
# (1 when it was one of those).
word dir-key
    with k in
        k @ TUI_KEY_ENTER == if dir-enter 1 ret end
        k @ 45 == if dir-up 1 ret end
        k @ 82 == if
            cline
            cbuf dup Buf.dir@ over Buf.dirn@ str_copy 2dup >r >r dir-load drop r> r> str_free
            nlines 1 - min lstart cpos! 1 ret
        end
        0
    end
end

#ex-open [*] -> [*]
# :open: a new empty buffer in the window; :open FILE or DIR: the file, or
# the directory's listing, there.
word ex-open
    ex-arg nip 0 == if
        jump-push "" tb_from buf-new g_win @ swap win-show ret
    end
    ex-edit
end

#handle-one [* | key] -> [*]
# A key at the main cursor.
word handle-one
    with k in
        # (the terminal's window got the focus: the files looked at)
        k @ TUI_KEY_FOCUS_IN == if disk-check-all git-forget-all ret end
        k @ TUI_KEY_FOCUS_OUT == if ret end
        map-wait-end
        g_popup @ strbuf_reset drop
        g_pick @ if k @ pick-key ret end
        k @ mouse-key? if k @ mouse-event ret end
        # (Alt and a key: Esc, then the key, as a terminal sends them; to
        # a terminal's program as it is)
        k @ TUI_MOD_ALT band k @ TUI_MOD_ALT bnot band 1114112 < and
        g_mode @ M_INSERT == cbuf term? and not and if
            TUI_KEY_ESC handle k @ TUI_MOD_ALT bnot band handle ret
        end
        g_macro @ g_mc_play @ not and g_maprun @ not and if g_macro_keys k @ push end
        g_sc_re @ if k @ sc-key ret end
        g_mode @ M_INSERT == cbuf term? and if k @ term-key ret end
        g_mode @ M_INSERT == if k @ rec-key k @ typed-key g_incmd @ idle? and if command-end end ret end
        # (in a terminal's buffer: i a I A o O type to its program, Enter
        # goes to the place on the line; nothing half typed, so f i and
        # Ctrl-W o are what they are elsewhere)
        g_mode @ M_NORMAL == cbuf term? and idle? and if
            k @ term-normal-key if ret end
        end
        # (in the quickfix list's buffer: Enter goes to the entry)
        g_mode @ M_NORMAL == cbuf qf? and idle? and if
            k @ qf-key if ret end
        end
        # (in a directory's listing: Enter opens, - goes up)
        g_mode @ M_NORMAL == cbuf dir? and idle? and if
            k @ dir-key if ret end
        end
        # (in the help: q closes it, Enter follows a link)
        g_mode @ M_NORMAL == cbuf help? and idle? and if
            k @ help-key if ret end
        end
        g_mode @ M_CMD == if k @ rec-key k @ typed-key g_incmd @ idle? and if command-end end ret end
        # (a paste in normal or visual mode: the text put in at the cursor,
        # as i would, not run as keys)
        k @ TUI_KEY_PASTE_START == g_mode @ M_NORMAL == visual? or and cbuf term? not and if
            visual? if visual-end end
            reset-op
            g_incmd @ not if command-start end
            g_rec 105 push 105 normal-key
            g_mode @ M_INSERT == if g_rec k @ push g_pasting 1 ! g_paste_normal 1 ! end
            ret
        end
        idle? g_incmd @ not and if command-start end
        k @ rec-key
        k @ normal-key
        g_incmd @ idle? and if command-end end
    end
end

# ---------------------------------------------------------------------------
#  L2: the analysis (l2lsp.sl), the stack at the cursor, K, gd, :fmt
# ---------------------------------------------------------------------------

#buf-abs [* | buf] -> [*, addr | len]
# The buffer's file as an absolute path (a new string; in the working
# directory for a buffer with none).
word buf-abs Buf.tb@ tb_path dup 0 == if 2drop "unnamed.sl" end path_abs end

#analyse [*] -> [* | ok]
# The current buffer analysed for its text as it is now: 1 for an L2 file.
word analyse
    cbuf l2-file? not if 0 ret end
    g_ana_buf @ cbuf == g_ana_chg @ g_changes @ == and if 1 ret end
    cbuf buf-abs ctb tb_text
    with pa pn ta tn in
        pa @ pn @ ta @ tn @ ll_analyse
        # (the analysis keeps the path and the text: the ones before go now)
        g_ana_path @ if g_ana_path @ g_ana_pathn @ str_free g_ana_text @ g_ana_textn @ str_free end
        g_ana_path pa @ ! g_ana_pathn pn @ ! g_ana_text ta @ ! g_ana_textn tn @ !
        g_ana_buf cbuf ! g_ana_chg g_changes @ !
        1
    end
end

#cursor-token [*] -> [* | i]
# The index of the analysed document's token at the cursor (or before it).
word cursor-token 0 cpos ll_tok_index end

#stack-at-cursor [*] -> [*, addr | len]
# The stack after the token at the cursor, when it is in a word's body
# (a new string; "" outside one, or outside L2).
word stack-at-cursor
    analyse not if "" str_copy ret end
    cursor-token dup 0 < if drop "" str_copy ret end
    _ls_stack_at not if 2drop "" str_copy end
end

#stack-line [*] -> [*, addr | len]
# The stack at the cursor, as shown (the analysis's string, kept until
# the cursor or the text moves).
word stack-line
    g_stk_buf @ cbuf == g_stk_chg @ g_changes @ == and g_stk_pos @ cpos == and if g_stk_text @ g_stk_n @ ret end
    # (in a big text, while the typing goes on, the stack shown stays: the
    # analysis, of the whole text, runs once it pauses)
    g_headless @ not g_stk_text @ 0 != and g_stk_buf @ cbuf == and g_stk_chg @ g_changes @ != and
    ctb tb_len 100000 > and monotonic_ns g_changed_at @ - 300000000 < and if
        g_stk_timer @ if g_stk_timer @ ev_cancel end
        g_stk_timer g_loop @ 320 0 q( drop g_stk_timer 0 ! draw g_scr @ tui_render ) ev_timer !
        g_stk_text @ g_stk_n @ ret
    end
    g_stk_text @ if g_stk_text @ g_stk_n @ str_free end
    stack-at-cursor g_stk_n swap ! g_stk_text swap !
    g_stk_buf cbuf ! g_stk_chg g_changes @ ! g_stk_pos cpos !
    g_stk_text @ g_stk_n @
end

global g_shints                 # the stack hints of the current L2 buffer: line, byte column,
global g_shints_buf             # ... text (4 cells each, as a server's inlay hints), for that
global g_shints_chg             # ... buffer at that change
global g_stackhints             # :set stackhints: the stack after each line of a word, shown
global g_stackline              # :set stackline: only on the cursor's line

#shints-clear [*] -> [*]
word shints-clear
    g_shints @ 0 == if 8 da_new g_shints! ret end
    g_shints @ da_len 4 / upto 4 * 2 + g_shints @ over da_get g_shints @ rot 1 + da_get str_free end
    g_shints @ da_clear g_shints!
end

#stack-hints [*] -> [* | hints]
# The current L2 buffer's stack hints (the stack after the last token of
# each line of a word's body that changes it, as `l2 stack` follows it):
# lines, columns and texts as draw-hints takes them.
word stack-hints
    g_shints_buf @ cbuf == g_shints_chg @ g_changes @ == and g_shints @ 0 != and if g_shints @ ret end
    shints-clear
    cbuf g_shints_buf! g_changes @ g_shints_chg!
    analyse not if g_shints @ ret end
    0 _ll_ftoks
    with toks in
        ll_ndefs upto
            with d in
                d @ 3 ll_def 0 == d @ 2 ll_def LD_WORD == and if
                    d @ ll_stack_rows
                    with rows in
                        rows @ da_len 2 / upto
                            2 *
                            with r in
                                toks @ rows @ r @ da_get 2 ll_tok
                                with line in
                                    # (a line's last row)
                                    r @ 2 + rows @ da_len < if toks @ rows @ r @ 2 + da_get 2 ll_tok line @ == else 0 end
                                    not if
                                        g_shints @ line @ da_push toks @ rows @ r @ da_get 1 ll_tok da_push
                                        rows @ r @ 1 + da_get ll_stack_text
                                        with ha hn in ha @ da_push hn @ da_push end
                                        g_shints!
                                    end
                                end
                            end
                        end
                        rows @ ll_rows_free
                    end
                end
            end
        end
    end
    g_shints @
end

#buf-vhints [*, buf | line] -> [* | hints]
# The hints drawn after the buffer's line (a server's inlay hints, or the
# stack hints of an L2 file), 0 for none.
word buf-vhints
    with b l in
        b @ lsp-doc
        with d in
            d @ if g_lsp_hints @ if d @ Ldoc.hints@ else 0 end ret end
        end
        g_stackhints @ b @ cbuf == and b @ l2-file? and not if 0 ret end
        g_stackline @ l @ cline != and if 0 ret end
        stack-hints
    end
end

# (the words' kinds: macros, compile-time words, :asm words, locals)

global g_kinds                  # the current L2 buffer's coloured word tokens: start, end,
global g_kinds_buf              # ... class (3 cells each, in order), for that buffer
global g_kinds_chg              # ... at that change
global g_kinds_ct               # per definition: 0 not known yet, 1 runtime, 2 compile-time
global g_wordkinds              # :set wordkinds: the words coloured by kind

#block-opener? [*, addr | len] -> [* | flag]
# Whether the word opens a block that an end closes (if aside).
word block-opener?
    with a n in "word while for upto range with match struct cstruct cunion begin private" a @ n @ word-in? end
end

#def-end-tok [*, toks, text, text_len | i] -> [* | e]
# The end of the definition whose name is token i (-1 for none): the blocks
# inside counted (elif takes back the if after it).
word def-end-tok
    with toks ta tn i in
        0 i @ 1 +
        with depth j in
            while j @ toks @ ll_ntoks < do
                toks @ j @ 4 ll_tok LK_WORD == if
                    ta @ tn @ toks @ j @ ll_text
                    with xa xn in
                        xa @ xn @ "end" streq xa @ xn @ "again" streq or xa @ xn @ "elif" streq or if
                            depth @ 0 == if j @ ret end
                            depth depth @ 1 - !
                        elif xa @ xn @ block-opener? xa @ xn @ "if" streq or if
                            depth depth @ 1 + !
                        end
                    end
                end
                j j @ 1 + !
            end
            -1
        end
    end
end

#ct-mark? [*, toks, text, text_len | i] -> [* | flag]
# Whether token i is immediate or compile-only.
word ct-mark?
    with toks ta tn i in
        i @ toks @ ll_ntoks >= if 0 ret end
        toks @ i @ 4 ll_tok LK_WORD != if 0 ret end
        "immediate compile-only" ta @ tn @ toks @ i @ ll_text word-in?
    end
end

#def-ct? [* | def] -> [* | flag]
# Whether the definition is a word marked immediate or compile-only (after
# its end; found once an analysis).
word def-ct?
    with d in
        while g_kinds_ct @ da_len d @ <= do g_kinds_ct @ 0 da_push g_kinds_ct! end
        g_kinds_ct @ d @ da_get
        dup 0 == if
            drop 1
            d @ 2 ll_def LD_WORD == if
                d @ 3 ll_def
                with f in
                    f @ _ll_ftoks ll_texts @ f @ strlist_get
                    with toks ta tn in
                        toks @ ta @ tn @ f @ d @ 4 ll_def ll_tok_index def-end-tok
                        with e in
                            e @ 0 >= if
                                toks @ ta @ tn @ e @ 1 + ct-mark? toks @ ta @ tn @ e @ 2 + ct-mark? or if drop 2 end
                            end
                        end
                    end
                end
            end
            dup g_kinds_ct @ swap d @ da_set
        end
        2 ==
    end
end

#kinds-add [*, start, end | class] -> [*]
word kinds-add
    with s e c in g_kinds @ s @ da_push e @ da_push c @ da_push g_kinds! end
end

#word-kind [*, addr | len] -> [* | class]
# The class of a word that names a definition: a macro's, an :asm word's,
# a compile-time word's (0 for any other).
word word-kind
    ll_find
    with d in
        d @ 0 < if 0 ret end
        d @ 2 ll_def
        with k in
            k @ LD_MACRO == if HL_MACRO ret end
            k @ LD_ASM == if HL_ASM ret end
            k @ LD_WORD == if d @ def-ct? if HL_CT ret end end
            0
        end
    end
end

#kinds-of [*] -> [* | kinds]
# The current L2 buffer's words coloured by kind (made once a change):
# locals (with's names, a named for, upto or range's, where they are
# seen), and the words naming macros, :asm words and compile-time words.
word kinds-of
    g_kinds_buf @ cbuf == g_kinds_chg @ g_changes @ == and g_kinds @ 0 != and if g_kinds @ ret end
    g_kinds @ 0 == if 64 da_new g_kinds! 64 da_new g_kinds_ct! end
    g_kinds @ da_clear g_kinds! g_kinds_ct @ da_clear g_kinds_ct!
    cbuf g_kinds_buf! g_changes @ g_kinds_chg!
    analyse not if g_kinds @ ret end
    0 _ll_ftoks g_ana_text @ g_ana_textn @ strlist_new 16 da_new 0 0
    with toks ta tn locs blk i def in
        while i @ toks @ ll_ntoks < do
            toks @ i @ 4 ll_tok LK_WORD == if
                ta @ tn @ toks @ i @ ll_text
                with xa xn in
                    xa @ xn @ "with" streq if
                        blk @ locs @ strlist_len da_push blk swap !
                        i i @ 1 + !
                        while i @ toks @ ll_ntoks < if toks @ i @ 4 ll_tok LK_WORD == if ta @ tn @ toks @ i @ ll_text "in" streq not else 0 end else 0 end do
                            locs @ ta @ tn @ toks @ i @ ll_text strlist_push locs swap !
                            toks @ i @ 0 ll_tok toks @ i @ 1 ll_tok HL_LOCAL kinds-add
                            i i @ 1 + !
                        end
                        i i @ 1 + !
                    elif "for upto range" xa @ xn @ word-in? if
                        blk @ locs @ strlist_len da_push blk swap !
                        i @ 2 + toks @ ll_ntoks < if toks @ i @ 1 + 4 ll_tok LK_WORD == ta @ tn @ toks @ i @ 2 + ll_text "in" streq and else 0 end
                        if
                            locs @ ta @ tn @ toks @ i @ 1 + ll_text strlist_push locs swap !
                            toks @ i @ 1 + 0 ll_tok toks @ i @ 1 + 1 ll_tok HL_LOCAL kinds-add
                            i i @ 3 + !
                        else
                            i i @ 1 + !
                        end
                    elif xa @ xn @ "macro" streq if
                        # (its body: to the ;)
                        while i @ toks @ ll_ntoks < if toks @ i @ 4 ll_tok LK_PUNCT == if ta @ tn @ toks @ i @ ll_text ";" streq not else 1 end else 0 end do i i @ 1 + ! end
                        i i @ 1 + !
                    elif "end again elif" xa @ xn @ word-in? if
                        blk @ da_len if blk @ da_pop with b2 v in locs @ v @ 2 * da_truncate locs swap ! blk b2 @ ! end end
                        i i @ 1 + !
                    elif xa @ xn @ block-opener? xa @ xn @ "if" streq or if
                        blk @ locs @ strlist_len da_push blk swap !
                        "word struct cstruct cunion" xa @ xn @ word-in? def swap !
                        i i @ 1 + !
                    elif "const global sized_global :asm field cfield extern callback import" xa @ xn @ word-in? if
                        def 1 ! i i @ 1 + !
                    else
                        def @ if
                            def 0 !
                        elif locs @ xa @ xn @ strlist_index_of 0 >= if
                            toks @ i @ 0 ll_tok toks @ i @ 1 ll_tok HL_LOCAL kinds-add
                        else
                            xa @ xn @ word-kind
                            with c in c @ if toks @ i @ 0 ll_tok toks @ i @ 1 ll_tok c @ kinds-add end end
                        end
                        i i @ 1 + !
                    end
                end
            else
                i i @ 1 + !
            end
        end
        locs @ strlist_free blk @ da_free
    end
    g_kinds @
end

#kinds-line [*, buf, line | len] -> [* | flag]
# g_semb set to the classes of the words on the line (len bytes) of the
# current L2 buffer: 1 when it has some.
word kinds-line
    with b l n in
        g_wordkinds @ b @ cbuf == and b @ l2-file? and not if 0 ret end
        kinds-of l @ lstart
        with ks ls in
            # (the first that ends past the line's start)
            0 ks @ da_len 3 /
            with lo hi in
                while lo @ hi @ < do
                    lo @ hi @ + 2 /
                    with m in ks @ m @ 3 * 1 + da_get ls @ <= if lo m @ 1 + ! else hi m @ ! end end
                end
                lo @ 3 * ks @ da_len >= if 0 ret end
                ks @ lo @ 3 * da_get ls @ n @ + >= if 0 ret end
                g_semb @ 0 == if 256 strbuf_new g_semb! end
                g_semb @ strbuf_reset drop
                n @ upto drop g_semb @ 0 strbuf_append_char drop end
                lo @ 3 *
                with j in
                    while j @ ks @ da_len < if ks @ j @ da_get ls @ n @ + < else 0 end do
                        ks @ j @ da_get ls @ - 0 max ks @ j @ 1 + da_get ls @ - n @ min ks @ j @ 2 + da_get
                        with p q c in
                            q @ p @ - 0 max upto p @ + g_semb @ strbuf_data swap + c @ c! end
                        end
                        j j @ 3 + !
                    end
                end
                1
            end
        end
    end
end

#name-at-cursor [*] -> [*, addr | len]
# The token at the cursor (a new string, "" for none).
word name-at-cursor
    ctb tb_text cpos
    with a n p in
        p @ n @ < if a @ p @ + c@ byte-class 0 != else 0 end not if a @ n @ str_free "" str_copy ret end
        p @ p @
        with st e in
            while st @ 0 > if a @ st @ 1 - + c@ byte-class 0 != else 0 end do st st @ 1 - ! end
            while e @ n @ < if a @ e @ + c@ byte-class 0 != else 0 end do e e @ 1 + ! end
            a @ st @ + e @ st @ - str_copy
        end
        a @ n @ str_free
    end
end

#short-path [*, addr | len] -> [*, addr | len]
# A path in the L2 tree from the tree (a part of the path), else the path.
word short-path
    with a n in
        a @ n @ ll_root @ ll_root_n @ starts_with? n @ ll_root_n @ > and if
            a @ ll_root_n @ + c@ 47 == if a @ ll_root_n @ + 1 + n @ ll_root_n @ - 1 - ret end
        end
        a @ n @
    end
end

#c-hover [*] -> [*]
# K: the word at the cursor's effect, where it is defined and its comment,
# in a box over the windows (until the next key).
word c-hover
    cbuf "hoverProvider" lsp-cap dup if lsp-hover ret end drop
    analyse not if "K: not an L2 file" say-err ret end
    name-at-cursor
    with a n in
        a @ n @ ll_find
        with d in
            d @ 0 < if "not defined in the analysis: " a @ n @ str_cat say-err-str a @ n @ str_free ret end
            g_popup @ strbuf_reset a @ n @ strbuf_append
            d @ ll_effect
            with ea en in en @ if "  " strbuf_append ea @ en @ strbuf_append end end
            10 strbuf_append_char
            ll_paths @ d @ 3 ll_def strlist_get short-path strbuf_append 58 strbuf_append_char
            d @ 3 ll_def _ll_ftoks d @ 3 ll_def d @ 4 ll_def ll_tok_index 2 ll_tok 1 + strbuf_append_int
            d @ ll_doc
            with da dn in
                # (without the header line, which the first line shows)
                a @ n @ " [" str_cat
                with ha hn in
                    da @ dn @ ha @ hn @ starts_with? if
                        da @ dn @ 10 index_of_byte dup 0 < if drop dn @ end
                        da @ over + dn @ rot - dup if 1 - swap 1 + swap end
                    else
                        da @ dn @
                    end
                    ha @ hn @ str_free
                end
                with xa xn in
                    xn @ if 10 strbuf_append_char 10 strbuf_append_char xa @ xn @ strbuf_append end
                end
                da @ dn @ str_free
            end
            drop
        end
        a @ n @ str_free
    end
end

#jump-drop-last [*] -> [*]
# The jump list's last entry removed (its mark freed).
word jump-drop-last
    g_jumps @ da_pop swap da_pop
    with m arr b in
        g_jumps arr @ !
        b @ Buf.tb@ m @ tb_mark_free
    end
end

#jump-count [*] -> [* | n]
word jump-count g_jumps @ da_len 2 / end

#jump-at [* | i] -> [*, buf | pos]
word jump-at
    2 * g_jumps @ over da_get swap 1 + g_jumps @ swap da_get tb_mark_pos
end

#jump-go [* | i] -> [*]
# To the jump list's entry.
word jump-go
    dup g_jidx swap !
    jump-at
    with b pos in
        b @ cbuf != if g_win @ b @ win-show end
        pos @ tlen min cpos! clamp-normal set-want
    end
end

#jump-push [*] -> [*]
# The cursor recorded as a jump (before a jump: G, gg, a search, %, { },
# marks, :N, gd): the entries after the one Ctrl-O went back to dropped,
# the same line not twice in a row, the oldest dropped past 100.
word jump-push
    g_jumped 1 !
    while jump-count g_jidx @ > do jump-drop-last end
    jump-count 0 > if
        jump-count 1 - jump-at
        with b pos in
            b @ cbuf == if pos @ tlen min line-of cline == if jump-count g_jidx swap ! ret end end
        end
    end
    g_jumps cbuf push g_jumps ctb cpos 0 tb_mark_new push
    jump-count 100 > if
        g_jumps @ 0 da_remove swap 0 da_remove
        with b arr m in
            g_jumps arr @ !
            b @ Buf.tb@ m @ tb_mark_free
        end
    end
    jump-count g_jidx swap !
end

#c-jump-forward [*] -> [*]
# Ctrl-I (Tab): forward in the jump list, after Ctrl-O.
word c-jump-forward
    g_jidx @ jump-count 1 - >= if "no jump to go forward to" say-err ret end
    g_jidx @ 1 + jump-go
end

#c-jump-back [*] -> [*]
# Ctrl-O: back in the jump list (the cursor recorded first, for Ctrl-I).
word c-jump-back
    g_jidx @ jump-count == if
        jump-push
        jump-count 1 - g_jidx swap !
    end
    g_jidx @ 1 < if "no jump to go back to" say-err ret end
    g_jidx @ 1 - jump-go
end

#c-definition [*] -> [*]
# gd: to the definition of the word at the cursor (its file opened when it
# is another; Ctrl-O goes back).
word c-definition
    cbuf "definitionProvider" lsp-cap dup if LQ_DEF lsp-goto ret end drop
    analyse not if "gd: not an L2 file" say-err ret end
    name-at-cursor
    with a n in
        a @ n @ ll_find
        a @ n @ str_free
        with d in
            d @ 0 < if "no definition found" say-err ret end
            jump-push
            d @ 3 ll_def 0 != if
                ll_paths @ d @ 3 ll_def strlist_get str_copy
                with pa pn in
                    g_win @ pa @ pn @ buf-open win-show
                    pa @ pn @ str_free
                end
            end
            d @ 4 ll_def cpos! clamp-normal set-want
        end
    end
end

#c-declaration [*] -> [*]
# gD: to the declaration of the word at the cursor, as the server knows it
# (without one, as gd).
word c-declaration
    cbuf "declarationProvider" lsp-cap dup if LQ_DECL lsp-goto ret end drop
    cbuf lsp-of if "gD: the server has no declarations" say-err ret end
    c-definition
end

# ---------------------------------------------------------------------------
#  L2: the asm pane (:asm), a word's machine code beside its source

global g_asm_buf                # the pane's buffer (0 until :asm)
global g_asm_src                # the buffer whose word it shows (0: none)
global g_asm_word               # the word (a strbuf)
global g_asm_o                  # the -O level
global g_asm_map                # per line of the pane: the source line its code is from (-1: none)
global g_asm_sl                 # the lines the cursors were on when last kept together
global g_asm_al
global g_asm_pid                # the build running (0: none), its child watcher
global g_asm_cw
global g_asm_base               # its files' paths without their extensions (a strbuf), the
global g_asm_copy               # ... copy of the source it built (a strbuf)

#asm? [* | buf] -> [* | flag]
word asm? dup 0 != swap g_asm_buf @ == and end

#asm-mangle [*, addr | len] -> [*, addr | len]
# The word's label, as the compiler writes it (w_ and the name: letters,
# digits and _ as they are, another byte as _ and two hex digits; a new
# string).
word asm-mangle
    with a n in
        64 strbuf_new "w_" strbuf_append
        n @ if a @ c@ is_digit? if "_" strbuf_append end end
        n @ upto
            a @ + c@
            with c in
                c @ is_alnum? c @ 95 == or if c @ strbuf_append_char else
                    95 strbuf_append_char "0123456789abcdef" drop c @ 4 shr + c@ strbuf_append_char
                    "0123456789abcdef" drop c @ 15 band + c@ strbuf_append_char
                end
            end
        end
        strbuf_detach
    end
end

#asm-word-here [*] -> [*, addr | len]
# The word :asm shows: the one the token at the cursor names (a word or an
# :asm word), else the one whose body the cursor is in ("" for none; a
# new string).
word asm-word-here
    analyse not if "" str_copy ret end
    name-at-cursor
    with na nn in
        nn @ if
            na @ nn @ ll_find
            with d in
                d @ 0 >= if d @ 2 ll_def dup LD_WORD == swap LD_ASM == or if na @ nn @ ret end end
            end
        end
        na @ nn @ str_free
    end
    0 _ll_ftoks
    with toks in
        ll_ndefs upto
            with d in
                d @ 3 ll_def 0 == d @ 2 ll_def LD_WORD == and if
                    d @ ll_body
                    with f t in
                        f @ 0 > t @ toks @ ll_ntoks < and if
                            toks @ f @ 1 - 0 ll_tok cpos <= toks @ t @ 1 ll_tok cpos >= and if
                                d @ ll_def_name str_copy ret
                            end
                        end
                    end
                end
            end
        end
    end
    "" str_copy
end

#asm-annot [*, addr | len] -> [*, file, file_len | line]
# An annotation's file and line (`; FILE:LINE  TEXT`, the line from 1),
# or 0 0 0 for a line that is none.
word asm-annot
    trim
    with a n in
        n @ 3 < if 0 0 0 ret end
        a @ c@ 59 != a @ 1 + c@ 32 != or if 0 0 0 ret end
        a @ 2 + n @ 2 - 58 index_of_byte
        with c in
            c @ 1 < if 0 0 0 ret end
            a @ 2 + c @ + 1 + n @ 3 - c @ - 32 index_of_byte
            with e in
                e @ 1 < if 0 0 0 ret end
                a @ 3 + c @ + e @ parse_int not if drop 0 0 0 ret end
                a @ 2 + c @ rot
            end
        end
    end
end

#asm-size [*, nm, nm_len, label | label_len] -> [* | size]
# The bytes of the label's code: from its address in nm -n's listing to
# the next global symbol's (-1 when not known).
word asm-size
    with ma mn la ln in
        ma @ mn @ lines -1 -1
        with sl at sz in
            sl @ strlist_len upto
                sl @ swap strlist_get
                with xa xn in
                    xn @ 19 > if
                        xa @ 17 + c@
                        with ty in
                            at @ 0 >= sz @ 0 < and ty @ 84 == and if
                                xa @ 16 parse_hex if at @ - sz swap ! else drop end
                            end
                            at @ 0 < xa @ 19 + xn @ 19 - la @ ln @ streq and if
                                xa @ 16 parse_hex if at swap ! else drop end
                            end
                        end
                    end
                end
            end
            sl @ strlist_free
            sz @
        end
    end
end

#asm-text [*, asm, asm_len, nm, nm_len, out, out_len | code] -> [*, addr | len]
# The pane's text for the build's results (its header, then the word's
# code, or the build's errors), g_asm_map made for it (a new string).
word asm-text
    with aa an ma mn oa on code in
        g_asm_map @ if g_asm_map @ da_free end 64 da_new g_asm_map!
        g_asm_word @ strbuf_str asm-mangle
        with la ln in
            1024 strbuf_new "; " strbuf_append g_asm_word @ strbuf_str strbuf_append
            code @ if
                "  -O" strbuf_append g_asm_o @ strbuf_append_int ": the build failed\n" strbuf_append
                g_asm_map @ -1 da_push g_asm_map!
                # (the copy's name in the messages: the file's)
                oa @ on @ g_asm_copy @ strbuf_str path_base_of g_asm_src @ buf-abs
                with pa pn in pa @ pn @ path_base_of replace pa @ pn @ str_free end
                with ra rn in ra @ rn @ strbuf_append ra @ rn @ str_free end
                oa @ on @ lines
                with el in
                    el @ strlist_len upto drop g_asm_map @ -1 da_push g_asm_map! end
                    el @ strlist_free
                end
                la @ ln @ str_free
                strbuf_detach ret
            end
            aa @ an @ lines -1 0 -1 la @ ln @ ":" str_cat
            with sb sl from size cur lca lcn in
                # (the label's line, then its code to the next symbol's)
                sl @ strlist_len upto
                    with i in
                        from @ 0 < if sl @ i @ strlist_get lca @ lcn @ streq if from i @ ! end end
                    end
                end
                lca @ lcn @ str_free
                ma @ mn @ la @ ln @ asm-size size swap !
                sb @ "  " strbuf_append size @ 0 < if "?" strbuf_append else size @ strbuf_append_int end
                " bytes  -O" strbuf_append g_asm_o @ strbuf_append_int 10 strbuf_append_char drop
                g_asm_map @ -1 da_push g_asm_map!
                from @ 0 < if
                    sb @ "; no code: not compiled (not reached, or inlined)\n" strbuf_append drop
                    g_asm_map @ -1 da_push g_asm_map!
                else
                    from @ 1 +
                    with i in
                        while i @ sl @ strlist_len < if
                            sl @ i @ strlist_get
                            with xa xn in
                                xn @ 0 == if 1 else
                                    xa @ c@ dup 32 == over 9 == or swap 46 == or xa @ xn @ "L_" starts_with? or
                                end
                            end
                        else 0 end do
                            sl @ i @ strlist_get
                            with xa xn in
                                xa @ xn @ asm-annot
                                with fa fn l in
                                    fn @ if fa @ fn @ g_asm_copy @ strbuf_str path_base_of streq else 0 end
                                    if
                                        # (the copy's name: the file's)
                                        sb @ xa @ fa @ xa @ - strbuf_append g_asm_src @ buf-abs
                                        with pa pn in pa @ pn @ path_base_of strbuf_append pa @ pn @ str_free end
                                        fa @ fn @ + xa @ xn @ + fa @ fn @ + - strbuf_append drop
                                        l @ 1 - cur swap !
                                    else
                                        fn @ if cur -1 ! end
                                        sb @ xa @ xn @ strbuf_append drop
                                    end
                                end
                                sb @ 10 strbuf_append_char drop
                                g_asm_map @ cur @ da_push g_asm_map!
                            end
                            i i @ 1 + !
                        end
                    end
                end
                sl @ strlist_free
                la @ ln @ str_free
                sb @ strbuf_detach
            end
        end
    end
end

#asm-path [*, ext | ext_len] -> [*, addr | len]
# One of the build's files (a new string).
word asm-path with ea en in g_asm_base @ strbuf_str ea @ en @ str_cat end end

#asm-read [*, ext | ext_len] -> [*, addr | len]
# One of the build's files' text, the file removed ("" when it is not
# there; a new string).
word asm-read
    asm-path
    with pa pn in
        pa @ pn @ file_read not if 2drop "" str_copy end
        pa @ pn @ unlink drop pa @ pn @ str_free
    end
end

#asm-done [* | code] -> [*]
# The build ended: the pane's text made from what it wrote.
word asm-done
    with code in
        0 g_asm_pid! 0 g_asm_cw!
        g_asm_copy @ strbuf_str unlink drop
        ".asm" asm-read ".nm" asm-read ".err" asm-read ".o" asm-path 2dup unlink drop str_free
        with aa an ma mn oa on in
            aa @ an @ ma @ mn @ oa @ on @ code @ 1 == an @ 0 == or asm-text
            with ta tn in
                ta @ tn @ tb_from dup tb_mark_saved
                g_asm_buf @ swap buf-retext
                ta @ tn @ str_free
            end
            aa @ an @ str_free ma @ mn @ str_free oa @ on @ str_free
        end
        -1 g_asm_sl! -1 g_asm_al!
        asm-sync
        g_headless @ not if draw g_scr @ tui_render end
    end
end

#asm-build [*] -> [*]
# The source buffer's text built (a copy beside its file) as an object
# with the -O level, its assembly annotated with the source lines, the
# assembly put through nasm and nm for the word's size; in the
# background on a terminal.
word asm-build
    g_asm_pid @ if ret end
    g_asm_src @ 0 == if ret end
    find-compiler
    g_asm_src @ buf-abs
    with pa pn in
        pa @ pn @ path_dir
        with da dn in
            64 strbuf_new ".lev-" strbuf_append getpid strbuf_append_int "-asm-" strbuf_append
            pa @ pn @ path_base_of strbuf_append strbuf_detach
            with xa xn in
                da @ dn @ xa @ xn @ path_join
                with ca cn in
                    g_asm_copy @ strbuf_reset ca @ cn @ strbuf_append drop
                    g_asm_base @ strbuf_reset ca @ cn @ 3 - 0 max strbuf_append drop
                    ca @ cn @ str_free
                end
                xa @ xn @ str_free
            end
            g_asm_src @ Buf.tb@ tb_text
            with ta tn in g_asm_copy @ strbuf_str ta @ tn @ file_write drop ta @ tn @ str_free end
            "sh" cmd_new "-c" cmd_arg
            "exec >\"$7\" 2>&1\n\"$1\" \"$2\" --artifact obj -O\"$3\" --emit-asm --annotate-asm -o \"$4\" || exit 1\nnasm -f elf64 -o \"$5\" \"$4\" >/dev/null 2>&1 && nm -n \"$5\" >\"$6\" 2>/dev/null\nexit 0\n" cmd_arg
            "sh" cmd_arg g_compiler @ g_compiler_n @ cmd_arg g_asm_copy @ strbuf_str cmd_arg
            g_asm_o @ int>str cmd_arg
            ".asm" asm-path 2dup >r >r cmd_arg r> r> str_free
            ".o" asm-path 2dup >r >r cmd_arg r> r> str_free
            ".nm" asm-path 2dup >r >r cmd_arg r> r> str_free
            ".err" asm-path 2dup >r >r cmd_arg r> r> str_free
            da @ dn @ cmd_cwd
            with cmd in
                cmd @ -1 -1 -1 cmd_spawn_fds
                cmd @ cmd_free
                with pid in
                    pid @ 0 < if "asm: cannot run sh" say-err g_asm_copy @ strbuf_str unlink drop
                    elif g_headless @ if
                        pid @ wait_code asm-done
                    else
                        pid @ g_asm_pid!
                        g_loop @ pid @ &asm-done quot ev_child g_asm_cw!
                        "asm: building " g_asm_word @ strbuf_str str_cat say-str
                    end
                end
            end
        end
        pa @ pn @ str_free
    end
end

#asm-buf [*] -> [* | buf]
# The pane's buffer, made the first time.
word asm-buf
    g_asm_buf @ if g_asm_buf @ ret end
    "" tb_from dup tb_mark_saved buf-new
    with b in
        "[asm]" str_copy
        with xa xn in b @ xa @ Buf.name! b @ xn @ Buf.namen! end
        b @ g_asm_buf!
        64 strbuf_new g_asm_word! 256 strbuf_new g_asm_base! 256 strbuf_new g_asm_copy!
        g_asm_o @ 0 == if 2 g_asm_o! end
        b @
    end
end

#asm-window [*] -> [* | win]
# The window that shows the pane, 0 for none.
word asm-window
    g_wins @ da_len upto g_wins @ swap da_get dup Win.buf@ asm? if ret end drop end
    0
end

#src-window [*] -> [* | win]
# A window that shows the pane's source, 0 for none.
word src-window
    g_wins @ da_len upto g_wins @ swap da_get dup Win.buf@ g_asm_src @ == if ret end drop end
    0
end

#ex-asm [*] -> [*]
# :asm [-ON] [WORD]: the machine code of the word at the cursor (or WORD),
# built with -ON (as the last :asm, -O2 the first time), in a pane at the
# right; in the pane, the same word again.
word ex-asm
    asm-buf drop
    ex-arg split_ws
    with args in
        "" str_copy
        with wa wn in
            args @ strlist_len upto
                args @ swap strlist_get
                with xa xn in
                    xn @ 3 == xa @ xn @ "-O" starts_with? and if
                        xa @ 2 + c@ 48 - dup 0 >= over 3 <= and if g_asm_o! else drop end
                    else
                        wa @ wn @ str_free xa @ xn @ str_copy wn swap ! wa swap !
                    end
                end
            end
            args @ strlist_free
            cbuf asm? if
                g_asm_src @ 0 == if wa @ wn @ str_free "asm: its file's buffer is gone" say-err ret end
                wn @ if g_asm_word @ strbuf_reset wa @ wn @ strbuf_append drop end
            else
                cbuf l2-file? not if wa @ wn @ str_free "asm: not an L2 file" say-err ret end
                wn @ 0 == if wa @ wn @ str_free asm-word-here wn swap ! wa swap ! end
                wn @ 0 == if wa @ wn @ str_free "asm: no word here" say-err ret end
                cbuf g_asm_src!
                g_asm_word @ strbuf_reset wa @ wn @ strbuf_append drop
                cline g_asm_sl!
            end
            wa @ wn @ str_free
        end
    end
    # (the pane: at the right of the file's window, which stays the current one)
    asm-window 0 == if
        NK_COLS win-room? if
            g_win @
            with prev in
                NK_COLS g_asm_buf @ win-split
                NK_COLS 0 win-to-edge
                g_win prev @ !
            end
        end
    end
    asm-build
end

#asm-move [*, win | line] -> [*]
# The window's cursor to the line (its first non-blank), the window
# scrolled to show it.
word asm-move
    with w l in
        g_win @
        with saved in
            w @ g_win!
            l @ 0 max nlines 1 - min first-nonblank cpos!
            scroll-to-cursor
            saved @ g_win!
        end
    end
end

#asm-sync [*] -> [*]
# After a key: the pane's cursor and its source's kept together: the
# source's line moved to, the first code from it; the code's line moved
# to, the line it is from.
word asm-sync
    g_asm_buf @ 0 == g_asm_src @ 0 == or g_asm_map @ 0 == or if ret end
    asm-window src-window
    with aw sw in
        aw @ 0 == sw @ 0 == or if ret end
        cbuf asm? if
            cline g_asm_al @ == if ret end
            cline g_asm_al!
            cline g_asm_map @ da_len < if g_asm_map @ cline da_get else -1 end
            with l in l @ 0 >= if sw @ l @ asm-move l @ g_asm_sl! end end
            ret
        end
        cbuf g_asm_src @ != if ret end
        cline g_asm_sl @ == if ret end
        cline g_asm_sl!
        g_asm_map @ cline da_find
        with i in i @ 0 >= if aw @ i @ asm-move i @ g_asm_al! end end
    end
end

#effect-items [*, addr | len] -> [* | n]
# The items of one side of an effect (between its brackets): those
# between commas, | and spaces, * aside; -1 when one is ... (not known).
word effect-items
    with a n in
        a @ n @ str_copy
        with ca cn in
            cn @ upto ca @ + dup c@ dup 44 == swap 124 == or if 32 c! else drop end end
            ca @ cn @ split_ws
            with sl in
                0
                sl @ strlist_len upto
                    sl @ swap strlist_get
                    with xa xn in
                        xa @ xn @ "..." streq if drop -1000000 end
                        xa @ xn @ "*" streq not if 1 + end
                    end
                end
                dup 0 < if drop -1 end
                sl @ strlist_free
            end
            ca @ cn @ str_free
        end
    end
end

#effect-shape [*, addr | len] -> [*, nin, nout | ok]
# The numbers of inputs and outputs of the first `[...] -> [...]` in the
# text (names ignored, * the rest; ok 0 for none, or a side not known).
word effect-shape
    with a n in
        a @ n @ 91 index_of_byte
        dup 0 < if drop 0 0 0 ret end
        with i1 in
            a @ i1 @ + n @ i1 @ - 93 index_of_byte dup 0 < if drop 0 0 0 ret end i1 @ +
            with j1 in
                a @ j1 @ + n @ j1 @ - "->" index_of dup 0 < if drop 0 0 0 ret end j1 @ +
                with ar in
                    a @ ar @ + n @ ar @ - 91 index_of_byte dup 0 < if drop 0 0 0 ret end ar @ +
                    with i2 in
                        a @ i2 @ + n @ i2 @ - 93 index_of_byte dup 0 < if drop 0 0 0 ret end i2 @ +
                        with j2 in
                            a @ i1 @ + 1 + j1 @ i1 @ - 1 - effect-items
                            a @ i2 @ + 1 + j2 @ i2 @ - 1 - effect-items
                            2dup 0 >= swap 0 >= and
                        end
                    end
                end
            end
        end
    end
end

global g_eff_defs               # the :effect picker's definitions (a dyn_arr), in its order

#ex-effect [*] -> [*]
# :effect EFFECT: the words whose stack effect has EFFECT's shape (as many
# inputs and outputs; names ignored, * the rest), in a picker: the L2
# server's (workspace/symbol, effect:EFFECT) with :set l2lsp, else those
# the analysis of the buffer read.
word ex-effect
    ex-arg
    with ea en in
        ea @ en @ effect-shape
        with qi qo ok in
            ok @ not if "effect: a stack effect, as [* | ptr, int] -> [* | int]" say-err ret end
            cbuf "workspaceSymbolProvider" lsp-cap
            dup if
                "effect:" ea @ en @ str_cat
                with qa qn in LQ_WSYM qa @ qn @ lsp-symbols qa @ qn @ str_free end
                ret
            end
            drop
            analyse not if "effect: not an L2 file" say-err ret end
            g_eff_defs @ if g_eff_defs @ da_free end 16 da_new g_eff_defs!
            strlist_new
            with sl in
                ll_ndefs upto
                    with d in
                        d @ ll_effect
                        with fa fn in
                            fn @ if
                                fa @ fn @ effect-shape
                                with ni no fok in
                                    fok @ ni @ qi @ == and no @ qo @ == and d @ ll_def_name ll_find d @ == and if
                                        64 strbuf_new d @ ll_def_name strbuf_append "  " strbuf_append fa @ fn @ strbuf_append
                                        "  " strbuf_append ll_paths @ d @ 3 ll_def strlist_get path_base_of strbuf_append
                                        strbuf_detach
                                        with xa xn in sl @ xa @ xn @ strlist_push sl swap ! end
                                        g_eff_defs @ d @ da_push g_eff_defs!
                                    end
                                end
                            end
                        end
                    end
                end
                sl @ strlist_len 0 == if sl @ lsp-sl-free "effect: no word has that shape" say-err ret end
                # (the picker's strings copied: it takes its list)
                strlist_new
                with pl in
                    sl @ strlist_len upto sl @ swap strlist_get str_copy with xa xn in pl @ xa @ xn @ strlist_push pl swap ! end end
                    g_eff_list @ if g_eff_list @ lsp-sl-free end sl @ g_eff_list!
                    pl @ "words with that effect" &effect-chosen quot pick-from
                end
            end
        end
    end
end

global g_eff_list               # the picker's strings, in g_eff_defs's order

#effect-chosen [*, text | text_len] -> [*]
# To the chosen word's definition.
word effect-chosen
    with ta tn in
        g_eff_list @ 0 == if ret end
        g_eff_list @ ta @ tn @ strlist_index_of
        with i in
            i @ 0 < if ret end
            g_eff_defs @ i @ da_get
            with d in
                jump-push
                ll_paths @ d @ 3 ll_def strlist_get buf-open
                dup cbuf != if g_win @ swap win-show else drop end
                d @ 4 ll_def tlen min cpos! clamp-normal set-want
            end
        end
    end
end

#ex-fix [*] -> [*]
# :fix: the compiler's fix for the diagnostic on the cursor's line (the
# name it suggests for an unknown one), while the text is as it checked
# it.
word ex-fix
    cline diag-at-line
    dup 0 == if drop "fix: no diagnostic on this line" say-err ret end
    dup Diag.frep@ 0 == if drop "fix: the compiler has none for it" say-err ret end
    cbuf Buf.diag_chg@ cbuf buf-seq != if drop "fix: the text changed since the check (:check)" say-err ret end
    with d in
        d @ Diag.fline@ lstart d @ Diag.fcol@ +
        with p in
            p @ d @ Diag.flen@ del
            p @ d @ Diag.frep@ d @ Diag.frepn@ ins
            p @ cpos! set-want
        end
        d @ Diag.frepn@ 0 == if "fix: deleted" say ret end
        "fix: " d @ Diag.frep@ d @ Diag.frepn@ str_cat say-str
    end
end

#rename-in [*, buf, name, name_len, new | new_len] -> [* | count]
# Each token NAME (and &NAME) of the buffer's text renamed: one change for
# u.  How many.
word rename-in
    with b na nn ra rn in
        b @ Buf.tb@ tb_text
        with ta tn in
            ta @ tn @ ll_tokens 16 da_new
            with toks at in
                0
                while dup toks @ ll_ntoks < do
                    toks @ over 4 ll_tok LK_WORD == if
                        ta @ tn @ toks @ 3 pick ll_text na @ nn @ _ls_name_skip
                        dup 0 >= if toks @ 2 pick 0 ll_tok + at @ swap da_push at swap ! else drop end
                    end
                    1 +
                end
                drop
                toks @ da_free
                # (and the effect comments that name it: #NAME [...)
                0
                while dup tn @ < do
                    dup 0 == if 1 else ta @ over + 1 - c@ 10 == end
                    over nn @ + 2 + tn @ <= and if
                        ta @ over + c@ 35 == if
                            ta @ over + 1 + nn @ na @ nn @ streq ta @ 2 pick + 1 + nn @ + c@ 32 == and if
                                at @ over 1 + da_push at swap !
                            end
                        end
                    end
                    ta @ over + tn @ 2 pick - 10 index_of_byte
                    dup 0 < if drop drop tn @ else + 1 + end
                end
                drop
                at @ da_sort at swap !
                # (from the end: the places before stay where they are)
                at @ da_len
                with count in
                    count @ if
                        b @ Buf.tb@ tb_group_begin
                        count @
                        while dup 0 > do
                            1 -
                            b @ Buf.tb@ at @ 2 pick da_get nn @ ra @ rn @ tb_replace
                        end
                        drop
                        b @ Buf.tb@ tb_group_end
                    end
                    at @ da_free
                    count @
                end
            end
            ta @ tn @ str_free
        end
    end
end

#ex-rename [*] -> [*]
# :rename NEW: the word at the cursor renamed in every L2 buffer open (one
# change in each, for u); the file it is defined in must be one of them.
word ex-rename
    cbuf "renameProvider" lsp-cap
    dup if ex-arg dup 0 == if 2drop drop "rename: a new name" say-err ret end lsp-rename ret end
    drop
    cbuf l2-file? not if "rename: not an L2 file" say-err ret end
    ex-arg dup 0 == if 2drop "rename: a new name" say-err ret end
    str_copy
    analyse drop
    name-at-cursor
    # (&NAME: the name)
    over c@ 38 == over 1 > and if
        with oa on in oa @ 1 + on @ 1 - str_copy oa @ on @ str_free end
    end
    with ra rn na nn in
        nn @ 0 == if "rename: no word at the cursor" say-err ra @ rn @ str_free na @ nn @ str_free ret end
        na @ nn @ ll_find
        with d in
            d @ 0 < if
                "rename: no definition of " na @ nn @ str_cat say-err-str
                ra @ rn @ str_free na @ nn @ str_free ret
            end
            d @ 3 ll_def 0 != if
                ll_paths @ d @ 3 ll_def strlist_get
                with fa fn in
                    fa @ fn @ buf-find 0 == if
                        "rename: " na @ nn @ str_cat " is defined in " str_cat fa @ fn @ path_base str_cat
                        ", which is not open" str_cat say-err-str
                        ra @ rn @ str_free na @ nn @ str_free ret
                    end
                end
            end
        end
        0 0
        with count bufs in
            g_bufs @ da_len upto
                g_bufs @ swap da_get
                with b in
                    b @ term? not b @ l2-file? and if
                        b @ na @ nn @ ra @ rn @ rename-in
                        dup if count count @ 2 pick + ! bufs bufs @ 1 + ! end
                        drop
                    end
                end
            end
            64 strbuf_new "renamed " strbuf_append count @ strbuf_append_int
            " in " strbuf_append bufs @ strbuf_append_int
            bufs @ 1 == if " buffer" else " buffers" end strbuf_append
            dup strbuf_str str_copy say-str strbuf_free
        end
        ra @ rn @ str_free na @ nn @ str_free
    end
end

#c-format [*] -> [*]
# :fmt: the buffer formatted as `l2 fmt` does (one change; the cursor
# kept on its line).
word c-format
    cbuf "documentFormattingProvider" lsp-cap dup if lsp-format ret end drop
    cbuf l2-file? not if "fmt: not an L2 file" say-err ret end
    cline ctb tb_text
    with l a n in
        a @ n @ l2fmt_format
        with fa fn in
            fa @ fn @ a @ n @ streq if "already formatted" say else
                ctb 0 n @ fa @ fn @ tb_replace
                l @ nlines 1 - min first-nonblank cpos!
            end
            fa @ fn @ str_free
        end
        a @ n @ str_free
    end
end

# ---------------------------------------------------------------------------
#  L2: diagnostics, from the compiler run in the background
# ---------------------------------------------------------------------------

#find-compiler [*] -> [*]
# The compiler the checks run: --compiler, else the tree's l2s (a
# checkout's selfhost/l2s, an install's l2s), then l2s on the PATH.
word find-compiler
    g_compiler @ if ret end
    "selfhost/l2s" "l2s"
    2 upto
        drop
        ll_root @ ll_root_n @ 2swap path_join
        2dup is_file? if g_compiler_n swap ! g_compiler swap ! ret end
        str_free
    end
    "l2s" str_copy g_compiler_n swap ! g_compiler swap !
end

#diags-clear [* | buf] -> [*]
word diags-clear
    Buf.diags@
    with ds in
        ds @ da_len upto
            ds @ swap da_get
            dup Diag.msg@ over Diag.msgn@ str_free
            dup Diag.frep@ if dup Diag.frep@ over Diag.frepn@ str_free end
            hfree
        end
        ds @ da_clear drop
    end
end

#sev-code [*, addr | len] -> [* | severity]
# 1 for "error", 2 for "warning", 3 for anything else.
word sev-code
    2dup "error" streq if 2drop 1 ret end
    "warning" streq if 2 else 3 end
end

#diags-say [*] -> [*]
# How many diagnostics the current buffer has, as the message.
word diags-say
    cbuf Buf.diags@ da_len
    dup 0 == if drop "no diagnostics" say ret end
    64 strbuf_new swap strbuf_append_int " diagnostic" strbuf_append
    cbuf Buf.diags@ da_len 1 > if 115 strbuf_append_char end
    strbuf_detach say-str
end

#jint [*, node, key | key_len] -> [* | n]
# The record's number (0 when it has none).
word jint json_get dup if json_int end end

#jstr [*, node, key | key_len] -> [*, addr | len]
# The record's string ("" when it has none).
word jstr json_get dup if json_str else drop "" end end

#diags-parse [*, buf, out | out_len] -> [*]
# The compiler's JSON lines: the buffer's diagnostics (those in its file;
# the others at its first line).
word diags-parse
    with b oa on in
        b @ diags-clear
        oa @ on @ lines
        with sl in
            sl @ strlist_len upto
                sl @ swap strlist_get trim
                2dup "{" starts_with? if json_parse else 2drop 0 end
                with r in
                    r @ if
                        Diag.size halloc
                        with d in
                            d @ r @ "line" jint 1 - 0 max Diag.line!
                            d @ r @ "column" jint 1 - 0 max Diag.col!
                            d @ r @ "length" jint 1 max Diag.len!
                            r @ "severity" jstr
                            sev-code d @ swap Diag.sev!
                            r @ "message" jstr str_copy d @ swap Diag.msgn! d @ swap Diag.msg!
                            d @ 0 Diag.frep! d @ 0 Diag.frepn!
                            r @ "fixes" json_get dup if dup json_len 0 > if 0 json_at else drop 0 end end
                            with f in
                                f @ if
                                    d @ f @ "line" jint 1 - 0 max Diag.fline!
                                    d @ f @ "column" jint 1 - 0 max Diag.fcol!
                                    d @ f @ "length" jint 0 max Diag.flen!
                                    f @ "replacement" jstr str_copy d @ swap Diag.frepn! d @ swap Diag.frep!
                                end
                            end
                            # (a place in another file: at the first line)
                            r @ "path" jstr g_chk_path @ g_chk_pathn @ streq not if
                                d @ 0 Diag.line! d @ 0 Diag.col! d @ 1 Diag.len!
                            end
                            b @ Buf.diags@ d @ da_push b @ swap Buf.diags!
                        end
                        r @ json_free
                    end
                end
            end
            sl @ strlist_free
        end
    end
end

#check-done [* | code] -> [*]
# The compiler ended (with the exit code): its output read to the end, the
# diagnostics kept, its copy removed.  A compiler that failed and said
# nothing as JSON: its output's first line as an error.
word check-done
    g_chk_w @ if g_chk_w @ ev_cancel g_chk_w 0 ! end
    g_chk_code swap !
    g_chk_fd @ chk-read-all
    g_chk_fd @ close drop
    g_chk_path @ g_chk_pathn @ unlink drop
    # (the paths in the records: the copy's, the file's in place)
    g_chk_buf @ g_chk_out @ strbuf_str diags-parse
    g_chk_buf @ g_chk_chg @ Buf.diag_chg!
    g_chk_code @ 0 != g_chk_buf @ Buf.diags@ da_len 0 == and if
        g_chk_out @ strbuf_str 2dup 10 index_of_byte dup 0 < if drop else nip end
        "check: " g_compiler @ g_compiler_n @ str_cat ": " str_cat 2swap str_cat
        g_chk_code @ 127 == if " (not found)" str_cat end
        say-err-str
    end
    g_chk_path @ g_chk_pathn @ str_free
    g_chk_pid 0 ! g_chk_cw 0 !
    g_headless @ not if draw g_scr @ tui_render end
end

#chk-read-all [* | fd] -> [*]
# What the compiler wrote, read into g_chk_out (until it would block).
word chk-read-all
    4096 alloc 1
    with fd buf go in
        while go @ do
            fd @ buf @ 4096 read
            dup 0 <= if drop go 0 ! else g_chk_out @ buf @ rot strbuf_append drop end
        end
        buf @ 4096 free
    end
end

#check-start [*] -> [*]
# The current buffer (an L2 file) checked: its text in a copy beside its
# file (so its imports resolve as the file's), the compiler run on it in
# the background with --check, its JSON diagnostics read as it writes
# them.
word check-start
    g_chk_pid @ if ret end
    cbuf l2-file? not if ret end
    find-compiler
    cbuf buf-abs
    with pa pn in
        64 strbuf_new ".lev-" strbuf_append getpid strbuf_append_int 45 strbuf_append_char
        pa @ pn @ path_base_of strbuf_append strbuf_detach
        2dup pa @ pn @ path_dir 2swap path_join 2swap str_free
        with xa xn in
            ctb tb_text
            with ta tn in xa @ xn @ ta @ tn @ file_write ta @ tn @ str_free end
            0 < if xa @ xn @ str_free pa @ pn @ str_free ret end
            g_chk_path xa @ ! g_chk_pathn xn @ !
        end
        g_compiler @ g_compiler_n @ cmd_new g_chk_path @ g_chk_pathn @ cmd_arg "--check" cmd_arg
        "--artifact" cmd_arg "obj" cmd_arg "--diagnostics-format" cmd_arg "json" cmd_arg
        pa @ pn @ path_dir cmd_cwd
        open_pipe
        with cmd r w in
            g_headless @ not if r @ dup F_GETFL 0 syscall.fcntl O_NONBLOCK bor F_SETFL swap syscall.fcntl drop end
            cmd @ -1 w @ w @ cmd_spawn_fds
            w @ close drop
            cmd @ cmd_free
            with pid in
                pid @ 0 < if r @ close drop g_chk_path @ g_chk_pathn @ unlink drop g_chk_path @ g_chk_pathn @ str_free
                    pa @ pn @ str_free "cannot run " g_compiler @ g_compiler_n @ str_cat say-err-str ret end
                g_chk_pid pid @ ! g_chk_fd r @ !
                g_chk_out @ strbuf_reset drop
                g_chk_buf cbuf ! g_chk_chg cbuf buf-seq !
                g_headless @ if
                    # (no loop: read to its end and waited for)
                    r @ chk-read-all pid @ wait_code
                    check-done
                else
                    g_chk_w g_loop @ r @ EPOLLIN q( drop g_chk_fd @ chk-read-all ) ev_on_fd !
                    g_chk_cw g_loop @ pid @ &check-done quot ev_child !
                end
            end
        end
        pa @ pn @ str_free
    end
end

#path_base_of [*, addr | len] -> [*, addr | len]
# The file's name in the path (a part of it).
word path_base_of
    with a n in
        a @ n @ 47 last_index_of_byte
        dup 0 < if drop a @ n @ else 1 + a @ over + n @ rot - end
    end
end

#check-written [*] -> [*]
# After :w: the buffer checked (an L2 file, with :set check) when its text
# is not the one checked last.
word check-written
    cbuf lsp-saved
    g_asm_buf @ if cbuf g_asm_src @ == if asm-build end end
    # (a file with a server: its diagnostics the server's)
    cbuf lsp-of if ret end
    g_autocheck @ not if ret end
    cbuf l2-file? not if ret end
    cbuf Buf.diag_chg@ cbuf buf-seq != if check-start end
end

#diag-at-line [* | line] -> [* | diag]
# The worst diagnostic on the line, 0 for none.
word diag-at-line
    0
    with l best in
        cbuf Buf.diags@ dup da_len upto
            over swap da_get
            dup Diag.line@ l @ == if
                best @ 0 == if best over ! end
                dup Diag.sev@ best @ Diag.sev@ < if best over ! end
            end
            drop
        end
        drop
        best @
    end
end

#diag-attr [*, line, at | attr] -> [* | attr]
# The attribute with the diagnostics' marks at the line's byte: curly
# underlined, red for an error, yellow for a warning, blue for a note.
word diag-attr
    with l at a in
        cbuf Buf.diags@ dup da_len upto
            over swap da_get
            dup Diag.line@ l @ == if
                dup Diag.col@ at @ <= over Diag.col@ 2 pick Diag.len@ + at @ > and if
                    dup Diag.sev@ diag-color a @ TUI_UNDERCURL bor swap tui_fg a swap !
                end
            end
            drop
        end
        drop
        a @
    end
end

#diag-color [* | severity] -> [* | color]
word diag-color dup 1 == if drop TUI_RED ret end 2 == if TUI_YELLOW else TUI_BLUE end end

#c-next-diag [* | dir] -> [*]
# ]d (1) and [d (-1): the next or previous line with a diagnostic.
word c-next-diag
    cbuf Buf.diags@ cline -1
    with d ds l best in
        ds @ da_len upto
            ds @ swap da_get Diag.line@
            with dl in
                d @ 0 > dl @ l @ > and if best @ 0 < dl @ best @ < or if best dl @ ! end end
                d @ 0 < dl @ l @ < and if best @ 0 < dl @ best @ > or if best dl @ ! end end
            end
        end
        best @ 0 < if "no more diagnostics" say ret end
        best @ dup lstart swap diag-at-line Diag.col@ + best @ lend min cpos! clamp-normal set-want
    end
end

# ---------------------------------------------------------------------------
#  Language servers: lev as a client of the Language Server Protocol
#  (JSON-RPC 2.0, Content-Length framed, on each server's stdin and stdout)
# ---------------------------------------------------------------------------

# A language's server, as configured: the files it is for (their
# extensions), the files that mark a project's root, the command.
struct LsConf
    field name 8                # (strings it owns)
    field namen 8
    field exts 8                # a strlist of new strings (".c", ".h", ...)
    field markers 8             # a strlist of new strings ("Cargo.toml", ...)
    field cmd 8                 # "": none
    field cmdn 8
    field said 8                # 1 once lev said it could not start it
end

# A server running (or that ran) for a configuration and a root.
struct Ls
    field conf 8
    field root 8                # the project's directory (a string it owns)
    field rootn 8
    field pid 8
    field infd 8                # its stdin, stdout and stderr (-1: closed)
    field outfd 8
    field errfd 8
    field rbuf 8                # what it wrote, not yet a whole message (a strbuf)
    field wbuf 8                # what is to be written to it, it not reading yet (a strbuf)
    field queue 8               # the messages held until initialize is answered (a strbuf)
    field state 8               # LS_...
    field next_id 8
    field reqs 8                # the requests not answered yet (Lreq records)
    field init 8                # initialize's answer (a JSON root; 0 before it)
    field caps 8                # ... its capabilities
    field sync 8                # how the texts' changes go: 0 not at all, 1 whole, 2 the changes
    field enc 8                 # its positions' characters: 8 UTF-8 bytes, 16 UTF-16 units
    field w_out 8               # the loop's watchers: its output, its errors, its input's room,
    field w_err 8               # ... its end, the start again after a pause
    field w_in 8
    field w_child 8
    field timer 8
    field deaths 8              # how many times it ended without being asked to
    field log 8                 # what it wrote on stderr and logged (its last 16 KiB; a strbuf)
    field synced 8              # 0 after a notification: :sync's round trip wanted (without a terminal)
end

# A request sent, until its answer comes: what it was for, the buffer
# and the text's changes and the cursor then, and what it needs after.
struct Lreq
    field id 8
    field kind 8
    field buf 8
    field chg 8
    field pos 8
    field data 8
    field datan 8
end

global g_lsp_confs              # the configurations (LsConf records), the first one for an extension wins
global g_lsp_servers            # the servers started (Ls records)
global g_lsp_on                 # 1: files get their language's server (:set lsp)
global g_lsp_l2                 # 1: L2 files too, through `l2 lsp` (:set l2lsp); 0: lev's own analysis
global g_lsp_hints              # 1: the servers' inlay hints shown (:set hints)
global g_lsp_sem                # 1: the servers' semantic tokens colour the text (:set semantic)
global g_lsp_keep               # 1: the message being handled is kept (not freed after)
global g_lsp_timer              # the changes sent after a pause (a watcher; 0: none)
global g_lsp_pipe               # 1 once SIGPIPE has its handler

#lsp-sigpipe [* | sig] -> [*]
# SIGPIPE, a server gone while lev writes to it: nothing (the write fails).
word lsp-sigpipe drop end
callback void lsp-sigpipe(int sig)

#lsp-sep? [* | byte] -> [* | flag]
# A space, a tab or a comma.
word lsp-sep? dup 32 == over 9 == or swap 44 == or end

#lsp-words [*, addr | len] -> [* | sl]
# The text's words between spaces, tabs and commas (a strlist of new
# strings).
word lsp-words
    with a n in
        strlist_new 0
        with sl i in
            while i @ n @ < do
                while i @ n @ < if a @ i @ + c@ lsp-sep? else 0 end do i i @ 1 + ! end
                i @
                with st in
                    while i @ n @ < if a @ i @ + c@ lsp-sep? not else 0 end do i i @ 1 + ! end
                    i @ st @ > if sl @ a @ st @ + i @ st @ - str_copy strlist_push sl swap ! end
                end
            end
            sl @
        end
    end
end

#lsp-sl-free [* | sl] -> [*]
# A strlist and its strings freed.
word lsp-sl-free
    dup strlist_len upto over swap strlist_get str_free end
    strlist_free
end

#lsp-sl-join [* | sl] -> [*, addr | len]
# The strings between spaces (a new string).
word lsp-sl-join
    64 strbuf_new
    with sl sb in
        sl @ strlist_len upto
            dup if sb @ 32 strbuf_append_char drop end
            sl @ swap strlist_get sb @ -rot strbuf_append drop
        end
        sb @ strbuf_detach
    end
end

#lsp-conf-find [*, name | name_len] -> [* | conf]
# The configuration of that name, 0 for none.
word lsp-conf-find
    with a n in
        g_lsp_confs @ da_len upto
            g_lsp_confs @ swap da_get
            dup LsConf.name@ over LsConf.namen@ a @ n @ streq if ret end
            drop
        end
        0
    end
end

#lsp-conf-new [*, name | name_len] -> [* | conf]
# The configuration of that name, made (for no files, with no command)
# when there is none.
word lsp-conf-new
    2dup lsp-conf-find dup if nip nip ret end drop
    LsConf.size halloc
    with a n c in
        a @ n @ str_copy c @ swap LsConf.namen! c @ swap LsConf.name!
        c @ strlist_new LsConf.exts! c @ strlist_new LsConf.markers!
        "" str_copy c @ swap LsConf.cmdn! c @ swap LsConf.cmd!
        c @ 0 LsConf.said!
        g_lsp_confs c @ push
        c @
    end
end

#lsp-sl-without [*, sl, other | conf] -> [* | sl]
# The strings of sl that other does not have (a new strlist; sl's strings
# not in it freed, sl freed).
word lsp-sl-without
    drop
    with sl o in
        strlist_new
        sl @ strlist_len upto
            sl @ swap strlist_get
            o @ 2 pick 2 pick strlist_index_of 0 < if strlist_push else str_free end
        end
        sl @ strlist_free
    end
end

#lsp-server [*, name, name_len, exts, exts_len, cmd | cmd_len] -> [*]
# The language server for the files with the extensions (".c .h", between
# spaces or commas; they leave the other servers' lists): the command lev
# runs for them, in the project's root (split at spaces; "" for none).
word lsp-server
    with na nn ea en ca cn in
        na @ nn @ lsp-conf-new
        with c in
            ea @ en @ lsp-words
            with exts in
                g_lsp_confs @ da_len upto
                    g_lsp_confs @ swap da_get
                    dup c @ != if dup LsConf.exts@ exts @ 0 lsp-sl-without LsConf.exts! else drop end
                end
                c @ LsConf.exts@ lsp-sl-free c @ exts @ LsConf.exts!
            end
            c @ LsConf.cmd@ c @ LsConf.cmdn@ str_free
            ca @ cn @ trim str_copy c @ swap LsConf.cmdn! c @ swap LsConf.cmd!
            c @ 0 LsConf.said!
        end
    end
end

#lsp-root [*, name, name_len, markers | markers_len] -> [*]
# The files that mark the root of a project of the language server's
# (between spaces or commas): its nearest directory, from the file's up,
# that has one of them or .git (else the file's directory).
word lsp-root
    with na nn ma mn in
        na @ nn @ lsp-conf-new
        dup LsConf.markers@ lsp-sl-free
        ma @ mn @ lsp-words LsConf.markers!
    end
end

#lsp-conf-defaults [*] -> [*]
# The servers lev knows: l2 lsp, clangd, rust-analyzer, pyright,
# gopls, typescript-language-server.
word lsp-conf-defaults
    "l2" ".sl" "l2 lsp" lsp-server
    "c" ".c .h .cc .cpp .cxx .c++ .hpp .hh .hxx .h++ .m .mm" "clangd" lsp-server
    "c" "compile_commands.json compile_flags.txt .clangd" lsp-root
    "rust" ".rs" "rust-analyzer" lsp-server
    "rust" "Cargo.toml" lsp-root
    "python" ".py .pyi" "pyright-langserver --stdio" lsp-server
    "python" "pyproject.toml setup.py setup.cfg requirements.txt pyrightconfig.json" lsp-root
    "go" ".go" "gopls" lsp-server
    "go" "go.work go.mod" lsp-root
    "typescript" ".ts .tsx .js .jsx .mjs .cjs .mts .cts" "typescript-language-server --stdio" lsp-server
    "typescript" "package.json tsconfig.json jsconfig.json" lsp-root
end

#lsp-ext [* | buf] -> [*, addr | len]
# The buffer's file's extension, with its dot ("" for none; a part of its
# path).
word lsp-ext Buf.tb@ tb_path path_base path_ext end

#lsp-lang-id [*, ext, ext_len, conf | conf_len] -> [*, addr | len]
# The languageId of a file with the extension (the configuration's name
# when lev knows none).
word lsp-lang-id
    with ea en ca cn in
        ea @ en @ ".c" streq ea @ en @ ".h" streq or if "c" ret end
        ea @ en @ ".m" streq if "objective-c" ret end
        ea @ en @ ".mm" streq if "objective-cpp" ret end
        ca @ cn @ "c" streq if "cpp" ret end
        ea @ en @ ".tsx" streq if "typescriptreact" ret end
        ea @ en @ ".jsx" streq if "javascriptreact" ret end
        ea @ en @ ".js" streq ea @ en @ ".mjs" streq or ea @ en @ ".cjs" streq or if "javascript" ret end
        ca @ cn @
    end
end

#lsp-l2-conf? [* | conf] -> [* | flag]
# Whether the configuration is L2's (its files lev's analysis knows, but
# with :set l2lsp).
word lsp-l2-conf? dup LsConf.name@ swap LsConf.namen@ "l2" streq end

#lsp-buf-ok? [* | buf] -> [* | flag]
# Whether the buffer may have a server: a file's (not a terminal's, a
# directory's listing, the help or the quickfix list).
word lsp-buf-ok?
    with b in
        b @ 0 == if 0 ret end
        b @ term? b @ dir? or b @ help? or b @ qf? or if 0 ret end
        b @ Buf.name@ if 0 ret end
        b @ Buf.tb@ tb_path nip 0 >
    end
end

#lsp-conf-for [* | buf] -> [* | conf]
# The configuration the buffer's file has (by its extension), 0 for none
# (or with :set nolsp; an L2 file's only with :set l2lsp).
word lsp-conf-for
    with b in
        g_lsp_on @ not if 0 ret end
        b @ lsp-buf-ok? not if 0 ret end
        b @ lsp-ext
        with ea en in
            en @ 0 == if 0 ret end
            g_lsp_confs @ da_len upto
                g_lsp_confs @ swap da_get
                with c in
                    c @ LsConf.exts@ ea @ en @ strlist_index_of 0 >= if
                        c @ LsConf.cmdn@ 0 == if 0 ret end
                        c @ lsp-l2-conf? g_lsp_l2 @ not and if 0 ret end
                        c @ ret
                    end
                end
            end
            0
        end
    end
end

#lsp-root-of [*, conf, path | path_len] -> [*, addr | len]
# The project's root for the file (an absolute path): the nearest
# directory up from its own with one of the configuration's markers or
# .git, else its own (a new string).
word lsp-root-of
    with c pa pn in
        pa @ pn @ path_dir str_copy
        with da dn in
            da @ dn @
            begin
                with xa xn in
                    c @ LsConf.markers@ strlist_len 1 +
                    upto
                        dup c @ LsConf.markers@ strlist_len < if c @ LsConf.markers@ swap strlist_get else drop ".git" end
                        xa @ xn @ 2swap path_join
                        2dup exists? -rot str_free
                        if xa @ xn @ str_copy da @ dn @ str_free ret end
                    end
                    xn @ 1 <= if da @ dn @ ret end
                    xa @ xn @ path_dir
                end
            again
        end
    end
end

# ---------------------------------------------------------------------------
#  Language servers: the messages

#lsp-log-add [*, ls, addr | len] -> [*]
# Text on the server's log (its last 16 KiB kept).
word lsp-log-add
    with s a n in
        s @ Ls.log@ a @ n @ strbuf_append
        dup strbuf_len 16384 > if
            dup strbuf_len 16384 -
            with sb cut in
                sb @ strbuf_data dup cut @ + sb @ strbuf_len cut @ - memmove
                sb @ sb @ strbuf_len cut @ - strbuf_truncate drop
            end
        else drop end
    end
end

#lsp-name [* | ls] -> [*, addr | len]
# The server's name (its configuration's; a part of it).
word lsp-name Ls.conf@ dup LsConf.name@ swap LsConf.namen@ end

#lsp-say [*, ls, addr | len] -> [*]
# "lsp (NAME): TEXT" as the message.
word lsp-say
    with s a n in
        64 strbuf_new "lsp (" strbuf_append s @ lsp-name strbuf_append "): " strbuf_append
        a @ n @ strbuf_append strbuf_detach say-str
    end
end

#lsp-say-err [*, ls, addr | len] -> [*]
# lsp-say as an error.
word lsp-say-err lsp-say 1 g_msg_err! end

#lsp-say-str [*, ls, addr | len] -> [*]
# lsp-say of a new string, then freed.
word lsp-say-str with s a n in s @ a @ n @ lsp-say a @ n @ str_free end end

#lsp-say-err-str [*, ls, addr | len] -> [*]
# lsp-say-err of a new string, then freed.
word lsp-say-err-str with s a n in s @ a @ n @ lsp-say-err a @ n @ str_free end end

#lsp-try-write [* | ls] -> [*]
# As much of what waits for the server as its stdin takes now (the rest
# when it has room: the loop's watcher; without a terminal, waited for).
word lsp-try-write
    with s in
        begin
            s @ Ls.wbuf@ strbuf_len 0 == if break end
            s @ Ls.infd@ 0 < if s @ Ls.wbuf@ strbuf_reset drop break end
            s @ Ls.infd@ s @ Ls.wbuf@ strbuf_str syscall.write
            with w in
                w @ 0 > if
                    s @ Ls.wbuf@
                    with sb in
                        sb @ strbuf_data dup w @ + sb @ strbuf_len w @ - memmove
                        sb @ sb @ strbuf_len w @ - strbuf_truncate drop
                    end
                elif w @ EAGAIN neg == if
                    g_headless @ if
                        # (the server may be writing to lev: read while waiting)
                        s @ lsp-read-avail
                        s @ Ls.infd@ 0 >= if s @ Ls.infd@ POLLOUT 100 wait_fd drop end
                    else
                        s @ Ls.w_in@ 0 == if
                            s @ g_loop @ s @ Ls.infd@ EPOLLOUT q( s | drop s @ lsp-on-room ) ev_on_fd Ls.w_in!
                        end
                        break
                    end
                elif w @ -4 != if
                    # (it is gone: what waited dropped)
                    s @ Ls.wbuf@ strbuf_reset drop break
                end
            end
        again
    end
end

#lsp-on-room [* | ls] -> [*]
# The server's stdin has room: more written; the watcher ends with the
# text.
word lsp-on-room
    with s in
        s @ Ls.w_in@ dup if ev_cancel else drop end
        s @ 0 Ls.w_in!
        s @ lsp-try-write
    end
end

#lsp-frame [*, sb | node] -> [* | sb]
# The message (taken) as JSON-RPC frames it: Content-Length, a blank
# line, the JSON.
word lsp-frame
    with sb m in
        256 strbuf_new m @ json_emit
        with js in
            sb @ "Content-Length: " strbuf_append js @ strbuf_len strbuf_append_int "\r\n\r\n" strbuf_append
            js @ strbuf_str strbuf_append
            js @ strbuf_free
        end
        m @ json_free
    end
end

#lsp-send-now [*, ls | node] -> [*]
# The message (a JSON node, taken) written to the server.
word lsp-send-now
    with s m in
        s @ Ls.infd@ 0 < if m @ json_free ret end
        s @ Ls.wbuf@ m @ lsp-frame drop
        s @ lsp-try-write
    end
end

#lsp-send [*, ls | node] -> [*]
# The message (taken) to the server, held until initialize is answered.
word lsp-send
    with s m in
        s @ Ls.state@ LS_READY == if s @ m @ lsp-send-now ret end
        s @ Ls.state@ LS_INIT == if s @ Ls.queue@ m @ lsp-frame drop ret end
        m @ json_free
    end
end

#lsp-msg [*] -> [* | node]
# {"jsonrpc": "2.0"}.
word lsp-msg json_new_object "jsonrpc" "2.0" json_new_str json_set end

#lsp-notify [*, ls, method, method_len | params] -> [*]
# A notification (the params a node, taken; 0 for none).
word lsp-notify
    with s a n p in
        lsp-msg "method" a @ n @ json_new_str json_set
        p @ if "params" p @ json_set end
        s @ swap lsp-send
        s @ 0 Ls.synced!
    end
end

#lsp-reply-to [*, ls, id | result] -> [*]
# The answer to the server's request (the id a node of the request's, copied;
# the result a node, taken; 0: null).
word lsp-reply-to
    with s id r in
        lsp-msg
        id @ json_type JSON_INT == if "id" id @ json_int json_new_int json_set else "id" id @ json_str json_new_str json_set end
        "result" r @ dup 0 == if drop json_new_null end json_set
        s @ swap lsp-send
    end
end

#lsp-reply-err [*, ls, id, code, message | message_len] -> [*]
# An error as the answer to the server's request.
word lsp-reply-err
    with s id c a n in
        lsp-msg
        id @ json_type JSON_INT == if "id" id @ json_int json_new_int json_set else "id" id @ json_str json_new_str json_set end
        "error" json_new_object "code" c @ json_new_int json_set "message" a @ n @ json_new_str json_set json_set
        s @ swap lsp-send
    end
end

#lsp-req-free [* | req] -> [*]
word lsp-req-free
    dup Lreq.data@ if dup Lreq.datan@ 0 > if dup Lreq.data@ over Lreq.datan@ str_free end end
    hfree
end

#lsp-request [*, ls, kind, method, method_len, params | buf] -> [* | id]
# A request to the server (the params taken), its answer handled when it
# comes (lsp-answer; without a terminal, waited for): its id (0 when the
# server is not running).
word lsp-request
    g_lsp_rdata @ g_lsp_rdatan @ 0 g_lsp_rdata! 0 g_lsp_rdatan!
    with s k a n p b da dn in
        # (the buffer's changes first)
        b @ if b @ lsp-flush-doc end
        s @ Ls.state@ dup LS_READY != swap LS_INIT != and k @ LQ_INIT != and if
            p @ if p @ json_free end
            da @ if da @ dn @ str_free end
            0 ret
        end
        s @ Ls.next_id@ 1 + s @ over Ls.next_id!
        Lreq.size halloc
        with id r in
            r @ id @ Lreq.id! r @ k @ Lreq.kind! r @ b @ Lreq.buf! r @ g_changes @ Lreq.chg!
            r @ b @ if b @ cbuf == if cpos else -1 end else -1 end Lreq.pos!
            r @ da @ Lreq.data! r @ dn @ Lreq.datan!
            s @ Ls.reqs@ r @ da_push s @ swap Ls.reqs!
            lsp-msg "id" id @ json_new_int json_set "method" a @ n @ json_new_str json_set
            p @ if "params" p @ json_set end
            k @ LQ_INIT == if s @ swap lsp-send-now else s @ swap lsp-send end
            id @
        end
    end
end

#lsp-req-find [*, ls | id] -> [* | index]
# The index of the request waiting with that id, -1 for none.
word lsp-req-find
    with s id in
        s @ Ls.reqs@ da_len upto
            s @ Ls.reqs@ over da_get Lreq.id@ id @ == if ret end
            drop
        end
        -1
    end
end

#lsp-req-data [*, ls, id, addr | len] -> [*]
# A string (copied) the answer of the request needs.
word lsp-req-data
    with s id a n in
        s @ id @ lsp-req-find
        dup 0 < if drop ret end
        s @ Ls.reqs@ swap da_get
        a @ n @ str_copy
        with r xa xn in r @ xa @ Lreq.data! r @ xn @ Lreq.datan! end
    end
end

#lsp-cancel [*, ls, kind | buf] -> [*]
# The requests of that kind for the buffer not answered yet: cancelled
# ($/cancelRequest), their answers not waited for.
word lsp-cancel
    with s k b in
        s @ Ls.reqs@ da_len
        with i in
            while i @ 0 > do
                i i @ 1 - !
                s @ Ls.reqs@ i @ da_get
                with r in
                    r @ Lreq.kind@ k @ == r @ Lreq.buf@ b @ == and if
                        s @ Ls.reqs@ i @ da_remove 2drop
                        s @ "$/cancelRequest" json_new_object "id" r @ Lreq.id@ json_new_int json_set lsp-notify
                        r @ lsp-req-free
                    end
                end
            end
        end
    end
end

#lsp-wait [*, ls | id] -> [*]
# The server's output read and handled until the request is answered (or
# ten seconds pass, or the server ends).
word lsp-wait 10000 lsp-wait-ms end

#lsp-wait-ms [*, ls, id | ms] -> [*]
# lsp-wait, for up to ms milliseconds.
word lsp-wait-ms
    with s id ms in
        id @ 0 == if ret end
        monotonic_ns ms @ 1000000 * +
        with dl in
            begin
                s @ id @ lsp-req-find 0 < if break end
                s @ Ls.outfd@ 0 < if break end
                dl @ monotonic_ns - 1000000 / 1 +
                dup 1 < if drop break end
                s @ Ls.outfd@ POLLIN rot wait_fd drop
                s @ lsp-read-avail
            again
        end
    end
end

#lsp-ask [*, ls, kind, method, method_len, params | buf] -> [* | id]
# lsp-request, and without a terminal its answer waited for.
word lsp-ask
    with s k a n p b in
        s @ k @ a @ n @ p @ b @ lsp-request
        # (asked while a message is handled: the round trip after the key waits)
        g_lsp_in @ if s @ 0 Ls.synced! ret end
        g_headless @ if s @ over lsp-wait end
    end
end

global g_lsp_msg                # the message being handled (its JSON root)
global g_lsp_in                 # > 0 while a message is handled

#lsp-ci-prefix? [*, addr, len, prefix | prefix_len] -> [* | flag]
# Whether the text starts with the prefix, ASCII case ignored.
word lsp-ci-prefix?
    with a n pa pn in
        pn @ n @ > if 0 ret end
        pn @ upto
            with i in a @ i @ + c@ low pa @ i @ + c@ low != if 0 ret end end
        end
        1
    end
end

#lsp-clen [*, addr | len] -> [* | n]
# A message's header's Content-Length, -1 for none.
word lsp-clen
    with a n in
        a @ n @ lines
        with sl in
            -1
            sl @ strlist_len upto
                sl @ swap strlist_get trim
                with la ln in
                    la @ ln @ "content-length:" lsp-ci-prefix? if
                        drop la @ 15 + ln @ 15 - trim parse_int not if drop -1 end
                    end
                end
            end
            sl @ strlist_free
        end
    end
end

#lsp-rbuf-cut [*, ls | n] -> [*]
# The first n bytes of what the server wrote dropped.
word lsp-rbuf-cut
    with s k in
        s @ Ls.rbuf@
        with sb in
            sb @ strbuf_data dup k @ + sb @ strbuf_len k @ - memmove
            sb @ sb @ strbuf_len k @ - 0 max strbuf_truncate drop
        end
    end
end

#lsp-parse [* | ls] -> [* | n]
# The whole messages the server wrote, handled: how many.
word lsp-parse
    0
    with s count in
        begin
            s @ Ls.rbuf@ strbuf_str
            with a n in
                a @ n @ "\r\n\r\n" index_of
                dup 0 < if drop break end
                with he in
                    a @ he @ lsp-clen
                    with len in
                        len @ 0 < if s @ he @ 4 + lsp-rbuf-cut continue end
                        n @ he @ 4 + len @ + < if break end
                        a @ he @ + 4 + len @ json_parse
                        s @ he @ 4 + len @ + lsp-rbuf-cut
                        dup if s @ swap lsp-dispatch count count @ 1 + ! else drop end
                    end
                end
            end
        again
        count @
    end
end

#lsp-read-avail [* | ls] -> [*]
# What the server wrote (until it would block) read and its messages
# handled; at the end of its output, its end seen to (lsp-eof).
word lsp-read-avail
    0
    with s eof in
        s @ Ls.outfd@ 0 < if ret end
        begin
            s @ Ls.rbuf@ 65536 strbuf_reserve drop
            s @ Ls.outfd@ s @ Ls.rbuf@ strbuf_data s @ Ls.rbuf@ strbuf_len + 65536 syscall.read
            with got in
                got @ 0 > if
                    s @ Ls.rbuf@ 8 + s @ Ls.rbuf@ strbuf_len got @ + !
                elif got @ 0 == if
                    eof 1 ! break
                elif got @ -4 != if
                    break
                end
            end
        again
        s @ lsp-parse
        g_headless @ not over 0 > and if draw g_scr @ tui_render end
        drop
        eof @ if s @ lsp-eof end
    end
end

#lsp-on-err [* | ls] -> [*]
# What the server wrote on stderr, on its log.
word lsp-on-err
    4096 alloc
    with s buf in
        begin
            s @ Ls.errfd@ 0 < if break end
            s @ Ls.errfd@ buf @ 4096 syscall.read
            with got in
                got @ 0 > if
                    s @ buf @ got @ lsp-log-add
                elif got @ 0 == if
                    s @ Ls.w_err@ dup if ev_cancel else drop end s @ 0 Ls.w_err!
                    s @ Ls.errfd@ close drop s @ -1 Ls.errfd!
                    break
                elif got @ -4 != if
                    break
                end
            end
        again
        buf @ 4096 free
    end
end

#lsp-nonblock [* | fd] -> [*]
word lsp-nonblock dup F_GETFL 0 syscall.fcntl O_NONBLOCK bor F_SETFL swap syscall.fcntl drop end

#lsp-close-fds [* | ls] -> [*]
# The watchers of the server's descriptors cancelled, the descriptors
# closed.
word lsp-close-fds
    with s in
        s @ Ls.w_out@ dup if ev_cancel else drop end s @ 0 Ls.w_out!
        s @ Ls.w_err@ dup if ev_cancel else drop end s @ 0 Ls.w_err!
        s @ Ls.w_in@ dup if ev_cancel else drop end s @ 0 Ls.w_in!
        s @ Ls.infd@ 0 >= if s @ Ls.infd@ close drop end s @ -1 Ls.infd!
        s @ Ls.outfd@ 0 >= if s @ Ls.outfd@ close drop end s @ -1 Ls.outfd!
        s @ Ls.errfd@ 0 >= if s @ lsp-on-err end
        s @ Ls.errfd@ 0 >= if s @ Ls.errfd@ close drop end s @ -1 Ls.errfd!
        s @ Ls.wbuf@ strbuf_reset drop s @ Ls.rbuf@ strbuf_reset drop s @ Ls.queue@ strbuf_reset drop
    end
end

#lsp-forget [* | ls] -> [*]
# The server's requests not answered and its initialize's answer
# dropped; its documents not open in it any more.
word lsp-forget
    with s in
        s @ Ls.reqs@ da_len upto s @ Ls.reqs@ swap da_get lsp-req-free end
        s @ Ls.reqs@ da_clear drop
        s @ Ls.init@ if s @ Ls.init@ json_free end
        s @ 0 Ls.init! s @ 0 Ls.caps! s @ 0 Ls.sync! s @ 16 Ls.enc!
        s @ lsp-docs-closed
    end
end

#lsp-reap [*, pid | ms] -> [* | code]
# The child's exit code, waited for up to ms milliseconds; then it is
# killed.
word lsp-reap
    with pid ms in
        monotonic_ns ms @ 1000000 * +
        with dl in
            begin
                pid @ WNOHANG waitpid
                over pid @ == if nip exit_code ret end
                over 0 < if 2drop -1 ret end
                2drop
                monotonic_ns dl @ >= if
                    pid @ SIGKILL kill drop pid @ wait_code ret
                end
                5000000 sleep_ns
            again
        end
    end
end

#lsp-eof [* | ls] -> [*]
# The server's output ended: on a terminal the loop tells its end
# (lsp-ended); without one, waited for.
word lsp-eof
    with s in
        s @ Ls.w_out@ dup if ev_cancel else drop end s @ 0 Ls.w_out!
        s @ Ls.outfd@ 0 >= if s @ Ls.outfd@ close drop end s @ -1 Ls.outfd!
        s @ Ls.w_child@ 0 == if
            s @ Ls.pid@ 0 > if s @ s @ Ls.pid@ 2000 lsp-reap lsp-ended end
        end
    end
end

#lsp-ended [*, ls | code] -> [*]
# The server ended (the exit code): started again after a pause (250 ms,
# doubled each time, to 8 s; without a terminal at its next use), unless
# it was not found or it ended more than five times.
word lsp-ended
    with s code in
        s @ 0 Ls.w_child! s @ 0 Ls.pid!
        s @ Ls.state@
        with was in
            s @ lsp-close-fds
            s @ lsp-forget
            was @ LS_OFF == was @ LS_FAILED == or if s @ LS_OFF Ls.state! ret end
            was @ LS_INIT == code @ 127 == and if
                s @ LS_FAILED Ls.state!
                s @ Ls.conf@ LsConf.said@ not if
                    s @ Ls.conf@ 1 LsConf.said!
                    s @ "could not start " s @ Ls.conf@ LsConf.cmd@ s @ Ls.conf@ LsConf.cmdn@ str_cat lsp-say-err-str
                end
                ret
            end
            s @ dup Ls.deaths@ 1 + Ls.deaths!
            s @ Ls.deaths@ 5 > if
                s @ LS_FAILED Ls.state!
                s @ "it ended too often (:lsp restart starts it again)" lsp-say-err
                ret
            end
            s @ LS_DEAD Ls.state!
            64 strbuf_new "it ended (exit code " strbuf_append code @ strbuf_append_int "); started again" strbuf_append
            dup strbuf_str s @ -rot lsp-say-err strbuf_free
            g_headless @ not if
                s @ g_loop @ 250 s @ Ls.deaths@ 1 - shl 8000 min 0 q( s | drop s @ 0 Ls.timer! s @ lsp-start ) ev_timer Ls.timer!
            end
        end
    end
end

#lsp-init-params [* | ls] -> [* | node]
# initialize's params: lev, the root, what the client does.
word lsp-init-params
    with s in
        s @ Ls.root@ s @ Ls.rootn@ lsp_path_to_uri
        with ua un in
            json_new_object
            "processId" getpid json_new_int json_set
            "clientInfo" json_new_object "name" "lev" json_new_str json_set json_set
            "rootUri" ua @ un @ json_new_str json_set
            "rootPath" s @ Ls.root@ s @ Ls.rootn@ json_new_str json_set
            "workspaceFolders" json_new_array
                json_new_object "uri" ua @ un @ json_new_str json_set
                "name" s @ Ls.root@ s @ Ls.rootn@ path_base json_new_str json_set json_push
            json_set
            "capabilities" lsp-client-caps json_set
            ua @ un @ str_free
        end
    end
end

#lsp-strs [*, addr | len] -> [* | node]
# A JSON array of the text's words (between spaces).
word lsp-strs
    lsp-words
    with sl in
        json_new_array
        sl @ strlist_len upto sl @ swap strlist_get json_new_str json_push end
        sl @ lsp-sl-free
    end
end

#lsp-true [*] -> [* | node]
word lsp-true 1 json_new_bool end

#lsp-client-caps [*] -> [* | node]
# What lev does of the protocol.
word lsp-client-caps
    json_new_object
    "general" json_new_object "positionEncodings" "utf-8 utf-16" lsp-strs json_set json_set
    "workspace" json_new_object
        "applyEdit" lsp-true json_set
        "workspaceEdit" json_new_object "documentChanges" lsp-true json_set
            "resourceOperations" "create rename delete" lsp-strs json_set json_set
        "symbol" json_new_object json_set
        "executeCommand" json_new_object json_set
        "workspaceFolders" lsp-true json_set
        "configuration" lsp-true json_set
        "semanticTokens" json_new_object "refreshSupport" lsp-true json_set json_set
        "inlayHint" json_new_object "refreshSupport" lsp-true json_set json_set
    json_set
    "textDocument" json_new_object
        "synchronization" json_new_object "didSave" lsp-true json_set json_set
        "publishDiagnostics" json_new_object "versionSupport" lsp-true json_set json_set
        "hover" json_new_object "contentFormat" "plaintext markdown" lsp-strs json_set json_set
        "definition" json_new_object "linkSupport" lsp-true json_set json_set
        "declaration" json_new_object "linkSupport" lsp-true json_set json_set
        "references" json_new_object json_set
        "completion" json_new_object
            "completionItem" json_new_object "snippetSupport" lsp-true json_set json_set
            "contextSupport" lsp-true json_set
        json_set
        "signatureHelp" json_new_object
            "signatureInformation" json_new_object
                "parameterInformation" json_new_object "labelOffsetSupport" lsp-true json_set json_set
            json_set
            "contextSupport" lsp-true json_set
        json_set
        "rename" json_new_object json_set
        "codeAction" json_new_object
            "codeActionLiteralSupport" json_new_object
                "codeActionKind" json_new_object
                    "valueSet" "quickfix refactor refactor.extract refactor.inline refactor.rewrite source source.organizeImports" lsp-strs
                    "" json_new_str json_push json_set
                json_set
            json_set
            "resolveSupport" json_new_object "properties" "edit" lsp-strs json_set json_set
        json_set
        "formatting" json_new_object json_set
        "rangeFormatting" json_new_object json_set
        "inlayHint" json_new_object json_set
        "semanticTokens" json_new_object
            "requests" json_new_object "full" lsp-true json_set json_set
            "tokenTypes" "namespace type class enum interface struct typeParameter parameter variable property enumMember event function method macro keyword modifier comment string number regexp operator decorator" lsp-strs json_set
            "tokenModifiers" json_new_array json_set
            "formats" "relative" lsp-strs json_set
        json_set
        "documentSymbol" json_new_object "hierarchicalDocumentSymbolSupport" lsp-true json_set json_set
    json_set
end

#lsp-cmd-parts [* | ls] -> [* | sl]
# The command the server runs as, split at spaces (a strlist of new
# strings): l2's `l2 lsp` the tree's build/l2lsp when it has one.
word lsp-cmd-parts
    with s in
        s @ Ls.conf@
        with c in
            c @ lsp-l2-conf? c @ LsConf.cmd@ c @ LsConf.cmdn@ "l2 lsp" streq and if
                ll_root @ ll_root_n @ "build/l2lsp" path_join
                2dup is_file? if strlist_new -rot strlist_push ret end
                str_free
            end
            c @ LsConf.cmd@ c @ LsConf.cmdn@ lsp-words
        end
    end
end

#lsp-start [* | ls] -> [*]
# The server started (its program not found: said once), initialize sent
# (without a terminal, its answer waited for).
word lsp-start
    with s in
        s @ Ls.state@ dup LS_INIT == swap LS_READY == or if ret end
        s @ Ls.timer@ if s @ Ls.timer@ ev_cancel s @ 0 Ls.timer! end
        g_lsp_pipe @ not if SIGPIPE lsp-sigpipe.cb signal_handle drop 1 g_lsp_pipe! end
        s @ lsp-cmd-parts
        with parts in
            parts @ strlist_len 0 == if parts @ lsp-sl-free s @ LS_FAILED Ls.state! ret end
            parts @ 0 strlist_get which
            if str_free else
                2drop
                s @ LS_FAILED Ls.state!
                s @ Ls.conf@ LsConf.said@ not if
                    s @ Ls.conf@ 1 LsConf.said!
                    s @ parts @ 0 strlist_get " not found" str_cat lsp-say-err-str
                end
                parts @ lsp-sl-free ret
            end
            open_pipe open_pipe open_pipe
            with in_r in_w out_r out_w err_r err_w in
                parts @ 0 strlist_get cmd_new
                parts @ strlist_len 1 - upto parts @ swap 1 + strlist_get cmd_arg end
                s @ Ls.root@ s @ Ls.rootn@ cmd_cwd
                dup in_r @ out_w @ err_w @ cmd_spawn_fds
                swap cmd_free
                in_r @ close drop out_w @ close drop err_w @ close drop
                with pid in
                    pid @ 0 < if
                        in_w @ close drop out_r @ close drop err_r @ close drop
                        s @ LS_FAILED Ls.state!
                        s @ "cannot run " parts @ 0 strlist_get str_cat lsp-say-err-str
                        parts @ lsp-sl-free ret
                    end
                    in_w @ lsp-nonblock out_r @ lsp-nonblock err_r @ lsp-nonblock
                    s @ pid @ Ls.pid! s @ in_w @ Ls.infd! s @ out_r @ Ls.outfd! s @ err_r @ Ls.errfd!
                    s @ LS_INIT Ls.state! s @ 1 Ls.synced!
                    s @ Ls.rbuf@ strbuf_reset drop s @ Ls.wbuf@ strbuf_reset drop s @ Ls.queue@ strbuf_reset drop
                    g_headless @ not if
                        s @ g_loop @ out_r @ EPOLLIN q( s | drop s @ lsp-read-avail ) ev_on_fd Ls.w_out!
                        s @ g_loop @ err_r @ EPOLLIN q( s | drop s @ lsp-on-err ) ev_on_fd Ls.w_err!
                        s @ g_loop @ pid @ q( s | s @ swap lsp-ended ) ev_child Ls.w_child!
                    end
                end
            end
            parts @ lsp-sl-free
        end
        s @ LQ_INIT "initialize" s @ lsp-init-params 0 lsp-ask drop
    end
end

#lsp-on-init [*, ls | result] -> [*]
# initialize answered: its capabilities kept, initialized sent, the
# documents opened, then what waited sent.
word lsp-on-init
    with s r in
        1 g_lsp_keep! s @ g_lsp_msg @ Ls.init!
        r @ "capabilities" json_get
        with caps in
            s @ caps @ Ls.caps!
            caps @ "textDocumentSync" json_get
            dup json_type JSON_OBJECT == if "change" json_get end
            json_int s @ swap Ls.sync!
            caps @ "positionEncoding" json_get json_str "utf-8" streq if 8 else 16 end s @ swap Ls.enc!
        end
        s @ LS_READY Ls.state!
        s @ "initialized" json_new_object lsp-notify
        s @ lsp-open-docs
        s @ Ls.wbuf@ s @ Ls.queue@ strbuf_str strbuf_append drop
        s @ Ls.queue@ strbuf_reset drop
        s @ lsp-try-write
    end
end

#lsp-err-text [* | error] -> [*, addr | len]
# An error answer's message (a part of it).
word lsp-err-text "message" json_get json_str end

#lsp-answered [*, ls, req | result] -> [*]
# The answer to a request (its result; 0 for null), done as its kind says.
word lsp-answered
    with s r res in
        r @ Lreq.kind@
        dup LQ_INIT == if drop s @ res @ lsp-on-init
        elif dup LQ_SYNC == if drop
        elif dup LQ_SHUTDOWN == if drop
        else drop s @ r @ res @ lsp-answered-more
        end
    end
end

#lsp-answer [*, ls, id | message] -> [*]
# An answer from the server: done as the request it answers asked (an
# error said, but for a cancelled or stale request's).
word lsp-answer
    with s id m in
        s @ id @ lsp-req-find
        dup 0 < if drop ret end
        s @ Ls.reqs@ swap da_remove nip
        with r in
            m @ "error" json_get
            with e in
                e @ if
                    r @ Lreq.kind@ LQ_INIT == if
                        s @ LS_FAILED Ls.state!
                        s @ "initialize failed: " e @ lsp-err-text str_cat lsp-say-err-str
                    else
                        e @ "code" json_get json_int
                        with c in
                            c @ -32800 != c @ -32801 != and r @ Lreq.kind@ LQ_SYNC != and if
                                s @ e @ lsp-err-text lsp-say-err
                            end
                        end
                    end
                else
                    s @ r @ m @ "result" json_get dup json_type JSON_NULL == if drop 0 end lsp-answered
                end
            end
            r @ lsp-req-free
        end
    end
end

#lsp-notified [*, ls, method, method_len | params] -> [*]
# A notification from the server: diagnostics, a message to show or to
# log.
word lsp-notified
    with s a n p in
        a @ n @ "textDocument/publishDiagnostics" streq if s @ p @ lsp-on-diags ret end
        a @ n @ "window/showMessage" streq if
            p @ "message" json_get json_str
            p @ "type" json_get json_int 2 <= if s @ -rot lsp-say-err else s @ -rot lsp-say end
            ret
        end
        a @ n @ "window/logMessage" streq if
            s @ p @ "message" json_get json_str lsp-log-add s @ "\n" lsp-log-add
        end
    end
end

#lsp-server-request [*, ls, id, method, method_len | params] -> [*]
# A request from the server answered: an edit applied, the configuration
# (none: nulls), what lev need not do (null), anything else an error.
word lsp-server-request
    with s id a n p in
        a @ n @ "workspace/applyEdit" streq if
            s @ p @ "edit" json_get lsp-apply-wsedit
            with ok in s @ id @ json_new_object "applied" ok @ json_new_bool json_set lsp-reply-to end
            ret
        end
        a @ n @ "workspace/configuration" streq if
            json_new_array
            p @ "items" json_get json_len upto drop json_new_null json_push end
            s @ id @ rot lsp-reply-to ret
        end
        a @ n @ "workspace/workspaceFolders" streq if
            s @ Ls.root@ s @ Ls.rootn@ lsp_path_to_uri
            with ua un in
                json_new_array json_new_object "uri" ua @ un @ json_new_str json_set
                "name" s @ Ls.root@ s @ Ls.rootn@ path_base json_new_str json_set json_push
                ua @ un @ str_free
            end
            s @ id @ rot lsp-reply-to ret
        end
        a @ n @ "workspace/semanticTokens/refresh" streq a @ n @ "workspace/inlayHint/refresh" streq or if
            s @ lsp-docs-dirty s @ id @ 0 lsp-reply-to ret
        end
        a @ n @ "window/showMessageRequest" streq if
            s @ p @ "message" json_get json_str lsp-say
            s @ id @ 0 lsp-reply-to ret
        end
        a @ n @ "client/registerCapability" streq a @ n @ "client/unregisterCapability" streq or
        a @ n @ "window/workDoneProgress/create" streq or a @ n @ "workspace/diagnostic/refresh" streq or
        a @ n @ "workspace/codeLens/refresh" streq or if
            s @ id @ 0 lsp-reply-to ret
        end
        s @ id @ -32601 "lev does not do " a @ n @ str_cat 2dup >r >r lsp-reply-err r> r> str_free
    end
end

#lsp-dispatch [*, ls | message] -> [*]
# A message from the server handled (then freed, unless it is kept).
word lsp-dispatch
    with s m in
        g_lsp_in g_lsp_in @ 1 + !
        0 g_lsp_keep! m @ g_lsp_msg!
        m @ "method" json_get json_str m @ "id" json_get
        with ma mn id in
            mn @ 0 == if
                id @ json_type JSON_INT == if s @ id @ json_int m @ lsp-answer end
            elif id @ json_type dup JSON_INT == swap JSON_STRING == or if
                s @ id @ ma @ mn @ m @ "params" json_get lsp-server-request
            else
                s @ ma @ mn @ m @ "params" json_get lsp-notified
            end
        end
        g_lsp_keep @ not if m @ json_free end
        0 g_lsp_msg!
        g_lsp_in g_lsp_in @ 1 - !
    end
end

#lsp-new [*, conf, root | root_len] -> [* | ls]
# A server's record (not started), on the list.
word lsp-new
    with c ra rn in
        Ls.size halloc
        with s in
            s @ c @ Ls.conf!
            ra @ rn @ str_copy s @ swap Ls.rootn! s @ swap Ls.root!
            s @ 0 Ls.pid! s @ -1 Ls.infd! s @ -1 Ls.outfd! s @ -1 Ls.errfd!
            s @ 4096 strbuf_new Ls.rbuf! s @ 256 strbuf_new Ls.wbuf! s @ 256 strbuf_new Ls.queue!
            s @ LS_OFF Ls.state! s @ 0 Ls.next_id! s @ 8 da_new Ls.reqs!
            s @ 0 Ls.init! s @ 0 Ls.caps! s @ 0 Ls.sync! s @ 16 Ls.enc!
            s @ 0 Ls.w_out! s @ 0 Ls.w_err! s @ 0 Ls.w_in! s @ 0 Ls.w_child! s @ 0 Ls.timer!
            s @ 0 Ls.deaths! s @ 256 strbuf_new Ls.log! s @ 1 Ls.synced!
            g_lsp_servers s @ push
            s @
        end
    end
end

#lsp-server-at [*, conf, root | root_len] -> [* | ls]
# The configuration's server for the root: the one there is, else a new
# one, started.
word lsp-server-at
    with c ra rn in
        g_lsp_servers @ da_len upto
            g_lsp_servers @ swap da_get
            dup Ls.conf@ c @ == over Ls.root@ 2 pick Ls.rootn@ ra @ rn @ streq and if
                dup Ls.state@ LS_OFF == over Ls.state@ LS_DEAD == or if dup lsp-start end
                ret
            end
            drop
        end
        c @ ra @ rn @ lsp-new
        dup lsp-start
    end
end

#lsp-up? [* | ls] -> [* | flag]
# Whether the server takes requests (started again first when it ended;
# while it starts, they wait for it).
word lsp-up?
    with s in
        s @ 0 == if 0 ret end
        s @ Ls.state@ LS_DEAD == if s @ lsp-start end
        s @ Ls.state@ dup LS_READY == swap LS_INIT == or
    end
end

#lsp-stop [* | ls] -> [*]
# The server asked to end (shutdown, then exit), waited for a second,
# then killed.
word lsp-stop
    with s in
        s @ Ls.timer@ if s @ Ls.timer@ ev_cancel s @ 0 Ls.timer! end
        s @ Ls.state@ LS_READY == if
            s @ LQ_SHUTDOWN "shutdown" 0 0 lsp-request
            s @ swap 1000 lsp-wait-ms
            s @ "exit" 0 lsp-notify
        end
        s @ Ls.w_child@ dup if ev_cancel else drop end s @ 0 Ls.w_child!
        s @ Ls.infd@ 0 >= if s @ Ls.infd@ close drop s @ -1 Ls.infd! end
        s @ Ls.pid@ 0 > if s @ Ls.pid@ 1000 lsp-reap drop end
        s @ 0 Ls.pid!
        s @ lsp-close-fds
        s @ lsp-forget
        s @ LS_OFF Ls.state!
    end
end

#lsp-stop-all [*] -> [*]
# Every server stopped (lev ends).
word lsp-stop-all
    g_lsp_servers @ 0 == if ret end
    g_lsp_servers @ da_len upto g_lsp_servers @ swap da_get lsp-stop end
end

#lsp-init [*] -> [*]
# The client's state, and the servers lev knows.
word lsp-init
    8 da_new g_lsp_confs! 8 da_new g_lsp_servers!
    1 g_lsp_on! 0 g_lsp_l2! 1 g_lsp_hints! 1 g_lsp_sem! 1 g_wordkinds!
    lsp-conf-defaults
end

# ---------------------------------------------------------------------------
#  Language servers: the buffers' documents

# A buffer's document in its server: its URI, language, version, the text
# as the server has it and the changes not sent yet.
struct Ldoc
    field ls 8
    field uri 8                 # (a string it owns)
    field urin 8
    field lang 8                # the languageId (a string it owns)
    field langn 8
    field ver 8
    field open 8                # 1 while the server has it open
    field shadow 8              # the text as the server has it (a strbuf; changes sent one by one)
    field pend 8                # the changes not sent yet (a JSON array; 0: none)
    field npend 8
    field full 8                # 1: the whole text is sent next
    field dirty 8               # 1: its inlay hints and semantic tokens to ask for again
    field sem 8                 # its semantic tokens: line, column, length, colour (4 cells each; a dyn_arr)
    field semx 8                # ... the first of each line's (a dyn_arr, a cell a line, and one more)
    field hints 8               # its inlay hints: line, column, text, text length (a dyn_arr, 4 cells each)
    field djs 8                 # its diagnostics as the server sent them (JSON, a strbuf)
end

#lsp-doc [* | buf] -> [* | doc]
# The buffer's document, 0 for none.
word lsp-doc dup if Buf.lsp@ end end

#lsp-of [* | buf] -> [* | ls]
# The buffer's server, 0 for none.
word lsp-of lsp-doc dup if Ldoc.ls@ end end

#lsp-attach [* | buf] -> [*]
# The buffer given to its language's server (started on its first file;
# one for each project root), unless it has one or none is for it.
word lsp-attach
    with b in
        b @ 0 == if ret end
        b @ Buf.lsp@ if ret end
        b @ lsp-conf-for
        with c in
            c @ 0 == if ret end
            b @ buf-abs
            with pa pn in
                c @ pa @ pn @ lsp-root-of
                with ra rn in
                    c @ ra @ rn @ lsp-server-at
                    ra @ rn @ str_free
                end
                Ldoc.size halloc
                with s d in
                    d @ s @ Ldoc.ls!
                    pa @ pn @ lsp_path_to_uri d @ swap Ldoc.urin! d @ swap Ldoc.uri!
                    b @ lsp-ext c @ LsConf.name@ c @ LsConf.namen@ lsp-lang-id str_copy d @ swap Ldoc.langn! d @ swap Ldoc.lang!
                    d @ 0 Ldoc.ver! d @ 0 Ldoc.open! d @ 64 strbuf_new Ldoc.shadow!
                    d @ 0 Ldoc.pend! d @ 0 Ldoc.npend! d @ 0 Ldoc.full! d @ 1 Ldoc.dirty!
                    d @ 16 da_new Ldoc.sem! d @ 16 da_new Ldoc.semx! d @ 8 da_new Ldoc.hints!
                    d @ 64 strbuf_new Ldoc.djs!
                    b @ d @ Buf.lsp!
                    s @ Ls.state@ LS_READY == if b @ lsp-doc-open end
                end
                pa @ pn @ str_free
            end
        end
    end
end

#lsp-hints-clear [* | doc] -> [*]
# The document's inlay hints dropped.
word lsp-hints-clear
    Ldoc.hints@
    with hs in
        hs @ da_len 4 / upto 4 * 2 + hs @ over da_get hs @ rot 1 + da_get str_free end
        hs @ da_clear drop
    end
end

#lsp-detach [* | buf] -> [*]
# The buffer's document closed in its server (didClose) and dropped.
word lsp-detach
    with b in
        b @ lsp-doc
        with d in
            d @ 0 == if ret end
            d @ Ldoc.open@ d @ Ldoc.ls@ Ls.state@ LS_READY == and if
                d @ Ldoc.ls@ "textDocument/didClose"
                json_new_object "textDocument" json_new_object "uri" d @ Ldoc.uri@ d @ Ldoc.urin@ json_new_str json_set json_set
                lsp-notify
            end
            d @ Ldoc.uri@ d @ Ldoc.urin@ str_free d @ Ldoc.lang@ d @ Ldoc.langn@ str_free
            d @ Ldoc.shadow@ strbuf_free d @ Ldoc.pend@ if d @ Ldoc.pend@ json_free end
            d @ lsp-hints-clear d @ Ldoc.hints@ da_free d @ Ldoc.sem@ da_free d @ Ldoc.semx@ da_free
            d @ Ldoc.djs@ strbuf_free
            d @ hfree
            b @ 0 Buf.lsp!
        end
    end
end

#lsp-docs-of [* | ls] -> [* | arr]
# The buffers whose documents are the server's (a new dyn_arr).
word lsp-docs-of
    8 da_new
    with s arr in
        g_bufs @ da_len upto
            g_bufs @ swap da_get
            dup lsp-of s @ == if arr @ swap da_push arr swap ! else drop end
        end
        arr @
    end
end

#lsp-docs-closed [* | ls] -> [*]
# The server's documents not open in it (it ended).
word lsp-docs-closed
    lsp-docs-of
    with arr in
        arr @ da_len upto
            arr @ swap da_get lsp-doc
            with d in
                d @ 0 Ldoc.open!
                d @ Ldoc.pend@ if d @ Ldoc.pend@ json_free end d @ 0 Ldoc.pend! d @ 0 Ldoc.npend!
            end
        end
        arr @ da_free
    end
end

#lsp-docs-dirty [* | ls] -> [*]
# The server's documents' hints and tokens to ask for again.
word lsp-docs-dirty
    lsp-docs-of
    with arr in
        arr @ da_len upto arr @ swap da_get lsp-doc 1 Ldoc.dirty! end
        arr @ da_free
    end
end

#lsp-open-docs [* | ls] -> [*]
# The server's documents opened in it (it is ready).
word lsp-open-docs
    lsp-docs-of
    with arr in
        arr @ da_len upto arr @ swap da_get lsp-doc-open end
        arr @ da_free
    end
end

#lsp-sync [* | ls] -> [*]
# Without a terminal: a round trip to the server after notifications (a
# request it answers, if only with an error: what it sent before is read
# then, its diagnostics as they are).
word lsp-sync
    with s in
        s @ Ls.synced@ s @ Ls.state@ LS_READY != or if ret end
        s @ 1 Ls.synced!
        s @ LQ_SYNC "lev/sync" 0 0 lsp-ask drop
    end
end

#lsp-pump [*] -> [*]
# Without a terminal, after each key: the changes sent, the servers that
# were told something waited for, the hints and tokens asked for again.
word lsp-pump
    g_lsp_servers @ da_len 0 == if ret end
    # (one that ended: started again now, where a terminal's loop would after a pause)
    g_lsp_servers @ da_len upto g_lsp_servers @ swap da_get dup Ls.state@ LS_DEAD == if lsp-start else drop end end
    lsp-flush-all
    g_lsp_servers @ da_len upto g_lsp_servers @ swap da_get lsp-sync end
    lsp-refresh-all
end

#lsp-state-name [* | ls] -> [*, addr | len]
word lsp-state-name
    Ls.state@
    dup LS_OFF == if drop "stopped" ret end
    dup LS_INIT == if drop "starting" ret end
    dup LS_READY == if drop "running" ret end
    LS_DEAD == if "ended (started again soon)" else "not running (:lsp restart)" end
end

#lsp-status [*] -> [*, addr | len]
# The servers started and those configured, as :lsp shows them (a new
# string).
word lsp-status
    256 strbuf_new
    with sb in
        g_lsp_servers @ da_len upto
            g_lsp_servers @ swap da_get
            with s in
                sb @ s @ lsp-name strbuf_append ": " strbuf_append s @ lsp-state-name strbuf_append
                s @ Ls.pid@ if " (pid " strbuf_append s @ Ls.pid@ strbuf_append_int 41 strbuf_append_char end
                " in " strbuf_append s @ Ls.root@ s @ Ls.rootn@ strbuf_append 10 strbuf_append_char drop
            end
        end
        g_lsp_servers @ da_len 0 == if sb @ "no server started\n" strbuf_append drop end
        sb @ "servers (:set " strbuf_append g_lsp_on @ not if "no" strbuf_append end "lsp, :set " strbuf_append
        g_lsp_l2 @ not if "no" strbuf_append end "l2lsp):\n" strbuf_append drop
        g_lsp_confs @ da_len upto
            g_lsp_confs @ swap da_get
            with c in
                sb @ "  " strbuf_append c @ LsConf.name@ c @ LsConf.namen@ strbuf_append " (" strbuf_append
                c @ LsConf.exts@ lsp-sl-join
                with ja jn in ja @ jn @ strbuf_append ja @ jn @ str_free end
                "): " strbuf_append
                c @ LsConf.cmdn@ if c @ LsConf.cmd@ c @ LsConf.cmdn@ else "none" end strbuf_append 10 strbuf_append_char drop
            end
        end
        sb @ strbuf_detach
    end
end

#lsp-restart [* | ls] -> [*]
# :lsp restart: the server stopped and started again.
word lsp-restart
    with s in
        s @ 0 == if "lsp: no server for this buffer" say-err ret end
        s @ lsp-stop s @ 0 Ls.deaths! s @ Ls.conf@ 0 LsConf.said!
        s @ lsp-start
    end
end

#lsp-show-log [* | ls] -> [*]
# :lsp log: what the server wrote on stderr and logged, over the windows.
word lsp-show-log
    with s in
        s @ 0 == if "lsp: no server for this buffer" say-err ret end
        s @ Ls.log@ strbuf_len 0 == if "lsp: the log is empty" say ret end
        s @ Ls.log@ strbuf_str popup
    end
end

#lsp-cur [*] -> [* | ls]
# The current buffer's server (the buffer given one first), 0 for none.
word lsp-cur cbuf lsp-attach cbuf lsp-of end

#ex-lsp [*] -> [*]
# :lsp: the servers (configured, started); :lsp restart, :lsp stop (the
# current buffer's), :lsp log (what it wrote on stderr and logged);
# :lsp server NAME EXTS [CMD], :lsp root NAME MARKERS (see lsp-server,
# lsp-root).
word ex-lsp
    ex-arg trim split_ws
    with parts in
        parts @ strlist_len 0 == if lsp-status 2dup popup str_free parts @ strlist_free ret end
        parts @ 0 strlist_get
        with va vn in
            va @ vn @ "server" streq parts @ strlist_len 3 >= and if
                ex-arg trim
                with a n in
                    parts @ 2 strlist_get drop a @ - n @ over -
                    with off rest in
                        a @ off @ + rest @ 32 index_of_byte
                        dup 0 < if drop rest @ end
                        with el in
                            parts @ 1 strlist_get a @ off @ + el @ a @ off @ + el @ + rest @ el @ - lsp-server
                        end
                    end
                end
            elif va @ vn @ "root" streq parts @ strlist_len 3 >= and if
                parts @ 1 strlist_get parts @ 2 strlist_get lsp-root
            elif va @ vn @ "restart" streq if
                lsp-cur lsp-restart
            elif va @ vn @ "stop" streq if
                cbuf lsp-of dup 0 == if drop "lsp: no server for this buffer" say-err else lsp-stop end
            elif va @ vn @ "log" streq if
                cbuf lsp-of lsp-show-log
            else
                "lsp: restart, stop, log, server NAME EXTS [CMD] or root NAME MARKERS" say-err
            end
        end
        parts @ strlist_free
    end
end

#ex-action [*] -> [*]
# :action: the language server's code actions here, in a menu.
word ex-action
    cbuf "codeActionProvider" lsp-cap
    dup 0 == if drop "action: no language server with code actions" say-err ret end
    lsp-actions
end

#lsp-reconsider [*] -> [*]
# After :set lsp or l2lsp: the buffers that should not have a server let
# go of theirs (their diagnostics too), those shown that should given one.
word lsp-reconsider
    g_bufs @ da_len upto
        g_bufs @ swap da_get
        with b in
            b @ Buf.lsp@ if
                b @ lsp-conf-for 0 == if b @ lsp-detach b @ diags-clear end
            elif b @ Buf.seen@ if
                b @ lsp-attach
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Language servers: positions (lines from 0, characters in UTF-8 bytes or
#  UTF-16 units as the server counts them), the texts' changes

#lsp-u8len [* | byte] -> [* | n]
# The bytes of the UTF-8 character the byte starts (1 for one that does
# not start one).
word lsp-u8len
    dup 240 >= if drop 4 ret end
    dup 224 >= if drop 3 ret end
    192 >= if 2 else 1 end
end

#lsp-u16-count [*, addr | len] -> [* | n]
# The UTF-16 units of the UTF-8 text.
word lsp-u16-count
    0 0
    with a n p c in
        while p @ n @ < do
            a @ p @ + c@
            with b in
                b @ 240 >= if c c @ 2 + ! else c c @ 1 + ! end
                p p @ b @ lsp-u8len + !
            end
        end
        c @
    end
end

#lsp-u16-off [*, addr, len | units] -> [* | offset]
# The byte offset of the UTF-16 unit in the UTF-8 text (its length past
# its end).
word lsp-u16-off
    0 0
    with a n ch p u in
        while p @ n @ < u @ ch @ < and do
            a @ p @ + c@
            with b in
                b @ 240 >= if u u @ 2 + ! else u u @ 1 + ! end
                p p @ b @ lsp-u8len + !
            end
        end
        p @ n @ min
    end
end

#lsp-col [*, enc, tb, line | pos] -> [* | character]
# The position's character on its line (in the server's units).
word lsp-col
    with enc tb l p in
        tb @ l @ tb_line_start
        with ls in
            enc @ 8 == if p @ ls @ - ret end
            tb @ ls @ p @ ls @ - tb_slice
            with a n in a @ n @ lsp-u16-count a @ n @ str_free end
        end
    end
end

#lsp-pos-of [*, enc, tb | pos] -> [*, line | character]
# The server's position of a place in the text.
word lsp-pos-of
    with enc tb p in
        tb @ p @ tb_line_of
        dup enc @ tb @ rot p @ lsp-col
    end
end

#lsp-byte [*, enc, tb, line | character] -> [* | pos]
# The place in the text of the server's position (at most its line's end;
# past the last line, the text's end).
word lsp-byte
    with enc tb l ch in
        l @ 0 < if 0 ret end
        l @ tb @ tb_line_count >= if tb @ tb_len ret end
        tb @ l @ tb_line_start tb @ l @ tb_line_end
        with ls le in
            enc @ 8 == if ls @ ch @ 0 max + le @ min ret end
            tb @ ls @ le @ ls @ - tb_slice
            with a n in
                a @ n @ ch @ lsp-u16-off ls @ +
                a @ n @ str_free
            end
        end
    end
end

#lsp-text-pos [*, enc, addr, len | offset] -> [*, line | character]
# The server's position of a byte offset in a text.
word lsp-text-pos
    with enc a n off in
        0 0 0
        with l ls i in
            while i @ off @ < i @ n @ < and do
                a @ i @ + c@ 10 == if l l @ 1 + ! ls i @ 1 + ! end
                i i @ 1 + !
            end
            l @
            enc @ 8 == if off @ ls @ - else a @ ls @ + off @ ls @ - lsp-u16-count end
        end
    end
end

#lsp-text-off [*, enc, addr, len, line | character] -> [* | offset]
# The byte offset in a text of the server's position (at most its line's
# end; past the last line, the text's end).
word lsp-text-off
    with enc a n l ch in
        0 0
        with k i in
            while k @ l @ < i @ n @ < and do
                a @ i @ + c@ 10 == if k k @ 1 + ! end
                i i @ 1 + !
            end
            k @ l @ < if n @ ret end
            a @ i @ + n @ i @ - 10 index_of_byte dup 0 < if drop n @ i @ - end
            with ll in
                enc @ 8 == if i @ ch @ 0 max ll @ min + ret end
                a @ i @ + ll @ ch @ lsp-u16-off i @ +
            end
        end
    end
end

#lsp-jpos [* | node] -> [*, line | character]
# A Position's line and character.
word lsp-jpos dup "line" json_get json_int swap "character" json_get json_int end

#lsp-jbyte [*, ls, buf | position] -> [* | pos]
# The place in the buffer's text of a Position.
word lsp-jbyte
    with s b p in s @ Ls.enc@ b @ Buf.tb@ p @ lsp-jpos lsp-byte end
end

#lsp-td [* | doc] -> [* | node]
# {"uri": URI}.
word lsp-td with d in json_new_object "uri" d @ Ldoc.uri@ d @ Ldoc.urin@ json_new_str json_set end end

#lsp-vtd [* | doc] -> [* | node]
# {"uri": URI, "version": VERSION}.
word lsp-vtd with d in d @ lsp-td "version" d @ Ldoc.ver@ json_new_int json_set end end

#lsp-uri-buf [*, uri | uri_len] -> [* | buf]
# The buffer whose document has the URI, 0 for none.
word lsp-uri-buf
    with ua un in
        g_bufs @ da_len upto
            g_bufs @ swap da_get
            dup lsp-doc dup if dup Ldoc.uri@ swap Ldoc.urin@ ua @ un @ streq else drop 0 end
            if ret end
            drop
        end
        0
    end
end

#lsp-doc-open [* | buf] -> [*]
# The buffer's document opened in its server (didOpen, with its text).
word lsp-doc-open
    with b in
        b @ lsp-doc
        with d in
            d @ 0 == if ret end
            d @ Ldoc.open@ d @ Ldoc.ls@ Ls.state@ LS_READY != or if ret end
            d @ dup Ldoc.ver@ 1 + Ldoc.ver!
            b @ Buf.tb@ tb_text
            with ta tn in
                d @ Ldoc.shadow@ strbuf_reset ta @ tn @ strbuf_append drop
                d @ Ldoc.ls@ "textDocument/didOpen"
                json_new_object "textDocument"
                    d @ lsp-vtd "languageId" d @ Ldoc.lang@ d @ Ldoc.langn@ json_new_str json_set
                    "text" ta @ tn @ json_new_str json_set
                json_set
                lsp-notify
                ta @ tn @ str_free
            end
            d @ Ldoc.pend@ if d @ Ldoc.pend@ json_free end
            d @ 1 Ldoc.open! d @ 0 Ldoc.full! d @ 0 Ldoc.pend! d @ 0 Ldoc.npend! d @ 1 Ldoc.dirty!
            lsp-arm
        end
    end
end

#lsp-arm [*] -> [*]
# On a terminal: the changes sent, and the hints and tokens asked for,
# 200 ms from now (unless that is set already).
word lsp-arm
    g_headless @ g_lsp_timer @ or if ret end
    g_loop @ 200 0 q( drop 0 g_lsp_timer! lsp-flush-all lsp-refresh-all ) ev_timer g_lsp_timer!
end

#lsp-go-full [* | doc] -> [*]
# The document's whole text sent next, not its changes.
word lsp-go-full
    with d in
        d @ Ldoc.pend@ if d @ Ldoc.pend@ json_free end
        d @ 0 Ldoc.pend! d @ 0 Ldoc.npend! d @ 1 Ldoc.full!
    end
end

#lsp-changed [*, buf, pos, deleted, ins | ins_len] -> [*]
# A change of the buffer's text (its listener's): for its server, as a
# range of the text as the server has it and the text there (once 64
# wait, or for a server that takes whole texts: the whole text).
word lsp-changed
    with b pos dl ia na in
        b @ Buf.lsp@
        with d in
            d @ Ldoc.open@ not if ret end
            d @ Ldoc.ls@ Ls.sync@
            with sy in
                sy @ 0 == if ret end
                lsp-arm
                d @ 1 Ldoc.dirty!
                d @ Ldoc.full@ if ret end
                sy @ 1 == d @ Ldoc.npend@ 64 >= or if d @ lsp-go-full ret end
                d @ Ldoc.shadow@
                with sb in
                    d @ Ldoc.ls@ Ls.enc@ sb @ strbuf_str pos @ lsp-text-pos
                    d @ Ldoc.ls@ Ls.enc@ sb @ strbuf_str pos @ dl @ + lsp-text-pos
                    lsp_range
                    with r in json_new_object "range" r @ json_set "text" ia @ na @ json_new_str json_set end
                    d @ Ldoc.pend@ dup 0 == if drop json_new_array end swap json_push d @ swap Ldoc.pend!
                    d @ dup Ldoc.npend@ 1 + Ldoc.npend!
                    # (the server's text as it will be)
                    pos @ sb @ strbuf_len min
                    with p in
                        p @ dl @ + sb @ strbuf_len min p @ -
                        with k in
                            sb @ strbuf_data p @ + dup k @ + sb @ strbuf_len p @ - k @ - memmove
                            sb @ sb @ strbuf_len k @ - strbuf_truncate drop
                        end
                        sb @ p @ ia @ na @ strbuf_insert drop
                    end
                end
            end
        end
    end
end

#lsp-retext [* | buf] -> [*]
# The buffer's text replaced by another (:e!): the whole of it sent next.
word lsp-retext
    lsp-doc
    dup 0 == if drop ret end
    dup Ldoc.open@ if lsp-go-full lsp-arm else drop end
end

#lsp-flush-doc [* | buf] -> [*]
# The buffer's changes not sent yet sent (didChange).
word lsp-flush-doc
    with b in
        b @ lsp-doc
        with d in
            d @ 0 == if ret end
            d @ Ldoc.open@ not if ret end
            d @ Ldoc.full@ not d @ Ldoc.pend@ 0 == and if ret end
            d @ dup Ldoc.ver@ 1 + Ldoc.ver!
            d @ Ldoc.full@ if
                d @ Ldoc.pend@ if d @ Ldoc.pend@ json_free end
                b @ Buf.tb@ tb_text
                with ta tn in
                    json_new_array json_new_object "text" ta @ tn @ json_new_str json_set json_push d @ swap Ldoc.pend!
                    d @ Ldoc.shadow@ strbuf_reset ta @ tn @ strbuf_append drop
                    ta @ tn @ str_free
                end
            end
            d @ Ldoc.ls@ "textDocument/didChange"
            json_new_object "textDocument" d @ lsp-vtd json_set "contentChanges" d @ Ldoc.pend@ json_set
            lsp-notify
            d @ 0 Ldoc.pend! d @ 0 Ldoc.npend! d @ 0 Ldoc.full!
        end
    end
end

#lsp-flush-all [*] -> [*]
# Every buffer's changes not sent yet sent.
word lsp-flush-all
    g_bufs @ da_len upto g_bufs @ swap da_get lsp-flush-doc end
end

#lsp-saved [* | buf] -> [*]
# After :w: the buffer's server told (didSave; its text too when it asks
# for it), the buffer given one when its file is new.
word lsp-saved
    with b in
        b @ Buf.lsp@ 0 == if b @ Buf.seen@ if b @ lsp-attach end ret end
        b @ lsp-flush-doc
        b @ lsp-doc
        with d in
            d @ Ldoc.open@ not if ret end
            json_new_object "textDocument" d @ lsp-td json_set
            d @ Ldoc.ls@ Ls.caps@ "textDocumentSync" json_get "save" json_get "includeText" json_get json_bool if
                b @ Buf.tb@ tb_text
                with ta tn in "text" ta @ tn @ json_new_str json_set ta @ tn @ str_free end
            end
            with ps in d @ Ldoc.ls@ "textDocument/didSave" ps @ lsp-notify end
        end
    end
end

#lsp-one-line [*, addr | len] -> [*, addr | len]
# The text with its newlines as spaces (a new string).
word lsp-one-line
    str_copy
    with a n in
        n @ upto a @ swap + dup c@ dup 10 == swap 13 == or if 32 c! else drop end end
        a @ n @ rtrim
    end
end

#lsp-on-diags [*, ls | params] -> [*]
# textDocument/publishDiagnostics: the buffer's diagnostics, as the
# compiler's are shown (the place underlined, the message under the
# windows, ]d [d).
word lsp-on-diags
    with s p in
        p @ "uri" json_get json_str lsp-uri-buf
        with b in
            b @ 0 == if ret end
            b @ lsp-of s @ != if ret end
            b @ diags-clear
            p @ "diagnostics" json_get
            with ds in
                ds @ json_len upto
                    ds @ swap json_at
                    with dj in
                        Diag.size halloc
                        with dg in
                            dj @ "range" json_get
                            with r in
                                s @ b @ r @ "start" json_get lsp-jbyte s @ b @ r @ "end" json_get lsp-jbyte
                                with sp ep in
                                    b @ Buf.tb@ sp @ tb_line_of
                                    with l in
                                        dg @ l @ Diag.line!
                                        dg @ sp @ b @ Buf.tb@ l @ tb_line_start - Diag.col!
                                        ep @ b @ Buf.tb@ l @ tb_line_end min sp @ - 1 max dg @ swap Diag.len!
                                    end
                                end
                            end
                            dj @ "severity" json_get json_int dup 0 == if drop 1 end 3 min dg @ swap Diag.sev!
                            dj @ "message" json_get json_str lsp-one-line dg @ swap Diag.msgn! dg @ swap Diag.msg!
                            dg @ 0 Diag.frep! dg @ 0 Diag.frepn! dg @ 0 Diag.fline! dg @ 0 Diag.fcol! dg @ 0 Diag.flen!
                            b @ Buf.diags@ dg @ da_push b @ swap Buf.diags!
                        end
                    end
                end
                b @ lsp-doc Ldoc.djs@ strbuf_reset ds @ json_emit drop
            end
            b @ b @ buf-seq Buf.diag_chg!
        end
    end
end

# ---------------------------------------------------------------------------
#  Language servers: K, gd, gD, gr

global g_lsp_rdata              # a string the next request keeps for its answer (0: none)
global g_lsp_rdatan

#lsp-cap [*, buf, name | name_len] -> [* | ls]
# The buffer's server when it does what the capability names (while it
# starts, any: the request waits), else 0.
word lsp-cap
    with b ca cn in
        b @ lsp-buf-ok? not if 0 ret end
        b @ lsp-attach
        b @ lsp-of
        with s in
            s @ lsp-up? not if 0 ret end
            s @ Ls.state@ LS_INIT == if s @ ret end
            s @ Ls.caps@ ca @ cn @ json_get
            dup 0 == if drop 0 ret end
            lsp-cap-on? not if 0 ret end
            s @
        end
    end
end

#lsp-tdpos [*, buf | pos] -> [* | node]
# {"textDocument": ..., "position": ...} of the place in the buffer.
word lsp-tdpos
    with b p in
        b @ lsp-of Ls.enc@ b @ Buf.tb@ p @ lsp-pos-of
        with l c in
            json_new_object "textDocument" b @ lsp-doc lsp-td json_set "position" l @ c @ lsp_pos json_set
        end
    end
end

#lsp-ask-cur [*, ls, kind, method, method_len | params] -> [*]
# lsp-ask for the current buffer (the word at the cursor kept for the
# answer).
word lsp-ask-cur
    with s k a n p in
        name-at-cursor g_lsp_rdatan! g_lsp_rdata!
        s @ k @ a @ n @ p @ cbuf lsp-ask drop
    end
end

#lsp-stale? [* | req] -> [* | flag]
# Whether the answer comes too late: the buffer, the cursor or the text
# not as they were when it was asked.
word lsp-stale?
    with r in
        r @ Lreq.buf@ cbuf != r @ Lreq.pos@ cpos != or r @ Lreq.chg@ g_changes @ != or
    end
end

#lsp-markdown [*, addr | len] -> [*, addr | len]
# Markdown's text as lev shows it: the code fences' lines left out (a new
# string).
word lsp-markdown
    lines
    with sl in
        256 strbuf_new
        sl @ strlist_len upto
            sl @ swap strlist_get
            2dup trim "```" starts_with? if 2drop else strbuf_append 10 strbuf_append_char end
        end
        sl @ strlist_free
        strbuf_detach
    end
end

#lsp-markup [*, sb | node] -> [* | sb]
# The text of hover's contents (MarkupContent, a MarkedString or an array
# of them) added.
word lsp-markup
    with sb m in
        m @ json_type JSON_STRING == if sb @ m @ json_str strbuf_append ret end
        m @ json_type JSON_ARRAY == if
            m @ json_len upto
                dup if sb @ "\n" strbuf_append drop end
                sb @ m @ rot json_at lsp-markup drop
            end
            sb @ ret
        end
        m @ "value" json_get json_str
        m @ "kind" json_get json_str "markdown" streq m @ "language" json_get or if
            lsp-markdown
            with xa xn in sb @ xa @ xn @ strbuf_append xa @ xn @ str_free end
        else
            sb @ -rot strbuf_append
        end
    end
end

#lsp-hover [* | ls] -> [*]
# K: the server's hover of the place at the cursor, in a box.
word lsp-hover
    with s in
        s @ LQ_HOVER cbuf lsp-cancel
        s @ LQ_HOVER "textDocument/hover" cbuf cpos lsp-tdpos lsp-ask-cur
    end
end

#lsp-on-hover [*, ls, req | result] -> [*]
word lsp-on-hover
    with s r res in
        r @ lsp-stale? if ret end
        res @ 0 == if "no hover" say ret end
        256 strbuf_new res @ "contents" json_get lsp-markup strbuf_detach
        with oa on in
            oa @ on @ trim
            with a n in
                n @ 0 == if "no hover" say else a @ n @ popup end
            end
            oa @ on @ str_free
        end
    end
end

#lsp-goto [*, ls | kind] -> [*]
# gd, gD, gr: the server's definitions, declarations or references of the
# place at the cursor.
word lsp-goto
    with s k in
        s @ k @ cbuf lsp-cancel
        cbuf cpos lsp-tdpos
        with p in
            k @ LQ_REFS == if
                p @ "context" json_new_object "includeDeclaration" lsp-true json_set json_set drop
                s @ k @ "textDocument/references" p @ lsp-ask-cur
            elif k @ LQ_DECL == if
                s @ k @ "textDocument/declaration" p @ lsp-ask-cur
            else
                s @ k @ "textDocument/definition" p @ lsp-ask-cur
            end
        end
    end
end

#lsp-text-of [*, path | path_len] -> [*, tb | made]
# The file's text: its buffer's (made 0), else read from the disk into a
# new text (made 1; an empty one when it cannot be read).
word lsp-text-of
    2dup buf-find dup if nip nip Buf.tb@ 0 ret end drop
    file_read if 2dup tb_from -rot str_free 1 ret end
    2drop "" tb_from 1
end

#lsp-loc [* | node] -> [*, uri, uri_len | range]
# A Location's or a LocationLink's URI and range (the target's
# selection's for a link).
word lsp-loc
    dup "targetUri" json_get if
        dup "targetUri" json_get json_str rot
        dup "targetSelectionRange" json_get dup if nip else drop "targetRange" json_get end
        ret
    end
    dup "uri" json_get json_str rot "range" json_get
end

#lsp-qf-add [*, ls, uri, uri_len | range] -> [*]
# A Location on the quickfix list: its file, line, column and the line's
# text.
word lsp-qf-add
    with s ua un r in
        ua @ un @ lsp_uri_to_path
        with pa pn in
            pa @ pn @ lsp-text-of
            with tb made in
                s @ Ls.enc@ tb @ r @ "start" json_get lsp-jpos lsp-byte
                with p in
                    tb @ p @ tb_line_of
                    with l in
                        tb @ l @ tb_line
                        with ta tn in
                            pa @ pn @ l @ 1 + p @ tb @ l @ tb_line_start - 1 + ta @ tn @ qf-add
                            ta @ tn @ str_free
                        end
                    end
                end
                made @ if tb @ tb_free end
            end
            pa @ pn @ str_free
        end
    end
end

#lsp-jump [*, ls, uri, uri_len | range] -> [*]
# To the Location (its file opened in the window; a jump, Ctrl-O back).
word lsp-jump
    with s ua un r in
        ua @ un @ lsp_uri_to_path
        with pa pn in
            jump-push
            pa @ pn @ buf-open
            dup cbuf != if g_win @ swap win-show else drop end
            s @ Ls.enc@ ctb r @ "start" json_get lsp-jpos lsp-byte cpos! clamp-normal set-want
            pa @ pn @ str_free
        end
    end
end

#lsp-locs-n [* | result] -> [* | n]
# How many Locations the answer has (one, an array of them, none).
word lsp-locs-n dup json_type JSON_OBJECT == if drop 1 else json_len end end

#lsp-locs-at [*, result | i] -> [* | node]
word lsp-locs-at over json_type JSON_OBJECT == if drop else json_at end end

#lsp-on-locs [*, ls, req | result] -> [*]
# gd gD gr's answer: to the one place, or the places on the quickfix list
# (its window open for more than one).
word lsp-on-locs
    with s r res in
        r @ Lreq.kind@
        dup LQ_REFS == if drop "references" elif LQ_DECL == if "declarations" else "definitions" end
        with ka kn in
            res @ lsp-locs-n 0 == if
                "no " ka @ kn @ str_cat " found" str_cat say-err-str ret
            end
            r @ Lreq.kind@ LQ_REFS != res @ lsp-locs-n 1 == and if
                s @ res @ 0 lsp-locs-at lsp-loc lsp-jump ret
            end
            64 strbuf_new ka @ kn @ strbuf_append " of " strbuf_append r @ Lreq.data@ r @ Lreq.datan@ strbuf_append
            strbuf_detach 2dup qf-clear str_free
            res @ lsp-locs-n upto s @ res @ rot lsp-locs-at lsp-loc lsp-qf-add end
            qf-done
        end
    end
end

# ---------------------------------------------------------------------------
#  Language servers: edits, completion (snippets), signature help

global g_lsp_cmp_root           # the completion's answer (a JSON root kept; 0: none)
global g_lsp_cmp_items          # ... its items, in the order shown (a dyn_arr of nodes)
global g_lsp_cmp_disp           # ... what the list shows of each (a strlist of new strings)
global g_lsp_cmp_dir            # the completion asked for: 1 Ctrl-N, -1 Ctrl-P, 0 a trigger character
global g_snip                   # a snippet's places (start and end marks, in their order; 0: none)
global g_snip_i                 # ... the one the cursor is at
global g_snip_tb                # ... the text they are marks of
global g_snip_sel               # 1: what is typed replaces the place's text (its placeholder)
global g_snip_out               # the snippet's text as it is parsed (a strbuf), and its
global g_snip_stops             # ... places: number, offset, length (3 cells each; a dyn_arr)
global g_lsp_sig                # the signature shown in insert mode (a strbuf; empty: none)
global g_lsp_sig_s              # ... the active parameter's bytes in it
global g_lsp_sig_e

#lsp-tbyte [*, ls, tb | position] -> [* | pos]
# The place in the text of a Position.
word lsp-tbyte
    with s tb p in s @ Ls.enc@ tb @ p @ lsp-jpos lsp-byte end
end

#lsp-apply-edits [*, ls, tb, edits | group] -> [* | n]
# The TextEdits applied to the text (from the last place to the first;
# group 1: one change for u): how many.
word lsp-apply-edits
    with s b es grp in
        es @ json_len 0 == if 0 ret end
        16 da_new
        with keys in
            es @ json_len upto
                with i in
                    s @ b @ es @ i @ json_at "range" json_get "start" json_get lsp-tbyte
                    20 shl i @ bor keys @ swap da_push keys swap !
                end
            end
            keys @ da_sort keys swap !
            grp @ if b @ tb_group_begin end
            keys @ da_len
            with i in
                while i @ 0 > do
                    i i @ 1 - !
                    es @ keys @ i @ da_get 1048575 band json_at
                    with e in
                        s @ b @ e @ "range" json_get "start" json_get lsp-tbyte
                        s @ b @ e @ "range" json_get "end" json_get lsp-tbyte
                        with p q in b @ p @ q @ p @ - 0 max e @ "newText" json_get json_str tb_replace end
                    end
                end
            end
            grp @ if b @ tb_group_end end
            keys @ da_len keys @ da_free
        end
    end
end

#lsp-snip-close [*, addr, len | from] -> [* | index]
# Where the } that closes the ${ before from is (len for none).
word lsp-snip-close
    1
    with a n i depth in
        while i @ n @ < do
            a @ i @ + c@
            with c in
                c @ 92 == if i i @ 2 + ! continue end
                c @ 36 == i @ 1 + n @ < and if a @ i @ + 1 + c@ 123 == if depth depth @ 1 + ! i i @ 2 + ! continue end end
                c @ 125 == if depth depth @ 1 - ! depth @ 0 == if i @ ret end end
                i i @ 1 + !
            end
        end
        n @
    end
end

#lsp-snip-num [*, addr, len | from] -> [*, n | after]
# The decimal number from there and where it ends.
word lsp-snip-num
    0
    with a n i v in
        while i @ n @ < if a @ i @ + c@ is_digit? else 0 end do
            v v @ 10 * a @ i @ + c@ 48 - + !
            i i @ 1 + !
        end
        v @ i @
    end
end

#lsp-snip-stop [*, num, start | end] -> [*]
# A place of the snippet (its text from start to end of the output).
word lsp-snip-stop
    with k s e in
        g_snip_stops @ k @ da_push s @ da_push e @ s @ - da_push g_snip_stops!
    end
end

#lsp-snip-parse [*, addr | len] -> [*]
# A snippet's text (LSP's syntax: $1, ${1:text}, ${1|a,b|}, $NAME,
# ${NAME:text}, \ escapes) onto g_snip_out, its places onto g_snip_stops.
word lsp-snip-parse
    0
    with a n i in
        while i @ n @ < do
            a @ i @ + c@
            with c in
                c @ 92 == i @ 1 + n @ < and if
                    g_snip_out @ a @ i @ + 1 + c@ strbuf_append_char drop i i @ 2 + !
                elif c @ 36 == i @ 1 + n @ < and if
                    a @ i @ + 1 + c@
                    with c2 in
                        c2 @ is_digit? if
                            a @ n @ i @ 1 + lsp-snip-num i swap !
                            g_snip_out @ strbuf_len dup lsp-snip-stop
                        elif c2 @ 123 == if
                            a @ n @ i @ 2 + lsp-snip-close
                            with e in
                                a @ n @ i @ 2 + lsp-snip-num
                                with k j in
                                    j @ i @ 2 + > if
                                        a @ j @ + c@
                                        with c3 in
                                            c3 @ 58 == if
                                                g_snip_out @ strbuf_len
                                                a @ j @ + 1 + e @ j @ - 1 - 0 max lsp-snip-parse
                                                k @ swap g_snip_out @ strbuf_len lsp-snip-stop
                                            elif c3 @ 124 == if
                                                # (a choice: its first)
                                                g_snip_out @ strbuf_len
                                                j @ 1 +
                                                with st q in
                                                    while q @ e @ < if a @ q @ + c@ dup 44 != swap 124 != and else 0 end do q q @ 1 + ! end
                                                    g_snip_out @ a @ j @ + 1 + q @ j @ - 1 - strbuf_append drop
                                                    k @ st @ g_snip_out @ strbuf_len lsp-snip-stop
                                                end
                                            else
                                                k @ g_snip_out @ strbuf_len dup lsp-snip-stop
                                            end
                                        end
                                    else
                                        # (${NAME:default}: the default)
                                        a @ i @ + 2 + e @ i @ - 2 - 0 max 58 index_of_byte
                                        dup 0 >= if
                                            i @ 2 + + 1 +
                                            with ds in a @ ds @ + e @ ds @ - 0 max lsp-snip-parse end
                                        else drop end
                                    end
                                end
                                i e @ 1 + !
                            end
                        elif c2 @ is_alpha? c2 @ 95 == or if
                            i i @ 1 + !
                            while i @ n @ < if a @ i @ + c@ dup is_alnum? swap 95 == or else 0 end do i i @ 1 + ! end
                        else
                            g_snip_out @ 36 strbuf_append_char drop i i @ 1 + !
                        end
                    end
                else
                    g_snip_out @ c @ strbuf_append_char drop i i @ 1 + !
                end
            end
        end
    end
end

#lsp-snippet [*, addr | len] -> [*, addr, len | stops]
# A snippet's text without its syntax (a new string) and its places, in
# the order Tab goes through them (1, 2, ..., then 0; each number's first;
# a dyn_arr of offset, length pairs).
word lsp-snippet
    g_snip_out @ 0 == if 256 strbuf_new g_snip_out! 16 da_new g_snip_stops! end
    g_snip_out @ strbuf_reset drop g_snip_stops @ da_clear drop
    lsp-snip-parse
    g_snip_out @ strbuf_str str_copy
    16 da_new 16 da_new
    with keys out in
        # (by number, 0 last; a number's first place)
        g_snip_stops @ da_len 3 / upto
            with i in
                g_snip_stops @ i @ 3 * da_get dup 0 == if drop 1000000 end 20 shl i @ bor
                keys @ swap da_push keys swap !
            end
        end
        keys @ da_sort keys swap !
        -1
        keys @ da_len upto
            keys @ swap da_get 1048575 band 3 *
            with j in
                g_snip_stops @ j @ da_get
                2dup == if drop else
                    nip
                    out @ g_snip_stops @ j @ 1 + da_get da_push g_snip_stops @ j @ 2 + da_get da_push out swap !
                end
            end
        end
        drop
        keys @ da_free
        out @
    end
end

#snip-end [*] -> [*]
# The snippet's places let go.
word snip-end
    g_snip @ 0 == if ret end
    g_snip @ da_len upto g_snip_tb @ g_snip @ rot da_get tb_mark_free end
    g_snip @ da_free 0 g_snip! 0 g_snip_sel!
end

#snip-go [* | i] -> [*]
# The cursor to the snippet's place i (its text then replaced by what is
# typed); past the last, the snippet ends.
word snip-go
    with i in
        i @ 2 * g_snip @ da_len >= g_snip_tb @ ctb != or if snip-end ret end
        i @ g_snip_i!
        g_snip @ i @ 2 * da_get tb_mark_pos g_snip @ i @ 2 * 1 + da_get tb_mark_pos
        with p q in
            p @ cpos!
            q @ p @ > g_snip_sel!
            # (the last place, with nothing to replace: the snippet ends there)
            i @ 1 + 2 * g_snip @ da_len >= q @ p @ == and if snip-end end
        end
    end
end

#snip-start [*, at, stops | text_len] -> [*]
# A snippet typed at the position (the text that long): Tab goes through
# its places, from the first.
word snip-start
    with at stops tn in
        snip-end
        stops @ da_len 0 == if stops @ da_free ret end
        ctb g_snip_tb!
        8 da_new
        stops @ da_len 2 / upto
            2 *
            with j in
                ctb at @ stops @ j @ da_get + 0 tb_mark_new da_push
                ctb at @ stops @ j @ da_get + stops @ j @ 1 + da_get + 1 tb_mark_new da_push
            end
        end
        g_snip!
        stops @ da_free
        0 snip-go
    end
end

#snip-typing [* | key] -> [* | done]
# Insert mode with a snippet's place chosen: what is typed takes the
# place of its text (Backspace deletes it: done 1); other keys keep it.
word snip-typing
    with k in
        g_snip_sel @ not if 0 ret end
        0 g_snip_sel!
        g_snip @ 0 == if 0 ret end
        k @ TUI_KEY_BACKSPACE == k @ 8 == or
        with bs in
            k @ 32 >= k @ 1114112 < and bs @ or not if 0 ret end
            g_snip @ g_snip_i @ 2 * da_get tb_mark_pos g_snip @ g_snip_i @ 2 * 1 + da_get tb_mark_pos
            with p q in
                q @ p @ > if p @ q @ p @ - del p @ cpos! end
            end
            bs @
        end
    end
end

#cmp-label [* | i] -> [*, addr | len]
# What the completion's list shows of candidate i.
word cmp-label
    g_lsp_cmp_disp @ if g_lsp_cmp_disp @ swap strlist_get ret end
    g_cmp @ swap strlist_get
end

#lsp-cmp-free [*] -> [*]
# The server's completion let go (its answer, its list).
word lsp-cmp-free
    g_lsp_cmp_root @ if g_lsp_cmp_root @ json_free 0 g_lsp_cmp_root! end
    g_lsp_cmp_items @ if g_lsp_cmp_items @ da_free 0 g_lsp_cmp_items! end
    g_lsp_cmp_disp @ if g_lsp_cmp_disp @ lsp-sl-free 0 g_lsp_cmp_disp! end
end

#lsp-cmp-accept [* | snippet] -> [*]
# The server's candidate kept (the completion ends): its other edits made
# (an import ...), and with snippet 1 (Ctrl-Y) its snippet's places to go
# through with Tab.
word lsp-cmp-accept
    with snip in
        g_lsp_cmp_items @ 0 == g_cmp_i @ 0 < or if ret end
        g_lsp_cmp_items @ g_cmp_i @ da_get
        with it in
            cbuf lsp-of
            with s in
                s @ 0 == if ret end
                snip @ it @ "insertTextFormat" json_get json_int 2 == and if
                    it @ lsp-item-text lsp-snippet
                    with sa sn stops in
                        g_cmp_start @ stops @ sn @ snip-start
                        sa @ sn @ str_free
                    end
                end
                it @ "additionalTextEdits" json_get
                with es in
                    es @ json_len if
                        s @ ctb es @ 0 lsp-apply-edits drop
                    end
                end
            end
        end
    end
end

#lsp-item-text [* | item] -> [*, addr | len]
# What a completion item puts in the text (its textEdit's, its
# insertText, its label; a part of it).
word lsp-item-text
    dup "textEdit" json_get dup if nip "newText" json_get json_str ret end drop
    dup "insertText" json_get dup if nip json_str ret end drop
    "label" json_get json_str
end

#lsp-item-plain [* | item] -> [*, addr | len]
# lsp-item-text as typed (a snippet's without its syntax; a new string).
word lsp-item-plain
    dup lsp-item-text rot "insertTextFormat" json_get json_int 2 == if
        lsp-snippet da_free
    else
        str_copy
    end
end

#lsp-item-disp [* | item] -> [*, addr | len]
# A completion item as the list shows it: its label, its detail (or its
# kind; a new string).
word lsp-item-disp
    with it in
        64 strbuf_new it @ "label" json_get json_str strbuf_append
        it @ "detail" json_get json_str
        with da dn in
            dn @ if "  " strbuf_append da @ dn @ strbuf_append strbuf_detach ret end
        end
        it @ "kind" json_get json_int
        with k in k @ if "  " strbuf_append k @ lsp-kind-name strbuf_append end end
        strbuf_detach
    end
end

#lsp-kind-name [* | kind] -> [*, addr | len]
# A CompletionItemKind's name.
word lsp-kind-name
    1 - "text method function constructor field variable class interface module property unit value enum keyword snippet color file reference folder enumMember constant struct event operator typeParameter"
    32 split_char
    with k sl in
        k @ 0 >= k @ sl @ strlist_len < and if sl @ k @ strlist_get else "" end
        sl @ strlist_free
    end
end

#lsp-complete [*, ls, dir | ch] -> [*]
# The server's completion of the word before the cursor (Ctrl-N, Ctrl-P:
# dir 1, -1; a trigger character typed: dir 0 and the character).
word lsp-complete
    with s d ch in
        s @ LQ_COMPLETE cbuf lsp-cancel
        d @ g_lsp_cmp_dir!
        cbuf cpos lsp-tdpos
        "context" json_new_object
        ch @ if
            "triggerKind" 2 json_new_int json_set
            8 alloc dup ch @ utf8_encode
            with buf k in "triggerCharacter" buf @ k @ json_new_str json_set buf @ 8 free end
        else
            "triggerKind" 1 json_new_int json_set
        end
        json_set
        with p in s @ LQ_COMPLETE "textDocument/completion" p @ cbuf lsp-ask drop end
    end
end

#lsp-filter? [*, item, prefix | prefix_len] -> [* | flag]
# Whether the item's filterText (or label) starts with the prefix, ASCII
# case ignored.
word lsp-filter?
    with it pa pn in
        pn @ 0 == if 1 ret end
        it @ "filterText" json_get dup if json_str else drop it @ "label" json_get json_str end
        pa @ pn @ lsp-ci-prefix?
    end
end

#lsp-on-complete [*, ls, req | result] -> [*]
# The server's candidates (those that start with what was typed, in their
# sortText's order): the completion's list, as Ctrl-N's; none: Ctrl-N's
# own (for a trigger character, nothing).
word lsp-on-complete
    with s r res in
        g_mode @ M_INSERT != if ret end
        r @ lsp-stale? if ret end
        res @ json_type JSON_ARRAY == if res @ else res @ "items" json_get end
        cmp-prefix-start
        with items st in
            # (where the server's edit starts, when it is on the line before the cursor)
            items @ json_len if
                items @ 0 json_at "textEdit" json_get
                dup "range" json_get dup if nip else drop "insert" json_get end
                dup if
                    s @ cbuf rot "start" json_get lsp-jbyte
                    dup cline lstart >= over cpos <= and if st swap ! else drop end
                else drop end
            end
            st @ cpos st @ - slice
            with pa pn in
                strlist_new
                with keys in
                    items @ json_len upto
                        with i in
                            items @ i @ json_at pa @ pn @ lsp-filter? if
                                items @ i @ json_at
                                dup "sortText" json_get dup if nip json_str else drop "label" json_get json_str end
                                str_copy
                                with ka kn in
                                    kn @ 8 + strbuf_new ka @ kn @ strbuf_append 1 strbuf_append_char
                                    1000000 i @ + strbuf_append_int strbuf_detach
                                    with xa xn in keys @ xa @ xn @ strlist_push keys swap ! end
                                    ka @ kn @ str_free
                                end
                            end
                        end
                    end
                    keys @ strlist_len 0 == if
                        keys @ lsp-sl-free pa @ pn @ str_free
                        g_lsp_cmp_dir @ if g_lsp_cmp_dir @ cmp-step end
                        ret
                    end
                    keys @ strlist_sort keys swap !
                    cmp-end
                    1 g_lsp_keep! g_lsp_msg @ g_lsp_cmp_root!
                    16 da_new g_lsp_cmp_items! strlist_new g_lsp_cmp_disp!
                    strlist_new
                    with sl in
                        keys @ strlist_len 200 min upto
                            keys @ swap strlist_get
                            with ka kn in ka @ kn @ + 7 - 7 parse_int drop 1000000 - end
                            items @ swap json_at
                            with it in
                                g_lsp_cmp_items @ it @ da_push g_lsp_cmp_items!
                                it @ lsp-item-plain
                                with xa xn in sl @ xa @ xn @ strlist_push sl swap ! end
                                it @ lsp-item-disp
                                with xa xn in g_lsp_cmp_disp @ xa @ xn @ strlist_push g_lsp_cmp_disp! end
                            end
                        end
                        sl @ g_cmp! st @ g_cmp_start! -1 g_cmp_i!
                        g_cmp_typed @ strbuf_reset pa @ pn @ strbuf_append drop
                    end
                    keys @ lsp-sl-free
                end
                pa @ pn @ str_free
            end
        end
        g_lsp_cmp_dir @ if g_lsp_cmp_dir @ cmp-step end
    end
end

#lsp-has-char? [*, node | char] -> [* | flag]
# Whether the JSON array of strings has the character.
word lsp-has-char?
    with arr c in
        8 alloc dup c @ utf8_encode
        with buf k in
            0
            arr @ json_len upto arr @ swap json_at json_str buf @ k @ streq or end
            buf @ 8 free
        end
    end
end

#lsp-sig-clear [*] -> [*]
word lsp-sig-clear g_lsp_sig @ if g_lsp_sig @ strbuf_reset drop end end

#lsp-sig-ask [* | ls] -> [*]
# The server's signature help at the cursor.
word lsp-sig-ask
    with s in
        s @ LQ_SIG cbuf lsp-cancel
        s @ LQ_SIG "textDocument/signatureHelp" cbuf cpos lsp-tdpos cbuf lsp-ask drop
    end
end

#lsp-typed [* | key] -> [*]
# A character typed in insert mode: a trigger character of the server's
# asks for its completion or its signature help; ) lets the signature go.
word lsp-typed
    with k in
        k @ 41 == if lsp-sig-clear end
        cbuf "signatureHelpProvider" lsp-cap
        dup if
            dup Ls.caps@ "signatureHelpProvider" json_get
            with s sh in
                sh @ "triggerCharacters" json_get k @ lsp-has-char?
                sh @ "retriggerCharacters" json_get k @ lsp-has-char? or
                if s @ lsp-sig-ask end
            end
        else drop end
        g_cmp @ if ret end
        cbuf "completionProvider" lsp-cap
        dup if
            dup Ls.caps@ "completionProvider" json_get "triggerCharacters" json_get k @ lsp-has-char?
            if 0 k @ lsp-complete else drop end
        else drop end
    end
end

#lsp-on-sig [*, ls, req | result] -> [*]
# The signature shown under the windows while insert mode lasts, its
# active parameter in bold.
word lsp-on-sig
    with s r res in
        g_mode @ M_INSERT != if ret end
        r @ lsp-stale? if ret end
        g_lsp_sig @ 0 == if 64 strbuf_new g_lsp_sig! end
        lsp-sig-clear
        res @ "signatures" json_get
        with sigs in
            sigs @ json_len 0 == if ret end
            sigs @ res @ "activeSignature" json_get json_int 0 max sigs @ json_len 1 - min json_at
            with sg in
                sg @ "label" json_get json_str
                with la ln in
                    g_lsp_sig @ la @ ln @ strbuf_append drop
                    0 g_lsp_sig_s! 0 g_lsp_sig_e!
                    sg @ "activeParameter" json_get dup 0 == if drop res @ "activeParameter" json_get end json_int
                    sg @ "parameters" json_get swap json_at "label" json_get
                    with pl in
                        pl @ json_type JSON_STRING == if
                            la @ ln @ pl @ json_str index_of
                            dup 0 >= if dup g_lsp_sig_s! pl @ json_str nip + g_lsp_sig_e! else drop end
                        elif pl @ json_type JSON_ARRAY == if
                            la @ ln @ pl @ 0 json_at json_int s @ Ls.enc@ 8 == if nip nip else lsp-u16-off end g_lsp_sig_s!
                            la @ ln @ pl @ 1 json_at json_int s @ Ls.enc@ 8 == if nip nip else lsp-u16-off end g_lsp_sig_e!
                        end
                    end
                end
            end
        end
    end
end

#draw-sig [*, row, col | width] -> [*]
# The signature on the last row: dim, its active parameter bold.
word draw-sig
    with r c w in
        g_lsp_sig @ strbuf_str
        with a n in
            g_scr @ r @ c @ a @ n @ TUI_BRIGHT TUI_BLACK + tui_color w @ tui_put_pad
            g_lsp_sig_e @ g_lsp_sig_s @ > g_lsp_sig_e @ n @ <= and if
                g_scr @ r @ c @ a @ g_lsp_sig_s @ tui_width + a @ g_lsp_sig_s @ + g_lsp_sig_e @ g_lsp_sig_s @ - TUI_BOLD tui_put drop
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Language servers: workspace edits, rename, code actions, formatting

global g_lsp_files              # the files the last workspace edit changed
global g_lsp_acts_root          # the code actions offered (a JSON root kept; 0: none)
global g_lsp_acts               # ... their array
global g_lsp_acts_ls            # ... their server

#lsp-cap-on? [* | node] -> [* | flag]
# Whether a capability's value says yes (an object, or true).
word lsp-cap-on?
    dup 0 == if ret end
    dup json_type JSON_BOOL == if json_bool ret end
    drop 1
end

#lsp-clone [* | node] -> [* | root]
# A copy of the JSON value (a new root).
word lsp-clone
    256 strbuf_new swap json_emit
    with sb in sb @ strbuf_str json_parse sb @ strbuf_free end
end

#lsp-uri-edits [*, ls, uri, uri_len | edits] -> [* | ok]
# The TextEdits made in the file: in its buffer (one change, for u), else
# in the file on the disk.
word lsp-uri-edits
    with s ua un es in
        es @ json_len 0 == if 1 ret end
        g_lsp_files g_lsp_files @ 1 + !
        ua @ un @ lsp-uri-buf
        dup 0 == if drop ua @ un @ lsp_uri_to_path 2dup buf-find -rot str_free end
        dup if Buf.tb@ s @ swap es @ 1 lsp-apply-edits drop 1 ret end
        drop
        ua @ un @ lsp_uri_to_path
        with pa pn in
            pa @ pn @ file_read
            if
                2dup tb_from -rot str_free
                with tb in
                    s @ tb @ es @ 0 lsp-apply-edits drop
                    tb @ tb_text
                    with ta tn in
                        pa @ pn @ ta @ tn @ file_write 0 <
                        ta @ tn @ str_free
                    end
                    tb @ tb_free
                    if "lsp: cannot write " pa @ pn @ str_cat say-err-str 0 else 1 end
                end
            else
                2drop "lsp: cannot read " pa @ pn @ str_cat say-err-str 0
            end
            pa @ pn @ str_free
        end
    end
end

#lsp-op-create [* | op] -> [*]
# A CreateFile: an empty file (one there kept unless overwrite).
word lsp-op-create
    with c in
        c @ "uri" json_get json_str lsp_uri_to_path
        with pa pn in
            pa @ pn @ exists? not c @ "options" json_get "overwrite" json_get json_bool or if
                pa @ pn @ "" file_write drop
            end
            pa @ pn @ str_free
        end
        g_lsp_files g_lsp_files @ 1 + !
    end
end

#lsp-op-rename [* | op] -> [*]
# A RenameFile: the file renamed, its buffer with it.
word lsp-op-rename
    with c in
        c @ "oldUri" json_get json_str lsp_uri_to_path
        c @ "newUri" json_get json_str lsp_uri_to_path
        with oa on na nn in
            oa @ on @ na @ nn @ rename 0 < if
                "lsp: cannot rename " oa @ on @ str_cat say-err-str
            else
                oa @ on @ buf-find
                with b in
                    b @ if b @ lsp-detach b @ Buf.tb@ na @ nn @ tb_set_path b @ lsp-attach end
                end
            end
            oa @ on @ str_free na @ nn @ str_free
        end
        g_lsp_files g_lsp_files @ 1 + !
    end
end

#lsp-op-delete [* | op] -> [*]
# A DeleteFile.
word lsp-op-delete
    with c in
        c @ "uri" json_get json_str lsp_uri_to_path
        with pa pn in pa @ pn @ unlink drop pa @ pn @ str_free end
        g_lsp_files g_lsp_files @ 1 + !
    end
end

#lsp-doc-change [*, ls | change] -> [*]
# One of documentChanges: a TextDocumentEdit or a file's creation,
# renaming, deletion.
word lsp-doc-change
    with s c in
        c @ "kind" json_get json_str
        with ka kn in
            kn @ 0 == if
                s @ c @ "textDocument" json_get "uri" json_get json_str c @ "edits" json_get lsp-uri-edits drop
            elif ka @ kn @ "create" streq if c @ lsp-op-create
            elif ka @ kn @ "rename" streq if c @ lsp-op-rename
            elif ka @ kn @ "delete" streq if c @ lsp-op-delete
            end
        end
    end
end

#lsp-apply-wsedit [*, ls | edit] -> [* | ok]
# A WorkspaceEdit made (documentChanges, else changes): in the buffers,
# and in the files on the disk not open; g_lsp_files counts them.
word lsp-apply-wsedit
    with s e in
        0 g_lsp_files!
        e @ 0 == if 0 ret end
        e @ "documentChanges" json_get
        with dc in
            dc @ if
                dc @ json_len upto s @ dc @ rot json_at lsp-doc-change end
                1 ret
            end
        end
        e @ "changes" json_get
        with ch in
            ch @ json_len upto
                with i in s @ ch @ i @ json_key_at ch @ i @ json_at lsp-uri-edits drop end
            end
        end
        1
    end
end

#lsp-files-say [*, what | what_len] -> [*]
# "WHAT in N files" said.
word lsp-files-say
    with wa wn in
        64 strbuf_new wa @ wn @ strbuf_append " in " strbuf_append g_lsp_files @ strbuf_append_int
        g_lsp_files @ 1 == if " file" else " files" end strbuf_append
        strbuf_detach say-str
    end
end

#lsp-rename [*, ls, new | new_len] -> [*]
# :rename NEW through the server.
word lsp-rename
    with s na nn in
        cbuf cpos lsp-tdpos "newName" na @ nn @ json_new_str json_set
        with p in s @ LQ_RENAME "textDocument/rename" p @ cbuf lsp-ask drop end
    end
end

#lsp-on-rename [*, ls, req | result] -> [*]
word lsp-on-rename
    with s r res in
        res @ 0 == if "rename: nothing to rename here" say-err ret end
        s @ res @ lsp-apply-wsedit drop
        "renamed" lsp-files-say
    end
end

#lsp-range-of [*, buf, from | to] -> [* | node]
# The Range of the places in the buffer.
word lsp-range-of
    with b p q in
        b @ lsp-of Ls.enc@ b @ Buf.tb@ p @ lsp-pos-of
        b @ lsp-of Ls.enc@ b @ Buf.tb@ q @ lsp-pos-of
        lsp_range
    end
end

#lsp-ex-range [*] -> [* | node]
# The : command's lines' Range (none: the cursor's place).
word lsp-ex-range
    g_ra @ 0 >= if cbuf g_ra @ lstart g_rb @ g_ra @ max lend lsp-range-of ret end
    cbuf cpos cpos lsp-range-of
end

#lsp-format [* | ls] -> [*]
# :fmt through the server (with a range of lines, those when it can).
word lsp-format
    with s in
        json_new_object "textDocument" cbuf lsp-doc lsp-td json_set
        "options" json_new_object "tabSize" g_tabstop @ json_new_int json_set
        "insertSpaces" g_expand @ 0 != json_new_bool json_set json_set
        with p in
            g_ra @ 0 >= s @ Ls.caps@ "documentRangeFormattingProvider" json_get lsp-cap-on? and if
                p @ "range" lsp-ex-range json_set drop
                s @ LQ_FORMAT "textDocument/rangeFormatting" p @ cbuf lsp-ask drop
            else
                s @ LQ_FORMAT "textDocument/formatting" p @ cbuf lsp-ask drop
            end
        end
    end
end

#lsp-on-format [*, ls, req | result] -> [*]
# The server's edits made (one change; the cursor kept on its line).
word lsp-on-format
    with s r res in
        r @ Lreq.buf@ cbuf != r @ Lreq.chg@ g_changes @ != or if ret end
        res @ json_len 0 == if "already formatted" say ret end
        cline
        with l in
            s @ ctb res @ 1 lsp-apply-edits drop
            l @ nlines 1 - min first-nonblank cpos!
        end
    end
end

#lsp-ctx-diags [*, buf, from | to] -> [* | node]
# The server's diagnostics of the buffer on lines from to to (copies, an
# array), for a code action's context.
word lsp-ctx-diags
    with b l1 l2 in
        json_new_array
        b @ lsp-doc Ldoc.djs@
        with sb in
            sb @ strbuf_len 0 == if ret end
            sb @ strbuf_str json_parse
            with all in
                all @ json_len upto
                    all @ swap json_at
                    with d in
                        d @ "range" json_get "start" json_get "line" json_get json_int l2 @ <=
                        d @ "range" json_get "end" json_get "line" json_get json_int l1 @ >= and
                        if d @ lsp-clone json_push end
                    end
                end
                all @ json_free
            end
        end
    end
end

#lsp-actions [* | ls] -> [*]
# :action: the server's code actions for the cursor's place (or the
# lines), in a menu.
word lsp-actions
    with s in
        lsp-ex-range
        with rg in
            json_new_object "textDocument" cbuf lsp-doc lsp-td json_set
            "range" rg @ json_set
            "context" json_new_object
            "diagnostics" cbuf rg @ "start" json_get "line" json_get json_int rg @ "end" json_get "line" json_get json_int lsp-ctx-diags json_set
            "triggerKind" 1 json_new_int json_set json_set
            with p in s @ LQ_ACTION "textDocument/codeAction" p @ cbuf lsp-ask drop end
        end
    end
end

#lsp-acts-free [*] -> [*]
word lsp-acts-free
    g_lsp_acts_root @ if g_lsp_acts_root @ json_free 0 g_lsp_acts_root! end
    0 g_lsp_acts!
end

#lsp-on-actions [*, ls, req | result] -> [*]
# The actions (those not disabled) in a menu; the one chosen made.
word lsp-on-actions
    with s r res in
        lsp-acts-free
        r @ Lreq.buf@ cbuf != if ret end
        strlist_new
        with sl in
            res @ json_len upto
                res @ swap json_at
                dup "disabled" json_get if drop else
                    "title" json_get json_str str_copy
                    with ta tn in sl @ ta @ tn @ strlist_push sl swap ! end
                end
            end
            sl @ strlist_len 0 == if sl @ lsp-sl-free "no code actions" say ret end
            1 g_lsp_keep! g_lsp_msg @ g_lsp_acts_root! res @ g_lsp_acts! s @ g_lsp_acts_ls!
            sl @ "code actions" &lsp-act-chosen quot pick-from
        end
    end
end

#lsp-act-chosen [*, title | title_len] -> [*]
# The menu's choice made.
word lsp-act-chosen
    with ta tn in
        g_lsp_acts @ 0 == if ret end
        g_lsp_acts @ json_len upto
            g_lsp_acts @ swap json_at
            dup "disabled" json_get 0 == over "title" json_get json_str ta @ tn @ streq and if
                g_lsp_acts_ls @ swap 1 lsp-act-run
                lsp-acts-free ret
            end
            drop
        end
        lsp-acts-free
    end
end

#lsp-exec [*, ls | command] -> [*]
# A Command run by the server (workspace/executeCommand).
word lsp-exec
    with s c in
        json_new_object "command" c @ "command" json_get json_str json_new_str json_set
        c @ "arguments" json_get dup if lsp-clone with ag in "arguments" ag @ json_set end else drop end
        with p in s @ LQ_EXEC "workspace/executeCommand" p @ 0 lsp-ask drop end
    end
end

#lsp-act-run [*, ls, action | resolve] -> [*]
# A code action made: its edit, then its command (one with neither asked
# for in full first, when the server can and resolve is 1).
word lsp-act-run
    with s a rs in
        a @ "command" json_get json_type JSON_STRING == if s @ a @ lsp-exec ret end
        a @ "edit" json_get 0 == a @ "command" json_get 0 == and if
            rs @ s @ Ls.caps@ "codeActionProvider" json_get "resolveProvider" json_get json_bool and if
                s @ LQ_RESOLVE "codeAction/resolve" a @ lsp-clone cbuf lsp-ask drop
            end
            ret
        end
        a @ "edit" json_get dup if s @ swap lsp-apply-wsedit drop else drop end
        a @ "command" json_get dup if s @ swap lsp-exec else drop end
    end
end

# ---------------------------------------------------------------------------
#  Language servers: inlay hints, semantic tokens, symbols

global g_semb                   # a line's semantic classes, a byte each (a strbuf)
global g_lsp_syms               # the symbols in the picker: their text (a strlist),
global g_lsp_syms_uri           # ... URIs (a strlist), places (line, character; a dyn_arr)
global g_lsp_syms_pos
global g_lsp_syms_ls            # ... their server

#lsp-whole-range [* | buf] -> [* | node]
# The Range of the buffer's whole text.
word lsp-whole-range Buf.tb@ tb_line_count 0 0 rot 0 lsp_range end

#lsp-refresh-doc [* | buf] -> [*]
# The buffer's hints and tokens asked for (their earlier requests let go).
word lsp-refresh-doc
    with b in
        b @ lsp-doc
        with d in
            d @ 0 Ldoc.dirty!
            d @ Ldoc.ls@
            with s in
                g_lsp_hints @ s @ Ls.caps@ "inlayHintProvider" json_get lsp-cap-on? and if
                    s @ LQ_HINTS b @ lsp-cancel
                    json_new_object "textDocument" d @ lsp-td json_set "range" b @ lsp-whole-range json_set
                    with p in s @ LQ_HINTS "textDocument/inlayHint" p @ b @ lsp-ask drop end
                end
                g_lsp_sem @ s @ Ls.caps@ "semanticTokensProvider" json_get "full" json_get lsp-cap-on? and if
                    s @ LQ_SEM b @ lsp-cancel
                    json_new_object "textDocument" d @ lsp-td json_set
                    with p in s @ LQ_SEM "textDocument/semanticTokens/full" p @ b @ lsp-ask drop end
                end
            end
        end
    end
end

#lsp-refresh-all [*] -> [*]
# The hints and tokens of the documents changed since asked for again.
word lsp-refresh-all
    g_lsp_hints @ g_lsp_sem @ or not if ret end
    g_bufs @ da_len upto
        g_bufs @ swap da_get
        with b in
            b @ lsp-doc
            with d in
                d @ if d @ Ldoc.open@ d @ Ldoc.dirty@ and d @ Ldoc.ls@ Ls.state@ LS_READY == and if
                    b @ lsp-refresh-doc
                end end
            end
        end
    end
end

#lsp-label [* | hint] -> [*, addr | len]
# An inlay hint's text, its parts joined (a new string).
word lsp-label
    "label" json_get
    with l in
        l @ json_type JSON_STRING == if l @ json_str str_copy ret end
        64 strbuf_new
        l @ json_len upto l @ swap json_at "value" json_get json_str strbuf_append end
        strbuf_detach
    end
end

#lsp-on-hints [*, ls, req | result] -> [*]
# The hints kept (line, byte column, text; by line), shown at their
# lines' ends.
word lsp-on-hints
    with s r res in
        r @ Lreq.chg@ g_changes @ != if ret end
        r @ Lreq.buf@ lsp-doc
        with d in
            d @ 0 == if ret end
            d @ lsp-hints-clear
            16 da_new
            with keys in
                res @ json_len upto
                    with i in
                        res @ i @ json_at "position" json_get "line" json_get json_int 20 shl i @ bor
                        keys @ swap da_push keys swap !
                    end
                end
                keys @ da_sort keys swap !
                d @ Ldoc.hints@
                keys @ da_len upto
                    keys @ swap da_get 1048575 band res @ swap json_at
                    with h in
                        s @ r @ Lreq.buf@ h @ "position" json_get lsp-jbyte
                        with p in
                            r @ Lreq.buf@ Buf.tb@ p @ tb_line_of da_push
                            p @ da_push
                            h @ lsp-label with ha hn in ha @ da_push hn @ da_push end
                        end
                    end
                end
                d @ swap Ldoc.hints!
                keys @ da_free
            end
        end
    end
end

#draw-hints [*, buf, line, row, x | xe] -> [*]
# The line's hints after its end (dim, italic), as far as the window
# goes: a language server's inlay hints, or the stack hints.
word draw-hints
    with b l r x xe in
        b @ l @ buf-vhints dup 0 == if drop ret end
        with hs in
            hs @ da_len 4 / upto
                4 *
                with j in
                    hs @ j @ da_get l @ == x @ 1 + xe @ < and if
                        hs @ j @ 2 + da_get hs @ j @ 3 + da_get
                        with ha hn in
                            g_scr @ r @ x @ 1 + ha @ hn @ TUI_BRIGHT TUI_BLACK + tui_color TUI_ITALIC bor xe @ x @ - 1 - tui_put_pad
                            x x @ 1 + ha @ hn @ tui_width + !
                        end
                    end
                end
            end
        end
    end
end

#lsp-sem-class [*, ls | type] -> [* | class]
# The highlighting class of a token type of the server's legend.
word lsp-sem-class
    with s t in
        s @ Ls.caps@ "semanticTokensProvider" json_get "legend" json_get "tokenTypes" json_get t @ json_at json_str
        with a n in
            a @ n @ "keyword" streq a @ n @ "modifier" streq or if HL_KEYWORD ret end
            a @ n @ "string" streq a @ n @ "regexp" streq or if HL_STRING ret end
            a @ n @ "number" streq if HL_NUMBER ret end
            a @ n @ "comment" streq if HL_COMMENT ret end
            a @ n @ "macro" streq if HL_MACRO ret end
            a @ n @ "parameter" streq a @ n @ "local" streq or if HL_LOCAL ret end
            a @ n @ "compileTime" streq if HL_CT ret end
            a @ n @ "asm" streq if HL_ASM ret end
            a @ n @ "function" streq a @ n @ "method" streq or if HL_NAME ret end
            "type class struct enum interface typeParameter namespace" a @ n @ word-in? if HL_EFFECT ret end
            0
        end
    end
end

#lsp-on-sem [*, ls, req | result] -> [*]
# The tokens kept (line, byte column, bytes, class), with the index of
# each line's first, for draw-line.
word lsp-on-sem
    with s r res in
        r @ Lreq.chg@ g_changes @ != if ret end
        r @ Lreq.buf@ dup lsp-doc swap Buf.tb@
        with d tb in
            d @ 0 == if ret end
            d @ Ldoc.sem@ da_clear d @ Ldoc.semx@ da_clear
            res @ "data" json_get 0 0 0 0
            with ts ix data line ch la ln in
                data @ json_len 5 / upto
                    5 *
                    with j in
                        data @ j @ json_at json_int
                        with dl in
                            dl @ if line line @ dl @ + ! ch 0 ! end
                            line @ 0 < if line 0 ! end
                            ch ch @ data @ j @ 1 + json_at json_int + !
                            # (the line's text, once a line)
                            dl @ j @ 0 == or if
                                la @ if la @ ln @ str_free end
                                line @ tb @ tb_line_count < if tb @ line @ tb_line else "" str_copy end ln swap ! la swap !
                                # (the lines up to it start at the tokens so far)
                                while ix @ da_len line @ <= do ix @ ts @ da_len 4 / da_push ix swap ! end
                            end
                            s @ Ls.enc@ 8 == if ch @ else la @ ln @ ch @ lsp-u16-off end
                            s @ Ls.enc@ 8 == if ch @ data @ j @ 2 + json_at json_int + else la @ ln @ ch @ data @ j @ 2 + json_at json_int + lsp-u16-off end
                            with b0 b1 in
                                s @ data @ j @ 3 + json_at json_int lsp-sem-class
                                with c in
                                    c @ if ts @ line @ da_push b0 @ da_push b1 @ b0 @ - da_push c @ da_push ts swap ! end
                                end
                            end
                        end
                    end
                end
                ix @ ts @ da_len 4 / da_push ix swap !
                la @ if la @ ln @ str_free end
                d @ ts @ Ldoc.sem! d @ ix @ Ldoc.semx!
            end
        end
    end
end

#lsp-sem-line [*, buf, line | len] -> [* | flag]
# g_semb set to the line's semantic classes (len bytes): 1 when it has
# tokens.
word lsp-sem-line
    with b l n in
        b @ lsp-doc 0 == if b @ l @ n @ kinds-line ret end
        g_lsp_sem @ not if 0 ret end
        b @ lsp-doc dup 0 == if drop 0 ret end
        with d in
            d @ Ldoc.semx@
            with ix in
                l @ 1 + ix @ da_len >= if 0 ret end
                ix @ l @ da_get ix @ l @ 1 + da_get
                with t0 t1 in
                    t0 @ t1 @ >= if 0 ret end
                    g_semb @ 0 == if 256 strbuf_new g_semb! end
                    g_semb @ strbuf_reset drop
                    n @ upto drop g_semb @ 0 strbuf_append_char drop end
                    t1 @ t0 @ - upto
                        t0 @ + 4 *
                        with j in
                            d @ Ldoc.sem@ j @ 1 + da_get d @ Ldoc.sem@ j @ 2 + da_get d @ Ldoc.sem@ j @ 3 + da_get
                            with c0 k c in
                                k @ upto
                                    c0 @ + dup n @ < if g_semb @ strbuf_data swap + c @ c! else drop end
                                end
                            end
                        end
                    end
                    1
                end
            end
        end
    end
end

#lsp-sym-kind [* | kind] -> [*, addr | len]
# A SymbolKind's name.
word lsp-sym-kind
    1 - "file module namespace package class method property field constructor enum interface function variable constant string number boolean array object key null enumMember struct event operator typeParameter"
    32 split_char
    with k sl in
        k @ 0 >= k @ sl @ strlist_len < and if sl @ k @ strlist_get else "symbol" end
        str_copy sl @ strlist_free
    end
end

#lsp-syms-free [*] -> [*]
word lsp-syms-free
    g_lsp_syms @ if g_lsp_syms @ lsp-sl-free g_lsp_syms_uri @ lsp-sl-free g_lsp_syms_pos @ da_free end
    0 g_lsp_syms! 0 g_lsp_syms_uri! 0 g_lsp_syms_pos!
end

#lsp-sym-add [*, name, name_len, kind, uri, uri_len, container, container_len, show_path | pos] -> [*]
# A symbol for the picker: "NAME (KIND) [PATH:]LINE", its place a Position.
word lsp-sym-add
    with na nn k ua un ca cn sp p in
        64 strbuf_new
        cn @ if ca @ cn @ strbuf_append "." strbuf_append end
        na @ nn @ strbuf_append " (" strbuf_append k @ lsp-sym-kind with ka kn in ka @ kn @ strbuf_append ka @ kn @ str_free end ") " strbuf_append
        sp @ if
            ua @ un @ lsp_uri_to_path
            with pa pn in
                pa @ pn @ rel-path strbuf_append 58 strbuf_append_char
                pa @ pn @ str_free
            end
        end
        p @ "line" json_get json_int 1 + strbuf_append_int
        strbuf_detach
        with sa sn in g_lsp_syms @ sa @ sn @ strlist_push g_lsp_syms! end
        g_lsp_syms_uri @ ua @ un @ str_copy strlist_push g_lsp_syms_uri!
        g_lsp_syms_pos @ p @ "line" json_get json_int da_push p @ "character" json_get json_int da_push g_lsp_syms_pos!
    end
end

global g_lsp_pos0

#lsp-pos0 [*] -> [* | node]
# The Position 0:0 (kept).
word lsp-pos0 g_lsp_pos0 @ 0 == if 0 0 lsp_pos g_lsp_pos0! end g_lsp_pos0 @ end

#lsp-doc-syms [*, uri, uri_len, container, container_len | arr] -> [*]
# DocumentSymbols (their children with the parent's name before) or
# SymbolInformations added.
word lsp-doc-syms
    with ua un ca cn arr in
        arr @ json_len upto
            arr @ swap json_at
            with y in
                y @ "location" json_get if
                    y @ "name" json_get json_str y @ "kind" json_get json_int
                    y @ "location" json_get "uri" json_get json_str
                    y @ "containerName" json_get json_str 1
                    y @ "location" json_get "range" json_get dup if "start" json_get else drop lsp-pos0 end
                    lsp-sym-add
                else
                    y @ "name" json_get json_str y @ "kind" json_get json_int ua @ un @ ca @ cn @ 0
                    y @ "selectionRange" json_get "start" json_get lsp-sym-add
                    y @ "children" json_get
                    with ch in
                        ch @ json_len if
                            64 strbuf_new cn @ if ca @ cn @ strbuf_append "." strbuf_append end
                            y @ "name" json_get json_str strbuf_append strbuf_detach
                            with pa pn in ua @ un @ pa @ pn @ ch @ lsp-doc-syms pa @ pn @ str_free end
                        end
                    end
                end
            end
        end
    end
end

#lsp-symbols [*, ls, kind, query | query_len] -> [*]
# :symbols (LQ_DSYM) and :wsymbols [QUERY] (LQ_WSYM).
word lsp-symbols
    with s k qa qn in
        k @ LQ_DSYM == if
            json_new_object "textDocument" cbuf lsp-doc lsp-td json_set
            with p in s @ k @ "textDocument/documentSymbol" p @ cbuf lsp-ask drop end
        else
            json_new_object "query" qa @ qn @ json_new_str json_set
            with p in s @ k @ "workspace/symbol" p @ cbuf lsp-ask drop end
        end
    end
end

#lsp-on-syms [*, ls, req | result] -> [*]
# The symbols in a picker; the one chosen jumped to.
word lsp-on-syms
    with s r res in
        lsp-syms-free
        strlist_new g_lsp_syms! strlist_new g_lsp_syms_uri! 16 da_new g_lsp_syms_pos!
        s @ g_lsp_syms_ls!
        r @ Lreq.buf@ lsp-doc
        with d in d @ Ldoc.uri@ d @ Ldoc.urin@ 0 0 res @ lsp-doc-syms end
        g_lsp_syms @ strlist_len 0 == if lsp-syms-free "no symbols" say ret end
        strlist_new
        with sl in
            g_lsp_syms @ strlist_len upto
                g_lsp_syms @ swap strlist_get str_copy
                with xa xn in sl @ xa @ xn @ strlist_push sl swap ! end
            end
            sl @ r @ Lreq.kind@ LQ_DSYM == if "symbols" else "workspace symbols" end &lsp-sym-chosen quot pick-from
        end
    end
end

#lsp-sym-chosen [*, text | text_len] -> [*]
word lsp-sym-chosen
    with ta tn in
        g_lsp_syms @ 0 == if ret end
        g_lsp_syms @ ta @ tn @ strlist_index_of
        with i in
            i @ 0 >= if
                g_lsp_syms_uri @ i @ strlist_get lsp_uri_to_path
                with pa pn in
                    jump-push
                    pa @ pn @ buf-open
                    dup cbuf != if g_win @ swap win-show else drop end
                    g_lsp_syms_ls @ Ls.enc@ ctb g_lsp_syms_pos @ i @ 2 * da_get g_lsp_syms_pos @ i @ 2 * 1 + da_get lsp-byte
                    cpos! clamp-normal set-want
                    pa @ pn @ str_free
                end
            end
        end
        lsp-syms-free
    end
end

#ex-symbols [*] -> [*]
# :symbols: the buffer's symbols (its language server's) in a picker.
word ex-symbols
    cbuf "documentSymbolProvider" lsp-cap
    dup 0 == if drop "symbols: no language server with symbols" say-err ret end
    LQ_DSYM 0 0 lsp-symbols
end

#ex-wsymbols [*] -> [*]
# :wsymbols [QUERY]: the project's symbols with QUERY in their names.
word ex-wsymbols
    cbuf "workspaceSymbolProvider" lsp-cap
    dup 0 == if drop "wsymbols: no language server with symbols" say-err ret end
    LQ_WSYM ex-arg lsp-symbols
end

#lsp-answered-more [*, ls, req | result] -> [*]
# lsp-answered's kinds after initialize's.
word lsp-answered-more
    with s r res in
        r @ Lreq.kind@
        dup LQ_HOVER == if drop s @ r @ res @ lsp-on-hover
        elif dup LQ_DEF == over LQ_DECL == or over LQ_REFS == or if drop s @ r @ res @ lsp-on-locs
        elif dup LQ_COMPLETE == if drop s @ r @ res @ lsp-on-complete
        elif dup LQ_SIG == if drop s @ r @ res @ lsp-on-sig
        elif dup LQ_RENAME == if drop s @ r @ res @ lsp-on-rename
        elif dup LQ_FORMAT == if drop s @ r @ res @ lsp-on-format
        elif dup LQ_ACTION == if drop s @ r @ res @ lsp-on-actions
        elif dup LQ_RESOLVE == if drop s @ res @ 0 lsp-act-run
        elif dup LQ_HINTS == if drop s @ r @ res @ lsp-on-hints
        elif dup LQ_SEM == if drop s @ r @ res @ lsp-on-sem
        elif dup LQ_DSYM == over LQ_WSYM == or if drop s @ r @ res @ lsp-on-syms
        else drop
        end
    end
end

# ---------------------------------------------------------------------------
#  The quickfix list: places to go through (gr's references, :grep's
#  matches, :cdiag's diagnostics)
# ---------------------------------------------------------------------------

#qf-clear [*, title | title_len] -> [*]
# The list emptied, for what the title says made it next.
word qf-clear
    g_qf @ da_len upto
        g_qf @ swap da_get
        with e in e @ Qf.path@ e @ Qf.pathn@ str_free e @ Qf.text@ e @ Qf.textn@ str_free e @ hfree end
    end
    g_qf @ da_clear drop g_qf_i 0 !
    g_qf_title @ strbuf_reset -rot strbuf_append drop
end

#qf-add [*, path, path_len, line, col, text | text_len] -> [*]
# An entry at the end of the list (the strings copied; the text's spaces
# at its ends cut).
word qf-add
    with pa pn l c ta tn in
        Qf.size halloc
        with e in
            pa @ pn @ str_copy
            with xa xn in e @ xa @ Qf.path! e @ xn @ Qf.pathn! end
            ta @ tn @ trim str_copy
            with xa xn in e @ xa @ Qf.text! e @ xn @ Qf.textn! end
            e @ l @ Qf.line! e @ c @ Qf.col!
            g_qf e @ push
        end
    end
end

#qf? [* | buf] -> [* | flag]
word qf? dup 0 != swap g_qf_buf @ == and end

#rel-path [*, addr | len] -> [*, addr | len]
# A path under the working directory from there (a part of the path),
# else as short-path makes it.
word rel-path
    getcwd
    with a n ca cn in
        n @ cn @ > if a @ n @ ca @ cn @ starts_with? a @ cn @ + c@ 47 == and else 0 end
        ca @ cn @ str_free
        if a @ cn @ + 1 + n @ cn @ - 1 - ret end
        a @ n @ short-path
    end
end

#qf-text [*] -> [*, addr | len]
# The list as its buffer shows it: FILE:LINE:COL: TEXT lines (a new
# string).
word qf-text
    256 strbuf_new
    g_qf @ da_len upto
        g_qf @ swap da_get
        with e in
            e @ Qf.path@ e @ Qf.pathn@ rel-path strbuf_append 58 strbuf_append_char
            e @ Qf.line@ strbuf_append_int 58 strbuf_append_char e @ Qf.col@ strbuf_append_int
            ": " strbuf_append e @ Qf.text@ e @ Qf.textn@ strbuf_append 10 strbuf_append_char
        end
    end
    strbuf_detach
end

#qf-refresh [*] -> [*]
# The list's buffer (when there is one) made the list again.
word qf-refresh
    g_qf_buf @ 0 == if ret end
    qf-text
    with a n in
        a @ n @ tb_from dup tb_mark_saved
        g_qf_buf @ swap buf-retext
        a @ n @ str_free
    end
end

#qf-buf [*] -> [* | buf]
# The list's buffer, made the first time.
word qf-buf
    g_qf_buf @ if g_qf_buf @ ret end
    qf-text
    with a n in
        a @ n @ tb_from dup tb_mark_saved buf-new
        with b in
            "[Quickfix List]" str_copy
            with xa xn in b @ xa @ Buf.name! b @ xn @ Buf.namen! end
            g_qf_buf b @ !
        end
        a @ n @ str_free
        g_qf_buf @
    end
end

#qf-window [*] -> [* | win]
# The window that shows the list, 0 for none.
word qf-window
    g_wins @ da_len upto g_wins @ swap da_get dup Win.buf@ qf? if ret end drop end
    0
end

#qf-target [*] -> [* | win]
# The window an entry is shown in: the current one, unless it is the
# list's (or a terminal's): then another that shows a file.
word qf-target
    g_win @ Win.buf@ dup qf? swap term? or not if g_win @ ret end
    g_wins @ da_len upto
        g_wins @ swap da_get
        dup Win.buf@ dup qf? swap term? or not if ret end
        drop
    end
    g_win @
end

#qf-go [* | i] -> [*]
# To entry i of the list (its file in a window that shows files), the
# list's buffer's cursor on its line.
word qf-go
    with i in
        g_qf @ da_len 0 == if "the quickfix list is empty" say-err ret end
        i @ g_qf @ da_len >= if "no entry after the last" say-err ret end
        i @ 0 < if "no entry before the first" say-err ret end
        g_qf_i i @ !
        qf-window dup if
            with qw in qw @ Win.cur@ qw @ Win.buf@ Buf.tb@ i @ tb_line_start tb_mark_set end
        else drop end
        g_qf @ i @ da_get
        with e in
            # (the jump in the window the entry is shown in: Ctrl-O there
            # goes back in it, not to the list)
            qf-target g_win swap !
            jump-push
            e @ Qf.path@ e @ Qf.pathn@ buf-open
            dup cbuf != if g_win @ swap win-show else drop end
            e @ Qf.line@ 1 - 0 max nlines 1 - min
            with l in l @ lstart e @ Qf.col@ 1 max 1 - + l @ lend min cpos! end
            clamp-normal set-want
            64 strbuf_new 40 strbuf_append_char i @ 1 + strbuf_append_int " of " strbuf_append
            g_qf @ da_len strbuf_append_int ") " strbuf_append e @ Qf.text@ e @ Qf.textn@ strbuf_append
            strbuf_detach say-str
        end
    end
end

#qf-done [*] -> [*]
# The list made: its buffer made again, the first entry gone to, and the
# list's window opened when there is more than one.
word qf-done
    qf-refresh
    g_qf @ da_len 0 == if "nothing found: " g_qf_title @ strbuf_str str_cat say-err-str ret end
    g_qf @ da_len 1 > qf-window 0 == and if ex-copen end
    0 qf-go
end

#ex-copen [*] -> [*]
# :copen: the list in a window at the bottom, ten lines high (the window
# that shows it already, when there is one); the cursor stays.
word ex-copen
    qf-window dup if drop ret end drop
    NK_ROWS win-room? not if "not enough room" say-err ret end
    g_win @
    with prev in
        NK_ROWS qf-buf win-split
        NK_ROWS 0 win-to-edge
        NK_ROWS g_qf @ da_len 10 min 2 max win-resize
        g_win @ Win.cur@ g_win @ Win.buf@ Buf.tb@ g_qf_i @ tb_line_start tb_mark_set
        g_win prev @ !
    end
end

#ex-cclose [*] -> [*]
# :cclose: the list's window closed.
word ex-cclose
    qf-window dup if win-close else drop end
end

#ex-clist [*] -> [*]
# :clist: the list, over the windows.
word ex-clist
    g_qf @ da_len 0 == if "the quickfix list is empty" say ret end
    qf-text
    with a n in
        g_qf_title @ strbuf_str "\n" str_cat 2dup a @ n @ str_cat 2swap str_free
        2dup popup str_free
        a @ n @ str_free
    end
end

#qf-key [* | key] -> [* | done]
# Normal mode in the list's buffer: Enter goes to the entry on the line.
word qf-key
    TUI_KEY_ENTER == if cline qf-go 1 ret end
    0
end

#refs-in [*, path, path_len, text, text_len, name | name_len] -> [*]
# The tokens NAME (and &NAME) of the text on the quickfix list.
word refs-in
    with pa pn ta tn na nn in
        ta @ tn @ ll_tokens
        with toks in
            0
            while dup toks @ ll_ntoks < do
                toks @ over 4 ll_tok LK_WORD == if
                    ta @ tn @ toks @ 3 pick ll_text na @ nn @ _ls_name_skip
                    dup 0 >= if
                        toks @ 2 pick 0 ll_tok +
                        with at in
                            ta @ tn @ at @ line-end-of
                            at @ while dup 0 > if ta @ over 1 - + c@ 10 != else 0 end do 1 - end
                            with le ls in
                                0 ta @ at @ ls @ do-count-lines
                                with ln in
                                    pa @ pn @ ln @ 1 + at @ ls @ - 1 + ta @ ls @ + le @ ls @ - qf-add
                                end
                            end
                        end
                    else drop end
                end
                1 +
            end
            drop
            toks @ da_free
        end
    end
end

#do-count-lines [*, n, addr, pos | from] -> [* | n]
# n plus the newlines of the text before pos (the line pos is on, from 0).
word do-count-lines
    drop
    with n a p in
        n @ p @ upto a @ swap + c@ 10 == if 1 + end end
    end
end

#c-references [*] -> [*]
# gr: the places that name the word at the cursor on the quickfix list:
# in an L2 file, the tokens NAME and &NAME of the files the analysis read
# (the buffers' texts for those open) and of the other L2 buffers; else
# the word's whole-word matches in the buffers.
word c-references
    cbuf "referencesProvider" lsp-cap dup if LQ_REFS lsp-goto ret end drop
    name-at-cursor
    over c@ 38 == over 1 > and if
        with oa on in oa @ 1 + on @ 1 - str_copy oa @ on @ str_free end
    end
    with na nn in
        nn @ 0 == if "no word at the cursor" say-err na @ nn @ str_free ret end
        "references of " na @ nn @ str_cat 2dup qf-clear str_free
        cbuf l2-file? analyse and if
            # (the files analysed, a buffer's text for one open)
            ll_paths @ strlist_len upto
                with i in
                    ll_paths @ i @ strlist_get
                    with fa fn in
                        fa @ fn @ buf-find
                        dup if Buf.tb@ tb_text else drop ll_texts @ i @ strlist_get str_copy end
                        with ta tn in fa @ fn @ ta @ tn @ na @ nn @ refs-in ta @ tn @ str_free end
                    end
                end
            end
            # (and the L2 buffers the analysis did not read)
            g_bufs @ da_len upto
                g_bufs @ swap da_get
                with b in
                    b @ term? not b @ l2-file? and if
                        b @ buf-abs
                        with fa fn in
                            ll_paths @ fa @ fn @ strlist_index_of 0 < if
                                b @ Buf.tb@ tb_text
                                with ta tn in fa @ fn @ ta @ tn @ na @ nn @ refs-in ta @ tn @ str_free end
                            end
                            fa @ fn @ str_free
                        end
                    end
                end
            end
        else
            na @ nn @ regex_escape
            with ea en in
                "\\b" ea @ en @ str_cat
                with xa xn in xa @ xn @ "\\b" str_cat xa @ xn @ str_free end
                ea @ en @ str_free
            end
            with ra rn in
                ra @ rn @ 0 regex_compile
                with re in
                    re @ if
                        g_bufs @ da_len upto
                            g_bufs @ swap da_get
                            with b in b @ git-file? if b @ re @ grep-buf end end
                        end
                        re @ regex_free
                    end
                end
                ra @ rn @ str_free
            end
        end
        na @ nn @ str_free
        qf-done
    end
end

#grep-text [*, path, path_len, text, text_len | re] -> [*]
# The text's lines the regex matches on the quickfix list (where on each
# the first match starts).
word grep-text
    with pa pn ta tn re in
        0 0
        with ls ln in
            while ls @ tn @ < do
                ta @ tn @ ls @ line-end-of
                with le in
                    re @ ta @ ls @ + le @ ls @ - regex_search if
                        re @ 0 regex_group drop
                        with ms in pa @ pn @ ln @ 1 + ta @ ls @ + le @ ls @ - ms @ off-col 1 + ta @ ls @ + le @ ls @ - qf-add end
                    end
                    ls le @ 1 + ! ln ln @ 1 + !
                end
            end
        end
    end
end

#grep-buf [*, buf | re] -> [*]
# The buffer's lines the regex matches on the quickfix list.
word grep-buf
    with b re in
        b @ Buf.tb@ tb_text
        with ta tn in
            b @ Buf.tb@ tb_path dup 0 == if 2drop b @ buf-name end ta @ tn @ re @ grep-text
            ta @ tn @ str_free
        end
    end
end

#grep-skip? [*, name | name_len] -> [* | flag]
# A directory :grep does not go into: one starting with a dot, build/,
# node_modules/.
word grep-skip?
    with a n in
        n @ 0 > if a @ c@ 46 == else 0 end
        a @ n @ "build" streq or a @ n @ "node_modules" streq or
    end
end

#grep-file [*, path, path_len | re] -> [*]
# The file's matches (a buffer's text for one open; not a file with a NUL
# in its first 4096 bytes, taken as binary).
word grep-file
    with pa pn re in
        pa @ pn @ buf-find
        dup if re @ grep-buf ret end
        drop
        pa @ pn @ file_read not if 2drop ret end
        with ta tn in
            ta @ tn @ 4096 min 0 index_of_byte 0 < if pa @ pn @ ta @ tn @ re @ grep-text end
            ta @ tn @ str_free
        end
    end
end

#grep-tree [*, dir, dir_len | re] -> [*]
# The files under the directory (not grep-skip?'s), in order.
word grep-tree
    with da dn re in
        da @ dn @ listdir
        dup 0 < if drop ret end
        with dl in
            dl @ dl_len upto
                with i in
                    dl @ i @ dl_name
                    with na nn in
                        dn @ 1 == if da @ c@ 46 == else 0 end if na @ nn @ str_copy else da @ dn @ na @ nn @ path_join end
                        with p pn in
                            p @ pn @ is_dir? if
                                na @ nn @ grep-skip? not p @ pn @ is_symlink? not and if p @ pn @ re @ grep-tree end
                            else
                                p @ pn @ re @ grep-file
                            end
                            p @ pn @ str_free
                        end
                    end
                end
            end
            dl @ dl_free
        end
    end
end

#ex-grep [*] -> [*]
# :grep RE [PATH...]: the lines the regex matches in the files (and the
# files under the directories) on the quickfix list; without a path, the
# files under the working directory.
word ex-grep
    ex-arg dup 0 == if 2drop "grep: a pattern" say-err ret end
    32 split_char
    with parts in
        parts @ 0 strlist_get 2dup search-flags vre-compile
        with re in
            re @ 0 == if pat-error say-err parts @ strlist_free ret end
            "grep " ex-arg str_cat 2dup qf-clear str_free
            parts @ strlist_len 1 == if "." re @ grep-tree else
                parts @ strlist_len 1 - upto
                    1 + parts @ swap strlist_get
                    with pa pn in
                        pn @ if
                            pa @ pn @ is_dir? if pa @ pn @ re @ grep-tree else pa @ pn @ re @ grep-file end
                        end
                    end
                end
            end
            re @ regex_free
        end
        parts @ strlist_free
    end
    qf-done
end

#ex-cdiag [*] -> [*]
# :cdiag: the buffer's diagnostics (from the last check) on the quickfix
# list.
word ex-cdiag
    "diagnostics of " cbuf buf-name str_cat 2dup qf-clear str_free
    cbuf Buf.diags@
    with ds in
        ds @ da_len upto
            ds @ swap da_get
            with d in
                cbuf Buf.tb@ tb_path dup 0 == if 2drop cbuf buf-name end
                d @ Diag.line@ 1 + d @ Diag.col@ 1 + d @ Diag.msg@ d @ Diag.msgn@ qf-add
            end
        end
    end
    g_qf @ da_len 0 == if qf-refresh "no diagnostics (:check makes them)" say ret end
    qf-done
end

# ---------------------------------------------------------------------------
#  The picker: a list narrowed by what is typed (the letters in order,
#  not side by side), for files, buffers and scripts
# ---------------------------------------------------------------------------

#low [* | byte] -> [* | byte]
word low dup 65 >= over 90 <= and if 32 + end end

#fuzzy-pass [*, text, text_len, query, query_len, dir | marks] -> [* | score]
# One way of matching the query's bytes in the text's, in order (case
# ignored): each as soon as it can from the start (dir 1) or from the end
# (dir -1).  -1 when they do not match; more for bytes side by side, at a
# name's start (after / _ - . or a space) and in the last part of a path,
# less for a long text.  With marks (a dyn_arr; else 0), the positions
# matched pushed on it.
word fuzzy-pass
    with a n qa qn d marks in
        qn @ 0 == if 1000 n @ - 0 max ret end
        d @ 0 > if 0 n @ else qn @ 1 - -1 end
        -100 0 0
        with j i prev sc slash in
            a @ n @ 47 last_index_of_byte 1 + slash swap !
            d @ 0 < if i n @ 1 - ! end
            while i @ 0 >= i @ n @ < and j @ 0 >= and j @ qn @ < and do
                a @ i @ + c@ low qa @ j @ + c@ low == if
                    sc sc @ 10 + !
                    prev @ i @ d @ - == if sc sc @ 15 + ! end
                    i @ 0 == if 1 else a @ i @ + 1 - c@ dup 47 == over 95 == or over 45 == or over 46 == or swap 32 == or end
                    if sc sc @ 20 + ! end
                    i @ slash @ >= if sc sc @ 5 + ! end
                    marks @ if marks @ i @ da_push drop end
                    prev i @ ! j j @ d @ + !
                end
                i i @ d @ + !
            end
            d @ 0 > if j @ qn @ < else j @ 0 >= end if -1 ret end
            sc @ n @ - 0 max 1 +
        end
    end
end

#fuzzy-score [*, text, text_len, query | query_len] -> [* | score]
# How well the query matches the text: fuzzy-pass's better way (-1 when
# it does not match).
word fuzzy-score
    with a n qa qn in
        a @ n @ qa @ qn @ 1 0 fuzzy-pass
        a @ n @ qa @ qn @ -1 0 fuzzy-pass
        max
    end
end

#pick-filter [*] -> [*]
# The candidates that match what was typed, the best first (ties: the
# shorter, then the first), the first one chosen.
word pick-filter
    g_pick_hits @ da_clear drop
    g_pick_q @ strbuf_str
    with qa qn in
        g_pick @ strlist_len upto
            with i in
                g_pick @ i @ strlist_get qa @ qn @ fuzzy-score
                dup 0 >= if
                    # (ordered by the key: the score's complement, then the index)
                    1000000 swap - 0 max 20 shl i @ bor
                    g_pick_hits @ swap da_push g_pick_hits swap !
                else drop end
            end
        end
    end
    g_pick_hits @ da_sort g_pick_hits swap !
    g_pick_hits @ da_len upto
        with i in g_pick_hits @ dup i @ da_get 1048575 band i @ da_set end
    end
    g_pick_sel 0 !
end

#pick-from [*, list, title, title_len | q] -> [*]
# The picker opened on the list (a strlist of new strings, which it
# takes): the quotation [*, addr | len] -> [*] gets the one chosen.
word pick-from
    with sl ta tn fn in
        pick-close
        g_pick sl @ ! g_pick_fn fn @ !
        g_pick_title @ strbuf_reset ta @ tn @ strbuf_append drop
        g_pick_q @ strbuf_reset drop
        pick-filter
    end
end

#pick-close [*] -> [*]
word pick-close
    g_pick @ 0 == if ret end
    g_pick @ strlist_len upto g_pick @ swap strlist_get str_free end
    g_pick @ strlist_free g_pick 0 !
end

#pick-key [* | key] -> [*]
# A key in the picker: typed text narrows it, Backspace and Ctrl-U take
# back, Up Down (Ctrl-P Ctrl-N, Ctrl-K Ctrl-J, Tab) choose, Enter takes the
# one chosen, Esc closes it.
word pick-key
    with k in
        k @ TUI_KEY_ESC == k @ 3 == or if pick-close ret end
        k @ TUI_KEY_ENTER == if
            g_pick_hits @ da_len 0 == if pick-close ret end
            g_pick @ g_pick_hits @ g_pick_sel @ da_get strlist_get str_copy g_pick_fn @
            pick-close
            with a n fn in a @ n @ fn @ qcall a @ n @ str_free end
            ret
        end
        k @ TUI_KEY_UP == k @ 16 == or k @ 11 == or if g_pick_sel g_pick_sel @ 1 - 0 max ! ret end
        k @ TUI_KEY_DOWN == k @ 14 == or k @ 10 == or k @ 9 == or if
            g_pick_sel g_pick_sel @ 1 + g_pick_hits @ da_len 1 - 0 max min ! ret
        end
        k @ TUI_KEY_BACKSPACE == k @ 8 == or if
            g_pick_q @ strbuf_len if
                g_pick_q @ strbuf_str utf8-last-start g_pick_q @ swap strbuf_truncate drop pick-filter
            end
            ret
        end
        k @ 21 == if g_pick_q @ strbuf_reset drop pick-filter ret end
        k @ 32 >= k @ 1114112 < and if g_pick_q @ k @ strbuf_append_utf8 drop pick-filter end
    end
end

#utf8-last-start [*, addr | len] -> [* | pos]
# Where the text's last UTF-8 character starts.
word utf8-last-start
    with a n in
        n @ 0 == if 0 ret end
        n @ 1 -
        while dup 0 > if a @ over + c@ 192 band 128 == else 0 end do 1 - end
    end
end

#draw-pick [*, rows | cols] -> [*]
# The picker: a box in the middle, what was typed on its first line (the
# cursor after it), the candidates under it (the one chosen reversed, the
# letters matched in bold).
word draw-pick
    with rows cols in
        cols @ 4 - 90 min 20 max cols @ min rows @ 4 - 24 min 5 max rows @ min
        with w h in
            rows @ h @ - 2 / cols @ w @ - 2 /
            h @ 3 -
            with r c lines in
                64 strbuf_new 32 strbuf_append_char g_pick_title @ strbuf_str strbuf_append
                32 strbuf_append_char g_pick_hits @ da_len strbuf_append_int 47 strbuf_append_char
                g_pick @ strlist_len strbuf_append_int 32 strbuf_append_char
                with sb in g_scr @ r @ c @ h @ w @ sb @ strbuf_str 0 tui_popup sb @ strbuf_free end
                g_scr @ r @ 1 + c @ 1 + "> " TUI_BOLD tui_put
                g_scr @ r @ 1 + rot g_pick_q @ strbuf_str 0 w @ 4 - tui_put_pad
                g_scr @ r @ 1 + c @ 3 + g_pick_q @ strbuf_str tui_width + w @ c @ + 2 - min tui_cursor
                # (a window of the candidates that has the chosen one)
                g_pick_sel @ lines @ - 1 + 0 max
                with first in
                    lines @ upto
                        with i in
                            first @ i @ + g_pick_hits @ da_len < if
                                g_pick @ g_pick_hits @ first @ i @ + da_get strlist_get
                                first @ i @ + g_pick_sel @ == if TUI_REVERSE else 0 end
                                with a n at in
                                    g_scr @ r @ i @ + 2 + c @ 1 + "  " at @ tui_put
                                    g_scr @ r @ i @ + 2 + rot a @ n @ at @ w @ 4 - tui_put_pad
                                    r @ i @ + 2 + c @ 3 + a @ n @ at @ w @ 4 - pick-bold
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#pick-bold [*, row, col, addr, len, attr | width] -> [*]
# The text's bytes that the query matches (fuzzy-score's better way)
# drawn again in bold, on its row from col, in width cells.
word pick-bold
    with r c a n at w in
        g_pick_q @ strbuf_str
        with qa qn in
            qn @ 0 == if ret end
            a @ n @ qa @ qn @ 1 0 fuzzy-pass a @ n @ qa @ qn @ -1 0 fuzzy-pass >= if 1 else -1 end
            8 da_new
            with d marks in
                a @ n @ qa @ qn @ d @ marks @ fuzzy-pass drop
                # (a byte's cell: the characters that start before it)
                0 0
                with x k in
                    n @ upto
                        with i in
                            a @ i @ + c@ 192 band 128 != if
                                marks @ i @ da_find 0 >= x @ w @ < and if
                                    g_scr @ r @ c @ x @ + a @ i @ + a @ n @ i @ utf8-len-at at @ TUI_BOLD bor TUI_YELLOW tui_fg tui_put drop
                                end
                                x x @ 1 + !
                            end
                        end
                    end
                end
                marks @ da_free
            end
        end
    end
end

#utf8-len-at [*, addr, len | pos] -> [* | n]
# The bytes of the UTF-8 character that starts at pos.
word utf8-len-at
    with a n p in
        p @ 1 +
        while dup n @ < if a @ over + c@ 192 band 128 == else 0 end do 1 + end
        p @ -
    end
end

#files-under [*, list, dir, dir_len, prefix | prefix_len] -> [* | list]
# The files under the directory (not in grep-skip?'s), their paths from
# it after the prefix, on the list: 50000 at most.
word files-under
    with sl da dn pa pn in
        da @ dn @ listdir
        dup 0 < if drop sl @ ret end
        with dl in
            dl @ dl_len upto
                with i in
                    sl @ strlist_len 50000 < if
                        dl @ i @ dl_name
                        with na nn in
                            da @ dn @ na @ nn @ path_join
                            pn @ if pa @ pn @ na @ nn @ path_join else na @ nn @ str_copy end
                            with p ppn r rn in
                                dl @ i @ dl_type DT_DIR == dl @ i @ dl_type DT_UNKNOWN == if p @ ppn @ is_dir? p @ ppn @ is_symlink? not and or end
                                if
                                    na @ nn @ grep-skip? not if sl @ p @ ppn @ r @ rn @ files-under sl swap ! end
                                    r @ rn @ str_free
                                else
                                    sl @ r @ rn @ strlist_push sl swap !
                                end
                                p @ ppn @ str_free
                            end
                        end
                    end
                end
            end
            dl @ dl_free
        end
        sl @
    end
end

#open-picked [*, addr | len] -> [*]
# A file the picker chose, in the window.
word open-picked
    with a n in jump-push g_win @ a @ n @ buf-open dup cbuf != if win-show else 2drop end end
end

#c-pick-files [*] -> [*]
# Ctrl-P, :files: the picker on the files under the working directory (not
# the hidden ones or build/'s), Enter opening the one chosen.
word c-pick-files
    strlist_new "." "" files-under
    dup strlist_sort drop
    "files" &open-picked quot pick-from
end

#c-pick-buffers [*] -> [*]
# :buffers: the picker on the buffers' names, Enter showing the one chosen.
word c-pick-buffers
    strlist_new
    g_bufs @ da_len upto
        g_bufs @ swap da_get
        with b in b @ help? b @ qf? or not if b @ buf-name str_copy strlist_push end end
    end
    "buffers" q( 2dup buf-by-name dup if jump-push g_win @ swap win-show 2drop else drop 2drop end ) pick-from
end

#buf-by-name [*, addr | len] -> [* | buf]
# The buffer buf-name names so, 0 for none.
word buf-by-name
    with a n in
        g_bufs @ da_len upto g_bufs @ swap da_get dup buf-name a @ n @ streq if ret end drop end
        0
    end
end

# ---------------------------------------------------------------------------
#  Folds: lines shown as one ("+--  N lines: ..."), zf zF zd zE zo zc za
#  zO zC zA zR zM zj zk, :fold, :folddefs
# ---------------------------------------------------------------------------

#fold-lines [*, buf | fold] -> [*, first | last]
word fold-lines
    with b f in
        b @ Buf.tb@ f @ Fold.m1@ tb_mark_pos tb_line_of
        b @ Buf.tb@ f @ Fold.m2@ tb_mark_pos tb_line_of
    end
end

#fold-free [*, buf | fold] -> [*]
word fold-free
    with b f in b @ Buf.tb@ dup f @ Fold.m1@ tb_mark_free f @ Fold.m2@ tb_mark_free f @ hfree end
end

#folds-clear [* | buf] -> [*]
# Every fold of the buffer deleted.
word folds-clear
    with b in
        b @ Buf.folds@ 0 == if ret end
        b @ Buf.folds@ da_len upto b @ swap b @ Buf.folds@ swap da_get fold-free end
        b @ Buf.folds@ da_clear drop
    end
end

#folds-fix [* | buf] -> [*]
# The folds whose lines went (a change took the first past the last, or
# left one line) deleted.
word folds-fix
    with b in
        b @ Buf.folds@ 0 == if ret end
        b @ Buf.folds@ da_len
        while dup 0 > do
            1 -
            b @ Buf.folds@ over da_get
            with f in
                b @ f @ fold-lines >= if
                    b @ f @ fold-free
                    b @ Buf.folds@ over da_remove 2drop
                end
            end
        end
        drop
    end
end

#fold-create [*, first | last] -> [*]
# A fold of the current buffer over the lines (two at least), closed.
word fold-create
    with l1 l2 in
        l1 @ l2 @ min l1 @ l2 @ max l2 swap ! l1 swap !
        l2 @ nlines 1 - min l2 swap !
        l1 @ l2 @ >= if "a fold needs two lines" say-err ret end
        l1 @ l2 @ fold-add
        l1 @ first-nonblank cpos! set-want
    end
end

#fold-add [*, first | last] -> [*]
# A closed fold of the current buffer over the lines (the one there is,
# closed).
word fold-add cbuf -rot 1 fold-add-to end

#fold-add-to [*, buf, first, last | closed] -> [*]
# fold-add on the buffer, the fold closed or open.
word fold-add-to
    with b l1 l2 cl in
        b @ Buf.folds@ 0 == if b @ 4 da_new Buf.folds! end
        # (one over the same lines already: closed, not made twice)
        b @ Buf.folds@ da_len upto
            b @ Buf.folds@ swap da_get
            with f in
                b @ f @ fold-lines l2 @ == swap l1 @ == and if f @ cl @ Fold.closed! ret end
            end
        end
        Fold.size halloc
        b @ Buf.tb@
        with f tb in
            # (both pushed on by text put at them: lines put above the fold
            # stay out of it, lines put above its last line in it)
            f @ tb @ tb @ l1 @ tb_line_start 1 tb_mark_new Fold.m1!
            f @ tb @ tb @ l2 @ tb_line_start 1 tb_mark_new Fold.m2!
            f @ cl @ Fold.closed!
            b @ Buf.folds@ f @ da_push b @ swap Buf.folds!
        end
    end
end

#fold-closed-at [*, buf | line] -> [*, first, last | found]
# The outermost closed fold that has the line: its lines.
word fold-closed-at
    with b l in
        b @ Buf.folds@ 0 == if 0 0 0 ret end
        -1 -1
        with r1 r2 in
            b @ Buf.folds@ da_len upto
                b @ Buf.folds@ swap da_get
                with f in
                    f @ Fold.closed@ if
                        b @ f @ fold-lines
                        with a z in
                            a @ l @ <= z @ l @ >= and a @ z @ < and if
                                r1 @ 0 < a @ r1 @ < or z @ r2 @ > or if r1 a @ ! r2 z @ ! end
                            end
                        end
                    end
                end
            end
            r1 @ r2 @ r1 @ 0 >=
        end
    end
end

#fold-inner [*, buf, line | closed] -> [* | fold]
# The innermost fold that has the line (closed 1: only closed ones; 0:
# only open ones; -1: any), 0 for none.
word fold-inner
    with b l want in
        b @ Buf.folds@ 0 == if 0 ret end
        0 1000000000
        with best size in
            b @ Buf.folds@ da_len upto
                b @ Buf.folds@ swap da_get
                with f in
                    want @ 0 < f @ Fold.closed@ want @ == or if
                        b @ f @ fold-lines
                        with a z in
                            a @ l @ <= z @ l @ >= and z @ a @ - size @ < and if best f @ ! size z @ a @ - ! end
                        end
                    end
                end
            end
            best @
        end
    end
end

#fold-outer [*, buf, line | closed] -> [* | fold]
# The outermost fold that has the line (closed as fold-inner's), 0 for
# none.
word fold-outer
    with b l want in
        b @ Buf.folds@ 0 == if 0 ret end
        0 -1
        with best size in
            b @ Buf.folds@ da_len upto
                b @ Buf.folds@ swap da_get
                with f in
                    want @ 0 < f @ Fold.closed@ want @ == or if
                        b @ f @ fold-lines
                        with a z in
                            a @ l @ <= z @ l @ >= and z @ a @ - size @ > and if best f @ ! size z @ a @ - ! end
                        end
                    end
                end
            end
            best @
        end
    end
end

#any-closed? [* | buf] -> [* | flag]
word any-closed?
    with b in
        b @ Buf.folds@ 0 == if 0 ret end
        b @ Buf.folds@ da_len upto b @ Buf.folds@ swap da_get Fold.closed@ if 1 ret end end
        0
    end
end

#disp-start [*, buf | line] -> [* | line]
# The line a display line starts on: a closed fold's first, else the line.
word disp-start
    with b l in b @ l @ fold-closed-at if drop else 2drop l @ end end
end

#disp-next [*, buf | line] -> [* | line]
# The line the next display line starts on.
word disp-next
    with b l in b @ l @ fold-closed-at if nip 1 + else 2drop l @ 1 + end end
end

#disp-rows [*, buf, from | to] -> [* | n]
# The display lines from the line's to the other's, both counted.
word disp-rows
    with b a z in
        b @ any-closed? not if z @ a @ - 1 + ret end
        0 b @ a @ disp-start
        while dup z @ <= do swap 1 + swap b @ swap disp-next end
        drop
    end
end

#disp-back [*, buf, line | n] -> [* | line]
# The line n display lines above the line's starts on (0 at most).
word disp-back
    with b l n in
        b @ l @ disp-start
        n @ upto drop dup 0 > if 1 - b @ swap disp-start end end
    end
end

#folds-open-at [*, buf | line] -> [*]
# The folds that have the line opened.
word folds-open-at
    with b l in
        b @ Buf.folds@ 0 == if ret end
        b @ Buf.folds@ da_len upto
            b @ Buf.folds@ swap da_get
            with f in b @ f @ fold-lines l @ >= swap l @ <= and if f @ 0 Fold.closed! end end
        end
    end
end

#c-fold [* | how] -> [*]
# zo (0) zc (1) za (2) zd (3) zO (4) zC (5) zA (6) at the cursor's line.
word c-fold
    with h in
        cbuf folds-fix
        cbuf Buf.folds@ 0 == if "no fold here" say-err ret end
        cbuf cline
        with b l in
            b @ l @ -1 fold-inner 0 == if "no fold here" say-err ret end
            h @ 0 == if b @ l @ 1 fold-outer dup if 0 Fold.closed! else drop end ret end
            h @ 1 == if b @ l @ 0 fold-inner dup if 1 Fold.closed! b @ l @ disp-start lstart cpos! else drop end ret end
            h @ 2 == if
                b @ l @ 1 fold-outer dup if 0 Fold.closed! ret end drop
                1 c-fold ret
            end
            h @ 3 == if
                b @ l @ -1 fold-inner
                with f in b @ f @ fold-free b @ Buf.folds@ dup f @ da_find da_remove 2drop end
                ret
            end
            h @ 4 == if b @ l @ folds-open-at ret end
            h @ 5 == if b @ l @ 1 folds-set-at l @ b @ swap disp-start lstart cpos! ret end
            h @ 6 == if b @ l @ 1 fold-outer if 4 else 5 end c-fold ret end
        end
    end
end

#folds-set-at [*, buf, line | closed] -> [*]
# The folds that have the line closed (1) or opened (0).
word folds-set-at
    with b l c in
        b @ Buf.folds@ da_len upto
            b @ Buf.folds@ swap da_get
            with f in b @ f @ fold-lines l @ >= swap l @ <= and if f @ c @ Fold.closed! end end
        end
    end
end

#folds-all [* | closed] -> [*]
# zR (0) zM (1): every fold of the buffer opened, closed.
word folds-all
    with c in
        cbuf Buf.folds@ 0 == if ret end
        cbuf Buf.folds@ da_len upto cbuf Buf.folds@ swap da_get c @ Fold.closed! end
        c @ if cbuf cline disp-start lstart cpos! end
    end
end

#fold-jump [* | dir] -> [* | pos]
# zj (1): to the start of the next fold below; zk (-1): to the end of the
# one above.  -1 for none.
word fold-jump
    with d in
        cbuf folds-fix
        cbuf Buf.folds@ 0 == if -1 ret end
        cline -1
        with l best in
            cbuf Buf.folds@ da_len upto
                cbuf swap cbuf Buf.folds@ swap da_get fold-lines
                with a z in
                    d @ 0 > a @ l @ > and if best @ 0 < a @ best @ < or if best a @ ! end end
                    d @ 0 < z @ l @ < and if z @ best @ > if best z @ ! end end
                end
            end
            best @ 0 < if -1 ret end
            g_mkind MK_LINE !
            best @ first-nonblank
        end
    end
end

#ex-fold [*] -> [*]
# :[range]fold: a fold over the lines.
word ex-fold ex-range fold-create end

#def-head? [*, addr | len] -> [* | flag]
# Whether an L2 line starts a definition that goes on past it: word,
# inline word, macro, :asm, struct (at its start, not ended on it).
word def-head?
    rtrim
    with a n in
        a @ n @ "word " starts_with? a @ n @ "inline word " starts_with? or
        a @ n @ "macro " starts_with? or a @ n @ "struct " starts_with? or
        a @ n @ ":asm " starts_with? or
        not if 0 ret end
        a @ n @ " end" ends_with? if 0 ret end
        a @ n @ ":asm " starts_with? a @ n @ "}" ends_with? and if 0 ret end
        1
    end
end

#def-end? [*, addr, len | closer] -> [* | flag]
# Whether the line ends a definition: `}` for an :asm (closer 125), else
# `end` at its start.
word def-end?
    with a n c in
        c @ 125 == if n @ 0 > if a @ c@ 125 == else 0 end ret end
        a @ n @ "end" starts_with? not if 0 ret end
        n @ 3 == if 1 ret end
        a @ 3 + c@ byte-class 0 ==
    end
end

#line-text-in [*, addr | line] -> [*, addr | len]
# The line of the current buffer, in its text at addr (a part of it).
word line-text-in
    with a l in a @ l @ lstart + l @ lend l @ lstart - end
end

#c-folddefs [*] -> [*]
# :folddefs: in an L2 file, each definition (word, macro, :asm, struct ...
# at the start of a line) that takes more than its line folded, closed.
word c-folddefs
    cbuf l2-file? not if "folddefs: not an L2 file" say-err ret end
    ctb tb_text
    0 0
    with a n l count in
        while l @ nlines < do
            a @ l @ line-text-in def-head? if
                a @ l @ line-text-in drop c@ 58 == if 125 else 0 end
                l @ 1 +
                with closer k in
                    while k @ nlines < if a @ k @ line-text-in closer @ def-end? not else 0 end do k k @ 1 + ! end
                    k @ nlines < if
                        l @ k @ fold-add
                        count count @ 1 + !
                        l k @ !
                    end
                end
            end
            l l @ 1 + !
        end
        a @ n @ str_free
        count @ 0 == if "folddefs: no definition over more than its line" say ret end
        "folded " count @ int>str str_cat " definitions" str_cat say-str
        cbuf cline disp-start first-nonblank cpos! set-want
    end
end

# ---------------------------------------------------------------------------
#  Git: the lines changed since the index in the gutter (+ ~ _), ]c [c,
#  :blame, :gdiff, :git
# ---------------------------------------------------------------------------

#git-file? [* | buf] -> [* | flag]
# Whether the buffer is a file's (not a terminal's, the help's, the
# quickfix list's or one with no file).
word git-file?
    with b in
        b @ term? b @ help? or b @ qf? or if 0 ret end
        b @ Buf.name@ if 0 ret end
        b @ Buf.tb@ tb_path nip 0 >
    end
end

#git-cmd [* | buf] -> [* | cmd]
# A git command run in the directory of the buffer's file.
word git-cmd
    Buf.tb@ tb_path path_abs
    with pa pn in
        "git" cmd_new pa @ pn @ path_dir cmd_cwd
        pa @ pn @ str_free
    end
end

#git-name [* | buf] -> [*, addr | len]
# The buffer's file's name (in its directory; a part of its path).
word git-name Buf.tb@ tb_path path_base end

#git-forget [* | buf] -> [*]
# What git said of the buffer forgotten (asked again when it is drawn).
word git-forget
    with b in
        b @ Buf.git_base@ if b @ Buf.git_base@ b @ Buf.git_basen@ str_free end
        b @ 0 Buf.git_base! b @ 0 Buf.git_basen! b @ 0 Buf.git_state! b @ -1 Buf.git_chg!
        b @ Buf.git_signs@ if b @ Buf.git_signs@ da_free b @ 0 Buf.git_signs! end
    end
end

#git-forget-all [*] -> [*]
word git-forget-all g_bufs @ da_len upto g_bufs @ swap da_get git-forget end end

#git-fetch [* | buf] -> [*]
# The buffer's file as git's index has it (git show :./NAME), once: none
# when it is not in one (or git is not there).
word git-fetch
    with b in
        b @ Buf.git_state@ if ret end
        b @ 1 Buf.git_state!
        g_git @ not if ret end
        b @ git-file? not if ret end
        b @ git-cmd "show" cmd_arg
        ":./" b @ git-name str_cat
        with xa xn in xa @ xn @ cmd_arg xa @ xn @ str_free end
        dup cmd_capture
        with cmd oa on ea en code in
            cmd @ cmd_free ea @ en @ str_free
            code @ 0 == if b @ oa @ Buf.git_base! b @ on @ Buf.git_basen! else oa @ on @ str_free end
        end
    end
end

#git-signs [* | buf] -> [* | signs]
# Each line's sign (a dyn_arr of GS_ values, 0 for none; 0 when the file
# is not in git's index), made again when the text changed.
word git-signs
    with b in
        b @ git-fetch
        b @ Buf.git_base@ 0 == if 0 ret end
        b @ Buf.git_chg@ g_changes @ == b @ Buf.git_signs@ 0 != and if b @ Buf.git_signs@ ret end
        b @ Buf.git_signs@ if b @ Buf.git_signs@ da_free end
        b @ Buf.tb@ tb_text
        with ta tn in
            b @ Buf.git_base@ b @ Buf.git_basen@ lines ta @ tn @ lines
            with la lb in
                lb @ strlist_len 1 max dup da_new
                with n signs in
                    n @ upto drop signs @ 0 da_push signs swap ! end
                    la @ lb @ diff_lines
                    with ed in
                        # (a run of removed and added lines between kept ones:
                        # as many changed as both, the rest added, or a
                        # deletion's mark on the line before)
                        0 0 0
                        with bi dels adds in
                            ed @ diff_len 1 + upto
                                with i in
                                    i @ ed @ diff_len < if ed @ i @ diff_kind else DIFF_SAME end
                                    with k in
                                        k @ DIFF_DEL == if dels dels @ 1 + ! end
                                        k @ DIFF_ADD == if adds adds @ 1 + ! end
                                        k @ DIFF_SAME == if
                                            adds @ upto
                                                with j in
                                                    bi @ adds @ - j @ +
                                                    with l in
                                                        l @ 0 >= l @ n @ < and if signs @ j @ dels @ < if GS_CHANGE else GS_ADD end l @ da_set end
                                                    end
                                                end
                                            end
                                            dels @ adds @ > if
                                                adds @ 0 == if
                                                    bi @ 0 == if signs @ GS_DEL_TOP 0 da_set else signs @ GS_DEL bi @ 1 - n @ 1 - min da_set end
                                                end
                                            end
                                            dels 0 ! adds 0 !
                                        end
                                        k @ DIFF_DEL != if bi bi @ 1 + ! end
                                    end
                                end
                            end
                        end
                        ed @ diff_free
                    end
                    la @ strlist_free lb @ strlist_free
                    b @ signs @ Buf.git_signs!
                end
            end
            ta @ tn @ str_free
        end
        b @ g_changes @ Buf.git_chg!
        b @ Buf.git_signs@
    end
end

#git-sign-at [*, buf | line] -> [* | sign]
word git-sign-at
    with b l in
        b @ git-signs
        dup 0 == if ret end
        dup da_len l @ <= l @ 0 < or if drop 0 ret end
        l @ da_get
    end
end

#sign-look [* | sign] -> [*, addr, len | color]
# How a git sign is drawn.
word sign-look
    dup GS_ADD == if drop "+" TUI_GREEN ret end
    dup GS_CHANGE == if drop "~" TUI_YELLOW ret end
    GS_DEL == if "_" TUI_RED ret end
    "‾" TUI_RED
end

#draw-sign [*, win, row | line] -> [*]
# The line's sign in the gutter's first column.
word draw-sign
    with w r l in
        cbuf l @ git-sign-at
        with sg in
            sg @ 0 == if ret end
            sg @ sign-look tui_color TUI_BOLD bor
            with a n at in g_scr @ r @ w @ Win.col@ a @ n @ at @ tui_put drop end
        end
    end
end

#git-hunk [* | dir] -> [* | pos]
# ]c (1) [c (-1): to the start of the next change below, of the one above
# (count of them); -1 for none.
word git-hunk
    with d in
        cbuf git-signs
        with sg in
            sg @ 0 == if -1 ret end
            cline
            count1 upto
                drop
                d @ +
                while dup 0 >= over sg @ da_len < and if
                    # (past lines without a sign, and the rest of a change)
                    sg @ over da_get 0 == over 0 > if sg @ 2 pick 1 - da_get sg @ 3 pick da_get == else 0 end or
                else 0 end do d @ + end
                dup 0 < over sg @ da_len >= or if drop -1 ret end
            end
            g_mkind MK_LINE !
            nlines 1 - min first-nonblank
        end
    end
end

#ex-blame [*] -> [*]
# :blame: who changed the cursor's line last, when, and the commit's
# summary (git blame on the text as it is now).
word ex-blame
    cbuf git-file? not if "blame: not a file" say-err ret end
    cbuf git-cmd "blame" cmd_arg "--porcelain" cmd_arg "-L" cmd_arg
    cline 1 + int>str "," str_cat cline 1 + int>str str_cat
    with xa xn in xa @ xn @ cmd_arg xa @ xn @ str_free end
    "--contents" cmd_arg "-" cmd_arg "--" cmd_arg cbuf git-name cmd_arg
    ctb tb_text
    with c ta tn in
        c @ ta @ tn @ cmd_stdin cmd_capture
        with oa on ea en code in
            code @ 0 != if
                "blame: " ea @ en @ dup 0 == if 2drop "git failed" end 10 split_char dup 0 strlist_get str_copy
                with sl ra rn in sl @ strlist_free ra @ rn @ str_cat ra @ rn @ str_free end
                say-err-str
            else
                oa @ on @ blame-text popup
            end
            oa @ on @ str_free ea @ en @ str_free
        end
        c @ cmd_free ta @ tn @ str_free
    end
end

#blame-field [*, lines, key | key_len] -> [*, addr | len]
# The rest of the first line starting with "KEY " ("" for none; a part of
# the text).
word blame-field
    with sl ka kn in
        sl @ strlist_len upto
            sl @ swap strlist_get
            with a n in
                n @ kn @ > if a @ n @ ka @ kn @ starts_with? a @ kn @ + c@ 32 == and else 0 end
                if a @ kn @ + 1 + n @ kn @ - 1 - ret end
            end
        end
        ""
    end
end

#blame-text [*, addr | len] -> [*, addr | len]
# git blame --porcelain's lines for a line, as :blame shows them: the
# commit, its author and date, its summary (a new string).
word blame-text
    lines
    with sl in
        256 strbuf_new
        sl @ 0 strlist_get 32 split_char
        with f in f @ 0 strlist_get 8 min f @ strlist_free end
        with ha hn in
            ha @ hn @ "00000000" streq if "not committed yet" strbuf_append else
                ha @ hn @ strbuf_append "  " strbuf_append
                sl @ "author" blame-field strbuf_append "  " strbuf_append
                sl @ "author-time" blame-field parse_int if date-text with da dn in da @ dn @ strbuf_append da @ dn @ str_free end else drop end
                10 strbuf_append_char
                sl @ "summary" blame-field strbuf_append
            end
        end
        sl @ strlist_free
        strbuf_detach
    end
end

#date-text [* | unix_time] -> [*, addr | len]
# The day of a time (UTC), as YYYY-MM-DD (a new string).
word date-text
    86400 /
    # (days since 1970 to a civil date: Howard Hinnant's algorithm)
    719468 +
    with z in
        z @ 0 >= if z @ else z @ 146096 - end 146097 /
        with era in
            z @ era @ 146097 * -
            with doe in
                doe @ doe @ 1460 / - doe @ 36524 / + doe @ 146096 / - 365 /
                with yoe in
                    yoe @ era @ 400 * +
                    doe @ 365 yoe @ * yoe @ 4 / + yoe @ 100 / - -
                    with y doy in
                        5 doy @ * 2 + 153 /
                        with mp in
                            doy @ 153 mp @ * 2 + 5 / - 1 +
                            mp @ 10 < if mp @ 3 + else mp @ 9 - end
                            with d m in
                                m @ 2 <= if y @ 1 + else y @ end
                                with yy in
                                    32 strbuf_new yy @ strbuf_append_int 45 strbuf_append_char
                                    m @ 10 < if 48 strbuf_append_char end m @ strbuf_append_int 45 strbuf_append_char
                                    d @ 10 < if 48 strbuf_append_char end d @ strbuf_append_int
                                    strbuf_detach
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#ex-gdiff [*] -> [*]
# :gdiff: the buffer's changes since git's index (as the text is now, not
# only what was written), in a window above.
word ex-gdiff
    cbuf git-fetch
    cbuf Buf.git_base@ 0 == if "gdiff: the file is not in git's index" say-err ret end
    cbuf Buf.git_base@ cbuf Buf.git_basen@ ctb tb_text
    with ba bn ta tn in
        ba @ bn @ ta @ tn @ 3 diff_text
        ta @ tn @ str_free
        with da dn in
            dn @ 0 == if da @ dn @ str_free "gdiff: no changes" say ret end
            da @ dn @ tb_from dup tb_mark_saved buf-new
            with b in
                "[gdiff] " cbuf git-name str_cat
                with na nn in b @ na @ Buf.name! b @ nn @ Buf.namen! end
                NK_ROWS b @ win-split
            end
            da @ dn @ str_free
        end
    end
end

#ex-git [*] -> [*]
# :git ARGS: git ARGS in a window (in the directory of the buffer's file);
# what git says of the buffers asked again after.
word ex-git
    ex-arg dup 0 == if 2drop "git: what to run (:git status)" say-err ret end
    "git " 2swap str_cat
    with ca cn in
        cbuf git-file? if
            cbuf Buf.tb@ tb_path path_abs
            with pa pn in
                "cd " pa @ pn @ path_dir shell-quote-in str_cat " && " str_cat ca @ cn @ str_cat
                ca @ cn @ str_free cn swap ! ca swap !
                pa @ pn @ str_free
            end
        end
        ca @ cn @ sh-cmd "[git]" str_copy term-start-named
        ca @ cn @ str_free
    end
    git-forget-all
end

#shell-quote-in [*, addr | len] -> [*, addr | len]
# The text in single quotes for sh (a new string).
word shell-quote-in
    with a n in
        64 strbuf_new 39 strbuf_append_char
        n @ upto
            a @ swap + c@
            dup 39 == if drop "'\\''" strbuf_append else strbuf_append_char end
        end
        39 strbuf_append_char strbuf_detach
    end
end

# ---------------------------------------------------------------------------
#  Sessions: :mksession writes the buffers, the windows and their files,
#  cursors and sizes, and the options as an L2 script; lev -S FILE or
#  :source FILE makes them again
# ---------------------------------------------------------------------------

#ses-start [*] -> [*]
# A session's start: the current window the only one.
word ses-start
    ex-tabonly
    while g_wins @ da_len 1 > do
        g_wins @ 0 da_get dup g_win @ == if drop g_wins @ 1 da_get end win-close
    end
    g_ses @ da_clear drop
end

#ses-fold [*, path, path_len, first, last | closed] -> [*]
# A fold of the file's buffer.
word ses-fold
    with pa pn l1 l2 cl in
        pa @ pn @ buf-open
        with b in
            b @ Buf.tb@ tb_line_count 1 -
            with last in
                l1 @ 0 >= l1 @ l2 @ <= and l2 @ last @ <= and if b @ l1 @ l2 @ cl @ fold-add-to end
            end
        end
    end
end

#ses-win? [* | node] -> [* | flag]
# Whether the node has a window a session makes again (a file's).
word ses-win?
    with n in
        n @ Node.kind@ NK_WIN == if n @ Node.win@ Win.buf@ git-file? ret end
        n @ Node.kids@ da_len upto n @ Node.kids@ swap da_get ses-win? if 1 ret end end
        0
    end
end

#ses-buffer [*, path | path_len] -> [*]
# A buffer of the file (open, not shown).
word ses-buffer buf-open drop end

#ses-divide [*, weights..., n | kind] -> [*]
# The current window split into n (NK_ROWS: top to bottom; NK_COLS: left
# to right), their shares the weights (the first deepest): the first of
# them made the current one, the next ones for ses-next.
word ses-divide
    layout-all
    with n kind in
        g_win @ 8 da_new
        with w0 fr in
            fr @ 0 da_push fr swap !
            n @ 1 - upto
                drop
                g_win w0 @ !
                kind @ w0 @ Win.buf@ win-split
                fr @ g_win @ da_push fr swap !
            end
            fr @ w0 @ da_push fr swap !
            # (the weights: the last one on top)
            n @ upto
                n @ swap - fr @ swap da_get Win.node@ swap Node.wt!
            end
            g_win fr @ 1 da_get !
            g_ses @ fr @ da_push g_ses swap !
        end
    end
end

#ses-rows [*, weights... | n] -> [*]
word ses-rows NK_ROWS ses-divide end

#ses-cols [*, weights... | n] -> [*]
word ses-cols NK_COLS ses-divide end

#ses-next [*] -> [*]
# The next window of the last ses-divide made the current one.
word ses-next
    g_ses @ da_last
    with fr in
        fr @ 0 da_get 1 +
        with i in
            fr @ i @ 0 da_set
            g_win fr @ i @ 1 + da_get !
        end
    end
end

#ses-done [*] -> [*]
# The last ses-divide's windows all made.
word ses-done g_ses @ da_pop da_free drop end

#ses-edit [*, path, path_len, line, col | top] -> [*]
# The current window on the file, the cursor at the line and the byte in
# it (from 0), its first line shown top.
word ses-edit
    with pa pn l c t in
        pa @ pn @ buf-open dup cbuf != if g_win @ swap win-show else drop end
        l @ 0 max nlines 1 - min
        with ln in ln @ lstart c @ 0 max + ln @ lend min cpos! end
        clamp-normal set-want
        g_win @ t @ 0 max nlines 1 - min Win.top!
    end
end

#leaf-wins [*, list | node] -> [* | list]
# The windows under the node, in the order the layout has them, pushed on
# the list.
word leaf-wins
    with l n in
        n @ Node.kind@ NK_WIN == if l @ n @ Node.win@ da_push ret end
        n @ Node.kids@ da_len upto n @ Node.kids@ swap da_get l @ swap leaf-wins l swap ! end
        l @
    end
end

#ses-tab [*] -> [*]
# A session's next tab page: one window, on the current buffer until
# ses-edit shows its file.
word ses-tab cbuf tab-new end

#ses-focus [* | i] -> [*]
# Window i (in the layout's order) made the current one.
word ses-focus
    8 da_new g_root @ leaf-wins
    with i l in
        i @ 0 >= i @ l @ da_len < and if g_win l @ i @ da_get ! end
        l @ da_free
    end
end

#l2-string [*, sb, addr | len] -> [* | sb]
# The text as an L2 string literal, on the strbuf.
word l2-string
    with sb a n in
        sb @ 34 strbuf_append_char drop
        n @ upto
            a @ swap + c@
            with ch in
                ch @ 34 == ch @ 92 == or if sb @ 92 strbuf_append_char drop end
                ch @ 10 == if sb @ "\\n" strbuf_append drop else sb @ ch @ strbuf_append_char drop end
            end
        end
        sb @ 34 strbuf_append_char
    end
end

#ses-emit [*, sb | node] -> [* | sb]
# The script that makes the node's windows again in the current one.
word ses-emit
    with sb n in
        n @ Node.kind@ NK_WIN == if
            n @ Node.win@
            with w in
                w @ Win.buf@ git-file? not if sb @ "# (a window of no file)\n" strbuf_append ret end
                w @ Win.buf@ Buf.tb@ w @ Win.cur@ tb_mark_pos
                with tb p in
                    tb @ p @ tb_line_of
                    with l in
                        tb @ tb_path ses-path
                        with pa pn in sb @ pa @ pn @ l2-string drop pa @ pn @ str_free end
                        sb @ 32 strbuf_append_char
                        l @ strbuf_append_int 32 strbuf_append_char
                        p @ tb @ l @ tb_line_start - strbuf_append_int 32 strbuf_append_char
                        w @ Win.top@ strbuf_append_int " ses-edit\n" strbuf_append
                    end
                end
            end
            ret
        end
        # (the windows of no file left out: a split of one is that one)
        8 da_new
        n @ Node.kids@ da_len upto n @ Node.kids@ swap da_get dup ses-win? if da_push else drop end end
        with kids in
            kids @ da_len 0 == if kids @ da_free sb @ ret end
            kids @ da_len 1 == if sb @ kids @ 0 da_get ses-emit kids @ da_free ret end
            kids @ da_len upto kids @ swap da_get Node.wt@ sb @ swap strbuf_append_int 32 strbuf_append_char drop end
            sb @ kids @ da_len strbuf_append_int
            n @ Node.kind@ NK_ROWS == if " ses-rows\n" else " ses-cols\n" end strbuf_append drop
            kids @ da_len upto
                with i in
                    i @ if sb @ "ses-next\n" strbuf_append drop end
                    sb @ kids @ i @ da_get ses-emit drop
                end
            end
            kids @ da_free
            sb @ "ses-done\n" strbuf_append
        end
    end
end

#ses-path [*, addr | len] -> [*, addr | len]
# A file's path as a session has it: from the working directory when it
# is under it, else absolute (a new string).
word ses-path
    path_abs getcwd
    with a n ca cn in
        n @ cn @ > if a @ n @ ca @ cn @ starts_with? a @ cn @ + c@ 47 == and else 0 end
        ca @ cn @ str_free
        if a @ cn @ + 1 + n @ cn @ - 1 - str_copy a @ n @ str_free ret end
        a @ n @
    end
end

#ses-text [*] -> [*, addr | len]
# The session as a script (a new string).
word ses-text
    1024 strbuf_new
    "# lev's session: lev -S FILE, or :source FILE\nses-start\n" strbuf_append
    g_bufs @ da_len upto
        g_bufs @ swap da_get
        with b in
            b @ git-file? if
                b @ Buf.tb@ tb_path ses-path
                with pa pn in
                    pa @ pn @ l2-string " ses-buffer\n" strbuf_append
                    # (its folds)
                    b @ Buf.folds@ if
                        b @ Buf.folds@ da_len upto
                            b @ Buf.folds@ swap da_get
                            with f in
                                pa @ pn @ l2-string 32 strbuf_append_char
                                b @ f @ fold-lines
                                with f1 f2 in f1 @ strbuf_append_int 32 strbuf_append_char f2 @ strbuf_append_int 32 strbuf_append_char end
                                f @ Fold.closed@ strbuf_append_int " ses-fold\n" strbuf_append
                            end
                        end
                    end
                    pa @ pn @ str_free
                end
            end
        end
    end
    tabs? if tab-save end
    # (tab pages of no file's window left out; the current one's number
    # among those made)
    0 0
    with made cur in
        tabs? if g_tabs @ da_len else 1 end upto
            with i in
                tabs? if g_tabs @ i @ da_get dup Tab.root@ swap Tab.win@ else g_root @ g_win @ end
                with r w in
                    r @ ses-win? made @ 0 == or if
                        tabs? if i @ g_tab @ == if cur made @ ! end end
                        made @ if "ses-tab\n" strbuf_append end
                        made made @ 1 + !
                        r @ ses-emit
                        8 da_new r @ leaf-wins
                        with l in
                            # (its place among the windows made)
                            0 l @ da_len upto l @ swap da_get dup w @ == if drop break end git-file? if 1 + end end
                            w @ git-file? not if drop 0 end
                            strbuf_append_int " ses-focus\n" strbuf_append l @ da_free
                        end
                    end
                end
            end
        end
        made @ 1 > if cur @ strbuf_append_int " tab-go\n" strbuf_append end
    end
    "\"set ts=" strbuf_append g_tabstop @ strbuf_append_int " sw=" strbuf_append g_sw @ strbuf_append_int
    g_expand @ if " et" else " noet" end strbuf_append
    g_number @ if " nu" else " nonu" end strbuf_append
    g_autoindent @ if " ai" else " noai" end strbuf_append
    g_hls @ if " hls" else " nohls" end strbuf_append
    g_incsearch @ if " is" else " nois" end strbuf_append
    g_git @ if " git" else " nogit" end strbuf_append
    g_mouse @ if " mouse" else " nomouse" end strbuf_append
    "\" ex-run\n" strbuf_append
    strbuf_detach
end

#ex-mksession [*] -> [*]
# :mksession [FILE]: the session written to the file (Session.sl by
# default; one already there only with !).
word ex-mksession
    ex-arg dup 0 == if 2drop "Session.sl" end str_copy
    with fa fn in
        fa @ fn @ exists? g_bang @ not and if
            "mksession: " fa @ fn @ str_cat " is there (add ! to write over it)" str_cat say-err-str
            fa @ fn @ str_free ret
        end
        ses-text
        with ta tn in
            fa @ fn @ ta @ tn @ file_write 0 < if
                "mksession: cannot write " fa @ fn @ str_cat say-err-str
            else
                "session written to " fa @ fn @ str_cat say-str
            end
            ta @ tn @ str_free
        end
        fa @ fn @ str_free
    end
end

#load-session [*] -> [*]
# -S's session, after the init script.
word load-session
    g_session @ 0 == if ret end
    g_session @ g_session_n @ source drop
end

# ---------------------------------------------------------------------------
#  The mouse: a click puts the cursor there (and makes its window the
#  current one), a drag selects, or moves a status line or a separator,
#  the wheel scrolls the window under it
# ---------------------------------------------------------------------------

#mouse-key? [* | key] -> [* | flag]
word mouse-key?
    tui_key_base
    with k in
        k @ TUI_KEY_CLICK == k @ TUI_KEY_WHEEL_UP == or k @ TUI_KEY_WHEEL_DOWN == or
        k @ TUI_KEY_DRAG == or k @ TUI_KEY_RELEASE == or
        k @ TUI_KEY_RCLICK == or k @ TUI_KEY_MCLICK == or
    end
end

#win-under [*, row | col] -> [*, win | part]
# The window at the cell and what of it: 1 its text, 2 its status line, 3
# the separator at its right; 0 0 for none.
word win-under
    with r c in
        g_wins @ da_len upto
            g_wins @ swap da_get
            with w in
                r @ w @ Win.row@ >= c @ w @ Win.col@ >= and if
                    r @ w @ Win.row@ w @ Win.h@ + < c @ w @ Win.col@ w @ Win.w@ + < and if w @ 1 ret end
                    r @ w @ Win.row@ w @ Win.h@ + == c @ w @ Win.col@ w @ Win.w@ + < and if w @ 2 ret end
                    c @ w @ Win.col@ w @ Win.w@ + == r @ w @ Win.row@ w @ Win.h@ + <= and if w @ 3 ret end
                end
            end
        end
        0 0
    end
end

#mouse-pos [*, row | col] -> [* | pos]
# Where in the current window's text the cell is (the window's text area:
# rows past the end on the last line, columns past a line's end at it).
word mouse-pos
    with r c in
        cbuf g_win @ Win.top@ disp-start
        r @ g_win @ Win.row@ - 0 max upto drop dup nlines 1 - < if cbuf swap disp-next else end end
        nlines 1 - min
        c @ g_win @ Win.col@ - g_win @ gutter - 0 max g_win @ Win.left@ +
        goto-col
    end
end

#mouse-click [*] -> [*]
# A left click: its window made the current one; in its text the cursor
# there (visual mode ended), on its status line or separator a drag that
# resizes it.
word mouse-click
    tui_mouse_row tui_mouse_col
    with r c in
        r @ c @ win-under
        with w part in
            w @ 0 == if ret end
            g_mdrag part @ ! g_mdrag_win w @ !
            part @ 1 != if ret end
            w @ g_win @ != g_bi @ or if mouse-leave-modes end
            cmp-end
            g_win w @ !
            cbuf term? if ret end
            visual? if visual-end end
            r @ c @ mouse-pos cpos!
            g_mode @ M_NORMAL == if clamp-normal end
            set-want
            g_count 0 ! reset-op
        end
    end
end

#mouse-drag [*] -> [*]
# The mouse moved with the button down: what the click started goes on.
word mouse-drag
    tui_mouse_row tui_mouse_col
    with r c in
        g_mdrag @ 0 == if ret end
        g_mdrag_win @ g_wins @ over da_find 0 < if drop g_mdrag 0 ! ret end
        with w in
            g_mdrag @ 2 == if
                g_win @ g_win w @ ! NK_ROWS r @ w @ Win.row@ - 1 max win-resize g_win swap !
                ret
            end
            g_mdrag @ 3 == if
                g_win @ g_win w @ ! NK_COLS c @ w @ Win.col@ - 1 max win-resize g_win swap !
                ret
            end
            w @ g_win @ != if ret end
            cbuf term? if ret end
            # (in the text: a selection from the click, as v makes one)
            visual? not g_mode @ M_NORMAL == and if M_VISUAL c-visual end
            r @ w @ Win.row@ max w @ Win.row@ w @ Win.h@ + 1 - min c @ mouse-pos cpos!
            set-want
        end
    end
end

#mouse-wheel [* | lines] -> [*]
# The window under the mouse scrolled (down for more than 0), its cursor
# kept on a line it shows.
word mouse-wheel
    tui_mouse_row tui_mouse_col win-under drop
    with d w in
        w @ 0 == if ret end
        g_win @ g_win w @ !
        with saved in
            d @ 0 > if
                cbuf g_win @ Win.top@ disp-start d @ upto drop dup nlines 1 - < if cbuf swap disp-next end end
            else
                cbuf g_win @ Win.top@ 0 d @ - disp-back
            end
            nlines 1 - min 0 max
            g_win @ swap Win.top!
            # (the cursor onto the lines shown)
            cline g_win @ Win.top@ < if g_win @ Win.top@ first-nonblank cpos! end
            cbuf g_win @ Win.top@ cline disp-rows g_win @ Win.h@ > if
                cbuf g_win @ Win.top@ disp-start g_win @ Win.h@ 1 - upto drop cbuf swap disp-next end
                nlines 1 - min first-nonblank cpos!
            end
            g_mode @ M_NORMAL == if clamp-normal end
            g_win saved @ !
        end
    end
end

#mouse-leave-modes [*] -> [*]
# The window or tab page about to change under the mouse: insert mode (a
# block insert, a completion) and visual mode ended as Esc ends them.
word mouse-leave-modes
    g_mode @ M_INSERT == if g_rec TUI_KEY_ESC push TUI_KEY_ESC insert-key end
    visual? if visual-end end
end

#mouse-event [* | key] -> [*]
# A mouse key, in any mode.
word mouse-event
    with k in
        g_mouse @ not if ret end
        # (the command line being typed: the mouse waits; a completion ends)
        g_mode @ M_CMD == if ret end
        cmp-end
        # (where the windows are now)
        layout-all
        # (Ctrl- or Alt-click in the window's text: a cursor there, or not)
        k @ tui_key_base TUI_KEY_CLICK == k @ TUI_MOD_CTRL TUI_MOD_ALT bor band 0 != and if
            tui_mouse_row tui_mouse_col win-under
            with w part in
                w @ g_win @ == part @ 1 == and cbuf term? not and if tui_mouse_row tui_mouse_col mouse-pos mc-toggle-at end
            end
            ret
        end
        k @ TUI_KEY_CLICK == tabs? and tui_mouse_row 0 == and if
            tui_mouse_col tab-at-col dup 0 >= if mouse-leave-modes tab-go else drop end ret
        end
        k @ TUI_KEY_CLICK == if mouse-click ret end
        k @ TUI_KEY_DRAG == if mouse-drag ret end
        k @ TUI_KEY_RELEASE == if g_mdrag 0 ! ret end
        k @ TUI_KEY_WHEEL_UP == if -3 mouse-wheel ret end
        k @ TUI_KEY_WHEEL_DOWN == if 3 mouse-wheel ret end
    end
end

# ---------------------------------------------------------------------------
#  Tab pages: each its own windows (:tabnew, gt gT, :tabclose ...), a
#  line of their names at the top while there is more than one
# ---------------------------------------------------------------------------

#tabs? [*] -> [* | flag]
# Whether there is more than one tab page (and so the tab line).
word tabs? g_tabs @ da_len 1 > end

#tab-save [*] -> [*]
# The current tab page's windows kept in its record.
word tab-save
    g_tabs @ da_len 0 == if Tab.size halloc g_tabs @ swap da_push g_tabs swap ! g_tab 0 ! end
    g_tabs @ g_tab @ da_get
    with t in t @ g_root @ Tab.root! t @ g_wins @ Tab.wins! t @ g_win @ Tab.win! end
end

#tab-load [* | i] -> [*]
# Tab page i's windows made the editor's.
word tab-load
    with i in
        g_tabs @ i @ da_get
        with t in g_root t @ Tab.root@ ! g_wins t @ Tab.wins@ ! g_win t @ Tab.win@ ! end
        g_tab i @ !
    end
end

#tab-go [* | i] -> [*]
# To tab page i (round: past the last the first).
word tab-go
    with i in
        tabs? not if ret end
        visual? if visual-end end
        g_mdrag 0 !
        tab-save
        i @ g_tabs @ da_len % dup 0 < if g_tabs @ da_len + end tab-load
    end
end

#ex-tabnew [*] -> [*]
# :tabnew [FILE]: a tab page after the current one, one window on the file
# (on a new empty buffer without one).
word ex-tabnew
    ex-arg nip 0 > if ex-arg buf-open else "" tb_from buf-new end
    tab-new
end

#tab-new [* | buf] -> [*]
# A tab page after the current one, one window on the buffer.
word tab-new
    visual? if visual-end end
    with b in
        tab-save
        Tab.size halloc
        with t in
            g_tabs @ g_tab @ 1 + t @ da_insert g_tabs swap !
            g_wins 8 da_new !
            b @ win-new
            with w in NK_WIN w @ node-new g_root swap ! g_win w @ ! end
            g_tab g_tab @ 1 + !
            tab-save
        end
        g_win @ buf-shown
    end
end

#wins-free [*, wins | root] -> [*]
# A tab page's windows and layout freed.
word wins-free
    with ws r in
        ws @ da_len upto
            ws @ swap da_get
            with w in w @ win-forget w @ Win.buf@ Buf.tb@ w @ Win.cur@ tb_mark_free w @ hfree end
        end
        ws @ da_free
        r @ node-free
    end
end

#node-free [* | node] -> [*]
word node-free
    with n in
        n @ Node.kids@ da_len upto n @ Node.kids@ swap da_get node-free end
        n @ Node.kids@ da_free n @ hfree
    end
end

#tab-close [* | i] -> [*]
# Tab page i closed (not the last one), its windows with it.
word tab-close
    with i in
        tabs? not if "the last tab page" say-err ret end
        tab-save
        g_tabs @ i @ da_get
        with t in
            t @ Tab.wins@ t @ Tab.root@ wins-free
            g_tabs @ i @ da_remove 2drop t @ hfree
        end
        # (the current one again; when it was the one closed, the one before
        # it, or the first)
        g_tab @ i @ > if g_tab g_tab @ 1 - ! end
        g_tab @ i @ == if g_tab i @ 1 - 0 max ! end
        g_tab @ tab-load
        g_tabs @ da_len 1 == if g_tabs @ 0 da_get hfree g_tabs @ da_clear drop g_tab 0 ! end
    end
end

#ex-tabclose [*] -> [*]
# :tabclose [N]: the current tab page closed, or tab page N.
word ex-tabclose
    ex-arg nip 0 == if g_tab @ tab-close ret end
    count-arg
    with n in
        tabs? not n @ 1 < or n @ g_tabs @ da_len > or if "no such tab page" say-err ret end
        n @ 1 - tab-close
    end
end

#ex-tabonly [*] -> [*]
# :tabonly: the other tab pages closed.
word ex-tabonly
    while tabs? do
        g_tab @ 0 == if 1 else 0 end tab-close
    end
end

#all-wins [*] -> [* | list]
# Every window of every tab page (a dyn_arr kept until the next call).
word all-wins
    g_allw @ da_clear drop
    tabs? if tab-save end
    tabs? if
        g_tabs @ da_len upto
            g_tabs @ swap da_get Tab.wins@
            with ws in ws @ da_len upto ws @ swap da_get g_allw @ swap da_push g_allw swap ! end end
        end
    else
        g_wins @ da_len upto g_wins @ swap da_get g_allw @ swap da_push g_allw swap ! end
    end
    g_allw @
end

#tab-name [* | i] -> [*, addr | len]
# Tab page i's label: its number, its current window's file (its name)
# and + when that buffer has changes (a new string).
word tab-name
    with i in
        g_tabs @ i @ da_get Tab.win@ Win.buf@
        with b in
            32 strbuf_new i @ 1 + strbuf_append_int 32 strbuf_append_char
            b @ buf-name path_base strbuf_append
            b @ Buf.tb@ tb_modified? if " +" strbuf_append end
            strbuf_detach
        end
    end
end

#draw-tabline [* | cols] -> [*]
# The tab line, on the screen's first row: where each label ends kept for
# the mouse.
word draw-tabline
    with cols in
        tab-save
        g_scr @ 0 0 1 cols @ 32 TUI_REVERSE tui_fill
        strlist_new
        g_tabs @ da_len upto tab-name strlist_push end
        with names in
            g_scr @ 0 0 names @ g_tab @ TUI_REVERSE TUI_BOLD tui_tabs drop
            names @ strlist_len upto names @ swap strlist_get str_free end
            names @ strlist_free
        end
    end
end

#tab-at-col [* | col] -> [* | i]
# The tab page whose label the tab line has at the column (-1 for none).
word tab-at-col
    tab-save
    g_tab_ends @ da_clear drop
    0
    g_tabs @ da_len upto
        tab-name 2dup tui_width -rot str_free 3 + + dup g_tab_ends @ swap da_push g_tab_ends swap !
    end
    drop
    with c in
        g_tab_ends @ da_len upto
            with i in g_tab_ends @ i @ da_get c @ > if i @ ret end end
        end
        -1
    end
end

#ex-tabs [*] -> [*]
# :tabs: the tab pages and their windows' files, over the windows.
word ex-tabs
    tabs? if tab-save end
    256 strbuf_new
    tabs? not if "Tab page 1\n" strbuf_append g_wins @ tab-files else
        g_tabs @ da_len upto
            with i in
                "Tab page " strbuf_append i @ 1 + strbuf_append_int i @ g_tab @ == if " (current)" strbuf_append end
                10 strbuf_append_char
                g_tabs @ i @ da_get Tab.wins@ tab-files
            end
        end
    end
    strbuf_detach 2dup popup str_free
end

#tab-files [*, sb | wins] -> [* | sb]
word tab-files
    with sb ws in
        ws @ da_len upto
            ws @ swap da_get Win.buf@ buf-name
            with a n in sb @ "    " strbuf_append a @ n @ strbuf_append 10 strbuf_append_char drop end
        end
        sb @
    end
end

# ---------------------------------------------------------------------------
#  Cursors: more than one, each with its own place, selection, column and
#  unnamed register; a command typed at the main one runs again at each
#  of the others (one change for u)
# ---------------------------------------------------------------------------

#mc? [*] -> [* | flag]
# Whether there are cursors besides the main one.
word mc? g_mc @ da_len 0 > end

#mc-rec-free [* | rec] -> [*]
word mc-rec-free
    with c in
        g_mc_buf @ Buf.tb@ c @ Mc.pos@ tb_mark_free
        c @ Mc.anchor@ if g_mc_buf @ Buf.tb@ c @ Mc.anchor@ tb_mark_free end
        c @ Mc.reg@ if c @ Mc.reg@ strbuf_free end
        c @ hfree
    end
end

#mc-gone [*] -> [*]
# The last of the other cursors gone: their group closed (in insert mode
# the insert goes on as a change of its own).
word mc-gone
    g_mc_buf 0 ! g_mc_win 0 !
    g_mc_grp @ if
        g_mc_grp @ tb_group_end g_mc_grp 0 !
        g_mode @ M_INSERT == g_replay @ 0 == and g_mc_play @ 0 == and if ctb dup tb_group_begin g_group_tb swap ! end
    end
end

#mc-clear [*] -> [*]
# The other cursors gone (the main one stays).
word mc-clear
    g_mc @ da_len upto g_mc @ swap da_get mc-rec-free end
    g_mc @ da_clear drop
    mc-gone
    g_mc_gen g_mc_gen @ 1 + !
end

#mc-check [*] -> [*]
# The other cursors gone when the window or its buffer is not theirs.
word mc-check
    mc? not if ret end
    g_win @ g_mc_win @ != cbuf g_mc_buf @ != or if mc-clear end
end

#mc-push [*] -> [*]
# The main cursor kept as one of the others (its selection's other end
# with it: visual mode gets another for the main one when it needs one).
word mc-push
    mc? not if g_mc_win g_win @ ! g_mc_buf cbuf ! end
    Mc.size halloc
    with c in
        c @ ctb cpos 0 tb_mark_new Mc.pos!
        c @ g_vanchor @ Mc.anchor! g_vanchor 0 !
        c @ g_win @ Win.want@ Mc.want!
        c @ 0 Mc.reg! c @ 0 Mc.regl!
        g_mc @ c @ da_push g_mc swap !
    end
end

#mc-pop [*] -> [*]
# The last of the other cursors made the main one (the main one gone).
word mc-pop
    mc? not if ret end
    g_mc @ da_pop nip
    with c in
        c @ Mc.pos@ tb_mark_pos cpos!
        g_vanchor @ if ctb g_vanchor @ tb_mark_free end
        g_vanchor c @ Mc.anchor@ !
        g_vanchor @ 0 == visual? and if g_mode M_NORMAL ! end
        g_win @ c @ Mc.want@ Win.want!
        c @ 0 Mc.anchor! c @ mc-rec-free
    end
    mc? not if mc-gone end
end

#mc-merge [*] -> [*]
# Cursors at the same place made one (the main one kept).
word mc-merge
    mc? not if ret end
    g_mc @ da_len
    with i in
        while i @ 0 > do
            i i @ 1 - !
            g_mc @ i @ da_get Mc.pos@ tb_mark_pos
            with p in
                p @ cpos ==
                i @ upto g_mc @ swap da_get Mc.pos@ tb_mark_pos p @ == or end
                if g_mc @ i @ da_get mc-rec-free g_mc @ i @ da_remove 2drop end
            end
        end
    end
    mc? not if mc-gone end
end


#mc-global? [* | keys] -> [* | flag]
# Whether the command's keys are one the main cursor alone runs: a :
# command, a search typed (/ ?), undo and redo, macros, marks, folds,
# windows and tab pages, the help, K, gd, gr, the jumps.
word mc-global?
    with ks in
        0
        with i in
            # (past a count, a register, a count)
            ks @ i mc-skip-count
            i @ ks @ da_len < if ks @ i @ da_get 34 == else 0 end if i i @ 2 + ! end
            ks @ i mc-skip-count
            i @ ks @ da_len >= if 0 ret end
            ks @ i @ da_get
            with k in
                k @ 58 == k @ 47 == or k @ 63 == or k @ 117 == or k @ 18 == or if 1 ret end
                k @ 113 == k @ 64 == or k @ 23 == or k @ 122 == or k @ 90 == or if 1 ret end
                k @ 109 == k @ 75 == or k @ 15 == or k @ 9 == or k @ TUI_KEY_F1 == or if 1 ret end
                k @ 103 == i @ 1 + ks @ da_len < and if
                    ks @ i @ 1 + da_get
                    with k2 in
                        k2 @ 45 == k2 @ 43 == or k2 @ 116 == or k2 @ 84 == or k2 @ 100 == or k2 @ 114 == or
                    end
                    ret
                end
                0
            end
        end
    end
end

#mc-skip-count [*, keys | var] -> [*]
# The index in the variable moved past the count's digits there.
word mc-skip-count
    with ks v in
        while v @ @ ks @ da_len < if
            ks @ v @ @ da_get dup 49 >= over 57 <= and swap 48 == v @ @ 0 > and or
        else 0 end do v @ v @ @ 1 + ! end
    end
end


#mc-cmp-apply [*] -> [*]
# At another cursor: the word being typed there made the one the main
# cursor's completion chose.
word mc-cmp-apply
    cmp-prefix-start
    with st in
        ctb st @ cpos st @ - g_mc_word @ strbuf_str tb_replace
        st @ g_mc_word @ strbuf_len + cpos!
    end
end

#mc-cmp-take [*] -> [*]
# The main cursor's word (where its completion started to the cursor) the
# others' too.
word mc-cmp-take
    g_mc_word @ strbuf_reset g_cmp_start @ cpos g_cmp_start @ - slice
    with a n in a @ n @ strbuf_append drop a @ n @ str_free end
    0 M_INSERT mc-replay
end

#mc-cmp-key [* | key] -> [* | done]
# Insert mode's completion with other cursors: Ctrl-N, Ctrl-P at the main
# cursor alone; the word chosen (Ctrl-Y, or another key typed) at the
# others too; 0 when the key still has to go to each.
word mc-cmp-key
    with k in
        g_cmp @ 0 == k @ 14 == k @ 16 == or or if k @ handle-one 1 ret end
        k @ 25 == k @ 5 == or if k @ handle-one mc-cmp-take 1 ret end
        mc-cmp-take 0
    end
end

#mc-replay [*, keys | mode] -> [*]
# The command's keys run again at each of the other cursors, in the mode
# it started in, each with its own place, selection, column and unnamed
# register; the main cursor's put back after.
word mc-replay
    with ks m0 in
        ctb cpos 0 tb_mark_new g_vanchor @ g_win @ Win.want@ g_mode @
        g_regs @ 0 da_get strbuf_str str_copy g_reglines @ 0 da_get
        # (what the repeat of the main cursor's command keeps: as it was)
        g_rec @ da_clone g_incmd @ g_isdot @ g_changes_at @
        # (and what it ran in: a replay that leaves it, or that lets the
        # cursors go (a help link followed), stops there)
        ctb cbuf g_win @ g_mc_gen @ 0
        with mp ma mw mm ra rn rl rk ic id ca tb0 b0 w0 gen0 stop in
            g_mc_play 1 ! g_replay g_replay @ 1 + !
            g_mc @ da_len upto
                stop @ if drop continue end
                g_mc @ swap da_get
                with c in
                    c @ Mc.pos@ tb_mark_pos cpos!
                    g_vanchor c @ Mc.anchor@ !
                    g_win @ c @ Mc.want@ Win.want!
                    g_mode m0 @ !
                    # (visual mode without a selection here: one of its character)
                    g_vanchor @ 0 == visual? and if ctb cpos 0 tb_mark_new g_vanchor swap ! end
                    c @ Mc.reg@ if
                        g_regs @ 0 da_get strbuf_reset c @ Mc.reg@ strbuf_str strbuf_append drop
                        g_reglines @ c @ Mc.regl@ 0 da_set
                    end
                    reset-op
                    ks @ if ks @ da_len upto ks @ swap da_get handle-one end else mc-cmp-apply end
                    reset-op
                    g_mc_gen @ gen0 @ != if stop 1 ! continue end
                    ctb tb0 @ != g_win @ w0 @ != or if mc-clear stop 1 ! continue end
                    c @ Mc.pos@ cpos tb_mark_set
                    c @ g_vanchor @ Mc.anchor!
                    c @ g_win @ Win.want@ Mc.want!
                    c @ Mc.reg@ 0 == if c @ 32 strbuf_new Mc.reg! end
                    c @ Mc.reg@ strbuf_reset g_regs @ 0 da_get strbuf_str strbuf_append drop
                    c @ g_reglines @ 0 da_get Mc.regl!
                    g_regs @ 0 da_get strbuf_reset ra @ rn @ strbuf_append drop
                    g_reglines @ rl @ 0 da_set
                end
            end
            g_mc_play 0 ! g_replay g_replay @ 1 - !
            g_rec @ da_free g_rec rk @ ! g_incmd ic @ ! g_isdot id @ ! g_changes_at ca @ !
            g_regs @ 0 da_get strbuf_reset ra @ rn @ strbuf_append drop
            g_reglines @ rl @ 0 da_set
            # (the main cursor's place and selection again, when their text is)
            b0 @ Buf.tb@ tb0 @ == g_win @ w0 @ == and if
                mp @ tb_mark_pos cpos! tb0 @ mp @ tb_mark_free
                g_vanchor ma @ ! g_win @ mw @ Win.want! g_mode mm @ !
            else
                b0 @ Buf.tb@ tb0 @ == if tb0 @ mp @ tb_mark_free end
                g_vanchor 0 ! visual? if g_mode M_NORMAL ! end
            end
            # (a cursor's selection without its visual mode: let go)
            visual? not if
                g_mc @ da_len upto
                    g_mc @ swap da_get
                    with c in c @ Mc.anchor@ if ctb c @ Mc.anchor@ tb_mark_free c @ 0 Mc.anchor! end end
                end
            end
            ra @ rn @ str_free
        end
    end
end

#mc-group-begin [*] -> [*]
# One undo group for a command at every cursor.
word mc-group-begin
    g_mc_grp @ if ret end
    ctb dup tb_group_begin g_mc_grp swap !
end

#mc-group-end [*] -> [*]
word mc-group-end
    g_mc_grp @ 0 == if ret end
    g_mc_grp @ tb_group_end g_mc_grp 0 !
end

#mc-handle [* | key] -> [*]
# A key while there are other cursors: the main cursor gets it; once the
# command is complete (or has gone into insert mode; in insert mode each
# key) it runs at the others too.  Esc in normal mode with nothing typed
# lets them go.
word mc-handle
    with k in
        mc-check
        mc? not if k @ handle-one ret end
        # (a plain click: one cursor again, there; the wheel keeps them)
        k @ TUI_KEY_CLICK == if mc-clear end
        k @ mouse-key? g_pick @ or if k @ handle-one ret end
        k @ TUI_KEY_ESC == g_mode @ M_NORMAL == and idle? and if
            mc-clear "one cursor again" say ret
        end
        g_mode @ M_INSERT == if
            mc-group-begin
            g_cmp @ k @ 14 == k @ 16 == or or if k @ mc-cmp-key if ret end end
            g_mc_keys @ da_clear drop g_mc_keys @ k @ da_push g_mc_keys swap !
            k @ handle-one
            g_mc_keys @ M_INSERT mc-replay
            g_mode @ M_INSERT != if mc-group-end end
            mc-merge
            ret
        end
        idle? g_mode @ M_CMD != and
        if
            g_mc_keys @ da_clear drop g_mc_mode0 g_mode @ ! g_mc_skip 0 !
            mc-group-begin
        end
        g_mc_keys @ k @ da_push g_mc_keys swap !
        k @ handle-one
        mc-check
        idle? g_mode @ M_CMD != and g_mode @ M_INSERT == or if
            g_mc_skip @ not mc? and if
                g_mc_keys @ mc-global? not if g_mc_keys @ g_mc_mode0 @ mc-replay end
            end
            g_mode @ M_INSERT != if mc-group-end end
            g_mc_keys @ da_clear drop
            mc-merge
        end
    end
end

#mc-word-bounds [*] -> [*, start, end | found]
# The word at the cursor (in an L2 file a name: what is not a space; else
# letters, digits, _): where it starts and ends (not included).
word mc-word-bounds
    cline lstart cline lend cpos
    with ls le p in
        p @ le @ < if cbuf ctb p @ tb_byte name-byte-in? else 0 end not if 0 0 0 ret end
        p @ p @
        with s e in
            while s @ ls @ > if cbuf ctb s @ 1 - tb_byte name-byte-in? else 0 end do s s @ 1 - ! end
            while e @ le @ < if cbuf ctb e @ tb_byte name-byte-in? else 0 end do e e @ 1 + ! end
            s @ e @ 1
        end
    end
end

#mc-whole? [*, start | end] -> [* | flag]
# Whether the text between is a whole word (no word byte just before or
# after it).
word mc-whole?
    with s e in
        s @ 0 > if cbuf ctb s @ 1 - tb_byte name-byte-in? else 0 end if 0 ret end
        e @ tlen < if cbuf ctb e @ tb_byte name-byte-in? else 0 end if 0 ret end
        1
    end
end

#mc-taken? [* | pos] -> [* | flag]
# Whether a cursor (the main one, or another) or a selection starts there.
word mc-taken?
    with p in
        cpos p @ == g_vanchor @ if g_vanchor @ tb_mark_pos p @ == or end if 1 ret end
        g_mc @ da_len upto
            g_mc @ swap da_get
            with c in
                c @ Mc.pos@ tb_mark_pos p @ ==
                c @ Mc.anchor@ if c @ Mc.anchor@ tb_mark_pos p @ == or end
                if 1 ret end
            end
        end
        0
    end
end

#mc-find [* | from] -> [* | pos]
# The next place after from (round the end) where the cursors' text is
# (a whole word when it came from a word), not one a cursor is at; -1 for
# none.
word mc-find
    with from in
        g_mc_pat @ strbuf_len 0 == if -1 ret end
        ctb tb_text
        g_mc_pat @ strbuf_str
        with ta tn pa pn in
            -1
            2 upto
                with round in
                    round @ 0 == if from @ else 0 end
                    with at in
                        begin
                            at @ tn @ > if break end
                            ta @ at @ + tn @ at @ - pa @ pn @ index_of
                            dup 0 < if drop break end
                            at @ +
                            with s in
                                round @ 1 == s @ from @ >= and if break end
                                g_mc_whole @ if s @ s @ pn @ + mc-whole? else 1 end s @ mc-taken? not and if
                                    drop s @ ta @ tn @ str_free ret
                                end
                                at s @ 1 + !
                            end
                        again
                    end
                end
            end
            ta @ tn @ str_free
        end
    end
end

#mc-select [* | start] -> [*]
# The main cursor on the cursors' text at start, selected (visual mode).
word mc-select
    with s in
        g_vanchor @ if ctb g_vanchor @ tb_mark_free end
        ctb s @ 0 tb_mark_new g_vanchor swap !
        g_mode M_VISUAL !
        s @ g_mc_pat @ strbuf_len + prev-char s @ max cpos! set-want
    end
end


#mc-status [*] -> [*]
word mc-status
    g_mc @ da_len 1 + int>str " cursors (Ctrl-N the next, Ctrl-X skip it, Ctrl-P back; Esc, Esc: one again)" str_cat say-str
end

#c-mc-next [*] -> [*]
# Ctrl-N: in normal mode the word at the cursor selected (the first
# time), then each time another cursor on the next place with that text,
# selected too; in visual mode the selection's text the one looked for.
# In V or Ctrl-V's visual modes: a cursor on each of its lines.
word c-mc-next
    g_mc_skip 1 !
    mc-check
    g_mode @ M_VLINE == g_mode @ M_VBLOCK == or if mc-lines ret end
    g_mode @ M_VISUAL == if
        sel-range
        with s e in
            s @ e @ s @ - slice
            with ta tn in
                ta @ tn @ g_mc_pat @ strbuf_str streq not if
                    g_mc_pat @ strbuf_reset ta @ tn @ strbuf_append drop g_mc_whole 0 !
                end
                ta @ tn @ str_free
            end
            e @ mc-find
            with p in
                p @ 0 < if "no more places with it" say-err ret end
                mc-push p @ mc-select mc-status
            end
        end
        ret
    end
    mc? not if
        mc-word-bounds not if 2drop "no word at the cursor" say-err ret end
        with s e in
            s @ e @ s @ - slice with xa xn in g_mc_pat @ strbuf_reset xa @ xn @ strbuf_append drop xa @ xn @ str_free end
            g_mc_whole 1 !
            s @ mc-select
            "1 cursor (Ctrl-N: one on the next place with it)" say
        end
        ret
    end
    cpos 1 + mc-find
    with p in
        p @ 0 < if "no more places with it" say-err ret end
        mc-push p @ cpos! set-want mc-status
    end
end

#c-mc-skip [*] -> [*]
# Ctrl-X with other cursors: the main one to the next place instead (this
# one let go).
word c-mc-skip
    g_mc_skip 1 !
    g_mode @ M_VISUAL == if sel-range nip else cpos 1 + end mc-find
    with p in
        p @ 0 < if "no more places with it" say-err ret end
        g_mode @ M_VISUAL == if p @ mc-select else p @ cpos! set-want end
        mc-status
    end
end

#c-mc-back [*] -> [*]
# Ctrl-P with other cursors: the main one let go, the one before it the
# main one.
word c-mc-back
    g_mc_skip 1 !
    mc-pop
    mc? if mc-status else "one cursor again" say end
end

#mc-lines [*] -> [*]
# Visual mode by lines or a block: a cursor on each of its lines (at the
# block's left column, or the cursor's), the main one on the cursor's
# line; visual mode ends.
word mc-lines
    g_vanchor @ tb_mark_pos line-of cline
    g_mode @ M_VBLOCK == if blk-rect drop nip nip else g_win @ Win.want@ end
    with l1 l2 col in
        cline
        visual-end
        with lm in
            l1 @ l2 @ max 1 + l1 @ l2 @ min - upto
                l1 @ l2 @ min +
                with l in
                    l @ lm @ != if l @ col @ goto-col cpos! mc-push end
                end
            end
            lm @ col @ goto-col cpos!
        end
        g_win @ col @ Win.want!
    end
    mc-status
end

#c-mc-line [* | dir] -> [*]
# Ctrl-Down (1), Ctrl-Up (-1): another cursor on the line below, above
# (at the column kept), the main one there.
word c-mc-line
    with d in
        g_mc_skip 1 !
        mc-check
        visual? if visual-end end
        cline d @ +
        with l in
            l @ 0 < l @ nlines >= or if ret end
            mc-push
            l @ g_win @ Win.want@ goto-col cpos!
        end
        mc-status
    end
end

#mc-toggle-at [* | pos] -> [*]
# Ctrl- or Alt-click: a cursor there (the main one), or the one there let
# go.
word mc-toggle-at
    with p in
        mc-check
        visual? if visual-end end
        p @ cpos == if mc? if c-mc-back end ret end
        g_mc @ da_len upto
            with i in
                g_mc @ i @ da_get
                with c in
                    c @ Mc.pos@ tb_mark_pos p @ == if
                        c @ mc-rec-free g_mc @ i @ da_remove 2drop
                        mc? not if mc-gone end
                        mc? if mc-status else "one cursor again" say end
                        ret
                    end
                end
            end
        end
        mc-push p @ cpos! set-want mc-status
    end
end

#ex-mcall [*] -> [*]
# :mcall [RE]: a cursor at each match of the regex (without one: of the
# word at the cursor, or of what Ctrl-N looks for); the main one at the
# first from the cursor on.
word ex-mcall
    mc-check
    visual? if visual-end end
    ex-arg nip 0 == if
        g_mc_pat @ strbuf_len 0 == if
            mc-word-bounds not if 2drop "mcall: no word at the cursor" say-err ret end
            with s e in s @ e @ s @ - slice with xa xn in g_mc_pat @ strbuf_reset xa @ xn @ strbuf_append drop xa @ xn @ str_free end g_mc_whole 1 ! end
        end
        g_mc_pat @ strbuf_str regex_escape
        g_mc_whole @ if
            with ea en in
                "\\b" ea @ en @ str_cat ea @ en @ str_free
                with xa xn in xa @ xn @ "\\b" str_cat xa @ xn @ str_free end
            end
        end
    else
        # (a pattern as / takes it)
        ex-arg vre drop
    end
    with ra rn in
        ra @ rn @ REGEX_MULTILINE regex_compile
        ra @ rn @ str_free
    end
    with re in
        re @ 0 == if regex_error say-err ret end
        8 da_new 0
        with found at in
            begin
                ctb at @ re @ tb_regex_find
                with s e in
                    s @ 0 < if break end
                    found @ s @ da_push found swap !
                    at e @ s @ 1 + max !
                end
                at @ tlen > if break end
            again
            re @ regex_free
            found @ da_len 0 == if found @ da_free "mcall: no match" say-err ret end
            mc-clear
            # (the main one: the first match from the cursor on, else the first)
            -1
            found @ da_len upto
                with i in dup 0 < found @ i @ da_get cpos >= and if drop i @ end end
            end
            dup 0 < if drop 0 end
            with m in
                found @ da_len upto
                    with i in i @ m @ != if found @ i @ da_get cpos! mc-push end end
                end
                found @ m @ da_get cpos! set-want
            end
            found @ da_free
            mc? if mc-status end
        end
    end
end


#mc-draw-prep [*] -> [*]
# The current window's other cursors, sorted, and their selections, for
# draw-line.
word mc-draw-prep
    g_mc_dpos @ da_clear drop g_mc_dsel @ da_clear drop
    g_mc_draw 0 !
    mc? not if ret end
    g_win @ g_mc_win @ != if ret end
    g_mc_draw 1 !
    g_mc @ da_len upto
        g_mc @ swap da_get
        with c in
            c @ Mc.pos@ tb_mark_pos
            with p in
                g_mc_dpos @ p @ da_push g_mc_dpos swap !
                c @ Mc.anchor@ visual? and if
                    c @ Mc.anchor@ tb_mark_pos
                    with a in
                        g_mode @ M_VLINE == if a @ p @ range-lines else a @ p @ min a @ p @ max next-char end
                        with s e in g_mc_dsel @ s @ da_push e @ da_push g_mc_dsel swap ! end
                    end
                end
            end
        end
    end
    g_mc_dpos @ da_sort drop
end

#sorted-has? [*, arr | x] -> [* | flag]
# Whether the sorted dyn_arr has the value (a binary search).
word sorted-has?
    with a x in
        0 a @ da_len
        with lo hi in
            while lo @ hi @ < do
                lo @ hi @ + 2 /
                with m in a @ m @ da_get x @ < if lo m @ 1 + ! else hi m @ ! end end
            end
            lo @ a @ da_len < if a @ lo @ da_get x @ == else 0 end
        end
    end
end


#mc-cell [*, attr | pos] -> [* | attr]
# A cell's attribute with the other cursors: one of them black on cyan,
# their selections reversed.
word mc-cell
    g_mc_draw @ 0 == if drop ret end
    with at p in
        g_mc_dpos @ p @ sorted-has? if at @ TUI_BLACK tui_fg TUI_CYAN tui_bg ret end
        g_mc_dsel @ da_len 2 / upto
            2 *
            with i in
                g_mc_dsel @ i @ da_get p @ <= g_mc_dsel @ i @ 1 + da_get p @ > and if at @ TUI_REVERSE bor ret end
            end
        end
        at @
    end
end

# ---------------------------------------------------------------------------
#  Highlighting L2
# ---------------------------------------------------------------------------

#keyword? [*, addr | len] -> [* | flag]
# One of the language's words that shape code.
word keyword?
    with a n in
        n @ 0 == n @ 9 > or if 0 ret end
        g_keywords @ 0 == if
            64 smap_new
            "word end if else elif while do for with in begin again ret break continue import const global struct field macro inline :asm try catch finally upto range q( ) priority extern cstruct test until repeat"
            split_ws
            with sl in
                sl @ strlist_len upto sl @ swap strlist_get 1 smap_set end
                sl @ strlist_free
            end
            g_keywords swap !
        end
        g_keywords @ a @ n @ smap_has? nip
    end
end

#definer? [*, addr | len] -> [* | flag]
# A word followed by the name it defines.
word definer?
    with a n in
        a @ n @ "word" streq a @ n @ "macro" streq or a @ n @ "const" streq or
        a @ n @ "global" streq or a @ n @ "struct" streq or a @ n @ "field" streq or
        a @ n @ "inline" streq or a @ n @ "sized_global" streq or
    end
end

#number? [*, addr | len] -> [* | flag]
word number?
    with a n in
        n @ 0 == if 0 ret end
        a @ c@ 39 == n @ 3 >= and if 1 ret end
        a @ n @ parse_int nip if 1 ret end
        a @ c@ 45 == n @ 1 > and if a @ 1 + c@ else a @ c@ end
        dup 48 >= swap 57 <= and
    end
end

#hl-set [*, from, to | class] -> [*]
# The bytes' class in g_hl.
word hl-set
    with f t c in
        f @ t @ < if g_hl @ strbuf_data f @ + t @ f @ - c @ memset end
    end
end

#hl-line [*, addr, len | state] -> [* | state]
# Classes the line's bytes into g_hl (its length set): the state is 1
# when the line starts inside a string, and the result the state the next
# line starts in.
word hl-line
    0 0
    with a n st i prev in
        g_hl @ strbuf_reset n @ 0 strbuf_pad_to drop
        st @ if
            begin
                i @ n @ >= if 0 n @ HL_STRING hl-set 1 ret end
                a @ i @ + c@ 92 == if i i @ 2 + ! continue end
                a @ i @ + c@ 34 == if break end
                i i @ 1 + !
            again
            i i @ 1 + !
            0 i @ HL_STRING hl-set
        end
        begin
            while i @ n @ < if a @ i @ + c@ dup 32 == swap 9 == or else 0 end do i i @ 1 + ! end
            i @ n @ >= if break end
            i @
            with t in
                a @ t @ + c@ 35 == if
                    t @ 0 == n @ 2 > and if a @ n @ " [" contains? else 0 end
                    if HL_EFFECT else HL_COMMENT end
                    t @ n @ rot hl-set
                    0 ret
                end
                a @ t @ + c@ 34 == if
                    i i @ 1 + !
                    begin
                        i @ n @ >= if t @ n @ HL_STRING hl-set 1 ret end
                        a @ i @ + c@ 92 == if i i @ 2 + ! continue end
                        a @ i @ + c@ 34 == if break end
                        i i @ 1 + !
                    again
                    i i @ 1 + !
                    t @ i @ n @ min HL_STRING hl-set
                    prev 0 !
                    continue
                end
                while i @ n @ < if a @ i @ + c@ dup 32 != swap 9 != and else 0 end do i i @ 1 + ! end
                a @ t @ + i @ t @ -
                with ta tn in
                    prev @ if t @ i @ HL_NAME hl-set prev 0 ! continue end
                    ta @ tn @ definer? if t @ i @ HL_KEYWORD hl-set prev 1 ! continue end
                    ta @ tn @ keyword? if t @ i @ HL_KEYWORD hl-set continue end
                    ta @ tn @ number? if t @ i @ HL_NUMBER hl-set end
                end
            end
        again
        0
    end
end

#hl-next-state [*, addr, len | state] -> [* | state]
# The state the next line starts in, as hl-line gives it, without classing
# the bytes (a string open at the line's end: 1).
word hl-next-state
    0
    with a n st i in
        st @ if
            while i @ n @ < if a @ i @ + c@ 34 != else 0 end do
                a @ i @ + c@ 92 == if i i @ 2 + ! else i i @ 1 + ! end
            end
            i @ n @ >= if 1 ret end
            i i @ 1 + !
        end
        while i @ n @ < do
            a @ i @ + c@
            with c in
                c @ 32 == c @ 9 == or if
                    i i @ 1 + !
                else
                    c @ 35 == if 0 ret end
                    c @ 34 == if
                        i i @ 1 + !
                        while i @ n @ < if a @ i @ + c@ 34 != else 0 end do
                            a @ i @ + c@ 92 == if i i @ 2 + ! else i i @ 1 + ! end
                        end
                        i @ n @ >= if 1 ret end
                        i i @ 1 + !
                    else
                        while i @ n @ < if a @ i @ + c@ dup 32 != swap 9 != and else 0 end do i i @ 1 + ! end
                    end
                end
            end
        end
        0
    end
end

#hl-attr [* | class] -> [* | attr]
word hl-attr
    with c in
        c @ HL_COMMENT == if TUI_BRIGHT TUI_BLACK + tui_color ret end
        c @ HL_STRING == if TUI_GREEN tui_color ret end
        c @ HL_NUMBER == if TUI_MAGENTA tui_color ret end
        c @ HL_KEYWORD == if TUI_YELLOW tui_color ret end
        c @ HL_NAME == if TUI_BLUE TUI_BRIGHT + tui_color TUI_BOLD bor ret end
        c @ HL_EFFECT == if TUI_CYAN tui_color ret end
        c @ HL_MACRO == if TUI_MAGENTA TUI_BRIGHT + tui_color ret end
        c @ HL_CT == if TUI_RED TUI_BRIGHT + tui_color ret end
        c @ HL_ASM == if TUI_GREEN TUI_BRIGHT + tui_color ret end
        c @ HL_LOCAL == if TUI_CYAN TUI_BRIGHT + tui_color TUI_ITALIC bor ret end
        0
    end
end

#l2-file? [* | buf] -> [* | flag]
word l2-file? Buf.tb@ tb_path ".sl" ends_with? end

#hl-touch [*, buf | pos] -> [*]
# A change at pos: what the highlighting knows after its line is forgotten
# (at the next draw).
word hl-touch
    with b p in
        b @ Buf.hl_dirty@ dup 0 == swap p @ 1 + > or if b @ p @ 1 + Buf.hl_dirty! end
    end
end

#hl-sync [* | buf] -> [*]
# The states known for lines after the first change forgotten.
word hl-sync
    with b in
        b @ Buf.hl_dirty@ 0 == if ret end
        b @ Buf.tb@ dup b @ Buf.hl_dirty@ 1 - over tb_len min tb_line_of
        with tb c in
            b @ Buf.hl_marks@ dup if
                while dup da_len 1 > if dup da_len 1 - 256 * c @ > else 0 end do da_pop drop end
                b @ swap Buf.hl_marks!
            else
                drop
            end
            b @ Buf.hl_line@ c @ > if b @ -1 Buf.hl_line! end
        end
        b @ 0 Buf.hl_dirty!
    end
end

#hl-state-at [* | line] -> [* | state]
# Whether the line starts inside a string: from the nearest line before it
# whose state is known (the line asked for last, every 256th line), the
# lines between highlighted.
word hl-state-at
    cbuf
    with l b in
        b @ hl-sync
        b @ Buf.hl_marks@ 0 == if b @ 16 da_new 0 da_push Buf.hl_marks! end
        b @ Buf.hl_marks@ dup da_len 1 - l @ 256 / min
        with ms k in
            k @ 256 * ms @ k @ da_get
        end
        with from st in
            b @ Buf.hl_line@ from @ > b @ Buf.hl_line@ l @ <= and if
                from b @ Buf.hl_line@ ! st b @ Buf.hl_state@ !
            end
            from @
            while dup l @ < do
                with i in
                    i @ ltext
                    with a n in a @ n @ st @ hl-next-state st swap ! a @ n @ str_free end
                    i @ 1 +
                    dup 256 % 0 == over 256 / b @ Buf.hl_marks@ da_len == and if
                        b @ Buf.hl_marks@ st @ da_push b @ swap Buf.hl_marks!
                    end
                end
            end
            drop
            b @ l @ Buf.hl_line! b @ st @ Buf.hl_state!
            st @
        end
    end
end

# ---------------------------------------------------------------------------
#  Drawing
# ---------------------------------------------------------------------------

#digits [* | n] -> [* | k]
word digits 1 swap while dup 9 > do 10 / swap 1 + swap end drop end

#gutter [* | win] -> [* | cols]
# The columns of the line numbers (0 without them).
word gutter
    g_number @ not if drop 0 ret end
    # (a terminal's window: the program's columns, none for numbers; the
    # help's and a directory's listing's: none either)
    Win.buf@ dup dup term? swap help? or over dir? or if drop 0 ret end
    # (a column for git's signs, when the file is in git's index)
    git-signs 0 != if 1 else 0 end
    nlines digits 1 + 3 max +
end

#scroll-to-cursor [*] -> [*]
# The window's top line and first column moved so that the cursor shows.
word scroll-to-cursor
    g_mode @ M_INSERT == if cbuf cline folds-open-at end
    g_win @ cline cur-col
    with w l c in
        w @ cbuf w @ Win.top@ disp-start Win.top!
        l @ w @ Win.top@ < if w @ cbuf l @ disp-start Win.top! end
        cbuf w @ Win.top@ l @ disp-rows w @ Win.h@ > if w @ cbuf l @ w @ Win.h@ 1 - disp-back Win.top! end
        w @ Win.w@ w @ gutter - 1 max
        with tw in
            # (the cursor's character all in view: a wide one's two columns)
            cpos tlen < if cline ltext cpos cline lstart - cur-cluster-width else 1 end
            with cw in
                c @ w @ Win.left@ < if w @ c @ Win.left! end
                c @ cw @ + w @ Win.left@ tw @ + > if w @ c @ cw @ + tw @ - Win.left! end
            end
        end
    end
end

#sel-range [*] -> [*, start | end]
# Visual mode's selection (positions, end not included), -1 -1 outside.
word sel-range
    g_mode @ M_VISUAL == g_mode @ M_VLINE == or not if -1 -1 ret end
    g_vanchor @ tb_mark_pos cpos
    g_mode @ M_VLINE == if range-lines ret end
    2dup min -rot max next-char
end

#term-row [*, buf | line] -> [* | row]
# The row of a terminal's screen the line of its buffer shows (-1: none;
# the line went off the screen, or the buffer is no terminal's).
word term-row
    with b l in
        b @ term? not if -1 ret end
        b @ Buf.term@
        with t in
            l @ b @ Buf.tb@ t @ Term.hist@ tb_line_of -
            dup 0 < over t @ Term.vt@ vt_rows >= or if drop -1 end
        end
    end
end

#vt-attr [* | vt_attr] -> [* | attr]
# A vt.sl attribute as tui.sl's: the colours and bold, dim, italic,
# underline and reverse.
word vt-attr
    dup 0x1ff band 8 shl over 9 shr 0x1ff band 17 shl bor swap 18 shr 31 band bor
end

#cmd-pattern [*, addr | len] -> [*, addr | len]
# The pattern of a command line being typed that is :s/PAT or :g/PAT (its
# range before), as far as it is typed; "" for another.
word cmd-pattern
    0 with a n i in
        # (the range: N . $ % 'x , ; + - and spaces)
        while i @ n @ < if a @ i @ + c@ "0123456789.$%,;+- " rot index_of_byte 0 >= a @ i @ + c@ 39 == or else 0 end do
            a @ i @ + c@ 39 == if i i @ 2 + ! else i i @ 1 + ! end
        end
        i @ n @ min
        while i @ n @ < if a @ i @ + c@ dup 97 >= swap 122 <= and else 0 end do i i @ 1 + ! end
        with ns in
            a @ ns @ + i @ ns @ -
            with na nn in
                na @ nn @ sub-name? na @ nn @ "g" streq or na @ nn @ "global" streq or
                na @ nn @ "v" streq or na @ nn @ "vglobal" streq or
                not if "" ret end
            end
        end
        i @ n @ < if a @ i @ + c@ sub-delim? else 0 end not if "" ret end
        a @ i @ + c@ i @ 1 +
        with d j in
            j @
            while dup n @ < if a @ over + c@ d @ != else 0 end do
                a @ over + c@ 92 == if 2 + else 1 + end
            end
            n @ min
            a @ j @ + swap j @ -
        end
    end
end

#hl-pattern [*] -> [*, addr | len]
# The pattern whose matches are highlighted: the one typed while / or ?
# is (with incsearch; :s/PAT and :g/PAT's too), else the last search
# (with hls, not after :noh); "" for none.
word hl-pattern
    g_mode @ M_CMD == g_incsearch @ and if
        g_cmd @ tui_input_text
        g_cmdkind @ 58 == if cmd-pattern end
        dup if ret end 2drop
    end
    g_hls @ g_hls_on @ and if g_search @ strbuf_str ret end
    ""
end

#hl-regex [*] -> [* | re]
# hl-pattern compiled (kept while it is the same), 0 for none or one that
# does not compile.
word hl-regex
    hl-pattern
    with a n in
        n @ 0 == if 0 ret end
        g_hl_pat @ strbuf_str a @ n @ streq if g_hl_re @ ret end
        g_hl_re @ if g_hl_re @ regex_free end
        g_hl_pat @ strbuf_reset a @ n @ strbuf_append drop
        a @ n @ 2dup search-flags vre-compile dup g_hl_re swap !
    end
end

#line-matches [*, addr | len] -> [*]
# g_shl: where hl-regex matches in the line's text.
word line-matches
    g_shl @ da_clear drop
    hl-regex
    with a n re in
        re @ 0 == if ret end
        0
        with from in
            while from @ n @ <= do
                re @ a @ n @ from @ regex_search_from not if break end
                re @ 0 regex_group
                with ms me in
                    me @ ms @ > if g_shl ms @ push g_shl me @ push end
                    from me @ ms @ 1 + max !
                end
            end
        end
    end
end

#in-match? [* | off] -> [* | flag]
# Whether the line's byte at off is in a match (g_shl).
word in-match?
    with o in
        0 g_shl @ da_len 2 / upto
            2 * dup g_shl @ swap da_get swap 1 + g_shl @ swap da_get
            with ms me in o @ ms @ >= o @ me @ < and if drop 1 ret end end
        end
    end
end

#draw-line [*, win, row, line, sel_s | sel_e] -> [*]
# A line of text in the window's row: highlighted, the selection reversed.
word draw-line
    with w r l ss se in
        w @ Win.col@ w @ gutter + w @ Win.col@ w @ Win.w@ + w @ Win.left@
        l @ ltext l @ lstart
        with x0 xe left a n ls in
            a @ n @ line-matches
            w @ Win.buf@ l2-file?
            dup if l @ hl-state-at a @ n @ rot hl-line drop end
            w @ Win.buf@ help? if drop a @ n @ help-hl 1 end
            w @ Win.buf@ l @ term-row
            w @ Win.buf@ l @ n @ lsp-sem-line
            with hl tr sm in
                0 0
                with p col in
                    while p @ n @ < do
                        a @ n @ p @ col @ g-width
                        a @ n @ p @ g-next
                        with cw np in
                            col @ left @ >= col @ cw @ + left @ - x0 @ + xe @ <= and if
                                sm @ if g_semb @ strbuf_data p @ + c@ else 0 end
                                dup if hl-attr else drop
                                    hl @ if g_hl @ strbuf_data p @ + c@ hl-attr else
                                        tr @ 0 >= if w @ Win.buf@ Buf.term@ Term.vt@ tr @ col @ vt_cell vt_cell_attr vt-attr else 0 end
                                    end
                                end
                                ls @ p @ + ss @ >= ls @ p @ + se @ < and if TUI_REVERSE bor end
                                p @ in-match? if TUI_BLACK tui_fg TUI_YELLOW tui_bg end
                                ls @ p @ + mc-cell
                                l @ p @ rot diag-attr
                                with at in
                                    col @ left @ - x0 @ +
                                    with x in
                                        a @ p @ + c@
                                        dup 9 == if
                                            drop g_scr @ r @ x @ 1 cw @ 32 at @ tui_fill
                                        else
                                            dup 32 < over 127 == or if
                                                g_scr @ r @ x @ 94 at @ tui_set
                                                64 + 127 band
                                                with cc in g_scr @ r @ x @ 1 + cc @ at @ tui_set end
                                            else
                                                # (the whole grapheme cluster in its cell)
                                                drop g_scr @ r @ x @ a @ p @ + np @ p @ - at @ tui_set_text
                                                cw @ 2 == if g_scr @ r @ x @ 1 + 0 at @ tui_set end
                                            end
                                        end
                                    end
                                end
                            end
                            col col @ cw @ + !
                            p np @ !
                        end
                    end
                    # (a selected line's end shows as one cell)
                    ls @ n @ + ss @ >= ls @ n @ + se @ < and col @ left @ >= and if
                        col @ left @ - x0 @ + dup xe @ < if g_scr @ r @ rot 32 TUI_REVERSE tui_set else drop end
                    end
                    # (another cursor at the line's end)
                    g_mc_draw @ if g_mc_dpos @ ls @ n @ + sorted-has? col @ left @ >= and else 0 end if
                        col @ left @ - x0 @ + dup xe @ < if g_scr @ r @ rot 32 0 TUI_BLACK tui_fg TUI_CYAN tui_bg tui_set else drop end
                    end
                    # (a language server's inlay hints after the end)
                    w @ Win.buf@ l @ r @ col @ left @ - x0 @ + x0 @ max xe @ draw-hints
                end
            end
            a @ n @ str_free
        end
    end
end

#status-need [* | win] -> [* | n]
# The columns the status line needs for the file's name without its
# directory and the marks after it ([+] [dos] [RO]).
word status-need
    Win.buf@
    with b in
        b @ buf-name path_base_of tui_width 2 +
        b @ Buf.tb@ tb_modified? if 4 + end
        b @ Buf.tb@ tb_crlf? if 6 + end
        b @ Buf.ro@ if 5 + end
    end
end

#status-text [*, win | width] -> [*, addr | len]
# The window's status line's text, a new string: the name cut at its start
# (to "…" and its end) when the text would be wider, left out when there
# is no room for more than its marks ([+] [dos] [RO]), which stay.
word status-text
    with w wd in
        w @ Win.buf@ buf-name
        1 w @ Win.buf@ Buf.tb@ tb_modified? if 4 + end w @ Win.buf@ Buf.tb@ tb_crlf? if 6 + end
        w @ Win.buf@ Buf.ro@ if 5 + end
        with a n extra in
            # (the columns left for the name, one kept free after it)
            wd @ extra @ - 1 - 0 max
            with room in
                64 strbuf_new 32 strbuf_append_char
                n @ room @ <= if a @ n @ strbuf_append else
                    room @ 2 >= if
                        # (the bytes of its end that fit: whole characters)
                        n @ room @ 1 - - 0 max
                        while dup n @ < if a @ over + c@ 192 band 128 == else 0 end do 1 + end
                        with from in "…" strbuf_append a @ from @ + n @ from @ - strbuf_append end
                    end
                end
            end
            # (no name: its marks right after the space)
            dup strbuf_len 1 == extra @ 1 > and if strbuf_reset end
            w @ Win.buf@ Buf.tb@ tb_modified? if " [+]" strbuf_append end
            w @ Win.buf@ Buf.tb@ tb_crlf? if " [dos]" strbuf_append end
            w @ Win.buf@ Buf.ro@ if " [RO]" strbuf_append end
            strbuf_detach
        end
    end
end

#draw-fold-line [*, win, row, line | gutter] -> [*]
# A closed fold from the line: "+--  N lines: " and its first line, a
# line of dashes after (the number in the gutter).
word draw-fold-line
    with w r l gw in
        cbuf l @ fold-closed-at drop
        with l1 l2 in
            TUI_CYAN tui_color
            with at in
                g_scr @ r @ w @ Win.col@ 1 w @ Win.w@ 45 at @ tui_fill
                gw @ if
                    g_scr @ r @ w @ Win.col@ 1 gw @ 32 0 tui_fill
                    l1 @ 1 + int>str
                    with na nn in g_scr @ r @ w @ Win.col@ gw @ nn @ - 1 - + na @ nn @ TUI_BRIGHT TUI_BLACK + tui_color tui_put drop end
                end
                64 strbuf_new "+--" strbuf_append
                l2 @ l1 @ - 10 < if 32 strbuf_append_char end
                l2 @ l1 @ - 1 + strbuf_append_int " lines: " strbuf_append
                l1 @ ltext
                with ta tn in ta @ tn @ trim strbuf_append ta @ tn @ str_free end
                32 strbuf_append_char
                strbuf_detach
                with fa fn in
                    g_scr @ r @ w @ Win.col@ gw @ + fa @ fn @ at @ w @ Win.w@ gw @ - fa @ fn @ tui_width min 0 max tui_put_pad
                    fa @ fn @ str_free
                end
            end
        end
    end
end

#draw-win [* | win] -> [*]
word draw-win
    with w in
        g_win @
        w @ g_win swap !
        with saved in
            w @ saved @ == if scroll-to-cursor mc-draw-prep else g_mc_draw 0 ! end
            w @ gutter sel-range w @ saved @ != if 2drop -1 -1 end
            w @ saved @ == g_mode @ M_VBLOCK == and if blk-rect else -1 -1 0 0 end
            cbuf folds-fix
            cbuf w @ Win.top@ disp-start
            with gw ss se bl1 bl2 bc1 bc2 nl in
                w @ Win.h@ upto
                    with i in
                        nl @
                        with l in
                            nl cbuf l @ disp-next !
                            w @ Win.row@ i @ +
                            with r in
                                g_scr @ r @ w @ Win.col@ 1 w @ Win.w@ 32 0 tui_fill
                                l @ nlines < cbuf l @ fold-closed-at nip nip and if
                                    w @ r @ l @ gw @ draw-fold-line
                                else l @ nlines < if
                                    gw @ if
                                        # (int>str's buffer is static: not freed)
                                        l @ 1 + int>str
                                        l @ diag-at-line dup if Diag.sev@ diag-color tui_color TUI_BOLD bor else drop TUI_BRIGHT TUI_BLACK + tui_color end
                                        with na nn at in
                                            g_scr @ r @ w @ Win.col@ gw @ nn @ - 1 - + na @ nn @ at @ tui_put drop
                                        end
                                        w @ r @ l @ draw-sign
                                    end
                                    w @ r @ l @
                                    l @ bl1 @ >= l @ bl2 @ <= and if l @ bc1 @ bc2 @ blk-span else ss @ se @ end
                                    draw-line
                                else
                                    g_scr @ r @ w @ Win.col@ "~" TUI_BLUE tui_color tui_put drop
                                end end
                            end
                        end
                    end
                end
            end
            # the status line
            w @ Win.row@ w @ Win.h@ +
            w @ saved @ == if TUI_REVERSE TUI_BOLD bor else TUI_REVERSE end
            with r at in
                g_scr @ r @ w @ Win.col@ 1 w @ Win.w@ 32 at @ tui_fill
                64 strbuf_new
                cline 1 + strbuf_append_int 58 strbuf_append_char cur-col 1 + strbuf_append_int
                "  " strbuf_append
                nlines w @ Win.h@ <= if "All" strbuf_append else
                    w @ Win.top@ 0 == if "Top" strbuf_append else
                        w @ Win.top@ w @ Win.h@ + nlines >= if "Bot" strbuf_append else
                            w @ Win.top@ 100 * nlines w @ Win.h@ - / strbuf_append_int 37 strbuf_append_char
                        end
                    end
                end
                32 strbuf_append_char
                strbuf_detach
                with pa pn in
                    pa @ pn @ tui_width
                    with pw in
                        # (the position only where the file's own name and its marks fit too)
                        pw @ w @ status-need + w @ Win.w@ <= if g_scr @ r @ w @ Win.col@ w @ Win.w@ + pw @ - pa @ pn @ at @ tui_put drop else pw 0 ! end
                        # (the name in what is left, cut to fit)
                        w @ w @ Win.w@ pw @ - status-text
                        with sa sn in g_scr @ r @ w @ Win.col@ sa @ sn @ at @ w @ Win.w@ pw @ - tui_put_pad sa @ sn @ str_free end
                    end
                    pa @ pn @ str_free
                end
            end
            g_win saved @ !
        end
    end
end

#draw-seps [* | node] -> [*]
# The │ between windows side by side.
word draw-seps
    with n in
        n @ Node.kind@ NK_WIN == if ret end
        n @ Node.kids@
        with kids in
            kids @ da_len upto
                kids @ swap da_get
                with kid in
                    kid @ draw-seps
                    n @ Node.kind@ NK_COLS == kid @ kids @ da_last != and if
                        g_scr @ kid @ Node.row@ kid @ Node.col@ kid @ Node.w@ + kid @ Node.h@ TUI_REVERSE tui_vline
                    end
                end
            end
        end
    end
end

#draw-info [*, rows | cols] -> [*]
# Under the windows in normal mode, when there is no message: the
# diagnostic on the cursor's line, else the stack at the cursor.
word draw-info
    with rows cols in
        cline diag-at-line
        dup if
            with d in
                g_scr @ rows @ 1 - 0 d @ Diag.msg@ d @ Diag.msgn@ d @ Diag.sev@ diag-color tui_color cols @ 14 - 0 max tui_put_pad
            end
            ret
        end
        drop
        g_showstack @ not if ret end
        cbuf l2-file? not if ret end
        stack-line
        with sa sn in
            sn @ if g_scr @ rows @ 1 - 0 sa @ sn @ TUI_BRIGHT TUI_BLACK + tui_color cols @ 14 - 0 max tui_put_pad end
        end
    end
end

#mode-label [*] -> [*, addr | len]
# The mode, as the last row shows it.
word mode-label
    g_mode @ M_INSERT == if "-- INSERT --" ret end
    g_mode @ M_VISUAL == if "-- VISUAL --" ret end
    g_mode @ M_VLINE == if "-- VISUAL LINE --" ret end
    g_mode @ M_VBLOCK == if "-- VISUAL BLOCK --" ret end
    g_umode @ g_mode @ M_NORMAL == and if g_umode_label @ strbuf_str ret end
    ""
end

#draw-popup [*, rows | cols] -> [*]
# K's text in a box by the cursor (below it, or above when there is no
# room), wrapped to fit.
word draw-popup
    with rows cols in
        g_popup @ strbuf_str cols @ 8 - 76 min 10 max tui_wrap_text
        with ta tn in
            ta @ tn @ 10 split_char
            with ls in
                0 ls @ strlist_len upto ls @ swap strlist_get tui_width max end 2 +
                ls @ strlist_len 2 + rows @ 3 - min
                g_win @ cline over Win.top@ - swap Win.row@ +
                with w h cr in
                    cr @ 1 + h @ + rows @ 1 - <= if cr @ 1 + else cr @ h @ - 0 max end
                    g_win @ Win.col@ g_win @ gutter + cols @ w @ - 2 - min 0 max
                    with r c in
                        g_scr @ r @ c @ h @ w @ "" 0 tui_popup
                        ls @ strlist_len h @ 2 - min upto
                            with i in g_scr @ r @ i @ + 1 + c @ 1 + ls @ i @ strlist_get 0 w @ 2 - tui_put_pad end
                        end
                    end
                end
                ls @ strlist_free
            end
            ta @ tn @ str_free
        end
    end
end

#draw-cmp [*, rows | cols] -> [*]
# The completion's candidates in a box under the word (above it when
# there is no room), the chosen one reversed: ten at most, around it.
word draw-cmp
    with rows cols in
        g_win @ g_cmp_start @ line-of over Win.top@ - swap Win.row@ +
        with cr in
            # (below the word, or above it when there is more room there)
            rows @ 2 - cr @ - cr @
            with below above in
                g_cmp @ strlist_len 10 min below @ above @ max 2 - 1 max min
                below @ over 2 + >= below @ above @ >= or
                with h under in
                    g_cmp_i @ 0 max h @ 2 / - 0 max g_cmp @ strlist_len h @ - 0 max min
                    with first in
                        0 h @ upto first @ + cmp-label tui_width max end 2 + cols @ min
                        g_win @ Win.col@ g_win @ gutter + g_cmp_start @ pos-col g_win @ Win.left@ - +
                        with w cc in
                under @ if cr @ 1 + else cr @ h @ - 2 - 0 max end
                cc @ cols @ w @ - min 0 max
                with r c in
                    g_scr @ r @ c @ h @ 2 + w @ "" 0 tui_popup
                    h @ upto
                        with i in
                            first @ i @ + g_cmp_i @ == if TUI_REVERSE else 0 end
                            with at in
                                g_scr @ r @ i @ + 1 + c @ 1 + first @ i @ + cmp-label at @ w @ 2 - tui_put_pad
                            end
                        end
                    end
                end
                        end
                    end
                end
            end
        end
    end
end

#draw [*] -> [*]
# Everything onto the screen (tui_render writes what changed).
word draw
    g_scr @ tui_rows g_scr @ tui_cols
    with rows cols in
        layout-all
        # (a terminal's program told its window's size)
        g_wins @ da_len upto g_wins @ swap da_get dup Win.buf@ term? if term-resize else drop end end
        g_wins @ da_len upto g_wins @ swap da_get draw-win end
        g_root @ draw-seps
        tabs? if cols @ draw-tabline end
        g_popup @ strbuf_len if rows @ cols @ draw-popup end
        g_cmp @ g_mode @ M_INSERT == and if rows @ cols @ draw-cmp end
        # the last row: the command line, a message or the mode
        g_scr @ rows @ 1 - 0 1 cols @ 32 0 tui_fill
        g_mode @ M_CMD == if
            g_scr @ rows @ 1 - 0 g_cmdkind @ 0 tui_set
            g_cmd @ g_scr @ rows @ 1 - 1 cols @ 1 - 0 tui_input_draw
            ret
        end
        g_msg @ strbuf_len if
            g_scr @ rows @ 1 - 0 g_msg @ strbuf_str g_msg_err @ if TUI_RED tui_color else 0 end cols @ tui_put_pad
        else
            g_mode @ M_NORMAL == g_umode @ not and if rows @ cols @ draw-info end
            mode-label
            with ma mn in g_scr @ rows @ 1 - 0 ma @ mn @ TUI_BOLD tui_put drop end
            mc? if
                g_mc @ da_len 1 + int>str " cursors" str_cat
                with ca cn in g_scr @ rows @ 1 - cols @ 26 - 0 max ca @ cn @ TUI_BOLD tui_put drop ca @ cn @ str_free end
            end
            # (insert mode in an L2 file: the effect of the word typed)
            g_mode @ M_INSERT == g_lsp_sig @ 0 != and if g_lsp_sig @ strbuf_len else 0 end if
                rows @ 1 - 14 cols @ 26 - 0 max draw-sig
            elif g_mode @ M_INSERT == if
                insert-hint
                with ha hn in
                    hn @ if g_scr @ rows @ 1 - 14 ha @ hn @ TUI_BRIGHT TUI_BLACK + tui_color cols @ 26 - 0 max tui_put_pad end
                    ha @ hn @ str_free
                end
            end
            g_macro @ if
                g_scr @ rows @ 1 - 20 "recording @" TUI_BOLD tui_put
                with c in g_scr @ rows @ 1 - c @ g_macro @ 96 + TUI_BOLD tui_set end
            end
        end
        # the keys of a command half typed
        64 strbuf_new
        g_count @ if g_count @ strbuf_append_int end
        g_op @ if g_op @ strbuf_append_char end
        g_pend @ da_len upto g_pend @ swap da_get dup 127 < over 32 >= and if strbuf_append_char else drop end end
        g_ipend @ da_len upto g_ipend @ swap da_get dup 127 < over 32 >= and if strbuf_append_char else drop end end
        strbuf_detach
        with ka kn in
            kn @ 0 > if g_scr @ rows @ 1 - cols @ 12 - 0 max ka @ kn @ 0 tui_put drop end
            ka @ kn @ str_free
        end
        # the cursor
        g_win @ cbuf over Win.top@ cline disp-rows 1 - over Win.row@ + swap
        dup Win.col@ over gutter + cbuf cline fold-closed-at nip nip if over Win.left@ else cur-col end rot Win.left@ - +
        g_scr @ -rot tui_cursor
        g_scr @ g_mode @ M_INSERT == if TUI_CURSOR_BAR else TUI_CURSOR_BLOCK end tui_cursor_shape
        g_pick @ if rows @ cols @ draw-pick g_scr @ TUI_CURSOR_BAR tui_cursor_shape end
    end
end

# ---------------------------------------------------------------------------
#  Terminals: programs on pseudo-terminals in windows (:term, :repl, :run,
#  :test)
# ---------------------------------------------------------------------------

#term? [* | buf] -> [* | flag]
word term? Buf.term@ 0 != end

#term-append [*, buf, addr | len] -> [*]
# Text at the end of the terminal's buffer (counted as saved), the cursors
# at the end going on with it.
word term-append
    with b a n in
        n @ 0 == if ret end
        b @ Buf.tb@
        with tb in
            tb @ tb_len
            with old in
                tb @ old @ a @ n @ tb_insert
                tb @ tb_mark_saved
                g_wins @ da_len upto
                    g_wins @ swap da_get
                    dup Win.buf@ b @ == if
                        dup Win.cur@ tb_mark_pos old @ >= if Win.cur@ tb @ tb_len tb_mark_set else drop end
                    else
                        drop
                    end
                end
            end
        end
    end
end

#term-at-cursor? [*, win | buf] -> [* | flag]
# The window shows the terminal's buffer, its cursor on the screen's text
# (not in the lines that went off it), so it goes on with the program's.
word term-at-cursor?
    with w b in
        w @ Win.buf@ b @ != if 0 ret end
        w @ Win.cur@ tb_mark_pos b @ Buf.term@ Term.hist@ >=
    end
end

#term-cursor [* | buf] -> [* | pos]
# Where the program's cursor is in its buffer.
word term-cursor
    Buf.term@ dup Term.hist@ swap Term.scur@ +
end

#term-redraw [* | buf] -> [*]
# The buffer brought up to the terminal's screen: the lines that went off
# it kept before it, the screen's text replaced (only where it changed),
# the windows on it following the program's cursor; on the alternate
# screen they show the screen from its top.
word term-redraw
    dup Buf.term@
    with b t in
        b @ Buf.tb@ t @ Term.vt@
        with tb v in
            # (the program's questions answered)
            v @ vt_take_reply
            with ra rn in
                rn @ 0 > t @ Term.fd@ 0 >= and if t @ Term.fd@ ra @ rn @ write_all drop end
                ra @ rn @ str_free
            end
            # (the windows that follow, as they were: on the screen's text, or typing to it)
            4 da_new
            g_wins @ da_len upto
                g_wins @ swap da_get
                dup b @ term-at-cursor? over Win.buf@ b @ == g_mode @ M_INSERT == and or if da_push else drop end
            end
            v @ vt_take_scrolled v @ vt_text
            with follow sa sn na nn cur in
                sa @ sn @ na @ nn @ str_cat
                with ca cn in
                    # (the parts the old text and the new share, at their start and end)
                    t @ Term.scr@ t @ Term.scrn@
                    with oa on in
                        0 while dup on @ < over cn @ < and if oa @ over + c@ ca @ 2 pick + c@ == else 0 end do 1 + end
                        0 while dup on @ 3 pick - < over cn @ 4 pick - < and
                            if oa @ on @ + over - 1 - c@ ca @ cn @ + 2 pick - 1 - c@ == else 0 end do 1 + end
                        with pre suf in
                            on @ pre @ - suf @ - cn @ pre @ - suf @ - or if
                                tb @ t @ Term.hist@ pre @ + on @ pre @ - suf @ - ca @ pre @ + cn @ pre @ - suf @ - tb_replace
                            end
                        end
                        oa @ if oa @ on @ str_free end
                    end
                    ca @ cn @ str_free
                end
                sa @ sn @ str_free
                t @ t @ Term.hist@ sn @ + Term.hist!
                t @ na @ Term.scr! t @ nn @ Term.scrn! t @ cur @ Term.scur!
                tb @ tb_mark_saved
                follow @ da_len upto
                    follow @ swap da_get
                    dup Win.cur@ b @ term-cursor tb_mark_set
                    v @ vt_alt? if dup tb @ t @ Term.hist@ tb_line_of Win.top! end
                    drop
                end
                follow @ da_free
            end
        end
    end
end

#term-requests [* | buf] -> [*]
# What the terminal's program asked of lev (vt.sl's OSC 51 requests): open
# FILE:LINE (l2docs' E), in the window that shows a file; show FILE:LINE
# (l2db's stops) there too, the terminal's window keeping the keys.
word term-requests
    Buf.term@ Term.vt@ vt_take_requests
    with ra rn in
        rn @ if
            ra @ rn @ lines
            with sl in
                sl @ strlist_len upto
                    sl @ swap strlist_get
                    2dup "open " starts_with? if 5 - swap 5 + swap open-place continue end
                    2dup "show " starts_with? if 5 - swap 5 + swap show-place continue end
                    2drop
                end
                sl @ strlist_free
            end
        end
        ra @ rn @ str_free
    end
end

#open-place [*, addr | len] -> [*]
# FILE:LINE[:COL] opened, in the window that shows a file (the place in
# the jump list).
word open-place
    place-in
    with pa pn l c found in
        found @ not if ret end
        # (typing to a terminal stops: the keys go to the file's window)
        g_mode @ M_INSERT == if g_mode M_NORMAL ! end
        pa @ pn @ str_copy
        with fa fn in
            file-window g_win swap !
            g_win @ fa @ fn @ buf-open win-show
            fa @ fn @ str_free
        end
        jump-push
        l @ 1 - 0 max nlines 1 - min dup lstart c @ 1 max 1 - + swap lend min cpos! clamp-normal set-want
    end
end

#show-place [*, addr | len] -> [*]
# FILE:LINE[:COL] shown in the window that shows a file, the current window
# and the mode kept.
word show-place
    g_win @ g_mode @
    with w m in
        open-place
        g_win w @ ! g_mode m @ !
    end
end

#term-feed [*, buf, addr | len] -> [*]
# Output of the program: drawn on its screen (vt.sl), and the buffer
# brought up to it.
word term-feed
    with b a n in
        b @ Buf.term@ Term.vt@ a @ n @ vt_feed
        b @ term-redraw
        b @ term-requests
    end
end

#term-ended [*, buf | code] -> [*]
# The program ended: its exit code at the end of the buffer.
word term-ended
    with b code in
        b @ Buf.term@
        with t in
            t @ Term.done@ if ret end
            t @ 1 Term.done! t @ code @ Term.code!
            git-forget-all
            t @ Term.w@ if t @ Term.w@ ev_cancel t @ 0 Term.w! end
            # (what it wrote and was not read yet: read to the end, 4 MB at most)
            t @ Term.fd@ 0 >= if
                1024 upto drop
                    t @ Term.fd@ POLLIN 0 wait_fd 0 <= if break end
                    b @ term-read 0 <= if break end
                end
            end
            t @ Term.fd@ 0 >= if t @ Term.fd@ close drop t @ -1 Term.fd! end
            64 strbuf_new
            b @ Buf.tb@ dup tb_len 0 > if dup tb_len 1 - tb_byte 10 != if 10 strbuf_append_char end else drop end
            "[exited " strbuf_append code @ strbuf_append_int "]" strbuf_append
            dup strbuf_str b @ -rot term-append strbuf_free
            # (typing to it ends)
            cbuf b @ == g_mode @ M_INSERT == and if g_mode M_NORMAL ! end
        end
    end
end

#term-read [* | buf] -> [* | n]
# What the program wrote, read (once) and fed: the bytes read (0 or less:
# its output ended).
word term-read
    4096 alloc
    with b buf in
        b @ Buf.term@ Term.fd@ buf @ 4096 read
        dup 0 > if b @ buf @ 2 pick term-feed end
        buf @ 4096 free
    end
end

#term-pump [* | buf] -> [*]
# Without a terminal: the program's output read until it pauses (the first
# wait as long as the term's wait, then 150 ms), or ends (then waited for).
word term-pump
    dup Buf.term@
    with b t in
        t @ Term.done@ if ret end
        t @ Term.wait@
        with ms in
            while t @ Term.fd@ POLLIN ms @ wait_fd 0 > do
                b @ term-read 0 <= if
                    b @ t @ Term.pid@ wait_code term-ended ret
                end
                ms 150 !
            end
            t @ 0 Term.wait!
        end
    end
end

#pump-terms [*] -> [*]
# Without a terminal: every running program's output read.
word pump-terms
    g_bufs @ da_len upto g_bufs @ swap da_get dup term? if term-pump else drop end end
end

#term-start [*, cmd, name | name_len] -> [*]
# The command on a pseudo-terminal, its output a new buffer in a window
# above the current one.
word term-start
    with cmd na nn in
        g_win @ Win.h@ 2 / 5 max g_win @ Win.w@ 20 max
        with rows cols in
            # (the program knows it is in lev's terminal, an xterm's)
            cmd @ "LEV_TERM" "1" cmd_env "TERM" "xterm-256color" cmd_env drop
            cmd @ rows @ cols @ pty_spawn
            with pid fd in
                cmd @ cmd_free
                pid @ 0 == if "cannot start the program: " fd @ strerror str_cat say-err-str ret end
                tb_new buf-new
                Term.size halloc dup Term.size 0 memset
                with b t in
                    t @ pid @ Term.pid! t @ fd @ Term.fd! t @ rows @ Term.rows! t @ cols @ Term.cols!
                    t @ rows @ cols @ vt_new dup 1 vt_split_rows Term.vt!
                    t @ 0 Term.w! t @ 0 Term.cw! t @ 5000 Term.wait!
                    b @ t @ Buf.term!
                    na @ nn @ str_copy b @ swap Buf.namen! b @ swap Buf.name!
                    NK_ROWS b @ win-split
                    g_headless @ if
                        b @ term-pump
                    else
                        t @ g_loop @ fd @ EPOLLIN q( b | drop b @ term-read 0 <= if b @ Buf.term@ dup Term.w@ ev_cancel 0 Term.w! end draw g_scr @ tui_render ) ev_on_fd Term.w!
                        t @ g_loop @ pid @ q( b | b @ swap term-ended draw g_scr @ tui_render ) ev_child Term.cw!
                    end
                end
            end
        end
    end
end

#term-send [*, buf, addr | len] -> [*]
# Bytes to the program, as typed.
word term-send
    with b a n in
        b @ Buf.term@
        with t in
            t @ Term.done@ if ret end
            t @ Term.fd@ a @ n @ write_all drop
            t @ 3000 Term.wait!
        end
    end
end

#key-csi-letter [* | key] -> [* | letter]
# The letter ending what an xterm sends for an arrow, Home, End or F1-F4
# (0 for another key).
word key-csi-letter
    with k in
        k @ TUI_KEY_UP == if 65 ret end
        k @ TUI_KEY_DOWN == if 66 ret end
        k @ TUI_KEY_RIGHT == if 67 ret end
        k @ TUI_KEY_LEFT == if 68 ret end
        k @ TUI_KEY_HOME == if 72 ret end
        k @ TUI_KEY_END == if 70 ret end
        k @ TUI_KEY_F1 >= k @ TUI_KEY_F1 3 + <= and if k @ TUI_KEY_F1 - 80 + ret end
        0
    end
end

#key-tilde [* | key] -> [* | n]
# The number in what an xterm sends for Insert, Delete, PgUp, PgDn and
# F5-F12 (\e[N~; 0 for another key).
word key-tilde
    with k in
        k @ TUI_KEY_INSERT == if 2 ret end
        k @ TUI_KEY_DELETE == if 3 ret end
        k @ TUI_KEY_PGUP == if 5 ret end
        k @ TUI_KEY_PGDN == if 6 ret end
        k @ TUI_KEY_F1 4 + < k @ TUI_KEY_F12 > or if 0 ret end
        # (F5 15, F6-F10 17-21, F11 23, F12 24)
        k @ TUI_KEY_F1 - 4 -
        dup 0 == if drop 15 ret end
        dup 5 <= if 16 + ret end
        17 +
    end
end

#key-bytes [* | key] -> [*, addr | len]
# What a terminal (an xterm) sends for the key, Shift, Alt and Ctrl on the
# named ones too (lev's own buffer: valid until the next; "" for a key it
# has none for).
word key-bytes
    g_keyseq @ 0 == if 16 strbuf_new g_keyseq swap ! end
    g_keyseq @ strbuf_reset drop
    with k in
        k @ 16777215 band
        1 k @ TUI_MOD_SHIFT band if 1 + end k @ TUI_MOD_ALT band if 2 + end k @ TUI_MOD_CTRL band if 4 + end
        g_keyseq @
        with b m sb in
            b @ TUI_KEY_ENTER == if m @ 1 - 2 band if sb @ 27 strbuf_append_char drop end sb @ 13 strbuf_append_char strbuf_str ret end
            b @ 1114112 < if
                m @ 1 - 2 band if sb @ 27 strbuf_append_char drop end
                8 alloc
                with buf in
                    sb @ buf @ buf @ b @ utf8_encode strbuf_append drop
                    buf @ 8 free
                end
                sb @ strbuf_str ret
            end
            b @ TUI_KEY_BACKTAB == if "\e[Z" ret end
            b @ key-csi-letter
            with l in
                l @ if
                    sb @ 27 strbuf_append_char
                    m @ 1 == if
                        b @ TUI_KEY_F1 >= if 79 else 91 end strbuf_append_char
                    else
                        "[1;" strbuf_append m @ strbuf_append_int
                    end
                    l @ strbuf_append_char strbuf_str ret
                end
            end
            b @ key-tilde
            with t in
                t @ if
                    sb @ "\e[" strbuf_append t @ strbuf_append_int
                    m @ 1 > if 59 strbuf_append_char m @ strbuf_append_int end
                    126 strbuf_append_char strbuf_str ret
                end
            end
            ""
        end
    end
end

#term-key [* | key] -> [*]
# A key typed to the current buffer's program (insert mode in a terminal's
# buffer): Esc goes back to normal mode, Ctrl-\ sends an Esc.
word term-key
    with k in
        k @ TUI_KEY_ESC == if g_mode M_NORMAL ! clamp-normal ret end
        cbuf Buf.term@ Term.vt@
        with v in
            k @ TUI_KEY_PASTE_START == k @ TUI_KEY_PASTE_END == or if
                v @ vt_bracketed_paste? if cbuf k @ TUI_KEY_PASTE_START == if "\e[200~" else "\e[201~" end term-send end
                ret
            end
            k @ 28 == if cbuf "\e" term-send ret end
            v @ vt_app_cursor? if
                k @ TUI_KEY_UP == if cbuf "\eOA" term-send ret end
                k @ TUI_KEY_DOWN == if cbuf "\eOB" term-send ret end
                k @ TUI_KEY_RIGHT == if cbuf "\eOC" term-send ret end
                k @ TUI_KEY_LEFT == if cbuf "\eOD" term-send ret end
                k @ TUI_KEY_HOME == if cbuf "\eOH" term-send ret end
                k @ TUI_KEY_END == if cbuf "\eOF" term-send ret end
            end
        end
        cbuf k @ key-bytes term-send
        cbuf term-cursor cpos!
    end
end

#term-insert [*] -> [*]
# i a A I o in a terminal's buffer: typing to its program, the cursor at
# the end.
word term-insert
    cbuf Buf.term@ Term.done@ if "the program has ended" say-err ret end
    g_mode M_INSERT ! cbuf term-cursor cpos!
end

#term-resize [* | win] -> [*]
# The program told the window's size when it changed.
word term-resize
    dup Win.buf@ Buf.term@
    with w t in
        t @ Term.done@ if ret end
        t @ Term.rows@ w @ Win.h@ != t @ Term.cols@ w @ Win.w@ != or if
            t @ w @ Win.h@ Term.rows! t @ w @ Win.w@ Term.cols!
            t @ Term.vt@ w @ Win.h@ 1 max w @ Win.w@ 1 max vt_resize
            t @ Term.fd@ w @ Win.h@ 1 max w @ Win.w@ 1 max pty_resize drop
            w @ Win.buf@ term-redraw
        end
    end
end

#sh-cmd [*, addr | len] -> [* | cmd]
# sh -c TEXT.
word sh-cmd
    with a n in "sh" cmd_new "-c" cmd_arg a @ n @ cmd_arg end
end

#ex-term [*] -> [*]
# :term [CMD]: a shell, or the command, in a window.
word ex-term
    ex-arg dup 0 == if
        2drop "SHELL" getenv drop dup 0 == if 2drop "sh" end
        2dup cmd_new -rot "[term] " 2swap str_cat
    else
        2dup sh-cmd -rot "[term] " 2swap str_cat
    end
    term-start-named
end

#term-start-named [*, cmd, name | name_len] -> [*]
# term-start with a name it frees.
word term-start-named
    with c na nn in c @ na @ nn @ term-start na @ nn @ str_free end
end

#ex-docs [*] -> [*]
# :docs [QUERY]: l2docs (beside lev, or on the PATH) in a window, typed to;
# its E opens the entry's file here.
word ex-docs
    "/proc/self/exe" realpath drop
    with ea en in
        ea @ en @ path_dir "l2docs" path_join
        ea @ en @ str_free
    end
    2dup is_file? not if str_free "l2docs" str_copy end
    with da dn in
        da @ dn @ cmd_new
        ex-arg with qa qn in qn @ if "--query" cmd_arg qa @ qn @ cmd_arg end end
        "[docs]" term-start
        da @ dn @ str_free
    end
    cbuf term? if g_mode M_INSERT ! cbuf term-cursor cpos! end
end

#ex-repl [*] -> [*]
# :repl [FILE]: the compiler's REPL (FILE loaded first, the stack shown
# after each line), in a window.
word ex-repl
    find-compiler
    g_compiler @ g_compiler_n @ cmd_new "--repl" cmd_arg
    ex-arg dup if cmd_arg else 2drop end
    # (the stack after each line)
    "L2_REPL_STACK" "1" cmd_env
    "[repl]" term-start
end

#running-term [*, name | name_len] -> [* | buf]
# The window's buffer whose name starts with NAME last started and still
# running, or 0.
word running-term
    with na nn in
        0
        g_bufs @ da_len upto
            g_bufs @ swap da_get
            with b in
                b @ term? if
                    b @ Buf.term@ Term.done@ not b @ buf-name na @ nn @ starts_with? and if drop b @ end
                end
            end
        end
    end
end

#repl-buf [*] -> [* | buf]
# The REPL window's buffer last started and still running, or 0.
word repl-buf "[repl]" running-term end

#ex-db [*] -> [*]
# :db [ARGS]: the buffer (an L2 file) written when it changed, then built
# with --debug and run in l2db (`l2 db`), in a window that takes the keys;
# its stops are shown in the file's window.
word ex-db
    cbuf l2-file? not if "db: not an L2 file" say-err ret end
    ctb tb_modified? if ex-write not if ret end end
    "l2" root-file
    with la ln in
        la @ ln @ cmd_new "db" cmd_arg ctb tb_path cmd_arg
        ex-arg dup if split_ws with ws in ws @ strlist_len upto ws @ swap strlist_get cmd_arg end ws @ strlist_free end else 2drop end
        "[db] " ctb tb_path str_cat term-start-named
        la @ ln @ str_free
    end
    cbuf term? if g_mode M_INSERT ! cbuf term-cursor cpos! end
end

#ex-break [*] -> [*]
# :break: a breakpoint at the cursor's line, in the debugger's window
# (:db).
word ex-break
    "[db]" running-term
    dup 0 == if drop "break: no debugger running (:db starts one)" say-err ret end
    64 strbuf_new "break " strbuf_append ctb tb_path strbuf_append 58 strbuf_append_char
    cline 1 + strbuf_append_int 10 strbuf_append_char
    with b sb in
        b @ sb @ strbuf_str term-send
        sb @ strbuf_free
    end
    "breakpoint sent to the debugger" say
end

#indented? [* | line] -> [* | flag]
# Whether the line is blank or starts with a space or a tab.
word indented?
    ltext
    with a n in
        n @ 0 == if 1 ret end
        a @ c@ 32 == a @ c@ 9 == or
    end
end

#end-line? [* | line] -> [* | flag]
# Whether the line is a definition's `end` (at its start).
word end-line? ltext rtrim "end" streq end

#def-lines [*] -> [*, first | last]
# The lines of the definition at the cursor: from the line above that
# starts it (not indented) down to its `end` line (the line itself when it
# ends with end, or when no `end` follows).
word def-lines
    cline dup end-line? if 1 - 0 max end
    while dup 0 > if dup indented? else 0 end do 1 - end
    dup ltext rtrim
    with s a n in
        a @ n @ " end" ends_with? if s @ s @ ret end
        s @ 1 +
        while dup nlines < if dup end-line? not else 0 end do 1 + end
        dup nlines >= if drop s @ s @ cline max ret end
        s @ swap
    end
end

#ex-send [*] -> [*]
# :[range]send: the lines (the definition at the cursor for no range) typed
# to the REPL's window, started first (:repl) when there is none.
word ex-send
    g_ra @ 0 < if def-lines else ex-range end
    with l1 l2 in
        256 strbuf_new
        l1 @
        while dup l2 @ <= do
            dup ltext 3 pick -rot strbuf_append 10 strbuf_append_char drop
            1 +
        end
        drop
        with sb in
            # (a REPL started for none, the cursor kept in this window)
            repl-buf
            dup 0 == if drop g_win @ ex-repl g_win swap ! repl-buf end
            dup 0 == if drop sb @ strbuf_free "send: no REPL" say-err ret end
            sb @ strbuf_str term-send
            sb @ strbuf_free
        end
    end
    "sent to the REPL" say
end

#ex-build-run [*] -> [*]
# :run: the buffer (an L2 file) written when it changed, then built and run
# by the compiler (--run), in a window.
word ex-build-run
    cbuf l2-file? not if "run: not an L2 file" say-err ret end
    ctb tb_modified? if ex-write not if ret end end
    find-compiler
    # (the program built where temporary files go, not beside the file)
    g_compiler @ g_compiler_n @ cmd_new ctb tb_path cmd_arg "--run" cmd_arg
    "-o" cmd_arg run-output cmd_arg
    "[run] " ctb tb_path str_cat term-start-named
end

#run-output [*] -> [*, addr | len]
# Where :run builds the program: $TMPDIR (else /tmp)/lev-run-PID (a string
# kept for the next :run).
word run-output
    g_run_out @ if g_run_out @ g_run_out_n @ ret end
    64 strbuf_new
    "TMPDIR" getenv drop dup 0 == if 2drop "/tmp" end strbuf_append
    "/lev-run-" strbuf_append getpid strbuf_append_int
    strbuf_detach g_run_out_n swap ! g_run_out swap !
    g_run_out @ g_run_out_n @
end

#ex-test [*] -> [*]
# :test [ARGS]: `l2 test` (the project's tests) in a window.
word ex-test
    "l2" root-file
    with la ln in
        la @ ln @ cmd_new "test" cmd_arg
        ex-arg dup if split_ws with ws in ws @ strlist_len upto ws @ swap strlist_get cmd_arg end ws @ strlist_free end else 2drop end
        "[test]" term-start
        la @ ln @ str_free
    end
end

#place-in [*, addr | len] -> [*, path, path_len, line, col | found]
# A place named in the text: the first FILE:LINE or FILE:LINE:COL in it
# whose file exists (the path a part of the text; line and column from 1,
# the column 1 when not given).
word place-in
    0
    with a n i in
        while i @ n @ < do
            a @ i @ + c@ 58 == i @ 0 > and if
                a @ n @ i @ place-at
                with pa pn l c found in found @ if pa @ pn @ l @ c @ 1 ret end end
            end
            i i @ 1 + !
        end
        0 0 0 0 0
    end
end

#place-at [*, addr, len | colon] -> [*, path, path_len, line, col | found]
# The place whose path ends at the colon (see place-in).
word place-at
    with a n i in
        # (the path: back to a space, a quote, a bracket or the start)
        i @
        while dup 0 > if a @ over 1 - + c@ path-byte? else 0 end do 1 - end
        with st in
            i @ st @ - 0 == if 0 0 0 0 0 ret end
            a @ i @ + 1 + n @ i @ - 1 - leading-number
            with l lk in
                lk @ 0 == if 0 0 0 0 0 ret end
                a @ st @ + i @ st @ - is_file? not if 0 0 0 0 0 ret end
                # (a column after the line: :COL)
                i @ 1 + lk @ +
                with j in
                    j @ 1 + n @ < if a @ j @ + c@ 58 == else 0 end if
                        a @ j @ + 1 + n @ j @ - 1 - leading-number drop
                    else
                        1
                    end
                end
                with c in a @ st @ + i @ st @ - l @ c @ 1 max 1 end
            end
        end
    end
end

#path-byte? [* | byte] -> [* | flag]
# Whether the byte goes on a path in a message (not a space, a quote or a
# bracket).
word path-byte?
    with c in
        c @ 32 <= if 0 ret end
        c @ 34 == c @ 39 == or c @ 40 == or c @ 41 == or c @ 96 == or not
    end
end

#leading-number [*, addr | len] -> [*, n | digits]
# The number the text starts with, and how many digits it has (0: none).
word leading-number
    0 0
    with a n v k in
        while k @ n @ < if a @ k @ + c@ dup 48 >= swap 57 <= and else 0 end do
            v v @ 10 * a @ k @ + c@ 48 - + ! k k @ 1 + !
        end
        v @ k @
    end
end

#term-logical-line [* | line] -> [*, addr | len]
# The line of a terminal's buffer with the rows a long line wrapped across
# (those before it and after it that fill the program's columns, as a
# terminal wraps them) joined to it (a new string).
word term-logical-line
    cbuf Buf.term@ Term.cols@
    with l cols in
        l @
        while dup 0 > if dup 1 - ltext with a n in a @ n @ str_width a @ n @ str_free end cols @ >= else 0 end do 1 - end
        256 strbuf_new
        with first sb in
            first @
            begin
                dup nlines >= if break end
                dup ltext
                with a n in
                    sb sb @ a @ n @ strbuf_append !
                    a @ n @ str_width a @ n @ str_free
                end
                cols @ < over l @ >= and if break end
                1 +
            again
            drop
            sb @ strbuf_detach
        end
    end
end

#c-goto-place [*] -> [*]
# Enter in a terminal's buffer: to the place (FILE:LINE:COL) on the
# cursor's line, in the window below or above that shows a file.
word c-goto-place
    cline term-logical-line
    with a n in
        a @ n @ place-in
        with pa pn l c found in
            found @ not if "no FILE:LINE on this line" say-err a @ n @ str_free ret end
            pa @ pn @ str_copy
            with fa fn in
                file-window g_win swap !
                g_win @ fa @ fn @ buf-open win-show
                fa @ fn @ str_free
            end
            jump-push
            l @ 1 - 0 max nlines 1 - min dup lstart c @ 1 max 1 - + swap lend min cpos! clamp-normal set-want
        end
        a @ n @ str_free
    end
end

#file-window [*] -> [* | win]
# A window that shows a file's buffer (not a terminal's), the current one
# when there is none.
word file-window
    g_wins @ da_len upto g_wins @ swap da_get dup Win.buf@ term? not if ret end drop end
    g_win @
end

#def-source [* | def] -> [*, addr | len]
# The definition's source in its file: from its line to its end (the line
# that starts with `end`, or its own line when it ends there; a new
# string).
word def-source
    dup 3 ll_def ll_texts @ swap strlist_get rot 5 ll_def
    with a n at in
        at @
        while dup 0 > if a @ over 1 - + c@ 10 != else 0 end do 1 - end
        with st in
            a @ n @ st @ line-end-of
            with e in
                a @ st @ + e @ st @ - rtrim " end" ends_with? if a @ st @ + e @ st @ - str_copy ret end
                while e @ n @ < if a @ e @ + 1 + n @ e @ - 1 - "end" starts_with? not else 0 end do
                    e a @ n @ e @ 1 + line-end-of !
                end
                # (the end line too)
                e @ n @ < if e a @ n @ e @ 1 + line-end-of ! end
                a @ st @ + e @ st @ - str_copy
            end
        end
    end
end

#line-end-of [*, addr, len | pos] -> [* | pos]
# Where the line at pos ends (its newline, or the text's end).
word line-end-of
    with a n p in
        a @ p @ + n @ p @ - 10 index_of_byte
        dup 0 < if drop n @ else p @ + end
    end
end

#colon-num [*, addr | len] -> [*, addr, len | n]
# The string before its last colon and the number after it (-1: none).
word colon-num
    with a n in
        a @ n @ 58 last_index_of_byte
        with k in
            k @ 0 < if a @ n @ -1 ret end
            a @ k @
            a @ k @ + 1 + n @ k @ - 1 - parse_int not if drop -1 end
        end
    end
end

#expansions [*, out, out_len, path, path_len | line] -> [*, addr | len]
# The --macro-preview lines of the expansions at the line (from 1) of the
# file: "NAME (COL): EXPANSION" each (a new string, "" for none).
word expansions
    with oa on pa pn l in
        256 strbuf_new oa @ on @ lines
        with sb sl in
            sl @ strlist_len upto
                with i in
                    sl @ i @ strlist_get
                    with la ln in
                        la @ ln @ "[macro-preview] " starts_with?
                        i @ 1 + sl @ strlist_len < and if
                            la @ 16 + ln @ 16 -
                            with ra rn in
                                # (NAME at PATH:LINE:COL)
                                ra @ rn @ " at " index_of
                                dup 0 >= if
                                    ra @ over ra @ over + 4 + rn @ 2 pick - 4 -
                                    colon-num with c in colon-num c @ end
                                    with na nn fa fn li ci in
                                        fa @ fn @ pa @ pn @ streq li @ l @ == and if
                                            sb @ strbuf_len 0 > if sb @ 10 strbuf_append_char drop end
                                            sb @ na @ nn @ strbuf_append " (" strbuf_append ci @ strbuf_append_int
                                            "): " strbuf_append
                                            sl @ i @ 1 + strlist_get trim
                                            2dup "expand: " starts_with? if 8 - swap 8 + swap end
                                            strbuf_append drop
                                        end
                                    end
                                end
                                drop
                            end
                        end
                    end
                end
            end
            sl @ strlist_free
            sb @ strbuf_detach
        end
    end
end

#ex-expand [*] -> [*]
# :expand: what the macros on the cursor's line expand to (the compiler's
# --macro-preview of the text as it is), on the message line or, for
# more than one line, in a window above.
word ex-expand
    cbuf l2-file? not if "expand: not an L2 file" say-err ret end
    find-compiler
    cbuf buf-abs
    with pa pn in
        64 strbuf_new ".lev-" strbuf_append getpid strbuf_append_int "-x-" strbuf_append
        pa @ pn @ path_base_of strbuf_append strbuf_detach
        2dup pa @ pn @ path_dir 2swap path_join 2swap str_free
        with xa xn in
            ctb tb_text
            with ta tn in xa @ xn @ ta @ tn @ file_write ta @ tn @ str_free end
            0 < if xa @ xn @ str_free pa @ pn @ str_free "expand: cannot write a copy" say-err ret end
            g_compiler @ g_compiler_n @ cmd_new xa @ xn @ cmd_arg "--check" cmd_arg "--macro-preview" cmd_arg
            pa @ pn @ path_dir cmd_cwd
            # (Ctrl-C ends a compiler that hangs)
            20000 cmd_timeout dup cmd_capture
            with cmd oa on ea en code in
                cmd @ cmd_free
                xa @ xn @ unlink drop
                code @ 0 < if "cannot run " g_compiler @ g_compiler_n @ str_cat say-err-str else
                    ea @ en @ xa @ xn @ cline 1 + expansions
                    with sa sn in
                        sn @ 0 == if "expand: no macro on this line" say else
                            sa @ sn @ 10 index_of_byte 0 < if sa @ sn @ str_copy say-str else
                                sa @ sn @ tb_from buf-new
                                with b in
                                    b @ Buf.tb@ tb_mark_saved
                                    "[expand]" str_copy b @ swap Buf.namen! b @ swap Buf.name!
                                    NK_ROWS b @ win-split
                                end
                            end
                        end
                        sa @ sn @ str_free
                    end
                end
                oa @ on @ str_free ea @ en @ str_free
            end
            xa @ xn @ str_free
        end
        pa @ pn @ str_free
    end
end

#ex-doc [*] -> [*]
# :doc [WORD]: the word's effect, place, comment and source (the word at
# the cursor without one) in a window.
word ex-doc
    analyse not if "doc: not an L2 file" say-err ret end
    ex-arg dup if str_copy else 2drop name-at-cursor end
    with a n in
        a @ n @ ll_find
        with d in
            d @ 0 < if "not defined in the analysis: " a @ n @ str_cat say-err-str a @ n @ str_free ret end
            512 strbuf_new a @ n @ strbuf_append
            d @ ll_effect with ea en in en @ if "  " strbuf_append ea @ en @ strbuf_append end end
            10 strbuf_append_char
            ll_paths @ d @ 3 ll_def strlist_get short-path strbuf_append 58 strbuf_append_char
            d @ 3 ll_def _ll_ftoks d @ 3 ll_def d @ 4 ll_def ll_tok_index 2 ll_tok 1 + strbuf_append_int
            "\n\n" strbuf_append
            d @ ll_doc with da dn in dn @ if da @ dn @ strbuf_append "\n\n" strbuf_append end da @ dn @ str_free end
            d @ def-source with sa sn in sa @ sn @ strbuf_append 10 strbuf_append_char sa @ sn @ str_free end
            strbuf_detach
            with ta tn in
                ta @ tn @ tb_from buf-new
                with b in
                    b @ Buf.tb@ tb_mark_saved
                    "[doc] " a @ n @ str_cat b @ swap Buf.namen! b @ swap Buf.name!
                    NK_ROWS b @ win-split
                end
                ta @ tn @ str_free
            end
        end
        a @ n @ str_free
    end
end

# ---------------------------------------------------------------------------
#  Scripting: eval'd L2 calling the editor's words
# ---------------------------------------------------------------------------

#cstr [*, addr | len] -> [* | cstr]
# A copy with a 0 after it (for C; kept).
word cstr
    with a n in
        n @ 1 + alloc
        dup a @ n @ memcpy 2drop
        dup n @ + 0 c!
    end
end

#capture-begin [*] -> [*]
# What is written to stdout and stderr from now on goes to a file in
# memory (until capture-end), so a script does not write over the screen.
word capture-begin
    g_cap_depth @ 1 + g_cap_depth swap !
    g_cap_depth @ 1 > if ret end
    "lev-out" cstr 0 syscall.memfd_create
    dup 0 < if drop g_cap_fd -1 ! ret end
    g_cap_fd swap !
    1 syscall.dup g_cap_out swap ! 2 syscall.dup g_cap_err swap !
    g_cap_fd @ 1 syscall.dup2 drop g_cap_fd @ 2 syscall.dup2 drop
end

#capture-end [*] -> [*, addr | len]
# What was written since capture-begin (a new string), stdout and stderr
# the editor's again.
word capture-end
    g_cap_depth @ 1 - 0 max g_cap_depth swap !
    g_cap_depth @ 0 > g_cap_fd @ 0 < or if "" str_copy ret end
    g_cap_out @ 1 syscall.dup2 drop g_cap_err @ 2 syscall.dup2 drop
    g_cap_out @ close drop g_cap_err @ close drop
    g_cap_fd @ 0 0 syscall.lseek drop
    256 strbuf_new 4096 alloc
    with sb buf in
        while g_cap_fd @ buf @ 4096 read dup 0 > do sb @ buf @ rot strbuf_append drop end
        drop
        buf @ 4096 free
        g_cap_fd @ close drop g_cap_fd -1 !
        sb @ strbuf_detach
    end
end

#capture-abandon [*] -> [*]
# stdout and stderr given back to the editor's (a capture running when a
# fault ends lev), what was captured left.
word capture-abandon
    g_cap_depth @ 0 > g_cap_fd @ 0 >= and if
        g_cap_out @ 1 syscall.dup2 drop g_cap_err @ 2 syscall.dup2 drop
    end
end

#show-output [*, addr, len | failed] -> [*]
# A script's output (a string, freed) as the message: its first line, all
# of it in a box when it is longer; red when the script failed.
word show-output
    with a n failed in
        a @ n @ rtrim
        with ta tn in
            tn @ 0 == if a @ n @ str_free ret end
            ta @ tn @ 10 index_of_byte
            dup 0 < if
                drop ta @ tn @ say
            else
                ta @ swap say
                g_popup @ strbuf_reset ta @ tn @ strbuf_append drop
            end
        end
        failed @ g_msg_err swap !
        a @ n @ str_free
    end
end

#marker? [*, addr | len] -> [* | flag]
# Whether the line marks the definition above it compile-time: 1 for
# compile-only, 2 for immediate alone, 0 for neither.
word marker?
    2dup "compile-only" streq if 2drop 1 ret end
    2dup "immediate compile-only" streq if 2drop 1 ret end
    "immediate" streq if 2 else 0 end
end

#ct-words [*, sb, text | text_len] -> [* | sb]
# The file's compile-time words (each `word ... end` followed by
# compile-only), and the lines after them that call one, appended.
word ct-words
    lines 0 8 smap_new
    with sb sl i names in
        while i @ sl @ strlist_len < do
            sl @ i @ strlist_get
            with la ln in
                la @ ln @ "word " starts_with? if
                    # (its end: the line itself, or the first "end" line)
                    i @
                    la @ ln @ " end" ends_with? not if
                        while dup sl @ strlist_len < if sl @ over strlist_get "end" streq not else 0 end do 1 + end
                    end
                    with e in
                        e @ 1 +
                        while dup sl @ strlist_len < if sl @ over strlist_get marker? else 0 end do 1 + end
                        with after in
                            0 e @ 1 + after @ range sl @ swap strlist_get marker? 1 == or end
                            if
                                i @ after @ range
                                    sl @ swap strlist_get
                                    with xa xn in sb @ xa @ xn @ strbuf_append 10 strbuf_append_char sb swap ! end
                                end
                                la @ 5 + ln @ 5 - 32 index_of_byte dup 0 < if drop ln @ 5 - end
                                la @ 5 + swap names @ -rot 1 smap_set names swap !
                            end
                            i after @ !
                        end
                    end
                else
                    # (a line naming one of them: a call at the top level)
                    ln @ 0 > if names @ la @ ln @ smap_has? nip else 0 end if
                        sb @ la @ ln @ strbuf_append 10 strbuf_append_char drop
                    end
                    i i @ 1 + !
                end
            end
        end
        sl @ strlist_free names @ smap_free
        sb @
    end
end

#eval-ready [*] -> [*]
# The eval session made ready for scripts (once): the compile-time words
# of the libraries they use (q( and curry, try, upto and range, global),
# read from the stdlib's files.  Only those: the session's runtime words
# are the editor's own (its word table), so a script's quotations,
# allocations and throws are the editor's; an import in a script would
# make copies with state of their own.
word eval-ready
    g_eval_ready @ if ret end
    g_eval_ready 1 !
    # (no tree: the library's own, scripts without its compile-time words)
    "stdlib/core.sl" root-file 2dup is_file? -rot str_free not if
        "no L2 tree found for scripts' imports (set L2_ROOT, or put the tree in ~/.local/share/l2)" say-err ret
    end
    "L2_ROOT" cstr ll_root @ ll_root_n @ cstr 0 setenv drop
    4096 strbuf_new
    "quot.sl" lib-ct-words "except.sl" lib-ct-words "arr.sl" lib-ct-words "gvars.sl" lib-ct-words
    dup strbuf_str eval
    strbuf_free
end

#lib-ct-words [*, sb, name | name_len] -> [* | sb]
# The compile-time words of the stdlib's file appended (ct-words).
word lib-ct-words
    "stdlib" root-file 2swap path_join
    with sb pa pn in
        pa @ pn @ file_read
        if with ta tn in sb @ ta @ tn @ ct-words drop ta @ tn @ str_free end else 2drop end
        pa @ pn @ str_free
        sb @
    end
end

#root-file [*, addr | len] -> [*, addr | len]
# A path in the L2 tree (a new string).
word root-file ll_root @ ll_root_n @ 2swap path_join end

#run-l2 [*, addr | len] -> [*]
# :l2 CODE: the code evaluated, its output shown (and what it left on the
# stack, which goes: [a b c]).
word run-l2
    eval-ready
    # (the code compiled as a quotation and called inside a try, as a
    # map's is: an error it throws is reported.  A try around eval itself
    # would unwind past the library's entry, its state left as in the
    # middle of an eval.  Code a quotation cannot hold, as a definition, is
    # evaluated as it is: the quotation's errors before the capture.)
    2dup l2-quotation
    capture-begin
    depth 3 -
    with a n q0 d in
        q0 @
        dup if
            0
            with q thrown in
                g_script_depth g_script_depth @ 1 + ! g_script_depth @ 1 == if 1 script-timer end
                try q @ qcall g_script_depth g_script_depth @ 1 - ! catch script-error thrown 1 ! end
                g_script_depth @ 0 == if 0 script-timer end
                q @ qfree
                thrown @ if
                    while depth d @ > do drop end
                    capture-end str_free ret
                end
            end
        else
            drop a @ n @ eval
        end
        depth d @ - 0 max
        with left in
            left @ 0 > if left @ left-text puts end
        end
        capture-end l2_eval_last_failed show-output
    end
end

#l2-quotation [*, addr | len] -> [* | q]
# The code compiled as a quotation (eval'd "q( CODE )"; its errors not
# shown), or 0 when it cannot be one.
word l2-quotation
    with a n in
        "q( " a @ n @ str_cat 2dup "\n)" str_cat 2swap str_free
        with qa qn in
            capture-begin depth
            with d in
                qa @ qn @ eval
                capture-end str_free
                qa @ qn @ str_free
                # (the quotation alone, when it compiled)
                depth d @ 1 + == l2_eval_last_failed not and if ret end
                while depth d @ > do drop end
                0
            end
        end
    end
end

#left-text [*, ... | n] -> [*, addr | len]
# The n cells under n, taken off the stack, as "[a b c]" (the deepest
# first; a new string).
word left-text
    dup da_new
    with n arr in
        n @ upto drop arr swap push end
        64 strbuf_new 91 strbuf_append_char
        arr @ da_len upto
            dup if swap 32 strbuf_append_char swap end
            arr @ da_len 1 - swap - arr @ swap da_get strbuf_append_int
        end
        93 strbuf_append_char strbuf_detach
        arr @ da_free
    end
end

#source [*, addr | len] -> [* | ok]
# The file evaluated (:source, init.sl, a plugin): 1 when it ran, its
# output shown.
word source
    eval-ready
    with a n in
        # (what it registered before taken away, and again when it fails)
        a @ n @ owner-key
        with ka kn in
            ka @ kn @ unload-owner drop
            g_owner @ g_owner_n @
            with oa on in
                g_owner ka @ ! g_owner_n kn @ !
                capture-begin
                l2_words_mark
                a @ n @ eval_file
                # (its words: taken away with the rest of what it did)
                l2_words_mark 2dup < if
                    swap OW_WORDS swap "" 0 0 own 64 + swap !
                else
                    2drop
                end
                capture-end l2_eval_last_failed
                g_owner oa @ ! g_owner_n on @ !
                with outa outn failed in
                    failed @ if ka @ kn @ unload-owner drop end
                    ka @ kn @ str_free
                    failed @ outn @ 0 == and if "error in " a @ n @ str_cat say-err-str outa @ outn @ str_free 0 ret end
                    outa @ outn @ failed @ show-output
                    failed @ not
                end
            end
        end
    end
end

#ex-unload [*] -> [*]
# :unload FILE: what the script registered taken away.
word ex-unload
    ex-arg dup 0 == if 2drop "unload: a file" say-err ret end
    owner-key
    with ka kn in
        ka @ kn @ unload-owner
        dup 0 == if drop "unload: nothing of " ka @ kn @ str_cat say-err-str ka @ kn @ str_free ret end
        int>str " registrations taken away" str_cat say-str
        ka @ kn @ str_free
    end
end

#script-error [* | err] -> [*]
# An error a script threw: reported.
word script-error
    err_msg "script: " 2swap str_cat say-err-str
end

#script-call [* | q] -> [*]
# A script's quotation run: what it prints shown, an error it throws
# reported, and what it leaves on the stack dropped.
word script-call
    # (one inside another, as a map that types its own keys: 50 deep at most)
    g_script_depth @ 50 >= if drop "scripts nested too deep (a map that types its own keys?)" say-err ret end
    capture-begin depth
    with q d in
        g_script_depth g_script_depth @ 1 + !
        g_script_depth @ 1 == if 1 script-timer end
        try q @ qcall g_script_depth g_script_depth @ 1 - ! catch script-error end
        g_script_depth @ 0 == if 0 script-timer end
        while depth d @ > do drop end
        capture-end
        with oa on in on @ if oa @ on @ 0 show-output else oa @ on @ str_free end end
    end
end

#script-q [* | q] -> [* | q]
# The quotation run as script-call runs it (for a map or a command).
word script-q with sq in q( sq | sq @ script-call ) end end

# ---------------------------------------------------------------------------
#  Scripting: the words a script calls (:help api lists this section's)
# ---------------------------------------------------------------------------

#nmap [*, notation, notation_len | q] -> [*]
# Maps the keys (as "<C-x>gq") in normal mode to the quotation.
word nmap with a n q in KM_NORMAL a @ n @ q @ script-q key-map end end

#vmap [*, notation, notation_len | q] -> [*]
# Maps the keys in visual mode to the quotation.
word vmap with a n q in KM_VISUAL a @ n @ q @ script-q key-map end end

#omap [*, notation, notation_len | q] -> [*]
# Maps the keys to a motion (in normal and visual mode, and after an
# operator): the quotation leaves the position to go to, -1 for none.
word omap with a n q in KM_MOTION a @ n @ q @ key-map end end

#mode-define [*, name | name_len] -> [*]
# A mode of the script's: the keys mapped in it (mode-map) first, the others
# as in normal mode; Esc leaves it.  A name defined again is the same mode.
word mode-define
    with a n in
        g_umodes @ a @ n @ smap_has? nip if ret end
        g_umodes @ a @ n @ g_maps @ da_len smap_set g_umodes swap !
        g_maps 64 smap_new push g_prefs 64 smap_new push
    end
end

#mode-km [*, name | name_len] -> [* | keymap]
# A script's mode's keymap (an error, thrown, for a name none defined).
word mode-km
    with a n in
        g_umodes @ a @ n @ smap_get rot drop if ret end
        drop "no mode " a @ n @ str_cat throw_msg 0
    end
end

#mode-map [*, mode, mode_len, notation, notation_len | q] -> [*]
# Maps the keys in a script's mode (mode-define) to the quotation.
word mode-map
    with ma mn a n q in ma @ mn @ mode-km a @ n @ q @ script-q key-map end
end

#mode-enter [*, name | name_len] -> [*]
# Into a script's mode, from normal mode (visual mode's selection ends).
word mode-enter
    2dup mode-km
    with a n km in
        visual-end
        g_mode @ M_INSERT == if g_mode M_NORMAL ! clamp-normal end
        g_umode km @ !
        g_umode_label @ strbuf_reset "-- " strbuf_append a @ n @ strbuf_append " --" strbuf_append drop
    end
end

#mode-leave [*] -> [*]
# Out of a script's mode, back to normal mode.
word mode-leave g_umode 0 ! end

#keys [*, notation | notation_len] -> [*]
# The keys (written as nmap reads them) handled as if typed.
word keys
    parse-keys
    with ks in
        ks @ da_len upto ks @ swap da_get handle end
        ks @ da_free
    end
end

#mode [*] -> [*, addr | len]
# The mode the editor is in: normal, insert, visual, visual-line, command,
# or a script's mode's name.
word mode
    g_umode @ if g_umode_label @ strbuf_str 6 - swap 3 + swap ret end
    g_mode @ M_INSERT == if "insert" ret end
    g_mode @ M_VISUAL == if "visual" ret end
    g_mode @ M_VLINE == if "visual-line" ret end
    g_mode @ M_VBLOCK == if "visual-block" ret end
    g_mode @ M_CMD == if "command" ret end
    "normal"
end

#command [*, name, name_len | q] -> [*]
# Defines :NAME (cmd-arg is what follows it).
word command with a n q in a @ n @ q @ script-q cmd-define end end

#on [*, event, event_len | q] -> [*]
# Runs the quotation on the event, in the window it happens in: "write"
# (after a buffer is written), "open" (a file's buffer shown the first
# time; at start, after the scripts, the first file's).
word on
    script-q
    with ea en q in
        24 halloc
        with h in
            ea @ en @ str_copy h @ 8 + swap ! h @ swap !
            h @ 16 + q @ !
            g_hooks @ 0 == if g_hooks 8 da_new ! end
            g_hooks h @ push
            g_owner @ if OW_HOOK 0 "" 0 h @ own drop end
        end
    end
end

#pane [*, name, name_len, text | text_len] -> [*]
# A window above with a buffer of the text (a copy), named.
word pane
    with na nn ta tn in
        ta @ tn @ tb_from buf-new
        with b in
            b @ Buf.tb@ tb_mark_saved
            na @ nn @ str_copy b @ swap Buf.namen! b @ swap Buf.name!
            NK_ROWS b @ win-split
        end
    end
end

#run [*, cmd | cmd_len] -> [*]
# The shell's command (sh -c) in a terminal's window above (as :term CMD).
word run
    2dup sh-cmd -rot "[term] " 2swap str_cat term-start-named
end

#cmd-arg [*] -> [*, addr | len]
# The argument of the command being run (a part of the command line).
word cmd-arg ex-arg end

#after [*, ms | q] -> [*]
# Runs the quotation once, ms milliseconds from now (on a terminal; at
# once without one).
word after
    script-q
    with ms sq in
        g_headless @ if sq @ qcall ret end
        g_owner @ if OW_TIMER 0 "" 0 0 own else 0 end
        with r in
            g_loop @ ms @ 0 q( sq r | drop r @ if r @ 64 + 0 ! end sq @ qcall draw g_scr @ tui_render ) ev_timer
            r @ if r @ 64 + swap ! else drop end
        end
    end
end

#message [*, addr | len] -> [*]
# Shows the text under the windows.
word message say end

#error [*, addr | len] -> [*]
# Shows the text under the windows, as an error.
word error say-err end

#popup [*, addr | len] -> [*]
# Shows the text in a box over the windows, until the next key.
word popup g_popup @ strbuf_reset -rot strbuf_append drop end

#cursor [*] -> [* | pos]
# The cursor's byte offset in the text.
word cursor cpos end

#cursor! [* | pos] -> [*]
# Moves the cursor (kept in the text, on a character's first byte).
word cursor!
    0 max tlen min
    with p in
        p @ tlen < if
            p @ 4 - 0 max
            with st in
                ctb st @ p @ st @ - 1 + tb_slice
                with a n in
                    p a @ n @ 1 - char-start-at st @ + !
                    a @ n @ str_free
                end
            end
        end
        p @ cpos!
    end
    set-want
end

#insert [*, addr | len] -> [*]
# Inserts the text at the cursor (which goes after it).
word insert with a n in cpos a @ n @ ins cpos n @ + cpos! end end

#delete [*, pos | len] -> [*]
# Deletes len bytes from pos.
word delete del end

#buf-text [*] -> [*, addr | len]
# The text (a new string).
word buf-text ctb tb_text end

#line-text [* | line] -> [*, addr | len]
# The line's text (from 0; a new string).
word line-text ltext end

#line-count [*] -> [* | n]
# The number of lines.
word line-count nlines end

#cur-line [*] -> [* | line]
# The cursor's line (from 0).
word cur-line cline end

#buf-path [*] -> [*, addr | len]
# The buffer's file ("" for none).
word buf-path ctb tb_path end

#key-doc [*, mode, mode_len, notation, notation_len, text | text_len] -> [*]
# Describes keys a script maps, for :help: the mode is "normal", "visual",
# "motion" or a script's mode's name.
word key-doc
    with ma mn a n ta tn in
        ma @ mn @ mode-keymap a @ n @ key-enc-of
        with km ea en in
            km @ ea @ en @ ta @ tn @ user-doc!
            ea @ en @ str_free
        end
    end
end

#command-doc [*, name, name_len, text | text_len] -> [*]
# Describes a : command a script defines, for :help.
word command-doc
    with a n ta tn in -1 a @ n @ ta @ tn @ user-doc! end
end

#mode-keymap [*, name | name_len] -> [* | keymap]
# The keymap of a mode: normal, visual, motion, or a script's (an error,
# thrown, for another name).
word mode-keymap
    2dup "normal" streq if 2drop KM_NORMAL ret end
    2dup "visual" streq if 2drop KM_VISUAL ret end
    2dup "motion" streq if 2drop KM_MOTION ret end
    mode-km
end

# ---------------------------------------------------------------------------
#  Configuration: init.sl and the plugins
# ---------------------------------------------------------------------------

#config-path [*, name | name_len] -> [*, addr | len]
# A file in lev's configuration directory: $XDG_CONFIG_HOME/lev/NAME, else
# ~/.config/lev/NAME (a new string; "" with neither set).
word config-path
    with na nn in
        "XDG_CONFIG_HOME" getenv drop dup 0 > if
            "lev" path_join
        else
            2drop "HOME" getenv drop dup 0 == if 2drop "" str_copy ret end
            ".config/lev" path_join
        end
        2dup na @ nn @ path_join 2swap str_free
    end
end

#load-init [*] -> [*]
# The configuration: -u's file, else $LEV_INIT or init.sl in the
# configuration directory, then its plugins/*.sl (in name order).
word load-init
    g_init @ if
        g_init @ g_init_n @ "NONE" streq if ret end
        g_init @ g_init_n @ source drop ret
    end
    "LEV_INIT" getenv drop dup 0 > if str_copy else 2drop "init.sl" config-path end
    with ia in_ in
        ia @ in_ @ is_file? if ia @ in_ @ source drop end
        ia @ in_ @ str_free
    end
    "plugins" config-path
    with da dn in
        da @ dn @ is_dir? if
            da @ dn @ listdir
            dup 0 >= if
                strlist_new
                with dl names in
                    dl @ dl_len upto
                        dl @ swap dl_name
                        2dup ".sl" ends_with? if names @ -rot strlist_push names swap ! else 2drop end
                    end
                    names @ strlist_sort names swap !
                    names @ strlist_len upto
                        names @ swap strlist_get da @ dn @ 2swap path_join
                        2dup source drop str_free
                    end
                    names @ strlist_free dl @ dl_free
                end
            else
                drop
            end
        end
        da @ dn @ str_free
    end
end

# ---------------------------------------------------------------------------
#  Help (:help, F1)
# ---------------------------------------------------------------------------
#
# The help is a buffer of the topic's text, in the window it took over: q
# shows what the window showed before, as it was.  The listings of the
# keys and the commands are made from the keymaps and the command table as
# they are (what define-key-docs and define-command-docs say of them, and
# what a script says of its own, key-doc and command-doc); the list of the
# words a script calls is made from lev's own source.

const HELP_COL 22               # where a listing's descriptions start
const HELP_WIDTH 76             # and where its lines end

#help? [* | buf] -> [* | flag]
# Whether the buffer is the help's.
word help? g_help @ == end

#help-snapshot [*] -> [*]
# The keymaps and the : commands as lev starts with them, so that the help
# tells the keys and commands a script changed.
word help-snapshot
    KM_COUNT da_new g_defkeys swap !
    KM_COUNT upto g_defkeys g_maps @ rot da_get smap-clone push end
    g_cmds @ smap-clone g_defcmds swap !
end

#smap-clone [* | sm] -> [* | copy]
# A new map of the same keys and values (the values not copied).
word smap-clone 64 smap_new swap q( smap_set ) smap_each end

#key-default? [*, keymap, key | key_len] -> [* | flag]
# Whether the keymap's key (keys-enc's) does what it did at start.
word key-default?
    with km a n in
        km @ g_defkeys @ da_len >= if 0 ret end
        g_defkeys @ km @ da_get a @ n @ smap_get rot drop not if drop 0 ret end
        g_maps @ km @ da_get a @ n @ smap_get rot drop not if 2drop 0 ret end
        ==
    end
end

#cmd-default? [*, name | name_len] -> [* | flag]
# Whether the : command is the one lev starts with.
word cmd-default?
    with a n in
        g_defcmds @ a @ n @ smap_get rot drop not if drop 0 ret end
        g_cmds @ a @ n @ smap_get rot drop not if 2drop 0 ret end
        ==
    end
end

#key-enc-of [*, notation | notation_len] -> [*, addr | len]
# The keys of the notation as a keymap's key (keys-enc's; a new string).
word key-enc-of parse-keys dup keys-enc rot da_free end

#key-name [* | key] -> [*, addr | len]
# The name key-named reads for a key that is no character of its own ("" for
# the others).
word key-name
    with k in
        k @ TUI_KEY_ESC == if "Esc" ret end
        k @ TUI_KEY_ENTER == if "CR" ret end
        k @ TUI_KEY_TAB == if "Tab" ret end
        k @ TUI_KEY_BACKSPACE == if "BS" ret end
        k @ TUI_KEY_DELETE == if "Del" ret end
        k @ TUI_KEY_INSERT == if "Insert" ret end
        k @ TUI_KEY_UP == if "Up" ret end
        k @ TUI_KEY_DOWN == if "Down" ret end
        k @ TUI_KEY_LEFT == if "Left" ret end
        k @ TUI_KEY_RIGHT == if "Right" ret end
        k @ TUI_KEY_HOME == if "Home" ret end
        k @ TUI_KEY_END == if "End" ret end
        k @ TUI_KEY_PGUP == if "PageUp" ret end
        k @ TUI_KEY_PGDN == if "PageDown" ret end
        k @ TUI_KEY_BACKTAB == if "S-Tab" ret end
        k @ 32 == if "Space" ret end
        ""
    end
end

#key-notation [*, sb | key] -> [* | sb]
# The key appended as the help shows it: <C-w>, <CR>, <F1>, <A-x>,
# <C-Down>, <S-F5>, a character as itself.
word key-notation
    with sb k in
        k @ 16777215 band
        with b in
            # (its modifiers, then its name)
            k @ TUI_MOD_CTRL band k @ TUI_MOD_ALT band or k @ TUI_MOD_SHIFT band or
            b @ key-name nip 0 > or b @ 32 < or b @ TUI_KEY_F1 >= b @ TUI_KEY_F12 <= and or
            not if
                8 alloc
                with buf in
                    sb @ buf @ buf @ b @ utf8_encode strbuf_append
                    buf @ 8 free
                end
                ret
            end
            sb @ 60 strbuf_append_char
            k @ TUI_MOD_CTRL band if "C-" strbuf_append end
            k @ TUI_MOD_ALT band if "A-" strbuf_append end
            k @ TUI_MOD_SHIFT band if "S-" strbuf_append end
            b @ key-name
            with na nn in
                nn @ if na @ nn @ strbuf_append 62 strbuf_append_char ret end
            end
            b @ TUI_KEY_F1 >= b @ TUI_KEY_F12 <= and if
                70 strbuf_append_char b @ TUI_KEY_F1 - 1 + strbuf_append_int 62 strbuf_append_char ret
            end
            b @ 32 < if
                "C-" strbuf_append b @ 27 < if b @ 96 + else b @ 64 + end strbuf_append_char
                62 strbuf_append_char ret
            end
            8 alloc
            with buf in
                buf @ buf @ b @ utf8_encode strbuf_append
                buf @ 8 free
            end
            62 strbuf_append_char
        end
    end
end

#enc-notation [*, sb, key | key_len] -> [* | sb]
# A keymap's key (keys-enc's) appended as the help shows its keys.
word enc-notation
    44 split_char
    with sb parts in
        parts @ strlist_len upto
            parts @ swap strlist_get parse_int if sb @ swap key-notation drop else drop end
        end
        parts @ strlist_free
        sb @
    end
end

#sb-spaces [*, sb | n] -> [* | sb]
# n spaces appended (none for n below 1).
word sb-spaces
    with sb n in
        n @ 0 max upto drop sb @ 32 strbuf_append_char drop end
        sb @
    end
end

#help-wrap [*, sb, text, text_len | col] -> [* | sb]
# The text wrapped to the columns from col to HELP_WIDTH: its first row
# where sb is, the others indented to col; a newline after it.
word help-wrap
    with sb ta tn c in
        ta @ tn @ HELP_WIDTH c @ - 24 max tui_wrap_text
        with wa wn in
            wa @ wn @ 10 split_char
            with rows in
                rows @ strlist_len upto
                    with i in
                        i @ 0 > if sb @ 10 strbuf_append_char c @ sb-spaces drop end
                        sb @ rows @ i @ strlist_get strbuf_append drop
                    end
                end
                rows @ strlist_free
            end
            wa @ wn @ str_free
        end
        sb @ 10 strbuf_append_char
    end
end

#help-row [*, sb, left, left_len, text | text_len] -> [* | sb]
# A listing's line: the left part (keys, a command) indented two columns,
# the text from HELP_COL (or two columns after a longer left part).
word help-row
    with sb la ln ta tn in
        sb @ "  " strbuf_append la @ ln @ strbuf_append drop
        tn @ 0 == if sb @ 10 strbuf_append_char ret end
        la @ ln @ tui_width 2 +
        with w in
            w @ 2 + HELP_COL max
            with c in
                sb @ c @ w @ - sb-spaces ta @ tn @ c @ help-wrap
            end
        end
    end
end

#help-anchor [*, sb, prefix, prefix_len, key | key_len] -> [* | sb]
# While a topic is made for a lookup (g_help_anchors): the key, after its
# prefix (k for a keymap's key, : for a command, @ for a script's word), is
# on the line sb is at, unless an earlier line has it.
word help-anchor
    with sb pa pn a n in
        g_help_anchors @ 0 == if sb @ ret end
        pa @ pn @ a @ n @ str_cat
        with ka kn in
            g_help_anchors @ ka @ kn @ smap_has? nip not if
                g_help_anchors @ ka @ kn @ sb @ strbuf_str 10 count_byte smap_set drop
            end
            ka @ kn @ str_free
        end
        sb @
    end
end

#first-word [*, addr | len] -> [*, addr | len]
# The text up to its first space (a part of it).
word first-word 2dup 32 index_of_byte dup 0 < if drop else nip end end

#word-in? [*, list, list_len, word | word_len] -> [* | flag]
# Whether the word is one of the list's (words between spaces).
word word-in?
    2swap split_ws
    with a n sl in
        0 sl @ strlist_len upto sl @ swap strlist_get a @ n @ streq or end
        sl @ strlist_free
    end
end

#user-doc-key [*, keymap, key | key_len] -> [*, addr | len]
# The name a script's description goes by in g_userdocs: the keymap (-1 for
# a command), a colon, the keys or the name (a new string).
word user-doc-key
    with km a n in km @ int>str ":" str_cat 2dup a @ n @ str_cat 2swap str_free end
end

#user-doc! [*, keymap, key, key_len, text | text_len] -> [*]
# A script's description of the keys (a copy kept; the one before freed).
word user-doc!
    with km a n ta tn in
        g_userdocs @ 0 == if 16 smap_new g_userdocs swap ! end
        km @ a @ n @ user-doc-key
        with ka kn in
            g_userdocs @ ka @ kn @ smap_get rot drop if strbuf_free else drop end
            g_userdocs @ ka @ kn @ tn @ 1 + strbuf_new ta @ tn @ strbuf_append smap_set drop
            ka @ kn @ str_free
        end
    end
end

#user-doc [*, keymap, key | key_len] -> [*, addr | len]
# A script's description of the keys (key-doc), or of a command (keymap
# -1, command-doc); "" for none.
word user-doc
    user-doc-key
    with a n in
        g_userdocs @ dup if a @ n @ smap_get rot drop else 0 end
        a @ n @ str_free
        if strbuf_str else drop "" end
    end
end

#owner-of [*, kind, keymap, key, key_len | q] -> [*, addr | len]
# The file of the script whose map or command (OW_MAP, OW_CMD) the
# quotation is, "" for none (lev's own, or one :l2 made).
word owner-of
    with k km a n q in
        g_owned @ da_len
        while dup 0 > do
            1 -
            g_owned @ over da_get
            with r in
                r @ 16 + @ k @ == r @ 56 + @ q @ == and
                k @ OW_CMD == r @ 24 + @ km @ == or and
                r @ 32 + @ r @ 40 + @ a @ n @ streq and
                if drop r @ @ r @ 8 + @ path_base_of ret end
            end
        end
        drop ""
    end
end

#help-other-text [*, kind, keymap, key | key_len] -> [*, addr | len]
# What the help says of a key (OW_MAP) or a command (OW_CMD) no description
# of lev's covers: the script's description and its file (a new string).
word help-other-text
    with k km a n in
        k @ OW_CMD == if -1 else km @ end a @ n @ user-doc
        k @ OW_CMD == if g_cmds @ else g_maps @ km @ da_get end a @ n @ smap_get rot drop drop
        with da dn q in
            k @ km @ a @ n @ q @ owner-of
            with oa on in
                64 strbuf_new da @ dn @ strbuf_append
                on @ if
                    dn @ if 32 strbuf_append_char end
                    "(" strbuf_append oa @ on @ strbuf_append ")" strbuf_append
                end
                dup strbuf_len 0 == if "(no description)" strbuf_append end
                strbuf_detach
            end
        end
    end
end

#help-unseen [*, sl, seen, key, key_len | value] -> [*, sl | seen]
# smap_each's word for the keys or commands a listing did not show: the
# key added to sl unless seen has it.
word help-unseen
    drop
    with sl seen a n in
        seen @ a @ n @ smap_has? nip not if sl @ a @ n @ strlist_push sl swap ! end
        sl @ seen @
    end
end

#help-others [*, sb, kind, keymap, map | seen] -> [* | sb]
# The keys (OW_MAP, of the keymap) or the commands (OW_CMD) of the map
# that the listing did not show (seen has those), in order, under a heading
# (but a script's mode's): a script's, or ones without a description.
word help-others
    with sb k km sm seen in
        strlist_new seen @ sm @ q( help-unseen ) smap_each drop
        strlist_new
        with keys rows in
            # (each one's row: what it shows, a tab, the key)
            keys @ strlist_len upto
                keys @ swap strlist_get
                with a n in
                    32 strbuf_new
                    k @ OW_CMD == if 58 strbuf_append_char a @ n @ strbuf_append else a @ n @ enc-notation end
                    9 strbuf_append_char a @ n @ strbuf_append strbuf_detach
                    rows @ -rot strlist_push rows swap !
                end
            end
            rows @ strlist_sort drop
            # (a script's mode's keys: all of them its own, under its heading)
            rows @ strlist_len k @ OW_CMD == km @ KM_COUNT < or and if
                sb @ k @ OW_CMD == if "\nOTHER COMMANDS: A SCRIPT'S, OR WITHOUT A DESCRIPTION\n" else "\nOTHER KEYS: A SCRIPT'S, OR WITHOUT A DESCRIPTION\n" end strbuf_append drop
            end
            rows @ strlist_len upto
                rows @ swap strlist_get
                2dup 9 index_of_byte
                with ra rn t in
                    ra @ t @ + 1 + rn @ t @ - 1 -
                    with ea en in
                        sb @ k @ OW_CMD == if ":" else "k" end ea @ en @ help-anchor
                        ra @ t @ k @ km @ ea @ en @ help-other-text
                        with ta tn in ta @ tn @ help-row drop ta @ tn @ str_free end
                    end
                    ra @ rn @ str_free
                end
            end
            rows @ strlist_free keys @ strlist_free
        end
        sb @
    end
end

#help-key-line [*, sb, rec | seen] -> [* | sb]
# A line of doc-key's record: its keys that do what they did at start
# (each put in seen) and what they do, when there is one; or a heading.
word help-key-line
    with sb r seen in
        r @ 16 + @ 0 == if
            sb @ 10 strbuf_append_char r @ 24 + @ r @ 32 + @ strbuf_append 10 strbuf_append_char ret
        end
        32 strbuf_new
        r @ 8 + @ r @ 16 + @ split_ws
        with ks parts in
            parts @ strlist_len upto
                parts @ swap strlist_get key-enc-of
                with ea en in
                    r @ @ ea @ en @ key-default? if
                        seen @ ea @ en @ 1 smap_set drop
                        sb @ "k" ea @ en @ help-anchor drop
                        ks @ strbuf_len if ks @ 32 strbuf_append_char drop end
                        ks @ ea @ en @ enc-notation drop
                    end
                    ea @ en @ str_free
                end
            end
            parts @ strlist_free
            ks @ strbuf_len if sb @ ks @ strbuf_str r @ 24 + @ r @ 32 + @ help-row drop end
            ks @ strbuf_free
        end
        sb @
    end
end

#help-keys [*, sb | keymap] -> [* | sb]
# The keymap's keys listed: the ones described (doc-key) in their order,
# then the others.
word help-keys
    with sb km in
        64 smap_new
        with seen in
            g_keydocs @ da_len upto
                g_keydocs @ swap da_get
                dup @ km @ == if sb @ swap seen @ help-key-line drop else drop end
            end
            sb @ OW_MAP km @ g_maps @ km @ da_get seen @ help-others drop
            seen @ smap_free
        end
        sb @
    end
end

#help-keys-of [*, sb, keymap, list | list_len] -> [* | sb]
# The lines of the keymap's listing whose first keys are the list's (words
# between spaces), without the headings.
word help-keys-of
    with sb km la ln in
        64 smap_new
        with seen in
            g_keydocs @ da_len upto
                g_keydocs @ swap da_get
                with r in
                    r @ @ km @ == r @ 16 + @ 0 > and if
                        la @ ln @ r @ 8 + @ r @ 16 + @ first-word word-in? if sb @ r @ seen @ help-key-line drop end
                    end
                end
            end
            seen @ smap_free
        end
        sb @
    end
end

#help-cmd-line [*, sb, rec | seen] -> [* | sb]
# A line of doc-cmd's record: its form when its commands are the ones lev
# starts with (each put in seen); the names left, when some are a script's;
# or a heading.
word help-cmd-line
    with sb r seen in
        r @ 8 + @ 0 == if
            sb @ 10 strbuf_append_char r @ 32 + @ r @ 40 + @ strbuf_append 10 strbuf_append_char ret
        end
        32 strbuf_new 0 r @ @ r @ 8 + @ split_ws
        with ls shown parts in
            parts @ strlist_len upto
                parts @ swap strlist_get
                with a n in
                    # (! is read by the command line itself)
                    a @ n @ cmd-default? a @ n @ "!" streq or if
                        seen @ a @ n @ 1 smap_set drop
                        sb @ ":" a @ n @ help-anchor drop
                        ls @ strbuf_len if ls @ 32 strbuf_append_char drop end
                        ls @ 58 strbuf_append_char a @ n @ strbuf_append drop
                        shown shown @ 1 + !
                    end
                end
            end
            shown @ parts @ strlist_len == if ls @ strbuf_reset r @ 16 + @ r @ 24 + @ strbuf_append drop end
            shown @ if sb @ ls @ strbuf_str r @ 32 + @ r @ 40 + @ help-row drop end
            parts @ strlist_free ls @ strbuf_free
        end
        sb @
    end
end

#help-cmds [* | sb] -> [* | sb]
# The : commands listed: the ones described (doc-cmd) in their order, then
# the others.
word help-cmds
    64 smap_new
    with sb seen in
        g_cmddocs @ da_len upto sb @ g_cmddocs @ rot da_get seen @ help-cmd-line drop end
        sb @ OW_CMD 0 g_cmds @ seen @ help-others drop
        seen @ smap_free
        sb @
    end
end

#help-cmds-of [*, sb, list | list_len] -> [* | sb]
# The lines of the commands' listing whose first names are the list's.
word help-cmds-of
    with sb la ln in
        64 smap_new
        with seen in
            g_cmddocs @ da_len upto
                g_cmddocs @ swap da_get
                with r in
                    r @ 8 + @ if
                        la @ ln @ r @ @ r @ 8 + @ first-word word-in? if sb @ r @ seen @ help-cmd-line drop end
                    end
                end
            end
            seen @ smap_free
        end
        sb @
    end
end

# ---------------------------------------------------------------------------
#  Help: the topics
# ---------------------------------------------------------------------------

#help-topic-add [*, name, name_len, line, line_len | word] -> [*]
# A topic: its name, its line on the index, the word that makes its text
# ([* | sb] -> [* | sb]).
word help-topic-add
    40 halloc
    with na nn la ln w r in
        r @ na @ ! r @ 8 + nn @ ! r @ 16 + la @ ! r @ 24 + ln @ ! r @ 32 + w @ !
        g_help_topics r @ push
    end
end

#define-help-topics [*] -> [*]
# The help's topics, in the index's order.
word define-help-topics
    16 da_new g_help_topics swap !
    "index" "this list" &help-index help-topic-add
    "modes" "normal, insert, visual mode, the command line" &help-modes help-topic-add
    "normal" "the keys of normal mode" &help-normal help-topic-add
    "motions" "the motions and the text objects" &help-motions help-topic-add
    "visual" "the keys of visual mode" &help-visual help-topic-add
    "insert" "the keys of insert mode" &help-insert help-topic-add
    "cursors" "more than one cursor: Ctrl-N, Ctrl-Down, :mcall" &help-cursors help-topic-add
    "windows" "windows and buffers: Ctrl-W, :sp, :vs, :b" &help-windows help-topic-add
    "files" "lev's arguments, files, changes on disk, recovery copies, sessions" &help-files help-topic-add
    "registers" "registers and the clipboard" &help-registers help-topic-add
    "commands" "the : commands, ranges, the command line's keys" &help-commands help-topic-add
    "options" ":set, and the options as they are now" &help-options help-topic-add
    "l2" "L2 files: the stack, K, gd, the checks, :rename, :fmt" &help-l2 help-topic-add
    "lsp" "language servers: diagnostics, K, gd, completion, :rename, :action, :fmt, hints" &help-lsp help-topic-add
    "terminals" "programs in windows: :term, :repl, :run, :test, :db" &help-terminals help-topic-add
    "scripting" "init.sl, :source, :l2, maps, commands, hooks, modes" &help-scripting help-topic-add
    "api" "the words a script calls" &help-api help-topic-add
end

#help-topic [*, name | name_len] -> [* | topic]
# The topic of the name, 0 for none.
word help-topic
    with a n in
        g_help_topics @ da_len upto
            g_help_topics @ swap da_get
            dup @ over 8 + @ a @ n @ streq if ret end
            drop
        end
        0
    end
end

#help-topic-prefix [*, text | text_len] -> [* | topic]
# The one topic whose name starts with the text, 0 for none or more.
word help-topic-prefix
    0 0
    with a n found count in
        g_help_topics @ da_len upto
            g_help_topics @ swap da_get
            dup @ over 8 + @ a @ n @ starts_with? if found swap ! count count @ 1 + ! else drop end
        end
        count @ 1 == if found @ else 0 end
    end
end

#help-text [* | topic] -> [*, addr | len]
# The topic's text (a new string): a line naming it, then its word's.
word help-text
    with r in
        4096 strbuf_new "lev help: " strbuf_append r @ @ r @ 8 + @ strbuf_append
        "      |index|  q closes the help\n\n" strbuf_append
        r @ 32 + @ call
        strbuf_detach
    end
end

#help-index [* | sb] -> [* | sb]
# The index topic's text: what lev is, the help's keys, the topics.
word help-index
    "LEV

lev is a modal text editor, written in L2 and for L2: vi's keys, windows,
L2 files highlighted, analysed as they are typed and checked when written,
programs in windows, and scripts in L2 that call the editor's own words.

THIS HELP
" strbuf_append
    "<CR>" "the topic of the link (a name between bars) at the cursor, or of the line's first" help-row
    "<Tab> <S-Tab>" "the next link, the one before" help-row
    "<C-o>" "back to the topic before" help-row
    "q <Esc> :q" "the help closed: the window shows what it showed, as it was" help-row
    "/ ? n N" "search, as in any buffer (the other motions too)" help-row
    "
:help TOPIC shows a topic (the start of its name will do).  :help KEYS
goes to the line of a key of normal mode, a motion or a key of visual
mode (:help dd, :help gU, :help <C-w>), :help :NAME to a command's
(:help :w), :help WORD to a word a script calls (:help cursor!).  The
keys are written as nmap reads them: <C-w> is Ctrl-W, <CR> Enter, <Esc>,
<Tab>, <BS> Backspace, <Up>, <F1>, <A-x> Alt-x, <Space>.

TOPICS
" strbuf_append
    g_help_topics @ da_len upto
        g_help_topics @ swap da_get
        with r in
            r @ @ r @ 8 + @ "index" streq not if
                64 strbuf_new 124 strbuf_append_char r @ @ r @ 8 + @ strbuf_append 124 strbuf_append_char strbuf_detach
                with la ln in la @ ln @ r @ 16 + @ r @ 24 + @ help-row la @ ln @ str_free end
            end
        end
    end
end

#help-modes [* | sb] -> [* | sb]
# The modes topic's text, the scripts' modes' keys after it.
word help-modes
    "MODES

lev's modes are vi's.  The last row shows the mode when it is not normal
mode (-- INSERT --, -- VISUAL --, -- VISUAL LINE --, a script's mode's
-- NAME --), and, at its right, the keys of a command half typed.

" strbuf_append
    "normal" "the keys move the cursor and run commands; a count before one repeats it (3j, 2dd): see |normal| and |motions|" help-row
    "insert" "i a I A o O (and c s S C) start it: the keys type text, <Esc> goes back to normal mode: see |insert|" help-row
    "visual" "v selects characters, V lines; the motions move the selection's end, an operator acts on it: see |visual|" help-row
    "command line" ": (and / ? for a search) types a line at the bottom, <CR> runs it, <Esc> cancels it: see |commands|" help-row
    "a script's mode" "a script defines modes (mode-define): their keys first, then normal mode's; <Esc> leaves one: see |scripting|" help-row
    "a terminal" "in a program's window, insert mode types to the program: see |terminals|" help-row
    "
<Esc> in normal mode forgets a count, an operator or a register half
typed.  On a terminal, <C-z> in normal mode suspends lev (fg brings it
back).
" strbuf_append
    help-umodes
end

#help-umodes [* | sb] -> [* | sb]
# The keys of the scripts' modes, under a heading each.
word help-umodes
    strlist_new g_umodes @ q( help-umode-name ) smap_each strlist_sort
    with sb names in
        names @ strlist_len upto
            names @ swap strlist_get
            with a n in
                sb @ "\nTHE SCRIPT'S MODE " strbuf_append a @ n @ strbuf_append 10 strbuf_append_char drop
                g_umodes @ a @ n @ smap_get rot drop drop
                1 smap_new
                with km seen in
                    sb @ OW_MAP km @ g_maps @ km @ da_get seen @ help-others drop
                    seen @ smap_free
                end
            end
        end
        names @ strlist_free
        sb @
    end
end

#help-umode-name [*, sl, name, name_len | keymap] -> [* | sl]
# smap_each's word for help-umodes: the mode's name added to sl.
word help-umode-name drop strlist_push end

#help-normal [* | sb] -> [* | sb]
# The normal topic's text: normal mode's keys, from its keymap.
word help-normal
    "NORMAL MODE

The keys move the cursor and run commands.  A count typed before a command
repeats it (3x, 2dd, 5j; 0 after a digit is part of the count), \"{c}
before one names the register it uses, and an operator waits for a
motion or a text object (|motions|; dw, c$, yip), or for itself again:
lines (dd, cc, yy, >>, g~~, gUU).  The motions are normal mode's keys
too.
" strbuf_append
    KM_NORMAL help-keys
    "
NOT IN THE KEYMAP
" strbuf_append
    "1-9, then 0-9" "a count" help-row
    "<Esc>" "forget a count, an operator or a register half typed; leave a script's mode" help-row
    "<C-z>" "suspend lev (on a terminal; fg brings it back)" help-row
    "
In a terminal's window, i a I A o O type to the program and <CR> goes to
the place the line names: see |terminals|.  In this help, q <Esc> <CR>
<Tab> <S-Tab> <C-o> are the help's (|index|).
" strbuf_append
end

#help-motions [* | sb] -> [* | sb]
# The motions topic's text: the motions and text objects, from their keymap.
word help-motions
    "MOTIONS

A motion moves the cursor, in normal and visual mode; after an operator,
the operator acts from the cursor to where the motion goes (dw, d$, y},
>G).  A count repeats the motion (3w, d2j).  With an operator, the motions
that go by lines (j k + - <CR> G gg H M L ') act on whole lines.  A text
object, after an operator or in visual mode, is a thing around the
cursor (diw, ci\", yap, vi().

The jumps (G gg / ? n N * # % { } H M L ' `, :N, gd) are recorded in the
jump list: <C-o> goes back, <Tab> forward again.
" strbuf_append
    KM_MOTION help-keys
end

#help-visual [* | sb] -> [* | sb]
# The visual topic's text: visual mode's keys, from its keymap.
word help-visual
    "VISUAL MODE

v selects characters, V whole lines, from where it started to the cursor;
Ctrl-V a block: the columns between the two on each of their lines ($
takes it to each line's end).  The motions and the text objects
(|motions|) move the cursor, a count before one repeating it.  An
operator acts on the selection and ends visual mode.  I and A insert on
each line of it: what is typed on the first goes on the others when Esc
ends the insert (a block's yank pastes as a block).
" strbuf_append
    KM_VISUAL help-keys
end

#help-cursors [* | sb] -> [* | sb]
# The cursors topic's text.
word help-cursors
    "CURSORS

Every command typed runs at each cursor: motions, operators (c d y > ...),
insert mode (each key typed goes in at all of them), visual mode, p, x,
r, ~, . and counts.  Each cursor has its own selection, column and
unnamed register (a y at each, then a p at each, pastes each one's own
text).  All the changes of a command are one change for u.  The others
are drawn black on cyan, the last row counts them.

<C-n>         in normal mode the word at the cursor selected; again (and
              in visual mode, with the selection's text): another cursor
              on the next place with it (round the end), selected too
<C-x>         the main cursor to the next place instead of this one
<C-p>         the newest cursor let go, the one before it the main one
V or <C-v> then <C-n>
              a cursor on each line of the selection
<C-Down> <C-Up>
              another cursor on the line below, above
Ctrl-click, Alt-click
              a cursor there, or the one there let go
:mcall [RE]   a cursor at each match of the regex (without one: each
              place with the word at the cursor)
<Esc>         in normal mode with nothing typed: one cursor again (an
              Esc first ends visual or insert mode)

The commands that are about the editor, not the text, run once, at the
main cursor: : commands, / and ? searches, u and Ctrl-R, q and @, marks,
folds (z), windows (Ctrl-W), K, gd, gr, the jumps.  Changing the window
or the buffer lets the others go.
" strbuf_append
end

#help-insert [* | sb] -> [* | sb]
# The insert topic's text: insert mode's keys (insert-key's).
word help-insert
    "INSERT MODE

i a I A o O (and c s S C, which delete first) start it: the keys type text
at the cursor, and <Esc> goes back to normal mode.  What was typed is one
change, for u, and . types it again.  A new line is indented as the line
before (autoindent; :set noai turns it off), and an indentation nothing
was typed after goes again.  Text pasted into the terminal is not
indented.  In an L2 file the last row shows the effect of the word before
the cursor.  <C-n> and <C-p> complete the word being typed from the
buffers' words (in an L2 file, also the names the analysis knows), the
candidates in a box under it.

THE KEYS
" strbuf_append
    "<Esc>" "back to normal mode (the cursor one character back)" help-row
    "<CR>" "a new line, indented as this one" help-row
    "<BS> <C-h>" "delete the character before the cursor (at the line's start: join the line to the one above); in an indentation of spaces, with expandtab, back to the tab stop before" help-row
    "<Del>" "delete the character at the cursor (at the line's end: join the next line)" help-row
    "<Tab>" "spaces to the next stop of sw columns (expandtab), or a tab (:set noet)" help-row
    "<C-w>" "delete the word before the cursor" help-row
    "<C-u>" "delete back to the line's first non-blank" help-row
    "<C-r>" "<C-r>{c}: the register's text typed (a-z, \", 0, + * the clipboard)" help-row
    "<C-c>" "as <Esc>" help-row
    "<C-n> <C-p>" "complete the word: the next candidate, the one before (round through what was typed)" help-row
    "<C-y> <C-e>" "while completing: keep the candidate, put back what was typed" help-row
    "<Left> <Right>" "a character left, right" help-row
    "<Up> <Down>" "the line above, below (the column kept)" help-row
    "<Home> <End>" "the line's start, its end" help-row
    "<F1>" "this help (insert mode ends first)" help-row
end

#help-files [* | sb] -> [* | sb]
# The files topic's text: starting lev, files, what keeps work from
# being lost.
word help-files
    "FILES

lev [OPTIONS] [+LINE|+/PAT|+CMD] [FILE|DIR|-]... opens each file in a
buffer, the first in the window:

" strbuf_append
    "-o -O -p" "a window for each file, one above another, side by side, or a tab page each" help-row
    "+LINE +" "the first file at the line, at the last line" help-row
    "+/PAT" "at the pattern's first match" help-row
    "-c CMD, +CMD" "the : command run once the files are open (more than one: in turn)" help-row
    "-R" "read-only: :w refuses (:w! writes), the status line says [RO]" help-row
    "-" "a buffer of what stdin gives (:w FILE writes it); the keys then come from the terminal" help-row
    "DIR" "a listing of the directory: <CR> opens the line's file or directory, - goes up, R reads it again" help-row
    "-u INIT" "the script run at start (NONE: none; see |scripting|)" help-row
    "-S SESSION" "a session :mksession wrote, made again" help-row
    "--" "what follows are files" help-row
    "
CHANGES ON DISK
When something else writes a file lev has open, lev reads it again when
the buffer has no changes (when a window shows it, or the terminal gets
the focus back), and says so; with changes it warns, and :w refuses to
write over the other's text (:w! does, :e! takes it).  A file whose
every line ends in CR LF is read without the CRs and written with them
([dos]).

RECOVERY COPIES
While a buffer has changes not written, lev keeps a copy of its text in
~/.local/state/lev/recover ($XDG_STATE_HOME/lev when that is set), two
seconds after the typing stops, and when lev is ended by a signal (a
hangup, SIGTERM) or crashes.  A copy goes when the buffer is written or
lev quits as asked.  Opening a file that has one says so: :recover takes
its text (u takes it back), :recover! drops it.  Another lev editing the
same file is named instead.  However lev ends, the terminal is given back
(a small process waits for it).

SESSIONS
:mksession [FILE] writes the buffers, the tab pages and windows (their
files, cursors, sizes), the folds and the options as a script; lev -S
FILE or :source FILE makes them again.  Windows of no file (terminals,
the help, the quickfix list) are left out.

COMMANDS
" strbuf_append
    "e open w up sav f cd pwd r recover mksession" help-cmds-of
end

#help-registers [* | sb] -> [* | sb]
# The registers topic's text: the registers and the clipboard.
word help-registers
    "REGISTERS

\"{c} before a command names the register it uses: y d c x p and their
kin, visual mode's operators, <C-r>{c} in insert mode and on the
command line.

" strbuf_append
    "\"" "the unnamed one: the last yank or delete (the one used without \"{c})" help-row
    "a-z" "named ones; A-Z appends to a-z" help-row
    "0" "the last yank" help-row
    "_" "none: what is deleted into it goes nowhere" help-row
    "+ *" "the system's clipboard" help-row
    "
The clipboard is the system's when there is one: wl-copy and wl-paste
(Wayland), xclip or xsel (X), else the terminal's (OSC 52, written only).
lev also keeps it in ~/.local/state/lev, so two levs share it, and a line
or block yanked in one pastes back in the other as lines or a block.
:set clipboard=unnamed makes yanks and deletes with no register go to
the clipboard too, and p without one take it.  LEV_CLIPBOARD=internal
keeps it inside lev.

COMMANDS
" strbuf_append
    "reg di y pu marks ma k delm ju" help-cmds-of
end

#help-windows [* | sb] -> [* | sb]
# The windows topic's text: Ctrl-W's keys, the windows' commands.
word help-windows
    "WINDOWS AND BUFFERS

Each file is in a buffer, and a window shows a buffer.  The windows share
the screen, above one another and side by side; each has a status line:
the buffer's name ([+] when it changed since it was written, [dos] when
its file's lines end in CR LF, which it is written back with, [RO] when it
was opened with -R), the cursor's line and column, and where the window
is in the text (All, Top, Bot, a percentage).  A narrow window shows its
marks and the end of the name before the rest.

CTRL-W, THEN A KEY
" strbuf_append
    "s S <C-s>" "split the window: the buffer again in a new one above" help-row
    "v <C-v>" "the same side by side: the new window on the left" help-row
    "w <C-w>" "the next window" help-row
    "h j k l" "the window left, below, above, right (the arrows too)" help-row
    "c q" "close the window (not the last one)" help-row
    "o" "only this window: the others closed" help-row
    "+ -" "the window a line higher, lower (a count before <C-w>, or after it: that many)" help-row
    "> <" "a column wider, narrower" help-row
    "_ <C-_>" "as high as it goes (with a count: that many lines)" help-row
    "|" "as wide as it goes (with a count: that many columns)" help-row
    "=" "every window the same size, as far as it goes" help-row
    "x <C-x>" "this window and the next change places (the one before, for the last; with a count, the Nth); the cursor stays where it was on the screen" help-row
    "r <C-r>" "the windows in this one's row or column rotated: the last one first (none of them split)" help-row
    "R" "rotated the other way: the first one last" help-row
    "K J" "this window moved to the top, the bottom: the whole width, half the height" help-row
    "H L" "moved to the far left, the far right: the whole height, half the width" help-row
    "
A window is never less than a line of text and its status line high, and a
column wide (a split without room for two is refused); a window grows
taking lines (columns) from the ones after it, then from the ones before,
and gives them to the next one.  When the terminal changes size the
windows keep their shares of it.

COMMANDS
" strbuf_append
    "sp vs new vne sv close hid only res vert winc windo bn bp b bf bl ls bd bw ene bufdo tabdo e" help-cmds-of
end

#help-commands [* | sb] -> [* | sb]
# The commands topic's text: the command line, ranges, the commands.
word help-commands
    "COMMANDS

: starts the command line: <CR> runs it, <Esc> or <C-c> (or <BS> on an
empty line) cancels it, <Up> and <Down> bring back the lines run before.
On it, <Left> <Right> <Home> <End> (<C-b> <C-f> <C-a> <C-e>) move, <BS>
<Del> <C-d> delete a character, <C-u> <C-k> <C-w> to the start, to the
end, the word before.  <Tab> and <S-Tab> complete the word (a command's
name, a file, a buffer, a help topic, an option; more than one: a box of
them, <Tab> again the next), <C-r>{c} types a register's text and
<C-r><C-w> the word at the cursor.  / and ? are search lines, the same
way.  @: in normal mode runs the last command line again (@@ then too).

A command may start with a range of lines: N (line N), . (the cursor's),
$ (the last), 'x (mark x's), '<,'> (the last selection's, which : in
visual mode types), each with +N or -N after it (lines down, up; alone:
from the cursor's), N,M (from one to the other; N;M counts M from N), %
(all of them): :%s/a/b/g, :2,5d, :.,$>, :.,+3d.  A range alone goes to
its line (:12).  ! after the name forces the command (:q!, :e!).  A
name lev does not know is said so.
" strbuf_append
    help-cmds
end

#opt-doc [* | id] -> [*, addr | len]
# What the option does, for the help.
word opt-doc
    dup 1 == if drop "expandtab: Tab types spaces, not a tab" ret end
    dup 2 == if drop "number: the lines' numbers in a column at the left" ret end
    dup 3 == if drop "autoindent: a new line indented as the one before" ret end
    dup 4 == if drop "hlsearch: the last search's matches highlighted (:noh until the next)" ret end
    dup 5 == if drop "incsearch: while / or ? is typed, its matches shown and the cursor at the next" ret end
    dup 6 == if drop "ignorecase: searches and :s ignore the case" ret end
    dup 7 == if drop "smartcase: with ignorecase, a pattern with a capital letter does not ignore it" ret end
    dup 8 == if drop "L2 files checked by the compiler after :w (:check any time; on at start on a terminal)" ret end
    dup 9 == if drop "under the windows, the stack at the cursor in an L2 file" ret end
    dup 10 == if drop "the lines changed since git's index marked in the gutter (+ added, ~ changed, _ lines deleted after)" ret end
    dup 11 == if drop "the mouse: a click puts the cursor there (in its window), a drag selects or moves a status line or a separator, the wheel scrolls; off, the terminal selects text" ret end
    dup 12 == if drop "tabstop: a tab's columns (1 to 32)" ret end
    dup 13 == if drop "shiftwidth: the columns of an indent, for > <, Tab and Backspace (1 to 32)" ret end
    dup 14 == if drop "clipboard: =unnamed: yanks and deletes with no register go to the clipboard too, p without one takes it (=: not)" ret end
    dup 15 == if drop "files get their language's server (:help lsp), started on the first one" ret end
    dup 16 == if drop "L2 files through the L2 language server (l2 lsp) too, not lev's own analysis" ret end
    dup 17 == if drop "the servers' inlay hints shown after their lines" ret end
    dup 18 == if drop "the servers' semantic tokens colour the text" ret end
    dup 19 == if drop "in an L2 file, the stack after each line of a word shown after the line" ret end
    dup 20 == if drop "stackhints only on the cursor's line" ret end
    dup 21 == if drop "in an L2 file, the words that name macros, compile-time and :asm words, and the locals, coloured" ret end
    drop ""
end

#help-options [* | sb] -> [* | sb]
# The options topic's text: :set's options, with their values now.
word help-options
    "OPTIONS

:set NAME... sets options, several at once (:set ts=4 sw=2 noet): NAME or
noNAME turns one on or off, NAME! and invNAME the other way, NAME=VALUE
sets a number or a word, NAME? shows it; :set alone shows them all.  The
short names (et, nu, ts ...) do as well.  Here they are as they are now.

" strbuf_append
    OPT_COUNT upto
        opt-at
        with i in
            32 strbuf_new i @ opt-show-short strbuf_detach
            with a n in a @ n @ i @ opt-doc help-row a @ n @ str_free end
        end
    end
end

#help-l2 [* | sb] -> [* | sb]
# The l2 topic's text: what lev does with L2 files, its keys and commands.
word help-l2
    "L2 FILES

A file whose name ends in .sl is L2: lev highlights it (comments, strings,
numbers, the keywords, the names being defined, effect comments) and knows
it as `l2 lsp` does (libs/l2lsp.sl's analysis of the file and its
imports).  Under the windows, in normal mode, is the stack after the
token at the cursor, as `l2 stack` follows it (:set nostack hides it).
:set stackhints shows the stack after each line of a word after the
line, dim (:set stackline: on the cursor's line only).
The words that name macros (magenta), compile-time words (immediate or
compile-only; red), :asm words (green) and locals (with's names, a
named loop's; cyan, italic) are coloured by kind (:set nowordkinds).

:asm shows the machine code of the word at the cursor (the one its token
names, else the one whose body it is in) in a pane at the right: the
compiler's assembly of the buffer's text (--emit-asm --annotate-asm, at
-O2 or the level :asm -ON sets), its size in bytes at the top (from nasm
and nm, when they are there), each part under the source line it is
from.  Moving in either window moves the other's cursor to the same
line; :w builds it again, and a build's errors show in the pane.

The compiler checks the file (--check, on a copy of the text) after each
:w (:set check, on at start on a terminal; a file is not checked, its
compile-time code not run, just because it was opened) and at :check: a
diagnostic's place is underlined, its line's number red for an error,
yellow for a warning, and its message is shown under the windows when the
cursor is on its line.  The checks run the tree's l2s; --compiler PATH
names another.  With :set l2lsp the file goes to the L2 language server
(l2 lsp) as other languages' files go to theirs (:help lsp): its
diagnostics, hover, definitions, hints and the rest then, not lev's own.

KEYS
" strbuf_append
    KM_NORMAL "K gd ]d" help-keys-of
    "
COMMANDS
" strbuf_append
    "check stack doc expand fix rename fmt asm effect" help-cmds-of
end

#help-lsp [* | sb] -> [* | sb]
# The language servers topic's text.
word help-lsp
    "LANGUAGE SERVERS

A file gets its language's server (the Language Server Protocol) when
one is configured for its extension and the command is there: one
server per language and project, started for its first file, in the
project's root (the nearest directory from the file's up with one of
the language's marker files or .git, else the file's).  It is told of
the file's changes (as ranges when it takes them so), of :w and of :bd,
and it ends (shutdown, exit) when lev does.  One that ends is started
again after a pause (doubled each time, up to 8 s); after its sixth end
it is left stopped until :lsp restart.  A command that is not there is
said once.

The servers lev knows (:lsp lists them):
  l2           .sl        l2 lsp (the tree's build/l2lsp when there)
  c            .c .h ...  clangd
  rust         .rs        rust-analyzer
  python       .py .pyi   pyright-langserver --stdio
  go           .go        gopls
  typescript   .ts .js .. typescript-language-server --stdio
In init.sl, NAME EXTS CMD lsp-server sets one (\"zig\" \".zig\" \"zls\"
lsp-server; \"\" as the command: none) and NAME MARKERS lsp-root its
project's markers; :lsp server and :lsp root do so from the command
line.  :set nolsp turns them off.  L2 files keep lev's own analysis
(:help l2) unless :set l2lsp sends them through the L2 server.

What a server does, where it can:
  diagnostics    as the compiler's: underlined, the message on the
                 cursor's line, ]d [d go through them
  K              its hover, in a box
  gd gD gr       to the definition or declaration; the references on the
                 quickfix list (several places: on it too)
  Ctrl-N Ctrl-P  in insert mode its completion (on its trigger characters
                 too); Ctrl-Y keeps a snippet, Tab goes to its next place
                 and what is typed takes the place's text
  Ctrl-K         in insert mode its signature help (on ( and , too), the
                 parameter bold, under the windows until ) or Esc
  :rename NEW    in the buffers and the files on the disk
  :action        its code actions here (or for a range's lines), a menu
  :fmt           its formatting (:'<,'>fmt the lines, when it can)
  hints          its inlay hints after the line's end (:set nohints)
  colours        its semantic tokens over lev's own (:set nosemantic)
  :symbols       the file's symbols, :wsymbols [QUERY] the project's,
                 in a picker
:lsp log shows what the buffer's server wrote on stderr.

COMMANDS
" strbuf_append
    "lsp action symbols wsymbols" help-cmds-of
end

#help-terminals [* | sb] -> [* | sb]
# The terminals topic's text: programs in windows and their commands.
word help-terminals
    "PROGRAMS IN WINDOWS

Programs run in windows above the current one, on pseudo-terminals, told
the window's size.  A terminal emulator (libs/vt.sl) draws their output,
in their colours, so full-screen programs work; the buffer's text is the
lines that went off the screen, then the screen.  When the program ends,
[exited N] says its exit code.

In such a window, i a I A o O type to the program (<Esc> goes back to
normal mode, <C-\\> sends the program an Esc), and <CR> on a line naming
a place (FILE:LINE or FILE:LINE:COL, as the compilers' errors do) goes
there, in a window showing a file.  A program's buffer is no file's: :w
refuses it, and :q refuses its window while the program runs (:q! ends
it).  :!CMD runs a command in such a window too; :{range}!CMD filters the
lines through it instead.

COMMANDS
" strbuf_append
    "term ! repl run test send docs db break" help-cmds-of
end

#help-scripting [* | sb] -> [* | sb]
# The scripting topic's text: init files, scripts' commands, an example.
word help-scripting
    "SCRIPTING

lev is built with libl2s's eval and its word table, so the L2 it evaluates
calls the editor's own words.  On a terminal, at start, it evaluates
~/.config/lev/init.sl ($LEV_INIT names another file; $XDG_CONFIG_HOME/lev
when that is set), then ~/.config/lev/plugins/*.sl in their names' order;
-u FILE evaluates FILE instead (-u NONE: nothing).

COMMANDS
" strbuf_append
    "source l2 unload" help-cmds-of
    "
What a script prints is shown as a message (in a box when it is longer
than a line).  An error thrown in a script (except.sl's throw), or one
that does not compile, is reported, and the editor goes on; so is a
fault in its code (a bad address, a division by 0, calls too deep), and
Ctrl-C stops a script that runs too long (or a :expand that hangs).  The
scripts' imports come from the L2 tree lev is in (or $L2_ROOT, or one in
~/.local/share/l2, /usr/local/share/l2 or /usr/share/l2).  The maps,
commands, hooks, timers and words a script makes are its own: sourced
again, it replaces them; :unload, or an error at its top level, takes
them away, and the ones they replaced come back.

A script maps keys and defines commands with quotations:

    \"<C-t>\" q( \"TODO: \" insert ) nmap        # nmap vmap: normal, visual mode
    \"Q\" q( 0 ) omap                          # a motion: leaves a position
    \"hello\" q( cmd-arg message ) command     # :hello ARG
    500 q( \"later\" message ) after           # once, 500 ms from now
    \"write\" q( \"saved\" message ) on          # hooks: \"write\", \"open\"
    \"notes\" q( \"[notes]\" \"a\\nb\\n\" pane ) command
    \"make\" q( \"make -j8\" run ) command       # a program in a window
    \"win\" mode-define                        # a mode of the script's: its
    \"win\" \"h\" q( \"<C-w>h\" keys ) mode-map    # keys, then normal mode's
    \"<C-w>m\" q( \"win\" mode-enter ) nmap      # (<Esc> leaves it)

and describes them for this help (the mode: normal, visual, motion, or a
script's mode's name):

    \"normal\" \"<C-t>\" \"types TODO:\" key-doc
    \"hello\" \"shows its argument\" command-doc

The session has the compile-time words of quot.sl, except.sl, arr.sl and
gvars.sl (q( and curry, try, upto and range, global); the runtime words
are the editor's, so a script shares its heap and its try.  An import in
a script would make copies of a library, with state of their own.

|api| lists the words a script calls.
" strbuf_append
end

#help-api [* | sb] -> [* | sb]
# The words of lev's source's section of them, each with its effect and
# its comment.
word help-api
    "THE WORDS A SCRIPT CALLS

Every word of the editor's can be called; these are the ones made for
scripts (lev's source lists them, tools/lev.sl).

" strbuf_append
    "tools/lev.sl" root-file
    with pa pn in
        pa @ pn @ file_read
        if
            with ta tn in ta @ tn @ api-words ta @ tn @ str_free end
        else
            2drop "(" strbuf_append pa @ pn @ strbuf_append " is not there to list them from.)\n" strbuf_append
        end
        pa @ pn @ str_free
    end
end

#api-words [*, sb, source | source_len] -> [* | sb]
# The words of the source's section "Scripting: the words a script
# calls": each one's name and effect, then its comment.
word api-words
    lines -1 0 64 strbuf_new 0
    with sb sl hdr state desc i in
        while i @ sl @ strlist_len < do
            sl @ i @ strlist_get
            with la ln in
                # (the section: from the divider after its title to the next)
                la @ ln @ "# ---" starts_with?
                with div in
                    state @ 2 == div @ and if i sl @ strlist_len ! end
                    state @ 1 == div @ and if state 2 ! end
                    state @ 0 == la @ ln @ "#  Scripting: the words a script calls" starts_with? and if state 1 ! end
                    state @ 2 == div @ not and if
                        la @ ln @ "word " starts_with? hdr @ 0 >= and if
                            sb @ sl @ hdr @ strlist_get desc @ strbuf_str api-entry drop
                            hdr -1 !
                        end
                        la @ ln @ "# " starts_with? hdr @ 0 >= and if
                            desc @ strbuf_len if desc @ 32 strbuf_append_char drop end
                            desc @ la @ 2 + ln @ 2 - strbuf_append drop
                        end
                        ln @ 1 > if la @ c@ 35 == la @ 1 + c@ 32 != and else 0 end if
                            hdr i @ ! desc @ strbuf_reset drop
                        end
                        ln @ 0 == if hdr -1 ! end
                    end
                end
            end
            i i @ 1 + !
        end
        sl @ strlist_free desc @ strbuf_free
        sb @
    end
end

#api-entry [*, sb, header, header_len, comment | comment_len] -> [* | sb]
# A script word's lines: its name and effect (from its header comment),
# then its comment, indented.
word api-entry
    with sb ha hn da dn in
        ha @ 1 + hn @ 1 - first-word
        with na nn in
            sb @ "@" na @ nn @ help-anchor
            na @ nn @ ha @ nn @ + 2 + hn @ nn @ - 2 - 0 max help-row
            dn @ if 6 sb-spaces da @ dn @ 6 help-wrap end
            drop
        end
        sb @
    end
end

# ---------------------------------------------------------------------------
#  Help: looking up, showing, closing
# ---------------------------------------------------------------------------

#help-anchor-in [*, topic, key | key_len] -> [* | line]
# The line of the topic's text the key is on (help-anchor's), -1 for none.
word help-anchor-in
    with r a n in
        r @ 0 == if -1 ret end
        16 smap_new g_help_anchors swap !
        r @ help-text str_free
        g_help_anchors @ a @ n @ smap_get rot drop not if drop -1 end
        g_help_anchors @ smap_free g_help_anchors 0 !
    end
end

#help-try [*, topic, key | key_len] -> [*, topic | line]
# The topic and the key's line in it; 0 0 when it has no such line.
word help-try
    with r a n in
        r @ a @ n @ help-anchor-in
        dup 0 < if drop 0 0 ret end
        r @ swap
    end
end

#help-try-enc [*, key | key_len] -> [*, topic | line]
# The listing with the line of the keymap's key (keys-enc's): normal
# mode's, else the motions', else visual mode's; 0 0 for none.
word help-try-enc
    "k" 2swap str_cat
    with ka kn in
        "normal" help-topic ka @ kn @ help-try over if ka @ kn @ str_free ret end 2drop
        "motions" help-topic ka @ kn @ help-try over if ka @ kn @ str_free ret end 2drop
        "visual" help-topic ka @ kn @ help-try
        ka @ kn @ str_free
    end
end

#help-try-keys [*, notation | notation_len] -> [*, topic | line]
# The listing with the line of the keys (help-try-enc); 0 0 for none.
word help-try-keys
    key-enc-of
    with ea en in ea @ en @ help-try-enc ea @ en @ str_free end
end

#help-try-twice [*, notation | notation_len] -> [*, topic | line]
# For keys whose last two are the same (dd, gUU: an operator on lines): the
# listing with the line of the keys without the last one; 0 0 for none.
word help-try-twice
    parse-keys
    with ks in
        ks @ da_len 2 < if ks @ da_free 0 0 ret end
        ks @ ks @ da_len 1 - da_get ks @ ks @ da_len 2 - da_get != if ks @ da_free 0 0 ret end
        ks @ 0 ks @ da_len 1 - da_slice
        with pk in
            pk @ keys-enc
            with ea en in ea @ en @ help-try-enc ea @ en @ str_free end
            pk @ da_free
        end
        ks @ da_free
    end
end

#help-try-name [*, topic_name, topic_name_len, prefix, prefix_len, name | name_len] -> [*, topic | line]
# The topic and the line of the name after the prefix (: a command, @ a
# script's word); 0 0 for none.
word help-try-name
    with ta tn pa pn a n in
        pa @ pn @ a @ n @ str_cat
        with ka kn in
            ta @ tn @ help-topic ka @ kn @ help-try
            ka @ kn @ str_free
        end
    end
end

#help-find [*, name | name_len] -> [*, topic | line]
# What :help NAME shows, and the line to show: a topic (none: the index),
# a key of normal mode, a motion, a key of visual mode, :NAME a command, a
# script's word, the start of a topic's name, an operator twice (dd: d's
# line); 0 0 for none.
word help-find
    with a n in
        n @ 0 == if "index" help-topic 0 ret end
        a @ n @ help-topic dup if 0 ret end drop
        a @ c@ 58 == if "commands" help-topic a @ n @ help-try ret end
        a @ n @ help-try-keys over if ret end 2drop
        "commands" ":" a @ n @ help-try-name over if ret end 2drop
        "api" "@" a @ n @ help-try-name over if ret end 2drop
        a @ n @ help-topic-prefix dup if 0 ret end drop
        a @ n @ help-try-twice
    end
end

#help-take-window [*] -> [*]
# The help's window made the current one: the one showing the help, else
# the current window (what it shows kept, for help-close).
word help-take-window
    cbuf help? if ret end
    g_help_win @ dup g_wins @ swap da_find 0 >= if
        dup Win.buf@ help? if g_win swap ! ret end
    end
    drop
    g_help_win g_win @ !
    g_help_prev cbuf ! g_help_pos cpos !
    g_help_top g_win @ Win.top@ ! g_help_left g_win @ Win.left@ ! g_help_want g_win @ Win.want@ !
    g_help_hist @ da_clear drop
    g_win @ g_help @ win-show
end

#help-show [*, topic | line] -> [*]
# The topic in the help's window, its line at the window's top with the
# cursor on it.
word help-show
    with r l in
        r @ help-text
        with ta tn in ta @ tn @ tb_from ta @ tn @ str_free end
        with tb in
            g_help @ 0 == if tb @ buf-new g_help swap ! else g_help @ tb @ buf-retext end
            g_help @ Buf.tb@ tb_mark_saved
        end
        g_help @ Buf.name@ if g_help @ Buf.name@ g_help @ Buf.namen@ str_free end
        "[help] " r @ @ r @ 8 + @ str_cat g_help @ swap Buf.namen! g_help @ swap Buf.name!
        g_help_topic r @ !
        help-take-window
        l @ nlines 1 - min 0 max
        dup lstart cpos! g_win @ swap Win.top! g_win @ 0 Win.left!
        clamp-normal set-want
    end
end

#help-open [*, name | name_len] -> [*]
# :help NAME (help-find's), or an error when there is no help for it; the
# topic shown before is kept for Ctrl-O.
word help-open
    with a n in
        a @ n @ help-find
        with r l in
            r @ 0 == if
                64 strbuf_new "no help for " strbuf_append a @ n @ strbuf_append
                " (:help lists the topics)" strbuf_append strbuf_detach say-err-str
                ret
            end
            cbuf help? if g_help_hist g_help_topic @ push g_help_hist cpos push end
            r @ l @ help-show
        end
    end
end

#help-forget-jumps [*] -> [*]
# The jump list's places in the help taken out of it.
word help-forget-jumps
    jump-count
    while dup 0 > do
        1 -
        dup 2 * g_jumps @ swap da_get help? if
            with i in
                g_jumps @ i @ 2 * da_remove drop
                i @ 2 * da_remove
                with arr m in
                    g_jumps arr @ !
                    g_help @ Buf.tb@ m @ tb_mark_free
                end
                i @
            end
        end
    end
    drop
    jump-count g_jidx swap !
end

#help-close [*] -> [*]
# q in the help: the window shows what it showed before, its cursor and its
# view as they were (else the first buffer).
word help-close
    help-forget-jumps
    g_win @ g_help_win @ == g_help_prev @ and if
        g_win @ g_help_prev @ win-show
        g_help_pos @ tlen min cpos! clamp-normal
        g_win @ g_help_top @ Win.top! g_win @ g_help_left @ Win.left! g_win @ g_help_want @ Win.want!
        g_help_win 0 ! g_help_prev 0 !
        ret
    end
    g_win @ g_bufs @ 0 da_get win-show
end

#link-byte? [* | byte] -> [* | flag]
# Whether the byte goes on a link's name: a letter, a digit, - or _.
word link-byte?
    with c in
        c @ 97 >= c @ 122 <= and c @ 65 >= c @ 90 <= and or
        c @ 48 >= c @ 57 <= and or c @ 45 == or c @ 95 == or
    end
end

#link-at [*, addr, len | i] -> [* | n]
# The length of the link (|NAME|) that starts at i, 0 for none.
word link-at
    with a n i in
        i @ n @ < if a @ i @ + c@ 124 == else 0 end not if 0 ret end
        i @ 1 +
        while dup n @ < if a @ over + c@ link-byte? else 0 end do 1 + end
        with e in
            e @ n @ < e @ i @ 1 + > and if a @ e @ + c@ 124 == else 0 end
            if e @ i @ - 1 + else 0 end
        end
    end
end

#help-link-here [*] -> [*, addr | len]
# The name of the link at the cursor, else of its line's first (a new
# string, "" for none).
word help-link-here
    cline ltext cpos cline lstart - -1 -1 0
    with a n col first here i in
        while i @ n @ < do
            a @ n @ i @ link-at
            with k in
                k @ if
                    first @ 0 < if first i @ ! end
                    col @ i @ >= col @ i @ k @ + < and if here i @ ! end
                    i i @ k @ + !
                else
                    i i @ 1 + !
                end
            end
        end
        here @ 0 < if here first @ ! end
        here @ 0 < if a @ n @ str_free "" str_copy ret end
        a @ here @ + 1 + a @ n @ here @ link-at 2 - str_copy
        a @ n @ str_free
    end
end

#help-follow [*] -> [*]
# Enter in the help: the topic of the link at the cursor (or of its line's
# first).
word help-follow
    help-link-here
    with a n in
        n @ 0 == if "no link here (Tab goes to the next one)" say a @ n @ str_free ret end
        a @ n @ help-open
        a @ n @ str_free
    end
end

#help-next-link [* | dir] -> [*]
# Tab (1) and Shift-Tab (-1) in the help: the cursor to the next link, or
# to the one before (round the text's end).
word help-next-link
    ctb tb_text cpos -1
    with dir a n p found in
        n @ upto
            found @ 0 < if
                1 + dir @ * p @ + n @ + n @ %
                dup a @ n @ rot link-at if found swap ! else drop end
            else
                drop
            end
        end
        a @ n @ str_free
        found @ 0 < if "no links here" say ret end
        found @ 1 + cpos! set-want
    end
end

#help-back [*] -> [*]
# Ctrl-O in the help: the topic shown before, the cursor where it was.
word help-back
    g_help_hist @ da_len 2 < if "no topic to go back to" say ret end
    g_help_hist @ da_pop swap da_pop
    with pos arr r in
        g_help_hist arr @ !
        r @ 0 help-show
        pos @ tlen min cpos! clamp-normal set-want
    end
end

#help-key [* | key] -> [* | done]
# A key in the help, in normal mode with nothing half typed: q (unless a
# macro is being recorded) and Esc close it, Enter follows a link, Tab and
# Shift-Tab go to the links, Ctrl-O back (1 when it was one of those).
word help-key
    with k in
        k @ 113 == g_macro @ not and k @ TUI_KEY_ESC == or if help-close 1 ret end
        k @ TUI_KEY_ENTER == if help-follow 1 ret end
        k @ TUI_KEY_TAB == if 1 help-next-link 1 ret end
        k @ TUI_KEY_BACKTAB == if -1 help-next-link 1 ret end
        k @ 15 == if help-back 1 ret end
        0
    end
end

#help-guard [*] -> [*]
# After a key: the help is not edited (insert mode left, its changes
# undone).
word help-guard
    g_help @ 0 == if ret end
    cbuf help? not if ret end
    g_mode @ M_INSERT == ctb tb_modified? or not if ret end
    g_mode @ M_INSERT == if TUI_KEY_ESC handle end
    while ctb tb_modified? if ctb tb_undo else 0 end do end
    cpos tlen min cpos! clamp-normal set-want
    "the help is not for editing (q closes it)" say-err
end

#help-heading? [*, addr | len] -> [* | flag]
# Whether a line of the help is a heading: from its first column, capitals
# and no small letters.
word help-heading?
    0 0
    with a n caps i in
        n @ 0 == if 0 ret end
        a @ c@ 32 == if 0 ret end
        while i @ n @ < do
            a @ i @ + c@
            dup 97 >= over 122 <= and if drop 0 ret end
            dup 65 >= swap 90 <= and if caps 1 ! end
            i i @ 1 + !
        end
        caps @
    end
end

#help-hl [*, addr | len] -> [*]
# Classes a line of the help's bytes into g_hl, as hl-line does an L2
# line's: a heading, a listing's keys or command, the links.
word help-hl
    with a n in
        g_hl @ strbuf_reset n @ 0 strbuf_pad_to drop
        a @ n @ help-heading? if 0 n @ HL_NAME hl-set ret end
        n @ 2 > if a @ c@ 32 == a @ 1 + c@ 32 == and a @ 2 + c@ 32 != and else 0 end if
            a @ 2 + n @ 2 - "  " index_of
            dup 0 < if drop n @ 2 - end
            2 swap 2 + HL_KEYWORD hl-set
        end
        0
        with i in
            while i @ n @ < do
                a @ n @ i @ link-at
                with k in
                    k @ if i @ i @ k @ + HL_EFFECT hl-set i i @ k @ + ! else i i @ 1 + ! end
                end
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Running
# ---------------------------------------------------------------------------

#lev-init [*] -> [*]
# The editor's state, before any file.
word lev-init
    8 da_new g_bufs swap !
    8 da_new g_wins swap !
    64 strbuf_new g_msg swap ! 64 strbuf_new g_argx swap !
    tui_input_new g_cmd swap !
    strlist_new g_hist swap !
    8 da_new g_pend swap ! 8 da_new g_ipend swap ! 8 da_new g_xmaps swap !
    8 da_new g_maps swap ! 8 da_new g_prefs swap !
    KM_COUNT upto drop g_maps 64 smap_new push g_prefs 64 smap_new push end
    16 smap_new g_umodes swap ! 32 strbuf_new g_umode_label swap !
    30 da_new g_regs swap ! 30 da_new g_reglines swap !
    30 upto drop g_regs 16 strbuf_new push g_reglines 0 push end
    27 da_new g_macros swap !
    27 upto drop g_macros 8 da_new push end
    8 da_new g_macro_keys swap !
    64 strbuf_new g_search swap !
    64 strbuf_new g_hl swap !
    16 da_new g_dot swap ! 16 da_new g_rec swap !
    32 smap_new g_cmds swap !
    g_regsel -1 ! g_tstart -1 !
    g_tabstop 8 ! g_sw 4 ! g_expand 1 ! g_autoindent 1 ! g_number 1 !
    g_sdir 1 !
    64 strbuf_new g_popup swap !
    8 da_new g_jumps swap !
    8 da_new g_owned swap !
    64 strbuf_new g_chk_out swap !
    g_showstack 1 !
    g_hls 1 ! g_hls_on 1 ! g_incsearch 1 ! g_is_pos -1 !
    32 strbuf_new g_hl_pat swap ! 8 da_new g_shl swap !
    32 strbuf_new g_cmp_typed swap !
    8 da_new g_qf swap ! 64 strbuf_new g_qf_title swap ! g_git 1 ! 4 da_new g_ses swap ! g_mouse 1 !
    8 da_new g_mc swap ! 16 da_new g_mc_keys swap ! 32 strbuf_new g_mc_pat swap ! 32 strbuf_new g_mc_word swap !
    8 da_new g_mc_dpos swap ! 8 da_new g_mc_dsel swap !
    4 da_new g_tabs swap ! g_tab 0 ! 8 da_new g_tab_ends swap ! 8 da_new g_allw swap !
    32 strbuf_new g_pick_q swap ! 64 da_new g_pick_hits swap ! 32 strbuf_new g_pick_title swap !
    g_mode M_NORMAL !
    define-keys
    define-commands
    define-key-docs define-command-docs define-help-topics help-snapshot
    8 da_new g_help_hist swap !
    _ll_set_root
    lsp-init
end

#plus-arg [*, addr | len] -> [*]
# An argument after its +: a line (+N), the last (+), a search (+/PAT),
# else a command (+CMD).
word plus-arg
    with a n in
        n @ 0 == if g_first 0 ! ret end
        a @ c@ 47 == if a @ 1 + n @ 1 - str_copy g_startpatn swap ! g_startpat swap ! ret end
        a @ n @ parse_int if 1 max g_first swap ! ret end
        drop g_startcmds @ a @ n @ strlist_push g_startcmds swap !
    end
end

#stdin-buf [*] -> [* | buf]
# lev -: a buffer of what stdin gives (no file: :w FILE writes it), the
# keys read from the terminal after it.
word stdin-buf
    0 fd_read_all drop 2dup tb_from
    with a n tb in a @ n @ str_free tb @ end
    buf-new
    "[stdin]" str_copy
    with b na nn in b @ na @ Buf.name! b @ nn @ Buf.namen! b @ end
    # (the keys: the terminal, as stdin was a pipe)
    "/dev/tty" O_RDWR 0 open_file dup 0 >= if dup 0 syscall.dup2 drop close drop else drop end
end

#start-layout [*] -> [*]
# After the init script and the session: the files' windows (-o -O -p),
# then +N, +/PAT and the -c commands, in the first file's window.
word start-layout
    g_session @ 0 == g_argbufs @ da_len 1 > and if
        g_layout @ 1 == g_layout @ 2 == or if
            g_layout @ 1 == if NK_ROWS else NK_COLS end
            g_argbufs @ da_len 1 -
            with kind n in n @ upto n @ 1 - swap - g_argbufs @ swap da_get kind @ swap win-split end end
            g_root @ node-equalize
        end
        g_layout @ 3 == if
            g_argbufs @ da_len 1 - upto g_argbufs @ swap 1 + da_get tab-new end
            0 tab-go
        end
    end
    g_first @ 0 >= if
        g_first @ 0 == if nlines else g_first @ end 1 - nlines 1 - min 0 max first-nonblank cpos! set-want
    end
    g_startpat @ if
        g_search @ strbuf_reset g_startpat @ g_startpatn @ strbuf_append drop g_sdir 1 !
        -1 1 search-from dup 0 >= if cpos! set-want else drop end
    end
    g_startcmds @ strlist_len upto g_startcmds @ swap strlist_get ex-run end
end

#lev-open [* | files] -> [*]
# A buffer for each file (an empty one for none), the first in a window.
word lev-open
    with files in
        8 da_new g_argbufs swap !
        files @ strlist_len 0 == if tb_new buf-new else
            files @ strlist_len upto
                files @ swap strlist_get
                2dup "-" streq if 2drop stdin-buf else buf-open end
                g_ro @ if dup 1 Buf.ro! end
                g_argbufs @ swap da_push g_argbufs swap !
            end
            # (-o and -O: the windows split from the last file's, up to the first)
            g_argbufs @ g_layout @ 1 == g_layout @ 2 == or if dup da_len 1 - else 0 end da_get
        end
        win-new
        dup g_win swap !
        NK_WIN swap node-new g_root swap !
    end
end

#lev-fault [* | sig] -> [*]
# A fault without a terminal: as on one (rec-crash), then lev ends with
# the signal.
word lev-fault rec-crash signal_default drop end
callback void lev-fault(int sig)

#run-headless [*, rows, cols, keys | keys_len] -> [*]
# The keys on a screen of that size, without a terminal (each part
# between newlines read on its own), then the screen printed.
word run-headless
    with r c ka kn in
        r @ c @ tui_screen_new g_scr swap !
        g_headless 1 !
        # (a script's fault an error, as on a terminal)
        signal_stack drop
        # (SIGSEGV SIGBUS SIGFPE SIGILL)
        11 lev-fault.cb signal_handle_onstack drop 7 lev-fault.cb signal_handle_onstack drop
        8 lev-fault.cb signal_handle_onstack drop 4 lev-fault.cb signal_handle_onstack drop
        # (without a terminal, only -u's script)
        g_init @ if load-init end
        load-session
        start-layout
        g_win @ buf-shown
        draw
        ka @ kn @ 10 split_char
        with parts in
            parts @ strlist_len upto
                parts @ swap strlist_get tui_feed
                begin
                    tui_next_key dup TUI_KEY_NONE == if drop break end
                    handle help-guard asm-sync
                    lsp-pump
                    g_quit @ if break end
                again
                pump-terms
                g_quit @ if break end
            end
            parts @ strlist_free
        end
        # (the screen, unless the editor quit)
        g_quit @ not if lsp-pump draw g_scr @ tui_text write_buf end
        lsp-stop-all
    end
end

#on-key [* | key] -> [*]
# A key from the terminal (the loop calls it).
word on-key
    dup TUI_KEY_RESIZE == if drop g_scr @ tui_term_size tui_screen_resize draw g_scr @ tui_render ret end
    dup TUI_KEY_EOF == if drop g_loop @ ev_stop ret end
    dup 26 == g_mode @ M_NORMAL == and if drop tui_suspend g_scr @ tui_invalidate draw g_scr @ tui_render ret end
    handle help-guard asm-sync
    g_quit @ if g_loop @ ev_stop ret end
    arm-recover
    # (more keys waiting: drawn after them)
    tui_pending 0 == if draw g_scr @ tui_render end
end

#run-tui [*] -> [*]
# The editor on the terminal until it quits.
word run-tui
    tui_init not if "lev: cannot use the terminal" eputs 1 exit end
    tui_term_size tui_screen_new g_scr swap !
    1 tui_paste
    1 tui_focus
    tui_guard
    &rec-crash tui_on_crash
    SIGALRM lev-tick.cb signal_handle_onstack drop
    g_mouse @ tui_mouse
    ev_new g_loop swap !
    g_loop @ &on-key quot tui_ev_attach
    # (SIGHUP and SIGTERM: the recovery copies written, then lev ends)
    g_loop @ SIGHUP q( drop rec-all g_rec_keep 1 ! g_loop @ ev_stop ) ev_signal drop
    g_loop @ SIGTERM q( drop rec-all g_rec_keep 1 ! g_loop @ ev_stop ) ev_signal drop
    load-init
    load-session
    start-layout
    g_win @ buf-shown
    with te in
        # (the check after :w, not at the start: opening a file does not
        # run its compile-time code)
        g_autocheck 1 !
        draw g_scr @ tui_render
        g_loop @ ev_run
        lsp-stop-all
        te @ tui_ev_detach
    end
    g_loop @ ev_free
    tui_end
end

#parse-screen [*, addr | len] -> [*, rows, cols | ok]
# ROWSxCOLS.
word parse-screen
    120 split_char
    with parts in
        parts @ strlist_len 2 == if
            parts @ 0 strlist_get parse_int parts @ 1 strlist_get parse_int
            with r rok c cok in r @ c @ rok @ cok @ and r @ 2 > and c @ 9 > and end
        else
            0 0 0
        end
        parts @ strlist_free
    end
end

word main
    lev-init
    strlist_new g_startcmds swap ! g_first -1 !
    strlist_new 0 0 0 0 0
    with files rows cols ka kn only in
        1
        with i in
            while i @ argc < do
                i @ arg
                with a n in
                    # (after --, files only)
                    only @ if files @ a @ n @ strlist_push files swap ! i i @ 1 + ! continue end
                    a @ n @ "--" streq if only 1 ! i i @ 1 + ! continue end
                    a @ n @ "-c" streq i @ 1 + argc < and if
                        g_startcmds @ i @ 1 + arg strlist_push g_startcmds swap !
                        i i @ 2 + ! continue
                    end
                    a @ n @ "-R" streq if g_ro 1 ! i i @ 1 + ! continue end
                    a @ n @ "-o" streq if g_layout 1 ! i i @ 1 + ! continue end
                    a @ n @ "-O" streq if g_layout 2 ! i i @ 1 + ! continue end
                    a @ n @ "-p" streq if g_layout 3 ! i i @ 1 + ! continue end
                    a @ n @ "--screen" streq i @ 1 + argc < and if
                        i @ 1 + arg parse-screen not if "lev: --screen takes ROWSxCOLS" eputs 2 exit end
                        cols swap ! rows swap !
                        i i @ 2 + ! continue
                    end
                    a @ n @ "--compiler" streq i @ 1 + argc < and if
                        i @ 1 + arg str_copy g_compiler_n swap ! g_compiler swap !
                        i i @ 2 + ! continue
                    end
                    a @ n @ "-S" streq i @ 1 + argc < and if
                        i @ 1 + arg str_copy g_session_n swap ! g_session swap !
                        i i @ 2 + ! continue
                    end
                    a @ n @ "-u" streq i @ 1 + argc < and if
                        i @ 1 + arg str_copy g_init_n swap ! g_init swap !
                        i i @ 2 + ! continue
                    end
                    a @ n @ "--keys" streq i @ 1 + argc < and if
                        i @ 1 + arg kn swap ! ka swap !
                        i i @ 2 + ! continue
                    end
                    a @ n @ "--help" streq a @ n @ "-h" streq or if
                        "usage: lev [OPTIONS] [+LINE|+/PAT|+CMD] [FILE|DIR|-]...\n       lev --screen ROWSxCOLS --keys KEYS [FILE...]\n\n-u INIT: the script evaluated at start (NONE: none; by default\n  ~/.config/lev/init.sl and plugins/*.sl, on a terminal)\n-S SESSION: the session (from :mksession) made again, after INIT\n-c CMD: the : command run once the files are open (more than one: in turn)\n+LINE, + (the last line), +/PAT (its first match), +CMD (as -c CMD)\n-R: the files read-only (:w refuses, :w! writes)\n-o, -O, -p: a window for each file, one above another, side by side, or a\n  tab page each\n-: a buffer of what stdin gives (the keys then from the terminal)\nDIR: a listing of the directory (Enter opens, - goes up)\n--: what follows are files\n--compiler PATH: the compiler that checks L2 files (the tree's l2s by default)\n\nIn lev, :help (or F1) is the help: the modes, the keys, the commands,\nscripting." puts 0 exit
                    end
                    n @ 0 > if a @ c@ 43 == else 0 end if a @ 1 + n @ 1 - plus-arg i i @ 1 + ! continue end
                    n @ 1 > if a @ c@ 45 == else 0 end if
                        "lev: unknown option " ewrite_buf a @ n @ ewrite_buf " (lev --help)" eputs 2 exit
                    end
                    files @ a @ n @ strlist_push files swap !
                    i i @ 1 + !
                end
            end
        end
        files @ lev-open
        files @ strlist_free
        rows @ if rows @ cols @ ka @ kn @ run-headless else run-tui end
    end
    g_run_out @ if g_run_out @ g_run_out_n @ unlink drop end
    # (ended as asked: no recovery copy wanted)
    g_rec_keep @ not if rec-drop-all end
    # (a check still running: stopped, its copy of the file removed)
    g_chk_pid @ if g_chk_pid @ SIGTERM kill drop g_chk_path @ g_chk_pathn @ unlink drop end
    0
end
