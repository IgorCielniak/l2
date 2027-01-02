# test_l2db - the debugger (tools/db/main.sl, `l2 db`) on programs the
# compiler under test builds with --debug: breakpoints on words and lines,
# run, continue, step, next, finish, stepi, the stacks, where, list, x,
# regs, a signal, the end, the arguments, and a program without a line
# table; locals, expressions, conditions, until; --control, an editor's
# commands and the JSON answers, with the program on a terminal of its own;
# and --attach, a program that runs, with its threads.

import ./tools_support.sl
import ./db_target.sl
import pty.sl
import poll.sl
import json.sl

global __db_tool            # the debugger this test built (a path), or 0

const PROG "import stdlib.sl

word sq
    dup *
end

word sum-sq
    0 swap
    for
        r@ sq +
    end
end

word main
    7 sq puti cr
    4 sum-sq puti cr
    argc 1 - puti cr
    3
end
"

const CRASH "import stdlib.sl

word bad
    5 >r
    0 as ptr @
    rdrop
end
noinline

word main
    1 2 3
    bad
    0
end
"

# Builds the source as the scratch directory's p, with the flags.
[*, source:ptr, source_len:int, flags:ptr | flags_len:int] -> [*]
word build
    let s sn f fn in
        "p.sl" s sn write-scratch 2drop
        "p.sl --no-cache -o p " f fn str_cat comp ok
    end
end

# Runs the debugger in the scratch directory with the arguments (split at
# spaces) and the commands as its input.
[*, args:ptr, args_len:int, commands:ptr | commands_len:int] -> [*]
word l2db
    let a an c cn in
        __db_tool "l2db" _sup_tool dup strlen cmd_new a an args
        scratch cmd_cwd c cn cmd_stdin 120000 cmd_timeout run
    end
end

test "breakpoints on words, the stacks, where, finish, next and step"
    PROG "--debug -O0" build
    "p" "break sq\ninfo\nrun\nstack\nwhere\nfinish\nstack\nnext\nstep\nstep\nstack\nquit\n" l2db
    ok
    out "Breakpoint 1 at 0x" assert-contains
    out ": sq, p.sl:4\n" assert-contains
    out "1  0x" assert-contains
    out "Breakpoint 1, sq at p.sl:4\n4\t    dup *\n" assert-contains
    out "(l2db) <1> 7\n" assert-contains
    out "#0  sq at p.sl:4\n#1  main at p.sl:15\n#2  _start\n" assert-contains
    out "Run till exit\nmain at p.sl:15\n" assert-contains
    out "(l2db) <1> 49\n" assert-contains
    out "49\nmain at p.sl:16\n16\t    4 sum-sq puti cr\n" assert-contains
    out "(l2db) sum-sq at p.sl:8\n8\t    0 swap\n" assert-contains
    out "(l2db) sum-sq at p.sl:9\n" assert-contains
    out "(l2db) <2> 0 4\n" assert-contains
end

test "a line's breakpoint, the return stack, an empty line, continue, delete and the end"
    PROG "--debug -O0" build
    "p a b" "b p.sl:10\nr\n.s\n.r\nn\n\nc\nc\ndelete\nc\nq\n" l2db
    ok
    out "Breakpoint 1 at 0x" assert-contains
    out ": sum-sq, p.sl:10\n" assert-contains
    out "Breakpoint 1, sum-sq at p.sl:10\n10\t        r@ sq +\n" assert-contains
    out "(l2db) <1> 0\n" assert-contains
    out "(l2db) <1> 4\n" assert-contains
    out "(l2db) sum-sq at p.sl:11\n" assert-contains
    out "(l2db) sum-sq at p.sl:10\n" assert-contains
    out "all breakpoints deleted" assert-contains
    out "30\n2\n[exited with code 3]\n" assert-contains
end

const MACROS "import stdlib.sl
macro sq `
    dup
    *` emit
;
macro sumsq (a b) `$a
    sq
    $b
    sq
    +` emit
;
word main
    3
    sq
    puti cr
    sumsq 3 4
    puti cr
    2 for
        5 sq drop
    end
    0
end
"

test "a macro is a frame: step into it, next over it, finish, where and breakpoints"
    MACROS "--debug -O0" build
    "p" "break 14\nrun\nwhere\nstep\nwhere\nstep\nstep\nnext\nnext\nnext\nstep\nstep\nwhere\nfinish\nq\n" l2db
    ok
    # (at its call, then in it)
    out "Breakpoint 1, main at p.sl:14\n14\t    sq\n(l2db) #0  main at p.sl:14\n#1  _start\n" assert-contains
    out "(l2db) sq at p.sl:3\n3\t    dup\n(l2db) #0  sq at p.sl:3\n#1  main at p.sl:14\n#2  _start\n" assert-contains
    out "(l2db) sq at p.sl:4\n4\t    *` emit\n(l2db) main at p.sl:15\n" assert-contains
    # (over sumsq; then the loop's)
    out "main at p.sl:16\n16\t    sumsq 3 4\n(l2db) main at p.sl:17\n" assert-contains
    out "25\nmain at p.sl:18\n" assert-contains
    out "#0  sq at p.sl:3\n#1  main at p.sl:19\n" assert-contains
    # (a macro's name, a line of it; a nested one's frames; stopped by a
    # breakpoint in a macro stepped over)
    "p" "break sq\nbreak 10\ninfo\nrun\nc\nwhere\nc\nc\nwhere\nfinish\nq\n" l2db
    ok
    out ": sq, p.sl:3 (4 places)\n" assert-contains
    out ": sumsq, p.sl:10\n" assert-contains
    out "Breakpoint 1, sq at p.sl:3\n" assert-contains
    out "Breakpoint 2, sumsq at p.sl:10\n" assert-contains
    out "#0  sumsq at p.sl:10\n#1  main at p.sl:16\n" assert-contains
    out "#0  sq at p.sl:3\n#1  sumsq at p.sl:7\n#2  main at p.sl:16\n" assert-contains
    out "Run till exit\nmain at p.sl:17\n" assert-contains
    "p" "break 16\nbreak 4\nrun\ndelete 2\nc\nbreak 4\nnext\ndelete\nnext\nq\n" l2db
    ok
    out "Breakpoint 1, main at p.sl:16\n" assert-contains
    out "Breakpoint 3, sq at p.sl:4\n" assert-contains
end

test "where, asked before and after a step into a word inlined where the program is"
    "import stdlib.sl
import core/linux.sl
word deep 1 drop end
word two drop deep syscall.getppid drop end
word main 7 two 0 end
" "--debug" build
    "p" "break two\nrun\nstep\nstep\nwhere\nstep\nwhere\nq\n" l2db
    ok
    out "(l2db) #0  two at p.sl:4\n#1  main at p.sl:5\n#2  _start\n(l2db) syscall.getppid at " assert-contains
    out "(l2db) #0  syscall.getppid at " assert-contains
end

test "list, a line in main's file, and the commands without a program"
    PROG "--debug -O0" build
    "p" "list 4\nbreak 15\nstack\ncontinue\nfrobnicate\nbreak nothere\ninfo\nq\n" l2db
    ok
    out "   1\timport stdlib.sl\n" assert-contains
    out "   4\t    dup *\n" assert-contains
    out ": main, p.sl:15\n" assert-contains
    out "(l2db) the program is not running (run starts it)\n" assert-contains
    out "unknown command 'frobnicate' (help lists them)" assert-contains
    out "no code for nothere" assert-contains
    out "  main at p.sl:15\n" assert-contains
end

test "a signal, stepi, regs and x"
    CRASH "--debug -O0" build
    "p" "break bad\nrun\nstepi\nregs\nx 0 1\nc\nwhere\nc\nc\nq\n" l2db
    ok
    out "Breakpoint 1, bad at p.sl:4\n" assert-contains
    out "(l2db) 0x" assert-contains
    out "rip  0x" assert-contains
    out "r12  0x" assert-contains
    out "0x0: cannot be read\n" assert-contains
    out "Program received SIGSEGV\nbad at p.sl:5\n5\t    0 as ptr @\n" assert-contains
    out "#0  bad at p.sl:5\n#1  main at p.sl:12\n" assert-contains
    # (the crash handler's report, then the signal again)
    out "[ended by SIGSEGV]" assert-contains
end

test "a program without a line table"
    PROG "-O0" build
    "p" "break sq\nrun\nstack\nstep\nfinish\nc\nq\n" l2db
    ok
    out "no line table (build with --debug for source lines)" assert-contains
    out "Breakpoint 1, sq\n" assert-contains
    out "(l2db) <1> 7\n" assert-contains
    out "no line table (built without --debug): stepi goes an instruction" assert-contains
    out "Run till exit\nmain\n" assert-contains
end

test "not a program"
    "p.sl" PROG write-scratch 2drop
    "p.sl" "q\n" l2db
    code 1 assert=
    out "l2db: not an x86-64 ELF program: p.sl" assert-contains
    "nothing" "q\n" l2db
    code 1 assert= out "l2db: cannot read " assert-contains out "nothing: No such file or directory" assert-contains
    "" "" l2db
    code 2 assert=
    err "usage: l2db [--control IN,OUT] PROGRAM" assert-contains
end

const LOCALS "import stdlib.sl
import lang/gvars.sl
import float.sl
struct Pt field x field y i32 end
struct Box field at Pt field tags u8 4 field next Box* field w f64 end
global counter
word leaf
    let k in
        k 1 + counter @ + counter!
    end
end
noinline
word look
    let b:Box r:float s:str in
        5 for i in
            i leaf
            i let u in u drop end
        end
        b.at.x@ s nip +
    end
end
noinline
word main
    Box.size alloc as Box
    let b:Box in
        b 5 Box.at.x! -7 b.at.y! b b.next! 1.5 b.w!
        77 88
        b 2.5 \"say \\\"hi\\\"\\n\" look puti cr
        2drop
    end
    3
end
"

test "locals of the word and of its callers, and what print computes"
    LOCALS "--debug" build
    "p" "b p.sl:16 if i 3 ==\nr\nlo\np i 2 *\np b.at\np b.at.y@\np b.w@ 2.0 f*\np 1 b.tags@[]\np s\np s \"say\" streq\np counter\np counter @ 1 +\np + \np 1 0 /\np nothere\np 1000 @\np b.nofield@\nframe 1\np b.at.x@\np i\nframe 9\nq\n" l2db
    ok
    out "Breakpoint 1 at 0x" assert-contains
    out ": look, p.sl:16 if i 3 ==\n" assert-contains
    out "Breakpoint 1, look at p.sl:16\n16\t            i leaf\n(l2db) i = 3\ns = \"say \\\"hi\\\"\\n\"\nr = 2.5\nb = Box(at: Pt(x: 5, y: -7), tags: [0, 0, 0, 0], next: 0x" assert-contains
    out ", w: 1.5)\n(l2db) 6\n(l2db) Pt(x: 5, y: -7)\n(l2db) -7\n(l2db) 3.0\n(l2db) 0\n(l2db) \"say \\\"hi\\\"\\n\"\n(l2db) 0\n(l2db) 6\n(l2db) 7\n(l2db) 165\n" assert-contains
    out "(l2db) a division by 0\n(l2db) unknown word 'nothere'" assert-contains
    out "(l2db) cannot read 0x3e8\n(l2db) no field nofield\n(l2db) #1  main at p.sl:28\n28\t" assert-contains
    out "(l2db) 5\n(l2db) unknown word 'i'" assert-contains
    out "(l2db) no frame 9\n" assert-contains
end

test "a local with its length beside it is a text where there is one"
    "import stdlib.sl
word show
    let name name_len k at n in
        k drop
    end
end noinline
word main \"bob\" 7 \"zażółć\" show 1 2 3 [ 1 2 ] 2 show 0 end
" "--debug" build
    "p" "break p.sl:4\nrun\nlocals\nprint name\nprint name_len\nprint name u8@\nprint at 1 +\nc\nlocals\nq\n" l2db
    out "n = 10\nat = \"zażółć\"\nk = 7\nname_len = 3\nname = \"bob\"\n(l2db) \"bob\"\n(l2db) 3\n(l2db) 98\n(l2db) 4" assert-contains
    out "n = 2\nat = 1" assert-contains out "name_len = 2\nname = 1\n" assert-contains
end

test "enums, bits, variants, texts and bytes by their types; nil and bad addresses"
    "shp.sl" "import stdlib.sl
import lang/enum.sl
enum Kind small 3 big end
struct Dot field k Kind end
" write-scratch 2drop
    "import stdlib.sl
import lang/enum.sl
import ./shp.sl as S
enum Color red green 5 blue end
bits Perm r w x end
struct Vec field x f64 field y f32 end
variant Shape case dot case rect w:int c:Color v:Vec end
struct Thing
    field name ptr field name_len int field q char* field c Color field pos Vec field path Vec 2
    field pm Perm field pay 5 field next Thing* field sh Shape
end
word look
    let p:Thing c:Color m:Perm s:Shape z:Thing b:Thing d:S.Dot e:Shape in
        d drop
    end
end
word main
    Thing.size alloc as Thing S.Dot.size alloc as S.Dot let p:Thing d:S.Dot in
        p Thing.size memzero d S.Dot.size memzero 4 as S.Kind d.k!
        \"hello\" p.name_len! p.name! \"zero\" drop p.q! Color.blue p.c! 1.5 p.pos.x!
        Perm.r Perm.x bor as Perm p.pm! Shape.dot p.sh! -0.5 p.pos.y!
        p Color.green 9 as Perm 2 9 as Color p.pos.addr Shape.rect 0 as Thing 16 as Thing d p.sh@ look
    end 0
end
" "--debug" build
    "p" "break p.sl:14\nrun\nlocals\nprint p.sh@\nprint p.path\nprint 1 p.path@[]\nprint p.pay\nprint p.q@\nprint p.c@\nprint p.c@ 1 +\nquit\n" l2db
    out "e = Shape.dot
d = S.Dot(k: S.Kind.big)
b = Thing(<cannot read 0x10>)
z = Thing(nil)
s = Shape.rect(w: 2, c: Color(9), v: Vec(x: 1.5, y: -0.5))
m = Perm.r|Perm(0x8)
c = Color.green
p = Thing(name: \"hello\", name_len: 5, q: \"zero\", c: Color.blue, pos: Vec(x: 1.5, y: -0.5), path: [Vec(x: 0.0, y: 0.0), Vec(x: 0.0, y: 0.0)], pm: Perm.r|Perm.x, pay: <5 bytes>, next: 0x0, sh: Shape.dot)
(l2db) Shape.dot
(l2db) [Vec(x: 0.0, y: 0.0), Vec(x: 0.0, y: 0.0)]
(l2db) Vec(x: 0.0, y: 0.0)
(l2db) <5 bytes>
(l2db) \"zero\"
(l2db) Color.blue
(l2db) 7
" assert-contains
end

test "a local's address in an expression"
    "import stdlib.sl
word bump let p n in p p @ n + ! end end
noinline
word look
    5 let t in
        &t 3 bump
        t puti cr
        &t 4 bump
        t puti cr
    end
end
noinline
word main look 0 end
" "--debug" build
    "p" "b look\nr\nn\nw t\np &t @\nn\np &t @ 2 *\np &u\nd\nc\nq\n" l2db
    ok
    # (a watch sees what is written through it)
    out "t = 5\n(l2db) 5\n(l2db) look at p.sl:7\n7\t        t puti cr\nt = 8\n(l2db) 16\n(l2db) unknown word '&u'" assert-contains
end

test "until, watched expressions and a condition that cannot be computed"
    LOCALS "--debug" build
    "p" "w counter\nb leaf if zz\nr\nd\nuntil 19\nw b.at.x@\nn\nunwatch 1\nuntil 999\nw 1 2 +\nuw\nc\nq\n" l2db
    ok
    out "(l2db) watch 1: counter\n" assert-contains
    out "the condition of breakpoint 1: unknown word 'zz'" assert-contains
    out "Breakpoint 1, leaf at p.sl:8\n" assert-contains
    out "(l2db) look at p.sl:19\n19\t        b.at.x@ s nip +\ncounter = 15\n" assert-contains
    out "(l2db) b.at.x@ = 5\n" assert-contains
    out "counter = 15\nb.at.x@ = " assert-contains
    out "(l2db) no code for 999\n" assert-contains
    out "(l2db) 1 2 + = 3\n" assert-contains
    out "[exited with code 3]\n" assert-contains
end

test "until a line that is at several places stops once, and leaves nothing behind"
    MACROS "--debug -O0" build
    "p" "b main\nr\nuntil 3\nd 1\nc\nq\n" l2db
    ok
    out "sq at p.sl:3\n3\t    dup\n(l2db) (l2db) 9\n25\n[exited with code 0]\n" assert-contains
end

# --control: the pipes, the debugger and its terminal

global g_cmds
global g_answers
global g_term
global g_db
global g_line               # the answer read last (a new string)
global g_linen

# l2db --control on the scratch directory's p, on a terminal.
[*] -> [*]
word ctl-start
    open_pipe 0 assert= open_pipe 0 assert=
    let r1 w1 r2 w2 in
        r1 F_SETFD 0 syscall.fcntl drop w2 F_SETFD 0 syscall.fcntl drop
        __db_tool "l2db" _sup_tool dup strlen cmd_new
        "--control" cmd_arg r1 as int int>str "," str_cat w2 as int int>str str_cat cmd_arg "p" cmd_arg "one" cmd_arg
        scratch cmd_cwd 60000 cmd_timeout
        20 80 pty_spawn 0 assert= g_term! g_db!
        r1 syscall.close drop w2 syscall.close drop
        w1 g_cmds! r2 g_answers!
    end
end

# A command's line sent.
[*, addr:ptr | len:int] -> [*]
word ctl g_cmds @ -rot "\n" str_cat write_all ignore end

# The next answer read ("" at the end, or after 20 seconds without one).
[*] -> [*]
word answer
    256 strbuf_new
    begin
        g_answers @ POLLIN 20000 wait_fd ignore not if break end
        g_answers @ g_line 1 syscall.read 1 != if break end
        g_line @ 255 band dup 10 == if drop break end
        strbuf_append_char
    again
    strbuf_detach g_linen! g_line!
end

[*] -> [*, any | any]
word got g_line @ g_linen @ end

# The answer's member at the path (names and numbers with dots; 0: none).
[*, path:ptr | path_len:int] -> [* | node:ptr]
word at-json
    46 split_char got json_parse
    let sl node in
        sl strlist_len for i in
            sl i strlist_get 2dup parse_int
            if nip nip node swap json_at else drop node -rot json_get end node!
        end
        node
    end
end

[*] -> [*]
word ctl-end
    g_cmds @ syscall.close drop
    g_term @ 2000 pty_read_all 2drop
    g_db @ wait_code ignore
    g_answers @ syscall.close drop g_term @ syscall.close drop
end

test "--control: JSON answers, the program's text on its terminal, its end"
    LOCALS "--debug" build
    ctl-start
    "1 break p.sl:16 if i 2 ==" ctl answer
    got "{\"id\":1,\"text\":\"Breakpoint 1 at 0x" starts_with? 1 assert=
    "breakpoint.word" at-json json_str "look" assert-str=
    "breakpoint.line" at-json json_int 16 assert=
    "breakpoint.file" at-json json_str "/p.sl" ends_with? 1 assert=
    "2 watch b.at" ctl answer got "{\"id\":2}" assert-str=
    "3 watch zz" ctl answer
    "4 run" ctl answer got "{\"running\":" starts_with? 1 assert=
    answer
    "id" at-json json_int 4 assert=
    "state.reason" at-json json_str "breakpoint" assert-str=
    "state.breakpoint" at-json json_int 1 assert=
    "state.frames.0.line" at-json json_int 16 assert=
    "state.frames.1.word" at-json json_str "main" assert-str=
    "state.stack.count" at-json json_int 2 assert=
    "state.stack.top.0" at-json json_int 88 assert=
    "state.locals.0.name" at-json json_str "i" assert-str=
    "state.locals.0.value" at-json json_str "2" assert-str=
    "state.watches.0.value" at-json json_str "Pt(x: 5, y: -7)" assert-str=
    "state.watches.1.error" at-json json_str "unknown word 'zz'" starts_with? 1 assert=
    "5 frame 1" ctl answer
    "state.frame" at-json json_int 1 assert=
    "state.locals.0.name" at-json json_str "b" assert-str=
    "6 print b.at.x@" ctl answer got "{\"id\":6,\"text\":\"5\\n\"}" assert-str=
    "7 nonsense" ctl answer got "{\"id\":7,\"text\":\"unknown command 'nonsense' (help lists them)\\n\"}" assert-str=
    "8 continue" ctl answer
    "end.code" at-json json_int 3 assert=
    g_term @ 500 pty_read_all "14\r\n" assert-str=
    "9 pause" ctl answer got "the program is not running" assert-contains
    "10 quit" ctl
    g_db @ wait_code 0 assert=
    ctl-end
end

const WAITS "import stdlib.sl
import time.sl
word tick
    drop
    5 sleep_ms
end
noinline
word main
    16 alloc let b in 0 b 16 syscall.read puti cr end
    begin
        7 tick
    again
end
"

test "--control: commands while the program runs or waits for input"
    WAITS "--debug" build
    ctl-start
    "1 run" ctl answer
    # (it waits in a read of its terminal: pause stops it there)
    100 sleep_ms
    "2 print 1" ctl answer got "{\"id\":2,\"text\":\"the program is running\\n\"}" assert-str=
    "3 pause" ctl answer got "{\"id\":3}" assert-str=
    answer
    "id" at-json json_int 1 assert=
    "state.reason" at-json json_str "pause" assert-str=
    "state.frames" at-json json_len 1 > 1 assert=
    "4 continue" ctl
    # (the read goes on and gets what is typed)
    g_term @ "abc\n" write_all ignore
    100 sleep_ms
    "5 break p.sl:5" ctl answer
    "breakpoint.word" at-json json_str "tick" assert-str=
    answer
    "id" at-json json_int 4 assert=
    "state.breakpoint" at-json json_int 1 assert=
    "breakpoint" at-json 0 assert=
    "6 delete 1" ctl answer
    "7 continue" ctl "8 kill" ctl
    answer got "{\"id\":8}" assert-str=
    answer
    "end.signal" at-json json_str "SIGKILL" assert-str=
    g_term @ 500 pty_read_all "4\r\n" assert-contains
    # (the editor gone: the program and the debugger end)
    "9 run" ctl answer
    "running" at-json json_int
    ctl-end
    0 syscall.kill 0 < 1 assert=
end

# The command (its number is id) and its answer: one that says the program runs
# may come before.
[*, cmd:ptr, cmd_len:int | id:int] -> [*]
word ctl-to
    let id in
        ctl
        2 for
            answer
            "id" at-json let n in n if n json_int id == if break end end end
        end
    end
end

test "--control: recorded, and in the past"
    LOCALS "--debug -O0" build
    ctl-start
    "1 break look" ctl answer
    "2 run" 2 ctl-to
    "state.recording" at-json 0 assert=
    "3 record" ctl answer got "{\"id\":3,\"text\":\"Recording from here\\n\"}" assert-str=
    "4 next" 4 ctl-to
    "state.recording" at-json 0 != 1 assert= "state.past" at-json 0 assert=
    "state.frames.0.line" at-json json_int
    let l in
        "5 next" 5 ctl-to
        "6 rnext" 6 ctl-to
        "state.past" at-json 0 != 1 assert=
        "state.reason" at-json json_str "back" assert-str=
        "state.frames.0.line" at-json json_int l assert=
    end
    "7 goto end" 7 ctl-to
    "state.past" at-json 0 assert=
    "state.reason" at-json json_str "present" assert-str=
    "8 record off" ctl answer
    "9 state" ctl answer "state.recording" at-json 0 assert=
    "10 quit" ctl
    ctl-end
end

test "--control: a fault, and what is wrong with the descriptors"
    CRASH "--debug -O0" build
    ctl-start
    "1 run" ctl answer answer
    "state.signal" at-json json_str "SIGSEGV" assert-str=
    "state.frames.0.word" at-json json_str "bad" assert-str=
    "state.frames.0.line" at-json json_int 5 assert=
    ctl-end
    "--control x p" "" l2db
    code 2 assert=
    err "usage: l2db [--control IN,OUT] PROGRAM" assert-contains
end

# --attach

# l2db on the target with the commands.
[*, commands:ptr | commands_len:int] -> [*]
word attached
    let c cn in "--attach " g_target @ int>str str_cat c cn l2db end
end

test "--attach: where it is, its threads, breakpoints and steps, and it runs on"
    "--debug" target-build
    target-start
    "where\nthreads\nbreak tick\nc\nn\nlocals\nn\nfinish\nthread 1\nthread 9\ndetach\n" attached ok
    out "Attached to " g_target @ int>str str_cat ", " str_cat starts_with? 1 assert=
    out "/t (3 threads), stopped in\n#0  syscall3 at " assert-contains
    out "  main at t.sl:42\n" assert-contains
    out "* 1  " g_target @ int>str str_cat "  syscall3 at " str_cat assert-contains
    out "\n  3  " assert-contains
    out "Breakpoint 1, tick at t.sl:9\n" assert-contains
    out "(l2db) k = " assert-contains
    out "tick at t.sl:10\n" assert-contains
    out "tick at t.sl:11\n" assert-contains
    out "worker at t.sl:1" assert-contains
    out "no thread 9" assert-contains
    out "Detached from " g_target @ int>str str_cat ": it runs on\n" str_cat assert-contains
    target-ends
end

test "--attach again and again: at a breakpoint, in the middle of steps, left by the end of the input"
    "--debug" target-build
    target-start
    12 for
        "break tick\nc\nn\n" attached ok out "Breakpoint 1, tick" assert-contains
        "break t.sl:19 if k 2 ==\nc\nc\ns\nq\n" attached ok out "Breakpoint 1, worker at t.sl:19" assert-contains
        "thread 2\nstepi\nstepi\ndetach" attached ok
    end
    target-ends
end

test "--attach: a --pie program, one without --debug, one built again since"
    "--debug --pie" target-build
    target-start
    "break tick\nc\nwhere\nprint g_n @ 0 >\n" attached ok
    out "#0  tick at t.sl:9\n#1  worker at t.sl:1" assert-contains
    out "(l2db) 1\n" assert-contains
    # (the program's file replaced under it)
    "t" scratch-path unlink ignore
    "-O3" target-build
    "break tick\nc\n" attached ok
    out "/t was built again since the program started" assert-contains
    out "Breakpoint 1, tick at t.sl:9" assert-contains
    target-ends
    target-start
    "where\nthreads\n" attached ok
    out "no line table" assert-contains
    out "main\n" assert-contains
    out "\n  3  " assert-contains
    target-ends
end

test "--attach: a program that cannot stop (its child has not left vfork): the signal ends l2db, not the program"
    "import stdlib.sl
import core/linux.sl
import core/mem.sl
[* | ts:ptr:rdi] -> [* | pid:int:rax]
:asm vfork_sleep {
    mov eax, 58
    syscall
    test eax, eax
    jnz .parent
    xor esi, esi
    mov eax, 35
    syscall
    xor edi, edi
    mov eax, 60
    syscall
.parent:
} ;
word busy \"busy\\n\" write_buf end
noinline
word main
    # (any process may attach to it)
    0x59616d61 -1 0 0 0 syscall.prctl drop
    \"up\\n\" write_buf
    32 alloc let t in
        0 t 1 syscall.read drop
        t 600 ! t 8 + 0 !
        t vfork_sleep drop
        t 1 !
        begin busy t 0 syscall.nanosleep drop again
    end
end
" "--debug" build
    __db_tool "l2db" _sup_tool let tool in
        "sh" cmd_new "-c" cmd_arg
        "till() { i=0; while [ $i -lt 3000 ]; do if eval \"$1\"; then return; fi; i=$((i+1)); sleep 0.02; done; echo \"never: $1\"; }
        mkfifo go in
        ./p <go >log & v=$!; exec 7>go
        till 'grep -q up log'
        \"$L2DB\" --attach $v <in >said 2>&1 & db=$!; exec 8>in
        printf 'break busy\\ncontinue\\n' >&8
        till 'grep -q \"Breakpoint 1 at\" said'
        sleep 0.2; echo x >&7
        till 'grep -q \"State:.*D\" /proc/$v/status'
        kill -$SIG $db; sleep 1.2; kill -$SIG $db 2>/dev/null
        wait $db; echo \"ended $?\"
        cat said
        kill $(cat /proc/$v/task/$v/children)
        till 'grep -q busy log'
        kill -0 $v && echo lives
        kill -9 $v" cmd_arg
        "L2DB" tool dup strlen cmd_env "SIG" "TERM" cmd_env scratch cmd_cwd 200000 cmd_timeout run
    end
    out "ended 143\n" starts_with? 1 assert=
    out "l2db: the program does not answer\n" assert-contains
    out "never" contains? 0 assert=
    out "lives\n" ends_with? 1 assert=
end

test "--attach: what cannot be attached to"
    "--debug" target-build
    "--attach x" "" l2db code 1 assert= out "attach PID: the number of a process" assert-contains
    "--attach 1" "" l2db code 1 assert=
    "--attach 999999999" "" l2db code 1 assert= out "no process 999999999" assert-contains
    "--attach" "" l2db code 2 assert= err "l2db --attach PID" assert-contains
    "sleep" cmd_new "20" cmd_arg cmd_tied dup cmd_spawn 0 assert=
    let c pid in
        50 sleep_ms
        "--attach " pid as int int>str str_cat "" l2db code 1 assert=
        out "which is not an L2 program l2db knows" assert-contains
        pid SIGKILL syscall.kill drop c pid cmd_wait_status ignore
    end
end

const THREADS "import stdlib.sl
import threads.sl
word half
    let k in
        k 2 /
    end
end noinline
word worker 0 50 for 10 half + end + end
word main
    &worker 0 thread_spawn ignore &worker 1 thread_spawn ignore
    thread_join puti cr thread_join puti cr
    3
end
"

test "a program with threads started by l2db"
    THREADS "--debug" build
    "p" "break half\nrun\nthreads\nc\nn\ndelete\nc\nrun\nbreak half\nrun\nc\nkill\n" l2db ok
    out "] Breakpoint 1, half at p.sl:4" assert-contains
    out "251\n250\n" assert-contains
    out "[exited with code 3]" assert-contains
end

test "--control: attach and detach"
    "--debug" target-build
    target-start
    open_pipe 0 assert= open_pipe 0 assert=
    let r1 w1 r2 w2 in
        r1 F_SETFD 0 syscall.fcntl drop w2 F_SETFD 0 syscall.fcntl drop
        __db_tool "l2db" _sup_tool dup strlen cmd_new
        "--control" cmd_arg r1 as int int>str "," str_cat w2 as int int>str str_cat cmd_arg
        scratch cmd_cwd 60000 cmd_timeout cmd_spawn 0 assert= g_db!
        r1 syscall.close drop w2 syscall.close drop
        w1 g_cmds! r2 g_answers!
    end
    "1 where" ctl answer got "no program (attach PID debugs one that runs)" assert-contains
    "2 attach 999999999" ctl answer got "{\"id\":2,\"text\":\"no process 999999999\\n\"}" assert-str=
    "3 attach " g_target @ int>str str_cat ctl answer
    "state.reason" at-json json_str "attach" assert-str=
    "state.thread" at-json json_int 1 assert=
    "state.threads" at-json json_len 3 assert=
    "4 break tick" ctl answer "breakpoint.word" at-json json_str "tick" assert-str=
    "5 continue" ctl answer
    "state.reason" at-json json_str "breakpoint" assert-str=
    "state.thread" at-json json_int 1 > 1 assert=
    "6 delete" ctl answer
    "7 continue" ctl 50 sleep_ms "8 pause" ctl answer answer
    "state.reason" at-json json_str "pause" assert-str=
    "9 detach" ctl answer "detached" at-json 0 != 1 assert=
    "10 attach " g_target @ int>str str_cat ctl answer
    "state.reason" at-json json_str "attach" assert-str=
    # (the editor gone while it runs, a breakpoint in it)
    "11 break t.sl:19 if k 9 ==" ctl answer
    "12 continue" ctl 50 sleep_ms
    g_cmds @ syscall.close drop
    g_db @ wait_code 0 assert=
    g_answers @ syscall.close drop
    target-ends
end
