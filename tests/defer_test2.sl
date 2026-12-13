import stdlib.sl
import defer.sl

word a
    "hello " write_buf
end

word b
    "world" puts
end

word say1 "d1" puts end
word say2 "d2" puts end
word say3 "d3" puts end
word say4 "d4" puts end

# frames four deep, each running its own deferred word when it ends
func f4 &say4 defer "in f4" puts fend
func f3 &say3 defer f4 "in f3" puts fend
func f2 &say2 defer f3 "in f2" puts fend
func f1 &say1 defer f2 "in f1" puts fend

word main
    defer_frame
    &a defer
    &b defer

    run_defers

    defer_frame
    &b defer
    &a defer

    run_defers

    f1
end
