# A number times a power of two is shifted; the same number as multiplied.
import stdlib.sl

[*, x:int, y:int | p:ptr] -> [*]
word times
    let x y p in
        p x 16 * !
        p 8 + y 4096 * x + !
        p 16 + x y + 1073741824 * y 32 * + !
        p 24 + p @ 64 * !
        p 32 + y 128 * x 128 * - !
    end
end noinline

[* | p:ptr] -> [*]
word show let p in 5 for i in p i 8 * + @ puti cr end end end

word main
    40 alloc
    let p in
        5 -3 p times p show
        0x7fffffffffffffff 0x123456789abcdef1 p times p show
        p 40 free
    end
    0
end
