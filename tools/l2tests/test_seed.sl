# l2s's seed, the compiler a checkout is built from (tools/bootstrap_l2s.sh),
# in both of its forms:
#
# * selfhost/seed/l2s, the executable, builds selfhost/l2s.sl to its fixed
#   point (each stage building the next until two are the same), and that
#   fixed point is selfhost/l2s, the one the build made;
# * selfhost/seed/l2s.asm, its assembly, assembled by nasm and linked by ld
#   as tools/refresh_seed.sh documents (nasm -O1: conditional jumps in
#   their long form, as nasm's jump-size passes take some twenty minutes
#   on the whole file), is the same compiler: it builds selfhost/l2s.sl
#   byte for byte as the executable does, and reaches the same fixed
#   point.
#
# A failure here means the seed no longer builds the current l2s.sl (it
# uses syntax or a word the seed lacks: tools/refresh_seed.sh makes a new
# seed), or that selfhost/l2s is not what the seed builds (./build.sh
# builds it again).  Each test bootstraps in its scratch directory.
#
#   selfhost/l2s tools/l2tests/test_seed.sl -o build/l2tests/test_seed
#   build/l2tests/test_seed

import ./support.sl

#ok [*] -> [*]
# Ends the test, with the last run's output, unless it exited with 0.
word ok
    code 0 == if ret end
    "exit " code int>s str_cat ":\n" str_cat out str_cat err str_cat fail-test
end

#bootstrap [*, seed, seed_len, out | out_len] -> [*]
# tools/bootstrap_l2s.sh from the seed into OUT (its stages in the scratch
# directory, kept): the test fails when it does.
word bootstrap
    with sa sn oa on in
        "bash" cmd_new "tools/bootstrap_l2s.sh" root-path cmd_arg "--seed" cmd_arg sa @ sn @ cmd_arg
        "-o" cmd_arg oa @ on @ cmd_arg "--stages" cmd_arg oa @ on @ ".stages" str_cat cmd_arg
        root cmd_cwd 900000 cmd_timeout run ok
    end
end

#same-file [*, a, a_len, b, b_len, what | what_len] -> [*]
# The two files are byte for byte the same (cmp), else the test fails
# saying what they are.
word same-file
    with aa an ba bn wa wn in
        "cmp" cmd_new aa @ an @ cmd_arg ba @ bn @ cmd_arg run
        code 0 != if wa @ wn @ ":\n" str_cat out str_cat err str_cat fail-test end
    end
end

#need-seed [*] -> [*]
# Fails without the seed's executable or assembly (both are committed).
word need-seed
    "selfhost/seed/l2s" root-path is_file? not if "selfhost/seed/l2s is missing" fail-test end
    "selfhost/seed/l2s.asm" root-path is_file? not if "selfhost/seed/l2s.asm is missing" fail-test end
end

@timeout 900000
test "the seed builds l2s to its fixed point, selfhost/l2s"
    need-seed
    "selfhost/l2s" root-path "the build's l2s (./build.sh)" require
    "selfhost/seed/l2s" root-path "l2s" scratch-path bootstrap
    "l2s" scratch-path "selfhost/l2s" root-path
    "the seed's fixed point is not selfhost/l2s (./build.sh builds it again)" same-file
end

@timeout 900000
test "the seed's assembly, assembled by nasm and linked by ld, is the same compiler"
    need-seed
    "nasm" have? not if "needs nasm" skip-test end
    "ld" have? not if "needs ld" skip-test end
    "selfhost/l2s" root-path "the build's l2s (./build.sh)" require
    "nasm" cmd_new "-O1" cmd_arg "-f" cmd_arg "elf64" cmd_arg
    "--before" cmd_arg "%use smartalign" cmd_arg "--before" cmd_arg "alignmode p6" cmd_arg
    "-o" cmd_arg "seed.o" scratch-path cmd_arg "selfhost/seed/l2s.asm" root-path cmd_arg
    900000 cmd_timeout run ok
    "ld" cmd_new "-z" cmd_arg "noexecstack" cmd_arg "-o" cmd_arg "seed" scratch-path cmd_arg
    "seed.o" scratch-path cmd_arg run ok
    # (its build of l2s.sl is the executable's, byte for byte)
    "seed" scratch-path cmd_new "selfhost/l2s.sl" cmd_arg "-O3" cmd_arg "--no-cache" cmd_arg
    "--temp-dir" cmd_arg "tmp-asm" scratch-path cmd_arg "-o" cmd_arg "stage1-asm" scratch-path cmd_arg
    root cmd_cwd "L2_ROOT" root cmd_env 900000 cmd_timeout run ok
    "selfhost/seed/l2s" root-path cmd_new "selfhost/l2s.sl" cmd_arg "-O3" cmd_arg "--no-cache" cmd_arg
    "--temp-dir" cmd_arg "tmp-bin" scratch-path cmd_arg "-o" cmd_arg "stage1-bin" scratch-path cmd_arg
    root cmd_cwd 900000 cmd_timeout run ok
    "stage1-asm" scratch-path "stage1-bin" scratch-path
    "the seed's assembly and executable build l2s.sl differently" same-file
    # (and from it, the same fixed point)
    "seed" scratch-path "l2s" scratch-path bootstrap
    "l2s" scratch-path "selfhost/l2s" root-path
    "the fixed point from the seed's assembly is not selfhost/l2s" same-file
end
