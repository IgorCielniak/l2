# Differential fuzzing of the compiler's optimization levels, and of its
# diagnostics against the recorded ones (seeded, deterministic), in the
# compiler under test (support.sl's compiler-path):
#
# * random valid programs (fuzz_support.sl's sc-program, the stack cache's
#   generator), built at -O0, -O1 and -O2, print the same and exit the
#   same, and every fourth one prints what is recorded;
# * random token soup inside definitions: the recorded errors (codes,
#   messages, places), or a compile;
# * random nests of blocks (else-chains on one line or several: elif
#   chains closed by one `end`, else-ifs nested with one per block; `with`
#   blocks, loops, `match`): the compiler takes the recorded ones, and
#   those built at -O0 and -O2 run alike;
# * random valid programs built at -O2 and at -O3 (its SSA form, checked
#   after each pass by L2_IR_VERIFY) print the same and exit the same;
# * random programs on doubles (float_fuzz.sl) print the same bits at -O0,
#   -O2 and -O3.
#
# The programs are tools/test_diff_fuzz.py's: made from Python's
# random.Random(SEED) (+1, +2, +3 for the other kinds), drawn as Python
# draws by mt.sl and pyrandom.sl, so the texts recorded in
# tools/goldens/test_diff_fuzz.json for the default seed hold.
# L2_FUZZ_ITERATIONS scales the counts (the programs past the recorded ones
# are checked across levels only); L2_FUZZ_SEED picks another seed (then
# across levels only).  Each kind is split between tests that take the
# programs whose index leaves their row's remainder; they run at once.
#
#   tools/l2tests/run.sh tools/l2tests/test_diff_fuzz.sl
#   L2_FUZZ_ITERATIONS=200 L2_FUZZ_SEED=7 tools/l2tests/run.sh tools/l2tests/test_diff_fuzz.sl

import ./fuzz_support.sl
import ./float_fuzz.sl

const DEFAULT_ITERATIONS 40
const DEFAULT_SEED 20261201

#iterations [*] -> [* | n]
# L2_FUZZ_ITERATIONS, else 40.
word iterations "L2_FUZZ_ITERATIONS" DEFAULT_ITERATIONS env-int end

#seed [*] -> [* | n]
# L2_FUZZ_SEED, else 20261201.
word seed "L2_FUZZ_SEED" DEFAULT_SEED env-int end

#recorded? [*, index | per] -> [* | flag]
# Whether the index-th program of a kind made per iteration has a recorded
# text (the default seed's first DEFAULT_ITERATIONS * per).
word recorded?
    DEFAULT_ITERATIONS * < seed DEFAULT_SEED == and
end

#named [*, prefix, prefix_len | i] -> [*, addr | len]
# The prefix followed by the number (a new string): "g3".
word named int>s str_cat end

#fuzz-golden [*, key, key_len, text | text_len] -> [*]
# The text is the one recorded under KEY in tools/goldens/test_diff_fuzz.json.
word fuzz-golden
    let k kn t tn in "test_diff_fuzz" k kn t tn golden end
end

# ---------------------------------------------------------------------------
#  The generators (test_diff_fuzz.py's)
# ---------------------------------------------------------------------------

#soup-program [*] -> [*, addr | len]
# soup_program: a definition of 1 to 14 random tokens (words, literals,
# block words, brackets) and a main calling it (a new string).
word soup-program
    64 strbuf_new
    1 14 g-int for
        part
        "dup drop swap over rot + - * / mod = < if else end for while do begin again break 1 0 -7 42 \"s\" puti cr nosuchword pts word [ ] { } ; :asm with in x ret exit 0x10 'a' &dup i"
        g-pick +s
    end
    strbuf_detach
    let w wn in
        256 strbuf_new "import stdlib.sl\nword f " +s w wn +t " end\nword main f 0 end\n" +s strbuf_detach
    end
end

#blocks-code [*, depth | in_loop] -> [*, addr | len]
# blocks_code: 1 to 3 nested blocks that leave the stack as they found it
# (`v` a local of the word's, when it has one); in a loop, a `break` or
# `continue` may leave it from any depth (a new string).
word blocks-code
    let depth loop in
        64 strbuf_new
        let sb in
            1 3 g-int for
                g-rnd
                let r in
                    depth 2 > r 0.25 f< or if
                        sb part
                        loop if
                            "1 drop,v @ drop,2 3 + drop,dup drop,dup 2 == if continue end,dup 3 > if break end"
                        else
                            "1 drop,v @ drop,2 3 + drop,dup drop"
                        end
                        44 g-pick-by +s drop
                    elif r 0.45 f< if
                        # an else-chain: on one line or several, one `end` or one per
                        # block (an `else` block on a line of its own: by the layout
                        # rule an `if` after the `else` on its line would continue the
                        # chain).  A link is written `else`, and made `elif` when the
                        # ends drawn after it are one for the chain (an `if` after an
                        # `else` is then a nested block, with its own `end`)
                        0 2 g-int 0.6 g-chance
                        let links one in
                            sb part
                            0 2 g-int +n " if " +s depth 1 + loop blocks-code +t
                            2 da_new
                            with at in
                                links for
                                    one if 32 else 10 end strbuf_append_char
                                    at at @ 2 pick strbuf_len da_push !
                                    "else " +s 0 2 g-int +n " if " +s depth 1 + loop blocks-code +t
                                end
                                0.6 g-chance if
                                    one if 32 else 10 end strbuf_append_char
                                    "else\n" +s depth 1 + loop blocks-code +t
                                end
                                " " +s
                                one if 0.5 g-chance else 0 end
                                if
                                    at @ da_len for
                                        dup strbuf_data at @ r@ 1 - da_get + "elif" memcpy 2drop
                                    end
                                    "end" +s
                                else
                                    "end" +s links for " end" +s end
                                end
                                at @ da_free
                            end
                            drop
                        end
                    elif r 0.6 f< if
                        sb part "0 begin 1 + dup " +s 1 3 g-int +n " > if break end " +s
                        depth 1 + 1 blocks-code +t " again drop" +s drop
                    elif r 0.72 f< if
                        sb part 0 3 g-int +n " for " +s depth 1 + 1 blocks-code +t " end" +s drop
                    elif r 0.82 f< if
                        sb part "0 while dup " +s 1 3 g-int +n " < do 1 + " +s
                        depth 1 + 1 blocks-code +t " end drop" +s drop
                    elif r 0.92 f< if
                        sb part "5 with w in " +s depth 1 + loop blocks-code +t " w @ drop end" +s drop
                    else
                        sb part 0 3 g-int +n " match [0] => " +s depth 1 + loop blocks-code +t
                        " [1 | 2] => " +s depth 1 + loop blocks-code +t
                        " [_] => " +s depth 1 + loop blocks-code +t " end" +s drop
                    end
                end
            end
            sb strbuf_detach
        end
    end
end

#blocks-program [*] -> [*, addr | len]
# blocks_program: a word f of blocks-code inside `with v in` (7 times in 10),
# else with `v @` written 7, and a main calling it (a new string).
word blocks-program
    0 0 blocks-code
    let b bn in
        256 strbuf_new "import stdlib.sl\nword f\n    " +s
        0.7 g-chance if
            "with v in " +s b bn +s " end" +s
        else
            b bn "v @" "7" replace +t
        end
        "\nend\nword main 3 f 0 end\n" +s
        b bn str_free
        strbuf_detach
    end
end

# ---------------------------------------------------------------------------
#  Builds and runs
# ---------------------------------------------------------------------------

#write-program [*, name, name_len, text | text_len] -> [*]
# Writes the text to NAME.sl in the scratch directory, and frees it.
word write-program
    let nm nmn t tn in
        nm nmn ".sl" str_cat t tn write-scratch 2drop
        t tn str_free
    end
end

#level-run [*, name, name_len, level | level_len] -> [*, addr | len]
# build_run: NAME.sl of the scratch directory built at LEVEL (-O0, ...)
# into NAME.O0 (...) and run: Python's repr of ('no build', returncode,
# the last 300 characters of stderr), or of what it did (repr-run).
word level-run
    let nm nmn l ln in
        nm nmn ".sl" str_cat scratch-path
        nm nmn "." str_cat l 1 + ln 1 - str_cat scratch-path
        let p pn e en in
            scratch l2s-in l ln cmd_arg p pn cmd_arg "--no-cache" cmd_arg "-o" cmd_arg e en cmd_arg
            "--temp-dir" cmd_arg p pn l ln str_cat ".t" str_cat cmd_arg
            120000 cmd_timeout run
            code if
                64 strbuf_new "('no build', " +s rc +n ", " +s err 300 char-tail repr-str ")" +s strbuf_detach
            else
                e en run-exe
            end
        end
    end
end

#behaviour [*, name, name_len, levels | levels_len] -> [*, addr | len]
# The program's status and output at the first of the levels (separated by
# spaces), as level-run gives them; a check fails for each other level
# where they differ.
word behaviour
    let nm nmn lv lvn in
        lv lvn 32 split_char
        let sl in
            nm nmn sl 0 strlist_get level-run
            let ra ran in
                sl strlist_len 1 - for
                    sl sl strlist_len r@ - strlist_get
                    let l ln in
                        nm nmn l ln level-run
                        ra ran
                        nm nmn ".sl: " str_cat sl 0 strlist_get str_cat " vs " str_cat l ln str_cat
                        "the same status and output at each level"
                        _l2t_streq
                    end
                end
                sl strlist_free
                ra ran
            end
        end
    end
end

#take-shard? [*, index, shard | shards] -> [* | flag]
# Whether the index-th program is the shard's to check.
word take-shard? rot swap % == end

# ---------------------------------------------------------------------------
#  The tests
# ---------------------------------------------------------------------------

test "the draws are Python's (random.Random(20261201))"
    # random(), choice, sample twice, choice of cells, randint,
    # getrandbits(64): the values python3 gives
    20261201 mt_new
    let g in
        g mt_random 4594277895059388760 assert=
        g "a b c d e" py-choice "b" assert-str=
        g 6 2 py-sample
        dup @ 1 assert= dup 8 + @ 5 assert= 16 free
        g 8 3 py-sample
        dup @ 3 assert= dup 8 + @ 1 assert= dup 16 + @ 0 assert= 24 free
        g { 1 2 5 1000 100003 } py-choice-cell 1 assert=
        g -9 9 mt_randint -2 assert=
        g 64 mt_getrandbits 5944766919074345316 assert=
        g mt_free
    end
end

@timeout 600000
test-each "random programs behave alike at -O0, -O1 and -O2" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 )
    let shard in
        seed mt_new dup py-use
        iterations for
            iterations r@ -
            let i in
                "g" i named sc-program
                i shard 5 take-shard? if
                    write-program
                    "g" i named "-O0 -O1 -O2" behaviour
                    i 4 % 0 == i 1 recorded? and if
                        "run g" i named 2swap fuzz-golden
                    else 2drop end
                else str_free 2drop end
            end
        end
        mt_free
    end
end

#o3-run [*, name, name_len, level | level_len] -> [*, addr | len]
# NAME.sl built at LEVEL with L2_IR_VERIFY=1 and run: repr-run, or "" after
# a failed check that it did not build.
word o3-run
    let nm nmn l ln in
        nm nmn ".sl" str_cat scratch-path
        nm nmn "." str_cat l 1 + ln 1 - str_cat scratch-path
        let p pn e en in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg l ln cmd_arg "-o" cmd_arg e en cmd_arg
            "--temp-dir" cmd_arg p pn l ln str_cat ".t" str_cat cmd_arg
            "L2_IR_VERIFY" "1" cmd_env
            120000 cmd_timeout run
            code if
                err 300 char-tail "" nm nmn " " str_cat l ln str_cat ": did not build" str_cat
                "the program builds" _l2t_streq
                "" ret
            end
            e en run-exe
        end
    end
end

@timeout 600000
test-each "random programs behave alike at -O2 and -O3 (its SSA form verified)" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 ) ( 6 ) ( 7 )
    let shard in
        seed 2 + mt_new dup py-use
        iterations 2 * for
            iterations 2 * r@ -
            let i in
                "o" i named sc-program
                i shard 8 take-shard? if
                    write-program
                    "o" i named "-O2" o3-run
                    dup if "o" i named "-O3" o3-run else "" end
                    let a an b bn in
                        a an b bn streq not an bn and and if
                            b bn a an "o" i named ".sl: -O3 vs -O2" str_cat
                            "the same status and output at -O2 and -O3" _l2t_streq
                        end
                    end
                else str_free 2drop end
            end
        end
        mt_free
    end
end

@timeout 600000
test-each "random programs on doubles print the same bits at -O0, -O2 and -O3" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 )
    let shard in
        seed 4 + mt_new dup py-use
        iterations 3 * for
            iterations 3 * r@ -
            let i in
                "f" i named float-program
                i shard 6 take-shard? if
                    write-program
                    "f" i named "-O0" o3-run
                    let a an in
                        a an "(0, '" starts_with? "f" i named ".sl: runs" str_cat "true" _l2t_true
                        "f" i named "-O2" o3-run a an "f" i named ".sl: -O2 vs -O0" str_cat "the same bits" _l2t_streq
                        "f" i named "-O3" o3-run a an "f" i named ".sl: -O3 vs -O0" str_cat "the same bits" _l2t_streq
                    end
                else str_free 2drop end
            end
        end
        mt_free
    end
end

#report-line? [*, addr | len] -> [* | flag]
# Whether the line is one a report keeps: test_diff_fuzz.py's REPORT,
# ^((error|warning)(\[[^\]]*\])?: |  --> ).
word report-line?
    2dup "  --> " starts_with? if 2drop 1 ret end
    2dup "error" starts_with? if 5 elif 2dup "warning" starts_with? if 7 else 0 end
    with a n k in
        k @ 0 == if 0 ret end
        # an optional [code]: up to the first ]
        n @ k @ > if
            a @ k @ + c@ 91 == if
                a @ n @ "]" k @ index_of_from
                dup 0 < if drop 0 ret end
                1 + k swap !
            end
        end
        a @ k @ + n @ k @ - ": " starts_with?
    end
end

#soup-report [*, name | name_len] -> [*, addr | len]
# NAME.sl of the scratch directory compiled (no artifact): "exit N", then
# the report's headline and place lines (report-line?, the scratch
# directory written <dir>), and a line "(unexpected: ...)" with the end of
# stderr when the status is not 0 or 1, or is 1 with no error (a new
# string).
word soup-report
    let nm nmn in
        nm nmn ".sl" str_cat scratch-path
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg "--no-artifact" cmd_arg
            "--temp-dir" cmd_arg p pn ".t" str_cat cmd_arg 120000 cmd_timeout run
        end
        256 strbuf_new "exit " +s rc +n
        0 err lines
        with sb errs sl in
            sl @ strlist_len for
                sl @ sl @ strlist_len r@ - strlist_get
                2dup report-line? if
                    rtrim scratch "<dir>" replace
                    2dup "error" starts_with? if errs 1 ! end
                    sb @ 10 strbuf_append_char -rot +t drop
                else 2drop end
            end
            sl @ strlist_free
            rc 0 != rc 1 != and rc 0 != errs @ not and or if
                sb @ "\n(unexpected: " +s err 300 char-tail repr-str ")" +s drop
            end
            sb @ strbuf_detach
        end
    end
end

@timeout 600000
test-each "random token soup gets the recorded diagnostics" ( 0 ) ( 1 ) ( 2 ) ( 3 )
    let shard in
        seed 1 + mt_new dup py-use
        iterations 3 * for
            iterations 3 * r@ -
            let i in
                "s" i named soup-program
                i shard 4 take-shard? if
                    write-program
                    "s" i named soup-report
                    2dup "(unexpected:" assert-not-contains
                    i 3 recorded? if "soup s" i named 2swap fuzz-golden else str_free end
                else str_free 2drop end
            end
        end
        mt_free
    end
end

@timeout 600000
test-each "random nests of blocks: the recorded ones taken, and alike at -O0 and -O2" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 )
    let shard in
        seed 3 + mt_new dup py-use
        iterations 3 * for
            iterations 3 * r@ -
            let i in
                "b" i named blocks-program
                i shard 6 take-shard? if
                    write-program
                    "b" i named ".sl" str_cat scratch-path
                    let p pn in
                        scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg "--no-artifact" cmd_arg
                        "--temp-dir" cmd_arg p pn ".t" str_cat cmd_arg 120000 cmd_timeout run
                    end
                    # (a program the generator's nest makes no valid one is
                    # refused, as recorded)
                    rc if
                        "exit " rc int>s str_cat
                    else
                        "b" i named "-O0 -O2" behaviour str_free
                        "takes"
                    end
                    i 3 recorded? if "blocks b" i named 2swap fuzz-golden else 2drop end
                else str_free 2drop end
            end
        end
        mt_free
    end
end
