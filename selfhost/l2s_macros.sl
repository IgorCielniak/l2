# Of l2s.sl, the compiler, which imports this file in its place: macros and their
# expansions.

# ---- Macros ----------------------------------------------------------------
#
# A macro whose body is a quotation it emits: a call reads one token or
# quotation for each parameter, and the quotation's text, $NAME standing
# for the argument of that parameter, is read next.  The other macros'
# bodies are compile-time code: they are skipped, and a use of one is an
# error.

[* | value:any] -> [*]
word pool-cell
    pool-free @ swap !
    pool-free pool-free @ 8 + !
end

# The token as a parameter of the macro: a name
# (not starting with a digit or holding brackets, quotes or $), not a
# reserved word, and not given before.
[*, entry:Entry, params:Names | count:int] -> [*]
word macro-param-check
    ct-tb-n @
    let e:Entry params:Names count s in
        tok @ u8@
        let c in
            c is_alpha? c '_' == or c 128 >= or not
        end
        tok @ tok-len @ "(){};,[]\"'`$" any-of? or if
            "[macro-signature-invalid] invalid macro parameter name '" tb-append tok @ tok-len @ tb-append
            "' in macro '" tb-append e.name@ e.name_len@ tb-append "' at " tb-append
            tok-line @ tb-dec ":" tb-append tok @ col-of tb-dec
            s tb-take str-text fail-tok
        end
        "if" tok= "else" tok= or "for" tok= or "while" tok= or "do" tok= or "word" tok= or
        "elif" tok= or lang-block? or
        "begin" tok= or "end" tok= or "again" tok= or "continue" tok= or "break" tok= or "exit" tok= or
        "get_addr" tok= or if
            "[macro-signature-invalid] '" tb-append tok @ tok-len @ tb-append
            "' is a reserved word and cannot be a parameter of macro '" tb-append e.name@ e.name_len@ tb-append
            "'" tb-append
            s tb-take str-text fail-tok
        end
        count for
            r@ 1 - params.name[] text-of tok @ tok-len @ s= if
                "[macro-signature-invalid] duplicate macro parameter '" tb-append tok @ tok-len @ tb-append
                "' in macro '" tb-append e.name@ e.name_len@ tb-append "'" tb-append
                s tb-take str-text fail-tok
            end
        end
    end
end

# A byte of the text is in the set.
[*, addr:ptr, n:int, set-addr:ptr | set-n:int] -> [* | bool]
word any-of?
    let a n sa sn in
        n for
            sa sn a n + r@ - u8@ byte-in? if
                1 ret
            end
        end
        0
    end
end

[*, set-addr:ptr, set-n:int | byte:int] -> [* | bool]
word byte-in?
    let sa sn b in
        sn for
            sa sn + r@ - u8@ b == if
                1 ret
            end
        end
        0
    end
end

# The token a macro's body starts with read (a quotation's error
# there is in the macro).
[* | entry:Entry] -> [*]
word body-token
    cur-def @ cur-mac @ cur-mac-n @
    let e:Entry d m n in
        cur-def e ! cur-mac e.name@ ! cur-mac-n e.name_len@ !
        token
        cur-def d ! cur-mac m ! cur-mac-n n !
    end
end

[*] -> [*]
word compile-macro
    token
    tok-len @ 0 == if
        "[macro-signature-invalid] macro name missing after 'macro'" fail
    end
    add-word
    pool-free @ 0
    let e:Entry params:Names count in
        0 pool-cell
        e body-token
        "(" tok= if
            begin
                token
                tok-len @ 0 == if
                    ct-tb-n @
                    let s in
                        "[macro-signature-invalid] unterminated parameter list for macro '" tb-append
                        e.name@ e.name_len@ tb-append "'" tb-append
                        s tb-take str-text fail
                    end
                end
                ")" tok= if
                    break
                end
                e params count macro-param-check
                tok @ pool-cell tok-len @ pool-cell
                1 count+!
            again
            e body-token
        end
        count params.count!
        e params macro-body
        e.ct@ dup if cur @ CtBody.until! else drop end
        e publish
        e.kind@ 6 == if
            # (its errors are the definition's)
            cur-def e ! cur-mac e.name@ ! cur-mac-n e.name_len@ !
            e.ct@ pv-eager drop
            cur-def 0 ! cur-mac-n 0 !
        end
    end
end

# A macro's body, from the token read on: a quotation
# that it emits, or code (up to its ;).
[*, entry:Entry | params:Names] -> [*]
word macro-body
    let e:Entry params in
        params e.body_x!
        6 e.kind!
        e tok @ tok-line @ ct-record-at
        e.ct@
        dup params CtBody.params!
        7 CtBody.ends!
        2 e.flags!
        tok @ u8@ '`' == tok @ tok-len @ has-splice? not and if
            tok @ 1 + e.body!
            tok-len @ 2 - e.body_n!
            token
            "emit" tok= if
                token
                ";" tok= if
                    5 e.kind!
                    ret
                end
            end
        end
        # (read as a definition of the macro's name: its ; at the level of its
        # blocks)
        cur-def e ! cur-mac e.name@ ! cur-mac-n e.name_len@ !
        # (fr: the frames open, blocks and lists, for mb-note; depth: the
        # blocks outside the lists; gone: a form of an older L2 passed, whose
        # end closes nothing: its place)
        0 0 0 -1 0 0 0 0
        let depth took lists guard fr gone gone_n gone_l in
            begin
                disp-set
                # (a $( ) of code in a $( )* repetition: the error here, in
                # the macro and its blocks)
                quote-tok? if
                    tok @ 1 + tok-len @ 2 - 0 rep-splice-at
                    dup if fr mb-note splice-in-rep end
                    drop
                end
                tok-len @ 0 == if
                    ct-tb-n @
                    let s in
                        "[parser-macro-unterminated] unterminated macro definition '" tb-append e.name@ e.name_len@ tb-append
                        "' (missing ';')" tb-append
                        s tb-take str-text
                        # (published to compiler.error's handlers, as
                        # terminal)
                        let ma mn in
                            ltok-at 2drop 2drop
                            rec-f ltok-file @ ! rec-ln ltok-line @ !
                            dg-n @
                            ma 28 + mn 28 - ct-str 1 "parser-macro-unterminated" "parser_error" rec-terminal
                            rec-f 0 !
                            dg-n @
                            ma mn ltok-at dg-error 2drop
                            dg-first
                        end
                    end
                    ltok-at 2drop 2drop
                    rec-f ltok-file @ ! rec-ln ltok-line @ !
                    dg-n @
                    "unclosed definition at EOF" ct-str 1 "parser-definition-unclosed" "parser_error" rec-terminal
                    rec-f 0 !
                    dg-n @
                    "unclosed definition at EOF" ltok-at dg-error 2drop
                    dg-first
                    ns-eof-check
                    dg-finish
                end
                # (; at the level of its blocks and lists)
                ";" tok= depth 0 == and lists 0 == and if
                    break
                end
                # (in a match, a clause's header, [pattern] => or [pattern]
                # when: read whole, no list)
                "[" tok= fr 0 > and guard fr != and if
                    mb-blocks fr MacroBlock.[] MacroBlock.kind@ 0xff band 7 == if
                        0 mb-header? if
                            mb-skip-header token continue
                        end
                    end
                end
                "[" tok= if
                    1 lists+!
                    1 fr+!
                    mb-blocks fr MacroBlock.[]
                    let b:MacroBlock in
                        tok-at b.col! b.line! 9 b.kind!
                    end
                end
                "]" tok= lists 0 > and if
                    -1 lists+!
                    # (the list's frame, and any block left open in it)
                    while fr 0 > and-if mb-blocks fr MacroBlock.[] MacroBlock.kind@ 0xff band 9 != end do
                        -1 fr+!
                    end
                    fr 0 > if -1 fr+! end
                end
                # (in a list: an end is an error, after the block it closes;
                # an again closes a begin)
                "end" tok= "again" tok= or lists 0 > and if
                    mb-blocks fr MacroBlock.[] MacroBlock.kind@ 0xff band 9 != if
                        -1 fr+!
                        "again" tok= not if
                            fr mb-note
                            "[parser-control-mismatch] 'end' inside an unclosed '[' list literal (missing ']')" fail
                        end
                    else
                        fr mb-note
                        "end" tok= if
                            "[parser-control-mismatch] 'end' inside an unclosed '[' list literal (missing ']')" fail
                        end
                        mb-blocks fr MacroBlock.[] ct-tb-n @
                        let b:MacroBlock s in
                            "[parser-control-mismatch] 'again' needs an open 'begin', but the innermost open block is '[' (opened at " tb-append
                            b.line@ tb-dec ":" tb-append b.col@ tb-dec ")" tb-append
                            s tb-take str-text fail
                        end
                    end
                end
                # (outside the lists the frames are the blocks: fr is depth)
                gone 0 == if
                    tok @ tok-len @ gone-now nip if tok @ gone! tok-len @ gone_n! tok-line @ gone_l! end
                end
                "end" tok= lists 0 == and if
                    depth 0 == if
                        gone if tok gone ! tok-len gone_n ! tok-line gone_l ! form-gone end
                        ct-tb-n @
                        let s in
                            "[parser-unexpected-end] unexpected 'end' at " tb-append tb-tok-at
                            s tb-take str-text fail
                        end
                    end
                    # (a match guard's `when` with no `=>` before it)
                    guard 0 >= if
                        guard mb-note
                        "[match-pattern-invalid] a match guard ('when') has no '=>'" fail
                    end
                    -1 depth+!
                    depth fr!
                end
                "word" tok= if
                    fr mb-note
                    "word" nested-def-error
                end
                # (a struct, cstruct, cunion: its words' definitions,
                # nested; a call of a word of its name defined)
                "struct" tok= find-word 0 == and if
                    fr mb-note
                    struct-in-def
                end
                "cstruct" tok= "cunion" tok= or find-word 0 == and if
                    fr mb-note
                    "cunion" tok= cstruct-in-def
                end
                "const" tok= if
                    fr mb-note
                    const-in-def
                end
                # (do: the while's block from there on)
                "do" tok= fr 0 > and if
                    mb-blocks fr MacroBlock.[]
                    let b:MacroBlock in
                        b.kind@ 0xff band 9 != if
                            tok-at b.col! b.line!
                            b.kind@ 0xff bnot band 2 bor b.kind!
                        end
                    end
                end
                "when" tok= lists 0 == and if
                    fr guard!
                end
                "=>" tok= fr guard == and if
                    -1 guard!
                end
                "again" tok= depth 0 > and lists 0 == and if
                    -1 depth+!
                    depth fr!
                end
                "elif" tok= lists 0 == and depth 0 > and if
                    mb-blocks depth MacroBlock.[] MacroBlock.kind.addr dup @ 1 40 shl bor !
                end
                "else" tok= "elif" tok= or if
                    # (the if's block is an else's from here)
                    fr 0 > if
                        mb-blocks fr MacroBlock.[]
                        dup MacroBlock.kind@ 0xff band 3 == if
                            dup tok-line @ MacroBlock.line! dup tok-column MacroBlock.col! MacroBlock.kind.addr dup @ 0xff bnot band 8 bor !
                        else
                            drop
                        end
                    end
                end
                # (the if an elif waits for: in its block)
                "if" tok= lists 0 == and depth mb-elif? and if
                    mb-blocks depth MacroBlock.[] MacroBlock.kind.addr dup @ 1 40 shl bnot band !
                    1 took!
                end
                "if" tok= took 1 == and not
                "if" tok= "while" tok= or "for" tok= or "begin" tok= or "match" tok= or block-opener? or and if
                    lists 0 == if 1 depth+! end
                    1 fr+!
                    mb-blocks fr MacroBlock.[]
                    let b:MacroBlock in
                        tok-at b.col! b.line!
                        "while" tok= if 1 elif "if" tok= if 3 elif "for" tok= if 4 else
                        "begin" tok= if 5 else mb-block-kind end end b.kind!
                    end
                    "match" tok= if fr mb-match-check end
                end
                0 took!
                "\\" tok= if
                    token
                end
                # (a quotation's error in the token: in the blocks open)
                mb-live fr 1 + !
                token
                mb-live 0 !
            again
        end
        cur-def 0 ! cur-mac-n 0 !
    end
end

# The blocks open in a macro's body as it is read, by depth (from 1; their
# kinds: 1 while_open, 2 while, 3 if, 4 for, 5 begin, 7
# match, 8 else, 9 list; bit 40: an elif read, its if not yet)
[*] -> [* | p:ptr:rax]
inline :asm mb-blocks { mov rax, [rel l2s_vars + 0x3388] } ;

# An elif read in the macro's block at that depth: the next if there
# continues its chain.
[* | depth:int] -> [* | bool]
word mb-elif?
    dup 0 > if mb-blocks swap MacroBlock.[] MacroBlock.kind@ 1 40 shl band 0 != else drop 0 end
end

# A match clause's header follows: the [ just read (ahead 0) or the next token
# a [ (ahead 1), the tokens to the first ] (a \ escaping one), then => or
# when.  Nothing is read.
[* | ahead:any] -> [* | bool]
word mb-header?
    0 64 ct-alloc ltok @ ltok-len @ ltok-line @ ltok-file @
    let ahead f ls la ll lln lf in
        ls lex-save
        ahead if token "[" tok= else 1 end if
            begin
                token
                tok-len @ 0 == if break end
                "\\" tok= if
                    token
                else
                    "]" tok= if
                        token "=>" tok= "when" tok= or f!
                        break
                    end
                end
            again
        end
        ls lex-load
        ltok la ! ltok-len ll ! ltok-line lln ! ltok-file lf !
        f
    end
end

# A match clause's header read, to its ].
[*] -> [*]
word mb-skip-header
    begin
        token
        "\\" tok= if
            token
        else
            "]" tok= if ret end
        end
    again
end

# A match in a macro's body followed by a clause: a [ whose pattern ends in ]
# and => or when.
[* | depth:int] -> [*]
word mb-match-check
    lex-keep
    let d st in
        token
        "[" tok= and-if match-header? end
        st lex-back
        not if
            d mb-note
            ct-tb-n @
            let s in
                "[match-pattern-invalid] 'match' must be followed by a '[pattern] =>' clause at " tb-append
                tb-tok-at
                s tb-take str-text fail-here
            end
        end
    end
end

# The kind of the block the token opens, for mb-blocks: a match's 7, let
# 10, defer 11, arena-scope 12, a registered word's 16 + its place in
# bo-names (15: one past those a byte holds).
[*] -> [* | kind:int]
word mb-block-kind
    "match" tok= if 7 ret end
    "let" tok= if 10 ret end
    "defer" tok= if 11 ret end
    "arena-scope" tok= if 12 ret end
    tok @ tok-len @ bo-find 16 + dup 255 > if drop 15 end
end

# The registered word of that kind of block.
[* | kind:int] -> [*, addr:ptr | len:int]
word mb-opener
    dup 16 < if drop "block" ret end
    16 - bo-names @ as Names swap Names.name[] text-of
end

# The next error's block note: the innermost of those blocks but
# a `let`.
[* | depth:int] -> [*]
word mb-note
    let d in
        while d 0 > and-if mb-blocks d MacroBlock.[] MacroBlock.kind@ 0xff band 6 == end do
            -1 d+!
        end
        d 0 > if
            mb-blocks d MacroBlock.[]
            ct-tb-n @
            let b:MacroBlock s in
                "inside '" tb-append
                b.kind@ 0xff band match
                    [1] => "while_open" [2] => "while" [3] => "if" [4] => "for" [5] => "begin"
                    [7] => "match" [8] => "else" [9] => "list" [10] => "let" [11] => "defer" [12] => "arena-scope"
                    [_] => b.kind@ 0xff band mb-opener
                end
                tb-append "' block opened at " tb-append b.line@ tb-dec ":" tb-append b.col@ tb-dec
                s tb-take str-text dg-fn swap ! dg-fa swap !
            end
        end
    end
end

# An error at the token
# before the token (the last one read, at the end of the input), without
# the parser's notes; no extra text (0 0).
[*, msg-addr:ptr | msg-len:int] -> [*, msg-addr:ptr, msg-len:int, extra-addr:ptr, extra-len:int, file:any | line:int]
word ltok-at
    dg-col ltok @ col-of ! dg-len ltok-len @ ! dg-line ltok-line @ ! dg-noctx 1 !
    0 0 ltok-file @ ltok-line @
end

# The quotation has a $( ) (then its macro is code).
[*, addr:ptr | n:int] -> [* | bool]
word has-splice?
    let a n in
        while n 1 > do
            a u8@ '\\' == if
                1 a+! -1 n+!
            else
                a u8@ '$' == a 1 + u8@ '(' == and if
                    1 ret
                end
            end
            1 a+! -1 n+!
        end
        0
    end
end

# A byte of a parameter's name.
[* | c:int] -> [* | bool]
word name-byte?
    let c in
        c is_alnum? c '_' == or c 0x7f > or
    end
end

# The argument of the parameter named.
[*, addr:ptr, n:int, params:Names | args:Text] -> [*]
word put-argument
    let a n params:Names args:Text in
        params.count@ for
            params.count@ r@ -
            let i in
                i params.name[] text-of a n s= if
                    args i Text.[] text-of over over xm-note pool-append
                    ret
                end
            end
        end
        "unknown macro parameter" a n file @ tok-line @ fail-at
    end
end

# An expansion past the depth limit (the input's nesting) is an error.
[* | entry:Entry] -> [* | entry:Entry]
word exp-deep
    mdepth @ 47 shr 1 + exp-limit @ dup 0 == if drop 256 end > if
        dup
        let e:Entry in
            ct-tb-n @
            let s in
                "[macro-expansion-limit] expansion depth limit (" tb-append
                exp-limit @ dup 0 == if drop 256 end tb-dec
                ") exceeded while expanding '" tb-append e.name@ e.name_len@ tb-append "'" tb-append
                dg-nostack 1 !
                tok-place
                let l c f in
                    dg-col c 1 + ! dg-len tok @ tok-len @ cp-count ! dg-line l !
                    s tb-take str-text 0 0 f l fail-at
                end
            end
        end
    end
end

# A macro expansion, out of the compile's budget (--max-expansions, a
# million by default): past it, an error at the token read.
[* | entry:Entry] -> [*]
word exp-spend
    exp-deep
    exp-count exp-count @ 1 + !
    exp-count @ exp-budget @ dup 0 == if drop 1000000 end > if
        let e:Entry in
            ct-tb-n @
            let s in
                "[macro-expansion-limit] macro expansion budget (" tb-append
                exp-budget @ dup 0 == if drop 1000000 end tb-dec
                " expansions) used up while expanding '" tb-append e.name@ e.name_len@ tb-append
                "' (--max-expansions raises it)" tb-append
                dg-nostack 1 !
                # (at the token's place, an expansion's where its text came
                # from)
                tok-place
                let l c f in
                    dg-col c 1 + ! dg-len tok @ tok-len @ cp-count ! dg-line l !
                    s tb-take str-text 0 0 f l fail-at
                end
            end
        end
    end
    drop
end

# A macro of text expanded: its text read next (a region, its frame
# the macro's).
# A macro made runtime-only: an error where it is used (it runs at compile
# time).
[* | entry:Entry] -> [* | entry:Entry]
word macro-rt-check
    dup Entry.flags@ 2048 band if
        ct-tb-n @
        let e:Entry s in
            "[ct-runtime-only-target] macro '" tb-append e.name@ e.name_len@ tb-append
            "' is runtime-only and cannot run at compile time" tb-append
            s tb-take str-text fail-tok
        end
    end
end

[* | entry:Entry] -> [*]
word expand-macro
    macro-rt-check
    tok @ tok-len @
    let e ta tn in
        e macro-text
        2dup e ta tn xr-macro
        2dup ta ft-expanded
        push-input
        e ta pm-frame
        cd-on @ if e cd-expanded end
    end
end

# A string or character literal at p of a macro's text copied as it is
# (its escapes too: none is the quotation's): p and n past its closing
# quote.
[*, p:ptr | n:int] -> [*, p:ptr | n:int]
word mt-literal
    let p n in
        p u8@
        let q in
            p 1 xm-note q pool-byte
            1 p+! -1 n+!
            while n 0 > do
                p u8@
                let d in
                    d '\\' == n 1 > and if
                        p 1 xm-note d pool-byte
                        1 p+! -1 n+!
                        p 1 xm-note p u8@ pool-byte
                        1 p+! -1 n+!
                        continue
                    end
                    p 1 xm-note d pool-byte
                    1 p+! -1 n+!
                    d q == if p n ret end
                end
            end
            p n
        end
    end
end

# The length of NAME when the text at p is a token $NAME of its own (bot:
# a token starts there), NAME an identifier: only those are spliced (a $ in a
# word, or before no name, is text); 0 when not.
[*, p:ptr, n:int | bot:any] -> [* | len:int]
word mt-splice-len
    let p n bot in
        bot not p u8@ '$' != or if 0 ret end
        0
        let len in
            while len 1 + n < and-if p len + 1 + u8@ name-byte? end do
                1 len+!
            end
            len 0 == if 0 ret end
            p 1 + u8@ digit-value 10 < if 0 ret end
            len 1 + n < if
                p len + 1 + u8@
                dup 33 < swap "()[]{};,\"'" rot byte-in? or not if 0 ret end
            end
            len
        end
    end
end

# Its arguments read, the text it gives (in the pool).
[* | entry:Entry] -> [*, start:ptr | end:ptr]
word macro-text
    let e:Entry in
        # (expanded: kept after the parse)
        e.flags@ 0x80000 bor e.flags!
        # (its text mapped: the place of each token in it is where its
        # bytes came from)
        xm-want? xm-pub swap ! xm-on 1 !
        e exp-spend
        e.body_x@ pool-free @ tok @ tok-len @ now-ns tr @ if tr-tsc else 0 end
        let params:Names args ta tn t0 tt in
            xa-n @ e ta tn xa-push
            params.count@ for
                token
                tok-len @ 0 == if
                    "missing macro argument" fail
                end
                tok @ u8@ '`' == and-if bq-tok? end if
                    tok @ 1 + pool-cell tok-len @ 2 - pool-cell
                else
                    # (an escape's token: as the escape)
                    tok @ esc-place
                    let h in
                        h if h pool-cell h esc-end h - pool-cell else tok @ pool-cell tok-len @ pool-cell end
                    end
                end
            end
            e.body@ e.body_n@ pool-free @ 1
            let p n start bot in
                while n 0 > do
                    p u8@
                    let c in
                        # (a string or character literal as it is: it ends a
                        # token)
                        c is? ['"' | '\''] if
                            p n mt-literal n! p!
                            1 bot!
                            continue
                        end
                        c '\\' == n 1 > and if
                            # (the character escaped is at its escape)
                            p
                            p 1 + u8@
                            is? ['`' | '$' | '\\'] if
                                1 p+! -1 n+!
                            end
                            1 xm-note
                            p u8@ pool-byte
                            1 p+! -1 n+!
                            0 bot!
                            continue
                        end
                        p n bot mt-splice-len
                        dup if
                            let len in
                                p 1 + len params args put-argument
                                len 1 + p+! n len 1 + - n!
                            end
                            0 bot!
                            continue
                        end
                        drop
                        p 1 xm-note
                        c pool-byte
                        1 p+! -1 n+!
                        c 33 < "()[]{};," c byte-in? or bot!
                    end
                end
                xa-n swap !
                tr @ if e tr-tsc tt - tr-macro-time end
                xm-on @ if
                    xm-on 0 !
                    xm-pub @ if e ta tn start pool-free @ t0 macro-event end
                end
                start pool-free @
            end
        end
    end
end

# ---- macro.expansion -------------------------------------------------------
# Each expansion of a macro of text is told with the macro's name, the place
# it was called, and the tokens it gave, each with its origin (the place in
# the source its text came from: the macro's body, or the argument given) and
# its expansion frame.  While the event is wanted, the bytes an expansion
# copies into the pool are mapped to where they came from.

[*] -> [* | p:ptr:rax]
inline :asm xm-pub { lea rax, [rel l2s_vars + 0xef8] } ;       # macro.expansion wanted of the expansion
[*] -> [* | p:ptr:rax]
inline :asm xm-tab { lea rax, [rel l2s_vars + 0xcc0] } ;       # the pool's copied runs (CopiedRun),
[*] -> [* | p:ptr:rax]
inline :asm xm-n { lea rax, [rel l2s_vars + 0xcc8] } ;         # how many
[*] -> [* | p:ptr:rax]
inline :asm xm-on { lea rax, [rel l2s_vars + 0xcd0] } ;        # an expansion being mapped
[*] -> [* | p:ptr:rax]
inline :asm xm-ch { lea rax, [rel l2s_vars + 0xcd8] } ;        # tokens' frames (TokenFrame),
[*] -> [* | p:ptr:rax]
inline :asm xm-chn { lea rax, [rel l2s_vars + 0xce0] } ;       # how many
[*] -> [* | p:ptr:rax]
inline :asm xm-ct { lea rax, [rel l2s_vars + 0xce8] } ;        # a macro of code about to run: its
[*] -> [* | p:ptr:rax]
inline :asm xm-ta { lea rax, [rel l2s_vars + 0xcf0] } ;        # entry and the token that called it
[*] -> [* | p:ptr:rax]
inline :asm xm-tn { lea rax, [rel l2s_vars + 0xcf8] } ;
[*] -> [* | p:ptr:rax]
inline :asm opt-mprev { lea rax, [rel l2s_vars + 0xd00] } ;    # --macro-preview
[*] -> [* | p:ptr:rax]
inline :asm mprof-to { lea rax, [rel l2s_vars + 0xd08] } ;     # --macro-profile's destination (addr,
[*] -> [* | p:ptr:rax]
inline :asm mprof-ton { lea rax, [rel l2s_vars + 0xd10] } ;    # length; 0: none)
[*] -> [* | p:ptr:rax]
inline :asm mprof-n { lea rax, [rel l2s_vars + 0xd18] } ;      # how many rows it has
[*] -> [* | p:ptr:rax]
inline :asm mprof-tab { lea rax, [rel l2s_vars + 0xd20] } ;    # its rows (MacroRow)
[*] -> [* | p:ptr:rax]
inline :asm xm-t0 { lea rax, [rel l2s_vars + 0xd28] } ;        # when the macro of code to run began
[*] -> [* | p:ptr:rax]
inline :asm opt-clean { lea rax, [rel l2s_vars + 0xd30] } ;    # --clean
[*] -> [* | p:ptr:rax]
inline :asm opt-tmp { lea rax, [rel l2s_vars + 0xd38] } ;      # --temp-dir (a C string; 0: build)

# --dump-cfg: the control flow graph of each definition emitted.  While it is
# asked for, each op's place (its line above bit 47, its file record below) is
# kept beside it: rc-ln for the ops being made, rc-wl and rc-ol for those a
# pass reads and makes, rc-dl for each definition's (by its entry's number).
[*] -> [* | p:ptr:rax]
inline :asm opt-cfg { lea rax, [rel l2s_vars + 0x3570] } ;      # --dump-cfg
[*] -> [* | p:ptr:rax]
inline :asm cfg-path { lea rax, [rel l2s_vars + 0x3578] } ;     # its path (a C string; 0: TEMP/STEM.cfg.dot)
[*] -> [* | p:ptr:rax]
inline :asm rc-ln { lea rax, [rel l2s_vars + 0x3580] } ;
[*] -> [* | p:ptr:rax]
inline :asm rc-wl { lea rax, [rel l2s_vars + 0x3588] } ;
[*] -> [* | p:ptr:rax]
inline :asm rc-ol { lea rax, [rel l2s_vars + 0x3590] } ;
[*] -> [* | p:ptr:rax]
inline :asm rc-lln { lea rax, [rel l2s_vars + 0x3598] } ;       # past the op a pass copied last (its ops made: that op's place)
[*] -> [* | p:ptr:rax]
inline :asm rc-dl { lea rax, [rel l2s_vars + 0x35a0] } ;
[*] -> [* | p:ptr:rax]
inline :asm rc-dlcap { lea rax, [rel l2s_vars + 0x35a8] } ;
[*] -> [* | p:ptr:rax]
inline :asm rc-cpl { lea rax, [rel l2s_vars + 0x35b0] } ;       # the place of the op rc-out copies (-1: none)
[*] -> [* | p:ptr:rax]
inline :asm cfg-at { lea rax, [rel l2s_vars + 0x35c0] } ;       # the place the ops made now have (0: the token's)
[*] -> [* | p:ptr:rax]
inline :asm cfg-mark { lea rax, [rel l2s_vars + 0x35c8] } ;     # what the ops made now are in the graph (a place's low 3 bits):
        # 0 themselves, 1 nothing (a match's tests and guards), 2 a
        # match_select, 3 a match_leave, then the op
[*] -> [* | p:ptr:rax]
inline :asm cel-tab { lea rax, [rel l2s_vars + 0x35d0] } ;       # ct-op-emit's labels in a plain build's ops: name (an address and
          # length) and number, 24 bytes each
[*] -> [* | p:ptr:rax]
inline :asm cel-n { lea rax, [rel l2s_vars + 0x35d8] } ;
[*] -> [* | p:ptr:rax]
inline :asm top-lgm { lea rax, [rel l2s_vars + 0x3608] } ;    # lg-mute and on before top-level code (top-check)
[*] -> [* | p:ptr:rax]
inline :asm top-on { lea rax, [rel l2s_vars + 0x3610] } ;
# (0x3618: libl2s.sl's m-nflt)
[*] -> [* | p:ptr:rax]
inline :asm oa-doff { lea rax, [rel l2s_vars + 0x3630] } ;    # .data's offset in the executable's file
[*] -> [* | p:ptr:rax]
inline :asm stem-lock { lea rax, [rel l2s_vars + 0x3638] } ;    # <temp>/<stem>.lock held (see write-temp-asm)
[*] -> [* | p:ptr:rax]
inline :asm inc-rel { lea rax, [rel l2s_vars + 0x3650] } ;    # the path -I directories are relative to (0: the file's)
[*] -> [* | p:ptr:rax]
inline :asm inc-rel-n { lea rax, [rel l2s_vars + 0x3658] } ;
[*] -> [* | p:ptr:rax]
inline :asm rch-raw { lea rax, [rel l2s_vars + 0x3660] } ;    # mark-reached follows a CT reader's calls as parsed too
[*] -> [* | p:ptr:rax]
inline :asm rwp-tab { lea rax, [rel l2s_vars + 0x3668] } ;    # the rewrites applied (see rwp-add)
[*] -> [* | p:ptr:rax]
inline :asm rwp-n { lea rax, [rel l2s_vars + 0x3670] } ;
[*] -> [* | p:ptr:rax]
inline :asm bc-on { lea rax, [rel l2s_vars + 0x3698] } ;    # the build cache is used: what the compile reads recorded
[*] -> [* | p:ptr:rax]
inline :asm bc-fx { lea rax, [rel l2s_vars + 0x36a0] } ;    # compile-time code with effects ran
[*] -> [* | p:ptr:rax]
inline :asm bc-deps { lea rax, [rel l2s_vars + 0x36a8] } ;    # the files read ('f' and the path) and the places not found ('a'), a list
[*] -> [* | p:ptr:rax]
inline :asm bc-key { lea rax, [rel l2s_vars + 0x36b0] } ;    # the options' text (a string record)
[*] -> [* | p:ptr:rax]
inline :asm bc-dir { lea rax, [rel l2s_vars + 0x36b8] } ;    # the cache's directory (a C string)
[*] -> [* | p:ptr:rax]
inline :asm bc-man { lea rax, [rel l2s_vars + 0x36c0] } ;    # the entry's manifest (a C string)
[*] -> [* | p:ptr:rax]
inline :asm bc-cwd { lea rax, [rel l2s_vars + 0x36c8] } ;    # the working directory (a C string)
[*] -> [* | p:ptr:rax]
inline :asm bc-notes { lea rax, [rel l2s_vars + 0x36d0] } ;    # what the compile told on stderr
[*] -> [* | p:ptr:rax]
inline :asm bc-off { lea rax, [rel l2s_vars + 0x36d8] } ;    # --no-cache
[*] -> [* | p:ptr:rax]
inline :asm opt-force { lea rax, [rel l2s_vars + 0x36e0] } ;    # --force
[*] -> [* | p:ptr:rax]
inline :asm mod-on { lea rax, [rel l2s_vars + 0x36e8] } ;    # --artifact module
[*] -> [* | p:ptr:rax]
inline :asm mod-list { lea rax, [rel l2s_vars + 0x36f0] } ;    # the module's words and their comments (a list)
[*] -> [* | p:ptr:rax]
inline :asm mod-k { lea rax, [rel l2s_vars + 0x36f8] } ;    # how many
[*] -> [* | p:ptr:rax]
inline :asm mod-tab { lea rax, [rel l2s_vars + 0x3700] } ;    # each one's label and whether it has code (32 bytes)
[*] -> [* | p:ptr:rax]
inline :asm mb-buf { lea rax, [rel l2s_vars + 0x3708] } ;    # the module's assembly being made
[*] -> [* | p:ptr:rax]
inline :asm mb-n { lea rax, [rel l2s_vars + 0x3710] } ;    # its length
[*] -> [* | p:ptr:rax]
inline :asm lk-lib-lo { lea rax, [rel l2s_vars + 0x3718] } ;    # the eval library's code in a traced program: its start
[*] -> [* | p:ptr:rax]
inline :asm lk-lib-hi { lea rax, [rel l2s_vars + 0x3720] } ;    # its end
[*] -> [* | p:ptr:rax]
inline :asm opt-oset { lea rax, [rel l2s_vars + 0x3728] } ;    # -O on the command line (a flags pragma's not taken)
[*] -> [* | p:ptr:rax]
inline :asm opt-o0 { lea rax, [rel l2s_vars + 0x20c0] } ;      # -O0 (or --fast-build): no optimization
[*] -> [* | p:ptr:rax]
inline :asm opt-o2 { lea rax, [rel l2s_vars + 0x20c8] } ;      # -O2: larger words inlined
[*] -> [* | p:ptr:rax]
inline :asm cv-gmode { lea rax, [rel l2s_vars + 0x3730] } ;    # --coverage: in a match's guard
[*] -> [* | p:ptr:rax]
inline :asm cv-gbase { lea rax, [rel l2s_vars + 0x3738] } ;    # the match's place in the points
[*] -> [* | p:ptr:rax]
inline :asm cv-gk { lea rax, [rel l2s_vars + 0x3740] } ;    # its guards' points so far
[*] -> [* | p:ptr:rax]
inline :asm cv-ord { lea rax, [rel l2s_vars + 0x3748] } ;    # the points in order (indexes)
[*] -> [* | p:ptr:rax]
inline :asm cv-mbody { lea rax, [rel l2s_vars + 0x3750] } ;    # a clause's body made
[*] -> [* | p:ptr:rax]
inline :asm cv-gkey { lea rax, [rel l2s_vars + 0x3758] } ;    # a match's guards' points: after this key
[*] -> [* | p:ptr:rax]
inline :asm cv-gk2 { lea rax, [rel l2s_vars + 0x3760] } ;    # how many so far
[*] -> [* | p:ptr:rax]
inline :asm cv-ddef { lea rax, [rel l2s_vars + 0x3768] } ;    # the match's tests' place: the word
[*] -> [* | p:ptr:rax]
inline :asm cv-dfile { lea rax, [rel l2s_vars + 0x3770] } ;    # the file
[*] -> [* | p:ptr:rax]
inline :asm cv-dline { lea rax, [rel l2s_vars + 0x3778] } ;    # the line
[*] -> [* | p:ptr:rax]
inline :asm dce-xt { lea rax, [rel l2s_vars + 0x3780] } ;    # each block's code before the asm pass (addr, n)
[*] -> [* | p:ptr:rax]
inline :asm dce-xcap { lea rax, [rel l2s_vars + 0x3788] } ;    # how many blocks it has room for
# (0x3790, 0x3798: libl2s.sl's ev-base, ev-prog-stack)
[*] -> [* | p:ptr:rax]
inline :asm helper-hook { lea rax, [rel l2s_vars + 0x37a0] } ;    # libl2s: the helper's requests answered in its own process
# (text-floor is libl2s.sl's m-nwords, the same cell on purpose: the words
# below it are an earlier eval's; the compiler leaves it 0)
[*] -> [* | p:ptr:rax]
inline :asm text-floor { lea rax, [rel l2s_vars + 0x2888] } ;    # libl2s's eval: the words before its text's (their code another text's)
[*] -> [* | p:ptr:rax]
inline :asm rs-at { lea rax, [rel l2s_vars + 0x3690] } ;    # where the word's --check-rstack prologue is in the output
[*] -> [* | p:ptr:rax]
inline :asm prag-list { lea rax, [rel l2s_vars + 0x3688] } ;    # the flags pragmas' words for the linker (a list)
[*] -> [* | p:ptr:rax]
inline :asm dce-ebn { lea rax, [rel l2s_vars + 0x3680] } ;    # the entries dce-eb and dce-rb have a cell for
[*] -> [* | p:ptr:rax]
inline :asm rwp-ns { lea rax, [rel l2s_vars + 0x3678] } ;    # where rw-preview's row's tokens start in ct-tb
[*] -> [* | p:ptr:rax]
inline :asm top-entry { lea rax, [rel l2s_vars + 0x3600] } ;    # <top>: top-level code's definition, read and dropped
[*] -> [* | p:ptr:rax]
inline :asm oa-tal { lea rax, [rel l2s_vars + 0x35f0] } ;    # the own assembler's largest align in .text
[*] -> [* | p:ptr:rax]
inline :asm oa-dal { lea rax, [rel l2s_vars + 0x35f8] } ;    # and in .data
[*] -> [* | p:ptr:rax]
inline :asm cv-emw { lea rax, [rel l2s_vars + 0x35e8] } ;    # --coverage: the definition whose code is being written
[*] -> [* | p:ptr:rax]
inline :asm opt-align { lea rax, [rel l2s_vars + 0x35e0] } ;    # --align: words and for loops' heads at 16-byte boundaries
[*] -> [* | p:ptr:rax]
inline :asm rc-ohw { lea rax, [rel l2s_vars + 0x35b8] } ;       # the most ops a pass has made (those taken back keep their places)
[*] -> [* | p:ptr:rax]
inline :asm opt-pgo { lea rax, [rel l2s_vars + 0x4af0] } ;       # --profile-use's file (the address of its bytes, their count, --profile-layout given)
[*] -> [* | p:ptr:rax]
inline :asm opt-annot { lea rax, [rel l2s_vars + 0xd40] } ;    # --annotate-asm
[*] -> [* | p:ptr:rax]
inline :asm an-file { lea rax, [rel l2s_vars + 0xd48] } ;      # the place annotated last (file entry,
[*] -> [* | p:ptr:rax]
inline :asm an-line { lea rax, [rel l2s_vars + 0xd50] } ;      # line)
[*] -> [* | p:ptr:rax]
inline :asm opt-pie { lea rax, [rel l2s_vars + 0xd58] } ;      # --pie
[*] -> [* | p:ptr:rax]
inline :asm opt-libc { lea rax, [rel l2s_vars + 0xd60] } ;     # --libc
[*] -> [* | p:ptr:rax]
inline :asm ct-breaks { lea rax, [rel l2s_vars + 0xd68] } ;    # --ct-break's names (a list; 0: none)
[*] -> [* | p:ptr:rax]
inline :asm ctp-on { lea rax, [rel l2s_vars + 0xd70] } ;       # --ct-profile, and its destination (a
[*] -> [* | p:ptr:rax]
inline :asm ctp-to { lea rax, [rel l2s_vars + 0xd78] } ;       # C string; 0: stderr)
[*] -> [* | p:ptr:rax]
inline :asm ctp-n { lea rax, [rel l2s_vars + 0xd80] } ;        # its rows: name (addr, length), calls,
[*] -> [* | p:ptr:rax]
inline :asm ctp-tab { lea rax, [rel l2s_vars + 0xd88] } ;      # time (32 bytes each)
[*] -> [* | p:ptr:rax]
inline :asm opt-debug { lea rax, [rel l2s_vars + 0xd90] } ;    # --debug
[*] -> [* | p:ptr:rax]
inline :asm opt-dbg { lea rax, [rel l2s_vars + 0xd98] } ;      # --dbg
[*] -> [* | p:ptr:rax]
inline :asm opt-cov { lea rax, [rel l2s_vars + 0xda0] } ;      # points are written (ct-program-point-code): recorded
[*] -> [* | p:ptr:rax]
inline :asm cv-n { lea rax, [rel l2s_vars + 0xda8] } ;         # (path, line, word: 24 bytes each),
[*] -> [* | p:ptr:rax]
inline :asm cv-tab { lea rax, [rel l2s_vars + 0xdb0] } ;       # and the place recorded last (word,
[*] -> [* | p:ptr:rax]
inline :asm cv-def { lea rax, [rel l2s_vars + 0xdb8] } ;       # file, line)
[*] -> [* | p:ptr:rax]
inline :asm cv-file { lea rax, [rel l2s_vars + 0xdc0] } ;
[*] -> [* | p:ptr:rax]
inline :asm cv-line { lea rax, [rel l2s_vars + 0xdc8] } ;
[*] -> [* | p:ptr:rax]
inline :asm cv-kept { lea rax, [rel l2s_vars + 0xdd0] } ;      # the points of words main reaches
[*] -> [* | p:ptr:rax]
inline :asm opt-prof { lea rax, [rel l2s_vars + 0xdd8] } ;     # ct-program-frame-table (--profile's plugin)
[*] -> [* | p:ptr:rax]
inline :asm opt-watch { lea rax, [rel l2s_vars + 0xde0] } ;    # --watch, and the snapshot being
[*] -> [* | p:ptr:rax]
inline :asm ws-buf { lea rax, [rel l2s_vars + 0xde8] } ;       # taken of the files it follows
[*] -> [* | p:ptr:rax]
inline :asm ws-n { lea rax, [rel l2s_vars + 0xdf0] } ;
[*] -> [* | p:ptr:rax]
inline :asm opt-repl { lea rax, [rel l2s_vars + 0xdf8] } ;     # --repl, and its inputs run so far
[*] -> [* | p:ptr:rax]
inline :asm repl-n { lea rax, [rel l2s_vars + 0xe00] } ;
[*] -> [* | p:ptr:rax]
inline :asm cx-n { lea rax, [rel l2s_vars + 0xe08] } ;         # the words whose ct.execute.end is to
[*] -> [* | p:ptr:rax]
inline :asm cx-tab { lea rax, [rel l2s_vars + 0xe10] } ;       # come: name, length, start (24 bytes)
[*] -> [* | p:ptr:rax]
inline :asm cx-sv-n { lea rax, [rel l2s_vars + 0xe18] } ;      # those an error unwound last (to begin
[*] -> [* | p:ptr:rax]
inline :asm cx-sv { lea rax, [rel l2s_vars + 0xe20] } ;        # again when a handler resumes in place)
[*] -> [* | p:ptr:rax]
inline :asm rec-started { lea rax, [rel l2s_vars + 0xe28] } ;  # compile.recovery.start published for
[*] -> [* | p:ptr:rax]
inline :asm rec-diag { lea rax, [rel l2s_vars + 0xe30] } ;     # the chain, its last diagnostic, the
[*] -> [* | p:ptr:rax]
inline :asm rec-retrying { lea rax, [rel l2s_vars + 0xe38] } ; # retried form read, an
[*] -> [* | p:ptr:rax]
inline :asm rec-endp { lea rax, [rel l2s_vars + 0xe40] } ;     # end due at the next form (its attempt
[*] -> [* | p:ptr:rax]
inline :asm rec-end-att { lea rax, [rel l2s_vars + 0xe48] } ;  # and limit)
[*] -> [* | p:ptr:rax]
inline :asm rec-end-lim { lea rax, [rel l2s_vars + 0xe50] } ;
[*] -> [* | p:ptr:rax]
inline :asm cx-rt { lea rax, [rel l2s_vars + 0xe60] } ;        # ct.execute's runtime_mode (main run by
                                        # --ct-run-main)
[*] -> [* | p:ptr:rax]
inline :asm cg-wdepth { lea rax, [rel l2s_vars + 0xe58] } ;    # the let blocks open in the code
                                        # being compiled

# An expansion is told (the event, --macro-preview,
# --macro-profile), not while compile-time code reads a word again.
[*] -> [* | bool]
word xm-want?
    ct-target @ if 0 ret end
    opt-mprev @ mprof-to @ or cd-on @ or if 1 ret end
    "macro.expansion" ev-wanted?
end

# A call tree node of the macro added to --macro-profile's row of it
# (made when it has none).
[*, entry:Entry | node:CallNode] -> [*]
word mprof-add
    let e:Entry nd:CallNode in
        0
        mprof-n @ for
            dup 0 == if
                mprof-tab @ r@ 1 - MacroRow.[]
                dup MacroRow.name@ over MacroRow.name_len@ e.name@ e.name_len@ s= if nip else drop end
            end
        end
        dup 0 == if
            drop mprof-tab @ mprof-n @ MacroRow.[]
            dup e.name@ MacroRow.name! dup e.name_len@ MacroRow.name_len!
            dup 0 MacroRow.calls! dup 0 MacroRow.tokens! dup 0 MacroRow.time! dup 0 MacroRow.longest!
            mprof-n mprof-n @ 1 + !
        end
        let r:MacroRow in
            r if
                nd.calls@ r.calls+!
                nd.tokens@ r.tokens+!
                nd.all@ tr-ns r.time+!
                r.longest@ nd.longest@ tr-ns max r.longest!
            end
        end
    end
end

# The node's and its children's macros added to the rows.
[* | node:CallNode] -> [*]
word mprof-node
    let nd:CallNode in
        nd.entry@ dup if tr-macro? else drop 0 end if nd.entry@ nd mprof-add end
        nd.child@
        let c:CallNode in
            while c do
                c mprof-node
                c.next@ c!
            end
        end
    end
end

# --macro-profile's rows, a view of the time report's call tree: its
# macros' nodes added up by macro.
[*] -> [*]
word mprof-rows
    tr-calibrate
    mprof-tab @ 0 == if "mprof-tab" grow-table mprof-tab swap ! end
    mprof-n 0 !
    tr @ TimeState.croot@ mprof-node
end

# x / 10^d with d decimals (x >= 0).
[*, x:int | d:int] -> [*]
word tb-fixed
    let x d in
        1 d for 10 * end
        dup x swap %
        let m f in
            x m / tb-dec '.' tb-byte
            d for
                m 10 / m!
                f m / tb-dec
                f m % f!
            end
        end
    end
end


# The next n bytes the pool takes are copied from src.
[*, src:ptr | n:int] -> [*]
word xm-note
    xm-on @ 0 == if drop drop ret end
    let s n in
        xm-tab @ 0 == if "xm-tab" grow-table xm-tab swap ! end
        xm-n @ if
            xm-tab @ xm-n @ 1 - CopiedRun.[]
            let t:CopiedRun in
                t.at@ t.len@ + pool-free @ == t.from@ t.len@ + s == and if
                    n t.len+! ret
                end
            end
        end
        xm-tab @ xm-n @ CopiedRun.[]
        let t:CopiedRun in pool-free @ t.at! n t.len! s t.from! end
        xm-n xm-n @ 1 + !
    end
end

# Where the byte was copied from, through each expansion.
[* | addr:ptr] -> [* | addr:ptr]
word xm-src
    let a in
        64
        let k in
            while k 0 > and-if a pool >= a pool-free @ < and end do
                -1 k+!
                0
                let hit in
                    xm-n @ for
                        hit 0 == if
                            xm-tab @ r@ 1 - CopiedRun.[]
                            let t:CopiedRun in
                                a t.at@ >= a t.at@ t.len@ + < and if
                                    1 hit!
                                    t.from@ a t.at@ - + a!
                                end
                            end
                        end
                    end
                    hit 0 == if 0 k! end
                end
            end
        end
        a
    end
end

# The origin of the text, through the texts the
# compiler and compile-time code made too (nil when it is in no file).
[*, addr:ptr | n:int] -> [*, kind:int | payload:any]
word any-origin
    over over xm-origin
    let a n k v in
        k 7 != if k v ret end
        # (a token compile-time code emitted: its own origin)
        a ao-find dup if
            dup Origin.kind@ 0 == if Origin.from@ token-origin-map 8 swap ret end
        end
        drop
        # (a token compile-time code made, its text copied since: its own
        # origin)
        a addr-token dup if token-origin-map 8 swap ret end
        drop
        a addr-place
        let f:File p in
            f 0 == if 7 0 ret end
            # (the token there: its length where its last byte came from,
            # when that is in the same text; an escape's character is at
            # its escape)
            n 1 max
            let k in
                a n + 1 - addr-place
                let f2 p2 in
                    f2 f == p2 p >= and p2 p - n 2 * < and if
                        p2 u8@ '\\' == if 1 p2+! end
                        p2 p - 1 + k!
                    end
                end
                f.start@ f file-abs-path norm-path p f.start@ - dup k + text-origin
            end
            8 swap
        end
    end
end

# The tokens of the text read, with their origins and the
# frame (a quotation as its backticks and its tokens).
[*, list:List | frame:Map] -> [*]
word xm-tokens
    0 0 0
    let l fr hs py qa in
        begin
            # (an :asm body: a ; comment one token to the line's end, as in a
            # quotation)
            qa if
                while more and-if peek is_space? end do adv end
                more and-if peek ';' == end if
                    tok-len @ 0 > if
                        ltok tok @ ! ltok-len tok-len @ ! ltok-line tok-line @ ! ltok-file file @ !
                    end
                    tok cur @ ! tok-line lineno @ !
                    while more and-if peek '\n' != end do adv end
                    tok-len cur @ tok @ - !
                    l fr xm-push
                    continue
                end
            end
            token
            tok-len @ 0 == if break end
            qa if
                "}" tok= if 0 qa! end
            else
                hs 1 == if
                    2 hs!
                elif hs 2 == if
                    "(" tok= py not and if
                        3 hs!
                    elif "[" tok= py not and if
                        asm-decl-skip
                    elif ":asm" tok= ":py" tok= or if
                        1 hs! ":py" tok= py!
                    else
                        0 hs!
                        "{" tok= py not and if 1 qa! end
                    end
                elif hs 3 == if
                    ")" tok= if 2 hs! end
                else
                    ":asm" tok= ":py" tok= or if 1 hs! ":py" tok= py! end
                end
            end
            quote-tok? if
                tok @ tok-len @ cur @ src-end @
                let qa qn oc oe in
                    l fr qa xm-tick
                    cur qa 1 + ! src-end qa qn + 1 - !
                    l fr xm-tokens
                    cur oc ! src-end oe !
                    l fr qa qn + 1 - xm-tick
                end
                continue
            end
            l fr xm-push
        again
    end
end

# The token read, with its origin and its expansion chain
# (the frame, after the chain of the token of an expansion its text was
# copied from: outermost first).
[*, list:List | frame:Map] -> [*]
word xm-push
    tok-value
    let l fr v:TokenValue in
        tok @ tok-len @ any-origin
        over 8 == if nip v.origin! else drop drop end
        v fr tok @ tok-len @ xm-chain
        l 3 v list-push
    end
end

# The token's expansion chain: the frame after the
# chain of the token of an expansion its text (n bytes at addr) was copied
# from; noted for the expansions it is copied into.
[*, token:TokenValue, frame:Map, addr:ptr | n:int] -> [*]
word xm-chain
    list-make
    let v fr a n ch in
        a xm-prev-chain
        let pc:List in
            pc if
                0
                let i in
                    while i pc.count@ < do
                        ch pc i list-at val@ list-push
                        1 i+!
                    end
                end
            end
        end
        ch 8 fr list-push
        v ch xm-frame-add
        xm-tk @ 0 == if "xm-tk" grow-table xm-tk swap ! end
        xm-tk @ xm-tkn @ ChainText.[]
        let q:ChainText in a q.at! n q.len! ch q.chain! end
        xm-tkn xm-tkn @ 1 + !
    end
end

[*] -> [* | p:ptr:rax]
inline :asm xm-tk { lea rax, [rel l2s_vars + 0xfd8] } ;        # the tokens of the expansions told (ChainText),
[*] -> [* | p:ptr:rax]
inline :asm xm-tkn { lea rax, [rel l2s_vars + 0xfe0] } ;       # how many

# The address the pool's byte there was copied from.
[* | addr:ptr] -> [*, addr2:ptr | bool]
word xm-step
    xm-n @ 0
    let a i hit in
        while i 0 > hit 0 == and do
            -1 i+!
            xm-tab @ i CopiedRun.[]
            let t:CopiedRun in
                a t.at@ >= a t.at@ t.len@ + < and if
                    t.from@ a t.at@ - + a! 1 hit!
                end
            end
        end
        a hit
    end
end

# chain, or 0: the chain of the token of an expansion told the text
# there was copied from.
[* | addr:ptr] -> [* | chain:List]
word xm-tk-find
    xm-tkn @
    let a i in
        while i 0 > do
            -1 i+!
            xm-tk @ i ChainText.[]
            let q:ChainText in
                a q.at@ >= a q.at@ q.len@ + < and if q.chain@ ret end
            end
        end
        0
    end
end

# chain, or 0: the expansion chain the text there had before (its
# copies followed back, as addr-place follows them).
[* | addr:ptr] -> [* | chain:List]
word xm-prev-chain
    xm-tk @ 0 == if drop 0 ret end
    16
    let a k in
        while k 0 > do
            -1 k+!
            a in-cimp? if 0 ret end
            a addr-file if 0 ret end
            ao-tab @ if a ao-find else 0 end
            dup if
                let r:Origin in
                    r.kind@ 0 == if r.from@ xm-frame-of ret end
                    r.from@ a r.at@ - + a!
                end
            else
                drop
                a pool >= a pool-free @ < and not if 0 ret end
                a xm-step not if drop 0 ret end
                a!
            end
            a xm-tk-find dup if ret end
            drop
        end
        0
    end
end

# A quotation's backtick there.
[*, list:List, frame:Map | addr:ptr] -> [*]
word xm-tick
    let l fr a in
        tok @ tok-len @
        let ot on in
            tok a ! tok-len 1 !
            bt-value
            let v:TokenValue in
                a 1 any-origin
                over 8 == if nip v.origin! else drop drop end
                v fr a 1 xm-chain
                l 3 v list-push
            end
            tok ot ! tok-len on !
        end
    end
end

# The origin of the text (where its bytes came
# from; nil when that is in no file).
[*, addr:ptr | n:int] -> [*, kind:int | payload:any]
word xm-origin
    let a n in
        a xm-src
        dup addr-file
        let s f:File in
            f 0 == if 7 0 ret end
            # (its length there: an escape's character is at its escape)
            n 0 > if
                a n + 1 - xm-src
                dup u8@ '\\' == if 1 + end
                dup s >= over s n 2 * + < and if s - 1 + n! else drop end
            end
            f.start@ f file-abs-path norm-path s f.start@ - dup n + text-origin
            8 swap
        end
    end
end

# A macro token's expansion chain (a list of frames; 0:
# none).
[* | token:TokenValue] -> [* | chain:List]
word xm-frame-of
    let v in
        xm-chn @ for
            xm-ch @ r@ 1 - TokenFrame.[]
            dup TokenFrame.token@ v == if TokenFrame.frames@ ret end
            drop
        end
        0
    end
end

[*, token:TokenValue | frame:List] -> [*]
word xm-frame-add
    let v fr in
        xm-ch @ 0 == if "xm-ch" grow-table xm-ch swap ! end
        xm-ch @ xm-chn @ TokenFrame.[]
        let t:TokenFrame in v t.token! fr t.frames! end
        xm-chn xm-chn @ 1 + !
    end
end

# The expansion told (macro.expansion,
# --macro-preview, --macro-profile), its text start to end, begun at t0.
[*, e:Entry, ta:ptr, tn:int, s:ptr, en:ptr | t0:any] -> [*]
word macro-event-read
    let e:Entry ta tn s en t0 in
        map-make
        let fr in
            fr "expansion-frame" 0 1 map-sput
            fr "kind" 1 "macro" ct-str map-sput
            fr "name" 1 e.name@ e.name_len@ ct-str map-sput
            fr "call-site" ta tn any-origin map-sput
            fr "definition-origin" e def-origin map-sput
            # (its tokens, read as the parser reads them)
            list-make
            lex-keep
            ltok @ ltok-len @ ltok-line @ ltok-file @
            let l:List st lt ltl ltln ltf in
                cur s ! src-end en ! mfloor mdepth @ !
                l fr xm-tokens
                mprof-to @ if e l.count@ tr-macro-tokens end
                opt-mprev @ if l ta tn e macro-preview end
                st lex-back
                ltok lt ! ltok-len ltl ! ltok-line ltln ! ltok-file ltf !
                map-make
                let pl in
                    pl "macro" 1 e.name@ e.name_len@ ct-str map-sput
                    pl "call-site" ta tn any-origin map-sput
                    pl "depth" 0 0 map-sput
                    pl "attempt" 0 1 map-sput
                    pl "status" 1 "success" ct-str map-sput
                    pl "tokens" 2 l map-sput
                    "macro.expansion" ev-wanted? if "macro.expansion" pl ev-publish-own end
                end
            end
        end
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[*, entry:Entry, trig-addr:ptr, trig-n:int, start:ptr, end:ptr | t0:any] -> [*]
word macro-event
    pl-off @ pl-off 1 ! >r macro-event-read r> pl-off swap !
end

# An expansion begun (told failed when an error
# unwinds it).
[*, entry:Entry, trig-addr:ptr | trig-n:int] -> [*]
word xa-push
    xa-tab @ 0 == if "xa-tab" grow-table xa-tab swap ! end
    xa-tab @ xa-n @ Expanding.[]
    let e a n q:Expanding in e q.entry! a q.at! n q.len! end
    xa-n xa-n @ 1 + !
end

# The expansions an error unwinds told failed,
# innermost first (macro.expansion {status failed, code, phase}).
[*, code-addr:ptr | code-n:int] -> [*]
word xa-fail
    let ca cn in
        while xa-n @ 0 > do
            xa-n xa-n @ 1 - !
            "macro.expansion" ev-wanted? if
                xa-tab @ xa-n @ Expanding.[]
                let q:Expanding in
                    map-make
                    let pl in
                        pl "macro" 1 q.entry@ dup Entry.name@ swap Entry.name_len@ ct-str map-sput
                        pl "call-site" q.at@ q.len@ any-origin map-sput
                        pl "depth" 0 0 map-sput
                        pl "attempt" 0 1 map-sput
                        pl "status" 1 "failed" ct-str map-sput
                        cn if
                            pl "code" 1 ca cn ct-str map-sput
                            dg-cats ca cn tab-find if
                                2 tab-field
                                let pa pn in pl "phase" 1 pa pn ct-str map-sput end
                            else
                                2drop pl "phase" 7 0 map-sput
                            end
                        else
                            pl "code" 7 0 map-sput
                            pl "phase" 7 0 map-sput
                        end
                        "macro.expansion" pl ev-publish-own
                    end
                end
            end
        end
    end
end

# --macro-preview's lines of an expansion.
[*, list:List, trig-addr:ptr, trig-n:int | entry:Entry] -> [*]
word macro-preview
    ct-tb-n @
    let l:List ta tn e:Entry s in
        "[macro-preview] " tb-append e.name@ e.name_len@ tb-append " at " tb-append
        ta tn any-origin
        over 8 == if
            nip
            let o in
                o "path" map-lookup drop nip str-text tb-append ':' tb-byte
                o "start_line" map-lookup drop nip tb-dec ':' tb-byte
                o "start_column" map-lookup drop nip tb-dec
            end
        else
            drop drop tok-line @ tb-dec ':' tb-byte ta col-of tb-dec
        end
        "\n  expand: " tb-append
        ct-tb-n @
        let x in
            l.count@ for
                l.count@ r@ - 
                let i in
                    i if ' ' tb-byte end
                    l.items@ i Value.[] Value.payload@ @ str-text tb-append
                end
            end
            ct-tb-n @ x - 240 > if
                ct-tb-n x 237 + ! "..." tb-append
            end
        end
        '\n' tb-byte
        2 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
end

# The same, ignoring the case of ASCII letters.
[*, a:ptr, n:int, b:ptr | m:int] -> [* | bool]
word s-ieq?
    let a n b m in
        n m != if 0 ret end
        n for
            a r@ 1 - + u8@ dup is? ['A'..'Z'] if 32 + end
            b r@ 1 - + u8@ dup is? ['A'..'Z'] if 32 + end
            != if 0 ret end
        end
        1
    end
end

# --macro-profile's report written to the file.
[*, data:ptr, n:int, path-addr:ptr | path-n:int] -> [*]
word mprof-write
    let d dn pa pn in
        # (its directories made)
        pa pn c-string drop dup oa-mkdirs 0x241 420 syscall.open
        dup 0 < if drop "cannot write the macro profile" l2s-die end
        dup d dn write-all syscall.close drop
        ct-tb-n @
        let s in
            "[info] wrote macro profile to " tb-append pa pn tb-append '\n' tb-byte
            1 ct-tb s + ct-tb-n @ s - write-all
            ct-tb-n s !
        end
    end
end

# --macro-profile's report (the macros by their expansions, their time,
# their name).
[*] -> [*]
word mprof-report
    mprof-to @ 0 == if ret end
    mprof-rows
    # (sorted: calls, then time, down; then the name)
    mprof-n @ for
        mprof-n @ r@ -
        let i in
            i 1 + mprof-n @ < if
                mprof-n @ i - 1 - for
                    mprof-n @ r@ - 
                    let j in
                        mprof-tab @ i MacroRow.[] mprof-tab @ j MacroRow.[]
                        let a:MacroRow b:MacroRow in
                            b.calls@ a.calls@ >
                            b.calls@ a.calls@ == b.time@ a.time@ > and or
                            b.calls@ a.calls@ == b.time@ a.time@ == and
                            b.name@ b.name_len@ a.name@ a.name_len@ strcmp 0 < and or
                            if
                                6 for
                                    a r@ 1 - 8 * + @ b r@ 1 - 8 * + @
                                    a r@ 1 - 8 * + swap ! b r@ 1 - 8 * + swap !
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    ct-tb-n @
    let s in
        mprof-n @ 0 == if
            "[macro-profile] no macro expansions recorded" tb-append
        else
            "[macro-profile] name calls tokens total-ms avg-us max-us" tb-append
            mprof-n @ for
                mprof-tab @ mprof-n @ r@ - MacroRow.[]
                let r:MacroRow in
                    "\n[macro-profile] " tb-append r.name@ r.name_len@ tb-append ' ' tb-byte
                    r.calls@ tb-dec ' ' tb-byte r.tokens@ tb-dec ' ' tb-byte
                    r.time@ 1000 div_round 3 tb-fixed ' ' tb-byte
                    r.time@ r.calls@ 10 * div_round 2 tb-fixed ' ' tb-byte
                    r.longest@ 10 div_round 2 tb-fixed
                end
            end
        end
        '\n' tb-byte
        mprof-to @ mprof-ton @
        let a n in
            a n "stderr" s-ieq? n 0 == or if
                2 ct-tb s + ct-tb-n @ s - write-all
            elif a n "-" s= a n "stdout" s-ieq? or if
                1 ct-tb s + ct-tb-n @ s - write-all
            else
                ct-tb s + ct-tb-n @ s - a n mprof-write
            end
        end
        ct-tb-n s !
    end
end

# Someone takes the event (the stream or a subscription).
[*, addr:ptr | n:int] -> [* | bool]
word ev-wanted?
    let a n in
        ev-quiet? if 0 ret end
        ct-target @ if 0 ret end
        a n evs-takes? if 1 ret end
        a n ev-handled?
    end
end

# As ev-wanted?, in any code (the events of a definition are told while
# compile-time code is compiled too).
[*, addr:ptr | n:int] -> [* | bool]
word ev-taken? 2dup evs-takes? if 2drop 1 else ev-handled? end end

# A subscription takes the event.
[*, addr:ptr | n:int] -> [* | bool]
word ev-handled?
    let a n in
        events-off @ if 0 ret end
        nsubs @ for
            subs nsubs @ r@ - Subscription.[]
            let sb:Subscription in
                sb.owner@ 1 != if sb.pattern@ str-text a n 2swap glob_match? if 1 ret end end
            end
        end
        0
    end
end
