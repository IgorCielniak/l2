# test_lev_debug - debugging in lev (tools/lev_debug.sl): on a
# pseudo-terminal the editor, the debugger and the program run together, and
# each test waits for what the screen shows.

import ./lev_screen.sl
import ./db_target.sl

const PROG "import stdlib.sl no-effects

struct Pt field x 8 field y 8 end

word look
    let p:Pt n in
        3 for i in
            i n +
            let sum in
                sum p.x!
            end
        end
        p.x@
    end
end
noinline

word main
    Pt.size alloc as Pt
    let p:Pt in
        p 40 look puti cr
        p.x@ puti cr
    end
    5
end
"

# lev on the source, as p.sl.
[*, source:ptr, source_len:int, rows:int | cols:int] -> [*]
word debugged
    let s sn rows cols in
        "p.sl" s sn write-scratch 2drop
        "p.sl" rows cols lev-start
        "p.sl" wait-screen
    end
end

test "breakpoints by key and by a click, marks that move with the text"
    PROG 34 120 debugged
    "8G\e[20~" keys "● 8             i n +" wait-screen
    "gb" keys "● 8" wait-gone
    # (a click in the margin sets it, another takes it away)
    7 1 click "● 8             i n +" wait-screen
    # (lines above: the mark goes with its line)
    "1GOnew\rnew\e" keys "●10             i n +" wait-screen
    "uu" keys "● 8             i n +" wait-screen
    7 0 click "● 8" wait-gone
    # (a condition, shown at the line's end)
    "8G:break if i 1 ==\r" keys "◆ 8             i n +  if i 1 ==" wait-screen
    # (without line numbers the marks keep a column)
    ":set nonu\r" keys "◆             i n +" wait-screen
    ":set nu\r" keys
    ":nobreak\r" keys "◆" wait-gone
    ":nobreak\r" keys "no breakpoint on this line" wait-screen
    lev-quit
end

test "a stop: the line, the values, the panel; next, step, finish, the callers, the end"
    PROG 40 130 debugged
    "8Ggb:debug\r" keys
    "breakpoint: look  p.sl:8" wait-screen
    screen "▶ 8             i n +" assert-contains
    screen "i n +  i = 0  n = 40" assert-contains
    screen "let p:Pt n in  p = Pt(x: 0, y: 0)" assert-contains
    screen "> look  p.sl:8" assert-contains
    screen "  main  p.sl:21" assert-contains
    screen "BREAKPOINTS" assert-contains
    screen "  n = 40" assert-contains
    # F10, F11
    "\e[21~" keys "▶ 9" wait-screen
    "\e[21~" keys "▶10                 sum p.x!  sum = 40" wait-screen
    # F5: the next stop
    "\e[15~" keys "i n +  i = 1  n = 40" wait-screen
    screen "p = Pt(x: 40, y: 0)" assert-contains
    # an expression watched, and one printed
    ":dbg watch p.x@ i +\r" keys "p.x@ i + = 41" wait-screen
    ":dbg print n 2 *\r" keys "80" wait-screen
    # the caller, from the panel
    "^Wl" ctl keys "/  main\r\r" keys "▶21         p 40 look puti cr" wait-screen
    screen "> main  p.sl:21" assert-contains
    screen "n = 40" assert-not-contains
    # (the panel is no file's: the program's text is not written over)
    ":w\r" keys "not a file's buffer" wait-screen
    ":w! p.sl\r" keys "p.sl is open here" wait-screen
    ":wq! p.sl\r" keys settle "p.sl" read-scratch PROG assert-str=
    # the panel's keys: d on the breakpoint, f
    "/  p.sl:8\rd" keys "● 8" wait-gone
    "f" keys "DATA STACK  1" wait-screen
    "c" keys "the program ended with exit code 5" wait-screen
    "42" wait-screen
    screen "▶" assert-not-contains
    screen "ended  (r runs it again)" assert-contains
    # run again: stopped in main, there is no breakpoint
    "r" keys "▶19" wait-screen
    ":dbg stop\r" keys "debugging ended" wait-screen
    screen "CALLS" assert-not-contains
    lev-quit
end

test "recorded: back by key, who wrote the value, the past shown as such, forward to the present"
    PROG 44 130 debugged
    "8Ggb:debug\r" keys "breakpoint: look  p.sl:8" wait-screen
    # (nothing recorded yet)
    "\e[18~" keys "nothing is recorded" wait-screen
    # Shift-F7
    "\e[18;2~" keys "recorded: C N S F back" wait-screen
    "\e[15~" keys "i n +  i = 1  n = 40" wait-screen
    "\e[15~" keys "i n +  i = 2  n = 40" wait-screen
    screen "◀" assert-not-contains
    # F7: the breakpoint before
    "\e[18~" keys "◀ 8             i n +  i = 1  n = 40" wait-screen
    screen "IN THE PAST" assert-contains
    screen "p = Pt(x: 40, y: 0)" assert-contains
    # Ctrl-F10: a line back
    "\e[21;5~" keys "◀12" wait-screen
    "\e[21;5~" keys "◀11" wait-screen
    "\e[21;5~" keys "◀10" wait-screen
    screen "sum = 40" assert-contains
    # Shift-F8 on p.x@: who wrote it
    "\e[15~" keys "◀ 8             i n +  i = 1" wait-screen
    "13G$\e[19;2~" keys "p.x is written here: look  p.sl:10" wait-screen
    screen "p = Pt(x: 0, y: 0)" assert-contains
    # the panel's keys: C to the breakpoint before, c forward, to the present
    "^Wl" ctl keys "C" keys "◀ 8             i n +  i = 0" wait-screen
    ":nobreak!\rc" keys "The present" wait-screen
    "IN THE PAST" wait-gone
    screen "▶ 8             i n +  i = 2" assert-contains
    # a watched expression's
    ":dbg watch p.x@\r" keys "p.x@ = 41" wait-screen
    "/  p.x@ =\rW" keys "◀10                 sum p.x!  sum = 41" wait-screen
    ":dbg goto end\r" keys "▶ 8" wait-screen
    ":dbg record off\r" keys "recorded: C N S F" wait-gone
    ":dbg stop\r" keys "debugging ended" wait-screen
    lev-quit
end

test "run to the cursor, the text edited while the program is stopped, built again"
    PROG 40 130 debugged
    # (F8 without a debugger: started, to the line)
    "13G\e[19~" keys "▶13         p.x@" wait-screen
    # (undone at once, however it was shown meanwhile)
    "1GOone" keys settle " more" keys settle "\e" keys "▶14         p.x@" wait-screen
    "u" keys "▶13         p.x@" wait-screen
    "1GOone\rtwo\e" keys "▶15         p.x@" wait-screen
    screen "> look  p.sl:15" assert-contains
    screen "p.sl is not what was built" assert-contains
    # (a line the program has not)
    "1Ggb" keys "the program has not this line" wait-screen
    screen "○ 1" assert-contains
    "gb" keys "○" wait-gone
    "uu" keys "▶13" wait-screen
    # (F8 to a line below, the program stopped)
    "15G" keys "22G\e[19~" keys "▶22" wait-screen
    # (another text: Ctrl-F5 builds it again)
    "21G:s/40/50/\r9Ggb\e[15;5~" keys "● 9" wait-screen
    "n = 50" wait-screen
    "p.sl" read-scratch "p 50 look" assert-contains
    lev-quit
end

test "typing to the program, pausing it, typing in the text while it runs"
    "import stdlib.sl
import time.sl
word tick
    drop
    5 sleep_ms
end
noinline
word main
    16 alloc
    let b in
        0 b 16 syscall.read puti cr
    end
    begin
        7 tick
    again
end
" 34 130 debugged
    "8Ggb\e[15~" keys "▶9" wait-gone
    "breakpoint: main" wait-screen
    ":nobreak!\r\e[15~" keys "running  (p pauses)" wait-screen
    # (the program waits for a line: its window has the keys)
    "^Wjiabc\r" ctl keys "\n4 " wait-screen
    "\e" keys "^Wk" ctl keys
    # (text typed while it runs goes in; the stop does not move the cursor)
    "1GOtyped" keys "typed" wait-screen
    "\e" keys
    "\e[17~" keys "paused: " wait-screen
    screen "stopped" assert-contains
    ":dbg stop\r" keys "debugging ended" wait-screen
    lev-quit
end

const FAULT "import stdlib.sl no-effects

word bad
    5 >r
    0 as ptr @
    rdrop
end
noinline

word main
    bad
    0
end
"

test "a fault, a build error, a file not L2, a program without line information"
    FAULT 34 120 debugged
    ":debug\r" keys "breakpoint: main  p.sl:11" wait-screen
    "\e[15~" keys "SIGSEGV in bad  p.sl:5" wait-screen
    screen "▶ 5     0 as ptr @" assert-contains
    screen "  5" assert-contains
    "\e[15~" keys "the program ended by SIGSEGV  (SIGSEGV in bad  p.sl:5)" wait-screen
    # a build error: said, the errors in the window and at their line
    "11G:s/bad/zork/\r:debug\r" keys "the build failed: see the program's window" wait-screen
    "unknown word 'zork'" wait-screen
    "u:w\r" keys settle
    ":dbg next\r" keys "the program is not stopped" wait-screen
    ":dbg stack\r" keys "no debugger running (:debug starts one)" wait-screen
    ":e t.txt\r:debug\r" keys "debug: not an L2 file" wait-screen
    "gb" keys "breakpoints are for L2 files" wait-screen
    # (a program built without --debug)
    "p.sl -o plain" comp ok
    ":debug! ./nothere\r" keys "debug!: no program ./nothere" wait-screen
    ":debug! ./plain\r" keys "breakpoint: main" wait-screen
    screen "> main" assert-contains
    ":dbg continue\r" keys "SIGSEGV in bad" wait-screen
    lev-quit
end

test "two windows on one file, a narrow screen, the session's breakpoints"
    PROG 40 80 debugged
    ":vs\r8Ggb" keys settle
    7 screen-row "● 8" count-in 2 assert=
    ":debug\r" keys "breakpoint: look  p.sl:8" wait-screen
    "▶" screen-count 2 assert=
    # (the panel beside the program's window)
    screen "stopped" assert-contains
    screen "[debugged] p.sl" assert-contains
    ":dbg watch n\r:break if n 3 >\r:mksession\r" keys "session written" wait-screen
    lev-quit
    "Session.sl" read-scratch "\"p.sl\" 7 \"n 3 >\" ses-break\n" assert-contains
    "Session.sl" read-scratch "\"n\" ses-watch\n" assert-contains
    "-S Session.sl" 40 80 lev-start
    "◆ 8             i n +" wait-screen
    ":breaks\r" keys "if n 3 >  i n +" wait-screen
    ":nobreak!\r" keys "◆" wait-gone
    lev-quit
end

test "the file read again and a buffer deleted keep and drop the breakpoints; :help debugging"
    PROG 30 90 debugged
    "8Ggb:s/i n/n i/\r:e!\r" keys "● 8             i n +" wait-screen
    ":help debugging\r" keys "IN THE MARGIN" wait-screen
    "q:new\r" keys settle
    ":b p.sl\r:only\r:bd\r" keys settle
    ":e p.sl\r" keys "word look" wait-screen
    "●" screen-count 0 assert=
    lev-quit
end

test ":debug --attach: a program that runs stopped, its threads, and left running"
    "--debug" target-build
    target-start
    "t.sl" 44 130 lev-start "t.sl" wait-screen
    "9Ggb" keys "● 9" wait-screen
    ":debug --attach " g_target @ int>str str_cat "\r" str_cat keys
    "attached to " g_target @ int>str str_cat ": serve  t.sl:2" str_cat wait-screen
    screen "THREADS" assert-contains
    "> serve" wait-screen
    screen "> 1  syscall3" assert-contains
    screen "(S-F5 leaves it)" assert-contains
    # F5: a thread's breakpoint
    "\e[15~" keys "breakpoint: tick  t.sl:9" wait-screen
    "▶ 9" wait-screen
    "\e[21~" keys "▶10" wait-screen
    ":dbg thread 1\r" keys "> 1  syscall3" wait-screen
    ":dbg restart\r" keys "is not started again" wait-screen
    ":dbg stop\r" keys "it runs on" wait-screen
    "THREADS" wait-gone
    # (once more, and lev ended while it is stopped)
    ":debug --attach " g_target @ int>str str_cat "\r" str_cat keys "THREADS" wait-screen
    lev-quit
    target-ends
end

test ":debug --attach: what cannot be"
    "t.sl" TARGET write-scratch 2drop
    "t.sl" 30 120 lev-start "t.sl" wait-screen
    ":debug --attach zz\r" keys "debug --attach: the number of a process" wait-screen
    ":debug --attach 999999999\r" keys "no process 999999999" wait-screen
    ":dbg stack\r" keys "no debugger running" wait-screen
    lev-quit
end
