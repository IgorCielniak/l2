# A defer that throws: the defers left of its scope still run, then those of
# the scopes around it, and its error goes on to the try; an arena-scope is
# closed too.
import stdlib.sl
import except.sl
import arena.sl

word at-end
    defer 1 puti end
    defer 2 puti 7 throw end
    defer 3 puti end
    9 puti
end

# (each error replaces the one before it)
word on-throw
    defer 1 puti end
    defer 2 puti 7 throw end
    defer 3 puti 6 throw end
    8 throw
end

word in-arena
    arena-scope
        defer 5 throw end
    end
end

#nested [* | x] -> [*]
word nested
    let x in
        defer 0 puti end
        x 1 == if defer 1 puti 5 throw end end
        x 2 == if ret end
        defer 4 puti x 3 == if 4 throw end end
        5 for i in
            defer i puti i 2 == if 3 throw end end
        end
    end
end

#leaves [* | x] -> [*]
word leaves
    let x in
        3 for i in
            defer "a" write_buf end
            defer "b" write_buf i x == if 9 throw end end
            i 1 == if continue end
            "." write_buf
        end
    end
end

#shown [* | fn] -> [*]
word shown
    try call catch " error " write_buf puti end cr
    arena_current 0 != if "an arena left open" puts end
end

word main
    &at-end shown
    &on-throw shown
    &in-arena shown
    1 &nested shown
    2 &nested shown
    3 &nested shown
    4 &nested shown
    0 &leaves shown
    1 &leaves shown
    3 &leaves shown
    0
end
