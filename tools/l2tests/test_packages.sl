# test_packages - the l2 entry point's dependencies (tools/l2/packages.sl, tools/l2/audit.sl): l2 add,
# l2.lock, l2 deps, l2 update, l2 remove, l2 audit, and a build fetching what deps/
# lacks, on git repositories in the scratch directory.

import ./tools_support.sl
import sandbox.sl

# The l2 entry point in DIR (in the scratch directory) with the arguments,
# building with the compiler under test.
[*, dir:ptr, dir_len:int, args:ptr | args_len:int] -> [*]
word l2
    let d dn a an in
        "l2" root-path cmd_new a an args
        d dn scratch-path cmd_cwd "NO_COLOR" "1" cmd_env
        "XDG_CACHE_HOME" ".cache" scratch-path cmd_env "L2_COMPILER" compiler-path cmd_env
        120000 cmd_timeout run
    end
end

# A git repository NAME (in the scratch directory) with one file, committed.
[*, name:ptr, name_len:int, file:ptr, file_len:int, text:ptr | text_len:int] -> [*]
word git-repo
    let na nn fa fn ta tn in
        na nn mkdir-scratch 2drop
        na nn "/" str_cat fa fn str_cat ta tn write-scratch 2drop
        "cd " na nn str_cat " && git init -q -b main && git add . && git -c user.email=t@t -c user.name=t commit -qm one" str_cat sh-ok
    end
end

# The file changed in the repository and committed.
[*, repo:ptr, repo_len:int, file:ptr, file_len:int, text:ptr | text_len:int] -> [*]
word commit
    let na nn fa fn ta tn in
        na nn "/" str_cat fa fn str_cat ta tn write-scratch 2drop
        "cd " na nn str_cat " && git -c user.email=t@t -c user.name=t commit -qam more" str_cat sh-ok
    end
end

# A project, app, whose main uses mathlib's triple.
[*] -> [*]
word app
    "." "new app" l2 ok
    "app/src/main.sl" "import stdlib.sl\nimport mathlib/math.sl\n\nword main\n    5 triple puti cr\n    0\nend\n" write-scratch 2drop
end

# math.sl with triple as 3 * K +.
[* | k:int] -> [*, addr:ptr | len:int]
word math
    "import stdlib.sl\n\n[* | any] -> [* | y:any]\nword triple 3 * " rot int>s str_cat " + end\n" str_cat
end

[*] -> [*]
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

# (root reads what has no permission to be read)
test "a project's file that cannot be read is not written over"
    require-git
    syscall.geteuid 0 == if "root can read every file" skip-test end
    "mathlib" "math.sl" 0 math git-repo
    app
    "chmod 200 app/.gitignore" sh-ok
    "app" "add ../mathlib" l2 ok
    "chmod 644 app/.gitignore" sh-ok
    "app/.gitignore" read-scratch "build/\n" assert-str=
    "app/l2.lock" read-scratch let lock:str in
        "chmod 200 app/l2.lock" sh-ok
        "app" "remove mathlib" l2
        code 1 assert=
        err "l2: cannot read " assert-contains
        "chmod 644 app/l2.lock" sh-ok
        "app/l2.lock" read-scratch lock assert-str=
    end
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

# The compiler cannot be locked in on every machine (namespaces may be off).
[*] -> [*]
word require-sandbox sandbox_works? -rot str_free not if "no sandbox here" skip-test end end

test "l2 audit tells what a dependency reaches, and by which words"
    require-git require-sandbox
    "net" "net.sl" "import stdlib.sl
import fs.sl
import nob.sl
extern double cos(double x)

[* | n:int] -> [* | twice:int]
word twice 2 * end

[* | path:str] -> [* | size:int]
word look file_size ignore end

[*] -> [*]
word start \"true\" sh drop end

[*, a:int | nr:int] -> [* | int]
word raw syscall1 end

[*] -> [* | word_:ptr]
word later &start end

[*] -> [*]
word note \"note.txt\" \"x\" ct-file-write drop end
compile-only

compile-time note
" git-repo
    app
    "app" "add ../net" l2 ok
    "app/src/main.sl" "import stdlib.sl\nimport net/net.sl\n\nword main\n    5 twice puti cr\n    0\nend\n" write-scratch 2drop
    "app" "audit" l2 ok
    out "  1 file, " assert-contains
    out "    files           look: file_size > " assert-contains
    out "    programs        start: sh > run_shell > ... > execve  (net.sl:13)\n" assert-contains
    # (an address taken counts as a call)
    out "                    later: start > sh > ... > execve  (net.sl:19)\n" assert-contains
    out "    C               cos  (net.sl:4)\n" assert-contains
    out "    unknown         raw: a system call whose number is not written there  (net.sl:16)\n" assert-contains
    out "network" assert-not-contains out "twice" assert-not-contains
    out "  while the program is compiled:\n    changes files   note: ct-file-write  (net.sl:22)\n    runs            net.sl:25: compile-time note\n" assert-contains
    # (what ran while it was looked at could not write)
    "app/note.txt" scratch-path exists? assert-false
    "app" "audit --all net" l2 ok
    out "start: sh > run_shell > cmd_run > cmd_spawn > " assert-contains
    "app" "audit nope" l2
    code 1 assert= err "l2: no dependency named nope" assert-contains
end

test "a dependency that stays in the program"
    require-git require-sandbox
    "mathlib" "math.sl" 0 math git-repo
    app
    "app" "add ../mathlib" l2 ok
    "app" "audit" l2 ok
    out "  1 file, 1 definition\n    reaches nothing outside of the program\n" assert-ends-with
end

test "l2 audit in a project without dependencies"
    app
    "app" "audit" l2 ok out "the project has no dependencies\n" assert-str=
    "app" "audit --update" l2 ok out "the project has no dependencies\n" assert-str=
    "app" "audit nope" l2
    code 1 assert= err "l2: no dependency named nope" assert-contains
end

test "l2 update tells first what the program loses, and what is new"
    require-git require-sandbox
    "lib" "lib.sl" "import stdlib.sl\n\n[* | n:int] -> [* | n:int]\nword one 1 + end\n\n[* | n:int] -> [* | n:int]\nword two 2 + end\n\n[*] -> [*]\nword other end\n" git-repo
    app
    "app" "add ../lib" l2 ok
    "app/src/main.sl" "import stdlib.sl\nimport lib/lib.sl\n\nword main\n    5 one two puti cr\n    0\nend\n" write-scratch 2drop
    "app" "audit --update" l2 ok out "nothing newer\n" assert-str=
    "lib" "lib.sl" "import stdlib.sl\nimport nob.sl\nflags \"-O2\"\n\n[*, n:int | by:int] -> [* | n:int]\nword two + end\n\n[*] -> [*]\nword shell \"true\" sh drop end\n" commit
    "app" "audit --update" l2
    code 1 assert=
    out "    one is gone; main uses it (main.sl:4)\n" assert-contains
    out "    two was [* | n:int] -> [* | n:int] and is [*, n:int | by:int] -> [* | n:int]; main uses it (main.sl:4)\n" assert-contains
    out "    it now reaches programs: shell > sh > run_shell > ... > execve (lib.sl:9)\n" assert-contains
    out "    while compiling it now runs lib.sl:3: flags \"-O2\"\n" assert-contains
    out "other" assert-not-contains
    "app" "update" l2
    code 1 assert=
    out "    one is gone" assert-contains
    err "l2 update: nothing is changed; l2 update --anyway moves them" assert-contains
    "app" "run" l2 ok out "8\n" assert-str=
    "app" "update --anyway" l2 ok
    err "l2: lib at " assert-contains
    "app" "run" l2 code 0 == assert-false
end

test "an update that needs another dependency"
    require-git require-sandbox
    "mathlib" "math.sl" 0 math git-repo
    "wrap" "wrap.sl" "import stdlib.sl\n\n[*] -> [* | int]\nword nine 9 end\n" git-repo
    app
    "app" "add ../wrap" l2 ok
    "app/src/main.sl" "import stdlib.sl\nimport wrap/wrap.sl\n\nword main\n    nine puti cr\n    0\nend\n" write-scratch 2drop
    "wrap/project.sl" "flags \"-I deps\"\n# dep mathlib ../mathlib\n" write-scratch 2drop
    "cd wrap && git add project.sl" sh-ok
    "wrap" "wrap.sl" "import stdlib.sl\nimport mathlib/math.sl\n\n[*] -> [* | int]\nword nine 3 triple end\n" commit
    "app" "update" l2 ok
    out "mathlib  " assert-contains out " (new: another one needs it)\n" assert-contains
    "app" "run" l2 ok out "9\n" assert-str=
end

test "usage"
    require-git
    app
    "app" "add" l2 code 1 assert= err "usage: l2 add URL [NAME] [--ref REF]" assert-contains
    "app" "remove" l2 code 1 assert= err "usage: l2 remove NAME" assert-contains
    "app" "deps x" l2 code 1 assert= err "usage: l2 deps" assert-contains
    "." "deps" l2 code 1 assert= err "no project.sl" assert-contains
end
