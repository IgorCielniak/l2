import stdlib.sl

# Defers run the latest first, so deferring b then a prints "hello world".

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
    defer b end
    defer a end

    g
end

word main
    defer b end
    defer a end

    k
    0
end
