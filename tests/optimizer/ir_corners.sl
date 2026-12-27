import stdlib.sl

# Corners of -O3's transformations that random programs found, each with
# what it once gave wrongly.  (tools/l2tests/test_codegen.sl also builds
# this with few registers.)

# A match whose values are more than 2^63 apart: no jump table.
[* | int] -> [* | y:int]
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

[* | int] -> [* | y:int]
word far-loop
    0 let x r in
        6 for i in
            x i + match
                [7] => 1 r!
                [9223372036854775807] => 5 r+!
                [65535] => 3 r!
                [-7] => 100 r+!
                [8 | -2] => r 10 * r!
                [3] => r 1 bxor r!
            end
        end
        r
    end
end noinline wrapping

[*, a:int, b:int | c:int] -> [* | int]
word zero
    let a b c in 0 end
end noinline

# A value kept in the frame, across calls, in the slot of the value a
# branch's moves write before the branch.
[*, a:int, b:int | int] -> [*, any, any | r:int]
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

# the loop's value kept for the code after it, which has a frame and moves it
# to a register of its own there, and set again for the next round
word least let c x y z w in y z < end end
word grade
    let t p in
        -16 28 let i s in
            i 15 band match
                [0] => s s 2 p p least t!
            end
            t 100 / t i 7 band 1 + % >=
        end
    end
end
word kept
    let v p in
        v v let a b in
            5 for
                b v!
                0 let j in while j 1 < do 1 j+!
                    j 15 band 4 + match
                        [127] => j b!
                        [5 | 2147483648] => 1 v!
                    end
                end end
            end
            v p 2 + grade puti
            v sext16
        end
    end
end noinline

word main
    7 for r@ far puti end -7 far puti 65535 far puti 9223372036854775807 far puti 9223372036854775806 far puti cr
    7 far-loop puti 32 putc -9 far-loop puti 32 putc 9223372036854775802 far-loop puti 32 putc 65530 far-loop puti cr
    3 4 5 slots puti puti puti cr
    7 10 kept puti cr
    0
end
