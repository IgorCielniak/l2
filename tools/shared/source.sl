# tools/shared/source.sl: L2 source read by a tool: its tokens, the definitions of a
# file and of those it imports, their comments and effects, and the stack
# through a definition
#
#   path text ll_analyse        # the document's; ll_reanalyse after a change
#   ll_ndefs for d in d ll_def_name puts end
#
# The analysis reads the source: the document's tokens, and the
# definitions of it and of the files it imports (followed as the compiler
# follows them, `import PATH as P` under its prefix): words, :asm words,
# macros, constants, globals, externs, callbacks and structs with the
# words they make.  A definition's effect is the one on the lines above
# it, its documentation the comment block above that; the stack after each token of a definition is followed
# from the callees' effects (branches in order).
#
# The language server (tools/lsp/analysis.sl), tools/extract/pieces.sl, tools/extract/repeats.sl, tools/rewrite/rules.sl and
# lev stand on it; it imports none of them.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import smap.sl
import dyn_arr.sl
import float.sl
import ../fmt/layout.sl
import ./effects.sl
import lang/short_circuit.sl
import lang/is.sl

# ---------------------------------------------------------------------------
#  Tokens
# ---------------------------------------------------------------------------
#
# A token is 5 cells in a token list: its start and end (byte offsets in
# the text), its line and column (from 0, the column in bytes) and its
# kind | how far into an :asm word's head it is << 8 (0, 1 after :asm, 2
# after the name: a { there starts the body).
#
# The document's token list can have a hole (__ll_splice): room for more
# tokens, the ones after it with offsets and lines that lack what the
# changes before them added.  ll_tok and ll_ntoks see to it.

const LK_WORD 0
const LK_STRING 1
const LK_CHAR 2
const LK_COMMENT 3
const LK_QUOTE 4        # a backtick's text
const LK_ASM 5          # an :asm body, from { to }
const LK_PUNCT 6        # ( ) [ ] { } ; ,

# The bytes of the white space character at AT (0: none there).
[*, addr:ptr, len:int | at:int] -> [* | size:int]
word __ll_space?
    let a n at in
        at n >= if 0 ret end
        a at + u8@
        let b in
            b is? [32 | 9..13] if 1 ret end
            b 128 < if 0 ret end
        end
        a at + n at - utf8_decode
        let cp size in
            cp is? [133 | 160 | 5760] if size ret end
            cp is? [8192..8202] if size ret end
            cp is? [8232 | 8233 | 8239 | 8287 | 12288] if size ret end
            0
        end
    end
end

[* | byte:int] -> [* | bool]
word __ll_punct?
    let b in
        b is? [40 | 41 | 91 | 93 | 123 | 125 | 59 | 44]
    end
end

global __ll_forms:Map(str int)    # an effect -> which of the texts is its form (-1: it is the form)
global __ll_form_texts:List(str)  # the texts, as comments have effects (freed by ll_free)
global __ll_hole_t                # the token list with a hole (0: none)
global __ll_hole_at               # the tokens before it
global __ll_hole_n                # how many tokens it has room for
global __ll_hole_off              # what the offsets after it lack,
global __ll_hole_line             # and the lines

[*, toks:ptr, start:int, end:int, line:int, col:int | kind:int] -> [* | toks:ptr]
word __ll_push_tok
    let t s e l c k in
        t da_len let n in
            n 5 + t da_cap > if t n 5 + 2 * da_reserve t! end
            t n 5 + !
            t da_data n 8 * + let p in p s ! p 8 + e ! p 16 + l ! p 24 + c ! p 32 + k ! end
        end
        t
    end
end

# Field 0 (start) .. 4 (kind) of token i.
[*, toks:ptr, i:int | field:int] -> [* | any]
word ll_tok
    let t i f in
        t __ll_hole_t @ == if
            i __ll_hole_at @ >= if
                t i __ll_hole_n @ + 5 * f + da_get
                f 2 < if __ll_hole_off @ + ret end
                f 2 == if __ll_hole_line @ + ret end
                f 4 == if 255 band end
                ret
            end
        end
        t i 5 * f + da_get
        f 4 == if 255 band end
    end
end

[* | toks:ptr] -> [* | n:int]
word ll_ntoks
    dup da_len 5 / swap __ll_hole_t @ == if __ll_hole_n @ - end
end

# How far into an :asm word's head the text is before token i.
[*, toks:ptr | i:int] -> [* | state:int]
word __ll_tok_state
    let t i in
        t __ll_hole_t @ == if i __ll_hole_at @ >= if __ll_hole_n @ i+! end end
        t i 5 * 4 + da_get 8 shr
    end
end

# Where the byte next occurs from AT on (escaped ones, after a
# backslash, skipped, but for a comment's newline), or the text's end.
[*, addr:ptr, len:int, at:int | byte:int] -> [* | at:int]
word __ll_skip_to
    let a n at b in
        while at n < do
            a at + u8@
            let c in
                c b == if at ret end
                c 92 == b 96 != and b 10 != and if 1 at+! end
            end
            1 at+!
        end
        n
    end
end

# Whether AT is the * of a function pointer's (*NAME)(: a token of its own.
[*, addr:ptr, len:int | at:int] -> [* | bool]
word __ll_pointer_star?
    let a n at in
        a at + u8@ 42 == at 0 > and not if 0 ret end
        a at + 1 - u8@ 40 != if 0 ret end
        a n at 41 __ll_skip_to
        let e in
            e 1 + n >= if 0 ret end
            a e + 1 + u8@ 40 != if 0 ret end
            a at + e at - 10 index_of_byte 0 <
        end
    end
end

global __ll_pages       # 1 when a text whose tokens were made has a page (html.sl) or a language (highlight.sl)

# The text of the page (html.sl) or the language (highlight.sl) whose `page` or
# `language`, of that many letters, is at AT, on a line that starts at LSTART: from the end of
# `page NAME(...)` up to the `end` in its column; 0 0 when it is none.
[*, addr:ptr, len:int, at:int, lstart:int | letters:int] -> [*, from:int | to:int]
word ll_page_text
    let a n at lstart letters in
        lstart at range i in a i + u8@ is? [32 | 9] not if 0 0 ret end end
        # (`language NAME` in the middle of code is a value and a word)
        letters 8 == at lstart > and if 0 0 ret end
        at letters + let i in
            while i n < and-if a i + u8@ is? [32 | 9] end do 1 i+! end
            i let name in
                while i n < and-if a i + u8@ let c in c is_alnum? c is? ['_' | '-' | '.' | '?'] or end end do 1 i+! end
                name i == name at letters + == or if 0 0 ret end
            end
            while i n < and-if a i + u8@ is? [32 | 9] end do 1 i+! end
            letters 8 == if i n >= or-if a i + u8@ is? [10 | 13 | '#'] end
            else i n < and-if a i + u8@ '(' == end end not if 0 0 ret end
            # (its values, on one line or more)
            0 let open in
                while i n < and-if open 0 > a i + u8@ 10 != or end do
                    a i + u8@ match ['('] => 1 open+! [')'] => -1 open+! ['#'] => a n i 10 __ll_skip_to 1 - i! [_] => end
                    1 i+!
                end
            end
            i let from in
                while i n < do
                    # (i: at a line's end)
                    1 i+!
                    i at lstart - + let e in
                        e 3 + n <= and-if a e + 3 "end" streq end and-if e 3 + n == or-if a e + 3 + u8@ is? [32 | 9 | 10 | 13 | '#'] end end if
                            1 e i range k in a k + u8@ is? [32 | 9] not if drop 0 end end
                            if from i ret end
                        end
                    end
                    a n i 10 __ll_line_end i!
                end
                from n
            end
        end
    end
end

# Where the line that AT is in ends.
[*, addr:ptr, len:int, at:int | byte:int] -> [* | at:int]
word __ll_line_end let a n at b in while at n < and-if a at + u8@ b != end do 1 at+! end at end end

# Where the L2 code in a page's text that starts at the { at AT ends: at its }.
[*, addr:ptr, len:int | at:int] -> [* | at:int]
word __ll_page_code
    0 let a n at depth in
        while at n < do
            a at + u8@ match
                ['{'] => 1 depth+!
                ['}'] => -1 depth+! depth 0 == if at ret end
                ['"'] => a n at 1 + '"' __ll_skip_to at!
                ['\''] => a n at 1 + '\'' __ll_skip_to let e in e at 12 + < if e at! end end
                [_] =>
            end
            1 at+!
        end
        n
    end
end

# The text's tokens (comments included), in order.
[*, addr:ptr | len:int] -> [* | toks:ptr]
word ll_tokens
    # (most texts have no more than a cell for two bytes)
    dup 2 / 64 + da_new 0 0 0 0 0 -1 0 0 __ll_lex drop
end

# The end of the word from s to e with a ( after it: past its ) where a type
# stands (after a name's `:`, `as` or a field's name), else e.
[*, addr:ptr, len:int, toks:ptr, s:int | e:int] -> [* | end:int]
word __ll_type_end
    let a n toks s e in
        a s + e s - ':' index_of_byte let c in
            c 0 > and-if c e s - 1 - < end or-if
                toks ll_ntoks let k in
                    k 0 > and-if a toks k 1 - 0 ll_tok + toks k 1 - 1 ll_tok toks k 1 - 0 ll_tok - "as" streq end or-if
                        k 1 > and-if a toks k 2 - 0 ll_tok + toks k 2 - 1 ll_tok toks k 2 - 0 ll_tok - "field" streq end
                    end
                end
            end not if e ret end
        end
        0 e
        let open i in
            while i n < and-if a i + u8@ is? [10 | '"' | '#' | '`'] not end do
                a i + u8@ match
                    ['('] => 1 open+!
                    [')'] => -1 open+! open 0 == if i 1 + ret end
                    [_] =>
                end
                1 i+!
            end
        end
        e
    end
end

# Whether a ( behind the list's token k, or the one after it, can be its own for what is
# before k (__ll_type_end).
[*, addr:ptr, len:int, toks:ptr | k:int] -> [* | bool]
word __ll_before_type?
    let a n toks k in
        k 0 > and-if a n toks k 1 - ll_text is? ["as" | "field"] end or-if
            k 1 > and-if a n toks k 2 - ll_text "field" streq end
        end
    end
end

# The text's tokens from the offset AT on added to TOKS (its line, where
# the line starts, and an :asm head's state there).  With an OLD token
# list (not 0) it stops at the first token on a line that starts after
# FROM that is one of OLD's, from its token I on, DELTA bytes further, in the
# same state: I is that token, or how many OLD has.
[*, addr:ptr, len:int, toks:ptr, at:int, line:int, lstart:any, asm:int, old:ptr, i:int, from:int | delta:int] -> [*, toks:ptr | i:int]
word __ll_lex
    # (of the page it is in: its text, and where the code in it that was reached ends)
    0 0 0 let a n toks at line lstart asm old oi from delta pfrom pto pcode in
        while at n < do
            at pfrom >= at pto < and at pcode >= and if
                # (at the } of code, or in the text)
                at pcode == pcode 0 > and if
                    toks at at 1 + line at lstart - LK_PUNCT __ll_push_tok toks! 1 at+! 0 pcode!
                    continue
                end
                a at + u8@ let c in
                    c '{' == at 1 + pto < and if
                        a at + 1 + u8@ let k in
                            k '{' == if 2 at+! continue end
                            k is? ['}' | '#' | 32 | 9 | 10] not if
                                toks at at 1 + line at lstart - LK_PUNCT __ll_push_tok toks!
                                a pto at __ll_page_code pcode! 1 at+!
                                continue
                            end
                        end
                    end
                    1 at+!
                    c 10 == if 1 line+! at lstart! end
                end
                continue
            end
            a at + u8@ let b in b 128 < if b 32 == b 9 - 5 u< or else a n at __ll_space? end end
            let sp in
                sp if
                    a at + u8@ 10 == if
                        1 line+! at 1 + lstart!
                        # (the next line's indentation)
                        1 at+!
                        while at 8 + n <= and-if a at + @ 0x2020202020202020 == end do 8 at+! end
                    else
                        sp at+!
                    end
                else
                    old if
                        lstart from > if
                            old ll_ntoks at delta -
                            let on want in
                                while oi on < and-if old oi 0 ll_tok want < end do 1 oi+! end
                                oi on < if
                                    old oi 0 ll_tok want == if old oi __ll_tok_state asm == if
                                        ll_doc_text @ ll_doc_n @ old oi __ll_before_type? a n toks toks ll_ntoks __ll_before_type? or not if
                                            toks oi ret
                                        end
                                    end end
                                end
                            end
                        end
                    end
                    a at + u8@ at line at lstart -
                    let b s l c in
                        b 35 == if
                            # (a comment, to the end of the line)
                            a at + n at - 10 index_of_byte let k in k 0 < if n else at k + end end
                            let e in
                                toks s e l c LK_COMMENT asm 8 shl bor __ll_push_tok toks!
                                e at!
                            end
                        else
                            asm 2 == b 123 == and if
                                # (an :asm body, raw to its })
                                a n at 125 __ll_skip_to 1 + n min
                                let e in
                                    toks s e l c LK_ASM asm 8 shl bor __ll_push_tok toks!
                                    s
                                    while dup e < do
                                        a over + u8@ 10 == if 1 line+! dup 1 + lstart! end
                                        1 +
                                    end
                                    drop
                                    e at! 0 asm!
                                end
                            else
                                b is? [34 | 96] if
                                    # (a string or a backtick's text, to its closing quote)
                                    a n at 1 + b __ll_skip_to 1 + n min
                                    let e in
                                        toks s e l c b 34 == if LK_STRING else LK_QUOTE end asm 8 shl bor __ll_push_tok
                                        toks!
                                        s
                                        while dup e < do
                                            a over + u8@ 10 == if 1 line+! dup 1 + lstart! end
                                            1 +
                                        end
                                        drop
                                        e at!
                                    end
                                else
                                    b __ll_punct? b 42 == and-if a n s __ll_pointer_star? end or if
                                        toks s s 1 + l c LK_PUNCT asm 8 shl bor __ll_push_tok toks!
                                        1 at+!
                                    else
                                        a n at __ll_word_end
                                        let e kind in
                                            # (a type's brackets are its own: `xs:List(str)`)
                                            kind LK_WORD == e n < and-if a e + u8@ '(' == end and if a n toks s e __ll_type_end e! end
                                            toks s e l c kind asm 8 shl bor __ll_push_tok toks!
                                            e at!
                                            # (html.sl's page, highlight.sl's language: their text is none of L2's)
                                            asm 0 == and-if a s + e s - is? ["page" | "language"] end if
                                                a n s lstart e s - ll_page_text let pf pt in
                                                    pt if pf pfrom! pt pto! 0 pcode! 1 __ll_pages! end
                                                end
                                            end
                                            # (a newline between quotes)
                                            kind LK_CHAR == if
                                                s 1 + e range j in a j + u8@ 10 == if 1 line+! j 1 + lstart! end end
                                            end
                                            # (`:asm NAME ... {`: the body after it)
                                            a s + e s - ":asm" streq if 1 asm! else
                                                asm 1 == if 2 asm! end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
        toks old if old ll_ntoks else 0 end
    end
end

# The bytes a word ends before, a bit each: white space " # ( ) , ; and, from 64 on,
# [ ] ` { }
const __LL_ENDS 0x0800130D00003E00
const __LL_ENDS_64 0x2800000128000000

# Where the word (or character literal) at AT ends: at white space, a
# punctuation byte, a string, a backtick or a comment.
[*, addr:ptr, len:int | at:int] -> [*, end:int | kind:int]
word __ll_word_end
    let a n at in
        a at + u8@ 39 == at 2 + n < and if
            # ('x', '\x', '\xNN', a character of more bytes)
            a n at 1 + 39 __ll_skip_to
            dup n < over at 12 + < and if 1 + LK_CHAR ret end
            drop
        end
        at
        begin
            dup n >= if break end
            a over + u8@
            let b in
                b 64 < if __LL_ENDS b shr 1 band
                elif b 128 < if __LL_ENDS_64 b 64 - shr 1 band
                else a n 2 pick __ll_space? end
            end
            if break end
            1 +
        again
        # (a [] right after a word is a part of it: S.tags[])
        dup 1 + n < if a over + u8@ 91 == a 2 pick 1 + + u8@ 93 == and if 2 + end end
        LK_WORD
    end
end

# Token i's text.
[*, addr:ptr, len:int, toks:ptr | i:int] -> [*, addr:ptr | len:int]
word ll_text
    let a n t i in
        a t i 0 ll_tok + t i 1 ll_tok t i 0 ll_tok -
    end
end

# After the name and the declaration of operands (`[*, a:any:rax | b:any:rbx] -> [* | c:any:rax]`) of the :asm word at token i: its body, or the text's end.
[*, toks:ptr | i:int] -> [* | j:int]
word ll_asm_decl_end
    let t i in
        i 1 +
        while dup t ll_ntoks < and-if t over 4 ll_tok LK_ASM != end do 1 + end
    end
end

# The token after the effect above a word that starts at token i (i: none
# does).
[*, addr:ptr, len:int, toks:ptr | i:int] -> [* | j:int]
word ll_effect_tokens
    let a n t i in
        t i 4 ll_tok LK_WORD == if i ret end
        a t i 0 ll_tok + u8@ '[' != if i ret end
        a n t i 0 ll_tok _ll_effect_at
        let stop in
            stop 0 < if i ret end
            i 1 + while dup t ll_ntoks < and-if t over 0 ll_tok stop < end do 1 + end
        end
    end
end

# Whether token i, in an :asm word's declaration, names an operand.
[*, addr:ptr, len:int, toks:ptr | i:int] -> [* | bool]
word ll_asm_operand?
    let a n t i in
        t i 4 ll_tok LK_WORD != if 0 ret end
        a n t i ll_text
        let wa wn in
            wa wn is? ["*" | "->" | "|" | "R:"] not
        end
    end
end

# ---------------------------------------------------------------------------
#  Files and definitions
# ---------------------------------------------------------------------------
#
# The analysis of a document: the files read (each its path and text, and
# its tokens), and the definitions found, 8 cells each: the name (a string
# of its own), its kind, the file, the start of its name token, the start
# of the token that defines it (for its comments), and its effect when it
# is not a comment's (a string, or 0 0).

const LD_WORD 0
const LD_ASM 1
const LD_MACRO 2
const LD_CONST 3
const LD_GLOBAL 4
const LD_EXTERN 5
const LD_STRUCT 6
const LD_FIELD 7        # a word a struct makes
const LD_CALLBACK 8
const LD_ENUM 9         # enum.sl's: an enum's, bits' or variant's type
const LD_MEMBER 10      # and its member or case

global ll_paths:List(str)       # the files' paths
global ll_texts:List(str)       # their texts
global ll_toks:List(List(int))  # their token lists
global ll_seen:Map(str int)     # path -> file index (with "PREFIX\n" before it for a prefixed import)
global ll_defs                  # the definitions
global ll_names:Map(str int)    # name -> the newest definition's index
global ll_made:List(str)        # the names the stacks made (a|b, name.ptr)
global ll_made_at:Map(str ptr)  # each by its text
global ll_root                  # the L2 tree (its stdlib is ROOT/stdlib)
global ll_root_n
global ll_doc_text              # the document's own text (its file is file 0)
global ll_doc_n
global ll_kept                  # 1 when ll_reanalyse kept the last analysis's definitions and only moved them
global ll_kept_toks             # 1 when it kept the document's tokens, its definitions moved or made again:
global ll_kept_from             # ... the text before this offset is as it was,
global ll_kept_to               # ... and so is the old one's from here on,
global ll_kept_off              # ... now this many bytes further
global __ll_stamps:List(int)    # when each file was changed last, as it was read (the document: 0)
global __ll_was:List(any)       # the files the analysis before had read: 6 cells each, a path, a text, the
                                # tokens (0: taken over) and the time it was changed
global __ll_was_at              # the one after the last that was taken over
global __ll_missed:List(str)    # the imports that named no file: a directory, a path each
global __ll_paged               # 1 when the document has a page or a language (its tokens set __ll_pages)
global __ll_over:List(int)      # the document's definitions of a name there was: the one's index, the index before
# Where the scan of the document can go on from, its tokens up to there the same
# (__ll_rescan): after its last import, and every 32 definitions or so.  3 cells each: the
# start of the last token gone through (-1: none), how many definitions there are then, and
# the start of the last token read for them
global __ll_points:List(int)

# Field 0 (name) .. 7 of definition i.
[*, i:int | field:int] -> [* | any]
word ll_def
    let i f in ll_defs @ i 8 * f + da_get end
end

[*] -> [* | n:int]
word ll_ndefs ll_defs @ da_len 8 / end

[* | i:int] -> [*, addr:ptr | len:int]
word ll_def_name dup 0 ll_def swap 1 ll_def end

# A definition (the name, a new string, taken; the effect copied).
[*, name:ptr, name_len:int, kind:int, file:int, at:int, keyword:any, effect:ptr | effect_len:int] -> [*]
word _ll_add_def
    let na nn k f at kw ea en in
        na nn
        let ca cn in
            f 0 == if ll_names@ ca cn smap_find if __ll_over@ ll_ndefs da_push swap da_push __ll_over! else drop end end
            ll_names@ ca cn ll_ndefs smap_set ll_names!
            en if ea en str_copy else 0 0 end
            let xa xn in
                ll_defs @ ca da_push cn da_push k da_push f da_push at da_push kw da_push
                xa da_push xn da_push ll_defs!
            end
        end
    end
end

# The definition the name means (the newest), or -1.
[*, name:ptr | name_len:int] -> [* | index:int]
word ll_find
    ll_names@ -rot smap_find not if drop -1 end
end

# The length of NAME in a global's NAME@, NAME! or NAME+!, and in the NAME:TYPE it is
# made with, else 0 (a word defined with that name is none of them).
[*, name:ptr | name_len:int] -> [* | len:int]
word ll_global_part
    let a n in
        n 2 < if 0 ret end
        a n ':' index_of_byte dup 0 > if
            a over ll_find dup 0 >= if 2 ll_def LD_GLOBAL == if ret end else drop end
        end
        drop
        a n + 1 - u8@
        dup '@' != swap '!' != and if 0 ret end
        a n ll_find 0 >= if 0 ret end
        a n + 1 - u8@ '!' == a n + 2 - u8@ is? ['+' | '-'] and n 2 > and if
            a n 2 - ll_find dup 0 >= if 2 ll_def LD_GLOBAL == if n 2 - ret end else drop end
        end
        a n 1 - ll_find dup 0 >= if 2 ll_def LD_GLOBAL == if n 1 - ret end else drop end
        0
    end
end

# The definition a word of the text comes from: ll_find's, or the global whose
# NAME@, NAME! or NAME+! it is; -1 for none.
[*, name:ptr | name_len:int] -> [* | index:int]
word ll_named
    let a n in a n ll_global_part dup if a swap else drop a n end ll_find end
end

# Takes back the document's definitions from this index on.
[* | from:int] -> [*]
word ll_drop_defs
    let from in
        ll_ndefs from - 0 max for j in
            ll_ndefs 1 - j - dup ll_def_name
            let d na nn in
                __ll_over@ da_len dup if drop __ll_over@ dup da_len 2 - da_get d == end if
                    # (the definition before it has the name again)
                    ll_names@ na nn __ll_over@ da_last smap_set ll_names!
                    __ll_over@ dup da_len 2 - da_truncate __ll_over!
                else
                    ll_names@ na nn smap_remove drop ll_names!
                end
                d 7 ll_def 0 > if d 6 ll_def d 7 ll_def str_free end
                na nn str_free
            end
        end
        ll_defs @ from ll_ndefs min 8 * da_truncate ll_defs!
    end
end

# realpath of a new string, which it frees.
[*, path:ptr | path_len:int] -> [*, addr:ptr, len:int | ok:bool]
word __ll_real
    2dup realpath not
    let pa pn ra rn ok in
        pa pn str_free
        ok if ra rn 1 else ra rn str_free 0 0 0 end
    end
end

# The file an import names: in the importing file's directory, then the
# L2 tree and its stdlib (a new string, resolved).
[*, dir:ptr, dir_len:int, path:ptr | path_len:int] -> [*, addr:ptr|0, len:int | ok:bool]
word __ll_resolve
    let da dn pa pn in
        pa u8@ 47 == if
            pa pn str_copy __ll_real ret
        end
        da dn pa pn path_join __ll_real dup if ret end
        drop 2drop
        ll_root @ ll_root_n @ pa pn path_join __ll_real dup if ret end
        drop 2drop
        ll_root @ ll_root_n @ "stdlib" path_join 2dup pa pn path_join 2swap str_free __ll_real dup if ret end
        drop 2drop
        0 0 0
    end
end

# A file read for the analysis: its index.
[*, path:ptr, path_len:int, text:ptr, text_len:int, toks:List(int) | changed:int] -> [* | file:int]
word __ll_file
    let pa pn ta tn toks changed in
        ll_paths@ strlist_len
        ll_paths@ pa pn str_copy strlist_push ll_paths!
        ll_texts@ ta tn strlist_push ll_texts!
        ll_toks@ toks da_push ll_toks!
        __ll_stamps@ changed da_push __ll_stamps!
    end
end

# The text and the tokens the analysis before had of a file, when it was changed then the
# last time (toks 0: it has none).
[*, path:ptr, path_len:int | changed:int] -> [*, text:ptr, text_len:int | toks:List(int)|0]
word __ll_take_file
    let pa pn changed in
        # (mostly the next one)
        __ll_was@ dup if da_len 6 / end let n in
            n for i in
                __ll_was_at @ i + dup n >= if n - end let k in
                    __ll_was@ da_data k 48 * + let c in
                        c 32 + @ c 40 + @ changed == and changed 0 != and if
                            c @ c 8 + @ pa pn streq if
                                k 1 + __ll_was_at! c 16 + @ c 24 + @ c 32 + @ c 32 + 0 ! ret
                            end
                        end
                    end
                end
            end
        end
        0 0 0
    end
end

# The files of the analysis before that were not taken over freed.
[*] -> [*]
word __ll_was_free
    __ll_was@ da_len 6 / for i in
        __ll_was@ da_data i 48 * + let c in
            c @ c 8 + @ str_free
            c 32 + @ if c 16 + @ c 24 + @ str_free c 32 + @ da_free end
        end
    end
    __ll_was@ da_free 0 __ll_was!
end

[* | file:int] -> [*, addr:ptr | len:int]
word _ll_ftext ll_texts@ swap strlist_get end

[* | file:int] -> [* | toks:any]
word _ll_ftoks ll_toks@ swap da_get end

# The line the definition's name is on (from 1).
[* | def:int] -> [* | line:any]
word ll_def_line let d in d 3 ll_def _ll_ftoks d 3 ll_def d 4 ll_def ll_tok_index 2 ll_tok 1 + end end

[*, toks:ptr | i:int] -> [* | line:any]
word __ll_line_of 2 ll_tok end

# Token i of the file's text.
[*, file:int | i:int] -> [*, addr:ptr | len:int]
word _ll_tok_text
    let f i in
        f _ll_ftext f _ll_ftoks i ll_text
    end
end

[*, file:int | i:int] -> [* | kind:any]
word _ll_tok_kind swap _ll_ftoks swap 4 ll_tok end

# The next token after i that is not a comment (the count of tokens when
# there is none).
[*, file:int | i:int] -> [* | j:int]
word _ll_next
    let f i in
        f _ll_ftoks ll_ntoks
        i 1 +
        while 2dup > dup if drop f over _ll_tok_kind LK_COMMENT == end do 1 + end
        nip
    end
end

# str_cat that frees its first string.
[*, a:ptr, a_len:int, b:ptr | b_len:int] -> [*, addr:ptr | len:int]
word __ll_cat_on
    let a an b bn in
        a an b bn str_cat a an str_free
    end
end

# The name under the prefix ("P.name"; the name itself for none), a new
# string.
[*, prefix:ptr, prefix_len:int, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __ll_name
    let pa pn a n in
        pn 0 == if a n str_copy ret end
        pa pn "." str_cat a n __ll_cat_on
    end
end

# __ll_name of the name with the suffix.
[*, prefix:ptr, prefix_len:int, addr:ptr, len:int, suffix:ptr | suffix_len:int] -> [*, addr:ptr | len:int]
word __ll_name_with
    str_cat
    let pa pn a n in
        pa pn a n __ll_name a n str_free
    end
end

# The effect with the names of two types for its $S and $T (a new string).
[*, effect:ptr, effect_len:int, own:ptr, own_len:int, type:ptr | type_len:int] -> [*, addr:ptr | len:int]
word __ll_say
    let ea en sa sn ta tn in
        ea en "$S" sa sn replace
        let a n in a n "$T" ta tn replace a n str_free end
    end
end

# One of the words of a struct's field (base: STRUCT.FIELD), its $S the struct, its
# $T the field's type.
[*, prefix:ptr, prefix_len:int, base:ptr, base_len:int, type:ptr, type_len:int, file:int, at:int, keyword:any, suffix:ptr, suffix_len:int, effect:ptr | effect_len:int] -> [*]
word __ll_field_word
    let pa pn ba bn ta tn f at kw xa xn ea en in
        ea en ba ba bn '.' index_of_byte ta tn __ll_say
        let a n in
            pa pn ba bn xa xn __ll_name_with LD_FIELD f at kw a n _ll_add_def
            a n str_free
        end
    end
end

# The type of the value a field of that type has.
[*, type:ptr | len:int] -> [*, addr:ptr | len:int]
word __ll_shown_type
    let a n in
        a n _ll_number? if "int" ret end
        a n match
            # (`field x` alone: the next field is read)
            ["field" | "end" | "="] => "any"
            ["f32" | "f64" | "float" | "double"] => "float"
            ["u8" | "u16" | "u32" | "u64" | "i8" | "i16" | "i32" | "i64" | "char" | "short" | "long" | "unsigned" | "signed" | "size_t"] => "int"
            [_] => a n
        end
        # (a C type, `struct X *`)
        2dup ' ' index_of_byte 0 >= if 2drop "ptr" end
    end
end

# The type after a field's name at token `at`: the definition of the struct
# it is (-1: none), whether @ and ! read and set it, and whether it is an
# array (2: one of open length, `...`).
[*, prefix:ptr, prefix_len:int, file:int | at:int] -> [*, struct:any, scalar:int | array:int]
word __ll_field_type
    let pa pn f at in
        f at _ll_next
        let t_ in
            f t_ _ll_tok_text "struct" streq if f t_ _ll_next t_! end
            t_ f _ll_ftoks ll_ntoks >= if -1 1 0 ret end
            f t_ _ll_tok_text
            let ta tn in
                pa pn ta tn __ll_name
                let na nn in
                    # (a kind has no .size)
                    na nn ".size" str_cat 2dup ll_find 0 >= rot rot str_free if na nn ll_find else -1 end
                    na nn str_free
                    # (`field x` alone: a cell)
                    ta tn is? ["field" | "end" | "="] if 1 0 ret end
                    ta tn _ll_number? if ta tn is? ["1" | "2" | "4" | "8"] else 1 end
                    # (a count: the last token before the next field or end)
                    f t_ _ll_next t_!
                    while t_ f _ll_ftoks ll_ntoks < do
                        f t_ _ll_tok_text
                        let xa xn in
                            # (after the = its value where it is not named)
                            xa xn is? ["field" | "cfield" | "end" | "="] if 0 ret end
                            xa xn _ll_number? if 1 ret end
                            xa xn is? ["..."] if 2 ret end
                        end
                        f t_ _ll_next t_!
                    end
                    0
                end
            end
        end
    end
end

# The type after a field's name at token `at`, as an effect has it.
[*, file:int | at:int] -> [*, addr:ptr | len:int]
word __ll_field_type_name
    let f at in
        f at _ll_next at!
        at f _ll_ftoks ll_ntoks >= if "any" ret end
        f at _ll_tok_text "struct" streq if f at _ll_next at! end
        at f _ll_ftoks ll_ntoks >= if "any" ret end
        f at _ll_tok_text __ll_shown_type
    end
end

# The words a struct's field makes: S.F.offset, S.F.size, S.F.addr, S.F@
# and S.F!, an array's S.F.count, S.F[], S.F@[] and S.F![], and those of the
# fields of a struct in it (S.F.G@).
[*, prefix:ptr, prefix_len:int, file:int, struct:int, keyword:any, field:int | at:int] -> [*]
word __ll_field_words
    let pa pn f s kw fl at in
        f s _ll_tok_text "." str_cat f fl _ll_tok_text __ll_cat_on
        let ba bn in
            pa pn f fl __ll_field_type f fl __ll_field_type_name
            let inner scalar array ta tn in
                pa pn ba bn ta tn f at kw ".offset" "[*] -> [* | int]" __ll_field_word
                array 2 != if pa pn ba bn ta tn f at kw ".size" "[*] -> [* | int]" __ll_field_word end
                pa pn ba bn ta tn f at kw ".addr" inner 0 >= if "[* | $S] -> [* | $T]" else "[* | $S] -> [* | ptr]" end __ll_field_word
                array if
                    array 2 != if pa pn ba bn ta tn f at kw ".count" "[*] -> [* | int]" __ll_field_word end
                    pa pn ba bn ta tn f at kw "[]" inner 0 >= if "[*, $S | index:int] -> [* | $T]" else "[*, $S | index:int] -> [* | ptr]" end __ll_field_word
                end
                inner 0 >= if
                    array not if pa pn ba bn f at kw inner __ll_inner_words end
                elif scalar if
                    pa pn ba bn ta tn f at kw array if "@[]" "[*, $S | index:int] -> [* | $T]" else "@" "[* | $S] -> [* | $T]" end __ll_field_word
                    pa pn ba bn ta tn f at kw array if "![]" "[*, $S, index:int | $T] -> [*]" else "!" "[*, $S | $T] -> [*]" end __ll_field_word
                end
            end
            ba bn str_free
        end
    end
end

# The effect of an inner struct's word with $S, the outer one, for its struct, the
# first item (a new string).
[*, effect:ptr | len:int] -> [*, addr:ptr | len:int]
word __ll_outer
    let a n in
        a n "[*, " starts_with? if 4 elif a n "[* | " starts_with? if 5 else 0 end dup
        let from to in
            from if
                while to n < and-if a to + u8@ ",] " rot index_of_byte 0 < end do 1 to+! end
                a from "$S" str_cat a to + n to - __ll_cat_on
            else a n str_copy end
        end
    end
end

# The words of the fields of the struct def, in the field `base` of another.
[*, prefix:ptr, prefix_len:int, base:ptr, base_len:int, file:int, at:int, keyword:any | def:int] -> [*]
word __ll_inner_words
    let pa pn ba bn f at kw d in
        # (a field of the struct's own type adds to its words while they are
        # read: only those there now)
        d ll_def_name nip
        d 1 + ll_ndefs
        let sn i nd in
            while i nd < and-if i 2 ll_def LD_FIELD == i ll_def_name d ll_def_name starts_with? and end do
                i ll_def_name sn - swap sn + swap
                let xa xn in
                    # (the struct's own .size and .align and its .[] are at its name)
                    i 4 ll_def d 4 ll_def != if
                        i ll_effect __ll_outer
                        let ea en in pa pn ba bn "" f at kw xa xn ea en __ll_field_word ea en str_free end
                    end
                end
                1 i+!
            end
        end
    end
end

# Whether the `struct` at token i is a part of a C type (a cfield's or a C
# declaration's), not a definition.
[*, file:int | i:int] -> [* | bool]
word __ll_type_name?
    let f i in
        i 0 > if f i 1 - _ll_tok_text else "" end
        let a n in
            a n is? ["extern" | "callback" | "(" | "," | "const" | "field" | "cfield"] if 1 ret end
        end
        i 1 > and-if f i 2 - _ll_tok_text "cfield" streq end
    end
end

# Whether the definition is a template's (its keyword).
[* | def:int] -> [* | bool]
word __ll_template_def?
    let d in
        d 0 < if 0 ret end
        d 3 ll_def _ll_ftext d 5 ll_def - swap d 5 ll_def + swap "template" starts_with?
    end
end

# Whether the struct with its name at token i ends in an array of open length.
[*, file:int | i:int] -> [* | bool]
word __ll_open?
    0 let f i was in
        while i f _ll_ftoks ll_ntoks < do
            f i _ll_tok_text let a n in
                a n "end" streq if was ret end
                a n is? ["..."] was!
            end
            f i _ll_next i!
        end
        0
    end
end

# A struct's definitions, from its keyword at token i: the struct, its
# size (and align), and its fields' words; the token after its end.
[*, prefix:ptr, prefix_len:int, file:int, i:int | keyword:int] -> [* | j:int]
word __ll_struct
    let pa pn f i kw in
        f i _ll_next
        let s in
            s f _ll_ftoks ll_ntoks >= if s ret end
            pa pn f s _ll_tok_text __ll_name
            let na nn in
                na nn ll_find let was in
                    na nn LD_STRUCT f f _ll_ftoks s 0 ll_tok f _ll_ftoks i 0 ll_tok 0 0 _ll_add_def
                    # (in a template its name is the template)
                    was __ll_template_def? if ll_names@ na nn was smap_set ll_names! end
                end
                pa pn na nn ".size" __ll_name_with LD_FIELD f f _ll_ftoks s 0 ll_tok
                f _ll_ftoks i 0 ll_tok "[*] -> [* | int]" _ll_add_def
                kw 0 > if
                    pa pn na nn ".align" __ll_name_with LD_FIELD f f _ll_ftoks s 0 ll_tok
                    f _ll_ftoks i 0 ll_tok "[*] -> [* | int]" _ll_add_def
                end
                # (one that ends in an array of open length: no array of them has
                # a step, but its size with room for n)
                f s __ll_open? let open in
                    pa pn na nn open if ".size_for" else ".[]" end __ll_name_with LD_FIELD f f _ll_ftoks s 0 ll_tok
                    f _ll_ftoks i 0 ll_tok open if "[* | count:int] -> [* | int]" else "[*, $S | index:int] -> [* | $S]" end na nn "" __ll_say
                    let ea en in ea en _ll_add_def ea en str_free end
                end
            end
            f s _ll_next
            let j in
                while j f _ll_ftoks ll_ntoks < do
                    f j _ll_tok_text
                    let ta tn in
                        ta tn "end" streq if f j _ll_next ret end
                        ta tn is? ["field" | "cfield"] if
                            f j _ll_next
                            let fl in
                                fl f _ll_ftoks ll_ntoks < if
                                    pa pn f s f _ll_ftoks i 0 ll_tok fl
                                    f _ll_ftoks fl 0 ll_tok __ll_field_words
                                    # (a field may be called `end` or `field`)
                                    fl j!
                                end
                            end
                        end
                    end
                    f j _ll_next j!
                end
                j
            end
        end
    end
end

# The text after token i up to the end of its line (or a comment).
[*, file:int | i:int] -> [*, addr:ptr | len:int]
word __ll_line_rest
    let f i in
        f _ll_ftext f _ll_ftoks i 1 ll_tok
        let a n s in
            s
            while dup n < dup if drop a over + u8@ dup 10 != swap 35 != and end do 1 + end
            a s + swap s -
        end
    end
end

# The rest of an extern's line has `(*` first: a function pointer's word.
[*, addr:ptr | len:int] -> [* | bool]
word __ll_fnptr?
    let la ln in
        la ln 40 index_of_byte
        let paren in
            paren 0 > and-if la paren + 1 + ln paren - 1 - ltrim "*" starts_with? end
        end
    end
end

# A function pointer's word: its effect its signature, the address last.
[*, prefix:ptr, prefix_len:int, file:int | i:int] -> [*]
word __ll_extern_fnptr
    let pa pn f i in
        f _ll_ftoks i 0 ll_tok
        f i __ll_line_rest
        let kw la ln in
            la ln 40 index_of_byte la ln "*" index_of 1 + la ln ")" index_of la ln ")" last_index_of
            let paren star close fin in
                la star + close star - trim la paren trim
                la ln "(" close index_of_from 1 +
                let na nn ra rn open in
                    nn 0 <= open 0 <= or fin open < or if ret end
                    la open + fin open - trim
                    let xa xn in
                        "[" str_copy xa xn "void" streq xn 0 == or not if xa xn __ll_cat_on ", " __ll_cat_on end
                        "ptr " __ll_cat_on na nn __ll_cat_on "] -> [" __ll_cat_on
                        ra rn "void" streq if "" else ra rn end __ll_cat_on "]  (C function pointer)" __ll_cat_on
                        let ea en in
                            pa pn na nn __ll_name LD_EXTERN f
                            na f _ll_ftext drop - kw ea en _ll_add_def
                            ea en str_free
                        end
                    end
                end
            end
        end
    end
end

# An extern's definition, from its keyword at token i: the C form's
# (`extern RET NAME(TYPE name, ...)`: the word before the `(`, its effect
# its signature), a function pointer's (`extern RET (*NAME)(TYPE name,
# ...)`) or the raw form's (`extern NAME IN OUT`).
[*, prefix:ptr, prefix_len:int, file:int | i:int] -> [*]
word __ll_extern
    let pa pn f i in
        f i __ll_line_rest __ll_fnptr? if pa pn f i __ll_extern_fnptr ret end
        f _ll_ftoks i 0 ll_tok
        f i __ll_line_rest 2dup 40 index_of_byte
        let kw la ln paren in
            paren 0 > if
                la paren trim
                let ha hn in
                    # (the name: the last word before the `(`, the result the rest)
                    ha hn " " last_index_of ha hn "\t" last_index_of max
                    let sp in
                        ha sp 1 + + hn sp - 1 -
                        sp 0 < if ha 0 else ha sp trim end
                        let na nn ra rn in
                            la ln ")" last_index_of paren max
                            let close in
                                la paren + 1 + close paren - 1 - trim
                                2dup "void" streq if 2drop "" end "[" 2swap str_cat "] -> [" __ll_cat_on
                                ra rn "void" streq if "" else ra rn end __ll_cat_on "]  (C function)" __ll_cat_on
                                let ea en in
                                    pa pn na nn __ll_name LD_EXTERN f
                                    na f _ll_ftext drop - kw ea en _ll_add_def
                                    ea en str_free
                                end
                            end
                        end
                    end
                end
            else
                la ln split_ws
                let ws in
                    ws strlist_len 0 > if
                        ws strlist_len 3 >= if
                            ws 1 strlist_get " in -> " str_cat ws 2 strlist_get __ll_cat_on " out" __ll_cat_on
                        else
                            "" str_copy
                        end
                        let ea en in
                            pa pn ws 0 strlist_get __ll_name LD_EXTERN f
                            ws 0 strlist_get drop f _ll_ftext drop - kw ea en _ll_add_def
                            ea en str_free
                        end
                    end
                    ws strlist_free
                end
            end
        end
    end
end

# A callback's word NAME.cb, from its keyword at token i
# (`callback RET NAME(...)`).
[*, prefix:ptr, prefix_len:int, file:int | i:int] -> [*]
word __ll_callback
    let pa pn f i in
        f i __ll_line_rest 2dup 40 index_of_byte
        let la ln paren in
            paren 0 > if
                la paren trim 2dup " " last_index_of 1 +
                let ha hn sp in
                    pa pn ha sp + hn sp - ".cb" __ll_name_with LD_CALLBACK f
                    ha sp + f _ll_ftext drop - f _ll_ftoks i 0 ll_tok "[*] -> [* | ptr]" _ll_add_def
                end
            end
        end
    end
end

# The definition of the name after token i (word, :asm, macro, const,
# global).
[*, prefix:ptr, prefix_len:int, file:int, i:int | kind:int] -> [*]
word __ll_simple
    let pa pn f i k in
        f i _ll_next
        let j in
            j f _ll_ftoks ll_ntoks >= if ret end
            f j _ll_tok_kind LK_WORD != if ret end
            # (`global NAME:TYPE`: the name ends at the colon)
            pa pn f j _ll_tok_text k LD_GLOBAL == if
                over over ':' index_of_byte dup 0 > if nip else drop end
            end
            __ll_name k f f _ll_ftoks j 0 ll_tok
            f _ll_ftoks i 0 ll_tok 0 0 _ll_add_def
        end
    end
end

# Whether token i is the `embed` of `embed NAME "path"` (a program's own
# word may have the name).
[*, file:int | i:int] -> [* | bool]
word __ll_embed?
    let f i in
        f i _ll_tok_kind LK_WORD == and-if f i _ll_tok_text "embed" streq end not if 0 ret end
        f i _ll_next
        let j in
            j f _ll_ftoks ll_ntoks >= if 0 ret end
            f j _ll_tok_kind LK_WORD != if 0 ret end
            f j _ll_next
            dup f _ll_ftoks ll_ntoks < if f swap _ll_tok_kind LK_STRING == else drop 0 end
        end
    end
end

# The word an `embed` at token i makes.
[*, prefix:ptr, prefix_len:int, file:int | i:int] -> [*]
word __ll_embed
    let pa pn f i in
        f i _ll_next
        let j in
            pa pn f j _ll_tok_text __ll_name LD_CONST f f _ll_ftoks j 0 ll_tok
            f _ll_ftoks i 0 ll_tok "[*] -> [* | str]" _ll_add_def
        end
    end
end

# Whether token i is the `type` of `type NAME BASE` or `type NAME (...)`,
# at a line's start (a program's own word may have the name).
[*, file:int | i:int] -> [* | bool]
word __ll_kind?
    let f i in
        f i _ll_tok_kind LK_WORD == and-if f i _ll_tok_text "type" streq end not if 0 ret end
        f _ll_ftoks i 2 ll_tok
        let line in
            i 0 > if f _ll_ftoks i 1 - 2 ll_tok line == if 0 ret end end
            f i _ll_next
            let j in
                f j _ll_next
                let b in
                    b f _ll_ftoks ll_ntoks >= if 0 ret end
                    f j _ll_tok_kind LK_WORD == f _ll_ftoks b 2 ll_tok line == and not if 0 ret end
                    # (`kind LK_CHAR == if`, in a word whose local is named kind:
                    # nothing follows a base)
                    f b _ll_tok_text "(" streq if 1 ret end
                    f b _ll_tok_text drop u8@ dup is_alpha? swap 95 == or not if 0 ret end
                    f b _ll_next f _ll_ftoks ll_ntoks < if f _ll_ftoks f b _ll_next 2 ll_tok line != else 1 end
                end
            end
        end
    end
end

# Whether token i starts template.sl's `template NAME(T)` or `make NAME
# TEMPLATE(ARG)`: the first of its line (a program's own word may have the
# name).
[*, file:int | i:int] -> [* | bool]
word __ll_template?
    let f i in
        f i _ll_tok_kind LK_WORD != if 0 ret end
        f i _ll_tok_text "template" streq if 1 elif f i _ll_tok_text "make" streq if 2 else 0 end
        let names in
            names 0 == if 0 ret end
            i 0 > if f _ll_ftoks i 1 - 2 ll_tok f _ll_ftoks i 2 ll_tok == if 0 ret end end
            names for
                f i _ll_next i!
                i f _ll_ftoks ll_ntoks >= if 0 ret end
                f i _ll_tok_kind LK_WORD != if 0 ret end
            end
            f i _ll_next i!
            i f _ll_ftoks ll_ntoks < and-if f i _ll_tok_text "(" streq end
        end
    end
end

# Whether token i starts html.sl's `page NAME(...)` (1) or web/routes.sl's `routes NAME`
# with a line of it (2).
[*, file:int | i:int] -> [* | form:int]
word __ll_web_form
    let f i in
        f i _ll_tok_kind LK_WORD != if 0 ret end
        f i _ll_tok_text "page" streq if 1 elif f i _ll_tok_text "routes" streq if 2 else 0 end let form in
            form 0 == if 0 ret end
            i 0 > if f _ll_ftoks i 1 - 2 ll_tok f _ll_ftoks i 2 ll_tok == if 0 ret end end
            f i _ll_next i!
            i f _ll_ftoks ll_ntoks >= if 0 ret end
            f i _ll_tok_kind LK_WORD != if 0 ret end
            f i _ll_next i!
            i f _ll_ftoks ll_ntoks >= if 0 ret end
            f i _ll_tok_text form 1 == if "(" streq else is? ["GET" | "POST" | "PUT" | "PATCH" | "DELETE" | "end"] end if form else 0 end
        end
    end
end

# Their word's definition, with its effect.
[*, prefix:ptr, prefix_len:int, file:int, i:int | form:int] -> [*]
word __ll_web
    let pa pn f i form in
        f i _ll_next let j in
            pa pn f j _ll_tok_text __ll_name LD_WORD f f _ll_ftoks j 0 ll_tok f _ll_ftoks i 0 ll_tok
            form 2 == if "[* | x:HttpExchange] -> [*]" _ll_add_def ret end
            # (what is between the ( ), as it is there)
            64 strbuf_new "[*" strbuf_append f j _ll_next 0 let sb k open in
                begin
                    f k _ll_next k!
                    k f _ll_ftoks ll_ntoks >= if break end
                    f k _ll_tok_text let t:str in
                        t ")" streq if open 0 == if break end -1 open+! end
                        t "(" streq if 1 open+! end
                        t "," streq if sb "," strbuf_append drop
                        elif open 0 > t.ptr u8@ is? ['(' | ')'] or if sb t strbuf_append drop
                        else sb sb strbuf_len 2 == if ", " else " " end strbuf_append t strbuf_append drop end
                    end
                again
                sb " | page:ptr] -> [*]" strbuf_append strbuf_str _ll_add_def sb strbuf_free
            end
        end
    end
end

# Whether the text is a name as enum.sl's forms take it (letters, digits
# and _, not a digit first).
[*, addr:ptr | len:int] -> [* | bool]
word __ll_ident?
    let a n in
        n 0 == if 0 ret end
        a u8@ is_digit? if 0 ret end
        n for a n r@ - + u8@ dup is_alnum? swap 95 == or not if 0 ret end end
        1
    end
end

# Whether the token can stand in the body of an enum.sl form: a name, a
# number, or a variant's name:kind.
[*, addr:ptr | len:int] -> [* | bool]
word __ll_listed?
    let a n in
        a n _ll_number? if 1 ret end
        a n 58 index_of_byte
        dup 0 < if drop a n __ll_ident? ret end
        let k in
            a k __ll_ident? a k 1 + + n k 1 + - __ll_ident? and
        end
    end
end

# Whether token i starts one of enum.sl's forms (enum, bits, variant): the
# first of its line, before a name, and, when it is not in the first
# column (in a private block), with only names and numbers up to its end.
[*, file:int | i:int] -> [* | bool]
word _ll_form?
    let f i in
        f i _ll_tok_kind LK_WORD != if 0 ret end
        f i _ll_tok_text
        let a n in
            a n is? ["enum" | "bits" | "variant"] not if 0 ret end
        end
        i 0 > if f _ll_ftoks i 1 - 2 ll_tok f _ll_ftoks i 2 ll_tok == if 0 ret end end
        f _ll_ftoks ll_ntoks
        let nt in
            f i _ll_next
            dup nt >= if drop 0 ret end
            dup f swap _ll_tok_text __ll_ident? not if drop 0 ret end
            f _ll_ftoks i 3 ll_tok 0 == if drop 1 ret end
            f swap _ll_next
            while dup nt < do
                dup f swap _ll_tok_text
                let a n in
                    a n "end" streq if drop 1 ret end
                    a n __ll_listed? not if drop 0 ret end
                end
                f swap _ll_next
            end
            drop 0
        end
    end
end

# A word one of enum.sl's forms makes, BASE then SUFFIX, located at token
# at.
[*, prefix:ptr, prefix_len:int, file:int, at:int, keyword:any, base:ptr, base_len:int, suffix:ptr, suffix_len:int, kind:int, effect:ptr | effect_len:int] -> [*]
word __ll_tdef
    let pa pn f at kw ba bn sa sn k ea en in
        # (its $S: the type, before the first dot)
        ea en ba ba bn '.' index_of_byte dup 0 < if drop bn end "" __ll_say
        let a n in
            pa pn ba bn sa sn __ll_name_with k f at kw a n _ll_add_def
            a n str_free
        end
    end
end

# The words of an enum's, a bits' or a variant's type.
[*, prefix:ptr, prefix_len:int, file:int, at:int, keyword:any, type:ptr, type_len:int, form:ptr | form_len:int] -> [*]
word __ll_type_words
    let pa pn f at kw ta tn ka kn in
        pa pn f at kw ta tn ".count" LD_FIELD "[*] -> [* | int]" __ll_tdef
        ka kn "variant" streq if
            pa pn f at kw ta tn ".size" LD_FIELD "[*] -> [* | int]" __ll_tdef
            pa pn f at kw ta tn ".tag" LD_FIELD "[* | $S] -> [* | int]" __ll_tdef
            pa pn f at kw ta tn ".free" LD_FIELD "[* | $S] -> [*]" __ll_tdef
            ret
        end
        pa pn f at kw ta tn ".name" LD_FIELD "[* | $S] -> [* | str]" __ll_tdef
        ka kn "bits" streq if
            pa pn f at kw ta tn ".all" LD_FIELD "[*] -> [* | $S]" __ll_tdef
            pa pn f at kw ta tn ".bit" LD_FIELD "[* | index:int] -> [*, $S | str]" __ll_tdef
        end
    end
end

# The words of the variant's case named at token i: the constructor and
# .at (their effects from the fields), .tag, .size and the fields' @ and
# !.
[*, prefix:ptr, prefix_len:int, file:int, keyword:any, type:ptr, type_len:int | i:int] -> [*]
word __ll_case
    let pa pn f kw ta tn i in
        f _ll_ftoks i 0 ll_tok
        ta tn "." str_cat f i _ll_tok_text __ll_cat_on
        f _ll_ftoks ll_ntoks
        f i _ll_next
        "[*" str_copy 2
        let at na nn nt j ea en last in
            # (the fields: ", NAME:TYPE" each, the last one's place kept)
            while j nt < and-if f j _ll_tok_text 2dup "end" streq -rot "case" streq or not end do
                f j _ll_tok_text
                let xa xn in
                    xa xn __ll_listed? if
                        xa xn 58 index_of_byte dup 0 < if drop xn end
                        let k in
                            en last!
                            ea en ", " __ll_cat_on xa xn __ll_cat_on k xn == if ":any" else "" end __ll_cat_on en! ea!
                            k xn == if "any" else xa k + 1 + xn k - 1 - end
                            let ya yn in
                            na nn "." str_cat xa k __ll_cat_on
                            let wa wn in
                                "[* | $S] -> [* | $T]" "$S" ya yn __ll_say
                                let ga gn in pa pn f f _ll_ftoks j 0 ll_tok kw wa wn "@" LD_FIELD ga gn __ll_tdef ga gn str_free end
                                "[*, $S | $T] -> [*]" "$S" ya yn __ll_say
                                let ga gn in pa pn f f _ll_ftoks j 0 ll_tok kw wa wn "!" LD_FIELD ga gn __ll_tdef ga gn str_free end
                                wa wn str_free
                            end
                            end
                        end
                    end
                end
                f j _ll_next j!
            end
            ea en " | ptr] -> [* | $S]" str_cat
            let ca cn in
                pa pn f at kw na nn ".at" LD_FIELD ca cn __ll_tdef
                ca cn str_free
            end
            pa pn f at kw na nn ".tag" LD_FIELD "[*] -> [* | int]" __ll_tdef
            pa pn f at kw na nn ".size" LD_FIELD "[*] -> [* | int]" __ll_tdef
            # (the last one is the top of the stack)
            ea last str_copy en last > if " | " __ll_cat_on ea last 2 + + en last 2 + - __ll_cat_on end "] -> [* | $S]" __ll_cat_on
            let ca cn in
                pa pn f at kw na nn "" LD_MEMBER ca cn __ll_tdef
                ca cn str_free
            end
            ea en str_free na nn str_free
        end
    end
end

# The definitions of enum.sl's enum, bits or variant at token i: the type
# and its words, the members' constants, or a variant's cases' words.
[*, prefix:ptr, prefix_len:int, file:int | i:int] -> [*]
word __ll_form
    let pa pn f i in
        f i _ll_tok_text f _ll_ftoks i 0 ll_tok f i _ll_next
        let ka kn kw s in
            f s _ll_tok_text
            let ta tn in
                pa pn ta tn __ll_name LD_ENUM f f _ll_ftoks s 0 ll_tok kw 0 0 _ll_add_def
                pa pn f f _ll_ftoks s 0 ll_tok kw ta tn ka kn __ll_type_words
                f s _ll_next
                let j in
                    while j f _ll_ftoks ll_ntoks < do
                        f j _ll_tok_text
                        let xa xn in
                            xa xn "end" streq if ret end
                            ka kn "variant" streq if
                                xa xn "case" streq if
                                    f j _ll_next j!
                                    j f _ll_ftoks ll_ntoks >= if ret end
                                    pa pn f kw ta tn j __ll_case
                                end
                            elif xa xn __ll_ident? if
                                ta tn "." str_cat
                                let da dn in
                                    pa pn f f _ll_ftoks j 0 ll_tok kw da dn xa xn LD_MEMBER "[*] -> [* | $S]" __ll_tdef
                                    da dn str_free
                                end
                            end
                        end
                        f j _ll_next j!
                    end
                end
            end
        end
    end
end

# The source of the form that defines the type or member, from its keyword
# to its end (a part of the file's text).
[* | def:int] -> [*, addr:ptr | len:int]
word _ll_form_text
    let d in
        d 3 ll_def dup _ll_ftoks ll_ntoks over d 5 ll_def ll_tok_index
        let f nt i in
            i
            while dup nt 1 - < and-if f over _ll_tok_text "end" streq not end do f swap _ll_next end
            nt 1 - min
            f _ll_ftext drop d 5 ll_def + swap
            f _ll_ftoks swap 1 ll_tok d 5 ll_def -
        end
    end
end

# The value of an enum's or a bits' member, counted from the form's start
# (ok 0: a variant's case, or no value).
[* | def:int] -> [*, value:int | ok:bool]
word _ll_member_value
    let d in
        d 3 ll_def dup _ll_ftoks ll_ntoks over d 5 ll_def ll_tok_index
        let f nt i in
            f i _ll_tok_text "variant" streq if 0 0 ret end
            f i _ll_tok_text "bits" streq
            f f i _ll_next _ll_next
            let bits j in
                bits 0
                let next val in
                    while j nt < do
                        f j _ll_tok_text parse_int if
                            dup val! bits if 2 * else 1 + end next!
                        else
                            drop next val! bits if next 2 * else next 1 + end next!
                            f j _ll_next
                            let j2 in
                                f _ll_ftoks j 0 ll_tok d 4 ll_def == if
                                    j2 nt < if f j2 _ll_tok_text parse_int if 1 ret end drop end
                                    val 1 ret
                                end
                            end
                        end
                        f j _ll_next j!
                    end
                end
            end
        end
        0 0
    end
end

# The first letters of the words that make definitions (__ll_def_word?), a bit each from
# the : on.
const __LL_DEF_LETTERS 0x3748AB0000000001

# Whether __ll_scan makes definitions of the word.
[*, addr:ptr | len:int] -> [* | bool]
word __ll_def_word?
    let a n in
        n 4 < n 12 > or if 0 ret end
        a n is? ["word" | ":asm" | "macro" | "const" | "embed" | "type" | "global" | "sized_global" |
            "extern" | "callback" | "struct" | "cstruct" | "cunion" | "import" | "enum" | "bits" |
            "variant" | "template" | "make" | "page" | "routes"]
    end
end

# The first token from i on that is a word making definitions, or how many the list has.
[*, addr:ptr, toks:ptr | i:int] -> [* | j:int]
word __ll_next_def
    # (straight from the cells: a file has many more words than definitions)
    let a t i in
        t ll_ntoks t da_data t __ll_hole_t @ == if __ll_hole_at @ __ll_hole_n @ 40 * __ll_hole_off @ else 1 62 shl 0 0 end
        let n d hole gap off in
            while i n < do
                d i 40 * + 0 i hole >= if off + swap gap + swap end
                let p o in
                    p 32 + u8@ LK_WORD == if
                        p @ o + a + p 8 + @ p @ -
                        let w len in
                            len 4 - 9 u< and-if w u8@ 58 - dup 62 u< swap __LL_DEF_LETTERS swap shr 1 band and end and-if
                                w len __ll_def_word?
                            end if i ret end
                        end
                    end
                end
                1 i+!
            end
            n
        end
    end
end

# The last token the form (enum, bits, variant) at token i of the document may be read up
# to: its end (the form and a case may have the name), or how many tokens there are.
[* | i:int] -> [* | j:int]
word __ll_form_past
    0 swap _ll_next 0 let i case in
        begin
            0 i _ll_next i!
            i 0 _ll_ftoks ll_ntoks >= if break end
            0 i _ll_tok_text let t:str in
                t "end" streq case not and if break end
                t "case" streq case!
            end
        again
        i
    end
end

# The document's scan can go on after its token i, when the tokens up to PAST are the same.
[*, i:int | past:int] -> [*]
word __ll_point_add
    over max let i past in
        0 _ll_ftoks let t in
            __ll_points@ i 0 >= if t i 0 ll_tok else -1 end da_push ll_ndefs da_push
            past t ll_ntoks < if past 0 >= if t past 0 ll_tok else -1 end else 1 62 shl end da_push __ll_points!
        end
    end
end

# The last token that the definition of one line at token i of the document reads, or one
# after it.
[* | i:int] -> [* | j:int]
word __ll_line_past 4 for 0 swap _ll_next end end

# The definitions of the file (under the prefix) from its token i on, its imports read
# where they are.
[*, prefix:ptr, prefix_len:int, file:int | i:int] -> [*]
word __ll_scan -1 __ll_scan_on end

# The same when the definitions before read the tokens up to PAST.
[*, prefix:ptr, prefix_len:int, file:int, i:int | past:int] -> [*]
word __ll_scan_on
    ll_ndefs let pa pn f i past marked in
        f _ll_ftext drop f _ll_ftoks
        let a t in
            begin
                a t i __ll_next_def i!
                i t ll_ntoks >= if break end
                f 0 == if
                    ll_ndefs marked - 32 >= if i 1 - past __ll_point_add ll_ndefs marked! end
                    i __ll_line_past past max past!
                end
                f i _ll_tok_text
                let ta tn in
                    ta tn match
                        ["word"] => pa pn f i LD_WORD __ll_simple
                        [":asm"] => pa pn f i LD_ASM __ll_simple
                        ["macro"] => pa pn f i LD_MACRO __ll_simple
                        ["const"] => pa pn f i LD_CONST __ll_simple
                        ["embed"] => f i __ll_embed? if pa pn f i __ll_embed end
                        ["type"] => f i __ll_kind? if pa pn f i LD_STRUCT __ll_simple end
                        ["template" | "make"] => f i __ll_template? if pa pn f i LD_STRUCT __ll_simple end
                        ["page" | "routes"] => f i __ll_web_form let form in form if pa pn f i form __ll_web end end
                        ["global" | "sized_global"] => pa pn f i LD_GLOBAL __ll_simple
                        ["extern"] => pa pn f i __ll_extern
                        ["callback"] => pa pn f i __ll_callback
                        ["struct"] => f i __ll_type_name? not if pa pn f i 0 __ll_struct past max past! end
                        ["cstruct" | "cunion"] => pa pn f i 1 __ll_struct past max past!
                        ["import"] =>
                            f i __ll_import
                            f 0 == if __ll_points@ da_clear __ll_points! i past __ll_point_add ll_ndefs marked! end
                        ["enum" | "bits" | "variant"] =>
                            f i _ll_form? if pa pn f i __ll_form end
                            f 0 == if i __ll_form_past past max past! end
                        [_] =>
                    end
                end
                1 i+!
            again
        end
    end
end

# The file `import PATH [as P]` at token i names, read (once for each
# prefix) and scanned.
[*, file:int | i:int] -> [*]
word __ll_import
    let f i in
        f i _ll_next
        let j in
            j f _ll_ftoks ll_ntoks >= if ret end
            f j _ll_next
            let k in
                "" k f _ll_ftoks ll_ntoks < if
                    f k _ll_tok_text "as" streq if
                        2drop f f k _ll_next _ll_tok_text
                    end
                end
                let xa xn in
                    ll_paths@ f strlist_get path_dir f j _ll_tok_text __ll_resolve not if
                        2drop
                        __ll_missed@ ll_paths@ f strlist_get path_dir str_copy strlist_push
                        f j _ll_tok_text str_copy strlist_push __ll_missed! ret
                    end
                    let ra rn in
                        xa xn "\n" str_cat 2dup ra rn str_cat 2swap str_free
                        let ka kn in
                            ll_seen@ ka kn smap_contains?
                            dup not if ll_seen@ ka kn 1 smap_set ll_seen! end
                            ka kn str_free
                            if ra rn str_free ret end
                        end
                        ra rn file_mtime_ns ignore
                        dup ra rn rot __ll_take_file dup 0 == if
                            drop 2drop ra rn file_read if
                                # (a file that cannot be read now may be later)
                                2drop drop __ll_missed@ "" str_copy strlist_push ra rn strlist_push __ll_missed! ret
                            end
                            2dup ll_tokens
                        end
                        let ns ta tn toks in
                            ra rn ta tn toks ns __ll_file
                            ra rn str_free
                            xa xn rot 0 __ll_scan
                        end
                    end
                end
            end
        end
    end
end

# The names the stacks made freed.
[*] -> [*]
word __ll_made_drop
    ll_made@ strlist_len for j in j ll_made@ swap strlist_get str_free end
    ll_made@ 0 da_truncate ll_made! ll_made_at@ smap_clear drop
end

# The last analysis's definitions freed, and its files put into __ll_was (the document's
# text is not the analysis's).
[*] -> [*]
word __ll_free
    __ll_was@ 0 == if 16 da_new __ll_was! 0 __ll_was_at! end
    ll_paths@ 0 == if ret end
    __ll_hole_t 0 !
    __ll_missed@ strlist_len for j in j __ll_missed@ swap strlist_get str_free end
    __ll_missed@ strlist_free
    0
    while dup ll_paths@ strlist_len < do
        dup if
            # (kept for the next analysis, most of whose files are these)
            dup let f in
                __ll_was@ as List(str) ll_paths@ f strlist_get strlist_push ll_texts@ f strlist_get strlist_push
                as List(any) ll_toks@ f da_get da_push __ll_stamps@ f da_get da_push __ll_was!
            end
        else
            ll_paths@ over strlist_get str_free
            ll_toks@ over da_get da_free
        end
        1 +
    end
    drop
    0
    while dup ll_ndefs < do
        dup ll_def_name str_free
        dup 7 ll_def 0 > if dup 6 ll_def over 7 ll_def str_free end
        1 +
    end
    drop
    __ll_stamps@ da_free
    ll_paths@ strlist_free ll_texts@ strlist_free ll_toks@ da_free ll_defs @ da_free
    ll_names@ smap_free ll_seen@ smap_free
    __ll_made_drop ll_made@ strlist_free ll_made_at@ smap_free __ll_over@ da_free __ll_points@ da_free
    __ll_forms@ if
        __ll_forms@ smap_free 0 __ll_forms!
        __ll_form_texts@ strlist_len for i in __ll_form_texts@ i strlist_get str_free end
        __ll_form_texts@ strlist_free
    end
    0 ll_paths!
end

# The analysis of a document (its path, absolute, and its text): its
# files and definitions, the document file 0.
[*, path:ptr, path_len:int, text:ptr | text_len:int] -> [*]
word ll_analyse
    let pa pn ta tn in
        __ll_free ll_kept 0 ! 0 ll_kept_toks! 0 __ll_pages!
        16 da_new __ll_over! 16 da_new -1 da_push 0 da_push -1 da_push __ll_points!
        strlist_new ll_paths! strlist_new ll_texts! 16 da_new ll_toks! strlist_new ll_made!
        16 smap_new ll_made_at! 16 da_new __ll_stamps! strlist_new __ll_missed!
        64 smap_new ll_seen! 1024 da_new ll_defs! 1024 smap_new ll_names!
        ta tn ll_doc_n! ll_doc_text!
        "\n" pa pn str_cat 2dup ll_seen@ -rot 1 smap_set ll_seen! str_free
        pa pn ta tn ta tn ll_tokens 0 __ll_file
        __ll_pages @ __ll_paged!
        "" rot 0 __ll_scan
        __ll_was_free
    end
end

# ---------------------------------------------------------------------------
#  The analysis after a change
# ---------------------------------------------------------------------------
#
# A change of a document (a letter typed in a word's body) mostly leaves its
# definitions as they were.  ll_reanalyse then reads only the changed lines
# again: their tokens take the old ones' places, and the definitions after
# them move by the change's size.  When the change might make, rename or end a
# definition (__ll_quiet?) the document's tokens from a place before it on, after its
# last import, are gone through again for theirs (__ll_rescan).  It analyses the whole
# document when the change is before that, or when an imported file is another one than
# was read; the files that are the same are not read again (__ll_was).

# The hole of the list before its token i.
[*, toks:ptr | i:int] -> [*]
word __ll_hole_move
    let t i in
        __ll_hole_n @ __ll_hole_off @ bor __ll_hole_line @ bor 0 == if __ll_hole_at i ! ret end
        t da_data __ll_hole_n @ 40 * __ll_hole_off @ __ll_hole_line @ __ll_hole_at @
        let d gap off line k in
            while k i > do
                -1 k+!
                d k 40 * +
                let p in
                    p @ off - p 8 + @ off - p 16 + @ line - p 24 + @ p 32 + @
                    let s e l c x in
                        p gap + let q in q s ! q 8 + e ! q 16 + l ! q 24 + c ! q 32 + x ! end
                    end
                end
            end
            while k i < do
                d k 40 * +
                let p in
                    p gap +
                    let q in
                        p q @ off + ! p 8 + q 8 + @ off + ! p 16 + q 16 + @ line + !
                        p 24 + q 24 + @ ! p 32 + q 32 + @ !
                    end
                end
                1 k+!
            end
            __ll_hole_at i !
        end
    end
end

# The tokens i up to j of the list replaced by NEW's; those after them OFF
# bytes and LINE lines further.
[*, toks:a, i:int, j:int, new:ptr, off:int | line:int] -> [* | toks:a]
word __ll_splice
    let t i j new off line in
        t __ll_hole_t @ != if
            t ll_ntoks __ll_hole_at! __ll_hole_n 0 ! __ll_hole_off 0 ! __ll_hole_line 0 ! t __ll_hole_t!
        end
        new da_len 5 /
        let m in
            t j __ll_hole_move
            __ll_hole_n @ j i - + m < if
                # (a bigger hole: the tokens after it to the end of a longer list)
                t da_len 5 / m 4096 + t ll_ntoks 16 / +
                let all more in
                    t all more + 5 * da_reserve t! t __ll_hole_t!
                    j __ll_hole_n @ +
                    let k in
                        t da_data k more + 40 * + t da_data k 40 * + all k - 40 * memmove
                    end
                    t all more + 5 * !
                    __ll_hole_n __ll_hole_n @ more + !
                end
            end
            __ll_hole_n __ll_hole_n @ j i - + m - !
            __ll_hole_off __ll_hole_off @ off + ! __ll_hole_line __ll_hole_line @ line + !
            t da_data i 40 * + new da_data m 40 * memcpy 2drop
            i m + __ll_hole_at!
        end
        t
    end
end

# How many of the first n bytes of the two texts are the same.
[*, a:ptr, b:ptr | n:int] -> [* | k:any]
word __ll_same_start
    let a b n in
        0
        let i in
            while i 8 + n <= and-if a i + @ b i + @ == end do 8 i+! end
            while i n < and-if a i + u8@ b i + u8@ == end do 1 i+! end
            i
        end
    end
end

# How many of the n bytes before a and before b are the same, from the end.
[*, a:ptr, b:ptr | n:int] -> [* | k:any]
word __ll_same_end
    let a b n in
        0
        let i in
            while i 8 + n <= and-if a i 8 + - @ b i 8 + - @ == end do 8 i+! end
            while i n < and-if a i 1 + - u8@ b i 1 + - u8@ == end do 1 i+! end
            i
        end
    end
end

[*, addr:ptr | len:int] -> [* | n:int]
word __ll_newlines
    let a n in 0 n for j in j a + u8@ 10 == if 1 + end end end
end

# Whether token i is such a word.
[*, addr:ptr, len:int, toks:ptr | i:int] -> [* | bool]
word __ll_def_token?
    let a n t i in
        t i 4 ll_tok LK_WORD == and-if a n t i ll_text __ll_def_word? end
    end
end

# How many tokens after the word (one of a name's definition) make it.
[*, addr:ptr | len:int] -> [* | n:int]
word __ll_def_reads
    let a n in a n is? ["import" | "embed" | "type" | "make" | "template" | "page" | "routes"] if 3 else 1 end end
end

# Whether no definition before the document's token i reads that token or
# one after it: a change from there on, on the line LINE, leaves them as
# they are.
[*, i:int | line:any] -> [* | bool]
word __ll_quiet_before?
    let i line in
        0 _ll_ftext 0 _ll_ftoks 0 0 0 i i 20000 - 0 max
        # (n: the tokens that are no comments between j and i; ended: whether
        # an end is one, not right after j, where it is a name; at: n when the
        # nearest was found; ended0, at0: what they were before that one)
        0 0 let a tn t n ended at j low ended0 at0 in
            while j low > do
                -1 j+!
                t j 4 ll_tok
                let k in
                    k LK_WORD == if
                        a tn t j ll_text
                        let wa wn in
                            wa wn "end" streq if
                                ended ended0! at at0! 1 ended! n 1 + at!
                            elif wa wn is? ["field" | "cfield" | "case"] if
                                # (an end right after it is its name)
                                ended n at == and if ended0 ended! at0 at! end
                            elif wa wn __ll_def_word? if
                                wa wn is? ["extern" | "callback"] if
                                    t j 2 ll_tok line == if 0 ret end
                                elif wa wn is? ["struct" | "cstruct" | "cunion"] if
                                    ended n at > and not if 0 ret end
                                elif wa wn is? ["enum" | "bits" | "variant"] if
                                    ended n at > and not if
                                        # (the first of its line, as _ll_form? has it)
                                        j 0 > if t j 1 - 2 ll_tok t j 2 ll_tok != else 1 end if 0 ret end
                                    end
                                elif n wa wn __ll_def_reads < if
                                    0 ret
                                end
                            end
                        end
                    end
                    k LK_COMMENT != if 1 n+! end
                end
                # (what is before an end on a line before ended there)
                ended n at > and if t j 2 ll_tok line != if 1 ret end end
            end
            j 0 ==
        end
    end
end

# Whether the imported files are as they were read, and the imports that
# named none still do.
[*] -> [* | bool]
word __ll_files_same?
    ll_paths@ strlist_len 1 - for j in
        j 1 + dup ll_paths@ swap strlist_get file_mtime_ns ignore swap __ll_stamps@ swap da_get != if 0 ret end
    end
    __ll_missed@ strlist_len 2 / for j in
        j 2 * dup __ll_missed@ swap strlist_get rot 1 + __ll_missed@ swap strlist_get
        __ll_resolve if str_free 0 ret end 2drop
    end
    1
end

# The document's definitions after a change of the bytes from p up to FROM
# of the text it had: those after it OFF bytes further, and the effects the
# comments around it may give looked for again.
[*, p:int, from:int, off:int, text:ptr | text_len:int] -> [*]
word __ll_shift_defs
    let p from off a n in
        a n p _ll_line_at drop n ll_defs @ da_data ll_ndefs 64 * over +
        0
        let lo hi d fin last in
            # (from the last definition before the change, whose head it may be
            # in, or its line, to the end of the first one's line after it)
            d
            while dup fin < do
                dup 24 + @ 0 == if
                    dup 40 + @
                    let kw in
                        kw p >= kw hi < and if kw hi! end
                        kw p < kw last > and if kw last! end
                    end
                end
                64 +
            end
            drop
            last lo min lo!
            a n hi _ll_line_at hi! drop
            # (and as far down as an effect may be from its word: _ll_effect_above)
            from 80 for a n rot 10 __ll_line_end 1 + end n min hi max hi!
            d
            while dup fin < do
                let e in
                    e 24 + @ 0 == if
                        e 40 + @
                        let kw in
                            kw lo >= kw hi <= and if
                                e 16 + @
                                let k in
                                    k LD_FIELD != k LD_MEMBER != and k LD_EXTERN != and k LD_CALLBACK != and
                                    and-if a kw + n kw - "embed" starts_with? not end if
                                        e 56 + @ 0 > if e 48 + @ e 56 + @ str_free end
                                        e 48 + 0 ! e 56 + 0 !
                                    end
                                end
                            end
                            kw from >= if e 40 + kw off + ! end
                        end
                        e 32 + @ from >= if e 32 + e 32 + @ off + ! end
                    end
                    e 64 +
                end
            end
            drop
        end
    end
end

# The document's token at the offset (-1: none, for -1).
[* | at:int] -> [* | i:int]
word __ll_index_at dup 0 >= if 0 swap ll_tok_index end end

# The document's definitions from the last of __ll_points on made again.
[*] -> [*]
word __ll_rescan
    __ll_made_drop
    __ll_points@ let ps in
        ps da_len 3 - let k in
            ps k 1 + da_get ll_drop_defs
            "" 0 ps k da_get __ll_index_at 1 + ps k 2 + da_get __ll_index_at __ll_scan_on
        end
    end
end

# Whether the definitions can be made again from a place before the offset, the last of
# __ll_points then.
[* | at:int] -> [* | bool]
word __ll_points_cut
    let at in
        begin
            __ll_points@ da_len 0 == if 0 ret end
            __ll_points@ da_last at < if 1 ret end
            __ll_points@ dup da_len 3 - da_truncate __ll_points!
        again
    end
end

# The places the scan can go on from after a change of the text's bytes from p up to AQ, now
# up to BQ, that left the definitions as they were.
[*, p:int, aq:int | bq:int] -> [*]
word __ll_shift_points
    let p aq bq in
        __ll_points@ da_len 3 / for j in
            __ll_points@ da_data j 24 * + let c in
                c @ aq >= if c bq aq - +!
                elif c @ p >= if __ll_points@ j 3 * da_truncate __ll_points! ret end
                c 16 + @ aq >= if c 16 + bq aq - +!
                elif c 16 + @ p >= if c 16 + bq ! end
            end
        end
    end
end

# The analysis made that of the document's new text, from what changed: 0,
# the analysis no longer to be used, when that cannot be done.  ll_kept says whether the
# definitions are the ones there were.
[*, text:ptr | text_len:int] -> [* | ok:bool]
word __ll_update
    # (a change in a page may end it elsewhere)
    __ll_paged @ if 2drop 0 ret end
    0 __ll_pages!
    ll_doc_text @ ll_doc_n @ 0 _ll_ftoks
    let b m a n t in
        a b n m min __ll_same_start
        let p in
            a n + b m + n m min p - __ll_same_end
            let s in
                n s - m s -
                # (the change: a's bytes p up to aq are b's p up to bq)
                let aq bq in
                    0 p 16 - 0 max ll_tok_index 0 max
                    let i in
                        while i 0 > and-if t i 1 - 2 ll_tok t i 2 ll_tok == or-if a n t i __ll_before_type? end end do -1 i+! end
                        0 0 0 0
                        let at line start state in
                            t ll_ntoks 0 > if
                                t i 0 ll_tok p <= if
                                    t i 0 ll_tok at! t i 2 ll_tok line! at t i 3 ll_tok - start! t i __ll_tok_state state!
                                end
                            end
                            line a at + p at - __ll_newlines +
                            b m 64 da_new at line start state t i
                            # (a line that starts right after the change does in both
                            # when the byte before it in a is a newline too)
                            bq aq 0 > if a aq + 1 - u8@ 10 == if 1 - end end
                            m n - __ll_lex
                            let pline new j in
                                i j p aq a n b m new pline __ll_quiet?
                                let quiet in
                                    # (definitions made again: only when none kept reads what changed)
                                    __ll_pages @ not and-if quiet or-if at __ll_points_cut end end not if new da_free 0 ret end
                                    p ll_kept_from! m n - ll_kept_off! 1 ll_kept_toks!
                                    j t ll_ntoks < if t j 0 ll_tok else n end ll_kept_to!
                                    j __ll_structs_at
                                    ll_toks@ t i j new m n - b p + bq p - __ll_newlines a p + aq p - __ll_newlines - __ll_splice 0 swap da_set_at
                                    i new da_len 5 / +
                                    let k in
                                        new da_free
                                        quiet if p aq m n - a n __ll_shift_defs p aq bq __ll_shift_points end
                                        b m ll_doc_n! ll_doc_text!
                                        ll_texts@ as List(any) let cells in cells 0 b da_set_at cells 1 m da_set_at end
                                        quiet not if drop __ll_rescan 0 ll_kept! 1 ret end
                                        # (a struct after it may be a type's name now, or no more)
                                        k __ll_structs_at == ll_kept 1 !
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# Whether replacing the document's tokens i up to j by the NEW ones, after a
# change of its text's (a) bytes from p up to aq to the text b, leaves its
# definitions as they are but for where they are.
[*, i:int, j:int, p:int, aq:any, a:ptr, n:int, b:ptr, m:int, new:ptr | line:any] -> [* | bool]
word __ll_quiet?
    let i j p aq a n b m new line in
        0 _ll_ftoks new da_len 5 / m n -
        let t cnt off in
            # (the tokens before the change that are the same)
            0
            let x in
                while i x + j < x cnt < and and-if
                    t i x + 1 ll_tok p <= t i x + 0 ll_tok new x 0 ll_tok == and
                    t i x + 1 ll_tok new x 1 ll_tok == and t i x + 4 ll_tok new x 4 ll_tok == and
                end do 1 x+! end
                i x + line __ll_quiet_before? not if 0 ret end
                # (none that makes a definition among the others: those the
                # change made or took, and those after it on its lines)
                i x + while dup j < do a n t 3 pick __ll_def_token? if drop 0 ret end 1 + end drop
                x while dup cnt < do b m new 3 pick __ll_def_token? if drop 0 ret end 1 + end drop
            end
        end
        1
    end
end

# Which of the document's tokens i and i + 1 are a struct that is a part of
# a C type: that depends on the two tokens before (__ll_type_name?).
[* | i:int] -> [* | bits:int]
word __ll_structs_at
    let i in
        0 2 for k in
            i k + 0 _ll_ftoks ll_ntoks < if
                0 i k + _ll_tok_text "struct" streq if
                    0 i k + __ll_type_name? if k 1 + bor end
                end
            end
        end
    end
end

# ll_analyse for the document's text after a change (the last analysis's
# text still there; it may go after this).
[*, path:ptr, path_len:int, text:ptr | text_len:int] -> [*]
word ll_reanalyse
    let pa pn ta tn in
        ll_paths@ if
            ll_paths@ 0 strlist_get pa pn streq and-if __ll_files_same? end if
                ta tn __ll_update if ret end
            end
        end
        pa pn ta tn ll_analyse
    end
end

# ---------------------------------------------------------------------------
#  Comments: effects and documentation
# ---------------------------------------------------------------------------

# Whether the (non-empty) text starts with #.
[*, addr:ptr | len:int] -> [* | bool]
word __ll_starts?
    0 > if u8@ 35 == else drop 0 end
end

# The first `[...] -> [...]` in the text: "[INS] -> [OUTS]" with its sides
# trimmed (a new string).
[*, addr:ptr | len:int] -> [*, addr:ptr|0, len:int | found:int]
word _ll_effect_in
    0
    let a n p in
        while p n < do
            a p + u8@ 91 == if
                a p + n p - 93 index_of_byte
                let q in
                    q 0 >= if
                        p q + 1 +
                        while dup n < and-if a over + u8@ is? [32 | 9] end do 1 + end
                        let r in
                            a r + n r - "->" starts_with? if
                                r 2 +
                                while dup n < and-if a over + u8@ is? [32 | 9] end do 1 + end
                                let s in
                                    s n < if
                                        a s + u8@ 91 == if
                                            a s + n s - 93 index_of_byte
                                            let t in
                                                t 0 >= if
                                                    "[" a p + 1 + q 1 - trim str_cat "] -> [" __ll_cat_on
                                                    a s + 1 + t 1 - trim __ll_cat_on "]" __ll_cat_on 1 ret
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            1 p+!
        end
        0 0 0
    end
end

# The definition's effect: "[ins] -> [outs]", the one above it, else the
# operands an :asm word declares; an extern's signature, or "" (the analysis's string, found once).
[* | def:int] -> [*, addr:ptr | len:int]
word ll_effect
    let d in
        d 7 ll_def
        dup 0 > if drop d 6 ll_def d 7 ll_def ret end
        0 < if "" ret end
        d __ll_effect_find
        let ea en in
            en 0 == if
                ea en str_free ll_defs @ d 8 * 7 + -1 da_set_at "" ret
            end
            ll_defs @ d 8 * 6 + ea da_set_at ll_defs @ d 8 * 7 + en da_set_at
            ea en
        end
    end
end

# The definition's effect for its description: with the registers of the
# operands an :asm word declares, else ll_effect's (a new string).
[* | def:int] -> [*, addr:ptr | len:int]
word ll_hover_effect
    dup 2 ll_def LD_ASM == if
        dup 3 ll_def _ll_ftext 2 pick 5 ll_def
        let a n at in a n at _ll_effect_above if over - swap a + swap _ll_one_line rot drop ret end 2drop end
    end
    ll_effect str_copy
end

# The effect above the definition, without an :asm word's registers (a new
# string, "" for none).
[* | def:int] -> [*, addr:ptr | len:int]
word __ll_effect_find
    let d in
        d 3 ll_def _ll_ftext d 5 ll_def
        let a n at in
            # (one above it)
            a n at _ll_effect_above if
                over - swap a + swap _ll_one_line
                let t tn in d 2 ll_def LD_ASM == if t tn _ll_no_registers t tn str_free else t tn end end
                ret
            end
            2drop
        end
        "" str_copy
    end
end

# The comment block above the definition's line: its lines without their
# # and the spaces around (a new string, "" for none).
[* | def:int] -> [*, addr:ptr | len:int]
word ll_doc
    let d in
        d 3 ll_def _ll_ftext d 5 ll_def
        let a n at in
            a n at _ll_effect_above if drop else 2drop at end a n rot
            _ll_line_at drop
            strlist_new
            let cursor_ sl in
                while cursor_ 0 > do
                    a n cursor_ 1 - _ll_line_at
                    let ps pe in
                        a ps + pe ps - ltrim
                        let ta tn in
                            ta tn __ll_starts? if
                                sl ta 1 + tn 1 - trim strlist_push sl! ps cursor_!
                            else
                                0 cursor_!
                            end
                        end
                    end
                end
                256 strbuf_new sl strlist_len
                while dup 0 > do
                    1 -
                    over sl 2 pick strlist_get strbuf_append drop
                    dup if over 10 strbuf_append_char drop end
                end
                drop strbuf_detach
                sl strlist_free
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The stack through a definition
# ---------------------------------------------------------------------------

# The index of the file's token that starts at or before the offset (the
# last such; -1 for none).
[*, file:int | offset:int] -> [* | i:int]
word ll_tok_index
    let f off in
        f _ll_ftoks
        let t in
            0 t ll_ntoks
            let lo hi in
                while lo hi < do
                    lo hi + 2 /
                    let mid in
                        t mid 0 ll_tok off > if mid hi! else mid 1 + lo! end
                    end
                end
                lo 1 -
            end
        end
    end
end

# Whether token i starts a definition (or a directive) in the first column,
# or first on its line (one in a private block, indented).
[*, file:int | i:int] -> [* | bool]
word _ll_toplevel?
    let f i in
        f _ll_ftoks i 3 ll_tok 0 != if
            i 0 > and-if f _ll_ftoks i 1 - 2 ll_tok f _ll_ftoks i 2 ll_tok == end
            if 0 ret end
        end
        f i _ll_tok_kind LK_WORD != if 0 ret end
        f i _ll_tok_text
        let a n in
            a n is? ["word" | "inline" | ":asm" | "macro" | "const" | "embed" | "global" |
                "sized_global" | "extern" | "callback" | "struct" | "cstruct" | "cunion" | "import" |
                "cimport" | "compile-time" | "priority"]
        end
        f i _ll_form? or
    end
end

# The tokens of a word's body (from after its name up to, not including,
# its end: the last `end` before the next definition in the first column).
[* | def:int] -> [*, from:int | to:int]
word ll_body
    let d in
        d 3 ll_def
        d 3 ll_def d 4 ll_def ll_tok_index 1 +
        d 3 ll_def _ll_ftoks ll_ntoks
        let f from n in
            from from
            let k last_ in
                while k n < dup if drop f k _ll_toplevel? not end do
                    f k _ll_tok_kind LK_WORD == if
                        f k _ll_tok_text "end" streq if k last_! end
                    end
                    1 k+!
                end
                from last_
            end
        end
    end
end

# The effect's form (ll_effect_form), when that is another text (else 0 0).
[*, effect:ptr | len:int] -> [*, addr:ptr|0 | len:int]
word __ll_kept_form
    let a n in
        # (an extern's, `[long x] -> [long]`, is C's)
        a n "[*" starts_with? not if 0 0 ret end
        __ll_forms@ 0 == if 64 smap_new __ll_forms! strlist_new __ll_form_texts! end
        __ll_forms@ a n smap_find
        if dup 0 < if drop 0 0 ret end __ll_form_texts@ swap strlist_get ret end drop
        a n ll_effect_form
        let fa fn in
            fa fn a n streq if __ll_forms@ a n -1 smap_set __ll_forms! fa fn str_free 0 0 ret end
            fa fn _ll_effect_in fa fn str_free
            not if 2drop __ll_forms@ a n -1 smap_set __ll_forms! 0 0 ret end
            let ga gn in
                __ll_forms@ a n __ll_form_texts@ strlist_len smap_set __ll_forms!
                __ll_form_texts@ ga gn strlist_push __ll_form_texts!
                ga gn
            end
        end
    end
end

# The items (string lists) of an effect's sides, the `*`s left out; 0 0 0
# when a side is not known (`...`) or there is no effect.
[*, effect:ptr, effect_len:int, name:ptr | name_len:int] -> [*, ins:any, outs:any | ok:bool]
word _ll_items
    let a n na nn in
        a n " in -> " index_of
        dup 0 > if
            # (counts: N in -> M out)
            let m in
                a m parse_int a m + 7 + n m - 7 - " out" index_of a m + 7 + swap parse_int
                let ni ok1 no ok2 in
                    ok1 ok2 and not if 0 0 0 ret end
                    strlist_new ni for "?" strlist_push end
                    strlist_new no for na nn strlist_push end
                    1
                end
            end
            ret
        end
        drop
        # (read in its form, which is kept: the items point into it)
        a n __ll_kept_form
        let fa fn in
            fa if fa fn na nn _ll_items ret end
        end
        a n "] -> [" index_of
        let m in
            m 0 <= if 0 0 0 ret end
            # (an extern's has a remark after its last ])
            a 1 + m 1 - a m + 6 + a n "]" last_index_of m 6 + - 0 max
            let ia in_ oa on in
                ia in_ "..." index_of 0 >= oa on "..." index_of 0 >= or if 0 0 0 ret end
                ia in_ __ll_side oa on __ll_side 1
            end
        end
    end
end

# Whether byte i (before n) of the text is , or |.
[*, addr:ptr, i:int | n:int] -> [* | bool]
word __ll_sep?
    let a i n in
        i n < and-if
            a i + u8@ is? [44 | 124]
        end
    end
end

# An item without its mark: `own NAME` is to be freed by who gets it, `tmp NAME` is
# overwritten by a later call.  (An item only named own or tmp has none.)
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word __ll_no_mark
    let a n in
        n 4 > if a n "own " starts_with? a n "tmp " starts_with? or if 4 a+! -4 n+! end end
        # (`text:ptr in sb`: whose memory it lives in)
        a n " in " index_of dup 0 > if n! else drop end
        a n trim
    end
end

# An effect side's items: its parts between , and |, trimmed, without
# the empty ones and `*`, without their registers and marks (own, tmp); a str (NAME:str) is
# its two cells, NAME.ptr and NAME.len.
[*, addr:ptr | len:int] -> [* | sl:List(str)]
word __ll_side
    strlist_new 0 0
    let a n sl s i in
        while i n <= do
            i n == a i n __ll_sep? or if
                a s + i s - trim _ll_no_register __ll_no_mark
                let ta tn in
                    ta tn ":str" ends_with? if
                        sl ta tn 4 - ".ptr" __ll_name2 strlist_push ta tn 4 - ".len" __ll_name2 strlist_push sl!
                    elif tn 0 > ta tn "*" streq not and if
                        sl ta tn strlist_push sl!
                    end
                end
                i 1 + s!
            end
            1 i+!
        end
        sl
    end
end

# Whether the token is a number literal (an integer or a double).
[*, addr:ptr | len:int] -> [* | bool]
word _ll_number?
    let a n in
        n 0 == if 0 ret end
        a n parse_int nip if 1 ret end
        a u8@ dup is_digit? over 45 == or over 43 == or swap 46 == or not if 0 ret end
        a n 95 index_of_byte 0 >= if
            # (1_000: the separators out)
            a n "_" "" replace 2dup parse_int nip -rot str_free ret
        end
        a n str>float nip
    end
end

# N items off the stack (a string list), when it has them.
[*, stack:ptr | n:int] -> [* | ok:bool]
word __ll_pop
    let st k in
        st strlist_len k < if 0 ret end
        st st strlist_len k - 2 * da_truncate drop
        1
    end
end

# The stack followed through a body: a string list of its items, bottom
# first; 0 when it is not known, -1 where the code is not reached (after a
# ret or a break, and before a match's first clause).
struct StackWalk
    field file int          # the token list the body is in
    field st                # the stack now
    field locals ptr        # the names in scope (a string list)
    field block StackBlock* # the innermost open block
    field even int          # each end closes a block known here
    field lost int          # nothing is known from here on
end

# An open block of a body.
struct StackBlock
    field up StackBlock*
    field kind int          # BK_IF ...
    field saved             # the stack where the code goes on when the block's
                            # is not run: a false if's, a loop's end's
    field result            # the stack of the ways that ended (branches, breaks)
    field before            # a match's stack with its value
    field nlocals int       # the cells of the names before it
    field mark int          # an elif waits for its if; a match has a default
end

const BK_IF 1
const BK_WHILE 2
const BK_BEGIN 3
const BK_FOR 4          # range too
const BK_LET 5          # arena-scope too: its end changes nothing
const BK_MATCH 6
const BK_DEFER 7
const BK_TRY 8

# Whether the word is a loop that runs its body once for each number or
# element.
[*, addr:ptr | len:int] -> [* | bool]
word __ll_loop?
    "for range foreach" 2swap _ll_word_in?
end

[* | st:ptr] -> [* | st:ptr]
word __ll_st_copy dup 0 > if da_clone end end

[* | st:ptr] -> [*]
word __ll_st_free dup 0 > if strlist_free else drop end end

# The two texts joined, a string of the analysis's (one for each text: the
# stacks are followed again and again, for each hover).
[*, a:ptr, an:int, b:ptr | bn:int] -> [*, addr:ptr | len:int]
word __ll_name2
    str_cat
    let a n in
        ll_made_at@ a n smap_find if a n str_free n ret end drop
        ll_made@ a n strlist_push ll_made!
        ll_made_at@ a n a smap_set ll_made_at!
        a n
    end
end

# The text has one of the bytes.
[*, addr:ptr, len:int, bytes:ptr | bytes_len:int] -> [* | bool]
word _ll_any_byte?
    let a n b bn in
        n for i in b bn a i + u8@ index_of_byte 0 >= if 1 ret end end
        0
    end
end

# A cell's name after two ways meet: a name both have, else a|b (any when
# that gets long).
[*, a:ptr, an:int, b:ptr | bn:int] -> [*, addr:ptr | len:int]
word __ll_either
    let a an b bn in
        a an b bn streq if a an ret end
        # (of one type: `a|b:TYPE`)
        a an ':' index_of_byte b bn ':' index_of_byte let i j in
            i 0 >= j 0 >= and and-if a i + an i - b j + bn j - streq end if
                i 0 == j 0 == or i j + 24 > or if a i + an i - ret end
                a i b j streq if a an ret end
                a i "|" __ll_name2 b bn __ll_name2 ret
            end
        end
        # (a type without a name is `:TYPE`)
        bn if b u8@ ':' == if 1 b+! -1 bn+! end end
        "|" a an an if over u8@ ':' == if swap 1 + swap 1 - end end str_cat "|" __ll_cat_on
        "|" b bn str_cat "|" __ll_cat_on
        let wa wn va vn in
            wa wn va vn index_of 0 >= wa wn str_free va vn str_free if a an ret end
        end
        an bn + 24 > if "any" ret end
        a an "|" __ll_name2 b bn __ll_name2
    end
end

# Whether both stacks are known and as deep.
[*, a:ptr|0 | b:ptr|0] -> [* | bool]
word __ll_same_depth?
    let a b in a 0 > b 0 > and and-if a strlist_len b strlist_len == end end
end

# The stack where two ways meet, theirs taken: the one's when the other is
# not reached, 0 when their depths differ.
[*, a:ptr|0 | b:ptr|0] -> [* | st:ptr|0]
word __ll_st_join
    let a b in
        a -1 == if b ret end
        b -1 == if a ret end
        a b __ll_same_depth? not if
            a __ll_st_free b __ll_st_free 0 ret
        end
        a strlist_len for i in
            a i strlist_get b i strlist_get __ll_either
            let ta tn in
                a i 2 * ta da_set_at a i 2 * 1 + tn da_set_at
            end
        end
        b strlist_free
        a
    end
end

# The stack is st now (what it was is taken or freed already).
[*, st:ptr | w:StackWalk] -> [*]
word __ll_walk_st!
    let st w:StackWalk in
        # (a block's end may be another's once a word not known may have
        # opened one)
        st 0 == w.even@ not and if 1 w.lost! end
        w.lost@ if st __ll_st_free 0 w.st! ret end
        st w.st!
    end
end

# The stack now, taken: the code after is not reached.
[* | w:StackWalk] -> [* | st:any]
word __ll_walk_leave let w:StackWalk in w.st@ -1 w.st! end end

# n items off the stack; not known when it has fewer.
[*, w:StackWalk | n:int] -> [*]
word __ll_walk_pop
    let w:StackWalk n in
        w.st@ 0 > if
            w.st@ n __ll_pop not if w __ll_walk_leave __ll_st_free 0 w __ll_walk_st! end
        end
    end
end

[*, w:StackWalk, item:ptr | item_len:int] -> [*]
word __ll_walk_push
    let w:StackWalk a n in
        w.st@ 0 > if w.st@ a n strlist_push w.st! end
    end
end

[*, w:StackWalk, kind:int | saved:any] -> [* | b:StackBlock]
word __ll_walk_open
    let w:StackWalk kind saved in
        StackBlock.size halloc
        let b:StackBlock in
            w.block@ b.up! kind b.kind! saved b.saved! -1 b.result! -1 b.before!
            w.locals@ da_len b.nlocals! 0 b.mark!
            b w.block!
            b
        end
    end
end

# Whether the innermost block is of that kind.
[*, w:StackWalk | kind:int] -> [* | bool]
word __ll_walk_kind?
    let w:StackWalk kind in
        w.block@ dup if StackBlock.kind@ kind == end
    end
end

# A way through the block ends here (a branch's end, a break).
[*, w:StackWalk | b:StackBlock] -> [*]
word __ll_walk_way
    let w:StackWalk b:StackBlock in
        b.result@ w __ll_walk_leave __ll_st_join b.result!
    end
end

# The names opened in the block go.
[*, w:StackWalk | b:StackBlock] -> [*]
word __ll_walk_scope
    let w:StackWalk b:StackBlock in w.locals@ b.nlocals@ da_truncate drop end
end

# An end or an again.
[* | w:StackWalk] -> [*]
word __ll_walk_close
    let w:StackWalk in
        w.block@ 0 == if 1 w.lost! w __ll_walk_leave w __ll_walk_st! ret end
        w w.block@ __ll_walk_scope
        w __ll_walk_leave w.block@
        let st b:StackBlock in
            b.kind@
            match
                [BK_IF | BK_TRY] => b.result@ st __ll_st_join b.saved@ __ll_st_join
                [BK_WHILE] => st __ll_st_free b.saved@ b.result@ __ll_st_join
                [BK_BEGIN] => st __ll_st_free b.result@
                [BK_FOR] => b.saved@ st __ll_st_join b.result@ __ll_st_join
                [BK_MATCH] =>
                    b.result@ st __ll_st_join
                    # (no default: one of its clauses is taken when what they
                    # leave says so, as a match over a variant's cases)
                    b.saved@ let r none in
                        r none __ll_same_depth? b.mark@ not and if r none __ll_st_join
                        elif r -1 == b.mark@ not and if none
                        else none __ll_st_free r end
                    end
                [BK_DEFER] => st __ll_st_free b.saved@
                [_] => st
            end
            b.before@ __ll_st_free
            b.up@ w.block! b hfree
            w __ll_walk_st!
        end
    end
end

# The names of a let without a type have that of the cell they take: bare is 3
# cells each, the name and which of the let's cells it is.
[*, w:StackWalk, bare:ptr | cells:int] -> [*]
word __ll_walk_types
    let w:StackWalk bare cells in
        w.st@ 0 <= if ret end
        w.st@ strlist_len cells - let low in
            low 0 < if ret end
            bare da_len 3 / for i in
                w.st@ low bare i 3 * 2 + da_get + strlist_get let a n in
                    a n ':' index_of_byte let at in
                        at 0 >= if a at + n at -
                        elif a n ".ptr" ends_with? if ":ptr"
                        elif a n ".len" ends_with? if ":int"
                        else "" end let ta:str in
                            ta.len if w.locals@ bare i 3 * da_get as ptr bare i 3 * 1 + da_get ta __ll_name2 strlist_push w.locals! end
                        end
                    end
                end
            end
        end
    end
end

# The names after the let at token i, up to its in: taken off the
# stack, in scope.
[*, w:StackWalk, i:int | to:int] -> [* | next:int]
word __ll_walk_header
    let w:StackWalk i to in
        w BK_LET -1 __ll_walk_open drop
        0 i 1 + 8 da_new 0
        let cells k bare fields in
            while k to < do
                w.file@ k _ll_tok_kind LK_COMMENT != if
                    w.file@ k _ll_tok_text
                    let ta tn in
                        ta tn "in" streq if break end
                        # (a struct's fields take one cell, its address)
                        ta tn "{" streq if 1 fields! 1 cells+!
                        elif ta tn "}" streq if 0 fields!
                        elif ta tn _ll_names_local? if
                            ta tn 58 _ll_cut let na nn in
                                # (`NAME:TYPE` among the locals is what is known of its type)
                                fields if
                                    w.file@ k ll_taken_type let t:str in
                                        t.len if
                                            ":" t str_cat let c:str in w.locals@ na nn c __ll_name2 strlist_push w.locals! c str_free end
                                        end
                                    end
                                else
                                    nn tn < if w.locals@ ta tn strlist_push w.locals!
                                    else bare na da_push nn da_push cells da_push bare! end
                                    1 cells+!
                                end
                                w.locals@ na nn strlist_push
                                # (a str: two cells, its parts named too)
                                nn tn < and-if ta nn + 1 + tn nn - 1 - "str" streq end if
                                    na nn ".ptr" __ll_name2 strlist_push
                                    na nn ".len" __ll_name2 strlist_push
                                    1 cells+!
                                end
                                w.locals!
                            end
                        end
                    end
                end
                1 k+!
            end
            w bare cells __ll_walk_types bare da_free
            w cells __ll_walk_pop
            k 1 +
        end
    end
end

# The type in the brackets of the top cell's, a list's: `:Person` ("str" for
# texts, "" where it is not known or no single name).
[* | w:StackWalk] -> [*, addr:ptr | len:int]
word __ll_walk_element
    let w:StackWalk in
        w.st@ 0 <= or-if w.st@ strlist_len 0 == end if "" ret end
        w.st@ dup strlist_len 1 - strlist_get
        let a n in
            a n '(' index_of_byte let i in
                i 0 < or-if a n + 1 - u8@ ')' != end if "" ret end
                a i + 1 + n i - 2 - let t tn in
                    t tn "str" streq if "str" ret end
                    t tn "()| " _ll_any_byte? t tn "any" streq or tn 1 == or if "" ret end
                    ":" t tn __ll_name2
                end
            end
        end
    end
end

# The for, range or foreach at token i: what it takes, the name it
# gives its index (`for NAME in`), and what each turn finds on top.
[*, w:StackWalk, i:int | to:int] -> [* | next:int]
word __ll_walk_loop
    let w:StackWalk i to in
        w.file@ i _ll_tok_text
        let a n in
            # (what a List(Person) gives is a Person, a List(str) two cells)
            a n "foreach" streq if w __ll_walk_element else "" end let elem en in
            w a n "range" streq if 2 else 1 end __ll_walk_pop
            w BK_FOR w.st@ __ll_st_copy __ll_walk_open drop
            i 2 + to < and-if w.file@ i 2 + "in" _ll_tok_is? end
            let named in
                named if
                    w.locals@
                    a n is? ["for" | "range"] if w.file@ i 1 + _ll_tok_text ":int" __ll_name2 strlist_push end
                    w.file@ i 1 + _ll_tok_text strlist_push w.locals!
                end
                a n "foreach" streq if
                    elem en "str" streq if w "addr:ptr" __ll_walk_push w "len:int" __ll_walk_push
                    else w "x" elem en __ll_name2 __ll_walk_push end
                end
                named if i 3 + else i 1 + end
            end
            end
        end
    end
end

# The ] of the match clause whose [ is token i (`[...] =>` or `[...]
# when`), or -1: no clause.
[*, file:int, i:int | to:int] -> [* | j:int]
word _ll_clause_end
    let f i to in
        f i _ll_tok_text "[" streq not if -1 ret end
        i 1 +
        while dup to < and-if dup f swap _ll_tok_text "]" streq not end do 1 + end
        dup 1 + to >= if drop -1 ret end
        f over 1 + "=>" _ll_tok_is? f 2 pick 1 + "when" _ll_tok_is? or not if drop -1 end
    end
end

# The name that the match clause whose [ is token i gives the value
# (match_name.sl: `[30..37 c]`, `[* n]`; NAME or NAME:KIND), or -1.
[*, file:int, i:int | to:int] -> [* | k:int]
word _ll_clause_name
    2 pick 2 pick rot _ll_clause_end
    let f i e in
        # (an element before it, that no | or .. joins to it)
        e i 3 + < if -1 ret end
        f e 1 - _ll_tok_kind LK_WORD != if -1 ret end
        f e 1 - _ll_tok_text 58 _ll_cut 2dup __ll_ident? -rot "_" streq not and not if -1 ret end
        f e 2 - _ll_tok_text 2dup "|" streq -rot ".." streq or if -1 ret end
        e 1 -
    end
end

# The match at token i: its value (two cells when its patterns are
# strings) taken by the first clause.
[*, w:StackWalk, i:int | to:int] -> [*]
word __ll_walk_match
    let w:StackWalk i to in
        w.st@ __ll_st_copy
        # (match_pattern.sl's `[starts "GET "]` too)
        i 2 + to < and-if w.file@ i 2 + _ll_tok_kind LK_STRING == end
        i 3 + to < and-if w.file@ i 2 + _ll_tok_text __ll_ident? w.file@ i 3 + _ll_tok_kind LK_STRING == and end or if 2 else 1 end
        let before n in
            w n __ll_walk_pop
            w BK_MATCH w __ll_walk_leave __ll_walk_open before StackBlock.before!
        end
    end
end

# The name the match b gives its value (the token k,
# NAME or NAME:KIND), in scope: a str's when the match takes two cells.
[*, w:StackWalk, b:StackBlock | k:int] -> [*]
word __ll_walk_named
    let w:StackWalk b:StackBlock k in
        w.file@ k _ll_tok_text 58 _ll_cut let a n in
            # (the value's type is the name's)
            b.before@ 0 > and-if b.before@ strlist_len 0 > end if
                b.before@ dup strlist_len 1 - strlist_get let ia in_ in
                    ia in_ ':' index_of_byte let at in
                        at 0 >= if w.locals@ a n ia at + in_ at - __ll_name2 strlist_push w.locals! end
                    end
                end
            end
            w.locals@ a n strlist_push
            b.before@ b.saved@ let was now in was 0 > now 0 > and and-if was strlist_len now strlist_len - 2 == end end if
                a n ":str" __ll_name2 strlist_push a n ".ptr" __ll_name2 strlist_push a n ".len" __ll_name2 strlist_push
            end
            w.locals!
        end
    end
end

# The match clause whose pattern is the tokens i to j: the clause before it
# ends, a case's fields are named, and its guard or its body begins.
[*, w:StackWalk, i:int | j:int] -> [* | next:int]
word __ll_walk_clause
    0 let w:StackWalk i j name in
        w.block@
        let b:StackBlock in
            w b __ll_walk_way w b __ll_walk_scope
            w.file@ i 1 + _ll_tok_text "_" streq if 1 b.mark! end
            # ([Shape.rect w h]: words alone, the first with a dot)
            1 j i - 1 - for k in w.file@ i 1 + k + _ll_tok_text __ll_ident? if elif k if drop 0 end end
            w.file@ i 1 + _ll_tok_text 46 index_of_byte 0 > and if
                j i - 2 - 0 max for k in
                    w.locals@ w.file@ i 2 + k + _ll_tok_text strlist_push w.locals!
                end
            else
                w.file@ i j 2 + _ll_clause_name name!
                name 0 > if w b name __ll_walk_named end
            end
            # (a guard has the value on the stack, when it has no name)
            w.file@ j 1 + "when" _ll_tok_is? name 0 <= and if b.before@ else b.saved@ end __ll_st_copy w __ll_walk_st!
        end
        j 2 +
    end
end

# An is? at token i (is.sl): its elements are none of the stack's.
[*, w:StackWalk, i:int | to:int] -> [* | next:int]
word __ll_walk_is
    let w:StackWalk i to in
        w w.file@ i 2 + _ll_tok_kind LK_STRING == if 2 else 1 end __ll_walk_pop w "flag:bool" __ll_walk_push
        i 2 +
        while dup to < and-if w.file@ over _ll_tok_text "]" streq not end do 1 + end
        1 +
    end
end

# Token i when it opens, divides or ends a block, or leaves one: the token
# to go on at, 0 when it is none of these.
[*, w:StackWalk, i:int | to:int] -> [* | next:int]
word __ll_walk_block
    let w:StackWalk i to in
        w.file@ i _ll_tok_text w.block@
        let a n b:StackBlock in
            a n "[" streq w BK_MATCH __ll_walk_kind? and if
                w.file@ i to _ll_clause_end
                dup 0 < if drop i 1 + else w i rot __ll_walk_clause end ret
            end
            w.file@ i _ll_tok_kind LK_WORD != if 0 ret end
            a n "let" streq if w i to __ll_walk_header ret end
            i 1 +
            a n "if" streq if
                w 1 __ll_walk_pop
                # (an elif's: the chain goes on)
                w BK_IF __ll_walk_kind? and-if b.mark@ end if
                    0 b.mark! w.st@ __ll_st_copy b.saved!
                else
                    w BK_IF w.st@ __ll_st_copy __ll_walk_open drop
                end
                ret
            end
            a n is? ["else" | "elif"] if
                w BK_IF __ll_walk_kind? if
                    w b __ll_walk_way
                    b.saved@ -1 b.saved! w __ll_walk_st!
                    a n "elif" streq b.mark!
                end
                ret
            end
            a n is? ["end" | "again"] if w __ll_walk_close ret end
            a n "while" streq if w BK_WHILE -1 __ll_walk_open drop ret end
            a n "do" streq if
                w 1 __ll_walk_pop
                w BK_WHILE __ll_walk_kind? if b.saved@ __ll_st_free w.st@ __ll_st_copy b.saved! end
                ret
            end
            a n "begin" streq if w BK_BEGIN -1 __ll_walk_open drop ret end
            a n __ll_loop? if drop w i to __ll_walk_loop ret end
            a n "match" streq if w i to __ll_walk_match ret end
            a n "is?" streq w.file@ i 1 + _ll_tok_text "[" streq and if drop w i to __ll_walk_is ret end
            a n "=>" streq w BK_MATCH __ll_walk_kind? and if
                # (after a guard)
                w __ll_walk_leave __ll_st_free b.saved@ __ll_st_copy w __ll_walk_st! ret
            end
            a n "defer" streq if
                # (its body takes nothing and leaves nothing)
                w BK_DEFER w __ll_walk_leave __ll_walk_open drop strlist_new w __ll_walk_st! ret
            end
            "task-group-ms and-if or-if" a n _ll_word_in? if w 1 __ll_walk_pop end
            # (and-if's body leaves the cell it takes)
            "arena-scope task-group task-group-ms and-if or-if" a n _ll_word_in? if w BK_LET -1 __ll_walk_open drop ret end
            a n "try" streq if w BK_TRY w.st@ __ll_st_copy __ll_walk_open drop ret end
            a n "catch" streq w BK_TRY __ll_walk_kind? and if
                w b __ll_walk_way
                b.saved@ -1 b.saved! w __ll_walk_st! w "err" __ll_walk_push ret
            end
            a n "finally" streq w BK_TRY __ll_walk_kind? and if
                b.saved@ __ll_st_free -1 b.saved! ret
            end
            a n "break" streq if
                begin
                    b 0 == if 1 w.lost! w __ll_walk_leave w __ll_walk_st! ret end
                    b.kind@ dup BK_WHILE >= swap BK_FOR <= and if break end
                    b.up@ b!
                again
                w b __ll_walk_way ret
            end
            a n is? ["continue" | "ret" | "fail-ret"] if w __ll_walk_leave __ll_st_free ret end
            # (they take the error; the text after ?fail is the message)
            a n "?ret" streq if w 1 __ll_walk_pop ret end
            a n "?fail" streq if w 1 __ll_walk_pop 1 + ret end
            a n "loop-index" streq if w 1 __ll_walk_pop w "index:int" __ll_walk_push ret end
            drop 0
        end
    end
end

# Whether `l2 stack` has a line for the word of a block: one that changes
# the stack where it stands.
[*, file:int | i:int] -> [* | bool]
word __ll_walk_shown?
    _ll_tok_text 2dup __ll_loop? -rot "if do loop-index is?" 2swap _ll_word_in? or
end

# Whether token i calls a word that does not come back: exit, or a word
# marked noreturn.
[*, file:int | i:int] -> [* | bool]
word _ll_leaves?
    let f i in
        f i _ll_tok_kind LK_WORD != if 0 ret end
        f i _ll_tok_text 2dup "exit" streq if 2drop 1 ret end
        ll_find
        let d in
            d 0 < if 0 ret end
            d 2 ll_def LD_WORD != if 0 ret end
            d 3 ll_def d ll_body nip 1 + "noreturn" _ll_tok_is?
        end
    end
end

# Whether the blocks known here account for each end and again of the
# body: a word of a module may open a block of its own.
[*, file:int, from:int | to:int] -> [* | bool]
word __ll_ends_even?
    let f from to in
        # (per open block: whether an elif waits for its if)
        16 da_new 0
        let open even in
            to from - 0 max for k in
                f from k + _ll_tok_kind LK_WORD == if
                    f from k + _ll_tok_text
                    let a n in
                        a n "if" streq if
                            open da_len and-if open da_last end if open open da_len 1 - 0 da_set_at
                            else open 0 da_push open! end
                        elif a n "elif" streq if
                            open da_len if open open da_len 1 - 1 da_set_at end
                        elif "let while begin match defer arena-scope task-group task-group-ms and-if or-if try" a n _ll_word_in? a n __ll_loop? or if
                            open 0 da_push open!
                        elif a n is? ["end" | "again"] if
                            open da_len 0 == if open da_free 0 ret end
                            open da_pop drop open!
                        end
                    end
                end
            end
            open da_len 0 == open da_free
        end
    end
end

# The rows of a word's body: each a token index and the stack after it (a
# string list of its items, bottom first; 0 when a word of unknown effect
# ran), 2 cells, for the tokens that change it.  A branch starts from the
# stack its if had, a loop leaves the one it was entered with, and code
# after a ret or a break has no rows.
[* | def:int] -> [* | rows:ptr]
word ll_stack_rows
    let d in
        64 da_new StackWalk.size halloc d ll_body
        let rows w:StackWalk k to in
            d 3 ll_def w.file! strlist_new w.locals! 0 w.block! 0 w.lost!
            w.file@ k to __ll_ends_even? w.even!
            d ll_effect d ll_def_name _ll_items
            let ins outs ok in
                ok if ins outs strlist_free else strlist_new end w.st!
            end
            while k to < do
                w.file@ k _ll_tok_kind
                let kind in
                    w.st@ -1 != w.file@ k __ll_walk_shown? and
                    w k to __ll_walk_block
                    let show next in
                        next 0 == if
                            k 1 + next!
                            kind is? [LK_COMMENT | LK_PUNCT | LK_ASM | LK_QUOTE] w.st@ -1 == or not show!
                            show w.st@ 0 > and if
                                w.file@ k kind w.file@ k _ll_tok_text w.st@ w.locals@ __ll_step
                                dup 0 == if w __ll_walk_leave __ll_st_free end w __ll_walk_st!
                            end
                        end
                        show if rows k da_push w.st@ __ll_st_copy da_push rows! end
                        next k 1 + == show and if
                            w.file@ k _ll_leaves? if w __ll_walk_leave __ll_st_free end
                        end
                        next k!
                    end
                end
            end
            # (blocks the body leaves open)
            while w.block@ do
                w.block@
                let b:StackBlock in
                    b.saved@ __ll_st_free b.result@ __ll_st_free b.before@ __ll_st_free
                    b.up@ w.block! b hfree
                end
            end
            w.st@ __ll_st_free w.locals@ strlist_free w hfree
            rows
        end
    end
end

# Frees ll_stack_rows's rows.
[* | rows:ptr] -> [*]
word ll_rows_free
    let rows in
        1
        while dup rows da_len < do
            rows over da_get dup if strlist_free else drop end
            2 +
        end
        drop
        rows da_free
    end
end

# The kind of the let name (NAME:KIND in a let block's header before token
# i, in the same definition; "" for none).
[*, file:int, i:int, name:ptr | name_len:int] -> [*, kind:ptr | kind_len:int]
word __ll_local_kind
    let f i a n in
        i 1 -
        while dup 0 >= do
            f over _ll_tok_kind LK_WORD == if
                f over _ll_tok_text
                let ta tn in
                    ta tn "word" streq if drop "" ret end
                    tn n 1 + > and-if ta n a n streq ta n + u8@ ':' == and end if
                        drop ta n + 1 + tn n - 1 - ret
                    end
                end
            end
            1 -
        end
        drop ""
    end
end

# The definition STRUCT.field@, field the text from the dot on; for .field+! and
# .field-! that of STRUCT.field!; -1 for none.
[*, struct:ptr, struct_len:int, field:ptr | len:int] -> [* | def:any]
word ll_field_find
    let a:ptr an p pn in
        a an p pn str_cat 2dup ll_find rot rot str_free
        dup 0 < if
            p pn "+!" ends_with? p pn "-!" ends_with? or if
                drop p pn 2 - "!" str_cat let q:str in a an q str_cat 2dup ll_find rot rot str_free q str_free end
            end
        end
    end
end

# How long the end of NAME!, NAME+! or NAME-! is, which sets or changes a let local
# NAME (0: it has none).
[*, name:ptr | len:int] -> [* | n:int]
word ll_local_set
    let a n in
        n 2 < if 0 ret end
        a n + 1 - u8@ '!' != if 0 ret end
        n 2 > and-if a n + 2 - u8@ is? ['+' | '-'] end if 2 else 1 end
    end
end

# The struct's word a field of a let name stands for (p.x@ on `let p:Point`:
# Point.x@; for p.x+! and p.x-! Point.x!, which takes the same), or -1.
[*, file:int | i:int] -> [* | def:any]
word ll_field_def
    let f i in
        f i _ll_tok_text
        let a n in
            a n 46 _ll_cut nip
            let d in
                d 0 <= d n >= or if -1 ret end
                f i a d __ll_local_kind
                let ka kn in
                    kn 0 == if -1 ret end
                    ka kn a d + n d - ll_field_find
                end
            end
        end
    end
end

# The type of the local that token i, a name in `{ x y: height }:Point` of a let, is: what
# the field's word gives, ptr for one that gives its address; "" when it is not known.
[*, file:int | i:int] -> [*, addr:ptr | len:int]
word ll_taken_type
    let f i in
        f i _ll_tok_text
        i 0 > and-if f i 1 - _ll_tok_text ":" ends_with? end if 2drop f i 1 - _ll_tok_text 1 - end
        i f _ll_ftoks ll_ntoks let field_:str j n in
            # (the let's names end at its in)
            while j n < and-if f j "}" _ll_tok_is? not end do f j "in" _ll_tok_is? if "" ret end 1 j+! end
            j 1 + n >= if "" ret end
            f j 1 + _ll_tok_text let t:str in
                t ":" starts_with? not if "" ret end
                "." field_ str_cat let p:str in
                    p "@" str_cat let q:str in
                        t.ptr 1 + t.len 1 - q ll_field_find
                        t.ptr 1 + t.len 1 - p ll_field_find
                        q str_free p str_free
                    end
                end
            end
        end
        let d whole in
            d 0 < if whole 0 < if "" else "ptr" end ret end
            d ll_effect "" _ll_items not if 2drop "" ret end
            let ins outs in
                ins strlist_free
                outs strlist_len if outs outs strlist_len 1 - strlist_get else "" end
                outs strlist_free
                let t:str in t ':' index_of_byte 1 + let at in t.ptr at + t.len at - end end
            end
        end
    end
end

# ---- The uses of a local

# A block open where a definition's names are looked up.
struct LlScope
    field kind int          # LS_
    field names int         # how many names were in scope outside of it
    field floor int         # and which was the first that could be seen
end

const LS_BLOCK 0
const LS_PAREN 1            # a ( )
const LS_QUOTATION 2        # a q( ), which sees its copies alone
const LS_MATCH 3

global __lu_blocks:List(LlScope)  # those open
global __lu_names:List(int)       # the names in scope: the token, and what it declares (a token)
global __lu_floor                 # the first one that can be seen
global __lu_of                    # per token from __lu_from on: the declaration it names + 1, 0 for none
global __lu_from
global __lu_to
global __lu_f

[* | i:int] -> [*, addr:ptr | len:int]
word __lu_text __lu_f @ swap _ll_tok_text end

[*, i:int, text:ptr | len:int] -> [* | bool]
word __lu_is? let i a n in i __lu_to @ < and-if __lu_f @ i a n _ll_tok_is? end end end

[* | kind:int] -> [*]
word __lu_open
    LlScope.size halloc let b:LlScope in
        b.kind! __lu_names@ da_len b.names! __lu_floor @ b.floor!
        __lu_blocks@ b da_push __lu_blocks!
    end
end

[*] -> [*]
word __lu_close
    __lu_blocks@ da_len 0 == if ret end
    __lu_blocks@ da_pop swap __lu_blocks! let b in
        __lu_names@ b.names@ da_truncate __lu_names! b.floor@ __lu_floor!
        b hfree
    end
end

# The kind of the innermost block (-1: none).
[*] -> [* | kind:int]
word __lu_inner __lu_blocks@ dup da_len if da_last LlScope.kind@ else drop -1 end end

[*, i:int | decl:int] -> [*]
word __lu_mark let i d in __lu_of @ i __lu_from @ - 8 * + d 1 + ! end end

# Token i names a local from here on.
[*, i:int | decl:int] -> [*]
word __lu_declare
    let i d in
        i d __lu_mark
        __lu_names@ i da_push d da_push __lu_names!
    end
end

# What declares the name (-1: nothing that can be seen here).
[*, name:ptr | len:int] -> [* | decl:int]
word __lu_find
    let a n in
        __lu_names@ da_len let i in
            while i __lu_floor @ > do
                -2 i+!
                __lu_names@ i da_get __lu_text 58 _ll_cut a n streq if __lu_names@ i 1 + da_get ret end
            end
        end
        -1
    end
end

# Token i, when it names a local: NAME, &NAME, NAME.part, NAME! and NAME+!.
[* | i:int] -> [*]
word __lu_use
    let i in
        i __lu_text let a n in
            a n __lu_find dup 0 >= if i swap __lu_mark ret end drop
            n 1 > and-if a u8@ '&' == end if a 1 + n 1 - __lu_find dup 0 >= if i swap __lu_mark else drop end ret end
            a n ll_local_set for cut in
                a n 1 - cut - __lu_find dup 0 >= if i swap __lu_mark ret end drop
            end
            a n 46 _ll_cut let ba bn in
                bn 0 > bn n < and if ba bn __lu_find dup 0 >= if i swap __lu_mark else drop end end
            end
        end
    end
end

# The names from token i up to `in`, declared after it; the token after it.
[* | i:int] -> [* | j:int]
word __lu_names_to
    let i in
        i while dup __lu_to @ < and-if dup "in" __lu_is? not end do 1 + end
        let j in
            j i - 0 max for k in
                __lu_f @ i k + _ll_tok_kind LK_WORD == and-if i k + __lu_text _ll_names_local? end if i k + dup __lu_declare end
            end
            j 1 +
        end
    end
end

# The q( at token i, and its copies.
[* | i:int] -> [* | j:int]
word __lu_quotation
    let i in
        i 2 + while dup __lu_to @ < and-if __lu_f @ over _ll_tok_kind LK_WORD == over "|" __lu_is? not and end do 1 + end
        let bar in
            bar "|" __lu_is? not if i 1 + bar! end
            LS_QUOTATION __lu_open
            __lu_names@ da_len let first in
                bar i 2 + - 0 max for k in
                    i 2 + k + dup __lu_text 58 _ll_cut __lu_find let t d in
                        t d 0 < if t else d end __lu_declare
                    end
                end
                first __lu_floor!
            end
            bar 1 +
        end
    end
end

# The match clause whose [ is token i: what it names, for its code.
[* | i:int] -> [* | j:int]
word __lu_clause
    let i in
        __lu_names@ __lu_blocks@ da_last LlScope.names@ da_truncate __lu_names!
        __lu_f @ i __lu_to @ _ll_clause_end let e in
            i 1 + __lu_text 46 index_of_byte 0 > i 2 + "|" __lu_is? not and __lu_f @ i 1 + _ll_tok_kind LK_WORD == and if
                e i - 2 - 0 max for k in i 2 + k + dup __lu_declare end
            else
                __lu_f @ i __lu_to @ _ll_clause_name dup 0 > if dup __lu_declare else drop end
            end
            e 1 +
        end
    end
end

# The word opens a block that has no names here.
[*, text:ptr | len:int] -> [* | bool]
word __lu_opener?
    let a n in
        a n match
            ["if" | "while" | "for" | "range" | "begin" | "defer" | "arena-scope" | "task-group" | "task-group-ms"
                | "and-if" | "or-if" | "try" | "foreach" | "during"
                | "sq-insert" | "sq-update" | "sq-transaction"] => 1
            [_] => a n ".foreach" ends_with?
        end
    end
end

# The token looked at, and the next one.
[* | i:int] -> [* | j:int]
word __lu_step
    let i in
        __lu_f @ i _ll_tok_kind LK_PUNCT == if
            i "(" __lu_is? if LS_PAREN __lu_open i 1 + ret end
            i ")" __lu_is? if
                while __lu_blocks@ da_len and-if __lu_inner dup LS_PAREN != swap LS_QUOTATION != and end do __lu_close end
                __lu_close i 1 + ret
            end
            i "[" __lu_is? __lu_inner LS_MATCH == and if __lu_f @ i __lu_to @ _ll_clause_end 0 >= if i __lu_clause ret end end
            i 1 + ret
        end
        __lu_f @ i _ll_tok_kind LK_WORD != if i 1 + ret end
        i "q" __lu_is? i 1 + "(" __lu_is? and if i 1 + __lu_text drop i __lu_text drop 1 + == if i __lu_quotation ret end end
        i "let" __lu_is? i "sq-each" __lu_is? or if
            LS_BLOCK __lu_open i 1 + __lu_names_to ret
        end
        i "end" __lu_is? i "again" __lu_is? or if __lu_close i 1 + ret end
        # (elif takes the if after it back)
        i "elif" __lu_is? if __lu_close i 1 + ret end
        i "match" __lu_is? if LS_MATCH __lu_open i 1 + ret end
        # (the name of a loop, `N for NAME in`, and of a library's block)
        i 2 + "in" __lu_is? and-if __lu_f @ i 1 + _ll_tok_kind LK_WORD == i 1 + "|" __lu_is? not and end if
            i 1 + "end" __lu_is? not if LS_BLOCK __lu_open i 1 + __lu_names_to ret end
        end
        i __lu_text __lu_opener? if LS_BLOCK __lu_open i 1 + ret end
        i __lu_use i 1 +
    end
end

# Every place that names the local which the file's token at the offset names:
# each as its offset and length, NAME alone (of NAME!, NAME+!, &NAME, NAME.x@
# and NAME:KIND), its declaration too (a new dyn_arr); 0 when it names none.
[*, file:int | offset:int] -> [* | places:ptr]
word ll_local_places
    let f off in
        f __lu_f!
        f off ll_tok_index let at in
            at 0 < if 0 ret end
            f _ll_ftoks ll_ntoks __lu_to!
            f at _ll_tok_kind LK_WORD != if 0 ret end
            at while dup 0 > and-if f over "word" _ll_tok_is? not end do 1 - end __lu_from!
            at 1 + while dup __lu_to @ < and-if f over "word" _ll_tok_is? not end do 1 + end __lu_to!
            __lu_to @ __lu_from @ - 8 * halloc __lu_of!
            __lu_of @ __lu_to @ __lu_from @ - 8 * 0 memset
            16 da_new __lu_blocks! 32 da_new __lu_names! 0 __lu_floor!
            __lu_from @ dup "word" __lu_is? if LS_BLOCK __lu_open 2 + end
            while dup __lu_to @ < do __lu_step end drop
            while __lu_blocks@ da_len do __lu_close end
            __lu_blocks@ da_free __lu_names@ da_free
            __lu_of @ at __lu_from @ - 8 * + @ let want in
                want if 16 da_new else 0 end let out in
                    want if
                        want 1 - __lu_text 58 _ll_cut nip let n in
                            __lu_to @ __lu_from @ - for k in
                                __lu_of @ k 8 * + @ want == if
                                    __lu_from @ k + let i in
                                        out f _ll_ftoks i 0 ll_tok i __lu_text drop u8@ '&' == + da_push n da_push out!
                                    end
                                end
                            end
                        end
                    end
                    __lu_of @ hfree
                    out
                end
            end
        end
    end
end

# Whether the name at that offset is both a struct's field and the local made of it, as x
# in `let { x y }:Point in`: renamed it is `x: NEW`.
[*, file:int | offset:int] -> [* | bool]
word ll_field_local?
    let f off in
        f off ll_tok_index 0 let i seen in
            i 0 > and-if f i 1 - _ll_tok_text ":" ends_with? end if 0 ret end
            while i 0 > do
                -1 i+!
                f i _ll_tok_text let t:str in
                    t is? ["in" | "word" | "end"] if 0 ret end
                    t "}" streq if seen not if 0 ret end end
                    t "{" streq if 1 seen! end
                    t "let" streq if seen ret end
                end
            end
            0
        end
    end
end

# Whether the local of that name is a let block's str (NAME:str among
# the locals).
[*, locals:ptr, addr:ptr | len:int] -> [* | bool]
word __ll_str_local?
    let sl a n in
        0
        sl strlist_len for j in
            j sl swap strlist_get
            let ea en in
                en n 4 + == and-if ea n a n streq ea n + 4 ":str" streq and end if drop 1 end
            end
        end
    end
end

# The local as an item: NAME:TYPE when its type is known (the innermost of that
# name), else NAME.
[*, locals:ptr, name:ptr | len:int] -> [*, addr:ptr | len:int]
word __ll_typed_local
    let sl a n in
        sl strlist_len let j in
            while j 0 > do
                -1 j+!
                sl j strlist_get let ea en in
                    en n > and-if ea n a n streq ea n + u8@ ':' == and end if ea en ret end
                    # (its own entry: a type stands right beside it)
                    ea en a n streq and-if j 0 > and-if sl j 1 - strlist_get let pa pn in pn n > and-if pa n a n streq pa n + u8@ ':' == and end not end end end if
                        a n ret
                    end
                end
            end
        end
        a n
    end
end

# What stands for an effect's output on the stack: a letter is the cell of the input
# with that letter, or its type when several have it and they are not alike.
[*, st:ptr, ins:ptr, item:ptr | item_len:int] -> [*, addr:ptr | len:int]
word __ll_letter_cell
    let st ins a n in
        n 1 == if a u8@ dup 'a' < swap 'z' > or else 1 end if a n ret end
        0 0 0
        let ca cn many in
            st strlist_len ins strlist_len - let low in
                low 0 < if a n ret end
                ins strlist_len for i in
                    ins i strlist_get a n streq if
                        st low i + strlist_get let ta tn in
                            cn if ta tn ca cn streq not if 1 many! end end
                            tn cn! ta ca!
                        end
                    end
                end
            end
            many cn 0 == or if
                ca cn ':' last_index_of_byte let i in i 0 > if ca i + 1 + cn i - 1 - else a n end end
            else ca cn end
        end
    end
end

# The stack after token i (0: not known from here on).
[*, file:int, i:int, kind:any, text:ptr, text_len:int, stack:ptr | locals:ptr] -> [* | stack:ptr]
word __ll_step
    let f i kind ta tn st locals in
        kind LK_STRING == if st "addr:ptr" strlist_push "len:int" strlist_push ret end
        kind LK_CHAR == if st ta tn ":int" __ll_name2 strlist_push ret end
        ta tn _ll_number? if st ta tn ta tn parse_int nip if ":int" elif ta tn "_" contains? ta tn "." contains? not and if ":int" else ":float" end __ll_name2 strlist_push ret end
        locals ta tn strlist_contains? if
            # (a str local: its two cells)
            locals ta tn __ll_str_local? if
                st ta tn ".ptr" __ll_name2 strlist_push ta tn ".len" __ll_name2 strlist_push ret
            end
            st locals ta tn __ll_typed_local strlist_push ret
        end
        # (NAME! sets a let local, NAME+! adds to it: its cells taken)
        ta tn ll_local_set for cut in
            locals ta tn 1 - cut - strlist_contains? if
                st locals ta tn 1 - cut - __ll_str_local? if 2 else 1 end __ll_pop not if 0 ret end
                st ret
            end
        end
        tn 1 > ta u8@ 38 == and if st ta tn ":ptr" __ll_name2 strlist_push ret end
        ta tn ll_find
        dup 0 < and-if drop f i ll_field_def 1 end
        let d local in
            d 0 < if
                # (a global's words)
                ta tn ll_global_part 0 == if 0 ret end
                ta tn + 1 - u8@ '@' == if st ta tn strlist_push ret end
                st 1 __ll_pop if st else 0 end ret
            end
            d 2 ll_def is? [LD_CONST | LD_GLOBAL] if st ta tn strlist_push ret end
            d ll_effect d ll_def_name _ll_items
            let ins outs ok in
                ok not if 0 ret end
                strlist_new let left in
                    outs strlist_len for j in
                        left local if outs j strlist_get else st ins outs j strlist_get __ll_letter_cell end strlist_push left!
                    end
                    outs strlist_free
                    # (p.x@: the struct's address is p's)
                    st ins strlist_len local - 0 max __ll_pop
                    ins strlist_free
                    not if left strlist_free 0 ret end
                    left strlist_len for j in st left j strlist_get strlist_push st! end
                    left strlist_free
                end
                st
            end
        end
    end
end

# "[a b c]", "[?]" for 0 (a new string).
[* | stack:ptr] -> [*, addr:ptr | len:int]
word ll_stack_text
    dup 0 == if drop "[?]" str_copy ret end
    64 strbuf_new "[" strbuf_append
    let st sb in
        0
        while dup st strlist_len < do
            dup if sb " " strbuf_append drop end
            # (a type without a name is `:TYPE` in an effect's form)
            dup st swap strlist_get let a n in
                n for i in
                    a i + u8@ dup ':' == i 0 == or-if a i + 1 - u8@ '|' == end and if drop else sb swap strbuf_append_char drop end
                end
            end
            1 +
        end
        drop
        sb "]" strbuf_append strbuf_detach
    end
end

# ---------------------------------------------------------------------------
#  Of a token
# ---------------------------------------------------------------------------

# Whether token i of the file is that word or bracket.
[*, file:int, i:int, word:ptr | word_len:int] -> [* | bool]
word _ll_tok_is?
    let f i a n in
        i f _ll_ftoks ll_ntoks >= if 0 ret end
        f i _ll_tok_kind is? [LK_WORD | LK_PUNCT] not if 0 ret end
        f i _ll_tok_text a n streq
    end
end

# Whether a token among a let's names names a local: what is no brace, no `:Point` after
# a struct's fields and no field's name before a local's (`x:` of `{ x: across }:Point`).
[*, addr:ptr | len:int] -> [* | bool]
word _ll_names_local?
    let a n in
        n 0 == if 0 ret end
        a u8@ is? ['{' | '}' | ':'] a n + 1 - u8@ ':' == or not
    end
end

# The text up to its first ch (all of it without one).
[*, addr:ptr, len:int | ch:int] -> [*, addr:ptr | len:int]
word _ll_cut
    let a n ch in
        0
        let j in
            while j n < and-if a j + u8@ ch != end do 1 j+! end
            a j
        end
    end
end

# ---------------------------------------------------------------------------
#  The L2 tree
# ---------------------------------------------------------------------------

# Whether the directory holds an L2 tree (its stdlib/core/core.sl).
[*, dir:ptr | dir_len:int] -> [* | bool]
word __ll_tree? "stdlib/core/core.sl" path_join 2dup is_file? -rot str_free end

# The L2 tree: $L2_ROOT, else the one the executable is in (DIR/build or
# DIR/tools beside DIR/stdlib; an install's PREFIX/share/l2/tools), else
# an installed one ($XDG_DATA_HOME/l2 or ~/.local/share/l2,
# /usr/local/share/l2, /usr/share/l2, /usr/lib/l2); the executable's when none is.
[*] -> [*]
word _ll_set_root
    "L2_ROOT" getenv if str_copy ll_root_n! ll_root! ret end
    2drop
    "/proc/self/exe" realpath ignore path_dir path_dir
    2dup __ll_tree? if ll_root_n! ll_root! ret end
    strlist_new
    "XDG_DATA_HOME" getenv if "l2" path_join else
        2drop "HOME" getenv if ".local/share/l2" path_join else 2drop "" str_copy end
    end
    strlist_push "/usr/local/share/l2" strlist_push "/usr/share/l2" strlist_push "/usr/lib/l2" strlist_push
    let ea en dirs in
        dirs strlist_len for j in
            j dirs swap strlist_get
            2dup __ll_tree? if
                str_copy ll_root_n! ll_root!
                ea en str_free dirs 0 strlist_get str_free dirs strlist_free ret
            end
            2drop
        end
        dirs 0 strlist_get str_free dirs strlist_free
        ea en ll_root_n! ll_root!
    end
end
