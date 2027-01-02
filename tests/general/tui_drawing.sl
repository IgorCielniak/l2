# Random text, boxes and bars drawn on screens of random sizes, each shown by the terminal
# of vt.sl; views and tables of random texts: a number made of all of it, as it was when
# tui.sl took each character by itself and table.sl compared texts to sort them.

import stdlib.sl
import str.sl
import strbuf.sl
import hma.sl
import fs.sl
import tui/tui.sl
import tui/table.sl
import tui/vt.sl
import lang/is.sl

global seed
global sumx
global mem:Fd
global wrong
global simple    # 1: only characters all terminals have the same width for
[* | n:int] -> [* | r:int]
word rnd seed @ 6364136223846793005 * 1442695040888963407 + dup seed! 33 shr 0x7fffffff band swap % end
wrapping
[* | x:int] -> [*]
word mix sumx @ bxor 1099511628211 * dup 29 shr bxor sumx! end
wrapping
[* | s:str] -> [*]
word mixs let s n in n mix n for i in s i + u8@ mix end end end
[* | s:str] -> [*]
word mixf over over mixs str_free end

[*, sb:ptr | kind:int] -> [* | sb:ptr]
word piece
    let sb kind in
        22 rnd simple @ if dup is? [9 | 10 | 12 | 13 | 14 | 15 | 20] if drop 0 end end match
            [0 | 1 | 2 | 3] => 30 rnd for sb 95 rnd 32 + strbuf_append_char sb! end
            [4 | 5 | 6] => 9 rnd for sb 'a' 26 rnd + strbuf_append_char sb! end sb ' ' strbuf_append_char sb!
            [7 | 8] => 12 rnd for sb 0xa0 0x260 rnd + strbuf_append_utf8 sb! end
            [9] => 6 rnd for sb 0x4e00 200 rnd + strbuf_append_utf8 sb! end
            [10] => 3 rnd for sb 0x1f600 60 rnd + strbuf_append_utf8 3 rnd 0 == if 0x200d strbuf_append_utf8 end 4 rnd 0 == if 0xfe0f strbuf_append_utf8 end sb! end
            [11] => 8 rnd for sb 0x2500 100 rnd + strbuf_append_utf8 sb! end
            [12] => 2 rnd 1 + for sb 0x300 110 rnd + strbuf_append_utf8 sb! end
            [13] => 5 rnd for sb 0x1f1e6 26 rnd + strbuf_append_utf8 sb! end
            [14] => 4 rnd for sb 0xac00 60 rnd + strbuf_append_utf8 sb! end 3 rnd for sb 0x1100 0x100 rnd + strbuf_append_utf8 sb! end
            [15] => sb 0x600 8 rnd + strbuf_append_utf8 sb!
            [16] => sb 32 rnd strbuf_append_char sb!
            [17] => sb 128 128 rnd + strbuf_append_char sb!
            [18] => sb 9 strbuf_append_char sb!
            [19] => 6 rnd for sb ' ' strbuf_append_char sb! end
            [20] => 5 rnd for sb 0x900 0x80 rnd + strbuf_append_utf8 sb! end
            [_] => kind if sb 10 strbuf_append_char sb! end 200 rnd 0 == if 60 rnd for sb 'x' strbuf_append_char sb! end end
        end
        sb
    end
end
[*, n:int | kind:int] -> [* | own s:str]
word text let n kind in 16 strbuf_new n rnd for kind piece end strbuf_detach end end
[*] -> [* | a:int]
word attr 256 rnd 5 rnd 0 == if 300 rnd 1 - tui_fg end 5 rnd 0 == if 256 rnd tui_bg end 9 rnd 0 == if 4 rnd 60 * 3 rnd 9 tui_rgb tui_fg end end

[*, scr:ptr | v:VT] -> [*]
word shown
    let scr v:VT in v "\e[?7l" vt_feed
        mem@ 0 syscall.ftruncate drop mem@ 0 0 syscall.lseek drop
        scr tui_render
        mem@ 0 0 syscall.lseek drop
        mem@ fd_read_all ignore let a n in v a n vt_feed a n str_free end
        scr tui_rows for r in scr tui_cols for c in scr r c tui_cell mix mix end end
        scr tui_rows for r in scr tui_cols for c in
            simple @ if v r c vt_cell mix v r c vt_cell_text mixf end
        end end
        # (the terminal shows what the screen holds)
        simple @ if scr tui_rows for r in scr tui_cols for c in
            v r c vt_cell_text scr r c tui_cell_text let a an b bn in a an b bn streq not if 1 wrong+! end a an str_free b bn str_free end
        end end end
        v vt_cursor mix mix v vt_cursor_shown? mix
        scr tui_text mixf
    end
end

word main
    60 1 syscall.dup let runs out in
    "tui" drop 0 syscall.memfd_create as Fd mem! mem@ 1 syscall.dup2 drop
    1 tui_truecolor
    runs for k in
        k 91 * 7 + seed!
 k 2 % simple!
        20 rnd 1 + 70 rnd 1 + let rows cols in
        rows cols tui_screen_new rows cols vt_new as VT let scr v:VT in v "\e[?7l" vt_feed
            12 for
                4 rnd 0 == if scr tui_clear end
                25 rnd for
                    14 rnd match
                        [0 | 1 | 2 | 3] => 12 0 text let s n in scr 22 rnd 1 - 90 rnd 10 - s n attr tui_put mix s n str_free end
                        [4] => 12 0 text let s n in scr 22 rnd 1 - 90 rnd 10 - s n attr 90 rnd tui_put_clip mix s n str_free end
                        [5 | 6] => 12 0 text let s n in scr 22 rnd 1 - 60 rnd s n attr 50 rnd 2 - tui_put_pad s n str_free end
                        [7] => scr 22 rnd 2 - 90 rnd 10 - 9 rnd 1 - 40 rnd 1 - 3 rnd if 32 else '#' end attr tui_fill
                        [8] => scr 22 rnd 2 - 90 rnd 10 - 40 rnd attr tui_attr_range
                        [9] => scr 20 rnd 70 rnd 10 rnd 30 rnd "box é" attr tui_box
                        [10] => scr 20 rnd 70 rnd 33 90 rnd + attr tui_set
                        [11] => scr 20 rnd 70 rnd tui_cursor
                        [12] => scr 20 rnd 0 "q quit  / find  x é" 1 0 60 rnd tui_hints mix
                        [_] => scr 20 rnd 70 rnd 20 rnd 5 rnd 40 rnd 9 rnd tui_scrollbar
                    end
                end
                2 rnd if scr v shown end
                20 rnd 0 == if scr tui_invalidate end
            end
            scr v shown
            v vt_free scr tui_screen_free
        end end
        30 1 text let s n in
            s n tui_width mix
            s n 60 rnd tui_fit mixs
            s n tui_expand_tabs mixf
            s n 50 rnd tui_wrap let r in r da_len for i in r i da_get mix end r da_free end
            s n 50 rnd tui_wrap_text mixf
            2 1 text let t tn in s n t tn tui_has_ci? mix s n t tn 20 rnd 3 - tui_find_ci mix t tn str_free end
            n 3 > if n 3 - rnd let at in s n s at + 3 tui_has_ci? mix s n s at + 3 at 3 rnd + tui_find_ci mix s n s at + 1 5 tui_find_ci mix end end
            tui_view_new let w in
                w s n 3 tui_view_add w "another LINE of it" 0 tui_view_add w s n 5 tui_view_add
                w 1 2 5 16 tui_view_span
                # (in the order of their lines, and not)
                6 rnd for i in w i 1 + 9 rnd 9 rnd 3 rnd 1 + tui_view_span end
                2 rnd if 4 rnd for w 8 rnd 9 rnd 9 rnd 3 rnd 1 + tui_view_span end end
                4 rnd 0 == if w tui_view_span_clear w 2 1 4 2 tui_view_span end
                3 rnd 0 == if w 6 rnd tui_view_goto end
                w "li" 9 tui_view_highlight
                24 60 tui_screen_new let sc in
                    w sc 0 0 24 50 rnd 5 + tui_view_draw w 1 tui_view_find mix w sc 2 1 20 50 rnd 5 + tui_view_draw
                    w tui_view_rows mix sc tui_text mixf 24 for r in 60 for c in sc r c tui_cell mix mix end end
                    sc tui_screen_free
                end
                w tui_view_free
            end
            s n str_free
        end
    end
    # tables
    runs 3 / for k in
        k 13 + seed!
        strlist_new 120 rnd for
            32 strbuf_new let sb in
            6 rnd match
                [0] => sb 40 rnd strbuf_append_int sb!
                [1] => 3 1 text let a an in sb a an strbuf_append sb! a an str_free end
                [2] => sb 2 rnd if "Same" else "sAme" end strbuf_append " " strbuf_append 2 rnd if "Prefix long" else "prefix LONG" end strbuf_append 9 rnd strbuf_append_int sb!
                [3] => sb 0 1000000 rnd - strbuf_append_int sb!
                [4] => sb 1000 rnd strbuf_append_int "." strbuf_append 30 rnd strbuf_append_int 3 rnd strbuf_append_int sb!
                [_] => sb 9000000000000000000 1000 rnd + strbuf_append_int 2 rnd if 1000 rnd strbuf_append_int end sb!
            end
            sb strbuf_detach strlist_push end
        end
        let sl in
            q( sl | let sb row col in sb col 2 == if sb drop row 7 % strbuf_append_int else sl row strlist_get strbuf_append end end ) let cells in
            cells tui_table_new let t:TuiTable in
                t "A" 10 TUI_COL_REST tui_table_column t "B" 8 TUI_COL_NUMBER TUI_COL_FIT bor tui_table_column t "C" 3 TUI_COL_NUMBER tui_table_column
                10 40 tui_screen_new let sc in
                    t sl strlist_len tui_table_set_count
                    8 for
                        5 rnd match
                            [0] => t 3 rnd 2 rnd if 1 else -1 end tui_table_sort
                            [1] => t 4 rnd match [0] => "" [1] => "same" [2] => "1 P" [_] => "9" end tui_table_filter
                            [2] => t 130 rnd tui_table_select mix
                            [3] => t 3 rnd match [0] => TUI_KEY_PGDN [1] => TUI_KEY_END [_] => TUI_KEY_UP end tui_table_key mix
                            [_] => 2 rnd if q( let r c in c 2 == if r 5 % 2 - 1 60 shl * else 50 r - end end ) else 0 end t.values@ dup if qfree else drop end t.values!
                        end
                        t sc 0 0 10 40 tui_table_draw sc tui_text mixf
                        t tui_table_count mix t tui_table_row mix
                        t tui_table_count for i in t i tui_table_row_at mix end
                    end
                    sc tui_screen_free
                end
                t.values@ if t.values@ qfree end
                t tui_table_free
            end cells qfree end
            sl strlist_free
        end
    end
    out 1 syscall.dup2 drop out syscall.close drop mem@ syscall.close drop
    end
    sumx @ puti cr
    wrong @ puti " cells the terminal shows otherwise" puts
    0
end
