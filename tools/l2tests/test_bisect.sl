# `l2 bisect` (tools/l2bisect.sl, built by selfhost/l2s) on small
# repositories the tests make: the commit that breaks a command, one that
# makes it slower, a benchmark in L2, commits that do not build, a
# difference that is not there, wrong uses, and an interrupted run.  The
# user's files, index and list of worktrees are as before after each.

import ./tools_support.sl

global g_tool       # the tool (a path), built by before-all
global g_tool_n

before-all
    "selfhost/l2s" root-path exists? not if ret end
    # (it looks for the compiler as from build/)
    "build" mkdir-scratch 2drop "selfhost" mkdir-scratch 2drop "selfhost/l2s" root-path "selfhost/l2s" symlink
    "build/l2bisect" scratch-path str_copy g_tool_n! g_tool!
    root "selfhost/l2s" root-path _sup_command "tools/l2bisect.sl" root-path cmd_arg "--no-cache" cmd_arg
    "-o" cmd_arg g_tool @ g_tool_n @ cmd_arg 300000 cmd_timeout run
    code if "building tools/l2bisect.sl failed:\n" err str_cat eputs end
end

const GIT "export HOME=$PWD GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t; "

# A repository repo/ of 12 commits, "change 1" to "change 12", tagged c1 to
# c12: the shell's line makes each one's files, i being its number.  Then
# the user has a file changed, one staged and one git does not know.
[*, step:ptr | step_len:int] -> [*]
word repo
    let s sn in
        GIT "mkdir repo; cd repo; git init -q -b main .; for i in 1 2 3 4 5 6 7 8 9 10 11 12; do echo $i > number; " str_cat
        s sn str_cat "; git add -A; git commit -qm \"change $i\"; git tag c$i; done; echo mine > number; echo staged > staged; git add staged; echo new > new; git status --porcelain > ../before" str_cat
        sh-ok
    end
end

# l2 bisect run in the repository; what it left there is looked at.
[*, args:ptr | args_len:int] -> [*]
word bisect
    let a n in
        "selfhost/l2s" root-path "the compiler the tool is built by" require
        GIT "cd repo; T='" str_cat g_tool @ g_tool_n @ str_cat "'; \"$T\" " str_cat a n str_cat sh
        code out err
        let c oa on ea en in
            GIT "cd repo; git status --porcelain | diff ../before - && cat number && git worktree list | wc -l && { ls ../.cache/l2/bisect 2>/dev/null; true; }" str_cat sh-ok
            out "mine\n1\n" assert-str=
            c oa on ea en g_err_n! g_err! g_out_n! g_out! g_code!
        end
    end
end
global g_out global g_out_n global g_err global g_err_n global g_code

[*, text:ptr | len:int] -> [*]
word says g_out @ g_out_n @ g_err @ g_err_n @ str_cat 2swap assert-contains end

[*, text:ptr | len:int] -> [*]
word says-not g_out @ g_out_n @ g_err @ g_err_n @ str_cat 2swap assert-not-contains end

@timeout 300000
test "the commit that breaks a command, past one that does not build"
    "[ $i -ge 9 ] && r=1 || r=0; echo \"exit $r\" > check; [ $i = 6 ] && echo false > make || echo true > make" repo
    "--build 'sh make' c1 -- sh check" bisect
    g_code @ 0 assert=
    "is the first bad commit" says "    change 9\n" says "11 commits to look at, about 4 steps" says
    "bad   " says "exit status 1" says "skip  " says "does not build" says "1 commit skipped on the way" says
    # (BAD named, a shell's line, and 125: cannot be told)
    "--no-build c2 c11 -- 'read n < number; [ $n = 6 ] && exit 125; [ $n -lt 8 ]'" bisect
    g_code @ 0 assert= "    change 8\n" says
end

@timeout 300000
test "only skipped commits are left"
    "[ $i -ge 9 ] && r=1 || r=0; [ $i = 8 ] && r=125; [ $i = 7 ] && r=125; echo \"exit $r\" > check" repo
    "--no-build c1 -- sh check" bisect
    g_code @ 1 assert= "is the first bad commit" says-not "skip  " says
end

@timeout 600000
test "the commit that makes a command slower, and none that does"
    "[ $i -ge 5 ] && n=90000 || n=50000; echo \"i=0; while [ \\$i -lt $n ]; do i=\\$((i+1)); done\" > work" repo
    "--time c1 -- sh work" bisect
    g_code @ 0 assert= "    change 5\n" says "slower than GOOD: before it " says
    "--time --pairs 8 --threshold 20 c6 -- sh work" bisect
    g_code @ 1 assert= "BAD is not slower than GOOD by enough to look for" says "--threshold is 20.0 %" says
end

@timeout 600000
test "a benchmark in L2: the word it calls got slower"
    "[ $i -ge 4 ] && n=40 || n=20; printf 'import stdlib.sl\\nword work 0 %s000000 for i in i bxor 7 * end end\\n' $n > lib.sl; printf 'import stdlib.sl\\nimport lib.sl\\nword main work puti cr 0 end\\n' > bench.sl" repo
    "--bench bench.sl c1" bisect
    g_code @ 0 assert= "    change 4\n" says "the same program as at GOOD" says "the same program as at BAD" says
    "--bench bench.sl c5" bisect
    g_code @ 1 assert= "the same program at GOOD and at BAD" says
end

@timeout 300000
test "wrong uses"
    "echo 'exit 0' > check; [ $i -ge 9 ] && echo 'exit 3' > check" repo
    "c1" bisect g_code @ 2 assert= "l2 bisect: " says
    "-- sh check" bisect g_code @ 2 assert=
    "--fast c1 -- sh check" bisect g_code @ 2 assert= "unknown option --fast" says
    "--threshold" bisect g_code @ 2 assert= "--threshold needs a value" says
    "--no-build nothere -- sh check" bisect g_code @ 0 assert!= "nothere" says
    "--no-build c10 -- sh check" bisect g_code @ 1 assert= "GOOD is not good: the command's exit status there is 3" says
    "--no-build c1 c5 -- sh check" bisect g_code @ 1 assert= "BAD is not bad" says
    "--no-build c5 c5 -- sh check" bisect g_code @ 0 assert!=
    "--no-build c1 -- ./nothere" bisect g_code @ 1 assert= "the command is not found" says
end

@timeout 300000
test "Ctrl-C ends the command it runs and takes the worktree away"
    "echo x" repo
    "--no-build c1 -- 'echo $$ > ../../../../../pid; exec sleep 100' & t=$!; for w in $(seq 200); do [ -s ../pid ] && break; sleep 0.05; done; kill -TERM $t; wait $t" bisect
    g_code @ 130 assert= "interrupted" says
    "! kill -0 $(cat pid) 2>/dev/null" sh-ok
end
