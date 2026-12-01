import stdlib.sl

# memcpy copies exactly len bytes (none past the end, none for len 0),
# memmove handles overlap in both directions, indexof finds a byte.

#show [* | addr] -> [*]
# Prints the 12 bytes at addr, a zero byte as '.'.
word show
    12 for
        dup c@ dup 0 == if drop 46 end putc 1 +
    end
    drop cr
end

word main
    16 alloc
    with buf in
        buf @ "abcdef" drop 3 memcpy puti cr buf @ == puti cr
        buf @ show
        buf @ 5 + "xyz" drop 0 memcpy 2drop
        buf @ show
        buf @ "0123456789" drop 10 memcpy 2drop
        # dst above src, overlapping: copies downwards
        buf @ 2 + buf @ 6 memmove
        buf @ show
        buf @ "0123456789" drop 10 memcpy 2drop
        # dst below src, overlapping: copies upwards
        buf @ buf @ 3 + 6 memmove
        buf @ show
        buf @ 4 + buf @ 0 memmove
        buf @ show
        buf @ 16 free
    end
    "hello" 108 indexof puti cr
    "hello" 104 indexof puti cr
    "hello" 111 indexof puti cr
    "hello" 122 indexof puti cr
    "" 104 indexof puti cr
    "hello" drop 2 108 indexof puti cr
    "hello" -1 indexof puti cr
    "a%b" 37 indexof puti cr
    0
end
