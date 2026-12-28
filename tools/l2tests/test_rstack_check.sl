# --check-rstack's static check, in l2s (or $L2C): every stdlib and libs
# module is free of return stack warnings, and the kinds of bug it exists
# for are reported (the old find / rfind, toint and emit_strs).
#
#   selfhost/l2s tools/l2tests/test_rstack_check.sl -o build/l2tests/test_rstack_check
#   build/l2tests/test_rstack_check

import ./support.sl

# Compiles the source with --check-rstack: what is told of the return stack, in
# order.
[*, source:ptr | source_len:int] -> [* | sl:List(str)]
word rstack-warnings
    let s sn in
        l2s s sn cmd_arg "-o" cmd_arg s sn ".out" str_cat cmd_arg
        "--check-rstack --no-cache" args run
        out+err lines
        let sl in
            strlist_new
            sl strlist_len for
                sl sl strlist_len r@ - strlist_get
                2dup "warning: return stack" starts_with? >r 2dup "error[effect-wrong]" starts_with? r> or if strlist_push else 2drop end
            end
        end
    end
end

# stdlib/*.sl then libs/*.sl, each in name order, as paths from the root.
[*] -> [* | sl:any]
word modules
    strlist_new
    let sl in
        "libs" "stdlib"
        2 for
            let dir dirn in
                dir dirn root-path listdir
                let dl in
                    dl dl_len for
                        dl dl dl_len r@ - dl_name
                        2dup ".sl" ends_with? if
                            dir dirn "/" str_cat 2swap str_cat sl -rot strlist_push sl!
                        else 2drop end
                    end
                end
            end
        end
        sl
    end
end

# The list's strings, a line each (a new string).
[* | sl:List(str)] -> [*, addr:ptr | len:int]
word show
    let sl in
        "" sl strlist_len for
            sl sl strlist_len r@ - strlist_get str_cat "\n" str_cat
        end
    end
end

# The modules are split between two tests, which run at once.
@timeout 600000
test-each "stdlib and libs are clean" ( 0 ) ( 1 )
    modules
    let shard sl in
        sl strlist_len 40 assert>
        sl strlist_len for
            sl strlist_len r@ -
            dup 2 % shard == if
                sl swap strlist_get
                let m mn in
                    m mn path_dir path_base "_" str_cat m mn path_stem str_cat ".sl" str_cat
                    "import stdlib.sl\nimport " m mn str_cat "\nword main 0 end\n" str_cat write-scratch
                    rstack-warnings show
                    # a module with warnings is named before them
                    dup if m mn ":\n" str_cat 2swap str_cat end
                    "" assert-str=
                end
            else drop end
        end
    end
end

test "unbalanced words are reported"
    "bad.sl" "import stdlib.sl
import str.sl
# find before its fix: a miss returns with its index still pushed
word old-find
    0 >r 2 pick for
        4dup starts_with? 1 == if rswap r> nip nip nip nip ret end
        >r >r >r 1 + r> r> r> rswap r> 1 + >r rswap
    end -1 nip nip nip nip
end
# toint before its fix: two pops too many
word old-toint 1 >r 2 >r r> drop r> drop rdrop rdrop end
word branchy 1 if 5 >r end end
# balanced: early returns, loops moving a varying number of cells (nrot)
word fine 5 >r 3 for 1 if rdrop ret end end rdrop end
# a ret or ?ret in loops drops their counters, in compile-time code too
word loops 2 for 3 for i in i 2 == if 9 ret end end end 0 end
word ct-loops 2 for 3 for 1 if 9 ret end -1 ?ret drop end end 0 end compile-only
word calls-old-toint old-toint end
word main 0 end
" write-scratch rstack-warnings show
    "warning: return stack: word 'branchy' two paths reach op 4 with return stack depths 1 and 0 (a loop or branch pushes or pops without undoing it)
warning: return stack: word 'old-find' returns with different return stack depths on different paths: +0 cells (at a ret), +1 cells (at its end)
warning: return stack: word 'old-toint' removes 2 cells of its caller's from the return stack
" assert-str=
end

test "R: effects are declared and checked"
    "reff.sl" "import stdlib.sl
# reads its caller's loop counter: declared
[*] -> [* | n:int]  R: [* | n:int] -> [* | n:int]
word i r@ end
# the same, undeclared
[*] -> [* | n:int]
word j r@ end
# reaches it through a word that declares it
[*] -> [* | n:int]
word k i end
# leaves two cells, declared
[* | n:int] -> [*]  R: [*] -> [*, saved:any | n:int]
word frame 7 >r >r end
# takes them, declared
[*] -> [*, a:any | b:any]  R: [*, a:any | b:any] -> [*]
word unframe r> r> swap end
# declared wrong
[* | n:int] -> [*]  R: [*] -> [*, a:any | b:any]
word wrong >r end
# reaches deeper than declared
[*] -> [*]  R: [* | a] -> [* | a]
word shallow rswap end
# not known: not checked
[* | n:int] -> [*]  R: [*] -> [*, ...]
word vary for 0 >r end end
# generated, declared in cells
word gpush >r end
rstack-effect gpush 0 1
# each balanced in its caller
word user 3 for i drop end 5 frame unframe 2drop 1 gpush rdrop 2 vary end
word main 0 end
" write-scratch rstack-warnings show
    "error[effect-wrong]: 'j' reaches 1 cell of its caller's return stack, but its effect has no R:
error[effect-wrong]: 'k' reaches 1 cell of its caller's return stack, but its effect has no R:
error[effect-wrong]: 'wrong' has the effect R: [0 in] -> [2 out] (net +2) but its net effect on the return stack is +1
error[effect-wrong]: 'shallow' reaches 2 cells of its caller's return stack, but its R: effect takes 1
" assert-str=
end

test "an R: effect counted by the top input (rpick) is known after a literal"
    "rpick.sl" "import stdlib.sl
# its caller's second cell: declared
[*] -> [* | any]  R: [*, a | b] -> [*, a | b]
word second 1 rpick end
# its caller's third, undeclared
[*] -> [* | any]
word third 2 rpick end
# its own cells only
[*] -> [* | any]
word own 1 >r 2 >r 1 rpick rdrop rdrop end
# k cells and two more, one of them taken (not known on its own)
[* | k:any] -> [*]  R: [*, k ..., a:any | b] -> [*, k ... | b]
word nth drop rdrop end
# after a literal its callers have the effect: balanced, then one left
[*] -> [*]
word uses 9 >r 9 >r 9 >r 1 nth rdrop rdrop end
[*] -> [*]
word leaky 9 >r 9 >r 9 >r 1 nth rdrop end
# not known (n from the stack): not checked
[* | n:int] -> [* | any]
word any rpick end
word main 0 end
" write-scratch rstack-warnings show
    "error[effect-wrong]: 'third' reaches 3 cells of its caller's return stack, but its effect has no R:
error[effect-wrong]: 'leaky' leaves 1 extra cells on the return stack
" assert-str=
end

test "compile-time code's >r r> r@ rdrop rpick rswap have their R: effects"
    "ct.sl" "word keep >r 1 r> end compile-only
word peek >r r@ rdrop end compile-only
word sw 1 >r 2 >r rswap r> r> end compile-only
word pk 1 >r 2 >r 1 rpick rdrop rdrop end compile-only
word deep 2 rpick end compile-only
word bad 1 >r end compile-only
word bad2 r> end compile-only
word main 0 end
" write-scratch rstack-warnings show
    "warning: return stack: word 'bad' leaves 1 extra cells on the return stack
warning: return stack: word 'bad2' removes 1 cells of its caller's from the return stack
warning: return stack: word 'deep' reaches 3 cells of its caller's return stack, but its effect has no R:
" assert-str=
end

test "path ends at noreturn words, R: on an :asm word, R: ?"
    "marks.sl" "import stdlib.sl
# a noreturn word ends the path: nothing after it counts
word gone 1 >r 0 exit end
word ct-gone 1 >r \"no\" ct-diagnostic-error end compile-only
# its declared R: effect is taken over what its code does (a loop
# pushing two cells, counted as one)
[* | any] -> [*]  R: [*] -> [*, any | any]
:asm pushes {
    mov rax, [r12]
    add r12, 8
    mov rcx, 2
.again:
    sub r13, 8
    mov [r13], rax
    dec rcx
    jnz .again
}
;
word uses-pushes 1 pushes rdrop rdrop end
# R: ?: not known, nothing past a call of it checked
[*] -> [*]  R: ?
word odd 1 >r end
word after-odd odd rdrop rdrop end
word main 0 end
" write-scratch rstack-warnings show
    "" assert-str=
end

const RUNTIME "import stdlib.sl
[* | n:int] -> [*]  R: [*] -> [*, saved:any | n:int]
word frame 7 >r >r end noinline
[*] -> [*, a:any | b:any]  R: [*, a:any | b:any] -> [*]
word unframe r> r> swap end noinline
[* | n:int] -> [*]
word bad for 0 >r end end noinline
[*] -> [*]  R: ?
word odd 1 >r end noinline
word after-odd odd rdrop end noinline
[* | n:int] -> [* | m:any]
word sq dup * end noinline
word main
    5 frame unframe + puti cr
    3 sq puti cr
    after-odd
    argc 2 == if 9 bad end
    0
end
"

# RUNTIME built with --check-rstack and the flags, run with the
# arguments: its exit code, stdout and stderr, as one text.
[*, flags:ptr, flags_len:int, args:ptr | args_len:int] -> [*, addr:ptr | len:int]
word run-checked
    let f fn a an in
        "rt.sl" RUNTIME write-scratch
        let s sn in
            l2s s sn cmd_arg "-o" cmd_arg "rt" scratch-path cmd_arg
            "--check-rstack --no-cache " f fn str_cat args run
            code 0 assert=
            "rt" scratch-path cmd_new a an args 30000 cmd_timeout run
            rc int>s "\n" str_cat out str_cat err str_cat
        end
    end
end

# The checks around the code -O3's SSA form writes: the same reports as
# -O2's (r13 checked at each way out, its R: effect's change made; a word
# calling one of R: ? not checked).
test-each "-O3: the return stack checks at run time as -O2's" ( "" ) ( "a" )
    let a an in
        "-O3" a an run-checked
        "-O2" a an run-checked
        2over 2over assert-str=
        2drop
        an if "return stack changed by word: bad\n" else "0\n12\n9\n" end assert-contains
    end
end
