# --check-rstack's static check, in both compilers: every stdlib and libs
# module is free of return stack warnings, and the kinds of bug it exists
# for are reported (the old find / rfind, toint and emit_strs).
#
#   build/l2c tools/l2tests/test_rstack_check.sl -o build/l2tests/test_rstack_check
#   build/l2tests/test_rstack_check

import ./support.sl

#compiler [*, which | which_len] -> [* | cmd]
# The compiler named "python" or "l2c", run in the root.
word compiler
    "python" streq if python-l2 else l2c end
end

#rstack-warnings [*, which, which_len, source | source_len] -> [* | sl]
# Compiles the source with --check-rstack: the return stack warnings, in
# order.
word rstack-warnings
    with w wn s sn in
        w @ wn @ compiler s @ sn @ cmd_arg "-o" cmd_arg s @ sn @ ".out" str_cat cmd_arg
        "--check-rstack --no-cache" args run
        out+err lines
        with sl in
            strlist_new
            sl @ strlist_len for
                sl @ sl @ strlist_len r@ - strlist_get
                2dup "warning: return stack" starts_with? if strlist_push else 2drop end
            end
        end
    end
end

#modules [*] -> [* | sl]
# stdlib/*.sl then libs/*.sl, each in name order, as paths from the root.
word modules
    strlist_new
    with sl in
        "libs" "stdlib"
        2 for
            with dir dirn in
                dir @ dirn @ root-path listdir
                with dl in
                    dl @ dl_len for
                        dl @ dl @ dl_len r@ - dl_name
                        2dup ".sl" ends_with? if
                            dir @ dirn @ "/" str_cat 2swap str_cat sl @ -rot strlist_push sl swap !
                        else 2drop end
                    end
                end
            end
        end
        sl @
    end
end

#show [* | sl] -> [*, addr | len]
# The list's strings, a line each (a new string).
word show
    with sl in
        "" sl @ strlist_len for
            sl @ sl @ strlist_len r@ - strlist_get str_cat "\n" str_cat
        end
    end
end

# The modules are split among eight tests, which run at once.
@timeout 600000
test-each "stdlib and libs are clean" ( "python" 0 ) ( "python" 1 ) ( "python" 2 ) ( "python" 3 )
        ( "python" 4 ) ( "python" 5 ) ( "python" 6 ) ( "python" 7 ) ( "l2c" 0 ) ( "l2c" 1 )
    modules
    with w wn shard sl in
        sl @ strlist_len 40 assert>
        sl @ strlist_len for
            sl @ strlist_len r@ -
            dup w @ wn @ "python" streq if 8 else 2 end % shard @ == if
                sl @ swap strlist_get
                with m mn in
                    m @ mn @ path_dir path_base "_" str_cat m @ mn @ path_stem str_cat ".sl" str_cat
                    "import stdlib.sl\nimport " m @ mn @ str_cat "\nword main 0 end\n" str_cat write-scratch
                    w @ wn @ 2swap rstack-warnings show
                    # a module with warnings is named before them
                    dup if m @ mn @ ":\n" str_cat 2swap str_cat end
                    "" assert-str=
                end
            else drop end
        end
    end
end

test-each "unbalanced words are reported" ( "python" ) ( "l2c" )
    "bad.sl" "import stdlib.sl
import str.sl
# find before its fix: a miss returns with its index still pushed
word old-find
    0 >r 2 pick for
        4dup starts_with? 1 == if rswap r> nip nip nip nip rdrop ret end
        >r >r >r 1 + r> r> r> rswap r> 1 + >r rswap
    end -1 nip nip nip nip
end
# toint before its fix: two pops too many
word old-toint 1 >r 2 >r r> drop r> drop rdrop rdrop end
word branchy 1 if 5 >r end end
# balanced: early returns, loops moving a varying number of cells (nrot)
word fine 5 >r 3 for 1 if rdrop rdrop ret end end rdrop end
word calls-old-toint old-toint end
word main 0 end
" write-scratch rstack-warnings show
"warning: return stack: word 'branchy' two paths reach op 4 with return stack depths 1 and 0 (a loop or branch pushes or pops without undoing it)
warning: return stack: word 'old-find' returns with different return stack depths on different paths: +0 cells (at a ret), +1 cells (at its end)
warning: return stack: word 'old-toint' removes 2 cells of its caller's from the return stack
" assert-str=
end
