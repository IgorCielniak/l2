# Mutation testing of the optimizer, in the compiler under test
# (support.sl's l2c-path): every rule must be pinned by a test.
#
# For each rule of the peephole passes and the asm text pass (their names,
# read from main.c: its peephole_rules table, a rule named by its pattern's
# two words; its literal_rules table, `K WORD`; and the names its other
# rules ask opt_rule_off for), the programs with an .asm.golden file
# (tests/**/NAME.asm.golden next to NAME.sl) are compiled with that rule
# turned off (L2_OPT_DISABLE=RULE); the rule is covered when the asm of some
# program's words (golden-asm: tools/golden_asm.py's view, which l2test
# compares) then differs from its golden file.  Without any rule turned off
# every program must match its golden file (run `build/l2tests/l2test --update`
# after a deliberate codegen change); the rules are tried on the programs
# that do.  A failure lists each program that does not match, or each rule
# not covered.  The rules are split between two tests, which run at once.
#
#   build/l2c tools/l2tests/test_optimizer_mutation.sl -o build/l2tests/test_optimizer_mutation
#   build/l2tests/test_optimizer_mutation
#   L2_MUTATION_RULES="dup drop,asm nop" build/l2tests/test_optimizer_mutation
#
# (L2_MUTATION_RULES names the rules to try, between commas, as
# L2_OPT_DISABLE takes them; every rule by default.)

import ./support.sl
import regex.sl
import json.sl

global __mut_found

# ---------------------------------------------------------------------------
#  The rules
# ---------------------------------------------------------------------------

#word-char? [* | byte] -> [* | flag]
# Whether the byte is a letter, digit or underscore (regex's \w).
word word-char? dup is_alnum? swap '_' == or end

#table-body [*, text, text_len, name | name_len] -> [*, addr | len]
# The body of main.c's table NAME, as `\bNAME\[\][^=]*=\s*\{(.*?)\n\};`
# finds it (the text between its braces); the test fails when main.c has
# no such table.
word table-body
    with t tn nm nmn in
        nm @ nmn @ "[]" str_cat 0
        with pat patn pos in
            begin
                t @ tn @ pat @ patn @ pos @ index_of_from
                dup 0 < if drop "main.c: no " nm @ nmn @ str_cat " table" str_cat fail-test "" ret end
                with at in
                    at @ 1 + pos swap !
                    at @ 0 == if 1 else t @ at @ + 1 - c@ word-char? not end if
                        t @ tn @ "=" at @ patn @ + index_of_from
                        dup 0 >= if
                            1 +
                            while dup tn @ < if t @ over + c@ is_space? else 0 end do 1 + end
                            dup tn @ < if t @ over + c@ '{' == else 0 end if
                                1 +
                                t @ tn @ "\n};" 4 pick index_of_from
                                dup 0 >= if over - swap t @ + swap ret end
                                drop
                            end
                        end
                        drop
                    end
                end
            again
        end
    end
end

#group [*, re, text | g] -> [*, addr | len]
# Group g of the regex's last match in the text (a part of the text).
word group
    with re t g in
        re @ g @ regex_group over 0 < if 2drop "" ret end
        over - swap t @ + swap
    end
end

#pairs [*, sl, text, text_len, pattern, pattern_len | sep] -> [* | sl]
# Adds to the list "G1 G2" (with the byte sep between them) for each match
# of the pattern in the text, in order.
word pairs
    with sl t tn p pn sep in
        p @ pn @ 0 regex_compile 0
        with re pos in
            while re @ t @ tn @ pos @ regex_search_from do
                re @ 0 regex_group nip pos swap !
                re @ t @ 1 group 1 strbuf_new -rot strbuf_append sep @ strbuf_append_char
                re @ t @ 2 group strbuf_append strbuf_detach
                sl @ -rot strlist_push sl swap !
            end
            re @ regex_free
        end
        sl @
    end
end

#rule-names [*] -> [* | sl]
# Every rule L2_OPT_DISABLE can turn off, as main.c names them: its
# peephole_rules (a pattern's two words), its literal_rules (`K WORD`),
# and the names its other rules ask opt_rule_off for.
word rule-names
    "main.c" root-path file_read not if "cannot read main.c" fail-test end
    strlist_new
    with t tn sl in
        sl @ t @ tn @ "peephole_rules" table-body "\\{\"([^\"]+)\", \"([^\"]+)\"" 32 pairs
        t @ tn @ "literal_rules" table-body "\\{(-?\\d+), \"([^\"]+)\"" 32 pairs
        sl swap !
        0
        with pos in
            begin
                t @ tn @ "opt_rule_off(\"" pos @ index_of_from
                dup 0 < if drop sl @ ret end
                14 + dup pos swap !
                t @ tn @ "\"" 4 pick index_of_from
                with s e in
                    e @ s @ > e @ 1 + tn @ < and if t @ e @ + 1 + c@ ')' == else 0 end if
                        sl @ t @ s @ + e @ s @ - strlist_push sl swap !
                        e @ 2 + pos swap !
                    end
                end
            again
        end
    end
end

#chosen-rules [*] -> [* | sl]
# The rules to try: those L2_MUTATION_RULES names (between commas), else
# every rule; the test fails naming the ones main.c does not have.
word chosen-rules
    rule-names
    "L2_MUTATION_RULES" getenv not over 0 == or if 2drop ret end
    "," split
    with all want in
        strlist_new
        want @ strlist_len upto
            want @ swap strlist_get
            all @ 2 pick 2 pick strlist_has? if 2drop else strlist_push end
        end
        dup strlist_len if ", " join "unknown rules: " 2swap str_cat fail-test strlist_new end
        drop want @
    end
end

# ---------------------------------------------------------------------------
#  The programs and their golden asm
# ---------------------------------------------------------------------------

#__mut_visit [*, path, path_len | type] -> [*]
# walk's visitor: keeps the program of an NAME.asm.golden file (NAME.sl).
word __mut_visit
    drop
    2dup ".asm.golden" ends_with? if
        11 - ".sl" str_cat __mut_found @ -rot strlist_push __mut_found swap !
    else 2drop end
end

#golden-programs [*] -> [* | sl]
# The programs with an .asm.golden file under tests (any depth), sorted, as
# absolute paths.
word golden-programs
    strlist_new __mut_found swap !
    "tests" root-path &__mut_visit walk drop
    __mut_found @ strlist_sort
end

#with-ext [*, source, source_len, ext | ext_len] -> [*, addr | len]
# The path with its last extension (.sl) replaced by ext (a new string).
word with-ext
    with s sn e en in
        s @ sn @ path_ext nip sn @ swap - s @ swap e @ en @ str_cat
    end
end

#compile-flags [*, source | source_len] -> [* | sl]
# The program's compile_args (NAME.meta.json), without --no-cache.
word compile-flags
    ".meta.json" with-ext file_read not if 2drop strlist_new ret end
    json_parse strlist_new
    with meta sl in
        meta @ if meta @ "compile_args" json_get else 0 end
        dup if
            with a in
                a @ json_len upto
                    a @ swap json_at json_str
                    2dup "--no-cache" streq if 2drop else sl @ -rot strlist_push sl swap ! end
                end
            end
        else drop end
        sl @
    end
end

#word-label [*, name | namen] -> [*, addr | len]
# A word's assembly label (the compilers' sanitize_label).
word word-label
    with a n in
        n @ 8 + strbuf_new "w_" strbuf_append
        n @ 0 > if a @ c@ '0' >= a @ c@ '9' <= and if '_' strbuf_append_char end end
        n @ for
            a @ n @ + r@ - c@
            dup is_alnum? over '_' == or over 128 < and if
                strbuf_append_char
            else
                swap '_' strbuf_append_char swap
                dup 4 shr dup 10 < if '0' else 87 end + rot swap strbuf_append_char swap
                15 band dup 10 < if '0' else 87 end + strbuf_append_char
            end
        end
        n @ 0 == if "anon" strbuf_append end
        strbuf_detach
    end
end

#s+3 [*, a, an, b, bn, c | cn] -> [*, addr | len]
# A new string of three.
word s+3
    with a an b bn c cn in
        an @ bn @ + cn @ + 16 + strbuf_new
        a @ an @ strbuf_append b @ bn @ strbuf_append c @ cn @ strbuf_append strbuf_detach
    end
end

#golden-asm [*, asm, asmn, src | srcn] -> [*, addr | len]
# tools/golden_asm.py's golden_word_asm (tools/l2test.sl's copy): the
# assembly of the `w_NAME:` blocks of the words the source defines (with
# their L_ and . labels; not the runtime's code, directives or data), each
# line without trailing white space, and the branch and data labels
# (L_..._N, str_N, flt_N) numbered in order of appearance.
word golden-asm
    with asm asmn s sn in
        strlist_new
        "(?m)^\\s*(?:inline\\s+)?(?:word|:asm)\\s+(\\S+)" 0 regex_compile 0
        with wanted re pos in
            while re @ s @ sn @ pos @ regex_search_from do
                re @ 0 regex_group nip pos swap !
                wanted @ re @ s @ 1 group word-label strlist_push wanted swap !
            end
            re @ regex_free
            asm @ asmn @ lines strlist_new 0
            with ls out keep in
                ls @ strlist_len for
                    ls @ ls @ strlist_len r@ - strlist_get
                    with l ln in
                        ln @ 0 > if l @ c@ is_space? not else 0 end if
                            l @ ln @ trim nip 0 > l @ ln @ rtrim ":" ends_with? and if
                                l @ ln @ ":" 0 index_of_from l @ swap
                                with h hn in
                                    h @ hn @ "w_" starts_with? if
                                        0 wanted @ strlist_len for
                                            wanted @ wanted @ strlist_len r@ - strlist_get h @ hn @ streq if drop 1 end
                                        end
                                        keep swap !
                                    else
                                        h @ hn @ "L_" starts_with? h @ hn @ "." starts_with? or not if 0 keep swap ! end
                                    end
                                end
                            else
                                0 keep swap !
                            end
                        end
                        keep @ if out @ l @ ln @ rtrim strlist_push out swap ! end
                    end
                end
                # renumber
                "\\b(L_[A-Za-z_]*?|str|flt)_(\\d+)\\b" 0 regex_compile
                strlist_new 64 da_new 1024 strbuf_new
                with rn keys counts sb in
                    out @ strlist_len for
                        out @ out @ strlist_len r@ - strlist_get 0
                        with l ln at in
                            while rn @ l @ ln @ at @ regex_search_from do
                                rn @ 0 regex_group
                                with ms me in
                                    sb @ l @ at @ + ms @ at @ - strbuf_append drop
                                    rn @ l @ 1 group rn @ l @ 2 group
                                    with g1 g1n g2 g2n in
                                        g1 @ g1n @ " " g2 @ g2n @ s+3
                                        with key keyn in
                                            -1 keys @ strlist_len for
                                                keys @ keys @ strlist_len r@ - strlist_get key @ keyn @ streq if
                                                    drop keys @ strlist_len r@ -
                                                end
                                            end
                                            dup 0 < if
                                                drop
                                                0 keys @ strlist_len for
                                                    keys @ keys @ strlist_len r@ - strlist_get
                                                    g1 @ g1n @ starts_with? if
                                                        keys @ keys @ strlist_len r@ - strlist_get drop g1n @ + c@ 32 == if 1 + end
                                                    end
                                                end
                                                keys @ key @ keyn @ strlist_push keys swap !
                                                counts @ over da_push counts swap !
                                            else
                                                counts @ swap da_get
                                            end
                                            sb @ g1 @ g1n @ strbuf_append "_" strbuf_append swap strbuf_append_int drop
                                        end
                                    end
                                    me @ at swap !
                                end
                            end
                            sb @ l @ at @ + ln @ at @ - strbuf_append 10 strbuf_append_char drop
                        end
                    end
                    rn @ regex_free
                    sb @ strbuf_detach
                end
            end
        end
    end
end

#word-asm [*, source, source_len, rule, rule_len | key] -> [*, addr, len | ok]
# The golden view (golden-asm) of the program's asm, compiled by the
# compiler under test with its compile_args and the rule turned off
# (L2_OPT_DISABLE=RULE; no rule turned off for ""), in a directory of the
# scratch directory named by the key; ok 0 when it does not compile.
word word-asm
    with s sn r rn key in
        s @ sn @ path_stem "." str_cat key @ int>s str_cat scratch-path
        with dir dirn in
            l2c s @ sn @ cmd_arg "--no-cache" cmd_arg "--emit-asm" cmd_arg "-o" cmd_arg
            dir @ dirn @ ".asm" str_cat cmd_arg "--temp-dir" cmd_arg dir @ dirn @ cmd_arg
            s @ sn @ compile-flags
            with sl in sl @ strlist_len upto sl @ swap strlist_get cmd_arg end end
            "L2_OPT_DISABLE" cmd_unset_env
            rn @ if "L2_OPT_DISABLE" r @ rn @ cmd_env end
            run
            code 0 != if "" 0 ret end
            dir @ dirn @ ".asm" str_cat file_read not if 2drop "" 0 ret end
            s @ sn @ file_read drop golden-asm 1
        end
    end
end

#golden-text [*, source | source_len] -> [*, addr | len]
# The program's .asm.golden file.
word golden-text ".asm.golden" with-ext file_read not if 2drop "" end end

#matching [* | sl] -> [*, sl, bad | bad_len]
# The programs whose asm, with no rule turned off, matches their golden
# file, and a line for each other one.
word matching
    strlist_new 256 strbuf_new
    with sl ok sb in
        sl @ strlist_len upto
            sl @ swap strlist_get
            with s sn in
                s @ sn @ "" 0 word-asm
                if s @ sn @ golden-text streq else 2drop 0 end
                if ok @ s @ sn @ strlist_push ok swap !
                else
                    sb @ s @ sn @ root "/" str_cat strip_prefix drop strbuf_append
                    ": does not match its .asm.golden (update it with l2test --update)\n" strbuf_append drop
                end
            end
        end
        ok @ sb @ strbuf_str
    end
end

# ---------------------------------------------------------------------------
#  The tests
# ---------------------------------------------------------------------------

test "the golden programs match their .asm.golden files"
    golden-programs
    dup strlist_len 0 assert>
    matching "" assert-str= drop
end

# The rules are split between two tests, which run at once.
@timeout 1200000
test-each "every rule is covered" ( 0 ) ( 1 )
    chosen-rules golden-programs matching 2drop
    strlist_new 0
    with shard rules progs miss tried in
        rules @ strlist_len upto
            dup 2 % shard @ == if
                tried tried @ 1 + !
                with i in
                    rules @ i @ strlist_get
                    with r rn in
                        0
                        progs @ strlist_len upto
                            progs @ swap strlist_get
                            2 pick if 2drop else
                                with s sn in
                                    drop
                                    s @ sn @ r @ rn @ i @ 1 + word-asm
                                    if s @ sn @ golden-text streq not else 2drop 1 end
                                end
                            end
                        end
                        not if miss @ "not covered: " r @ rn @ str_cat strlist_push miss swap ! end
                    end
                end
            else drop end
        end
        miss @ "\n" join
        dup if
            "\n" str_cat
            tried @ miss @ strlist_len - int>s "/" str_cat tried @ int>s str_cat " rules covered by " str_cat
            progs @ strlist_len int>s str_cat " golden programs\n" str_cat 2swap str_cat
        end
        "" assert-str=
    end
end
