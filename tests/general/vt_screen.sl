# vt.sl: a program's output (escape sequences) drawn on a screen: the
# cursor's moves, wrapping, erasing, inserting and deleting, a scroll
# region, the lines that go off the top, the reports, the alternate
# screen, the attributes, the line drawing set, wide characters, bad
# UTF-8, a resize, the screen as text.

import stdlib.sl
import str.sl
import libs/vt.sl

#show [* | vt] -> [*]
# Its rows between bars, then the cursor.
word show
    with v in
        v @ vt_rows upto
            v @ swap vt_row_text
            "|" write_buf 2dup write_buf "|" puts str_free
        end
        v @ vt_cursor swap puti " " write_buf puti cr
    end
end

#scrolled [* | vt] -> [*]
word scrolled
    "scrolled:" puts vt_take_scrolled 2dup write_buf str_free
end

#text [* | vt] -> [*]
# vt_text and the cursor's offset in it.
word text
    vt_text with a n c in "[" write_buf a @ n @ write_buf "] " write_buf c @ puti cr a @ n @ str_free end
end

#vis [*, addr | len] -> [*]
# The bytes written, an ESC as ^[.
word vis
    with a n in
        n @ upto a @ swap + c@ dup 27 == if drop "^[" write_buf else putc end end
    end
end

#feedb [*, vt | byte] -> [*]
# One byte (those a string cannot hold).
word feedb
    8 alloc
    with v b p in p @ b @ c! v @ p @ 1 vt_feed p @ 8 free end
end

word main
    4 10 vt_new
    with v in
        v @ "hello\r\nworld\e[1;8Hx\e[3;2Habc" vt_feed v @ show
        v @ "\e[2J\e[Hline1\nline2\r\nline3\r\nline4\r\nline5\r\n0123456789abc" vt_feed v @ show
        v @ scrolled
        v @ "\e[2;3H\e[6n\e[c\e[>c\e[5n" vt_feed v @ vt_take_reply "reply: " write_buf 2dup vis cr str_free
        v @ "\e[?1049h\e[Halt\e[2;3H\e[31mred" vt_feed v @ show
        v @ vt_alt? puti cr
        v @ 1 4 vt_cell dup vt_cell_char puti " " write_buf vt_cell_attr puti cr
        v @ "\e[?1049l" vt_feed v @ show
        v @ vt_alt? puti cr
        v @ "\e[2J\e[H\e(0lqqk\e(B 日本" vt_feed v @ show
        v @ 3 6 vt_resize v @ show
        v @ vt_free
    end
    5 10 vt_new
    with v in
        # insert mode, ich, dch, ech, el, ed
        v @ "abcdef\r\e[4hXY\e[4l\e[1;3H\e[2P\e[1;1H\e[2@" vt_feed
        v @ "\e[2;1H0123456789\e[2;4H\e[3X\e[3;1Hhello\e[3;3H\e[1K" vt_feed v @ show
        # a scroll region: rows 2-4, lines inserted, reverse index
        v @ "\e[2J\e[1;1Hr1\r\nr2\r\nr3\r\nr4\r\nr5\e[2;4r\e[4;1H\nnew\e[2;1H\eMtop\e[3;1H\e[L" vt_feed v @ show
        v @ scrolled
        v @ "\e[r\e[5;1H\n\nlast" vt_feed v @ show
        v @ scrolled
        # requests to the program around the terminal (OSC 51)
        v @ "\e]51;open f.sl:3" vt_feed v @ 7 feedb v @ "\e]51;x\e\\" vt_feed
        "requests:" puts v @ vt_take_requests 2dup write_buf str_free
        v @ vt_take_requests nip puti cr
        # a title (BEL and ST), colours
        v @ "\e]2;my title" vt_feed v @ 7 feedb v @ vt_title puts
        v @ "\e]0;other\e\\" vt_feed v @ vt_title puts
        v @ "\e[1;38;5;200;48;2;0;0;255mZ\e[0m" vt_feed
        v @ vt_cursor v @ -rot 1 - vt_cell vt_cell_attr puti cr
        # modes
        v @ vt_app_cursor? v @ vt_bracketed_paste? v @ vt_cursor_shown? puti puti puti cr
        v @ "\e[?1h\e[?2004h\e[?25l" vt_feed
        v @ vt_app_cursor? v @ vt_bracketed_paste? v @ vt_cursor_shown? puti puti puti cr
        # bad UTF-8, a tab
        v @ "\e[H\e[2J" vt_feed v @ 255 feedb v @ "\tT" vt_feed v @ show
        v @ vt_free
    end
    4 8 vt_new
    with v in
        v @ text
        v @ "$ " vt_feed v @ text
        v @ "ls\r\nabcdefghijk\r\n$ " vt_feed v @ text
        v @ "x\r\n1\r\n2\r\n" vt_feed v @ text
        v @ "longlonglong" vt_feed v @ text
        v @ "longlonglong" vt_feed v @ text
        v @ scrolled
        "pending: " write_buf v @ vt_pending puts
        v @ "\e[?1049h\e[2;2Hfull" vt_feed v @ text
        v @ vt_free
    end
    # rows kept apart
    6 10 vt_new
    with v in
        v @ 1 vt_split_rows
        v @ "0123456789abcdefghijEND\r\nnext\r\n" vt_feed v @ text
        v @ 3 10 vt_resize v @ text
        v @ scrolled
        v @ vt_free
    end
    0
end
