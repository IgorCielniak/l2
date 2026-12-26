# `&x`, the address of a let local's cell: what is written through it is read
# by the name and the other way round, in every place a local can be used.
import ../stdlib/stdlib.sl
import ../stdlib/fmt.sl
import ../stdlib/quot.sl
import ../stdlib/gen.sl
import ../stdlib/async.sl
import ../stdlib/except.sl

#bump [*, p:ptr | n:int] -> [*]
word bump let p n in p p @ n + ! end end

inline word bump1 let p in p p @ 1 + ! end end

#divmod [*, a, b, quotient:ptr | remainder:ptr] -> [*]
word divmod let a b q r in q a b / ! r a b % ! end end

word calls
    17 5 0 0 let a b q r in
        a b &q &r divmod
        q puti cr r puti cr
        &a bump1 a puti cr
        a 2 * a!
        &a @ puti cr
        &a &b let p t in
            p @ t @ p swap ! t swap !
        end
        a puti cr b puti cr
    end
end

#fact [*, n:int | out:ptr] -> [*]
# A cell of its own in each call.
word fact
    0 let n out r in
        n 1 <= if out 1 ! ret end
        n 1 - &r fact
        out n r * !
    end
end

word loops
    # (outside the loop: one cell)
    0 let sum in
        5 for i in &sum i bump end
        begin sum 20 >= if break end &sum 7 bump again
        sum puti cr
    end
    # (inside: made anew each round, at the same place)
    0 let last in
        3 for i in
            i 10 * let a in
                last if &a last == puti cr end
                &a last!
                &a 1 bump a puti cr
            end
        end
    end
    # (read again after each write through the address)
    0 0 let n seen in
        &n let p in
            while n 5 < do p p @ 1 + ! seen n + seen! end
        end
        seen puti cr
    end
end

word leaves
    1 let v in
        defer "deferred" puts v puti cr end
        try &v 5 bump 3 throw catch puti cr v puti cr end
        &v 100 bump
        v 100 > if ret end
        "not here" puts
    end
end

word count-up 0 let n in 3 for &n 1 bump n gen_yield end end end

word task-a 0 let n in &n 1 bump yield &n 10 bump yield n puti cr end end
word task-b 0 let n in &n 2 bump yield &n 20 bump yield n puti cr end end

word quotations
    40 let k in
        # (the captured copy has a cell of its own)
        q( k | &k 2 bump &k @ puti cr ) qcall
        k puti cr
        # (or the address is what is captured)
        &k let p in q( p | p @ 3 bump ) qcall end
        k puti cr
    end
end

word parts
    "hello" let s:str in
        &s.len @ 2 - s.len!
        &s.ptr 1 bump
        s puts
    end
end

word x "the word x" puts end

word names
    &x call
    5 let x in
        6 let x in &x 1 bump x puti cr end
        &x 1 bump x puti cr
    end
    7 with w in &w w == puti cr &w 1 bump w @ puti cr end
end

word frame
    8 let a in &a r@ != puti cr end
end

# ---- At compile time

word made
    7 0 let q t in
        &q 1 bump
        4 for i in i let j in &j 1 bump &t j bump end end
        q &t @ +
    end
    int>string ct-parser-current swap token-with-lexeme list-new swap list-append ct-parser-inject
end
immediate compile-only

word main
    calls
    0 let f in 10 &f fact f puti cr end
    loops leaves
    &count-up gen_new let g in while g gen_next do puti cr end drop g gen_free end
    8 sched_new &task-a sched_spawn &task-b sched_spawn dup sched_run sched_free
    quotations parts names frame
    made puti cr
    0
end
