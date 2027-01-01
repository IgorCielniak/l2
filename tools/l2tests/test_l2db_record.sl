# test_l2db_record - going back in the debugger (tools/db/record.sl): random
# programs run forward with every state noted and gone through backwards, each
# state the same; last-write against histories that are known, of values
# written a few times and very often; a crash; signals, memory mapped and
# given back, child processes, random bytes, clocks (libc's without a system
# call too); where a recording ends; the memory it may take; what is
# refused; and that nothing is left of it.
#
#   L2_TEST_SEED=N, L2_TEST_PROGRAMS=N    other random programs, more of them

import ./tools_support.sl
import ./record_support.sl
import rand.sl
import time.sl
import poll.sl

# ---------------------------------------------------------------------------
#  Random programs
# ---------------------------------------------------------------------------

global g_rng

[* | int] -> [* | int]
word rnd g_rng @ swap rng_below end

[*, sb:ptr | n:int] -> [* | sb:ptr]
word ind-to for "    " strbuf_append end end

[* | i:int] -> [*, addr:ptr | len:int]
word global-name match [0] => "ga" [1] => "gb" [_] => "gc" end end

# A statement of the locals a and b, the globals, a block of memory, the
# words before, the clock, the counter of the processor and random bytes.
[*, sb:ptr, depth:int, words:int | ind:int] -> [* | sb:ptr]
word statement
    let sb d k ind in
        12 rnd
        let c in
            c 3 == d 2 < and if
                sb ind ind-to 5 rnd 1 + strbuf_append_int " for i in\n" strbuf_append
                2 for d 1 + k ind 1 + statement end
                ind ind-to "end\n" strbuf_append ret
            end
            c 4 == d 2 < and if
                sb ind ind-to "a 1 band if\n" strbuf_append d 1 + k ind 1 + statement
                ind ind-to "else\n" strbuf_append d 1 + k ind 1 + statement
                ind ind-to "end\n" strbuf_append ret
            end
            sb ind ind-to
            c 5 == k 0 > and if "a w" strbuf_append k rnd strbuf_append_int " b!\n" strbuf_append ret end
            c
            match
                [6] => 3 rnd let g in g global-name strbuf_append " @ b + b!\n" strbuf_append end
                [7] => "monotonic_ns " strbuf_append 3 rnd global-name strbuf_append "!\n" strbuf_append
                [8] => "ticks 255 band b + b!\n" strbuf_append
                [9] => "gbuf @ 64 + gbuf @ " strbuf_append 60 rnd 1 + strbuf_append_int " memcpy 2drop  a gbuf @ " strbuf_append 60 rnd strbuf_append_int " + swap u8!\n" strbuf_append
                [10] => "gbuf @ 24 0 syscall.getrandom drop  gbuf @ @ b!\n" strbuf_append
                [11] => "a " strbuf_append 3 rnd global-name strbuf_append "!\n" strbuf_append
                [_] => "a " strbuf_append 9 rnd 1 + strbuf_append_int 32 strbuf_append_char "+*-" drop 3 rnd + u8@ strbuf_append_char " a!\n" strbuf_append
            end
        end
    end
end

# A random program: words w0..., main, which writes gh forty times: i 7 * 3 +.
[* | words:int] -> [*, addr:ptr | len:int]
word program
    let words in
        1024 strbuf_new
        "import stdlib.sl\nimport core/mem.sl\nimport lang/gvars.sl\nimport time.sl\nglobal ga\nglobal gb\nglobal gc\nglobal gh\nglobal gbuf\n" strbuf_append
        "[*] -> [* | any:rax]\n:asm ticks {\n rdtsc\n shl rdx, 32\n or rax, rdx\n}\n;\n" strbuf_append
        words for k in
            "word w" strbuf_append k strbuf_append_int "\n    let a in\n        0\n        let b in\n" strbuf_append
            4 rnd 2 + for 0 k 3 statement end
            "            a b +\n        end\n    end\nend\nnoinline\n" strbuf_append
        end
        "word main\n    4096 alloc gbuf!\n" strbuf_append
        words 1 - for "    " strbuf_append 99 rnd strbuf_append_int " w" strbuf_append words rnd strbuf_append_int " drop\n" strbuf_append end
        "    40 for i in i 7 * 3 + gh! i w0 drop end\n    \"done\" puts\n    0\nend\n" strbuf_append
        strbuf_detach
    end
end

const LOOK "regs\nstack\nrstack\nlocals\nwhere\nprint ga\nprint gb\nprint gbuf @ @\nprint gbuf @ 64 + @\n"
const LOOKS 9

[*, sb:ptr | words:int] -> [* | sb:ptr]
word breaks
    let words in
        "break main\n" strbuf_append
        words for k in "break w" strbuf_append k strbuf_append_int 10 strbuf_append_char end
        "run\nrecord\n" strbuf_append
    end
end

# Forward by random steps, then to the places in any order.
[* | words:int] -> [*]
word there-and-back
    40 12
    let words moves back in
        # (as many moves as there are before the end)
        begin
            256 strbuf_new words breaks
            words 3 +
            let sb base in
                sb moves for
                    7 rnd match [0] => "step\n" [1] => "next\n" [2] => "continue\n" [3] => "finish\n" [_] => "stepi\n" end strbuf_append
                    LOOK strbuf_append
                end
                "delete\ncontinue\n" strbuf_append sb!
                8 da_new
                let order in
                    back for
                        moves rnd dup order swap da_push order!
                        2 + sb "goto " strbuf_append swap strbuf_append_int 10 strbuf_append_char LOOK strbuf_append sb!
                    end
                    sb strbuf_str l2db
                    0
                    let ended in
                        moves for i in base i LOOKS 1 + * + answer "about to end" contains? if i 1 max ended! break end end
                        ended 0 == if
                            back for i in
                                base order i da_get LOOKS 1 + * + 1 +
                                base moves LOOKS 1 + * + 2 + i LOOKS 1 + * + 1 +
                                LOOKS order i da_get same-answers
                            end
                            order da_free sb strbuf_free ret
                        end
                        ended moves!
                    end
                    order da_free
                end
                sb strbuf_free
            end
        again
    end
end

# Sixty instructions on, back and on again.
[* | words:int] -> [*]
word by-instructions
    let words in
        256 strbuf_new words breaks
        words 3 + 60
        let sb base n in
            4 rnd for sb "continue\n" strbuf_append sb! 1 base+! end
            sb n for "regs\nstack\nrstack\nstepi\n" strbuf_append end
            n for "rstepi\nregs\nstack\nrstack\n" strbuf_append end
            n for "stepi\nregs\nstack\nrstack\n" strbuf_append end
            strbuf_str l2db
            n for i in
                base i 4 * + base n 4 * + n 1 - i - 4 * + 1 + 3 i same-answers
                i if base i 4 * + base n 8 * + i 1 - 4 * + 1 + 3 i same-answers end
            end
            sb strbuf_free
        end
    end
end

# From breakpoint to breakpoint, back and on again.
[* | words:int] -> [*]
word by-breakpoints
    let words in
        256 strbuf_new words breaks
        words 3 + 8 rnd 3 +
        let sb base n in
            sb LOOK strbuf_append
            n for "continue\n" strbuf_append LOOK strbuf_append end
            n for "rcontinue\n" strbuf_append LOOK strbuf_append end
            n for "continue\n" strbuf_append LOOK strbuf_append end
            strbuf_str l2db
            LOOKS 1 +
            let one in
                n for i in
                    base i one * + base n one * + one + n 1 - i - one * + LOOKS i same-answers
                    base i 1 + one * + base n 2 * one * + one + i one * + LOOKS i same-answers
                end
            end
            sb strbuf_free
        end
    end
end

# Who wrote gh, again and again: forty times, and before that nothing.
[*] -> [*]
word history
    256 strbuf_new "break main\nrun\nrecord\ndelete\ncontinue\n" strbuf_append
    let sb in
        sb 40 for "last-write gh\nprint gh\n" strbuf_append end
        "last-write gh\n" strbuf_append strbuf_str l2db
        40 for i in
            5 i 2 * + answer "gh is written here\n" starts_with? 1 assert=
            # (it is there before the word that writes)
            6 i 2 * + answer trim parse_int 1 assert= i 39 == if 0 else 38 i - 7 * 3 + end assert=
        end
        85 answer "not written since the recording started\n" assert-str=
        sb strbuf_free
    end
end

test "rdtsc in a program recorded from its start: the same time again"
    "import stdlib.sl
import lang/gvars.sl
[*] -> [* | any:rax]
:asm ticks {
    rdtsc
    shl rdx, 32
    or rax, rdx
}
;
global t
word here drop end
word main ticks t! t @ here 0 end
" "--debug" build
    "break here\nrecord\nrun\nprint t @\ngoto start\ncontinue\nprint t @\nrstep\nrstep\nprint t @\nquit\n" l2db
    3 answer 6 answer assert-str=
    out "does not do the same" contains? 0 assert=
    8 answer "(past" assert-contains
    # (many of them on the way back)
    "import stdlib.sl
import lang/gvars.sl
[*] -> [* | any:rax]
:asm ticks {
    rdtsc
    shl rdx, 32
    or rax, rdx
}
;
global t
global n
word main
    4000 for i in
        ticks t!
        i n!
    end
    n @ 0 *
end
" "--debug" build
    "record\nrun\nlast-write t\nprint n @\nprint t @\nlast-write n\nrstep\nlast-write t\nprint n @\ngoto end\nprint n @\ngoto 2\nprint t @\nquit\n" l2db
    3 answer "3998\n" assert-str=
    8 answer "3997\n" assert-contains
    10 answer "3999\n" assert-str=
    4 answer 12 answer assert-str=
    out "does not do the same" contains? 0 assert=
end

test "random programs: every state again, backwards"
    "L2_TEST_SEED" getenv if parse_int drop else 2drop 1 end
    "L2_TEST_PROGRAMS" getenv if parse_int drop else 2drop 3 end
    let seed programs in
        programs for i in
            32 alloc seed i + 54 pcg32_init g_rng!
            3 rnd 2 +
            let words in
                "seed " write_buf seed i + puti cr
                words program "--debug -O0" build
                words there-and-back
                words by-instructions
                words by-breakpoints
                history
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  Values and breakpoints met very often
# ---------------------------------------------------------------------------

const OFTEN "import stdlib.sl
import lang/gvars.sl
global h
global o
word put_it
    h!
end
noinline
word main
    200000 for i in
        i 7 * 3 + put_it
        3 for j in j o+! end
    end
    2000 for i in i o+! end
    \"done\" puts
    0
end
"

test "a value written, a breakpoint met 200000 times: the last ones first"
    OFTEN "--debug -O0" build
    "break main\nrun\nrecord\ndelete\ncontinue\nlast-write h\nprint h\nlast-write h\nprint h\nlast-write h\nprint h\ngoto end\nbreak put_it\nrcontinue\nprint h\nrcontinue\nprint h\n" l2db
    3 for i in
        5 i 2 * + answer "h is written here\n(past " starts_with? 1 assert=
        6 i 2 * + answer trim parse_int 1 assert= 199998 i - 7 * 3 + assert=
    end
    2 for i in 14 i 2 * + answer trim parse_int 1 assert= 199998 i - 7 * 3 + assert= end
end

# ---------------------------------------------------------------------------
#  A crash
# ---------------------------------------------------------------------------

const CRASH "import stdlib.sl
import lang/gvars.sl
struct Node field next field val end
global g_head
word push-node
    let v in
        Node.size alloc
        let n:Node in
            v n.val! g_head @ n.next! n g_head!
        end
    end
end
noinline
word spoil
    g_head @ Node.next@
    let n:Node in 0 n.next! end
end
noinline
word third
    g_head @ Node.next@
    let m:Node in
        m.next@
        let n:Node in
            n.val@
        end
    end
end
noinline
word main
    1 push-node 2 push-node 3 push-node
    third puti cr
    spoil
    third puti cr
    0
end
"

test "a crash: back from it to who wrote the pointer"
    CRASH "--debug -O0" build
    "record\nrun\nup\nrstep\nprint n\nlast-write m.next\nprint m.next@ Node.val@\nrcontinue\ncontinue\ngoto end\nwhere\nkill\nq\n" l2db
    1 answer "SIGSEGV" assert-contains
    3 answer "(past " assert-contains 3 answer "third at p.sl:" assert-contains
    5 answer "m.next is written here\n" assert-contains 5 answer "spoil at p.sl:16\n" assert-contains
    7 answer "The start of the recording\n" assert-contains
    # (forward again: to the crash, not over it)
    8 answer "SIGSEGV" assert-contains
end

# ---------------------------------------------------------------------------
#  Signals, memory, children, clocks
# ---------------------------------------------------------------------------

const ALARMS "import stdlib.sl
import lang/gvars.sl
import process.sl
global ticks
global work
global mix
callback void on_alarm(int sig)
word on_alarm drop 1 ticks+! work @ mix @ 31 * + mix! end
word main
    SIGALRM on_alarm.cb signal_handle ignore
    64 alloc
    let t in
        t 0 ! t 8 + 1000 ! t 16 + 0 ! t 24 + 1000 !
        0 t 0 syscall.setitimer drop
    end
    while ticks @ 600 < do 5000 for j in work @ j bxor 31 * j + work! end end
    0
end
"

# n times to the breakpoint, noting what LOOK and the commands say, to the end,
# and back to each.
[*, break:ptr, break_len:int, n:int, looks:ptr | looks_len:int] -> [*]
word at-stops
    let b bn n l ln in
        LOOKS l ln 10 count_byte + 1 +
        let one in
            256 strbuf_new "break main\nrun\nrecord\ndelete\nbreak " strbuf_append b bn strbuf_append 10 strbuf_append_char
            n for "continue\n" strbuf_append LOOK strbuf_append l ln strbuf_append end
            "delete\ncontinue\n" strbuf_append
            n for i in "goto " strbuf_append n 1 + i - strbuf_append_int 10 strbuf_append_char LOOK strbuf_append l ln strbuf_append end
            "goto end\n" strbuf_append
            let sb in
                sb strbuf_str l2db
                n for i in 5 i one * + 1 + 5 n one * + 2 + n 1 - i - one * + 1 + one 1 - i same-answers end
                5 n one * + 1 + answer "The program is about to end with exit code 0" assert-contains
                sb strbuf_free
            end
        end
    end
end

test "a program interrupted by signals"
    ALARMS "600" "60" replace "--debug -O0" build
    "on_alarm" 12 "print work\nprint mix\nprint ticks\n" at-stops
end

test "memory mapped, moved and given back; the block's text is that of then"
    "import stdlib.sl
import core/mem.sl
import hma.sl
import lang/gvars.sl
global last
word fill
    let p n k in n 8 / for i in p i 8 * + i k * ! end end
end
word seen last! end
noinline
word main
    6 for i in
        i 1 + 65536 * alloc
        let p in
            p i 1 + 65536 * i 3 + fill
            p 800 + @ seen
            i 1 band if p i 1 + 65536 * free end
        end
    end
    100000 halloc let h in h 100000 7 fill h 200000 hrealloc let g in g 80 + @ seen g hfree end end
    0
end
" "--debug -O0" build
    "seen" 7 "print last\n" at-stops
    "break seen\nrun\nrecord\ncontinue\ncontinue\ncontinue\ncontinue\ncontinue\nlast-write last\nprint last\nlast-write last\nprint last\n" l2db
    9 answer "600\n" assert-str= 11 answer "500\n" assert-str=
end

test "child processes, pipes and random bytes"
    "import stdlib.sl
import lang/gvars.sl
import process.sl
import str.sl
import core/mem.sl
global n
global buf
word step-on n+! end
noinline
word main
    64 alloc buf!
    3 for i in
        \"echo hello; exit 3\" shell_output
        let a l r in a u8@ r + step-on end
        buf @ 16 0 syscall.getrandom drop
        buf @ u8@ step-on
    end
    0
end
" "--debug -O0" build
    "step-on" 6 "print n\nprint buf @ @\nprint buf @ 8 + @\n" at-stops
end

test "libc's clocks, which make no system call"
    "import stdlib.sl
import lang/gvars.sl
import core/mem.sl
extern int clock_gettime(int c, ptr t)
extern i64 time(ptr t)
extern int gettimeofday(ptr t, ptr z)
global a
word seen drop end
noinline
word main
    32 alloc
    let t in
        8 for i in
            1 t clock_gettime drop t 8 + @ a!
            0 t clock_gettime drop t 8 + @ a+!
            0 time a+!
            t 0 gettimeofday drop t 8 + @ a+!
            a @ seen
        end
    end
    0
end
" "--debug -O0" build
    "seen" 8 "print a\n" at-stops
end

# ---------------------------------------------------------------------------
#  Where a recording ends, and what it may take
# ---------------------------------------------------------------------------

test "another program run in its place: the recording ends, the program goes on"
    "import stdlib.sl
import process.sl
import lang/gvars.sl
global n
word main
    7 n!
    \"/bin/echo\" cmd_new \"replaced\" cmd_arg cmd_exec ignore
    0
end
" "--debug" build
    "break main\nrun\nrecord\ndelete\ncontinue\nlast-write n\ngoto end\ncontinue\ncontinue\n" l2db
    4 answer "about to run another one: the recording ends here\n" assert-contains
    5 answer "main at p.sl:6\n" assert-contains
    8 answer "replaced\n" assert-contains
end

const TOUCHES "import stdlib.sl
import core/mem.sl
import lang/gvars.sl
import time.sl
import process.sl
global n
word touch
    let p k in 2048 for i in p i 4096 * + k ! end end
end
noinline
word main
    8388608 alloc
    let p in
        150 for i in p i touch getpid drop i n! 3000000 sleep_ns end
    end
    0
end
"

test "the memory it may take: the oldest part goes, what is left can be gone through"
    TOUCHES "--debug" build
    "break main\nrun\nrecord limit 40\nrecord limit\nrecord\ndelete\ncontinue\nlast-write n\nprint n\nrcontinue\ninfo\n" l2db
    3 answer "record limit MB (now 40)\n" assert-contains
    7 answer "n is written here\n" assert-contains 8 answer "148\n" assert-str=
    9 answer "The start of the recording\n" assert-contains
    10 answer " of 40 MB" assert-contains
end

test "very many signals: the oldest part goes"
    ALARMS "--debug -O0" build
    "break main\nrun\nrecord\ndelete\ncontinue\nlast-write ticks\nprint ticks\nrcontinue\n" l2db
    4 answer "(the oldest part of the recording is dropped" assert-contains
    6 answer trim parse_int 1 assert= 599 >= 1 assert=
    7 answer "The start of the recording\n" assert-contains
end

test "signals from outside, also while a copy of the program is made"
    ALARMS "--debug -O0" build
    db_tool "l2db" _sup_tool let tool in
        "sh" cmd_new "-c" cmd_arg
        "printf 'break main\nrun\nrecord\ndelete\ncontinue\nlast-write ticks\nprint ticks\n' >cmds
        \"$L2DB\" p <cmds >said 2>&1 &
        db=$!
        while kill -0 $db 2>/dev/null; do
            kid=$(cat /proc/$db/task/$db/children 2>/dev/null); kid=${kid%% *}
            if [ -n \"$kid\" ]; then
                k=0
                while [ $k -lt 200 ] && kill -WINCH $kid 2>/dev/null; do
                    k=$((k+1)); i=0; while [ $i -lt 300 ]; do i=$((i+1)); done
                done
            fi
        done
        cat said" cmd_arg
        "L2DB" tool dup strlen cmd_env scratch cmd_cwd run
    end
    out "no copy of the program" contains? not 1 assert=
    out "the oldest part of the recording is dropped" assert-contains
end

test "nothing outlives the debugger, also when it is killed"
    TOUCHES "--debug" build
    db_tool "l2db" _sup_tool dup strlen cmd_new "p" cmd_arg scratch cmd_cwd
    let c in
        c cmd_spawn_pipes 0 assert=
        let pid to from in
            to "break touch\nrun\nrecord\ndelete\ncontinue\n" write_all ignore
            # (it records: the program and its copies)
            200 for copies 3 >= if break end 20 sleep_ms end
            copies 3 >= 1 assert=
            pid SIGKILL kill ignore
            c pid cmd_wait_status ignore
            200 for copies 0 == if break end 20 sleep_ms end
            copies 0 assert=
            to close ignore from close ignore
        end
    end
end

test "a timer that is faster than the debugger: the program gets on"
    ALARMS "1000" "150" replace "600" "60" replace "--debug -O0" build
    "break main\nrun\nrecord\ndelete\ncontinue\nlast-write ticks\nprint ticks\n" l2db
    4 answer "is about to end with exit code 0" assert-contains
    6 answer trim parse_int 1 assert= 59 >= 1 assert=
end

test "SIGCONT from outside, which takes a stop away that is on its way, and others"
    ALARMS "1000" "150" replace "600" "60" replace "--debug -O0" build
    256 strbuf_new "break main\nrun\nrecord\ndelete\n" strbuf_append 25 for "continue\n" strbuf_append end
    "last-write ticks\nprint ticks\n" strbuf_append strbuf_detach "cmds" 2swap write-scratch 2drop
    "kill -CONT $KID 2>/dev/null" told out "ended 0\n" ends_with? 1 assert=
    "kill -CONT $KID 2>/dev/null; sleep 0.002" told out "ended 0\n" ends_with? 1 assert=
    "kill -CONT $KID; kill -WINCH $KID; kill -ALRM $KID; sleep 0.003" told out "ended 0\n" ends_with? 1 assert=
end

# The debugger, its program running for ever after the commands, gets the signal, and
# the input goes on: how it ended (its output in `g_said`).
[*, commands:ptr, commands_len:int | sig:int] -> [* | status:int]
word signalled
    let c cn sig in
        db_tool "l2db" _sup_tool dup strlen cmd_new "p" cmd_arg scratch cmd_cwd
        let cmd in
            cmd cmd_spawn_pipes 0 assert=
            let pid to from in
                to c cn write_all ignore
                # (until it runs: what the last command before says has come)
                from "goes\n" read-until
                pid sig kill ignore
                sig SIGINT == if to "print n 0 >\nquit\n" write_all ignore end
                from "" read-until
                to close ignore from close ignore
                cmd pid cmd_wait_status
            end
        end
    end
end

global g_said

# Reads into g_said until it ends with the text ("": to the end).
[*, fd:Fd, text:ptr | text_len:int] -> [*]
word read-until
    256 strbuf_new g_said!
    64 alloc
    let fd t tn b in
        begin
            fd b 1 read ignore not if break end
            g_said @ b u8@ strbuf_append_char g_said!
            tn if g_said @ strbuf_str t tn ends_with? if break end end
        again
        b 64 free
    end
end

const FOREVER "import stdlib.sl
import lang/gvars.sl
global n
word main
    \"goes\\n\" write_buf
    begin 1 n+! again
end
"

test "SIGTERM and SIGHUP end the debugger while the program runs, its copies too; SIGINT stops it"
    FOREVER "--debug" build
    "break main\nrun\nrecord\ndelete\ncontinue\n" "break main\nrun\ndelete\ncontinue\n"
    let ra rn pa pn in
        2 for i in
            i if ra rn else pa pn end let a n in
                a n SIGTERM signalled SIGTERM assert= copies 0 assert=
                a n SIGHUP signalled SIGHUP assert= copies 0 assert=
                a n SIGINT signalled 0 assert= g_said @ strbuf_str "Interrupted\n" assert-contains
                g_said @ strbuf_str "(l2db) 1\n" assert-contains copies 0 assert=
            end
        end
    end
end

test "SIGINT between two steps of the program is kept: finish without end, a condition never true"
    "import stdlib.sl
import lang/gvars.sl
global n
word turns
    \"goes\\n\" write_buf
    begin
        1 n+!
    again
end
word main turns 1 drop end
" "--debug" build
    # (it is stopped most of the time: a signal then was lost, and the wait for ever)
    "break turns\nrun\ndelete\nfinish\n" "break main\nrun\nbreak p.sl:7 if n 0 <\ncontinue\n"
    let fa fn ca cn in
        8 for i in
            i 1 band if fa fn else ca cn end SIGINT signalled 0 assert=
            g_said @ strbuf_str "Interrupted\n" assert-contains
            g_said @ strbuf_str "(l2db) 1\n" assert-contains
        end
    end
    copies 0 assert=
end

test "the end of the input ends it: recorded, in the past, before the program runs"
    TOUCHES "--debug" build
    "break touch\nrun\nrecord\ncontinue\n" l2db copies 0 assert=
    "break touch\nrun\nrecord\ncontinue\nrstep\nrstep\n" l2db copies 0 assert=
    "break touch\n" l2db copies 0 assert=
end

test "back from the program's end by lines: main's last one"
    "import stdlib.sl\nword one 1 end\nword main\n    one drop\n    7\nend\n" "--debug" build
    "break main\nrun\nrecord\ndelete\ncontinue\nrnext\nrnext\n" l2db
    4 answer "is about to end with exit code 7" assert-contains
    5 answer "    7\n" assert-contains
    6 answer "    one drop\n" assert-contains
end

test "back by lines out of a word: over the calls before it, not into them"
    "import stdlib.sl\nword twice\n    2 *\nend noinline\nword main\n    0\n    5 twice +\n    6 twice +\n    7 twice +\nend\n" "--debug" build
    "break twice\nrun\nrecord\ncontinue\ncontinue\nrnext\nrnext\nrnext\n" l2db
    5 answer "    7 twice +\n" assert-contains
    6 answer "    6 twice +\n" assert-contains
    7 answer "The start of the recording\n" assert-contains
end

test "what is refused, and what the past does not let one do"
    CRASH "--debug" build
    "rstep\nlast-write g_head\nbreak main\nrun\nrstep\nrecord\nrecord\nnext\nlast-write zz\nlast-write 5 7 +\nrstep\nrstep\nrecord off\nrstep\nrecord nonsense\ngoto 77\nhistory\n" l2db
    0 answer "record" assert-contains
    4 answer "nothing is recorded" assert-contains
    5 answer "Recording from here\n" assert-contains
    6 answer "it is recorded already\n" assert-str=
    8 answer "unknown word 'zz'" assert-contains
    9 answer "has no place in the memory" assert-contains
    10 answer "(past " assert-contains
    12 answer "the recording is given up\n" assert-contains
    13 answer "nothing is recorded" assert-contains
end

test "what pselect6, epoll_pwait2 and sched_getparam wrote is there in the past"
    "import stdlib.sl
import lang/gvars.sl
import core/linux.sl
global b
global ends
global set
word at 8 * b@ + end
word main
    256 alloc b! b@ 256 0 memset_bytes
    ends syscall.pipe drop
    ends 4 + i32@ \"x\" syscall.write drop
    0 syscall.epoll_create1
    let ep in
        1 at 1 u32! 1 at 4 + 123456 u32!
        ep 1 ends i32@ 1 at syscall.epoll_ctl drop
        ep 2 at 1 0 0 0 syscall.epoll_pwait2 drop
        2 at 4 + i32@ puti cr
    end
    # (the end that is written to is never ready to be read)
    set 1 ends i32@ shl 1 ends 4 + i32@ shl bor !
    5 at 7000 !
    ends 4 + i32@ 1 + set 0 0 5 at 0 syscall.pselect6 drop
    set @ 1 ends i32@ shl == puti 5 at @ 7000 < puti cr
    7 at 77777 u32!
    0 7 at syscall.sched_getparam drop
    7 at i32@ puti cr
    0
end
" "--debug" build
    "record\nrun\ngoto start\ncontinue\nquit\n" l2db
    1 answer "123456\n" starts_with? 1 assert=
    1 answer "is about to end with exit code 0" assert-contains
    3 answer "The present: " assert-contains
end
