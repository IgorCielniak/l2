# `import name.sl` finding a file next to the importer that has the name
# of a module on the include path (a stdlib module) warns: the local file
# hides the module.  `import ./name.sl` asks for the local file and does
# not warn.  Checked on the compiler under test (support.sl's compiler-path),
# with and without the build cache (its directory in the test's scratch
# directory), the files in the scratch directory.
#
#   selfhost/l2s tools/l2tests/test_import_shadow.sl -o build/l2tests/test_import_shadow
#   build/l2tests/test_import_shadow

import ./tools_support.sl

# Writes strbuf.sl (defining mine, 42) and the programs importing it as
# strbuf.sl (bare.sl) and as ./strbuf.sl (explicit.sl).
[*] -> [*]
word sources
    "strbuf.sl" "word mine 42 end\n" write-scratch 2drop
    "bare.sl" "import stdlib.sl\nimport strbuf.sl\nword main mine puti cr 0 end\n" write-scratch 2drop
    "explicit.sl" "import stdlib.sl\nimport ./strbuf.sl\nword main mine puti cr 0 end\n" write-scratch 2drop
end

# Runs the scratch directory's NAME with --script, the flags and the build
# directory t in the scratch directory, in DIR, with the target's
# settings; it must succeed and print 42.
[*, dir:ptr, dir_len:int, name:ptr, name_len:int, flags:ptr | flags_len:int] -> [*]
word script
    let d dn n nn f fn in
        d dn l2s-in n nn scratch-path cmd_arg "--script" cmd_arg f fn args
        "--temp-dir" cmd_arg "t" scratch-path cmd_arg target-env run ok
        out "42\n" assert-contains
    end
end

# The absolute path as the compiler shows it from DIR: relative to DIR
# when it is inside it, else as it is.
[*, path:ptr, path_len:int, dir:ptr | dir_len:int] -> [*, addr:ptr | len:int]
word shown
    "/" str_cat strip_prefix drop
end

# The warning for bare.sl, its paths as the compiler shows them from DIR
# (the working directory).
[*, dir:ptr | dir_len:int] -> [*, addr:ptr | len:int]
word warning
    let d dn in
        "`import strbuf.sl` finds " "strbuf.sl" scratch-path d dn shown str_cat
        ", next to it, which hides " str_cat
        "stdlib/strbuf.sl" root-path d dn shown str_cat
        "; rename the local file, or write `import ./strbuf.sl`" str_cat
    end
end

# (from the root, whose stdlib/ is the stdlib)
test-each "a local file hiding a stdlib module warns" ( "--no-cache" ) ( "" )
    let f fn in
        sources
        root "bare.sl" f fn script
        err root warning assert-contains
        root "explicit.sl" f fn script
        err "hides" assert-not-contains
    end
end

# The hidden module is looked for in the compiler's own stdlib directory
# too, not only in the working directory's stdlib/ (l2s's shadow-check
# stopped before its own two include directories, and warned only from the
# root).
test "a local file hiding a stdlib module warns from any directory"
    sources
    scratch "bare.sl" "--no-cache" script
    err scratch warning assert-contains
    scratch "explicit.sl" "--no-cache" script
    err "hides" assert-not-contains
end

# A project's build script is a program: `import build.sl` in the files
# beside it and under it is the library, from whichever directory.
test "a build script is not what `import build.sl` finds"
    "tools" mkdir-scratch 2drop
    "build.sl" "import stdlib.sl\nimport build.sl\nword main 1 end\n" write-scratch 2drop
    "gen.sl" "import stdlib.sl\nimport build.sl\nword main &build-cpus drop 42 puti cr 0 end\n" write-scratch 2drop
    "tools/gen.sl" "import stdlib.sl\nimport build.sl\nword main &build-cpus drop 42 puti cr 0 end\n" write-scratch 2drop
    scratch "gen.sl" "--no-cache" script
    err "" assert-str=
    scratch "tools/gen.sl" "--no-cache" script
    err "" assert-str=
    root "gen.sl" "--no-cache" script
    err "" assert-str=
end

test "a program beside the importer is imported by ./, and a library that only speaks of main hides the module"
    "io.sl" "import stdlib.sl\nword forty 40 end\nword main 1 end\n" write-scratch 2drop
    "explicit.sl" "import stdlib.sl\nimport ./io.sl\npriority 1 word main forty 2 + puti cr 0 end\n" write-scratch 2drop
    scratch "explicit.sl" "--no-cache" script
    "strbuf.sl" "import stdlib.sl\n# word main is the importer's\nword text \"word main\" end\nword forty 40 end\n" write-scratch 2drop
    "bare.sl" "import stdlib.sl\nimport strbuf.sl\nword main forty 2 + puti cr 0 end\n" write-scratch 2drop
    scratch "bare.sl" "--no-cache" script
    err scratch warning assert-contains
end

test "another stdlib in the directory: its files mean each other"
    "cp -r " "stdlib" root-path str_cat " stdlib" str_cat sh-ok
    "p.sl" "import stdlib.sl\nimport str.sl\nword main 42 puti cr 0 end\n" write-scratch 2drop
    scratch "p.sl" "--no-cache" script
    err "hides" assert-not-contains
end
