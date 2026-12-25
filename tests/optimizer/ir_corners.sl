import stdlib.sl

# Corners of -O3's transformations that random programs found, each with
# what it once gave wrongly.  (tools/l2tests/test_codegen.sl also builds
# this with few registers.)

#far [* | x] -> [* | y]
# A match whose values are more than 2^63 apart: no jump table.
word far
    match
        [7] => 1
        [9223372036854775807] => 2
        [65535] => 3
        [-7] => 4
        [3] => 5
        [_] => 6
    end
end noinline

#far-loop [* | x] -> [* | y]
word far-loop
    0 let x r in
        6 for i in
            x i + match
                [7] => 1 r!
                [9223372036854775807] => r 5 + r!
                [65535] => 3 r!
                [-7] => r 100 + r!
                [8 | -2] => r 10 * r!
                [3] => r 1 bxor r!
            end
        end
        r
    end
end noinline wrapping

#zero [*, a, b | c] -> [* | 0]
word zero
    let a b c in 0 end
end noinline

#slots [*, a, b | x] -> [*, 1, 0 | r]
# A value kept in the frame, across calls, in the slot of the value a
# branch's moves write before the branch.
word slots
    let x in
        -4 2 let v w r in
            1 let k l in
                4 for i in
                    1 for
                        45 putc
                        i 1 let a b in end
                    end
                    v k 1 zero r!
                    46 putc
                end
                46 putc
            end
            1 0 0 if end r
        end
    end
end

word main
    7 for r@ far puti end -7 far puti 65535 far puti 9223372036854775807 far puti 9223372036854775806 far puti cr
    7 far-loop puti 32 putc -9 far-loop puti 32 putc 9223372036854775802 far-loop puti 32 putc 65530 far-loop puti cr
    3 4 5 slots puti puti puti cr
    0
end
