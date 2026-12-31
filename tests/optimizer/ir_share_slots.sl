import stdlib.sl
import lang/gvars.sl

# Many values live at once at -O3: values of the frame that are not live at the
# same time share a cell of it, and a cell changed in place at its store reads
# its other operand there, so nothing between may take that one's register.

[* | seed:int] -> [* | h:int]
word mix
    let s in
        s 1 + s 2 + s 3 + s 4 + s 5 + s 6 + s 7 + s 8 + s 9 + s 10 + s 11 + s 12 + s 13 + s 14 +
        let a b c d e f g h i j k l m n in
            6 for
                a b + c bxor a!  b c * d + b!  c d - e bxor c!  d e + f * d!
                e f bxor g + e!  f g * h - f!  g h + i bxor g!  h i * j + h!
                i j - k bxor i!  j k + l * j!  k l bxor m + k!  l m * n - l!
                m n + a bxor m!  n a * b + n!
            end
            a b bxor c bxor d bxor
            e f + g + h + bxor
            i j bxor k bxor l bxor + m n - +
        end
    end
end noinline wrapping

# the parameters of a loop that change places, all in the frame
[*, n:int | int] -> [* | r:any]
word rotate
    let n x in
        x x 3 * x 5 * x 7 * x 11 * x 13 * x 17 * x 19 * x 23 * x 29 * x 31 * x 37 *
        let a b c d e f g h i j k l in
            n for
                a b c d e f g h i j k l
                a! l! k! j! i! h! g! f! e! d! c! b!
                r@ a+!
            end
            a b 2 * + c 3 * + d 4 * + e 5 * + f 6 * + g 7 * + h 8 * + i 9 * + j 10 * + k 11 * + l 12 * +
        end
    end
end noinline wrapping

[*, p:ptr, n:int, q:int | z:int] -> [* | r:int]
word later
    let p n q z in
        p @ n +  q z * q z 7 + * bxor swap p swap !
    end
end noinline wrapping

# Values kept over calls, some of them over the first one only.
[*, a:int | b:int] -> [* | r:int]
word outer
    let a b in
        a mix b mix + a b + mix
        let x y in
            a 1 + mix x + y b mix bxor +
            a b * mix over + swap bxor x - y +
        end
    end
end noinline wrapping

global spot
word main
    1 mix puti cr 12345 mix puti cr
    0 9 rotate puti cr
    17 9 rotate puti cr
    100 1 rotate puti cr
    spot 5 !
    spot 100 3 4 later puti cr spot @ puti cr
    spot 1000 -3 4 later puti cr spot @ puti cr
    3 4 outer puti cr
    0
end
