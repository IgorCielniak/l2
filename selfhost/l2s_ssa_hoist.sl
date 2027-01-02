# What a loop does not change made before it.

struct IrLicmFrame
    field d IrDom
    field moved IntVec
    field ops int 6
end

[* | b:IrBuilder] -> [*]
word ir_licm
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder round nb nv def x entry k oi bi t:IrBlock i i_2 in_loop hoisted moved_now work changed ri h nw back e q q_2 e_2 r pre ways ok e_3 q_3 oi_2 bi_2 t_2:IrBlock i_3 k_2 oi_3 bi_3 t_3:IrBlock i_4 v val:IrValue sw inv nops x_2 s2 o at ni pb:IrBlock n:IrBlock edge:IrEdge hp m v_2 t_4:IrBlock i_5 fr:IrLicmFrame in
        cstk @ fr! cstk fr IrLicmFrame.size + !
        b.nblocks@ 400 u> if
            cstk fr ! ret
        end
        0 round!
        while round 3 < do
            b fr.d.addr ir_dominators
            b.nblocks@ nb!
            b.values.len@ nv!
            nv 1 + 8 ir_calloc def!
            0 x!
            while x nv u< do
                def x 3 shl + -1 !
                1 x+!
            end
            b.order.data@ @ entry!
            0 k!
            while k b.entry.len@ u< do
                b.entry.data@ k 3 shl + @ 0 >= if
                    def b.entry.data@ k 3 shl + @ 3 shl + entry !
                end
                1 k+!
            end
            0 oi!
            while oi b.order.len@ u< do
                b.order.data@ oi 3 shl + @ bi!
                b.blocks@ bi IrBlock.[] t!
                0 i!
                while i t.params.len@ u< do
                    def t.params.data@ i 3 shl + @ 3 shl + bi !
                    1 i+!
                end
                0 i_2!
                while i_2 t.insns.len@ u< do
                    def t.insns.data@ i_2 3 shl + @ 3 shl + bi !
                    1 i_2+!
                end
                1 oi+!
            end
            nb 1 + 8 ir_calloc in_loop!
            nv 1 + 8 ir_calloc hoisted!
            nv 1 + 8 ir_calloc moved_now!
            nb 1 + 8 ir_calloc work!
            0 changed!
            fr.d.order.len@ ri!
            while ri -1 ri+! 0 u> do
                fr.d.order.data@ ri 3 shl + @ h!
                h entry == if
                    continue
                end
                in_loop 0 nb 1 + 8 * c-memset drop
                0 nw!
                0 back!
                in_loop h 3 shl + 1 !
                0 e!
                while e fr.d.preds@ h IntVec.[] IntVec.len@ u< do
                    fr.d.preds@ h IntVec.[] IntVec.data@ e 3 shl + @ q!
                    fr.d.rpo@ q 3 shl + @ 0 < or-if fr.d.addr h q ir_dominates not end if
                        1 e+! continue
                    end
                    1 back!
                    in_loop q 3 shl + @ if
                        1 e+! continue
                    end
                    in_loop q 3 shl + 1 !
                    work nw 1 nw+! 3 shl + q !
                    1 e+!
                end
                back not if
                    continue
                end
                while nw do
                    work -1 nw+! nw 3 shl + @ q_2!
                    0 e_2!
                    while e_2 fr.d.preds@ q_2 IntVec.[] IntVec.len@ u< do
                        fr.d.preds@ q_2 IntVec.[] IntVec.data@ e_2 3 shl + @ r!
                        fr.d.rpo@ r 3 shl + @ 0 < or-if in_loop r 3 shl + @ 0 != end if
                            1 e_2+! continue
                        end
                        in_loop r 3 shl + 1 !
                        work nw 1 nw+! 3 shl + r !
                        1 e_2+!
                    end
                end
                -1 pre!
                0 ways!
                1 ok!
                0 e_3!
                while e_3 fr.d.preds@ h IntVec.[] IntVec.len@ u< and-if ok 0 != end do
                    fr.d.preds@ h IntVec.[] IntVec.data@ e_3 3 shl + @ q_3!
                    in_loop q_3 3 shl + @ if
                        1 e_3+! continue
                    end
                    pre 0 >= and-if q_3 pre != end if
                        0 ok!
                    end
                    q_3 pre!
                    1 ways+!
                    1 e_3+!
                end
                ok not or-if pre 0 < end or-if ways 1 != end or-if fr.d.rpo@ pre 3 shl + @ 0 < end if
                    continue
                end
                0 oi_2!
                while oi_2 fr.d.order.len@ u< and-if ok 0 != end do
                    fr.d.order.data@ oi_2 3 shl + @ bi_2!
                    in_loop bi_2 3 shl + @ not if
                        1 oi_2+! continue
                    end
                    b.blocks@ bi_2 IrBlock.[] t_2!
                    0 i_3!
                    while i_3 t_2.insns.len@ u< and-if ok 0 != end do
                        b.values.data@ t_2.insns.data@ i_3 3 shl + @ IrValue.[] IrValue.kind@ k_2!
                        k_2 30 == or-if k_2 36 == end or-if k_2 34 == end if
                            0 ok!
                        end
                        1 i_3+!
                    end
                    1 oi_2+!
                end
                ok not if
                    continue
                end
                fr.moved.addr vec-init
                0 oi_3!
                while oi_3 fr.d.order.len@ u< and-if fr.moved.len@ 4 u< end do
                    fr.d.order.data@ oi_3 3 shl + @ bi_3!
                    in_loop bi_3 3 shl + @ not if
                        1 oi_3+! continue
                    end
                    b.blocks@ bi_3 IrBlock.[] t_3!
                    0 i_4!
                    while i_4 t_3.insns.len@ u< and-if fr.moved.len@ 4 u< end do
                        t_3.insns.data@ i_4 3 shl + @ v!
                        b.values.data@ v IrValue.[] val!
                        val.kind@ sw!
                        sw
                        dup 3 == over 4 == or over 5 == or over 6 == or over 7 == or over 8 == or over 9 == or over 10 == or over 11 == or over 12 == or over 13 == or over 22 == or over 23 == or over 24 == or over 25 == or over 26 == or over 35 == or over 39 == or over 40 == or if drop 0 else
                        drop 1
                        end
                        sw!
                        sw 0 == if
                            -1 sw!
                        end
                        sw 1 == if
                            1 i_4+! continue
                        end
                        t_3.term@ 2 == and-if t_3.cond@ v == end if 1 elif v nv u< if moved_now v 3 shl + @ 0 != else 0 end if
                            1 i_4+! continue
                        end
                        val.nargs@ 4 <= inv!
                        fr.ops.addr 48 0 fill-bytes
                        0 val.a@ fr.ops![] 1 val.b@ fr.ops![] 2 -1 fr.ops![] 3 -1 fr.ops![] 4 -1 fr.ops![] 5 -1 fr.ops![]
                        2 nops!
                        0 x_2!
                        while x_2 val.nargs@ < and-if inv 0 != end do
                            nops 1 nops+! x_2 val.args@[] fr.ops![]
                            1 x_2+!
                        end
                        0 s2!
                        while s2 nops < and-if inv 0 != end do
                            s2 fr.ops@[] o!
                            o 0 < or-if b o 0 ir_is_const 0 != end if 1 elif o nv u< if hoisted o 3 shl + @ 0 != else 0 end if
                                1 s2+! continue
                            end
                            o nv u< and-if def o 3 shl + @ 0 < end and-if b.values.data@ o IrValue.[] IrValue.kind@ 1 == end if
                                1 s2+! continue
                            end
                            o nv u>= or-if def o 3 shl + @ 0 < end or-if in_loop def o 3 shl + @ 3 shl + @ 0 != end if
                                0 inv!
                            end
                            1 s2+!
                        end
                        val.c@ 0 >= if
                            0 inv!
                        end
                        inv not if
                            1 i_4+! continue
                        end
                        hoisted v 3 shl + 1 !
                        fr.moved.addr v vec-push
                        1 i_4+!
                    end
                    1 oi_3+!
                end
                fr.moved.len@ not if
                    fr.moved.addr vec-free
                    continue
                end
                pre at!
                b.blocks@ pre IrBlock.[] IrBlock.term@ 1 != if
                    b 0 ir_new_block ni!
                    b.blocks@ pre IrBlock.[] pb!
                    b.blocks@ ni IrBlock.[] n!
                    pb.then_e.target@ h == if pb.then_e.addr else pb.else_e.addr end edge!
                    1 n.term!
                    n.then_e.addr edge ir_edge_copy IrEdge.size memmove
                    edge.args.addr vec-free
                    edge.args.addr vec-init
                    ni edge.target!
                    b.order.addr 0 vec-push
                    0 hp!
                    while b.order.data@ hp 3 shl + @ h != do
                        1 hp+!
                    end
                    b.order.data@ hp 1 + 3 shl + b.order.data@ hp 3 shl + b.order.len@ 1 - hp - 8 * c-memmove drop
                    b.order.data@ hp 3 shl + ni !
                    ni at!
                end
                0 m!
                while m fr.moved.len@ u< do
                    fr.moved.data@ m 3 shl + @ v_2!
                    b.blocks@ def v_2 3 shl + @ IrBlock.[] t_4!
                    0 i_5!
                    while i_5 t_4.insns.len@ u< do
                        t_4.insns.data@ i_5 3 shl + @ v_2 != if
                            1 i_5+! continue
                        end
                        t_4.insns.data@ i_5 3 shl + t_4.insns.data@ i_5 1 + 3 shl + t_4.insns.len@ i_5 - 1 - 8 * c-memmove drop
                        -1 t_4.insns.len+!
                        break
                    end
                    b.blocks@ at IrBlock.[] IrBlock.insns.addr v_2 vec-push
                    b.values.data@ v_2 IrValue.[] at IrValue.block!
                    hoisted v_2 3 shl + 0 !
                    moved_now v_2 3 shl + 1 !
                    1 m+!
                end
                fr.moved.addr vec-free
                1 changed!
            end
            def c-free
            in_loop c-free
            hoisted c-free
            moved_now c-free
            work c-free
            b fr.d.addr ir_dom_free
            changed not if
                break
            end
            1 round+!
        end
        cstk fr !
    end
end

# ---- Pure calls out of loops -------------------------------------------------
#
# A register call of a pure word whose arguments a loop does not change goes
# to the loop's preheader when the loop's first round is sure to make it: it
# may divide by 0 or never return, so it must not run where it did not.
# Nothing before it in that round may be a call (one that does not return
# leaves it unmade), a syscall or a way out of the loop.

[* | b:IrBuilder] -> [*]
word ir_hoist_pure
    0 0
    let b:IrBuilder i n in
        while i b.values.len@ u< and-if n not end do
            b.values.data@ i IrValue.[] ir_pure_call? if 1 n! end
            1 i+!
        end
        n not if ret end
        0 i!
        while i 64 < and-if b ir_hoist_pure_one end do 1 i+! end
    end
end

struct IrHoistPureOneFrame
    field d IrDom
end

# One call moved out of a loop, an inner loop's first.
[* | b:IrBuilder] -> [* | moved:int]
word ir_hoist_pure_one
    0 0 0 0 0 0 0
    let b:IrBuilder in_loop inl ri h pre done fr:IrHoistPureOneFrame in
        cstk @ fr! cstk fr IrHoistPureOneFrame.size + !
        b fr.d.addr ir_dominators
        b.nblocks@ 1 + 8 ir_calloc in_loop!
        b.values.len@ 1 + 8 ir_calloc inl!
        fr.d.order.len@ ri!
        while ri 0 u> and-if done not end do
            -1 ri+!
            fr.d.order.data@ ri 3 shl + @ h!
            h b.order.data@ @ != and-if b fr.d.addr h in_loop ir_loop_blocks end if
                b fr.d.addr h in_loop ir_loop_pre pre!
                pre 0 >= if b fr.d.addr h in_loop inl pre ir_hoist_pure_from done! end
            end
        end
        in_loop c-free
        inl c-free
        b fr.d.addr ir_dom_free
        cstk fr !
        done
    end
end

# in_loop[x] is 1 for the blocks of the loop of header h, else 0; flag: h
# heads one.
[*, b:IrBuilder, d:IrDom, h:int | in_loop:ptr] -> [* | bool]
word ir_loop_blocks
    0 0 0 0 0
    let b:IrBuilder d:IrDom h in_loop work nw e q r in
        in_loop 0 b.nblocks@ 1 + 8 * c-memset drop
        b.nblocks@ 1 + 8 ir_calloc work!
        while e d.preds@ h IntVec.[] IntVec.len@ u< do
            d.preds@ h IntVec.[] IntVec.data@ e 3 shl + @ q!
            d.rpo@ q 3 shl + @ 0 >= and-if d h q ir_dominates end if
                in_loop h 3 shl + 1 !
                in_loop q 3 shl + @ not if
                    in_loop q 3 shl + 1 !
                    work nw 3 shl + q ! 1 nw+!
                end
            end
            1 e+!
        end
        while nw 0 u> do
            -1 nw+!
            work nw 3 shl + @ q!
            0 e!
            while e d.preds@ q IntVec.[] IntVec.len@ u< do
                d.preds@ q IntVec.[] IntVec.data@ e 3 shl + @ r!
                d.rpo@ r 3 shl + @ 0 >= and-if in_loop r 3 shl + @ not end if
                    in_loop r 3 shl + 1 !
                    work nw 3 shl + r ! 1 nw+!
                end
                1 e+!
            end
        end
        work c-free
        in_loop h 3 shl + @
    end
end

# The one block out of the loop that goes to its header, by one way (-1:
# none).
[*, b:IrBuilder, d:IrDom, h:int | in_loop:ptr] -> [* | pre:any]
word ir_loop_pre
    0 -1 0
    let b d:IrDom h in_loop e pre q in
        while e d.preds@ h IntVec.[] IntVec.len@ u< do
            d.preds@ h IntVec.[] IntVec.data@ e 3 shl + @ q!
            in_loop q 3 shl + @ not if
                pre 0 >= d.rpo@ q 3 shl + @ 0 < or if -1 ret end
                q pre!
            end
            1 e+!
        end
        pre
    end
end

# What a hoisted call may not be moved over: another call or a syscall
# (not a pure word's), a move of the stacks.
[* | val:IrValue] -> [* | bool]
word ir_stops_hoist?
    dup ir_pure_call? if drop 0 ret end
    IrValue.kind@ dup 30 == over 36 == or over 34 == or over 32 == or swap 33 == or
end

# Each round of the loop reaches block bi, with nothing that stops a hoist
# in the blocks it may go through before.
[*, b:IrBuilder, d:IrDom, h:int, in_loop:ptr | bi:int] -> [* | bool]
word ir_sure_in_loop?
    0 0 0 0 0 0
    let b:IrBuilder d:IrDom h in_loop bi oi q t:IrBlock i e to in
        while oi d.order.len@ u< do
            d.order.data@ oi 3 shl + @ q!
            in_loop q 3 shl + @ and-if d bi q ir_dominates not end if
                b.blocks@ q IrBlock.[] t!
                0 i!
                while i t.insns.len@ u< do
                    b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] ir_stops_hoist? if 0 ret end
                    1 i+!
                end
                t.term@ dup 1 != swap 2 != and if 0 ret end
                0 e!
                while e t.term@ < do
                    t.then_e.addr e IrEdge.[] IrEdge.target@ to!
                    # (out of the loop, to its next round, or back)
                    to 0 < if 0 ret end
                    in_loop to 3 shl + @ not if 0 ret end
                    d.rpo@ to 3 shl + @ d.rpo@ q 3 shl + @ <= if 0 ret end
                    1 e+!
                end
            end
            1 oi+!
        end
        1
    end
end

# The first pure call of the loop that can be, moved to the end of pre (to
# a block of its own when pre goes elsewhere too).
[*, b:IrBuilder, d:IrDom, h:int, in_loop:ptr, inl:StrVec | pre:int] -> [* | moved:int]
word ir_hoist_pure_from
    0 0 0 0 0 0 0
    let b:IrBuilder d:IrDom h in_loop inl pre oi bi t:IrBlock i v:IrValue x ok in
        # (inl: the values made in the loop)
        inl 0 b.values.len@ 1 + 8 * c-memset drop
        while oi d.order.len@ u< do
            d.order.data@ oi 3 shl + @ bi!
            in_loop bi 3 shl + @ if
                b.blocks@ bi IrBlock.[] t!
                0 i!
                while i t.params.len@ u< do inl t.params.data@ i 3 shl + @ 3 shl + 1 ! 1 i+! end
                0 i!
                while i t.insns.len@ u< do inl t.insns.data@ i 3 shl + @ 3 shl + 1 ! 1 i+! end
            end
            1 oi+!
        end
        0 oi!
        while oi d.order.len@ u< do
            d.order.data@ oi 3 shl + @ bi!
            in_loop bi 3 shl + @ if
                b.blocks@ bi IrBlock.[] t!
                0 i!
                while i t.insns.len@ u< do
                    b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] v!
                    v ir_stops_hoist? if break end
                    v ir_pure_call? if
                        1 ok! 0 x!
                        while x v.nargs@ < do
                            x v.args@[]
                            b over 0 ir_is_const if drop elif 3 shl inl + @ if 0 ok! end
                            1 x+!
                        end
                        ok and-if b d h in_loop bi ir_sure_in_loop? end if
                            g_ir_pure_won v.ext@ ir_note_word
                            nt-on @ if b t.insns.data@ i 3 shl + @ nt-once end
                            b h pre ir_loop_entry
                            let at in b bi i at ir_move_call end
                            1 ret
                        end
                    end
                    1 i+!
                end
            end
            1 oi+!
        end
        0
    end
end

# The block a value made before the loop goes at the end of: pre, or one
# put on its way to the header h when it has another way too.
[*, b:IrBuilder, h:int | pre:int] -> [* | at:int]
word ir_loop_entry
    0 0 0 0
    let b:IrBuilder h pre ni n:IrBlock edge:IrEdge hp in
        b.blocks@ pre IrBlock.[] IrBlock.term@ 1 == if pre ret end
        b 0 ir_new_block ni!
        b.blocks@ ni IrBlock.[] n!
        b.blocks@ pre IrBlock.[] dup IrBlock.then_e.target@ h != ir_edge_of edge!
        1 n.term!
        n.then_e.addr edge ir_edge_copy IrEdge.size memmove
        edge.args.addr vec-free
        edge.args.addr vec-init
        ni edge.target!
        b.order.addr 0 vec-push
        while b.order.data@ hp 3 shl + @ h != do 1 hp+! end
        b.order.data@ hp 1 + 3 shl + b.order.data@ hp 3 shl + b.order.len@ 1 - hp - 8 * c-memmove drop
        b.order.data@ hp 3 shl + ni !
        ni
    end
end

# The register call that is the i'th value of block bi, and its results
# after it, to the end of block at.
[*, b:IrBuilder, bi:int, i:int | at:int] -> [*]
word ir_move_call
    0 0 0
    let b:IrBuilder bi i at t:IrBlock c v in
        b.blocks@ bi IrBlock.[] t!
        t.insns.data@ i 3 shl + @ c!
        c v!
        begin
            t.insns.data@ i 3 shl + t.insns.data@ i 1 + 3 shl + t.insns.len@ i - 1 - 8 * c-memmove drop
            -1 t.insns.len+!
            b.blocks@ at IrBlock.[] IrBlock.insns.addr v vec-push
            b.values.data@ v IrValue.[] at IrValue.block!
            i t.insns.len@ u>= if break end
            t.insns.data@ i 3 shl + @ v!
            b.values.data@ v IrValue.[] dup IrValue.kind@ 37 == swap IrValue.disp@ c == and not if break end
        again
    end
end

[*, b:IrBuilder, v:int, i:ptr | s:ptr] -> [* | r:bool]
word ir_scaled
    0 0
    let b:IrBuilder v i s x:IrValue other in 0 let k in
        b.values.data@ v IrValue.[] x!
        0 k!
        x.kind@ 9 == and-if b x.b@ &k ir_is_const 0 != end and-if k 0 >= end and-if k 3 <= end and-if b x.a@ 0 ir_is_const not end if
            i x.a@ !
            s 1 k shl !
            1 ret
        end
        x.kind@ 5 != if
            0 ret
        end
        0 other!
        b x.b@ &k ir_is_const if
            x.a@ other!
        else
            b x.a@ &k ir_is_const if
                x.b@ other!
            else
                0 ret
            end
        end
        k 1 != and-if k 2 != end and-if k 4 != end and-if k 8 != end or-if b other 0 ir_is_const 0 != end if
            0 ret
        end
        i other !
        s k sx32 !
        1 ret
    end end
end

# ---- Sums in loops: the part that does not change made before the loop ------
#

struct IrSum                # c * v + the sum of ic[i] * inv[i] + k: a value made in a loop
    field v int             # the one part that changes in the loop, -1: none
    field c int
    field k int
    field n int             # its parts made before the loop
    field inv int 4
    field ic int 4
    field nsub int          # the values made in the loop it was put together from
    field sub int 2
    field value int
    field block int
    field whole bool        # taken as it is: v itself
    field step bool         # a sum with a number, kept as it is when it is read
    field fixed bool        # all it is made from is made before the loop
    field gone int          # the reads that go with their readers
    field addr int          # the reads as an address
    field state int         # 0 stays, 1 not needed any more, 2 made anew
    field base int          # from which of the loop's bases
end

struct IrSumLoop            # a loop looked at
    field b IrBuilder*
    field uses ptr
    field at ptr            # value -> its IrSum's number + 1, -1: a parameter, 0: made before
    field sums IrSum*
    field n int
    field bases IrSum*      # the sums made before the loop (inv, ic, n and k) ...
    field nbases int
    field made IntVec       # block, v, c, base (-1: v * c alone), the value: made in the loop
end

# v is made before the loop, or could be.
[*, r:IrSumLoop | v:int] -> [* | bool]
word ir_sum_before?
    let r:IrSumLoop v in
        r.at@ v 8 * + @
        dup 0 > if 1 - r.sums@ swap IrSum.[] IrSum.fixed@ else 0 == end
    end
end

# What the operand o is a sum of.
[*, r:IrSumLoop, o:int | out:IrSum] -> [*]
word ir_sum_of
    let r:IrSumLoop o out:IrSum in 0 let k in
        out IrSum.size 0 fill-bytes
        -1 out.v!
        r.b@ o &k ir_is_const if k out.k! ret end
        r o ir_sum_before? if 1 out.n! 0 o out.inv![] 0 1 out.ic![] ret end
        r.at@ o 8 * + @ dup 0 > if
            1 - r.sums@ swap IrSum.[]
            let m:IrSum in
                m.whole@ not if out m IrSum.size memmove ret end
            end
        else drop end
        o out.v! 1 out.c!
    end end
end

# y, or -y, added to x: not when both have a part that changes, or that of y
# is taken off, or there are more than four parts.
[*, x:IrSum, y:IrSum | sign:int] -> [* | ok:bool]
word ir_sum_plus
    0 0
    let x:IrSum y:IrSum sign i j in
        y.v@ 0 >= if
            x.v@ 0 >= sign 0 < or if 0 ret end
            y.v@ x.v! y.c@ x.c!
        end
        y.k@ sign * x.k+!
        while i y.n@ < do
            0 j!
            while j x.n@ < do
                j x.inv@[] i y.inv@[] == if break end
                1 j+!
            end
            j x.n@ == if
                j 4 == if 0 ret end
                j i y.inv@[] x.inv![] j 0 x.ic![] j 1 + x.n!
            end
            j j x.ic@[] i y.ic@[] sign * + x.ic![]
            1 i+!
        end
        1
    end
end
wrapping

[*, IrSum | k:int] -> [*]
word ir_sum_times
    let x:IrSum k in
        x.c@ k * x.c! x.k@ k * x.k!
        x.n@ for r@ 1 - dup x.ic@[] k * x.ic![] end
    end
end
wrapping

# An address may have its index times c.
[* | c:int] -> [* | bool]
word ir_index_scale?
    dup 1 == over 2 == or over 4 == or swap 8 == or
end

struct IrSumMakeFrame
    field y IrSum
end

# m's value as a sum, from those of its operands: of additions, subtractions
# and products with a number.  Regrouping these is exact, as their arithmetic
# wraps (one that --check-overflow checks is none of these kinds).
[*, r:IrSumLoop | m:IrSum] -> [*]
word ir_sum_make
    0 0
    let r:IrSumLoop m:IrSum k fr:IrSumMakeFrame in 0 let num in
        cstk @ fr! cstk fr IrSumMakeFrame.size + !
        r.b@ IrBuilder.values.data@ m.value@ IrValue.[]
        let v:IrValue in
            0 m.gone! 0 m.state! 0 m.nsub!
            m.whole@ m.fixed@ or v.kind@ 3 == v.kind@ 4 == or v.kind@ 5 == or v.kind@ 9 == or not or if
                1 m.whole! cstk fr ! ret
            end
            m.value@ m.block@ m.addr@
            let value block addr in
                v.kind@ 5 >= if
                    # (a product with a number, or a shift by one)
                    r.b@ v.b@ &num ir_is_const if v.a@
                    elif v.kind@ 5 == if r.b@ v.a@ &num ir_is_const if v.b@ else -1 end
                    else -1 end
                    let x in
                        num k!
                        v.kind@ 9 == if k 0 < k 62 > or if -1 x! else 1 k shl k! end end
                        x 0 >= if r x m ir_sum_of m k ir_sum_times end
                        # (what is all v is better left in one piece; the
                        # number may have wrapped to 0)
                        x 0 < m.v@ 0 < m.n@ 0 == and or if m IrSum.size 0 fill-bytes 1 m.whole!
                        elif m.c@ 0 == m.n@ 0 == m.c@ ir_index_scale? not and or if 1 m.whole! end
                        x r ir_sum_in? if 0 x m.sub![] 1 m.nsub! else 0 m.nsub! end
                    end
                else
                    r v.a@ m ir_sum_of
                    r v.b@ fr.y.addr ir_sum_of
                    m fr.y.addr v.kind@ 3 == if 1 else -1 end ir_sum_plus not m.whole!
                    0 m.nsub!
                    v.a@ r ir_sum_in? if 0 v.a@ m.sub![] 1 m.nsub! end
                    v.b@ r ir_sum_in? if m.nsub@ v.b@ m.sub![] 1 m.nsub+! end
                    r.b@ v.a@ 0 ir_is_const r.b@ v.b@ 0 ir_is_const or m.step!
                end
                value m.value! block m.block! addr m.addr!
                0 m.gone! 0 m.state!
                m.whole@ if 0 m.nsub! end
            end
        end
        cstk fr !
    end end
end

# The value is an instruction of the loop, to stay there.
[*, v:int | r:IrSumLoop] -> [* | bool]
word ir_sum_in?
    let v r:IrSumLoop in
        v 0 < if 0 ret end
        r.at@ v 8 * + @ 0 > r v ir_sum_before? not and
    end
end

# Which values are made anew (state 2: of two parts or more made before the
# loop) and which are read by none but such (1).  Again: a value that is read
# elsewhere too is now taken as it is, and all are to be made up once more.
[* | r:IrSumLoop] -> [* | again:bool]
word ir_sums_decide
    0 0 0
    let r:IrSumLoop j i more in
        r.n@ j!
        while j 0 > do
            -1 j+!
            r.sums@ j IrSum.[]
            let m:IrSum in
                m.whole@ if continue end
                r.uses@ m.value@ 8 * + @ m.gone@ - 0 == if 1 m.state!
                elif m.step@ m.n@ 2 < or m.v@ 0 < or if 0 m.state!
                else 2 m.state! end
                m.state@ if
                    m.nsub@ for
                        r.sums@ r.at@ r@ 1 - m.sub@[] 8 * + @ 1 - IrSum.[] IrSum.gone.addr 1 +!
                    end
                end
            end
        end
        r.n@ for
            r.sums@ r@ 1 - IrSum.[]
            let m:IrSum in
                m.state@ if
                    0 i!
                    while i m.nsub@ < do
                        r.sums@ r.at@ i m.sub@[] 8 * + @ 1 - IrSum.[]
                        let x:IrSum in
                            x.whole@ x.state@ 0 != or not if 1 x.whole! 1 more! end
                            # (v times a number no address has takes an
                            # operation: only for one that goes)
                            m.c@ dup 1 == swap ir_index_scale? m r ir_sum_address? and or not if
                                x.whole@ not r.uses@ x.value@ 8 * + @ 1 != and if 1 x.whole! 1 more! end
                            end
                        end
                        1 i+!
                    end
                end
            end
        end
        more
    end
end

# It is read as an address alone.
[*, m:IrSum | r:IrSumLoop] -> [* | bool]
word ir_sum_address?
    let m:IrSum r:IrSumLoop in
        m.addr@ r.uses@ m.value@ 8 * + @ ==
    end
end

# The same parts made before the loop, as often each, and the same number.
[*, IrSum | y:IrSum] -> [* | bool]
word ir_sum_same?
    0 0
    let x:IrSum y:IrSum i j in
        x.n@ y.n@ != x.k@ y.k@ != or if 0 ret end
        while i x.n@ < do
            0 j!
            while j y.n@ < do
                i x.inv@[] j y.inv@[] == i x.ic@[] j y.ic@[] == and if break end
                1 j+!
            end
            j y.n@ == if 0 ret end
            1 i+!
        end
        1
    end
end

# The sums to make before the loop, for the values made anew: the number of a
# sum read as an address stays with the address.  Not more than eight.
[* | r:IrSumLoop] -> [* | ok:bool]
word ir_sums_bases
    0 0
    let r:IrSumLoop j i in
        while j r.n@ < do
            r.sums@ j IrSum.[]
            let m:IrSum in
                m.state@ 2 == if
                    r.nbases@ 8 == if 0 ret end
                    r.bases@ r.nbases@ IrSum.[]
                    let x:IrSum in
                        x m IrSum.size memmove
                        m r ir_sum_address? m.k@ sc_imm32 0 != and if 0 x.k! end
                        0 i!
                        while r.bases@ i IrSum.[] x ir_sum_same? not do 1 i+! end
                        i m.base!
                        i r.nbases@ == if i 1 + r.nbases! end
                    end
                end
            end
            1 j+!
        end
        1
    end
end

[*, r:IrSumLoop, seen:ptr, v:int | how:int] -> [*]
word ir_sums_mark
    let r:IrSumLoop seen v how in
        v 0 < if ret end
        r v ir_sum_before? r.b@ v 0 ir_is_const not and if seen v + dup u8@ how bor u8! end
    end
end

# The values made before the loop that it reads, which have a register each
# all through it, are no more than now, or few.
[*, r:IrSumLoop, d:IrDom, in_loop:ptr | h:int] -> [* | bool]
word ir_sums_fit?
    0 0 0 0 0 0 0
    let r:IrSumLoop d:IrDom in_loop h seen oi i how was is e in
        r.b@
        let b:IrBuilder in
            b.values.len@ 1 + 1 ir_calloc seen!
            while oi d.order.len@ u< do
                d.order.data@ oi 8 * + @
                let bi in
                    in_loop bi 8 * + @ if
                        b.blocks@ bi IrBlock.[]
                        let t:IrBlock in
                            0 i!
                            while i t.insns.len@ u< do
                                t.insns.data@ i 8 * + @
                                let v in
                                    3 how!
                                    r.sums@ r.at@ v 8 * + @ 1 - IrSum.[]
                                    let m:IrSum in m.state@ if 1 how! end m.fixed@ if 0 how! end end
                                    b.values.data@ v IrValue.[]
                                    let x:IrValue in
                                        r seen x.a@ how ir_sums_mark r seen x.b@ how ir_sums_mark r seen x.c@ how ir_sums_mark
                                        0 e!
                                        while e x.nargs@ < do r seen e x.args@[] how ir_sums_mark 1 e+! end
                                    end
                                end
                                1 i+!
                            end
                            t.term@ 2 == if r seen t.cond@ 3 ir_sums_mark end
                            0 e!
                            while e t.term@ < e 2 < and t.term@ 3 != and do
                                t.then_e.addr e IrEdge.[]
                                let g:IrEdge in
                                    0 i!
                                    while i g.args.len@ u< do r seen g.args.data@ i 8 * + @ 3 ir_sums_mark 1 i+! end
                                end
                                1 e+!
                            end
                        end
                    end
                end
                1 oi+!
            end
            b.values.len@ for
                seen r@ 1 - + u8@ dup 1 band was+! 2 band 1 shr is+!
            end
            seen c-free
            r.nbases@ is+!
            is was <= is b.blocks@ h IrBlock.[] IrBlock.params.len@ + 8 <= or
        end
    end
end

# A new value put before the pos-th of block at.
[*, b:IrBuilder, at:int, pos:int, kind:int, int | y:int] -> [* | v:int]
word ir_sum_emit
    let b:IrBuilder at pos kind x y in
        b kind x y 0 ir_value
        let v in
            b.values.data@ v IrValue.[] at IrValue.block!
            b.blocks@ at IrBlock.[]
            let t:IrBlock in
                t.insns.addr v vec-push
                t.insns.data@ pos 8 * + dup 8 + swap t.insns.len@ pos - 1 - 8 * memmove
                t.insns.data@ pos 8 * + v !
            end
            v
        end
    end
end

# x * k (k: not 0) there; pos moved past what that takes.
[*, b:IrBuilder, at:int, pos:ptr, x:int | k:int] -> [* | v:int]
word ir_sum_product
    0
    let b:IrBuilder at pos x k s in
        k 1 == if x ret end
        while k s shr 1 band not do 1 s+! end
        pos @
        pos dup @ 1 + !
        let p in
            1 s shl k == if b at p 9 x b s ir_const ir_sum_emit
            else b at p 5 x b k ir_const ir_sum_emit end
        end
    end
end
wrapping

# The sum m, made at the end of block at.
[*, b:IrBuilder, at:int | m:IrSum] -> [* | v:int]
word ir_sum_base
    -1 0 0
    let b:IrBuilder at m:IrSum v round i in 0 let pos in
        b.blocks@ at IrBlock.[] IrBlock.insns.len@ pos!
        # (what is added first, then what is taken off)
        while round 2 < do
            0 i!
            while i m.n@ < do
                i m.ic@[]
                let k in
                    k 0 != k 0 < round == and if
                        b at &pos i m.inv@[] round if k neg else k end ir_sum_product
                        let x in
                            v 0 < if
                                round if b at pos 12 x -1 ir_sum_emit v! 1 pos+! else x v! end
                            else
                                b at pos round if 4 else 3 end v x ir_sum_emit v! 1 pos+!
                            end
                        end
                    end
                end
                1 i+!
            end
            1 round+!
        end
        v 0 < if b m.k@ ir_const v!
        elif m.k@ if b at pos 3 v b m.k@ ir_const ir_sum_emit v! end
        v
    end end
end
wrapping

# v * c, and the base (its value; -1: none) added: the one made in this block
# already, or a new one.
[*, r:IrSumLoop, block:int, pos:ptr, v:int, c:int | base:int] -> [* | u:int]
word ir_sums_part
    0
    let r:IrSumLoop block pos v c base i in
        base 0 < c 1 == and if v ret end
        while i r.made.len@ u< do
            r.made.data@ i 8 * +
            let p in
                p @ block == p 8 + @ v == and p 16 + @ c == and p 24 + @ base == and if p 32 + @ ret end
            end
            5 i+!
        end
        base 0 < if r.b@ block pos v c ir_sum_product
        else
            r block pos v c -1 ir_sums_part
            let t in r.b@ block pos @ 3 t base ir_sum_emit pos dup @ 1 + ! end
        end
        let u in
            r.made.addr block vec-push r.made.addr v vec-push r.made.addr c vec-push r.made.addr base vec-push r.made.addr u vec-push
            u
        end
    end
end

# The bases made at the end of block at, the values made anew from them, those
# not needed any more dropped.
[*, r:IrSumLoop | at:int] -> [*]
word ir_sums_rewrite
    0 0
    let r:IrSumLoop at j u in 0 let pos in
        r.b@
        let b:IrBuilder in
            r at ir_sums_hoist
            while j r.nbases@ < do
                r.bases@ j IrSum.[]
                let m:IrSum in b at m ir_sum_base m.value! end
                1 j+!
            end
            0 j!
            while j r.n@ < do
                r.sums@ j IrSum.[]
                let m:IrSum in
                    m.state@ 2 == if
                        0 pos!
                        while b.blocks@ m.block@ IrBlock.[] IrBlock.insns.data@ pos 8 * + @ m.value@ != do 1 pos+! end
                        r.bases@ m.base@ IrSum.[]
                        let s:IrSum in
                            m.k@ s.k@ - if
                                r m.block@ &pos m.v@ m.c@ s.value@ ir_sums_part u!
                                b m.k@ s.k@ - ir_const
                                let k in b m.value@ u k ir_sum_becomes end
                            else
                                r m.block@ &pos m.v@ m.c@ -1 ir_sums_part u!
                                b m.value@ u s.value@ ir_sum_becomes
                                # (one like it is this)
                                r.made.addr m.block@ vec-push r.made.addr m.v@ vec-push r.made.addr m.c@ vec-push
                                r.made.addr s.value@ vec-push r.made.addr m.value@ vec-push
                            end
                        end
                    end
                end
                1 j+!
            end
            0 j!
            while j r.n@ < do
                r.sums@ j IrSum.[]
                let m:IrSum in m.state@ 1 == if b m.value@ ir_kill end end
                1 j+!
            end
        end
    end end
end
wrapping

[*, b:IrBuilder, v:int, int | y:int] -> [*]
word ir_sum_becomes
    let b:IrBuilder v x y in
        b.values.data@ v IrValue.[]
        let m:IrValue in 3 m.kind! x m.a! y m.b! 0 m.k! end
    end
end

struct IrRegroupFrame
    field d IrDom
    field r IrSumLoop
    field done IntVec
end

# A sum of values made before a loop and one that changes in it, (row + i) +
# base: row + base made before the loop, one addition in it.  An inner loop's
# first; what is made before it may go out of the loops around it too.
[* | b:IrBuilder] -> [*]
word ir_regroup_sums
    0 0
    let b:IrBuilder round fr:IrRegroupFrame in
        b.order.len@ 2 < b.nblocks@ 400 > or if ret end
        cstk @ fr! cstk fr IrRegroupFrame.size + !
        fr.done.addr vec-init
        while round 64 < and-if b fr ir_regroup_one end do 1 round+! end
        fr.done.addr vec-free
        cstk fr !
    end
end

# The loops not done yet up to the first one changed.
[*, b:IrBuilder | fr:IrRegroupFrame] -> [* | changed:bool]
word ir_regroup_one
    0 0 0 0
    let b:IrBuilder fr:IrRegroupFrame in_loop ri changed i in
        b fr.d.addr ir_dominators
        fr.r.addr
        let r:IrSumLoop in
            b r.b!
            0 r.uses! 0 r.at!
            b.nblocks@ 1 + 8 ir_calloc in_loop!
            fr.d.order.len@ ri!
            while ri 0 > changed not and do
                -1 ri+!
                fr.d.order.data@ ri 8 * + @
                let h in
                    0 i!
                    while i fr.done.len@ u< and-if fr.done.data@ i 8 * + @ h != end do 1 i+! end
                    i fr.done.len@ == h b.order.data@ @ != and if
                        fr.d.preds@ h IntVec.[] IntVec.len@ 1 > and-if b fr.d.addr h in_loop ir_loop_blocks end if
                            fr.done.addr h vec-push
                            b fr.d.addr h in_loop ir_loop_pre
                            let pre in
                                pre 0 >= if r fr.d.addr in_loop h pre ir_regroup_loop changed! end
                            end
                        end
                    end
                end
            end
            r.uses@ if r.uses@ c-free r.at@ c-free end
        end
        in_loop c-free
        b fr.d.addr ir_dom_free
        changed
    end
end

[*, r:IrSumLoop, d:IrDom, in_loop:ptr, h:int | pre:int] -> [* | changed:bool]
word ir_regroup_loop
    0 0 0 0 0 0
    let r:IrSumLoop d:IrDom in_loop h pre oi i n adds ok tries in
        r.b@
        let b:IrBuilder in
            # (a loop with a call keeps few values in registers)
            while oi d.order.len@ u< do
                d.order.data@ oi 8 * + @
                let bi in
                    in_loop bi 8 * + @ if
                        b.blocks@ bi IrBlock.[]
                        let t:IrBlock in
                            0 i!
                            while i t.insns.len@ u< do
                                b.values.data@ t.insns.data@ i 8 * + @ IrValue.[] IrValue.kind@
                                dup 3 == if 1 adds+! end
                                dup 30 == over 34 == or swap 36 == or if 0 ret end
                                1 i+!
                            end
                            t.insns.len@ n+!
                        end
                    end
                end
                1 oi+!
            end
            adds 2 < n 4000 > or if 0 ret end
            r.uses@ not if
                b ir_use_counts r.uses!
                b.values.len@ 1 + 8 ir_calloc r.at!
            end
            n IrSum.size ir_calloc r.sums!
            8 IrSum.size ir_calloc r.bases!
            0 r.n! 0 r.nbases!
            r.made.addr vec-init
            r d in_loop ir_sums_gather
            begin
                0 i!
                while i r.n@ < do r r.sums@ i IrSum.[] ir_sum_make 1 i+! end
                r ir_sums_decide not if 1 ok! break end
                1 tries+!
                tries 8 == if break end
            again
            ok if
                0 n! 0 adds!
                0 i!
                while i r.n@ < do
                    r.sums@ i IrSum.[] IrSum.state@
                    dup 1 == if 1 n+! end
                    2 == if 1 adds+! end
                    1 i+!
                end
                n 0 > adds 0 > and and-if r ir_sums_bases and-if r d in_loop h ir_sums_fit? end end ok!
            end
            ok if r b h pre ir_loop_entry ir_sums_rewrite end
            # (the numbers of this loop's values are no other's)
            r d in_loop ir_sums_forget
            r.sums@ c-free r.bases@ c-free
            r.made.addr vec-free
        end
        ok
    end
end

# An operation on values made before the loop (not a division, which can
# fault): it can be made there too.
[*, r:IrSumLoop | v:int] -> [* | bool]
word ir_sum_fixed?
    let r:IrSumLoop v in
        r.b@ IrBuilder.values.data@ v IrValue.[]
        let x:IrValue in
            x.kind@ 0 == if 1 ret end
            x.kind@ 3 < x.kind@ 13 > or if 0 ret end
            r x.a@ ir_sum_before? x.b@ 0 < or-if r x.b@ ir_sum_before? end and
        end
    end
end

# What the bases are made from and could be made before the loop, moved to the
# end of block at.
[*, r:IrSumLoop | at:int] -> [*]
word ir_sums_hoist
    0 0
    let r:IrSumLoop at j i in
        while j r.nbases@ < do
            r.bases@ j IrSum.[]
            let m:IrSum in m.n@ for r r@ 1 - m.inv@[] ir_sum_wanted end end
            1 j+!
        end
        r.n@ j!
        while j 0 > do
            -1 j+!
            r.sums@ j IrSum.[]
            let m:IrSum in
                m.state@ 3 == if
                    r.b@ IrBuilder.values.data@ m.value@ IrValue.[]
                    let x:IrValue in r x.a@ ir_sum_wanted r x.b@ ir_sum_wanted end
                end
            end
        end
        while j r.n@ < do
            r.sums@ j IrSum.[]
            let m:IrSum in
                m.state@ 3 == if
                    0 i!
                    while r.b@ IrBuilder.blocks@ m.block@ IrBlock.[] IrBlock.insns.data@ i 8 * + @ m.value@ != do 1 i+! end
                    r.b@ m.block@ i at ir_move_call
                end
            end
            1 j+!
        end
    end
end

[*, r:IrSumLoop | v:int] -> [*]
word ir_sum_wanted
    let r:IrSumLoop v in
        v 0 < if ret end
        r.at@ v 8 * + @
        dup 0 > if r.sums@ swap 1 - IrSum.[] let m:IrSum in m.fixed@ if 3 m.state! end end else drop end
    end
end

# The loop's values, and how often each is read as an address, numbers added
# on the way.
[*, r:IrSumLoop, d:IrDom | in_loop:ptr] -> [*]
word ir_sums_gather
    0 0 0
    let r:IrSumLoop d:IrDom in_loop oi i v in
        r.b@
        let b:IrBuilder in
            while oi d.order.len@ u< do
                d.order.data@ oi 8 * + @
                let bi in
                    in_loop bi 8 * + @ if
                        b.blocks@ bi IrBlock.[]
                        let t:IrBlock in
                            0 i!
                            while i t.params.len@ u< do r.at@ t.params.data@ i 8 * + @ 8 * + -1 ! 1 i+! end
                            0 i!
                            while i t.insns.len@ u< do
                                t.insns.data@ i 8 * + @ v!
                                r.sums@ r.n@ IrSum.[]
                                let m:IrSum in v m.value! bi m.block! r v ir_sum_fixed? m.fixed! end
                                1 r.n+!
                                r.at@ v 8 * + r.n@ !
                                1 i+!
                            end
                        end
                    end
                end
                1 oi+!
            end
            r.n@ i!
            while i 0 > do
                -1 i+!
                r.sums@ i IrSum.[]
                let m:IrSum in
                    b.values.data@ m.value@ IrValue.[]
                    let x:IrValue in
                        x.kind@ 17 >= x.kind@ 20 <= and if x.a@
                        elif x.kind@ 3 == m r ir_sum_address? and if b x.b@ 0 ir_is_const if x.a@ else -1 end
                        else -1 end v!
                        v r ir_sum_in? if
                            r.sums@ r.at@ v 8 * + @ 1 - IrSum.[] IrSum.addr.addr 1 +!
                        end
                    end
                end
            end
        end
    end
end

[*, r:IrSumLoop, d:IrDom | in_loop:ptr] -> [*]
word ir_sums_forget
    0 0
    let r:IrSumLoop d:IrDom in_loop oi i in
        while oi d.order.len@ u< do
            d.order.data@ oi 8 * + @
            let bi in
                in_loop bi 8 * + @ if
                    r.b@ IrBuilder.blocks@ bi IrBlock.[]
                    let t:IrBlock in
                        0 i!
                        while i t.params.len@ u< do r.at@ t.params.data@ i 8 * + @ 8 * + 0 ! 1 i+! end
                    end
                end
            end
            1 oi+!
        end
        r.n@ for r.at@ r.sums@ r@ 1 - IrSum.[] IrSum.value@ 8 * + 0 ! end
    end
end

[* | b:IrBuilder] -> [*]
word ir_fold_addresses
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0
    let b:IrBuilder uses addr_uses oi blk:IrBlock i v:IrValue oi_2 blk_2:IrBlock i_2 v_2 val:IrValue addr base index scale disp guard x:IrValue other x_2:IrValue p q xi p_2 q_2 xi_2 guard_2 bx:IrValue other_2 guard_3 ixv:IrValue other_3 label_ in 0 0 0 let k ix sx in
        b ir_use_counts uses!
        b.values.len@ 1 + 8 ir_calloc addr_uses!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            0 i!
            while i blk.insns.len@ u< do
                b.values.data@ blk.insns.data@ i 3 shl + @ IrValue.[] v!
                v.kind@ 17 == or-if v.kind@ 18 == end or-if v.kind@ 19 == end or-if v.kind@ 20 == end and-if v.a@ 0 >= end if
                    addr_uses v.a@ 3 shl + dup @ 1 + !
                end
                1 i+!
            end
            1 oi+!
        end
        0 oi_2!
        while oi_2 b.order.len@ u< do
            b.blocks@ b.order.data@ oi_2 3 shl + @ IrBlock.[] blk_2!
            0 i_2!
            while i_2 blk_2.insns.len@ u< do
                blk_2.insns.data@ i_2 3 shl + @ v_2!
                b.values.data@ v_2 IrValue.[] val!
                val.kind@ 17 != and-if val.kind@ 18 != end and-if val.kind@ 19 != end and-if val.kind@ 20 != end if
                    1 i_2+! continue
                end
                val.a@ addr!
                addr base!
                -1 index!
                1 scale!
                0 disp!
                0 k!
                0 guard!
                while guard 4 < do
                    b.values.data@ base IrValue.[] x!
                    x.kind@ 3 != if 1 elif uses base 3 shl + @ 1 != if uses base 3 shl + @ addr_uses base 3 shl + @ != else 0 end if
                        break
                    end
                    0 other!
                    b x.b@ &k ir_is_const if
                        x.a@ other!
                    else
                        b x.a@ &k ir_is_const if
                            x.b@ other!
                        else
                            break
                        end
                    end
                    disp k + sc_imm32 not if
                        break
                    end
                    k disp+!
                    uses base 3 shl + @ 1 == if
                        b base ir_kill
                    else
                        uses base 3 shl + dup @ 1 - !
                        addr_uses base 3 shl + dup @ 1 - !
                        uses other 3 shl + dup @ 1 + !
                        addr_uses other 3 shl + dup @ 1 + !
                    end
                    other base!
                    1 guard+!
                end
                b.values.data@ base IrValue.[] x_2!
                0 ix!
                0 sx!
                x_2.kind@ 3 == and-if uses base 3 shl + @ 1 > end and-if uses base 3 shl + @ addr_uses base 3 shl + @ == end and-if b x_2.a@ 0 ir_is_const not end and-if b x_2.b@ 0 ir_is_const not end if
                    x_2.a@ p!
                    x_2.b@ q!
                    base xi!
                    b q &ix &sx ir_scaled if
                        ix index!
                        sx scale!
                        p base!
                    else
                        b p &ix &sx ir_scaled if
                            ix index!
                            sx scale!
                            q base!
                        else
                            q index!
                            p base!
                        end
                    end
                    uses xi 3 shl + dup @ 1 - !
                    addr_uses xi 3 shl + dup @ 1 - !
                    uses base 3 shl + dup @ 1 + !
                    uses index 3 shl + dup @ 1 + !
                else
                    x_2.kind@ 3 == and-if uses base 3 shl + @ 1 == end and-if b x_2.a@ 0 ir_is_const not end and-if b x_2.b@ 0 ir_is_const not end if
                        x_2.a@ p_2!
                        x_2.b@ q_2!
                        base xi_2!
                        b q_2 &ix &sx ir_scaled if
                            ix index!
                            sx scale!
                            p_2 base!
                            uses q_2 3 shl + dup @ 1 - dup rot swap ! 0 == if
                                b q_2 ir_kill
                            else
                                uses ix 3 shl + dup @ 1 + !
                            end
                        else
                            b p_2 &ix &sx ir_scaled if
                                ix index!
                                sx scale!
                                q_2 base!
                                uses p_2 3 shl + dup @ 1 - dup rot swap ! 0 == if
                                    b p_2 ir_kill
                                else
                                    uses ix 3 shl + dup @ 1 + !
                                end
                            else
                                q_2 index!
                                p_2 base!
                            end
                        end
                        uses xi_2 3 shl + dup @ 1 - !
                        b xi_2 ir_kill
                        0 guard_2!
                        while guard_2 4 < do
                            b.values.data@ base IrValue.[] bx!
                            bx.kind@ 3 != if
                                break
                            end
                            0 other_2!
                            b bx.b@ &k ir_is_const if
                                bx.a@ other_2!
                            else
                                b bx.a@ &k ir_is_const if
                                    bx.b@ other_2!
                                else
                                    break
                                end
                            end
                            disp k + sc_imm32 not if
                                break
                            end
                            k disp+!
                            uses base 3 shl + dup @ 1 - dup rot swap ! 0 == if
                                b base ir_kill
                            else
                                uses other_2 3 shl + dup @ 1 + !
                            end
                            other_2 base!
                            1 guard_2+!
                        end
                    else
                        b base &ix &sx ir_scaled if
                            ix index!
                            sx scale!
                            uses base 3 shl + dup @ 1 - dup rot swap ! 0 == if
                                b base ir_kill
                            else
                                uses ix 3 shl + dup @ 1 + !
                            end
                            -1 base!
                        end
                    end
                end
                0 guard_3!
                while index 0 >= and-if guard_3 4 < end do
                    b.values.data@ index IrValue.[] ixv!
                    ixv.kind@ 3 != or-if uses index 3 shl + @ 1 != end if
                        break
                    end
                    0 other_3!
                    b ixv.b@ &k ir_is_const if
                        ixv.a@ other_3!
                    else
                        b ixv.a@ &k ir_is_const if
                            ixv.b@ other_3!
                        else
                            break
                        end
                    end
                    k sc_imm32 not or-if disp k scale * + sc_imm32 not end if
                        break
                    end
                    k scale * disp+!
                    b index ir_kill
                    other_3 index!
                    1 guard_3+!
                end
                base 0 >= and-if index 0 >= end and-if b base &k ir_is_const 0 != end and-if disp k + sc_imm32 0 != end if
                    k disp+!
                    -1 base!
                end
                0 label_!
                base 0 >= and-if index 0 < end and-if b.values.data@ base IrValue.[] IrValue.kind@ 21 == end if
                    b.values.data@ base IrValue.[] IrValue.label@ label_!
                    uses base 3 shl + dup @ 1 - dup rot swap ! 0 == if
                        b base ir_kill
                    end
                    -1 base!
                end
                base 0 >= and-if b.values.data@ base IrValue.[] IrValue.kind@ 38 == end and-if disp 8 b.values.data@ base IrValue.[] IrValue.k@ * + sc_imm32 0 != end if
                    g_ir_frame_label label_!
                    8 b.values.data@ base IrValue.[] IrValue.k@ * disp+!
                    uses base 3 shl + dup @ 1 - dup rot swap ! 0 == if
                        b base ir_kill
                    end
                    -1 base!
                end
                b.values.data@ v_2 IrValue.[] val!
                label_ val.label!
                base val.a!
                index val.c!
                scale val.scale!
                disp val.disp!
                1 i_2+!
            end
            1 oi_2+!
        end
        uses c-free
        addr_uses c-free
    end end
end
wrapping

[* | b:IrBuilder] -> [*]
word ir_sink_counts
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0
    let b:IrBuilder oi bi t:IrBlock x xv:IrValue i pos ok any j u:IrValue mem la lc nd a j_2 u_2:IrValue in 0 let k in
        0 oi!
        while oi b.order.len@ u< do
            b.order.data@ oi 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] t!
            t.term@ 2 != or-if t.cond@ 0 < end if
                1 oi+! continue
            end
            t.cond@ x!
            b.values.data@ x IrValue.[] xv!
            xv.block@ bi != or-if xv.kind@ 3 != end if
                1 oi+! continue
            end
            0 k!
            0 i!
            b xv.b@ &k ir_is_const if
                xv.a@ i!
            else
                b xv.a@ &k ir_is_const if
                    xv.b@ i!
                else
                    1 oi+! continue
                end
            end
            i 0 < or-if b i 0 ir_is_const 0 != end or-if k sc_imm32 not end if
                1 oi+! continue
            end
            0 pos!
            while pos t.insns.len@ u< and-if t.insns.data@ pos 3 shl + @ x != end do
                1 pos+!
            end
            pos 1 + t.insns.len@ u>= if
                1 oi+! continue
            end
            1 ok!
            0 any!
            pos 1 + j!
            while j t.insns.len@ u< and-if ok 0 != end do
                b.values.data@ t.insns.data@ j 3 shl + @ IrValue.[] u!
                u.kind@ 17 == or-if u.kind@ 18 == end or-if u.kind@ 19 == end or-if u.kind@ 20 == end mem!
                u.a@ x == la!
                u.c@ x == lc!
                mem if
                    u.kind@ 19 == or-if u.kind@ 20 == end and-if u.b@ x == end if
                        0 ok!
                    end
                    u.disp@ la if k else 0 end + lc if k u.scale@ if u.scale@ else 1 end * else 0 end + nd!
                    la or-if lc 0 != end and-if nd sc_imm32 not end if
                        0 ok!
                    end
                    any la or-if lc 0 != end bor 0 != any!
                    1 j+! continue
                end
                la or-if lc 0 != end or-if u.b@ x == end if
                    0 ok!
                end
                0 a!
                while a u.nargs@ < do
                    a u.args@[] x == if
                        0 ok!
                    end
                    1 a+!
                end
                1 j+!
            end
            ok not or-if any not end if
                1 oi+! continue
            end
            pos 1 + j_2!
            while j_2 t.insns.len@ u< do
                b.values.data@ t.insns.data@ j_2 3 shl + @ IrValue.[] u_2!
                u_2.kind@ 17 != and-if u_2.kind@ 18 != end and-if u_2.kind@ 19 != end and-if u_2.kind@ 20 != end if
                    1 j_2+! continue
                end
                u_2.a@ x == if
                    i u_2.a!
                    k u_2.disp+!
                end
                u_2.c@ x == if
                    i u_2.c!
                    k u_2.scale@ if u_2.scale@ else 1 end * u_2.disp+!
                end
                1 j_2+!
            end
            t.insns.data@ pos 3 shl + t.insns.data@ pos 1 + 3 shl + t.insns.len@ pos - 1 - 8 * c-memmove drop
            t.insns.data@ t.insns.len@ 1 - 3 shl + x !
            1 oi+!
        end
    end end
end

struct IrSinkColdFrame
    field d IrDom
end

# The block both are in or below, in the tree of dominators.
[*, d:IrDom, x:int | y:int] -> [* | block:int]
word ir_dom_meet
    let d:IrDom x y in
        while x y != do
            while d.rpo@ x 3 shl + @ d.rpo@ y 3 shl + @ > do d.idom@ x 3 shl + @ x! end
            while d.rpo@ y 3 shl + @ d.rpo@ x 3 shl + @ > do d.idom@ y 3 shl + @ y! end
        end
        x
    end
end

# v is read in the block bi: at[v] is the block all its readers are in or below.
[*, d:IrDom, at:ptr, bi:int | v:int] -> [*]
word ir_sink_read
    let d:IrDom at bi v in
        v 0 < if ret end
        at v 3 shl + @ let x in at v 3 shl + x 0 < if bi else d x bi ir_dom_meet end ! end
    end
end

# The value is one a register holds: it is there, and no constant.
[*, b:IrBuilder | v:int] -> [* | bool]
word ir_sink_reg? let b:IrBuilder v in v 0 >= and-if b.values.data@ v IrValue.[] IrValue.kind@ 0 != end end end

# A value only one side of a branch reads is made there, and not on the way both go.  It
# changes nothing and cannot fail; a load goes to the block right behind, past no write.
# (From the last block to the first, and so in each: a value's readers are where they
# stay when it is looked at.  A constant has no place: others may read it where it stands.)
[* | b:IrBuilder] -> [*]
word ir_sink_cold
    0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder at oi bi t:IrBlock i v x:IrValue writes to c moved fr:IrSinkColdFrame in
        cstk @ fr! cstk fr IrSinkColdFrame.size + !
        b fr.d.addr ir_dominators
        b.values.len@ 1 + 8 * c-xmalloc at!
        at 255 b.values.len@ 1 + 8 * c-memset drop
        fr.d.order.len@ oi!
        while oi 0 u> do
            -1 oi+!
            fr.d.order.data@ oi 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] t!
            t.term@ 2 == if fr.d.addr at bi t.cond@ ir_sink_read end
            t.term@ 1 == or-if t.term@ 2 == end if
                t.then_e.args.len@ for j in fr.d.addr at bi t.then_e.args.data@ j 3 shl + @ ir_sink_read end
            end
            t.term@ 2 == if
                t.else_e.args.len@ for j in fr.d.addr at bi t.else_e.args.data@ j 3 shl + @ ir_sink_read end
            end
            t.ret_vals.len@ for j in fr.d.addr at bi t.ret_vals.data@ j 3 shl + @ ir_sink_read end
            0 writes! 0 moved!
            t.insns.len@ i!
            while i 0 u> do
                -1 i+!
                t.insns.data@ i 3 shl + @ v!
                b.values.data@ v IrValue.[] x!
                bi to!
                t.term@ 2 == and-if at v 3 shl + @ dup 0 >= swap bi != and end and-if x.vec@ 0 == end and-if x.kind@ 0 != end if
                    x.kind@ 17 == x.kind@ 18 == or let load in
                        x ir_speculable or-if load and-if writes 0 == end end
                        # (two registers kept for it in place of one: as it was)
                        and-if b x.a@ ir_sink_reg? b x.b@ ir_sink_reg? + b x.c@ ir_sink_reg? + 2 < end if
                            # (each block on the way has one way in: no loop's start)
                            at v 3 shl + @ c!
                            while c bi != do
                                fr.d.preds@ c IntVec.[] IntVec.len@ 1 == and-if load not or-if fr.d.idom@ c 3 shl + @ bi == end end if
                                    to bi == if c to! end
                                else bi to! end
                                fr.d.idom@ c 3 shl + @ let up in
                                    up c == if bi to! break end
                                    up c!
                                end
                            end
                        end
                    end
                end
                to bi != if
                    1 moved+!
                    t.insns.data@ i 3 shl + -1 !
                    b.blocks@ to IrBlock.[] let s:IrBlock in
                        s.insns.addr v vec-push
                        s.insns.data@ 8 + s.insns.data@ s.insns.len@ 1 - 8 * memmove
                        s.insns.data@ v !
                    end
                    to x.block!
                elif x.kind@ ir_writes_memory if 1 writes! end
                fr.d.addr at to x.a@ ir_sink_read
                fr.d.addr at to x.b@ ir_sink_read
                fr.d.addr at to x.c@ ir_sink_read
                x.nargs@ for j in fr.d.addr at to j x.args@[] ir_sink_read end
            end
            moved if
                0 i!
                t.insns.len@ for j in
                    t.insns.data@ j 3 shl + @ v!
                    v 0 >= if t.insns.data@ i 3 shl + v ! 1 i+! end
                end
                i t.insns.len!
            end
        end
        at c-free
        b fr.d.addr ir_dom_free
        cstk fr !
    end
end
