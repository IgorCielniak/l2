# tools/lev/space - spaces and tabs shown (a part of tools/lev/main.sl): :set list, and
# what stands for them, :set listchars (vim's options).
#
# Each sign takes the place of what it stands for, as wide as that, so the
# columns are the same with it and without.  The signs are dim; on a
# selected or found piece of text they have its colours.

import stdlib.sl
import lang/short_circuit.sl
import lang/is.sl

global g_list                   # :set list

# The signs (characters, 0: not shown), in g_ws's cells.
const WS_TAB 0                  # a tab's first column,
const WS_TAB2 1                 # the columns after it,
const WS_TAB3 2                 # its last one (0: as those before)
const WS_SPACE 3                # a space,
const WS_LEAD 4                 # one before the line's text (0: as WS_SPACE),
const WS_TRAIL 5                # one after it (0: as WS_SPACE)
const WS_NBSP 6                 # a space that does not break
const WS_EOL 7                  # the line's end
const WS_EXT 8                  # the window's last column where the line goes on,
const WS_PREC 9                 # the first one where it began before
const WS_COUNT 10

global g_ws                     # WS_COUNT cells
global g_ws_lead                # of the line being drawn: where its text starts
global g_ws_trail               # and where the spaces after it start

const WS_DEFAULT "tab:→ ,trail:·,nbsp:␣"

# The cell of a part of listchars, -1 for none.
[*, name:ptr | name_len:int] -> [* | i:int]
word ws-key
    let a n in
        a n "tab" streq if WS_TAB ret end
        a n "space" streq if WS_SPACE ret end
        a n "lead" streq if WS_LEAD ret end
        a n "trail" streq if WS_TRAIL ret end
        a n "nbsp" streq if WS_NBSP ret end
        a n "eol" streq if WS_EOL ret end
        a n "extends" streq if WS_EXT ret end
        a n "precedes" streq if WS_PREC ret end
        -1
    end
end

# listchars' text read into g_ws (as it was when it is wrong): NAME:SIGNS
# with commas between, a sign one character of one column, tab's two or
# three.  A comma can be a sign.
[*, addr:ptr | len:int] -> [* | ok:bool]
word ws-read
    WS_COUNT cells halloc 0 let a n t i in
        t 0 WS_COUNT cells memset
        while i n < do
            a i + n i - 58 index_of_byte let c in
                c 0 < if t hfree 0 ret end
                a i + c ws-key 0 i c + 1 + let k count j in
                    k 0 < if t hfree 0 ret end
                    while j n < do
                        # (a comma after the signs ends them)
                        a j + u8@ 44 == count 0 > and if break end
                        a j + n j - utf8_decode let cp size in
                            a j + size tui_width 1 != count k WS_TAB == if 3 else 1 end >= or if t hfree 0 ret end
                            t k count + cells + cp !
                            1 count+! size j+!
                        end
                    end
                    count k WS_TAB == if 2 else 1 end < if t hfree 0 ret end
                    j 1 + i!
                end
            end
        end
        g_ws @ t WS_COUNT cells memcpy 2drop
        t hfree 1
    end
end

# The signs lev starts with.
[*] -> [*]
word ws-default
    WS_COUNT cells halloc g_ws! 0 g_list!
    WS_DEFAULT ws-read drop
end

# :set listchars=TEXT.
[*, addr:ptr | len:int] -> [*]
word ws-set
    let a n in
        a n ws-read not if
            "listchars: NAME:SIGNS, with commas between (tab:→\\ ,trail:·,nbsp:␣,space:·,lead:·,eol:$,extends:>,precedes:<)" say-err
        end
    end
end

# A cell's sign appended, when it has one.
[*, sb:ptr | i:int] -> [* | sb:ptr]
word ws-sign
    g_ws @ swap cells + @ let sb cp in
        cp if 8 halloc let b in sb b b cp utf8_encode strbuf_append drop b hfree end end
        sb
    end
end

# The signs as :set listchars= takes them.
[* | sb:ptr] -> [* | sb:ptr]
word ws-shown
    1 let sb first in
        "tab space lead trail nbsp eol extends precedes" split_ws let names in
            names strlist_len for i in
                names i strlist_get let a n in
                    a n ws-key let k in
                        g_ws @ k cells + @ if
                            first if 0 first! else sb 44 strbuf_append_char drop end
                            sb a n strbuf_append 58 strbuf_append_char k ws-sign
                            k WS_TAB == if WS_TAB2 ws-sign WS_TAB3 ws-sign end
                            drop
                        end
                    end
                end
            end
            names strlist_free
        end
        sb
    end
end

# Whether spaces and tabs are shown in the buffer: with :set list, in one
# with a text to edit (not a terminal's, the help, a list, :hex's bytes).
[* | buf:Buf] -> [* | bool]
word ws-here?
    g_list @ 0 == if drop 0 ret end
    let b in b term? b help? or b dir? or b qf? or b dbg-panel? or b hex? or b le? or not end
end

# The line's text looked at before it is drawn.
[*, addr:ptr | len:int] -> [*]
word ws-line
    0 let a n i in
        while i n < and-if a i + u8@ is? [32 | 9] end do 1 i+! end
        i g_ws_lead!
        while n i > and-if a n + 1 - u8@ is? [32 | 9] end do -1 n+! end
        # (a line of nothing else has them all after its text)
        i n == if 0 else n end g_ws_trail!
    end
end

# A sign's look where the text would have attr: dim, but with a
# background (a match, a cursor) or reversed (selected) as that is.
[* | attr:int] -> [* | attr:int]
word ws-attr
    dup 511 17 shl TUI_REVERSE bor band if ret end
    TUI_BOLD bnot band TUI_BRIGHT TUI_BLACK + tui_fg
end

# The sign for the space at off, 0 for none (or for what is no space).
[*, a:ptr, n:int | off:int] -> [* | cp:any]
word ws-char
    let a n p in
        a p + u8@ let c in
            c 32 == if
                p g_ws_trail @ >= if WS_TRAIL elif p g_ws_lead @ < if WS_LEAD else WS_SPACE end
                g_ws @ swap cells + @ dup if ret end drop
                g_ws @ WS_SPACE cells + @ ret
            end
            # (U+00A0 and U+202F)
            c 194 == p 1 + n < and if a p + 1 + u8@ 160 == if g_ws @ WS_NBSP cells + @ ret end end
            c 226 == p 2 + n < and if a p + 1 + u8@ 128 == a p + 2 + u8@ 175 == and if g_ws @ WS_NBSP cells + @ ret end end
            0
        end
    end
end

# A tab's signs from the column x on, those in the columns from to (not
# included).
[*, row:int, x:int, width:int, from:int, to:int | attr:int] -> [*]
word ws-tab
    let r x w x0 xe at in
        g_ws @ WS_TAB cells + @ let c1 in
            w for i in
                x i + x0 >= x i + xe < and if
                    g_scr @ r x i +
                    c1 0 == if 32
                    elif i w 1 - == g_ws @ WS_TAB3 cells + @ and if g_ws @ WS_TAB3 cells + @
                    elif i 0 == if c1
                    else g_ws @ WS_TAB2 cells + @ end
                    at tui_set
                end
            end
        end
    end
end

# After the line is drawn (its end is at the column x): the sign for its
# end, and those for what the window does not show of it; the columns the
# first took.
[*, row:int, int, xe:int, x:int, left:int | attr:int] -> [* | columns:bool]
word ws-ends
    let r x0 xe x left at in
        x x0 >= x xe < and if g_ws @ WS_EOL cells + @ else 0 end
        dup if g_scr @ r x 3 pick at tui_set end 0 !=
        TUI_BRIGHT TUI_BLACK + tui_color let dim in
            x xe > if g_ws @ WS_EXT cells + @ let cp in cp if g_scr @ r xe 1 - cp dim tui_set end end end
            left 0 > x left + x0 > and if g_ws @ WS_PREC cells + @ let cp in cp if g_scr @ r x0 cp dim tui_set end end end
        end
    end
end
