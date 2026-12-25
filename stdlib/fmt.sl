# fmt - printf-style formatting
#
# The arguments come first, in the order of their placeholders, and the
# format string last, on top:
#
#   "disk" 73 "%s is %d%% full\n" printf       # disk is 73% full
#   255 5 "%#x %04b\n" printf                   # 0xff 0101
#   "id" 7 "[%-4s|%3d]" sprintf                 # a new string: [id  |  7]
#   2dup puts str_free
#
#   64 strbuf_new  3 "%d items" strbuf_printf   # appends to a strbuf
#   1 4096 bw_new  -1 "%u\n" bw_printf          # writes to a bufio writer
#
# How many arguments a call takes follows from the format: each placeholder
# takes one cell, except %s, which takes the two cells of a string (addr
# len), and %%, which takes none; a `*` width or precision takes one more
# cell, before the value.  fmt_cells counts them.  The arguments are read
# in place, so a format with more placeholders than arguments reads cells
# below them.
#
# A placeholder is %, then flags, a width, a precision and the letter:
#   %d %i  signed decimal          %u  unsigned decimal
#   %x %X  hexadecimal (lower, upper case)   %o octal   %b binary
#   %p     0x and hexadecimal      %c  one byte
#   %s     a string (addr len)     %%  a percent sign
#   %f %e %g  a double (float.sl's f>str_f, f>str_e, f>str_g: fixed, with an
#          exponent, or the shorter of them), 6 digits by default;
#          %F %E %G in upper case
# Flags: `-` aligns left within the width, `0` pads a number with zeros,
# `+` or a space goes before a non-negative %d or double, `#` puts 0x,
# 0X, 0b or 0 before a nonzero %x, %X, %b or %o (and is ignored for a
# double).  The width is a minimum (digits, or
# `*`: a negative one aligns left).  A precision `.N` cuts a %s to at most N
# bytes, and sets a double's digits (at most 40).  Widths and precisions
# above 16777216 count as 16777216.  C length modifiers (l, ll, h, z, ...) are accepted and ignored.
# Any other letter is copied with its %.
#
# %v prints a value by its kind.  With a literal format right before the
# call, the compiler knows the kind (an effect comment's NAME:KIND, a let
# name's, `as KIND`) and picks the way:
#
#   word report let p:Point c:Color in p c 1.5 "%v is %v, %v\n" printf end end
#                                               # Point(x: 1, y: 2) is red, 1.5
#
# an integer as %d, a ptr as %p, a str as %s (its two cells), a float as the
# shortest text that reads back as it, or as %f with a precision; a value of
# a type with a show word (derive.sl's `derive show`, or one of your own,
# NAME.show [*, sb:ptr | v] -> [* | sb:ptr]) as that writes it; an enum's
# or a bit set's without one by its name.  A kind that is not known is an
# error.  In a format that is not a literal %v takes two cells: the value
# and the address of its show word (`p &Point.show fmt printf`).  Its width
# and precision are a %s's.

import stdlib.sl
import strbuf.sl
import bufio.sl
import float.sl

# ---------------------------------------------------------------------------
#  Parsing a placeholder
# ---------------------------------------------------------------------------

#__fmt_parse [*, fa:ptr, fl:int | i:int] -> [*, next:int, conv:int, opts:int, width:int | prec:int]
# Reads the placeholder whose text starts at index i, just after its '%':
# the flags (a bit set: 1 '-', 2 '0', 4 '+', 8 ' ', 16 '#'), the width (0
# when absent, -2 for '*'), the precision (-1 when absent, -2 for '*'), C's
# length modifiers (h l L q j z t: passed over) and the conversion letter
# (0 when the format ends first); next is the index after the placeholder.
# (A width or a precision is 16777216 at most.)
:asm __fmt_parse [*, fa:ptr:rdi, fl:int:rcx | i:int:rsi] -> [*, next:int:rsi, conv:int:rax, opts:int:r8, width:int:r9 | prec:int:r10] {
    xor r8d, r8d
    xor r9d, r9d
    mov r10, -1
    xor eax, eax
.flags:
    cmp rsi, rcx
    jge .ended
    movzx eax, byte [rdi + rsi]
    cmp eax, '0'
    ja .number                     ; most: no flag, no width
    mov edx, 1
    cmp eax, '-'
    je .flag
    mov edx, 2
    cmp eax, '0'
    je .flag
    mov edx, 4
    cmp eax, '+'
    je .flag
    mov edx, 8
    cmp eax, ' '
    je .flag
    mov edx, 16
    cmp eax, '#'
    jne .number
.flag:
    or r8d, edx
    inc rsi
    jmp .flags
.number:
    cmp eax, '*'
    jne .width
    mov r9, -2
    jmp .next
.width:
    lea edx, [rax - 48]
    cmp edx, 10
    jae .point
    lea r9, [r9 + r9*4]
    lea r9, [rdx + r9*2]
    cmp r9, 16777216
    jbe .next_digit
    mov r9d, 16777216
.next_digit:
    inc rsi
    cmp rsi, rcx
    jge .ended
    movzx eax, byte [rdi + rsi]
    jmp .width
.next:
    inc rsi
    cmp rsi, rcx
    jge .ended
    movzx eax, byte [rdi + rsi]
.point:
    cmp eax, '.'
    jne .modifiers
    xor r10d, r10d
    inc rsi
    cmp rsi, rcx
    jge .ended
    movzx eax, byte [rdi + rsi]
    cmp eax, '*'
    jne .precision
    mov r10, -2
    jmp .modifier
.precision:
    lea edx, [rax - 48]
    cmp edx, 10
    jae .modifiers
    lea r10, [r10 + r10*4]
    lea r10, [rdx + r10*2]
    cmp r10, 16777216
    jbe .precision_digit
    mov r10d, 16777216
.precision_digit:
    inc rsi
    cmp rsi, rcx
    jge .ended
    movzx eax, byte [rdi + rsi]
    jmp .precision
.modifiers:
    cmp eax, 'h'
    je .modifier
    cmp eax, 'l'
    je .modifier
    cmp eax, 'L'
    je .modifier
    cmp eax, 'q'
    je .modifier
    cmp eax, 'j'
    je .modifier
    cmp eax, 'z'
    je .modifier
    cmp eax, 't'
    jne .letter
.modifier:
    inc rsi
    cmp rsi, rcx
    jge .ended
    movzx eax, byte [rdi + rsi]
    jmp .modifiers
.letter:
    inc rsi
    jmp .done
.ended:
    xor eax, eax
.done:
}
;

#__fmt_conv_cells [* | conv:int] -> [* | cells:int]
# The argument cells a conversion letter takes.
word __fmt_conv_cells
    match
        ['s' | 'v'] => 2
        ['d' | 'i' | 'u' | 'x' | 'X' | 'o' | 'b' | 'p' | 'c'] => 1
        ['f' | 'e' | 'g' | 'F' | 'E' | 'G'] => 1
        [_] => 0
    end
end

#fmt_cells [*, fmt_addr:ptr | fmt_len:int] -> [* | n:int]
# The number of argument cells the format takes.
word fmt_cells
    0 0 with fa fl i n in
        while i @ fl @ < do
            fa @ i @ + c@ 37 == if
                fa @ fl @ i @ 1 + __fmt_parse
                let next conv opts width prec in
                    i next !
                    width -2 == if n n @ 1 + ! end
                    prec -2 == if n n @ 1 + ! end
                    n n @ conv __fmt_conv_cells + !
                end
            else
                i i @ 1 + !
            end
        end
        n @
    end
end

# ---------------------------------------------------------------------------
#  Output pieces
# ---------------------------------------------------------------------------

#__fmt_repeat [*, sb:ptr, byte:byte | count:int] -> [* | sb:ptr]
# Appends count copies of byte.
word __fmt_repeat
    let sb b count in
        count 0 > if
            sb count strbuf_reserve drop
            sb strbuf_data sb strbuf_len + count b memset
            sb 8 + sb strbuf_len count + !
        end
        sb
    end
end

#__fmt_padded [*, sb:ptr, addr:ptr, len:int, opts:int | width:int] -> [* | sb:ptr]
# Appends the string, padded with spaces to the width (on the right with
# the '-' flag, else on the left).
word __fmt_padded
    let sb a len opts width in
        width len - 0 max
        let pad in
            opts 1 band if
                sb a len strbuf_append 32 pad __fmt_repeat
            else
                sb 32 pad __fmt_repeat a len strbuf_append
            end
        end
    end
end

#__fmt_put_digits [*, sb:ptr, n, base:int | upper:flag] -> [* | sb:ptr]
# Appends the digits of the unsigned n in base, in upper case when upper
# is nonzero.
word __fmt_put_digits
    # what a digit past 9 adds to its value: 'A' - 10 or 'a' - 10 (computed,
    # not read from a string: at compile time a string literal is one
    # value, not an address)
    if 55 else 87 end
    let sb n base letter in
        n base _digits_len
        let count in
            sb count strbuf_reserve drop
            sb strbuf_data sb strbuf_len + dup n base 0 uint>buf drop
            # (uint>buf writes lowercase letters)
            letter 55 == if
                count for
                    dup r@ 1 - + dup c@ dup 97 >= over 122 <= and if 32 - end c!
                end
            end
            drop
            sb 8 + sb strbuf_len count + !
        end
        sb
    end
end

#__fmt_base [* | conv:int] -> [* | base:int]
# The number base of a conversion letter: 16 for x, X and p, 8 for o, 2
# for b, else 10.
word __fmt_base
    match
        ['x' | 'X' | 'p'] => 16
        ['o'] => 8
        ['b'] => 2
        [_] => 10
    end
end

#__fmt_prefix [*, conv:int, opts:int | n] -> [*, addr:ptr | len:int]
# The text before the digits: 0x for %p, and with the '#' flag 0x, 0X, 0b
# or 0 before a nonzero %x, %X, %b or %o.
word __fmt_prefix
    let conv opts n in
        conv 112 == if
            "0x"
        elif opts 16 band n 0 != and if
            conv match
                ['x'] => "0x"
                ['X'] => "0X"
                ['b'] => "0b"
                ['o'] => "0"
                [_] => ""
            end
        else
            ""
        end
    end
end

#__fmt_number [*, sb:ptr, n, conv:int, opts:int | width:int] -> [* | sb:ptr]
# Appends the number n for the conversion letter conv, with its sign or
# prefix, padded to the width.
word __fmt_number
    with sb n conv opts width in
        # the sign: '-' for a negative %d or %i (whose magnitude is then
        # printed as unsigned, so the most negative number works), else '+'
        # or ' ' when the flags ask for one, else none (0)
        0
        conv @ 100 == conv @ 105 == or if
            n @ 0 < if
                drop 45 n n @ neg !
            elif opts @ 4 band if
                drop 43
            elif opts @ 8 band if
                drop 32
            end
        end
        conv @ opts @ n @ __fmt_prefix
        conv @ __fmt_base
        let sign pa pl base in
            width @ n @ base _digits_len - pl - sign 0 != - 0 max
            let pad in
                opts @ 1 band not opts @ 2 band not and if
                    sb @ 32 pad __fmt_repeat drop
                end
                sign if sb @ sign strbuf_append_char drop end
                sb @ pa pl strbuf_append drop
                opts @ 1 band not opts @ 2 band and if
                    sb @ 48 pad __fmt_repeat drop
                end
                sb @ n @ base conv @ 88 == __fmt_put_digits drop
                opts @ 1 band if
                    sb @ 32 pad __fmt_repeat drop
                end
            end
        end
        sb @
    end
end
wrapping

#__fmt_float [*, sb:ptr, x:float, conv:int, opts:int, width:int | prec:int] -> [* | sb:ptr]
# Appends the double x for %f, %e or %g (upper case for %F, %E, %G), with
# its sign, padded to the width (with zeros after the sign for the '0'
# flag, unless x is infinite or a NaN).
word __fmt_float
    with sb x conv opts width prec in
        prec @ 0 < if prec 6 ! end
        x @ fabs prec @ conv @ 32 bor match
            ['f'] => f>str_f
            ['e'] => f>str_e
            [_] => f>str_g
        end
        let a n in
            conv @ 97 < if
                n for
                    a r@ 1 - + dup c@ dup 97 >= over 122 <= and if 32 - end c!
                end
            end
            x @ 0 < if 45 elif opts @ 4 band if 43 elif opts @ 8 band if 32 else 0 end
            x @ fnan? x @ finf? or
            let sign special in
                width @ n - sign 0 != - 0 max
                let pad in
                    opts @ 1 band not opts @ 2 band not special or and if
                        sb @ 32 pad __fmt_repeat drop
                    end
                    sign if sb @ sign strbuf_append_char drop end
                    opts @ 1 band not opts @ 2 band and special not and if
                        sb @ 48 pad __fmt_repeat drop
                    end
                    sb @ a n strbuf_append drop
                    opts @ 1 band if sb @ 32 pad __fmt_repeat drop end
                end
            end
        end
        sb @
    end
end

#__fmt_char [*, sb:ptr, byte:byte, opts:int | width:int] -> [* | sb:ptr]
# Appends one byte, padded with spaces to the width.
word __fmt_char
    let sb b opts width in
        width 1 - 0 max
        let pad in
            opts 1 band not if sb 32 pad __fmt_repeat drop end
            sb b strbuf_append_char drop
            opts 1 band if sb 32 pad __fmt_repeat drop end
        end
        sb
    end
end

#__fmt_shown [*, sb:ptr, v, show:ptr, opts:int, width:int | prec:int] -> [* | sb:ptr]
# Appends the value v as its word show [*, sb:ptr | v] -> [* | sb:ptr]
# writes it, cut to the precision and padded as a string.
word __fmt_shown
    let sb v show opts width prec in
        width 0 == prec 0 < and if sb v show call ret end
        64 strbuf_new v show call
        let text in
            sb text strbuf_str prec 0 >= if prec min end opts width __fmt_padded
            text strbuf_free
        end
    end
end

# What the compiler puts after a %v's value in a call with a literal format,
# where the value's kind has no show word of its own.

#_fmt_show_float [*, sb:ptr | x] -> [* | sb:ptr]
word _fmt_show_float as float f>str_short strbuf_append end

#_fmt_show_name [*, sb:ptr, v:int | name:str] -> [* | sb:ptr]
# The name of an enum's value or a bit set's, a number when it has none.
word _fmt_show_name
    let sb v name:str in
        name nip if sb name strbuf_append else sb v strbuf_append_int end
    end
end

# ---------------------------------------------------------------------------
#  Formatting
# ---------------------------------------------------------------------------

#__fmt_arg [*, n:int, k:int | extra:int] -> [* | x]
# Argument cell k (0 is the first, deepest one) of n, when `extra` cells
# lie on top of the arguments.
word __fmt_arg
    -rot - 1 - + pick
end

#_fmt_into [*, args ..., fmt_addr:ptr, fmt_len:int | sb:ptr] -> [*]
# Appends the formatted text to sb and drops the arguments.
word _fmt_into
    >r 2dup fmt_cells r> 0 0
    with fa fl n sb i k in
        while i @ fl @ < do
            # the literal text up to the next '%', in one piece
            fa @ i @ + fl @ i @ - 37 index_of_byte
            dup 0 < if drop fl @ i @ - end
            dup 0 > if sb @ fa @ i @ + 2 pick strbuf_append drop end
            i @ + i swap !
            i @ fl @ < if
                # (a plain %d or %s, as most are, at once)
                i @ 1 + fl @ < if fa @ i @ 1 + + c@ else 0 end
                dup 'd' == if
                    drop
                    sb @ n @ k @ 1 __fmt_arg strbuf_append_int drop
                    k 1 +! i 2 +!
                    continue
                end
                's' == if
                    n @ k @ 0 __fmt_arg n @ k @ 1 + 1 __fmt_arg
                    sb @ -rot strbuf_append drop
                    k 2 +! i 2 +!
                    continue
                end
                i @
                fa @ fl @ i @ 1 + __fmt_parse
                with start next conv opts width prec in
                    i next @ !
                    width @ -2 == if
                        n @ k @ 0 __fmt_arg k k @ 1 + !
                        dup 0 < if neg opts opts @ 1 bor ! end
                        # (INT64_MIN stays below 0 negated)
                        0 max 16777216 min width swap !
                    end
                    prec @ -2 == if
                        n @ k @ 0 __fmt_arg k k @ 1 + !
                        16777216 min prec swap !
                    end
                    conv @ match
                        ['s'] =>
                            n @ k @ 0 __fmt_arg
                            n @ k @ 1 + 1 __fmt_arg
                            k k @ 2 + !
                            prec @ 0 >= if prec @ min end
                            sb @ -rot opts @ width @ __fmt_padded drop
                        ['c'] =>
                            sb @ n @ k @ 1 __fmt_arg opts @ width @ __fmt_char drop
                            k k @ 1 + !
                        ['d' | 'i' | 'u' | 'x' | 'X' | 'o' | 'b' | 'p'] =>
                            sb @ n @ k @ 1 __fmt_arg conv @ opts @ width @ __fmt_number drop
                            k k @ 1 + !
                        ['f' | 'e' | 'g' | 'F' | 'E' | 'G'] =>
                            sb @ n @ k @ 1 __fmt_arg conv @ opts @ width @ prec @ __fmt_float drop
                            k k @ 1 + !
                        ['v'] =>
                            sb @ n @ k @ 1 __fmt_arg n @ k @ 1 + 2 __fmt_arg opts @ width @ prec @ __fmt_shown drop
                            k k @ 2 + !
                        ['%'] =>
                            sb @ 37 strbuf_append_char drop
                        [_] =>
                            # unknown, or the format ended: copied as is
                            sb @ fa @ start @ + next @ start @ - strbuf_append drop
                    end
                end
            end
        end
        n @ for drop end
    end
end
wrapping

#strbuf_printf [*, sb:ptr, args ..., fmt_addr:ptr | fmt_len:int] -> [* | sb:ptr]
# Appends the formatted text to the strbuf.
word strbuf_printf
    2dup fmt_cells 2 + pick
    _fmt_into
end
takes-format

#sprintf [*, args ..., fmt_addr:ptr | fmt_len:int] -> [*, addr:ptr | len:int]
# The formatted text as a new string (NUL-terminated); free it with
# str_free.
word sprintf
    64 strbuf_new dup >r _fmt_into r>
    strbuf_detach
end
takes-format

#dprintf [*, fd:Fd, args ..., fmt_addr:ptr | fmt_len:int] -> [*]
# Writes the formatted text to the descriptor fd.
word dprintf
    64 strbuf_new dup >r _fmt_into r>
    let fd sb in
        fd sb strbuf_str write_all ignore
        sb strbuf_free
    end
end
takes-format

#bprintf [*, buf:ptr, cap:int, args ..., fmt_addr:ptr | fmt_len:int] -> [* | n:int]
# Writes the formatted text to the cap bytes at buf, as C's snprintf: at
# most cap - 1 bytes and a NUL (nothing for a cap of 0); n is the whole
# text's length, so n >= cap means it was cut.
word bprintf
    64 strbuf_new dup >r _fmt_into r>
    let buf cap sb in
        cap 0 > if
            sb strbuf_len cap 1 - min
            buf sb strbuf_data 2 pick memcpy 2drop
            buf + 0 c!
        end
        sb strbuf_len
        sb strbuf_free
    end
end
takes-format

#printf [*, args ..., fmt_addr:ptr | fmt_len:int] -> [*]
# Writes the formatted text to stdout.
word printf
    64 strbuf_new dup >r _fmt_into r>
    dup strbuf_str 1 -rot write_all ignore
    strbuf_free
end
takes-format

#eprintf [*, args ..., fmt_addr:ptr | fmt_len:int] -> [*]
# Writes the formatted text to stderr.
word eprintf
    64 strbuf_new dup >r _fmt_into r>
    dup strbuf_str 2 -rot write_all ignore
    strbuf_free
end
takes-format

#dief [*, args ..., fmt_addr:ptr | fmt_len:int] -> [*]
# io.sl's die with a formatted message: "error: ", the text and a newline
# on stderr, then exit status 1.
#   i n "list index %d out of range (length %d)" dief
word dief
    64 strbuf_new "error: " strbuf_append
    dup >r _fmt_into r>
    '\n' strbuf_append_char
    strbuf_str ewrite_buf
    1 exit
end
takes-format

#bw_printf [*, bw:ptr, args ..., fmt_addr:ptr | fmt_len:int] -> [* | bw:ptr]
# Appends the formatted text to a bufio writer.
word bw_printf
    64 strbuf_new dup >r _fmt_into r>
    swap over strbuf_str bw_write
    swap strbuf_free
end
takes-format
