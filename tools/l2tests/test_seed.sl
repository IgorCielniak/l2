# l2s's seed, the compiler a checkout is built from (tools/scripts/bootstrap_l2s.sh),
# in both of its forms:
#
# * selfhost/seed/l2s, the executable, builds selfhost/l2s.sl to its fixed
#   point (each stage building the next until two are the same), and that
#   fixed point is selfhost/l2s, the one the build made;
# * selfhost/seed/l2s.asm, its assembly, assembled by nasm and linked by ld
#   as tools/scripts/refresh_seed.sh documents (nasm -O1: conditional jumps in
#   their long form, as nasm's jump-size passes take some twenty minutes
#   on the whole file), is the same compiler: it builds selfhost/l2s.sl
#   byte for byte as the executable does, and so reaches the same fixed
#   point (its stage 1 is the executable's).
#
# A failure here means the seed no longer builds the current l2s.sl (it
# uses syntax or a word the seed lacks: tools/scripts/refresh_seed.sh makes a new
# seed), or that selfhost/l2s is not what the seed builds (./build.sh
# builds it again).  What the executable builds, stage 1, is built once,
# before the tests: the first goes on from it, the second compares with it.
#
#   selfhost/l2s tools/l2tests/test_seed.sl -o build/l2tests/test_seed
#   build/l2tests/test_seed

import ./support.sl

# Ends the test, with the last run's output, unless it exited with 0.
[*] -> [*]
word ok
    code 0 == if ret end
    "exit " code int>s str_cat ":\n" str_cat out str_cat err str_cat fail-test
end

# tools/scripts/bootstrap_l2s.sh from the seed into OUT (its stages in the scratch
# directory, kept): the test fails when it does.
[*, seed:ptr, seed_len:int, out:ptr | out_len:int] -> [*]
word bootstrap
    let sa sn oa on in
        "bash" cmd_new "tools/scripts/bootstrap_l2s.sh" root-path cmd_arg "--seed" cmd_arg sa sn cmd_arg
        "-o" cmd_arg oa on cmd_arg "--stages" cmd_arg oa on ".stages" str_cat cmd_arg
        root cmd_cwd 900000 cmd_timeout run ok
    end
end

# The two files are byte for byte the same (cmp), else the test fails
# saying what they are.
[*, a:ptr, a_len:int, b:ptr, b_len:int, what:ptr | what_len:int] -> [*]
word same-file
    let aa an ba bn wa wn in
        "cmp" cmd_new aa an cmd_arg ba bn cmd_arg run
        code 0 != if wa wn ":\n" str_cat out str_cat err str_cat fail-test end
    end
end

# Fails without the seed's executable or assembly (both are committed).
[*] -> [*]
word need-seed
    "selfhost/seed/l2s" root-path is_file? not if "selfhost/seed/l2s is missing" fail-test end
    "selfhost/seed/l2s.asm" root-path is_file? not if "selfhost/seed/l2s.asm is missing" fail-test end
end

global g_stage1             # the seed's build of l2s.sl (a path), 0 when there is none
global g_stage1n
global g_stage1_err         # ... and why
global g_stage1_errn

# l2s.sl built by the seed as a stage of the bootstrap is.
[*, seed:ptr, seed_len:int, out:ptr, out_len:int, temp:ptr | temp_len:int] -> [*]
word build-with
    let sa sn oa on ta tn in
        sa sn cmd_new "selfhost/l2s.sl" cmd_arg "-O3" cmd_arg "--no-cache" cmd_arg
        "--temp-dir" cmd_arg ta tn cmd_arg "-o" cmd_arg oa on cmd_arg
        root cmd_cwd "L2_ROOT" root cmd_env 900000 cmd_timeout run
    end
end

# (in the runner: the tests' processes know the path)
before-all
    "selfhost/seed/l2s" root-path is_file? if
        "stage1" scratch-path
        let a n in
            "selfhost/seed/l2s" root-path a n "tmp-stage1" scratch-path build-with
            code 0 == if g_stage1 a ! g_stage1n n !
            else "exit " code int>s str_cat ":\n" str_cat out str_cat err str_cat g_stage1_errn! g_stage1_err! end
        end
    end
end

# The seed's stage 1; the test fails when the seed did not build it.
[*] -> [*, path:ptr | path_len:int]
word stage1
    g_stage1 @ 0 == if "the seed does not build l2s.sl: " g_stage1_err @ g_stage1_errn @ str_cat fail-test end
    g_stage1 @ g_stage1n @
end

@timeout 900000
test "the seed builds l2s to its fixed point, selfhost/l2s"
    need-seed
    "selfhost/l2s" root-path "the build's l2s (./build.sh)" require
    stage1 "l2s" scratch-path bootstrap
    "l2s" scratch-path "selfhost/l2s" root-path
    "the seed's fixed point is not selfhost/l2s (./build.sh builds it again)" same-file
end

@timeout 900000
test "the seed's assembly, assembled by nasm and linked by ld, is the same compiler"
    need-seed
    "nasm" have? not if "needs nasm" skip-test end
    "ld" have? not if "needs ld" skip-test end
    stage1 2drop
    "nasm" cmd_new "-O1" cmd_arg "-f" cmd_arg "elf64" cmd_arg
    "--before" cmd_arg "%use smartalign" cmd_arg "--before" cmd_arg "alignmode p6" cmd_arg
    "-o" cmd_arg "seed.o" scratch-path cmd_arg "selfhost/seed/l2s.asm" root-path cmd_arg
    900000 cmd_timeout run ok
    "ld" cmd_new "-z" cmd_arg "noexecstack" cmd_arg "-o" cmd_arg "seed" scratch-path cmd_arg
    "seed.o" scratch-path cmd_arg run ok
    # (its build of l2s.sl is the executable's, byte for byte)
    "seed" scratch-path "stage1-asm" scratch-path "tmp-asm" scratch-path build-with ok
    "stage1-asm" scratch-path stage1
    "the seed's assembly and executable build l2s.sl differently" same-file
end
