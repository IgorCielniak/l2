# -O3: a word that calls itself last, and whose results are then only added up, made a loop.
#
#   dup 2 < if else dup 1 - fib swap 2 - fib + end
#
# The sum so far is a value of the loop: `fib + ` adds the first call's result to it and goes
# back to the word's start with n - 2, and every return adds it to what it leaves.  One of the
# two calls is gone; `1 rest length +`, which has only one, calls nothing any more.  The same
# for products.  Both wrap around alike in any order.
#
# Nothing with an effect may stand between the call and the return: what the call did came last
# before, and does now.  A word with no other way out stays as it is: it overflows the stack,
# which is told, and would be a loop without an end.
import lang/short_circuit.sl

const RC_ADD 3
const RC_MUL 5
const RC_LEAVES 8       # so many values added at one call
const RC_WAY 6          # so many blocks from the call to the return

struct IrRecur
    field b IrBuilder*
    field label ptr             # the word's own, as its calls have it
    field op int                # RC_ADD or RC_MUL (0: not known yet)
    field way int 6             # the blocks from the call to the return
    field nway int
    field call_ int             # the call at hand, and its place in its block
    field at int
    field leaves int 8          # what its result is added to
    field nleaves int
    field k int                 # and the constant
    field seen int              # its result is among them so many times
    field ok bool
end

[*, r:IrRecur | v:int] -> [* | val:IrValue]
inline word rc_val swap IrRecur.b@ IrBuilder.values.data@ swap IrValue.[] end

# The call of the word itself: in registers, one result, no floats.
[*, r:IrRecur | v:int] -> [* | bool]
word rc_self?
    let r:IrRecur v in
        r v rc_val let c:IrValue in
            c.kind@ 36 == c.k@ 1 == and c.scale@ 1 == and c.vec@ 0 == and c.jump@ 0 == and c.label@ 0 != and and-if
                c.label@ r.label@ c-strcmp 0 ==
            end
        end
    end
end

# What v is a sum (a product) of: r.leaves, r.k and r.seen.  In the blocks of the way, and
# behind the call, are only such sums; the block i's parameters are what the one before passes.
[*, r:IrRecur | v:int] -> [*]
word rc_split
    let r:IrRecur v in
        r.ok@ not if ret end
        v 0 < if 0 r.ok! ret end
        r v rc_val let val:IrValue in
            val.kind@ 0 == if
                r.op@ RC_MUL == if r.k@ val.k@ * else r.k@ val.k@ + end r.k!
                ret
            end
            val.kind@ 37 == and-if val.disp@ r.call_@ == end if 1 r.seen+! ret end
            r.nway@ for i in
                r.way.addr i 8 * + @ let bi in
                    val.block@ bi == and-if val.kind@ 1 != end if
                        val.kind@ 2 == and-if i 0 > end if
                            r.b@ IrBuilder.blocks@ r.way.addr i 1 - 8 * + @ IrBlock.[] IrBlock.then_e.args.data@ val.k@ 8 * + @
                            r swap rc_split ret
                        end
                        val.kind@ r.op@ == and-if i 0 > or-if r.b@ IrBuilder.blocks@ bi IrBlock.[] IrBlock.insns.addr v ir_vec_index r.at@ > end end if
                            r val.a@ rc_split  r val.b@ rc_split ret
                        end
                        # (made before the call: one to add)
                        i 0 > if 0 r.ok! ret end
                    end
                end
            end
            r.nleaves@ RC_LEAVES >= if 0 r.ok! ret end
            r.leaves.addr r.nleaves@ 8 * + v !
            1 r.nleaves+!
        end
    end
end

# The kind of the sums behind the call, 0 when something else stands there, -1 when nothing does.
[*, r:IrRecur, t:IrBlock | from:int] -> [* | op:int]
word rc_ops
    -1 let r:IrRecur t:IrBlock from op in
        from t.insns.len@ < if
            t.insns.len@ from - for i in
                r t.insns.data@ from i + 8 * + @ rc_val let val:IrValue in
                    val.kind@ 37 == and-if val.disp@ r.call_@ == end or-if val.kind@ 0 == val.a@ 0 < and end not if
                        val.kind@ dup RC_ADD != swap RC_MUL != and or-if val.vec@ 0 != end if 0 ret end
                        op 0 > op val.kind@ != and if 0 ret end
                        val.kind@ op!
                    end
                end
            end
        end
        op
    end
end

# The way from the block bi's last call to a return, when that is a call of the word itself whose
# result is only added up on it: r's fields.
[*, r:IrRecur | bi:int] -> [* | bool]
word rc_way?
    let r:IrRecur bi in
        r.b@ IrBuilder.blocks@ let blocks:IrBlock in
            blocks bi IrBlock.[] let t:IrBlock in
                # (the last that is a call)
                t.insns.len@ 1 -
                while dup 0 >= and-if r t.insns.data@ 2 pick 8 * + @ rc_val IrValue.kind@ 36 != end do 1 - end
                dup 0 < if drop 0 ret end
                r.at!
                t.insns.data@ r.at@ 8 * + @ r.call_!
                r r.call_@ rc_self? not if 0 ret end
                r t r.at@ 1 + rc_ops let op in
                    op 0 == if 0 ret end
                    r.way.addr bi !  1 r.nway!
                    bi while blocks over IrBlock.[] IrBlock.term@ 1 == do
                        blocks swap IrBlock.[] IrBlock.then_e.target@
                        r.nway@ RC_WAY >= if drop 0 ret end
                        r.way.addr r.nway@ 8 * + over !  1 r.nway+!
                        r blocks 2 pick IrBlock.[] 0 rc_ops let o in
                            o 0 == op 0 > o 0 > and op o != and or if drop 0 ret end
                            o 0 > if o op! end
                        end
                    end
                    # (nothing is added: one to go back with too, in a word with a sum)
                    op 0 < if r.op@ op! end
                    op 0 == r.op@ 0 != r.op@ op != and or if drop 0 ret end
                    op r.op!
                    blocks swap IrBlock.[] let last:IrBlock in
                        last.term@ 3 != last.ret_vals.len@ 1 != or last.ret_adj@ 0 != or if 0 ret end
                        0 r.nleaves!  op RC_MUL == if 1 else 0 end r.k!  0 r.seen!  1 r.ok!
                        r last.ret_vals.data@ @ rc_split
                    end
                end
            end
        end
        # (the result twice: f(x) + f(x) is no sum of it and what was there)
        r.ok@ r.seen@ 1 == and
    end
end

# A new value at the block's end.
[*, r:IrRecur, bi:int, kind:int, x:int, y:int | k:int] -> [* | v:int]
word rc_new
    let r:IrRecur bi kind x y k in
        r.b@ kind x y k ir_value let v in
            r v rc_val bi IrValue.block!
            r.b@ IrBuilder.blocks@ bi IrBlock.[] IrBlock.insns.addr v vec-push
            v
        end
    end
end

# The word's start made the head of a loop, with the arguments and the sum as its
# parameters: the sum.
[* | r:IrRecur] -> [*, head:int | acc:int]
word rc_head
    let r:IrRecur in
        r.b@ let b:IrBuilder in
            b 0 as ptr ir_new_block let h in
                b.blocks@ h IrBlock.[] b.blocks@ let t:IrBlock e:IrBlock in
                    e t IrBlock.size copy-bytes
                    0 as ptr t.label!  0 t.has_state!  0 t.loop!  0 t.closed!
                    t.state.addr 0 IrState.size c-memset drop
                    t.preds.addr vec-init
                    e.params.addr vec-init  e.insns.addr vec-init  e.ret_vals.addr vec-init
                    e.then_e.args.addr vec-init  e.else_e.args.addr vec-init
                    1 e.term!  -1 e.cond!  h e.then_e.target!  -1 e.else_e.target!
                    t.insns.len@ for i in r t.insns.data@ i 8 * + @ rc_val h IrValue.block! end
                end
                b h 0 ir_order_insert
                b.entry.len@ for k in
                    b.entry.data@ k 8 * + @ let v in
                        v 0 >= if
                            b 2 -1 -1 b.blocks@ h IrBlock.[] IrBlock.params.len@ ir_value let p in
                                r p rc_val h IrValue.block!
                                b v p ir_substitute
                                b.blocks@ h IrBlock.[] IrBlock.params.addr p vec-push
                                b.blocks@ IrBlock.then_e.args.addr v vec-push
                            end
                        end
                    end
                end
                b 2 -1 -1 b.blocks@ h IrBlock.[] IrBlock.params.len@ ir_value let acc in
                    r acc rc_val h IrValue.block!
                    b.blocks@ h IrBlock.[] IrBlock.params.addr acc vec-push
                    b.blocks@ IrBlock.then_e.args.addr b r.op@ RC_MUL == if 1 else 0 end ir_const vec-push
                    h acc
                end
            end
        end
    end
end

# The call at the end of the block bi (rc_way? said it is one) made a jump to the head.
[*, r:IrRecur, bi:int, head:int | acc:int] -> [*]
word rc_jump
    let r:IrRecur bi head acc in
        r.b@ let b:IrBuilder in
            b.blocks@ bi IrBlock.[] r.at@ IrBlock.insns.len!
            r.nleaves@ for i in r bi r.op@ acc r.leaves.addr i 8 * + @ 0 rc_new acc! end
            r.k@ r.op@ RC_MUL == if 1 else 0 end != if r bi r.op@ acc b r.k@ ir_const 0 rc_new acc! end
            b.blocks@ bi IrBlock.[] let t:IrBlock in
                t.then_e.args.addr vec-free  t.then_e.args.addr vec-init
                t.ret_vals.addr vec-free  t.ret_vals.addr vec-init
                1 t.term!  -1 t.cond!  head t.then_e.target!
                b.entry.len@ for k in
                    b.entry.data@ k 8 * + @ 0 >= if t.then_e.args.addr r r.call_@ rc_val k IrValue.args@[] vec-push end
                end
                t.then_e.args.addr acc vec-push
            end
        end
    end
end

# Whether the word still returns somewhere when the blocks marked go back to its start.
[*, r:IrRecur | marked:ptr] -> [* | bool]
word rc_way_out?
    let r:IrRecur marked in
        r.b@ let b:IrBuilder in
            b.nblocks@ 1 + 1 ir_calloc b.nblocks@ 2 * 2 + 8 ir_calloc 1 0 let seen work n out in
                # (work's first: the word's start, 0)
                seen 1 u8!
                while n 0 > do
                    -1 n+!
                    work n 8 * + @ let bi in
                        b.blocks@ bi IrBlock.[] let t:IrBlock in
                            t.term@ 3 == marked bi + u8@ 0 == and if 1 out! end
                            marked bi + u8@ 0 == if
                                t ir_fp_edges for e in
                                    t e ir_edge_of IrEdge.target@ let to in
                                        seen to + u8@ 0 == if seen to + 1 u8!  work n 8 * + to !  1 n+! end
                                    end
                                end
                            end
                        end
                    end
                end
                seen c-free  work c-free
                out
            end
        end
    end
end

# A return with what another word's call gave, which is a jump to that word now: it would be a
# call, and two words that call each other so would fill the stack.
[* | r:IrRecur] -> [* | bool]
word rc_others?
    let r:IrRecur in
        r.b@ let b:IrBuilder in
            b.order.len@ for oi in
                b.blocks@ b.order.data@ oi 8 * + @ IrBlock.[] let t:IrBlock in
                    t.term@ 3 == and-if t.ret_vals.len@ 1 == end and-if t.ret_vals.data@ @ 0 >= end if
                        r t.ret_vals.data@ @ rc_val let val:IrValue in
                            val.kind@ 37 == and-if r val.disp@ rc_self? not end if 1 ret end
                        end
                    end
                end
            end
            0
        end
    end
end

# The blocks that go back to the start found, and made to.
[*, b:IrBuilder | r:IrRecur] -> [*]
word rc_all
    let b:IrBuilder r:IrRecur in
        # (the first says whether it is a sum or a product)
        b.order.len@ for oi in r b.order.data@ oi 8 * + @ rc_way? if break end end
        r.op@ 0 == or-if r rc_others? end if ret end
        b.nblocks@ 2 + 1 ir_calloc 0 let marked n in
            b.order.len@ for oi in
                b.order.data@ oi 8 * + @ let bi in r bi rc_way? if marked bi + 1 u8!  1 n+! end end
            end
            n 0 > and-if r marked rc_way_out? end if
                b.nblocks@ let nb in
                    r rc_head let head acc in
                        nb for bi in
                            marked bi + u8@ if
                                # (the start's own code is the head's now)
                                bi 0 == if head else bi end let at in
                                    r at rc_way? if r at head acc rc_jump end
                                end
                            end
                        end
                        b ir_prune_unreachable
                        b.order.len@ for oi in
                            b.order.data@ oi 8 * + @ let bi in
                                b.blocks@ bi IrBlock.[] IrBlock.term@ 3 == if
                                    r bi r.op@ acc b.blocks@ bi IrBlock.[] IrBlock.ret_vals.data@ @ 0 rc_new let v in
                                        b.blocks@ bi IrBlock.[] IrBlock.ret_vals.data@ v !
                                    end
                                end
                            end
                        end
                    end
                end
                b ir_changed
            end
            marked c-free
        end
    end
end

# Marked `noinline`: its calls stay calls, its own of itself too (`-p trace` marks so what it shows).
[* | def:Definition] -> [* | bool]
word rc_kept? Definition.l2s_entry@ let e:Entry in e 0 != and-if e.flags@ 0x40000000 band 0 != end end end

# The step.
[* | b:IrBuilder] -> [*]
word ir_loop_recursion
    IrRecur.size let b:IrBuilder size in
        g_ir_regmode @ g_ir_reg_out @ 1 == and g_ir_reg_xmm @ 0 == and emit_tail_calls @ 0 != and and-if
            b.order.len@ 0 > b.stack_calls@ 0 == and b.mem_locals@ 0 == and b.dynamic@ 0 == and
        end and-if b.order.data@ @ 0 == b.blocks@ IrBlock.params.len@ 0 == and end not if ret end
        ir-step-def @ Definition.name@ let name in
            name 0 == or-if ir-step-def @ rc_kept? end if ret end
            1 size ir_calloc let r:IrRecur in
                b r.b!
                tx-begin "wr_" tx-append b.ctx@ name c-emit_word_label 2 + tx-cstr tx-string r.label!
                b r rc_all
                r.label@ c-free  r c-free
            end
        end
    end
end
