# text.sl's search over the pieces (matches across the joins, compared with
# a search of the flattened text), a large file mapped instead of read (with
# its edits and save), and a long chain of undo nodes freed.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import regex.sl
import text.sl

global g_seed
global g_step
# A pseudo-random number below n.
[* | n:int] -> [* | r:int]
word rnd
    g_seed @ 1103515245 * 12345 + 2147483647 band dup g_seed! 16 shr swap %
end

# index_of's answer from `from` on, as a position in the text.
[*, text:ptr, text_len:int, from:int, needle:ptr | needle_len:int] -> [* | pos:int]
word naive
    let t tn from nd ndn in
        from tn > if -1 ret end
        t from + tn from - nd ndn index_of
        dup 0 >= if from + end
    end
end

# 1 when tb_find differs from the search of the flattened text.
[*, tb:ptr, from:int, needle:ptr | needle_len:int] -> [* | bad:bool]
word check
    let tb from nd ndn in
        tb tb_text
        let t tn in
            t tn from nd ndn naive
            tb from nd ndn tb_find !=
            t tn str_free
        end
    end
end

# The searches of tb_regex_find from every position that differ from the
# regex's over the flattened text.
[*, tb:ptr, pattern:ptr, pattern_len:int | flags:int] -> [* | bad:any]
word rcheck
    let tb p pn fl in
        p pn fl regex_compile
        let re in
            tb tb_text
            let t tn in
                0 0 let from bad in
                    while from tn <= do
                        re t tn from regex_search_from
                        if re 0 regex_group else -1 -1 end
                        tb from re tb_regex_find
                        let s1 e1 s2 e2 in s1 s2 != e1 e2 != or if 1 bad+! end end
                        g_step @ from+!
                    end
                    bad
                end
                t tn str_free
            end
            re regex_free
        end
    end
end

word main
    7 g_seed! 1 g_step!
    # a text of a and b, cut into many pieces by inserts and deletes
    256 strbuf_new
    let sb in
        300 for sb 2 rnd 97 + strbuf_append_char drop end
        sb strbuf_str tb_from
        let tb in
            60 for
                tb tb tb_len 1 + rnd 4 rnd 0 == if "ab" else "ba" end tb_insert
                tb tb_len 3 > if tb tb tb_len 2 - rnd 2 tb_delete end
            end
            0
            # needles of 1 to 6 letters, from many positions
            200 for
                6 rnd 1 +
                let k in
                    k 16 + strbuf_new
                    let nb in
                        k for nb 2 rnd 97 + strbuf_append_char drop end
                        tb tb tb_len 20 + rnd 5 - nb strbuf_str check +
                        nb strbuf_free
                    end
                end
            end
            puti cr
            tb 0 "zzz" tb_find puti cr
            tb 0 "" tb_find puti cr
            tb 5 "" tb_find puti cr
            # the regex over the pieces, matches across their borders
            tb "ab+a" 0 rcheck puti
            tb "^ab" 0 rcheck puti
            tb "ba$" 0 rcheck puti
            tb "\\bab" 0 rcheck puti
            tb "(?<=ab)ba" 0 rcheck puti
            tb "(?<!a)b(?=a)" 0 rcheck puti
            tb "(ab)\\1" 0 rcheck puti
            tb "[a]{3}b" 0 rcheck puti cr
            tb tb_free
        end
        # a large edited buffer is searched in its pieces (the same answers)
        sb strbuf_free
        65536 strbuf_new
        let big in
            150000 for big "ab" strbuf_append drop end
            big strbuf_str tb_from
            let tb in
                300 for tb tb tb_len rnd "baab" tb_insert end
                40009 g_step!
                tb "ab+a" 0 rcheck puti
                tb "a(?<=ba)b" 0 rcheck puti
                tb "ba+b(?=ab)" 0 rcheck puti cr
                tb tb_free
            end
            big strbuf_free
        end
    end
    # a large file is mapped: no copy, edits and save as for a read one
    "tbfind" mkdtemp ignore
    let d dn in
        d dn "big.txt" path_join
        let p pn in
            8192 strbuf_new
            let sb in
                1000 for sb "0123456789 the line of the large file, with some words\n" strbuf_append drop end
                0
                while sb strbuf_len 4194304 < do
                    sb sb strbuf_str strbuf_append drop
                end
                drop
                p pn sb strbuf_str file_write ignore
                sb strbuf_len puti cr
                sb strbuf_free
            end
            p pn tb_open ignore
            let tb in
                tb tb_len puti cr
                tb tb_line_count puti cr
                tb 0 "words\n0123" tb_find puti cr
                tb tb_len 10 - 0 max tb swap "file, " tb_find puti cr
                tb 3 "mapped" tb_insert
                tb 0 5 tb_slice 2dup puts str_free
                tb tb tb_len 1 - "!" tb_insert
                tb tb_save ignore
                tb tb_free
            end
            p pn tb_open ignore
            let tb in
                tb tb_len puti cr
                tb 0 5 tb_slice 2dup puts str_free
                tb tb_free
            end
            p pn unlink ignore
            p pn str_free
        end
        d dn rmdir ignore
        d dn str_free
    end
    # 3000 changes, one below the other, are freed
    "" tb_from
    let tb in
        3000 for tb 0 "x" tb_insert end
        tb tb_len puti cr
        tb tb_free
    end
    0
end
