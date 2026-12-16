# calc - an infix calculator with variables, reading one line at a time
#
#   ./build/l2c examples/calc.sl -o calc
#   ./calc                      # type expressions; Ctrl-D ends
#   ./calc < examples/calc.stdin
#
#   calc> width = 12
#   calc> (width + 3) * 2 ^ 3
#   120
#
# Integers only.  Operators, loosest first: + -, then * / %, then a unary -,
# then ^ (power, right associative); parentheses group.  `NAME = EXPR`
# assigns, `vars` lists the variables, `#` starts a comment line.  A mistake
# is shown with a caret under the place it was found.
#
# The parser is recursive descent: one word per precedence level, each
# calling the next tighter one, which leaves the value on the data stack.
# Calls are resolved when the program is emitted, so a word may call one
# defined further down (atom calls expr for a parenthesized group).
# The line being parsed and the position in it live in globals, so the
# parsing words take and leave only values.  The first error is recorded
# (fail) and makes the remaining words return at once with a dummy 0.

import stdlib.sl
import bufio.sl
import str.sl
import math.sl
import intern.sl
import hashmap.sl
import gvars.sl

const PROMPT_LEN 6          # "calc> "

global src                  # the line: address ...
global src_len              # ... and length
global pos                  # the next byte to read
global err_msg              # the first error: message address (0: none) ...
global err_len              # ... and length
global err_pos              # ... and where it was found
global names                # intern.sl table: variable name -> id
global values               # hashmap.sl map: id -> value

# ── Reading the line ──────────────────────────────────────────

#cur [*] -> [* | byte]
# The byte at pos, 0 at the end of the line.
word cur pos @ src_len @ < if src @ pos @ + c@ else 0 end end

#advance [*] -> [*]
word advance pos pos @ 1 + ! end

#peek [*] -> [* | byte]
# The next byte that is not a space, without consuming it.
word peek
    while cur dup 32 == swap 9 == or do advance end
    cur
end

#name_byte? [* | byte] -> [* | flag]
word name_byte? dup is_alnum? swap '_' == or end

#scan_name [*] -> [*, addr | len]
# The name at pos (letters, digits, _), consumed.
word scan_name
    pos @
    while cur name_byte? do advance end
    src @ over + swap pos @ swap -
end

#scan_number [*] -> [* | n]
# The decimal number at pos, consumed.
word scan_number
    0 while cur is_digit? do 10 * cur '0' - + advance end
end

# ── Errors ────────────────────────────────────────────────────

#failed? [*] -> [* | flag]
word failed? err_msg @ 0 != end

#fail_at [*, addr, len | where] -> [*]
# Records an error found at position `where`, unless one already was.
word fail_at
    failed? if drop 2drop ret end
    err_pos swap ! err_len swap ! err_msg swap !
end

#fail [*, addr | len] -> [*]
# Records an error at the current position.
word fail peek drop pos @ fail_at end

# ── Variables ─────────────────────────────────────────────────

#lookup [*, addr, len | where] -> [* | value]
# The variable's value; `where` is the name's position, for the error.
word lookup
    -rot names @ -rot intern_find nip     # where id
    dup 0 < if drop "unknown variable" rot fail_at 0 ret end
    nip
    values @ swap hm_get drop nip
end

#assign [*, addr, len | value] -> [*]
word assign
    -rot names @ -rot intern nip          # value id
    values @ swap rot hm_set values swap !
end

#list_vars [*] -> [*]
# Prints each variable, in the order they were first assigned.
word list_vars
    names @ intern_count 0 == if "no variables" puts ret end
    0 while dup names @ intern_count < do
        names @ over intern_str write_buf " = " write_buf
        values @ over hm_get drop nip puti cr
        1 +
    end drop
end

# ── The grammar ───────────────────────────────────────────────

#atom [*] -> [* | value]
# atom := number | name | '(' expr ')'
word atom
    failed? if 0 ret end
    peek
    dup is_digit? if drop scan_number ret end
    dup is_alpha? over '_' == or if drop pos @ scan_name rot lookup ret end
    '(' == if
        advance expr
        peek ')' == if advance else "expected ')'" fail end
        ret
    end
    "expected a number, a name or '('" fail 0
end

#unary [*] -> [* | value]
# unary := '-' unary | power
word unary
    peek '-' == if advance unary neg ret end
    power
end

#power [*] -> [* | value]
# power := atom ('^' unary)?    (so 2^3^2 is 2^9)
word power
    atom
    peek '^' == if
        pos @ advance unary              # base where exp
        dup 0 < if
            drop "negative exponent" rot fail_at ret
        end
        nip ipow
    end
end

#term [*] -> [* | value]
# term := unary (('*' | '/' | '%') unary)*
word term
    unary
    begin
        failed? if break end
        peek
        dup '*' == if drop advance unary * continue end
        dup '/' == over '%' == or if
            pos @ swap advance unary     # lhs where op rhs
            dup 0 == if
                2drop "division by zero" rot fail_at
            else
                swap '/' == if nip / else nip % end
            end
            continue
        end
        drop break
    again
end

#expr [*] -> [* | value]
# expr := term (('+' | '-') term)*
word expr
    term
    begin
        failed? if break end
        peek
        dup '+' == if drop advance term + continue end
        dup '-' == if drop advance term - continue end
        drop break
    again
end

# ── Statements ────────────────────────────────────────────────

#statement [*] -> [*]
# NAME = EXPR, `vars`, or an expression; prints the result or the error.
word statement
    peek is_alpha? if
        pos @ scan_name                  # start name
        2dup "vars" streq peek 0 == and if 2drop drop list_vars ret end
        peek '=' == if
            advance rot drop             # name
            expr
            peek 0 != if "unexpected text" fail end
            failed? if drop 2drop ret end
            assign ret
        end
        2drop pos swap !                 # not an assignment: read it again
    end
    expr
    peek 0 != if "unexpected text" fail end
    failed? if drop ret end
    puti cr
end

#show_error [*] -> [*]
# A caret under the place of the error, then the message.
word show_error
    PROMPT_LEN err_pos @ + for 32 putc end
    "^ " write_buf err_msg @ err_len @ puts
end

#run_line [*, addr | len] -> [*]
word run_line
    "calc> " write_buf 2dup puts
    src_len swap ! src swap !
    pos 0 ! err_msg 0 !
    peek dup 0 == swap '#' == or if ret end    # empty, or a comment
    statement
    failed? if show_error end
end

word main
    intern_new names swap !
    16 hm_new values swap !
    0 4096 br_new
    while dup br_line do run_line end
    2drop br_free
    values @ hm_free
    names @ intern_free
    0
end
