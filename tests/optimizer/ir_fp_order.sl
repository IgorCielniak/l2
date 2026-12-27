import stdlib.sl
import float.sl

# Doubles bit for bit as at -O0, whichever register they are made in: sums and
# products in loops with the loop's own as the first or the second operand,
# operands used again after, more doubles than registers.  Of two NaNs the
# first one is the result, so x op y is never made as y op x.

[*, ptr | n:int] -> [*, a:float, b:float, c:float | d:float]
word reductions
    0.0 1.0 0.5 64.0
    0 let x n s p d q i in
        while i n < do
            x i 8 * + @
            let v in
                v 2.0 f* s f+ s!
                v 0.25 f* 1.0 f+ p f* p!
                v 3.0 f* d f- d!
                v 5.0 f+ q f/ q!
            end
            1 i+!
        end
        s p d q
    end
end

# The literal or the integer's double first, the loop's own second.
[* | n:int] -> [*, a:float, b:float, c:float | d:float]
word turned
    1.0 0.0 3.0 7.0
    let n p s d q in
        n for
            1.25 p f* p!
            r@ int>float s f+ s!
            10.0 d f- d!
            2.0 q f/ q!
        end
        p s d q
    end
end

# x's two NaNs differ: which one is left.
[*, ptr | n:int] -> [*, a:float, b:float, c:float | d:float]
word nans
    dup int>float over int>float
    let x n s p in
        0 0 let a b in
            n for
                x r@ 1 band 8 * + @
                let v in
                    v s f+ s!
                    p v f* p!
                    v s f* a!
                    p v f+ b!
                end
            end
            s p a b
        end
    end
end

[*, float | y:float] -> [*, a:float, b:float, c:float | d:float]
word two let x y in x y f+ x y f* x y f- x y f/ end end

# Each operand used again after a sum it is in.
[*, a:float, b:float | c:float] -> [* | r:float]
word kept
    let a b c in
        a b f* let t in
            c t f+ let u in
                t u f* let v in
                    a v f+ b u f+ f* t f+ v f-
                end
            end
        end
    end
end

# The second operand from memory, the first the loop's own; and the other
# way round.
[*, ptr, y:ptr | n:int] -> [* | s:float]
word loads
    0.0 1.0
    let x y n s p in
        n for
            s x r@ 1 - 8 * + @ f+ s!
            y r@ 1 - 8 * + @ s f+ s!
            x r@ 1 - 8 * + @ 0.5 f* p f+ p!
        end
        s p f*
    end
end

# Two that change places each time round.
[* | n:int] -> [*, a:float | b:float]
word fib-like
    1.0 1.0
    let n a b in
        n for
            a b f+ let c in b a! c b! end
        end
        a b
    end
end

# More doubles at once than there are registers.
[*, ptr | n:int] -> [* | r:float]
word many
    let x n in
        x @ x 8 + @ x 16 + @ x 24 + @ x 32 + @ x 40 + @ x 48 + @ x 56 + @
        x @ 1.5 f* x 8 + @ 2.5 f* x 16 + @ 3.5 f* x 24 + @ 4.5 f*
        x 32 + @ 5.5 f* x 40 + @ 6.5 f* x 48 + @ 7.5 f* x 56 + @ 8.5 f*
        let a b c d e f g h i j k l m o p q in
            n for
                b a f+ a! c b f+ b! d c f+ c! e d f+ d! f e f- e! g f f+ f! h g f+ g! i h f+ h!
                j i f- i! k j f+ j! l k f+ k! m l f- l! o m f+ m! p o f+ o! q p f- p! a q f+ q!
            end
            a b f+ c f+ d f+ e f+ f f+ g f+ h f+ i f+ j f+ k f+ l f+ m f+ o f+ p f+ q f+
        end
    end
end

[* | int] -> [*]
word hex-line dup 63 shr puti 32 putc 1 shl 1 shr puti cr end wrapping

word main
    80 alloc
    let x in
        10 for r@ int>float 3.0 f/ x r@ 1 - 8 * + swap ! end
        x 10 reductions
        4 for puti cr end
        1.5 2.25 -3.125 kept puti cr
        x x 10 loads puti cr
        x 8 + x 9 loads puti cr
        20 fib-like puti cr puti cr
        x 3 many puti cr
        9 turned
        4 for puti cr end
        # (two NaNs, in either order, and one with a number)
        x 0x7ff8000000000001 ! x 8 + 0xfff8000000000002 !
        x 1 nans 4 for hex-line end
        x 2 nans 4 for hex-line end
        x 5 nans 4 for hex-line end
        x @ x 8 + @ two 4 for hex-line end
        x 8 + @ x @ two 4 for hex-line end
        x @ 2.0 two 4 for hex-line end
        2.0 x 8 + @ two 4 for hex-line end
        # (zeros of both signs, and infinities)
        0.0 -0.0 two 4 for hex-line end
        -0.0 0.0 two 4 for hex-line end
        1.0 0.0 f/ dup -1.0 f* two 4 for hex-line end
        F_NAN 1.0 2.0 kept fnan? puti 1.0 F_NAN 2.0 kept fnan? puti 1.0 2.0 F_NAN kept fnan? puti cr
        x 80 free
    end
    0
end
