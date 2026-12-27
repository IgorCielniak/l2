import stdlib/stdlib.sl
import stdlib/time.sl

# Prints measured sleep duration in nanoseconds.
word main
    0 let t0_ in
        monotonic_ns t0_!
        1 sleep_seconds
        monotonic_ns t0_ -
        puti cr
    end
end
