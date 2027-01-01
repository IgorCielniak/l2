# Differential fuzzing of the compiler's optimization levels, and of its
# diagnostics against the recorded ones (seeded, deterministic), in the
# compiler under test (support.sl's compiler-path):
#
# * random valid programs (fuzz_support.sl's sc-program, the stack cache's
#   generator), built at -O0, -O1, -O2 and with no -O, print the same and exit the
#   same, and every fourth one prints what is recorded;
# * random token soup inside definitions: the recorded errors (codes,
#   messages, places), or a compile;
# * random nests of blocks (else-chains on one line or several: elif
#   chains closed by one `end`, else-ifs nested with one per block; `let`
#   blocks, loops, `match`): the compiler takes the recorded ones, and
#   those built at -O0, -O2 and with no -O run alike;
# * random valid programs built at -O2 and at -O3 (its SSA form, checked
#   after each pass by L2_IR_VERIFY) print the same and exit the same, and so
#   do those built with no -O, all or some of their words through that form
#   (L2_LOOP_WORDS);
# * random programs on doubles (float_fuzz.sl) print the same bits at -O0,
#   -O2, -O3 and with no -O;
# * C functions of random signatures get the same arguments, and give the
#   same result, from C, from L2 by their name and from L2 by their address.
#
# The programs are tools/test_diff_fuzz.py's: made from Python's
# random.Random(SEED) (+1, +2, +3 for the other kinds), drawn as Python
# draws by mt.sl and pyrandom.sl, so the texts recorded in
# tools/l2tests/data/goldens/test_diff_fuzz.json for the default seed hold.
# L2_FUZZ_ITERATIONS scales the counts (the programs past the recorded ones
# are checked across levels only); L2_FUZZ_SEED picks another seed (then
# across levels only).  Each kind is split between tests that take the
# programs whose index leaves their row's remainder; they run at once.
#
#   tools/l2tests/run.sh tools/l2tests/test_diff_fuzz.sl
#   L2_FUZZ_ITERATIONS=200 L2_FUZZ_SEED=7 tools/l2tests/run.sh tools/l2tests/test_diff_fuzz.sl

import ./fuzz_support.sl
import ./float_fuzz.sl
import lang/short_circuit.sl

const DEFAULT_ITERATIONS 40
const DEFAULT_SEED 20261201

# L2_FUZZ_ITERATIONS, else 40.
[*] -> [* | n:int]
word iterations "L2_FUZZ_ITERATIONS" DEFAULT_ITERATIONS env-int end

# L2_FUZZ_SEED, else 20261201.
[*] -> [* | n:int]
word seed "L2_FUZZ_SEED" DEFAULT_SEED env-int end

# Whether the index-th program of a kind made per iteration has a recorded
# text (the default seed's first DEFAULT_ITERATIONS * per).
[*, index:int | per:int] -> [* | bool]
word recorded?
    DEFAULT_ITERATIONS * < seed DEFAULT_SEED == and
end

# The prefix followed by the number (a new string): "g3".
[*, prefix:ptr, prefix_len:int | i:int] -> [*, addr:ptr | len:int]
word named int>s str_cat end

# The text is the one recorded under KEY in tools/l2tests/data/goldens/test_diff_fuzz.json.
[*, key:ptr, key_len:int, text:ptr | text_len:int] -> [*]
word fuzz-golden
    let k kn t tn in "test_diff_fuzz" k kn t tn golden end
end

# ---------------------------------------------------------------------------
#  The generators (test_diff_fuzz.py's)
# ---------------------------------------------------------------------------

# soup_program: a definition of 1 to 14 random tokens (words, literals,
# block words, brackets) and a main calling it (a new string).
[*] -> [*, addr:ptr | len:int]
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

# blocks_code: 1 to 3 nested blocks that leave the stack as they found it
# (`v0` a local of the word's, when it has one); in a loop, a `break` or
# `continue` may leave it from any depth (a new string).
[*, depth:int | in_loop:int] -> [*, addr:ptr | len:int]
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
                            "1 drop,v0 drop,2 3 + drop,dup drop,dup 2 == if continue end,dup 3 > if break end"
                        else
                            "1 drop,v0 drop,2 3 + drop,dup drop"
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
                            let at in
                                links for
                                    one if 32 else 10 end strbuf_append_char
                                    &at at 2 pick strbuf_len da_push !
                                    "else " +s 0 2 g-int +n " if " +s depth 1 + loop blocks-code +t
                                end
                                0.6 g-chance if
                                    one if 32 else 10 end strbuf_append_char
                                    "else\n" +s depth 1 + loop blocks-code +t
                                end
                                " " +s
                                one and-if 0.5 g-chance end
                                if
                                    at da_len for
                                        dup strbuf_data at r@ 1 - da_get + "elif" memcpy 2drop
                                    end
                                    "end" +s
                                else
                                    "end" +s links for " end" +s end
                                end
                                at da_free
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
                        sb part "5 let w in " +s depth 1 + loop blocks-code +t " w drop end" +s drop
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

# blocks_program: a word f of blocks-code inside `let v0 in` (7 times in 10),
# else with `v0` written 7, and a main calling it (a new string).
[*] -> [*, addr:ptr | len:int]
word blocks-program
    0 0 blocks-code
    let b bn in
        256 strbuf_new "import stdlib.sl\nword f\n    " +s
        0.7 g-chance if
            "let v0 in " +s b bn +s " end" +s
        else
            b bn "v0" "7" replace +t
        end
        "\nend\nword main 3 f 0 end\n" +s
        b bn str_free
        strbuf_detach
    end
end

# ---------------------------------------------------------------------------
#  Builds and runs
# ---------------------------------------------------------------------------

# Writes the text to NAME.sl in the scratch directory, and frees it.
[*, name:ptr, name_len:int, text:ptr | text_len:int] -> [*]
word write-program
    let nm nmn t tn in
        nm nmn ".sl" str_cat t tn write-scratch 2drop
        t tn str_free
    end
end

# build_run: NAME.sl of the scratch directory built at LEVEL (-O0, ...)
# into NAME.O0 (...) and run: Python's repr of ('no build', returncode,
# the last 300 characters of stderr), or of what it did (repr-run).
[*, name:ptr, name_len:int, level:ptr | level_len:int] -> [*, addr:ptr | len:int]
word level-run
    let nm nmn l ln in
        nm nmn ".sl" str_cat scratch-path
        nm nmn "." str_cat l 1 + ln 1 - str_cat scratch-path
        let p pn e en in
            scratch l2s-in l ln cmd_arg p pn cmd_arg "--no-cache --no-stack-check -o" args e en cmd_arg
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

# The program's status and output at the first of the levels (separated by
# spaces), as level-run gives them; a check fails for each other level
# where they differ.
[*, name:ptr, name_len:int, levels:ptr | levels_len:int] -> [*, addr:ptr | len:int]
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

# Whether the index-th program is the shard's to check.
[*, index:int, shard:int | shards:int] -> [* | bool]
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
test-each "random programs behave alike at -O0, -O1, -O2 and with no -O" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 )
    let shard in
        seed mt_new dup py-use
        iterations for
            iterations r@ -
            let i in
                "g" i named sc-program
                i shard 5 take-shard? if
                    write-program
                    "g" i named "-O0 -O1 -O2 --no-cache" behaviour
                    i 4 % 0 == i 1 recorded? and if
                        "run g" i named 2swap fuzz-golden
                    else 2drop end
                else str_free 2drop end
            end
        end
        mt_free
    end
end

global __loop_words      # L2_LOOP_WORDS of the next o3-run (a new string), 0 none
global __loop_words_n

# NAME.sl built at LEVEL with L2_IR_VERIFY=1 and run: repr-run, or "" after
# a failed check that it did not build.
[*, name:ptr, name_len:int, level:ptr | level_len:int] -> [*, addr:ptr | len:int]
word o3-run
    let nm nmn l ln in
        nm nmn ".sl" str_cat scratch-path
        nm nmn "." str_cat l 1 + ln 1 - str_cat scratch-path
        let p pn e en in
            scratch l2s-in p pn cmd_arg "--no-cache --no-stack-check" args l ln cmd_arg "-o" cmd_arg e en cmd_arg
            "--temp-dir" cmd_arg p pn l ln str_cat ".t" str_cat cmd_arg
            "L2_IR_VERIFY" "1" cmd_env
            __loop_words @ if "L2_LOOP_WORDS" __loop_words @ __loop_words_n @ cmd_env end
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
test-each "random programs behave alike at -O1, at -O3 (its SSA form verified), at -O2 and with no -O" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 ) ( 6 ) ( 7 )
    let shard in
        seed 2 + mt_new dup py-use
        iterations 2 * for
            iterations 2 * r@ -
            let i in
                "o" i named sc-program
                i shard 8 take-shard? if
                    write-program
                    "o" i named "-O1" o3-run
                    let a an in
                        # (no -O and -O2: with the words of a small budget, so
                        # that they and the others call each other, then all;
                        # -O2 with none too)
                        7 for k in
                            k 2 == k 4 == or if i 53 * k 40 * + 300 % 20 + elif k 6 == if 0 else 100000 end
                            int>s __loop_words_n! __loop_words!
                            an k 0 > and if "o" i named k 1 == if "-O3" elif k 4 < if "--no-gs" else "-O2" end o3-run else a an end
                            let b bn in
                                a an b bn streq not bn and if
                                    b bn a an "o" i named ".sl: build " str_cat k int>s str_cat " vs -O1" str_cat
                                    "the same status and output as at -O1" _l2t_streq
                                end
                            end
                        end
                        0 __loop_words!
                    end
                else str_free 2drop end
            end
        end
        mt_free
    end
end

@timeout 600000
test-each "random programs on doubles print the same bits at -O0, -O2, -O3 and with no -O" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 )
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
                        "f" i named "--no-gs" o3-run a an "f" i named ".sl: no -O vs -O0" str_cat "the same bits" _l2t_streq
                    end
                else str_free 2drop end
            end
        end
        mt_free
    end
end

# Whether the line is one a report keeps: test_diff_fuzz.py's REPORT,
# ^((error|warning)(\[[^\]]*\])?: |  --> ).
[*, addr:ptr | len:int] -> [* | bool]
word report-line?
    2dup "  --> " starts_with? if 2drop 1 ret end
    2dup "error" starts_with? if 5 elif 2dup "warning" starts_with? if 7 else 0 end
    let a n k in
        k 0 == if 0 ret end
        # an optional [code]: up to the first ]
        n k > if
            a k + u8@ 91 == if
                a n "]" k index_of_from
                dup 0 < if drop 0 ret end
                1 + k!
            end
        end
        a k + n k - ": " starts_with?
    end
end

# NAME.sl of the scratch directory compiled (no artifact): "exit N", then
# the report's headline and place lines (report-line?, the scratch
# directory written <dir>), and a line "(unexpected: ...)" with the end of
# stderr when the status is not 0 or 1, or is 1 with no error (a new
# string).
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word soup-report
    let nm nmn in
        nm nmn ".sl" str_cat scratch-path
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache --no-stack-check" args "--no-artifact" cmd_arg
            "--temp-dir" cmd_arg p pn ".t" str_cat cmd_arg 120000 cmd_timeout run
        end
        256 strbuf_new "exit " +s rc +n
        0 err lines
        let sb errs sl in
            sl strlist_len for
                sl sl strlist_len r@ - strlist_get
                2dup report-line? if
                    rtrim scratch "<dir>" replace
                    2dup "error" starts_with? if 1 errs! end
                    sb 10 strbuf_append_char -rot +t drop
                else 2drop end
            end
            sl strlist_free
            rc 0 != rc 1 != and rc 0 != errs not and or if
                sb "\n(unexpected: " +s err 300 char-tail repr-str ")" +s drop
            end
            sb strbuf_detach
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
test-each "random nests of blocks: the recorded ones taken, and alike at -O0, -O2 and with no -O" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 )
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
                        scratch l2s-in p pn cmd_arg "--no-cache --no-stack-check" args "--no-artifact" cmd_arg
                        "--temp-dir" cmd_arg p pn ".t" str_cat cmd_arg 120000 cmd_timeout run
                    end
                    # (a program the generator's nest makes no valid one is
                    # refused, as recorded)
                    rc if
                        "exit " rc int>s str_cat
                    else
                        "b" i named "-O0 -O2 --no-cache" behaviour str_free
                        "takes"
                    end
                    i 3 recorded? if "blocks b" i named 2swap fuzz-golden else 2drop end
                else str_free 2drop end
            end
        end
        mt_free
    end
end

# ---- C functions of random signatures -------------------------------------------

const C_TYPES "signed char;short;int;long;long long;unsigned char;unsigned short;unsigned int;unsigned long;float;double;double;struct Two;struct Mix;struct Big"

const C_HEAD "#include <stdio.h>
struct Two { long a, b; } two = { -1, 1L << 40 };
struct Mix { double a; long b; } mix = { 0.125, -77 };
struct Big { long a, b, c; } big = { 5, -6, 1L << 50 };
#define END (putchar('\\n'), fflush(stdout))
void show_n(long x) { printf(\" %ld\", x); }
void show_d(double x) { printf(\" %.17g\", x); }
void show_two(struct Two x) { show_n(x.a); show_n(x.b); }
void show_mix(struct Mix x) { show_d(x.a); show_n(x.b); }
void show_big(struct Big x) { show_n(x.a); show_n(x.b); show_n(x.c); }
void line(void) { END; }
void *at_two(void) { return &two; }
void *at_mix(void) { return &mix; }
void *at_big(void) { return &big; }
"

const L2_HEAD "import stdlib.sl
cstruct Two cfield a long cfield b long end
cstruct Mix cfield a double cfield b long end
cstruct Big cfield a long cfield b long cfield c long end
extern void show_n(long x)
extern void show_d(double x)
extern void show_two(struct Two x)
extern void show_mix(struct Mix x)
extern void show_big(struct Big x)
extern void line(void)
extern void *at_two(void)
extern void *at_mix(void)
extern void *at_big(void)
"

[* | sb:ptr] -> [*, addr:ptr | len:int]
word sb-text dup strbuf_data swap strbuf_len end

# A C type's kind: 0 an integer, 1 a float, 2 to 4 a struct.
[*, type:ptr | len:int] -> [* | k:int]
word c-kind
    let t tn in
        t tn "float" streq t tn "double" streq or if 1 ret end
        t tn "struct Two" streq if 2 ret end
        t tn "struct Mix" streq if 3 ret end
        t tn "struct Big" streq if 4 ret end
        0
    end
end

# The C function that prints a value of the kind.
[* | k:int] -> [*, addr:ptr | len:int]
word c-show let k in "show_n;show_d;show_two;show_mix;show_big" ';' k item-at end end

# A random value of the kind, as C and as L2 write it.
[* | k:int] -> [*, in-c:ptr, c-len:int, in-l2:ptr | l2-len:int]
word c-value
    let k in
        k 0 == if
            -70000 70000 g-int 0 40 g-int shl int>s 2dup "L" str_cat 2swap ret
        end
        k 1 == if -4000 4000 g-int int>float 8.0 f/ f>str str_copy 2dup ret end
        "two;mix;big" ';' k 2 - item-at 2dup "at_" 2swap str_cat
    end
end

# Function I: it prints what it gets and gives a value; its calls from C
# (cI), by its name (nI) and by its address (pI), two locals kept around.
[*, c:ptr, l:ptr | i:int] -> [*, c:ptr | l:ptr]
word c-one
    C_TYPES ';' C_TYPES ';' items-count g-below item-at
    0 12 g-int 8 g-below 0 ==
    let c l i rt rtn count void in
        rt rtn c-kind dup c-value let rk rc rcn rl rln in
            void if "void" rtn! rt! end
            256 strbuf_new 256 strbuf_new 256 strbuf_new 256 strbuf_new
            let sig body cargs largs in
                count for j in
                    C_TYPES ';' C_TYPES ';' items-count g-below item-at
                    let t tn in
                        t tn c-kind dup c-value let k a an b bn in
                            sig j if ", " +s end t tn +s " a" +s j +n sig!
                            body k c-show +s "(a" +s j +n "); " +s body!
                            cargs j if ", " +s end a an +s cargs!
                            largs b bn +s " " +s largs!
                        end
                    end
                end
                count 0 == if sig "void" +s sig! end
                c rt rtn +s " f" +s i +n "(" +s sig sb-text +s ") { " +s body sb-text +s
                void not if "return " +s rc rcn +s "; " +s end "}\nvoid c" +s i +n "(void) { " +s
                void if "f" +s i +n "(" +s cargs sb-text +s "); " +s
                else rk c-show +s "(f" +s i +n "(" +s cargs sb-text +s ")); " +s end
                "show_n(4); line(); }\nvoid *p" +s i +n "(void) { return (void *)f" +s i +n "; }\n" +s c!
                l "extern " +s rt rtn +s " f" +s i +n "(" +s sig sb-text +s ")\nextern " +s
                rt rtn +s " (*q" +s i +n ")(" +s sig sb-text +s ")\nextern void c" +s i +n
                "(void)\nextern void *p" +s i +n "(void)\nword n" +s i +n " let a b in " +s
                largs sb-text +s "f" +s i +n void if " " else " " +s rk c-show end +s
                " a b - show_n line end end\nword a" +s i +n " let a b in " +s
                largs sb-text +s "p" +s i +n " q" +s i +n void if " " else " " +s rk c-show end +s
                " a b - show_n line end end\n" +s l!
                sig strbuf_free body strbuf_free cargs strbuf_free largs strbuf_free
            end
        end
        c l
    end
end

# COUNT C functions and the program that calls each, in the three ways.
[* | count:int] -> [*, c:ptr, c-len:int, l2:ptr | l2-len:int]
word c-signatures
    let count in
        256 strbuf_new C_HEAD +s 256 strbuf_new L2_HEAD +s
        count for i in i c-one end
        "word main\n" +s
        3 for way in
            count for i in
                way 0 == if " c" +s i +n else way 1 == if " 9 5 n" else " 9 5 a" end +s i +n end
            end
            "\n line\n" +s
        end
        " 0\nend\n" +s
        let c l in c strbuf_detach l strbuf_detach end
    end
end

@timeout 600000
test-each "C functions of random signatures, called by name and by address" ( 0 ) ( 1 ) ( 2 ) ( 3 )
    let shard in
        "cc" have? not if "no C compiler (cc)" skip-test end
        seed 100 + shard + mt_new dup py-use
        iterations c-signatures
        let c cn l ln in
            "sig.c" c cn write-scratch 2drop
            "sig.sl" l ln write-scratch 2drop
        end
        "cc" cmd_new "-w -O1 -c sig.c -o sig.o" args scratch cmd_cwd run
        code if err fail-test end
        "-O0;-O1;-O2;-O3;--no-gs;-O2 --check-dstack --check-rstack;-O3 --backend nasm" ';' split_char
        let levels in
            levels strlist_len for i in
                scratch l2s-in "sig.sl sig.o -o sig --no-cache" args levels i strlist_get args run
                code if err fail-test end
                err "" assert-str=
                "sig" scratch-path cmd_new run
                code 0 assert=
                out "\n\n" split
                let ways in
                    ways 0 strlist_get " 4\n" assert-contains
                    ways strlist_len 4 assert=
                    ways 1 strlist_get ways 0 strlist_get assert-str=
                    ways 2 strlist_get ways 0 strlist_get assert-str=
                    ways strlist_free
                end
            end
            levels strlist_free
        end
        mt_free
    end
end
