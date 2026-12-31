import stdlib.sl
import lang/short_circuit.sl

# Insertion sort of 20000 pseudo-random cells (an LCG), then a checksum.
[*, buf:ptr | n:int] -> [*]
word fill
    let buf n in
        12345
        n for
            1103515245 * 12345 + 2147483647 band
            dup 1000000 % buf n r@ - 8 * + swap !
        end
        drop
    end
end

[*, buf:ptr | n:int] -> [*]
word isort
    let buf n in
        1 while dup n < do                                          # i
            dup 8 * buf + @                                         # i key
            over 1 -                                                  # i key j
            while dup 0 >= and-if dup 8 * buf + @ 2 pick > end do
                dup 8 * buf + @ over 1 + 8 * buf + swap !         # a[j+1] = a[j]
                1 -
            end
            1 + 8 * buf + swap !                                    # a[j+1] = key
            1 +
        end
        drop
    end
end

[*, buf:ptr | n:int] -> [* | any]
word checksum
    let buf n in
        0 n for buf n r@ - 8 * + @ n r@ - * + end
    end
end

word main
    20000 dup 8 * alloc swap
    let buf n in
        buf n fill
        buf n isort
        buf n checksum puti cr
        buf n 8 * free
    end
    0
end
