# test_lev_space - spaces and tabs shown in lev (tools/lev/space.sl: :set
# list, :set listchars): the screen, and on a pseudo-terminal the looks.

import ./lev_screen.sl

const SPACES "a	b  
	x y	 
   
日本	z q

the long line goes on and on here  
"

# The editor run on the file (SPACES in it) with the keys; `out` is the screen.
[*, name:ptr, name_len:int, keys:ptr, keys_len:int, size:ptr | size_len:int] -> [*]
word lev-on
    let na nn ka kn sa sn in
        na nn SPACES write-scratch 2drop
        g_lev_tool "lev" _sup_tool dup strlen cmd_new 120000 cmd_timeout cmd_tied
        "--screen" cmd_arg sa sn cmd_arg "-u" cmd_arg "NONE" cmd_arg "--keys" cmd_arg ka kn cmd_arg na nn cmd_arg
        "L2_ROOT" root cmd_env "LEV_CLIPBOARD" "internal" cmd_env "XDG_STATE_HOME" "state" scratch-path cmd_env
        scratch cmd_cwd run ok
    end
end

# The screen's first n rows.
[* | n:int] -> [*, addr:ptr | len:int]
word rows
    out lines let n ls in
        64 strbuf_new n for i in ls i strlist_get strbuf_append 10 strbuf_append_char end strbuf_detach
    end
end

test "tabs, spaces at the end and no-break spaces; the columns stay"
    "a.txt" ":set list\r" "10x40" lev-on
    6 rows " 1 a→      b··
 2 →       x y→    ·
 3 ···
 4 日本→   z␣q
 5
 6 the long line goes on and on here··
" assert-str=
    "a.txt" ":set list\r$" "10x40" lev-on out "1:11" assert-contains
    "a.txt" "$" "10x40" lev-on out "1:11" assert-contains
end

test "listchars: other signs, the line's end, spaces before the text, a tab's last column"
    "a.txt" ":set list lcs=tab:<->,lead:.,space:_,trail:~,eol:$\r" "10x40" lev-on
    6 rows " 1 a<----->b~~$
 2 <------>x_y<--->~$
 3 ~~~$
 4 日本<-->z q$
 5 $
 6 the_long_line_goes_on_and_on_here~~$
" assert-str=
end

test "a line longer than the window: signs where it goes on, a tab cut at the edge"
    "a.txt" ":set list lcs=tab:<->,eol:$,extends:>,precedes:<\r" "8x23" lev-on
    out " 6 the long line goes >\n" assert-contains out " 1 a<----->b  $\n" assert-contains
    "a.txt" ":set list lcs=tab:<->,eol:$,extends:>,precedes:{\rG$" "8x20" lev-on
    out "6 {" assert-contains
end

test "off: nothing changes; not in the help or the bytes of a file"
    "a.txt" "" "10x40" lev-on out
    "a.txt" ":set list nolist\r" "10x40" lev-on out assert-str=
    "a.txt" ":set list!\r:set list?\r" "10x40" lev-on out "\nlist" assert-contains
    "a.txt" ":set list lcs=space:_\r:help\r" "10x60" lev-on out "_" assert-not-contains
    "a.txt" ":set list lcs=space:_\r:hex a.txt\r" "10x90" lev-on out "_" assert-not-contains
end

test ":set listchars takes a space as `\\ `, shows what it has, refuses what it does not know"
    "a.txt" ":set list lcs=tab:>\\ ,eol:$\r:set lcs\r" "10x60" lev-on
    out "listchars=tab:> ,eol:$" assert-contains out "1 a>      b  $\n" assert-contains
    "a.txt" ":set lcs=tab:>\\ \r:set lcs?\r" "10x60" lev-on out "listchars=tab:>\n" assert-contains
    # (nothing is left of the signs before)
    "a.txt" ":set lcs=space:_,lead:-,trail:+,eol:$\r:set lcs=tab:>\\ \r:set lcs?\r" "10x60" lev-on out "listchars=tab:>\n" assert-contains
    "a.txt" ":set lcs=tab:x\r" "10x60" lev-on out "listchars: NAME:SIGNS" assert-contains
    "a.txt" ":set lcs=foo:x\r" "10x60" lev-on out "listchars: NAME:SIGNS" assert-contains
    "a.txt" ":set lcs=trail:日\r" "10x60" lev-on out "listchars: NAME:SIGNS" assert-contains
    # (what was there stays)
    "a.txt" ":set list lcs=foo:x\r" "10x60" lev-on out "a→      b··" assert-contains
end

# The cell's foreground colour (0-255; -1: the terminal's own); -2 for a
# reversed cell.
[*, row:int | col:int] -> [* | color:int]
word fg-at
    let r c in
        g_lev_vt @ r c vt_cell vt_cell_attr let at in
            at VT_REVERSE band if -2 else at 511 band 1 - end
        end
    end
end

test "on a terminal: the signs are dim, reversed in a selection; a terminal's window has none"
    "a.txt" SPACES write-scratch 2drop
    "a.txt" 12 60 lev-start
    " 6 the long" wait-screen ":set list\r" keys "a→" wait-screen settle
    0 3 fg-at -1 assert= 0 4 fg-at 8 assert= 0 12 fg-at 8 assert=
    "V" keys "VISUAL LINE" wait-screen settle
    0 4 fg-at -2 assert= 0 12 fg-at -2 assert= 1 3 fg-at 8 assert=
    "\e:term printf 'q  \\\\tr'; sleep 100\r" keys "q  " wait-screen settle
    # (the file's window has them still: the tab on its first line and its second's two)
    "→" screen-count 4 assert=
    lev-quit
end
