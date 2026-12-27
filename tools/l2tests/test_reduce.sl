# `l2 reduce` (tools/l2reduce.sl, built by selfhost/l2s): each question on a
# program that fails in that way, what a cut program must not do (change
# files, reach other processes), what is said when the program does not
# fail or not each time, the same result with any --jobs, an interrupted run;
# and libs/l2reduce.sl alone, asked about the text only.
#
# Where the system gives a program no view of its own (a container may refuse
# it), the programs run with --unsafe: they do no harm.

import ./tools_support.sl
import fmt.sl
import ../../libs/l2reduce.sl

global g_tool       # the tool (a path), built by before-all
global g_tool_n
global g_free       # "--unsafe " where nothing else goes, else ""
global g_free_n

before-all
    "" g_free_n! g_free!
    "selfhost/l2s" root-path exists? not if ret end
    # (it looks for the compiler as from build/)
    "build" mkdir-scratch 2drop "selfhost" mkdir-scratch 2drop "selfhost/l2s" root-path "selfhost/l2s" symlink
    "stdlib" root-path "stdlib" symlink "libs" root-path "libs" symlink
    "build/l2reduce" scratch-path str_copy g_tool_n! g_tool!
    root "selfhost/l2s" root-path _sup_command "tools/l2reduce.sl" root-path cmd_arg "--no-cache" cmd_arg
    "-o" cmd_arg g_tool @ g_tool_n @ cmd_arg 300000 cmd_timeout run
    code if "building tools/l2reduce.sl failed:\n" err str_cat eputs end
    "any.sl" "import stdlib.sl\nword main 0 end\n" write-scratch 2drop
    g_tool @ g_tool_n @ " any.sl -- true" str_cat sh
    err "--unsafe" contains? if "--unsafe " g_free_n! g_free! end
end

#reduce [*, args:str] -> [*]
# l2 reduce run in the scratch folder; the program there is as before.
word reduce
    let a:str in
        "selfhost/l2s" root-path "the compiler the tool is built by" require
        "cp p.sl before; " g_tool @ g_tool_n @ str_cat " p.sl " str_cat g_free @ g_free_n @ str_cat a str_cat "; r=$?; cmp p.sl before || exit 99; exit $r" str_cat sh
    end
end

#program [* | text:str] -> [*]
word program let t:str in "p.sl" "import stdlib.sl\n" t str_cat write-scratch 2drop end end

#other-words [*] -> [* | s:str]
# Words that have nothing to do with what fails.
word other-words
    "import str.sl
#twice [* | n] -> [* | m]
word twice 2 * end
#lengths [*, a:str, b:str] -> [* | n]
word lengths let a:str b:str in a.len b.len + end end
word table
    5 for i in
        i 2 % 0 == if i twice puti elif i 3 == if \"three\" puts else \"ab\" \"c\" lengths puti end cr
    end
end
"
end

@timeout 300000
test "an error of the compiler: its code and its message stay"
    other-words "word main
    table 4 for i in i 2 > if i zonk puti else \"x\" 5 + puts end end
    12 let n in n 7 > if n unheard puti end end
    0
end
" str_cat program
    "--error emission-unknown-word" reduce
    code 0 assert=
    out "word main\n    zonk\nend\n" assert-str=
    err "unknown word 'zonk'" assert-contains
end

@timeout 300000
test "a crash: the signal and the word stay"
    other-words "#second [* | p] -> [* | x]
word second dup 100 > if 8 + @ else 1000 / @ end end
word main
    table
    10 for i in i 7 == if i second puti end end
    0
end
" str_cat program
    "--crash" reduce
    code 0 assert=
    err "the program ends by SIGSEGV in second" assert-contains
    # (not a crash of main's)
    out "word second" assert-contains
    out "table" assert-not-contains out rd_tokens 13 < assert-true
end

@timeout 300000
test "a hang: it works without an end"
    # (short: each program that still hangs takes its second)
    "#upwards [* | n] -> [* | m]
word upwards let n in while n 0 >= do n 1 + 1000 % n! end n end end
word main \"table\" puts 3 upwards puti 0 end
" program
    "--hangs 1" reduce
    code 0 assert=
    err "the program works without an end in upwards" assert-contains
    # (what may end the loop is still in it)
    out "while" assert-contains out "n!" assert-contains out "table" assert-not-contains
end

@timeout 300000
test "a hang: it waits for ever, which is another reason"
    other-words "#for_ever [*] -> [*]
word for_ever begin syscall.pause drop again end
word main table for_ever 0 end
" str_cat program
    "--hangs 1" reduce
    code 0 assert=
    err "the program waits for ever in for_ever" assert-contains
    out "syscall.pause" assert-contains out "table" assert-not-contains
end

@timeout 300000
test "two builds that differ"
    other-words "word which
ifdef FAST
    \"fast\" puts
elsedef
    \"slow\" puts
endif
end
word main table 3 for i in i puti end which 0 end
" str_cat program
    "--differs -O0 '-O1 -D FAST'" reduce
    code 0 assert=
    err "with -O0 the program ends with status 0, with -O1 -D FAST it prints something else" assert-contains
    out "FAST" assert-contains out "table" assert-not-contains out rd_tokens 20 < assert-true
    # (one that prints something else each time shows nothing)
    "import time.sl\nword main monotonic_ns puti 0 end\n" program
    "--differs -O0 -O1" reduce
    code 1 assert= err "it does not fail so" assert-contains
end

@timeout 300000
test "a command, and what it is given"
    other-words "word main table \"needle\" puts 0 end\n" str_cat program
    "-- grep -q needle p.sl" reduce
    code 0 assert= out rd_tokens 2 < assert-true out "needle" assert-contains
    "-- 'grep -q needle {} && grep -q main {}'" reduce
    code 0 assert= out rd_tokens 4 < assert-true
    # (its input, its arguments, the result in a file)
    "import gvars.sl\nsized_global room 16\nword main 1 argv@ dup strlen puts 0 room 5 syscall.read puti 0 @ end\n" program
    "in" "12345" write-scratch 2drop
    "--crash --stdin in -o small.sl -- arg" reduce
    code 0 assert= out "" assert-str= err "SIGSEGV" assert-contains
    "small.sl" scratch-path file_read assert-true "main" assert-contains
end

@timeout 300000
test "the local files it imports are put in, a file it embeds is found"
    "lib" mkdir-scratch 2drop
    "lib/one.sl" "import stdlib.sl\nimport ./two.sl\nword one two 1 + end\nword unused 3 end\n" write-scratch 2drop
    "lib/two.sl" "import stdlib.sl\nword two 0 @ end\n" write-scratch 2drop
    "data.txt" "data" write-scratch 2drop
    "import lib/one.sl\nembed TEXT \"data.txt\"\nword main TEXT puts one puti 0 end\n" program
    "--crash" reduce
    code 0 assert= err "in two" assert-contains
    out "word two" assert-contains out "one" assert-not-contains
end

@timeout 300000
test "a file it imports by its absolute path is put in too"
    "lib" mkdir-scratch 2drop
    "lib/one.sl" "import stdlib.sl\nword one 0 @ 1 + end\nword unused 3 end\n" write-scratch 2drop
    "import " scratch str_cat "/lib/one.sl\nword main one puti 0 end\n" str_cat program
    "--crash" reduce
    code 0 assert= err "in one" assert-contains
    out "word one" assert-contains out "unused" assert-not-contains out "import /" assert-not-contains
end

@timeout 300000
test "a cut program changes no file and reaches no other process"
    g_free_n @ if "this system gives a program no view of its own" skip-test end
    "precious" "keep" write-scratch 2drop
    # (signal 0 only asks whether the process is there)
    "import fs.sl\nimport process.sl\nword main
    # (in its folder it may, but only it sees that; elsewhere it may not)
    \"precious\" unlink 0 ==
    \"new\" \"x\" file_write 0 > and
    \"../outside-reduce\" \"x\" file_write 0 < and
    %d 0 kill -3 == and
    getpid 100 < and
    if 3 else 4 end puti 0
end
" getpid -rot sprintf program
    "-- '" "selfhost/l2s" root-path str_cat " p.sl -o /tmp/zz-reduce --no-cache >/dev/null 2>&1; [ \"$(/tmp/zz-reduce)\" = 3 ]'" str_cat reduce
    code 0 assert=
    "precious" scratch-path file_read assert-true "keep" assert-str=
    "new" scratch-path exists? 0 assert=
    "../outside-reduce" scratch-path exists? 0 assert=
    "/tmp/zz-reduce" exists? 0 assert=
end

@timeout 300000
test "a folder with a , and a : in its name"
    "a: b, c" mkdir-scratch 2drop
    "a: b, c/x y.sl" "import stdlib.sl\nword main 3 puti 0 @ end\n" write-scratch 2drop
    "cd 'a: b, c'; " g_tool @ g_tool_n @ str_cat " 'x y.sl' --crash " str_cat g_free @ g_free_n @ str_cat sh
    code 0 assert= out "0 @" assert-contains
end

@timeout 300000
test "where a program gets no view of its own none is run, but the compiler is asked"
    g_free_n @ 0 == if else "this system gives none at all" skip-test end
    # (a process in a root of its own gets no user namespace)
    "mkdir -p root; unshare -Urm sh -c 'mount --rbind / root && chroot root true'" sh
    code if "unshare or chroot is not allowed" skip-test end
    "loc.sl" "word early \"x\" puts end compile-time early\n" write-scratch 2drop
    "word main zonk 0 @ end\n" program
    "T() { \"$TOOL\" p.sl \"$@\" 2>> said >> got; echo $? >> got; }
echo 'import stdlib.sl word main 0 @ end' > crash.sl
\"$TOOL\" crash.sl --crash 2>> said >> got; echo $? >> got
T --error emission-unknown-word
T -- true
T --script --error emission-unknown-word
(echo 'import ./loc.sl'; cat p.sl) > q.sl
mv q.sl p.sl
T --error emission-unknown-word
" let steps:str in "steps.sh" steps write-scratch 2drop end
    "export TOOL=" g_tool @ g_tool_n @ str_cat "; unshare -Urm sh -c \"mount --rbind / root && chroot root sh -c 'cd $PWD && sh steps.sh'\"; cat got; grep -c 'so it runs no program' said" str_cat sh
    out "1\nword main zonk end\n0\n1\n1\n1\n4\n" assert-str=
end

@timeout 300000
test "a program that does not fail, or not each time"
    "word main 0 end\n" program
    "--crash" reduce
    code 1 assert= out "" assert-str= err "it does not fail so: the program ends with status 0" assert-contains
    "word main 1 nothing end\n" program
    "--crash" reduce
    code 1 assert= err "error[emission-unknown-word]" assert-contains
    # (a command that holds each second time: its runs are counted here, as each
    # try of a program has no file that the next one sees)
    "--unsafe --jobs 1 -- 'n=$(cat ../../../count 2>/dev/null || cat " "count" scratch-path str_cat "); echo $((n+1)) > " str_cat "count" scratch-path str_cat "; [ $((n%2)) = 0 ]'" str_cat let how:str in
        "count" "0" write-scratch 2drop
        how reduce
        code 1 assert= err "it fails so in 3 of 5 runs only: --tries 4" assert-contains
        "count" "0" write-scratch 2drop
        "--tries 2 " how str_cat reduce
        code 0 assert= err "it fails in 1 of 2 runs" assert-contains
    end
end

@timeout 300000
test "any number of jobs gives the same, and --time ends it"
    other-words "word main table 5 for i in i i * puti end \"end\" puts 0 @ end\n" str_cat program
    "--crash --jobs 1" reduce code 0 assert= out str_copy let one:str in
        "--crash --jobs 4" reduce code 0 assert= out one assert-str=
    end
    "--time 1 -- 'sleep 0.4; grep -q main p.sl'" reduce
    code 0 assert= err "--time is over" assert-contains out "main" assert-contains
end

@timeout 300000
test "Ctrl-C gives the smallest so far, and leaves nothing"
    other-words "word main table 0 end\n" str_cat program
    "mkdir t; TMPDIR=$PWD/t " g_tool @ g_tool_n @ str_cat " p.sl -v " str_cat g_free @ g_free_n @ str_cat "-- 'sleep 0.2; grep -q main p.sl' > got 2> said & p=$!; for i in $(seq 200); do grep -q bodies said && break; sleep 0.05; done; kill -INT $p; wait $p; echo $?; ls t | wc -l; grep -c main got; grep -c interrupted said" str_cat sh-ok
    out "0\n0\n1\n1\n" assert-str=
end

test "wrong uses"
    "word main 0 end\n" program
    "" reduce code 2 assert= err "what shall stay as it is" assert-contains
    "--crash --error x" reduce code 2 assert= err "one question at a time" assert-contains
    "--hangs soon" reduce code 2 assert= err "--hangs needs a number" assert-contains
    "--crash -o p.sl" reduce code 2 assert= err "not changed" assert-contains
    "--fine-with x -- true" reduce code 2 assert=
    g_tool @ g_tool_n @ " none.sl --crash" str_cat sh code 1 assert= err "there is no file none.sl" assert-contains
end

# ---------------------------------------------------------------------------
#  The library: what is asked is about the text
# ---------------------------------------------------------------------------

global g_want       # what the text must have
global g_want_n

#has-want? [* | text:str] -> [* | flag]
# Each of the words, and as many `end`s as there are blocks.
word has-want?
    let t:str in
        g_want @ g_want_n @ split_ws let l in
            l strlist_len for i in t l i strlist_get contains? not if 0 ret end end
        end
        1
    end
end

#smallest [*, text:str | want:str] -> [* | s:str]
word smallest
    g_want_n! g_want!
    let t:str in
        "x.sl" scratch-path t &has-want? quot rd_new let r:Reducer in
            2 r.jobs! r rd_run r.text@ str_copy r rd_free
        end
    end
end

test-each "what is cut"
    # (a statement goes, and what is around one)
    ( "word main 1 puti 2 let a in a if \"yes\" puts else \"no\" puts end end 0 end\n" "\"no\"" "\"no\"\n" )
    # (an :asm body by its lines)
    ( ":asm f [*] -> [*] {\n    nop\n    mov rax, 1\n    ret_like\n    xor rcx, rcx\n}\n;\nword main f end\n" "asm rax" ":asm * { mov rax, 1\n}\n" )
    # (numbers and strings)
    ( "word main \"a long string here\" puts 12345 puti end\n" "string" "\"string\"\n" )
    let text:str want:str least:str in
        text want smallest least assert-str=
    end
end

test "names get short, but for those that must stay"
    "x.sl" scratch-path "word helper let number in number number + end end\nword main 3 helper puti end\n" &helped? quot rd_new let r:Reducer in
        strlist_new "helper" strlist_push r.keep!
        r rd_run
        r.text@ "helper" assert-contains r.text@ "number" assert-not-contains
        r rd_free
    end
end

#helped? [* | text:str] -> [* | flag]
word helped? let t:str in t "word helper let " contains? t " + end" contains? and t "helper puti" contains? and end end
