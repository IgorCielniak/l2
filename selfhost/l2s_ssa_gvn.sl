# Which block comes before which, and values made twice made once.

[* | sh:IrDomShared] -> [*]
word ir_dom_shared_drop
    let sh:IrDomShared in
        sh not or-if sh dup IrDomShared.refs@ 1 - dup rot swap IrDomShared.refs! 0 > end if
            ret
        end
        # (the arrays are one block: ir_dominators_make)
        sh.preds@ c-free
        sh c-free
    end
end

# What dominators are made of: how many blocks and how many in the order,
# the order, each block's end and targets (a cell each).
[*, b:IrBuilder | shape:IntVec] -> [*]
word ir_dom_shape
    0 0 0 0
    let b:IrBuilder shape:IntVec i t:IrBlock out_ n in
        b.order.len@ n!
        0 shape.len!
        shape 2 n + b.nblocks@ + ir_ivec_room
        shape.data@ out_!
        2 n + b.nblocks@ + shape.len!
        out_ b.nblocks@ ! out_ 8 + n ! 16 out_+!
        while i n u< do
            out_ b.order.data@ i 3 shl + @ !
            8 out_+!
            1 i+!
        end
        0 i!
        b.blocks@ t!
        while i b.nblocks@ u< do
            out_ t.term@ t.then_e.target@ 1 + 2 shl + t.else_e.target@ 1 + 33 shl + !
            8 out_+!
            IrBlock.size t+!
            1 i+!
        end
    end
end

[*, a:ptr, b:ptr | n:int] -> [* | bool]
word ir_cells_same?
    0
    let p q n i in
        while i n u< do
            p i 3 shl + @ q i 3 shl + @ != if 0 ret end
            1 i+!
        end
        1
    end
end

[* | b:IrBuilder] -> [*]
word ir_dom_cache_free
    0
    let b:IrBuilder c:IrDomCache in
        b.dom_cache@ c!
        c not if
            ret
        end
        c.shared@ ir_dom_shared_drop
        c.shape.addr vec-free
        c.probe.addr vec-free
        c c-free
        0 b.dom_cache!
    end
end

struct IrDominatorsFrame
    field t IntVec
end

[*, b:IrBuilder | d:IrDom] -> [*]
word ir_dominators
    0 0 0 0
    let b:IrBuilder d:IrDom c:IrDomCache sh:IrDomShared sh_2:IrDomShared fr:IrDominatorsFrame in
        cstk @ fr! cstk fr IrDominatorsFrame.size + !
        b.dom_cache@ c!
        c not if
            1 IrDomCache.size ir_calloc c! c b.dom_cache!
            c.shape.addr vec-init
            c.probe.addr vec-init
        end
        b c.probe.addr ir_dom_shape
        c.shared@ and-if c.probe.len@ c.shape.len@ == end and-if c.probe.data@ c.shape.data@ c.shape.len@ ir_cells_same? end if
            c.shared@ sh!
            sh dup IrDomShared.refs@ 1 + IrDomShared.refs!
            sh d.shared!
            sh.preds@ d.preds!
            sh.rpo@ d.rpo!
            sh.idom@ d.idom!
            d.order.addr sh.order.addr IntVec.size memmove
            sh.nb@ d.nb!
            b.values.len@ d.npnz!
            0 d.pnz!
            0 d.repl!
            cstk fr ! ret
        end
        b d ir_dominators_make
        1 IrDomShared.size ir_calloc sh_2!
        2 sh_2.refs!
        d.preds@ sh_2.preds!
        d.rpo@ sh_2.rpo!
        d.idom@ sh_2.idom!
        sh_2.order.addr d.order.addr IntVec.size memmove
        d.nb@ sh_2.nb!
        sh_2 d.shared!
        c.shared@ ir_dom_shared_drop
        sh_2 c.shared!
        fr.t.addr c.shape.addr IntVec.size memmove
        c.shape.addr c.probe.addr IntVec.size memmove
        c.probe.addr fr.t.addr IntVec.size memmove
        cstk fr !
    end
end

# The predecessors, the reverse postorder (each block's else before its
# then) and the immediate dominators.  All in one block of memory: preds,
# rpo, idom, order, then the predecessors' lists.
[*, b:IrBuilder | d:IrDom] -> [*]
word ir_dominators_make
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0
    let b:IrBuilder d:IrDom nb i t:IrBlock at bi seq edges preds rpo idom order n top stack dm late nlate k best pr changed full v:IntVec in
        b.nblocks@ nb!
        nb d.nb!
        0 d.shared!
        b.values.len@ d.npnz!
        0 d.pnz!
        0 d.repl!
        b.order.data@ seq!
        nb 1 + 48 * b.order.len@ 16 * + c-xmalloc preds!
        preds nb 1 + 24 * + rpo!
        rpo nb 1 + 3 shl + idom!
        idom nb 1 + 3 shl + order!
        order nb 1 + 3 shl + edges!
        preds nb 1 + 24 * 0 fill-bytes
        rpo nb 1 + 16 * 255 fill-bytes
        preds d.preds!
        rpo d.rpo!
        idom d.idom!
        # each list's length, its place, then the lists
        while i b.order.len@ u< do
            b.blocks@ seq i 3 shl + @ IrBlock.[] t!
            t.term@ 1 == t.term@ 2 == or if preds t.then_e.target@ IntVec.[] IntVec.cap.addr 1 +! end
            t.term@ 2 == if preds t.else_e.target@ IntVec.[] IntVec.cap.addr 1 +! end
            1 i+!
        end
        0 i!
        preds v!
        while i nb u< do
            edges at 3 shl + v.data!
            v.cap@ at+!
            IntVec.size v+!
            1 i+!
        end
        0 i!
        while i b.order.len@ u< do
            seq i 3 shl + @ bi!
            b.blocks@ bi IrBlock.[] t!
            t.term@ 1 == t.term@ 2 == or if
                preds t.then_e.target@ IntVec.[] v!
                v.data@ v.len@ 3 shl + bi !
                1 v.len+!
            end
            t.term@ 2 == if
                preds t.else_e.target@ IntVec.[] v!
                v.data@ v.len@ 3 shl + bi !
                1 v.len+!
            end
            1 i+!
        end
        # the postorder, written from order's end: a stack of blocks, each
        # twice 2 + the targets of it still to look at (rpo 0: met)
        nb 1 + 48 * c-xmalloc stack!
        stack nb 1 + 3 shl + dm!
        dm nb 1 + 3 shl + late!
        nb n!
        seq @ bi!
        rpo bi 3 shl + 0 !
        b.blocks@ bi IrBlock.[] IrBlock.term@ dup 2 > if drop 0 end
        stack bi 2 shl 2 pick + ! drop
        1 top!
        while top do
            stack top 1 - 3 shl + @
            let e in
                e 2 shr bi!
                e 3 band 0 == if
                    -1 top+!
                    -1 n+!
                    order n 3 shl + bi !
                    continue
                end
                stack top 1 - 3 shl + e 1 - !
                b.blocks@ bi IrBlock.[] t!
                e 3 band 2 == if t.else_e.target@ else t.then_e.target@ end bi!
            end
            rpo bi 3 shl + @ 0 < if
                rpo bi 3 shl + 0 !
                b.blocks@ bi IrBlock.[] IrBlock.term@ dup 2 > if drop 0 end
                stack top 3 shl + bi 2 shl 2 pick + ! drop
                1 top+!
            end
        end
        n 3 shl order+!
        nb n - n!
        order d.order.data!
        n d.order.len!
        n d.order.cap!
        0 i!
        while i n u< do
            rpo order i 3 shl + @ 3 shl + i !
            dm i 3 shl + -1 !
            1 i+!
        end
        # the immediate dominators, by places in the order.  One pass is
        # enough when each edge from a block later in the order goes to one
        # that dominates it (its walk up meets the target, so it changes
        # nothing there): checked after it.
        dm 0 !
        1 changed!
        while changed do
            0 changed!
            1 i!
            while i n u< do
                preds order i 3 shl + @ IntVec.[] v!
                -1 best!
                0 k!
                while k v.len@ u< do
                    rpo v.data@ k 3 shl + @ 3 shl + @ pr!
                    1 k+!
                    pr 0 < if continue end
                    full not if pr i > if
                        late nlate 4 shl + pr !
                        late nlate 4 shl + 8 + i !
                        1 nlate+!
                    end end
                    dm pr 3 shl + @ 0 < if continue end
                    best 0 < if pr best! continue end
                    while pr best != do
                        while pr best > do dm pr 3 shl + @ pr! end
                        while best pr > do dm best 3 shl + @ best! end
                    end
                end
                best 0 >= and-if dm i 3 shl + @ best != end if
                    dm i 3 shl + best !
                    1 changed!
                end
                1 i+!
            end
            full not if
                1 full!
                0 changed!
                0 k!
                while k nlate u< and-if changed not end do
                    late k 4 shl + @ pr!
                    late k 4 shl + 8 + @ i!
                    while pr i > do dm pr 3 shl + @ pr! end
                    pr i != changed!
                    1 k+!
                end
            end
        end
        0 i!
        while i n u< do
            idom order i 3 shl + @ 3 shl + order dm i 3 shl + @ 3 shl + @ !
            1 i+!
        end
        stack c-free
    end
end

[*, b:IrBuilder | d:IrDom] -> [*]
word ir_dom_free
    let b:IrBuilder d:IrDom in
        b drop
        d.pnz@ c-free
        0 d.pnz!
        d.shared@ if
            d.shared@ ir_dom_shared_drop
            0 d.shared!
            ret
        end
        d.preds@ c-free
    end
end

[*, d:IrDom, int | y:int] -> [* | r:bool]
word ir_dominates
    let d:IrDom x y in
        while y 0 >= do
            y x == if
                1 ret
            end
            d.idom@ y 3 shl + @ y == if
                0 ret
            end
            d.idom@ y 3 shl + @ y!
        end
        0 ret
    end
end

[* | k:int] -> [* | r:bool]
word ir_pure
    0
    let k sw in
        k sw!
        sw
        dup 3 == over 4 == or over 5 == or over 6 == or over 7 == or over 8 == or over 9 == or over 10 == or over 11 == or over 12 == or over 13 == or over 16 == or over 22 == or over 23 == or over 24 == or over 25 == or over 26 == or over 21 == or over 35 == or over 14 == or over 15 == or over 38 == or over 39 == or over 40 == or if drop 0 else
        drop 1
        end
        sw!
        sw 0 == if
            1 ret
        end
        sw 1 == if
            0 ret
        end
        0
    end
end

[* | k:int] -> [* | r:bool]
word ir_reads_memory
    let k in
        k 17 == or-if k 18 == end or-if k 27 == end or-if k 31 == end ret
    end
end

[* | k:int] -> [* | r:bool]
word ir_writes_memory
    let k in
        k 19 == or-if k 20 == end or-if k 30 == end or-if k 36 == end or-if k 34 == end or-if k 28 == end or-if k 29 == end or-if k 33 == end or-if k 32 == end or-if k 41 == end ret
    end
end

[*, repl:ptr | v:int] -> [* | r:int]
word ir_resolve
    let repl v in
        while v 0 >= and-if repl v 3 shl + @ 0 >= end do
            repl v 3 shl + @ v!
        end
        v ret
    end
end

[* | name:ptr] -> [* | r:bool]
word ir_pass_off
    0 0 0
    let name off n at in
        g_ir_off_read @ not if
            g_ir_off "L2_IR_OFF" drop c-getenv !
            g_ir_off_read 1 !
        end
        g_ir_off @ off!
        off not or-if off u8@ sx8 not end if
            0 ret
        end
        name c-strlen n!
        off at!
        while at name c-strstr dup at! 0 != do
            at off == or-if at -1 + u8@ sx8 44 == end and-if at n + u8@ sx8 0 == or-if at n + u8@ sx8 44 == end end if
                1 ret
            end
            n at+!
        end
        0 ret
    end
end

# Doubles are kept in xmm registers in this program.
[*] -> [* | bool]
word ir_fp_on?
    g_ir_fp_on @ 0 == if
        g_ir_fp_on "ir_float_regs" drop ir_pass_off if 2 elif ir_fp_env? if 2 else 1 end !
    end
    g_ir_fp_on @ 1 ==
end

[*, b:IrBuilder, repl:ptr, a:int | off:ptr] -> [* | r:int]
word ir_addr_base
    0 0 0 0
    let b:IrBuilder repl a off n x:IrValue p q in 0 let k in
        off 0 !
        0 n!
        while n 8 < and-if a 0 >= end do
            b.values.data@ a IrValue.[] x!
            0 k!
            x.kind@ 3 != and-if x.kind@ 4 != end if
                break
            end
            repl x.a@ ir_resolve p!
            repl x.b@ ir_resolve q!
            b q &k ir_is_const and-if k -1099511627776 > end and-if k 1099511627776 < end if
                off dup @ x.kind@ 3 == if k else k neg end + !
                p a!
            else
                x.kind@ 3 == and-if b p &k ir_is_const 0 != end and-if k -1099511627776 > end and-if k 1099511627776 < end if
                    off dup @ k + !
                    q a!
                else
                    break
                end
            end
            1 n+!
        end
        a ret
    end end
end

# A hash of a value numbering key's 80 bytes.
[* | key:IrKey:rsi] -> [* | h:any:rax]
:asm ir_gvn_hash {
    xor eax, eax
    mov rdx, 0x9E3779B97F4A7C15
    xor ecx, ecx
.next:
    xor rax, [rsi + rcx * 8]
    imul rax, rdx
    inc ecx
    cmp ecx, 10
    jb .next
    mov rcx, rax
    shr rcx, 29
    xor rax, rcx
} ;

# Whether two value numbering keys' 80 bytes are the same.
[*, a:IrKey | b:IrKey] -> [* | bool]
:asm ir_gvn_same {
    mov rsi, [r12]
    mov rdi, [r12 + 8]
    add r12, 8
    xor ecx, ecx
.next:
    mov rax, [rsi + rcx * 8]
    cmp rax, [rdi + rcx * 8]
    jne .differ
    inc ecx
    cmp ecx, 10
    jb .next
    mov qword [r12], 1
    jmp .done
.differ:
    mov qword [r12], 0
.done:
} ;

# A key and its value put on the value numbering's table (entries j and
# j + 1), the key first in its hash's chain.
[*, table:ptr, len:ptr, cap:ptr, key:IrKey | val:IrKey] -> [*]
word ir_gvn_push
    0 0
    let table len cap key val j h in
        len @ 2 + cap @ u> if
            cap cap @ if cap @ 2 * else 64 end !
            table table @ cap @ IrKey.size * c-xrealloc !
            g_ir_gvn_links g_ir_gvn_links @ cap @ 8 * c-xrealloc !
        end
        len @ j!
        table @ j IrKey.[] key IrKey.size memmove
        table @ j 1 + IrKey.[] val IrKey.size memmove
        len j 2 + !
        key ir_gvn_hash g_ir_gvn_mask @ band h!
        g_ir_gvn_links @ j 3 shl + g_ir_gvn_heads @ h 3 shl + @ !
        g_ir_gvn_links @ j 1 + 3 shl + h !
        g_ir_gvn_heads @ h 3 shl + j !
    end
end

# The table's entries from mark on taken off (out of their chains too).
[*, len:ptr | mark:int] -> [*]
word ir_gvn_pop
    0
    let len mark j in
        len @ j!
        while j mark > do
            -2 j+!
            g_ir_gvn_heads @ g_ir_gvn_links @ j 1 + 3 shl + @ 3 shl + g_ir_gvn_links @ j 3 shl + @ !
        end
        len mark !
    end
end

# The value of the table's last entry whose key has key's bytes (-1: none).
[*, table:ptr | key:IrKey] -> [* | r:int]
word ir_gvn_find
    0
    let table key j in
        g_ir_gvn_heads @ key ir_gvn_hash g_ir_gvn_mask @ band 3 shl + @ j!
        while j 0 >= do
            table @ j IrKey.[] key ir_gvn_same if
                table @ j 1 + IrKey.[] IrKey.a@ ret
            end
            g_ir_gvn_links @ j 3 shl + @ j!
        end
        -1
    end
end

struct IrGvnKeepLoadsFrame
    field e IrKey
    field value IrKey
end

[*, b:IrBuilder, repl:ptr, store:IrValue, old:int, epoch:int, table:ptr, len:ptr | cap:ptr] -> [*]
word ir_gvn_keep_loads
    0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder repl store:IrValue old epoch table len cap sb ssz n j ej:IrKey lsz sv:IrValue p q pv:IrValue qv:IrValue fr:IrGvnKeepLoadsFrame in 0 0 let so lo in
        cstk @ fr! cstk fr IrGvnKeepLoadsFrame.size + !
        store.c@ 0 >= or-if len @ 8192 u> end or-if "ir_gvn_keep_loads" drop ir_pass_off 0 != end if
            cstk fr ! ret
        end
        0 so!
        b repl store.a@ &so ir_addr_base sb!
        store.disp@ so+!
        store ir_mem_size ssz!
        len @ n!
        0 j!
        while j 1 + n u< do
            table @ j IrKey.[] ej!
            ej.epoch@ old != if 1 elif ej.kind@ 17 != if ej.kind@ 18 != else 0 end or-if ej.c@ 0 >= end if
                2 j+! continue
            end
            fr.e.addr ej IrKey.size memmove
            0 lo!
            b repl fr.e.a@ &lo ir_addr_base sb != if
                2 j+! continue
            end
            fr.e.disp@ lo+!
            fr.e.kind@ 17 == if 8 else 1 fr.e.k@ 1 shr shl end lsz!
            so ssz + lo <= or-if lo lsz + so <= end not if
                2 j+! continue
            end
            fr.value.addr table @ j 1 + IrKey.[] IrKey.size memmove
            b.values.data@ fr.value.a@ IrValue.[] sv!
            sv.kind@ 3 == or-if sv.kind@ 4 == end or-if sv.kind@ 6 == end or-if sv.kind@ 7 == end or-if sv.kind@ 8 == end if
                repl sv.a@ ir_resolve p!
                repl sv.b@ ir_resolve q!
                p 0 >= if b.values.data@ p IrValue.[] else 0 end pv!
                q 0 >= if b.values.data@ q IrValue.[] else 0 end qv!
                pv and-if pv.kind@ fr.e.kind@ == end and-if repl pv.a@ ir_resolve fr.e.a@ == end or-if qv and-if qv.kind@ fr.e.kind@ == end and-if repl qv.a@ ir_resolve fr.e.a@ == end end if
                    2 j+! continue
                end
            end
            epoch fr.e.epoch!
            table len cap fr.e.addr fr.value.addr ir_gvn_push
            2 j+!
        end
        cstk fr !
    end end
end

struct IrGvnBlockFrame
    field key IrKey
    field value IrKey
    field key_2 IrKey
    field dkey IrKey
    field dval IrKey
    field value_2 IrKey
end

[*, b:IrBuilder, d:IrDom, children:IntVec, blk:int, repl:ptr, table:ptr, len:ptr, cap:ptr, epoch_end:ptr | next_epoch:ptr] -> [*]
word ir_gvn_block
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0
    let b:IrBuilder d:IrDom children:IntVec blk repl table len cap epoch_end next_epoch mark epoch t:IrBlock i id v:IrValue x old x_2 commutative x_3 x_4 found q x_5 y m i_2 i_3 i_4 i_5 fr:IrGvnBlockFrame in
        cstk @ fr! cstk fr IrGvnBlockFrame.size + !
        len @ mark!
        0 epoch!
        d.preds@ blk IntVec.[] IntVec.len@ 1 == if d.idom@ blk 3 shl + @ d.preds@ blk IntVec.[] IntVec.data@ @ == else 0 end if
            epoch_end d.idom@ blk 3 shl + @ 3 shl + @ epoch!
        else
            next_epoch dup @ swap over 1 + ! epoch!
        end
        b.blocks@ blk IrBlock.[] t!
        0 i!
        while i t.insns.len@ u< do
            t.insns.data@ i 3 shl + @ id!
            b.values.data@ id IrValue.[] v!
            repl v.a@ ir_resolve v.a!
            repl v.b@ ir_resolve v.b!
            repl v.c@ ir_resolve v.c!
            0 x!
            while x v.nargs@ < do
                x repl x v.args@[] ir_resolve v.args![]
                1 x+!
            end
            v ir_pure_call? not and-if v.kind@ ir_writes_memory end if
                epoch old!
                next_epoch dup @ swap over 1 + ! epoch!
                v.kind@ 19 == or-if v.kind@ 20 == end if
                    b repl v old epoch table len cap ir_gvn_keep_loads
                    b.values.data@ id IrValue.[] v!
                end
                v.kind@ 19 == if
                    fr.key.addr 0 IrKey.size c-memset drop
                    17 fr.key.kind!
                    v.a@ fr.key.a!
                    -1 fr.key.b!
                    v.c@ fr.key.c!
                    v.scale@ fr.key.scale!
                    v.disp@ fr.key.disp!
                    epoch fr.key.epoch!
                    fr.value.addr 0 IrKey.size c-memset drop
                    v.b@ fr.value.a!
                    table len cap fr.key.addr fr.value.addr ir_gvn_push
                end
                1 i+! continue
            end
            # (a pure word's call: the value of its word and arguments; its
            # results, of the call and their index)
            v.kind@ 37 == if repl v.disp@ ir_resolve v.disp! end
            v.kind@ 37 == if b.values.data@ v.disp@ IrValue.[] ir_pure_call? else v ir_pure_call? end
            dup if drop "ir_gvn_pure" drop ir_pass_off not end
            not if
                v.kind@ ir_pure not and-if v.kind@ ir_reads_memory not end if
                    1 i+! continue
                end
            end
            v.kind@ 16 == or-if v.kind@ 35 == end if
                1 i+! continue
            end
            fr.key_2.addr 0 IrKey.size c-memset drop
            v.kind@ fr.key_2.kind!
            v.a@ fr.key_2.a!
            v.b@ fr.key_2.b!
            v.c@ fr.key_2.c!
            v.k@ fr.key_2.k!
            v.scale@ fr.key_2.scale!
            v.disp@ fr.key_2.disp!
            v ir_pure_call? if v.ext@ else v.label@ end fr.key_2.label!
            v.nargs@ fr.key_2.nargs!
            0 x_2!
            while x_2 v.nargs@ < do
                x_2 x_2 v.args@[] fr.key_2.args![]
                1 x_2+!
            end
            v.kind@ ir_reads_memory if
                epoch fr.key_2.epoch!
            end
            v.kind@ 3 == or-if v.kind@ 5 == end or-if v.kind@ 6 == end or-if v.kind@ 7 == end or-if v.kind@ 8 == end or-if v.kind@ 22 == end or-if v.kind@ 23 == end or-if v.kind@ 24 == end or-if v.kind@ 25 == end commutative!
            commutative and-if fr.key_2.a@ fr.key_2.b@ > end if
                fr.key_2.a@ x_3!
                fr.key_2.b@ fr.key_2.a!
                x_3 fr.key_2.b!
            end
            v.kind@ 16 == or-if v.kind@ 35 == end and-if fr.key_2.a@ fr.key_2.b@ > end if
                fr.key_2.a@ x_4!
                fr.key_2.b@ fr.key_2.a!
                x_4 fr.key_2.b!
                ir_mirror fr.key_2.k@ 3 shl + @ fr.key_2.k!
            end
            -1 found!
            v.kind@ 15 == if
                14 fr.key_2.kind!
                table fr.key_2.addr ir_gvn_find found!
                15 fr.key_2.kind!
                found 0 < and-if g_ir_gvn_mod_div @ 0 != end and-if g_ir_gvn_mod_div @ id + u8@ sx8 0 != end if
                    b 14 v.a@ v.b@ 0 ir_value q!
                    b.values.data@ q IrValue.[] blk IrValue.block!
                    t.insns.addr -1 vec-push
                    t.insns.data@ i 1 + 3 shl + t.insns.data@ i 3 shl + t.insns.len@ 1 - i - 8 * c-memmove drop
                    t.insns.data@ i 1 i+! 3 shl + q !
                    b.values.data@ id IrValue.[] v!
                    fr.dkey.addr fr.key_2.addr IrKey.size memmove
                    14 fr.dkey.kind!
                    fr.dval.addr 0 IrKey.size c-memset drop
                    q fr.dval.a!
                    table len cap fr.dkey.addr fr.dval.addr ir_gvn_push
                    q found!
                end
                found 0 >= if
                    v.a@ x_5!
                    v.b@ y!
                    b 5 found y 0 ir_value m!
                    b.values.data@ m IrValue.[] blk IrValue.block!
                    t.insns.addr -1 vec-push
                    t.insns.data@ i 1 + 3 shl + t.insns.data@ i 3 shl + t.insns.len@ 1 - i - 8 * c-memmove drop
                    t.insns.data@ i 1 i+! 3 shl + m !
                    b.values.data@ id IrValue.[] v!
                    4 v.kind!
                    x_5 v.a!
                    m v.b!
                    0 v.k!
                    1 i+! continue
                end
            end
            table fr.key_2.addr ir_gvn_find found!
            found 0 >= if
                v ir_pure_call? if
                    g_ir_pure_won v.ext@ ir_note_word
                    nt-on @ if b id found nt-same end
                end
                repl id 3 shl + found !
                0 v.kind!
                0 v.k!
                -1 dup v.c! dup v.b! v.a!
                0 v.nargs!
                1 i+! continue
            end
            fr.value_2.addr 0 IrKey.size c-memset drop
            id fr.value_2.a!
            table len cap fr.key_2.addr fr.value_2.addr ir_gvn_push
            1 i+!
        end
        t.term@ 2 == if
            repl t.cond@ ir_resolve t.cond!
        end
        t.term@ 1 == or-if t.term@ 2 == end if
            0 i_2!
            while i_2 t.then_e.args.len@ u< do
                t.then_e.args.data@ i_2 3 shl + repl t.then_e.args.data@ i_2 3 shl + @ ir_resolve !
                1 i_2+!
            end
        end
        t.term@ 2 == if
            0 i_3!
            while i_3 t.else_e.args.len@ u< do
                t.else_e.args.data@ i_3 3 shl + repl t.else_e.args.data@ i_3 3 shl + @ ir_resolve !
                1 i_3+!
            end
        end
        t.term@ 3 == if
            0 i_4!
            while i_4 t.ret_vals.len@ u< do
                t.ret_vals.data@ i_4 3 shl + repl t.ret_vals.data@ i_4 3 shl + @ ir_resolve !
                1 i_4+!
            end
        end
        epoch_end blk 3 shl + epoch !
        0 i_5!
        while i_5 children blk IntVec.[] IntVec.len@ u< do
            b d children children blk IntVec.[] IntVec.data@ i_5 3 shl + @ repl table len cap epoch_end next_epoch ir_gvn_block
            1 i_5+!
        end
        len mark ir_gvn_pop
        cstk fr !
    end
end

[*, b:IrBuilder | repl:ptr] -> [*]
word ir_apply_repl
    0 0 0 0 0 0 0 0
    let b:IrBuilder repl oi t:IrBlock i v:IrValue x i_2 i_3 i_4 in
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 i!
            while i t.insns.len@ u< do
                b.values.data@ t.insns.data@ i 3 shl + @ IrValue.[] v!
                repl v.a@ ir_resolve v.a!
                repl v.b@ ir_resolve v.b!
                repl v.c@ ir_resolve v.c!
                0 x!
                while x v.nargs@ < do
                    x repl x v.args@[] ir_resolve v.args![]
                    1 x+!
                end
                1 i+!
            end
            t.term@ 2 == if
                repl t.cond@ ir_resolve t.cond!
            end
            t.term@ 1 == or-if t.term@ 2 == end if
                0 i_2!
                while i_2 t.then_e.args.len@ u< do
                    t.then_e.args.data@ i_2 3 shl + repl t.then_e.args.data@ i_2 3 shl + @ ir_resolve !
                    1 i_2+!
                end
            end
            t.term@ 2 == if
                0 i_3!
                while i_3 t.else_e.args.len@ u< do
                    t.else_e.args.data@ i_3 3 shl + repl t.else_e.args.data@ i_3 3 shl + @ ir_resolve !
                    1 i_3+!
                end
            end
            t.term@ 3 == if
                0 i_4!
                while i_4 t.ret_vals.len@ u< do
                    t.ret_vals.data@ i_4 3 shl + repl t.ret_vals.data@ i_4 3 shl + @ ir_resolve !
                    1 i_4+!
                end
            end
            1 oi+!
        end
    end
end

[* | b:IrBuilder] -> [*]
word ir_simplify_params
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder repl i edges:IntVec round changed i_2 pj bi pb:IrBlock entry oi bi_2 t:IrBlock in_:IntVec gone i_3 p same e pb_2:IrBlock edge:IrEdge a e_2 pb_3:IrBlock edge_2:IrEdge k i_4 k_2 i_5 p_2 i_6 in
        b.values.len@ 1 + 8 ir_calloc repl!
        0 i!
        while i b.values.len@ u< do
            repl i 3 shl + -1 !
            1 i+!
        end
        b.nblocks@ 1 + 24 ir_calloc edges!
        0 round!
        while round 16 < do
            0 changed!
            0 i_2!
            while i_2 b.nblocks@ u< do
                edges i_2 IntVec.[] 0 IntVec.len!
                1 i_2+!
            end
            0 pj!
            while pj b.order.len@ u< do
                b.order.data@ pj 3 shl + @ bi!
                b.blocks@ bi IrBlock.[] pb!
                pb.term@ 1 == or-if pb.term@ 2 == end if
                    edges pb.then_e.target@ IntVec.[] bi 2 * vec-push
                end
                pb.term@ 2 == if
                    edges pb.else_e.target@ IntVec.[] bi 2 * 1 + vec-push
                end
                1 pj+!
            end
            b.order.data@ @ entry!
            0 oi!
            while oi b.order.len@ u< do
                b.order.data@ oi 3 shl + @ bi_2!
                bi_2 entry == if
                    1 oi+! continue
                end
                b.blocks@ bi_2 IrBlock.[] t!
                edges bi_2 IntVec.[] in_!
                0 gone!
                0 i_3!
                while i_3 t.params.len@ u< do
                    t.params.data@ i_3 3 shl + @ p!
                    -2 same!
                    0 e!
                    while e in_.len@ u< and-if same -3 != end do
                        b.blocks@ in_.data@ e 3 shl + @ 2 / IrBlock.[] pb_2!
                        in_.data@ e 3 shl + @ 2 % if pb_2.else_e.addr else pb_2.then_e.addr end edge!
                        repl edge.args.data@ i_3 3 shl + @ ir_resolve a!
                        a p == if
                            1 e+! continue
                        end
                        same -2 == if
                            a same!
                        else
                            same a != if
                                -3 same!
                            end
                        end
                        1 e+!
                    end
                    same 0 < if
                        1 i_3+! continue
                    end
                    repl p 3 shl + same !
                    1 gone+!
                    1 i_3+!
                end
                gone not if
                    1 oi+! continue
                end
                0 e_2!
                while e_2 in_.len@ u< do
                    b.blocks@ in_.data@ e_2 3 shl + @ 2 / IrBlock.[] pb_3!
                    in_.data@ e_2 3 shl + @ 2 % if pb_3.else_e.addr else pb_3.then_e.addr end edge_2!
                    0 k!
                    0 i_4!
                    while i_4 t.params.len@ u< do
                        repl t.params.data@ i_4 3 shl + @ 3 shl + @ 0 < if
                            edge_2.args.data@ k 1 k+! 3 shl + edge_2.args.data@ i_4 3 shl + @ !
                        end
                        1 i_4+!
                    end
                    k edge_2.args.len!
                    1 e_2+!
                end
                0 k_2!
                0 i_5!
                while i_5 t.params.len@ u< do
                    t.params.data@ i_5 3 shl + @ p_2!
                    repl p_2 3 shl + @ 0 >= if
                        b.values.data@ p_2 IrValue.[] 0 IrValue.kind!
                        b.values.data@ p_2 IrValue.[] 0 IrValue.k!
                        1 i_5+! continue
                    end
                    b.values.data@ p_2 IrValue.[] k_2 IrValue.k!
                    t.params.data@ k_2 1 k_2+! 3 shl + p_2 !
                    1 i_5+!
                end
                k_2 t.params.len!
                1 changed!
                b ir_changed
                1 oi+!
            end
            changed not if
                break
            end
            1 round+!
        end
        round if b repl ir_apply_repl end
        0 i_6!
        while i_6 b.nblocks@ u< do
            edges i_6 IntVec.[] vec-free
            1 i_6+!
        end
        edges c-free
        repl c-free
    end
end

[* | b:IrBuilder] -> [*]
word ir_canon_consts
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0
    0 0 0 0
    let b:IrBuilder cap keys ids i oi t:IrBlock i_2 v:IrValue x_ k_ h_ x__2 k__2 h__2 x__3 k__3 h__3 x x__4 k__4 h__4 x__5 k__5 h__5 i_3 x__6 k__6 h__6 i_4 x__7 k__7 h__7 i_5 x__8 k__8 h__8 in
        64 cap!
        while cap b.values.len@ 2 * u< do
            cap 2 * cap!
        end
        cap 8 ir_calloc keys!
        cap 8 ir_calloc ids!
        0 i!
        while i cap u< do
            ids i 3 shl + -1 !
            1 i+!
        end
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 i_2!
            while i_2 t.insns.len@ u< do
                b.values.data@ t.insns.data@ i_2 3 shl + @ IrValue.[] v!
                v.kind@ 0 == if
                    1 i_2+! continue
                end
                v.a@ x_!
                x_ 0 >= and-if b.values.data@ x_ IrValue.[] IrValue.kind@ 0 == end if
                    b.values.data@ x_ IrValue.[] IrValue.k@ k_!
                    k_ -7046029254386353131 * cap 1 - band h_!
                    while ids h_ 3 shl + @ 0 >= and-if keys h_ 3 shl + @ k_ != end do
                        h_ 1 + cap 1 - band h_!
                    end
                    ids h_ 3 shl + @ 0 < if
                        ids h_ 3 shl + x_ !
                        keys h_ 3 shl + k_ !
                    end
                    ids h_ 3 shl + @ v.a!
                end
                v.b@ x__2!
                x__2 0 >= and-if b.values.data@ x__2 IrValue.[] IrValue.kind@ 0 == end if
                    b.values.data@ x__2 IrValue.[] IrValue.k@ k__2!
                    k__2 -7046029254386353131 * cap 1 - band h__2!
                    while ids h__2 3 shl + @ 0 >= and-if keys h__2 3 shl + @ k__2 != end do
                        h__2 1 + cap 1 - band h__2!
                    end
                    ids h__2 3 shl + @ 0 < if
                        ids h__2 3 shl + x__2 !
                        keys h__2 3 shl + k__2 !
                    end
                    ids h__2 3 shl + @ v.b!
                end
                v.c@ x__3!
                x__3 0 >= and-if b.values.data@ x__3 IrValue.[] IrValue.kind@ 0 == end if
                    b.values.data@ x__3 IrValue.[] IrValue.k@ k__3!
                    k__3 -7046029254386353131 * cap 1 - band h__3!
                    while ids h__3 3 shl + @ 0 >= and-if keys h__3 3 shl + @ k__3 != end do
                        h__3 1 + cap 1 - band h__3!
                    end
                    ids h__3 3 shl + @ 0 < if
                        ids h__3 3 shl + x__3 !
                        keys h__3 3 shl + k__3 !
                    end
                    ids h__3 3 shl + @ v.c!
                end
                0 x!
                while x v.nargs@ < do
                    x v.args@[] x__4!
                    x__4 0 >= and-if b.values.data@ x__4 IrValue.[] IrValue.kind@ 0 == end if
                        b.values.data@ x__4 IrValue.[] IrValue.k@ k__4!
                        k__4 -7046029254386353131 * cap 1 - band h__4!
                        while ids h__4 3 shl + @ 0 >= and-if keys h__4 3 shl + @ k__4 != end do
                            h__4 1 + cap 1 - band h__4!
                        end
                        ids h__4 3 shl + @ 0 < if
                            ids h__4 3 shl + x__4 !
                            keys h__4 3 shl + k__4 !
                        end
                        x ids h__4 3 shl + @ v.args![]
                    end
                    1 x+!
                end
                1 i_2+!
            end
            t.term@ 2 == if
                t.cond@ x__5!
                x__5 0 >= and-if b.values.data@ x__5 IrValue.[] IrValue.kind@ 0 == end if
                    b.values.data@ x__5 IrValue.[] IrValue.k@ k__5!
                    k__5 -7046029254386353131 * cap 1 - band h__5!
                    while ids h__5 3 shl + @ 0 >= and-if keys h__5 3 shl + @ k__5 != end do
                        h__5 1 + cap 1 - band h__5!
                    end
                    ids h__5 3 shl + @ 0 < if
                        ids h__5 3 shl + x__5 !
                        keys h__5 3 shl + k__5 !
                    end
                    ids h__5 3 shl + @ t.cond!
                end
            end
            t.term@ 1 == or-if t.term@ 2 == end if
                0 i_3!
                while i_3 t.then_e.args.len@ u< do
                    t.then_e.args.data@ i_3 3 shl + @ x__6!
                    x__6 0 >= and-if b.values.data@ x__6 IrValue.[] IrValue.kind@ 0 == end if
                        b.values.data@ x__6 IrValue.[] IrValue.k@ k__6!
                        k__6 -7046029254386353131 * cap 1 - band h__6!
                        while ids h__6 3 shl + @ 0 >= and-if keys h__6 3 shl + @ k__6 != end do
                            h__6 1 + cap 1 - band h__6!
                        end
                        ids h__6 3 shl + @ 0 < if
                            ids h__6 3 shl + x__6 !
                            keys h__6 3 shl + k__6 !
                        end
                        t.then_e.args.data@ i_3 3 shl + ids h__6 3 shl + @ !
                    end
                    1 i_3+!
                end
            end
            t.term@ 2 == if
                0 i_4!
                while i_4 t.else_e.args.len@ u< do
                    t.else_e.args.data@ i_4 3 shl + @ x__7!
                    x__7 0 >= and-if b.values.data@ x__7 IrValue.[] IrValue.kind@ 0 == end if
                        b.values.data@ x__7 IrValue.[] IrValue.k@ k__7!
                        k__7 -7046029254386353131 * cap 1 - band h__7!
                        while ids h__7 3 shl + @ 0 >= and-if keys h__7 3 shl + @ k__7 != end do
                            h__7 1 + cap 1 - band h__7!
                        end
                        ids h__7 3 shl + @ 0 < if
                            ids h__7 3 shl + x__7 !
                            keys h__7 3 shl + k__7 !
                        end
                        t.else_e.args.data@ i_4 3 shl + ids h__7 3 shl + @ !
                    end
                    1 i_4+!
                end
            end
            t.term@ 3 == if
                0 i_5!
                while i_5 t.ret_vals.len@ u< do
                    t.ret_vals.data@ i_5 3 shl + @ x__8!
                    x__8 0 >= and-if b.values.data@ x__8 IrValue.[] IrValue.kind@ 0 == end if
                        b.values.data@ x__8 IrValue.[] IrValue.k@ k__8!
                        k__8 -7046029254386353131 * cap 1 - band h__8!
                        while ids h__8 3 shl + @ 0 >= and-if keys h__8 3 shl + @ k__8 != end do
                            h__8 1 + cap 1 - band h__8!
                        end
                        ids h__8 3 shl + @ 0 < if
                            ids h__8 3 shl + x__8 !
                            keys h__8 3 shl + k__8 !
                        end
                        t.ret_vals.data@ i_5 3 shl + ids h__8 3 shl + @ !
                    end
                    1 i_5+!
                end
            end
            1 oi+!
        end
        keys c-free
        ids c-free
    end
end
wrapping

struct IrGvnFrame
    field d IrDom
end

[* | b:IrBuilder] -> [*]
word ir_gvn
    0 0 0 0 0 0 0 0 0 0 0 0 
    0 0 0 0 0 0 0 0 0 0
    let b:IrBuilder children:IntVec i room i_2 mod_div i_3 m:IrValue j q:IrValue repl i_4 epoch_end oi t:IrBlock i_5 v:IrValue x i_6 i_7 i_8 i_9 fr:IrGvnFrame in 0 0 0 0 0 let k next_epoch table_ len cap in
        cstk @ fr! cstk fr IrGvnFrame.size + !
        b ir_canon_consts
        b fr.d.addr ir_dominators
        b.nblocks@ 1 + 24 ir_calloc children!
        1 i!
        while i fr.d.order.len@ u< do
            children fr.d.idom@ fr.d.order.data@ i 3 shl + @ 3 shl + @ IntVec.[] fr.d.order.data@ i 3 shl + @ vec-push
            1 i+!
        end
        b.values.len@ room!
        0 i_2!
        while i_2 b.values.len@ u< do
            2 b.values.data@ i_2 IrValue.[] IrValue.kind@ 15 == * room+!
            1 i_2+!
        end
        b.values.len@ 1 + 1 ir_calloc mod_div!
        0 i_3!
        while i_3 b.values.len@ u< do
            b.values.data@ i_3 IrValue.[] m!
            0 k!
            m.kind@ 15 != or-if b m.b@ &k ir_is_const not end or-if k 3 < end or-if k 2147483647 > end or-if k k 1 - band not end if
                1 i_3+! continue
            end
            0 j!
            while j b.values.len@ u< and-if mod_div i_3 + u8@ sx8 not end do
                b.values.data@ j IrValue.[] q!
                q.kind@ 14 == and-if q.a@ m.a@ == end and-if q.b@ m.b@ == end if
                    mod_div i_3 + 1 u8!
                end
                1 j+!
            end
            1 i_3+!
        end
        g_ir_gvn_mod_div mod_div !
        room 1 + 8 ir_calloc repl!
        0 i_4!
        while i_4 room u< do
            repl i_4 3 shl + -1 !
            1 i_4+!
        end
        b.nblocks@ 1 + 8 ir_calloc epoch_end!
        1 next_epoch!
        0 table_!
        0 len!
        0 cap!
        g_ir_gvn_mask 63 !
        while g_ir_gvn_mask @ room u< do
            g_ir_gvn_mask dup @ 2 * 1 + !
        end
        g_ir_gvn_heads g_ir_gvn_mask @ 1 + 8 * c-xmalloc !
        g_ir_gvn_heads @ g_ir_gvn_mask @ 1 + 8 * 255 fill-bytes
        g_ir_gvn_links 0 !
        b fr.d.addr children fr.d.order.data@ @ repl &table_ &len &cap epoch_end &next_epoch ir_gvn_block
        g_ir_gvn_heads @ c-free
        g_ir_gvn_heads 0 !
        g_ir_gvn_links @ c-free
        g_ir_gvn_links 0 !
        0 oi!
        while oi b.order.len@ u< do
            b.blocks@ b.order.data@ oi 3 shl + @ IrBlock.[] t!
            0 i_5!
            while i_5 t.insns.len@ u< do
                b.values.data@ t.insns.data@ i_5 3 shl + @ IrValue.[] v!
                repl v.a@ ir_resolve v.a!
                repl v.b@ ir_resolve v.b!
                repl v.c@ ir_resolve v.c!
                0 x!
                while x v.nargs@ < do
                    x repl x v.args@[] ir_resolve v.args![]
                    1 x+!
                end
                1 i_5+!
            end
            t.term@ 2 == if
                repl t.cond@ ir_resolve t.cond!
            end
            t.term@ 1 == or-if t.term@ 2 == end if
                0 i_6!
                while i_6 t.then_e.args.len@ u< do
                    t.then_e.args.data@ i_6 3 shl + repl t.then_e.args.data@ i_6 3 shl + @ ir_resolve !
                    1 i_6+!
                end
            end
            t.term@ 2 == if
                0 i_7!
                while i_7 t.else_e.args.len@ u< do
                    t.else_e.args.data@ i_7 3 shl + repl t.else_e.args.data@ i_7 3 shl + @ ir_resolve !
                    1 i_7+!
                end
            end
            t.term@ 3 == if
                0 i_8!
                while i_8 t.ret_vals.len@ u< do
                    t.ret_vals.data@ i_8 3 shl + repl t.ret_vals.data@ i_8 3 shl + @ ir_resolve !
                    1 i_8+!
                end
            end
            1 oi+!
        end
        table_ c-free
        epoch_end c-free
        repl c-free
        g_ir_gvn_mod_div 0 !
        mod_div c-free
        0 i_9!
        while i_9 b.nblocks@ u< do
            children i_9 IntVec.[] vec-free
            1 i_9+!
        end
        children c-free
        b fr.d.addr ir_dom_free
        cstk fr !
    end end
end
wrapping
