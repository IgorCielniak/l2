# test_l2db - the debugger (tools/l2db.sl, `l2 db`) on programs the
# compiler under test builds with --debug: breakpoints on words and lines,
# run, continue, step, next, finish, stepi, the stacks, where, list, x,
# regs, a signal, the end, the arguments, and a program without a line
# table.

import ./tools_support.sl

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
    0 @
    rdrop
end
noinline

word main
    1 2 3
    bad
    0
end
"

#build [*, source, source_len, flags | flags_len] -> [*]
# Builds the source as the scratch directory's p, with the flags.
word build
    with s sn f fn in
        "p.sl" s @ sn @ write-scratch 2drop
        "p.sl --no-cache -o p " f @ fn @ str_cat comp ok
    end
end

#l2db [*, args, args_len, commands | commands_len] -> [*]
# Runs the debugger in the scratch directory with the arguments (split at
# spaces) and the commands as its input.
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
    out "0x0: 0x0  0\n" assert-contains
    out "Program received SIGSEGV\nbad at p.sl:5\n5\t    0 @\n" assert-contains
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
    "" "" l2db
    code 2 assert=
    err "usage: l2db PROGRAM" assert-contains
end
