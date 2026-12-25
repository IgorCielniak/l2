# Vectors in locals, through branches, loops and calls, more of them than
# there are registers, past a throw and through a word's address.

import stdlib.sl
import simd.sl
import except.sl

#show [* | v:v4i] -> [*]
word show
    let v:v4i in v v4i_0 puti " " drop 1 write_buf v v4i_1 puti " " drop 1 write_buf v v4i_2 puti " " drop 1 write_buf v v4i_3 puti cr end
end

#collatz [* | v:v4i] -> [* | n:v4i]
# Each lane's number of steps to 1 (n / 2, or 3 n + 1).
word collatz
    v4i_zero 1 v4i_splat
    let v:v4i n:v4i one:v4i in
        begin
            v one v4i> let on:v4i in
                on v4i_mask 0 == if n ret end
                n on v4i- n!
                v one v4i_and one v4i==
                v v4i_dup v4i+ v v4i+ one v4i+ v 1 v4i_shr v4i_select
                on 2swap v v4i_select v!
            end
        again
    end
end

#v4i_dup [* | v:v4i] -> [*, v:v4i | w:v4i]
inline word v4i_dup 2dup as v4i end

#many [*, a:v2f | b:v2f] -> [* | c:v2f]
# Eighteen vectors that live at once.
word many
    let a:v2f b:v2f in
        a b v2f+ a b v2f- a b v2f* a b v2f_min a b v2f_max a v2f_neg b v2f_neg a v2f_swap b v2f_swap
        let c:v2f d:v2f e:v2f f:v2f g:v2f h:v2f i:v2f j:v2f k:v2f in
            c d v2f* e f v2f* g h v2f* i j v2f* k a v2f* b c v2f*
            let l:v2f m:v2f n:v2f o:v2f p:v2f q:v2f in
                l helper m helper v2f+ n v2f- o v2f+ p v2f- q v2f+
                c v2f+ d v2f- e v2f+ f v2f- g v2f+ h v2f- i v2f+ j v2f- k v2f+
                l v2f- m v2f+ n v2f- o v2f+ p v2f- q v2f+ a v2f- b v2f+
            end
        end
    end
end

#helper [* | v:v2f] -> [* | w:v2f]
word helper let v:v2f in v v v2f* v v2f+ end end
noinline

#power [*, v:v2f | n:int] -> [* | w:v2f]
# v to the n, by itself.
word power
    let v:v2f n in
        n 0 == if 1.0 v2f_splat ret end
        n 1 band if v n 1 - power v v2f* else v v v2f* n 2 / power end
    end
end

#sum_until [*, p:ptr | n:int] -> [* | s:v2f]
# The vectors at p added up; one with a lane below 0 throws.
word sum_until
    v2f_zero
    let p n s:v2f in
        n for r@ 1 - let i in
            p i 16 * + v2f@ let v:v2f in
                v v2f_mask if 7 throw end
                s v v2f+ s!
            end
        end end
        s
    end
end

#horner [* | x:v4f] -> [* | y:v4f]
word horner
    0.0 v4f_splat 0
    let x:v4f y:v4f i in
        while i 8 < do
            y x v4f* i 1 + int>float 0.5 f* v4f_splat v4f+ y!
            i 3 == if y x v4f- y! end
            i 1 + i!
        end
        y
    end
end

#swapping [*, a:v2i, b:v2i | n:int] -> [* | c:v2i]
# The two change places on each round.
word swapping
    let a:v2i b:v2i n in
        while n 0 > do
            a b a! b!
            n 5 == if a 1 v2i_splat v2i+ a! end
            n 1 - n!
        end
        a 1 v2i_shl b v2i-
    end
end
noinline

word main
    1 2 3 4 v4i_make collatz show
    27 97 871 6171 v4i_make collatz show
    1.5 -2.0 v2f_make 0.25 3.0 v2f_make many let v:v2f in v v2f_0 fputln v v2f_1 fputln end
    1.5 -2.0 v2f_make 7 power let v:v2f in v v2f_0 fputln v v2f_1 fputln end
    96 alloc let p in
        6 for p r@ 1 - 16 * + r@ int>float r@ 2 * int>float v2f_make v2f! end
        p 6 sum_until v2f_sum fputln
        p 32 + 1.0 -1.0 v2f_make v2f!
        5.0 v2f_splat let keep:v2f in
            try p 6 sum_until v2f_sum fputln catch puti cr end
            keep v2f_sum fputln
        end
        p 96 free
    end
    0.5 1.0 -1.0 2.0 v4f_make horner v4f_sum fputln
    10 20 v2i_make 3 4 v2i_make 9 swapping let v:v2i in v v2i_0 puti cr v v2i_1 puti cr end
    1.5 2.0 v2f_make &helper call v2f_sum fputln
    0
end
