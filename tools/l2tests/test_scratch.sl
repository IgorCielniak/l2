# test_scratch - the scratch directories of the suites themselves: runs at the
# same time in one tree, also in containers (where both have the same pids),
# leave each other's files, and those of a run that was killed are removed

import ./support.sl

# (a suite of one test.  The run named "slow" waits until told that the other is
# over, and then looks for the file it wrote before)
const SUITE "
import ./support.sl
test \"keeps its files\"
    \"mine\" \"here\" write-scratch 2drop
    \"WHO\" getenv not if 2drop \"\" end let who:str in
        who \"-pid\" str_cat root-path getppid as int int>s file_write ignore
        who \"slow\" streq if
            begin \"over\" root-path exists? if break end 20 sleep_ms again
        end
    end
    \"mine\" read-scratch \"here\" assert-str=
end
"

# Runs the shell script in the tree; $C is the compiler.
[*, script:ptr | script_len:int] -> [*]
word in-tree
    let s sn in
        "sh" cmd_new "-c" cmd_arg s sn cmd_arg "C" compiler-path cmd_env "WHO" "" cmd_env
        "tree" scratch-path cmd_cwd 100000 cmd_timeout run
    end
end

# A tree with that suite, run.sh and support.sl; the suite built.
[*] -> [*]
word tree
    "tree/tools/l2tests" scratch-path mkdir_p ignore
    "tree/tools/l2tests/test_one.sl" SUITE write-scratch 2drop
    "sh" cmd_new "-c" cmd_arg "cp tools/l2tests/run.sh tools/l2tests/support.sl \"$0\"" cmd_arg "tree/tools/l2tests" scratch-path cmd_arg run
    code 0 assert=
    "L2C=\"$C\" bash tools/l2tests/run.sh --build-only tools/l2tests/test_one.sl" in-tree
    code 0 assert=
end

# The scratch directories there are, by name.
[*] -> [*, names:ptr | names_len:int]
word left "ls build/l2tests/scratch" in-tree out end

test "two runs with the same pid, each in a container of its own, keep their files"
    "unshare" have? not if "needs unshare" skip-test end
    "unshare" cmd_new "-Urpf --mount-proc true" args run
    code 0 != if "no namespaces for this user" skip-test end
    tree
    "box='unshare -Urpf --mount-proc'
WHO=slow $box build/l2tests/test_one > slow.out 2>&1 & slow=$!
n=0; until [ -s slow-pid ] || [ $n = 600 ]; do sleep 0.05; n=$((n+1)); done
WHO=quick $box build/l2tests/test_one > quick.out 2>&1; echo quick $?
: > over; wait $slow; echo slow $?
cat slow-pid; echo; cat quick-pid; echo; grep -h passed slow.out quick.out | cut -d' ' -f1,2" in-tree
    out "quick 0\nslow 0\n1\n1\n1 passed\n1 passed\n" assert-str=
    left "" assert-str=
end

test "a run goes on while another builds the same suite"
    tree
    "WHO=slow build/l2tests/test_one > slow.out 2>&1 & slow=$!
n=0; until [ -s slow-pid ] || [ $n = 600 ]; do sleep 0.05; n=$((n+1)); done
L2C=\"$C\" WHO=quick bash tools/l2tests/run.sh tools/l2tests/test_one.sl > quick.out 2>&1; echo quick $?
: > over; wait $slow; echo slow $?; ls build/l2tests" in-tree
    out "quick 0\nslow 0\nscratch\ntest_one\ntest_one.build.log\n" assert-str=
    left "" assert-str=
end

test "what a killed run left is removed by the next, not what one still uses"
    tree
    "WHO=slow build/l2tests/test_one > slow.out 2>&1 & slow=$!
n=0; until [ -s slow-pid ] || [ $n = 600 ]; do sleep 0.05; n=$((n+1)); done
WHO=quick build/l2tests/test_one > /dev/null; ls build/l2tests/scratch | wc -l
kill -9 $slow; wait $slow; ls build/l2tests/scratch | wc -l
n=0; while [ -n \"$(ls build/l2tests/scratch)\" ] && [ $n -lt 600 ]; do WHO=quick build/l2tests/test_one > /dev/null; n=$((n+1)); done" in-tree
    out "1\n1\n" assert-str=
    left "" assert-str=
end

test "directories without a lock go when they are a day old"
    tree
    "mkdir -p build/l2tests/scratch && cd build/l2tests/scratch && mkdir -p 123/7 124/7 125-new 126-old && touch -d '2 days ago' 124 126-old; cd ../../..; build/l2tests/test_one > /dev/null; echo $?" in-tree
    out "0\n" assert-str=
    left "123\n125-new\n" assert-str=
end
