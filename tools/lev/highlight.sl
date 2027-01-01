# tools/lev/highlight - the colours of L2's text (a part of tools/lev/main.sl).

# One of the language's words that shape code.
[*, addr:ptr | len:int] -> [* | bool]
word keyword?
    let a n in
        n 0 == n 13 > or if 0 ret end
        g_keywords @ 0 == if
            64 smap_new
            "word end if else elif while do for let defer arena-scope task-group task-group-ms and-if or-if in begin again ret break continue import const embed global struct field macro inline :asm try catch finally range q( ) priority extern cstruct test until repeat static-assert"
            split_ws
            let sl in
                sl strlist_len for j in j sl swap strlist_get 1 smap_set end
                sl strlist_free
            end
            g_keywords!
        end
        g_keywords @ a n smap_contains?
    end
end

# A word followed by the name it defines.
[*, addr:ptr | len:int] -> [* | bool]
word definer?
    let a n in
        a n is? ["word" | "macro" | "const" | "embed" | "global" | "struct" | "field" | "inline" |
            "sized_global"]
    end
end

[*, addr:ptr | len:int] -> [* | bool]
word number?
    let a n in
        n 0 == if 0 ret end
        a u8@ 39 == n 3 >= and if 1 ret end
        a n parse_int nip if 1 ret end
        a u8@ 45 == n 1 > and if a 1 + u8@ else a u8@ end
        is? [48..57]
    end
end

# Whether the word at byte at of the line is one of enum.sl's or template.sl's:
# (or html.sl's page, web/routes.sl's routes) enum, bits, variant or template starting the line (bits in the first column only: a program's own
# word may have the name), or a case starting it or on a variant's.
[*, line:ptr, line_len:int, at:int, addr:ptr | len:int] -> [* | bool]
word form-word?
    let l ln at a n in
        a n is? ["enum" | "variant" | "case" | "template" | "page" | "routes"] if
            l at trim nip 0 == if 1 ret end
            a n "case" streq l ln ltrim "variant " starts_with? and ret
        end
        a n "bits" streq at 0 == and
    end
end

# The bytes' class in g_hl.
[*, from:int, to:int | class:int] -> [*]
word hl-set
    let f t c in
        f t < if g_hl @ strbuf_data f + t f - c memset end
    end
end

# To the next space or tab.
[*, a:ptr, n:int | i:ptr] -> [*]
word skip-word
    let a n i in
        while i @ n < and-if a i @ + u8@ dup 32 != swap 9 != and end do i i @ 1 + ! end
    end
end

# The line has (a part of) an effect above a word: `[* ...`, or what goes on with one
# from the line before it.
[*, line:ptr | len:int] -> [* | bool]
word effect-line?
    ltrim
    let a n in
        n 2 < if 0 ret end
        a n "[*" starts_with? a n "-> [" starts_with? or a n "|| [" starts_with? or a n "R: [" starts_with? or if 1 ret end
        a u8@ ',' == a u8@ '|' == or a 1 + u8@ ' ' == and a n "=>" contains? not and
    end
end

# A page's text (html.sl) in the states of the lines: 2 its `page NAME(...)` goes
# on, 3 its text, with the column of `page` times 16 added.

# The column of a line's `page NAME(`, -1 when it has none.
[*, addr:ptr | len:int] -> [* | col:int]
word page-start
    let a n in
        a n ltrim let l:str in
            l.len 7 < or-if l "page" starts_with? not end or-if l.ptr 4 + u8@ is? [32 | 9] not end if -1 ret end
            l.ptr 5 + l.len 5 - ltrim let r:str in
                r '(' index_of_byte let k in
                    k 1 < if -1 ret end
                    r.ptr k rtrim let name:str in
                        name.len 0 == or-if name ' ' index_of_byte 0 >= end if -1 ret end
                    end
                end
            end
            n l.len -
        end
    end
end

# The state after a line outside of strings that starts a page or is in one,
# -1 for any other line (a page's `end` too).
[*, addr:ptr, len:int | state:int] -> [* | state:int]
word page-state
    let a n st in
        st 4 shr let col in
            st 15 band 3 == if
                col 3 + n <= and-if a col + 3 "end" streq a col trim nip 0 == and end and-if
                    col 3 + n == or-if a col 3 + + u8@ is? [32 | 9 | '#'] end
                end if -1 else st end ret
            end
            st 15 band 2 != if a n page-start col! end
            col 0 < if -1 ret end
            # (its values may go on over lines: up to the last ))
            a n '#' index_of_byte let c in c 0 >= if c n! end end
            col 16 * a n rtrim ")" ends_with? if 3 else 2 end +
        end
    end
end

# Classes a line of a page's text: the elements, strings in them, and the L2 code
# in { }.
[*, addr:ptr | len:int] -> [*]
word hl-page-line
    0 0 0 let a n i tag code in
        while i n < do
            i a i + u8@ let t c in
                1 i+!
                c 34 == code tag or and if
                    a n &i skip-string drop 1 i+!
                    t i n min HL_STRING hl-set
                elif code if
                    c '}' == if t i HL_NAME hl-set 0 code!
                    elif c is? [32 | 9] not if
                        while i n < and-if a i + u8@ is? [32 | 9 | '}' | 34] not end do 1 i+! end
                        a t + i t - let ta tn in
                            ta tn keyword? if t i HL_KEYWORD hl-set elif ta tn number? if t i HL_NUMBER hl-set end
                        end
                    end
                elif c '{' == i n < and-if a i + u8@ is? [32 | 9 | '{' | '}'] not end and if
                    # (a comment is one up to its })
                    a i + u8@ '#' == if
                        while i n < and-if a i + u8@ '}' != end do 1 i+! end
                        1 i+! t i n min HL_COMMENT hl-set
                    else t i HL_NAME hl-set 1 code! end
                elif tag if
                    c '>' == if t i HL_KEYWORD hl-set 0 tag! end
                elif c '<' == i n < and-if a i + u8@ dup is_alpha? swap is? ['/' | '!'] or end and if
                    while i n < and-if a i + u8@ is? [32 | 9 | '>' | '{'] not end do 1 i+! end
                    t i HL_KEYWORD hl-set 1 tag!
                end
            end
        end
    end
end

# Classes the line's bytes into g_hl (its length set): the state is 1
# when the line starts inside a string, above 1 in a page's text (page-state), and the result
# the state the next line starts in.
[*, addr:ptr, len:int | state:any] -> [* | state:int]
word hl-line
    let a n st in
        g_hl @ strbuf_reset n 0 strbuf_pad_to drop
        st 1 != if
            a n st page-state let next in
                next 0 >= if
                    st 15 band 3 == if a n hl-page-line else a n 0 hl-code-line drop end
                    next ret
                end
            end
            0 st!
        end
        a n st hl-code-line
    end
end

# The same for a line that is L2 code.
[*, addr:ptr, len:int | state:any] -> [* | state:int]
word hl-code-line
    0 0 let a n st i prev in
        st if
            begin
                i n >= if 0 n HL_STRING hl-set 1 ret end
                a i + u8@ 92 == if 2 i+! continue end
                a i + u8@ 34 == if break end
                1 i+!
            again
            1 i+!
            0 i HL_STRING hl-set
        elif a n effect-line? if
            # (to its comment)
            while i n < and-if a i + u8@ '#' != end do 1 i+! end
            0 i HL_EFFECT hl-set
        end
        begin
            while i n < and-if a i + u8@ is? [32 | 9] end do 1 i+! end
            i n >= if break end
            i
            let t in
                a t + u8@ 35 == if
                    t 0 == n 2 > and and-if a n " [" contains? end
                    if HL_EFFECT else HL_COMMENT end
                    t n rot hl-set
                    0 ret
                end
                a t + u8@ 34 == if
                    1 i+!
                    begin
                        i n >= if t n HL_STRING hl-set 1 ret end
                        a i + u8@ 92 == if 2 i+! continue end
                        a i + u8@ 34 == if break end
                        1 i+!
                    again
                    1 i+!
                    t i n min HL_STRING hl-set
                    0 prev!
                    continue
                end
                a n &i skip-word
                a t + i t -
                let ta tn in
                    prev if t i HL_NAME hl-set 0 prev! continue end
                    ta tn definer? if t i HL_KEYWORD hl-set 1 prev! continue end
                    a n t ta tn form-word? if t i HL_KEYWORD hl-set 1 prev! continue end
                    ta tn keyword? if t i HL_KEYWORD hl-set continue end
                    ta tn number? if t i HL_NUMBER hl-set end
                end
            end
        again
        0
    end
end

# To the closing " (a \ takes the character after it along); whether there is
# none.
[*, a:ptr, n:int | i:ptr] -> [* | bool]
word skip-string
    let a n i in
        while i @ n < and-if a i @ + u8@ 34 != end do
            a i @ + u8@ 92 == if i i @ 2 + ! else i i @ 1 + ! end
        end
        i @ n >=
    end
end

# The state the next line starts in, as hl-line gives it, without classing
# the bytes (a string open at the line's end: 1).
[*, addr:ptr, len:int | state:any] -> [* | state:int]
word hl-next-state
    0
    let a n st i in
        st 1 != if
            a n st page-state let next in next 0 >= if next ret end end
            0 st!
        end
        st if
            a n &i skip-string if 1 ret end
            1 i+!
        end
        while i n < do
            a i + u8@
            let c in
                c is? [32 | 9] if
                    1 i+!
                else
                    c 35 == if 0 ret end
                    c 34 == if
                        1 i+!
                        a n &i skip-string if 1 ret end
                        1 i+!
                    else
                        a n &i skip-word
                    end
                end
            end
        end
        0
    end
end

[* | class:int] -> [* | attr:int]
word hl-attr
    let c in
        c HL_COMMENT == if TUI_BRIGHT TUI_BLACK + tui_color ret end
        c HL_STRING == if TUI_GREEN tui_color ret end
        c HL_NUMBER == if TUI_MAGENTA tui_color ret end
        c HL_KEYWORD == if TUI_YELLOW tui_color ret end
        c HL_NAME == if TUI_BLUE TUI_BRIGHT + tui_color TUI_BOLD bor ret end
        c HL_EFFECT == if TUI_CYAN tui_color ret end
        c HL_MACRO == if TUI_MAGENTA TUI_BRIGHT + tui_color ret end
        c HL_CT == if TUI_RED TUI_BRIGHT + tui_color ret end
        c HL_ASM == if TUI_GREEN TUI_BRIGHT + tui_color ret end
        c HL_LOCAL == if TUI_CYAN TUI_BRIGHT + tui_color TUI_ITALIC bor ret end
        c HL_HERE == if TUI_REVERSE ret end
        0
    end
end

[* | buf:Buf] -> [* | bool]
word l2-file? dup large? if drop 0 ret end Buf.tb@ tb_path ".sl" ends_with? end

# A change at pos: what the highlighting knows after its line is forgotten
# (at the next draw).
[*, buf:Buf | pos:int] -> [*]
word hl-touch
    let b:Buf p in
        b.hl_dirty@ dup 0 == swap p 1 + > or if b p 1 + Buf.hl_dirty! end
    end
end

# The states known for lines after the first change forgotten.
[* | buf:Buf] -> [*]
word hl-sync
    let b:Buf in
        b.hl_dirty@ 0 == if ret end
        b.tb@ dup b.hl_dirty@ 1 - over tb_len min tb_line_of
        let tb c in
            b.hl_marks@ dup if
                while dup da_len 1 > and-if dup da_len 1 - 256 * c > end do da_pop drop end
                b swap Buf.hl_marks!
            else
                drop
            end
            b.hl_line@ c > if -1 b.hl_line! end
        end
        0 b.hl_dirty!
    end
end

# Whether the line starts inside a string: from the nearest line before it
# whose state is known (the line asked for last, every 256th line), the
# lines between highlighted.
[* | line:int] -> [* | state:any]
word hl-state-at
    cbuf
    let l b:Buf in
        b hl-sync
        b.hl_marks@ 0 == if b 16 da_new 0 da_push Buf.hl_marks! end
        b.hl_marks@ dup da_len 1 - l 256 / min
        let ms k in
            k 256 * ms k da_get
        end
        let from st in
            b.hl_line@ from > b.hl_line@ l <= and if
                b.hl_line@ from! b.hl_state@ st!
            end
            from
            while dup l < do
                let i in
                    i ltext
                    let a n in a n st hl-next-state st! a n str_free end
                    i 1 +
                    dup 256 % 0 == over 256 / b.hl_marks@ da_len == and if
                        b.hl_marks@ st da_push b swap Buf.hl_marks!
                    end
                end
            end
            drop
            l b.hl_line! b st Buf.hl_state!
            st
        end
    end
end
