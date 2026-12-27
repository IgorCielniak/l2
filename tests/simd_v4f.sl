# The words of simd.sl on 4 floats, each lane against float.sl's rounded.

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
            vo i 16 * + va i 16 * + v4f@ vb i 16 * + v4f@ vc i 16 * + v4f@ $op v4f!
            i 1 + i!
        end
    end
    0 0
    let i bad in
        while i 256 < do
            va i 4 * + f32@ vb i 4 * + f32@ vc i 4 * + f32@
            let x y z in $ref end as int
            vo i 4 * + u32@ != if bad 1 + bad! end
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
            va i 16 * + v4f@ $op as int va i 16 * + let p in $ref end as int != if bad 1 + bad! end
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
        while i 256 < do
            va i 4 * + i number f32!
            vb i 4 * + i 5 % if i 7 * 3 + else i end number f32!
            vc i 4 * + i 13 * 5 + 3 / number f32!
            i 1 + i!
        end
    end
end

#part_0 [*] -> [*]
word part_0
    each "v4f+" `let x:v4f y:v4f z:v4f in x y v4f+ end` `x y f+ _float_f32`
    each "v4f-" `let x:v4f y:v4f z:v4f in x y v4f- end` `x y f- _float_f32`
    each "v4f*" `let x:v4f y:v4f z:v4f in x y v4f* end` `x y f* _float_f32`
    each "v4f/" `let x:v4f y:v4f z:v4f in x y v4f/ end` `x y f/ _float_f32`
    each "v4f_min" `let x:v4f y:v4f z:v4f in x y v4f_min end` `x y f< if x else y end _float_f32`
    each "v4f_max" `let x:v4f y:v4f z:v4f in x y v4f_max end` `x y f> if x else y end _float_f32`
end
wrapping

#part_1 [*] -> [*]
word part_1
    each "v4f_sqrt" `let x:v4f y:v4f z:v4f in x v4f_sqrt end` `x fsqrt _float_f32`
    each "v4f_neg" `let x:v4f y:v4f z:v4f in x v4f_neg end` `x _float_f32 0x80000000 bxor`
    each "v4f_abs" `let x:v4f y:v4f z:v4f in x v4f_abs end` `x _float_f32 0x80000000 bnot band`
    each "v4f==" `let x:v4f y:v4f z:v4f in x y v4f== end` `x y f== neg 0xffffffff band`
    each "v4f!=" `let x:v4f y:v4f z:v4f in x y v4f!= end` `x y f!= neg 0xffffffff band`
    each "v4f<" `let x:v4f y:v4f z:v4f in x y v4f< end` `x y f< neg 0xffffffff band`
end
wrapping

#part_2 [*] -> [*]
word part_2
    each "v4f<=" `let x:v4f y:v4f z:v4f in x y v4f<= end` `x y f<= neg 0xffffffff band`
    each "v4f>" `let x:v4f y:v4f z:v4f in x y v4f> end` `x y f> neg 0xffffffff band`
    each "v4f>=" `let x:v4f y:v4f z:v4f in x y v4f>= end` `x y f>= neg 0xffffffff band`
    each "v4f_and" `let x:v4f y:v4f z:v4f in x y v4f_and end` `x _float_f32 y _float_f32 band`
    each "v4f_or" `let x:v4f y:v4f z:v4f in x y v4f_or end` `x _float_f32 y _float_f32 bor`
    each "v4f_xor" `let x:v4f y:v4f z:v4f in x y v4f_xor end` `x _float_f32 y _float_f32 bxor`
end
wrapping

#part_3 [*] -> [*]
word part_3
    each "v4f_andnot" `let x:v4f y:v4f z:v4f in x y v4f_andnot end` `x _float_f32 y _float_f32 bnot band`
    each "v4f_not" `let x:v4f y:v4f z:v4f in x v4f_not end` `x _float_f32 bnot 0xffffffff band`
    each "v4f_select" `let x:v4f y:v4f z:v4f in x y v4f< z y v4f_select end` `x y f< if z _float_f32 else y _float_f32 end`
    each "v4f_splat" `let x:v4f y:v4f z:v4f in x v4f_3 v4f_splat end` `va i 4 / 16 * + 12 + u32@`
    each "v4f_zero" `let x:v4f y:v4f z:v4f in x v4f_zero v4f+ end` `x 0.0 f+ _float_f32`
    each "v4f_splat_0" `let x:v4f y:v4f z:v4f in x v4f_splat_0 end` `va i 4 / 16 * + 0 + u32@`
end
wrapping

#part_4 [*] -> [*]
word part_4
    each "v4f_splat_1" `let x:v4f y:v4f z:v4f in x v4f_splat_1 end` `va i 4 / 16 * + 4 + u32@`
    each "v4f_splat_2" `let x:v4f y:v4f z:v4f in x v4f_splat_2 end` `va i 4 / 16 * + 8 + u32@`
    each "v4f_splat_3" `let x:v4f y:v4f z:v4f in x v4f_splat_3 end` `va i 4 / 16 * + 12 + u32@`
    each "v4f_reverse" `let x:v4f y:v4f z:v4f in x v4f_reverse end` `va i 4 / 16 * + i 3 band 3 bxor 4 * + u32@`
    each "v4f_rotate" `let x:v4f y:v4f z:v4f in x v4f_rotate end` `va i 4 / 16 * + i 3 band 1 + 3 band 4 * + u32@`
    each "v4f_swap" `let x:v4f y:v4f z:v4f in x v4f_swap end` `va i 4 / 16 * + i 3 band 2 bxor 4 * + u32@`
end
wrapping

#part_5 [*] -> [*]
word part_5
    each "v4f_swap_pairs" `let x:v4f y:v4f z:v4f in x v4f_swap_pairs end` `va i 4 / 16 * + i 3 band 1 bxor 4 * + u32@`
    each "v4f_zip_lo" `let x:v4f y:v4f z:v4f in x y v4f_zip_lo end` `i 1 band if vb else va end i 4 / 16 * + i 3 band 2 / 4 * + u32@`
    each "v4f_zip_hi" `let x:v4f y:v4f z:v4f in x y v4f_zip_hi end` `i 1 band if vb else va end i 4 / 16 * + i 3 band 2 / 2 + 4 * + u32@`
    each "v4f_lows" `let x:v4f y:v4f z:v4f in x y v4f_lows end` `i 2 band if vb else va end i 4 / 16 * + i 1 band 4 * + u32@`
    each "v4f_highs" `let x:v4f y:v4f z:v4f in x y v4f_highs end` `i 2 band if vb else va end i 4 / 16 * + i 1 band 2 + 4 * + u32@`
    each "v4f_make" `let x:v4f y:v4f z:v4f in x v4f_3 y v4f_0 x v4f_1 z v4f_2 v4f_make end` `i 3 band match [0] => va 12 + [1] => vb [2] => va 4 + [_] => vc 8 + end i 4 / 16 * + u32@`
end
wrapping

#part_6 [*] -> [*]
word part_6
    each "v4f_set_lane" `let x:v4f y:v4f z:v4f in x y v4f_1 i 3 band swap v4f_set_lane end` `i 3 band i 4 / 3 band == if vb i 4 / 16 * + 4 + else va i 4 * + end u32@`
    whole "v4f_0" `v4f_0` `p 0 + f32@`
    whole "v4f_1" `v4f_1` `p 4 + f32@`
    whole "v4f_2" `v4f_2` `p 8 + f32@`
    whole "v4f_3" `v4f_3` `p 12 + f32@`
    whole "v4f_lane" `i 3 band v4f_lane` `p i 3 band 4 * + f32@`
end
wrapping

#part_7 [*] -> [*]
word part_7
    whole "v4f_mask" `v4f_mask` `p 0 + u32@ 31 shr 1 * p 4 + u32@ 31 shr 2 * + p 8 + u32@ 31 shr 4 * + p 12 + u32@ 31 shr 8 * +`
    whole "v4f_sum" `v4f_sum` `p 0 + f32@ p 8 + f32@ f+ _float_f32 _f32_float p 4 + f32@ p 12 + f32@ f+ _float_f32 _f32_float f+ _float_f32 _f32_float`
    each "v4f>v4i" `let x:v4f y:v4f z:v4f in x v4f>v4i as v4f end` `x float>int dup 0x7fffffff > over -0x80000000 < or if drop 0x80000000 end 0xffffffff band`
    each "v4f>v2f>v4f" `let x:v4f y:v4f z:v4f in x v4f>v2f v2f>v4f end` `i 2 band if 0 else x _float_f32 end`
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
    part_6
    part_7
    0
end
