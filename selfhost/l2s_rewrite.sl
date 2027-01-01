# Of l2s.sl, the compiler, which imports this file in its place: rewrites.

# ---- Rewrites
#
# Reader and grammar rewrites: a rule's pattern is matched on the tokens from
# the one the parser dispatches (reader rules first, then grammar rules), and
# the tokens it matched are replaced by its replacement, read next (Rule). 
# The rules of a stage are kept by priority, then order.  A handle is a value
# of kind 9 (a rule's id).
#
# A body read later (a compile-time word's, an inline word's) is read with
# the rules in force at its definition: when they change, the bodies
# defined since the last change are searched for a match of them; with
# none, a body is read without rewrites (its record's rule epoch -1), else
# with the rules, the token hooks and the packs as they were then (it is
# the address of a copy of them, see rw-save).

# The stage's rules.
[* | stage:int] -> [* | addr:ptr]
word rw-arr 0x80000 * rw-rules + end

# Their number.
[* | stage:int] -> [* | addr:ptr]
word rw-n 8 * rw-nrules + end


[*] -> [*]
word rw-init
    rw-ready @ if
        ret
    end
    rw-ready 1 !
    rw-max 100000 !
    rw-loopdet 1 !
    2
    for
        list-make
        dup 1 "default" ct-str list-push
        r@ 1 - 8 * rw-pipes + swap !
    end
end

# The rules change: the bodies read later classified first.
[*] -> [*]
word rw-changed
    rw-init
    # (by a body read with the rules as they were: they change for the rest
    # of it, the change made when it was defined)
    rw-snap @ if ret end
    ev-rules @ 1 == if rw-keep ev-rules! end
    rw-classify
    rw-epoch ev-keep-cell rw-epoch rw-epoch @ 1 + !
end

# The token hooks are about to change: the bodies read with them are read again
# with them as they are (see rw-classify).
[*] -> [*]
word rw-hook-changed
    hk-chg 1 ! rw-changed hk-chg 0 !
end

[* | stage:int] -> [*, addr:ptr | n:int]
word stage-name
    if "grammar" else "reader" end
end

# (fails) "STAGE rewrite 'NAME' (handle ID) MSG".
[*, addr:ptr, n:int | rule:Rule] -> [*]
word rw-fail
    let ma mn r:Rule in
        ct-tb-n @
        let s in
            r.stage@ stage-name tb-append " rewrite '" tb-append r.name@ str-text tb-append
            "' (handle " tb-append r.id@ tb-dec ") " tb-append ma mn tb-append
            s tb-take str-text 0 0 file @ tok-line @ fail-at
        end
    end
end

# (fails) rw-fail's message of the rule's guard: "guard 'NAME': MSG".
[*, addr:ptr, n:int | rule:Rule] -> [*]
word guard-fail
    let ma mn r:Rule in
        ct-tb-n @
        let s in
            "guard '" tb-append r.guard@ str-text tb-append "': " tb-append ma mn tb-append
            s tb-take str-text r rw-fail
        end
    end
end

# (fails).
[*, addr:ptr | n:int] -> [*]
word rw-error 0 0 file @ tok-line @ fail-at end noreturn

[* | int] -> [* | bool]
word c-digit? is? ['0'..'9'] end

# $NAME, $*NAME or $NUMBER, with :CONSTRAINT (cp-var,
# cp-name, cp-cons: whether it is $*, the name, the constraint or 0).
[*, addr:ptr | n:int] -> [* | bool]
word capture-parts
    1
    let a n i in
        cp-var 0 !
        a n i byte-at '*' == if
            cp-var 1 !
            1 i+!
        end
        i
        let st in
            a n i byte-at
            let c in
                c c-digit? if
                    while a n i byte-at c-digit? do
                        1 i+!
                    end
                else
                    c c-alpha? c '_' == or not if
                        0 ret
                    end
                    begin
                        a n i byte-at
                        let d in
                            d c-alpha? d c-digit? or d '_' == or not if
                                break
                            end
                        end
                        1 i+!
                    again
                end
            end
            cp-name a st + i st - ct-str !
            cp-cons 0 !
            i n < if
                a i + u8@ ':' != if
                    0 ret
                end
                cp-cons a i + 1 + n i - 1 - ct-str !
            end
            1
        end
    end
end

[* | c:int] -> [* | bool]
word quant? is? ['?' | '*' | '+'] end

# The element's least and most count for its quantifier.
[*, el:RuleElem | q:int] -> [*]
word quantify
    let el:RuleElem q in
        1 el.min! 1 el.max!
        q '?' == if
            0 el.min!
        end
        q '*' == if
            0 el.min! -1 el.max!
        end
        q '+' == if
            -1 el.max!
        end
    end
end

# (fails) the element is invalid.
[*, rec:StrRec, addr:ptr | n:int] -> [*]
word rw-bad-piece
    let r ma mn in
        ct-tb-n @
        let s in
            "invalid rewrite pattern element '" tb-append r str-text tb-append "': " tb-append
            ma mn tb-append
            s tb-take str-text rw-error
        end
    end
end

# A pattern's element read.
[*, rec:StrRec | el:RuleElem] -> [*]
word rw-parse-piece
    let r el:RuleElem in
        r str-text
        let a n in
            n 0 == if
                r "pattern elements must be nonempty strings" rw-bad-piece
            end
            0 el.constraint! 0 el.negated! 0 el.seq!
            a u8@ '!' == n 1 > and if
                1 el.negated!
                1 a+! -1 n+!
            end
            a u8@ '\\' == if
                n 1 == if
                    r "an element of only '\\' is invalid" rw-bad-piece
                end
                0 el.kind! a 1 + n 1 - ct-str el.text! 1 el.min! 1 el.max!
                ret
            end
            a u8@ '$' == n 1 > and if
                0
                let q in
                    n 2 > if
                        a n + 1 - u8@ quant? if
                            a n + 1 - u8@ q!
                            -1 n+!
                        end
                    end
                    a n capture-parts not if
                        r "malformed capture; write '\\' before it to match the text literally" rw-bad-piece
                    end
                    cp-cons @ if
                        cp-cons @ str-text constraint-id
                        let cid in
                            cid 9 == if
                                r "the 'syntax' constraint is only valid in match patterns; rewrites see Tokens"
                                rw-bad-piece
                            end
                            cid 0 == if
                                r "unknown constraint; use one of any, char, float, ident, int, literal, number, string"
                                rw-bad-piece
                            end
                            cid el.constraint!
                        end
                    end
                    el.negated@ if
                        cp-var @ q 0 != or if
                            r "negation cannot combine with a variadic capture or a quantifier" rw-bad-piece
                        end
                    end
                    cp-var @ q 0 != and if
                        r "a '$*' sequence capture cannot take a quantifier" rw-bad-piece
                    end
                    2 el.kind! cp-name @ el.text!
                    el.negated@ if
                        1 el.min! 1 el.max!
                        ret
                    end
                    cp-var @ if
                        0 el.min! -1 el.max! 1 el.seq!
                        ret
                    end
                    el q quantify
                    q 0 != el.seq!
                end
                ret
            end
            a n "*" s= if
                el.negated@ if
                    r "the wildcard '*' cannot be negated" rw-bad-piece
                end
                1 el.kind! "*" ct-str el.text! 1 el.min! 1 el.max!
                ret
            end
            0
            let q in
                n 1 > if
                    a n + 1 - u8@ quant? if
                        a n + 1 - u8@ q!
                        -1 n+!
                        a n "*" s= if
                            r "the wildcard '*' cannot take a quantifier; write '\\*' for a literal '*'" rw-bad-piece
                        end
                        el.negated@ if
                            r "negation cannot combine with a quantifier" rw-bad-piece
                        end
                    end
                end
                0 el.kind! a n ct-str el.text!
                el q quantify
            end
        end
    end
end

# A list of strings.
[*, kind:int | payload:any] -> [* | bool]
word str-list?
    swap 2 != if drop 0 ret end
    0
    let l i in
        while i l @ < do
            l i list-at Value.kind@ 1 != if 0 ret end
            1 i+!
        end
    end
    1
end

# A rewrite input's lexeme list (copied), for a message.
[*, kind:int | payload:any] -> [* | list:CtList]
word rw-input-list
    let k v in
        k v str-list? not if
            ct-tb-n @
            let s in
                "[rewrite-input-invalid] " tb-append tb-top-frame
                ": lexeme-list must be a list of strings, got " tb-append k kind-text tb-append
                s tb-take str-text rw-error
            end
        end
        k v "lexeme-list" rw-strings
    end
end

# A list of strings (copied; what it is, for
# the message).
[*, kind:int, payload:any, addr:ptr | n:int] -> [* | list:CtList]
word rw-strings
    let k v wa wn in
        k 2 != if
            ct-tb-n @
            let s in
                "[rewrite-pattern-invalid] rewrite " tb-append wa wn tb-append " must be a list of strings, got " tb-append
                k kind-text tb-append
                s tb-take str-text rw-error
            end
        end
        0
        let i in
            while i v @ < do
                v i list-at Value.kind@ 1 != if
                    ct-tb-n @
                    let s in
                        "rewrite " tb-append wa wn tb-append
                        " must be a list of strings, got a " tb-append
                        v i list-at Value.kind@ kind-text tb-append " in it" tb-append
                        s tb-take str-text rw-error
                    end
                end
                1 i+!
            end
        end
        v list-copy
    end
end

# multi, or -1: the shape of the capture of that name.
[*, rule:Rule | name-rec:StrRec] -> [* | multi:int]
word rw-shape
    -1
    let r:Rule nm shape in
        0
        let i in
            while i r.nelems@ < do
                r.elems@ i RuleElem.[]
                let el:RuleElem in
                    el.kind@ 2 == el.negated@ 0 == and if
                        el.text@ str-text nm str-text s= if
                            el.seq@ shape!
                        end
                    end
                end
                1 i+!
            end
        end
        shape
    end
end

# (fails) when a capture's name binds two shapes.
[* | rule:Rule] -> [*]
word rw-check-shapes
    let r:Rule in
        0
        let j in
            while j r.nelems@ < do
                r.elems@ j RuleElem.[]
                let a:RuleElem in
                    a.kind@ 2 == a.negated@ 0 == and if
                        0
                        let k in
                            while k j < do
                                r.elems@ k RuleElem.[]
                                let b:RuleElem in
                                    b.kind@ 2 == b.negated@ 0 == and if
                                        a.text@ str-text b.text@ str-text s=
                                        a.seq@ b.seq@ != and if
                                            ct-tb-n @
                                            let s in
                                                "rewrite capture '" tb-append a.text@ str-text tb-append
                                                "' mixes single-token and sequence shapes" tb-append
                                                s tb-take str-text rw-error
                                            end
                                        end
                                    end
                                end
                                1 k+!
                            end
                        end
                    end
                end
                1 j+!
            end
        end
    end
end

# A replacement's element read.
[*, rule:Rule, rec:StrRec | p:RulePart] -> [*]
word rw-parse-repl
    let r t p:RulePart in
        t str-text
        let a n in
            n 0 == if
                "rewrite replacement elements must be nonempty strings" rw-error
            end
            a u8@ '\\' == if
                n 1 == if
                    "a replacement element of only '\\' is invalid" rw-error
                end
                0 p.kind! a 1 + n 1 - ct-str p.text!
                ret
            end
            a u8@ '$' != n 1 == or if
                0 p.kind! t p.text!
                ret
            end
            a n capture-parts cp-cons @ 0 == and not if
                ct-tb-n @
                let s in
                    "invalid replacement reference '" tb-append a n tb-append
                    "': references are '$name' or '$*name' without a constraint; write '\\" tb-append
                    a n tb-append "' for the literal" tb-append
                    s tb-take str-text rw-error
                end
            end
            r cp-name @ rw-shape
            let shape in
                shape 0 < if
                    ct-tb-n @
                    let s in
                        "replacement reference '" tb-append a n tb-append
                        "' is not bound by the pattern" tb-append
                        s tb-take str-text rw-error
                    end
                end
                shape cp-var @ != if
                    ct-tb-n @
                    let s in
                        "replacement reference '" tb-append a n tb-append
                        cp-var @ if
                            "' needs a sequence capture; '$" tb-append cp-name @ str-text tb-append
                            "' binds one token" tb-append
                        else
                            "' needs a single-token capture; '" tb-append cp-name @ str-text tb-append
                            "' binds a sequence, use '$*" tb-append cp-name @ str-text tb-append "'" tb-append
                        end
                        s tb-take str-text rw-error
                    end
                end
                cp-var @ if 2 else 1 end p.kind!
                cp-name @ p.text!
            end
        end
    end
end

[*, pattern:CtList | replacement:CtList] -> [* | rule:Rule]
word rw-compile
    144 ct-alloc
    let pat rep r:Rule in
        pat r.pattern! rep r.replacement!
        pat CtList.count@ r.nelems!
        pat CtList.count@ 1 max RuleElem.size * ct-alloc r.elems!
        0 0
        let total i in
            while i pat @ < do
                pat i list-at Value.payload@ r.elems@ i RuleElem.[] rw-parse-piece
                r.elems@ i RuleElem.[] RuleElem.min@ total+!
                1 i+!
            end
            r rw-check-shapes
            total 1 < if
                "[rewrite-pattern-invalid] a rewrite pattern must match at least one token" rw-error
            end
        end
        pat CtList.count@ 1 + 8 * ct-alloc r.least!
        r.least@ pat CtList.count@ 8 * + 0 !
        pat @
        for
            r.least@ r@ 1 - 8 * +
            dup 8 + @ r.elems@ r@ 1 - RuleElem.[] RuleElem.min@ + !
        end
        rep CtList.count@ r.nparts!
        rep CtList.count@ 1 max RulePart.size * ct-alloc r.parts!
        0
        let i in
            while i rep @ < do
                r rep i list-at Value.payload@ r.parts@ i RulePart.[] rw-parse-repl
                1 i+!
            end
        end
        0 r.priority! 1 r.enabled! "default" ct-str r.pipeline! 0 r.guard! 0 r.pack!
        0 r.applied!
        r
    end
end

# Rule a goes before rule b.
[*, a:Rule | b:Rule] -> [* | bool]
word rw-before?
    let a:Rule b:Rule in
        a.priority@ b.priority@ != if
            a.priority@ b.priority@ > ret
        end
        a.order@ b.order@ <
    end
end

# Its rules by priority, then order.
[* | stage:int] -> [*]
word rw-sort
    dup rw-arr swap rw-n @
    let arr n in
        1
        let i in
            while i n < do
                arr i 8 * + @ i
                let x:Rule j in
                    begin
                        j 0 == if
                            break
                        end
                        x arr j 1 - 8 * + @ rw-before? not if
                            break
                        end
                        arr j 8 * + arr j 1 - 8 * + @ !
                        -1 j+!
                    again
                    arr j 8 * + x !
                end
                1 i+!
            end
        end
    end
end

# name and owner may be 0.
[*, stage:int, name:any, pattern:CtList, replacement:CtList | owner:Pack] -> [* | id:int]
word rw-register
    let st nm pat rep own in
        rw-changed
        pat rep rw-compile
        let r:Rule in
            st r.stage!
            rw-next rw-next @ 1 + !
            rw-next @ r.id!
            rw-next @ r.order!
            nm 0 == if
                ct-tb-n @
                let s in
                    st stage-name tb-append "-rewrite-" tb-append rw-gen @ tb-dec
                    rw-gen rw-gen @ 1 + !
                    s tb-take nm!
                end
            end
            nm r.name!
            own r.pack!
            st rw-arr st rw-n @ 8 * + r !
            st rw-n dup @ 1 + !
            rw-total rw-total @ 1 + !
            st rw-sort
            r.id@
        end
    end
end

# rule, or 0.
[* | id:int] -> [* | rule:any]
word rw-resolve
    let id in
        0
        let st in
            while st 2 < do
                0
                let i in
                    while i st rw-n @ < do
                        st rw-arr i 8 * + @
                        dup @ id == if
                            ret
                        end
                        drop
                        1 i+!
                    end
                end
                1 st+!
            end
        end
        0
    end
end

# The pipeline is active.
[*, stage:int, addr:ptr | n:int] -> [* | bool]
word pipe-active?
    let st a n in
        st 8 * rw-pipes + @
        0
        let l i in
            while i l @ < do
                l i list-at Value.payload@ str-text a n s= if
                    1 ret
                end
                1 i+!
            end
        end
        0
    end
end

[* | rule:Rule] -> [* | bool]
word rw-eligible?
    let r:Rule in
        r.enabled@ 0 == if
            0 ret
        end
        r.stage@ r.pipeline@ str-text pipe-active? not if
            0 ret
        end
        r.pack@ 0 == if
            1 ret
        end
        r.pack@ pack-active?
    end
end

# ---- Matching, on a window of the parser's tokens (tw: WinToken)

# The window starts at the parser's token (the tokens read so far kept in
# its entry: a rewrite's are read in the matched tokens' place).
[*] -> [*]
word tw-start
    tw dup tok @ WinToken.at! dup tok-len @ WinToken.len! dup tok-count @ WinToken.tokens! WinToken.after.addr lex-save
    tw-n 1 ! tw-eof 0 ! tw-split 0 !
    # (the rules see a quotation as its backticks and tokens: the window
    # starts at its backtick, the parser's token kept to go back to)
    quote-tok? if
        tw-orig lex-save
        tw-split 1 !
        tw 1 WinToken.len!
        tw tok @ 1 + WinToken.after.cur! tw tok-line @ WinToken.after.line! tw 1 WinToken.after.tok_len!
    end
end

# The lexer after the parser's token (no rule matched).
[*] -> [*]
word tw-restore tw-split @ if tw-orig else tw WinToken.after.addr end lex-load end

# Token i is there (read when it is needed).
[* | i:int] -> [* | bool]
word tw-has
    let i in
        begin
            i tw-n @ < if
                1 ret
            end
            tw-eof @ if
                0 ret
            end
            tw tw-n @ 1 - WinToken.[] WinToken.after.addr lex-load
            # (a backtick a token of its own)
            raw-bq @ >r raw-bq 1 ! token r> raw-bq swap !
            tok-len @ 0 == if
                tw-eof 1 !
                0 ret
            end
            tw tw-n @ WinToken.[]
            dup tok @ WinToken.at! dup tok-len @ WinToken.len! WinToken.after.addr lex-save
            tw-n tw-n @ 1 + !
        again
    end
end

# At least n tokens.
[* | n:int] -> [* | bool]
word tw-avail?
    dup 0 <= if
        drop 1 ret
    end
    1 - tw-has
end

[* | i:int] -> [*, addr:ptr | n:int]
word tw-lexeme tw swap WinToken.[] dup WinToken.at@ swap WinToken.len@ end

[*, i:int | j:int] -> [* | bool]
word tw-same tw-lexeme rot tw-lexeme s= end

# The element takes token i.
[*, el:RuleElem | i:int] -> [* | bool]
word rw-accepts
    let el:RuleElem i in
        i tw-lexeme
        let a n in
            el.kind@ 0 == if
                a n el.text@ str-text s= ret
            end
            el.kind@ 1 == el.constraint@ 2 < or if
                1 ret
            end
            a n el.constraint@ lexeme-kind?
        end
    end
end

# i, or -1: the capture of that name.
[* | name:StrRec] -> [* | i:int]
word cap-find
    let nm in
        0
        let i in
            while i rw-ncap @ < do
                rw-caps i Capture.[] Capture.name@ str-text nm str-text s= if
                    i ret
                end
                1 i+!
            end
        end
        -1
    end
end

# The element's capture of those tokens (a name bound
# again must take the same lexemes).
[*, el:RuleElem, pos:int | count:int] -> [* | bool]
word cap-bind
    let el:RuleElem pos cnt in
        el.kind@ 2 != if
            1 ret
        end
        el.text@ cap-find
        let at in
            at 0 >= if
                rw-caps at Capture.[]
                let c:Capture in
                    c.seq@ if
                        c.count@ cnt != if
                            0 ret
                        end
                        0
                        let k in
                            while k cnt < do
                                c.at@ k + pos k + tw-same not if
                                    0 ret
                                end
                                1 k+!
                            end
                        end
                        1 ret
                    end
                    c.at@ pos tw-same ret
                end
            end
            rw-caps rw-ncap @ Capture.[]
            dup el.text@ Capture.name!
            dup el.seq@ Capture.seq!
            dup pos Capture.at!
            cnt Capture.count!
            rw-ncap rw-ncap @ 1 + !
            1
        end
    end
end

# Elements i on matched from token pos (a
# repetition takes as many as it can first).
[*, rule:Rule, i:int | pos:int] -> [*, end:int | bool]
word rw-step
    let rule:Rule i pos in
        i rule.nelems@ == if
            pos 1 ret
        end
        rule.elems@ i RuleElem.[]
        rule.least@ i 1 + 8 * + @
        let el:RuleElem msuf in
            pos el.min@ + msuf + tw-avail? not if
                0 0 ret
            end
            el.negated@ if
                el pos rw-accepts if
                    0 0 ret
                end
                rule i 1 + pos 1 + rw-step ret
            end
            0
            let cnt in
                begin
                    el.max@ -1 != if
                        cnt el.max@ >= if
                            break
                        end
                    end
                    pos cnt + msuf + 1 + tw-avail? not if
                        break
                    end
                    el pos cnt + rw-accepts not if
                        break
                    end
                    1 cnt+!
                again
                cnt el.min@ < if
                    0 0 ret
                end
                while cnt el.min@ >= do
                    rw-ncap @
                    let saved in
                        el pos cnt cap-bind if
                            rule i 1 + pos cnt + rw-step if
                                1 ret
                            end
                            drop
                        end
                        rw-ncap saved !
                    end
                    -1 cnt+!
                end
                0 0
            end
        end
    end
end

# The token has a quote or a backtick and is no string, character or
# quotation (nor \`): the reader would take what follows it for its text.
[*, a:ptr | n:int] -> [* | bool]
word half-quoted?
    let a n in
        n 0 == if 0 ret end
        a u8@
        let q in
            q '`' == if n 1 > a n + 1 - u8@ '`' != and ret end
            q is? ['"' | '\''] not if
                q '\\' == n 2 == and if 0 ret end
                n for i in a i + u8@ is? ['"' | '\'' | '`'] if 1 ret end end
                0 ret
            end
            1
            let i in
                while i n < and-if a i + u8@ q != end do
                    a i + u8@ '\\' == if 2 else 1 end i+!
                end
                i n 1 - !=
            end
        end
    end
end

# A token's text put in ct-tb as an escape (see esc-end).
[*, a:ptr | n:int] -> [*]
word tb-esc
    esc-key @ 0 == if tr-tsc 0xffffffffffff band 1 bor esc-key! end
    let a n in
        1 tb-byte 3 tb-byte esc-key @ tb-dec 3 tb-byte
        n for i in a i + u8@ dup 4 shr "0123456789abcdef" drop + u8@ tb-byte 15 band "0123456789abcdef" drop + u8@ tb-byte end
        2 tb-byte
    end
end

# A token's text put in ct-tb to be read back as it (it reads back as
# itself, or is put to be read as it is).
[*, a:ptr | n:int] -> [*]
word tb-token
    2dup "`" s= if tb-append ret end
    2dup half-quoted? if tb-esc ret end
    tok-count @
    let a n otc in
        lex-state
        cur a ! src-end a n + ! mfloor mdepth @ !
        token
        tok @ a == tok-len @ n == and
        token tok-len @ 0 == and
        let ok in
            lex-leave tok-count otc !
            ok not if a n tb-esc ret end
        end
        a n tb-append
    end
end

# A token of the replacement's text.
[*, ptr | int] -> [*]
word rw-put-read tb-token " " tb-append end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[*, a:ptr | n:int] -> [*]
word rw-put
    pl-off @ pl-off 1 ! >r rw-put-read r> pl-off swap !
end

# The window's tokens start to end, as strings.
[*, start:int | end:int] -> [* | list:CtList]
word tw-strings
    list-make
    let a b l in
        a
        let i in
            while i b < do
                l 1 i tw-lexeme ct-str list-push
                1 i+!
            end
        end
        l
    end
end

# The replacement's lexemes.
[* | rule:Rule] -> [* | list:CtList]
word rw-lexemes
    list-make
    let r:Rule out in
        0
        let i in
            while i r.nparts@ < do
                r.parts@ i RulePart.[]
                let p:RulePart in
                    p.kind@ 0 == if
                        out 1 p.text@ list-push
                    else
                        p.text@ cap-find rw-caps swap Capture.[]
                        let c:Capture in
                            c.seq@ if
                                0
                                let k in
                                    while k c.count@ < do
                                        out 1 c.at@ k + tw-lexeme ct-str list-push
                                        1 k+!
                                    end
                                end
                            else
                                out 1 c.at@ tw-lexeme ct-str list-push
                            end
                        end
                    end
                end
                1 i+!
            end
        end
        out
    end
end

# The rule's guard (none: 1) takes the match.
[*, rule:Rule | end:int] -> [* | bool]
word guard-ok?
    let r:Rule en in
        r.guard@ 0 == if
            1 ret
        end
        r.guard@ str-text find-name
        dup 0 == if
            "the word is not defined" r guard-fail
        end
        map-make
        let e m in
            m "stage" 1 r.stage@ stage-name ct-str map-sput
            m "handle" 9 r.id@ map-sput
            m "rule" 1 r.name@ map-sput
            # (where the match is: in a list run on, its index; in the
            # parser's input, the tokens read before it)
            rw-sim @ if rw-spos @ else tok-count @ end
            let st in
                m "start" 0 st map-sput
                m "end" 0 st en + map-sput
            end
            m "pattern" 2 r.pattern@ list-copy map-sput
            m "replacement" 2 r.replacement@ list-copy map-sput
            map-make
            let cm in
                0
                let i in
                    while i rw-ncap @ < do
                        rw-caps i Capture.[]
                        let c:Capture in
                            c.seq@ if
                                cm c.name@ str-text 2 c.at@ dup c.count@ + tw-strings map-sput
                            else
                                cm c.name@ str-text 1 c.at@ tw-lexeme ct-str map-sput
                            end
                        end
                        1 i+!
                    end
                end
                m "captures" 8 cm map-sput
            end
            ct-sp @
            let sp0 in
                8 m cpush
                e ct-call
                ct-sp @ sp0 Value.size + != if
                    "stack effect must be 'payload -- applies?' with an integer or boolean result" r guard-fail
                end
                cpop swap 0 != if
                    "stack effect must be 'payload -- applies?' with an integer or boolean result" r guard-fail
                end
                0 !=
            end
        end
    end
end

# (fails) when the budget is spent.
[*, count:int, limit:int | rule:Rule] -> [*]
word rw-budget
    let cnt lim r:Rule in
        cnt lim >= if
            ct-tb-n @
            let s in
                "rewrite step budget (" tb-append lim tb-dec ") exhausted: " tb-append
                r.stage@ stage-name tb-append " rewrite '" tb-append r.name@ str-text tb-append
                "' (handle " tb-append r.id@ tb-dec ") matched after " tb-append cnt tb-dec
                " committed application(s)" tb-append
                s tb-take str-text rw-sim @ if rw-error else rw-fail-live end
            end
        end
    end
end

# The column of the window's first token in its file (a token a rewrite
# gave has the place of the first one it replaced), else col.
[* | col:int] -> [* | col:int]
word rw-first-col
    0 tw-lexeme drop xr-origin dup if nip col-of else drop end
end

# An error of the parser's rewrite at the window's first token (no
# compile-time stack: no code of the input's runs).
[*, addr:ptr | n:int] -> [*]
word rw-fail-live
    tw WinToken.after.addr lex-load
    dg-nostack 1 !
    tok-place
    let a n l c f in
        dg-col c 1 + rw-first-col ! dg-len tok-len @ ! dg-line l !
        a n 0 0 f l fail-at
    end
end noreturn

# (fails) the first matched token is as deep in expansions as the limit
# allows (ct-expansion-set-depth-limit, shared with macros).
[* | rule:Rule] -> [*]
word rw-deep
    tw WinToken.after.depth@ 47 shr 1 + exp-limit @ dup 0 == if drop 256 end
    let r:Rule dep lim in
        dep lim > if
            ct-tb-n @
            let s in
                "[rewrite-expansion-limit] rewrite expansion depth limit (" tb-append lim tb-dec
                ") exceeded while applying " tb-append r.stage@ stage-name tb-append
                " rewrite '" tb-append r.name@ str-text tb-append "'" tb-append
                s tb-take str-text rw-fail-live
            end
        end
    end
end

var rw-lp                       # loop detection's state (rw-lp-block)

# Loop detection's state, made once.
[*] -> [* | state:RuleLoops]
word rw-lp-block
    rw-lp @ 0 == if
        RuleLoops.size ct-alloc dup RuleLoops.size 0 fill-bytes rw-lp swap !
    end
    rw-lp @
end

# The stage's loop window (a run on a list's while one runs).
[* | stage:int] -> [* | win:LoopWin]
word rw-win
    rw-lp-block rw-sim @ if RuleLoops.run@ else RuleLoops.wins.addr end swap LoopWin.[]
end

[*, key:StrRec, step:int | rule:Rule] -> [* | seen:LoopSeen]
word rw-seen-new
    LoopSeen.size ct-alloc
    let k st r:Rule rec:LoopSeen in
        k rec.key! st rec.step! r rec.rule!
        rec
    end
end

# A lexeme put in a sequence's key made in ct-tb (0x1f between them); count:
# the cell counting them.
[*, count:ptr, addr:ptr | n:int] -> [*]
word rw-key-put
    let c a n in
        c @ if 31 tb-byte end
        a n tb-append
        c c @ 1 + !
    end
end

# The replacement's lexemes put in the key (rw-key-put), from the
# captures of the match.
[*, rule:Rule | count:ptr] -> [*]
word rw-repl-key
    let r:Rule cnt in
        0
        let i in
            while i r.nparts@ < do
                r.parts@ i RulePart.[]
                let p:RulePart in
                    p.kind@ 0 == if
                        cnt p.text@ str-text rw-key-put
                    else
                        p.text@ cap-find rw-caps swap Capture.[]
                        let c:Capture in
                            c.seq@ if
                                0
                                let k in
                                    while k c.count@ < do
                                        cnt c.at@ k + tw-lexeme rw-key-put
                                        1 k+!
                                    end
                                end
                            else
                                cnt c.at@ tw-lexeme rw-key-put
                            end
                        end
                    end
                end
                1 i+!
            end
        end
    end
end

# The window's tokens start to end put in the key (rw-key-put).
[*, count:ptr, start:int | end:int] -> [*]
word rw-tw-key
    let cnt a b in
        a
        let i in
            while i b < do
                cnt i tw-lexeme rw-key-put
                1 i+!
            end
        end
    end
end

# The sequence the rewrite would make, for the report: a run on a list's whole
# list; the parser's tokens (those read before the match, the input's after it
# to its end).
[*, end:int | after:CtList] -> [* | list:CtList]
word rw-loop-sequence
    list-make
    let en after l in
        rw-sim @ if
            0
            let i in
                while i rw-spos @ < do
                    l rw-slist @ i list-at val@ list-push
                    1 i+!
                end
            end
        else
            0 tw WinToken.tokens@ 1 - tokens-between
            let b in
                0
                let i in
                    while i b @ < do
                        l 1 b i list-at Value.payload@ @ list-push
                        1 i+!
                    end
                end
            end
        end
        0
        let i in
            while i after @ < do
                l after i list-at val@ list-push
                1 i+!
            end
        end
        rw-sim @ if
            rw-spos @ en +
            let i in
                while i rw-slist @ @ < do
                    l rw-slist @ i list-at val@ list-push
                    1 i+!
                end
            end
        else
            # (read on from the match's end, the reader put back after)
            tok-count @ lex-state
            let tc c e d1 d2 mf t n tl in
                tw en 1 - WinToken.[] WinToken.after.addr lex-load
                begin
                    token
                    tok-len @ 0 == if break end
                    l 1 tok @ tok-len @ ct-str list-push
                again
                c e d1 d2 mf t n tl lex-leave
                tok-count tc !
            end
        end
        l
    end
end

# A rewrite repeating a sequence seen: its report kept, the error.
[*, rule:Rule, end:int, after:CtList, step:int | seen:LoopSeen] -> [*]
word rw-loop-fail
    let r:Rule en after step seen:LoopSeen in
        map-make
        let m in
            m "phase" 1 "rewrite-loop" ct-str map-sput
            m "stage" 1 r.stage@ stage-name ct-str map-sput
            m "handle" 9 r.id@ map-sput
            m "rule" 1 r.name@ map-sput
            m "step" 0 step map-sput
            m "previous_step" 0 seen.step@ map-sput
            seen.rule@
            let pr:Rule in
                pr if
                    m "previous_handle" 9 pr.id@ map-sput
                    m "previous_rule" 1 pr.name@ map-sput
                else
                    m "previous_handle" 7 0 map-sput
                    m "previous_rule" 7 0 map-sput
                end
            end
            m "sequence" 2 en after rw-loop-sequence map-sput
            rw-lp-block RuleLoops.reports.addr
            dup @ 0 == if dup list-make ! end
            @ 8 m list-push
        end
        ct-tb-n @
        let s in
            "rewrite loop detected: " tb-append r.stage@ stage-name tb-append " rewrite '" tb-append
            r.name@ str-text tb-append "' (handle " tb-append r.id@ tb-dec ") at step " tb-append
            step tb-dec " repeats " tb-append
            seen.rule@ if
                "step " tb-append seen.step@ tb-dec " (" tb-append r.stage@ stage-name tb-append
                " rewrite '" tb-append seen.rule@ Rule.name@ str-text tb-append "')" tb-append
            else
                "the sequence at entry to the " tb-append r.stage@ stage-name tb-append " stage (step " tb-append
                seen.step@ tb-dec ")" tb-append
            end
            rw-sim @ if
                s tb-take str-text rw-error
            end
            s tb-take str-text rw-fail-live
        end
    end
end noreturn

# (fails) the rewrite would make a sequence of the input seen since the
# stage met it at this place (where, where2: the window's first token, or
# in a list its index and the list's length).  Loop detection: a sequence is
# kept as its lexemes before the part of the input no rewrite has changed
# since, joined.
[*, rule:Rule, end:int, where:ptr, where2:int | count:int] -> [*]
word rw-loop-check
    0
    let n in
    let r:Rule en wa wb cnt in
        r.stage@ rw-win
        let w:LoopWin in
            w.used@ 0 == w.at@ wa != or w.from@ wb != or if
                1 w.used! wa w.at! wb w.from! 0 w.kept!
                # (its records' room kept from the place before)
                w.seen@ dup if 0 CtList.count! else drop list-make w.seen! end
                w.seen@ 0 "" ct-str cnt 0 rw-seen-new list-push
            end
            w.kept@
            let m in
                # (tokens of the unchanged tail matched: each sequence seen
                # goes on with them)
                en m > if
                    ct-tb-n @
                    let s in
                        0 n! &n m en rw-tw-key
                        s tb-take
                    end
                    0
                    let ext i in
                        while i w.seen@ CtList.count@ < do
                            w.seen@ i list-at Value.payload@
                            let rec in
                                ct-tb-n @
                                let s in
                                    rec @ str-text
                                    let ka kn in
                                        ka kn tb-append kn if 31 tb-byte end
                                    end
                                    ext str-text tb-append
                                    rec s tb-take !
                                end
                            end
                            1 i+!
                        end
                    end
                    en m!
                end
                m tw-avail? drop
                ct-tb-n @
                let s in
                    0 n!
                    r &n rw-repl-key
                    en m < if &n en m rw-tw-key end
                    s tb-take
                end
                let key in
                    0
                    let i in
                        while i w.seen@ CtList.count@ < do
                            w.seen@ i list-at Value.payload@
                            let rec in
                                rec @ str-text key str-text s= if
                                    r en r rw-lexemes cnt 1 + rec rw-loop-fail
                                end
                            end
                            1 i+!
                        end
                    end
                    w.seen@ 0 key cnt 1 + r rw-seen-new list-push
                    n w.kept!
                end
            end
        end
    end
    end
end

# The parser reads on at where after the rule's rewrite of the window's
# tokens to end: its stage's loop window goes on there, and the other
# stage's at the same place when the rewrite kept the number of tokens
# (a window is kept while their start and the tokens' count are).
[*, rule:Rule, end:int | where:ptr] -> [*]
word rw-lp-move
    let r:Rule en nw in
        1 r.stage@ - rw-win
        let o:LoopWin in
            o.used@ o.at@ 0 tw-lexeme drop == and r rw-lexemes @ en == and if
                nw o.at!
            end
        end
        r.stage@ rw-win nw LoopWin.at!
    end
end

# The match taken: the tokens matched replaced in the input.
[*, rule:Rule | end:int] -> [*]
word rw-commit
    let r:Rule en in
        r rw-deep
        rw-count @ rw-max @ r rw-budget
        rw-loopdet @ if
            r en 0 tw-lexeme drop 0 rw-count @ rw-loop-check
            # (where the parser reads next: the replacement's text, see
            # below, or with none the token after the match)
            r rw-lexemes @ 0 == if
                r en en tw-has if en tw-lexeme drop else -1 end rw-lp-move
            end
        end
        rw-count rw-count @ 1 + !
        1 r.applied+!
        ev-quiet? not if
            r r rw-lexemes en rw-applied
        end
        opt-mprev @ if
            # (its tokens in place of those matched, in the file's text)
            r rw-lexemes
            let pl in
                0 tw-lexeme drop en 1 - tw-lexeme + pl rwp-add
                r pl rw-preview
            end
        end
        r rw-lexemes ct-tb-n @
        let l s in
            0
            let i in
                while i l @ < do
                    l i list-at Value.payload@ str-text rw-put
                    1 i+!
                end
            end
            s tb-take
        end
        # (its first token: the first matched one's origin)
        0 tw-lexeme any-origin
        tw en 1 - WinToken.[] WinToken.after.addr lex-load
        # (the replacement read in the matched tokens' place)
        tok-count tw WinToken.tokens@ 1 - !
        rot
        dup @ 0 > if
            str-text
            let k v a n in
                opt-mprev @ if a n rwp-text end
                k 8 == xm-want? "rewrite.applied" ev-wanted? or opt-mprev @ or and if
                    o-init
                    TokenValue.size ct-alloc
                    let t:TokenValue in
                        t TokenValue.size 0 fill-bytes
                        a t.at! n t.len! v t.origin!
                        a 0 t n ao-add
                    end
                end
                # (its region: the first matched token its template)
                0 tw-lexeme
                let ta tn in
                    a a n + r.stage@ stage-name r.name@ str-text ta tn 0 ta xr-add
                end
                # (its first token's address: an escape's, its token's)
                rw-loopdet @ if
                    r en a dup u8@ 1 == if dup esc-end dup if esc-text end drop end rw-lp-move
                end
                a a n + push-input
            end
        else
            drop drop drop
        end
    end
end

# The text put in ct-tb since start written to stderr (and taken).
[* | start:int] -> [*]
word rwp-flush
    let s in
        2 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
end

# A context row's start: "  > " or "  " and a space, the line in 5
# columns, " | " and the kind ("src: ", "now: ").
[*, mark:int, line:int, kind-addr:ptr | kind-n:int] -> [*]
word rwp-row
    let mk ln ka kn in
        "  " tb-append mk tb-byte ' ' tb-byte
        5 ln dec-width - dup 0 > if for ' ' tb-byte end else drop end
        ln tb-dec " | " tb-append ka kn tb-append
    end
end

# A rewrite the parser applied in a file's text, its tokens matched start
# to end there, the list its tokens (Applied; the text of its tokens after:
# see rwp-text; see rw-preview).
[*, start:ptr, end:ptr | list:CtList] -> [*]
word rwp-add
    let a e l in
        rwp-tab @ 0 == if "rwp-tab" grow-table rwp-tab swap ! end
        rwp-tab @ rwp-n @ Applied.[]
        dup a Applied.start! dup e Applied.end! dup l Applied.list! dup 0 Applied.text! 0 Applied.text_len!
        rwp-n rwp-n @ 1 + !
    end
end

# The text the parser reads the last rewrite's tokens in.
[*, addr:ptr | n:int] -> [*]
word rwp-text
    let a n in
        rwp-n @ 0 > if
            rwp-tab @ rwp-n @ 1 - Applied.[] dup a Applied.text! n Applied.text_len!
        end
    end
end

# The address is in a text a rewrite's tokens are read in.
[* | addr:ptr] -> [* | bool]
word rwp-made?
    let a in
        0
        let i in
            while i rwp-n @ < do
                rwp-tab @ i Applied.[]
                dup Applied.text@ a <= over Applied.text@ rot Applied.text_len@ + a > and if 1 ret end
                1 i+!
            end
        end
        0
    end
end

# rec, or 0: the latest rewrite whose tokens matched the address.
[* | addr:ptr] -> [* | rec:any]
word rwp-at
    let a in
        rwp-n @
        while dup 0 > do
            1 -
            rwp-tab @ over Applied.[]
            dup Applied.start@ a <= over Applied.end@ a > and if nip ret end
            drop
        end
    end
end

# The list's tokens into ct-tb, a space before each but one at the start
# of the row (rwp-ns).
[* | list:CtList] -> [*]
word rwp-list
    let l in
        0
        let i in
            while i l @ < do
                ct-tb-n @ rwp-ns @ != if ' ' tb-byte end
                l i list-at Value.payload@ str-text tb-append
                1 i+!
            end
        end
    end
end

# The tokens of the table (rw-preview's: those compile-time code gave,
# GivenToken) on the line put after the anchor (0: those after a token of
# another line) into ct-tb.
[*, anchor:ptr, line:int, table:GivenToken | n:int] -> [*]
word rwp-given
    let an ln t n in
        0
        let i in
            while i n < do
                t i GivenToken.[]
                let g:GivenToken in
                    g.line@ ln == if
                        an if g.anchor@ an == else g.prev_line@ ln != end
                        if
                            ct-tb-n @ rwp-ns @ != if ' ' tb-byte end
                            g.at@ g.len@ tb-append
                        end
                    end
                end
                1 i+!
            end
        end
    end
end

global rwp-toks     # rw-preview's tokens of the file (tables that grow)
global rwp-inj      # and those compile-time code gave

# --macro-preview's lines of a rewrite the parser applies, the list its
# tokens: where, the tokens, the lines of the source around it and the tokens
# they hold now (the file's, with the rewrites applied so far in their
# places).
[*, rule:Rule | list:CtList] -> [*]
word rw-preview
    0 0 0 0 0 0 0 0 0 0 0 0 0
    let r:Rule l pa pn line col fr:File first last toks ntok s anc inj ninj in
        # (where: its first matched token's origin)
        0 tw-lexeme any-origin
        over 8 == if
            nip
            let o in
                o "path" map-lookup drop nip str-text pn! pa!
                o "start_line" map-lookup drop nip line!
                o "start_column" map-lookup drop nip col!
            end
        else
            2drop
        end
        line 2 - 1 max first! line 2 + last!
        # (the file its token is in, when the reader reads it there)
        0 tw-lexeme drop file @
        let a f:File in
            f and-if a f.start@ >= a f.end@ < and end if f fr! end
        end
        # (the file's tokens on those lines, read from the start of the
        # first, the reader as it was after)
        rwp-toks @ 0 == if "rwp-toks" grow-table rwp-toks swap ! end rwp-toks @ toks!
        fr pn 0 != and if
            fr.start@ fr.end@ 1
            let p e ln in
                while p e < ln first < and do
                    p u8@ '\n' == if 1 ln+! end
                    1 p+!
                end
                LexState.size ct-alloc dup lex-save
                tok-count @ tok-pc @ pl-off @ ltok @ ltok-len @ ltok-line @ ltok-file @
                let sv otc opc opl olt oltl oltln oltf in
                    cur p ! src-end e ! lineno ln ! mdepth mfloor @ ! pl-off 1 !
                    begin
                        token
                        tok-len @ 0 == if break end
                        tok-line @ last > if break end
                        toks ntok LineToken.[]
                        dup tok @ LineToken.at! dup tok-len @ LineToken.len! tok-line @ LineToken.line!
                        1 ntok+!
                    again
                    sv lex-load
                    tok-count otc ! tok-pc opc ! pl-off opl !
                    ltok olt ! ltok-len oltl ! ltok-line oltln ! ltok-file oltf !
                end
            end
            # (and the tokens compile-time code gave the parser there, a
            # token hook's: after the file's token read before them, where
            # they were put)
            rwp-inj @ 0 == if "rwp-inj" grow-table rwp-inj swap ! end rwp-inj @ inj!
            0
            let q in
                while q tok-count @ < do
                    q log-at as LogToken
                    let e2:LogToken in
                        e2.at@ fr.start@ >= e2.at@ fr.end@ < and if
                            e2.at@ anc!
                        else
                            e2.len@ 32 shr dup first >= swap last <= and and-if e2.at@ rwp-made? not end if
                                e2.at@ ao-find dup and-if dup Origin.kind@ 0 == end if
                                    Origin.from@ token-origin-map
                                    let o in
                                        o "path" map-lookup drop over 1 == if
                                            nip str-text pa pn s=
                                        else 2drop 0 end
                                        if
                                            o "start_line" map-lookup drop nip
                                            dup first >= over last <= and if
                                                inj ninj GivenToken.[]
                                                let ln2 g:GivenToken in
                                                    anc g.anchor! e2.at@ g.at!
                                                    e2.len@ 0xffffffff band g.len! ln2 g.line!
                                                    1 fr.start@
                                                    let nl p in
                                                        while p anc < do
                                                            p u8@ '\n' == if 1 nl+! end
                                                            1 p+!
                                                        end
                                                        nl g.prev_line!
                                                    end
                                                end
                                                1 ninj+!
                                            else drop end
                                        end
                                    end
                                else drop end
                            end
                        end
                    end
                    1 q+!
                end
            end
        end
        ct-tb-n @ s!
        "[rewrite-preview] " tb-append r.name@ str-text tb-append
        " (" tb-append r.stage@ stage-name tb-append ") at " tb-append
        pn if
            pa pn tb-append ':' tb-byte line tb-dec ':' tb-byte col tb-dec
        else
            tok-line @ tb-dec ':' tb-byte 0 tw-lexeme drop col-of tb-dec
        end
        "\n  expand: " tb-append
        ct-tb-n @
        let x in
            ct-tb-n @ rwp-ns swap ! l rwp-list
            ct-tb-n @ x - 240 > if ct-tb-n x 237 + ! "..." tb-append end
        end
        '\n' tb-byte
        s rwp-flush
        pn if
            pa pn line source-line if
                let sa sn in "  source: " tb-append sa sn tb-append '\n' tb-byte end
            else
                2drop
            end
        end
        "  context:\n" tb-append
        s rwp-flush
        pn if
            first
            let ln in
                while ln last <= do
                    ln line == if '>' else ' ' end
                    let mk in
                        pa pn ln source-line
                        let sa sn ok in
                            ok 0 == ln line > and if
                                # (past the end of the file)
                                ln last!
                            else
                                mk ln "src: " rwp-row
                                ok if sa sn tb-append end
                                '\n' tb-byte
                                s rwp-flush
                                mk ln "now: " rwp-row
                                ct-tb-n @ rwp-ns swap !
                                # (those given after a token of an earlier line)
                                0 ln inj ninj rwp-given
                                0
                                let i in
                                    while i ntok < do
                                        toks i LineToken.[]
                                        let q:LineToken in
                                            q.line@ ln == if
                                                q.at@ rwp-at
                                                let w in
                                                    w 0 == if
                                                        ct-tb-n @ rwp-ns @ != if ' ' tb-byte end
                                                        q.at@ q.len@ tb-append
                                                    elif w @ q.at@ == if
                                                        # (a rewrite's tokens, at its first)
                                                        w Applied.list@ rwp-list
                                                    end
                                                end
                                                q.at@ ln inj ninj rwp-given
                                            end
                                        end
                                        1 i+!
                                    end
                                end
                                ct-tb-n @ rwp-ns @ == if
                                    ct-tb-n s !
                                else
                                    '\n' tb-byte s rwp-flush
                                end
                            end
                        end
                    end
                    1 ln+!
                end
            end
        end
    end
end

# A rewrite the parser applied, published
# (rewrite.applied: its stage, handle, rule, the tokens before and after, its
# priority, and where its first token is).
[*, rule:Rule, after:CtList | end:int] -> [*]
word rw-applied
    let r:Rule after en in
        map-make
        let m in
            m "stage" 1 r.stage@ stage-name ct-str map-sput
            m "handle" 9 r.id@ map-sput
            m "rule" 1 r.name@ map-sput
            m "start" 0 0 map-sput
            m "end" 0 en map-sput
            m "before" 2 0 en tw-strings map-sput
            m "after" 2 after list-copy map-sput
            m "priority" 0 r.priority@ map-sput
            0 tw-lexeme file @
            let a n f:File in
                f and-if a f.start@ >= a f.end@ < and end if
                    m "source-origin" 8
                    f.start@ f file-abs-path a f.start@ - dup n + text-origin map-sput
                else
                    # (a token a rewrite gave: its origin)
                    a ao-find dup and-if dup Origin.kind@ 0 == end if
                        Origin.from@ token-origin-map
                        let om in m "source-origin" 8 om map-sput end
                    else
                        drop
                    end
                end
            end
            "rewrite.applied" m ev-publish-own
        end
    end
end

# The same in a list of lexemes, the patch recorded.
[*, rule:Rule | end:int] -> [*]
word sim-commit
    let r:Rule en in
        rw-scount @ rw-slimit @ r rw-budget
        rw-loopdet @ if
            r en rw-spos @ rw-slist @ @ rw-scount @ rw-loop-check
        end
        rw-scount rw-scount @ 1 + !
        1 r.applied+!
        r rw-lexemes
        let after in
            map-make
            let m in
                m "stage" 1 r.stage@ stage-name ct-str map-sput
                m "handle" 9 r.id@ map-sput
                m "rule" 1 r.name@ map-sput
                m "start" 0 rw-spos @ map-sput
                m "end" 0 rw-spos @ en + map-sput
                m "before" 2 0 en tw-strings map-sput
                m "after" 2 after list-copy map-sput
                m "priority" 0 r.priority@ map-sput
                rw-spatches @ 8 m list-push
            end
            rw-slist @ list-make
            let old new:CtList in
                0
                let i in
                    while i rw-spos @ < do
                        new old i list-at val@ list-push
                        1 i+!
                    end
                end
                0
                let i in
                    while i after @ < do
                        new after i list-at val@ list-push
                        1 i+!
                    end
                end
                rw-spos @ en +
                let i in
                    while i old @ < do
                        new old i list-at val@ list-push
                        1 i+!
                    end
                end
                rw-slist new !
                rw-loopdet @ if r.stage@ rw-win new.count@ LoopWin.from! end
            end
        end
    end
end

# A rule of the stage matched at the window's start (and
# was applied).
[* | stage:int] -> [* | bool]
word rw-apply
    let st in
        0
        let i in
            while i st rw-n @ < do
                st rw-arr i 8 * + @
                let r:Rule in
                    r rw-eligible? if
                        r.least@ @ tw-avail? if
                            rw-ncap 0 !
                            r 0 0 rw-step if
                                let en in
                                    rw-scanning @ if
                                        1 ret
                                    end
                                    r en guard-ok? if
                                        rw-sim @ if
                                            r en sim-commit
                                        else
                                            r en rw-commit
                                        end
                                        1 ret
                                    end
                                end
                            else
                                drop
                            end
                        end
                    end
                end
                1 i+!
            end
        end
        0
    end
end

# The rules replaced the input at the token the parser read (it
# reads again).
[*] -> [* | bool]
word rewrite?
    bq-open @ bq-open 0 !
    rewrite-in? dup if nip bq-open 0 ! ret end
    drop
    # (or one a hook left so, see quote-rest)
    bq-open @ bq-open 0 ! dup 2 == if quote-unclosed end or if
        # (an unclosed quotation's backtick no hook took: its error)
        bq-noalt 1 ! cur tok @ ! lineno tok-line @ ! token
    end
    0
end

[*] -> [* | int]
word rewrite-in?
    rw-off @ tok-len @ 0 == or fe-raw @ mdepth @ mfloor @ == and or if
        0 ret
    end
    rw-total @ if
        tw-start
        0 rw-apply if
            1 ret
        end
        tw-restore
    end
    hk-n @ if
        run-hooks if
            1 ret
        end
    end
    rw-total @ if
        tw-start
        1 rw-apply if
            1 ret
        end
        tw-restore
    end
    0
end

# A rule in force matches in the body.
[* | CtBody] -> [* | bool]
word rw-scan-read
    lex-state tok-count @
    let r:CtBody c e l d mf t n tl otc in
        r lex-record
        rw-scanning 1 !
        0
        let hit in
            begin
                token
                tok-len @ 0 == if
                    break
                end
                r.until@ 0 != if
                    tok @ r.until@ >= if
                        break
                    end
                end
                tw-start
                0 rw-apply if
                    1 hit! break
                end
                1 rw-apply if
                    1 hit! break
                end
                tw-restore
            again
            rw-scanning 0 !
            c e l d mf t n tl lex-leave
            # (a body's text read again: not the parser's tokens)
            tok-count otc !
            hit
        end
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[* | rec:CtBody] -> [* | bool]
word rw-scan
    pl-off @ pl-off 1 ! >r rw-scan-read r> pl-off swap !
end

# A language pack is active.
[*] -> [* | bool]
word packs-on?
    0
    let i in
        while i lp-n @ < do
            lp-tab i Pack.[] pack-active? if 1 ret end
            1 i+!
        end
    end
    0
end

# A word's code to run at compile time made now, with the rules, hooks
# and packs in force (which reads a body once): they change.
[* | entry:Entry] -> [*]
word rw-freeze
    # (not while one is: what its body runs may change them again)
    rw-freezing @ if drop ret end
    rw-freezing 1 !
    # (read again: its events and previews were given when it was read)
    events-off @ ct-reread @ opt-mprev @
    lex-keep
    let e evo rr mp st in
        events-off 1 ! ct-reread 1 ! opt-mprev 0 !
        e ct-code-of drop
        events-off evo ! ct-reread rr ! opt-mprev mp !
        st lex-back
    end
    rw-freezing 0 !
end

var rw-freezing                 # a body compiled by rw-freeze

global rw-snap     # the rules in force are a copy (its address; 0: the program's own)
global rw-live     # the program's own then (a copy)
global ev-rules    # an eval's text is read (libl2s.sl): 1, then a copy of the
                   # rules in force before its first change of them

global ev-cells    # the cells the text changed in place: a list of each's
                   # address and what it held, 0 for none

global ev-ct-from  # where compile-time memory was free before the text

global ev-names    # the definitions from before the text that it gave another
                   # name: a list of each and the name it had (the place of
                   # its text and its length), 0 for none

# The cell is about to change: what it holds kept while an eval's text is
# read, for when it fails.
[* | cell:ptr] -> [*]
word ev-keep-cell
    ev-rules @ 0 == if drop ret end
    let c in
        ev-cells @ 0 == if list-make ev-cells! end
        ev-cells @ 0 c list-push ev-cells @ 0 c @ list-push
    end
end

# A copy of the rules, hooks and packs, its lists of pipelines its own (a
# text may change those in place).
[*] -> [* | copy:RulesCopy]
word rw-keep
    rw-save
    let m:RulesCopy in
        2 for i in
            m i 3 + RulesCopy.cells[]
            dup @ let at l:CtList in
                l m i RulesCopy.pipes[] swap !
                m i RulesCopy.items[] l.items@ ! m i RulesCopy.room[] l.room@ !
                at l list-copy !
            end
        end
        m
    end
end

ifdef L2S_LIBRARY
# The rules, hooks and packs of rw-keep's copy again, its lists of pipelines
# the ones they were.
[* | copy:any] -> [*]
word rw-back
    dup rw-load
    let m:RulesCopy in
        2 for i in
            m i RulesCopy.pipes[] @ m i RulesCopy.cells[] 24 + @
            let l:CtList c:CtList in
                m i RulesCopy.items[] @ l.items! m i RulesCopy.room[] @ l.room! c.count@ l.count!
                c.items@ l.items@ c.count@ Value.size * copy-bytes
                rw-pipes i 8 * + l !
            end
        end
    end
end
endif

# The i-th cell of what a copy of the rules, hooks and packs keeps.
[* | i:int] -> [* | addr:ptr]
word rw-cell
    match
        [0] => rw-nrules [1] => rw-nrules 8 + [2] => rw-total [3] => rw-pipes [4] => rw-pipes 8 +
        [5] => rw-max [6] => rw-loopdet [_] => hk-n
    end
end

# A copy of the rules, token hooks and packs in force: the cells (8), the
# packs' number and the definitions' (0 without packs), then of each rule its
# address, priority, whether it is enabled, its pipeline and guard, the hooks'
# table, of each pack whether it is active and was removed, and the pack of
# each definition.
[*] -> [* | copy:RulesCopy]
word rw-save
    0 rw-n @ 1 rw-n @ + lp-n @ dup if drop nwords @ end
    let nr nw in
        RulesCopy.size nr RuleCopy.size * + hk-n @ Hook.size * + lp-n @ PackCopy.size * + nw 8 * + halloc
        let m:RulesCopy in
            m.cells.count for i in i i rw-cell @ m.cells![] end
            lp-n @ m.npacks! nw m.ndefs!
            m RulesCopy.size + as RuleCopy
            let rcopy:RuleCopy in
                2 for st in
                    st rw-n @ for i in
                        st rw-arr i 8 * + @
                        let x:Rule in
                            x rcopy.rule! x.priority@ rcopy.priority! x.enabled@ rcopy.enabled!
                            x.pipeline@ rcopy.pipeline! x.guard@ rcopy.guard!
                        end
                        rcopy 1 RuleCopy.[] rcopy!
                    end
                end
                hk-tab rcopy hk-n @ Hook.size * copy-bytes
                rcopy as Hook hk-n @ Hook.[] as PackCopy
            end
            let pcopy:PackCopy in
                lp-n @ for i in
                    lp-tab i Pack.[]
                    let x:Pack in x.active@ pcopy.active! x.removed@ pcopy.removed! end
                    pcopy 1 PackCopy.[] pcopy!
                end
                own-tab pcopy nw 8 * copy-bytes
            end
            m
        end
    end
end

# The rules, token hooks and packs of the copy in force.
[* | copy:RulesCopy] -> [*]
word rw-load
    let m:RulesCopy in
        m.cells.count for i in i rw-cell i m.cells@[] ! end
        m RulesCopy.size + as RuleCopy
        let rcopy:RuleCopy in
            2 for st in
                st rw-n @ for i in
                    rcopy.rule@
                    let x:Rule in
                        st rw-arr i 8 * + x !
                        rcopy.priority@ x.priority! rcopy.enabled@ x.enabled!
                        rcopy.pipeline@ x.pipeline! rcopy.guard@ x.guard!
                    end
                    rcopy 1 RuleCopy.[] rcopy!
                end
            end
            rcopy hk-tab hk-n @ Hook.size * copy-bytes
            rcopy as Hook hk-n @ Hook.[] as PackCopy
        end
        lp-n @ 0 == if drop ret end
        # (a pack made since: not active; the names of the definitions seen
        # or not seen now chosen again)
        dup m.npacks@ PackCopy.[] m.ndefs@
        let pcopy:PackCopy own nw in
            lp-n @ for i in
                lp-tab i Pack.[]
                let x:Pack in
                    i m.npacks@ < if pcopy i PackCopy.[] dup PackCopy.active@ swap PackCopy.removed@ else 0 x.removed@ end
                    let act gone in
                        x.active@ act != x.removed@ gone != or if
                            act x.active! gone x.removed!
                            nwords @ for k in
                                own-tab k 8 * + @ x == if dict k Entry.[] dup Entry.name@ swap Entry.name_len@ reselect end
                            end
                        end
                    end
                end
            end
            nw for k in
                own-tab k 8 * + own k 8 * + @
                let at o in
                    at @ o != if at o ! dict k Entry.[] dup Entry.name@ swap Entry.name_len@ reselect end
                end
            end
        end
    end
end

# The rules, token hooks and packs of the copy in force (0: the program's own).
[* | copy:any] -> [*]
word rw-in
    dup rw-snap @ == if drop ret end
    let m in
        rw-snap @ 0 == if rw-save rw-live! end
        m rw-snap!
        m if
            m rw-load
            # (its own lists of pipelines, which its text may change)
            2 for i in rw-pipes i 8 * + dup @ list-copy ! end
        else
            rw-live @ dup rw-load hfree
        end
    end
end

global rw-copies    # the copies bodies are read with, the last first

ifdef L2S_LIBRARY
# The copies made after mark freed, but those of words still defined.
[* | mark:RulesCopy] -> [*]
word rw-copies-cut
    let mark in
        while rw-copies @ mark != rw-copies @ and do
            rw-copies @ dup RulesCopy.prev@ rw-copies!
            let m in
                0
                nwords @ for i in
                    dict i Entry.[] Entry.ct@ dup if CtBody.epoch@ m == end or
                end
                # (a word of an earlier text's is read with it: its lists stay)
                if ct-held-n 1 +! else m hfree end
            end
        end
    end
end
endif

# The bodies defined since the last change of the rules that may be read
# later (inline words', and those not compiled to operations yet: any word
# can run at compile time), classified (see Rewrites); a word's not read
# inline compiled now when the change would change it, or when a pack is
# active (what a pack's macros made of it): a body is read once (not while
# token hooks run, which would run again)
[*] -> [*]
word rw-classify
    packs-on? 0
    let pk snap in
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.ct@
                let r:CtBody in
                    r 0 != if
                        r.epoch@ rw-epoch @ == if
                            e Entry.kind@
                            let k in
                                k is? [2 | 3] r.code@ 0 == or if
                                    hooks-live? if
                                        -2
                                    else
                                        rw-total @ 0 == if
                                            -1
                                        else
                                            r rw-scan if -2 else -1 end
                                        end
                                    end
                                    # (compiled with the rules of its definition,
                                    # its epoch still the one now)
                                    # (not when token hooks run: they would run
                                    # on it again, and it may be no code for
                                    # compile time)
                                    # (not the word being read: its body is not
                                    # all there yet)
                                    k 0 == r.code@ 0 == and hooks-live? not and
                                    e cur-def @ != and if
                                        dup -2 == pk or if
                                            e rw-freeze
                                        end
                                    end
                                    # (read again with them as they are: an
                                    # inline word's with a pack active, whose
                                    # words it may use; the word being read,
                                    # whose rest they change for too; a word's
                                    # when the token hooks change)
                                    dup -2 == k is? [2 | 3] pk and or e cur-def @ == or
                                    k 0 == r.code@ 0 == and hk-chg @ and or if
                                        drop
                                        snap 0 == if
                                            rw-keep dup rw-copies @ RulesCopy.prev! dup rw-copies! snap!
                                        end
                                        snap
                                    end
                                    r.epoch.addr ev-keep-cell r.epoch!
                                end
                            end
                        end
                    end
                end
            end
            1 i+!
        end
    end
    end
end

# A compile-time word's or macro's body compiled as it is defined: its errors
# are reported then, and the rewrites and token hooks of then apply to it (a
# word not defined yet is found when it runs).
[* | rec:CtBody] -> [*]
word ct-eager
    lex-keep
    let r st in
        r ct-code drop
        st lex-back
    end
end

# Rewriting on or off for the body, with the rules in force at its
# definition.
[* | rec:CtBody] -> [*]
word rw-for-record
    CtBody.epoch@
    dup rw-epoch @ == if
        # (with the packs and hooks as they were: the hooks run on it again,
        # see ct-eager)
        drop rw-off 0 ! 0 rw-in ret
    end
    dup -1 == if
        drop rw-off 1 ! 0 rw-in ret
    end
    rw-off 0 ! rw-in
end

# The window: the list's lexemes from rw-spos on.
[*] -> [*]
word sim-window
    rw-slist @ rw-spos @
    let l p in
        0
        let i in
            while p i + l @ < do
                tw i WinToken.[]
                l p i + list-at Value.payload@ str-text
                let t:WinToken ta tn in
                    ta t.at! tn t.len!
                end
                1 i+!
            end
            tw-n i !
        end
        tw-eof 1 !
    end
end

# ct-rewrite-run-on-list's result and patches.
[*, stage:int, list:CtList | limit:any] -> [*]
word rw-simulate
    let st l lim in
        rw-sim @ rw-slist @ rw-spos @ rw-scount @ rw-slimit @ rw-spatches @ rw-lp-block RuleLoops.run@
        let osim ol op oc olim opat owin in
            rw-sim 1 ! rw-slist l list-copy ! rw-spos 0 ! rw-scount 0 ! rw-slimit lim !
            rw-spatches list-make !
            # (its own loop windows)
            RuleLoops.wins.size ct-alloc dup RuleLoops.wins.size 0 fill-bytes rw-lp-block swap RuleLoops.run!
            while rw-spos @ rw-slist @ @ < do
                sim-window
                st rw-apply not if
                    rw-spos rw-spos @ 1 + !
                end
            end
            2 rw-slist @ cpush 2 rw-spatches @ cpush
            rw-sim osim ! rw-slist ol ! rw-spos op ! rw-scount oc ! rw-slimit olim !
            rw-spatches opat !
            rw-lp-block owin RuleLoops.run!
        end
    end
end
