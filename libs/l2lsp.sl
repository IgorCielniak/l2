# l2lsp.sl: the language server for L2 (`l2 lsp`, tools/l2lsp.sl), on
# libs/lsp.sl
#
#   args l2lsp_run       # -> status; args: a string list, as l2lsp's command line
#
#   l2lsp [--compiler PATH] [--root DIR]      the server, on stdin and stdout
#   l2lsp --stack FILE WORD                   the stack after each token of WORD
#   l2lsp --defs FILE                         the definitions the analysis finds
#
# It answers hover, definition, completion, signature help, references,
# rename (of words defined in the workspace), document and workspace
# symbols, formatting (libs/l2fmt.sl), folding ranges, semantic tokens,
# inlay hints (the stack after each line of a word) and code actions (the
# compiler's fixes; the selection made a word of its own, l2extract.sl), and
# publishes diagnostics when the client is quiet.  A workspace/symbol
# query that starts with `effect:` and holds a stack effect
# (`effect:[* | ptr, int] -> [* | int]`) finds the documented words whose
# effect has that shape: the same number of inputs and outputs, names
# ignored, `*` the rest, spaces free (as `l2 docs --effect`).  Completion
# and hover know the names of `for`, `upto` and `range` loops inside their
# bodies.
#
# The analysis reads the source: the document's tokens, and the
# definitions of it and of the files it imports (followed as the compiler
# follows them, `import PATH as P` under its prefix): words, :asm words,
# macros, constants, globals, externs, callbacks and structs with the
# words they make.  A definition's effect and documentation are its
# comments (the `#name [..] -> [..]` header above it, and the comment
# block it is in); the stack after each token of a definition is followed
# from the callees' effects (branches in order).  The diagnostics are the
# compiler's (`--check --diagnostics-format json` on a copy of the
# document beside it, --artifact obj so a file without main is not an
# error), the fixes they carry as code actions.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import smap.sl
import dyn_arr.sl
import process.sl
import poll.sl
import json.sl
import ./lsp.sl
import ./l2fmt.sl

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

#__ll_space? [*, addr, len | at] -> [* | size]
# The bytes of the white space character at AT (0: none there).
word __ll_space?
    let a n at in
        at n >= if 0 ret end
        a at + c@
        let b in
            b 32 == b 9 >= b 13 <= and or if 1 ret end
            b 128 < if 0 ret end
        end
        a at + n at - utf8_decode
        let cp size in
            cp 133 == cp 160 == or cp 5760 == or if size ret end
            cp 8192 >= cp 8202 <= and if size ret end
            cp 8232 == cp 8233 == or cp 8239 == or cp 8287 == or cp 12288 == or if size ret end
            0
        end
    end
end

#__ll_punct? [* | byte] -> [* | flag]
word __ll_punct?
    let b in
        b 40 == b 41 == or b 91 == or b 93 == or b 123 == or b 125 == or b 59 == or b 44 == or
    end
end

global __ll_hole_t      # the token list with a hole (0: none)
global __ll_hole_at     # the tokens before it
global __ll_hole_n      # how many tokens it has room for
global __ll_hole_off    # what the offsets after it lack,
global __ll_hole_line   # and the lines

#__ll_push_tok [*, toks, start, end, line, col | kind] -> [* | toks]
word __ll_push_tok
    let t s e l c k in
        t s da_push e da_push l da_push c da_push k da_push
    end
end

#ll_tok [*, toks, i | field] -> [* | x]
# Field 0 (start) .. 4 (kind) of token i.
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

#ll_ntoks [* | toks] -> [* | n]
word ll_ntoks
    dup da_len 5 / swap __ll_hole_t @ == if __ll_hole_n @ - end
end

#__ll_tok_state [*, toks | i] -> [* | state]
# How far into an :asm word's head the text is before token i.
word __ll_tok_state
    let t i in
        t __ll_hole_t @ == if i __ll_hole_at @ >= if i __ll_hole_n @ + i! end end
        t i 5 * 4 + da_get 8 shr
    end
end

#__ll_skip_to [*, addr, len, at | byte] -> [* | at]
# Where the byte next occurs from AT on (escaped ones, after a
# backslash, skipped, but for a comment's newline), or the text's end.
word __ll_skip_to
    with a n at b in
        while at @ n @ < do
            a @ at @ + c@
            let c in
                c b @ == if at @ ret end
                c 92 == b @ 96 != and b @ 10 != and if at at @ 1 + ! end
            end
            at at @ 1 + !
        end
        n @
    end
end

#__ll_pointer_star? [*, addr, len | at] -> [* | flag]
# Whether AT is the * of a function pointer's (*NAME)(: a token of its own.
word __ll_pointer_star?
    let a n at in
        a at + c@ 42 == at 0 > and not if 0 ret end
        a at + 1 - c@ 40 != if 0 ret end
        a n at 41 __ll_skip_to
        let e in
            e 1 + n >= if 0 ret end
            a e + 1 + c@ 40 != if 0 ret end
            a at + e at - 10 index_of_byte 0 <
        end
    end
end

#ll_tokens [*, addr | len] -> [* | toks]
# The text's tokens (comments included), in order.
word ll_tokens 256 da_new 0 0 0 0 0 -1 0 0 __ll_lex drop end

#__ll_lex [*, addr, len, toks, at, line, lstart, asm, old, i, from | delta] -> [*, toks | i]
# The text's tokens from the offset AT on added to TOKS (its line, where
# the line starts, and an :asm head's state there).  With an OLD token
# list (not 0) it stops at the first token on a line that starts after
# FROM that is one of OLD's, from its token I on, DELTA bytes further, in the
# same state: I is that token, or how many OLD has.
word __ll_lex
    with a n toks at line lstart asm old oi from delta in
        while at @ n @ < do
            a @ n @ at @ __ll_space?
            let sp in
                sp if
                    a @ at @ + c@ 10 == if line line @ 1 + ! lstart at @ 1 + ! end
                    at at @ sp + !
                else
                    old @ if
                        lstart @ from @ > if
                            old @ ll_ntoks at @ delta @ -
                            let on want in
                                while oi @ on < if old @ oi @ 0 ll_tok want < else 0 end do oi oi @ 1 + ! end
                                oi @ on < if
                                    old @ oi @ 0 ll_tok want == if old @ oi @ __ll_tok_state asm @ == if toks @ oi @ ret end end
                                end
                            end
                        end
                    end
                    a @ at @ + c@ at @ line @ at @ lstart @ -
                    let b s l c in
                        b 35 == if
                            # (a comment, to the end of the line)
                            a @ n @ at @ 10 __ll_skip_to
                            let e in
                                toks @ s e l c LK_COMMENT asm @ 8 shl bor __ll_push_tok toks swap !
                                at e !
                            end
                        else
                            asm @ 2 == b 123 == and if
                                # (an :asm body, raw to its })
                                a @ n @ at @ 125 __ll_skip_to 1 + n @ min
                                let e in
                                    toks @ s e l c LK_ASM asm @ 8 shl bor __ll_push_tok toks swap !
                                    s
                                    while dup e < do
                                        a @ over + c@ 10 == if line line @ 1 + ! dup 1 + lstart swap ! end
                                        1 +
                                    end
                                    drop
                                    at e ! asm 0 !
                                end
                            else
                                b 34 == b 96 == or if
                                    # (a string or a backtick's text, to its closing quote)
                                    a @ n @ at @ 1 + b __ll_skip_to 1 + n @ min
                                    let e in
                                        toks @ s e l c b 34 == if LK_STRING else LK_QUOTE end asm @ 8 shl bor __ll_push_tok
                                        toks swap !
                                        s
                                        while dup e < do
                                            a @ over + c@ 10 == if line line @ 1 + ! dup 1 + lstart swap ! end
                                            1 +
                                        end
                                        drop
                                        at e !
                                    end
                                else
                                    b __ll_punct? if 1 else a @ n @ s __ll_pointer_star? end if
                                        toks @ s s 1 + l c LK_PUNCT asm @ 8 shl bor __ll_push_tok toks swap !
                                        at at @ 1 + !
                                    else
                                        a @ n @ at @ __ll_word_end
                                        let e kind in
                                            toks @ s e l c kind asm @ 8 shl bor __ll_push_tok toks swap !
                                            at e !
                                            # (a newline between quotes)
                                            kind LK_CHAR == if
                                                e s 1 + range a @ over + c@ 10 == if line line @ 1 + ! 1 + lstart swap ! else drop end end
                                            end
                                            # (`:asm NAME ... {`: the body after it)
                                            a @ s + e s - ":asm" streq if asm 1 ! else
                                                asm @ 1 == if asm 2 ! end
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
        toks @ old @ if old @ ll_ntoks else 0 end
    end
end

#__ll_word_end [*, addr, len | at] -> [*, end | kind]
# Where the word (or character literal) at AT ends: at white space, a
# punctuation byte, a string, a backtick or a comment.
word __ll_word_end
    let a n at in
        a at + c@ 39 == at 2 + n < and if
            # ('x', '\x', '\xNN', a character of more bytes)
            a n at 1 + 39 __ll_skip_to
            dup n < over at 12 + < and if 1 + LK_CHAR ret end
            drop
        end
        at
        while
            dup n < dup if
                drop a over + c@
                let b in
                    b 35 != b 34 != and b 96 != and b __ll_punct? not and
                end
                dup if drop a n 2 pick __ll_space? 0 == end
            end
        do
            1 +
        end
        # (a [] right after a word is a part of it: S.tags[])
        dup 1 + n < if a over + c@ 91 == a 2 pick 1 + + c@ 93 == and if 2 + end end
        LK_WORD
    end
end

#ll_text [*, addr, len, toks | i] -> [*, addr | len]
# Token i's text.
word ll_text
    let a n t i in
        a t i 0 ll_tok + t i 1 ll_tok t i 0 ll_tok -
    end
end

#ll_asm_decl_end [*, toks | i] -> [* | j]
# After the name and the declaration of operands (`[*, a:rax | b:rbx] ->
# [* | c:rax]`) of the :asm word at token i: its body, or the text's end.
word ll_asm_decl_end
    let t i in
        i 1 +
        while dup t ll_ntoks < if t over 4 ll_tok LK_ASM != else 0 end do 1 + end
    end
end

#ll_asm_operand? [*, addr, len, toks | i] -> [* | flag]
# Whether token i, in an :asm word's declaration, names an operand.
word ll_asm_operand?
    let a n t i in
        t i 4 ll_tok LK_WORD != if 0 ret end
        a n t i ll_text
        let wa wn in
            wa wn "*" streq wa wn "->" streq or wa wn "|" streq or wa wn "R:" streq or not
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

global ll_paths         # the files' paths (a string list)
global ll_texts         # their texts (a string list)
global ll_toks          # their token lists
global ll_seen          # path -> file index (with "PREFIX\n" before it for a prefixed import)
global ll_defs          # the definitions
global ll_names         # name -> the newest definition's index
global ll_made          # the names the stacks made (a|b, name.ptr)
global ll_made_at       # each by its text (a smap)
global ll_root          # the L2 tree (its stdlib is ROOT/stdlib)
global ll_root_n
global ll_doc_text      # the document's own text (its file is file 0)
global ll_doc_n
global ll_kept          # 1 when ll_reanalyse kept the last analysis and only moved it:
global ll_kept_from     # ... the text before this offset is as it was,
global ll_kept_to       # ... and so is the old one's from here on,
global ll_kept_off      # ... now this many bytes further
global __ll_stamps      # when each file was changed last, as it was read (the document: 0)
global __ll_missed      # the imports that named no file: a directory, a path each (a string list)

#ll_def [*, i | field] -> [* | x]
# Field 0 (name) .. 7 of definition i.
word ll_def
    let i f in ll_defs @ i 8 * f + da_get end
end

#ll_ndefs [*] -> [* | n]
word ll_ndefs ll_defs @ da_len 8 / end

#ll_def_name [* | i] -> [*, addr | len]
word ll_def_name dup 0 ll_def swap 1 ll_def end

#__ll_add_def [*, name, name_len, kind, file, at, keyword, effect | effect_len] -> [*]
# A definition (the name, a new string, taken; the effect copied).
word __ll_add_def
    let na nn k f at kw ea en in
        na nn
        let ca cn in
            ll_names @ ca cn ll_ndefs smap_set ll_names!
            en if ea en str_copy else 0 0 end
            let xa xn in
                ll_defs @ ca da_push cn da_push k da_push f da_push at da_push kw da_push
                xa da_push xn da_push ll_defs!
            end
        end
    end
end

#ll_find [*, name | name_len] -> [* | index]
# The definition the name means (the newest), or -1.
word ll_find
    ll_names @ -rot smap_get if nip else 2drop -1 end
end

#ll_drop_defs [* | from] -> [*]
# Takes back the definitions from this index on, whose names no definition
# before them has.
word ll_drop_defs
    let from in
        ll_ndefs from - 0 max upto
            from + dup ll_def_name
            let d na nn in
                ll_names @ na nn smap_remove drop ll_names!
                d 7 ll_def 0 > if d 6 ll_def d 7 ll_def str_free end
                na nn str_free
            end
        end
        ll_defs @ from ll_ndefs min 8 * da_truncate ll_defs!
    end
end

#__ll_real [*, path | path_len] -> [*, addr, len | ok]
# realpath of a new string, which it frees.
word __ll_real
    2dup realpath 0 ==
    let pa pn ra rn ok in
        pa pn str_free
        ok if ra rn 1 else ra rn str_free 0 0 0 end
    end
end

#__ll_resolve [*, dir, dir_len, path | path_len] -> [*, addr, len | ok]
# The file an import names: in the importing file's directory, then the
# L2 tree and its stdlib (a new string, resolved).
word __ll_resolve
    let da dn pa pn in
        pa c@ 47 == if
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

#__ll_file [*, path, path_len, text | text_len] -> [* | file]
# A file read for the analysis: its index (its tokens made).
word __ll_file
    let pa pn ta tn in
        ll_paths @ strlist_len
        ll_paths @ pa pn str_copy strlist_push ll_paths!
        ll_texts @ ta tn strlist_push ll_texts!
        ll_toks @ ta tn ll_tokens da_push ll_toks!
        __ll_stamps @ 0 da_push __ll_stamps!
    end
end

#__ll_ftext [* | file] -> [*, addr | len]
word __ll_ftext ll_texts @ swap strlist_get end

#_ll_ftoks [* | file] -> [* | toks]
word _ll_ftoks ll_toks @ swap da_get end

#ll_def_line [* | def] -> [* | line]
# The line the definition's name is on (from 1).
word ll_def_line let d in d 3 ll_def _ll_ftoks d 3 ll_def d 4 ll_def ll_tok_index 2 ll_tok 1 + end end

#__ll_line_of [*, toks | i] -> [* | line]
word __ll_line_of 2 ll_tok end

#__ll_tok_text [*, file | i] -> [*, addr | len]
# Token i of the file's text.
word __ll_tok_text
    let f i in
        f __ll_ftext f _ll_ftoks i ll_text
    end
end

#__ll_tok_kind [*, file | i] -> [* | kind]
word __ll_tok_kind swap _ll_ftoks swap 4 ll_tok end

#__ll_next [*, file | i] -> [* | j]
# The next token after i that is not a comment (the count of tokens when
# there is none).
word __ll_next
    let f i in
        f _ll_ftoks ll_ntoks
        i 1 +
        while 2dup > dup if drop f over __ll_tok_kind LK_COMMENT == end do 1 + end
        nip
    end
end

#__ll_cat_on [*, a, a_len, b | b_len] -> [*, addr | len]
# str_cat that frees its first string.
word __ll_cat_on
    let a an b bn in
        a an b bn str_cat a an str_free
    end
end

#__ll_name [*, prefix, prefix_len, addr | len] -> [*, addr | len]
# The name under the prefix ("P.name"; the name itself for none), a new
# string.
word __ll_name
    let pa pn a n in
        pn 0 == if a n str_copy ret end
        pa pn "." str_cat a n __ll_cat_on
    end
end

#__ll_name_with [*, prefix, prefix_len, addr, len, suffix | suffix_len] -> [*, addr | len]
# __ll_name of the name with the suffix.
word __ll_name_with
    str_cat
    let pa pn a n in
        pa pn a n __ll_name a n str_free
    end
end

#__ll_field_word [*, prefix, prefix_len, base, base_len, file, at, keyword, suffix, suffix_len, effect | effect_len] -> [*]
# One of the words of a struct's field (base: STRUCT.FIELD).
word __ll_field_word
    let pa pn ba bn f at kw xa xn ea en in
        pa pn ba bn xa xn __ll_name_with LD_FIELD f at kw ea en __ll_add_def
    end
end

#__ll_field_type [*, prefix, prefix_len, file | at] -> [*, struct, scalar | array]
# The type after a field's name at token `at`: the definition of the struct
# it is (-1: none), whether @ and ! read and set it, and whether it is an
# array.
word __ll_field_type
    let pa pn f at in
        f at __ll_next
        with t in
            f t @ __ll_tok_text "struct" streq if t f t @ __ll_next ! end
            t @ f _ll_ftoks ll_ntoks >= if -1 1 0 ret end
            f t @ __ll_tok_text
            let ta tn in
                pa pn ta tn __ll_name
                let na nn in
                    # (a kind has no .size)
                    na nn ".size" str_cat 2dup ll_find 0 >= rot rot str_free if na nn ll_find else -1 end
                    na nn str_free
                    ta tn _ll_number? if ta tn "1" streq ta tn "2" streq or ta tn "4" streq or ta tn "8" streq or else 1 end
                    # (a count: the last token before the next field or end)
                    t f t @ __ll_next !
                    while t @ f _ll_ftoks ll_ntoks < do
                        f t @ __ll_tok_text
                        let xa xn in
                            xa xn "field" streq xa xn "cfield" streq or xa xn "end" streq or if 0 ret end
                            xa xn _ll_number? if 1 ret end
                        end
                        t f t @ __ll_next !
                    end
                    0
                end
            end
        end
    end
end

#__ll_field_words [*, prefix, prefix_len, file, struct, keyword, field | at] -> [*]
# The words a struct's field makes: S.F.offset, S.F.size, S.F.addr, S.F@
# and S.F!, an array's S.F.count, S.F[], S.F@[] and S.F![], and those of the
# fields of a struct in it (S.F.G@).
word __ll_field_words
    let pa pn f s kw fl at in
        f s __ll_tok_text "." str_cat f fl __ll_tok_text __ll_cat_on
        let ba bn in
            pa pn f fl __ll_field_type
            let inner scalar array in
                pa pn ba bn f at kw ".offset" "[*] -> [* | bytes]" __ll_field_word
                pa pn ba bn f at kw ".size" "[*] -> [* | bytes]" __ll_field_word
                pa pn ba bn f at kw ".addr" "[* | ptr] -> [* | addr]" __ll_field_word
                array if
                    pa pn ba bn f at kw ".count" "[*] -> [* | n]" __ll_field_word
                    pa pn ba bn f at kw "[]" "[*, ptr | i] -> [* | addr]" __ll_field_word
                end
                inner 0 >= if
                    array not if pa pn ba bn f at kw inner __ll_inner_words end
                elif scalar if
                    pa pn ba bn f at kw array if "@[]" "[*, ptr | i] -> [* | value]" else "@" "[* | ptr] -> [* | value]" end __ll_field_word
                    pa pn ba bn f at kw array if "![]" "[*, ptr, i | value] -> [*]" else "!" "[*, ptr | value] -> [*]" end __ll_field_word
                end
            end
            ba bn str_free
        end
    end
end

#__ll_inner_words [*, prefix, prefix_len, base, base_len, file, at, keyword | def] -> [*]
# The words of the fields of the struct def, in the field `base` of another.
word __ll_inner_words
    let pa pn ba bn f at kw d in
        # (a field of the struct's own type adds to its words while they are
        # read: only those there now)
        d ll_def_name nip
        d 1 + ll_ndefs
        with sn i nd in
            while i @ nd @ < if i @ 2 ll_def LD_FIELD == i @ ll_def_name d ll_def_name starts_with? and else 0 end do
                i @ ll_def_name sn @ - swap sn @ + swap
                let xa xn in
                    # (the struct's own .size and .align and its .[] are at its name)
                    i @ 4 ll_def d 4 ll_def != if
                        pa pn ba bn f at kw xa xn i @ ll_effect __ll_field_word
                    end
                end
                i i @ 1 + !
            end
        end
    end
end

#__ll_type_name? [*, file | i] -> [* | flag]
# Whether the `struct` at token i is a part of a C type (a cfield's or a C
# declaration's), not a definition.
word __ll_type_name?
    let f i in
        i 0 > if f i 1 - __ll_tok_text else "" end
        let a n in
            a n "extern" streq a n "callback" streq or a n "(" streq or a n "," streq or a n "const" streq or a n "field" streq or a n "cfield" streq or if 1 ret end
        end
        i 1 > if f i 2 - __ll_tok_text "cfield" streq else 0 end
    end
end

#__ll_template_def? [* | def] -> [* | flag]
# Whether the definition is a template's (its keyword).
word __ll_template_def?
    let d in
        d 0 < if 0 ret end
        d 3 ll_def __ll_ftext d 5 ll_def - swap d 5 ll_def + swap "template" starts_with?
    end
end

#__ll_struct [*, prefix, prefix_len, file, i | keyword] -> [* | j]
# A struct's definitions, from its keyword at token i: the struct, its
# size (and align), and its fields' words; the token after its end.
word __ll_struct
    let pa pn f i kw in
        f i __ll_next
        let s in
            s f _ll_ftoks ll_ntoks >= if s ret end
            pa pn f s __ll_tok_text __ll_name
            let na nn in
                na nn ll_find let was in
                    na nn LD_STRUCT f f _ll_ftoks s 0 ll_tok f _ll_ftoks i 0 ll_tok 0 0 __ll_add_def
                    # (in a template its name is the template)
                    was __ll_template_def? if ll_names @ na nn was smap_set ll_names! end
                end
                pa pn na nn ".size" __ll_name_with LD_FIELD f f _ll_ftoks s 0 ll_tok
                f _ll_ftoks i 0 ll_tok "[*] -> [* | bytes]" __ll_add_def
                kw 0 > if
                    pa pn na nn ".align" __ll_name_with LD_FIELD f f _ll_ftoks s 0 ll_tok
                    f _ll_ftoks i 0 ll_tok "[*] -> [* | bytes]" __ll_add_def
                end
                pa pn na nn ".[]" __ll_name_with LD_FIELD f f _ll_ftoks s 0 ll_tok
                f _ll_ftoks i 0 ll_tok "[*, base | i] -> [* | ptr]" __ll_add_def
            end
            f s __ll_next
            with j in
                while j @ f _ll_ftoks ll_ntoks < do
                    f j @ __ll_tok_text
                    let ta tn in
                        ta tn "end" streq if f j @ __ll_next ret end
                        ta tn "field" streq ta tn "cfield" streq or if
                            f j @ __ll_next
                            let fl in
                                fl f _ll_ftoks ll_ntoks < if
                                    pa pn f s f _ll_ftoks i 0 ll_tok fl
                                    f _ll_ftoks fl 0 ll_tok __ll_field_words
                                end
                            end
                        end
                    end
                    j f j @ __ll_next !
                end
                j @
            end
        end
    end
end

#__ll_line_rest [*, file | i] -> [*, addr | len]
# The text after token i up to the end of its line (or a comment).
word __ll_line_rest
    let f i in
        f __ll_ftext f _ll_ftoks i 1 ll_tok
        let a n s in
            s
            while dup n < dup if drop a over + c@ dup 10 != swap 35 != and end do 1 + end
            a s + swap s -
        end
    end
end

#__ll_fnptr? [*, addr | len] -> [* | flag]
# The rest of an extern's line has `(*` first: a function pointer's word.
word __ll_fnptr?
    let la ln in
        la ln 40 index_of_byte
        let paren in
            paren 0 > if la paren + 1 + ln paren - 1 - ltrim "*" starts_with? else 0 end
        end
    end
end

#__ll_extern_fnptr [*, prefix, prefix_len, file | i] -> [*]
# A function pointer's word: its effect its signature, the address last.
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
                            na f __ll_ftext drop - kw ea en __ll_add_def
                            ea en str_free
                        end
                    end
                end
            end
        end
    end
end

#__ll_extern [*, prefix, prefix_len, file | i] -> [*]
# An extern's definition, from its keyword at token i: the C form's
# (`extern RET NAME(TYPE name, ...)`: the word before the `(`, its effect
# its signature), a function pointer's (`extern RET (*NAME)(TYPE name,
# ...)`) or the raw form's (`extern NAME IN OUT`).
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
                                    na f __ll_ftext drop - kw ea en __ll_add_def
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
                            ws 0 strlist_get drop f __ll_ftext drop - kw ea en __ll_add_def
                            ea en str_free
                        end
                    end
                    ws strlist_free
                end
            end
        end
    end
end

#__ll_callback [*, prefix, prefix_len, file | i] -> [*]
# A callback's word NAME.cb, from its keyword at token i
# (`callback RET NAME(...)`).
word __ll_callback
    let pa pn f i in
        f i __ll_line_rest 2dup 40 index_of_byte
        let la ln paren in
            paren 0 > if
                la paren trim 2dup " " last_index_of 1 +
                let ha hn sp in
                    pa pn ha sp + hn sp - ".cb" __ll_name_with LD_CALLBACK f
                    ha sp + f __ll_ftext drop - f _ll_ftoks i 0 ll_tok "[*] -> [* | addr]" __ll_add_def
                end
            end
        end
    end
end

#__ll_simple [*, prefix, prefix_len, file, i | kind] -> [*]
# The definition of the name after token i (word, :asm, macro, const,
# global).
word __ll_simple
    let pa pn f i k in
        f i __ll_next
        let j in
            j f _ll_ftoks ll_ntoks >= if ret end
            f j __ll_tok_kind LK_WORD != if ret end
            pa pn f j __ll_tok_text __ll_name k f f _ll_ftoks j 0 ll_tok
            f _ll_ftoks i 0 ll_tok 0 0 __ll_add_def
        end
    end
end

#__ll_embed? [*, file | i] -> [* | flag]
# Whether token i is the `embed` of `embed NAME "path"` (a program's own
# word may have the name).
word __ll_embed?
    let f i in
        f i __ll_tok_kind LK_WORD == if f i __ll_tok_text "embed" streq else 0 end not if 0 ret end
        f i __ll_next
        let j in
            j f _ll_ftoks ll_ntoks >= if 0 ret end
            f j __ll_tok_kind LK_WORD != if 0 ret end
            f j __ll_next
            dup f _ll_ftoks ll_ntoks < if f swap __ll_tok_kind LK_STRING == else drop 0 end
        end
    end
end

#__ll_embed [*, prefix, prefix_len, file | i] -> [*]
# The word an `embed` at token i makes.
word __ll_embed
    let pa pn f i in
        f i __ll_next
        let j in
            pa pn f j __ll_tok_text __ll_name LD_CONST f f _ll_ftoks j 0 ll_tok
            f _ll_ftoks i 0 ll_tok "[*] -> [*, addr | len]" __ll_add_def
        end
    end
end

#__ll_kind? [*, file | i] -> [* | flag]
# Whether token i is the `kind` of `kind NAME BASE` or `kind NAME (...)`,
# at a line's start (a program's own word may have the name).
word __ll_kind?
    let f i in
        f i __ll_tok_kind LK_WORD == if f i __ll_tok_text "kind" streq else 0 end not if 0 ret end
        f _ll_ftoks i 2 ll_tok
        let line in
            i 0 > if f _ll_ftoks i 1 - 2 ll_tok line == if 0 ret end end
            f i __ll_next
            let j in
                f j __ll_next
                let b in
                    b f _ll_ftoks ll_ntoks >= if 0 ret end
                    f j __ll_tok_kind LK_WORD == f _ll_ftoks b 2 ll_tok line == and not if 0 ret end
                    # (`kind LK_CHAR == if`, in a word whose local is named kind:
                    # nothing follows a base)
                    f b __ll_tok_text "(" streq if 1 ret end
                    f b __ll_tok_text drop c@ dup is_alpha? swap 95 == or not if 0 ret end
                    f b __ll_next f _ll_ftoks ll_ntoks < if f _ll_ftoks f b __ll_next 2 ll_tok line != else 1 end
                end
            end
        end
    end
end

#__ll_template? [*, file | i] -> [* | flag]
# Whether token i starts template.sl's `template NAME(T)` or `make NAME
# TEMPLATE(ARG)`: the first of its line (a program's own word may have the
# name).
word __ll_template?
    let f i in
        f i __ll_tok_kind LK_WORD != if 0 ret end
        f i __ll_tok_text "template" streq if 1 elif f i __ll_tok_text "make" streq if 2 else 0 end
        let names in
            names 0 == if 0 ret end
            i 0 > if f _ll_ftoks i 1 - 2 ll_tok f _ll_ftoks i 2 ll_tok == if 0 ret end end
            names for
                f i __ll_next i!
                i f _ll_ftoks ll_ntoks >= if 0 ret end
                f i __ll_tok_kind LK_WORD != if 0 ret end
            end
            f i __ll_next i!
            i f _ll_ftoks ll_ntoks < if f i __ll_tok_text "(" streq else 0 end
        end
    end
end

#__ll_ident? [*, addr | len] -> [* | flag]
# Whether the text is a name as enum.sl's forms take it (letters, digits
# and _, not a digit first).
word __ll_ident?
    let a n in
        n 0 == if 0 ret end
        a c@ is_digit? if 0 ret end
        n for a n r@ - + c@ dup is_alnum? swap 95 == or not if 0 ret end end
        1
    end
end

#__ll_listed? [*, addr | len] -> [* | flag]
# Whether the token can stand in the body of an enum.sl form: a name, a
# number, or a variant's name:kind.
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

#__ll_form? [*, file | i] -> [* | flag]
# Whether token i starts one of enum.sl's forms (enum, bits, variant): the
# first of its line, before a name, and, when it is not in the first
# column (in a private block), with only names and numbers up to its end.
word __ll_form?
    let f i in
        f i __ll_tok_kind LK_WORD != if 0 ret end
        f i __ll_tok_text
        let a n in
            a n "enum" streq a n "bits" streq or a n "variant" streq or not if 0 ret end
        end
        i 0 > if f _ll_ftoks i 1 - 2 ll_tok f _ll_ftoks i 2 ll_tok == if 0 ret end end
        f _ll_ftoks ll_ntoks
        let nt in
            f i __ll_next
            dup nt >= if drop 0 ret end
            dup f swap __ll_tok_text __ll_ident? not if drop 0 ret end
            f _ll_ftoks i 3 ll_tok 0 == if drop 1 ret end
            f swap __ll_next
            while dup nt < do
                dup f swap __ll_tok_text
                let a n in
                    a n "end" streq if drop 1 ret end
                    a n __ll_listed? not if drop 0 ret end
                end
                f swap __ll_next
            end
            drop 0
        end
    end
end

#__ll_tdef [*, prefix, prefix_len, file, at, keyword, base, base_len, suffix, suffix_len, kind, effect | effect_len] -> [*]
# A word one of enum.sl's forms makes, BASE then SUFFIX, located at token
# at.
word __ll_tdef
    let pa pn f at kw ba bn sa sn k ea en in
        pa pn ba bn sa sn __ll_name_with k f at kw ea en __ll_add_def
    end
end

#__ll_type_words [*, prefix, prefix_len, file, at, keyword, type, type_len, form | form_len] -> [*]
# The words of an enum's, a bits' or a variant's type.
word __ll_type_words
    let pa pn f at kw ta tn ka kn in
        pa pn f at kw ta tn ".count" LD_FIELD "[*] -> [* | n]" __ll_tdef
        ka kn "variant" streq if
            pa pn f at kw ta tn ".size" LD_FIELD "[*] -> [* | bytes]" __ll_tdef
            pa pn f at kw ta tn ".tag" LD_FIELD "[* | v] -> [* | tag]" __ll_tdef
            pa pn f at kw ta tn ".free" LD_FIELD "[* | v] -> [*]" __ll_tdef
            ret
        end
        pa pn f at kw ta tn ".name" LD_FIELD "[* | v] -> [*, addr | len]" __ll_tdef
        ka kn "bits" streq if
            pa pn f at kw ta tn ".all" LD_FIELD "[*] -> [* | bits]" __ll_tdef
            pa pn f at kw ta tn ".bit" LD_FIELD "[* | i] -> [*, bit, addr | len]" __ll_tdef
        end
    end
end

#__ll_case [*, prefix, prefix_len, file, keyword, type, type_len | i] -> [*]
# The words of the variant's case named at token i: the constructor and
# .at (their effects from the fields), .tag, .size and the fields' @ and
# !.
word __ll_case
    let pa pn f kw ta tn i in
        f _ll_ftoks i 0 ll_tok
        ta tn "." str_cat f i __ll_tok_text __ll_cat_on
        f _ll_ftoks ll_ntoks
        f i __ll_next
        "[*" str_copy 0
        let at na nn nt j ea en last in
            # (the fields: ", NAME" each, the last one's place kept)
            while j nt < if f j __ll_tok_text 2dup "end" streq -rot "case" streq or not else 0 end do
                f j __ll_tok_text
                let xa xn in
                    xa xn __ll_listed? if
                        en last!
                        ea en ", " __ll_cat_on xa xn __ll_cat_on en! ea!
                        xa xn 58 index_of_byte dup 0 < if drop xn end
                        let k in
                            na nn "." str_cat xa k __ll_cat_on
                            let wa wn in
                                pa pn f f _ll_ftoks j 0 ll_tok kw wa wn "@" LD_FIELD "[* | v] -> [* | value]" __ll_tdef
                                pa pn f f _ll_ftoks j 0 ll_tok kw wa wn "!" LD_FIELD "[*, v | value] -> [*]" __ll_tdef
                                wa wn str_free
                            end
                        end
                    end
                end
                f j __ll_next j!
            end
            ea en " | ptr] -> [* | v]" str_cat
            let ca cn in
                pa pn f at kw na nn ".at" LD_FIELD ca cn __ll_tdef
                ca cn str_free
            end
            pa pn f at kw na nn ".tag" LD_FIELD "[*] -> [* | tag]" __ll_tdef
            pa pn f at kw na nn ".size" LD_FIELD "[*] -> [* | bytes]" __ll_tdef
            last if ea last " | " str_cat ea last 2 + + en last 2 + - __ll_cat_on else ea en str_copy end
            "] -> [* | v]" __ll_cat_on
            let ca cn in
                pa pn f at kw na nn "" LD_MEMBER ca cn __ll_tdef
                ca cn str_free
            end
            ea en str_free na nn str_free
        end
    end
end

#__ll_form [*, prefix, prefix_len, file | i] -> [*]
# The definitions of enum.sl's enum, bits or variant at token i: the type
# and its words, the members' constants, or a variant's cases' words.
word __ll_form
    let pa pn f i in
        f i __ll_tok_text f _ll_ftoks i 0 ll_tok f i __ll_next
        let ka kn kw s in
            f s __ll_tok_text
            let ta tn in
                pa pn ta tn __ll_name LD_ENUM f f _ll_ftoks s 0 ll_tok kw 0 0 __ll_add_def
                pa pn f f _ll_ftoks s 0 ll_tok kw ta tn ka kn __ll_type_words
                f s __ll_next
                let j in
                    while j f _ll_ftoks ll_ntoks < do
                        f j __ll_tok_text
                        let xa xn in
                            xa xn "end" streq if ret end
                            ka kn "variant" streq if
                                xa xn "case" streq if
                                    f j __ll_next j!
                                    j f _ll_ftoks ll_ntoks >= if ret end
                                    pa pn f kw ta tn j __ll_case
                                end
                            elif xa xn __ll_ident? if
                                ta tn "." str_cat
                                let da dn in
                                    pa pn f f _ll_ftoks j 0 ll_tok kw da dn xa xn LD_MEMBER "[*] -> [* | c]" __ll_tdef
                                    da dn str_free
                                end
                            end
                        end
                        f j __ll_next j!
                    end
                end
            end
        end
    end
end

#__ll_form_text [* | def] -> [*, addr | len]
# The source of the form that defines the type or member, from its keyword
# to its end (a part of the file's text).
word __ll_form_text
    let d in
        d 3 ll_def dup _ll_ftoks ll_ntoks over d 5 ll_def ll_tok_index
        let f nt i in
            i
            while dup nt 1 - < if f over __ll_tok_text "end" streq not else 0 end do f swap __ll_next end
            nt 1 - min
            f __ll_ftext drop d 5 ll_def + swap
            f _ll_ftoks swap 1 ll_tok d 5 ll_def -
        end
    end
end

#__ll_member_value [* | def] -> [*, value | ok]
# The value of an enum's or a bits' member, counted from the form's start
# (ok 0: a variant's case, or no value).
word __ll_member_value
    let d in
        d 3 ll_def dup _ll_ftoks ll_ntoks over d 5 ll_def ll_tok_index
        let f nt i in
            f i __ll_tok_text "variant" streq if 0 0 ret end
            f i __ll_tok_text "bits" streq
            f f i __ll_next __ll_next
            let bits j in
                bits 0
                let next val in
                    while j nt < do
                        f j __ll_tok_text parse_int if
                            dup val! bits if 2 * else 1 + end next!
                        else
                            drop next val! bits if next 2 * else next 1 + end next!
                            f j __ll_next
                            let j2 in
                                f _ll_ftoks j 0 ll_tok d 4 ll_def == if
                                    j2 nt < if f j2 __ll_tok_text parse_int if 1 ret end drop end
                                    val 1 ret
                                end
                            end
                        end
                        f j __ll_next j!
                    end
                end
            end
        end
        0 0
    end
end

#__ll_scan [*, prefix, prefix_len | file] -> [*]
# The definitions of the file (under the prefix), its imports read where
# they are.
word __ll_scan
    let pa pn f in
        0
        while dup f _ll_ftoks ll_ntoks < do
            let i in
                f i __ll_tok_kind LK_WORD == if
                    f i __ll_tok_text
                    let ta tn in
                        ta tn "word" streq if pa pn f i LD_WORD __ll_simple end
                        ta tn ":asm" streq if pa pn f i LD_ASM __ll_simple end
                        ta tn "macro" streq if pa pn f i LD_MACRO __ll_simple end
                        ta tn "const" streq if pa pn f i LD_CONST __ll_simple end
                        f i __ll_embed? if pa pn f i __ll_embed end
                        f i __ll_kind? if pa pn f i LD_STRUCT __ll_simple end
                        f i __ll_template? if pa pn f i LD_STRUCT __ll_simple end
                        ta tn "global" streq ta tn "sized_global" streq or if pa pn f i LD_GLOBAL __ll_simple end
                        ta tn "extern" streq if pa pn f i __ll_extern end
                        ta tn "callback" streq if pa pn f i __ll_callback end
                        ta tn "struct" streq if f i __ll_type_name? else 1 end not if pa pn f i 0 __ll_struct drop end
                        ta tn "cstruct" streq ta tn "cunion" streq or if pa pn f i 1 __ll_struct drop end
                        ta tn "import" streq if f i __ll_import end
                    end
                    f i __ll_form? if pa pn f i __ll_form end
                end
                i 1 +
            end
        end
        drop
    end
end

#__ll_import [*, file | i] -> [*]
# The file `import PATH [as P]` at token i names, read (once for each
# prefix) and scanned.
word __ll_import
    let f i in
        f i __ll_next
        let j in
            j f _ll_ftoks ll_ntoks >= if ret end
            f j __ll_next
            let k in
                "" k f _ll_ftoks ll_ntoks < if
                    f k __ll_tok_text "as" streq if
                        2drop f f k __ll_next __ll_tok_text
                    end
                end
                let xa xn in
                    ll_paths @ f strlist_get path_dir f j __ll_tok_text __ll_resolve not if
                        2drop
                        __ll_missed @ ll_paths @ f strlist_get path_dir str_copy strlist_push
                        f j __ll_tok_text str_copy strlist_push __ll_missed! ret
                    end
                    let ra rn in
                        xa xn "\n" str_cat 2dup ra rn str_cat 2swap str_free
                        let ka kn in
                            ll_seen @ ka kn smap_has? nip
                            dup not if ll_seen @ ka kn 1 smap_set ll_seen! end
                            ka kn str_free
                            if ra rn str_free ret end
                        end
                        ra rn file_mtime_ns
                        ra rn file_read not if
                            # (a file that cannot be read now may be later)
                            2drop drop __ll_missed @ "" str_copy strlist_push ra rn strlist_push __ll_missed! ret
                        end
                        let ns ta tn in
                            ra rn ta tn __ll_file
                            __ll_stamps @ ns 2 pick da_set
                            ra rn str_free
                            xa xn rot __ll_scan
                        end
                    end
                end
            end
        end
    end
end

#__ll_free [*] -> [*]
# The last analysis's files and definitions freed (the document's text is
# not the analysis's).
word __ll_free
    ll_paths @ 0 == if ret end
    __ll_hole_t 0 !
    __ll_stamps @ da_free
    __ll_missed @ strlist_len upto __ll_missed @ swap strlist_get str_free end
    __ll_missed @ strlist_free
    0
    while dup ll_paths @ strlist_len < do
        ll_paths @ over strlist_get str_free
        dup if ll_texts @ over strlist_get str_free end
        ll_toks @ over da_get da_free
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
    ll_paths @ strlist_free ll_texts @ strlist_free ll_toks @ da_free ll_defs @ da_free
    ll_names @ smap_free ll_seen @ smap_free
    ll_made @ strlist_len upto ll_made @ swap strlist_get str_free end
    ll_made @ strlist_free ll_made_at @ smap_free
    0 ll_paths!
end

#ll_analyse [*, path, path_len, text | text_len] -> [*]
# The analysis of a document (its path, absolute, and its text): its
# files and definitions, the document file 0.
word ll_analyse
    let pa pn ta tn in
        __ll_free ll_kept 0 !
        strlist_new ll_paths! strlist_new ll_texts! 16 da_new ll_toks! strlist_new ll_made!
        16 smap_new ll_made_at! 16 da_new __ll_stamps! strlist_new __ll_missed!
        64 smap_new ll_seen! 1024 da_new ll_defs! 1024 smap_new ll_names!
        ta tn ll_doc_n! ll_doc_text!
        "\n" pa pn str_cat 2dup ll_seen @ -rot 1 smap_set ll_seen! str_free
        pa pn ta tn __ll_file
        "" rot __ll_scan
    end
end

# ---------------------------------------------------------------------------
#  The analysis after a change
# ---------------------------------------------------------------------------
#
# A change of a document (a letter typed in a word's body) mostly leaves its
# definitions as they were.  ll_reanalyse then reads only the changed lines
# again: their tokens take the old ones' places, and the definitions after
# them move by the change's size.  It analyses the whole document when the
# change might make, rename or end a definition (__ll_quiet?), or when an
# imported file is another one than was read.

#__ll_hole_move [*, toks | i] -> [*]
# The hole of the list before its token i.
word __ll_hole_move
    let t i in
        __ll_hole_n @ __ll_hole_off @ bor __ll_hole_line @ bor 0 == if __ll_hole_at i ! ret end
        t da_data __ll_hole_n @ 40 * __ll_hole_off @ __ll_hole_line @ __ll_hole_at @
        let d gap off line k in
            while k i > do
                k 1 - k!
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
                k 1 + k!
            end
            __ll_hole_at i !
        end
    end
end

#__ll_splice [*, toks, i, j, new, off | line] -> [* | toks]
# The tokens i up to j of the list replaced by NEW's; those after them OFF
# bytes and LINE lines further.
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

#__ll_same_start [*, a, b | n] -> [* | k]
# How many of the first n bytes of the two texts are the same.
word __ll_same_start
    let a b n in
        0
        let i in
            while i 8 + n <= if a i + @ b i + @ == else 0 end do i 8 + i! end
            while i n < if a i + c@ b i + c@ == else 0 end do i 1 + i! end
            i
        end
    end
end

#__ll_same_end [*, a, b | n] -> [* | k]
# How many of the n bytes before a and before b are the same, from the end.
word __ll_same_end
    let a b n in
        0
        let i in
            while i 8 + n <= if a i 8 + - @ b i 8 + - @ == else 0 end do i 8 + i! end
            while i n < if a i 1 + - c@ b i 1 + - c@ == else 0 end do i 1 + i! end
            i
        end
    end
end

#__ll_newlines [*, addr | len] -> [* | n]
word __ll_newlines
    let a n in 0 n upto a + c@ 10 == if 1 + end end end
end

#__ll_def_word? [*, addr | len] -> [* | flag]
# Whether __ll_scan makes definitions of the word.
word __ll_def_word?
    let a n in
        n 4 < n 12 > or if 0 ret end
        a n "word" streq a n ":asm" streq or a n "macro" streq or a n "const" streq or a n "embed" streq or
        a n "kind" streq or a n "global" streq or a n "sized_global" streq or a n "extern" streq or
        a n "callback" streq or a n "struct" streq or a n "cstruct" streq or a n "cunion" streq or
        a n "import" streq or a n "enum" streq or a n "bits" streq or a n "variant" streq or
        a n "template" streq or a n "make" streq or
    end
end

#__ll_def_token? [*, addr, len, toks | i] -> [* | flag]
# Whether token i is such a word.
word __ll_def_token?
    let a n t i in
        t i 4 ll_tok LK_WORD == if a n t i ll_text __ll_def_word? else 0 end
    end
end

#__ll_def_reads [*, addr | len] -> [* | n]
# How many tokens after the word (one of a name's definition) make it.
word __ll_def_reads
    let a n in a n "import" streq a n "embed" streq or a n "kind" streq or a n "make" streq or a n "template" streq or if 3 else 1 end end
end

#__ll_quiet_before? [*, i | line] -> [* | flag]
# Whether no definition before the document's token i reads that token or
# one after it: a change from there on, on the line LINE, leaves them as
# they are.
word __ll_quiet_before?
    let i line in
        0 __ll_ftext 0 _ll_ftoks 0 0 0 i i 20000 - 0 max
        # (n: the tokens that are no comments between j and i; ended: whether
        # an end is one, not right after j, where it is a name; at: n when the
        # nearest was found)
        let a tn t n ended at j low in
            while j low > do
                j 1 - j!
                t j 4 ll_tok
                let k in
                    k LK_WORD == if
                        a tn t j ll_text
                        let wa wn in
                            wa wn "end" streq if
                                1 ended! n 1 + at!
                            elif wa wn __ll_def_word? if
                                wa wn "extern" streq wa wn "callback" streq or if
                                    t j 2 ll_tok line == if 0 ret end
                                elif wa wn "struct" streq wa wn "cstruct" streq or wa wn "cunion" streq or if
                                    ended n at > and not if 0 ret end
                                elif wa wn "enum" streq wa wn "bits" streq or wa wn "variant" streq or if
                                    ended n at > and not if
                                        # (the first of its line, as __ll_form? has it)
                                        j 0 > if t j 1 - 2 ll_tok t j 2 ll_tok != else 1 end if 0 ret end
                                    end
                                elif n wa wn __ll_def_reads < if
                                    0 ret
                                end
                            end
                        end
                    end
                    k LK_COMMENT != if n 1 + n! end
                end
                # (what is before an end on a line before ended there)
                ended n at > and if t j 2 ll_tok line != if 1 ret end end
            end
            j 0 ==
        end
    end
end

#__ll_files_same? [*] -> [* | flag]
# Whether the imported files are as they were read, and the imports that
# named none still do.
word __ll_files_same?
    ll_paths @ strlist_len 1 - upto
        1 + dup ll_paths @ swap strlist_get file_mtime_ns swap __ll_stamps @ swap da_get != if 0 ret end
    end
    __ll_missed @ strlist_len 2 / upto
        2 * dup __ll_missed @ swap strlist_get rot 1 + __ll_missed @ swap strlist_get
        __ll_resolve if str_free 0 ret end 2drop
    end
    1
end

#__ll_shift_defs [*, p, from, off, text | text_len] -> [*]
# The document's definitions after a change of the bytes from p up to FROM
# of the text it had: those after it OFF bytes further, and the effects the
# comments around it may give looked for again.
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
                                    if a kw + n kw - "embed" starts_with? not else 0 end if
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

#__ll_update [*, text | text_len] -> [* | ok]
# The analysis made that of the document's new text, from what changed: 0,
# the analysis no longer to be used, when that cannot be done.
word __ll_update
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
                        while i 0 > if t i 1 - 2 ll_tok t i 2 ll_tok == else 0 end do i 1 - i! end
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
                            bq aq 0 > if a aq + 1 - c@ 10 == if 1 - end end
                            m n - __ll_lex
                            let pline new j in
                                i j p aq a n b m new pline __ll_quiet? not if new da_free 0 ret end
                                p ll_kept_from! m n - ll_kept_off!
                                j t ll_ntoks < if t j 0 ll_tok else n end ll_kept_to!
                                j __ll_structs_at
                                ll_toks @ t i j new m n - b p + bq p - __ll_newlines a p + aq p - __ll_newlines - __ll_splice 0 da_set
                                i new da_len 5 / +
                                let k in
                                    new da_free
                                    p aq m n - a n __ll_shift_defs
                                    b m ll_doc_n! ll_doc_text!
                                    ll_texts @ b 0 da_set ll_texts @ m 1 da_set
                                    # (a struct after it may be a type's name now, or no more)
                                    k __ll_structs_at ==
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#__ll_quiet? [*, i, j, p, aq, a, n, b, m, new | line] -> [* | flag]
# Whether replacing the document's tokens i up to j by the NEW ones, after a
# change of its text's (a) bytes from p up to aq to the text b, leaves its
# definitions as they are but for where they are.
word __ll_quiet?
    let i j p aq a n b m new line in
        0 _ll_ftoks new da_len 5 / m n -
        let t cnt off in
            # (the tokens before the change that are the same)
            0
            let x in
                while i x + j < x cnt < and if
                    t i x + 1 ll_tok p <= t i x + 0 ll_tok new x 0 ll_tok == and
                    t i x + 1 ll_tok new x 1 ll_tok == and t i x + 4 ll_tok new x 4 ll_tok == and
                else 0 end do x 1 + x! end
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

#__ll_structs_at [* | i] -> [* | bits]
# Which of the document's tokens i and i + 1 are a struct that is a part of
# a C type: that depends on the two tokens before (__ll_type_name?).
word __ll_structs_at
    let i in
        0 2 upto
            let k in
                i k + 0 _ll_ftoks ll_ntoks < if
                    0 i k + __ll_tok_text "struct" streq if
                        0 i k + __ll_type_name? if k 1 + bor end
                    end
                end
            end
        end
    end
end

#ll_reanalyse [*, path, path_len, text | text_len] -> [*]
# ll_analyse for the document's text after a change (the last analysis's
# text still there; it may go after this).
word ll_reanalyse
    let pa pn ta tn in
        ll_paths @ if
            ll_paths @ 0 strlist_get pa pn streq if __ll_files_same? else 0 end if
                ta tn __ll_update if ll_kept 1 ! ret end
            end
        end
        pa pn ta tn ll_analyse
    end
end

# ---------------------------------------------------------------------------
#  Comments: effects and documentation
# ---------------------------------------------------------------------------

#__ll_starts? [*, addr | len] -> [* | flag]
# Whether the (non-empty) text starts with #.
word __ll_starts?
    0 > if c@ 35 == else drop 0 end
end

#_ll_line_at [*, text, text_len | at] -> [*, start | end]
# The line the offset is on (its start, and its end before the newline).
word _ll_line_at
    let a n at in
        at
        while dup 0 > if a over + 1 - c@ 10 != else 0 end do 1 - end
        at
        while dup n < if a over + c@ 10 != else 0 end do 1 + end
    end
end

#_ll_modifier_line? [*, addr | len] -> [* | flag]
# A line of modifiers only (inline, preserve, runtime, priority N).
word _ll_modifier_line?
    split_ws 0 0
    with ws i ok in
        ws @ strlist_len 0 == if ws @ strlist_free 0 ret end
        ok 1 !
        while i @ ws @ strlist_len < do
            ws @ i @ strlist_get
            let t tn in
                t tn "inline" streq t tn "preserve" streq or t tn "runtime" streq or if
                    i i @ 1 + !
                else
                    t tn "priority" streq i @ 1 + ws @ strlist_len < and if
                        ws @ i @ 1 + strlist_get parse_int nip if i i @ 2 + ! else ok 0 ! i ws @ strlist_len ! end
                    else
                        ok 0 ! i ws @ strlist_len !
                    end
                end
            end
        end
        ws @ strlist_free
        ok @
    end
end

#__ll_header? [*, addr | len] -> [* | flag]
# Whether the comment (from its #) starts `#name [`.
word __ll_header?
    let a n in
        1
        while dup n < dup if drop a over + c@ dup 32 > swap dup 35 != swap 91 != and and end do 1 + end
        let q in
            q 1 == q n >= or if 0 ret end
            a q + c@ dup 32 == swap 9 == or not if 0 ret end
            q
            while dup n < dup if drop a over + c@ dup 32 == swap 9 == or end do 1 + end
            dup n < if a swap + c@ 91 == else drop 0 end
        end
    end
end

#__ll_effect_in [*, addr | len] -> [*, addr, len | found]
# The first `[...] -> [...]` in the text: "[INS] -> [OUTS]" with its sides
# trimmed (a new string).
word __ll_effect_in
    0
    with a n p in
        while p @ n @ < do
            a @ p @ + c@ 91 == if
                a @ p @ + n @ p @ - 93 index_of_byte
                let q in
                    q 0 >= if
                        p @ q + 1 +
                        while dup n @ < if a @ over + c@ dup 32 == swap 9 == or else 0 end do 1 + end
                        let r in
                            a @ r + n @ r - "->" starts_with? if
                                r 2 +
                                while dup n @ < if a @ over + c@ dup 32 == swap 9 == or else 0 end do 1 + end
                                let s in
                                    s n @ < if
                                        a @ s + c@ 91 == if
                                            a @ s + n @ s - 93 index_of_byte
                                            let t in
                                                t 0 >= if
                                                    "[" a @ p @ + 1 + q 1 - trim str_cat "] -> [" __ll_cat_on
                                                    a @ s + 1 + t 1 - trim __ll_cat_on "]" __ll_cat_on 1 ret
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
            p p @ 1 + !
        end
        0 0 0
    end
end

#ll_effect [* | def] -> [*, addr | len]
# The definition's effect: "[ins] -> [outs]" as its comment writes it (the
# header above it, or another comment of its block), else the operands an
# :asm word declares; an extern's signature, or "" (the analysis's string, found once).
word ll_effect
    let d in
        d 7 ll_def
        dup 0 > if drop d 6 ll_def d 7 ll_def ret end
        0 < if "" ret end
        d __ll_effect_find
        let ea en in
            en 0 == if
                ea en str_free ll_defs @ -1 d 8 * 7 + da_set "" ret
            end
            ll_defs @ ea d 8 * 6 + da_set ll_defs @ en d 8 * 7 + da_set
            ea en
        end
    end
end

#__ll_asm_decl [* | def] -> [*, addr, len | found]
# The operands an :asm word declares after its name (`:asm f [*, a:rax |
# b:rbx] -> [* | c:rax] {`), on one line (a new string).
word __ll_asm_decl
    let d in
        d 2 ll_def LD_ASM != if 0 0 0 ret end
        d 3 ll_def
        let f in
            f f d 4 ll_def ll_tok_index __ll_next
            let i in
                i f _ll_ftoks ll_ntoks >= if 0 0 0 ret end
                f i __ll_tok_text "[" streq not if 0 0 0 ret end
                f __ll_ftext f _ll_ftoks i 0 ll_tok
                let a n at in
                    a at + n at - 2dup '{' index_of_byte dup 0 < if drop else nip end
                    split_ws dup " " join rot strlist_free
                    let sa sn in
                        sa sn __ll_effect_in sa sn str_free
                    end
                end
            end
        end
    end
end

#ll_hover_effect [* | def] -> [*, addr | len]
# The definition's effect for its description: with the registers of the
# operands an :asm word declares, else ll_effect's (a new string).
word ll_hover_effect
    dup __ll_asm_decl if rot drop ret end 2drop
    ll_effect str_copy
end

#__ll_effect_find [* | def] -> [*, addr | len]
# The effect of the definition's comments, else of the operands an :asm
# word declares (a new string, "" for none).
word __ll_effect_find
    let d in
        d 3 ll_def __ll_ftext d 5 ll_def
        let a n at in
            a n at _ll_line_at
            let ls le in
                # (its own line, then the comment block above it, nearest first)
                16 da_new ls da_push le da_push ls
                with lines cursor in
                    while cursor @ 0 > lines @ da_len 80 < and do
                        a n cursor @ 1 - _ll_line_at
                        let ps pe in
                            a ps + pe ps - ltrim
                            let ta tn in
                                ta tn __ll_starts? not if
                                    lines @ da_len 2 == a ps + pe ps - _ll_modifier_line? and if
                                        lines @ ps da_push pe da_push lines swap ! cursor ps !
                                    else
                                        cursor 0 !
                                    end
                                else
                                    lines @ ps da_push pe da_push lines swap ! cursor ps !
                                end
                            end
                        end
                    end
                    1
                    while dup 0 >= do
                        let headers in
                            0
                            while dup lines @ da_len < do
                                lines @ over da_get lines @ 2 pick 1 + da_get
                                let s e in
                                    a s + e s - 35 index_of_byte
                                    let h in
                                        h 0 >= if
                                            a s + h + e s - h -
                                            let ca cn in
                                                headers not ca cn __ll_header? or if
                                                    ca 1 + cn 1 - __ll_effect_in if lines @ da_free rot drop ret end
                                                    2drop
                                                end
                                            end
                                        end
                                    end
                                end
                                2 +
                            end
                            drop
                            headers 1 -
                        end
                    end
                    drop
                    lines @ da_free
                end
            end
        end
        d __ll_asm_decl if ret end 2drop
        "" str_copy
    end
end

#ll_doc [* | def] -> [*, addr | len]
# The comment block above the definition's line: its lines without their
# # and the spaces around (a new string, "" for none).
word ll_doc
    let d in
        d 3 ll_def __ll_ftext d 5 ll_def
        let a n at in
            a n at _ll_line_at drop
            strlist_new
            with cursor sl in
                while cursor @ 0 > do
                    a n cursor @ 1 - _ll_line_at
                    let ps pe in
                        a ps + pe ps - ltrim
                        let ta tn in
                            ta tn __ll_starts? if
                                sl @ ta 1 + tn 1 - trim strlist_push sl swap ! cursor ps !
                            else
                                cursor 0 !
                            end
                        end
                    end
                end
                256 strbuf_new sl @ strlist_len
                while dup 0 > do
                    1 -
                    over sl @ 2 pick strlist_get strbuf_append drop
                    dup if over 10 strbuf_append_char drop end
                end
                drop strbuf_detach
                sl @ strlist_free
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The stack through a definition
# ---------------------------------------------------------------------------

#ll_tok_index [*, file | offset] -> [* | i]
# The index of the file's token that starts at or before the offset (the
# last such; -1 for none).
word ll_tok_index
    let f off in
        f _ll_ftoks
        let t in
            0 t ll_ntoks
            with lo hi in
                while lo @ hi @ < do
                    lo @ hi @ + 2 /
                    let mid in
                        t mid 0 ll_tok off > if hi mid ! else lo mid 1 + ! end
                    end
                end
                lo @ 1 -
            end
        end
    end
end

#_ll_toplevel? [*, file | i] -> [* | flag]
# Whether token i starts a definition (or a directive) in the first column,
# or first on its line (one in a private block, indented).
word _ll_toplevel?
    let f i in
        f _ll_ftoks i 3 ll_tok 0 != if
            i 0 > if f _ll_ftoks i 1 - 2 ll_tok f _ll_ftoks i 2 ll_tok == else 0 end
            if 0 ret end
        end
        f i __ll_tok_kind LK_WORD != if 0 ret end
        f i __ll_tok_text
        let a n in
            a n "word" streq a n "inline" streq or a n ":asm" streq or a n "macro" streq or
            a n "const" streq or a n "embed" streq or a n "global" streq or a n "sized_global" streq or
            a n "extern" streq or a n "callback" streq or a n "struct" streq or
            a n "cstruct" streq or a n "cunion" streq or a n "import" streq or
            a n "cimport" streq or a n "compile-time" streq or a n "priority" streq or
        end
        f i __ll_form? or
    end
end

#ll_body [* | def] -> [*, from | to]
# The tokens of a word's body (from after its name up to, not including,
# its end: the last `end` before the next definition in the first column).
word ll_body
    let d in
        d 3 ll_def
        d 3 ll_def d 4 ll_def ll_tok_index 1 +
        d 3 ll_def _ll_ftoks ll_ntoks
        let f from n in
            from from
            with k last in
                while k @ n < dup if drop f k @ _ll_toplevel? not end do
                    f k @ __ll_tok_kind LK_WORD == if
                        f k @ __ll_tok_text "end" streq if last k @ ! end
                    end
                    k k @ 1 + !
                end
                from last @
            end
        end
    end
end

#_ll_items [*, effect, effect_len, name | name_len] -> [*, ins, outs | ok]
# The items (string lists) of an effect's sides, the `*`s left out; 0 0 0
# when a side is not known (`...`) or there is no effect.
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

#__ll_sep? [*, addr, i | n] -> [* | flag]
# Whether byte i (before n) of the text is , or |.
word __ll_sep?
    let a i n in
        i n < if
            a i + c@ dup 44 == swap 124 == or
        else
            0
        end
    end
end

#__ll_no_register [*, addr | len] -> [*, addr | len]
# An item without the register an :asm word declares for it (a:rax: a;
# a:float:xmm0: a:float).
word __ll_no_register
    2dup
    while dup 0 > if 2dup + 1 - c@ ':' != else 0 end do 1 - end
    nip 1 -
    let a n k in
        k 1 < if a n ret end
        "rax rbx rcx rdx rsi rdi r8 r9 r10 r11 r14 r15 xmm0 xmm1 xmm2 xmm3 xmm4 xmm5 xmm6 xmm7 xmm8 xmm9 xmm10 xmm11 xmm12 xmm13 xmm14 xmm15"
        a k + 1 + n k - 1 - _ls_word_in? if a k else a n end
    end
end

#__ll_side [*, addr | len] -> [* | sl]
# An effect side's items: its parts between , and |, trimmed, without
# the empty ones and `*`, and without their registers; a str (NAME:str) is
# its two cells, NAME.ptr and NAME.len.
word __ll_side
    strlist_new 0 0
    with a n sl s i in
        while i @ n @ <= do
            i @ n @ == a @ i @ n @ __ll_sep? or if
                a @ s @ + i @ s @ - trim __ll_no_register
                let ta tn in
                    ta tn ":str" ends_with? if
                        sl @ ta tn 4 - ".ptr" __ll_name2 strlist_push ta tn 4 - ".len" __ll_name2 strlist_push sl swap !
                    elif tn 0 > ta tn "*" streq not and if
                        sl @ ta tn strlist_push sl swap !
                    end
                end
                s i @ 1 + !
            end
            i i @ 1 + !
        end
        sl @
    end
end

#_ll_number? [*, addr | len] -> [* | flag]
# Whether the token is a number literal (an integer or a double).
word _ll_number?
    let a n in
        n 0 == if 0 ret end
        a n parse_int nip if 1 ret end
        a c@ dup is_digit? over 45 == or over 43 == or swap 46 == or not if 0 ret end
        a n 95 index_of_byte 0 >= if
            # (1_000: the separators out)
            a n "_" "" replace 2dup parse_int nip -rot str_free ret
        end
        a n str>float nip
    end
end

#__ll_pop [*, stack | n] -> [* | ok]
# N items off the stack (a string list), when it has them.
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
    field st 8              # the stack now
    field locals ptr        # the names in scope (a string list)
    field block StackBlock* # the innermost open block
    field even int          # each end closes a block known here
    field lost int          # nothing is known from here on
end

# An open block of a body.
struct StackBlock
    field up StackBlock*
    field kind int          # BK_IF ...
    field saved 8           # the stack where the code goes on when the block's
                            # is not run: a false if's, a loop's end's
    field result 8          # the stack of the ways that ended (branches, breaks)
    field before 8          # a match's stack with its value
    field nlocals int       # the cells of the names before it
    field mark int          # an elif waits for its if; a match has a default
end

const BK_IF 1
const BK_WHILE 2
const BK_BEGIN 3
const BK_FOR 4          # upto and range too
const BK_LET 5          # with too, and arena-scope: its end changes nothing
const BK_MATCH 6
const BK_DEFER 7
const BK_TRY 8

#__ll_loop? [*, addr | len] -> [* | flag]
# Whether the word is a loop that runs its body once for each number or
# element.
word __ll_loop?
    "for upto range foreach foreachwith da_foreach strlist_foreach foreach_gen" 2swap _ls_word_in?
end

#__ll_st_copy [* | st] -> [* | st]
word __ll_st_copy dup 0 > if da_clone end end

#__ll_st_free [* | st] -> [*]
word __ll_st_free dup 0 > if strlist_free else drop end end

#__ll_name2 [*, a, an, b | bn] -> [*, addr | len]
# The two texts joined, a string of the analysis's (one for each text: the
# stacks are followed again and again, for each hover).
word __ll_name2
    str_cat
    let a n in
        ll_made_at @ a n smap_get rot drop if a n str_free n ret end drop
        ll_made @ a n strlist_push ll_made!
        ll_made_at @ a n a smap_set ll_made_at!
        a n
    end
end

#__ll_either [*, a, an, b | bn] -> [*, addr | len]
# A cell's name after two ways meet: a name both have, else a|b (any when
# that gets long).
word __ll_either
    let a an b bn in
        a an b bn streq if a an ret end
        "|" a an str_cat "|" __ll_cat_on
        "|" b bn str_cat "|" __ll_cat_on
        let wa wn va vn in
            wa wn va vn index_of 0 >= wa wn str_free va vn str_free if a an ret end
        end
        an bn + 24 > if "any" ret end
        a an "|" __ll_name2 b bn __ll_name2
    end
end

#__ll_same_depth? [*, a | b] -> [* | flag]
# Whether both stacks are known and as deep.
word __ll_same_depth?
    let a b in a 0 > b 0 > and if a strlist_len b strlist_len == else 0 end end
end

#__ll_st_join [*, a | b] -> [* | st]
# The stack where two ways meet, theirs taken: the one's when the other is
# not reached, 0 when their depths differ.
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
                a ta i 2 * da_set a tn i 2 * 1 + da_set
            end
        end
        b strlist_free
        a
    end
end

#__ll_walk_st! [*, st | w:StackWalk] -> [*]
# The stack is st now (what it was is taken or freed already).
word __ll_walk_st!
    let st w:StackWalk in
        # (a block's end may be another's once a word not known may have
        # opened one)
        st 0 == w.even@ not and if 1 w.lost! end
        w.lost@ if st __ll_st_free 0 w.st! ret end
        st w.st!
    end
end

#__ll_walk_leave [* | w:StackWalk] -> [* | st]
# The stack now, taken: the code after is not reached.
word __ll_walk_leave let w:StackWalk in w.st@ -1 w.st! end end

#__ll_walk_pop [*, w:StackWalk | n] -> [*]
# n items off the stack; not known when it has fewer.
word __ll_walk_pop
    let w:StackWalk n in
        w.st@ 0 > if
            w.st@ n __ll_pop not if w __ll_walk_leave __ll_st_free 0 w __ll_walk_st! end
        end
    end
end

#__ll_walk_push [*, w:StackWalk, item | item_len] -> [*]
word __ll_walk_push
    let w:StackWalk a n in
        w.st@ 0 > if w.st@ a n strlist_push w.st! end
    end
end

#__ll_walk_open [*, w:StackWalk, kind | saved] -> [* | b:StackBlock]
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

#__ll_walk_kind? [*, w:StackWalk | kind] -> [* | flag]
# Whether the innermost block is of that kind.
word __ll_walk_kind?
    let w:StackWalk kind in
        w.block@ dup if StackBlock.kind@ kind == end
    end
end

#__ll_walk_way [*, w:StackWalk | b:StackBlock] -> [*]
# A way through the block ends here (a branch's end, a break).
word __ll_walk_way
    let w:StackWalk b:StackBlock in
        b.result@ w __ll_walk_leave __ll_st_join b.result!
    end
end

#__ll_walk_scope [*, w:StackWalk | b:StackBlock] -> [*]
# The names opened in the block go.
word __ll_walk_scope
    let w:StackWalk b:StackBlock in w.locals@ b.nlocals@ da_truncate drop end
end

#__ll_walk_close [* | w:StackWalk] -> [*]
# An end or an again.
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

#__ll_walk_header [*, w:StackWalk, i | to] -> [* | next]
# The names after the let or with at token i, up to its in: taken off the
# stack, in scope.
word __ll_walk_header
    let w:StackWalk i to in
        w BK_LET -1 __ll_walk_open drop
        0 i 1 +
        let cells k in
            while k to < do
                w.file@ k __ll_tok_kind LK_COMMENT != if
                    w.file@ k __ll_tok_text
                    let ta tn in
                        ta tn "in" streq if break end
                        ta tn 58 _ls_cut
                        let na nn in
                            w.locals@ na nn strlist_push cells 1 + cells!
                            # (a str: two cells, its parts named too)
                            nn tn < if ta nn + 1 + tn nn - 1 - "str" streq else 0 end if
                                ta tn strlist_push na nn ".ptr" __ll_name2 strlist_push
                                na nn ".len" __ll_name2 strlist_push
                                cells 1 + cells!
                            end
                            w.locals!
                        end
                    end
                end
                k 1 + k!
            end
            w cells __ll_walk_pop
            k 1 +
        end
    end
end

#__ll_walk_loop [*, w:StackWalk, i | to] -> [* | next]
# The for, upto, range or foreach at token i: what it takes, the name it
# gives its index (`for NAME in`), and what each turn finds on top.
word __ll_walk_loop
    let w:StackWalk i to in
        w.file@ i __ll_tok_text
        let a n in
            # (foreach_gen's generator stays below the values)
            w a n "range" streq if 2 else a n "foreach_gen" streq not end __ll_walk_pop
            w BK_FOR w.st@ __ll_st_copy __ll_walk_open drop
            i 2 + to < if w.file@ i 2 + "in" _ls_tok_is? else 0 end
            a n "foreachwith" streq or i 1 + to < and
            let named in
                named if w.locals@ w.file@ i 1 + __ll_tok_text strlist_push w.locals! end
                a n "upto" streq a n "range" streq or named not and if w "i" __ll_walk_push end
                "foreach da_foreach foreach_gen" a n _ls_word_in? a n ".foreach" ends_with? or if w "x" __ll_walk_push end
                a n "strlist_foreach" streq if w "addr" __ll_walk_push w "len" __ll_walk_push end
                a n "foreachwith" streq if i 2 + ret end
                named if i 3 + else i 1 + end
            end
        end
    end
end

#_ll_clause_end [*, file, i | to] -> [* | j]
# The ] of the match clause whose [ is token i (`[...] =>` or `[...]
# when`), or -1: no clause.
word _ll_clause_end
    let f i to in
        f i __ll_tok_text "[" streq not if -1 ret end
        i 1 +
        while dup to < if dup f swap __ll_tok_text "]" streq not else 0 end do 1 + end
        dup 1 + to >= if drop -1 ret end
        f over 1 + "=>" _ls_tok_is? f 2 pick 1 + "when" _ls_tok_is? or not if drop -1 end
    end
end

#__ll_walk_match [*, w:StackWalk, i | to] -> [*]
# The match at token i: its value (two cells when its patterns are
# strings) taken by the first clause.
word __ll_walk_match
    let w:StackWalk i to in
        w.st@ __ll_st_copy
        i 2 + to < if w.file@ i 2 + __ll_tok_kind LK_STRING == else 0 end if 2 else 1 end
        let before n in
            w n __ll_walk_pop
            w BK_MATCH w __ll_walk_leave __ll_walk_open before StackBlock.before!
        end
    end
end

#__ll_walk_clause [*, w:StackWalk, i | j] -> [* | next]
# The match clause whose pattern is the tokens i to j: the clause before it
# ends, a case's fields are named, and its guard or its body begins.
word __ll_walk_clause
    let w:StackWalk i j in
        w.block@
        let b:StackBlock in
            w b __ll_walk_way w b __ll_walk_scope
            w.file@ i 1 + __ll_tok_text "_" streq if 1 b.mark! end
            # ([Shape.rect w h]: words alone, the first with a dot)
            1 j i - 1 - for k in w.file@ i 1 + k + __ll_tok_text __ll_ident? if else k if drop 0 end end end
            w.file@ i 1 + __ll_tok_text 46 index_of_byte 0 > and if
                j i - 2 - 0 max for k in
                    w.locals@ w.file@ i 2 + k + __ll_tok_text strlist_push w.locals!
                end
            end
            w.file@ j 1 + "when" _ls_tok_is? if b.before@ else b.saved@ end __ll_st_copy w __ll_walk_st!
        end
        j 2 +
    end
end

#__ll_walk_block [*, w:StackWalk, i | to] -> [* | next]
# Token i when it opens, divides or ends a block, or leaves one: the token
# to go on at, 0 when it is none of these.
word __ll_walk_block
    let w:StackWalk i to in
        w.file@ i __ll_tok_text w.block@
        let a n b:StackBlock in
            a n "[" streq w BK_MATCH __ll_walk_kind? and if
                w.file@ i to _ll_clause_end
                dup 0 < if drop i 1 + else w i rot __ll_walk_clause end ret
            end
            w.file@ i __ll_tok_kind LK_WORD != if 0 ret end
            a n "let" streq a n "with" streq or if w i to __ll_walk_header ret end
            i 1 +
            a n "if" streq if
                w 1 __ll_walk_pop
                # (an elif's: the chain goes on)
                w BK_IF __ll_walk_kind? if b.mark@ else 0 end if
                    0 b.mark! w.st@ __ll_st_copy b.saved!
                else
                    w BK_IF w.st@ __ll_st_copy __ll_walk_open drop
                end
                ret
            end
            a n "else" streq a n "elif" streq or if
                w BK_IF __ll_walk_kind? if
                    w b __ll_walk_way
                    b.saved@ -1 b.saved! w __ll_walk_st!
                    a n "elif" streq b.mark!
                end
                ret
            end
            a n "end" streq a n "again" streq or if w __ll_walk_close ret end
            a n "while" streq if w BK_WHILE -1 __ll_walk_open drop ret end
            a n "do" streq if
                w 1 __ll_walk_pop
                w BK_WHILE __ll_walk_kind? if b.saved@ __ll_st_free w.st@ __ll_st_copy b.saved! end
                ret
            end
            a n "begin" streq if w BK_BEGIN -1 __ll_walk_open drop ret end
            a n __ll_loop? if drop w i to __ll_walk_loop ret end
            a n "match" streq if w i to __ll_walk_match ret end
            a n "=>" streq w BK_MATCH __ll_walk_kind? and if
                # (after a guard)
                w __ll_walk_leave __ll_st_free b.saved@ __ll_st_copy w __ll_walk_st! ret
            end
            a n "defer" streq if
                # (its body takes nothing and leaves nothing)
                w BK_DEFER w __ll_walk_leave __ll_walk_open drop strlist_new w __ll_walk_st! ret
            end
            a n "task-group-ms" streq if w 1 __ll_walk_pop end
            "arena-scope task-group task-group-ms" a n _ls_word_in? if w BK_LET -1 __ll_walk_open drop ret end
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
            a n "continue" streq a n "ret" streq or if w __ll_walk_leave __ll_st_free ret end
            # (their value stays; the text after ?fail is the message)
            a n "?ret" streq if ret end
            a n "?fail" streq if 1 + ret end
            a n "loop-index" streq if w 1 __ll_walk_pop w "index" __ll_walk_push ret end
            drop 0
        end
    end
end

#__ll_walk_shown? [*, file | i] -> [* | flag]
# Whether `l2 stack` has a line for the word of a block: one that changes
# the stack where it stands.
word __ll_walk_shown?
    __ll_tok_text 2dup __ll_loop? -rot "if do loop-index" 2swap _ls_word_in? or
end

#_ll_leaves? [*, file | i] -> [* | flag]
# Whether token i calls a word that does not come back: exit, or a word
# marked noreturn.
word _ll_leaves?
    let f i in
        f i __ll_tok_kind LK_WORD != if 0 ret end
        f i __ll_tok_text 2dup "exit" streq if 2drop 1 ret end
        ll_find
        let d in
            d 0 < if 0 ret end
            d 2 ll_def LD_WORD != if 0 ret end
            d 3 ll_def d ll_body nip 1 + "noreturn" _ls_tok_is?
        end
    end
end

#__ll_ends_even? [*, file, from | to] -> [* | flag]
# Whether the blocks known here account for each end and again of the
# body: a word of a module may open a block of its own.
word __ll_ends_even?
    let f from to in
        # (per open block: whether an elif waits for its if)
        16 da_new 0
        let open even in
            to from - 0 max for k in
                f from k + __ll_tok_kind LK_WORD == if
                    f from k + __ll_tok_text
                    let a n in
                        a n "if" streq if
                            open da_len if open da_last else 0 end if open 0 open da_len 1 - da_set
                            else open 0 da_push open! end
                        elif a n "elif" streq if
                            open da_len if open 1 open da_len 1 - da_set end
                        elif "let with while begin match defer arena-scope task-group task-group-ms try" a n _ls_word_in? a n __ll_loop? or if
                            open 0 da_push open!
                        elif a n "end" streq a n "again" streq or if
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

#ll_stack_rows [* | def] -> [* | rows]
# The rows of a word's body: each a token index and the stack after it (a
# string list of its items, bottom first; 0 when a word of unknown effect
# ran), 2 cells, for the tokens that change it.  A branch starts from the
# stack its if had, a loop leaves the one it was entered with, and code
# after a ret or a break has no rows.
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
                w.file@ k __ll_tok_kind
                let kind in
                    w.st@ -1 != w.file@ k __ll_walk_shown? and
                    w k to __ll_walk_block
                    let show next in
                        next 0 == if
                            k 1 + next!
                            kind LK_COMMENT == kind LK_PUNCT == or kind LK_ASM == or kind LK_QUOTE == or w.st@ -1 == or not show!
                            show w.st@ 0 > and if
                                w.file@ k kind w.file@ k __ll_tok_text w.st@ w.locals@ __ll_step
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

#ll_rows_free [* | rows] -> [*]
# Frees ll_stack_rows's rows.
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

#__ll_local_kind [*, file, i, name | name_len] -> [*, kind | kind_len]
# The kind of the let name (NAME:KIND in a let block's header before token
# i, in the same definition; "" for none).
word __ll_local_kind
    let f i a n in
        i 1 -
        while dup 0 >= do
            f over __ll_tok_kind LK_WORD == if
                f over __ll_tok_text
                let ta tn in
                    ta tn "word" streq if drop "" ret end
                    tn n 1 + > if ta n a n streq ta n + c@ ':' == and else 0 end if
                        drop ta n + 1 + tn n - 1 - ret
                    end
                end
            end
            1 -
        end
        drop ""
    end
end

#ll_field_def [*, file | i] -> [* | def]
# The struct's word a field of a let name stands for (p.x@ on `let p:Point`:
# Point.x@), or -1.
word ll_field_def
    let f i in
        f i __ll_tok_text
        let a n in
            a n 46 _ls_cut nip
            let d in
                d 0 <= d n >= or if -1 ret end
                f i a d __ll_local_kind
                let ka kn in
                    kn 0 == if -1 ret end
                    ka kn a d + n d - str_cat
                    2dup ll_find rot rot str_free
                end
            end
        end
    end
end

#__ll_str_local? [*, locals, addr | len] -> [* | flag]
# Whether the local of that name is a let block's str (NAME:str among
# the locals).
word __ll_str_local?
    let sl a n in
        0
        sl strlist_len upto
            sl swap strlist_get
            let ea en in
                en n 4 + == if ea n a n streq ea n + 4 ":str" streq and else 0 end if drop 1 end
            end
        end
    end
end

#__ll_global_set? [*, addr | len] -> [* | flag]
# Whether the text is NAME! or NAME+! of a global.
word __ll_global_set?
    let a n in
        n 2 < if 0 ret end
        a n + 1 - c@ '!' != if 0 ret end
        a n 1 - ll_find dup 0 < if drop a n 2 - ll_find end
        dup 0 < if drop 0 else 2 ll_def LD_GLOBAL == end
    end
end

#__ll_step [*, file, i, kind, text, text_len, stack | locals] -> [* | stack]
# The stack after token i (0: not known from here on).
word __ll_step
    with f i kind ta tn st locals in
        kind @ LK_STRING == if st @ "addr" strlist_push "len" strlist_push ret end
        kind @ LK_CHAR == if st @ ta @ tn @ strlist_push ret end
        ta @ tn @ _ll_number? if st @ ta @ tn @ strlist_push ret end
        locals @ ta @ tn @ strlist_has? if
            # (a str local: its two cells)
            locals @ ta @ tn @ __ll_str_local? if
                st @ ta @ tn @ ".ptr" __ll_name2 strlist_push ta @ tn @ ".len" __ll_name2 strlist_push ret
            end
            st @ ta @ tn @ strlist_push ret
        end
        # (NAME! sets a let local: its cells taken)
        tn @ 1 > if ta @ tn @ + 1 - c@ 33 == else 0 end if
            locals @ ta @ tn @ 1 - strlist_has? if
                st @ locals @ ta @ tn @ 1 - __ll_str_local? if 2 else 1 end __ll_pop not if 0 ret end
                st @ ret
            end
        end
        tn @ 1 > ta @ c@ 38 == and if st @ ta @ tn @ strlist_push ret end
        ta @ tn @ ll_find
        dup 0 < if drop f @ i @ ll_field_def 1 else 0 end
        let d local in
            d 0 < if
                # (a global's setters)
                ta @ tn @ __ll_global_set? if st @ 1 __ll_pop if st @ else 0 end else 0 end ret
            end
            d 2 ll_def dup LD_CONST == swap LD_GLOBAL == or if st @ ta @ tn @ strlist_push ret end
            d ll_effect d ll_def_name _ll_items
            let ins outs ok in
                ok not if 0 ret end
                # (p.x@: the struct's address is p's)
                st @ ins strlist_len local - 0 max __ll_pop
                ins strlist_free
                not if outs strlist_free 0 ret end
                0
                while dup outs strlist_len < do
                    st @ outs 2 pick strlist_get strlist_push st swap !
                    1 +
                end
                drop
                outs strlist_free
                st @
            end
        end
    end
end

#ll_stack_text [* | stack] -> [*, addr | len]
# "[a b c]", "[?]" for 0 (a new string).
word ll_stack_text
    dup 0 == if drop "[?]" str_copy ret end
    64 strbuf_new "[" strbuf_append
    let st sb in
        0
        while dup st strlist_len < do
            dup if sb " " strbuf_append drop end
            sb st 2 pick strlist_get strbuf_append drop
            1 +
        end
        drop
        sb "]" strbuf_append strbuf_detach
    end
end

#ll_print_stack [*, path, path_len, name | name_len] -> [* | status]
# `l2 stack FILE WORD`: the word's effect, then each token of its body
# that changes the stack, with its place and the stack after it.
word ll_print_stack
    let pa pn na nn in
        pa pn realpath 0 != if
            2drop "l2 stack: no file " pa pn str_cat puts 1 ret
        end
        let ra rn in
            ra rn file_read not if 2drop "l2 stack: cannot read " pa pn str_cat puts 1 ret end
            ra rn 2swap ll_analyse
        end
        na nn ll_find
        let d in
            d 0 < if "l2 stack: no word '" na nn str_cat "' in " str_cat pa pn str_cat puts 1 ret end
            d 2 ll_def LD_WORD == if d ll_stack_rows else 2 da_new end d 3 ll_def
            let rows f in
                4 0
                while dup rows da_len < do
                    f rows 2 pick da_get __ll_tok_text lsp_utf16_len rot max swap
                    2 +
                end
                drop
                let width in
                    na nn " " str_cat d ll_effect str_cat puts
                    0
                    while dup rows da_len < do
                        rows over da_get rows 2 pick 1 + da_get
                        let k st in
                            f _ll_ftoks k 2 ll_tok 1 + int>str ":" str_cat
                            f _ll_ftoks k 3 ll_tok 1 + int>str str_cat
                            let wa wn in
                                "  " 7 wn - 0 max for " " str_cat end wa wn str_cat "  " str_cat
                                f k __ll_tok_text
                                let ta tn in
                                    ta tn str_cat width ta tn lsp_utf16_len - 0 max for " " str_cat end
                                end
                                "  " str_cat st ll_stack_text str_cat puts
                            end
                        end
                        2 +
                    end
                    drop
                end
            end
        end
        0
    end
end

# ---------------------------------------------------------------------------
#  A part of a word as a word of its own: l2extract.sl
# ---------------------------------------------------------------------------

import ./l2extract.sl
import ./l2repeat.sl

# ---------------------------------------------------------------------------
#  The server
# ---------------------------------------------------------------------------

global ls_compiler      # the compiler the diagnostics come from (a path)
global ls_lints         # what is asked of it besides (-W NAME: a string list), 0: nothing
global ls_compiler_n
global ls_root          # the workspace's directory (from initialize), or 0
global ls_root_n
global ls_cur_uri       # the document the analysis is of (a string), and its version
global ls_cur_uri_n
global ls_cur_ver
global ls_dirty         # the documents whose diagnostics are to be published (a string list)
global ls_diags         # uri -> the last diagnostics' records (a JSON array, the fixes in them)
global ls_seq           # the temporary copies' count
global ls_models        # uri -> what compile-time code made in the document's program, as its last
                        # good compile told it (a JSON array of --emit-model's definitions)
global ls_text          # the text analysed last (a string; 0: none)
global ls_text_n
global ls_disabled      # the client shows code actions that cannot be done
global ls_made_from     # the analysis's definitions from this one on are those (see __ls_add_made)
global ls_makers        # and what made each (a string list)
global ls_made_docs     # the documentation compile-time code gave each (a string list, "": none)
global ls_written       # where each is written, as a template's word: file, place (file -1: nowhere else)

#__ls_keyword_list [*] -> [*, addr | len]
# The keywords, a space between.
word __ls_keyword_list
    "word end inline :asm macro const embed kind as extern callback import cimport priority compile-time immediate compile-only noinline noreturn returns-twice must-use pure wrapping takes-format runtime runtime-only preserve struct cstruct cunion cfield field if else elif for while do begin again break continue match when with let defer arena-scope task-group task-group-ms in ret exit static-assert global sized_global"
end

#__ls_keywords [*] -> [* | sl]
# The keywords (a new string list).
word __ls_keywords __ls_keyword_list split_ws end

# What a word is to the compiler, asked of every word of a file: bits, by
# the word (a smap, made when first asked).
const LW_KEYWORD 1      # a keyword (__ls_keyword_list)
const LW_OPENER 2       # opens a block that an end closes (if aside)
const LW_NAMES 4        # the word after it is the name it defines, no local
global __ls_words

#__ls_words_add [*, list, list_len | bit] -> [*]
# Adds the bit to what each of the words is.
word __ls_words_add
    let bit in
        split_ws
        let sl in
            sl strlist_len upto
                sl swap strlist_get
                let a n in
                    __ls_words @ a n smap_get if swap drop else 2drop 0 end
                    bit bor
                    let v in __ls_words @ a n v smap_set __ls_words! end
                end
            end
            sl strlist_free
        end
    end
end

#__ls_word_bits [*, addr | len] -> [* | bits]
word __ls_word_bits
    __ls_words @ 0 == if
        256 smap_new __ls_words!
        __ls_keyword_list LW_KEYWORD __ls_words_add
        "word while for upto range with let match struct cstruct cunion begin private" LW_OPENER __ls_words_add
        "const global sized_global field cfield extern callback import embed" LW_NAMES __ls_words_add
    end
    __ls_words @ -rot smap_get if nip else 2drop 0 end
end

#__ls_keyword? [*, addr | len] -> [* | flag]
word __ls_keyword? __ls_word_bits LW_KEYWORD band 0 != end

#__ls_path [*, uri | uri_len] -> [*, addr | len]
# The document's path (a new string).
word __ls_path lsp_uri_to_path end

#__ls_side [*, sb, cells | first] -> [* | sb]
# A side of an effect of so many cells, named from the letter first on:
# "[*]", "[* | a]", "[*, a | b]".
word __ls_side
    with sb n c in
        sb @ "[*" strbuf_append drop
        n @ for i in
            sb @ i 1 + n @ == if " | " else ", " end strbuf_append c @ i + strbuf_append_char drop
        end
        sb @ "]" strbuf_append
    end
end

#__ls_made_effect [* | def] -> [*, addr | len]
# The effect of a definition of the compiler's model: its comment's, else
# one of the cells it takes and leaves ("": not known); a new string.
word __ls_made_effect
    let d in
        d "effect" json_get json_str dup if str_copy ret end 2drop
        d "in" json_get d "out" json_get
        let ni no in
            ni json_type JSON_INT == no json_type JSON_INT == and not if "" str_copy ret end
            64 strbuf_new ni json_int 'a' __ls_side " -> " strbuf_append
            no json_int no json_int 3 <= if 'x' else 'p' end __ls_side strbuf_detach
        end
    end
end

#__ls_file_index [*, path | path_len] -> [* | f]
# The analysis's file of the path, or -1.
word __ls_file_index
    let pa pn in
        ll_paths @ strlist_len upto
            dup ll_paths @ swap strlist_get pa pn streq if ret end
            drop
        end
        -1
    end
end

#_ls_line_start [*, file | line] -> [* | offset]
# Where the line (from 0) of a file of the analysis starts, as
# lsp_offset gives it: from the last token on it or before it.
word _ls_line_start
    let f line in
        f _ll_ftoks f __ll_ftext
        let toks ta tn in
            0 toks ll_ntoks
            let lo hi in
                while lo hi < do
                    lo hi + 2 /
                    let mid in toks mid 2 ll_tok line > if mid hi! else mid 1 + lo! end end
                end
                lo 0 == if ta tn line 0 lsp_offset ret end
                lo 1 -
                let i in
                    toks i 0 ll_tok toks i 3 ll_tok -
                    let at in ta at + tn at - line toks i 2 ll_tok - 0 lsp_offset at + end
                end
            end
        end
    end
end

#__ls_model_place [* | place] -> [*, file | at]
# A {file line column} of the model in the analysis: the file (-1: not one of
# its) and the offset.
word __ls_model_place
    let by in
        by if by "file" json_get json_str __ls_file_index else -1 end
        let f in
            f 0 < if -1 0 ret end
            f f __ll_ftext f by "line" json_get json_int 1 - 0 max _ls_line_start
            by "column" json_get json_int 1 - 0 max __ls_chars
        end
    end
end

#__ls_written_at [* | def] -> [*, file | at]
# Where the definition is written: a template's word for one a make made, else
# its own place.
word __ls_written_at
    let d in
        d ls_made_from @ >= if
            ls_written @ d ls_made_from @ - 2 * da_get
            let f in f 0 >= if f ls_written @ d ls_made_from @ - 2 * 1 + da_get ret end end
        end
        d 3 ll_def d 4 ll_def
    end
end

#__ls_add_made [*, uri | uri_len] -> [*]
# The definitions compile-time code made, by the last good compile of the
# document, added to its analysis (those it has not found itself): each at
# the word that made it.
word __ls_add_made
    ll_ndefs ls_made_from!
    ls_makers @ if
        ls_makers @ strlist_len upto ls_makers @ swap strlist_get str_free end
        ls_makers @ strlist_free
        ls_made_docs @ strlist_len upto ls_made_docs @ swap strlist_get str_free end
        ls_made_docs @ strlist_free ls_written @ da_free
    end
    strlist_new ls_makers! strlist_new ls_made_docs! 16 da_new ls_written!
    ls_models @ -rot smap_get rot drop not if drop ret end
    let model in
        model json_len upto
            model swap json_at
            let d in
                d "name" json_get json_str d "made_by" json_get
                let na nn by in
                    na nn ll_find 0 < if by "file" json_get json_str __ls_file_index else -1 end
                    let f in
                        f 0 >= if
                            by __ls_model_place nip
                            let at in
                                f at ll_tok_index 0 >= if
                                    d __ls_made_effect
                                    let ea en in
                                        na nn str_copy d "kind" json_get json_str "macro" streq if LD_MACRO else LD_FIELD end
                                        f at at ea en __ll_add_def
                                        ea en str_free
                                    end
                                    ls_makers @ by "name" json_get json_str str_copy strlist_push ls_makers!
                                    ls_made_docs @ d "doc" json_get json_str str_copy strlist_push ls_made_docs!
                                    d "written" json_get __ls_model_place
                                    let wf wat in ls_written @ wf da_push wat da_push ls_written! end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#__ls_set_model [*, uri, uri_len, text | text_len] -> [*]
# What --emit-model wrote of the document's program (freed; empty: the
# compile failed, the last model stays): its made definitions kept, and
# the analysis made again when they are others.
word __ls_set_model
    let ua un ta tn in
        tn 0 == if ta tn str_free ret end
        ta tn lines json_new_array
        with sl arr in
            sl @ strlist_len upto
                sl @ swap strlist_get trim
                let la ln in
                    la ln "\"made_by\":{" contains? if
                        # (a definition a line, a comma after it)
                        la la ln + 1 - c@ ',' == if ln 1 - else ln end json_parse
                        dup if arr @ swap json_push arr swap ! else drop end
                    end
                end
            end
            sl @ strlist_free ta tn str_free
            ls_models @ ua un smap_get rot drop if json_free else drop end
            ls_models @ ua un arr @ smap_set ls_models!
        end
        ls_cur_uri @ if ls_cur_uri @ ls_cur_uri_n @ ua un streq if ls_cur_uri @ ls_cur_uri_n @ str_free 0 ls_cur_uri! end end
    end
end

#__ls_analyse [*, uri | uri_len] -> [* | ok]
# The analysis of the open document (made again when it changed).
word __ls_analyse
    let ua un in
        ls_cur_uri @ if
            ls_cur_uri @ ls_cur_uri_n @ ua un streq ls_cur_ver @ ua un lsp_doc_version == and if 1 ret end
        end
        ua un lsp_doc not if 2drop 0 ret end
        let ta tn in
            # (the text's copy: the document's own goes with its next change, and
            # the analysis after that starts from this one's)
            ua un __ls_path ta tn str_copy
            let pa pn ca cn in
                ls_text @ if ls_made_from @ ll_drop_defs pa pn ca cn ll_reanalyse ls_text @ ls_text_n @ str_free
                else pa pn ca cn ll_analyse end
                ca ls_text! cn ls_text_n!
                pa pn str_free
            end
            ua un __ls_add_made
            ls_cur_uri @ if ls_cur_uri @ ls_cur_uri_n @ str_free end
            ua un str_copy ls_cur_uri_n! ls_cur_uri!
            ls_cur_ver ua un lsp_doc_version !
        end
        1
    end
end

#_ls_place [*, text, text_len, toks, i | offset] -> [*, line | character]
# A byte offset of the text as LSP's position, as lsp_position gives it, from
# the line of its token i, which starts at the offset or before it.
word _ls_place
    let ta tn toks i off in
        toks i 0 ll_tok toks i 3 ll_tok -
        let at in
            ta at + tn at - off at - lsp_position swap toks i 2 ll_tok + swap
        end
    end
end

#__ls_pos16 [*, file | offset] -> [*, line | character]
# A byte offset of a file of the analysis as LSP's position.
word __ls_pos16
    let f off in
        f off ll_tok_index
        let i in
            i 0 < if f __ll_ftext off lsp_position ret end
            f __ll_ftext f _ll_ftoks i off _ls_place
        end
    end
end

#__ls_tok_range [*, file | i] -> [* | range]
# Token i's range (LSP's units).
word __ls_tok_range
    let f i in
        f f _ll_ftoks i 0 ll_tok __ls_pos16 f f _ll_ftoks i 1 ll_tok __ls_pos16 lsp_range
    end
end

#__ls_tok_at [*, uri, uri_len, line | character] -> [* | i]
# The document's token at the position (the one the position is in or at
# the end of), or -1.  The analysis is the document's.
word __ls_tok_at
    let ua un l c in
        ll_doc_text @ ll_doc_n @ l c lsp_offset
        let off in
            0 off ll_tok_index
            let i in
                i 0 < if -1 ret end
                0 _ll_ftoks i 1 ll_tok off < if -1 ret end
                0 i __ll_tok_kind dup LK_WORD == swap LK_PUNCT == not and not if -1 ret end
                i
            end
        end
    end
end

#__ls_lookup [* | i] -> [* | def]
# The definition token i of the document names (&NAME too, and p.x@ on a let
# name p with a struct's kind), or -1.
word __ls_lookup
    dup 0 swap __ll_tok_text
    over c@ 38 == over 1 > and if 1 - swap 1 + swap end
    ll_find
    dup 0 < if drop 0 swap ll_field_def else nip end
end

#__ls_uri_of [* | file] -> [*, addr | len]
# A file of the analysis as a URI (the document's own for file 0; a new
# string).
word __ls_uri_of
    dup 0 == if drop ls_cur_uri @ ls_cur_uri_n @ str_copy ret end
    ll_paths @ swap strlist_get lsp_path_to_uri
end

#__ls_def_location [* | def] -> [* | location]
# Where the definition is: its name token.
word __ls_def_location
    __ls_written_at
    let f at in
        f __ls_uri_of
        let ua un in
            ua un f f at ll_tok_index __ls_tok_range
            lsp_location
            ua un str_free
        end
    end
end

#__ls_toplevel_before [* | i] -> [* | offset]
# Where the last definition (or directive) that starts at or before the
# document's token i starts (0: none does).
word __ls_toplevel_before
    let i in
        while i 0 >= do
            0 i _ll_toplevel? if 0 _ll_ftoks i 0 ll_tok ret end
            i 1 - i!
        end
        0
    end
end

#_ls_stack_at [* | i] -> [*, addr, len | found]
# The stack after the document's token i, when it is in a word's body: its
# text (a new string).
word _ls_stack_at
    dup __ls_toplevel_before 0 _ll_ftoks 2 pick 0 ll_tok
    let i top at in
        ll_ndefs upto
            let d in
                # (a word named before the last definition's start ends before it)
                d 3 ll_def 0 == if d 2 ll_def LD_WORD == d 4 ll_def top >= and d 4 ll_def at < and else 0 end if
                    d ll_body
                    let from to in
                        i from >= i to < and if
                            d ll_stack_rows
                            let rows in
                                rows da_len 2 / upto
                                    2 *
                                    let r in
                                        rows r da_get i == if
                                            rows r 1 + da_get ll_stack_text rows ll_rows_free 1 ret
                                        end
                                    end
                                end
                                rows ll_rows_free
                            end
                        end
                    end
                end
            end
        end
        0 0 0
    end
end

#__ls_pop [* | sl] -> [*]
# Drops the last string of the list, when there is one.
word __ls_pop
    dup strlist_len 0 > if dup dup strlist_len 1 - 2 * da_truncate drop end
    drop
end

#__ls_loop_name [*, k | off] -> [*, addr | len]
# The name of the loop the `for`, `upto` or `range` token k of the open
# document starts (`N for NAME in`) when the loop's `in` ends by the
# offset, else "".
word __ls_loop_name
    let k off in
        0 k __ll_next
        let k1 in
            0 _ll_ftoks ll_ntoks
            let n in
                k1 n >= if "" ret end
                0 k1 __ll_next
                let k2 in
                    k2 n >= if "" ret end
                    0 k1 __ll_tok_kind LK_WORD ==
                    0 k2 __ll_tok_text "in" streq and
                    0 _ll_ftoks k2 1 ll_tok off <= and
                    0 k1 __ll_tok_text __ls_keyword? not and if
                        0 k1 __ll_tok_text
                    else
                        ""
                    end
                end
            end
        end
    end
end

#__ls_scope_from [* | offset] -> [* | i]
# The open document's token from which the blocks open at the offset are
# counted: the last `word` before it (the blocks start anew there), or 0.
word __ls_scope_from
    let off in
        0 off 1 - ll_tok_index
        while dup 0 > if 0 over "word" _ls_tok_is? not else 0 end do 1 - end
        0 max
    end
end

#__ls_loop_names [* | offset] -> [* | names]
# The names of the loops (`N for NAME in`, `N upto NAME in`, `A B range
# NAME in`) whose bodies the offset of the open document is in, as a new
# string list (pointing into the document's text).
word __ls_loop_names
    let off in
        strlist_new off __ls_scope_from 0 0
        with stk k pend done in
            0 _ll_ftoks ll_ntoks
            let n in
                while k @ n < done @ not and do
                    0 _ll_ftoks k @ 0 ll_tok off >= if
                        1 done swap !
                    else
                        0 k @ __ll_tok_kind LK_WORD == if
                            0 k @ __ll_tok_text
                            let a n2 in
                                a n2 "end" streq a n2 "again" streq or if stk @ __ls_pop end
                                a n2 "word" streq if stk @ 0 da_truncate drop stk @ "" strlist_push stk swap ! end
                                a n2 "elif" streq if pend @ 1 + pend swap ! end
                                a n2 "if" streq if
                                    pend @ 0 > if pend @ 1 - pend swap ! else stk @ "" strlist_push stk swap ! end
                                end
                                a n2 "while" streq a n2 "begin" streq or
                                a n2 "match" streq or a n2 "with" streq or if stk @ "" strlist_push stk swap ! end
                                a n2 "for" streq a n2 "upto" streq or a n2 "range" streq or if
                                    stk @ k @ off __ls_loop_name strlist_push stk swap !
                                end
                            end
                        end
                        k @ 1 + k swap !
                    end
                end
            end
            strlist_new
            with out in
                stk @ strlist_len for
                    stk @ stk @ strlist_len r@ - strlist_get
                    dup if out @ -rot strlist_push out swap ! else 2drop end
                end
                stk @ strlist_free
                out @
            end
        end
    end
end

#__ls_loop_decl? [* | i] -> [* | flag]
# Whether token i of the open document is the name a loop declares (`for
# NAME in`).
word __ls_loop_decl?
    let i in
        i 1 < if 0 ret end
        0 i __ll_tok_kind LK_WORD != if 0 ret end
        0 i 1 - __ll_tok_text
        let a n in
            a n "for" streq a n "upto" streq or a n "range" streq or not if 0 ret end
            i 1 + 0 _ll_ftoks ll_ntoks >= if 0 ret end
            0 i 1 + __ll_tok_text "in" streq
        end
    end
end

#__ls_loop_local? [* | i] -> [* | flag]
# Whether token i of the open document is a loop name inside the loop's
# body, or where it is declared.
word __ls_loop_local?
    let i in
        0 i __ll_tok_kind LK_WORD != if 0 ret end
        i __ls_loop_decl? if 1 ret end
        0 _ll_ftoks i 0 ll_tok __ls_loop_names
        let names in
            names 0 i __ll_tok_text strlist_has?
            names strlist_free
        end
    end
end

#__ls_frame_add [*, names, kind, addr | len] -> [* | names]
# A with's or let's name (NAME or NAME:KIND; kind 0 with, 1 let) added
# to the names as four entries: the name, a suffix (a str's parts: .ptr,
# .len), what it is and its kind (each in the document's text or a
# literal: nothing to free); a str's two parts too.
word __ls_frame_add
    let sl k a n in
        a n 58 _ls_cut
        let na nn in
            nn n < if a nn + 1 + n nn - 1 - else "" end
            let ka kn in
                sl na nn strlist_push "" strlist_push
                k if "let local (its value)" else "with local (its cell's address: NAME @ reads it)" end
                strlist_push ka kn strlist_push
                k ka kn "str" streq and if
                    na nn strlist_push ".ptr" strlist_push "the pointer of the str local" strlist_push "" strlist_push
                    na nn strlist_push ".len" strlist_push "the length of the str local" strlist_push "" strlist_push
                end
            end
        end
    end
end

#__ls_frame_label [*, names | j] -> [*, addr | len]
# Local j's name (its suffix added), a new string.
word __ls_frame_label
    let sl j in sl j 4 * strlist_get sl j 4 * 1 + strlist_get str_cat end
end

#__ls_frame_text [*, names | j] -> [*, addr | len]
# What local j is, with its kind, a new string.
word __ls_frame_text
    let sl j in
        sl j 4 * 2 + strlist_get sl j 4 * 3 + strlist_get
        let da dn ka kn in
            kn if da dn ", kind " str_cat let xa xn in xa xn ka kn str_cat xa xn str_free end else da dn str_copy end
        end
    end
end

#__ls_frame_names [* | offset] -> [* | names]
# The names of the with and let blocks open at the offset of the open
# document (their `in` before it), four entries each (see
# __ls_frame_add), as a new string list.
word __ls_frame_names
    let off in
        16 da_new off __ls_scope_from 0 0
        with stk k pend done in
            0 _ll_ftoks ll_ntoks
            let n in
                while k @ n < done @ not and do
                    0 _ll_ftoks k @ 0 ll_tok off >= if
                        1 done swap !
                    else
                        0 k @ __ll_tok_kind LK_WORD == if
                            0 k @ __ll_tok_text
                            let a n2 in
                                a n2 "end" streq a n2 "again" streq or if stk @ da_len if stk @ da_pop 2drop end end
                                a n2 "word" streq if stk @ 0 da_truncate drop stk @ -1 da_push stk swap ! end
                                a n2 "elif" streq if pend @ 1 + pend swap ! end
                                a n2 "if" streq if
                                    pend @ 0 > if pend @ 1 - pend swap ! else stk @ -1 da_push stk swap ! end
                                end
                                a n2 "while" streq a n2 "begin" streq or a n2 "match" streq or
                                a n2 "for" streq or a n2 "upto" streq or a n2 "range" streq or
                                a n2 "defer" streq or a n2 "arena-scope" streq or
                                a n2 "task-group" streq or a n2 "task-group-ms" streq or
                                if stk @ -1 da_push stk swap ! end
                                a n2 "with" streq a n2 "let" streq or if stk @ k @ da_push stk swap ! end
                            end
                        end
                        k @ 1 + k swap !
                    end
                end
            end
            strlist_new 0 _ll_ftoks ll_ntoks
            with out nt in
                stk @ da_len upto
                    stk @ swap da_get
                    let b in
                        b 0 >= if
                            # (its names, seen from its in on)
                            b 1 +
                            with j in
                                while j @ nt @ < if 0 j @ __ll_tok_text "in" streq not else 0 end do
                                    j j @ 1 + !
                                end
                                j @ nt @ < if 0 _ll_ftoks j @ 0 ll_tok off < else 0 end if
                                    0 b __ll_tok_text "let" streq
                                    b 1 +
                                    with lk m in
                                        while m @ j @ < do
                                            out @ lk @ 0 m @ __ll_tok_text __ls_frame_add out swap !
                                            m m @ 1 + !
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                stk @ da_free
                out @
            end
        end
    end
end

#__ls_frame_detail [* | i] -> [*, addr | len, found]
# What the with or let local token i of the open document names is
# (NAME, or NAME! setting a let local), a new string; found 0 when it
# names none.
word __ls_frame_detail
    let i in
        0 i __ll_tok_kind LK_WORD != if 0 0 0 ret end
        0 _ll_ftoks i 0 ll_tok __ls_frame_names
        0 i __ll_tok_text
        let names a n in
            0 0 0
            names strlist_len 4 / upto
                let j in
                    names j __ls_frame_label
                    let na nn in
                        na nn a n streq
                        n nn 1 + == if a n 1 - na nn streq a n + 1 - c@ 33 == and else 0 end
                        let same st in
                            same st or if
                                rot rot 2dup or if str_free else 2drop end drop
                                names j __ls_frame_text
                                st if "sets " 2swap 2dup >r >r str_cat r> r> str_free end 1
                            end
                        end
                        na nn str_free
                    end
                end
            end
            names strlist_free
        end
    end
end

#__ls_md_hover [*, sb | i] -> [* | result]
# A hover with the buffer's Markdown (freed) over token i.
word __ls_md_hover
    let sb i in
        json_new_object
        json_new_object "kind" "markdown" json_new_str json_set "value" sb strbuf_str json_new_str json_set
        sb strbuf_free
        let r c in
            r "contents" c json_set "range" 0 i __ls_tok_range json_set
        end
    end
end

#ls_hover [* | params] -> [* | result]
word ls_hover
    let p in
        p lsp_param_uri 2dup __ls_analyse not if 2drop 0 ret end
        p lsp_param_pos __ls_tok_at
        let i in
            i 0 < if 0 ret end
            i __ls_loop_local? if
                256 strbuf_new "`" strbuf_append 0 i __ll_tok_text strbuf_append
                "`: loop index (of `for`, `upto` or `range`)" strbuf_append i __ls_md_hover ret
            end
            i __ls_frame_detail if
                let da dn in
                    256 strbuf_new "`" strbuf_append 0 i __ll_tok_text strbuf_append "`: " strbuf_append
                    da dn strbuf_append
                    da dn str_free
                    i __ls_md_hover ret
                end
            else
                2drop
            end
            1024 strbuf_new
            let sb in
                i __ls_lookup
                let d in
                    d 0 >= if
                        d 2 ll_def LD_ENUM == if
                            sb "```l2\n" strbuf_append d __ll_form_text strbuf_append "\n```" strbuf_append drop
                        else
                            sb "```l2\n" strbuf_append d ll_def_name strbuf_append " " strbuf_append
                            d ll_hover_effect let ea en in ea en strbuf_append ea en str_free end
                            "\n```" strbuf_append drop
                        end
                        d 2 ll_def LD_MEMBER == if
                            d __ll_member_value if sb "\n\n= " strbuf_append swap strbuf_append_int drop else drop end
                        end
                        d ls_made_from @ >= if ls_made_docs @ d ls_made_from @ - strlist_get else "" end
                        dup if str_copy else 2drop d ll_doc end
                        let da dn in
                            dn if sb "\n\n" strbuf_append da dn strbuf_append drop end
                            da dn str_free
                        end
                        d ls_made_from @ >= if
                            sb "\n\nmade by `" strbuf_append ls_makers @ d ls_made_from @ - strlist_get strbuf_append
                            "` at " strbuf_append ll_paths @ d 3 ll_def strlist_get path_base strbuf_append
                            ":" strbuf_append d ll_def_line
                            strbuf_append_int drop
                        elif d 3 ll_def if
                            sb "\n\ndefined in " strbuf_append ll_paths @ d 3 ll_def strlist_get strbuf_append
                            ":" strbuf_append d ll_def_line
                            strbuf_append_int drop
                        end
                    end
                    i _ls_stack_at if
                        let sa sn in
                            sb strbuf_len if sb "\n\n" strbuf_append drop end
                            sb "stack after `" strbuf_append 0 i __ll_tok_text strbuf_append "`: `" strbuf_append
                            sa sn strbuf_append "`" strbuf_append drop
                            sa sn str_free
                        end
                    else
                        2drop
                    end
                    d 0 < 0 i __ll_tok_text __ls_keyword? and if
                        sb strbuf_len if sb "\n\n" strbuf_append drop end
                        sb "`" strbuf_append 0 i __ll_tok_text strbuf_append "`: keyword" strbuf_append drop
                    end
                end
                sb strbuf_len 0 == if sb strbuf_free 0 ret end
                sb i __ls_md_hover
            end
        end
    end
end

#ls_definition [* | params] -> [* | result]
word ls_definition
    let p in
        p lsp_param_uri 2dup __ls_analyse not if 2drop 0 ret end
        p lsp_param_pos __ls_tok_at
        dup 0 < if drop 0 ret end
        __ls_lookup
        dup 0 < if drop 0 ret end
        __ls_def_location
    end
end

#__ls_cmp_names [*, a | b] -> [* | order]
word __ls_cmp_names swap ll_def_name rot ll_def_name strcmp end

#__ls_snippet [*, array, label, label_len, text | text_len] -> [* | array]
# A completion snippet.
word __ls_snippet
    let arr la ln ta tn in
        json_new_object "label" la ln json_new_str json_set "kind" 15 json_new_int json_set
        "insertText" ta tn json_new_str json_set "insertTextFormat" 2 json_new_int json_set
        "detail" "snippet" json_new_str json_set
        arr swap json_push
    end
end

#__ls_item_kind [* | kind] -> [* | n]
# A definition's kind as a CompletionItemKind.
word __ls_item_kind
    dup LD_MACRO == if drop 15 ret end
    dup LD_CONST == if drop 21 ret end
    dup LD_GLOBAL == if drop 6 ret end
    dup LD_ENUM == if drop 13 ret end
    dup LD_MEMBER == if drop 20 ret end
    LD_STRUCT == if 22 ret end
    3
end

#__ls_symbol_kind [* | kind] -> [* | n]
# A definition's kind as a SymbolKind.
word __ls_symbol_kind
    dup LD_CONST == if drop 14 ret end
    dup LD_GLOBAL == if drop 13 ret end
    dup LD_ENUM == if drop 10 ret end
    dup LD_MEMBER == if drop 22 ret end
    LD_STRUCT == if 23 ret end
    12
end

#__ls_field_items [*, name, name_len, kind, kind_len | items] -> [*]
# The words of a let name with a struct's kind (p.x@, p.x!, ...), completion
# items (items: the array's cell).
word __ls_field_items
    let a n ka kn arr in
        kn 0 == if ret end
        ka kn ll_find
        let d in
            d 0 < if ret end
            d 1 +
            while dup ll_ndefs < if dup 2 ll_def LD_FIELD == over ll_def_name ka kn starts_with? and else 0 end do
                dup ll_def_name
                let xa xn in
                    # (not the struct's own .size and .align)
                    dup 4 ll_def d 4 ll_def != xn kn > and if
                        a n xa kn + xn kn - str_cat
                        let la ln in
                            arr @ json_new_object "label" la ln json_new_str json_set "kind" 5 json_new_int json_set
                            "detail" xa xn json_new_str json_set json_push arr swap !
                            la ln str_free
                        end
                    end
                end
                1 +
            end
            drop
        end
    end
end

#ls_completion [* | params] -> [* | result]
# The keywords, snippets for the blocks, and the words in scope (not
# those starting __), each with its effect.
word ls_completion
    let p in
        json_new_array
        __ls_keywords
        with arr kws in
            0
            while dup kws @ strlist_len < do
                arr @ json_new_object "label" kws @ 5 pick strlist_get json_new_str json_set
                "kind" 14 json_new_int json_set json_push arr swap !
                1 +
            end
            drop
            kws @ strlist_free
            arr @ "word" "word ${1:name}\n    $0\nend" __ls_snippet
            "if" "if\n    $0\nend" __ls_snippet
            "if-else" "if\n    $1\nelse\n    $0\nend" __ls_snippet
            "if-elif-else" "if\n    $1\nelif $2 if\n    $3\nelse\n    $0\nend" __ls_snippet
            "for" "for\n    $0\nend" __ls_snippet
            "while" "while $1 do\n    $0\nend" __ls_snippet
            "with" "with ${1:x} in\n    $0\nend" __ls_snippet
            "let" "let ${1:x} in\n    $0\nend" __ls_snippet
            "defer" "defer\n    $0\nend" __ls_snippet
            "arena-scope" "arena-scope\n    $0\nend" __ls_snippet
            "task-group" "task-group\n    $0\nend" __ls_snippet
            "task-group-ms" "${1:1000} task-group-ms\n    $0\nend" __ls_snippet
            "static-assert" "static-assert $1 \"${2:message}\" end$0" __ls_snippet
            "kind" "kind ${1:Name} ${2:int}$0" __ls_snippet
            "embed" "embed ${1:NAME} \"${2:path}\"$0" __ls_snippet
            "match" "match\n    $0\nend" __ls_snippet
            "enum" "enum ${1:Name} $0 end" __ls_snippet
            "bits" "bits ${1:Name} $0 end" __ls_snippet
            "variant" "variant ${1:Name}\n    case ${2:name} $0\nend" __ls_snippet
            "grammar" "grammar ${1:Name}\n    skip [' '\\t\\n]*\n    rule ${2:start} -> ${3:int} = $0\nend" __ls_snippet
            "format" "format ${1:Name} ${2:big}\n    field ${3:size} ${4:u32}\n    $0\nend" __ls_snippet
            "template" "template ${1:Name}(${2:T})\n    $0\nend" __ls_snippet
            "make" "make ${1:Ints} ${2:Vec}(${3:int})$0" __ls_snippet arr swap !
            p lsp_param_uri __ls_analyse if
                # (the loops' names the position is inside)
                ll_doc_text @ ll_doc_n @ p lsp_param_pos lsp_offset __ls_loop_names
                let ln in
                    ln strlist_len for
                        arr @ json_new_object "label" ln ln strlist_len r@ - strlist_get json_new_str json_set
                        "kind" 6 json_new_int json_set "detail" "loop index" json_new_str json_set
                        json_push arr swap !
                    end
                    ln strlist_free
                end
                # (the with and let blocks' names the position is inside)
                ll_doc_text @ ll_doc_n @ p lsp_param_pos lsp_offset __ls_frame_names
                let fns in
                    fns strlist_len 4 / upto
                        let j in
                            fns j __ls_frame_label fns j __ls_frame_text
                            let la ln2 da dn in
                                arr @ json_new_object "label" la ln2 json_new_str json_set
                                "kind" 6 json_new_int json_set "detail" da dn json_new_str json_set
                                json_push arr swap !
                                la ln2 str_free da dn str_free
                                fns j 4 * strlist_get fns j 4 * 3 + strlist_get arr __ls_field_items
                            end
                        end
                    end
                    fns strlist_free
                end
                # (each name once, its newest definition, sorted)
                ll_ndefs da_new 0
                with ids d in
                    while d @ ll_ndefs < do
                        d @ ll_def_name ll_find d @ == d @ ll_def_name "__" starts_with? not and if
                            ids @ d @ da_push ids swap !
                        end
                        d d @ 1 + !
                    end
                    ids @ q( __ls_cmp_names ) da_sort_by drop
                    d 0 !
                    while d @ ids @ da_len < do
                        ids @ d @ da_get
                        let x in
                            arr @ json_new_object "label" x ll_def_name json_new_str json_set
                            "kind" x 2 ll_def __ls_item_kind json_new_int json_set
                            x ll_effect
                            let ea en in
                                en if "detail" ea en json_new_str json_set end
                            end
                            json_push arr swap !
                        end
                        d d @ 1 + !
                    end
                    ids @ da_free
                end
            end
            json_new_object "isIncomplete" 0 json_new_bool json_set "items" arr @ json_set
        end
    end
end

#__ls_walk [*, list, dir | dir_len] -> [* | list]
# The .sl files under the directory (not in directories starting with .,
# build and node_modules), up to 2000.
word __ls_walk
    with sl da dn in
        da @ dn @ listdir
        dup 0 < if drop sl @ ret end
        let dl in
            0
            while dup dl dl_len < sl @ strlist_len 2000 < and do
                dl over dl_name
                let na nn in
                    na c@ 46 != na nn "build" streq not and na nn "node_modules" streq not and if
                        da @ dn @ na nn path_join
                        let pa pn in
                            dl over dl_type DT_DIR == if
                                sl @ pa pn __ls_walk sl swap !
                                pa pn str_free
                            elif pa pn ".sl" ends_with? if
                                sl @ pa pn strlist_push sl swap !
                            else
                                pa pn str_free
                            end
                        end
                    end
                end
                1 +
            end
            drop
            dl dl_free
        end
        sl @
    end
end

global __ls_nopen       # how many of __ls_texts's are open documents

#__ls_texts_free [*, uris | texts] -> [*]
# Frees what __ls_texts gave: the lists, and the strings of the files that
# are not open.
word __ls_texts_free
    let uris texts in
        uris strlist_len __ls_nopen @ - 0 max upto
            __ls_nopen @ +
            dup uris swap strlist_get str_free
            texts swap strlist_get str_free
        end
        uris strlist_free texts strlist_free
    end
end

#__ls_texts [*] -> [*, uris | texts]
# The open documents and the workspace's .sl files that are not open:
# their URIs and texts (string lists: __ls_texts_free).
word __ls_texts
    lsp_docs dup strlist_len __ls_nopen! strlist_new
    with uris texts in
        0
        while dup uris @ strlist_len < do
            texts @ uris @ 2 pick strlist_get lsp_doc drop strlist_push texts swap !
            1 +
        end
        drop
        ls_root @ if
            strlist_new ls_root @ ls_root_n @ __ls_walk
            let files in
                0
                while dup files strlist_len < do
                    files over strlist_get lsp_path_to_uri
                    let ua un in
                        ua un lsp_doc nip nip not if
                            files over strlist_get file_read if
                                let ta tn in
                                    uris @ ua un strlist_push uris swap !
                                    texts @ ta tn strlist_push texts swap !
                                end
                            else
                                2drop ua un str_free
                            end
                        else
                            ua un str_free
                        end
                    end
                    files over strlist_get str_free
                    1 +
                end
                drop
                files strlist_free
            end
        end
        uris @ texts @
    end
end

#_ls_name_skip [*, token, token_len, name | name_len] -> [* | skip]
# Where the name starts in the token: 0 for NAME, 1 for &NAME, else -1.
word _ls_name_skip
    let xa xn na nn in
        xa xn na nn streq if 0 ret end
        xn nn 1 + != if -1 ret end
        xa c@ 38 != if -1 ret end
        xa 1 + nn na nn streq if 1 ret end
        -1
    end
end

#__ls_occurrences [*, name | name_len] -> [* | locations]
# Each token NAME (and &NAME) in the open documents and the workspace's
# files: a JSON array of locations (the name's range in each).
word __ls_occurrences
    let na nn in
        json_new_array __ls_texts
        with arr uris texts in
            0
            while dup uris @ strlist_len < do
                texts @ over strlist_get uris @ 3 pick strlist_get
                let ta tn ua un in
                    ta tn ll_tokens
                    let toks in
                        0
                        while dup toks ll_ntoks < do
                            toks over 4 ll_tok LK_WORD == if
                                dup ta tn toks 3 pick ll_text
                                na nn _ls_name_skip
                                let i skip in
                                    skip 0 >= if
                                        toks i 0 ll_tok skip +
                                        let at in
                                            ta tn toks i at _ls_place ta tn toks i at nn + _ls_place lsp_range
                                            ua un rot lsp_location arr @ swap json_push arr swap !
                                        end
                                    end
                                end
                            end
                            1 +
                        end
                        drop
                        toks da_free
                    end
                end
                1 +
            end
            drop
            uris @ texts @ __ls_texts_free
            arr @
        end
    end
end

#__ls_name_at [* | params] -> [*, addr, len | ok]
# The name of the word at the request's position (without a &).
word __ls_name_at
    let p in
        p lsp_param_uri 2dup __ls_analyse not if 2drop 0 0 0 ret end
        p lsp_param_pos __ls_tok_at
        dup 0 < if drop 0 0 0 ret end
        0 swap __ll_tok_text
        over c@ 38 == over 1 > and if 1 - swap 1 + swap end
        1
    end
end

#ls_references [* | params] -> [* | result]
word ls_references
    __ls_name_at not if 2drop json_new_array ret end
    __ls_occurrences
end

#__ls_range_copy [* | range] -> [* | range]
# A copy of a range node.
word __ls_range_copy
    let r in
        r "start" json_get "line" json_get json_int r "start" json_get "character" json_get json_int
        r "end" json_get "line" json_get json_int r "end" json_get "character" json_get json_int
        lsp_range
    end
end

#ls_rename [* | params] -> [* | result]
# The edits renaming the word everywhere it occurs; an error for a word
# defined outside the workspace.
word ls_rename
    with p in
        p @ __ls_name_at not if 2drop 0 ret end
        with na nn in
            na @ nn @ ll_find
            with d in
                d @ 0 >= if
                    d @ 3 ll_def if
                        ll_paths @ d @ 3 ll_def strlist_get
                        with fa fn in
                            ls_root @ 0 == fa @ fn @ ls_root @ ls_root_n @ starts_with? not or if
                                128 strbuf_new "'" strbuf_append na @ nn @ strbuf_append
                                "' is defined outside the workspace (" strbuf_append fa @ fn @ strbuf_append
                                ")" strbuf_append
                                let sb in LSP_INVALID_PARAMS sb strbuf_str lsp_fail sb strbuf_free end
                                0 ret
                            end
                        end
                    end
                end
            end
            p @ "newName" json_get json_str
            na @ nn @ __ls_occurrences json_new_object
            with ra rn locs changes in
                0
                while dup locs @ json_len < do
                    locs @ over json_at
                    let loc in
                        loc "uri" json_get json_str
                        let ua un in
                            changes @ ua un json_get 0 == if
                                changes @ ua un json_new_array json_set changes swap !
                            end
                            changes @ ua un json_get
                            json_new_object "range" loc "range" json_get __ls_range_copy json_set
                            "newText" ra @ rn @ json_new_str json_set
                            json_push drop
                        end
                    end
                    1 +
                end
                drop
                locs @ json_free
                json_new_object "changes" changes @ json_set
            end
        end
    end
end

#ls_document_symbols [* | params] -> [* | result]
# The document's definitions (not the words its structs make).
word ls_document_symbols
    let p in
        json_new_array
        p lsp_param_uri __ls_analyse not if ret end
        with arr in
            0
            while dup ll_ndefs < do
                let d in
                    d 3 ll_def 0 == d 2 ll_def LD_FIELD != and if
                        0 d 5 ll_def ll_tok_index 0 d 4 ll_def ll_tok_index
                        let kw nt in
                            0 0 _ll_ftoks kw 0 ll_tok __ls_pos16 0 0 _ll_ftoks nt 1 ll_tok __ls_pos16 lsp_range
                            0 nt __ls_tok_range
                            let r sel in
                                arr @ json_new_object "name" d ll_def_name json_new_str json_set
                                "kind" d 2 ll_def __ls_symbol_kind json_new_int json_set
                                "range" r json_set "selectionRange" sel json_set json_push arr swap !
                            end
                        end
                    end
                    d 1 +
                end
            end
            drop
            arr @
        end
    end
end

#__ls_shape [*, addr | len] -> [*, nin, nout | ok]
# The numbers of inputs and outputs of the first `[...] -> [...]` in the
# text (names ignored, `*` the rest), ok 0 when there is none or a side
# is not known (`...`).
word __ls_shape
    __ll_effect_in not if 2drop 0 0 0 ret end
    let a n in
        a n "" _ll_items
        let ins outs ok in
            ok not if a n str_free 0 0 0 ret end
            ins strlist_len outs strlist_len
            ins strlist_free outs strlist_free
            a n str_free
            1
        end
    end
end

#__ls_headers [*, addr | len] -> [*, names | shapes]
# The documented words of a file's text: each `#NAME [..] -> [..]` line's
# name (a string list) and its inputs and outputs (a dyn_arr, a pair each).
word __ls_headers
    strlist_new 16 da_new 0
    with a n names shapes at in
        while at @ n @ < do
            a @ at @ + n @ at @ - 10 index_of_byte
            with e in
                e @ 0 < if n @ at @ - e swap ! end
                a @ at @ + e @ ltrim
                let la ln in
                    ln 1 > if la c@ 35 == else 0 end if
                        la 1 + ln 1 - 32 index_of_byte
                        let sp in
                            sp 1 > la 1 + c@ 91 != and if
                                la 1 + sp + ln 1 - sp - ltrim __ls_shape
                                let ni no ok in
                                    ok if
                                        shapes @ ni da_push no da_push shapes swap !
                                        names @ la 1 + sp strlist_push names swap !
                                    end
                                end
                            end
                        end
                    end
                end
                at @ e @ + 1 + at swap !
            end
        end
        names @ shapes @
    end
end

#__ls_shape_is? [*, names, shapes, nin, nout, addr | len] -> [* | flag]
# Whether the documented word has that many inputs and outputs.
word __ls_shape_is?
    let names shapes ni no a n in
        names strlist_len for
            names names strlist_len r@ - strlist_get a n streq if
                shapes names strlist_len r@ - 2 * da_get ni ==
                shapes names strlist_len r@ - 2 * 1 + da_get no == and ret
            end
        end
        0
    end
end

#__ls_symbols_in [*, arr, ua, un, ta, tn, qa, qn | mode] -> [* | arr]
# Adds the definitions of a file's text to the array: the names holding
# the query, or in mode 1 (an `effect:SHAPE` query) the documented words
# whose effect has the shape.
word __ls_symbols_in
    with arr ua un ta tn qa qn mode in
        0 0 0 0 0
        with qi qo names shapes ok in
            mode @ if
                qa @ 7 + qn @ 7 - __ls_shape ok swap ! qo swap ! qi swap !
                ok @ not if arr @ ret end
                ta @ tn @ __ls_headers shapes swap ! names swap !
            end
            ta @ tn @ ll_tokens
            let toks in
                0
                while dup toks ll_ntoks 1 - < arr @ json_len 1000 < and do
                    dup let ti in
                        toks ti 4 ll_tok LK_WORD == toks ti 1 + 4 ll_tok LK_WORD == and if
                            ta @ tn @ toks ti ll_text __ls_symbol_keyword
                            # (enum.sl's forms: only in the first column, the
                            # words may be a program's own)
                            dup 10 == toks ti 3 ll_tok 0 != and if drop -1 end
                            let kind in
                                kind 0 >= if
                                    ta @ tn @ toks ti 1 + ll_text
                                    let na nn in
                                        mode @ if
                                            names @ shapes @ qi @ qo @ na nn __ls_shape_is?
                                        else
                                            na nn to_lower
                                            let xa xn in xa xn qa @ qn @ index_of 0 >= qn @ 0 == or xa xn str_free end
                                        end
                                        if
                                            arr @ ua @ un @ ta @ tn @ toks ti 1 + na nn kind __ls_symbol_add arr swap !
                                        end
                                    end
                                end
                            end
                        end
                    end
                    1 +
                end
                drop
                toks da_free
            end
            mode @ if names @ strlist_free shapes @ da_free end
            arr @
        end
    end
end

#__ls_symbol_add [*, arr, ua, un, ta, tn, toks, i, name, name_len | kind] -> [* | arr]
# Adds the symbol of token i (the name of a definition) to the array.
word __ls_symbol_add
    let arr ua un ta tn toks i na nn kind in
        toks i 0 ll_tok
        let at in
            ta tn toks i at _ls_place ta tn toks i at nn + _ls_place lsp_range
            ua un rot lsp_location
            let loc in
                arr json_new_object "name" na nn json_new_str json_set
                "kind" kind json_new_int json_set "location" loc json_set
                json_push
            end
        end
    end
end

#ls_workspace_symbols [* | params] -> [* | result]
# The definitions in the workspace's files (and the open documents) whose
# names hold the query (case aside), up to 1000; for a query `effect:`
# and a stack effect (`effect:[* | ptr, int] -> [* | int]`) the documented
# words whose effect has that shape (the same number of inputs and
# outputs; names ignored, `*` the rest, spaces free).
word ls_workspace_symbols
    let p in
        p "query" json_get json_str to_lower
        json_new_array __ls_texts
        with qa qn arr uris texts in
            qa @ qn @ "effect:" starts_with?
            let mode in
                0
                while dup uris @ strlist_len < arr @ json_len 1000 < and do
                    arr @ uris @ 2 pick strlist_get texts @ 4 pick strlist_get qa @ qn @ mode
                    __ls_symbols_in arr swap !
                    1 +
                end
                drop
                uris @ texts @ __ls_texts_free qa @ qn @ str_free
                arr @
            end
        end
    end
end

#__ls_symbol_keyword [*, addr | len] -> [* | kind]
# The SymbolKind of what a defining keyword defines, or -1.
word __ls_symbol_keyword
    let a n in
        a n "word" streq a n ":asm" streq or a n "macro" streq or if 12 ret end
        a n "const" streq if 14 ret end
        a n "global" streq a n "sized_global" streq or if 13 ret end
        a n "struct" streq a n "cstruct" streq or a n "cunion" streq or if 23 ret end
        a n "enum" streq a n "bits" streq or a n "variant" streq or if 10 ret end
        a n "format" streq a n "grammar" streq or if 23 ret end
        -1
    end
end

#ls_formatting [* | params] -> [* | result]
# The document as l2 fmt writes it: one edit of the whole text (none when
# it is formatted).
word ls_formatting
    with p in
        p @ lsp_param_uri lsp_doc not if 2drop json_new_array ret end
        with ta tn in
            ta @ tn @ l2fmt_format
            with fa fn in
                json_new_array
                fa @ fn @ ta @ tn @ streq if fa @ fn @ str_free ret end
                ta @ tn @ tn @ lsp_position
                with el ec in
                    json_new_object "range" 0 0 el @ ec @ lsp_range json_set "newText" fa @ fn @ json_new_str json_set
                    json_push
                end
                fa @ fn @ str_free
            end
        end
    end
end

#ls_signature_help [* | params] -> [* | result]
# The effect of the word at (or just before) the position: its sides'
# items as the parameters.
word ls_signature_help
    let p in
        p lsp_param_uri __ls_analyse not if 0 ret end
        p lsp_param_pos
        let l c in
            ll_doc_text @ ll_doc_n @ l c lsp_offset
            let off in
                0 off 1 - 0 max ll_tok_index
                let i in
                    i 0 < if 0 ret end
                    i __ls_lookup
                    let d in
                        d 0 < if 0 ret end
                        d ll_effect
                        let ea en in
                            en 0 == if 0 ret end
                            64 strbuf_new d ll_def_name strbuf_append " " strbuf_append ea en strbuf_append
                            strbuf_detach
                            let la ln in
                                json_new_array
                                ea en d ll_def_name _ll_items
                                with params ins outs ok in
                                    ok @ if
                                        0
                                        while dup ins @ strlist_len < do
                                            params @ json_new_object "label" ins @ 5 pick strlist_get json_new_str json_set
                                            json_push params swap !
                                            1 +
                                        end
                                        drop
                                        ins @ strlist_free outs @ strlist_free
                                    end
                                    json_new_object "label" la ln json_new_str json_set "parameters" params @ json_set
                                    la ln str_free
                                    let sig in
                                        json_new_object "signatures" json_new_array sig json_push json_set
                                        "activeSignature" 0 json_new_int json_set "activeParameter" 0 json_new_int json_set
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

#__ls_severity [*, addr | len] -> [* | n]
# A diagnostic's severity as LSP's.
word __ls_severity
    let a n in
        a n "warning" streq if 2 ret end
        a n "note" streq a n "info" streq or if 3 ret end
        a n "help" streq if 4 ret end
        1
    end
end

#__ls_chars [*, text, text_len, offset | n] -> [* | offset]
# The offset N characters on (UTF-8 sequences; the text's end at most).
word __ls_chars
    with ta tn off k in
        k @ for
            off @ tn @ < if
                off off @ 1 + !
                while off @ tn @ < if ta @ off @ + c@ 0xc0 band 0x80 == else 0 end do off off @ 1 + ! end
            end
        end
        off @
    end
end

#__ls_place [*, text, text_len, line | column] -> [* | offset]
# The offset of a compiler's place (line and character column from 1).
word __ls_place
    let ta tn l c in
        ta tn ta tn l 1 - 0 max 0 lsp_offset c 1 - 0 max __ls_chars
    end
end

#__ls_where [*, text, text_len, line, column | length] -> [* | range]
# The range of LENGTH characters from a compiler's place (line and
# character column from 1) in the text.
word __ls_where
    let ta tn l c k in
        ta tn l c __ls_place
        let off in
            ta tn off lsp_position ta tn ta tn off k 1 max __ls_chars lsp_position
            let l1 c1 l2 c2 in
                # (an end past the line's end: one character on)
                l2 l1 != if l1 c1 l1 c1 1 + else l1 c1 l2 c2 end
                c1 c2 == l1 l2 == and if 1 + end
                lsp_range
            end
        end
    end
end

# The compiler's run on a document, one at a time, while the client is
# served: a change of the document ends it (it is run again once the client
# is quiet).
global ls_job_pid       # the compiler (0: none runs), the end of the pipe it writes to,
global ls_job_fd
global ls_job_out       # what it wrote (a strbuf),
global ls_job_uri       # the document's URI, the copy checked and the model's file (strings)
global ls_job_uri_n
global ls_job_copy
global ls_job_copy_n
global ls_job_model
global ls_job_model_n
global ls_changed       # when a document was last typed in (monotonic_ns; 0: opened or saved since)

const __LS_QUIET_MS 150     # a document is checked once nothing was typed for that long
const __LS_LIMIT_MS 120000  # a compiler running longer is ended

#__ls_job_start [*, uri | uri_len] -> [* | pid]
# The compiler started on the open document (its text in a copy beside its
# file, so its imports resolve as the file's), told to write the program's
# model (--emit-model) too; 0 or below when it cannot.
word __ls_job_start
    2dup lsp_doc not if 2drop 2drop 0 ret end
    2over __ls_path
    let ua un ta tn pa pn in
        64 strbuf_new ".l2lsp-" strbuf_append getpid strbuf_append_int "-" strbuf_append
        ls_seq @ strbuf_append_int ".sl" strbuf_append
        let name in pa pn path_dir name strbuf_str path_join name strbuf_free end
        1 ls_seq+!
        2dup ls_job_copy_n! ls_job_copy! ".json" str_cat ls_job_model_n! ls_job_model!
        ua un str_copy ls_job_uri_n! ls_job_uri!
        256 strbuf_new ls_job_out! -1 ls_job_fd! 0 ls_job_pid!
        ls_job_copy @ ls_job_copy_n @ ta tn file_write 0 < if pa pn str_free __ls_job_end 0 ret end
        ls_compiler @ ls_compiler_n @ cmd_new ls_job_copy @ ls_job_copy_n @ cmd_arg "--check" cmd_arg
        "--artifact" cmd_arg "obj" cmd_arg "--diagnostics-format" cmd_arg "json" cmd_arg
        "--emit-model" cmd_arg ls_job_model @ ls_job_model_n @ cmd_arg pa pn path_dir cmd_cwd cmd_tied
        ls_lints @ if ls_lints @ strlist_len for i in "-W" cmd_arg ls_lints @ i strlist_get cmd_arg end end
        pa pn str_free
        open_pipe
        let cmd r w in
            r 0 < if cmd cmd_free r ret end
            cmd -1 w w cmd_spawn_fds
            w close ignore cmd cmd_free
            dup 0 < if r close ignore ret end
            r ls_job_fd! dup ls_job_pid!
        end
    end
end

#__ls_job_end [*] -> [*]
# The compiler's run over: ended if it still runs, its files removed.
word __ls_job_end
    ls_job_uri @ 0 == if ret end
    ls_job_pid @ 0 > if
        ls_job_pid @ SIGKILL kill ignore
        ls_job_pid @ 0 waitpid ignore ignore
        0 0 0 lsp_on_wait
    end
    ls_job_fd @ 0 >= if ls_job_fd @ close ignore end
    ls_job_copy @ ls_job_copy_n @ unlink drop ls_job_model @ ls_job_model_n @ unlink drop
    ls_job_copy @ ls_job_copy_n @ str_free ls_job_model @ ls_job_model_n @ str_free
    ls_job_uri @ ls_job_uri_n @ str_free ls_job_out @ strbuf_free
    0 ls_job_pid! 0 ls_job_uri! 0 ls_job_out! -1 ls_job_fd!
end

#__ls_job_read [*] -> [* | going]
# What the compiler wrote, read once (waiting for it): 0 at its end.
word __ls_job_read
    ls_job_out @ 65536 strbuf_reserve ls_job_out!
    ls_job_fd @ ls_job_out @ strbuf_data ls_job_out @ strbuf_len + 65536 syscall.read
    dup -4 == if drop 1 ret end
    dup 0 <= if drop 0 ret end
    ls_job_out @ 8 + swap over @ + !
    1
end

#__ls_job_result [* | ran] -> [*, model, model_len, out | out_len]
# The compiler's diagnostics (its output's lines) and its model of the
# program (empty when it failed), of the document and not its copy; new
# strings.
word __ls_job_result
    ls_job_uri @ ls_job_uri_n @ __ls_path
    let ran pa pn in
        ls_job_model @ ls_job_model_n @ file_read if
            2dup ls_job_copy @ ls_job_copy_n @ pa pn replace 2swap str_free
        else
            2drop "" str_copy
        end
        ran if
            ls_job_out @ strbuf_str ls_job_copy @ ls_job_copy_n @ pa pn replace
        else
            256 strbuf_new "{" strbuf_append
            "\"severity\":\"error\",\"message\":\"l2lsp: the compiler did not run: " strbuf_append
            ls_compiler @ ls_compiler_n @ strbuf_append "\",\"line\":1,\"column\":1,\"length\":1}" strbuf_append
            strbuf_detach
        end
        pa pn str_free
    end
end

#__ls_job_done [* | ran] -> [*]
# The compiler ended (or could not run, or ran too long): its diagnostics
# sent.
word __ls_job_done
    let ran in
        # (its exit status: 127 when its program could not be started)
        ran ls_job_pid @ 0 > and if ls_job_pid @ wait_code 0 ls_job_pid! dup 0 < swap 127 == or not ran! end
        ls_job_uri @ ls_job_uri_n @ ran __ls_job_result
    end
    __ls_publish
    __ls_job_end
end

#__ls_job_ready [* | ready] -> [*]
# lsp_on_wait's handler as the compiler runs: its output read, and at its
# end the next document checked.
word __ls_job_ready
    if
        __ls_job_read if ls_job_fd @ __LS_LIMIT_MS &__ls_job_ready lsp_on_wait ret end
        1 __ls_job_done
    else
        0 __ls_job_done
    end
    ls_idle
end

#__ls_word_named [*, message | message_len] -> [* | def]
# The document's definition of the word the message names ('NAME'), or -1.
word __ls_word_named
    let a n in
        a n "word '" index_of
        ?ret
        6 + a over + n rot - 2dup 39 index_of_byte
        dup 0 < if drop 2drop -1 ret end
        nip ll_find
        dup 0 >= if dup 3 ll_def 0 != if drop -1 end end
    end
end

#__ls_related_at [*, list, text, text_len, path, path_len, place | message, message_len] -> [* | list]
# A place (RpPlace) as an item of a diagnostic's relatedInformation.  In
# another file, whose text is not here, its columns are taken as they are.
word __ls_related_at
    let list ta tn pa pn p:RpPlace ma mn in
        p.to_line@ 0 == if p.line@ p.to_line! p.col@ 1 + p.to_col! end
        p pa pn rp_in? if
            ta tn ta tn p.line@ p.col@ rp_offset lsp_position ta tn ta tn p.to_line@ p.to_col@ rp_offset lsp_position
        else
            p.line@ 1 - 0 max p.col@ 1 - 0 max p.to_line@ 1 - 0 max p.to_col@ 1 - 0 max
        end
        lsp_range p.path@ p.pathn@ lsp_path_to_uri
        let range ua un in
            list json_new_object "location" json_new_object "uri" ua un json_new_str json_set "range" range json_set json_set
            "message" ma mn json_new_str json_set json_push
            ua un str_free
        end
    end
end

#__ls_related [*, diagnostic, r, text, text_len, path | path_len] -> [*]
# The other places of the compiler's diagnostic r.
word __ls_related
    json_new_array RpPlace.size halloc
    let dg r ta tn pa pn list p:RpPlace in
        r "related" json_get
        let l in
            l json_len for i in
                l i json_at
                let q in
                    q "path" json_get json_str p.pathn! p.path!
                    q "line" json_get json_int p.line! q "column" json_get json_int p.col!
                    q "end_line" json_get dup if json_int end p.to_line! q "end_column" json_get dup if json_int end p.to_col!
                    list ta tn pa pn p "related" __ls_related_at list!
                end
            end
        end
        dg "relatedInformation" list json_set drop p hfree
    end
end

#__ls_repeated [*, diags, kept, text, text_len, path, path_len, r | f:RpFind] -> [*]
# A finding of the lint `repeated`: told at its first place in the document
# (not at all when it has none), the others related; kept for a code action at
# each place here.
word __ls_repeated
    let diags kept ta tn pa pn r f:RpFind in
        f pa pn rp_first json_new_array
        let p:RpPlace list in
            p 0 == if list json_free ret end
            f.places@ da_len for i in
                f.places@ i da_get
                let q in q p != if list ta tn pa pn q "the same code" __ls_related_at list! end end
            end
            f pa pn rp_what
            let ma mn in
                diags json_new_object
                # (underlined on one line: all of it, or what is on the first)
                "range" ta tn p.line@ p.col@ r "length" json_get json_int p.line@ r "line" json_get json_int == not p.path@ p.pathn@ r "path" json_get json_str streq not or if drop 1 end __ls_where json_set
                "severity" r "severity" json_get json_str __ls_severity json_new_int json_set
                "code" "warning-repeated" json_new_str json_set "source" "l2" json_new_str json_set
                "message" ma mn json_new_str json_set "relatedInformation" list json_set json_push drop
                ma mn str_free
            end
            f.places@ da_len for i in
                f.places@ i da_get
                let q:RpPlace in
                    q pa pn rp_in? if
                        kept json_new_object
                        "range" ta tn ta tn q.line@ q.col@ rp_offset lsp_position ta tn ta tn q.to_line@ q.to_col@ rp_offset lsp_position lsp_range json_set
                        "repeated" r json_to_str 2dup json_new_str -rot str_free json_set json_push drop
                    end
                end
            end
        end
    end
end

#__ls_publish [*, uri, uri_len, model, model_len, out | out_len] -> [*]
# The compiler's output and model for the open document (both freed): its
# diagnostics sent, their fixes kept for code actions.
word __ls_publish
    with ua un ma mn oa on in
        ua @ un @ lsp_doc not if 2drop ma @ mn @ str_free oa @ on @ str_free ret end
        ua @ un @ __ls_analyse drop
        ua @ un @ __ls_path
        with ta tn pa pn in
            json_new_array json_new_array
            with diags kept in
                oa @ on @ lines
                with sl in
                    0
                    while dup sl @ strlist_len < do
                        sl @ over strlist_get trim
                        2dup "{" starts_with? if json_parse else 2drop 0 end
                        with r in
                            r @ if r @ rp_find else 0 end
                            let f in
                                f if
                                    diags @ kept @ ta @ tn @ pa @ pn @ r @ f __ls_repeated
                                    f rp_find_free r @ json_free r 0 !
                                end
                            end
                            r @ if
                                r @ "line" json_get json_int r @ "column" json_get json_int r @ "length" json_get json_int
                                r @ "path" json_get json_str
                                with l c k fa fn in
                                    fn @ if fa @ fn @ pa @ pn @ streq not if l 1 ! c 1 ! k 1 ! end end
                                    l @ 0 == if
                                        r @ "message" json_get json_str __ls_word_named
                                        let d in
                                            d 0 >= if
                                                0 _ll_ftoks 0 d 4 ll_def ll_tok_index
                                                let toks i in
                                                    toks i 2 ll_tok 1 + l swap !
                                                    toks i 0 ll_tok ta @ tn @ toks i 2 ll_tok 0 lsp_offset
                                                    let at ls in
                                                        ta @ ls + at ls - utf8_count 1 + c swap !
                                                    end
                                                end
                                            end
                                        end
                                    end
                                    l @ 1 max l swap ! c @ 1 max c swap !
                                    json_new_object "range" ta @ tn @ l @ c @ k @ __ls_where json_set
                                    "severity" r @ "severity" json_get json_str __ls_severity json_new_int json_set
                                    r @ "code" json_get json_str
                                    let ca cn in
                                        cn if "code" ca cn json_new_str json_set end
                                    end
                                    "source" "l2" json_new_str json_set
                                    "message" r @ "message" json_get json_str json_new_str json_set
                                    let dg in
                                        r @ "related" json_get dup if json_len end if dg r @ ta @ tn @ pa @ pn @ __ls_related end
                                        diags @ dg json_push drop
                                        r @ "fixes" json_get json_len if
                                            kept @ json_new_object "range" dg "range" json_get __ls_range_copy json_set
                                            "message" r @ "message" json_get json_str json_new_str json_set
                                            "fixes" ta @ tn @ r @ "fixes" json_get __ls_fix_edits json_set json_push drop
                                        end
                                    end
                                end
                                r @ json_free
                            end
                        end
                        1 +
                    end
                    drop
                    sl @ strlist_free
                end
                oa @ on @ str_free
                ls_diags @ ua @ un @ smap_get rot drop if json_free else drop end
                ls_diags @ ua @ un @ kept @ smap_set ls_diags!
                "textDocument/publishDiagnostics"
                json_new_object "uri" ua @ un @ json_new_str json_set "diagnostics" diags @ json_set
                lsp_notify
                ua @ un @ ma @ mn @ __ls_set_model
            end
            pa @ pn @ str_free
        end
    end
end

#__ls_fix_edits [*, text, text_len | fixes] -> [* | edits]
# The compiler's fixes as text edits of the document.
word __ls_fix_edits
    json_new_array
    with ta tn fx arr in
        0
        while dup fx @ json_len < do
            fx @ over json_at
            let f in
                ta @ tn @ f "line" json_get json_int f "column" json_get json_int __ls_place
                let off in
                    ta @ tn @ off lsp_position ta @ tn @ ta @ tn @ off f "length" json_get json_int __ls_chars lsp_position
                    lsp_range
                    let rg in
                        arr @ json_new_object "range" rg json_set
                        "newText" f "replacement" json_get json_str json_new_str json_set json_push arr swap !
                    end
                end
            end
            1 +
        end
        drop
        arr @
    end
end

#__ls_before? [*, line1, character1, line2 | character2] -> [* | flag]
# Whether the first position is before (or at) the second.
word __ls_before?
    let l1 c1 l2 c2 in
        l1 l2 < if 1 ret end
        l1 l2 == c1 c2 <= and
    end
end

#__ls_lc [*, range | which, which_len] -> [*, line | character]
word __ls_lc
    json_get dup "line" json_get json_int swap "character" json_get json_int
end

#__ls_only? [*, params, kind | kind_len] -> [* | flag]
# Whether code actions of the kind are asked for: context.only names the
# kinds, `refactor` for `refactor.extract` too; without it all are.
word __ls_only?
    let p ka kn in
        p "context" json_get "only" json_get
        let o in
            o json_type JSON_ARRAY != if 1 ret end
            o json_len for i in
                o i json_at json_str
                let a n in
                    n 0 == if 1 ret end
                    ka kn a n streq if 1 ret end
                    ka kn a n starts_with? if ka n + c@ '.' == if 1 ret end end
                end
            end
        end
        0
    end
end

#ls_code_action [* | params] -> [* | result]
# The compiler's fixes of the diagnostics in the range, a quick fix each,
# the repeated code there made a word, and the selection made one.
word ls_code_action
    let p in
        p "quickfix" __ls_only? if p __ls_fix_actions p __ls_repeated_actions else json_new_array end
        p "refactor.extract" __ls_only? if p __ls_extract_actions end
    end
end

#__ls_extract_name [*] -> [*, name | name_len]
# A name for a new word that nothing has yet: extracted, extracted2, ...
# (a new string).
word __ls_extract_name
    "extracted" str_copy
    2
    let a n k in
        begin
            a n lx_name_ok
            let wa wn in wa if wa wn str_free else a n ret end end
            a n str_free
            16 strbuf_new "extracted" strbuf_append k strbuf_append_int strbuf_detach n! a!
            k 1 + k!
        again
    end
end

#__ls_extract_actions [*, actions | params] -> [* | actions]
# The selection as a word of its own (l2extract.sl), before the one it is
# in; when the same code is elsewhere in the document, another action that
# replaces it there too.  When it cannot be done, an action that says why,
# for a client that asks for refactorings only and shows such ones.
word __ls_extract_actions
    let arr p in
        p lsp_param_uri __ls_analyse not if arr ret end
        p "range" json_get
        let rg in
            ls_text @ ls_text_n @ rg "start" __ls_lc lsp_offset
            ls_text @ ls_text_n @ rg "end" __ls_lc lsp_offset
        end
        let from to in
            to from <= if arr ret end
            __ls_extract_name
            let na nn in
                from to na nn lx_plan
                let x:LxPlan in
                    x.why@ if
                        ls_disabled @ p "context" json_get "only" json_get json_type JSON_ARRAY == and if
                            arr json_new_object "title" "extract to a new word" json_new_str json_set
                            "kind" "refactor.extract" json_new_str json_set
                            "disabled" json_new_object "reason" x.why@ x.whyn@ json_new_str json_set json_set
                            json_push arr!
                        end
                    else
                        arr p x 0 "refactor.extract" __ls_extract_action arr!
                        x lx_repeats if arr p x 1 "refactor.extract" __ls_extract_action arr! end
                    end
                    x lx_free
                end
                na nn str_free
            end
        end
        arr
    end
end

#__ls_extract_action [*, actions, params, plan, all, kind | kind_len] -> [* | actions]
# The action, of the kind, with a plan's edits (all: in the other places too).
word __ls_extract_action
    let arr p x:LxPlan all ka kn in
        json_new_array x all lx_edits
        let edits changes in
            changes da_len for i in
                changes i da_get
                let c:LxSpot in
                    edits json_new_object
                    "range"
                    ls_text @ ls_text_n @ c.from@ lsp_position ls_text @ ls_text_n @ c.to@ lsp_position lsp_range
                    json_set
                    "newText" c.call@ c.calln@ json_new_str json_set
                    json_push edits!
                end
            end
            changes da_free
            32 strbuf_new x.def@ if "extract to a new word '" else "call '" end strbuf_append x.name@ x.namen@ strbuf_append "'" strbuf_append
            all if x.spots@ da_len 0 != else 0 end if ", in " strbuf_append x.spots@ da_len 1 + strbuf_append_int " places" strbuf_append end
            strbuf_detach
            let ta tn in
                arr json_new_object "title" ta tn json_new_str json_set ta tn str_free
            end
            "kind" ka kn json_new_str json_set
            "edit" json_new_object "changes" json_new_object p lsp_param_uri edits json_set json_set json_set
            json_push
        end
    end
end

#__ls_repeated_actions [*, actions | params] -> [* | actions]
# The repeated code (the lint's findings, when it was asked for) that has a
# place in the range made a word in all its places in the document, or a call
# of the word whose body it is.
word __ls_repeated_actions
    "" let arr p sa sn in
        p lsp_param_uri __ls_analyse not if arr ret end
        ls_diags @ p lsp_param_uri smap_get rot drop not if drop arr ret end
        p "range" json_get
        let kept rg in
            kept json_len for i in
                kept i json_at
                let k in
                    k "repeated" json_get if
                        k "range" json_get "start" __ls_lc rg "end" __ls_lc __ls_before?
                        rg "start" __ls_lc k "range" json_get "end" __ls_lc __ls_before? and
                        k "repeated" json_get json_str
                        let near a n in
                            # (each once: the range may have more of its places)
                            near a n sa sn streq not and if a sa! n sn! arr p a n __ls_repeated_action arr! end
                        end
                    end
                end
            end
        end
        arr
    end
end

#__ls_repeated_action [*, actions, params, record | record_len] -> [* | actions]
# The action for one, the compiler's record of it.
word __ls_repeated_action
    json_parse __ls_extract_name
    let arr p r na nn in
        r rp_find p lsp_param_uri __ls_path
        let f:RpFind pa pn in
            f pa pn na nn rp_plan
            let x:LxPlan in
                x.why@ 0 == if arr p x 1 "quickfix" __ls_extract_action arr! end
                x lx_free
            end
            pa pn str_free f rp_find_free
        end
        na nn str_free r json_free
        arr
    end
end

#__ls_fix_actions [* | params] -> [* | result]
# A quick fix for each diagnostic in the range that has the compiler's fix.
word __ls_fix_actions
    let p in
        json_new_array
        p lsp_param_uri
        with arr ua un in
            # (the fixes come from the document's current diagnostics)
            ls_dirty @ ua @ un @ strlist_has? ua @ un @ __ls_job_of? or if __ls_settle end
            ls_diags @ ua @ un @ smap_get rot drop not if drop arr @ ret end
            p "range" json_get
            let kept rg in
                0
                while dup kept json_len < do
                    kept over json_at
                    let k in
                        k "range" json_get "start" __ls_lc rg "end" __ls_lc __ls_before?
                        rg "start" __ls_lc k "range" json_get "end" __ls_lc __ls_before? and k "fixes" json_get 0 != and if
                            json_new_object ua @ un @ k "fixes" json_get __ls_fixes_copy json_set
                            let changes in
                                "fix: " k "message" json_get json_str str_cat
                                let ma mn in
                                    json_new_object "title" ma mn json_new_str json_set
                                    ma mn str_free
                                end
                                arr @ swap
                                "kind" "quickfix" json_new_str json_set
                                "edit" json_new_object "changes" changes json_set json_set json_push arr swap !
                            end
                        end
                    end
                    1 +
                end
                drop
            end
            arr @
        end
    end
end

#__ls_fixes_copy [* | edits] -> [* | edits]
# A copy of text edits.
word __ls_fixes_copy
    json_new_array
    with e arr in
        0
        while dup e @ json_len < do
            e @ over json_at
            let x in
                arr @ json_new_object "range" x "range" json_get __ls_range_copy json_set
                "newText" x "newText" json_get json_str json_new_str json_set json_push arr swap !
            end
            1 +
        end
        drop
        arr @
    end
end

#ls_folding [* | params] -> [* | result]
# The definitions over several lines, the multi-line asm and quoted
# bodies, and the runs of comment lines.
word ls_folding
    let p in
        json_new_array
        p lsp_param_uri __ls_analyse not if ret end
        with arr in
            0 _ll_ftoks
            let toks in
                # (definitions)
                0
                while dup ll_ndefs < do
                    let d in
                        d 3 ll_def 0 == d 2 ll_def LD_WORD == d 2 ll_def LD_MACRO == or and if
                            toks 0 d 5 ll_def ll_tok_index 2 ll_tok d ll_body nip
                            let l1 e in
                                e toks ll_ntoks < if
                                    toks e 2 ll_tok
                                    let l2 in
                                        l2 l1 > if
                                            arr @ json_new_object "startLine" l1 json_new_int json_set
                                            "endLine" l2 json_new_int json_set json_push arr swap !
                                        end
                                    end
                                end
                            end
                        end
                        d 1 +
                    end
                end
                drop
                # (asm and quoted bodies; comment runs)
                -1 -1
                with first last in
                    0
                    while dup toks ll_ntoks < do
                        let i in
                            toks i 4 ll_tok
                            let kind in
                                kind LK_ASM == kind LK_QUOTE == or if
                                    toks i 2 ll_tok
                                    0 __ll_ftext toks i toks i 1 ll_tok _ls_place drop
                                    let l1 l2 in
                                        l2 l1 > if
                                            arr @ json_new_object "startLine" l1 json_new_int json_set
                                            "endLine" l2 json_new_int json_set json_push arr swap !
                                        end
                                    end
                                end
                                kind LK_COMMENT == if
                                    toks i 2 ll_tok
                                    let l in
                                        l last @ 1 + == if last l ! else
                                            last @ first @ > if arr @ first @ last @ __ls_comment_fold arr swap ! end
                                            first l ! last l !
                                        end
                                    end
                                end
                            end
                            i 1 +
                        end
                    end
                    drop
                    last @ first @ > if arr @ first @ last @ __ls_comment_fold arr swap ! end
                end
            end
            arr @
        end
    end
end

#__ls_comment_fold [*, array, first | last] -> [* | array]
word __ls_comment_fold
    let arr l1 l2 in
        arr json_new_object "startLine" l1 json_new_int json_set "endLine" l2 json_new_int json_set
        "kind" "comment" json_new_str json_set json_push
    end
end

# The semantic token types, in the legend's order.
const ST_KEYWORD 0
const ST_FUNCTION 1
const ST_MACRO 2
const ST_VARIABLE 3
const ST_NUMBER 4
const ST_STRING 5
const ST_COMMENT 6
const ST_TYPE 7
const ST_PROPERTY 8
const ST_COMPTIME 9     # a word marked immediate or compile-only
const ST_ASM 10         # an :asm word
const ST_LOCAL 11       # a with's name or a named loop's, in its block

#__ls_legend [*] -> [* | legend]
word __ls_legend
    json_new_object "tokenTypes"
    "keyword function macro variable number string comment type property compileTime asm local" split_ws
    json_new_array
    with sl arr in
        0
        while dup sl @ strlist_len < do
            arr @ sl @ 2 pick strlist_get json_new_str json_push arr swap !
            1 +
        end
        drop
        sl @ strlist_free
        arr @
    end
    json_set "tokenModifiers" json_new_array json_set
end

global __ls_sem_locals  # per token of the document: 1 for a local's name (ls_semantic_tokens's)
global __ls_sem_ct      # per definition: 0 not known yet, 1 runtime, 2 compile-time

#__ls_opener? [*, addr | len] -> [* | flag]
# Whether the word opens a block that an end closes (if aside).
word __ls_opener?
    __ls_word_bits LW_OPENER band 0 !=
end

#_ls_word_in? [*, list, list_len, word | word_len] -> [* | flag]
# Whether the word is one of the list's (split at whitespace; nothing
# allocated: it is asked of every word of a file).
word _ls_word_in?
    0
    let la ln a n i in
        n 0 == if 0 ret end
        while i ln < do
            la i + c@ 32 <= if
                i 1 + i!
            else
                i
                while dup ln < if la over + c@ 32 > else 0 end do 1 + end
                let e in
                    e i - n == if la i + n a n streq if 1 ret end end
                    e i!
                end
            end
        end
        0
    end
end

#_ls_tok_is? [*, file, i, word | word_len] -> [* | flag]
# Whether token i of the file is that word.
word _ls_tok_is?
    let f i a n in
        i f _ll_ftoks ll_ntoks >= if 0 ret end
        f i __ll_tok_kind LK_WORD != if 0 ret end
        f i __ll_tok_text a n streq
    end
end

#__ls_def_end [*, file | i] -> [* | e]
# The end of the definition whose name is token i (-1 for none): the
# blocks inside counted, elif taking back the if after it.
word __ls_def_end
    let f i in
        0 i 1 +
        with depth j in
            while j @ f _ll_ftoks ll_ntoks < do
                f j @ __ll_tok_kind LK_WORD == if
                    f j @ __ll_tok_text
                    let a n in
                        a n "end" streq a n "again" streq or a n "elif" streq or if
                            depth @ 0 == if j @ ret end
                            depth depth @ 1 - !
                        elif a n __ls_opener? a n "if" streq or if
                            depth depth @ 1 + !
                        end
                    end
                end
                j j @ 1 + !
            end
            -1
        end
    end
end

#__ls_def_ct? [* | def] -> [* | flag]
# Whether the definition is a word marked immediate or compile-only after
# its end (found once a request).
word __ls_def_ct?
    let d in
        while __ls_sem_ct @ da_len d <= do __ls_sem_ct @ 0 da_push __ls_sem_ct! end
        __ls_sem_ct @ d da_get
        dup 0 == if
            drop 1
            d 2 ll_def LD_WORD == if
                d 3 ll_def
                let f in
                    f f d 4 ll_def ll_tok_index __ls_def_end
                    let e in
                        e 0 >= if
                            f e 1 + "immediate" _ls_tok_is? f e 1 + "compile-only" _ls_tok_is? or
                            f e 2 + "immediate" _ls_tok_is? or f e 2 + "compile-only" _ls_tok_is? or
                            if drop 2 end
                        end
                    end
                end
            end
            dup __ls_sem_ct @ swap d da_set
        end
        2 ==
    end
end

#__ls_word_at? [*, file | i] -> [* | flag]
# Whether the file has a word token i.
word __ls_word_at?
    let f i in
        i 0 < i f _ll_ftoks ll_ntoks >= or if 0 ret end
        f i __ll_tok_kind LK_WORD ==
    end
end

#_ls_cut [*, addr, len | ch] -> [*, addr | len]
# The text up to its first ch (all of it without one).
word _ls_cut
    let a n ch in
        0
        with j in
            while j @ n < if a j @ + c@ ch != else 0 end do j j @ 1 + ! end
            a j @
        end
    end
end

#__ls_local? [*, locals, addr | len] -> [* | flag]
# Whether the word names one of the locals: as it is, as NAME.part or as
# NAME! .
word __ls_local?
    let sl a n in
        sl a n strlist_index_of 0 >= if 1 ret end
        sl a n 46 _ls_cut strlist_index_of 0 >= if 1 ret end
        n 1 > if a n 1 - + c@ 33 == if sl a n 1 - strlist_index_of 0 >= ret end end
        0
    end
end

#__ls_clause? [* | i] -> [* | flag]
# Whether token i of the document is the case of a match clause that names
# its fields (`[Shape.rect w h] =>`).
word __ls_clause?
    let i in
        i 0 == if 0 ret end
        0 i 1 - "[" _ls_tok_is? not if 0 ret end
        0 i 1 + "|" _ls_tok_is? if 0 ret end
        i __ls_lookup dup 0 < if drop 0 ret end
        2 ll_def LD_MEMBER != if 0 ret end
        i 1 +
        while 0 over __ls_word_at? do 1 + end
        dup i 1 + > swap 0 swap "]" _ls_tok_is? and
    end
end

#__ls_mark_form [*, flags | i] -> [* | j]
# The flags of the enum.sl form at token i (see __ls_mark_locals); the
# token its end is at + 1.
word __ls_mark_form
    let flags i in
        0 i "variant" _ls_tok_is? 0 _ll_ftoks ll_ntoks 0 i __ll_next
        let var nt j in
            flags i 8 * + ST_KEYWORD 2 + !
            flags j 8 * + ST_TYPE 2 + !
            0 j __ll_next j!
            while j nt < if 0 j "end" _ls_tok_is? not else 0 end do
                0 j __ls_word_at? if
                    var 0 j "case" _ls_tok_is? and if
                        flags j 8 * + ST_KEYWORD 2 + !
                        0 j __ll_next j!
                        j nt < if flags j 8 * + ST_VARIABLE 2 + ! end
                    elif 0 j __ll_tok_text _ll_number? if
                    else
                        flags j 8 * + var if ST_PROPERTY else ST_VARIABLE end 2 + !
                    end
                end
                0 j __ll_next j!
            end
            j 1 + nt min
        end
    end
end

#__ls_mark_locals [*] -> [* | flags]
# Per token of the document (8 bytes each), 1 where it names a local:
# a with's or let's names (to its in), a named for, upto or range's (NAME
# in), a variant's fields' a match clause names, and their uses in the
# block, the operands an :asm word declares (-1: its declaration's * and
# ->). Macro bodies are skipped. The tokens of enum.sl's forms have
# their semantic type, 2 added.
word __ls_mark_locals
    0 _ll_ftoks ll_ntoks dup 8 * 8 + halloc strlist_new 16 da_new 0 0
    with nt flags locs blk i def in
        nt @ upto flags @ swap 8 * + 0 ! end
        while i @ nt @ < do
            0 i @ __ls_word_at? if
                0 i @ __ll_tok_text
                with a n in
                    0 i @ __ll_form? if
                        flags @ i @ __ls_mark_form i swap !
                    elif i @ __ls_clause? if
                        i i @ 1 + !
                        while 0 i @ __ls_word_at? do
                            locs @ 0 i @ __ll_tok_text strlist_push locs swap !
                            flags @ i @ 8 * + 1 !
                            i i @ 1 + !
                        end
                    elif a @ n @ "with" streq a @ n @ "let" streq or if
                        blk @ locs @ strlist_len da_push blk swap !
                        i i @ 1 + !
                        while 0 i @ __ls_word_at? if 0 i @ "in" _ls_tok_is? not else 0 end do
                            locs @ 0 i @ __ll_tok_text 58 _ls_cut strlist_push locs swap !
                            flags @ i @ 8 * + 1 !
                            i i @ 1 + !
                        end
                        i i @ 1 + !
                    elif a @ n @ "for" streq a @ n @ "upto" streq or a @ n @ "range" streq or if
                        blk @ locs @ strlist_len da_push blk swap !
                        0 i @ 1 + __ls_word_at? 0 i @ 2 + "in" _ls_tok_is? and if
                            locs @ 0 i @ 1 + __ll_tok_text strlist_push locs swap !
                            flags @ i @ 1 + 8 * + 1 !
                            i i @ 3 + !
                        else
                            i i @ 1 + !
                        end
                    elif a @ n @ "macro" streq if
                        while i @ nt @ < if 0 i @ __ll_tok_kind LK_PUNCT == if 0 i @ __ll_tok_text ";" streq not else 1 end else 0 end do
                            i i @ 1 + !
                        end
                        i i @ 1 + !
                    elif a @ n @ "end" streq a @ n @ "again" streq or a @ n @ "elif" streq or if
                        blk @ da_len if blk @ da_pop let b2 v in locs @ v 2 * da_truncate locs swap ! blk b2 ! end end
                        i i @ 1 + !
                    elif a @ n @ __ls_opener? a @ n @ "if" streq or if
                        blk @ locs @ strlist_len da_push blk swap !
                        a @ n @ "word" streq a @ n @ "struct" streq or a @ n @ "cstruct" streq or a @ n @ "cunion" streq or def swap !
                        i i @ 1 + !
                    elif a @ n @ ":asm" streq if
                        # (the operands it declares)
                        0 _ll_ftoks i @ ll_asm_decl_end
                        let j in
                            j i @ - 2 - 0 max upto k in
                                i @ 2 + k +
                                let o in
                                    flags @ o 8 * + 0 __ll_ftext 0 _ll_ftoks o ll_asm_operand? if 1 else -1 end !
                                end
                            end
                            i j !
                        end
                    elif a @ n @ __ls_word_bits LW_NAMES band if
                        def 1 ! i i @ 1 + !
                    else
                        def @ if
                            def 0 !
                        elif locs @ a @ n @ __ls_local? if
                            flags @ i @ 8 * + 1 !
                        end
                        i i @ 1 + !
                    end
                end
            else
                i i @ 1 + !
            end
        end
        locs @ strlist_free blk @ da_free
        flags @
    end
end

#__ls_token_type [* | i] -> [* | type]
# The semantic type of the document's token i, or -1.
word __ls_token_type
    let i in
        __ls_sem_locals @ if
            __ls_sem_locals @ i 8 * + @
            dup 1 == if drop ST_LOCAL ret end
            dup 0 < if ret end    # (-1: none)
            dup if 2 - ret end
            drop
        end
        0 i __ll_tok_kind
        let kind in
            kind LK_COMMENT == if ST_COMMENT ret end
            kind LK_STRING == kind LK_CHAR == or if ST_STRING ret end
            kind LK_WORD != if -1 ret end
            0 i __ll_tok_text
            let a n in
                a n _ll_number? if ST_NUMBER ret end
                a n __ls_keyword? if ST_KEYWORD ret end
                i __ls_lookup
                let d in
                    d 0 < if -1 ret end
                    d 2 ll_def
                    let k in
                        k LD_MACRO == if ST_MACRO ret end
                        k LD_ASM == if ST_ASM ret end
                        k LD_WORD == __ls_sem_ct @ 0 != and if d __ls_def_ct? if ST_COMPTIME ret end end
                        k LD_CONST == k LD_GLOBAL == or if ST_VARIABLE ret end
                        k LD_STRUCT == k LD_ENUM == or if ST_TYPE ret end
                        k LD_MEMBER == if ST_VARIABLE ret end
                        k LD_FIELD == if ST_PROPERTY ret end
                        ST_FUNCTION
                    end
                end
            end
        end
    end
end

#ls_semantic_tokens [* | params] -> [* | result]
# The document's tokens on one line each, by type, encoded as LSP's
# relative five numbers.
word ls_semantic_tokens
    let p in
        json_new_array
        p lsp_param_uri __ls_analyse if
            __ls_mark_locals __ls_sem_locals!
            __ls_sem_ct @ if __ls_sem_ct @ da_clear __ls_sem_ct! else 16 da_new __ls_sem_ct! end
            0 _ll_ftoks 0 0 0
            with arr toks pl pc i in
                while i @ toks @ ll_ntoks < do
                    i @ __ls_token_type
                    let t in
                        t 0 >= if
                            0 __ll_ftext toks @ i @ toks @ i @ 0 ll_tok _ls_place
                            0 __ll_ftext toks @ i @ toks @ i @ 1 ll_tok _ls_place
                            let l1 c1 l2 c2 in
                                l1 l2 == if
                                    arr @ l1 pl @ - json_new_int json_push
                                    l1 pl @ == if c1 pc @ - else c1 end json_new_int json_push
                                    c2 c1 - json_new_int json_push t json_new_int json_push 0 json_new_int json_push drop
                                    pl l1 ! pc c1 !
                                end
                            end
                        end
                    end
                    i i @ 1 + !
                end
                __ls_sem_locals @ hfree 0 __ls_sem_locals!
                arr @
            end
        end
        let data in
            json_new_object "data" data json_set
        end
    end
end

#__ls_body_in? [*, def, line1 | line2] -> [* | flag]
# Whether the body of the document's definition has tokens on the lines
# from line1 to line2.
word __ls_body_in?
    let d l1 l2 in
        0 _ll_ftoks
        let toks in
            # (its name's line first, as the end is looked for)
            toks 0 d 4 ll_def ll_tok_index 2 ll_tok l2 > if 0 ret end
            d ll_body
            let from to in
                from to >= if 0 ret end
                toks from 2 ll_tok l2 <= toks to 1 - 2 ll_tok l1 >= and
            end
        end
    end
end

#ls_inlay_hints [* | params] -> [* | result]
# In the words of the range: the stack after the last token of each line
# of their bodies that changes it (as `l2 stack` follows it).
word ls_inlay_hints
    let p in
        json_new_array
        p lsp_param_uri __ls_analyse if
            p "range" json_get
            dup "start" json_get "line" json_get json_int swap "end" json_get "line" json_get json_int
            0 _ll_ftoks 0
            with arr l1 l2 toks d in
                while d @ ll_ndefs < do
                    d @ 3 ll_def 0 == d @ 2 ll_def LD_WORD == and if d @ l1 @ l2 @ __ls_body_in? else 0 end if
                        d @ ll_stack_rows
                        let rows in
                            0
                            while dup rows da_len < do
                                let r in
                                    rows r da_get toks @ over 2 ll_tok
                                    let k line in
                                        # (the line's last row; in the range)
                                        r 2 + rows da_len < if
                                            toks @ rows r 2 + da_get 2 ll_tok line ==
                                        else
                                            0
                                        end
                                        not line l1 @ >= and line l2 @ <= and if
                                            0 __ll_ftext toks @ k toks @ k 1 ll_tok _ls_place
                                            rows r 1 + da_get ll_stack_text
                                            let hl hc sa sn in
                                                arr @ json_new_object "position" hl hc lsp_pos json_set
                                                "label" sa sn json_new_str json_set "kind" 1 json_new_int json_set
                                                "paddingLeft" 1 json_new_bool json_set json_push arr swap !
                                                sa sn str_free
                                            end
                                        end
                                    end
                                    r 2 +
                                end
                            end
                            drop
                            rows ll_rows_free
                        end
                    end
                    d d @ 1 + !
                end
                arr @
            end
        end
    end
end

#ls_initialize [* | params] -> [* | result]
# The workspace's directory, and what the client can show.
word ls_initialize
    let p in
        p "capabilities" json_get "textDocument" json_get "codeAction" json_get "disabledSupport" json_get json_bool ls_disabled!
        p "rootUri" json_get json_str
        dup 0 == if 2drop p "workspaceFolders" json_get 0 json_at "uri" json_get json_str end
        let ra rn in
            rn if ra rn lsp_uri_to_path ls_root_n! ls_root! end
        end
        0
    end
end

#__ls_mark [*, uri | uri_len] -> [*]
# The document's diagnostics are to be made again.
word __ls_mark
    let ua un in
        ls_dirty @ ua un strlist_has? not if ls_dirty @ ua un str_copy strlist_push ls_dirty! end
    end
end

#__ls_job_of? [*, uri | uri_len] -> [* | flag]
# The compiler runs on that document.
word __ls_job_of?
    ls_job_uri @ if ls_job_uri @ ls_job_uri_n @ streq else 2drop 0 end
end

#ls_did_change [* | params] -> [*]
# The document's diagnostics, put off until the client is quiet; the
# compiler's run on its text before is ended.
word ls_did_change
    lsp_param_uri
    2dup __ls_job_of? if __ls_job_end end
    __ls_mark
    monotonic_ns ls_changed!
end

#ls_did_open [* | params] -> [*]
# A document opened or saved: its diagnostics made as soon as no message
# waits (a compiler that runs has its text already).
word ls_did_open
    lsp_param_uri
    2dup __ls_job_of? if 2drop else __ls_mark end
    0 ls_changed!
end

#ls_did_close [* | params] -> [*]
# The closed document's diagnostics cleared.
word ls_did_close
    lsp_param_uri
    let ua un in
        ua un __ls_job_of? if __ls_job_end end
        "textDocument/publishDiagnostics"
        json_new_object "uri" ua un json_new_str json_set "diagnostics" json_new_array json_set
        lsp_notify
        ls_cur_uri @ if ls_cur_uri @ ls_cur_uri_n @ ua un streq if ls_cur_uri @ ls_cur_uri_n @ str_free 0 ls_cur_uri! end end
    end
end

#__ls_next [*] -> [* | started]
# The compiler started on the first document that changed (1 when it runs).
word __ls_next
    while ls_dirty @ strlist_len 0 > do
        ls_dirty @ 0 strlist_get
        ls_dirty @ 0 da_remove drop 0 da_remove drop ls_dirty!
        2dup lsp_doc nip nip not if str_free continue end
        2dup __ls_job_start -rot str_free
        0 > if 1 ret end
        ls_job_uri @ if 0 __ls_job_done end
    end
    0
end

#__ls_settle [*] -> [*]
# Every document that changed checked, waiting for the compiler.
word __ls_settle
    begin
        ls_job_uri @ 0 == if __ls_next not if ret end end
        1
        begin
            ls_job_fd @ 1 __LS_LIMIT_MS wait_fd 0 <= if drop 0 break end
            __ls_job_read not if break end
        again
        __ls_job_done
    again
end

#ls_idle [*] -> [*]
# No message waits: the documents that changed checked, one after another,
# the client served meanwhile; all of them to their end before shutdown.
word ls_idle
    lsp_ending? if __ls_settle ret end
    ls_job_uri @ ls_dirty @ strlist_len 0 == or if ret end
    ls_changed @ if
        __LS_QUIET_MS monotonic_ns ls_changed @ - 1000000 / -
        dup 0 > if -1 swap &__ls_quiet lsp_on_wait ret end
        drop
    end
    __ls_next if ls_job_fd @ __LS_LIMIT_MS &__ls_job_ready lsp_on_wait end
end

#__ls_quiet [* | ready] -> [*]
# lsp_on_wait's handler for the pause after a change.
word __ls_quiet drop ls_idle end

#__ls_version [*] -> [*, addr | len]
# The compiler's version (the commit it is built from), or "unknown".
word __ls_version
    ls_compiler @ ls_compiler_n @ cmd_new "--version" cmd_arg 10000 cmd_timeout dup cmd_output
    let cmd oa on code in
        cmd cmd_free
        code 0 == if
            oa on trim split_ws
            let sl in
                sl strlist_len 2 >= if sl 1 strlist_get str_copy else "unknown" str_copy end
                sl strlist_free
            end
        else
            "unknown" str_copy
        end
        oa on str_free
    end
end

#ls_serve [*] -> [* | status]
# The language server, on stdin and stdout.
word ls_serve
    strlist_new ls_dirty! 16 smap_new ls_diags! 16 smap_new ls_models!
    "initialize" &ls_initialize lsp_on_request
    "textDocument/hover" &ls_hover lsp_on_request
    "textDocument/definition" &ls_definition lsp_on_request
    "textDocument/completion" &ls_completion lsp_on_request
    "textDocument/references" &ls_references lsp_on_request
    "textDocument/rename" &ls_rename lsp_on_request
    "textDocument/documentSymbol" &ls_document_symbols lsp_on_request
    "workspace/symbol" &ls_workspace_symbols lsp_on_request
    "textDocument/formatting" &ls_formatting lsp_on_request
    "textDocument/signatureHelp" &ls_signature_help lsp_on_request
    "textDocument/codeAction" &ls_code_action lsp_on_request
    "textDocument/foldingRange" &ls_folding lsp_on_request
    "textDocument/semanticTokens/full" &ls_semantic_tokens lsp_on_request
    "textDocument/inlayHint" &ls_inlay_hints lsp_on_request
    "textDocument/didOpen" &ls_did_open lsp_on_notify
    "textDocument/didChange" &ls_did_change lsp_on_notify
    "textDocument/didSave" &ls_did_open lsp_on_notify
    "textDocument/didClose" &ls_did_close lsp_on_notify
    &ls_idle lsp_on_idle
    json_new_object
    "hoverProvider" 1 json_new_bool json_set
    "definitionProvider" 1 json_new_bool json_set
    "completionProvider" json_new_object "resolveProvider" 0 json_new_bool json_set json_set
    "referencesProvider" 1 json_new_bool json_set
    "renameProvider" 1 json_new_bool json_set
    "documentSymbolProvider" 1 json_new_bool json_set
    "workspaceSymbolProvider" 1 json_new_bool json_set
    "documentFormattingProvider" 1 json_new_bool json_set
    "signatureHelpProvider" json_new_object "triggerCharacters" json_new_array " " json_new_str json_push json_set json_set
    "codeActionProvider" json_new_object "codeActionKinds" json_new_array "quickfix" json_new_str json_push "refactor.extract" json_new_str json_push json_set json_set
    "foldingRangeProvider" 1 json_new_bool json_set
    "inlayHintProvider" 1 json_new_bool json_set
    "semanticTokensProvider" json_new_object "legend" __ls_legend json_set "full" 1 json_new_bool json_set json_set
    lsp_capabilities
    "l2lsp" __ls_version lsp_server_info
    lsp_run
    __ls_job_end
end
# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

#ll_print_defs [*, path | path_len] -> [* | status]
# The definitions the analysis of the file finds, a line each: the name,
# its kind, file and line, and its effect.
word ll_print_defs
    realpath ignore 2dup file_read ignore ll_analyse
    0
    while dup ll_ndefs < do
        let d in
            d ll_def_name " " str_cat d 2 ll_def int>str str_cat " " str_cat
            ll_paths @ d 3 ll_def strlist_get path_base str_cat ":" str_cat
            d ll_def_line int>str str_cat
            " " str_cat d ll_effect str_cat puts
            d 1 +
        end
    end
    drop 0
end

#__ll_tree? [*, dir | dir_len] -> [* | flag]
# Whether the directory holds an L2 tree (its stdlib/core.sl).
word __ll_tree? "stdlib/core.sl" path_join 2dup is_file? -rot str_free end

#_ll_set_root [*] -> [*]
# The L2 tree: $L2_ROOT, else the one the executable is in (DIR/build or
# DIR/tools beside DIR/stdlib; an install's PREFIX/share/l2/tools), else
# an installed one ($XDG_DATA_HOME/l2 or ~/.local/share/l2,
# /usr/local/share/l2, /usr/share/l2); the executable's when none is.
word _ll_set_root
    "L2_ROOT" getenv if str_copy ll_root_n! ll_root! ret end
    2drop
    "/proc/self/exe" realpath ignore path_dir path_dir
    2dup __ll_tree? if ll_root_n! ll_root! ret end
    strlist_new
    "XDG_DATA_HOME" getenv if "l2" path_join else
        2drop "HOME" getenv if ".local/share/l2" path_join else 2drop "" str_copy end
    end
    strlist_push "/usr/local/share/l2" strlist_push "/usr/share/l2" strlist_push
    let ea en dirs in
        dirs strlist_len upto
            dirs swap strlist_get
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

#__ll_usage [*] -> [*]
word __ll_usage
    "usage: l2lsp [--compiler PATH] [--root DIR] [-W NAME]..." puts
    "       l2lsp --stack FILE WORD" puts
    "       l2lsp --defs FILE" puts
    "" puts
    "Without --stack or --defs: the language server, LSP on stdin and stdout." puts
    "--compiler is the compiler the diagnostics come from (DIR/selfhost/l2s, else" puts
    "l2s in PATH); --root the L2 tree whose stdlib imports resolve in ($L2_ROOT," puts
    "else the one the program is in).  --stack prints the stack after each token" puts
    "of WORD; --defs the definitions the analysis of FILE finds.  -W turns a" puts
    "warning or lint on (l2s --help lists them): -W repeated tells code that is" puts
    "there several times, with a code action that makes it a word." puts
end

#l2lsp_run [* | args] -> [* | status]
# The server's command line (a string list).
word l2lsp_run
    _ll_set_root
    0 0 0
    with args i stack defs in
        while i @ args @ strlist_len < do
            args @ i @ strlist_get
            let a n in
                a n "-h" streq a n "--help" streq or if __ll_usage 0 ret end
                i @ 1 + args @ strlist_len < if
                    a n "--compiler" streq if
                        args @ i @ 1 + strlist_get str_copy ls_compiler_n! ls_compiler! i i @ 2 + ! continue
                    end
                    a n "--root" streq if
                        args @ i @ 1 + strlist_get realpath 0 != if
                            2drop "l2lsp: no directory " args @ i @ 1 + strlist_get str_cat eputs 2 ret
                        end
                        ll_root_n! ll_root! i i @ 2 + ! continue
                    end
                    a n "-W" streq if
                        ls_lints @ dup 0 == if drop strlist_new end args @ i @ 1 + strlist_get strlist_push ls_lints!
                        i i @ 2 + ! continue
                    end
                    a n "--defs" streq if defs i @ 1 + ! i i @ 2 + ! continue end
                end
                i @ 2 + args @ strlist_len < a n "--stack" streq and if stack i @ 1 + ! i i @ 3 + ! continue end
                "l2lsp: bad argument " a n str_cat eputs __ll_usage 2 ret
            end
        end
        stack @ if args @ stack @ strlist_get args @ stack @ 1 + strlist_get ll_print_stack ret end
        defs @ if args @ defs @ strlist_get ll_print_defs ret end
        ls_compiler @ 0 == if
            ll_root @ ll_root_n @ "selfhost/l2s" path_join 2dup exists? if
                ls_compiler_n! ls_compiler!
            else
                2drop "l2s" str_copy ls_compiler_n! ls_compiler!
            end
        end
        ls_serve
    end
end

#l2lsp_main [*] -> [* | status]
# l2lsp_run on the program's arguments (after its name).
word l2lsp_main
    strlist_new 1
    with sl i in
        while i @ argc < do
            sl @ i @ arg strlist_push sl swap !
            i i @ 1 + !
        end
        sl @ l2lsp_run
    end
end
