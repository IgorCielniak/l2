# tools/asm_same.sl (build/asm_same), built by the compiler under test, on
# trees made in the test's scratch directory (their selfhost/l2s and
# stdlib/ links to the root's; the root's selfhost/l2s builds the
# programs): trees of the same sources are the same, a change of layout and
# comments too, a change of the code differs (with where), a program
# failing on both sides alike is the same and one failing on one side
# only differs, the options of a program's .meta.json are used, a program
# holding its source's absolute path is the same in trees at other paths
# (in the copies of them the tool builds in) and differs with --in-place,
# --debug's absolute file names are no difference, two compilers on one
# tree, --messages, and --list's default set.  Skipped when selfhost/l2s is not built.
#
#   tools/l2tests/run.sh tools/l2tests/test_asm_same.sl

import ./tools_support.sl

# tools/asm_same.sl built by the compiler under test in the scratch
# directory (once for each test); skipped without selfhost/l2s.
[*] -> [*, addr:ptr | len:int]
word tool
    "selfhost/l2s" root-path "the trees' compiler (tools/scripts/build_l2_lib.sh)" require
    "asm_same" scratch-path
    let p pn in
        p pn exists? not if
            l2s "tools/asm_same.sl" root-path cmd_arg "--no-cache" cmd_arg
            "--temp-dir" cmd_arg "tool-build" scratch-path cmd_arg "-o" cmd_arg p pn cmd_arg
            300000 cmd_timeout run
            code 0 != if "building tools/asm_same.sl failed:\n" report str_cat fail-test end
        end
        p pn
    end
end

# Makes the tree NAME in the scratch directory: selfhost/l2s and stdlib/
# links to the root's.
[*, name:ptr | name_len:int] -> [*]
word tree
    let na nn in
        na nn "/selfhost" str_cat mkdir-scratch 2drop
        "selfhost/l2s" root-path na nn "/selfhost/l2s" str_cat symlink
        "stdlib" root-path na nn "/stdlib" str_cat symlink
    end
end

# Writes TREE/FILE in the scratch directory, its directory made.
[*, tree:ptr, tree_len:int, file:ptr, file_len:int, text:ptr | text_len:int] -> [*]
word put
    let ta tn fa fn xa xn in
        ta tn "/" str_cat fa fn str_cat
        let pa pn in
            pa pn scratch-path path_dir mkdir_p ignore
            pa pn xa xn write-scratch 2drop
        end
    end
end

# Runs the tool in the scratch directory with the arguments (split at
# spaces), its temporary directories there too (TMPDIR: the ones it keeps
# go with it): code, out and err give what it did.
[*, args:ptr | args_len:int] -> [*]
word asm-same
    let a an in
        tool cmd_new scratch cmd_cwd "TMPDIR" scratch cmd_env a an args 600000 cmd_timeout run
    end
end

[*] -> [*, addr:ptr | len:int]
word program "import stdlib.sl\n\nword show 7 puti cr end\n\nword main show 0 end\n" end

# A file without main.
[*] -> [*, addr:ptr | len:int]
word library "import stdlib.sl\n\nword twice dup + end\nword thrice dup dup + + end\n" end

# Trees a and b, each with p.sl (program) and lib.sl (library).
[*] -> [*]
word trees
    "a" tree "b" tree
    "a" "p.sl" program put "b" "p.sl" program put
    "a" "lib.sl" library put "b" "lib.sl" library put
end

test "trees of the same sources are the same"
    trees
    "--old a --new b -v p.sl lib.sl" asm-same
    code 0 assert=
    out "same lib.sl (as a library" assert-contains
    out "same p.sl (with --no-dce)" assert-contains
    out "2 same, 0 differ, 0 skipped in " assert-contains
    out "DIFF" assert-not-contains
end

test "a change of layout and comments is the same"
    trees
    "b" "p.sl" "import stdlib.sl\n# shows seven\nword show\n    7 puti   cr   # the number\nend\n\n\nword main\n    show\n    0\nend\n" put
    "--old a --new b p.sl lib.sl" asm-same
    code 0 assert=
    out "2 same, 0 differ" assert-contains
end

test "--messages: the same assembly with other warnings differs"
    trees
    "b" "p.sl" "import stdlib.sl\n\n[*] -> [*]\nword show\n    7 #: [* | a:ptr]\n    puti cr\nend\n\nword main show 0 end\n" put
    "--old a --new b p.sl" asm-same
    code 0 assert=
    "--old a --new b --messages p.sl" asm-same
    code 1 assert=
    out "DIFF p.sl: the same assembly, different messages" assert-contains
    out "+ warning[warning-stack-checkpoint]: 'a' is an int here, not a ptr" assert-contains
end

test "--code: other comments and spacing in :asm bodies are no difference"
    "a" tree "b" tree
    "a" "p.sl" "import stdlib.sl\n:asm f {\n    ; takes n; \"leaves\" n+1\n    mov   rax,[r12]\n\n    add rax , 1  ; one's more\n    mov [ r12+0 ], rax\n} ;\nword main 6 f puti cr 0 end\n" put
    "b" "p.sl" "import stdlib.sl\n:asm f {\n    mov rax, [r12]\n    add rax, 1\n    mov [r12 + 0], rax\n} ;\nword main 6 f puti cr 0 end\n" put
    "--old a --new b p.sl" asm-same
    code 1 assert=
    "--old a --new b --code p.sl" asm-same
    code 0 assert=
    out "1 same, 0 differ" assert-contains
    # (an instruction, and the text between quotes)
    "b" "p.sl" "import stdlib.sl\n:asm f {\n    mov rax, [r12]\n    add rax, 2\n    mov [r12 + 0], rax\n} ;\nword main 6 f puti cr 0 end\n" put
    "--old a --new b --code p.sl" asm-same
    code 1 assert=
    out "    - add rax,1" assert-contains
    out "    + add rax,2" assert-contains
    "a" "q.sl" "import stdlib.sl\n:asm g {\n    mov eax, 'a ;b'\n} ;\nword main g 0 end\n" put
    "b" "q.sl" "import stdlib.sl\n:asm g {\n    mov eax, 'a ;c'\n} ;\nword main g 0 end\n" put
    "--old a --new b --code q.sl" asm-same
    code 1 assert=
end

test "--labels: a block's labels by their order, not their names"
    "a" tree "b" tree
    "a" "p.sl" "import stdlib.sl\nword f let n in n 0 > if n 5 < else 0 end end end\nword main 6 f puti cr 0 end\n" put
    "b" "p.sl" "import stdlib.sl\nimport lang/short_circuit.sl\nword f let n in n 0 > and-if n 5 < end end end\nword main 6 f puti cr 0 end\n" put
    "--old a --new b --dce p.sl" asm-same
    code 1 assert=
    "--old a --new b --dce --labels p.sl" asm-same
    code 0 assert=
    out "1 same, 0 differ" assert-contains
    # (a jump to another place)
    "b" "p.sl" "import stdlib.sl\nimport lang/short_circuit.sl\nword f let n in n 0 > or-if n 5 < end end end\nword main 6 f puti cr 0 end\n" put
    "--old a --new b --dce --labels p.sl" asm-same
    code 1 assert=
end

test "a change of the code differs, with where"
    trees
    "b" "p.sl" "import stdlib.sl\n\nword show 8 puti cr end\n\nword main show 0 end\n" put
    "a" "q.sl" program put
    "--old a --new b p.sl lib.sl q.sl" asm-same
    code 1 assert=
    out "DIFF p.sl\n    @@ line " assert-contains
    out "\n    - [^\n]*\\b7\\b" assert-match
    out "\n    \\+ [^\n]*\\b8\\b" assert-match
    out "DIFF q.sl: not in the new tree" assert-contains
    out "1 same, 2 differ, 0 skipped" assert-contains
    out "the programs that differ are kept in " assert-contains
end

test "a program that fails on both sides alike is the same"
    trees
    "a" "f.sl" "import stdlib.sl\nword main nosuchword 0 end\n" put
    "b" "f.sl" "import stdlib.sl\nword main nosuchword 0 end\n" put
    "--old a --new b -v f.sl" asm-same
    code 0 assert=
    out "same f.sl (fails on both sides alike: exit 1)" assert-contains
    out "(1 failing on both sides alike)" assert-contains
end

test "a program that fails on one side only differs"
    trees
    "b" "p.sl" "import stdlib.sl\nword show nosuchword end\nword main show 0 end\n" put
    "--old a --new b p.sl" asm-same
    code 1 assert=
    out "DIFF p.sl: fails only on the new side (exit 1)" assert-contains
    out "\n    new: error[" assert-contains
    out "<root>/p.sl" assert-contains
end

test "the options of a program's .meta.json"
    trees
    "import stdlib.sl\nifdef FLAG\nword v 1 end\nelsedef\nword v 2 end\nendif\nword main v puti cr 0 end\n"
    let sa sn in "a" "tests/m.sl" sa sn put "b" "tests/m.sl" sa sn put end
    "a" "tests/m.meta.json" "{\"compile_args\": [\"-D\", \"FLAG\", \"--check\"]}\n" put
    "--old a --new b tests/m.sl" asm-same
    code 1 assert=
    out "DIFF tests/m.sl" assert-contains
    "b" "tests/m.meta.json" "{\"compile_args\": [\"-D\", \"FLAG\"]}\n" put
    "--old a --new b tests/m.sl" asm-same
    code 0 assert=
    out "1 same, 0 differ" assert-contains
end

test "a program holding its source's path, in trees at paths of other lengths"
    "a" tree "tree-b" tree
    "import stdlib.sl\nimport test.sl\n\ntest \"one\"\n    1 1 assert=\nend\n"
    let sa sn in "a" "t.sl" sa sn put "tree-b" "t.sl" sa sn put end
    "--old a --new tree-b t.sl" asm-same
    code 0 assert=
    out "1 same, 0 differ" assert-contains
    # (in the trees themselves the path's length is another operand)
    "--old a --new tree-b --in-place t.sl" asm-same
    code 1 assert=
    out "DIFF t.sl\n" assert-contains
end

test "--debug's absolute file names are no difference"
    trees
    # (in the trees, whose paths differ in a byte: the paths in the
    # assembly are normalized, %line's and .debug_line's db bytes)
    "--old a --new b --in-place --flags=--debug p.sl" asm-same
    code 0 assert=
    out "1 same, 0 differ" assert-contains
end

test "two compilers on one tree"
    "a" tree "a" "p.sl" program put
    "cc2" scratch-path "selfhost/l2s" root-path 2swap copy_file ignore
    "cc2" scratch-path 493 chmod ignore
    "--old a/selfhost/l2s --new cc2 --tree a -v p.sl" asm-same
    code 0 assert=
    out "same p.sl (with --no-dce)" assert-contains
    "cc3" "#!/bin/sh\nexec " "selfhost/l2s" root-path str_cat " \"$@\" -O0\n" str_cat write-scratch 493 chmod ignore
    "--old a/selfhost/l2s --new cc3 --tree a p.sl" asm-same
    code 1 assert=
    out "DIFF p.sl\n" assert-contains
end

test "--list: the default set"
    "a" tree
    "a" "tests/t.sl" program put
    "a" "tests/t.meta.json" "{\"compile_args\": [\"-D\", \"FLAG\", \"--check\", \"-o\", \"x\"]}\n" put
    "a" "tests/import_helpers/h.sl" library put
    "a" "examples/deep/e.sl" program put
    "a" "tools/x.sl" program put
    "a" "notes/n.sl" program put
    "--old a --new a --list" asm-same
    code 0 assert=
    "\n" out str_cat
    let la ln in
        la ln "\ntests/t.sl -D FLAG\n" assert-contains
        la ln "\nexamples/deep/e.sl\n" assert-contains
        la ln "\ntools/x.sl\n" assert-contains
        la ln "\nstdlib/stdlib.sl\n" assert-contains
        la ln "import_helpers" assert-not-contains
        la ln "notes/" assert-not-contains
    end
end
