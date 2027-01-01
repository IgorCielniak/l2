# Compile-time code compiled: a body's ops.

# ---- Compiling a body
#
# The operations (ct-run runs them):
#
#   1 N    push the integer N        9 I     push the address of local I
#   2 V    push the value at V       10 I    push the macro's argument I
#   3 E    call the word E           11 N    a quotation of N parts, the N
#   4 B    run the built-in B                operations after it (12 a
#   5 I    go to operation I                 string, 13 an argument, 14
#   6 I    pop; if false, go to I            the code at I, its value)
#   7      return                    15      the end of a part's code
#   8 B*65536+N: pop N values into   16 I    for: pop the count; none, go
#          locals B ... B+N-1                to I
#                                    17 I    for's next turn: go to I
#                                    35 E    call the returns-twice word E
#                                    36 E    except.sl's __uncaught
#                                    29 E    run the macro E (in a
#                                            macro's body)

[*, op:int | arg:any] -> [*]
word cg-op
    cg-base @ cg-n @ CgOp.[] as Value rot rot val-put
    cg-n cg-n @ 1 + !
end

# Operation i goes to target (a branch_zero's place, above its 32 bits,
# kept).
[*, i:int | target:int] -> [*]
word cg-patch
    swap cg-base @ swap CgOp.[]
    dup CgOp.op@ 6 == if
        CgOp.arg.addr dup @ 0xffffffff bnot band rot bor !
    else
        swap CgOp.arg!
    end
end

# The tokens up to the one that ends them; which it was: 0 end, 1 else,
# 2 do, 3 again, 4 the input's end, 7 ;
[*] -> [* | any]
word ct-seq
    cg-mtop @
    cg-mtop 0 !
    ct-seq-in
end

# (a [ that starts a pattern ends a clause's body when mt:
# 8; => ends a guard: 9).
[* | mt:any] -> [* | ending:any]
word ct-seq-in
    cgf-n @
    let mt sf in
        begin
            token
            tok-len @ 0 == if
                4 ret
            end
            rewrite? if
                continue
            end
            control-override? if
                continue
            end
            block-word? if
                continue
            end
            "=>" tok= if
                9 ret
            end
            mt "[" tok= and if
                match-header? if
                    8 ret
                end
            end
            "end" tok= if
                # (a frame compile-time code opened here is closed first)
                cgf-n @ sf > if
                    bw-end? if continue end
                    cgf-n cgf-n @ 1 - !
                    cgf cgf-n @ CtFrame.[] let f:CtFrame in
                        f.map@ frame-close
                        f.cells@ if f.nloc@ f.slot@ f.nst@ ct-let-leave end
                    end
                    continue
                end
                0 ret
            end
            # (the ; that ends a macro's body; another, in a list or a word's
            # body, is a word)
            ";" tok= if
                ct-body-semi? if 7 ret end
            end
            cd-on @ if cd-point end
            ct-token
        again
    end
end

# The ; read is the one the body being compiled ends with: a macro's
# (its record's ending 7), where the macro's reading found its end.
[*] -> [* | bool]
word ct-body-semi?
    ct-cur-rec @ dup 0 == if ret end
    dup CtBody.ends@ 7 == swap CtBody.until@ tok @ tok-len @ + == and
end

# LINE:COLUMN of the block compile-time code opened.
[* | map:CtMap] -> [*, addr:ptr | n:int]
word frame-place
    ct-tb-n @ let m s in
        m "line" map-lookup drop nip tb-dec ":" tb-append m "column" map-lookup drop nip tb-dec
        s tb-take str-text
    end
end

# The ending the block wanted; another is an error, at the token.
[*, ending:int | wanted:int] -> [*]
word ct-expect
    let ending wanted in
        ending wanted == if
            ret
        end
        "unexpected token in compile-time code" fail-tok
    end
end

# The blocks compile-time code opens (CtBlock); those of the body compiled are
# above the floor.
var ctb-tab
var ctb-n
var ctb-floor

# A block opens at the token.
[*] -> [*]
word ctb-push
    ctb-tab @ 0 == if "ctb-tab" grow-table ctb-tab swap ! end
    ctb-tab @ ctb-n @ CtBlock.[]
    let b:CtBlock in
        tok-at b.col! b.line!
    end
    ctb-n ctb-n @ 1 + !
end

[*] -> [*]
word ctb-pop ctb-n ctb-n @ 1 - ! end

[*] -> [* | block:CtBlock]
word ctb-top ctb-tab @ ctb-n @ 1 - CtBlock.[] end

# The next error's block note: the innermost block open.
[*] -> [*]
word ctb-note
    bw-top dup if
        WordFrame.def@ BlockWord.type@ str-text bw-place ct-tb-n @ let a n l c s in
            "inside '" tb-append a n tb-append "' block opened at " tb-append l tb-dec ":" tb-append c tb-dec
            s tb-take str-text dg-fn swap ! dg-fa swap !
        end
        ret
    end
    drop
    ctb-n @
    let i in
        i ctb-floor @ > if
            ctb-tab @ i 1 - CtBlock.[]
            ct-tb-n @
            let b:CtBlock s in
                "inside '" tb-append
                "match' block opened at " tb-append b.line@ tb-dec ":" tb-append b.col@ tb-dec
                s tb-take str-text dg-fn swap ! dg-fa swap !
            end
        end
    end
end

[*, wanted-addr:ptr | wanted-n:int] -> [*, addr:ptr | n:int]
word ctb-control-error-text
    ct-tb-n @
    let wa wn s in
        # (one compile-time code opened: its type)
        cgf-n @ cgf-floor @ > and-if ctb-n @ cgf cgf-n @ 1 - CtFrame.[] CtFrame.blocks@ <= end if
            bw-top dup if
                WordFrame.def@ bw-place let d:BlockWord l c in
                    "inside '" tb-append d.type@ str-text tb-append "' block opened at " tb-append l tb-dec ":" tb-append c tb-dec
                    s tb-take str-text dg-fn swap ! dg-fa swap !
                    "[parser-control-mismatch] '" tb-append tok @ tok-len @ tb-append "' needs an open " tb-append
                    wa wn tb-append ", but the innermost open block is '" tb-append d.name@ str-text tb-append
                    "' (opened at " tb-append l tb-dec ":" tb-append c tb-dec ")" tb-append
                    s tb-take str-text ret
                end
            end
            drop
            cgf cgf-n @ 1 - CtFrame.[] CtFrame.map@ let m:CtMap in
                "inside '" tb-append m frame-type tb-append "' block opened at " tb-append m frame-place tb-append
                s tb-take str-text dg-fn swap ! dg-fa swap !
                "[parser-control-mismatch] '" tb-append tok @ tok-len @ tb-append "' needs an open " tb-append
                wa wn tb-append ", but the innermost open block is '" tb-append m frame-type tb-append
                "' (opened at " tb-append m frame-place tb-append ")" tb-append
                s tb-take str-text ret
            end
        end
        ctb-n @ ctb-floor @ <= if
            "[parser-control-underflow] '" tb-append tok @ tok-len @ tb-append "' without a matching " tb-append
            wa wn tb-append
            s tb-take str-text ret
        end
        ctb-note
        ctb-top
        let b:CtBlock in
            "[parser-control-mismatch] '" tb-append tok @ tok-len @ tb-append "' needs an open " tb-append
            wa wn tb-append ", but the innermost open block is 'match' (opened at " tb-append b.line@ tb-dec ":" tb-append b.col@ tb-dec ")" tb-append
            s tb-take str-text
        end
    end
end

# A for loop of compile-time code opened (its name, 0 0 for none).
[*, addr:ptr | n:int] -> [*]
word ct-li-push
    let a n in
        cli-n @ cli-cap @ >= if
            cli-cap cli-cap @ 2 * 16 max !
            cli-stk @ 0 == if cli-cap @ CtLoop.size * halloc else cli-stk @ cli-cap @ CtLoop.size * hrealloc end
            cli-stk swap !
        end
        cli-stk @ cli-n @ CtLoop.[]
        let r:CtLoop in a r.name! n r.name_len! cli-kept @ r.kept! cg-wdepth @ r.depth! end
        cli-kept 0 !
        cli-n cli-n @ 1 + !
    end
end

# The index of compile-time code's loop i pushed (op 32: the loops out
# from the innermost, twice, a named range's 1 more).
[* | i:int] -> [*]
word ct-li-read
    cli-stk @ over CtLoop.[] CtLoop.kept@
    let i kept in
        pv-c? if ct-tb-n @ "__loop_index_" tb-append cli-n @ 1 - i - tb-dec pv-cop-made end
        32 cli-n @ 1 - i - 2 * kept bor cg-op
    end
end

# The with depth of the body's local named as the token (-1: none).
[*] -> [* | depth:int]
word ct-local-depth
    cg-nloc @
    begin
        1 -
        dup cg-locfloor @ < if drop -1 ret end
        dup cg-locs swap CtLocal.[]
        dup CtLocal.name@ swap CtLocal.name_len@ tok @ tok-len @ s= if cg-locs swap CtLocal.[] CtLocal.place@ 65536 / ret end
    again
end

# The loop of compile-time code the token names (-1: none).
[*] -> [* | i:int]
word ct-li-seen
    cli-n @
    let i in
        begin
            i cli-floor @ <= if -1 ret end
            -1 i+!
            cli-stk @ i CtLoop.[]
            let r:CtLoop in
                r.name_len@ tok-len @ == and-if r.name@ r.name_len@ tok @ tok-len @ s= end if
                    ct-local-depth r.depth@ > if -1 ret end
                    i ret
                end
            end
        again
    end
end

# The token names a loop of the body (not a local of that name inside
# it): its index pushed.
[*] -> [* | bool]
word ct-li-name
    ct-li-seen dup 0 < if drop 0 ret end
    ct-li-read 1
end

# `K loop-index` in compile-time code (see compile-loop-index).
[*] -> [*]
word ct-loop-index
    cli-lit-tc @ 1 + tok-count @ == cli-lit-at @ cg-n @ == and
    and-if cg-base @ cg-n @ 1 - CgOp.[] CgOp.op@ 1 == end not if
        "[parser-loop-index-invalid] 'loop-index' takes the loop's number, a literal right before it: K loop-index (0 the innermost for loop)" fail-tok
    end
    cg-base @ cg-n @ 1 - CgOp.[] CgOp.arg@
    cg-n cg-n @ 1 - ! lg-untake-lit
    cli-n @ cli-floor @ - 0 max li-k-check
    cli-n @ 1 - swap - ct-li-read
end

# (fails) K loop-index with open loops around it: K one of them.
[*, k:int | open:int] -> [* | k:int]
word li-k-check
    let k open in
        open 0 == if
            ct-tb-n @
            let s in
                "[parser-loop-control-outside-loop] 'loop-index' outside a loop at " tb-append
                tb-tok-at
                s tb-take str-text fail-tok
            end
        end
        k 0 < k open >= or if
            ct-tb-n @
            let s in
                "[parser-loop-index-invalid] '" tb-append k tb-dec " loop-index' reaches past the " tb-append
                open tb-dec open 1 == if " for loop" else " for loops" end tb-append
                " around it (0 is the innermost)" tb-append
                s tb-take str-text fail-tok
            end
        end
        k
    end
end

# Op 32: the index of the running for loop arg/2 out from the innermost
# (its count less its counter; arg odd, a named range's: the >r cell
# under its counter less it).
[* | arg:int] -> [*]
word ct-loop-index-at
    dup 1 shr swap 1 band ct-rp @ 16 -
    let k kept p in
        begin
            p ct-rstack < if
                "[ct-loop-index-unavailable] 'loop-index' used outside of a for loop" fail-tok
            end
            p for-count @ if
                k 0 == if
                    kept if p 8 - @ p 8 + @ - else p for-count @ 1 - p 8 + @ - end
                    cpush-int ret
                end
                -1 k+!
            end
            -16 p+!
        again
    end
end

# Op 33: ?ret's and ?fail's test (`dup 0 <`): 1 pushed when the integer
# on top is negative.
[*] -> [*]
word ct-neg-top
    cpop
    let k v in
        k 0 != if
            ct-tb-n @
            let s in
                "[ct-argument-type] '?ret' and '?fail' take an integer, got " tb-append k kind-text tb-append
                s tb-take str-text fail-tok
            end
        end
        k v cpush
        v 0 < cpush-int
    end
end

# A return in compile-time code: the word's loops' counters dropped (op
# 34, a for_drop each cell in the ops' text), its let frames left.
[*] -> [*]
word ct-ret
    0
    cli-n @ cli-floor @ - 0 max for
        cli-stk @ cli-n @ r@ - CtLoop.[] CtLoop.kept@ 1 + +
    end
    dup if
        dup for "for_drop" pv-cop-add end
        34 swap cg-op
    else drop end
    cg-wdepth @ pv-cop-leaves "ret" pv-cop-add 7 0 cg-op
end

# ?ret's and ?fail's test in the body's ops, as qx-test logs it.
[*] -> [* | label:int]
word ct-qx-ops
    "dup" pv-cop-add "0" pv-cop-add "<" pv-cop-add
    pv-c? if pv-clab else -1 end
    dup "branch_zero" rot 1 swap pv-cop-lab
end

# `?ret` in compile-time code: a return (ct-ret) when the value on top is
# negative.
[*] -> [*]
word ct-qret
    33 0 cg-op
    cg-n @ ct-qx-ops
    let jz no in
        6 loc-add 32 shl cg-op
        ct-ret
        jz cg-n @ cg-patch
        "label" 1 no pv-cop-lab
    end
end

# `?fail "msg"` in compile-time code (see compile-qfail).
[*] -> [*]
word ct-qfail
    token
    tok-len @ 0 > and-if tok @ u8@ '"' == end not if
        "[parser-early-return-invalid] '?fail' takes its message, a string literal after it: ?fail \"message\"" fail-tok
    end
    "err_new" find-name "throw" find-name
    let en th in
        en 0 == th 0 == or if
            "[parser-early-return-invalid] '?fail' throws with except.sl's err_new and throw: import stdlib/except.sl" fail-tok
        end
        33 0 cg-op
        cg-n @ ct-qx-ops
        let jz no in
            6 loc-add 32 shl cg-op
            1 lit-place 1 decode-string ct-str 0 lit-place ct-const-op
            en ct-word-ref th ct-word-ref
            jz cg-n @ cg-patch
            "label" 1 no pv-cop-lab
        end
    end
end

# The number of a built-in.
[* | id:int] -> [*]
word ct-builtin-op
    dup tok @ tok-len @ ct-builtin-id == if
        loc-add 16 shl bor
    end
    4 swap cg-op
end

# The place of a byte of the token's text, kept (ct-locs).
[* | addr:ptr] -> [* | index:int]
word loc-at
    tok @ tok-line @
    let a p ln in
        while p a < do
            p u8@ '\n' == if 1 ln+! end
            1 p+!
        end
        ct-nlocs @ 0 == if
            ct-nlocs 1 !
        end
        ct-locs ct-nlocs @ CtPlace.[]
        let l:CtPlace in
            file @ l.file! ln l.line! a col-of l.col!
            a l.tok! 1 l.tok_len!
        end
        ct-nlocs @
        ct-nlocs ct-nlocs @ 1 + !
    end
end

# addr', or 0: the `$(` whose `)` is at addr.
[* | addr:ptr] -> [* | addr:ptr]
word splice-open
    1 - 0 256
    let q d k in
        while k 0 > do
            q u8@ ')' == if 1 d+! end
            q u8@ '(' == if
                d 0 == if q 1 - u8@ '$' == if q 1 - ret end 0 ret end
                -1 d+!
            end
            -1 q+! -1 k+!
        end
        0
    end
end

# A `$( ... )` that did not leave one value (left: the values
# it left), at its `)`.
[*, left:int | loc:int] -> [*]
word splice-error
    ct-locs swap CtPlace.[]
    let left l:CtPlace in
        ct-tb-n @
        let s in
            "[syntax-splice-invalid] `$( " tb-append 0xe2 tb-byte 0x80 tb-byte 0xa6 tb-byte
            " )` must leave one value: it may consume at most one " tb-append
            "value and must push one (net change 0 or +1), got " tb-append
            left 0 >= if '+' tb-byte end
            left tb-dec
            dg-col l.col@ ! dg-len 1 ! dg-line l.line@ !
            s tb-take str-text 0 0 l.file@ l.line@ fail-at
        end
    end
end

# The token's place, kept (ct-locs).
[*] -> [* | index:int]
word loc-add
    ct-nlocs @ 0 == if
        ct-nlocs 1 !
    end
    ct-locs ct-nlocs @ CtPlace.[]
    let l:CtPlace in
        file @ l.file! tok-line @ l.line! tok-column l.col!
        tok @ l.tok! tok-len @ l.tok_len!
    end
    ct-nlocs @
    ct-nlocs ct-nlocs @ 1 + !
end

[*] -> [*]
word ct-break
    1 cg-frame-exit not if "break outside a loop" fail-tok end
end

[*] -> [*]
word ct-continue
    0 cg-frame-exit not if "continue outside a loop" fail-tok end
end

# The flags of compile-time code's locals (a cell each, by local, in
# cg-locs's slot past its entries): 1 a let block's value, 2 a str's two
# cells; the kind its name gives and one, from bit 8 on.
[*] -> [* | addr:ptr]
inline word cg-lflags cg-locs 0x2000000 + end

global ct-floc      # the local ct-find-local found last

# The token, a let block's name in compile-time code (see let-name),
# made its local(s) from that cell on.
[*, cell:int | first:int] -> [* | cells:int]
word ct-let-name
    tok @ tok-len @ let-colon dup 0 >= if 1 + kd-token-brackets else drop end
    tok @ tok-len @ 2dup let-colon
    let k first a n c in
        c 0 >= if c else n end
        let bn in
            c 0 >= and-if c n 1 - == end if
                1 lit-place "[parser-let-invalid] a 'let' name's kind is missing after its ':' (write NAME:KIND)" fail-tok
            end
            tok-len bn !
            '_' name? not local-reserved? or bn 0 == or
            tok-len n !
            if
                1 lit-place "[parser-let-invalid] invalid variable name in 'let'" fail-tok
            end
            cg-nloc @ first - for
                cg-locs cg-nloc @ r@ - CtLocal.[]
                dup CtLocal.name@ swap CtLocal.name_len@ a bn s= if
                    1 lit-place "[parser-let-invalid] duplicate variable name in 'let'" fail-tok
                end
            end
            c 0 >= and-if a c + 1 + n c - 1 - kd-local 2 == end
            let str in
                a bn k str if 2 else 1 end
                c 0 >= if kd-last @ 1 + 8 shl bor kd-last @ lf-kind end
                ct-let-add
                str if
                    a bn ".ptr" k ct-let-part
                    a bn ".len" k 1 + ct-let-part
                    2
                else
                    1
                end
            end
        end
    end
end

# A local of the let block being read in compile-time code.
[*, addr:ptr, n:int, cell:int | flags:int] -> [*]
word ct-let-add
    let a n k f in
        cg-locs cg-nloc @ CtLocal.[]
        let e:CtLocal in
            a e.name! n e.name_len! cg-slot @ k + e.slot!
            cg-wdepth @ 1 + 65536 * k + e.place!
        end
        cg-nloc @ 8 * cg-lflags + f !
        cg-nloc cg-nloc @ 1 + !
    end
end

# A str local's part (NAME.ptr or NAME.len) in compile-time code.
[*, addr:ptr, n:int, suffix-addr:ptr, suffix-n:int | cell:int] -> [*]
word ct-let-part
    let a n sa sn k in
        # (compile-time memory: a failed eval gives it back)
        n sn + ct-alloc
        let p in
            p a n memmove p n + sa sn memmove
            p n sn + k 1 ct-let-add
        end
    end
end

# A frame's cell (ct-find-local's slot) read or set in compile-time code.
[*, slot:int | store:int] -> [*]
word ct-let-cell
    let sl st in
        pv-c? if
            ct-tb-n @ "__wl_" tb-append sl 16 shr 0xffff band tb-dec '_' tb-byte
            sl 32 shr 0xffff band tb-dec pv-cop-made
        end
        9 sl cg-op
        st if "swap" ct-let-call "!" ct-let-call else "@" ct-let-call end
    end
end

# The core word of that name (@, ! or swap) called in compile-time code.
[*, addr:ptr | n:int] -> [*]
word ct-let-call
    find-name
    dup 0 == if drop "[parser-let-invalid] 'let' needs the stdlib's @, !, + and swap" fail-tok end
    pv-c? if dup Entry.name@ over Entry.name_len@ pv-cop-add end
    ct-word-ref
end

# The let local found last (ct-floc) read or set (a str's two cells:
# the pointer then the length; set from the top, the length first).
[*, slot:int | store:int] -> [*]
word ct-let-access
    let sl st in
        ct-floc @ 8 * cg-lflags + @ 2 band if
            sl 0x100000001 +
            let s2 in
                st if
                    45 1 cg-op
                    s2 1 ct-let-cell sl 1 ct-let-cell
                else
                    sl 0 ct-let-cell s2 0 ct-let-cell
                end
            end
        else
            sl st ct-let-cell
        end
    end
end

# The token is NAME! of a let local of the body: set (1), else nothing
# done (0).
[*] -> [* | bool]
word ct-let-store?
    tok-len @ 1 > and-if tok @ tok-len @ + 1 - u8@ '!' == end not if 0 ret end
    tok-len @
    let n in
        tok-len n 1 - ! ct-find-local tok-len n !
        dup -1 == if drop 0 ret end
        1 let-store-notes 1 ct-let-access 1
    end
end

# The token is NAME+! or NAME-! of a let local of the body: done (1), else
# nothing done (0).
[*] -> [* | bool]
word ct-let-add?
    local-add? not if 0 ret end
    tok-len @
    let n in
        tok-len n 2 - ! ct-find-local tok-len n !
        let sl in
            sl -1 == if 0 ret end
            ct-floc @ 8 * cg-lflags + @ 3 band
            2 band if let-add-refused end
            2 let-store-notes
            sl 0 ct-let-access ct-let-under ct-let-plus sl 1 ct-let-access
        end
        1
    end
end

# As let-under and let-plus, in compile-time code.
[*] -> [*]
word ct-let-under local-add-op drop u8@ '-' == if "swap" ct-let-call end end

[*] -> [*]
word ct-let-plus
    ft-setn @ ft-ev @ 1 > or if pv-c? pv-lg @ 0 != and lg-mute @ 0 == and local-add-op ft-pick-of else 0 end
    let e:Entry in
        e if e.name@ e.name_len@ pv-cop-add e ct-word-ref else local-add-op ct-let-call end
    end
end

# The frame of a let block's cells entered (its locals from that one on, its
# cells after that slot).
[*, first:int, slot:int | cells:int] -> [*]
word ct-let-enter
    let onl os cells in
        pv-c? if
            ct-tb-n @ "__with_enter_" tb-append cells tb-dec pv-cop-made
            cells for
                ct-tb-n @ "__wl_0_" tb-append r@ 1 - tb-dec pv-cop-made
                "swap" pv-cop-add "!" pv-cop-add
            end
            pv-lg @ if onl ct-let-notes end
        end
        # (a str's cells from the top: one string value there is made the two, see ct-spread)
        0 let strs in
            onl while dup cg-nloc @ < do
                dup 8 * cg-lflags + @ 2 band if
                    cells 2 - over cg-locs swap CtLocal.[] CtLocal.slot@ os - - let k in k 0 >= k 62 < and if strs 1 k shl bor strs! end end
                end
                1 +
            end drop
            strs if 45 strs cg-op end
        end
        8 os 65536 * cells + cg-op
        cg-wdepth cg-wdepth @ 1 + !
        cg-slot os cells + !
        cg-slot @ cg-slots @ > if
            cg-slots cg-slot @ !
        end
    end
end

# It left: the locals, the cells and the stores' notes as they were.
[*, first:int, slot:int | stores:int] -> [*]
word ct-let-leave
    "__with_leave" pv-cop-add
    27 0 cg-op
    cg-wdepth cg-wdepth @ 1 - !
    let-nst! cg-slot swap ! cg-nloc swap !
end

# The kinds of a let block's names (from that local on) noted beside the
# body's ops.
[* | first:int] -> [*]
word ct-let-notes
    let first in
        cg-nloc @ first - for i in
            first i + dup 8 * cg-lflags + @ 8 shr swap cg-locs swap CtLocal.[] CtLocal.place@ 0xffff band
            let k cell in k if 1 k 1 - cell 0 0 kd-note end end
        end
    end
end

# The token as a local of the body (-1: none); its frame (the let blocks out,
# 16 bits on, and its cell, 32 on) with it.
[*] -> [* | slot:int]
word ct-find-local
    cg-nloc @
    begin
        1 -
        dup cg-locfloor @ < if
            drop -1 ret
        end
        dup cg-locs swap CtLocal.[]
        dup CtLocal.name@ swap CtLocal.name_len@ tok @ tok-len @ s= if
            dup ct-floc!
            cg-locs swap CtLocal.[]
            dup CtLocal.slot@ swap CtLocal.place@
            dup 65536 / cg-wdepth @ swap - 0 max 0xffff band 16 shl
            swap 0xffff band 32 shl bor bor
            ret
        end
    again
end

# As rt-local-kind, in compile-time code.
[*] -> [* | kind:int]
word ct-local-kind
    cli-n @ cli-floor @ > if ct-li-seen 0 >= if 4 ret end end
    ct-find-local -1 == if 0 ret end
    ct-floc @ 8 * cg-lflags + @ 3 band 1 +
end

# As local-address, in compile-time code.
[*] -> [* | bool]
word ct-local-address
    tok @ tok-len @ let a n in
        tok a 1 + ! tok-len n 1 - !
        ct-local-kind ct-find-local let k slot in
            tok a ! tok-len n !
            k 3 >= if k address-of-refused end
            k if slot ct-local-push end
            k 0 !=
        end
    end
end

# The address of a frame's cell (ct-find-local's slot) in compile-time code.
[* | slot:int] -> [*]
word ct-local-push
    pv-c? if
        ct-tb-n @ "__wl_" tb-append over 16 shr 0xffff band tb-dec '_' tb-byte
        over 32 shr 0xffff band tb-dec pv-cop-made
    end
    9 swap cg-op
end

# The macro parameter of that name (-1: none).
[*, addr:ptr | n:int] -> [* | i:int]
word ct-find-param
    let a n in
        cg-params @ 0 == if
            -1 ret
        end
        cg-params @ @ for
            cg-params @ @ r@ -
            let i in
                cg-params @ i Names.name[] dup Text.at@ swap Text.len@ a n s= if
                    i ret
                end
            end
        end
        -1
    end
end

# An operation pushing a constant value.
[*, value-kind:int | payload:any] -> [*]
word ct-const-op
    16 ct-alloc
    let k v a in
        a k v val-put
        2 a cg-op
    end
end

# A literal's error at the literal, as the parser's (on 1), or the place
# no more set (0).
[* | on:int] -> [*]
word lit-place
    if dg-col tok-column ! dg-len tok-len @ ! dg-line tok-line @ ! else dg-col 0 ! end
end

[*] -> [*]
word ct-token
    tok @ u8@ '"' == and-if '"' closed? end if
        pv-c? if tok @ tok-len @ pv-string-text str-text pv-cop-add end
        fv-lit tok @ ! fv-litn tok-len @ ! fv-litc tok-count @ !
        1 lit-place 1 decode-string ct-str 0 lit-place ct-const-op ret
    end
    tok @ u8@ '\'' == and-if '\'' closed? end if
        pv-c? if ct-tb-n @ char-value tb-dec pv-cop-made end
        1 char-value cg-op ret
    end
    tok @ u8@ '`' == and-if bq-tok? end if
        ct-quote "syntax" pv-cop-add ret
    end
    cli-n @ cli-floor @ > if ct-li-name if ret end end
    ct-find-local dup -1 != if
        0 ct-let-access ret
    end
    drop
    ct-let-store? if ret end
    ct-let-add? if ret end
    let-nst @ if ct-let-field if ret end end
    tok @ u8@ '&' == tok-len @ 1 > and if ct-local-address if ret end end
    tok @ u8@ '$' == tok-len @ 1 > and cg-mdepth @ 0 > and if
        pv-cop-binding
        24 tok @ 1 + tok-len @ 1 - bind-ref cg-op ret
    end
    tok @ u8@ '$' == tok-len @ 1 > and if
        tok @ 1 + tok-len @ 1 - ct-find-param dup -1 != if
            pv-cop-binding
            10 swap cg-op ret
        end
        drop
    end
    "break" tok= if ct-break ret end
    "continue" tok= if ct-continue ret end
    "ret" tok= if ct-ret ret end
    tok @ u8@ is? ['?' | 'l' | '_'] if
        "?ret" tok= if ct-qret ret end
        "?fail" tok= if ct-qfail ret end
        "loop-index" tok= if ct-loop-index ret end
        "__for_kept" tok= if cli-kept 1 ! ret end
    end
    # (exit returns from the word in compile-time code)
    "exit" tok= if "exit" pv-cop-add 7 0 cg-op ret end
    # (1, run as the word CT: its ct.execute events)
    "CT" tok= if "CT" pv-cop-add 28 0 cg-op ret end
    clause-word? if ct-match ret end
    1 lit-place parse-number 0 lit-place if
        pv-c? if ct-tb-n @ over tb-dec pv-cop-made end
        1 swap cg-op
        cli-lit-at cg-n @ ! cli-lit-tc tok-count @ !
        ret
    end
    drop
    1 lit-place parse-float 0 lit-place if
        pv-c? if tok @ tok-len @ pv-float-text str-text pv-cop-add end
        1 swap cg-op ret
    end
    drop
    # (a label ends it as a list does)
    "[" tok= pv-c? and if pv-clab drop end
    # (a list literal: compile-time code's list)
    "[" tok= if "[" pv-cop-add 30 0 cg-op ret end
    "]" tok= if "]" pv-cop-add 31 loc-add cg-op ret end
    # (a compile-only word's ops are logged as it is read)
    ft-setn @ ft-ev @ 1 > or if
        pv-c? pv-lg @ 0 != and lg-mute @ 0 == and ft-pick
        dup if dup dup Entry.name@ swap Entry.name_len@ pv-cop-add ct-word-ref ret end drop
    end
    find-word dup 0 != if
        dup pv-cop-ref
        ct-word-ref ret
    end
    drop
    "as" tok= if kd-as pv-c? pv-lg @ 0 != and if 2 swap 0 tok @ 0 kd-note else drop end ret end
    tok @ tok-len @ ct-builtin-id 271 != if tok @ tok-len @ pv-cop-add end
    # (an operator's built-in stands for the program's definition of it:
    # without one there is none) (immediate: run as the parser reads the
    # definition, not part of the body after)
    tok @ tok-len @ ct-builtin-id 271 == if
        ct-cur-rec @ ct-reading @ == if predeclare-now end
        ret
    end
    tok @ tok-len @ ct-builtin-id dup 0 != tok @ tok-len @ bare-operator? not and
    over stdlib-only? not and if
        ct-builtin-op ret
    end
    drop
    tok @ tok-len @ sw-ask
    hab-read-ct
    # (found when it runs)
    26 tok @ tok-len @ ct-str cg-op
end

# A word the body names, its op (a const's, a macro's and an
# immediate word's are what they give, if anything).
[* | entry:Entry] -> [*]
word pv-cop-ref
    let e:Entry in
        pv-c? if
            e.kind@
            let k in
                k is? [1 | 5] if ret end
                k 6 == if e.flags@ 3 band if ret end end
                tok @ tok-len @ pv-cop-add
                pv-lg @ ft-ev @ 2 != and if e ft-called end
            end
        end
    end
end

# A built-in (ct-builtin-id) that is known as the stdlib's word, not as a
# compile-time built-in: and, or, band, bor, shl, shr, neg, abs, min, max, @
# and !.  Without a definition of it there is no such word.
[* | id:int] -> [* | bool]
word stdlib-only?
    dup is? [31 | 32] swap is? [34..43] or
end

# An operator or return-stack word.
[*, addr:ptr | n:int] -> [* | bool]
word bare-operator?
    let a n in
        a n "+" s= a n "-" s= or a n "*" s= or a n "/" s= or a n "%" s= or
        a n "==" s= or a n "!=" s= or a n "<" s= or a n "<=" s= or a n ">" s= or
        a n ">=" s= or a n "not" s= or a n "pick" s= or a n ">r" s= or a n "r>" s= or
        a n "r@" s= or a n "rdrop" s= or a n "rpick" s= or a n "rswap" s= or
    end
end

# A built-in for compile-time code alone (no operator, no word of the
# stdlib's): without a definition of the name, runtime code's call of it is a
# compile-only word's.
[*, addr:ptr | n:int] -> [* | bool]
word ct-only-builtin?
    let a n in
        a n bare-operator? if 0 ret end
        a n ct-builtin-id dup 0 == if ret end
        stdlib-only?
        not
    end
end

# A runtime word's use of the built-in is a call, which the emission fails at
# only when the optimizer leaves it (and the program has no definition of the
# name by then): a word of the stdlib's (no word at all without it), or one
# the peephole's rules name.
[*, addr:ptr | n:int] -> [* | bool]
word builtin-call?
    let a n in
        a n ct-builtin-id stdlib-only? if 1 ret end
        a n rc-name-id 0 !=
    end
end

ifdef L2S_FULL_EVAL
# A word of l2s's that l2s.NAME reaches (fe-table's, after its count).
struct OwnWord
    field name ptr
    field name_len int
    field code ptr
end

# l2s's l2_word_table.
struct OwnWords
    field count int
    field items OwnWord 1   # count of them
end

# The entry made for an l2s.NAME used (fe-list).
struct OwnEntry
    field entry Entry
    field next OwnEntry*
end

global fe-list

# l2s's l2_word_table.
[*] -> [* | table:OwnWords:rax]
:asm fe-table { lea rax, [rel l2_word_table] } ;

# The code of l2s's word of that name (0: none).
[*, addr:ptr | n:int] -> [* | code:any]
word fe-find
    fe-table dup OwnWords.count@ swap OwnWords.items.addr 0
    let a n k w:OwnWord i in
        while i k < do
            w i OwnWord.[]
            let r:OwnWord in
                r.name_len@ n == if
                    r.name@ n a n s= if r.code@ ret end
                end
            end
            1 i+!
        end
        0
    end
end

# l2s.NAME, a name compile-time code runs that is not defined: an :asm
# word (kept for the name, outside the dictionary) whose body calls l2s's
# word NAME, its stacks the native call's; 0 when the name is not one.
[*, addr:ptr | n:int] -> [* | entry:any]
word fe-bound
    let a n in
        n 4 <= if 0 ret end
        a 4 "l2s." s= not if 0 ret end
        fe-list @ as OwnEntry
        let p:OwnEntry in
            while p 0 != do
                p.entry.name@ p.entry.name_len@ a n s= if p ret end
                p.next@ p!
            end
        end
        a 4 + n 4 - fe-find
        let code in
            code 0 == if 0 ret end
            OwnEntry.size halloc n halloc
            let e:OwnEntry na in
                e OwnEntry.size 0 fill-bytes
                a na n copy-bytes
                na e.entry.name! n e.entry.name_len!
                -1 e.entry.label!
                ct-tb-n @
                let s in
                    "mov rax, " tb-append code tb-dec "\ncall rax\n" tb-append
                    s tb-take e.entry.asmtext!
                end
                fe-list @ e.next!
                fe-list e !
                e
            end
        end
    end
end

# l2s-eval [*, a:any | n:int] -> [*]: the text (a string, or an address and a
# length) compiled into the program as if it were there: at the top level
# at once (its definitions there for the code after the call, its
# compile-time directives run), in a definition after the definition (the
# form being read when the call ran, as an emitted word's text).  Its
# errors are the compile's, at its lines in <l2s-eval>.
[*] -> [*]
word fe-eval
    cpop
    let k v in
        k 1 == if v str-text else cpop-int v end
    end
    let a n in
        cur-def @ 0 == if
            a n "<l2s-eval>" compile-text ret
        end
        a ct-pend ct-pend-n @ + n copy-bytes
        ct-pend ct-pend-n @ + n + '\n' u8!
        ct-pend-n ct-pend-n @ n + 1 + !
    end
end
endif

# A word compile-time code names, found as it runs.
[* | name:any] -> [*]
word ct-late
    dup str-text dup 1 > and-if over u8@ '&' == end if
        rot drop swap 1 + swap 1 - ct-word-ptr ret
    end
    drop drop
    dup str-text find-name
    let nm e in
        nm str-text ct-builtin-id
        let b in
            e 0 != if
                b if
                    b e prefer-def? not if
                        b ct-builtin ret
                    end
                end
                e Entry.kind@ 1 == if
                    tok @ tok-len @
                    let ot otl in
                        tok e Entry.body@ ! tok-len e Entry.body_n@ !
                        parse-number
                        tok ot ! tok-len otl !
                        if
                            cpush-int ret
                        end
                        drop
                    end
                end
                e Entry.ct@ 0 != e Entry.kind@ 5 != and e Entry.asmtext@ 0 != or e Entry.kind@ 7 == or if
                    e ct-call ret
                end
            end
            b 0 != nm str-text bare-operator? not and b stdlib-only? not and if
                b ct-builtin ret
            end
        end
ifdef L2S_FULL_EVAL
        nm str-text "l2s-eval" s= if fe-eval ret end
        nm str-text fe-bound dup if asm-run ret end drop
endif
        e 0 == if nm str-text sw-late dup if nm over late-note ct-call ret end drop end
        e 0 == if nm str-text tail-late if nm ct-late ret end end
        nm ct-unknown
    end
end
