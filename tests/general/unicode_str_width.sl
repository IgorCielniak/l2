# str_width is the sum of the clusters' widths, and the clusters are where
# grapheme_len says, in texts of every kind of code point.
import stdlib.sl
import unicode.sl
import str.sl
import strbuf.sl

global g_seed
[* | n:int] -> [* | k:int]
word random g_seed @ 1103515245 * 12345 + 0x7fffffff band g_seed! g_seed @ 12 shr swap % end

[* | i:int] -> [* | cp:int]
word kind-cp
    match
        [0] => 0x61  [1] => 0x0D  [2] => 0x0A  [3] => 0x300  [4] => 0x200D
        [5] => 0xFE0F  [6] => 0x1F1E6  [7] => 0x1F468  [8] => 0x2764  [9] => 0x1100
        [10] => 0x1161  [11] => 0x11A8  [12] => 0xAC00  [13] => 0xAC01  [14] => 0x915
        [15] => 0x94D  [16] => 0x600  [17] => 0x903  [18] => 0x4E2D  [19] => 0xE9
        [20] => 0x20  [21] => 0x1F3FD  [22] => 0xAD  [23] => 0x93C  [_] => 0x7F
    end
end

[*] -> [* | int]
word main
    7 g_seed! 0 0 let wrong total in
        20000 for
            0 strbuf_new let sb in
                12 random for 27 random dup 25 < if kind-cp sb swap strbuf_append_utf8 drop else drop sb 0xC3 strbuf_append_char drop end end
                sb strbuf_data sb strbuf_len let s n in
                    s n str_width 0 s n let w sum a m in
                        while m 0 > do
                            a m grapheme_len let g in a g grapheme_width sum+! g a+! m g - m! end
                        end
                        w sum != if 1 wrong+! end
                        w total+!
                    end
                end
                sb strbuf_free
            end
        end
        wrong puti " wrong of " write_buf total puti cr
    end
    0
end
