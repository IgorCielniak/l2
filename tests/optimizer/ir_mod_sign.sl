import stdlib.sl
import lang/gvars.sl

# A remainder alone by a constant that is no power of two, of a dividend that
# may be below 0: the constant is taken from the dividend beside the
# multiplication.  Against the processor's own division, whose divisor is
# known only when it runs; the dividend dead after it, used after it, from
# memory, and with a multiplier above 2^63 (7).

[*, n:int | d:int] -> [* | r:int]
word slow % end noinline

[* | n:int] -> [* | r:int]
word m3 3 % end noinline
[* | n:int] -> [* | r:int]
word m7 7 % end noinline
[* | n:int] -> [* | r:int]
word m10 10 % end noinline
[* | n:int] -> [* | r:int]
word m13 13 % end noinline
[* | n:int] -> [* | r:int]
word m1000 1000 % end noinline
[* | n:int] -> [* | r:int]
word mbig 2147483647 % end noinline
[* | n:int] -> [* | r:int]
word mover 2147483659 % end noinline
[* | n:int] -> [* | r:int]
word mneg -13 % end noinline

# (the dividend is used afterwards)
[* | n:int] -> [*, n:int | r:int]
word kept dup 7 % end noinline

# (from memory, and more values than registers)
global held
[* | n:int] -> [* | r:int]
word many
    dup held!
    let a in
        a 1 + a 2 + a 3 + a 4 + a 5 + a 6 + a 7 + a 8 +
        let b c d e f g h i in
            b 11 % c 11 % + d 11 % + e 11 % + f 11 % + g 11 % + h 11 % + i 11 % +
            held @ 11 % + b c bxor d bxor e bxor f bxor g bxor h bxor i bxor +
        end
    end
end noinline wrapping
[* | n:int] -> [* | r:int]
word many_slow
    11 let a k in
        a 1 + k slow a 2 + k slow + a 3 + k slow + a 4 + k slow + a 5 + k slow + a 6 + k slow + a 7 + k slow + a 8 + k slow +
        a k slow + a 1 + a 2 + bxor a 3 + bxor a 4 + bxor a 5 + bxor a 6 + bxor a 7 + bxor a 8 + bxor +
    end
end noinline wrapping

global wrong
[*, n:int, got:int | d:int] -> [*]
word check
    let n got d in
        n d slow got != if 1 wrong+! n puti " % " puts d puti " gave " puts got puti cr end
    end
end

[* | n:int] -> [*]
word all
    let n in
        n n m3 3 check
        n n m7 7 check
        n n m10 10 check
        n n m13 13 check
        n n m1000 1000 check
        n n mbig 2147483647 check
        n n mover 2147483659 check
        n n mneg -13 check
        n kept swap n != if 1 wrong+! end n swap 7 check
        n many n many_slow != if 1 wrong+! "many " puts n puti cr end
    end
end

# (in a loop, as its own next dividend)
[* | n:int] -> [* | n:int]
word chain 1000 for dup 3 * 7 + swap 13 % bxor 5 - neg end end
wrapping

word main
    0
    81 for i in i 40 - all end
    64 for i in 1 i shl dup all dup neg all 1 - all end
    88172645463325252 20000 for dup 13 shl bxor dup 7 shr bxor dup 17 shl bxor dup all end drop
    5 chain puti cr -5 chain puti cr
    wrong@ puti cr
end
wrapping
