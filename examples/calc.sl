# calc - an infix calculator with variables, reading one line at a time
#
#   l2 run examples/calc.sl                      # type expressions; Ctrl-D ends
#   l2 run examples/calc.sl < examples/calc.stdin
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
# A word may call one defined further down (atom calls expr for a
# parenthesized group).  The line, the position in it and the first error are
# a struct, `Calc`; after an error the remaining words return at once with a
# dummy 0.
#
# docs/projects/calc.md builds this program step by step.

import stdlib.sl
import bufio.sl
import hashmap.sl
import intern.sl
import math.sl
import str.sl

const PROMPT "calc> "

struct Calc
    field src str           # the line that is read
    field pos int           # the next byte of it
    field error str         # what is wrong, "" for nothing
    field error_at int      # and where
    field names ptr         # an intern table: a variable's name -> its number
    field values ptr        # a hashmap: that number -> the value
end

#calc_new [*] -> [* | c:Calc]
word calc_new
    Calc.size halloc
    let c:Calc in
        c Calc.size memzero
        intern_new c.names! 16 hm_new c.values!
        c
    end
end

#calc_free [* | c:Calc] -> [*]
word calc_free
    let c:Calc in c.names@ intern_free c.values@ hm_free c hfree end
end

# ── Reading the line ──────────────────────────────────────────

#cur [* | c:Calc] -> [* | byte:int]
# The byte at pos, 0 at the end of the line.
word cur
    let c:Calc in
        c.src@ let s:str in c.pos@ s.len < if s.ptr c.pos@ + u8@ else 0 end end
    end
end

#advance [* | c:Calc] -> [*]
word advance let c:Calc in c.pos@ 1 + c.pos! end end

#peek [* | c:Calc] -> [* | byte:int]
# The next byte that is not a space, which is not taken yet.
word peek
    let c in
        while c cur is_space? do c advance end
        c cur
    end
end

#name_byte? [* | byte:int] -> [* | flag:flag]
word name_byte? dup is_alnum? swap '_' == or end

#scan_name [* | c:Calc] -> [*, addr:ptr | len:int]
# The name at pos (letters, digits, _), taken; a view of the line.
word scan_name
    let c:Calc in
        c.pos@
        let from in
            while c cur name_byte? do c advance end
            c.src@ drop from + c.pos@ from -
        end
    end
end

#scan_number [* | c:Calc] -> [* | n:int]
# The decimal number at pos, taken.
word scan_number
    let c:Calc in
        c.pos@
        let from in
            while c cur is_digit? do c advance end
            c.src@ drop from + c.pos@ from - parse_int
            not if c "the number is too large" from fail_at end
        end
    end
end

# ── Errors ────────────────────────────────────────────────────

#failed? [* | c:Calc] -> [* | flag:flag]
word failed? let c:Calc in c.error@ nip 0 != end end

#fail_at [*, c:Calc, msg:ptr, msg_len:int | at:int] -> [*]
# Records an error found at the position AT, unless one already was.
word fail_at
    let c:Calc msg:str at in
        c failed? if ret end
        msg c.error! at c.error_at!
    end
end

#fail [*, c:Calc, msg:ptr | msg_len:int] -> [*]
# Records an error at what comes next.
word fail
    let c:Calc msg:str in
        c peek drop
        c msg c.pos@ fail_at
    end
end

# ── Variables ─────────────────────────────────────────────────

#lookup [*, c:Calc, name:ptr, name_len:int | at:int] -> [* | value:int]
# The variable's value; AT is where the name stands, for the error.
word lookup
    let c:Calc name:str at in
        c.names@ name intern_find nip
        let id in
            id 0 < if c "unknown variable" at fail_at 0 ret end
            c.values@ id hm_get drop nip
        end
    end
end

#assign [*, c:Calc, name:ptr, name_len:int | value:int] -> [*]
word assign
    let c:Calc name:str value in
        c.names@ name intern nip
        let id in c.values@ id value hm_set c.values! end
    end
end

#list_vars [* | c:Calc] -> [*]
# Prints each variable, in the order they were first assigned.
word list_vars
    let c:Calc in
        c.names@ intern_len
        let n in
            n 0 == if "no variables" puts end
            n for id in
                c.names@ id intern_str write_buf " = " write_buf
                c.values@ id hm_get drop nip puti cr
            end
        end
    end
end

# ── The grammar ───────────────────────────────────────────────

#atom [* | c:Calc] -> [* | value:int]
# atom := number | name | '(' expr ')'
word atom
    let c:Calc in
        c failed? if 0 ret end
        c peek
        let b in
            b is_digit? if c scan_number
            elif b is_alpha? b '_' == or if
                c.pos@ let at in c c scan_name at lookup end
            elif b '(' == if
                c advance c expr
                c peek ')' == if c advance else c "expected ')'" fail end
            else
                c "expected a number, a name or '('" fail 0
            end
        end
    end
end

#power [* | c:Calc] -> [* | value:int]
# power := atom ('^' unary)?    (so 2^3^2 is 2^9)
word power
    let c:Calc in
        c atom
        c peek '^' == if
            c.pos@ c advance c unary
            let base at exp in
                exp 0 < if c "negative exponent" at fail_at 0
                else base exp ipow
                end
            end
        end
    end
end

#unary [* | c:Calc] -> [* | value:int]
# unary := '-' unary | power
word unary
    let c in
        c peek '-' == if c advance c unary neg else c power end
    end
end

#divide [*, c:Calc, a:int, b:int, op:byte | at:int] -> [* | value:int]
# a / b or a % b; the operator stands at AT.
word divide
    let c a b op at in
        b 0 == if c "division by zero" at fail_at 0
        elif b -1 == if op '/' == if a neg else 0 end    # (the lowest number / -1 has no answer)
        elif op '/' == if a b /
        else a b %
        end
    end
end

#term [* | c:Calc] -> [* | value:int]
# term := unary (('*' | '/' | '%') unary)*
word term
    let c:Calc in
        c unary
        begin
            c peek c.pos@
            let left op at in
                op '*' == if c advance left c unary *
                elif op '/' == op '%' == or if c advance c left c unary op at divide
                else left break
                end
            end
        again
    end
end

#expr [* | c:Calc] -> [* | value:int]
# expr := term (('+' | '-') term)*
word expr
    let c in
        c term
        begin
            c peek
            let left op in
                op '+' == if c advance left c term +
                elif op '-' == if c advance left c term -
                else left break
                end
            end
        again
    end
end

# ── Statements ────────────────────────────────────────────────

#whole [* | c:Calc] -> [* | value:int]
# An expression with nothing after it.
word whole
    let c in
        c expr
        c peek if c "unexpected text" fail end
    end
end

#assignment? [* | c:Calc] -> [*, name:ptr, name_len:int | flag:flag]
# Whether the line begins with NAME = (taken then).
word assignment?
    let c:Calc in
        c peek is_digit? if "" 0 ret end
        c.pos@
        let from in
            c scan_name
            let name:str in
                name.len c peek '=' == and if c advance name 1 ret end
                from c.pos!                     # no: it is read again
                "" 0
            end
        end
    end
end

#statement [* | c:Calc] -> [*]
# NAME = EXPR, `vars`, or an expression, whose value is printed.
word statement
    let c:Calc in
        c.src@ trim "vars" streq if c list_vars ret end
        c assignment?
        let name:str assigns in
            c whole
            let value in
                c failed? if ret end
                assigns if c name value assign else value puti cr end
            end
        end
    end
end

#show_error [* | c:Calc] -> [*]
# A caret under the place of the error, then the message.
word show_error
    let c:Calc in
        PROMPT nip c.error_at@ + for ' ' putc end
        "^ " write_buf c.error@ puts
    end
end

#run_line [*, c:Calc, line:ptr | len:int] -> [*]
word run_line
    let c:Calc line:str in
        PROMPT write_buf line puts
        line c.src! 0 c.pos! "" c.error!
        c peek dup 0 == swap '#' == or if ret end    # empty, or a comment
        c statement
        c failed? if c show_error end
    end
end

word main
    calc_new 0 4096 br_new
    let c reader in
        while reader br_line do c -rot run_line end
        2drop
        reader br_free
        c calc_free
    end
    0
end
