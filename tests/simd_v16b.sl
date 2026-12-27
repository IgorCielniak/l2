# The words of simd.sl on 16 bytes, each lane against core.sl's.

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
            vo i 16 * + va i 16 * + v16b@ vb i 16 * + v16b@ vc i 16 * + v16b@ $op v16b!
            i 1 + i!
        end
    end
    0 0
    let i bad in
        while i 1024 < do
            va i 1 * + u8@ vb i 1 * + u8@ vc i 1 * + u8@
            let x y z in $ref end as int
            vo i 1 * + u8@ != if bad 1 + bad! end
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
            va i 16 * + v16b@ $op as int va i 16 * + let p in $ref end as int != if bad 1 + bad! end
            i 1 + i!
        end
        $name bad told
    end
` emit ;

#number [* | n:int] -> [* | x:byte]
# 0, 255, 127, 128 and the others.
word number
    let n in
        n 9 %
        match
            [0] => 0
            [1] => 255
            [2] => 127
            [3] => 128
            [_] => n 167 * 13 + 255 band
        end
        as byte
    end
end

#fill [*] -> [*]
word fill
    0
    let i in
        while i 1024 < do
            va i 1 * + i number u8!
            vb i 1 * + i 5 % if i 7 * 3 + else i end number u8!
            vc i 1 * + i 13 * 5 + 3 / number u8!
            i 1 + i!
        end
    end
end

#part_0 [*] -> [*]
word part_0
    each "v16b+" `let x:v16b y:v16b z:v16b in x y v16b+ end` `x y + 255 band`
    each "v16b-" `let x:v16b y:v16b z:v16b in x y v16b- end` `x y - 255 band`
    each "v16b_adds" `let x:v16b y:v16b z:v16b in x y v16b_adds end` `x y + 255 min`
    each "v16b_subs" `let x:v16b y:v16b z:v16b in x y v16b_subs end` `x y - 0 max`
    each "v16b_adds_signed" `let x:v16b y:v16b z:v16b in x y v16b_adds_signed end` `x sext8 y sext8 + 127 min -128 max 255 band`
    each "v16b_subs_signed" `let x:v16b y:v16b z:v16b in x y v16b_subs_signed end` `x sext8 y sext8 - 127 min -128 max 255 band`
end
wrapping

#part_1 [*] -> [*]
word part_1
    each "v16b_avg" `let x:v16b y:v16b z:v16b in x y v16b_avg end` `x y + 1 + 2 /`
    each "v16b_min" `let x:v16b y:v16b z:v16b in x y v16b_min end` `x y min`
    each "v16b_max" `let x:v16b y:v16b z:v16b in x y v16b_max end` `x y max`
    each "v16b==" `let x:v16b y:v16b z:v16b in x y v16b== end` `x y == neg 255 band`
    each "v16b!=" `let x:v16b y:v16b z:v16b in x y v16b!= end` `x y != neg 255 band`
    each "v16b<" `let x:v16b y:v16b z:v16b in x y v16b< end` `x y < neg 255 band`
end
wrapping

#part_2 [*] -> [*]
word part_2
    each "v16b<=" `let x:v16b y:v16b z:v16b in x y v16b<= end` `x y <= neg 255 band`
    each "v16b>" `let x:v16b y:v16b z:v16b in x y v16b> end` `x y > neg 255 band`
    each "v16b>=" `let x:v16b y:v16b z:v16b in x y v16b>= end` `x y >= neg 255 band`
    each "v16b_and" `let x:v16b y:v16b z:v16b in x y v16b_and end` `x y band`
    each "v16b_or" `let x:v16b y:v16b z:v16b in x y v16b_or end` `x y bor`
    each "v16b_xor" `let x:v16b y:v16b z:v16b in x y v16b_xor end` `x y bxor`
end
wrapping

#part_3 [*] -> [*]
word part_3
    each "v16b_andnot" `let x:v16b y:v16b z:v16b in x y v16b_andnot end` `x y bnot band`
    each "v16b_not" `let x:v16b y:v16b z:v16b in x v16b_not end` `x bnot 255 band`
    each "v16b_select" `let x:v16b y:v16b z:v16b in x y v16b> z y v16b_select end` `x y > if z else y end`
    each "v16b_splat" `let x:v16b y:v16b z:v16b in x 5 v16b_lane v16b_splat end` `va i 16 / 16 * + 5 + u8@`
    each "v16b_set_lane" `let x:v16b y:v16b z:v16b in x y 11 v16b_lane i 15 band swap v16b_set_lane end` `i 15 band i 16 / 15 band == if vb i 16 / 16 * + 11 + else va i + end u8@`
    each "v16b_zip_lo" `let x:v16b y:v16b z:v16b in x y v16b_zip_lo end` `i 1 band if vb else va end i 16 / 16 * + i 15 band 2 / + u8@`
end
wrapping

#part_4 [*] -> [*]
word part_4
    each "v16b_zip_hi" `let x:v16b y:v16b z:v16b in x y v16b_zip_hi end` `i 1 band if vb else va end i 16 / 16 * + i 15 band 2 / 8 + + u8@`
    whole "v16b_lane" `i 15 band v16b_lane` `p i 15 band + u8@`
    whole "v16b_mask" `v16b_mask` `0 0 let r j in while j 16 < do p j + u8@ 7 shr j shl r bor r! j 1 + j! end r end`
    whole "v16b_sum" `v16b_sum` `0 0 let r j in while j 16 < do p j + u8@ r + r! j 1 + j! end r end`
    whole "v16b_diff" `vb i 16 * + v16b@ v16b_diff` `0 0 let r j in while j 16 < do p j + u8@ vb i 16 * + j + u8@ - dup 0 < if neg end r + r! j 1 + j! end r end`
    whole "v16b_diffs" `vb i 16 * + v16b@ v16b_diffs v2i_sum` `0 0 let r j in while j 16 < do p j + u8@ vb i 16 * + j + u8@ - dup 0 < if neg end r + r! j 1 + j! end r end`
    whole "v16b_diffs v2i_1" `vb i 16 * + v16b@ v16b_diffs v2i_1` `0 0 let r j in 8 j! while j 16 < do p j + u8@ vb i 16 * + j + u8@ - dup 0 < if neg end r + r! j 1 + j! end r end`
    each "v16b>v4i" `let x:v16b y:v16b z:v16b in x v16b>v4i as v16b end` `i 3 band if 0 else va i 16 / 16 * + i 15 band 4 / + u8@ end`
end
wrapping

word main
    fill
    part_0
    part_1
    part_2
    part_3
    part_4
    0
end
