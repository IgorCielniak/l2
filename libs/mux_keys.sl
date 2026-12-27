# mux_keys - the keys a terminal sends, their names as tmux writes them, and
# the bytes a program expects for them (`l2 mux`, libs/mux.sl)
#
#   "\e[1;5C" 0 mux_token                 # 6: so many bytes are one key
#   "\e[1;5C" mux_key_decode              # TUI_KEY_RIGHT TUI_MOD_CTRL bor
#   "C-Right" mux_key_parse               # the same
#   ... mux_key_name                      # "C-Right"
#   sb v key mux_append_key               # as the program on screen v reads it
#
# Keys are tui.sl's codes.  A few that it takes for others are told apart
# here, since people bind them: C-h (8) from BSpace, C-j (10) from Enter, and
# C-Space, which sends a 0.

import stdlib.sl
import short_circuit.sl
import str.sl
import strbuf.sl
import ./tui.sl
import ./vt.sl

const MUX_KEY_NUL 67108928      # C-Space, C-@: '@' and TUI_MOD_CTRL
const MUX_TOKEN_MAX 4096        # an answer longer than this is cut

#__mux_string_end [* | s:str] -> [* | n:int]
# Bytes of an OSC, DCS, ... up to its end (BEL or ESC \), 0 without one.
word __mux_string_end
    let s:str in
        2 let i in
            while i s.len < do
                s.ptr i + u8@ let b in
                    b 7 == if i 1 + ret end
                    b 27 == if
                        i 1 + s.len >= if 0 ret end
                        s.ptr i + 1 + u8@ '\\' == if i 2 + else i end ret
                    end
                end
                i 1 + i!
            end
        end
        s.len MUX_TOKEN_MAX > if s.len else 0 end
    end
end

#mux_token [*, s:str | end:flag] -> [* | n:int]
# How many of the bytes are the first key, mouse report or answer of the
# terminal; 0 when the rest of it is still to come (end: nothing is).
word mux_token
    let s:str end_ in
        s.len 0 == if 0 ret end
        s.ptr u8@ let b in
            b 27 != if
                b 0xc0 < if 1 ret end
                b 0xe0 < if 2 elif b 0xf0 < if 3 else 4 end let n in
                    n for i in
                        i s.len >= if end_ if s.len else 0 end ret end
                        i 0 > if s.ptr i + u8@ 0xc0 band 0x80 != if i ret end end
                    end
                    n
                end
                ret
            end
        end
        s.len 1 == if end_ ret end
        s.ptr 1 + u8@ let b in
            b '[' == if
                2 let i in
                    while i s.len < do
                        s.ptr i + u8@ let c_ in
                            c_ 0x40 >= if i 1 + ret end
                            c_ 0x20 < if i ret end
                        end
                        i 1 + i!
                    end
                end
                end_ s.len 256 > or if s.len else 0 end ret
            end
            b 'O' == if s.len 3 >= if 3 else end_ if 2 else 0 end end ret end
            b ']' == b 'P' == or b '_' == or if
                s __mux_string_end let n in n if n else end_ if s.len else 0 end end end ret
            end
            b 27 == if 1 ret end
            # ESC and a key: with Alt
            s.ptr 1 + s.len 1 - end_ mux_token let n in n if n 1 + else 0 end end
        end
    end
end

#mux_key_decode [* | s:str] -> [* | key:int]
# The key a token is, 0 for one that is none.
word mux_key_decode
    let s:str in
        s.len 1 == if
            s.ptr u8@ let b in
                b 0 == if MUX_KEY_NUL ret end
                b 8 == b 10 == or if b ret end
            end
        end
        s.len 2 == if
            s.ptr u8@ 27 == if
                s.ptr 1 + u8@ let b in
                    b 0 == if MUX_KEY_NUL TUI_MOD_ALT bor ret end
                    b 8 == b 10 == or if b TUI_MOD_ALT bor ret end
                    b '[' == b 'O' == or b ']' == or if b TUI_MOD_ALT bor ret end
                end
            end
        end
        s tui_key_decode drop
    end
end

# The names, each before its key.
# What the mouse does, as keys are named: MouseDown1Pane, WheelUpStatus, ...
# (its kind times 3, and where it is, on top of this).
const MUX_KEY_MOUSE 1179648
const MUX_MOUSE_UP 3            # MouseUp1; MouseDown1 is 0
const MUX_MOUSE_WHEEL 6
const MUX_ON_PANE 0
const MUX_ON_STATUS 1
const MUX_ON_BORDER 2

const __MUX_KEY_NAMES "Up Down Left Right Home End PPage PageUp PgUp NPage PageDown PgDn IC Insert DC Delete BTab Enter Tab Escape Esc BSpace Space F1 F2 F3 F4 F5 F6 F7 F8 F9 F10 F11 F12 MouseDown1Pane MouseDown1Status MouseDown1Border MouseDown2Pane MouseDown2Status MouseDown2Border MouseDown3Pane MouseDown3Status MouseDown3Border MouseUp1Pane MouseUp1Status MouseUp1Border MouseUp2Pane MouseUp2Status MouseUp2Border MouseUp3Pane MouseUp3Status MouseUp3Border WheelUpPane WheelUpStatus WheelUpBorder WheelDownPane WheelDownStatus WheelDownBorder"

#__mux_key_code [* | i:int] -> [* | key:int]
word __mux_key_code
    let i in
        i 35 >= if i 35 - MUX_KEY_MOUSE + ret end
        i 23 >= if i 23 - TUI_KEY_F1 + ret end
        i match
            [0] => TUI_KEY_UP
            [1] => TUI_KEY_DOWN
            [2] => TUI_KEY_LEFT
            [3] => TUI_KEY_RIGHT
            [4] => TUI_KEY_HOME
            [5] => TUI_KEY_END
            [6..8] => TUI_KEY_PGUP
            [9..11] => TUI_KEY_PGDN
            [12 | 13] => TUI_KEY_INSERT
            [14 | 15] => TUI_KEY_DELETE
            [16] => TUI_KEY_BACKTAB
            [17] => TUI_KEY_ENTER
            [18] => TUI_KEY_TAB
            [19 | 20] => TUI_KEY_ESC
            [21] => TUI_KEY_BACKSPACE
            [_] => 32
        end
    end
end

#mux_key_parse [* | name:str] -> [* | key:int]
# The key of a name: `x`, `C-b`, `M-Left`, `C-M-S-F5`, `^A`; 0 for none.
word mux_key_parse
    let name:str in
        0 let mods in
            while name.len 2 > and-if name.ptr 1 + u8@ '-' == end do
                name.ptr u8@ let m in
                    m 'C' == m 'c' == or if TUI_MOD_CTRL
                    elif m 'M' == m 'm' == or if TUI_MOD_ALT
                    elif m 'S' == m 's' == or if TUI_MOD_SHIFT
                    else 0 ret end
                    mods bor mods!
                end
                name.ptr 2 + name.len 2 - name!
            end
            name.len 2 == and-if name.ptr u8@ '^' == end if TUI_MOD_CTRL mods bor mods! name.ptr 1 + 1 name! end
            0 let key in
                name.len 0 == if 0 ret end
                name utf8_decode let cp used in used name.len == cp 0xfffd != and if cp key! end end
                key 0 == if
                    0 0 let i at in
                        __MUX_KEY_NAMES let all:str in
                            while at all.len < do
                                at let from in
                                    while at all.len < and-if all.ptr at + u8@ ' ' != end do at 1 + at! end
                                    all.ptr from + at from - name streq_ci if i __mux_key_code key! end
                                end
                                at 1 + at! i 1 + i!
                            end
                        end
                    end
                end
                key 0 == if 0 ret end
                # Ctrl and Shift are in the code of a character itself
                key 0x110000 < if
                    mods TUI_MOD_SHIFT band if
                        key 128 < if key char_upper key! end
                        key TUI_KEY_TAB == if TUI_KEY_BACKTAB key! end
                        mods TUI_MOD_SHIFT bxor mods!
                    end
                    mods TUI_MOD_CTRL band key 128 < and if
                        key char_upper let c_ in
                            c_ '@' == c_ ' ' == or if '@' key!
                            elif c_ '@' > c_ '_' <= and if c_ 64 - key! mods TUI_MOD_CTRL bxor mods!
                            elif c_ '?' == if 127 key! mods TUI_MOD_CTRL bxor mods! end
                        end
                    end
                end
                key mods bor
            end
        end
    end
end

#mux_key_name [* | key:int] -> [* | s:str]
# Its name (a new string).
word mux_key_name
    let key in
        32 strbuf_new key 0x1ffffff band 0xffffff band let sb base in
            key TUI_MOD_CTRL band if sb "C-" strbuf_append sb! end
            key TUI_MOD_ALT band if sb "M-" strbuf_append sb! end
            key TUI_MOD_SHIFT band if sb "S-" strbuf_append sb! end
            key MUX_KEY_NUL TUI_MOD_ALT bor band MUX_KEY_NUL == if sb "Space" strbuf_append strbuf_detach ret end
            0 0 let i at in
                __MUX_KEY_NAMES let all:str in
                    while at all.len < do
                        at let from in
                            while at all.len < and-if all.ptr at + u8@ ' ' != end do at 1 + at! end
                            i __mux_key_code base == if sb all.ptr from + at from - strbuf_append strbuf_detach ret end
                        end
                        at 1 + at! i 1 + i!
                    end
                end
            end
            base 32 < if
                # (tmux says C-M-a)
                sb strbuf_reset "C-" strbuf_append key TUI_MOD_ALT band if "M-" strbuf_append end key TUI_MOD_SHIFT band if "S-" strbuf_append end base 64 + char_lower strbuf_append_char strbuf_detach
            else
                sb base strbuf_append_utf8 strbuf_detach
            end
        end
    end
end

#__mux_letter [*, sb:ptr, v:VT, mods:int | letter:int] -> [* | sb:ptr]
# ESC [ A and its kind: with the modifiers, or in the cursor keys' mode.
word __mux_letter
    let sb v:VT mods letter in
        mods 1 > if
            sb "\e[1;" strbuf_append mods strbuf_append_int letter strbuf_append_char
        else
            sb v and-if v vt_app_cursor? end if "\eO" else "\e[" end strbuf_append letter strbuf_append_char
        end
    end
end

#__mux_tilde [*, sb:ptr, mods:int | n:int] -> [* | sb:ptr]
word __mux_tilde
    let sb mods n in
        sb "\e[" strbuf_append n strbuf_append_int
        mods 1 > if ';' strbuf_append_char mods strbuf_append_int end
        '~' strbuf_append_char
    end
end

#mux_append_key [*, sb:ptr, v:VT | key:int] -> [* | sb:ptr]
# The bytes xterm sends for the key in the modes of the screen (0: none set).
word mux_append_key
    let sb v:VT key in
        key 0xffffff band
        key TUI_MOD_SHIFT band if 1 else 0 end key TUI_MOD_ALT band if 2 else 0 end + key TUI_MOD_CTRL band if 4 else 0 end + 1 +
        let base mods in
            base 0x110000 < if
                key TUI_MOD_ALT band if sb 27 strbuf_append_char sb! end
                key TUI_MOD_CTRL band if
                    base char_upper let c_ in c_ '@' >= c_ '_' <= and if c_ 64 - base! end end
                end
                sb base strbuf_append_utf8 ret
            end
            base match
                [TUI_KEY_UP] => sb v mods 'A' __mux_letter
                [TUI_KEY_DOWN] => sb v mods 'B' __mux_letter
                [TUI_KEY_RIGHT] => sb v mods 'C' __mux_letter
                [TUI_KEY_LEFT] => sb v mods 'D' __mux_letter
                [TUI_KEY_HOME] => sb v mods 'H' __mux_letter
                [TUI_KEY_END] => sb v mods 'F' __mux_letter
                [TUI_KEY_INSERT] => sb mods 2 __mux_tilde
                [TUI_KEY_DELETE] => sb mods 3 __mux_tilde
                [TUI_KEY_PGUP] => sb mods 5 __mux_tilde
                [TUI_KEY_PGDN] => sb mods 6 __mux_tilde
                [TUI_KEY_BACKTAB] => sb "\e[Z" strbuf_append
                [_] =>
                    base TUI_KEY_F1 >= base TUI_KEY_F12 <= and if
                        base TUI_KEY_F1 - let f in
                            f 4 < if
                                mods 1 > if sb "\e[1;" strbuf_append mods strbuf_append_int else sb "\eO" strbuf_append end
                                'P' f + strbuf_append_char
                            else
                                # (15, 17 to 21, 23, 24)
                                sb mods f 11 + f 4 > if 1 + end f 9 > if 1 + end __mux_tilde
                            end
                        end
                    else sb end
            end
        end
    end
end
