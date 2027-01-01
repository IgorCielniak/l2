# What nothing names is not in the program: a library imported and not used leaves
# it byte for byte as it is, and neither the cells of a quotation in a dropped word
# nor other data made in one stay.  What stays, stays whole.
#
#   tools/l2tests/run.sh tools/l2tests/test_unused_data.sl

import ./support.sl

# Compiles the source with the arguments (split at spaces).
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word compile-src
    let n nn s sn a an in
        n nn ".sl" str_cat s sn write-scratch let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

[*, src:ptr, src_len:int, args:ptr | args_len:int] -> [*, asm:ptr | asm_len:int]
word asm-of
    let s sn a an in "a" s sn a an " --emit-asm -o a.asm" str_cat compile-src end
    code 0 assert=
    "a.asm" read-scratch
end

# The program without its symbols.
[*, src:ptr | src_len:int] -> [*, bytes:ptr | len:int]
word program-of
    let s sn in "p" s sn "--strip -o p" compile-src end
    code 0 assert=
    "p" read-scratch
end

[*, dir:ptr, dir_len:int | list:ptr] -> [* | list:ptr]
word libraries
    let sl in
        let d dn in
            "stdlib/" d dn str_cat root-path listdir ignore let dl in
                dl dl_len for i in
                    dl i dl_name 2dup ".sl" ends_with? if d dn 2swap str_cat sl -rot strlist_push sl! else 2drop end
                end
            end
        end
        sl
    end
end

# The files whose import is no import of words alone.
[*, name:ptr | name_len:int] -> [* | bool]
word excepted?
    match
        # its line `flags "-l libssl.so.3 ..."` links the program with OpenSSL
        # (and all modules at once, for `l2 find`)
        ["tls.sl"] => 1 ["web/server_tls.sl"] => 1 ["web/client_tls.sl"] => 1 ["web/acme.sl"] => 1 ["password.sl"] => 1 ["find_all.sl"] => 1
        # --check-memory's and --check-threads' runtimes, which the compiler imports
        # with the option: they put their own words in place of the allocators'
        # and the locks', and are called at the program's end; threadorder.sl's are
        # called before each load and store
        ["memcheck.sl"] => 1 ["threadcheck.sl"] => 1 ["threadorder.sl"] => 1
        # l2 fuzz's plugin: no program can import it
        ["plugins/fuzz.sl"] => 1
        [_] => 0
    end
end

const SHARDS 4

test-each "a file of the stdlib imported and not used" ( 0 ) ( 1 ) ( 2 ) ( 3 )
    let shard in
        "" "plugins/" "meta/" strlist_new libraries libraries libraries strlist_sort
        "import stdlib.sl\nword main 1 puti cr 0 end\n" program-of
        strlist_new let sl p pn wrong in
            sl strlist_len 100 assert>
            sl strlist_len for i in
                i SHARDS % shard == if
                    sl i strlist_get let f fn in
                        f fn excepted? not if
                            "import stdlib.sl\nimport " f fn str_cat "\nword main 1 puti cr 0 end\n" str_cat program-of
                            p pn streq not if wrong f fn strlist_push wrong! end
                        end
                    end
                end
            end
            wrong " " join "" assert-str=
        end
    end
end

const TABLE "import stdlib.sl
word make
    \"align 8\\nfirst_t: dq 1\" ct-output-append-data
    \"    dq 2\\nsecond_t: dq 3\" ct-output-append-data
end
immediate compile-only
"

# The library lib.sl of the scratch directory.
[*, src:ptr | src_len:int] -> [*]
word lib let s sn in "lib.sl" "import stdlib.sl\nimport lang/gvars.sl\n" s sn str_cat write-scratch 2drop end end

# The assembly of a program that imports lib.sl and has the definitions.
[*, words:ptr, words_len:int, args:ptr | args_len:int] -> [*, asm:ptr | asm_len:int]
word uses let s sn a an in "import stdlib.sl\nimport ./lib.sl\n" s sn str_cat a an asm-of end end

test-each "a quotation's cells go with the word it is in" ( "-O0" ) ( "-O2" ) ( "-O3" )
    let o on in
        "import stdlib.sl\nimport lang/quot.sl\nword a q( 1 puti ) qcall end\nword main 0 end\n" o on asm-of "_qb_global" assert-not-contains
        "import stdlib.sl\nimport lang/quot.sl\nword a q( 1 puti ) end\nword b q( 2 puti ) end\nword main b dup puti qcall 0 end\n" o on asm-of
        2dup "_qb_global: times 24" count_of 1 assert=
        "_qb_global: times 24 db 0" assert-contains
    end
end

const LISTS "import stdlib.sl
import float.sl
word a { 1 2 } 1.5 end
word main { 3 4 5 } @ puti 2.5 fputln 0 end
"

test-each "a list and a float in a word that is dropped" ( "-O0" ) ( "-O2" ) ( "-O3" )
    let o on in
        LISTS o on asm-of
        2dup "\nbss_list_0:" assert-not-contains
        2dup "\nbss_list_1: resq 4\n" assert-contains
        " 0x3ff8000000000000" assert-not-contains
        "p" LISTS o on " -o p" str_cat compile-src
        "p" scratch-path cmd_new run
        out "32.500000\n" assert-str=
    end
end

test "what one run of compile-time code makes stays or goes as a whole"
    TABLE "make\n[*] -> [* | p:ptr:rax]\n:asm at { lea rax, [rel second_t] } ;\n" str_cat lib
    "word main 0 end\n" "" uses "_t: dq" assert-not-contains
    "word main at @ puti 0 end\n" "" uses "align 8\nfirst_t: dq 1\n    dq 2\nsecond_t: dq 3\n" assert-contains
end

test-each "however code names it" ( "mov rax, tab_a" ) ( "lea rax, [ rel tab_a + 8 ]" ) ( "mov rax, $tab_a" ) ( "lea rax, [rel tab_a.in]" ) ( "mov eax, [tab_a+rcx*8]" )
    let line linen in
        "word mk \"tab_a: dq 1\\n.in: dq 2\" ct-output-append-data end\nimmediate compile-only\nmk\n[*] -> [* | p:any:rax]\n:asm at { " line linen str_cat " } ;\n" str_cat lib
        "word main at puti 0 end\n" "" uses "tab_a: dq 1\n.in: dq 2\n" assert-contains
        "word main 0 end\n" "" uses "tab_a:" assert-not-contains
    end
end

test "data that names data and words"
    "word one 1 end\nword two 2 end\nword mk \"tab_a: dq tab_b\" ct-output-append-data end\nimmediate compile-only\nword mk2 \"tab_b: dq w_one\" ct-output-append-data end\nimmediate compile-only\nword mk3 \"tab_c: dq w_two\" ct-output-append-data end\nimmediate compile-only\nword in_a mk mk2 mk3 end\n[*] -> [* | p:any:rax]\n:asm at { mov rax, [rel tab_a] } ;\n" lib
    "word main one two + at @ + puti 0 end\n" "" uses
    2dup "tab_a: dq tab_b\ntab_b: dq w_one\n" assert-contains
    2dup "\nw_one:" assert-contains
    2dup "tab_c" assert-not-contains
    "\nw_two:" assert-not-contains
    "word main one puti 0 end\n" "" uses "\nw_one:" assert-not-contains
end

test "what stays without a use"
    "global lib_g\nword mk \"global tab_a\\ntab_a: dq 1\" ct-output-append-data end\nimmediate compile-only\nword in_a mk end\nword mk2 \"ab: dq 5\" ct-output-append-data end\nimmediate compile-only\nword in_b mk2 end\n" lib
    "global mine\nsized_global room 64\nword main 0 end\n" "" uses
    2dup "lib_5fg_global" assert-not-contains
    2dup "lib_g_global" assert-not-contains
    # (exported; the program's own; a name too short to look for)
    2dup "global tab_a\ntab_a: dq 1\n" assert-contains
    2dup "mine_global: dq 0" assert-contains
    2dup "room_global: times 64 db 0" assert-contains
    "ab: dq 5\n" assert-contains
end

test "the globals of one file stay together: one may be read past its end"
    "global lib_a\nglobal lib_b\nglobal lib_c\n" lib
    "word main lib_a 16 + 3 ! 0 end\n" "" uses
    "align 8\nlib_a_global: dq 0\nalign 8\nlib_b_global: dq 0\nalign 8\nlib_c_global: dq 0\n" assert-contains
end

test "all of it stays with a line that is not known"
    "global lib_g\nword mk \"%assign n 3\\ntab_a: dq n\" ct-output-append-data end\nimmediate compile-only\nmk\n" lib
    "word main 0 end\n" "" uses 2dup "lib_g_global" assert-contains "tab_a: dq n" assert-contains
end

test "the bss, and an align left for the piece after it"
    "word mk \"alignb 32\\nroom_a: resb 5\" ct-output-append-bss end\nimmediate compile-only\nword mk2 \"room_b: resb 7\" ct-output-append-bss end\nimmediate compile-only\nword in_a mk mk2 end\n[*] -> [* | p:any:rax]\n:asm at { lea rax, [rel room_b] } ;\n" lib
    "word main at @ puti 0 end\n" "" uses "alignb 32\nroom_b: resb 7\n" assert-contains
    "word main 0 end\n" "" uses "room_" assert-not-contains
end

test-each "nothing is left out of these" ( "--no-dce" ) ( "--artifact shared" ) ( "--artifact obj" )
    let o on in
        "global lib_g\nword f lib_g end\n" lib
        "word main 0 end\n" o on uses "lib_g_global: dq 0" assert-contains
    end
end

test "a program that does not use a library's callback starts as one without"
    "word h int>ptr drop end\nword int>ptr end\ncallback void h(int sig)\n[*] -> [* | p:ptr:rax]\n:asm hp { lea rax, [rel l2cb_h] } ;\n" lib
    "word main 0 end\n" "" uses "l2_threads_init" assert-not-contains
    "word main h.cb puti 0 end\n" "" uses "call l2_threads_init" assert-contains
end

test "in the REPL and an eval"
    l2s "--repl" cmd_arg "import lang/quot.sl\nword a q( 7 puti cr ) end\nglobal gg\n5 gg!\na qcall\ngg @ puti cr\n" cmd_stdin run
    out "7\n" assert-contains
    out "5\n" assert-contains
end
