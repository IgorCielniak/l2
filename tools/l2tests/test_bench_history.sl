# The speed history's trend (tools/bench/bench_history.sl, built by selfhost/l2s)
# on histories written by the tests: a slow drift that no single step shows
# is found and fails, noise and too few runs do not, instructions are
# compared when every run has them, and CPU models are kept apart.  And
# tools/bench/bench_runtime.sl's comparison of two checkouts (stand-ins).
#
#   tools/l2tests/run.sh tools/l2tests/test_bench_history.sl

import ./support.sl

[*] -> [*, addr:ptr | len:int]
word build-tool
    "bh" scratch-path
    root "selfhost/l2s" root-path _sup_command "tools/bench/bench_history.sl" root-path cmd_arg
    "--no-cache" cmd_arg "--temp-dir" cmd_arg "bh-build" scratch-path cmd_arg
    "-o" cmd_arg 2 pick 2 pick cmd_arg 300000 cmd_timeout run
    code 0 != if err fail-test end
end

# One run of a history: the item "fib" (insns 0: not counted).
[*, sb:ptr, cpu:ptr, cpu_len:int, ref:int, us:int | insns:int] -> [* | sb:ptr]
word line
    let sb c cn ref us ins in
        sb "{\"commit\":\"a\",\"date\":\"d\",\"cpu\":\"" strbuf_append c cn strbuf_append
        "\",\"ref_us\":" strbuf_append ref strbuf_append_int
        ",\"items\":{\"fib\":{\"us\":" strbuf_append us strbuf_append_int
        ins if ",\"insns\":" strbuf_append ins strbuf_append_int end
        "}}}\n" strbuf_append
    end
end

[*, tool:ptr, tool_len:int, text:ptr | text_len:int] -> [*]
word trend
    let t tn a n in
        "h.jsonl" a n write-scratch
        let p pn in
            scratch t tn _sup_command "LC_ALL" "C" cmd_env "trend" cmd_arg "--file" cmd_arg p pn cmd_arg run
        end
    end
end

test "a slow drift fails; noise, a slower clock and too few runs do not"
    build-tool
    let t tn in
        256 strbuf_new
        8 for i in "m" 1000 1000 i 15 * + 0 line end
        strbuf_detach t tn 2swap trend
        code 1 assert=
        out "DRIFT" assert-contains
        # (the costs as a line of small bars, ASCII or not)
        out "_.-=+*%#" assert-contains
        256 strbuf_new
        8 for i in "m" 1000 1000 i 3 % 20 * + 0 line end
        strbuf_detach t tn 2swap trend
        code 0 assert=
        out "DRIFT" assert-not-contains
        # the reference took longer too: the same ratio
        256 strbuf_new
        8 for i in "m" 1000 i 100 * + 2000 i 200 * + 0 line end
        strbuf_detach t tn 2swap trend
        code 0 assert=
        256 strbuf_new "m" 1000 1000 0 line "m" 1000 2000 0 line strbuf_detach t tn 2swap trend
        code 0 assert=
        out "too few runs" assert-contains
    end
end

test "instructions count when every run has them; CPU models are apart"
    build-tool
    let t tn in
        256 strbuf_new
        8 for i in "m" 1000 1000 i 30 * + 5000 line end
        strbuf_detach t tn 2swap trend
        code 0 assert=
        out "insns" assert-contains
        256 strbuf_new
        4 for "m" 1000 1000 0 line end
        4 for "n" 1000 3000 0 line end
        4 for "m" 1000 1000 0 line end
        strbuf_detach t tn 2swap trend
        code 0 assert=
        out "CPU: n" assert-contains
    end
end

# A checkout with the benchmark p.sl of that text, whose l2s makes programs
# that wait so long and print the text of their source.
[*, name:ptr, name_len:int, program:ptr, program_len:int, seconds:ptr | seconds_len:int] -> [*]
word checkout
    let n:str p:str w:str in
        n "/tools/bench/runtime" str_cat scratch-path mkdir_p ignore
        n "/selfhost" str_cat scratch-path mkdir_p ignore
        n "/tools/bench/runtime/p.sl" str_cat p write-scratch 2drop
        n "/selfhost/l2s" str_cat
        "#!/bin/sh\nprintf '#!/bin/sh\\nsleep " w str_cat "\\ncat %s\\n' \"$1\" > \"$3\"\nchmod +x \"$3\"\n" str_cat
        write-scratch 493 chmod ignore
    end
end

# tools/bench/bench_runtime.sl as the checkout new's build/br.
[*] -> [*]
word build-runtime
    "new/build" scratch-path mkdir_p ignore
    root "selfhost/l2s" root-path _sup_command "tools/bench/bench_runtime.sl" root-path cmd_arg
    "--no-cache" cmd_arg "--temp-dir" cmd_arg "br-build" scratch-path cmd_arg
    "-o" cmd_arg "new/build/br" scratch-path cmd_arg 300000 cmd_timeout run
    code 0 != if err fail-test end
end

# The benchmark of the checkout new against old, one run each.
[*, args:ptr | args_len:int] -> [*]
word compare
    "new/build/br" scratch-path cmd_new "--ab" cmd_arg "old" scratch-path cmd_arg "-n1" cmd_arg "--max-regression" cmd_arg "10" cmd_arg
    -rot args run
end

test "bench_runtime --ab: one tree's programs by both compilers, and one too short is not judged"
    build-runtime
    "new" "new text" "1" checkout
    "old" "old text" "0" checkout
    # (both print the new tree's program; 1 s against nearly none)
    "--min-ms 0" compare
    code 1 assert=
    out "REGRESSION   new text" assert-contains
    out "differs" assert-not-contains
    "--min-ms 100000" compare
    code 0 assert=
    out "too short to be judged   new text" assert-contains
    # (long with one of the two: judged)
    "--min-ms 500" compare
    code 1 assert=
    out "REGRESSION" assert-contains
end

# The checkout new's benchmark against its C version, a stand-in too: it
# prints the text of its source.
[*, cc:ptr, cc_len:int, c_text:ptr | c_text_len:int] -> [*]
word against-c
    let cc:str t:str in
        "new/tools/bench/c" scratch-path mkdir_p ignore
        "new/tools/bench/c/p.c" t write-scratch 2drop
        "new/build/br" scratch-path cmd_new "CC" cc cmd_env "--vs-c" cmd_arg "-n1" cmd_arg run
    end
end

test "bench_runtime --vs-c: a program against its C version; without a C compiler, or a C version, it says so"
    build-runtime
    "new" "new text" "0" checkout
    "nosuchcc" "new text" against-c
    code 0 assert=
    out "no C compiler (nosuchcc" assert-contains
    # (the output is after the -o, the source after it)
    "cc" "#!/bin/sh\nprintf '#!/bin/sh\\ncat %s\\n' \"$5\" > \"$4\"\nchmod +x \"$4\"\n" write-scratch 493 chmod ignore
    "cc" scratch-path "new text" against-c
    code 0 assert=
    out "   C " assert-contains
    out "too short to be judged   new text" assert-contains
    "cc" scratch-path "other text" against-c
    code 1 assert=
    out "output differs" assert-contains
    "new/tools/bench/c/p.c" scratch-path unlink ignore
    "new/build/br" scratch-path cmd_new "CC" "cc" scratch-path cmd_env "--vs-c" cmd_arg "-n1" cmd_arg run
    code 0 assert=
    out "no C version: not compared   new text" assert-contains
end
