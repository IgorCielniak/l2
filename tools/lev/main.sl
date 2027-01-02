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
# programs in windows, scripting and the words a script calls.  / in it, or
# :help WORDS, searches all of it (tools/lev/helpfind.sl).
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
# `l2 lsp` does (tools/lsp/analysis.sl): the stack after the token at the cursor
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
# stdlib/tui/vt.sl, in their colours, the buffer's text the lines that went off
# it and the screen): :term [CMD] (a shell, or sh -c CMD), :repl
# [FILE] (the compiler's REPL), :run (the L2 file built and run), :test
# [ARGS] (`l2 test`); :[range]send types the lines (the definition at the
# cursor without a range) to the REPL's window, starting one.  :attach PID
# chooses a running program built with l2s --live, and :patch puts the
# definition at the cursor into it while it runs.  In such a window i a I A o O type to the program (Esc
# back to normal mode, Ctrl-\ sends an Esc) and Enter on a line naming a
# place (FILE:LINE[:COL], as the compiler's errors do) goes there.  :doc
# [WORD] shows a word's effect, place, comment and source in a window.
#
# Debugging (tools/lev/debugger.sl): F9 or a click in the margin sets a breakpoint
# (Shift-F9, :break if EXPR: one with a condition), F5 or :debug [ARGS]
# builds the L2 file and runs it under l2db in a window of its own; at a
# stop the program's line is marked, the locals' values are beside the
# text and a panel has the calls, the locals, the watched expressions and
# the stacks.  F10 F11 F12 next, step, finish, F8 to the cursor, F6 pause;
# :dbg CMD, :breaks, :nobreak.  :debug --ct (tools/lev/ctdebug.sl) does the same
# for the file's macros and compile-time words, as the compiler runs them.
#
# Speed beside the code (tools/lev/profile.sl): :profile [ARGS] builds the L2 file
# with -O3 --profile and runs it, and each hot line and word has its share
# of the time beside it; :coverage marks the lines that did not run, :heap
# shows what each line allocated and did not free.
#
# Results as you type (tools/lev/live_code.sl): gl marks a word, a test or the
# expression selected, :live EXPR an expression; each is run after a pause
# in typing, in a process of its own, its result at the line's end.
#
# A part of a word as a word of its own (tools/lev/extract.sl): gx in visual mode
# or :extract NAME, with the effect it has and the locals it needs.  Code
# that is there several times (tools/lev/repeat.sl): :repeated lists it, gX makes it
# a word everywhere, and the words are compared with what they were (:same).
#
# Comments (tools/lev/comment.sl): gcc, gc with a motion, gc in visual mode and
# :[range]comment comment lines out and back, with the file type's sign.
#
# Spaces and tabs (tools/lev/space.sl): :set list shows them, :set listchars says
# with what.
#
# Large files (tools/lev/large.sl): from 64 MB on (:set largefile=N) a file is
# mapped and only what is shown or searched is read, so one larger than the
# memory opens at once; its lines are counted on demand and when nothing is
# typed (? is a line number not known yet).
#
# Binary files (tools/lev/hex.sl): :hex FILE shows a file's bytes, of any size, and
# :hex FILE FORMAT the fields of a format described with format.sl, in colours
# and listed beside with their values.
#
# Search and replace by structure (tools/lev/rewrite.sl): :rewrite 'PATTERN'
# 'REPLACEMENT' over the project's files, as l2 rewrite.
#
# Lessons (tools/lev/lessons.sl): :learn shows the tutorials' exercises and what is
# done; an exercise's tests run as you type.  `l2 learn` starts lev so.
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
#   500 q( ... ) after                     # once, in 500 ms (on a terminal); every: again and again
#   "date" q( let out:str code in ... end ) run-out  # what a command writes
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

flags "--no-dce --word-table -l c"
# (the library for the scripts; build.sl's install links the one that looks for
# the stdlib where it is installed)
ifdef LEV_INSTALLED
flags "-l ../../build/install/libl2s.a"
elsedef
flags "-l ../../build/libl2.a"
endif

import tui/tui.sl
import tui/events.sl
import text.sl
import tui/vt.sl
import ../lsp/analysis.sl
import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import diff.sl
import fuzzy.sl
import smap.sl
import fs.sl
import hma.sl
import lang/quot.sl
import unicode.sl
import regex.sl
import evloop.sl
import pty.sl
import poll.sl
import except.sl
import time.sl
import plugins/registry.sl
import live_client.sl
import lang/short_circuit.sl
import lang/is.sl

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

# The operator gc's number (d's and the others' are their keys).
const CM_OP 1000

# How many options :set has.
const OPT_COUNT 26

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
const HL_HERE 11                # (where the cursor is, in a binary file's fields)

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
const LQ_FIX 19                 # the quick fixes (tools/lev/fix.sl), their edits, how many a line has
const LQ_FIXRES 20
const LQ_FIXLOOK 21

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
    field tb                    # the text (text.sl)
    field chgs                  # how many changes it had (undone ones too; buf-chgs)
    field last                  # where its last change was: undo puts the cursor there
    field hl_line               # the highlighting state cached: a line (-1: none) and its state
    field hl_state
    field hl_marks              # the states at every 256th line, as far as known (a dyn_arr)
    field hl_dirty              # where the first change since is, plus 1 (0: none)
    field marks                 # a-z, then the last selection's two ends: text.sl marks, 0 for unset (28 cells)
    field vmode                 # the last selection's visual mode (gv)
    field diags                 # the compiler's diagnostics (a dyn_arr of Diag records)
    field diag_chg              # the changes the text had when they were made, -1 for none
    field term                  # a terminal's buffer: its Term record (0: a file's buffer)
    field name                  # a name shown instead of the file's (a string; 0: none)
    field namen
    field lastpos               # where the cursor was when a window last left it
    field lastins               # where insert mode last ended (gi; -1: not yet)
    field ro                    # 1: opened with -R (:w refused, :w! writes)
    field rec_seq               # the change its recovery copy has (-1: none written)
    field rec_on                # 1 while this lev keeps a recovery copy of it
    field dir                   # a directory's listing: the directory (an absolute path; 0: not one)
    field dirn
    field seen                  # 1 once a window showed it (the open hooks ran)
    field folds                 # its folds (a dyn_arr of Fold records; 0: none yet)
    field git_base              # its file as git's index has it (a string; 0: not in an index)
    field git_basen
    field git_state             # 0: git not asked yet; 1: asked
    field git_signs             # each line's sign (GS_...; a dyn_arr, 0: none) and the
    field git_chg               # ... changes the text had when they were made (-1: none)
    field git_seq               # and the change it was at itself
    field lsp                   # its document in a language server (an Ldoc; 0: none)
    field big_said              # 1: that its file changed on disk was said; 2: that it was cut
    field unread                # 1: its file is there and could not be read (:w refused, :w! writes)
end

const GS_ADD 1                  # the line added
const GS_CHANGE 2               # changed
const GS_DEL 3                  # lines deleted after it
const GS_DEL_TOP 4              # lines deleted before it (the first)

# Another cursor (besides the window's): its place, its selection's other
# end (a mark; 0: none), the column j and k keep, its unnamed register (a
# strbuf; 0: the main one's) and that register's kind.
struct Mc
    field pos
    field anchor
    field want
    field reg
    field regl
end

# A tab page: its windows and their layout, and the current one, while
# another tab page is the editor's.
struct Tab
    field root
    field wins
    field win
end

# A fold: lines shown as one while it is closed, from the line its first
# mark is on to the line its second is on (marks at the lines' starts, so
# they move with the text).
struct Fold
    field m1
    field m2
    field closed
end

# A program on a pseudo-terminal, its output drawn on its screen (vt.sl),
# the buffer's text the lines that went off it, then the screen's.
struct Term
    field pid Pid
    field fd                    # the master (-1 once its output ended)
    field w                     # the loop's watchers of the master and of the program's end
    field cw
    field vt                    # its screen (vt.sl)
    field hist                  # where in the buffer the screen's text starts (the lines before went off it)
    field scr                   # the screen's text as the buffer has it, and the cursor's offset in it
    field scrn
    field scur
    field code                  # the exit code, once it ended (done 1)
    field done
    field rows                  # the size the program was told
    field cols
    field wait                  # without a terminal: the milliseconds to wait for output next
end

# A diagnostic: where (line and column from 0, the length in bytes), how
# bad (1 error, 2 warning, 3 a note) and its message (a string it owns).
struct Diag
    field line
    field col
    field len
    field sev
    field msg
    field msgn
    field rec                   # the compiler's record when it has fixes (a JSON root; else 0)
end

# An entry of the quickfix list: a place (the file, line and column from
# 1) and its text (strings it owns).
struct Qf
    field path
    field pathn
    field line
    field col
    field text
    field textn
end

# A map the : commands made: keys typed in a mode (XM_...) and the keys
# typed in their place (dyn_arrs), each as written (strings it owns).
struct Xmap
    field mode
    field lhs
    field rhs
    field lt
    field ltn
    field rt
    field rtn
    field nore                  # 1: no map applies to the keys typed in their place
end

struct Win
    field buf
    field cur                   # the cursor: a mark of the buffer's text
    field want                  # the column j and k keep (-1: the line's end)
    field top                   # the first line shown
    field left                  # the first column shown
    field row                   # where it is on the screen: its text, its status line below
    field col
    field h
    field w
    field node                  # its layout node
    field alt                   # the buffer it showed before (Ctrl-^, :e #; 0: none)
end

struct Node
    field kind
    field win
    field kids                  # the children (a dyn_arr), for rows and columns
    field up                    # the parent, 0 for the root
    field wt                    # its share of the parent's height (rows) or width (columns)
    field row                   # where layout put it: its first row and column, its height
    field col                   # and its width
    field h
    field w
end

global g_scr:TuiScreen
global g_bufs:List(Buf)               # every buffer
global g_wins:List(Win)               # every window
global g_win:Win                      # the current one
global g_root:Node                    # the layout's root node
global g_mode
global g_quit
global g_headless
global g_loop
global g_msg                          # the message under the windows (a strbuf)
global g_argx                         # ex-arg's argument with ~ made the home directory (a strbuf)
global g_failed                       # 1 after an error or a motion that could not move (a macro stops)
global g_script_depth                 # how many scripts are running, one inside another
global g_play_depth                   # how many macros are being played, one inside another
global g_msg_err
global g_cmd                          # the command line (a tui_input)
global g_cmdkind                      # ':', '/' or '?'
global g_hist:List(str)               # the command lines before, and where Up is
global g_hist_at
global g_count                        # the count typed (0: none)
global g_op                           # the operator waiting for a motion (its key), 0 for none
global g_opcount
global g_opreg
global g_pend:List(int)               # the keys of a mapping not complete yet
global g_charq                        # the word a character goes to next (f t r m ' " q @), or 0
global g_charq_arg
global g_maps:List(Map(str Quot))     # the keymaps (keys -> quotation)
global g_prefs:List(Map(str int))     # each keymap's prefixes
global g_umodes:Map(str int)          # the scripts' modes: name -> keymap
global g_umode                        # the script's mode the editor is in (its keymap), or 0
global g_umode_label                  # "-- NAME --" (a strbuf)
global g_mkind                        # the motion's kind (MK_...)
global g_keepwant                     # 1 after j, k: the column kept
global g_want_end                     # 1 after $
global g_regs:List(ptr)               # the registers: unnamed, a-z (strbufs), and their kinds
global g_reglines:List(int)
global g_regsel                       # the register a command uses ("x), -1 for none
global g_regapp                       # 1: "A-"Z, the register is appended to
global g_yanking                      # 1 while a yank puts its text in a register ("0 too)
global g_clip_tool                    # the system clipboard's program (clip-tool; 0: not looked for yet)
global g_ic                           # 1: searches ignore case (:set ignorecase), but for a capital
global g_scs                          # ... typed with smartcase
global g_clip_unnamed                 # 1: what has no register goes to the clipboard (:set clipboard=unnamed)
global g_keyseq                       # what key-bytes made (a strbuf; 0 until the first)
global g_sub_re                       # :s's last pattern and replacement (strbufs, 0 until the first)
global g_sub_rep
global g_ins_count                    # a count before i a I A o O: the text typed that many times (at Esc)
global g_ins_mark                     # ... where the typing began (a mark), and how: 0 text, 1 lines
global g_ins_kind
global g_creg                         # 1 after Ctrl-R in insert mode: the next key names a register
global g_cc:List(str)                 # the command line's completions (copies; 0: none)
global g_cc_i                         # ... the one shown, where the word they replace starts, and
global g_cc_start                     # ... the text after the cursor then (a string)
global g_cc_tail
global g_cc_tailn
global g_cc_pa                        # the prefix the candidates are gathered for
global g_cc_pn
global g_jumped                       # 1 after a jump (jump-push): the folds where it lands opened
global g_layout                       # the files' windows: 0 one, 1 -o, 2 -O, 3 -p
global g_startcmds:List(str)          # the -c and +CMD commands
global g_first                        # +N's line (-1: none; 0: +, the last)
global g_startpat                     # +/PAT's pattern (0: none)
global g_startpatn
global g_argbufs:List(Buf)            # the files' buffers, in their order
global g_ro                           # -R
global g_rec_keep                     # 1: lev ends on a signal, its recovery copies kept
global g_rec_timer                    # the timer that writes the recovery copies after a pause
global g_sort_how                     # :sort's flags: 1 n, 2 i, 4 u
global g_sub_flags                    # ... and its flags: 1 g, 2 i, 4 I, 8 c, 16 n, 32 e
global g_sub_prev                     # (a strbuf: the replacement as it is made)
global g_sub_set                      # 1 once there is a :s to do again
global g_sub_count                    # :s's count after its flags (0 for none)
global g_sx_one                       # the replacement's case: \u \l (1, 2) for the next byte,
global g_sx_all                       # \U \L for the rest
global g_sc_re                        # while :s with c asks: its regex (0 when it does not)
global g_sc_pos                       # ... where it looks next
global g_sc_l2                        # ... its range's last line
global g_sc_lastl                     # ... the line of the last match
global g_sc_cnt                       # ... the replacements and their lines
global g_sc_nl
global g_sc_s                         # ... the match asked about
global g_sc_e
global g_sc_rep                       # ... its replacement (a strbuf)
global g_sc_all                       # ... 1 after a
global g_sc_grp                       # ... 1 when its undo group is open
global g_search                       # the last search (a strbuf) and its direction
global g_sdir
global g_vanchor                      # visual mode's other end (a mark)
global g_tabstop
global g_sw
global g_expand                       # spaces for Tab
global g_autoindent
global g_ai_line                      # the line autoindent indented in this insert, -1 for none
global g_number
global g_dot:List(int)                # the keys of the last change
global g_rec:List(int)                # the keys of the command being typed
global g_replay                       # > 0 while . plays keys
global g_isdot                        # 1 while the command is .
global g_indot                        # 1 while the last change's keys are played: a . in them does nothing
global g_changes                      # changes made to any text (the listeners count)
global g_keywords:Map(str int)        # keyword?'s words, made when first asked
global g_changes_at                   # ... when the command began
global g_group_tb                     # the text a command's undo group is open on
global g_incmd                        # 1 between a command's first key and its end
global g_cmds:Map(str Quot)           # the : commands (name -> quotation)
global g_ra                           # a : command's range (lines, -1 for none), its !, its argument
global g_rb
global g_bang
global g_arg
global g_argn
global g_last_f                       # the last f F t T and its character, for ; and ,
global g_last_fc
global g_macro                        # the register being recorded into (1-26), 0 for none
global g_macro_keys:List(int)         # its keys
global g_macros:List(List(int))       # the macros: the keys of each register
global g_last_macro
global g_pasting                      # 1 between the paste markers
global g_paste_normal                 # 1 while a paste begun in normal mode goes in
global g_hl                           # each byte's class while a line is drawn (a strbuf)
global g_ctrlw                        # 1 after Ctrl-W
global g_vert                         # 1 while :vert runs its command (side by side, the width)
global g_tstart                       # a text object's start (-1: the motion is not one)
global g_compiler                     # the compiler the checks run (a path)
global g_compiler_n
global g_ana_buf                      # the buffer tools/lsp/analysis.sl's analysis is of, and its changes then
global g_ana_chg
global g_ana_path                     # the path and text it was given (kept while it lives)
global g_ana_pathn
global g_ana_text
global g_ana_textn
global g_ana_cap                      # ... the bytes its block has
global g_ana_next                     # the block for the next analysis's text, and its bytes
global g_ana_nextcap
global g_popup                        # the text K shows over the windows (a strbuf; empty: none)
global g_owned:List(ptr)              # what scripts registered (maps, commands, timers): records, oldest first
global g_owner                        # the script being sourced (a real path), whose they are; 0 for none
global g_owner_n
global g_jumps                        # the jump list: buffer and mark pairs (a dyn_arr), oldest first
global g_jidx                         # the entry Ctrl-O and Ctrl-I are at (the list's length: none)
global g_jump                         # 1 while a motion that is a jump runs
global g_chk_pid:Pid                  # the check running: the compiler's pid (0: none), its output
global g_chk_fd:Fd
global g_chk_out
global g_chk_buf:Buf                  # ... the buffer, the changes the text had, the copy checked
global g_chk_chg
global g_chk_path
global g_chk_pathn
global g_chk_code                     # ... its exit code
global g_chk_w                        # ... the loop's watchers of its output and its end
global g_chk_cw
global g_live_pid                     # the program :attach chose (0: none)
global g_live_fd                      # :patch's answer is read from there + 1 (0: none waited for),
global g_live_w                       # the loop's watcher of it,
global g_live_out                     # what has come,
global g_live_buf:Buf                 # the buffer the definition is in (0: gone since),
global g_live_line                    # its first line (from 0)
global g_live_chg                     # and the changes the text had
global g_chk_next:Buf                 # ... the buffer to check after it (0: none)
global g_changed_at                   # when a text last changed (monotonic_ns)
global g_hooks:List(ptr)              # the scripts' hooks (on): records of an event's name and a quotation
global g_stk_timer                    # the redraw after a pause, for the stack line of a big text
global g_autocheck                    # 1: L2 files are checked as they change (:set check)
global g_eval_ready                   # 1 once the eval session has the libraries scripts use
global g_git_took                     # how long the signs of the file asked last took (nanoseconds)
global g_git_timer                    # the timer that finds guessed ones anew (0: none)
global g_run_out                      # where :run builds programs (a path; 0: not yet)
global g_run_out_n
global g_init                         # -u's file (a path; 0: the default; "NONE": none)
global g_init_n
global g_cap_fd:Fd                    # while a script runs: the file its output goes to,
global g_cap_out:Fd                   # ... and the editor's own stdout and stderr
global g_cap_err:Fd
global g_cap_depth                    # (captures nest: the outermost one reads)
global g_showstack                    # 1: the stack at the cursor shown under the windows (:set stack)
global g_stk_text                     # the stack shown: its text, and the buffer, changes and position
global g_stk_n
global g_stk_buf
global g_stk_chg
global g_stk_pos
global g_keydocs:List(ptr)            # what the keys do, for the help: doc-key's records, in order
global g_cmddocs:List(ptr)            # what the : commands do: doc-cmd's records, in order
global g_defkeys:List(Map(str Quot))  # the keymaps as lev starts with them, and the
global g_defcmds:Map(str Quot)        # ... : commands: the help tells the ones a script changed
global g_userdocs:Map(str ptr)        # the scripts' descriptions (key-doc, command-doc): a strbuf each
global g_help_topics:List(ptr)        # the help's topics: records of a name, a line for the index, a word
global g_help:Buf                     # the help's buffer (0: not made yet), and the topic it shows
global g_help_topic
global g_help_hist                    # the topics before (Ctrl-O): topic and cursor pairs (a dyn_arr)
const HF_LIST 1                 # ... (a topic's place when the help's search is what to go back to)
global g_help_anchors:Map(str int)  # while a topic is made for a lookup: its keys' lines, or 0
global g_help_win:Win               # the window the help took over (0: none), and what it showed:
global g_help_prev:Buf              # ... the buffer, the cursor, the top line, the first column
global g_help_pos                   # ... and the column j and k keep
global g_help_top
global g_help_left
global g_help_want
global g_hls                        # 1: the last search's matches highlighted (:set hls)
global g_hls_on                     # 0 after :noh, until the next search
global g_incsearch                  # 1: the matches shown, the cursor at the next, while / or ? is typed
global g_is_pos                     # where the cursor was when / or ? began (-1: not searching)
global g_hl_pat                     # the pattern hl-regex compiled (a strbuf), and the regex (0: none)
global g_hl_re
global g_shl:List(int)              # the matches on the line being drawn: start and end pairs
global g_bi                         # an insert on many lines (visual block's I A c): 1 while it runs,
global g_bi_l1                      # ... its lines, the column (-1: each line's end),
global g_bi_l2
global g_bi_col
global g_bi_pad                     # ... 1: shorter lines padded with spaces to the column,
global g_bi_start                   # ... and where the text typed starts (a mark)
global g_bi_first                   # ... 1: at each line's first non-blank
global g_cmp:List(str)              # insert mode's completion: the candidates (0: none),
global g_cmp_i                      # ... the one in the text (-1: what was typed),
global g_cmp_start                  # ... where the word starts, and what was typed (a strbuf)
global g_cmp_typed
global g_qf:List(Qf)                # the quickfix list, the entry it is at,
global g_qf_i
global g_qf_buf:Buf                 # ... its buffer (0: not made yet), and what made it (a strbuf)
global g_qf_title
global g_mc:List(Mc)                # the other cursors, their window and buffer
global g_mc_win
global g_mc_gen                     # counts mc-clear's (a replay stops when they go)
global g_mc_buf:Buf
global g_mc_keys:List(int)          # the keys of the command, to run again at each
global g_mc_mode0                   # the mode it started in
global g_mc_grp                     # the text whose group of a command at every cursor is open (0: none)
global g_mc_play                    # 1 while the others run it
global g_mc_skip                    # 1: the command made or moved cursors (not run again)
global g_mc_pat                     # what Ctrl-N looks for (a strbuf), and 1 for a whole word
global g_mc_whole
global g_mc_word                    # the word the main cursor's completion chose
global g_mc_draw                    # drawing: 1 in the cursors' window, their places (sorted) and
global g_mc_dpos:List(int)          # ... their selections (start, end pairs)
global g_mc_dsel:List(int)
global g_tabs:List(Tab)             # the tab pages (empty while there is one) and the
global g_tab                        # ... current one's index
global g_tab_ends:List(int)         # where each tab's label ends on the tab line (for the mouse)
global g_allw:List(Win)             # all-wins's list
global g_mouse                      # 1: the mouse clicks, drags and scrolls (:set mouse)
global g_mdrag                      # what the button down drags: 0 nothing, 1 a selection, 2 a status
global g_mdrag_win                  # ... line, 3 a separator; and the window
global g_session                    # -S's session (a string; 0: none)
global g_session_n
global g_ses:List(ptr)              # a session being made again: the frames of its windows
global g_git                        # 1: the lines changed since git's index marked in the gutter
global g_pick:List(str)             # the picker: its candidates (new strings; 0: closed),
global g_pick_q                     # ... what was typed (a strbuf), the candidates that match it
global g_pick_hits:List(int)        # ... (indexes, the best first), the one chosen,
global g_pick_sel
global g_pick_fn                    # ... the quotation Enter calls with it [*, addr | len] -> [*],
global g_pick_title                 # ... and the box's title (a strbuf)
global g_xmaps:List(Xmap)           # the maps :map and its kin made, oldest first
global g_noremap                    # > 0 while a nore map's keys are typed: no map applies to them
global g_maprun                     # > 0 while a map's keys are typed: . and q keep the ones typed
global g_xheld                      # 1: g_pend is held for a map (when it is none, typed again without one)
global g_xskip                      # 1: the next key is looked up without the maps
global g_ipend:List(int)            # the keys insert mode or the command line holds for a map
global g_map_timer                  # ... typed as they are after a second (a watcher; 0: none)
global g_oldcwd                     # the working directory before :cd (a string; 0: none)
global g_oldcwd_n
global g_term_wait                  # without a terminal: how long a program's first output is waited for (ms)
global g_addr0                      # 1: a : command's last line was given as 0 (:0put: above the first)
global g_addrbad                    # 1: a : command's line was past the last one

# Pushes x onto the dyn_arr the cell holds (the cell gets the array back:
# it moves as it grows).
[*, cell:ptr | x:any] -> [*]
word push over @ swap da_push ! end

import buffers.sl           # messages, the text's lines and characters, buffers and windows
import keymaps.sl           # the keymaps, what scripts registered, the maps of the : commands
import edit.sl              # registers, changes to the text, the operators
import motions.sl           # the motions
import patterns.sl          # patterns as vim writes them
import normal.sl            # normal mode's commands
import insert.sl            # insert mode
import cmdline.sl           # the command line
import commands.sl          # the : commands, those on lines
import commands_files.sl    # the : commands on marks, registers, files, buffers and windows
import keys.sl              # the keys of normal and visual mode, and where a key goes
import l2_code.sl           # L2 files: the analysis, the stack at the cursor, K, gd, :fmt
import l2_asm.sl            # a word's machine code beside its source (:asm), its effect
import l2_check.sl          # the compiler's messages, from one run in the background
import lsp_client.sl        # language servers: lev as their client, the messages
import lsp_text.sl          # language servers: the buffers' documents, positions, K, gd, gD, gr
import lsp_edit.sl          # language servers: completion, signature help, rename, code actions
import lsp_show.sl          # language servers: inlay hints, semantic tokens, symbols
import quickfix.sl          # the quickfix list: places to go through
import picker.sl            # a list narrowed by what is typed
import folds.sl             # lines shown as one
import git_lines.sl         # the lines changed since git's index, :blame, :gdiff, :git
import session.sl           # sessions (:mksession)
import mouse.sl             # the mouse
import tabs.sl              # tab pages
import cursors.sl           # more than one cursor
import highlight.sl         # the colours of L2's text
import draw.sl              # drawing
import terminal.sl          # programs in windows (:term, :repl, :run, :test)
import script.sl            # the scripts' side: the words they call, init.sl, the plugins
import help.sl              # the help and its topics
import helpfind.sl          # the search through all of the help
import debugger.sl          # debugging
import ctdebug.sl           # the same for compile-time code
import profile.sl           # what a run cost, beside the text
import optimizer.sl         # what the optimizer did, beside the text
import live_code.sl         # results as you type
import extract.sl           # the code selected made a word of its own
import comment.sl           # lines commented out and back
import space.sl             # spaces and tabs shown
import large.sl             # files of any size
import fix.sl               # the fixes the messages know
import hex.sl               # a binary file's bytes and fields
import repeat.sl            # repeated code made a word, and the words compared
import rewrite.sl           # search and replace by structure
import lessons.sl           # lessons with exercises

# ---------------------------------------------------------------------------
#  Running
# ---------------------------------------------------------------------------

# The editor's state, before any file.
[*] -> [*]
word lev-init
    8 da_new g_bufs!
    5000 g_term_wait! dbg-init lv-init
    8 da_new g_wins!
    64 strbuf_new g_msg! 64 strbuf_new g_argx!
    tui_input_new g_cmd!
    strlist_new g_hist!
    8 da_new g_pend! 8 da_new g_ipend! 8 da_new g_xmaps!
    8 da_new g_maps! 8 da_new g_prefs!
    KM_COUNT for g_maps 64 smap_new push g_prefs 64 smap_new push end
    16 smap_new g_umodes! 32 strbuf_new g_umode_label!
    30 da_new g_regs! 30 da_new g_reglines!
    30 for g_regs 16 strbuf_new push g_reglines 0 push end
    27 da_new g_macros!
    27 for g_macros 8 da_new push end
    8 da_new g_macro_keys!
    64 strbuf_new g_search!
    64 strbuf_new g_hl!
    16 da_new g_dot! 16 da_new g_rec!
    32 smap_new g_cmds!
    -1 g_regsel! -1 g_tstart!
    8 g_tabstop! 4 g_sw! 1 g_expand! 1 g_autoindent! 1 g_number!
    1 g_sdir!
    64 strbuf_new g_popup!
    8 da_new g_jumps!
    8 da_new g_owned!
    64 strbuf_new g_chk_out!
    1 g_showstack!
    1 g_hls! 1 g_hls_on! 1 g_incsearch! -1 g_is_pos!
    32 strbuf_new g_hl_pat! 8 da_new g_shl!
    32 strbuf_new g_cmp_typed!
    8 da_new g_qf! 64 strbuf_new g_qf_title! 1 g_git! 4 da_new g_ses! 1 g_mouse!
    8 da_new g_mc! 16 da_new g_mc_keys! 32 strbuf_new g_mc_pat! 32 strbuf_new g_mc_word!
    8 da_new g_mc_dpos! 8 da_new g_mc_dsel!
    4 da_new g_tabs! 0 g_tab! 8 da_new g_tab_ends! 8 da_new g_allw!
    32 strbuf_new g_pick_q! 64 da_new g_pick_hits! 32 strbuf_new g_pick_title!
    g_mode M_NORMAL !
    define-keys
    define-commands
    define-key-docs define-command-docs define-help-topics help-snapshot
    8 da_new g_help_hist! -1 g_hf_at! -2 g_hf_docs!
    _ll_set_root
    lsp-init
    large-init
end

# An argument after its +: a line (+N), the last (+), a search (+/PAT),
# else a command (+CMD).
[*, addr:ptr | len:int] -> [*]
word plus-arg
    let a n in
        n 0 == if 0 g_first! ret end
        a u8@ 47 == if a 1 + n 1 - str_copy g_startpatn! g_startpat! ret end
        a n parse_int if 1 max g_first! ret end
        drop g_startcmds@ a n strlist_push g_startcmds!
    end
end

# lev -: a buffer of what stdin gives (no file: :w FILE writes it), the
# keys read from the terminal after it.
[*] -> [* | buf:ptr]
word stdin-buf
    0 fd_read_all let a n err in
        a n tb_from a n str_free
        err if err strerror "standard input could not be read to its end: %s" sprintf say-err-str end
    end
    buf-new
    "[stdin]" str_copy
    let b:Buf na nn in na b.name! nn b.namen! b end
    # (the keys: the terminal, as stdin was a pipe)
    "/dev/tty" O_RDWR 0 open_file if drop else dup 0 syscall.dup2 drop close ignore end
end

# After the init script and the session: the files' windows (-o -O -p),
# then +N, +/PAT and the -c commands, in the first file's window.
[*] -> [*]
word start-layout
    big-begin
    g_session @ 0 == g_argbufs@ da_len 1 > and if
        g_layout @ 1 == g_layout @ 2 == or if
            g_layout @ 1 == if NK_ROWS else NK_COLS end
            g_argbufs@ da_len 1 -
            let kind n in n for j in j n 1 - swap - g_argbufs@ swap da_get kind swap win-split end end
            g_root@ node-equalize
        end
        g_layout @ 3 == if
            g_argbufs@ da_len 1 - for j in j g_argbufs@ swap 1 + da_get tab-new end
            0 tab-go
        end
    end
    g_first @ 0 >= if
        g_first @ 0 == if nlines 1 - else g_first @ 1 - true-line end nlines 1 - min 0 max first-nonblank cpos! set-want
    end
    g_startpat @ if
        g_search @ strbuf_reset g_startpat @ g_startpatn @ strbuf_append drop 1 g_sdir!
        -1 1 search-from dup 0 >= if cpos! set-want else drop end
    end
    g_startcmds@ strlist_len for j in j g_startcmds@ swap strlist_get ex-run end
end

# A buffer for each file (an empty one for none), the first in a window.
[* | files:ptr] -> [*]
word lev-open
    let files in
        8 da_new g_argbufs!
        files strlist_len 0 == if tb_new buf-new else
            files strlist_len for j in
                j files swap strlist_get
                2dup "-" streq if 2drop stdin-buf else buf-open end
                g_ro @ if dup 1 Buf.ro! end
                g_argbufs@ swap da_push g_argbufs!
            end
            # (-o and -O: the windows split from the last file's, up to the first)
            g_argbufs@ g_layout @ 1 == g_layout @ 2 == or if dup da_len 1 - else 0 end da_get
        end
        win-new
        dup g_win!
        NK_WIN swap node-new g_root!
    end
end

# A fault without a terminal: as on one (rec-crash), then lev ends with
# the signal (sent again, as __tui_on_crash does).
[* | sig:int] -> [*]
word lev-fault rec-crash dup signal_default ignore raise ignore end
callback void lev-fault(int sig)

# The keys on a screen of that size, without a terminal (each part
# between newlines read on its own), then the screen printed.
[*, rows:int, cols:int, keys:ptr | keys_len:int] -> [*]
word run-headless
    let r c ka kn in
        r c tui_screen_new g_scr!
        1 g_headless!
        # (a script's fault an error, as on a terminal)
        stack_guard ignore
        # (SIGSEGV SIGBUS SIGFPE SIGILL)
        11 lev-fault.cb signal_handle_fault ignore 7 lev-fault.cb signal_handle_fault ignore
        8 lev-fault.cb signal_handle_fault ignore 4 lev-fault.cb signal_handle_fault ignore
        # (before those: a mapped file cut by another program reads as zeros)
        map_guard ignore
        # (without a terminal, only -u's script)
        g_init @ if load-init end
        load-session
        start-layout
        g_win@ buf-shown
        draw
        ka kn 10 split_char
        let parts in
            parts strlist_len for j in
                j parts swap strlist_get tui_feed
                begin
                    tui_next_key dup TUI_KEY_NONE == if drop break end
                    big-begin large-sync handle help-guard asm-sync lv-tick
                    lsp-pump
                    g_quit @ if break end
                again
                dbg-pump lv-pump
                pump-terms
                g_quit @ if break end
            end
            parts strlist_free
        end
        # (the screen, unless the editor quit)
        g_quit @ not if lsp-pump draw g_scr@ tui_text write_buf end
        lsp-stop-all
    end
end

# A key from the terminal (the loop calls it).
[* | key:int] -> [*]
word on-key
    dup TUI_KEY_RESIZE == if drop g_scr@ tui_term_size tui_screen_resize draw g_scr@ tui_render ret end
    # (the terminal gone, maybe before its SIGHUP: as for that)
    dup TUI_KEY_EOF == if drop rec-all 1 g_rec_keep! g_loop @ ev_stop ret end
    dup 26 == g_mode @ M_NORMAL == and if drop tui_suspend g_scr@ tui_invalidate draw g_scr@ tui_render ret end
    big-begin large-sync handle help-guard asm-sync lv-tick
    g_quit @ if g_loop @ ev_stop ret end
    arm-recover fix-look-soon large-arm
    # (more keys waiting: drawn after them)
    tui_pending 0 == if draw g_scr@ tui_render end
end

# The editor on the terminal until it quits.
[*] -> [*]
word run-tui
    tui_init not if "lev: cannot use the terminal" eputs 1 exit end
    tui_term_size tui_screen_new g_scr!
    1 tui_paste
    1 tui_focus
    tui_guard
    &rec-crash tui_on_crash
    # (a mapped file cut by another program reads as zeros)
    map_guard ignore
    SIGALRM lev-tick.cb signal_handle_onstack ignore
    g_mouse @ tui_mouse
    ev_new ignore g_loop!
    g_loop @ &on-key quot tui_ev_attach
    # (SIGHUP and SIGTERM: the recovery copies written, then lev ends)
    g_loop @ SIGHUP q( drop rec-all 1 g_rec_keep! g_loop @ ev_stop ) ev_signal ignore drop
    g_loop @ SIGTERM q( drop rec-all 1 g_rec_keep! g_loop @ ev_stop ) ev_signal ignore drop
    load-init
    load-session
    start-layout
    g_win@ buf-shown
    let te in
        # (the check after :w, not at the start: opening a file does not
        # run its compile-time code)
        1 g_autocheck!
        draw g_scr@ tui_render
        large-arm
        g_loop @ ev_run
        lsp-stop-all
        te tui_ev_detach
    end
    g_loop @ ev_free
    tui_end
end

# lev --help
const LEV_USAGE "usage: lev [OPTIONS] [+LINE|+/PAT|+CMD] [FILE|DIR|-]...\n       lev --screen ROWSxCOLS --keys KEYS [FILE...]\n\n-u INIT: the script evaluated at start (NONE: none; by default\n  ~/.config/lev/init.sl and plugins/*.sl, on a terminal)\n-S SESSION: the session (from :mksession) made again, after INIT\n-c CMD: the : command run once the files are open (more than one: in turn)\n+LINE, + (the last line), +/PAT (its first match), +CMD (as -c CMD)\n-R: the files read-only (:w refuses, :w! writes)\n-o, -O, -p: a window for each file, one above another, side by side, or a\n  tab page each\n-: a buffer of what stdin gives (the keys then from the terminal)\nDIR: a listing of the directory (Enter opens, - goes up)\n--: what follows are files\n--compiler PATH: the compiler that checks L2 files (the tree's l2s by default)\n\nIn lev, :help (or F1) is the help: the modes, the keys, the commands,\nscripting."

# ROWSxCOLS.
[*, addr:ptr | len:int] -> [*, rows:int, cols:int | ok:bool]
word parse-screen
    120 split_char
    let parts in
        parts strlist_len 2 == if
            parts 0 strlist_get parse_int parts 1 strlist_get parse_int
            let r rok c cok in r c rok cok and r 2 > and c 9 > and end
        else
            0 0 0
        end
        parts strlist_free
    end
end

word main
    lev-init
    strlist_new g_startcmds! -1 g_first!
    strlist_new 0 0 0 0 0
    let files rows cols ka kn only in
        1
        let i in
            while i argc < do
                i arg
                let a n in
                    # (after --, files only)
                    only if files a n strlist_push files! 1 i+! continue end
                    a n "--" streq if 1 only! 1 i+! continue end
                    a n "-c" streq i 1 + argc < and if
                        g_startcmds@ i 1 + arg strlist_push g_startcmds!
                        2 i+! continue
                    end
                    a n "-R" streq if 1 g_ro! 1 i+! continue end
                    a n "-o" streq if 1 g_layout! 1 i+! continue end
                    a n "-O" streq if 2 g_layout! 1 i+! continue end
                    a n "-p" streq if 3 g_layout! 1 i+! continue end
                    a n "--screen" streq i 1 + argc < and if
                        i 1 + arg parse-screen not if "lev: --screen takes ROWSxCOLS" eputs 2 exit end
                        cols! rows!
                        2 i+! continue
                    end
                    a n "--compiler" streq i 1 + argc < and if
                        i 1 + arg str_copy g_compiler_n! g_compiler!
                        2 i+! continue
                    end
                    a n "-S" streq i 1 + argc < and if
                        i 1 + arg str_copy g_session_n! g_session!
                        2 i+! continue
                    end
                    a n "-u" streq i 1 + argc < and if
                        i 1 + arg str_copy g_init_n! g_init!
                        2 i+! continue
                    end
                    a n "--keys" streq i 1 + argc < and if
                        i 1 + arg kn! ka!
                        2 i+! continue
                    end
                    a n is? ["--help" | "-h"] if
                        LEV_USAGE puts 0 exit
                    end
                    n 0 > and-if a u8@ 43 == end if a 1 + n 1 - plus-arg 1 i+! continue end
                    n 1 > and-if a u8@ 45 == end if
                        "lev: unknown option " ewrite_buf a n ewrite_buf
                        a n LEV_USAGE did_you_mean dup 0 == if 2drop " (lev --help)" end eputs 2 exit
                    end
                    files a n strlist_push files!
                    1 i+!
                end
            end
        end
        files lev-open
        files strlist_free
        rows if rows cols ka kn run-headless else run-tui end
    end
    lv-end rj-stop
    g_run_out @ if g_run_out @ g_run_out_n @ unlink ignore end
    # (ended as asked: no recovery copy wanted)
    g_rec_keep @ not if rec-drop-all end
    # (a check still running: stopped, its copy of the file removed)
    check-drop
    0
end
