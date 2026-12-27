import stdlib.sl

# Sieve of Eratosthenes over 20 million bytes, three times; prints the
# number of primes below 20 million.
[*, n:int | buf:ptr] -> [* | any]
word sieve
    let n buf in
        n for buf r@ 1 - + 1 u8! end
        buf 0 u8!  buf 1 + 0 u8!
        2
        begin
            dup dup * n >= if drop break end
            dup buf + u8@ if
                dup dup *
                begin
                    dup n >= if drop break end
                    dup buf + 0 u8!
                    over +
                again
            end
            1 +
        again
        0 n for buf r@ 1 - + u8@ + end
    end
end

word main
    20000000 dup alloc
    let n b in
        0 3 for drop n b sieve end puti cr
        b n free
    end
    0
end
