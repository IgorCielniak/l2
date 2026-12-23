# text.sl's search over the pieces (matches across the joins, compared with
# a search of the flattened text), a large file mapped instead of read (with
# its edits and save), and a long chain of undo nodes freed.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import libs/text.sl

global g_seed
#rnd [* | n] -> [* | r]
# A pseudo-random number below n.
word rnd
    g_seed @ 1103515245 * 12345 + 2147483647 band dup g_seed! 16 shr swap %
end

#naive [*, text, text_len, from, needle | needle_len] -> [* | pos]
# index_of's answer from `from` on, as a position in the text.
word naive
    with t tn from nd ndn in
        from @ tn @ > if -1 ret end
        t @ from @ + tn @ from @ - nd @ ndn @ index_of
        dup 0 >= if from @ + end
    end
end

#check [*, tb, from, needle | needle_len] -> [* | bad]
# 1 when tb_find differs from the search of the flattened text.
word check
    with tb from nd ndn in
        tb @ tb_text
        with t tn in
            t @ tn @ from @ nd @ ndn @ naive
            tb @ from @ nd @ ndn @ tb_find !=
            t @ tn @ str_free
        end
    end
end

word main
    7 g_seed!
    # a text of a and b, cut into many pieces by inserts and deletes
    256 strbuf_new
    with sb in
        300 for sb @ 2 rnd 97 + strbuf_append_char drop end
        sb @ strbuf_str tb_from
        with tb in
            60 for
                tb @ tb @ tb_len 1 + rnd 4 rnd 0 == if "ab" else "ba" end tb_insert
                tb @ tb_len 3 > if tb @ tb @ tb_len 2 - rnd 2 tb_delete end
            end
            0
            # needles of 1 to 6 letters, from many positions
            200 for
                6 rnd 1 +
                with k in
                    k @ 16 + strbuf_new
                    with nb in
                        k @ for nb @ 2 rnd 97 + strbuf_append_char drop end
                        tb @ tb @ tb_len 20 + rnd 5 - nb @ strbuf_str check +
                        nb @ strbuf_free
                    end
                end
            end
            puti cr
            tb @ 0 "zzz" tb_find puti cr
            tb @ 0 "" tb_find puti cr
            tb @ 5 "" tb_find puti cr
            tb @ tb_free
        end
        sb @ strbuf_free
    end
    # a large file is mapped: no copy, edits and save as for a read one
    "tbfind" mkdtemp drop
    with d dn in
        d @ dn @ "big.txt" path_join
        with p pn in
            8192 strbuf_new
            with sb in
                1000 for sb @ "0123456789 the line of the large file, with some words\n" strbuf_append drop end
                0
                while sb @ strbuf_len 4194304 < do
                    sb @ sb @ strbuf_str strbuf_append drop
                end
                drop
                p @ pn @ sb @ strbuf_str file_write drop
                sb @ strbuf_len puti cr
                sb @ strbuf_free
            end
            p @ pn @ tb_open drop
            with tb in
                tb @ tb_len puti cr
                tb @ tb_line_count puti cr
                tb @ 0 "words\n0123" tb_find puti cr
                tb @ tb_len 10 - 0 max tb @ swap "file, " tb_find puti cr
                tb @ 3 "mapped" tb_insert
                tb @ 0 5 tb_slice 2dup puts str_free
                tb @ tb @ tb_len 1 - "!" tb_insert
                tb @ tb_save drop
                tb @ tb_free
            end
            p @ pn @ tb_open drop
            with tb in
                tb @ tb_len puti cr
                tb @ 0 5 tb_slice 2dup puts str_free
                tb @ tb_free
            end
            p @ pn @ unlink drop
            p @ pn @ str_free
        end
        d @ dn @ rmdir drop
        d @ dn @ str_free
    end
    # 3000 changes, one below the other, are freed
    "" tb_from
    with tb in
        3000 for tb @ 0 "x" tb_insert end
        tb @ tb_len puti cr
        tb @ tb_free
    end
    0
end
