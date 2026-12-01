import stdlib.sl

# Sieve of Eratosthenes over 20 million bytes, three times; prints the
# number of primes below 20 million.
word sieve
    with n buf in
        n @ for buf @ r@ 1 - + 1 c! end
        buf @ 0 c!  buf @ 1 + 0 c!
        2
        begin
            dup dup * n @ >= if drop break end
            dup buf @ + c@ if
                dup dup *
                begin
                    dup n @ >= if drop break end
                    dup buf @ + 0 c!
                    over +
                again
            end
            1 +
        again
        0 n @ for buf @ r@ 1 - + c@ + end
    end
end

word main
    20000000 dup alloc
    with n b in
        0 3 for drop n @ b @ sieve end puti cr
        b @ n @ free
    end
    0
end
