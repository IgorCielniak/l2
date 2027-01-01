# Quotations, and the text and tokens they give.

# The word's definition runs rather than the built-in id
# (emit is always the built-in; a definition in L2 runs when it is immediate,
# when it is an operator's (+, ==, pick, >r, ...), or when it is compile-only
# and not a stack, list or nil word).
[*, id:int | entry:Entry] -> [* | bool]
word prefer-def?
    let b e:Entry in
        e.ct@ 0 == b 115 == or if
            0 ret
        end
        e.flags@ 9 band if
            1 ret
        end
        b is? [11..17 | 20..30 | 33] if
            1 ret
        end
        e.flags@ 4 band if
            b 10 <= b is? [70..89] or b 99 == or b 120 == or b 121 == or
            b is? [130..141] or not
            ret
        end
        0
    end
end

# A part of the quotation being compiled.
[*, kind:int | value:any] -> [*]
word seg-push
    cg-segs cg-nsegs @ Value.[] rot rot val-put
    cg-nsegs cg-nsegs @ 1 + !
end

# The quotation's text since start, a part of it.
[* | start:int] -> [*]
word seg-text
    dup ct-tb-n @ < if
        dup ct-tb-n @ swap - qs-run-flush
        tb-take
        # (its text the source's, run by run between the escapes: its
        # tokens' origins there)
        qs-rn @ if
            o-init so-obn @
            let r b in
                qs-rn @ for
                    qs-runs @ qs-rn @ r@ - TextRun.[]
                    let q:TextRun in q.at@ 1 q.from@ q.len@ ob-add end
                end
                r b ob-take
                r
            end
        end
        qs-src 0 ! qs-rn 0 !
        12 swap seg-push
    else
        drop qs-src 0 ! qs-rn 0 !
    end
end

var qs-src                      # where the run of a quotation's literal
var qs-off                      # text being read starts in the source
                                # (0: not known) and in the text
var qs-rn                       # the runs read (offset, source, length)
var qs-runs

# The run read, to the text's offset end.
[* | end:int] -> [*]
word qs-run-flush
    let e in
        qs-src @ and-if e qs-off @ > end if
            qs-runs @ 0 == if "qs-runs" grow-table qs-runs swap ! end
            qs-runs @ qs-rn @ TextRun.[]
            let q:TextRun in qs-off @ q.at! qs-src @ q.from! e qs-off @ - q.len! end
            qs-rn qs-rn @ 1 + !
        end
        qs-src 0 !
    end
end

# The length of $( ... )'s code, up to its ).
[*, addr:ptr | n:int] -> [* | n:int]
word splice-length
    1 0
    let a n depth i in
        while i n < do
            a i + u8@
            let c in
                c '(' == if
                    1 depth+!
                end
                c ')' == if
                    -1 depth+!
                    depth 0 == if
                        i ret
                    end
                end
                c '`' == if
                    1 i+!
                    while i n < and-if a i + u8@ '`' != end do
                        a i + u8@ '\\' == if
                            1 i+!
                        end
                        1 i+!
                    end
                end
                c is? ['\'' | '#'] if
                    a i + n i - lit-len 1 - i+!
                end
                c '"' == if
                    1 i+!
                    while i n < and-if a i + u8@ '"' != end do
                        a i + u8@ '\\' == if
                            1 i+!
                        end
                        1 i+!
                    end
                end
            end
            1 i+!
        end
        "unterminated $( in a quotation" fail-tok
    end
end

# Compiled as code (of a quotation's $( )).
[*, ptr | int] -> [*]
word ct-compile-text-read
    lex-keep
    let a n st in
        cur a ! src-end a n + ! mfloor mdepth @ !
        ct-seq 4 ct-expect
        st lex-back-counted
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[*, addr:ptr | n:int] -> [*]
word ct-compile-text
    pl-off @ pl-off 1 ! >r ct-compile-text-read r> pl-off swap !
end

# A byte that ends a token in a quotation.
[* | c:int] -> [* | bool]
word quote-sep?
    dup is_space? over single? or swap '`' == or
end

# p starts a token of the quotation starting at q0.
[*, p:ptr | q0:ptr] -> [* | bool]
word starts-token?
    let p q0 in
        p q0 == if
            1 ret
        end
        p 1 - u8@ quote-sep?
    end
end

# The length of the string or character literal, or of the comment (to its
# line's end), at addr in a quotation's n bytes: a token of the tokenizer's
# that is not the quotation's (no escape, $NAME or $( ) in it).
[*, addr:ptr | n:int] -> [* | k:int]
word lit-len
    let a n in
        a u8@ '#' == if
            0
            let i in
                while i n < and-if a i + u8@ '\n' != end do 1 i+! end
                i ret
            end
        end
        1
        let i in
            while i n < and-if a i + u8@ a u8@ != end do
                a i + u8@ '\\' == if 1 i+! end
                1 i+!
            end
            i 1 + n min
        end
    end
end

# The literal at p (n bytes left) copied to the text (tb-byte), its
# escapes as they are: p' past its closing quote (or the end).
[*, p:ptr | n:int] -> [* | p:ptr]
word qs-literal
    let p n in
        p u8@ p n +
        let q e in
            p u8@ tb-byte 1 p+!
            while p e < do
                p u8@
                let d in
                    d tb-byte 1 p+!
                    d '\\' == p e < and if p u8@ tb-byte 1 p+! continue end
                    d q == if p ret end
                end
            end
            p
        end
    end
end

# A quotation: its text, $NAME the argument of a macro's parameter (a
# token of its own), $( CODE ) the value CODE leaves, \` \$ \\ the
# character
[*] -> [*]
word ct-quote
    qs-src 0 ! qs-rn 0 !
    tok @ 1 + tok-len @ 2 - cg-nsegs @ ct-tb-n @
    let p n sfloor ts in
        tok @ 1 +
        let q0 in
            begin
                n 0 <= if
                    break
                end
                # (a string or character literal as it is: no escape, $NAME or
                # $( ) of the quotation in it)
                p u8@ is? ['"' | '\''] if
                    ct-tb-n @ ts == if qs-src p ! qs-off 0 ! qs-rn 0 ! end
                    p n qs-literal
                    let p2 in
                        n p2 p - - n! p2 p!
                    end
                    continue
                end
                p u8@ '\\' == n 1 > and if
                    p 1 + u8@
                    is? ['`' | '$' | '\\'] if
                        # (a run of its own: the character escaped is at
                        # its escape; the next run after it)
                        ct-tb-n @ ts - qs-run-flush
                        qs-src p ! qs-off ct-tb-n @ ts - !
                        1 p+! -1 n+!
                        p u8@ tb-byte
                        ct-tb-n @ ts - qs-run-flush
                        1 p+! -1 n+!
                        qs-src p ! qs-off ct-tb-n @ ts - !
                        continue
                    end
                    p u8@ tb-byte
                    1 p+! -1 n+!
                    continue
                end
                p u8@ is? ['"' | '\'' | '#'] if
                    p n lit-len
                    let k in
                        p u8@ '#' == if
                            # (a comment: dropped, the text's run goes on after it)
                            ct-tb-n @ ts - qs-run-flush
                            k p+! n k - n!
                            qs-src p ! qs-off ct-tb-n @ ts - !
                        else
                            k for
                                ct-tb-n @ ts == if qs-src p ! qs-off 0 ! qs-rn 0 ! end
                                p u8@ tb-byte
                                1 p+! -1 n+!
                            end
                        end
                    end
                    continue
                end
                p u8@ '$' == n 1 > and if
                    p 1 + u8@ '(' == if
                        ts seg-text
                        p 2 + n 2 - splice-length
                        dup p + 3 + over n swap - 3 - rep-suffix
                        dup 0 > if
                            let k sep mn len in
                                p 2 + k sep mn rep-seg
                                p k + 3 + len + p!
                                n k - 3 - len - n!
                            end
                            continue
                        end
                        drop drop drop
                        let k in
                            cg-n @
                            let jp in
                                5 0 cg-op
                                14 p 2 + k + loc-at 32 shl cg-n @ bor seg-push
                                0 pv-cop-unquote
                                p 2 + k ct-compile-text
                                1 pv-cop-unquote
                                15 0 cg-op
                                jp cg-n @ cg-patch
                            end
                            k 3 + p+! n k - 3 - n!
                        end
                        continue
                    end
                    p q0 starts-token? if
                        p 1 +
                        let s in
                            s
                            while dup p n + < and-if dup u8@ quote-sep? not end do
                                1 +
                            end
                            s -
                            let k in
                                ts seg-text
                                cg-mdepth @ 0 > if
                                    16 s k bind-ref seg-push
                                else
                                    s k ct-find-param
                                    dup -1 == if
                                        "unknown macro parameter" s k file @ tok-line @ fail-at
                                    end
                                    13 swap seg-push
                                end
                                k 1 + p+! n k - 1 - n!
                            end
                        end
                        continue
                    end
                end
                ct-tb-n @ ts == if qs-src p ! qs-off 0 ! qs-rn 0 ! end
                p u8@ tb-byte
                1 p+! -1 n+!
            again
        end
        ts seg-text
        11 cg-nsegs @ sfloor - cg-op
        cg-nsegs @ sfloor - for
            cg-segs cg-nsegs @ r@ - Value.[] val@ cg-op
        end
        cg-nsegs sfloor !
    end
end

# * 0, + 1, else -1.
[* | c:int] -> [* | min:int]
word star-char
    let c in
        c '*' == if
            0 ret
        end
        c '+' == if
            1 ret
        end
        -1
    end
end

# What follows a $( )'s ): a repetition's * or +,
# or a separator character and * or + (sep -1: none), the token ending
# there; len 0: not a repetition.
[*, addr:ptr | n:int] -> [*, sep:int, min:int | len:int]
word rep-suffix
    let a n in
        n 0 > if
            a u8@ star-char
            dup 0 >= if
                n 1 == a 1 + u8@ quote-sep? or if
                    -1 swap 1 ret
                end
            end
            drop
        end
        n 1 > if
            a u8@ single? if
                a 1 + u8@ star-char
                dup 0 >= if
                    n 2 == a 2 + u8@ quote-sep? or if
                        a u8@ swap 2 ret
                    end
                end
                drop
            end
        end
        -1 0 0
    end
end

# A part repeating the text of $( ) (addr k); its errors at the
# quotation's backtick (the token).
[*, addr:ptr, k:int, sep:int | min:int] -> [*]
word rep-seg
    40 ct-alloc
    let a k sep mn r:Repeat in
        tok @ r.at!
        a k rep-parts
        r.count!
        r.parts!
        sep r.sep!
        mn r.min!
        17 r seg-push
    end
end

# A $( ) of code inside a $( )* repetition in a quotation's text
# (0: none).
[*, addr:ptr, n:int | in-rep:int] -> [* | addr:ptr]
word rep-splice-at
    let p n inrep in
        begin
            n 1 > not if
                0 ret
            end
            p u8@ '\\' == if
                2 p+! -2 n+!
                continue
            end
            p u8@ '$' == p 1 + u8@ '(' == and if
                p 2 + n 2 - splice-length
                let k in
                    p k + 3 + n k - 3 - rep-suffix
                    let sep mn len in
                        len 0 == if
                            inrep if p ret end
                        else
                            p 2 + k 1 rep-splice-at
                            dup if ret end
                            drop
                        end
                        p k + 3 + len + p!
                        n k - 3 - len - n!
                    end
                end
                continue
            end
            1 p+! -1 n+!
        again
    end
end

# A $( CODE ) at addr in a repetition: the error at its $.
[* | addr:ptr] -> [*]
word splice-in-rep
    "[syntax-splice-invalid] `$( expr )` cannot be used inside a `$( ... )*` repetition"
    rot file @ File.start@
    let p q in
        p q >= p src-end @ < and if
            1
            let ln in
                while q p < do
                    q u8@ '\n' == if 1 ln+! end
                    1 q+!
                end
                dg-col p col-of ! dg-len 1 ! dg-line ln !
                0 0 file @ ln fail-at
            end
        end
        fail
    end
end noreturn

# A repetition's parts: text, $NAME, repetitions.
[*, addr:ptr | n:int] -> [*, segs:ptr | count:int]
word rep-parts
    qs-src 0 ! qs-rn 0 !
    cg-nsegs @ ct-tb-n @
    let p n sfloor ts in
        p
        let q0 in
            begin
                n 0 <= if
                    break
                end
                p u8@ '\\' == n 1 > and if
                    p 1 + u8@
                    is? ['`' | '$' | '\\'] if
                        # (as ct-quote's: the character escaped at its escape)
                        ct-tb-n @ ts - qs-run-flush
                        qs-src p ! qs-off ct-tb-n @ ts - !
                        1 p+! -1 n+!
                        p u8@ tb-byte
                        ct-tb-n @ ts - qs-run-flush
                        1 p+! -1 n+!
                        qs-src p ! qs-off ct-tb-n @ ts - !
                        continue
                    end
                    p u8@ tb-byte
                    1 p+! -1 n+!
                    continue
                end
                p u8@ is? ['"' | '\'' | '#'] if
                    p n lit-len
                    let k in
                        p u8@ '#' == if
                            # (a comment: dropped, the text's run goes on after it)
                            ct-tb-n @ ts - qs-run-flush
                            k p+! n k - n!
                            qs-src p ! qs-off ct-tb-n @ ts - !
                        else
                            k for
                                ct-tb-n @ ts == if qs-src p ! qs-off 0 ! qs-rn 0 ! end
                                p u8@ tb-byte
                                1 p+! -1 n+!
                            end
                        end
                    end
                    continue
                end
                p u8@ '$' == n 1 > and if
                    p 1 + u8@ '(' == if
                        p 2 + n 2 - splice-length
                        let k in
                            p k + 3 + n k - 3 - rep-suffix
                            let sep mn len in
                                len 0 == if
                                    p splice-in-rep
                                end
                                ts seg-text
                                p 2 + k sep mn rep-seg
                                p k + 3 + len + p!
                                n k - 3 - len - n!
                            end
                        end
                        continue
                    end
                    p q0 starts-token? if
                        p 1 +
                        let s in
                            s
                            while dup p n + < and-if dup u8@ quote-sep? not end do
                                1 +
                            end
                            s -
                            let k in
                                ts seg-text
                                16 s k bind-ref seg-push
                                k 1 + p+! n k - 1 - n!
                            end
                        end
                        continue
                    end
                end
                ct-tb-n @ ts == if qs-src p ! qs-off 0 ! qs-rn 0 ! end
                p u8@ tb-byte
                1 p+! -1 n+!
            again
        end
        ts seg-text
        cg-nsegs @ sfloor - Value.size * ct-alloc
        let segs in
            cg-segs sfloor Value.[] segs cg-nsegs @ sfloor - Value.size * copy-bytes
            segs cg-nsegs @ sfloor -
            cg-nsegs sfloor !
        end
    end
end

# The names the parts' $NAME use (in repetitions too).
[*, segs:Value, n:int | list:CtList] -> [*]
word seg-names
    let segs n l in
        n for
            segs n r@ - Value.[] val@
            let sk sa in
                sk 16 == if
                    l 1 sa @ list-index 0 < if
                        l 1 sa @ list-push
                    end
                end
                sk 17 == if
                    sa Repeat.parts@ sa Repeat.count@ l seg-names
                end
            end
        end
    end
end

# The parts' text, on the text being made.
[*, segs:Value | n:int] -> [*]
word segs-render
    let segs n in
        n for
            segs n r@ - Value.[] val@
            let sk sa in
                sk 12 == if
                    4 sa ro-note
                    sa as StrRec str-text tb-append
                end
                sk 16 == if
                    sa splice-value ct-render
                end
                sk 17 == if
                    sa rep-render
                end
            end
        end
    end
end

# A $NAME's value, spliced (a repetition group's
# binding only in a $( )* of its own).
[* | rec:ptr] -> [*, kind:int | payload:any]
word splice-value
    dup bind-value
    let r k v in
        k 2 == r @ str-text 0 bind-find 0 != and if
            ct-tb-n @
            let s in
                "[syntax-splice-invalid] '$" tb-append r @ str-text tb-append
                "' is repeated (bound by a $( )* group); splice it inside $( ... )*" tb-append
                s tb-take str-text rw-error
            end
        end
        k v
    end
end

# A repetition's error, at its quotation.
[*, rec:Repeat, msg-addr:ptr | msg-len:int] -> [*]
word rep-fail
    let r:Repeat ma mn in
        r.at@ dup addr-place
        let q f p in
            f 0 == if ma mn fail-tok end
            dg-col q col-of ! dg-len 1 !
            f p file-line-of dg-line over !
            let ln in
                ma mn 0 0 f ln fail-at
            end
        end
    end
end noreturn

# A repetition's text: its parts once per value of the names
# bound to lists it uses, the separator between.
[* | rec:any] -> [*]
word rep-render
    list-make list-make -1 0
    let r:Repeat names:CtList reps:CtList count i in
        r.parts@ r.count@ names seg-names
        while i names.count@ < do
            names i list-at Value.payload@
            dup str-text 0 bind-find
            dup 0 != if
                dup Binding.value.kind@ 2 == if
                    Binding.value.payload@
                    count -1 == if
                        dup @ count!
                    end
                    dup @ count != if
                        r "$( ... )* repeats bindings of different lengths" rep-fail
                    end
                    reps rot rot list-push
                else
                    drop drop
                end
            else
                drop drop
            end
            1 i+!
        end
        reps.count@ 0 == if
            r "$( ... )* repeats nothing: it uses no binding from a repetition group" rep-fail
        end
        count r.min@ < if
            r "$( ... )+ needs at least one repetition" rep-fail
        end
        0
        let k in
            while k count < do
                k 0 > if
                    32 tb-byte
                    r.sep@ 0 >= if
                        r.sep@ tb-byte 32 tb-byte
                    end
                end
                ct-bind-n @ 0
                let obn j in
                    while j reps.count@ < do
                        reps j list-at val@
                        k list-at val@ bind-push
                        1 j+!
                    end
                    r.parts@ r.count@ segs-render
                    ct-bind-n obn !
                end
                1 k+!
            end
        end
    end
end

# The body compiled (once): its frame's cells, its number of
# operations, the operations.
[* | rec:CtBody] -> [* | code:ptr]
word ct-code
    let r:CtBody in
        r.code@ 0 == if
            # (its compile failed, the error told: the compile ends at the
            # error, not told again)
            r ct-failed? if dg-errs @ if dg-finish end end
            r ct-failed-add ct-ran-n 1 +!
            # (the code of a word from before an eval's text is in the eval's
            # memory: made again when the eval fails)
            r as int ev-ct-from @ < if r.code.addr ev-keep-cell end
            r cd-on @ if cd-compile else ct-compile end r.code!
            ct-failed-n ct-failed-n @ 1 - !
        end
        r.code@
    end
end

var ct-failed                   # the bodies being compiled, the innermost last (cells; an
var ct-failed-n                 # error that ended one leaves it there: a body that failed)

[* | rec:CtBody] -> [*]
word ct-failed-add
    ct-failed @ 0 == if "ct-failed" grow-table ct-failed swap ! end
    ct-failed @ ct-failed-n @ 8 * + swap !
    ct-failed-n ct-failed-n @ 1 + !
end

[* | rec:CtBody] -> [* | bool]
word ct-failed?
    ct-failed @ 0 == if drop 0 ret end
    ct-failed-n @
    let r k in
        0
        let i in
            while i k < do
                ct-failed @ i 8 * + @ r == if 1 ret end
                1 i+!
            end
        end
        0
    end
end

# The word's code to run at compile time.  Compiled from its text the
# first time, which runs the immediate words in it again: when the parser
# read it for the program already (which reads a word once), what they print
# then is dropped.
[* | entry:Entry] -> [* | code:ptr]
word ct-code-of
    dup Entry.ct@ ct-plain @
    let e:Entry r:CtBody pl in
        ct-plain e rm-plain? !
        r.code@ 0 == if e "getenv" std-word? if ct-getenv-code r.code! end end
        r.code@ 0 == e.label@ -1 != and mute-fd @ 0 == and if
            1 syscall.dup
            dup 0 >= if
                "/dev/null" drop 1 0 syscall.open
                dup 0 >= if
                    let sv nf in
                        nf 1 syscall.dup2 drop
                        nf syscall.close drop
                        mute-fd sv 1 + !
                        r ct-code
                        unmute
                    end
                    ct-plain pl !
                    ret
                end
                drop syscall.close drop
            else
                drop
            end
        end
        r ct-code
        ct-plain pl !
    end
end

var mute-fd                     # stdout's copy (+1) while what a word reread prints is dropped

# stdout back (see ct-code-of).
[*] -> [*]
word unmute
    mute-fd @ if
        mute-fd @ 1 - dup 1 syscall.dup2 drop syscall.close drop
        mute-fd 0 !
    end
end

# A body compiled (see ct-compile-body), with the control
# frames and labels of compile-time code in it its own.
[* | rec:CtBody] -> [* | code:ptr]
word ct-compile
    ct-target @ cgf-floor @ cg-labfloor @ cg-lfixfloor @ rw-off @ ct-cur-rec @ rw-snap @
    let r ot ocf olb olx orw ocr osn in
        ct-cur-rec r !
        r rw-for-record
        ct-target 1 !
        cgf-floor cgf-n @ !
        cg-labfloor cg-nlab @ ! cg-lfixfloor cg-nlfix @ !
        r ct-compile-body
        cgf-n @ cgf-floor @ > if
            "a block compile-time code opened is not closed" fail-tok
        end
        dup cg-resolve
        cg-nlab cg-labfloor @ ! cg-nlfix cg-lfixfloor @ !
        ct-target ot ! cgf-floor ocf !
        cg-labfloor olb ! cg-lfixfloor olx ! rw-off orw ! osn rw-in
        ct-cur-rec ocr !
    end
end

[* | CtBody] -> [* | ptr]
word ct-compile-body-read
    lex-keep
    cg-base @ cg-n @ cg-locfloor @ cg-slots @ cg-slot @ cg-params @
    cg-mdepth @ cg-mtop @ ctb-floor @
    cli-floor @
    let r:CtBody st ob ocn olf osl osn opa omd omt ocf ocl in
        # (the loops of the body around it hidden from it)
        cli-floor cli-n @ !
        cg-mdepth 0 ! cg-mtop 0 !
        ctb-floor ctb-n @ !
        cg-base cg-base @ cg-n @ CgOp.[] ! cg-n 0 !
        cg-locfloor cg-nloc @ ! cg-slots 0 ! cg-slot 0 !
        cg-params r.params@ !
        cur r.start@ ! src-end r.end@ ! lineno r.line@ ! file r.file@ !
        mfloor mdepth @ !
        ct-seq r sa-eof-check r.ends@ ct-expect
        cd-on @ if cd-point end
        # (a word's body ended before the end the look ahead took for its
        # last (ct-word-ahead-scan goes on past an end of no block): an end
        # after it is one at the top level, an error) (static-assert's: where
        # its body ended is noted, see sa-body-end)
        r.until@ -1 == if r sa-body-end else
            r.ends@ 0 == r.until@ 0 != and if r.until@ ct-stray-end end
        end
        7 0 cg-op
        cg-n @ CgOp.size * CgCode.ops.offset + ct-alloc
        dup cg-slots @ CgCode.cells!
        dup cg-n @ CgCode.count!
        cg-base @ over CgCode.ops.addr cg-n @ CgOp.size * copy-bytes
        cg-base ob ! cg-n ocn ! cg-locfloor olf ! cg-slots osl ! cg-slot osn !
        cg-params opa !
        cg-mdepth omd ! cg-mtop omt !
        ctb-n ctb-floor @ ! ctb-floor ocf !
        cli-n cli-floor @ ! cli-floor ocl !
        # (the body's text read: not the parser's tokens)
        st lex-back
    end
end

# The tokens up to limit, after a compile-time word's body: an end among
# them is the parser's error.
[* | limit:ptr] -> [*]
word ct-stray-end
    let lim in
        begin
            token
            tok-len @ 0 == tok @ lim >= or if ret end
            "end" tok= if
                ct-tb-n @
                let s in
                    # (outside the definition)
                    cur-def 0 !
                    "[parser-unexpected-end] unexpected 'end'" tb-append
                    s tok-line @ tok-column tok-len @ pattern-error-at
                end
            end
        again
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[* | CtBody] -> [* | ptr]
word ct-compile-body
    pl-off @ pl-off 1 ! >r ct-compile-body-read r> pl-off swap !
end
