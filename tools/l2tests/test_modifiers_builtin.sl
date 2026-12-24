# stdlib/modifiers_builtin.sl, the built-in modifiers written with
# ct-modifier-define: with stdlib.sl importing it, every program the
# corpus, the tools and the stdlib have builds to the same assembly, with
# the same messages (build/asm_same --messages), as with the native ones.
# Both trees import it (so both have its definitions, and number their
# labels alike); on the old side the line defining its modifiers is a
# comment, so the one difference is --preview's trace of that line
# (tests/general/flags_preview.sl).  Slow: it builds every program twice.
# Skipped when selfhost/l2s is not built.
#
#   tools/l2tests/run.sh tools/l2tests/test_modifiers_builtin.sl

import ./tools_support.sl

#tool [*] -> [*, addr | len]
# tools/asm_same.sl built by the compiler under test in the scratch
# directory.
word tool
    "asm_same" scratch-path
    let p pn in
        l2s "tools/asm_same.sl" root-path cmd_arg "--no-cache" cmd_arg
        "--temp-dir" cmd_arg "tool-build" scratch-path cmd_arg "-o" cmd_arg p pn cmd_arg
        300000 cmd_timeout run
        code 0 != if "building tools/asm_same.sl failed:\n" report str_cat fail-test end
        p pn
    end
end

#tree-sh [*, script | script_len] -> [*]
# Runs the shell script in the scratch directory (ROOT in it the root):
# a failure fails the test.
word tree-sh
    let s sn in
        "" "sh" _sup_command "-c" cmd_arg s sn cmd_arg scratch cmd_cwd
        "ROOT" root cmd_env 300000 cmd_timeout run
        code 0 != if "the tree's setup failed:\n" report str_cat fail-test end
    end
end

#mb-tree [*, name, name_len, active | ...] -> [*]
# The tree NAME in the scratch directory: the root's sources linked, its
# stdlib copied, with stdlib.sl importing modifiers_builtin.sl first (the
# line running _mbi-defs a comment unless ACTIVE).
word mb-tree
    let n nn act in
        "rm -rf " n nn str_cat " && mkdir -p " str_cat n nn str_cat " && cd " str_cat n nn str_cat
        " && for d in tests examples extra_tests tools libs selfhost docs; do [ -e \"$ROOT/$d\" ] && ln -s \"$ROOT/$d\" $d; done; cp -r \"$ROOT/stdlib\" stdlib"
        str_cat " && sed -i '1i import modifiers_builtin.sl' stdlib/stdlib.sl" str_cat
        act not if " && sed -i 's/^compile-time _mbi-defs$/# ompile-time _mbi-defs/' stdlib/modifiers_builtin.sl" str_cat end
        tree-sh
    end
end

@timeout 900000
test "the corpus builds as with the native modifiers"
    "selfhost/l2s" root-path "the trees' compiler (tools/build_l2_lib.sh)" require
    "old" 0 mb-tree "new" 1 mb-tree
    tool cmd_new scratch cmd_cwd "TMPDIR" scratch cmd_env
    "--old" cmd_arg "old" cmd_arg "--new" cmd_arg "new" cmd_arg
    "--old-cc" cmd_arg "selfhost/l2s" root-path cmd_arg "--new-cc" cmd_arg "selfhost/l2s" root-path cmd_arg
    "--messages" cmd_arg 1800000 cmd_timeout run
    out " 1 differ, " assert-contains
    out "DIFF tests/general/flags_preview.sl: the same assembly, different messages" assert-contains
    out "+ 1. compile-time _mbi-defs @<root>/stdlib/modifiers_builtin.sl" assert-contains
end
