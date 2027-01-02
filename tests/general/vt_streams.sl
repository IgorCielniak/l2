# Random streams of text and escape sequences, in pieces of random sizes, on screens of
# random sizes: a number made of all that is on the screens, in the history and in the
# answers, as it was when vt.sl took each byte by itself.

import stdlib.sl
import strbuf.sl
import str.sl
import hma.sl
import tui/vt.sl

global seed
global sumx
[* | n:int] -> [* | r:int]
word rnd seed @ 6364136223846793005 * 1442695040888963407 + dup seed! 33 shr 0x7fffffff band swap % end
[* | x:int] -> [*]
word mix sumx @ bxor 1099511628211 * dup 29 shr bxor sumx! end
wrapping
[* | s:str] -> [*]
word mixs let s n in n mix n for i in s i + u8@ mix end end end

[* | sb:ptr] -> [* | sb:ptr]
word num let sb in 8 rnd match [0] => sb [1] => sb 300 rnd strbuf_append_int [2] => sb 200000 rnd strbuf_append_int [3] => sb 0 strbuf_append_int [_] => sb 30 rnd strbuf_append_int end end end

[* | sb:ptr] -> [* | sb:ptr]
word piece
    let sb in
        26 rnd match
            [0 | 1] => 100 rnd for sb 95 rnd 32 + strbuf_append_char sb! end
            [2] => sb "\r\n" strbuf_append sb!
            [3] => 3 rnd for sb "\n" strbuf_append sb! end
            [4] => sb 32 rnd strbuf_append_char sb!
            [5] => sb 256 rnd strbuf_append_char sb!
            [6] => sb "\e[" strbuf_append num ';' strbuf_append_char num 'H' strbuf_append_char sb!
            [7 | 8 | 9] =>
                sb "\e[" strbuf_append sb!
                6 rnd for sb num ';' strbuf_append_char sb! end
                sb num 'm' strbuf_append_char sb!
            [10] => sb "\e[38;2;" strbuf_append 256 rnd strbuf_append_int ";" strbuf_append 256 rnd strbuf_append_int ";7m" strbuf_append sb!
            [11] => sb "\e[48;5;" strbuf_append 256 rnd strbuf_append_int "m" strbuf_append sb!
            [12] => sb "\e[4:" strbuf_append 7 rnd strbuf_append_int "m" strbuf_append sb!
            [13 | 14] => sb "\e[" strbuf_append num 64 rnd 64 + strbuf_append_char sb!
            [15] => sb "\e[?" strbuf_append num 2 rnd if 'h' else 'l' end strbuf_append_char sb!
            [16] => sb "\e[" strbuf_append num ";" strbuf_append num 'r' strbuf_append_char sb!
            [17] => 12 rnd for sb 0x400 rnd 0x80 + strbuf_append_utf8 sb! end
            [18] => 9 rnd for sb 0x4e00 200 rnd + strbuf_append_utf8 sb! end
            [19] => 5 rnd for sb 0x1f600 60 rnd + strbuf_append_utf8 3 rnd 0 == if 0x200d strbuf_append_utf8 end 4 rnd 0 == if 0x301 strbuf_append_utf8 end sb! end
            [20] => 20 rnd for sb 0x2500 100 rnd + strbuf_append_utf8 sb! end
            [21] => sb "\e(" strbuf_append 2 rnd if '0' else 'B' end strbuf_append_char sb!
            [22] => sb 27 strbuf_append_char 96 rnd 32 + strbuf_append_char sb!
            [23] => sb "\e]8;;http://x" strbuf_append 9 rnd strbuf_append_int 7 strbuf_append_char "l\e]8;;\e\\" strbuf_append sb!
            [24] => 300 rnd for sb 'a' 26 rnd + strbuf_append_char sb! end
            [_] => 20 rnd for sb 256 rnd strbuf_append_char sb! end
        end
        sb
    end
end

[* | v:VT] -> [*]
word look
    VtStyle.size halloc as VtStyle let v:VT s:VtStyle in
        v vt_rows for r in
            v vt_cols for c in
                v r c vt_cell mix
                v r c s vt_cell_style s.attr@ mix s.fg@ mix s.bg@ mix s.line@ mix s.link@ if v.pool@ s.link@ vt_link mixs end
                v r c vt_cell_text over over mixs str_free
            end
            v r vt_row_text over over mixs str_free
            v r vt_row_wrapped? mix v r vt_row_flags mix
        end
        v vt_cursor mix mix v vt_pending mixs v vt_title mixs v vt_bells mix v vt_mouse mix v vt_alt? mix
        v vt_take_reply over over mixs str_free
        v vt_take_scrolled over over mixs str_free
        v vt_text mix over over mixs str_free
        v vt_history let n in
            n mix
            n for i in i 3 % 0 == if
                600 cells halloc let b in
                    v i b 600 vt_history_row let k in k mix k for j in b j cells + @ let c in c mix v.pool@ c 32 shr s vt_attr_style s.attr@ mix s.fg@ mix s.bg@ mix end end end
                    b hfree
                end
                v i vt_history_wrapped? mix v i vt_history_flags mix
            end end
        end
        s hfree
    end
end

word main
    200 let runs in
        runs for k in
            k 77 * 5 + seed!
            k 7 % 0 == if k sumx! end
            30 rnd 1 + 90 rnd 1 + vt_new as VT let v:VT in
                4 rnd match [0] => v 50 vt_history_limit [1] => v 1000 vt_history_limit [2] => v 1 vt_split_rows [_] => end
                12 for
                    256 strbuf_new 60 rnd 1 + for piece end let sb in
                        sb strbuf_str let a n in
                            while n do
                                6 rnd match [0] => 1 [1] => 7 rnd [2] => 40 rnd [_] => n end n min let m in v a m vt_feed m a+! n m - n! end
                            end
                        end
                        sb strbuf_free
                    end
                    3 rnd 0 == if v look end
                    9 rnd 0 == if v 30 rnd 1 + 90 rnd 1 + vt_resize end
                end
                v look
                v vt_free
            end
            k 50 % 49 == if sumx @ puti cr end
        end
        sumx @ puti cr
    end
    0
end
