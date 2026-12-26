import stdlib.sl
import test.sl

# --cpu-time: a test's time limit counts the CPU time it uses.

@timeout 200
test "waits longer than its limit, and ends"
    300 sleep_ms
end

@timeout 50
test "waits and does not end"
    60000 sleep_ms
end

@timeout 50
test "works and does not end"
    begin again
end

@timeout 0
test "no limit"
    50 sleep_ms
end
