import stdlib.sl
import test.sl
import threads.sl
import time.sl

# The runner of test.sl runs tests at the same time, each in its own
# process: the six tests of the suite meet in memory shared with them (set
# up by before-all, in the runner) and each waits, up to five seconds, until
# all six have arrived.  Run with -j 6 they all pass; run one at a time
# they could not.  A test that crashes on the way does not stop the others.

const PEERS 6

global arrived

#meet [*] -> [* | n]
# Arrives and waits for the others: how many arrived (PEERS unless the wait
# timed out).
word meet
    arrived @ 1 atomic_add drop
    500 for
        arrived @ atomic_load PEERS >= if break end
        10 sleep_ms
    end
    arrived @ atomic_load
end

suite "meeting"

before-all 0 8 3 33 -1 0 mmap arrived! end

test "first" meet PEERS assert= end
test "second" meet PEERS assert= end
test "third" meet PEERS assert= end
test "fourth" meet PEERS assert= end
test "fifth" meet PEERS assert= end
test "sixth (and crashes)" meet PEERS assert= 0 as ptr @ drop end

end-suite
