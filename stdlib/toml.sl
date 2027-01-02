# toml - reads TOML 1.1, the format of configuration files, into json.sl's tree
#
#   "title = \"demo\"\n[server]\nports = [80, 443]\n" toml_parse let doc in
#       doc 0 == if toml_error eputs 1 exit end
#       doc "title" json_get json_str puts                                  # demo
#       doc "server" json_get "ports" json_get 1 json_at json_int puti cr   # 443
#       doc json_free
#   end
#
# A table is a JSON_OBJECT, an array (also one of tables, `[[name]]`) a JSON_ARRAY, a text a
# JSON_STRING, an integer a JSON_INT, true and false a JSON_BOOL, and a number with a point or an
# exponent a JSON_NUMBER (json_float gives it; `inf` and `nan` too, which json_emit would write
# as no JSON reader takes them).  So all of json.sl's words read, change and write the tree.
#
# A date, a time or both are a JSON_STRING for which toml_date? is 1, always written like
# 2027-01-31T08:30:00.25+01:00: a T between them, a Z for +00:00 when the file had one, and
# the seconds even when the file left them out.  Days and times that do not exist are errors.
#
# What TOML does not allow is an error, the first one ends the reading: a key given twice, a table
# defined twice, an integer that does not fit in 64 bits, bytes that are no UTF-8.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import json.sl
import lang/is.sl
import lang/short_circuit.sl

# How a table came to be: what may still be added to it, in its node's type cell from bit 12 on.
# None of these: written in braces or brackets, which is all of it.
const __TOML_PASSED 1       # by a header below it: a header of its own may come
const __TOML_HEADER 2       # by its own header
const __TOML_DOTTED 3       # by a key with dots
const __TOML_TABLES 4       # an array of tables, which takes more of them

struct __Toml
    field text ptr
    field len int
    field at int
    field why ptr               # what is wrong, 0 so far
    field why_len int
    field depth int             # arrays and braces open
    field room ptr              # a strbuf that numbers and dates are put together in
    field made ptr              # List(int): the strbufs of texts that stand otherwise in the file
end

# What is wrong, at the place reached; the first one counts.
[*, p:ptr | why:str] -> [* | no:any]
word __toml_fail
    let p:__Toml why:str in
        p.why@ 0 == if why.ptr p.why! why.len p.why_len! end
        0
    end
end
noinline

# The byte n after the place reached, -1 past the end.
[*, p:ptr | n:int] -> [* | byte:int]
inline word __toml_at
    let p:__Toml n in
        p.at@ n + let at in at p.len@ < if p.text@ at + u8@ else -1 end end
    end
end

[*, p:ptr | n:int] -> [*]
inline word __toml_skip let p:__Toml n in p.at@ n + p.at! end end

# What is left of the text from the place reached on.
[* | p:ptr] -> [* | s:str]
inline word __toml_rest let p:__Toml in p.text@ p.at@ + p.len@ p.at@ - end end

# How many of the bytes come before the first that is neither a letter, a digit from `low`'s
# bits, nor a _: low has a bit for each byte below 64 that counts.
[*, addr:ptr:rsi, len:int:rcx | low:int:rdx] -> [* | n:int:rax]
:asm __toml_run {
    xor eax, eax
    mov r8, 0x07fffffe87fffffe     ; the bits of A to Z, _ and a to z, less 64
.next:
    cmp rax, rcx
    jge .done
    movzx edi, byte [rsi + rax]
    cmp edi, 64
    jb .low
    test edi, 128
    jnz .done
    bt r8, rdi
    jnc .done
    inc rax
    jmp .next
.low:
    bt rdx, rdi
    jnc .done
    inc rax
    jmp .next
.done:
}
;

# How many of the bytes are ASCII's other than control characters, or tabs or newlines: a part
# of these, up to the first other one or close to it.
[*, addr:ptr:rsi | len:int:rcx] -> [* | n:int:rax]
:asm __toml_ascii_run {
    xor eax, eax
    mov edx, 0x1f1f1f1f
    movd xmm1, edx
    pshufd xmm1, xmm1, 0
    mov edx, 0x0a0a0a0a
    movd xmm2, edx
    pshufd xmm2, xmm2, 0
    mov edx, 0x7f7f7f7f
    movd xmm3, edx
    pshufd xmm3, xmm3, 0
    sub rcx, 16
.block:
    cmp rax, rcx
    jg .done
    movdqu xmm0, [rsi + rax]
    movdqa xmm4, xmm0
    pcmpeqb xmm4, xmm3
    movdqa xmm5, xmm0
    pcmpeqb xmm5, xmm2
    pcmpgtb xmm0, xmm1             ; (bytes from 128 on are below 0)
    por xmm0, xmm5
    pandn xmm4, xmm0
    pmovmskb edx, xmm4
    xor edx, 0xffff
    jnz .found
    add rax, 16
    jmp .block
.found:
    bsf edx, edx
    add rax, rdx
.done:
}
;

# The line ends here: how many bytes its end has (0: no end).
[* | p:ptr] -> [* | n:int]
word __toml_line_end
    let p in
        p 0 __toml_at 10 == if 1 ret end
        p 0 __toml_at 13 == p 1 __toml_at 10 == and if 2 else 0 end
    end
end

[* | p:ptr] -> [*]
word __toml_blanks
    let p in while p 0 __toml_at is? [' ' | '\t'] do p 1 __toml_skip end end
end

# Past blanks, line ends and comments.
[* | p:ptr] -> [*]
word __toml_space
    let p in
        begin
            p __toml_blanks
            p __toml_comment
            p __toml_line_end dup 0 == if drop ret end
            p swap __toml_skip
        again
    end
end

[* | p:ptr] -> [*]
word __toml_comment
    let p in
        p 0 __toml_at '#' != if ret end
        p __toml_rest let s:str in
            s 10 index_of_byte let n in
                n 0 < if s.len n! elif s.ptr n + 1 - u8@ 13 == if -1 n+! end
                p n __toml_skip
            end
        end
    end
end

# The bytes are UTF-8 with no control characters but tabs and line ends.
[* | p:ptr] -> [* | ok:bool]
word __toml_bytes_ok?
    let p:__Toml in
        begin
            p p __toml_rest __toml_ascii_run __toml_skip
            p.at@ p.len@ >= if break end
            p 0 __toml_at let b in
                b 128 < if
                    b 32 < b 127 == or if
                        b 9 == if else
                            p __toml_line_end 0 == if p "a control character" __toml_fail ret end
                        end
                    end
                    p 1 __toml_skip
                else
                    p.text@ p.at@ + p.len@ p.at@ - utf8_decode let n in
                        drop n 1 == if p "no UTF-8" __toml_fail ret end
                        p n __toml_skip
                    end
                end
            end
        again
        0 p.at!
        1
    end
end

# ---------------------------------------------------------------------------
#  Texts and keys
# ---------------------------------------------------------------------------

# The value of n hex digits from `from` after the place reached, -1 when they are none.
[*, p:ptr, from:int | n:int] -> [* | value:int]
word __toml_hex
    0 let p from n value in
        n for i in
            p from i + __toml_at hex_digit_value dup 0 < if ret end
            value 4 shl + value!
        end
        value
    end
end

# The character that the backslash here stands for, appended; past it.
[*, p:ptr | sb:ptr] -> [* | ok:bool]
word __toml_escape
    let p sb in
        p 1 __toml_at let c in
            c match
                ['b'] => 8
                ['t'] => 9
                ['n'] => 10
                ['f'] => 12
                ['r'] => 13
                ['e'] => 27
                ['"'] => '"'
                ['\\'] => '\\'
                [_] => -1
            end
            dup 0 >= if sb swap strbuf_append_char drop p 2 __toml_skip 1 ret end
            drop
            c match ['x'] => 2 ['u'] => 4 ['U'] => 8 [_] => 0 end
            let n in
                n 0 == if p "a backslash with no such letter after it" __toml_fail ret end
                p 2 n __toml_hex let u in
                    u 0 < if p "a backslash with too few hex digits after it" __toml_fail ret end
                    u 0x10ffff > u 0xd800 >= u 0xdfff <= and or if p "no character has this number" __toml_fail ret end
                    sb u strbuf_append_utf8 drop
                end
                p n 2 + __toml_skip
            end
        end
        1
    end
end

# A backslash at a line's end: past it and all blanks and line ends after it (0: it is none).
[* | p:ptr] -> [* | bool]
word __toml_joined?
    let p:__Toml in
        p.at@ let from in
            p 1 __toml_skip p __toml_blanks
            p __toml_line_end 0 == if from p.at! 0 ret end
            begin
                p __toml_blanks
                p __toml_line_end dup 0 == if drop 1 ret end
                p swap __toml_skip
            again
        end
    end
end

# The quotes from here on, 5 at most.
[*, p:ptr | quote:int] -> [* | n:int]
word __toml_quotes
    0 let p quote n in
        while n 5 < and-if p n __toml_at quote == end do 1 n+! end
        n
    end
end

# The text in quotes here (of one of the four kinds; multi: three quotes are allowed), past it:
# a part of the file, or of a strbuf on `made`.
[*, p:ptr | multi:bool] -> [*, s:str | ok:bool]
word __toml_text
    0 0 let p:__Toml multi sb start in
        p 0 __toml_at let quote in
            p quote __toml_quotes 3 >= if
                multi not if p "a key in three quotes" __toml_fail "" rot ret end
                p 3 __toml_skip
                p p __toml_line_end __toml_skip
            else
                0 multi!
                p 1 __toml_skip
            end
            p.at@ start!
            begin
                # (up to the next byte that may mean something)
                quote '"' == if
                    p __toml_rest let s:str in
                        s _plain_len let n in
                            sb n 0 > and if sb s.ptr n strbuf_append drop end
                            p n __toml_skip
                        end
                    end
                end
                p 0 __toml_at let c in
                    c 0 < if p "a text with no end" __toml_fail "" rot ret end
                    c quote == if
                        multi not if break end
                        p quote __toml_quotes let n in
                            n 3 >= if p n 3 - __toml_skip sb if n 3 - for sb quote strbuf_append_char drop end end break end
                        end
                    end
                    multi not and-if p __toml_line_end end if p "the line ends in a text" __toml_fail "" rot ret end
                    c '\\' == quote '"' == and if
                        sb 0 == if
                            64 strbuf_new p.text@ start + p.at@ start - strbuf_append sb!
                            p.made@ sb da_push p.made!
                        end
                        multi and-if p __toml_joined? end if continue end
                        p sb __toml_escape not if "" 0 ret end
                        continue
                    end
                    sb if sb c strbuf_append_char drop end
                    p 1 __toml_skip
                end
            again
            sb if sb strbuf_str else p.text@ start + p.at@ start - end
            p multi if 3 else 1 end __toml_skip
            1
        end
    end
end

# The key here, one part of it, past it.
[* | p:ptr] -> [*, key:str | ok:bool]
word __toml_key
    let p:__Toml in
        p 0 __toml_at is? ['"' | '\''] if p 0 __toml_text ret end
        p __toml_rest over swap 0x03ff200000000000 __toml_run let n in          # (-, 0 to 9)
            n 0 == if drop p "a key belongs here" __toml_fail "" rot ret end
            p n __toml_skip
            n 1
        end
    end
end

# ---------------------------------------------------------------------------
#  Numbers and dates
# ---------------------------------------------------------------------------

# The number of two digits at a, -1 when they are none.
[* | a:ptr] -> [* | n:int]
word __toml_two
    let a in
        a u8@ is_digit? a 1 + u8@ is_digit? and if a u8@ '0' - 10 * a 1 + u8@ + '0' - else -1 end
    end
end

[*, n:int, from:int | to:int] -> [* | bool]
inline word __toml_from_to? let n from to in n from >= n to <= and end end

[*, year:int | month:int] -> [* | days:int]
word __toml_month_days
    let y m in
        m is? [4 | 6 | 9 | 11] if 30 ret end
        m 2 != if 31 ret end
        y 4 % 0 == y 100 % 0 != and y 400 % 0 == or if 29 else 28 end
    end
end

# A date at the start of the text: its length, 0 when there is none that exists.
[*, a:ptr | n:int] -> [* | used:int]
word __toml_day
    let a n in
        n 10 < if 0 ret end
        a 4 + u8@ '-' == a 7 + u8@ '-' == and not if 0 ret end
        a __toml_two a 2 + __toml_two a 5 + __toml_two a 8 + __toml_two let century y m d in
            century 0 < y 0 < or if 0 ret end
            m 1 12 __toml_from_to? not if 0 ret end
            d 1 century 100 * y + m __toml_month_days __toml_from_to? if 10 else 0 end
        end
    end
end

# A time at the start of the text, appended with its seconds: its length, 0 when there is none
# that exists.
[*, sb:ptr, a:ptr | n:int] -> [* | used:int]
word __toml_time
    5 let sb a n used in
        n 5 < if 0 ret end
        a 2 + u8@ ':' != if 0 ret end
        a __toml_two 0 23 __toml_from_to? a 3 + __toml_two 0 59 __toml_from_to? and not if 0 ret end
        sb a 5 strbuf_append drop
        n 5 > and-if a 5 + u8@ ':' == end if
            n 8 < if 0 ret end
            a 6 + __toml_two 0 60 __toml_from_to? not if 0 ret end
            8 used!
            n 8 > and-if a 8 + u8@ '.' == end if
                9 used!
                while used n < and-if a used + u8@ is_digit? end do 1 used+! end
                used 9 == if 0 ret end
            end
            sb a 5 + used 5 - strbuf_append drop
        else
            sb ":00" strbuf_append drop
        end
        used
    end
end

# The date, the time or both that the text is, as a node; 0 when it is none.  (sb: an empty
# strbuf to work in.)
[*, a:ptr, n:int | sb:ptr] -> [* | node:ptr|0]
word __toml_date
    let a n sb in
        a n __toml_day let day in
            day if
                sb a 10 strbuf_append drop
                n 10 == if sb __toml_date_node ret end
                a 10 + u8@ is? ['T' | 't' | ' '] not if 0 ret end
                sb 'T' strbuf_append_char drop
                11 day!
            end
            sb a day + n day - __toml_time let used in
                used 0 == if 0 ret end
                day used + let at in
                    at n == if sb __toml_date_node ret end
                    # (a zone: only after a date)
                    day 0 == if 0 ret end
                    a at + u8@ let c in
                        c is? ['Z' | 'z'] if
                            at 1 + n != if 0 ret end
                            sb 'Z' strbuf_append_char __toml_date_node ret
                        end
                        c is? ['+' | '-'] n at - 6 == and not if 0 ret end
                    end
                    a at + let zone in
                        zone 3 + u8@ ':' != if 0 ret end
                        zone 1 + __toml_two 0 23 __toml_from_to? zone 4 + __toml_two 0 59 __toml_from_to? and not if 0 ret end
                        sb zone 6 strbuf_append __toml_date_node
                    end
                end
            end
        end
    end
end

# (Its cell for the number of items tells it from another text.)
[* | sb:ptr] -> [* | node:ptr]
word __toml_date_node strbuf_str json_new_str let node in node 24 + 1 ! node end end

# 1 for a date, a time or both, which are a JSON_STRING otherwise.
[* | node:ptr|0] -> [* | bool]
word toml_date?
    let node in node json_type JSON_STRING == and-if node 24 + @ 1 == end end
end

# Digits with single underscores between them from i on, appended without these: where they
# end, -1 when none are there or an underscore is misplaced.
[*, sb:ptr, a:ptr, n:int | i:int] -> [* | end:int]
word __toml_digits
    let sb a n i in
        i let from in
            while i n < and-if a i + u8@ is? ['0'..'9' | '_'] end do
                a i + u8@ '_' == if
                    i from > i 1 + n < and not if -1 ret end
                    a i + 1 - u8@ is_digit? a i + 1 + u8@ is_digit? and not if -1 ret end
                else
                    sb a i + u8@ strbuf_append_char drop
                end
                1 i+!
            end
            i from == if -1 else i end
        end
    end
end

# 0x, 0o or 0b and digits of that base: the node, or 0 when the text is no such number or (large)
# does not fit.
[*, a:ptr, n:int | bits:int] -> [*, node:ptr|0 | large:bool]
word __toml_based
    0 0 let a n bits value last_ in
        n 3 < if 0 0 ret end
        n 2 - for i in
            a i + 2 + u8@ let c in
                c '_' == if
                    last_ not i n 3 - == or if 0 0 ret end
                    0 last_!
                else
                    c hex_digit_value let d in
                        d 0 < d 1 bits shl >= or if 0 0 ret end
                        value 63 bits - shr if 0 1 ret end
                        value bits shl d + value!
                    end
                    1 last_!
                end
            end
        end
        value json_new_int 0
    end
end

# The number that the text is: a node, or 0 when it is none or (large) does not fit.  (sb: as
# __toml_date's.)
[*, a:ptr, n:int | sb:ptr] -> [*, node:ptr|0 | large:bool]
word __toml_number
    0 let a n sb i in
        n 0 == if 0 0 ret end
        n 2 > and-if a u8@ '0' == end if
            a 1 + u8@ match ['x'] => 4 ['o'] => 3 ['b'] => 1 [_] => 0 end
            dup if let bits in a n bits __toml_based ret end end drop
        end
        a u8@ is? ['+' | '-'] if a u8@ '-' == if sb '-' strbuf_append_char drop end 1 i! end
        a i + n i - let word_ word_n in
            word_ word_n "inf" streq word_ word_n "nan" streq or if
                JSON_NUMBER sb word_ word_n strbuf_append strbuf_str _json_text_node 0 ret
            end
        end
        sb a n i __toml_digits let to in
            to 0 < if 0 0 ret end
            a i + u8@ '0' == to i - 1 > and if 0 0 ret end
            to n == if sb strbuf_str parse_int if json_new_int 0 else drop 0 1 end ret end
            to i!
        end
        a i + u8@ '.' == if
            sb '.' strbuf_append_char a n i 1 + __toml_digits i!
            i 0 < if 0 0 ret end
        end
        i n < and-if a i + u8@ is? ['e' | 'E'] end if
            sb 'e' strbuf_append_char drop
            1 i+!
            i n < and-if a i + u8@ is? ['+' | '-'] end if sb a i + u8@ strbuf_append_char drop 1 i+! end
            sb a n i __toml_digits i!
            i 0 < if 0 0 ret end
        end
        i n != if 0 0 ret end
        JSON_NUMBER sb strbuf_str _json_text_node 0
    end
end

# An integer of up to 18 digits with nothing but a - before them; ok 0 for any other text.
[* | s:str] -> [*, value:int | ok:bool]
word __toml_short
    0 0 let s:str value minus in
        s.len 1 > and-if s.ptr u8@ '-' == end if 1 minus! s.ptr 1 + s.ptr! s.len 1 - s.len! end
        s.len 1 - 18 u>= if 0 0 ret end
        s.ptr u8@ '0' == s.len 1 > and if 0 0 ret end
        s.len for i in
            s.ptr i + u8@ '0' - let digit in
                digit 10 u>= if 0 0 ret end
                value 10 * digit + value!
            end
        end
        minus if 0 value - else value end 1
    end
end

# ---------------------------------------------------------------------------
#  Values
# ---------------------------------------------------------------------------

# A value without quotes or brackets, past it.
[* | p:ptr] -> [* | node:ptr|0]
word __toml_plain
    let p:__Toml in
        p.at@ let from in
            begin
                p p __toml_rest 0x07ff680000000000 __toml_run __toml_skip        # (+, -, ., 0 to 9, :)
                # (a date and a time may have a blank between them)
                p.at@ from - 10 == p 0 __toml_at ' ' == and if
                    p 1 __toml_at is_digit? p 2 __toml_at is_digit? and p 3 __toml_at ':' == and if p 1 __toml_skip continue end
                end
                break
            again
            p.text@ from + p.at@ from - let s:str in
                s __toml_short if json_new_int ret end drop
                s.len 0 == if p "a value belongs here" __toml_fail ret end
                s "true" streq if 1 json_new_bool ret end
                s "false" streq if 0 json_new_bool ret end
                s.len 5 >= and-if s.ptr 4 + u8@ '-' == s.ptr u8@ is_digit? and s.ptr 2 + u8@ ':' == or end if
                    s p.room@ strbuf_reset __toml_date dup 0 == if drop from p.at! p "no such date or time" __toml_fail end ret
                end
                s p.room@ strbuf_reset __toml_number let node large in
                    node if node ret end
                    from p.at!
                    p large if "an integer that does not fit in 64 bits" else "no text, number, date or true or false" end __toml_fail
                end
            end
        end
    end
end

# The array here, past it.
[* | p:ptr] -> [* | node:ptr|0]
word __toml_array
    json_new_array let p all in
        p 1 __toml_skip
        begin
            p __toml_space
            p 0 __toml_at ']' == if break end
            p __toml_value let value in
                value 0 == if all json_free 0 ret end
                all value json_push drop
            end
            p __toml_space
            p 0 __toml_at match
                [','] => p 1 __toml_skip
                [']'] => break
                [_] => p "a comma or the array's ] belongs here" __toml_fail all json_free ret
            end
        again
        p 1 __toml_skip
        all
    end
end

# The table in braces here, past it.
[* | p:ptr] -> [* | node:ptr|0]
word __toml_braces
    json_new_object let p all in
        p 1 __toml_skip
        begin
            p __toml_space
            p 0 __toml_at '}' == if break end
            p all __toml_pair not if all json_free 0 ret end
            p __toml_space
            p 0 __toml_at match
                [','] => p 1 __toml_skip
                ['}'] => break
                [_] => p "a comma or the table's } belongs here" __toml_fail all json_free ret
            end
        again
        p 1 __toml_skip
        all
    end
end

# The value here, past it.
[* | p:ptr] -> [* | node:ptr|0]
word __toml_value
    let p:__Toml in
        p 0 __toml_at let c in
            c is? ['"' | '\''] if p 1 __toml_text if json_new_str else 2drop 0 end ret end
            c is? ['[' | '{'] not if p __toml_plain ret end
            p.depth@ JSON_MAX_DEPTH == if p "too many brackets in each other" __toml_fail ret end
            p.depth@ 1 + p.depth!
            p c '[' == if __toml_array else __toml_braces end
            p.depth@ 1 - p.depth!
        end
    end
end

# ---------------------------------------------------------------------------
#  Tables
# ---------------------------------------------------------------------------

# How the node came to be, 0 when it is all there.
[* | node:ptr] -> [* | how:int]
inline word __toml_how @ 12 shr end

[*, node:ptr | how:int] -> [*]
inline word __toml_how! let node how in node node @ 4095 band how 12 shl bor ! end end

# A new table under the key.
[*, p:ptr, table:ptr, key:str | how:int] -> [* | new:ptr]
word __toml_new
    json_new_object let p table key:str how new in
        table key new json_set drop
        new how __toml_how!
        new
    end
end

# `key = value` or `a.b.key = value` here, set in the table.
[*, p:ptr | table:ptr] -> [* | ok:bool]
word __toml_pair
    let p table in
        begin
            p __toml_key not if 2drop 0 ret end
            let key:str in
                p __toml_blanks
                table key json_get let there in
                    p 0 __toml_at '.' == if
                        there 0 == if p table key __TOML_DOTTED __toml_new table!
                        elif there json_type JSON_OBJECT == and-if there __toml_how __TOML_DOTTED == end if there table!
                        else p "the key's table is defined elsewhere, or is none" __toml_fail ret end
                        p 1 __toml_skip p __toml_blanks
                        continue
                    end
                    p 0 __toml_at '=' != if p "an = belongs here" __toml_fail ret end
                    there if p "the key is there already" __toml_fail ret end
                end
                p 1 __toml_skip p __toml_blanks
                p __toml_value let value in
                    value 0 == if 0 ret end
                    table key value json_set drop
                end
                1 ret
            end
        again
    end
end

# The table or the array of tables that a header's part before the last one names.
[*, p:ptr, table:ptr | key:str] -> [* | inner:ptr|0]
word __toml_through
    let p table key:str in
        table key json_get let there in
            there 0 == if p table key __TOML_PASSED __toml_new ret end
            there __toml_how let how in
                how __TOML_TABLES == if there there json_len 1 - json_at ret end
                how if there ret end
            end
            p "the header goes through what is no open table" __toml_fail
        end
    end
end

# `[a.b]` or `[[a.b]]` here: the table that the lines after it fill.
[*, p:ptr | doc:ptr] -> [* | table:ptr|0]
word __toml_header
    0 let p table many in
        p 1 __toml_at '[' == many!
        p many if 2 else 1 end __toml_skip
        begin
            p __toml_blanks
            p __toml_key not if 2drop 0 ret end
            let key:str in
                p __toml_blanks
                p 0 __toml_at '.' == if
                    p table key __toml_through table!
                    table 0 == if 0 ret end
                    p 1 __toml_skip
                    continue
                end
                p 0 __toml_at ']' == many not p 1 __toml_at ']' == or and not if p "the header's end belongs here" __toml_fail ret end
                table key json_get let there in
                    many if
                        there 0 == if
                            json_new_array there!
                            table key there json_set drop
                            there __TOML_TABLES __toml_how!
                        end
                        there __toml_how __TOML_TABLES != if p "the key is there already, and is no array of tables" __toml_fail ret end
                        json_new_object let new in
                            there new json_push drop
                            new __TOML_HEADER __toml_how!
                            new table!
                        end
                    elif there 0 == if p table key __TOML_HEADER __toml_new table!
                    elif there __toml_how __TOML_PASSED == if there __TOML_HEADER __toml_how! there table!
                    else p "the table is defined already" __toml_fail ret end
                end
                p many if 2 else 1 end __toml_skip
                table ret
            end
        again
    end
end

# The whole file into the document.
[*, p:ptr | doc:ptr] -> [* | ok:bool]
word __toml_lines
    dup let p doc table in
        p __toml_bytes_ok? not if 0 ret end
        begin
            p __toml_space
            p 0 __toml_at let c in
                c 0 < if 1 ret end
                c '[' == if
                    p doc __toml_header dup 0 == if ret end table!
                else
                    p table __toml_pair not if 0 ret end
                end
            end
            p __toml_blanks p __toml_comment
            p 0 __toml_at 0 >= and-if p __toml_line_end 0 == end if p "the line's end belongs here" __toml_fail ret end
        again
    end
end

# The document's table, which json_free frees with all in it; 0 when the text is no TOML (see
# toml_error).
[* | text:str] -> [* | own doc:ptr|0]
word toml_parse
    __Toml.size halloc json_new_object let text:str p:__Toml doc in
        p __Toml.size memzero
        text.ptr p.text! text.len p.len!
        4 da_new p.made! 64 strbuf_new p.room!
        p doc __toml_lines not if doc json_free 0 doc! end
        p.why@ p.why_len@ p.at@ text __toml_report
        p.made@ da_len for i in p.made@ i da_get strbuf_free end
        p.made@ da_free
        p.room@ strbuf_free
        p hfree
        doc
    end
end
must-use

# What was wrong and where, kept for toml_error (as json_parse keeps it).
[*, why:str, at:int | text:str] -> [*]
word __toml_report
    1 0 let why:str at text:str line start in
        why.ptr 0 == if _json_err -1 ! _json_err 8 + 32 memzero ret end
        at for i in text.ptr i + u8@ 10 == if 1 line+! i 1 + start! end end
        _json_err at !
        _json_err 8 + line !
        _json_err 16 + at start - 1 + !
        _json_err 24 + why.ptr !
        _json_err 32 + why.len !
    end
end

# What the last toml_parse of this thread did not like, "" when it succeeded.
[*] -> [* | why:str]
word toml_error json_error end

# Its line and column (from 1, in bytes), 0 0 when it succeeded.
[*] -> [*, line:int | column:int]
word toml_error_line json_error_line end
