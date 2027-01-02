import stdlib.sl
import lang/gvars.sl

# A value only one side of a branch reads is made there in the SSA form (-O3):
# it is the one it was where the program makes it.

global told:int

[*, a:int | b:int] -> [*]
word tell + told+! end noinline

# made for the rare side: a sum, and one more made of it
[*, n:int | k:int] -> [* | s:int]
word rare
    let n k in
        0 let s in
            n for i in
                i 3 * k + let x in
                    x 7 bxor let y in
                        i 10 % 9 == if y x tell else 1 s+! end
                    end
                end
            end
            s
        end
    end
end noinline

# a load goes past no write: the value before it
[*, p:ptr | n:int] -> [* | old:int]
word before
    let p n in
        p @ let old in
            p n !
            n 0 > if old else 0 end
        end
    end
end noinline

# one read on both sides, and behind them
[*, p:ptr | n:int] -> [* | r:int]
word both
    let p n in
        p @ 5 * let v in
            n 0 > if v 1 + else v 2 + end v +
        end
    end
end noinline

# only in a loop on one side: made once, before the loop
[*, p:ptr | n:int] -> [* | r:int]
word in-loop
    let p n in
        p @ let v in
            0 let s in
                n 0 > if
                    n for i in v i + s+! p 1 +! end
                end
                s
            end
        end
    end
end noinline

# a write on the way down, in the block between
[*, p:ptr, a:int | b:int] -> [* | r:int]
word between
    let p a b in
        p @ let v in
            a 0 > if
                p 100 !
                b 0 > if v ret end
            end
            p @
        end
    end
end noinline

word main
    100 5 rare puti cr told@ puti cr
    16 alloc let p in
        p 42 ! p 7 before puti cr p -1 before puti cr p @ puti cr
        p 3 ! p 1 both puti cr p 0 both puti cr
        p 4 in-loop puti cr p @ puti cr p 0 in-loop puti cr
        p 8 ! p 1 1 between puti cr p 9 ! p 1 0 between puti cr p 10 ! p 0 1 between puti cr
        p 16 free
    end
    0
end
