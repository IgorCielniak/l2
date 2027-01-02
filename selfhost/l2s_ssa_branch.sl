# Branches whose way is known, code shared by both ways, blocks merged.

[*, k:int, lo:int, hi:int | c:int] -> [* | r:int]
word ir_range_decides
    0 0 0 0 0
    let k lo hi c ul uh uc sw sw_2 in
        lo hi > if
            -1 ret
        end
        ir_cond_order k 3 shl + @ 2 == if
            lo 0 < and-if hi 0 >= end if
                -1 ret
            end
            lo ul!
            hi uh!
            c uc!
            k sw!
            sw
            dup 6 == if drop 0 else
            dup 7 == if drop 1 else
            dup 8 == if drop 2 else
            drop 3
            end end end
            sw!
            sw 0 == if
                uh uc u< if 1 elif ul uc u>= if 0 else -1 end ret
            end
            sw 1 == if
                ul uc u> if 1 elif uh uc u<= if 0 else -1 end ret
            end
            sw 2 == if
                uh uc u<= if 1 elif ul uc u> if 0 else -1 end ret
            end
            sw 3 == if
                ul uc u>= if 1 elif uh uc u< if 0 else -1 end ret
            end
        end
        k sw_2!
        sw_2
        dup 0 == if drop 0 else
        dup 1 == if drop 1 else
        dup 2 == if drop 2 else
        dup 3 == if drop 3 else
        dup 4 == if drop 4 else
        drop 5
        end end end end end
        sw_2!
        sw_2 0 == if
            lo c == and-if hi c == end if 1 elif c lo < or-if c hi > end if 0 else -1 end ret
        end
        sw_2 1 == if
            lo c == and-if hi c == end if 0 elif c lo < or-if c hi > end if 1 else -1 end ret
        end
        sw_2 2 == if
            hi c < if 1 elif lo c >= if 0 else -1 end ret
        end
        sw_2 3 == if
            lo c > if 1 elif hi c <= if 0 else -1 end ret
        end
        sw_2 4 == if
            hi c <= if 1 elif lo c > if 0 else -1 end ret
        end
        sw_2 5 == if
            lo c >= if 1 elif hi c < if 0 else -1 end ret
        end
        0
    end
end

[*, k:int, c:int, lo:ptr | hi:ptr] -> [* | r:bool]
word ir_cond_range
    0
    let k c lo hi sw in
        lo -9223372036854775808 !
        hi 9223372036854775807 !
        k sw!
        sw
        dup 0 == if drop 0 else
        dup 2 == if drop 1 else
        dup 3 == if drop 2 else
        dup 4 == if drop 3 else
        dup 5 == if drop 4 else
        dup 6 == if drop 5 else
        dup 8 == if drop 6 else
        dup 7 == if drop 7 else
        dup 9 == if drop 8 else
        drop 9
        end end end end end end end end end
        sw!
        sw 0 == if
            lo c ! hi c !
            1 ret
        end
        sw 1 == if
            c -9223372036854775808 == if
                0 ret
            end
            hi c 1 - !
            1 ret
        end
        sw 2 == if
            c 9223372036854775807 == if
                0 ret
            end
            lo c 1 + !
            1 ret
        end
        sw 3 == if
            hi c !
            1 ret
        end
        sw 4 == if
            lo c !
            1 ret
        end
        sw 5 == if
            c 0 <= if
                0 ret
            end
            lo 0 !
            hi c 1 - !
            1 ret
        end
        sw 6 == if
            c 0 < if
                0 ret
            end
            lo 0 !
            hi c !
            1 ret
        end
        sw 7 == if
            c -1 >= if
                0 ret
            end
            lo c 1 + !
            hi -1 !
            1 ret
        end
        sw 8 == if
            c 0 >= if
                0 ret
            end
            lo c !
            hi -1 !
            1 ret
        end
        sw 9 == if
            0 ret
        end
        0
    end
end

[*, b:IrBuilder, facts:IntVec, self:int, a:int, bv:int | k:int] -> [* | r:int]
word ir_decide
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0
    let b:IrBuilder facts:IntVec self a bv k lo hi xconst i fc outcome cp:IrValue k1 a1 b1 b1const r q dr dq r_2 in 0 0 0 0 let c2 c1 flo fhi in
        0 c2!
        -9223372036854775808 lo!
        9223372036854775807 hi!
        b bv &c2 ir_is_const xconst!
        0 i!
        while i 1 + facts.len@ u< do
            facts.data@ i 3 shl + @ fc!
            facts.data@ i 1 + 3 shl + @ 0 != outcome!
            fc self == if
                outcome ret
            end
            b.values.data@ fc IrValue.[] cp!
            0 k1!
            0 a1!
            0 b1!
            0 c1!
            0 b1const!
            cp.kind@ 16 == if
                outcome if cp.k@ sx32 else ir_invert cp.k@ 3 shl + @ end k1!
                cp.a@ a1!
                cp.b@ b1!
                b b1 &c1 ir_is_const b1const!
            else
                outcome if 1 else 0 end k1!
                fc a1!
                -1 b1!
                1 b1const!
            end
            a1 bv == and-if b1 a == end and-if b1 0 >= end if
                ir_mirror k1 3 shl + @ k1!
                a a1!
                bv b1!
            end
            a1 a == and-if b1 bv == or-if b1const and-if xconst 0 != end and-if c1 c2 == end end end if
                ir_cond_set k1 3 shl + @ r!
                ir_cond_set k 3 shl + @ q!
                ir_cond_order k1 3 shl + @ dr!
                ir_cond_order k 3 shl + @ dq!
                dr dq == or-if dr 0 == end or-if dq 0 == end if
                    r q band r == if
                        1 ret
                    end
                    r q band not if
                        0 ret
                    end
                end
            end
            0 flo!
            0 fhi!
            xconst and-if a1 a == end and-if b1const 0 != end and-if k1 c1 &flo &fhi ir_cond_range 0 != end if
                flo lo > if
                    flo lo!
                end
                fhi hi < if
                    fhi hi!
                end
                k lo hi c2 ir_range_decides r_2!
                r_2 0 >= if
                    r_2 ret
                end
            end
            2 i+!
        end
        -1 ret
    end end
end

[*, b:IrBuilder, d:IrDom, q:IrBlock, which:int | arg:int] -> [* | r:bool]
word ir_edge_nonzero
    0 0 0 0 0 0
    let b:IrBuilder d:IrDom q:IrBlock which arg outcome cond c:IrValue kk ca cb in 0 0 let k z in
        0 k!
        d.repl@ and-if arg 0 >= end if d.repl@ arg ir_resolve else arg end arg!
        b arg &k ir_is_const if
            k 0 != ret
        end
        q.term@ 2 != or-if q.cond@ 0 < end or-if q.then_e.target@ q.else_e.target@ == end if
            0 ret
        end
        which 0 == outcome!
        d.repl@ and-if q.cond@ 0 >= end if d.repl@ q.cond@ ir_resolve else q.cond@ end cond!
        cond arg == if
            outcome ret
        end
        b.values.data@ cond IrValue.[] c!
        c.kind@ 6 == if
            outcome and-if d.repl@ and-if c.a@ 0 >= end if d.repl@ c.a@ ir_resolve else c.a@ end arg == or-if d.repl@ and-if c.b@ 0 >= end if d.repl@ c.b@ ir_resolve else c.b@ end arg == end end ret
        end
        c.kind@ 16 != if
            0 ret
        end
        outcome if c.k@ sx32 else ir_invert c.k@ 3 shl + @ end kk!
        0 z!
        d.repl@ and-if c.a@ 0 >= end if d.repl@ c.a@ ir_resolve else c.a@ end ca!
        d.repl@ and-if c.b@ 0 >= end if d.repl@ c.b@ ir_resolve else c.b@ end cb!
        ca arg == and-if b cb &z ir_is_const 0 != end and-if z 0 == end or-if cb arg == and-if b ca &z ir_is_const 0 != end and-if z 0 == end end if
            ir_cond_set kk 3 shl + @ 2 band not ret
        end
        0 ret
    end end
end

[*, b:IrBuilder, d:IrDom, y:int | idx:int] -> [* | r:bool]
word ir_param_nonzero
    0 0 0 0 0 0 0 0
    let b:IrBuilder d:IrDom y idx p memo ok i qi q:IrBlock e edge:IrEdge in
        b.blocks@ y IrBlock.[] IrBlock.params.data@ idx 3 shl + @ p!
        d.pnz@ not and-if p d.npnz@ u< end if
            d.npnz@ 1 + 1 ir_calloc d.pnz!
        end
        p d.npnz@ u< if d.pnz@ p + else 0 end memo!
        memo and-if memo u8@ sx8 0 != end if
            memo u8@ sx8 1 == ret
        end
        d.preds@ y IntVec.[] IntVec.len@ 0 u> ok!
        0 i!
        while i d.preds@ y IntVec.[] IntVec.len@ u< and-if ok 0 != end do
            d.preds@ y IntVec.[] IntVec.data@ i 3 shl + @ qi!
            i and-if d.preds@ y IntVec.[] IntVec.data@ i 1 - 3 shl + @ qi == end if
                1 i+! continue
            end
            b.blocks@ qi IrBlock.[] q!
            0 e!
            while e 2 < and-if ok 0 != end do
                q.term@ 2 != and-if e or-if q.term@ 1 != end end if
                    1 e+! continue
                end
                e if q.else_e.addr else q.then_e.addr end edge!
                edge.target@ y != if
                    1 e+! continue
                end
                idx edge.args.len@ u>= or-if b d q e edge.args.data@ idx 3 shl + @ ir_edge_nonzero not end if
                    0 ok!
                end
                1 e+!
            end
            1 i+!
        end
        memo if
            memo ok if 1 else 2 end sx8 u8!
        end
        ok ret
    end
end

[*, b:IrBuilder, d:IrDom, y:int | facts:IntVec] -> [*]
word ir_param_facts
    0 0
    let b:IrBuilder d:IrDom y facts:IntVec t:IrBlock i in
        b.blocks@ y IrBlock.[] t!
        0 i!
        while i t.params.len@ u< do
            b d y i ir_param_nonzero not if
                1 i+! continue
            end
            facts t.params.data@ i 3 shl + @ vec-push
            facts 1 vec-push
            1 i+!
        end
    end
end

struct IrKnownBranchesFrame
    field d IrDom
    field facts IntVec
end

[* | b:IrBuilder] -> [*]
word ir_known_branches
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0
    let b:IrBuilder entry changed repl i oi xi x:IrBlock y pi p:IrBlock outcome i_2 id v:IrValue r cx:IrValue known i_3 fr:IrKnownBranchesFrame in
        cstk @ fr! cstk fr IrKnownBranchesFrame.size + !
        b fr.d.addr ir_dominators
        b.order.data@ @ entry!
        0 changed!
        b.values.len@ 1 + 8 ir_calloc repl!
        0 i!
        while i b.values.len@ u< do
            repl i 3 shl + -1 !
            1 i+!
        end
        repl fr.d.repl!
        fr.facts.addr vec-init
        0 oi!
        while oi fr.d.order.len@ u< do
            fr.d.order.data@ oi 3 shl + @ xi!
            b.blocks@ xi IrBlock.[] x!
            x.term@ 2 == and-if x.cond@ 0 >= end if
                repl x.cond@ ir_resolve x.cond!
            end
            0 fr.facts.len!
            xi y!
            while y entry != do
                b fr.d.addr y fr.facts.addr ir_param_facts
                fr.d.idom@ y 3 shl + @ pi!
                pi 0 < if
                    break
                end
                b.blocks@ pi IrBlock.[] p!
                p.term@ 2 != or-if p.cond@ 0 < end or-if p.then_e.target@ p.else_e.target@ == end or-if fr.d.preds@ y IntVec.[] IntVec.len@ 1 != end if
                    fr.d.idom@ y 3 shl + @ y! continue
                end
                p.then_e.target@ y == if 1 elif p.else_e.target@ y == if 0 else -1 end outcome!
                outcome 0 < if
                    fr.d.idom@ y 3 shl + @ y! continue
                end
                fr.facts.addr p.cond@ vec-push
                fr.facts.addr outcome vec-push
                fr.d.idom@ y 3 shl + @ y!
            end
            fr.facts.len@ not if
                1 oi+! continue
            end
            0 i_2!
            while i_2 x.insns.len@ u< do
                x.insns.data@ i_2 3 shl + @ id!
                b.values.data@ id IrValue.[] v!
                v.kind@ 16 != and-if v.kind@ 35 != end if
                    1 i_2+! continue
                end
                repl v.a@ ir_resolve v.a!
                repl v.b@ ir_resolve v.b!
                b fr.facts.addr v.kind@ 16 == if id else -1 end v.a@ v.b@ v.k@ sx32 ir_decide r!
                r 0 < if
                    1 i_2+! continue
                end
                v.kind@ 35 == if
                    repl id 3 shl + repl r if 0 v.args@[] else 1 v.args@[] end ir_resolve !
                end
                0 v.kind!
                r v.k!
                -1 dup v.c! dup v.b! v.a!
                0 v.nargs!
                1 changed!
                1 i_2+!
            end
            x.term@ 2 != or-if x.cond@ 0 < end if
                1 oi+! continue
            end
            repl x.cond@ ir_resolve x.cond!
            b.values.data@ x.cond@ IrValue.[] cx!
            0 known!
            cx.kind@ 0 == if
                cx.k@ 0 != known!
            else
                cx.kind@ 16 == if
                    b fr.facts.addr x.cond@ cx.a@ cx.b@ cx.k@ sx32 ir_decide known!
                else
                    -1 known!
                    0 i_3!
                    while i_3 1 + fr.facts.len@ u< do
                        fr.facts.data@ i_3 3 shl + @ x.cond@ == if
                            fr.facts.data@ i_3 1 + 3 shl + @ known!
                        end
                        2 i_3+!
                    end
                end
            end
            known 0 < if
                1 oi+! continue
            end
            known if
                x.else_e.args.addr vec-free
            else
                x.then_e.args.addr vec-free
                x.then_e.addr x.else_e.addr IrEdge.size memmove
            end
            x.else_e.args.addr vec-init
            -1 x.else_e.target!
            1 x.term!
            -1 x.cond!
            1 changed!
            1 oi+!
        end
        fr.facts.addr vec-free
        b fr.d.addr ir_dom_free
        changed if
            b ir_changed
            b repl ir_apply_repl
            b ir_prune_unreachable
        end
        repl c-free
        cstk fr !
    end
end

[*, b:IrBuilder, d:IrDom, int | facts:IntVec] -> [*]
word ir_block_facts
    0 0 0 0 0
    let b:IrBuilder d:IrDom x facts:IntVec entry y pi p:IrBlock outcome in
        b.order.data@ @ entry!
        0 facts.len!
        x y!
        while y entry != do
            b d y facts ir_param_facts
            d.idom@ y 3 shl + @ pi!
            pi 0 < if
                break
            end
            b.blocks@ pi IrBlock.[] p!
            p.term@ 2 != or-if p.cond@ 0 < end or-if p.then_e.target@ p.else_e.target@ == end or-if d.preds@ y IntVec.[] IntVec.len@ 1 != end if
                d.idom@ y 3 shl + @ y! continue
            end
            p.then_e.target@ y == if 1 elif p.else_e.target@ y == if 0 else -1 end outcome!
            outcome 0 < if
                d.idom@ y 3 shl + @ y! continue
            end
            facts p.cond@ vec-push
            facts outcome vec-push
            d.idom@ y 3 shl + @ y!
        end
    end
end

[*, r:IrRepair, from:int | which:int] -> [* | r:int]
word ir_repair_edge
    let r:IrRepair from which in
        from r.from@ == and-if which r.which@ == end if
            r.value@ ret
        end
        from r.join@ == if
            r.param@ ret
        end
        r from ir_repair_start ret
    end
end

[*, r:IrRepair | blk:int] -> [* | r:int]
word ir_repair_start
    0 0 0 0 0 0 0 0 0
    let r:IrRepair blk in_:IntVec v b:IrBuilder t:IrBlock q e code v_2 pb:IrBlock in
        blk r.join@ == if
            r.param@ ret
        end
        r.memo@ blk 3 shl + @ 0 >= if
            r.memo@ blk 3 shl + @ ret
        end
        r.preds@ blk IntVec.[] in_!
        in_.len@ not if
            1 r.lost!
            r.param@ ret
        end
        in_.len@ 1 == if
            # (here again with no parameter made since: blocks nothing leads to,
            # one another's only way in)
            r.memo@ blk 3 shl + @ -2 r.b@ IrBuilder.values.len@ - == if r.param@ ret end
            r.memo@ blk 3 shl + -2 r.b@ IrBuilder.values.len@ - !
            r in_.data@ @ 2 / in_.data@ @ 2 % ir_repair_edge v!
            r.memo@ blk 3 shl + v !
            v ret
        end
        r.b@ b!
        b.blocks@ blk IrBlock.[] t!
        b 2 -1 -1 t.params.len@ ir_value q!
        b.values.data@ q IrValue.[] blk IrValue.block!
        b.blocks@ blk IrBlock.[] IrBlock.params.addr q vec-push
        r.memo@ blk 3 shl + q !
        0 e!
        while e r.preds@ blk IntVec.[] IntVec.len@ u< do
            r.preds@ blk IntVec.[] IntVec.data@ e 3 shl + @ code!
            r code 2 / code 2 % ir_repair_edge v_2!
            b.blocks@ code 2 / IrBlock.[] pb!
            code 2 % if pb.else_e.args.addr else pb.then_e.args.addr end v_2 vec-push
            r.readers@ if r.readers@ code 2 / 3 shl + -1 ! end
            1 e+!
        end
        q ret
    end
end

[*, preds:IntVec | i:int] -> [* | r:bool]
word ir_seen_before
    0
    let preds:IntVec i k in
        0 k!
        while k i u< do
            preds.data@ k 3 shl + @ preds.data@ i 3 shl + @ == if
                1 ret
            end
            1 k+!
        end
        0 ret
    end
end

[*, b:IrBuilder, d:IrDom, ji:int, di:int, seen:ptr | work:ptr] -> [* | r:bool]
word ir_move_up_ok
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder d:IrDom ji di seen work j:IrBlock i x k nw i_2 q ok q_2 t:IrBlock i_3 k_2 i_4 r in
        b.blocks@ ji IrBlock.[] j!
        0 i!
        while i j.insns.len@ u< do
            j.insns.data@ i 3 shl + @ x!
            b.values.data@ x IrValue.[] IrValue.kind@ k!
            k 0 == or-if j.term@ 2 == and-if x j.cond@ == end and-if i 1 + j.insns.len@ == end end if
                1 i+! continue
            end
            k 3 != and-if k 4 != end and-if k 6 != end and-if k 7 != end and-if k 8 != end if
                0 ret
            end
            1 i+!
        end
        ir_move_up_ok__stamp ir_move_up_ok__stamp @ 1 + !
        0 nw!
        0 i_2!
        while i_2 d.preds@ ji IntVec.[] IntVec.len@ u< do
            d.preds@ ji IntVec.[] IntVec.data@ i_2 3 shl + @ q!
            q di == or-if seen q 3 shl + @ ir_move_up_ok__stamp @ == end if
                1 i_2+! continue
            end
            seen q 3 shl + ir_move_up_ok__stamp @ !
            work nw 1 nw+! 3 shl + q !
            1 i_2+!
        end
        1 ok!
        while nw and-if ok 0 != end do
            work -1 nw+! nw 3 shl + @ q_2!
            b.blocks@ q_2 IrBlock.[] t!
            0 i_3!
            while i_3 t.insns.len@ u< and-if ok 0 != end do
                b.values.data@ t.insns.data@ i_3 3 shl + @ IrValue.[] IrValue.kind@ k_2!
                k_2 30 == or-if k_2 36 == end or-if k_2 34 == end if
                    0 ok!
                end
                1 i_3+!
            end
            0 i_4!
            while i_4 d.preds@ q_2 IntVec.[] IntVec.len@ u< do
                d.preds@ q_2 IntVec.[] IntVec.data@ i_4 3 shl + @ r!
                r di == or-if d.rpo@ r 3 shl + @ 0 < end or-if seen r 3 shl + @ ir_move_up_ok__stamp @ == end if
                    1 i_4+! continue
                end
                seen r 3 shl + ir_move_up_ok__stamp @ !
                work nw 1 nw+! 3 shl + r !
                1 i_4+!
            end
        end
        ok ret
    end
end

[*, p:ptr | q:ptr] -> [* | r:int]
word ir_hoist_key_cmp
    0 0
    let p q x:IrHoistKey y:IrHoistKey in
        p x!
        q y!
        x.kind@ y.kind@ != if
            x.kind@ y.kind@ < if -1 else 1 end ret
        end
        x.ac@ y.ac@ != if
            x.ac@ y.ac@ < if -1 else 1 end ret
        end
        x.a@ y.a@ != if
            x.a@ y.a@ < if -1 else 1 end ret
        end
        x.bc@ y.bc@ != if
            x.bc@ y.bc@ < if -1 else 1 end ret
        end
        x.b@ y.b@ != if
            x.b@ y.b@ < if -1 else 1 end ret
        end
        x.c@ y.c@ != if
            x.c@ y.c@ < if -1 else 1 end ret
        end
        x.k@ y.k@ != if
            x.k@ y.k@ < if -1 else 1 end ret
        end
        x.scale@ y.scale@ != if
            x.scale@ y.scale@ < if -1 else 1 end ret
        end
        x.disp@ y.disp@ != if
            x.disp@ y.disp@ < if -1 else 1 end ret
        end
        x.label@ y.label@ != if
            x.label@ y.label@ u< if -1 else 1 end ret
        end
        x.rpo@ y.rpo@ != if
            x.rpo@ y.rpo@ < if -1 else 1 end ret
        end
        x.v@ y.v@ != if
            x.v@ y.v@ < if -1 else 1 end ret
        end
        0 ret
    end
end

[*, IrHoistKey | y:IrHoistKey] -> [* | r:bool]
word ir_hoist_same
    let x:IrHoistKey y:IrHoistKey in
        x.kind@ y.kind@ == and-if x.ac@ y.ac@ == end and-if x.a@ y.a@ == end and-if x.bc@ y.bc@ == end and-if x.b@ y.b@ == end and-if x.c@ y.c@ == end and-if x.k@ y.k@ == end and-if x.scale@ y.scale@ == end and-if x.disp@ y.disp@ == end and-if x.label@ y.label@ == end ret
    end
end

[*, b:IrBuilder, from:int, to:int, seen:ptr | work:ptr] -> [* | r:bool]
word ir_reaches
    0 0 0 0
    let b:IrBuilder from to seen work n f:IrBlock x t:IrBlock in
        seen 0 b.nblocks@ 1 + 8 * c-memset drop
        0 n!
        b.blocks@ from IrBlock.[] f!
        f.term@ 1 == or-if f.term@ 2 == end if
            work n 1 n+! 3 shl + f.then_e.target@ !
        end
        f.term@ 2 == if
            work n 1 n+! 3 shl + f.else_e.target@ !
        end
        while n do
            work -1 n+! n 3 shl + @ x!
            x to == if
                1 ret
            end
            seen x 3 shl + @ if
                continue
            end
            seen x 3 shl + 1 !
            b.blocks@ x IrBlock.[] t!
            t.term@ 1 == or-if t.term@ 2 == end if
                work n 1 n+! 3 shl + t.then_e.target@ !
            end
            t.term@ 2 == if
                work n 1 n+! 3 shl + t.else_e.target@ !
            end
        end
        0 ret
    end
end

struct IrHoistCommonFrame
    field d IrDom
    field keys HoistVec
    field key IrHoistKey
    field ops int 2
    field ov int 2
    field oc int 2
    field ops_2 int 3
end

[* | b:IrBuilder] -> [*]
word ir_hoist_common
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0
    let b:IrBuilder nv def x entry k seen work round oi bi t:IrBlock i i_2 v val:IrValue kd o comm f changed g e first top m x_2 y tb:IrBlock keep i_3 m_2 fv:IrValue ok o_2 x_3 m_3 n cap m_4 mb t_2:IrBlock i_4 ck k_2 x_4 t_3:IrBlock i_5 ck_2 k_3 from:IrBlock i_6 pos m_5 v_2 fr:IrHoistCommonFrame in 0 0 let dk kk in
        cstk @ fr! cstk fr IrHoistCommonFrame.size + !
        b.order.len@ 3 u< if
            cstk fr ! ret
        end
        b fr.d.addr ir_dominators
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
        b.nblocks@ 1 + 8 ir_calloc seen!
        4 b.nblocks@ 1 + * 2 + 8 ir_calloc work!
        0 round!
        while round 3 < do
            fr.keys.addr vec-init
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
                    t.insns.data@ i_2 3 shl + @ v!
                    def v 3 shl + bi !
                    b.values.data@ v IrValue.[] val!
                    fr.d.rpo@ bi 3 shl + @ 0 < if
                        1 i_2+! continue
                    end
                    val.kind@ kd!
                    0 dk!
                    kd 5 != and-if kd 14 == or-if kd 15 == end and-if b val.b@ &dk ir_is_const 0 != end and-if dk 0 != end and-if dk -1 != end not end if
                        1 i_2+! continue
                    end
                    fr.key.addr 0 IrHoistKey.size c-memset drop
                    kd fr.key.kind!
                    fr.ops.addr 16 0 fill-bytes
                    0 val.a@ fr.ops![] 1 val.b@ fr.ops![]
                    0 o!
                    while o 2 < do
                        0 kk!
                        o fr.ops@[] 0 < if
                            o 2 fr.oc![]
                            o 0 fr.ov![]
                        else
                            b o fr.ops@[] &kk ir_is_const if
                                o 1 fr.oc![]
                                o kk fr.ov![]
                            else
                                o 0 fr.oc![]
                                o o fr.ops@[] fr.ov![]
                            end
                        end
                        1 o+!
                    end
                    kd 5 == comm!
                    comm and-if 0 fr.oc@[] 1 fr.oc@[] > if 1 elif 0 fr.oc@[] 1 fr.oc@[] == if 0 fr.ov@[] 1 fr.ov@[] > else 0 end end if 1 else 0 end f!
                    f fr.oc@[] fr.key.ac!
                    f fr.ov@[] fr.key.a!
                    1 f - fr.oc@[] fr.key.bc!
                    1 f - fr.ov@[] fr.key.b!
                    val.c@ fr.key.c!
                    val.k@ fr.key.k!
                    val.scale@ fr.key.scale!
                    val.disp@ fr.key.disp!
                    val.label@ fr.key.label!
                    v fr.key.v!
                    bi fr.key.blk!
                    fr.d.rpo@ bi 3 shl + @ fr.key.rpo!
                    fr.keys.addr fr.key.addr 72 vec-push-agg
                    1 i_2+!
                end
                1 oi+!
            end
            0 changed!
            fr.keys.len@ 1 u> if
                fr.keys.data@ fr.keys.len@ 72 &ir_hoist_key_cmp c-qsort
            end
            0 g!
            while g fr.keys.len@ u< do
                g 1 + e!
                while e fr.keys.len@ u< and-if fr.keys.data@ g IrHoistKey.[] fr.keys.data@ e IrHoistKey.[] ir_hoist_same 0 != end do
                    1 e+!
                end
                g first!
                e g!
                e first - 2 u< if
                    continue
                end
                fr.keys.data@ first IrHoistKey.[] IrHoistKey.blk@ top!
                first 1 + m!
                while m e u< do
                    top x_2!
                    fr.keys.data@ m IrHoistKey.[] IrHoistKey.blk@ y!
                    while x_2 y != do
                        while fr.d.rpo@ x_2 3 shl + @ fr.d.rpo@ y 3 shl + @ > do
                            fr.d.idom@ x_2 3 shl + @ x_2!
                        end
                        while fr.d.rpo@ y 3 shl + @ fr.d.rpo@ x_2 3 shl + @ > do
                            fr.d.idom@ y 3 shl + @ y!
                        end
                    end
                    x_2 top!
                    1 m+!
                end
                b.blocks@ top IrBlock.[] tb!
                -1 keep!
                0 i_3!
                while i_3 tb.insns.len@ u< and-if keep 0 < end do
                    first m_2!
                    while m_2 e u< and-if keep 0 < end do
                        fr.keys.data@ m_2 IrHoistKey.[] IrHoistKey.blk@ top == and-if fr.keys.data@ m_2 IrHoistKey.[] IrHoistKey.v@ tb.insns.data@ i_3 3 shl + @ == end if
                            fr.keys.data@ m_2 IrHoistKey.[] IrHoistKey.v@ keep!
                        end
                        1 m_2+!
                    end
                    1 i_3+!
                end
                keep 0 < if
                    b.values.data@ fr.keys.data@ first IrHoistKey.[] IrHoistKey.v@ IrValue.[] fv!
                    fr.ops_2.addr 24 0 fill-bytes
                    0 fv.a@ fr.ops_2![] 1 fv.b@ fr.ops_2![] 2 fv.c@ fr.ops_2![]
                    1 ok!
                    0 o_2!
                    while o_2 3 < and-if ok 0 != end do
                        o_2 fr.ops_2@[] x_3!
                        x_3 0 < or-if b x_3 0 ir_is_const 0 != end if
                            1 o_2+! continue
                        end
                        def x_3 3 shl + @ 0 < or-if fr.d.addr def x_3 3 shl + @ top ir_dominates not end if
                            0 ok!
                        else
                            def x_3 3 shl + @ top == and-if tb.term@ 2 == end and-if x_3 tb.cond@ == end if
                                0 ok!
                            end
                        end
                        1 o_2+!
                    end
                    ok and-if b top top seen work ir_reaches 0 != end if
                        first m_3!
                        while m_3 e u< and-if ok 0 != end do
                            b fr.keys.data@ m_3 IrHoistKey.[] IrHoistKey.blk@ top seen work ir_reaches ok!
                            1 m_3+!
                        end
                    end
                    ok if
                        seen 0 b.nblocks@ 1 + 8 * c-memset drop
                        0 n!
                        4 b.nblocks@ 1 + sx32 * cap!
                        first m_4!
                        while m_4 e u< and-if ok 0 != end do
                            fr.keys.data@ m_4 IrHoistKey.[] IrHoistKey.blk@ mb!
                            b.blocks@ mb IrBlock.[] t_2!
                            0 i_4!
                            while i_4 t_2.insns.len@ u< and-if t_2.insns.data@ i_4 3 shl + @ fr.keys.data@ m_4 IrHoistKey.[] IrHoistKey.v@ != end and-if ok 0 != end do
                                b.values.data@ t_2.insns.data@ i_4 3 shl + @ IrValue.[] IrValue.kind@ ck!
                                ck 30 != and-if ck 36 != end and-if ck 34 != end ok!
                                1 i_4+!
                            end
                            0 k_2!
                            while k_2 fr.d.preds@ mb IntVec.[] IntVec.len@ u< and-if n cap < end do
                                work n 1 n+! 3 shl + fr.d.preds@ mb IntVec.[] IntVec.data@ k_2 3 shl + @ !
                                1 k_2+!
                            end
                            1 m_4+!
                        end
                        while n and-if ok 0 != end do
                            work -1 n+! n 3 shl + @ x_4!
                            x_4 top == or-if seen x_4 3 shl + @ 0 != end if
                                continue
                            end
                            seen x_4 3 shl + 1 !
                            b.blocks@ x_4 IrBlock.[] t_3!
                            0 i_5!
                            while i_5 t_3.insns.len@ u< and-if ok 0 != end do
                                b.values.data@ t_3.insns.data@ i_5 3 shl + @ IrValue.[] IrValue.kind@ ck_2!
                                ck_2 30 != and-if ck_2 36 != end and-if ck_2 34 != end ok!
                                1 i_5+!
                            end
                            0 k_3!
                            while k_3 fr.d.preds@ x_4 IntVec.[] IntVec.len@ u< and-if n cap < end do
                                work n 1 n+! 3 shl + fr.d.preds@ x_4 IntVec.[] IntVec.data@ k_3 3 shl + @ !
                                1 k_3+!
                            end
                        end
                    end
                    ok not if
                        continue
                    end
                    fr.keys.data@ first IrHoistKey.[] IrHoistKey.v@ keep!
                    b.blocks@ fr.keys.data@ first IrHoistKey.[] IrHoistKey.blk@ IrBlock.[] from!
                    0 i_6!
                    while i_6 from.insns.len@ u< do
                        from.insns.data@ i_6 3 shl + @ keep != if
                            1 i_6+! continue
                        end
                        from.insns.data@ i_6 3 shl + from.insns.data@ i_6 1 + 3 shl + from.insns.len@ i_6 - 1 - 8 * c-memmove drop
                        -1 from.insns.len+!
                        break
                    end
                    b.blocks@ top IrBlock.[] tb!
                    b top ir_step_end pos!
                    tb.insns.addr 0 vec-push
                    tb.insns.data@ pos 1 + 3 shl + tb.insns.data@ pos 3 shl + tb.insns.len@ pos - 1 - 8 * c-memmove drop
                    tb.insns.data@ pos 3 shl + keep !
                    b.values.data@ keep IrValue.[] top IrValue.block!
                    def keep 3 shl + top !
                end
                first m_5!
                while m_5 e u< do
                    fr.keys.data@ m_5 IrHoistKey.[] IrHoistKey.v@ v_2!
                    v_2 keep == if
                        1 m_5+! continue
                    end
                    b v_2 keep ir_substitute
                    b v_2 ir_kill
                    1 m_5+!
                end
                1 changed!
            end
            fr.keys.addr vec-free
            changed not if
                break
            end
            1 round+!
        end
        seen c-free
        work c-free
        def c-free
        b fr.d.addr ir_dom_free
        cstk fr !
    end end
end

struct IrHoistJoinOpsFrame
    field d IrDom
    field xv IrValue
end

[* | b:IrBuilder] -> [*]
word ir_hoist_join_ops
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0
    let b:IrBuilder def x entry k oi bi t:IrBlock i i_2 ndef seen work oi_2 ji loop e move_up j:IrBlock at x_2 pa pb ok side o ov:IrValue di dt:IrBlock pos ways pj qi q:IrBlock e_2 edge:IrEdge ta tb ca cb folds np pj_2 qi_2 e_3 q_2:IrBlock edge_2:IrEdge ta_2 tb_2 ca_2 cb_2 val fr:IrHoistJoinOpsFrame in 0 0 0 0 0 let ka kb ka_2 kb_2 r_ in
        cstk @ fr! cstk fr IrHoistJoinOpsFrame.size + !
        b fr.d.addr ir_dominators
        b.values.len@ 1 + 8 ir_calloc def!
        0 x!
        while x b.values.len@ u< do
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
        b.values.len@ ndef!
        b.nblocks@ 1 + 8 ir_calloc seen!
        b.nblocks@ 1 + 8 ir_calloc work!
        1 oi_2!
        while oi_2 b.order.len@ u< do
            b.order.data@ oi_2 3 shl + @ ji!
            ji entry == or-if fr.d.rpo@ ji 3 shl + @ 0 < end or-if fr.d.preds@ ji IntVec.[] IntVec.len@ 2 u< end if
                1 oi_2+! continue
            end
            0 loop!
            0 e!
            while e fr.d.preds@ ji IntVec.[] IntVec.len@ u< and-if loop not end do
                fr.d.addr ji fr.d.preds@ ji IntVec.[] IntVec.data@ e 3 shl + @ ir_dominates loop!
                1 e+!
            end
            loop if
                1 oi_2+! continue
            end
            -1 move_up!
            begin
                b.blocks@ ji IrBlock.[] j!
                0 at!
                while at j.insns.len@ u< and-if b.values.data@ j.insns.data@ at 3 shl + @ IrValue.[] IrValue.kind@ 0 == end do
                    1 at+!
                end
                at j.insns.len@ u>= if
                    break
                end
                j.insns.data@ at 3 shl + @ x_2!
                fr.xv.addr b.values.data@ x_2 IrValue.[] IrValue.size memmove
                fr.xv.kind@ 3 != and-if fr.xv.kind@ 4 != end and-if fr.xv.kind@ 6 != end and-if fr.xv.kind@ 7 != end and-if fr.xv.kind@ 8 != end or-if fr.xv.a@ 0 < end or-if fr.xv.b@ 0 < end if 1 elif j.term@ 2 == if j.cond@ x_2 == else 0 end if
                    break
                end
                -1 pa!
                -1 pb!
                1 ok!
                0 side!
                while side 2 < and-if ok 0 != end do
                    side if fr.xv.b@ else fr.xv.a@ end o!
                    b.values.data@ o IrValue.[] ov!
                    ov.kind@ 2 == and-if o ndef u< end and-if def o 3 shl + @ ji == end if
                        side if
                            ov.k@ sx32 pb!
                        else
                            ov.k@ sx32 pa!
                        end
                    else
                        ov.kind@ 0 != and-if o ndef u>= or-if def o 3 shl + @ 0 < end or-if def o 3 shl + @ ji == end or-if fr.d.addr def o 3 shl + @ ji ir_dominates not end end if
                            0 ok!
                        end
                    end
                    1 side+!
                end
                ok not if
                    break
                end
                pa 0 < and-if pb 0 < end if
                    fr.d.idom@ ji 3 shl + @ di!
                    di ji == or-if di 0 < end if
                        break
                    end
                    j.term@ 2 == and-if j.cond@ 0 >= end and-if b.values.data@ j.cond@ IrValue.[] x_2 ir_value_reads 0 != end if
                        break
                    end
                    move_up 0 < if
                        b fr.d.addr ji di seen work ir_move_up_ok move_up!
                    end
                    move_up not if
                        break
                    end
                    b.blocks@ di IrBlock.[] dt!
                    dt.insns.len@ pos!
                    dt.term@ 2 == and-if pos 0 != end and-if dt.insns.data@ pos 1 - 3 shl + @ dt.cond@ == end if
                        -1 pos+!
                    end
                    pos dt.insns.len@ u< and-if b.values.data@ x_2 IrValue.[] dt.insns.data@ pos 3 shl + @ ir_value_reads 0 != end if
                        break
                    end
                    # (never between a register call and its results: the
                    # results are read from the call's registers right after it)
                    pos and-if b.values.data@ dt.insns.data@ pos 1 - 3 shl + @ IrValue.[] IrValue.kind@ 36 == end if
                        break
                    end
                    pos dt.insns.len@ u< and-if b.values.data@ dt.insns.data@ pos 3 shl + @ IrValue.[] IrValue.kind@ 37 == end if
                        break
                    end
                    b ir_changed
                    dt.insns.addr 0 vec-push
                    dt.insns.data@ pos 1 + 3 shl + dt.insns.data@ pos 3 shl + dt.insns.len@ 1 - pos - 8 * c-memmove drop
                    dt.insns.data@ pos 3 shl + x_2 !
                    b.values.data@ x_2 IrValue.[] di IrValue.block!
                    x_2 ndef u< if
                        def x_2 3 shl + di !
                    end
                    b.blocks@ ji IrBlock.[] j!
                    j.insns.data@ at 3 shl + j.insns.data@ at 1 + 3 shl + j.insns.len@ at - 1 - 8 * c-memmove drop
                    -1 j.insns.len+!
                    continue
                end
                0 ways!
                0 pj!
                while pj fr.d.preds@ ji IntVec.[] IntVec.len@ u< and-if ok 0 != end do
                    fr.d.preds@ ji IntVec.[] IntVec.data@ pj 3 shl + @ qi!
                    pj and-if fr.d.preds@ ji IntVec.[] pj ir_seen_before 0 != end if
                        1 pj+! continue
                    end
                    b.blocks@ qi IrBlock.[] q!
                    0 e_2!
                    while e_2 2 < and-if ok 0 != end do
                        q.term@ 3 == or-if q.term@ 0 == end if 1 elif e_2 if q.term@ 2 != else 0 end if
                            1 e_2+! continue
                        end
                        e_2 if q.else_e.addr else q.then_e.addr end edge!
                        edge.target@ ji != if
                            1 e_2+! continue
                        end
                        edge.args.len@ j.params.len@ != if
                            0 ok!
                        else
                            pa 0 >= if edge.args.data@ pa 3 shl + @ else fr.xv.a@ end ta!
                            pb 0 >= if edge.args.data@ pb 3 shl + @ else fr.xv.b@ end tb!
                            0 ka!
                            0 kb!
                            b ta &ka ir_is_const ca!
                            b tb &kb ir_is_const cb!
                            ca and-if cb 0 != end or-if cb and-if kb 0 == end and-if fr.xv.kind@ 6 != end end or-if ca and-if ka 0 == end and-if fr.xv.kind@ 3 == or-if fr.xv.kind@ 7 == end or-if fr.xv.kind@ 8 == end end end if 1 elif fr.xv.kind@ 6 == if ca and-if ka 0 == or-if ka -1 == end end if 1 elif cb if kb 0 == or-if kb -1 == end else 0 end else 0 end folds!
                            folds not and-if q.term@ 1 != end if
                                0 ok!
                            end
                            1 ways+!
                        end
                        1 e_2+!
                    end
                    1 pj+!
                end
                ok not or-if ways fr.d.preds@ ji IntVec.[] IntVec.len@ sx32 != end if
                    break
                end
                b 2 -1 -1 b.blocks@ ji IrBlock.[] IrBlock.params.len@ ir_value np!
                b.values.data@ np IrValue.[] ji IrValue.block!
                b.blocks@ ji IrBlock.[] IrBlock.params.addr np vec-push
                0 pj_2!
                while pj_2 fr.d.preds@ ji IntVec.[] IntVec.len@ u< do
                    fr.d.preds@ ji IntVec.[] IntVec.data@ pj_2 3 shl + @ qi_2!
                    pj_2 and-if fr.d.preds@ ji IntVec.[] pj_2 ir_seen_before 0 != end if
                        1 pj_2+! continue
                    end
                    0 e_3!
                    while e_3 2 < do
                        b.blocks@ qi_2 IrBlock.[] q_2!
                        q_2.term@ 3 == or-if q_2.term@ 0 == end if 1 elif e_3 if q_2.term@ 2 != else 0 end if
                            1 e_3+! continue
                        end
                        e_3 if q_2.else_e.addr else q_2.then_e.addr end edge_2!
                        edge_2.target@ ji != if
                            1 e_3+! continue
                        end
                        pa 0 >= if edge_2.args.data@ pa 3 shl + @ else fr.xv.a@ end ta_2!
                        pb 0 >= if edge_2.args.data@ pb 3 shl + @ else fr.xv.b@ end tb_2!
                        0 ka_2!
                        0 kb_2!
                        0 r_!
                        b ta_2 &ka_2 ir_is_const ca_2!
                        b tb_2 &kb_2 ir_is_const cb_2!
                        0 val!
                        ca_2 and-if cb_2 0 != end and-if fr.xv.kind@ ka_2 kb_2 0 &r_ ir_eval 0 != end if
                            b r_ ir_const val!
                        else
                            cb_2 and-if kb_2 0 == end and-if fr.xv.kind@ 6 != end if
                                ta_2 val!
                            else
                                ca_2 and-if ka_2 0 == end and-if fr.xv.kind@ 3 == or-if fr.xv.kind@ 7 == end or-if fr.xv.kind@ 8 == end end if
                                    tb_2 val!
                                else
                                    fr.xv.kind@ 6 == and-if ca_2 and-if ka_2 0 == end if 1 elif cb_2 if kb_2 0 == else 0 end end if
                                        b 0 ir_const val!
                                    else
                                        fr.xv.kind@ 6 == and-if ca_2 0 != end and-if ka_2 -1 == end if
                                            tb_2 val!
                                        else
                                            fr.xv.kind@ 6 == and-if cb_2 0 != end and-if kb_2 -1 == end if
                                                ta_2 val!
                                            else
                                                b fr.xv.kind@ ta_2 tb_2 0 ir_value val!
                                                b.values.data@ val IrValue.[] qi_2 IrValue.block!
                                                b.blocks@ qi_2 IrBlock.[] IrBlock.insns.addr val vec-push
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        b.blocks@ qi_2 IrBlock.[] q_2!
                        e_3 if q_2.else_e.addr else q_2.then_e.addr end edge_2!
                        edge_2.args.addr val vec-push
                        1 e_3+!
                    end
                    1 pj_2+!
                end
                b x_2 np ir_substitute
                b ir_changed
                b.blocks@ ji IrBlock.[] j!
                j.insns.data@ at 3 shl + j.insns.data@ at 1 + 3 shl + j.insns.len@ at - 1 - 8 * c-memmove drop
                -1 j.insns.len+!
            again
            1 oi_2+!
        end
        def c-free
        seen c-free
        work c-free
        b fr.d.addr ir_dom_free
        cstk fr !
    end end
end

[* | b:IrBuilder] -> [* | r:bool]
word ir_thread_candidate
    0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder preds entry any oi ai a:IrBlock which ji j:IrBlock made i in
        b ir_pred_counts preds!
        b.order.data@ @ entry!
        0 any!
        0 oi!
        while oi b.order.len@ u< and-if any not end do
            b.order.data@ oi 3 shl + @ ai!
            b.blocks@ ai IrBlock.[] a!
            a.term@ 1 != and-if a.term@ 2 != end if
                1 oi+! continue
            end
            0 which!
            while which a.term@ 2 == if 2 else 1 end < and-if any not end do
                which if a.else_e.target@ else a.then_e.target@ end ji!
                b.blocks@ ji IrBlock.[] j!
                ji entry == or-if ji ai == end or-if preds ji 3 shl + @ 2 < end or-if j.term@ 2 != end or-if j.cond@ 0 < end or-if j.then_e.target@ ji == end or-if j.else_e.target@ ji == end if
                    1 which+! continue
                end
                0 made!
                0 i!
                while i j.insns.len@ u< do
                    b.values.data@ j.insns.data@ i 3 shl + @ IrValue.[] IrValue.kind@ 0 != made+!
                    1 i+!
                end
                made 1 <= any!
                1 which+!
            end
            1 oi+!
        end
        preds c-free
        any ret
    end
end

[*, b:IrBuilder, uses:ptr, blk:IrBlock | delta:int] -> [*]
word ir_block_uses_add
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder uses blk:IrBlock delta i v:IrValue u_ u__2 u__3 x u__4 u__5 i_2 u__6 i_3 u__7 i_4 u__8 in
        0 i!
        while i blk.insns.len@ u< do
            b.values.data@ blk.insns.data@ i 3 shl + @ IrValue.[] v!
            v.a@ u_!
            u_ 0 >= if
                uses u_ 3 shl + dup @ delta + !
            end
            v.b@ u__2!
            u__2 0 >= if
                uses u__2 3 shl + dup @ delta + !
            end
            v.c@ u__3!
            u__3 0 >= if
                uses u__3 3 shl + dup @ delta + !
            end
            0 x!
            while x v.nargs@ < do
                x v.args@[] u__4!
                u__4 0 >= if
                    uses u__4 3 shl + dup @ delta + !
                end
                1 x+!
            end
            1 i+!
        end
        blk.term@ 2 == if
            blk.cond@ u__5!
            u__5 0 >= if
                uses u__5 3 shl + dup @ delta + !
            end
        end
        blk.term@ 1 == or-if blk.term@ 2 == end if
            0 i_2!
            while i_2 blk.then_e.args.len@ u< do
                blk.then_e.args.data@ i_2 3 shl + @ u__6!
                u__6 0 >= if
                    uses u__6 3 shl + dup @ delta + !
                end
                1 i_2+!
            end
        end
        blk.term@ 2 == if
            0 i_3!
            while i_3 blk.else_e.args.len@ u< do
                blk.else_e.args.data@ i_3 3 shl + @ u__7!
                u__7 0 >= if
                    uses u__7 3 shl + dup @ delta + !
                end
                1 i_3+!
            end
        end
        blk.term@ 3 == if
            0 i_4!
            while i_4 blk.ret_vals.len@ u< do
                blk.ret_vals.data@ i_4 3 shl + @ u__8!
                u__8 0 >= if
                    uses u__8 3 shl + dup @ delta + !
                end
                1 i_4+!
            end
        end
    end
end

# blk, whose last way in is gone, leaves the order (not its first), and what
# only it led to; uses and preds (how many ways into each) count without them.
[*, b:IrBuilder, uses:ptr, preds:ptr | blk:int] -> [*]
word ir_unreached
    0 0 0 0
    let b:IrBuilder uses preds blk t:IrBlock i which to in
        while b.order.data@ i 3 shl + @ blk != do 1 i+! end
        while i 1 + b.order.len@ u< do
            b.order.data@ i 3 shl + b.order.data@ i 1 + 3 shl + @ !
            1 i+!
        end
        -1 b.order.len+!
        b.blocks@ blk IrBlock.[] t!
        b uses t -1 ir_block_uses_add
        while which t.term@ 1 == if 1 elif t.term@ 2 == if 2 else 0 end < do
            which if t.else_e.target@ else t.then_e.target@ end to!
            preds to 3 shl + -1 +!
            preds to 3 shl + @ not and-if to b.order.data@ @ != end if
                b uses preds to ir_unreached
            end
            1 which+!
        end
    end
end

# blk has a way in that d does not have: what its parameters are is not
# asked of the others (ir_param_nonzero), if it was not yet.
[*, b:IrBuilder, d:IrDom | blk:int] -> [*]
word ir_way_added
    0 0 0
    let b:IrBuilder d:IrDom blk t:IrBlock i p in
        b.blocks@ blk IrBlock.[] t!
        t.params.len@ and-if d.pnz@ not end if
            d.npnz@ 1 + 1 ir_calloc d.pnz!
        end
        while i t.params.len@ u< do
            t.params.data@ i 3 shl + @ p!
            p d.npnz@ u< and-if d.pnz@ p + u8@ not end if d.pnz@ p + 2 u8! end
            1 i+!
        end
    end
end

struct IrThreadKnownFrame
    field facts IntVec
    field d IrDom
    field args IntVec
    field past IntVec
    field values IntVec
    field r IrRepair
    field before IntVec
end

# Whether a block blk goes on to is a join that branches.
[*, b:IrBuilder, preds:ptr | blk:int] -> [* | r:bool]
word ir_leads_to_join?
    0 0 0
    let b:IrBuilder preds blk t:IrBlock which to in
        b.blocks@ blk IrBlock.[] t!
        while which t.term@ 1 == if 1 elif t.term@ 2 == if 2 else 0 end < do
            which if t.else_e.target@ else t.then_e.target@ end to!
            preds to 3 shl + @ 1 > and-if b.blocks@ to IrBlock.[] IrBlock.term@ 2 == end if 1 ret end
            1 which+!
        end
        0
    end
end

[*, marks:ptr, bits:ptr | v:int] -> [*]
word ir_past_reader
    let marks bits v in
        v 0 >= if marks v + u8@ if bits @ 1 marks v + u8@ 1 - shl bor bits swap ! end end
    end
end

[*, marks:ptr, bits:ptr | l:IntVec] -> [*]
word ir_past_reader_list
    0
    let marks bits l:IntVec i in
        while i l.len@ u< do
            marks bits l.data@ i 3 shl + @ ir_past_reader
            1 i+!
        end
    end
end

# Which of `past` each block reads, a bit each by its index (63: that or a
# later one). Only blocks under the join are asked, not itself.
[*, b:IrBuilder, past:IntVec, under:ptr | join:int] -> [* | r:ptr]
word ir_past_readers
    0 0 0 0 0 0 0 0 0
    let b:IrBuilder past:IntVec under join r marks i ui u:IrBlock bits k x v:IrValue in
        b.nblocks@ 1 + 8 ir_calloc r!
        b.values.len@ 1 + 1 ir_calloc marks!
        while i past.len@ u< do
            marks past.data@ i 3 shl + @ + i 63 min 1 + u8!
            1 i+!
        end
        0 i!
        while i b.order.len@ u< do
            b.order.data@ i 3 shl + @ ui!
            1 i+!
            ui join == or-if under ui + u8@ not end if continue end
            b.blocks@ ui IrBlock.[] u!
            r ui 3 shl + bits!
            0 k!
            while k u.insns.len@ u< do
                b.values.data@ u.insns.data@ k 3 shl + @ IrValue.[] v!
                marks bits v.a@ ir_past_reader
                marks bits v.b@ ir_past_reader
                marks bits v.c@ ir_past_reader
                0 x!
                while x v.nargs@ < do
                    marks bits x v.args@[] ir_past_reader
                    1 x+!
                end
                1 k+!
            end
            marks bits u.cond@ ir_past_reader
            marks bits u.then_e.args.addr ir_past_reader_list
            marks bits u.else_e.args.addr ir_past_reader_list
            marks bits u.ret_vals.addr ir_past_reader_list
        end
        marks c-free
        r
    end
end

# A way into a join whose branch is known on it goes on to where that leads.
# One scan does all it finds: the dominators it began with still say what
# is true where, as the join only decided what was known. Values of the join
# read past it (`past`) are repaired by dominators just made, so such a way
# ends the scan. (64 ways at most.)
[* | b:IrBuilder] -> [*]
word ir_thread_known
    0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0
    let b:IrBuilder uses uses_n round entry done oi ai a:IrBlock which e:IrEdge ji j:IrBlock made only i x ch:IrValue in_join known ca cb v cv:IrValue i_2 to:IrEdge i_3 k p own x_2 x_3 i_4 i_5 preds:IntVec pj bi pb:IrBlock under x_4 x_5 y k_2 i_6 p_2 nvals pj_2 ui u:IrBlock i_7 v_2:IrValue arg x_6 now x_7 v_ i_8 v__2 i_9 v__3 i_10 v__4 i_11 i_12 kept i_13 i_14 ways dirty readers bit fr:IrThreadKnownFrame in 0 0 0 let x1 x2 r_ in
        cstk @ fr! cstk fr IrThreadKnownFrame.size + !
        fr.facts.addr vec-init
        0 uses!
        0 uses_n!
        0 round!
        while round 64 < do
            b ir_thread_candidate not if
                break
            end
            b fr.d.addr ir_dominators
            uses not or-if uses_n b.values.len@ != end if
                uses c-free
                b ir_use_counts uses!
                b.values.len@ uses_n!
            end
            b.order.data@ @ entry!
            ways c-free
            b ir_pred_counts ways!
            0 dirty!
            0 done!
            0 oi!
            while oi b.order.len@ u< and-if done not end do
                b.order.data@ oi 3 shl + @ ai!
                b.blocks@ ai IrBlock.[] a!
                a.term@ 1 != and-if a.term@ 2 != end if
                    1 oi+! continue
                end
                0 which!
                while which a.term@ 2 == if 2 else 1 end < and-if done not end do
                    which if a.else_e.addr else a.then_e.addr end e!
                    e.target@ ji!
                    b.blocks@ ji IrBlock.[] j!
                    ji entry == or-if ji ai == end or-if ways ji 3 shl + @ 2 < end or-if j.term@ 2 != end or-if j.cond@ 0 < end or-if j.then_e.target@ ji == end or-if j.else_e.target@ ji == end if
                        1 which+! continue
                    end
                    0 made!
                    -1 only!
                    0 i!
                    while i j.insns.len@ u< do
                        j.insns.data@ i 3 shl + @ x!
                        b.values.data@ x IrValue.[] IrValue.kind@ 0 == and-if uses x 3 shl + @ not end if
                            1 i+! continue
                        end
                        1 made+!
                        x only!
                        1 i+!
                    end
                    made 1 > if 1 elif made 1 == if only j.cond@ != or-if uses j.cond@ 3 shl + @ 1 != end else 0 end if
                        1 which+! continue
                    end
                    b.values.data@ j.cond@ IrValue.[] ch!
                    b fr.d.addr ai fr.facts.addr ir_block_facts
                    a.term@ 2 == and-if a.then_e.target@ a.else_e.target@ != end and-if a.cond@ 0 >= end if
                        fr.facts.addr a.cond@ vec-push
                        fr.facts.addr which if 0 else 1 end vec-push
                    end
                    made 1 == in_join!
                    -1 known!
                    0 x1!
                    0 x2!
                    0 r_!
                    ch.kind@ 16 == and-if in_join 0 != end if
                        ch.a@ 0 >= and-if b.values.data@ ch.a@ IrValue.[] IrValue.kind@ 2 == end and-if b.values.data@ ch.a@ IrValue.[] IrValue.k@ j.params.len@ < end and-if j.params.data@ b.values.data@ ch.a@ IrValue.[] IrValue.k@ 3 shl + @ ch.a@ == end if e.args.data@ b.values.data@ ch.a@ IrValue.[] IrValue.k@ 3 shl + @ else ch.a@ end ca!
                        ch.b@ 0 >= and-if b.values.data@ ch.b@ IrValue.[] IrValue.kind@ 2 == end and-if b.values.data@ ch.b@ IrValue.[] IrValue.k@ j.params.len@ < end and-if j.params.data@ b.values.data@ ch.b@ IrValue.[] IrValue.k@ 3 shl + @ ch.b@ == end if e.args.data@ b.values.data@ ch.b@ IrValue.[] IrValue.k@ 3 shl + @ else ch.b@ end cb!
                        b ca &x1 ir_is_const and-if b cb &x2 ir_is_const 0 != end and-if 16 x1 x2 ch.k@ &r_ ir_eval 0 != end if
                            r_ 0 != known!
                        else
                            b fr.facts.addr -1 ca cb ch.k@ sx32 ir_decide known!
                        end
                    else
                        in_join if
                            1 which+! continue
                        end
                        j.cond@ 0 >= and-if b.values.data@ j.cond@ IrValue.[] IrValue.kind@ 2 == end and-if b.values.data@ j.cond@ IrValue.[] IrValue.k@ j.params.len@ < end and-if j.params.data@ b.values.data@ j.cond@ IrValue.[] IrValue.k@ 3 shl + @ j.cond@ == end if e.args.data@ b.values.data@ j.cond@ IrValue.[] IrValue.k@ 3 shl + @ else j.cond@ end v!
                        b.values.data@ v IrValue.[] cv!
                        cv.kind@ 0 == if
                            cv.k@ 0 != known!
                        else
                            cv.kind@ 16 == if
                                b fr.facts.addr v cv.a@ cv.b@ cv.k@ sx32 ir_decide known!
                            end
                        end
                        0 i_2!
                        while known 0 < and-if i_2 1 + fr.facts.len@ u< end do
                            fr.facts.data@ i_2 3 shl + @ v == if
                                fr.facts.data@ i_2 1 + 3 shl + @ known!
                            end
                            2 i_2+!
                        end
                    end
                    known 0 < if
                        1 which+! continue
                    end
                    known if j.then_e.addr else j.else_e.addr end to!
                    fr.args.addr vec-init
                    0 i_3!
                    while i_3 to.args.len@ u< do
                        fr.args.addr to.args.data@ i_3 3 shl + @ 0 >= and-if b.values.data@ to.args.data@ i_3 3 shl + @ IrValue.[] IrValue.kind@ 2 == end and-if b.values.data@ to.args.data@ i_3 3 shl + @ IrValue.[] IrValue.k@ j.params.len@ < end and-if j.params.data@ b.values.data@ to.args.data@ i_3 3 shl + @ IrValue.[] IrValue.k@ 3 shl + @ to.args.data@ i_3 3 shl + @ == end if e.args.data@ b.values.data@ to.args.data@ i_3 3 shl + @ IrValue.[] IrValue.k@ 3 shl + @ else to.args.data@ i_3 3 shl + @ end vec-push
                        1 i_3+!
                    end
                    fr.past.addr vec-init
                    fr.values.addr vec-init
                    0 k!
                    while k j.params.len@ u< do
                        j.params.data@ k 3 shl + @ p!
                        0 own!
                        0 x_2!
                        while x_2 j.then_e.args.len@ u< do
                            j.then_e.args.data@ x_2 3 shl + @ p == own+!
                            1 x_2+!
                        end
                        0 x_3!
                        while x_3 j.else_e.args.len@ u< do
                            j.else_e.args.data@ x_3 3 shl + @ p == own+!
                            1 x_3+!
                        end
                        in_join if
                            ch.a@ p == ch.b@ p == + own+!
                        end
                        j.cond@ p == if
                            1 own+!
                        end
                        uses p 3 shl + @ own > if
                            fr.past.addr p vec-push
                            fr.values.addr e.args.data@ k 3 shl + @ vec-push
                        end
                        1 k+!
                    end
                    fr.past.len@ and-if dirty end if
                        fr.args.addr vec-free
                        fr.past.addr vec-free
                        fr.values.addr vec-free
                        1 done! continue
                    end
                    0 i_4!
                    while i_4 e.args.len@ u< do
                        e.args.data@ i_4 3 shl + @ 0 >= if
                            uses e.args.data@ i_4 3 shl + @ 3 shl + dup @ 1 - !
                        end
                        1 i_4+!
                    end
                    0 i_5!
                    while i_5 fr.args.len@ u< do
                        fr.args.data@ i_5 3 shl + @ 0 >= if
                            uses fr.args.data@ i_5 3 shl + @ 3 shl + dup @ 1 + !
                        end
                        1 i_5+!
                    end
                    e.args.addr vec-free
                    to.target@ e.target!
                    e.args.addr fr.args.addr IntVec.size memmove
                    b ir_changed
                    1 round+!
                    fr.past.len@ if
                        1 done!
                        uses c-free
                        0 uses!
                        b.nblocks@ 1 + 24 ir_calloc preds!
                        0 pj!
                        while pj b.order.len@ u< do
                            b.order.data@ pj 3 shl + @ bi!
                            b.blocks@ bi IrBlock.[] pb!
                            pb.term@ 1 == or-if pb.term@ 2 == end if
                                preds pb.then_e.target@ IntVec.[] bi 2 * vec-push
                            end
                            pb.term@ 2 == if
                                preds pb.else_e.target@ IntVec.[] bi 2 * 1 + vec-push
                            end
                            1 pj+!
                        end
                        b.nblocks@ 1 + 1 ir_calloc under!
                        0 x_4!
                        while x_4 b.nblocks@ u< do
                            under x_4 + x_4 fr.d.nb@ u>= or-if fr.d.rpo@ x_4 3 shl + @ 0 < end 255 band u8!
                            1 x_4+!
                        end
                        0 x_5!
                        while x_5 fr.d.order.len@ u< do
                            fr.d.order.data@ x_5 3 shl + @ y!
                            under y + y ji == or-if y entry != and-if fr.d.idom@ y 3 shl + @ 0 >= end and-if fr.d.idom@ y 3 shl + @ y != end and-if under fr.d.idom@ y 3 shl + @ + u8@ 0 != end end 255 band u8!
                            1 x_5+!
                        end
                        b fr.past.addr under ji ir_past_readers readers!
                        0 k_2!
                        while k_2 fr.past.len@ u< do
                            1 k_2 63 min shl bit!
                            fr.r.addr IrRepair.size 0 fill-bytes
                            readers fr.r.readers!
                            b fr.r.b! preds fr.r.preds! ji fr.r.join! fr.past.data@ k_2 3 shl + @ fr.r.param! ai fr.r.from! which fr.r.which! fr.values.data@ k_2 3 shl + @ fr.r.value!
                            b.nblocks@ 1 + 8 ir_calloc fr.r.memo!
                            0 i_6!
                            while i_6 b.nblocks@ u< do
                                fr.r.memo@ i_6 3 shl + -1 !
                                1 i_6+!
                            end
                            fr.past.data@ k_2 3 shl + @ p_2!
                            b.values.len@ nvals!
                            0 pj_2!
                            while pj_2 b.order.len@ u< do
                                b.order.data@ pj_2 3 shl + @ ui!
                                readers ui 3 shl + @ bit band not if 1 elif ui ji == if 1 else under ui + u8@ not end if
                                    1 pj_2+! continue
                                end
                                b.blocks@ ui IrBlock.[] u!
                                0 i_7!
                                while i_7 u.insns.len@ u< do
                                    b.values.data@ u.insns.data@ i_7 3 shl + @ IrValue.[] v_2!
                                    v_2.a@ p_2 != and-if v_2.b@ p_2 != end and-if v_2.c@ p_2 != end if
                                        0 arg!
                                        0 x_6!
                                        while x_6 v_2.nargs@ < do
                                            arg x_6 v_2.args@[] p_2 == bor 0 != arg!
                                            1 x_6+!
                                        end
                                        arg not if
                                            1 i_7+! continue
                                        end
                                    end
                                    fr.r.addr ui ir_repair_start now!
                                    b.blocks@ ui IrBlock.[] u!
                                    b.values.data@ u.insns.data@ i_7 3 shl + @ IrValue.[] v_2!
                                    v_2.a@ p_2 == if
                                        now v_2.a!
                                    end
                                    v_2.b@ p_2 == if
                                        now v_2.b!
                                    end
                                    v_2.c@ p_2 == if
                                        now v_2.c!
                                    end
                                    0 x_7!
                                    while x_7 v_2.nargs@ < do
                                        x_7 v_2.args@[] p_2 == if
                                            x_7 now v_2.args![]
                                        end
                                        1 x_7+!
                                    end
                                    1 i_7+!
                                end
                                u.term@ 2 == if
                                    u.cond@ p_2 == if
                                        fr.r.addr ui ir_repair_start v_!
                                        b.blocks@ ui IrBlock.[] u!
                                        v_ u.cond!
                                    end
                                end
                                u.term@ 1 == or-if u.term@ 2 == end if
                                    0 i_8!
                                    while i_8 u.then_e.args.len@ u< do
                                        u.then_e.args.data@ i_8 3 shl + @ p_2 == if
                                            fr.r.addr ui ir_repair_start v__2!
                                            b.blocks@ ui IrBlock.[] u!
                                            u.then_e.args.data@ i_8 3 shl + v__2 !
                                        end
                                        1 i_8+!
                                    end
                                end
                                u.term@ 2 == if
                                    0 i_9!
                                    while i_9 u.else_e.args.len@ u< do
                                        u.else_e.args.data@ i_9 3 shl + @ p_2 == if
                                            fr.r.addr ui ir_repair_start v__3!
                                            b.blocks@ ui IrBlock.[] u!
                                            u.else_e.args.data@ i_9 3 shl + v__3 !
                                        end
                                        1 i_9+!
                                    end
                                end
                                u.term@ 3 == if
                                    0 i_10!
                                    while i_10 u.ret_vals.len@ u< do
                                        u.ret_vals.data@ i_10 3 shl + @ p_2 == if
                                            fr.r.addr ui ir_repair_start v__4!
                                            b.blocks@ ui IrBlock.[] u!
                                            u.ret_vals.data@ i_10 3 shl + v__4 !
                                        end
                                        1 i_10+!
                                    end
                                end
                                1 pj_2+!
                            end
                            nvals drop
                            fr.r.memo@ c-free
                            1 k_2+!
                        end
                        0 i_11!
                        while i_11 b.nblocks@ u< do
                            preds i_11 IntVec.[] vec-free
                            1 i_11+!
                        end
                        preds c-free
                        under c-free
                        readers c-free
                    else
                        1 dirty!
                        round 64 >= done!
                        ways e.target@ 3 shl + 1 +!
                        b fr.d.addr e.target@ ir_way_added
                        ways ji 3 shl + -1 +!
                        ways ji 3 shl + @ 1 == if
                            b ways ji ir_leads_to_join? if 1 done! end
                        end
                        ways ji 3 shl + @ not if
                            b uses ways ji ir_unreached
                            ways ai 3 shl + @ if 0 else ai entry != end if 1 done! end
                            while oi and-if oi b.order.len@ u>= or-if b.order.data@ oi 3 shl + @ ai != end end do -1 oi+! end
                        end
                    end
                    fr.past.addr vec-free
                    fr.values.addr vec-free
                end
                1 oi+!
            end
            b fr.d.addr ir_dom_free
            done if 0 else dirty not end if
                break
            end
            uses if
                fr.before.addr vec-init
                fr.before.addr b.order.len@ ir_ivec_room
                0 i_12!
                while i_12 b.order.len@ u< do
                    fr.before.addr b.order.data@ i_12 3 shl + @ vec-push
                    1 i_12+!
                end
                b ir_prune_unreachable
                fr.before.len@ b.order.len@ != if
                    b.nblocks@ 1 + 8 ir_calloc kept!
                    0 i_13!
                    while i_13 b.order.len@ u< do
                        kept b.order.data@ i_13 3 shl + @ 3 shl + 1 !
                        1 i_13+!
                    end
                    0 i_14!
                    while i_14 fr.before.len@ u< do
                        kept fr.before.data@ i_14 3 shl + @ 3 shl + @ not if
                            b uses b.blocks@ fr.before.data@ i_14 3 shl + @ IrBlock.[] -1 ir_block_uses_add
                        end
                        1 i_14+!
                    end
                    kept c-free
                end
                fr.before.addr vec-free
            else
                b ir_prune_unreachable
            end
        end
        ways c-free
        uses c-free
        fr.facts.addr vec-free
        cstk fr !
    end end
end

struct IrRotateLoopsFrame
    field d IrDom
    field copies IntVec
    field copy IrValue
    field then_e IrEdge
    field else_e IrEdge
end

[* | b:IrBuilder] -> [*]
word ir_rotate_loops
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0
    let b:IrBuilder n oi li latch:IrBlock hi head:IrBlock plain i k nv map v i_2 i_3 orig x i_4 cond i_5 x_2 i_6 x_3 fr:IrRotateLoopsFrame in
        cstk @ fr! cstk fr IrRotateLoopsFrame.size + !
        b fr.d.addr ir_dominators
        b.order.len@ n!
        0 oi!
        while oi n u< do
            b.order.data@ oi 3 shl + @ li!
            b.blocks@ li IrBlock.[] latch!
            latch.term@ 1 != if
                1 oi+! continue
            end
            latch.then_e.target@ hi!
            b.blocks@ hi IrBlock.[] head!
            # (one that is not a loop's as the graph was built is read past
            # it without parameters: ir_start_params)
            hi li == or-if head.loop@ not end or-if head.term@ 2 != end or-if head.insns.len@ 4 u> end or-if fr.d.addr hi li ir_dominates not end if
                1 oi+! continue
            end
            1 plain!
            0 i!
            while i head.insns.len@ u< and-if plain 0 != end do
                b.values.data@ head.insns.data@ i 3 shl + @ IrValue.[] IrValue.kind@ k!
                k ir_pure not and-if k ir_reads_memory not end if
                    0 plain!
                end
                k 14 == or-if k 15 == end if
                    0 plain!
                end
                1 i+!
            end
            plain not if
                1 oi+! continue
            end
            b.values.len@ sx32 nv!
            nv 1 + 8 ir_calloc map!
            0 v!
            while v nv < do
                map v 3 shl + v !
                1 v+!
            end
            0 i_2!
            while i_2 head.params.len@ u< do
                map head.params.data@ i_2 3 shl + @ 3 shl + latch.then_e.args.data@ i_2 3 shl + @ !
                1 i_2+!
            end
            fr.copies.addr vec-init
            0 i_3!
            while i_3 head.insns.len@ u< do
                b.blocks@ hi IrBlock.[] IrBlock.insns.data@ i_3 3 shl + @ orig!
                fr.copy.addr b.values.data@ orig IrValue.[] IrValue.size memmove
                li fr.copy.block!
                fr.copy.a@ 0 >= and-if fr.copy.a@ nv < end if
                    map fr.copy.a@ 3 shl + @ fr.copy.a!
                end
                fr.copy.b@ 0 >= and-if fr.copy.b@ nv < end if
                    map fr.copy.b@ 3 shl + @ fr.copy.b!
                end
                fr.copy.c@ 0 >= and-if fr.copy.c@ nv < end if
                    map fr.copy.c@ 3 shl + @ fr.copy.c!
                end
                0 x!
                while x fr.copy.nargs@ < do
                    x fr.copy.args@[] 0 >= and-if x fr.copy.args@[] nv < end if
                        x map x fr.copy.args@[] 3 shl + @ fr.copy.args![]
                    end
                    1 x+!
                end
                b.values.addr fr.copy.addr 120 vec-push-agg
                map orig 3 shl + b.values.len@ sx32 1 - !
                fr.copies.addr b.values.len@ sx32 1 - vec-push
                1 i_3+!
            end
            b.blocks@ li IrBlock.[] latch!
            b.blocks@ hi IrBlock.[] head!
            0 i_4!
            while i_4 fr.copies.len@ u< do
                latch.insns.addr fr.copies.data@ i_4 3 shl + @ vec-push
                1 i_4+!
            end
            fr.copies.addr vec-free
            head.cond@ cond!
            cond 0 >= and-if cond nv < end if
                map cond 3 shl + @ cond!
            end
            head.then_e.target@ fr.then_e.target!
            head.else_e.target@ fr.else_e.target!
            fr.then_e.args.addr vec-init
            fr.else_e.args.addr vec-init
            0 i_5!
            while i_5 head.then_e.args.len@ u< do
                head.then_e.args.data@ i_5 3 shl + @ x_2!
                x_2 0 >= and-if x_2 nv < end if
                    map x_2 3 shl + @ x_2!
                end
                fr.then_e.args.addr x_2 vec-push
                1 i_5+!
            end
            0 i_6!
            while i_6 head.else_e.args.len@ u< do
                head.else_e.args.data@ i_6 3 shl + @ x_3!
                x_3 0 >= and-if x_3 nv < end if
                    map x_3 3 shl + @ x_3!
                end
                fr.else_e.args.addr x_3 vec-push
                1 i_6+!
            end
            map c-free
            latch.then_e.args.addr vec-free
            2 latch.term!
            cond latch.cond!
            latch.then_e.addr fr.then_e.addr IrEdge.size memmove
            latch.else_e.addr fr.else_e.addr IrEdge.size memmove
            1 oi+!
        end
        b fr.d.addr ir_dom_free
        cstk fr !
    end
end

[* | b:IrBuilder] -> [*]
word ir_merge_blocks
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder merges entry gone passed:IntVec any preds oi bi blk:IrBlock ti t:IrBlock i k j oi_2 t_2:IrBlock i_2 v:IrValue x_ hops_ p_:IrValue x__2 hops__2 p__2:IrValue x__3 hops__3 p__3:IrValue x x__4 hops__4 p__4:IrValue x__5 hops__5 p__5:IrValue i_3 x__6 hops__6 p__6:IrValue i_4 x__7 hops__7 p__7:IrValue i_5 x__8 hops__8 p__8:IrValue i_6 in
        0 merges!
        b.order.len@ if b.order.data@ @ else -1 end entry!
        b.nblocks@ 1 + 8 ir_calloc gone!
        b.nblocks@ 1 + 24 ir_calloc passed!
        0 any!
        b ir_pred_counts preds!
        0 oi!
        while oi b.order.len@ u< and-if merges 64 < end do
            b.order.data@ oi 3 shl + @ bi!
            gone bi 3 shl + @ if
                1 oi+! continue
            end
            while merges 64 < do
                b.blocks@ bi IrBlock.[] blk!
                blk.term@ 1 != if
                    break
                end
                blk.then_e.target@ ti!
                ti bi == or-if ti entry == end or-if preds ti 3 shl + @ 1 != end or-if gone ti 3 shl + @ 0 != end if
                    break
                end
                b.blocks@ ti IrBlock.[] t!
                blk.then_e.args.len@ if
                    passed ti IntVec.[] blk.then_e.args.addr IntVec.size memmove
                    blk.then_e.args.addr vec-init
                    1 any!
                end
                0 i!
                while i t.insns.len@ u< do
                    b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] bi IrValue.block!
                    blk.insns.addr t.insns.data@ i 3 shl + @ vec-push
                    1 i+!
                end
                blk.then_e.args.addr vec-free
                t.term@ blk.term!
                t.cond@ blk.cond!
                blk.then_e.addr t.then_e.addr IrEdge.size memmove
                blk.else_e.addr t.else_e.addr IrEdge.size memmove
                t.ret_base@ blk.ret_base!
                blk.ret_vals.addr t.ret_vals.addr IntVec.size memmove
                t.ret_mem@ blk.ret_mem!
                t.ret_adj@ blk.ret_adj!
                t.ret_off@ blk.ret_off!
                t.then_e.args.addr vec-init
                t.else_e.args.addr vec-init
                t.ret_vals.addr vec-init
                0 t.term!
                gone ti 3 shl + 1 !
                1 merges+!
            end
            1 oi+!
        end
        preds c-free
        merges if
            b ir_changed
            0 k!
            0 j!
            while j b.order.len@ u< do
                gone b.order.data@ j 3 shl + @ 3 shl + @ not if
                    b.order.data@ k 1 k+! 3 shl + b.order.data@ j 3 shl + @ !
                end
                1 j+!
            end
            k b.order.len!
        end
        any if
            0 oi_2!
            while oi_2 b.order.len@ u< do
                b.blocks@ b.order.data@ oi_2 3 shl + @ IrBlock.[] t_2!
                0 i_2!
                while i_2 t_2.insns.len@ u< do
                    b.values.data@ t_2.insns.data@ i_2 3 shl + @ IrValue.[] v!
                    v.a@ x_!
                    0 hops_!
                    while x_ 0 >= and-if hops_ 1048576 < end do
                        b.values.data@ x_ IrValue.[] p_!
                        p_.kind@ 2 != or-if p_.block@ 0 < end or-if p_.block@ b.nblocks@ u>= end or-if p_.k@ 0 < end or-if p_.k@ passed p_.block@ IntVec.[] IntVec.len@ u>= end if
                            break
                        end
                        passed p_.block@ IntVec.[] IntVec.data@ p_.k@ 3 shl + @ x_!
                        1 hops_+!
                    end
                    x_ v.a!
                    v.b@ x__2!
                    0 hops__2!
                    while x__2 0 >= and-if hops__2 1048576 < end do
                        b.values.data@ x__2 IrValue.[] p__2!
                        p__2.kind@ 2 != or-if p__2.block@ 0 < end or-if p__2.block@ b.nblocks@ u>= end or-if p__2.k@ 0 < end or-if p__2.k@ passed p__2.block@ IntVec.[] IntVec.len@ u>= end if
                            break
                        end
                        passed p__2.block@ IntVec.[] IntVec.data@ p__2.k@ 3 shl + @ x__2!
                        1 hops__2+!
                    end
                    x__2 v.b!
                    v.c@ x__3!
                    0 hops__3!
                    while x__3 0 >= and-if hops__3 1048576 < end do
                        b.values.data@ x__3 IrValue.[] p__3!
                        p__3.kind@ 2 != or-if p__3.block@ 0 < end or-if p__3.block@ b.nblocks@ u>= end or-if p__3.k@ 0 < end or-if p__3.k@ passed p__3.block@ IntVec.[] IntVec.len@ u>= end if
                            break
                        end
                        passed p__3.block@ IntVec.[] IntVec.data@ p__3.k@ 3 shl + @ x__3!
                        1 hops__3+!
                    end
                    x__3 v.c!
                    0 x!
                    while x v.nargs@ < do
                        x v.args@[] x__4!
                        0 hops__4!
                        while x__4 0 >= and-if hops__4 1048576 < end do
                            b.values.data@ x__4 IrValue.[] p__4!
                            p__4.kind@ 2 != or-if p__4.block@ 0 < end or-if p__4.block@ b.nblocks@ u>= end or-if p__4.k@ 0 < end or-if p__4.k@ passed p__4.block@ IntVec.[] IntVec.len@ u>= end if
                                break
                            end
                            passed p__4.block@ IntVec.[] IntVec.data@ p__4.k@ 3 shl + @ x__4!
                            1 hops__4+!
                        end
                        x x__4 v.args![]
                        1 x+!
                    end
                    1 i_2+!
                end
                t_2.term@ 2 == if
                    t_2.cond@ x__5!
                    0 hops__5!
                    while x__5 0 >= and-if hops__5 1048576 < end do
                        b.values.data@ x__5 IrValue.[] p__5!
                        p__5.kind@ 2 != or-if p__5.block@ 0 < end or-if p__5.block@ b.nblocks@ u>= end or-if p__5.k@ 0 < end or-if p__5.k@ passed p__5.block@ IntVec.[] IntVec.len@ u>= end if
                            break
                        end
                        passed p__5.block@ IntVec.[] IntVec.data@ p__5.k@ 3 shl + @ x__5!
                        1 hops__5+!
                    end
                    x__5 t_2.cond!
                end
                t_2.term@ 1 == or-if t_2.term@ 2 == end if
                    0 i_3!
                    while i_3 t_2.then_e.args.len@ u< do
                        t_2.then_e.args.data@ i_3 3 shl + @ x__6!
                        0 hops__6!
                        while x__6 0 >= and-if hops__6 1048576 < end do
                            b.values.data@ x__6 IrValue.[] p__6!
                            p__6.kind@ 2 != or-if p__6.block@ 0 < end or-if p__6.block@ b.nblocks@ u>= end or-if p__6.k@ 0 < end or-if p__6.k@ passed p__6.block@ IntVec.[] IntVec.len@ u>= end if
                                break
                            end
                            passed p__6.block@ IntVec.[] IntVec.data@ p__6.k@ 3 shl + @ x__6!
                            1 hops__6+!
                        end
                        t_2.then_e.args.data@ i_3 3 shl + x__6 !
                        1 i_3+!
                    end
                end
                t_2.term@ 2 == if
                    0 i_4!
                    while i_4 t_2.else_e.args.len@ u< do
                        t_2.else_e.args.data@ i_4 3 shl + @ x__7!
                        0 hops__7!
                        while x__7 0 >= and-if hops__7 1048576 < end do
                            b.values.data@ x__7 IrValue.[] p__7!
                            p__7.kind@ 2 != or-if p__7.block@ 0 < end or-if p__7.block@ b.nblocks@ u>= end or-if p__7.k@ 0 < end or-if p__7.k@ passed p__7.block@ IntVec.[] IntVec.len@ u>= end if
                                break
                            end
                            passed p__7.block@ IntVec.[] IntVec.data@ p__7.k@ 3 shl + @ x__7!
                            1 hops__7+!
                        end
                        t_2.else_e.args.data@ i_4 3 shl + x__7 !
                        1 i_4+!
                    end
                end
                t_2.term@ 3 == if
                    0 i_5!
                    while i_5 t_2.ret_vals.len@ u< do
                        t_2.ret_vals.data@ i_5 3 shl + @ x__8!
                        0 hops__8!
                        while x__8 0 >= and-if hops__8 1048576 < end do
                            b.values.data@ x__8 IrValue.[] p__8!
                            p__8.kind@ 2 != or-if p__8.block@ 0 < end or-if p__8.block@ b.nblocks@ u>= end or-if p__8.k@ 0 < end or-if p__8.k@ passed p__8.block@ IntVec.[] IntVec.len@ u>= end if
                                break
                            end
                            passed p__8.block@ IntVec.[] IntVec.data@ p__8.k@ 3 shl + @ x__8!
                            1 hops__8+!
                        end
                        t_2.ret_vals.data@ i_5 3 shl + x__8 !
                        1 i_5+!
                    end
                end
                1 oi_2+!
            end
        end
        0 i_6!
        while i_6 b.nblocks@ u< do
            passed i_6 IntVec.[] vec-free
            1 i_6+!
        end
        passed c-free
        gone c-free
    end
end

struct IrPruneUnreachableFrame
    field work IntVec
    field succ int 2
end

[* | b:IrBuilder] -> [*]
word ir_prune_unreachable
    0 0 0 0 0 0 0
    let b:IrBuilder reached blk:IrBlock n i k oi fr:IrPruneUnreachableFrame in
        cstk @ fr! cstk fr IrPruneUnreachableFrame.size + !
        b.order.len@ not if
            cstk fr ! ret
        end
        b.nblocks@ 1 + 8 ir_calloc reached!
        fr.work.addr vec-init
        fr.work.addr b.order.data@ @ vec-push
        reached b.order.data@ @ 3 shl + 1 !
        while fr.work.len@ do
            b.blocks@ fr.work.addr ir_vec_pop IrBlock.[] blk!
            0 n!
            blk.term@ 1 == or-if blk.term@ 2 == end if
                n 1 n+! blk.then_e.target@ fr.succ![]
            end
            blk.term@ 2 == if
                n 1 n+! blk.else_e.target@ fr.succ![]
            end
            0 i!
            while i n < do
                i fr.succ@[] 0 >= and-if reached i fr.succ@[] 3 shl + @ not end if
                    reached i fr.succ@[] 3 shl + 1 !
                    fr.work.addr i fr.succ@[] vec-push
                end
                1 i+!
            end
        end
        0 k!
        0 oi!
        while oi b.order.len@ u< do
            reached b.order.data@ oi 3 shl + @ 3 shl + @ if
                b.order.data@ k 1 k+! 3 shl + b.order.data@ oi 3 shl + @ !
            end
            1 oi+!
        end
        k b.order.len@ != if b ir_changed end
        k b.order.len!
        fr.work.addr vec-free
        reached c-free
        cstk fr !
    end
end

struct IrThreadJumpsFrame
    field args IntVec
end

[* | b:IrBuilder] -> [*]
word ir_thread_jumps
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0
    let b:IrBuilder round changed uses oi blk:IrBlock e edge:IrEdge mid:IrBlock read_past i p own j i_2 x xv:IrValue i_3 i_4 fr:IrThreadJumpsFrame in
        cstk @ fr! cstk fr IrThreadJumpsFrame.size + !
        0 round!
        while round 8 < do
            0 changed!
            0 uses!
            0 oi!
            while oi b.order.len@ u< do
                b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] blk!
                0 e!
                while e 2 < do
                    blk.term@ 3 == or-if blk.term@ 0 == end if 1 elif e if blk.term@ 2 != else 0 end if
                        1 e+! continue
                    end
                    e if blk.else_e.addr else blk.then_e.addr end edge!
                    b.blocks@ edge.target@ IrBlock.[] mid!
                    edge.target@ b.order.data@ oi 3 shl + @ == or-if mid.insns.len@ 0 != end or-if mid.term@ 1 != end or-if mid.then_e.target@ edge.target@ == end if
                        1 e+! continue
                    end
                    uses not if
                        b ir_use_counts uses!
                    end
                    0 read_past!
                    0 i!
                    while i mid.params.len@ u< and-if read_past not end do
                        mid.params.data@ i 3 shl + @ p!
                        0 own!
                        0 j!
                        while j mid.then_e.args.len@ u< do
                            mid.then_e.args.data@ j 3 shl + @ p == own+!
                            1 j+!
                        end
                        uses p 3 shl + @ own > read_past!
                        1 i+!
                    end
                    read_past if
                        1 e+! continue
                    end
                    fr.args.addr vec-init
                    0 i_2!
                    while i_2 mid.then_e.args.len@ u< do
                        mid.then_e.args.data@ i_2 3 shl + @ x!
                        b.values.data@ x IrValue.[] xv!
                        xv.kind@ 2 == and-if xv.block@ edge.target@ == end if
                            edge.args.data@ xv.k@ 3 shl + @ x!
                        end
                        fr.args.addr x vec-push
                        1 i_2+!
                    end
                    0 i_3!
                    while i_3 edge.args.len@ u< do
                        uses edge.args.data@ i_3 3 shl + @ 3 shl + dup @ 1 - !
                        1 i_3+!
                    end
                    0 i_4!
                    while i_4 fr.args.len@ u< do
                        uses fr.args.data@ i_4 3 shl + @ 3 shl + dup @ 1 + !
                        1 i_4+!
                    end
                    edge.args.addr vec-free
                    edge.args.addr fr.args.addr IntVec.size memmove
                    mid.then_e.target@ edge.target!
                    1 changed!
                    b ir_changed
                    1 e+!
                end
                1 oi+!
            end
            uses c-free
            changed not if
                break
            end
            1 round+!
        end
        b ir_prune_unreachable
        cstk fr !
    end
end

# The arguments of e, an edge out of mid, for a block that went to mid by way: what it gave
# for mid's parameters in their place.
[*, b:IrBuilder, e:IrEdge, mid:int, way:IrEdge, uses:ptr | to:IrEdge] -> [*]
word ir_edge_past
    let b:IrBuilder e:IrEdge mid way:IrEdge uses to:IrEdge in
        e.target@ to.target!
        to.args.addr vec-init
        e.args.len@ for i in
            e.args.data@ i 3 shl + @ let x in
                b.values.data@ x IrValue.[] let v:IrValue in
                    v.kind@ 2 == and-if v.block@ mid == end if way.args.data@ v.k@ 3 shl + @ x! end
                end
                to.args.addr x vec-push
                uses x 3 shl + 1 +!
            end
        end
    end
end

# The edge's arguments that are the value.
[*, e:IrEdge | v:int] -> [* | n:int]
word ir_edge_reads
    let e:IrEdge v in
        0 let n in e.args.len@ for i in e.args.data@ i 3 shl + @ v == if 1 n+! end end n end
    end
end

# The block makes nothing (a constant has no place: it may stay there).
[*, b:IrBuilder | t:IrBlock] -> [* | bool]
word ir_only_consts?
    let b:IrBuilder t:IrBlock in
        t.insns.len@ for i in b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] IrValue.kind@ 0 != if 0 ret end end
        1
    end
end

struct IrThreadTestsFrame
    field then_e IrEdge
    field else_e IrEdge
end

# A block that jumps to one which only tests what it is given makes the test itself: a
# comparison is then followed by its jump, and not made a number that is tested.  (Not
# back to a loop's start; not where the parameters are read further on.)
[* | b:IrBuilder] -> [*]
word ir_thread_tests
    0 0 0 0 0 0 0
    let b:IrBuilder uses at oi bi t:IrBlock mid:IrBlock fr:IrThreadTestsFrame in
        cstk @ fr! cstk fr IrThreadTestsFrame.size + !
        # (a block -> its place in the order)
        b.nblocks@ 1 + 8 ir_calloc at!
        b.order.len@ for i in at b.order.data@ i 3 shl + @ 3 shl + i ! end
        while oi b.order.len@ u< do
            b.order.data@ oi 3 shl + @ bi!
            1 oi+!
            b.blocks@ bi IrBlock.[] t!
            t.term@ 1 != if continue end
            b.blocks@ t.then_e.target@ IrBlock.[] mid!
            mid.term@ 2 == and-if b mid ir_only_consts? end and-if mid.cond@ 0 >= end and-if at t.then_e.target@ 3 shl + @ oi >= end not if continue end
            b.values.data@ mid.cond@ IrValue.[] let c:IrValue in
                c.kind@ 2 == and-if c.block@ t.then_e.target@ == end not if continue end
                uses 0 == if b ir_use_counts uses! end
                0 let past in
                    mid.params.len@ for i in
                        mid.params.data@ i 3 shl + @ let p in
                            uses p 3 shl + @ mid.cond@ p == mid.then_e.addr p ir_edge_reads + mid.else_e.addr p ir_edge_reads + > if 1 past! end
                        end
                    end
                    past if continue end
                end
                # (another value is tested as well there as here)
                t.then_e.args.data@ c.k@ 3 shl + @ let given in
                    b given ir_is_flag 0 != and-if uses given 3 shl + @ 1 == end and-if b.values.data@ given IrValue.[] IrValue.block@ bi == end not if continue end
                end
                b mid.then_e.addr t.then_e.target@ t.then_e.addr uses fr.then_e.addr ir_edge_past
                b mid.else_e.addr t.then_e.target@ t.then_e.addr uses fr.else_e.addr ir_edge_past
                t.then_e.args.data@ c.k@ 3 shl + @ dup t.cond! 3 shl uses + 1 +!
                t.then_e.args.len@ for i in uses t.then_e.args.data@ i 3 shl + @ 3 shl + -1 +! end
                t.then_e.args.addr vec-free
                t.then_e.addr fr.then_e.addr IrEdge.size memmove
                t.else_e.addr fr.else_e.addr IrEdge.size memmove
                2 t.term!
                b ir_changed
            end
        end
        uses if uses c-free b ir_prune_unreachable end
        at c-free
        cstk fr !
    end
end

struct IrEdgeCopyFrame
    field c IrEdge
end

[* | e:IrEdge] -> [* | r:IrEdge]
word ir_edge_copy
    0 0
    let e:IrEdge i fr:IrEdgeCopyFrame in
        cstk @ fr! cstk fr IrEdgeCopyFrame.size + !
        e.target@ fr.c.target!
        fr.c.args.addr vec-init
        0 i!
        while i e.args.len@ u< do
            fr.c.args.addr e.args.data@ i 3 shl + @ vec-push
            1 i+!
        end
        ir_edge_copy__ret fr.c.addr IrEdge.size memmove cstk fr ! ir_edge_copy__ret ret
    end
end

struct IrSplitBranchFrame
    field t IrEdge
end

[*, b:IrBuilder, xi:int, uses:ptr | made:IntVec] -> [*]
word ir_split_branch
    0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder xi uses made:IntVec x:IrBlock c cv:IrValue and first second ni n:IrBlock i kind to_n:IrEdge fr:IrSplitBranchFrame in 0 let k in
        cstk @ fr! cstk fr IrSplitBranchFrame.size + !
        begin
            b.blocks@ xi IrBlock.[] x!
            while x.insns.len@ and-if b.values.data@ x.insns.data@ x.insns.len@ 1 - 3 shl + @ IrValue.[] IrValue.kind@ 0 == end and-if x.insns.data@ x.insns.len@ 1 - 3 shl + @ x.cond@ != end do
                -1 x.insns.len+!
            end
            x.term@ 2 != or-if x.cond@ 0 < end or-if x.insns.len@ not end or-if x.insns.data@ x.insns.len@ 1 - 3 shl + @ x.cond@ != end or-if uses x.cond@ 3 shl + @ 1 != end or-if x.then_e.target@ x.else_e.target@ == end if
                cstk fr ! ret
            end
            x.cond@ c!
            b.values.data@ c IrValue.[] cv!
            0 k!
            cv.kind@ 16 == and-if cv.k@ 0 == or-if cv.k@ 1 == end end and-if b cv.b@ &k ir_is_const 0 != end and-if k 0 == end and-if cv.a@ 0 >= end and-if b cv.a@ 0 ir_is_const not end if
                cv.a@ x.cond!
                cv.k@ 0 == if
                    fr.t.addr x.then_e.addr IrEdge.size memmove
                    x.then_e.addr x.else_e.addr IrEdge.size memmove
                    x.else_e.addr fr.t.addr IrEdge.size memmove
                end
                -1 x.insns.len+!
                b c ir_kill
                continue
            end
            cv.kind@ 6 == and-if b cv.a@ ir_is_flag 0 != end and-if b cv.b@ ir_is_flag 0 != end and!
            and not and-if cv.kind@ 7 != end if
                cstk fr ! ret
            end
            cv.a@ first!
            cv.b@ second!
            first 0 < or-if second 0 < end or-if b first 0 ir_is_const 0 != end or-if b second 0 ir_is_const 0 != end if
                cstk fr ! ret
            end
            -1 x.insns.len+!
            b c ir_kill
            b 0 ir_new_block ni!
            b.blocks@ xi IrBlock.[] x!
            b.blocks@ ni IrBlock.[] n!
            2 n.term!
            second n.cond!
            n.then_e.addr x.then_e.addr ir_edge_copy IrEdge.size memmove
            n.else_e.addr x.else_e.addr ir_edge_copy IrEdge.size memmove
            uses second 3 shl + @ 1 == if
                0 i!
                while i x.insns.len@ u< do
                    x.insns.data@ i 3 shl + @ second != if
                        1 i+! continue
                    end
                    b.values.data@ second IrValue.[] IrValue.kind@ kind!
                    kind 16 != and-if kind 6 != end and-if kind 7 != end if
                        break
                    end
                    x.insns.data@ i 3 shl + x.insns.data@ i 1 + 3 shl + x.insns.len@ i - 1 - 8 * c-memmove drop
                    -1 x.insns.len+!
                    n.insns.addr second vec-push
                    b.values.data@ second IrValue.[] ni IrValue.block!
                    break
                end
            end
            and if x.then_e.addr else x.else_e.addr end to_n!
            to_n.args.addr vec-free
            ni to_n.target!
            to_n.args.addr vec-init
            first x.cond!
            made ni vec-push
        again
    end end
end
