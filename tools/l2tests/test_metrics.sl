# metrics.sl's mistakes and its threads: a wrong name, a counter where a
# histogram is wanted, too many metrics; and --check-threads on a program
# whose threads count, make labels and read all at once.
#
#   tools/l2tests/run.sh tools/l2tests/test_metrics.sl

import ./support.sl

# The program compiled with the flags (split at spaces), and run when it was.
[*, text:ptr, text_len:int, flags:ptr | flags_len:int] -> [*]
word built
    let t tn f fn in
        "p.sl" t tn write-scratch
        let p pn in
            compiler-path cmd_new p pn cmd_arg "--no-cache" cmd_arg f fn args
            "-o" cmd_arg "p" scratch-path cmd_arg target-env 120000 cmd_timeout run
        end
        code 0 == if
            "p" scratch-path cmd_new 120000 cmd_timeout run
        end
    end
end

# A main of that line ends with status 1 and the message.
[*, line:ptr, line_len:int, message:ptr | message_len:int] -> [*]
word stops
    let l ln m mn in
        "import stdlib.sl\nimport metrics.sl\nword main " l ln str_cat " 0 end\n" str_cat "" built
        code 1 assert=
        err m mn assert-contains
    end
end

test-each "names" (
    "\"http-requests\" \"\" counter_new ignore"
    "error: metrics: \"http-requests\" is no name for a metric: letters, digits, _ and :"
) (
    "\"2xx\" \"\" counter_new ignore"
    "\"2xx\" is no name for a metric"
) (
    "\"a\" \"\" counter_new \"b c\" \"\" counter_with ignore"
    "error: metrics: \"b c\" is no name for a label: letters, digits and _"
) (
    "\"a\" \"\" counter_new ignore \"a\" \"\" METRIC_NS histogram_new ignore"
    "error: metrics: \"a\" is a metric of another kind already"
) (
    "600 for i in \"h\" i int>str str_cat \"\" METRIC_NS histogram_new ignore end"
    "is one metric too many"
)
    stops
end

test "a gauge is no counter: a warning at the line"
    "g.sl" "import stdlib.sl\nimport metrics.sl\nword main\n  \"a\" \"\" METRIC_COUNT gauge_new counter_inc\n  0\nend\n"
    write-scratch let p pn in compiler-path cmd_new "--check" cmd_arg p pn cmd_arg target-env 120000 cmd_timeout run end
    out+err "takes c:Counter, but gets a Gauge" assert-contains
    out+err "g.sl:4:" assert-contains
end

test "too many labels: counted without them"
    "import stdlib.sl
import metrics.sl
word main
    \"h\" \"\" METRIC_NS histogram_new let h:Histogram in
        2000 for i in h \"i\" i int>str histogram_with 5 histogram_observe end
        h histogram_count 1000 > puti cr
    end
    0
end
" "" built
    code 0 assert=
    out "1\n" assert-str=
end

@timeout 300000
test-each "threads" ( "--check-threads" ) ( "--check-threads -O3" ) ( "--check-memory" )
    let f fn in
        "tests/general/metrics_threads.sl" root-path file_read ignore f fn built
        code 0 assert=
        err "" assert-str=
        out "tests/general/metrics_threads.expected" root-path file_read ignore assert-str=
    end
end
