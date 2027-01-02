# tools/fmt/layout.sl: the L2 source formatter (`l2 fmt`, tools/fmt/main.sl)
#
#   text_addr text_len l2fmt_format     # -> formatted_addr formatted_len
#   argc-style use: l2fmt_main          # the command line of tools/fmt/main.sl
#
# What it changes, and nothing else:
# - indentation: 4 spaces for each line whose blocks are still open (the
#   blocks a line opens are one level).  A block is a definition (`word
#   ... end`, `macro ... ;`, `struct`/`cstruct`/`cunion ... end`, enum.sl's
#   `enum`/`bits`/`variant ... end` at the top level, `{ ... }`)
#   or a control structure (`if`, `for`, `while`, `begin ... again`,
#   `let`, `match`, arr.sl's loops, the test library's `test`,
#   `test-each`, `property` and fixtures, a word the text makes a block
#   opener or defines with `block-word` ... `end`); `else`, `elif`, a closer and a `do` that start a
#   line sit at the level of their block's opening line; a match clause's
#   body is one level in from its `[PATTERN] =>`.  The first `if` after an
#   `elif` in its block (blocks in the condition between them have their
#   own) continues the chain, which one `end` closes; an `if` after an
#   `else` is a block of its own.  `T{ ... }` and a const's `[ ... ]` are blocks too.
# - spacing: runs of spaces and tabs between tokens become one space; the
#   spaces before a trailing comment are kept (at least one); trailing
#   spaces go; the file ends with one newline.
# - a page of html.sl (`page NAME(...)` to the `end` below it), a query of
#   sqlite/tables.sl and a language of highlight.sl: its text is left as it is.
# - effects (`#name [a, b | c] -> [d]`): one space around `->` and
#   after each comma, single spaces elsewhere.
# Strings, character literals, backtick quotations (also over several
# lines, the spaces ending their lines included) and :asm bodies are left
# exactly as they are, so the tokens of a file never change.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import errno.sl
import diff.sl
import ../shared/effects.sl
import ../shared/whole.sl
import lang/short_circuit.sl
import lang/is.sl

global __lf_quote              # the closing byte of a quotation open at a line's end (0: none)
global __lf_stack:List(int)    # the open blocks: what closes each ('e' end, 'S' a struct's, 'R' a routes' or table's, ';', '}', ')', ']' an is?'s, 'F' a `T{`, 'L' a list in one or a const's; 'M' a match, 'C' its clause, 'b' a begin)
global __lf_from:List(int)     # the line each opened on (a line opening several is one level)
global __lf_asm                # 1 inside an :asm body (until its `}`), 2 between an :asm word's name and its `{`
global __lf_pieces:List(int)   # a line's pieces: kind (0 a token, 1 a quotation's text), offset, length
global __lf_out                # the formatted text
global __lf_loops              # 1 when `range` opens a block (the text defines no word of the name)
global __lf_try                # 1 when except.sl's `try` opens a block, `catch` and `finally` sit as else (the
                               # text names except.sl, or taskgroup.sl, which imports it, and
                               # defines no word try)
global __lf_quot               # 1 when quot.sl's `q(` opens a block its `)` closes (the text defines no word q)
global __lf_extra:List(str)    # more words opening blocks: test.sl's, and those the text registers
global __lf_closers:List(str)  # the text's block words (block-word): those that close a block as `again` does,
global __lf_mids:List(str)     # those that go on with one as `else` and `do` do,
global __lf_chains:List(str)   # those that do as `elif` does,
global __lf_thens:List(str)    # and the words after their conditions
global __lf_derive             # the line of a derive whose `for` was not read, plus 1
global __lf_page               # in a page (html.sl), a query (sqlite/tables.sl) or a language (highlight.sl), whose text stays as it is: 1 in
                               # its first line, whose ( ) may go on over lines, 2 after it (0: not in one)
global __lf_texts              # the words that start one: 1 page, 2 query, 4 language (the text defines no word of the name)
global __lf_page_col           # the column it starts at, where its `end` is
global __lf_page_open          # how many ( are open in its first line
global __lf_named              # 1 after a token whose next one is a name (word, block-opener): not tracked
global __lf_is                 # 1 after an is? (is.sl), whose [ opens a block its ] closes
global __lf_const              # 1 after a const's name, whose `[` or `T{` may go on over lines
global __lf_lineno             # the line being formatted
global __lf_elif:List(int)     # the depths at which an elif waits for the if continuing its chain

# ---------------------------------------------------------------------------
#  Bytes and text
# ---------------------------------------------------------------------------

# Whitespace as the compiler has it: space, \t, \n, \v, \f and \r.
[* | byte:int] -> [* | bool]
word __lf_ws? is? [32 | 9..13] end

# A space or a tab.
[* | byte:int] -> [* | bool]
word __lf_blank? is? [32 | 9] end

# Without its trailing whitespace.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __lf_rstrip
    while dup 0 > and-if 2dup + 1 - u8@ __lf_ws? end do 1 - end
end

# Without its leading spaces and tabs.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __lf_lstrip_blank
    while dup 0 > and-if over u8@ __lf_blank? end do 1 - swap 1 + swap end
end

# Without its trailing spaces and tabs.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __lf_rstrip_blank
    while dup 0 > and-if 2dup + 1 - u8@ __lf_blank? end do 1 - end
end

# Without whitespace at either end.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __lf_strip
    __lf_rstrip
    while dup 0 > and-if over u8@ __lf_ws? end do 1 - swap 1 + swap end
end

# The last index of needle in hay, or -1.
[*, hay:ptr, hay_len:int, needle:ptr | needle_len:int] -> [* | index:int]
word __lf_rfind
    let h hn nd nn in
        hn nn -
        while dup 0 >= do
            dup h + nd nn memcmp 0 == if ret end
            1 -
        end
        drop -1
    end
end

[*, addr:ptr, len:int | byte:int] -> [* | bool]
word __lf_has_byte? index_of_byte 0 >= end

# ---------------------------------------------------------------------------
#  A line's pieces
# ---------------------------------------------------------------------------

# The index of the byte closing a string ('"', with backslash escapes) or
# a quotation ('`') from i on, or -1.
[*, addr:ptr, len:int, i:int | quote:int] -> [* | index:int]
word __lf_closing
    let a n i q in
        while i n < do
            a i + u8@ q == if i ret end
            # (34 a double quote, 92 a backslash: written as numbers, so
            # that the formatter's own text has no quotations in it)
            q 34 == a i + u8@ 92 == and if 2 i+! else 1 i+! end
        end
        -1
    end
end

[*, kind:int, offset:any | len:int] -> [*]
word __lf_piece
    let k o l in
        __lf_pieces@ k da_push o da_push l da_push __lf_pieces!
    end
end

[*] -> [* | n:int]
word __lf_npieces __lf_pieces@ da_len 3 / end

[* | i:int] -> [* | kind:any]
word __lf_kind 3 * __lf_pieces@ swap da_get end

# Piece i of the line at addr.
[*, line:ptr | i:int] -> [*, addr:ptr | len:int]
word __lf_text
    3 * let a i in
        a __lf_pieces@ i 1 + da_get + __lf_pieces@ i 2 + da_get
    end
end

# The length of the character literal at i ('x' 3, '\n' 4, '\x1b' 6, '\u{41}'),
# or 0.
[*, addr:ptr, len:int | i:int] -> [* | n:int]
word __lf_char_len
    let a n i in
        i 2 + n < if a i + 2 + u8@ 39 == if 3 ret end end
        i 3 + n < if a i + 1 + u8@ 92 == a i + 3 + u8@ 39 == and if 4 ret end end
        i 5 + n < and-if a i + 1 + u8@ 92 == a i + 2 + u8@ is? ['x' | 'u'] and end if
            i 5 +
            let j in
                while j n < and-if a j + u8@ 39 != j i - 12 < and end do 1 j+! end
                j n < if a j + u8@ 39 == if j 1 + i - ret end end
            end
        end
        0
    end
end

[* | c:int] -> [* | bool]
word __lf_bracket? let c in c is? ['[' | '(' | '{'] end end

# The line's pieces (in __lf_pieces): its code tokens and quotations' text,
# and the offset of its trailing comment (to the end of the line), or -1.
# A quotation open at the end of the line stays open (__lf_quote).
[*, addr:ptr | len:int] -> [* | comment:any]
word __lf_split
    __lf_pieces@ dup if da_free else drop end
    32 da_new __lf_pieces!
    0
    let a n i in
        while i n < do
            __lf_quote @ if
                a n i __lf_quote @ __lf_closing
                dup 0 < if
                    drop 1 i n i - __lf_piece -1 ret
                end
                let j in
                    1 i j 1 + i - __lf_piece
                    0 __lf_quote!
                    j 1 + i!
                end
                continue
            end
            a i + u8@ __lf_ws? if
                1 i+! continue
            end
            a i + u8@ '#' == if i ret end
            # (a token runs to whitespace; a string or quotation starting
            # inside it is part of it)
            i
            let start in
                # (a character literal: '"' and '`' start no string)
                a i + u8@ 39 == if a n i __lf_char_len i+! end
                while i n < and-if a i + u8@ __lf_ws? not end do
                    # (a character literal right after a bracket, or the second of a range:
                    # ['"' | '['..'`'])
                    i start > and-if a i + u8@ 39 == a i + 1 - u8@ dup __lf_bracket? swap '.' == or and end if
                        a n i __lf_char_len dup if i+! continue end drop
                    end
                    # (a double quote, 34, or a backtick, 96)
                    a i + u8@ is? [34 | 96] if
                        a n i 1 + a i + u8@ __lf_closing
                        dup 0 < if
                            drop a i + u8@ __lf_quote!
                            0 start n start - __lf_piece -1 ret
                        end
                        i!
                    end
                    1 i+!
                end
                0 start i start - __lf_piece
            end
        end
        -1
    end
end

# ---------------------------------------------------------------------------
#  Blocks
# ---------------------------------------------------------------------------

[* | closer:int] -> [*]
word __lf_push
    __lf_stack@ swap da_push __lf_stack!
    __lf_from __lf_from@ __lf_lineno @ da_push !
end

# The innermost block closed.
[*] -> [*]
word __lf_pop
    __lf_stack@ da_pop drop drop
    __lf_from@ da_pop drop drop
end

# The indentation level inside the outermost depth blocks: the lines that
# opened them (blocks opened on one line are one level).
[* | depth:int] -> [* | level:any]
word __lf_level
    0 let d n in
        d for i in
            i 0 == or-if __lf_from@ i da_get __lf_from@ i 1 - da_get != end
            if 1 n+! end
        end
        n
    end
end

# The level of the line that opened the innermost block (where its closer,
# else or do sits when it starts a line).
[*] -> [* | level:any]
word __lf_open_level
    __lf_depth 1 -
    let k in
        while k 0 > and-if __lf_from@ k 1 - da_get __lf_from@ k da_get == end do -1 k+! end
        k __lf_level
    end
end

[*] -> [* | n:int]
word __lf_depth __lf_stack@ da_len end

# The innermost block closed, when that closes it.
[* | closer:int] -> [*]
word __lf_pop_if
    __lf_depth 0 == if drop ret end
    __lf_stack@ __lf_depth 1 - da_get == if __lf_pop end
end

# In a struct or a format.
[*] -> [* | bool]
word __lf_in_fields?
    __lf_depth for i in __lf_stack@ i da_get is? ['S' | 'R'] if 1 ret end end
    0
end

# A token opening a block that `end` (or `again`) closes.
[*, addr:ptr | len:int] -> [* | bool]
word __lf_opener?
    let a n in
        a n is? [
            "word" | "if" | "for" | "while" | "begin" | "let" | "defer" | "arena-scope" | "task-group" |
            "task-group-ms" | "and-if" | "or-if" | "match" | "struct" | "cstruct" | "cunion" |
            # (the stdlib's: lang/foreach.sl, lang/during.sl)
            "foreach" | "during"
        ]
        __lf_loops @ if a n "range" streq or end
        __lf_try @ if a n "try" streq or end
        # (test.sl's blocks, a text's own block-opener words)
        dup not if drop __lf_extra@ a n strlist_contains? end
    end
end

# end.
[*, addr:ptr | len:int] -> [* | bool]
word __lf_end? "end" streq end

# An `end`: it closes the innermost block (an elif chain's one), a match's
# clause with the match.
[*] -> [*]
word __lf_end
    __lf_depth 0 == if ret end
    __lf_stack@ __lf_depth 1 - da_get
    let top in
        top 'C' == if
            __lf_pop
            __lf_top 'M' == if __lf_pop end
            ret
        end
        top is? ['M' | 'b' | 'P' | 'e' | 'S' | 'R'] if __lf_pop end
    end
end

# The innermost block's closer (0: none).
[*] -> [* | closer:any]
word __lf_top __lf_depth 0 == if 0 ret end __lf_stack@ __lf_depth 1 - da_get end

# A line in a match's clause starting the next clause (`[PATTERN] ... =>`)
# or with the match's `end`: the clause's body ends before it.
[* | line:ptr] -> [*]
word __lf_clause_start
    let la in
        __lf_top 'C' != if ret end
        0
        while dup __lf_npieces < and-if dup __lf_kind 0 != end do 1 + end
        dup __lf_npieces >= if drop ret end
        la over __lf_text
        let f t tn in
            t tn __lf_end? if __lf_pop ret end
            t u8@ '[' != if ret end
            f
            while dup __lf_npieces < do
                dup __lf_kind 0 == if
                    la over __lf_text 2dup "=>" streq -rot "when" streq or if drop __lf_pop ret end
                end
                1 +
            end
            drop
        end
    end
end

[*, addr:ptr | len:int] -> [* | bool]
word __lf_closer? 2dup __lf_end? if 2drop 1 ret end 2dup "again" streq if 2drop 1 ret end __lf_closers@ -rot strlist_contains? end

# The depth at which the innermost elif waits for the if continuing its
# chain, 0 when none does (one whose block closed waits no more).
[*] -> [* | depth:any]
word __lf_elif_wait
    while __lf_elif@ da_len 0 > and-if __lf_elif@ da_last __lf_depth > end do
        __lf_elif@ da_pop drop drop
    end
    __lf_elif@ da_last
end

# Whether an elif waits at the innermost block's level, which is taken:
# an if there continues its chain, an end there closes it.
[*] -> [* | bool]
word __lf_elif_take
    __lf_depth 0 == if 0 ret end
    __lf_elif_wait __lf_depth != if 0 ret end
    __lf_elif@ da_pop drop drop 1
end

# A struct's name may start with it.
[* | addr:ptr] -> [* | bool]
word __lf_type_start? u8@ let c in c 'A' >= c 'Z' <= and c 'a' >= c 'z' <= and or c '_' == or end end

# The blocks the token opens or closes (a definition's name, the word
# after block-opener, and what an enum, bits or variant lists are names:
# they open nothing).
[*, addr:ptr | len:int] -> [*]
word __lf_track
    let a n in
        __lf_named @ if 0 __lf_named! ret end
        # (fill.sl's `T{ ... }`, and the lists in it and of a const)
        __lf_const @ 0 __lf_const! __lf_top is? ['F' | 'L'] or if
            a u8@ '[' == if a n + 1 - u8@ ']' != if 'L' __lf_push end ret end
        end
        __lf_top 'L' == if a n + 1 - u8@ ']' == if __lf_pop ret end end
        a n "const" streq __lf_top is? [0 | 'P'] and if 1 __lf_const! 1 __lf_named! ret end
        n 1 > and-if a n + 1 - u8@ '{' == a __lf_type_start? and end if 'F' __lf_push ret end
        __lf_top 'F' == if a n "}" streq if __lf_pop ret end end
        # (a block word's or a modifier's definition: to its `;`, nothing in it is a block)
        __lf_top 'W' == if a n ";" streq if __lf_pop end ret end
        a n is? ["block-word" | "modifier-word"] __lf_top is? [0 | 'P'] and if 'W' __lf_push 1 __lf_named! ret end
        __lf_is @ 0 __lf_is! if a n "[" streq if ']' __lf_push ret end end
        __lf_top ']' == if a n + 1 - u8@ ']' == if __lf_pop end ret end
        a n "is?" streq if 1 __lf_is! ret end
        __lf_top 'N' == if a n __lf_end? if __lf_pop end ret end
        # (enum.sl's forms, at the top level: a word of that name opens none)
        __lf_top 0 == __lf_top 'P' == or if
            a n is? ["enum" | "bits" | "variant"] if 'N' __lf_push 1 __lf_named! ret end
        end
        a n is? ["word" | "block-opener" | "_block-opener"] if 1 __lf_named! end
        # (derive.sl's `derive eq for Point`, at the top level: a name after it)
        a n "derive" streq __lf_top is? [0 | 'P'] and if __lf_lineno @ 1 + __lf_derive! ret end
        a n "for" streq __lf_derive @ __lf_lineno @ 1 + == and if 0 __lf_derive! 1 __lf_named! ret end
        # (an elif: the first if after it in its block, the blocks of the
        # condition between them closed, continues its chain, opening no
        # block: the chain's end closes the first if's)
        a n "elif" streq __lf_chains@ a n strlist_contains? or if
            __lf_depth if __lf_elif __lf_elif@ __lf_depth da_push ! end ret
        end
        a n "if" streq __lf_thens@ a n strlist_contains? or if __lf_elif_take if ret end end
        a n "match" streq if 'M' __lf_push ret end
        # (a private block, at the top level: its definitions one level in)
        a n "private" streq __lf_depth 0 == and if 'P' __lf_push ret end
        # (format.sl's block: lines of fields)
        a n "format" streq __lf_top is? [0 | 'P'] and if 'S' __lf_push 1 __lf_named! ret end
        # (web/routes.sl's: lines of tokens, whose columns stay)
        a n "routes" streq __lf_top is? [0 | 'P'] and if 'R' __lf_push 1 __lf_named! ret end
        # (sqlite/tables.sl's: the same)
        a n "table" streq __lf_top is? [0 | 'P'] and if 'R' __lf_push 1 __lf_named! ret end
        # (peg.sl's: definitions, the L2 code in { } has blocks)
        a n "grammar" streq __lf_top is? [0 | 'P'] and if 'e' __lf_push 1 __lf_named! ret end
        # (template.sl's block: the same)
        a n "template" streq __lf_top is? [0 | 'P'] and if 'P' __lf_push 1 __lf_named! ret end
        # (static-assert CODE "message" end, at the top level: after a
        # condition in a definition it is a word)
        a n "static-assert" streq __lf_top is? [0 | 'P'] and if 'e' __lf_push ret end
        # (a begin's block closes with again: the compiler counts no `end` for it)
        a n "begin" streq if 'b' __lf_push ret end
        # (in a struct a field may be called as anything, and in a format, its
        # clauses and ifs too)
        a n is? ["field" | "cfield"] and-if __lf_in_fields? end if 1 __lf_named! ret end
        a n is? ["struct" | "cstruct" | "cunion"] if 'S' __lf_push ret end
        a n __lf_opener? if 'e' __lf_push ret end
        a n "macro" streq if ';' __lf_push ret end
        a n "{" streq
        n 1 > if a n + 1 - u8@ '{' == a n + 2 - u8@ ')' == and or end
        if '}' __lf_push ret end
        __lf_quot @ if
            a n "q(" streq if ')' __lf_push ret end
            a n ")" streq if ')' __lf_pop_if ret end
        end
        a n "=>" streq if __lf_top 'M' == if 'C' __lf_push end ret end
        a n __lf_end? if __lf_elif_take drop __lf_end ret end
        a n "again" streq __lf_closers@ a n strlist_contains? or if __lf_top is? ['b' | 'e'] if __lf_pop end ret end
        a n ";" streq if ';' __lf_pop_if ret end
        a n "}" streq n 1 > a u8@ '}' == and or if '}' __lf_pop_if end
    end
end

# ---------------------------------------------------------------------------
#  Formatting
# ---------------------------------------------------------------------------

# A line of the output.
[*, addr:ptr | len:int] -> [*]
word __lf_line
    __lf_out @ -rot strbuf_append 10 strbuf_append_char drop
end

# After `:asm` (token i of the line), or on a later line of its head: the
# body's start, when the line opens it and does not close it (its tokens
# from there joined by spaces hold a `{` with no `}` after it); without a
# `{` the head (a declaration of operands over several lines) goes on.
[*, line:ptr | i:int] -> [*]
word __lf_asm_start
    let a i in
        64 strbuf_new
        let sb in
            i
            while dup __lf_npieces < do
                dup __lf_kind 0 == if
                    sb strbuf_len 0 > if sb 32 strbuf_append_char drop end
                    sb a 2 pick __lf_text strbuf_append drop
                end
                1 +
            end
            drop
            sb strbuf_data sb strbuf_len
            let s sn in
                s sn '{' index_of_byte
                dup 0 < if drop 2 __lf_asm! else
                    let b in
                        s b + 1 + sn b - 1 - '}' __lf_has_byte? not __lf_asm!
                    end
                end
            end
            sb strbuf_free
        end
    end
end

# A line's first token that is not of an :asm word's head: a definition's.
[*, addr:ptr | len:int] -> [* | bool]
word __lf_head_ends?
    let t tn in
        t tn is? ["word" | "end" | "inline" | ":asm" | "import"]
    end
end

# Whether a line of an :asm body has a `}` before any `;` (a comment), not
# counting what is in quotes ("}" in a db is data).
[*, addr:ptr | len:int] -> [* | bool]
word __lf_asm_closes?
    0 0
    let a n q i in
        while i n < do
            a i + u8@
            let c in
                q if
                    c q == if 0 q! end
                else
                    c is? ['"' | '\'' | '`'] if c q! end
                    c ';' == if 0 ret end
                    c '}' == if 1 ret end
                end
            end
            1 i+!
        end
        0
    end
end

# One line of the input formatted (the blocks it opens and closes
# tracked).
[*, addr:ptr | len:int] -> [*]
word __lf_format_line
    let ra rn in
        # (inside an :asm body: as it is; a `}` before any `;`, or at the
        # line's start, ends it)
        __lf_asm @ 1 == if
            ra rn __lf_rstrip __lf_line
            ra rn __lf_asm_closes?
            ra rn __lf_strip dup 0 > if drop u8@ '}' == else 2drop 0 end
            or if 0 __lf_asm! end
            ret
        end
        # (the rest of a quotation over several lines: as it is)
        __lf_quote @ if
            ra rn __lf_split drop
            # (its spaces at the end are the quotation's while it goes on)
            __lf_quote @ if ra rn else ra rn __lf_rstrip end __lf_line
            0
            while dup __lf_npieces < do
                dup __lf_kind 0 == if dup ra swap __lf_text __lf_track end
                1 +
            end
            drop ret
        end
        ra rn __lf_strip nip 0 == if "" __lf_line ret end
        ra rn __lf_lstrip_blank
        2dup __lf_split
        2 pick __lf_clause_start
        -1 __lf_depth __lf_level
        let la ln cm first level in
            # (the first token: a closer, else, elif, a `do` or `=>` in a
            # block, or `;` or `}` sits at the level of its block's opening
            # line)
            0
            while dup __lf_npieces < and-if dup __lf_kind 0 != end do 1 + end
            dup __lf_npieces < if first! else drop end
            first 0 >= if
                la first __lf_text
                let t tn in
                    __lf_top 'W' != if
                        t tn __lf_closer? t tn "else" streq or t tn "elif" streq or
                        __lf_chains@ t tn strlist_contains? or __lf_mids@ t tn strlist_contains? __lf_extra@ t tn strlist_contains? not and or
                        __lf_try @ if t tn "catch" streq or t tn "finally" streq or end
                        t tn "do" streq __lf_depth 0 > and or
                        t tn ";" streq or t tn "}" streq or
                        __lf_quot @ if t tn ")" streq __lf_top ')' == and or end
                        t tn "]" streq __lf_top is? [']' | 'L'] and or
                        t tn "=>" streq __lf_depth 0 > and __lf_top 'M' != and or
                    else 0 end
                    if __lf_depth 0 > if __lf_open_level level! end end
                    # (an :asm word's head going on: one level in, but its `{`)
                    __lf_asm @ 2 == if
                        t tn __lf_head_ends? if 0 __lf_asm! elif t u8@ '{' != if 1 level+! end
                    end
                end
            end
            # (the pieces joined by one space, the comment after the spaces
            # it had: at least one)
            ln level 4 * + 16 + strbuf_new
            let sb in
                level 4 * for sb 32 strbuf_append_char drop end
                0
                while dup __lf_npieces < do
                    dup 0 > if
                        __lf_top 'R' == if la over __lf_text drop la 2 pick 1 - __lf_text + - else 1 end
                        for sb 32 strbuf_append_char drop end
                    end
                    sb la 2 pick __lf_text strbuf_append drop
                    1 +
                end
                drop
                cm 0 >= if
                    la cm + ln cm -
                    let ca cn in
                        __lf_npieces 0 > if
                            ra rn __lf_rstrip ca cn __lf_rfind
                            dup 0 < if drop rn 1 - end
                            dup 0 < if drop 0 end
                            ra swap
                            let ga gn in
                                gn ga gn __lf_rstrip_blank nip -
                                dup 1 < if drop 1 end
                                for sb 32 strbuf_append_char drop end
                            end
                            sb ca cn __lf_rstrip strbuf_append drop
                        else
                            sb ca cn __lf_rstrip strbuf_append drop
                        end
                    end
                end
                sb strbuf_data sb strbuf_len __lf_quote @ not if __lf_rstrip end __lf_line
                sb strbuf_free
            end
            # (the blocks this line opens and closes)
            0
            let i in
                __lf_asm @ 2 == first 0 >= and if
                    la first __lf_asm_start
                    __lf_npieces i!
                end
                while i __lf_npieces < do
                    i __lf_kind 0 == if
                        la i __lf_text
                        let t tn in
                            t tn ":asm" streq if
                                # (`:asm NAME { ... } ;`: the body is not L2)
                                la i __lf_asm_start
                                __lf_npieces i!
                            else
                                t tn __lf_track
                            end
                        end
                    end
                    1 i+!
                end
            end
        end
    end
end

# The text with its line ends made newlines (\r\n and \r), as Python reads
# a text file: a new string.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __lf_universal
    let a n in
        n 1 + strbuf_new 0
        let sb i in
            while i n < do
                a i + u8@ 13 == if
                    sb 10 strbuf_append_char drop
                    i 1 + n < if a i + 1 + u8@ 10 == if 1 i+! end end
                else
                    sb a i + u8@ strbuf_append_char drop
                end
                1 i+!
            end
            sb strbuf_detach
        end
    end
end

global __lf_eff_end     # where the effect above a word ends that a line began

# A line of an effect above a word, `[*, int | int] -> [* | int]`: single spaces, one
# before `->` and one after; one over several lines keeps them, each but the
# first a column further in.
[*, text:ptr, text_len:int, line:ptr | len:int] -> [* | done:int]
word __lf_effect_line
    let a n la ln in
        la ln __lf_strip
        let s m in
            s __lf_eff_end@ < if
                m if __lf_depth __lf_level 4 * 1 + s m __lf_eff_out else "" __lf_line end 1 ret
            end
            m 0 == __lf_asm @ or __lf_quote @ or if 0 ret end
            s u8@ '[' != if 0 ret end
            a n s a - _ll_effect_at
            let stop in
                stop 0 < if 0 ret end
                # (the rest of its last line: nothing, or a comment)
                stop
                while dup n < and-if a over + u8@ is? [32 | 9] end do 1 + end
                dup n < if a swap + u8@ is? [10 | '#'] else drop 1 end not if 0 ret end
                __lf_depth __lf_level 4 *
                let by in
                    a stop + s m + <= if
                        s a stop + s - _ll_one_line
                        let ea en in
                            ea en a stop + s m + a stop + - str_cat
                            let ta tn in by ta tn __lf_eff_out ta tn str_free end
                            ea en str_free
                        end
                    else
                        a stop + __lf_eff_end!
                        by s m __lf_eff_out
                    end
                end
                1
            end
        end
    end
end

[*, indent:int, addr:ptr | len:int] -> [*]
word __lf_eff_out
    let by a n in
        by n + 1 + strbuf_new by for 32 strbuf_append_char end a n strbuf_append
        let sb in sb strbuf_str __lf_line sb strbuf_free end
    end
end

# Before l2fmt_block goes through the text's tokens: no block is open, and
# what the text defines itself (a word called `range`, its own block openers)
# is known.
[*, addr:ptr | len:int] -> [*]
word l2fmt_blocks_start
    let a n in
        __lf_loops a n "range" __lf_defines? not !
        __lf_try a n "try" __lf_defines? not a n "except.sl" contains? a n "taskgroup.sl" contains? or and !
        __lf_quot a n "q" __lf_defines? not !
        0 __lf_named! 0 __lf_const! 0 __lf_derive! 0 __lf_is!
        a n __lf_extras
        __lf_stack@ dup if da_free else drop end
        16 da_new __lf_stack!
        __lf_from@ dup if da_free else drop end
        16 da_new __lf_from!
        __lf_elif@ dup if da_free else drop end
        16 da_new __lf_elif!
    end
end

# A token of the text (on that line, from 0; not a comment, nothing of an
# :asm word) and how many blocks are open after it: more than before when it
# opens one, fewer when it closes one.  An elif's `if` opens none.
[*, addr:ptr, len:int | line:any] -> [* | depth:int]
word l2fmt_block __lf_lineno! __lf_track __lf_depth end

# A line of a page (html.sl), a query (sqlite/tables.sl) or a language (highlight.sl): `page NAME(...)`, formatted as others are; its
# text, written as it is (1); and its `end`, at the start of a line as `page` is.
[*, addr:ptr | len:int] -> [* | written:bool]
word __lf_page_line?
    let a n in
        a n __lf_lstrip_blank __lf_rstrip let t tn in
            __lf_page @ 0 == if
                __lf_quote @ __lf_asm @ or if 0 ret end
                __lf_top is? [0 | 'P'] not if 0 ret end
                t tn "page " starts_with? __lf_texts @ 1 band and if 5
                elif t tn "query " starts_with? __lf_texts @ 2 band and if 6
                elif t tn "language " starts_with? __lf_texts @ 4 band and if 9
                else 0 ret end
                let m in t m + tn m - end __lf_lstrip_blank dup 0 == if 2drop 0 ret end
                # (a name, then nothing, its values or what it gives)
                0 while 2dup > and-if 2 pick over + u8@ dup 32 > swap '(' != and end do 1 + end
                let p pn k in
                    k pn < and-if p k + u8@ '(' != end and-if p k + pn k - __lf_lstrip_blank dup 0 == if 2drop 0 else 2dup "->" starts_with? -rot drop u8@ '#' == or not end end if 0 ret end
                    k 0 == if 0 ret end
                end
                1 __lf_page! n a n __lf_lstrip_blank nip - __lf_page_col! 0 __lf_page_open!
            end
            __lf_page @ 1 == if
                tn for i in
                    t i + u8@ let c in
                        c '(' == if 1 __lf_page_open+! elif c ')' == if -1 __lf_page_open+! elif c '#' == if break end
                    end
                end
                __lf_page_open @ 0 <= if 2 __lf_page! end
                0 ret
            end
            __lf_page @ 2 == if
                t tn "end" starts_with? and-if n a n __lf_lstrip_blank nip - __lf_page_col @ == end
                and-if t 3 + tn 3 - __lf_lstrip_blank dup 0 == if 2drop 1 else drop u8@ '#' == end end
                if
                    0 __lf_page!
                    tn __lf_depth __lf_level 4 * + 16 + strbuf_new let sb in
                        __lf_depth __lf_level 4 * for sb 32 strbuf_append_char drop end
                        sb t tn strbuf_append drop
                        sb strbuf_str __lf_line sb strbuf_free
                    end
                else a n __lf_line end
                1 ret
            end
        end
        0
    end
end

# The text formatted, as a new string (free it with str_free).
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word l2fmt_format
    let a n in
        0 __lf_quote! 0 __lf_asm! 0 __lf_eff_end!
        0 __lf_page!
        a n "page" __lf_defines? if 0 else 1 end a n "query" __lf_defines? if 0 else 2 end bor
        # (highlight.sl has both the word and texts of it)
        a n "language" __lf_defines? not or-if a n "\"language NAME text\"" contains? end if 4 bor end __lf_texts!
        a n l2fmt_blocks_start
        n n 4 / + 64 + strbuf_new __lf_out!
        a n lines
        let sl in
            0
            while dup sl strlist_len < do
                __lf_lineno over !
                dup sl swap strlist_get
                let la ln in
                    la ln __lf_page_line? not and-if a n la ln __lf_effect_line not end if la ln __lf_format_line end
                end
                1 +
            end
            drop
            sl strlist_free
        end
        # (the empty lines at its end taken out)
        __lf_out @
        let sb in
            while sb strbuf_len 0 > and-if
                sb strbuf_data sb strbuf_len + 1 - u8@ 10 ==
                sb strbuf_len 1 == or-if sb strbuf_data sb strbuf_len + 2 - u8@ 10 == end and
            end do
                sb sb strbuf_len 1 - strbuf_truncate drop
            end
            sb strbuf_detach
        end
    end
end

# The word opens blocks in this text, unless the text defines it.
[*, text:ptr, text_len:int, name:ptr | name_len:int] -> [*]
word __lf_extra_add
    let a n na nn in
        nn 0 == if ret end
        __lf_extra@ na nn strlist_contains? if ret end
        a n na nn __lf_defines? not if
            __lf_extra __lf_extra@ na nn str_copy strlist_push !
        end
    end
end

# The next token from there on (comments passed over) and where it ends (length 0: none).
[*, text:ptr, text_len:int | at:int] -> [*, addr:ptr, len:int | end:int]
word __lf_def_token
    let a n at in
        begin
            while at n < and-if a at + u8@ __lf_ws? end do 1 at+! end
            at n < and-if a at + u8@ '#' == end not if break end
            while at n < and-if a at + u8@ 10 != end do 1 at+! end
        again
        at while dup n < and-if dup a + u8@ __lf_ws? not end do 1 + end
        let e in a at + e at - e end
    end
end

# Where the word ends that comes next in the text from there on, white space (or the
# text's start) before it and a token after it in its line (-1: nowhere).
[*, text:ptr, text_len:int, at:int, word:ptr | word_len:int] -> [* | end:int]
word __lf_word_from
    let a n at w wn in
        begin
            a at + n at - w wn index_of dup 0 < if ret end
            at + dup wn + at! let k in
                k 0 > and-if a k + 1 - u8@ __lf_ws? not end if continue end
                at n < and-if a at + u8@ __lf_ws? end not if continue end
                at while dup n < and-if a over + u8@ dup __lf_ws? swap 10 != and end do 1 + end
                dup n < if a swap + u8@ is? [10 | '#'] else drop 1 end if continue end
                at ret
            end
        again
    end
end

# A list of words emptied.
[* | list:ptr] -> [*]
word __lf_anew
    let l in
        l @ dup if dup strlist_len for j in j over swap strlist_get str_free end strlist_free else drop end
        l strlist_new !
    end
end

# The block words the text defines (`block-word NAME ... ;`), by what each does.
[*, addr:ptr | len:int] -> [*]
word __lf_block_words
    __lf_closers __lf_anew __lf_mids __lf_anew __lf_chains __lf_anew __lf_thens __lf_anew
    0 let a n at in
        begin
            a n at "block-word" __lf_word_from at!
            at 0 < if break end
            a n at __lf_def_token at! let na nn in
                0 0 0 0 let after then_a then_n ends in
                    begin
                        a n at __lf_def_token at!
                        let t tn in
                            tn 0 == if break end
                            t tn ";" streq if break end
                            t tn "after" streq if 1 after! end
                            t tn "=>" streq if 1 ends! end
                            t tn "then" streq if a n at __lf_def_token at! then_n! then_a! end
                        end
                    again
                    after not if a n na nn __lf_extra_add
                    elif then_n if
                        __lf_chains __lf_chains@ na nn str_copy strlist_push !
                        __lf_thens __lf_thens@ then_a then_n str_copy strlist_push !
                    elif ends if __lf_mids __lf_mids@ na nn str_copy strlist_push !
                    else __lf_closers __lf_closers@ na nn str_copy strlist_push ! end
                end
            end
        again
    end
end

# One of test.sl's words that has a name, a string, after it: it opens blocks only in a text
# that has it so (a value may be called `test`).
[*, text:ptr, text_len:int, name:ptr | name_len:int] -> [*]
word __lf_extra_named
    0 let a n na nn at in
        begin
            a n at na nn __lf_word_from dup 0 < if drop break end
            at!
            a at + n at - __lf_lstrip_blank dup 0 > if drop u8@ '"' == else 2drop 0 end
            if a n na nn __lf_extra_add break end
        again
    end
end

# The words that open blocks in the text besides the language's: the test
# library's (test, test-each, property and the fixtures), and those the
# text registers itself (`"NAME" ct-parser-register-block-opener`,
# `block-opener NAME`).
[*, addr:ptr | len:int] -> [*]
word __lf_extras
    let a n in
        __lf_extra@ dup if
            dup strlist_len for j in j over swap strlist_get str_free end strlist_free
        else drop end
        strlist_new __lf_extra!
        a n "test" __lf_extra_named a n "test-each" __lf_extra_named
        a n "property" __lf_extra_named
        a n "before-each" __lf_extra_add a n "after-each" __lf_extra_add
        a n "before-all" __lf_extra_add a n "after-all" __lf_extra_add
        a n __lf_block_words
        0
        let at in
            while at n < do
                a at + n at - "ct-parser-register-block-opener" index_of
                dup 0 < if drop n at! continue end
                at +
                let k in
                    # (the string before it: `"NAME" ct-parser-...`)
                    k 1 - while dup 0 >= and-if a over + u8@ __lf_ws? end do 1 - end
                    dup 0 >= if
                        a over + u8@ 34 == if
                            dup 1 - while dup 0 >= and-if a over + u8@ 34 != end do 1 - end
                            let q e in
                                e 0 >= if a n a e + 1 + q e - 1 - __lf_extra_add end
                            end
                        else drop end
                    else drop end
                    k 1 + at!
                end
            end
        end
        0
        let at in
            while at n < do
                # (`block-opener NAME`)
                a n at "block-opener" __lf_word_from at!
                at 0 < if break end
                a n at __lf_def_token at! let na nn in a n na nn __lf_extra_add end
            end
        end
    end
end

# 1 when a line of the text starts with the definition of the name (`word NAME`,
# white space before and after it): a program's own word of the name, where the
# stdlib's block is not meant.
[*, addr:ptr, len:int, name:ptr | name_len:int] -> [* | bool]
word __lf_defines?
    0 let a n na nn at in
        begin
            a n at "word" __lf_word_from at!
            at 0 < if 0 ret end
            at 5 - while dup 0 >= and-if a over + u8@ dup __lf_ws? swap 10 != and end do 1 - end
            dup 0 < if drop 1 else a swap + u8@ 10 == end
            a n at __lf_def_token drop na nn streq and if 1 ret end
        again
    end
end

# The change as a unified diff (3 lines of context, as difflib's
# unified_diff), on stdout.
[*, name:ptr, name_len:int, old:ptr, old_len:int, new:ptr | new_len:int] -> [*]
word __lf_udiff
    let nm nn oa on fa fn in
        oa on diff_keep_lines fa fn diff_keep_lines
        let a b in
            a b diff_lines
            let edits in
                1024 strbuf_new
                "--- " strbuf_append nm nn strbuf_append "\n+++ " strbuf_append nm nn strbuf_append " (formatted)\n" strbuf_append
                a b edits 3 diff_unified
                let sb in 1 sb strbuf_str write_all ignore sb strbuf_free end
                edits diff_free
            end
            a strlist_free b strlist_free
        end
    end
end

[*] -> [*, addr:ptr | len:int]
word __lf_usage
    "l2 fmt: format L2 source files.

    l2 fmt FILE...            rewrite the files in place
    l2 fmt --check FILE...    list the files that are not formatted (exit 1 if any)
    l2 fmt --diff FILE...     print what would change, as a unified diff
    l2 fmt -                  format standard input to standard output

What it changes, and nothing else:
- indentation: 4 spaces for each line whose blocks are still open (the blocks
  a line opens are one level).  A block is a definition (`word ... end`,
  `macro ... ;`, `struct`/`cstruct`/`cunion ... end`, `enum`/`bits`/`variant
  ... end` at the top level, `{ ... }`) or a control structure (`if`, `for`,
  `while`, `begin ... again`, `let`, `match`, the stdlib's loops, the test
  library's `test`, `test-each`, `property` and fixtures, a word the file
  makes a block opener ... `end`); `else`, a closer
  and a `do` that start a line sit at the level of their block's opening
  line; a match clause's body is one level in from its `[PATTERN] =>`.
- spacing: runs of spaces and tabs between tokens become one space; the
  spaces before a trailing comment are kept (at least one); trailing spaces
  go; the file ends with one newline.
- effects above a word (`[*, int | int] -> [* | int]`): one space between types and around
  `->`; one over several lines keeps them
- effects (`#name [a, b | c] -> [d]`): one space around `->` and
  after each comma, single spaces elsewhere.
Strings, character literals, backtick quotations (also over several lines)
and :asm bodies are left exactly as they are, so the tokens of a file never
change."
end

# The formatter's command line (a string list: FILE..., --check, --diff,
# or - for stdin to stdout): its exit status (1 when --check or --diff
# found a file to change, 2 without files or for an option there is not).
[* | args:ptr] -> [* | status:int]
word l2fmt_run
    0 0 strlist_new 0 0
    let args check_ diff files i changed in
        while i args strlist_len < do
            args i strlist_get
            let t tn in
                t tn is? ["-h" | "--help"] if __lf_usage puts 0 ret end
                t tn "--check" streq if 1 check_! end
                t tn "--diff" streq if 1 diff! end
                t tn is? ["--check" | "--diff"] not if
                    t tn "-" starts_with? tn 1 > and if
                        "l2 fmt: unknown option " t tn str_cat t tn __lf_usage did_you_mean dup 0 == if 2drop " (l2 fmt --help lists them; ./" t tn str_cat " is a file)" str_cat end
                        str_cat eputs 2 ret
                    end
                    files t tn strlist_push files!
                end
            end
            1 i+!
        end
        files strlist_len 0 == if __lf_usage eputs 2 ret end
        files strlist_len 1 == dup if drop files 0 strlist_get "-" streq end
        if
            0 fd_read_all let all:str err in
                # (half of the text is not formatted as if it were the whole)
                err if all str_free "l2fmt: cannot read standard input: " ewrite_buf err strerror eputs 1 ret end
                all __lf_universal all str_free
            end
            2dup l2fmt_format 2swap str_free
            2dup 1 -rot write_all -rot str_free
            dup if "l2fmt: cannot write to standard output: " ewrite_buf strerror eputs 1 else drop 0 end ret
        end
        0 i!
        while i files strlist_len < do
            files i strlist_get
            let p pn in
                p pn file_read dup if
                    "l2fmt: cannot read " ewrite_buf p pn ewrite_buf ": " ewrite_buf strerror eputs str_free 1 ret
                end drop
                2dup __lf_universal 2swap str_free
                2dup l2fmt_format
                let oa on fa fn in
                    oa on fa fn streq not if
                        1 changed!
                        diff if
                            p pn oa on fa fn __lf_udiff
                        else
                            check_ if
                                "would reformat " write_buf p pn puts
                            else
                                p pn fa fn write_whole dup if
                                    "l2fmt: cannot write " ewrite_buf p pn ewrite_buf ": " ewrite_buf strerror eputs 1 ret
                                end drop
                                "formatted " write_buf p pn puts
                            end
                        end
                    end
                    oa on str_free fa fn str_free
                end
            end
            1 i+!
        end
        check_ diff or changed and if 1 else 0 end
    end
end

# l2fmt_run on the program's arguments (after its name).
[*] -> [* | status:int]
word l2fmt_main
    strlist_new 1
    let sl i in
        while i argc < do
            sl i arg strlist_push sl!
            1 i+!
        end
        sl l2fmt_run
    end
end
