# The words of fuzz_stdlib.sl and fuzz_web.sl under `l2 fuzz`: the standard
# library's parsers, writers and containers neither crash, nor leak, nor break
# what these files say of them, for any input.
#
# A run tries a few hundred inputs of a fixed seed for each.  Other runs:
#
#   L2_STDLIB_FUZZ_SECONDS=60 L2_FUZZ_SEED=7 tools/l2tests/run.sh tools/l2tests/test_stdlib_fuzz.sl
#                              # another seed, a minute for each word
#   L2_STDLIB_FUZZ_WORDS=regex ...
#                              # only the words with that in their name
#
# A failure prints the call that repeats it.

import ./support.sl
import ./fuzz_support.sl

global g_tool           # the fuzzer this suite built, or 0

# The fuzz_ words of the file (a strlist).
[* | file:str] -> [* | names:List(str)]
word fuzz_words
    root 2swap path_join file_read assert-true let a n in
        a n lines strlist_new let ls out in
            ls strlist_len for i in
                ls i strlist_get "word fuzz_" starts_with? if
                    ls i strlist_get 5 - swap 5 + swap let l ln in
                        l ln ' ' index_of_byte dup 0 < if drop ln end let n in out l n str_copy strlist_push out! end
                    end
                end
            end
            out
        end
    end
end

# A small program with all that a debugger reads.
[*] -> [* | path:str]
word small-program
    "small.sl" "import stdlib.sl\nstruct Pt field x int field y f64 end\n[* | int] -> [* | int]\ninline word sq dup * end\n[*, int | int] -> [* | int]\nword f let a b in Pt.size alloc as Pt let p:Pt in a p.x! p.x@ sq b + p Pt.size free end end end\nword main 3 4 f puti cr 0 end\n" write-scratch 2drop
    scratch l2s-in "small.sl --no-cache --debug -o small.elf" args run
    "small.elf" scratch-path
end

@timeout 3600000
test-each "nothing is found"
    ( "tools/l2tests/fuzz_stdlib.sl" 0 ) ( "tools/l2tests/fuzz_stdlib.sl" 1 ) ( "tools/l2tests/fuzz_stdlib.sl" 2 )
    ( "tools/l2tests/fuzz_stdlib.sl" 3 ) ( "tools/l2tests/fuzz_stdlib.sl" 4 ) ( "tools/l2tests/fuzz_stdlib.sl" 5 )
    ( "tools/l2tests/fuzz_web.sl" 0 ) ( "tools/l2tests/fuzz_web.sl" 1 ) ( "tools/l2tests/fuzz_web.sl" 2 )
    ( "tools/l2tests/fuzz_web.sl" 3 ) ( "tools/l2tests/fuzz_web.sl" 4 ) ( "tools/l2tests/fuzz_web.sl" 5 )
    let file:str shard in
        file fuzz_words let names in
            names strlist_len 8 > assert-true
            names strlist_len for i in
                i 6 % shard == names i strlist_get "L2_STDLIB_FUZZ_WORDS" "" env-str contains? and if
                    names i strlist_get let w wn in
                        root g_tool "l2fuzz" _sup_tool dup strlen _sup_command
                        file cmd_arg w wn cmd_arg "--leaks" cmd_arg
                        "--compiler" cmd_arg compiler-path cmd_arg
                        "--seed" cmd_arg "L2_FUZZ_SEED" "1000" env-str cmd_arg
                        "L2_STDLIB_FUZZ_SECONDS" "" env-str let s sn in
                            sn if "--time" cmd_arg s sn cmd_arg else "--time" cmd_arg "60" cmd_arg "--runs" cmd_arg "300" cmd_arg end
                        end
                        w wn "fuzz_elf" starts_with? if small-program let e:str in "L2_FUZZ_ELF" e cmd_env end end
                        3600000 cmd_timeout run
                        code 0 != if w wn ":\n" str_cat out+err str_cat fail-test end
                    end
                end
            end
        end
    end
end
