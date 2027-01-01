# Instructions that do the work of several, and where the jumps and lines go.

[*, IrValue | u:int] -> [* | r:bool]
word ir_value_reads
    0
    let x:IrValue u i in
        x.a@ u == or-if x.b@ u == end or-if x.c@ u == end if
            1 ret
        end
        0 i!
        while i x.nargs@ < do
            i x.args@[] u == if
                1 ret
            end
            1 i+!
        end
        0 ret
    end
end

[*, L:IrLower, blk:IrBlock, from:int | u:int] -> [* | r:bool]
word ir_read_before_reload
    0 0 0
    let L:IrLower blk:IrBlock from u b:IrBuilder j x:IrValue in
        L.b@ b!
        from j!
        while j blk.insns.len@ u< do
            b.values.data@ blk.insns.data@ j 3 shl + @ IrValue.[] x!
            x u ir_value_reads if
                1 ret
            end
            blk.insns.data@ j 3 shl + @ L.tail_call@ == if
                1 ret
            end
            x.kind@ 30 == and-if x ir_clobbers ir_all_regs == end if
                0 ret
            end
            x.kind@ 36 == and-if 129 1 L.loc@ u 3 shl + @ shl band not end if
                0 ret
            end
            x.kind@ 30 == or-if x.kind@ 34 == end and-if x ir_clobbers 1 L.loc@ u 3 shl + @ shl band 0 != end if
                0 ret
            end
            1 j+!
        end
        1 ret
    end
end

[*, L:IrLower, v:int | pos:int] -> [* | r:bool]
word ir_dies_at
    0 0
    let L:IrLower v pos r:IntVec k in
        L.ranges@ v IntVec.[] r!
        0 k!
        while k r.len@ u< do
            r.data@ k 3 shl + @ pos <= and-if r.data@ k 1 + 3 shl + @ pos >= end if
                r.data@ k 1 + 3 shl + @ pos == ret
            end
            2 k+!
        end
        0 ret
    end
end

[* | L:IrLower] -> [*]
word ir_find_slot_ops
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower b:IrBuilder rax oi blk:IrBlock i c cv:IrValue y clash j r rv:IrValue w wv:IrValue x in
        L.b@ b!
        ir_res_regs @ rax!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            0 i!
            while i blk.insns.len@ u< do
                blk.insns.data@ i 3 shl + @ c!
                b.values.data@ c IrValue.[] cv!
                cv.kind@ 36 != or-if cv ir_xmm_mask 256 band 0 != end if
                    1 i+! continue
                end
                -1 y!
                0 clash!
                i 1 + j!
                while j blk.insns.len@ u< do
                    blk.insns.data@ j 3 shl + @ r!
                    b.values.data@ r IrValue.[] rv!
                    rv.kind@ 0 == if
                        1 j+! continue
                    end
                    rv.kind@ 37 != or-if rv.disp@ c != end if
                        break
                    end
                    rv.k@ 0 == if
                        r y!
                    else
                        L r ir_has_loc and-if L.loc@ r 3 shl + @ rax == end if
                            1 clash!
                        end
                    end
                    1 j+!
                end
                y 0 < or-if clash 0 != end or-if j blk.insns.len@ u>= end or-if L.uses@ y 3 shl + @ 1 != end if
                    1 i+! continue
                end
                blk.insns.data@ j 3 shl + @ w!
                b.values.data@ w IrValue.[] wv!
                wv.kind@ 3 != and-if wv.kind@ 4 != end and-if wv.kind@ 6 != end and-if wv.kind@ 7 != end and-if wv.kind@ 8 != end and-if wv.kind@ 5 != end if
                    1 i+! continue
                end
                wv.a@ y != and-if wv.b@ y != end or-if wv.a@ wv.b@ == end if
                    1 i+! continue
                end
                wv.a@ y == if wv.b@ else wv.a@ end x!
                x 0 < or-if b x 0 ir_is_const 0 != end or-if L.saved@ x 3 shl + @ not end or-if L x ir_has_loc not end or-if L.loc@ x 3 shl + @ 100 >= end if
                    1 i+! continue
                end
                cv ir_clobbers 1 L.loc@ x 3 shl + @ shl band not if
                    1 i+! continue
                end
                L w ir_has_loc not or-if L.loc@ w 3 shl + @ rax != end or-if L.rmw@ w 3 shl + @ 0 != end or-if L.lea@ w 3 shl + @ 0 != end or-if L.ldop@ w 3 shl + @ 0 != end if
                    1 i+! continue
                end
                blk.term@ 2 == and-if blk.cond@ w == end if
                    1 i+! continue
                end
                L x L.start@ w 3 shl + @ ir_dies_at not if
                    1 i+! continue
                end
                L.slot_op@ w 3 shl + x 1 + !
                L.no_reload@ c 3 shl + x 1 + !
                L.res_in_place@ y 3 shl + 1 !
                1 i+!
            end
            1 oi+!
        end
    end
end

[*, L:IrLower | v:int] -> [*]
word ir_save
    let L:IrLower v in
        L.saved@ v 3 shl + @ and-if L.late@ v 3 shl + @ not end and-if L v ir_has_loc 0 != end and-if L.loc@ v 3 shl + @ 100 < end if
            L L.saved@ v 3 shl + @ 99 + L.loc@ v 3 shl + @ v ir_simd_move
        end
    end
end

[* | L:IrLower] -> [*]
word ir_find_rmw
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower b:IrBuilder oi blk:IrBlock i st s:IrValue w wv:IrValue ld side x xv:IrValue j clear u in
        L.b@ b!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            0 i!
            while i blk.insns.len@ u< do
                blk.insns.data@ i 3 shl + @ st!
                b.values.data@ st IrValue.[] s!
                s.kind@ 19 != and-if s.kind@ 20 != end if
                    1 i+! continue
                end
                s.b@ w!
                w 0 < or-if L.uses@ w 3 shl + @ 1 != end if
                    1 i+! continue
                end
                b.values.data@ w IrValue.[] wv!
                wv.kind@ 3 != and-if wv.kind@ 4 != end and-if wv.kind@ 6 != end and-if wv.kind@ 7 != end and-if wv.kind@ 8 != end if
                    1 i+! continue
                end
                wv.a@ wv.b@ == if
                    1 i+! continue
                end
                -1 ld!
                0 side!
                while side 2 < and-if ld 0 < end do
                    side if wv.b@ else wv.a@ end x!
                    x 0 < if 1 elif side if wv.kind@ 4 == else 0 end or-if L.uses@ x 3 shl + @ 1 != end if
                        1 side+! continue
                    end
                    b.values.data@ x IrValue.[] xv!
                    xv.kind@ s.kind@ 19 == if 17 else 18 end != or-if xv.block@ s.block@ != end or-if xv.k@ 6 band s.k@ != end if
                        1 side+! continue
                    end
                    xv.a@ s.a@ != or-if xv.c@ s.c@ != end or-if xv.disp@ s.disp@ != end if 1 elif s.c@ 0 >= if xv.scale@ s.scale@ != else 0 end if
                        1 side+! continue
                    end
                    xv.label@ 0 == s.label@ 0 == != if 1 elif s.label@ if xv.label@ s.label@ c-strcmp 0 != else 0 end if
                        1 side+! continue
                    end
                    x ld!
                    1 side+!
                end
                ld 0 < if
                    1 i+! continue
                end
                s.a@ 0 >= and-if L s.a@ ir_has_loc not or-if L.loc@ s.a@ 3 shl + @ 100 >= end end if
                    1 i+! continue
                end
                s.c@ 0 >= and-if L s.c@ ir_has_loc not or-if L.loc@ s.c@ 3 shl + @ 100 >= end end if
                    1 i+! continue
                end
                i j!
                0 clear!
                while j 0 u> do
                    blk.insns.data@ -1 j+! j 3 shl + @ u!
                    u ld == if
                        1 clear!
                        break
                    end
                    b.values.data@ u IrValue.[] IrValue.kind@ ir_writes_memory if
                        break
                    end
                end
                # (the other operand is read at the store then: nothing between
                # its operation and the store takes its register)
                wv.a@ ld == if wv.b@ else wv.a@ end x!
                clear and-if L x ir_has_loc end if
                    i j!
                    while j 0 u> and-if clear end do
                        blk.insns.data@ -1 j+! j 3 shl + @ u!
                        u w == if break end
                        L u ir_has_loc and-if L.loc@ u 3 shl + @ dup L.loc@ x 3 shl + @ == swap 100 < L.saved@ u 3 shl + @ 99 + L.loc@ x 3 shl + @ == band or end if 0 clear! end
                        L.loc@ x 3 shl + @ 10 < if b.values.data@ u IrValue.[] ir_clobbers 1 L.loc@ x 3 shl + @ shl band if 0 clear! end end
                    end
                end
                clear not if
                    1 i+! continue
                end
                L.rmw@ ld 3 shl + -1 !
                L.rmw@ w 3 shl + -1 !
                L.rmw@ st 3 shl + w 1 + !
                1 i+!
            end
            1 oi+!
        end
    end
end

# The or or bxor v, the at-th of blk, a rotation left (lea of v: the shift left;
# both shifts are only its, and nothing but constants is between the three, so
# what they shift is where it was at the first of them).
[*, L:IrLower, v:int, at:int | blk:IrBlock] -> [*]
word ir_find_rol
    0 0 0 0 0
    let L:IrLower v at blk:IrBlock b:IrBuilder l r u left in 0 0 let k n in
        L.b@ b!
        b.values.data@ v IrValue.[] IrValue.a@ l!
        b.values.data@ v IrValue.[] IrValue.b@ r!
        l 0 < r 0 < or l r == or if ret end
        L.uses@ l 3 shl + @ 1 != L.uses@ r 3 shl + @ 1 != or if ret end
        b.values.data@ l IrValue.[] IrValue.kind@ 9 != if l r l! r! end
        b.values.data@ l IrValue.[] IrValue.kind@ 9 != b.values.data@ r IrValue.[] IrValue.kind@ 10 != or if ret end
        b.values.data@ l IrValue.[] IrValue.a@ left!
        left 0 < or-if left b.values.data@ r IrValue.[] IrValue.a@ != end if ret end
        b left 0 ir_is_const L left ir_has_loc not or if ret end
        b b.values.data@ l IrValue.[] IrValue.b@ &k ir_is_const not if ret end
        b b.values.data@ r IrValue.[] IrValue.b@ &n ir_is_const not if ret end
        k 1 < k 63 > or k n + 64 != or if ret end
        0
        while dup 2 < do
            -1 at+!
            at 0 < if drop ret end
            blk.insns.data@ at 3 shl + @ u!
            u l == u r == or if 1 +
            elif b.values.data@ u IrValue.[] IrValue.kind@ 0 != if drop ret end
        end
        drop
        L.lea@ l 3 shl + @ L.lea@ r 3 shl + @ bor if ret end
        L.lea@ l 3 shl + -1 !
        L.lea@ r 3 shl + -1 !
        L.lea@ v 3 shl + l 1 + !
    end end
end

# A shift left and one back right by 32, 48 or 56, next to each other, made one
# extension of the low part, and a value's two shifts whose bits an or (or a
# bxor) puts together, by k and 64 - k, made one rotation: lea holds them, as
# ir_find_lea's.
[* | L:IrLower] -> [*]
word ir_find_ext
    0 0 0 0 0 0 0 0 0
    let L:IrLower b:IrBuilder oi blk:IrBlock i v a:IrValue m mv:IrValue j in 0 0 let k n in
        L.b@ b!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            1 i!
            while i blk.insns.len@ u< do
                blk.insns.data@ i 3 shl + @ v!
                1 i+!
                b.values.data@ v IrValue.[] a!
                a.kind@ 7 == a.kind@ 8 == or if L v i 1 - blk ir_find_rol continue end
                a.kind@ 10 != a.kind@ 11 != and if continue end
                a.a@ m!
                b a.b@ &k ir_is_const not if continue end
                k 32 != k 48 != and k 56 != and if continue end
                m 0 < or-if L.uses@ m 3 shl + @ 1 != end if continue end
                b.values.data@ m IrValue.[] mv!
                mv.kind@ 9 != if continue end
                b mv.b@ &n ir_is_const if n k != else 1 end if continue end
                mv.a@ 0 < or-if b mv.a@ 0 ir_is_const L mv.a@ ir_has_loc not or end if continue end
                # (only constants between)
                i 2 - j!
                while j 0 > and-if b.values.data@ blk.insns.data@ j 3 shl + @ IrValue.[] IrValue.kind@ 0 == end do -1 j+! end
                blk.insns.data@ j 3 shl + @ m != if continue end
                L.lea@ m 3 shl + -1 !
                L.lea@ v 3 shl + m 1 + !
            end
            1 oi+!
        end
    end end
end

[* | L:IrLower] -> [*]
word ir_find_lea
    0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower b:IrBuilder oi blk:IrBlock i v a:IrValue mul mv:IrValue x j next u in 0 0 let k m in
        L.b@ b!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            1 i!
            while i blk.insns.len@ u< do
                blk.insns.data@ i 3 shl + @ v!
                b.values.data@ v IrValue.[] a!
                0 k!
                0 m!
                a.kind@ 3 != or-if a.a@ 0 < end or-if a.b@ 0 < end if
                    1 i+! continue
                end
                b a.b@ &k ir_is_const if a.a@ elif b a.a@ &k ir_is_const if a.b@ else -1 end mul!
                mul 0 < or-if k ir_imm32 not end or-if L.uses@ mul 3 shl + @ 1 != end if
                    1 i+! continue
                end
                b.values.data@ mul IrValue.[] mv!
                mv.kind@ 5 != and-if mv.kind@ 9 != end or-if mv.a@ 0 < end or-if mv.b@ 0 < end if
                    1 i+! continue
                end
                0 x!
                mv.kind@ 9 == if
                    b mv.b@ &m ir_is_const and-if m 1 >= end and-if m 3 <= end if mv.a@ else -1 end x!
                    x 0 >= if 1 m shl else 0 end m!
                else
                    b mv.b@ &m ir_is_const if mv.a@ elif b mv.a@ &m ir_is_const if mv.b@ else -1 end x!
                end
                x 0 < or-if m 2 != and-if m 3 != end and-if m 4 != end and-if m 5 != end and-if m 8 != end and-if m 9 != end end or-if b x 0 ir_is_const 0 != end if
                    1 i+! continue
                end
                L x ir_has_loc not or-if L.loc@ x 3 shl + @ 100 >= end if
                    1 i+! continue
                end
                i j!
                0 next!
                while j 0 u> do
                    blk.insns.data@ -1 j+! j 3 shl + @ u!
                    u mul == if
                        1 next!
                        break
                    end
                    b.values.data@ u IrValue.[] IrValue.kind@ 0 != if
                        break
                    end
                end
                next not if
                    1 i+! continue
                end
                L.lea@ mul 3 shl + -1 !
                L.lea@ v 3 shl + mul 1 + !
                1 i+!
            end
            1 oi+!
        end
    end end
end

# The i-th instruction of the block, a compare whose result is a value: one of
# its operands is loaded just before it, for it alone, by registers: it reads
# the memory itself.
[*, L:IrLower, blk:IrBlock | i:int] -> [*]
word ir_cmp_ldop
    let L:IrLower blk:IrBlock i in
        blk.insns.data@ i 8 * + @
        let v in
            # (a branch on it alone: ir_fused_load)
            v blk.cond@ == L v ir_has_loc not or if ret end
            L.b@ IrBuilder.values.data@
            let vals in
                vals v IrValue.[]
                let c:IrValue in
                    c.kind@ 16 != c.a@ c.b@ == or if ret end
                    begin
                        i 0 == if ret end
                        -1 i+!
                        vals blk.insns.data@ i 8 * + @ IrValue.[] IrValue.kind@ 0 != if break end
                    again
                    blk.insns.data@ i 8 * + @
                    let u in
                        u c.a@ == u c.b@ == or L.uses@ u 8 * + @ 1 == and L u ir_has_loc and not if ret end
                        L.loc@ u 8 * + @ dup 0 < swap 100 >= or if ret end
                        L.rmw@ u 8 * + @ L.lea@ u 8 * + @ bor L.ldop@ u 8 * + @ bor if ret end
                        u c.a@ == if c.b@ else c.a@ end
                        let other in
                            vals u IrValue.[]
                            let ld:IrValue in
                                ld.kind@ 18 == if L u c other ir_fuses_part? not if ret end
                                elif ld.kind@ 17 != if ret end
                                L ld.a@ ir_reg_or_none? L ld.c@ ir_reg_or_none? and not if ret end
                                L.b@ other 0 ir_is_const not if L other ir_has_loc not if ret end end
                            end
                        end
                        L.ldop@ v 8 * + u 1 + !
                        L.ldop@ u 8 * + -1 !
                    end
                end
            end
        end
    end
end

# No value (-1), or one in a register.
[*, L:IrLower | v:int] -> [* | bool]
word ir_reg_or_none?
    let L:IrLower v in
        v 0 < if 1 ret end
        L v ir_has_loc not if 0 ret end
        L.loc@ v 8 * + @ dup 0 >= swap 100 < and
    end
end

[* | L:IrLower] -> [*]
word ir_find_ldop
    0 0 0 0 0 0 0 0 0 0 0 0 0
    let L:IrLower b:IrBuilder oi blk:IrBlock i v op:IrValue j prev u ld:IrValue other d in_d in 0 let m in
        L.b@ b!
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            1 i!
            while i blk.insns.len@ u< do
                blk.insns.data@ i 3 shl + @ v!
                b.values.data@ v IrValue.[] op!
                op.kind@ 16 == if "ir_cmp_loads" drop ir_pass_off not if L blk i ir_cmp_ldop end end
                op.kind@ 3 != and-if op.kind@ 4 != end and-if op.kind@ 6 != end and-if op.kind@ 7 != end and-if op.kind@ 8 != end and-if op.kind@ 5 != end if
                    1 i+! continue
                end
                op.a@ 0 < or-if op.b@ 0 < end or-if L.lea@ v 3 shl + @ 0 != end or-if L.rmw@ v 3 shl + @ 0 != end or-if L v ir_has_loc not end or-if L.loc@ v 3 shl + @ 100 >= end if
                    1 i+! continue
                end
                i j!
                -1 prev!
                while j 0 u> do
                    blk.insns.data@ -1 j+! j 3 shl + @ u!
                    b.values.data@ u IrValue.[] IrValue.kind@ 0 != if
                        u prev!
                        break
                    end
                end
                prev 0 < if 1 elif prev op.b@ != if prev op.a@ != or-if op.kind@ 4 == end else 0 end or-if op.a@ op.b@ == end if
                    1 i+! continue
                end
                b.values.data@ prev IrValue.[] ld!
                ld.kind@ 17 != or-if L.uses@ prev 3 shl + @ 1 != end or-if L.rmw@ prev 3 shl + @ 0 != end or-if L.lea@ prev 3 shl + @ 0 != end if
                    1 i+! continue
                end
                ld.a@ 0 >= and-if L ld.a@ ir_has_loc not or-if L.loc@ ld.a@ 3 shl + @ 100 >= end end if 1 elif ld.c@ 0 >= if L ld.c@ ir_has_loc not or-if L.loc@ ld.c@ 3 shl + @ 100 >= end else 0 end if
                    1 i+! continue
                end
                prev op.b@ == if op.a@ else op.b@ end other!
                L.loc@ v 3 shl + @ d!
                0 m!
                b other 0 ir_is_const not and-if L other ir_has_loc 0 != end and-if L.loc@ other 3 shl + @ d == end in_d!
                op.kind@ 5 == and-if b other &m ir_is_const 0 != end and-if m ir_imm32 0 != end if
                    1 in_d!
                end
                in_d not and-if ld.a@ 0 >= and-if L.loc@ ld.a@ 3 shl + @ d == end if 1 elif ld.c@ 0 >= if L.loc@ ld.c@ 3 shl + @ d == else 0 end end if
                    1 i+! continue
                end
                L.ldop@ v 3 shl + prev 1 + !
                L.ldop@ prev 3 shl + -1 !
                1 i+!
            end
            1 oi+!
        end
    end end
end

# The load v of 1, 2 or 4 bytes with zeros above them can be read by its
# test c itself: the other operand is a number those bytes can hold.  (A
# word's only when it is a byte long: an immediate word is slow to decode.)
[*, L:IrLower, v:int, c:IrValue | other:int] -> [* | bool]
word ir_fuses_part?
    let L:IrLower v c:IrValue other in 0 let k in
        L.b@ IrBuilder.values.data@ v IrValue.[]
        let ld:IrValue in
            ld.k@ 1 band ld.label@ 0 != or if 0 ret end
            L.rmw@ v 8 * + @ L.lea@ v 8 * + @ bor L.ldop@ v 8 * + @ bor if 0 ret end
            L.b@ other &k ir_is_const not if 0 ret end
            c.kind@ 6 == c.k@ 10 < or not if 0 ret end
            k 0 >= k ld ir_mem_size
            dup 1 == if drop 255 elif 2 == if 127 else 0x7fffffff end <= and
        end
    end end
end

[*, L:IrLower | blk:IrBlock] -> [* | r:int]
word ir_fused_load
    0 0 0 0 0
    let L:IrLower blk:IrBlock b:IrBuilder c:IrValue i v ld:IrValue in
        L.b@ b!
        b.values.data@ blk.cond@ IrValue.[] c!
        c.kind@ 39 == if
            -1 ret
        end
        blk.insns.len@ 1 - i!
        while i 0 u> and-if b.values.data@ blk.insns.data@ i 1 - 3 shl + @ IrValue.[] IrValue.kind@ 0 == end do
            -1 i+!
        end
        i 0 == if
            -1 ret
        end
        blk.insns.data@ i 1 - 3 shl + @ v!
        b.values.data@ v IrValue.[] ld!
        ld.kind@ 17 != ld.kind@ 18 != and or-if L.uses@ v 3 shl + @ 1 != end if 1 elif c.a@ v != if c.b@ v != else 0 end or-if c.a@ c.b@ == end if
            -1 ret
        end
        ld.kind@ 18 == if L v c c.a@ v == if c.b@ else c.a@ end ir_fuses_part? not if -1 ret end end
        c.kind@ 6 == and-if c.a@ v != end and-if b c.a@ 0 ir_is_const not end if
            -1 ret
        end
        c.kind@ 6 == and-if c.b@ v != end and-if b c.b@ 0 ir_is_const not end if
            -1 ret
        end
        ld.a@ 0 >= and-if L ld.a@ ir_has_loc not or-if L.loc@ ld.a@ 3 shl + @ 100 >= end end if
            -1 ret
        end
        ld.c@ 0 >= and-if L ld.c@ ir_has_loc not or-if L.loc@ ld.c@ 3 shl + @ 100 >= end end if
            -1 ret
        end
        v ret
    end
end

[*, L:IrLower | blk:IrBlock] -> [* | r:int]
word ir_tested_load
    0 0 0 0
    let L:IrLower blk:IrBlock b:IrBuilder i v ld:IrValue in
        L.b@ b!
        blk.term@ 2 != or-if blk.cond@ 0 < end or-if blk.insns.len@ not end if
            -1 ret
        end
        blk.insns.len@ i!
        while i 0 u> and-if b.values.data@ blk.insns.data@ i 1 - 3 shl + @ IrValue.[] IrValue.kind@ 0 == end do
            -1 i+!
        end
        i 0 == or-if blk.insns.data@ i 1 - 3 shl + @ blk.cond@ != end if
            -1 ret
        end
        blk.cond@ v!
        b.values.data@ v IrValue.[] ld!
        ld.kind@ 17 != and-if ld.kind@ 18 != end or-if L.uses@ v 3 shl + @ 1 != end or-if ld.label@ 0 != end if
            -1 ret
        end
        L.rmw@ v 3 shl + @ or-if L.lea@ v 3 shl + @ 0 != end or-if L.ldop@ v 3 shl + @ 0 != end if
            -1 ret
        end
        ld.a@ 0 >= and-if L ld.a@ ir_has_loc not or-if L.loc@ ld.a@ 3 shl + @ 100 >= end end if
            -1 ret
        end
        ld.c@ 0 >= and-if L ld.c@ ir_has_loc not or-if L.loc@ ld.c@ 3 shl + @ 100 >= end end if
            -1 ret
        end
        v ret
    end
end

struct IrStackCallInLoopFrame
    field succ int 2
end

[* | b:IrBuilder] -> [* | r:bool]
word ir_stack_call_in_loop
    0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder pos oi found oi_2 blk:IrBlock calls i v:IrValue xi x:IrBlock n s fr:IrStackCallInLoopFrame in
        cstk @ fr! cstk fr IrStackCallInLoopFrame.size + !
        b.nblocks@ 1 + 8 ir_calloc pos!
        0 oi!
        while oi b.order.len@ u< do
            pos b.order.data@ oi 3 shl + @ 3 shl + oi sx32 !
            1 oi+!
        end
        0 found!
        0 oi_2!
        while oi_2 b.order.len@ u< and-if found not end do
            b.blocks@ b.order.data@ oi_2 3 shl + @ IrBlock.[] blk!
            0 calls!
            0 i!
            while i blk.insns.len@ u< and-if calls not end do
                b.values.data@ blk.insns.data@ i 3 shl + @ IrValue.[] v!
                v.kind@ 30 == and-if v ir_clobbers 129 band 0 != end calls!
                1 i+!
            end
            0 xi!
            while calls and-if xi b.order.len@ u< end and-if found not end do
                b.blocks@ b.order.data@ xi 3 shl + @ IrBlock.[] x!
                0 n!
                x.term@ 1 == or-if x.term@ 2 == end if
                    fr.succ.addr n 1 n+! 3 shl + x.then_e.target@ !
                end
                x.term@ 2 == if
                    fr.succ.addr n 1 n+! 3 shl + x.else_e.target@ !
                end
                0 s!
                while s n < do
                    pos fr.succ.addr s 3 shl + @ 3 shl + @ xi sx32 <= and-if pos fr.succ.addr s 3 shl + @ 3 shl + @ oi_2 sx32 <= end and-if oi_2 sx32 xi sx32 <= end if
                        1 found!
                    end
                    1 s+!
                end
                1 xi+!
            end
            1 oi_2+!
        end
        pos c-free
        found cstk fr ! ret
    end
end

struct IrFindLateSavesFrame
    field d IrDom
    field heads IntVec
    field calls IntVec
    field cblk IntVec
    field cidx IntVec
    field sites IntVec
end

[* | L:IrLower] -> [*]
word ir_find_late_saves
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0
    let L:IrLower b:IrBuilder nb def v k oi bi t:IrBlock i i_2 body work oi_2 bi_2 t_2:IrBlock e h k_2 in_ nw x j y v_2 ok oi_3 bi_3 t_3:IrBlock pos i_3 x_2:IrValue k_3 covered j_2 sb j_3 fr:IrFindLateSavesFrame in
        cstk @ fr! cstk fr IrFindLateSavesFrame.size + !
        L.b@ b!
        b.nblocks@ nb!
        nb 400 u> if
            cstk fr ! ret
        end
        b fr.d.addr ir_dominators
        L.nvals@ 1 + 8 ir_calloc def!
        0 v!
        while v L.nvals@ < do
            def v 3 shl + -1 !
            1 v+!
        end
        0 k!
        while k b.entry.len@ u< do
            b.entry.data@ k 3 shl + @ 0 >= if
                def b.entry.data@ k 3 shl + @ 3 shl + b.order.data@ @ !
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
        fr.heads.addr vec-init
        0 body!
        nb 1 + 8 ir_calloc work!
        0 oi_2!
        while oi_2 b.order.len@ u< do
            b.order.data@ oi_2 3 shl + @ bi_2!
            b.blocks@ bi_2 IrBlock.[] t_2!
            0 e!
            while e 2 < do
                t_2.term@ 3 == or-if t_2.term@ 0 == end if 1 elif e if t_2.term@ 2 != else 0 end if
                    1 e+! continue
                end
                e if t_2.else_e.target@ else t_2.then_e.target@ end h!
                fr.d.addr h bi_2 ir_dominates not if
                    1 e+! continue
                end
                fr.heads.len@ k_2!
                fr.heads.addr h vec-push
                body k_2 1 + nb * 8 * c-realloc body!
                body not if
                    tx-begin "out of memory\n" tx-append 2 tx-write drop
                    1 c-exit
                end
                body k_2 nb * 3 shl + in_!
                in_ 0 nb 8 * c-memset drop
                in_ h 3 shl + 1 !
                0 nw!
                in_ bi_2 3 shl + @ not if
                    in_ bi_2 3 shl + 1 !
                    work nw 1 nw+! 3 shl + bi_2 !
                end
                while nw do
                    work -1 nw+! nw 3 shl + @ x!
                    0 j!
                    while j fr.d.preds@ x IntVec.[] IntVec.len@ u< do
                        fr.d.preds@ x IntVec.[] IntVec.data@ j 3 shl + @ y!
                        fr.d.rpo@ y 3 shl + @ 0 < or-if in_ y 3 shl + @ 0 != end if
                            1 j+! continue
                        end
                        in_ y 3 shl + 1 !
                        work nw 1 nw+! 3 shl + y !
                        1 j+!
                    end
                end
                1 e+!
            end
            1 oi_2+!
        end
        work c-free
        fr.calls.addr vec-init
        fr.cblk.addr vec-init
        fr.cidx.addr vec-init
        fr.sites.addr vec-init
        0 v_2!
        while v_2 L.nvals@ < do
            L.saved@ v_2 3 shl + @ not or-if L v_2 ir_has_loc not end or-if L.loc@ v_2 3 shl + @ 100 >= end or-if def v_2 3 shl + @ 0 < end if
                1 v_2+! continue
            end
            0 fr.sites.len!
            1 ok!
            0 oi_3!
            while oi_3 b.order.len@ u< and-if ok 0 != end do
                b.order.data@ oi_3 3 shl + @ bi_3!
                b.blocks@ bi_3 IrBlock.[] t_3!
                L.bstart@ bi_3 3 shl + @ 2 + pos!
                0 i_3!
                while i_3 t_3.insns.len@ u< and-if ok 0 != end do
                    b.values.data@ t_3.insns.data@ i_3 3 shl + @ IrValue.[] x_2!
                    x_2.kind@ 30 != and-if x_2.kind@ 36 != end and-if x_2.kind@ 34 != end if
                        1 i_3+! 2 pos+! continue
                    end
                    x_2 ir_clobbers 1 L.loc@ v_2 3 shl + @ shl band not or-if L v_2 pos ir_lives_across not end if
                        1 i_3+! 2 pos+! continue
                    end
                    0 k_3!
                    while k_3 fr.heads.len@ u< and-if ok 0 != end do
                        body k_3 nb * bi_3 + 3 shl + @ and-if body k_3 nb * def v_2 3 shl + @ + 3 shl + @ not end if
                            0 ok!
                        end
                        1 k_3+!
                    end
                    0 covered!
                    0 j_2!
                    while j_2 fr.sites.len@ u< and-if covered not end do
                        fr.cblk.data@ fr.sites.data@ j_2 3 shl + @ 3 shl + @ sb!
                        sb bi_3 == if 1 elif sb bi_3 != if fr.d.addr sb bi_3 ir_dominates 0 != else 0 end covered!
                        1 j_2+!
                    end
                    covered if
                        1 i_3+! 2 pos+! continue
                    end
                    fr.calls.addr t_3.insns.data@ i_3 3 shl + @ vec-push
                    fr.cblk.addr bi_3 vec-push
                    fr.cidx.addr i_3 sx32 vec-push
                    fr.sites.addr fr.calls.len@ sx32 1 - vec-push
                    1 i_3+! 2 pos+!
                end
                1 oi_3+!
            end
            ok not or-if fr.sites.len@ 2 u> end or-if fr.sites.len@ not end if
                fr.calls.len@ fr.sites.len@ - fr.calls.len!
                fr.cblk.len@ fr.sites.len@ - fr.cblk.len!
                fr.cidx.len@ fr.sites.len@ - fr.cidx.len!
                1 v_2+! continue
            end
            L.late@ v_2 3 shl + 1 !
            0 j_3!
            while j_3 fr.sites.len@ u< do
                L.store_before@ fr.calls.data@ fr.sites.data@ j_3 3 shl + @ 3 shl + @ IntVec.[] v_2 vec-push
                1 j_3+!
            end
            1 v_2+!
        end
        fr.sites.addr vec-free
        fr.calls.addr vec-free
        fr.cblk.addr vec-free
        fr.cidx.addr vec-free
        fr.heads.addr vec-free
        body c-free
        def c-free
        b fr.d.addr ir_dom_free
        cstk fr !
    end
end

[* | b:IrBuilder] -> [* | r:bool]
word ir_stack_calls_in_a_row
    0 0 0 0 0
    let b:IrBuilder oi blk:IrBlock calls i v:IrValue in
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
            0 calls!
            0 i!
            while i blk.insns.len@ u< do
                b.values.data@ blk.insns.data@ i 3 shl + @ IrValue.[] v!
                v.kind@ 30 == and-if v ir_clobbers 129 band 0 != end and-if 1 calls+! calls 2 >= end if
                    1 ret
                end
                1 i+!
            end
            1 oi+!
        end
        0 ret
    end
end

# Whether the block h, in the loop written from the at-th block to before the
# end-th, comes round to itself without passing that one's first block (a jump
# back to a place where branches join does not make it a loop).  In a loop of
# more than 64 blocks: 1.
[*, b:IrBuilder, at:int, end:int | h:int] -> [* | bool]
word ir_loops_in?
    0 0 0 0
    let b:IrBuilder at end_ h seen work:ptr n blk:IrBlock in
        end_ at - 64 > if 1 ret end
        b.nblocks@ 1 + 8 ir_calloc seen!
        b.nblocks@ 1 + 8 ir_calloc work!
        # (1: a block of the loop not reached yet)
        end_ at 1 + - for seen b.order.data@ at r@ + 3 shl + @ 3 shl + 1 ! end
        work h ! 1 n!
        while n do
            -1 n+!
            b.blocks@ work n 3 shl + @ IrBlock.[] blk!
            2 for
                blk.term@ 3 == r@ 2 == blk.term@ 2 != and or if continue end
                r@ 2 == if blk.else_e.target@ else blk.then_e.target@ end
                let t in
                    t h == if seen c-free work c-free 1 ret end
                    t 0 >= and-if seen t 3 shl + @ 1 == end if
                        seen t 3 shl + 0 !
                        work n 3 shl + t ! 1 n+!
                    end
                end
            end
        end
        seen c-free work c-free
        0
    end
end

# Whether the loop written from the at-th block to before the end-th has no loop
# in it and no call: its head is placed at 32 bytes, as a processor takes its
# instructions from windows of 32 (such a loop ran up to half slower 16 bytes
# into one: a sort, a scan of text, a match in a loop).
[*, b:IrBuilder, heads:ptr, at:int | end:int] -> [* | bool]
word ir_tight_loop?
    0 0 0
    let b:IrBuilder heads at end_ blk:IrBlock i k in
        at i!
        while i end_ < do
            i at > if heads b.order.data@ i 3 shl + @ 3 shl + @ if b at end_ b.order.data@ i 3 shl + @ ir_loops_in? if 0 ret end end end
            b.blocks@ b.order.data@ i 3 shl + @ IrBlock.[] blk!
            0 k!
            while k blk.insns.len@ < do
                b.values.data@ blk.insns.data@ k 3 shl + @ IrValue.[] IrValue.kind@ dup 30 == swap 36 == or if 0 ret end
                1 k+!
            end
            1 i+!
        end
        1
    end
end

# Whether a processor runs the instruction of the line and a jump on the
# condition after it as one operation: a compare, test, add, sub, and, inc or dec, not of
# a constant and memory; a sign or parity jump after a test or an and only.
[*, line:ptr | cond:ptr] -> [* | bool]
word ir_joined?
    let line cond in
        line i32@ 0x20202020 != if 0 ret end
        line 4 + i32@
        let op in
            # (inc and dec leave the carry: not with a jump that reads it)
            op 0x20636564 == op 0x20636e69 == or if
                cond u8@ dup 'n' == if drop cond 1 + u8@ end
                is? ['e' | 'z' | 'g' | 'l'] line '[' c-strchr 0 == and ret
            end
            op 0x74736574 == op 0x20646e61 == or not if
                op 0x20706d63 == op 0x20646461 == or op 0x20627573 == or not if 0 ret end
                cond u8@ dup 'n' == if drop cond 1 + u8@ end
                dup 's' == over 'p' == or swap 'o' == or if 0 ret end
            end
        end
        line '[' c-strchr dup if
            ',' c-strchr dup if
                while dup 1 + u8@ 32 == do 1 + end
                1 + u8@ dup '0' >= over '9' <= and swap '-' == or not ret
            end
        end
        drop 1
    end
end

# The line put before the at-th.
[*, text:StrVec, at:int | line:ptr] -> [*]
word ir_line_before
    let text:StrVec at line in
        text line vec-push
        text.data@ at 1 + 3 shl + text.data@ at 3 shl + text.len@ 1 - at - 3 shl c-memmove drop
        text.data@ at 3 shl + line !
    end
end

# The jumps in the word's lines from the from-th to before the to-th: the own
# assembler is told (";@") to keep each, with the compare before it that a
# processor joins to it, off a 32-byte boundary (oa-jump-place).
[*, text:StrVec, from:int | to:int] -> [*]
word ir_place_jumps_in
    0
    let text:StrVec from to at in
        while from to < do
            text.data@ from 3 shl + @ i32@ 0x20202020 == and-if text.data@ from 3 shl + @ 4 + u8@ 'j' == end if
                from at!
                at 0 > if
                    text.data@ at 1 - 3 shl + @ text.data@ at 3 shl + @ 5 + ir_joined? if -1 at+! end
                end
                text at ";@" drop str_dup ir_line_before
                1 from+! 1 to+!
            end
            1 from+!
        end
    end
end

# Those of a loop's block written (its lines from the from-th on).
[*, L:IrLower | from:int] -> [*]
word ir_place_jumps
    let L:IrLower from in
        "ir_place_jumps" drop ir_pass_off if ret end
        L.out@ FunctionEmitter.text@ dup StrVec.len@ let text to in text from to ir_place_jumps_in end
    end
end

# Whether the line is a jump to the label of n characters.
[*, line:ptr, label:ptr | n:int] -> [* | bool]
word ir_jump_to?
    let s l n in
        s i32@ 0x20202020 == and-if s 4 + u8@ 'j' == end not if 0 ret end
        s 4 + " " drop c-strcspn s + 5 + l n ir_label_at?
    end
end

# Whether the loop from the label on line from to the jump back on line last has
# no loop in it, no call, and no align before it.
[*, text:StrVec, from:int | last:int] -> [* | bool]
word ir_short_loop?
    0 let text:StrVec from last s:ptr in
        from if text.data@ from 1 - 3 shl + @ "    align" ir_starts? if 0 ret end end
        last from - for i in
            text.data@ from i + 3 shl + @ s!
            s "    call" ir_starts? s "    syscall" ir_starts? or s "    rep" ir_starts? or if 0 ret end
            i and-if s u8@ 32 != s u8@ ';' != and end if
                # (a label: one that is jumped back to before the loop's end)
                last from i + - for j in
                    text.data@ last j - 3 shl + @ s s c-strlen 1 - ir_jump_to? if 0 ret end
                end
            end
        end
        1
    end
end

# Whether the code from the label on line from goes on elsewhere for good: its
# first jump before line last is a jmp.
[*, text:StrVec, from:int | last:int] -> [* | bool]
word ir_leaves?
    let text:StrVec from last in
        while 1 from+! from last < do
            text.data@ from 3 shl + @
            dup "    jmp " ir_starts? if drop 1 ret end
            "    j" ir_starts? if 0 ret end
        end
        0
    end
end

# The jumps of the loops in the lines from the from-th on, which are an :asm
# word's or a block's that is in no loop: from a label to the last jump back to it.
[*, text:StrVec | from:int] -> [*]
word ir_place_loop_jumps
    0 0 0 0
    let text:StrVec from s:ptr n last done in
        "ir_place_jumps" drop ir_pass_off if ret end
        while from text.len@ < do
            text.data@ from 3 shl + @ s!
            s u8@ 32 == s u8@ 0 == or if 0 else s c-strlen 1 - end n!
            n 0 > and-if s n + u8@ ':' == end if
                text.len@ 1 - last!
                while last from > and-if text.data@ last 3 shl + @ s n ir_jump_to? not end do -1 last+! end
                # (code that several places end in, which goes on elsewhere: no loop)
                last from > and-if text from last ir_leaves? end if from last! end
                last from > if
                    text.len@
                    text from done max last 1 + ir_place_jumps_in
                    text.len@ swap - last 1 + + done max done!
                    # (a short one's head at 32 bytes: see ir_tight_loop?)
                    last from - 24 < and-if text from last ir_short_loop? end if
                        text from "    align 32" drop str_dup ir_line_before
                        1 from+! 1 done+!
                    end
                end
            end
            1 from+!
        end
    end
end

# An :asm word's lines written for its register entry (ad-wr-emit).
[*, a:ptr | n:int] -> [*]
word ad-wr-body
    1 StrVec.size ir_calloc
    let a n text:StrVec in
        a n + a
        let en p in
            while p en < do
                p en line-end
                let q in
                    tx-begin
                    p u8@ '.' == q 1 - u8@ ':' == or not if "    " tx-append end
                    p q p - tx-append
                    text tx-string vec-push
                    q 1 + p!
                end
            end
        end
        text 0 text.len@ ir_place_jumps_in
        text.len@ for i in text.data@ i 3 shl + @ dup dup c-strlen say c-free end
        text.data@ c-free text c-free
    end
end

# ---- A match in a loop: its jump at each case's end ------------------------
#
# The cases of a match in a loop (a jump table) end in a jump to the code that
# takes the next value to match, up to the jump through the table again.  That
# code is written in place of the jump: one jump taken for each value, and each
# case's next one guessed by itself (a small interpreter took 40 % less time).
# A copy of straight code is right wherever a jump to it is: the registers and
# the frame are the same there.

struct IrSpread
    field text StrVec*      # the word's lines, from its first
    field from int
    field word_ int         # the word's number, for labels
    field head int          # the line of the label of the match's block
    field ways IntVec       # the lines of the labels whose code comes to it
    field needs IntVec      # the lines after which a label is missing
    field out_ StrVec       # the code copied last
end

# Whether the line from there on is the label of n characters, and no more.
[*, line:ptr, label:ptr | n:int] -> [* | bool]
word ir_label_at?
    let s l n in
        s l n c-strncmp 0 == and-if s n + u8@ 0 == end
    end
end

[*, line:ptr, part:ptr | n:int] -> [* | bool]
word ir_starts? c-strncmp 0 == end

# An instruction the code after it always goes on from, and right anywhere (no
# call, return, table, or line of an :asm word that is none or jumps to a label
# of its own).
[* | line:ptr] -> [* | bool]
word ir_straight?
    let s in
        s "    " ir_starts? and-if s 4 + u8@ dup 'a' >= swap 'z' <= and end not if 0 ret end
        s "    call" ir_starts? s "    ret" ir_starts? or s "    syscall" ir_starts? or
        s "    rep" ir_starts? or s "    times" ir_starts? or
        s 4 + u8@ 'd' == s 5 + u8@ 'a' >= and s 6 + u8@ 32 == and or
        s 4 + u8@ 'j' == if s '.' c-strchr 0 != or end
        not
    end
end

# The code from the label on line at up to the match's jump through its table,
# copied to out_: its instructions, 0 when it is not straight code of a few.
# A jump back to the match on a condition is there one past that jump on the
# other: to a label, and needs has the line when there is none.
[*, sp:IrSpread | at:int] -> [* | n:int]
word ir_spread_code
    0 0 0 0 0 0 0
    let sp:IrSpread i text:StrVec n s:ptr hl hn c k in
        sp.text@ text!
        text.data@ sp.head@ 3 shl + @ dup hl! c-strlen 1 - hn!
        1 i+!
        while i text.len@ < n 16 < and do
            text.data@ i 3 shl + @ s!
            s u8@ c!
            c ';' == if sp.out_.addr s str_dup vec-push 1 i+! continue end
            c 32 != if
                # (a label: gone on past)
                s s c-strlen + 1 - u8@ ':' != if 0 ret end
                1 i+! continue
            end
            s 4 + u8@ c!
            c ';' == s "    align " ir_starts? or if 1 i+! continue end
            1 n+!
            s ir_straight? not if 0 ret end
            s "    jmp " ir_starts? if
                s "    jmp r11" drop c-strcmp 0 == if sp.out_.addr s str_dup vec-push n ret end
                s 8 + hl hn ir_label_at? not if 0 ret end
                sp.head@ 1 + i! continue
            end
            c 'j' == if
                s 5 + " " drop c-strcspn k!
                s 6 + k + hl hn ir_label_at? if
                    0
                    let q in
                        while q 12 < do
                            ir_cc q 3 shl + @ c-strlen k == if s 5 + ir_cc q 3 shl + @ k c-strncmp 0 == if break end end
                            1 q+!
                        end
                        q 12 == i 1 + text.len@ >= or if 0 ret end
                        text.data@ i 1 + 3 shl + @ s!
                        tx-begin "    j" tx-append ir_cc ir_invert q 3 shl + @ 3 shl + @ tx-cstr " " tx-append
                        s u8@ 'L' == if s s c-strlen 1 - tx-append
                        else
                            "L_ir" tx-append sp.word_@ tx-int "_x" tx-append i tx-int
                            sp.needs.addr i ir_ivec_add
                        end
                        tx-string sp.out_.addr swap vec-push
                    end
                    sp.head@ 1 + i! continue
                end
            end
            sp.out_.addr s str_dup vec-push
            1 i+!
        end
        0
    end
end

# x put in v, when it is not there.
[*, v:IntVec | x:int] -> [*]
word ir_ivec_add
    let v:IntVec x in
        v.len@ for v.data@ r@ 1 - 3 shl + @ x == if ret end end
        v x vec-push
    end
end

# The labels whose code may come straight to the match: its own, and the ones
# the lines before a jump to it, or before its own label, follow.
[* | sp:IrSpread] -> [*]
word ir_spread_ways
    0 0 0 0 0 0
    let sp:IrSpread text:StrVec i j s:ptr hl hn in
        sp.text@ text!
        text.data@ sp.head@ 3 shl + @ dup hl! c-strlen 1 - hn!
        sp.ways.addr sp.head@ vec-push
        sp.from@ i!
        while i text.len@ < do
            text.data@ i 3 shl + @ s!
            i sp.head@ == if 1
            elif s "    j" ir_starts? if
                s 5 + " " drop c-strcspn s + 6 + hl hn ir_label_at?
            else 0 end
            if
                i 1 - j!
                while j sp.from@ >= i j - 16 < and do
                    text.data@ j 3 shl + @ s!
                    s u8@ 'L' == if sp.ways.addr j ir_ivec_add
                    elif s u8@ ';' == s "    align " ir_starts? or if
                    elif s ir_straight? not s "    jmp " ir_starts? or if break end
                    -1 j+!
                end
            end
            1 i+!
        end
    end
end

# The code to write for line i (0: the line), one of codes, each way's: for a
# jump to a way at the end of code with no call (one with a call has more to
# do than the jump).
[*, sp:IrSpread, codes:StrVec | i:int] -> [* | code:StrVec]
word ir_spread_way
    0 0 0 0 0
    let sp:IrSpread codes i text:StrVec s:ptr k l:ptr j in
        sp.text@ text!
        text.data@ i 3 shl + @ s!
        s "    jmp " ir_starts? not if 0 ret end
        while k sp.ways.len@ < do
            text.data@ sp.ways.data@ k 3 shl + @ 3 shl + @ l!
            codes k StrVec.[] StrVec.len@ and-if s 8 + l l c-strlen 1 - ir_label_at? end if
                i 1 - j!
                while j sp.from@ >= i j - 24 < and do
                    text.data@ j 3 shl + @ s!
                    s u8@ 'L' == if break end
                    s "    call" ir_starts? if 0 ret end
                    -1 j+!
                end
                codes k StrVec.[] ret
            end
            1 k+!
        end
        0
    end
end

[* | v:StrVec] -> [*]
word ir_spread_free
    let v:StrVec in
        v.len@ for v.data@ r@ 1 - 3 shl + @ c-free end
        v vec-free
    end
end

# The jump's mark (";@") at the end of the lines, or before the last one, left
# out.
[*, text:StrVec | from:int] -> [*]
word ir_drop_mark
    let text:StrVec from in
        2 for
            text.len@ 3 r@ - -
            let i in
                i from >= and-if text.data@ i 3 shl + @ ";@" drop c-strcmp 0 == end if
                    text.data@ i 3 shl + @ c-free
                    i 1 + text.len@ < if text.data@ i 3 shl + text.data@ i 1 + 3 shl + @ ! end
                    -1 text.len+!
                    ret
                end
            end
        end
    end
end

# The word's lines again, with the code in place of the jumps to it.
[*, sp:IrSpread | codes:StrVec] -> [*]
word ir_spread_lines
    0 0 0 0 0 0
    let sp:IrSpread codes text:StrVec code:StrVec i k old n in
        sp.text@ text!
        text.len@ sp.from@ - n!
        n 8 * c-xmalloc old!
        old text.data@ sp.from@ 3 shl + n 8 * memmove
        sp.from@ text.len!
        # (sp's lines are the old ones: read by ir_spread_way before)
        n 8 * c-xmalloc
        let by in
            sp.from@ n + text.len!
            0 i!
            while i n < do by i 3 shl + sp codes sp.from@ i + ir_spread_way ! 1 i+! end
            sp.from@ text.len!
            0 i!
            while i n < do
                by i 3 shl + @ code!
                code if
                    # (its place's mark is for no jump now)
                    text sp.from@ ir_drop_mark
                    old i 3 shl + @ c-free
                    0 k!
                    while k code.len@ < do text code.data@ k 3 shl + @ str_dup vec-push 1 k+! end
                else
                    text old i 3 shl + @ vec-push
                end
                sp.needs.len@ for
                    sp.needs.data@ r@ 1 - 3 shl + @ sp.from@ i + == if
                        text tx-begin "L_ir" tx-append sp.word_@ tx-int "_x" tx-append sp.from@ i + tx-int ":" tx-append tx-string vec-push
                    end
                end
                1 i+!
            end
            by c-free
        end
        old c-free
    end
end

# The match of the block bi, in a loop: what comes to its jump written at the
# end of each case, for 3 to 32 such jumps (the word's lines from the from-th
# on).
[*, L:IrLower, from:int | bi:int] -> [*]
word ir_spread_match
    0 0 0 0 0 0 0
    let L:IrLower from bi sp:IrSpread text:StrVec label_ i n codes m in
        L.out@ FunctionEmitter.text@ text!
        1 IrSpread.size ir_calloc sp!
        text sp.text! from sp.from! L.word@ sp.word_!
        L bi ir_block_label label_!
        label_ c-strlen m!
        -1 sp.head!
        from i!
        while i text.len@ < do
            text.data@ i 3 shl + @ label_ m c-strncmp 0 == and-if text.data@ i 3 shl + @ m + u8@ ':' == end if i sp.head! break end
            1 i+!
        end
        label_ c-free
        sp.head@ 0 >= if
            sp ir_spread_ways
            sp.ways.len@ StrVec.size ir_calloc codes!
            0 i!
            while i sp.ways.len@ < do
                sp sp.ways.data@ i 3 shl + @ ir_spread_code if
                    codes i StrVec.[] sp.out_.addr StrVec.size memmove
                    sp.out_.addr 0 StrVec.size c-memset drop
                else
                    sp.out_.addr ir_spread_free
                end
                1 i+!
            end
            from i!
            while i text.len@ < do
                sp codes i ir_spread_way if 1 n+! end
                1 i+!
            end
            n 2 > n 32 <= and if sp codes ir_spread_lines end
            sp.ways.len@ for codes r@ 1 - StrVec.[] ir_spread_free end
            codes c-free
        end
        sp.ways.addr vec-free sp.needs.addr vec-free
        sp c-free
    end
end
