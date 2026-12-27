import stdlib.sl

# What --profile-use l2prof.out changes in the SSA form (-O3): a larger word
# copied into the place the program was found in, loops of one block that
# count by 1 unrolled (up to a limit, up to a value it is not, down), a block
# never run written after the others. With an argument it runs long enough
# to be sampled; test_optimizer_mutation builds it with that profile.

#mix [*, a, b | c] -> [* | r]
word mix
    let a b c in
        a b bxor 13 shl c + 7 * dup 11 shr bxor
        b c bxor 17 shl a + 5 * dup 13 shr bxor
        a c + 3 * dup 5 shr bxor + +
        dup 7 band 3 == if a + else b - end
        dup 31 band 9 == if c 3 * + else a 9 / + end
        dup 15 band 5 == if b 11 * + end
    end
end

#mixes [* | n] -> [* | s]
word mixes 0 swap for r@ 7 r@ 3 + mix + end end noinline

#sum [*, a | n] -> [* | s]
word sum
    0 0
    with a n i s in
        while i @ n @ < do
            s s @ a @ i @ 8 * + @ + !
            i i @ 1 + !
        end
        s @ i @ +
    end
end noinline

#fill [*, a | n] -> [*]
word fill
    0
    with a n i in
        begin
            a @ i @ 8 * + i @ 3 * i @ bxor !
            i i @ 1 + !
            i @ n @ == if break end
        again
    end
end noinline

#bytes [*, a | n] -> [* | s]
word bytes
    let a n in 0 n for a r@ + u8@ + end end
end noinline

#odd [*, a | n] -> [* | s]
# (its middle clause is never taken)
word odd
    0 0
    with a n i s in
        while i @ n @ < do
            a @ i @ 8 * + @
            dup 0 < if
                puti cr
                s s @ 100 * i @ - 7 / !
                i i @ 2 * !
                s @ puti cr
            else
                s @ 3 * + 1000003 % s swap !
            end
            i i @ 1 + !
        end
        s @
    end
end noinline

word main
    argc 1 > if 25000 else 1 end
    1024 8 * alloc
    let rounds a in
        a 1000 fill
        rounds for a 1000 fill end
        0 rounds 2 * for drop a 1000 sum end puti cr
        0 rounds for drop a 3000 bytes end puti cr
        0 rounds for drop a 1000 odd end puti cr
        0 rounds for drop 1000 mixes end puti cr
        11 for a r@ 1 - sum puti cr end
        11 for a r@ fill a r@ sum a r@ bytes + puti cr end
        a 0 sum puti cr
        a 0 bytes puti cr
        1 2 3 mix puti cr
        a 1024 8 * free
    end
    0
end
