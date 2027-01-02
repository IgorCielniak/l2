# Of l2s.sl, the compiler: the check of kinds: each definition's operations followed with
# the type of every cell, and what is told of a value that does not fit.

# ---- The walk
#
# After the stack check followed a definition's paths (each op's depth and
# whether it is reached are known), its ops are gone through once in their
# order with the kinds of the cells: a jump forward leaves its kinds at its
# target, where they are joined; a jump back to a loop's head whose kinds
# differ from those the head started with widens them there, and the
# definition is gone through again (the warnings are the last round's).

# A local a test left none of its kind.
struct Narrowed
    field slot FrameCell*
    field from int          # the ops it holds in
    field end int
    field way int           # see kw-none; 0: it is not 0 there
end

# A frame the code enters.
struct KindFrame
    field outer int         # the one around it (its number, 0: none)
    field cells int
    field at FrameCell*
end

# What is kept of a frame's cell.
struct FrameCell
    field kind int          # -1: nothing stored yet
    field name ptr          # a let local's with a kind of its own (0 0: none)
    field name_len int
end

# The kinds kept at an op, their cells after it.
struct KindsAt
    field round int
    field frame int
end

global kw-callee:Entry  # the word whose arguments are looked at
global kw-e:Entry       # the definition
global kw-ops:LogOp
global kw-n
global kw-sdep          # the depth at each op (a cell each)
global kw-seen          # whether each op is reached (a byte each)
global kw-tgt           # where the branches go, as fx-follow-ops has it
global kw-lh            # which ops are loops' heads (a byte each)
global kw-end           # the depth at the end
global kw-nin           # how far below its start it reads the stack
global kw-st            # 64 cells: the kinds, from the lowest on
global kw-pc            # the op looked at
global kw-limn          # the locals a test left none of their kind, and
sized_global kw-lims 512 # each (Narrowed)
global kw-fr            # the innermost frame (its number, 0: none)
global kw-frs:KindFrame  # the frames, in the order the code enters them
global kw-frn
global kw-fwd           # by op: what the jumps to it left there (0: none)
global kw-heads         # by op: a loop's head's kinds
global kw-top           # the free scratch memory
global kw-round
global kw-again         # the round changed something it had used

# The warnings; kw-wn0 those of the definitions before this one.
struct KindWarning
    field entry Entry*
    field op LogOp*
    field what int
    field x                 # three values, by what
    field y
    field z
    field u                 # (a word's address or quotation: the kind it gets)
end

global kw-w:KindWarning
global kw-wn
global kw-wc
global kw-wn0

[*, op:LogOp, what:int, any, y:any | z:any] -> [*]
word kw-warn
    let o what x y z in
        # (a text where a number belongs: said once for its two cells)
        what 23 == kw-wn @ kw-wn0 @ > and and-if
            kw-w@ kw-wn @ 1 - KindWarning.[] let r:KindWarning in
                r.op@ o == r.what@ what == and r.x@ x == and r.y@ y == and r.z@ z == and
            end
        end if ret end
        kw-w kw-wn kw-wc KindWarning.size sr-room
        kw-w@ kw-wn @ KindWarning.[]
        let r:KindWarning in kw-e@ r.entry! o r.op! what r.what! x r.x! y r.y! z r.z! 0 r.u! end
        kw-wn kw-wn @ 1 + !
    end
end

# The word's effect names a kind there is none of.
[*, entry:Entry, addr:ptr | n:int] -> [*]
word kw-unknown-kind
    kf-quiet @ if 2drop drop ret end
    # (in a checkpoint)
    cp-now@ if ct-str let s in cp-now@ 14 0 s cp-warn end drop ret end
    kw-e@
    let e a n was in
        kw-e e !
        0 0 a n 0 kw-warn
        kw-e was !
    end
end

# The kind of the cell at that depth (0: none kept so deep or so high).
[* | depth:int] -> [* | addr:ptr]
word kw-at
    kw-nin @ + dup 0 < over 63 > or if drop 0 ret end
    8 * kw-st @ +
end

[* | depth:int] -> [* | c:int]
word kw@ kw-at dup if @ end end

[*, depth:int | c:int] -> [*]
word kw! swap kw-at dup if swap ! else drop kw-widen end end

[* | number:int] -> [* | frame:KindFrame]
inline word kw-frame KindFrame.size * kw-frs@ + end

# Where the kind of a frame's cell is kept, from the kind of its address.
[* | c:int] -> [* | cell:FrameCell]
word kw-slot
    let c in c 32 shr 0xffff band kw-frame KindFrame.at@ c 48 shr FrameCell.[] end
end

# A frame's cell whose address goes elsewhere: a local without a kind of
# its own may hold anything.
[* | c:int] -> [*]
word kw-widen
    let c in
        c KC-CELL band if
            c kw-slot
            let s:FrameCell in s.name_len@ 0 == s.kind@ 0 != and if 0 s.kind! kw-again 1 ! end end
        end
    end
end

# kc-join; an address of a local that is lost in it is one gone elsewhere.
[*, a:int | b:int] -> [* | c:any]
word kw-join
    let a b in
        a b kc-join
        let c in
            a c != if a kw-widen end
            b c != if b kw-widen end
            c
        end
    end
end

# A value of kind v in a let local of another (op 0: its first, told at the
# name).
[*, op:LogOp, slot:FrameCell | v:int] -> [*]
word kw-misfit
    let o s:FrameCell v in o 2 s.name@ s.name_len@ s.kind@ kc-id v s.kind@ kc-id kc-text-as? if K-STR else v kc-part-id end 16 shl bor v kc-word? if 1 32 shl bor end kw-warn end
end

# A value of kind v stored in the frame's cell whose address c is.
[*, op:LogOp, c:int | v:int] -> [*]
word kw-store
    let o c v in
        c kw-slot
        let s:FrameCell in
            s.name_len@ if
                kx-on @ if v s.kind@ kc-part-id 3 kx-used end
                v s.kind@ kc-part-id kc-fits? not if o s v kw-misfit end
                v kw-widen
                ret
            end
            s.kind@ -1 == if v s.kind! ret end
            s.kind@ v kw-join
            let j in j s.kind@ != if j s.kind! kw-again 1 ! end end
        end
    end
end

# The cells kept at that depth.
[* | depth:int] -> [* | n:int]
word kw-cells kw-nin @ + 0 max 64 min end

# The kinds kept at an op: a cell of the round, the frame, then the cells.
[*, table:ptr, pc:int | depth:int] -> [* | rec:KindsAt]
word kw-rec
    let t pc d in
        t pc 8 * +
        let at in
            at @ dup if ret end drop
            d kw-cells 2 + 8 *
            let n in
                at kw-top @ !
                kw-top kw-top @ n + !
                at @ 0 !
            end
            at @
        end
    end
end

# The kinds now kept there.
[*, rec:KindsAt | depth:int] -> [*]
word kw-keep
    let r:KindsAt d in
        kw-round @ r.round! kw-fr @ r.frame!
        d kw-cells for i in r KindsAt.size + i 8 * + i 8 * kw-st @ + @ ! end
    end
end

# The kinds now joined into those kept there.
[*, rec:KindsAt | depth:int] -> [* | changed:int]
word kw-meet
    0
    let r:KindsAt d ch in
        d kw-cells for i in
            r KindsAt.size + i 8 * +
            let p in
                p @ i 8 * kw-st @ + @ kw-join
                let j in j p @ != if p j ! 1 ch! end end
            end
        end
        ch
    end
end

# The kinds kept there are those now.
[*, rec:KindsAt | depth:int] -> [*]
word kw-load
    let r:KindsAt d in
        kw-fr r.frame@ !
        d kw-cells for i in i 8 * kw-st @ + r KindsAt.size + i 8 * + @ ! end
    end
end

[* | pc:int] -> [* | depth:any]
word kw-depth-at dup kw-n @ >= if drop kw-end @ else 8 * kw-sdep @ + @ end end

# A path goes to the op `to`.
[*, from:int | to:int] -> [*]
word kw-jump
    let from to in
        to kw-depth-at
        let d in
            to from <= if
                kw-heads @ to 8 * + @
                let r in r if r d kw-meet if kw-again 1 ! end end end
                ret
            end
            kw-fwd @ to d kw-rec
            let r:KindsAt in
                r 0 == if ret end
                r.round@ kw-round @ != if r d kw-keep else r d kw-meet drop end
            end
        end
    end
end

# A loop's head: the kinds joined with those the round before found there.
[* | pc:int] -> [*]
word kw-head
    let pc in
        pc kw-depth-at
        let d in
            kw-heads @ pc d kw-rec
            let r:KindsAt in
                r 0 == if ret end
                r.round@ 0 == if r d kw-keep else r d kw-meet drop r d kw-load end
            end
        end
    end
end

# Nothing is known of the cells from a depth on, the depth being d before
# and nd now.
[*, from:int, d:int | nd:int] -> [*]
word kw-forget
    let from d nd in
        from kw-nin @ neg max from!
        from d min d min from!
        while from d < do from kw@ kw-widen from 0 kw! 1 from+! end
        nd 64 min nd!
        while from nd < do from 0 kw! 1 from+! end
    end
end

# ---- Operators

# The result of an arithmetic operator (rule 4: * / and shifts; 5: % and
# shr, which an address may be hashed with) or a
# bitwise one (7), or its warning.
[*, op:LogOp, a:int | b:int] -> [* | c:int]
word kw-op-kind
    # (`"a" + "b"`: one text's address and length added; a text named before may mean its end)
    let o:LogOp x y in
        y KC-LIT 0xffffff bor band K-STR KC-LIT bor 1 16 shl bor == and-if
            x KC-LIT 0xffffff bor band K-STR KC-LIT bor == and-if o lg-buf > end and-if o LogOp.size - LogOp.kind@ 2 == end and-if o.a@ o.n@ "+" s= end
        end
        if o 43 0 0 0 kw-warn K-PTR ret end
        o x y
    end
    kc-one swap kc-one swap 0
    let o:LogOp a b rule in
        o.a@ o.n@ find-name let e:Entry in e if e library-name else 0 0 end end let on onn in
            on onn kf-rule rule!
            b KC-ZERO band if
                onn 1 == a kc-id K-FLOAT != and if on u8@ dup '/' == swap '%' == or if o 22 0 0 0 kw-warn end end
            end
        end
        a kc-id b kc-id
        let i j in
            i K-FLOAT == j K-FLOAT == or if
                i 0 == j 0 == or if o 5 a b 0 kw-warn 0 ret end
                i j == if o 6 0 0 0 kw-warn K-FLOAT ret end
                a b bor KC-ZERO band if 0 ret end
                o 4 a b 0 kw-warn 0 ret
            end
            i kd-form dup 2 == swap 5 == or j kd-form dup 2 == swap 5 == or
            let ip jp in
                ip jp and if
                    rule 3 == if K-INT ret end
                    rule 6 == if i j == if i else K-PTR end ret end
                    rule 5 == if K-INT ret end
                    o 3 a b 0 kw-warn K-PTR ret
                end
                i 0 == j 0 == or if kx-on @ if o a b kx-op else 0 end ret end
                ip jp or if
                    # (an address and a number)
                    ip if j else i end kd-form
                    let f in
                        f 1 == ip if b else a end KC-LIT band 0 != or not if o 7 a b 0 kw-warn 0 ret end
                    end
                    rule 2 == if ip if i else j end kd-moved ret end
                    rule 3 == if ip if i kd-moved else o 7 a b 0 kw-warn 0 end ret end
                    rule 5 == if ip if K-INT else o 7 a b 0 kw-warn 0 end ret end
                    rule 7 == if a b bor KC-SMALL band o kc-band? and if K-INT else K-PTR end ret end
                    rule 6 == if K-PTR ret end
                    o 7 a b 0 kw-warn 0 ret
                end
            end
            a b band KC-LIT band
            let lit in
                i kd-form j kd-form
                let f g in
                    # (0 and an offset: an address when the 0 stands for one)
                    rule 2 == a b bor KC-ZERO band 0 != and if 0 ret end
                    f 1 == g 1 == and if K-INT lit bor ret end
                    # (a set of bits stays one of its kind under band, bor and
                    # bxor; an enum's value counts as a number in arithmetic)
                    rule 7 == if
                        f 8 == i j == b KC-LIT band 0 != or and if i ret end
                        g 8 == a KC-LIT band 0 != and if j ret end
                    end
                    f 7 >= g 1 == g 7 >= or and g 7 >= f 1 == and or if K-INT ret end
                    # (a kind of its own, with its like or a literal)
                    i j == if i lit bor ret end
                    i j kd-under? if j ret end
                    j i kd-under? if i ret end
                    f 4 == b KC-LIT band 0 != and if i ret end
                    g 4 == a KC-LIT band 0 != and if j ret end
                    o 7 a b 0 kw-warn 0
                end
            end
        end
    end
end

# A comparison's operands: of one family, or one a literal.
[*, op:LogOp, a:int | b:int] -> [*]
word kw-compare
    let o:LogOp a b in
        # (a text's address and its length)
        a 0xffffff band K-STR == b 0xffffff band K-STR 1 16 shl bor == and if
            o.a@ o.n@ "==" s= o.a@ o.n@ "!=" s= or if o 24 0 0 0 kw-warn ret end
        end
        a kc-one a! b kc-one b!
        a kc-id dup kd-loose? if drop K-INT end b kc-id dup kd-loose? if drop K-INT end
        let i j in
            i 0 == j 0 == or if
                i K-FLOAT == j K-FLOAT == or if o 5 a b 0 kw-warn end
                kx-on @ if o a b kx-compare end
                ret
            end
            i K-FLOAT == j K-FLOAT == or if
                i j == if o 6 0 0 0 kw-warn elif a b bor KC-ZERO KC-BITS bor band not if o 4 a b 0 kw-warn end
                ret
            end
            a i j kw-alike? b j i kw-alike? or not if o 7 a b 0 kw-warn end
        end
    end
end

# A cell c of kind i may be compared with one of kind j.
[*, c:int, i:int | j:int] -> [* | bool]
word kw-alike?
    let c i j in
        i j kd-under? c KC-LIT band 0 != or if 1 ret end
        c KC-CINT band if c j kc-fits? if 1 ret end end
        i kd-form j kd-form
        let f g in
            f 1 == g 1 == and
            f 2 == f 5 == or g 2 == g 5 == or and or
        end
    end
end

# ---- Calls

# A call of an operator (its rule) at that depth.
[*, op:LogOp, rule:int | d:int] -> [*]
word kw-known
    let o rule d in
        rule 7 <= if
            o d 2 - kw@ d 1 - kw@ kw-op-kind
            d 2 - kw@ kw-widen d 1 - kw@ kw-widen
            d 2 - swap kw!
            ret
        end
        rule
        match
            [8] => o d 2 - kw@ d 1 - kw@ kw-compare d 2 - K-FLAG kw!
            [9] => o d 2 - kw@ kw-truth o d 1 - kw@ kw-truth d 2 - K-FLAG kw!
            [10] => o d 1 - kw@ kw-truth d 1 - K-FLAG kw!
            [11] => d 1 - o d 1 - kw@ kw-unary kw!
            [12] => d 1 - o d 1 - kw@ kw-unary kw!
            [13] =>
                d 1 - kw@
                let a in
                    a KC-CELL band if
                        d 1 - a kw-slot kw-local-kind kw!
                    else
                        o a kw-address d 1 - a kc-part-id kd-pointee kw!
                    end
                end
            [14] =>
                d 2 - kw@
                let a in
                    a KC-CELL band if a kw-slot kw-lims-drop o a d 1 - kw@ kw-store
                    else
                        o a d 1 - kw@ kw-store-at
                        d 1 - kw@ kw-widen
                    end
                end
            [_] => 0 drop
        end
    end
end

# A value tested: anything but a float.
[*, op:LogOp | c:int] -> [*]
word kw-truth kc-part-id K-FLOAT == if 8 0 0 0 kw-warn else drop end end

# `&NAME` of a global given to a word that reads or writes there: that is the
# address of its code. (1 when it was told.)
[*, op:LogOp | c:int] -> [* | told:bool]
word kw-code-of-global
    let o c in
        c KC-WORD band 0 == c kc-quote? or c kc-captured or if 0 ret end
        c kc-word let e:Entry in
            e.name@ e.name_len@ gv-global? not if 0 ret end
            o 41 e 0 0 kw-warn 1
        end
    end
end

# What @ and ! are given: an address.
[*, op:LogOp | c:int] -> [*]
word kw-address
    let o c in
        o c kw-code-of-global if ret end
        kx-on @ if c K-PTR 2 kx-used end
        c KC-ZERO band if o 20 0 0 0 kw-warn elif c K-PTR kc-fits? not if o 9 c 0 0 kw-warn end
    end
end

# A global of gvars.sl: an :asm word NAME with a NAME+! beside it.
[*, addr:ptr | n:int] -> [* | bool]
word gv-global?
    let a n in
        n 1 < if 0 ret end
        a n find-name let e:Entry in
            e 0 == if 0 ret end
            e.flags@ 16 band 0 == if 0 ret end
        end
        a n "+!" sf-word? 0 !=
    end
end

# A value that is known to be an address.
[* | c:int] -> [* | bool]
word kc-address?
    kc-one
    let c in c KC-ZERO band if 0 else c kc-id kd-form dup 2 == swap 5 == or c KC-WORD band 0 != or end end
end

# The kind of the value a store is given: a global's name puts its address.
[*, op:LogOp | v:int] -> [* | v:int]
word kw-value-kind
    let o:LogOp v in
        o LogOp.size - o!
        v 0 == and-if o lg-buf >= and-if o.kind@ 3 == end end if o.a@ o.n@ gv-global? if K-PTR ret end end
        v
    end
end

# What ! is given: an address, and the value, which one that is swapped
# with the address is.
[*, op:LogOp, c:int | v:int] -> [*]
word kw-store-at
    let o:LogOp c v in
        c K-PTR kc-fits? not c KC-ZERO band or if o v kw-value-kind v! end
        c K-PTR kc-fits? not c KC-ZERO band or v kc-address? and if o 21 c v 0 kw-warn else o c kw-address end
        c kc-part-id kd-pointee let to in to and-if v to kc-fits? not end if o 28 v to c kc-part-id kw-warn end end
    end
end

# What the called word's text says it does with memory (0: nothing is known, or it is no :asm).
[*] -> [* | touch:AsmTouch|0]
word kw-callee-touch
    kw-callee@ let e:Entry in
        e 0 == if 0 ret end
        # (a word that is one call only: another name of it)
        e.flags@ 16 band 0 == if
            e lw-rec let r:Def in
                r.logged@ and-if r.ops_end@ r.ops@ - LogOp.size == end and-if r.ops@ LogOp.kind@ 3 == end not if 0 ret end
                r.ops@ let o:LogOp in o.a@ o.n@ find-name end e!
                e 0 == if 0 ret end
            end
        end
        e asm-touch
    end
end

# It only stores its second input at the first.
[*] -> [* | bool]
word kw-callee-stores?
    kw-callee-touch let t:AsmTouch in
        t and-if t.nin@ 2 == end and-if t.writes@ 1 == end and-if t.sure@ 1 band end and-if t.keeps@ 2 == end
    end
end

# It reads or writes at its first input alone, whatever else it is given.
[*] -> [* | bool]
word kw-callee-at-first?
    kw-callee-touch let t:AsmTouch in t and-if t.sure@ 1 band end and-if t.reads@ t.writes@ bor 1 == end end
end

# The literal 0 given as input i, a pointer, of a word with n of them: a
# word that surely reads or writes there. (Others may take a 0 for none.)
[*, op:LogOp, i:int, at:int | n:int] -> [*]
word kw-zero-given
    kw-callee-touch let o i at n t:AsmTouch in
        t 0 == if
            # (a struct's field at 0)
            i 0 == if
                kw-callee@ let e:Entry in
                    e 0 == if ret end
                    e.name@ e.name_len@ sw-read
                end
                dup SW-GET == over SW-SET == or over SW-ELEM-GET == or swap SW-ELEM-SET == or if o 20 0 0 0 kw-warn end
            end
            ret
        end
        t.sure@ i shr 1 band if
            i 0 == and-if kw-callee-stores? end if o 0 kc-literal at 1 + kw@ kw-store-at else o 20 0 0 0 kw-warn end ret
        end
        # (as many bytes as a number says: not where that is 0, or the word looks at the address)
        t.reads@ t.writes@ bor i shr 1 band 0 == t.asked@ i shr 1 band or if ret end
        0 let counts in
            n for k in
                t.reads@ t.writes@ bor k shr 1 band not if
                    1 counts! at k + kw@ KC-ZERO band if ret end
                end
            end
            counts if o 20 0 0 0 kw-warn end
        end
    end
end

# The words given a string literal's length alone, and how deep its address
# lies: 8 at most of a definition.
global kw-texts
global kw-textn

# A word of one input, a number, given the length of the string literal before it.
[*, op:LogOp | d:int] -> [*]
word kw-text-given
    let o d in
        kw-textn @ let n in
            n 8 >= o lg-buf <= or if ret end
            o LogOp.size - LogOp.kind@ 2 != if ret end
            kw-texts @ 0 == if 128 halloc kw-texts! end
            kw-texts @ n 16 * + dup o ! 8 + d 2 - !
            n 1 + kw-textn!
        end
    end
end

# Where the definition ends, d cells deep: such a text's address that is
# still there and that its effect does not name, or that main leaves.
[* | d:int] -> [*]
word kw-texts-left
    kw-textn @ 0 == if drop ret end
    let d in
        kw-e@ let e:Entry in
            e fx-decl
            fd-hi @ fd-ho @ and if fd-out @ fd-in @ - d == else e.name@ e.name_len@ "main" s= not end if ret end
        end
        kw-textn @ for i in
            kw-texts @ i 16 * + dup @ swap 8 + @ let o at in
                at d < if at kw@ else 0 end KC-LIT 0xffffff bor band K-STR KC-LIT bor == if o 23 0 0 0 kw-warn end
            end
        end
        kw-textn 0 !
    end
end

# A word given v on top, the literal 0 or a string literal's length: one
# that divides by it, or prints it as a number.
[*, op:LogOp, d:int | v:int] -> [*]
word kw-plain
    let o:LogOp d v in
        o.a@ o.n@
        match
            ["u/" | "u%" | "*/"] => v KC-ZERO band if 22 else 0 end
            ["puti" | "putu" | "putiln" | "putuln" | "putc"] =>
                v KC-ZERO band if 0 else 23 end
            [_] => 0
        end
        let what in
            what if
                o.a@ o.n@ fx-entry dup if lw-rec Def.file@ file-stdlib? end if
                    what 23 == if o d kw-text-given else o what 0 0 0 kw-warn end
                end
            end
        end
    end
end

# `addr 0 len memset`, as C has it: a literal 0 as the length fills nothing.
[*, op:LogOp | e:Entry] -> [*]
word kw-fills-none
    let o:LogOp e:Entry in
        o.a@ o.n@ is? ["memset" | "memset_bytes"] and-if e lw-rec Def.file@ file-stdlib? end if o 42 0 0 0 kw-warn end
    end
end

# neg, abs, bnot, inc and dec: of a number.
[*, op:LogOp | c:int] -> [* | c:int]
word kw-unary
    kc-one
    let o:LogOp c in
        c kc-id
        match
            [0] => 0
            [4] => o 5 c 0 0 kw-warn 0
            [_] =>
                c kc-id kd-form
                match
                    [1] => K-INT c KC-LIT band bor
                    [2 | 5] => o.a@ u8@ dup 'i' == swap 'd' == or if K-PTR else o 10 c 0 0 kw-warn 0 end
                    [7] => K-INT
                    [_] => c 0xffff band
                end
        end
    end
end

# A call of a word with a signature, the depth before and after it.
[*, op:LogOp, sig:Sig, d:int | nd:int] -> [*]
word kw-call
    let o s:Sig d nd in
        s.ins@ 32 shr 3 band
        let more in
            more 2 == if o s d kw-tail kw-nin @ neg d nd kw-forget ret end
            more if o s d nd kw-variadic ret end
        end
        s.ins@ 0xffffffff band s.outs@
        let nin nout in
            nd d - nout nin - != nin 32 > or nout 32 > or if d nin - d nd kw-forget ret end
            o s d nin - nin kw-args
            # (the outputs, made before the inputs' cells go: a word's names
            # may carry them across)
            nout for i in
                s nin i + kf-cell
                let c:SigCell in
                    c.kind@
                    c.like@ dup 0 >= if
                        s over kf-cell SigCell.kind@ swap s swap d nin - kw-lettered
                        let dk a in
                            drop
                            dk 0 == if a elif a kc-id 0 == a KC-LIT band 0 != or if dk else a end
                        end
                    else drop end
                    # (what a list gives is not the literal given for when it has none)
                    s.open@ if
                        s c kb-out dup 0 >= if nip
                        elif drop c kf-letter and-if dup KC-CELL band 0 == end if dup KC-ZERO band if drop 0 else kc-id end end
                    end
                    kw-out i 8 * + swap !
                end
            end
            # (an address of a local that is no output goes elsewhere)
            nin for i in
                d nin - i + kw@
                let a in
                    a KC-CELL band if
                        0 nout for j in j 8 * kw-out + @ a == or end not if a kw-widen end
                    end
                end
            end
            nout for i in d nin - i + i 8 * kw-out + @ kw! end
        end
    end
end

# The arguments a word whose effect varies names after its `...`; told when there are fewer,
# with what the definition itself is given.
[*, op:LogOp, sig:Sig | d:int] -> [*]
word kw-tail
    let o s:Sig d in
        s.ins@ 0xffffffff band
        let n in
            kw-e@ kf-of let own in
                own 100 >= and-if own as Sig Sig.ins@ SIG-TAIL band 0 == end if
                    own as Sig Sig.ins@ 0xffffffff band d + 0 max let there in there n < if o 45 n there 0 kw-warn end end
                end
            end
            d n - kw-nin @ neg >= n 32 <= and if o s d n - n kw-args end end
    end
end

# A call of a C function with `...`: the parameters it names, the first
# ones, and its result.
[*, op:LogOp, sig:Sig, d:int | nd:int] -> [*]
word kw-variadic
    let o s:Sig d nd in
        s.ins@ 0xffffffff band s.outs@
        let nin nout in
            nd nout -
            let at in
                at nin + d <= at kw-nin @ neg >= and if o s at nin kw-args end
                at d nd kw-forget
                nout if at s nin kf-cell SigCell.kind@ kw! end
            end
        end
    end
end

sized_global kw-out 256

# What the input j is, or another one that has its type by a letter; the
# inputs from depth at on.
[*, sig:Sig, j:int | at:int] -> [* | c:any]
word kw-lettered
    let s:Sig j at in
        at j + kw@
        s.ins@ 0xffffffff band for i in
            s i kf-cell SigCell.like@ j == if
                at i + kw@
                let c x in x kc-id if c kc-id if c x kc-join else x end else c end end
            end
        end
    end
end

# Two cells an effect gives one letter: they may be compared (kw-compare).
[*, a:int | b:int] -> [* | bool]
word kw-same?
    kc-one swap kc-one
    let b a in
        a kc-id dup kd-loose? if drop K-INT end b kc-id dup kd-loose? if drop K-INT end
        let i j in
            i 0 == j 0 == or i j == or if 1
            elif i K-FLOAT == j K-FLOAT == or if a b bor KC-ZERO KC-BITS bor band 0 !=
            else a i j kw-alike? b j i kw-alike? or end
        end
    end
end

# The address of a local that holds a struct of that kind, itself an
# address: `&p` where `p` is meant.
[*, c:int | id:int] -> [* | bool]
word kw-holds?
    let c id in
        c KC-CELL band and-if id kd-form 5 == end and-if c kw-slot FrameCell.kind@ dup -1 != swap kc-id id == and end
    end
end

# An argument of kind c fits a signature's cell.  A C function's integer
# parameter takes a kind over int too: C has none of its own.
[*, c:int | cell:SigCell] -> [* | bool]
word kw-arg-fits?
    let c p:SigCell in
        c p.kind@ kc-id kc-fits? if c p.kind@ kc-id kw-holds? not ret end
        p.like@ -2 == p.kind@ kc-id kd-form 1 == and if c kc-one kc-id kc-root kd-form 1 == ret end
        0
    end
end

# The arguments (n of them, the first at depth at) against the kinds the
# signature gives: a tuple's cells together.
[*, op:LogOp, sig:Sig, at:int | n:int] -> [*]
word kw-args
    let o s:Sig at n in
        s.open@ if
            kb-begin
            n for i in
                s i kf-cell SigCell.kind@ kc-id let p in
                    p kd-ent Kind.open@ if p i at i + kw@ kc-part-id kb-given end
                    kb-wide @ and-if s kb-valued? end if o 29 s i kf-cell kb-wide @ 0 kw-warn end
                    0 kb-wide!
                end
            end
        end
        0
        let i in
            while i n < do
                s i kf-cell
                let c:SigCell in
                    c.kind@ kc-id dup if kd-cells else drop 1 end
                    let w in
                        kx-on @ and-if c.kind@ 0 == or-if i kx-guess? end end if i at i + kw@ kx-given end
                        kx-on @ c.kind@ kc-id 0 != and if
                            w 1 == if at i + kw@ c.kind@ kc-id i kx-guess? if 1 else 3 end kx-used else at i + kw@ at i 1 + + kw@ c.kind@ kc-id kx-text end
                        end
                        w 1 == if
                            at i + kw@
                            let v in
                                s.open@ and-if c kf-letter dup if kb-at @ end dup and-if dup kd-cells 1 == end if v swap kc-fits? not else drop 0 end end if
                                    o 28 v c kf-letter kb-at @ 0 kw-warn
                                elif c.like@ 0 >= and-if at c.like@ + kw@ v kw-same? not end if o 26 c at c.like@ + kw@ v kw-warn
                                elif v c kw-arg-fits? not if
                                    i 0 == n 2 == and and-if o at 1 + kw@ kw-value-kind kc-address? kw-callee-stores? and end if
                                        o v at 1 + kw@ kw-store-at
                                        # (the second is told too)
                                        n i!
                                    else o 1 c v 0 kw-warn end
                                elif v KC-ZERO band if c.kind@ kc-id kd-form dup 2 == swap 5 == or if
                                        o i at n kw-zero-given
                                        # (a store's value is told with it)
                                        i n 2 - == if kw-callee-stores? if n i! end end
                                    end
                                elif v KC-WORD band if
                                    i 0 == kw-callee-at-first? and and-if o v kw-code-of-global end not if o c v kw-code end
                                elif n 1 == if
                                    v KC-LIT 0xffffff bor band K-STR KC-LIT bor 1 16 shl bor == c.kind@ kc-id K-INT == and if o at 1 + kw-text-given end
                                end
                            end
                        else
                            at i + c.kind@ kc-id kw-tuple-fits? not if o 1 c at i + kw@ at i 1 + + kw@ kw-warn end
                        end
                        w i+!
                    end
                end
            end
        end
    end
end

# The cells from depth at on are one value of that tuple's.
[*, at:int | id:int] -> [* | bool]
word kw-tuple-of?
    let at u in
        u kd-cells for i in at i + kw@ 0xffffff band u i 16 shl bor != if 0 ret end end
        1
    end
end

# The cells from depth at on are a tuple's: its own, or each one that
# fits (not another named tuple's; a string literal is any's it fits).
[*, at:int | id:int] -> [* | bool]
word kw-tuple-fits?
    let at t in
        at kw@ kc-id
        let u in
            u kd-form 6 == if u t kd-under? if at u kw-tuple-of? if 1 ret end end end
            u 0 != u t != and and-if u kd-form 6 == u kd-cells t kd-cells == and at kw@ KC-LIT band 0 == and end if
                1 u kd-cells for i in at i + kw@ 0xffffff band u i 16 shl bor == and end
                if 0 ret end
            end
        end
        t kd-cells for i in
            at i + kw@
            let c in
                c 0xffffff band t i 16 shl bor == not if
                    c t kd-parts i 8 * + @ kc-fits? not if 0 ret end
                end
            end
        end
        1
    end
end

# A call of a word without a signature: the cells it may change.
[*, entry:Entry, d:int | nd:int] -> [*]
word kw-unknown
    let e d nd in
        e if e fx-rec else 0 end
        let r:FxRec in
            r and-if r.known@ r.needs@ 0 >= and end if d r.needs@ - else kw-nin @ neg end
            nd min d nd kw-forget
        end
    end
end

# ---- The code's notes

[*, note:KindNote, op:LogOp | d:int] -> [*]
word kw-note
    let t:KindNote o d in
        t.what@ 3 band 3 == if t.kind@ d fv-see ret end
        t.kind@
        let k in
            t.what@ 3 band 2 == if
                k kd-cells
                let w in
                    w for i in d w - i + dup kw@ kw-widen k w 1 > if i 16 shl bor end kw! end
                end
                ret
            end
            kw-fr @ 0 == if ret end
            k kd-cells for i in
                kw-fr @ 32 shl t.cell@ i + 48 shl bor KC-CELL bor kw-slot
                let s:FrameCell in
                    s.name_len@ 0 == if
                        k k kd-cells 1 > if kd-parts i 8 * + @ end
                        let p in
                            s.kind@ k k kd-cells 1 > if i 16 shl bor end s.kind!
                            t.name@ s.name! t.name_len@ s.name_len!
                            kx-on @ if dup p 3 kx-used end
                            dup -1 == if drop elif dup p kc-fits? if drop else 0 swap s swap kw-misfit end
                        end
                    end
                end
            end
        end
    end
end

# A frame entered (its cells' kinds stay from round to round, those the
# code gives none).
[* | cells:int] -> [*]
word kw-enter
    let n in
        kw-frn kw-frn @ 1 + !
        kw-frn @ kw-frame
        let f:KindFrame in
            f.at@ 0 == if
                kw-top @ f.at! n f.cells!
                kw-top kw-top @ n FrameCell.[] !
                n for i in f KindFrame.at@ i FrameCell.[] let s:FrameCell in -1 s.kind! 0 s.name! 0 s.name_len! end end
            end
            n for i in
                f KindFrame.at@ i FrameCell.[]
                let s:FrameCell in s.name_len@ if -1 s.kind! 0 s.name_len! end end
            end
            kw-fr @ f.outer!
            kw-fr kw-frn @ !
        end
    end
end

# The kind of the address of the frame's cell an op names (__local_D_K).
[*, addr:ptr | n:int] -> [* | c:int]
word kw-cell
    let a n in
        a 8 + u8@ is_digit? not if a 8 + u8@ 'i' == if K-INT else 0 end ret end
        a 8 + n 8 - kw-number
        let q m d in
            q 1 + m 1 - kw-number nip nip
            kw-fr @
            let k f in
                d for f if f kw-frame KindFrame.outer@ f! end end
                f 0 == if 0 ret end
                k f kw-frame KindFrame.cells@ >= if 0 ret end
                K-PTR KC-CELL bor f 32 shl bor k 48 shl bor
            end
        end
    end
end

# The addresses of the innermost frame's cells that are left on the stack,
# of depth d, where the frame ends (a `ret` and a `break` end it too).
[*, op:LogOp | d:int] -> [*]
word kw-outlives
    let o d in
        d kw-cells for i in
            d 1 - i - kw@
            let c in
                c KC-CELL band and-if c 32 shr 0xffff band kw-fr @ == end if
                    o 25 0 0 0 kw-warn
                    d 1 - i - K-PTR kw!
                end
            end
        end
    end
end

[* | pc:int] -> [* | target:any]
inline word kw-target 8 * kw-tgt @ + @ end

# A word of quot.sl's that gives a quotation cells to push first (`x q
# curry`, `q n _quot_room`, `x q i _quot_put`): what it leaves runs the same
# word.
[*, op:LogOp, sig:Sig, pc:int, d:int | nd:int] -> [*]
word kw-capture
    let o:LogOp s pc d nd in
        o.a@ u8@ 'c' == if d 1 - d 2 - 1
        elif o.n@ 9 == if d 2 - d 3 - 0
        else
            d 2 - dup
            pc if o LogOp.size - let p:LogOp in p.kind@ 1 == if p.a@ else 64 end end else 64 end
        end
        let from to more in
            from kw@
            let w in
                o s d nd kw-call
                w kc-captured more+!
                w KC-WORD band 0 != more 63 <= and if
                    to dup kw@ kc-id KC-WORD bor w kc-word entry-no 32 shl bor w 62 shr 62 shl bor more 56 shl bor kw!
                end
            end
        end
    end
end

# A word's op.
[*, op:LogOp, pc:int, d:int | nd:int] -> [* | live:bool]
word kw-named
    let o:LogOp pc d nd in
        o.a@ o.n@
        let a n in
            a u8@
            let c in
                c '`' == if d 0 kw! 1 ret end
                c '_' == if
                    n 8 > and-if a 8 "__local_" s= end if d a n kw-cell kw! 1 ret end
                    a n "__let_leave" s= if
                        kw-fr @ if o d kw-outlives kw-fr dup @ kw-frame KindFrame.outer@ ! end
                        1 ret
                    end
                    n 12 > and-if a 12 "__let_enter_" s= end if
                        a 12 + n 12 - kw-number nip nip kw-enter 1 ret
                    end
                end
            end
            kw-ents @ pc 8 * + @ dup if else drop a n fx-entry end
            let e:Entry in
                e 0 == if
                    kw-nin @ neg d nd kw-forget
                    a n fx-noret? not ret
                end
                kw-callee e !
                d 1 - kw@ let v in
                    v KC-ZERO band v 0xffffff band K-STR 1 16 shl bor == v KC-LIT band 0 != and or if o d v kw-plain end
                    d 2 - kw@ KC-ZERO band if o e kw-fills-none end
                end
                fv-n @ if o kw-e@ e fv-op dup if a n d nd o fv-called 1 ret end drop end
                e kf-of
                let sig in
                    sig 1 == if e d nd kw-unknown e d nd ko-called
                    elif sig 15 < if o sig d kw-known
                    elif sig @ 40 shr 15 == if
                        # (`&W quot`: W's; `&W &BODY _quot_static`)
                        n 4 == if 1 else 2 end
                        let k in
                            d k - kw@
                            let w in
                                o sig d nd kw-call
                                w KC-WORD band if
                                    d k - dup kw@ kc-id KC-WORD bor w 32 shr 32 shl bor
                                    k 2 == if 1 62 shl bor end kw!
                                end
                            end
                        end
                    elif sig @ 40 shr 17 == if o sig pc d nd kw-capture
                    elif sig @ 40 shr 16 == if
                        d 1 - kw@
                        o sig d kw-tail
                        let q in
                            q KC-WORD band 0 != q kc-captured 0 == and if q kc-word kf-of else 1 end
                            let qs in
                                qs 100 < if kw-nin @ neg d nd kw-forget else o qs d 1 - nd kw-call end
                            end
                        end
                    elif sig @ SIG-TAIL band if
                        o sig d kw-tail
                        e d nd kw-unknown
                    elif a n d kw-float-op not if
                        o sig d nd kw-call
                    end
                end
                e.flags@ 0x800000000 band 0 ==
            end
        end
    end
end

# A float word of an operator's on two of one kind made over float: that
# kind (a flag for a comparison).
[*, addr:ptr, n:int | d:int] -> [* | done:int]
word kw-float-op
    let a n d in
        n 3 > n 2 < or if 0 ret end
        a u8@ 'f' != if 0 ret end
        a 1 + u8@ "+-*/<>=!" rot byte-in? not if 0 ret end
        d 2 - kw@ kc-one d 1 - kw@ kc-one
        let x y in
            x kc-id kd-form 4 == if x kc-id else y kc-id end
            let k in
                k kd-form 4 != if 0 ret end
                x k kc-fits? y k kc-fits? and k kc-root K-FLOAT == and not if 0 ret end
                d 2 - a 1 + u8@ "+-*/" rot byte-in? if k else K-FLAG end kw!
                1
            end
        end
    end
end

# The types of the cells the word leaves, kept for the error of its effect
# (ef-left-types); not when none is known.
[*, ins:int | depth:int] -> [*]
word kw-left
    let nin d in
        kw-e@ lw-rec Def.effect@ 0 == nin d + dup 1 < swap 8 > or or ef-left-of @ kw-e@ == or if ret end
        0 ct-tb-n @
        let known s in
            "[*" tb-append
            nin d + for i in
                i 1 + nin d + == ef-tb-part
                i nin - kw@ kc-part-id let k in k if 1 known! k kd-name else "any" end tb-append end
            end
            ']' tb-byte
            known if s tb-take ef-left-text! kw-e@ ef-left-of! nin d + ef-left-n! else ct-tb-n s ! end
        end
    end
end

# A return at that depth: the outputs the definition's signature gives.
[*, op:LogOp | d:int] -> [*]
word kw-returns
    let o d in
        d ko-note
        d kw-texts-left
        kw-e@ kf-of
        let s:Sig in
            s 100 < if ret end
            s.ins@ SIG-TAIL band if ret end
            s.ins@ 0xffffffff band s.outs@
            let nin nout in
                nout nin - d != if nin d kw-left ret end
                kx-on @ if s d kx-returns end
                # (an output with an input's name is that input's kind)
                0
                let i in
                    while i nout < do
                        s nin i + kf-cell
                        let c:SigCell in
                            c.like@ 0 >= if s c.like@ kf-cell SigCell.kind@ else c.kind@ end kc-id
                            dup if dup kd-cells else 1 end
                            let k w in
                                k 0 == if
                                    c.like@ 0 >= and-if kw-e@ lw-rec Def.effect@ and-if c kf-letter end end if
                                        d nout - i + kw@
                                        let v in v kc-id if o 27 c v 0 kw-warn end end
                                    end
                                elif w 1 == if
                                    d nout - i + kw@ k kc-fits? not if o 11 c d nout - i + kw@ 0 kw-warn end
                                elif d nout - i + k kw-tuple-fits? not if
                                    o 11 c d nout - i + kw@ d nout - i 1 + + kw@ kw-warn
                                end
                                w i+!
                            end
                        end
                    end
                end
            end
        end
    end
end

# ---- Code given to a word: what it is to take and leave
# A word that takes a quotation or a word's address says in its effect how it
# calls it, `cmp:(int int -> int)`, and a struct's field that holds one in its
# type, `field cells (a int int -> a)`.  Nothing written: nothing is checked.  With `...` on both sides the code may use the
# cells below too: only how many cells it takes or leaves is compared.

global kq-all:CodeEffect
global cp-now:Checkpoint  # the checkpoint whose items are read (0: none)

# Past the blanks from i on.
[*, addr:ptr, n:int | i:int] -> [* | i:int]
word kq-gap
    let a n i in
        while i n < and-if a i + u8@ c-space? end do 1 i+! end
        i
    end
end

# Whether an item ends right after the `...` (`..., x`; a name there without
# the comma would be lost).
[*, addr:ptr | n:int] -> [* | bool]
word kq-dots-end?
    let a n in
        a n "..." index_of 3 +
        let i in
            while i n < and-if a i + u8@ ' ' == end do 1 i+! end
            i n < if a i + u8@ dup ',' == swap '|' == or else 1 end
        end
    end
end

# A side's text (between its brackets): the items after a `...` when it has one.
[*, addr:ptr | n:int] -> [*, addr:ptr, n:int, open:bool | ok:bool]
word kq-side
    let a n in
        n 0 > and-if a u8@ '*' == end not if a n 0 0 ret end
        a n cp-rest dup if
            let from in a from + n from - 1 a n kq-dots-end? end
        else drop a n 0 1 end
    end
end

# The effect at the start of the text into q: 1, 2 when it has more than one
# (`||`: no effect that can be checked), 0 when it is none.
[*, q:CodeEffect, addr:ptr | n:int] -> [* | known:int]
word kq-read
    let q:CodeEffect a n in
        # (on one line: up to its second closing bracket)
        ct-tb-n @ 0 0
        let s i ends in
            begin
                i n >= i 600 > or if ct-tb-n s ! 0 ret end
                a i + u8@ c-space? if
                    a n i kq-gap i! ' ' tb-byte
                else
                    a i + u8@ dup tb-byte 1 i+!
                    ']' == if 1 ends+! ends 2 == if break end end
                end
            again
            a n i kq-gap let k in k 1 + n < and-if a k + 2 "||" s= end end
            s tb-take str-text
            let alts t tn in
                t q.text! tn q.text_len! a q.at!
                t tn ']' index_of_byte
                let k in
                    t k 1 + + tn k - 1 - "->" index_of
                    let ar in
                        ar 0 < if 0 ret end
                        k 1 + ar + 2 +
                        let j in
                            while j tn < and-if t j + u8@ ' ' == end do 1 j+! end
                            t k 1 + + ar fx-trim nip 0 != if 0 ret end
                            j tn < and-if t j + u8@ '[' == end not if 0 ret end
                            t 1 + k 1 - fx-trim kq-side
                            t j 1 + + tn j - 2 - fx-trim kq-side
                            let ia ik io iok oa ok oo ook in
                                iok ook and io oo == and not if 0 ret end
                                io q.open!
                                alts if 2 ret end
                                ia ik fx-count oa ok fx-count
                                let nin nout in
                                    nin 0 < nout 0 < or if 0 ret end
                                    nin nout + sig-new
                                    let sig:Sig in
                                        nin sig.ins! nout sig.outs!
                                        sig 0 kf-cell ia ik q.owner@ 0 kf-side
                                        sig nin kf-cell oa ok q.owner@ 1 kf-side
                                        sig kf-carry
                                        sig q.sig!
                                    end
                                end
                                1
                            end
                        end
                    end
                end
            end
        end
    end
end

# The effect a field's type gives the code in it, as kq-read has it (0 0: none).
[* | f:FieldRec] -> [*, addr:ptr | n:int]
word kq-field-code
    let f:FieldRec in
        f.type_len@ 5 > and-if f.type@ u8@ '(' == f.type@ 4 "ptr(" s= or end not if 0 0 ret end
        ct-tb-n @
        let s in
            "[* | code:" tb-append f.type@ f.type_len@ tb-append "] -> [*]" tb-append
            s tb-take str-text ef-form nip
            0 == ef-codes@ 0 == or if 0 0 ret end
        end
        ef-codes@ let g:GivenCode in g.text@ g.text_len@ end
    end
end

# What the effect of e says of its input c, which is code (1: nothing).
[*, e:Entry | c:SigCell] -> [* | code:any]
word kq-make
    let e:Entry c:SigCell in
        # (a global's NAME@ leaves what its NAME! takes: that one's effect has the text)
        e.name@ e.name_len@ sw-global dup if
            global-store dup 0 == if drop 1 ret end let w in
                w kf-of global-cell let g:SigCell in
                    g 0 == if 1 ret end
                    g.code@ 0 == if w g kq-make g.code! end
                    g.code@ ret
                end
            end
        else
            drop
        end
        e fx-read
        0 0 0 0
        let a n f:FieldRec st in
            c.item@ e.name@ e.name_len@ sw-read if
                drop
                sw-f@ 0 == if 1 ret end
                sw-f@ f! sw-s @ st!
                f.file@ kd-file!
                f kq-field-code n! a!
                n 0 == if 1 ret end
            else
                e swap ef-code-of let g:GivenCode in
                    g 0 == if 1 ret end
                    g.text@ a! g.text_len@ n!
                end
            end
            CodeEffect.size halloc
            let q:CodeEffect in
                q CodeEffect.size 0 fill-bytes
                e q.owner! f q.field! st q.struct! c kf-name q.name_len! q.name!
                q a n kq-read 1 != if q hfree 1 ret end
                kq-all@ q.next! q kq-all!
                # (told as it is written)
                f if f.type@ q.text! f.type_len@ q.text_len!
                else e c.item@ ef-code-of let g:GivenCode in g.src@ q.text! g.src_len@ q.text_len! end end
                q
            end
        end
    end
end

# The code in the effect of the definition looked at read, for the types in it
# that there are none of.
[* | sig:Sig] -> [*]
word kq-own
    let s:Sig in
        s.ins@ SIG-QUOTE band if ret end
        s.ins@ 0xffffffff band for i in
            s i kf-cell
            let c:SigCell in
                c.code@ 0 == if c.kind@ kc-id kd-code? if kw-e@ c kq-make c.code! end end
            end
        end
    end
end

# A quotation or a word's address v given for the input: noted, to be
# compared once all is followed (kq-settle).
[*, op:LogOp, cell:SigCell | v:int] -> [*]
word kw-code
    let o:LogOp c:SigCell v in
        c.kind@ kc-id kd-code? not kw-callee@ 0 == or if ret end
        c.code@ 0 == if kw-callee@ c kq-make c.code! end
        c.code@ 1 == if ret end
        v kc-word
        let e:Entry in
            # (told where it is made)
            while o lg-buf > do
                o.kind@ 12 == if o.a@ o.n@ fx-entry e == if break end end
                o LogOp.size - o!
            end
            o lg-buf <= if ret end
            o 16 c v c.code@ kw-warn
        end
    end
end

# Some cell of the signature has a kind.
[* | sig:Sig] -> [* | bool]
word kq-kinds?
    let s:Sig in
        s.ins@ s.outs@ + for i in s i kf-cell SigCell.kind@ if 1 ret end end
        0
    end
end

# The word of a `q( )` has the signature the one who takes it says, the cells
# it captured on top of the inputs: its kinds are checked once more, with these
# (what was found without them goes; an output's cell keeps who asks for it).
[*, e:Entry, captured:int | q:CodeEffect] -> [*]
word kq-give
    let e n q:CodeEffect in
        kf-tab @ e entry-no 8 * +
        let at in
            at @ 1 > if ret end
            q.sig@ kq-kinds? not if ret end
            q.sig@
            let g:Sig in
                g.ins@ g.outs@
                let nin nout in
                    n nin + nout + sig-new
                    let s:Sig in
                        n nin + SIG-QUOTE bor s.ins! nout s.outs!
                        s 0 kf-cell g 0 kf-cell nin SigCell.size * memcpy 2drop
                        n for i in s nin i + kf-cell 0 "" kf-put end
                        s n nin + kf-cell g nin kf-cell nout SigCell.size * memcpy 2drop
                        nin nout + for i in
                            s i nin < if i else n i + end kf-cell
                            let c:SigCell in
                                i nin < if 0 else q as int end c.code!
                                # (an int that a library gives may be the program's own enum: it fits
                                # the kinds over int, as C's does)
                                i nin < c.kind@ kc-id K-INT == and if c.kind@ KC-CINT bor c.kind! end
                            end
                        end
                        at s !
                    end
                end
            end
        end
        kw-wn @ for i in kw-w@ i KindWarning.[] let w:KindWarning in w.entry@ e == if -1 w.what! end end end
        e fx-follow 2drop drop
    end
end

# Whether the op is that word.
[*, op:LogOp, addr:ptr | n:int] -> [* | bool]
word kw-named?
    let o:LogOp a n in o.kind@ 3 == and-if o.a@ o.n@ a n s= end end
end

# What an `if` asks of a value: way 1 whether it is 0 (`X 0 == if`,
# `X not if`), 2 whether it is below 0 (`X 0 < if`), negated when that is
# in the `else` (`X if`, `X 0 != if`, `X 0 >= if`), 0 for others; and how
# many ops back X's last one is.
[*, op:LogOp | pc:int] -> [*, way:int | back:int]
word kw-tested
    let o pc in
        pc 1 < if 0 0 ret end
        o 48 - "not" kw-named? if 1 2 ret end
        pc 2 > and-if o 96 - @ 1 == o 88 - @ 0 == and end if
            o 48 - "==" kw-named? if 1
            elif o 48 - "!=" kw-named? if -1
            elif o 48 - "<" kw-named? o 48 - "<=" kw-named? or if 2
            elif o 48 - ">=" kw-named? o 48 - ">" kw-named? or if -2
            else 0 end
            # (else the 0 is another's: `0 dup if`)
            dup if 3 ret end drop
        end
        -1 1
    end
end

# Where the kind of the value an `if` tested is kept, when the value is
# still on the stack, under the flag: a `dup`'s or `over`'s.  0 for others.
[*, op:LogOp, pc:int, d:int | back:int] -> [* | addr:ptr]
word kw-tested-at
    let o pc d back in
        back 0 == pc back < or if 0 ret end
        o back LogOp.size * - o!
        o "dup" kw-named? if d 2 - kw-at ret end
        o "over" kw-named? if d 3 - kw-at ret end
        0
    end
end

# The local is not 0 in the ops from..end, where it is a literal 0 or was
# found to be 0 around them.
[*, slot:FrameCell, from:int | end:int] -> [*]
word kw-not-zero-in
    let slot:FrameCell from end_ in
        end_ from <= kw-limn @ 14 > or if ret end
        slot.kind@ dup -1 != swap KC-ZERO band 0 != and
        kw-limn @ for i in kw-lims i Narrowed.[] Narrowed.slot@ slot == if drop 1 end end
        not if ret end
        kw-lims kw-limn @ Narrowed.[]
        let e:Narrowed in slot e.slot! from e.from! end_ e.end! 0 e.way! end
        kw-limn dup @ 1 + !
    end
end

# A local whose value an `if` tested is none of its kind in the branch
# (kw-lims): its frame's cell keeps the kind, one for the whole block.
[*, op:LogOp, pc:int, back:int | way:int] -> [*]
word kw-tested-local
    let o:LogOp pc back way in
        way 0 == pc back <= or kw-limn @ 15 > or if ret end
        o back LogOp.size * - o!
        o "@" kw-named? not if ret end
        -48 o+!
        o.kind@ 3 == and-if o.n@ 8 > and-if o.a@ 8 "__local_" s= end end not if ret end
        o.a@ o.n@ kw-cell
        dup KC-CELL band 0 == if drop ret end
        kw-slot
        pc kw-target
        let slot to in
            to 0 == if ret end
            pc 1 + to 1 -
            let from end_ in
                # (where it is not 0: the `if`'s own part, or the `else`)
                way -1 == if slot from end_ kw-not-zero-in
                elif way 1 == if
                    kw-ops@ to 2 - LogOp.[] LogOp.kind@ 5 == if slot to 1 - to 2 - kw-target 1 - kw-not-zero-in end
                end
                way 0 < if
                    # (the `else`: after the jump over it)
                    kw-ops@ to 2 - LogOp.[] LogOp.kind@ 5 != if ret end
                    end_ from!
                    to 2 - kw-target 1 - end_!
                    way neg way!
                end
                end_ from <= if ret end
                kw-lims kw-limn @ Narrowed.[]
                let e:Narrowed in
                    slot e.slot! from e.from! end_ e.end! way e.way!
                end
                kw-limn dup @ 1 + !
            end
        end
    end
end

# The kind of a value a test found not to be 0: a literal 0 is not there at all.
[* | c:int] -> [* | c:int]
word kc-not-zero dup -1 != over KC-ZERO band 0 != and if drop 0 end end

# The kind of the local's value here: its cell's, or what a test left of it.
[* | slot:FrameCell] -> [* | c:int]
word kw-local-kind
    let slot:FrameCell in
        slot.kind@ dup -1 == if drop 0 end
        # (the innermost test's)
        kw-limn @ for i in
            kw-lims kw-limn @ 1 - i - Narrowed.[]
            let e:Narrowed in
                e.slot@ slot == e.from@ kw-pc @ <= and e.end@ kw-pc @ > and if
                    e.way@ if e.way@ kw-none else kc-not-zero end ret
                end
            end
        end
    end
end

# A store into the local: it may be of its kind again.
[* | slot:FrameCell] -> [*]
word kw-lims-drop
    let slot in
        kw-limn @ for i in
            kw-lims i Narrowed.[] dup Narrowed.slot@ slot == if 0 Narrowed.slot! else drop end
        end
    end
end

# The kind of a cell of kind c where it is 0 (way 1) or below 0 (2): of an
# address, no address there; of a kind over int (a descriptor), an errno.
[*, c:int | way:int] -> [* | c:int]
word kw-none
    let c way in
        c -1 == if c ret end
        c kc-id dup kd-form
        let k f in
            f 2 == f 5 == or if
                way 1 == if K-INT KC-LIT bor KC-ZERO bor else K-INT KC-NONE bor k 32 shl bor end ret
            end
            f 4 == way 2 == and if k kc-root K-INT == if KC-NONE k 32 shl bor ret end end
        end
        c
    end
end

# One op, the depth before and after it: whether the code goes on after it.
[*, op:LogOp, pc:int, d:int | nd:int] -> [* | live:bool]
word kw-op
    let o:LogOp pc d nd in
        kw-pc pc !
        while kw-limn @ and-if kw-lims kw-limn @ 1 - Narrowed.[] 16 + @ pc <= end do kw-limn kw-limn @ 1 - ! end
        o.kind@
        match
            [3] => o pc d nd kw-named
            [1] => d o.a@ kc-literal kw! 1
            [16] => d o.a@ if o.n@ if 0 else K-FLOAT KC-LIT bor end else kd-literal end kw! 1
            [2] => d K-STR KC-LIT bor kw! d 1 + K-STR KC-LIT bor 1 16 shl bor kw! 1
            [12] =>
                o.a@ o.n@ fx-entry
                # (no such word: an error of its own)
                let e in d e if K-PTR KC-WORD bor e entry-no 32 shl bor else 0 end kw! end
                1
            [4] =>
                o d 1 - kw@ kw-truth
                pc and-if o 48 - @ 1 == end
                if
                    o 40 - @ or-if pc pc kw-target kw-jump 0 end
                else
                    o pc kw-tested
                    let way back in
                        o pc back way kw-tested-local
                        o pc d back kw-tested-at
                        dup if dup @ else 0 end
                        let at was in
                            at way 0 < and if at was way neg kw-none ! end
                            at way 1 == and if at was kc-not-zero ! end
                            pc kw-target dup if pc swap 1 - kw-jump else drop end
                            at way 0 < and if at was way -1 == if kc-not-zero end ! end
                            at way 0 > and if at was way kw-none ! end
                        end
                    end
                    1
                end
            [5] => pc kw-target dup if pc swap 1 - kw-jump else drop end 0
            [7] =>
                d 1 - kw@ kc-part-id K-FLOAT == if o 8 0 0 0 kw-warn end
                kx-on @ if d 1 - kw@ K-INT 3 kx-used end
                pc kw-target dup if pc swap kw-jump else drop end
                1
            [8] => pc kw-target dup if pc swap kw-jump else drop end 1
            [9] => o.a@ 1 != if o d kw-returns end 0
            [17] =>
                d 1 - kw@ nd 1 - kw!
                err-exits o.a@ ErrorExit.[] ErrorExit.zeros@ for i in 0 nd 2 - i - kw! end
                1
            [14] => nd 1 - kd-literal kw! 1
            [10] =>
                o fx-match-empty? or-if
                    kw-ops@ kw-n @ pc 1 +
                    let ops n p in
                        begin
                            pc p kw-jump
                            ops n p fx-clause-next
                            let next last in next p! last if break end end
                        again
                        o.n@ 1 == if pc p kw-jump end
                    end
                    0
                end
            [_] => 1
        end
    end
end

# Before the definitions are gone through.
[*] -> [*]
word kw-begin
    kd-init
    # (the signatures found the last time, of the words there were)
    kf-tab @ if
        kf-tabn @ for i in kf-tab @ i 8 * + @ sig-free end
        kf-tab @ hfree
    end
    kq-all@ let q:CodeEffect in
        while q do q.next@ q.sig@ hfree q hfree q! end
    end
    kq-all 0 !
    # (room for 1024 words more or less: in the REPL each line makes a word, and
    # a table 8 bytes longer than the last fits nowhere that one was)
    kf-tab nwords @ 1023 + -1024 band 8 * dup halloc dup rot 0 fill-bytes ! kf-tabn nwords @ !
    kw-wn 0 !
end

global kw-stop              # only the ops before this one are gone through (0: all)
global kw-ents              # the entries fx-follow-ops found for its ops (0: not looked for, or none)

# The kinds checked in a definition fx-follow-ops followed: its ops, their
# count, the depth at each, whether it is reached, where the branches go,
# the loops' heads, the depth at its end and the lowest it reaches.
[*, entry:Entry, ops:LogOp, n:int, sdep:any, seen:any, tgt:any, heads:any, end:int | low:int] -> [*]
word kd-walk
    neg kw-nin swap ! kw-end swap ! kw-lh swap ! kw-tgt swap ! kw-seen swap ! kw-sdep swap ! kw-n swap ! kw-ops swap ! kw-e swap !
    mz-on @ and-if fv-seeing @ kw-stop @ or not end if kw-nin @ mz-walk may-on @ if kw-nin @ may-walk end mz-only @ kd-off @ cp-n @ 0 == and or if ret end end
    # (the words a struct makes: right as they are)
    kw-e@ sw-own? if ret end
    lint-on @ 1024 band and-if fv-seeing @ kw-stop @ or not end if su-walk end
    kw-e@ kf-of dup 100 >= if dup kq-own @ 0xffffffff band else drop 0 end kw-nin @ max kw-nin swap !
    kw-wn0 kw-wn @ !
    kw-n @
    let n in
        # (with the kinds kept at each branch: two records an op at most, of
        # 66 cells)
        n 1100 * 65536 + fx-room
        let p in
            kw-st p !
            kw-fwd p 512 + !
            kw-heads kw-fwd @ n 1 + 8 * + !
            kw-frs kw-heads @ n 1 + 8 * + !
            # (frame 0 is none)
            0 n for i in kw-ops@ i LogOp.[] let o:LogOp in o.kind@ 3 == if o.n@ 12 > if o.a@ 12 "__let_enter_" s= if 1 + end end end end end
            let frames in
                kw-top kw-frs@ frames 1 + KindFrame.[] !
                p kw-top @ p - 0 fill-bytes
            end
        end
    end
    cp-any 0 !
    cp-n @ if cp-begin end
    kw-round 0 !
    begin
        kw-round kw-round @ 1 + !
        kw-again 0 ! kw-wn kw-wn0 @ ! kw-textn 0 !
        kw-ops-round
        kw-again @ 0 == if break end
        # (not settled: nothing is told)
        kw-round @ 8 == if kw-wn kw-wn0 @ ! break end
    again
end

# The same in one with an op (at pc) whose effect nobody knows, for what comes before it: what
# that op takes at the top is seen too, where its word says it. A loop around it is none of that.
# The op it stopped before.
[*, entry:Entry, ops:LogOp, n:int, sdep:ptr, seen:ptr, tgt:ptr, heads:ptr, end:int, low:int | pc:int] -> [* | stopped:int]
word kd-walk-start
    let e ops n sdep seen tgt heads nd low pc in
        pc 1 + let stop in
            # (a branch from there on goes back no further than to where this stops)
            begin
                stop
                n for i in
                    i stop >= if tgt i 8 * + @ let t in t and-if t 1 - stop < end and-if t 1 - i <= end if t 1 - stop! end end end
                end
                stop == if break end
            again
            stop 0 > if
                sdep stop 8 * + let after in
                    after @
                    stop pc 1 + == if after sdep pc 8 * + @ ! end
                    kw-stop stop !
                    e ops n sdep seen tgt heads nd low kd-walk
                    kw-stop 0 !
                    after swap !
                end
            end
            stop
        end
    end
end

# A definition whose paths could not be followed (it runs an address or a
# quotation of an effect not known): what is seen without them, a word's
# top argument that is to be code and that the op just before it makes.  (The ops before
# `from` have been gone through.)
[*, entry:Entry, ops:LogOp, n:int | from:int] -> [*]
word kw-beside
    kw-e@
    let e ops n from was in
        kw-e e !
        e if e kf-of dup 100 >= if kq-own else drop end end
        0
        let c in
            n from - for k in
                from k + let i in
                    ops i LogOp.[]
                    let o:LogOp in
                        0
                        o.kind@
                        match
                            [1] => drop o.a@ kc-literal
                            [2] => drop K-STR KC-LIT bor 1 16 shl bor
                            [3] =>
                                drop
                                # (`q( )`: `&W W_qb _quot_static`)
                                i 2 >= and-if o.a@ o.n@ "_quot_static" s= end if
                                    o 2 LogOp.size * -
                                    let w:LogOp in
                                        w.kind@ 12 == if w.a@ w.n@ fx-entry else 0 end
                                        dup if entry-no 32 shl 1 62 shl bor KC-WORD bor o 0 kw-beside-word bor end
                                    end
                                else o c kw-beside-word end
                            [12] => drop o.a@ o.n@ fx-entry dup if entry-no 32 shl K-PTR bor KC-WORD bor end
                            [_] =>
                        end
                        c!
                    end
                end
            end
        end
        kw-e was !
    end
end

# A word's op, c what the op before it leaves on top (0: not known): what
# it leaves there.
[*, op:LogOp | c:int] -> [* | c:int]
word kw-beside-word
    let o:LogOp c in
        o.a@ o.n@ fx-entry dup if kf-of end
        let s:Sig in
            s 100 < if 0 ret end
            o.a@ o.n@ fx-entry kw-callee!
            s.ins@ 0xffffffff band
            let nin in
                c nin and if
                    s nin 1 - kf-cell
                    let p:SigCell in
                        p.kind@ kc-id kd-code? if
                            c p kw-arg-fits? not if o 1 p c 0 kw-warn elif c KC-WORD band if o p c kw-code end
                        end
                    end
                end
                s.outs@ if
                    s nin s.outs@ + 1 - kf-cell let p:SigCell in p.like@ 0 >= if 0 else p.kind@ end end
                else 0 end
            end
        end
    end
end

# The definition's ops gone through once.
[*] -> [*]
word kw-ops-round
    kw-frn 0 ! kw-fr 0 ! kw-limn 0 !
    kw-st @ 512 0 fill-bytes
    kw-e@ kf-of
    let s in
        s 100 >= if s @ 0xffffffff band let n in n for i in i n - s i kf-cell SigCell.kind@ kw! end end end
    end
    kx-on @ if kx-start end
    ko-start
    kw-ops@ lg-buf - kw-note-from
    1
    let nt live in
        kw-stop @ dup not if drop kw-n @ 1 + end for pc in
            kw-ops@ pc LogOp.[]
            let o:LogOp in
                cp-from 0 !
                while nt kd-ntn @ < and-if kd-nt@ nt KindNote.[] KindNote.pos@ o lg-buf - <= end do
                    kd-nt@ nt KindNote.[]
                    # (one at its end is before the next one's first op too)
                    let t:KindNote in
                        live t.what@ 4 / as Entry kw-e@ == and if
                            # (an `as` changes the cells the checkpoints after it see)
                            cp-any @ t.what@ 3 band 2 == and t.name@ and if pc pc kw-depth-at t.name@ cp-check end
                            t o pc kw-depth-at kw-note
                        end
                    end
                    1 nt+!
                end
                cp-any @ live and if pc pc kw-depth-at 0 cp-check end
                pc kw-n @ == or-if pc kw-seen @ + u8@ end if
                    pc kw-depth-at
                    let d in
                        kw-fwd @ pc 8 * + @
                        let r in
                            r and-if r @ kw-round @ == end if
                                live if r d kw-meet drop end
                                r d kw-load
                                1 live!
                            elif live not if
                                # (reached only from further on)
                                kw-st @ 512 0 fill-bytes kw-fr 0 !
                                pc kw-n @ < live!
                            end
                        end
                        pc kw-n @ == if
                            live if 0 d kw-returns end
                        else
                            pc kw-lh @ + u8@ if pc kw-head end
                            o pc d pc 1 + kw-depth-at kw-op live!
                        end
                    end
                else
                    0 live!
                    # (a frame no path enters has its number too)
                    o.kind@ 3 == if o.n@ 12 > if o.a@ 12 "__let_enter_" s= if kw-frn kw-frn @ 1 + ! end end end
                end
            end
        end
    end
end

# The first note at or after that place in the log.
[* | place:int] -> [* | i:int]
word kw-note-from
    0 kd-ntn @
    let at lo hi in
        while lo hi < do
            lo hi + 2 /
            let mid in kd-nt@ mid KindNote.[] KindNote.pos@ at < if mid 1 + lo! else mid hi! end end
        end
        lo
    end
end

# ---- Code given to a word, compared

# Each quotation and address noted (kw-code) against what the word that takes
# it says: what is wrong stays to be told, the rest goes (-1).
[*] -> [*]
word kq-settle
    0
    let i in
        while i kw-wn @ < do
            kw-w@ i KindWarning.[] KindWarning.what@ 16 == if
                kw-w@ i KindWarning.[] let w:KindWarning in w.y@ w.z@ end
                kq-compare
                let what cell kind in
                    # (the list may have moved: a definition was followed)
                    kw-w@ i KindWarning.[]
                    let w:KindWarning in
                        what w.what! cell w.x! kind w.u!
                        what -1 == w.y@ kc-quote? and if w.y@ kc-word w.y@ kc-captured w.z@ as CodeEffect kq-give end
                    end
                end
            end
            1 i+!
        end
    end
end

# What running the quotation or word does, its captured cells pushed.
[* | v:int] -> [*, takes:int, net:int | known:bool]
word kq-does
    let v in
        v kc-word let e:Entry in e.name@ e.name_len@ end fx-effect-of
        drop
        let k net needs in
            k 1 != if 0 0 0 ret end
            # (what its effect says it takes, else the cells it reads and drops)
            v kc-quote? if 0 else v kc-word kf-of end
            let s:Sig in
                s 100 >= and-if s.ins@ SIG-TAIL band 0 == s.ins@ 0xffffffff band net + s.outs@ == and end if
                    s.ins@ 0xffffffff band
                else needs v kc-word fx-rec FxRec.drops@ max end
            end
            v kc-captured - 0 max net v kc-captured + 1
        end
    end
end

# -1: it fits, or is not known; 16: its cells do not; 17 and 19: a kind does
# not, of an input and of an output (the cell of the word's own effect, and
# what comes or is asked there).
[*, v:int | q:CodeEffect] -> [*, what:int, cell:SigCell | kind:any]
word kq-compare
    let v q:CodeEffect in
        v kq-does
        q.sig@
        let takes net known g:Sig in
            known not if -1 0 0 ret end
            # (`(... -> ...)`: any code)
            q.open@ g.ins@ 0 == and g.outs@ 0 == and if -1 0 0 ret end
            net g.outs@ g.ins@ - != if 16 0 0 ret end
            q.open@ not takes g.ins@ > and if 16 0 0 ret end
            v kc-quote? if -1 0 0 ret end
            v kc-word kf-of
            let s:Sig in
                s 100 < if -1 0 0 ret end
                s.ins@ SIG-TAIL band if -1 0 0 ret end
                s.ins@ 0xffffffff band v kc-captured - 0 max
                let nin in
                    nin g.ins@ min for i in
                        s nin 1 - i - kf-cell g g.ins@ 1 - i - kf-cell
                        let mine:SigCell its:SigCell in
                            its.kind@ kc-one dup kc-id K-INT == if KC-CINT bor end mine.kind@ kc-one kc-id kc-fits? not if
                                17 mine its.kind@ kc-one ret
                            end
                        end
                    end
                    s.outs@ g.outs@ min for i in
                        s s.ins@ 0xffffffff band s.outs@ + 1 - i - kf-cell g g.ins@ g.outs@ + 1 - i - kf-cell
                        let mine:SigCell its:SigCell in
                            s mine kq-kind g its kq-kind
                            let have want in
                                have kc-id want kc-id kc-fits? not if 19 mine want ret end
                            end
                        end
                    end
                end
            end
            -1 0 0
        end
    end
end

# The kind of a signature's cell taken alone, an output's by its name's input.
[*, sig:Sig | cell:SigCell] -> [* | c:any]
word kq-kind
    let s c:SigCell in
        c.like@ 0 >= if s c.like@ kf-cell SigCell.kind@ else c.kind@ end kc-one
    end
end

# "the quotation", or the word given.
[* | w:KindWarning] -> [*]
word kq-tb-who
    KindWarning.y@
    let v in
        v kc-quote? if "the quotation" tb-append else '\'' tb-byte v kc-tb-word tb-append '\'' tb-byte end
    end
end

# "'sort_by' calls its `cmp` as [*, a:any | b:any] -> [* | order:any] (arr.sl:955)".
[* | q:CodeEffect] -> [*]
word kq-tb-asked
    let q:CodeEffect in
        q.owner@
        let e:Entry in
            q.field@ if
                "the field `" tb-append q.name@ q.name_len@ tb-append "` of " tb-append
                q.struct@ sr-kind kd-shown tb-append " is called as " tb-append
            else
                '\'' tb-byte e.name@ e.name_len@ fx-source-name tb-append
                "' calls its `" tb-append q.name@ q.name_len@ tb-append "` as " tb-append
            end
            q.text@ q.text_len@ tb-append
            q.at@ addr-place
            let f at in
                f if " (" tb-append f file-abs-path str-text file-base tb-append ':' tb-byte f at file-line-of tb-dec ')' tb-byte end
            end
        end
    end
end

[* | n:int] -> [*]
word kq-tb-count dup tb-dec 1 == if " cell" else " cells" end tb-append end

# "'f' takes 1 cell and leaves 2, but ...".  A quotation has no effect to
# compare with: what it leaves counts the given cells it does not touch.
[* | w:KindWarning] -> [*]
word kq-tb-cells
    let w:KindWarning in
        w kq-tb-who
        w.y@ kq-does drop
        w.z@ as CodeEffect CodeEffect.sig@ Sig.ins@
        let takes net given in
            w.y@ kc-quote? if given takes max net neg max else takes net neg max end takes!
            " takes " tb-append takes kq-tb-count
            " and leaves " tb-append takes net + tb-dec
            # (one that nobody asks for: where it is from)
            w.y@ kc-quote? takes net + 1 == and w.z@ as CodeEffect CodeEffect.sig@ Sig.outs@ 0 == and if
                w.y@ kc-word fx-rec let r:FxRec in
                    r.note@ 0 == r.line@ 0 > and if " (from line " tb-append r.line@ tb-dec ')' tb-byte end
                end
            end
        end
        ", but " tb-append w.z@ as CodeEffect kq-tb-asked
    end
end

[* | w:KindWarning] -> [*]
word kq-tb-kind
    let w:KindWarning in
        w.x@
        let c:SigCell in
            w kq-tb-who
            w.what@ 17 == if
                " takes " tb-append c kw-tb-item ", but gets " tb-append w.u@ kw-tb-kind
            else
                " leaves " tb-append c kw-tb-item
                # (an output that is an input by its name: its kind is written there)
                c.kind@ kc-id 0 == if " (" tb-append w.y@ kc-word kf-of c kq-kind kw-tb-kind ')' tb-byte end
                ", but " tb-append w.u@ kw-tb-kind " is asked" tb-append
            end
            ": " tb-append w.z@ as CodeEffect kq-tb-asked
        end
    end
end

# ---- The warnings told

# "an int", "a Point": the cell's kind appended to ct-tb.
[* | c:any] -> [*]
word kw-tb-kind kc-part-id kw-tb-id end

[* | c:int] -> [* | bool]
word vowel?
    32 bor
    let c in c 'a' == c 'e' == or c 'i' == or c 'o' == or c 'u' == or end
end

# (u, a letter and a vowel sounds as in "a User", "a Unit")
[* | id:int] -> [*]
word kw-tb-id
    kd-name
    let a n in
        a u8@ vowel?
        a u8@ 32 bor 'u' == n 2 > and if a 1 + u8@ vowel? a 2 + u8@ vowel? not or and end
        if "an " else "a " end tb-append a n tb-append
    end
end

# The item of the signature's cell, as the effect writes it.
[* | cell:SigCell] -> [*]
word kw-tb-item
    let c:SigCell in
        c.item@ c.item_len@
        let a n in
            # (an item without a name: its type; `_1` is what l2s_effect.sl calls one)
            n 1 > and-if a u8@ '_' == a 1 + u8@ '0' - 10 u< and end if
                a n ':' index_of_byte dup 0 < if
                    drop c.kind@ kc-id dup if kd-shown tb-append ret end drop 0
                end
                dup a+! n swap - n!
            end
            n if a u8@ ':' == if 1 a+! -1 n+! end end
            # (`ptr(int -> int)`)
            n 5 >= if a n + 5 - 5 "ptr()" s= if -2 n+! end end
            a n tb-append
            c.kind@ kc-id 0 != c.like@ -2 != and if c kf-name nip c.item_len@ == if ':' tb-byte c.kind@ kc-id kd-shown tb-append end end
        end
    end
end

# The op's word, in quotes.
[* | op:LogOp] -> [*]
word kw-tb-op '\'' tb-byte dup LogOp.a@ swap LogOp.n@ fx-source-name tb-append '\'' tb-byte end

# "(int ptr)", or "a Span" for the two cells of one.
[*, a:int | b:int] -> [*]
word kw-tb-pair
    let a b in
        a kc-id b kc-id == and-if a kc-id kd-form 6 == end and-if
            a 0xffffff band a kc-id == b 0xffffff band a kc-id 0x10000 bor == and
        end if
            "a " tb-append a kc-id kd-shown tb-append
        else
            '(' tb-byte a kc-part-id kd-shown tb-append ' ' tb-byte b kc-part-id kd-shown tb-append ')' tb-byte
        end
    end
end

# The name of the word whose address the cell is.
[* | c:int] -> [*, addr:ptr | n:int]
word kc-tb-word kc-word dup Entry.name@ swap Entry.name_len@ fx-source-name end

# The cell's kind where the kind id is asked: a word's address is said to
# be one where it does not fit for that.
[*, id:int | c:int] -> [*]
word kw-tb-value
    let k c in
        k kd-form 5 == c kc-word? and if
            "the address of the word '" tb-append c kc-tb-word tb-append '\'' tb-byte
        elif k kd-form 5 == c KC-CELL band 0 != and if
            # (see kw-holds?: another address fits)
            "the address of a local that holds one (write its name without the '&')" tb-append
        elif c k kc-text-as? if "a text's address (a text is two cells: `rot` moves what is below it up)" tb-append
        else c kw-tb-kind end
    end
end

# What to write where one of the two kinds is a quotation's, or an error came.
[*, asked:int | got:int] -> [*]
word kw-tb-hint
    let k g in
        k kd-name kd-quot? if
            "; a quotation is `q( CODE )` or `&WORD quot`" tb-append
        elif g kd-name kd-quot? k K-CODE == and if
            "; it wants a word's address (`&WORD`), and qcall runs a quotation" tb-append
        elif g err-kind? if
            "; a word that can fail leaves an error on top: `?ret` or `?fail` after it hands that on, `ignore` leaves it out" tb-append
        end
    end
end

# What came where the signature's cell is asked: one kind, or a pair for a
# tuple of two; with how to say it is one.
[*, cell:SigCell, a:int | b:int] -> [*]
word kw-tb-got
    let c:SigCell a b in
        c.kind@ kc-id
        let k in
            k kd-form 6 == if
                ' ' tb-byte k kd-tb-parts ", but gets " tb-append a b kw-tb-pair
            else
                ", but gets " tb-append k a kw-tb-value
                k err-kind? if "; `checked` takes a value that is negative for an error apart, and `as " tb-append k kd-shown tb-append "` says that it is an error" tb-append
                elif k kd-form 4 == if "; write `as " tb-append k kd-shown tb-append "` if it is one" tb-append end
                a kc-word? k kd-name kd-quot? and if
                    a kc-tb-word
                    let w wn in "; write `q( " tb-append w wn tb-append " )` or `&" tb-append w wn tb-append " quot`" tb-append end
                else k a kc-part-id kw-tb-hint end
            end
        end
    end
end

# `"a" "b" + puts`: what is left of two texts when a + joined the address and the length of the
# second, a length where an address belongs. `l 0 []`: a new list where an element was meant.
[*, op:LogOp | got:int] -> [*]
word kw-tb-joined
    let o:LogOp c in
        o lg-buf > and-if o.kind@ 3 == end if
            o LogOp.size - LogOp.kind@ let before in
                o.a@ o.n@ "strlen" s= before 2 == and if "; a text has its length on the stack already: `\"hello\" nip` is 5" tb-append end
                o.a@ o.n@ "str_cat" s= before 1 == and and-if c 0xffffff band K-STR 1 16 shl bor == end if "; a number becomes a text by `int>str` (str.sl)" tb-append end
            end
        end
        # (`"n=%d" 5 printf`)
        o.a@ o.n@ hab-formats? and-if o lg-buf > end and-if o LogOp.size - LogOp.kind@ 2 != end if
            "; the text with the % stands last, after its values: `5 \"n=%d\" " tb-append o.a@ o.n@ tb-append '`' tb-byte
        end
        c 0xffffff band K-STR 1 16 shl bor == and-if o lg-buf > end and-if o LogOp.size - as LogOp let p:LogOp in p.kind@ 3 == and-if p.a@ p.n@ "+" s= end end end if
            "; `+` adds numbers, two texts are joined by `str_cat` (str.sl)" tb-append
        end
        o lg-buf - LogOp.size 2 * >= and-if o LogOp.size - LogOp.kind@ 14 == end and-if o LogOp.size 2 * - LogOp.kind@ 13 == end if
            "; `[ ]` is a new list with nothing in it: `l 0 arr_get` reads an element" tb-append
        end
        o lg-buf > and-if o LogOp.size - as LogOp let p:LogOp in p.kind@ 3 == and-if p.a@ p.n@ gv-global? end end end if
            o LogOp.size - as LogOp let p:LogOp in "; `" tb-append p.a@ p.n@ fx-source-name tb-append "@` is what the global holds" tb-append end
        end
    end
end

# The word of a line that ends before `end`, when op (or the two that read a
# local) is what it was read as and it only puts one cell on the stack: a
# number, a local, a global. Then the op before it (0: it is not).
[*, line:ptr, end:int | op:LogOp] -> [*, start:int, len:int | op:LogOp]
word kw-word-before
    let line end_ o:LogOp in
        while end_ 0 > and-if line end_ + 1 - u8@ c-space? end do -1 end_+! end
        end_
        let from in
            while from 0 > and-if line from + 1 - u8@ c-space? not end do -1 from+! end
            o lg-buf <= from end_ == or if 0 0 0 ret end
            o.kind@ 3 == and-if o.a@ o.n@ "@" s= end if o LogOp.size - o! end
            o.col@ from 1 + != if 0 0 0 ret end
            o.kind@ 3 == if
                o.n@ 8 > and-if o.a@ 8 "__local_" s= end
                line from + end_ from - gv-global? or
            else o.kind@ 1 == end not if 0 0 0 ret end
            from end_ from - o LogOp.size -
        end
    end
end

# The value and the address given to a store the wrong way round, where they
# are single words on the store's line.
[* | op:LogOp] -> [*, line:ptr, value:int, vlen:int, addr:int, alen:int | ok:bool]
word kw-swapped
    let o:LogOp in
        o.file@ file-abs-path str-text o.line@ source-line not if 2drop 0 0 0 0 0 0 ret end
        let line n in
            o.col@ 1 - n >= if 0 0 0 0 0 0 ret end
            line o.col@ 1 - o LogOp.size - kw-word-before
            let v vn p:LogOp in
                p 0 == if 0 0 0 0 0 0 ret end
                line v p kw-word-before
                let a an q in line v vn a an q 0 != end
            end
        end
    end
end

# ": write `gh 0 !` or `0 gh!`", when both are single words on the store's line.
[* | op:LogOp] -> [*]
word kw-tb-swapped
    let o:LogOp in
        o kw-swapped let line v vn a an ok in
            ok not if ret end
            ": write `" tb-append line v + vn tb-append ' ' tb-byte line a + an tb-append ' ' tb-byte o.a@ o.n@ tb-append '`' tb-byte
            o.n@ 1 == and-if line v + vn gv-global? end if
                " or `" tb-append line a + an tb-append ' ' tb-byte line v + vn tb-append "!`" tb-append
            end
        end
    end
end

# What is to be written instead, where that is known.
[* | w:KindWarning] -> [*]
word kw-fix
    let w:KindWarning in
        w.op@ let o:LogOp in
            w.what@
            match
                [21] =>
                    o kw-swapped let line v vn a an ok in
                        ok not if ret end
                        ct-tb-n @ let s in
                            line v + vn tb-append ' ' tb-byte line a + an tb-append ' ' tb-byte o.a@ o.n@ tb-append
                            o.line@ line a cp-count 1 + line a + o.col@ 1 - o.n@ + a - cp-count s tb-take str-text fix+
                        end
                    end
                [23] =>
                    o.a@ o.n@
                    match
                        ["puti" | "putu" | "putc"] => "puts"
                        ["putiln" | "putuln"] => "putsln"
                        [_] => ret
                    end
                    let a n in o.line@ o.col@ o.n@ a n fix+ fix-guess! end
                [24] => o.line@ o.col@ o.n@ o.a@ u8@ '!' == if "streq not" else "streq" end fix+
                [_] =>
            end
        end
    end
end

# The name before a `!` that stands alone, in the source: one that is no word, so a local (0 0: none).
[* | op:LogOp] -> [*, a:ptr | n:int]
word kw-before-op
    let o:LogOp in
        o kw-name-before-op let a n in
            n 0 == or-if a n find-name end if 0 0 ret end
            a n
        end
    end
end

# The name before it, a word's or not (0 0: none stands there).
[* | op:LogOp] -> [*, a:ptr | n:int]
word kw-name-before-op
    let o:LogOp in
        o.n@ 1 == and-if o.a@ u8@ '!' == end and-if o.a@ addr-file end not if 0 0 ret end
        o.a@ 0 let e n in
            while e 1 - u8@ ' ' == do -1 e+! end
            while e n - 1 - u8@ 33 >= do 1 n+! end
            n 0 == or-if e n - u8@ 32 bor 'a' - 26 u< not end if 0 0 ret end
            e n - n
        end
    end
end

# The constant before it (0 0: none).
[* | op:LogOp] -> [*, a:ptr | n:int]
word kw-const-before-op
    kw-name-before-op let a n in
        n 0 == if 0 0 ret end
        a n find-name dup if lw-rec end let d:Def in
            d and-if d.intext@ end and-if d.at@ 6 "const " s= end not if 0 0 ret end
        end
        a n
    end
end

[* | warning:KindWarning] -> [*]
word kw-tb-message
    let w:KindWarning in
        w.op@ w.x@ w.y@ w.z@
        let o:LogOp x y z in
            w.what@
            match
                [0] => w.entry@ lw-rec Def.effect@ if x y ef-tb-unknown ret end
                    "the effect of '" tb-append w.entry@ Entry.name@ w.entry@ Entry.name_len@ fx-source-name tb-append
                    "' names the type '" tb-append x y tb-append "', which is not defined" tb-append
                    x y kd-tb-near
                [1] => o kw-tb-op " takes " tb-append x kw-tb-item x y z kw-tb-got o y kw-tb-joined
                [2] =>
                    '\'' tb-byte x y tb-append "' is " tb-append z 0xffff band kw-tb-id
                    "; " tb-append z 32 shr if "a word's address" tb-append
                    elif z 16 shr z 0xffff band kc-text-as? if "a text's address" tb-append
                    else z 16 shr kw-tb-id end " is stored in it" tb-append
                    z 0xffff band z 16 shr 0xffff band kw-tb-hint
                [3] => o kw-tb-op " has two addresses" tb-append
                [4] => o kw-tb-op " has a float and an int: convert the int with int>float" tb-append
                [5] =>
                    o kw-tb-op " works on integers, and one side is a float" tb-append
                [6] =>
                    o.a@ o.n@ ft-name
                    let fa fn in
                        o kw-tb-op
                        fa fn find-name if
                            " on two floats was compiled as the integer '" tb-append o.a@ o.n@ tb-append
                            "': the operator is read before both sides are known to be floats; use " tb-append
                            fa fn tb-append ", or give them the kind float before it" tb-append
                        else
                            " on two floats needs " tb-append fa fn tb-append ": import float.sl" tb-append
                        end
                    end
                [7] => o kw-tb-op " has " tb-append x kw-tb-kind " and " tb-append y kw-tb-kind
                [8] => "a float is tested: compare it with f== or the like" tb-append
                [9] =>
                    o kw-tb-op " takes an address, but gets " tb-append x kw-tb-kind
                    o kw-before-op let la ln in
                        ln if "; the local is set by `" tb-append la ln tb-append "!`" tb-append
                        else
                            o kw-const-before-op let ca cn in
                                cn if ": '" tb-append ca cn tb-append "' is a constant; a value that changes is a `global` (lang/gvars.sl)" tb-append
                                elif x kc-part-id K-INT == if " (`as ptr` when it is one)" tb-append end
                            end
                        end
                    end
                [10] => o kw-tb-op " takes a number, but gets " tb-append x kw-tb-kind
                [16] => w kq-tb-cells
                [17 | 19] => w kq-tb-kind
                [20] =>
                    o kw-tb-op " at address 0, where nothing is: the program stops there (`0 as ptr` is not checked)" tb-append
                [21] =>
                    "address and value look swapped: " tb-append o kw-tb-op " takes [addr value], but gets " tb-append
                    x kw-tb-kind " and " tb-append y kw-tb-kind
                    o kw-tb-swapped
                [40] =>
                    o kw-tb-op ": the " tb-append z tb-dec z match [1] => "st" [2] => "nd" [3] => "rd" [_] => "th" end tb-append
                    " value of the format, for %" tb-append y tb-byte ", is " tb-append
                    y 's' == if "a text" elif y is? ['f' | 'e' | 'g' | 'F' | 'E' | 'G'] if "a float" elif y 'c' == if "a character" else "a number" end tb-append
                    ", but gets " tb-append x kw-tb-kind
                [45] =>
                    o kw-tb-op " takes " tb-append x tb-dec " values at least, but " tb-append y if y tb-dec end y match [0] => "none is" [1] => " is" [_] => " are" end tb-append
                    " there" tb-append
                [44] =>
                    '`' tb-byte x y tb-append "` in the text of " tb-append o kw-tb-op
                    z if " is a placeholder and takes a value" else " is no placeholder it knows, and is printed as it stands" end tb-append
                    ": a percent sign is written `%%`" tb-append
                [41] =>
                    x as Entry let e:Entry in e.name@ e.name_len@ fx-source-name end let a n in
                        "`&" tb-append a n tb-append "` is the address of the code of the word '" tb-append a n tb-append
                        "': `" tb-append a n tb-append "` alone is the address of the global's value" tb-append
                    end
                [22] => o kw-tb-op " divides by 0: the program stops there (`0 as int` is not checked)" tb-append
                [42] =>
                    o kw-tb-op " is given the length 0 and does nothing: it takes [addr len value], not C's order (`0 as int` is not checked)" tb-append
                [23] =>
                    o kw-tb-op " takes a number, and this is a text: its length is taken, its address stays on the stack" tb-append
                    o.a@ o.n@
                    match
                        ["puti" | "putu" | "putc"] => ": use `puts`" tb-append
                        ["putiln" | "putuln"] => ": use `putsln`" tb-append
                        [_] =>
                    end
                [24] =>
                    o kw-tb-op " has the address and the length of one text: to compare texts use `" tb-append
                    o.a@ u8@ '!' == if "streq not" else "streq" end tb-append '`' tb-byte
                [43] => o kw-tb-op " has the address and the length of one text: two texts are joined by `\"a\" \"b\" str_cat` (str.sl)" tb-append
                [27] =>
                    '\'' tb-byte w.entry@ Entry.name@ w.entry@ Entry.name_len@ fx-source-name tb-append
                    "' leaves " tb-append y kw-tb-kind " for its output '" tb-append x as SigCell kf-letter tb-byte
                    "', the type of an input, whatever that is" tb-append
                [28] =>
                    o kw-tb-op " puts " tb-append x kw-tb-kind " where " tb-append y kd-shown tb-append " belongs" tb-append
                    z if " (it is given " tb-append z kw-tb-id ')' tb-byte end
                    y kd-form 4 == if "; write `as " tb-append y kd-shown tb-append "` if it is one" tb-append end
                [29] =>
                    o kw-tb-op " takes " tb-append x kw-tb-item ", elements of one cell, and a '" tb-append y kd-shown tb-append
                    "' is " tb-append y kd-cells tb-dec " cells" tb-append
                    y K-STR == if ": a list of texts has the `strlist_` words" tb-append end
                [26] =>
                    o kw-tb-op " takes values of one type for each '" tb-append x as SigCell kf-letter tb-byte
                    "', but gets " tb-append y kw-tb-kind " and " tb-append z kw-tb-kind
                [12] => w cp-tb-message
                [13] => w cp-tb-message
                [14] => w cp-tb-message
                [15] => w cp-tb-message
                [25] =>
                    "the address of a local is left on the stack where its block ends: the local's cell is used for something else after that" tb-append
                [_] =>
                    w.entry@ kf-of dup 100 >= if @ SIG-QUOTE band else drop 0 end if "the quotation"
                    else '\'' tb-byte w.entry@ Entry.name@ w.entry@ Entry.name_len@ fx-source-name tb-append "'" end tb-append
                    " leaves " tb-append
                    x @ kc-id kd-form 6 == if y z kw-tb-pair else x @ kc-id y kw-tb-value end
                    " for its output " tb-append x kw-tb-item
                    # (a `q( )`'s: who says so)
                    x as SigCell SigCell.code@ dup 1 > if ": " tb-append as CodeEffect kq-tb-asked else drop end
            end
        end
    end
end

# How long the op's word is where it is written (compile-time code may have
# given it another name).
[* | op:LogOp] -> [* | n:int]
word kw-op-length
    let o:LogOp in
        xi-used @ not if o.n@ ret end
        o.file@ file-abs-path str-text o.line@ source-line not if 2drop o.n@ ret end
        o.n@ let a n k in
            o.col@ 1 - dup a+! n swap - n!
            n k < not if a k o.a@ k s= if k ret end end
            0 k!
            while k n < and-if a k + u8@ c-space? not end do 1 k+! end
            k 0 == if o.n@ else k end
        end
    end
end

# Where the warning is: its op, a name in the text, or the definition.
[* | warning:KindWarning] -> [*, file:File, line:int, column:int | length:any]
word kw-place
    let w:KindWarning in
        w.op@
        let o:LogOp in
            o if
                # (a quotation's op is its `q`, a word's address its `&`)
                o.file@ o.line@ o.col@
                o.kind@ 3 == w.what@ 25 != and if o kw-op-length elif o.kind@ 12 == if w.y@ kc-quote? if 2 else o.n@ 1 + end else 1 end
                ret
            end
            w kw-checkpoint? if w.what@ 13 == if w cp-item-place else w cp-msg-place end ret end
            w kw-effect? if
                w.entry@ w.what@ if w.x@ let c:SigCell in c.item@ c.item_len@ end else w.x@ w.y@ end ef-type-place ret
            end
            w.what@ is? [0 | 2] if
                w.x@ w.y@
            else
                w.entry@ lw-rec
                let r:Def in r.file@ r.line@ r lw-col 4 ret end
            end
            let a n in
                a addr-place
                let f at in
                    f if f f at file-line-of at col-of n ret end
                end
                # (a text of compile-time code, in no file: the definition)
                w.entry@ lw-rec
                let r:Def in r.file@ r.line@ r lw-col 4 end
            end
        end
    end
end

# Two floats and an integer operator: an error, as it adds their bits.
[*, warning:KindWarning, addr:ptr | n:int] -> [*]
word kw-float-error
    let w:KindWarning a n in
        w kw-place
        let f l c len in
            "error"
            w.op@ dup LogOp.a@ swap LogOp.n@ ft-name find-name if "kind-float-late" else "kind-float-word" end
            a n f file-abs-path str-text l c len dg-render
        end
        dg-errs dg-errs @ 1 + !
    end
end

# About a checkpoint, not a kind.
[* | warning:KindWarning] -> [* | bool]
word kw-checkpoint? 16 + @ dup 12 >= swap 15 <= and end

# About the effect written above the word.
[* | warning:KindWarning] -> [* | bool]
word kw-effect?
    let w:KindWarning in w.what@ match [0 | 11 | 27] => 1 [_] => 0 end and-if w.entry@ lw-rec Def.effect@ 0 != end end
end

# The effect written above a word is wrong, or what a call gives a word: an
# error.
[* | warning:KindWarning] -> [* | bool]
word kw-wrong?
    let w:KindWarning in
        # (in the standard library a warning, as ef-tell's)
        w.entry@ lw-rec Def.file@ own-file? if
            w kw-effect? if 1 elif w kw-call? if opt-repl @ 0 == else 0 end
        else 0 end
    end
end

# An argument that its word cannot take: a cell of another type, an address that
# is none, code with another effect; the same stored in a local with a type. (What an operator makes of its two values,
# and what may be meant so, stays a warning.)
[* | warning:KindWarning] -> [* | bool]
word kw-call?
    # (one stored by the `let` itself has no op)
    let w:KindWarning in w.op@ 0 != w.what@ 2 == or w.what@ is? [1 | 2 | 9 | 10 | 16 | 17 | 19 | 21 | 26 | 28 | 29 | 45] and end
end

global kw-told          # the first definition warnings are told of (the prompt: the input's)

# The warnings, in the order of the definitions.
[*] -> [*]
word kw-report
    cp-unseen
    kq-settle
    kw-wn @ 0 == ef-errors@ 0 == and if ret end
    opt-werror @
    let was in
        mu-err @ if opt-werror 1 ! end
        # (each definition's are together: the entries in ascending order)
        kw-told @ dup if dict swap Entry.[] end 1 -
        let last in
            begin
                last ef-errors-after
                let next in
                    kw-wn @ for i in
                        kw-w@ i KindWarning.[] KindWarning.entry@
                        let e in e last > next 0 == e next < or and if e next! end end
                    end
                    next 0 == if break end
                    next ef-tell-of
                    kw-wn @ for i in
                        kw-w@ i KindWarning.[]
                        let w:KindWarning in
                            w.entry@ next == w.what@ 0 >= and w kw-checkpoint? kd-off @ 0 == or and if
                                ct-tb-n @
                                let s in
                                    w kw-tb-message
                                    was mu-err @ or w kw-wrong? or opt-werror swap !
                                    w.what@ 6 == if
                                        w s tb-take str-text kw-float-error
                                    else
                                        w kw-fix
                                        w.entry@ xi-def-notes
                                        w.what@ 0 == if w.x@ w.y@ std-type-hint end
                                        w kw-checkpoint? if "stack-checkpoint" else w.what@ match [16] => "stack-effect" [20] => "address-zero" [22] => "divide-by-zero" [25] => "local-address" [41] => "global-code" [_] => w kw-effect? if "effect-wrong" else "kinds" end end end s tb-take str-text w kw-place lint-report
                                    end
                                end
                            end
                        end
                    end
                    next last!
                end
            again
        end
        0 ef-errors!
        opt-werror was !
    end
end

# ---- Checkpoints

[* | rec:Checkpoint] -> [*, file:File, line:int | column:int]
word cp-place dup Checkpoint.file@ swap Checkpoint.at@ over over file-line-of swap col-of end

# The op each checkpoint of the definition walked stands before: the first
# one whose place in its file is after it, or its end.
[*] -> [*]
word cp-begin
    cp-any 0 !
    cp-n @ for i in
        i cp-at
        let r:Checkpoint in
            r.own@ kw-e@ == if
                cp-any 1 !
                r cp-place
                let f l c in
                    0
                    let pc in
                        while pc kw-n @ < do
                            kw-ops@ pc LogOp.[]
                            let o:LogOp in
                                o.file@ f == if
                                    o.line@ l > o.line@ l == o.col@ c > and or if break end
                                end
                            end
                            1 pc+!
                        end
                        # (past where the walk stops: not seen)
                        kw-stop @ and-if pc kw-stop @ >= end if 0 else pc 1 + end r.op!
                    end
                end
            end
        end
    end
end

# The cells below its start that are the walked definition's own: its effect
# effect's inputs, or those it reads.
[*] -> [* | n:int]
word cp-inputs
    kw-e@ fx-read
    fx-ok @ and-if fx-in @ 0 >= end if fx-in @ else kw-nin @ end
end

# What is between its brackets (n -1: no '[' after "#:", a plain comment;
# -2: no ']').
[* | rec:Checkpoint] -> [*, addr:ptr | n:int]
word cp-text
    @ 2 +
    let a in
        while a u8@ dup ' ' == swap '\t' == or do 1 a+! end
        a u8@ '[' != if 0 -1 ret end
        1 a+!
        a
        let p in
            begin
                p u8@
                match
                    [']'] => a p a - ret
                    [0] => 0 -2 ret
                    ['\n'] => 0 -2 ret
                    [_] => 1 p+!
                end
            again
        end
    end
end

global cp-from          # those of the op before this place are checked

# Whether it stands before a place of its own file.
[*, rec:Checkpoint | place:ptr] -> [* | bool]
word cp-before?
    let r:Checkpoint place in
        r.file@
        let f:File in r.at@ place < place f.start@ >= place f.end@ < and and end
    end
end

# A checkpoint's items with names for the types that stand alone (n -1: it is
# not written so, or one is no type).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word cp-form
    # (with its brackets)
    2 + swap 1 - swap ef-list-form
end

# The checkpoints before that op not checked yet, the depth being d there:
# those before the place `to`, or all of them (0).
[*, pc:int, d:int | to:ptr] -> [*]
word cp-check
    let pc d to in
        cp-n @ for i in
            i cp-at
            let r:Checkpoint in
                r.own@ kw-e@ == r.op@ pc 1 + == and
                and-if r cp-from @ cp-before? not to 0 == r to cp-before? or and end if
                    1 r.seen!
                    r cp-text
                    let a n in
                        n 0 >= if
                            a n cp-form dup -1 == if 2drop r 14 1 0 cp-warn else r -rot d cp-compare end
                        elif n -2 == if r 14 0 0 cp-warn end
                    end
                end
            end
        end
        to if cp-from to ! end
    end
end

[*, rec:Checkpoint, what:int, int | y:StrRec] -> [*]
word cp-warn let r what x y in 0 what r x y kw-warn end end

# The stack at depth d against the items (after a `...`, only the cells on
# top of it), whose kinds the cells not known take.
[*, rec:Checkpoint, addr:ptr, n:int | d:int] -> [*]
word cp-compare
    let r a n d in
        a n cp-rest cp-inputs d + 0 max
        let from have in
            from a+! n from - n!
            a n fx-count
            let want in
                from if have want < else have want != end if
                    r 12 have want 16 shl bor d have cp-stack cp-warn ret
                end
                r cp-now!
                kw-top @ a n kw-e@ 0 kf-side
                0 cp-now!
                # (from the top one down; nth: the item, of the cells of a str the same)
                0 0
                let nth last in
                    want for j in
                        want 1 - j -
                        let i in
                            kw-top @ i SigCell.[]
                            let c:SigCell in
                                c.item@ last == not if 1 nth+! c.item@ last! end
                                r c d want - i + j 1 + nth cp-cell
                            end
                        end
                    end
                end
            end
        end
    end
end

# One cell a checkpoint asks for and the cell at that depth; which cell and which
# item of the checkpoint it is, counted from the top.
[*, rec:Checkpoint, cell:SigCell, at:int, cell_no:int | item_no:int] -> [*]
word cp-cell
    let r c:SigCell at nth item in
        c.kind@ at kw@ kc-one
        let k got in
            k kc-id 0 == if ret end
            got kc-id 0 == if at k kw! ret end
            k 0xffffff band at kw@ 0xffffff band == if ret end
            got k kc-part-id kc-fits? if ret end
            0 13 c kf-name k kc-part-id got kc-part-id 16 shl bor nth 32 shl bor item 48 shl bor kw-warn
            kw-w@ kw-wn @ 1 - KindWarning.[] r KindWarning.u!
        end
    end
end

# The definition's own cells at that depth as `[*, ptr, ? | int]`.
[*, d:int | have:int] -> [* | string:StrRec]
word cp-stack
    ct-tb-n @
    let d have s in
        "[*" tb-append
        have 12 > if ", ..." tb-append end
        have 12 - 0 max
        let i in
            while i have < do
                i 1 + have == if " | " else ", " end tb-append
                d have - i + kw@ kc-part-id
                let k in k if k kd-shown tb-append else '?' tb-byte end end
                1 i+!
            end
        end
        ']' tb-byte
        s tb-take
    end
end

# A warning for each checkpoint of a definition the walk did not come by:
# the stack's depth is not known there.
[*] -> [*]
word cp-unseen
    cp-n @ for i in
        i cp-at
        let r:Checkpoint in
            r.op@ 0 == r.own@ 0 != and if
                r.own@ dup Entry.name@ over Entry.name_len@ find-name ==
                r cp-text nip -1 != and if kw-e r.own@ ! r 15 0 0 cp-warn end
            end
        end
    end
end

[* | warning:KindWarning] -> [*]
word cp-tb-message
    let w:KindWarning in
        w.x@ w.y@ w.z@
        let x y z in
            w.what@
            match
                [12] =>
                    "the stack has " tb-append y 0xffff band cp-tb-cells
                    " here, not " tb-append y 16 shr tb-dec ": " tb-append z str-text tb-append
                [13] =>
                    y if '\'' tb-byte x y tb-append '\'' tb-byte
                    elif z 32 shr 0xffff band 1 == if "the top cell" tb-append
                    else "cell " tb-append z 32 shr 0xffff band tb-dec " from the top" tb-append end
                    " is " tb-append z 16 shr 0xffff band kw-tb-id
                    " here, not " tb-append z 0xffff band kw-tb-id
                [14] =>
                    z if "the checkpoint names the type '" tb-append z str-text tb-append "', which is not defined" tb-append
                    else y if "a checkpoint has types: `#: [*, int | name:ptr]`" else "the checkpoint has no closing ']' on its line" end tb-append end
                [_] => "the checkpoint cannot be checked: the stack's depth is not known here" tb-append
            end
        end
    end
end

[* | n:int] -> [*]
word cp-tb-cells dup tb-dec 1 == if " cell" else " cells" end tb-append end

# Where the item is that the cell under it does not fit: the so many-th from the end
# of the checkpoint.
[* | warning:KindWarning] -> [*, file:File, line:int, column:int | length:any]
word cp-item-place
    let w:KindWarning in
        w.u@ cp-text w.z@ 48 shr
        let a n left in
            n 0
            let i depth in
                while i 0 > do
                    # (back over the blanks, then over an item)
                    while i 0 > and-if a i + 1 - u8@ dup c-space? swap ',' == or a i + 1 - u8@ '|' == or end do -1 i+! end
                    i
                    let stop in
                        while i 0 > and-if depth 0 > or-if a i + 1 - u8@ dup c-space? swap dup ',' == swap '|' == or or not end end do
                            -1 i+!
                            a i + u8@ ')' == if 1 depth+! end
                            a i + u8@ '(' == if -1 depth+! end
                        end
                        -1 left+!
                        left 0 <= if
                            w.u@ Checkpoint.file@ let f in f f a i + file-line-of a i + col-of stop i - end ret
                        end
                    end
                end
            end
            w cp-msg-place
        end
    end
end

[* | warning:KindWarning] -> [*, file:File, line:int, column:int | length:any]
word cp-msg-place
    24 + @
    let r in
        r cp-place r cp-text
        let a n in n 0 >= if a n + 1 + r @ - else 2 end end
    end
end

# --emit-kinds: each kind on a line, NAME FORM BASE CELLS PARTS (parts
# separated by commas, - when it is no tuple), on stdout.
[*] -> [*]
word kd-emit
    kd-init
    kd-n @ for i in
        i kd-form 9 == i K-CODE == or i kd-ent Kind.args@ 0 != or if continue end
        ct-tb-n @
        let s in
            i kd-name tb-append ' ' tb-byte
            i kd-form-name tb-append ' ' tb-byte
            i kd-base kd-name tb-append ' ' tb-byte
            i kd-cells tb-dec ' ' tb-byte
            i kd-form 6 == if
                i kd-cells for j in
                    j if ',' tb-byte end
                    i kd-parts j 8 * + @ kd-name tb-append
                end
            else '-' tb-byte end
            '\n' tb-byte
            1 ct-tb s + ct-tb-n @ s - write-all
            ct-tb-n s !
        end
    end
end
