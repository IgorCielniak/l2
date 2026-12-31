# Of l2s.sl, the compiler, which imports this file in its place: errors compile-time code
# handles and raises, source origins.

# ---- Compile-error recovery -------------------------------------------------
#
# An error a handler may repair (an unknown word in compile-time code, or one
# a definition calls) is published as compiler.error (and
# compiler.error.CATEGORY) while someone listens: the handler can register
# definitions (ct-definition-register-source) and resume, and the word is
# looked up again, until the retry limit of the chain of attempts.  A
# definition registered gets a compile-time meaning at once and its code after
# the input, as text ct-parser-inject puts there.

[* | stage:int] -> [*, addr:ptr | n:int]
word rec-stage-name
    dup 3 == if drop "event-dispatch" ret end
    dup 4 == if drop "event-stream" ret end
    1 == if
        "parse"
    else
        "emit"
    end
end

[* | place:TokenPlace] -> [*, addr:ptr, len:int, addr:ptr, line:int | file:File]
word token-place
    let p:TokenPlace in p.at@ p.len@ p.at@ p.line@ p.file@ end
end

# A restore point at the token.
[* | stage:int] -> [* | id:int]
word point-add
    rec-next @ 1 + tok-count @ 1 +
    over over < if
        swap
    end
    drop
    rpoints npoints @ 63 band RecPoint.[]
    let st id p:RecPoint in
        rec-next id !
        id p.id!
        st p.stage!
        tok-count @ p.pos!
        # (at the token the parser dispatched last)
        wtop-use @ if
            # (a struct's words in a definition: the parse of them dispatches
            # their `word`, at the struct's name)
            "word" tok @ tok-line @ file @
        elif st 3 == parse-done @ and pd-tok TokenPlace.file@ 0 != and if
            # (an event handler's after the parse: at the input's last
            # token)
            pd-tok token-place
        elif dsp-len @ 0 == ltok-file @ 0 != and if
            # (at the end of the input: its last token)
            ltok @ ltok-len @ over ltok-line @ ltok-file @
        else
            dsp-file @ if dsp @ dsp-len @ over dsp-line @ dsp-file @ else tok @ tok-len @ over tok-line @ file @ end
        end
        wtop-use 0 !
        let la ln da dl df:File in
            # (a token of an expansion: at the place its text came from)
            df and-if da df.start@ >= da df.end@ < and end not da 0 != and if
                da addr-place
                let f2 p2 in
                    f2 if
                        f2 df! p2 da! f2 p2 file-line-of dl!
                    end
                end
            end
            la ln ct-str p.lexeme!
            dl p.line!
            da
            let q in
                # (text that is in no file has no line before it)
                df and-if da df.start@ >= da df.end@ <= and end if
                    while q df.start@ > and-if q 1 - u8@ '\n' != end do
                        -1 q+!
                    end
                end
                da q - 1 + p.col!
            end
        end
        # (the emission's: at no token)
        st 2 == if
            "" ct-str p.lexeme! 0 p.line! 1 p.col!
        end
        npoints npoints @ 1 + !
        id
    end
end

# (0: none).
[* | id:int] -> [* | point:RecPoint]
word point-find
    let id in
        npoints @ 64 > if 64 else npoints @ end
        for
            rpoints npoints @ r@ - 63 band RecPoint.[]
            dup RecPoint.id@ id == if
                ret
            end
            drop
        end
        0
    end
end

[* | point:RecPoint] -> [* | map:CtMap]
word point-value
    map-make
    let p:RecPoint m in
        m "id" 0 p.id@ map-sput
        m "stage" 1 p.stage@ rec-stage-name ct-str map-sput
        m "pos" 0 p.pos@ map-sput
        m "lexeme" 1 p.lexeme@ map-sput
        m "line" 0 p.line@ map-sput
        m "column" 0 p.col@ 1 - map-sput
        m
    end
end

# The chain's attempt and limit.
[*] -> [* | map:CtMap]
word rec-progress
    map-make
    dup "attempt" 0 rec-attempt @ map-sput
    dup "limit" 0 rec-chain-limit @ map-sput
end

[*] -> [* | p:ptr:rax]
inline :asm pl-f { lea rax, [rel l2s_vars + 0xc68] } ;         # the place of the error reported last:
[*] -> [* | p:ptr:rax]
inline :asm pl-pa { lea rax, [rel l2s_vars + 0xc70] } ;        # its file, the path given instead
[*] -> [* | p:ptr:rax]
inline :asm pl-pn { lea rax, [rel l2s_vars + 0xc78] } ;        # (0: none), its line, column and
[*] -> [* | p:ptr:rax]
inline :asm pl-line { lea rax, [rel l2s_vars + 0xc80] } ;      # length
[*] -> [* | p:ptr:rax]
inline :asm pl-col { lea rax, [rel l2s_vars + 0xc88] } ;
[*] -> [* | p:ptr:rax]
inline :asm pl-len { lea rax, [rel l2s_vars + 0xc90] } ;
[*] -> [* | p:ptr:rax]
inline :asm pl-at { lea rax, [rel l2s_vars + 0xf58] } ;        # the place given by compile-time code

# The decimal digits' value.
[*, addr:ptr | n:int] -> [* | value:int]
word dec-of
    0
    let a n v in
        n for
            v 10 * a n r@ - + u8@ '0' - + v!
        end
        v
    end
end

# Its related places: the compile-time code that raised it
# (the note told).
[* | diagnostic:CtMap] -> [*]
word raised-related
    dg-xn @ 32 > and-if dg-xa @ 32 "raised by compile-time code at: " s= end not if drop ret end
    dg-xa @ 32 + dg-xn @ 32 -
    let d a n in
        # (PATH:LINE:COLUMN)
        n 0
        let i c2 in
            while i 0 > and-if a i + 1 - u8@ ':' != end do -1 i+! end
            i c2!
            -1 i+!
            while i 0 > and-if a i + 1 - u8@ ':' != end do -1 i+! end
            i 0 == if ret end
            a i + c2 i - 1 - dec-of
            a c2 + n c2 - dec-of
            let ln col in
                map-make map-make
                let o r in
                    o "path" 1 a i 1 - ct-str map-sput
                    o "start" 0 0 map-sput
                    o "end" 0 0 map-sput
                    o "start_line" 0 ln map-sput
                    o "start_column" 0 col map-sput
                    o "end_line" 0 ln map-sput
                    o "end_column" 0 col map-sput
                    r "kind" 1 "raised-by" ct-str map-sput
                    r "message" 1 "raised by compile-time code at" ct-str map-sput
                    r "origin" 8 o map-sput
                    d "related" map-lookup drop nip 8 r list-push
                end
            end
        end
    end
end

# Its primary origin, the place of the error reported
# last (spanning its token when it is longer than a character, or always, and
# then with the offsets of its code points).
[*, diagnostic:CtMap | always:int] -> [*]
word diag-primary
    let d always in
        pl-line @ 0 <= pl-f @ 0 == pl-pn @ 0 == and or if ret end
        map-make
        pl-col @ 0 > if pl-col @ else 1 end
        let o col in
            pl-len @ 1 > always pl-len @ 0 > and or pe-a @ 0 != or
            let spans in
                o "path" 1
                pl-pn @ if pl-pa @ pl-pn @ ct-str else pl-f @ file-abs-path norm-path end map-sput
                o "start_line" 0 pl-line @ map-sput
                o "end_line" 0 pl-line @ map-sput
                o "start_column" 0 col map-sput
                o "end_column" 0 col spans if pl-len @ + end map-sput
                0
                let start in
                    spans pl-f @ 0 != and if
                        pl-f @ File.start@ 1 0
                        let q l off in
                            while l pl-line @ < and-if q pl-f @ File.end@ < end do
                                q u8@ 0xc0 band 0x80 != if 1 off+! end
                                q u8@ '\n' == if 1 l+! end
                                1 q+!
                            end
                            off col + 1 - start!
                        end
                    end
                    o "start" 0 start map-sput
                    o "end" 0 start spans pl-f @ 0 != and if pl-len @ + end map-sput
                    # (one that spans to a place of its own: its end there)
                    pe-a @ pl-f @ 0 != and if
                        pl-f @ File.start@ 1 1 0
                        let q l c off in
                            while q pe-a @ < do
                                q u8@ 0xc0 band 0x80 != if 1 off+! 1 c+! end
                                q u8@ '\n' == if 1 l+! 1 c! end
                                1 q+!
                            end
                            o "end" 0 off map-sput
                            o "end_line" 0 l map-sput
                            o "end_column" 0 c map-sput
                        end
                    end
                end
            end
            d "primary" 8 o map-sput
        end
    end
end

# A diagnostic (msg: a string).
[*, msg:StrRec, stage:int, ca:ptr, cn:int, ka:ptr | kn:int] -> [* | map:CtMap]
word diag-make
    map-make
    let m st ca cn ka kn d in
        d "diagnostic" 0 1 map-sput
        d "severity" 1 "error" ct-str map-sput
        d "code" 1 ca cn ct-str map-sput
        d "category" 1 ka kn ct-str map-sput
        # (the table of messages names a handler's failure's phase)
        d "phase" 1
        ca cn "event-handler-failed" s= if
            "event-dispatch"
        else
            dg-cats ca cn tab-find if 2 tab-field else 2drop "unclassified" end
        end
        ct-str map-sput
        d "message" 1 m map-sput
        d "primary" 7 0 map-sput
        d "related" 2 list-make map-sput
        d
    end
end

[*] -> [* | p:ptr:rax]
inline :asm pend-da { lea rax, [rel l2s_vars + 0x9f0] } ;      # the name an unknown word's report suggests
[*] -> [* | p:ptr:rax]
inline :asm pend-dn { lea rax, [rel l2s_vars + 0x9f8] } ;      # one for (text, length; 0: none)

# The error being dispatched, as it is printed if a handler
# fails (pend-buf).  The notes and helps given stay for its own report.
[*, msg:StrRec, ca:ptr | cn:int] -> [*]
word pend-make
    dg-n @ dg-errs @ rec-term @ dg-col @ dg-len @ dg-line @ dg-emit @
    nt-pre @ nt-n @ dup ct-alloc hp-n @ dup ct-alloc
    pend-on 1 !
    let m ca cn sn se st c1 c2 c3 em ntp ntn ntb hpn hpb in
        nt-buf ntb ntn copy-bytes hp-buf hpb hpn copy-bytes
        ct-tb-n @
        let s in
            "[" tb-append ca cn tb-append "] " tb-append m str-text tb-append
            pend-dn @ if
                pend-da @ pend-dn @ did-you-mean
                pend-dn 0 !
            end
            s tb-take str-text 0 0
            rec-f @ if rec-f @ rec-ln @ else file @ tok-line @ end dg-error 2drop
        end
        dg-buf sn + pend-buf dg-n @ sn - copy-bytes
        pend-n dg-n @ sn - !
        dg-n sn ! dg-errs se ! rec-term st !
        dg-col c1 ! dg-len c2 ! dg-line c3 ! dg-emit em !
        ntb nt-buf ntn copy-bytes nt-n ntn ! hpb hp-buf hpn copy-bytes hp-n hpn ! nt-pre ntp !
        pend-on 0 !
    end
end

# compiler.error.CATEGORY and compiler.error.
[*, payload:CtMap | category:StrRec] -> [*]
word rec-publish
    ct-cfloor @ ct-op-loc @
    let pl ka fl ol in
        # (handlers run once the error has unwound: their compile-time stack
        # is their own)
        ct-cfloor cs-n @ ! ct-op-loc 0 !
        # (and their errors at their own places)
        dg-col @ dg-len @ dg-line @ dg-emit @
        let c1 c2 c3 em in
            dg-col 0 ! dg-emit 0 !
            pl ka rec-publish-all
            dg-col c1 ! dg-len c2 ! dg-line c3 ! dg-emit em !
        end
        ct-cfloor fl ! ct-op-loc ol !
        pend-n 0 !
    end
end

[*, pl:CtMap | ka:StrRec] -> [*]
word rec-publish-all
    let pl ka in
        ct-tb-n @
        let s in
            "compiler.error." tb-append ka str-text tb-append
            s tb-take str-text pl ev-publish
        end
        "compiler.error" pl ev-publish
    end
end

# An error no handler may resume, dispatched to
# them (one failing reports it, then its own error).
[*, msg:StrRec, stage:int, ca:ptr, cn:int, ka:ptr | kn:int] -> [*]
word rec-terminal
    let m st ca cn ka kn in
        ev-quiet? if
            ret
        end
        m st ca cn ka kn diag-make
        ka kn ct-str
        let d kat in
            m ca cn pend-make pend-term 1 !
            d 1 diag-primary
            map-make
            let pl in
                pl "diagnostic" 8 d map-sput
                pl "recoverable" 0 0 map-sput
                rec-done 1 !
                pl kat rec-publish
                rec-done 0 !
            end
        end
    end
end

# The error dispatched to handlers, and one
# of them resumed (the caller tries again).
[*, msg:StrRec, stage:int, ca:ptr, cn:int, ka:ptr | kn:int] -> [* | bool]
word recover
    rec-done 1 !
    # (the words compile-time code runs end before an error is dispatched,
    # and the expansions it is in fail)
    ct-exec-unwind
    3 pick 3 pick xa-fail
    recover-dispatch
    dup if
        rec-done 0 !
    end
end

[*, m:StrRec, st:int, ca:ptr, cn:int, ka:ptr | kn:int] -> [* | any]
word recover-dispatch
    let m st ca cn ka kn in
        ev-quiet? if
            0 ret
        end
        # (an event handler's: at the dispatch)
        ev-sb @ if 3 st! end
        m st ca cn ka kn diag-make
        ka kn ct-str
        let d kat in
            rec-chain @ st == rec-active @ 0 == and if
                rec-attempt @ rec-chain-limit @ >= if
                    # (the retry limit reached: published as terminal)
                    rec-term rec-chain-limit @ !
                    rec-chain 0 !
                    m ca cn pend-make pend-term 1 !
                    # (an emission error's at the op emitted)
                    d ka kn "emission_error" s= not diag-primary
                    map-make
                    let pl in
                        pl "diagnostic" 8 d map-sput
                        pl "recoverable" 0 0 map-sput
                        pl "terminal" 0 1 map-sput
                        pl kat rec-publish
                    end
                    rec-started @ if "error" d rec-attempt @ rec-chain-limit @ rec-end-publish end
                    0 ret
                end
            else
                rec-chain st ! rec-attempt 0 ! rec-chain-limit rec-limit @ !
                rec-started 0 !
            end
            rec-attempt rec-attempt @ 1 + !
            rec-diag d !
            st point-add
            rec-active @ rec-resume @ rec-point @ map-make
            let id sva svr svp pl in
                pl "diagnostic" 8 d map-sput
                pl "recoverable" 0 1 map-sput
                pl "recovery" 8 rec-progress map-sput
                pl "restore-point-id" 0 id map-sput
                pl "restore-point" 8 id point-find point-value map-sput
                ev-sb @ if pl "event-handler" 8 ev-context map-sput end
                rec-active st ! rec-resume 0 ! rec-point id !
                # (before the report is made: it takes the note)
                d raised-related
                m ca cn pend-make pend-term 0 !
                # (a parser's error: at its token, of one character too) (a
                # compile-time error not at an op of compile-time code: at the
                # last token read) (a definition error of compile-time code:
                # at its op, no offsets)
                d pl-at @ ca cn dg-recoverable?
                pl-op @ ca cn dg-def-error? and not and or
                ca cn dg-ct-exec? pl-op @ not and dg-col @ 0 == and or diag-primary
                pl-at 0 !
                pl kat rec-publish
                rec-resume @
                rec-active sva ! rec-resume svr ! rec-point svp !
                dup not if
                    rec-started @ if "error" d rec-attempt @ rec-chain-limit @ rec-end-publish end
                    rec-chain 0 !
                else
                    rec-started @ not if
                        map-make
                        let sp in
                            sp "diagnostic" 8 d map-sput
                            sp "recovery" 8 rec-progress map-sput
                            "compile.recovery.start" sp ev-publish
                        end
                        rec-started 1 !
                    end
                    rec-retrying 0 !
                end
            end
        end
    end
end

# An integer restore-point id popped.
[*, word-addr:ptr | word-n:int] -> [* | id:int]
word cpop-point-id
    let wa wn in
        cpop
        let k v in
            k 0 != if
                ct-tb-n @
                let s in
                    wa wn tb-append " expects an integer restore-point id, got " tb-append
                    k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            v
        end
    end
end

[*] -> [*]
word b-rec-list
    list-make
    # (there is a point at each token the parser reads, and one at each error:
    # of the last 512, oldest first; the tokens' points made from the token
    # log, an error's kept, both numbered as the tokens are)
    tok-count @ 512 min tok-count @ swap -
    npoints @ 64 > if 64 else npoints @ end npoints @ over -
    let l:CtList from n k in
        from
        let q in
            while q tok-count @ < do
                # (the errors' points before the token's)
                while k npoints @ < and-if rpoints k 63 band RecPoint.[] RecPoint.id@ q 1 + <= end do
                    rpoints k 63 band RecPoint.[] RecPoint.id@ q 1 + < if
                        l 8 rpoints k 63 band RecPoint.[] point-value list-push
                    end
                    1 k+!
                end
                k npoints @ < and-if rpoints k 63 band RecPoint.[] RecPoint.id@ q 1 + == end if
                    l 8 rpoints k 63 band RecPoint.[] point-value list-push
                    1 k+!
                else
                    l 8 q point-of-token list-push
                end
                1 q+!
            end
        end
        while k npoints @ < do
            l 8 rpoints k 63 band RecPoint.[] point-value list-push
            1 k+!
        end
        # (the last 512)
        l.count@ 512 > if
            l.items@ dup l.count@ 512 - Value.[] swap 512 Value.size * copy-bytes
            512 l.count!
        end
        2 l cpush
    end
end

# The parse point of the token read at the position (from the token log).
[* | pos:int] -> [* | map:CtMap]
word point-of-token
    dup log-read dup not if drop dup log-at end map-make
    let q e:ReadToken m in
        m "id" 0 q 1 + map-sput
        m "stage" 1 "parse" ct-str map-sput
        m "pos" 0 q map-sput
        m "lexeme" 1 e.at@ e.len_line@ 0xffffffff band ct-str map-sput
        m "line" 0 e.len_line@ 32 shr map-sput
        e.at@ e.file@ 0xffffffffffff band 0
        let a f:File c in
            f and-if a f.start@ >= a f.end@ < and end if
                a
                let r in
                    while r f.start@ > and-if r 1 - u8@ '\n' != end do
                        -1 r+!
                    end
                    a r - c!
                end
            end
            m "column" 0 c map-sput
        end
        m
    end
end

[*] -> [*]
word b-rec-get
    "ct-recovery-get-restore-point" cpop-point-id
    dup point-find
    let id p in
        # (a token's, as the list gives it)
        p 0 == id tok-count @ <= and id tok-count @ 512 - > and if
            8 id 1 - point-of-token cpush ret
        end
        p 0 == if
            ct-tb-n @
            let s in
                "[recovery-restore-point-invalid] unknown restore point " tb-append id tb-dec
                s tb-take str-text fail-tok
            end
        end
        8 p point-value cpush
    end
end

[*] -> [*]
word b-rec-jump
    "ct-recovery-jump" cpop-point-id
    dup point-find
    let id p:RecPoint in
        rec-active @ 0 == if
            "[recovery-operation-unavailable] ct-recovery-jump is only available while a recoverable error is being dispatched" fail-tok
        end
        p 0 == or-if p.stage@ rec-active @ != end if
            ct-tb-n @
            let s in
                "[recovery-restore-point-invalid] restore point " tb-append id tb-dec
                " is not valid for this error" tb-append
                s tb-take str-text fail-tok
            end
        end
        rec-point id !
    end
end

[*] -> [*]
word b-rec-resume
    rec-active @ 0 == if
        "[recovery-operation-unavailable] ct-recovery-resume is only available while a recoverable error is being dispatched" fail-tok
    end
    rec-resume 1 !
    1 cpush-int
end

[*] -> [*]
word b-rec-get-limit rec-limit @ cpush-int end

[*] -> [*]
word b-rec-set-limit
    cpop
    let k v in
        k 0 != or-if v 1 < end if
            k v "[ct-argument-invalid] ct-recovery-set-retry-limit expects a positive integer" 1 type-fail
        end
        rec-limit @ cpush-int
        rec-limit v !
    end
end

# diagnostic-FIELD: the field of a diagnostic (nil: none).
[*, addr:ptr | n:int] -> [*]
word b-diag-field
    let a n in
        cpop
        let k m in
            # (a map marked as a diagnostic)
            k 8 != or-if m "diagnostic" map-lookup nip nip not end if
                ct-tb-n @
                let s in
                    "[ct-argument-type] " tb-append tb-top-frame " expects a Diagnostic, got " tb-append
                    k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            # (the related records a copy: the diagnostic stays)
            m a n map-lookup drop a n "related" s= if deep-copy end cpush
        end
    end
end

# The errors of a source given to ct-definition-register-source
# its parse finds at once (blocks closed wrong, a definition in a definition),
# at their place in it.
[*, addr:ptr | n:int] -> [*]
word rs-check-read
    tok-count @ lex-state
    let ta tn tc cu e l d mf t n tl in
        cur ta ! src-end ta tn + ! lineno 1 ! mfloor mdepth @ !
        # (the blocks open: 1 a definition, 2 while before do, 3 begin, 4
        # another block)
        ct-tb-n @ 0 0 0 0 0 0 0 -1 0
        let sb k da dn wl wc wd:BlockWord bad el mda in
            # (a body given to ct-definition-set-body: inside its definition)
            rs-sb @ if
                1 tb-byte 1 k! rs-sb @ Entry.name@ da! rs-sb @ Entry.name_len@ dn!
            end
            begin
                token
                tok-len @ 0 == if
                    break
                end
                k 0 == and-if ef-passed? end if continue end
                0 0
                let ma mn in
                    k 0 == if
                        # (outside a definition: only definitions and what
                        # marks them)
                        "word" tok= ":asm" tok= or if 0 mda! end
                        "word" tok= if
                            token 1 tb-byte 1 k! tok @ da! tok-len @ dn!
                        else
                            ":asm" tok= if
                                # (its body is text, not tokens: skipped as
                                # the reader skips it)
                                begin
                                    token
                                    tok-len @ 0 == "{" tok= or "}" tok= or if break end
                                again
                                "{" tok= if 0 raw-skip token end
                                token ";" tok= not if 1 bad! end
                            else
                                "priority" tok= if
                                    token
                                else
                                    # (a modifier compile-time code defined: what
                                    # follows it its arguments, up to a definition)
                                    md-n @ if tok @ tok-len @ md-find 0 != if 1 mda! end end
                                    mw-tok? mda or not if 1 bad! end
                                end
                            end
                        end
                    else
                        tok-role let role in
                            role ROLE_CHAIN == if k el!
                            elif role ROLE_CHAINIF == k el == and if -1 el!
                            elif role ROLE_OPENS == role ROLE_CHAINIF == or if
                                # (a block opener compile-time code registered too)
                                bw-tok dup if BlockWord.then@ end let then in
                                    then 0 == if 4 elif then str-text role-of ROLE_CLOSES == if 3 else 2 end tb-byte
                                end
                                1 k+!
                                ct-tb ct-tb-n @ + 1 - u8@ 2 == if
                                    tok-line @ wl! tok @ col-of wc! bw-tok dup if wd! else drop end
                                    rs-sb @ if tok @ addr-place let f p in f if f p file-line-of wl! p col-of wc! end end end
                                end
                            elif role ROLE_GOES_ON == and-if ct-tb ct-tb-n @ + 1 - u8@ 2 == tok @ tok-len @ bw-awaited? and end if
                                ct-tb ct-tb-n @ + 1 - 4 u8!
                            elif role ROLE_CLOSES == "end" tok= not and if
                                0 sb
                                let f i in
                                    while i ct-tb-n @ < do
                                        ct-tb i + u8@ 3 == if 1 f! end
                                        1 i+!
                                    end
                                    f if
                                        ct-tb ct-tb-n @ + 1 - u8@ 3 == if
                                            ct-tb-n ct-tb-n @ 1 - ! -1 k+!
                                        end
                                    else
                                        ct-tb-n @ let m in
                                            "[parser-control-underflow] '" tb-append tok @ tok-len @ tb-append "' without a matching '" tb-append
                                            tok @ tok-len @ bw-of-closer tb-append "'" tb-append
                                            m tb-take str-text mn! ma!
                                        end
                                    end
                                end
                            end
                        end
                        "macro" tok= if
                            "[macro-signature-invalid] macro definitions must be top-level forms"
                            mn! ma!
                        end
                        ":asm" tok= if
                            "[parser-asm-invalid] asm definitions must be top-level forms"
                            mn! ma!
                        end
                        "end" tok= if
                            ct-tb ct-tb-n @ + 1 - u8@ 2 == if
                                wd BlockWord.name@ str-text "while" s= if
                                    "[parser-control-mismatch] 'while' loop has no 'do': write 'while <condition> do <body> end'"
                                else
                                    ct-tb-n @ let m in
                                        "[parser-control-mismatch] '" tb-append wd BlockWord.name@ str-text tb-append "' has no '" tb-append
                                        wd BlockWord.then@ str-text tb-append "'" tb-append m tb-take str-text
                                    end
                                end
                                mn! ma!
                            else
                                ct-tb-n ct-tb-n @ 1 - ! -1 k+!
                            end
                        end
                    end
                    mn if
                        ct-tb-n sb !
                        cu e l d mf t n tl
                        tok @ col-of tok-len @ tok-line @
                        let c2 e2 l2 d2 mf2 t2 n2 tl2 cc cl cln in
                            # (the notes of its parse: the definition, the
                            # block open)
                            ct-tb-n @
                            let s in
                                "while parsing definition '" tb-append da dn tb-append "'" tb-append
                                s tb-take str-text note+
                                ma mn "'while' loop" has-text? if
                                    ct-tb-n @
                                    let s2 in
                                        "inside 'while_open' block opened at " tb-append wl tb-dec ":" tb-append wc tb-dec
                                        s2 tb-take str-text note+
                                    end
                                end
                            end
                            c2 e2 l2 d2 mf2 t2 n2 tl2 lex-leave
                            tok-count tc !
                            rs-sb @ if
                                # (at the body's first token, with the
                                # compile-time stack)
                                ta
                                let q in
                                    while q ta tn + < and-if q u8@ 33 < end do 1 q+! end
                                    q addr-place
                                    let f p in
                                        rs-sb 0 !
                                        f if
                                            dg-col p col-of ! dg-len 1 ! dg-line f p file-line-of !
                                            # (the stack after the parse's
                                            # notes)
                                            stack-note dg-nostack 1 !
                                            ma mn 0 0 f dg-line @ fail-at
                                        end
                                    end
                                end
                            end
                            "<ct-definition-register-source>" dg-pn swap ! dg-pa swap !
                            dg-col cc ! dg-len cl ! dg-line cln !
                            dg-noctx 1 ! dg-nostack 1 !
                            ma mn fail
                        end
                    end
                end
            again
            ct-tb-n sb !
            bad rs-sb @ 0 == and
        end
        cu e l d mf t n tl lex-leave
        tok-count tc !
        if
            "[definition-source-invalid] ct-definition-register-source source must contain only word or :asm definitions"
            fail-tok
        end
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[*, addr:ptr | n:int] -> [*]
word rs-check
    pl-off @ pl-off 1 ! >r rs-check-read r> pl-off swap !
end

# A registered word made compile-time code: immediate (1) or compile-only (4).
[*, entry:Entry | bit:int] -> [*]
word rs-ct-flag
    over 6 Entry.kind!
    swap Entry.flags.addr dup @ rot bor !
end

# ct-definition-register-source: the text's words defined (seen at once by
# compile-time code), their code compiled after the input; their handles
[*] -> [*]
word b-register-source-read
    flush-direct
    "source" cpop-def-text ct-str str-text
    over over rs-region-add
    over over rs-check
    tok-count @ lex-state list-make
    let ta tn tc cu e l d mf t n tl hs in
        cur ta ! src-end ta tn + ! lineno 1 ! mfloor mdepth @ !
        begin
            token
            tok-len @ 0 == if
                break
            end
            ef-passed? if continue end
            "word" tok= ":asm" tok= or if
                ":asm" tok= tok @ 0
                let asm kw ent in
                    token
                    tok-len @ 0 == if
                        break
                    end
                    control-word? not if
                        add-word dup ct-record dup quiet-def dup publish
                        dup rg-note
                        dup ent!
                        hs 11 rot list-push
                    end
                    asm if
                        # (an :asm body: its text is not tokens of the
                        # source's)
                        begin
                            token
                            tok-len @ 0 == "}" tok= or if break end
                        again
                        token
                    else
                        # (to the end that closes it)
                        1 -1
                        let dp el in
                            begin
                                token
                                tok-len @ 0 == if break end
                                dp el blk-step el! dp!
                                dp 0 == if break end
                            again
                        end
                    end
                    # (its text, for ct-definition-source)
                    ent tok-len @ 0 != and if
                        ent kw tok @ tok-len @ + ds-note
                    end
                    # (immediate and compile-only after it: so at once, for
                    # the input read before its code is compiled)
                    ent if
                        begin
                            peek-token
                            2dup "immediate" s= if 2drop token ent 1 rs-ct-flag
                            elif 2dup "compile-only" s= if 2drop token ent 4 rs-ct-flag
                            else 2drop break end
                        again
                    end
                end
            end
        again
        cu e l d mf t n tl lex-leave
        tok-count tc !
        ta tail tail-n @ + tn copy-bytes
        tail tail-n @ + tn rs-region-add
        tail tail-n @ + tn + '\n' u8!
        tail-n tail-n @ tn + 1 + !
        2 hs cpush
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[*] -> [*]
word b-register-source
    pl-off @ pl-off 1 ! >r b-register-source-read r> pl-off swap !
end

# An unknown word in compile-time code, dispatched (see recover)
# and looked up again when a handler resumes.
[* | name:StrRec] -> [*]
word ct-unknown
    let nm in
        ct-tb-n @
        let s in
            "unknown word '" tb-append nm str-text tb-append "' during compile-time execution" tb-append
            s tb-take
        end
        1 "ct-word-unavailable" "ct_execution_error" recover if
            ct-exec-rebegin
            nm str-text find-name 0 != if
                # (the chain succeeds when the form it is in is read)
                rec-started @ if
                    rec-endp 1 ! rec-end-att rec-attempt @ ! rec-end-lim rec-chain-limit @ !
                end
                rec-chain 0 !
            end
            nm ct-late ret
        end
        ct-tb-n @
        let s in
            "[ct-word-unavailable] unknown word '" tb-append nm str-text tb-append "' during compile-time execution" tb-append
            nm str-text sw-help
            nm str-text 0 0 hab-help not if nm str-text std-hint drop end
            s tb-take str-text fail
        end
    end
end

# A word a definition calls that is not defined, dispatched (see
# recover) and looked up again (the definitions registered compiled) when a
# handler resumes.
[* | ref:ptr] -> [*]
word ref-unknown
    let e:LateName in
        begin
            # (at the call: the place of the handlers' errors)
            file e.file@ ! tok-line e.line@ !
            tok e.name@ ! tok-len e.name_len@ !
            ct-tb-n @
            let s in
                "unknown word '" tb-append e.name@ e.name_len@ tb-append "'" tb-append
                s tb-take
            end
            # (its report, made for the handlers too, at the call)
            dg-emit e.by@ !
            dg-col e.col@ ! dg-len 1 ! dg-line e.line@ !
            pend-da e.name@ ! pend-dn e.name_len@ !
            2 "emission-unknown-word" "emission_error" recover pend-dn 0 ! not if
                dg-emit e.by@ !
                dg-col e.col@ ! dg-len 1 ! dg-line e.line@ !
                ct-tb-n @
                let s in
                    "[emission-unknown-word] unknown word '" tb-append e.name@ e.name_len@ tb-append "'" tb-append
                    e.name@ e.name_len@ sw-help
                    e.name@ e.name_len@ e.line@ e.col@ hab-help not if e.name@ e.name_len@ did-you-mean end
                    s tb-take str-text 0 0 e.file@ e.line@ fail-at
                end
            end
            compile-tail
            e.name@ e.name_len@ find-name 0 != if
                # (the emission begins again: its events)
                emission-events
                rec-started @ if "success" 0 rec-attempt @ rec-chain-limit @ rec-end-publish end
                rec-chain 0 ! file 0 ! ret
            end
            # (still unknown: the emission begins again, to it)
            emission-events
        again
    end
end

# ---- Diagnostics raised by compile-time code --------------------------------

# The name of a value's kind, as messages give it.
[* | k:int] -> [*, addr:ptr | n:int]
word kind-text
    match
        [0] => "integer" [1] => "string" [2] => "list" [3] => "token" [4] => "syntax"
        [7] => "nil" [8] => "map"
        [_] => "handle"
    end
end

# A string popped, with the compile-time machine's own message otherwise
# (ct-parser-error's and ct-parser-error-at's).
[*] -> [* | str:StrRec]
word cpop-vm-string
    cpop
    over 1 != if
        "[ct-argument-type] expected string on compile-time stack" fail-tok
    end
    nip
end

# A string popped (else an error naming the word).
[*, word-addr:ptr | word-n:int] -> [* | msg:any]
word cpop-string-for
    let wa wn in
        cpop
        let k v in
            k 1 != if
                ct-tb-n @
                let s in
                    wa wn tb-append " expects a string, got " tb-append k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            v
        end
    end
end

# Printed on stderr as
# "SEV[CODE]: MSG" and recorded (ct-diagnostic-list).
[*, sev-addr:ptr, sev-n:int, code-addr:ptr, code-n:int | msg:StrRec] -> [*]
word diag-record
    let sa sn ca cn m in
        # (at the compile-time op running, in the diagnostics told at the end;
        # a warning counted)
        ct-op-loc @ if
            ct-locs ct-op-loc @ CtPlace.[]
            let l:CtPlace in
                l.file@ file-abs-path str-text
                let pa pn in
                    sa sn ca cn m str-text pa pn l.line@ l.col@ 1 dg-render
                end
            end
        else
            sa sn ca cn m str-text 0 0 0 0 0 dg-render
        end
        sa sn "warning" s= if dg-warns dg-warns @ 1 + ! end
        diag-list @ 0 == if
            diag-list list-make !
        end
        map-make
        let d in
            d "severity" 1 sa sn ct-str map-sput
            d "code" 1 ca cn ct-str map-sput
            d "category" 7 0 map-sput
            d "phase" 1 "ct-diagnostic" ct-str map-sput
            d "message" 1 m map-sput
            d "primary" 7 0 map-sput
            d "related" 2 list-make map-sput
            diag-list @ 8 d list-push
        end
        # (compile.diagnostic {diagnostic}, a warning's or a note's: at the
        # op's place, its column alone)
        "compile.diagnostic" ev-wanted? if
            map-make map-make
            let pl d in
                d "diagnostic" 0 1 map-sput
                d "severity" 1 sa sn ct-str map-sput
                d "code" 1 ca cn ct-str map-sput
                d "category" 7 0 map-sput
                d "phase" 1 "ct-diagnostic" ct-str map-sput
                d "message" 1 m map-sput
                ct-op-loc @ if
                    ct-locs ct-op-loc @ CtPlace.[] map-make
                    let l:CtPlace o in
                        o "path" 1 l.file@ file-abs-path norm-path map-sput
                        o "start" 0 0 map-sput
                        o "end" 0 0 map-sput
                        o "start_line" 0 l.line@ map-sput
                        o "start_column" 0 l.col@ map-sput
                        o "end_line" 0 l.line@ map-sput
                        o "end_column" 0 l.col@ map-sput
                        d "primary" 8 o map-sput
                    end
                else
                    d "primary" 7 0 map-sput
                end
                d "related" 2 list-make map-sput
                pl "diagnostic" 8 d map-sput
                "compile.diagnostic" pl ev-publish
            end
        end
    end
end

[*] -> [*]
word b-diag-list
    diag-list @ 0 == if
        diag-list list-make !
    end
    2 diag-list @ deep-copy cpush
end

# Where its origin is (file 0: in no file of the program).
[* | diagnostic:CtMap] -> [*, file:File|0, line:any, column:any | length:any]
word diag-place
    "primary" map-lookup drop swap 8 == if
        dup "path" map-lookup drop
        let m k p in
            k 1 == if p lint-file else 0 end m "start_line" pm-get 0 > and if
                m 1 p origin-place ret
            end
        end
    else drop end
    0 0 0 0
end

# A Diagnostic of that severity popped, when the top is one: reported at its
# origin with its code, and recorded.
[*, severity:ptr, severity-n:int, word-addr:ptr | word-n:int] -> [* | told:bool]
word diag-told?
    cpop
    let sa sn wa wn k d in
        k 8 == and-if d "diagnostic" map-has-key? end not if k d cpush 0 ret end
        d "severity" map-str-field str-text sa sn s= not if
            ct-tb-n @
            let s in
                "[ct-argument-invalid] " tb-append wa wn tb-append " got a Diagnostic that is no " tb-append
                sa sn tb-append s tb-take str-text fail-tok
            end
        end
        ct-reread @ if 1 ret end
        # (a warning's category is its group: -W no-GROUP; -W no-CODE too)
        sa sn "warning" s= if
            d "code" map-str-field str-text
            d "category" map-lookup drop swap 1 == if str-text else drop "" end
            warn-off? if 1 ret end
            d diag-place 2drop drop quiet-file? if 1 ret end
        end
        sa sn d "code" map-str-field str-text d "message" map-str-field str-text
        d diag-place let f l c n in
            f if f file-abs-path str-text else 0 0 end l c n dg-render
        end
        sa sn "warning" s= if dg-warns 1 +! end
        diag-list @ 0 == if diag-list list-make ! end
        diag-list @ 8 d list-push
        "compile.diagnostic" ev-wanted? if
            map-make let pl in pl "diagnostic" 8 d map-sput "compile.diagnostic" pl ev-publish end
        end
        1
    end
end

[*] -> [*]
word b-diag-warning
    "warning" "ct-diagnostic-warning" diag-told? if ret end
    "ct-diagnostic-warning" cpop-string-for
    # (a body read again: given when it was read, as what it prints)
    ct-reread @ if drop ret end
    let m in
        "warning" "ct-warning-raised" m diag-record
    end
end

# ct-parser-local-kind [* | name:any] -> [* | kind:any]: what the name is in the
# code being compiled: "let", "let-str", "for" or nil (no local).
[*] -> [*]
word b-local-kind
    "ct-parser-local-kind" cpop-string-for str-text
    tok @ tok-len @
    let a n t tn in
        tok a ! tok-len n !
        ct-target @ if ct-local-kind else rt-local-kind end
        tok t ! tok-len tn !
    end
    match
        [2] => "let" ct-str 1 swap cpush
        [3] => "let-str" ct-str 1 swap cpush
        [4] => "for" ct-str 1 swap cpush
        [_] => 7 0 cpush
    end
end

# ct-parser-warning [* | message:any] -> [*]: a warning (ct-warning-raised) at
# the parser's input, as ct-parser-error's place.
[*] -> [*]
word b-parser-warning
    "ct-parser-warning" cpop-string-for
    ct-reread @ dsp-file @ quiet-file? or if drop ret end
    let m in
        dsp-file @ file-abs-path str-text
        let pa pn in
            "warning" "ct-warning-raised" m str-text pa pn dsp-line @ dsp @ col-of dsp @ dsp-len @ cp-count dg-render
        end
        dg-warns dg-warns @ 1 + !
    end
end

[*] -> [*]
word b-diag-note
    "note" "ct-diagnostic-note" diag-told? if ret end
    "ct-diagnostic-note" cpop-string-for
    # (a body read again: given when it was read, as what it prints)
    ct-reread @ if drop ret end
    let m in
        "note" "ct-note-raised" m diag-record
    end
end

# The length of the word at that place of the file
# (up to white space; at least 1).
[*, file:File, line:int | column:int] -> [* | n:int]
word word-len-at
    let f:File ln c in
        f.path@ f.path_len@ ln source-line if
            c 1 - 0
            let a n i k in
                while i n < and-if a i + u8@ c-space? not end do
                    1 i+! 1 k+!
                end
                k 1 max
            end
        else
            2drop 1
        end
    end
end

# The next error's last note: where the compile-time code raising it is.
[*] -> [*]
word raised-note
    ct-op-loc @ if
        ct-locs ct-op-loc @ CtPlace.[]
        ct-tb-n @
        let l:CtPlace s in
            "raised by compile-time code at: " tb-append l.file@ file-abs-path str-text tb-append ":" tb-append
            l.line@ tb-dec ":" tb-append l.col@ tb-dec
            s tb-take str-text dg-xn swap ! dg-xa swap !
        end
    end
end

# The message starts with its error's code, "[a-code] ".
[*, addr:ptr | n:int] -> [* | bool]
word msg-code?
    let a n in
        n 4 < if 0 ret end
        a u8@ '[' != if 0 ret end
        1
        let i in
            while i n < and-if a i + u8@ is? ['a'..'z' | '-'] end do 1 i+! end
            i 1 > i 1 + n < and and-if a i + u8@ ']' == a i + 1 + u8@ 32 == and end
        end
    end
end

# MSG LINE COLUMN popped: an error "MSG (at LINE:COLUMN)".
[*, word-addr:ptr | word-n:int] -> [*]
word b-error-at
    let wa wn in
        cpop cpop
        let ck cv lk lv in
            wa wn "ct-parser-error-at" s= if cpop-vm-string else wa wn cpop-string-for end
            let m in
                lk 0 != ck 0 != or if
                    ct-tb-n @
                    let s in
                        "[ct-argument-type] " tb-append
                        wa wn tb-append ": line and column must be integers, got " tb-append
                        lk kind-text tb-append " and " tb-append ck kind-text tb-append
                        s tb-take str-text fail-tok
                    end
                end
                lv 1 < cv 1 < or if
                    ct-tb-n @
                    let s in
                        "[ct-argument-invalid] " tb-append
                        wa wn tb-append ": line and column are 1-based, got " tb-append
                        lv tb-dec ":" tb-append cv tb-dec
                        s tb-take str-text fail-tok
                    end
                end
                # (at that line and column of the file parsed, the last
                # token's length marked; both words)
                raised-note pl-at 1 !
                dg-col cv ! dg-len file @ lv cv word-len-at ! dg-line lv !
                ct-tb-n @
                let s in
                    m str-text msg-code? not if
                        wa wn "ct-parser-error-at" s= if
                            "[ct-parser-error-raised] "
                        else
                            "[ct-diagnostic-raised] "
                        end
                        tb-append
                    end
                    m str-text tb-append
                    s tb-take str-text 0 0 file @ lv fail-at
                end
            end
        end
    end
end

# The map has the string key.
[*, map:CtMap, key-addr:ptr | key-n:int] -> [* | bool]
word map-has-key?
    map-lookup nip nip
end

# A Diagnostic popped.
[*, word-addr:ptr | word-n:int] -> [* | map:CtMap]
word cpop-diag
    let wa wn in
        cpop
        let k m in
            k 8 == and-if
                m "diagnostic" map-has-key?
            end
            not if
                ct-tb-n @
                let s in
                    wa wn tb-append " expects a Diagnostic, got " tb-append k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            m
        end
    end
end

# A string field's text record (0: not a string).
[*, map:CtMap, addr:ptr | n:int] -> [* | payload:any]
word map-str-field
    map-lookup drop
    swap 1 == if
        ret
    end
    drop 0
end

[*] -> [*]
word b-diag-raise
    "ct-diagnostic-raise" cpop-diag
    let d in
        d "severity" map-str-field
        let sv in
            sv 0 == or-if sv str-text "error" s= not end if
                ct-tb-n @
                let s in
                    "ct-diagnostic-raise accepts only error Diagnostics, got a " tb-append
                    sv if sv str-text tb-append end
                    "; use ct-diagnostic-warning or ct-diagnostic-note" tb-append
                    s tb-take str-text fail-tok
                end
            end
        end
        ct-tb-n @
        let s in
            # ("[code] message": the diagnostic's code its error's)
            "[" tb-append d "code" map-str-field str-text tb-append "] " tb-append
            d "message" map-str-field str-text tb-append
            s tb-take str-text d diag-place
            let f l c n in
                # (at its origin, when that is in a file of the program)
                f if
                    raised-note pl-at 1 ! dg-col c ! dg-len n ! dg-line l !
                    0 0 f l fail-at
                end
            end
            fail
        end
    end
end

# A lowercase snake_case category.
[*, addr:ptr | n:int] -> [* | bool]
word category-ok?
    let a n in
        n 0 == if
            0 ret
        end
        a u8@ is? ['a'..'z'] not if
            0 ret
        end
        0 0
        let i us in
            while i n < do
                a i + u8@
                let c in
                    c '_' == if
                        us i n 1 - == or if
                            0 ret
                        end
                        1 us!
                    else
                        c is? ['a'..'z' | '0'..'9'] not if
                            0 ret
                        end
                        0 us!
                    end
                end
                1 i+!
            end
        end
        1
    end
end

# A source origin (a map with path and start_line).
[*, kind:int | payload:any] -> [* | bool]
word origin?
    let k m in
        k 8 == and-if
            m "path" map-has-key? m "start_line" map-has-key? and
        end
    end
end

# diagnostic-new's error.
[*, addr:ptr | n:int] -> [*]
word dn-fail
    let a n in
        ct-tb-n @
        let s in
            "diagnostic-new: " tb-append a n tb-append
            s tb-take str-text fail-tok
        end
    end
end

[*] -> [*]
word b-diag-new
    cpop cpop cpop cpop cpop cpop cpop
    let rk rv pk pv mk mv hk hv kk kv ck cv sk sv in
        sk 1 == and-if
            sv str-text "error" s= sv str-text "warning" s= or sv str-text "note" s= or
        end
        not if
            "severity must be error, warning, or note" dn-fail
        end
        ck 1 != or-if cv @ 0 == end if
            "code must be a non-empty string" dn-fail
        end
        sv str-text "error" s= if
            kk 1 == and-if kv str-text category-ok? end not if
                "an error needs a lowercase snake_case category" dn-fail
            end
        elif sv str-text "warning" s= if
            # (its group, a name of -W's)
            kk 7 != kk 1 == if kv @ 0 == else 1 end and if
                "a warning's category is a non-empty string (the NAME of -W no-NAME) or nil" dn-fail
            end
        else
            kk 7 != if
                ct-tb-n @
                let s in
                    "a " tb-append sv str-text tb-append " must have category nil" tb-append
                    s tb-take str-text dn-fail
                end
            end
        end
        hk 7 != if
            hk 1 != or-if hv @ 0 == end if
                "phase must be a non-empty string or nil" dn-fail
            end
        end
        mk 1 != if
            "message must be a string" dn-fail
        end
        pk pv origin? not if
            "primary must be a SourceOrigin" dn-fail
        end
        rk 2 != if
            "related must be a list" dn-fail
        end
        list-make
        let recs in
            rv @ for
                rv rv @ r@ - list-at val@
                let ik iv in
                    ik 8 != if
                        "a related record must be a map" dn-fail
                    end
                    iv @ @ for
                        iv @ iv @ @ r@ - list-at val@
                        let yk yv in
                            yk 1 != or-if
                                yv str-text "kind" s= yv str-text "message" s= or yv str-text "origin" s= or not
                            end
                            if
                                "a related record has an unknown key" dn-fail
                            end
                        end
                    end
                    iv "kind" map-lookup
                    let xk xv xf in
                        xf and-if xk 1 == and-if xv @ 0 != end end not if
                            "a related record needs a non-empty string 'kind'" dn-fail
                        end
                        iv "message" map-lookup
                        let gk gv gf in
                            gf and-if gk 1 != end if
                                "a related 'message' must be a string" dn-fail
                            end
                            iv "origin" map-lookup
                            let ok ov of in
                                of and-if ok ov origin? end not if
                                    "a related record needs a SourceOrigin 'origin'" dn-fail
                                end
                                map-make
                                let rec in
                                    rec "kind" xk xv map-sput
                                    gf if
                                        rec "message" gk gv map-sput
                                    end
                                    rec "origin" ok ov map-sput
                                    recs 8 rec list-push
                                end
                            end
                        end
                    end
                end
            end
            map-make
            let d in
                d "diagnostic" 0 1 map-sput
                d "severity" sk sv map-sput
                d "code" ck cv map-sput
                d "category" kk kv map-sput
                d "phase" hk hv map-sput
                d "message" mk mv map-sput
                d "primary" pk pv map-sput
                d "related" 2 recs map-sput
                8 d cpush
            end
        end
    end
end

# ---- Source origins ---------------------------------------------------------
#
# A map of path, start and end (in code points from the text's start),
# start_line, start_column, end_line and end_column.

# The file's path, absolute.
[* | file:File] -> [* | str:StrRec]
word file-abs-path
    let f:File in
        # (source a program.parsed handler added: its name)
        f pg-added if f.path@ f.path_len@ ct-str ret end
        ct-tb-n @
        let s in
            f.path@ u8@ '/' != if
                s ct-tb + 4096 syscall.getcwd 0 > if
                    s ct-tb +
                    0
                    let p m in
                        while p m + u8@ 0 != do
                            1 m+!
                        end
                        ct-tb-n s m + !
                        '/' tb-byte
                    end
                end
            end
            f.path@ f.path_len@ tb-append
            # (without its . and .. parts)
            s tb-take norm-path
        end
    end
end

global ains-at-last     # the last one ains-index found

# The first prefix put in the texts at or after addr (ains-n: none).
[* | addr:ptr] -> [* | i:int]
word ains-index
    ains-at-last @
    let a h in
        # (most often where it was the last time)
        h ains-n @ <= if
            h if ains-tab @ h 1 - Text.[] Text.at@ a u< else 1 end
            if h ains-n @ == if h ret end ains-tab @ h Text.[] Text.at@ a u< not if h ret end end
        end
        0 ains-n @
        let lo hi in
            while lo hi < do
                lo hi + 2 /
                let m in
                    ains-tab @ m Text.[] Text.at@ a u< if m 1 + lo! else m hi! end
                end
            end
            lo dup ains-at-last!
        end
    end
end

# Where prefix i was put (-1, past them all: none).
[* | i:int] -> [* | addr:ptr]
word ains-at
    dup ains-n @ < if ains-tab @ swap Text.[] Text.at@ else drop -1 end
end

global ow-tab   # the marks of the files' texts, by the text's address (64 OriginWalk)

[* | text:ptr] -> [* | slot:OriginWalk]
word ow-slot
    ow-tab @ 0 == if 64 OriginWalk.size * zero-pages ow-tab! end
    as int 0x9e3779b97f4a7c15 * 58 shr ow-tab @ swap OriginWalk.[]
end

# A file's text put at that address: the marks of one there before gone.
[* | text:ptr] -> [*]
word ow-forget
    dup ow-slot
    let t q:OriginWalk in
        q.text@ t == if 0 q.text! end
    end
end

# The marks of a file's text: the one of its start at least (0: the text
# is no file's).
[* | text:ptr] -> [* | walk:OriginWalk]
word ow-marks
    dup srcbuf >= over src-free @ < and not if drop 0 ret end
    dup ow-slot
    let t q:OriginWalk in
        q.text@ t != q.prefixes@ ains-n @ != or if
            t q.text! ains-n @ q.prefixes!
            q 0 0 1 1 ow-mark-first
        end
        q
    end
end

# The walk's one mark: its text's start.
[*, walk:OriginWalk, at:int, off:int, line:int | col:int] -> [*]
word ow-mark-first
    let q:OriginWalk at off ln col in
        0 q.count!
        q at off ln col ow-mark
    end
end

# The place the walk of the text reached: the mark of each 64 bytes up to
# it that has none.
[*, walk:OriginWalk, at:int, off:int, line:int | col:int] -> [*]
word ow-mark
    let q:OriginWalk at off ln col in
        while q.count@ 6 shl at <= do
            q.count@ q.room@ == if
                q.room@ 2 * 64 max q.room!
                q.marks@ q.room@ OriginMark.size * hrealloc q.marks!
            end
            q.marks@ q.count@ OriginMark.[]
            let m:OriginMark in
                at m.at! off m.off! ln m.line! col m.col!
            end
            1 q.count+!
        end
    end
end

# The last mark at or before the byte.
[*, walk:OriginWalk | at:int] -> [* | mark:OriginMark]
word ow-near
    0 max
    let q:OriginWalk at in
        q.marks@ at 6 shr q.count@ 1 - min OriginMark.[]
        let m:OriginMark in
            # (one after the byte: past a prefix the byte is in)
            while m.at@ at > do m OriginMark.size - m! end
            m
        end
    end
end

# The code points, line and column at the end address, from those at
# addr (it stops at a NUL): LF, CRLF and a lone CR each end a line; a CR
# is no column.
[*, addr:ptr:rdi, end:ptr:rsi, off:int:rdx, line:int:rcx | col:int:r8] -> [*, addr:ptr:rdi, off:int:rdx, line:int:rcx | col:int:r8]
:asm text-walk {
    cmp rdi, rsi
    jae .done
.next:
    movzx eax, byte [rdi]
    cmp eax, 13
    jbe .low
    mov r9d, eax
    and r9d, 0xc0
    cmp r9d, 0x80
    je .step
    inc r8
.count:
    inc rdx
.step:
    inc rdi
    cmp rdi, rsi
    jb .next
    jmp .done
.low:
    je .cr
    cmp eax, 10
    je .line
    test eax, eax
    jz .done
    inc r8
    jmp .count
.cr:
    cmp byte [rdi + 1], 10
    je .count
.line:
    inc rcx
    mov r8d, 1
    jmp .count
.done:
}
;

# An origin: the file and its places.
[*, path:ptr, so:int, sl:int, sc:int, eo:int, el:int | ec:int] -> [* | map:CtMap]
word origin-map
    let path so sl sc eo el ec in
        map-make
        let m in
            m "path" 1 path map-sput
            m "start" 0 so map-sput
            m "end" 0 eo map-sput
            m "start_line" 0 sl map-sput
            m "start_column" 0 sc map-sput
            m "end_line" 0 el map-sput
            m "end_column" 0 ec map-sput
            m
        end
    end
end

# The origin of bytes start to end of
# the text (a NUL ends it; an alias's prefix put in it is not counted, as
# the file has none).
[*, text-addr:ptr, path:ptr, start:int | end:int] -> [* | map:CtMap]
word text-origin
    0 0 1 1 1 1 0 1 1 0 0
    let t path sb eb so eo sl sc el ec off ln col i done in
        # (from the mark before them, not from the text's start: a compile
        # asks for the place of each expansion)
        t ow-marks
        let q:OriginWalk in
        q if
            q sb eb min ow-near
            let m:OriginMark in m.at@ i! m.off@ off! m.line@ ln! m.col@ col! end
        end
        eb sb > if eb else sb end
        # (the next prefix put in the text, as the walk reaches it: the
        # table is by address)
        t i + ains-index dup ains-at
        let lim aj anext in
            while done not and-if i lim <= end do
                q if q i off ln col ow-mark end
                i sb == if off so! ln sl! col sc! end
                i eb == if
                    off eo! ln el! col ec! 1 done!
                else t i + anext == if
                    ains-tab @ aj Text.[] Text.len@
                    1 aj+! aj ains-at anext!
                else 0 end dup if
                    let k in
                        sb i > sb i k + < and if off so! ln sl! col sc! end
                        eb i > eb i k + <= and if off eo! ln el! col ec! 1 done! end
                        k i+!
                    end
                else
                    drop
                    # (to the next of: the two places, a prefix, a place
                    # with no mark)
                    lim 1 +
                    sb i > if sb min end
                    eb i > if eb min end
                    q if q.count@ 8 shl min end
                    t +
                    anext 0 >= if anext min end
                    let to in
                        t i + to off ln col text-walk col! ln! off!
                        dup to != if 1 done! end
                        t - i!
                    end
                end end
            end
        end
        end
        path so sl sc eo el ec origin-map
    end
end

# The byte of the file's text at that line and
# column (columns in code points; the text's end past it).
[*, file:File, line:int | column:int] -> [* | addr:ptr]
word file-place
    let f:File ln col in
        f.start@ 1
        let p l in
            while l ln < and-if p f.end@ < end do
                p u8@ '\n' == if 1 l+! end
                1 p+!
            end
            1
            let c in
                while c col < and-if p f.end@ < and-if p u8@ '\n' != end end do
                    1 p+!
                    p u8@ 0xc0 band 0x80 != if 1 c+! end
                end
            end
            p
        end
    end
end

# A token value's origin.
[* | token:TokenValue] -> [* | map:CtMap]
word token-origin-map
    let tv:TokenValue in
        tv.origin@ if
            tv.origin@ ret
        end
        tv.file@ tv.at@
        let f:File p in
            f 0 != p 0 != and and-if
                p f.start@ >= p f.end@ < and
            end
            if
                f.start@ f file-abs-path norm-path p f.start@ - dup tv.len@ + text-origin
            else
                f if
                    # (made by compile-time code from a value: at its line
                    # and column of the file)
                    f tv.line@ tv.col@ file-place
                    let q in
                        f.start@ f file-abs-path norm-path q f.start@ - dup 1 + text-origin
                    end
                else
                    "" drop "<eval>" ct-str 0 0 text-origin
                end
            end
        end
    end
end

[*] -> [*]
word b-token-origin
    3 cpop-kind token-origin-map 8 swap cpush
end

# token-from-origin [* | any] -> [* | token:any]
[* | a] -> [* | a]
word b-token-from-origin
    cpop cpop
    let ok ov lk lv in
        ok 8 == and-if
            ov "start_line" map-has-key? ov "start_column" map-has-key? and
            ov "start" map-has-key? and ov "end" map-has-key? and
        end
        not if
            ct-tb-n @
            let s in
                "token-from-origin expects a SourceOrigin, got " tb-append ok kind-text tb-append
                s tb-take str-text fail-tok
            end
        end
        lk 3 == if
            lv @ lv!
        else
            lk 1 != if
                ct-tb-n @
                let s in
                    "token-from-origin expects a lexeme string, got " tb-append lk kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
        end
        lv @ 0 == if
            "token-from-origin: lexeme must not be empty" fail-tok
        end
        TokenValue.size ct-alloc
        let tv:TokenValue in
            0 tv.place!
            lv tv.text!
            ov "start_line" map-lookup drop nip tv.line!
            file @ tv.file!
            ov "start_column" map-lookup drop nip 1 max tv.col!
            0 tv.at! 0 tv.len!
            ov tv.origin!
            3 tv cpush
        end
    end
end

# The text has a LF or a CR.
[*, addr:ptr | n:int] -> [* | bool]
word has-line-end?
    let a n in
        0 n for a n r@ - + u8@ is? ['\n' | '\r'] or end
    end
end

# Code points start to end of a one-line origin's span, a new origin.
[*, origin:ptr, start:int | end:int] -> [* | origin:CtMap]
word origin-shift
    map-make
    let o s e m in
        o "start" map-lookup drop nip o "start_column" map-lookup drop nip
        let st sc in
            m "path" o "path" map-lookup drop map-sput
            m "start" 0 st s + map-sput
            m "end" 0 st e + map-sput
            m "start_line" o "start_line" map-lookup drop map-sput
            m "start_column" 0 sc s + map-sput
            m "end_line" o "start_line" map-lookup drop map-sput
            m "end_column" 0 sc e + map-sput
        end
        m
    end
end

# token-slice [* | any] -> [* | token:any]: code points start to end
[* | a] -> [* | a]
word b-token-slice
    cpop cpop 3 cpop-kind
    let ek ev sk sv tv:TokenValue in
        ek 0 != sk 0 != or if
            "token-slice: start and end must be integers" fail-tok
        end
        tv.text@ str-text
        let a n in
            a n cp-count
            let len in
                sv 0 >= sv ev < and ev len <= and not if
                    ct-tb-n @
                    let s in
                        "token-slice: [" tb-append sv tb-dec ", " tb-append ev tb-dec
                        ") is not a non-empty range of '" tb-append a n tb-append "'" tb-append
                        s tb-take str-text fail-tok
                    end
                end
            end
            a n sv cp-offset a n ev cp-offset
            let from to in
                TokenValue.size ct-alloc
                let pc:TokenValue in
                    tv pc 64 copy-bytes
                    a from + to from - ct-str pc.text!
                    tv.col@ sv + pc.col!
                    tv.at@ if
                        tv.at@ from + pc.at!
                        to from - pc.len!
                        # (its line and column in a file: a string may have
                        # lines before it, and bytes that were put in)
                        pc.at@ dup addr-file let p f:File in
                            f if f p file-line-of pc.line! p col-of pc.col! end
                        end
                    end
                    # (one ct-tokenizer-run read: its sub-span; one made from
                    # an origin keeps it)
                    tv.at@ 0 == tv.len@ 0 != and tv.origin@ 0 != and if
                        a to has-line-end? not if
                            tv.origin@ sv ev origin-shift pc.origin!
                            to from - pc.len!
                        end
                    end
                    3 pc cpush
                end
            end
        end
    end
end

# ---- Expansion frames
#
# The texts expansions gave (a macro's output, a rewrite's, the tokens a
# token hook injected) are regions (Region), each with its frame.  A
# token's chain is its template's, then the frames of the text it was read
# in (outermost first).

[*] -> [* | p:ptr:rax]
inline :asm xr-tab { lea rax, [rel l2s_vars + 0x1ea0] } ;    # the regions (by 4096)
[*] -> [* | p:ptr:rax]
inline :asm xr-n { lea rax, [rel l2s_vars + 0x1ea8] } ;    # how many (numbered from 1)
[*] -> [* | p:ptr:rax]
inline :asm xr-ct { lea rax, [rel l2s_vars + 0x1eb0] } ;    # a macro about to run: its entry and the token that
[*] -> [* | p:ptr:rax]
inline :asm xr-ta { lea rax, [rel l2s_vars + 0x1eb8] } ;    # called it
[*] -> [* | p:ptr:rax]
inline :asm xr-tn { lea rax, [rel l2s_vars + 0x1ec0] } ;
[*] -> [* | p:ptr:rax]
inline :asm hk-name { lea rax, [rel l2s_vars + 0x1ec8] } ;    # a token hook running (its name; 0: none) and its token
[*] -> [* | p:ptr:rax]
inline :asm hk-ta { lea rax, [rel l2s_vars + 0x1ed0] } ;
[*] -> [* | p:ptr:rax]
inline :asm hk-tn { lea rax, [rel l2s_vars + 0x1ed8] } ;
[*] -> [* | p:ptr:rax]
inline :asm xr-pend { lea rax, [rel l2s_vars + 0x1ee0] } ;    # the macro whose output ct-flush reads next (0: none)
[*] -> [* | p:ptr:rax]
inline :asm xp-tab { lea rax, [rel l2s_vars + 0x1ee8] } ;    # the outputs of macros a running macro's body ran, by their
[*] -> [* | p:ptr:rax]
inline :asm xp-n { lea rax, [rel l2s_vars + 0x1ef0] } ;    # places in the text emitted (MacroOutput)

# The n-th region.
[* | n:int] -> [* | region:Region]
word xr-at
    let n in
        xr-tab @ 0 == if
            xr-tab 65536 8 * zero-pages !
        end
        n 12 shr 65536 >= if
            "l2s keeps at most 268435456 expansions" l2s-die
        end
        xr-tab @ n 12 shr 8 * +
        dup @ 0 == if 4096 Region.size * zero-pages over swap ! end
        @ n 4095 band Region.[]
    end
end

global xr-lims      # the first start and the last end of each 64 regions
                    # (two cells each)

# The last region's place, in its 64's.
[*, start:ptr | end:ptr] -> [*]
word xr-lim
    xr-lims @ 0 == if 4194304 16 * zero-pages xr-lims! end
    xr-lims @ xr-n @ 6 shr 16 * +
    let s e l in
        # (the first of them: the regions are numbered from 1)
        xr-n @ 63 band 0 == xr-n @ 1 == or if l s ! l 8 + e ! ret end
        s l @ u< if l s ! end
        l 8 + @ e u< if l 8 + e ! end
    end
end

# A region.
[*, start:ptr, end:ptr, kind-addr:ptr, kind-n:int, name-addr:ptr, name-n:int, trig-addr:ptr, trig-n:int, entry:Entry | template:any] -> [*]
word xr-add
    xr-n xr-n @ 1 + !
    xr-n @ xr-at
    let s e ka kn na nn ta tn d t r:Region in
        s e xr-lim
        s r.start! e r.end! ka r.kind! kn r.kind_len!
        na r.name! nn r.name_len! ta r.trig! tn r.trig_len!
        d r.entry! t r.template! 0 r.parent! 0 r.lines!
    end
end

# A macro's output a running macro's body added to its own (its place in
# the text emitted).
[*, start:int, end:int, entry:Entry, trig-addr:ptr, trig-n:int, template:any | src:ptr] -> [*]
word xp-add
    xp-tab @ 0 == if "xp-tab" grow-table xp-tab swap ! end
    xp-tab @ xp-n @ MacroOutput.[]
    let s e d ta tn t src q:MacroOutput in
        s q.start! e q.end! d q.entry! ta q.trig! tn q.trig_len!
        t q.template! src q.copied!
    end
    xp-n xp-n @ 1 + !
end

# The emitted text from from on read at text: the outputs in it regions,
# each a part of the one it is in.
[*, text:ptr | from:int] -> [*]
word xp-commit
    let t f in
        while xp-n @ 0 > and-if xp-tab @ xp-n @ 1 - MacroOutput.[] MacroOutput.start@ f >= end do
            xp-n xp-n @ 1 - !
            xp-tab @ xp-n @ MacroOutput.[]
            let q:MacroOutput in
                q.start@ f - t +
                let a in
                    a xr-find
                    a q.end@ f - t + "macro" q.entry@ dup Entry.name@ swap Entry.name_len@
                    q.trig@ q.trig_len@ q.entry@ q.template@ xr-add
                    xr-n @ xr-at
                    let p r:Region in
                        p r.parent! q.copied@ r.copied!
                    end
                end
            end
        end
    end
end

# A macro's output.
[*, start:ptr, end:ptr, entry:Entry, trig-addr:ptr | trig-n:int] -> [*]
word xr-macro
    let s e d:Entry ta tn in
        s e "macro" d.name@ d.name_len@ ta tn d -1 xr-add
    end
end

# The latest of the n regions with the address in it (0: none).
# (Region is 104 bytes, its start at 0 and end at 8; lims: see xr-lims)
[*, addr:ptr:rsi, tab:ptr:rdi, lims:ptr:r8 | n:int:rcx] -> [* | region:Region:rax]
:asm xr-scan {
.block:
    test rcx, rcx
    jle .none
    mov rdx, rcx
    shr rdx, 6
    shl rdx, 4
    cmp rsi, [r8 + rdx]
    jb .past
    cmp rsi, [r8 + rdx + 8]
    jae .past
    mov edx, ecx
    and edx, 4095
    imul rax, rdx, 104
    mov rdx, rcx
    shr rdx, 12
    add rax, [rdi + rdx*8]
.next:
    cmp rsi, [rax]
    jb .no
    cmp rsi, [rax + 8]
    jb .done
.no:
    sub rax, 104
    dec rcx
    jz .none
    mov edx, ecx
    and edx, 63
    cmp edx, 63
    jne .next
    jmp .block
.past:
    and rcx, -64
    dec rcx
    jmp .block
.none:
    xor eax, eax
.done:
}
;

# The latest region with the address in it (0: none).
[* | addr:ptr] -> [* | region:Region]
word xr-find
    dup xr-tab @ xr-lims @ xr-n @ xr-scan
    dup if nip ret end
    drop
    # (an escape's token: the region it was read in)
    esc-place dup if xr-find end
end

# Where the token read at the address was made from: the token it was
# emitted as (the address that one was read at), the text it was copied
# from (0: none).
[* | addr:ptr] -> [* | addr:ptr]
word ao-template
    let a in
        ao-tab @ if a ao-find else 0 end
        dup 0 == if
            # (a macro of text's: the byte it was copied from)
            drop
            a pool >= a pool-free @ < and if
                a xm-step if ret end
                drop
            end
            0 ret
        end
        let r:Origin in
            r.kind@ 0 == if
                r.from@ dup if TokenValue.place@ end ret
            end
            r.from@ a r.at@ - +
        end
    end
end

# The region's frame (an ExpansionFrame).
[* | region:Region] -> [* | map:CtMap]
word xr-frame
    map-make
    let r:Region m in
        m "expansion-frame" 0 1 map-sput
        m "kind" 1 r.kind@ r.kind_len@ ct-str map-sput
        m "name" 1 r.name@ r.name_len@ ct-str map-sput
        m "call-site" r.trig@ r.trig_len@ any-origin map-sput
        m "definition-origin" r.entry@ dup if def-origin else drop 7 0 end map-sput
        m
    end
end

# The frames of the token read at the address added to the list.
[*, list:CtList, addr:ptr | depth:int] -> [*]
word addr-chain
    let l a d in
        a 0 == d 1000 > or if ret end
        a xr-find
        dup 0 == if
            # (no expansion's: a copy of the text it came from)
            drop
            a pool >= a pool-free @ < and if
                a xm-step if l swap d 1 + addr-chain else drop end
            end
            ret
        end
        let r:Region in
            r.template@
            dup -1 == if drop a ao-template else
            dup -2 == if drop r.copied@ a r.start@ - + end end
            let t in
                t 0 != t a != and if
                    l t d 1 + addr-chain
                end
            end
            # (after those of the token it was put there for)
            r.lines@ if l r.trig@ d 1 + addr-chain end
            r
            let p:Region in
                while p do
                    l 8 p xr-frame list-push
                    p.parent@ p!
                end
            end
        end
    end
end

[*] -> [*]
word b-token-chain
    3 cpop-kind list-make
    let v:TokenValue l in
        l v.place@ 0 addr-chain
        l v.place@ fe-frame
        2 l cpush
    end
end

# A token of a frontend's tokens: the frontend's frame (outermost).
[*, list:CtList | addr:ptr] -> [*]
word fe-frame
    let l a in
        0
        let i in
            while i fe-rgn @ < do
                fe-rg @ i FrontText.[]
                let r:FrontText in
                    a r.start@ >= a r.end@ < and if
                        r.unit@
                        map-make
                        let u:FrontUnit m in
                            m "expansion-frame" 0 1 map-sput
                            m "kind" 1 "frontend" ct-str map-sput
                            m "name" 1 u.entry@ str-text ct-str map-sput
                            # (its path the file's as it was named)
                            u.site@ u.width@ any-origin
                            let ck cv in
                                ck 8 == if cv "path" 1 u.path@ str-text ct-str map-sput end
                                m "call-site" ck cv map-sput
                            end
                            m "definition-origin" 7 0 map-sput
                            l 8 m list-push
                        end
                        ret
                    end
                end
                1 i+!
            end
        end
    end
end

# A field of a source origin.
[*, addr:ptr, n:int, word-addr:ptr | word-n:int] -> [*]
word b-origin-field
    let ka kn wa wn in
        cpop
        let k m in
            k 8 == if
                m ka kn map-lookup
            else
                0 0 0
            end
            not if
                drop drop
                ct-tb-n @
                let s in
                    wa wn tb-append " expects a SourceOrigin, got " tb-append k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            cpush
        end
    end
end

# A field of an expansion frame.
[*, addr:ptr, n:int, word-addr:ptr | word-n:int] -> [*]
word b-frame-field
    let ka kn wa wn in
        cpop
        let k m in
            k 8 == and-if
                m "expansion-frame" map-has-key?
            end
            if
                m ka kn map-lookup
            else
                0 0 0
            end
            not if
                drop drop
                ct-tb-n @
                let s in
                    wa wn tb-append " expects an ExpansionFrame, got " tb-append k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            cpush
        end
    end
end

# source-cursor-span [* | any] -> [* | origin:any]
# start and end offsets of the cursor's text, start not after end (an error
# otherwise).
[*, cursor:Cursor, start:int, end:int, word-addr:ptr | word-n:int] -> [*]
word cursor-range-check
    let c st en wa wn in
        c st wa wn "start" cursor-off-check
        c en wa wn "end" cursor-off-check
        st en > if
            ct-tb-n @
            let s in
                "[source-cursor-invalid-argument] " tb-append
                wa wn tb-append ": start " tb-append st tb-dec " is after end " tb-append en tb-dec
                s tb-take str-text fail-tok
            end
        end
    end
end

# A cursor word's integer argument (the word the one running); another value
# is an error.
[*, kind:int, payload:any, what-addr:ptr | what-n:int] -> [* | n:int]
word cursor-int
    let k v ha hn in
        k 0 != if
            ct-tb-n @
            let s in
                "[source-cursor-invalid-argument] " tb-append tb-top-frame ": " tb-append ha hn tb-append
                " must be an integer, got " tb-append k kind-text tb-append
                s tb-take str-text fail-tok
            end
        end
        v
    end
end

# The offset is in [0, the cursor text's code points] (an error otherwise).
[*, cursor:Cursor, offset:int, word-addr:ptr, word-n:int, what-addr:ptr | what-n:int] -> [*]
word cursor-off-check
    let c:Cursor v wa wn ha hn in
        c.text@ str-text cp-count
        let n in
            v 0 < v n > or if
                ct-tb-n @
                let s in
                    "[source-cursor-invalid-argument] " tb-append
                    wa wn tb-append ": " tb-append ha hn tb-append " " tb-append v tb-dec
                    " is outside [0, " tb-append n tb-dec "]" tb-append
                    s tb-take str-text fail-tok
                end
            end
        end
    end
end

[*] -> [*]
word b-cursor-span
    cpop cpop 5 cpop-kind
    let ek ev sk sv c:Cursor in
        # (start checked first)
        sk sv "start" cursor-int ek ev "end" cursor-int swap
        let e s in
            c s e "source-cursor-span" cursor-range-check
            c.text@ str-text
            let a n in
                a c.name@ a n s cp-offset a n e cp-offset text-origin
                8 swap cpush
            end
        end
    end
end
