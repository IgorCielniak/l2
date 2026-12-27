# test_l2trace - every call of a word while a program runs (tools/l2db_trace.sl,
# `l2 trace`): inputs and results by the effect comment, nested and last calls,
# throws, conditions, what fails, the summary, words without code of their own,
# optimized programs, threads, tasks, and a program that runs already.

import ./tools_support.sl
import ./db_target.sl
import process.sl

global __db_tool            # the debugger this test built (a path), or 0

const PROG "import stdlib.sl
import except.sl
import enum.sl
import float.sl
struct Pt field x int field y int end
enum Color red green end
kind Meters int
kind Span (ptr int)

#area [*, p:Pt, s:str, addr:ptr, len:int | c:Color] -> [* | r:int]
word area let p s:str t u c in p Pt.x@ s nip + end end
#dbl [* | x:int] -> [* | y:int]
inline word dbl dup + end
#fib [* | n:int] -> [* | f:int]
word fib dup 2 < if ret end dup 1 - fib swap 2 - fib + end
#half [* | f:float] -> [* | r:float]
word half 2.0 f/ end
#bad [* | n:int] -> [* | r:int]
word bad dup 3 > if 77 throw end end
#outer [* | n:int] -> [* | r:int]
word outer 1 + bad end
#last [* | n:Meters] -> [* | f:int]
word last as int fib end
#find [* | k:int] -> [*, v:int | 1] || [* | 0]
word find let k in k 2 > if k 10 * 1 else 0 end end end
#opened [* | s:Span] -> [* | fd:Fd]
word opened 2drop -2 as Fd end
#show-it [* | n] -> [*]
word show-it drop end
word plain 1 + end
#boom [* | why:str] -> [*]
word boom throw_msg end
macro twice ` 2 *` emit ;

word main
    Pt.size alloc as Pt let p in
        p 3 Pt.x! p 4 Pt.y!
        p \"abc\" \"xyz\" Color.green area drop
    end
    4 dbl drop
    2 fib drop
    3.0 half drop
    try 5 outer catch drop end
    1 outer drop
    1 as Meters last drop
    1 find drop 5 find 2drop
    \"f\" as Span opened drop
    0 show-it
    4 plain drop
    try \"no luck\" boom catch drop end
    5 twice drop
    \"done\" puts
    3
end
"

#build [*, options | options_len] -> [*]
# PROG built as p in the scratch directory.
word build "p.sl" PROG write-scratch 2drop "p.sl --no-cache -o p " 2swap str_cat comp ok end

#trace [* | options:str] -> [*]
# l2db --trace run there with the options (split at spaces).
word trace
    let a:str in
        __db_tool "l2db" _sup_tool dup strlen cmd_new "--trace" cmd_arg a args
        scratch cmd_cwd 120000 cmd_timeout run
    end
end

const ALL "area dbl fib half bad outer last find opened show-it plain boom"

test "inputs and results by name and kind, nested calls, a last call, throws, inline words"
    "--debug -p trace=area,dbl,fib,half,bad,outer,last,find,opened,show-it,plain,boom" build
    "--no-times " ALL str_cat " -- p" str_cat trace
    code 3 assert=
    out "done\n" assert-str=
    err "area(p: Pt(x: 3, y: 4), s: \"abc\", addr: \"xyz\", c: Color.green) -> r: 6
dbl(x: 4) -> y: 8
fib(n: 2)
  fib(n: 1) -> f: 1
  fib(n: 0) -> f: 0
fib -> f: 1
half(f: 3.0) -> r: 1.5
outer(n: 5) -> as bad does
bad(n: 6) threw 77
outer(n: 1) -> as bad does
bad(n: 2) -> r: 2
last(n: 1) -> as fib does
fib(n: 1) -> f: 1
find(k: 1) -> 0
find(k: 5) -> v: 50, 1
opened(s: \"f\") -> fd: -2 ENOENT
show-it(n: 0)
plain(4) -> 5
boom(why: \"no luck\") threw \"no luck\"
" assert-str=
end

test "a program built without -p trace: the effects come from its source"
    "--debug" build
    "--no-times area dbl opened plain find -- p" trace
    code 3 assert=
    err "'dbl' is no word the program has code for: it does not use it, or its calls were put in place" assert-contains
    err "l2 trace: plain has no effect comment: what it is given and gives back is not known" assert-contains
    # (no local has the type Pt or Color)
    err "area(p: 0x" assert-contains
    err ", s: \"abc\", addr: \"xyz\", c: 1) -> r: 6\n" assert-contains
    err "find(k: 1) -> 0\nfind(k: 5) -> v: 50, 1\nopened(s: \"f\") -> fd: -2 ENOENT\nplain(?)\n" assert-contains
end

test "optimized programs: register bodies, position independent code"
    "-O3 -p trace=fib,find,last,half,opened,area,dbl" build
    "--no-times fib last opened half dbl -- p" trace
    code 3 assert=
    # (an inline word: called, at every level)
    err "dbl(x: 4) -> y: 8\n" assert-contains
    err "fib(n: 2)\n  fib(n: 1) -> f: 1\n  fib(n: 0) -> f: 0\nfib -> f: 1\n" assert-contains
    err "opened(s: \"f\") -> fd: -2 ENOENT\n" assert-contains
    "-O2 --pie -p trace=fib,find,last,half,opened,area" build
    "--no-times fib find half -- p" trace
    code 3 assert=
    err "fib(n: 2)\n  fib(n: 1) -> f: 1\n  fib(n: 0) -> f: 0\nfib -> f: 1\n" assert-contains
    err "find(k: 1) -> 0\nfind(k: 5) -> v: 50, 1\n" assert-contains
end

test "--if on inputs and on results, --failed, --first, a pattern, -o"
    "--debug -p trace=area,fib,bad,outer,opened,find,boom" build
    __db_tool "l2db" _sup_tool dup strlen cmd_new "--trace --no-times --if" args "p.x@ 3 == s \"abc\" streq and" cmd_arg "area -- p" args
    scratch cmd_cwd run
    err "area(p: Pt(x: 3, y: 4), s: \"abc\", addr: \"xyz\", c: Color.green) -> r: 6\n" assert-str=
    __db_tool "l2db" _sup_tool dup strlen cmd_new "--trace --no-times --if" args "f 1 == n 0 > and" cmd_arg "fib -- p" args
    scratch cmd_cwd run
    err "fib(n: 1) -> f: 1\nfib(n: 2) -> f: 1\nfib(n: 1) -> f: 1\n" assert-str=
    __db_tool "l2db" _sup_tool dup strlen cmd_new "--trace --if" args "nope 1 ==" cmd_arg "fib -- p" args
    scratch cmd_cwd run
    code 2 assert=
    err "l2 trace: --if nope 1 ==: unknown word 'nope'" assert-contains
    "--no-times --failed fib bad opened boom -- p" trace
    err "bad(n: 6) threw 77\nopened(s: \"f\") -> fd: -2 ENOENT\nboom(why: \"no luck\") threw \"no luck\"\n" assert-str=
    "--no-times --failed --first 1 fib bad opened -- p" trace
    code 3 assert= out "done\n" assert-str=
    err "bad(n: 6) threw 77\n" assert-str=
    "--no-times --first 2 -o t.txt fib -- p" trace
    code 3 assert= err "" assert-str=
    "t.txt" scratch-path file_read drop "fib(n: 2)\n  fib(n: 1) -> f: 1\nfib -> f: 1\n" assert-str=
    "--no-times --first 3 o* -- p" trace
    err "outer(n: 5) threw 77\nouter(n: 1) -> r: 2\nopened(s: \"f\") -> fd: -2 ENOENT\n" assert-str=
end

test "--summary, the times, and words that have no code"
    "--debug -p trace=fib,bad,dup" build
    "--summary --no-times fib bad -- p" trace
    err "         4         0             -             -             -             -  fib\n" assert-contains
    err "         2         1             -             -             -             -  bad\n" assert-contains
    "fib -- p" trace
    # (us, or ms on a busy machine)
    err "fib(n: 1) -> f: 1    " assert-contains err "s\nfib -> f: 1    " assert-contains
    "--summary fib -- p" trace
    err "s  fib\n" assert-contains
    "twice nothere dup -- p" trace
    code 2 assert= out "" assert-str=
    err "l2 trace: 'twice' is a macro: its code is in the words that use it (at 1 places), it is not called\n" assert-contains
    err "l2 trace: 'nothere' is no word the program uses\n" assert-contains
    err "l2 trace: 'dup' has no code of its own: it is a short :asm word" assert-contains
end

test "wrong options"
    "" trace code 2 assert= err "usage: l2 trace [OPTIONS] WORD..." assert-contains
    "fib --first x -- p" trace code 2 assert= err "--first takes a number from 1 on" assert-contains
    "fib --nope -- p" trace code 2 assert= err "l2 trace: no option --nope (l2 trace --help)" assert-contains
    "fib --attach 999999999" trace code 1 assert= err "no process 999999999" assert-contains
    "--help" trace ok out "--failed" assert-contains
end

const TEXTS "import stdlib.sl
#greet [*, name:ptr | len:int] -> [*]
word greet 2drop end
#two [*, name:ptr, name_len:int, dir:ptr | dir_n:int] -> [* | n:int]
word two 2drop 2drop 1 end
#many [*, list:ptr | n:int] -> [*]
word many 2drop end
word main
    \"bob\" greet \"\" greet 16 as ptr 5 greet
    \"ann\" \"/tmp\" two drop
    \"zażółć\" many 0 7 many
    [ 1 2 3 ] 3 many
    0
end
"

test "an address with a length after it is a text where there is one"
    "p.sl" TEXTS write-scratch 2drop "p.sl --no-cache -o p --debug -p trace=greet,two,many" comp ok
    "--no-times greet two many -- p" trace ok
    err "greet(name: \"bob\")
greet(name: \"\")
greet(name: 0x10, len: 5)
two(name: \"ann\", dir: \"/tmp\") -> n: 1
many(list: \"zażółć\")
many(list: 0, n: 7)
many(list: 0x" assert-starts-with
    err ", n: 3)\n" assert-contains
end

const WAYS "import stdlib.sl
import async.sl
import process.sl
#step [*, who:int | n:int] -> [* | r:int]
word step let who n in yield n who * end end
#job [* | who:int] -> [*]
word job let who in 2 for i in who i step drop end end end
#child [* | n:int] -> [* | n:int]
word child dup 9 == if 0 @ drop end 1 + end
word main
    16 sched_new let s in
        s &job 1 sched_spawn_arg drop s &job 2 sched_spawn_arg drop s sched_run s sched_free
    end
    fork dup 0 == if drop 5 child exit end 0 waitpid nip wexitstatus puti cr
    6 child drop
    argc 1 > if \"true\" cmd_new cmd_exec drop end
    9 child drop
    0
end
"

test "tasks with stacks of their own, a process it makes, a crash and another program in its place"
    "w.sl" WAYS write-scratch 2drop "w.sl --debug --no-cache -o w" comp ok
    "--no-times step job child -- w" trace
    code 139 assert=
    out "6\n" assert-str=
    err "job(who: 1)
job(who: 2)
  step(who: 1, n: 0) -> r: 0
  step(who: 2, n: 0) -> r: 0
  step(who: 1, n: 1) -> r: 1
job returned
  step(who: 2, n: 1) -> r: 2
job returned
child(n: 6) -> n: 7
" assert-contains
    err "child(n: 9) did not return\n[the program was ended by SIGSEGV]\n" assert-contains
    "--no-times child -- w x" trace
    code 0 assert=
    err "child(n: 6) -> n: 7\n[the program became " assert-contains
end

test "a program that runs, with its threads: traced until N calls or Ctrl-C, unharmed"
    "--debug" target-build
    target-start
    "--no-times --first 20 tick --attach " g_target @ int>str str_cat trace ok
    err "tick(?)\n" assert-contains
    err "[2] tick" assert-contains err "[3] tick" assert-contains
    __db_tool "l2db" _sup_tool dup strlen cmd_new "--trace -o trace.out tick --attach" args g_target @ int>str cmd_arg
    scratch cmd_cwd cmd_spawn
    let pid in
        # (it traces)
        6000 for
            "trace.out" scratch-path 2dup is_file? if file_read drop else 2drop "" end "] tick" contains? if break end
            10 sleep_ms
        end
        pid SIGINT kill 0 assert=
        pid wait_code 0 assert=
    end
    "trace.out" scratch-path file_read drop "] tick" assert-contains
    # (nothing of it is left)
    "/proc/" g_target @ int>str str_cat "/maps" str_cat file_read drop " r-xp 00000000 00:00 0 \n" contains? 0 assert=
    target-ends
end
