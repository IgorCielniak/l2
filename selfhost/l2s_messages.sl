# Of l2s.sl, the compiler, which imports this file in its place: the event stream,
# diagnostics as text, JSON and SARIF.

# ---- The event stream (--events-stream) -------------------------------------
# Each event published is a line of JSON, {"event", "payload", "timestamp_ns"}
# with sorted keys, written before the handlers run; --events-filter limits it
# to the events matching one of its patterns. Compiler values are typed
# objects ({"kind": "Token", ...}); a map with keys that are not all strings
# is {"kind": "Map", "entries": [[k, v]...]}.

[*] -> [* | p:ptr:rax]
inline :asm evs-fd { lea rax, [rel l2s_vars + 0xc08] } ;       # the stream's descriptor (0: none)
[*] -> [* | p:ptr:rax]
inline :asm evs-fa { lea rax, [rel l2s_vars + 0xc10] } ;       # --events-filter's patterns (0: none)
[*] -> [* | p:ptr:rax]
inline :asm evs-fn { lea rax, [rel l2s_vars + 0xc18] } ;
[*] -> [* | p:ptr:rax]
inline :asm evs-off { lea rax, [rel l2s_vars + 0xc20] } ;      # paused (ct-event-stream-set-enabled)
[*] -> [* | p:ptr:rax]
inline :asm evs-pa { lea rax, [rel l2s_vars + 0xc28] } ;       # --events-stream's path (0: none)
[*] -> [* | p:ptr:rax]
inline :asm noev-json { lea rax, [rel l2s_vars + 0xc30] } ;    # --no-events-json

# No one takes events (none on, or no subscription and no stream).
[*] -> [* | bool]
word ev-quiet?
    events-off @ if 1 ret end
    nsubs @ 0 == evs-fd @ 0 == evs-off @ or and
end

[*] -> [* | p:ptr:rax]
inline :asm ev-jn { lea rax, [rel l2s_vars + 0x34b0] } ;       # the lists and maps ev-json is in,
[*] -> [* | p:ptr:rax]
inline :asm ev-jcyc { lea rax, [rel l2s_vars + 0x34b8] } ;     # whether one held itself, and
[*] -> [* | p:ptr:rax]
inline :asm ev-jstk { lea rax, [rel l2s_vars + 0x34c0] } ;     # their room (1024)
[*] -> [* | p:ptr:rax]
inline :asm evs-bypass { lea rax, [rel l2s_vars + 0x34c8] } ;  # a stream error dispatched: no events to the stream

[*] -> [* | p:ptr:rax]
inline :asm ct-tlim { lea rax, [rel l2s_vars + 0x34d0] } ;     # --ct-time-limit + 1 (0: the default),
[*] -> [* | p:ptr:rax]
inline :asm ct-mlim { lea rax, [rel l2s_vars + 0x34d8] } ;     # --ct-memory-limit + 1 (0: the default),
[*] -> [* | p:ptr:rax]
inline :asm ct-mend { lea rax, [rel l2s_vars + 0x34e0] } ;     # the end of the memory it allows (0: none)
[*] -> [* | p:ptr:rax]
inline :asm exp-budget { lea rax, [rel l2s_vars + 0x34e8] } ;  # --max-expansions (0: a million), and the
[*] -> [* | p:ptr:rax]
inline :asm exp-count { lea rax, [rel l2s_vars + 0x34f0] } ;   # macro expansions done
[*] -> [* | p:ptr:rax]
inline :asm prof-word { lea rax, [rel l2s_vars + 0x3508] } ;  # the word prof-entry runs at the limit
[*] -> [* | p:ptr:rax]
inline :asm ct-tticks { lea rax, [rel l2s_vars + 0x4708] } ;  # the ticks of compile-time code so far
[*] -> [* | p:ptr:rax]
inline :asm ct-tbase { lea rax, [rel l2s_vars + 0x4710] } ;  # ct-calls of the compile running (a nested one's above 0)
[*] -> [* | p:ptr:rax]
inline :asm ct-tmax { lea rax, [rel l2s_vars + 0x4718] } ;  # the limit's ticks

# The event goes to the stream.
[*, addr:ptr | n:int] -> [* | bool]
word evs-takes?
    let a n in
        evs-fd @ 0 == evs-off @ or evs-bypass @ or if 0 ret end
        evs-fa @ 0 == if 1 ret end
        evs-fa @ evs-fn @
        let p pn in
            while pn 0 > do
                while pn 0 > and-if p u8@ 32 <= end do 1 p+! -1 pn+! end
                p
                while pn 0 > and-if p u8@ ',' != end do 1 p+! -1 pn+! end
                p over -
                let q qn in
                    while qn 0 > and-if q qn + 1 - u8@ 32 <= end do -1 qn+! end
                    qn 0 > if
                        a n q qn glob_match? if 1 ret end
                    end
                end
                pn 0 > if 1 p+! -1 pn+! end
            end
        end
        0
    end
end

# The map's field as JSON (null when it has none).
[*, map:CtMap, addr:ptr | n:int] -> [*]
word ev-json-field
    map-lookup if ev-json else drop drop "null" tb-append end
end

# An object's key, then its colon.
[*, key-addr:ptr | key-n:int] -> [*]
word ev-key tb-json ':' tb-byte end

# An origin's fields.
[* | map:CtMap] -> [*]
word ev-json-origin
    let m in
        "{\"end\":" tb-append m "end" ev-json-field
        ",\"end_column\":" tb-append m "end_column" ev-json-field
        ",\"end_line\":" tb-append m "end_line" ev-json-field
        ",\"kind\":\"SourceOrigin\",\"path\":" tb-append m "path" ev-json-field
        ",\"start\":" tb-append m "start" ev-json-field
        ",\"start_column\":" tb-append m "start_column" ev-json-field
        ",\"start_line\":" tb-append m "start_line" ev-json-field
        '}' tb-byte
    end
end

[* | token:TokenValue] -> [*]
word ev-json-token
    let v in
        "{\"expansion_chain\":" tb-append
        v xm-frame-of dup if 2 swap ev-json else drop "[]" tb-append end
        ",\"kind\":\"Token\",\"lexeme\":" tb-append
        v @ str-text tb-json
        ",\"origin\":" tb-append v token-origin-map ev-json-origin
        '}' tb-byte
    end
end

[* | map:CtMap] -> [*]
word ev-json-map
    let m:CtMap in
        m "path" map-has-key? m "start_line" map-has-key? and if m ev-json-origin ret end
        m "event-subscription" map-lookup 2 pick 0 == and if
            nip "{\"id\":" tb-append tb-dec ",\"kind\":\"EventSubscriptionHandle\"}" tb-append ret
        end
        drop drop
        m "expansion-frame" map-lookup 2 pick 0 == and if
            drop drop
            "{\"call_site\":" tb-append m "call-site" ev-json-field
            ",\"definition_origin\":" tb-append m "definition-origin" ev-json-field
            ",\"frame_kind\":" tb-append m "kind" ev-json-field
            ",\"kind\":\"ExpansionFrame\",\"name\":" tb-append m "name" ev-json-field
            '}' tb-byte ret
        end
        drop drop
        m "parser-checkpoint" map-lookup 2 pick 0 == and if
            nip "{\"kind\":\"ParserCheckpoint\",\"pos\":" tb-append tb-dec '}' tb-byte ret
        end
        drop drop
        m "diagnostic" map-lookup and-if over 0 == end nip nip if
            "{\"category\":" tb-append m "category" ev-json-field
            ",\"code\":" tb-append m "code" ev-json-field
            ",\"kind\":\"Diagnostic\",\"message\":" tb-append m "message" ev-json-field
            ",\"phase\":" tb-append m "phase" ev-json-field
            ",\"primary\":" tb-append m "primary" ev-json-field
            ",\"related\":[" tb-append
            m "related" map-lookup if
                over 2 == if
                    nip 0
                    let l i in
                        while i l @ < do
                            l i list-at val@
                            let rk rv in
                                rk 8 == if
                                    i if ',' tb-byte end
                                    "{\"kind\":" tb-append rv "kind" ev-json-field
                                    rv "message" map-lookup if
                                        ",\"message\":" tb-append ev-json
                                    else drop drop end
                                    ",\"origin\":" tb-append rv "origin" ev-json-field
                                    '}' tb-byte
                                end
                            end
                            1 i+!
                        end
                    end
                else drop drop end
            else drop drop end
            "],\"severity\":" tb-append m "severity" ev-json-field
            '}' tb-byte ret
        end
        m.keys@ CtList.count@ 1
        let n strs in
            n for
                m.keys@ r@ 1 - list-at Value.kind@ 1 != if 0 strs! end
            end
            strs if
                # (the keys sorted)
                n 8 * ct-alloc 0
                let ord i in
                    while i n < do
                        i
                        let j in
                            while j 0 > and-if
                                m.keys@ i list-at Value.payload@ str-text
                                m.keys@ ord j 1 - 8 * + @ list-at Value.payload@ str-text text<
                            end do
                                ord j 8 * + ord j 1 - 8 * + @ !
                                -1 j+!
                            end
                            ord j 8 * + i !
                        end
                        1 i+!
                    end
                    '{' tb-byte
                    0 i!
                    while i n < do
                        i if ',' tb-byte end
                        m.keys@ ord i 8 * + @ list-at Value.payload@ str-text
                        let ka kn in
                            ka kn ev-key
                            m.vals@ ord i 8 * + @ list-at val@
                            # (the flags of an error's event: booleans)
                            over 0 == ka kn "recoverable" s= ka kn "terminal" s= or
                            ka kn "runtime_mode" s= or and if
                                nip if "true" else "false" end tb-append
                            else
                                ev-json
                            end
                        end
                        1 i+!
                    end
                    '}' tb-byte
                end
            else
                "{\"entries\":[" tb-append
                0
                let i in
                    while i n < do
                        i if ',' tb-byte end
                        '[' tb-byte m.keys@ i list-at val@ ev-json ',' tb-byte
                        m.vals@ i list-at val@ ev-json ']' tb-byte
                        1 i+!
                    end
                end
                "],\"kind\":\"Map\"}" tb-append
            end
        end
    end
end

# A value as JSON, appended to the text buffer (a list or map that holds
# itself sets ev-jcyc: it cannot be written).
[*, kind:int | payload:any] -> [*]
word ev-json
    let k v in
        k is? [2 | 8] if
            ev-jstk @ 0 == if 1024 8 * zero-pages ev-jstk swap ! end
            ev-jn @
            let d in
                d 1024 >= if ev-jcyc 1 ! "null" tb-append ret end
                d for
                    ev-jstk @ r@ 1 - 8 * + @ v == if ev-jcyc 1 ! end
                end
                ev-jcyc @ if "null" tb-append ret end
                ev-jstk @ d 8 * + v !
                ev-jn d 1 + !
                k v ev-json-in
                ev-jn d !
            end
            ret
        end
        k v ev-json-in
    end
end

[*, kind:int | payload:any] -> [*]
word ev-json-in
    let k v in
        k 7 == if "null" tb-append ret end
        k 0 == if v tb-dec ret end
        k 1 == if v str-text tb-json ret end
        k 3 == if v ev-json-token ret end
        k 4 == if
            "{\"kind\":\"Syntax\",\"tokens\":[]}" tb-append ret
        end
        k 2 == if
            '[' tb-byte
            0
            let i in
                while i v @ < do
                    i if ',' tb-byte end
                    v i list-at val@ ev-json
                    1 i+!
                end
            end
            ']' tb-byte ret
        end
        k 8 == if v ev-json-map ret end
        "{\"id\":" tb-append
        k 11 == if v def-handle-id else v end tb-dec
        ",\"kind\":\"" tb-append
        k 9 == if "RewriteHandle" elif k 10 == if "TokenHookHandle" else "DefinitionHandle" end
        tb-append "\"}" tb-append
    end
end

# ct-event-stream-set-enabled [* | bool] -> [* | previous:any]
[*] -> [*]
word b-event-stream-set-enabled
    cpop
    let k v in
        k 0 != if
            k v "ct-event-stream-set-enabled expects an integer or boolean" 0 type-fail
        end
        evs-fd @ 0 == events-off @ or if
            v if
                "[event-bus-disabled] ct-event-stream-set-enabled: no event stream is configured (use --events-stream PATH; not with --no-events or --no-events-json)" fail-tok
            end
            0 cpush-int ret
        end
        evs-off @ not cpush-int
        evs-off v 0 == !
    end
end

# An error of the options ("[error] ..."), exit 2.
[*, addr:ptr | n:int] -> [*]
word die-opt
    let a n in
        2 "[error] " write-all 2 a n write-all 2 "\n" write-all
        2 exit
    end
end

# --events-stream's file opened (after the options are read).
[*] -> [*]
word events-stream-open
    evs-pa @ 0 == if ret end
    evs-pa @ 0x241 0x1b6 syscall.open
    dup 0 < if
        0 swap -
        ct-tb-n @
        let err s in
            "cannot open --events-stream '" tb-append evs-pa @ dup strlen tb-append "': " tb-append
            err errno-text tb-append
            ct-tb s + ct-tb-n @ s - die-opt
        end
    end
    evs-fd swap !
end

# The event's line written to the stream.
[*, addr:ptr, n:int, payload:ptr | ts:any] -> [*]
word evs-write
    let a n pl ts in
        ct-tb-n @
        let s in
            ev-jn 0 ! ev-jcyc 0 !
            "{\"event\":" tb-append a n tb-json
            ",\"payload\":" tb-append 8 pl ev-json
            ",\"timestamp_ns\":" tb-append ts tb-dec "}\n" tb-append
            ev-jcyc @ not if evs-fd @ ct-tb s + ct-tb-n @ s - write-all end
            ct-tb-n s !
            ev-jcyc @ if a n evs-fail end
        end
    end
end

# The event cannot be written (a value that holds itself): an error a
# handler may resume (the line is left out); while it is dispatched no event
# goes to the stream.
[*, addr:ptr | n:int] -> [*]
word evs-fail
    let a n in
        ct-tb-n @
        let s in
            "cannot write event '" tb-append a n tb-append
            "' to the event stream: cyclic value cannot be serialized" tb-append
            s tb-take
        end
        evs-bypass @
        let m bp in
            evs-bypass 1 !
            m 4 "event-stream-output-failed" "event_stream_error" recover
            evs-bypass bp !
            ev-ran 1 +!
            if ct-exec-rebegin rec-chain 0 ! ret end
            ct-tb-n @
            let s in
                "[event-stream-output-failed] " tb-append m str-text tb-append
                # (at the form compile-time code runs in, without its stack)
                dg-nostack 1 !
                s tb-take str-text fail-at-dsp
            end
        end
    end
end


# A stack built-in's effect.
[*, addr:ptr | n:int] -> [*, in:int, out:int | bool]
word builtin-effect
    let a n in
        a n "dup" s= if 1 2 1 ret end a n "drop" s= if 1 0 1 ret end
        a n "swap" s= if 2 2 1 ret end a n "over" s= if 2 3 1 ret end
        a n "rot" s= if 3 3 1 ret end a n "nip" s= if 2 1 1 ret end
        a n "tuck" s= if 2 3 1 ret end
        a n "not" s= a n "neg" s= or a n "@" s= or a n "@8" s= or
        a n "@16" s= or a n "@32" s= or if 1 1 1 ret end
        a n "!" s= a n "!8" s= or a n "!16" s= or a n "!32" s= or if 2 0 1 ret end
        a n "+" s= a n "-" s= or a n "*" s= or a n "/" s= or a n "mod" s= or
        a n "=" s= or a n "!=" s= or a n "<" s= or a n ">" s= or a n "<=" s= or
        a n ">=" s= or a n "and" s= or a n "or" s= or a n "xor" s= or
        a n "shl" s= or a n "shr" s= or if 2 1 1 ret end
        0 0 0
    end
end

# An extern given a C declaration (NAME(...)).
[* | entry:Entry] -> [* | bool]
word extern-c?
    lw-rec Def.at@
    let p in
        p 0 == if 0 ret end
        while p u8@ '(' != and-if p u8@ '\n' != p u8@ 0 != and end do 1 p+! end
        p u8@ '(' ==
    end
end

# The effect a call of the word is checked with.
[* | entry:Entry] -> [*, in:any, out:any | bool]
word callee-effect
    let e in
        e Entry.name@ e Entry.name_len@ builtin-effect dup if ret end drop drop drop
        e Entry.kind@ 7 == if 0 0 0 ret end
        # (a callback's word pushes its C entry: [*] -> [* | fn_ptr:any])
        e Entry.flags@ 0x200000 band if 0 1 1 ret end
        e fx-decl
        fd-x @ if fd-in @ fd-out @ 1 ret end
        e fx-rec
        let r:FxRec in
            opt-nofx @ not r.known@ 0 != and r.kind@ 1 == and r.inexact@ 0 == and if
                r.needs@ 0 max r.net@ 0 swap - max
                dup r.net@ + 1 ret
            end
        end
        e ct-def? not fd-hi @ fd-ho @ and and if fd-in @ fd-out @ 1 ret end
        0 0 0
    end
end

# "s" unless n is 1.
[* | n:int] -> [*, addr:ptr | n:int]
word plural-s 1 != if "s" else "" end end

[*] -> [* | p:ptr:rax]
inline :asm vb { lea rax, [rel l2s_vars + 0x39e8] } ;        # -v's state (see "-v: what the passes and the emission did"; 0: none)

[*] -> [* | p:ptr:rax]
inline :asm vb-t0 { lea rax, [rel l2s_vars + 0x39f0] } ;        # when a tool -v times began (ns)

[*] -> [* | p:ptr:rax]
inline :asm dg-hue { lea rax, [rel l2s_vars + 0x39f8] } ;        # the diagnostic being rendered is in colour (color-on? of stderr)

# -v's level (0 without -v).
[*] -> [* | level:any]
word vb-level vb @ dup if Verbose.level@ end end

# The line built on ct-tb from start, on stderr (ct-tb-n back to start).
[* | start:int] -> [*]
word vb-say
    let s in
        2 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
end

# The check.
[*] -> [*]
word call-sites
    opt-nofx @ opt-noext @ and if ret end
    vb @ if vb @ 0 Verbose.issues! end
    mark-reached
    ct-tb-n @ 0
    let sx nx in
        # (the extern issues first: their text from sx, the stack's after)
        0
        let pass in
            while pass 2 < do
                0
                let i in
                    while i nwords @ < do
                        dict i Entry.[]
                        let e in
                            e Entry.before@ 0 == and-if e Entry.name@ e Entry.name_len@ find-name e == end
                            # (a word made compile-only by a compile-only word in
                            # it is checked: a runtime word)
                            and-if e lw-rec Def.logged@ e Entry.flags@ 4 band 0 == taints i Taint.[] Taint.has@ 1 == or e Entry.flags@ 0x4000000 band 0 != or and reached i + u8@ 0 != and end
                            if e pass call-sites-of end
                        end
                        1 i+!
                    end
                end
                1 pass+!
            end
        end
        ct-tb-n @ sx > if
            2 ct-tb sx + ct-tb-n @ sx - write-all
        else
            vb-level 1 >= and-if vb @ Verbose.issues@ 0 == end if "[v1] type-check: no issues found\n" tb-append sx vb-say end
        end
        ct-tb-n sx !
    end
    opt-nofx @ not if ct-call-sites end
end

# The compile-time words' calls taking more values than their stack
# holds, from the depth their effect gives (a string one value): up to a call
# whose effect is not known (a stack built-in's, a compile-time built-in's or
# a compile-time word's comment).
[*] -> [*]
word ct-call-sites
    ct-tb-n @
    let sx in
        0
        let i in
            while i nwords @ < do
                dict i Entry.[]
                let e in
                    e Entry.before@ 0 == and-if e Entry.name@ e Entry.name_len@ find-name e == end
                    and-if e ct-def? e lw-rec Def.logged@ 0 != and end
                    if e ct-call-sites-of end
                end
                1 i+!
            end
        end
        ct-tb-n @ sx > if
            2 ct-tb sx + ct-tb-n @ sx - write-all
        end
        ct-tb-n sx !
    end
end

# The effect a compile-time word's call is checked with.
[*, addr:ptr | n:int] -> [*, in:any, out:any | bool]
word ct-call-effect
    let a n in
        a n builtin-effect dup if ret end drop drop drop
        a n find-name
        let ce in
            ce 0 == if a n ct-effect ret end
            ce ct-def? ce lw-rec Def.logged@ 0 != and if
                ce fx-decl
                fd-hi @ fd-ho @ and if fd-in @ fd-out @ 1 ret end
            end
            0 0 0
        end
    end
end

# What call-sites-of and ct-call-sites-of keep at a list literal's start
# (in fx-scr).
struct ListOpen
    field known int         # the depth was known
    field depth int
end

# One compile-time word's (its issues appended to ct-tb).
[* | entry:Entry] -> [*]
word ct-call-sites-of
    dup fx-decl
    let e:Entry in
        fd-hi @ not if ret end
        e lw-rec dup Def.ops@ swap Def.ops_end@
        fx-scr fd-in @ 1
        let p:LogOp q lst:ListOpen d dk in
            while p q < dk and do
                p.kind@
                let k in
                    k 13 == if
                        dk lst.known! d lst.depth! ListOpen.size lst+!
                    elif k 14 == if
                        lst fx-scr > if
                            lst ListOpen.size - lst!
                            lst.known@ dk! lst.depth@ 1 + d!
                        else
                            0 dk!
                        end
                    elif k is? [1 | 12 | 16] if
                        1 d+!
                    elif k 3 == if
                        p.a@ p.n@
                        let a n in
                            a n ct-call-effect
                            let ci co ok in
                                ok not if
                                    0 dk!
                                elif d ci < if
                                    ct-tb-n @
                                    "[stack-check] warning: in '" tb-append e.name@ e.name_len@ tb-append
                                    "': '" tb-append a n tb-append "' needs " tb-append ci tb-dec
                                    " value" tb-append ci plural-s tb-append ", but only " tb-append
                                    d tb-dec " on the stack" tb-append e xi-def-tb "\n" tb-append
                                    let s in
                                        "warning-stack-check" ct-tb s + ct-tb-n @ s -
                                        p.file@ p.line@ p.col@ chk-notice
                                        ct-tb-n s !
                                    end
                                    0 dk!
                                else
                                    d co + ci - d!
                                end
                            end
                        end
                    else
                        0 dk!
                    end
                end
                LogOp.size p+!
            end
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm rc-optd { lea rax, [rel l2s_vars + 0x1f20] } ;     # the optimizer run ahead of the call-site checks
[*] -> [* | p:ptr:rax]
inline :asm rc-rsd { lea rax, [rel l2s_vars + 0x4470] } ;     # rc-rs-pre run ahead of fx-analyse
[*] -> [* | p:ptr:rax]
inline :asm rs-raw { lea rax, [rel l2s_vars + 0x4478] } ;     # rs-effect-of's paths as they are (not as effects say): rc-rs-pre
[*] -> [* | p:ptr:rax]
inline :asm ao-next { lea rax, [rel l2s_vars + 0x4480] } ;     # the definition written after the one ao-region takes, its label next
[*] -> [* | p:ptr:rax]
inline :asm ao-vlog { lea rax, [rel l2s_vars + 0x4488] } ;     # -v: what each region's passes rewrote (vb-ao-log)
[*] -> [* | p:ptr:rax]
inline :asm ao-vn { lea rax, [rel l2s_vars + 0x4490] } ;
[*] -> [* | p:ptr:rax]
inline :asm ao-vcap { lea rax, [rel l2s_vars + 0x4498] } ;
# The ops of the definition the call-site checks read, those logged as it was
# read (an optimization can take a call away, `0 +` leaving no `+` to
# underflow, or merge calls into one the source does not have).
[* | entry:Entry] -> [*, start:ptr | end:ptr]
word cs-ops lw-rec dup Def.ops@ swap Def.ops_end@ end

# Where a call the call-site check reports is in the source: its op's
# place, else the definition's.
[*, entry:Entry | record:LogOp] -> [*, file:File, line:int | column:int]
word cs-place
    let e p:LogOp in
        p.line@ 0 > if p.file@ p.line@ p.col@ ret end
        e def-place
    end
end

# -v 3's note of a call to a C function the check cannot follow (the
# stack's depth unknown before it).
[*, entry:Entry | record:LogOp] -> [*]
word cs-skipped
    let e:Entry p:LogOp in
        p.a@ p.n@ find-name
        let ce in
            ce and-if ce Entry.kind@ 7 == end and-if ce extern-c? end if
                ct-tb-n @
                let s in
                    "[v3] type-check: '" tb-append e.name@ e.name_len@ tb-append "' -> extern '" tb-append
                    ce Entry.name@ ce Entry.name_len@ tb-append "' skipped (unknown depth)\n" tb-append
                    s vb-say
                end
            end
        end
    end
end

# The issues of one definition (pass 0 its extern calls',
# 1 the stack's), appended to ct-tb.
[*, entry:Entry | pass:any] -> [*]
word call-sites-of
    over fx-decl
    let e:Entry pass in
        fd-hi @ if fd-in @ elif e.name@ e.name_len@ "main" s= if 0 else -1 end
        fd-x @ fd-ho @ and fd-out @
    let known declared dout in
        e cs-ops
        fx-scr 1 known 0 max
        let p:LogOp q lst:ListOpen dk d in
            while p q < do
                p.kind@
                let k in
                    dk 0 == k 3 == and pass 0 == and vb-level 3 >= and if e p cs-skipped end
                    k 13 == if
                        dk lst.known! d lst.depth! ListOpen.size lst+!
                    elif k 14 == if
                        lst fx-scr > if
                            lst ListOpen.size - lst!
                            lst.known@ dk and if lst.depth@ 1 + d! else 0 dk! end
                        else
                            0 dk!
                        end
                    elif dk if
                        k is? [1 | 12 | 16] if 1 d+! end
                        k 2 == if 2 d+! end
                        k is? [10 | 4 | 5 | 6 | 7 | 8] if 0 dk! end
                        k 3 == if
                            p.a@ p.n@
                            let a n in
                                a u8@ '`' == if
                                    1 d+!
                                else
                                    a n find-name
                                    let ce in
                                        # (a compile-time built-in of a stack
                                        # word, without the stdlib: its effect
                                        # is known)
                                        ce 0 == a n ct-builtin-id 0 == and if
                                            0 dk!
                                        elif ce and-if ce Entry.kind@ 7 == end and-if ce extern-c? end if
                                            ce Entry.body@
                                            let sig:ExternSig in
                                                sig.count@ sig.result@ 0 != if 1 else 0 end
                                                let ci co in
                                                    known 0 >= d ci < and pass 0 == and opt-noext @ not and if
                                                        ct-tb-n @
                                                        "[extern-type-check] warning: in '" tb-append e.name@ e.name_len@ tb-append
                                                        "': extern '" tb-append a n tb-append "' expects " tb-append
                                                        ci tb-dec " argument" tb-append ci plural-s tb-append
                                                        ", but only " tb-append d tb-dec " value" tb-append d plural-s tb-append
                                                        " on the stack\n" tb-append
                                                        let s in
                                                            "warning-extern-type-check" ct-tb s + ct-tb-n @ s -
                                                            e p cs-place chk-notice
                                                            ct-tb-n s !
                                                        end
                                                    end
                                                    d co + ci - d!
                                                end
                                            end
                                        else
                                            ce if ce callee-effect else a n builtin-effect end
                                            let ci co ok in
                                                ok if
                                                    known 0 >= d ci < and if
                                                        pass 1 == opt-nofx @ not and if
                                                            ct-tb-n @
                                                            "[stack-check] warning: in '" tb-append e.name@ e.name_len@ tb-append
                                                            "': '" tb-append a n tb-append "' needs " tb-append ci tb-dec
                                                            " value" tb-append ci plural-s tb-append ", but only " tb-append
                                                            d tb-dec " on the stack" tb-append e xi-def-tb "\n" tb-append
                                                            let s in
                                                                "warning-stack-check" ct-tb s + ct-tb-n @ s -
                                                                e p cs-place chk-notice
                                                                ct-tb-n s !
                                                            end
                                                        end
                                                        0 dk!
                                                    else
                                                        d co + ci - d!
                                                    end
                                                else
                                                    0 dk!
                                                end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                LogOp.size p+!
            end
            # (an effect above the word that is wrong is told at it)
            pass 1 == opt-nofx @ not and declared and dk and known 0 >= and d dout != and e lw-rec Def.effect@ 0 == and if
                ct-tb-n @
                "[stack-check] warning: '" tb-append e.name@ e.name_len@ tb-append "' declares " tb-append dout tb-dec
                " output" tb-append dout plural-s tb-append " but leaves " tb-append d tb-dec e xi-def-tb "\n" tb-append
                let s in
                    "warning-stack-check" ct-tb s + ct-tb-n @ s - e def-place chk-notice
                    ct-tb-n s !
                end
            end
        end
    end
    end
end

# BEGIN CT EFFECTS
# The compile-time built-ins' effects, a line "NAME IN OUT" each.
[*] -> [*, addr:ptr | n:int]
word ct-effects
    "CT 0 1\nct-control-add-close-op 3 1\nct-control-depth 0 1\nct-control-frame-new 1 1\nct-control-get 2 2\nct-control-get? 2 1\nct-control-peek 0 1\nct-control-pop 0 1\nct-control-push 1 0\nct-control-register-override 1 0\nct-control-set 3 1\nct-control-take 2 1\nct-block-define 0 0\nct-modifier-word 0 0\nct-control-unregister-override 1 0\nct-def-effect 1 2\nct-def-flag? 2 1\nct-def-kind 1 1\nct-def-name 1 1\nct-def-place 1 1\nct-def-priority 1 1\nct-def-rename 2 0\nct-def-replace 2 0\nct-def-set-body 2 0\nct-def-set-effect 3 0\nct-def-set-flag 3 0\nct-def-set-priority 2 0\nct-def-tag 3 0\nct-def-tokens 1 1\nct-def-tree 1 1\nct-def-find-ops 2 1\nct-file-words 1 1\nct-lint-define 2 0\nct-lint-warn 3 0\nct-source-token 1 1\nct-def-made-by 1 1\nct-type-last 0 1\nct-program-events? 0 1\nct-parser-definition 0 1\nct-parser-register-definition-form 1 0\nct-parser-collect-definitions 0 2\ntoken-comment 1 1\ntoken-effect 1 1\nct-definition-set-doc 2 0\nct-definition-doc 1 1\nct-parser-inject-as 4 0\nct-parser-inject-end 1 0\nct-parser-top-code 0 1\nstring-slice 3 1\ncells>string 2 1\nct-def-wrap 3 0\nct-definition-asm 1 2\nct-definition-asm-by-name 1 2\nct-definition-body 1 2\nct-definition-body-by-name 1 2\nct-definition-candidates 1 1\nct-definition-clone 2 2\nct-definition-clone-by-name 2 2\nct-definition-effect 1 3\nct-definition-exists? 1 1\nct-definition-get 1 2\nct-definition-get-by-name 1 2\nct-definition-list-names 0 1\nct-definition-list-names-prefix 1 1\nct-definition-predeclare-all 0 0\nct-definition-prefer-l2 1 1\nct-definition-prefer-l2-by-name 1 1\nct-definition-register-source 1 1\nct-definition-rename 2 1\nct-definition-rename-by-name 2 1\nct-definition-set-asm 2 1\nct-definition-set-asm-by-name 2 1\nct-definition-set-body 2 1\nct-definition-set-body-by-name 2 1\nct-definition-set-effect 3 1\nct-definition-set-kinds 2 1\nct-definition-kinds 1 1\nct-definition-set-flags 2 1\nct-definition-set-flags-by-name 2 1\nct-definition-set-priority 2 1\nct-definition-set-priority-by-name 2 1\nct-definition-set-rstack-effect 3 1\nct-definition-source 1 2\nct-definition-source-by-name 1 2\nct-definition-unregister 1 1\nct-definition-unregister-by-name 1 1\nct-defs-tagged 1 1\nct-diagnostic-list 0 1\nct-diagnostic-note 1 0\nct-diagnostic-warning 1 0\nct-event-emit 2 1\nct-event-emit-object 1 1\nct-event-enabled? 0 1\nct-event-set-enabled 1 1\nct-event-stream-enabled? 0 1\nct-event-stream-set-enabled 1 1\nct-event-subscribe 3 1\nct-event-unsubscribe 1 1\nct-expansion-get-depth-limit 0 1\nct-expansion-set-depth-limit 1 0\nct-label-new 1 1\nct-lang-activate 1 1\nct-lang-active? 1 1\nct-lang-add-grammar-rewrite-named 4 1\nct-lang-add-reader-rewrite-named 4 1\nct-lang-add-token-hook 2 1\nct-lang-create 1 1\nct-lang-deactivate 1 1\nct-lang-exists? 1 1\nct-lang-get-meta 1 2\nct-lang-get-resource-priority 2 2\nct-lang-list 0 1\nct-lang-list-active 0 1\nct-lang-register-macro 2 1\nct-lang-register-word 2 1\nct-lang-remove 1 1\nct-lang-remove-token-hook 1 1\nct-lang-set-meta 2 1\nct-lang-set-resource-priority 3 1\nct-lang-set-token-hook-enabled 2 1\nct-lang-set-token-hook-priority 2 1\nct-lang-set-token-hook-words 2 1\nct-lang-status 1 2\nct-lang-unregister-resource 2 1\nct-macro-context 0 1\nct-macro-get 1 2\nct-macro-get-by-name 1 2\nct-macro-metadata 2 2\nct-macro-metadata-set 3 1\nct-macro-set 2 1\nct-macro-set-by-name 2 1\nct-modifier-define 4 0\nct-modifier-error 1 0\nct-modifier-later 2 0\nct-modifier-name 0 1\nct-modifier-place 0 1\nct-modifier-warning 1 0\nct-op-emit 2 0\nct-output-append-bss 1 0\nct-output-append-data 1 0\nct-output-append-text-preamble 1 0\nct-output-clear-bss 0 0\nct-output-clear-data 0 0\nct-output-clear-text-preamble 0 0\nct-output-set-bss 1 0\nct-output-set-data 1 0\nct-output-set-text-preamble 1 0\nct-parser-checkpoint 0 1\nct-parser-clear-token-hook 0 0\nct-parser-collect-balanced 2 2\nct-parser-collect-block 0 2\nct-parser-collect-until 1 2\nct-parser-consume 0 1\nct-parser-current 0 1\nct-parser-eof? 0 1\nct-parser-expected 1 2\nct-parser-get-pos 0 1\nct-parser-inject 1 0\nct-parser-last-line 0 1\nct-parser-local-kind 1 1\nct-kind-define 3 0\nct-kind-fields 2 0\nct-kind-info 1 1\nct-kind-top 1 1\nct-parser-local-type 1 1\nct-parser-peek 1 1\nct-parser-register-block-opener 1 0\nct-parser-remaining 0 1\nct-parser-restore 1 1\nct-parser-session-begin 0 1\nct-parser-session-commit 1 1\nct-parser-session-rollback 1 1\nct-parser-set-pos 1 1\nct-parser-set-token-hook 1 0\nct-parser-slice 2 1\nct-parser-tail 0 1\nct-parser-unregister-block-opener 1 0\nct-parser-warning 1 0\nct-program-add-source 1 0\nct-program-at-start 1 0\nct-program-call-lines 0 0\nct-program-code 0 2\nct-program-frame-table 0 0\nct-program-point-blocks 0 0\nct-program-point-code 2 0\nct-program-points 0 1\nct-file-write 2 1\nct-event-current 0 1\nct-plugin-arg 0 1\nct-program-defs 0 1\nct-program-files 0 1\nct-program-imports 0 1\nct-program-type 1 1\nct-program-types 0 1\nct-def-callees 1 1\nct-def-callers 1 1\nct-def-ops 1 1\nct-def-own? 1 1\nct-def-reached? 1 1\nct-def-repeats 2 1\nct-def-tokens-effect 3 2\nct-recovery-get-restore-point 1 1\nct-recovery-get-retry-limit 0 1\nct-recovery-jump 1 0\nct-recovery-list-restore-points 0 1\nct-recovery-resume 0 1\nct-recovery-set-retry-limit 1 1\nct-rewrite-add-grammar 2 1\nct-rewrite-add-grammar-named 3 1\nct-rewrite-add-reader 2 1\nct-rewrite-add-reader-named 3 1\nct-rewrite-clear-grammar 0 1\nct-rewrite-clear-loop-reports 0 1\nct-rewrite-clear-reader 0 1\nct-rewrite-dry-run 3 2\nct-rewrite-get-loop-reports 0 1\nct-rewrite-get-max-steps 0 1\nct-rewrite-list-active-pipelines 1 1\nct-rewrite-list-grammar 0 1\nct-rewrite-list-reader 0 1\nct-rewrite-loop-detection? 0 1\nct-rewrite-remove 1 1\nct-rewrite-rule-get-enabled 1 2\nct-rewrite-rule-get-guard 1 2\nct-rewrite-rule-get-pipeline 1 2\nct-rewrite-rule-get-priority 1 2\nct-rewrite-rule-set-enabled 2 1\nct-rewrite-rule-set-guard 2 1\nct-rewrite-rule-set-pipeline 2 1\nct-rewrite-rule-set-priority 2 1\nct-rewrite-run-on-list 2 2\nct-rewrite-scope-pop 0 1\nct-rewrite-scope-push 0 1\nct-rewrite-set-loop-detection 1 0\nct-rewrite-set-max-steps 1 0\nct-rewrite-set-pipeline-active 3 0\nct-rng-int 1 1\nct-rng-range 2 1\nct-rng-seed 1 0\nct-scope-exit 0 1\nct-scope-on-exit 1 0\nct-struct-record 3 0\nct-tags-of 1 1\nct-tokenizer-get-config 0 1\nct-tokenizer-run 2 1\nct-tokenizer-set-config 1 0\ndiagnostic-category 1 1\ndiagnostic-code 1 1\ndiagnostic-message 1 1\ndiagnostic-new 7 1\ndiagnostic-phase 1 1\ndiagnostic-primary 1 1\ndiagnostic-related 1 1\ndiagnostic-severity 1 1\nemit 1 0\neval_program 2 1\nevent-name 1 1\nevent-new 1 1\nevent-payload 1 1\nevent-payload-get 2 2\nevent-payload-set 3 1\nevent-timestamp 1 2\nexpansion-frame-call-site 1 1\nexpansion-frame-definition-origin 1 1\nexpansion-frame-kind 1 1\nexpansion-frame-name 1 1\ngensym 1 1\nidentifier? 1 1\nint>string 1 1\nlexeme 1 1\nlist-append 2 1\nlist-clear 1 1\nlist-clone 1 1\nlist-contains? 2 1\nlist-deep-clone 1 1\nlist-empty? 1 1\nlist-extend 2 1\nlist-find 2 2\nlist-get 2 1\nlist-insert 3 1\nlist-last 1 1\nlist-length 1 1\nlist-new 0 1\nlist-peek-front 1 1\nlist-pop 1 3\nlist-pop-front 1 3\nlist-push-front 2 1\nlist-remove 2 2\nlist-reverse 1 1\nlist-set 3 1\nlist-slice 3 1\nlist>syntax 1 1\nmap-clear 1 1\nmap-clone 1 1\nmap-delete 2 2\nmap-empty? 1 1\nmap-get 2 2\nmap-has? 2 1\nmap-keys 1 1\nmap-length 1 1\nmap-merge 2 1\nmap-new 0 1\nmap-set 3 1\nmap-values 1 1\nnil 0 1\nnil? 1 1\nrepr 1 1\nsource-cursor-eof? 1 1\nsource-cursor-new 2 1\nsource-cursor-peek 1 1\nsource-cursor-pos 1 1\nsource-cursor-read 1 2\nsource-cursor-set-pos 2 1\nsource-cursor-slice 3 1\nsource-cursor-span 3 1\nsource-origin-end 1 1\nsource-origin-end-column 1 1\nsource-origin-end-line 1 1\nsource-origin-path 1 1\nsource-origin-start 1 1\nsource-origin-start-column 1 1\nsource-origin-start-line 1 1\nstatic-assert 1 0\nstring-append 2 1\nstring-contains? 2 1\nstring-ends-with? 2 1\nstring-equal? 2 1\nstring-join 2 1\nstring-length 1 1\nstring-lower 1 1\nstring-replace 3 1\nstring-split 2 1\nstring-starts-with? 2 1\nstring-strip 1 1\nstring-upper 1 1\nstring-utf8-length 1 1\nsyntax-concat 2 1\nsyntax-get 2 1\nsyntax-length 1 1\nsyntax-slice 3 1\nsyntax>list 1 1\ntoken-column 1 1\ntoken-expansion-chain 1 1\ntoken-from-origin 2 1\ntoken-lexeme 1 1\ntoken-line 1 1\ntoken-origin 1 1\ntoken-slice 3 1\ntoken-with-lexeme 2 1\ntoken? 1 1\ntry-string>int 1 2\n"
end
# END CT EFFECTS

# A compile-time built-in's effect (flag 0: none).
[*, addr:ptr | n:int] -> [*, in:int, out:int | bool]
word ct-effect
    ct-effect-at
    dup 0 == if 0 0 ret end
    20 fx-num drop drop 1 + 20 fx-num drop drop drop 1
end

global ce-tab           # the lines of ct-effects by their names' hashes: 2048 cells, a
                        # line's address or 0, the next cell when one is taken

[*, addr:ptr | n:int] -> [* | slot:int]
word ce-slot 0xcbf29ce484222325 -rot fnv-bytes dup 32 shr bxor 2047 band end

# The table made, at the first name looked for.
[*] -> [*]
word ce-fill
    2048 8 * zero-pages ce-tab!
    ct-effects over +
    let p e in
        while p e < do
            p
            while p u8@ ' ' != do 1 p+! end
            let line in
                line p line - ce-slot let i in
                    while ce-tab @ i 8 * + @ do i 1 + 2047 band i! end
                    ce-tab @ i 8 * + line !
                end
            end
            while p e < and-if p u8@ '\n' != end do 1 p+! end
            1 p+!
        end
    end
end

# What follows the name and a space on its line of ct-effects (0: it has none).
[*, addr:ptr | n:int] -> [* | addr:ptr]
word ct-effect-at
    ce-tab @ 0 == if ce-fill end
    let a n in
        a n ce-slot let i in
            begin
                ce-tab @ i 8 * + @ let line in
                    line 0 == if 0 ret end
                    line n + u8@ ' ' == and-if line n a n s= end if line n + 1 + ret end
                end
                i 1 + 2047 band i!
            again
        end
    end
end

# must-use: the next op a drop or 2drop of the result of the op's call of
# a word marked so, or of one whose result may be an error.
[*, op:LogOp | next:LogOp] -> [*]
word lint-must-use
    let o:LogOp x:LogOp in
        x.kind@ 3 != if ret end
        x.a@ x.n@
        let da dn in
            da dn "drop" s= da dn "2drop" s= or not if ret end
            o.a@ o.n@ find-name let e:Entry in
                e 0 == if ret end
                e.flags@ 0x100000000000 band 0 == if
                    e da u8@ '2' == error-out? not if ret end
                end
            end
            ct-tb-n @ lint-s swap !
            "the result of '" tb-append o.a@ o.n@ tb-append
            "' is dropped: handle it, or drop it with `ignore`" tb-append
            opt-werror @ mu-err @ if opt-werror 1 ! end
            "must-use" x dn lint-at-op
            opt-werror swap !
        end
    end
end

# must-use and null-read, on the word's operations.
[* | entry:Entry] -> [*]
word lint-word
    lw-rec dup Def.ops@ swap Def.ops_end@ 48 - lint-on @ 256 band lint-on @ 512 band
    let first last mu nr in
        first let p:LogOp in
            while p last <= do
                p.kind@ 3 == if
                    mu if p last < if p p LogOp.size + lint-must-use end end
                    nr if
                        p.n@ is? [2 | 3] if
                            p "and" kw-named? p "or" kw-named? or if first p last nr-check end
                        end
                    end
                end
                LogOp.size p+!
            end
        end
    end
end

# Its ops are logged, and it is of a file of the program's
# own, written there.
[* | entry:Entry] -> [* | bool]
word lint-own?
    lw-rec
    let r:Def in
        r.logged@ and-if r.file@ own-file? r.shown@ 0 != and end
    end
end

# --check-references: the words named in the definitions (each, run or
# not) that are not defined are errors (the diagnostics before them dropped
# when there are any; kept otherwise).
[*] -> [*]
word check-references
    opt-chkref @ not if ret end
    dg-n @ dg-warns @ dg-errs @
    let n0 w0 e0 in
        check-references-of
        dg-errs @ e0 > if
            dg-buf n0 + dg-buf dg-n @ n0 - copy-bytes
            dg-n dg-n @ n0 - !
            dg-warns dg-warns @ w0 - !
            dg-finish
        end
    end
end

# The unknown words of the definitions and macros of code, reported.
[*] -> [*]
word check-references-of
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                # (a macro of code: its body is compiled when it is defined)
                e Entry.flags@ 2 band e Entry.ct@ 0 != and if
                    e macro-refs-of
                elif e Entry.before@ 0 == if
                    e Entry.name@ e Entry.name_len@ find-name
                    let s in
                        s and-if s lw-rec Def.logged@ end if s refs-of end
                    end
                end
            end
            1 i+!
        end
    end
end

# What the unknown word at that place of the file was meant to be.
[*, addr:ptr, n:int, f:File, line:int | col:int] -> [*]
word ref-help
    file @ let a n f line col was in
        file f !
        a n line col hab-help not if a n did-you-mean end
        file was !
    end
end

# The unknown words a macro of code names: the names its compiled body
# finds as it runs (operation 26), placed at their first place in it.
[* | entry:Entry] -> [*]
word macro-refs-of
    dup Entry.ct@
    let e:Entry r:CtBody in
        r.code@ dup 0 == if drop r ct-compile end
        dup CgCode.count@ 0
        let code:CgCode n i in
            while i n < do
                code.ops.addr i CgOp.[] dup CgOp.op@ 26 == if
                    CgOp.arg@ str-text
                    dup 1 > and-if over u8@ '&' == end if 1 - swap 1 + swap end
                    let a k in
                        a k "exit" s= a k "CT" s= or
                        k 4 >= and-if a 4 "__wl" s= end or
                        k 7 >= and-if a 7 "__with_" s= end or
                        k 13 > and-if a 13 "__loop_index_" s= end or
                        a k ct-builtin-id 0 != or a u8@ '`' == or
                        not and-if a k find-name 0 == and-if a k sw-read 0 == end end if
                            ct-tb-n @
                            let s in
                                "'" tb-append e.name@ e.name_len@ tb-append "' refers to unknown word '" tb-append
                                a k tb-append "'" tb-append
                                s tb-take str-text
                            end
                            "reported by --check-references; a word that is never emitted or run would otherwise compile"
                            note+
                            r a k macro-ref-place
                            let ln col in
                                a k r.file@ ln col ref-help
                                r.file@ file-abs-path str-text
                                let ma mn pa pn in
                                    "error" "reference-unknown" ma mn pa pn ln col 1 dg-render
                                end
                            end
                            dg-errs dg-errs @ 1 + !
                        end
                    end
                else
                    drop
                end
                1 i+!
            end
        end
    end
end

# The name's first place as a token in the body whose record it is (its
# start and the input's end, its line): the line and column (1 and 1 when
# it is not there).
[*, rec:CtBody, addr:ptr | n:int] -> [*, line:int | column:int]
word macro-ref-place
    let r:CtBody a n in
        r.start@ r.line@
        let p ln in
            while p n + r.end@ <= do
                p u8@ '\n' == if 1 ln+! end
                p u8@ 32 > and-if p 1 - u8@ 32 <= end
                and-if p n a n s= and-if p n + u8@ 32 <= end end
                if
                    # (the column: back to the line's start, or a NUL before
                    # the text)
                    p
                    let q in
                        while q 1 - u8@ dup '\n' != swap 0 != and do -1 q+! end
                        ln p q - 1 + ret
                    end
                end
                1 p+!
            end
            1 1
        end
    end
end

# The unknown words its ops name.
[* | entry:Entry] -> [*]
word refs-of
    dup lw-rec
    let e r:Def in
        r.ops@
        let p:LogOp in
            while p r.ops_end@ < do
                p.kind@ is? [3 | 12] if
                    p.a@ p.n@
                    let a n in
                        # (not l2s's names of a let's and a for's words, nor CT, the
                        # compile-time built-ins and quotations, which are no
                        # words of the program)
                        a n "exit" s= a n "get_addr" s= or a n "CT" s= or
                        # (a list's [ and ] in a compile-time body's ops, see pv-line-log)
                        a n "[" s= or a n "]" s= or
                        n 4 >= and-if a 4 "__wl" s= end or
                        n 7 >= and-if a 7 "__with_" s= end or
                        n 13 > and-if a 13 "__loop_index_" s= end or
                        a u8@ '`' == or
                        not and-if a n find-name 0 == and-if a n ct-builtin-id 0 == end end if
                            ct-tb-n @
                            let s in
                                "'" tb-append e Entry.name@ e Entry.name_len@ tb-append "' refers to unknown word '" tb-append
                                a n tb-append "'" tb-append
                                s tb-take str-text
                            end
                            "reported by --check-references; a word that is never emitted or run would otherwise compile"
                            note+
                            a n p.file@ p.line@ p.col@ ref-help
                            p.file@ file-abs-path str-text
                            let ma mn pa pn in
                                "error" "reference-unknown" ma mn pa pn p.line@ p.col@ 1 dg-render
                            end
                            dg-errs dg-errs @ 1 + !
                        end
                    end
                end
                LogOp.size p+!
            end
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm opt-chkref { lea rax, [rel l2s_vars + 0xb60] } ;   # --check-references

# A place lint-token goes on from.
struct ReadFrom
    field cur ptr
    field end ptr
end

# The next token of a file the lints read: a quotation's text read as its
# tokens (qs: the places to go on from after the quotations being read, their
# count first; tok-len 0 at the file's end).
[* | qs:ptr] -> [*]
word lint-token
    let qs in
        begin
            token
            tok-len @ 0 == qs @ 0 > and if
                qs qs @ ReadFrom.[]
                let q:ReadFrom in
                    cur q.cur@ ! src-end q.end@ !
                end
                qs dup @ 1 - !
            else
                tok-len @ 1 > and-if tok @ u8@ '`' == end qs @ 32 < and if
                    qs qs @ 1 + ReadFrom.[]
                    let q:ReadFrom in
                        tok @ tok-len @ + q.cur! src-end @ q.end!
                    end
                    qs dup @ 1 + !
                    cur tok @ 1 + ! src-end tok @ tok-len @ + 1 - !
                else
                    ret
                end
            end
        again
    end
end

# The bits of the cells that are a local's address (the top's 1) after a
# stack word of that name; -1 when it is none.
[*, mask:int, addr:ptr | n:int] -> [* | mask:int]
word pure-mask
    let m a n in
        a n "dup" s= if m 1 shl m 1 band bor ret end
        a n "drop" s= if m 1 shr ret end
        a n "swap" s= if m -4 band m 1 band 1 shl bor m 1 shr 1 band bor ret end
        a n "over" s= if m 1 shl m 1 shr 1 band bor ret end
        a n "nip" s= if m 2 shr 1 shl m 1 band bor ret end
        a n "tuck" s= if
            m 2 shr 3 shl m 1 band 2 shl bor m 1 shr 1 band 1 shl bor m 1 band bor ret
        end
        a n "2dup" s= if m 2 shl m 3 band bor ret end
        a n "2drop" s= if m 2 shr ret end
        a n "rot" s= if
            m 3 shr 3 shl m 2 shr 1 band bor m 1 band 1 shl bor m 1 shr 1 band 2 shl bor ret
        end
        a n "-rot" s= if
            m 3 shr 3 shl m 1 shr 1 band bor m 2 shr 1 band 1 shl bor m 1 band 2 shl bor ret
        end
        -1
    end
end

# A pure-check message's start, into ct-tb (from lint-s on).
[* | entry:Entry] -> [*]
word pure-head
    ct-tb-n @ lint-s swap !
    "'" tb-append dup Entry.name@ swap Entry.name_len@ tb-append "' is pure, but it " tb-append
end

# The message ct-tb holds from lint-s on, an error at the op.
[*, op:LogOp | length:int] -> [*]
word pure-report
    let o:LogOp n in
        lint-s @ tb-take str-text
        o.file@ file-abs-path str-text
        let ma mn pa pn in
            "error" "definition-pure-error" ma mn pa pn o.line@ o.col@ n 1 max dg-render
        end
        dg-errs dg-errs @ 1 + !
    end
end

# A pure definition's ops: an error at each one that reads or writes
# memory other than its locals', makes a list or calls a word that is
# not pure.  The cells that hold a local's address are followed through
# literals and the stack words (bits of m), up to a branch or a label.
[* | entry:Entry] -> [*]
word pure-check-word
    dup lw-rec
    let e r:Def in
        r.ops@ r.ops_end@ 0
        let p:LogOp q m in
            while p q < do
                p.kind@
                let k in
                    k is? [1 | 16] if
                        m 1 shl m!
                    elif k 2 == if
                        # (a string, or here: two cells)
                        m 2 shl m!
                    elif k 13 == if
                        e pure-head "makes a list (a `[ ... ]` allocates)" tb-append
                        p 1 pure-report
                        0 m!
                    elif k 3 == if
                        p.a@ p.n@
                        let a n in
                            a n "__wl_" starts? if
                                m 1 shl 1 bor m!
                            elif a n "__with_" starts? if
                                0 m!
                            elif a n "@" s= m 1 band 0 != and if
                                m -2 band m!
                            elif a n "!" s= m 2 band 0 != and if
                                m 2 shr m!
                            elif m a n pure-mask dup -1 != if
                                m!
                            else
                                drop
                                a n find-name
                                let c in
                                    c and-if c Entry.flags@ 0x200000000000 band 0 != end if
                                        c fx-decl
                                        fd-hi @ fd-ho @ and if m fd-in @ shr fd-out @ shl m! else 0 m! end
                                    else
                                        e pure-head
                                        a n "@" s= if
                                            "reads memory with '@' (only its locals' cells)" tb-append
                                        elif a n "!" s= if
                                            "writes memory with '!' (only its locals' cells)" tb-append
                                        else
                                            "calls '" tb-append a n tb-append "', which is not pure" tb-append
                                        end
                                        p n pure-report
                                        0 m!
                                    end
                                end
                            end
                        end
                    else
                        0 m!
                    end
                end
                LogOp.size p+!
            end
        end
    end
end

# Each pure word definition checked (pure-check-word; an eval's text's own); an :asm word's
# pure is taken as written.
[*] -> [*]
word pure-check
    rc-from @
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.flags@ dup 0x200000000000 band 0 != swap 16 band 0 == and
                e Entry.kind@ is? [0 | 2] and if
                    e Entry.name@ e Entry.name_len@ find-name e == if e pure-check-word end
                end
            end
            1 i+!
        end
    end
end

# The name of a word made by a macro is written in the program's own text,
# an argument of the macro's (`defw made`), not in the text it emits.
[* | entry:Entry] -> [* | bool]
word lint-named-by-hand?
    let e:Entry in
        e.name@ addr-place
        let pf pa in
            pf and-if pf own-file? end not if 0 ret end
            pa e.name_len@ e.name@ e.name_len@ s= not if 0 ret end
            # (after the keyword of the emitted text: the macro's own name)
            e lw-rec Def.shown@
            while dup u8@ c-space? not do 1 + end
            while dup u8@ c-space? do 1 + end
            pa !=
        end
    end
end

# The lints on the definitions of the program's files: l2s's own, then the
# plugins.
[*] -> [*]
word run-lints
    lint-on @ lint-defs @ or 0 == if ret end
    lint-held list-make !
    lint-on @ if own-lints end
    lint-plugins
    lint-held @ lint-held 0 ! lint-tell
end

# The ones that are l2s's own.
[*] -> [*]
word own-lints
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.before@ 0 == if
                    e Entry.name@ e Entry.name_len@ find-name
                    let s in
                        s and-if s lint-own? end if s lint-word end
                    end
                end
            end
            1 i+!
        end
    end
end

# ---- --diagnostics-format json and sarif: each diagnostic a record

# As a JSON string (UTF-8 kept), into the output.
[*, addr:ptr | n:int] -> [*]
word json-str
    '"' emit
    let a n in
        n for
            a n + r@ - u8@
            let c in
                c '"' == if "\\\"" put
                elif c '\\' == if "\\\\" put
                elif c '\n' == if "\\n" put
                elif c '\r' == if "\\r" put
                elif c '\t' == if "\\t" put
                elif c 8 == if "\\b" put
                elif c 12 == if "\\f" put
                elif c 32 < if
                    "\\u00" put c 4 shr et-hex emit c 15 band et-hex emit
                else
                    c emit
                end
            end
        end
    end
    '"' emit
end

# Lines (each ending with a newline) as a JSON array of strings.
[*, addr:ptr | n:int] -> [*]
word json-lines
    '[' emit
    0
    let b n first in
        while n 0 > do
            0
            let k in
                while b k + u8@ '\n' != do 1 k+! end
                first if ',' emit end 1 first!
                b k json-str
                k 1 + b+! n k - 1 - n!
            end
        end
    end
    ']' emit
end

# A fix of a diagnostic (fx-buf).
struct Fix
    field line int
    field col int
    field len int           # in characters
    field text ptr          # what replaces it
    field text_len int
    field certain int       # it is what was meant (else a guess, or one of several)
end

# The fixes of the helps a did-you-mean
# gives: the name suggested in place of the text at the place (up to white
# space); of a library to import, the import, a new line of the file (see
# import-fix); and of an idiom lint's `A B` that does nothing, the two words
# deleted.
[*, path-addr:ptr, path-n:int, line:int | column:int] -> [*]
word dg-fixes
    fx-n 0 ! 0 fx-imports!
    let pa pn line col in
        pa pn line source-line not if
            2drop ret
        end
        2dup col 1 - cp-offset 0
        let sa sn i k in
            i sn > if ret end
            fx-ca @ fx-cn @ "warning-idiom" s= and-if fx-ma @ u8@ '`' == end if
                sa i + sn i - line col idiom-fix
            end
            while i k + sn < and-if sa i + k + u8@ c-space? not end do 1 k+! end
            k 0 == if ret end
            hp-buf hp-n @
            let b n in
                while n 0 > do
                    0
                    let j in
                        while b j + u8@ '\n' != do 1 j+! end
                        # (the name goes to the `'?`)
                        b j "'?" text-find let q in
                            j 17 >= and-if b 14 "did you mean '" s= q 14 > and end
                            if
                                fx-buf fx-n @ +
                                let f:Fix in
                                    line f.line! col f.col! sa i + k cp-count f.len! b 14 + f.text! q 14 - f.text_len!
                                    near-sure? f.certain!
                                end
                                fx-n fx-n @ Fix.size + !
                            end
                            pa pn b j import-fix
                        end
                        j 1 + b+! n j - 1 - n!
                    end
                end
                # (an import of several is a choice)
                fx-imports @ 1 > if fx-n @ Fix.size / for i in fx-buf i Fix.[] 0 Fix.certain! end end
            end
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm fx-ca { lea rax, [rel l2s_vars + 0xaf0] } ;        # the diagnostic dg-fixes gives the fixes
[*] -> [* | p:ptr:rax]
inline :asm fx-cn { lea rax, [rel l2s_vars + 0xaf8] } ;        # of: its code and message
[*] -> [* | p:ptr:rax]
inline :asm fx-ma { lea rax, [rel l2s_vars + 0xb00] } ;
[*] -> [* | p:ptr:rax]
inline :asm fx-mn { lea rax, [rel l2s_vars + 0xb08] } ;

# Where a new import goes in the file: after the last of those it begins
# with, else before the first line that is no comment.
[*, pa:ptr | pn:int] -> [* | line:int]
word import-place
    1 0
    let pa pn line last in
        begin
            pa pn line source-line not if 2drop break end
            c-trim let a n in
                a n "import " starts? a n "cimport " starts? or if line last!
                elif n 0 <= if
                    # (an empty line)
                elif a u8@ '#' != if break end
            end
            1 line+!
        again
        last if last 1 + else line end
    end
end

# The fix of a help that ends with "add `import FILE`".
[*, pa:ptr, pn:int, help:ptr | n:int] -> [*]
word import-fix
    let pa pn b n in
        b n "add `import " text-find let k in
            k 0 < b n + 1 - u8@ '`' != or if ret end
            ct-tb-n @ let s in
                b k + 5 + n k - 6 - tb-append '\n' tb-byte
                s tb-take str-text
            end
            fx-buf fx-n @ +
            let f:Fix in
                f.text_len! f.text! pa pn import-place f.line! 1 f.col! 0 f.len!
                b n "did you mean" starts? not f.certain!
            end
            1 fx-imports+!
            fx-n fx-n @ Fix.size + !
        end
    end
end

# The fix of an idiom lint's "`A B` does
# nothing" when the line has A and B there (fx-ma, fx-mn the message).
[*, rest-addr:ptr, rest-n:int, line:int | column:int] -> [*]
word idiom-fix
    let ra rn line col in
        fx-ma @ 1 + fx-mn @ 1 -
        let ma mn in
            0
            let sp in
                while sp mn < and-if ma sp + u8@ ' ' != end do 1 sp+! end
                sp mn >= if ret end
                sp 1 +
                let t in
                    while t mn < and-if ma t + u8@ '`' != end do 1 t+! end
                    t mn >= if ret end
                    ma t + mn t - "` does nothing" s= not if ret end
                    sp t sp - 1 -
                    let la lb in
                        rn la < if ret end
                        ra la ma la s= not if ret end
                        la
                        let gap in
                            while gap rn < and-if ra gap + u8@ is? [' ' | '\t'] end do
                                1 gap+!
                            end
                            gap la > rn gap - lb >= and if
                                ra gap + lb ma sp + 1 + lb s= if
                                    fx-buf fx-n @ +
                                    let f:Fix in
                                        line f.line! col f.col! ra gap lb + cp-count f.len! 0 f.text! 0 f.text_len! 1 f.certain!
                                    end
                                    fx-n fx-n @ Fix.size + !
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm fx-n { lea rax, [rel l2s_vars + 0xa58] } ;         # the bytes of the fixes
[*] -> [* | p:ptr:rax]
inline :asm fx-buf { mov rax, [rel l2s_vars + 0x3328] } ;       # the fixes

# dg-render's diagnostic
# as a record: a JSON line in dg-buf (json), or a SARIF result kept for the
# log (sarif).
[*, label-a:ptr, label-n:int, code-a:ptr, code-n:int, msg-a:ptr, msg-n:int, path-a:ptr, path-n:int, line:int, col:int | len:int] -> [*]
word dg-record
    obuf @ on @
    let la ln ca cn ma mn pa pn line col len sb so in
        pn 0 > line 0 > and
        let located in
            located not if 0 line! 0 col! 0 len! else
                col 0 > if len 1 max len! else 0 len! end
            end
            fx-n 0 !
            fx-ca ca ! fx-cn cn ! fx-ma ma ! fx-mn mn !
            located if pa pn line col dg-fixes fixes-given end
            opt-dfmt @ 1 == if
                obuf dg-buf ! on dg-n @ !
                "{\"severity\":" put la ln json-str
                ",\"code\":" put ca cn json-str
                ",\"message\":" put ma mn json-str
                ",\"path\":" put located if pa pn json-str else "null" put end
                ",\"line\":" put line put-dec ",\"column\":" put col put-dec
                ",\"length\":" put len put-dec
                lint-span @ if lint-span @ span-json end
                ",\"notes\":" put nt-buf nt-n @ json-lines
                ",\"helps\":" put hp-buf hp-n @ json-lines
                ",\"fixes\":[" put
                0
                let i in
                    while i fx-n @ < do
                        fx-buf i +
                        let f:Fix in
                            i if ',' emit end
                            "{\"line\":" put f.line@ put-dec ",\"column\":" put f.col@ put-dec
                            ",\"length\":" put f.len@ put-dec ",\"replacement\":" put
                            f.text@ f.text_len@ json-str
                            f.certain@ if ",\"certain\":true" put end
                            '}' emit
                        end
                        Fix.size i+!
                    end
                end
                "]}" say
                dg-n on @ !
            else
                # (a line of dg-buf, as json's: sarif-log joins them)
                obuf dg-buf ! on dg-n @ !
                "{\"ruleId\":" put cn if ca cn else "l2" end json-str
                ",\"level\":" put
                la ln "error" s= if "error" elif la ln "warning" s= if "warning" else "note" end json-str
                ",\"message\":{\"text\":" put ma mn json-str '}' emit
                located if
                    ",\"locations\":[{\"physicalLocation\":{\"artifactLocation\":{\"uri\":" put pa pn json-str
                    "},\"region\":{\"startLine\":" put line put-dec
                    col if
                        ",\"startColumn\":" put col put-dec
                        lint-span @ and-if lint-span @ LintSpan.end_line@ end if
                            ",\"endLine\":" put lint-span @ LintSpan.end_line@ put-dec
                            ",\"endColumn\":" put lint-span @ LintSpan.end_col@ put-dec
                        else
                            ",\"endColumn\":" put col len + put-dec
                        end
                    end
                    "}}}]" put
                    lint-span @ if lint-span @ span-sarif end
                end
                fx-n @ if
                    ",\"fixes\":[" put
                    0
                    let i in
                        while i fx-n @ < do
                            fx-buf i +
                            let f:Fix in
                                i if ',' emit end
                                "{\"description\":{\"text\":" put
                                ct-tb-n @
                                let s in
                                    f.text_len@ if
                                        f.len@ if "replace with '" else "insert '" end tb-append
                                        f.text@ f.text_len@ c-trim tb-append "'" tb-append
                                    else
                                        "delete" tb-append
                                    end
                                    ct-tb s + ct-tb-n @ s - json-str
                                    ct-tb-n s !
                                end
                                "},\"artifactChanges\":[{\"artifactLocation\":{\"uri\":" put pa pn json-str
                                "},\"replacements\":[{\"deletedRegion\":{\"startLine\":" put f.line@ put-dec
                                ",\"startColumn\":" put f.col@ put-dec
                                ",\"endColumn\":" put f.col@ f.len@ + put-dec
                                "},\"insertedContent\":{\"text\":" put f.text@ f.text_len@ json-str
                                "}}]}]}" put
                            end
                            Fix.size i+!
                        end
                    end
                    ']' emit
                end
                nt-n @ hp-n @ or if
                    ",\"properties\":{\"notes\":" put nt-buf nt-n @ json-lines
                    ",\"helps\":" put hp-buf hp-n @ json-lines '}' emit
                end
                '}' emit nl
                dg-n on @ !
            end
        end
        obuf sb ! on so !
    end
    nt-n 0 ! hp-n 0 ! fixes-drop
end

# sarif's log, of the results kept, on stderr.
[*] -> [*]
word sarif-log
    opt-dfmt @ 2 != if ret end
    # (the output's buffer kept: the program's assembly may be in it)
    obuf @ on @
    let sb so in
    obuf errbuf ! on 0 !
    "{\"$schema\":\"https://json.schemastore.org/sarif-2.1.0.json\",\"version\":\"2.1.0\"," put
    "\"runs\":[{\"tool\":{\"driver\":{\"name\":\"l2\"}},\"results\":[" put
    2 errbuf on @ write-all
    # (the records, one a line in dg-buf, joined by commas)
    obuf errbuf ! on 0 !
    dg-buf dg-n @
    let b n in
        while n 0 > do
            0
            let k in
                while b k + u8@ '\n' != do 1 k+! end
                b dg-buf > if ',' emit end
                b k put
                k 1 + b+! n k - 1 - n!
            end
        end
    end
    dg-n 0 !
    "]}]}" say
    2 errbuf on @ write-all
    opt-dfmt 0 !
    obuf sb ! on so !
    end
end

# A notice (of a
# definition made again, a control word overridden) as a record.
[*, severity-addr:ptr, severity-n:int, message-addr:ptr | message-n:int] -> [*]
word notice-record
    let ma mn in 0 0 ma mn end 0 0 0 0 0 notice-record-at
end

# A notice as a record, with its code and place (path 0 0: none).
[*, sa:ptr, sn:int, ca:ptr, cn:int, ma:ptr, mn:int, pa:ptr, pn:int, line:int, column:int | length:int] -> [*]
word notice-record-at
    let sa sn ca cn ma mn pa pn l c n in
        dg-n @
        let d0 in
            nt-n @ hp-n @
            let nn hn in
                nt-n 0 ! hp-n 0 ! fixes-drop
                sa sn ca cn ma mn pa pn l c n dg-record
                nt-n nn ! hp-n hn !
            end
            # (json: written now)
            opt-dfmt @ 1 == if
                2 dg-buf d0 + dg-n @ d0 - write-all
                dg-n d0 !
            end
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm chk-errs { lea rax, [rel l2s_vars + 0x4238] } ;      # the checkers' warnings --Werror made errors (the compile fails)

# A checker's warning ("warning: ..." or "[stack-check] warning: ...", a
# newline after) at a place (line 0: none): an error under --Werror, a record
# of its own in --diagnostics-format json/sarif.
[*, code-a:ptr, code-n:int, text-a:ptr, text-n:int, file:File, line:int | column:int] -> [*]
word chk-notice
    let ca cn ta tn f l c in
        f quiet-file? if ret end
        # (-v: the call-site check's warnings counted, see call-sites)
        vb @ if vb @ dup Verbose.issues@ 1 + Verbose.issues! end
        0
        let w in
            while w 9 + tn <= and-if ta w + 9 "warning: " s= not end do 1 w+! end
            opt-werror @ if chk-errs chk-errs @ 1 + ! end
            opt-dfmt @ if
                opt-werror @ if "error" else "warning" end ca cn
                ta w + 9 + tn w - 9 - 1 -
                l 0 > f 0 != and if f file-abs-path str-text l c 1 else 0 0 0 0 0 end
                notice-record-at
            elif opt-werror @ if
                2 ta w write-all 2 "error: " write-all
                2 ta w + 9 + tn w - 9 - write-all
            else
                2 ta tn write-all
            end
        end
    end
end

# Where a definition is in the source: its first op that has a place
# (line 0: none).
[* | entry:Entry] -> [*, file:File|0, line:int | column:int]
word def-place
    lw-rec dup Def.ops@ swap Def.ops_end@
    let p:LogOp q in
        while p q < do
            p.line@ 0 > if p.file@ p.line@ p.col@ ret end
            LogOp.size p+!
        end
    end
    0 0 0
end

[* | n:int] -> [* | digits:int]
word dec-width
    1 swap
    while dup 9 > do
        10 / swap 1 + swap
    end
    drop
end

# The line of the file (read again).
[*, path-a:ptr, path-n:int | line:int] -> [*, addr:ptr, n:int | bool]
word source-line
    let pa pn ln in
        pa pn pg-file-named dup if ln pg-source-line ret end drop
        live-source @ if pa pn ln live-source @ call if 1 ret end 2drop end
        src-scr 0x800000 + pa pn cmd-str drop
        src-scr 0x800000 + 0 0 syscall.open
        dup 0 < if
            drop 0 0 0 ret
        end
        let fd in
            src-scr 0
            let p total in
                begin
                    fd p total + 1048576 syscall.read
                    dup 0 > if
                        total+!
                    else
                        drop break
                    end
                again
                fd syscall.close drop
                p total + 0 u8!
                ln 1 - for
                    while p u8@ 0 != and-if p u8@ '\n' != end do
                        1 p+!
                    end
                    p u8@ 0 == if
                        0 0 0 ret
                    end
                    1 p+!
                end
                p u8@ 0 == ln 1 > and if
                    0 0 0 ret
                end
                0
                let k in
                    while p k + u8@ dup 0 != swap '\n' != and do
                        1 k+!
                    end
                    k 0 > and-if p k + 1 - u8@ '\r' == end if
                        -1 k+!
                    end
                    p k 1
                end
            end
        end
    end
end

# The diagnostic, with the notes and helps made, into dg-buf.
[*, level-a:ptr, level-n:int, code-a:ptr, code-n:int, msg-a:ptr, msg-n:int, path-a:ptr, path-n:int, line:int, col:int | len:int] -> [*]
word dg-render
    opt-dfmt @ if
        dg-record ret
    end
    obuf @ on @
    let la ln ca cn ma mn pa pn line col len sb so in
        obuf dg-buf ! on dg-n @ !
        # (in colours when stderr takes them: decided when it is told, for what the
        # cache may keep)
        dg-hue bc-on @ la ln "error" s= not and if 2 else 2 color-on? end !
        la ln dg-level-color dg-esc la ln put
        cn 0 > if
            "\e[2m" dg-esc "[" put ca cn put "]" put
        end
        "\e[0m" dg-esc "\e[1m" dg-esc ": " put ma mn put "\e[0m" dg-esc nl
        pn 0 > and-if pa u8@ '<' == and-if pa pn pg-file-named not end end if
            # (a place in a text of compile-time code's: alone)
            "  " put "\e[1;34m" dg-esc "-->" put "\e[0m" dg-esc ' ' emit
            pa pn put ":" put line put-dec
            col 0 > if ":" put col put-dec end
            nl
        elif pn 0 > line 0 > and if
            "  " put "\e[1;34m" dg-esc "-->" put "\e[0m" dg-esc ' ' emit
            pa pn put ":" put line put-dec
            col 0 > if
                ":" put col put-dec
            end
            nl
            pa pn line source-line not if
                2drop
                nt-buf nt-n @ 0 0 dg-lines
                hp-buf hp-n @ 1 0 dg-lines
            else
                line dec-width
                let sa sn pad in
                    "  " put "\e[1;34m" dg-esc pad for ' ' emit end " |" put "\e[0m" dg-esc nl
                    "  " put "\e[1;34m" dg-esc line put-dec " |" put "\e[0m" dg-esc ' ' emit sa sn put nl
                    col 0 > if
                        "  " put "\e[1;34m" dg-esc pad for ' ' emit end " |" put "\e[0m" dg-esc ' ' emit
                        col 1 - for ' ' emit end
                        la ln dg-level-color dg-esc
                        len 1 max for '^' emit end
                        "\e[0m" dg-esc nl
                    end
                    nt-buf nt-n @ 2 pad dg-lines
                    hp-n @ 0 > if
                        "  " put "\e[1;34m" dg-esc pad for ' ' emit end " |" put "\e[0m" dg-esc nl
                        hp-buf hp-n @ 3 pad dg-lines
                    end
                end
            end
        else
            nt-buf nt-n @ 0 0 dg-lines
            hp-buf hp-n @ 1 0 dg-lines
        end
        dg-n on @ !
        obuf sb ! on so !
    end
    nt-n 0 ! hp-n 0 ! fixes-drop
end

# exit, of every thread: an error in a thread compile-time code started ends
# the compile, not that thread, and one still running does not keep it from
# ending.  (In the library: its exit, which ends the eval.)
ifdef L2S_LIBRARY
[* | status:int] -> [*]
word l2s-quit exit end
elsedef
[* | status:int:rdi] -> [*]
:asm l2s-quit {
    mov eax, 231
    syscall
}
;
endif
noreturn

# The diagnostics reported, their count, and exit 1.
[*] -> [*]
word dg-finish
    ecap-end
    opt-dfmt @ 2 == if
        sarif-log
        dg-errs @ 0 > if 1 l2s-quit end
        dg-warns 0 ! ret
    end
    2 dg-buf dg-n @ write-all
    obuf errbuf ! on 0 !
    # (records carry no count line; sarif's log is written at the end)
    opt-dfmt @ if
        dg-n 0 !
        dg-errs @ 0 > if
            sarif-log 1 l2s-quit
        end
        dg-warns 0 ! ret
    end
    dg-errs @ 0 > if
        nl dg-errs @ put-dec
        dg-warns @ 0 > if
            " error(s) and " put dg-warns @ put-dec " warning(s) emitted" say
        else
            " error(s) emitted" say
        end
    else
        dg-warns @ 0 > if
            nl dg-warns @ put-dec " warning(s) emitted" say
        end
    end
    2 errbuf on @ write-all
    dg-n 0 !
    dg-errs @ 0 > if
        1 l2s-quit
    end
    dg-warns 0 !
end

# The control frame open innermost: "inside 'NAME' block opened at LINE:COLUMN"
[*] -> [*]
word frame-note
    dg-fn @ if
        dg-fa @ dg-fn @ note+ ret
    end
    # (a list literal opened in the innermost block)
    lst-n @ if
        lst-n @ 1 - 8 * lsts + @ ctl-n @ == if
            lstp lst-n @ 1 - Place.[]
            ct-tb-n @
            let p:Place s in
                "inside 'list' block opened at " tb-append p.line@ tb-dec ":" tb-append p.col@ tb-dec
                s tb-take str-text note+
            end
            ret
        end
    end
    ctl-n @
    let i in
        begin
            i 0 <= if
                ret
            end
            ctl i 1 - Block.[] Block.kind@ if break end
            -1 i+!
        again
        ctl-fr i 1 - BlockFrame.[]
        ct-tb-n @
        let f:BlockFrame s in
            "inside '" tb-append
            f.w.addr WordFrame.def@ if
                f.w.addr WordFrame.def@ BlockWord.type@ str-text
            elif f.frame@ if
                # (a block compile-time code opened: its type)
                f.frame@ frame-type
            else
                f.type@ frame-name
            end
            tb-append
            "' block opened at " tb-append f.line@ tb-dec ":" tb-append f.col@ tb-dec
            s tb-take str-text note+
        end
    end
end

[* | block-type:int] -> [*, addr:ptr | n:int]
word frame-name
    match
        [8] => "defer" [_] => "match"
    end
end

[*] -> [* | p:ptr:rax]
inline :asm ct-reading { lea rax, [rel l2s_vars + 0xe70] } ;    # the record of the definition read now
[*] -> [* | p:ptr:rax]
inline :asm ct-cur-rec { lea rax, [rel l2s_vars + 0xe78] } ;    # the record compile-time code is compiled of
[*] -> [* | p:ptr:rax]
inline :asm nt-pre { lea rax, [rel l2s_vars + 0xe68] } ;        # the notes kept before the code's and
                                         # the compile-time stack's

# The notes given set aside (k bytes of them), but those of nt-pre.
[*] -> [* | k:int]
word notes-aside
    nt-pre @ nt-n @ min
    let p in
        nt-buf p + nt-buf 0x80000 + nt-n @ p - copy-bytes
        nt-n @ p -
        nt-n p !
        nt-pre 0 !
    end
end

# The name the compile-time stack's frame i shows (0 0: none, l2s's own
# words of the top level's code).
[* | i:int] -> [*, addr:ptr | n:int]
word stack-frame-name
    8 * ct-cstack + @
    let fr in
        fr 0x4000000000000000 band if
            fr 0x3fffffffffffffff band
            dup 0 == if 0 ret end
            ct-locs swap CtPlace.[] dup CtPlace.tok@ swap CtPlace.tok_len@ ret
        end
        fr Entry.name@ fr Entry.name_len@ "__l2s_top_" starts? if 0 0 ret end
        fr Entry.name@ fr Entry.name_len@
    end
end

# "compile-time stack: A -> B", the compile-time words running (past 20 of
# them, the first 10 and the last 10, with how many are left out).
[*] -> [*]
word stack-note
    dg-nostack @ if ret end
    cs-n @ ct-cfloor @ <= if ret end
    0 ct-cfloor @
    let total i in
        while i cs-n @ < do
            i stack-frame-name nip if 1 total+! end
            1 i+!
        end
        total
    end
    let total in
        total 0 == if ret end
        ct-tb-n @
        let s in
            "compile-time stack: " tb-append
            ct-cfloor @ 0
            let i k in
                while i cs-n @ < do
                    i stack-frame-name
                    let a n in
                        n if
                            k 10 < k total 10 - >= or total 20 <= or if
                                k if " -> " tb-append end
                                a n tb-append
                            elif k 10 == if
                                " -> ... (" tb-append total 20 - tb-dec " more)" tb-append
                            end
                            1 k+!
                        end
                    end
                    1 i+!
                end
            end
            s tb-take str-text note+
        end
    end
end

# An error at the built-in compile-time code
# called (one of compile-time code, not one of ct-parser-*).
[*, code-addr:ptr | code-n:int] -> [* | bool]
word op-loc?
    let ca cn in
        ct-op-loc @ 0 == if
            0 ret
        end
        ca cn ct-code? cs-n @ ct-cfloor @ > or not if
            0 ret
        end
        cn 10 >= if ca 10 "ct-parser-" s= not else 1 end
    end
end

# An error of compile-time code (its category
# ct_execution_error or ct_diagnostic).
[*, code-addr:ptr | code-n:int] -> [* | bool]
word ct-code?
    let ca cn in
        cn 0 == if
            ct-calls @ 0 > ret
        end
        dg-cats ca cn tab-find not if
            2drop 0 ret
        end
        1 tab-field
        let a n in
            a n "ct_execution_error" s= a n "ct_diagnostic" s= or
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm dg-pemit { lea rax, [rel l2s_vars + 0x3518] } ;    # the definition an error found while it is read is told of
#        "while emitting" (0: none; this error's only)

# The parser's notes: the definition and the macro being read, the block
# open
[*] -> [*]
word context-notes
    context-def-notes
    xr-n @ if
        dg-pemit @ dup 0 == if drop dg-emit @ end
        dup if def-name-at else drop tok @ end xi-notes
    end
end

# The error is at the token, and that is in the text of the definition emitted, in the
# input file: its line says all that the definition's name would (not for code
# that a macro, compile-time code or another file made).
[*] -> [* | bool]
word dg-emit-seen?
    dg-line @ tok-line @ != if 0 ret end
    dg-emit @ let e:Entry in
        e def-name-at let d in
            d 0 == tok @ d < or if 0 ret end
            main-file @ dup 0 != over d addr-file == and swap tok @ addr-file == and
        end
    end
end

[*] -> [*]
word context-def-notes
    ct-tb-n @
    let s in
        dg-pemit @ if
            "while emitting '" tb-append dg-pemit @ Entry.name@ dg-pemit @ Entry.name_len@ tb-append "'" tb-append
            s tb-take str-text note+
            ret
        end
        # (not the top level's, nor the words made for its code: it is no
        # definition)
        cur-def @ 0 != cur-def @ top-entry @ != and
        dup if cur-def @ Entry.name@ cur-def @ Entry.name_len@ "__l2s_top_" starts? not and end
        if
            "while parsing definition '" tb-append cur-def @ Entry.name@ cur-def @ Entry.name_len@ tb-append "'" tb-append
            s tb-take str-text note+
        end
        cur-mac-n @ 0 > if
            "while parsing macro '" tb-append cur-mac @ cur-mac-n @ tb-append "'" tb-append
            s tb-take str-text note+
        end
        dg-emit @ 0 != if
            dg-emit-seen? if ret end
            "while emitting '" tb-append dg-emit @ Entry.name@ dg-emit @ Entry.name_len@ tb-append
            # (an inline word's body: where it is copied)
            dg-emit @ Entry.kind@ is? [2 | 3] if " (inline)" tb-append end
            "'" tb-append
            s tb-take str-text note+
        else
            frame-note
            # (the token read came from expansions: as deep as the inputs
            # they pushed)
            exp-depth dup 0 > if
                "during macro expansion depth " tb-append tb-dec
                s tb-take str-text note+
            else
                drop
            end
        end
    end
end

# An error's code, "compile-error" when it has none (no table lists the error:
# the code its handlers see).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word code-or-compile-error
    dup 0 == if 2drop "compile-error" end
end

# An error at the
# file's line (with the token's column when it is on it), MSG or "MSG:
# EXTRA"; the compile goes on after it when it may.
[*, msg-addr:ptr, msg-len:int, extra-addr:ptr, extra-len:int, file:File | line:int] -> [*]
word fail-at
    unmute
    bd-read-e @ if body-fail-place end
    xi-used @ if xi-fail-place end
    rec-f file @ ! rec-ln tok-line @ !
    let ma mn xa xn f ln in
        cd-on @ if ma mn xa xn f ln cd-error end
        # (the words compile-time code runs end: the error unwinds them)
        ct-exec-unwind
        ma mn xa xn dg-split
        let a n ca cn in
            # (an error of a frontend's entry: the frontend's)
            fe-calling @ if a n fe-entry-failed end
            ca cn xa-fail
            # (one an event handler raises, compiler.error's handlers
            # among them, is dispatched to the others: once)
            rec-done @ ev-sb @ 0 != and if
                rec-f f ! rec-ln ln !
                a n ca cn code-or-compile-error ev-nested-dispatch
                rec-f f ! rec-ln ln !
            end
            pend-n @ if
                # (a handler failed: its error and the one dispatched, that
                # first when the dispatch was terminal; the chain ends in an
                # error)
                rec-started @ if
                    rec-started 0 !
                    "error" rec-diag @ rec-attempt @ rec-chain-limit @ rec-end-publish
                end
                rec-term 0 !
                dg-n @
                let sn in
                    a n ca cn f ln dg-coded 2drop
                    pend-term @ if
                        dg-buf sn + dg-buf 0x800000 + dg-n @ sn - copy-bytes
                        pend-buf dg-buf sn + pend-n @ copy-bytes
                        dg-buf 0x800000 + dg-buf sn + pend-n @ + dg-n @ sn - copy-bytes
                        dg-n dg-n @ pend-n @ + !
                    else
                        pend-buf dg-buf dg-n @ + pend-n @ copy-bytes
                        dg-n dg-n @ pend-n @ + !
                    end
                    dg-errs dg-errs @ 1 + !
                    pend-n 0 !
                    dg-finish
                end
            end
            # (dispatched to compiler.error's handlers: a handler resuming
            # retries, as nothing changes the same error, up to the retry
            # limit) (one of no code too, as "compile-error")
            rec-done @ not if
                rec-f f ! rec-ln ln !
                dg-col @ dg-len @ dg-line @ dg-emit @ dg-xa @ dg-xn @ dg-fa @ dg-fn @ dg-nostack @ dg-noctx @
                dg-pa @ dg-pn @
                let c1 c2 c3 em xa1 xn1 fa1 fn1 ns1 nc1 pa1 pn1 in
                    a n ct-str
                    dg-cats ca cn tab-find if 1 tab-field else 2drop "unclassified_error" end
                    let m ka kn in
                        ka kn "emission_error" s= if 2 else 1 end
                        0
                        # (a handler's: left out of its error's dispatch)
                        ev-jb-on @ ev-sb @ 0 != and ev-excl-n @ 32 < and if
                            ev-excl ev-excl-n @ 8 * + ev-sb @ @ !
                            ev-excl-n ev-excl-n @ 1 + !
                            ev-resumed 2 !
                        end
                        let st tries in
                            begin
                                dg-col c1 ! dg-len c2 ! dg-line c3 ! dg-emit em !
                                dg-xa xa1 ! dg-xn xn1 ! dg-fa fa1 ! dg-fn fn1 !
                                dg-nostack ns1 ! dg-noctx nc1 ! dg-pa pa1 ! dg-pn pn1 !
                                # (no main, retried: the emission begins
                                # again, its passes first)
                                tries and-if ca cn "emission-main-missing" s= end if
                                    emission-opt-events
                                end
                                1 tries!
                                m st ca cn code-or-compile-error ka kn recover not if
                                    break
                                end
                                # (an event handler's, resumed: its dispatch goes
                                # on with the next handler)
                                ev-resumed @ if ev-resumed 1 ! break end
                            again
                        end
                    end
                    dg-col c1 ! dg-len c2 ! dg-line c3 ! dg-emit em !
                    dg-xa xa1 ! dg-xn xn1 ! dg-fa fa1 ! dg-fn fn1 !
                    dg-nostack ns1 ! dg-noctx nc1 ! dg-pa pa1 ! dg-pn pn1 !
                end
                ev-resumed @ if
                    ev-excl-n @ 0 > if ev-excl-n ev-excl-n @ 1 - ! end
                    ev-resumed @ 1 == if
                        ev-resumed 0 !
                        rec-done 0 ! rec-f 0 ! pe-a 0 ! pend-n 0 !
                        ev-jb-throw
                    end
                    ev-resumed 0 !
                end
            end
            # (and then the code that published the event its handler
            # failed in ends)
            ev-sb @ if ev-sb @ ev-sb 0 ! ct-exec-unwind ev-sb swap ! end
            rec-done 0 ! rec-f 0 ! pe-a 0 !
            a n ca cn f ln dg-coded
            let ca2 cn2 in
                jb-on @ and-if ca2 cn2 dg-recoverable? qerr @ or ct-calls @ 0 == and end
                qerr 0 !
                dg-errs @ dg-max @ dup 0 == if drop 20 end < and if
                    skip-to-recovery
                    jb-throw
                end
                dg-finish
            end
        end
    end
end noreturn

# The
# error reported (the compile goes on).
[*, msg-addr:ptr, msg-len:int, extra-addr:ptr, extra-len:int, file:File | line:int] -> [*, code-addr:ptr | code-n:int]
word dg-error
    let f ln in
        dg-split f ln dg-coded
    end
end

# The message ("MSG: EXTRA"), and its code: the one it names
# ("[CODE] MSG"), or the table's code for its text (none: 0 0).
[*, msg-addr:ptr, msg-len:int, extra-addr:ptr | extra-len:int] -> [*, msg-addr:ptr, msg-len:int, code-addr:ptr | code-n:int]
word dg-split
    ct-tb-n @
    let ma mn xa xn s in
        xn 0 > if
            ma mn tb-append ": " tb-append xa xn tb-append
            s tb-take str-text
            let ta tn in
                ta ma! tn mn!
            end
        end
        0 0
        let ca cn in
            mn 3 > and-if ma u8@ '[' == end if
                1
                let k in
                    while k mn < and-if ma k + u8@ dup ']' != swap ' ' != and end do
                        1 k+!
                    end
                    k 1 + mn < and-if ma k + u8@ ']' == ma k + 1 + u8@ ' ' == and end if
                        ma 1 + ca! k 1 - cn!
                        k 2 + ma+! mn k - 2 - mn!
                    end
                end
            end
            cn 0 == if
                ma mn dg-code-of
                let ta tn in
                    ta ca! tn cn!
                end
            end
            # (an error no table lists has no code)
            ca cn "compile-error" s= if
                0 cn!
            end
            ma mn ca cn
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm pend-on { lea rax, [rel l2s_vars + 0x44d8] } ;     # pend-make's report (1: being made)
# The note of a chain of recovery attempts that reached its limit, once.
[*] -> [*]
word retry-note
    rec-term @ if
        ct-tb-n @
        let s in
            "error recovery retry limit (" tb-append rec-term @ tb-dec ") reached" tb-append
            s tb-take str-text note+
        end
        rec-term 0 !
    end
end

# The
# error reported, its code known.
[*, msg-addr:ptr, msg-len:int, code-addr:ptr, code-n:int, file:File | line:int] -> [*, code-addr:ptr | code-n:int]
word dg-coded
    let ma mn ca cn f ln in
        cn 0 == if
                notes-aside
                stack-note
                let k in
                    nt-buf 0x80000 + nt-buf nt-n @ + k copy-bytes
                    nt-n nt-n @ k + !
                end
            end
            cn 0 > if
                dg-helps ca cn tab-find if
                    let ha hn in
                        # (the code's note first, then those given)
                        notes-aside
                        ha hn 1 tab-field dup if note+ else 2drop end
                        stack-note
                        let k in
                            nt-buf 0x80000 + nt-buf nt-n @ + k copy-bytes
                            nt-n nt-n @ k + !
                        end
                        # (the code's helps, where the message has none of its own)
                        hp-n @ 0 == if
                            ha hn 2 tab-field dup if help+ else 2drop end
                            ha hn 3 tab-field dup if help+ else 2drop end
                        end
                    end
                else
                    2drop
                    notes-aside
                    stack-note
                    let k in
                        nt-buf 0x80000 + nt-buf nt-n @ + k copy-bytes
                        nt-n nt-n @ k + !
                    end
                end
            end
            # (an emission error's before the word emitted, in its text; after
            # its context when kept for a handler's failure, and a parse
            # error's)
            dg-emit @ pend-on @ not and if retry-note end
            dg-noctx @ not if
                context-notes
            end
            retry-note
            dg-xn @ if
                dg-xa @ dg-xn @ note+
            end
            f pg-notes
            0 0 0
            pl-op 0 !
            let col len line in
                dg-col @ 0 > if
                    dg-col @ col! dg-len @ len! dg-line @ line!
                else
                    ca cn op-loc? if
                        pl-op 1 !
                        # (an error of a built-in compile-time code called: at
                        # the call)
                        ct-locs ct-op-loc @ CtPlace.[]
                        let l:CtPlace in
                            l.col@ col! 1 len! l.line@ line! l.file@ f!
                        end
                    else
                    ln line!
                    tok @ tok-len @ tok-line @
                    # (at the token dispatched, when the error is at the
                    # token's place; an error of compile-time code at the last
                    # token read)
                    ln tok-line @ == f file @ == and dsp-file @ file @ == and dsp-len @ 0 > and
                    ca cn ct-code? not and if
                        drop drop drop dsp @ dsp-len @ dsp-line @ dsp-line @ line!
                    end
                    let ta tn tl in
                        tl line == f file @ == and tn 0 > and if
                            f 0 != and-if ta f File.start@ >= ta f File.end@ < and end if
                                ta col-of col! ta tn cp-count len!
                                ta tn "\n" has-text? if
                                    1 len!
                                end
                            end
                        end
                    end
                    end
                end
                pl-f f ! pl-pa dg-pa @ ! pl-pn dg-pn @ ! pl-line line ! pl-col col ! pl-len len !
                "error" ca cn ma mn
                dg-pn @ if
                    dg-pa @ dg-pn @
                else
                    f 0 != if f file-abs-path str-text else 0 0 end
                end
                line col len dg-render
            end
            dg-errs dg-errs @ 1 + !
            # (what was set for this error, used by each report of it)
            dg-col 0 ! dg-noctx 0 ! dg-xn 0 ! dg-fn 0 ! dg-nostack 0 ! dg-pn 0 ! dg-pemit 0 !
            ca cn
    end
end

# At the token's line.
[*, msg-addr:ptr | msg-len:int] -> [*]
word fail 0 0 file @ tok-line @ fail-at end noreturn

# At the token itself.
[*, msg-addr:ptr | msg-len:int] -> [*]
word fail-here
    dg-col tok-column ! dg-len tok @ tok-len @ cp-count ! dg-line tok-line @ !
    tok @ tok-len @ "\n" has-text? if
        dg-len 1 !
    end
    fail
end noreturn

# At the token dispatched last, without the parser's
# notes (for the checks at the end of the input).
[*, msg-addr:ptr | msg-len:int] -> [*]
word fail-dsp
    dg-col dsp @ col-of ! dg-len dsp @ dsp-len @ cp-count ! dg-line dsp-line @ ! dg-noctx 1 !
    0 0 dsp-file @ dsp-line @ fail-at
end noreturn

# The place of the token dispatched: of one compile-time code put back, where
# its text came from.
[*] -> [*, line:int, col:int | file:File]
word dsp-place
    dsp @ addr-token if
        dsp @ addr-place let pf pa in
            pf if pf pa file-line-of pa col-of pf ret end
        end
    end
    dsp-line @ dsp @ col-of dsp-file @
end

# An error at the token dispatched, in its context.
[*, msg-addr:ptr | msg-len:int] -> [*]
word fail-at-dsp
    dsp-place let l c f in
        dg-col c ! dg-len dsp @ dsp-len @ cp-count ! dg-line l !
        0 0 f l fail-at
    end
end noreturn

# The token is the one dispatched.
[*] -> [*]
word disp-set
    dsp tok @ ! dsp-len tok-len @ ! dsp-line tok-line @ ! dsp-file file @ !
end

# And the token (": TOKEN" after the message, unless
# it names its code).
[*, msg-addr:ptr | msg-len:int] -> [*]
word fail-tok
    over u8@ '[' == ct-calls @ 0 > or if
        fail
    end
    tok @ tok-len @ file @ tok-line @ fail-at
end noreturn

# Without a place.
[*, msg-addr:ptr | msg-len:int] -> [*]
word l2s-die
    ecap-end
    obuf errbuf ! on 0 !
    "l2s: " put say
    2 errbuf on @ write-all
    1 l2s-quit
end

# After an error parsing may go on from: the input up to the next form, the
# definitions open dropped
[*] -> [*]
word skip-to-recovery
    lexscan @ lexscan 1 !
    # (in top-level code: on to the next ;, end or definition; its code
    # dropped)
    cur-def @ top-entry @ == cur-def @ 0 != and if
        lg-mute top-lgm @ ! on top-on @ ! cur-def 0 !
    end
    top-ctl 0 !
    cur-def @ 0 != cur-mac-n @ 0 == and cur-mac-n @ 0 >
    # (an :asm or :py header being read: its body is text, one token, skipped
    # whole)
    ":asm" tok= ":py" tok= or ":py" tok=
    let ols iw im hs py in
        begin
            cur @ lineno @ mdepth @
            token
            tok-len @ 0 == if
                drop drop drop break
            end
            hs 1 == if 2 hs! drop drop drop continue end
            hs 2 == if
                "(" tok= py not and if 3 hs! drop drop drop continue end
                0 hs!
                "{" tok= if py raw-skip drop drop drop continue end
            end
            hs 3 == if
                ")" tok= if 2 hs! end
                drop drop drop continue
            end
            let oc ol od in
                "word" tok= ":asm" tok= or ":py" tok= or "extern" tok= or "macro" tok= or
                "const" tok= or "import" tok= or "inline" tok= or "preserve" tok= or "priority" tok= or
                "embed" tok= or if
                    mdepth @ od == if
                        cur oc ! lineno ol !
                    else
                        tok @ tok @ tok-len @ + push-input
                        cur tok @ !
                    end
                    tok-count tok-pc @ !
                    break
                end
                iw if
                    "end" tok= tok-column 1 == and if
                        break
                    end
                else
                    ";" tok= "end" tok= im not and or if
                        break
                    end
                end
            end
        again
        lexscan ols !
    end
    mb-live 0 !
    # (compile-time code being compiled: dropped too)
    ct-target 0 ! cgf-n 0 ! cgf-floor 0 ! ctb-n 0 ! ctb-floor 0 !
    ctl-n 0 ! 0 dfr-ctl! wdepth 0 ! cur-def 0 ! cur-mac-n 0 ! lst-n 0 ! in-rword 0 ! defining 0 !
    blk-type 0 ! prio-set 0 ! li-reset
    # (its locals: the next definition has none of that name)
    nlocals 0 ! floor 0 ! 0 let-nst!
end
