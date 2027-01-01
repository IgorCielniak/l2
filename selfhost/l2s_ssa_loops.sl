# Loops that count, and the stack's cells they keep made values.

struct IrCountLoopsFrame
    field d IrDom
    field facts IntVec
end

[* | b:IrBuilder] -> [*]
word ir_count_loops
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0
    let b:IrBuilder zero oi bi t:IrBlock c:IrValue x xv:IrValue p h at ok back oj qi q:IrBlock e edge:IrEdge a fr:IrCountLoopsFrame in 0 0 let k ka in
        cstk @ fr! cstk fr IrCountLoopsFrame.size + !
        b 0 ir_const zero!
        b fr.d.addr ir_dominators
        fr.facts.addr vec-init
        0 oi!
        while oi b.order.len@ u< do
            b.order.data@ oi 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] t!
            t.term@ 2 != or-if t.cond@ 0 < end or-if t.then_e.target@ t.else_e.target@ == end if
                1 oi+! continue
            end
            b.values.data@ t.cond@ IrValue.[] c!
            0 k!
            c.kind@ 16 != or-if c.k@ 3 != end or-if c.a@ 0 < end or-if b c.b@ &k ir_is_const not end or-if k 0 != end if
                1 oi+! continue
            end
            c.a@ x!
            b.values.data@ x IrValue.[] xv!
            xv.kind@ 3 != if
                1 oi+! continue
            end
            -1 p!
            b xv.b@ &k ir_is_const and-if k -1 == end if
                xv.a@ p!
            else
                b xv.a@ &k ir_is_const and-if k -1 == end if
                    xv.b@ p!
                end
            end
            p 0 < or-if b.values.data@ p IrValue.[] IrValue.kind@ 2 != end if
                1 oi+! continue
            end
            b.values.data@ p IrValue.[] IrValue.block@ h!
            b.values.data@ p IrValue.[] IrValue.k@ sx32 at!
            1 ok!
            0 back!
            0 oj!
            while oj b.order.len@ u< and-if ok 0 != end do
                b.order.data@ oj 3 shl + @ qi!
                b.blocks@ qi IrBlock.[] q!
                0 e!
                while e 2 < and-if ok 0 != end do
                    q.term@ 3 == or-if q.term@ 0 == end if 1 elif e if q.term@ 2 != else 0 end if
                        1 e+! continue
                    end
                    e if q.else_e.addr else q.then_e.addr end edge!
                    edge.target@ h != if
                        1 e+! continue
                    end
                    at edge.args.len@ u>= if
                        0 ok!
                        break
                    end
                    edge.args.data@ at 3 shl + @ a!
                    qi bi == and-if e 0 == end and-if a x == end if
                        1 back!
                        1 e+! continue
                    end
                    0 ka!
                    b a &ka ir_is_const if
                        ka 1 < if
                            0 ok!
                        end
                        1 e+! continue
                    end
                    b fr.d.addr qi fr.facts.addr ir_block_facts
                    q.term@ 2 == and-if q.cond@ 0 >= end and-if q.then_e.target@ q.else_e.target@ != end if
                        fr.facts.addr q.cond@ vec-push
                        fr.facts.addr e if 0 else 1 end vec-push
                    end
                    b fr.facts.addr -1 a zero 3 ir_decide 1 != if
                        0 ok!
                    end
                    1 e+!
                end
                1 oj+!
            end
            ok and-if back 0 != end not if
                g_ir_ctx_dom fr.d.addr !
                g_ir_ctx_blk bi !
                b x ir_nonneg ok! ok back!
                g_ir_ctx_dom 0 !
            end
            ok and-if back 0 != end if
                b.values.data@ t.cond@ IrValue.[] 1 IrValue.k!
            end
            1 oi+!
        end
        fr.facts.addr vec-free
        b fr.d.addr ir_dom_free
        cstk fr !
    end end
end

struct IrLinGetFrame
    field l IrLin
end

[*, b:IrBuilder, hi:int, lin:IrLin, have:ptr, v:int | out_:IrLin] -> [* | r:bool]
word ir_lin_get
    0
    let b:IrBuilder hi lin:IrLin have v out_:IrLin fr:IrLinGetFrame in 0 let k in
        cstk @ fr! cstk fr IrLinGetFrame.size + !
        0 k!
        fr.l.addr IrLin.size 0 fill-bytes
        -1 fr.l.inv! -1 fr.l.acc! 1 fr.l.ki! -1 fr.l.inv2!
        v 0 < if
            0 cstk fr ! ret
        end
        b v &k ir_is_const if
            k fr.l.k0!
        else
            b.values.data@ v IrValue.[] IrValue.block@ hi == if
                have v 3 shl + @ not if
                    0 cstk fr ! ret
                end
                fr.l.addr lin v IrLin.[] IrLin.size memmove
            else
                v fr.l.inv!
            end
        end
        out_ fr.l.addr IrLin.size memmove
        1 cstk fr ! ret
    end end
end

struct IrLinAddFrame
    field x IrLin
    field y IrLin
    field vs int 4
    field ks int 4
    field r IrLin
end

[*, x_in:IrLin, y_in:IrLin, sign:int | out_:IrLin] -> [* | r:bool]
word ir_lin_add
    0 0 0 0 0 0 0
    let x_in y_in sign out_:IrLin kc k0 m n i j fr:IrLinAddFrame in
        cstk @ fr! cstk fr IrLinAddFrame.size + !
        fr.x.addr x_in IrLin.size memmove
        fr.y.addr y_in IrLin.size memmove
        sign 0 < and-if fr.y.acc@ 0 >= end if
            0 cstk fr ! ret
        end
        fr.x.acc@ 0 >= and-if fr.y.acc@ 0 >= end if
            0 cstk fr ! ret
        end
        fr.y.kc@ kc!
        fr.y.k0@ k0!
        sign 0 < if -1 else 1 end m!
        fr.vs.addr 32 0 fill-bytes
        0 fr.x.inv@ fr.vs![] 1 fr.x.inv2@ fr.vs![] 2 fr.y.inv@ fr.vs![] 3 fr.y.inv2@ fr.vs![]
        fr.ks.addr 32 0 fill-bytes
        0 fr.x.ki@ fr.ks![] 1 fr.x.k2@ fr.ks![] 2 m fr.y.ki@ * fr.ks![] 3 m fr.y.k2@ * fr.ks![]
        fr.r.addr IrLin.size 0 fill-bytes
        -1 fr.r.inv! -1 fr.r.acc! 1 fr.r.ki! -1 fr.r.inv2!
        0 n!
        0 i!
        while i 4 < do
            i fr.vs@[] 0 < if
                1 i+! continue
            end
            i 1 + j!
            while j 4 < do
                j fr.vs@[] i fr.vs@[] == if
                    i fr.ks[] dup @ j fr.ks@[] + !
                    j -1 fr.vs![]
                end
                1 j+!
            end
            i fr.ks@[] not if
                1 i+! continue
            end
            n 2 == if
                0 cstk fr ! ret
            end
            n 1 n+! if
                i fr.vs@[] fr.r.inv2!
                i fr.ks@[] fr.r.k2!
            else
                i fr.vs@[] fr.r.inv!
                i fr.ks@[] fr.r.ki!
            end
            1 i+!
        end
        fr.x.kc@ m kc * + fr.r.kc!
        fr.x.k0@ m k0 * + fr.r.k0!
        fr.x.acc@ 0 >= if fr.x.acc@ else fr.y.acc@ end fr.r.acc!
        out_ fr.r.addr IrLin.size memmove
        1 cstk fr ! ret
    end
end
wrapping

struct IrLinScaleFrame
    field x IrLin
end

[*, x_in:IrLin, k:int | out_:IrLin] -> [* | r:bool]
word ir_lin_scale
    0 0
    let x_in k out_:IrLin m fr:IrLinScaleFrame in
        cstk @ fr! cstk fr IrLinScaleFrame.size + !
        fr.x.addr x_in IrLin.size memmove
        fr.x.acc@ 0 >= if
            0 cstk fr ! ret
        end
        k m!
        fr.x.kc@ m * fr.x.kc!
        fr.x.k0@ m * fr.x.k0!
        fr.x.ki@ m * fr.x.ki!
        fr.x.k2@ m * fr.x.k2!
        fr.x.inv@ 0 >= and-if fr.x.ki@ not end if
            -1 fr.x.inv!
        end
        fr.x.inv2@ 0 >= and-if fr.x.k2@ not end if
            -1 fr.x.inv2!
        end
        fr.x.inv@ 0 < and-if fr.x.inv2@ 0 >= end if
            fr.x.inv2@ fr.x.inv!
            fr.x.k2@ fr.x.ki!
            -1 fr.x.inv2!
            0 fr.x.k2!
        end
        out_ fr.x.addr IrLin.size memmove
        1 cstk fr ! ret
    end
end
wrapping

struct IrLinPlainFrame
    field x IrLin
end

[* | x_in:IrLin] -> [* | r:bool]
word ir_lin_plain
    0
    let x_in fr:IrLinPlainFrame in
        cstk @ fr! cstk fr IrLinPlainFrame.size + !
        fr.x.addr x_in IrLin.size memmove
        fr.x.inv2@ 0 < and-if fr.x.inv@ 0 < or-if fr.x.ki@ 1 == end end cstk fr ! ret
    end
end

struct IrAddrLinFrame
    field la IrLin
    field lc IrLin
end

[*, b:IrBuilder, hi:int, lin:IrLin, have:ptr, m:int | out_:IrLin] -> [* | r:bool]
word ir_addr_lin
    0 0
    let b:IrBuilder hi lin:IrLin have m out_:IrLin mv:IrValue fr:IrAddrLinFrame in
        cstk @ fr! cstk fr IrAddrLinFrame.size + !
        b.values.data@ m IrValue.[] mv!
        fr.lc.addr IrLin.size 0 fill-bytes
        -1 fr.lc.inv! -1 fr.lc.acc! 1 fr.lc.ki! -1 fr.lc.inv2!
        mv.label@ or-if b hi lin have mv.a@ fr.la.addr ir_lin_get not end if
            0 cstk fr ! ret
        end
        mv.c@ 0 >= and-if b hi lin have mv.c@ fr.lc.addr ir_lin_get not if 1 elif mv.scale@ 1 != if fr.lc.addr mv.scale@ fr.lc.addr ir_lin_scale not else 0 end or-if fr.la.addr fr.lc.addr 1 fr.la.addr ir_lin_add not end end if
            0 cstk fr ! ret
        end
        mv.disp@ fr.la.k0+!
        out_ fr.la.addr IrLin.size memmove
        1 cstk fr ! ret
    end
end
wrapping

[*, b:IrBuilder, hi:int, insns:IntVec, int, vs:ptr, ks:ptr, n:int | k0:int] -> [* | r:int]
word ir_cf_sum
    0 0 0
    let b:IrBuilder hi insns:IntVec x vs ks n k0 i j k in
        0 i!
        while i n < do
            vs i 3 shl + @ 0 < if
                1 i+! continue
            end
            i 1 + j!
            while j n < do
                vs j 3 shl + @ vs i 3 shl + @ == if
                    ks i 3 shl + ks i 3 shl + @ ks j 3 shl + @ + !
                    vs j 3 shl + -1 !
                end
                1 j+!
            end
            ks i 3 shl + @ k!
            k not if
                1 i+! continue
            end
            k 1 == if
                b hi insns 3 x vs i 3 shl + @ ir_cf_make x!
            else
                k -1 == if
                    b hi insns 4 x vs i 3 shl + @ ir_cf_make x!
                else
                    k 0 < and-if k -9223372036854775808 != end if
                        b hi insns 4 x b hi insns 5 vs i 3 shl + @ b k neg ir_const ir_cf_make ir_cf_make x!
                    else
                        b hi insns 3 x b hi insns 5 vs i 3 shl + @ b k ir_const ir_cf_make ir_cf_make x!
                    end
                end
            end
            1 i+!
        end
        b hi insns 3 x b k0 ir_const ir_cf_make ret
    end
end
wrapping

[*, b:IrBuilder, hi:int, insns:IntVec, kind:int, int | y:int] -> [* | r:int]
word ir_cf_make
    0 0 0 0
    let b:IrBuilder hi insns:IntVec kind x y cx cy t v in 0 0 0 let p q r_ in
        0 p!
        0 q!
        0 r_!
        b x &p ir_is_const cx!
        b y &q ir_is_const cy!
        cx and-if cy 0 != end and-if kind p q 0 &r_ ir_eval 0 != end if
            b r_ ir_const ret
        end
        cx and-if cy not end and-if kind 3 == or-if kind 5 == end or-if kind 6 == end end if
            x t!
            y x!
            t y!
            p q!
            1 cy!
        end
        cy and-if q 0 == end and-if kind 3 == or-if kind 4 == end or-if kind 10 == end end if
            x ret
        end
        cy and-if q 1 == end and-if kind 5 == end if
            x ret
        end
        cy and-if q 0 == end and-if kind 5 == or-if kind 6 == end end if
            b 0 ir_const ret
        end
        b kind x y 0 ir_value v!
        b.values.data@ v IrValue.[] hi IrValue.block!
        insns v vec-push
        v ret
    end end
end

# The value, or if it is one of block hi's first nv parameters what from has
# in its place; -1 for none.
[*, b:IrBuilder, hi:int, nv:int, from:IntVec | v:int] -> [* | v:int]
word ir_param_from
    let b:IrBuilder hi nv from:IntVec v in
        v 0 < if -1 ret end
        b.values.data@ v IrValue.[]
        let val:IrValue in
            val.kind@ 2 == val.block@ hi == and v nv sx32 < and if from.data@ val.k@ 3 shl + @ else v end
        end
    end
end

struct IrCloseLoopsFrame
    field d IrDom
    field facts IntVec
    field made IntVec
    field np IntVec
    field l IrLin
    field x IrLin
    field y IrLin
    field r IrLin
    field fv IrLin
    field fa IrLin
    field ca IrLin
    field l_2 IrLin
    field l_3 IrLin
    field st IrLin
    field from IntVec
    field l_4 IrLin
    field st_2 IrLin
    field at int 2
    field l_5 IrLin
    field vs int 3
    field ks int 3
    field vs_2 int 3
    field ks_2 int 3
    field keep IrEdge
end

[* | b:IrBuilder] -> [*]
word ir_close_loops
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0
    let b:IrBuilder zero changed oi hi h:IrBlock back_then back_else c cv:IrValue xv:IrValue pc ic back:IrEdge out_:IrEdge ok only:IrEdge ways oj qi q:IrBlock e edge:IrEdge a nv lin:IrLin step:IrLin have fill load i p i_2 v val:IrValue sw side o w lv:IrValue fvv:IrValue w_2 na i_3 p_2 w_3 side_2 na_2 needed need_sum oj_2 qi_2 q_2:IrBlock i_4 v_2:IrValue t_ t__2 t__3 x t__4 t__5 i_5 t__6 i_6 t__7 i_7 t__8 i_8 t__9 v_3 i_9 p_3 i_10 n n1 sum e_2 u w_4 full i_11 v_4 k0 inv r j t part m_2 x_2 down y si w_5 side_3 x_3 f sv:IrValue w_6 start val_2 f_2 sv_2:IrValue kept i_12 x_4 i_13 i_14 i_15 fr:IrCloseLoopsFrame in 0 0 0 0 0 0 let k ka m kn kn_2 kn_3 in
        cstk @ fr! cstk fr IrCloseLoopsFrame.size + !
        b.order.len@ 2 u< if
            cstk fr ! ret
        end
        b 0 ir_const zero!
        b fr.d.addr ir_dominators
        fr.facts.addr vec-init
        fr.made.addr vec-init
        fr.np.addr vec-init
        0 changed!
        1 oi!
        while oi b.order.len@ u< do
            b.order.data@ oi 3 shl + @ hi!
            b.blocks@ hi IrBlock.[] h!
            h.term@ 2 != or-if h.cond@ 0 < end if
                1 oi+! continue
            end
            h.then_e.target@ hi == back_then!
            h.else_e.target@ hi == back_else!
            back_then back_else == if
                1 oi+! continue
            end
            h.cond@ c!
            0 k!
            b.values.data@ c IrValue.[] cv!
            cv.kind@ 16 == if
                cv.block@ hi != or-if b cv.b@ &k ir_is_const not end or-if k 0 != end if
                    1 oi+! continue
                end
                cv.k@ 1 == and-if back_then 0 != end if 1 elif cv.k@ 0 == if back_else 0 != else 0 end not if
                    1 oi+! continue
                end
                cv.a@ c!
            else
                back_then not if
                    1 oi+! continue
                end
            end
            c 0 < if
                1 oi+! continue
            end
            b.values.data@ c IrValue.[] xv!
            xv.kind@ 3 != or-if xv.block@ hi != end if
                1 oi+! continue
            end
            -1 pc!
            b xv.b@ &k ir_is_const and-if k -1 == end if
                xv.a@ pc!
            else
                b xv.a@ &k ir_is_const and-if k -1 == end if
                    xv.b@ pc!
                end
            end
            pc 0 < or-if b.values.data@ pc IrValue.[] IrValue.kind@ 2 != end or-if b.values.data@ pc IrValue.[] IrValue.block@ hi != end if
                1 oi+! continue
            end
            b.values.data@ pc IrValue.[] IrValue.k@ sx32 ic!
            back_then if h.then_e.addr else h.else_e.addr end back!
            back_then if h.else_e.addr else h.then_e.addr end out_!
            back.args.len@ h.params.len@ != or-if ic h.params.len@ u>= end or-if h.params.data@ ic 3 shl + @ pc != end or-if back.args.data@ ic 3 shl + @ c != end if
                1 oi+! continue
            end
            1 ok!
            0 only!
            0 ways!
            0 oj!
            while oj b.order.len@ u< and-if ok 0 != end do
                b.order.data@ oj 3 shl + @ qi!
                b.blocks@ qi IrBlock.[] q!
                0 e!
                while e 2 < and-if ok 0 != end do
                    q.term@ 3 == or-if q.term@ 0 == end if 1 elif e if q.term@ 2 != else 0 end if
                        1 e+! continue
                    end
                    e if q.else_e.addr else q.then_e.addr end edge!
                    edge.target@ hi != or-if edge back == end if
                        1 e+! continue
                    end
                    edge only!
                    1 ways+!
                    ic edge.args.len@ u>= if
                        0 ok!
                        break
                    end
                    edge.args.data@ ic 3 shl + @ a!
                    0 ka!
                    b a &ka ir_is_const if
                        ka 1 < if
                            0 ok!
                        end
                        1 e+! continue
                    end
                    fr.d.rpo@ qi 3 shl + @ 0 < if
                        1 e+! continue
                    end
                    b fr.d.addr qi fr.facts.addr ir_block_facts
                    q.term@ 2 == and-if q.cond@ 0 >= end and-if q.then_e.target@ q.else_e.target@ != end if
                        fr.facts.addr q.cond@ vec-push
                        fr.facts.addr e if 0 else 1 end vec-push
                    end
                    b fr.facts.addr -1 a zero 3 ir_decide 1 != if
                        0 ok!
                    end
                    1 e+!
                end
                1 oj+!
            end
            ok not or-if ways not end if
                1 oi+! continue
            end
            b.values.len@ nv!
            nv 1 + 48 ir_calloc lin!
            h.params.len@ 1 + 48 ir_calloc step!
            nv 1 + 8 ir_calloc have!
            -1 fill!
            -1 load!
            0 i!
            while i h.params.len@ u< do
                h.params.data@ i 3 shl + @ p!
                fr.l.addr IrLin.size 0 fill-bytes
                -1 fr.l.inv! -1 fr.l.acc! 1 fr.l.ki! -1 fr.l.inv2!
                p pc == if
                    1 fr.l.kc!
                else
                    back.args.data@ i 3 shl + @ p == if
                        p fr.l.inv!
                    else
                        p fr.l.acc!
                    end
                end
                lin p IrLin.[] fr.l.addr IrLin.size memmove
                have p 3 shl + 1 !
                1 i+!
            end
            0 i_2!
            while i_2 h.insns.len@ u< and-if ok 0 != end do
                h.insns.data@ i_2 3 shl + @ v!
                b.values.data@ v IrValue.[] val!
                val.kind@ 0 == if 1 elif v h.cond@ == if v c != else 0 end if
                    1 i_2+! continue
                end
                fr.r.addr IrLin.size 0 fill-bytes
                -1 fr.r.inv! -1 fr.r.acc! 1 fr.r.ki! -1 fr.r.inv2!
                0 m!
                val.kind@ sw!
                sw
                dup 3 == over 4 == or if drop 0 else
                dup 5 == over 9 == or if drop 1 else
                dup 19 == over 20 == or if drop val.k@ if 4 else 2 end else
                dup 17 == over 18 == or if drop val.k@ if 4 else 3 end else
                drop 4
                end end end end
                sw!
                sw 0 == if
                    b hi lin have val.a@ fr.x.addr ir_lin_get and-if b hi lin have val.b@ fr.y.addr ir_lin_get 0 != end and-if fr.x.addr fr.y.addr val.kind@ 3 == if 1 else -1 end fr.r.addr ir_lin_add 0 != end ok!
                    -1 sw!
                end
                sw 1 == if
                    0 ok!
                    0 side!
                    while side 2 < and-if ok not end do
                        side if val.a@ else val.b@ end o!
                        side if val.b@ else val.a@ end w!
                        side and-if val.kind@ 9 == end if
                            break
                        end
                        b o &m ir_is_const not or-if b hi lin have w fr.x.addr ir_lin_get not end if
                            1 side+! continue
                        end
                        val.kind@ 9 == if
                            1 m 63 band shl m!
                        end
                        fr.x.addr m fr.r.addr ir_lin_scale ok!
                        1 side+!
                    end
                    -1 sw!
                end
                sw 2 == if
                    fill 0 < and-if val.label@ not end ok!
                    v fill!
                    1 i_2+! continue
                end
                sw 3 == if
                    load 0 < and-if fill 0 < end and-if val.label@ not end ok!
                    v load!
                    1 i_2+! continue
                end
                sw 4 == if
                    0 ok!
                end
                ok if
                    lin v IrLin.[] fr.r.addr IrLin.size memmove
                    have v 3 shl + 1 !
                end
                1 i_2+!
            end
            fr.fv.addr IrLin.size 0 fill-bytes
            -1 fr.fv.inv! -1 fr.fv.acc! 1 fr.fv.ki! -1 fr.fv.inv2!
            fr.fa.addr fr.fv.addr IrLin.size memmove
            fr.ca.addr fr.fv.addr IrLin.size memmove
            ok and-if load 0 >= end if
                b.values.data@ load IrValue.[] lv!
                fill 0 >= and-if b.values.data@ fill IrValue.[] IrValue.b@ load == end and-if lv.kind@ 17 == b.values.data@ fill IrValue.[] IrValue.kind@ 19 == == end ok!
            end
            ok and-if fill 0 >= end and-if load 0 < end if
                b.values.data@ fill IrValue.[] fvv!
                fvv.kind@ 19 == if 8 else 1 end w_2!
                0 kn!
                b hi lin have fill fr.fa.addr ir_addr_lin and-if b hi lin have fvv.b@ fr.fv.addr ir_lin_get 0 != end and-if fr.fa.acc@ 0 < end and-if fr.fa.kc@ w_2 == or-if fr.fa.kc@ w_2 neg == end end and-if fr.fv.acc@ 0 < end and-if fr.fv.kc@ 0 == end and-if fr.fv.addr ir_lin_plain 0 != end and-if fr.fv.inv@ 0 < or-if fr.fv.k0@ 0 == end end ok!
                only if only.args.data@ ic 3 shl + @ else -1 end na!
                ways 1 == and-if b na &kn ir_is_const 0 != end and-if kn w_2 * 64 < end if
                    0 ok!
                end
            end
            0 i_3!
            while i_3 h.params.len@ u< and-if ok 0 != end do
                h.params.data@ i_3 3 shl + @ p_2!
                p_2 pc == or-if lin p_2 IrLin.[] IrLin.inv@ p_2 == end if
                    1 i_3+! continue
                end
                b hi lin have back.args.data@ i_3 3 shl + @ fr.l_2.addr ir_lin_get not or-if fr.l_2.acc@ p_2 != end or-if fr.l_2.addr ir_lin_plain not end if
                    0 ok!
                end
                step i_3 IrLin.[] fr.l_2.addr IrLin.size memmove
                1 i_3+!
            end
            ok and-if load 0 >= end if
                b.values.data@ load IrValue.[] IrValue.kind@ 17 == if 8 else 1 end w_3!
                0 kn_2!
                0 side_2!
                while side_2 2 < and-if ok 0 != end do
                    b hi lin have side_2 if fill else load end fr.l_3.addr ir_addr_lin ok!
                    ok not if
                        break
                    end
                    fr.l_3.acc@ 0 >= if
                        fr.st.addr step b.values.data@ fr.l_3.acc@ IrValue.[] IrValue.k@ IrLin.[] IrLin.size memmove
                        fr.l_3.kc@ 0 == and-if fr.st.kc@ 0 == end and-if fr.st.inv@ 0 < end and-if fr.st.k0@ w_3 == end ok!
                    else
                        fr.l_3.kc@ w_3 neg == ok!
                    end
                    side_2 if
                        fr.fa.addr fr.l_3.addr IrLin.size memmove
                    else
                        fr.ca.addr fr.l_3.addr IrLin.size memmove
                    end
                    1 side_2+!
                end
                only if only.args.data@ ic 3 shl + @ else -1 end na_2!
                ok and-if ways 1 == end and-if b na_2 &kn_2 ir_is_const 0 != end and-if kn_2 w_3 * 64 < end if
                    0 ok!
                end
            end
            nv 1 + 8 ir_calloc needed!
            0 need_sum!
            0 oj_2!
            while oj_2 b.order.len@ u< and-if ok 0 != end do
                b.order.data@ oj_2 3 shl + @ qi_2!
                qi_2 hi == if
                    1 oj_2+! continue
                end
                b.blocks@ qi_2 IrBlock.[] q_2!
                0 i_4!
                while i_4 q_2.insns.len@ u< do
                    b.values.data@ q_2.insns.data@ i_4 3 shl + @ IrValue.[] v_2!
                    v_2.a@ t_!
                    ok and-if t_ 0 >= end and-if b.values.data@ t_ IrValue.[] IrValue.block@ hi == end and-if b.values.data@ t_ IrValue.[] IrValue.kind@ 0 != end if
                        have t_ 3 shl + @ not if
                            0 ok!
                        else
                            needed t_ 3 shl + 1 !
                        end
                    end
                    v_2.b@ t__2!
                    ok and-if t__2 0 >= end and-if b.values.data@ t__2 IrValue.[] IrValue.block@ hi == end and-if b.values.data@ t__2 IrValue.[] IrValue.kind@ 0 != end if
                        have t__2 3 shl + @ not if
                            0 ok!
                        else
                            needed t__2 3 shl + 1 !
                        end
                    end
                    v_2.c@ t__3!
                    ok and-if t__3 0 >= end and-if b.values.data@ t__3 IrValue.[] IrValue.block@ hi == end and-if b.values.data@ t__3 IrValue.[] IrValue.kind@ 0 != end if
                        have t__3 3 shl + @ not if
                            0 ok!
                        else
                            needed t__3 3 shl + 1 !
                        end
                    end
                    0 x!
                    while x v_2.nargs@ < do
                        x v_2.args@[] t__4!
                        ok and-if t__4 0 >= end and-if b.values.data@ t__4 IrValue.[] IrValue.block@ hi == end and-if b.values.data@ t__4 IrValue.[] IrValue.kind@ 0 != end if
                            have t__4 3 shl + @ not if
                                0 ok!
                            else
                                needed t__4 3 shl + 1 !
                            end
                        end
                        1 x+!
                    end
                    1 i_4+!
                end
                q_2.term@ 2 == if
                    q_2.cond@ t__5!
                    ok and-if t__5 0 >= end and-if b.values.data@ t__5 IrValue.[] IrValue.block@ hi == end and-if b.values.data@ t__5 IrValue.[] IrValue.kind@ 0 != end if
                        have t__5 3 shl + @ not if
                            0 ok!
                        else
                            needed t__5 3 shl + 1 !
                        end
                    end
                end
                q_2.term@ 1 == or-if q_2.term@ 2 == end if
                    0 i_5!
                    while i_5 q_2.then_e.args.len@ u< do
                        q_2.then_e.args.data@ i_5 3 shl + @ t__6!
                        ok and-if t__6 0 >= end and-if b.values.data@ t__6 IrValue.[] IrValue.block@ hi == end and-if b.values.data@ t__6 IrValue.[] IrValue.kind@ 0 != end if
                            have t__6 3 shl + @ not if
                                0 ok!
                            else
                                needed t__6 3 shl + 1 !
                            end
                        end
                        1 i_5+!
                    end
                end
                q_2.term@ 2 == if
                    0 i_6!
                    while i_6 q_2.else_e.args.len@ u< do
                        q_2.else_e.args.data@ i_6 3 shl + @ t__7!
                        ok and-if t__7 0 >= end and-if b.values.data@ t__7 IrValue.[] IrValue.block@ hi == end and-if b.values.data@ t__7 IrValue.[] IrValue.kind@ 0 != end if
                            have t__7 3 shl + @ not if
                                0 ok!
                            else
                                needed t__7 3 shl + 1 !
                            end
                        end
                        1 i_6+!
                    end
                end
                q_2.term@ 3 == if
                    0 i_7!
                    while i_7 q_2.ret_vals.len@ u< do
                        q_2.ret_vals.data@ i_7 3 shl + @ t__8!
                        ok and-if t__8 0 >= end and-if b.values.data@ t__8 IrValue.[] IrValue.block@ hi == end and-if b.values.data@ t__8 IrValue.[] IrValue.kind@ 0 != end if
                            have t__8 3 shl + @ not if
                                0 ok!
                            else
                                needed t__8 3 shl + 1 !
                            end
                        end
                        1 i_7+!
                    end
                end
                1 oj_2+!
            end
            0 i_8!
            while i_8 out_.args.len@ u< do
                out_.args.data@ i_8 3 shl + @ t__9!
                ok and-if t__9 0 >= end and-if b.values.data@ t__9 IrValue.[] IrValue.block@ hi == end and-if b.values.data@ t__9 IrValue.[] IrValue.kind@ 0 != end if
                    have t__9 3 shl + @ not if
                        0 ok!
                    else
                        needed t__9 3 shl + 1 !
                    end
                end
                1 i_8+!
            end
            0 v_3!
            while v_3 nv u< and-if ok 0 != end do
                needed v_3 3 shl + @ and-if lin v_3 IrLin.[] ir_lin_plain not end if
                    0 ok!
                end
                needed v_3 3 shl + @ and-if lin v_3 IrLin.[] IrLin.acc@ 0 >= end and-if step b.values.data@ lin v_3 IrLin.[] IrLin.acc@ IrValue.[] IrValue.k@ IrLin.[] IrLin.kc@ 0 != end if
                    1 need_sum!
                end
                1 v_3+!
            end
            ok not if
                lin c-free
                step c-free
                have c-free
                needed c-free
                1 oi+! continue
            end
            0 fr.made.len!
            0 fr.np.len!
            0 i_9!
            while i_9 h.params.len@ u< do
                b 2 -1 -1 i_9 ir_value p_3!
                b.values.data@ p_3 IrValue.[] hi IrValue.block!
                fr.np.addr p_3 vec-push
                1 i_9+!
            end
            b.blocks@ hi IrBlock.[] h!
            fr.from.addr vec-init
            0 i_10!
            while i_10 fr.np.len@ u< do
                fr.from.addr ways 1 == and-if i_10 only.args.len@ u< end and-if only.args.data@ i_10 3 shl + @ 0 >= end if only.args.data@ i_10 3 shl + @ else fr.np.data@ i_10 3 shl + @ end vec-push
                1 i_10+!
            end
            fr.from.data@ ic 3 shl + @ n!
            -1 n1!
            -1 sum!
            need_sum if
                0 kn_3!
                b n &kn_3 ir_is_const if
                    b kn_3 c-tri_u128 ir_const sum!
                else
                    b hi fr.made.addr 6 n b 1 ir_const ir_cf_make e_2!
                    b hi fr.made.addr 10 b hi fr.made.addr 3 n e_2 ir_cf_make b 1 ir_const ir_cf_make u!
                    b hi fr.made.addr 4 b hi fr.made.addr 3 n b 1 ir_const ir_cf_make e_2 ir_cf_make w_4!
                    b hi fr.made.addr 5 u w_4 ir_cf_make sum!
                end
            end
            h.params.len@ 1 + 8 ir_calloc full!
            0 i_11!
            while i_11 h.params.len@ u< do
                full i_11 3 shl + -1 !
                1 i_11+!
            end
            0 v_4!
            while v_4 nv u< do
                needed v_4 3 shl + @ not if
                    1 v_4+! continue
                end
                fr.l_4.addr lin v_4 IrLin.[] IrLin.size memmove
                fr.l_4.kc@ fr.l_4.k0@ + k0!
                b hi nv fr.from.addr fr.l_4.inv@ ir_param_from inv!
                -1 r!
                fr.l_4.acc@ 0 >= if
                    b.values.data@ fr.l_4.acc@ IrValue.[] IrValue.k@ sx32 j!
                    fr.st_2.addr step j IrLin.[] IrLin.size memmove
                    full j 3 shl + @ 0 < if
                        fr.from.data@ j 3 shl + @ t!
                        0 part!
                        while part 2 < do
                            part if fr.st_2.k0@ else fr.st_2.kc@ end m_2!
                            part if n else sum end x_2!
                            m_2 not if
                                1 part+! continue
                            end
                            m_2 0 < and-if m_2 -9223372036854775808 != end down!
                            b hi fr.made.addr 5 x_2 b down if m_2 neg else m_2 end ir_const ir_cf_make y!
                            b hi fr.made.addr down if 4 else 3 end t y ir_cf_make t!
                            1 part+!
                        end
                        full j 3 shl + t !
                    end
                    full j 3 shl + @ r!
                    k0 fr.st_2.kc@ - fr.st_2.k0@ - k0!
                    fr.st_2.inv@ 0 >= if
                        fr.st_2.inv@ 0 >= and-if b.values.data@ fr.st_2.inv@ IrValue.[] IrValue.kind@ 2 == end and-if b.values.data@ fr.st_2.inv@ IrValue.[] IrValue.block@ hi == end and-if fr.st_2.inv@ nv sx32 < end if fr.from.data@ b.values.data@ fr.st_2.inv@ IrValue.[] IrValue.k@ 3 shl + @ else fr.st_2.inv@ end si!
                        si inv == if
                            b hi fr.made.addr 3 r b hi fr.made.addr 5 n si ir_cf_make ir_cf_make r!
                            -1 inv!
                        else
                            n1 0 < if
                                b hi fr.made.addr 3 n b -1 ir_const ir_cf_make n1!
                            end
                            b hi fr.made.addr 3 r b hi fr.made.addr 5 n1 si ir_cf_make ir_cf_make r!
                        end
                    end
                end
                inv 0 >= if
                    r 0 < if inv else b hi fr.made.addr 3 r inv ir_cf_make end r!
                end
                r 0 < if b k0 ir_const else b hi fr.made.addr 3 r b k0 ir_const ir_cf_make end r!
                b v_4 sx32 r ir_substitute
                1 v_4+!
            end
            load 0 >= if
                b.values.data@ load IrValue.[] IrValue.kind@ 17 == if 8 else 1 end w_5!
                0 side_3!
                while side_3 2 < do
                    fr.l_5.addr side_3 if fr.fa.addr else fr.ca.addr end IrLin.size memmove
                    fr.l_5.acc@ 0 >= if fr.from.data@ b.values.data@ fr.l_5.acc@ IrValue.[] IrValue.k@ 3 shl + @ else b 0 ir_const end x_3!
                    fr.vs.addr 24 0 fill-bytes
                    0 b hi nv fr.from.addr fr.l_5.inv@ ir_param_from fr.vs![]
                    1 b hi nv fr.from.addr fr.l_5.inv2@ ir_param_from fr.vs![]
                    2 fr.l_5.acc@ 0 < if n else -1 end fr.vs![]
                    fr.ks.addr 24 0 fill-bytes
                    0 fr.l_5.ki@ fr.ks![] 1 fr.l_5.k2@ fr.ks![] 2 w_5 neg fr.ks![]
                    side_3 b hi fr.made.addr x_3 fr.vs.addr fr.ks.addr 3 fr.l_5.k0@ ir_cf_sum fr.at![]
                    1 side_3+!
                end
                b 34 -1 -1 0 ir_value f!
                b.values.data@ f IrValue.[] sv!
                hi sv.block!
                w_5 8 == if g_ir_copy_cells else g_ir_copy_bytes end sv.rasm!
                3 sv.nargs!
                0 fr.at.addr @ sv.args![]
                1 1 fr.at@[] sv.args![]
                2 n sv.args![]
                fr.made.addr f vec-push
            else
                fill 0 >= if
                    b.values.data@ fill IrValue.[] IrValue.kind@ 19 == if 8 else 1 end w_6!
                    fr.vs_2.addr 24 0 fill-bytes
                    0 b hi nv fr.from.addr fr.fa.inv@ ir_param_from fr.vs_2![]
                    1 b hi nv fr.from.addr fr.fa.inv2@ ir_param_from fr.vs_2![]
                    2 fr.fa.kc@ 0 > if -1 else n end fr.vs_2![]
                    fr.ks_2.addr 24 0 fill-bytes
                    0 fr.fa.ki@ fr.ks_2![] 1 fr.fa.k2@ fr.ks_2![] 2 w_6 neg fr.ks_2![]
                    b hi fr.made.addr b 0 ir_const fr.vs_2.addr fr.ks_2.addr 3 fr.fa.kc@ 0 > if fr.fa.k0@ w_6 + else fr.fa.k0@ end ir_cf_sum start!
                    fr.fv.inv@ 0 >= if fr.fv.inv@ 0 >= and-if b.values.data@ fr.fv.inv@ IrValue.[] IrValue.kind@ 2 == end and-if b.values.data@ fr.fv.inv@ IrValue.[] IrValue.block@ hi == end and-if fr.fv.inv@ nv sx32 < end if fr.from.data@ b.values.data@ fr.fv.inv@ IrValue.[] IrValue.k@ 3 shl + @ else fr.fv.inv@ end else b fr.fv.k0@ ir_const end val_2!
                    b 34 -1 -1 0 ir_value f_2!
                    b.values.data@ f_2 IrValue.[] sv_2!
                    hi sv_2.block!
                    w_6 8 == if g_ir_fill_cells else g_ir_fill_bytes end sv_2.rasm!
                    3 sv_2.nargs!
                    0 start sv_2.args![]
                    1 n sv_2.args![]
                    2 val_2 sv_2.args![]
                    fr.made.addr f_2 vec-push
                end
            end
            full c-free
            fr.from.addr vec-free
            b.blocks@ hi IrBlock.[] h!
            0 kept!
            0 i_12!
            while i_12 h.insns.len@ u< do
                h.insns.data@ i_12 3 shl + @ x_4!
                b.values.data@ x_4 IrValue.[] IrValue.kind@ 0 == if
                    h.insns.data@ kept 1 kept+! 3 shl + x_4 !
                else
                    b x_4 ir_kill
                end
                1 i_12+!
            end
            0 i_13!
            while i_13 h.params.len@ u< do
                b h.params.data@ i_13 3 shl + @ ir_kill
                1 i_13+!
            end
            0 h.params.len!
            0 i_14!
            while i_14 fr.np.len@ u< do
                h.params.addr fr.np.data@ i_14 3 shl + @ vec-push
                1 i_14+!
            end
            kept h.insns.len!
            0 i_15!
            while i_15 fr.made.len@ u< do
                h.insns.addr fr.made.data@ i_15 3 shl + @ vec-push
                1 i_15+!
            end
            fr.keep.addr out_ IrEdge.size memmove
            back.args.addr vec-free
            h.then_e.addr fr.keep.addr IrEdge.size memmove
            -1 h.else_e.target!
            h.else_e.args.addr vec-init
            1 h.term!
            -1 h.cond!
            1 changed!
            lin c-free
            step c-free
            have c-free
            needed c-free
            1 oi+!
        end
        fr.facts.addr vec-free
        fr.made.addr vec-free
        fr.np.addr vec-free
        b fr.d.addr ir_dom_free
        changed if
            b ir_merge_blocks
        end
        cstk fr !
    end end
end
wrapping

struct IrSplitBranchesFrame
    field order IntVec
    field stack IntVec
    field made IntVec
end

[* | b:IrBuilder] -> [*]
word ir_split_branches
    0 0 0 0 0
    let b:IrBuilder uses oi xi i fr:IrSplitBranchesFrame in
        cstk @ fr! cstk fr IrSplitBranchesFrame.size + !
        b ir_use_counts uses!
        fr.order.addr vec-init
        fr.stack.addr vec-init
        fr.made.addr vec-init
        0 oi!
        while oi b.order.len@ u< do
            fr.stack.addr b.order.data@ oi 3 shl + @ vec-push
            while fr.stack.len@ do
                fr.stack.addr ir_vec_pop xi!
                fr.order.addr xi vec-push
                0 fr.made.len!
                b xi uses fr.made.addr ir_split_branch
                0 i!
                while i fr.made.len@ u< do
                    fr.stack.addr fr.made.data@ i 3 shl + @ vec-push
                    1 i+!
                end
            end
            1 oi+!
        end
        b.order.addr vec-free
        b.order.addr fr.order.addr IntVec.size memmove
        fr.stack.addr vec-free
        fr.made.addr vec-free
        uses c-free
        cstk fr !
    end
end
