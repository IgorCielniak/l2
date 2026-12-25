# A randomized check of the stack cache: programs built from the words it
# models (stack shuffles, arithmetic, comparisons, memory, the return
# stack, `with` cells, if/else, for, while and begin loops) print the
# same with the cache (the default) as without it (--no-peephole), built
# by the compiler under test (support.sl's compiler-path: L2C).
# Program i of a seed is made by fuzz_support.sl's sc-program from Python's
# random.Random(seed * 100003 + i) (mt.sl, pyrandom.sl), as
# tools/test_stack_cache.py made it.
#
#   tools/l2tests/run.sh tools/l2tests/test_stack_cache.sl         # 60 programs (seed 2), 30 at -O2 (seed 3)
#   L2_STACK_CACHE_N=500 L2_STACK_CACHE_SEED=7 L2_STACK_CACHE_FLAGS=-O2 \
#       tools/l2tests/run.sh tools/l2tests/test_stack_cache.sl    # the first test's count, seed, flags
#
# (L2C names another compiler, as test_stack_cache.py's --compiler did.)
# Each test takes the programs whose index leaves its row's remainder (of
# 6, or 3): they run at once.

import ./fuzz_support.sl

#sc-build [*, name, name_len, exe, exe_len, flags | flags_len] -> [*, addr | len]
# Builds the program NAME of the scratch directory into EXE with the flags
# (split at spaces) and runs it: Python's repr of ("build failed", the
# last 2000 characters of stderr), or of what the program did (repr-run).
# No word goes through the SSA form (L2_LOOP_WORDS=0): the cache writes all.
word sc-build
    with nm nmn e en f fn in
        l2s nm @ nmn @ scratch-path cmd_arg "-o" cmd_arg e @ en @ scratch-path cmd_arg "--no-cache" cmd_arg
        f @ fn @ args "L2_LOOP_WORDS" "0" cmd_env run
        code if 2000 build-failed ret end
        e @ en @ scratch-path run-exe
    end
end

#sc-check [*, count, seed, flags, flags_len, shard | shards] -> [*]
# test_stack_cache.py's check for the programs i < count with i % shards
# = shard: each built without the cache (--no-peephole) and with the
# flags runs alike; the first three that differ are shown.
word sc-check
    with count seed f fn shard shards in
        0
        with failures in
            count @ for
                count @ r@ -
                dup shards @ % shard @ == if
                    with i in
                        seed @ 100003 * i @ + mt_new dup py-use
                        sc-program
                        with t tn in
                            "p" i @ int>s str_cat
                            with nm nmn in
                                nm @ nmn @ ".sl" str_cat t @ tn @ write-scratch 2drop
                                nm @ nmn @ ".sl" str_cat nm @ nmn @ "_plain" str_cat "--no-peephole" sc-build
                                nm @ nmn @ ".sl" str_cat nm @ nmn @ "_cached" str_cat f @ fn @ sc-build
                                with pl pln ca can in
                                    pl @ pln @ ca @ can @ streq not if
                                        failures @ 3 < if
                                            ca @ can @ pl @ pln @
                                            "program " i @ int>s str_cat " (with the cache " str_cat f @ fn @ str_cat
                                            ", then without it, --no-peephole)" str_cat
                                            t @ tn @
                                            _l2t_streq
                                        end
                                        failures @ 1 + failures swap !
                                    end
                                end
                            end
                            t @ tn @ str_free
                        end
                        mt_free
                    end
                else drop end
            end
            failures @ 0 assert=
        end
    end
end

@timeout 300000
test-each "random programs print the same with the cache and without" ( 0 ) ( 1 ) ( 2 ) ( 3 ) ( 4 ) ( 5 )
    let shard in
        "L2_STACK_CACHE_N" 60 env-int "L2_STACK_CACHE_SEED" 2 env-int "L2_STACK_CACHE_FLAGS" "" env-str
        shard 6 sc-check
    end
end

@timeout 300000
test-each "random programs at -O2" ( 0 ) ( 1 ) ( 2 )
    let shard in 30 3 "-O2" shard 3 sc-check end
end
