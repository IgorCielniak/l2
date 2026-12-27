# The terminal emulation (libs/vt.sl): what each control sequence makes of
# the screen, the answers, what a program cannot do with it, lines wrapped
# again at another size, the history with its attributes, and random streams
# under the memory check (vt_fuzz.sl).
#
# The screens here were compared with tmux's.  Where it differs an xterm's
# way was taken: a line feed that a wrap makes fills the new row with the
# current background; CSI K after the last column was written erases it; CSI L
# and M do nothing outside the scroll region; CSI b goes on in the next row;
# ESC 7 is kept for each screen apart; bytes that are no UTF-8 show as U+FFFD.
#
#   selfhost/l2s tools/l2tests/test_vt.sl -o build/l2tests/test_vt
#   build/l2tests/test_vt

import ./tools_support.sl
import ./fuzz_support.sl
import ../../libs/vt.sl
import short_circuit.sl

#screen-of [* | v:VT] -> [* | s:str]
# Its rows, each ended by `|`, those that are empty at the end left out, then
# the cursor.
word screen-of
    let v:VT in
        256 strbuf_new v.rows@ let sb n in
            while n 0 > and-if v n 1 - vt_row_text let s k in s k str_free k 0 == end end do -1 n+! end
            n for r in sb v r vt_row_text let s k in s k strbuf_append '|' strbuf_append_char s k str_free end sb! end
            sb v.r@ strbuf_append_int ',' strbuf_append_char v.c@ strbuf_append_int strbuf_detach
        end
    end
end

#ctl [* | text:str] -> [* | s:str]
# A new string with the control characters a string cannot be written with:
# `<8>` is a backspace.
word ctl
    let text:str in
        text str_copy 28 for code in
            code int>str "<" 2swap str_cat 2dup ">" str_cat 2swap str_free let name:str in
                2dup name contains? if
                    2dup name 1 halloc dup code u8! dup let one in 1 replace one hfree end 2swap str_free
                end
                name str_free
            end
        end
    end
end

#shows [*, rows:int, cols:int, text:str | want:str] -> [*]
# What a screen of that size makes of the text, given whole and byte by byte.
word shows
    let rows cols text:str want:str in
        text ctl text!
        rows cols vt_new let v in v text vt_feed v screen-of want assert-str= v vt_free end
        rows cols vt_new let v in
            text.len for i in v text.ptr i + 1 vt_feed end
            v screen-of want assert-str= v vt_free
        end
        text str_free
    end
end

#answers [*, text:str | want:str] -> [*]
# What a screen of 5 rows and 20 columns answers (its ESCs as ^).
word answers
    let text:str want:str in
        5 20 vt_new let v in
            v text vt_feed v vt_take_reply let s n in
                n for i in s i + u8@ 27 == if s i + '^' u8! end end
                s n want assert-str= s n str_free
            end
            v vt_free
        end
    end
end

#styled [*, text:str | want:str] -> [*]
# The SGR (without ESC [ 0) that gives the first cell's style.
word styled
    let text:str want:str in
        2 10 vt_new let v:VT in
            v text vt_feed
            VtStyle.size alloc as VtStyle let s:VtStyle in
                v 0 0 s vt_cell_style
                64 strbuf_new s vt_append_sgr let sb in sb strbuf_str let a n in a 3 + n 3 - want assert-str= end sb strbuf_free end
                s VtStyle.size free
            end
            v vt_free
        end
    end
end

#cells-of [*, v:VT, cells_:ptr | n:int] -> [* | s:str]
word cells-of let v:VT p n in 64 strbuf_new n for i in v.pool@ p i cells + @ vt_append_char end strbuf_detach end end

#history-of [* | v:VT] -> [* | s:str]
# The history's rows, each ended by `|`, or by `>` when its line goes on.
word history-of
    let v:VT in
        64 strbuf_new v.cols@ cells alloc let sb buf in
            v vt_history for i in
                v buf v i buf v.cols@ vt_history_row cells-of let s n in
                    sb s n strbuf_append v i vt_history_wrapped? if '>' else '|' end strbuf_append_char sb! s n str_free
                end
            end
            buf v.cols@ cells free
            sb strbuf_detach
        end
    end
end

test "the cursor's moves"
    5 10 "\e[3;4Hb" "||   b|2,4" shows
    5 10 "\e[3;4H\e[Aa\e[2Bb\e[3Dc\e[Dd" "|   a||  d b|3,3" shows
    5 10 "\e[99;99Hx\e[H\e[2Ey\e[Fz\e[4Gw\e[3dv" "|z  w|y   v||         x|2,5" shows
    5 10 "ab<8>c\rd\ne" "dc| e|1,2" shows
    3 10 "\e7\e[2;5Hx\e8y" "y|    x|0,1" shows
    3 10 "\e[2;2H\e[s\e[H\e[ux" "| x|1,2" shows
end

test "wrapping at the last column"
    3 5 "abcdefg" "abcde|fg|1,2" shows
    # the last column written, the cursor waits there
    3 5 "abcde" "abcde|0,4" shows
    3 5 "abcde\r\nf" "abcde|f|1,1" shows
    3 5 "abcde<8>x" "abcxe|0,4" shows
    3 5 "abcde\e[Kf" "abcd|f|1,1" shows
    3 5 "abcde\e[31mf" "abcde|f|1,1" shows
    3 5 "\e[?7labcdefg" "abcdg|0,4" shows
    3 5 "\e[?7labcdefg\e[?7hhi" "abcdh|i|1,1" shows
    # one that takes two columns does not fit in the last
    3 5 "abcd日x" "abcd|日x|1,3" shows
    2 5 "1\r\n2\r\n3\r\n4" "3|4|1,1" shows
end

test "erasing, inserting and deleting"
    3 6 "aaaaaabbbbbbcccccc\e[2;3H\e[J" "aaaaaa|bb|1,2" shows
    3 6 "aaaaaabbbbbbcccccc\e[2;3H\e[1J" "|   bbb|cccccc|1,2" shows
    3 6 "aaaaaabbbbbbcccccc\e[2;3H\e[2J" "1,2" shows
    3 6 "aaaaaabbbbbbcccccc\e[2;3H\e[K" "aaaaaa|bb|cccccc|1,2" shows
    3 6 "aaaaaabbbbbbcccccc\e[2;3H\e[1K" "aaaaaa|   bbb|cccccc|1,2" shows
    3 6 "aaaaaabbbbbbcccccc\e[2;3H\e[2K" "aaaaaa||cccccc|1,2" shows
    2 6 "abcdef\e[1;2H\e[2X" "a  def|0,1" shows
    2 6 "abcdef\e[1;2H\e[2@" "a  bcd|0,1" shows
    2 6 "abcdef\e[1;2H\e[2P" "adef|0,1" shows
    2 6 "abcdef\e[1;2H\e[99P" "a|0,1" shows
    2 6 "abcdef\e[1;2H\e[4hXY\e[4lZ" "aXYZcd|0,4" shows
    4 6 "1\r\n2\r\n3\r\n4\e[2;2H\e[L" "1||2|3|1,0" shows
    4 6 "1\r\n2\r\n3\r\n4\e[2;2H\e[2M" "1|4|1,0" shows
    2 6 "a\e[3bc" "aaaac|0,5" shows
end

test "a scroll region and origin mode"
    5 5 "1\r\n2\r\n3\r\n4\r\n5\e[2;4r\e[4;1H\nx" "1|3|4|x|5|3,1" shows
    5 5 "1\r\n2\r\n3\r\n4\r\n5\e[2;4r\e[2;1H\eMx" "1|x|2|3|5|1,1" shows
    5 5 "1\r\n2\r\n3\r\n4\r\n5\e[2;4r\e[S" "1|3|4||5|0,0" shows
    5 5 "1\r\n2\r\n3\r\n4\r\n5\e[2;4r\e[2T" "1|||2|5|0,0" shows
    # outside it nothing scrolls, and lines are not put in
    5 5 "1\e[2;4r\e[5;1Hx\ny" "1||||xy|4,2" shows
    5 5 "1\r\n2\e[2;4r\e[1;1H\e[L\e[M" "1|2|0,0" shows
    # up and down stop at its edge
    5 5 "\e[2;4r\e[3;1H\e[9Aa\e[9Bb" "|a|| b|3,2" shows
    5 5 "\e[2;4r\e[?6ha\e[9;9Hb\e[?6lc" "c|a||    b|0,1" shows
    # one that is no region is left out
    3 5 "\e[3;2r\e[3;1Hx\r\ny" "|x|y|2,1" shows
end

test "tab stops"
    2 20 "a\tb\tc\td" "a       b       c  d|0,19" shows
    2 20 "\e[3g\e[4G\eH\e[9G\eH\ra\tb\tc\e[Zd\e[2Ze" "a  e    d|0,4" shows
    2 20 "\e[2Ix\e[2Zy" "        y       x|0,9" shows
    2 20 "\e[9G\e[g\ra\tb" "a               b|0,17" shows
end

test "wide characters, and halves of them"
    2 8 "日本語" "日本語|0,6" shows
    2 8 "日本語\e[2GX" " X本語|0,2" shows
    2 8 "日本語\e[3GX" "日X 語|0,3" shows
    2 8 "日本語\e[2G\e[P" " 本語|0,1" shows
    2 8 "日本語\e[4G\e[K" "日|0,3" shows
    1 1 "日x" "x|0,0" shows
end

test "marks stay with their character"
    2 10 "éx" "éx|0,2" shows
    2 10 "a\e[5G\e[2Gb́" "ab́|0,2" shows
    2 10 "👨‍👩‍👧x" "👨‍👩‍👧x|0,3" shows
    2 10 "❤️x" "❤️x|0,2" shows
    # nothing before it
    2 10 "́x" "x|0,1" shows
    2 10 vt_new let v in
        v "é日" vt_feed
        v 0 0 vt_cell_text "é" assert-str= v 0 1 vt_cell_text "日" assert-str= v 0 2 vt_cell_text "" assert-str=
        v 0 0 vt_cell vt_cell_char 'e' assert=
        v vt_free
    end
    # so many that they do not fit: the rest is left out
    2 10 vt_new let v in
        v "a" vt_feed 100 for v "́" vt_feed end v "b" vt_feed
        v 0 0 vt_cell_text nip VT_MAX_CLUSTER <= assert-true v 0 1 vt_cell_text "b" assert-str= v vt_free
    end
end

test "the line drawing set"
    2 10 "\e(0lqk\e(Bq" "┌─┐q|0,4" shows
    2 10 "\e)0q\e[1Gqx" "qx|0,2" shows
    2 10 "\e)0<14>qx<15>qx" "─│qx|0,4" shows
end

test "attributes"
    "\e[1;2;3;4;5;7;8;9;53mx" ";1;2;3;4;5;7;8;9;53m" styled
    "\e[1;2;3;4;5;7;8;9;53m\e[22;23;24;25;27;28;29;55mx" "m" styled
    "\e[31;42mx" ";31;42m" styled
    "\e[91;102mx" ";91;102m" styled
    "\e[31;42m\e[39;49mx" "m" styled
    "\e[31;42m\e[mx" "m" styled
    "\e[38;5;200;48;5;16mx" ";38:5:200;48:5:16m" styled
    "\e[38;2;1;2;3mx" ";38:2::1:2:3m" styled
    "\e[38:2:1:2:3mx" ";38:2::1:2:3m" styled
    "\e[38:2::1:2:3;1mx" ";1;38:2::1:2:3m" styled
    "\e[48;2;1;2;3;4mx" ";4;48:2::1:2:3m" styled
    "\e[4:3;58;2;9;8;7mx" ";4:3;58:2::9:8:7m" styled
    "\e[21mx" ";4:2m" styled
    "\e[4:3m\e[4:0mx" "m" styled
    # a colour that is wrong is none
    "\e[38;2;1;2mx" "m" styled
    "\e[38;5;999mx" "m" styled
    "\e[38;5mx" "m" styled
    # what is erased gets the background alone
    "\e[1;4;31;48;2;1;2;3m\e[K" ";48:2::1:2:3m" styled
    2 10 vt_new let v in
        v "\e[1;38;2;255;0;0mx" vt_feed
        v 0 0 vt_cell vt_cell_attr VT_BOLD 197 bor assert=
        v vt_free
    end
end

test "links"
    2 10 vt_new let v:VT in
        v "\e]8;;http://a.b/c\e\\x\e]8;;\e\\y\e]8;id=7;http://q\e\\z\e]8;;no spaces\e\\w" vt_feed
        VtStyle.size alloc as VtStyle let s:VtStyle in
            v 0 0 s vt_cell_style v.pool@ s.link@ vt_link "http://a.b/c" assert-str=
            v 0 1 s vt_cell_style v.pool@ s.link@ vt_link "" assert-str=
            v 0 2 s vt_cell_style v.pool@ s.link@ vt_link "http://q" assert-str=
            v 0 3 s vt_cell_style v.pool@ s.link@ vt_link "" assert-str=
            s VtStyle.size free
        end
        v vt_free
    end
end

test "the alternate screen"
    3 10 vt_new let v in
        v "main\e[?1049h" vt_feed v vt_alt? 1 assert= v screen-of "0,4" assert-str=
        v "\e[2;2Halt" vt_feed v screen-of "| alt|1,4" assert-str=
        v "\e[?1049l" vt_feed v vt_alt? 0 assert= v screen-of "main|0,4" assert-str=
        # what scrolls there is not kept
        v "\e[?1049h1\n2\n3\n4\n5\e[?1049l" vt_feed v vt_take_scrolled "" assert-str=
        v vt_free
    end
end

test "modes the program around asks for"
    3 10 vt_new let v in
        v vt_mouse 0 assert= v vt_focus_events? 0 assert= v vt_held? 0 assert= v vt_reversed? 0 assert= v vt_app_keypad? 0 assert=
        v "\e[?1002;1006;1004;2026;5;1;2004h\e=\e[5 q" vt_feed
        v vt_mouse 1002 assert= v vt_focus_events? 1 assert= v vt_held? 1 assert= v vt_reversed? 1 assert=
        v vt_app_cursor? 1 assert= v vt_app_keypad? 1 assert= v vt_bracketed_paste? 1 assert= v vt_cursor_shape 5 assert=
        v "\e[!p" vt_feed v vt_app_cursor? 0 assert= v vt_cursor_shape 0 assert= v vt_bracketed_paste? 1 assert=
        v "\ec" vt_feed v vt_mouse 0 assert= v vt_bracketed_paste? 0 assert= v vt_held? 0 assert=
        v vt_free
    end
end

#mouse-says [*, modes:str, row:int, col:int, button:int, event:int | want:str] -> [*]
# What a program with these modes gets for the event on a screen of 250
# columns (the ESC as ^).
word mouse-says
    let modes:str row col button event want:str in
        5 250 vt_new let v in
            v modes vt_feed
            32 strbuf_new v row col button event vt_append_mouse strbuf_detach let s n in
                n if s '^' u8! end
                s n want assert-str= s n str_free
            end
            v vt_free
        end
    end
end

test "the mouse in the program's encoding"
    "" 1 2 VT_MOUSE_LEFT VT_MOUSE_PRESS "" mouse-says
    "\e[?1000h" 1 2 VT_MOUSE_LEFT VT_MOUSE_PRESS "^[M #\"" mouse-says
    "\e[?1000h" 1 2 VT_MOUSE_LEFT VT_MOUSE_RELEASE "^[M##\"" mouse-says
    "\e[?1000h" 1 2 VT_MOUSE_LEFT VT_MOUSE_MOVE "" mouse-says
    "\e[?1000h" 1 240 VT_MOUSE_LEFT VT_MOUSE_PRESS "" mouse-says
    "\e[?1000;1006h" 1 240 VT_MOUSE_LEFT VT_MOUSE_PRESS "^[<0;241;2M" mouse-says
    "\e[?1000;1006h" 1 2 VT_MOUSE_RIGHT VT_MOUSE_CTRL bor VT_MOUSE_RELEASE "^[<18;3;2m" mouse-says
    "\e[?1002;1006h" 1 2 VT_MOUSE_LEFT VT_MOUSE_MOVE "^[<32;3;2M" mouse-says
    "\e[?1002;1006h" 1 2 VT_MOUSE_NONE VT_MOUSE_MOVE "" mouse-says
    "\e[?1003;1006h" 1 2 VT_MOUSE_NONE VT_MOUSE_MOVE "^[<35;3;2M" mouse-says
    "\e[?1003;1006h" 1 2 VT_MOUSE_WHEEL_UP VT_MOUSE_PRESS "^[<64;3;2M" mouse-says
    "\e[?1000;1015h" 1 2 VT_MOUSE_LEFT VT_MOUSE_PRESS "^[32;3;2M" mouse-says
    "\e[?1000;1005h" 1 200 VT_MOUSE_LEFT VT_MOUSE_PRESS "^[M é\"" mouse-says
    "\e[?9h" 1 2 VT_MOUSE_LEFT VT_MOUSE_RELEASE "" mouse-says
    "\e[?1003h\e[?1000l" 1 2 VT_MOUSE_LEFT VT_MOUSE_PRESS "" mouse-says
    # a place that is not on the screen
    "\e[?1000h" 5 2 VT_MOUSE_LEFT VT_MOUSE_PRESS "" mouse-says
end

test "answers"
    "\e[5n" "^[0n" answers
    "\e[3;7H\e[6n" "^[3;7R" answers
    "\e[2;4r\e[?6h\e[2;7H\e[6n\e[?6n" "^[2;7R^[?2;7R" answers
    "\e[c\e[>c\e[=c" "^[?62;22c^[>41;354;0c^P!|00000000^\\" answers
    "\e[18t\e[14t\e[16t" "^[8;5;20t^[4;80;160t^[6;16;8t" answers
    "\e[?7$p\e[?25l\e[?25$p\e[?2026$p\e[4$p\e[?12345$p" "^[?7;1$y^[?25;2$y^[?2026;2$y^[4;2$y^[?12345;0$y" answers
    "\e[1;31m\eP$qm\e\\\eP$q q\e\\\e[2;3r\eP$qr\e\\\eP$qx\e\\" "^P1$r0;1;31m^\\^P1$r0 q^\\^P1$r2;3r^\\^P0$r^\\" answers
    "\eP+q524742;5858\e\\" "^P1+r524742=382F382F38^\\^P0+r^\\" answers
    # colours: only those known
    "\e]10;?\e\\" "" answers
    "\e]11;#102030\e\\\e]11;?\e\\" "^]11;rgb:1010/2020/3030^\\" answers
    "\e]4;5;rgb:1/2/3\e\\\e]4;5;?\e\\\e]104\e\\\e]4;5;?\e\\" "^]4;5;rgb:1111/2222/3333^\\" answers
end

test "colours the program sets"
    2 10 vt_new let v in
        v "\e]10;#fff;rgb:12/34/56\e\\\e]4;3;#aabbcc;4;rgb:ffff/0/0\e\\" vt_feed
        v vt_colors let fg bg cursor in fg 0xffffff assert= bg 0x123456 assert= cursor -1 assert= end
        v 3 vt_palette 0xaabbcc assert= v 4 vt_palette 0xff0000 assert= v 5 vt_palette -1 assert=
        v "\e]110\e\\\e]104;3\e\\" vt_feed
        v vt_colors 2drop -1 assert= v 3 vt_palette -1 assert= v 4 vt_palette 0xff0000 assert=
        v vt_free
    end
    "#12345" vt_parse_color -1 assert= "rgb:1/2" vt_parse_color -1 assert= "red" vt_parse_color -1 assert= "rgb:1/2/3/4" vt_parse_color -1 assert=
end

test "a program cannot make the terminal type for it"
    # its title, a name, the clipboard: no answer has them
    "\e]2;rm -rf\e\\\e[21t\e[20t\e]52;c;?\e\\\ekname\e\\\e[>q" "^P>|l2 vt(1)^\\" answers
    # nor something it asked about
    "\eP$qrm -rf\e\\\eP+q726D\e\\" "^P0$r^\\^P0+r^\\" answers
    # and the answers nobody reads do not fill the memory
    5 20 vt_new let v in
        100000 for v "\e[c" vt_feed end
        v vt_take_reply let s n in n VT_MAX_REPLY <= n 0 > and assert-true s n str_free end
        v vt_free
    end
end

#repeated [*, what:str | n:int] -> [* | s:str]
word repeated let what:str n in what n str_repeat end end

test "titles, names, requests and the clipboard have limits"
    2 10 vt_new let v in
        v "\e]2;a\tb\e\\" vt_feed v vt_title "ab" assert-str=
        v "\e]0;żółw日\e\\" vt_feed v vt_title "żółw日" assert-str=
        v "\e]2;" vt_feed "ż" 2000 repeated let s n in v s n vt_feed s n str_free end v "\e\\" vt_feed
        v vt_title let s n in n VT_MAX_TITLE <= n VT_MAX_TITLE 4 - > and assert-true s n utf8_valid? assert-true end
        # one longer than any may be is left out whole, and what follows is not
        v "\e]2;old\e\\\e]2;" vt_feed "x" 10000 repeated let s n in v s n vt_feed s n str_free end v "\e\\ok" vt_feed
        v vt_title "old" assert-str= v screen-of "ok|0,2" assert-str=
        v "\ekwin\e\\" vt_feed v vt_name "win" assert-str=
        v "\e]52;c;aGk=\e\\" vt_feed v vt_clipboard 1 assert= "aGk=" assert-str=
        v "\e]52;c;not base64\e\\" vt_feed v vt_clipboard 1 assert= 2drop
        v "\e]52;c;" vt_feed 200 for "QUJD" 2000 repeated let s n in v s n vt_feed s n str_free end end v "\e\\" vt_feed
        v vt_clipboard 1 assert= 2drop
        v "\e]51;" vt_feed "x" 600 repeated let s n in v s n vt_feed s n str_free end v "\e\\\e]51;y\e\\" vt_feed
        v vt_take_requests let s n in s n "y\n" assert-str= s n str_free end
        # the titles' stack
        v "\e]2;one\e\\\e[22t\e]2;two\e\\\e[23t" vt_feed v vt_title "one" assert-str=
        100 for v "\e[22t" vt_feed end 200 for v "\e[23t" vt_feed end v vt_title "one" assert-str=
        v vt_free
    end
end

test "sequences that are broken, cut or not known"
    2 20 "a\e[31\e[1mb" "ab|0,2" shows
    2 20 "a\e[1;2$zb" "ab|0,2" shows
    2 20 "a\e[2?hb" "ab|0,2" shows
    2 20 "a\e[99999999999999999999Cb" "a                  b|0,19" shows
    2 20 "a\e[1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1;1mb" "ab|0,2" shows
    2 20 "a\eP1;2q#0;2~~\e\\b" "ab|0,2" shows
    2 20 "a\e_apc\e\\b\e^pm\e\\c\eXsos\e\\d" "abcd|0,4" shows
    2 20 "a\e]99;what\e\\b" "ab|0,2" shows
    2 20 "a\ePtmux;\e\e]2;x\e\\b" "ab|0,2" shows
    # a control character inside acts, CAN ends the sequence
    2 20 "abc\e[2\rCd" "abd|0,3" shows
    2 20 "a\e[3<24>1mb" "a1mb|0,4" shows
    2 20 "a\e]2;x<24>b" "ab|0,2" shows
    2 20 "a\e]2;x<7>b" "ab|0,2" shows
    2 20 vt_new let v in
        8 alloc let b in
            # bytes that are no UTF-8
            b 0xff u8! v b 1 vt_feed b 0xe2 u8! v b 1 vt_feed v "a" vt_feed b 0xc0 u8! v b 1 vt_feed v "x" vt_feed
            v screen-of "��a�x|0,5" assert-str=
            b 8 free
        end
        v vt_free
    end
end

#resized [*, rows:int, cols:int, text:str, to_rows:int, to_cols:int | want:str] -> [*]
# The screen of the text after another size, its history before it.
word resized
    let rows cols text:str r c want:str in
        rows cols vt_new let v in
            v 100 vt_history_limit v text vt_feed
            v r c vt_resize
            v history-of v screen-of let h hn s n in h hn "/" str_cat s n str_cat want assert-str= end
            v vt_free
        end
    end
end

test "another size: the lines are wrapped again"
    3 10 "abcdefgh" 3 4 "/abcd|efgh|1,3" resized
    3 10 "abcdefgh\r\nx" 3 4 "/abcd|efgh|x|2,1" resized
    3 10 "abcdefgh\r\nx" 2 4 "abcd>/efgh|x|1,1" resized
    2 4 "abcdefgh\r\nx" 2 10 "/abcdefgh|x|1,1" resized
    # a wide character is not cut
    3 10 "a日本語" 3 4 "/a日|本語|1,3" resized
    3 6 "a日本語" 3 4 "/a日|本語|1,3" resized
    # the cursor stays with its character
    3 10 "abcdefgh\e[1;6H" 3 4 "/abcd|efgh|1,1" resized
    3 10 "ab\e[1;9H" 3 4 "/ab|0,3" resized
    # fewer rows: empty ones at the end go first, then those at the top
    5 10 "a\r\nb" 2 10 "/a|b|1,1" resized
    5 10 "a\r\nb\r\nc\r\nd" 2 10 "a|b|/c|d|1,1" resized
    # more rows: the history comes back when the screen was full
    2 10 "a\r\nb\r\nc\r\nd" 3 10 "a|/b|c|d|2,1" resized
    2 10 "a\r\nb\r\nc\r\nd\e[H\e[J" 4 10 "a|b|c|d|/0,0" resized
end

test "another size on the alternate screen"
    4 10 vt_new let v in
        v 10 vt_history_limit v "abcdefgh\r\nxy\e[?1049h\e[Halt text\e[4;1Hend" vt_feed
        v 2 5 vt_resize v screen-of "|end|1,3" assert-str=
        v 4 10 vt_resize v screen-of "|end|1,3" assert-str=
        v "\e[?1049l" vt_feed v screen-of "abcdefgh|xy|1,2" assert-str=
        v vt_free
    end
end

test "the history"
    2 5 vt_new let v:VT in
        v 3 vt_history_limit
        v "\e[31ma\e[m\r\nabcdefgh\r\n日\r\nx\r\ny" vt_feed
        v history-of "abcde>fgh|日|" assert-str= v vt_history_end 4 assert=
        v "\e[1;32mg\r\n\r\n\e[m" vt_feed
        v history-of "日|x|yg|" assert-str= v vt_history_end 6 assert=
        8 cells alloc let buf in
            v 2 buf 8 vt_history_row 2 assert=
            buf @ 32 shr 0 assert= buf 8 + @ 32 shr VT_BOLD 3 bor assert=
            v 3 buf 8 vt_history_row 0 assert=
            buf 8 cells free
        end
        # at another width
        v 100 vt_history_limit v "\e[H\e[Jabcdefghijklmno\r\n1\r\n2" vt_feed
        v 2 4 vt_resize v history-of "日|x|yg|abcd>efgh>ijkl>mno|" assert-str=
        v 2 20 vt_resize v history-of "日|x|yg|abcdefghijklmno|" assert-str=
        v "\e[3J" vt_feed v vt_history 0 assert=
        # a screen that is erased goes there
        v "\e[H\e[2Jone\r\ntwo\e[2J" vt_feed v history-of "1|2|one|two|" assert-str=
        v vt_history_clear v vt_history 0 assert= v vt_history_bytes 0 assert=
        v vt_free
    end
end

test "a long history in little memory"
    24 80 vt_new let v in
        v 5000 vt_history_limit
        20000 for v "a line of text as programs write them, some forty\r\n" vt_feed end
        v vt_history 5000 assert= v vt_history_bytes 600000 < assert-true
        v 24 30 vt_resize v vt_history 5000 assert= v 24 80 vt_resize v vt_history 5000 <= assert-true
        v vt_free
    end
end

test "where prompts and output start"
    4 10 vt_new let v in
        v 10 vt_history_limit
        v "\e]133;A\e\\$ ls\r\n\e]133;C\e\\x\r\ny" vt_feed
        v 0 vt_row_flags VT_ROW_PROMPT assert= v 1 vt_row_flags VT_ROW_OUTPUT assert= v 2 vt_row_flags 0 assert=
        v "\r\n\r\n" vt_feed v 0 vt_history_flags VT_ROW_PROMPT assert=
        v 4 3 vt_resize v 0 vt_history_flags VT_ROW_PROMPT assert=
        v vt_free
    end
end

test "text pasted cannot leave its brackets"
    2 10 vt_new let v in
        32 strbuf_new v "a\nb" vt_append_paste strbuf_detach let s n in s n "a\rb" assert-str= s n str_free end
        v "\e[?2004h" vt_feed
        64 strbuf_new v "a\e[201~\nrm" vt_append_paste strbuf_detach let s n in s n "\e[200~a[201~\rrm\e[201~" assert-str= s n str_free end
        v vt_free
    end
end

test "two screens with one pool"
    vt_pool_new let pool in
        2 10 pool vt_new_in 2 10 pool vt_new_in let a b in
            a "\e[38;2;1;2;3mx" vt_feed b "\e[38;2;1;2;3mx" vt_feed
            a 0 vt_row_cells @ b 0 vt_row_cells @ assert=
            # many styles that come and go: those in use stay
            2000 for i in b "\e[H\e[38;2;9;9;" vt_feed b i int>str vt_feed b ";48;5;" vt_feed b i 200 / int>str vt_feed b "mz" vt_feed end
            VtStyle.size alloc as VtStyle let s:VtStyle in
                a 0 0 s vt_cell_style s.fg@ VT_RGB 0x010203 bor assert=
                s VtStyle.size free
            end
            a vt_free b vt_free
        end
        pool vt_pool_free
    end
end

@timeout 300000
test-each "random streams: whole, in pieces and at other sizes, under the memory check" ( "--check-memory=full" "40" ) ( "-O3 --check-overflow" "1000" )
    let flags:str runs:str in
        l2s "tools/l2tests/vt_fuzz.sl" root-path cmd_arg flags args "-o" cmd_arg "vt_fuzz" scratch-path cmd_arg run ok
        # (another seed: L2_FUZZ_SEED)
        "vt_fuzz" prog "L2_FUZZ_SEED" "1000" env-str cmd_arg runs cmd_arg 300000 cmd_timeout run
        out+err "ok\n" assert-str= code 0 assert=
    end
end
