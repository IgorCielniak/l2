# metrics.sl: counters, gauges, histograms, labels, percentiles against the
# exact ones, the text for Prometheus and the report.
import stdlib.sl
import metrics.sl
import rand.sl
import arr.sl
import io.sl

word write let sb in sb strbuf_str write_buf sb strbuf_free end end

word numbers
    "requests_total" "Requests\nanswered \\ sent." counter_new let r:Counter in
        r counter_inc r 41 counter_add r counter_value puti cr
        # the same metric under its name
        "requests_total" "" counter_new r == puti cr
        r "path" "/a\"b\\c\nd" counter_with "code" "200" counter_with
        let l:Counter in
            l 7 counter_add
            r "path" "/a\"b\\c\nd" counter_with "code" "200" counter_with l == puti cr
            l counter_value puti cr r counter_value puti cr
        end
        r "path" "/" counter_with "code" "404" counter_with counter_inc
    end
    "temperature" "" METRIC_COUNT gauge_new let g:Gauge in
        g -5 gauge_set g 2 gauge_add g gauge_value puti cr
    end
    "memory_bytes" "In use." METRIC_BYTES gauge_new "pool" "a" gauge_with 5242880 gauge_set
    "answer" "Asked for." METRIC_COUNT q( 42 ) gauge_call
end

#near? [*, x | exact] -> [* | flag]
# Not further than 1/31 off (3.2 %).
word near? let x e in x e - abs 31 * e <= end end

word percentiles
    "sizes" "" METRIC_COUNT histogram_new "of" "one" histogram_with 0 let h:Histogram bad in
        h histogram_count puti h 50.0 histogram_percentile puti cr
        h -3 histogram_observe h 100.0 histogram_percentile puti cr
        # one number alone, of every size: itself below 32, else near it
        500 for i in
            "sizes" "" METRIC_COUNT histogram_new "n" i int>str histogram_with
            let one:Histogram in
                1 i 8 / shl rand 1 i 8 / shl 1 - band + let x in
                    one x histogram_observe
                    one 50.0 histogram_percentile x i 40 < if == else near? end not if bad 1 + bad! x puti cr end
                    one histogram_sum x != if bad 1 + bad! end
                end
            end
        end
        bad puti cr
    end
    # many: the percentiles of the sorted numbers
    "all" "" METRIC_NS histogram_new 10000 8 * halloc 0 let h:Histogram a sum in
        10000 for i in
            1 rand 36 u% shl rand 1000 u% * 1000 / let x in a i x cell! h x histogram_observe sum x + sum! end
        end
        a 10000 sort
        1000 for i in
            h i 1 + int>float 10.0 f/ histogram_percentile
            a i 1 + 10 * 1 - cell@ near? not if "off at " write_buf i puti cr end
        end
        h histogram_sum sum == puti h histogram_count puti cr
        h 100.0 histogram_percentile h 0.0 histogram_percentile >= puti cr
        a hfree
    end
    "timed_seconds" "" METRIC_NS histogram_new let h:Histogram in
        20 22 h q( + 3 sleep_ms ) timed puti cr
        h histogram_count puti h 50.0 histogram_percentile 2900000 > puti cr
        metric_now monotonic_ns over - 0 >= swap monotonic_ns swap - 1000000000 < and puti cr
    end
end

word texts
    "answer_seconds" "Time to answer." METRIC_NS histogram_new let h:Histogram in
        h 100000 1000000 histogram_range
        h "path" "/" histogram_with let one:Histogram in
            100 for i in one i 1 + 20000 * histogram_observe end
        end
        h "path" "/slow" histogram_with 1500000000 histogram_observe
    end
    1024 strbuf_new metrics_text write
    chart_new let c:Chart in
        0 c.color! 0 c.ascii! 80 c.width!
        2048 strbuf_new c metrics_report write
        1 c.ascii! 2048 strbuf_new c metrics_report write
        8 c.color! 2048 strbuf_new c metrics_report write
        c chart_free
    end
end

word main
    percentiles
    metrics_free
    numbers texts
    metrics_free
    # after it: a new start
    "requests_total" "" counter_new counter_value puti cr
    256 strbuf_new metrics_text write
    metrics_free
    0
end
