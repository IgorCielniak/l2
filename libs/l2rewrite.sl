# l2rewrite: search and replace by structure, for `l2 rewrite`, `l2 find`
# (tools/l2rewrite.sl) and lev's :rewrite.
#
# A pattern is L2 code with holes:
#
#   dup 0 ==            these tokens, whatever is between them: a line break,
#                       more spaces, a comment
#   $x                  one token (a word, a number, a string; no word that
#                       opens, parts or ends a block)
#   $x:int              one of a kind: int float number string char literal
#                       ident (any: every one, as $x)
#   $$body              any number of whole nodes, as few as fit: a node is a
#                       token or a block with its end, a bracket with its
#                       closing one
#   $x! p.$f@           a hole can be a part of a word: what is before and
#                       after it is there too
#   $x ... $x           the same hole again: the same tokens
#   $_ $$_              a hole without a name: each its own
#   \$x                 the word $x itself
#
# What is in a string, a comment, a backtick's text or an :asm word is never
# matched into; a string is one token, `"ab" puts` a pattern as any other.
# The name a definition defines is no use of the word.  Where the pattern has
# whole blocks a match has too: `if $$a end` is not the `if ... end` that an
# elif's `if` seems to start.
#
# lrw_scan finds the places of a text, also those inside another's holes, and
# makes what each is replaced by: the replacement's tokens, and in each hole
# what it matched, as it stands in the text.  Between two tokens is what was
# between them in the text (a comment, a line break); a comment that is left
# over follows the replacement.  lrw_result is the text with them, formatted
# when the text was.

import arena.sl
import fmt.sl
import fs.sl
import smap.sl

const LRW_TOKEN 0       # a token as it is
const LRW_HOLE 1        # $x
const LRW_NODES 2       # $$x

# An element of a pattern or a replacement.
struct LrwPart
    field kind int          # LRW_
    field text ptr          # its token, or what the user calls the hole
    field textn int
    field tok int           # the token's kind (LK_)
    field pre ptr           # what is before the hole in its word, and after
    field pren int
    field suf ptr
    field sufn int
    field con ptr           # the hole's kind ("" any)
    field conn int
    field slot int          # the hole's number (-1: without a name)
    field gap ptr           # what is before it in the pattern's text
    field gapn int
end

# A pattern with its replacement.
struct Lrw
    field ar ptr            # the arena all of it is in
    field why ptr           # why it cannot be used (0: it can)
    field whyn int
    field src ptr           # the pattern's text
    field srcn int
    field pat ptr           # its elements (a dyn_arr of LrwPart*)
    field rep ptr           # the replacement's (0: only a search)
    field names ptr         # the holes' names (a strlist),
    field kinds ptr         # and what each is (LRW_HOLE or LRW_NODES)
    field whole int         # the pattern's blocks are whole
end

# A place that matches.
struct LrwPlace
    field from int          # its tokens (of __lrw_toks), the end not in it
    field to int
    field start int         # its bytes in the text
    field end int
    field line int          # where it starts, from 0 (the column in bytes)
    field col int
    field level int         # in how many other places it is
    field inside ptr        # the places in its holes (a dyn_arr)
    field els ptr           # each element's tokens and bytes (four cells)
    field slots ptr         # each hole's LrwSlot
    field text ptr          # what replaces it
    field textn int
    field off int           # not to be replaced (lrw_result)
    field open int          # its text ends in a comment
end

# What a hole matched.
struct LrwSlot
    field set int
    field kind int          # a token's kind and text
    field text ptr
    field textn int
    field from int          # the tokens of a $$x, and its bytes: with the comments
    field to int            # that are its nodes'
    field start int
    field end int
end

# (after the structs, which that file uses)
import ./l2lsp.sl
import ./l2fmt.sl

# The text searched.
global __lrw_a
global __lrw_n
global __lrw_t              # its tokens (ll_tokens')
global __lrw_toks           # those that are not comments: __LRW_CELLS each
global __lrw_ar             # the arena of its places
global __lrw_r              # what is looked for (a Lrw*)
global __lrw_places         # what lrw_scan found (a dyn_arr of LrwPlace*)
global __lrw_els            # the match being tried: LrwPlace's els and slots
global __lrw_slots
global __lrw_env            # the text that says which words open blocks,
global __lrw_env_n
global __lrw_openers        # and what lrw_opener adds to it (a strbuf, 0: nothing)
global __lrw_open           # what __lrw_make wrote last ends in a comment

const __LRW_CELLS 7
const __LRW_START 0         # a token's bytes
const __LRW_END 1
const __LRW_KIND 2          # LK_
const __LRW_BEFORE 3        # the blocks and brackets open before it, and after
const __LRW_AFTER 4
const __LRW_FLAGS 5
const __LRW_TOK 6           # its number in __lrw_t

const __LRW_ASM 1           # a token of an :asm word
const __LRW_PARTS 2         # it parts a block: else, elif, in, do, ...
const __LRW_NAME 4          # the name a definition defines

# ---------------------------------------------------------------------------
#  Tokens
# ---------------------------------------------------------------------------

#__lrw_tk [*, i:int | cell:int] -> [* | x]
word __lrw_tk swap __LRW_CELLS * + __lrw_toks @ swap da_get end

#__lrw_ntk [*] -> [* | n:int]
word __lrw_ntk __lrw_toks @ da_len __LRW_CELLS / end

#__lrw_text [* | i:int] -> [*, addr:ptr | len:int]
word __lrw_text
    let i in
        __lrw_a @ i __LRW_START __lrw_tk + i __LRW_END __lrw_tk i __LRW_START __lrw_tk -
    end
end

#__lrw_flag? [*, i:int | flag:int] -> [* | flag:flag]
word __lrw_flag? swap __LRW_FLAGS __lrw_tk band 0 != end

#__lrw_parts? [*, addr:ptr | len:int] -> [* | flag:flag]
# Whether the word stands between the parts of a block.
word __lrw_parts? "else elif in do => when catch finally" 2swap _ls_word_in? end

#__lrw_defines? [*, addr:ptr | len:int] -> [* | flag:flag]
# Whether the word after it is a name being defined.
word __lrw_defines?
    "word macro struct cstruct cunion enum bits variant const global field cfield template" 2swap _ls_word_in?
end

#__lrw_opens_in [*, addr:ptr | len:int] -> [*]
# The text to see which words open blocks of their own in, with those
# lrw_opener has added.
word __lrw_opens_in
    let a n in
        __lrw_env @ if __lrw_env @ __lrw_env_n @ str_free end
        __lrw_openers @ if __lrw_openers @ strbuf_str a n str_cat else a n str_copy end
        __lrw_env_n! __lrw_env!
    end
end

#lrw_opener [*, name:ptr | len:int] -> [*]
# The word opens a block that an `end` closes, in every pattern and text from
# now on: one the texts import (those they make block openers themselves, and
# the standard library's, are known).
word lrw_opener
    let a n in
        __lrw_openers @ dup 0 == if drop 64 strbuf_new end
        "block-opener " strbuf_append a n strbuf_append "\n" strbuf_append __lrw_openers!
    end
end

#__lrw_read [*, addr:ptr | len:int] -> [* | toks:ptr]
# The text's tokens, comments left out, each with the blocks open around it
# (l2fmt's, and brackets).
word __lrw_read
    let a n in
        a n ll_tokens __lrw_t!
        __lrw_env @ __lrw_env_n @ l2fmt_blocks_start
        __lrw_t @ ll_ntoks __LRW_CELLS * 16 + da_new
        0 0 0 0
        let out depth par asm named in
            __lrw_t @ ll_ntoks for i in
                __lrw_t @ i 4 ll_tok
                let kind in
                    kind LK_COMMENT == if continue end
                    a n __lrw_t @ i ll_text
                    let t tn in
                        depth par + 0
                        let before flags in
                            kind LK_WORD == if t tn ":asm" streq t tn ":py" streq or if 1 asm! end end
                            asm if
                                __LRW_ASM flags!
                                kind LK_ASM == if 0 asm! end
                                0 named!
                            else
                                named kind LK_WORD == and if __LRW_NAME flags! end
                                kind LK_WORD == kind LK_PUNCT == or if
                                    t tn __lrw_t @ i 2 ll_tok l2fmt_block
                                    let now in
                                        now depth == kind LK_WORD == and named not and if
                                            t tn __lrw_parts? t tn "if" streq or if __LRW_PARTS flags! end
                                        end
                                        now depth!
                                    end
                                end
                                kind LK_PUNCT == if
                                    t c@ dup '(' == swap '[' == or if par 1 + par! end
                                    t c@ dup ')' == swap ']' == or if par 1 - par! end
                                end
                                kind LK_WORD == if named not t tn __lrw_defines? and else 0 end named!
                                # (match's => opens its clause)
                                t tn "=>" streq if flags __LRW_PARTS bor flags! end
                            end
                            out __lrw_t @ i 0 ll_tok da_push __lrw_t @ i 1 ll_tok da_push kind da_push
                            before da_push depth par + da_push flags da_push i da_push out!
                        end
                    end
                end
            end
            out
        end
    end
end

# ---------------------------------------------------------------------------
#  Patterns
# ---------------------------------------------------------------------------

#__lrw_new [* | size:int] -> [* | addr:ptr]
word __lrw_new __lrw_ar @ swap arena_zalloc end

#__lrw_fail [*, r:Lrw, text:ptr | len:int] -> [*]
# The pattern cannot be used: why (the first reason stays; a heap string,
# taken).
word __lrw_fail
    let r:Lrw t tn in
        r.why@ 0 == if r.ar@ t tn arena_strdup r.whyn! r.why! end
        t tn str_free
    end
end

#__lrw_name_len [*, addr:ptr | len:int] -> [* | n:int]
# How many bytes a hole's name has at the text's start.
word __lrw_name_len
    let a n in
        0
        while dup n < if a over + c@ dup is_alnum? swap '_' == or else 0 end do 1 + end
    end
end

#__lrw_kind? [*, addr:ptr | len:int] -> [* | flag:flag]
word __lrw_kind? "any ident int float number string char literal" 2swap _ls_word_in? end

#__lrw_hole [*, r:Lrw, p:LrwPart | rep:flag] -> [*]
# A word of a pattern (rep: of a replacement) read again: a hole when it has
# a $ before a name.
word __lrw_hole
    let r:Lrw p:LrwPart rep in
        p.text@ p.textn@ 0
        let t tn at in
            t tn '$' index_of_byte at!
            at 0 < if ret end
            # (\$x: the word $x)
            t tn "\\$" contains? if
                t tn "\\$" "$" replace
                let u un in r.ar@ u un arena_strdup p.textn! p.text! u un str_free end
                ret
            end
            at 1 + tn < if t at 1 + + c@ '$' == else 0 end
            let many in
                at 1 + many +
                let from in
                    t from + tn from - __lrw_name_len
                    let n in
                        n 0 == if ret end
                        t p.pre! at p.pren!
                        many if LRW_NODES else LRW_HOLE end p.kind!
                        t from + n
                        t from n + + tn from n + -
                        let na nn s sn in
                            sn 1 > if s c@ ':' == else 0 end if
                                s 1 + sn 1 - __lrw_name_len
                                let kn in
                                    s 1 + kn __lrw_kind? not if
                                        r t tn s 1 + kn "'%s': there is no kind '%s' (any ident int float number string char literal)"
                                        sprintf __lrw_fail ret
                                    end
                                    rep if
                                        r t tn "'%s': a hole's kind belongs into the pattern" sprintf __lrw_fail ret
                                    end
                                    s 1 + p.con! kn p.conn!
                                    s 1 + kn + s! sn 1 - kn - sn!
                                end
                            end
                            s p.suf! sn p.sufn!
                            many sn at + 0 > and if
                                r t tn na nn "'%s': $$%s stands for whole tokens, not for a part of one" sprintf __lrw_fail ret
                            end
                            many p.conn@ 0 > and if
                                r t tn na nn "'%s': only a hole for one token ($%s) has a kind" sprintf __lrw_fail ret
                            end
                            s sn '$' index_of_byte 0 >= if
                                r t tn "'%s': a word has one hole at most" sprintf __lrw_fail ret
                            end
                            na nn "_" streq if
                                -1 p.slot!
                                rep if r "$_ has no name: a replacement cannot use it" str_copy __lrw_fail end
                                ret
                            end
                            r.names@ na nn strlist_index_of
                            let k in
                                k 0 < if
                                    rep if
                                        r na nn "the replacement has $%s, the pattern does not" sprintf __lrw_fail ret
                                    end
                                    r.names@ strlist_len k!
                                    r.names@ na nn strlist_push r.names!
                                    r.kinds@ p.kind@ da_push r.kinds!
                                end
                                k p.slot!
                                r.kinds@ k da_get p.kind@ != if
                                    r na nn na nn "$%s and $$%s: a hole is for one token or for several" sprintf __lrw_fail
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

#__lrw_parse [*, r:Lrw, text:ptr, len:int | rep:flag] -> [* | parts:ptr]
# The pattern's (rep: the replacement's) elements.
word __lrw_parse
    let r:Lrw a n rep in
        a n ll_tokens 16 da_new 0
        let toks out:int last in
            toks ll_ntoks for i in
                toks i 4 ll_tok a n toks i ll_text
                let kind t tn in
                    kind LK_COMMENT == if
                        r rep if "replacement" else "pattern" end t tn "a comment in the %s: '%.30s'" sprintf __lrw_fail break
                    end
                    kind LK_ASM == t tn ":asm" streq or if
                        r ":asm words are not matched" str_copy __lrw_fail break
                    end
                    kind LK_STRING == kind LK_QUOTE == or if
                        tn 2 < if 1 else t tn + 1 - c@ t c@ != end if
                            r t tn "%.30s: its closing quote is missing" sprintf __lrw_fail break
                        end
                    end
                    LrwPart.size __lrw_new
                    let p:LrwPart in
                        t p.text! tn p.textn! kind p.tok!
                        a last + p.gap! toks i 0 ll_tok last - p.gapn!
                        toks i 1 ll_tok last!
                        "" drop p.con!
                        -1 p.slot!
                        kind LK_WORD == if r p rep __lrw_hole end
                        out p da_push out!
                    end
                end
            end
            toks da_free
            out
        end
    end
end

#__lrw_blocks [*, addr:ptr, len:int | inside:flag] -> [*, open:int | whole:flag]
# How many blocks and brackets the pattern leaves open (below 0: closes),
# and whether each of its blocks is whole: as code of a definition (inside)
# or outside of one, where static-assert, private, enum open blocks.
word __lrw_blocks
    __lrw_toks @ __lrw_a @ __lrw_n @ __lrw_t @
    let a n inside toks0 a0 n0 t0 in
        inside if "word _ " else "" end a n str_cat n! a!
        a __lrw_a! n __lrw_n! a n __lrw_read __lrw_toks!
        inside if 2 else 0 end
        let first in
            1 0 0 first 0 >
            let whole last closed base in
                __lrw_ntk first - for i0 in
                    i0 first +
                    let i in
                        i __LRW_AFTER __lrw_tk base - last!
                        last 0 < if 0 whole! end
                        # (one that closes a block the pattern does not open)
                        last base + i __LRW_BEFORE __lrw_tk == i __LRW_KIND __lrw_tk dup LK_WORD == swap LK_PUNCT == or and
                        if "end again ; }" i __lrw_text _ls_word_in? if closed 1 + closed! 0 whole! end end
                        i __LRW_BEFORE __lrw_tk base == i __LRW_PARTS __lrw_flag? and if 0 whole! end
                    end
                end
                __lrw_toks @ da_free __lrw_t @ da_free a n str_free
                toks0 __lrw_toks! a0 __lrw_a! n0 __lrw_n! t0 __lrw_t!
                last closed - last 0 == whole and
            end
        end
    end
end

#lrw_compile [*, pat:ptr, pat_len:int, rep:ptr, rep_len:int | replace:flag] -> [* | r:Lrw]
# A pattern and its replacement (replace 0: only a pattern) read.  r.why@
# r.whyn@ say what is wrong with it (r.why@ 0: nothing).  Free it with
# lrw_free.
word lrw_compile
    4096 arena_new_heap
    let pa pn ra rn replace ar in
        __lrw_ar @ ar __lrw_ar!
        Lrw.size __lrw_new
        let ar0 r:Lrw in
            ar r.ar!
            ar pa pn arena_strdup pn! pa!
            ar ra rn arena_strdup rn! ra!
            strlist_new r.names! 8 da_new r.kinds!
            pa r.src! pn r.srcn!
            r pa pn 0 __lrw_parse r.pat!
            replace if r ra rn 1 __lrw_parse r.rep! end
            # (a try is that of except.sl)
            "except.sl" __lrw_opens_in
            pa pn 0 __lrw_blocks pa pn 1 __lrw_blocks
            let open whole open_in whole_in in
                r.pat@ da_len 0 == if r "the pattern is empty" str_copy __lrw_fail end
                r.why@ 0 == if
                    r.pat@ 0 da_get r.pat@ da_len 1 - r.pat@ swap da_get
                    let p:LrwPart q:LrwPart in
                        p.kind@ LRW_NODES == if
                            r p.text@ p.textn@ "%s starts the pattern: say what comes before it" sprintf __lrw_fail
                        elif q.kind@ LRW_NODES == if
                            r q.text@ q.textn@ "%s ends the pattern: say what comes after it" sprintf __lrw_fail
                        end
                    end
                end
                replace r.why@ 0 == and if
                    ra rn 0 __lrw_blocks ra rn 1 __lrw_blocks
                    let open2 whole2 open2_in whole2_in in
                        # (in neither of the two)
                        open open2 != whole whole2 not and or
                        open_in open2_in != whole_in whole2_in not and or and if
                            r "the pattern and its replacement do not open and close the same blocks" str_copy __lrw_fail
                        end
                    end
                end
            end
            ar0 __lrw_ar!
            r
        end
    end
end

#lrw_free [* | r:Lrw] -> [*]
word lrw_free
    let r:Lrw in
        r.pat@ da_free
        r.rep@ if r.rep@ da_free end
        r.names@ strlist_free r.kinds@ da_free
        r.ar@ arena_free
    end
end

# ---------------------------------------------------------------------------
#  Matching
# ---------------------------------------------------------------------------

#__lrw_int? [*, addr:ptr | len:int] -> [* | flag:flag]
word __lrw_int?
    let a n in
        a n _ll_number? not if 0 ret end
        a n parse_int nip if 1 ret end
        a n '.' index_of_byte 0 >= if 0 ret end
        a n "0x" starts_with? a n "-0x" starts_with? or if 1 ret end
        a n 'e' index_of_byte 0 < a n 'E' index_of_byte 0 < and
    end
end

#__lrw_is? [*, kind:int, addr:ptr, len:int, con:ptr | con_len:int] -> [* | flag:flag]
# Whether a token is of a hole's kind.
word __lrw_is?
    let kind a n c cn in
        cn 0 == c cn "any" streq or if 1 ret end
        c cn "string" streq if kind LK_STRING == ret end
        c cn "char" streq if kind LK_CHAR == ret end
        kind LK_WORD != if
            c cn "literal" streq if kind LK_STRING == kind LK_CHAR == or ret end
            0 ret
        end
        a n _ll_number?
        let number in
            c cn "ident" streq if number not ret end
            number not if 0 ret end
            c cn "int" streq if a n __lrw_int? ret end
            c cn "float" streq if a n __lrw_int? not ret end
            1
        end
    end
end

#__lrw_slot [* | k:int] -> [* | s:LrwSlot]
word __lrw_slot LrwSlot.size * __lrw_slots @ + end

#__lrw_same? [*, k:int, a:int | b:int] -> [* | flag:flag]
# Whether the k tokens from a on are those from b on.
word __lrw_same?
    let k a b in
        k for i in
            a i + __LRW_KIND __lrw_tk b i + __LRW_KIND __lrw_tk != if 0 ret end
            a i + __lrw_text b i + __lrw_text streq not if 0 ret end
        end
        1
    end
end

#__lrw_token? [*, p:LrwPart | i:int] -> [* | flag:flag]
# Whether token i is the pattern's, or one its hole can have (and has, when
# the hole has its value already).
word __lrw_token?
    let p:LrwPart i in
        i __LRW_ASM __lrw_flag? if 0 ret end
        i __LRW_KIND __lrw_tk i __lrw_text
        let kind t tn in
            p.kind@ LRW_TOKEN == if
                # (the * of `(*cb)(...)` is a token of its own there)
                kind p.tok@ != if kind p.tok@ + LK_WORD LK_PUNCT + != kind p.tok@ * 0 != or if 0 ret end end
                t tn p.text@ p.textn@ streq ret
            end
            kind LK_PUNCT == i __LRW_PARTS __lrw_flag? or if 0 ret end
            i __LRW_BEFORE __lrw_tk i __LRW_AFTER __lrw_tk != if 0 ret end
            p.pren@ p.sufn@ + if
                kind LK_WORD != tn p.pren@ p.sufn@ + <= or if 0 ret end
                t tn p.pre@ p.pren@ starts_with? not if 0 ret end
                t tn p.suf@ p.sufn@ ends_with? not if 0 ret end
                t p.pren@ + t! tn p.pren@ - p.sufn@ - tn!
            end
            kind t tn p.con@ p.conn@ __lrw_is? not if 0 ret end
            p.slot@ 0 < if 1 ret end
            p.slot@ __lrw_slot
            let s:LrwSlot in
                s.set@ if s.kind@ kind == s.text@ s.textn@ t tn streq and ret end
                kind s.kind! t s.text! tn s.textn!
            end
            1
        end
    end
end

#__lrw_node [*, i:int | to:int] -> [* | j:int]
# After the node that starts at token i (-1: none does before to).
word __lrw_node
    let i to in
        i to >= if -1 ret end
        i __LRW_PARTS __lrw_flag? if -1 ret end
        i __LRW_BEFORE __lrw_tk
        let level in
            i __LRW_AFTER __lrw_tk level < if -1 ret end
            i
            while dup to < if dup __LRW_AFTER __lrw_tk level > else 0 end do 1 + end
            dup to >= if drop -1 else 1 + end
        end
    end
end

#__lrw_match [*, e:int, i:int | to:int] -> [* | j:int]
# The pattern from its element e on at token i: after its last token (-1:
# it does not match).
word __lrw_match
    __lrw_r @
    let e i to r:Lrw in
        e r.pat@ da_len == if i ret end
        r.pat@ e da_get e 16 * __lrw_els @ + 0
        let p:LrwPart el:ptr first in
            el i !
            p.slot@ 0 < if 1 else p.slot@ __lrw_slot @ not end first!
            p.kind@ LRW_NODES != if
                i to >= if -1 ret end
                p i __lrw_token? not if -1 ret end
                el 8 + i 1 + !
                p.slot@ 0 >= if p.slot@ __lrw_slot 1 ! end
                e 1 + i 1 + to __lrw_match
                dup 0 < first and p.slot@ 0 >= and if p.slot@ __lrw_slot 0 ! end
                ret
            end
            first not if
                # (what it had before again)
                p.slot@ __lrw_slot
                let s:LrwSlot in
                    s.to@ s.from@ -
                    let k in
                        i k + to > if -1 ret end
                        k s.from@ i __lrw_same? not if -1 ret end
                        el 8 + i k + !
                        e 1 + i k + to __lrw_match ret
                    end
                end
            end
            i
            let j in
                begin
                    el 8 + j !
                    p.slot@ 0 >= if
                        p.slot@ __lrw_slot
                        let s:LrwSlot in 1 s.set! i s.from! j s.to! end
                    end
                    e 1 + j to __lrw_match
                    dup 0 >= if ret end
                    drop
                    j to __lrw_node j!
                    j 0 < if break end
                again
                p.slot@ 0 >= if p.slot@ __lrw_slot 0 ! end
                -1
            end
        end
    end
end

#__lrw_whole? [*, i:int | j:int] -> [* | flag:flag]
# Whether the tokens from i up to j are whole nodes.
word __lrw_whole?
    let i j in
        while i j < do
            i j __lrw_node i!
            i 0 < if 0 ret end
        end
        1
    end
end

# ---------------------------------------------------------------------------
#  Places
# ---------------------------------------------------------------------------

#__lrw_slice [*, sb:ptr, pl:LrwPlace | s:LrwSlot] -> [* | sb:ptr]
# The text of a hole's nodes, the places in them replaced.
word __lrw_slice
    let sb pl:LrwPlace s:LrwSlot in
        s.start@ 0
        let pos open in
            pl.inside@ da_len for k in
                pl.inside@ k da_get
                let q:LrwPlace in
                    q.from@ s.from@ >= q.to@ s.to@ <= and if
                        sb __lrw_a @ pos + q.start@ pos - strbuf_append q.text@ q.textn@ strbuf_append drop
                        q.end@ pos! q.open@ open!
                    end
                end
            end
            sb __lrw_a @ pos + s.end@ pos - strbuf_append
            # (its last comment, or that of a place it ends with)
            s.end@ s.to@ 1 - __LRW_END __lrw_tk > pos s.end@ == open and or __lrw_open!
        end
    end
end

#__lrw_bounds [* | pl:LrwPlace] -> [*]
# The bytes of each element.  A comment on a line of its own before a hole's
# nodes is theirs; so is one after them on their last line, or before the
# word that ends their block.
word __lrw_bounds
    __lrw_r @
    let pl:LrwPlace r:Lrw in
        r.pat@ da_len for e in
            pl.els@ e 32 * + r.pat@ e da_get
            let el:ptr p:LrwPart in
                el @ el 8 + @
                let f t in
                    f t >= if continue end
                    f __LRW_START __lrw_tk t 1 - __LRW_END __lrw_tk
                    let from to in
                        p.kind@ LRW_NODES == if
                            f 1 - __LRW_END __lrw_tk
                            let g in
                                __lrw_a @ g + from g - 10 index_of_byte
                                let l in
                                    l 0 >= if
                                        __lrw_a @ g + l + from g - l - '#' index_of_byte
                                        dup 0 >= if g + l + from! else drop end
                                    end
                                end
                            end
                            t __LRW_START __lrw_tk
                            t __LRW_PARTS __lrw_flag? t __LRW_AFTER __lrw_tk t __LRW_BEFORE __lrw_tk < or
                            let g all in
                                to
                                let at in
                                    while at g < do
                                        __lrw_a @ at + c@
                                        let c in
                                            c 10 == all not and if break end
                                            c '#' == if
                                                at __lrw_a @ at + g at - 10 index_of_byte + at!
                                                at to!
                                            else at 1 + at! end
                                        end
                                    end
                                end
                            end
                            p.slot@ 0 >= if
                                pl.slots@ p.slot@ LrwSlot.size * +
                                let s:LrwSlot in s.from@ f == if from s.start! to s.end! end end
                            end
                        end
                        el 16 + from ! el 24 + to !
                    end
                end
            end
        end
    end
end

#__lrw_equal? [*, p:LrwPart | q:LrwPart] -> [* | flag:flag]
# Whether an element of the pattern and one of the replacement are the same.
word __lrw_equal?
    let p:LrwPart q:LrwPart in
        p.kind@ q.kind@ != p.tok@ q.tok@ != or if 0 ret end
        p.kind@ LRW_TOKEN == if p.text@ p.textn@ q.text@ q.textn@ streq ret end
        p.slot@ q.slot@ != p.slot@ 0 < or if 0 ret end
        p.pre@ p.pren@ q.pre@ q.pren@ streq p.suf@ p.sufn@ q.suf@ q.sufn@ streq and
    end
end

# A replacement being made: which elements of the pattern matched something,
# and which of the replacement are there.
struct LrwMake
    field np int
    field ps ptr            # the pattern's elements that have tokens
    field nq int
    field qs ptr            # the replacement's
    field to_p ptr          # for each of these the one of the pattern it is (-1: new)
    field used ptr          # the pattern's gaps (k: between k and k + 1) that are used
end

#__lrw_align [* | m:LrwMake] -> [*]
# Which of the replacement's elements are elements of the pattern: the
# longest common subsequence, tokens counting more than holes.
word __lrw_align
    __lrw_r @
    let m:LrwMake r:Lrw in
        m.np@ m.nq@ m.nq@ 1 +
        let np nq w in
            np 1 + w * 8 * __lrw_new
            let tab in
                np for i0 in
                    np 1 - i0 -
                    let i in
                        nq for j0 in
                            nq 1 - j0 -
                            let j in
                                tab i 1 + w * j + 8 * + @ tab i w * j + 1 + 8 * + @ max
                                r.pat@ m.ps@ i 8 * + @ da_get r.rep@ m.qs@ j 8 * + @ da_get
                                let best p:LrwPart q in
                                    p q __lrw_equal? if
                                        tab i 1 + w * j + 1 + 8 * + @ p.kind@ LRW_TOKEN == if 3 else 2 end + best max best!
                                    end
                                    tab i w * j + 8 * + best !
                                end
                            end
                        end
                    end
                end
                0 0
                let i j in
                    while i np < j nq < and do
                        tab i w * j + 8 * + @
                        let v in
                            v tab i 1 + w * j + 8 * + @ == if i 1 + i! continue end
                            v tab i w * j + 1 + 8 * + @ == if m.to_p@ j 8 * + -1 ! j 1 + j! continue end
                            m.to_p@ j 8 * + i ! i 1 + i! j 1 + j!
                        end
                    end
                    while j nq < do m.to_p@ j 8 * + -1 ! j 1 + j! end
                end
            end
        end
    end
end

#__lrw_gap [*, pl:LrwPlace, m:LrwMake | k:int] -> [*, addr:ptr | len:int]
# The text between element k of those that have tokens and the next.
word __lrw_gap
    let pl:LrwPlace m:LrwMake k in
        pl.els@ m.ps@ k 8 * + @ 32 * + 24 + @
        pl.els@ m.ps@ k 1 + 8 * + @ 32 * + 16 + @
        let from to in __lrw_a @ from + to from - end
    end
end

#__lrw_indent [* | pos:int] -> [*, addr:ptr | len:int]
# The blanks the line of that place starts with.
word __lrw_indent
    let pos in
        pos
        while dup 0 > if __lrw_a @ over + 1 - c@ 10 != else 0 end do 1 - end
        dup
        while dup pos < if __lrw_a @ over + c@ dup 32 == swap 9 == or else 0 end do 1 + end
        over - swap __lrw_a @ + swap
    end
end

#__lrw_newline [*, sb:ptr | pl:LrwPlace] -> [* | sb:ptr]
# A new line, as far in as the line the place starts on.
word __lrw_newline let sb pl:LrwPlace in sb 10 strbuf_append_char pl.start@ __lrw_indent strbuf_append end end

#__lrw_put_gap [*, sb:ptr, pl:LrwPlace, gap:ptr | gap_len:int] -> [* | sb:ptr]
# What is between two elements; a line break when it has none and what is
# before it ends in a comment.
word __lrw_put_gap
    let sb pl:LrwPlace g gn in
        __lrw_open @ if g gn 10 index_of_byte 0 < else 0 end if sb pl __lrw_newline ret end
        sb g gn strbuf_append
    end
end

#__lrw_before [*, sb:ptr, pl:LrwPlace, m:LrwMake | j:int] -> [* | sb:ptr]
# What goes between the replacement's elements j - 1 and j.
word __lrw_before
    __lrw_r @
    let sb pl:LrwPlace m:LrwMake j r:Lrw in
        m.to_p@ j 8 * + @ m.to_p@ j 1 - 8 * + @ -1
        let p prev k in
            p 0 > if m.used@ p 1 - 8 * + @ not if p 1 - k! end end
            k 0 < prev 0 >= and if prev 1 + m.np@ < if m.used@ prev 8 * + @ not if prev k! end end end
            # (a line break the replacement has and the pattern has not is meant)
            r.rep@ m.qs@ j 8 * + @ da_get
            let q:LrwPart in q.gap@ q.gapn@ 10 index_of_byte 0 >= end
            p 0 > and if
                r.pat@ m.ps@ p 8 * + @ da_get
                let o:LrwPart in
                    o.gap@ o.gapn@ 10 index_of_byte 0 < if
                        pl m p 1 - __lrw_gap 10 index_of_byte 0 < if m.used@ p 1 - 8 * + 1 ! sb pl __lrw_newline ret end
                    end
                end
            end
            k 0 >= if
                pl m k __lrw_gap
                let g gn in
                    # (nothing, and the two are not the neighbours they were: a space)
                    gn 0 > prev k == p k 1 + == and or if
                        m.used@ k 8 * + 1 !
                        sb pl g gn __lrw_put_gap ret
                    end
                end
            end
            r.rep@ m.qs@ j 8 * + @ da_get
            let q:LrwPart in
                q.gap@ q.gapn@ 10 index_of_byte 0 >= if sb pl __lrw_newline ret end
                # (a hole that matched nothing was between them: a space)
                q.gapn@ 0 == if m.qs@ j 8 * + @ m.qs@ j 1 - 8 * + @ 1 + != else 0 end if sb pl " " __lrw_put_gap ret end
                sb pl q.gap@ q.gapn@ __lrw_put_gap
            end
        end
    end
end

#__lrw_left [*, sb:ptr, pl:LrwPlace | m:LrwMake] -> [* | sb:ptr]
# The comments of the gaps that are not used, after the replacement.
word __lrw_left
    let sb pl:LrwPlace m:LrwMake in
        m.np@ 1 - 0 max for k in
            m.used@ k 8 * + @ not if
                pl m k __lrw_gap lines
                let ls in
                    ls strlist_len for l in
                        ls l strlist_get trim
                        let c cn in
                            cn if
                                __lrw_open @ if sb pl __lrw_newline drop
                                elif sb strbuf_len if sb "  " strbuf_append drop end
                                sb c cn strbuf_append drop
                                1 __lrw_open!
                            end
                        end
                    end
                    ls strlist_free
                end
            end
        end
        __lrw_open @ if
            # (what comes after it on the line goes on the next)
            pl.end@
            while dup __lrw_n @ < if __lrw_a @ over + c@ dup 32 == swap 9 == or else 0 end do 1 + end
            dup __lrw_n @ < if __lrw_a @ swap + c@ 10 != else drop 0 end if
                sb pl __lrw_newline drop 0 __lrw_open!
            end
        end
        sb
    end
end

#__lrw_make [* | pl:LrwPlace] -> [*]
# What replaces the place.
word __lrw_make
    __lrw_r @ LrwMake.size __lrw_new
    let pl:LrwPlace r:Lrw m:LrwMake in
        r.pat@ da_len 8 * 8 + __lrw_new m.ps!
        r.pat@ da_len 8 * 8 + __lrw_new m.used!
        r.rep@ da_len 8 * 8 + __lrw_new m.qs!
        r.rep@ da_len 8 * 8 + __lrw_new m.to_p!
        r.pat@ da_len for k in
            pl.els@ k 32 * + dup 8 + @ swap @ > if m.ps@ m.np@ 8 * + k ! m.np@ 1 + m.np! end
        end
        r.rep@ da_len for k in
            r.rep@ k da_get
            let q:LrwPart in
                q.kind@ LRW_NODES == if
                    pl.slots@ q.slot@ LrwSlot.size * +
                    let s:LrwSlot in s.to@ s.from@ > end
                else 1 end
                if m.qs@ m.nq@ 8 * + k ! m.nq@ 1 + m.nq! end
            end
        end
        m __lrw_align
        64 strbuf_new 0 __lrw_open!
        let sb in
            m.nq@ for j in
                r.rep@ m.qs@ j 8 * + @ da_get
                let q:LrwPart in
                    # (nodes that start with a comment: on a line of their own)
                    q.kind@ LRW_NODES == if
                        pl.slots@ q.slot@ LrwSlot.size * +
                        let s:LrwSlot in __lrw_a @ s.start@ + c@ '#' == if 1 __lrw_open! end end
                    end
                    j if sb pl m j __lrw_before drop end
                    0 __lrw_open!
                    q.kind@ LRW_TOKEN == if
                        sb q.text@ q.textn@ strbuf_append drop
                    else
                        pl.slots@ q.slot@ LrwSlot.size * +
                        let s:LrwSlot in
                            q.kind@ LRW_NODES == if
                                sb pl s __lrw_slice drop
                            else
                                sb q.pre@ q.pren@ strbuf_append s.text@ s.textn@ strbuf_append q.suf@ q.sufn@ strbuf_append drop
                            end
                        end
                    end
                end
            end
            sb pl m __lrw_left drop
            __lrw_open @ pl.open!
            __lrw_ar @ sb strbuf_str arena_strdup pl.textn! pl.text!
            sb strbuf_free
        end
    end
end

#__lrw_range [*, from:int, to:int, level:int | into:ptr] -> [* | into:ptr]
# The places from token from up to to, added to the list.
word __lrw_range
    __lrw_r @
    let i to level into:ptr r:Lrw in
        while i to < do
            i __LRW_NAME __lrw_flag? if i 1 + i! continue end
            # (the first element alone first: most tokens stop there)
            __lrw_slots @ r.names@ strlist_len LrwSlot.size * memzero
            0 i to __lrw_match
            let j in
                j 0 < if i 1 + i! continue end
                r.whole@ if i j __lrw_whole? not if i 1 + i! continue end end
                LrwPlace.size __lrw_new
                let pl:LrwPlace in
                    i pl.from! j pl.to!
                    i __LRW_START __lrw_tk pl.start! j 1 - __LRW_END __lrw_tk pl.end!
                    __lrw_t @ i __LRW_TOK __lrw_tk 2 ll_tok pl.line!
                    __lrw_t @ i __LRW_TOK __lrw_tk 3 ll_tok pl.col!
                    level pl.level! 4 da_new pl.inside!
                    r.pat@ da_len 32 * __lrw_new pl.els!
                    r.pat@ da_len for e in pl.els@ e 32 * + __lrw_els @ e 16 * + 16 memcpy 2drop end
                    r.names@ strlist_len LrwSlot.size * 8 + __lrw_new pl.slots!
                    pl.slots@ __lrw_slots @ r.names@ strlist_len LrwSlot.size * memcpy 2drop
                    __lrw_places @ pl da_push __lrw_places!
                    into pl da_push into!
                    r.pat@ da_len for e in
                        r.pat@ e da_get
                        let p:LrwPart in
                            p.kind@ LRW_NODES == if
                                pl.els@ e 32 * + @ pl.els@ e 32 * + 8 + @ level 1 + pl.inside@ __lrw_range pl.inside!
                            end
                        end
                    end
                    r.rep@ if pl __lrw_bounds pl __lrw_make end
                end
                j i!
            end
        end
        into
    end
end

#lrw_scan_free [*] -> [*]
# What lrw_scan holds of the last text.
word lrw_scan_free
    __lrw_places @ 0 == if ret end
    __lrw_places @ da_len for i in
        __lrw_places @ i da_get
        let pl:LrwPlace in pl.inside@ da_free end
    end
    __lrw_places @ da_free __lrw_toks @ da_free __lrw_t @ da_free __lrw_ar @ arena_free
    0 __lrw_places! 0 __lrw_toks! 0 __lrw_t! 0 __lrw_ar!
end

#lrw_may? [*, r:Lrw, text:ptr | len:int] -> [* | flag:flag]
# Whether the text has every word of the pattern: without a look at its
# tokens, so that a search passes over most files.
word lrw_may?
    let r:Lrw a n in
        r.pat@ da_len for i in
            r.pat@ i da_get
            let p:LrwPart in
                p.kind@ LRW_TOKEN == if p.text@ p.textn@ else p.pre@ p.pren@ end
                let t tn in tn if a n t tn contains? not if 0 ret end end end
            end
        end
        1
    end
end

#lrw_scan [*, r:Lrw, text:ptr, len:int, in:ptr | in_len:int] -> [* | places:ptr]
# The places of the text the pattern matches, in order, each before those
# in its holes (a dyn_arr of LrwPlace*, this file's until the next lrw_scan;
# the text has to stay as long).  With a name only those in the definitions
# of it.
word lrw_scan
    lrw_scan_free
    let r:Lrw a n da dn in
        a __lrw_a! n __lrw_n! r __lrw_r!
        65536 arena_new_heap __lrw_ar!
        16 da_new __lrw_places!
        a n __lrw_opens_in
        r.src@ r.srcn@ 0 __lrw_blocks nip r.src@ r.srcn@ 1 __lrw_blocks nip and r.whole!
        a n __lrw_read __lrw_toks!
        r.pat@ da_len 16 * __lrw_new __lrw_els!
        r.names@ strlist_len LrwSlot.size * 8 + __lrw_new __lrw_slots!
        dn 0 == if
            0 __lrw_ntk 0 16 da_new __lrw_range da_free
        else
            __lrw_ntk for i in
                i __LRW_NAME __lrw_flag? if i __lrw_text da dn streq else 0 end if
                    i 1 - __lrw_ntk __lrw_node
                    let j in j 0 > if i 1 - j 0 16 da_new __lrw_range da_free end end
                end
            end
        end
        __lrw_places @
    end
end

#lrw_defines? [*, text:ptr, len:int, name:ptr | name_len:int] -> [* | flag:flag]
# Whether the text defines the name.  (What lrw_scan found before is gone.)
word lrw_defines?
    let a n da dn in
        a n da dn contains? not if 0 ret end
        lrw_scan_free
        a __lrw_a! n __lrw_n! a n __lrw_opens_in a n __lrw_read __lrw_toks!
        0
        __lrw_ntk for i in
            i __LRW_NAME __lrw_flag? if i __lrw_text da dn streq if drop 1 break end end
        end
        __lrw_toks @ da_free __lrw_t @ da_free 0 __lrw_toks! 0 __lrw_t!
    end
end

#lrw_changes? [* | pl:LrwPlace] -> [* | flag:flag]
# Whether replacing the place changes the text (one in another place's hole
# is replaced with that).
word lrw_changes?
    let pl:LrwPlace in
        pl.level@ if 0 ret end
        __lrw_a @ pl.start@ + pl.end@ pl.start@ - pl.text@ pl.textn@ streq not
    end
end

#__lrw_removed [*, sb:ptr | pos:int] -> [* | pos:int]
# After a place replaced by nothing: the blanks next to it go too, and its
# line when nothing else is on it.
word __lrw_removed
    let sb pos in
        while pos __lrw_n @ < if __lrw_a @ pos + c@ dup 32 == swap 9 == or else 0 end do pos 1 + pos! end
        pos __lrw_n @ < if __lrw_a @ pos + c@ 10 == else 1 end
        let last in
            last not if pos ret end
            while sb strbuf_len if sb strbuf_data sb strbuf_len + 1 - c@ dup 32 == swap 9 == or else 0 end do
                sb sb strbuf_len 1 - strbuf_truncate drop
            end
            sb strbuf_len if sb strbuf_data sb strbuf_len + 1 - c@ 10 == else 1 end
            pos __lrw_n @ < and if pos 1 + else pos end
        end
    end
end

#lrw_outer [*] -> [* | n:int]
# How many of the last lrw_scan's places are not in another and change the
# text.
word lrw_outer
    0
    __lrw_places @ da_len for i in
        __lrw_places @ i da_get
        let pl:LrwPlace in pl lrw_changes? pl.off@ not and if 1 + end end
    end
end

#lrw_result [*] -> [*, addr:ptr | len:int]
# The text of the last lrw_scan with its places replaced (but for those
# whose off field is set), as a new string: formatted, when the text was.
word lrw_result
    __lrw_n @ 64 + strbuf_new 0
    let sb pos in
        __lrw_places @ da_len for i in
            __lrw_places @ i da_get
            let pl:LrwPlace in
                pl lrw_changes? pl.off@ not and if
                    sb __lrw_a @ pos + pl.start@ pos - strbuf_append pl.text@ pl.textn@ strbuf_append drop
                    pl.end@ pos!
                    pl.textn@ 0 == if sb pos __lrw_removed pos! end
                end
            end
        end
        pos 0 == if sb strbuf_free __lrw_a @ __lrw_n @ str_copy ret end
        sb __lrw_a @ pos + __lrw_n @ pos - strbuf_append drop
        sb strbuf_detach
    end
    __lrw_a @ __lrw_n @ l2fmt_format
    let t tn f fn in
        f fn __lrw_a @ __lrw_n @ streq f fn str_free if
            t tn l2fmt_format t tn str_free
        else t tn end
    end
end

# ---------------------------------------------------------------------------
#  Files
# ---------------------------------------------------------------------------

#__lrw_add_file [*, files:ptr, seen:ptr, path:ptr | len:int] -> [* | files:ptr]
# The file, once however it is named (seen: the real paths).
word __lrw_add_file
    let files seen p n in
        p n realpath
        let r rn res in
            res not if
                seen r rn smap_has? nip not if
                    seen r rn 1 smap_set drop
                    files p n str_copy strlist_push files!
                end
            end
            r rn str_free
        end
        files
    end
end

#__lrw_add_dir [*, files:ptr, seen:ptr, dir:ptr | len:int] -> [* | files:ptr]
# The *.sl files under the directory, in order; not in one that starts with
# a dot, in build or node_modules, and no symbolic link to a directory.
word __lrw_add_dir
    let files seen d dn in
        d dn listdir
        let dl in
            dl 0 < if files ret end
            dl dl_len for i in
                dl i dl_name
                let na nn in
                    na c@ '.' == if continue end
                    d dn "." streq if na nn str_copy else d dn na nn path_join end
                    let p pn in
                        p pn is_dir? if
                            na nn "build" streq na nn "node_modules" streq or p pn is_symlink? or not if
                                files seen p pn __lrw_add_dir files!
                            end
                        elif na nn ".sl" ends_with? if
                            files seen p pn __lrw_add_file files!
                        end
                        p pn str_free
                    end
                end
            end
            dl dl_free
        end
        files
    end
end

#lrw_files [* | paths:ptr] -> [*, files:ptr | missing:int]
# The files named (a strlist) and the *.sl files under the directories named
# (a new strlist of heap strings), and which of the names is nothing there
# is (-1: each is something).
word lrw_files
    64 smap_new strlist_new -1
    let paths seen files missing in
        paths strlist_len for i in
            paths i strlist_get
            let p n in
                p n is_dir? if files seen p n __lrw_add_dir files!
                elif p n exists? if files seen p n __lrw_add_file files!
                else i missing! end
            end
        end
        seen smap_free
        files missing
    end
end
