# test_packages - the l2 entry point's dependencies (tools/l2.sl): l2 add,
# l2.lock, l2 deps, l2 update, l2 remove, and a build fetching what deps/
# lacks, on git repositories in the scratch directory.

import ./tools_support.sl

#l2 [*, dir, dir_len, args | args_len] -> [*]
# The l2 entry point in DIR (in the scratch directory) with the arguments,
# building with the compiler under test.
word l2
    with d dn a an in
        "l2" root-path cmd_new a @ an @ args
        d @ dn @ scratch-path cmd_cwd "NO_COLOR" "1" cmd_env
        "XDG_CACHE_HOME" ".cache" scratch-path cmd_env "L2_COMPILER" compiler-path cmd_env
        120000 cmd_timeout run
    end
end

#git-repo [*, name, name_len, file, file_len, text | text_len] -> [*]
# A git repository NAME (in the scratch directory) with one file, committed.
word git-repo
    with na nn fa fn ta tn in
        na @ nn @ mkdir-scratch 2drop
        na @ nn @ "/" str_cat fa @ fn @ str_cat ta @ tn @ write-scratch 2drop
        "cd " na @ nn @ str_cat " && git init -q -b main && git add . && git -c user.email=t@t -c user.name=t commit -qm one" str_cat sh-ok
    end
end

#commit [*, repo, repo_len, file, file_len, text | text_len] -> [*]
# The file changed in the repository and committed.
word commit
    with na nn fa fn ta tn in
        na @ nn @ "/" str_cat fa @ fn @ str_cat ta @ tn @ write-scratch 2drop
        "cd " na @ nn @ str_cat " && git -c user.email=t@t -c user.name=t commit -qam more" str_cat sh-ok
    end
end

#app [*] -> [*]
# A project, app, whose main uses mathlib's triple.
word app
    "." "new app" l2 ok
    "app/src/main.sl" "import stdlib.sl\nimport mathlib/math.sl\n\nword main\n    5 triple puti cr\n    0\nend\n" write-scratch 2drop
end

#math [* | k] -> [*, addr | len]
# math.sl with triple as 3 * K +.
word math
    "import stdlib.sl\n\n#triple [* | x] -> [* | y]\nword triple 3 * " rot int>s str_cat " + end\n" str_cat
end

#require-git [*] -> [*]
word require-git "git" have? not if "git is not installed" skip-test end end

test "l2 add, l2.lock and a build"
    require-git
    "mathlib" "math.sl" 0 math git-repo
    app
    "app" "add ../mathlib" l2 ok
    out "added mathlib: import mathlib/FILE.sl" assert-contains
    err "l2: fetching mathlib from ../mathlib" assert-contains
    # (the include path before the first import; the dependency's line)
    "app/project.sl" read-scratch "flags \"-I deps\"\nimport src/main.sl\n" assert-contains
    "app/project.sl" read-scratch "\n# dep mathlib ../mathlib\n" assert-contains
    "app/l2.lock" read-scratch "\nmathlib ../mathlib " assert-contains
    "app/.gitignore" read-scratch "build/\ndeps/\n" assert-str=
    "app/deps/mathlib/math.sl" scratch-path exists? assert-true
    "app" "run" l2 ok
    out "15\n" assert-str=
    "app" "deps" l2 ok
    out "mathlib  " assert-starts-with
    out "  ../mathlib\n" assert-ends-with
end

test "the lock pins a commit, l2 update moves it, a build fetches what deps/ lacks"
    require-git
    "mathlib" "math.sl" 0 math git-repo
    app
    "app" "add ../mathlib" l2 ok
    "mathlib" "math.sl" 1 math commit
    "app" "run" l2 ok out "15\n" assert-str=
    "app" "deps" l2 ok
    "app" "run" l2 ok out "15\n" assert-str=
    "app" "update nope" l2
    code 1 assert= err "l2: no dependency named nope" assert-contains
    "app" "update mathlib" l2 ok
    err "l2: mathlib at " assert-contains
    "app" "run" l2 ok out "16\n" assert-str=
    "rm -rf app/deps" sh-ok
    "app" "run" l2 ok
    err "l2: fetching mathlib" assert-contains
    out "16\n" assert-str=
end

test "a REF, a dependency's own dependencies, l2 remove"
    require-git
    "mathlib" "math.sl" 0 math git-repo
    "cd mathlib && git tag v1" sh-ok
    "mathlib" "math.sl" 2 math commit
    app
    # (a tag; one the repository lacks changes nothing)
    "app" "add ../mathlib --ref nosuch" l2
    code 1 assert= err "l2: mathlib: no 'nosuch' in ../mathlib" assert-contains
    "app/project.sl" read-scratch "# dep" assert-not-contains
    "app/deps/mathlib" scratch-path exists? assert-false
    "app" "add ../mathlib --ref v1" l2 ok
    "app/project.sl" read-scratch "# dep mathlib ../mathlib v1\n" assert-contains
    "app" "run" l2 ok out "15\n" assert-str=
    "app" "add ../mathlib" l2
    code 1 assert= err "l2 add: mathlib is a dependency already" assert-contains
    # (wrap needs mathlib too, the same URL: one clone, at the project's commit)
    "wrap" "wrap.sl" "import stdlib.sl\nimport mathlib/math.sl\nword nine 3 triple end\n" git-repo
    "wrap/project.sl" "flags \"-I deps\"\n# dep mathlib ../mathlib\n" write-scratch 2drop
    "cd wrap && git add project.sl && git -c user.email=t@t -c user.name=t commit -qm deps" sh-ok
    "app" "add ../wrap" l2 ok
    "app/l2.lock" read-scratch "\nwrap ../wrap " assert-contains
    "app" "remove mathlib" l2 ok
    out "removed mathlib" assert-contains
    # (wrap still needs it)
    "app/l2.lock" read-scratch "\nmathlib ../mathlib " assert-contains
    "app/deps/mathlib" scratch-path exists? assert-true
    "app" "remove wrap" l2 ok
    "app/l2.lock" read-scratch "mathlib" assert-not-contains
    "app/deps/mathlib" scratch-path exists? assert-false
    "app/deps/wrap" scratch-path exists? assert-false
    "app" "remove nope" l2
    code 1 assert= err "l2 remove: no dependency named nope" assert-contains
end

test "usage"
    require-git
    app
    "app" "add" l2 code 1 assert= err "usage: l2 add URL [NAME] [--ref REF]" assert-contains
    "app" "remove" l2 code 1 assert= err "usage: l2 remove NAME" assert-contains
    "app" "deps x" l2 code 1 assert= err "usage: l2 deps" assert-contains
    "." "deps" l2 code 1 assert= err "no project.sl" assert-contains
end
