# stack.sl: the errors of stack, the kinds of its words, the checks of a build
# with checks and the code of one without, the REPL.
#
#   tools/l2tests/run.sh tools/l2tests/test_stack.sl

import ./support.sl

const HEAD "import stdlib.sl
import stack.sl
type Fd int
const ROOM 3
const NAME \"x\"
stack points ROOM
stack fds:Fd 4
"

# Compiles HEAD (7 lines) and the source with the arguments (split at spaces).
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word compile-src
    let n nn s sn a an in
        n nn ".sl" str_cat HEAD s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

test-each "the errors of stack"
    ( "stack" "stack needs a name and a number of cells: stack points 64" "8:1" )
    ( "stack a" "stack needs a name and a number of cells: stack points 64" "8:1" )
    ( "stack a b" "a stack's size is a number of cells or a const, not 'b'" "8:9" )
    ( "stack a NAME" "a stack's size is a number of cells or a const, not 'NAME'" "8:9" )
    ( "stack a 0" "stack a: from 1 to 268435456 cells, not 0" "8:9" )
    ( "stack 5 6" "a stack's name is NAME or NAME:KIND, not '5'" "8:7" )
    ( "stack a:Zz 6" "stack a: there is no type 'Zz' before it" "8:7" )
    ( "stack a:str 6" "stack a: a kind of one cell, and str is 2" "8:7" )
    ( "stack points 6" "stack points: there is a word points@ already" "8:7" )
    ( "stack r 6" "stack r: there is a word r@ already" "8:7" )
    ( "word w stack a 6 end" "stack stands at the top level, not in the definition of 'w'" "8:8" )
    let s sn m mn w wn in
        "bad" s sn "\nword main 0 end\n" str_cat "--check" compile-src
        code 1 assert=
        err "error[stack-invalid]: " m mn str_cat "\n" str_cat assert-contains
        err "bad.sl:" w wn str_cat "\n" str_cat assert-contains
    end
end

test "the kinds of a stack's words"
    "k" "word main 5 >fds fds@ 3.5 >fds fds> as Fd drop \"a\" >fds drop drop 0 end\n" "-o k" compile-src
    code 1 assert=
    err "'>fds' takes x:Fd, but gets a float" assert-contains
    err "'>fds' takes x:Fd, but gets an int" assert-contains
end

const USES "
word fill 4 for i in i >points end end
word main
    argc 1 == if fill elif argc 2 == if points> drop else points@ drop end
    \"on\" puts
    0
end
"

test-each "the limits in a build with checks"
    ( "--debug" " in word fill" " in word main" ) ( "--check-memory" "" "" ) ( "-D L2_CHECK_STACKS" "" "" )
    ( "-O3 -D L2_CHECK_STACKS" "" "" ) ( "--check-dstack" "" "" ) ( "-O3 --check-dstack" "" "" )
    let o on f fn m mn in
        "u" USES o on " -o u" str_cat compile-src
        code 0 assert=
        "u" scratch-path cmd_new run
        rc -6 assert=
        err "error: the stack points is full (size 3) at >points" f fn str_cat "\n" str_cat assert-str=
        "u" scratch-path cmd_new "a" cmd_arg run
        rc -6 assert=
        err "error: the stack points is empty at points>" m mn str_cat "\n" str_cat assert-str=
        "u" scratch-path cmd_new "a" cmd_arg "b" cmd_arg run
        rc -6 assert=
        err "error: the stack points is empty at points@" m mn str_cat "\n" str_cat assert-str=
    end
end

test-each "no check without it"
    ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "--check-rstack" )
    let o on in
        "u" USES o on " --emit-asm -o u.asm" str_cat compile-src
        code 0 assert=
        "u.asm" read-scratch "stack_full" assert-not-contains
        "u.asm" read-scratch "is empty at" assert-not-contains
        # (the words of a stack not used are not there)
        "u.asm" read-scratch "fds_2e" assert-not-contains
    end
end

test "a private stack, and one of a file imported as something"
    "lib.sl" "import stack.sl\nstack __own 1\nstack open 1\nword own 1 >__own 2 >__own end\n" write-scratch 2drop
    "p" "import lib.sl as m\nword main argc 1 == if m.own else 1 >m.open 2 >m.open end 0 end\n" "-D L2_CHECK_STACKS -o p" compile-src
    code 0 assert=
    "p" scratch-path cmd_new run
    err "error: the stack __own is full (size 1) at >__own\n" assert-str=
    "p" scratch-path cmd_new "a" cmd_arg run
    err "error: the stack m.open is full (size 1) at >m.open\n" assert-str=
end

test "stack.sl itself imported as something"
    "lib.sl" "import stdlib.sl\nimport stack.sl as D\nD.stack pp 4\nprivate\nD.stack own 2\nend\nword both 5 >own own> >pp end\n" write-scratch 2drop
    "p" "import ./lib.sl as m\nword main m.both 3 >m.pp m.pp> puti m.pp@ puti cr 0 end\n" "-o p" compile-src
    code 0 assert=
    "p" scratch-path cmd_new run
    out "35\n" assert-str=
end

test-each "names of an import ... only"
    ( "import lib2.sl only open\nword >open drop end" "p.sl:8: import ... only >open: this file defines >open too" )
    ( "import lib2.sl only open\nstack open 2" "p.sl:8: import ... only open: this file defines open too" )
    ( "import lib2.sl only open\nstack __open 2\nword w 1 >__open 1 >open 1 >hid end" "unknown word '>hid'" )
    ( "import lib2.sl only >hid" "lib2.sl defines no public >hid" )
    let s sn m mn in
        "lib2.sl" "import stack.sl\nstack open 1\nprivate\n    stack hid 1\nend\n" write-scratch 2drop
        "p" s sn "\nword main 0 end\n" str_cat "--check" compile-src
        code 1 assert=
        err m mn assert-contains
    end
end

test "the checks of the REPL"
    l2s "--repl" cmd_arg "import stack.sl
stack p 2
1 >p 2 >p
p> puti
p.depth puti
stack p 1
3 >p p@ puti
4 >p
" cmd_stdin run
    out "l2> 2l2> 1l2> l2> 3l2> " assert-contains
    err "error: the stack p is full (size 1) at >p\n" assert-contains
end
