import stdlib.sl

# A loop whose value after a call's flag (i = e + 1) is the same on both
# sides of the if: -O3 moves it above the branch, and must not put it
# between the call and the flag it returns.

# 1 when the line (a, n) starts with "x" (n >= 1).
word starts-x?
    with a n in
        n @ 1 < if 0 ret end
        a @ c@ 'x' ==
    end
end noinline

# The number of the first line starting with x (0: none).
word find-x
    0 0
    with ta tn found ln in
        0
        with i in
            while i @ tn @ < found @ 0 == and do
                i @
                while dup tn @ < if ta @ over + c@ '\n' != else 0 end do 1 + end
                with e in
                    ln ln @ 1 + !
                    ta @ i @ + e @ i @ - starts-x? if found ln @ ! end
                    i e @ 1 + !
                end
            end
        end
        found @
    end
end

word main
    "ab\ncd\nxy\nz" find-x puti cr
    "ab\ncd" find-x puti cr
    0
end
