# What a library that makes definitions from others needs of l2s (template.sl):
# the definitions of a block, the comment above a token, the
# definition being read, tokens put in the input as an expansion of a name,
# and a documentation for a word compile-time code makes.

# ---- The definition being read ----------------------------------------------

#b-parser-definition [*] -> [*]
# ct-parser-definition [*] -> [* | name]: the definition the parser is in, nil
# at the top level.
word b-parser-definition
    cur-def @
    let d:Entry in
        d 0 == d top-entry @ == or if 7 0 cpush ret end
        d.name@ d.name_len@
        let a n in
            a n "__l2s_top_" starts? if 7 0 else 1 a n ct-str end cpush
        end
    end
end

# ---- The tokens of a block of definitions -----------------------------------

# The forms ct-parser-register-definition-form named: a smap, a cell each
# (0: an eval that failed registered it).
global df-names

#df-lists? [*] -> [* | flag:flag]
# The token starts a definition that lists names up to its first `end`.
word df-lists?
    "struct" tok= "cstruct" tok= or "cunion" tok= or if 1 ret end
    df-names @ if df-names @ tok @ tok-len @ smap_get rot drop if @ else drop 0 end else 0 end
end

#b-definition-form [*] -> [*]
# ct-parser-register-definition-form [* | name] -> [*]
word b-definition-form
    "ct-parser-register-definition-form" "name" cpop-nonempty str-text
    df-names @ 0 == if 8 smap_new df-names! end
    let a n in
        df-names @ a n smap_get rot drop not if
            drop 8 halloc dup 0 !
            df-names @ a n 3 pick smap_set drop
        end
        dup ev-keep-cell 1 !
    end
end

#df-next [* | list:List] -> [* | ok:flag]
# The next token added to the list (0: the input ended).
word df-next
    token
    let l:List in
        tok-len @ 0 == if 0 ret end
        l 3 tok-value list-push
        1
    end
end

#df-body [* | list:List] -> [* | ok:flag]
# The tokens of a body up to its `end`, that too.
word df-body
    0 -1
    let l:List depth elm in
        begin
            l df-next not if 0 ret end
            depth elm blk-step elm! dup depth! 0 < if 1 ret end
        again
    end
    0
end

#df-until [*, list:List, addr:ptr | n:int] -> [* | ok:flag]
# The tokens up to the first one of that text outside a quotation, that too.
word df-until
    0
    let l:List a n quoted in
        begin
            l df-next not if 0 ret end
            "`" tok= if 1 quoted - quoted!
            elif quoted not tok @ tok-len @ a n s= and if 1 ret end
        again
    end
    0
end

#df-asm [* | list:List] -> [* | ok:flag]
# The tokens of an :asm definition up to the brace that closes its code.
word df-asm
    0
    let l:List depth in
        begin
            l df-next not if 0 ret end
            "{" tok= if depth 1 + depth!
            elif "}" tok= if
                depth 1 - depth!
                depth 0 <= if 1 ret end
            end
        again
    end
    0
end

#df-form [* | list:List] -> [* | ok:flag]
# The rest of the definition or block the token starts (its first token in the
# list already), 1 when it starts none.
word df-form
    let l:List in
        "word" tok= if l df-next if l df-body else 0 end ret end
        ":asm" tok= if l df-asm ret end
        "macro" tok= if l ";" df-until ret end
        df-lists? if l "end" df-until ret end
        "static-assert" tok= "if" tok= or "while" tok= or "for" tok= or "begin" tok= or "with" tok= or
        "match" tok= or block-opener? or if l df-body ret end
        1
    end
end

#b-collect-definitions [*] -> [*]
# ct-parser-collect-definitions [*] -> [*, parts | found]
word b-collect-definitions
    flush-direct
    list-make 0 0 0
    let parts:List private decl l:List in
        begin
            token
            tok-len @ 0 == if break end
            "end" tok= private 0 == and if 2 parts cpush 1 cpush-int ret end
            # (the rest of an extern's line: a C declaration)
            decl decl tok-line @ == and if l 3 tok-value list-push continue end
            0 decl!
            list-make l! l 3 tok-value list-push
            parts 2 l list-push
            "end" tok= if private 1 - private!
            elif "private" tok= if private 1 + private!
            elif "extern" tok= "callback" tok= or if tok-line @ decl!
            elif l df-form not if break end
        again
        2 parts cpush 0 cpush-int
    end
end

# ---- The comment above a token ----------------------------------------------

#cm-line-start [*, floor:ptr | p:ptr] -> [* | start:ptr]
# The start of the line p is on.
word cm-line-start
    let fl p in
        while p fl > if p 1 - c@ '\n' != else 0 end do p 1 - p! end
        p
    end
end

#cm-above [*, file:File | at:ptr] -> [*, addr:ptr | n:int]
# The comment lines just above the line of the text at that address (0 0:
# none); lines of modifiers alone may be between them.
word cm-above
    let f:File at in
        f.start@ at cm-line-start 0
        let ls stop in
            begin
                ls f.start@ <= if break end
                ls 1 - f.start@ over cm-line-start
                let e s in
                    s
                    let t in
                        while t e < if t c@ c-space? else 0 end do t 1 + t! end
                        t e < if t c@ '#' == else 0 end if
                            stop 0 == if e stop! end
                        else
                            stop if break end
                            s e s - fx-modifiers? not if break end
                        end
                        s ls!
                    end
                end
            again
            stop 0 == if 0 0 ret end
            # (modifiers' lines above the comment's first are not read)
            ls stop ls -
        end
    end
end

#cm-text [*, addr:ptr | n:int] -> [*]
# The comment's lines into ct-tb, each without its indentation.
word cm-text
    let a n in
        begin
            while n 0 > if a c@ dup ' ' == swap '\t' == or else 0 end do a 1 + a! n 1 - n! end
            a n '\n' index_of_byte dup 0 < if drop n end
            let k in
                a k
                while dup 0 > if 2dup + 1 - c@ c-space? else 0 end do 1 - end
                tb-append
                k n >= if break end
                '\n' tb-byte
                a k + 1 + a! n k - 1 - n!
            end
        again
    end
end

#cm-origin-place [* | token:TokenValue] -> [*, file:File | at:ptr]
# Where the line of a token made from an origin starts, in the text of the
# origin's file (0 0: no origin, or the file was not read).
word cm-origin-place
    TokenValue.origin@ let o in
        o 0 == if 0 0 ret end
        o "path" map-lookup drop swap 1 == if str-text else drop 0 0 end
        o "start_line" map-lookup drop nip
        let a n line in
            n 0 == if 0 0 ret end
            nfiles @ for
                nfiles @ r@ - files entry let f:File in
                    f file-abs-path norm-path str-text a n s= if
                        f.start@ let p in
                            line 1 - for
                                while p f.end@ < if p c@ '\n' != else 0 end do p 1 + p! end
                                p 1 + p!
                            end
                            p f.end@ < if f p else 0 0 end ret
                        end
                    end
                end
            end
            0 0
        end
    end
end

#b-token-comment [*] -> [*]
# token-comment [* | token] -> [* | text]
word b-token-comment
    3 cpop-kind dup TokenValue.at@
    dup if nip addr-place else drop as TokenValue cm-origin-place end
    let f at in
        f 0 == if 7 0 cpush ret end
        f at cm-above
        let a n in
            n 0 == if 7 0 cpush ret end
            ct-tb-n @
            let s in
                a n cm-text
                1 s tb-take cpush
            end
        end
    end
end

# ---- A word's documentation -------------------------------------------------

global dc-tab       # the names' documentation compile-time code gave (a smap of Texts)

#dc-find [* | entry:Entry] -> [*, addr:ptr | n:int]
# What ct-definition-set-doc gave the word (0 0: nothing).
word dc-find
    let e:Entry in
        dc-tab @ 0 == if 0 0 ret end
        dc-tab @ e.name@ e.name_len@ smap_get rot drop
        if dup Text.at@ swap Text.len@ else drop 0 0 end
    end
end

#b-set-doc [*] -> [*]
# ct-definition-set-doc [*, name | text] -> [*]
word b-set-doc
    "ct-definition-set-doc" cpop-string-for str-text c-copy-n
    "ct-definition-set-doc" "name" cpop-nonempty str-text
    dc-tab @ 0 == if 16 smap_new dc-tab! end
    let t tn a n in
        dc-tab @ a n smap_get rot drop not if
            drop Text.size halloc dup 0 Text.at! dup 0 Text.len!
            dc-tab @ a n 3 pick smap_set drop
        end
        let d:Text in
            d.at.addr ev-keep-cell d.len.addr ev-keep-cell
            t d.at! tn d.len!
        end
    end
end

#cm-doc [*, addr:ptr, n:int, name:ptr | name-n:int] -> [*]
# The comment's lines into ct-tb without their `#` and the space after it, and
# without its `#name [...] -> [...]` line.
word cm-doc
    0
    let a n na nn any in
        begin
            while n 0 > if a c@ dup ' ' == swap '\t' == or else 0 end do a 1 + a! n 1 - n! end
            a n '\n' index_of_byte dup 0 < if drop n end
            let k in
                k nn 1 + > if a 1 + nn na nn s= if a nn + 1 + c@ c-space? else 0 end else 0 end
                if a k "->" has-text? else 0 end not if
                    any if '\n' tb-byte end 1 any!
                    k 1 > if a 1 + c@ ' ' == else 0 end if 2 else 1 end
                    let skip in
                        a skip + k skip - 0 max
                        while dup 0 > if 2dup + 1 - c@ c-space? else 0 end do 1 - end
                        tb-append
                    end
                end
                k n >= if break end
                a k + 1 + a! n k - 1 - n!
            end
        again
    end
end

#def-doc [* | entry:Entry] -> [*, addr:ptr | n:int]
# The word's documentation: what ct-definition-set-doc gave it, else the
# comment above it (cm-doc); 0 0 when it has none.
word def-doc
    let e:Entry in
        e dc-find dup if ret end 2drop
        e def-keyword-place
        let f at in
            f 0 == if 0 0 ret end
            f at cm-above
            let a n in
                n 0 == if 0 0 ret end
                ct-tb-n @
                let s in
                    a n e.name@ e.name_len@ fx-source-name cm-doc
                    s tb-take str-text
                end
            end
        end
    end
end

#b-doc [*] -> [*]
# ct-definition-doc [* | name] -> [* | text]
word b-doc
    "ct-definition-doc" cpop-string-for str-text find-name
    dup if def-doc else 0 end
    let a n in n if 1 a n ct-str else 7 0 end cpush end
end

#def-keyword-place [* | entry:Entry] -> [*, file:File | at:ptr]
# Where the word that defines it is, when a file has its definition as it is
# (0 0: compile-time code made it, or it is built in).
word def-keyword-place
    lw-rec
    let r:Def in
        r.at@ if r.intext@ else 0 end if r.file@ r.at@ else 0 0 end
    end
end

# ---- Tokens put in the input as an expansion --------------------------------

global xi-kind      # ct-parser-inject-as's running (Region's; xi-name 0: none)
global xi-kindn
global xi-name
global xi-namen
global xi-site
global xi-siten

#b-inject-as [*] -> [*]
# ct-parser-inject-as [*, tokens, kind, name | site] -> [*]
word b-inject-as
    3 cpop-kind
    "ct-parser-inject-as" "name" cpop-nonempty str-text c-copy-n
    "ct-parser-inject-as" "kind" cpop-nonempty str-text c-copy-n
    let t:TokenValue na nn ka kn in
        ka xi-kind! kn xi-kindn! na xi-name! nn xi-namen!
        t.place@ xi-site! t.len@ xi-siten! 1 xi-used!
    end
    b-inject
    0 xi-name!
end

#xi-region [*, start:ptr | end:ptr] -> [*]
# The text of ct-parser-inject-as's tokens: a region whose tokens have the
# lines they were written at.
word xi-region
    xi-kind @ xi-kindn @ xi-name @ xi-namen @ xi-site @ xi-siten @ 0 -1 xr-add
    xr-n @ xr-at 1 Region.lines!
end

global xi-used      # ct-parser-inject-as ran

#tok-at [*] -> [*, line | col]
# The token's line and column, where it was written (of one
# ct-parser-inject-as put in the input).
word tok-at
    xi-used @ if tok-place drop 1 + else tok-line @ tok-column end
end

#dsp-at [*] -> [*, line | col]
# And of the token dispatched last.
word dsp-at
    xi-used @ if dsp @ addr-place let f p in f if f p file-line-of p col-of ret end end end
    dsp-line @ dsp @ col-of
end

#xi-fail-place [*, file | line] -> [*, file | line]
# An error at a token of such a text: where that was written.
word xi-fail-place
    let f l in
        f file @ == l tok-line @ == and if tok @
        elif f dsp-file @ == l dsp-line @ == and if dsp @
        else f l ret end
        let a in
            a addr-file if f l ret end
            a xr-find dup if Region.lines@ end not if f l ret end
            # (from the token's start, a kind in it being named)
            0 let k in
                while k 256 < if a k - ao-find 0 == else 0 end do k 1 + k! end
                a k - addr-place over if k + dup c@ a c@ != if k - end end
            end
            let g p in
                g 0 == if f l ret end
                dg-col @ if dg-col p col-of ! dg-line g p file-line-of ! end
                g g p file-line-of
            end
        end
    end
end

#xi-outer [* | addr:ptr] -> [* | region:Region]
# The innermost of those texts the address is in, through the texts made in
# it (0: none).
word xi-outer
    let a in
        64 for
            a 0 == if 0 ret end
            a addr-file if 0 ret end
            a xr-find
            let r:Region in
                r if
                    r.lines@ if r ret end
                    r.trig@ a!
                elif gen-at GenAt.at@ if a gen-at GenAt.start@ >= a gen-at GenAt.end@ < and else 0 end if
                    gen-at GenAt.at@ a!
                else
                    a ao-template a!
                end
            end
        end
        0
    end
end

#xi-tb [* | region:Region] -> [*]
# "KIND 'NAME' at PATH:LINE" (where it was put in the input) into ct-tb.
word xi-tb
    let r:Region in
        r.kind@ r.kind_len@ tb-append " '" tb-append
        r.name@ r.name_len@ fx-source-name tb-append '\'' tb-byte
        r.trig@ addr-place
        let f a in
            f if " at " tb-append f f a file-line-of pg-place end
        end
    end
end

#xi-notes [* | addr:ptr] -> [*]
# A note for each expansion of the kind the text at the address is in, the
# innermost first.
word xi-notes
    let a in
        32 for
            a xi-outer
            let r:Region in
                r 0 == if ret end
                ct-tb-n @
                let s in
                    "in " tb-append r xi-tb
                    s tb-take str-text note+
                end
                r.trig@ a!
            end
        end
    end
end

#xi-def-tb [* | entry:Entry] -> [*]
# " (KIND 'NAME' at PATH:LINE)" into ct-tb, for a warning on a line of its own
# about a word such an expansion made.
word xi-def-tb
    xr-n @ 0 == if drop ret end
    def-name-at xi-outer
    let r in
        r if " (" tb-append r xi-tb ')' tb-byte end
    end
end

#xi-def-notes [* | entry:Entry] -> [*]
# The definition's xi-notes.
word xi-def-notes
    xr-n @ 0 == if drop ret end
    def-name-at xi-notes
end

# ---- A part of a string -----------------------------------------------------

#b-string-slice [*] -> [*]
# string-slice [*, text, start | end] -> [* | text]: code points start to
# end, as list-slice takes them.
word b-string-slice
    0 cpop-kind 0 cpop-kind cpop-text
    let en st a n in
        a n cp-count
        let k in
            en 0 < if en k + en! end st 0 < if st k + st! end
            en 0 max k min en! st 0 max en min st!
        end
        a n st cp-offset
        let from in
            1 a from + a n en cp-offset from - ct-str cpush
        end
    end
end

#b-expand [* | op] -> [*]
word b-expand
    match
        [0] => b-parser-definition [1] => b-definition-form [2] => b-collect-definitions
        [3] => b-token-comment [4] => b-set-doc [5] => b-doc [6] => b-inject-as [_] => b-string-slice
    end
end
