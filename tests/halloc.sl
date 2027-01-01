import ../stdlib/debug.sl
import ../stdlib/hma.sl

word main
    64 alloc dup >r

    # A
    32 halloc dup r@ swap ! drop

    # B (over 536 bytes: what is freed of it is merged and cut at once)
    1300 halloc dup r@ 8 + swap ! drop
    r@ 8 + @ hfree

    # D (split)
    600 halloc dup r@ 16 + swap ! drop
    r@ 16 + @ r@ 8 + @ == "split reuse" rot assert_msg

    # E (remainder)
    600 halloc dup r@ 24 + swap ! drop
    r@ 24 + @ r@ 16 + @ 616 + == "split remainder" rot assert_msg

    # free D/E
    r@ 16 + @ hfree
    r@ 24 + @ hfree

    # F (coalesce)
    1300 halloc dup r@ 32 + swap ! drop
    r@ 32 + @ r@ 8 + @ == "coalesce reuse" rot assert_msg
    r@ 32 + @ hfree

    # small ones are kept: the one freed last is the next of its size, and
    # one of another size is another block
    40 halloc 40 halloc 48 halloc let a b c in
        a hfree b hfree
        56 halloc dup a != over b != and "another size" rot assert_msg hfree
        40 halloc dup b == "kept, the last one first" rot assert_msg
        33 halloc dup a == "kept, of its size" rot assert_msg
        halloc_count 4 == "the kept ones are not counted" rot assert_msg
        hfree hfree c hfree
    end

    # realloc test
    32 halloc dup r@ 40 + swap ! drop
    r@ 40 + @ dup 111 ! dup 8 + 222 ! drop

    r@ 40 + @ 64 hrealloc dup r@ 40 + swap ! drop
    r@ 40 + @ @ 111 == "realloc grow v0" rot assert_msg
    r@ 40 + @ 8 + @ 222 == "realloc grow v1" rot assert_msg

    r@ 40 + @ 16 hrealloc dup r@ 40 + swap ! drop
    r@ 40 + @ @ 111 == "realloc shrink v0" rot assert_msg
    r@ 40 + @ 8 + @ 222 == "realloc shrink v1" rot assert_msg
    r@ 40 + @ hfree

    # free A
    r@ @ hfree

    r@ 64 free
    rdrop
end
