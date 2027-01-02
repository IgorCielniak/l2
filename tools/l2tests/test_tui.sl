# The TUI library (stdlib/tui/tui.sl, stdlib/tui/table.sl) and the documentation explorer on it
# (tools/l2docs.sl, `l2 docs`), both built by the compiler under test:
# key decoding, the screen buffer and its rendering, wrapping, the list,
# view and input widgets and the bars; the explorer's listing (stdout not
# a terminal) with queries and its tabs, its screens without a terminal
# (--screen, --keys: search, the detail view, the tabs, the help, the
# filters) and, when `script` is there, a run on a pseudo-terminal.
#
#   selfhost/l2s tools/l2tests/test_tui.sl -o build/l2tests/test_tui
#   build/l2tests/test_tui

import ./tools_support.sl
import fmt.sl
import pty.sl
import tui/vt.sl

global __tui_l2docs         # the explorer this test built (a path), or 0

# Builds the program (stdlib/tui/tui.sl imported, then BODY) with the compiler
# under test and runs it: code, out and err give what it did.
[*, body:ptr | body_len:int] -> [*]
word tui-prog
    let b bn in
        "import " "stdlib/tui/tui.sl" root-path str_cat "\n" str_cat b bn str_cat
        let s sn in "p.sl" s sn write-scratch 2drop s sn str_free end
        "p.sl --no-cache -o p" comp ok
        "p" exe-out 2drop
    end
end

# Runs the explorer (built the first time) with the arguments (split at
# spaces) and the root's texts.
[*, args:ptr | args_len:int] -> [*]
word l2docs
    let a an in
        __tui_l2docs "l2docs" _sup_tool dup strlen cmd_new "--root" cmd_arg root cmd_arg a an args
        root cmd_cwd run
    end
end

# The keys and Backspace (DEL) after them (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word +backspace
    let a n in n 2 + strbuf_new a n strbuf_append 127 strbuf_append_char strbuf_detach end
end

# The explorer's screen of that size (ROWSxCOLS) after the keys.
[*, keys:ptr, keys_len:int, size:ptr | size_len:int] -> [*]
word screen
    let ka kn sa sn in
        __tui_l2docs "l2docs" _sup_tool dup strlen cmd_new "--root" cmd_arg root cmd_arg
        "--screen" cmd_arg sa sn cmd_arg "--keys" cmd_arg ka kn cmd_arg root cmd_cwd run
        ok
    end
end

# ---------------------------------------------------------------------------
#  The library
# ---------------------------------------------------------------------------

test "tui_key_decode and tui_key_name"
    "[*, addr:ptr | len:int] -> [*]
word show
    tui_key_decode swap tui_key_name
    let used a n in a n write_buf 32 putc used puti cr a n str_free end
end

word main
    \"\\e[A\" show \"\\e[1;5C\" show \"\\e[5~\" show \"\\e[6~\" show \"\\e[H\" show \"\\e[4~\" show
    \"\\eOP\" show \"\\e[15~\" show \"\\e[Z\" show \"\\e[1;2A\" show \"\\ex\" show \"\\e\" show
    \"\\e\\e\" show \"\\e[\" show \"\\t\" show \"\\r\" show \"\\n\" show \"é!\" show \"q\" show
    \"\\e[<0;10;5M\" tui_key_decode puti 32 putc tui_key_name puts tui_mouse_row puti 32 putc tui_mouse_col puti cr
    \"\\e[<64;1;1M\" show \"\\e[<65;1;1M\" show
    \"a\\e[B\" tui_feed tui_next_key puti 32 putc tui_next_key TUI_KEY_DOWN == puti 32 putc tui_next_key puti cr
    1 tui_ctrl puti 32 putc 'c' tui_ctrl puti 32 putc TUI_KEY_UP TUI_MOD_CTRL bor tui_key_base TUI_KEY_UP == puti cr
    0
end
" tui-prog
    out "Up 3
Ctrl-Right 6
PgUp 4
PgDn 4
Home 3
End 4
F1 3
F5 5
Shift-Tab 3
Shift-Up 6
Alt-x 2
Esc 1
Esc 1
None 2
Tab 1
Enter 1
Enter 1
é 2
q 1
10 Click
4 9
WheelUp 10
WheelDown 10
97 1 0
1 3 1
" assert-str=
end

test "the screen: text, wide characters, padding and tui_text"
    "word main
    4 12 tui_screen_new
    let scr in
        scr 0 0 \"hello\" TUI_BOLD tui_put puti cr
        scr 1 0 \"日本語\" 0 tui_put puti cr
        scr 1 7 \"wörld\" 0 tui_put puti cr
        scr 2 0 \"a very long line\" 0 8 tui_put_pad
        scr 2 9 \"ab\\tc\" 0 tui_put puti cr
        scr 3 10 \"xyz\" 0 tui_put puti cr
        scr 3 0 2 2 '#' TUI_REVERSE tui_fill
        scr 0 0 tui_cell TUI_BOLD == puti 32 putc puti cr
        scr 1 0 tui_cell drop puti 32 putc scr 1 1 tui_cell drop puti cr
        \"日本語x\" tui_width puti 32 putc \"é\" tui_width puti cr
        \"日本語\" 5 tui_fit puti drop cr
        scr tui_text write_buf
        scr tui_rows puti 32 putc scr tui_cols puti cr
        scr 2 3 tui_screen_resize scr tui_text write_buf
    end
    0
end
" tui-prog
    out "5
6
12
12
12
1 104
26085 0
7 1
6
hello
日本語 wörld
a very … ab
##        xy
4 12


" assert-str=
end

test "rendering draws what changed"
    "word main
    2 10 tui_screen_new
    let scr in
        scr 0 0 \"abc\" 0 tui_put drop
        scr tui_render
        \"|\" write_buf
        scr tui_render
        \"|\" write_buf
        scr 1 4 \"Z\" TUI_BOLD TUI_RED tui_fg tui_put drop
        scr tui_render
        \"|\" write_buf
        scr tui_invalidate scr tui_render
    end
    0
end
" tui-prog
    out 124 split_char
    let parts in
        parts strlist_len 4 assert=
        parts 0 strlist_get "abc" assert-contains
        parts 1 strlist_get "" assert-str=
        parts 2 strlist_get "\e[2;5H" assert-contains
        parts 2 strlist_get "Z" assert-contains
        parts 2 strlist_get "abc" assert-not-contains
        parts 2 strlist_get "1;31" assert-contains
        parts 3 strlist_get "abc" assert-contains
        parts 3 strlist_get "Z" assert-contains
    end
end

test "wrapping"
    "word main
    \"The quick brown fox jumps over the lazy dog\" 12 tui_wrap_text 2dup write_buf str_free \"--\" puts
    \"  - a list item that wraps around\" 14 tui_wrap_text 2dup write_buf str_free \"--\" puts
    \"abcdefghijklmnopqrstuvwxyz\" 10 tui_wrap_text 2dup write_buf str_free \"--\" puts
    \"one\\n\\ntwo\" 10 tui_wrap_text 2dup write_buf str_free \"--\" puts
    \"日本語のテキスト\" 6 tui_wrap_text 2dup write_buf str_free \"--\" puts
    \"\" 10 tui_wrap_text nip puti cr
    \"abc\" 10 tui_wrap dup da_len 3 / puti da_free cr
    \"Hello World\" \"WORLD\" 0 tui_find_ci puti 32 putc
    \"Hello World\" \"o\" 5 tui_find_ci puti 32 putc
    \"Hello\" \"xyz\" 0 tui_find_ci puti 32 putc
    \"Hello\" \"ELL\" tui_has_ci? puti cr
    0
end
" tui-prog
    out "The quick
brown fox
jumps over
the lazy dog--
  - a list
    item that
    wraps
    around--
abcdefghij
klmnopqrst
uvwxyz--
one

two--
日本語
のテキ
スト--
0
1
6 7 -1 1
" assert-str=
end

test "the list, the view, the input and the bars"
    "[*, scr:any, row:int, col:int, width:int, index:int | selected:any] -> [*]
word item
    if TUI_REVERSE else 0 end
    let scr r c w i a in
        scr r c \"item \" a tui_put
        let x in scr r x i int>str a c w + x - tui_put_pad end
    end
end

[*, inp:any, addr:ptr | len:int] -> [*]
word type
    let inp s n in
        0
        while dup n < do
            s over + n 2 pick - utf8_decode
            let cp size in inp cp tui_input_key drop size + end
        end
        drop
    end
end

word main
    8 30 tui_screen_new
    let scr in
        tui_list_new
        let l in
            l 20 tui_list_set_count
            l scr 0 0 4 12 &item tui_list_draw
            l TUI_KEY_PGDN tui_list_key puti 32 putc
            l TUI_KEY_DOWN tui_list_key puti 32 putc
            l 'x' tui_list_key puti 32 putc
            l TUI_KEY_END tui_list_key drop l tui_list_sel puti 32 putc
            l TUI_KEY_HOME tui_list_key drop l TUI_KEY_PGDN tui_list_key drop
            l TUI_KEY_DOWN tui_list_key drop
            l scr 0 0 4 12 &item tui_list_draw
            l tui_list_sel puti 32 putc l tui_list_top puti cr
        end
        tui_view_new
        let v in
            v \"Title\" TUI_BOLD tui_view_add
            v \"some longer text that needs wrapping in the view\\nsecond line\\nthird\\nfourth\\nfifth\" 0 tui_view_add
            v tui_view_line_count puti 32 putc
            v \"line\" TUI_UNDERLINE tui_view_highlight
            v scr 0 13 6 17 tui_view_draw
            v tui_view_rows puti 32 putc
            v 1 tui_view_find puti 32 putc
            v 1 tui_view_find puti 32 putc
            v tui_view_top puti 32 putc
            v TUI_KEY_END tui_view_key puti 32 putc v tui_view_top puti cr
            v 0 tui_view_set_top
            v scr 0 13 6 17 tui_view_draw
        end
        tui_input_new
        let inp in
            inp \"héllo wo\" type
            inp 23 tui_input_key puti 32 putc
            inp TUI_KEY_LEFT tui_input_key puti 32 putc
            inp TUI_KEY_BACKSPACE tui_input_key puti 32 putc
            inp 'X' tui_input_key puti 32 putc
            inp TUI_KEY_ENTER tui_input_key puti 32 putc
            inp TUI_KEY_ESC tui_input_key puti 32 putc
            inp tui_input_text write_buf 32 putc inp tui_input_cursor puti cr
            inp 1 tui_input_key drop inp 11 tui_input_key drop inp tui_input_text puts
            inp \"ab\" tui_input_set inp \"cd\" type inp tui_input_text puts
            inp scr 7 0 5 TUI_UNDERLINE tui_input_draw
        end
        scr 6 0 \"q quit  / search  Enter open\" TUI_BOLD 0 30 tui_hints puti cr
        scr 6 0 tui_cell TUI_BOLD == puti 32 putc puti cr
        scr 6 1 tui_cell puti 32 putc puti cr
        scr tui_text write_buf
        scr tui_clear
        strlist_new \"one\" strlist_push \"two\" strlist_push \"three\" strlist_push
        let names in
            scr 0 0 names 1 0 TUI_REVERSE tui_tabs puti 32 putc
            names 0 7 tui_tab_at puti 32 putc names 0 0 tui_tab_at puti 32 putc names 0 29 tui_tab_at puti cr
            scr 0 6 tui_cell TUI_REVERSE == puti 32 putc puti 32 putc
            scr 0 0 tui_cell puti 32 putc puti cr
        end
        scr 1 0 5 12 \"Box\" TUI_BOLD tui_box
        scr 7 \"status\" TUI_REVERSE tui_bar
        scr 7 29 tui_cell TUI_REVERSE == puti 32 putc puti cr
        scr tui_text write_buf
    end
    0
end
" tui-prog
    out "1 1 0 19 5 2
6 9 1 1 3 1 3
1 2 1 1 3 4 héllX  6

abcd
28
1 113
0 32
item 2     ┃ Title           ┃
item 3     │ some longer text┃
item 4     │ that needs      ┃
item 5     │ wrapping in the ┃
             view            │
             second line     │
q quit  / search  Enter open
abcd
19 1 0 -1
1 32 0 32
1 32
 one   two   three
┌─ Box ────┐
│          │
│          │
│          │
└──────────┘

status
" assert-str=
end

# What the table's tests share: a table of names, sizes and notes, a word
# that types keys at it and one that draws it into a new screen.
const TABLE_PROG "import tui/table.sl
global names
global sizes

[*, t:TuiTable, rows:any | cols:any] -> [*]
word show
    let t:TuiTable h w in
        h w tui_screen_new let scr in
            t scr 0 0 h w tui_table_draw
            scr tui_text let s:str in s write_buf s str_free end
            scr tui_screen_free
        end
    end
end

[*, t:TuiTable | s:str] -> [*]
word type
    let t:TuiTable s:str in
        s tui_feed
        while tui_pending do t tui_next_key tui_table_key puti 32 putc end
        \"at \" write_buf t tui_table_sel puti \" row \" write_buf t tui_table_row puti cr
    end
end

[*] -> [* | t:TuiTable]
word table
    strlist_new \"pear\" strlist_push \"Apple\" strlist_push \"fig\" strlist_push
    \"banana\" strlist_push \"cherry\" strlist_push \"apple\" strlist_push names!
    8 da_new 300 da_push 5 da_push 20 da_push 5 da_push 1000 da_push -7 da_push sizes!
    q( let row col in
        col match
            [0] => names @ row strlist_get strbuf_append
            [1] => sizes @ row da_get strbuf_append_int
            [_] => \"row \" strbuf_append row strbuf_append_int
        end
    end ) tui_table_new let t:TuiTable in
        t \"NAME\" 8 0 tui_table_column
        t \"SIZE\" 6 TUI_COL_NUMBER TUI_COL_DOWN bor tui_table_column
        t \"NOTE\" 5 TUI_COL_REST tui_table_column
        t names @ strlist_len tui_table_set_count
        t
    end
end

[* | t:TuiTable] -> [*]
word done tui_table_free names @ strlist_free sizes @ da_free end
"

test "a table: sorting, the filter, keys and the mouse"
    TABLE_PROG "
word main
    table let t:TuiTable in
        t 5 30 show
        t \"\\e[B\\e[B\\e[<0;12;1M\" type t 7 30 show
        t \"\\e[<0;12;1M\" type t 7 30 show
        t \"\\e[<0;2;1M\\e[<0;2;3M\\e[<0;2;3M\\r\\e[F\\e[H\\e[6~x\" type t 7 30 show
        t \"AP row\" tui_table_filter t tui_table_count puti cr t 4 30 show
        t \"nothing\" tui_table_filter t \"\\e[B\\r\" type t 3 30 show
        t \"\" tui_table_filter t -1 1 tui_table_sort t 1 tui_table_sort_step t 3 30 show
        t 5 tui_table_select puti t 6 tui_table_select puti cr
        t done
    end
    0
end
" str_cat let prog:str in prog tui-prog prog str_free end
    out "NAME       SIZE NOTE
pear        300 row 0        ┃
Apple         5 row 1        ┃
fig          20 row 2        │
banana        5 row 3        │
1 1 1 at 2 row 2
NAME      SIZE▼ NOTE
cherry     1000 row 4
pear        300 row 0
fig          20 row 2
Apple         5 row 1
banana        5 row 3
apple        -7 row 5
1 at 3 row 2
NAME      SIZE▲ NOTE
apple        -7 row 5
Apple         5 row 1
banana        5 row 3
fig          20 row 2
pear        300 row 0
cherry     1000 row 4
1 1 2 2 1 1 1 0 at 5 row 0
NAME▲      SIZE NOTE
Apple         5 row 1
apple        -7 row 5
banana        5 row 3
cherry     1000 row 4
fig          20 row 2
pear        300 row 0
2
NAME▲      SIZE NOTE
Apple         5 row 1
apple        -7 row 5

1 0 at 0 row -1
NAME▲      SIZE NOTE


NAME▲      SIZE NOTE
Apple         5 row 1        ┃
apple        -7 row 5        │
10
" assert-str=
end

test "a table: numbers in texts are compared exactly"
    TABLE_PROG "
word main
    table let t:TuiTable in
        names @ strlist_free
        \"0.5|-3|12|007|none|-0.25|1.50|1.5|99999999999999999999999|-|3 kB|0|-0\" '|' split_char names!
        q( let row col in names @ row strlist_get strbuf_append end ) t.cells!
        t 0 0 tui_table_show t 2 0 tui_table_show
        t names @ strlist_len tui_table_set_count
        t 1 1 tui_table_sort
        t tui_table_count for i in names @ t i tui_table_row_at strlist_get write_buf '|' putc end cr
        t 1 -1 tui_table_sort
        t tui_table_count for i in names @ t i tui_table_row_at strlist_get write_buf '|' putc end cr
        t done
    end
    0
end
" str_cat let prog:str in prog tui-prog prog str_free end
    out "-|none|-3|-0.25|0|-0|0.5|1.50|1.5|3 kB|007|12|99999999999999999999999|
99999999999999999999999|12|007|3 kB|1.50|1.5|0.5|0|-0|-0.25|-3|none|-|
" assert-str=
end

test "a table: the selection stays on its row by the key"
    TABLE_PROG "
[* | t:TuiTable] -> [*]
word at
    let t:TuiTable in t tui_table_sel puti 32 putc t tui_table_row dup puti 32 putc
    dup 0 < if drop \"-\" else sizes @ swap da_get int>str end puts end
end

word main
    table let t:TuiTable in
        q( sizes @ swap da_get ) t.keys!            # (the sizes are the keys here)
        q( drop sizes @ swap da_get ) t.values!
        t 1 -1 tui_table_sort
        t 2 tui_table_select puti cr  t at
        # a row before it is gone, another is new, all are in another order
        sizes @ da_clear 20 da_push 9 da_push 5 da_push 2000 da_push 1000 da_push sizes!
        t 5 tui_table_set_count  t at
        t \"\\e[A\" type  t at
        # the row itself is gone: the one that took its place
        sizes @ da_clear 20 da_push 2000 da_push 9 da_push sizes!
        t 3 tui_table_set_count  t at
        t 1 1 tui_table_sort  t at
        t 0 tui_table_set_count  t at
        t 3 tui_table_set_count  t at
        # rows left out by t.where
        q( sizes @ swap da_get 9 != ) t.where!
        t tui_table_refresh  t at  t tui_table_count puti cr
        t done
    end
    0
end
" str_cat let prog:str in prog tui-prog prog str_free end
    out "1
2 2 20
2 0 20
1 at 1 row 4
1 4 1000
1 0 20
1 0 20
0 -1 -
0 2 9
0 0 20
2
" assert-str=
end

test "a table: the columns' widths, scrolling and looks"
    TABLE_PROG "
word main
    table let t:TuiTable in
        t \"KEY\" 1 TUI_COL_FIT tui_table_column
        t \"MORE\" 4 TUI_COL_REST TUI_COL_CENTER bor tui_table_column
        q( let row col in
            col 3 == if \"k\" strbuf_append row for 'e' strbuf_append_char end
            elif col 4 == if \"é\" strbuf_append
            else row strbuf_append_int \" 日本語\" strbuf_append end end ) t.cells!
        t 5 44 show
        t \"\\e[C\" type
        1 t.fixed!
        t 4 24 show
        t \"\\e[C\" type t 4 24 show
        t \"\\e[C\\e[C\\e[C\\e[C\" type t 4 24 show
        t \"\\e[D\\e[<69;1;2M\" type t 4 24 show
        t 1 0 tui_table_show t 2 0 tui_table_show t 4 24 show
        t 4 0 show t 0 9 show t 1 9 show t 2 3 show
        q( let row col attr in attr row 1 == col 0 == and if TUI_DIM bor end end ) t.style!
        3 24 tui_screen_new let scr in
            t scr 0 0 3 24 tui_table_draw
            scr 0 0 tui_cell nip TUI_BOLD == puti  scr 1 0 tui_cell nip TUI_REVERSE == puti
            scr 2 0 tui_cell nip TUI_DIM == puti  scr 2 9 tui_cell nip 0 == puti cr
            scr tui_screen_free
        end
        t done
    end
    0
end
" str_cat let prog:str in prog tui-prog prog str_free end
    out "NAME       SIZE NOTE        KEY     MORE
0 日本語 0 日…  0 日本語    k        é     ┃
1 日本語 1 日…  1 日本語    ke       é     ┃
2 日本語 2 日…  2 日本語    kee      é     │
3 日本語 3 日…  3 日本語    keee     é     │
0 at 0 row 0
NAME       SIZE NOTE  ›
0 日本語 0 日…  0 日… k┃
1 日本語 1 日…  1 日… …│
2 日本語 2 日…  2 日… …│
1 at 0 row 0
NAME    ‹NOTE  KEY  MO›
0 日本語 0 日… k     é ┃
1 日本語 1 日… ke    é │
2 日本語 2 日… kee   é │
1 0 0 0 at 0 row 0
NAME    ‹KEY  MORE
0 日本語 k     é       ┃
1 日本語 ke    é       │
2 日本語 kee   é       │
1 1 at 0 row 0
NAME    ‹KEY  MORE
0 日本語 k     é       ┃
1 日本語 ke    é       │
2 日本語 kee   é       │
NAME     KEY    MORE
0 日本語 k        é    ┃
1 日本語 ke       é    │
2 日本語 kee      é    │





0 日本語┃
N›
0…┃
1111
" assert-str=
end

test "a table of 100000 rows asks only for the cells it shows, and rows a part at a time"
    TABLE_PROG "
global asked
global known

word main
    q( let row col in 1 asked+! row strbuf_append_int end ) tui_table_new let t:TuiTable in
        t \"N\" 8 TUI_COL_NUMBER tui_table_column
        t 100000 tui_table_set_count
        t \"\\e[F\" type  asked @ puti cr
        t 4 12 show  asked @ puti cr
        # rows of a file: 10 more at a time, 25 in all
        q( let want in \"want \" write_buf want TUI_ALL_ROWS == if \"all\" write_buf else want puti end cr
            known @ 10 + 25 min known!  known @ dup 25 < end ) t.more!
        t 0 tui_table_set_count
        t 4 12 show
        t \"\\e[6~\\e[6~\" type t 4 12 show
        t \"\\e[F\" type t \"\\e[F\" type t 4 12 show
        t tui_table_loading? puti cr
        # sorted by the program
        q( \"sort \" write_buf swap puti 32 putc puti cr ) t.sorter!
        q( \"find \" write_buf dup puti cr 1000 - ) t.find!
        q( 1000 + ) t.keys!
        t tui_table_refresh
        t 0 tui_table_sort_turn
        t 3 tui_table_select puti cr
        t 25 tui_table_set_count t tui_table_row puti cr
        t tui_table_free
    end
    0
end
" str_cat let prog:str in prog tui-prog prog str_free end
    out "1 at 99999 row 99999
0
       N
   99997   │
   99998   │
   99999   ┃
3
want 9
       N
       0   ┃
       1   │
       2   │
1 1 at 6 row 6
       N
       4   │
       5   ┃
       6   │
want all
1 at 19 row 19
want all
1 at 24 row 24
       N
      22   │
      23   │
      24   ┃
0
find 24
sort 0 1
find 1024
1
find 1003
3
" assert-str=
end

test "tui_text of an empty first row reads only its buffer"
    "import tui/tui.sl
word main 2 4 tui_screen_new dup tui_text write_buf tui_screen_free 0 end
" let b bn in "p.sl" b bn write-scratch 2drop end
    "p.sl --no-cache --check-memory=full -o p" comp ok
    "p" exe-out 2drop
    err "" assert-str=
    out "\n\n" assert-str=
end

test "a view's spans"
    "word main
    3 20 tui_screen_new
    let scr in
        tui_view_new
        let v in
            v \"hello span world\" 0 tui_view_add
            v 0 6 4 TUI_BOLD tui_view_span
            v scr 0 0 2 20 tui_view_draw
            scr 0 6 tui_cell TUI_BOLD == puti 32 putc drop
            scr 0 9 tui_cell TUI_BOLD == puti 32 putc drop
            scr 0 10 tui_cell TUI_BOLD == puti 32 putc drop
            scr 0 5 tui_cell 0 == puti cr drop
            v tui_view_span_clear
            v scr 0 0 2 20 tui_view_draw
            scr 0 6 tui_cell 0 == puti cr drop
            # (wrapped: the span on the row its bytes went to)
            v tui_view_clear
            v \"aaaa bbbb cccc\" 0 tui_view_add
            v 0 5 4 TUI_UNDERLINE tui_view_span
            v scr 0 0 3 7 tui_view_draw
            scr 1 0 tui_cell TUI_UNDERLINE == puti 32 putc drop
            scr 1 3 tui_cell TUI_UNDERLINE == puti 32 putc drop
            scr 0 0 tui_cell 0 == puti 32 putc drop
            scr 2 0 tui_cell 0 == puti cr drop
            v tui_view_free
        end
    end
    0
end
" tui-prog
    out "1 1 0 1\n1\n1 1 1 1\n" assert-str=
end

# ---------------------------------------------------------------------------
#  The explorer
# ---------------------------------------------------------------------------

test "the mouse's buttons, releases and drags, paste, focus, kitty keys"
    "# Each key the bytes give, by name, and the mouse's place.
[*, addr:ptr | len:int] -> [*]
word show
    tui_feed
    begin
        tui_next_key dup TUI_KEY_NONE == if drop cr ret end
        32 putc tui_key_name 2dup write_buf str_free
        32 putc tui_mouse_row puti 44 putc tui_mouse_col puti
    again
end

word main
    \"\\e[<0;5;3M\\e[<32;6;3M\\e[<0;7;3m\\e[<2;1;1M\\e[<1;2;2M\\e[<20;3;3M\\e[<69;1;1M\" show
    tui_mouse_button puti cr
    \"\\e[200~ab\\e[201~\\e[I\\e[O\" show
    \"\\e[97;5u\\e[13;3u\\e[105;5u\\e[9u\\e[?1u\\e[127u\" show
    0
end
" tui-prog
    out " Click 2,4 Drag 2,5 Release 2,6 RightClick 0,0 MiddleClick 1,1 Ctrl-Shift-Click 2,2 Shift-WheelDown 2,2
0
 PasteStart 2,2 a 2,2 b 2,2 PasteEnd 2,2 FocusIn 2,2 FocusOut 2,2
 Ctrl-A 2,2 Alt-Enter 2,2 Ctrl-i 2,2 Tab 2,2 Backspace 2,2
" assert-str=
end

test "24-bit colours, underline styles, the cursor's shape, the title"
    "word main
    1 20 tui_screen_new
    let scr in
        0 tui_truecolor
        scr 0 0 \"a\" 0 255 128 0 tui_rgb tui_fg TUI_UNDERCURL bor tui_put drop
        scr 0 1 \"b\" 0 255 128 0 tui_rgb tui_bg TUI_STRIKE bor tui_put drop
        scr TUI_CURSOR_BAR tui_cursor_shape
        scr tui_render 124 putc
        1 tui_truecolor
        scr tui_invalidate scr tui_render 124 putc
        scr tui_render 124 putc
        255 128 0 tui_rgb puti 32 putc 1 2 3 tui_rgb puti 32 putc 255 128 0 tui_rgb puti 124 putc
        0 tui_truecolor
        0 200 200 200 tui_rgb tui_fg
        let a in scr 0 0 \"c\" a tui_put drop end
        scr tui_render 124 putc
        \"a\\tb\" tui_title 124 putc
        \"hi\" tui_clipboard
        scr tui_screen_free
    end
    0
end
" tui-prog
    out 124 split_char
    let parts in
        parts 0 strlist_get "38;5;214ma" assert-contains
        parts 0 strlist_get "4:3" assert-contains
        parts 0 strlist_get "9;48;5;214mb" assert-contains
        parts 0 strlist_get "\e[6 q" assert-contains
        parts 1 strlist_get "38;2;255;128;0ma" assert-contains
        parts 1 strlist_get "48;2;255;128;0mb" assert-contains
        parts 1 strlist_get " q" assert-not-contains
        parts 2 strlist_get "" assert-str=
        parts 3 strlist_get "256 257 256" assert-str=
        parts 4 strlist_get "38;5;251mc" assert-contains
        # (each ended by BEL)
        parts 5 strlist_get "\e]2;ab" assert-contains
        parts 5 strlist_get + 1 - u8@ 7 assert=
        parts 5 strlist_get nip 7 assert=
        parts 6 strlist_get "\e]52;c;aGk=" assert-contains
        parts 6 strlist_get nip 12 assert=
    end
end

test "splits, popups, the menu and Unicode widths"
    "word main
    \"é日🇵🇱\" tui_width puti cr
    0 80 30 1 tui_split puti 32 putc puti 32 putc puti 32 putc puti cr
    0 80 -20 0 tui_split puti 32 putc puti 32 putc puti 32 putc puti cr
    80 25 tui_percent puti cr
    8 20 tui_screen_new
    let scr in
        scr 6 15 4 10 tui_menu_place swap puti 32 putc puti cr
        scr 0 0 2 6 tui_menu_place swap puti 32 putc puti cr
        tui_list_new
        strlist_new \"alpha\" strlist_push \"beta\" strlist_push \"gamma\" strlist_push
        let l items in
            l 3 tui_list_set_count l 1 tui_list_select
            l scr 1 2 items 0 TUI_REVERSE tui_menu_draw
            scr 3 4 tui_cell nip TUI_REVERSE band puti 32 putc
            scr 4 4 tui_cell nip TUI_REVERSE band puti cr
            items strlist_free l tui_list_free
        end
        scr 7 0 \"x\" 0 tui_put drop
        scr 0 0 3 5 \"\" 0 tui_popup
        scr 3 1 tui_cell nip TUI_DIM band puti cr
        scr 6 0 20 0 tui_hline
        scr tui_text 2dup write_buf str_free
        scr tui_screen_free
    end
    0
end
" tui-prog
    out "5
49 31 30 0
20 60 60 0
20
2 10
1 0
0 16
2
┌───┐
│   │
└───┘─────┐
  │ alpha │
  │ beta  │
  │ gamma │
────────────────────
x
" assert-str=
end

test "grapheme clusters: width, cells, wrapping and the line editor"
    "word main
    \"é\" tui_width puti 32 putc \"👩‍👩‍👧\" tui_width puti 32 putc \"🇵🇱\" tui_width puti 32 putc \"❤️\" tui_width puti 32 putc
    \"aéb\" tui_width puti 32 putc \"🇵🇱🇵🇱\" tui_width puti cr
    \"ééé\" 2 tui_fit puti drop 32 putc \"👩‍👩‍👧👩‍👩‍👧\" 3 tui_fit puti drop cr
    2 12 tui_screen_new
    let scr in
        scr 0 0 \"aé👩‍👩‍👧🇵🇱❤️z\" 0 tui_put puti cr
        scr 0 1 tui_cell drop puti 32 putc scr 0 1 tui_cell_text write_buf 32 putc scr 0 1 tui_cell_text nip puti cr
        scr 0 2 tui_cell_text nip puti 32 putc scr 0 3 tui_cell drop puti 32 putc scr 0 4 tui_cell_text nip puti cr
        scr 0 0 12 TUI_BOLD tui_attr_range
        scr 0 1 tui_cell nip TUI_BOLD == puti cr
        scr 1 3 \"ééé\" 0 6 tui_put_pad
        scr tui_text write_buf
        scr 0 0 \"👩‍👩‍👧👩‍👩‍👧👩‍👩‍👧\" 0 5 tui_put_clip puti cr
    end
    \"x👩‍👩‍👧y🇵🇱\" 6 tui_wrap
    let rows in rows da_len puti cr end
    # (many different ones: their table grows)
    1 4 tui_screen_new 8 halloc
    let scr b in
        0 200 for i in
            b 'a' i 26 % + u8! b 1 + 0xcc u8! b 2 + 0x80 i 26 / + u8!
            scr 0 1 b 3 0 tui_put drop
            scr 0 1 tui_cell_text b 3 streq +
        end
        puti cr
        b hfree
    end
    tui_input_new
    let inp in
        inp \"aé👩‍👩‍👧🇵🇱❤️\" tui_input_set
        inp tui_input_cursor puti cr
        inp TUI_KEY_LEFT tui_input_key drop inp tui_input_cursor puti cr
        inp TUI_KEY_LEFT tui_input_key drop inp tui_input_cursor puti cr
        inp TUI_KEY_BACKSPACE tui_input_key drop inp tui_input_text nip puti 32 putc inp tui_input_cursor puti cr
        inp TUI_KEY_RIGHT tui_input_key drop inp tui_input_cursor puti cr
        inp TUI_KEY_BACKSPACE tui_input_key drop inp tui_input_text nip puti 32 putc inp tui_input_cursor puti cr
        inp tui_input_free
    end
    0
end
" tui-prog
    out "1 2 2 2 3 4
6 18
9
101 é 3
18 0 8
1
aé👩‍👩‍👧🇵🇱❤️z
   ééé
4
3
200
36
30
22
18 4
12
10 4
" assert-str=
end

test "keys from an event loop (stdlib/tui/events.sl)"
    "import " "stdlib/tui/events.sl" root-path str_cat "
import lang/gvars.sl
import process.sl

global wfd
global loop

[* | key:any] -> [*]
word on-key
    32 putc dup tui_key_name 2dup write_buf str_free
    dup TUI_KEY_ESC == if 28 raise ignore end
    dup TUI_KEY_RESIZE == if wfd @ close ignore end
    TUI_KEY_EOF == if loop @ ev_stop end
end

word main
    open_pipe ignore
    let r w in
        r 0 syscall.dup2 drop r close ignore
        wfd w !
    end
    wfd @ \"a\\e[A\\e\" write_all ignore
    ev_new ignore loop swap !
    loop @ &on-key quot tui_ev_attach
    loop @ ev_run cr
    tui_ev_detach
    loop @ ev_count puti cr
    loop @ ev_free
    0
end
" str_cat tui-prog
    out " a Up Esc Resize EOF
0
" assert-str=
end

# Reads what the program draws until the screen holds the text; 0 after
# twenty seconds, or when the program is gone.
[*, vt:VT, master:Fd | want:str] -> [* | found:int]
word wait-for
    let vt master:Fd want:str in
        1000 for
            master 20 pty_read_all let o:str in vt o vt_feed o str_free end
            vt vt_text drop let s:str in s want contains? s str_free end
            if 1 ret end
        end
        0
    end
end

test "linedit.sl: pasted text is drawn once, not for each letter"
    "import linedit.sl
word main
    le_new let le in le \"> \" 2 le_read puti \" read \" write_buf drop le le_free end
    0
end
" tui-prog
    "./p" cmd_new "." scratch-path cmd_cwd let cmd in
        8 40 vt_new let vt in
            cmd 8 40 pty_spawn 0 assert= let pid master:Fd in
                vt master "> " wait-for assert-true
                "abcdefghi " 200 str_repeat let paste:str in master paste write_all ignore paste str_free end
                # (a key that is no letter after it)
                master "\x01X\r" write_all ignore
                master 10000 pty_read_all let o:str in
                    o "> Xabcdefghi abcdefghi " contains? assert-true
                    o "2001 read " contains? assert-true
                    o nip 50000 < assert-true
                    o str_free
                end
                pid wait_code 0 assert=
                master close ignore
            end
            vt vt_free
        end
        cmd cmd_free
    end
end

test "linedit.sl: a signal that ends the program gives the terminal back first"
    "import linedit.sl
word main
    SIGINT signal_ignore ignore
    le_new let le in begin le \"> \" 2 le_read let a n in n 0 < if break end \"got \" write_buf a n puts end again le le_free end
    0
end
" tui-prog
    64 halloc let settings in
        1 2 15 3 for let sig in
            "./p" cmd_new "." scratch-path cmd_cwd let cmd in
                8 40 vt_new let vt in
                    cmd 8 40 pty_spawn 0 assert= let pid master:Fd in
                        vt master "> " wait-for assert-true
                        master "one\r" write_all ignore
                        # (what the line editor reads, it does not leave to the terminal to show)
                        vt master "got one" wait-for assert-true
                        100 sleep_ms
                        master 21505 settings syscall.ioctl 0 assert= settings 12 + u32@ 8 band 0 assert=
                        pid sig kill 0 assert=
                        # (the program's own handling of a signal stays)
                        sig SIGINT == if 50 sleep_ms master "\x04" write_all ignore end
                        master 5000 pty_read_all str_free
                        pid wait_code sig SIGINT == if 0 else 128 sig + end assert=
                        master 21505 settings syscall.ioctl 0 assert= settings 12 + u32@ 8 band 8 assert=
                        master close ignore
                    end
                    vt vt_free
                end
                cmd cmd_free
            end
        end end
        settings hfree
    end
end

test "a SIGTSTP from outside gives the terminal back until it goes on"
    "word main
    tui_init not if 2 ret end tui_term_size tui_screen_new
    0 let scr n in
        while n 'q' != do
            scr tui_clear
            scr 0 0 \"drawn \" 0 tui_put let c in scr 0 c n TUI_KEY_RESIZE == if \"again\" else n int>str end 0 tui_put drop end
            scr tui_render
            -1 tui_read_key n!
            n TUI_KEY_RESIZE == if scr tui_term_size tui_screen_resize end
        end
    end
    tui_end
    0
end
" tui-prog
    # (a shell with job control: in a process group whose parent is not in
    # the session the kernel ignores the signal)
    "bash" cmd_new "-c" cmd_arg "set -m; ./p; echo stopped $?; read x; fg; echo ended $?; read x" cmd_arg
    "." scratch-path cmd_cwd let cmd in
        8 40 vt_new let vt in
            cmd 8 40 pty_spawn 0 assert= let pid master:Fd in
                vt master "drawn 0" wait-for assert-true
                vt vt_alt? 1 assert=
                # (the program is the shell's only child)
                pid pid "kill -TSTP $(cat /proc/%d/task/%d/children)" sprintf let c:str in c run_shell 0 assert= c str_free end
                vt master "stopped 148" wait-for assert-true
                vt vt_alt? 0 assert=
                master "\r" write_all ignore
                vt master "drawn again" wait-for assert-true
                vt vt_alt? 1 assert=
                master "q" write_all ignore
                vt master "ended 0" wait-for assert-true
                vt vt_alt? 0 assert=
                master "\r" write_all ignore
                pid wait_code 0 assert=
                master close ignore
            end
            vt vt_free
        end
        cmd cmd_free
    end
end

test "l2docs lists the library's words when stdout is not a terminal"
    "str_cat" l2docs ok
    out "str_cat                  [*, addr:ptr, len:int, addr2:ptr | len2:int] -> [*, own addr:ptr | len:int]  [" assert-starts-with
    out "stdlib/str.sl:" assert-contains
    err "[info] docs entries: " assert-contains
    "name:strlist_ -desc:free" l2docs ok
    out "strlist_push " assert-contains
    out "strlist_free " assert-not-contains
    "\"a new string\" name:str_" l2docs ok
    out "str_cat " assert-contains
    "" l2docs ok
    out 10 count_byte 1000 assert>
    out "\n__" assert-not-contains
    "--all" l2docs ok
    out "\n__" assert-contains
    "zzzz_nothing_has_this" l2docs ok
    out "" assert-str=
    err "[info] docs entries: 0/" assert-contains
end

test "l2docs lists the references' entries (--tab)"
    "--tab lang locals" l2docs ok
    out "let locals               Locals and scopes  [" assert-contains
    out "docs/reference/locals.md:" assert-contains
    "--tab ct ct-lang-activate" l2docs ok
    out "ct-lang-activate         [* | name:any] -> [* | changed:any]  [" assert-starts-with
    "--tab ct section:hooks compile-time" l2docs ok
    out "compile-time             [immediate]  [" assert-contains
    "--tab nothing" l2docs
    code 0 assert!= err "unknown tab" assert-contains
    "--frobnicate" l2docs
    code 0 assert!= err "unknown option" assert-contains
    "--help" l2docs ok
    out "--screen" assert-contains
end

test "l2docs on a screen: browsing, search, the detail view"
    "" "20x130" screen
    out " L2 docs  " assert-starts-with
    out " 1 Library   2 Language   3 Compile-time   4 Q&A   5 Philosophy   6 License   7 Everything   8 Files   9 Examples" assert-contains
    # (narrower: the short names)
    "" "20x100" screen
    out " 1 Lib   2 Lang   3 CT   4 Q&A   5 Phil   6 Lic   7 All   8 Files   9 Ex" assert-contains
    out "\n !  " assert-contains
    out 10 count_byte 20 assert=
    "/str_cat\n" "12x100" screen
    out "1 of " assert-contains
    out "/str_cat" assert-contains
    out "\n str_cat  " assert-contains
    "/str_cat\n\r\r" "30x100" screen
    out "\nstr_cat " assert-contains
    out "Stack effect  [*, addr:ptr, len:int, addr2:ptr | len2:int] -> [*, own addr:ptr | len:int]" assert-contains
    out "Cells         4 in, 2 out" assert-contains
    out "File          stdlib/str.sl:" assert-contains
    out "│ word str_cat" assert-contains
    out "Esc back" assert-contains
    # (Esc back to the list, the search kept; ] the next entry)
    "/str_cat\n\r\r\e\n" "12x100" screen
    out "1 of " assert-contains out "Stack effect" assert-not-contains
    "/name:str_c\n\r\r]" "30x100" screen
    out "Stack effect" assert-contains
    "jjjq" "12x100" screen
end

test "l2docs on a screen: the tabs, the help and the filters"
    "2" "30x100" screen
    out "Lexical syntax" assert-contains
    "2/let loc\n\r\r" "30x100" screen
    out "let locals" assert-contains out "Category      Locals and scopes" assert-contains
    "3/ct-lang-act\n\r\r" "20x100" screen
    out "Section       " assert-contains out "ct-lang-deactivate" assert-contains
    "3/compile-time\n\r\ro" "20x100" screen
    out "rows " assert-contains out "- compile-time (immediate)" assert-contains
    "4" "16x100" screen
    out "4 Q&A" assert-contains
    "6" "16x100" screen
    out "6 License" assert-contains
    "\t\t\e[Z" "16x100" screen
    out "Lexical syntax" assert-contains
    "?" "40x100" screen
    out "Keys" assert-contains out "the library's filters" assert-contains
    "f" "30x100" screen
    out "Filters" assert-contains out "[x] stdlib/" assert-contains
    # (outputs: one; then the files: none)
    "f\e[B\e[B\e[C\e[C\r" "12x100" screen
    out "out:1" assert-contains out "\n !=  " assert-contains
    "f\e[B\e[B\e[B\e[B\e[Bn\r" "12x100" screen
    out " 0 of " assert-contains out "files off:" assert-contains out "no entries" assert-contains
end

test "l2docs: the kinds (kind:, the kind bar)"
    "kind:ct while" l2docs ok
    out "while " assert-starts-with out "stdlib/core/blocks.sl:" assert-contains
    "kind:const AF_UNIX" l2docs ok
    out "AF_UNIX " assert-starts-with
    "kind:struct" l2docs ok
    out "L2tCase " assert-contains
    "kind:inline" l2docs ok
    out "puts " assert-contains
    # (kind: is the kind: struct holds ct, but is not it)
    "kind:ct L2tCase" l2docs ok
    out "" assert-str=
    "" "12x130" screen
    out "\n All " assert-contains out "   Word " assert-contains out "   Compile-time " assert-contains
    out "    [asm]    " assert-contains
    ">" "12x130" screen
    out "kind:word" assert-contains
    ">><" "12x130" screen
    out "kind:word" assert-contains
    # (a click on the bar: Word)
    "\e[<0;15;3M" "12x130" screen
    out "kind:word" assert-contains
    # (narrow: the short names, the selected one in view)
    "" "12x60" screen
    out "\n all " assert-contains
    "<" "12x60" screen
    out "kind:struct" assert-contains out "\n all " assert-not-contains
    "/kind:ct while\r\r" "30x100" screen
    out "Kind          Compile-time" assert-contains
    # (the filter panel's kind goes through them all)
    "f\e[C\e[C\e[C\e[C\e[C\r" "12x100" screen
    out "kind:ct" assert-contains
end

test "l2docs --path: the words of a directory's files too"
    "--path PATH kind:ct" "PATH" "tools" root-path replace l2docs ok
    out "deque_new " contains? 0 assert=
    "--path PATH df-words" "PATH" "tools" root-path replace l2docs ok
    out "df-words " starts_with? 1 assert=
end

test "l2docs: fuzzy names, the search history, every tab at once"
    # (no name holds strcat: str_cat holds its letters in order)
    "strcat" l2docs ok
    out "str_cat " assert-starts-with
    "/strcat\r" "12x100" screen
    out "/strcat  (fuzzy)" assert-contains out "\n str_cat  " assert-contains
    "/str_cat\r" "12x100" screen
    out "(fuzzy)" assert-not-contains
    # (Up in the search line: the searches before, Down back)
    # (Esc clears the search between them: at the end of a part, the Esc key)
    "/str_cat\r\e\n/strlist_push\r/\e[A\e[A\r" "12x100" screen
    out "/str_cat\n" assert-contains out "1 of " assert-contains
    "/str_cat\r\e\n/strlist_push\r/\e[A\e[A\e[B\r" "12x100" screen
    out "/strlist_push\n" assert-contains
    # (7: the library, the references and the texts' lines)
    "7/permission\r" "30x140" screen
    out "7 Everything" assert-contains
    out "\n chmod  " assert-contains out "library" assert-contains
    out "line " assert-contains out "license" assert-contains
    "7/Sets the permission bits\r\r" "30x110" screen
    out "Stack effect  [*, addr:ptr, len:int | mode:int] -> [* | err:Err]" assert-contains
    "7/ct-lang-activate\r" "20x110" screen
    out "compile-time" assert-contains
    "--tab all permission" l2docs ok
    out "\nchmod " assert-contains out "  [library  " assert-contains
    out "  [license  " assert-contains out "LICENSE:" assert-contains
end

test "l2docs: the detail view (the stack columns, references, links)"
    "/str_cat\r\r" "60x100" screen
    out "Stack         takes (top first)  leaves" assert-contains
    out "\n                len2:int           len:int\n" assert-contains
    out "\n                addr:ptr\n" assert-contains
    out "Calls (6)\n  max  halloc  dup  memcpy  2drop  u8!\n" assert-contains
    out "Called by (" assert-contains out "In the same file (" assert-contains
    out "│ word str_cat" assert-contains
    # (Tab selects a link, Enter follows it, Backspace goes back; the
    # description's str_free first)
    "/str_cat\r\r\t\r" "12x100" screen
    out "\nstr_free " assert-contains
    "/str_cat\r\r\t\t\r" "12x100" screen
    out "\nmax " assert-contains
    "/str_cat\r\r\t\r" +backspace "12x100" screen
    out "\nstr_cat " assert-contains
    # (Backspace with nothing before: the list)
    "/str_cat\r\r" +backspace "12x100" screen
    out "Stack effect" assert-not-contains out "1 of " assert-contains
end

test "l2docs: the split screen, the themes, the position"
    # (150 columns or more: the list and the selected entry side by side)
    "/str_cat\r" "20x170" screen
    out "  [word]   │ str_cat " assert-contains out "│   Kind          Word" assert-contains
    "/str_\rj" "20x170" screen
    out "│   Kind  " assert-contains
    "/str_cat\r" "20x120" screen
    out "│   Kind" assert-not-contains
    # (the position at the status line's end)
    "jj" "12x100" screen
    out " 3/" assert-contains
    "--theme none" l2docs ok
    "--theme light --screen 10x100 --keys j" l2docs ok
    out "L2 docs" assert-contains
    "--theme 16 --screen 10x100 --keys j" l2docs ok
    out "L2 docs" assert-contains
    "--theme purple" l2docs
    code 0 assert!= err "--theme takes dark, light, 16 or none" assert-contains
end

test "l2docs: --effect lists the words of an effect's shape"
    # (names ignored, * the rest, spaces free: the same inputs and outputs)
    __tui_l2docs "l2docs" _sup_tool dup strlen cmd_new "--root" cmd_arg root cmd_arg
    "--effect" cmd_arg "[*, a:any | b:any] -> [* | c:any]" cmd_arg "--list" cmd_arg root cmd_cwd run
    code 0 assert=
    out "\n+ " assert-contains
    out "\nswap " assert-not-contains
    out "\nstrlen " assert-not-contains
    "--effect nonsense" l2docs
    code 0 assert!= err "--effect takes a stack effect" assert-contains
end

test "l2docs: navigation (files, marks, go to, the references' links)"
    # ({ } the next and the previous file)
    "}" "8x100" screen
    out " stdlib/core/core.sl:" assert-not-contains
    "}{" "8x100" screen
    out " stdlib/core/core.sl:" assert-contains
    # (: goes to an entry by its name)
    ":str_cat\r" "12x100" screen
    out "\nstr_cat " assert-contains out "Stack effect" assert-contains
    ":ct-lang-activate\r" "12x100" screen
    out "Section " assert-contains
    ":nothing_here\r" "8x100" screen
    out "no entry of that name" assert-contains
    # (marks: m and a letter, ' and the letter)
    "jjjma\nGgg'a" "8x100" screen
    out " 4/" assert-contains
    "/str_cat\r\rmb\e\n'b" "12x100" screen
    out "Stack effect" assert-contains
    "'z" "8x100" screen
    out "no such mark" assert-contains
    # (a word the language reference names opens in the library)
    "2/let\r\r\t\r" "40x100" screen
    out "Stack effect" assert-contains out "File          stdlib/" assert-contains
end

test "l2docs: the files and the examples, copying, --query"
    # (8: the library's files by their header comments; Enter: the header
    # and the file's entries)
    "8/json.sl\r" "12x100" screen
    out "stdlib/json.sl " assert-contains out "json - parse JSON" assert-contains
    # (140 columns, under the split screen's 150: the file's absolute path
    # beside its label also from a checkout of a long path)
    "8/json.sl\r\r" "300x140" screen
    out "File          " assert-contains out "Entries (" assert-contains out "json_parse" assert-contains
    # (9: the examples; Enter: the header, the words it uses, the source)
    "9/bf\r\r" "80x100" screen
    out "examples/bf.sl" assert-contains out "Brainfuck" assert-contains
    out "Uses (" assert-contains out "Source" assert-contains
    # (R: the example built and run; with --screen, its output under it)
    "9/state_machine\rR" "30x100" screen
    out "\nOutput " assert-contains out "  42       number: integer" assert-contains
    out "  [exited 0]" assert-contains
    out " R run  E lev " assert-contains
    # (E in lev's terminal, LEV_TERM set: a request to lev, OSC 51)
    __tui_l2docs "l2docs" _sup_tool dup strlen cmd_new "--root" cmd_arg root cmd_arg
    "--screen" cmd_arg "20x100" cmd_arg "--keys" cmd_arg "1/puts\rE" cmd_arg "LEV_TERM" "1" cmd_env
    root cmd_cwd run ok
    out "\e]51;open " assert-contains out "opened in lev" assert-contains
    "--tab files json" l2docs ok
    out "stdlib/json.sl " assert-starts-with
    "--tab examples brainfuck" l2docs ok
    out "examples/bf.sl " assert-starts-with
    # (the search over every tab finds them too)
    "--tab all brainfuck" l2docs ok
    out "  [example  " assert-contains out "examples/bf.sl]" assert-contains
    # (y and n, e or f: the name, the effect, the file and line copied)
    "/str_cat\ryn" "12x100" screen
    out " copied" assert-contains
    "--query str_cat" l2docs ok
    out "str_cat " assert-starts-with
end

test "l2docs on a pseudo-terminal"
    "script" have? not if "no script" skip-test end
    "timeout" have? not if "no timeout" skip-test end
    __tui_l2docs "l2docs" _sup_tool dup strlen
    let p pn in
        "(sleep 1; printf /str_cat; sleep 0.5; printf '\\r'; sleep 0.3; printf '\\r'; sleep 0.5; printf q; sleep 0.3; printf q) | "
        "timeout 20 script -qfec \"stty rows 30 cols 100; " str_cat p pn str_cat " --root " str_cat root str_cat
        "\" /dev/null" str_cat sh
    end
    code 0 assert=
    out "\e[?1049h" assert-contains
    out "Stack effect" assert-contains
    out "\e[?1049l" assert-contains
end
