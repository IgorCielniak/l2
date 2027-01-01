# The stack checks in a process beside the one that makes the code
# (selfhost/l2s_split.sl): with L2_SPLIT=1 each program is built so, with
# L2_SPLIT=0 by one process, and nothing tells them apart: the exit status,
# what is printed, the program.
#
#   selfhost/l2s tools/l2tests/test_split.sl -o build/l2tests/test_split
#   build/l2tests/test_split

import ./tools_support.sl

# p.sl built with the arguments and L2_SPLIT: its status, what it printed and
# the program's bytes (none: not built) in one text.
[*, args:str | split:str] -> [* | told:str]
word built
    let args:str split:str in
        "x" scratch-path unlink ignore
        "p.sl --no-cache -o x --temp-dir t" split str_cat " " str_cat args str_cat comp-cmd
        "L2_SPLIT" split cmd_env "L2_CACHE_DIR" cmd_unset_env run
        code int>str "\n--- out\n" str_cat out str_cat "\n--- err\n" str_cat err str_cat "\n--- x\n" str_cat "x" read-scratch str_cat
    end
end

const CLEAN "import stdlib.sl
import str.sl
import lang/gvars.sl
struct Pair
    field a int
    field b int
end
global total
[*, p:Pair | n:int] -> [*]
word add-to let p:Pair n in n p.a+! p.b@ total@ + total! end end
[* | s:str] -> [*, n:int | err:Err]
word twice parse_int not if -22 else 2 * 0 end end
[* | s:str] -> [*, n:int, m:int | err:Err]
word both-of let s:str in s twice ?ret s twice ?ret 0 end end
[*] -> [* | code:int]
word main
    Pair.size alloc let p:Pair in
        3 p.a! 4 p.b!
        5 for p 1 add-to end
        p.a@ puti cr total@ puti cr
    end
    \"21\" both-of if 2drop 9 9 end puti cr puti cr
    0
end
"
const NO_EFFECT "import stdlib.sl\nword twice 2 * end\n[*] -> [* | code:int]\nword main 4 twice puti cr 0 end\n"
const WRONG "import stdlib.sl\n[* | n:int] -> [*]\nword twice 2 * end\n[*] -> [* | code:int]\nword main 4 twice 0 end\n"
const CALL_SITE "import stdlib.sl\n[*] -> [* | code:int]\nword main 4 memcpy 0 end\n"
const KIND "import stdlib.sl\n[*] -> [* | code:int]\nword main \"abc\" 0 ! 0 end\n"
const UNKNOWN "import stdlib.sl\n[*] -> [* | code:int]\nword main 4 no-such-word 0 end\n"
const UNUSED "import stdlib.sl\n[*] -> [*]\nword never end\n[*] -> [* | code:int]\nword main 1 let a in end 0 end\n"

test-each "one process or two: the same" ( CLEAN "" ) ( CLEAN "-O3" ) ( CLEAN "--debug" ) ( CLEAN "-O0" )
    ( NO_EFFECT "" ) ( NO_EFFECT "--Werror" ) ( NO_EFFECT "--no-effects" ) ( WRONG "" ) ( CALL_SITE "" ) ( KIND "" )
    ( UNKNOWN "" ) ( UNUSED "-W all" ) ( UNUSED "-W all -O3" ) ( CLEAN "--check-memory" ) ( CLEAN "--artifact obj" )
    ( CLEAN "--backend nasm" ) ( CLEAN "--no-artifact" ) ( CLEAN "--run" )
    let text:str args:str in
        "p.sl" text write-scratch 2drop
        args "0" built args "1" built assert-str=
    end
end

test "the program of two runs"
    "p.sl" CLEAN write-scratch 2drop
    "" "1" built "0\n" starts_with? assert-true
    "x" exe-out "8\n20\n42\n42\n" assert-str=
end

test "a folder that cannot be made"
    "p.sl" CLEAN write-scratch 2drop
    "f" "a file" write-scratch 2drop
    "-o f/x" "0" built "-o f/x" "1" built assert-str=
end
