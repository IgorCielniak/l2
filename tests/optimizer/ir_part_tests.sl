import stdlib.sl

# Bytes, words and double words compared with numbers where they are loaded at
# -O3: numbers they can and can't hold, on both sides, signed and unsigned
# conditions, bits tested, and loads that extend the sign.

struct Part
    field b u8
    field w u16
    field d u32
    field sb i8
    field sw i16
    field sd i32
end

#say [* | n:int] -> [*]
word say puti 32 putc end

#test-b [* | p:Part] -> [* | n]
word test-b
    0
    let p:Part n in
        p.b@ 0 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 0 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 0 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        0 p.b@ == if n 5 * 2 + 1000003 % n! end
        p.b@ 0 band if n 11 bxor n! else n 1 + n! end
        p.b@ 1 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 1 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 1 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        1 p.b@ != if n 5 * 2 + 1000003 % n! end
        p.b@ 1 band if n 11 bxor n! else n 1 + n! end
        p.b@ 127 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 127 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 127 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        127 p.b@ < if n 5 * 2 + 1000003 % n! end
        p.b@ 127 band if n 11 bxor n! else n 1 + n! end
        p.b@ 128 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 128 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 128 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        128 p.b@ > if n 5 * 2 + 1000003 % n! end
        p.b@ 128 band if n 11 bxor n! else n 1 + n! end
        p.b@ 200 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 200 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 200 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        200 p.b@ <= if n 5 * 2 + 1000003 % n! end
        p.b@ 200 band if n 11 bxor n! else n 1 + n! end
        p.b@ 255 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 255 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 255 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        255 p.b@ >= if n 5 * 2 + 1000003 % n! end
        p.b@ 255 band if n 11 bxor n! else n 1 + n! end
        p.b@ 256 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 256 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 256 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        256 p.b@ u< if n 5 * 2 + 1000003 % n! end
        p.b@ 256 band if n 11 bxor n! else n 1 + n! end
        p.b@ 32767 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 32767 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 32767 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        32767 p.b@ u> if n 5 * 2 + 1000003 % n! end
        p.b@ 32767 band if n 11 bxor n! else n 1 + n! end
        p.b@ 65535 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 65535 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 65535 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        65535 p.b@ u<= if n 5 * 2 + 1000003 % n! end
        p.b@ 65535 band if n 11 bxor n! else n 1 + n! end
        p.b@ 65536 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 65536 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 65536 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        65536 p.b@ u>= if n 5 * 2 + 1000003 % n! end
        p.b@ 65536 band if n 11 bxor n! else n 1 + n! end
        p.b@ 2147483647 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 2147483647 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 2147483647 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        2147483647 p.b@ == if n 5 * 2 + 1000003 % n! end
        p.b@ 2147483647 band if n 11 bxor n! else n 1 + n! end
        p.b@ 2147483648 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 2147483648 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 2147483648 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        2147483648 p.b@ != if n 5 * 2 + 1000003 % n! end
        p.b@ 2147483648 band if n 11 bxor n! else n 1 + n! end
        p.b@ 4294967295 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 4294967295 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ 4294967295 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        4294967295 p.b@ < if n 5 * 2 + 1000003 % n! end
        p.b@ 4294967295 band if n 11 bxor n! else n 1 + n! end
        p.b@ -1 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ -1 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ -1 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        -1 p.b@ > if n 5 * 2 + 1000003 % n! end
        p.b@ -1 band if n 11 bxor n! else n 1 + n! end
        p.b@ -128 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ -128 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.b@ -128 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        -128 p.b@ <= if n 5 * 2 + 1000003 % n! end
        p.b@ -128 band if n 11 bxor n! else n 1 + n! end
        n
    end
end

#test-w [* | p:Part] -> [* | n]
word test-w
    0
    let p:Part n in
        p.w@ 0 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 0 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 0 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        0 p.w@ >= if n 5 * 2 + 1000003 % n! end
        p.w@ 0 band if n 11 bxor n! else n 1 + n! end
        p.w@ 1 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 1 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 1 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        1 p.w@ u< if n 5 * 2 + 1000003 % n! end
        p.w@ 1 band if n 11 bxor n! else n 1 + n! end
        p.w@ 127 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 127 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 127 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        127 p.w@ u> if n 5 * 2 + 1000003 % n! end
        p.w@ 127 band if n 11 bxor n! else n 1 + n! end
        p.w@ 128 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 128 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 128 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        128 p.w@ u<= if n 5 * 2 + 1000003 % n! end
        p.w@ 128 band if n 11 bxor n! else n 1 + n! end
        p.w@ 200 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 200 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 200 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        200 p.w@ u>= if n 5 * 2 + 1000003 % n! end
        p.w@ 200 band if n 11 bxor n! else n 1 + n! end
        p.w@ 255 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 255 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 255 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        255 p.w@ == if n 5 * 2 + 1000003 % n! end
        p.w@ 255 band if n 11 bxor n! else n 1 + n! end
        p.w@ 256 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 256 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 256 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        256 p.w@ != if n 5 * 2 + 1000003 % n! end
        p.w@ 256 band if n 11 bxor n! else n 1 + n! end
        p.w@ 32767 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 32767 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 32767 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        32767 p.w@ < if n 5 * 2 + 1000003 % n! end
        p.w@ 32767 band if n 11 bxor n! else n 1 + n! end
        p.w@ 65535 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 65535 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 65535 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        65535 p.w@ > if n 5 * 2 + 1000003 % n! end
        p.w@ 65535 band if n 11 bxor n! else n 1 + n! end
        p.w@ 65536 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 65536 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 65536 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        65536 p.w@ <= if n 5 * 2 + 1000003 % n! end
        p.w@ 65536 band if n 11 bxor n! else n 1 + n! end
        p.w@ 2147483647 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 2147483647 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 2147483647 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        2147483647 p.w@ >= if n 5 * 2 + 1000003 % n! end
        p.w@ 2147483647 band if n 11 bxor n! else n 1 + n! end
        p.w@ 2147483648 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 2147483648 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 2147483648 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        2147483648 p.w@ u< if n 5 * 2 + 1000003 % n! end
        p.w@ 2147483648 band if n 11 bxor n! else n 1 + n! end
        p.w@ 4294967295 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 4294967295 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ 4294967295 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        4294967295 p.w@ u> if n 5 * 2 + 1000003 % n! end
        p.w@ 4294967295 band if n 11 bxor n! else n 1 + n! end
        p.w@ -1 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ -1 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ -1 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        -1 p.w@ u<= if n 5 * 2 + 1000003 % n! end
        p.w@ -1 band if n 11 bxor n! else n 1 + n! end
        p.w@ -128 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ -128 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.w@ -128 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        -128 p.w@ u>= if n 5 * 2 + 1000003 % n! end
        p.w@ -128 band if n 11 bxor n! else n 1 + n! end
        n
    end
end

#test-d [* | p:Part] -> [* | n]
word test-d
    0
    let p:Part n in
        p.d@ 0 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 0 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 0 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        0 p.d@ == if n 5 * 2 + 1000003 % n! end
        p.d@ 0 band if n 11 bxor n! else n 1 + n! end
        p.d@ 1 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 1 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 1 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        1 p.d@ != if n 5 * 2 + 1000003 % n! end
        p.d@ 1 band if n 11 bxor n! else n 1 + n! end
        p.d@ 127 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 127 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 127 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        127 p.d@ < if n 5 * 2 + 1000003 % n! end
        p.d@ 127 band if n 11 bxor n! else n 1 + n! end
        p.d@ 128 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 128 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 128 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        128 p.d@ > if n 5 * 2 + 1000003 % n! end
        p.d@ 128 band if n 11 bxor n! else n 1 + n! end
        p.d@ 200 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 200 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 200 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        200 p.d@ <= if n 5 * 2 + 1000003 % n! end
        p.d@ 200 band if n 11 bxor n! else n 1 + n! end
        p.d@ 255 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 255 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 255 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        255 p.d@ >= if n 5 * 2 + 1000003 % n! end
        p.d@ 255 band if n 11 bxor n! else n 1 + n! end
        p.d@ 256 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 256 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 256 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        256 p.d@ u< if n 5 * 2 + 1000003 % n! end
        p.d@ 256 band if n 11 bxor n! else n 1 + n! end
        p.d@ 32767 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 32767 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 32767 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        32767 p.d@ u> if n 5 * 2 + 1000003 % n! end
        p.d@ 32767 band if n 11 bxor n! else n 1 + n! end
        p.d@ 65535 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 65535 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 65535 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        65535 p.d@ u<= if n 5 * 2 + 1000003 % n! end
        p.d@ 65535 band if n 11 bxor n! else n 1 + n! end
        p.d@ 65536 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 65536 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 65536 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        65536 p.d@ u>= if n 5 * 2 + 1000003 % n! end
        p.d@ 65536 band if n 11 bxor n! else n 1 + n! end
        p.d@ 2147483647 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 2147483647 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 2147483647 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        2147483647 p.d@ == if n 5 * 2 + 1000003 % n! end
        p.d@ 2147483647 band if n 11 bxor n! else n 1 + n! end
        p.d@ 2147483648 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 2147483648 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 2147483648 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        2147483648 p.d@ != if n 5 * 2 + 1000003 % n! end
        p.d@ 2147483648 band if n 11 bxor n! else n 1 + n! end
        p.d@ 4294967295 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 4294967295 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ 4294967295 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        4294967295 p.d@ < if n 5 * 2 + 1000003 % n! end
        p.d@ 4294967295 band if n 11 bxor n! else n 1 + n! end
        p.d@ -1 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ -1 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ -1 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        -1 p.d@ > if n 5 * 2 + 1000003 % n! end
        p.d@ -1 band if n 11 bxor n! else n 1 + n! end
        p.d@ -128 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ -128 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.d@ -128 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        -128 p.d@ <= if n 5 * 2 + 1000003 % n! end
        p.d@ -128 band if n 11 bxor n! else n 1 + n! end
        n
    end
end

#test-sb [* | p:Part] -> [* | n]
word test-sb
    0
    let p:Part n in
        p.sb@ 0 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 0 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 0 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        0 p.sb@ >= if n 5 * 2 + 1000003 % n! end
        p.sb@ 0 band if n 11 bxor n! else n 1 + n! end
        p.sb@ 1 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 1 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 1 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        1 p.sb@ u< if n 5 * 2 + 1000003 % n! end
        p.sb@ 1 band if n 11 bxor n! else n 1 + n! end
        p.sb@ 127 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 127 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 127 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        127 p.sb@ u> if n 5 * 2 + 1000003 % n! end
        p.sb@ 127 band if n 11 bxor n! else n 1 + n! end
        p.sb@ 128 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 128 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 128 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        128 p.sb@ u<= if n 5 * 2 + 1000003 % n! end
        p.sb@ 128 band if n 11 bxor n! else n 1 + n! end
        p.sb@ 200 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 200 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 200 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        200 p.sb@ u>= if n 5 * 2 + 1000003 % n! end
        p.sb@ 200 band if n 11 bxor n! else n 1 + n! end
        p.sb@ 255 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 255 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 255 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        255 p.sb@ == if n 5 * 2 + 1000003 % n! end
        p.sb@ 255 band if n 11 bxor n! else n 1 + n! end
        p.sb@ 256 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 256 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 256 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        256 p.sb@ != if n 5 * 2 + 1000003 % n! end
        p.sb@ 256 band if n 11 bxor n! else n 1 + n! end
        p.sb@ 32767 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 32767 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 32767 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        32767 p.sb@ < if n 5 * 2 + 1000003 % n! end
        p.sb@ 32767 band if n 11 bxor n! else n 1 + n! end
        p.sb@ 65535 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 65535 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 65535 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        65535 p.sb@ > if n 5 * 2 + 1000003 % n! end
        p.sb@ 65535 band if n 11 bxor n! else n 1 + n! end
        p.sb@ 65536 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 65536 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 65536 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        65536 p.sb@ <= if n 5 * 2 + 1000003 % n! end
        p.sb@ 65536 band if n 11 bxor n! else n 1 + n! end
        p.sb@ 2147483647 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 2147483647 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 2147483647 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        2147483647 p.sb@ >= if n 5 * 2 + 1000003 % n! end
        p.sb@ 2147483647 band if n 11 bxor n! else n 1 + n! end
        p.sb@ 2147483648 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 2147483648 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 2147483648 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        2147483648 p.sb@ u< if n 5 * 2 + 1000003 % n! end
        p.sb@ 2147483648 band if n 11 bxor n! else n 1 + n! end
        p.sb@ 4294967295 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 4294967295 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ 4294967295 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        4294967295 p.sb@ u> if n 5 * 2 + 1000003 % n! end
        p.sb@ 4294967295 band if n 11 bxor n! else n 1 + n! end
        p.sb@ -1 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ -1 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ -1 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        -1 p.sb@ u<= if n 5 * 2 + 1000003 % n! end
        p.sb@ -1 band if n 11 bxor n! else n 1 + n! end
        p.sb@ -128 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ -128 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sb@ -128 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        -128 p.sb@ u>= if n 5 * 2 + 1000003 % n! end
        p.sb@ -128 band if n 11 bxor n! else n 1 + n! end
        n
    end
end

#test-sw [* | p:Part] -> [* | n]
word test-sw
    0
    let p:Part n in
        p.sw@ 0 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 0 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 0 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        0 p.sw@ == if n 5 * 2 + 1000003 % n! end
        p.sw@ 0 band if n 11 bxor n! else n 1 + n! end
        p.sw@ 1 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 1 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 1 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        1 p.sw@ != if n 5 * 2 + 1000003 % n! end
        p.sw@ 1 band if n 11 bxor n! else n 1 + n! end
        p.sw@ 127 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 127 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 127 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        127 p.sw@ < if n 5 * 2 + 1000003 % n! end
        p.sw@ 127 band if n 11 bxor n! else n 1 + n! end
        p.sw@ 128 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 128 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 128 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        128 p.sw@ > if n 5 * 2 + 1000003 % n! end
        p.sw@ 128 band if n 11 bxor n! else n 1 + n! end
        p.sw@ 200 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 200 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 200 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        200 p.sw@ <= if n 5 * 2 + 1000003 % n! end
        p.sw@ 200 band if n 11 bxor n! else n 1 + n! end
        p.sw@ 255 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 255 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 255 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        255 p.sw@ >= if n 5 * 2 + 1000003 % n! end
        p.sw@ 255 band if n 11 bxor n! else n 1 + n! end
        p.sw@ 256 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 256 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 256 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        256 p.sw@ u< if n 5 * 2 + 1000003 % n! end
        p.sw@ 256 band if n 11 bxor n! else n 1 + n! end
        p.sw@ 32767 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 32767 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 32767 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        32767 p.sw@ u> if n 5 * 2 + 1000003 % n! end
        p.sw@ 32767 band if n 11 bxor n! else n 1 + n! end
        p.sw@ 65535 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 65535 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 65535 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        65535 p.sw@ u<= if n 5 * 2 + 1000003 % n! end
        p.sw@ 65535 band if n 11 bxor n! else n 1 + n! end
        p.sw@ 65536 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 65536 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 65536 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        65536 p.sw@ u>= if n 5 * 2 + 1000003 % n! end
        p.sw@ 65536 band if n 11 bxor n! else n 1 + n! end
        p.sw@ 2147483647 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 2147483647 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 2147483647 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        2147483647 p.sw@ == if n 5 * 2 + 1000003 % n! end
        p.sw@ 2147483647 band if n 11 bxor n! else n 1 + n! end
        p.sw@ 2147483648 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 2147483648 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 2147483648 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        2147483648 p.sw@ != if n 5 * 2 + 1000003 % n! end
        p.sw@ 2147483648 band if n 11 bxor n! else n 1 + n! end
        p.sw@ 4294967295 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 4294967295 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ 4294967295 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        4294967295 p.sw@ < if n 5 * 2 + 1000003 % n! end
        p.sw@ 4294967295 band if n 11 bxor n! else n 1 + n! end
        p.sw@ -1 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ -1 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ -1 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        -1 p.sw@ > if n 5 * 2 + 1000003 % n! end
        p.sw@ -1 band if n 11 bxor n! else n 1 + n! end
        p.sw@ -128 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ -128 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sw@ -128 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        -128 p.sw@ <= if n 5 * 2 + 1000003 % n! end
        p.sw@ -128 band if n 11 bxor n! else n 1 + n! end
        n
    end
end

#test-sd [* | p:Part] -> [* | n]
word test-sd
    0
    let p:Part n in
        p.sd@ 0 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 0 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 0 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        0 p.sd@ >= if n 5 * 2 + 1000003 % n! end
        p.sd@ 0 band if n 11 bxor n! else n 1 + n! end
        p.sd@ 1 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 1 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 1 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        1 p.sd@ u< if n 5 * 2 + 1000003 % n! end
        p.sd@ 1 band if n 11 bxor n! else n 1 + n! end
        p.sd@ 127 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 127 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 127 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        127 p.sd@ u> if n 5 * 2 + 1000003 % n! end
        p.sd@ 127 band if n 11 bxor n! else n 1 + n! end
        p.sd@ 128 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 128 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 128 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        128 p.sd@ u<= if n 5 * 2 + 1000003 % n! end
        p.sd@ 128 band if n 11 bxor n! else n 1 + n! end
        p.sd@ 200 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 200 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 200 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        200 p.sd@ u>= if n 5 * 2 + 1000003 % n! end
        p.sd@ 200 band if n 11 bxor n! else n 1 + n! end
        p.sd@ 255 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 255 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 255 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        255 p.sd@ == if n 5 * 2 + 1000003 % n! end
        p.sd@ 255 band if n 11 bxor n! else n 1 + n! end
        p.sd@ 256 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 256 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 256 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        256 p.sd@ != if n 5 * 2 + 1000003 % n! end
        p.sd@ 256 band if n 11 bxor n! else n 1 + n! end
        p.sd@ 32767 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 32767 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 32767 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        32767 p.sd@ < if n 5 * 2 + 1000003 % n! end
        p.sd@ 32767 band if n 11 bxor n! else n 1 + n! end
        p.sd@ 65535 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 65535 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 65535 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        65535 p.sd@ > if n 5 * 2 + 1000003 % n! end
        p.sd@ 65535 band if n 11 bxor n! else n 1 + n! end
        p.sd@ 65536 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 65536 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 65536 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        65536 p.sd@ <= if n 5 * 2 + 1000003 % n! end
        p.sd@ 65536 band if n 11 bxor n! else n 1 + n! end
        p.sd@ 2147483647 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 2147483647 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 2147483647 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        2147483647 p.sd@ >= if n 5 * 2 + 1000003 % n! end
        p.sd@ 2147483647 band if n 11 bxor n! else n 1 + n! end
        p.sd@ 2147483648 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 2147483648 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 2147483648 == if n 3 * 1 + 1000003 % n! else n 7 + n! end
        2147483648 p.sd@ u< if n 5 * 2 + 1000003 % n! end
        p.sd@ 2147483648 band if n 11 bxor n! else n 1 + n! end
        p.sd@ 4294967295 != if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 4294967295 < if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ 4294967295 > if n 3 * 1 + 1000003 % n! else n 7 + n! end
        4294967295 p.sd@ u> if n 5 * 2 + 1000003 % n! end
        p.sd@ 4294967295 band if n 11 bxor n! else n 1 + n! end
        p.sd@ -1 <= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ -1 >= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ -1 u< if n 3 * 1 + 1000003 % n! else n 7 + n! end
        -1 p.sd@ u<= if n 5 * 2 + 1000003 % n! end
        p.sd@ -1 band if n 11 bxor n! else n 1 + n! end
        p.sd@ -128 u> if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ -128 u<= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        p.sd@ -128 u>= if n 3 * 1 + 1000003 % n! else n 7 + n! end
        -128 p.sd@ u>= if n 5 * 2 + 1000003 % n! end
        p.sd@ -128 band if n 11 bxor n! else n 1 + n! end
        n
    end
end

word main
    Part.size alloc
    let p:Part in
        0 p.b! 0 p.w! 0 p.d! 0 p.sb! 0 p.sw! 0 p.sd!
        p test-b say p test-w say p test-d say p test-sb say p test-sw say p test-sd say cr
        1 p.b! 1 p.w! 1 p.d! 1 p.sb! 1 p.sw! 1 p.sd!
        p test-b say p test-w say p test-d say p test-sb say p test-sw say p test-sd say cr
        127 p.b! 127 p.w! 127 p.d! 127 p.sb! 127 p.sw! 127 p.sd!
        p test-b say p test-w say p test-d say p test-sb say p test-sw say p test-sd say cr
        128 p.b! 128 p.w! 128 p.d! 128 p.sb! 128 p.sw! 128 p.sd!
        p test-b say p test-w say p test-d say p test-sb say p test-sw say p test-sd say cr
        200 p.b! 200 p.w! 200 p.d! 200 p.sb! 200 p.sw! 200 p.sd!
        p test-b say p test-w say p test-d say p test-sb say p test-sw say p test-sd say cr
        255 p.b! 255 p.w! 255 p.d! 255 p.sb! 255 p.sw! 255 p.sd!
        p test-b say p test-w say p test-d say p test-sb say p test-sw say p test-sd say cr
        32767 p.b! 32767 p.w! 32767 p.d! 32767 p.sb! 32767 p.sw! 32767 p.sd!
        p test-b say p test-w say p test-d say p test-sb say p test-sw say p test-sd say cr
        32768 p.b! 32768 p.w! 32768 p.d! 32768 p.sb! 32768 p.sw! 32768 p.sd!
        p test-b say p test-w say p test-d say p test-sb say p test-sw say p test-sd say cr
        65535 p.b! 65535 p.w! 65535 p.d! 65535 p.sb! 65535 p.sw! 65535 p.sd!
        p test-b say p test-w say p test-d say p test-sb say p test-sw say p test-sd say cr
        2147483647 p.b! 2147483647 p.w! 2147483647 p.d! 2147483647 p.sb! 2147483647 p.sw! 2147483647 p.sd!
        p test-b say p test-w say p test-d say p test-sb say p test-sw say p test-sd say cr
        2147483648 p.b! 2147483648 p.w! 2147483648 p.d! 2147483648 p.sb! 2147483648 p.sw! 2147483648 p.sd!
        p test-b say p test-w say p test-d say p test-sb say p test-sw say p test-sd say cr
        4294967295 p.b! 4294967295 p.w! 4294967295 p.d! 4294967295 p.sb! 4294967295 p.sw! 4294967295 p.sd!
        p test-b say p test-w say p test-d say p test-sb say p test-sw say p test-sd say cr
        p Part.size free
    end
    0
end
