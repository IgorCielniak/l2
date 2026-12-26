# hook.sl: the errors of hook and is, a handler checked against its hook, the
# code of a call, the descriptions, compile-time code and the REPL.
#
#   tools/l2tests/run.sh tools/l2tests/test_hook.sl

import ./support.sl

const HEAD "import stdlib.sl
import quot.sl
import hook.sl
kind Fd int
struct P field x i32 end
struct Q field x i32 end
#h [*, p:P, fd:Fd | n:int] -> [* | r:Fd]
# Called for each P.
hook h
"

#compile-src [*, name, name_len, src, src_len, args | args_len] -> [*]
# Compiles HEAD (9 lines) and the source with the arguments (split at spaces).
word compile-src
    let n nn s sn a an in
        n nn ".sl" str_cat HEAD s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

test-each "the errors of hook and is"
    ( "hook" "hook-invalid" "hook needs a name after it" "10:1" )
    ( "hook a" "hook-invalid" "hook a needs its effect: a comment `#a [*, code:int] -> [*]` above it, or that after the name" "10:6" )
    ( "#b [*] -> [*]\nhook a" "hook-invalid" "hook a needs its effect: " "11:6" )
    ( "hook a [*" "hook-invalid" "hook a: its effect has no end" "10:6" )
    ( "hook a [*, x ... | n] -> [*]" "hook-invalid" "hook a: this is no effect with a fixed number of cells: [*, x ... | n] -> [*]" "10:6" )
    ( "hook h [*] -> [*]" "hook-invalid" "there is a hook h already" "10:6" )
    ( "word w hook a [*] -> [*] end" "hook-invalid" "hook stands at the top level, not in the definition of 'w'" "10:8" )
    ( "word w &w is nope end" "hook-invalid" "there is no hook nope (`hook nope ...` defines one)" "10:14" )
    ( "word w 0 is h end" "hook-invalid" "0 is no handler: `&h.default is h` gives the hook its first one" "10:8" )
    ( "word w q( 1 ) is h end" "hook-invalid" "a handler is a word's address, &WORD, not a quotation" "10:13" )
    ( "word w 4 q( 1 ) curry is h end" "hook-invalid" "a handler is a word's address, &WORD, not a quotation" "10:17" )
    let s sn c cn m mn w wn in
        "bad" s sn "\nword main 0 end\n" str_cat s sn "hook" streq if 2drop s sn end "--check" compile-src
        code 1 assert=
        err "error[" c cn str_cat "]: " str_cat m mn str_cat assert-contains
        err "bad.sl:" w wn str_cat "\n" str_cat assert-contains
    end
end

test-each "a handler of another effect is an error"
    ( "#w [* | n:int] -> [* | n]\nword w end" "w, [* | n:int] -> [* | n]: it takes 1 cell, not 3" )
    ( "#w [*, p:P, a, fd:Fd | n:int] -> [* | n]\nword w drop drop nip end" "it takes 4 cells, not 3" )
    ( "#w [*, p:P, fd:Fd | n:int] -> [*]\nword w 2drop drop end" "it leaves 0 cells, not 1" )
    ( "#w [*, p:P, fd:Fd | n:int] -> [* | s:str]\nword w 2drop drop \"\" end" "it leaves 2 cells, not 1" )
    let s sn m mn in
        # (before the word is defined, and as the first handler)
        "bad" "word main &w is h 0 end\n" s sn str_cat "--check" compile-src
        code 1 assert=
        err "error[hook-effect]: the hook h, [*, p:P, fd:Fd | n:int] -> [* | r:Fd], cannot call w, " assert-contains
        err m mn assert-contains
        err "bad.sl:10:11\n" assert-contains
        "bad2" "#g [*, p:P, fd:Fd | n:int] -> [* | r:Fd]\nhook g &w\n" s sn str_cat "\nword main 0 end\n" str_cat "--check" compile-src
        code 1 assert=
        err m mn assert-contains
        err "bad2.sl:11:8\n" assert-contains
    end
end

test-each "a kind that does not fit is a warning"
    ( "#w [*, p:Q, fd:Fd | n:int] -> [* | fd]" "the hook h gives P where w takes Q" )
    ( "#w [*, p:P, fd:int | n:int] -> [* | r:Fd]" "the hook h gives Fd where w takes int" )
    ( "#w [*, p:P, fd:Fd | n:ptr] -> [* | fd]" "the hook h gives int where w takes ptr" )
    ( "#w [*, p:P, fd:Fd | n:int] -> [* | n]" "w leaves int where the hook h leaves Fd" )
    ( "#w [*, p:P, fd:Fd | n:int] -> [* | p]" "w leaves P where the hook h leaves Fd" )
    ( "#w [*, p:ptr, fd:Fd | n:flag] -> [* | fd]" "" )
    ( "#w [*, p, fd | n] -> [* | r]" "" )
    ( "#w [*, p:any, fd:Fd | n:byte] -> [* | r]" "" )
    ( "# (no effect)" "" )
    let s sn m mn in
        "w" s sn "\nword w drop nip as Fd end\nword main &w is h 0 end\n" str_cat "-o w" compile-src
        code 0 assert=
        mn 0 == if err "hook-kinds" assert-not-contains ret end
        err "warning[hook-kinds]: " m mn str_cat "\n" str_cat assert-contains
        err "w.sl:12:11\n" assert-contains
    end
end

test-each "-W and the warning of a kind"
    ( "" 1 ) ( "-W no-kinds" 0 ) ( "-W no-typed-effects" 0 ) ( "-W no-hook-kinds" 0 ) ( "-W no-all" 0 )
    ( "-W no-all -W kinds" 1 ) ( "-W no-kinds -W all" 1 ) ( "-W no-redefine" 1 )
    let o on told in
        "g" "#w [*, p:Q, fd:Fd | n:int] -> [* | r:Fd]\nword w 2drop drop 1 as Fd end\nword main &w is h 0 end\n" "--check " o on str_cat compile-src
        err "warning[hook-kinds]" contains? told assert=
    end
end

test-each "a call of a hook is a load and a jump"
    ( "-O2" "    mov rax, [rel h_hook]\n    sub r12, 8\n    mov [r12], rax\n\n    add r12, 8\n    jmp rax\n" )
    ( "-O3" "    mov rax, [rel h_hook]\n    jmp rax\n" )
    let o on c cn in
        "c" "word main 0 0 0 h drop 0 end\n" o on " --emit-asm -o c.asm" str_cat compile-src
        code 0 assert=
        "c.asm" read-scratch c cn assert-contains
    end
end

test "at compile time, and in the REPL"
    "ct" "#p [* | n:int] -> [*]
word p puti cr end
#p2 [* | n:int] -> [*]
word p2 1 + puti cr end
hook a [* | n:int] -> [*] &p
word s 5 a &p2 is a 5 a end
compile-time s
word main 7 a 0 end
" "-o ct" compile-src
    code 0 assert=
    out "5\n6\n" assert-contains
    "ct" scratch-path cmd_new run
    out "7\n" assert-str=
    l2s "--repl" cmd_arg "import hook.sl
hook r [* | n:int] -> [*] &show
word show 60 putc puti 62 putc end
word show2 40 putc puti 41 putc end
word s &show2 is r end
4 r
s 5 r
&show is r
6 r
" cmd_stdin run
    out "(5)" assert-contains
    out "<6>" assert-contains
end
