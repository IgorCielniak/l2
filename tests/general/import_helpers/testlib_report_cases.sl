# Tests for the report formats of test.sl's runner (testlib_tap,
# testlib_json, testlib_junit): a suite with a pass and a failure whose
# message needs escaping, a skipped test and a test still to do.

import stdlib.sl
import test.sl

suite "math"

test "adds"
    2 2 + 4 assert=
end

test "compares"
    "a<b & \"c\"" "a<b & \"d\"" assert-str=
end

end-suite

@skip "no network"
test "fetches"
end

@todo
test "plans"
    "written\n" write_buf
    0 assert-true
end
