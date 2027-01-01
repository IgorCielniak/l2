# How long a sleep of one second really takes, in nanoseconds.
#
#   l2 run examples/time_accuracy.sl

import stdlib.sl
import time.sl

word main
    monotonic_ns let began in
        1 sleep_seconds
        monotonic_ns began - puti cr
    end
    0
end
