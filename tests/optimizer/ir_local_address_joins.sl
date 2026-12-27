import stdlib.sl

# A local's address kept on the stack across an if, a match and a loop
# (the words in the SSA form under -O3).

#pick_store [* | x] -> [* | y]
word pick_store
    0 with x n in
        n x @ 0 < if 7 else x @ 2 * end !
        n n @ x @ match [0] => 100 [1 | 2] => 200 [_] => 300 end + !
        n n @ 0 4 for r@ + end + !
        n @
    end
end noinline

#count_pct [*, addr | len] -> [* | n]
word count_pct
    0 0 with a l i n in
        while i @ l @ < do
            a @ i @ + u8@ 37 == if
                n n @ a @ i @ + 1 + u8@ 115 == if 2 else 1 end + !
            end
            i i @ 1 + !
        end
        n @
    end
end noinline

word main
    -5 pick_store puti cr
    0 pick_store puti cr
    1 pick_store puti cr
    9 pick_store puti cr
    "a %s b %d %%" count_pct puti cr
    0
end
