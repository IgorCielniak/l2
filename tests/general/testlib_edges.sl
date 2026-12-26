import stdlib.sl
import test.sl

# Edges of test.sl's runner: a test that takes values it was not given, or
# takes before-each's; fail-test and abort-test inside assert-exits (they
# end the child, not the test); a property failing by fail-test or by
# taking too much (its message and input shown); a failed check in a
# before-all fails the run; a one-line test's message shows its own source;
# skip-test after a failed check is a failure; `@timeout 0` is no limit;
# inf and inf are equal to assert-float~; "" occurs in any text; capture
# blocks put the fd back when the test ends inside them, and hold what a child
# process of a check inside them wrote (outside them it goes away).

suite "stack"
before-each 5 end
after-each drop end

test "takes too much"
    drop drop drop
end

end-suite

suite "fixture"
before-each 5 6 end
after-each 2drop end

test "takes a fixture"
    drop
end

end-suite

suite "children"

test "fail-test inside assert-exits"
    1 assert-exits ( "inner" fail-test )
end

test "abort-test inside assert-exits"
    0 assert-exits ( abort-test )
end

end-suite

property "fails by fail-test" ( 0 100 gen-int )
    50 > if "too big" fail-test end
end

property "takes too much" ( 0 100 gen-int )
    drop drop
end

suite "before-all"
before-all 1 2 assert= end
test "runs" 1 1 assert= end
end-suite

test "one line" 1 2 assert= end

test "skip after a failure" 1 2 assert= "later" skip-test end

@timeout 0
test "no limit" 1 1 assert= end

test "inf" 1.0 0.0 f/ 1.0 0.0 f/ 0.1 assert-float~ end

test "empty contains" "" "" assert-contains "abc" "" assert-contains end

test "capture then abort"
    capture-stdout ( "x" puts abort-test ) str_free
end

test "output after it" "visible" puts 1 1 assert= end

test "a child's output inside a capture"
    "bye\n" assert-stderr ( 3 assert-exits ( "bye" eputs 3 exit ) )
    "hi\n" assert-stdout ( assert-raises ( "hi" puts "no" eputs 1 exit ) )
    "ab" assert-stdout ( "a" write_buf 9 assert-signal ( 0 assert-exits ( "b" write_buf 0 exit ) syscall.getpid 9 syscall.kill drop ) )
    capture-stderr ( 1 assert-exits ( "x" eputs 1 exit ) capture-stdout ( 1 assert-exits ( "y" eputs 1 exit ) ) str_free )
    2dup "x\ny\n" assert-str= str_free
    1 assert-exits ( "not shown" puts 1 exit )
end
