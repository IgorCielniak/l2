# The marks of stdlib/core/marks.sl that the checks are told something with (allocator,
# known-as, throws), what is read off :asm words (--emit-touches), and the marks that are
# not true.  Modifiers with code are test_modifiers.sl's, `own` and `tmp` test_memory_check.sl's.
#
#   selfhost/l2s tools/l2tests/test_marks.sl -o build/l2tests/test_marks
#   build/l2tests/test_marks

import ./support.sl

const POOL "import stdlib.sl
import hma.sl
[* | size:int] -> [* | own ptr]
word pool-take halloc end allocator pool
[* | own ptr] -> [*]
word pool-give hfree end allocator pool
"

# The compiler on the text as m.sl, with the arguments: code, out, err.
[*, text:ptr, text_len:int, args:ptr | args_len:int] -> [*]
word built
    let t tn a an in
        "m.sl" t tn write-scratch 2drop
        scratch l2s-in "m.sl --no-cache" args a an args run
    end
end

# The lines of err that are a message's first, without the level and the code.
[*] -> [*, addr:ptr | len:int]
word told
    err lines let l in
        "" l strlist_len for i in
            l i strlist_get let s:str in
                s "warning[" starts_with? s "error[" starts_with? or if
                    s "]: " index_of 3 + let k in s.ptr k + s.len k - end str_cat "\n" str_cat
                end
            end
        end
    end
end

test-each "memory goes back to the allocator it is from"
    ( "24 pool-take let p in p hfree end" "the memory `pool-take` makes (line 8) is given to another allocator: it is freed with `pool-give`\n" )
    ( "24 halloc let p in p pool-give end" "the memory `halloc` makes (line 8) is given to another allocator: it is freed with `hfree`\n" )
    ( "24 alloc let p in p pool-give end" "the memory `alloc` makes (line 8) is given to another allocator: it is freed with `free`\n" )
    ( "24 pool-take let p in p pool-give p @ puti end" "the memory `pool-take` makes (line 8) is used after it was freed on line 8\n" )
    ( "24 pool-take let p in p pool-give p pool-give end" "the memory `pool-take` makes (line 8) is freed twice: it was freed on line 8\n" )
    ( "24 pool-take let p in 5 p swap ! p pool-give end" "" )
    let b bn want wantn in
        POOL "word main\n" str_cat b bn str_cat "\n0 end\n" str_cat "--check" built
        told want wantn assert-str=
    end
end

test "a word known-as the library's is that one for the checks"
    "import stdlib.sl
[*, a:int:rax | b:int:rcx] -> [* | int:rax]
:asm plus { add rax, rcx }
; known-as +
word main 9223372036854775807 argc plus puti 0 end
" "--check-overflow -o m" built
    code 0 assert=
    "m" scratch-path cmd_new run
    err "integer overflow in word: main" assert-contains
    # (without the mark it is a word as any other)
    "import stdlib.sl
[*, a:int:rax | b:int:rcx] -> [* | int:rax]
:asm plus { add rax, rcx }
;
word main 9223372036854775807 argc plus puti 0 end
" "--check-overflow -o m" built
    "m" scratch-path cmd_new run
    code 0 assert=
    out "-9223372036854775808" assert-contains
end

test-each "a mark that is not so"
    ( "[*, p:ptr:rdi | n:int:rax] -> [* | int:rax]\n:asm w { mov [rdi], rax }\n; pure" "'w' is pure, but it writes at an address it is given\n" )
    ( "[* | n:int:rax] -> [* | int:rax]\n:asm w { mov eax, 39\n syscall }\n; pure" "'w' is pure, but it makes a system call\n" )
    ( "[* | n:int:rax] -> [* | int:rax]\n:asm w { lea rax, [rax+rax*4] }\n; pure" "" )
    ( "[* | p:ptr:rax] -> [* | int:rax]\n:asm w { push rax\n pop rax }\n; pure" "" )
    ( "[* | n:int:rax] -> [* | int:rax]\n:asm w { inc rax }\n; known-as +" "'w' is marked known-as '+', which takes or leaves other cells\n" )
    ( "[* | n:int:rax] -> [* | int:rax]\n:asm w { inc rax }\n; known-as up" "'w' is marked known-as 'up', which is no word of the library (one it imports)\n" )
    let b bn want wantn in
        "import stdlib.sl\n" b bn str_cat "\nword main 0 end\n" str_cat "--check" built
        told want wantn assert-str=
    end
end

test-each "what an :asm word does with memory is read off its text"
    ( "[* | p:ptr:rax] -> [* | int:rax]\n:asm w { mov rax, [rax] }\n;" "0 as ptr w drop" "w r! -> m" )
    ( "[*, p:ptr:rdi | n:int:rax] -> [*]\n:asm w { mov [rdi+8], rax }\n;" "0 as ptr 1 w" "w w! k ->" )
    # (only on one way)
    ( "[*, p:ptr:rdi | n:int:rcx] -> [*]\n:asm w { test rcx, rcx\n jz .out\n mov [rdi], rcx\n.out:\n}\n;" "0 as ptr 1 w" "w w k ->" )
    # (in a loop, where the address moves)
    ( "[*, p:ptr:rdi | n:int:rcx] -> [* | int:rax]\n:asm w { xor eax, eax\n.next:\n add rax, [rdi]\n add rdi, 8\n dec rcx\n jnz .next }\n;" "0 as ptr 1 w drop" "w r - -> m" )
    ( "import lang/gvars.sl\nglobal there\n[* | n:int:rax] -> [* | int:rax]\n:asm w { mov [rel there], rax }\n;" "1 w drop" "w k -> 0 other 2" )
    ( "[* | n:int:rax] -> [* | int:rax]\n:asm w { call rax }\n;" "1 w drop" "w: not known" )
    let b bn use usen want wantn in
        "import stdlib.sl\n" b bn str_cat "\nword main " str_cat use usen str_cat " 0 end\n" str_cat "--emit-touches" built
        code 0 assert=
        out lines let l in
            "" l strlist_len for i in l i strlist_get let s:str in s "w " starts_with? s "w:" starts_with? or if 2drop s end end end
        end
        want wantn assert-str=
    end
end

test "address 0 given to an :asm word of the program's own"
    "import stdlib.sl
[*, p:ptr:rdi | n:int:rax] -> [*]
:asm put { mov [rdi], rax }
;
word main 0 7 put 0 end
" "--check" built
    told "'put' at address 0, where nothing is: the program stops there (`0 as ptr` is not checked)\n" assert-str=
end

test "throws: what calls one may be left by it, so a defer is made ready for that"
    "import stdlib.sl
import except.sl
# (a throw under another name, its text the program's own)
[* | n:int] -> [*]
word away throw end noreturn throws
[* | n:int] -> [*]
word twice defer \"left\" puts end dup 3 == if away else puti cr end end
word main try 3 twice catch puti cr end 0 end
" "-o m" built
    told "" assert-str=
    "m" scratch-path cmd_new run
    out "left\n3\n" assert-str=
end

test "a mark of your own made with one of these"
    "import stdlib.sl
import hma.sl
import core/control.sl
modifier-word of-arena after name allocator ;
[* | n:int] -> [* | own ptr]
word take halloc end of-arena mine
[* | own ptr] -> [*]
word give hfree end of-arena mine
word main 8 take let p in p hfree end 0 end
" "--check" built
    told "the memory `take` makes (line 9) is given to another allocator: it is freed with `give`\n" assert-str=
end
