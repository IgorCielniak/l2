# bitset.sl on sets of random sizes: the combining words on two sets of different sizes (cells past the shorter one
# and the bits of a cell past the last number too), the counts and the walks, as a hash
import stdlib.sl
import bitset.sl
import rand.sl
import hash.sl
[*, r:ptr | n:int] -> [* | bs:ptr]
word some
    let r n in
        n bitset_new n 0 > if r 4 rng_below let k in n k * 2 / for r n rng_below bitset_add end end end
    end
end
[*, h:int | bs:ptr] -> [* | h:int]
word seen
    let bs in
        bs bs bitset_len 63 + 64 / 1 + 8 * fnv1a64 bxor bs bitset_count + 1099511628211 *
        -3 while bs swap bitset_next dup 0 >= do dup rot + 31 * swap 1 + end drop
        bs bs bitset_len bitset_next + bs bs bitset_len 1 - bitset_next +
    end
end
wrapping
word main
    RNG_SIZE alloc 3 xs64_init let r in
        0 2000 for t in
            r t 10 % 0 == if 3000 else 200 end rng_below r over 3 + 2 * rng_below t 3 % 0 == if drop dup end
            let n m in
                r n some r m some let a b in
                    a seen b seen
                    t 3 % let w in a b w 0 == if bitset_union elif w 1 == if bitset_intersect else bitset_subtract end drop end
                    a seen b seen
                    a bitset_free b bitset_free
                end
            end
        end
        putu cr
        r RNG_SIZE free
    end
    0
end
