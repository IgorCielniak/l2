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
    ( "word w q( 1 ) is h end" "warning-kinds" "'h.handler!' takes handler:WordAddr, but gets a Quot" "10:18" )
    ( "word w 4 q( 1 ) curry is h end" "warning-kinds" "'h.handler!' takes handler:WordAddr, but gets a Quot" "10:26" )
    let s sn c cn m mn w wn in
        "bad" s sn "\nword main 0 end\n" str_cat s sn "hook" streq if 2drop s sn end "--check" compile-src
        code 1 assert=
        err "error[" c cn str_cat "]: " str_cat m mn str_cat assert-contains
        err "bad.sl:" w wn str_cat "\n" str_cat assert-contains
    end
end

test-each "a handler of another effect is told"
    ( "#w [* | n:int] -> [* | n]\nword w end" "'w' takes 1 cell and leaves 1" )
    ( "#w [*, p:P, a, fd:Fd | n:int] -> [* | n]\nword w drop drop nip end" "'w' takes 4 cells and leaves 1" )
    ( "#w [*, p:P, fd:Fd | n:int] -> [*]\nword w 2drop drop end" "'w' takes 3 cells and leaves 0" )
    ( "#w [*, p:P, fd:Fd | n:int] -> [* | s:str]\nword w 2drop drop \"\" end" "'w' takes 3 cells and leaves 2" )
    ( "word w 2drop drop end" "'w' takes 3 cells and leaves 0" )
    let s sn m mn in
        # (before the word is defined, and as the first handler)
        "bad" "word main &w is h 0 end\n" s sn str_cat "--check" compile-src
        code 1 assert=
        err "error[warning-stack-effect]: " m mn str_cat ", but 'h.handler!' calls its `handler` as [*, p:P, fd:Fd | n:int] -> [* | r:Fd]\n" str_cat assert-contains
        err "bad.sl:10:11\n" assert-contains
        "bad2" "#g [*, p:P, fd:Fd | n:int] -> [* | r:Fd]\nhook g &w\n" s sn str_cat "\nword main 0 end\n" str_cat "--check" compile-src
        err "word 'g.default' has the comment [3 in] -> [1 out]" assert-contains
    end
end

test-each "a kind that does not fit is a warning"
    ( "#w [*, p:Q, fd:Fd | n:int] -> [* | fd]" "'w' takes p:Q, but gets a P" )
    ( "#w [*, p:P, fd:int | n:int] -> [* | r:Fd]" "'w' takes fd:int, but gets a Fd" )
    ( "#w [*, p:P, fd:Fd | n:ptr] -> [* | fd]" "'w' takes n:ptr, but gets an int" )
    ( "#w [*, p:P, fd:Fd | n:int] -> [* | n]" "'w' leaves n (an int), but a Fd is asked" )
    ( "#w [*, p:P, fd:Fd | n:int] -> [* | p]" "'w' leaves p (a P), but a Fd is asked" )
    ( "#w [*, p:ptr, fd:Fd | n:flag] -> [* | fd]" "" )
    ( "#w [*, p, fd | n] -> [* | r]" "" )
    ( "#w [*, p:any, fd:Fd | n:byte] -> [* | r]" "" )
    ( "# (no effect)" "" )
    let s sn m mn in
        "w" s sn "\nword w drop nip as Fd end\nword main &w is h 0 end\n" str_cat "-o w" compile-src
        code 0 assert=
        mn 0 == if err "" assert-str= ret end
        err "warning[warning-kinds]: " m mn str_cat ": 'h.handler!' calls its `handler` as " str_cat assert-contains
        err "w.sl:12:11\n" assert-contains
    end
end

test-each "-W and the warning of a kind"
    ( "" 1 ) ( "-W no-kinds" 0 ) ( "-W no-all" 0 ) ( "-W no-redefine" 1 )
    let o on told in
        "g" "#w [*, p:Q, fd:Fd | n:int] -> [* | r:Fd]\nword w 2drop drop 1 as Fd end\nword main &w is h 0 end\n" "--check " o on str_cat compile-src
        err "[warning-kinds]" contains? told assert=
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
