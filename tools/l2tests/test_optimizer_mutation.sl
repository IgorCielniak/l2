# Mutation testing of the optimizer, in the compiler under test
# (support.sl's compiler-path): every rule must be pinned by a test.
#
# For each rule of the peephole passes and the asm text pass (their names,
# read from selfhost/l2s.sl: its word rules, a rule named by its pattern's
# two words; its literal rules, `K WORD`; and the names its other rules
# ask rc-rule-off? for), the programs with an .asm.golden file
# (tests/**/NAME.asm.golden next to NAME.sl) are compiled with that rule
# turned off (L2_OPT_DISABLE=RULE); the rule is covered when the asm of some
# program's words (golden-asm: l2test's view, which it
# compares) then differs from its golden file.  Without any rule turned off
# every program must match its golden file (run `build/l2tests/l2test --update`
# after a deliberate codegen change); the rules are tried on the programs
# that do.  A failure lists each program that does not match, or each rule
# not covered.  The rules are split between two tests, which run at once.
#
#   selfhost/l2s tools/l2tests/test_optimizer_mutation.sl -o build/l2tests/test_optimizer_mutation
#   build/l2tests/test_optimizer_mutation
#   L2_MUTATION_RULES="dup drop,asm nop" build/l2tests/test_optimizer_mutation
#
# (L2_MUTATION_RULES names the rules to try, between commas, as
# L2_OPT_DISABLE takes them; every rule by default.)
#
# The passes of -O3's SSA form are swept the same way: each pass that
# L2_IR_OFF can turn off (the names selfhost/l2s_ssa_c.sl asks
# ir_pass_off for) is turned off in turn for the programs of
# tests/optimizer with an .expected file, built at -O3 (with
# L2_IR_VERIFY=1); each must still print what it expects, and the pass is
# covered when some program's code then differs from its code with every
# pass on.  ir_profile_use.sl is built with a profile (--profile-use), which
# some passes go by: the recorded one, tests/optimizer/ir_profile_use.profile
# (a sampled one would differ from run to run).  Its lines are found by their
# text, so it is recorded again (L2_UPDATE_GOLDENS=1: the sum of 8 longer
# runs of the program's -O3 --profile build) when the program changes.
# L2_MUTATION_IR_PASSES names the passes to try (between
# commas); the passes are split between four tests, which run at once.  The
# programs with every pass on are built once, before them; an executable that
# is byte for byte that one is not run again: it prints what that one did.

import ./support.sl
import regex.sl
import json.sl

global __mut_found

# ---------------------------------------------------------------------------
#  The rules
# ---------------------------------------------------------------------------

#group [*, re, text | g] -> [*, addr | len]
# Group g of the regex's last match in the text (a part of the text).
word group
    let re t g in
        re g regex_group over 0 < if 2drop "" ret end
        over - swap t + swap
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

#firsts [*, sl, text, text_len, pattern | pattern_len] -> [* | sl]
# Adds to the list group 1 of each match of the pattern in the text, in
# order.
word firsts
    with sl t tn p pn in
        p @ pn @ 0 regex_compile 0
        with re pos in
            while re @ t @ tn @ pos @ regex_search_from do
                re @ 0 regex_group nip pos swap !
                re @ t @ 1 group str_copy sl @ -rot strlist_push sl swap !
            end
            re @ regex_free
        end
        sl @
    end
end

#rule-names [*] -> [* | sl]
# Every rule L2_OPT_DISABLE can turn off, as selfhost/l2s.sl names them:
# its word rules (`"W1" "W2" ... rc-wrule`: a pattern's two words), its
# literal rules (`K "WORD" ... rc-lrule`: `K WORD`) and the names its
# other rules ask rc-rule-off? for; the test fails when it has none of
# one of the kinds.
word rule-names
    "selfhost/l2s.sl" root-path file_read not if "cannot read selfhost/l2s.sl" fail-test end
    let t tn in
        strlist_new t tn "\"([^\"]+)\" \"([^\"]+)\" (?:\"[^\"]+\" rw|0) -?\\d+ [01] rc-wrule" 32 pairs
        dup strlist_len 0 == if "selfhost/l2s.sl: no word rules (rc-wrule)" fail-test end
        dup strlist_len
        let sl nw in
            sl t tn "(-?\\d+) \"([^\"]+)\" (?:\"[^\"]+\" rw|0) -?\\d+ rc-lrule" 32 pairs
            dup strlist_len nw == if "selfhost/l2s.sl: no literal rules (rc-lrule)" fail-test end
            dup strlist_len
            let sl2 nl in
                sl2 t tn "\"([^\"]+)\" rc-rule-off\\?" firsts
                dup strlist_len nl == if "selfhost/l2s.sl: no rules asked for by rc-rule-off?" fail-test end
            end
        end
    end
end

#chosen-rules [*] -> [* | sl]
# The rules to try: those L2_MUTATION_RULES names (between commas), else
# every rule; the test fails naming the ones l2s does not have.
word chosen-rules
    rule-names
    "L2_MUTATION_RULES" getenv not over 0 == or if 2drop ret end
    "," split
    let all want in
        strlist_new
        want strlist_len upto
            want swap strlist_get
            all 2 pick 2 pick strlist_contains? if 2drop else strlist_push end
        end
        dup strlist_len if ", " join "unknown rules: " 2swap str_cat fail-test strlist_new end
        drop want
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
        11 - ".sl" str_cat __mut_found @ -rot strlist_push __mut_found!
    else 2drop end
end

#golden-programs [*] -> [* | sl]
# The programs with an .asm.golden file under tests (any depth), sorted, as
# absolute paths.
word golden-programs
    strlist_new __mut_found!
    "tests" root-path q( __mut_visit ) walk ignore
    __mut_found @ strlist_sort
end

#with-ext [*, source, source_len, ext | ext_len] -> [*, addr | len]
# The path with its last extension (.sl) replaced by ext (a new string).
word with-ext
    let s sn e en in
        s sn path_ext nip sn swap - s swap e en str_cat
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
            let a in
                a json_len upto
                    a swap json_at json_str
                    2dup "--no-cache" streq if 2drop else sl @ -rot strlist_push sl swap ! end
                end
            end
        else drop end
        sl @
    end
end

#word-label [*, name | namen] -> [*, addr | len]
# A word's assembly label (as l2s's tb-rp-label writes it).
word word-label
    let a n in
        n 8 + strbuf_new "w_" strbuf_append
        n 0 > if a u8@ '0' >= a u8@ '9' <= and if '_' strbuf_append_char end end
        n for
            a n + r@ - u8@
            dup is_alnum? over '_' == or over 128 < and if
                strbuf_append_char
            else
                swap '_' strbuf_append_char swap
                dup 4 shr dup 10 < if '0' else 87 end + rot swap strbuf_append_char swap
                15 band dup 10 < if '0' else 87 end + strbuf_append_char
            end
        end
        n 0 == if "anon" strbuf_append end
        strbuf_detach
    end
end

#s+3 [*, a, an, b, bn, c | cn] -> [*, addr | len]
# A new string of three.
word s+3
    let a an b bn c cn in
        an bn + cn + 16 + strbuf_new
        a an strbuf_append b bn strbuf_append c cn strbuf_append strbuf_detach
    end
end

#golden-asm [*, asm, asmn, src | srcn] -> [*, addr | len]
# tools/l2test.sl's golden-asm (a copy of it): the
# assembly of the `w_NAME:` blocks of the words the source defines (with
# their L_ and . labels; not the runtime's code, directives or data), each
# line without trailing white space, and the branch and data labels
# (L_..._N, str_N, flt_N) numbered in order of appearance.
word golden-asm
    let asm asmn s sn in
        strlist_new
        "(?m)^\\s*(?:inline\\s+)?(?:word|:asm)\\s+(\\S+)" 0 regex_compile 0
        with wanted re pos in
            while re @ s sn pos @ regex_search_from do
                re @ 0 regex_group nip pos swap !
                wanted @ re @ s 1 group word-label strlist_push wanted swap !
            end
            re @ regex_free
            asm asmn lines strlist_new 0
            with ls out keep in
                ls @ strlist_len for
                    ls @ ls @ strlist_len r@ - strlist_get
                    let l ln in
                        ln 0 > if l u8@ is_space? not else 0 end if
                            l ln trim nip 0 > l ln rtrim ":" ends_with? and if
                                l ln ":" 0 index_of_from l swap
                                let h hn in
                                    h hn "w_" starts_with? if
                                        0 wanted @ strlist_len for
                                            wanted @ wanted @ strlist_len r@ - strlist_get h hn streq if drop 1 end
                                        end
                                        keep swap !
                                    else
                                        h hn "L_" starts_with? h hn "." starts_with? or not if 0 keep swap ! end
                                    end
                                end
                            else
                                0 keep swap !
                            end
                        end
                        keep @ if out @ l ln rtrim strlist_push out swap ! end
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
                                let ms me in
                                    sb @ l @ at @ + ms at @ - strbuf_append drop
                                    rn @ l @ 1 group rn @ l @ 2 group
                                    let g1 g1n g2 g2n in
                                        g1 g1n " " g2 g2n s+3
                                        let key keyn in
                                            -1 keys @ strlist_len for
                                                keys @ keys @ strlist_len r@ - strlist_get key keyn streq if
                                                    drop keys @ strlist_len r@ -
                                                end
                                            end
                                            dup 0 < if
                                                drop
                                                0 keys @ strlist_len for
                                                    keys @ keys @ strlist_len r@ - strlist_get
                                                    g1 g1n starts_with? if
                                                        keys @ keys @ strlist_len r@ - strlist_get drop g1n + u8@ 32 == if 1 + end
                                                    end
                                                end
                                                keys @ key keyn strlist_push keys swap !
                                                counts @ over da_push counts swap !
                                            else
                                                counts @ swap da_get
                                            end
                                            sb @ g1 g1n strbuf_append "_" strbuf_append swap strbuf_append_int drop
                                        end
                                    end
                                    me at swap !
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
    let s sn r rn key in
        s sn path_stem "." str_cat key int>s str_cat scratch-path
        let dir dirn in
            l2s s sn cmd_arg "--no-cache" cmd_arg "-O1" cmd_arg "--emit-asm" cmd_arg "-o" cmd_arg
            dir dirn ".asm" str_cat cmd_arg "--temp-dir" cmd_arg dir dirn cmd_arg
            s sn compile-flags
            let sl in sl strlist_len upto sl swap strlist_get cmd_arg end end
            "L2_OPT_DISABLE" cmd_unset_env
            rn if "L2_OPT_DISABLE" r rn cmd_env end
            run
            code 0 != if "" 0 ret end
            dir dirn ".asm" str_cat file_read not if 2drop "" 0 ret end
            s sn file_read ignore golden-asm 1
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
            let s sn in
                s sn "" 0 word-asm
                if s sn golden-text streq else 2drop 0 end
                if ok @ s sn strlist_push ok swap !
                else
                    sb @ s sn root "/" str_cat strip_prefix drop strbuf_append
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
                let i in
                    rules @ i strlist_get
                    let r rn in
                        0
                        progs @ strlist_len upto
                            progs @ swap strlist_get
                            2 pick if 2drop else
                                let s sn in
                                    drop
                                    s sn r rn i 1 + word-asm
                                    if s sn golden-text streq not else 2drop 1 end
                                end
                            end
                        end
                        not if miss @ "not covered: " r rn str_cat strlist_push miss swap ! end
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

# ---------------------------------------------------------------------------
#  The SSA form's passes
# ---------------------------------------------------------------------------

global __mut_ir_found

#ir-pass-names [*] -> [* | sl]
# The passes L2_IR_OFF turns off (`"NAME" drop ir_pass_off` in
# selfhost/l2s_ssa_c.sl, each once, sorted), or those L2_MUTATION_IR_PASSES
# names; the test fails naming the ones it does not have.
word ir-pass-names
    "selfhost/l2s_ssa_c.sl" root-path file_read not if "cannot read selfhost/l2s_ssa_c.sl" fail-test end
    let t tn in
        strlist_new t tn "\"(ir_[a-z_0-9]+)\" drop ir_pass_off" firsts
        strlist_new
        with all uniq in
            all @ strlist_len upto
                all @ swap strlist_get
                uniq @ 2 pick 2 pick strlist_contains? if 2drop else uniq @ -rot strlist_push uniq swap ! end
            end
            uniq @ strlist_sort
            dup strlist_len 0 == if "selfhost/l2s_ssa_c.sl: no passes (ir_pass_off)" fail-test end
            "L2_MUTATION_IR_PASSES" getenv not over 0 == or if 2drop ret end
            "," split
            let have want in
                strlist_new
                want strlist_len upto
                    want swap strlist_get
                    have 2 pick 2 pick strlist_contains? if 2drop else strlist_push end
                end
                dup strlist_len if ", " join "unknown passes: " 2swap str_cat fail-test strlist_new end
                drop want
            end
        end
    end
end

#__mut_ir_visit [*, path, path_len | type] -> [*]
# walk's visitor: keeps the program of an NAME.expected file (NAME.sl).
word __mut_ir_visit
    drop
    2dup ".expected" ends_with? if
        9 - ".sl" str_cat __mut_ir_found @ -rot strlist_push __mut_ir_found!
    else 2drop end
end

#ir-programs [*] -> [* | sl]
# The programs of tests/optimizer with an .expected file, sorted.
word ir-programs
    strlist_new __mut_ir_found!
    "tests/optimizer" root-path q( __mut_ir_visit ) walk ignore
    __mut_ir_found @ strlist_sort
end

# The program built with a profile of itself.
const PROFILED "ir_profile_use"

global __mut_profile    # its profile's path (a string; a cell each)
global __mut_profile_n

# What the programs are with every pass on, in ir-programs' order (made by
# before-all: each test's process has them): the assembly, the executable's
# bytes and what it prints ("build failed" for one that does not build).
global __mut_base_asm
global __mut_base_exe
global __mut_base_out

#recorded-path [*] -> [*, path | path_len]
# The recorded profile, as text: the keys of the program's lines with code,
# then a line for each chain of calls found, the samples it had and its
# lines' keys (the first the one that ran).
word recorded-path "tests/optimizer/" PROFILED str_cat ".profile" str_cat root-path end

#row-key [*, raw | address:int] -> [* | key]
# The key of the line the address is in, by the profile's table of lines (0:
# none).
word row-key
    let raw at in
        # (from the last line down: the first at or before it)
        raw 24 + @ for
            raw 16 + r@ 16 * + dup @ at <= if 8 + @ ret end drop
        end
        0
    end
end

#raw-chains [*, chains, raw | n] -> [* | chains]
# Adds the chain of each sample of the profile to the list, as text.
word raw-chains
    let raw n in
        raw 24 + @ 16 * 32 +
        while dup n < do
            dup raw + @ 0xffffffff band
            let at m in
                64 strbuf_new
                m upto
                    let k in
                        " " strbuf_append
                        # (a return address: the call before it)
                        raw raw at + 8 + k 8 * + @ k 0 != - row-key strbuf_append_int
                    end
                end
                strbuf_str str_copy strlist_push
                at 8 + m 8 * +
            end
        end
        drop
    end
end

#profile-record [*] -> [*]
# PROFILED built with -O3 --profile and run 8 times with an argument (it
# runs longer): the recorded profile.
word profile-record
    "profile.new" scratch-path
    let dir dirn in
        dir dirn mkdir_p ignore
        l2s "tests/optimizer/" PROFILED str_cat ".sl" str_cat root-path cmd_arg
        "-O3" cmd_arg "--profile" cmd_arg "--no-cache" cmd_arg "-o" cmd_arg dir dirn "/exe" str_cat cmd_arg
        "--temp-dir" cmd_arg dir dirn cmd_arg "L2_IR_OFF" cmd_unset_env run
        code 0 != if "the --profile build failed:\n" out+err str_cat fail-test end
        strlist_new 1024 strbuf_new "lines" strbuf_append
        with chains text in
            8 for
                dir dirn "/exe" str_cat cmd_new "x" cmd_arg dir dirn cmd_cwd 60000 cmd_timeout run
                code 0 assert=
                dir dirn "/l2prof.out" str_cat file_read 1 assert=
                let raw n in
                    chains @ strlist_len 0 == if
                        raw 24 + @ upto
                            text @ " " strbuf_append raw 40 + 2 pick 16 * + @ strbuf_append_int text swap ! drop
                        end
                        text @ "\n" strbuf_append text swap !
                    end
                    chains @ raw n raw-chains chains swap !
                end
            end
            chains @ strlist_sort chains swap !
            0 while dup chains @ strlist_len < do
                dup
                while dup chains @ strlist_len < if
                    2dup chains @ swap strlist_get rot chains @ swap strlist_get streq
                else 0 end do 1 + end
                # (from, to: the same chain)
                2dup swap - text @ swap strbuf_append_int
                2 pick chains @ swap strlist_get strbuf_append "\n" strbuf_append text swap !
                nip
            end
            drop
            recorded-path text @ strbuf_str file_write 0 assert>
        end
    end
end

#cell+ [*, sb | n] -> [* | sb]
# Appends the cell's 8 bytes.
word cell+ 8 strbuf_append_le end

#profile-write [*] -> [*]
# The profile, made from the recorded text: a table of the lines, 16
# bytes of code each, and each chain as often as it was found.
word profile-write
    recorded-path file_read not if "no recorded profile (record it: L2_UPDATE_GOLDENS=1)" fail-test end
    "\n" split
    let rows in
        rows 0 strlist_get split_ws
        let keys in
            64 strbuf_new
            0x0300464f5250324c cell+ 0 cell+ 64 cell+ keys strlist_len 1 - cell+
            keys strlist_len 1 - upto
                let i in i 1 + 16 * cell+ keys i 1 + strlist_get parse_int 1 assert= cell+ end
            end
            1 while dup rows strlist_len < do
                let r in
                    rows r strlist_get split_ws
                    let chain in
                        chain strlist_len 1 > if
                            chain 0 strlist_get parse_int 1 assert= for
                                chain strlist_len 1 - cell+
                                chain strlist_len 1 - upto
                                    let k in
                                        chain k 1 + strlist_get
                                        let a an in
                                            0 keys strlist_len 1 - upto
                                                let i in keys i 1 + strlist_get a an streq if drop i 1 + 16 * end end
                                            end
                                            8 + cell+
                                        end
                                    end
                                end
                            end
                        end
                    end
                    r 1 +
                end
            end
            drop
            "profile/l2prof.out" scratch-path 2dup __mut_profile_n! __mut_profile!
            let sb p pn in
                p pn path_dir mkdir_p ignore
                p pn sb strbuf_str file_write 0 assert>
            end
        end
    end
end

#ir-build [*, source, source_len, pass, pass_len, key | k] -> [*, asm, asm_len, exe, exe_len, out, out_len | ok]
# The program built at -O3 by the compiler under test (L2_IR_VERIFY=1,
# the pass turned off: L2_IR_OFF=PASS; none for ""), in a directory of the
# scratch directory named by the key: its assembly, the executable's bytes
# and what it prints (it is run unless it is the executable of program K of
# those with every pass on; K -1: run); ok 0 when it does not build, with
# the compiler's output.
word ir-build
    let s sn p pn key k in
        s sn path_stem "." str_cat key int>s str_cat scratch-path
        let dir dirn in
            l2s s sn cmd_arg "-O3" cmd_arg "--no-cache" cmd_arg "-o" cmd_arg dir dirn "/exe" str_cat cmd_arg
            "--temp-dir" cmd_arg dir dirn cmd_arg
            "L2_IR_OFF" cmd_unset_env "L2_IR_VERIFY" "1" cmd_env
            pn if "L2_IR_OFF" p pn cmd_env end
            s sn path_stem PROFILED streq if "--profile-layout" cmd_arg "--profile-use" cmd_arg __mut_profile @ __mut_profile_n @ cmd_arg end
            run
            code 0 != if "" "" "build failed:\n" out+err str_cat 0 ret end
            dir dirn "/" str_cat s sn path_stem str_cat ".asm" str_cat file_read not if 2drop "" end
            dir dirn "/exe" str_cat file_read not if 2drop "" end
            let e en in
                k 0 >= if e en __mut_base_exe @ k strlist_get streq else 0 end en 0 > and if
                    e en __mut_base_out @ k strlist_get 1 ret
                end
                e en dir dirn "/exe" str_cat cmd_new 30000 cmd_timeout run out str_copy 1
            end
        end
    end
end

#ir-bases [*] -> [*]
# Builds the programs with every pass on.
word ir-bases
    strlist_new __mut_base_asm! strlist_new __mut_base_exe! strlist_new __mut_base_out!
    ir-programs
    let progs in
        progs strlist_len upto
            progs swap strlist_get "" 100 -1 ir-build drop
            let a an e en o on in
                __mut_base_asm @ a an strlist_push __mut_base_asm!
                __mut_base_exe @ e en strlist_push __mut_base_exe!
                __mut_base_out @ o on strlist_push __mut_base_out!
            end
        end
    end
end

# (in the runner, before the tests)
before-all "L2_UPDATE_GOLDENS" env-set? if profile-record end profile-write ir-bases end

# Each pass off: the programs print what they expect, and one's code
# changes.  The passes are split between four tests, which run at once.
@timeout 1200000
test-each "every SSA pass is covered and keeps the programs' output" ( 0 ) ( 1 ) ( 2 ) ( 3 )
    ir-pass-names ir-programs strlist_new
    with shard passes progs bad in
        __mut_base_asm @ strlist_len progs @ strlist_len assert=
        passes @ strlist_len upto
            dup 4 % shard @ == if
                let i in
                    passes @ i strlist_get
                    let p pn in
                        0
                        progs @ strlist_len upto
                            let k in
                                progs @ k strlist_get
                                let s sn in
                                    s sn p pn shard @ 200 + k ir-build
                                    let a an e en o on ok in
                                        ok not if
                                            bad @ p pn " off: " str_cat s sn path_stem str_cat ": " str_cat o on 300 min str_cat strlist_push bad swap !
                                        else
                                            o on s sn ".expected" with-ext file_read not if 2drop "" end streq not if
                                                bad @ p pn " off: " str_cat s sn path_stem str_cat " does not print what it expects" str_cat strlist_push bad swap !
                                            end
                                            a an __mut_base_asm @ k strlist_get streq not or
                                        end
                                    end
                                end
                            end
                        end
                        not if bad @ "not covered: " p pn str_cat strlist_push bad swap ! end
                    end
                end
            else drop end
        end
        bad @ "\n" join "" assert-str=
    end
end
