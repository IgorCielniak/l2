# metrics.sl from many threads: no count is lost, also those of threads that
# have ended, and labels are made and all is read while others count.
import stdlib.sl
import metrics.sl

global stop

word reader
    drop 0
    while stop atomic_load 0 == do
        4096 strbuf_new metrics_text strbuf_free
        "jobs_total" "Jobs done." counter_new counter_value over < if "went down" puts end
        drop "jobs_total" "" counter_new counter_value
    end
    drop 0
end

word worker
    "jobs_total" "Jobs done." counter_new "job_size" "" METRIC_BYTES histogram_new
    "level" "" METRIC_COUNT gauge_new
    let id c:Counter h:Histogram g:Gauge in
        20000 for i in
            c counter_inc
            g 1 gauge_add g -1 gauge_add
            h i histogram_observe
            i 100 % 0 == if c "kind" i 100 / 7 % int>str counter_with counter_inc end
        end
        h "worker" id int>str histogram_with q( ) timed
    end
    0
end

[* | threads:int] -> [*]
word round
    let n in
        n for i in &worker i 3 % thread_spawn ignore end
        n for dup thread_join drop thread_free end
    end
end

word main
    &reader 0 thread_spawn ignore
    6 round 6 round 6 round
    stop 1 atomic_store dup thread_join drop thread_free
    "jobs_total" "" counter_new let c:Counter in
        c counter_value puti cr
        7 for i in c "kind" i int>str counter_with counter_value puti ' ' putc end cr
    end
    "level" "" METRIC_COUNT gauge_new gauge_value puti cr
    "job_size" "" METRIC_BYTES histogram_new let h:Histogram in
        h histogram_count puti ' ' putc h histogram_sum puti cr
        3 for i in h "worker" i int>str histogram_with histogram_count puti ' ' putc end cr
    end
    0
end
