# The speed history's trend (tools/bench_history.sl, built by selfhost/l2s)
# on histories written by the tests: a slow drift that no single step shows
# is found and fails, noise and too few runs do not, instructions are
# compared when every run has them, and CPU models are kept apart.
#
#   tools/l2tests/run.sh tools/l2tests/test_bench_history.sl

import ./support.sl

#build-tool [*] -> [*, addr | len]
word build-tool
    "bh" scratch-path
    root "selfhost/l2s" root-path _sup_command "tools/bench_history.sl" root-path cmd_arg
    "--no-cache" cmd_arg "--temp-dir" cmd_arg "bh-build" scratch-path cmd_arg
    "-o" cmd_arg 2 pick 2 pick cmd_arg 300000 cmd_timeout run
    code 0 != if err fail-test end
end

#line [*, sb, cpu, cpu_len, ref, us | insns] -> [* | sb]
# One run of a history: the item "fib" (insns 0: not counted).
word line
    let sb c cn ref us ins in
        sb "{\"commit\":\"a\",\"date\":\"d\",\"cpu\":\"" strbuf_append c cn strbuf_append
        "\",\"ref_us\":" strbuf_append ref strbuf_append_int
        ",\"items\":{\"fib\":{\"us\":" strbuf_append us strbuf_append_int
        ins if ",\"insns\":" strbuf_append ins strbuf_append_int end
        "}}}\n" strbuf_append
    end
end

#trend [*, tool, tool_len, text | text_len] -> [*]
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
        8 upto let i in "m" 1000 1000 i 15 * + 0 line end end
        strbuf_detach t tn 2swap trend
        code 1 assert=
        out "DRIFT" assert-contains
        # (the costs as a line of small bars, ASCII or not)
        out "_.-=+*%#" assert-contains
        256 strbuf_new
        8 upto let i in "m" 1000 1000 i 3 % 20 * + 0 line end end
        strbuf_detach t tn 2swap trend
        code 0 assert=
        out "DRIFT" assert-not-contains
        # the reference took longer too: the same ratio
        256 strbuf_new
        8 upto let i in "m" 1000 i 100 * + 2000 i 200 * + 0 line end end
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
        8 upto let i in "m" 1000 1000 i 30 * + 5000 line end end
        strbuf_detach t tn 2swap trend
        code 0 assert=
        out "insns" assert-contains
        256 strbuf_new
        4 upto drop "m" 1000 1000 0 line end
        4 upto drop "n" 1000 3000 0 line end
        4 upto drop "m" 1000 1000 0 line end
        strbuf_detach t tn 2swap trend
        code 0 assert=
        out "CPU: n" assert-contains
    end
end
