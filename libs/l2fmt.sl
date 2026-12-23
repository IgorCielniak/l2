# l2fmt.sl: the L2 source formatter (`l2 fmt`, tools/l2fmt.sl)
#
#   text_addr text_len l2fmt_format     # -> formatted_addr formatted_len
#   argc-style use: l2fmt_main          # the command line of tools/l2fmt.sl
#
# What it changes, and nothing else:
# - indentation: 4 spaces for each line whose blocks are still open (the
#   blocks a line opens are one level).  A block is a definition (`word
#   ... end`, `macro ... ;`, `struct`/`cstruct`/`cunion ... end`, `{ ... }`)
#   or a control structure (`if`, `for`, `while`, `begin ... again`,
#   `with`, `match`, arr.sl's loops, the test library's `test`,
#   `test-each`, `property` and fixtures, a word the text makes a block
#   opener ... `end`); `else`, `elif`, a closer and a `do` that start a
#   line sit at the level of their block's opening line; a match clause's
#   body is one level in from its `[PATTERN] =>`.  The first `if` after an
#   `elif` in its block (blocks in the condition between them have their
#   own) continues the chain, as an `if` after an `else` on its line does:
#   an else-if chain shares one `end`, unless more follow than the blocks
#   around it need: then it is nested ifs, as the compilers read it.
# - spacing: runs of spaces and tabs between tokens become one space; the
#   spaces before a trailing comment are kept (at least one); trailing
#   spaces go; the file ends with one newline.
# - effect comments (`#name [a, b | c] -> [d]`): one space around `->` and
#   after each comma, single spaces elsewhere.
# Strings, character literals, backtick quotations (also over several
# lines, the spaces ending their lines included) and :asm bodies are left
# exactly as they are, so the tokens of a file never change.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fs.sl
import diff.sl

global __lf_quote       # the closing byte of a quotation open at a line's end (0: none)
global __lf_stack       # the open blocks: what closes each ('e' end, ';', '}', ')'; 'M' a match, 'C' its clause, 'b' a begin)
global __lf_from        # the line each opened on (a line opening several is one level)
global __lf_asm         # inside an :asm body (until its `}`)
global __lf_pieces      # a line's pieces: kind (0 a token, 1 a quotation's text), offset, length
global __lf_out         # the formatted text
global __lf_loops       # 1 when `upto` and `range` open blocks (the text defines no word of the name)
global __lf_try         # 1 when except.sl's `try` opens a block, `catch` and `finally` sit as else (the
                        # text names except.sl and defines no word try)
global __lf_func        # 1 when defer.sl's `func NAME ... fend` is a definition (the text names
                        # defer.sl and defines no macro func)
global __lf_quot        # 1 when quot.sl's `q(` opens a block its `)` closes (the text defines no word q)
global __lf_extra       # more words opening blocks: test.sl's, and those the text registers (a string list)
global __lf_named       # 1 after a token whose next one is a name (word, block-opener): not tracked
global __lf_lines       # the text's lines (a string list)
global __lf_lineno      # the line being formatted
global __lf_at_la       # the token being tracked: its line (the address its pieces count from)
global __lf_at_i        # and its piece
global __lf_elif        # the depths at which an elif waits for the if continuing its chain (a dyn array)

# ---------------------------------------------------------------------------
#  Bytes and text
# ---------------------------------------------------------------------------

#__lf_ws? [* | byte] -> [* | flag]
# Whitespace as Python's str.isspace() has it for ASCII: space, \t, \n,
# \v, \f, \r and \x1c-\x1f.
word __lf_ws?
    dup 32 == if drop 1 ret end
    dup 9 >= over 13 <= and if drop 1 ret end
    dup 28 >= swap 31 <= and
end

#__lf_blank? [* | byte] -> [* | flag]
# A space or a tab.
word __lf_blank? dup 32 == swap 9 == or end

#__lf_rstrip [*, addr | len] -> [*, addr | len]
# Without its trailing whitespace.
word __lf_rstrip
    while dup 0 > if 2dup + 1 - c@ __lf_ws? else 0 end do 1 - end
end

#__lf_lstrip_blank [*, addr | len] -> [*, addr | len]
# Without its leading spaces and tabs.
word __lf_lstrip_blank
    while dup 0 > if over c@ __lf_blank? else 0 end do 1 - swap 1 + swap end
end

#__lf_rstrip_blank [*, addr | len] -> [*, addr | len]
# Without its trailing spaces and tabs.
word __lf_rstrip_blank
    while dup 0 > if 2dup + 1 - c@ __lf_blank? else 0 end do 1 - end
end

#__lf_strip [*, addr | len] -> [*, addr | len]
# Without whitespace at either end.
word __lf_strip
    __lf_rstrip
    while dup 0 > if over c@ __lf_ws? else 0 end do 1 - swap 1 + swap end
end

#__lf_rfind [*, hay, hay_len, needle | needle_len] -> [* | index]
# The last index of needle in hay, or -1.
word __lf_rfind
    with h hn nd nn in
        hn @ nn @ -
        while dup 0 >= do
            dup h @ + nd @ nn @ memcmp 0 == if ret end
            1 -
        end
        drop -1
    end
end

#__lf_at? [*, addr, len, i | byte] -> [* | flag]
# Whether byte i of the text (if it has one) is that byte.
word __lf_at?
    with a n i b in
        i @ n @ < i @ 0 >= and dup if drop a @ i @ + c@ b @ == end
    end
end

#__lf_has_byte? [*, addr, len | byte] -> [* | flag]
word __lf_has_byte? index_of_byte 0 >= end

# ---------------------------------------------------------------------------
#  A line's pieces
# ---------------------------------------------------------------------------

#__lf_closing [*, addr, len, i | quote] -> [* | index]
# The index of the byte closing a string ('"', with backslash escapes) or
# a quotation ('`') from i on, or -1.
word __lf_closing
    with a n i q in
        while i @ n @ < do
            a @ i @ + c@ q @ == if i @ ret end
            # (34 a double quote, 92 a backslash: written as numbers, so
            # that the formatter's own text has no quotations in it)
            q @ 34 == a @ i @ + c@ 92 == and if i i @ 2 + ! else i i @ 1 + ! end
        end
        -1
    end
end

#__lf_piece [*, kind, offset | len] -> [*]
word __lf_piece
    with k o l in
        __lf_pieces @ k @ da_push o @ da_push l @ da_push __lf_pieces swap !
    end
end

#__lf_npieces [*] -> [* | n]
word __lf_npieces __lf_pieces @ da_len 3 / end

#__lf_kind [* | i] -> [* | kind]
word __lf_kind 3 * __lf_pieces @ swap da_get end

#__lf_text [*, line | i] -> [*, addr | len]
# Piece i of the line at addr.
word __lf_text
    3 * with a i in
        a @ __lf_pieces @ i @ 1 + da_get + __lf_pieces @ i @ 2 + da_get
    end
end

#__lf_char_len [*, addr, len | i] -> [* | n]
# The length of the character literal at i ('x' 3, '\x' 4), or 0.
word __lf_char_len
    with a n i in
        i @ 2 + n @ < if a @ i @ + 2 + c@ 39 == if 3 ret end end
        i @ 3 + n @ < if a @ i @ + 1 + c@ 92 == a @ i @ + 3 + c@ 39 == and if 4 ret end end
        0
    end
end

#__lf_split [*, addr | len] -> [* | comment]
# The line's pieces (in __lf_pieces): its code tokens and quotations' text,
# and the offset of its trailing comment (to the end of the line), or -1.
# A quotation open at the end of the line stays open (__lf_quote).
word __lf_split
    __lf_pieces @ dup if da_free else drop end
    32 da_new __lf_pieces swap !
    0
    with a n i in
        while i @ n @ < do
            __lf_quote @ if
                a @ n @ i @ __lf_quote @ __lf_closing
                dup 0 < if
                    drop 1 i @ n @ i @ - __lf_piece -1 ret
                end
                with j in
                    1 i @ j @ 1 + i @ - __lf_piece
                    __lf_quote 0 !
                    i j @ 1 + !
                end
                continue
            end
            a @ i @ + c@ __lf_blank? if
                i i @ 1 + ! continue
            end
            a @ i @ + c@ '#' == if i @ ret end
            # (a token runs to whitespace; a string or quotation starting
            # inside it is part of it)
            i @
            with start in
                # (a character literal: '"' and '`' start no string)
                a @ i @ + c@ 39 == if a @ n @ i @ __lf_char_len i swap i @ + ! end
                while i @ n @ < if a @ i @ + c@ __lf_blank? not else 0 end do
                    # (a double quote, 34, or a backtick, 96)
                    a @ i @ + c@ dup 34 == swap 96 == or if
                        a @ n @ i @ 1 + a @ i @ + c@ __lf_closing
                        dup 0 < if
                            drop a @ i @ + c@ __lf_quote swap !
                            0 start @ n @ start @ - __lf_piece -1 ret
                        end
                        i swap !
                    end
                    i i @ 1 + !
                end
                0 start @ i @ start @ - __lf_piece
            end
        end
        -1
    end
end

# ---------------------------------------------------------------------------
#  Blocks
# ---------------------------------------------------------------------------

#__lf_push [* | closer] -> [*]
word __lf_push
    __lf_stack @ swap da_push __lf_stack swap !
    __lf_from __lf_from @ __lf_lineno @ da_push !
end

#__lf_pop [*] -> [*]
# The innermost block closed.
word __lf_pop
    __lf_stack @ da_pop drop drop
    __lf_from @ da_pop drop drop
end

#__lf_level [* | depth] -> [* | level]
# The indentation level inside the outermost depth blocks: the lines that
# opened them (blocks opened on one line are one level).
word __lf_level
    0 with d n in
        d @ upto
            with i in
                i @ 0 == if 1 else __lf_from @ i @ da_get __lf_from @ i @ 1 - da_get != end
                if n n @ 1 + ! end
            end
        end
        n @
    end
end

#__lf_open_level [*] -> [* | level]
# The level of the line that opened the innermost block (where its closer,
# else or do sits when it starts a line).
word __lf_open_level
    __lf_depth 1 -
    with k in
        while k @ 0 > if __lf_from @ k @ 1 - da_get __lf_from @ k @ da_get == else 0 end do k k @ 1 - ! end
        k @ __lf_level
    end
end

#__lf_depth [*] -> [* | n]
word __lf_depth __lf_stack @ da_len end

#__lf_pop_if [* | closer] -> [*]
# The innermost block closed, when that closes it.
word __lf_pop_if
    __lf_depth 0 == if drop ret end
    __lf_stack @ __lf_depth 1 - da_get 1000 % == if __lf_pop end
end

#__lf_opener? [*, addr | len] -> [* | flag]
# A token opening a block that `end` (or `again`) closes.
word __lf_opener?
    with a n in
        a @ n @ "word" streq a @ n @ "if" streq or a @ n @ "for" streq or a @ n @ "while" streq or
        a @ n @ "begin" streq or a @ n @ "with" streq or a @ n @ "match" streq or
        a @ n @ "struct" streq or a @ n @ "cstruct" streq or a @ n @ "cunion" streq or
        # (the stdlib's loops: arr.sl, gen.sl)
        a @ n @ "foreach" streq or a @ n @ "foreachwith" streq or a @ n @ "foreach_gen" streq or
        __lf_loops @ if a @ n @ "upto" streq or a @ n @ "range" streq or a @ n @ "da_foreach" streq or a @ n @ "strlist_foreach" streq or end
        __lf_try @ if a @ n @ "try" streq or end
        __lf_func @ if a @ n @ "func" streq or end
        # (test.sl's blocks, a text's own block-opener words)
        dup not if drop __lf_extra @ a @ n @ strlist_has? end
    end
end

#__lf_def_start? [*, addr | len] -> [* | flag]
# A token that starts a definition at a line's start: the compilers' scans
# for the `end`s of a definition stop at one.
word __lf_def_start?
    with a n in
        a @ n @ "word" streq a @ n @ ":asm" streq or a @ n @ ":py" streq or
        a @ n @ "extern" streq or a @ n @ "inline" streq or
        __lf_func @ if a @ n @ "func" streq or end
    end
end

#__lf_end? [*, addr | len] -> [* | flag]
# end, or defer.sl's fend (which ends its func with one).
word __lf_end?
    2dup "end" streq if 2drop 1 ret end
    __lf_func @ if "fend" streq else 2drop 0 end
end

#__lf_free_ends [*, line | first] -> [* | n]
# The `end`s from the piece first of the line on (then the next lines', up
# to a definition at a line's start) that close blocks open before it, as
# the compilers count them: an else-if chain shares one `end` unless more
# follow than the other open blocks need.
word __lf_free_ends
    __lf_pieces @ __lf_quote @ 0 0 64 da_new 0
    with la first sp sq free depth ch split in
        64 for ch ch @ -1 da_push ! end
        __lf_lineno @ first @
        with ln k in
            begin
                while k @ __lf_npieces < do
                    k @ __lf_kind 0 == if
                        la @ k @ __lf_text
                        with t tn in
                            t @ tn @ "elif" streq if depth @ 64 < if ch @ -2 depth @ da_set end end
                            t @ tn @ __lf_end? if
                                depth @ 64 < if ch @ -1 depth @ da_set end
                                depth @ if depth depth @ 1 - ! else free free @ 1 + ! end
                            else t @ tn @ "if" streq if
                                # (an else's line marks its level, -2 an elif's)
                                depth @ 64 < if ch @ depth @ da_get dup ln @ == swap -2 == or else 0 end if
                                    ch @ -1 depth @ da_set
                                else
                                    depth depth @ 1 + !
                                    depth @ 64 < if ch @ -1 depth @ da_set end
                                end
                            else t @ tn @ "else" streq if
                                depth @ 64 < if ch @ ln @ depth @ da_set end
                            else t @ tn @ __lf_opener? t @ tn @ "begin" streq not and if
                                depth depth @ 1 + !
                                depth @ 64 < if ch @ -1 depth @ da_set end
                            end
                        end
                    end
                    k k @ 1 + !
                end
                ln ln @ 1 + !
                ln @ __lf_lines @ strlist_len >= if break end
                __lf_lines @ ln @ strlist_get
                with a n in
                    split @ not if __lf_pieces 0 ! split 1 ! end
                    a @ n @ __lf_split drop
                    la a @ !
                    # (a definition at the line's start: the scan stops)
                    __lf_npieces 0 > if
                        0 __lf_kind 0 == __lf_pieces @ 1 da_get 0 == and if
                            a @ 0 __lf_text __lf_def_start? if break end
                        end
                    end
                end
                k 0 !
            again
        end
        split @ if __lf_pieces @ da_free end
        __lf_pieces sp @ ! __lf_quote sq @ !
        ch @ da_free
        free @
    end
end

#__lf_controls [*] -> [*, controls | in_definition]
# The blocks open that `end` closes, and whether the outermost is a
# definition's (a word's: its `end` is not a control's).
word __lf_controls
    0 0 0
    with c def p in
        # (a private block's definitions are outermost too)
        __lf_depth 0 > if __lf_stack @ 0 da_get 'P' == if p 1 ! end end
        __lf_depth upto
            __lf_stack @ swap da_get dup 1000 % 'e' == swap 'M' == or if c c @ 1 + ! end
        end
        __lf_depth p @ > if __lf_stack @ p @ da_get 'e' == def swap ! end
        c @ def @ - def @
    end
end

#__lf_end [*] -> [*]
# An `end`: it closes the innermost block; an else-if chain merged into it
# (each `if` 1000 more) becomes nested blocks, as many as the `end`s after
# it need, the rest still sharing this one.
word __lf_end
    __lf_depth 0 == if ret end
    __lf_stack @ __lf_depth 1 - da_get
    with top in
        top @ 'C' == if
            __lf_pop
            __lf_top 'M' == if __lf_pop end
            ret
        end
        top @ 'M' == top @ 'b' == or top @ 'P' == or if __lf_pop ret end
        top @ 1000 % 'e' != if ret end
        top @ 1000 / 0 > if
            __lf_at_la @ __lf_at_i @ 1 + __lf_free_ends
            __lf_controls
            with free controls def in
                free @ def @ - controls @ 1 - -
                dup top @ 1000 / > if drop top @ 1000 / end
                with levels in
                    levels @ 0 > if
                        __lf_stack @ top @ levels @ 1000 * - __lf_depth 1 - da_set
                        levels @ 1 - for
                            __lf_stack __lf_stack @ 'e' da_push !
                            __lf_from __lf_from @ dup __lf_depth 2 - da_get da_push !
                        end
                        ret
                    end
                end
            end
        end
        __lf_pop
    end
end

#__lf_top [*] -> [* | closer]
# The innermost block's closer (0: none).
word __lf_top __lf_depth 0 == if 0 ret end __lf_stack @ __lf_depth 1 - da_get end

#__lf_clause_start [* | line] -> [*]
# A line in a match's clause starting the next clause (`[PATTERN] ... =>`)
# or with the match's `end`: the clause's body ends before it.
word __lf_clause_start
    with la in
        __lf_top 'C' != if ret end
        0
        while dup __lf_npieces < if dup __lf_kind 0 != else 0 end do 1 + end
        dup __lf_npieces >= if drop ret end
        la @ over __lf_text
        with f t tn in
            t @ tn @ __lf_end? if __lf_pop ret end
            t @ c@ '[' != if ret end
            f @
            while dup __lf_npieces < do
                dup __lf_kind 0 == if
                    la @ over __lf_text 2dup "=>" streq -rot "when" streq or if drop __lf_pop ret end
                end
                1 +
            end
            drop
        end
    end
end

#__lf_chain [*] -> [*]
# An `if` continuing the else-if chain of the innermost block.
word __lf_chain
    __lf_depth 0 == if ret end
    __lf_stack @ dup __lf_depth 1 - da_get 1000 + __lf_depth 1 - da_set
end

#__lf_closer? [*, addr | len] -> [* | flag]
word __lf_closer? 2dup __lf_end? -rot "again" streq or end

#__lf_elif_wait [*] -> [* | depth]
# The depth at which the innermost elif waits for the if continuing its
# chain, 0 when none does (one whose block closed waits no more).
word __lf_elif_wait
    while __lf_elif @ da_len 0 > if __lf_elif @ da_last __lf_depth > else 0 end do
        __lf_elif @ da_pop drop drop
    end
    __lf_elif @ da_last
end

#__lf_elif_take [*] -> [* | flag]
# Whether an elif waits at the innermost block's level, which is taken:
# an if there continues its chain, an end there closes it.
word __lf_elif_take
    __lf_depth 0 == if 0 ret end
    __lf_elif_wait __lf_depth != if 0 ret end
    __lf_elif @ da_pop drop drop 1
end

#__lf_track [*, addr | len] -> [*]
# The blocks the token opens or closes (a definition's name, and the word
# after block-opener, are names: they open nothing).
word __lf_track
    with a n in
        __lf_named @ if __lf_named 0 ! ret end
        a @ n @ "word" streq a @ n @ "block-opener" streq or if __lf_named 1 ! end
        __lf_func @ if a @ n @ "func" streq if __lf_named 1 ! end end
        # (an elif: the first if after it in its block, the blocks of the
        # condition between them closed, continues its chain)
        a @ n @ "elif" streq if __lf_depth if __lf_elif __lf_elif @ __lf_depth da_push ! end ret end
        a @ n @ "if" streq if __lf_elif_take if __lf_chain ret end end
        a @ n @ "match" streq if 'M' __lf_push ret end
        # (a private block, at the top level: its definitions one level in)
        a @ n @ "private" streq __lf_depth 0 == and if 'P' __lf_push ret end
        # (a begin's block closes with again: the compilers count no `end` for it)
        a @ n @ "begin" streq if 'b' __lf_push ret end
        a @ n @ __lf_opener? if 'e' __lf_push ret end
        a @ n @ "macro" streq if ';' __lf_push ret end
        a @ n @ "{" streq
        n @ 1 > if a @ n @ + 1 - c@ '{' == a @ n @ + 2 - c@ ')' == and or end
        if '}' __lf_push ret end
        __lf_quot @ if
            a @ n @ "q(" streq if ')' __lf_push ret end
            a @ n @ ")" streq if ')' __lf_pop_if ret end
        end
        a @ n @ "=>" streq if __lf_top 'M' == if 'C' __lf_push end ret end
        a @ n @ __lf_end? if __lf_elif_take drop __lf_end ret end
        a @ n @ "again" streq if __lf_top dup 'b' == swap 1000 % 'e' == or if __lf_pop end ret end
        a @ n @ ";" streq if ';' __lf_pop_if ret end
        a @ n @ "}" streq n @ 1 > a @ c@ '}' == and or if '}' __lf_pop_if end
    end
end

# ---------------------------------------------------------------------------
#  Effect comments
# ---------------------------------------------------------------------------

#__lf_side [*, sb, addr | len] -> [* | sb]
# One side of an effect: one space after each comma and none before it,
# single spaces elsewhere, none at the ends.
word __lf_side
    with sb a n in
        # (each comma with the whitespace around it made ", ")
        n @ 2 * 8 + strbuf_new 0 0
        with t i mark in
            while i @ n @ < do
                a @ i @ + c@ ',' == if
                    # (the whitespace before it, back to the last comma's)
                    while t @ strbuf_len mark @ > if t @ strbuf_data t @ strbuf_len + 1 - c@ __lf_ws? else 0 end do
                        t @ t @ strbuf_len 1 - strbuf_truncate drop
                    end
                    t @ ", " strbuf_append drop
                    t @ strbuf_len mark swap !
                    i i @ 1 + !
                    while i @ n @ < if a @ i @ + c@ __lf_ws? else 0 end do i i @ 1 + ! end
                else
                    t @ a @ i @ + c@ strbuf_append_char drop
                    i i @ 1 + !
                end
            end
            # (whitespace runs made one space; the ends stripped)
            t @ strbuf_data t @ strbuf_len __lf_strip
            0 0
            with s sn k gap in
                while k @ sn @ < do
                    s @ k @ + c@ __lf_ws? if
                        gap 1 !
                    else
                        gap @ if sb @ 32 strbuf_append_char drop gap 0 ! end
                        sb @ s @ k @ + c@ strbuf_append_char drop
                    end
                    k k @ 1 + !
                end
            end
            t @ strbuf_free
        end
        sb @
    end
end

#__lf_effects [*, sb, addr | len] -> [* | sb]
# `[in] -> [out] || [in] -> [out] ...`: each side tidied.
word __lf_effects
    0
    with sb a n i in
        1
        with first in
            begin
                a @ i @ + n @ i @ - "||" index_of
                dup 0 < if drop n @ i @ - end
                a @ i @ + swap
                with p pn in
                    first @ not if sb @ " || " strbuf_append drop end
                    first 0 !
                    p @ pn @ "->" index_of
                    dup 0 >= if
                        with k in
                            sb @ p @ k @ __lf_side " -> " strbuf_append
                            p @ k @ + 2 + pn @ k @ - 2 - __lf_side drop
                        end
                    else
                        drop sb @ p @ pn @ __lf_side drop
                    end
                    i i @ pn @ + 2 + !
                end
                i @ n @ > if break end
            again
        end
        sb @
    end
end

#__lf_effect_comment [*, addr | len] -> [*, addr | len]
# An effect comment (`#name [in] -> [out]`, perhaps with `  R: [in] ->
# [out]` after it) tidied; any other comment as it is (a new string
# either way: free it with str_free).
word __lf_effect_comment
    1 0 0 0 0
    with c n i g1 g2 g3 g2e in
        # (#, a name, whitespace, then [)
        n @ 2 < if c @ n @ str_copy ret end
        c @ c@ '#' != if c @ n @ str_copy ret end
        while i @ n @ < if c @ i @ + c@ __lf_ws? not else 0 end do i i @ 1 + ! end
        i @ 1 == if c @ n @ str_copy ret end
        i @ g1 swap !
        i @ n @ < not if c @ n @ str_copy ret end
        while i @ n @ < if c @ i @ + c@ __lf_ws? else 0 end do i i @ 1 + ! end
        g1 @ i @ == if c @ n @ str_copy ret end
        i @ n @ >= if c @ n @ str_copy ret end
        c @ i @ + c@ '[' != if c @ n @ str_copy ret end
        i @ g2 swap !
        # (the first ] after which come whitespace, ->, whitespace and [)
        while g3 @ 0 == do
            i @ n @ >= if c @ n @ str_copy ret end
            c @ i @ + c@ ']' == if
                i @ 1 +
                with k in
                    while k @ n @ < if c @ k @ + c@ __lf_ws? else 0 end do k k @ 1 + ! end
                    c @ n @ k @ '-' __lf_at? c @ n @ k @ 1 + '>' __lf_at? and if
                        k k @ 2 + !
                        while k @ n @ < if c @ k @ + c@ __lf_ws? else 0 end do k k @ 1 + ! end
                        c @ n @ k @ '[' __lf_at? if
                            g2e i @ 1 + ! g3 k @ !
                        end
                    end
                end
            end
            i i @ 1 + !
        end
        # (a return stack effect after the data stack's: whitespace, R:,
        # whitespace, then [)
        c @ g3 @ + n @ g3 @ -
        -1 -1 g1 @
        with r rn rs rb k in
            k 0 !
            while k @ rn @ < do
                r @ k @ + c@ __lf_ws? if
                    k @
                    with s in
                        while k @ rn @ < if r @ k @ + c@ __lf_ws? else 0 end do k k @ 1 + ! end
                        r @ rn @ k @ 'R' __lf_at? r @ rn @ k @ 1 + ':' __lf_at? and if
                            k @ 2 +
                            with m in
                                while m @ rn @ < if r @ m @ + c@ __lf_ws? else 0 end do m m @ 1 + ! end
                                r @ rn @ m @ '[' __lf_at? if
                                    rs s @ ! rb m @ !
                                end
                            end
                        end
                    end
                    rs @ 0 >= if break end
                else
                    k k @ 1 + !
                end
            end
            n @ 32 + strbuf_new
            "#" strbuf_append c @ 1 + g1 @ 1 - strbuf_append 32 strbuf_append_char
            # (the data stack's effect: the in side, " -> ", the rest)
            c @ g2 @ + g2e @ g2 @ - " -> " str_cat
            2dup rs @ 0 >= if r @ rs @ else r @ rn @ end str_cat
            with h hn e en in
                e @ en @ __lf_effects
                e @ en @ str_free h @ hn @ str_free
            end
            rs @ 0 >= if
                "  R: " strbuf_append r @ rb @ + rn @ rb @ - __lf_effects
            end
            strbuf_detach
        end
    end
end

# ---------------------------------------------------------------------------
#  Formatting
# ---------------------------------------------------------------------------

#__lf_line [*, addr | len] -> [*]
# A line of the output.
word __lf_line
    __lf_out @ -rot strbuf_append 10 strbuf_append_char drop
end

#__lf_asm_start [*, line | i] -> [*]
# After `:asm` (token i of the line): the body's start, when the line opens
# it and does not close it (its tokens from there joined by spaces hold a
# `{` with no `}` after it).
word __lf_asm_start
    with a i in
        64 strbuf_new
        with sb in
            i @
            while dup __lf_npieces < do
                dup __lf_kind 0 == if
                    sb @ strbuf_len 0 > if sb @ 32 strbuf_append_char drop end
                    sb @ a @ 2 pick __lf_text strbuf_append drop
                end
                1 +
            end
            drop
            sb @ strbuf_data sb @ strbuf_len
            with s sn in
                s @ sn @ '{' index_of_byte
                dup 0 < if drop __lf_asm 0 ! else
                    with b in
                        s @ b @ + 1 + sn @ b @ - 1 - '}' __lf_has_byte? not __lf_asm swap !
                    end
                end
            end
            sb @ strbuf_free
        end
    end
end

#__lf_asm_closes? [*, addr | len] -> [* | flag]
# Whether a line of an :asm body has a `}` before any `;` (a comment), not
# counting what is in quotes ("}" in a db is data).
word __lf_asm_closes?
    0 0
    with a n q i in
        while i @ n @ < do
            a @ i @ + c@
            with c in
                q @ if
                    c @ q @ == if q 0 ! end
                else
                    c @ '"' == c @ '\'' == or c @ '`' == or if q c @ ! end
                    c @ ';' == if 0 ret end
                    c @ '}' == if 1 ret end
                end
            end
            i i @ 1 + !
        end
        0
    end
end

#__lf_format_line [*, addr | len] -> [*]
# One line of the input formatted (the blocks it opens and closes
# tracked).
word __lf_format_line
    with ra rn in
        # (inside an :asm body: as it is; a `}` before any `;`, or at the
        # line's start, ends it)
        __lf_asm @ if
            ra @ rn @ __lf_rstrip __lf_line
            ra @ rn @ __lf_asm_closes?
            ra @ rn @ __lf_strip dup 0 > if drop c@ '}' == else 2drop 0 end
            or if __lf_asm 0 ! end
            ret
        end
        # (the rest of a quotation over several lines: as it is)
        __lf_quote @ if
            ra @ rn @ __lf_split drop
            # (its spaces at the end are the quotation's while it goes on)
            __lf_quote @ if ra @ rn @ else ra @ rn @ __lf_rstrip end __lf_line
            0
            while dup __lf_npieces < do
                dup __lf_kind 0 == if __lf_at_la ra @ ! __lf_at_i over ! dup ra @ swap __lf_text __lf_track end
                1 +
            end
            drop ret
        end
        ra @ rn @ __lf_strip nip 0 == if "" __lf_line ret end
        ra @ rn @ __lf_lstrip_blank
        2dup __lf_split
        2 pick __lf_clause_start
        -1 __lf_depth __lf_level
        with la ln cm first level in
            # (the first token: a closer, else, elif, a `do` or `=>` in a
            # block, or `;` or `}` sits at the level of its block's opening
            # line)
            0
            while dup __lf_npieces < if dup __lf_kind 0 != else 0 end do 1 + end
            dup __lf_npieces < if first swap ! else drop end
            first @ 0 >= if
                la @ first @ __lf_text
                with t tn in
                    t @ tn @ __lf_closer? t @ tn @ "else" streq or t @ tn @ "elif" streq or
                    __lf_try @ if t @ tn @ "catch" streq or t @ tn @ "finally" streq or end
                    t @ tn @ "do" streq __lf_depth 0 > and or
                    t @ tn @ ";" streq or t @ tn @ "}" streq or
                    __lf_quot @ if t @ tn @ ")" streq __lf_top ')' == and or end
                    t @ tn @ "=>" streq __lf_depth 0 > and __lf_top 'M' != and or
                    if __lf_depth 0 > if level __lf_open_level ! end end
                end
            end
            # (the pieces joined by one space, the comment after the spaces
            # it had: at least one)
            ln @ level @ 4 * + 16 + strbuf_new
            with sb in
                level @ 4 * for sb @ 32 strbuf_append_char drop end
                0
                while dup __lf_npieces < do
                    dup 0 > if sb @ 32 strbuf_append_char drop end
                    sb @ la @ 2 pick __lf_text strbuf_append drop
                    1 +
                end
                drop
                cm @ 0 >= if
                    la @ cm @ + ln @ cm @ -
                    with ca cn in
                        __lf_npieces 0 > if
                            ra @ rn @ __lf_rstrip ca @ cn @ __lf_rfind
                            dup 0 < if drop rn @ 1 - end
                            dup 0 < if drop 0 end
                            ra @ swap
                            with ga gn in
                                gn @ ga @ gn @ __lf_rstrip_blank nip -
                                dup 1 < if drop 1 end
                                for sb @ 32 strbuf_append_char drop end
                            end
                            sb @ ca @ cn @ __lf_rstrip strbuf_append drop
                        else
                            ca @ cn @ __lf_rstrip __lf_effect_comment
                            with ea en in
                                sb @ ea @ en @ strbuf_append drop
                                ea @ en @ str_free
                            end
                        end
                    end
                end
                sb @ strbuf_data sb @ strbuf_len __lf_quote @ not if __lf_rstrip end __lf_line
                sb @ strbuf_free
            end
            # (the blocks this line opens and closes)
            0 0 0
            with i after_else base in
                while i @ __lf_npieces < do
                    i @ __lf_kind 0 == if
                        la @ i @ __lf_text
                        with t tn in
                            t @ tn @ ":asm" streq if
                                # (`:asm NAME { ... } ;`: the body is not L2)
                                la @ i @ __lf_asm_start
                                i __lf_npieces !
                            else
                                t @ tn @ "else" streq if
                                    after_else 1 ! base __lf_depth !
                                else
                                    # (`else ... if`: the chain goes on, one `end`
                                    # closes it; the `if` is the chain's when
                                    # it comes in the else's own block, the
                                    # blocks opened after the `else` closed)
                                    t @ tn @ "if" streq after_else @ and __lf_depth base @ == and if
                                        after_else 0 ! __lf_chain
                                    else
                                        __lf_at_la la @ ! __lf_at_i i @ !
                                        t @ tn @ __lf_track
                                        __lf_depth base @ < if after_else 0 ! end
                                    end
                                end
                            end
                        end
                    end
                    i i @ 1 + !
                end
            end
        end
    end
end

#__lf_universal [*, addr | len] -> [*, addr | len]
# The text with its line ends made newlines (\r\n and \r), as Python reads
# a text file: a new string.
word __lf_universal
    with a n in
        n @ 1 + strbuf_new 0
        with sb i in
            while i @ n @ < do
                a @ i @ + c@ 13 == if
                    sb @ 10 strbuf_append_char drop
                    i @ 1 + n @ < if a @ i @ + 1 + c@ 10 == if i i @ 1 + ! end end
                else
                    sb @ a @ i @ + c@ strbuf_append_char drop
                end
                i i @ 1 + !
            end
            sb @ strbuf_detach
        end
    end
end

#l2fmt_format [*, addr | len] -> [*, addr | len]
# The text formatted, as a new string (free it with str_free).
word l2fmt_format
    with a n in
        __lf_quote 0 ! __lf_asm 0 !
        __lf_loops a @ n @ "word upto" __lf_defines? a @ n @ "word range" __lf_defines? or not !
        __lf_try a @ n @ "word try" __lf_defines? not a @ n @ "except.sl" contains? and !
        __lf_func a @ n @ "macro func" __lf_defines? not a @ n @ "defer.sl" contains? and !
        __lf_quot a @ n @ "word q" __lf_defines? not !
        __lf_named 0 !
        a @ n @ __lf_extras
        __lf_stack @ dup if da_free else drop end
        16 da_new __lf_stack swap !
        __lf_from @ dup if da_free else drop end
        16 da_new __lf_from swap !
        __lf_elif @ dup if da_free else drop end
        16 da_new __lf_elif swap !
        n @ n @ 4 / + 64 + strbuf_new __lf_out swap !
        a @ n @ lines
        with sl in
            0
            __lf_lines sl @ !
            while dup sl @ strlist_len < do
                __lf_lineno over !
                dup sl @ swap strlist_get __lf_format_line
                1 +
            end
            drop
            sl @ strlist_free
        end
        # (the empty lines at its end taken out)
        __lf_out @
        with sb in
            while sb @ strbuf_len 0 > if
                sb @ strbuf_data sb @ strbuf_len + 1 - c@ 10 ==
                sb @ strbuf_len 1 == if 1 else sb @ strbuf_data sb @ strbuf_len + 2 - c@ 10 == end and
            else 0 end do
                sb @ sb @ strbuf_len 1 - strbuf_truncate drop
            end
            sb @ strbuf_detach
        end
    end
end

#__lf_extra_add [*, text, text_len, name | name_len] -> [*]
# The word opens blocks in this text, unless the text defines it.
word __lf_extra_add
    with a n na nn in
        nn @ 0 == if ret end
        __lf_extra @ na @ nn @ strlist_has? if ret end
        "word " na @ nn @ str_cat
        with da dn in
            a @ n @ da @ dn @ __lf_defines? not if
                __lf_extra __lf_extra @ na @ nn @ str_copy strlist_push !
            end
            da @ dn @ str_free
        end
    end
end

#__lf_extras [*, addr | len] -> [*]
# The words that open blocks in the text besides the language's: the test
# library's (test, test-each, property and the fixtures), and those the
# text registers itself (`"NAME" ct-parser-register-block-opener`,
# `block-opener NAME`).
word __lf_extras
    with a n in
        __lf_extra @ dup if
            dup strlist_len upto over swap strlist_get str_free end strlist_free
        else drop end
        strlist_new __lf_extra swap !
        a @ n @ "test" __lf_extra_add a @ n @ "test-each" __lf_extra_add
        a @ n @ "property" __lf_extra_add
        a @ n @ "before-each" __lf_extra_add a @ n @ "after-each" __lf_extra_add
        a @ n @ "before-all" __lf_extra_add a @ n @ "after-all" __lf_extra_add
        0
        with at in
            while at @ n @ < do
                a @ at @ + n @ at @ - "ct-parser-register-block-opener" index_of
                dup 0 < if drop n @ at swap ! continue end
                at @ +
                with k in
                    # (the string just before it: `"NAME" ct-parser-...`)
                    k @ 2 - dup 0 >= if
                        a @ over + c@ 34 == if
                            dup 1 - while dup 0 >= if a @ over + c@ 34 != else 0 end do 1 - end
                            with q e in
                                e @ 0 >= if a @ n @ a @ e @ + 1 + q @ e @ - 1 - __lf_extra_add end
                            end
                        else drop end
                    else drop end
                    at k @ 1 + !
                end
            end
        end
        0
        with at in
            while at @ n @ < do
                a @ at @ + n @ at @ - "block-opener " index_of
                dup 0 < if drop n @ at swap ! continue end
                at @ + 13 +
                with k in
                    # (`block-opener NAME`, at a line's start or after a space)
                    k @ 13 - dup 0 == if drop 1 else 1 - a @ swap + c@ __lf_ws? end if
                        k @
                        while dup n @ < if a @ over + c@ __lf_ws? not else 0 end do 1 + end
                        with e in a @ n @ a @ k @ + e @ k @ - __lf_extra_add end
                    end
                    at k @ !
                end
            end
        end
    end
end

#__lf_defines? [*, addr, len, def_addr | def_len] -> [* | flag]
# 1 when a line of the text starts with the definition ("word upto"
# followed by a space or the line's end; spaces before it too): a
# program's own word of the name, where the stdlib's block is not meant.
word __lf_defines?
    with a n da dn in
        0
        while dup n @ < do
            while dup n @ < if a @ over + c@ dup 32 == swap 9 == or else 0 end do 1 + end
            dup n @ >= if drop 0 ret end
            a @ over + n @ 2 pick - da @ dn @ starts_with? if
                dup dn @ + n @ >= if drop 1 ret end
                a @ over + dn @ + c@ dup 32 == swap 10 == or if drop 1 ret end
            end
            a @ over + n @ 2 pick - 10 index_of_byte
            dup 0 < if 2drop 0 ret end
            + 1 +
        end
        drop 0
    end
end

#__lf_keepends [*, addr | len] -> [* | sl]
# The text's lines, each with its newline (the last one without, when the
# text does not end with one).
word __lf_keepends
    with a n in
        strlist_new 0 0
        with sl i start in
            while i @ n @ < do
                a @ i @ + c@ 10 == if
                    sl @ a @ start @ + i @ start @ - 1 + strlist_push sl swap !
                    start i @ 1 + !
                end
                i i @ 1 + !
            end
            start @ n @ < if sl @ a @ start @ + n @ start @ - strlist_push sl swap ! end
            sl @
        end
    end
end

#__lf_range [*, sb, start | count] -> [* | sb]
# A hunk's range as difflib writes it: START+1 for one line, START,0 for
# none, else START+1,COUNT.
word __lf_range
    with sb st ct in
        ct @ 1 == if sb @ st @ 1 + int>str strbuf_append ret end
        ct @ 0 == if sb @ st @ int>str strbuf_append ",0" strbuf_append ret end
        sb @ st @ 1 + int>str strbuf_append "," strbuf_append ct @ int>str strbuf_append
    end
end

#__lf_hunk [*, sb, a, b, edits, pos, from | to] -> [* | sb]
# The edits from FROM to TO (excluded) as a unified diff's hunk (pos: the
# lines of a and b before each edit, two cells each).
word __lf_hunk
    with sb a b ed pos fr to in
        0 0 fr @
        with na nb k in
            while k @ to @ < do
                ed @ k @ diff_kind
                dup DIFF_ADD != if na na @ 1 + ! end
                DIFF_DEL != if nb nb @ 1 + ! end
                k k @ 1 + !
            end
            sb @ "@@ -" strbuf_append pos @ fr @ 2 * da_get na @ __lf_range
            " +" strbuf_append pos @ fr @ 2 * 1 + da_get nb @ __lf_range " @@\n" strbuf_append drop
            k fr @ !
            while k @ to @ < do
                ed @ k @ diff_kind ed @ k @ diff_index
                with kd ix in
                    kd @ DIFF_SAME == if sb @ 32 strbuf_append_char a @ ix @ strlist_get strbuf_append drop end
                    kd @ DIFF_DEL == if sb @ '-' strbuf_append_char a @ ix @ strlist_get strbuf_append drop end
                    kd @ DIFF_ADD == if sb @ '+' strbuf_append_char b @ ix @ strlist_get strbuf_append drop end
                end
                k k @ 1 + !
            end
        end
        sb @
    end
end

#__lf_udiff [*, name, name_len, old, old_len, new | new_len] -> [*]
# The change as a unified diff (3 lines of context, as difflib's
# unified_diff), on stdout.
word __lf_udiff
    with nm nn oa on fa fn in
        oa @ on @ __lf_keepends fa @ fn @ __lf_keepends
        with a b in
            a @ b @ diff_lines 1024 strbuf_new 64 da_new 0 0 0
            with ed sb pos ai bi k in
                # (each edit's place in a and in b)
                while k @ ed @ diff_len < do
                    pos @ ai @ da_push bi @ da_push pos swap !
                    ed @ k @ diff_kind
                    dup DIFF_ADD != if ai ai @ 1 + ! end
                    DIFF_DEL != if bi bi @ 1 + ! end
                    k k @ 1 + !
                end
                sb @ "--- " strbuf_append nm @ nn @ strbuf_append "\n+++ " strbuf_append
                nm @ nn @ strbuf_append " (formatted)\n" strbuf_append drop
                # (hunks: the changes with 3 kept lines around them, those
                # fewer than 7 kept lines apart in one)
                ed @ diff_len -1 -1 0
                with total hs he i in
                    while i @ total @ < do
                        ed @ i @ diff_kind DIFF_SAME != if
                            hs @ 0 < if
                                i @ 3 - dup 0 < if drop 0 end hs swap !
                            else
                                i @ he @ - 6 > if
                                    sb @ a @ b @ ed @ pos @ hs @ he @ 3 + dup total @ > if drop total @ end __lf_hunk drop
                                    hs i @ 3 - !
                                end
                            end
                            he i @ 1 + !
                        end
                        i i @ 1 + !
                    end
                    hs @ 0 >= if
                        sb @ a @ b @ ed @ pos @ hs @ he @ 3 + dup total @ > if drop total @ end __lf_hunk drop
                    end
                end
                1 sb @ strbuf_data sb @ strbuf_len write_all drop
                sb @ strbuf_free pos @ da_free ed @ diff_free
            end
            a @ strlist_free b @ strlist_free
        end
    end
end

#__lf_usage [*] -> [*, addr | len]
word __lf_usage
    "l2fmt: format L2 source files.

    l2fmt FILE...            rewrite the files in place
    l2fmt --check FILE...    list the files that are not formatted (exit 1 if any)
    l2fmt --diff FILE...     print what would change, as a unified diff
    l2fmt -                  format standard input to standard output

What it changes, and nothing else:
- indentation: 4 spaces for each line whose blocks are still open (the blocks
  a line opens are one level).  A block is a definition (`word ... end`,
  `macro ... ;`, `struct`/`cstruct`/`cunion ... end`, `{ ... }`) or a control
  structure (`if`, `for`, `while`, `begin ... again`, `with`, `match`, the
  stdlib's loops, the test library's `test`, `test-each`, `property` and
  fixtures, a word the file makes a block opener ... `end`); `else`, a closer
  and a `do` that start a line sit at the level of their block's opening
  line; a match clause's body is one level in from its `[PATTERN] =>`.
- spacing: runs of spaces and tabs between tokens become one space; the
  spaces before a trailing comment are kept (at least one); trailing spaces
  go; the file ends with one newline.
- effect comments (`#name [a, b | c] -> [d]`): one space around `->` and
  after each comma, single spaces elsewhere.
Strings, character literals, backtick quotations (also over several lines)
and :asm bodies are left exactly as they are, so the tokens of a file never
change."
end

#l2fmt_run [* | args] -> [* | status]
# The formatter's command line (a string list: FILE..., --check, --diff,
# or - for stdin to stdout): its exit status (1 when --check or --diff
# found a file to change, 2 without files).
word l2fmt_run
    0 0 strlist_new 0 0
    with args check diff files i changed in
        while i @ args @ strlist_len < do
            args @ i @ strlist_get
            with t tn in
                t @ tn @ "--check" streq if check 1 ! end
                t @ tn @ "--diff" streq if diff 1 ! end
                t @ tn @ "--check" streq t @ tn @ "--diff" streq or not if
                    files @ t @ tn @ strlist_push files swap !
                end
            end
            i i @ 1 + !
        end
        files @ strlist_len 0 == if __lf_usage puts 2 ret end
        files @ strlist_len 1 == dup if drop files @ 0 strlist_get "-" streq end
        if
            0 fd_read_all drop
            2dup __lf_universal 2swap str_free
            2dup l2fmt_format 2swap str_free
            2dup 1 -rot write_all drop str_free
            0 ret
        end
        i 0 !
        while i @ files @ strlist_len < do
            files @ i @ strlist_get
            with p pn in
                p @ pn @ file_read not if
                    2drop "l2fmt: cannot read " p @ pn @ str_cat eputs 1 ret
                end
                2dup __lf_universal 2swap str_free
                2dup l2fmt_format
                with oa on fa fn in
                    oa @ on @ fa @ fn @ streq not if
                        changed 1 !
                        diff @ if
                            p @ pn @ oa @ on @ fa @ fn @ __lf_udiff
                        else
                            check @ if
                                "would reformat " p @ pn @ str_cat puts
                            else
                                p @ pn @ fa @ fn @ file_write 0 < if
                                    "l2fmt: cannot write " p @ pn @ str_cat eputs 1 ret
                                end
                                "formatted " p @ pn @ str_cat puts
                            end
                        end
                    end
                    oa @ on @ str_free fa @ fn @ str_free
                end
            end
            i i @ 1 + !
        end
        check @ diff @ or changed @ and if 1 else 0 end
    end
end

#l2fmt_main [*] -> [* | status]
# l2fmt_run on the program's arguments (after its name).
word l2fmt_main
    strlist_new 1
    with sl i in
        while i @ argc < do
            sl @ i @ arg strlist_push sl swap !
            i i @ 1 + !
        end
        sl @ l2fmt_run
    end
end
