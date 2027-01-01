# text.sl's texts of any size (tb_open_large) compared with the same text held
# in memory: random edits, lines from any place on, searches both ways, undo,
# saving in parts, lines that end in CR LF, a file cut while it is open.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import core/linux.sl
import regex.sl
import text.sl
import map_guard.sl

# The value, or the error in its place.
[*, v:any | err:Err] -> [* | v:any]
inline word either dup if nip else drop end end

global g_seed
[* | n:int] -> [* | k:int]
word rnd g_seed @ 1103515245 * 12345 + 2147483647 band dup g_seed! 8 shr swap % end

global g_bad
[*, a:int, b:int | what:str] -> [*]
word same
    let a b wa wn in a b != if wa wn write_buf " " write_buf a puti " " write_buf b puti cr 1 g_bad+! end end
end

# Lines of words, about n bytes.
[* | n:int] -> [*, addr:ptr | len:int]
word some-lines
    let n in
        n 200 + strbuf_new
        while dup strbuf_len n < do
            20 rnd 0 == if 400 rnd else 80 rnd end for
                97 20 rnd + dup 100 == if drop 32 end strbuf_append_char
            end
            10 strbuf_append_char
        end
        strbuf_detach
    end
end

[*, big:ptr | plain:ptr] -> [*]
word texts-same
    let x y in
        x tb_len y tb_len "length" same
        x tb_text y tb_text
        let xa xn ya yn in
            xa xn ya yn streq 1 "text" same
            xa xn str_free ya yn str_free
        end
    end
end

# A place, its line and the lines around it, and what is found from there.
[*, big:ptr, plain:ptr | re:ptr] -> [*]
word look
    let x y re in
        y tb_len 1 + rnd 30 rnd 0 == if 20000 else 200 end rnd 2 rnd if neg end
        let at d in
            x at tb_byte y at tb_byte "byte" same
            x at tb_line_of y at tb_line_of
            let lx ly in
                x lx tb_line_start y ly tb_line_start "line start" same
                x lx tb_line_end y ly tb_line_end "line end" same
                ly d + 0 max y tb_line_count 1 - min ly - d!
                x lx d + tb_line_start y ly d + tb_line_start "line start on" same
                x lx d + tb_line_end y ly d + tb_line_end "line end on" same
                x at tb_true_line dup 0 >= if ly "true line" same else drop end
                8 rnd 0 == if x ly tb_true_start y ly tb_line_start "true start" same end
            end
            4 rnd 0 == if
                x at re tb_regex_find y at re tb_regex_find
                let xs xe ys ye in xs ys "found" same xe ye "found to" same end
                # (the last one before: by going on from the start)
                x at re tb_regex_find_back drop
                let xs in
                    -1 0 let best from in
                        y tb_text let t tn in
                            begin
                                re t tn from regex_search_from not if break end
                                re 0 regex_group
                                let s e in s at >= if break end s best! e s 1 + max from! end
                            again
                            t tn str_free
                        end
                        xs best "found back" same
                    end
                end
                x at "bca" tb_find y at "bca" tb_find "text found" same
            end
        end
    end
end

[*, big:ptr | plain:ptr] -> [*]
word change
    let x y in
        y tb_len 1 + rnd 5 rnd 0 == if 3000 else 20 end rnd
        let at n in
            4 rnd
            let how in
                how 0 == if x at n tb_delete y at n tb_delete
                elif how 1 == if x at n "one\ntwo" tb_replace y at n "one\ntwo" tb_replace
                elif how 2 == if x at "xyz" tb_insert y at "xyz" tb_insert
                else x at "a\n\nb\n" tb_insert y at "a\n\nb\n" tb_insert end
            end
        end
        6 rnd 0 == if x tb_undo y tb_undo "undo" same end
        9 rnd 0 == if x tb_redo y tb_redo "redo" same end
    end
end

[*, path:ptr | path_len:int] -> [*]
word round
    let p pn in
        600000 2500000 rnd + some-lines
        let a n in
            p pn a n file_write ignore
            a n tb_from a n str_free
        end
        p pn tb_open_large as int 0 "large" same
        "[b-e]+a\\b" 0 regex_compile
        let y x re in
            200 for i in
                x y re look
                3 rnd 0 == if x y change end
                9 rnd 0 == if x tb_settle drop end
                20 rnd 0 == if x 300000 tb_count_more drop end
                g_bad @ 5 > if break end
                i 90 == i 150 == or if
                    x tb_save as int 0 "saved" same
                    x tb_modified? 0 "not modified" same
                    x y texts-same
                    p pn file_read ignore y tb_text
                    let fa fn ya yn in fa fn ya yn streq 1 "file" same fa fn str_free ya yn str_free end
                end
            end
            while x 1000000 tb_count_more do end
            x tb_settle drop
            x tb_line_count y tb_line_count "lines" same
            x y texts-same
            while y tb_undo do end
            while x tb_undo do end
            x tb_settle drop
            x y texts-same
            re regex_free x tb_free y tb_free
        end
    end
end

[*, addr:ptr | len:int] -> [*]
word show
    let a n in n for i in a i + u8@ dup 13 == if drop "\\r" write_buf elif dup 10 == if drop "\\n" write_buf else putc end end cr end
end

word main
    map_guard ignore
    "tblarge" mkdtemp ignore
    let d dn in
        d dn "t" path_join
        let p pn in
            5 for i in i 31 * 7 + g_seed! p pn round g_bad @ if "seed " write_buf i 31 * 7 + puti cr break end end
            "compared" puts
            # CR LF: not a part of the lines, put in where lines are added
            p pn "one\r\ntwo\r\nthree\r\n" file_write ignore
            p pn 384 chmod ignore
            p pn tb_open_large if "cannot open" die end
            let tb in
                tb tb_crlf? puti " " write_buf tb 1 tb_line 2dup show str_free
                tb 4 tb_line_start puti cr
                tb tb 1 tb_line_end "\nmore" tb_insert
                tb tb_save as int puti " " write_buf p pn file_mode ignore 511 band puti cr
                p pn file_read ignore 2dup show str_free
                tb p pn "2" str_cat 2dup >r >r tb_save_copy as int puti r> r> 2dup file_size either puti cr 2dup unlink ignore str_free
                tb tb_free
            end
            # one line without an end, UTF-8 characters at the breaks
            p pn "€" 100000 str_repeat 2dup >r >r file_write ignore r> r> str_free
            p pn tb_open_large if "cannot open" die end
            let tb in
                tb tb_line_count drop while tb 1000000 tb_count_more do end tb tb_settle drop
                tb tb_line_count puti cr
                5 for i in tb i tb_line_start dup puti " " write_buf tb swap tb_soft? puti " " write_buf end cr
                tb 299999 tb_true_line puti cr
                # cut by another program: zeros, no saving
                p pn 0 _fs_cpath ignore 5000 syscall.truncate drop
                tb 250000 tb_byte puti " " write_buf tb tb_cut? puti " " write_buf tb tb_changed_on_disk? puti cr
                tb 0 "x" tb_insert tb tb_save as int puti cr
                tb tb_free
            end
            p pn unlink ignore
            p pn tb_open_large as int puti drop cr
            p pn "" file_write ignore p pn tb_open_large as int puti drop cr
            p pn unlink ignore p pn str_free
        end
        d dn rmdir as int puti cr d dn str_free
    end
    0
end
