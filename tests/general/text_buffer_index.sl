# text.sl's piece index: bytes, lines and regex over a buffer cut into
# many pieces, compared with the flattened text.

import stdlib.sl
import str.sl
import strbuf.sl
import regex.sl
import libs/text.sl

global g_seed
word rnd
    g_seed @ 1103515245 * 12345 + 2147483647 band dup g_seed swap ! 16 shr swap %
end

word main
    5 g_seed swap !
    "line one\nline two\n\nlast line" tb_from
    with tb in
        80 for
            tb @ tb @ tb_len 1 + rnd 3 rnd 0 == if "ab\n" else "x" end tb_insert
            tb @ tb_len 4 > if tb @ tb @ tb_len 3 - rnd 2 tb_delete end
            # undo now and then, then edit on
            5 rnd 0 == if tb @ tb_undo drop end
        end
        0
        tb @ tb_text
        with t tn in
            tn @ for
                tb @ r@ 1 - tb_byte t @ r@ 1 - + c@ != +
            end
            puti cr
            0 0
            with nl bad in
                tn @ 1 + for
                    # the line of each position: the newlines before it
                    t @ r@ 1 - 10 count_byte drop
                end
                tn @ for
                    tb @ r@ 1 - tb_line_of
                    t @ r@ 1 - 10 count_byte
                    != bad @ + bad swap !
                end
                bad @ puti cr
            end
            tb @ tn @ tb_byte puti cr
            t @ tn @ str_free
        end
        tb @ tb_free
    end
    "a1 b22 c333" tb_from
    with tb in
        "[0-9]+" 0 regex_compile
        with re in
            tb @ 0 re @ tb_regex_find swap puti puti cr
            tb @ 0 "99" tb_insert
            tb @ 0 re @ tb_regex_find swap puti puti cr
            tb @ tb_free
        end
    end
    0
end
