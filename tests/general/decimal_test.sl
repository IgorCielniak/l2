import stdlib.sl
import hma.sl
import str.sl
import bigint.sl
import float.sl
import decimal.sl

# decimal.sl: the texts it reads and refuses, the numbers in a cell and those
# in a block beside each other, scales, trimming, integers, floats and bigs;
# at the end nothing is left on the heap.

#show [* | d:Dec] -> [*]
# Prints it, and frees it.
word show dup dec_to_str 2dup write_buf str_free space dec_free end

#num [*, addr:ptr | len:int] -> [* | d:Dec]
word num dec_parse not if "not a number" puts end end

#try_text [*, addr:ptr | len:int] -> [*]
word try_text dec_parse if show else "refused:" write_buf as int int>str write_buf space end end

#pays [*, total:Dec | days:int] -> [*]
# A total over some days, to the cent, and what the rounding leaves over.
word pays
    let total days in
        days dec_from_int let n in
            total n 2 ROUND_DOWN dec_div let a in
                a n dec_mul let given in
                    total given dec_sub let rest in
                        a dec_copy show given dec_copy show rest dec_copy show cr
                        rest dec_free
                    end
                    given dec_free
                end
                a dec_free
            end
            n dec_free
        end
    end
end

word main
    "12" try_text "-0.50" try_text ".5" try_text "5." try_text "+7.250" try_text "-0" try_text "-0.00" try_text "007.10" try_text cr
    "1e3" try_text "1.5e-3" try_text "1.25E+1" try_text "0e5" try_text "123456789012345678901234567890e-10" try_text cr
    "" try_text "-" try_text "." try_text "1.2.3" try_text " 1" try_text "1 " try_text "0x10" try_text "e5" try_text "1e" try_text
    "1e+" try_text "1e99999" try_text "1e5x" try_text "nan" try_text "--1" try_text cr

    1999 2 dec_new show -5 3 dec_new show 0 2 dec_new show -9223372036854775807 1 - 4 dec_new show 7 200 dec_new let a in a dec_scale puti space a dec_trim show a dec_free end cr
    "100.00" num let total in total 3 pays total 7 pays total dec_free end

    # equal, whatever the scale; the sign
    "1.0" num "1.000" num let a b in a b dec_cmp puti a dec_scale puti b dec_scale puti space a dec_free b dec_free end
    "-0.01" num let a in a dec_sign puti a dec_zero? puti a dec_abs show a dec_neg show a dec_free end
    "-123456789012345678901234567890.10" num let a in
        a dec_sign puti a dec_zero? puti space a dec_abs show a dec_neg show a dec_copy show a dec_free
    end cr

    # the edge of a cell: one more is a block, and back
    "36028797018963967" num "1" num let a one in
        a one dec_add let b in
            b show a one dec_neg dec_sub show
            "36028797018963968" num let c in c one dec_sub show c dec_free end
        end
        a dec_neg one dec_sub show a dec_free one dec_free
    end cr

    "2.500" num let a in a dec_trim show a dec_free end
    "300" num let a in a dec_trim show a dec_free end
    "0.000" num let a in a dec_trim show a dec_free end
    "-1234567890123456789012.34500" num let a in a dec_trim show a dec_free end cr

    "2.5" num let a in
        a ROUND_HALF_EVEN dec_to_int puti puti space a ROUND_HALF_UP dec_to_int puti puti space a dec_to_float f>str_short puts a dec_free
    end
    "9223372036854775807.4" num let a in a ROUND_DOWN dec_to_int puti space puti space a ROUND_UP dec_to_int puti space puti cr a dec_free end
    0.1 dec_from_float puti space show 1e22 dec_from_float puti space show -2.5e-7 dec_from_float puti space show
    1.0 0.0 f/ dec_from_float puti space dec_free cr

    "340282366920938463463374607431768211456" big_parse drop let b in
        b 6 dec_from_big let d in
            d dec_copy show
            d dec_to_big dup b big_cmp puti big_free
            d dec_free
        end
        b big_free
    end cr
    halloc_count puti cr
    0
end
