# Values, blocks, the edges between them, and the stack as each block has it.

[*, b:IrBuilder, v:int | why:ptr] -> [*]
word ir_local_escapes
    0
    let b:IrBuilder v why k in
        -2 v - k!
        b.mem_all@ not if
            why c-free
            1 b.mem_locals!
            k 0 < or-if k 256 >= end or-if b.nescaped.addr dup @ 1 + dup rot swap ! 8 > end if
                1 b.mem_all!
            else
                k 6 sar b.mem_local[] dup @ 1 k 63 band shl bor !
            end
            1 b.restart!
            ret
        end
        b why ir_fail
    end
end

[*, b:IrBuilder | why:ptr] -> [*]
word ir_fail
    let b:IrBuilder why in
        b.fail@ not if
            why b.fail!
        else
            why c-free
        end
    end
end

[*, v:IntVec | n:int] -> [*]
word ir_ivec_room
    let v:IntVec n in
        v.len@ n + v.cap@ u<= if
            ret
        end
        v.len@ n + v.cap!
        v.data@ v.cap@ 8 * c-xrealloc v.data!
    end
end

[*, dst:IrState | src:IrState] -> [*]
word ir_state_copy
    0 0 0 0 0
    let dst:IrState src:IrState i i_2 i_3 i_4 i_5 in
        src.base@ dst.base!
        src.nlocals@ dst.nlocals!
        src.off@ dst.off!
        src.mem@ dst.mem!
        src.dyn@ dst.dyn!
        src.roff@ dst.roff!
        dst.vals.addr vec-init
        dst.rvals.addr vec-init
        dst.locals.addr vec-init
        dst.frames.addr vec-init
        dst.frame_rs.addr vec-init
        dst.frames.addr src.frames.len@ ir_ivec_room
        dst.frame_rs.addr src.frame_rs.len@ ir_ivec_room
        dst.vals.addr src.vals.len@ ir_ivec_room
        dst.rvals.addr src.rvals.len@ ir_ivec_room
        dst.locals.addr src.locals.len@ ir_ivec_room
        0 i!
        while i src.frames.len@ u< do
            dst.frames.addr src.frames.data@ i 3 shl + @ vec-push
            1 i+!
        end
        0 i_2!
        while i_2 src.frame_rs.len@ u< do
            dst.frame_rs.addr src.frame_rs.data@ i_2 3 shl + @ vec-push
            1 i_2+!
        end
        0 i_3!
        while i_3 src.vals.len@ u< do
            dst.vals.addr src.vals.data@ i_3 3 shl + @ vec-push
            1 i_3+!
        end
        0 i_4!
        while i_4 src.rvals.len@ u< do
            dst.rvals.addr src.rvals.data@ i_4 3 shl + @ vec-push
            1 i_4+!
        end
        0 i_5!
        while i_5 src.locals.len@ u< do
            dst.locals.addr src.locals.data@ i_5 3 shl + @ vec-push
            1 i_5+!
        end
    end
end

[* | s:IrState] -> [*]
word ir_state_free
    let s:IrState in
        s.vals.addr vec-free
        s.rvals.addr vec-free
        s.locals.addr vec-free
        s.frames.addr vec-free
        s.frame_rs.addr vec-free
    end
end

[*, a:IrState | c:IrState] -> [* | r:bool]
word ir_frames_same
    0
    let a:IrState c:IrState i in
        a.nlocals@ c.nlocals@ != or-if a.frames.len@ c.frames.len@ != end if
            0 ret
        end
        0 i!
        while i a.frames.len@ u< do
            a.frames.data@ i 3 shl + @ c.frames.data@ i 3 shl + @ != if
                0 ret
            end
            1 i+!
        end
        1 ret
    end
end

# A value's 120 bytes cleared.
[* | p:any:rax] -> [*]
:asm ir_zero120 {
    xor edx, edx
    mov [rax], rdx
    mov [rax + 8], rdx
    mov [rax + 16], rdx
    mov [rax + 24], rdx
    mov [rax + 32], rdx
    mov [rax + 40], rdx
    mov [rax + 48], rdx
    mov [rax + 56], rdx
    mov [rax + 64], rdx
    mov [rax + 72], rdx
    mov [rax + 80], rdx
    mov [rax + 88], rdx
    mov [rax + 96], rdx
    mov [rax + 104], rdx
    mov [rax + 112], rdx
} ;

[*, b:IrBuilder, kind:int, int, y:int | k:int] -> [* | r:int]
word ir_value
    0 0
    let b:IrBuilder kind x y k want v:IrValue in
        b.values.cap@ not if
            b.values_hint@ 8 u> if b.values_hint@ else 8 end want!
            g_ir_spare_values @ and-if g_ir_spare_cap @ want u>= end if
                g_ir_spare_values @ b.values.data!
                g_ir_spare_cap @ b.values.cap!
                g_ir_spare_values 0 !
                g_ir_spare_cap 0 !
            else
                want IrValue.size * c-xmalloc b.values.data!
                want b.values.cap!
            end
        end
        b.values.len@ 1 + b.values.cap@ u> if
            b.values.cap@ if b.values.cap@ 2 * else 8 end b.values.cap!
            b.values.cap@ b.values_hint@ u< if
                b.values_hint@ b.values.cap!
            end
            b.values.data@ b.values.cap@ IrValue.size * c-xrealloc b.values.data!
        end
        b.values.data@ b.values.len.addr dup @ swap over 1 + ! IrValue.[] v!
        v ir_zero120
        kind v.kind!
        b.cur@ v.block!
        x v.a!
        y v.b!
        k v.k!
        -1 v.c!
        1 v.scale!
        b.values.len@ sx32 1 -
        g_ir_annot @ if g_ir_cur_loc @ v.loc! end
        ret
    end
end

# --annotate-asm: the place's number in the table of places (from 1; the
# last one's again when it is the same), kept in its values (in the 4
# bytes of padding after `jump`).
[* | place:int] -> [* | n:int]
word ir_loc_index
    let pl in
        pl 0 == if 0 ret end
        g_ir_nloc @ and-if g_ir_vloc @ g_ir_nloc @ 1 - 8 * + @ pl == end if g_ir_nloc @ ret end
        g_ir_nloc @ g_ir_vloc_cap @ >= if
            g_ir_vloc_cap @ 2 * 256 max
            let c in
                g_ir_vloc g_ir_vloc @ c 8 * c-xrealloc !
                g_ir_vloc_cap c !
            end
        end
        g_ir_vloc @ g_ir_nloc @ 8 * + pl !
        g_ir_nloc g_ir_nloc @ 1 + !
        g_ir_nloc @
    end
end

# --annotate-asm: the source line of the value's op, as a comment, before
# its code when it is not the last one written (kept until a line of code
# is: see c-emit_line).
[*, L:IrLower | v:int] -> [*]
word ir_emit_note
    let L:IrLower v in
        L.b@ IrBuilder.values.data@ v IrValue.[] IrValue.loc@
        dup 0 == if drop ret end
        1 - 8 * g_ir_vloc @ + @
        dup -8 band g_ir_last_loc @ == if drop ret end
        ssa-annot-text
        dup 0 == if drop ret end
        g_ir_pend @ c-free
        g_ir_pend swap !
    end
end

[*, b:IrBuilder | k:int] -> [* | r:int]
word ir_const
    let b:IrBuilder k in
        b 0 -1 -1 k ir_value ret
    end
end

[*, b:IrBuilder, v:int | k:ptr] -> [* | r:bool]
word ir_is_const
    let b:IrBuilder v k in
        v 0 < or-if b.values.data@ v IrValue.[] IrValue.kind@ 0 != end if
            0 ret
        end
        k if
            k b.values.data@ v IrValue.[] IrValue.k@ !
        end
        1 ret
    end
end

[*, b:IrBuilder, kind:int, int, y:int | k:int] -> [* | r:int]
word ir_insn
    0
    let b:IrBuilder kind x y k v in
        b kind x y k ir_value v!
        b.blocks@ b.cur@ IrBlock.[] IrBlock.insns.addr v vec-push
        v ret
    end
end

struct IrEntryFrame
    field v IrValue
end

[*, b:IrBuilder | k:int] -> [* | r:int]
word ir_entry
    0
    let b:IrBuilder k fr:IrEntryFrame in
        cstk @ fr! cstk fr IrEntryFrame.size + !
        g_ir_regmode @ and-if k g_ir_reg_in @ >= end if
            b "reads below its arguments" drop str_dup ir_fail
        end
        while b.entry.len@ sx32 k <= do
            b.entry.addr -1 vec-push
        end
        b.entry.data@ k 3 shl + @ 0 < if
            fr.v.addr IrValue.size 0 fill-bytes
            1 fr.v.kind! -1 fr.v.a! -1 fr.v.b! k fr.v.k! -1 fr.v.c! 1 fr.v.scale!
            b.values.addr fr.v.addr 120 vec-push-agg
            b.entry.data@ k 3 shl + b.values.len@ sx32 1 - !
        end
        b.entry.data@ k 3 shl + @ cstk fr ! ret
    end
end

[*, b:IrBuilder | k:int] -> [* | r:int]
word ir_cell
    let b:IrBuilder k in
        b.st.mem@ not if
            b k ir_entry ret
        end
        g_ir_regmode @ and-if k b.st.off@ + 0 >= end if
            b "reads below its arguments" drop str_dup ir_fail
        end
        b 27 -1 -1 k ir_insn ret
    end
end

[* | b:IrBuilder] -> [* | r:int]
word ir_pop
    let b:IrBuilder in
        b.st.vals.len@ if
            b.st.vals.addr ir_vec_pop ret
        end
        b b.st.addr dup IrState.base@ swap over 1 + IrState.base! ir_cell ret
    end
end

[*, b:IrBuilder | v:int] -> [*]
word ir_push
    let b:IrBuilder v in
        b.st.vals.addr v vec-push
    end
end

[*, b:IrBuilder | label_:ptr] -> [* | r:int]
word ir_new_block
    0
    let b:IrBuilder label_ blk:IrBlock in
        b.nblocks@ b.capblocks@ == if
            b.capblocks@ if b.capblocks@ 2 * else 16 end b.capblocks!
            b.blocks@ b.capblocks@ IrBlock.size * c-xrealloc b.blocks!
        end
        b.blocks@ b.nblocks@ IrBlock.[] blk!
        blk 0 IrBlock.size c-memset drop
        label_ blk.label!
        0 blk.term!
        -1 blk.cond!
        -1 dup blk.else_e.target! blk.then_e.target!
        b.nblocks.addr dup @ swap over 1 + ! sx32 ret
    end
end

[*, b:IrBuilder | label_:ptr] -> [* | r:int]
word ir_label_block
    0 0
    let b:IrBuilder label_ found blk in
        b.labels.addr label_ strmap_get found!
        found if
            found sx32 1 - ret
        end
        b label_ ir_new_block blk!
        b.labels.addr label_ blk 1 + strmap_set
        blk ret
    end
end

[*, b:IrBuilder, from:IrState, to:IrState | args:IntVec] -> [* | r:bool]
word ir_edge_args
    0 0 0 0 0 0 0 0
    let b:IrBuilder from:IrState to:IrState args:IntVec pad i k i_2 there i_3 i_4 v in
        to.base@ from.base@ - pad!
        pad 0 < or-if from.base@ from.vals.len@ sx32 - to.base@ to.vals.len@ sx32 - != end or-if from.off@ to.off@ != end or-if from.rvals.len@ to.rvals.len@ != end or-if from to ir_frames_same not end if
            0 ret
        end
        0 i!
        while i pad < do
            to.vals.data@ i 3 shl + @ -2 <= if
                0 ret
            end
            1 i+!
        end
        args pad from.vals.len@ + from.rvals.len@ + from.locals.len@ + ir_ivec_room
        to.base@ 1 - k!
        while k from.base@ >= do
            args b k ir_cell vec-push
            -1 k+!
        end
        0 i_2!
        while i_2 from.vals.len@ u< do
            to.vals.data@ pad i_2 + 3 shl + @ there!
            from.vals.data@ i_2 3 shl + @ -2 <= or-if there -2 <= end if
                there from.vals.data@ i_2 3 shl + @ != if
                    0 ret
                end
                1 i_2+! continue
            end
            args from.vals.data@ i_2 3 shl + @ vec-push
            1 i_2+!
        end
        0 i_3!
        while i_3 from.rvals.len@ u< do
            args from.rvals.data@ i_3 3 shl + @ vec-push
            1 i_3+!
        end
        0 i_4!
        while i_4 from.locals.len@ u< do
            from.locals.data@ i_4 3 shl + @ v!
            args v 0 >= if v else b 0 ir_const end vec-push
            1 i_4+!
        end
        1 ret
    end
end

struct IrBlockStateFrame
    field s IrState
end

# The state blk starts with, made as the first way into it is: the numbers of
# the ways' arguments in place of its values until it starts
# (ir_start_params).
[*, b:IrBuilder, blk:int, from:IrState | base:int] -> [*]
word ir_block_state
    0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder blk from:IrState base t:IrBlock i i_2 pad nvals index i_3 i_4 i_5 fr:IrBlockStateFrame in
        cstk @ fr! cstk fr IrBlockStateFrame.size + !
        b.blocks@ blk IrBlock.[] t!
        base fr.s.base!
        from.nlocals@ fr.s.nlocals!
        fr.s.frames.addr vec-init
        fr.s.frame_rs.addr vec-init
        fr.s.frames.addr from.frames.len@ ir_ivec_room
        fr.s.frame_rs.addr from.frame_rs.len@ ir_ivec_room
        0 i!
        while i from.frames.len@ u< do
            fr.s.frames.addr from.frames.data@ i 3 shl + @ vec-push
            1 i+!
        end
        0 i_2!
        while i_2 from.frame_rs.len@ u< do
            fr.s.frame_rs.addr from.frame_rs.data@ i_2 3 shl + @ vec-push
            1 i_2+!
        end
        from.off@ fr.s.off!
        from.dyn@ fr.s.dyn!
        from.roff@ fr.s.roff!
        from.mem@ if 1 elif t.label@ if b.memmode.addr t.label@ strmap_get 0 != else 0 end fr.s.mem!
        fr.s.vals.addr vec-init
        fr.s.rvals.addr vec-init
        fr.s.locals.addr vec-init
        base from.base@ - pad!
        from.vals.len@ sx32 pad + nvals!
        0 index!
        fr.s.vals.addr nvals ir_ivec_room
        fr.s.rvals.addr from.rvals.len@ ir_ivec_room
        fr.s.locals.addr from.locals.len@ ir_ivec_room
        0 i_3!
        while i_3 nvals < do
            i_3 pad >= and-if from.vals.data@ i_3 pad - 3 shl + @ -2 <= end if
                fr.s.vals.addr from.vals.data@ i_3 pad - 3 shl + @ vec-push
                1 i_3+! continue
            end
            fr.s.vals.addr index vec-push
            1 index+!
            1 i_3+!
        end
        0 i_4!
        while i_4 from.rvals.len@ u< do
            fr.s.rvals.addr index vec-push
            1 index+!
            1 i_4+!
        end
        0 i_5!
        while i_5 from.locals.len@ u< do
            fr.s.locals.addr index vec-push
            1 index+!
            1 i_5+!
        end
        t.state.addr fr.s.addr IrState.size memmove
        1 t.has_state!
        1 t.deferred!
        cstk fr !
    end
end

[* | s:IrState] -> [* | r:int]
word ir_depth
    let s:IrState in
        s.vals.len@ sx32 s.base@ - s.off@ - ret
    end
end

[*, b:IrBuilder | label_:ptr] -> [*]
word ir_copy_restart
    0 0 0 0 0 0 0
    let b:IrBuilder label_ n d k i name word_:Word seen in
        label_ c-strlen n!
        n d!
        while d 0 u> and-if label_ d 1 - + u8@ sx8 48 >= end and-if label_ d 1 - + u8@ sx8 57 <= end do
            -1 d+!
        end
        d n == or-if d 4 u< end or-if label_ d + 4 - "__ir" drop 4 c-strncmp 0 != end if
            ret
        end
        0 k!
        d i!
        while i n u< and-if k b.inl_names.len@ u<= end do
            k 10 * label_ i + u8@ sx8 48 - + k!
            1 i+!
        end
        k b.inl_names.len@ u>= if
            ret
        end
        b.inl_names.data@ k 3 shl + @ name!
        b.ctx@ EmitContext.dictionary@ name c-dictionary_lookup word_!
        word_ not or-if word_.inline_def@ 0 != end or-if word_ 0 0 ir_callable not end if
            ret
        end
        b.inl_restarts.addr name strmap_get 1 + seen!
        b.inl_restarts.addr name seen strmap_set
        seen 2 >= and-if b.callnot.addr name strmap_get not end if
            b.callnot.addr name 1 strmap_set
            1 b.reflatten!
        end
    end
end

# Whether the blocks it goes to have all their values as parameters: a
# loop's first block (ir_rotate_loops copies it, so what it makes must leave
# it in parameters) and one that only jumps on (ir_thread_jumps goes past it
# where no later block names its parameters).
[* | from:IrBlock] -> [* | bool]
word ir_closes?
    let from:IrBlock in
        from.loop@ if 1 ret end
        from.term@ 1 == from.insns.len@ 0 == and from.params.len@ 0 != and
    end
end

# A state's columns (ir_block_state) d further on.
[*, l:IntVec | d:int] -> [*]
word ir_shift_columns
    0
    let l:IntVec d i in
        while i l.len@ u< do
            l.data@ i 3 shl + dup @ 0 >= if d +! else drop end
            1 i+!
        end
    end
end

struct IrWidenFrame
    field vec IntVec
end

# blk, not started, takes base entry cells, more than the ways into it so
# far give: each passes those too, read at its end, and the state has them
# at the bottom of its values.
[*, b:IrBuilder, blk:int | base:int] -> [*]
word ir_widen
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder blk base t:IrBlock d j k i way:IrBlock edge:IrEdge cur mem off loc to:IntVec from:IntVec fr:IrWidenFrame in
        cstk @ fr! cstk fr IrWidenFrame.size + !
        b.blocks@ blk IrBlock.[] t!
        base t.state.base@ - d!
        fr.vec.addr to!
        b.cur@ cur! b.st.mem@ mem! b.st.off@ off! g_ir_cur_loc @ loc!
        t.state.off@ b.st.off!
        while j t.preds.len@ u< do
            t.preds.data@ j 3 shl + @ dup 2 / b.cur!
            b swap ir_way_edge edge!
            b.blocks@ b.cur@ IrBlock.[] way!
            way.way_mem@ b.st.mem!
            g_ir_cur_loc way.insns.len@ if b.values.data@ way.insns.data@ way.insns.len@ 1 - 3 shl + @ IrValue.[] IrValue.loc@ else 0 end !
            edge.args.addr from!
            to vec-init
            to d from.len@ + ir_ivec_room
            base 1 - k!
            while k t.state.base@ >= do
                to b k ir_cell vec-push
                -1 k+!
            end
            0 i!
            while i from.len@ u< do
                to from.data@ i 3 shl + @ vec-push
                1 i+!
            end
            from vec-free
            from to IntVec.size memmove
            1 j+!
        end
        cur b.cur! mem b.st.mem! off b.st.off! g_ir_cur_loc loc !
        t.state.vals.addr d ir_shift_columns
        t.state.rvals.addr d ir_shift_columns
        t.state.locals.addr d ir_shift_columns
        t.state.vals.addr from!
        to vec-init
        to d from.len@ + ir_ivec_room
        0 i!
        while i d < do to i vec-push 1 i+! end
        0 i!
        while i from.len@ u< do
            to from.data@ i 3 shl + @ vec-push
            1 i+!
        end
        from vec-free
        from to IntVec.size memmove
        base t.state.base!
        cstk fr !
    end
end

# blk placed right after another block in the order.
[*, b:IrBuilder, blk:int | after:int] -> [*]
word ir_order_insert
    0
    let b:IrBuilder blk after i in
        b.order.addr blk vec-push
        b.order.len@ 1 - i!
        while i 0 > and-if b.order.data@ i 1 - 3 shl + @ after != end do
            b.order.data@ i 3 shl + b.order.data@ i 1 - 3 shl + @ !
            -1 i+!
        end
        b.order.data@ i 3 shl + blk !
    end
end

# blk, not started, has the data stack all in memory (`flat`): each way
# into it so far writes its values there, in a block of its own.
[*, b:IrBuilder | blk:int] -> [*]
word ir_flatten_join
    0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder blk t:IrBlock j way via v:IrBlock p:IrBlock i n cur loc list:IntVec e:IrEdge base k in
        b.cur@ cur! g_ir_cur_loc @ loc!
        b.blocks@ blk IrBlock.[] IrBlock.state.vals.len@ n!
        b.blocks@ blk IrBlock.[] IrBlock.state.base@ base!
        while j b.blocks@ blk IrBlock.[] IrBlock.preds.len@ u< do
            b.blocks@ blk IrBlock.[] IrBlock.preds.data@ j 3 shl + @ way!
            b 0 ir_new_block via!
            b.blocks@ blk IrBlock.[] t!
            b.blocks@ via IrBlock.[] v!
            b.blocks@ way 2 / IrBlock.[] p!
            v.state.addr t.state.addr ir_state_copy
            1 v.has_state!
            1 v.started!
            p ir_closes? v.closed!
            v.preds.addr way vec-push
            b way ir_way_edge via IrEdge.target!
            b via ir_start_params
            b via way 2 / ir_order_insert
            g_ir_cur_loc p.insns.len@ if b.values.data@ p.insns.data@ p.insns.len@ 1 - 3 shl + @ IrValue.[] IrValue.loc@ else 0 end !
            via b.cur!
            0 i!
            while i n < do
                b 28 v.state.vals.data@ i 3 shl + @ -1 base 1 - i - ir_insn drop
                1 i+!
            end
            base n - if b 33 -1 -1 base n - ir_insn drop end
            1 v.term!
            1 v.way_mem!
            v.then_e.addr e!
            blk e.target!
            e.args.addr vec-init
            v.state.rvals.addr list!
            0 k!
            while k 2 < do
                0 i!
                while i list.len@ u< do
                    e.args.addr list.data@ i 3 shl + @ vec-push
                    1 i+!
                end
                v.state.locals.addr list!
                1 k+!
            end
            t.preds.data@ j 3 shl + via 2 * !
            1 j+!
        end
        b.blocks@ blk IrBlock.[] t!
        t.state.off@ base + n - t.state.off!
        0 t.state.base!
        0 t.state.vals.len!
        1 t.state.mem!
        t.state.rvals.addr n neg ir_shift_columns
        t.state.locals.addr n neg ir_shift_columns
        1 t.flat!
        cur b.cur! g_ir_cur_loc loc !
    end
end

# Whether none of its data stack is a local's address.
[* | s:IrState] -> [* | bool]
word ir_state_values?
    0
    let s:IrState i in
        while i s.vals.len@ u< do
            s.vals.data@ i 3 shl + @ 0 < if 0 ret end
            1 i+!
        end
        1
    end
end

struct IrLinkFrame
    field s IrState
    field saved IrState
    field saved_2 IrState
    field to_ IrState
end

[*, b:IrBuilder, which:int | blk:int] -> [*]
word ir_link
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0
    let b:IrBuilder which blk t:IrBlock made i i_2 i_3 i_4 base want d via saved_cur more mem via_2 saved_cur_2 n base_2 i_5 v from:IrBlock edge:IrEdge fr:IrLinkFrame in
        cstk @ fr! cstk fr IrLinkFrame.size + !
        b.blocks@ blk IrBlock.[] t!
        # (a jump back to a block that did not start as a loop's: again, with
        # it one)
        t.started@ and-if t.loop@ not end if
            t.label@ if b.loops.addr t.label@ 1 strmap_set 1 b.restart!
            else b "a jump back to a block with no name" drop str_dup ir_fail end
            cstk fr ! ret
        end
        t.has_state@ not made!
        t.has_state@ not if
            t.label@ and-if b.flat.addr t.label@ strmap_get 0 != end if
                fr.s.addr 0 IrState.size c-memset drop
                b.st.off@ b.st.base@ + b.st.vals.len@ sx32 - fr.s.off!
                b.st.dyn@ fr.s.dyn!
                b.st.roff@ fr.s.roff!
                b.dynjoin.addr t.label@ strmap_get if
                    0 fr.s.off!
                    b.dyn_count.addr dup @ 1 + dup rot swap ! fr.s.dyn!
                    1 b.dynamic!
                end
                0 fr.s.base!
                1 fr.s.mem!
                b.st.nlocals@ fr.s.nlocals!
                0 i!
                while i b.st.frames.len@ u< do
                    fr.s.frames.addr b.st.frames.data@ i 3 shl + @ vec-push
                    1 i+!
                end
                0 i_2!
                while i_2 b.st.frame_rs.len@ u< do
                    fr.s.frame_rs.addr b.st.frame_rs.data@ i_2 3 shl + @ vec-push
                    1 i_2+!
                end
                0 i_3!
                while i_3 b.st.rvals.len@ u< do
                    fr.s.rvals.addr b.st.rvals.data@ i_3 3 shl + @ vec-push
                    1 i_3+!
                end
                0 i_4!
                while i_4 b.st.locals.len@ u< do
                    fr.s.locals.addr b.st.locals.data@ i_4 3 shl + @ vec-push
                    1 i_4+!
                end
                b blk fr.s.addr 0 ir_block_state
                fr.s.addr ir_state_free
                b.blocks@ blk IrBlock.[] t!
                1 t.flat!
            else
                b.st.base@ base!
                t.label@ if b.minbase.addr t.label@ strmap_get as int else 0 end want!
                want 1 - base > if
                    want sx32 1 - base!
                end
                b blk b.st.addr base ir_block_state
                b.blocks@ blk IrBlock.[] t!
            end
        end
        b.st.dyn@ t.state.dyn@ != if 1 elif t.label@ if b.dynjoin.addr t.label@ strmap_get 0 != else 0 end if
            t.state.off@ b.st.vals.len@ sx32 b.st.base@ - + t.state.vals.len@ sx32 t.state.base@ - - b.st.off!
            t.state.dyn@ b.st.dyn!
        end
        made not and-if t.flat@ not end if
            b.st.addr ir_depth t.state.addr ir_depth != and-if b.st.rvals.len@ t.state.rvals.len@ == end and-if b.st.addr t.state.addr ir_frames_same 0 != end and-if t.label@ 0 != end and-if g_ir_regmode @ not end and-if b.lists.len@ not end if
                b.flat.addr t.label@ 1 strmap_set
                b.dynjoin.addr t.label@ 1 strmap_set
                1 b.restart!
                cstk fr ! ret
            end
            b.st.addr ir_depth t.state.addr ir_depth != or-if b.st.rvals.len@ t.state.rvals.len@ != end or-if b.st.roff@ t.state.roff@ != end or-if b.st.addr t.state.addr ir_frames_same not end if
                b tx-begin "the stacks or locals differ where code joins (" tx-append t.label@ if t.label@ else "a branch" drop end tx-cstr ": depth " tx-append b.st.addr ir_depth tx-int " and " tx-append t.state.addr ir_depth tx-int ", return stack " tx-append b.st.rvals.len@ sx32 b.st.roff@ - tx-int " and " tx-append t.state.rvals.len@ sx32 t.state.roff@ - tx-int ", locals " tx-append b.st.nlocals@ tx-int " and " tx-append t.state.nlocals@ tx-int ")" tx-append tx-string ir_fail
                cstk fr ! ret
            end
            b.st.off@ t.state.off@ != and-if b.st.base@ t.state.off@ b.st.off@ - >= end if
                t.state.off@ b.st.off@ - d!
                b 0 ir_new_block via!
                b which via ir_link
                b.fail@ or-if b.restart@ 0 != end if
                    cstk fr ! ret
                end
                b.cur@ saved_cur!
                fr.saved.addr b.st.addr ir_state_copy
                b via ir_start
                b 33 -1 -1 d ir_insn drop
                d b.st.off+!
                b.st.base@ d - b.st.base!
                1 b.st.mem!
                b.blocks@ via IrBlock.[] 1 IrBlock.term!
                b 0 blk ir_link
                saved_cur b.cur!
                b.st.addr ir_state_free
                b.st.addr fr.saved.addr IrState.size memmove
                cstk fr ! ret
            end
            b.st.off@ t.state.off@ != if
                t.label@ not if
                    b "a branch joins after a call on one way" drop str_dup ir_fail
                    cstk fr ! ret
                end
                b.flat.addr t.label@ 1 strmap_set
                b t.label@ ir_copy_restart
                b.reflatten@ if 1 elif t.started@ if 1 else t.state.addr ir_state_values? not end if
                    1 b.restart!
                    cstk fr ! ret
                end
                b blk ir_flatten_join
                b.fail@ if cstk fr ! ret end
                b.blocks@ blk IrBlock.[] t!
            end
            t.flat@ if 0 else b.st.base@ t.state.base@ > end more!
            b.st.mem@ and-if t.state.mem@ not end mem!
            mem and-if t.started@ not end if
                1 t.state.mem!
                0 mem!
            end
            more or-if mem 0 != end if
                t.label@ not if
                    b "a branch takes more of the stack on one way" drop str_dup ir_fail
                    cstk fr ! ret
                end
                more if
                    b.minbase.addr t.label@ b.st.base@ 1 + strmap_set
                end
                mem if
                    b.memmode.addr t.label@ 1 strmap_set
                end
                b t.label@ ir_copy_restart
                b.reflatten@ or-if t.started@ end if
                    1 b.restart!
                    cstk fr ! ret
                end
                b blk b.st.base@ ir_widen
                b.fail@ if cstk fr ! ret end
            end
        end
        b.blocks@ blk IrBlock.[] t!
        t.flat@ and-if b.st.base@ or-if b.st.vals.len@ 0 != end end if
            b.st.addr ir_depth t.state.addr ir_depth != or-if b.st.roff@ t.state.roff@ != end if
                b tx-begin "the stack is not the same depth where code joins (" tx-append t.label@ if t.label@ else "?" drop end tx-cstr ")" tx-append tx-string ir_fail
                cstk fr ! ret
            end
            b 0 ir_new_block via_2!
            b.blocks@ blk IrBlock.[] t!
            b which via_2 ir_link
            b.fail@ or-if b.restart@ 0 != end if
                cstk fr ! ret
            end
            b.cur@ saved_cur_2!
            fr.saved_2.addr b.st.addr ir_state_copy
            b via_2 ir_start
            b.st.vals.len@ sx32 n!
            b.st.base@ base_2!
            0 i_5!
            while i_5 n < do
                b.st.vals.data@ i_5 3 shl + @ v!
                v -2 <= if
                    b v "a local's address where code joins" drop str_dup ir_local_escapes
                    break
                end
                b 28 v -1 base_2 1 - i_5 - ir_insn drop
                1 i_5+!
            end
            base_2 n - if
                b 33 -1 -1 base_2 n - ir_insn drop
            end
            base_2 n - b.st.off+!
            0 b.st.base!
            0 b.st.vals.len!
            1 b.st.mem!
            b.fail@ not if
                b.blocks@ via_2 IrBlock.[] 1 IrBlock.term!
                b 0 blk ir_link
            end
            saved_cur_2 b.cur!
            b.st.addr ir_state_free
            b.st.addr fr.saved_2.addr IrState.size memmove
            cstk fr ! ret
        end
        b.blocks@ b.cur@ IrBlock.[] from!
        which if from.else_e.addr else from.then_e.addr end edge!
        blk edge.target!
        edge.args.addr vec-init
        fr.to_.addr t.state.addr IrState.size memmove
        b b.st.addr fr.to_.addr edge.args.addr ir_edge_args not if
            b tx-begin "the stacks or locals differ where code joins (" tx-append t.label@ if t.label@ else "a branch" drop end tx-cstr ": depth " tx-append b.st.addr ir_depth tx-int " and " tx-append fr.to_.addr ir_depth tx-int ", return stack " tx-append b.st.rvals.len@ tx-uint " and " tx-append fr.to_.rvals.len@ tx-uint ", locals " tx-append b.st.nlocals@ tx-int " and " tx-append fr.to_.nlocals@ tx-int ")" tx-append tx-string ir_fail
            cstk fr ! ret
        end
        b.blocks@ blk IrBlock.[] t!
        t.preds.addr b.cur@ 2 * which + vec-push
        b.blocks@ b.cur@ IrBlock.[] b.st.mem@ IrBlock.way_mem!
        b.blocks@ b.cur@ IrBlock.[] ir_closes? if 1 t.closed! end
        cstk fr !
    end
end

# The edge a block's preds name: block * 2 + (0 then, 1 else).
[*, b:IrBuilder | way:int] -> [* | edge:IrEdge]
word ir_way_edge
    let b:IrBuilder way in
        b.blocks@ way 2 / IrBlock.[] way 1 band if IrBlock.else_e.addr else IrBlock.then_e.addr end
    end
end

# The same value, or equal constants.
[*, b:IrBuilder, int | y:int] -> [* | bool]
word ir_same_value?
    let b:IrBuilder x y in
        x y == if 1 ret end
        x 0 < y 0 < or if 0 ret end
        b.values.data@ x IrValue.[] b.values.data@ y IrValue.[]
        let p:IrValue q:IrValue in
            p.kind@ 0 == and-if q.kind@ 0 == end and-if p.k@ q.k@ == end
        end
    end
end

# The block's parameters, as it starts: one for each argument its ways in
# differ in.  One they agree in is the value itself: made in a block
# before them all (or a constant), so before this one too.  All are
# parameters for a loop's first block, whose ways from the loop's end are
# not known yet; for one entered from such a block (see ir_closes?) all but
# the constants, which no block makes.
[*, b:IrBuilder | blk:int] -> [*]
word ir_start_params
    0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder blk t:IrBlock ids n c np all v j p edge:IrEdge vec:IntVec ways in
        b.blocks@ blk IrBlock.[] t!
        0 t.deferred!
        t.loop@ if 1 elif t.closed@ if 2 else 0 end all!
        t.preds.len@ ways!
        ways not if
            t.state.vals.len@ t.state.rvals.len@ + t.state.locals.len@ + n!
            1 all!
        else
            b t.preds.data@ @ ir_way_edge IrEdge.args.len@ n!
        end
        n 1 + 8 * c-xmalloc ids!
        t.params.addr all if n else 4 end ir_ivec_room
        while c n u< do
            ways if b t.preds.data@ @ ir_way_edge IrEdge.args.data@ c 3 shl + @ else -1 end v!
            all 1 == if 0
            elif all and-if v 0 < or-if b v 0 ir_is_const not end end if 0
            else
                1 j!
                while j ways u< and-if b v b t.preds.data@ j 3 shl + @ ir_way_edge IrEdge.args.data@ c 3 shl + @ ir_same_value? end do
                    1 j+!
                end
                j ways u>= v 0 >= and
            end
            if
                ids c 3 shl + v !
            else
                b 2 -1 -1 np ir_value p!
                b.values.data@ p IrValue.[] blk IrValue.block!
                t.params.addr p vec-push
                ids c 3 shl + p !
                np c != if
                    0 j!
                    while j ways u< do
                        b t.preds.data@ j 3 shl + @ ir_way_edge edge!
                        edge.args.data@ np 3 shl + edge.args.data@ c 3 shl + @ !
                        1 j+!
                    end
                end
                1 np+!
            end
            1 c+!
        end
        0 j!
        while j ways u< do
            b t.preds.data@ j 3 shl + @ ir_way_edge edge!
            np edge.args.len!
            1 j+!
        end
        # the state: each argument's number by its value (below 0: a local's
        # address, itself)
        0 c!
        while c 3 < do
            c 0 == if t.state.vals.addr elif c 1 == if t.state.rvals.addr else t.state.locals.addr end vec!
            0 j!
            while j vec.len@ u< do
                vec.data@ j 3 shl + @ dup 0 >= if 3 shl ids + @ vec.data@ j 3 shl + swap ! else drop end
                1 j+!
            end
            1 c+!
        end
        ids c-free
    end
end

[*, b:IrBuilder | blk:int] -> [*]
word ir_start
    0
    let b:IrBuilder blk t:IrBlock in
        b.blocks@ blk IrBlock.[] t!
        1 t.started!
        b.loops.len@ and-if t.label@ 0 != end if b.loops.addr t.label@ strmap_get if 1 t.loop! end end
        t.deferred@ if b blk ir_start_params end
        b.order.addr blk vec-push
        blk b.cur!
        b.st.addr ir_state_free
        b.st.addr t.state.addr ir_state_copy
    end
end

[*, b:IrBuilder | blk:int] -> [*]
word ir_jump
    0
    let b:IrBuilder blk cur:IrBlock in
        b.blocks@ b.cur@ IrBlock.[] cur!
        1 cur.term!
        b 0 blk ir_link
        -1 b.cur!
    end
end

[*, b:IrBuilder, cond:int, then:int | otherwise:bool] -> [*]
word ir_branch
    0
    let b:IrBuilder cond then otherwise cur:IrBlock in
        b.blocks@ b.cur@ IrBlock.[] cur!
        2 cur.term!
        cond cur.cond!
        b 0 then ir_link
        b.fail@ or-if b.restart@ 0 != end if
            ret
        end
        b 1 otherwise ir_link
        -1 b.cur!
    end
end

[* | b:IrBuilder] -> [*]
word ir_ret
    0 0 0 0 0 0 0
    let b:IrBuilder cur:IrBlock m i bottom k e i_2 in
        b.blocks@ b.cur@ IrBlock.[] cur!
        b.st.rvals.len@ and-if g_ir_regmode @ or-if b.st.nlocals@ 0 >= end end if
            b "leaves values on the return stack" drop str_dup ir_fail
            ret
        end
        b.st.rvals.len@ if
            b.st.rvals.len@ sx32 m!
            0 i!
            while i m < do
                b.st.rvals.data@ i 3 shl + @ -2 <= if
                    b b.st.rvals.data@ i 3 shl + @ "leaves a local's address on the return stack" drop str_dup ir_local_escapes
                    ret
                end
                b 29 b.st.rvals.data@ i 3 shl + @ -1 i 1 + neg ir_insn drop
                1 i+!
            end
            b 32 -1 -1 m neg ir_insn drop
            0 b.st.rvals.len!
            1 b.dynamic!
            b.blocks@ b.cur@ IrBlock.[] cur!
        end
        b.st.nlocals@ 0 >= if
            b "returns inside a `let` block" drop str_dup ir_fail
            ret
        end
        3 cur.term!
        b.st.base@ cur.ret_base!
        b.st.mem@ cur.ret_mem!
        b.st.off@ cur.ret_off!
        cur.ret_vals.addr vec-init
        g_ir_regmode @ if
            b.stack_calls@ if b.st.off@ neg else g_ir_reg_in @ end bottom!
            b.st.base@ bottom > if
                b "takes more than its arguments" drop str_dup ir_fail
                ret
            end
            bottom 1 - k!
            while k b.st.base@ >= do
                b k ir_cell e!
                b.blocks@ b.cur@ IrBlock.[] cur!
                cur.ret_vals.addr e vec-push
                -1 k+!
            end
            g_ir_reg_in @ cur.ret_base!
            b.stack_calls@ if b.st.off@ neg else 0 end cur.ret_adj!
            cur.ret_vals.len@ b.st.vals.len@ + sx32 g_ir_reg_out @ != if
                b "leaves another number of results" drop str_dup ir_fail
                ret
            end
        end
        0 i_2!
        while i_2 b.st.vals.len@ u< do
            b.st.vals.data@ i_2 3 shl + @ -2 <= if
                b b.st.vals.data@ i_2 3 shl + @ "returns a local's address" drop str_dup ir_local_escapes
                ret
            end
            cur.ret_vals.addr b.st.vals.data@ i_2 3 shl + @ vec-push
            1 i_2+!
        end
        -1 b.cur!
    end
end
