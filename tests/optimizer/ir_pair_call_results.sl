import stdlib.sl
import float.sl

# Two of a call's results computed on as one vector: after all of the call's
# results, not between them (a register of a later one would be written).

[*, a:float | b:float] -> [*, x:float, y:float | z:float]
word three let a:float b:float in a b f+ a b f- a b f* end end noinline

[*, p:ptr, a:float | b:float] -> [* | r:float]
word both-up
    let p a:float b:float in
        a b three
        let x:float y:float z:float in
            p x 3.0 f+ ! p 8 + y 3.0 f+ !
            x z f*
        end
    end
end noinline

[*, p:ptr, a:float | b:float] -> [* | r:float]
word both-down
    let p a:float b:float in
        a b three
        let x:float y:float z:float in
            x 1.5 f- y 1.5 f-
            let v:float w:float in p v ! p 8 + w ! end
            x z f*
        end
    end
end noinline

[* | p:ptr] -> [*]
word show let p in p @ fputln p 8 + @ fputln end end

word main
    16 alloc
    let p in
        p 3.0 5.0 both-up fputln p show
        p 3.0 5.0 both-down fputln p show
        p 16 free
    end
    0
end
