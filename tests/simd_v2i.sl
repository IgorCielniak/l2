# The words of simd.sl on 2 integers of 64 bits, each lane against core.sl's.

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
            vo i 16 * + va i 16 * + v2i@ vb i 16 * + v2i@ vc i 16 * + v2i@ $op v2i!
            i 1 + i!
        end
    end
    0 0
    let i bad in
        while i 128 < do
            va i 8 * + @ vb i 8 * + @ vc i 8 * + @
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
            va i 16 * + v2i@ $op as int va i 16 * + let p in $ref end as int != if bad 1 + bad! end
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
    each "v2i+" `let x:v2i y:v2i z:v2i in x y v2i+ end` `x y +`
    each "v2i-" `let x:v2i y:v2i z:v2i in x y v2i- end` `x y -`
    each "v2i_neg" `let x:v2i y:v2i z:v2i in x v2i_neg end` `x neg`
    each "v2i==" `let x:v2i y:v2i z:v2i in x y v2i== end` `x y == neg`
    each "v2i!=" `let x:v2i y:v2i z:v2i in x y v2i!= end` `x y != neg`
    each "v2i<" `let x:v2i y:v2i z:v2i in x y v2i< end` `x y < neg`
end
wrapping

#part_1 [*] -> [*]
word part_1
    each "v2i<=" `let x:v2i y:v2i z:v2i in x y v2i<= end` `x y <= neg`
    each "v2i>" `let x:v2i y:v2i z:v2i in x y v2i> end` `x y > neg`
    each "v2i>=" `let x:v2i y:v2i z:v2i in x y v2i>= end` `x y >= neg`
    each "v2i_min" `let x:v2i y:v2i z:v2i in x y v2i_min end` `x y min`
    each "v2i_max" `let x:v2i y:v2i z:v2i in x y v2i_max end` `x y max`
    each "v2i_and" `let x:v2i y:v2i z:v2i in x y v2i_and end` `x y band`
end
wrapping

#part_2 [*] -> [*]
word part_2
    each "v2i_or" `let x:v2i y:v2i z:v2i in x y v2i_or end` `x y bor`
    each "v2i_xor" `let x:v2i y:v2i z:v2i in x y v2i_xor end` `x y bxor`
    each "v2i_andnot" `let x:v2i y:v2i z:v2i in x y v2i_andnot end` `x y bnot band`
    each "v2i_not" `let x:v2i y:v2i z:v2i in x v2i_not end` `x bnot`
    each "v2i_select" `let x:v2i y:v2i z:v2i in x y v2i> z y v2i_select end` `x y > if z else y end`
    each "v2i_shl" `let x:v2i y:v2i z:v2i in x i 5 * 70 % v2i_shl end` `x i 2 / 5 * 70 % dup 63 > if 2drop 0 else shl end`
end
wrapping

#part_3 [*] -> [*]
word part_3
    each "v2i_shr" `let x:v2i y:v2i z:v2i in x i 5 * 70 % v2i_shr end` `x i 2 / 5 * 70 % dup 63 > if 2drop 0 else shr end`
    each "v2i_shl by 3" `let x:v2i y:v2i z:v2i in x 3 v2i_shl end` `x 3 shl`
    each "v2i_shr by 7" `let x:v2i y:v2i z:v2i in x 7 v2i_shr end` `x 7 shr`
    each "v2i_mul32" `let x:v2i y:v2i z:v2i in x y v2i_mul32 end` `x 0xffffffff band y 0xffffffff band *`
    each "v2i_splat" `let x:v2i y:v2i z:v2i in x v2i_1 v2i_splat end` `va i 2 / 16 * + 8 + @`
    each "v2i_make" `let x:v2i y:v2i z:v2i in x v2i_1 y v2i_0 v2i_make end` `i 1 band if vb i 2 / 16 * + else va i 8 * + 8 + end @`
end
wrapping

#part_4 [*] -> [*]
word part_4
    each "v2i_set_lane" `let x:v2i y:v2i z:v2i in x y v2i_0 i 1 band swap v2i_set_lane end` `i 1 band i 2 / 1 band == if vb i 2 / 16 * + else va i 8 * + end @`
    each "v2i_swap" `let x:v2i y:v2i z:v2i in x v2i_swap end` `va i 1 bxor 8 * + @`
    each "v2i_zip_lo" `let x:v2i y:v2i z:v2i in x y v2i_zip_lo end` `i 1 band if vb else va end i 2 / 16 * + @`
    each "v2i_zip_hi" `let x:v2i y:v2i z:v2i in x y v2i_zip_hi end` `i 1 band if vb else va end i 2 / 16 * + 8 + @`
    whole "v2i_0" `v2i_0` `p @`
    whole "v2i_1" `v2i_1` `p 8 + @`
end
wrapping

#part_5 [*] -> [*]
word part_5
    whole "v2i_lane" `i 1 band v2i_lane` `p i 1 band 8 * + @`
    whole "v2i_mask" `v2i_mask` `p @ 63 shr p 8 + @ 63 shr 2 * +`
    whole "v2i_sum" `v2i_sum` `p @ p 8 + @ +`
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
