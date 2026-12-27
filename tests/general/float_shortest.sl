import stdlib.sl
import arr.sl
import str.sl
import float.sl
import gvars.sl

# Doubles of many sizes as f>str_short, f>str_e and f>str_f write them (the
# expected text is Python's repr, %e and %f of the same bits), and the first
# read back; then texts str>float reads, near and at a tie, with the bits.

global seed

#bits [*] -> [* | x:int]
word bits
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    dup 29 shr bxor 7046029254386353131 * dup 32 shr bxor
end
wrapping

word rnd bits 1 shr swap % end

#hex [* | x:int] -> [*]
word hex int>hex write_buf end

#show [* | x:int] -> [*]
word show
    let x:int in
        x hex " " write_buf
        x as float f>str_short 2dup write_buf
        str>float 0 == swap as int x != or if " (not read back)" write_buf end
        12 rnd let p in " " write_buf p puti " " write_buf x as float p f>str_e write_buf end
        18 rnd let p in " " write_buf p puti " " write_buf x as float p f>str_f write_buf end
        cr
    end
end

#read-one [*, addr:ptr | len:int] -> [*]
word read-one
    let s:str in
        s write_buf " " write_buf
        s str>float puti " " write_buf as int hex cr
    end
end

word main
    2024 seed!
    # the powers of 2, whose neighbours are not as far on both sides
    1023 120 - 1023 121 + range j in j 52 shl show end
    900 for
        7 rnd match
            [0] => bits dup as float fnan? if drop 1 end
            [1] => 1023 60 rnd 30 - + 52 shl bits 12 shr bor
            [2] => 1000000 rnd int>float 1000.0 f/ as int
            [3] => 1000 rnd int>float 10.0 f/ as int 3 rnd +
            [4] => bits 12 shr
            [5] => 1000 rnd int>float 0.5 f+ 8.0 f/ as int
            [_] => 1 62 rnd shl rnd int>float as int
        end
        show
    end
    0 show 1 63 shl show 1 show
    "9007199254740993 9007199254740992 9007199254740994.9999 9007199254740995 1e22 1e23 1e27 1e28 1e-27 1e-28 123456789012345678e-27 9999999999999999999e27 9999999999999999999e-27 18446744073709551615 1844674407370955161.5e1 0.1 -0.1 -0 0e5 .5 5. 00000000000000000000001.5 1.7976931348623157e308 1.7976931348623159e308 4.9e-324 2.4703282292062328e-324 2.4703282292062327e-324 9007199254740993e-1 4503599627370497.5 4503599627370496.5 4503599627370496.50000000000000000001 0.000000000000000000000000000000000000000000001 1e99999 1e-99999 1e e1 . - + 1.2.3 1e5.5 0x10 1e+ 12a +1.5E+3" " " split
    dup strlist_foreach read-one end strlist_free
    " 1" read-one "1 " read-one "" read-one
    0
end
