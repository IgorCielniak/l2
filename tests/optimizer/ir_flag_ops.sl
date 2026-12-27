import stdlib.sl

# Flags kept as values at -O3: joined in their bytes, compared with memory,
# and asked by a branch after other work; and x / 2^s in x's own register.

#joined [*, a, b | c] -> [* | r]
word joined
    let a b c in
        a 3 == b 4 < bor c 0 != band
        a b == c 9 > bxor 2 * +
        # (what a flag is joined with is no flag)
        a b 3 == band 4 * +
        a 256 * c 2 > bor 8 * +
        a 511 bxor b c < bxor +
        # (a flag used twice)
        b 1 == let f in f c 5 == bor 1000 * f 2000 * + + end
    end
end

#asked [*, p | n] -> [* | r]
# Each compare is asked by a branch after loads, stores and sums.
word asked
    0 0 let p n s i in
        while i n < do
            p i + u8@ let ch in
                ch 'c' == p i + 1 + u8@ let f d in
                    f if s d + s! else s 1 + s! end
                end
                ch 100 > ch 7 + let f e in f if s e + s! else s e - s! end end
                p i + u8@ 'e' == p i + 'z' u8! p i + u8@ let f z in
                    f if s z + s! else s 3 bxor s! end
                end
                p i + ch u8!
            end
            i 1 + i!
        end
        s
    end
end

#compared [*, p | k] -> [* | r]
# Loads whose compare is a value: a signed byte's, a dword's, a cell's; the
# number too wide for the memory read; a store between.
word compared
    let p k in
        p u8@ 200 > 1 *
        p i32@ 0 < 2 * +
        p @ k < 4 * +
        k p @ < 8 * +
        p u8@ 300 < 16 * +
        p i32@ 0xffffffff == 32 * +
        p @ p 1 ! 1 == 64 * +
        p @ 1 == 128 * +
        k p @ == if 256 + end
        p @ dup 1 == swap 2 < + 512 * +
    end
end

#read-once [*, p | k] -> [* | r]
# Each cell of p is read once, by a compare or beside one.
word read-once
    let p k in
        k p @ < p 8 + @ k < 2 * + k p 16 + @ >= 4 * +
        p 24 + u8@ k == 8 * + k p 32 + u8@ > 16 * + p 40 + u8@ 200 < 32 * +
        p 48 + @ 7 * p 56 + u8@ 3 < band 64 * +
        p 64 + @ 7 * p 72 + @ k < bor 1024 * +
        p 80 + @ 2 == p 88 + @ 1 == let g f in g f bor f 10 * + end 65536 * +
        p 96 + @ 2 == p 104 + @ 1 == let g f in g f band f 10 * + end 4194304 * +
    end
end

#halved [* | x] -> [* | r]
word halved
    let x in
        x 2 / x 8 / + x 1024 / bxor x -4 / +
        x 3 + 2 / 16 / 2 / + x 5 * 4 / 8 / -
    end
end
wrapping

#called [* | x] -> [* | r]
word called
    dup 3 % 0 == if 7 + else 2 * end 1023 band
end

#across [*, a, b | n] -> [* | r]
# A compare before a call, asked after it.
word across
    0 let a b n s in
        while n 0 > do
            a b < a called let f c in f if c b + b! else b c - b! end end
            b 5 == n called let f c in f if s c + s! else s c bxor s! end end
            a 1 + a! n 1 - n!
        end
        s b +
    end
end

#all-joined [*] -> [* | r]
word all-joined
    0 0 0 let s a b in
        while a 7 < do
            0 b!
            while b 7 < do
                13 for r@ 1 - let c in a b c joined s 31 * + 16777215 band s! end end
                b 1 + b!
            end
            a 1 + a!
        end
        s
    end
end

word main
    all-joined puti cr
    "the quick decoder accepts each excellent coffee cup "
    dup alloc over
    let a n b m in
        b a n memcpy 2drop
        b n 1 - asked puti cr
        b m free
    end
    64 alloc
    let p in
        p -1 ! p 5 compared puti cr
        p 5 ! p 5 compared puti cr
        p 1 ! p 0 compared puti cr
        p 201 ! p 300 compared puti cr
        p 0x80000000 ! p -7 compared puti cr
        p 64 free
    end
    128 alloc
    let p in
        8 for
            r@ 16 for dup r@ * r@ 7 * bxor 7 band 256 * over r@ + 3 band + p r@ 1 - 8 * + swap ! end drop
            p 2 read-once puti cr p 257 read-once puti cr
        end
        16 for p r@ 1 - 8 * + r@ 5 % 256 * r@ 3 band + ! end
        p 1 read-once puti cr
        p 128 free
    end
    0 41 for r@ 21 - 37 * halved + end puti cr
    -9223372036854775807 halved puti cr 9223372036854775807 4 / halved puti cr
    -1 halved puti cr -8 halved puti cr -7 halved puti cr 7 halved puti cr
    3 40 25 across puti cr
    0
end
