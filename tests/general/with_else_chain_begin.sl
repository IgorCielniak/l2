import stdlib.sl

# An else-chain written on one line inside a `begin ... again` loop in a
# `with` block: with one `end` per block it is nested blocks, with one
# `end` it is a chain (a `begin` takes no `end`: the `with` found its own
# `end` where the parser does).

#split [* | x] -> [* | y]
word split
    with v in
        0 0 begin 1 + dup 4 > if break end >r v @ dup 0 > if dup 10 % + else dup -5 > if dup 10 % - end end + r> again drop
    end
end

#chain [* | x] -> [* | y]
word chain
    with v in
        0 0 begin 1 + dup 3 > if break end >r v @ dup 0 > if 1 else dup -5 > if 2 else 3 end + + r> again drop
    end
end

#nested [* | x] -> [* | y]
word nested
    with v in
        0 2 for 0 begin 1 + dup 4 > if break end >r v @ 0 < if 1 + else v @ 0 == if 2 + end end r> again drop end
    end
end

word main
    7 split puti 32 putc -3 split puti 32 putc -9 split puti cr
    7 chain puti 32 putc -3 chain puti 32 putc -9 chain puti cr
    -1 nested puti 32 putc 0 nested puti 32 putc 1 nested puti cr
    0
end
