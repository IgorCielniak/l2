import stdlib.sl
import float.sl
import arr.sl

# The product of two 400 x 400 matrices of doubles: a sum of products in a
# register or not; it prints the bits of three of them
# (tools/bench/c/matmul.c is the same program in C).
const N 400

#at [*, m, i | j] -> [* | p]
word at swap N * + 8 * + end

#fill [*, m | k:float] -> [*]
word fill
    let m k in
        N upto
            let i in
                N upto
                    let j in
                        m i j at i j - int>float k f* i j + int>float f+ !
                    end
                end
            end
        end
    end
end

#product [*, c, a | b] -> [*]
word product
    let c a b in
        N upto
            let i in
                N upto
                    let j in
                        c i j at 0.0
                        0 while dup N < do
                            swap over a i rot at @
                            2 pick b swap j at @
                            f* f+ swap 1 +
                        end drop
                        !
                    end
                end
            end
        end
    end
end

word main
    N N * 8 * dup alloc over alloc 2 pick alloc
    let size a b c in
        a 0.5 fill b 0.25 fill
        c a b product
        c 0 0 at @ puti 32 putc c 17 311 at @ puti 32 putc c N 1 - dup at @ puti cr
        a size free b size free c size free
    end
    0
end
