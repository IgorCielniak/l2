# test_l2db_ct - compile-time code in the debugger (tools/db/compile_time.sl, l2 db
# --ct, on l2s --ct-control): breakpoints on macros, compile-time words and
# lines, steps, the stacks, locals, expressions, what is read and emitted;
# macros of text step by step; template.sl's and enum.sl's words; an error
# stopped at before it unwinds; a breakpoint never reached, quitting in the
# middle; and --control, an editor's commands and the JSON answers.

import ./tools_support.sl
import poll.sl
import json.sl
import time.sl

global __db_tool            # the debugger this test built (a path), or 0

const WORDS "import stdlib.sl

macro sq (x) `$x $x *` emit ;

macro cube (x) `
    $x sq $x
    *
` emit ;

word join
    let a b in
        a \" \" string-append b string-append
    end
end
compile-only

# twice EXPR ;
word twice
    list-new let expr in
        begin
            ct-parser-consume let t in
                t token-lexeme \";\" string-equal? if break end
                expr t list-append expr!
            end
        again
        expr list>syntax expr list>syntax
        emit emit
        \"+\" \"drop\" join drop
        `+` emit
    end
end
immediate compile-only

word main
    twice 2 3 * ; puti cr
    cube 4 puti cr
    0
end
"

# Runs l2db --ct in the scratch directory: the compiler under test with the
# arguments (split at spaces), the commands as its input.
[*, args:ptr, args_len:int, commands:ptr | commands_len:int] -> [*]
word l2db
    let a an c cn in
        __db_tool "l2db" _sup_tool dup strlen cmd_new "--ct" cmd_arg compiler-path cmd_arg a an args
        scratch cmd_cwd "L2_ROOT" root cmd_env c cn cmd_stdin 120000 cmd_timeout run
    end
end

# The commands on the source, as p.sl.
[*, source:ptr, source_len:int, commands:ptr | commands_len:int] -> [*]
word stepped
    let s sn c cn in
        "p.sl" s sn write-scratch 2drop
        "p.sl" c cn l2db ok
    end
end

test "a compile-time word: breakpoints, next, the locals, where, the line it reads"
    WORDS "break twice\nb 28\ninfo\nrun\nn\nn\n\nwhere\nlocals\nc\nwhere\nlocals\nstack\nq\n" stepped
    out "(l2db) Breakpoint 1 at twice\n(l2db) Breakpoint 2 at p.sl:28\n(l2db) 1  twice\n2  p.sl:28\n" assert-contains
    out "Breakpoint 1, twice at p.sl:19\n19\t    list-new let expr in\n\t    ^\nreading `twice` at p.sl:35\n35\t    twice 2 3 * ; puti cr\n\t    ^\n" assert-contains
    out "(l2db) twice at p.sl:21\n" assert-contains
    out "(l2db) twice at p.sl:22\n22\t                t token-lexeme \";\" string-equal? if break end\n\t                ^\nreading `2` at p.sl:35\n35\t    twice 2 3 * ; puti cr\n\t          ^\n" assert-contains
    # (an empty line: next again)
    out "(l2db) twice at p.sl:23\n" assert-contains
    out "(l2db) => #0  twice at p.sl:23\n   #1  the source at p.sl:35\n" assert-contains
    out "(l2db) expr = []\nt = token `2` at p.sl:35\n" assert-contains
    out "Breakpoint 2, twice at p.sl:28\n" assert-contains
    out "emitted\n    | 2 3 *\n    | 2 3 *\n" assert-contains
    out "(l2db) expr = [token `2`, token `3`, token `*`]\n(l2db) <0>\n" assert-contains
    # (quit: the compile did not go on)
    out "the compile ended" assert-not-contains
end

test "step into a word and finish it, the callers' locals, conditions, expressions, the text emitted"
    WORDS "b 23 if expr list-length 2 ==\nr\nwatch expr list-length\nw nothere\nb join\nc\nstep\nwhere\nstack\nlocals\nframe 1\nlocals\np expr list-length 10 +\np \"x\" 1\np no-such\nfinish\ntext\nd\ninfo\nc\n" stepped
    out "Breakpoint 1, twice at p.sl:23\n" assert-contains
    out "reading `*` at p.sl:35\n" assert-contains
    out "1: expr list-length = 2\n" assert-contains
    out "2: nothere: unknown word 'nothere'" assert-contains
    out "Breakpoint 2, join at p.sl:11\n" assert-contains
    out "join at p.sl:12\n" assert-contains
    out "=> #0  join at p.sl:12\n   #1  twice at p.sl:28\n   #2  the source at p.sl:35\n" assert-contains
    out "(l2db) a = \"+\"\nb = \"drop\"\n" assert-contains
    out "(l2db) twice at p.sl:28\n" assert-contains
    out "(l2db) expr = [token `2`, token `3`, token `*`]\n(l2db) 13\n" assert-contains
    out "(l2db) \"x\" 1\n" assert-contains
    out "unknown word 'no-such'" assert-contains
    out "(l2db) emitted, not read yet\n    | 2 3 *\n    | 2 3 *\n" assert-contains
    out "all breakpoints deleted\n(l2db) no breakpoints\n(l2db) [the compile ended, exit status 0]\n" assert-contains
end

test "an expression changes nothing in the compile, also after compile-time code mapped memory"
    "import stdlib.sl
word make-list
    0 4096 3 0x22 -1 0 syscall.mmap drop
    list-new 1 list-append let l in
        l list-length drop
        list-new ct-parser-current \"7\" token-with-lexeme list-append ct-parser-inject
    end
end
immediate compile-only
word main make-list puti cr 0 end
"
    "b 5\nr\np l 5 list-append list-length\np l 5 list-append list-length\np l nothere\nd\nn\np l\nc\n" stepped
    out "(l2db) 2\n(l2db) 2\n(l2db) unknown word 'nothere'" assert-contains
    out "(l2db) [1]\n" assert-contains
    out "[the compile ended, exit status 0]\n" assert-contains
end

test "a macro of text: its expansion token by token, another in it, over it, out of it"
    WORDS "b cube\nr\nsi\ns\nsi\nwhere\nfinish\nr\nn\n\nn\nq\n" stepped
    out "Breakpoint 1, cube at p.sl:6\n6\t    $x sq $x\nexpands to  4 sq 4 * \nreading `4`, from `cube` at p.sl:36\n36\t    cube 4 puti cr\n" assert-contains
    out "expands to  4 [sq] 4 * \nreading `sq`, from `cube` at p.sl:36\n" assert-contains
    out "(l2db) sq at p.sl:3\n3\tmacro sq (x) `$x $x *` emit ;\nexpands to 4 4 *\n" assert-contains
    out "expands to 4 [4] *\n" assert-contains
    out "=> #0  sq (its text) at p.sl:3\n   #1  cube (its text) at p.sl:6\n   #2  the source at p.sl:36\n" assert-contains
    # (finish: what is left of sq read, back in cube)
    out "(l2db) cube at p.sl:7\n7\t    *\nexpands to  4 sq 4 [*] \n" assert-contains
end

const TYPES "import stdlib.sl
import lang/template.sl
import lang/enum.sl

variant Shape
    case circle r
    case square s
end

template Twice (T)
    word Twice.of dup T.add end
end

word int.add + end
make TwoInts Twice(int)

word area
    match
        [Shape.circle r] => r r * 3 *
        [Shape.square s] => s s *
    end
end

word main
    3 Shape.circle area puti cr
    4 TwoInts.of puti cr
    0
end
"

test "template.sl's make, enum.sl's variant and match: their code, the text they make"
    TYPES "step\nwhere\nb make\nc\nwhere\nfinish\ntext\nb _en-at-match\nc\nwhere\nq\n" stepped
    out "(l2db) variant at " assert-contains
    out "stdlib/lang/enum.sl:" assert-contains
    out "reading `variant` at p.sl:5\n5\tvariant Shape\n\t^\n" assert-contains
    out "Breakpoint 1, make at " assert-contains
    out "stdlib/lang/template.sl:" assert-contains
    out "reading `make` at p.sl:15\n15\tmake TwoInts Twice(int)\n" assert-contains
    out "    | word TwoInts.of dup int.add end\n" assert-contains
    out "Breakpoint 2, _en-at-match at " assert-contains
    out "reading `match` at p.sl:18\n18\t    match\n\t    ^\n" assert-contains
end

const HANDLER "import stdlib.sl

word on-word
    \"payload\" map-get drop \"name\" map-get drop
    \"bad\" string-equal? if
        \"no word may be named bad\" ct-parser-error
    end
end
compile-only
on-event word.compile.begin

word bad 1 end

word main 0 end
"

test "an event handler that fails: stopped there before it unwinds, or not"
    HANDLER "run\nwhere\nstack\nlocals\nc\n" stepped
    out "(l2db) error: no word may be named bad at p.sl:12\non-word at p.sl:6, for the event word.compile.begin\n6\t        \"no word may be named bad\" ct-parser-error\n" assert-contains
    out "=> #0  on-word at p.sl:6\n   #1  the source at p.sl:12\n" assert-contains
    # (the message is a compile's own, after it)
    err "no word may be named bad\n  --> " assert-contains
    out "[the compile ended, exit status 1]\n" assert-contains
    HANDLER "errors off\nrun\nq\n" stepped
    out "it does not stop at errors\n(l2db) [the compile ended, exit status 1]\n" assert-contains
    # (what a compile without the debugger says)
    err str_copy
    let ea en in "p.sl --check" comp err ea en assert-str= end
end

test "a breakpoint never reached, one on a line that is not compile-time code, the end and again"
    WORDS "b 36\nb nothere\nb join\nr\nc\nb join\nc\nstep\nk\nc\nrun\nq\n" stepped
    out "[the compile ended, exit status 0]\nbreakpoint 1 (p.sl:36) was never reached: no compile-time code ran there\nbreakpoint 2 (nothere) was never reached: no compile-time code ran there\n(l2db)" assert-contains
    out "breakpoint 3" assert-not-contains
    out "the compile is not running (run, or step)\n" assert-contains
    # (step without a compile: its first line)
    out "(l2db) twice at p.sl:19\n" assert-contains
end

test "breakpoints between lines, until, list; what is for a program; wrong commands"
    WORDS "b p.sl:20\nr\ninfo\nd 1\nuntil 28\nlist\nlist 1\nregs\nnonsense\nframe 7\nd 9\nunwatch 3\nb\nuntil\nlist x\nhelp\nq\n" stepped
    # (20 has no token: the next line that has one)
    out "Breakpoint 1, twice at p.sl:21\n" assert-contains
    out "twice at p.sl:28\n" assert-contains
    out "(l2db) 1  p.sl:20  (1 time)\n(l2db)" assert-contains
    out "=> 28\t        \"+\" \"drop\" join drop\n" assert-contains
    out "   1\timport stdlib.sl\n" assert-contains
    out "regs is for a program: compile-time code runs in the compiler\n" assert-contains
    out "unknown command 'nonsense' (help lists them)\n" assert-contains
    out "frame N (where numbers them)\n" assert-contains
    out "no breakpoint 9\n" assert-contains
    out "no watch 3\n" assert-contains
    out "until LINE\n" assert-contains
    out "list LINE\n" assert-contains
    out "errors [on|off]" assert-contains
end

test "nothing to run, no file, a wrong compiler, wrong descriptors"
    "p.sl" "word main 0 end\n" write-scratch 2drop
    "p.sl" "step\nq\n" l2db ok
    out "[the compile ended, exit status 0]\n" assert-contains
    __db_tool "l2db" _sup_tool dup strlen cmd_new "--ct" cmd_arg "" cmd_stdin run
    code 2 assert= err "l2db --ct [--control IN,OUT] COMPILER" assert-contains
    __db_tool "l2db" _sup_tool dup strlen cmd_new "--ct" cmd_arg "./nothere" cmd_arg "p.sl" cmd_arg scratch cmd_cwd "run\nq\n" cmd_stdin run ok
    out "the compile ended" assert-contains
    "p.sl --ct-control 9" comp code 0 > 1 assert= err "--ct-control" assert-contains
    "p.sl --ct-control" comp code 0 > 1 assert= err "--ct-control" assert-contains
end

# --control: the pipes

global g_cmds
global g_answers
global g_db
global g_line               # the answer read last (a new string)
global g_linen

# l2db --ct --control on the scratch directory's p.sl.
[*] -> [*]
word ctl-start
    open_pipe 0 assert= open_pipe 0 assert=
    let r1 w1 r2 w2 in
        r1 F_SETFD 0 syscall.fcntl drop w2 F_SETFD 0 syscall.fcntl drop
        __db_tool "l2db" _sup_tool dup strlen cmd_new "--ct" cmd_arg
        "--control" cmd_arg r1 as int int>str "," str_cat w2 as int int>str str_cat cmd_arg compiler-path cmd_arg "p.sl" cmd_arg
        scratch cmd_cwd "L2_ROOT" root cmd_env
        dup cmd_spawn 0 assert= g_db! cmd_free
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

# The commands' end: the debugger ends.
[*] -> [*]
word ctl-end
    g_cmds @ syscall.close drop
    g_db @ wait_code ignore
    g_answers @ syscall.close drop
end

test "--control: the state of a stop, a frame's, the watches, the end"
    "p.sl" WORDS write-scratch 2drop
    ctl-start
    "1 break p.sl:12" ctl answer
    "breakpoint.n" at-json json_int 1 assert=
    "2 watch a string-length" ctl answer got "{\"id\":2}" assert-str=
    "3 run" ctl answer got "{\"running\":" starts_with? 1 assert=
    answer
    "id" at-json json_int 3 assert=
    "state.reason" at-json json_str "breakpoint" assert-str=
    "state.frames.0.word" at-json json_str "join" assert-str=
    "state.frames.0.line" at-json json_int 12 assert=
    "state.frames.0.file" at-json json_str "/p.sl" ends_with? 1 assert=
    "state.frames.1.word" at-json json_str "twice" assert-str=
    "state.locals.1.value" at-json json_str "\"drop\"" assert-str=
    "state.watches.0.value" at-json json_str "1" assert-str=
    "state.source.line" at-json json_int 35 assert=
    "state.source.col" at-json json_int 17 assert=
    "state.source.token" at-json json_str ";" assert-str=
    "state.emitted" at-json json_str "2 3 *" assert-contains
    "4 frame 1" ctl answer
    "state.frame" at-json json_int 1 assert=
    "state.locals.0.name" at-json json_str "expr" assert-str=
    "5 print expr list-length" ctl answer got "{\"id\":5,\"text\":\"3\\n\"}" assert-str=
    "6 continue" ctl answer answer
    "end.code" at-json json_int 0 assert=
    "7 pause" ctl answer got "the compile is not running" assert-contains
    "8 quit" ctl
    g_db @ wait_code 0 assert=
    g_cmds @ syscall.close drop g_answers @ syscall.close drop
end

const SPIN "import stdlib.sl

word spin
    0
    begin
        1 +
        dup 0 < if break end
    again
    drop
end
immediate
compile-only

word main
    spin
    0
end
"

test "--control: an endless compile paused, ended; an error's stop; the editor gone"
    "p.sl" SPIN write-scratch 2drop
    ctl-start
    "1 run" ctl answer
    100 sleep_ms
    "2 print 1" ctl answer got "{\"id\":2,\"text\":\"the compile is running\\n\"}" assert-str=
    "3 pause" ctl answer got "{\"id\":3}" assert-str=
    answer
    "id" at-json json_int 1 assert=
    "state.reason" at-json json_str "pause" assert-str=
    "state.frames.0.word" at-json json_str "spin" assert-str=
    "4 continue" ctl answer
    # (a breakpoint set while it runs)
    "5 break p.sl:6" ctl answer
    "breakpoint.n" at-json json_int 1 assert=
    answer
    "state.breakpoint" at-json json_int 1 assert=
    "6 delete 1" ctl answer
    "7 continue" ctl answer
    "8 kill" ctl answer got "{\"id\":8}" assert-str=
    answer
    "end.signal" at-json json_str "SIGKILL" assert-str=
    "9 run" ctl answer
    "running" at-json json_int
    ctl-end
    0 syscall.kill 0 < 1 assert=
    "p.sl" HANDLER write-scratch 2drop
    ctl-start
    "1 run" ctl answer answer
    "state.reason" at-json json_str "signal" assert-str=
    "state.signal" at-json json_str "error: no word may be named bad" assert-str=
    "state.error.line" at-json json_int 12 assert=
    "state.event" at-json json_str "word.compile.begin" assert-str=
    ctl-end
end
