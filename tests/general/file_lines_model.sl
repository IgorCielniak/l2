# file_lines.sl compared with a plain count of the same bytes: lines short and
# long, stretches with no newline at all (with UTF-8 characters across their
# ends), looked at in any order.

import stdlib.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import file_lines.sl

global g_seed
[* | n:int] -> [* | k:int]
word rnd g_seed @ 1103515245 * 12345 + 2147483647 band dup g_seed! 8 shr swap % end

# A text of about n bytes.
[* | n:int] -> [*, addr:ptr | len:int]
word some-text
    let n in
        n 70000 + strbuf_new
        while dup strbuf_len n < do
            10 rnd
            let how in
                how 6 < if 200 for 60 rnd for 97 26 rnd + strbuf_append_char end 10 strbuf_append_char end
                elif how 8 < if 3000 for 10 strbuf_append_char end
                elif how 8 == if 4 rnd for 97 strbuf_append_char end 40000 rnd for "é€" strbuf_append end
                else 200000 rnd for 98 strbuf_append_char end end
            end
        end
        strbuf_detach
    end
end

# The places after each break, as the top of file_lines.sl says it, with a 1
# below for one that is in the file.
[*, a:ptr | n:int] -> [* | starts:ptr]
word plain-breaks
    1024 da_new
    let a n out_ in
        0
        let c in
            while c n < do
                a c + n c - 65536 min 10 count_byte
                let nl in
                    nl if
                        n c - 65536 min for i in a c + i + u8@ 10 == if out_ c i + 1 + 2 * 1 + da_push out_! end end
                    elif c 65536 + n < if
                        # (before a character that goes on past the end)
                        c 65536 +
                        while a over + u8@ 192 band 128 == over c 65532 + > and do 1 - end
                        out_ swap 2 * da_push out_!
                    end
                end
                65536 c+!
            end
        end
        out_
    end
end

global g_bad
[*, a:int, b:int | what:str] -> [*]
word same
    let a b wa wn in a b != if wa wn write_buf " " write_buf a puti " " write_buf b puti cr 1 g_bad+! end end
end

# Everything known: as the plain list has it.
[*, f:FileLines, br:ptr | n:int] -> [*]
word check-all
    let f br n in
        f fl_last_line br da_len "last" same
        0
        let true_ in
            br da_len for i in
                br i da_get
                let e in
                    e 1 band true_+!
                    f i 1 + fl_need 0 "need" same
                    f i 1 + fl_start e 2 / "start" same
                    f e 2 / fl_line_of i 1 + "line of start" same
                    f e 2 / 1 - fl_line_of i "line of end" same
                    i 7 % 0 == if f e 2 / fl_true true_ "true" same end
                    e 1 band i 101 % 0 == and if f true_ fl_true_start e 2 / "true start" same end
                end
                g_bad @ 5 > if ret end
            end
            f true_ 1 + fl_true_start -1 "past the end" same
        end
        f fl_counted n "counted" same
    end
end

# A walk of k lines from the place, down or up: the places the plain list has.
[*, f:FileLines, br:ptr, n:int, at:int, k:int | dir:int] -> [*]
word go-lines
    let f br n at k d in
        # (the plain line of the place)
        0 br da_len
        let lo hi in
            while lo hi < do lo hi + 2 / dup br swap da_get 2 / at <= if 1 + lo! else hi! end end
            f at fl_line_of k d * +
            let v in
                f v fl_need v+!
                lo k d * + 0 max br da_len min
                let want in
                    f v fl_start want if br want 1 - da_get 2 / else 0 end "walk" same
                end
            end
        end
    end
end

[* | seed:int] -> [*]
word round
    g_seed!
    "flmodel" mkdtemp ignore
    let d dn in
        d dn "t" path_join 600000 1200000 rnd + some-text
        let p pn a n in
            p pn a n file_write ignore
            a n plain-breaks
            let br in
                p pn fl_open ignore as FileLines
                let f in
                    f fl_counted 0 "none counted" same
                    # (jumps, walks, now and then settled, now and then counted on)
                    40 for i in
                        f br n n rnd 40 rnd 0 == if 200000 rnd else 300 rnd end 2 rnd 2 * 1 - go-lines
                        9 rnd 0 == if f fl_settle drop end
                        12 rnd 0 == if f FL_BLOCK fl_count drop end
                        g_bad @ 5 > if break end
                    end
                    while f 1000000 fl_count do end
                    f fl_settle drop
                    f fl_unsettled? 0 "settled" same
                    f br n check-all
                    f fl_changed? 0 "unchanged" same
                    f fl_close
                end
                br da_free
            end
            p pn unlink ignore p pn str_free a n str_free
        end
        d dn rmdir ignore d dn str_free
    end
end

word main
    3 for i in i 77 * 5 + round g_bad @ if "seed " write_buf i 77 * 5 + puti cr 1 ret end end
    "ok" puts
    "/nonexistent" fl_open as int puti drop cr
    "/tmp" fl_open as int puti drop cr
    "/dev/null" fl_open as int puti drop cr
    0
end
