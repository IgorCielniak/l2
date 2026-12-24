# nasm in parallel parts, in the compiler under test (support.sl's
# compiler-path): with --backend nasm, an executable's word definitions that
# can move are assembled by concurrent nasm processes and joined with
# ld -r (each label another part uses aliased as __l2_part_NAME).  A large
# program is split by itself; L2_NASM_PARALLEL=force splits one of any
# size, =0 none; --debug assembles the whole file.  The program runs the
# same either way, and the parts' files do not stay.
#
#   selfhost/l2s tools/l2tests/test_nasm_parallel.sl -o build/l2tests/test_nasm_parallel
#   build/l2tests/test_nasm_parallel

import ./tools_support.sl

#needs-nasm [*] -> [*]
# The test is skipped without nasm, ld and nm.
word needs-nasm
    "nasm" have? not if "needs nasm" skip-test end
    "ld" have? not if "needs ld" skip-test end
    "nm" have? not if "needs nm" skip-test end
end

#program [* | words] -> [*]
# Writes p.sl to the scratch directory: WORDS words that are not inlined,
# a loop each, and a main that calls them all and prints the sum.
word program
    with n in
        "import stdlib.sl\n"
        0
        with i in
            while i @ n @ < do
                "word f" str_cat i @ int>s str_cat " dup " str_cat i @ 1 + int>s str_cat
                " * swap " str_cat i @ 3 + int>s str_cat " + bxor 0 while dup 5 < do 1 + end drop end noinline\n" str_cat
                i i @ 1 + !
            end
        end
        "word main 0" str_cat
        0
        with i in
            while i @ n @ < do " " str_cat i @ int>s str_cat " f" str_cat i @ int>s str_cat " +" str_cat i i @ 1 + ! end
        end
        " puti cr 0 end\n" str_cat
        "p.sl" 2swap write-scratch 2drop
    end
end

#build [*, args, args_len, mode | mode_len] -> [*]
# Builds p.sl into x with nasm and the arguments, L2_NASM_PARALLEL set to
# MODE (unset when empty); it must succeed.
word build
    with a an m mn in
        "p.sl --backend nasm --no-cache --temp-dir t -o x " a @ an @ str_cat comp-cmd
        mn @ if "L2_NASM_PARALLEL" m @ mn @ cmd_env else "L2_NASM_PARALLEL" cmd_unset_env end
        run ok
    end
end

#parts? [*] -> [* | flag]
# The executable x has the parts' aliases (nm).
word parts?
    "nm" cmd_new "x" scratch-path cmd_arg run ok
    out "__l2_part_" contains?
end

#leftovers? [*] -> [* | flag]
# A part's file is still in the build directory t.
word leftovers?
    "ls" cmd_new "t" scratch-path cmd_arg run ok
    out ".part" contains?
end

test "forced parts run as the whole file"
    needs-nasm
    12 program
    "" "force" build
    parts? assert-true
    leftovers? assert-false
    "x" exe-out "592\n" assert-str=
    # (--force: the object again, not the parts' one, which is up to date)
    "--force" "0" build
    parts? assert-false
    "x" exe-out "592\n" assert-str=
end

test "a small program is assembled whole"
    needs-nasm
    12 program
    "" "" build
    parts? assert-false
end

test "a large program is split by itself"
    needs-nasm
    # (some 2500 lines of words that move: more than 1500)
    300 program
    "" "" build
    parts? assert-true
    leftovers? assert-false
    "x" exe-out
    "8997904\n" assert-str=
end

test "--debug assembles the whole file"
    needs-nasm
    12 program
    "--debug" "force" build
    parts? assert-false
    "x" exe-out "592\n" assert-str=
end
