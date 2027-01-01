# Control frames of compile-time code: blocks, labels, what an end closes.

# ---- Control frames of compile-time code
#
# Compile-time code can open blocks of its own (stdlib/core/control.sl's if,
# for, while, ...).  A frame is a map: its "type", the labels it uses and
# "close_ops", the operations its end places (maps of "op" and "data").
# In a word's body a frame is a block on the control stack (ctl-fr holds
# it); in compile-time code being compiled, it is on cgf.  ct-target says
# which: 0 the program, 1 the code being compiled.  The operations are
# label, jump, branch_zero, for_begin, for_end, word and literal; a label
# is a name (in the program, its label; in compile-time code, a place
# found when the body is compiled).

# Which control word a definition can replace the name is (-1: none).
[*, addr:ptr | n:int] -> [* | i:int]
word override-index
    let a n in
        n 11 > if -1 ret end
        a u8@
        let c in
            c 'i' == if a n "if" s= if 0 ret end -1 ret end
            c 'e' == if
                a n "else" s= if 1 ret end
                a n "elif" s= if 5 ret end
                -1 ret
            end
            c 'f' == if a n "for" s= if 2 ret end -1 ret end
            c 'w' == if a n "while" s= if 3 ret end -1 ret end
            c 'd' == if
                a n "do" s= if 4 ret end
                a n "defer" s= if 7 ret end
                -1 ret
            end
            c 'l' == if a n "let" s= if 6 ret end -1 ret end
            c 'a' == if a n "arena-scope" s= if 8 ret end end
        end
        -1
    end
end

var ovr-pend                    # the control words overridden with no word of the name (bits),
                                # and (the bits 16 up) those overridden by name: a definition made
                                # after it is the override too (by name)

var ovr-told                    # the control words whose override was told (bits)

global ovr-sp           # the run-time state of compile-time code before the override of a control word the
global ovr-cs           # program's text has runs (ovr-sp 0: none does)
global ovr-rp
global ovr-lp
global ovr-bn
global ovr-sn
global ovr-fl
global ovr-ar

# That state noted.
[*] -> [*]
word ovr-keep
    ct-sp @ ovr-sp! cs-n @ ovr-cs! ct-rp @ ovr-rp! ct-lp @ ovr-lp!
    ct-bind-n @ ovr-bn! ct-save-n @ ovr-sn! ct-floor @ ovr-fl! ct-args @ ovr-ar!
end

# The override's run ended (its error is the text's own, as a control word's of the
# compiler: the next definitions are still read).
[*] -> [*]
word ovr-end
    ovr-sp@ 0 == if ret end
    ct-exec-unwind
    ct-sp ovr-sp@ ! cs-n ovr-cs@ ! ct-rp ovr-rp@ ! ct-lp ovr-lp@ !
    ct-bind-n ovr-bn@ ! ct-save-n ovr-sn@ ! ct-floor ovr-fl@ ! ct-args ovr-ar@ !
    ct-calls 0 ! 0 ovr-sp!
end

global fnm-at           # the name of the `for NAME in` read last whose for_begin op is to come
global fnm-n            # (0: it has none)

# The NAME in after a for of the program's own read: its loop is the next for_begin op's.
[*] -> [*]
word for-name-keep
    tok @ tok-len @ tok-line @ let a n l in
        for-name fnm-n! fnm-at!
        tok a ! tok-len n ! tok-line l !
    end
end

# That name, taken.
[*] -> [*, addr:ptr | n:int]
word for-name-taken fnm-at@ fnm-n@ 0 fnm-n! end

# The override of the token's control word (the i-th) told, the first
# time; let, defer and arena-scope quietly.
[* | i:int] -> [*]
word override-notice
    dup 5 > if drop ret end
    let i in
        ovr-told @ 1 i shl band if ret end
        ovr-told ovr-told @ 1 i shl bor !
        ct-tb-n @
        let s in
            "[warn] default control structure (" tb-append tok @ tok-len @ tb-append
            ") has been overridden; using custom implementation\n" tb-append
            ct-tb s + ct-tb-n @ s - notice-out
            ct-tb-n s !
        end
    end
end

# The token is a control word replaced by a definition (run here).
[*] -> [* | bool]
word control-override?
    tok @ tok-len @ override-index
    dup 0 < if drop 0 ret end
    # (no defer and no arena-scope are in compile-time code)
    dup 6 > ct-target @ and if drop 0 ret end
    find-word over 1 swap shl
    dup ovr-pend @ band swap 16 shl ovr-pend @ band
    let ix e pend named in
        # (registered with no word of the name: a word of none, no handler)
        e 0 == if
            pend if
                ct-tb-n @
                let s in
                    "[ct-word-unavailable] control override '" tb-append tok @ tok-len @ tb-append
                    "' is registered but its handler is not immediate" tb-append
                    s tb-take str-text fail-tok
                end
            end
            0 ret
        end
        e Entry.flags@ 32 band 0 == pend 0 == and named 0 == and if
            0 ret
        end
        e Entry.flags@ 1 band 0 == if
            ct-tb-n @
            let s in
                "[ct-word-unavailable] control override '" tb-append tok @ tok-len @ tb-append
                "' is registered but its handler is not immediate" tb-append
                s tb-take str-text fail-tok
            end
        end
        ix override-notice
        # (its line, as the compiler's own form's)
        ix 5 > opt-annot @ opt-debug @ or opt-cov @ or and if annotate-here end
        ix 2 == if for-name-keep end
        ct-calls @ 0 == if ovr-keep e imm-run 0 ovr-sp! else e imm-run end
        1
    end
end

# A copy (its keys and values lists new).
[* | map:CtMap] -> [* | map:CtMap]
word map-copy
    map-alloc
    let m:CtMap c:CtMap in
        m.keys@ list-copy c.keys!
        m.vals@ list-copy c.vals!
        c map-indexed
        c
    end
end

# The map's string key set.
[*, map:CtMap, addr:ptr, n:int, kind:int | payload:any] -> [*]
word map-sput
    let m a n k v in
        m 1 a n ct-str k v map-put
    end
end

# A frame's type ("" when it has none).
[* | map:CtMap] -> [*, addr:ptr | n:int]
word frame-type
    "type" map-lookup drop
    let k v in
        k 1 == if
            v str-text ret
        end
        ""
    end
end

# 1 a for loop's frame, 2 a while's or a begin's, 0 another's.
[* | map:CtMap] -> [* | k:int]
word frame-loop-kind
    frame-type
    let a n in
        a n "for" s= if
            1 ret
        end
        a n "while" s= a n "begin" s= or if
            2 ret
        end
        0
    end
end

# A new label's name, L_<prefix>_<n>.
[*, addr:ptr | n:int] -> [* | rec:StrRec]
word label-new
    ct-tb-n @
    let a n s in
        "L_" tb-append a n tb-append "_" tb-append a n label-new-num tb-dec
        s tb-take
    end
end

# The number of a new label of that prefix, from the count pv-lab keeps.  The
# code's own labels are L_KIND_ID, their ids not these numbers: one of the
# same name is written with a suffix (label-renamed?), and its ids after go
# past the number.
[*, addr:ptr | n:int] -> [* | num:any]
word label-new-num
    pv-lab @ dup 1 + pv-lab swap !
    let a n num in
        num labels @ >= if
            labels num 1 + !
        else
            num pv-lmc @ < if pv-lm @ num 8 * + @ 32 shr else 0 end
            let k in
                k 0 > k 13 < and and-if k pv-prefix a n s= end if
                    # (the count went back at the prompt: those past it are gone)
                    while lbl-ren-n @ 0 > and-if lbl-ren @ lbl-ren-n @ 1 - 8 * + @ num >= end do
                        lbl-ren-n lbl-ren-n @ 1 - !
                    end
                    lbl-ren lbl-ren-c lbl-ren-n @ pv-ensure
                    lbl-ren @ lbl-ren-n @ 8 * + num !
                    lbl-ren-n lbl-ren-n @ 1 + !
                end
            end
        end
        num
    end
end

# l2s's label of that id written L_KIND_ID_b: a label of compile-time
# code's has its name L_KIND_ID.
[* | id:int] -> [* | bool]
word label-renamed?
    lbl-ren-n @ 0 == if drop 0 ret end
    # (the numbers go up)
    0 lbl-ren-n @ let id lo hi in
        while lo hi < do
            lo hi + 2 / let mid in
                lbl-ren @ mid 8 * + @ let k in
                    k id == if 1 ret end
                    k id < if mid 1 + lo! else mid hi! end
                end
            end
        end
        0
    end
end

# A value put first.
[*, list:CtList, kind:int | payload:any] -> [*]
word list-front
    let l:CtList k v in
        l k v list-push
        l.count@ 1 - 0 max
        let j in
            while j 0 > do
                l.items@ j Value.[] l.items@ j 1 - Value.[] val@ val-put
                -1 j+!
            end
        end
        l.items@ k v val-put
    end
end

# The frame's close operations (a list made when it has none).
[* | map:CtMap] -> [* | list:any]
word close-ops
    let m in
        m "close_ops" map-lookup drop
        let k v in
            k 2 == if
                v ret
            end
            k 7 != if
                "control frame field 'close_ops' must be a list or nil" fail-tok
            end
            list-make
            let l in
                m "close_ops" 2 l map-sput
                l
            end
        end
    end
end

# Where a break or continue of a loop frame
# goes: a for's label of its own (made the first time, placed by its end:
# a continue's before its next turn, a break's after it), a while's or a
# begin's end or begin.
[*, map:CtMap, isbreak:int | kind:int] -> [*, addr:ptr | n:int]
word frame-target
    let m isbreak fk in
        fk 1 == if
            m isbreak if "break" else "continue" end map-lookup drop
            let k v in
                k 1 == if
                    v str-text ret
                end
            end
            isbreak if "for_break" else "for_continue" end label-new
            let r in
                m isbreak if "break" else "continue" end 1 r map-sput
                map-make
                let d in
                    d "op" 1 "label" ct-str map-sput
                    d "data" 1 r map-sput
                    m close-ops
                    isbreak if
                        8 d list-push
                    else
                        8 d list-front
                    end
                end
                r str-text
            end
            ret
        end
        m isbreak if "end" else "begin" end map-lookup drop
        let k v in
            k 1 != if
                ct-tb-n @
                let s in
                    "'" tb-append tok @ tok-len @ tb-append
                    "': the loop frame has no label to jump to" tb-append
                    s tb-take str-text fail
                end
            end
            v str-text
        end
    end
end

# An operation that cannot be made of the data.
[*, rec:StrRec | kind:int] -> [*]
word op-kind-error
    ct-tb-n @
    let r k s in
        cl-map @ if
            close-op-prefix ": cannot build a '" tb-append
        else
            "[ct-argument-type] ct-op-emit: cannot build a '" tb-append
        end
        r str-text tb-append "' op from a " tb-append
        k kind-text tb-append
        # (a close op's: inside its frame, checked before it closes; its entry
        # is still there)
        cl-map @ if ctl-n ctl-n @ 1 + ! end
        s tb-take str-text fail
    end
end

# A for_begin's or for_end's labels.
[*, kind:int | payload:any] -> [*, la:ptr, ln:int, ea:ptr | en:int]
word loop-labels
    let k v in
        k 8 != if
            "ct-op-emit: a for_begin or for_end op's data is a map of loop and end" fail-tok
        end
        v "loop" map-lookup drop v "end" map-lookup drop
        let lk lv ek ev in
            lk 1 != ek 1 != or if
                "ct-op-emit: a for_begin or for_end op's data is a map of loop and end" fail-tok
            end
            lv str-text ev str-text
        end
    end
end

# The label a ct-op-emit label's name is in the ops (one made for a
# name not seen).
[*, addr:ptr | n:int] -> [* | label:any]
word cl-num 2dup cl-num-as end

# The cell of the name's hash chain.
[*, addr:ptr | n:int] -> [* | addr:ptr]
word cl-bucket
    0xcbf29ce484222325 -rot fnv-bytes dup 32 shr bxor CEL_CHAINS 1 - band 8 * cel-hash @ +
end

# The i-th label put in its chain.
[* | i:int] -> [*]
word cl-chain
    let i in
        cel-tab @ i ShownLabel.[] let c:ShownLabel in
            c.name@ c.name_len@ cl-bucket let b in b @ c.next! b i 1 + ! end
        end
        i 1 + cel-hn!
    end
end

# The label is one as the compiler's own forms make (L_if_false_7): of that kind too, so
# that the code is what theirs is.
[*, label:int, addr:ptr | n:int] -> [*]
word cl-kind
    let l a n in
        n 5 < or-if a 2 "L_" s= not end if ret end
        n
        while dup 2 > and-if a over + 1 - u8@ is? ['0'..'9'] end do 1 - end
        let m in
            m n == m 4 < or or-if a m + 1 - u8@ '_' != end if ret end
            11 for k in
                k 1 + pv-prefix a 2 + m 3 - s= if l k 1 + rc-name-label ret end
            end
        end
    end
end

# The label of the name, which the graph shows as shown.
[*, addr:ptr, n:int, shown:ptr | shown-n:int] -> [* | label:any]
word cl-num-as
    let a n da dn in
        cel-hash @ 0 == if "cel-hash" grow-table cel-hash! end
        # (an eval that failed took its labels back: the chains anew)
        cel-hn @ cel-n @ != if
            cel-hash @ CEL_CHAINS cells 0 fill-bytes 0 cel-hn!
            cel-n @ for i in i cl-chain end
        end
        a n cl-bucket @
        let i in
            while i do
                cel-tab @ i 1 - ShownLabel.[] let c:ShownLabel in
                    c.name@ c.name_len@ a n s= if c.label@ ret end
                    c.next@ i!
                end
            end
        end
        cel-tab @ 0 == if "cel-tab" grow-table cel-tab swap ! end
        new-label
        cel-tab @ cel-n @ ShownLabel.[]
        let l c:ShownLabel in
            a c.name! n c.name_len! l c.label! da c.shown! dn c.shown_len!
            l a n cl-kind
            l
        end
        cel-n @ cl-chain
        cel-n cel-n @ 1 + !
    end
end

# A label's name as given (shown?: as the graph shows it; 0 0: none).
[*, label:int | shown?:int] -> [*, addr:ptr | n:int]
word cl-name
    let l sh in
        0 cel-n @
        let lo hi in
            while lo hi < do
                lo hi + 1 shr let m in
                    cel-tab @ m ShownLabel.[] let c:ShownLabel in
                        c.label@ l == if sh if c.shown@ c.shown_len@ else c.name@ c.name_len@ end ret end
                        c.label@ l < if m 1 + lo! else m hi! end
                    end
                end
            end
        end
        0 0
    end
end

# An operation placed in the program.
[*, rec:StrRec, kind:int | payload:any] -> [*]
word asm-emit-op
    let r k v in
        r str-text
        let a n in
            a n "label" s= a n "jump" s= or a n "branch_zero" s= or if
                k 1 != if
                    r k op-kind-error
                end
                # (a plain build's: ops, the labels named as given)
                rc-st? if
                    v str-text cl-num
                    a n "label" s= if dup li-label else
                        a n "jump" s= if dup li-jump else dup li-goto end
                    end
                    a n "label" s= if 10 elif a n "jump" s= if 9 else 8 end
                    swap 0 rc-put ret
                end
                v str-text li-hkey
                a n "label" s= if li-label else
                    a n "jump" s= if li-jump else li-goto end
                end
                a n "label" s= if
                    v str-text put ":" say ret
                end
                a n "jump" s= if
                    "    jmp " put v str-text put nl ret
                end
                pop-rax
                "    test rax, rax" say
                "    jz " put v str-text put nl
                ret
            end
            a n "for_begin" s= a n "for_end" s= or if
                k v loop-labels
                let la ln ea en in
                    # (its counter followed)
                    rc-st? if
                        la ln cl-num ea en cl-num let lab end_ in
                            a n "for_begin" s= if
                                li-rd li-rd @ 1 + ! lab for-name-taken li-push
                                11
                            else li-close 12 end
                            lab end_ rc-put
                        end
                        ret
                    end
                    a n "for_begin" s= if
                        pop-rax
                        "    cmp rax, 0" say
                        "    jle " put ea en put nl
                        li-rd li-rd @ 1 + !
                        # (as the compiler's own: a loop whose index is read keeps N
                        # beside its counter)
                        rc? if new-label dup 30 swap 0 rc-put
                        else "    sub r13, 8" say "    mov [r13], rax" say -1 end
                        for-name-taken li-push
                        li-n @ 1 - li-rec dw-loop-named
                        opt-align @ if "    align 16" say end
                        la ln put ":" say
                        ret
                    end
                    "    dec qword [r13]" say
                    "    jg " put la ln put nl
                    li-n @ li-floor @ > if li-n @ 1 - li-rec Loop.label@ else -1 end
                    li-close
                    rc? if 31 swap 0 rc-put else drop "    add r13, 8" say end
                    ea en put ":" say
                end
                ret
            end
            a n "word" s= if
                k 1 != if
                    r k op-kind-error
                end
                v @ 0 == if
                    r k op-kind-error
                end
                tok @ tok-len @
                let sa sn in
                    v str-text tok-len swap ! tok swap !
                    # (a call of the word of that name: a macro or a
                    # compile-time word is not expanded or run)
                    find-word dup 0 != if
                        dup Entry.kind@ is? [5 | 6] if
                            drop 0
                        end
                    end
                    dup 0 != if
                        call-entry
                    else
                        drop
                        add-ref
                        "    call " put tok @ tok-len @ put-name nl
                    end
                    tok sa ! tok-len sn !
                end
                ret
            end
            a n "word_ptr" s= if
                k 1 != v @ 0 == or if
                    r k op-kind-error
                end
                tok @ tok-len @
                let sa sn in
                    # (as &NAME: word-pointer reads the name after its &)
                    tok v 7 + ! tok-len v @ 1 + !
                    word-pointer
                    tok sa ! tok-len sn !
                end
                ret
            end
            a n "literal" s= if
                k 0 == if
                    v push-value ret
                end
                k 1 == if
                    v str-text push-bytes ret
                end
                r k op-kind-error
            end
            # (another op: kept, an error where the program emits the
            # definition)
            a n k v op-unsupported-ref
        end
    end
end

# The label of that name in the body being compiled.
[*, addr:ptr | n:int] -> [* | i:int]
word cg-label
    let a n in
        cg-labfloor @
        let i in
            while i cg-nlab @ < do
                cg-labs i CgLabel.[] CgLabel.name@ str-text a n s= if
                    i ret
                end
                1 i+!
            end
        end
        cg-labs cg-nlab @ CgLabel.[]
        dup a n ct-str CgLabel.name!
        -1 CgLabel.at!
        cg-nlab @
        cg-nlab cg-nlab @ 1 + !
    end
end

# The label is here.
[* | i:int] -> [*]
word cg-label-here
    cg-labs swap CgLabel.[] CgLabel.at.addr
    dup @ -1 != if
        "a label placed twice in compile-time code" fail-tok
    end
    cg-n @ !
end

# An operation going to label i (5 jump, 6 branch, 16 and 17 a
# for loop's).
[*, op:int | i:int] -> [*]
word cg-jump-to
    let op li in
        cg-lfix cg-nlfix @ CgJump.[]
        dup cg-n @ CgJump.op!
        li CgJump.label!
        cg-nlfix cg-nlfix @ 1 + !
        # (a branch's place, for the error of what it takes)
        op dup 6 == if loc-add 32 shl else 0 end cg-op
    end
end

# The operations going to labels pointed at them.
[* | code:CgCode] -> [*]
word cg-resolve
    let c:CgCode in
        cg-nlfix @ cg-lfixfloor @ - for
            cg-lfix cg-nlfix @ r@ - CgJump.[]
            let f:CgJump in
                f.label@ cg-labs swap CgLabel.[]
                let lb:CgLabel in
                    lb.at@ -1 == if
                        "a label compile-time code jumps to is not placed"
                        lb.name@ str-text file @ tok-line @ fail-at
                    end
                    f.op@ c.ops[] dup CgOp.arg@ 32 shr 32 shl lb.at@ bor CgOp.arg!
                end
            end
        end
    end
end

# An operation placed in the code being compiled.
[*, rec:StrRec, kind:int | payload:any] -> [*]
word cg-emit-op
    let r k v in
        pv-c? if r k v pv-ct-op-text str-text pv-cop-add end
        r str-text
        let a n in
            a n "label" s= a n "jump" s= or a n "branch_zero" s= or if
                k 1 != if
                    r k op-kind-error
                end
                v str-text cg-label
                let li in
                    a n "label" s= if
                        li cg-label-here ret
                    end
                    a n "jump" s= if 5 else 6 end li cg-jump-to
                end
                ret
            end
            a n "for_begin" s= a n "for_end" s= or if
                k v loop-labels
                let la ln ea en in
                    a n "for_begin" s= if
                        for-name-taken ct-li-push
                        16 ea en cg-label cg-jump-to
                        la ln cg-label cg-label-here
                        ret
                    end
                    cli-n @ cli-floor @ > if cli-n cli-n @ 1 - ! end
                    17 la ln cg-label cg-jump-to
                    ea en cg-label cg-label-here
                end
                ret
            end
            a n "word" s= if
                k 1 != if
                    r k op-kind-error
                end
                v @ 0 == if
                    r k op-kind-error
                end
                tok @ tok-len @
                let sa sn in
                    v str-text tok-len swap ! tok swap !
                    find-word dup 0 != if
                        ct-word-ref
                    else
                        drop
                        tok @ tok-len @ ct-builtin-id dup 0 == if
                            # (found when it runs)
                            drop 26 tok @ tok-len @ ct-str cg-op
                        else
                            ct-builtin-op
                        end
                    end
                    tok sa ! tok-len sn !
                end
                ret
            end
            a n "word_ptr" s= k 1 == and if
                # (found when it runs)
                ct-tb-n @
                let s0 in
                    '&' tb-byte v str-text tb-append
                    26 ct-tb s0 + ct-tb-n @ s0 - ct-str cg-op
                    ct-tb-n s0 !
                end
                ret
            end
            a n "literal" s= if
                k 0 == if
                    1 v cg-op ret
                end
                k 1 == if
                    1 v ct-const-op ret
                end
                r k op-kind-error
            end
            # (another op: kept, an error where the program emits the
            # definition)
            a n k v op-unsupported-ref
        end
    end
end

# An op compile-time code emits, logged.
[*, rec:StrRec, kind:int | payload:any] -> [*]
word lg-ct-op
    let r k v in
        r k v pv-ct-op-text pv-pend-set
        r str-text
        let a n in
            a n "branch_zero" s= if 4 v str-text lg-op ret end
            a n "jump" s= if 5 v str-text lg-op ret end
            a n "label" s= if 6 v str-text lg-op ret end
            a n "for_begin" s= a n "for_end" s= or if
                k v loop-labels
                let la ln ea en in
                    # (its end label in its text: the record holds one)
                    ct-tb-n @ a n tb-append " {'loop': '" tb-append la ln tb-append
                    "', 'end': '" tb-append ea en tb-append "'}" tb-append
                    tb-take pv-pend-set
                    a n "for_begin" s= if 7 else 8 end la ln lg-op
                end
                ret
            end
            a n "for_drop" s= if 15 lg-op0 ret end
            a n "err_ret" s= if 17 lg-op0 ret end
            a n "list_begin" s= if 13 lg-op0 ret end
            a n "list_end" s= if 14 lg-op0 ret end
            a n "ret" s= if 9 lg-op0 ret end
            a n "literal" s= if
                k 0 == if 1 v 0 lg-op ret end
                k 1 == if 2 lg-op0 ret end
                0 lg-op0 ret
            end
            a n "word" s= k 1 == and if 3 v str-text lg-op ret end
            a n "word_ptr" s= k 1 == and if 12 v str-text lg-op ret end
            0 lg-op0
        end
    end
end

[*, rec:StrRec, kind:int | payload:any] -> [*]
word emit-op
    ct-target @ if
        cg-emit-op ret
    end
    # (the op is built first)
    let r k v in
        r str-text
        let a n in
            a n "label" s= a n "jump" s= or a n "branch_zero" s= or k 1 != and if
                r k op-kind-error
            end
        end
        r k v lg-ct-op
        r k v
    end
    # (outside a definition: top-level code, an error once the input is read)
    cur-def @ 0 == if
        drop drop drop
        dsp @ dsp-len @ dsp-line @
        let a n l in
            tl-file @ 0 == if
                tl-tok a ! tl-len n ! tl-line l ! tl-file dsp-file @ ! tl-col a col-of ! tl-op 1 !
            end
        end
        ret
    end
    ctl-n @ 0 == if
        "ct-op-emit: outside a definition" fail-tok
    end
    asm-emit-op
end

# "'end' of a 'T' frame: close_ops[i]", the close op cl-i of the frame
# cl-map (to the text being built).
[*] -> [*]
word close-op-prefix
    "[parser-control-frame-invalid] 'end' of a '" tb-append cl-map @ frame-type tb-append
    "' frame: close_ops[" tb-append cl-i @ tb-dec "]" tb-append
end

# A close operation placed.
[*, kind:int | payload:any] -> [*]
word op-desc
    swap 8 != if
        0 0
    else
        dup "op" map-lookup drop
    end
    let d k v in
        k 1 != if
            ct-tb-n @
            let s in
                close-op-prefix " is not a usable op" tb-append
                s tb-take str-text fail-tok
            end
        end
        v d "data" map-lookup drop emit-op
    end
end

# (fails) an end closes a block that is not complete: the block is noted with the error.
[*, addr:ptr | n:int] -> [*]
word frame-close-fail ct-target @ not if ctl-n ctl-n @ 1 + ! end fail-tok end noreturn

# A frame's end: its close operations placed.
[* | map:CtMap] -> [*]
word frame-close
    let m in
        m frame-type
        let ta tn in
            ta tn "begin" s= if
                "[parser-control-mismatch] 'begin' loops close with 'again', not 'end'" fail-tok
            end
            ta tn "while_open" s= if
                "[parser-control-mismatch] 'while' loop has no 'do': write 'while <condition> do <body> end'" frame-close-fail
            end
            # (an if after it takes it off)
            ta tn "elif" s= if
                m frame-elif-error frame-close-fail
            end
        end
        m "close_ops" map-lookup drop
        let k l in
            k 7 == if
                ret
            end
            k 2 != if
                ct-tb-n @
                let s in
                    "[parser-control-frame-invalid] control frame field 'close_ops' must be a list or nil, got " tb-append
                    k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            0
            cl-map m !
            let i in
                while i l @ < do
                    cl-i i !
                    l i list-at val@ op-desc
                    1 i+!
                end
            end
            cl-map 0 !
        end
    end
end

# map, or 0: the innermost block of the body, when compile-time code opened it.
# The control stack's entries below compile-time code's view: those
# under ctl-base, and the definition's body when one is read (code run
# with none open, sees its stack from the bottom).
[*] -> [* | n:int]
word ctl-floor
    ctl-base @
    ctl-n @ over > if
        dup ctl swap Block.[] Block.kind@ 0 == over ctl-fr swap BlockFrame.[] BlockFrame.frame@ 0 == and if 1 + end
    end
end

[*] -> [* | map:CtMap|0]
word ctl-top-frame
    ctl-n @ ctl-base @ > if
        ctl-fr ctl-n @ 1 - BlockFrame.[] BlockFrame.frame@ ret
    end
    0
end

[*] -> [*]
word close-ctl-frame
    ctl-top-frame as CtMap
    # (its close ops checked with it open: an error is inside it)
    dup frame-check
    dup frame-scope? if 0 dfr-scope-close drop end
    ctl-n ctl-n @ 1 - !
    dup frame-close
    frame-ends
end

# (fails) a close op of the frame is not a map with a name.
[* | map:CtMap] -> [*]
word frame-check
    "close_ops" map-lookup drop
    let k l in
        k 2 == if
            0
            let i in
                while i l @ < do
                    l i list-at val@
                    let dk d in
                        dk 8 == and-if d "op" map-lookup drop drop 1 == end
                        not if
                            ct-tb-n @
                            let s in
                                cl-i i ! cl-map ctl-top-frame !
                                close-op-prefix " is not a usable op" tb-append
                                s tb-take str-text fail-tok
                            end
                        end
                    end
                    1 i+!
                end
            end
        end
        k 2 != k 7 != and if
            ct-tb-n @
            let s in
                "[parser-control-frame-invalid] control frame field 'close_ops' must be a list or nil, got " tb-append
                k kind-text tb-append
                s tb-take str-text fail-tok
            end
        end
    end
end

# The type of block i, by name.
[* | i:int] -> [*, addr:ptr | n:int]
word ctl-type-name
    let i in
        ctl-fr i BlockFrame.[] BlockFrame.w.addr WordFrame.def@ dup if BlockWord.type@ str-text ret end drop
        ctl-fr i BlockFrame.[] BlockFrame.type@
        match
            [5] => "match" [8] => "defer" [_] => "block"
        end
    end
end

# Block i, the compiler's own, as compile-time code sees it.
[* | i:int] -> [* | map:CtMap]
word builtin-frame
    map-make
    let i m in
        m "type" 1 i ctl-type-name ct-str map-sput
        m "line" 0 ctl-fr i BlockFrame.[] BlockFrame.line@ map-sput
        m "column" 0 ctl-fr i BlockFrame.[] BlockFrame.col@ map-sput
        m
    end
end

# ct-control-push.
[* | map:CtMap] -> [*]
word frame-push
    map-copy
    let m in
        # (a compiler's block compile-time code took off, back as it was)
        ct-target @ not popped-n @ 0 > and if
            m ctl-n @ builtin-frame frame-same? if
                ctl-n ctl-n @ 1 + ! popped-n popped-n @ 1 - !
                ret
            end
        end
        ct-target @ bw-popped @ 0 > and if
            cgf-n cgf-n @ 1 + !
            m bw-map frame-same? if -1 bw-popped+! ret end
            cgf-n cgf-n @ 1 - !
        end
        popped-n 0 ! 0 bw-popped!
        m "line" map-lookup drop drop
        m "column" map-lookup drop drop
        let lk ck in
            lk 0 != ck 0 != or if
                tok-at let l c in m "line" 0 l map-sput m "column" 0 c map-sput end
            end
        end
        ct-target @ if
            # ("scope" says nothing here: no defer is in compile-time code)
            m frame-scope? 2 == if
                "[parser-control-frame-invalid] a block with exits (as task-group) cannot be in code that runs in the compiler: a compile-time word, an eval, the REPL" fail-tok
            end
            cgf cgf-n @ CtFrame.[] m frame-locals let f:CtFrame l in
                m f.map! cg-mdepth @ f.matches! ctb-n @ f.blocks! f.w.addr 0 WordFrame.def!
                cg-wdepth @ f.lets!
                cg-nloc @ f.nloc! cg-slot @ f.slot! let-nst @ f.nst! 0 f.cells!
                l if
                    l frame-names f.cells!
                    f.nloc@ f.slot@ f.cells@ ct-let-enter
                end
            end
            cgf-n cgf-n @ 1 + !
            ret
        end
        m frame-opens
        # (outside a definition too: the frame stays open for what is read
        # next)
        m frame-type
        let ta tn in
            ctl ctl-n @ Block.[]
            ta tn "if" s= ta tn "else" s= or if 1 else 2 end Block.kind!
        end
        ctl-fr ctl-n @ BlockFrame.[]
        dup m BlockFrame.frame!
        dup BlockFrame.w.addr 0 WordFrame.def!
        dup 0 BlockFrame.type!
        dup BlockFrame.line.addr m "line" map-lookup drop swap drop !
        dup wdepth @ BlockFrame.withs!
        BlockFrame.col.addr m "column" map-lookup drop swap drop !
        ctl-n ctl-n @ 1 + !
        m frame-scope? dup if
            2 == if 2 dfr-force! end
            1 dfr-scope-open
        else
            drop
        end
    end
end

# The frame's field is a number other than 0.
[*, map:CtMap, addr:ptr | n:int] -> [* | bool]
word frame-flag? map-lookup drop swap 0 == swap 0 != and end

# The frame's "locals", 0 when it has none.
[* | map:CtMap] -> [* | list:any]
word frame-locals
    "locals" map-lookup drop
    let k v in
        k 7 == if 0 ret end
        k 2 != if
            ct-tb-n @
            let s in
                "[parser-control-frame-invalid] control frame field 'locals' must be a list of tokens or nil, got " tb-append
                k kind-text tb-append
                s tb-take str-text fail-tok
            end
        end
        v @ if v else 0 end
    end
end

# The frame's block is a scope defers run at the end of: 1, or 2 when the
# code opening it adds one ("exits"); else 0.
[* | map:CtMap] -> [* | kind:bool]
word frame-scope?
    dup "exits" frame-flag? if drop 2 ret end
    "scope" frame-flag?
end

# A frame with "locals" (names, as let's: their values taken from the
# stack to a runtime frame), "scope" or "exits": checked, the names made
# locals and the runtime frame entered.
[* | map:CtMap] -> [*]
word frame-opens
    dup frame-locals over frame-scope?
    let m l sc in
        l sc or 0 == if ret end
        cur-def @ 0 == dsc-n @ 0 == or if m frame-type "outside a definition" dfr-fail end
        sc 2 == if m frame-type dfr-place-check end
        l if
            "swap" call-add "!" call-add "@" call-add
            nlocals @
            l frame-names frame-enter
            let-kind-notes
        end
    end
end

# The tokens, NAME or NAME:KIND, made locals of the frame entered next;
# the cells they take.
[* | tokens:CtList] -> [* | cells:any]
word frame-names
    tok @ tok-len @ tok-line @ ct-target @ if cg-nloc else nlocals end @ 0
    let l t n tl first cells in
        l @ for
            l l @ r@ - list-at val@
            let k v:TokenValue in
                k 3 != if "[parser-control-frame-invalid] control frame field 'locals' must be a list of tokens or nil" fail-tok end
                # (at the token's own text, for an error)
                v.text@ str-text tok-len swap ! tok swap !
                v.len@ tok-len @ == if v.place@ tok-len @ tok @ tok-len @ s= if tok v.place@ ! end end
                tok-line v.line@ !
            end
            cells first ct-target @ if ct-let-name else let-name end cells+!
        end
        tok t ! tok-len n ! tok-line tl !
        cells
    end
end

# The runtime frame of a block compile-time code opened left, its locals
# gone.
[* | map:CtMap] -> [*]
word frame-ends
    frame-locals 0 == if ret end
    while nlocals @ floor @ > and-if nlocals @ 1 - locals entry Local.depth@ wdepth @ == end do
        nlocals nlocals @ 1 - !
    end
    frame-leave
end


# What is told when a block's keyword comes after an elif without its if (m the elif's).
[* | map:CtMap] -> [*, addr:ptr | n:int]
word frame-elif-error
    ct-tb-n @ let m s in
        "[parser-control-mismatch] 'elif' at " tb-append m frame-place tb-append " has no 'if' before this '" tb-append tok @ tok-len @ tb-append "': write 'elif <condition> if <body>'" tb-append
        s tb-take str-text
    end
end

# ct-control-take: the innermost block's frame popped when it is of that type; else the
# error the compiler's own keywords give, at the word being run.
[*] -> [* | map:CtMap]
word frame-take
    "ct-control-take" cpop-string-for str-text "ct-control-take" cpop-string-for str-text
    let wa wn ta tn in
        bw-top if bw-top-type ta tn s= if frame-pop ret end end
        ct-target @ if
            cgf-n @ cgf-floor @ > if cgf cgf-n @ 1 - CtFrame.[] CtFrame.map@ else 0 end
        elif ctl-n @ ctl-floor > if ctl-top-frame else 0 end
        let fm in
            fm and-if fm frame-type ta tn s= end if frame-pop ret end
            fm
        end
        dup if dup frame-type "elif" s= if frame-elif-error else drop 0 0 end else 0 end
        dup 0 == if 2drop ct-target @ if wa wn ctb-control-error-text else wa wn control-error-text end end
        dg-nostack 1 ! ovr-end
        dg-col tok-column ! dg-len tok @ tok-len @ cp-count ! dg-line tok-line @ !
        0 0 file @ tok-line @ fail-at
    end
end

[*] -> [*]
word frame-pop-refused
    "[parser-control-frame-invalid] ct-control-pop: a block with locals or a scope is closed by its 'end'" fail-tok
end

# ct-control-pop.
[*] -> [* | map:CtMap]
word frame-pop
    bw-top dup if WordFrame.def@ let d:BlockWord in d.binds@ d.leave@ 0 != or end end if frame-pop-refused end
    ct-target @ if
        cgf-n @ cgf-floor @ <= if
            "[parser-control-underflow] ct-control-pop: control stack underflow" fail-tok
        end
        # (a block word's: off, and back when it is pushed as it was)
        bw-top if bw-map cgf-n cgf-n @ 1 - ! 1 bw-popped+! ret end
        cgf cgf-n @ 1 - CtFrame.[] CtFrame.cells@ if
            frame-pop-refused
        end
        cgf-n cgf-n @ 1 - !
        cgf cgf-n @ CtFrame.[] CtFrame.map@ map-copy ret
    end
    ctl-n @ ctl-floor <= if
        "[parser-control-underflow] ct-control-pop: control stack underflow" fail-tok
    end
    ctl-top-frame
    dup 0 == if
        # (the compiler's own block, its frame off the stack, the block's own
        # end then the next block's; pushed back as it was, the block again,
        # see frame-push and block-body)
        drop ctl-n @ 1 - builtin-frame
        ctl-n ctl-n @ 1 - !
        popped-n popped-n @ 1 + !
        ret
    end
    dup frame-locals over frame-scope? or if
        frame-pop-refused
    end
    ctl-n ctl-n @ 1 - !
    map-copy
end

# The frames have one type, line and column.
[*, map:CtMap | map:CtMap] -> [* | bool]
word frame-same?
    let a b in
        a frame-type b frame-type s=
        a "line" map-lookup drop swap drop b "line" map-lookup drop swap drop == and
        a "column" map-lookup drop swap drop b "column" map-lookup drop swap drop == and
    end
end

# The innermost block of the code being compiled when it is the compiler's own
# (0: compile-time code opened it, or none is open).
[*] -> [* | block:CtBlock]
word ct-own-block
    ctb-n @ cgf-n @ cgf-floor @ > if cgf cgf-n @ 1 - CtFrame.[] CtFrame.blocks@ ctb-floor @ max else ctb-floor @ end
    > if ctb-top else 0 end
end

# It as builtin-frame has a program's.
[* | block:CtBlock] -> [* | map:CtMap]
word ct-block-frame
    map-make
    let b:CtBlock m in
        m "type" 1 "match" ct-str map-sput
        m "line" 0 b.line@ map-sput
        m "column" 0 b.col@ map-sput
        m
    end
end

# ct-control-peek.
[*] -> [*, kind:int | payload:any]
word frame-peek
    ct-target @ if
        ct-own-block dup if 8 swap ct-block-frame ret end drop
        cgf-n @ cgf-floor @ <= if
            7 0 ret
        end
        bw-top if 8 bw-map ret end
        8 cgf cgf-n @ 1 - CtFrame.[] CtFrame.map@ map-copy ret
    end
    ctl-n @ ctl-floor <= if
        7 0 ret
    end
    ctl-top-frame
    dup if
        8 swap map-copy ret
    end
    drop
    8 ctl-n @ 1 - builtin-frame
end

[*] -> [* | any]
word frame-depth
    ct-target @ if
        cgf-n @ cgf-floor @ - ctb-n @ ctb-floor @ - + ret
    end
    ctl-n @ ctl-floor - 0 max
end

# The first scope block i of the control stack or one in it is.
[* | i:int] -> [* | scope:any]
word dsc-over
    dsc-n @
    let i k in
        while k 0 > and-if k 1 - dsc-rec 8 + @ i > end do -1 k+! end
        k
    end
end

# A break or continue of a loop compile-time code opened
# in the program, when one is the innermost.
[* | isbreak:int] -> [* | bool]
word asm-frame-exit
    ctl-n @ ctl-base @ dfr-ctl @ max
    let isbreak i lo in
        begin
            -1 i+!
            i lo < if
                0 ret
            end
            ctl-fr i BlockFrame.[] BlockFrame.w.addr WordFrame.def@ dup if BlockWord.loop@ end if i isbreak bw-leave-asm 1 ret end
            ctl-fr i BlockFrame.[] BlockFrame.frame@
            let fm in
                fm if
                    fm frame-loop-kind
                    let fk in
                        fk if
                            i dsc-over isbreak if 4 else 5 end dfr-leave
                            wdepth @ ctl-fr i BlockFrame.[] BlockFrame.withs@ - lg-leaves
                            wdepth @ ctl-fr i BlockFrame.[] BlockFrame.withs@ - unwind
                            fm isbreak fk frame-target
                            let ta tn in
                                isbreak fk 1 == and if
                                    rc? if 13 0 0 rc-put else "    add r13, 8" say end
                                    li-rd li-rd @ 1 - !
                                end
                                isbreak fk 1 == and if 15 lg-op0 end
                                5 ta tn lg-op
                                rc-st? if ta tn cl-num dup li-jump 9 swap 0 rc-put
                                else ta tn li-hkey li-jump "    jmp " put ta tn put nl end
                            end
                            1 ret
                        end
                    end
                end
            end
        again
    end
end

# What a break or continue to the compile-time frame i leaves: the let blocks
# and the matches inside it.
[* | i:int] -> [*]
word cg-leave-blocks
    cgf swap CtFrame.[] let f:CtFrame in
        cg-wdepth @ f.lets@ - pv-cop-leaves
        cg-mdepth @ f.matches@ - for
            "match_leave" pv-cop-add
            21 ct-plain @ 48 shl rm-op
        end
    end
end

# The same in compile-time code being compiled.
[* | isbreak:int] -> [* | bool]
word cg-frame-exit
    cgf-n @
    let isbreak i in
        begin
            -1 i+!
            i cgf-floor @ < if
                0 ret
            end
            cgf i CtFrame.[] CtFrame.w.addr WordFrame.def@ dup if BlockWord.loop@ end if
                i cg-leave-blocks
                i isbreak bw-leave-ct
                1 ret
            end
            cgf i CtFrame.[] CtFrame.map@
            let fm in
                fm if fm frame-loop-kind else 0 end
                let fk in
                    fk if
                        i cg-leave-blocks
                        fm isbreak fk frame-target
                        let ta tn in
                            isbreak fk 1 == and if
                                15 ct-builtin-op
                            end
                            5 ta tn cg-label cg-jump-to
                        end
                        1 ret
                    end
                end
            end
        again
    end
end

# The built-ins

# A nonempty string popped (the errors: "WORD: WHAT must be a string, got
# KIND"; "WORD: WHAT must not be empty").
[*, word-addr:ptr, word-n:int, what-addr:ptr | what-n:int] -> [* | str:any]
word cpop-nonempty
    let wa wn ha hn in
        cpop
        let k v in
            k 1 != v 0 == or or-if v @ 0 == end if
                ct-tb-n @
                let s in
                    k 1 != if "[ct-argument-type] " else "[ct-argument-invalid] " end tb-append
                    wa wn tb-append ": " tb-append ha hn tb-append
                    k 1 != if
                        " must be a string, got " tb-append k kind-text tb-append
                    else
                        " must not be empty" tb-append
                    end
                    s tb-take str-text fail-tok
                end
            end
            v
        end
    end
end

# A control frame popped ("WORD: expects a control frame map, got KIND"
# otherwise).
[*, word-addr:ptr | word-n:int] -> [* | map:any]
word cpop-frame
    let wa wn in
        cpop
        let k v in
            k 8 != if
                ct-tb-n @
                let s in
                    "[ct-argument-type] " tb-append wa wn tb-append ": expects a control frame map, got " tb-append
                    k kind-text tb-append
                    s tb-take str-text fail-tok
                end
            end
            v
        end
    end
end

[*] -> [*]
word b-frame-new
    "[ct-argument-type] ct-control-frame-new: type must be a string" cpop-str-as map-make
    let r m in
        m "type" 1 r map-sput
        8 m cpush
    end
end

[*] -> [*]
word b-control-set
    cpop "[ct-argument-type] ct-control-set: key must be a string" cpop-str-as
    "ct-control-set" cpop-frame
    let vk vp key m in
        m 1 key vk vp map-put
        8 m cpush
    end
end

# ct-control-get [*, frame:any | key:any] -> [* | value:any]: nil without the key.
[*] -> [*]
word b-control-get
    "[ct-argument-type] ct-control-get: key must be a string" cpop-str-as
    "ct-control-get" cpop-frame
    let key m in
        m key str-text map-lookup drop cpush
    end
end

[*] -> [*]
word b-add-close-op
    cpop "ct-control-add-close-op" "op" cpop-nonempty "ct-control-add-close-op" cpop-frame
    let dk dp op m in
        map-make
        let d in
            d "op" 1 op map-sput
            d "data" dk dp map-sput
            m "close_ops" map-lookup drop let k l in
                k 2 == if
                    l 8 d list-push
                elif k 7 == if
                    m close-ops 8 d list-push
                else
                    ct-tb-n @
                    let s in
                        "[ct-argument-type] ct-control-add-close-op expects a frame whose close_ops is a list or nil, got " tb-append
                        k kind-text tb-append
                        s tb-take str-text fail-tok
                    end
                end
            end
        end
        8 m cpush
    end
end

[*] -> [*]
word b-label-new
    "[ct-argument-type] ct-label-new: prefix must be a string" cpop-str-as str-text label-new 1 swap cpush
end

[*] -> [*]
word b-op-emit
    cpop "ct-op-emit" "op" cpop-nonempty
    let dk dp r in
        r dk dp emit-op
    end
end

# ct-parser-collect-block [*] -> [*, tokens:any | found:any]
[*] -> [*]
word b-collect-block
    flush-direct
    list-make 0 -1
    let l depth elm in
        begin
            token
            tok-len @ 0 == if 2 l cpush 0 cpush-int ret end
            depth elm blk-step elm! dup depth! 0 < if break end
            l 3 tok-value list-push
        again
        2 l cpush 1 cpush-int
    end
end

# ct-scope-exit [*] -> [* | how:any]: the way out of its scope the defer's body
# is read for now, nil outside one.
[*] -> [*]
word b-scope-exit
    dfr-how @
    match
        [1] => "end" ct-str 1 swap cpush
        [2] => "ret" ct-str 1 swap cpush
        [3] => "fail" ct-str 1 swap cpush
        [4] => "break" ct-str 1 swap cpush
        [5] => "continue" ct-str 1 swap cpush
        [6] => "throw" ct-str 1 swap cpush
        [_] => 7 0 cpush
    end
end

# ct-scope-on-exit [* | tokens:any] -> [*]
[*] -> [*]
word b-scope-on-exit
    2 cpop-kind list-copy
    let l in
        l @ for
            l r@ 1 - list-at Value.kind@ 3 != if "[ct-argument-type] ct-scope-on-exit expects a list of tokens" fail-tok end
        end
        # (closed by the end read last, or one made)
        l 3 tok-value
        "end" tok= not if "end" ct-str over swap TokenValue.text! end
        list-push
        l dfr-on-exit
    end
end

var bo-names                    # the words ct-parser-register-block-opener named: a block (0: none
                                # yet) of a count, then (addr, len) pairs, 64 at most

# Where the name is in bo-names, or -1.
[*, addr:ptr | n:int] -> [* | index:int]
word bo-find
    let a n in
        bo-names @ dup 0 == if drop -1 ret end
        0
        let b:Names i in
            while i b.count@ < do
                i b.name[] dup Text.at@ swap Text.len@ a n s= if i ret end
                1 i+!
            end
            -1
        end
    end
end

global bo-mask     # a bit for the first byte and length of each word there

[*, addr:ptr | n:int] -> [* | bit:int]
word bo-bit 5 * swap u8@ + 63 band 1 swap shl end

# The token may be one the scans ahead for an end look at (ct-word-ahead?'s
# and dfr-scan's): it starts and is as long as one of their
# words (a bit for each length), or as one of
# ct-parser-register-block-opener's.
[*] -> [* | bool]
word scan-word?
    tok @ tok-len @ bo-bit bo-mask @ band if 1 ret end
    tok-len @ 12 > if 0 ret end
    tok @ u8@
        match
            ['e'] => 0x58
            ['i'] => 0x244
            ['w'] => 0x30
            ['f'] => 0x8
            ['c'] => 0x11e0
            ['l'] => 0x8
            ['d'] => 0x20
            ['m'] => 0x20
            ['a'] => 0x820
            ['b'] => 0x30
            ['v'] => 0x80
            ['s'] => 0x40
            ['p'] => 0x100
            ['t'] => 0x8
            ['o'] => 0x100
            [':'] => 0x10
            ['['] => 0x2
            [']'] => 0x2
            ['`'] => 0x2
            [_] => 0
        end
    tok-len @ shr 1 band
end

# The token is a word ct-parser-register-block-opener named: it opens a
# block that `end` closes, as the scans ahead for an `end` count it.
[*] -> [* | bool]
word block-opener?
    tok @ tok-len @ bo-bit bo-mask @ band 0 == if 0 ret end
    tok @ tok-len @ bo-find 0 >=
end

ifdef L2S_LIBRARY
[*] -> [* | n:int]
word bo-count bo-names @ dup if as Names Names.count@ end end

# The names there after the first n are no openers.
[* | n:int] -> [*]
word bo-cut
    let n in
        while bo-count n > do
            bo-names @ dup Names.count@ 1 - 2dup Names.count!
            Names.name[] Text.at@ hfree
        end
    end
end
endif

[*] -> [*]
word b-block-opener "ct-parser-register-block-opener" "name" cpop-nonempty str-text bo-add end

# The name one of those words (once).
[*, addr:ptr | n:int] -> [*]
word bo-add
    let a n in
        a n bo-find 0 >= if ret end
        a n bo-bit bo-mask @ bor bo-mask!
        bo-names @ 0 == if 1032 halloc dup 0 ! bo-names swap ! end
        # (as many as given: room for twice as many at 64, 128, ...)
        bo-names @ @ dup 64 >= over dup 1 - band 0 == and if
            2 * Text.size * Names.name.offset + bo-names @ swap hrealloc bo-names swap !
        else
            drop
        end
        n halloc dup a n memcpy 2drop
        bo-names @ dup Names.count@ Names.name[]
        dup rot Text.at! n Text.len!
        bo-names @ dup Names.count@ 1 + Names.count!
    end
end

# ct-control-register-override (1) or -unregister-override (0).
[* | set:int] -> [*]
word b-override
    dup if "[ct-argument-type] ct-control-register-override: name must be a string"
    else "[ct-argument-type] ct-control-unregister-override: name must be a string" end
    cpop-str-as str-text
    let doset a n in
        a n override-index 0 < if
            ct-tb-n @
            let s in
                "[ct-argument-invalid] " tb-append
                doset if "ct-control-register-override" else "ct-control-unregister-override" end tb-append
                ": only if, else, elif, for, while, do, let, defer, and arena-scope can be overridden, got '" tb-append a n tb-append
                "'" tb-append
                s tb-take str-text fail-tok
            end
        end
        a n find-name
        1 a n override-index shl
        let e bit in
            # (no word of the name: one is registered, with no handler)
            ovr-pend @ bit bor bit - ovr-pend swap !
            e 0 == if
                doset if ovr-pend ovr-pend @ bit bor ! end
                ret
            end
            e Entry.flags.addr ev-keep-cell
            doset if
                e Entry.flags.addr dup @ 32 bor !
                ovr-pend ovr-pend @ bit 16 shl bor !
            else
                e Entry.flags.addr dup @ dup 32 band - !
                ovr-pend ovr-pend @ bit 16 shl bor bit 16 shl - !
            end
        end
    end
end
