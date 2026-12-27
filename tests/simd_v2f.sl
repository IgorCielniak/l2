# The words of simd.sl on 2 doubles, each lane against float.sl's.

import stdlib.sl
import simd.sl
import gvars.sl

# (one byte past a multiple of 16: no word may ask for more)
sized_global da 1040
sized_global db 1040
sized_global dc 1040
sized_global dout 1040

#va [*] -> [* | p:ptr]
inline word va da 1 + end
#vb [*] -> [* | p:ptr]
inline word vb db 1 + end
#vc [*] -> [* | p:ptr]
inline word vc dc 1 + end
#vo [*] -> [* | p:ptr]
inline word vo dout 1 + end


#told [*, name:str | bad:int] -> [*]
word told
    let name:str bad in
        name puts
        bad if "  lanes that differ:" puts bad puti cr end
    end
end
noinline

# OP on the vectors of each array, and REF on their lanes: x y z are the
# lanes, the result's bits are compared.
macro each (name op ref) `
    0
    let i in
        while i 64 < do
            vo i 16 * + va i 16 * + v2f@ vb i 16 * + v2f@ vc i 16 * + v2f@ $op v2f!
            i 1 + i!
        end
    end
    0 0
    let i bad in
        while i 128 < do
            va i 8 * + @ as float vb i 8 * + @ as float vc i 8 * + @ as float
            let x y z in $ref end as int
            vo i 8 * + @ != if bad 1 + bad! end
            i 1 + i!
        end
        $name bad told
    end
` emit ;

# One that makes a single value of a vector, against REF on its lanes at p.
macro whole (name op ref) `
    0 0
    let i bad in
        while i 64 < do
            va i 16 * + v2f@ $op as int va i 16 * + let p in $ref end as int != if bad 1 + bad! end
            i 1 + i!
        end
        $name bad told
    end
` emit ;

#special [* | i:int] -> [* | x:float]
word special
    match
        [0] => 0.0
        [1] => -0.0
        [2] => 1.5
        [3] => -2.25
        [4] => 1.0 0.0 f/
        [5] => -1.0 0.0 f/
        [6] => 0.0 0.0 f/
        [7] => 3000000000.0
        [_] => 0.000001
    end
end

#number [* | n:int] -> [* | x:float]
# Of every kind of number: zeros, infinities, a NaN, large and small ones.
word number
    let n in
        n 16 % 9 < if n 16 % special else n 37 * 1001 % 500 - int>float n 7 % 1 + int>float f/ end
    end
end

#fill [*] -> [*]
word fill
    0
    let i in
        while i 128 < do
            va i 8 * + i number !
            vb i 8 * + i 5 % if i 7 * 3 + else i end number !
            vc i 8 * + i 13 * 5 + 3 / number !
            i 1 + i!
        end
    end
end

#part_0 [*] -> [*]
word part_0
    each "v2f+" `let x:v2f y:v2f z:v2f in x y v2f+ end` `x y f+`
    each "v2f-" `let x:v2f y:v2f z:v2f in x y v2f- end` `x y f-`
    each "v2f*" `let x:v2f y:v2f z:v2f in x y v2f* end` `x y f*`
    each "v2f/" `let x:v2f y:v2f z:v2f in x y v2f/ end` `x y f/`
    each "v2f_min" `let x:v2f y:v2f z:v2f in x y v2f_min end` `x y f< if x else y end`
    each "v2f_max" `let x:v2f y:v2f z:v2f in x y v2f_max end` `x y f> if x else y end`
end
wrapping

#part_1 [*] -> [*]
word part_1
    each "v2f_sqrt" `let x:v2f y:v2f z:v2f in x v2f_sqrt end` `x fsqrt`
    each "v2f_neg" `let x:v2f y:v2f z:v2f in x v2f_neg end` `x as int 0x8000000000000000 bxor`
    each "v2f_abs" `let x:v2f y:v2f z:v2f in x v2f_abs end` `x as int 0x8000000000000000 bnot band`
    each "v2f==" `let x:v2f y:v2f z:v2f in x y v2f== end` `x y f== neg`
    each "v2f!=" `let x:v2f y:v2f z:v2f in x y v2f!= end` `x y f!= neg`
    each "v2f<" `let x:v2f y:v2f z:v2f in x y v2f< end` `x y f< neg`
end
wrapping

#part_2 [*] -> [*]
word part_2
    each "v2f<=" `let x:v2f y:v2f z:v2f in x y v2f<= end` `x y f<= neg`
    each "v2f>" `let x:v2f y:v2f z:v2f in x y v2f> end` `x y f> neg`
    each "v2f>=" `let x:v2f y:v2f z:v2f in x y v2f>= end` `x y f>= neg`
    each "v2f_and" `let x:v2f y:v2f z:v2f in x y v2f_and end` `x as int y as int band`
    each "v2f_or" `let x:v2f y:v2f z:v2f in x y v2f_or end` `x as int y as int bor`
    each "v2f_xor" `let x:v2f y:v2f z:v2f in x y v2f_xor end` `x as int y as int bxor`
end
wrapping

#part_3 [*] -> [*]
word part_3
    each "v2f_andnot" `let x:v2f y:v2f z:v2f in x y v2f_andnot end` `x as int y as int bnot band`
    each "v2f_not" `let x:v2f y:v2f z:v2f in x v2f_not end` `x as int bnot`
    each "v2f_select" `let x:v2f y:v2f z:v2f in x y v2f< z y v2f_select end` `x y f< if z as int else y as int end`
    each "v2f_splat" `let x:v2f y:v2f z:v2f in x v2f_1 v2f_splat end` `va i 2 / 16 * + 8 + @ as float`
    each "v2f_zero" `let x:v2f y:v2f z:v2f in x v2f_zero v2f+ end` `x 0.0 f+`
    each "v2f_swap" `let x:v2f y:v2f z:v2f in x v2f_swap end` `va i 1 bxor 8 * + @`
end
wrapping

#part_4 [*] -> [*]
word part_4
    each "v2f_zip_lo" `let x:v2f y:v2f z:v2f in x y v2f_zip_lo end` `i 1 band if vb else va end i 2 / 16 * + @`
    each "v2f_zip_hi" `let x:v2f y:v2f z:v2f in x y v2f_zip_hi end` `i 1 band if vb else va end i 2 / 16 * + 8 + @`
    each "v2f_set_lane" `let x:v2f y:v2f z:v2f in x y v2f_0 i 1 band swap v2f_set_lane end` `i 1 band i 2 / 1 band == if vb i 2 / 16 * + else va i 8 * + end @`
    each "v2f_make" `let x:v2f y:v2f z:v2f in x v2f_1 y v2f_0 v2f_make end` `i 1 band if vb i 2 / 16 * + else va i 8 * + 8 + end @`
    whole "v2f_0" `v2f_0` `p @`
    whole "v2f_1" `v2f_1` `p 8 + @`
end
wrapping

#part_5 [*] -> [*]
word part_5
    whole "v2f_mask" `v2f_mask` `p @ 63 shr p 8 + @ 63 shr 2 * +`
    whole "v2f_sum" `v2f_sum` `p @ as float p 8 + @ as float f+`
    whole "v2f_lane" `i 1 band v2f_lane` `p i 1 band 8 * + @`
end
wrapping

word main
    fill
    part_0
    part_1
    part_2
    part_3
    part_4
    part_5
    0
end
