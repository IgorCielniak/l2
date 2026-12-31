import stdlib.sl
import lang/short_circuit.sl

# A loop whose value after a call's flag (i = e + 1) is the same on both
# sides of the if: -O3 moves it above the branch, and must not put it
# between the call and the flag it returns.

# 1 when the line (a, n) starts with "x" (n >= 1).
word starts-x?
    let a n in
        n 1 < if 0 ret end
        a u8@ 'x' ==
    end
end noinline

# The number of the first line starting with x (0: none).
word find-x
    0 0
    let ta tn found ln in
        0
        let i in
            while i tn < found 0 == and do
                i
                while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
                let e in
                    1 ln+!
                    ta i + e i - starts-x? if ln found! end
                    e 1 + i!
                end
            end
        end
        found
    end
end

word main
    "ab\ncd\nxy\nz" find-x puti cr
    "ab\ncd" find-x puti cr
    0
end
