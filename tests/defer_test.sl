import defer.sl

# Deferred words run last-registered first, so deferring b then a prints
# "hello world".

word a
    "hello " write_buf
end

word b
    "world" puts
end

word g
    "g" puts
end

word k
    defer_frame
    &b defer
    &a defer

    g

    run_defers
end


func main
    &b defer
    &a defer

    k
fend

word main2
    defer_frame
    &b defer
    &a defer

    k

    run_defers
end
