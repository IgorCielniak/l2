# Of l2s.sl, the compiler, which imports this file in its place: events and their
# built-ins, definitions as values.

# ---- Events --------------------------------------------------------------
#
# An event is a map {event, timestamp_ns, payload}; a subscription a word
# run with each event whose name its pattern (* ? [...], as fnmatch's)
# matches, given its own copy of the event.

# An event's map, checked (the word's name in the error).
[*, addr:ptr | n:int] -> [* | map:CtMap]
word cpop-event
    let wa wn in
        cpop
        let k v in
            k 8 == if
                v "event" map-lookup if
                    drop 1 == if
                        v "payload" map-lookup if
                            drop 8 == if
                                v ret
                            end
                        else
                            drop drop
                        end
                    end
                else
                    drop drop
                end
            end
            ct-tb-n @
            let s in
                wa wn tb-append " expects an event map with 'event' and 'payload', got " tb-append
                k kind-text tb-append
                s tb-take str-text fail-tok
            end
        end
    end
end

# Events are off: the word's error, which says why (events-off 2: --no-events,
# which ct-event-set-enabled does not turn back on).
[*, word-addr:ptr | word-n:int] -> [*]
word ev-off-fail
    ct-tb-n @
    let wa wn s in
        "[event-bus-disabled] " tb-append wa wn tb-append ": events are disabled" tb-append
        events-off @ 2 == if " for this compilation (--no-events)" else " (ct-event-set-enabled)" end tb-append
        s tb-take str-text fail-tok
    end
end

[*] -> [*]
word b-event-set-enabled
    "ct-event-set-enabled expects an integer or boolean" 0 cpop-int-as
    events-off @ 2 == if
        if "ct-event-set-enabled" ev-off-fail end
        0 cpush-int ret
    end
    events-off @ not cpush-int 0 == events-off swap !
end

# A value and whether it was found (nil when not).
[*, kind:int, payload:any | bool] -> [*]
word cpush-int-after
    if
        cpush 1 cpush-int
    else
        drop drop 7 0 cpush 0 cpush-int
    end
end

# The time, in nanoseconds.
[*] -> [* | ns:any]
word now-ns
    asm-scr dup 0 swap syscall.clock_gettime drop
    dup @ 1000000000 * swap 8 + @ +
end

[*] -> [*]
word b-event-new
    cpop
    let k v in
        k 1 != or-if v StrRec.len@ 0 == end if
            k v "[ct-argument-invalid] event-new: event name must be a non-empty string" 0 type-fail
        end
        map-make
        dup "event" 1 v map-sput
        dup "payload" 8 map-make map-sput
        8 swap cpush
    end
end

[*] -> [*]
word b-event-payload-get
    cpop "event-payload-get" cpop-event >r map-key-check r>
    let kk kp m in
        m "payload" map-lookup drop nip
        kk kp map-find-value cpush-int-after
    end
end

[*, map:CtMap, kind:int | payload:any] -> [*, kind:int, payload:any | bool]
word map-find-value
    let m:CtMap kk kp in
        m kk kp map-find
        dup 0 < if
            drop 7 0 0 ret
        end
        m.vals@ swap list-at val@ 1
    end
end

[*] -> [*]
word b-event-payload-set
    cpop cpop "event-payload-set" cpop-event >r map-key-check r>
    let vk vp kk kp m in
        m "payload" map-lookup drop nip kk kp vk vp map-put
        8 m cpush
    end
end

# A subscription's handle ({event-subscription: number}).
[*] -> [* | handle:CtMap]
word sub-handle
    map-make dup "event-subscription" 0 sub-id @ map-sput
end

# The word a string names, as compile-time code of a file imported under
# an alias (or of a plugin) names it: ALIAS.NAME, when the word running is
# the copy's and that one is defined; else as it is.
[* | name:StrRec] -> [* | name:StrRec]
word own-ct-name
    let s in
        # (the word running: past the built-in's own frame)
        cs-n @
        let i in
            while i 0 > and-if i 1 - 8 * ct-cstack + @ 0x4000000000000000 band end do -1 i+! end
            i 0 == if s ret end
            i 1 - stack-frame-name
        end
        let a n in
            # (a private word: its unit's alias)
            a n ':' index_of_byte
            let k in
                k 0 > if
                    ns-nunits @ for
                        ns-units @ ns-nunits @ r@ - Unit.[]
                        let u:Unit in
                            u.text@ u.text_len@ a k s= if
                                u.alias_len@ if u.alias@ u.alias_len@ s own-ct-try dup if ret end drop end
                                s ret
                            end
                        end
                    end
                    s ret
                end
            end
            # (else the prefixes of its name)
            n
            let k in
                while k 1 > do
                    -1 k+!
                    a k + u8@ '.' == if a k s own-ct-try dup if ret end drop end
                end
            end
        end
        s
    end
end

# "A.NAME" when a definition has that name, else 0.
[*, a:ptr, n:int | name:StrRec] -> [* | name:StrRec|0]
word own-ct-try
    ct-tb-n @
    let a n s t in
        a n tb-append '.' tb-byte s str-text tb-append
        ct-tb t + ct-tb-n @ t - find-name if t tb-take ret end
        ct-tb-n t !
        0
    end
end

global sub-gen      # goes up when a subscription is made or ended

# A subscription.
[*, pattern:StrRec | handler:StrRec] -> [*]
word subscribe
    let p h in
        subs nsubs @ Subscription.[]
        sub-id sub-id @ 1 + !
        let sb:Subscription in sub-id @ sb.id! p sb.pattern! h sb.handler! 0 sb.owner! end
        nsubs nsubs @ 1 + !
        1 sub-gen+!
    end
end

[*] -> [*]
word b-event-subscribe
    cpop cpop cpop
    let ok ov hk hv pk pv in
        pk 1 != or-if pv StrRec.len@ 0 == end if
            "[ct-argument-invalid] ct-event-subscribe: pattern must be a non-empty string" fail-tok
        end
        hk 1 != or-if hv StrRec.len@ 0 == end if
            "ct-event-subscribe: handler must be a non-empty word name" fail-tok
        end
        ok 7 != ok 11 != and if
            ok ov "[ct-argument-type] ct-event-subscribe: owner must be nil or a DefinitionHandle" 0 type-fail
        end
        events-off @ if "ct-event-subscribe" ev-off-fail end
        ok 11 == and-if ov own-of @ -1 == end if
            "[definition-argument-invalid] ct-event-subscribe: the owner definition candidate is stale" fail-tok
        end
        pv hv own-ct-name subscribe
        # (an owner's: its handler runs while the owner is eligible)
        ok 11 == if subs nsubs @ 1 - Subscription.[] ov Subscription.owner! end
        8 sub-handle cpush
    end
end

[*] -> [*]
word b-event-unsubscribe
    cpop
    let k v in
        k 8 == if v "event-subscription" map-lookup else 0 0 0 end not if
            k v "ct-event-unsubscribe expects an EventSubscriptionHandle" 0 type-fail
        end
        nip
        let id in
            nsubs @ for
                subs nsubs @ r@ - Subscription.[]
                dup Subscription.id@ id == over Subscription.owner@ 1 != and if
                    1 as Entry Subscription.owner! 1 sub-gen+! 1 cpush-int ret
                end
                drop
            end
            0 cpush-int
        end
    end
end

[*] -> [*]
word b-event-emit
    cpop cpop
    let k v nk nv in
        nk 1 != or-if nv StrRec.len@ 0 == end if
            nk nv "[ct-argument-invalid] ct-event-emit: event name must be a non-empty string" 0 type-fail
        end
        k 7 == if
            8 k! map-make v!
        end
        k 8 != if
            k v "[ct-argument-type] ct-event-emit: payload must be a map or nil" 0 type-fail
        end
        events-off @ if "ct-event-emit" ev-off-fail end
        nv str-text v ev-publish
        1 cpush-int
    end
end

[*] -> [*]
word b-event-emit-object
    "ct-event-emit-object" cpop-event
    let m:CtMap in
        m.keys@ CtList.count@ for
            m.keys@ m.keys@ CtList.count@ r@ - list-at val@
            let k v in
                k 1 != or-if
                    v str-text "event" s= v str-text "payload" s= or v str-text "timestamp_ns" s= or not
                end if
                    "ct-event-emit-object: events have only event, timestamp_ns, and payload" fail-tok
                end
            end
        end
        m "timestamp_ns" map-lookup if
            drop 0 != if
                "ct-event-emit-object: timestamp_ns must be an integer" fail-tok
            end
        else
            drop drop
        end
        m "event" map-lookup drop nip
        dup @ 0 == if
            "ct-event-emit-object: event name must not be empty" fail-tok
        end
        events-off @ if "ct-event-emit-object" ev-off-fail end
        str-text m "payload" map-lookup drop nip ev-publish
        1 cpush-int
    end
end

[*] -> [* | p:ptr:rax]
inline :asm ev-sb { lea rax, [rel l2s_vars + 0xf88] } ;        # the handler running: its subscription
[*] -> [* | p:ptr:rax]
inline :asm ev-di { lea rax, [rel l2s_vars + 0xf90] } ;        # (0: none), dispatch index and event's
[*] -> [* | p:ptr:rax]
inline :asm ev-cna { lea rax, [rel l2s_vars + 0xf98] } ;       # name
[*] -> [* | p:ptr:rax]
inline :asm ev-cnn { lea rax, [rel l2s_vars + 0xfa0] } ;

[*] -> [* | p:ptr:rax]
inline :asm ev-excl-n { lea rax, [rel l2s_vars + 0xfa8] } ;    # the subscriptions a dispatch leaves out
[*] -> [* | p:ptr:rax]
inline :asm ev-excl { lea rax, [rel l2s_vars + 0x1000] } ;      # (their ids)

[*] -> [* | p:ptr:rax]
inline :asm ev-run-n { lea rax, [rel l2s_vars + 0x33a8] } ;    # the subscriptions whose handlers are running
[*] -> [* | p:ptr:rax]
inline :asm ev-run { lea rax, [rel l2s_vars + 0x33b0] } ;      # (their ids, 32 at most)

# The subscription's handler is running (it gets no ct.execute events of
# its own calls).
[* | sub:ptr] -> [* | bool]
word ev-running?
    @
    let id in
        ev-run-n @ for
            ev-run r@ 1 - 8 * + @ id == if 1 ret end
        end
        0
    end
end

# The subscription is left out.
[* | sub:ptr] -> [* | bool]
word ev-excluded?
    @
    let id in
        ev-excl-n @ for
            ev-excl r@ 1 - 8 * + @ id == if 1 ret end
        end
        0
    end
end

# An error an event handler raised while an error was
# dispatched: dispatched to the other handlers (once; a handler resuming
# it ends nothing), the chain of the error around it kept.
[*, addr:ptr, n:int, ca:ptr | cn:int] -> [*]
word ev-nested-dispatch
    rec-chain @ rec-attempt @ rec-chain-limit @ rec-started @ rec-diag @ rec-term @ rec-done @
    dg-col @ dg-len @ dg-line @ dg-emit @ dg-xa @ dg-xn @ dg-fa @ dg-fn @ dg-nostack @ dg-noctx @
    pend-n @ pend-term @ pend-n @ ct-alloc dg-pa @ dg-pn @ cur-def @ cur-mac @ cur-mac-n @
    nt-n @ dup ct-alloc hp-n @ dup ct-alloc
    let a n ca cn s1 s2 s3 s4 s5 s6 s7 c1 c2 c3 em xa1 xn1 fa1 fn1 ns1 nc1 pn pt pb pa1 pn1 cd1 cm1 cmn1 ntn ntb hpn hpb in
        pend-buf pb pn copy-bytes
        # (the notes and helps of the error's report, made already)
        nt-buf ntb ntn copy-bytes hp-buf hpb hpn copy-bytes
        ev-excl-n @ 32 < if
            ev-excl ev-excl-n @ 8 * + ev-sb @ Subscription.id@ !
            ev-excl-n ev-excl-n @ 1 + !
        end
        rec-chain 0 ! rec-started 0 ! rec-done 0 !
        a n ct-str
        dg-cats ca cn tab-find if 1 tab-field else 2drop "unclassified_error" end
        let m ka kn in
            m 3 ca cn ka kn recover drop
        end
        ev-excl-n @ 0 > if ev-excl-n ev-excl-n @ 1 - ! end
        rec-chain s1 ! rec-attempt s2 ! rec-chain-limit s3 ! rec-started s4 !
        rec-diag s5 ! rec-term s6 ! rec-done s7 !
        dg-col c1 ! dg-len c2 ! dg-line c3 ! dg-emit em !
        dg-xa xa1 ! dg-xn xn1 ! dg-fa fa1 ! dg-fn fn1 !
        dg-nostack ns1 ! dg-noctx nc1 !
        pb pend-buf pn copy-bytes pend-n pn ! pend-term pt !
        dg-pa pa1 ! dg-pn pn1 !
        cur-def cd1 ! cur-mac cm1 ! cur-mac-n cmn1 !
        ntb nt-buf ntn copy-bytes nt-n ntn ! hpb hp-buf hpn copy-bytes hp-n hpn !
    end
end

# The handler running, as an error names it.
[*] -> [* | map:CtMap]
word ev-context
    map-make map-make
    let m hd in
        m "event" 1 ev-cna @ ev-cnn @ ct-str map-sput
        hd "event-subscription" 0 ev-sb @ Subscription.id@ map-sput
        m "subscription" 8 hd map-sput
        m "dispatch-index" 0 ev-di @ map-sput
        m "handler" 1 ev-sb @ Subscription.handler@ map-sput
        m
    end
end

[*] -> [* | p:ptr:rax]
inline :asm ev-na { lea rax, [rel l2s_vars + 0x9e0] } ;        # the note of a handler's failure (text, length)
[*] -> [* | p:ptr:rax]
inline :asm ev-nn { lea rax, [rel l2s_vars + 0x9e8] } ;

# The note of the handler's failure, made.
[*, name-addr:ptr, name-n:int, sub:Subscription | index:int] -> [*]
word ev-fail-note
    ct-tb-n @
    let na nn sb:Subscription di s in
        "event '" tb-append na nn tb-append "', subscription " tb-append sb.id@ tb-dec
        ", dispatch index " tb-append di tb-dec ", handler '" tb-append
        sb.handler@ str-text tb-append "'" tb-append
        s tb-take str-text ev-nn swap ! ev-na swap !
    end
end

# A handler failed: at the token dispatched, with the
# note (and not the compile-time stack).
[*, msg-addr:ptr | msg-n:any] -> [*]
word ev-fail
    ev-na @ ev-nn @ dg-xn swap ! dg-xa swap !
    dg-nostack 1 !
    fail-at-dsp
end

global ev-map       # the event the handler running was given (0: none runs)

# ct-event-current [*] -> [* | event:any]: the event whose handler runs (nil: none).
[*] -> [*]
word b-event-current ev-map @ dup if 8 swap cpush else drop 7 0 cpush end end

# In compile-time code's thread block (ct-tries-at, core.sl's header): the
# innermost generator and finally part (the innermost try: TLS_HDR_CAPTURE).
const TLS_GEN 56
const TLS_FINALLY 12312

global ev-ran       # the handlers run so far (each may keep what it was given)

# ev-publish of a payload the compiler made for it alone: the memory from the
# map on is free again when no handler took the event (a stream of
# compile-time calls has millions).
[*, addr:ptr, n:int | payload:CtMap] -> [*]
word ev-publish-own
    ev-ran @
    let pl ran in pl ev-publish pl ran ev-spent end
end

# An event's payload, the last thing made in compile-time memory, is free
# again when no handler ran since ev-ran was that.
[*, payload:CtMap | ran:int] -> [*]
word ev-spent
    ev-ran @ == if ct-give-back else drop end
end

# The event published: each subscription whose pattern
# matches its name runs its handler with its own copy of it.
[*, addr:ptr, n:int | payload:CtMap] -> [*]
word ev-publish
    let na nn pl in
        ev-quiet? if
            ret
        end
        now-ns nsubs @ 0 0
        let ts n i di in
            na nn evs-takes? if na nn pl ts evs-write end
            while i n < do
                subs i Subscription.[]
                let sb:Subscription in
                    sb.owner@ dup 0 == swap dup 1 > if entry-eligible? else drop 0 end or and-if
                        sb.pattern@ str-text na nn 2swap glob_match?
                        sb ev-excluded? not and
                        nn 11 >= and-if na 11 "ct.execute." s= end if sb ev-running? not and end
                    end
                    if
                        1 di+!
                        ev-ran 1 +!
                        na nn sb di ev-fail-note
                        # (an error while it runs is the handler's: dispatched
                        # with the handler named)
                        ev-map @ ev-sb @ ev-di @ ev-cna @ ev-cnn @ ev-cx @
                        ev-sb sb ! ev-di di ! ev-cna na ! ev-cnn nn ! ev-cx cx-n @ !
                        sb.handler@ str-text find-name
                        let s0 s1 s2 s3 s4 s5 h in
                        ev-jb @ ev-jb 8 + @ ev-jb 16 + @ ev-jb 24 + @ ev-jb 32 + @ ev-jb-on @
                        ct-sp @ cs-n @ ct-calls @ ct-rp @ ct-lp @ ct-bind-n @ ct-save-n @ ev-run-n @
                        ct-floor @ ct-args @ ct-eb-base @ emit-direct @ ev-excl-n @
                        ct-tries-at dup if dup TLS_HDR_CAPTURE + @ over TLS_GEN + @ rot TLS_FINALLY + @ else 0 0 end
                        let j0 j1 j2 j3 j4 j5 xsp xcs xcl xrp xlp xbn xsn xrn xfl xar xeb xed xex xtr xgn xfi in
                        ev-jb-on 1 !
                        ev-jb-set if
                            # (its error resumed: the compile-time code it ran
                            # ends, the next handler runs)
                            ct-sp xsp ! cs-n xcs ! ct-calls xcl ! ct-rp xrp ! ct-lp xlp !
                            ct-bind-n xbn ! ct-save-n xsn ! ev-run-n xrn ! ct-floor xfl !
                            ct-args xar ! ct-eb-base xeb ! emit-direct xed ! ev-excl-n xex !
                            # (nor do its tries run any more)
                            ct-tries-at dup if
                                dup TLS_HDR_CAPTURE + xtr ! dup TLS_GEN + xgn ! TLS_FINALLY + xfi !
                            else drop end
                        else
                            h 0 == or-if h Entry.ct@ 0 == h Entry.asmtext@ 0 == and end
                            h if h Entry.kind@ 5 == h Entry.flags@ 3 band or or end
                            if
                                ct-tb-n @
                                let s in
                                    "[event-handler-failed] event handler '" tb-append sb.handler@ str-text tb-append
                                    "' failed: word '" tb-append sb.handler@ str-text tb-append
                                    h 0 == if
                                        "' is not defined"
                                    else
                                        h Entry.flags@ 1 band if "' is immediate" else "' is a macro or runtime-only" end
                                    end
                                    tb-append
                                    s tb-take str-text ev-fail
                                end
                            end
                            map-make
                            dup "event" 1 na nn ct-str map-sput
                            dup "timestamp_ns" 0 ts map-sput
                            dup "payload" 8 pl deep-copy map-sput
                            ev-map over !
                            ct-sp @ ev-run-n @
                            let ev depth rn in
                                8 ev cpush
                                rn 32 < if ev-run rn 8 * + sb.id@ ! ev-run-n rn 1 + ! end
                                h ct-call
                                ev-run-n rn !
                                ct-sp @ depth != if
                                    ct-tb-n @
                                    let s in
                                        "[event-handler-failed] event handler '" tb-append sb.handler@ str-text tb-append
                                        "' failed: stack effect must be 'event --', left " tb-append
                                        ct-sp @ depth - Value.size / tb-dec " value(s)" tb-append
                                        na nn sb di ev-fail-note
                                        s tb-take str-text ev-fail
                                    end
                                end
                            end
                        end
                        ev-jb j0 ! ev-jb 8 + j1 ! ev-jb 16 + j2 ! ev-jb 24 + j3 ! ev-jb 32 + j4 !
                        ev-jb-on j5 !
                        end
                            s0 ev-map! ev-sb s1 ! ev-di s2 ! ev-cna s3 ! ev-cnn s4 ! ev-cx s5 !
                        end
                    end
                end
                1 i+!
            end
        end
    end
end

# The file whose text the byte came from and its place
# there (through the texts the compiler and compile-time code made: a
# struct's at its name, an expansion's and an emitted token's where their
# bytes came from); 0 0 when it is in no file.
[* | addr:ptr] -> [*, file:File | addr:ptr]
word addr-place
    8
    let a k in
        while k 0 > do
            -1 k+!
            a in-cimp? if cimp-f @ a cimp-place ret end
            a addr-file dup if a ret end
            drop
            gen-at GenAt.at@ and-if a gen-at GenAt.start@ >= a gen-at GenAt.end@ < and end if
                gen-at GenAt.at@ in-cimp? if cimp-f @ gen-at GenAt.at@ cimp-place ret end
                gen-at GenAt.file@ gen-at GenAt.at@ ret
            end
            a ao-find dup if
                let r:Origin in
                    r.kind@ 0 == if
                        r.from@ TokenValue.at@ dup 0 == if drop 0 0 ret end
                        a!
                    else
                        r.from@ a r.at@ - + a!
                    end
                end
            else
                drop
                a pool >= a pool-free @ < and if
                    a xm-src
                    dup a == if drop 0 0 ret end
                    a!
                else
                    0 0 ret
                end
            end
        end
        0 0
    end
end

# token, or 0: the token compile-time code made whose text the bytes
# there were copied from (from its start), as addr-place follows them.
[* | addr:ptr] -> [* | token:TokenValue]
word addr-token
    8
    let a k in
        while k 0 > do
            -1 k+!
            a in-cimp? if 0 ret end
            a addr-file if 0 ret end
            gen-at GenAt.at@ and-if a gen-at GenAt.start@ >= a gen-at GenAt.end@ < and end if 0 ret end
            a ao-find dup if
                let r:Origin in
                    r.kind@ 0 == if r.from@ ret end
                    r.from@ a r.at@ - + a!
                end
            else
                drop
                a pool >= a pool-free @ < and if
                    a xm-src
                    dup a == if drop 0 ret end
                    a!
                else
                    0 ret
                end
            end
        end
        0
    end
end

# file-line-of's last answer (line-rec).
struct LinePlace
    field file File*
    field start ptr         # the file's text
    field at ptr            # the place
    field line int
end

# The '\n's in the text (16 bytes at a time).
[*, addr:ptr:rsi | n:int:rcx] -> [* | count:int:rax]
:asm count-lines {
    xor eax, eax
    sub rcx, 16
    jl .tail
    mov edx, 0x0a0a0a0a
    movd xmm1, edx
    pshufd xmm1, xmm1, 0
    pxor xmm3, xmm3
    pxor xmm4, xmm4        ; the count, in its two halves
.block:
    movdqu xmm0, [rsi]
    pcmpeqb xmm0, xmm1     ; (-1 for each)
    pxor xmm2, xmm2
    psubb xmm2, xmm0
    psadbw xmm2, xmm3
    paddq xmm4, xmm2
    add rsi, 16
    sub rcx, 16
    jge .block
    movq rax, xmm4
    psrldq xmm4, 8
    movq rdx, xmm4
    add rax, rdx
.tail:
    add rcx, 16
    jle .done
.byte:
    cmp byte [rsi], 10
    jne .no
    inc rax
.no:
    inc rsi
    dec rcx
    jnz .byte
.done:
}
;

# The line of the byte in the file's text (from 1).
[*, file:File | addr:ptr] -> [* | line:int]
word file-line-of
    line-rec @ 0 == if line-rec 32 zero-pages ! end
    line-rec @
    let f:File a r:LinePlace in
        # (counted from the last place asked for, when it is nearer than the
        # start of the same text)
        1 f.start@
        r.file@ f == r.start@ f.start@ == and r.at@ a <= r.at@ a - a f.start@ - < or and if 2drop r.line@ r.at@ end
        let l p in
            # (a place before the text: its first line)
            a p f.start@ min < if 1 ret end
            p a <= if l p a p - count-lines + else l a p a - count-lines - end l!
            a p!
            f r.file! f.start@ r.start! p r.at! l r.line!
            l
        end
    end
end

# word.compile.begin and compile published (a definition
# starts, its name the token): its name, kind and place.
[*, entry:Entry, addr:ptr | n:int] -> [*]
word publish-def
    let e:Entry ka kn in
        ev-quiet? e rs-again? or if
            ret
        end
        "word.compile.begin" ev-taken? "compile" ev-taken? or not if ret end
        # (where the name came from, when the compiler or compile-time code
        # made its text)
        file @ tok-line @ tok-src-column
        # (a token compile-time code injected: where it came from)
        0
        ao-tab @ if tok @ ao-find else 0 end
        dup and-if dup Origin.kind@ 0 == end if
            Origin.from@
            let v:TokenValue in
                v.file@ v.at@
                let f:File p in
                    f 0 != p 0 != and if
                        p f.start@ >= p f.end@ < and if
                            drop drop drop drop f f p file-line-of p col-of 1 - 1
                        end
                    end
                end
            end
        else
            drop
        end
        if 1 elif file @ if tok @ file @ File.start@ >= tok @ file @ File.end@ < and else 1 end not if
            tok @ addr-place
            let pf pa in
                pf if
                    drop drop drop pf pf pa file-line-of pa col-of 1 -
                end
            end
        end
        map-make map-make
        let lf:File ll lc pl loc in
            pl "name" 1 e.name@ e.name_len@ ct-str map-sput
            pl "kind" 1 ka kn ct-str map-sput
            ct-tb-n @
            let s in
                lf.path@ u8@ '/' != if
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
                lf.path@ lf.path_len@ tb-append
                loc "path" 1 s tb-take norm-path map-sput
            end
            loc "line" 0 ll map-sput
            loc "column" 0 lc map-sput
            pl "source_location" 8 loc map-sput
            pl "phase" 1 "begin" ct-str map-sput
            ev-ran @
            let ran in
                "word.compile.begin" pl ev-publish
                "compile" pl ev-publish
                pl ran ev-spent
            end
        end
    end
end

# The token's column on its line of the source, from 0 (one a
# macro's expansion gave: where its text is on the line it is read at, as
# a macro's argument is).
[*] -> [* | column:int]
word tok-src-column
    file @ File.start@ file @ File.end@
    let fs fe in
        tok @ fs >= tok @ fe < and if tok-column 1 - ret end
        # (the line's start)
        fs 1
        let p l in
            while l tok-line @ < and-if p fe < end do
                p u8@ '\n' == if 1 l+! end
                1 p+!
            end
            p
            let q in
                while q tok-len @ + fe <= and-if q u8@ '\n' != end do
                    q tok-len @ tok @ tok-len @ s=
                    q p == or-if q 1 - u8@ 33 < end and
                    q tok-len @ + dup fe < if u8@ 33 < else drop 1 end and if
                        q p - ret
                    end
                    1 q+!
                end
            end
        end
        tok-column 1 -
    end
end

# "on-event PATTERN" after a word's definition: the word, compile-only,
# runs with the events the pattern matches.
[*] -> [*]
word compile-on-event
    last-entry @
    let e:Entry in
        token
        tok-len @ 0 == "{" tok= or "where" tok= or if
            "[parser-directive-invalid] on-event requires an event pattern after the word definition" fail
        end
        e 0 == if
            "[parser-directive-invalid] suffix 'on-event' requires a preceding word definition" fail
        end
        e.flags@ 1 band if
            ct-tb-n @
            let s in
                "[definition-modifier-invalid] event listener '" tb-append e.name@ e.name_len@ tb-append
                "' must be compile-only" tb-append
                s tb-take str-text fail-tok
            end
        end
        on last-on @ ! e rc-drop
        nrefs last-nrefs @ !
        pushed -1 !
        6 e.kind!
        -1 e.label!
        e.flags@ 4 bor e.flags!
        # (--no-events names on-event, ct-event-set-enabled the subscription
        # it makes)
        events-off @ if events-off @ 2 == if "on-event" else "ct-event-subscribe" end ev-off-fail end
        tok @ tok-len @
        tok @ u8@ '"' == tok-len @ 2 >= and if
            # (a string literal: its text)
            swap 1 + swap 2 -
        end
        dup 0 == if
            "on-event requires a non-empty event pattern" fail-tok
        end
        ct-str e.name@ e.name_len@ ct-str subscribe
    end
end

# "emit-event NAME": the event published, its payload the name's origin.
[*] -> [*]
word compile-emit-event
    token
    tok-len @ 0 == if
        "[parser-directive-invalid] emit-event requires a non-empty event name" fail-tok
    end
    events-off @ if
        "[event-bus-disabled] emit-event: events are disabled" fail-tok
    end
    tok-value token-origin-map map-make
    let o pl in
        pl "source-origin" 8 o map-sput
        tok @ tok-len @
        tok @ u8@ '"' == tok-len @ 2 >= and if
            # (a string literal: its text)
            swap 1 + swap 2 -
        end
        dup 0 == if
            "emit-event requires a non-empty event name" fail-tok
        end
        pl ev-publish
    end
end

# The compile-time calls that may nest (ct-cstack has room for 4194304 and
# their places).
[*] -> [* | n:int]
word ct-max-depth
    opt-ctdepth @ dup 0 == if drop 1000 end 0x400000 min
end

# A word run by compile-time code: --ct-break's report before
# it, --ct-profile's time of it (not a macro's).
[* | entry:Entry] -> [*]
word ct-call
    let e:Entry in
        ct-breaks @ if e.name@ e.name_len@ ct-break-check end
        # (a call past --ct-max-depth fails before its begin event)
        e.flags@ 2 band 0 == e.kind@ 5 != and ct-exec-wanted? and ct-calls @ ct-max-depth < and if
            e.name@ e.name_len@ ct-exec-begin
            e ct-call-timed
            ct-exec-end
            ret
        end
        e ct-call-timed
    end
end

# The word run, its time counted in the time report's call tree (with
# --time-report, --ct-profile or --macro-profile).
[* | entry:Entry] -> [*]
word ct-call-timed
    tr @ if tr-ct-call ret end
    ct-call-body
end

# A macro's code (an expansion, not compile-time code of the program's).
[* | entry:Entry] -> [* | bool]
word tr-macro? dup Entry.flags@ 2 band 0 != swap Entry.kind@ is? [5 | 1] or end

# The word run by compile-time code, its time counted: in the call tree
# (under the source line's node when nothing runs, else under the word
# that called it), and, run by the parser, as the compile-time code's
# or a macro's time of the phase the compile is in.
[* | entry:Entry] -> [*]
word tr-ct-call
    tr @
    let e t:TimeState in
        t.cdepth@
        let d in
            1 t.busy+!
            d 0 == if tr-site else t.cstack@ d 1 - CallFrame.[] CallFrame.node@ end
            e tr-cct-child
            t.cstack@ d CallFrame.[]
            let nd:CallNode f:CallFrame in
                nd f.node! 0 f.calls! tr-tsc f.start!
                d 1 + t.cdepth!
                e ct-call-body
                tr-tsc f.start@ -
                let el in
                    d t.cdepth!
                    el nd.all+!
                    el f.calls@ - nd.self+!
                    1 nd.calls+!
                    d 0 > if
                        t.cstack@ d 1 - CallFrame.[]
                        let p:CallFrame in el p.calls+! end
                    else
                        t.at@
                        let n:TimeNode in
                            e tr-macro? if el n.macros+! else el n.ct+! end
                        end
                    end
                end
            end
            -1 t.busy+!
        end
    end
end

# The call tree's node of the word under the compile-time word running
# (else under the source line's node).
[* | entry:Entry] -> [* | node:CallNode]
word tr-site-node
    tr @ TimeState.cdepth@
    let e d in
        d 0 == if tr-site else tr @ TimeState.cstack@ d 1 - CallFrame.[] CallFrame.node@ end
        e tr-cct-child
    end
end

# A macro's expansion (its text made, or a constant's value) counted in
# the call tree, its longest one kept (CallNode.longest), and as the macros'
# time of the phase the compile is in (or the calls' time of the
# compile-time word expanding it).
[*, entry:Entry | ticks:int] -> [*]
word tr-macro-time
    let e el in
        e tr-site-node
        let nd:CallNode in
            el nd.self+!
            el nd.all+!
            1 nd.calls+!
            nd.longest@ el max nd.longest!
        end
        tr @ TimeState.cdepth@
        let d in
            d 0 > if
                tr @ TimeState.cstack@ d 1 - CallFrame.[] dup CallFrame.calls@ el + CallFrame.calls!
            else
                tr @ TimeState.at@ dup TimeNode.macros@ el + TimeNode.macros!
            end
        end
    end
end

# The tokens of a macro's expansion, counted in its node (CallNode.tokens,
# for --macro-profile).
[*, entry:Entry | n:int] -> [*]
word tr-macro-tokens
    let e n in
        tr @ if e tr-site-node dup CallNode.tokens@ n + CallNode.tokens! end
    end
end

# The ticks a microsecond takes (TimeState.rate), from the start to now.
[*] -> [*]
word tr-calibrate
    tr @
    let t:TimeState in
        tr-tsc t.tsc0@ - 1000 * now-ns t.clock0@ - 1 max /
        1 max t.rate!
    end
end

[* | ticks:int] -> [* | ns:int]
word tr-ns 1000 * tr @ TimeState.rate@ 1 max / end

# The call tree's time by word (a WordTime by entry: calls, the time in
# its own code and in all of it, a recursive call's not counted again), a new
# table.
[*] -> [* | table:WordTime]
word tr-agg
    nwords @ 1 + WordTime.size * tr-zalloc
    nwords @ 1 + 8 * tr-zalloc
    let tab act in
        tr @ TimeState.croot@ tab act tr-agg-node
        act hfree
        tab
    end
end

# The node's and its children's times added (active: by entry, the
# calls of it the walk is in).
[*, node:CallNode, table:WordTime | active:ptr] -> [*]
word tr-agg-node
    let nd:CallNode tab act in
        # (a struct's field word that only compile-time code runs is not in the
        # dictionary: its time is its callers')
        nd.entry@ dup dict < over dict nwords @ Entry.[] >= or if drop 0 end
        let e in
            e if
                e dict - Entry.size /
                let i in
                    tab i WordTime.[]
                    let r:WordTime in
                        r dup WordTime.calls@ nd.calls@ + WordTime.calls!
                        nd.self@ r.self+!
                        act i 8 * + @ 0 == if nd.all@ r.all+! end
                    end
                    act i 8 * + dup @ 1 + !
                end
            end
            nd.child@
            let c:CallNode in
                while c do
                    c tab act tr-agg-node
                    c.next@ c!
                end
            end
            e if act e dict - Entry.size / 8 * + dup @ 1 - ! end
        end
    end
end

# A row of --ct-profile's report (ctp-tab).
struct ProfRow
    field name ptr
    field name_len int
    field calls int
    field ns int
end

# --ct-profile's rows (ctp-tab: name, calls, ns) of the call tree's words
# (not the macros').
[*] -> [*]
word tr-ct-rows
    tr-calibrate
    tr-agg
    let tab in
        ctp-tab @ 0 == if "ctp-tab" grow-table ctp-tab swap ! end
        ctp-n 0 !
        nwords @ for
            nwords @ r@ -
            let i in
                tab i WordTime.[]
                dict i Entry.[]
                let r:WordTime e:Entry in
                    r.calls@ 0 > e tr-macro? not and if
                        ctp-tab @ ctp-n @ ProfRow.[]
                        let p:ProfRow in
                            e.name@ p.name! e.name_len@ p.name_len! r.calls@ p.calls! r.all@ tr-ns p.ns!
                        end
                        ctp-n ctp-n @ 1 + !
                    end
                end
            end
        end
        tab hfree
    end
end

[*] -> [* | p:ptr:rax]
inline :asm ct-reread { lea rax, [rel l2s_vars + 0x1708] } ;    # a word's body read again to run it
[*] -> [* | p:ptr:rax]
inline :asm xa-tab { lea rax, [rel l2s_vars + 0x1718] } ;       # the macro expansions under way
[*] -> [* | p:ptr:rax]
inline :asm xa-n { lea rax, [rel l2s_vars + 0x1720] } ;
[*] -> [* | p:ptr:rax]
inline :asm pp-empty { lea rax, [rel l2s_vars + 0x17a0] } ;     # the root file has an import with no
                                        # target
[*] -> [* | p:ptr:rax]
inline :asm rs-sb { lea rax, [rel l2s_vars + 0x17a8] } ;        # the entry whose body rs-check reads
[*] -> [* | p:ptr:rax]
inline :asm pe-a { lea rax, [rel l2s_vars + 0x1798] } ;         # the end of the error's place (0: its
                                        # length's)
[*] -> [* | p:ptr:rax]
inline :asm cb-only { lea rax, [rel l2s_vars + 0x1790] } ;      # a callback's signature only read
[*] -> [* | p:AsmName:rax]
inline :asm asm-nt { lea rax, [rel l2s_vars + 0x1778] } ;       # an :asm definition's name token
[*] -> [* | p:ptr:rax]
inline :asm parse-done { lea rax, [rel l2s_vars + 0x1748] } ;   # the input read (the program emitted)
[*] -> [* | p:ptr:rax]
inline :asm pd-tok { lea rax, [rel l2s_vars + 0x1750] } ;       # its last token: addr, length, line, file
[*] -> [* | p:ptr:rax]
inline :asm rg-tab { lea rax, [rel l2s_vars + 0x1738] } ;       # definitions registered while others
[*] -> [* | p:ptr:rax]
inline :asm rg-n { lea rax, [rel l2s_vars + 0x1740] } ;         # were read: (entry, the other)
[*] -> [* | p:ptr:rax]
inline :asm ev-cx { lea rax, [rel l2s_vars + 0x1730] } ;        # the words compile-time code ran when
                                        # the event handler running began
[*] -> [* | p:ptr:rax]
inline :asm pl-op { lea rax, [rel l2s_vars + 0x1728] } ;        # the error reported is at an op of
                                        # compile-time code
[*] -> [* | p:ptr:rax]
inline :asm hk-frame { lea rax, [rel l2s_vars + 0x1710] } ;     # the expansion frame of a token hook
                                        # running (0: none)

global ct-exec-gen      # the subscriptions ct-exec-sub is of
global ct-exec-sub

# ct.execute.begin or ct.execute.end has a taker.
[*] -> [* | bool]
word ct-exec-wanted?
    ev-quiet? if 0 ret end
    # (not while compile-time code reads a word again: its rewrites' code
    # ran when the parser read it)
    ct-reread @ if 0 ret end
    "ct.execute.begin" evs-takes? "ct.execute.end" evs-takes? or if 1 ret end
    # (asked at each built-in run: looked for once for the same subscriptions)
    nsubs @ 32 shl sub-gen @ + ct-exec-gen @ != if
        nsubs @ 32 shl sub-gen @ + ct-exec-gen! ct-exec-sub? ct-exec-sub!
    end
    ct-exec-sub @
end

# A subscription takes ct.execute.begin or ct.execute.end.
[*] -> [* | bool]
word ct-exec-sub?
    # (the let outside the loop: its frame, dropped at a ret, takes the
    # loop's counter with it)
    0
    let sb:Subscription in
        nsubs @ for
            subs nsubs @ r@ - Subscription.[] sb!
            sb.owner@ 1 != if
                sb.pattern@ str-text "ct.execute.begin" 2swap glob_match?
                sb.pattern@ str-text "ct.execute.end" 2swap glob_match? or
                if 1 ret end
            end
        end
        0
    end
end

# ct.execute.begin {word, runtime_mode} of a word compile-time
# code runs; its end is to come (the frames' depth before it).
[*, a:ptr | n:int] -> [* | depth:int]
word ct-exec-begin
    let a n in
        map-make
        let pl in
            pl "word" 1 a n ct-str map-sput
            pl "runtime_mode" 0 cx-rt @ map-sput
            "ct.execute.begin" pl ev-publish-own
        end
        cx-tab @ 0 == if "cx-tab" grow-table cx-tab swap ! end
        cx-n @
        cx-tab @ over CtRun.[]
        let f:CtRun in a f.name! n f.name_len! now-ns f.start! end
        cx-n cx-n @ 1 + !
    end
end

# ct.execute.end {word, runtime_mode, duration_ns} of the word
# begun at depth, unless an error published it.
[* | depth:int] -> [*]
word ct-exec-end
    let d in
        cx-n @ d > if
            cx-n d !
            cx-tab @ d CtRun.[] ct-exec-end-of
        end
    end
end

[* | frame:CtRun] -> [*]
word ct-exec-end-of
    let f:CtRun in
        map-make
        let pl in
            pl "word" 1 f.name@ f.name_len@ ct-str map-sput
            pl "runtime_mode" 0 cx-rt @ map-sput
            pl "duration_ns" 0 now-ns f.start@ - map-sput
            "ct.execute.end" pl ev-publish-own
        end
    end
end

# An error unwound the words compile-time code runs: their ends,
# innermost first, before it is dispatched; kept to begin again.
[*] -> [*]
word ct-exec-unwind
    # (an event handler's error: its own words, dispatched with the code that
    # published the event running)
    ev-sb @ if ev-cx @ else 0 end
    let fl in
        cx-n @ fl > if
            cx-sv @ 0 == if "cx-sv" grow-table cx-sv swap ! end
            cx-tab @ fl CtRun.[] cx-sv @ cx-n @ fl - CtRun.size * copy-bytes
            cx-sv-n cx-n @ fl - !
            while cx-n @ fl > do
                cx-n cx-n @ 1 - !
                cx-tab @ cx-n @ CtRun.[] ct-exec-end-of
            end
        end
    end
end

# A handler resumed where the error was: the words it unwound begin
# again, outermost first (from the restore point).
[*] -> [*]
word ct-exec-rebegin
    cx-sv-n @ 0 == if ret end
    cx-sv-n @ for
        cx-sv @ cx-sv-n @ r@ - CtRun.[]
        dup CtRun.name@ swap CtRun.name_len@ ct-exec-begin drop
    end
    cx-sv-n 0 !
end

# compile.recovery.end
# {diagnostic, recovery, outcome[, terminal-diagnostic]}.
[*, outcome-a:ptr, outcome-n:int, terminal:CtMap, attempt:any | limit:any] -> [*]
word rec-end-publish
    let oa on t at lim in
        map-make
        let pl in
            pl "diagnostic" 8 rec-diag @ map-sput
            map-make
            let rm in
                rm "attempt" 0 at map-sput
                rm "limit" 0 lim map-sput
                pl "recovery" 8 rm map-sput
            end
            pl "outcome" 1 oa on ct-str map-sput
            t if pl "terminal-diagnostic" 8 t map-sput end
            "compile.recovery.end" pl ev-publish
        end
        rec-started 0 !
    end
end

# A top-level form begins (a restore point): after a handler resumed, the
# retried form went through: the chain succeeded.
[*] -> [*]
word rec-mark
    rec-endp @ if
        rec-endp 0 !
        "success" 0 rec-end-att @ rec-end-lim @ rec-end-publish
        ret
    end
    rec-chain @ 1 == rec-started @ and if
        rec-retrying @ if
            "success" 0 rec-attempt @ rec-chain-limit @ rec-end-publish
            rec-chain 0 !
        else
            rec-retrying 1 !
        end
    end
end

# A built-in run on a fast path, without ct.execute events (the stack words,
# the plain list and map words), or an operator no definition gives (no events
# either).
[*, a:ptr | n:int] -> [* | bool]
word ct-exec-quiet?
    let a n in
        a n "dup" s= a n "drop" s= or a n "swap" s= or a n "over" s= or
        a n "rot" s= or a n "-rot" s= or a n "nip" s= or a n "tuck" s= or
        a n "2dup" s= or a n "2drop" s= or a n "nil" s= or a n "nil?" s= or
        if 1 ret end
        n 5 > and-if a 5 "list-" s= end if
            a 5 + n 5 -
            let b m in
                b m "new" s= b m "clone" s= or b m "deep-clone" s= or b m "append" s= or
                b m "pop" s= or b m "pop-front" s= or b m "peek-front" s= or
                b m "push-front" s= or b m "reverse" s= or b m "length" s= or
                b m "empty?" s= or b m "get" s= or b m "set" s= or b m "clear" s= or
                b m "extend" s= or b m "last" s= or b m "insert" s= or b m "remove" s= or
                b m "slice" s= or b m "find" s= or b m "contains?" s= or
                if 1 ret end
            end
        end
        n 4 > and-if a 4 "map-" s= end if
            a 4 + n 4 -
            let b m in
                b m "new" s= b m "set" s= or b m "get" s= or b m "has?" s= or
                b m "delete" s= or b m "clear" s= or b m "length" s= or b m "empty?" s= or
                b m "keys" s= or b m "values" s= or b m "clone" s= or b m "merge" s= or
                if 1 ret end
            end
        end
        a n "+" s= a n "-" s= or a n "*" s= or a n "/" s= or a n "%" s= or
        a n "==" s= or a n "!=" s= or a n "<" s= or a n "<=" s= or a n ">" s= or
        a n ">=" s= or a n "not" s= or a n "pick" s= or a n ">r" s= or a n "r>" s= or
        a n "r@" s= or a n "rdrop" s= or a n "rpick" s= or a n "rswap" s= or
        if a n find-name 0 == ret end
        0
    end
end

# --ct-break NAME: when the word (or built-in) is one, the stack
# and the calls.
[*, a:ptr | n:int] -> [*]
word ct-break-check
    let ea en in
        0
        ct-breaks @ CtList.count@ for
            ct-breaks @ ct-breaks @ CtList.count@ r@ - list-text ea en s= or
        end
        not if ret end
        ct-tb-n @
        let s in
            "[ct-break] " tb-append ea en tb-append ": stack [" tb-append
            ct-sp @ ct-stack - Value.size /
            let nv in
                nv for
                    nv r@ -
                    let i in
                        i if ' ' tb-byte end
                        ct-stack as Value i Value.[]
                        let v:Value in
                            v.kind@ 0 == if v.payload@ tb-dec else
                            v.kind@ 1 == if '"' tb-byte v.payload@ str-text tb-append '"' tb-byte else
                                "<value>" tb-append
                            end end
                        end
                    end
                end
            end
            "] calls " tb-append
            cs-n @ for
                cs-n @ r@ - 8 * ct-cstack + @
                let f:Entry in
                    f 1 62 shl band 0 == if f.name@ f.name_len@ tb-append " -> " tb-append end
                end
            end
            ea en tb-append '\n' tb-byte
            2 ct-tb s + ct-tb-n @ s - write-all
            ct-tb-n s !
        end
    end
end

# Spaces to pad k characters to w columns.
[*, k:int | w:int] -> [*]
word tb-pad
    let k w in
        w k - 0 max for ' ' tb-byte end
    end
end

# --ct-profile's report, a view of the time report's call tree: the 50
# words with the most time (their calls included).
[*] -> [*]
word ctp-report
    ctp-on @ 0 == if ret end
    tr-ct-rows
    # (sorted: time down, then the name)
    ctp-n @ for
        ctp-n @ r@ -
        let i in
            i 1 + ctp-n @ < if
                ctp-n @ i - 1 - for
                    ctp-n @ r@ -
                    let j in
                        ctp-tab @ i ProfRow.[] ctp-tab @ j ProfRow.[]
                        let a:ProfRow b:ProfRow in
                            b.ns@ a.ns@ >
                            b.ns@ a.ns@ == b.name@ b.name_len@ a.name@ a.name_len@ strcmp 0 < and or
                            if
                                4 for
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
        "[ct-profile] compile-time words by total time (calls included)\n" tb-append
        "     calls     total ms  word\n" tb-append
        ctp-n @ 50 min
        let rows in
            rows for
                ctp-tab @ rows r@ - ProfRow.[]
                let r:ProfRow in
                    r.calls@ dup dec-len 10 tb-pad tb-dec ' ' tb-byte
                    r.ns@ 1000 div_round
                    dup 1000 / dec-len 4 + 12 tb-pad
                    3 tb-fixed
                    "  " tb-append r.name@ r.name_len@ tb-append '\n' tb-byte
                end
            end
        end
        ctp-to @
        let to in
            to 0 == if 2 else
            to dup strlen "stderr" s= if 2 else
            to dup strlen "stdout" s= if 1 else
                to 0x241 420 syscall.open dup 0 < if drop 2 end
            end end end
            dup ct-tb s + ct-tb-n @ s - write-all
            dup 2 > if syscall.close drop else drop end
        end
        ct-tb-n s !
    end
end

# An input of an effect ("addr:ptr") is of that kind.
[*, item-addr:ptr, item-n:int, kind-addr:ptr | kind-n:int] -> [* | bool]
word ct-str-kind?
    let a n ka kn in
        a n fx-trim
        let b m in
            b m ':' index_of_byte
            let c in
                c 0 < if 0 else b c + 1 + m c - 1 - fx-trim ka kn s= end
            end
        end
    end
end

# The inputs its effect gives as a string's two cells (addr:ptr, len:int, or s:str):
# bit i + 1 for the length being the i-th cell from the top; bit 0 is always
# set (0 is: not read yet).
[* | entry:Entry] -> [* | pairs:int]
word ct-str-pairs
    # (a word of a struct's field made for it, no definition: none)
    dup dict >= over nwords @ Entry.size * dict + < and not if drop 1 ret end
    fx-read
    fx-ok @ fx-ina @ 0 != and not if 1 ret end
    fx-ina @ fx-inn @ ct-side-pairs
end

# The same of a side of an effect.
[*, side:ptr | len:int] -> [* | pairs:int]
word ct-side-pairs
    # (from the last one back: the end of the item, whether the one above
    # it is an int, its number)
    let a n in
        n n 0 0 1
        let i e above k pairs in
            while i 0 >= k 60 < and do
                i 0 == or-if a i + 1 - u8@ is? [',' | '|'] end if
                    a i + e i -
                    let b m in
                        above b m "ptr" ct-str-kind? and if pairs 1 k shl bor pairs! end
                        b m "int" ct-str-kind? above!
                        # (s:str, or str alone, is both)
                        b m "str" ct-str-kind? or-if b m fx-trim "str" s= end if 1 k+! pairs 1 k shl bor pairs! end
                    end
                    i 1 - e! 1 k+!
                end
                -1 i+!
            end
            pairs
        end
    end
end

# The word named, one of the program's or the library's, gets a string from
# compile-time code as its two cells.
[*, addr:ptr | n:int] -> [* | bool]
word ct-takes-str?
    fx-entry
    let e:Entry in
        e 0 == if 0 ret end
        e.flags@ 5 band if 0 ret end
        # (an :asm word works on cells whatever its effect says)
        e ad-rec dup if
            AsmDecl.decl@ str-text let a n in a n ":ptr:" has-text? a n ":int:" has-text? and ret end
        end drop
        e ct-str-pairs 1 !=
    end
end

# The code has the word CT in it: it tells compile-time code from a program
# itself (as meta.sl's meta-runtime-get-source, whose name is one value here).
[* | code:CgCode] -> [* | bool]
word ct-asks-ct?
    let cd:CgCode in
        cd.count@ for i in
            i cd.ops[] CgOp.op@ 28 == if 1 ret end
        end
        0
    end
end

# A word of the program or the library is called from compile-time code:
# a string where its effect has an address and a length, or a str, is given as the two
# (the word works on cells, as in a program).  The compiler's own words and
# those for compile-time code only take values as they are, and so does one
# that asks CT.
[*, entry:Entry | code:CgCode] -> [*]
word ct-str-args
    let e:Entry cd in
        e.flags@ 7 band e.kind@ 5 == or ct-rtstr @ or if ret end
        e.ct@ CtBody.strs@ 1 == if ret end
        ct-sp @ Value.size - 0
        let v:Value k in
            # (no string near the top: nothing to do)
            while v ct-floor @ >= k 8 < and and-if v.kind@ 1 != end do
                v Value.size - v! 1 k+!
            end
            v ct-floor @ < k 8 == or if ret end
        end
        e.ct@ CtBody.strs@ 0 == if e.ct@ cd ct-asks-ct? if 1 else e ct-str-pairs end CtBody.strs! end
        e.ct@ CtBody.strs@ 1 shr ct-spread
    end
end

# What such a word leaves as a str where it is one value (a literal) is the two cells too.
[*, entry:Entry | code:CgCode] -> [*]
word ct-str-results
    let e:Entry cd in
        e.flags@ 7 band e.kind@ 5 == or ct-rtstr @ or if ret end
        e.ct@ CtBody.gives@ 1 == if ret end
        ct-sp @ Value.size - 0
        let v:Value k in
            while v ct-floor @ >= k 4 < and and-if v.kind@ 1 != end do v Value.size - v! 1 k+! end
            v ct-floor @ < k 4 == or if ret end
        end
        e.ct@ CtBody.gives@ 0 == if
            e.ct@
            cd ct-asks-ct? or-if e dict >= e nwords @ Entry.size * dict + < and not end if 1
            elif e fx-read fx-ok @ fx-outa @ 0 != and if fx-outa @ fx-outn @ ct-side-pairs
            else 1 end
            CtBody.gives!
        end
        e.ct@ CtBody.gives@ 1 shr ct-spread
    end
end

# The strings among the values on top made their two cells: bit i of pairs is for the
# i-th cell from the top being a string's length, where the string may be instead.
[* | pairs:int] -> [*]
word ct-spread
    ct-sp @ Value.size -
    let pairs v:Value in
        while pairs v ct-floor @ >= and do
            pairs 1 band v.kind@ 1 == and if
                v ct-str-spread
                pairs 2 shr pairs!
            else
                pairs 1 shr pairs!
            end
            v Value.size - v!
        end
    end
end

# The string at that place of the stack made its address and, above it,
# its length.
[* | v:Value] -> [*]
word ct-str-spread
    0 0 cpush
    let v:Value in
        v Value.size + v Value.size 2 * + swap ct-sp @ v - Value.size 2 * - memmove
        v.payload@ str-text
        let a n in
            v 0 a val-put
            v Value.size + 0 n val-put
        end
    end
end

[* | Entry] -> [*]
word ct-call-body
    kept-n kept-n @ 1 + ! ct-ran-n 1 +!
    let e:Entry in
        e.ct@ 0 == if
            e.asmtext@ if
                e ct-wp-call? if ret end
                e asm-run ret
            end
            e.kind@ 7 == if
                e extern-run ret
            end
            "cannot run at compile time" e.name@ e.name_len@ file @ tok-line @ fail-at
        end
        ct-calls @ ct-max-depth >= if
            ct-tb-n @
            let s in
                "[ct-recursion-limit] compile-time recursion is too deep: " tb-append ct-max-depth tb-dec
                " nested calls, the last of '" tb-append
                e.name@ e.name_len@ tb-append "' (--ct-max-depth raises the limit)" tb-append
                dg-nostack 1 !
                s tb-take str-text 0 0 file @ tok-line @ fail-at
            end
        end
        # (a macro's code: an expansion)
        e.flags@ 2 band e.kind@ 5 == or if e exp-spend end
        cs-n @ 8 * ct-cstack + dup e !
        # (and the place it is called at, for ct-throw-fail)
        0x2000000 + ct-op-loc @ !
        cs-n cs-n @ 1 + !
        # (what it appends to the output's data: a piece)
        ct-calls @ ct-tbase @ == if data-run 1 +! end
        ct-calls ct-calls @ 1 + !
        # (what runs while it is read, immediate words, is the compiler's:
        # its strings are values, in the REPL too)
        e.ct@ CtBody.code@ dup 0 == if
            drop
            ct-rtstr @ ct-reread @ ct-rtstr 0 ! ct-reread 1 !
            e ct-code-of -rot ct-reread swap ! ct-rtstr swap !
        end
        ct-lp @ ct-rp @ ct-bind-n @ ct-save-n @
        let cd fp rp bn sn in
            e cd ct-str-args
            ct-lp fp cd CgCode.cells@ Value.size * + !
            cd fp 0 ct-run
            e cd ct-str-results
            # (--check-rstack, a word run at compile time returns with the
            # return stack as it found it) (what its R: effect says it leaves
            # stays; one written with `...` is not checked)
            opt-rs @ ct-rp @ rp != or
            # (a word of a struct's field made for it, no definition: none)
            and-if e dict >= e nwords @ Entry.size * dict + < and end if e fx-rdecl else fx-rok 0 ! end
            fx-rok @ fx-rkn @ and if fx-rout @ fx-rin @ - Value.size * else 0 end
            let rk in
                opt-rs @ and-if
                    fx-rok @ fx-rkn @ not and if 0 else ct-rp @ rp rk + != end
                end if
                    ct-rp @ rp rk + - Value.size /
                    ct-tb-n @
                    let ch s in
                        "[ct-rstack-unbalanced] return stack changed by word '" tb-append e.name@ e.name_len@ tb-append "' (" tb-append
                        ch 0 > if "+" tb-append end
                        ch tb-dec " cells): it " tb-append
                        ch 0 > if "leaves cells on" else "removes its caller's cells from" end tb-append
                        " the return stack" tb-append
                        s tb-take str-text 0 0 file @ tok-line @ fail-at
                    end
                end
                ct-lp fp ! ct-rp rp rk + !
            end
            ct-bind-n bn ! ct-save-n sn !
        end
        ct-calls ct-calls @ 1 - !
        cs-n cs-n @ 1 - !
    end
end

# The text emitted since from, read next.
[* | from:int] -> [*]
word ct-flush
    let s in
        ct-eb-n @ s > if
            pl-top @ if pos-settle end
            ct-eb s + ct-eb-n @ s - ct-str
            s ct-eb-n @ 2 pick str-text drop eo-read
            ct-eb-n s !
            str-text over + mt-on @ if 2dup mt-note end
            # (a macro's output: its region)
            xr-pend @ if 2dup xr-pend @ xr-ta @ xr-tn @ xr-macro xr-pend 0 ! end
            over s xp-commit
            push-input
        end
    end
end

# The word run where the parser is (a macro with its
# arguments), on a stack of its own; what it emits is read next.
[*, entry:Entry | args:any] -> [*]
word ct-invoke
    ct-floor @ ct-sp @ ct-eb-base @ ct-args @ emit-direct @ xm-ct @ xm-ta @ xm-tn @ xm-t0 @
    ct-keep-out @ xr-ct @ xr-ta @ xr-tn @
    xm-ct 0 ! ct-keep-out 0 ! xr-ct 0 !
    let e:Entry args ofl osp oeb oargs odir xe xa xn xt keep re ra rn in
        emit-direct next-direct @ ! next-direct 0 !
        ct-floor ct-sp @ ct-given @ Value.size * - ! ct-given 0 !
        ct-args args !
        ct-eb-base ct-eb-n @ !
        xa-n @
        xe e == if e xa xn xa-push end
        # (--preview: the stack the word leaves, for its event)
        pv-snap @ pv-snap 0 !
        e ct-call
        pl-top @ if emit-direct @ not if pos-settle end end
        dup if pv-stack pv-after swap ! end
        pv-snap swap !
        xa-n swap !
        # (a macro run by a running macro's body: what it emitted is that
        # one's output, told where it is)
        keep xe e == and if
            e xa xn ct-eb ct-eb-base @ + ct-eb ct-eb-n @ + xt macro-event
        end
        keep re e == and if
            ct-eb-base @ ct-eb-n @ e ra rn -1 0 xp-add
        end
        # (a macro's output: its definitions have no source)
        mt-on @ mt-on e.flags@ 2 band !
        let om in
        keep not if
            xe e == if
                # (macro.expansion: the tokens it emitted)
                ct-eb-base @
                let s in
                    ct-eb-n @ s > if
                        ct-eb s + ct-eb-n @ s - ct-str
                        s ct-eb-n @ 2 pick str-text drop eo-read
                        ct-eb-n s !
                        str-text over +
                        let a en in
                            e xa xn a en xt macro-event
                            mt-on @ if a en mt-note end
                            re e == if a en e ra rn xr-macro end
                            a s xp-commit
                            a en push-input
                        end
                    else
                        e xa xn 0 0 xt macro-event
                    end
                end
            else
                re e == if xr-pend e ! xr-ta ra ! xr-tn rn ! end
                ct-eb-base @ ct-flush
                xr-pend 0 !
            end
        end
        mt-on om !
        end
        ct-sp osp ! ct-floor ofl ! ct-args oargs ! ct-eb-base oeb !
        emit-direct odir !
    end
end

# What compile-time code emitted, read before what it reads of the
# input, when it runs for compile-time (an immediate word's or a macro's
# is read after it).
[*] -> [*]
word flush-direct
    emit-direct @ if
        ct-eb-base @ ct-flush
    end
end

# A macro of code: its arguments (a token, or a quotation as
# Syntax) and its body run.
[* | entry:Entry] -> [*]
word ct-expand-macro
    macro-rt-check
    let e:Entry in
        # (expanded: kept after the parse)
        e.flags@ 0x80000 bor e.flags!
        e.body_x@ Names.count@ 1 + Value.size * ct-alloc tok @ tok-len @
        let args ta tn in
            e.body_x@ Names.count@ for
                token
                tok-len @ 0 == if
                    "missing macro argument" fail
                end
                args as Value e.body_x@ Names.count@ r@ - Value.[]
                tok @ u8@ '`' == and-if bq-tok? end if
                    # (its tokens' origins: the source's text)
                    tok @ 1 + tok-len @ 2 - ct-str
                    o-init so-obn @
                    let r b in
                        0 1 tok @ 1 + tok-len @ 2 - ob-add
                        r b ob-take
                        4 r val-put
                    end
                else
                    3 tok-value val-put
                end
            end
            e ctx-push
            xm-want? if
                xm-ct e ! xm-ta ta ! xm-tn tn ! xm-t0 now-ns !
            end
            xr-ct e ! xr-ta ta ! xr-tn tn !
            mdepth @
            let md in
                e args ct-invoke
                mdepth @ md != if e ta pm-frame end
            end
            nctx nctx @ 1 - !
        end
    end
end

# A macro named in a macro's body, run when the body runs: its arguments read
# from the input then, and what it gives added to the running macro's output.
[* | entry:Entry] -> [*]
word macro-run
    dup Entry.kind@ 5 == if
        tok @ tok-len @ rot
        dup macro-text
        let ta tn d s e in
            # (its region in the running macro's output, a copy of its text)
            ct-eb-n @ dup e s - + d ta tn -2 s xp-add
            s ct-eb ct-eb-n @ + e s - copy-bytes
            ct-eb-n ct-eb-n @ e s - + !
            ct-eb ct-eb-n @ + '\n' u8!
            ct-eb-n ct-eb-n @ 1 + !
        end
        ret
    end
    ct-keep-out 1 !
    ct-expand-macro
end

# The words of the compiler's dictionary: a definition of each at the
# entry e (Entry.ct: its body's record).
# The body's place, as the token after the name starts it.
[* | entry:Entry] -> [*]
word ct-record cur @ lineno @ ct-record-at end

[*, entry:Entry, start:ptr | line:int] -> [*]
word ct-record-at
    CtBody.size ct-alloc
    let e:Entry s l r:CtBody in
        rw-epoch @ r.epoch!
        0 r.until! 0 r.strs!
        s r.start!
        src-end @ r.end!
        l r.line!
        file @ r.file!
        r e.ct!
    end
end

global wa-text      # where the modifiers were looked for: from there on,
global wa-text-end  # up to there,
global wa-at        # and the first one (the end: none)

# What is left of the file may have a modifier that ct-word-ahead-scan looks
# for: most files have none, or none any more.
[*] -> [* | bool]
word wa-modifiers?
    # (other input comes after the file's, or tokens put back)
    mdepth @ mfloor @ > pl-top @ tok-count @ > or file @ 0 == or if 1 ret end
    cur @ src-end @ file @
    let p stop f:File in
        p f.start@ < stop f.end@ > or if 1 ret end
        p wa-text @ < stop wa-text-end @ != or p wa-at @ > or if
            p wa-text! stop wa-text-end! stop wa-at!
            p "immediate" wa-look p "compile-only" wa-look p "on-event" wa-look
        end
        wa-at @ stop <
    end
end

# The word's first place from there on is wa-at, when it is before it.
[*, from:ptr, word:ptr | n:int] -> [*]
word wa-look
    let p w n in
        begin
            p wa-at @ p - w n text-find
            let i in
                i 0 < if break end
                p i + n wa-token? if p i + wa-at! break end
                i n + p+!
            end
        again
    end
end

# The word found there may be a token: it is no part of another or of a text, and not in
# a line that is a comment only.
[*, at:ptr | n:int] -> [* | bool]
word wa-token?
    file @ File.start@ let a n first in
        a first > and-if a 1 - u8@ wa-inside? end if 0 ret end
        a n + src-end @ < and-if a n + u8@ wa-inside? end if 0 ret end
        a let p in
            while p first > and-if p 1 - u8@ '\n' != end do -1 p+! end
            while p u8@ dup ' ' == swap '\t' == or do 1 p+! end
            p u8@ '#' != if 1 ret end
            # (a text of more lines may end in it)
            while p a < do p u8@ '"' == if 1 ret end 1 p+! end
        end
        0
    end
end

[* | byte:int] -> [* | bool]
word wa-inside? is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_' | '-' | '?' | '"'] end

# The word being defined (its name read) ends with an end that
# immediate or compile-only follows; then the input is after that end.
[*] -> [* | bool]
word ct-word-ahead?
    wa-modifiers? not if 0 ret end
    # (backticks read as tokens of their own, what is between two passed
    # over: compile-time code may read them so)
    raw-bq 1 !
    ct-word-ahead-scan
    raw-bq 0 !
end

[*] -> [* | p:ptr:rax]
inline :asm wa-blocks { lea rax, [rel l2s_vars + 0x4528] } ;    # ct-word-ahead-scan's blocks by depth: -2 when an elif there
#        waits for its if, else -1

[* | depth:int] -> [* | addr:ptr]
word wa-block
    wa-blocks @ 0 == if "wa-blocks" grow-table wa-blocks swap ! end
    8 * wa-blocks @ +
end

[* | depth:int] -> [*]
word wa-open wa-block -1 ! end

# The locals of the word ct-word-ahead-scan reads that are named as a word of
# ct-parser-register-block-opener is (`let range in`): they open no block.
global wa-nlets
global wa-lets          # the first 8: address and length of each (0: none yet)

# The token is one of them.
[*] -> [* | bool]
word wa-let?
    wa-nlets @ for i in
        tok @ tok-len @ wa-lets @ i 16 * + dup @ swap 8 + @ s= if 1 ret end
    end
    0
end

# A name of a let, with its kind or without.
[*] -> [*]
word wa-let
    tok-len @ let n in
        n for i in tok @ i + u8@ ':' == if i n! break end end
        n 0 == wa-nlets @ 8 >= or if ret end
        tok @ n bo-find 0 >= if
            wa-lets @ 0 == if 128 halloc wa-lets! end
            wa-lets @ wa-nlets @ 16 * + dup tok @ ! 8 + n !
            1 wa-nlets+!
        end
    end
end

[*] -> [* | int]
word ct-word-ahead-scan
    lex-keep 0 0 0 0 0 0 0 0
    let st seen ac ae al ad inq depth lets in
        0 wa-open 0 wa-nlets!
        begin
            token
            tok-len @ 0 == if
                break
            end
            "`" tok= if
                inq not inq!
                continue
            end
            inq if
                continue
            end
            # (the names of a let: its locals; a DSL's `let x = ...` ends there)
            lets if
                "=" tok= ";" tok= or if 0 lets! end
            end
            lets if
                "in" tok= "end" tok= or if 0 lets! else wa-let end
                "end" tok= not if continue end
            end
            scan-word? not if 0 seen! continue end
            bw-tok dup if BlockWord.binds@ end if 1 lets! end
            "word" tok= ":asm" tok= or "macro" tok= or "const" tok= or "extern" tok= or
            "import" tok= or "inline" tok= or "struct" tok= or "cstruct" tok= or "cunion" tok= or
            "callback" tok= or "cimport" tok= or "priority" tok= or if
                break
            end
            seen if
                # (an effect: the next definition's)
                "[" tok= and-if peek '*' == end if break end
                "immediate" tok= "compile-only" tok= or "on-event" tok= or if
                    cur ac ! src-end ae ! lineno al ! mdepth ad !
                    rd-tok et-a @ ! rd-len et-n @ ! rd-line et-l @ !
                    # (the body read, to its end: the modifier is read again)
                    tok-count tok-pc @ !
                    st lex-drop
                    1 ret
                end
                # (declarations with an end of their own: none of the body's)
                "enum" tok= "bits" tok= or "variant" tok= or if break end
            end
            # (the end of the body: one that closes no block opened in it; the
            # if an elif waits for opens none; the blocks immediate words open
            # are not seen, so the scan goes on past an end of none not
            # followed by a modifier)
            0 seen!
            tok-role let role in
            role ROLE_CLOSES == if
                depth 0 > if -1 depth+! else 1 seen! end
            end
            role ROLE_CHAINIF == if
                depth wa-block @ -2 == if
                    depth wa-block -1 !
                else
                    1 depth+!
                    depth wa-open
                end
            end
            role ROLE_CHAIN == if depth wa-block -2 ! end
            role ROLE_OPENS == and-if wa-let? not end if
                1 depth+!
                depth wa-open
            end
            end
            seen if
                cur @ ac! src-end @ ae! lineno @ al! mdepth @ ad!
                et-a tok @ ! et-n tok-len @ ! et-l tok-line @ !
            end
        again
        # (the tokens read ahead are read again)
        st lex-back
        0
    end
end

# ---- Built-ins

# The built-in of that name (0: none).
[*, addr:ptr | n:int] -> [* | id:int]
word ct-builtin-id
    match
        ["dup"] => 1 ["drop"] => 2 ["swap"] => 3 ["over"] => 4 ["rot"] => 5
        ["-rot"] => 6 ["nip"] => 7 ["tuck"] => 8 ["2dup"] => 9 ["2drop"] => 10
        ["pick"] => 11 [">r"] => 12 ["r>"] => 13 ["r@"] => 14 ["rdrop"] => 15
        ["rpick"] => 16 ["rswap"] => 17
        ["+"] => 20 ["-"] => 21 ["*"] => 22 ["/"] => 23 ["%"] => 24
        ["=="] => 25 ["!="] => 26 ["<"] => 27 [">"] => 28 ["<="] => 29
        [">="] => 30 ["and"] => 31 ["or"] => 32 ["not"] => 33 ["band"] => 34
        ["bor"] => 35 ["shl"] => 36 ["shr"] => 37 ["neg"] => 38 ["abs"] => 39
        ["min"] => 40 ["max"] => 41 ["@"] => 42 ["!"] => 43
        ["string-append"] => 50 ["string-length"] => 51 ["string-equal?"] => 52
        ["string-split"] => 53 ["string-starts-with?"] => 54 ["string-ends-with?"] => 55
        ["string-contains?"] => 56 ["int>string"] => 57 ["try-string>int"] => 58
        ["identifier?"] => 59 ["string-join"] => 60 ["string-strip"] => 61
        ["string-lower"] => 62 ["string-upper"] => 63 ["string-utf8-length"] => 64
        ["string-replace"] => 65 ["lexeme"] => 66
        ["list-new"] => 70 ["list-append"] => 71 ["list-get"] => 72 ["list-set"] => 73
        ["list-length"] => 74 ["list-empty?"] => 75 ["list-pop"] => 76
        ["list-pop-front"] => 77 ["list-peek-front"] => 78 ["list-push-front"] => 79
        ["list-last"] => 80 ["list-clear"] => 81 ["list-reverse"] => 82
        ["list-clone"] => 83 ["list-extend"] => 84 ["list-contains?"] => 85
        ["list-find"] => 86 ["list-insert"] => 87 ["list-remove"] => 88
        ["list-slice"] => 89 ["list-deep-clone"] => 99
        ["token-lexeme"] => 90 ["token-with-lexeme"] => 91 ["token-line"] => 92
        ["token?"] => 93 ["list>syntax"] => 94 ["syntax>list"] => 95
        ["syntax-concat"] => 96 ["syntax-length"] => 97 ["token-column"] => 98
        ["source-cursor-new"] => 100 ["source-cursor-peek"] => 101
        ["source-cursor-eof?"] => 102 ["source-cursor-read"] => 103
        ["source-cursor-pos"] => 104 ["source-cursor-slice"] => 105
        ["source-cursor-set-pos"] => 106
        ["ct-parser-consume"] => 110 ["ct-parser-peek"] => 111 ["ct-parser-eof?"] => 112
        ["ct-output-append-data"] => 113 ["ct-output-append-bss"] => 114 ["emit"] => 115
        ["ct-parser-current"] => 116 ["ct-parser-inject"] => 117 ["ct-parser-error"] => 118
        ["ct-definition-exists?"] => 150 ["ct-definition-list-names"] => 151
        ["ct-definition-list-names-prefix"] => 152 ["ct-macro-get-by-name"] => 153
        ["ct-macro-set-by-name"] => 154 ["ct-definition-set-body-by-name"] => 155
        ["ct-definition-prefer-l2-by-name"] => 156 ["ct-definition-asm-by-name"] => 157
        ["ct-definition-body-by-name"] => 158
        ["ct-control-frame-new"] => 160 ["ct-control-set"] => 161 ["ct-control-get"] => 162
        ["ct-control-get?"] => 163 ["ct-control-add-close-op"] => 164 ["ct-control-push"] => 165
        ["ct-control-pop"] => 166 ["ct-control-take"] => 454 ["ct-block-define"] => 455 ["ct-modifier-word"] => 456 ["ct-control-peek"] => 167 ["ct-control-depth"] => 168
        ["ct-label-new"] => 169 ["ct-op-emit"] => 170 ["ct-parser-register-block-opener"] => 171
        ["ct-control-register-override"] => 172 ["ct-control-unregister-override"] => 173
        ["ct-parser-last-line"] => 174
        ["ct-rewrite-add-reader"] => 180 ["ct-rewrite-add-reader-named"] => 181
        ["ct-rewrite-add-grammar"] => 182 ["ct-rewrite-add-grammar-named"] => 183
        ["ct-rewrite-remove"] => 184 ["ct-rewrite-clear-reader"] => 185
        ["ct-rewrite-clear-grammar"] => 186 ["ct-rewrite-list-reader"] => 187
        ["ct-rewrite-list-grammar"] => 188 ["ct-rewrite-set-loop-detection"] => 189
        ["ct-rewrite-loop-detection?"] => 190 ["ct-rewrite-get-loop-reports"] => 191
        ["ct-rewrite-clear-loop-reports"] => 192 ["ct-rewrite-set-max-steps"] => 193
        ["ct-rewrite-get-max-steps"] => 194 ["ct-rewrite-set-pipeline-active"] => 195
        ["ct-rewrite-list-active-pipelines"] => 196 ["ct-rewrite-scope-push"] => 197
        ["ct-rewrite-scope-pop"] => 198 ["ct-rewrite-run-on-list"] => 199
        ["ct-rewrite-dry-run"] => 200 ["ct-rewrite-rule-set-priority"] => 201
        ["ct-rewrite-rule-set-enabled"] => 202 ["ct-rewrite-rule-set-pipeline"] => 203
        ["ct-rewrite-rule-set-guard"] => 204 ["ct-rewrite-rule-get-priority"] => 205
        ["ct-rewrite-rule-get-enabled"] => 206 ["ct-rewrite-rule-get-pipeline"] => 207
        ["ct-rewrite-rule-get-guard"] => 208 ["ct-definition-unregister-by-name"] => 209
        ["ct-parser-remaining"] => 210 ["ct-expansion-get-depth-limit"] => 211
        ["ct-expansion-set-depth-limit"] => 212
        ["ct-lang-create"] => 213 ["ct-lang-exists?"] => 214 ["ct-lang-activate"] => 215
        ["ct-lang-deactivate"] => 216 ["ct-lang-status"] => 217 ["ct-lang-register-macro"] => 218
        ["ct-lang-register-word"] => 219 ["ct-lang-add-token-hook"] => 220
        ["ct-lang-remove-token-hook"] => 221 ["ct-lang-add-grammar-rewrite-named"] => 222
        ["ct-lang-add-reader-rewrite-named"] => 223 ["ct-lang-list"] => 224
        ["ct-lang-list-active"] => 225 ["ct-lang-set-meta"] => 226 ["ct-lang-get-meta"] => 227
        ["ct-lang-set-token-hook-priority"] => 228 ["ct-lang-set-token-hook-enabled"] => 229
        ["ct-lang-set-resource-priority"] => 230 ["ct-lang-get-resource-priority"] => 231
        ["ct-lang-unregister-resource"] => 232 ["ct-lang-remove"] => 233 ["ct-lang-active?"] => 234
        ["ct-parser-set-token-hook"] => 235 ["ct-parser-clear-token-hook"] => 236
        ["ct-output-append-text-preamble"] => 237 ["ct-output-set-text-preamble"] => 238
        ["ct-output-clear-text-preamble"] => 239 ["ct-output-set-data"] => 240
        ["ct-output-clear-data"] => 241 ["ct-output-set-bss"] => 242 ["ct-output-clear-bss"] => 243
        ["syntax-get"] => 244 ["syntax-slice"] => 245 ["ct-parser-collect-until"] => 246
        ["ct-parser-collect-balanced"] => 247 ["ct-parser-expected"] => 248
        ["event-new"] => 249 ["event-name"] => 250 ["event-payload"] => 251
        ["event-payload-get"] => 252 ["event-payload-set"] => 253 ["event-timestamp"] => 254
        ["ct-event-subscribe"] => 255 ["ct-event-unsubscribe"] => 256 ["ct-event-emit"] => 257
        ["ct-event-emit-object"] => 258 ["ct-event-enabled?"] => 259 ["ct-event-set-enabled"] => 260
        ["ct-event-stream-enabled?"] => 261 ["ct-event-stream-set-enabled"] => 262 ["repr"] => 263
        ["ct-parser-get-pos"] => 264 ["ct-parser-set-pos"] => 265
        ["ct-rng-seed"] => 266 ["ct-rng-int"] => 267 ["ct-rng-range"] => 268
        ["ct-definition-clone-by-name"] => 269 ["ct-definition-rename-by-name"] => 270
        ["ct-definition-predeclare-all"] => 271
        ["ct-recovery-list-restore-points"] => 272 ["ct-recovery-get-restore-point"] => 273
        ["ct-recovery-jump"] => 274 ["ct-recovery-resume"] => 275
        ["ct-recovery-get-retry-limit"] => 276 ["ct-recovery-set-retry-limit"] => 277
        ["diagnostic-severity"] => 278 ["diagnostic-code"] => 279 ["diagnostic-category"] => 280
        ["diagnostic-phase"] => 281 ["diagnostic-message"] => 282 ["diagnostic-primary"] => 283
        ["diagnostic-related"] => 284 ["ct-definition-register-source"] => 285
        ["ct-diagnostic-error"] => 286 ["ct-diagnostic-error-at"] => 287 ["ct-parser-error-at"] => 288
        ["ct-diagnostic-warning"] => 289 ["ct-diagnostic-note"] => 290 ["ct-diagnostic-list"] => 291
        ["ct-diagnostic-raise"] => 292 ["diagnostic-new"] => 293
        ["token-origin"] => 295 ["token-from-origin"] => 296 ["token-slice"] => 297
        ["token-expansion-chain"] => 298 ["source-origin-path"] => 299 ["source-origin-start"] => 300
        ["source-origin-end"] => 301 ["source-origin-start-line"] => 302
        ["source-origin-start-column"] => 303 ["source-origin-end-line"] => 304
        ["source-origin-end-column"] => 305 ["expansion-frame-kind"] => 306
        ["expansion-frame-name"] => 307 ["expansion-frame-call-site"] => 308
        ["expansion-frame-definition-origin"] => 309 ["source-cursor-span"] => 310
        ["ct-macro-get"] => 311 ["ct-macro-set"] => 312 ["ct-definition-set-body"] => 313
        ["ct-definition-prefer-l2"] => 314 ["ct-definition-asm"] => 315 ["ct-definition-body"] => 316
        ["ct-definition-clone"] => 317 ["ct-definition-rename"] => 318
        ["ct-definition-unregister"] => 319 ["ct-definition-get"] => 320
        ["ct-definition-get-by-name"] => 321 ["ct-definition-source"] => 322
        ["ct-definition-source-by-name"] => 323 ["ct-definition-set-priority"] => 324
        ["ct-definition-set-priority-by-name"] => 325 ["ct-definition-set-flags"] => 326
        ["ct-definition-set-flags-by-name"] => 327 ["ct-definition-set-asm"] => 328
        ["ct-definition-set-asm-by-name"] => 329 ["ct-definition-candidates"] => 330
        ["ct-definition-effect"] => 331 ["ct-definition-set-effect"] => 332
        ["ct-parser-checkpoint"] => 333 ["ct-parser-restore"] => 334
        ["ct-parser-session-begin"] => 335 ["ct-parser-session-commit"] => 336
        ["ct-parser-session-rollback"] => 337 ["ct-parser-slice"] => 338 ["ct-parser-tail"] => 339
        ["ct-parser-unregister-block-opener"] => 340 ["ct-macro-context"] => 341
        ["ct-tokenizer-get-config"] => 342 ["ct-tokenizer-set-config"] => 343
        ["ct-tokenizer-run"] => 344 ["_meta-runtime-source"] => 345
        ["ct-definition-set-rstack-effect"] => 346
        ["ct-modifier-define"] => 347 ["ct-modifier-name"] => 348 ["ct-modifier-place"] => 349
        ["ct-modifier-error"] => 350 ["ct-modifier-warning"] => 351 ["ct-modifier-later"] => 352
        ["ct-def-name"] => 353 ["ct-def-kind"] => 354 ["ct-def-place"] => 355 ["ct-def-tokens"] => 356
        ["ct-def-effect"] => 357 ["ct-def-priority"] => 358 ["ct-tags-of"] => 359 ["ct-def-flag?"] => 360
        ["ct-def-set-flag"] => 361 ["ct-def-set-priority"] => 362 ["ct-def-rename"] => 363
        ["ct-def-set-body"] => 364 ["ct-def-wrap"] => 365 ["ct-def-tag"] => 366
        ["ct-def-set-effect"] => 367 ["ct-defs-tagged"] => 368
        ["ct-parser-warning"] => 369 ["ct-parser-local-kind"] => 370
        ["ct-parser-collect-block"] => 371 ["ct-scope-on-exit"] => 372 ["ct-scope-exit"] => 380
        ["ct-program-add-source"] => 401 ["ct-program-defs"] => 402 ["ct-program-types"] => 403
        ["ct-program-imports"] => 404 ["ct-program-files"] => 405 ["ct-def-callees"] => 406
        ["ct-def-callers"] => 407 ["ct-def-reached?"] => 408 ["ct-def-own?"] => 409
        ["ct-event-current"] => 410 ["ct-plugin-arg"] => 411
        ["ct-def-ops"] => 412 ["ct-def-tree"] => 413 ["ct-def-replace"] => 414
        ["ct-lint-define"] => 415 ["ct-lint-warn"] => 416 ["ct-def-find-ops"] => 417 ["ct-file-words"] => 418
        ["ct-source-token"] => 419 ["ct-def-made-by"] => 420
        ["ct-type-last"] => 421 ["ct-program-events?"] => 422
        ["ct-program-at-start"] => 423 ["ct-program-frame-table"] => 424
        ["ct-program-point-code"] => 425 ["ct-program-point-blocks"] => 436 ["ct-program-points"] => 426 ["ct-file-write"] => 427
        ["ct-program-call-lines"] => 428 ["ct-def-repeats"] => 429 ["ct-def-tokens-effect"] => 430
        ["ct-program-code"] => 431
        ["ct-parser-definition"] => 440 ["ct-parser-register-definition-form"] => 441
        ["ct-parser-collect-definitions"] => 442 ["token-comment"] => 443
        ["ct-definition-set-doc"] => 444 ["ct-definition-doc"] => 445 ["ct-parser-inject-as"] => 446 ["string-slice"] => 447 ["cells>string"] => 448
        ["ct-parser-inject-end"] => 449 ["ct-lang-set-token-hook-words"] => 450 ["ct-parser-top-code"] => 451
        ["token-effect"] => 452
        ["ct-kind-define"] => 373 ["ct-kind-info"] => 374 ["ct-program-type"] => 459 ["ct-kind-top"] => 453 ["ct-parser-local-type"] => 457
        ["ct-definition-set-kinds"] => 375 ["ct-definition-kinds"] => 376 ["ct-struct-record"] => 377
        ["ct-kind-fields"] => 378 ["ct-macro-metadata"] => 379 ["ct-macro-metadata-set"] => 458
        ["nil"] => 120 ["nil?"] => 121 ["gensym"] => 122 ["static-assert"] => 123
        ["map-new"] => 130 ["map-set"] => 131 ["map-get"] => 132 ["map-has?"] => 133
        ["map-length"] => 134 ["map-empty?"] => 135 ["map-clear"] => 136
        ["map-keys"] => 137 ["map-values"] => 138 ["map-clone"] => 139
        ["map-delete"] => 140 ["map-merge"] => 141
        [_] => 0
    end
end

# a value's copy pushed
[* | Value] -> [*]
word cpush-at val@ cpush end

# The two top values.
[*] -> [*, bk:int, bp:any, ak:int | ap:any]
word cpop2
    cpop cpop
    let bk bp ak ap in
        bk bp ak ap
    end
end

# Two integers.
[*] -> [*, b:any | a:any]
word cpop-ints cpop-int cpop-int end

[*] -> [*]
word b-swap
    cpop2
    let bk bp ak ap in
        bk bp cpush ak ap cpush
    end
end

[*] -> [*]
word b-rot
    cpop cpop cpop
    let ck cp bk bp ak ap in
        bk bp cpush ck cp cpush ak ap cpush
    end
end

[*] -> [*]
word b-unrot
    cpop cpop cpop
    let ck cp bk bp ak ap in
        ck cp cpush ak ap cpush bk bp cpush
    end
end

[*] -> [*]
word b-tuck
    cpop2
    let bk bp ak ap in
        bk bp cpush ak ap cpush bk bp cpush
    end
end

[*] -> [*]
word b-eq
    # (a string among the top two: its cells)
    ct-sp @ ct-floor @ - 32 >= and-if ct-sp @ 16 - @ 1 == ct-sp @ 32 - @ 1 == or end if
        cpop-cell cpop-cell == cpush-int ret
    end
    cpop2
    let bk bp ak ap in
        ak 0 == bk 0 == and if
            ap bp == cpush-int ret
        end
        # (a handle: the same kind and the same one)
        ak 9 >= bk 9 >= or if
            ak ap bk bp val-eq? cpush-int ret
        end
        # (a list or a map: equal to itself only)
        ak is? [2 | 8] bk 2 == or bk 8 == or if
            ak bk == ap bp == and cpush-int ret
        end
        ct-tb-n @
        let s in
            ak ap ct-text bk bp ct-text s=
            ct-tb-n s !
            cpush-int
        end
    end
end

# An operand of an arithmetic or ordering word: an integer, or a string as its
# cells at run time (its address pushed back, its length the operand).
[*] -> [* | n:int]
word cpop-cell
    ct-sp @ 16 - dup ct-floor @ >= if @ 1 == else drop 0 end if
        cpop nip str-text
        let a n in
            0 a cpush
            n
        end
    else
        cpop-int
    end
end

# The operands of the word named (b the top one): integers, or a string
# among the top two as its cells; another value an error naming them.
[*, name-addr:ptr | name-n:int] -> [*, a:int | b:int]
word cpop-cells
    let na nn in
        ct-sp @ ct-floor @ - Value.size /
        let d in
            1
            let k in
                while k 2 <= k d <= and do
                    ct-sp @ k Value.size * - Value.kind@
                    let kd in
                        # (a local's or a cell's address as the address of
                        # its value, an integer)
                        kd 6 == if
                            ct-sp @ k Value.size * -
                            let c:Value in 8 c.payload+! 0 c.kind! end
                            0 kd!
                        end
                        kd 1 == if 3 k! else
                            kd 0 != if
                                ct-tb-n @ d 2 min
                                let s m in
                                    "[ct-argument-type] '" tb-append na nn tb-append
                                    "' expects integers or strings at compile time, got [" tb-append
                                    m
                                    let j in
                                        while j 0 > do
                                            j m < if ", " tb-append end
                                            ct-sp @ j Value.size * - Value.kind@ kind-text tb-append
                                            -1 j+!
                                        end
                                    end
                                    "]" tb-append
                                    s tb-take str-text fail
                                end
                            end
                            1 k+!
                        end
                    end
                end
            end
        end
        cpop-cell cpop-cell swap
    end
end

# The operands of / or %: a 0 divisor, or the one division that
# overflows, an error.
[*, name:ptr | name_n:int] -> [*, a:int | b:int]
word b-div
    let na nn in
        na nn cpop-cells
        dup 0 == or-if dup -1 == 2 pick -9223372036854775807 1 - == and end if
            "[ct-argument-invalid] integer division overflow or division by zero at compile time" fail-tok
        end
    end
end

# The value a local's address holds
# (a local's value, or a cell of memory at an integer address)
[*] -> [*]
word b-fetch
    cpop swap
    let v k in
        k 0 == if
            v @ cpush-int ret
        end
        k 6 != if
            k v 6 ct-kind-error
        end
        v cpush-at
    end
end

[*] -> [*]
word b-store
    cpop cpop
    let k v ak a in
        ak 0 == if
            # (a string as its address, nil as 0, another value as its handle)
            k 0 == if
                a v ! ret
            end
            k 1 == if
                a v str-text drop ! ret
            end
            k 7 == if
                a 0 ! ret
            end
            a 0x4c32 48 shl k 32 shl bor v l2s-base @ - 3 shr bor ! ret
        end
        ak 6 != if
            ak a 6 ct-kind-error
        end
        a k v val-put
    end
end

# strings

[*] -> [*, ptr | int]
word cpop-text 1 cpop-kind str-text end

# cells>string [*, addr:ptr | len:int] -> [* | str:any]: a program's string as a value.
[*] -> [*]
word b-cells-string
    cpop-int cpop-int swap
    dup 0 < if "[ct-argument-invalid] cells>string: a negative length" fail end
    let a n in 1 a n ct-str cpush end
end

[*] -> [*]
word b-string-append
    cpop-text cpop-text
    ct-tb-n @
    let ba bn aa an s in
        aa an tb-append ba bn tb-append
        1 s tb-take cpush
    end
end

[*] -> [*]
word b-string-split
    cpop-text cpop-text list-make 0
    let sa sn ta tn l i in
        sn 0 == if
            "string-split: the separator is empty" fail-tok
        end
        ta
        let st in
            while i sn + tn <= do
                ta i + sn sa sn s= if
                    l 1 st ta i + st - ct-str list-push
                    sn i+!
                    ta i + st!
                else
                    1 i+!
                end
            end
            l 1 st ta tn + st - ct-str list-push
        end
        2 l cpush
    end
end

[*] -> [*]
word b-starts-with
    cpop-text cpop-text 2swap-texts starts_with? cpush-int
end

[*, pa:ptr, pn:int, ta:ptr | tn:int] -> [*, ta:ptr, tn:int, pa:ptr | pn:int]
word 2swap-texts
    let pa pn ta tn in
        ta tn pa pn
    end
end

[*] -> [*]
word b-ends-with
    cpop-text cpop-text
    let sa sn ta tn in
        sn tn > if
            0 cpush-int ret
        end
        ta tn + sn - sn sa sn s= cpush-int
    end
end

[*] -> [*]
word b-contains
    cpop-text cpop-text 0
    let sa sn ta tn i in
        while i sn + tn <= do
            ta i + sn sa sn s= if
                1 cpush-int ret
            end
            1 i+!
        end
        0 cpush-int
    end
end

[*] -> [*]
word b-int-string
    "[ct-argument-type] int>string expects an integer" 0 cpop-int-as ct-tb-n @
    let v s in
        v tb-dec
        1 s tb-take cpush
    end
end

[*] -> [*]
word b-try-int
    cpop-text tok @ tok-len @
    let a n ot otl in
        tok a ! tok-len n !
        parse-number
        tok ot ! tok-len otl !
        swap cpush-int cpush-int
    end
end

[*] -> [*]
word b-identifier
    cpop
    let k v in
        # (a token: its lexeme)
        k 3 == if
            v TokenValue.text@ v! 1 k!
        end
        k 1 != if
            0 cpush-int ret
        end
        v str-text
        let a n in
            n 0 == if
                0 cpush-int ret
            end
            a u8@ digit-value 10 < if
                0 cpush-int ret
            end
            n for
                a n + r@ - u8@
                let c in
                    # (a byte of a non-ASCII character is one)
                    c is_alnum? c '_' == or c 0x80 >= or not if
                        0 cpush-int ret
                    end
                end
            end
            1 cpush-int
        end
    end
end

[*] -> [*]
word b-string-join
    cpop-text 2 cpop-kind ct-tb-n @
    let sa sn l:CtList s in
        l.count@ for
            l l.count@ r@ - list-at val@
            swap 1 != if
                "string-join: a value that is not a string" fail-tok
            end
            str-text tb-append
            r@ 1 > if
                sa sn tb-append
            end
        end
        1 s tb-take cpush
    end
end

# lists

[*] -> [*]
word b-list-new 2 list-make cpush end

[*] -> [*]
word b-list-append
    cpop 2 cpop-kind
    let k v l in
        l k v list-push
        2 l cpush
    end
end

[*] -> [*]
word b-list-get
    "[ct-argument-type] list-get expects an integer index" 0 cpop-int-as 2 cpop-kind swap list-at cpush-at
end

[*] -> [*]
word b-list-set
    cpop "[ct-argument-type] list-set expects an integer index" 0 cpop-int-as 2 cpop-kind
    let k v i l in
        l i list-at k v val-put
        2 l cpush
    end
end

# (the list) value found?: the last or first value taken.
[*, list:CtList | front:int] -> [*]
word list-take
    let l:CtList front in
        2 l cpush
        l.count@ 0 == if
            7 0 cpush 0 cpush-int ret
        end
        front if
            l 0 list-at cpush-at
            l.items@ Value.size + l.items@ l.count@ 1 - Value.size * copy-bytes
        else
            l l.count@ 1 - list-at cpush-at
        end
        -1 l.count+!
        1 cpush-int
    end
end

[*] -> [*]
word b-list-push-front
    cpop 2 cpop-kind
    let k v l:CtList in
        l 7 0 list-push
        l.count@ 1 - for
            l r@ list-at
            l r@ 1 - list-at val@ val-put
        end
        l 0 list-at k v val-put
        2 l cpush
    end
end

[*] -> [*]
word b-list-reverse
    2 cpop-kind 0
    let l:CtList i in
        while i l.count@ i - 1 - < do
            l i list-at val@ l l.count@ i - 1 - list-at val@
            l i list-at rot rot val-put
            l l.count@ i - 1 - list-at rot rot val-put
            1 i+!
        end
        2 l cpush
    end
end

[*] -> [*]
word b-list-extend
    2 cpop-kind 2 cpop-kind
    let src dst in
        src CtList.count@
        let k in
            k for
                dst src k r@ - list-at val@ list-push
            end
        end
        2 dst cpush
    end
end

[*] -> [*]
word b-list-clone
    2 cpop-kind list-copy 2 swap cpush
end

# A copy (the values themselves shared).
[* | list:CtList] -> [* | list:CtList]
word list-copy
    dup CtList.count@ 1 max list-sized
    let src:CtList l:CtList in
        src.items@ l.items@ src.count@ Value.size * copy-bytes
        src.count@ l.count!
        l
    end
end

# Value i taken out, the ones after it moved down.
[*, list:CtList | i:int] -> [*]
word list-delete
    let l:CtList i in
        l.items@ i Value.[]
        dup Value.size + swap l.count@ i - 1 - Value.size * copy-bytes
        -1 l.count+!
    end
end

[*] -> [* | p:ptr:rax]
inline :asm vq-strict { lea rax, [rel l2s_vars + 0xff8] } ;    # tokens equal only from the same place

# The values are equal, compared as in list-find and a map's keys (strings and
# tokens by their text, lists and maps by their values).
[*, ak:int, ap:ptr, bk:int | bp:ptr] -> [* | bool]
word val-eq?
    let ak ap bk bp in
        ak bk != if
            0 ret
        end
        ak
        match
            [7] => 1
            [1] => ap str-text bp str-text s=
            [3] => ap TokenValue.text@ str-text bp TokenValue.text@ str-text s=
                   # (strictly: from the same place too)
                   vq-strict @ if ap TokenValue.at@ bp TokenValue.at@ == ap TokenValue.len@ bp TokenValue.len@ == and and end
            [4] => ap str-text bp str-text s=
            [2] => ap bp list-eq?
            [8] => ap bp map-eq?
            [_] => ap bp ==
        end
    end
end

[*, CtList | CtList] -> [* | int]
word list-eq?
    0
    let a:CtList b:CtList i in
        a.count@ b.count@ != if
            0 ret
        end
        while i a.count@ < do
            a i list-at val@ b i list-at val@ val-eq? not if
                0 ret
            end
            1 i+!
        end
        1
    end
end

# The first value equal to it, or -1.
[*, list:CtList, kind:int | payload:any] -> [* | i:int]
word list-index
    0
    let l:CtList k v i in
        while i l.count@ < do
            l i list-at val@ k v val-eq? if
                i ret
            end
            1 i+!
        end
        -1
    end
end

# A map is its keys' list and its values' list, in the order the keys were
# first set, and the index of its keys (0: none): for 16 keys or more, how
# many of them it holds, its slots, and in each a key's number from 1.

[*] -> [* | map:CtMap]
word map-alloc CtMap.size ct-alloc dup 0 CtMap.index! end

[*, kind:int | payload:any] -> [* | h:int]
word key-hash
    let k v in
        k 1 == if v str-text dce-hash else v 0x9e3779b97f4a7c15 * end
        dup 32 shr bxor
    end
end

# A map's index: how many keys it holds, its slots (a power of two), and
# after them each slot's key, as its number from 1 (0: free).
struct MapIndex
    field count int
    field room int
end

# The key numbered i put into the index, after the ones of its hash.
[*, index:MapIndex, kind:int, payload:any | i:int] -> [*]
word map-index-add
    let x:MapIndex k v i in
        x.room@ 1 - let m in
            k v key-hash m band let h in
                while x MapIndex.size + h 8 * + @ do h 1 + m band h! end
                x MapIndex.size + h 8 * + i 1 + !
            end
        end
    end
end

# The index of the map's keys, when they are 16 or more, made or completed.
[* | map:CtMap] -> [*]
word map-indexed
    let m:CtMap in
        m.keys@ CtList.count@ 16 < if ret end
        m.keys@ CtList.count@ m.index@
        let n x:MapIndex in
            x if x.count@ 2 * x.room@ >= n 2 * x.room@ > or else 1 end if
                64 while dup n 4 * < do 2 * end
                let c in
                    c 8 * MapIndex.size + ct-alloc x!
                    x c 8 * MapIndex.size + 0 fill-bytes
                    c x.room!
                end
                x m.index!
            end
            while x.count@ n < do
                x m.keys@ x.count@ list-at val@ x.count@ map-index-add
                1 x.count+!
            end
        end
    end
end

# The index of a copy of the map: the same one (it has the keys' numbers, by
# the hash of what they are).
[*, from:CtMap | to:CtMap] -> [*]
word map-index-copy
    let from:CtMap to:CtMap in
        from.index@
        let x:MapIndex in
            x if x.count@ from.keys@ CtList.count@ != else 1 end if to map-indexed ret end
            x.room@ 8 * MapIndex.size +
            let n in n ct-alloc dup to.index! x swap n copy-bytes end
        end
    end
end

[*] -> [* | map:CtMap]
word map-make
    map-alloc
    dup list-make CtMap.keys!
    dup list-make CtMap.vals!
end

# A key (a string, an integer or nil).
[*, kind:int | payload:any] -> [*, kind:int | payload:any]
word map-key-check
    over is? [0 | 1 | 7] not if
        ct-tb-n @
        let s in
            "[ct-map-key-invalid] " tb-append tb-top-frame ": unsupported map key type " tb-append
            over kind-text tb-append "; keys must be strings, integers, booleans, or nil" tb-append
            s tb-take str-text fail-tok
        end
    end
end

# The key's index, or -1.
[*, map:CtMap, kind:int | payload:any] -> [* | i:int]
word map-find
    let m:CtMap k v in
        # (a lookup allocates nothing: the index is map-put's)
        m.index@ let x:MapIndex in
            x if x.count@ m.keys@ CtList.count@ != else 1 end if m.keys@ k v list-index ret end
            x.room@ 1 - k v key-hash over band
            let t h in
                while x MapIndex.size + h 8 * + @ dup do
                    1 - let i in
                        m.keys@ i list-at val@ k v val-eq? if i ret end
                    end
                    h 1 + t band h!
                end
                drop -1
            end
        end
    end
end

[*, map:CtMap, kk:int, kp:StrRec, vk:int | vp:any] -> [*]
word map-put
    let m:CtMap kk kp vk vp in
        m kk kp map-find
        dup 0 >= if
            m.vals@ swap list-at vk vp val-put
        else
            drop
            m.keys@ kk kp list-push
            m.vals@ vk vp list-push
            m map-indexed
        end
    end
end noinline

[*, CtMap | CtMap] -> [* | int]
word map-eq?
    0
    let a:CtMap b:CtMap i in
        a.keys@ CtList.count@ b.keys@ CtList.count@ != if
            0 ret
        end
        while i a.keys@ CtList.count@ < do
            b a.keys@ i list-at val@ map-find
            dup 0 < if
                drop 0 ret
            end
            b.vals@ swap list-at val@ a.vals@ i list-at val@ val-eq? not if
                0 ret
            end
            1 i+!
        end
        1
    end
end

[*] -> [*]
word b-map-set
    cpop cpop 8 cpop-kind >r map-key-check r>
    let vk vp kk kp m in
        m kk kp vk vp map-put
        8 m cpush
    end
end

[*] -> [*]
word b-map-get
    cpop 8 cpop-kind >r map-key-check r>
    let kk kp m:CtMap in
        kk 1 == if kp str-text bc-time-key end
        m kk kp map-find
        dup 0 < if
            drop 7 0 cpush 0 cpush-int ret
        end
        m.vals@ swap list-at cpush-at 1 cpush-int
    end
end

[*] -> [*]
word b-map-has
    cpop 8 cpop-kind >r map-key-check r> rot rot map-find 0 >= cpush-int
end

[*] -> [*]
word b-map-delete
    cpop 8 cpop-kind >r map-key-check r>
    let kk kp m:CtMap in
        m kk kp map-find
        let i in
            i 0 >= if
                m.keys@ i list-delete
                m.vals@ i list-delete
                0 m.index!
            end
            8 m cpush i 0 >= cpush-int
        end
    end
end

[*] -> [*]
word b-map-merge
    8 cpop-kind 8 cpop-kind 0
    let src:CtMap dst i in
        src dst != if
            while i src.keys@ CtList.count@ < do
                dst src.keys@ i list-at val@ src.vals@ i list-at val@ map-put
                1 i+!
            end
        end
        8 dst cpush
    end
end

[*] -> [*]
word b-map-clone
    8 cpop-kind
    map-alloc
    let m:CtMap o:CtMap in
        m.keys@ list-copy o.keys!
        m.vals@ list-copy o.vals!
        m o map-index-copy
        8 o cpush
    end
end

# Lists and maps in it copied too.
[* | list:CtList] -> [* | list:CtList]
word list-deep
    list-copy 0
    let o:CtList i in
        while i o.count@ < do
            o.items@ i Value.[]
            let v:Value in
                v.kind@ is? [2 | 8] if v v val@ deep-copy val-put end
            end
            1 i+!
        end
        o
    end
end

# Of a handle in the value (9 rewrite, 10 token hook,
# 11 definition; 0 none).
[*, kind:int | payload:any] -> [* | kind:int]
word handle-kind-in
    let k v in
        k is? [9..11] if
            k ret
        end
        k 8 == if
            2 v CtMap.vals@ handle-kind-in ret
        end
        k 2 == if
            v CtList.count@ for
                v v CtList.count@ r@ - list-at dup Value.kind@ swap Value.payload@ handle-kind-in
                dup if
                    ret
                end
                drop
            end
        end
        0
    end
end

[*, kind:int | payload:any] -> [*, kind:int | payload:any]
word deep-copy
    let k v in
        k 2 == if
            2 v list-deep ret
        end
        k 8 == if
            map-alloc
            dup v CtMap.keys@ list-copy CtMap.keys!
            dup v CtMap.vals@ list-deep CtMap.vals!
            v over map-index-copy
            8 swap ret
        end
        k v
    end
end

[*] -> [*]
word b-list-find
    cpop 2 cpop-kind rot rot list-index
    dup cpush-int 0 >= cpush-int
end

[*] -> [*]
word b-list-insert
    cpop "[ct-argument-type] list-insert expects an integer index" 0 cpop-int-as 2 cpop-kind
    let k v i l:CtList in
        i 0 < if
            l.count@ i+!
        end
        i 0 < i l.count@ > or if
            "list-insert: an index out of range" fail-tok
        end
        l 7 0 list-push
        l.count@ 1 - i - for
            l i r@ + list-at
            l i r@ + 1 - list-at val@ val-put
        end
        l i list-at k v val-put
        2 l cpush
    end
end

[*] -> [*]
word b-list-remove
    "[ct-argument-type] list-remove expects an integer index" 0 cpop-int-as 2 cpop-kind
    let i l in
        l i list-norm i!
        l i list-at val@
        l i list-delete
        2 l cpush cpush
    end
end

# A slice's bound (from the end when negative), inside the list.
[*, i:int | n:int] -> [* | i:int]
word slice-bound
    let i n in
        i 0 < if
            n i+!
            i 0 < if
                0 i!
            end
        end
        i n min
    end
end

[*] -> [*]
word b-list-slice
    "[ct-argument-type] list-slice expects an integer index" 0 cpop-int-as
    "[ct-argument-type] list-slice expects an integer index" 0 cpop-int-as 2 cpop-kind list-make
    let e s l:CtList o in
        s l.count@ slice-bound e l.count@ slice-bound
        let from till in
            while from till < do
                o l from list-at val@ list-push
                1 from+!
            end
        end
        2 o cpush
    end
end

# White space, as string-strip takes it.
[* | cp:int] -> [* | bool]
word ws-cp?
    let c in
        c is? [9..13 | 32 | 0x85 | 0xa0 | 0x1680 | 0x2000..0x200a | 0x2028 | 0x2029 | 0x202f | 0x205f |
            0x3000]
    end
end

[*] -> [*]
word b-string-strip
    cpop-text
    let a n in
        a n +
        let e in
            while a e < and-if a utf8-value ws-cp? end do
                a utf8-len a+!
            end
            a a
            let p last in
                while p e < do
                    p utf8-value ws-cp? not
                    p utf8-len p+!
                    if
                        p last!
                    end
                end
                1 a last a - ct-str cpush
            end
        end
    end
end

# string-upper (1) or string-lower (0), of ASCII letters.
[* | up:int] -> [*]
word b-string-case
    cpop-text ct-tb-n @
    let up a n s in
        n for
            a n + r@ - u8@
            let c in
                up c 'a' >= and c 'z' <= and if
                    -32 c+!
                end
                up not c 'A' >= and c 'Z' <= and if
                    32 c+!
                end
                c tb-byte
            end
        end
        1 s tb-take cpush
    end
end

[*] -> [*]
word b-string-replace
    cpop-text cpop-text cpop-text ct-tb-n @ 0
    let ra rn oa on ta tn s i in
        on 0 == if
            "string-replace: the text to replace is empty" fail-tok
        end
        while i tn < do
            ta i + tn i - oa on starts_with? if
                ra rn tb-append
                on i+!
            else
                ta i + u8@ tb-byte
                1 i+!
            end
        end
        1 s tb-take cpush
    end
end

[*] -> [*]
word b-lexeme
    cpop
    let k v in
        k 3 == if
            1 v TokenValue.text@ cpush ret
        end
        k 1 == if
            1 v cpush ret
        end
        k v "[ct-argument-type] lexeme expects a token or a string" 0 type-fail
    end
end

# The name is one that a let in the list binds.
[*, l:CtList, a:ptr | n:int] -> [* | bool]
word inj-let?
    0 let l:CtList a n on in
        l.count@ for i in
            l i list-at Value.payload@ TokenValue.text@ str-text let b m in
                b m "let" s= if 1 on!
                elif b m "in" s= if 0 on!
                elif on b m a n starts_with? and and-if m n == or-if b n + u8@ ':' == end end if 1 ret end
            end
        end
        0
    end
end

# A name that a library's word makes and puts in the input (l, its token v) is one of its
# own file, as if it stood there: when the file was imported `as P`, and so the word
# running is P.something, a NAME that is no word is P.NAME (after a &, too), and
# Struct.field@ P.Struct.field@.  A token of the program's own stays as it is, and so does a local.
[*, l:CtList | v:TokenValue] -> [*, a:ptr | n:int]
word inj-own
    let l:CtList v:TokenValue in
        cs-n @
        while dup 0 > and-if dup 1 - 8 * ct-cstack + @ 0x4000000000000000 band end do 1 - end
        dup 0 == if drop v.text@ str-text ret end
        1 - 8 * ct-cstack + @ v.text@ str-text let e:Entry a n in
            e.name@ e.name_len@ '.' index_of_byte 0 <= if a n ret end
            v.at@ and-if v.at@ v.len@ a n s= end if a n ret end
            a n "&" starts_with? let at in
                n at - 2 < or-if a at + u8@ let c in c 'A' < c 'Z' > or c 'a' < c 'z' > or and c '_' != and end end if a n ret end
                a at + n at - '.' index_of_byte let dot in
                    dot 0 > if
                        a at + dot kd-find 0 >= if a n ret end
                    else
                        a at + n at - find-name if a n ret end
                        l a at + n at - inj-let? if a n ret end
                        a at + n at - locals nlocals @ find-in floor @ >= if a n ret end
                    end
                    e.name@ e.name_len@ let p m in
                        # (the longest prefix first: a file imported by one that is)
                        begin
                            -1 m+!
                            while m 0 > and-if p m + u8@ '.' != end do -1 m+! end
                            m 0 <= if a n ret end
                            ct-tb-n @ let s in
                                a at tb-append p m 1 + tb-append a at + n at - tb-append
                                s tb-take str-text let b k in
                                    dot 0 > if b at + m 1 + dot + kd-find 0 >= else b at + k at - find-name 0 != end
                                    if b k ret end
                                end
                            end
                        again
                    end
                end
            end
        end
    end
end

# List (popped): its tokens read next.
[*] -> [*]
word b-inject
    flush-direct o-init
    pl-top @ if pos-settle end
    2 cpop-kind ct-tb-n @ tr-n @ -1
    let l:CtList s r0 pl in
        l.count@ for
            l l.count@ r@ - list-at val@
            over 3 != if
                # (the index taken here: r@ in a let reads its frame)
                l.count@ r@ - ct-tb-n @
                let k v i t in
                    "[ct-argument-type] ct-parser-inject: element " tb-append i tb-dec
                    " is " tb-append k kind-text tb-append ", expected token" tb-append
                    t tb-take str-text fail-tok
                end
            end
            # (a token on another line than the one before it on a line of
            # its own: an if after an else's line does not continue its chain;
            # not at a line's start, as the scans ahead read a definition
            # there)
            dup TokenValue.line@
            dup pl != pl -1 != and if 10 tb-byte 32 tb-byte end
            pl!
            # (each token's place: its origin)
            ct-tb-n @ s - over
            let o v in
                # (a token hook's: its frame after its chain)
                hk-frame @ if
                    v xm-frame-of list-make
                    let pc:CtList ch in
                        pc if
                            0
                            let i in
                                while i pc.count@ < do
                                    ch pc i list-at val@ list-push
                                    1 i+!
                                end
                            end
                        end
                        ch 8 hk-frame @ list-push
                        v ch xm-frame-add
                    end
                end
                # (one that would not read back as one token, spaces and
                # all: read as it is, as rw-put's)
                2drop
                # (a backtick opens or closes a quotation, whose tokens are
                # in the list too)
                l v inj-own pl-off @ pl-off 1 ! >r tb-token r> pl-off swap !
                tr-tab @ 0 == if "tr-tab" grow-table tr-tab swap ! end
                tr-tab @ tr-n @ Origin.[]
                let q:Origin in
                    o q.at! 0 q.kind! v q.from! ct-tb-n @ s - o - q.len!
                end
                tr-n tr-n @ 1 + !
            end
            32 tb-byte
        end
        at-end @ if
            # (their places from the tail's start)
            r0
            let i in
                while i tr-n @ < do
                    tr-tab @ i Origin.[] dup Origin.at@ tail-n @ + Origin.at!
                    1 i+!
                end
            end
            ct-tb s + tail tail-n @ + ct-tb-n @ s - copy-bytes
            tail-n tail-n @ ct-tb-n @ s - + !
            ct-tb-n s !
            ret
        end
        s tb-take str-text
        over r0 tr-add
        tr-n r0 !
        over +
        # (a token hook's: their region)
        hk-name @ if
            2dup "token-hook" hk-name @ str-text hk-ta @ hk-tn @ 0 -1 xr-add
        end
        xi-name @ if 2dup xi-region end
        push-input
        mdepth @ 0x7fffffffffff band 40 + 1 !
    end
end

# ct-parser-inject-end: the list (popped), its tokens read when the program's text has ended (nothing of
# that text is read for it, as for its tokens' count: see pi-look).
[*] -> [*]
word b-inject-end
    at-end 1 !
    b-inject
    # (at the text's end already: what is injected next goes there too)
    lex-state tok-count @
    let tc in
        ahead-token
        tok-len @ 0 == at-end swap !
        lex-leave
        tok-count tc !
    end
end

# The places of the tokens compile-time code injected (Origin, their
# at from the text's start), until the text is read
[*] -> [* | p:ptr:rax]
inline :asm tr-tab { lea rax, [rel l2s_vars + 0xfc8] } ;
[*] -> [* | p:ptr:rax]
inline :asm tr-n { lea rax, [rel l2s_vars + 0xfd0] } ;

# The places noted from from on are the text's, by address.
[*, text:ptr | from:int] -> [*]
word tr-add
    let t i in
        while i tr-n @ < do
            tr-tab @ i Origin.[]
            let q:Origin in
                t q.at@ + 0 q.from@ q.len@ ao-add
            end
            1 i+!
        end
    end
end

# ---- Definitions and macros as values

# Text 1 sorts before text 2 (by bytes).
[*, a1:ptr, n1:int, a2:ptr | n2:int] -> [* | bool]
word text<
    0
    let a1 n1 a2 n2 i in
        while i n1 < i n2 < and do
            a1 i + u8@ a2 i + u8@
            over over != if
                < ret
            end
            drop drop
            1 i+!
        end
        n1 n2 <
    end
end

# The string into the sorted list of strings.
[*, list:CtList | rec:StrRec] -> [*]
word sorted-insert
    let l:CtList s in
        l 7 0 list-push
        l.count@ 1 -
        let i in
            begin
                i 0 == if
                    break
                end
                l i 1 - list-at Value.payload@ str-text s str-text text< if
                    break
                end
                l i list-at l i 1 - list-at val@ val-put
                -1 i+!
            again
            l i list-at 1 s val-put
        end
    end
end

# The names of the compile-time built-ins (words of the dictionary, so listed
# by ct-definition-list-names) that start with the prefix, into the sorted
# list.
[*, prefix-addr:ptr, prefix-n:int | list:CtList] -> [*]
word add-builtins
    let pa pn l in
        "CT _meta-runtime-source ct-control-add-close-op ct-control-depth " pa pn l add-builtin-names
        "ct-control-frame-new ct-control-get ct-control-get? ct-control-peek " pa pn l add-builtin-names
        "ct-control-pop ct-control-push ct-control-register-override ct-control-set " pa pn l add-builtin-names
        "ct-control-take ct-block-define ct-modifier-word " pa pn l add-builtin-names
        "ct-control-unregister-override ct-definition-asm ct-definition-asm-by-name " pa pn l add-builtin-names
        "ct-definition-body ct-definition-body-by-name ct-definition-candidates " pa pn l add-builtin-names
        "ct-definition-clone ct-definition-clone-by-name ct-definition-effect " pa pn l add-builtin-names
        "ct-definition-exists? ct-definition-get ct-definition-get-by-name " pa pn l add-builtin-names
        "ct-definition-list-names ct-definition-list-names-prefix " pa pn l add-builtin-names
        "ct-definition-predeclare-all ct-definition-prefer-l2 " pa pn l add-builtin-names
        "ct-definition-prefer-l2-by-name ct-definition-register-source " pa pn l add-builtin-names
        "ct-definition-rename ct-definition-rename-by-name ct-definition-set-asm " pa pn l add-builtin-names
        "ct-definition-set-asm-by-name ct-definition-set-body " pa pn l add-builtin-names
        "ct-definition-set-body-by-name ct-definition-set-effect " pa pn l add-builtin-names
        "ct-definition-set-rstack-effect " pa pn l add-builtin-names
        "ct-definition-set-flags ct-definition-set-flags-by-name " pa pn l add-builtin-names
        "ct-definition-set-priority ct-definition-set-priority-by-name " pa pn l add-builtin-names
        "ct-definition-source ct-definition-source-by-name ct-definition-unregister " pa pn l add-builtin-names
        "ct-definition-unregister-by-name ct-diagnostic-error " pa pn l add-builtin-names
        "ct-def-effect ct-def-flag? ct-def-kind ct-def-name ct-def-place ct-def-priority " pa pn l add-builtin-names
        "ct-def-rename ct-def-set-body ct-def-set-effect ct-def-set-flag " pa pn l add-builtin-names
        "ct-def-set-priority ct-def-tag ct-def-tokens ct-def-wrap ct-defs-tagged " pa pn l add-builtin-names
        "ct-modifier-define ct-modifier-error ct-modifier-later ct-modifier-name " pa pn l add-builtin-names
        "ct-modifier-place ct-modifier-warning ct-parser-warning ct-tags-of " pa pn l add-builtin-names
        "ct-diagnostic-error-at ct-diagnostic-list ct-diagnostic-note " pa pn l add-builtin-names
        "ct-diagnostic-raise ct-diagnostic-warning ct-event-emit " pa pn l add-builtin-names
        "ct-event-emit-object ct-event-enabled? ct-event-set-enabled " pa pn l add-builtin-names
        "ct-event-stream-enabled? ct-event-stream-set-enabled ct-event-subscribe " pa pn l add-builtin-names
        "ct-event-unsubscribe ct-expansion-get-depth-limit " pa pn l add-builtin-names
        "ct-expansion-set-depth-limit ct-label-new ct-lang-activate ct-lang-active? " pa pn l add-builtin-names
        "ct-lang-add-grammar-rewrite-named ct-lang-add-reader-rewrite-named " pa pn l add-builtin-names
        "ct-lang-add-token-hook ct-lang-create ct-lang-deactivate ct-lang-exists? " pa pn l add-builtin-names
        "ct-lang-get-meta ct-lang-get-resource-priority ct-lang-list " pa pn l add-builtin-names
        "ct-lang-list-active ct-lang-register-macro ct-lang-register-word " pa pn l add-builtin-names
        "ct-lang-remove ct-lang-remove-token-hook ct-lang-set-meta " pa pn l add-builtin-names
        "ct-lang-set-resource-priority ct-lang-set-token-hook-enabled " pa pn l add-builtin-names
        "ct-lang-set-token-hook-priority ct-lang-set-token-hook-words ct-lang-status ct-lang-unregister-resource " pa pn l add-builtin-names
        "ct-macro-context ct-macro-get ct-macro-get-by-name ct-macro-metadata " pa pn l add-builtin-names
        "ct-macro-metadata-set ct-macro-set " pa pn l add-builtin-names
        "ct-macro-set-by-name ct-op-emit ct-output-append-bss ct-output-append-data " pa pn l add-builtin-names
        "ct-output-append-text-preamble ct-output-clear-bss ct-output-clear-data " pa pn l add-builtin-names
        "ct-output-clear-text-preamble ct-output-set-bss ct-output-set-data " pa pn l add-builtin-names
        "ct-output-set-text-preamble ct-parser-checkpoint " pa pn l add-builtin-names
        "ct-parser-collect-block ct-scope-exit ct-scope-on-exit ct-kind-define ct-kind-fields ct-kind-info ct-kind-top ct-definition-kinds ct-definition-set-kinds ct-struct-record " pa pn l add-builtin-names
        "ct-parser-clear-token-hook ct-parser-collect-balanced " pa pn l add-builtin-names
        "ct-parser-collect-until ct-parser-consume ct-parser-current ct-parser-eof? " pa pn l add-builtin-names
        "ct-parser-error ct-parser-error-at ct-parser-expected ct-parser-get-pos " pa pn l add-builtin-names
        "ct-parser-inject ct-parser-last-line ct-parser-local-kind ct-parser-local-type ct-parser-peek " pa pn l add-builtin-names
        "ct-parser-register-block-opener ct-parser-remaining ct-parser-restore " pa pn l add-builtin-names
        "ct-parser-session-begin ct-parser-session-commit " pa pn l add-builtin-names
        "ct-parser-session-rollback ct-parser-set-pos ct-parser-set-token-hook " pa pn l add-builtin-names
        "ct-program-defs ct-program-files ct-program-imports ct-program-type ct-program-types " pa pn l add-builtin-names
        "ct-def-callees ct-def-callers ct-def-own? ct-def-reached? " pa pn l add-builtin-names
        "ct-program-add-source ct-event-current ct-plugin-arg ct-def-ops ct-def-tree ct-def-replace " pa pn l add-builtin-names
        "ct-lint-define ct-lint-warn ct-def-find-ops ct-file-words ct-source-token ct-def-made-by ct-type-last ct-program-events? " pa pn l add-builtin-names
        "ct-program-at-start ct-program-frame-table ct-program-point-code ct-program-point-blocks ct-program-points ct-file-write ct-program-call-lines ct-def-repeats ct-def-tokens-effect ct-program-code " pa pn l add-builtin-names
        "ct-parser-slice ct-parser-tail ct-parser-unregister-block-opener " pa pn l add-builtin-names
        "ct-parser-definition ct-parser-register-definition-form ct-parser-collect-definitions " pa pn l add-builtin-names
        "token-comment token-effect ct-definition-set-doc ct-definition-doc ct-parser-inject-as ct-parser-inject-end ct-parser-top-code string-slice cells>string " pa pn l add-builtin-names
        "ct-recovery-get-restore-point ct-recovery-get-retry-limit ct-recovery-jump " pa pn l add-builtin-names
        "ct-recovery-list-restore-points ct-recovery-resume " pa pn l add-builtin-names
        "ct-recovery-set-retry-limit ct-rewrite-add-grammar " pa pn l add-builtin-names
        "ct-rewrite-add-grammar-named ct-rewrite-add-reader " pa pn l add-builtin-names
        "ct-rewrite-add-reader-named ct-rewrite-clear-grammar " pa pn l add-builtin-names
        "ct-rewrite-clear-loop-reports ct-rewrite-clear-reader ct-rewrite-dry-run " pa pn l add-builtin-names
        "ct-rewrite-get-loop-reports ct-rewrite-get-max-steps " pa pn l add-builtin-names
        "ct-rewrite-list-active-pipelines ct-rewrite-list-grammar " pa pn l add-builtin-names
        "ct-rewrite-list-reader ct-rewrite-loop-detection? ct-rewrite-remove " pa pn l add-builtin-names
        "ct-rewrite-rule-get-enabled ct-rewrite-rule-get-guard " pa pn l add-builtin-names
        "ct-rewrite-rule-get-pipeline ct-rewrite-rule-get-priority " pa pn l add-builtin-names
        "ct-rewrite-rule-set-enabled ct-rewrite-rule-set-guard " pa pn l add-builtin-names
        "ct-rewrite-rule-set-pipeline ct-rewrite-rule-set-priority " pa pn l add-builtin-names
        "ct-rewrite-run-on-list ct-rewrite-scope-pop ct-rewrite-scope-push " pa pn l add-builtin-names
        "ct-rewrite-set-loop-detection ct-rewrite-set-max-steps " pa pn l add-builtin-names
        "ct-rewrite-set-pipeline-active ct-rng-int ct-rng-range ct-rng-seed " pa pn l add-builtin-names
        "ct-tokenizer-get-config ct-tokenizer-run ct-tokenizer-set-config " pa pn l add-builtin-names
        "diagnostic-category diagnostic-code diagnostic-message diagnostic-new " pa pn l add-builtin-names
        "diagnostic-phase diagnostic-primary diagnostic-related diagnostic-severity " pa pn l add-builtin-names
        "emit event-name event-new event-payload event-payload-get " pa pn l add-builtin-names
        "event-payload-set event-timestamp expansion-frame-call-site " pa pn l add-builtin-names
        "expansion-frame-definition-origin expansion-frame-kind " pa pn l add-builtin-names
        "expansion-frame-name gensym identifier? int>string lexeme list-append " pa pn l add-builtin-names
        "list-clear list-clone list-contains? list-deep-clone list-empty? " pa pn l add-builtin-names
        "list-extend list-find list-get list-insert list-last list-length list-new " pa pn l add-builtin-names
        "list-peek-front list-pop list-pop-front list-push-front list-remove " pa pn l add-builtin-names
        "list-reverse list-set list-slice list>syntax map-clear map-clone " pa pn l add-builtin-names
        "map-delete map-empty? map-get map-has? map-keys map-length map-merge " pa pn l add-builtin-names
        "map-new map-set map-values nil nil? repr source-cursor-eof? " pa pn l add-builtin-names
        "source-cursor-new source-cursor-peek source-cursor-pos source-cursor-read " pa pn l add-builtin-names
        "source-cursor-set-pos source-cursor-slice source-cursor-span " pa pn l add-builtin-names
        "source-origin-end source-origin-end-column source-origin-end-line " pa pn l add-builtin-names
        "source-origin-path source-origin-start source-origin-start-column " pa pn l add-builtin-names
        "source-origin-start-line static-assert string-append string-contains? " pa pn l add-builtin-names
        "string-ends-with? string-equal? string-join string-length string-lower " pa pn l add-builtin-names
        "string-replace string-split string-starts-with? string-strip string-upper " pa pn l add-builtin-names
        "string-utf8-length syntax-concat syntax-get syntax-length syntax-slice " pa pn l add-builtin-names
        "syntax>list token-column token-expansion-chain token-from-origin " pa pn l add-builtin-names
        "token-lexeme token-line token-origin token-slice token-with-lexeme token? " pa pn l add-builtin-names
        "try-string>int " pa pn l add-builtin-names
    end
end

# The names in the text (a space after
# each) that start with the prefix and no definition has, into the list.
[*, addr:ptr, n:int, prefix-addr:ptr, prefix-n:int | list:CtList] -> [*]
word add-builtin-names
    let ta tn pa pn l in
        0
        let i in
            while i tn < do
                i
                let j in
                    while ta j + u8@ 32 != do
                        1 j+!
                    end
                    ta i + j i -
                    let na nn in
                        na nn pa pn starts_with? if
                            na nn defined-name? not if
                                l na nn ct-str sorted-insert
                            end
                        end
                    end
                    j 1 + i!
                end
            end
        end
    end
end

# A definition in force has the name.
[*, addr:ptr | n:int] -> [* | bool]
word defined-name?
    let a n in
        nwords @ for
            dict nwords @ r@ - Entry.[]
            dup Entry.seen@ if
                dup Entry.name@ swap Entry.name_len@ a n s= if
                    1 ret
                end
            else
                drop
            end
        end
        0
    end
end

# Prefix (popped): the names defined that start with it, sorted.
[*] -> [*]
word b-def-names
    "prefix" cpop-def-text list-make 0
    let pa pn l i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.seen@ if
                    e Entry.name@ e Entry.name_len@ pa pn starts_with? if
                        l e Entry.name@ e Entry.name_len@ ct-str sorted-insert
                    end
                end
            end
            1 i+!
        end
        pa pn l add-builtins
        2 l cpush
    end
end

[*] -> [*]
word b-def-exists
    "name" cpop-def-text
    let a n in
        n 0 == if
            "ct-definition-exists?: definition name must not be empty" fail-tok
        end
        a n find-name 0 != a n ct-builtin-id 0 != or a n pack-owned? or
        a n "CT" s= or cpush-int
    end
end

# A definition of the name a pack owns (seen or not).
[*, addr:ptr | n:int] -> [* | bool]
word pack-owned?
    over over bucket @
    let a n e:Entry in
        while e 0 != do
            e.name@ e.name_len@ a n s= e own-of @ 0 > and if
                1 ret
            end
            e.next@ e!
        end
        0
    end
end

# A macro (of a quotation or of code).
[* | entry:Entry] -> [* | bool]
word macro-entry?
    let e:Entry in
        e.kind@ 5 == if
            1 ret
        end
        e.kind@ 6 == e.flags@ 2 band 0 != and
    end
end

# A macro's parameters' names.
[* | entry:Entry] -> [* | list:CtList]
word macro-param-list
    Entry.body_x@ list-make 0
    let pb:Names l i in
        while i pb.count@ < do
            l 1 pb i Names.name[] text-of ct-str list-push
            1 i+!
        end
        l
    end
end

# The input's state, to put back with lex-leave.
[*] -> [*, cur:any, src-end:any, lineno:any, mdepth:any, mfloor:any, tok:any, tok-len:any | tok-line:any]
word lex-state
    cur @ src-end @ lineno @ mdepth @ mfloor @ tok @ tok-len @ tok-line @
end

# The next token is an as on the line (read), an alias's; else nothing is
# read.
[* | line:int] -> [* | bool]
word as-on-line?
    peek-token "as" s= not if drop 0 ret end
    lex-state tok-count @
    let ln c e l d mf t n tl otc in
        token
        tok-line @ ln == if 1 ret end
        c e l d mf t n tl lex-leave
        tok-count otc !
        0
    end
end

# The input made a record's text (its start, end and line), read
# on its own.
[* | rec:CtBody] -> [*]
word lex-record
    let r:CtBody in
        cur r.start@ ! src-end r.end@ ! lineno r.line@ ! mfloor mdepth @ !
    end
end

# The input's state saved (lex-state's) put back.
[*, cur:any, src-end:any, lineno:any, mdepth:any, mfloor:any, tok:any, tok-len:any | tok-line:any] -> [*]
word lex-leave
    pi-look
    let c e l d mf t n tl in
        cur c ! src-end e ! lineno l ! mdepth d ! mfloor mf !
        tok t ! tok-len n ! tok-line tl !
    end
end

# A macro's body text, up to its ;
[* | Entry] -> [* | StrRec]
word macro-body-text-read
    Entry.ct@ lex-state tok-count @
    let r:CtBody c e l d mf t n tl otc in
        r lex-record
        r.start@
        begin
            token
            tok-len @ 0 == if
                break
            end
            ";" tok= if
                break
            end
            "\\" tok= if
                token
            end
        again
        tok-len @ 0 == if
            src-end @
        else
            tok @
        end
        over -
        # (a Syntax whose tokens are where the body's are)
        let bs bl in
            bs bl ct-str
            o-init so-obn @
            let rr b in
                0 1 bs bl ob-add
                rr b ob-take
                rr
            end
        end
        c e l d mf t n tl lex-leave
        tok-count otc !
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[* | entry:Entry] -> [* | rec:StrRec]
word macro-body-text
    pl-off @ pl-off 1 ! >r macro-body-text-read r> pl-off swap !
end

# The Syntax's records, of its text copied to addr.
[*, rec:StrRec | addr:ptr] -> [*]
word syn-ao
    swap so-get
    let a s:Origins in
        s 0 == if ret end
        o-init
        s.count@ for
            s s.count@ r@ - Origins.items[]
            let q:Origin in
                a q.at@ + q.kind@ q.from@ q.len@ ao-add
            end
        end
    end
end

# The value of the map's string key.
[*, map:CtMap, addr:ptr | n:int] -> [*, kind:int, payload:any | bool]
word map-lookup
    let m:CtMap a n in
        # (a small one, as a control frame is: no string made to look with)
        m.index@ 0 == if
            m.keys@ CtList.count@ for i in
                m.keys@ i list-at let c:Value in
                    c.kind@ 1 == if
                        c.payload@ str-text a n s= if m.vals@ i list-at val@ 1 ret end
                    end
                end
            end
            7 0 0 ret
        end
        m 1 a n ct-str map-find
        dup 0 < if
            drop 7 0 0 ret
        end
        m.vals@ swap list-at val@ 1
    end
end

[* | bool] -> [*]
word b-macro-get
    cpop-target
    let e:Entry in
        e 0 == if
            7 0 cpush 0 cpush-int ret
        end
        e macro-entry? not if
            7 0 cpush 0 cpush-int ret
        end
        map-make
        let m in
            m 1 "parameters" ct-str 2 e macro-param-list map-put
            m 1 "body" ct-str 4 e macro-body-text map-put
            m 1 "metadata" ct-str
            e.asmtext@ dup 0 == if
                drop map-make
            end
            8 swap deep-copy map-put
            8 m cpush 1 cpush-int
        end
    end
end

# ct-macro-metadata: one value of a macro's metadata, a copy (of it alone:
# ct_store.sl's maps are read for each token).
[*] -> [*]
word b-macro-metadata
    cpop map-key-check 0 cpop-target
    let kk kp e:Entry in
        e and-if e macro-entry? end if e.asmtext@ else 0 end
        dup if kk kp map-find-value else drop 7 0 0 end
        if deep-copy cpush 1 else cpush 0 end
        cpush-int
    end
end

# A handle is good for one moment only: metadata holds none, nor a list or map with one in it.
[*, kind:int, payload:any | by_:str] -> [*]
word metadata-holds
    let k v w wn in
        k v handle-kind-in dup if
            ct-tb-n @
            let hk s in
                "[definition-argument-invalid] " tb-append w wn tb-append ": metadata cannot hold a " tb-append
                hk 9 == if "RewriteHandle" elif hk 10 == if "TokenHookHandle" else "DefinitionHandle" end
                tb-append
                s tb-take str-text fail-tok
            end
        end
        drop
    end
end

# ct-macro-metadata-set: one value of a macro's metadata, and the others as
# they are (ct_store.sl keeps hundreds: they are not copied for each).
[*] -> [*]
word b-macro-metadata-set
    cpop cpop map-key-check 0 cpop-target
    let vk vp kk kp e:Entry in
        e and-if e macro-entry? end not if 0 cpush-int ret end
        vk vp "ct-macro-metadata-set" metadata-holds
        e.asmtext@ let m:CtMap in
            # (an eval that fails puts the map back that was there)
            m 0 == ev-rules @ or if
                map-make let own:CtMap in
                    m if m.keys@ list-copy own.keys! m.vals@ list-copy own.vals! m own map-index-copy end
                    e.asmtext.addr ev-keep-cell own m! m e.asmtext!
                end
            end
            m kk kp vk vp deep-copy map-put
        end
        1 cpush-int
    end
end

# The macro made again, of these parameters and body.
[*, e:Entry, pl:CtList | body:StrRec] -> [*]
word macro-redefine-read
    let e pl:CtList body in
        # (its source the declaration's)
        e e ds-copy
        pl.count@ Text.size * Names.name.offset + ct-alloc
        let pb in
            pb pl.count@ Names.count!
            0
            let i in
                while i pl.count@ < do
                    pl i list-at val@ swap 1 != if
                        "ct-macro-set-by-name: a parameter that is not a string" fail-tok
                    end
                    str-text pb i Names.name[] let t:Text in t.len! t.at! end
                    1 i+!
                end
            end
            ct-tb-n @
            let s in
                body str-text tb-append
                " ;" tb-append
                s tb-take
            end
            # (its tokens where the body's came from)
            body over StrRec.size + syn-ao
            lex-state tok-count @
            let text c en l d mf t n tl otc in
                cur text StrRec.size + !
                src-end text str-text + !
                mfloor mdepth @ !
                token
                e pb macro-body
                c en l d mf t n tl lex-leave tok-count otc !
            end
        end
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[*, entry:Entry, list:CtList | rec:StrRec] -> [*]
word macro-redefine
    pl-off @ pl-off 1 ! >r macro-redefine-read r> pl-off swap !
end

[* | int] -> [*]
word b-macro-set
    cpop
    over 8 != if
        ct-tb-n @
        let k v s in
            "[definition-argument-type] " tb-append tb-top-frame " expects a patch map, got " tb-append
            k kind-text tb-append
            s tb-take str-text fail-tok
        end
    end
    nip swap
    if
        11 cpop-kind
    else
        # (by name: only a sole candidate no language pack owns)
        "name" cpop-def-text over over def-count 1 != if
            2drop 0
        else
            find-name dup if dup own-of @ 0 > if drop 0 end end
        end
    end
    let pm e:Entry in
        e 0 == if
            0 cpush-int ret
        end
        e macro-entry? not if
            0 cpush-int ret
        end
        pm "metadata" map-lookup if
            over 8 != if
                "ct-macro-set-by-name: the metadata is not a map" fail-tok
            end
            over over "ct-macro-set-by-name" metadata-holds
            deep-copy nip e.asmtext.addr ev-keep-cell e.asmtext!
        else
            drop drop
        end
        pm "parameters" map-lookup
        pm "body" map-lookup
        let pk pp hp bk bp hb in
            hp hb or if
                e ct-held-entry
                hp pk 2 != and if
                    "ct-macro-set-by-name: the parameters are not a list" fail-tok
                end
                hb bk 4 != and if
                    "ct-macro-set-by-name: the body is not Syntax" fail-tok
                end
                e
                hp if
                    pp
                else
                    e macro-param-list
                end
                hb if
                    bp
                else
                    e macro-body-text
                end
                macro-redefine
            end
        end
        1 cpush-int
    end
end

# Name body (popped): a word's body set: its compile-time code now, and a new
# definition of it (of its priority) read next.
[* | bool] -> [*]
word b-set-body
    cpop over 4 != if
        over ct-tb-n @
        let k s in
            "[definition-argument-type] " tb-append tb-top-frame " expects a Syntax body, got " tb-append
            k kind-text tb-append
            s tb-take str-text fail
        end
    end
    nip swap cpop-target
    let body e in
        e 0 == if
            0 cpush-int ret
        end
        e ct-held-entry
        e body 0 set-body-core
        1 cpush-int
    end
end

# The word's body set to the text: its compile-time code now, and a new
# definition of it (of its priority) read next; with mods, the modifiers
# it has with it.
[*, entry:Entry, body:StrRec | mods:int] -> [*]
word set-body-core
    let e:Entry body mods in
        e macro-entry? if
            e e macro-param-list body macro-redefine ret
        end
        # (its source the declaration's still)
        e e ds-copy
        ct-tb-n @
        let s in
            body str-text tb-append
            " end" tb-append
            s tb-take
        end
        let t in
            # (its blocks checked now: an error at the body)
            body t StrRec.size + syn-ao
            rs-sb e !
            t str-text rs-check
            rs-sb 0 !
            e sbo-add
            e t str-text drop tok-line @ ct-record-at
            e.ct@ t str-text + CtBody.end!
            # (the ops logged when it was read are the old body's:
            # ct-definition-body reads the new one)
            e lw-rec 0 Def.logged!
        end
        e.kind@ 6 != if
            e.flags@ 0x10000 bor e.flags!
            ct-tb-n @
            let s in
                "priority " tb-append e.prio@ tb-dec
                e.kind@ 2 == if
                    " inline" tb-append
                end
                mods if e.flags@ 512 band if " preserve" tb-append end end
                " word " tb-append
                e.name@ e.name_len@ placed-str ct-pend-n @ ct-tb-n @ s - + body-pended
                e.name@ e.name_len@ tb-append 32 tb-byte
                body ct-pend-n @ ct-tb-n @ s - + body-pended
                body str-text tb-append 32 tb-byte
                # (its end at its name)
                ct-tb-n @ "end" tb-append mods if e md-mod-tokens end
                e swap tb-take body-placed
                dup ct-pend-n @ ct-tb-n @ s - + body-pended
                str-text tb-append "\n" tb-append
                ct-tb s + ct-pend ct-pend-n @ + ct-tb-n @ s - copy-bytes
                ct-pend-n ct-pend-n @ ct-tb-n @ s - + !
                ct-tb-n s !
            end
        end
    end
end

# The modifiers after a word's end its flags give, into ct-tb.
[* | entry:Entry] -> [*]
word md-mod-tokens
    Entry.flags@
    let f in
        f 2048 band if " runtime-only" tb-append end
        f 0x40000000 band if " noinline" tb-append end
        f 0x800000000 band if " noreturn" tb-append end
        f 0x1000000000 band if " returns-twice" tb-append end
        f 0x100000000000 band if " must-use" tb-append end
        f 0x200000000000 band if " pure" tb-append end
        f 0x2000000000000 band if " wrapping" tb-append end
        f 0x1000000000000 band if " takes-format" tb-append end
    end
end

[* | bool] -> [*]
word b-prefer-l2
    cpop-target
    dup 0 == if
        cpush-int ret
    end
    dup Entry.flags@ 8 bor Entry.flags!
    1 cpush-int
end

[* | bool] -> [*]
word b-asm-by-name
    cpop-target
    let e:Entry in
        e 0 != if
            e.flags@ 16 band if
                1 e.asmtext@ cpush 1 cpush-int ret
            end
        end
        7 0 cpush 0 cpush-int
    end
end

[*, list:CtList, name-addr:ptr, name-n:int, kind:int | payload:any] -> [*]
word op-push
    let l a n k v in
        map-make
        let m in
            m 1 "op" ct-str 1 a n ct-str map-put
            m 1 "data" ct-str k v map-put
            l 8 m list-push
        end
    end
end

# The text an op logged has beside its record (0: none).
[* | rec:LogOp] -> [* | str:any]
word body-log-side
    lg-buf - LogOp.size /
    dup pv-sidec @ < if 8 * pv-side @ + @ else drop 0 end
end

# The label an op logged names: its own text, else the name its label is shown
# by.
[* | rec:LogOp] -> [* | str:StrRec]
word body-log-label
    dup LogOp.a@ swap LogOp.n@
    let a n in
        n if a n ct-str ret end
        ct-tb-n @
        let s in
            a tb-pv-label s tb-take
        end
    end
end

# A string literal's value from its logged text (quoted, escaped as
# the preview escapes it).
[* | str:StrRec] -> [* | str:StrRec]
word body-log-string
    str-text ct-tb-n @
    let a n s in
        1
        let i in
            while i n 1 - < do
                a i + u8@
                dup '\\' == if
                    drop 1 i+! a i + u8@
                    dup 'n' == if drop 10 end
                end
                tb-byte
                1 i+!
            end
        end
        s tb-take
    end
end

# A for op's end label: the one the parser took after its loop label, or the
# one in its text (an op compile-time code emitted).
[* | rec:LogOp] -> [* | str:StrRec]
word body-log-end
    dup LogOp.n@ if
        body-log-side str-text ct-tb-n @
        let a n s in
            0
            let i in
                while i 8 + n < and-if a i + 8 "'end': '" s= not end do
                    1 i+!
                end
                8 i+!
                while i n < and-if a i + u8@ '\'' != end do
                    a i + u8@ tb-byte 1 i+!
                end
            end
            s tb-take
        end
        ret
    end
    LogOp.a@ ct-tb-n @
    let a s in
        a as int 0 >= a as int pv-lmc @ < and if pv-lm @ a as int 8 * + @ else 0 end
        dup if
            "L_for_end_" tb-append 0xffffffff band 1 + tb-dec
        else
            drop "L_?" tb-append
        end
        s tb-take
    end
end

# An op logged that begins a list (a compile-time body's `[` line).
[* | rec:LogOp] -> [* | bool]
word body-log-open?
    dup LogOp.kind@ 13 == if drop 1 ret end
    dup LogOp.kind@ 3 == and-if dup LogOp.a@ over LogOp.n@ "[" s= end if
        body-log-side dup if
            str-text 7 >= if 7 "L_list_" s= else drop 0 end
        else
            drop 0
        end
        ret
    end
    drop 0
end

# An op logged that ends a list.
[* | rec:LogOp] -> [* | bool]
word body-log-close?
    dup LogOp.kind@ 14 == if drop 1 ret end
    dup LogOp.kind@ 3 == if dup LogOp.a@ swap LogOp.n@ "]" s= ret end
    drop 0
end

# The label of the list an op logged ends.
[* | rec:LogOp] -> [* | str:any]
word body-log-list
    0 swap
    let depth q in
        # (back to the start of the guards' part of the log or the
        # definitions')
        q lg-buf lg-guards + >= if lg-buf lg-guards + else lg-buf end
        let lo in
            while q lo > and-if q LogOp.size - body-log-open? depth 0 == and not end do
                q LogOp.size - q!
                q body-log-close? if 1 depth+! end
                q body-log-open? if -1 depth+! end
            end
            q lo > not if "L_list_0" ct-str ret end
        end
        q LogOp.size -
        dup @ 13 == if
            ct-tb-n @
            let o:LogOp s in
                "L_list_" tb-append o.a@ tb-dec s tb-take
            end
        else
            body-log-side
        end
    end
end

# An op of a line of a body's ops text (as the preview writes it).
[*, list:CtList, addr:ptr | n:int] -> [*]
word body-log-line
    let l ta tn in
        ta u8@ '"' == if
            l "literal" 1 ta tn ct-str body-log-string op-push
        elif ta tn num-line? if
            ta tn text-int if
                let v in l "literal" 0 v op-push end
            else
                drop l "literal" 7 0 op-push
            end
        elif tn 8 > and-if ta 8 "binding " s= end if
            l "binding" 1 ta 8 + tn 8 - ct-str op-push
        elif ta tn "syntax" s= if
            l "syntax" 7 0 op-push
        else
            l "word" 1 ta tn ct-str op-push
        end
    end
end

# The ops of a quotation's text (its lines, each after a newline and an
# indent).
[*, list:CtList, addr:ptr | n:int] -> [*]
word body-log-lines
    let l a n in
        0
        let i in
            while i n < do
                a i + u8@ '\n' == if
                    5 i+!
                else
                    i
                    while i n < and-if a i + u8@ '\n' != end do 1 i+! end
                    let st in
                        l a st + i st - body-log-line
                    end
                end
            end
        end
    end
end

# An op logged, as ct-definition-body gives it.
[*, list:CtList | rec:LogOp] -> [*]
word body-log-op
    let l r:LogOp in
        r body-log-side r.a@ r.n@
        let sd a n in
            r.kind@
            match
                [1] =>
                    sd if
                        # (a line of a compile-time body's: its text)
                        l sd str-text body-log-line
                    else
                        l "literal" 0 a op-push
                    end
                [2] => l "literal" 1 sd body-log-string op-push
                [3] =>
                    # (a compile-time body's list: its `[` and `]` lines; a
                    # quotation's ops: the lines of its text)
                    n 1 > and-if a u8@ '`' == end sd 0 != and if
                        l sd str-text body-log-lines
                    elif r body-log-open? if
                        l "list_begin" 1 sd op-push
                    elif r body-log-close? if
                        l "list_end" 1 r body-log-list op-push
                    else
                        l "word" 1 sd if sd else a n ct-str end op-push
                    end
                [4] => l "branch_zero" 1 r body-log-label op-push
                [5] => l "jump" 1 r body-log-label op-push
                [6] => l "label" 1 r body-log-label op-push
                [7] =>
                    map-make
                    let m in
                        m 1 "loop" ct-str 1 r body-log-label map-put
                        m 1 "end" ct-str 1 r body-log-end map-put
                        l "for_begin" 8 m op-push
                    end
                [8] =>
                    map-make
                    let m in
                        m 1 "loop" ct-str 1 r body-log-label map-put
                        m 1 "end" ct-str 1 r body-log-end map-put
                        l "for_end" 8 m op-push
                    end
                [9] => l "ret" 7 0 op-push
                [10] => l "match_select" 7 0 op-push
                [11] => l "match_leave" 7 0 op-push
                [12] => l "word_ptr" 1 a n ct-str op-push
                [13] =>
                    ct-tb-n @
                    let s in
                        "L_list_" tb-append a tb-dec
                        l "list_begin" 1 s tb-take op-push
                    end
                    # (a list compile-time code emitted: its label is its own)
                [14] => l "list_end" 1 r body-log-list op-push
                [15] => l "for_drop" 7 0 op-push
                [16] =>
                    sd and-if sd str-text drop u8@ '{' == end if
                        l "bss_list_literal" 7 0 op-push
                    else
                        l "literal" 7 0 op-push
                    end
                [_] =>
                    sd and-if sd str-text drop u8@ 1 == end if
                        # (a quotation's $( )'s start or end)
                        l "word" 1 sd op-push
                    elif sd if
                        l sd str-text 7 0 op-push
                    else
                        l "other" 7 0 op-push
                    end
            end
        end
    end
end

# The definition's ops as the parser made them, from the ops logged when it
# was read (0: none were).
[* | entry:Entry] -> [* | list:CtList]
word body-log-ops
    lw-rec
    let r:Def in
        r.logged@ 0 == if 0 ret end
        list-make r.ops@
        let ops p in
            while p r.ops_end@ < do
                ops p body-log-op
                LogOp.size p+!
            end
            ops
        end
    end
end

# A token a body's operations here do not show (control flow, a
# binding, a const or a macro: the ops ct-definition-body gives for them
# differ).
[*] -> [* | bool]
word body-op-unknown?
    tok @ tok-len @
    match
        ["break"] => 1 ["continue"] => 1
        ["in"] => 1 ["label"] => 1 ["goto"] => 1 ["["] => 1 ["]"] => 1
        ["{"] => 1 ["}"] => 1 ["end"] => 1 ["here"] => 1 ["\\"] => 1
        [_] => tok @ tok-len @ block-word-name?
    end
    dup if
        ret
    end
    drop
    tok @ u8@ '$' == if
        1 ret
    end
    find-word
    dup 0 == if
        ret
    end
    dup Entry.kind@ 1 == swap macro-entry? or
end

# The body's operations: a map of op and data each (for straight bodies)
[* | bool] -> [*]
word b-body-by-name-read
    cpop-target
    let e:Entry in
        e 0 == if
            7 0 cpush 0 cpush-int ret
        end
        # (the ops logged when it was read: as the parser made them, with the
        # token hooks and rewrites of then)
        e body-log-ops
        dup if
            2 swap cpush 1 cpush-int ret
        end
        drop
        e.ct@ 0 == if
            7 0 cpush 0 cpush-int ret
        end
        e.ct@ lex-state list-make tok-count @
        let r:CtBody c en l d mf t n tl ops otc in
            r lex-record
            begin
                token
                tok-len @ 0 == if
                    break
                end
                r.ends@ 7 == ";" tok= and if
                    break
                end
                r.ends@ 0 == "end" tok= and if
                    break
                end
                tok @ u8@ '"' == if
                    ops "literal" 1 decode-string ct-str op-push continue
                end
                tok @ u8@ '\'' == if
                    ops "literal" 0 char-value op-push continue
                end
                tok @ u8@ '`' == and-if bq-tok? end if
                    ops "syntax" 7 0 op-push continue
                end
                "ret" tok= if
                    ops "ret" 7 0 op-push continue
                end
                tok @ u8@ '&' == tok-len @ 1 > and if
                    ops "word_ptr" 1 tok @ 1 + tok-len @ 1 - ct-str op-push continue
                end
                parse-number if
                    let v in
                        ops "literal" 0 v op-push
                    end
                    continue
                end
                drop
                parse-float if
                    drop ops "literal" 7 0 op-push continue
                end
                drop
                body-op-unknown? if
                    # (the ops logged when it was read, else none)
                    e body-log-ops
                    dup if
                        >r
                        c en l d mf t n tl lex-leave
                        tok-count otc !
                        2 r> cpush 1 cpush-int ret
                    end
                    drop
                    "ct-definition-body-by-name: control flow, bindings, consts and macros are not taken"
                    fail-tok
                end
                ops "word" 1 tok @ tok-len @ ct-str op-push
            again
            c en l d mf t n tl lex-leave
            tok-count otc !
            2 ops cpush 1 cpush-int
        end
    end
end

# (a text read on its own: none of its tokens is a place the parser
# can be put at)
[* | bool] -> [*]
word b-body-by-name
    pl-off @ pl-off 1 ! >r b-body-by-name-read r> pl-off swap !
end

# A word that has a built-in of its name: the one that would run now.
[* | arg:int] -> [*]
word ct-call-or-builtin
    dup 32 shr 0xffff band over 48 shr rot 0xffffffff band dict +
    let id loc e in
        id e prefer-def? if
            e ct-call
        else
            id loc builtin-at
        end
    end
end

# The word compile-time code runs is compile-only and its body one
# call (of the built-in being called): the built-in is run directly, with no
# events of its own.
[*] -> [* | bool]
word one-call-word?
    cs-n @ 0 == if 0 ret end
    cs-n @ 1 - 8 * ct-cstack + @
    let e:Entry in
        e.flags@ 5 band 4 != if 0 ret end
        e.ct@ dup 0 == if drop 0 ret end
        CtBody.code@ dup 0 == if drop 0 ret end
        CgCode.count@ 2 ==
    end
end

# The built-in run, called from compiled code at the place loc
# (ct-locs; 0: none): a frame of the compile-time stack while it runs.
[*, id:int | loc:int] -> [*]
word builtin-at
    ct-op-loc @
    let id loc ol in
        # (--ct-break and ct.execute events: by the name it was called by)
        loc ct-breaks @ ct-exec-wanted? or and if
            ct-locs as CtPlace loc CtPlace.[] dup CtPlace.tok@ swap CtPlace.tok_len@
            let ba bn in
                ct-breaks @ if ba bn ct-break-check end
                ba bn ct-exec-quiet? not ct-exec-wanted? and one-call-word? not and if
                    ba bn ct-exec-begin
                    id loc builtin-run
                    ct-exec-end
                    ret
                end
            end
        end
        id loc builtin-run
    end
end

# builtin-at's run.
[*, id:int | loc:int] -> [*]
word builtin-run
    ct-op-loc @
    let id loc ol in
        ct-op-loc loc !
        bi-depth ct-sp @ ct-floor @ - Value.size / !
        # (emit runs with no frame of its own: its errors are the word's
        # running it)
        id 115 == if
            id builtin-cand
        else
            cs-n @ 8 * ct-cstack + loc 0x4000000000000000 bor !
            cs-n cs-n @ 1 + !
            id builtin-cand
            cs-n cs-n @ 1 - !
        end
        ct-op-loc ol !
    end
end

[*] -> [* | p:ptr:rax]
inline :asm ct-ms { lea rax, [rel l2s_vars + 0xe80] } ;         # a macro's state before a change to it

# A macro's parameters, body text and metadata.
[* | entry:Entry] -> [* | map:CtMap]
word macro-state
    map-make
    let e:Entry m in
        m "parameters" 2 e macro-param-list map-sput
        m "body" 1 e macro-body-text map-sput
        m "metadata" 8 e.asmtext@ dup 0 == if drop map-make end map-sput
        m
    end
end

# Where the definition a built-in changes is on the stack
# (under depth values; -1: not one that changes a definition).
[* | id:int] -> [* | depth:int]
word cand-update-depth
    match
        [154] => 1 [312] => 1 [155] => 1 [313] => 1 [156] => 0 [314] => 0
        [326] => 1 [327] => 1 [328] => 1 [329] => 1
        [_] => -1
    end
end

# A built-in run; when it changes a definition (its macro, flags,
# body, asm or preference) definition.candidates.changed {operation
# "update", ...} and definition.selection.changed after it.
[* | id:int] -> [*]
word builtin-cand
    dup cand-update-depth
    let id d in
        d 0 < if id ct-builtin ret end
        "definition.candidates.changed" ev-wanted? "definition.selection.changed" ev-wanted? or not if
            id ct-builtin ret
        end
        ct-sp @ ct-floor @ - Value.size / d <= if id ct-builtin ret end
        ct-sp @ d 1 + Value.size * - val@
        let k v in
            k 1 == if v str-text find-name elif k 11 == if v else 0 end
        end
        dup 0 == if drop id ct-builtin ret end
        id is? [154 | 312] if dup macro-state else 0 end ct-ms swap !
        dup def-record over dup Entry.name@ swap Entry.name_len@ find-name
        let e:Entry before prev in
            id ct-builtin
            ct-sp @ ct-floor @ - Value.size / 0 > if ct-sp @ Value.size - val@ else 7 0 end
            let okk okv in
                okk 0 == okv 0 != and not if ret end
            end
            # (the definition the name has now, when the change made one)
            e.seen@ 0 == if
                e.name@ e.name_len@ find-name dup 0 != if e! else drop end
            end
            e def-record e.name@ e.name_len@ find-name
            let after cur in
                # (a macro set to what it was: nothing changed)
                ct-ms @ if
                    e macro-entry? if
                        vq-strict 1 !
                        8 ct-ms @ 8 e macro-state val-eq?
                        vq-strict 0 !
                        if ret end
                    end
                end
                e before after prev cur update-events
            end
        end
    end
end

# definition.candidates.changed {operation
# "update"} of the definition changed (its records before and after, what
# its name selected before and selects now) and definition.selection.changed
# when that changed.
[*, entry:Entry, before:CtMap, after:CtMap, prev:Entry | cur:Entry] -> [*]
word update-events
    let e:Entry before after prev cur in
        "definition.candidates.changed" ev-wanted? if
            map-make
            let pl in
                pl "operation" 1 "update" ct-str map-sput
                pl "candidate" 11 e map-sput
                pl "candidate-before" 8 before map-sput
                pl "candidate-after" 8 after map-sput
                pl "name" 1 e.name@ e.name_len@ ct-str map-sput
                pl "previous-selected" prev map-handle
                pl "selected" cur map-handle
                "definition.candidates.changed" pl ev-publish-own
            end
        end
        e.name@ e.name_len@ prev cur "update" sel-event
    end
end

[*] -> [*]
word b-pick
    cpop-int
    dup 0 < over 1 + Value.size * ct-sp @ swap - ct-floor @ < or if
        dg-nostack 1 ! "[ct-argument-invalid] pick index out of range" fail
    end
    cslot cpush-at
end

[*] -> [*]
word b-rpick
    cpop-int
    dup 0 < over 1 + Value.size * ct-rp @ swap - ct-rstack < or if
        dg-nostack 1 ! "[ct-argument-invalid] rpick index out of range" fail
    end
    1 + Value.size * ct-rp @ swap -
    cpush-at
end

[*] -> [*]
word b-rswap
    ct-rp @ ct-rstack - 32 < if
        "rswap needs two return stack cells" fail
    end
    rpop rpop
    let bk bp ak ap in
        bk bp rpush ak ap rpush
    end
end


# tokens and Syntax

[*] -> [*]
word b-token-with-lexeme
    1 cpop-kind 3 cpop-kind
    let s t in
        64 ct-alloc
        dup t swap 64 copy-bytes
        dup s !
        3 swap cpush
    end
end

# The list's i-th value is the `(` of a q( written so: another word than
# the `q (` of a program with a word q.
[*, list:CtList | i:int] -> [* | bool]
word q-paren?
    let l i in
        i 0 > and-if l i 1 - list-at Value.kind@ 3 == l i list-at Value.kind@ 3 == and end not if 0 ret end
        l i 1 - list-at Value.payload@ l i list-at Value.payload@
        let q:TokenValue p:TokenValue in
            q.at@ dup 0 != swap 1 + p.at@ == and not if 0 ret end
            q.text@ str-text "q" s= p.text@ str-text "(" s= and
        end
    end
end

[*] -> [*]
word b-list-syntax
    2 cpop-kind ct-tb-n @
    let l:CtList s in
        o-init so-obn @
        let b in
            l.count@ for
                l l.count@ r@ - list-at val@
                over 3 != if
                    "list>syntax: a value that is not a token" fail-tok
                end
                ct-tb-n @ s - 0 2 pick 0 ob-add
                ct-render
                r@ 1 > if
                    l l.count@ r@ - 1 + q-paren? not if 32 tb-byte end
                end
            end
            s tb-take dup b ob-take
            4 swap cpush
        end
    end
end

# Syntax (or a token, as Syntax).
[*] -> [* | rec:StrRec]
word cpop-syntax
    cpop syntax-check nip
end

# A syntax value, else an error ("WORD expects a syntax value, got KIND": a
# token is not one).
[*, kind:int | payload:any] -> [*, kind:int | payload:any]
word syntax-check
    over 4 == if ret end
    over ct-tb-n @
    let k s in
        "[ct-argument-type] " tb-append tb-top-frame " expects a Syntax value, got " tb-append
        k kind-text tb-append
        s tb-take str-text fail
    end
end

# syntax-check of emit's value (emit runs with no frame of its own: its name
# said).
[*, kind:int | payload:any] -> [*, kind:int | payload:any]
word emit-syntax-check
    over 4 == if ret end
    over ct-tb-n @
    let k s in
        "[ct-argument-type] emit expects a Syntax value, got " tb-append
        k kind-text tb-append
        s tb-take str-text fail
    end
end

[*] -> [*]
word b-syntax-concat
    cpop-syntax cpop-syntax ct-tb-n @
    let b a:StrRec s in
        a str-text tb-append 32 tb-byte b str-text tb-append
        o-init so-obn @
        let ob in
            a so-get 0 ob-copy
            b so-get a.len@ 1 + ob-copy
            s tb-take dup ob ob-take
            4 swap cpush
        end
    end
end

# source cursors

[*] -> [*]
word b-cursor-new
    cpop cpop
    let pk pv tk tv in
        tk 1 != if
            tk tv "[source-cursor-invalid-argument] source-cursor-new: source text must be a string" 0 type-fail
        end
        pk 1 != if
            pk pv "[source-cursor-invalid-argument] source-cursor-new: path must be a string" 0 type-fail
        end
        pv tv
    end
    let path text in
        Cursor.size ct-alloc
        let c:Cursor in
            text c.text! 0 c.at! 0 c.byte! path c.name!
            5 c cpush
        end
    end
end

# One code point on.
[* | cursor:Cursor] -> [*]
word cursor-step
    dup Cursor.at@ 1 + over swap Cursor.at!
    dup Cursor.byte@ over Cursor.text@ str-text drop + utf8-len
    over Cursor.byte@ + over Cursor.text@ StrRec.len@ min
    Cursor.byte!
end

[*] -> [*]
word b-cursor-read
    5 cpop-kind
    dup cursor-cp
    let c cp in
        c cursor-step
        5 c cpush cp cpush-int
    end
end

[*] -> [*]
word b-cursor-slice
    cpop cpop 5 cpop-kind
    let ek ev sk sv c:Cursor in
        # (start checked first)
        sk sv "start" cursor-int ek ev "end" cursor-int swap
        let e s in
            c s e "source-cursor-slice" cursor-range-check
            c.text@ str-text
            let a n in
                a n s cp-offset
                a n e cp-offset
                let from to in
                    1 a from + to from - ct-str cpush
                end
            end
        end
    end
end

[*] -> [*]
word b-cursor-set-pos
    cpop 5 cpop-kind
    let ik iv c:Cursor in
        ik iv "offset" cursor-int
    let i in
        c i "source-cursor-set-pos" "offset" cursor-off-check
        i c.at!
        c.text@ str-text i cp-offset c.byte!
        5 c cpush
    end
    end
end

# the parser

[*] -> [*]
word b-consume
    flush-direct
    # (a backtick is a token of its own: the parser, not the reader, makes a
    # quotation of what is between two)
    made-next if 3 tok-value cpush ret end
    raw-bq 1 !
    token
    raw-bq 0 !
    tok-len @ 0 == if
        "ct-parser-consume: unexpected end of input" fail
    end
    "`" tok= if bq-note end
    3 tok-value cpush
end

# A list of lines, the output's data, bss or
# text preamble.
[*, base:ptr, count-addr:ptr, addr:ptr | n:int] -> [*]
word ct-output-lines
    let b na wa wn in
        cpop
        over 2 != if
            ct-tb-n @
            let k v s in
                "[ct-argument-type] " tb-append wa wn tb-append ": fragment-list must be a list of strings, got " tb-append
                k kind-text tb-append
                s tb-take str-text fail-tok
            end
        end
        nip 0
        let l:CtList i in
            while i l.count@ < do
                l i list-at Value.kind@ 1 != if
                    ct-tb-n @
                    let s in
                        "[ct-argument-type] " tb-append
                        wa wn tb-append ": element " tb-append i tb-dec " is " tb-append
                        l i list-at Value.kind@ kind-text tb-append ", expected a string" tb-append
                        s tb-take str-text fail-tok
                    end
                end
                1 i+!
            end
            0 i!
            while i l.count@ < do
                1 l i list-at Value.payload@ cpush
                b na ct-output-line
                1 i+!
            end
        end
    end
end

# The tokens' Syntax.
[* | list:CtList] -> [* | syntax:any]
word tokens-syntax
    2 swap cpush b-list-syntax cpop nip
end

# syntax-get [*, syntax:any | index:int] -> [* | token:any]
[*] -> [*]
word b-syntax-get
    "[ct-argument-type] syntax-get expects an integer index" 0 cpop-int-as cpop-syntax syntax-tokens
    let i l:CtList in
        i 0 < if
            l.count@ i+!
        end
        i 0 < i l.count@ >= or if
            "syntax-get: index out of range" fail-tok
        end
        l i list-at val@ cpush
    end
end

# syntax-slice [*, syntax:a, start:any | end:any] -> [* | syntax:a]
[*] -> [*]
word b-syntax-slice
    "[ct-argument-type] syntax-slice expects an integer index" 0 cpop-int-as
    "[ct-argument-type] syntax-slice expects an integer index" 0 cpop-int-as cpop-syntax syntax-tokens list-make
    let e st l:CtList out in
        st l.count@ slice-bound
        let i in
            while i e l.count@ slice-bound < do
                out l i list-at val@ list-push
                1 i+!
            end
        end
        out tokens-syntax 4 swap cpush
    end
end

# A string's or token's text.
[*, kind:int | payload:any] -> [*, addr:ptr | n:int]
word lexeme-of
    let k v in
        k 1 == if
            v str-text ret
        end
        k 3 == if
            v TokenValue.text@ str-text ret
        end
        k v "[ct-argument-type] ct-parser-expected expects a string, token, or list of them" 0 type-fail
        0 0
    end
end

# ct-parser-expected: [* | expected:any] -> [*, token:any | found:any], the next token,
# when it is one of those (it is not read)
[*] -> [*]
word b-expected
    flush-direct
    cpop
    let k v in
        k 2 == if
            v CtList.count@ 0 == if
                "[ct-argument-invalid] ct-parser-expected: expected list must not be empty" fail-tok
            end
            v
        else
            list-make dup k v list-push
        end
        lex-state tok-count @
        let l:CtList c e ln d mf t n tl otc in
            token
            tok-len @ 0 != if
                0
                let i in
                    while i l.count@ < do
                        l i list-at val@ lexeme-of tok @ tok-len @ s= if
                            3 tok-value
                            c e ln d mf t n tl lex-leave tok-count otc !
                            cpush 1 cpush-int ret
                        end
                        1 i+!
                    end
                end
            end
            c e ln d mf t n tl lex-leave tok-count otc !
            7 0 cpush 0 cpush-int
        end
    end
end

# ct-parser-collect-until: [* | delimiter:any] -> [*, tokens:any | found:any]
[*] -> [*]
word b-collect-until
    flush-direct
    cpop-text list-make 0
    let da dn l found in
        dn 0 == if
            "ct-parser-collect-until: delimiter must not be empty" fail-tok
        end
        begin
            token
            tok-len @ 0 == if
                break
            end
            tok @ tok-len @ da dn s= if
                1 found! break
            end
            l 3 tok-value list-push
        again
        2 l cpush found cpush-int
    end
end

# ct-parser-collect-balanced [*, open:any | close:any] -> [*, tokens:any | found:any]
[*] -> [*]
word b-collect-balanced
    flush-direct
    cpop-text cpop-text list-make 0 0
    let ca cn oa on l depth found in
        on 0 == cn 0 == or if
            "ct-parser-collect-balanced: delimiter must not be empty" fail-tok
        end
        begin
            token
            tok-len @ 0 == if
                break
            end
            tok @ tok-len @ ca cn s= if
                depth 0 == if
                    1 found! break
                end
                -1 depth+!
            else
                oa on ca cn s= not tok @ tok-len @ oa on s= and if
                    1 depth+!
                end
            end
            l 3 tok-value list-push
        again
        2 l cpush found cpush-int
    end
end

# A line of the output's data or bss.
[*, base:ptr | count-addr:ptr] -> [*]
word ct-output-line
    let b na in
        cpop
        over 1 != if
            ct-tb-n @
            let k v s in
                "[ct-argument-type] " tb-append tb-top-frame ": fragment must be a string, got " tb-append
                k kind-text tb-append
                s tb-take str-text fail-tok
            end
        end
        nip str-text
        let a n in
            # (its piece: see l2s_data.sl)
            b ct-data == if 0 na @ data-piece elif b ct-bss == if 1 na @ data-piece end
            a b na @ + n copy-bytes
            b na @ + n + '\n' u8!
            na na @ n + 1 + !
        end
    end
end

[*] -> [*]
word b-emit
    ct-tb-n @
    let s in
        o-init ro-save
        ro-on 1 ! ro-tb s ! ro-eb ct-eb-n @ !
        cpop emit-syntax-check ct-render
        ro-restore
        ct-tb s + ct-eb ct-eb-n @ + ct-tb-n @ s - copy-bytes
        ct-eb-n ct-eb-n @ ct-tb-n @ s - + !
        ct-eb ct-eb-n @ + '\n' u8!
        ct-eb-n ct-eb-n @ 1 + !
        ct-tb-n s !
    end
end

# gensym: the prefix made a name ([A-Za-z0-9_], trimmed of '_', "g" when
# empty, "g_" before a leading digit), then "_N", N counted on past the names
# already defined
[*] -> [*]
word b-gensym
    cpop-text ct-tb-n @ 0 0
    let a n s b e in
        n e!
        while b e < and-if a b + u8@ gs-char '_' == end do 1 b+! end
        while e b > and-if a e + 1 - u8@ gs-char '_' == end do -1 e+! end
        e b == if
            'g' tb-byte
        else
            a b + u8@ c-digit? if "g_" tb-append end
            b
            let i in
                while i e < do a i + u8@ gs-char tb-byte 1 i+! end
            end
        end
        '_' tb-byte ct-tb-n @
        1
        let m go in
            while go do
                ct-tb-n m !
                ct-gensym ct-gensym @ 1 + !
                ct-gensym @ tb-dec
                ct-tb s + ct-tb-n @ s - find-name 0 != go!
            end
        end
        1 s tb-take cpush
    end
end

# A name's byte for gensym (one not [A-Za-z0-9_] made '_').
[* | c:int] -> [* | c:int]
word gs-char
    dup c-digit? over 'a' >= 2 pick 'z' <= and or over 'A' >= 2 pick 'Z' <= and or over '_' == or not if
        drop '_'
    end
end

[*] -> [*]
word b-static-assert
    "[ct-argument-type] static-assert expects a boolean or integer condition" 0 cpop-int-as 0 == if
        ct-tb-n @
        let s in
            "static assertion failed" tb-append
            ct-op-loc @ if
                ct-locs as CtPlace ct-op-loc @ CtPlace.[]
                let l:CtPlace in
                    " at " tb-append l.file@ file-abs-path str-text tb-append ":" tb-append
                    l.line@ tb-dec ":" tb-append l.col@ tb-dec
                end
            end
            s tb-take str-text fail
        end
    end
end

# static-assert's body, and where the parser is after its `end`.
struct SaBody
    field body CtBody
    field cur ptr
    field end ptr           # src-end
    field line int
    field depth int         # mdepth
    field spare int
end

# static-assert's body read: the parser's place after its `end`, kept in
# its record.
[* | rec:CtBody] -> [*]
word sa-body-end
    as SaBody let r:SaBody in
        cur @ r.cur!
        src-end @ r.end!
        lineno @ r.line!
        mdepth @ r.depth!
    end
end

[*] -> [*]
word sa-no-end
    cur-def 0 !
    "[parser-directive-invalid] static-assert has no 'end': static-assert CODE \"message\" end"
    fail-at-dsp
end noreturn

# static-assert's body read to the input's end (ending 4): its error.
[*, ending:a | rec:CtBody] -> [* | ending:a]
word sa-eof-check
    CtBody.until@ -1 == over 4 == and if sa-no-end end
end

# A definition of static-assert's code, in no list of the program's words.
[* | rec:CtBody] -> [* | entry:Entry]
word sa-entry
    Entry.size ct-alloc
    let r e:Entry in
        e Entry.size 0 fill-bytes
        "static-assert" e.name_len! e.name!
        6 e.kind!
        -1 e.label!
        r e.ct!
        4 e.flags!
        e
    end
end

# The assertion's error, at the static-assert, with its message.
[* | msg:StrRec] -> [*]
word sa-fail
    ct-tb-n @
    let m:StrRec s in
        "[static-assertion-failed] static assertion failed" tb-append
        m StrRec.len@ if ": " tb-append m str-text tb-append end
        # (the parser's error: it goes on after it)
        qerr 1 !
        s tb-take str-text fail-at-dsp
    end
end noreturn

# The values static-assert's code left, from the stack's place floor on:
# a condition and the message.
[* | floor:Value] -> [*]
word sa-check
    let fl:Value in
        ct-sp @ fl - Value.size /
        let n in
            n 1 < or-if ct-sp @ Value.size - Value.kind@ 1 != end if
                "[parser-directive-invalid] static-assert needs a message before its 'end': static-assert CODE \"message\" end"
                fail-at-dsp
            end
            n 2 != if
                ct-tb-n @
                let s in
                    "[parser-directive-invalid] static-assert's code must leave one value, the condition, before the message; it left " tb-append
                    n 1 - tb-dec
                    s tb-take str-text fail-at-dsp
                end
            end
        end
        fl.kind@ if
            ct-tb-n @
            let s in
                "[ct-argument-type] static-assert expects a boolean or integer condition, got " tb-append
                fl.kind@ kind-text tb-append
                s tb-take str-text fail-at-dsp
            end
        end
        fl.payload@ 0 == if fl 1 Value.[] Value.payload@ sa-fail end
    end
end

# The line starts with a definition's or an import's word.
[*, addr:ptr | n:int] -> [* | bool]
word sa-form?
    let a n in
        n 5 >= and-if a 5 "word " s= end
        n 7 >= and-if a 7 "import " s= a 7 "inline " s= or end or
        n 5 >= and-if a 5 ":asm " s= end or
        n 6 >= and-if a 6 "macro " s= a 6 "const " s= or end or
        n 7 >= and-if a 7 "extern " s= a 7 "struct " s= or end or
    end
end

# static-assert's code, up to its `end`, has no line that starts a
# definition: that end is another's.
[*, start:ptr | end:ptr] -> [*]
word sa-close-check
    over
    let s e p in
        while p e < do
            while p e < and-if p u8@ ' ' == p u8@ '\t' == or end do 1 p+! end
            p e p - sa-form? if sa-no-end end
            while p e < and-if p u8@ '\n' != end do 1 p+! end
            1 p+!
        end
    end
end

# "static-assert CODE "message" end" at the top level: the code read as a
# compile-only word's body and run at once; it leaves a condition, and the
# message, which is the error's when the condition is false. Nothing is
# added to the program. (`cond static-assert` in compile-time code is the
# built-in, b-static-assert.)
[*] -> [*]
word compile-static-assert
    SaBody.size ct-alloc dup SaBody.size 0 fill-bytes
    dup SaBody.body.addr cur @ lineno @
    let r:SaBody b:CtBody c l in
        c b.start!
        src-end @ b.end!
        l b.line!
        file @ b.file!
        rw-epoch @ b.epoch!
        -1 as ptr b.until!
        b sa-entry
        cur-def @
        let e od in
            cur-def e !
            b ct-eager
            r.end@ src-end @ == if c r.cur@ sa-close-check end
            cur r.cur@ ! src-end r.end@ ! lineno r.line@ ! mdepth r.depth@ !
            cur-def od !
            ct-floor @ ct-args @ ct-eb-base @ emit-direct @ ct-sp @
            let ofl oargs oeb odir osp in
                ct-floor osp !
                ct-args 0 ! emit-direct 0 !
                ct-eb-base ct-eb-n @ !
                e ct-call
                # (at the `end`, where the parser goes on after an error)
                cur r.cur@ 3 - !
                osp sa-check
                cur r.cur@ !
                ct-eb-n ct-eb-base @ !
                ct-sp osp ! ct-floor ofl ! ct-args oargs ! ct-eb-base oeb ! emit-direct odir !
            end
        end
    end
end

# What compile-time code did, for an eval that failed (libl2s.sl's
# ev-release): the runs of it, those of :asm words, and what may be known
# where only the program looks (a table of l2s's, C's memory) and stays
# when the eval ends.
global ct-ran-n
global ct-asm-n
global ct-held-n

# Compile-time code changes the definition: one from before the eval whose
# text is read stays changed when it fails.
[* | entry:Entry] -> [*]
word ct-held-entry
    dup if entry-no text-floor @ < if ct-held-n 1 +! end else drop end
end

# The built-in leaves something in a table that an eval's failure does not
# undo (one that changes a definition: see ct-held-entry).
[* | id:int] -> [* | bool]
word b-held?
    match
        [209] => 1 [212] => 1 [237..243] => 1 [256..258] => 1 [260] => 1 [262] => 1 [269] => 1 [271] => 1 [274..277] => 1
        [314] => 1 [317] => 1 [319] => 1 [335..337] => 1 [340] => 1 [343] => 1 [346] => 1 [401] => 1 [414..416] => 1
        [423..427] => 1 [_] => 0
    end
end

[* | id:int] -> [*]
word ct-builtin
    dup 150 >= if dup b-held? if ct-held-n 1 +! end end
    match
        [1] => 0 cslot cpush-at
        [2] => cpop drop drop
        [3] => b-swap
        [4] => 1 cslot cpush-at
        [5] => b-rot
        [6] => b-unrot
        [7] => b-swap cpop drop drop
        [8] => b-tuck
        [9] => 1 cslot cpush-at 1 cslot cpush-at
        [10] => cpop drop drop cpop drop drop
        [11] => b-pick
        [12] => cpop rpush
        [13] => "r>" rstack-need rpop cpush
        [14] => ct-rp @ 16 - cpush-at
        [15] => "rdrop" rstack-need rpop drop drop
        [16] => b-rpick
        [17] => b-rswap
        [20] => "+" cpop-cells + cpush-int
        [21] => "-" cpop-cells - cpush-int
        [22] => "*" cpop-cells * cpush-int
        [23] => "/" b-div / cpush-int
        [24] => "%" b-div % cpush-int
        [25] => b-eq
        [26] => b-eq cpop-int not cpush-int
        [27] => "<" cpop-cells < cpush-int
        [28] => ">" cpop-cells > cpush-int
        [29] => "<=" cpop-cells <= cpush-int
        [30] => ">=" cpop-cells >= cpush-int
        [31] => cpop-flag cpop-flag and cpush-int
        [32] => cpop-flag cpop-flag or cpush-int
        [33] => cpop-flag not cpush-int
        [34] => cpop-ints band cpush-int
        [35] => cpop-ints bor cpush-int
        [36] => cpop-ints swap shl cpush-int
        [37] => cpop-ints swap shr cpush-int
        [38] => cpop-int 0 swap - cpush-int
        [39] => cpop-int dup 0 < if 0 swap - end cpush-int
        [40] => cpop-ints min cpush-int
        [41] => cpop-ints max cpush-int
        [42] => b-fetch
        [43] => b-store
        [50] => b-string-append
        [51] => cpop-text cp-count cpush-int
        [52] => cpop-text cpop-text s= cpush-int
        [53] => b-string-split
        [54] => b-starts-with
        [55] => b-ends-with
        [56] => b-contains
        [57] => b-int-string
        [58] => b-try-int
        [59] => b-identifier
        [60] => b-string-join
        [61] => b-string-strip
        [62] => 0 b-string-case
        [63] => 1 b-string-case
        [64] => 1 cpop-kind @ cpush-int
        [65] => b-string-replace
        [66] => b-lexeme
        [70] => b-list-new
        [71] => b-list-append
        [72] => b-list-get
        [73] => b-list-set
        [74] => 2 cpop-kind @ cpush-int
        [75] => 2 cpop-kind @ 0 == cpush-int
        [76] => 2 cpop-kind 0 list-take
        [77] => 2 cpop-kind 1 list-take
        [78] => 2 cpop-kind dup @ 0 == if "[ct-collection-empty] list-peek-front: list is empty" fail-tok end
                0 list-at cpush-at
        [79] => b-list-push-front
        [80] => 2 cpop-kind dup @ 0 == if "[ct-collection-empty] list-last: list is empty" fail-tok end
                dup @ 1 - list-at cpush-at
        [81] => 2 cpop-kind dup 0 ! 2 swap cpush
        [82] => b-list-reverse
        [83] => b-list-clone
        [84] => b-list-extend
        [85] => cpop 2 cpop-kind rot rot list-index 0 >= cpush-int
        [86] => b-list-find
        [87] => b-list-insert
        [88] => b-list-remove
        [89] => b-list-slice
        [99] => 2 cpop-kind list-deep 2 swap cpush
        [90] => 1 3 cpop-kind @ cpush
        [91] => b-token-with-lexeme
        [92] => 3 cpop-kind TokenValue.line@ cpush-int
        [93] => cpop drop 3 == cpush-int
        [94] => b-list-syntax
        [95] => 2 cpop-syntax syntax-tokens cpush
        [96] => b-syntax-concat
        [97] => cpop-syntax syntax-tokens @ cpush-int
        [98] => 3 cpop-kind TokenValue.col@ cpush-int
        [100] => b-cursor-new
        [101] => 5 cpop-kind cursor-cp cpush-int
        [102] => 5 cpop-kind cursor-eof? cpush-int
        [103] => b-cursor-read
        [104] => 5 cpop-kind Cursor.at@ cpush-int
        [105] => b-cursor-slice
        [106] => b-cursor-set-pos
        [110] => b-consume
        [111] => b-peek
        [112] => flush-direct lex-state tok-count @ >r ahead-token tok-len @ 0 == >r lex-leave r> tok-count r> ! cpush-int
        [113] => ct-data ct-data-n ct-output-line
        [114] => ct-bss ct-bss-n ct-output-line
        [115] => b-emit
        [116] => 3 tok-value cpush
        [117] => b-inject
        [118] =>
            cpop-vm-string str-text
            raised-note
            ct-tb-n @
            let a n s in
                a n msg-code? not if "[ct-parser-error-raised] " tb-append end
                a n tb-append
                s tb-take str-text fail-at-dsp
            end
        [120] => 7 0 cpush
        [121] => cpop drop 7 == cpush-int
        [122] => b-gensym
        [123] => b-static-assert
        [130] => 8 map-make cpush
        [131] => b-map-set
        [132] => b-map-get
        [133] => b-map-has
        [134] => 8 cpop-kind CtMap.keys@ CtList.count@ cpush-int
        [135] => 8 cpop-kind CtMap.keys@ CtList.count@ 0 == cpush-int
        [136] => 8 cpop-kind dup CtMap.keys@ 0 CtList.count! dup CtMap.vals@ 0 CtList.count! dup 0 CtMap.index! 8 swap cpush
        [137] => 2 8 cpop-kind @ list-copy cpush
        [138] => 2 8 cpop-kind dup bc-map-times CtMap.vals@ list-copy cpush
        [139] => b-map-clone
        [140] => b-map-delete
        [141] => b-map-merge
        [150] => b-def-exists
        [151] => 1 0 0 ct-str cpush b-def-names
        [152] => b-def-names
        [153] => 0 b-macro-get
        [154] => 0 b-macro-set
        [155] => 0 b-set-body
        [156] => 0 b-prefer-l2
        [157] => 0 b-asm-by-name
        [158] => 0 b-body-by-name
        [160] => b-frame-new
        [161] => b-control-set
        [162] => 1 b-control-get
        [163] => 0 b-control-get
        [164] => b-add-close-op
        [165] => "ct-control-push" cpop-frame frame-push
        [166] => 8 frame-pop cpush [454] => 8 frame-take cpush [455] => b-block-define [456] => b-modifier-word
        [167] => frame-peek cpush
        [168] => frame-depth cpush-int
        [169] => b-label-new
        [170] => b-op-emit
        [171] => b-block-opener
        [172] => 1 b-override
        [173] => 0 b-override
        [174] => tok-line @ cpush-int
        [180] => 0 0 b-rw-add
        [181] => 0 1 b-rw-add
        [182] => 1 0 b-rw-add
        [183] => 1 1 b-rw-add
        [184] => b-rw-remove
        [185] => 0 b-rw-clear
        [186] => 1 b-rw-clear
        [187] => 0 b-rw-list
        [188] => 1 b-rw-list
        [189] => rw-init rw-loopdet
                 "[rewrite-control-invalid] ct-rewrite-set-loop-detection: enabled must be an integer or boolean"
                 0 cpop-int-as 0 != !
        [190] => rw-init rw-loopdet @ cpush-int
        [191] => rw-lp-block RuleLoops.reports@ dup 0 == if drop list-make end 2 swap deep-copy cpush
        [192] => rw-lp-block RuleLoops.reports@ dup if dup @ swap 0 ! else drop 0 end cpush-int
        [193] => b-rw-max-steps
        [194] => rw-init rw-max @ cpush-int
        [195] => b-rw-set-pipeline
        [196] => b-rw-pipelines
        [197] => b-rw-scope-push
        [198] => b-rw-scope-pop
        [199] => 0 b-rw-run
        [200] => 1 b-rw-run
        [201] => "priority" b-rw-set
        [202] => "enabled" b-rw-set
        [203] => "pipeline" b-rw-set
        [204] => "guard" b-rw-set
        [205] => "priority" b-rw-get
        [206] => "enabled" b-rw-get
        [207] => "pipeline" b-rw-get
        [208] => "guard" b-rw-get
        [209] => 0 b-unregister
        [210] => b-remaining
        [211] => exp-limit @ dup 0 == if drop 256 end cpush-int
        [212] => b-exp-limit
        [213] => b-lang-create
        [214] => "ct-lang-exists?" "pack name" cpop-pack-name lang-find 0 != cpush-int
        [215] => "ct-lang-activate" 1 b-lang-set-active
        [216] => "ct-lang-deactivate" 0 b-lang-set-active
        [217] => b-lang-status
        [218] => "ct-lang-register-macro" 1 b-lang-adopt
        [219] => "ct-lang-register-word" 0 b-lang-adopt
        [220] => b-hook-add
        [221] => b-hook-remove
        [222] => 1 1 1 b-rw-add-own
        [223] => 0 1 1 b-rw-add-own
        [224] => 0 b-lang-list
        [225] => 1 b-lang-list
        [226] => b-lang-set-meta
        [227] => b-lang-get-meta
        [228] => "priority" b-hook-set
        [229] => "enabled" b-hook-set
        [230] => b-res-set-priority
        [231] => b-res-get-priority
        [232] => b-res-unregister
        [233] => b-lang-remove
        [234] => "ct-lang-active?" "pack name" cpop-pack-name lang-find dup if pack-active? end cpush-int
        [235] => b-set-token-hook
        [236] => rw-hook-changed tok-hook 0 !
        [237] => ct-pre ct-pre-n ct-output-line
        [238] => out-gen out-gen @ 1 + ! ct-pre-n out-pre-floor @ ! ct-pre ct-pre-n "ct-output-set-text-preamble" ct-output-lines
        [239] => out-gen out-gen @ 1 + ! ct-pre-n out-pre-floor @ !
        [240] => out-gen out-gen @ 1 + ! ct-data-n out-data-floor @ ! ct-data ct-data-n "ct-output-set-data" ct-output-lines
        [241] => out-gen out-gen @ 1 + ! ct-data-n out-data-floor @ !
        [242] => out-gen out-gen @ 1 + ! ct-bss-n out-bss-floor @ ! bss-set 1 ! ct-bss ct-bss-n "ct-output-set-bss" ct-output-lines
        [243] => out-gen out-gen @ 1 + ! ct-bss-n out-bss-floor @ ! bss-set 1 !
        [244] => b-syntax-get
        [245] => b-syntax-slice
        [246] => b-collect-until
        [247] => b-collect-balanced
        [248] => b-expected
        [249] => b-event-new
        [250] => "event-name" cpop-event "event" map-lookup drop cpush
        [251] => "event-payload" cpop-event "payload" map-lookup drop cpush
        [252] => b-event-payload-get
        [253] => b-event-payload-set
        [254] => bc-fx 1 ! "event-timestamp" cpop-event "timestamp_ns" map-lookup cpush-int-after
        [255] => b-event-subscribe
        [256] => b-event-unsubscribe
        [257] => b-event-emit
        [258] => b-event-emit-object
        [259] => events-off @ not cpush-int
        [260] => b-event-set-enabled
        [261] => evs-fd @ 0 != events-off @ not and evs-off @ not and cpush-int
        [262] => b-event-stream-set-enabled
        [263] => b-repr
        [264] => b-get-pos
        [265] => b-set-pos
        [266] =>
            cpop swap dup 0 != if
                ct-tb-n @
                let v k s in
                    "[ct-argument-type] ct-rng-seed: seed must be an integer, got " tb-append k kind-text tb-append
                    s tb-take str-text fail
                end
            end
            drop rng-seed
        [267] => b-rng-int
        [268] => b-rng-range
        [269] => 0 b-clone
        [270] => 0 b-rename
        [271] => b-predeclare
        [272] => b-rec-list [273] => b-rec-get [274] => b-rec-jump [275] => b-rec-resume
        [276] => b-rec-get-limit [277] => b-rec-set-limit
        [278] => "severity" b-diag-field [279] => "code" b-diag-field
        [280] => "category" b-diag-field [281] => "phase" b-diag-field
        [282] => "message" b-diag-field [283] => "primary" b-diag-field
        [284] => "related" b-diag-field [285] => b-register-source
        [286] => "ct-diagnostic-error" cpop-string-for
                 ct-tb-n @
                 let m s in
                     "[ct-diagnostic-raised] " tb-append m str-text tb-append
                     s tb-take str-text fail
                 end
        [287] => "ct-diagnostic-error-at" b-error-at [288] => "ct-parser-error-at" b-error-at
        [289] => b-diag-warning [290] => b-diag-note [291] => b-diag-list
        [292] => b-diag-raise [293] => b-diag-new
        [295] => b-token-origin [296] => b-token-from-origin [297] => b-token-slice
        [298] => b-token-chain
        [299] => "path" "source-origin-path" b-origin-field
        [300] => "start" "source-origin-start" b-origin-field
        [301] => "end" "source-origin-end" b-origin-field
        [302] => "start_line" "source-origin-start-line" b-origin-field
        [303] => "start_column" "source-origin-start-column" b-origin-field
        [304] => "end_line" "source-origin-end-line" b-origin-field
        [305] => "end_column" "source-origin-end-column" b-origin-field
        [306] => "kind" "expansion-frame-kind" b-frame-field
        [307] => "name" "expansion-frame-name" b-frame-field
        [308] => "call-site" "expansion-frame-call-site" b-frame-field
        [309] => "definition-origin" "expansion-frame-definition-origin" b-frame-field
        [310] => b-cursor-span
        [311] => 1 b-macro-get [312] => 1 b-macro-set [313] => 1 b-set-body
        [314] => 1 b-prefer-l2 [315] => 1 b-asm-by-name [316] => 1 b-body-by-name
        [317] => 1 b-clone [318] => 1 b-rename [319] => 1 b-unregister
        [320] => 1 b-def-get [321] => 0 b-def-get [322] => 1 b-def-source [323] => 0 b-def-source
        [324] => "ct-definition-set-priority" 1 b-def-set-priority
        [325] => "ct-definition-set-priority-by-name" 0 b-def-set-priority
        [326] => "ct-definition-set-flags" 1 b-def-set-flags
        [327] => "ct-definition-set-flags-by-name" 0 b-def-set-flags
        [328] => "ct-definition-set-asm" 1 b-def-set-asm
        [329] => "ct-definition-set-asm-by-name" 0 b-def-set-asm
        [330] => b-def-candidates [331] => b-def-effect [332] => b-def-set-effect
        [333] => b-checkpoint [334] => b-restore [335] => b-session-begin
        [336] => b-session-commit [337] => b-session-rollback [338] => b-parser-slice
        [339] => b-parser-tail [340] => b-unregister-opener [341] => b-macro-context
        [342] => b-tokenizer-get-config [343] => b-tokenizer-set-config
        [344] => b-tokenizer-run [345] => b-meta-source [346] => b-def-set-rstack-effect
        [347] => b-modifier-define [348] => 0 b-modifier-ctx [349] => 1 b-modifier-ctx
        [350] => "ct-modifier-error" cpop-string-for str-text md-ctx-fail
        [351] => b-modifier-warning [352] => b-modifier-later
        [353] => 0 b-def-read [354] => 1 b-def-read [355] => 2 b-def-read [356] => 3 b-def-read
        [357] => 4 b-def-read [358] => 5 b-def-read [359] => 6 b-def-read [360] => 7 b-def-read
        [361] => 0 b-def-write [362] => 1 b-def-write [363] => 2 b-def-write [364] => 3 b-def-write
        [365] => 4 b-def-write [366] => 5 b-def-write [367] => 6 b-def-write [368] => b-defs-tagged [369] => b-parser-warning
        [401] => b-program-add-source
        [402] => 0 b-program-model [403] => 1 b-program-model [459] => b-program-type [404] => 2 b-program-model [405] => 3 b-program-model
        [406] => 4 b-program-model [407] => 5 b-program-model [408] => 6 b-program-model [409] => 7 b-program-model
        [410] => b-event-current [411] => b-plugin-arg
        [412] => 0 b-def-tree [413] => 1 b-def-tree [414] => 2 b-def-tree
        [415] => 0 b-lint [416] => 1 b-lint [417] => 2 b-lint [418] => 3 b-lint [419] => 4 b-lint [420] => 5 b-lint
        [421] => 6 b-lint [422] => 7 b-lint
        [423] => b-program-at-start [424] => b-program-frame-table
        [425] => b-program-point-code [436] => b-program-point-blocks [426] => b-program-points [427] => b-file-write
        [428] => b-program-call-lines [429] => 8 b-lint [430] => 9 b-lint [431] => 10 b-lint
        [440] => 0 b-expand [441] => 1 b-expand [442] => 2 b-expand [443] => 3 b-expand
        [444] => 4 b-expand [445] => 5 b-expand [446] => 6 b-expand [447] => 7 b-expand [448] => b-cells-string [449] => b-inject-end [450] => b-hook-words [451] => b-top-code [452] => 8 b-expand
        [370] => b-local-kind [371] => b-collect-block [372] => b-scope-on-exit [380] => b-scope-exit
        [373] => b-kind-define [374] => b-kind-info [457] => b-local-type [453] => b-kind-top
        [375] => b-def-set-kinds [376] => b-def-kinds [377] => b-struct-record
        [378] => b-kind-fields [379] => b-macro-metadata [458] => b-macro-metadata-set
        [_] => "compile-time code: an unknown built-in" fail-tok
    end
end

# The definition being read uses the token, a compile-only word, and is
# compile-only too: the first such use kept, its name and place (in text
# an immediate word emitted: that word's place, taint-via its record).
[*] -> [*]
word taint-here
    ct-taint @ not if
        taint-name tok @ ! taint-len tok-len @ !
        tok-emitter dup taint-via swap !
        dup if
            dup WordRun.file@ taint-file swap ! dup WordRun.line@ taint-line swap ! WordRun.col@ taint-col swap !
        else
            # (in a text compile-time code injected, a quotation's: where it was)
            drop tok-place taint-file swap ! 1 + taint-col swap ! taint-line swap !
        end
        taint-nrefs nrefs @ !
    end
    ct-taint 1 !
end

# A compile-time word met by the parser: a macro of code
# expanded, an immediate word run.
[* | entry:Entry] -> [*]
word ct-use
    let e:Entry in
        e.flags@ 2 band if
            e ct-expand-macro ret
        end
        e.flags@ 1 band if
            e imm-run ret
        end
        in-rword @ if
            taint-here
            ret
        end
        # (outside a definition: a token that is no form; code eval runs there
        # is runtime code)
        top-code? if "a compile-only word used outside compile-time code" fail-tok end
        top-form
    end
end

# At compile-time NAME, at the top level: when NAME is the word just
# defined and it uses words the program does not have (compile-time
# words, as static-assert), it is taken out of the program: it runs in the
# compiler only (only the words main reaches are emitted).
[*] -> [*]
word ct-only-last
    last-entry @ 0 == if
        ret
    end
    peek-token find-name last-entry @ != if
        ret
    end
    0
    nrefs @ last-nrefs @ - for
        nrefs @ r@ - refs entry
        # (a stack word's built-in is a word: an error where the program runs
        # the word, see check-refs)
        dup Ref.name@ swap Ref.name_len@
        let a n in
            a n find-name 0 == a n ct-only-builtin? not and if
                drop 1
            end
        end
    end
    if
        on last-on @ ! last-entry @ rc-drop
        nrefs last-nrefs @ !
        pushed -1 !
        last-entry @ 6 Entry.kind!
        last-entry @ -1 Entry.label!
        # (still a runtime word, which main does not reach)
        last-entry @ 0x4000004 Entry.flags!
    end
end

# compile-time NAME: the word run now (in a definition,
# where it is called at run time too, not a compile-only one).
[* | in-def:any] -> [* | entry:Entry]
word compile-time-now
    token
    find-word
    # (its errors the parser's: it goes on after them)
    dup 0 == if
        ct-tb-n @
        let s in
            "[ct-word-unavailable] unknown word '" tb-append tok @ tok-len @ tb-append "' for compile-time" tb-append
            # (it runs one word)
            tok @ u8@ '"' == tok @ u8@ '\'' == or parse-number nip or if
                "`compile-time` runs one word: put the code in a word, `word NAME ... end`, and write `compile-time NAME`" help+
            else tok @ tok-len @ std-hint drop end
            qerr 1 ! s tb-take str-text fail-at-dsp
        end
    end
    dup Entry.flags@ 2048 band if
        ct-tb-n @
        let s in
            "[ct-runtime-only-target] word '" tb-append tok @ tok-len @ tb-append "' is runtime-only" tb-append
            qerr 1 ! s tb-take str-text fail-at-dsp
        end
    end
    swap dup pv-indef swap ! if
        dup Entry.kind@ 6 == over Entry.flags@ 1 band 0 == and if
            # (one compile-only by the words it uses, in a runtime word: run
            # now, and the word's call of it an error where the program
            # emits the word; a declared one an error now)
            dup Entry.flags@ 4 band 0 == over dict - 128 / 56 * taints + 40 + @ 1 == or in-rword @ and if
                taint-here
            else
                ct-tb-n @
                let s in
                    "[ct-word-unavailable] word '" tb-append tok @ tok-len @ tb-append "' is compile-time only" tb-append
                    qerr 1 ! s tb-take str-text fail-at-dsp
                end
            end
        end
    end
    next-direct 1 !
    # (the input is the directive while the word runs)
    tok @ tok-len @ tok-line @
    let e ta tn tl in
        tok dsp @ ! tok-len dsp-len @ ! tok-line dsp-line @ !
        e ta tn tl pv-ct-run
        tok ta ! tok-len tn ! tok-line tl !
        e
    end
end
