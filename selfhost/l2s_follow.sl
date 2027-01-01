# Of l2s.sl, the compiler: the types of the cells on the stack while a definition is read:
# which of a word's ways a float takes, and what compile-time code asks of the cells there.

# ---- Floats at the token
#
# `+` and the like of two floats is the float word (f+): chosen where the
# operator is read, from the ops logged of its definition so far.  They are
# gone through only when there is an operator in a definition with a float in
# it: a literal, a kind given by `let` or `as`, a word that leaves one, or an
# input.  What is read again without a log (an inline word where it is
# called, a word for compile-time use) takes the choice made at the token.

struct Expansion
    field start ptr
    field end ptr
    field tok ptr           # the token expanded
end

struct FloatFrame
    field outer int         # the one around it (its number, 0: none)
    field cells int
    field at ptr            # what each cell is, as ft-st's
end

struct FloatWay
    field op LogOp*
    field frame int
    field cells int 32      # those on top, the top one first
end

struct FloatSig
    field key int           # what tells its definition
    field sig Sig*          # 0: not made, 1: none
end

global ft-ev            # the definition read: 0 not looked at, 1 has no float, 2 has one
global ft-pos           # where in the log the ops not gone through start
global ft-nt            # and the first of kd-nt's notes not seen
global ft-made          # the state below is this definition's
global ft-live          # the code goes on here
global ft-left          # the names left by the ops just before (a `ret` leaves them: they are
                        # there again for the code after it)
global ft-st            # what each cell is: 0 not known, a kind, else a frame's cell's
global ft-sp            # address (FT-CELL, the frame from bit 16, the cell); 1024 of them, and
                        # how many
global ft-frs           # the frames entered (FloatFrame; from 1 on)
global ft-frn
global ft-frc
global ft-fr            # the innermost one
global ft-pnd           # the ways to a label not placed (FloatWay)
global ft-pndn
global ft-pndc
global ft-tab           # by entry (FloatSig)
global ft-tabc
global ft-set           # the tokens a float word was chosen at (keys, hashed)
global ft-setn
global ft-setc
global ft-exp           # the macros' expansions (Expansion)
global ft-expn
global ft-expc
global ft-two           # the word called last leaves that many cells only when its top one is not
                        # 0 (`[*, value | more] || [* | more]`), and nothing came after it

[*] -> [* | int]
inline word FT-CELL 0x4000000000000000 end

# Room for one more in the table of items of that size (its three globals'
# addresses).
[*, table:ptr, count:ptr, cap:ptr, size:int | first:int] -> [*]
word ft-grow
    let t n c size first in
        n @ c @ < if ret end
        c @ 2 * first max
        let cap in
            cap size * halloc
            let m in
                n @ if m t @ n @ size * memmove t @ hfree end
                t m !
            end
            c cap !
        end
    end
end

# A definition's ops start here.
[*] -> [*]
word ft-begin ft-ev 0 ! ft-made 0 ! ft-pos lg-n @ ! ft-nt kd-ntn @ ! end

# A kind of floats (float, or one made over it).
[* | kind:int] -> [* | bool]
word ft-float? dup 0 <= if drop 0 ret end kc-root K-FLOAT == end

# The word's inputs and outputs with their kinds, as far as they are known
# where it is called (1: not known).
[* | entry:Entry] -> [* | sig:any]
word ft-sig
    let e:Entry in
        e entry-no
        let i in
            i ft-tabc @ >= if
                i 1024 + ft-tabc @ 2 * max
                let cap in
                    cap FloatSig.size * halloc
                    let m in
                        m cap FloatSig.size * 0 fill-bytes
                        ft-tabc @ if m ft-tab @ ft-tabc @ FloatSig.size * memmove ft-tab @ hfree end
                        ft-tab m !
                    end
                    ft-tabc cap !
                end
            end
            ft-tab @ i FloatSig.[]
            let r:FloatSig in
                # (an eval's entries and names give their places to the next)
                r.key@ e.name@ e.body@ 31 * + == if r.sig@ dup if ret end drop end
                e.name@ e.body@ 31 * + r.key! r.sig@ sig-free 0 r.sig!
                kf-quiet 1 !
                e effect-of if 1 elif e kf-build dup 0 == if drop e kf-field end
                kf-quiet 0 !
                dup r.sig!
            end
        end
    end
end

# Whether the word leaves a float, found at its first call (flags
# 0x800000000000: looked at, 0x400000000000: it does).
[* | entry:Entry] -> [*]
word ft-look
    let e:Entry in
        e.flags@ 0x800000000000 bor e.flags!
        e.kind@ dup 1 == over 4 >= or swap 7 != and if ret end
        # (most words' effects name no kind)
        e.kind@ 7 == if fx-ok 0 ! else e fx-read end
        fx-ok @ fx-outa @ 0 != and if fx-outa @ fx-outn @ ':' index_of_byte 0 < if ret end end
        e ft-sig
        let s:Sig in
            s 1 == if ret end
            s.outs@ for i in
                s s.ins@ 0xffffffff band i + kf-cell SigCell.kind@ kc-id ft-float? if e.flags@ 0x400000000000 bor e.flags! ret end
            end
        end
    end
end

# A word called in the definition read.
[* | entry:Entry] -> [*]
word ft-called
    dup Entry.flags@ dup 0x800000000000 band 0 == if drop dup ft-look dup Entry.flags@ end
    0x400000000000 band if ft-ev 2 ! end
    drop
end

# An operator in a definition with no float so far: whether an input is one.
[*] -> [*]
word ft-own
    ft-ev 1 !
    kd-own @ dup 0 == if drop ret end
    # (most words' effects name no kind)
    dup fx-read
    fx-ok @ fx-ina @ 0 != and if fx-ina @ fx-inn @ ':' index_of_byte 0 < if drop ret end end
    ft-sig
    let s in
        s 1 == if ret end
        s @ for i in s i kf-cell SigCell.kind@ kc-id ft-float? if ft-ev 2 ! ret end end
    end
end

# ---- The cells

[* | c:int] -> [*]
word ft-push
    ft-sp @ 1024 >= if
        # (the lower half goes)
        ft-st @ dup 4096 + 4096 memmove ft-sp 512 !
    end
    ft-st @ ft-sp @ 8 * + swap !
    ft-sp ft-sp @ 1 + !
end

[*] -> [* | c:any]
word ft-pop
    ft-sp @ 0 == if 0 ret end
    ft-sp ft-sp @ 1 - !
    ft-st @ ft-sp @ 8 * + @
end

# The cell i below the top one.
[* | i:int] -> [* | c:any]
word ft-top ft-sp @ 1 - swap - dup 0 < if drop 0 else 8 * ft-st @ + @ end end

# The state at the definition's start: its inputs.  The frames of the
# definition before are given back.
[*] -> [*]
word ft-start
    ft-frn @ for i in i 1 + ft-frame FloatFrame.at@ hfree end
    ft-two 0 ! ft-made 1 ! ft-live 1 ! ft-frn 0 ! ft-fr 0 ! ft-pndn 0 ! ft-sp 0 !
    ft-st @ 0 == if ft-st 8192 halloc ! end
    kd-own @ dup if ft-sig else drop 1 end
    let s in
        s 1 == if ret end
        s @ for i in s i kf-cell SigCell.kind@ kc-part-id ft-push end
    end
end

[*] -> [* | int]
inline word FT-GIVEN 0x100000 end

[* | number:int] -> [* | frame:FloatFrame]
inline word ft-frame FloatFrame.size * ft-frs @ + end

[* | cells:int] -> [*]
word ft-enter
    ft-frs ft-frn ft-frc FloatFrame.size 16 ft-grow
    # (0 is none: one more place)
    ft-frn @ 1 + ft-frc @ >= if ft-frn ft-frn @ 1 + ! ft-frs ft-frn ft-frc FloatFrame.size 16 ft-grow ft-frn ft-frn @ 1 - ! end
    ft-frn ft-frn @ 1 + !
    ft-frn @ ft-frame
    let n f:FloatFrame in
        ft-fr @ f.outer! n f.cells! n 1 max 8 * halloc f.at!
        n for i in f.at@ i 8 * + -1 ! end
        ft-fr ft-frn @ !
    end
end

# Where it is kept what a frame's cell holds: -1 nothing yet, a kind (0: not
# known), and FT-GIVEN with it when its name was given it.
[* | c:int] -> [* | addr:ptr]
word ft-slot dup 16 shr 0xffffffff band ft-frame FloatFrame.at@ swap 0xffff band 8 * + end

# The address of the frame's cell an op names (__local_D_K).
[*, addr:ptr | n:int] -> [* | c:int]
word ft-cell
    let a n in
        a 8 + u8@ is_digit? not if 0 ret end
        a 8 + n 8 - kw-number
        let q m d in
            q 1 + m 1 - kw-number nip nip
            ft-fr @
            let k f in
                d for f if f ft-frame FloatFrame.outer@ f! end end
                f 0 == if 0 ret end
                k f ft-frame FloatFrame.cells@ >= if 0 ret end
                FT-CELL f 16 shl bor k bor
            end
        end
    end
end

# ---- The ways

# A way from the op to a label further on.
[* | op:LogOp] -> [*]
word ft-way
    ft-pnd ft-pndn ft-pndc FloatWay.size 32 ft-grow
    ft-pnd @ ft-pndn @ FloatWay.[]
    let o r:FloatWay in
        o r.op! ft-fr @ r.frame!
        32 for i in i i ft-top r.cells![] end
    end
    ft-pndn ft-pndn @ 1 + !
end

# The label op placed: what is the same on all ways to it (those of a kind,
# 0: a jump's or a branch's).
[*, op:LogOp | kind:int] -> [*]
word ft-meet
    let o kind in
        0
        let i in
            while i ft-pndn @ < do
                ft-pnd @ i FloatWay.[]
                let r:FloatWay in
                    r.op@
                    let w in
                        w o ft-same-label?
                        kind if w @ kind == else w @ dup 4 == swap 5 == or end and
                    end
                    if
                        r ft-join
                        ft-pndn ft-pndn @ 1 - !
                        i ft-pndn @ < if r ft-pnd @ ft-pndn @ FloatWay.[] FloatWay.size memmove end
                    else
                        1 i+!
                    end
                end
            end
        end
    end
end

# Two ops of one label: its number, or its name.
[*, op:LogOp | op:LogOp] -> [* | bool]
word ft-same-label?
    let o:LogOp w:LogOp in
        o.n@ w.n@ != if 0 ret end
        o.a@ w.a@ == if 1 ret end
        o.n@ and-if o.a@ w.a@ o.n@ memeq end
    end
end

[* | way:FloatWay] -> [*]
word ft-join
    let r:FloatWay in
        ft-live @ not if
            ft-live 1 ! ft-sp 0 ! ft-fr r.frame@ !
            32 for i in 31 i - r.cells@[] ft-push end
            ret
        end
        # (the cells further down are known no more)
        ft-sp @ 32 - 0 max for i in ft-st @ i 8 * + 0 ! end
        ft-sp @ 32 min for i in
            ft-st @ ft-sp @ 1 - i - 8 * +
            let c in c @ i r.cells@[] != if c c @ i r.cells@[] ft-both ! end end
        end
    end
end

# The way joined without its cells on top.
[*, way:FloatWay | cells:int] -> [*]
word ft-join-under
    let r:FloatWay cells in
        32 cells - for i in i i cells + r.cells@[] r.cells![] end
        cells for i in 31 i - 0 r.cells![] end
        r ft-join
    end
end

# ---- The ops

# Nothing is known of the stack.
[*] -> [*]
word ft-forget ft-sp 0 ! end

# A let name's kind or an `as`.
[* | note:KindNote] -> [*]
word ft-note
    let t:KindNote in
        t.what@ 3 band 3 == if ret end
        t.kind@
        let k in
            t.what@ 3 band 2 == if
                k kd-cells
                let w in
                    w for ft-pop drop end
                    w for i in w 1 == if k else k kd-parts i 8 * + @ end ft-push end
                end
                ret
            end
            ft-fr @ 0 == if ret end
            k kd-cells for i in
                t.cell@ i +
                let c in
                    c ft-fr @ ft-frame FloatFrame.cells@ < if
                        ft-fr @ ft-frame FloatFrame.at@ c 8 * +
                        k kd-cells 1 == if k else k kd-parts i 8 * + @ end FT-GIVEN bor !
                    end
                end
            end
        end
    end
end

sized_global ft-field 224     # (5 sig-size: an element of two cells set)

# The struct's word sw-read read is called in the definition read.
[*] -> [*]
word ft-struct
    lg-mute @ ft-ev @ 2 == or if ret end
    sw-op @ dup SW-GET == swap SW-ELEM-GET == or if sw-f @ sf-kind ft-float? if ft-ev 2 ! end end
end

# Whether the name is a struct's `S.size`, or the size, offset or count of a field.
[*, addr:ptr | n:int] -> [* | bool]
word ft-struct-number?
    let a n in
        a n ".size" ends_with? and-if a n 5 - sr-find 0 >= end if 1 ret end
        a n sw-read is? [SW-SIZE | SW-OFFSET | SW-COUNT]
    end
end

# A word without a signature: of an :asm word (a global's) it is known how many cells
# it takes and leaves, and those below stay as they are.  A struct's numbers leave one.
[* | entry:Entry] -> [*]
word ft-asm
    let e:Entry in
        e.flags@ 16 band 0 == if
            e.name@ e.name_len@ ft-struct-number? if K-INT ft-push else ft-forget end
            ret
        end
        e.name@ e.name_len@ fx-effect-of drop let how net needs in
            how 1 != or-if needs 0 < or-if needs ft-sp @ > or-if needs net + 0 < end end end if ft-forget ret end
            needs for ft-pop drop end
            needs net + for 0 ft-push end
        end
    end
end

# A word that leaves values and a flag, or only the flag (`[*, value | more] || [* | more]`):
# the stack is that of the first, and the branch after it takes the values off where the
# flag is 0.
[* | entry:Entry] -> [* | done:bool]
word ft-two-ways
    let e:Entry in
        e.kind@ if 0 ret end
        e lw-rec Def.effect@ let f:Effect in
            f and-if f.text@ f.text_len@ "||" index_of 0 >= end not if 0 ret end
            e fx-read
            fx-ok @ and-if fx-in @ 0 >= fx-out @ 0 < and fx-outa @ 0 != and end not if 0 ret end
            f.text@ f.text_len@ 2dup "||" index_of let a n at in
                while at n < and-if a at + u8@ '[' != end do 1 at+! end
                at 1 + at! at
                while dup n < and-if dup a + u8@ ']' != end do 1 + end
                let end_ in
                    fx-outa @ fx-outn @ fx-count
                    a at + end_ at - 0 max fx-count
                    let most least in
                        least 1 != most 2 < or if 0 ret end
                        kf-quiet 1 !
                        e most kf-made let s in s ft-call s sig-free end
                        kf-quiet 0 !
                        most least - ft-two!
                    end
                end
            end
        end
        1
    end
end

# The branch after such a word: on the way where the flag is 0 the values are not there.
[* | op:LogOp] -> [*]
word ft-two-branch
    let o in
        ft-pop drop
        ft-sp @ let was in
            was ft-two @ - 0 max ft-sp!
            o ft-way
            was ft-sp!
        end
        0 ft-two!
    end
end

# A word's op.
[* | op:LogOp] -> [*]
word ft-word
    let o:LogOp in
        o.a@ o.n@
        let a n in
            n 8 > and-if a 8 "__local_" s= end if
                # (a for loop's number)
                a n "__local_idx" s= if K-INT else a n ft-cell end ft-push ret
            end
            n 1 == if
                a u8@ '@' == if
                    ft-pop
                    let c in c FT-CELL band if c ft-slot @ dup 0 < if drop 0 else 0xffff band end else c kd-pointee end ft-push end
                    ret
                end
                a u8@ '!' == if o ft-null? if ft-pop ft-pop 2drop else ft-store end ret end
                # (a pointer to floats and an offset is one)
                a u8@ dup '+' == swap '-' == or if
                    1 ft-top kd-moves a u8@ '+' == and-if dup 0 == end if drop 0 ft-top kd-moves end
                    let k in k if ft-pop ft-pop 2drop k ft-push ret end end
                end
                # (a number and a number of the program's text is a number)
                a u8@ is? ['+' | '-' | '*' | '/' | '%'] and-if
                    1 ft-top K-INT == 0 ft-top K-INT == or-if o LogOp.size - lg-buf >= and-if o LogOp.size - LogOp.kind@ 1 == end end and
                end if ft-pop ft-pop 2drop K-INT ft-push ret end
            end
            a u8@ '_' == if
                a n "__let_leave" s= if ft-fr @ if
                    ft-left @ 0 == if ft-left ft-fr @ ! end
                    ft-fr dup @ ft-frame FloatFrame.outer@ !
                end ret end
                n 12 > and-if a 12 "__let_enter_" s= end if
                    a 12 + n 12 - kw-number nip nip ft-enter ret
                end
            end
            a u8@ '`' == if 0 ft-push ret end
            a n fx-entry
            let e:Entry in
                e 0 == if
                    # (a struct's word, not made yet)
                    a n sw-read dup if
                        dup SW-GLOBAL == if drop 0 ft-push ret end
                        dup SW-LESS == if drop ft-pop drop ret end
                        dup SW-ROOM == if drop ft-pop drop 0 ft-push ret end
                        dup SW-SIZE >= swap SW-COUNT <= and if 0 ft-push else ft-field kf-field-sig ft-field ft-call end ret
                    end
                    drop
                    # (the block of a `q( ... )`, a global that is defined at the text's end)
                    a n "_qb" ends_with? if 0 ft-push ret end
                    ft-forget
                    a n fx-noret? if ft-live 0 ! end
                    ret
                end
                e.flags@ 0x800000000 band if ft-live 0 ! ret end
                # (a const or a global: one cell more, and those below stay)
                e.kind@ is? [1 | 4] if e kc-get 0 max ft-push ret end
                e ft-sig dup 1 == if drop e ft-two-ways not if e ft-asm end else ft-call end
            end
        end
    end
end

# What a cell is that is one or the other kind (0: not known).
[*, a:int | b:int] -> [* | c:int]
word ft-both
    let a b in
        a b == if a ret end
        a 0 <= b 0 <= or or-if a b bor FT-CELL band 0 != end if 0 ret end
        a ft-float? b ft-float? and if K-FLOAT else a b kd-common end
    end
end

# What the `!` stores in a frame's cell is the number 0: none of any kind.
# (`0 NAME!` is the 0, the cell, a swap and it.)
[* | op:LogOp] -> [* | bool]
word ft-null?
    let o:LogOp in
        o LogOp.size 3 * - lg-buf < if 0 ret end
        o LogOp.size - o LogOp.size 3 * - let s:LogOp z:LogOp in
            s.kind@ 3 == and-if s.a@ s.n@ "swap" streq and-if z.kind@ 1 == and-if z.a@ 0 == end end end
        end
    end
end

# `!`: a frame's cell is what is stored in it.
[*] -> [*]
word ft-store
    ft-pop ft-pop
    let v c in
        c FT-CELL band if
            c ft-slot
            let s in
                s @ -1 == if s v FT-CELL band if 0 else v end !
                # (another kind later: it may be either)
                elif s @ FT-GIVEN band 0 == and-if s @ v != end if s s @ v ft-both ! end
            end
        end
    end
end

# A word's inputs taken and its outputs left: a float by its kind, or the
# input of the same name.
[* | sig:Sig] -> [*]
word ft-call
    let s:Sig in
        s.ins@ 32 shr if
            ft-forget
            s.outs@ if s s.ins@ 0xffffffff band kf-cell SigCell.kind@ kc-part-id ft-push end
            ret
        end
        s.ins@ s.outs@
        let nin nout in
            ft-sp @ nout + 1024 > if ft-forget end
            s.open@ if
                kb-begin
                nin for i in
                    s i kf-cell SigCell.kind@ kc-id let p in
                        p kd-ent Kind.open@ if nin 1 - i - ft-top dup FT-CELL band if drop 0 end p i rot kb-given end
                    end
                end
            end
            ft-sp @
            let was in
                nout for i in
                    s nin i + kf-cell
                    let c:SigCell in
                        ft-st @ was i + 8 * +
                        c.like@ 0 < if c.kind@ kc-part-id
                        elif s c.like@ kf-cell SigCell.kind@ kc-part-id dup if else drop nin 1 - c.like@ - ft-top end
                        s.open@ if s c kb-out dup 0 >= if swap end drop end
                        !
                    end
                end
                was nin - 0 max
                let to in
                    ft-st @ to 8 * + ft-st @ was 8 * + nout 8 * memmove
                    ft-sp to nout + !
                end
            end
        end
    end
end

# The code does not go on; the names left on the way out are there again.
[*] -> [*]
word ft-ends ft-live 0 ! ft-left @ if ft-fr ft-left @ ! end end

# One op of the log.
[* | op:LogOp] -> [*]
word ft-op
    let o:LogOp in
        o.kind@ is? [3 | 5 | 9 | 10 | 11 | 15] not if ft-left 0 ! end
        o.kind@ 3 == and-if o.a@ o.n@ "__let_leave" streq not end if ft-left 0 ! end
        ft-two @ if
            o.kind@ 15 == if ret end
            o.kind@ 4 == ft-live @ and if o ft-two-branch ret end
            0 ft-two! ft-forget
        end
        o.kind@ 6 == if
            o ft-clause if ret end
            o 0 ft-meet
            # (a label of the program's own: any way may come to it)
            o.n@ if o.a@ 2 "L_" s= not if ft-forget ft-live 1 ! end end
            ret
        end
        o.kind@ 8 == if o 7 ft-meet ret end
        # (code that is never reached, after a `break` or a `ret`: what it leaves is
        # followed, for a `foreach` in it, but it is no way to anywhere)
        ft-live @ not if
            o.kind@ match
                [3] => o ft-word ft-live 0 !
                [1] => 0 ft-push
                [16] => o.a@ 1 == if K-FLOAT elif o.a@ 0 == if kd-literal else 0 end ft-push
                [2] => 0 ft-push 0 ft-push
                [12] => 0 ft-push
                [4 | 7] => ft-pop drop
                [14] => kd-literal ft-push
                [_] =>
            end
            ret
        end
        o.kind@
        match
            [3] => o ft-word
            [1] => 0 ft-push
            [16] => o.a@ 1 == if K-FLOAT elif o.a@ 0 == if kd-literal else 0 end ft-push
            [2] => 0 ft-push 0 ft-push
            [12] => 0 ft-push
            [4] => ft-pop drop o ft-way
            [5] => o ft-way ft-ends
            [7] => ft-pop drop o ft-way
            [9] => ft-ends
            [10] => o ft-way
            [11] =>
            [13] => o ft-way
            [14] => o ft-list
            [15] =>
            [17] => ft-pop drop 0 ft-push
            [_] => ft-forget
        end
    end
end

# The type of the list between two ops: `["a" "b"]`, of texts alone, is an Arr(str).
[*, start:LogOp | end:LogOp] -> [* | k:int]
word ft-list-kind
    let o:LogOp last:LogOp in
        LogOp.size o+!
        o last == if kd-literal ret end
        while o last < do
            o.kind@ 2 == not if kd-literal ret end
            LogOp.size o+!
        end
        "Arr(str)" kd-file @ kd-resolve dup 0 <= if drop kd-literal end
    end
end

# A list's end: the stack is that of its start, and the list.
[* | op:LogOp] -> [*]
word ft-list
    13 ft-last
    let i in
        i 0 < if drop ft-forget ret end
        ft-pnd @ i FloatWay.[] FloatWay.op@ swap ft-list-kind
        ft-live 0 ! ft-pnd @ i FloatWay.[] ft-join ft-push
        ft-pndn i !
    end
end

# The last way an op of that kind left (-1: none).
[* | kind:int] -> [* | i:int]
word ft-last
    ft-pndn @
    let k i in
        while i 0 > do
            -1 i+!
            ft-pnd @ i FloatWay.[] FloatWay.op@ LogOp.kind@ k == if i ret end
        end
        -1
    end
end

# A label of a match: a clause's start (the stack at the match, the value
# taken), or its end, which is left to ft-meet.  The op before is the
# match's own, or the jump at a clause's end.
[* | op:LogOp] -> [* | done:int]
word ft-clause
    let o:LogOp in
        o LogOp.size - LogOp.kind@ dup 10 == swap 5 == and-if o LogOp.size 2 * - LogOp.kind@ 11 == end or not if 0 ret end
        10 ft-last
        let i in
            i 0 < if 0 ret end
            ft-pnd @ i FloatWay.[]
            let r:FloatWay in
                r.op@ LogOp.a@ @ r.op@ LogOp.n@
                let cells nodef in
                    o LogOp.size - LogOp.kind@ 5 == and-if o LogOp.size - LogOp.a@ o.a@ == end
                    let ends in
                        ends if
                            # (no clause may match without a default)
                            nodef if r cells ft-join-under end
                        else
                            ft-live 0 ! r ft-join cells for ft-pop drop end
                            1 ret
                        end
                    end
                end
            end
            ft-pndn @ 1 - i - 0 max
            let m in
                ft-pnd @ i FloatWay.[] dup FloatWay.size + m FloatWay.size * memmove
                ft-pndn ft-pndn @ 1 - !
            end
        end
        0
    end
end

# The ops not gone through yet, up to here.
[*] -> [*]
word ft-follow
    ft-made @ not if ft-start end
    lg-n @
    let last in
        begin
            while ft-nt @ kd-ntn @ < and-if kd-nt @ ft-nt @ KindNote.[] KindNote.pos@ ft-pos @ <= end do
                kd-nt @ ft-nt @ KindNote.[] ft-note
                ft-nt ft-nt @ 1 + !
            end
            ft-pos @ last >= if break end
            lg-buf ft-pos @ + ft-op
            ft-pos ft-pos @ LogOp.size + !
        again
    end
end

# ---- The choice

# The float word of an operator ("" for another word).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word ft-name
    match
        ["+"] => "f+" ["-"] => "f-" ["*"] => "f*" ["/"] => "f/"
        ["=="] => "f==" ["!="] => "f!=" ["<"] => "f<" [">"] => "f>" ["<="] => "f<=" [">="] => "f>="
        [_] => "" 
    end
end

# A macro's text, given for the token.
[*, start:ptr, end:ptr | tok:ptr] -> [*]
word ft-expanded
    ft-exp ft-expn ft-expc Expansion.size 256 ft-grow
    ft-exp @ ft-expn @ Expansion.[]
    let s e t r:Expansion in s r.start! e r.end! t r.tok! end
    ft-expn ft-expn @ 1 + !
end

# A token's key, the same each time its text is read (0: it has none): its
# place in a file, or in the text of a macro whose token has a key.
[* | addr:ptr] -> [* | key:any]
word ft-key
    let a in
        a addr-file if a ret end
        ft-expn @
        let i in
            while i 0 > do
                -1 i+!
                ft-exp @ i Expansion.[]
                let r:Expansion in
                    r.start@ a <= r.end@ a > and if
                        r.tok@ ft-key
                        dup if 0x100000001b3 * a r.start@ - 1 + + 0x7fffffffffffffff band end
                        ret
                    end
                end
            end
        end
        # (one compile-time code put back: where its text came from)
        a addr-place nip
    end
end
wrapping

# The key's slot, or the empty one where it goes.
[* | key:int] -> [* | slot:any]
word ft-find
    dup 0x9E3779B97F4A7C15 * 32 shr
    let k h in
        begin
            h ft-setc @ 1 - band h!
            ft-set @ h 8 * + dup @ dup 0 == swap k == or if ret end drop
            1 h+!
        again
    end
end

[* | key:int] -> [*]
word ft-add
    ft-setn @ 2 * ft-setc @ >= if
        ft-set @ ft-setc @
        let old c in
            ft-setc c 2 * 256 max !
            ft-set ft-setc @ 8 * halloc dup ft-setc @ 8 * 0 fill-bytes !
            c for i in old i 8 * + @ let k in k 1 > if k ft-find k ! end end end
            c if old hfree end
        end
    end
    let k in
        k ft-find
        let s in s @ 0 == if s k ! ft-setn ft-setn @ 1 + ! end end
    end
end

# The float word the operator read stands for (0: the operator itself is
# meant, or another word was read), chosen from the ops logged, or as it was
# the first time.
[* | logged:bool] -> [* | entry:Entry]
word ft-pick
    tok-len @ 2 > if drop 0 ret end
    tok @ u8@
    let c in
        # (! * + - / < = >)
        c 63 > if drop 0 ret end
        0x7000ac0200000000 c shr 1 band 0 == if drop 0 ret end
    end
    tok @ tok-len @ ft-pick-of
end

# As ft-pick, for an operator the token stands for (NAME+!: its +).
[*, logged:bool, op-addr:ptr | op-n:int] -> [* | entry:Entry]
word ft-pick-of
    let logged oa on in
        logged if ft-ev @ 0 == if ft-own end end
        ft-setn @ 0 == if logged if ft-ev @ 1 == else 1 end if 0 ret end end
        oa on ft-name
        let a n in
            n 0 == if 0 ret end
            # (the stdlib's operator and the stdlib's float word)
            oa on find-name dup if lw-rec Def.file@ own-file? end if 0 ret end
            a n find-name dup if dup lw-rec Def.file@ own-file? if drop 0 end end
            let e in
                e 0 == if 0 ret end
                logged if
                    ft-floats? tok @ ft-key ft-choose if e else 0 end
                else
                    tok @ ft-key dup if ft-find @ 0 != end if e else 0 end
                end
            end
        end
    end
end

# The two cells on top are floats here.
[*] -> [* | bool]
word ft-floats?
    ft-ev @ 1 == if 0 ret end
    ft-follow
    ft-live @ and-if 0 ft-top dup FT-CELL band if drop 0 end ft-float? end and-if 1 ft-top dup FT-CELL band if drop 0 end ft-float? end
end

# ---- The type on the stack, for a word run while the code is read

struct KindAsked
    field key int           # the word's token's key
    field kind int
end
global ka-tab           # (KindAsked) what was told the first time a definition was read
global ka-n
global ka-c

# The kind found at the token (-1: nothing was followed): kept for the next time
# the definition is read, or the one kept.
[* | k:int] -> [* | k:int]
word ka-told tok @ ft-key ka-told-of end

# The same for what that key stands for.
[*, k:int | key:int] -> [* | k:int]
word ka-told-of
    let k key in
        k 0 > and-if key end if
            ka-tab ka-n ka-c KindAsked.size sr-room
            ka-tab @ ka-n @ KindAsked.[] let r:KindAsked in key r.key! k r.kind! end
            1 ka-n+!
        elif k -1 == key 0 != and if
            ka-n @ let i in
                while i do
                    -1 i+!
                    ka-tab @ i KindAsked.[] KindAsked.key@ key == if ka-tab @ i KindAsked.[] KindAsked.kind@ k! break end
                end
            end
        end
        k
    end
end

# What is followed is this read's (it is not when a definition is read again).
[*] -> [* | bool]
word ft-here? lg-on @ lg-mute @ 0 == and end

# The kind of all that was put in the let local until here (0: not known).
[* | local:int] -> [* | k:int]
word ft-local
    ft-follow local-wl ft-cell dup if ft-slot @ dup 0 > if 0xffff band else drop 0 end end
end

# The kind of what a let local without one of its own holds, where a field of it
# is named (-1: not known).
[* | local:int] -> [* | k:int]
word ft-local-told
    let i in
        ft-here? if i ft-local else -1 end ka-told
        dup 0 <= if drop -1 ret end
        i locals entry over -2 swap - Local.kind_id!
    end
end

# The local, set by the code just made, is still of the kind it was where a field
# of it was named: the code may be a loop's.
[* | local:int] -> [*]
word let-told-check
    let i in
        -2 i locals entry Local.kind_id@ - dup 0 <= ft-here? not or if drop ret end
        let k in
            i ft-local k == if ret end
            ct-tb-n @ let s in
                "[parser-let-invalid] '" tb-append i locals entry dup Local.name@ swap Local.name_len@ let a n in
                    a n tb-append "' holds a " tb-append k kd-name tb-append " where a field of it is named, and may hold another here: write `let " tb-append
                    a n tb-append ':' tb-byte k kd-name tb-append "`" tb-append
                end
                s tb-take str-text fail-tok
            end
        end
    end
end

# ct-kind-top [* | depth:int] -> [* | name:any]: the type of the cell so far below the top one,
# at the word that is run; nil when it is not known.
[*] -> [*]
word b-kind-top
    "[ct-argument-type] ct-kind-top: the depth must be an integer" 0 cpop-int-as let depth in
        -1
        # (`xs as CtList foreach`: also where nothing is followed)
        depth 0 == and-if kd-as-at @ 0 != tok-count @ kd-as-at @ 1 + == and end if drop kd-as-kind @
        elif ft-here? if
            drop ft-follow
            depth 1024 u< if depth ft-top dup FT-CELL band if drop 0 end else 0 end
        end
        let k in
            k ka-told k!
            k 0 > if 1 k kd-name ct-str cpush else 7 0 cpush end
        end
    end
end

# ct-parser-local-type [* | name:any] -> [* | type:any]: the type of the let local as a `let`
# gives it, or that of what it holds here; nil when it is not known (or no let local).
[*] -> [*]
word b-local-type
    "ct-parser-local-type" cpop-string-for str-text
    tok @ ft-key tok @ tok-len @ let a n key t tn in
        tok a ! tok-len n !
        ct-target @ if -1 else find-local end
        tok t ! tok-len tn !
        dup 0 < if drop 7 0 cpush ret end
        let i in
            i locals entry let l:Local in
                l.kind@ if 1 l.kind@ l.kind_len@ ct-str cpush ret end
            end
            ft-here? if i ft-local else -1 end
            key if key 31 * a n sr-hash + 1 bor ka-told-of end
            dup 0 > if kd-name ct-str 1 swap cpush else drop 7 0 cpush end
        end
    end
end

# The choice kept for the token's key (one the text there before had, an
# eval's, taken back).
[*, floats:bool | key:int] -> [* | bool]
word ft-choose
    let f k in
        k 0 == if 0 ret end
        f if k ft-add 1 ret end
        ft-setn @ if k ft-find let s in s @ if s 1 ! end end end
        0
    end
end
