# The words of simd.sl on 4 integers of 32 bits, each lane against core.sl's.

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
            vo i 16 * + va i 16 * + v4i@ vb i 16 * + v4i@ vc i 16 * + v4i@ $op v4i!
            i 1 + i!
        end
    end
    0 0
    let i bad in
        while i 256 < do
            va i 4 * + i32@ vb i 4 * + i32@ vc i 4 * + i32@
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
            va i 16 * + v4i@ $op as int va i 16 * + let p in $ref end as int != if bad 1 + bad! end
            i 1 + i!
        end
        $name bad told
    end
` emit ;

#number [* | n:int] -> [* | x:int]
# The ends of the ranges, and numbers of all sizes.
word number
    let n in
        n 12 %
        match
            [0] => 0
            [1] => 1
            [2] => -1
            [3] => 0x7fffffff
            [4] => 0x80000000
            [5] => 0x7fffffffffffffff
            [6] => 0x8000000000000000
            [_] => n 0x9e3779b97f4a7c15 * dup 29 shr bxor n 40 % shr n 1 band if neg end
        end
    end
end
wrapping

#fill [*] -> [*]
word fill
    0
    let i in
        while i 256 < do
            va i 4 * + i number u32!
            vb i 4 * + i 5 % if i 7 * 3 + else i end number u32!
            vc i 4 * + i 13 * 5 + 3 / number u32!
            i 1 + i!
        end
    end
end

#part_0 [*] -> [*]
word part_0
    each "v4i+" `let x:v4i y:v4i z:v4i in x y v4i+ end` `x y + 0xffffffff band`
    each "v4i-" `let x:v4i y:v4i z:v4i in x y v4i- end` `x y - 0xffffffff band`
    each "v4i_neg" `let x:v4i y:v4i z:v4i in x v4i_neg end` `x neg 0xffffffff band`
    each "v4i==" `let x:v4i y:v4i z:v4i in x y v4i== end` `x y == neg 0xffffffff band`
    each "v4i!=" `let x:v4i y:v4i z:v4i in x y v4i!= end` `x y != neg 0xffffffff band`
    each "v4i<" `let x:v4i y:v4i z:v4i in x y v4i< end` `x y < neg 0xffffffff band`
end
wrapping

#part_1 [*] -> [*]
word part_1
    each "v4i<=" `let x:v4i y:v4i z:v4i in x y v4i<= end` `x y <= neg 0xffffffff band`
    each "v4i>" `let x:v4i y:v4i z:v4i in x y v4i> end` `x y > neg 0xffffffff band`
    each "v4i>=" `let x:v4i y:v4i z:v4i in x y v4i>= end` `x y >= neg 0xffffffff band`
    each "v4i_min" `let x:v4i y:v4i z:v4i in x y v4i_min end` `x y min 0xffffffff band`
    each "v4i_max" `let x:v4i y:v4i z:v4i in x y v4i_max end` `x y max 0xffffffff band`
    each "v4i_and" `let x:v4i y:v4i z:v4i in x y v4i_and end` `x y band 0xffffffff band`
end
wrapping

#part_2 [*] -> [*]
word part_2
    each "v4i_or" `let x:v4i y:v4i z:v4i in x y v4i_or end` `x y bor 0xffffffff band`
    each "v4i_xor" `let x:v4i y:v4i z:v4i in x y v4i_xor end` `x y bxor 0xffffffff band`
    each "v4i_andnot" `let x:v4i y:v4i z:v4i in x y v4i_andnot end` `x y bnot band 0xffffffff band`
    each "v4i_not" `let x:v4i y:v4i z:v4i in x v4i_not end` `x bnot 0xffffffff band`
    each "v4i_select" `let x:v4i y:v4i z:v4i in x y v4i> z y v4i_select end` `x y > if z else y end 0xffffffff band`
    each "v4i_shl" `let x:v4i y:v4i z:v4i in x i 5 * 70 % v4i_shl end` `x i 4 / 5 * 70 % dup 31 > if 2drop 0 else shl end 0xffffffff band`
end
wrapping

#part_3 [*] -> [*]
word part_3
    each "v4i_shr" `let x:v4i y:v4i z:v4i in x i 5 * 70 % v4i_shr end` `x 0xffffffff band i 4 / 5 * 70 % dup 31 > if 2drop 0 else shr end`
    each "v4i_shl by 3" `let x:v4i y:v4i z:v4i in x 3 v4i_shl end` `x 3 shl 0xffffffff band`
    each "v4i_shr by 7" `let x:v4i y:v4i z:v4i in x 7 v4i_shr end` `x 0xffffffff band 7 shr`
    each "v4i*" `let x:v4i y:v4i z:v4i in x y v4i* end` `x y * 0xffffffff band`
    each "v4i_abs" `let x:v4i y:v4i z:v4i in x v4i_abs end` `x dup 0 < if neg end 0xffffffff band`
    each "v4i_sar" `let x:v4i y:v4i z:v4i in x i 5 * 70 % v4i_sar end` `x i 4 / 5 * 70 % 31 min sar 0xffffffff band`
end
wrapping

#part_4 [*] -> [*]
word part_4
    each "v4i_sar by 9" `let x:v4i y:v4i z:v4i in x 9 v4i_sar end` `x 9 sar 0xffffffff band`
    each "v4i_splat" `let x:v4i y:v4i z:v4i in x v4i_1 v4i_splat end` `va i 4 / 16 * + 4 + u32@`
    each "v4i_splat_0" `let x:v4i y:v4i z:v4i in x v4i_splat_0 end` `va i 4 / 16 * + 0 + u32@`
    each "v4i_splat_1" `let x:v4i y:v4i z:v4i in x v4i_splat_1 end` `va i 4 / 16 * + 4 + u32@`
    each "v4i_splat_2" `let x:v4i y:v4i z:v4i in x v4i_splat_2 end` `va i 4 / 16 * + 8 + u32@`
    each "v4i_splat_3" `let x:v4i y:v4i z:v4i in x v4i_splat_3 end` `va i 4 / 16 * + 12 + u32@`
end
wrapping

#part_5 [*] -> [*]
word part_5
    each "v4i_reverse" `let x:v4i y:v4i z:v4i in x v4i_reverse end` `va i 4 / 16 * + i 3 band 3 bxor 4 * + u32@`
    each "v4i_rotate" `let x:v4i y:v4i z:v4i in x v4i_rotate end` `va i 4 / 16 * + i 3 band 1 + 3 band 4 * + u32@`
    each "v4i_swap" `let x:v4i y:v4i z:v4i in x v4i_swap end` `va i 4 / 16 * + i 3 band 2 bxor 4 * + u32@`
    each "v4i_swap_pairs" `let x:v4i y:v4i z:v4i in x v4i_swap_pairs end` `va i 4 / 16 * + i 3 band 1 bxor 4 * + u32@`
    each "v4i_zip_lo" `let x:v4i y:v4i z:v4i in x y v4i_zip_lo end` `i 1 band if vb else va end i 4 / 16 * + i 3 band 2 / 4 * + u32@`
    each "v4i_zip_hi" `let x:v4i y:v4i z:v4i in x y v4i_zip_hi end` `i 1 band if vb else va end i 4 / 16 * + i 3 band 2 / 2 + 4 * + u32@`
end
wrapping

#part_6 [*] -> [*]
word part_6
    each "v4i_lows" `let x:v4i y:v4i z:v4i in x y v4i_lows end` `i 2 band if vb else va end i 4 / 16 * + i 1 band 4 * + u32@`
    each "v4i_highs" `let x:v4i y:v4i z:v4i in x y v4i_highs end` `i 2 band if vb else va end i 4 / 16 * + i 1 band 2 + 4 * + u32@`
    each "v4i_make" `let x:v4i y:v4i z:v4i in x v4i_3 y v4i_0 x v4i_1 z v4i_2 v4i_make end` `i 3 band match [0] => va 12 + [1] => vb [2] => va 4 + [_] => vc 8 + end i 4 / 16 * + u32@`
    each "v4i_set_lane" `let x:v4i y:v4i z:v4i in x y v4i_1 i 3 band swap v4i_set_lane end` `i 3 band i 4 / 3 band == if vb i 4 / 16 * + 4 + else va i 4 * + end u32@`
    whole "v4i_0" `v4i_0` `p 0 + i32@`
    whole "v4i_1" `v4i_1` `p 4 + i32@`
end
wrapping

#part_7 [*] -> [*]
word part_7
    whole "v4i_2" `v4i_2` `p 8 + i32@`
    whole "v4i_3" `v4i_3` `p 12 + i32@`
    whole "v4i_lane" `i 3 band v4i_lane` `p i 3 band 4 * + i32@`
    whole "v4i_mask" `v4i_mask` `p 0 + u32@ 31 shr 1 * p 4 + u32@ 31 shr 2 * + p 8 + u32@ 31 shr 4 * + p 12 + u32@ 31 shr 8 * +`
    whole "v4i_sum" `v4i_sum` `p i32@ p 4 + i32@ + p 8 + i32@ + p 12 + i32@ + sext32`
    each "v4i>v4f" `let x:v4i y:v4i z:v4i in x v4i>v4f as v4i end` `x int>float _float_f32`
end
wrapping

#part_8 [*] -> [*]
word part_8
    each "v4i>v2f>v4i" `let x:v4i y:v4i z:v4i in x v4i>v2f v2f>v4i end` `i 2 band if 0 else x end 0xffffffff band`
    each "v4i>v16b" `let x:v4i y:v4i z:v4i in x v4i>v16b as v4i end` `va i 4 / 16 * + let p in 0 0 let r j in while j 4 < do p j 4 * + i32@ 0 max 255 min j 8 * shl r bor r! j 1 + j! end r end end`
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
    part_8
    0
end
