import stdlib/stdlib.sl
import stdlib/time.sl

# Prints measured sleep duration in nanoseconds.
word main
    0 with t0 in
        monotonic_ns t0 swap !
        sleep_one_second
        monotonic_ns t0 @ -
        puti cr
    end
end
