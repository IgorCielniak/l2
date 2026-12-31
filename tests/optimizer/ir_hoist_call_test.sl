import stdlib.sl

# What both ways of a branch compute is computed once before it: when a call's
# result decides the branch, not between the call and that result.

[* | p:ptr] -> [* | v:int]
word bump let p in p @ 1 + dup p swap ! end end noinline

[*, p:ptr, q:ptr | x:int] -> [* | n:int]
word way-of
    let p q x in
        p bump if
            q @ q x 2 % abs 8 * + @ band
        else
            q x 2 % abs 8 * + @ 100 +
        end
    end
end noinline

[* | n:int] -> [*]
word say puti cr end

word main
    0 16 alloc
    let a q in
        q 7 ! q 8 + 12 !
        5 for i in
            i 2 - a!
            &a q i 2 - way-of say
        end
        q 16 free
    end
    0
end
