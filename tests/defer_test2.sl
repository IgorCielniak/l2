import stdlib.sl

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

# scopes four deep, each running its own defer when it ends
word f4 defer say4 end "in f4" puts end
word f3 defer say3 end f4 "in f3" puts end
word f2 defer say2 end f3 "in f2" puts end
word f1 defer say1 end f2 "in f1" puts end

word main
    # (a with block a scope of its own: its defers run at its end)
    0 with x in
        defer a end
        defer b end
    end

    0 with x in
        defer b end
        defer a end
    end

    f1
    0
end
