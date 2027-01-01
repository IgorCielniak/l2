# Of l2s.sl, the compiler: a scope's code for a throw made a word of its own.
#
# A linked scope (see l2s_blocks.sl's defer) is a frame on the thread's chain with the
# address of the code that runs its defers when a throw passes.  That code lies in the
# scope's word and finds its locals through the frames, so they would have to be in them
# all the time.  Here it becomes the word `NAME[defer]`, [* | frame:ptr] -> [*], and the
# scope's frame gets a cell for each local of around it that the code reads: the local's
# value, or its address when the scope or a defer changes it.  What is left is plain ops,
# which the SSA form takes (at -O3 each word, else one with a loop): the word keeps its locals in registers, only the scope's
# frame is in memory.
#
# The text of the scope's ops is marked (CodeOp.z, LN_ENTER and so on) where it is written: a linked
# scope's frame entered, one taken off the chain (LN_DEPTH: how many frames out), the
# start and the end of its code for a throw, and a defer's bit set in its scope's frame.  L2_OPT_DISABLE=defer-words turns it off.

global ln-deps      # the frames open before each op read (-1: nothing falls in to it, -2: not known)
global ln-labs      # the labels met, and the frames open there (LabelFrames)
global ln-nlabs
global ln-open      # the frames open around the scopes entered whose code for a throw is not read yet
global ln-caps      # the cells of the scope's frame for locals (LandingLocal)
global ln-ncaps

# A local a scope's code for a throw uses.
struct LandingLocal
    field frame int         # the frame it is in, counted from the word's first (1)
    field cell int
    field by_addr bool      # its address is kept, not its value
end

# The op's mark (0: none).
[* | op:CodeOp] -> [* | mark:int]
word ln-mark
    let o:CodeOp in
        o.kind@ 0 != if 0 ret end
        o.z@ LN_END == if LN_END ret end
        o.z@ LN_ARM >= o.z@ LN_ARM 32 + < and if LN_ARM ret end
        o.z@ 4096 u< if o.z@ LN_MARK band else 0 end
    end
end

# A mark's number.
[* | op:CodeOp] -> [* | n:int]
word ln-depth CodeOp.z@ 0x3ff band LN_DEPTH / end

[* | i:int] -> [* | frames:int]
word ln-dep 8 * ln-deps @ + @ end

# The frames open at the label, set when it has none yet (n: -1 asks).
[*, label:int | n:int] -> [* | n:int]
word ln-label
    let l n in
        ln-nlabs @ for i in
            ln-labs @ i LabelFrames.[] let r:LabelFrames in r.label@ l == if r.frames@ ret end end
        end
        n 0 < if -1 ret end
        ln-labs @ ln-nlabs @ LabelFrames.[] let r:LabelFrames in l r.label! n r.frames! end
        1 ln-nlabs+!
        n
    end
end

# The labels an op's text jumps to (a match's tests) have cur frames open there (0: one has
# others); with cur -1, label is none of them.
[*, op:CodeOp, cur:int | label:int] -> [* | bool]
word ln-text-labels
    let o:CodeOp cur label in
        o.x@ 0 < if 1 ret end
        code o.x@ + dup o.y@ + let p e in
            while p 2 + e < do
                p u8@ 'L' == and-if p 1 + u8@ '_' == end if
                    # (L_N, or L_KIND_N: the number after its last _)
                    0
                    while p e < and-if p u8@ is? ['0'..'9' | 'a'..'z' | 'L' | '_'] end do
                        p u8@ is? ['0'..'9'] if 10 * p u8@ '0' - + else drop 0 end
                        1 p+!
                    end
                    cur 0 < if label == else cur ln-label cur != end if 0 ret end
                else 1 p+! end
            end
        end
        1
    end
end

# The op's text has a label of its own.
[* | op:CodeOp] -> [* | bool]
word ln-text-label?
    let o:CodeOp in
        o.x@ 0 < if 0 ret end
        o.y@ 1 - 0 max for i in code o.x@ + i + let p in p u8@ ':' == p 1 + u8@ '\n' == and if 1 ret end end end
        0
    end
end

# An op after the i'th may jump to the label.
[*, i:int | label:int] -> [* | bool]
word ln-later?
    let i l in
        while 1 i+! i rc-wn @ < do
            i rc-op let o:CodeOp in
                o.kind@ let k in
                    k is? [8 | 9 | 11 | 12 | 30 | 31] o.x@ l == and if 1 ret end
                    k is? [11 | 12] o.y@ l == and if 1 ret end
                    k 0 == and-if o -1 l ln-text-labels not end if 1 ret end
                end
            end
        end
        0
    end
end

# The frames open before each of the ops read found (0: where code joins they differ, or
# are not known).
[*] -> [* | bool]
word ln-depths
    ln-deps @ hfree ln-labs @ hfree ln-open @ hfree
    rc-wn @ 1 + 8 * halloc ln-deps! rc-wn @ 1 + 2 * LabelFrames.size * halloc ln-labs!
    rc-wn @ 1 + 8 * halloc ln-open!
    0 ln-nlabs!
    0 0
    let cur nopen in
        rc-wn @ for i in
            i rc-op let o:CodeOp in
                o.kind@ let k in
                    k 10 == cur 0 < and if
                        o.x@ -1 ln-label dup 0 < if drop i o.x@ ln-later? if -2 else -1 end end cur!
                    end
                    o ln-mark let m in
                        m LN_START == if
                            nopen 0 == if 0 ret end
                            -1 nopen+! ln-open @ nopen 8 * + @ 1 + cur!
                        end
                        cur -2 == and-if k is? [17..19] m 0 != or end cur 0 < m LN_ENTER == and or if 0 ret end
                        ln-deps @ i 8 * + cur !
                        m LN_ENTER == if ln-open @ nopen 8 * + cur ! 1 nopen+! 1 cur+! end
                        m LN_END == if -1 cur! end
                    end
                    # (a label of `label NAME` is text, and may be jumped to)
                    cur -1 == k 0 == and o ln-mark 0 == and if o ln-text-label? if -2 cur! end end
                    cur 0 >= if
                        k 0 == o ln-mark 0 == and if o cur -1 ln-text-labels not if 0 ret end end
                        k is? [8..12 | 30 | 31] if o.x@ cur ln-label cur != if 0 ret end end
                        k is? [11 | 12] if o.y@ cur ln-label cur != if 0 ret end end
                        k 18 == if 1 cur+! elif k 19 == if -1 cur+! elif k is? [9 | 14 | 15] if -1 cur! end
                    end
                end
            end
        end
        1
    end
end

# The op from i on with the mark that is of the scope around it, not of one in it (-1: none).
[*, i:int | mark:int] -> [* | i:int]
word ln-find
    0
    let i mark nest in
        while i rc-wn @ < do
            i rc-op ln-mark let m in
                nest 0 == m mark == and if i ret end
                m LN_ENTER == if 1 nest+! elif m LN_END == if -1 nest+! end
            end
            1 i+!
        end
        -1
    end
end

# The cell of the scope's frame for the local (-1: there is none).
[*, frame:int | cell:int] -> [* | cell:int]
word ln-cell
    let f k in
        ln-ncaps @ for i in
            ln-caps @ i LandingLocal.[] let c:LandingLocal in c.frame@ f == c.cell@ k == and if i 3 + ret end end
        end
        -1
    end
end

# Op i, a local's cell, is only read there.
[* | i:int] -> [* | bool]
word ln-read? 1 + "@" rc-std-call? end

# The locals of around the scope (its frame the frame'th) that ops from..to-1 use.
[*, from:int, to:int | frame:int] -> [*]
word ln-locals
    0 ln-ncaps!
    let from to s in
        to from - for j in
            from j + let i in
                i rc-op let o:CodeOp in
                    o.kind@ 17 == i ln-dep 0 >= and if
                        i ln-dep o.x@ - let f in
                            f s < f o.y@ ln-cell 0 < and if
                                ln-caps @ ln-ncaps @ LandingLocal.[] let c:LandingLocal in
                                    f c.frame! o.y@ c.cell! 0 c.by_addr!
                                end
                                1 ln-ncaps+!
                            end
                        end
                    end
                end
            end
        end
    end
end

# Which of them change while the scope is open: a use that is no read, but for a store
# before the scope (at), which is done when the scope begins.
[* | at:int] -> [*]
word ln-changed
    let at in
        rc-wn @ for i in
            i rc-op let o:CodeOp in
                o.kind@ 17 == i ln-dep 0 >= and if
                    i ln-dep o.x@ - o.y@ ln-cell let k in
                        k 0 >= and-if
                            i ln-read? i at < and-if i 1 + "swap" rc-std-call? i 2 + "!" rc-std-call? and end or not
                        end if
                            ln-caps @ k 3 - LandingLocal.[] 1 LandingLocal.by_addr!
                        end
                    end
                end
            end
        end
    end
end

[*, a:ptr | n:int] -> [*]
word ln-call let a n in 7 a n 0 rc-out4 end end

[* | n:int] -> [*]
word ln-int let n in 3 n 0 0 rc-out4 end end

# The thread's chain read, or set to what is on the stack.
[* | mark:int] -> [*]
word ln-chain@ LN_GS band if "_dfr_gs@" else "_dfr_head@" end ln-call end
[* | mark:int] -> [*]
word ln-chain! LN_GS band if "_dfr_gs!" else "_dfr_head!" end ln-call end

# In the word made, depth frames in: the address of cell k of the scope's frame.
[*, depth:int | k:int] -> [*]
word ln-frame-cell
    let d k in
        17 d 0 0 rc-out4 "@" ln-call
        k 1 + 8 * ln-int "-" ln-call
    end
end

# An op no code falls in to, which may be left out: no label (a jump that comes later may
# be to it) and nothing of a scope's.
[* | op:CodeOp] -> [* | bool]
word ln-dead?
    let o:CodeOp in
        o.kind@ is? [7 | 9 | 14 | 17..19] o ln-mark is? [LN_UNLINK | LN_ARM] or
    end
end

# The word made from ops from..to-1, the scope's frame the frame'th of its word.
[*, copy:Entry, from:int, to:int | frame:int] -> [*]
word ln-word
    let c from to s in
        rc-out-reset
        4 c 0 0 rc-out4
        18 1 0 0 rc-out4
        17 0 0 0 rc-out4 "swap" ln-call "!" ln-call
        from rc-op let o:CodeOp in
            o ln-depth if 17 0 0 0 rc-out4 "@" ln-call o.z@ ln-chain! end
        end
        to from - 1 - for j in
            from j + 1 + let i in
                i rc-op i ln-dep let o:CodeOp dep in
                    dep s - let d in
                        dep -1 == and-if o ln-dead? end if
                        elif dep 0 < if o rc-out
                        elif o.kind@ 17 == if
                            dep o.x@ - let f in
                                f s == if d o.y@ ln-frame-cell
                                elif f s < if
                                    f o.y@ ln-cell let k in
                                        d k ln-frame-cell
                                        ln-caps @ k 3 - LandingLocal.[] LandingLocal.by_addr@ if "@" ln-call end
                                    end
                                else o rc-out end
                            end
                        elif o ln-mark LN_UNLINK == dep o ln-depth - s == and if
                            d 0 ln-frame-cell "@" ln-call o.z@ ln-chain!
                        else o rc-out end
                    end
                end
            end
        end
        19 0 0 0 rc-out4
        15 0 0 0 rc-out4
        rc-turn
        c rc-save
    end
end

# The scope's frame entered with the word made's address, in place of op at.
[*, copy:Entry, at:int | n:int] -> [*]
word ln-enter
    let c:Entry at n in
        at rc-op at ln-dep let o:CodeOp dep in
            o.z@ ln-chain@
            33 c.name@ c.name_len@ 0 rc-out4
            0 ln-int
            ln-ncaps @ for i in
                ln-caps @ i LandingLocal.[] let l:LandingLocal in
                    17 dep l.frame@ - l.cell@ 0 rc-out4
                    l.by_addr@ not if "@" ln-call end
                end
            end
            18 n 0 0 rc-out4
            n for i in
                17 0 n 1 - i - n rc-out4 "swap" ln-call "!" ln-call
            end
            17 0 0 n rc-out4 8 ln-int "+" ln-call
            o.z@ ln-chain!
        end
    end
end

# The for loop of that label starts between the two ops.
[*, from:int, to:int | label:int] -> [* | bool]
word ln-loop-within?
    let from to l in
        to from - 0 max for i in
            from i + rc-op let o:CodeOp in o.kind@ is? [11 | 30] o.x@ l == and if 1 ret end end
        end
        0
    end
end

# The word's ops again: the scope's frame entered at op at, its code for a throw (ops
# from..to) gone, its frame the frame'th.
[*, entry:Entry, copy:Entry, at:int, from:int, to:int | frame:int] -> [*]
word ln-rest
    ln-ncaps @ 3 + 1
    let e c at from to s n in_scope in
        rc-out-reset
        rc-wn @ for i in
            i rc-op i ln-dep let o:CodeOp dep in
                i at == if c at n ln-enter
                elif i from >= i to <= and if
                elif dep -1 == and-if o ln-dead? end if
                elif dep 0 < if o rc-out
                elif i at < if o rc-out
                elif i to > dep s < and if 0 in_scope! o rc-out
                elif in_scope not if o rc-out
                elif o.kind@ 17 == dep o.x@ - s == and if o.kind@ o.x@ o.y@ n rc-out4
                elif o ln-mark LN_UNLINK == dep o ln-depth - s == and if
                    17 o ln-depth 0 n rc-out4 "@" ln-call o.z@ ln-chain!
                elif o.kind@ 28 == and-if at i o.y@ ln-loop-within? not end if
                    # (the counter of a loop around the scope: the frame's new cells further)
                    28 o.x@ ln-ncaps @ + o.y@ o.z@ ln-ncaps @ + rc-out4
                else o rc-out end
            end
        end
        rc-turn
        e rc-save
    end
end

# The scope from op at on, with its code for a throw (ops from..to), reads cells of the
# return stack past its frame that the new one or the word made would not find: with
# rpick, or the index of a loop around it in the code for a throw.
[*, at:int, from:int | to:int] -> [* | bool]
word ln-far?
    let at from to in
        rc-wn @ at - 0 max for j in
            at j + let i in
                i ln-dep at ln-dep > and-if i "rpick" rc-std-call? end if 1 ret end
                i rc-op let o:CodeOp in
                    o.kind@ 28 == i from >= and i to <= and and-if from i o.y@ ln-loop-within? not end if 1 ret end
                end
            end
        end
        0
    end
end

# The scope entered at op at of the word, read: its code for a throw made a word (the
# seq'th of the word's).
[*, entry:Entry, at:int | seq:int] -> [* | bool]
word ln-scope
    let e at seq in
        ln-depths not if 0 ret end
        at 1 + LN_START ln-find at 1 + LN_END ln-find
        let from to in
            from 1 < to from < or if 0 ret end
            # (the code's label, before it)
            from 1 - rc-op CodeOp.kind@ 10 != if 0 ret end
            at ln-dep 1 + let s in
                from to s ln-locals
                ln-ncaps @ 60 > if 0 ret end
                at from to ln-far? if 0 ret end
                at ln-changed
                "_dfr_code" find-name let base in
                    base 0 == if 0 ret end
                    ct-tb-n @ let t in
                        e Entry.name@ e Entry.name_len@ tb-append "[defer" tb-append
                        seq if seq 1 + tb-dec end ']' tb-byte
                        base t tb-take str-text entry-copy
                    end
                    let c in
                        e c qs-slot not if 0 ret end
                        cur-def @ cur-def e !
                        c Entry.name@ c Entry.name_len@ call-add
                        "_dfr_gs@" call-add "_dfr_gs!" call-add "_dfr_head@" call-add "_dfr_head!" call-add
                        cur-def c !
                        "_dfr_gs!" call-add "_dfr_head!" call-add
                        cur-def swap !
                        c from to s ln-word
                        e rc-load
                        e c at from 1 - to s ln-rest
                        e rc-load
                    end
                end
            end
        end
        1
    end
end

# The defers' bits set by plain ops.
[*] -> [*]
word ln-bits
    rc-out-reset
    rc-wn @ for i in
        i rc-op let o:CodeOp in
            o ln-mark LN_ARM == if
                17 0 2 0 rc-out4 "dup" ln-call "@" ln-call
                1 o.z@ LN_ARM - shl ln-int "bor" ln-call "!" ln-call
            else o rc-out end
        end
    end
    rc-turn
end

# The word's linked scopes, each code for a throw a word.
[* | entry:Entry] -> [*]
word ln-entry
    0 0
    let e i seq in
        e rc-load ln-bits e rc-save
        while i rc-wn @ < do
            i rc-op ln-mark LN_ENTER == and-if rc-wn @ 4096 < e i seq ln-scope and end if 1 seq+! end
            1 i+!
        end
    end
end

# A scope whose defers have bits is in the ops of the word.
[* | entry:Entry] -> [* | bool]
word ln-has?
    rc-rec dup CodeOps.at@ swap CodeOps.count@
    let p n in n for i in p i CodeOp.[] ln-mark is? [LN_ENTER | LN_ARM] if 1 ret end end end
    0
end

# The word has a loop: without -O3 only such a word is the SSA form's (hot-plan).
[* | entry:Entry] -> [* | bool]
word ln-loops?
    rc-rec dup CodeOps.at@ swap CodeOps.count@
    let p n in
        n for i in
            p i CodeOp.[] let o:CodeOp in
                o.kind@ 12 == if 1 ret end
                o.kind@ is? [8 | 9] if
                    i for j in
                        p j CodeOp.[] let q:CodeOp in q.kind@ 10 == q.x@ o.x@ == and if 1 ret end end
                    end
                end
            end
        end
        0
    end
end

# Each linked scope of the words the program reaches (and of those made here).
[*] -> [*]
word rc-landings
    "defer-words" rc-rule-off? if ret end
    0
    let i in
        ln-caps @ 0 == if 4096 LandingLocal.size * halloc ln-caps! end
        while i nwords @ < do
            dict i Entry.[] let e in
                e rc-opt? and-if e ln-has? end and-if opt-o3 @ or-if e ln-loops? end end if e ln-entry end
            end
            1 i+!
        end
    end
end
