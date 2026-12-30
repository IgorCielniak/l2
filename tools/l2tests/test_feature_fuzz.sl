# Random programs that combine the block words (defer, let, match,
# try, arena-scope, generators, quotations, loops, inline and pure words:
# see feature_fuzz.sl) print what the rules of the language say, at every
# optimization level, under the stack checks and run at compile time.
#
# The programs are made from fixed seeds.  Other runs:
#
#   L2_FUZZ_SEED=7 L2_FUZZ_PROGRAMS=1 tools/l2tests/run.sh tools/l2tests/test_feature_fuzz.sl
#                              # only seed 7's program (a failure prints its seed)
#   L2_FUZZ_SECONDS=1800 tools/l2tests/run.sh tools/l2tests/test_feature_fuzz.sl -- -j 2
#                              # new seeds for half an hour in each of the shards,
#                              # two at once
#
# A failure prints the seed, the level, and the program made as small as it
# goes in L2_FUZZ_SHRINK seconds (60) while it still fails alike, with what
# it must print and what it did.

import ./fuzz_support.sl
import ./feature_fuzz.sl

const SHARDS 6
const DEFAULT_SEED 1000
const DEFAULT_PROGRAMS 36
const CASES 8                           # building costs more than running
const MOST_FAILURES 3                   # a shard stops after so many

# The options each program is built with, separated by `;`.  The first
# (the default level) also finds what does not build.  The last runs the
# program at compile time, its throws and generators too.
[*] -> [*, addr:ptr | len:int]
word levels
    "--no-gs;-O1;-O0;-O2;-O3;-O2 --check-dstack --check-rstack;-O3 --check-dstack --check-rstack;--ct-run-main --no-artifact"
end

const BAD_BUILD 1       # it does not build
const BAD_WARNING 2     # it builds with a warning
const BAD_RUN 3         # it stops otherwise than with status 0
const BAD_OUTPUT 4      # it prints something else

global l-why                            # the code of the error or warning
global l-whyn

# Keeps the first diagnostic's code from the compiler's stderr.
[*, addr:ptr | len:int] -> [*]
word why
    2dup "[" index_of
    let a n i in
        i 0 < if 0 0 else a i + n i - 2dup "]" index_of 0 max nip end
        l-whyn! l-why!
    end
end

# Builds the program at the level and runs it: 0, or a BAD_ code.  (The
# kinds of its names are random: whether they fit is not looked at.)
[*, level:ptr | len:int] -> [* | bad:int]
word try-level
    let l ln in
        "d0.txt" ff-data0 write-scratch 2drop "d1.txt" "" write-scratch 2drop
        "p.sl" ff-text write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg l ln args "-W no-kinds -W no-memory" args "--no-cache" cmd_arg "-o" cmd_arg "p" scratch-path cmd_arg
            "--temp-dir" cmd_arg "p.t" scratch-path cmd_arg 120000 cmd_timeout run
        end
        0 l-why! 0 l-whyn!
        code if err why BAD_BUILD ret end
        err "warning[" contains? if err why BAD_WARNING ret end
        l ln "--ct-run-main" contains? if
            # (the compiler's own line about the artifact comes after it)
            ff-expected let e en in out en min e en streq if 0 else BAD_OUTPUT end end ret
        end
        "p" scratch-path cmd_new 20000 cmd_timeout run
        rc if BAD_RUN ret end
        out ff-expected streq if 0 else BAD_OUTPUT end
    end
end

global s-level
global s-leveln
global s-bad
global s-why
global s-whyn

# Whether the program fails at s-level as the one being shrunk did.
[*] -> [* | bool]
word still-bad?
    s-level @ s-leveln @ try-level s-bad @ ==
    s-bad @ BAD_WARNING <= if l-why @ l-whyn @ s-why @ s-whyn @ streq and end
end

# Shrinks the program that failed, and says how it fails.
[*, seed:int, bad:int, level:ptr | len:int] -> [*, addr:ptr | len:int]
word failure
    let seed bad l ln in
        l s-level! ln s-leveln! bad s-bad! l-why @ l-whyn @ "" str_cat s-whyn! s-why!
        q( still-bad? ) "L2_FUZZ_SHRINK" 60 env-int 1000 * ff-shrink
        still-bad? drop
        1024 strbuf_new
        "\nseed " +s seed +n " at " +s l ln +s ": " +s
        bad match
            [BAD_BUILD] => "does not build"
            [BAD_WARNING] => "builds with a warning"
            [BAD_RUN] => "does not end with status 0"
            [_] => "prints something else"
        end +s
        "\n(L2_FUZZ_SEED=" +s seed +n " L2_FUZZ_PROGRAMS=1 makes it again)\n--- the program, shrunk\n" +s
        ff-text +t
        # (l2 reduce cuts further than the fuzzer's own shrinking)
        "--- smaller (the program saved as p.sl): l2 reduce p.sl" +s
        bad match
            [BAD_BUILD | BAD_WARNING] => " " +s l ln +s " --error " +s l-why @ l-whyn @ +s
            [_] => " --differs -O0 '" +s l ln +s "'" +s
        end "\n" +s
        bad BAD_WARNING <= if "--- the compiler\n" +s err +s
        else
            "--- must print\n" +s ff-expected +t "--- printed (status " +s rc +n ")\n" +s out +s
            err +s
        end
        strbuf_detach
    end
end

# Makes the seed's program and tries it at each level: "" or how it fails.
# (Its cases end soon enough one by one, but not always after each other.)
[* | seed:int] -> [*, addr:ptr | len:int]
word check-seed
    let seed in
        seed CASES ff-program
        ff-ok? not if "" ret end
        levels ';' split_char let sl in
            sl strlist_len for i in
                sl i strlist_get 2dup try-level
                dup if
                    -rot let bad l ln in seed bad l ln failure end ret
                end
                drop 2drop
            end
        end
        ""
    end
end

@timeout 86400000
test-each "random programs that combine the block words" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 )
    let shard in
        "L2_FUZZ_SECONDS" 0 env-int 1000000000 *
        dup if monotonic_ns 1000 / 1000000000 % 1000 * else DEFAULT_SEED end let other in "L2_FUZZ_SEED" other env-int end
        "L2_FUZZ_PROGRAMS" DEFAULT_PROGRAMS env-int
        monotonic_ns 256 strbuf_new 0 shard
        let time seed programs start sb bad i in
            while
                time if monotonic_ns start - time < else i programs < end
                bad MOST_FAILURES < and
            do
                seed i + check-seed
                dup if sb -rot +t sb! 1 bad+! else 2drop end
                SHARDS i+!
            end
            time if 64 strbuf_new i shard - SHARDS / +n " programs" +s strbuf_detach eputs end
            bad if sb strbuf_str fail-test end
            sb strbuf_free
        end
    end
end
