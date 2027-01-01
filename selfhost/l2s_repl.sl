# Of l2s.sl, the compiler: --repl: a prompt that runs each line as compile-time code.

import live_client.sl only live_send

# ---- The records of the parts below

# --repl's session (rp).
struct ReplSession
    field imports CtList*     # its import lines, the files loaded and the
    field loads CtList*       # definitions typed (strings)
    field defs CtList*
    field editor StrRec*
    field colors int        # its output has colours
    field line ptr          # the line editor
    field dir ptr           # the temp directory, and in it the session's source
    field path ptr          # file (C strings)
    field autostack int     # the stack is shown after each line
    field told int          # it was told that values stay on the stack (not on a terminal: no need)
    field pid int           # the program the definitions go to (:attach; 0: none)
    field note StrRec*      # comment lines just typed, for the definition after them (0: none)
end

# What a process of the session leaves to the one that goes on at a mark, or
# starts the session again (rp-back; shared, 0: no mark was made yet).
struct ReplBack
    field act int           # 0 nothing, 1 the session goes on at the mark, 2 it starts again
    field level int         # the mark's, from 1
    field defs int          # how many definitions, imports and files are forgotten,
    field imports int
    field loads int
    field sent int          # and texts that went to running programs, which stay
    field autostack int     # the settings, which stay: ReplSession's
    field pid int
    field editor_len int    # then the texts' lengths: the editor, for 2 the variable
    field var_len int       # and its value (rp-restart), the lines typed since the mark
    field value_len int     # (each with a newline)
    field lines_len int
end

# A mark (:mark), known to the processes made after it; the one that made it
# waits there, with the session as it was.
struct ReplMark
    field prev ReplMark*    # the one before it (0: none)
    field level int
    field name StrRec*
    field defs int          # the session's counts then: rp-defs-n and the others,
    field imports int
    field loads int
    field sent int
    field lines int         # and the history's lines
end

# An extern's declaration, read by the REPL (rp-extern).
struct ExternLine
    field kind int          # 0 not one, 1 a C declaration, 2 counts
    field result ptr        # 1: the result's type and the parameters
    field result_len int
    field params ptr
    field params_len int
    field ins int           # 2: the counts
    field outs int
end

# Text to stdout.
[*, a:ptr | n:int] -> [*]
word out-text
    let a n in 1 a n write-all end
end

# The word opens a definition or a block (depth up one) or ends one
# (down one).
[*, ta:ptr, tn:int | depth:int] -> [* | depth:int]
word repl-depth-word
    let ta tn depth in
        ta tn "word" s= ta tn "{" s= or if depth 1 + ret end
        ta tn role-of match
            [ROLE_CHAINIF] => depth 1 + ret
            # (a library's: foreach; not one that makes a definition: repl-form?)
            [ROLE_OPENS] => ta tn form-of nip 0 == if depth 1 + ret end
            [ROLE_CLOSES | ROLE_CHAIN] => depth 1 - ret
            [_] =>
        end
        ta tn "}" s=
        if depth 1 - else depth end
    end
end

# The word starts its line, its place i, and defines a block word or a modifier: where
# that ends, its `;` (n: it goes on; -1: it is no such definition).
[*, text:ptr, n:int, i:int | len:int] -> [* | end:int]
word repl-block-def
    let a n i m in
        a i + m "block-word" s= a i + m "modifier-word" s= or not if -1 ret end
        i while dup 0 > and-if dup 1 - a + u8@ '\n' != end do
            1 - dup a + u8@ is? [' ' | '\t'] not if drop -1 ret end
        end drop
        i m + while dup n < and-if dup a + u8@ ';' != end do
            dup a + u8@ '#' == if while dup n < and-if dup a + u8@ '\n' != end do 1 + end else 1 + end
        end
    end
end

# The word starts its line and a form that goes on to an end: a static-assert
# (after a condition it is the built-in), or a struct, enum or template with
# its name after it.
[*, text:ptr, end:ptr, a:ptr | n:int] -> [* | bool]
word repl-form?
    let t e a n in
        a n "static-assert" s= not if
            a n "struct" s= a n "cstruct" s= or a n "cunion" s= or a n "enum" s= or
            a n "bits" s= or a n "variant" s= or a n "template" s= or a n "private" s= or
            a n bo-find 0 >= if a n form-of nip 0 != or end not if 0 ret end
            a n + e < and-if a n + u8@ is? [' ' | '\t'] a n "private" s= or end not if 0 ret end
        end
        while a t > and-if a 1 - u8@ '\n' != end do
            -1 a+!
            a u8@ ' ' == a u8@ '\t' == or not if 0 ret end
        end
        1
    end
end

# The definitions and blocks the text leaves open.
[*, a:ptr | n:int] -> [* | depth:int]
word repl-depth
    0 0 0
    let a n depth ts i in
        while i n <= do
            i n < if a i + u8@ else 0 end
            let c in
                # (as the tokenizer reads it: a quote or a # ends the word
                # before it; a string or a character literal runs to its
                # unescaped closing quote, a comment to the line's end)
                c is? [0 | ' ' | '\n' | '\t' | '\r' | '"' | '\'' | '#'] if
                    i ts > if
                        a n ts i ts - repl-block-def let to in
                            to 0 >= if
                                to n >= if depth 1 + ret end
                                to i! to 1 + ts! 1 i+! continue
                            end
                        end
                        a ts + i ts - depth repl-depth-word depth!
                    end
                    a a n + a ts + i ts - repl-form? if 1 depth+! end
                    c is? ['"' | '\''] if
                        1 i+!
                        while i n < and-if a i + u8@ c != end do
                            a i + u8@ '\\' == i 1 + n < and if 1 i+! end
                            1 i+!
                        end
                    end
                    c '#' == if
                        while i n < and-if a i + u8@ '\n' != end do 1 i+! end
                    end
                    i 1 + ts!
                end
            end
            1 i+!
        end
        depth
    end
end

# The line defines the
# name with the keyword (a space, a tab, a carriage return or the line's
# end after it).
[*, line-a:ptr, line-n:int, key-a:ptr, key-n:int, name-a:ptr | name-n:int] -> [* | bool]
word def-line?
    let la ll ka kn wa wn in
        ll kn wn + < if 0 ret end
        la kn ka kn s= not if 0 ret end
        la kn + wn wa wn s= not if 0 ret end
        ll kn wn + == if 1 ret end
        la kn wn + + u8@ is? [' ' | '\t' | '\r']
    end
end

# The line defines the name: its word, inline word, :asm, inline
# :asm, macro, const or variable line, at its start, or its extern line
# (extern NAME ..., extern RET NAME(...) or extern RET (*NAME)(...)).
[*, line-a:ptr, line-n:int, name-a:ptr | name-n:int] -> [* | bool]
word line-defines?
    let la ll wa wn in
        la ll "inline word " wa wn def-line? if 1 ret end
        la ll "word " wa wn def-line? if 1 ret end
        la ll ":asm " wa wn def-line? if 1 ret end
        la ll "inline :asm " wa wn def-line? if 1 ret end
        la ll "macro " wa wn def-line? if 1 ret end
        la ll "const " wa wn def-line? if 1 ret end
        la ll "variable " wa wn def-line? if 1 ret end
        la ll "extern " wa wn def-line? if 1 ret end
        ll 7 > and-if la 7 "extern " s= end if
            7
            let i in
                while i wn + ll < do
                    la i + 1 - u8@ is? [' ' | '*']
                    and-if la i + wn wa wn s= end
                    # (NAME(, or a function pointer's *NAME)( )
                    and-if la i + wn + ll i - wn - dup 0 > if 2dup "(" starts_with? -rot ")(" starts_with? or else 2drop 0 end end
                    if 1 ret end
                    1 i+!
                end
            end
        end
        0
    end
end

# Where the stdlib defines the word (line-defines?; 0 0:
# nowhere).
[*, name-a:ptr | name-n:int] -> [*, path:ptr | line:int]
word repl-find
    0 0
    let wa wn rp rl in
        1 incs entry dup Text.at@ swap Text.len@
        list-make
        let da dn files:CtList in
            dn ct-alloc
            let p in
                da p dn 1 - copy-bytes
                p dn + 1 - 0 u8!
                p files sl-files
            end
            files sort-strings
            files.count@ for
                rp 0 == if
                    files files.count@ r@ - list-text drop
                    let path in
                        path file-read 0 0
                        let ta tn i ln in
                            while i tn < rp 0 == and do
                                i
                                while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
                                let e in
                                    1 ln+!
                                    ta i + e i - wa wn line-defines? if path rp! ln rl! end
                                    e 1 + i!
                                end
                            end
                        end
                    end
                end
            end
        end
        rp rl
    end
end

# ---- --repl: the session ---------------------------------------------------
#
# The session's record is rp's ReplSession.

# A colour's code to stdout when the colours are on.
[*, code:ptr | n:int] -> [*]
word rp-c
    rp @ ReplSession.colors@ if out-text else 2drop end
end

# A line in a colour.
[*, code:ptr, n:int, text:ptr | tn:int] -> [*]
word rp-say
    let ca cn ta tn in
        ca cn rp-c ta tn out-text "\e[0m" rp-c "\n" out-text
    end
end

# A colour's code to the text builder when the colours are on.
[*, code:ptr | n:int] -> [*]
word tb-rp-c
    rp @ ReplSession.colors@ if tb-append else 2drop end
end

# The cell as an unsigned number.
[* | n:int] -> [*]
word tb-rp-udec
    dup 0 < if
        dup 1 shr 5 /
        let n q in
            q tb-rp-udec
            n q 10 * - '0' + tb-byte
        end
        ret
    end
    tb-udec
end

# The cell in hex (unsigned).
[* | n:int] -> [*]
word tb-rp-uhex
    dup 4 shr dup if tb-rp-uhex else drop end
    15 band hex_char tb-byte
end

# A string added to the list.
[*, list:CtList, a:ptr | n:int] -> [*]
word rp-push
    ct-str 1 swap list-push
end

# The session's source: its imports, the files loaded and the definitions
# typed.
[*] -> [*, a:ptr | n:int]
word rp-source
    ct-tb-n @ 1
    let s first in
        3 for
            rp @ 3 r@ - 8 * + @
            let l in
                l @ for
                    first not if '\n' tb-byte end
                    0 first!
                    l l @ r@ - list-text tb-append
                end
            end
        end
        '\n' tb-byte
        s tb-take str-text
    end
end

# The text's first token (after the effect above a word).
[*, a:ptr | n:int] -> [*, a:ptr | n:int]
word rp-first-token
    rp-past-effect
    let a n in
        0
        while dup n < and-if a over + u8@ is? [' ' | '\t' | '\r' | '\n'] end do 1 + end
        dup
        while dup n < and-if a over + u8@ is? [' ' | '\t' | '\r' | '\n'] not end do 1 + end
        over - swap a + swap
    end
end

# The token starts a definition (the input is kept in the session).
[*, a:ptr | n:int] -> [* | bool]
word rp-def-keyword?
    let a n in
        a n "word" s= a n "inline" s= or a n ":asm" s= or a n ":py" s= or
        a n "macro" s= or a n "const" s= or a n "extern" s= or a n "struct" s= or
        a n "cstruct" s= or a n "cunion" s= or a n "variable" s= or a n "flags" s= or
        a n "callback" s= or a n "global" s= or a n "sized_global" s= or a n "enum" s= or
        a n "variant" s= or a n "bits" s= or a n "type" s= or a n "derive" s= or a n "priority" s= or
    end
end

# A line of the text starts the definition of main.
[*, a:ptr | n:int] -> [* | bool]
word rp-defines-main?
    0
    let a n i in
        while i n < do
            i
            while dup n < and-if a over + u8@ '\n' != end do 1 + end
            let e in
                i
                while dup e < and-if a over + u8@ is? [' ' | '\t'] end do 1 + end
                let t in
                    3 for
                        "inline word " r@ 1 == if 2drop "word " end r@ 2 == if 2drop ":asm " end
                        let ka kn in
                            e t - kn > and-if a t + kn ka kn s= end if
                                t kn +
                                while dup e < and-if a over + u8@ is? [' ' | '\t'] end do 1 + end
                                let m in
                                    e m - 4 >= and-if a m + 4 "main" s= end if
                                        e m - 4 == if 1 ret end
                                        a m + 4 + u8@ is? [' ' | '\t' | '\r'] if 1 ret end
                                    end
                                end
                            end
                        end
                    end
                end
                e 1 + i!
            end
        end
        0
    end
end

# The text's last line that defines the name (line-defines?); 0: none.
[*, text-a:ptr, text-n:int, name-a:ptr | name-n:int] -> [* | line:int]
word rp-def-line
    0 0 0
    let ta tn wa wn i ln found in
        while i tn < do
            i
            while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
            let e in
                1 ln+!
                ta i + e i - wa wn line-defines? if ln found! end
                e 1 + i!
            end
        end
        found
    end
end

# Where the word is defined: the text and its line there; the session
# first (the newest definition), then the stdlib (0 0 0: nowhere).
[*, name-a:ptr | name-n:int] -> [*, text-a:ptr, text-n:int | line:int]
word rp-locate
    let wa wn in
        2 for
            rp @ r@ 1 == if 8 else 16 end + @
            let l in
                l @ for
                    l r@ 1 - list-text
                    let ta tn in
                        ta tn wa wn rp-def-line
                        dup if ta tn rot ret end
                        drop
                    end
                end
            end
        end
        wa wn repl-find
        let path line in
            path 0 == if 0 0 0 ret end
            path file-read line
        end
    end
end

# Line k (from 1) of the text, without its end (n -1: past the end).
[*, text-a:ptr, text-n:int | k:int] -> [*, a:ptr | n:int]
word rp-text-line
    0
    let ta tn k i in
        k 1 - for
            while i tn < and-if ta i + u8@ '\n' != end do 1 i+! end
            i tn >= if ta -1 ret end
            1 i+!
        end
        i tn >= k 1 > and if ta -1 ret end
        i
        while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
        i -
        dup 0 > if ta i + over + 1 - u8@ '\r' == if 1 - end end
        ta i + swap
    end
end

# The comment lines above the definition, in order, their # and the
# spaces around them taken off.
[*, text-a:ptr, text-n:int | line:int] -> [* | list:CtList]
word rp-doc-lines
    list-make
    let ta tn dl out in
        dl
        let first in
            dl 1 - for
                ta tn r@ rp-text-line
                let la ll in
                    0
                    while dup ll < and-if la over + u8@ is? [' ' | '\t'] end do 1 + end
                    dup ll < and-if la over + u8@ '#' == end
                    nip not if break end
                end
                -1 first+!
            end
            dl first - for
                ta tn dl r@ - rp-text-line
                let la ll in
                    0
                    while dup ll < and-if la over + u8@ is? [' ' | '\t'] end do 1 + end
                    1 +
                    while dup ll < and-if la over + u8@ is? [' ' | '\t' | '\r' | '\n'] end do 1 + end
                    ll
                    let b e in
                        while e b > and-if la e + 1 - u8@ is? [' ' | '\t' | '\r'] end do -1 e+! end
                        out la b + e b - rp-push
                    end
                end
            end
        end
        out
    end
end

# The definition's lines: from its first to its end (a word), its }
# (:asm), its ; (a macro), or the first alone.
[*, text-a:ptr, text-n:int | line:int] -> [* | list:CtList]
word rp-def-source
    list-make
    let ta tn dl out in
        ta tn dl rp-text-line
        let sa sn in
            sn 0 < if out ret end
            sn 5 >= and-if sa 5 ":asm " s= end
            sn 6 >= and-if sa 6 "macro " s= end
            sn 5 >= and-if sa 5 "word " s= end sn 12 >= and-if sa 12 "inline word " s= end or
            ct-tb-n @
            let asm mac wrd s in
                500 for
                    ta tn dl 500 + r@ - rp-text-line
                    let la ll in
                        ll 0 < if break end
                        out la ll rp-push
                        la ll tb-append '\n' tb-byte
                        ll
                        while dup 0 > and-if la over + 1 - u8@ is? [' ' | '\t' | '\r'] end do 1 - end
                        let e in
                            wrd if ct-tb s + ct-tb-n @ s - repl-depth 0 <= if break end end
                            asm if la ll "}" has-text? if break end end
                            mac if e 0 > and-if la e + 1 - u8@ ';' == end if break end end
                            asm mac or wrd or not if break end
                        end
                    end
                end
                ct-tb-n s !
            end
        end
        out
    end
end

# A decimal number (a - before it).
[*, a:ptr | n:int] -> [*, value:int | ok:bool]
word rp-parse-dec
    0 0
    let a n v neg in
        n 0 > and-if a u8@ '-' == end if 1 neg! 1 a+! -1 n+! end
        n 0 == if 0 0 ret end
        n for
            a n + r@ - u8@
            dup '0' < over '9' > or if drop 0 0 ret end
            '0' - v 10 * + v!
        end
        neg if 0 v - else v end 1
    end
end

# An extern's declaration (the line): `extern RET NAME(PARAMS)` or `extern NAME IN OUT`.
[*, text-a:ptr, text-n:int, line:int, name-a:ptr | name-n:int] -> [* | rec:ExternLine]
word rp-extern
    ExternLine.size ct-alloc
    let ta tn dl wa wn r:ExternLine in
        ta tn dl rp-text-line
        let la ll in
            ll 7 < if r ret end
            la 7 "extern " s= not if r ret end
            # (RET (*NAME)(PARAMS): the result, then the parameters)
            la ll '(' index_of_byte
            let star in
                star 0 > and-if la star + 1 + ll star - 1 - ltrim "*" starts_with? end if
                    la ll "(" star 1 + index_of_from la ll ")" last_index_of
                    let open close in
                        open 0 > close open > and if
                            1 r.kind!
                            la 7 + star 7 - rp-trim
                            let ra rn in ra r.result! rn r.result_len! end
                            la open + 1 + close open - 1 - rp-trim
                            let pa pn in pa r.params! pn r.params_len! end
                            r ret
                        end
                    end
                end
            end
            0 -1
            let open close in
                ll for ll r@ - la over + u8@ '(' == open 0 == and if open! else drop end end
                ll for r@ 1 - la over + u8@ ')' == close 0 < and if close! else drop end end
                open 0 > close open > and if
                    # (the name: just before the parenthesis)
                    open wn - 7 >= and-if la open + wn - wn wa wn s= end if
                        1 r.kind!
                        la 7 + open wn - 7 - rp-trim
                        let ra rn in ra r.result! rn r.result_len! end
                        la open + 1 + close open - 1 - rp-trim
                        let pa pn in pa r.params! pn r.params_len! end
                    end
                    r ret
                end
            end
            # (extern NAME IN OUT: its tokens)
            la 7 + ll 7 -
            let a n in
                0 0
                let k ia in
                    4 for
                        a n rp-first-token
                        let xa xn in
                            xn 0 == if break end
                            k 1 == if xa xn rp-parse-dec if r.ins! 1 ia! else drop end end
                            k 2 == ia and if xa xn rp-parse-dec if r.outs! 2 r.kind! else drop end end
                            1 k+!
                            xa xn + a - n swap - xa xn + a!
                            n!
                        end
                    end
                end
            end
        end
        r
    end
end

# ---- The REPL's stack --------------------------------------------------------

# How many cells the session's stack has.
[*] -> [* | n:int]
word ko-depth ct-sp @ ct-stack - Value.size / end

# Room for the kinds of n cells; the cells that are new are of none.
[* | n:int] -> [*]
word ko-keep
    let n in
        n ko-cap @ > if
            n 64 + let c in
                ko-kinds @ if ko-kinds @ c 8 * hrealloc else c 8 * halloc end ko-kinds!
                c ko-cap!
            end
        end
        n ko-n @ - dup 0 > if for i in ko-kinds @ ko-n @ i + 8 * + 0 ! end else drop end
        n ko-n!
    end
end

# A run word of an input is about to run: what it leaves, by its code.
[* | entry:Entry] -> [*]
word ko-before
    # (cells an immediate word put there or took have no kind that is known)
    ko-depth dup ko-n @ != if 0 ko-n! end ko-keep
    dup ko-fields ko-follow
end

# It ran: the kinds of what is on the stack now, none known when it is not
# as deep as its code says.
[* | entry:Entry] -> [*]
word ko-after
    ko-at @ as KoLeft
    let r:KoLeft in
        r if ko-n @ r.from@ + dup r.count@ + ko-depth == over 0 >= and else 0 0 end
        let at ok in
            ok if
                ko-depth ko-keep
                r.count@ for i in ko-kinds @ at i + 8 * + r.kinds@ i 8 * + @ ! end
            else 0 ko-n! ko-depth ko-keep end
        end
    end
    ko-done
end

# The stack's cell i (from the bottom) said for :stack by its kind, a space
# before it: a struct, an enum's name, a float, a text for its two cells.
[* | i:int] -> [* | shown:bool]
word ko-show
    let i in
        ko-depth ko-n @ != if 0 ret end
        ct-stack i Value.[] let v:Value in
            v.kind@ if 0 ret end
            ko-kinds @ i 8 * + @ let c in
                c kc-id K-STR == if i c 16 shr 255 band ko-show-str ret end
                128 strbuf_new " " strbuf_append v.payload@ c c kc-id kd-form 6 == if drop -1 else kc-id end ko-text
                let sb ok in
                    ok if sb strbuf_str tb-append end
                    sb strbuf_free ok
                end
            end
        end
    end
end

# `:TYPE` said for the stack's cell i (from the bottom): not for one that is not
# known, a str's second cell, nor one whose text (in ct-tb, from there on) begins
# with the type's name, as a struct's and an enum's.
[*, i:int | from:int] -> [*]
word ko-show-type
    let i from in
        ko-depth ko-n @ != if ret end
        ct-stack i Value.[] Value.kind@ if ret end
        ko-kinds @ i 8 * + @ let c in
            c kc-id let id in
                id 0 == c 16 shr 255 band 0 != or if ret end
                id kd-shown let a n in
                    ct-tb from + 1 + ct-tb-n @ from - 1 - a n starts_with? if ret end
                    "\e[2m" tb-rp-c ':' tb-byte a n tb-append "\e[0m" tb-rp-c
                end
            end
        end
    end
end

# A str's cell: its text for the first, nothing more for the second; as
# numbers when there is no such text.
[*, i:int | part:int] -> [* | shown:bool]
word ko-show-str
    let i part in
        i part - 0 max let at in
            at 1 + ko-n @ >= if 0 ret end
            ko-kinds @ at 8 * + @ kc-id K-STR == ko-kinds @ at 1 + 8 * + @ 0xffffff band K-STR 0x10000 bor == and not if 0 ret end
            ct-stack at Value.[] Value.payload@ ct-stack at 1 + Value.[] Value.payload@
            let a n in
                n 0 < if 0 ret end
                128 strbuf_new " " strbuf_append a n ko-how let sb a2 n2 how in
                    sb a2 n2 how type_show_text how hfree
                    let s ok in
                        ok part 0 == and if s strbuf_str tb-append end
                        s strbuf_free ok
                    end
                end
            end
        end
    end
end

# ---- What its commands do -----------------------------------------------------------

# :stack: <depth> and the values (a negative or large cell with its hex too),
# each with its type behind it when that is known.
[*] -> [*]
word rp-show-stack
    ct-sp @ ct-stack - 16 /
    let nv in
        nv 0 == if "\e[2m" "<empty stack>" rp-say ret end
        ct-tb-n @
        let s in
            "\e[2m" tb-rp-c '<' tb-byte nv tb-dec '>' tb-byte "\e[0m" tb-rp-c
            nv for
                # (a struct, a name, a text by the cell's kind)
                nv r@ - ct-tb-n @ let i from in
                    i ko-show if i from ko-show-type continue end
                    ct-stack i Value.[]
                    let v:Value in
                        ' ' tb-byte
                        v.kind@ 0 == if
                            v.payload@
                            let x in
                                x 0 < x 0xffff > or if
                                    x tb-rp-udec " (0x" tb-append x tb-rp-uhex ')' tb-byte
                                else
                                    x tb-dec
                                end
                            end
                        else
                            v.kind@ 1 == if
                                '"' tb-byte v.payload@ str-text tb-append '"' tb-byte
                            else
                                "<value>" tb-append
                            end
                        end
                        i from ko-show-type
                    end
                end
            end
            '\n' tb-byte
            ct-tb s + ct-tb-n @ s - out-text
            ct-tb-n s !
        end
    end
end

# :words [filter]: the defined words' names, sorted, in columns as wide as
# the longest and two more, over 80 columns, then their count.
[*, a:ptr | n:int] -> [*]
word repl-words
    list-make
    let fa fn l:CtList in
        nwords @ for
            dict nwords @ r@ - Entry.[]
            let e in
                e Entry.name@ e Entry.name_len@
                let na nn in
                    nn 0 > nn 2 < or-if na 2 "__" s= not end and
                    fn 0 == or-if na nn fa fn has-text? end and
                    e Entry.seen@ and if
                        l na nn rp-push
                    end
                end
            end
        end
        l.count@ 0 == if "\e[2m" "no matching words" rp-say ret end
        l sort-strings
        # (the names once each)
        list-make 0 0
        let u:CtList pa pn in
            l.count@ for
                l l.count@ r@ - list-text
                let na nn in
                    na nn pa pn s= not if
                        u na nn rp-push
                        na pa! nn pn!
                    end
                end
            end
            0
            let w in
                u.count@ for u r@ 1 - list-text nip w max w! end
                2 w+!
                80 w / 1 max
                let cols in
                    0
                    let i in
                        while i u.count@ < do
                            ct-tb-n @
                            let s in
                                cols for
                                    i cols + r@ - u.count@ <
                                    if
                                        i cols + r@ -
                                        let k in
                                            k i > if "  " tb-append end
                                            u k list-text
                                            let na nn in
                                                na nn tb-append
                                                w nn - for ' ' tb-byte end
                                            end
                                        end
                                    end
                                end
                                while ct-tb-n @ s > and-if ct-tb ct-tb-n @ + 1 - u8@ ' ' == end do ct-tb-n ct-tb-n @ 1 - ! end
                                '\n' tb-byte
                                ct-tb s + ct-tb-n @ s - out-text
                                ct-tb-n s !
                            end
                            cols i+!
                        end
                    end
                end
                ct-tb-n @
                let s in
                    '(' tb-byte u.count@ tb-dec " words)" tb-append
                    "\e[2m" ct-tb s + ct-tb-n @ s - rp-say
                    ct-tb-n s !
                end
            end
        end
    end
end

# word 'NAME' not found, in red.
[*, a:ptr | n:int] -> [*]
word rp-not-found
    ct-tb-n @
    let a n s in
        "word '" tb-append a n tb-append "' not found" tb-append
        "\e[31m" ct-tb s + ct-tb-n @ s - rp-say
        ct-tb-n s !
    end
end

# A line in a colour: the texts and the name between them.
[*, code:ptr, n:int, before:ptr, bn:int, name:ptr, nn:int, after:ptr | an:int] -> [*]
word rp-say-word
    ct-tb-n @
    let ca cn ba bn wa wn aa an s in
        ba bn tb-append wa wn tb-append aa an tb-append
        ca cn ct-tb s + ct-tb-n @ s - rp-say
        ct-tb-n s !
    end
end

# :type: the word's kind, tags, and its signature (an extern) or source.
[*, a:ptr | n:int] -> [*]
word rp-type
    let wa wn in
        wa wn find-name
        dup 0 == if
            drop
            # (a built-in: its kind only)
            wa wn ct-builtin-id if
                "  " out-text "\e[1m" rp-c wa wn out-text "\e[0m" rp-c
                "  " out-text "\e[36m" rp-c "builtin" out-text "\e[0m" rp-c "\n" out-text
                ret
            end
            wa wn rp-not-found ret
        end
        wa wn rp-locate
        let e ta tn dl in
            # (its kind)
            ta tn dl rp-text-line
            let la ll in
                ll 0 < if 0 0 else la ll end
                let sa sn in
                    "word"
                    # (an :asm body: the definition's, wherever its text is)
                    e Entry.flags@ 16 band e syscall-entry @ == or if 2drop "asm" end
                    e Entry.kind@ 5 == e Entry.kind@ 1 == or e Entry.flags@ 2 band 0 != or if 2drop "macro" end
                    e extern? if 2drop "extern" end
                    let ka kn in
                        "  " out-text "\e[1m" rp-c wa wn out-text "\e[0m" rp-c
                        "  " out-text "\e[36m" rp-c ka kn out-text "\e[0m" rp-c "\n" out-text
                    end
                    ct-tb-n @
                    let s in
                        e Entry.flags@ 1 band if " immediate" tb-append end
                        e Entry.flags@ 4 band if " compile-only" tb-append end
                        e Entry.kind@ 2 == sn 7 >= and-if sa 7 "inline " s= end or if " inline" tb-append end
                        e Entry.prio@ if " priority=" tb-append e Entry.prio@ tb-dec end
                        ct-tb-n @ s > if
                            "  " out-text "\e[2m" rp-c "  tags: " out-text "\e[0m" rp-c "\e[33m" rp-c
                            ct-tb s + 1 + ct-tb-n @ s - 1 - out-text "\e[0m" rp-c "\n" out-text
                        end
                        ct-tb-n s !
                    end
                end
            end
            ta 0 == if ret end
            e extern? if
                ta tn dl wa wn rp-extern
                let x:ExternLine in
                    x.kind@ 1 == if
                        "  " out-text "\e[2m" rp-c "  sig:  " out-text "\e[0m" rp-c "\e[32m" rp-c
                        x.result@ x.result_len@ out-text " " out-text wa wn out-text "(" out-text
                        x.params@ x.params_len@ out-text ")" out-text "\e[0m" rp-c "\n" out-text
                        ret
                    end
                    x.kind@ 2 == if
                        ct-tb-n @
                        let s in
                            "  " tb-append "\e[2m" tb-rp-c "  args: " tb-append "\e[0m" tb-rp-c
                            x.ins@ tb-dec " in, " tb-append x.outs@ tb-dec " out\n" tb-append
                            ct-tb s + ct-tb-n @ s - out-text
                            ct-tb-n s !
                        end
                        ret
                    end
                end
            end
            # (the effect above it)
            e lw-rec Def.effect@ dup if
                let f:Effect in "    " out-text "\e[2m" rp-c f.text@ f.text_len@ ef-one-line out-text "\e[0m" rp-c "\n" out-text end
            else drop end
            ta tn dl rp-def-source
            let src:CtList in
                src.count@ 12 <= if src.count@ else 10 end
                let shown in
                    shown for
                        "    " out-text "\e[2m" rp-c src shown r@ - list-text out-text "\e[0m" rp-c "\n" out-text
                    end
                    shown src.count@ < if
                        ct-tb-n @
                        let s in
                            "    " tb-append "\e[2m" tb-rp-c "... (" tb-append src.count@ tb-dec " lines total)" tb-append
                            "\e[0m" tb-rp-c '\n' tb-byte
                            ct-tb s + ct-tb-n @ s - out-text
                            ct-tb-n s !
                        end
                    end
                end
            end
        end
    end
end

# :doc (the comment lines above the definition, in order) or :effect (the one
# above it; an extern's C signature; the cells ct-def-set-effect
# declared).
[*, word-a:ptr, word-n:int | effect:int] -> [*]
word rp-doc
    let wa wn eff in
        wa wn find-name
        dup 0 == if
            drop
            # (a built-in: no comment of its own)
            wa wn ct-builtin-id if
                eff if
                    "no effect for '" out-text wa wn out-text "'\n" out-text
                else
                    "\e[2m" "no documentation comment for '" wa wn "'" rp-say-word
                end
                ret
            end
            wa wn rp-not-found ret
        end
        wa wn rp-locate
        let e ta tn dl in
            eff ta 0 != and e extern? and if
                ta tn dl wa wn rp-extern
                let x:ExternLine in
                    x.kind@ 1 == if
                        "[" out-text x.params@ x.params_len@ out-text "] -> [" out-text
                        x.result@ x.result_len@ out-text "]  (C function)\n" out-text ret
                    end
                    x.kind@ 2 == if
                        ct-tb-n @
                        let s in
                            x.ins@ tb-dec " in -> " tb-append x.outs@ tb-dec " out\n" tb-append
                            ct-tb s + ct-tb-n @ s - out-text
                            ct-tb-n s !
                        end
                        ret
                    end
                end
            end
            # (an effect above it: said first, the comment is above that)
            e extern? if 0 else e lw-rec Def.effect@ end dup if
                let f:Effect in
                    eff not if wa wn out-text " " out-text end
                    f.text@ f.text_len@ ef-one-line out-text "\n" out-text
                    eff if ret end
                    # (counted from the word: a session's text has the comment typed before)
                    dl e lw-rec Def.line@ f.line@ - - 1 max dl!
                end
            else drop end
            ta and-if e lw-rec Def.effect@ 0 != end
            let found in
                ta and-if eff not end if
                    ta tn dl rp-doc-lines let doc:CtList in
                        doc.count@ for i in doc i list-text out-text "\n" out-text 1 found! end
                    end
                end
                found if ret end
                # (no comment: what compile-time code gave it)
                eff if wa wn ks-find dup if dup GivenEffect.written@ swap GivenEffect.written_len@ else 0 end else e dc-find end
                dup if out-text "\n" out-text ret end 2drop
                eff if e effect-of else 0 end
                dup if
                    ct-tb-n @
                    let x:SetEffect s in
                        x.ins@ tb-dec " in -> " tb-append x.outs@ tb-dec " out\n" tb-append
                        ct-tb s + ct-tb-n @ s - out-text
                        ct-tb-n s !
                    end
                    ret
                end
                drop
                eff if
                    "no effect for '" out-text wa wn out-text "'\n" out-text
                    ret
                end
                "\e[2m" "no documentation comment for '" wa wn "'" rp-say-word
            end
        end
    end
end

# The text written to the file (C string path).
[*, path:ptr, a:ptr | n:int] -> [* | ok:bool]
word rp-write
    let p a n in
        p 0x241 420 syscall.open
        dup 0 < if drop 0 ret end
        let fd in
            fd a n write-all
            fd syscall.close drop
        end
        1
    end
end

# The session's source written to its file (a main added for a program:
# with-main).
[* | with-main:int] -> [*]
word rp-write-source
    let wm in
        rp-source
        let a n in
            rp @ ReplSession.path@ oa-mkdirs
            wm and-if a n rp-defines-main? not end if
                ct-tb-n @
                let s in
                    a n tb-append "\nword main 0 end\n" tb-append
                    rp @ ReplSession.path@ ct-tb s + ct-tb-n @ s - rp-write drop
                    ct-tb-n s !
                end
            else
                rp @ ReplSession.path@ a n rp-write drop
            end
        end
    end
end

# The child's end: its wait status.
[* | pid:int] -> [* | status:int]
word rp-wait
    16 ct-alloc
    let pid st in
        st 0 !
        begin
            pid st 0 0 syscall.wait4
            -4 != if break end
        again
        st @
    end
end

# The program run to its end: its wait status (-1: no process).  quiet: 1 its output to
# /dev/null, 3 its messages too.
[*, file:ptr, args:ptr | quiet:int] -> [* | status:int]
word rp-exec
    let file av quiet in
        syscall.fork
        dup 0 == if
            drop
            quiet if
                "/dev/null" c-copy 1 0 syscall.open
                dup 0 >= if
                    dup 1 syscall.dup2 drop
                    quiet 2 band if dup 2 syscall.dup2 drop end
                end
                drop
            end
            file av envp syscall.execve drop
            127 exit
        end
        dup 0 < if drop -1 ret end
        rp-wait 0xffff band
    end
end

# l2s (this one) run on the session's source with the options (a list),
# its output, and its messages when quiet is 3, to /dev/null.
[*, opts:CtList | quiet:int] -> [* | ok:bool]
word rp-compile
    let opts:CtList quiet in
        opts.count@ nincs @ 2 * + 4 + 8 * ct-alloc
        let av in
            av "l2s" c-copy !
            av 8 + rp @ ReplSession.path@ !
            2
            let k in
                opts.count@ for
                    av k 8 * + opts opts.count@ r@ - list-text drop !
                    1 k+!
                end
                nincs @ 2 > if
                    nincs @ 2 - for
                        nincs @ r@ - incs entry dup Text.at@ swap Text.len@
                        let ia in_ in
                            av k 8 * + "-I" c-copy !
                            av k 1 + 8 * + ia in_ c-copy !
                            2 k+!
                        end
                    end
                end
                av k 8 * + 0 !
            end
            l2s-exe av quiet rp-exec 0 ==
        end
    end
end

# :find EXAMPLE: the words, the library's and the session's, that do what it
# says (stdlib/plugins/find.sl, in a program built of them all).
[*, a:ptr | n:int] -> [*]
word rp-find
    let ea en in
        en 0 == if "\e[31m" "[repl] usage: :find 3 4 -> 7" rp-say ret end
        rp-source ct-tb-n @
        let a n s in
            "import find_all.sl\n" tb-append a n tb-append
            a n rp-defines-main? not if "\nword main 0 end\n" tb-append end
            ct-tb s + ct-tb-n @ s -
            let ta tn in
                rp @ ReplSession.dir@ dup strlen tb-append "/session.sl" tb-append 0 tb-byte
                ct-tb-n @
                let t in
                    rp @ ReplSession.dir@ dup strlen tb-append "/find" tb-append 0 tb-byte
                    s tn + tb-text-at t tb-text-at
                    let src prog in
                        src oa-mkdirs
                        src ta tn rp-write drop
                        ct-tb-n s !
                        list-make rp @ ReplSession.path@
                        let opts was in
                            opts "-p" rp-push opts "find" rp-push opts "-o" rp-push opts prog dup strlen rp-push
                            opts "--temp-dir" rp-push opts rp @ ReplSession.dir@ dup strlen rp-push
                            rp @ src ReplSession.path!
                            opts 3 rp-compile
                            rp @ was ReplSession.path!
                            not if "\e[31m" "[repl] cannot compile the session" rp-say ret end
                        end
                        32 ct-alloc
                        let av in
                            av prog ! av 8 + "--" c-copy ! av 16 + ea en c-copy ! av 24 + 0 !
                            prog av 0 rp-exec drop
                        end
                    end
                end
            end
        end
    end
end

# A copy of the C string at a place in the text buffer.
[* | at:int] -> [* | text:ptr]
word tb-text-at ct-tb + dup strlen c-copy end

# :asm: the code the word compiles to, from its label to the next word's
# (the session's source built with every word kept).
[*, a:ptr | n:int] -> [*]
word rp-asm
    let wa wn in
        wa wn find-name 0 == if wa wn rp-not-found ret end
        1 rp-write-source
        ct-tb-n @
        let s in
            rp @ ReplSession.dir@ dup strlen tb-append "/repl.asm" tb-append 0 tb-byte
            s tb-take str-text drop
        end
        list-make
        let ap opts in
            opts "--emit-asm" rp-push opts "--no-dce" rp-push opts "--no-cache" rp-push
            opts "-o" rp-push opts ap dup strlen rp-push
            opts 1 rp-compile not if "\e[31m" "[repl] cannot compile the session" rp-say ret end
            ap file-read
            ct-tb-n @
            let ta tn s in
                "w_" tb-append wa wn tb-rp-label ':' tb-byte
                ct-tb s + ct-tb-n @ s -
                0 0 0
                let la ll found i first in
                    s ct-tb-n @ +
                    let os in
                        while i tn < do
                            i
                            while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
                            let e in
                                ta i + e i -
                                let xa xn in
                                    found not if
                                        xa xn la ll s= if 1 found! xa xn tb-append end
                                    else
                                        xn 3 >= and-if xa 2 "w_" s= and-if xa xn + 1 - u8@ ':' == end end
                                        xn 12 >= and-if xa 12 "; __ORIGIN__" s= end or if break end
                                        '\n' tb-byte xa xn tb-append
                                    end
                                end
                                e 1 + i!
                            end
                        end
                        found if
                            while ct-tb-n @ os > and-if ct-tb ct-tb-n @ + 1 - u8@ is? [' ' | '\t' |
                                '\r' | '\n'] end do
                                ct-tb-n ct-tb-n @ 1 - !
                            end
                            '\n' tb-byte
                            ct-tb os + ct-tb-n @ os - out-text
                        else
                            "[repl] '" out-text wa wn out-text "' has no code of its own (an intrinsic, or inlined)\n" out-text
                        end
                    end
                end
                ct-tb-n s !
            end
        end
    end
end

# The REPL started again in this process (execve), the variable set in
# its environment: L2_REPL_RESET for a fresh session, L2_REPL_RELOAD the
# edited source's path; the editor in L2_REPL_EDITOR.  With marks, in the
# process waiting at the first one, so that none waits on.
[*, var:ptr, vn:int, value:ptr | valn:int] -> [*]
word rp-restart
    let va vn xa xn in
        rp-mark @
        let m:ReplMark in
            m if
                while m.prev@ do m.prev@ m! end
                m 2 va vn xa xn rp-go-back
            end
        end
        rp @ ReplSession.line@ le_history_save
        0
        let n in
            envp
            while dup @ do 8 + 1 n+! end
            drop
            n 4 + 8 * ct-alloc 0
            let env k in
                n for
                    envp n r@ - 8 * + @
                    let v in
                        v dup strlen
                        let a l in
                            l 8 >= and-if a 8 "L2_REPL_" s= end not if
                                env k 8 * + v ! 1 k+!
                            end
                        end
                    end
                end
                ct-tb-n @
                let s in
                    va vn tb-append '=' tb-byte xa xn tb-append 0 tb-byte
                    env k 8 * + s tb-take str-text drop ! 1 k+!
                end
                ct-tb-n @
                let s in
                    "L2_REPL_EDITOR=" tb-append rp @ ReplSession.editor@ str-text tb-append 0 tb-byte
                    env k 8 * + s tb-take str-text drop ! 1 k+!
                end
                ct-tb-n @
                let s in
                    "L2_REPL_STACK=" tb-append rp @ ReplSession.autostack@ if "1" else "0" end tb-append 0 tb-byte
                    env k 8 * + s tb-take str-text drop ! 1 k+!
                end
                env k 8 * + 0 !
                l2s-exe argv env syscall.execve drop
                "\e[31m" "[repl] cannot restart" rp-say
            end
        end
    end
end

# :edit [file]: the session's source written, the editor run on it (or on
# the file), and the session reloaded from it when it was the session's.
[*, a:ptr | n:int] -> [*]
word rp-edit
    let fa fn in
        0 rp-write-source
        fn if fa fn c-copy else rp @ ReplSession.path@ end
        let target in
            target 0 syscall.access 0 != if
                target oa-mkdirs
                target 0x441 420 syscall.open dup 0 >= if syscall.close drop else drop end
            end
            ct-tb-n @
            let s in
                rp @ ReplSession.editor@ str-text tb-append " \"$1\"" tb-append 0 tb-byte
                s tb-take str-text drop
            end
            6 8 * ct-alloc
            let cmd av in
                av "sh" c-copy ! av 8 + "-c" c-copy ! av 16 + cmd !
                av 24 + "sh" c-copy ! av 32 + target ! av 40 + 0 !
                syscall.fork
                dup 0 == if
                    drop "/bin/sh" c-copy av envp syscall.execve drop 127 exit
                end
                dup 0 < if drop 0x7f00 else rp-wait end
                let st in
                    st 0x7f band 0 != st 8 shr 255 band 127 == or if
                        "\e[31m" "[repl] failed to launch editor: " rp @ ReplSession.editor@ str-text "" rp-say-word
                        ret
                    end
                end
            end
            target rp @ ReplSession.path@ rp-same-file? if
                "L2_REPL_RELOAD" rp @ ReplSession.path@ dup strlen rp-restart
            end
        end
    end
end

global rp-top     # the session's first process, the shell's child (0: no input yet)
global rp-dying   # the one of them ended last (0: none)
global rp-prev    # the process that made this one, as it was before the last input (0: none)

[*] -> [* | int]
inline word RP-BACK-SIZE 0x100000 end
[*] -> [* | int]
inline word RP-BACK-EXIT 90 end    # the status of a process that ends for another to go on

global rp-mark              # the newest mark
global rp-defs-n            # how many definitions, imports and files the inputs made or
global rp-imports-n         # loaded, and texts went to running programs
global rp-loads-n
global rp-sent-n
global rp-input             # the input's text while it is read

# The state before the last input is no longer needed: its process, which
# only waits, is ended, and the session's first adopts this one (else each
# input would leave a process, and the next one take longer to start).
[*] -> [*]
word rp-drop-prev
    rp-prev @
    let prev in
        prev 0 == prev rp-top @ == or rp-head @ 0 == or if ret end
        0 rp-prev!
        # (only while it is the parent: its number may be another's now)
        syscall.getppid prev != if ret end
        rp-head @ syscall.getpid !
        prev 9 syscall.kill drop
        prev rp-dying!
    end
end

# This process's end.  The one it ended in rp-drop-prev may not be gone yet,
# and would take the status with it: it is waited for.
[* | status:int] -> [*]
word rp-end
    while rp-dying @ and-if syscall.getppid rp-dying @ == end do syscall.sched_yield drop end
    exit
end
noreturn

# In the first process: the end of the child the session goes on in, the one
# made or one adopted since; others' (a program an input left) are passed
# over.
[* | pid:int] -> [* | status:int]
word rp-reap
    16 ct-alloc
    let pid st in
        begin
            st 0 !
            -1 st 0 0 syscall.wait4
            let q in
                q 0 < q -4 != and if 0 ret end
                q rp-head @ @ dup 0 == if drop pid end == if st @ ret end
            end
        again
    end
end

# What follows runs in a child process (1) that goes on as the prompt
# when it succeeds; when it fails (an error ends l2s) the parent, as it
# was before, goes on (0, its stack emptied).  Three processes at most: the
# first, the prompt before the input and the input's.
[*] -> [* | child:int]
word rp-fork
    syscall.getpid
    let me in
        rp-top @ 0 == if
            me rp-top!
            0 4096 3 0x21 -1 0 syscall.mmap dup 0 < if drop 0 end rp-head!
            # (PR_SET_CHILD_SUBREAPER)
            rp-head @ if 36 1 0 0 0 syscall.prctl 0 < if 0 rp-head! end end
        else
            rp-drop-prev
        end
        me rp-top @ == rp-head @ 0 != and
        let first in
            first if rp-head @ 0 ! end
            syscall.fork
            dup 0 == if
                drop me rp-prev! 0 rp-dying!
                first if rp-head @ syscall.getpid ! end
                1 ret
            end
            dup 0 < if drop 1 ret end
            first if rp-reap else rp-wait end
        end
    end
    let st in
        st 0xffff band 0 == if 0 rp-end end
        st rp-going-back? if RP-BACK-EXIT rp-end end
        ct-sp ct-stack !
        0
    end
end

# A child's wait status: it ended for the session to go on at a mark, or to
# start again.
[* | st:int] -> [* | bool]
word rp-going-back?
    0xffff band RP-BACK-EXIT 8 shl == rp-back @ and and-if rp-back @ ReplBack.act@ 0 != end
end

# ---- :mark and :forget: a process waits at each mark -----------------------

# This process ended, for the one waiting at the mark to go on (act 1), or to
# start the session again with the variable set (2).
[*, mark:ReplMark, act:int, var:ptr, vn:int, value:ptr | valn:int] -> [*]
word rp-go-back
    rp-back @ ReplBack.size +
    let m:ReplMark act va vn xa xn to in
        rp-back @ rp @ ReplSession.line@ m.lines@
        let b:ReplBack le i in
            rp-defs-n @ m.defs@ - b.defs! rp-imports-n @ m.imports@ - b.imports!
            rp-loads-n @ m.loads@ - b.loads! rp-sent-n @ m.sent@ - b.sent!
            rp @ ReplSession.autostack@ b.autostack! rp @ ReplSession.pid@ b.pid!
            rp @ ReplSession.editor@ str-text
            let ea en in ea to en copy-bytes en to+! en b.editor_len! end
            va to vn copy-bytes vn to+! vn b.var_len!
            xa to xn copy-bytes xn to+! xn b.value_len!
            # (the oldest lines go when there is no room)
            0
            le le_history_count
            let len k in
                while k i > and-if le k 1 - le_history_get nip 1 + len + to + rp-back @ RP-BACK-SIZE + < end do
                    -1 k+!
                    le k le_history_get nip 1 + len+!
                end
                len b.lines_len!
                le le_history_count k - for
                    le dup le_history_count r@ - le_history_get
                    let la ln in
                        la to ln copy-bytes to ln + '\n' u8! ln 1 + to+!
                    end
                end
            end
            m.level@ b.level! act b.act!
        end
    end
    RP-BACK-EXIT rp-end
end

# In the process that goes on at a mark: the settings and the lines typed
# since are the session's.
[*] -> [*]
word rp-take-back
    rp-back @ dup ReplBack.size +
    let b:ReplBack at in
        b.act@
        let act in
            0 b.act! rp-sent-n b.sent@ +!
            rp @ b.autostack@ ReplSession.autostack! rp @ b.pid@ ReplSession.pid!
            rp @ ReplSession.editor@ str-text at b.editor_len@ s= not if
                rp @ at b.editor_len@ ct-str ReplSession.editor!
            end
            at b.editor_len@ + b.var_len@ + b.value_len@ +
            dup b.lines_len@ +
            let i e in
                while i e < do
                    i
                    while dup u8@ '\n' != do 1 + end
                    let z in rp @ ReplSession.line@ i z i - le_history_add z 1 + i! end
                end
            end
            act 2 == if
                at b.editor_len@ +
                let va in va b.var_len@ va b.var_len@ + b.value_len@ rp-restart end
            end
        end
    end
end

# "3 imports", after a comma when the text from s on is not empty; nothing
# for 0.
[*, s:int, n:int, what:ptr | len:int] -> [*]
word tb-rp-count
    let s n wa wn in
        n 0 <= if ret end
        ct-tb-n @ s > if ", " tb-append end
        n tb-udec ' ' tb-byte wa wn tb-append n 1 != if 's' tb-byte end
    end
end

# "2 definitions, 1 import" (none: "").
[*, defs:int, imports:int | loads:int] -> [*, a:ptr | n:int]
word rp-counts
    ct-tb-n @
    let d i l s in
        s d "definition" tb-rp-count s i "import" tb-rp-count s l "loaded file" tb-rp-count
        s tb-take str-text
    end
end

# The mark of that name (0: none).
[*, a:ptr | n:int] -> [* | mark:ReplMark]
word rp-find-mark
    rp-mark @
    let a n m:ReplMark in
        while m and-if m.name@ str-text a n s= not end do m.prev@ m! end
        m
    end
end

# :mark [NAME]: this process waits, with the session as it is now, and the
# session goes on in a child; :forget ends that, and the process goes on.
# Without a name the mark's is its number.
[*, a:ptr | n:int] -> [*]
word rp-set-mark
    rp-mark @ dup if ReplMark.level@ end 1 +
    ct-free @ rp @ ReplSession.editor@
    let a n level from ed in
        n 0 == if
            level
            let k in
                begin
                    ct-tb-n @ let s in k tb-udec s tb-take str-text end n! a!
                    a n rp-find-mark 0 == if break end
                    1 k+!
                again
            end
        elif a n rp-find-mark if
            "\e[31m" "[repl] there is a mark '" a n "' already (:forget goes back to it)" rp-say-word ret
        end
        rp-back @ 0 == if
            0 RP-BACK-SIZE 3 0x21 -1 0 syscall.mmap dup 0 < if drop 0 end rp-back!
            rp-back @ 0 == if "\e[31m" "[repl] no memory for a mark" rp-say ret end
        end
        # (the state before the last input is not needed any more)
        rp-top @ if rp-drop-prev end
        syscall.fork
        let pid in
            pid 0 < if "\e[31m" "[repl] no process for a mark" rp-say ret end
            pid 0 == if
                ReplMark.size halloc
                let m:ReplMark in
                    rp-mark @ m.prev! level m.level! a n ct-str m.name!
                    rp-defs-n @ m.defs! rp-imports-n @ m.imports! rp-loads-n @ m.loads! rp-sent-n @ m.sent!
                    rp @ ReplSession.line@ le_history_count m.lines!
                    rp-mark m !
                end
                # (the first process of a session of its own)
                0 rp-top! 0 rp-head! 0 rp-prev! 0 rp-dying!
                "\e[2m" "[repl] mark " a n " set; :forget goes back to it" rp-say-word
                ret
            end
            pid rp-wait
            let st in
                st 0xffff band 0 == if 0 rp-end end
                st rp-going-back? if
                    rp-back @ dup ReplBack.level@ level != if RP-BACK-EXIT rp-end end
                    let b:ReplBack in
                        b.defs@ b.imports@ b.loads@ rp-counts b.sent@
                        let ca cn sent in
                            rp-take-back
                            ct-tb-n @
                            let s in
                                a n tb-append ": " tb-append
                                cn if ca cn tb-append " forgotten" else "nothing was defined since" end tb-append
                                "\e[2m" "[repl] back at mark " s tb-take str-text "" rp-say-word
                            end
                            sent if "\e[2m" "[repl] what went to a running program (:attach) stays there" rp-say end
                        end
                    end
                else
                    ct-tb-n @
                    let s in
                        a n tb-append " (its process: " tb-append
                        st 0x7f band dup if "signal " else drop st 8 shr 255 band "exit " end tb-append tb-udec ')' tb-byte
                        "\e[31m" "[repl] the session ended; back at mark " s tb-take str-text "" rp-say-word
                    end
                end
            end
            # (what the messages took)
            rp @ ReplSession.editor@ ed == if from ct-give-back end
        end
    end
end

# :forget [NAME]: back to the mark (the newest one), which goes too.
[*, a:ptr | n:int] -> [*]
word rp-forget
    rp-mark @ 0 == if 2drop "\e[31m" "[repl] no mark to go back to (:mark sets one)" rp-say ret end
    let a n in
        n if a n rp-find-mark else rp-mark @ end
        let m in
            m 0 == if "\e[31m" "[repl] no mark '" a n "' (:marks lists them)" rp-say-word ret end
            m 1 0 0 0 0 rp-go-back
        end
    end
end

# :marks: the marks, the newest first, and what was made since each.
[*] -> [*]
word rp-show-marks
    rp-mark @
    let m:ReplMark in
        m 0 == if "\e[2m" "[repl] no marks (:mark sets one)" rp-say ret end
        while m do
            rp-defs-n @ m.defs@ - rp-imports-n @ m.imports@ - rp-loads-n @ m.loads@ - rp-counts
            let ca cn in
                "  " out-text m.name@ str-text out-text
                cn if "  " out-text ca cn out-text " since" out-text end
                "\n" out-text
            end
            m.prev@ m!
        end
    end
end

# A file's text compiled into the session (its imports found from its
# directory), in a child (see rp-fork).
[*, path:ptr | n:int] -> [*]
word rp-load
    let pa pn in
        pa pn c-copy
        let p in
            144 ct-alloc
            let st in
                p st syscall.newstat 0 == and-if st Stat.mode@ 0xf000 band 0x8000 == end
            end
            not if "\e[31m" "[repl] file not found: " pa pn "" rp-say-word ret end
            p pn im-no-source? if ret end
            rp-fork if
                p file-read
                let ta tn in
                    ta tn pa pn compile-text
                    eval-read
                    rp @ ReplSession.loads@ ta tn rp-push rp-loads-n 1 +!
                end
                "\e[2m" "[repl] loaded " pa pn "" rp-say-word
            else
                "\e[31m" "[repl] failed to load " pa pn "" rp-say-word
            end
        end
    end
end

# The source the editor left, compiled again: its import lines the
# session's imports, the rest its definitions.
[*, path:ptr | n:int] -> [*]
word rp-reload
    let pa pn in
        pa pn c-copy file-read
        let ta tn in
            ta 0 == if "\e[31m" "[repl] failed to reload edited source: " pa pn "" rp-say-word ret end
            list-make ct-tb-n @ 0
            let imps:CtList s i in
                while i tn < do
                    i
                    while dup tn < and-if ta over + u8@ '\n' != end do 1 + end
                    let e in
                        ta i + e i -
                        let la ll in
                            0
                            while dup ll < and-if la over + u8@ is? [' ' | '\t'] end do 1 + end
                            let t in
                                ll t - 7 >= and-if la t + 7 "import " s= end if
                                    imps la t + ll t - rp-trim rp-push
                                else
                                    la ll tb-append '\n' tb-byte
                                end
                            end
                        end
                        e 1 + i!
                    end
                end
                imps.count@ if rp @ imps ReplSession.imports! end
                rp @ ReplSession.imports@
                let l:CtList in
                    l.count@ for
                        l l.count@ r@ - list-text ct-tb-n @
                        let ia in_ q in
                            ia in_ tb-append '\n' tb-byte
                            q tb-take str-text "<repl>" compile-text
                        end
                    end
                end
                s tb-take str-text rp-trim
                let ba bn in
                    bn if
                        rp-fork if
                            ba bn pa pn compile-text
                            eval-read
                            rp @ ReplSession.loads@ ba bn rp-push
                        end
                    end
                end
            end
        end
        "\e[2m" "[repl] reloaded session source from editor" rp-say
    end
end

# A command and what it does.
[*, cmd:ptr, cn:int, desc:ptr | dn:int] -> [*]
word rp-help-line
    let ca cn da dn in
        "  " out-text "\e[32m" rp-c ca cn out-text
        20 cn - 0 max for " " out-text end
        "\e[0m" rp-c " " out-text da dn out-text "\n" out-text
    end
end

# :help.
[*] -> [*]
word rp-help
    "\e[1m" "[repl] commands:" rp-say
    ":help" "show this help" rp-help-line
    ":stack" "display the data stack" rp-help-line
    ":autostack [on|off]" "show the stack after each line run (when not empty)" rp-help-line
    ":clear" "clear the data stack (keep definitions)" rp-help-line
    ":words [filter]" "list defined words (optionally filtered)" rp-help-line
    ":type <word>" "show word info / signature" rp-help-line
    ":doc <word>" "the documentation comment above the word's definition" rp-help-line
    ":effect <word>" "the word's stack effect" rp-help-line
    ":asm <word>" "the assembly the word compiles to" rp-help-line
    ":find <example>" "the words that do what it says: :find 3 4 -> 7" rp-help-line
    ":show" "display current session source" rp-help-line
    ":reset" "clear everything — fresh VM and dictionary" rp-help-line
    ":mark [name]" "remember the session as it is now" rp-help-line
    ":forget [name]" "go back to that mark (the newest one): definitions, values, stack" rp-help-line
    ":marks" "list the marks" rp-help-line
    ":save <file>" "write the session to a file, as it is now" rp-help-line
    ":open <file>" "go on with a saved session (it is code: only files you trust)" rp-help-line
    ":build <file> [word]" "make a program of the session that runs the word (main)" rp-help-line
    ":load <file>" "load a source file into the session" rp-help-line
    ":call <word>" "execute a word" rp-help-line
    ":edit [file]" "open session file or given file in editor" rp-help-line
    ":seteditor [cmd]" "show/set editor command (default from $EDITOR)" rp-help-line
    ":attach <pid>" "definitions go to the program of that id (built with --live) from now on" rp-help-line
    ":detach" "they are the session's again" rp-help-line
    ":quit | :q" "exit the REPL" rp-help-line
    "\e[1m" "[repl] free-form input:" rp-say
    "  definitions (word/:asm/extern/macro/struct/...) extend the session\n" out-text
    "  imports add to session imports\n" out-text
    "  other lines run immediately (values stay on the stack)\n" out-text
    "  multiline: a definition or block goes on until it is closed (or end lines with \\)\n" out-text
end

# The name as its label is written (letters, digits and _ kept, any other byte
# _ and its two hex digits; _ before a digit at the start; a for an empty
# name).
[*, a:ptr | n:int] -> [*]
word tb-rp-label
    let a n in
        n 0 == if 'a' tb-byte ret end
        a u8@ is? ['0'..'9'] if '_' tb-byte end
        n for
            a n + r@ - u8@
            let c in
                c is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_'] if
                    c tb-byte
                else
                    '_' tb-byte c 4 shr hex_char tb-byte c 15 band hex_char tb-byte
                end
            end
        end
    end
end

# Tab's candidates: the commands (after a :), else the words (the __ ones
# when the prefix starts so), each with a space after it.
[*, le:ptr, prefix:ptr | n:int] -> [*]
word rp-complete
    let le pa pn in
        pn 0 > and-if pa u8@ ':' == end if
            ":help:show:reset:load :call :edit :seteditor :quit:q:stack:words :type :doc :effect :asm :find :clear:autostack:attach :detach:mark:forget:marks:save :open :build "
            let ca cn in
                0
                let i in
                    while i cn < do
                        i 1 +
                        while dup cn < and-if ca over + u8@ ':' != end do 1 + end
                        let e in
                            ca i + e i -
                            let xa xn in
                                xn pn >= and-if xa pn pa pn s= end if le xa xn le_add_candidate end
                            end
                            e i!
                        end
                    end
                end
            end
            ret
        end
        pn 2 >= and-if pa 2 "__" s= end
        let under in
            nwords @ for
                dict nwords @ r@ - Entry.[]
                let e in
                    e Entry.seen@ if
                        e Entry.name@ e Entry.name_len@
                        let na nn in
                            nn pn >= and-if na pn pa pn s= end
                            nn 2 >= if na 2 "__" s= not else 1 end under or and
                            if
                                ct-tb-n @
                                let s in
                                    na nn tb-append ' ' tb-byte
                                    le ct-tb s + ct-tb-n @ s - le_add_candidate
                                    ct-tb-n s !
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The session's record (see rp).
[*] -> [*]
word rp-init
    ReplSession.size ct-alloc
    let r:ReplSession in
        rp r !
        list-make r.imports! list-make r.loads! list-make r.defs!
        r.imports@ "import stdlib.sl" rp-push
        "L2_REPL_EDITOR" oa-getenv dup if dup u8@ 0 == if drop 0 end end
        dup 0 == if drop "EDITOR" oa-getenv dup if dup u8@ 0 == if drop 0 end end end
        dup 0 == if drop "vim" else dup strlen end
        ct-str r.editor!
        1 color-on? r.colors!
        "L2_REPL_STACK" rp-env-flag 1 == r.autostack!
        0 r.pid! 0 r.note!
        le_new r.line!
        opt-tmp @ dup 0 == if drop "build" c-string drop end
        dup r.dir!
        ct-tb-n @
        let t s in
            t dup strlen tb-append "/repl.sl" tb-append 0 tb-byte
            r.path.addr s tb-take str-text drop !
        end
        r.line@ le_tty? not r.told!
        r.line@ le_tty? if
            ct-tb-n @
            let s in
                r.dir@ dup strlen tb-append "/repl_history" tb-append
                r.line@ s tb-take str-text le_history_file
            end
        end
    end
end

# The REPL's end: its history kept.
[*] -> [*]
word rp-quit
    rp @ ReplSession.line@ le_history_save
    0 rp-end
end

# :attach PID: the definitions typed from now on go to that program.
[*, a:ptr | n:int] -> [*]
word rp-attach
    0
    let a n pid in
        n for i in a i + u8@ '0' - dup 0 >= over 10 < and n 10 < and if pid 10 * + pid! else drop 0 pid! break end end
        pid 0 == if "\e[31m" "[repl] usage: :attach <pid>, a running program's built with --live" rp-say ret end
        # (an empty text: whether it answers)
        pid "<repl>" 1 "" live_send
        let r rn status err in
            status 0 == err 0 == and if
                rp @ pid ReplSession.pid!
                "\e[2m" "[repl] definitions go to process " a n "; :detach ends it" rp-say-word
            else
                rn if r rn out-text r rn free else "\e[31m" "[repl] no program built with --live is process " a n "" rp-say-word end
            end
        end
    end
end

# A definition typed while attached: into the program; what it answers.
[*, a:ptr | n:int] -> [*]
word rp-send
    let a n in
        rp @ ReplSession.pid@ "<repl>" 1 a n live_send
        let r rn status err in
            rn if r rn out-text r rn free end
            err if
                rp @ 0 ReplSession.pid!
                "\e[31m" "[repl] the program has ended: definitions are the session's again" rp-say ret
            end
            rp-sent-n 1 +!
        end
    end
end

# An input starting with :asm that is a definition (it has a body), not the
# command.
[*, a:ptr | n:int] -> [* | bool]
word rp-asm-definition?
    let a n in a n ":asm " starts_with? and-if a n '{' index_of_byte 0 >= end end
end

# A command (the input starting with :).
[*, a:ptr | n:int] -> [*]
word rp-command
    let ca cn in
        0
        while dup cn < and-if ca over + u8@ is? [' ' | '\t'] not end do 1 + end
        let cl in
            cl
            while dup cn < and-if ca over + u8@ is? [' ' | '\t'] end do 1 + end
            ca over + cn rot -
            let aa an in
                ca cl
                let c n in
                    c n ":quit" s= c n ":q" s= or if rp-quit end
                    c n ":type" s= c n ":doc" s= or c n ":effect" s= or c n ":asm" s= or
                    c n ":call" s= or c n ":load" s= or an 0 == and if
                        "\e[31m" "[repl] usage: " c n c n ":load" s= if " <file>" else " <word>" end rp-say-word
                        ret
                    end
                    c n ":attach" s= if aa an rp-attach ret end
                    c n ":detach" s= if rp @ 0 ReplSession.pid! "\e[2m" "[repl] definitions are the session's" rp-say ret end
                    c n ":help" s= if rp-help ret end
                    c n ":stack" s= if rp-show-stack ret end
                    c n ":autostack" s= if
                        aa an "on" s= if rp @ 1 ReplSession.autostack! end
                        aa an "off" s= if rp @ 0 ReplSession.autostack! end
                        an 0 == if rp @ ReplSession.autostack.addr dup @ not ! end
                        "\e[2m" "[repl] the stack after each line: " rp @ ReplSession.autostack@ if "on" else "off" end "" rp-say-word
                        ret
                    end
                    c n ":clear" s= if ct-sp ct-stack ! "\e[2m" "stack cleared" rp-say ret end
                    c n ":words" s= if aa an repl-words ret end
                    c n ":type" s= if aa an rp-type ret end
                    c n ":doc" s= if aa an 0 rp-doc ret end
                    c n ":effect" s= if aa an 1 rp-doc ret end
                    c n ":asm" s= if aa an rp-asm ret end
                    c n ":find" s= if aa an rp-find ret end
                    c n ":show" s= if
                        rp-source
                        let sa sn in
                            while sn 0 > and-if sa sn + 1 - u8@ is? [' ' | '\t' | '\r' | '\n'] end do
                                -1 sn+!
                            end
                            sa sn out-text "\n" out-text
                        end
                        ret
                    end
                    c n ":reset" s= if "L2_REPL_RESET" "1" rp-restart ret end
                    c n ":load" s= if aa an rp-load ret end
                    c n ":mark" s= if aa an rp-set-mark ret end
                    c n ":forget" s= if aa an rp-forget ret end
                    c n ":save" s= if aa an rp-save ret end
                    c n ":open" s= if aa an rp-open ret end
                    c n ":build" s= if aa an rp-build ret end
                    c n ":marks" s= if rp-show-marks ret end
                    c n ":call" s= if
                        aa an find-name 0 == if
                            aa an "main" s= if
                                "\e[31m" "[repl] cannot call main; no user-defined main present" rp-say
                            else
                                aa an rp-not-found
                            end
                            ret
                        end
                        rp-fork if aa an repl-eval end
                        ret
                    end
                    c n ":edit" s= if aa an rp-edit ret end
                    c n ":seteditor" s= if
                        an 0 == if
                            "[repl] editor: " out-text rp @ ReplSession.editor@ str-text out-text "\n" out-text
                        else
                            rp @ aa an ct-str ReplSession.editor!
                            "[repl] editor set to: " out-text aa an out-text "\n" out-text
                        end
                        ret
                    end
                    "\e[31m" "[repl] unknown command " c n " (:help lists them)" rp-say-word
                end
            end
        end
    end
end

# After an input run: the stack, under :autostack, when it was not a
# definition or an import and the stack is not empty.
[*, a:ptr | n:int] -> [*]
word rp-autostack
    rp @ ReplSession.autostack@ rp @ ReplSession.told@ not or not if 2drop ret end
    ct-sp @ ct-stack - 0 == if 2drop ret end
    rp-trim rp-first-token
    2dup "import" s= if 2drop ret end
    rp-def-keyword? if ret end
    rp-show-stack
    # (a terminal is told once where the values went)
    rp @ ReplSession.told@ not if
        rp @ 1 ReplSession.told!
        "\e[2m" "[repl] the values stay there for the next line; :stack shows them, :autostack after each line, `puti cr` writes a number" rp-say
    end
end

# How many definitions the input made, whose words are those from that one
# on: the names it has, 1 when all are made from others (an enum's).
[* | from:int] -> [* | n:int]
word rp-made
    0 0
    let from typed all in
        nwords @ from - for i in
            dict from i + Entry.[]
            let e:Entry in
                e.name_len@ 0 > and-if e.name_len@ 2 < or-if e.name@ 2 "__" s= not end end if
                    1 all!
                    e def-name-at addr-file dup if
                        dup File.path@ swap File.path_len@ "<repl>" s= if 1 typed+! end
                    else
                        drop
                    end
                end
            end
        end
        typed all max
    end
end

# An input that ran, whose words are those from that one on: an import kept
# in the session's imports, a definition in its definitions (a main
# replacing the one before).
[*, a:ptr, n:int | from:int] -> [*]
word rp-record
    let from in rp-trim from end
    let a n from in
        a n rp-first-token
        let fa fn in
            fa fn "import" s= if rp @ ReplSession.imports@ a n rp-push rp-imports-n 1 +! ret end
            rp-defs-n from rp-made fa fn rp-def-keyword? max +!
            fa fn rp-def-keyword? not if ret end
        end
        a n rp-defines-main? if
            rp @ ReplSession.defs@ list-make
            let old:CtList new in
                old.count@ for
                    old old.count@ r@ - list-text
                    let da dn in
                        da dn rp-defines-main? not if new da dn rp-push end
                    end
                end
                rp @ new ReplSession.defs!
            end
        end
        ct-tb-n @
        let s in
            rp @ ReplSession.note@ dup if str-text tb-append else drop end
            a n tb-append
            rp @ ReplSession.defs@ ct-tb s + ct-tb-n @ s - rp-push
            ct-tb-n s !
        end
    end
end

# The comment kept is used: nothing of its text stays (:build).
[*] -> [*]
word rp-note-gone
    rp @ ReplSession.note@ dup if str-text 0 fill-bytes else drop end
    rp @ 0 ReplSession.note!
end

# An input that is one line of comment: kept for the definition after it, as
# its documentation.
[*, a:ptr | n:int] -> [* | bool]
word rp-note?
    rp-trim
    let a n in
        n 0 == if 0 ret end
        a u8@ '#' != if 0 ret end
        n for i in a i + u8@ '\n' == if 0 ret end end
        ct-tb-n @
        let s in
            rp @ ReplSession.note@ dup if str-text tb-append else drop end
            a n tb-append '\n' tb-byte
            rp-note-gone
            rp @ ct-tb s + ct-tb-n @ s - ct-str ReplSession.note!
            ct-tb-n s !
        end
        1
    end
end

# --repl [FILE]: the prompt: definitions and the stack's values stay between
# inputs, a definition or block goes on until it is closed; FILE is loaded
# first; :help lists the commands. Each input runs in a child process that
# goes on as the prompt when it succeeds; when it fails (an error ends l2s)
# its parent, as it was before the input, goes on.
[*] -> [*]
word repl-run
    rp-init
    bw-load
    im-note-fds
    "import stdlib.sl\n" "<repl>" compile-text
    argv argc 1 + 8 * + im-session-args
    plg-list @ lint-want @ or if plg-load end
    "L2_REPL_RELOAD" oa-getenv "L2_REPL_RESET" oa-getenv
    let reload reset in
        reload if
            reload dup strlen rp-reload
        else
            reset if
                "\e[2m" "[repl] session reset — fresh VM and dictionary" rp-say
            else
                in-path @ if in-path @ dup strlen rp-load end
                "\e[1m" "[repl] L2 interactive (l2s) — type :help for commands, :quit to exit" rp-say
                "\e[2m" "[repl] state persists across evaluations; :reset to start fresh" rp-say
            end
        end
    end
    repl-loop
end

# The input is a definition with text in its body (raw-texts): 1 when its `end`
# is not there yet, -1 when it is; 0 when it is none.
[*, a:ptr | n:int] -> [* | int]
word rp-text-open
    over + over
    let a e t in
        while t e < and-if t u8@ 32 > end do 1 t+! end
        t a == or-if a e a t rt-opens? not end if 0 ret end
        a e line-end 1 + e min e 0 rt-end-line if -1 else 1 end
    end
end

# What other prompts call their commands, typed alone: the command meant ("" for no
# such one).  A word of that name goes first (`exit`, with a number on the stack).
[*, a:ptr | n:int] -> [*, command:ptr | command_len:int]
word rp-bare-command
    let a n in
        a n match
            ["help" | "?"] => ":help"
            ["quit" | "bye" | "q"] => ":quit"
            ["exit"] => ct-sp @ ct-stack == if ":quit" ret end "" ret
            [_] => "" ret
        end
        a n find-name if 2drop "" end
    end
end

# The prompt, until the input ends.
[*] -> [*]
word repl-loop
    rp @ ReplSession.line@ q( rp-complete ) le_set_completer
    ct-tb-n @
    let s in
        "\e[32m\e[1m" tb-rp-c "l2> " tb-append "\e[0m" tb-rp-c
        s tb-take str-text
    end
    ct-tb-n @
    let s in
        "\e[2m" tb-rp-c "... " tb-append "\e[0m" tb-rp-c
        s tb-take str-text
    end
    0 0
    let pa pn ca cn qa qn in
        begin
            rp @ ReplSession.line@ qn if ca cn else pa pn end 4 le_read
            let la ln in
                ln 0 < if "\n" out-text rp-quit end
                rp @ ReplSession.line@ le_interrupted? if 0 qn! continue end
                la ln rp-trim
                let ta tn in
                    qn 0 == tn 0 > and and-if ta u8@ ':' == ta tn rp-asm-definition? not and end if
                        ta tn rp-command
                        continue
                    end
                    qn 0 == and-if ta tn rp-bare-command let c cc in cc if c cc rp-command end cc end end if continue end
                    tn 0 == if continue end
                end
                # (the pending input: its own buffer, past the builder's)
                qa 0 == if "the REPL's input" grow-table dup rp-input! qa! end
                ln 0 > and-if la ln + 1 - u8@ '\\' == end
                let more in
                    more if -1 ln+! end
                    la qa qn + ln copy-bytes
                    qa qn + ln + '\n' u8!
                    ln 1 + qn+!
                    more if continue end
                end
                # (a definition with text in its body is whole at its `end` line)
                qa qn rp-text-open dup 0 > if drop continue end
                0 == and-if qa qn repl-depth 0 > end if continue end
                # (an effect: its word comes yet)
                qa qn rp-past-effect rp-trim nip 0 == qa qn rp-trim nip 0 > and qa qn rp-open-bracket? or if continue end
                qa qn rp-note? if 0 qn! continue end
                rp @ ReplSession.pid@ and-if qa qn rp-trim rp-first-token rp-def-keyword? end if
                    qa qn rp-send
                    0 qn! continue
                end
                ct-free @ qn ct-alloc
                let mark ba in
                    qa ba qn copy-bytes
                    qn
                    let bn in
                        0 qn!
                        rp-fork if
                            nwords @ ba bn repl-eval
                            let from in ba bn from rp-record end
                            rp-note-gone
                            ba bn rp-autostack
                            # (nothing points to it)
                            ba bn 0 fill-bytes
                        else
                            # (it failed, in its process: nothing of it stays)
                            mark ct-give-back
                        end
                    end
                end
            end
        again
    end
end

# The checks of an input's words and code, from that definition on: an error
# (a word that does something else than its effect says) ends the input, so
# that the word is not defined.  In a process of their own: what they keep goes
# with it.
[* | first:int] -> [*]
word rp-check
    at-warm
    syscall.fork
    let first pid in
        pid 0 > if
            ct-free @ pid rp-wait swap ct-give-back
            0xffff band 256 == if 1 l2s-quit end
            ret
        end
        first fx-told! first kw-told!
        stack-checks
        dg-errs dg-errs @ chk-errs @ + !
        dg-errs @ 0 > opt-dfmt @ or if dg-finish
        else
            # (each input's warnings at once, without their count)
            2 dg-buf dg-n @ write-all dg-n 0 ! dg-warns 0 !
        end
        pid 0 == if 0 l2s-quit end
        0 fx-told! 0 kw-told!
    end
end

# An input: compiled as the library's eval reads a text (definitions
# compiled, the code outside them each run a word of its own, in order), then
# its code run on the stack the earlier inputs left, as a program runs (a
# string its address and length; not the definitions' macros).
[*, a:ptr | n:int] -> [*]
word repl-eval
    ct-rtstr 0 !
    nwords @
    let a n first in
        top-list @ 0 == if "top-list" grow-table top-list swap ! end
        top-cnt 0 !
        top-eval 2 !
        fv-done fv-n @ !
        # (the file of what is put at its end)
        plg-files nfiles @ ! at-end 0 !
        a n "<repl>" compile-text
        top-eval 0 !
        # (what compile-time code put at its end: a q( ... )'s word and block)
        tail-n @ if compile-tail end
        fv-nv @ if fv-define dg-errs @ 0 > if dg-finish end end
        eval-read
        first rp-check
        top-cnt @
        let k in
            0
            let i in
                while i k < do
                    # (its body read to where it ends, no end after it: the
                    # input's end ends it)
                    top-list @ i 8 * + @
                    # (only immediate words, which made nothing: they ran
                    # when it was read)
                    dup lw-rec dup Def.logged@ if dup Def.ops@ swap Def.ops_end@ == else drop 0 end if
                        drop
                    else
                        dup Entry.ct@
                        let rr:CtBody in
                            rr if rr.until@ rr.end! 4 rr.ends! end
                        end
                        dup ko-before dup repl-call ko-after
                    end
                    1 i+!
                end
            end
        end
        top-cnt 0 !
    end
end

# A run word of an input called on the session's stack.
[* | entry:Entry] -> [*]
word repl-call
    let e in
        ct-floor @ ct-args @ ct-eb-base @ emit-direct @
        let ofl oargs oeb odir in
            ct-floor ct-stack !
            ct-args 0 ! emit-direct 0 !
            ct-eb-base ct-eb-n @ !
            ct-rtstr 1 !
            e ct-call
            ct-rtstr 0 !
            ct-eb-n ct-eb-base @ !
            ct-floor ofl ! ct-args oargs ! ct-eb-base oeb ! emit-direct odir !
        end
    end
end
