# max_stack.sl and stackdepth.sl: the promise max-stack, what breaks one,
# what cannot be proved, trust, stack-need, `l2 stack-depth`, and the bounds
# against what programs take when they run (their stacks painted).
#
#   tools/l2tests/run.sh tools/l2tests/test_max_stack.sl

import ./support.sl
import ./stack_measure.sl
import lang/stackdepth.sl

const HEAD "import stdlib.sl
import lang/quot.sl
import threads.sl
import lang/max_stack.sl
extern int abs(int x)
word show puti cr end
word deep dup 100 > if show else dup * show end end
[* | q:any] -> [*]
word each_twice let q in 2 for i in i q call end end end
word fib dup 2 < if ret end dup 1 - fib swap 2 - fib + end
word grow 0 while dup 10 < do dup 1 + end end
"

# Compiles HEAD (11 lines) and the source with the arguments (split at spaces).
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word compile-src
    let n nn s sn a an in
        n nn ".sl" str_cat HEAD s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

# The source fails with the message (split at `...`: its parts).
[*, src:ptr, src_len:int, message:ptr, message_len:int, level:ptr | level_len:int] -> [*]
word breaks-at
    let s sn m mn l ln in
        "bad" s sn "-o bad " l ln str_cat compile-src
        code 1 assert=
        m mn "..." split let parts in
            parts strlist_len for i in err parts i strlist_get assert-contains end
        end
    end
end

# The same, at every level.
[*, src:ptr, src_len:int, message:ptr | message_len:int] -> [*]
word breaks
    let s sn m mn in
        4 for level in s sn m mn "-O" level int>s str_cat breaks-at end
    end
end

# The source compiles and prints that, at every level.
[*, src:ptr, src_len:int, expected:ptr | expected_len:int] -> [*]
word runs
    let s sn e en in
        4 for level in
            "good" s sn "-o good -O" level int>s str_cat compile-src
            code 0 assert=
            "good" scratch-path cmd_new run
            code 0 assert=
            out e en assert-str=
        end
    end
end

test "promises that hold"
    "word handler 3 deep 4 deep end max-stack 512
max-stack 512 word early 5 deep end
word named 6 deep end max-stack data 64 native 512
word unused fib end max-stack 1
word main handler early named 0 end
" "9\n16\n25\n36\n" runs
end

test "a promise broken: the way, with what each word adds"
    "word handler 3 deep 4 deep end max-stack 40\nword top handler end\nword main top 0 end\n"
    "error[max-stack-broken]: 'handler' promises max-stack 40, but can take ... bytes of the native stack:\n  handler ... -> puti ...bad.sl:12:32" breaks
    "word h 1 2 3 4 5 6 show show show show show show end max-stack data 16 native 900\nword main h 0 end\n"
    "'h' promises max-stack data 16 native 900, but can take ... bytes of the data stack:\n  h " "-O0" breaks-at
    "word a 3 deep end max-stack 8\nword b 3 deep end max-stack 8\nword main a b 0 end\n"
    "'a' promises max-stack 8, but can take ...\n  (1 more broken or unproved)" breaks
end

test "what cannot be proved, and how to vouch"
    "word c 10 fib puti end max-stack 4000\nword main c 0 end\n"
    "error[max-stack-unproved]: 'c' promises max-stack 4000, which cannot be proved:\n  c -> fib: fib calls itself\n    if you know how much it takes: trust fib max-stack BYTES\n    if you know how many calls of it are open at once: trust fib max-nested N...bad.sl:12:24" breaks
    "word a @ each_twice end max-stack 4000\nword main argc a 0 end\n"
    "a -> each_twice: a call of an address\n    if you know how much it takes: trust each_twice max-stack BYTES" breaks
    "word d -3 abs puti end max-stack native 4000\nword main d 0 end\n"
    "d: a call of the C function abs...trust abs max-stack BYTES" breaks
    "word e grow end max-stack 512\nword main e drop drop 0 end\n"
    "a loop that changes how much is on the data stack\n    " breaks
    "word any let q in q call end end\ntrust any max-stack 100\nword f &show any end max-stack 4000\nword main 5 f 0 end\n"
    "f -> any: how many cells any leaves is not known: write its effect above it (#any [*, a:any | b:any] -> [* | c:any])" "-O0" breaks-at
    "[* | n:int:rcx] -> [*]\n:asm spin {\n.l: push rcx\n loop .l\n lea rsp, [rsp+80]\n}\n;\nword z 10 spin end max-stack 4000\nword main z 0 end\n"
    "z -> spin: ...trust spin max-stack BYTES" breaks
end

test "trust"
    "trust fib max-nested 12
trust abs max-stack 8192
trust each_twice max-stack data 64 return 64 native 256
word c 10 fib puti cr end max-stack 1000
word d -3 abs puti cr end max-stack 9000
word e &show each_twice end max-stack 1000
word main c d e 0 end
" "55\n3\n0\n1\n" runs
    "trust fib max-nested 12\nword c 10 fib puti cr end max-stack 100\nword main c 0 end\n"
    "'c' promises max-stack 100, but can take ...  c ... -> fib " breaks
    "trust abs max-stack 8192\nword c -3 abs puti cr end max-stack 8192\nword main c 0 end\n"
    "'c' promises max-stack 8192, but can take ... -> abs " breaks
end

test-each "wrong use"
    ( "word a 1 drop end max-stack" "max-stack needs a number of bytes (max-stack 512), or the stacks by name" )
    ( "word a 1 drop end max-stack data" "data needs a number of bytes" )
    ( "word a 1 drop end max-stack data x" "data needs a number of bytes" )
    ( "trust nothing max-stack 5\nword a 1 drop end max-stack 50" "trust: there is no word 'nothing'" )
    ( "trust show max-stack data 5" "trust NAME max-stack needs one number, or all three stacks by name" )
    ( "trust show max-nested 0" "max-nested needs how many calls of the word are open at once" )
    ( "trust call max-stack 5\nword a 1 drop end max-stack 50" "calls any address: trust the word that uses it" )
    ( "word a stack-need nothing 2drop drop end" "stack-need: there is no word 'nothing' above here" )
    ( "const LESS -8\nword a 1 drop end max-stack LESS" "max-stack needs a number of bytes" )
    let s sn m mn in
        "bad" s sn "\nword main " s sn "word a " index_of 0 >= if "a 0 end\n" else "0 end\n" end str_cat str_cat "-o bad" compile-src
        code 1 assert=
        err "error[max-stack-invalid]: " assert-contains
        err m mn assert-contains
    end
end

test "a limit that is a const, or a const that is one"
    "const DEPTH 12\nconst ROOM 2000\nconst MOST ROOM\ntrust fib max-nested DEPTH\nword c 10 fib puti cr end max-stack MOST\nword main c 0 end\n" "55\n" runs
    "const ROOM 8\nword a 5 puti end max-stack data 5000 native ROOM\nword main a 0 end\n" "'a' promises max-stack data 5000 native 8, but can take " breaks
end

test "a call of an address that is known is followed"
    "word a &show each_twice end max-stack 1000\nword main a 0 end\n" "0\n1\n" runs
end

test "stack-need: a thread with the stacks its word takes"
    "trust fib max-nested 12
word work let n in 0 100 for i in i + end n fib + n 1 + puti cr end end
word main
    stack-need work let d r n in
        d 0 > r 0 > and n 0 > and puti cr
        d 4096 < r 4096 < and n 4096 < and puti cr
    end
    3 for i in &work 11 stack-need work thread_spawn_sized ignore dup thread_join puti cr thread_free end
    0
end
" "1\n1\n12\n5039\n12\n5039\n12\n5039\n" runs
    "word main stack-need fib puti puti puti 0 end\n"
    "stack-need: 'fib' is not in the program: nothing calls it" breaks
    "word main stack-need fib &fib as int puti puti puti puti 0 end\n"
    "error[max-stack-unproved]: what 'fib' takes of the stacks cannot be proved:\n  fib: fib calls itself...bad.sl:12:22" breaks
end

# (the options tools/matrix/main.sl has the corpus under)
test-each "promises, trusts and stack-need hold under every option"
    ( "-O0" ) ( "-O2" ) ( "-O3" ) ( "--check-memory --check-overflow" ) ( "--check-memory=full" ) ( "--check-threads" ) ( "--check-threads=order" )
    ( "--check-overflow --check-rstack" ) ( "-O3 --check-overflow --check-rstack" )
    ( "--debug" ) ( "--ct-run-main" ) ( "--script" ) ( "--leak-check" ) ( "-O3 --leak-check" )
    let a an in
        l2s "tests/general/max_stack_test.sl" root-path cmd_arg "--no-cache" cmd_arg "-o" cmd_arg "m" scratch-path cmd_arg a an args run
        code 0 assert=
        "m" scratch-path exists? if "m" scratch-path cmd_new run code 0 assert= end
        out "tests/general/max_stack_test.expected" root-path file_read 0 assert= assert-contains
    end
end

test-each "in a build with more in it than the program's a promise is not looked at"
    ( "--live" ) ( "--check-memory" ) ( "--check-memory=full" ) ( "--check-threads" ) ( "--check-threads=order" ) ( "--heap-profile" )
    let a an in
        "good" "trust fib max-nested 2\nword a 3 fib puti cr end max-stack 1\nword main a stack-need a 100000 > puti drop drop 0 end\n"
        "-o good " a an str_cat compile-src
        code 0 assert=
        "good" scratch-path cmd_new scratch cmd_cwd run
        code 0 assert=
        out "2\n1" assert-str=
    end
end

test "a promise leaves the program as it is"
    4 for level in
        "-o p.asm --emit-asm -O" level int>s str_cat let a an in
            "p" "word work 3 deep end noinline\nword main work 0 end\n" a an compile-src
            code 0 assert=
            "p.asm" read-scratch
            "p" "word work 3 deep end max-stack 4000\nword main work 0 end\n" a an compile-src
            code 0 assert=
            "p.asm" read-scratch assert-str=
        end
    end
end

test "in the REPL and without events a promise is not looked at"
    l2s "--repl" cmd_arg "import lang/max_stack.sl\nword a 1 2 + end max-stack 4\na puti cr\n" cmd_stdin "NO_COLOR" "1" cmd_env 60000 cmd_timeout run
    code 0 assert=
    out err str_cat let o on in
        o on "3\n" assert-contains
        o on "error" assert-not-contains
    end
    l2s "--repl" cmd_arg "import lang/max_stack.sl\nword a 1 2 + end max-stack 4\nstack-need a puti cr puti cr puti cr\nstack-need b\n" cmd_stdin "NO_COLOR" "1" cmd_env 60000 cmd_timeout run
    out err str_cat let o on in
        o on "8388608\n1048576\n1048576\n" assert-contains
        o on "stack-need: there is no word 'b' above here" assert-contains
    end
    "p" "word a 1 2 + end max-stack 4\nword main a 0 end\n" "--no-events -o p" compile-src
    code 0 assert=
    err "warning[warning-modifier]: max-stack: no code is looked at here" assert-contains
    "p" "word a 1 2 + end max-stack 4\nword main stack-need a 0 end\n" "--no-events -o p" compile-src
    code 1 assert=
    err "stack-need: no code is looked at here" assert-contains
end

test "the plugin stack-depth"
    "p" "word work let n in n show n end end\nword main &work 7 thread_spawn ignore dup thread_join drop thread_free 0 end\n" "-p stack-depth --no-artifact" compile-src
    code 0 assert=
    out "main:\n  data    " assert-contains
    out "\nwork (started as a thread or a task):\n  data    " assert-contains
    out "  native  " assert-contains
    out " -> puti " assert-contains
    out "and what cannot be followed" assert-not-contains
    "p" "word main 10 fib puti 0 end\n" "-p stack-depth=fib --no-artifact" compile-src
    code 0 assert=
    out "fib:\n  data    " assert-contains
    out "  and what cannot be followed:\n  fib: fib calls itself" assert-contains
    out "main:" assert-not-contains
    "p" "trust fib max-nested 12\nword main 10 fib puti 0 end\n" "-p stack-depth=fib --no-artifact" compile-src
    code 0 assert=
    out "and what cannot be followed" assert-not-contains
    "p" "word main 0 end\n" "-p stack-depth=nothing --no-artifact" compile-src
    code 1 assert=
    err "there is no word 'nothing'" assert-contains
    "p" "word main 0 end\n" "-p stack-depth=fib --no-artifact" compile-src
    out "'fib' has no code in this program: nothing calls it" assert-contains
end

# ---- The bounds against programs that run ----------------------------------------

# m.asm's: never below what the run of m took, for a program that ends by
# itself; how: 1 when everything in it can be proved.
[* | how:int] -> [*]
word bound-of
    "m.asm" read-scratch sd_new "w_main" sd_need let how need:SdNeed in
        need 0 != assert-true
        "m" scratch-path measure assert-true
        need.holes@ how if 0 assert= else drop end
        need.holes@ 0 == if
            3 for s in
                measured s 8 * + @ need SdNeed.bytes.addr s 8 * + @ 2dup > if
                    "stack " s int>s str_cat ": took " str_cat 2 pick as int int>s str_cat ", the bound is " str_cat over as int int>s str_cat fail-test
                end
                2drop
            end
        end
    end
    sd_free
end

test-each "the bound is never below what a run takes"
    ( "tests/fib.sl" ) ( "tests/hashmap.sl" ) ( "tests/arr_static_sort.sl" ) ( "tests/defer_test.sl" )
    ( "tests/globals.sl" ) ( "tests/arr_dynamic.sl" ) ( "tests/halloc.sl" ) ( "tests/core_bitops.sl" )
    ( "tests/general/time_clock.sl" ) ( "tests/general/net_more_test.sl" )
    ( "tests/general/async_reuse.sl" ) ( "tests/general/stack_mix.sl" )
    let f fn in
        "tools/l2tests/stack_paint.sl=" root-path "m.asm" scratch-path str_cat let p pn in
            4 for level in
                l2s f fn root-path cmd_arg "-o" cmd_arg "m" scratch-path cmd_arg "--no-cache" cmd_arg "-p" cmd_arg p pn cmd_arg
                "-O" level int>s str_cat cmd_arg run
                code 0 assert=
                f fn "async" index_of 0 < f fn "tests/fib.sl" streq not and bound-of
            end
        end
    end
end

test-each "the bound under the checks and with debug information"
    ( "-O3 --check-rstack" ) ( "-O3 --check-overflow --check-rstack" ) ( "-O2 --check-overflow --check-rstack" ) ( "-O3 --check-dstack" )
    ( "--debug" ) ( "--check-dstack" ) ( "--check-rstack" ) ( "--check-overflow" ) ( "--check-references" ) ( "--crash-handler" ) ( "--coverage" ) ( "--profile" )
    let a an in
        "tools/l2tests/stack_paint.sl=" root-path "m.asm" scratch-path str_cat let p pn in
            l2s "tests/general/stack_mix.sl" root-path cmd_arg "-o" cmd_arg "m" scratch-path cmd_arg "--no-cache" cmd_arg "-p" cmd_arg p pn cmd_arg a an args run
            code 0 assert=
            1 bound-of
        end
    end
end
