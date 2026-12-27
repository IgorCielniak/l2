import stdlib.sl

# Calls of pure words in the SSA form (-O3): two with the same arguments
# are one, and one a loop repeats is made once before it, when the loop is
# sure to make it: the loop that may run no times, and the one that writes
# before it, keep theirs (a division by 0 there would come too early).

[*, a:int | b:int] -> [* | c:int]
word gcd
    while dup 0 != do swap over % end drop
end pure noinline

[*, a:int | b:int] -> [* | any]
word dm 2dup / >r % r> + end pure noinline

[*, a:int | b:int] -> [* | c:any]
word twice
    let a b in a b gcd a b gcd 10 * + end
end noinline

[*, a:int, b:int | n:int] -> [* | s:any]
word sum
    let a b n in 0 n 1 + for a b dm + end end
end noinline

[*, a:int, b:int | n:int] -> [* | s:any]
word nested
    let a b n in 0 n for 3 for a b dm + end end end
end noinline

[*, a:int, b:int | n:int] -> [* | s:any]
word maybe
    let a b n in 0 n for r@ 100 == if a b dm + end end end
end noinline

[*, a:int, b:int | n:int] -> [* | s:any]
word says
    let a b n in 0 n for r@ puti cr a b dm + end end
end noinline

[*, a:int, b:int | n:int] -> [* | s:any]
word until
    let a b n in
        0 0
        begin a b dm + swap 1 + swap over n >= if break end again
        nip
    end
end noinline

word main
    12 18 twice puti cr
    17 5 4 sum puti cr
    17 5 4 nested puti cr
    7 0 5 maybe puti cr
    7 2 2 says puti cr
    7 0 0 says puti cr
    17 5 4 until puti cr
    0
end
