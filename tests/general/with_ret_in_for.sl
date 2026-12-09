import stdlib.sl

# A `ret` out of a for loop inside a `with` block: the block's end takes
# the loop's counter off the return stack with the frame, so a caller's
# own loop reads its counter after the call, and r13 is where it was.

# -- addr: r13, the return stack's top
:asm rsp@ {
    sub r12, 8
    mov [r12], r13
} ;

#has [* | x] -> [* | flag]
word has
    with g in
        5 for r@ g @ == if 1 ret end end
        0
    end
end

#count [*] -> [* | n]
word count
    0 8 for r@ has + end
end

word main
    count puti cr
    3 has puti cr
    9 has puti cr
    rsp@ 3 has drop rsp@ swap - puti cr
    rsp@ 9 has drop rsp@ swap - puti cr
    0
end
