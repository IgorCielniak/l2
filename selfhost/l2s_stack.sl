# Of l2s.sl, the compiler: the checks of the two stacks: each definition's operations
# followed on all their paths.

# ---- The stack effect check ------------------------------------------------
# Every definition's data stack effect is followed without running it, on its
# ops (the log): each path through it with its depth (literals, the words it
# calls, each with its own effect, for counts, branch conditions, list
# literals); every path must leave the same depth, which must be what its
# [...] -> [...] above it (or a declared effect) says, and a word may not reach
# deeper than the inputs its effect lists.  An :asm word's effect is read
# from its add/sub of r12 and its [r12 + N] operands, a compile-time
# built-in's from the compile-time reference.  Problems are warnings
# ("warning[warning-stack-effect]: 'NAME' ...").

table fx-taint 0x4000000        # the definitions followed: one taken from a
                                # comment or a busy one used (a cell each)
table fx-scr 0x4000000          # each definition's work (to src-scr)
var fx-sp                       # the work's free memory
global fx-big        # the same for a word fx-scr has no room for (a table that grows)
global fx-bsp        # and its free memory

# n bytes of the work's free memory, which fx-room-to takes.
[* | n:int] -> [* | addr:ptr]
word fx-room
    # (the last pages before src-scr are its guard)
    fx-sp @ + src-scr 8192 - < if fx-sp @ ret end
    fx-big @ 0 == if "fx-big" grow-table dup fx-big swap ! fx-bsp swap ! end
    fx-bsp @
end

# The work's free memory starts at addr (in fx-room's).
[* | addr:ptr] -> [*]
word fx-room-to
    dup fx-scr >= over src-scr < and if fx-sp else fx-bsp end swap !
end

[*] -> [*]
word fx-room-reset fx-sp fx-scr ! fx-bsp fx-big @ ! end

var fx-td                       # the definitions followed (fx-taint)

# Its effect says that it varies (a ... side).
[* | entry:Entry] -> [* | bool]
word fx-varying?
    fx-decl fd-c @ fd-hi @ fd-ho @ and not and
end

# The side of the word's effect that its note is about (1 what it takes, 2 what
# it leaves; 3: no effect, what a main takes that is not there).
[*, entry:Entry | side:int] -> [*]
word fx-side! swap fx-rec swap FxRec.side! end

# A problem of the definition (the last one kept).
[*, entry:Entry | rec:ptr] -> [*]
word fx-problem
    swap fx-rec swap FxRec.note!
end

# Where the paths of the definition being followed (fx-follow-ops) go and how
# deep the stack is at each op, for fx-left-at.
global fx-lt-ops:LogOp
global fx-lt-tgt
global fx-lt-seen
global fx-lt-sdep
global fx-lt-n
global fx-lt-end            # the depth at its end

# The op from `from` up to `to` that put the cell at depth p which is still
# there after them: the last one that goes from there or below to above it. 0
# when a branch goes past it (on both sides one may have).
[*, from:int, to:int | p:int] -> [* | op:LogOp]
word fx-left-at
    let from to p in
        0
        let i in
            to i!
            while i from > do
                -1 i+!
                fx-lt-ops@ i LogOp.[] LogOp.kind@ let k in
                    fx-lt-seen @ i + u8@ k 5 != and k 9 != and i 1 + fx-lt-n @ < and if fx-lt-seen @ i 1 + + u8@
                    else i 1 + fx-lt-n @ == fx-lt-seen @ i + u8@ and k 5 != and k 9 != and end
                end
                if
                    fx-lt-sdep @ i 8 * + @ p <=
                    i 1 + fx-lt-n @ == if fx-lt-end @ else fx-lt-sdep @ i 1 + 8 * + @ end p > and if
                        # (a target is kept as one more than it is)
                        i from - for j in fx-lt-tgt @ from j + 8 * + @ i 2 + >= if 0 ret end end
                        fx-lt-ops@ i LogOp.[] ret
                    end
                end
            end
            0
        end
    end
end

# "`dup` at line 7 leaves " into ct-tb.
[* | op:LogOp] -> [*]
word fx-tb-left
    let o:LogOp in
        o.kind@ 3 == and-if o.n@ 0 > and-if o.a@ u8@ '_' != end end if
            '`' tb-byte o.a@ o.n@ fx-source-name tb-append "` at line " tb-append
        else "line " tb-append end
        o.line@ tb-dec " leaves " tb-append
    end
end

# "; `dup` at line 7 leaves it", for a word whose effect leaves nothing, into ct-tb.
[*, net:int | expected:int] -> [*]
word fx-tb-extra
    let net expected in
        fx-lt-ops@ and-if fd-out @ 0 == net expected > and end not if ret end
        0 fx-lt-n @ expected fx-left-at dup if
            "; " tb-append fx-tb-left net expected - 1 == if "it" else "the first of them" end tb-append
        else drop end
    end
end

# "; the `for` at line 4 leaves 2 more each time round", for the first one that does
# not leave the stack as it was, into ct-tb.
[*] -> [* | told:bool]
word fx-tb-loop
    fx-lt-ops@ fx-lt-seen @ fx-lt-sdep @ fx-lt-n @ let ops seen sdep n in
        ops 0 == if 0 ret end
        n for i in
            ops i LogOp.[] let o:LogOp in
                o.kind@ 7 == and-if i 1 + n < end and-if seen i 1 + + u8@ end if
                    # (its end)
                    i 1 + 1 let j open in
                        while j n < do
                            ops j LogOp.[] LogOp.kind@ dup 7 == if 1 open+! end 8 == if -1 open+! end
                            open 0 == if break end
                            1 j+!
                        end
                        j n < and-if seen j + u8@ end if
                            sdep j 8 * + @ sdep i 1 + 8 * + @ - let each in
                                each if
                                    "; the `for` at line " tb-append o.line@ tb-dec
                                    each 0 > if " leaves " else " takes " end tb-append each dup 0 < if neg end tb-dec
                                    " more each time round" tb-append
                                    1 ret
                                end
                            end
                        end
                    end
                end
            end
        end
        0
    end
end

# The op is a word that stands there in the text (not one of what a `let` or a macro is made of).
[* | op:LogOp] -> [* | bool]
word fx-written?
    let o:LogOp in
        o.kind@ 3 != o.file@ 0 == or o.line@ 0 <= or if 0 ret end
        o.a@ o.n@ fx-source-name o.file@ file-abs-path str-text o.line@ source-line let name:str ta tn found in
            found o.col@ 1 - 0 max name.len + tn <= and o.col@ 0 > and if
                ta o.col@ + 1 - name.len name s=
            else 0 end
        end
    end
end

# What to do about that: the name of the word that takes too much.
[*, a:ptr | n:int] -> [*]
word fx-taker-help
    match
        ["puts" | "write_buf" | "eputs"] => "`puts` writes a text, which is an address and a length; `5 puti cr` writes a number" help+
        ["+" | "-" | "*" | "/" | "%" | "==" | "!=" | "<" | ">" | "<=" | ">="] => "both values stand before it: `2 3 +`, `x 3 <`" help+
        [_] =>
    end
end

# "; the text of `printf` at line 4 wants 2 values, and 1 is there", when the op is a call
# with a literal format and there cells stand before it, the text's two with them.
[*, op:LogOp | there:int] -> [* | told:bool]
word fx-tb-format
    2 - let o:LogOp there in
        there 0 < if 0 ret end
        fv-n @ for i in
            i fv-rec let r:FormatCall in
                r.at@ o.a@ == r.cells@ there > and if
                    "; the text of `" tb-append o.a@ o.n@ fx-source-name tb-append "` at line " tb-append o.line@ tb-dec
                    " wants " tb-append r.cells@ tb-dec
                    0 r.count@ for k in r.args@ k + u8@ 's' == if drop 1 end end let texts in
                        texts if " cells (a `%s` takes two)" elif r.cells@ 1 == if " value" else " values" end tb-append
                    end
                    ", and " tb-append there if there tb-dec else "none" tb-append end there 1 > if " are there" else " is there" end tb-append
                    1 ret
                end
            end
        end
        0
    end
end

# "; `puts` at line 4 takes more than there is", for the first op that takes from below
# what the word takes, into ct-tb.
[*] -> [*]
word fx-tb-taker
    # (callee-effect has fd-in for the word called)
    fx-lt-ops@ fx-lt-seen @ fx-lt-sdep @ fx-lt-n @ fd-in @ let ops seen sdep n takes in
        ops 0 == if ret end
        n for i in
            seen i + u8@ if
                ops i LogOp.[] let o:LogOp in
                    o sdep i 8 * + @ takes + fx-tb-format if ret end
                    # (the last one: how deep the stack is after it is not among these)
                    i 1 + n == if break end
                    # (what it takes, and how deep the stack is after it where that is not known)
                    sdep i 8 * + @
                    o.kind@ 3 == if
                        o.a@ o.n@ fx-entry dup if callee-effect else drop o.a@ o.n@ builtin-effect end if drop - else 2drop end
                    end
                    seen i 1 + + u8@ if sdep i 1 + 8 * + @ min end
                    takes + 0 < if
                        o fx-written? if "; `" tb-append o.a@ o.n@ fx-source-name tb-append "` at line " else "; line " end tb-append
                        o.line@ tb-dec " takes more than there is" tb-append
                        o fx-written? if o.a@ o.n@ fx-source-name fx-taker-help end
                        ret
                    end
                end
            end
        end
    end
end

# `let own x in`: in a let that is a local called own, which takes a cell too.
# Whether the line has one: 1, and it is told; 2 when the line begins with `end`.
[*, file:File | line:int] -> [* | found:int]
word fx-tb-own
    let f:File line in
        f 0 == if 2 ret end
        f file-abs-path str-text line source-line not if 2drop 2 ret end
        let a n in
            a n "let own " has-text? if "; `own` is a local of its own in a `let`: only an effect says it" tb-append 1 ret end
            n 3 >= and-if a 3 "end" s= end if 2 else 0 end
        end
    end
end

# The same for a word that takes one cell too many.
[* | entry:Entry] -> [*]
word fx-tb-own-in
    def-place drop let f:File line in
        line 0 <= if ret end
        300 for i in f line i + fx-tb-own if break end end
    end
end

# The effect found against the one above the word.
[*, entry:Entry, net:int | needs:any] -> [*]
word fx-compare
    let e net needs in
        e fx-decl
        fd-hi @ fd-ho @ and not if ret end
        # (as many as it takes away are needed, whatever a fused op says)
        needs 0 >= if needs net neg max needs! end
        fd-out @ fd-in @ -
        let expected in
            e lw-rec Def.effect@ if
                ct-tb-n @
                let s in
                    needs 0 >= needs fd-in @ > and if
                        "takes " tb-append needs ef-tb-cells ", but its effect says " tb-append fd-in @ tb-dec
                        ct-tb-n @ let told in
                            needs fd-in @ 1 + == if e fx-tb-own-in end
                            ct-tb-n @ told == and-if fx-tb-loop not end if fx-tb-taker end
                        end
                        e 1 fx-side!
                    elif expected net != fd-in @ net + 0 < and if
                        "takes " tb-append net neg ef-tb-cells ", but its effect says " tb-append fd-in @ tb-dec
                        e 1 fx-side!
                    elif expected net != if
                        "leaves " tb-append fd-in @ net + ef-tb-cells e fd-in @ net + ef-left-types
                        let types tn in
                            tn if ", " tb-append types tn tb-append end
                            ", but its effect says " tb-append fd-out @ tb-dec
                            tn if ", " tb-append e lw-rec Def.effect@ 2 ef-side-text ef-one-line tb-append end
                        end
                        fx-tb-loop not if net expected fx-tb-extra end
                        e 2 fx-side!
                    else ret end
                    e s tb-take fx-problem
                end
                ret
            end
            fd-x @ if "declares" else "has the effect" end
            let ha hn in
                expected net != if
                    ct-tb-n @
                    let s in
                        ha hn tb-append " [" tb-append fd-in @ tb-dec " in] -> [" tb-append fd-out @ tb-dec
                        " out] (net " tb-append expected tb-sdec ") but its net effect is " tb-append net tb-sdec
                        net expected fx-tb-extra
                        e s tb-take fx-problem
                    end
                    ret
                end
                needs 0 >= needs fd-in @ > and if
                    ct-tb-n @
                    let s in
                        ha hn tb-append " [" tb-append fd-in @ tb-dec " in] but reads " tb-append needs tb-dec
                        " cells below its entry (it uses values its caller did not pass)" tb-append
                        e s tb-take fx-problem
                    end
                end
            end
        end
    end
end

# The effect of an :asm body that only moves r12 by
# constants on its one path (needs -1: an address not a constant offset of
# r12); not ok when it sets r12 another way, calls, or branches around its
# moves.
[*, addr:ptr | n:int] -> [*, net:int, needs:any | ok:bool]
word fx-asm-effect
    0
    let need in
        0 1 0 0
        let p left cells nk jumps moves in
            while left 0 > do
                # (the line, up to a ;, lowercase)
                0
                let ln in
                    while ln left < and-if p ln + u8@ '\n' != end do 1 ln+! end
                    0
                    let cn in
                        while cn ln < and-if p cn + u8@ ';' != end do
                            p cn + u8@ dup is? ['A'..'Z'] if 32 + end
                            fx-line-buf cn + swap u8!
                            1 cn+!
                        end
                        ln left < if 1 ln+! end
                        ln p+! left ln - left!
                        fx-line-buf cn fx-skip
                        let s sn in
                            s 0
                            let m ml in
                                while ml sn < and-if s ml + u8@ is_alnum? end do 1 ml+! end
                                ml sn < and-if s ml + u8@ c-space? end
                                let ws in
                                    ml 4 == and-if m 4 "call" s= ws ml sn == or and end if 0 0 0 ret end
                                    ml 2 >= and-if m u8@ 'j' == ws and end if
                                        1
                                        let all in
                                            ml for m r@ 1 - + u8@ is_alpha? not if 0 all! end end
                                            all if 1 jumps! end
                                        end
                                    end
                                    s ml + sn ml - fx-skip
                                    let a an in
                                        ws and-if a an "r12" fx-word-at? end
                                        let r12 in
                                            r12 ml 3 == and and-if
                                                m 3 "add" s= m 3 "sub" s= or m 3 "lea" s= or
                                            end
                                            and-if
                                                a 3 + an 3 - fx-skip
                                                let q qn in
                                                    qn 0 > and-if q u8@ ',' == end and-if
                                                        q 1 + qn 1 - fx-skip qn! q!
                                                        0 0 0
                                                        let pops ok amount in
                                                            m u8@ 'l' != if
                                                                q qn fx-num
                                                                let v ea en vok in
                                                                    vok if
                                                                        ea en fx-skip nip 0 == ok!
                                                                        v amount! m u8@ 'a' == pops!
                                                                    end
                                                                end
                                                            else
                                                                qn 0 > and-if q u8@ '[' == end if
                                                                    q 1 + qn 1 - fx-skip
                                                                    let b bn in
                                                                        bn 3 >= and-if b 3 "r12" s= end if
                                                                            b 3 + bn 3 - fx-skip
                                                                            let c cl in
                                                                                cl 0 > and-if c u8@ is? ['+' |
                                                                                    '-'] end if
                                                                                    c u8@ '+' == pops!
                                                                                    c 1 + cl 1 - fx-skip fx-num
                                                                                    let v ea en vok in
                                                                                        vok if
                                                                                            ea en fx-skip
                                                                                            let d dn in
                                                                                                dn 0 > and-if d u8@ ']' == end if
                                                                                                    d 1 + dn 1 - fx-skip nip 0 == ok!
                                                                                                    v amount!
                                                                                                end
                                                                                            end
                                                                                        end
                                                                                    end
                                                                                end
                                                                            end
                                                                        end
                                                                    end
                                                                end
                                                            end
                                                            ok and-if
                                                                amount 8 % if 0 0 0 ret end
                                                                pops if cells amount 8 / - cells! else amount 8 / cells+! end
                                                                1 moves!
                                                                1
                                                            end
                                                        end
                                                    end
                                                end
                                            end
                                            not if
                                                r12 if
                                                    ml 4 >= and-if m 4 "cmov" s= end
                                                    m ml "mov" s= or m ml "lea" s= or m ml "xchg" s= or m ml "pop" s= or
                                                    m ml "add" s= or m ml "sub" s= or m ml "inc" s= or m ml "dec" s= or
                                                    m ml "and" s= or m ml "or" s= or m ml "xor" s= or
                                                    if 0 0 0 ret end
                                                end
                                                nk if fx-line-buf cn cells &need fx-asm-reads nk! end
                                            end
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
            jumps moves and if 0 0 0 ret end
            cells nk if need else -1 end 1
        end
    end
end

# The line's [r12 +- N] operands read (the
# deepest kept at need), not known (0) when one is another address of r12.
[*, addr:ptr, n:int, cells:int | need-addr:ptr] -> [* | bool]
word fx-asm-reads
    let a n cells need in
        0
        let i in
            while i n < do
                a i + u8@ '[' == if
                    i 1 +
                    let j in
                        while j n < and-if a j + u8@ ']' != end do 1 j+! end
                        j n >= if 1 ret end
                        0
                        let uses in
                            i
                            let r in
                                while r 3 + j <= do
                                    a r + 3 "r12" s= if
                                        r i == or-if a r + 1 - u8@ dup is_alnum? swap '_' == or not end
                                        a r + 3 + u8@ dup is_alnum? swap '_' == or not and if 1 uses! end
                                    end
                                    1 r+!
                                end
                            end
                            uses if
                                a i + 1 + j i - 1 - fx-skip
                                let q qn in
                                    0 qn 3 >= and-if q 3 "r12" s= end
                                    let offset plain in
                                        plain if
                                            q 3 + qn 3 - fx-skip qn! q!
                                            qn 0 > and-if q u8@ is? ['+' | '-'] end if
                                                q u8@ '-' == if -1 else 1 end
                                                let sign in
                                                    q 1 + qn 1 - fx-skip fx-num
                                                    let v ea en vok in
                                                        vok if
                                                            v sign * offset!
                                                            ea en fx-skip qn! q!
                                                        else
                                                            0 plain!
                                                        end
                                                    end
                                                end
                                            end
                                            plain qn 0 == and plain!
                                        end
                                        plain not offset 8 % 0 != or if 0 ret end
                                        offset 8 / 1 + cells -
                                        dup need @ > if need swap ! else drop end
                                    end
                                end
                            end
                        end
                        j i!
                    end
                end
                1 i+!
            end
        end
        1
    end
end

# The op of that kind with the label (or loop) of
# op i (0: none).
# (LogOp's kind at 0, a at 8, n at 16)
[*, ops:ptr:rsi, n:int:rcx, i:int:rdx | kind:int:rdi] -> [* | j:int:rax]
:asm fx-find {
    imul rdx, rdx, 48
    mov r8, [rsi + rdx + 8]
    mov r9, [rsi + rdx + 16]
    xor eax, eax
.next:
    cmp rax, rcx
    jge .none
    inc rax
    cmp [rsi], rdi
    jne .no
    cmp [rsi + 16], r9
    jne .no
    mov r10, [rsi + 8]
    cmp r10, r8
    je .done
    ; (a name: its text)
    mov rdx, r9
.char:
    test rdx, rdx
    jle .none_left
    mov r11b, [r10 + rdx - 1]
    cmp r11b, [r8 + rdx - 1]
    jne .no
    dec rdx
    jnz .char
    jmp .done
.none_left:
.no:
    add rsi, 48
    jmp .next
.none:
    xor eax, eax
.done:
}
;

# Of the op's label or loop (a name: its text), under 64.
[* | o:LogOp] -> [* | h:int]
word fx-label-hash
    let o:LogOp in
        o.a@ o.n@
        let a n in
            n 0 > if a n 1 - + u8@ a n 1 shr + u8@ 5 * + n + else a a 6 shr + end 63 band
        end
    end
end

# Where each op of the n branches to (tgt, a cell each): a branch to its
# label, a loop's start and end to each other, the first one's index + 1 (0:
# none). scr: 512 + 8 * n bytes, of no use after.
[*, ops:LogOp, n:int, tgt:ptr | scr:ptr] -> [*]
word fx-targets
    let ops n tgt heads in
        n 24 > if
            # (the labels and loops by their hash, first to last)
            heads 512 0 memset_bytes
            n for
                r@ 1 - ops over LogOp.[]
                let i o:LogOp in
                    o.kind@ is? [6..8] if
                        o fx-label-hash 8 * heads +
                        let c in heads 512 + i 8 * + c @ ! c i 1 + ! end
                    end
                end
            end
        end
        n for i in
            ops i LogOp.[]
            let o:LogOp in
                o.kind@ match [4 | 5] => 6 [7] => 8 [8] => 7 [_] => 0 end
                let k in
                    k 0 == if 0
                    elif n 24 <= if ops n i k fx-find
                    else
                        o fx-label-hash 8 * heads + @
                        while dup do
                            ops over 1 - LogOp.[]
                            let q:LogOp in
                                q.kind@ k == q.n@ o.n@ == and if
                                    q.a@ o.a@ == if break end
                                    o.n@ 0 > if q.a@ q.n@ o.a@ o.n@ s= if break end end
                                end
                            end
                            1 - 8 * heads 512 + + @
                        end
                    end
                    tgt i 8 * + swap !
                end
            end
        end
    end
end

# The effect found, for the words that call it.  A word with a problem is
# reported, its callers are not: they take what its effect says.
[*, entry:Entry | rec:FxRec] -> [*, kind:int, net:any, needs:any | inexact:int]
word fx-for-callers
    let e r:FxRec in
        r.note@ and-if e fx-varying? not end if
            e fx-declared let k net needs in k if k net needs r.inexact@ ret end end
        end
        r.kind@ r.net@ r.needs@ r.inexact@
    end
end

# The effect of the word named (taint: taken
# from a comment, a compile-time built-in's or one being followed).
[*, addr:ptr | n:int] -> [*, kind:int, net:any, needs:any | taint:int]
word fx-effect-of 2dup fx-entry fx-effect-from end

# The same with the word's entry found already (0: there is none).
[*, addr:ptr, n:int | entry:Entry] -> [*, kind:int, net:any, needs:any | inexact:int]
word fx-effect-from
    let a n found in
        found
        # (compile-time code read before the program defined a word of a
        # built-in's name: it calls the built-in)
        dup and-if fx-of @ and-if dup fx-of @ > end end if
            fx-of @ ct-def? if a n ct-effect if 2drop drop 0 else 2drop end end
        end
        let e in
            e 0 == if
                a n fx-noret? if 2 0 -1 0 ret end
                # (the index of a `for i` in compile-time code)
                a n "__loop_index_" starts? if 1 1 0 0 ret end
                a n ct-effect if
                    let i o in 1 o i - i 1 end ret
                end
                drop drop 0 0 -1 0 ret
            end
            e Entry.kind@ 7 == if
                e Entry.body@
                let sig:ExternSig in
                    sig.count@ sig.result@ 0 != if 1 else 0 end
                    let i o in 1 o i - i 0 end
                end
                ret
            end
            e fx-rec
            let r:FxRec in
                r.known@ if e r fx-for-callers r.busy@ or ret end
                r.busy@ if e fx-declared 1 ret end
                e Entry.flags@ 16 band if
                    e fx-varying? not if e Entry.asmtext@ str-text fx-asm-effect else 0 0 0 end
                    if
                        let net needs in
                            0 fx-lt-ops!
                            e net needs fx-compare
                            # (the cells its code reads not known: its effect's)
                            needs 0 < if
                                e fx-declared
                                let dk dnet dneeds in dk dnet net == and if dneeds needs! end end
                            end
                            1 r.known! 1 r.kind! net r.net! needs r.needs!
                        end
                    else
                        drop drop
                        1 r.inexact!
                        e fx-declared r.needs! r.net! r.kind! 1 r.known!
                    end
                    r.kind@ r.net@ r.needs@ r.inexact@ ret
                end
                e lw-rec Def.logged@ not if
                    # (a definition l2s does not log: its comment's)
                    e fx-declared 1 ret
                end
                1 r.busy!
                fx-td @ 8 * fx-taint + e ct-def? !
                fx-td fx-td @ 1 + !
                e fx-follow
                0 r.busy!
                fx-td fx-td @ 1 - !
                let k net needs in
                    fx-td @ 8 * fx-taint + @ k 0 == or if 1 r.inexact! end
                    k 0 == if e fx-declared else k net needs end
                    r.needs! r.net! r.kind! 1 r.known!
                end
                e r fx-for-callers
            end
        end
    end
end

# Where op pc is ("its end", "line N"; n the ops' count).
[*, ops:LogOp, pc:int | n:int] -> [*, addr:ptr | n:int]
word fx-where
    let ops pc n in
        pc n >= if "its end" ret end
        ct-tb-n @
        let s in
            "line " tb-append ops pc LogOp.[] LogOp.line@ tb-dec
            s tb-take str-text
        end
    end
end

# A call reaching cn cells below the depth at (needs).
[*, cn:int, at:int, nk:ptr | need:ptr] -> [*]
word fx-reach
    let cn at nk need in
        nk @ if
            cn 0 < if nk 0 ! ret end
            cn at - need @ > if need cn at - ! end
        end
    end
end

# A return at that depth (once each; past 64 depths, all told as
# different, no more are kept).
[*, dep:int, pc:int, exits:PathExit | nex:ptr] -> [*]
word fx-exit
    let dep pc ex nex in
        nex @
        let k in
            k for
                ex r@ 1 - PathExit.[] PathExit.depth@ dep == if ret end
            end
            k 64 < if
                ex k PathExit.[] dep PathExit.depth! ex k PathExit.[] pc PathExit.pc!
                nex k 1 + !
            end
        end
    end
end

# The memory of a check that follows a definition's paths (fx-follow-ops,
# rs-follow): a node of the lists or let frames open on a path, a path
# left to follow, and an exit.
struct PathNode
    field depth int         # at its start
    field next PathNode*
end
struct PathLeft
    field pc int
    field depth int
    field open PathNode*
    field frames KeptFrame*
end
struct PathExit
    field depth int
    field pc int
end

# Its paths followed (kind 0: given up, or a
# problem found).
[* | entry:Entry] -> [*, kind:int, net:any | needs:any]
word fx-follow
    fx-of @ over fx-of swap !
    >r dup lw-rec dup Def.ops@ swap Def.ops_end@ over - LogOp.size / fx-follow-ops
    r> fx-of swap !
end

# The code on a path (qs: a flag, any marked, then 64 cells, a depth's each
# from -32 up).  The cell at a depth is the quotation of that word, made by
# `&W quot` or `q( ... )` and only moved since, so a qcall of it has W's
# effect; or code of the effect its type says (an input, a field or a result
# `ptr(int -> int)`): a CodeEffect's address plus 1.

struct KeptQuotes
    field any int           # some cell is not 0
    field words any 64      # by the depth, from -32
end

# The code in a let frame's first cells, where a definition calls some through
# a pointer: a cell's as above, KEPT-NOT when its address went elsewhere.
const KEPT_CELLS 8
const KEPT_NOT -1
struct KeptFrame
    field outer KeptFrame*
    field cells int 8
end

# The cell K of the frame D further out, by the name __local_D_K (0: none kept).
[*, frame:KeptFrame, addr:ptr | n:int] -> [* | cell:ptr]
word kept-cell
    let fr:KeptFrame a n in
        a 8 + u8@ is_digit? not if 0 ret end
        a 8 + n 8 - kw-number let b m d in
            b 1 + m 1 - kw-number nip nip let k in
                d for fr if fr.outer@ fr! end end
                fr 0 == k KEPT_CELLS >= or if 0 ret end
                fr.cells.addr k 8 * +
            end
        end
    end
end

# A frame's cell named by the op at pc, on a path with the value's code in
# qs: read, set (`__local_D_K swap !`), or its address taken.
[*, ops:LogOp, pc:int, n:int, frame:KeptFrame, qs:KeptQuotes | depth:int] -> [*]
word kept-local
    let ops pc n fr qs depth in
        ops pc LogOp.[] let o:LogOp in fr o.a@ o.n@ kept-cell end let cell in
            cell 0 == if qs depth 0 fxq! ret end
            pc 1 + n < and-if ops pc 1 + LogOp.[] let o:LogOp in o.kind@ 3 == and-if o.a@ o.n@ "@" s= end end end if
                qs depth cell @ dup KEPT_NOT == if drop 0 end fxq! ret
            end
            pc 2 + n < and-if ops pc 2 + LogOp.[] let o:LogOp in o.kind@ 3 == and-if o.a@ o.n@ "!" s= end end end
            and-if ops pc 1 + LogOp.[] let o:LogOp in o.kind@ 3 == and-if o.a@ o.n@ "swap" s= end end end if
                cell @ KEPT_NOT != if cell qs depth 1 - fxq@ ! end
            else
                cell KEPT_NOT !
            end
            qs depth 0 fxq!
        end
    end
end

# What the type of that cell of the word's effect says of code: a CodeEffect's
# address plus 1, 0 when it is no code or its effect is not known.
[*, e:Entry | c:SigCell] -> [* | kept:int]
word kept-code-of
    let e c:SigCell in
        c.kind@ kc-id kd-code? not if 0 ret end
        c.code@ 0 == if e c kq-make c.code! end
        c.code@ 1 == if 0 ret end
        # (one with `...` takes and leaves what it names, over cells that are its own affair;
        # one that names nothing may do anything)
        c.code@ as CodeEffect let q:CodeEffect in
            q.open@ and-if q.sig@ Sig.ins@ 0xffffffff band q.sig@ Sig.outs@ + 0 == end if 0 else q as int 1 + end
        end
    end
end

# The code among the word's inputs, at the start of its paths.
[*, e:Entry | qs:KeptQuotes] -> [*]
word kept-inputs
    let e qs in
        e kf-of let s:Sig in
            s 100 < if ret end
            s.ins@ 0xffffffff band let nin in
                nin for i in qs i nin - e s i kf-cell kept-code-of fxq! end
            end
        end
    end
end

# The code a called word leaves on top.
[* | e:Entry] -> [* | kept:int]
word kept-result
    let e in
        e 0 == if 0 ret end
        e kf-of let s:Sig in
            s 100 < if 0 ret end
            s.outs@ 0 == if 0 ret end
            e s s.ins@ 0xffffffff band s.outs@ + 1 - kf-cell kept-code-of
        end
    end
end

# The definition calls through a pointer or a quotation.
[*, ops:LogOp | n:int] -> [* | bool]
word calls-code?
    let ops n in
        n for i in
            ops i LogOp.[] let o:LogOp in
                o.kind@ 3 == if o op-known match ["call" | "qcall"] => 1 ret [_] => end end
            end
        end
        0
    end
end

[* | qs:KeptQuotes] -> [*]
word fxq-clear dup KeptQuotes.any@ if KeptQuotes.size 0 fill-bytes else drop end end

# The depth's cell (0: none kept so deep or so high).
[*, qs:KeptQuotes | depth:int] -> [* | addr:ptr]
word fxq-slot
    32 + dup 0 < over 63 > or if 2drop 0 ret end
    8 * swap KeptQuotes.words.addr +
end

[*, qs:KeptQuotes | depth:int] -> [* | entry:any]
word fxq@ fxq-slot dup if @ end end

[*, qs:KeptQuotes, depth:int | entry:any] -> [*]
word fxq!
    let qs:KeptQuotes d v in
        qs d fxq-slot
        dup 0 == if drop ret end
        v !
        v if 1 qs.any! end
    end
end

# The quotations' cells after a call of a stack word, at the depth before it;
# 0 for another word.
[*, qs:KeptQuotes, addr:ptr, n:int | depth:int] -> [* | moved:bool]
word fxq-step
    let qs:KeptQuotes a n d in
        qs.any@ 0 == if 1 ret end
        qs d 1 - fxq@ qs d 2 - fxq@ qs d 3 - fxq@
        let x y z in
            a n "dup" s= if qs d x fxq! 1 ret end
            a n "drop" s= if qs d 1 - 0 fxq! 1 ret end
            a n "swap" s= if qs d 1 - y fxq! qs d 2 - x fxq! 1 ret end
            a n "over" s= if qs d y fxq! 1 ret end
            a n "nip" s= if qs d 2 - x fxq! qs d 1 - 0 fxq! 1 ret end
            a n "tuck" s= if qs d 2 - x fxq! qs d 1 - y fxq! qs d x fxq! 1 ret end
            a n "rot" s= if qs d 3 - y fxq! qs d 2 - x fxq! qs d 1 - z fxq! 1 ret end
            a n "-rot" s= if qs d 3 - x fxq! qs d 2 - z fxq! qs d 1 - y fxq! 1 ret end
        end
        0
    end
end

# The cells a called word took and those it left, from the depth before it:
# nothing is known of them.  (takes below 0: how deep it reaches is not known.)
[*, qs:KeptQuotes, depth:int, takes:int | net:int] -> [*]
word fxq-used
    let qs:KeptQuotes d takes net in
        qs.any@ 0 == if ret end
        takes 0 < if qs fxq-clear ret end
        d takes - let from in
            d d net + max from - 1 + for i in qs from i + 0 fxq! end
        end
    end
end

# The word whose quotation the call at pc makes (`&W quot`, and
# `q( ... )`'s `&W W_qb _quot_static`), else 0.
[*, ops:LogOp, pc:int, addr:ptr | n:int] -> [* | entry:Entry|0]
word fxq-made
    let ops pc a n in
        a n "quot" s= pc 1 >= and if ops pc 1 - LogOp.[] else
        a n "_quot_static" s= pc 2 >= and if ops pc 2 - LogOp.[] else
            0 ret
        end end
        let o:LogOp in
            o.kind@ 12 != if 0 ret end
            o.a@ o.n@ fx-entry
        end
    end
end

# The loops of a definition whose body leaves another depth than it starts with,
# as its paths are followed (each once for each depth it comes back with).
struct UnevenLoop
    field head int          # the op a round starts at
    field net int           # what a round leaves (below 0: takes)
    field last int          # the op it goes back from (0: not known)
end
struct UnevenLoops
    field n int
    field counted int       # one with a known number of rounds (not in the list)
    field over UnevenLoop   # that one, the first when there are more
    field loops UnevenLoop 16
end

[*, us:UnevenLoops, head:int, net:int | last:int] -> [*]
word uneven-add
    let us:UnevenLoops head net last in
        us.n@ for i in
            us.loops.addr i UnevenLoop.[] let l:UnevenLoop in l.head@ head == l.net@ net == and if ret end end
        end
        us.n@ 16 == if ret end
        us.loops.addr us.n@ UnevenLoop.[] let l:UnevenLoop in head l.head! net l.net! last l.last! end
        1 us.n+!
    end
end

# How often the for whose start is the op at pc runs, when a literal says it.
[*, ops:LogOp | pc:int] -> [*, count:int | known:bool]
word rounds-known
    let ops:LogOp pc in
        pc 1 < if 0 0 ret end
        ops pc 1 - LogOp.[] let o:LogOp in o.kind@ 1 == if o.a@ 1 else 0 0 end end
    end
end

# Rounds of the loops, which take cells, may make the depth another by diff: any
# number that takes those the word put there (at: the first loop's depth, below
# 0 its caller's); one that takes the word's inputs only when a literal gives
# the number.
[*, us:UnevenLoops, diff:int, at:int, ops:LogOp | n:int] -> [* | bool]
word uneven-fits?
    let us:UnevenLoops diff at ops n in
        us.loops.addr UnevenLoop.net@ let net in
            diff 0 >= if 0 ret end
            us.n@ 1 > if 1 ret end
            diff net % if 0 ret end
            at diff + 0 >= if 1 ret end
            diff net / let rounds in
                n for i in ops i LogOp.[] let o:LogOp in o.kind@ 1 == o.a@ rounds == and if 1 ret end end end
            end
        end
        0
    end
end

# A loop that leaves cells and is written `foreach x in`, whose x is the place and not the
# element: says so.
[*, loop:LogOp | net:int] -> [*]
word uneven-tb-foreach
    let o:LogOp net in
        net 0 <= o.file@ 0 == or if ret end
        o.file@ File.path@ o.file@ File.path_len@ o.line@ source-line not if 2drop ret end
        over + let a e in
            a e a - "foreach " text-find let i in
                i 0 < if ret end
                a i + 8 + e hint-token let x xe in
                    x xe over - "let" s= xe e hint-token over - "in" s= not or if ret end
                    "; `foreach " tb-append x xe over - tb-append " in` names the place, `foreach let " tb-append
                    x xe over - tb-append " in` the element" tb-append
                end
            end
        end
    end
end

# Loops whose body takes or leaves cells, of a number of rounds not known: a
# problem when they leave cells and the word's effect says how many, when no
# number of rounds takes what it says, or, without an effect, when a round takes
# cells the word did not put there.
# Nothing is said of a word with loops of both kinds (what one leaves the
# other may take) or one that asks for the depth.
[*, us:UnevenLoops, entry:Entry, ops:LogOp, n:int, ex:PathExit, nex:int, sdep:ptr | needs:int] -> [*]
word uneven-check
    let us:UnevenLoops e ops n ex nex sdep needs in
        us.loops.addr dup UnevenLoop.net@ let first:UnevenLoop net in
            us.n@ for i in
                us.loops.addr i UnevenLoop.[] let l:UnevenLoop in
                    l.net@ 0 < net 0 < != if ret end
                    l.head@ first.head@ < if l first! end
                end
            end
            n for i in ops i LogOp.[] let o:LogOp in o.kind@ 3 == if o.a@ o.n@ "depth" s= if ret end end end end
            first.net@ net!
            sdep first.head@ 8 * + @
            e fx-decl
            fd-hi @ fd-ho @ and let at said in
                said if
                    net 0 < needs fd-in @ <= and if
                        nex for i in
                            us fd-out @ fd-in @ - ex i PathExit.[] PathExit.depth@ - at ops n uneven-fits? if ret end
                        end
                    end
                elif net 0 > at net + 0 >= or if ret end
                ops first.head@ LogOp.[]
                # (a for's place, not its body's first word's)
                first.head@ 0 > if dup LogOp.size - LogOp.kind@ 7 == if LogOp.size - end end
                let o:LogOp in
                    ct-tb-n @ let s in
                        "has a loop at line " tb-append o.line@ tb-dec
                        net 0 < if " that takes " else " that leaves " end tb-append net abs tb-dec
                        net abs 1 == if " cell" else " cells" end tb-append " a round" tb-append
                        ops first.last@ LogOp.[] LogOp.line@ let l in
                            first.last@ 0 > l o.line@ != and if " (one that ends at line " tb-append l tb-dec ")" tb-append end
                        end
                        net 1 == first.last@ 0 > and if
                            first.head@ first.last@ sdep first.head@ 8 * + @ fx-left-at
                            # (one on the loop's own line says nothing new)
                            dup if dup as LogOp LogOp.line@ o.line@ != if " (" tb-append fx-tb-left "it)" tb-append else drop end else drop end
                        end
                        said if
                            ", so what the word leaves depends on how often it runs, but it" tb-append
                            e lw-rec Def.effect@ dup if
                                let f:Effect in
                                    "s effect says " tb-append f.text@ f.text_len@ ef-one-line tb-append
                                    " (`...` in it is any number of cells)" tb-append
                                end
                                e 2 fx-side!
                            else drop ' ' tb-byte fd-x @ if "declares" else "has the effect" end tb-append
                            " [" tb-append fd-in @ tb-dec " in] -> [" tb-append fd-out @ tb-dec " out]" tb-append end
                        else
                            ", which the word did not put there (a word that takes as many cells as a count says has `...` in its effect: [*, ... | int] -> [*])" tb-append
                        end
                        o net uneven-tb-foreach
                        e s tb-take fx-problem
                        e fx-rec let r:FxRec in o.file@ r.file! o.line@ r.line! o.col@ r.col! end
                    end
                end
            end
        end
    end
end

# The cells a match takes (a string is one at compile time).
[*, match:MatchCells | ct:bool] -> [* | cells:int]
word fx-match-cells
    let m:MatchCells ct in m if m.cells@ 2 == ct not and if 2 else 1 end else 1 end end
end

# A match with no clause.
[* | op:LogOp] -> [* | bool]
word fx-match-empty? LogOp.a@ dup if as MatchCells MatchCells.cells@ 0 == else drop 1 end end

# The start of the clause after the one that starts at p, or the match's end (1).
[*, ops:LogOp, n:int | p:int] -> [*, next:int | last:bool]
word fx-clause-next
    let ops n p in
        begin
            p n >= if n 1 ret end
            ops p LogOp.[]
            let o:LogOp in
                o.kind@ 10 == and-if o fx-match-empty? not end if
                    ops n p fx-match-end p!
                elif o.kind@ 11 == p 2 + n < and if
                    p 2 +
                    ops p 1 + LogOp.[] LogOp.a@ ops p 2 + LogOp.[]
                    let done next:LogOp in next.kind@ 6 == next.a@ done == and end
                    ret
                end
            end
            1 p+!
        again
        n 1
    end
end

# Where the match at pc ends: its end's label.
[*, ops:LogOp, n:int | pc:int] -> [* | end:int]
word fx-match-end
    1 +
    let ops n p in
        begin
            ops n p fx-clause-next
            let next last in next p! last if p ret end end
        again
        n
    end
end

# Past an op whose effect nobody knows (at pc) the depths are counted from a start of its own, so that
# the paths from there on can still be compared with each other.
[* | pc:int] -> [* | depth:int]
inline word fx-start 1 + 32 shl end

# The two depths are counted from the same start.
[*, a:int | b:int] -> [* | bool]
word fx-same-start? 0x80000000 + 32 shr swap 0x80000000 + 32 shr == end

# The paths of the ops followed (entry 0: a
# match guard's, its problems not told).
[*, entry:Entry, ops:LogOp | n:int] -> [*, kind:int, net:any | needs:any]
word fx-follow-ops
    let e ops n in
        n 112 * 4608 + fx-room
        e and-if e ct-def? end
        e and-if e fx-varying? end
        let base ct vary in
            # (the work's memory: targets, heads, seen, depths, the paths to
            # follow, list nodes, exits)
            base
            base n 8 * +
            dup n 2 + + 7 + -8 band
            dup n 1 + + 7 + -8 band
            dup n 1 + 8 * +
            dup n 2 + PathLeft.size * +
            dup n 1 + PathNode.size * +
            dup 64 PathExit.size * +
            dup n 1 + PathExit.size * +
            dup KeptQuotes.size +
            dup UnevenLoops.size + 7 + -8 band
            dup n 8 * +
            0
            let tgt heads seen sdep work nodes ex qx qs us:UnevenLoops ents top kept in
                top fx-room-to
                us UnevenLoops.size 0 fill-bytes
                qs 1 ! qs fxq-clear
                # (the let frames' code is followed where some is called)
                ops n calls-code? kept!
                heads n 2 + 0 fill-bytes
                seen n 1 + 0 fill-bytes
                # (the words' entries, for the checks that go through the ops after this)
                ents n 8 * 0 fill-bytes
                # (where each branch goes)
                ops n tgt top fx-targets
                0
                let i in
                    while i n < do
                        ops i LogOp.[] LogOp.kind@
                        let k in
                            k 7 == if heads i 1 + + 1 u8! end
                            k is? [4 | 5] if
                                tgt i 8 * + @
                                let t in
                                    t and-if t 1 - i <= end if heads t 1 - + 1 u8! end
                                end
                            end
                        end
                        1 i+!
                    end
                end
                0 1 0
                let nex nk need in
                    # (unknown: the first op, in the order they stand, whose effect nobody knows)
                    0 0 0 0 0 0 0 0 0 n
                    let nw note gave nn from nq mind loose lost unknown in
                        work 0 PathLeft.pc! work 0 PathLeft.depth! work 0 PathLeft.open! work 0 PathLeft.frames! 1 nw!
                        while nw 0 > gave not and do
                            -1 nw+!
                            work nw PathLeft.[] dup PathLeft.pc@ over PathLeft.depth@ rot dup PathLeft.open@ swap PathLeft.frames@
                            let pc depth lists frames in
                                qs fxq-clear
                                kept pc 0 == and e 0 != and if e qs kept-inputs end
                                begin
                                    # (the lowest depth a path reaches, for --emit-effects)
                                    depth mind < if depth mind! end
                                    pc n >= if depth 0 fx-same-start? if depth pc ex &nex fx-exit end break end
                                    seen pc + u8@ if
                                        sdep pc 8 * + @ depth != if
                                            vary if pc 1 + gave! break end
                                            # (past something of unknown effect on one of them: nobody can tell)
                                            depth sdep pc 8 * + @ fx-same-start? not if break end
                                            heads pc + u8@ if
                                                us pc depth sdep pc 8 * + @ - from uneven-add
                                                break
                                            end
                                            note 0 == if
                                                ct-tb-n @
                                                let s in
                                                    depth 0 fx-same-start? if
                                                        "leaves the stack " tb-append sdep pc 8 * + @ tb-sdec " on one path and " tb-append
                                                        depth tb-sdec " on another where they meet (" tb-append
                                                    else
                                                        "leaves " tb-append depth sdep pc 8 * + @ - dup 0 < if neg end dup tb-dec " cell" tb-append 1 != if 's' tb-byte end
                                                        " more on one path than on another where they meet (" tb-append
                                                    end
                                                    ops pc n fx-where tb-append ")" tb-append
                                                    s tb-take note!
                                                end
                                            end
                                        end
                                        break
                                    end
                                    seen pc + 1 u8!
                                    sdep pc 8 * + depth !
                                    heads pc + u8@ if qs fxq-clear end
                                    ops pc LogOp.[]
                                    let o:LogOp in
                                        o.kind@
                                        let k in
                                            k is? [1 | 12 | 16] if
                                                qs depth 0 fxq! 1 depth+! 1 pc+! continue
                                            end
                                            k 3 != if qs fxq-clear end
                                            # (a $( )'s code in a quotation: its value taken
                                            # at its end, for the quotation)
                                            k 0 == if o.a@ o.n@ unquote-mark else 0 end
                                            dup 1 == if drop 1 pc+! continue end
                                            2 == if -1 depth+! 1 pc+! continue end
                                            k 2 == if ct if 1 else 2 end depth+! 1 pc+! continue end
                                            k 13 == if
                                                nodes nn PathNode.[] dup depth PathNode.depth! lists PathNode.next!
                                                nodes nn PathNode.[] lists! 1 nn+!
                                                1 pc+! continue
                                            end
                                            k 14 == if
                                                lists if lists PathNode.depth@ 1 + depth! lists PathNode.next@ lists! end
                                                1 pc+! continue
                                            end
                                            k 3 == if
                                                o.a@ o.n@
                                                let a an in
                                                    a u8@ '`' == if qs depth 0 fxq! 1 depth+! 1 pc+! continue end
                                                    a an fx-entry dup ents pc 8 * + swap ! let ce in
                                                    # (who asks for the depth after that sets it right itself)
                                                    lost if a an "depth" s= if lost gave! break end end
                                                    ce if ce Entry.flags@ 0x800000000 band 0 != else a an ct-noret-name? end if break end
                                                    an 8 >= and-if a 8 "__local_" s= end if
                                                        kept if ops pc n frames qs depth kept-local else qs depth 0 fxq! end
                                                        1 depth+! 1 pc+! continue
                                                    end
                                                    an 6 >= and-if a 6 "__let_" s= end if
                                                        kept if
                                                            a an "__let_leave" s= if
                                                                frames if frames KeptFrame.outer@ frames! end
                                                            elif an 12 > and-if a 12 "__let_enter_" s= end if
                                                                KeptFrame.size fx-room dup KeptFrame.size + fx-room-to let fr:KeptFrame in
                                                                    fr KeptFrame.size 0 fill-bytes
                                                                    frames fr.outer!  fr frames!
                                                                end
                                                            end
                                                        end
                                                        1 pc+! continue
                                                    end
                                                    a an "syscall" s= if
                                                        qs fxq-clear
                                                        pc 1 >= if o 48 - else 0 end pc 2 >= if o 96 - else 0 end 0 0
                                                        let b1:LogOp b2:LogOp known argc in
                                                            pc 3 >= and-if
                                                                b1.kind@ 3 == and-if b1.a@ b1.n@ "_linux_swap" s= end
                                                                b2.kind@ 1 == and
                                                            end
                                                            if
                                                                b2.a@ argc! 1 known!
                                                            elif pc 2 >= and-if b1.kind@ is? [1 | 2] b2.kind@ 1 == and end if
                                                                b2.a@ argc! 1 known!
                                                            end
                                                            known not if
                                                                ct e 0 == or vary or if pc 1 + gave! break end
                                                                lost 0 == if pc 1 + lost! end pc unknown min unknown! qs fxq-clear pc fx-start depth! 1 pc+! continue
                                                            end
                                                            argc 2 + depth &nk &need fx-reach
                                                            depth argc 1 + - depth!
                                                        end
                                                        1 pc+! continue
                                                    end
                                                    ce and-if ce Entry.kind@ 7 == end and-if ce Entry.body@ ExternSig.variadic@ end if
                                                        qs fxq-clear
                                                        pc 1 >= if o 48 - else 0 end
                                                        let b1:LogOp in
                                                            b1 and-if b1.kind@ 1 == end not if
                                                                ct e 0 == or vary or if pc 1 + gave! break end
                                                                lost 0 == if pc 1 + lost! end pc unknown min unknown! qs fxq-clear pc fx-start depth! 1 pc+! continue
                                                            end
                                                            a an fx-effect-of drop
                                                            let ek enet eneeds in
                                                                eneeds b1.a@ + 1 +
                                                                let takes in
                                                                    takes depth &nk &need fx-reach
                                                                    depth enet + eneeds + takes - depth!
                                                                end
                                                            end
                                                        end
                                                        1 pc+! continue
                                                    end
                                                    # (a qcall of a quotation whose word is known:
                                                    # the quotation taken, then that word's effect)
                                                    o op-known 2dup "qcall" s= rot rot "call" s= kept and or if qs depth 1 - fxq@ else 0 end
                                                    # (code of a known effect; no register body trusts what
                                                    # a type says)
                                                    dup 1 band if
                                                        1 - as CodeEffect CodeEffect.sig@ dup Sig.ins@ 0xffffffff band swap Sig.outs@
                                                        let cin cout in
                                                            fx-td @ if fx-td @ 1 - 8 * fx-taint + 1 ! end
                                                            cin 1 + depth &nk &need fx-reach
                                                            qs depth cin 1 + cout cin - 1 - fxq-used
                                                            depth cout + cin - 1 - depth!
                                                        end
                                                        1 pc+! continue
                                                    end
                                                    dup if
                                                        dup Entry.name@ swap Entry.name_len@ fx-effect-of
                                                        let ek enet eneeds etaint in
                                                            qs fxq-clear
                                                            ek 0 == if
                                                                ct e 0 == or vary or if pc 1 + gave! break end
                                                                lost 0 == if pc 1 + lost! end pc unknown min unknown! qs fxq-clear pc fx-start depth! 1 pc+! continue
                                                            end
                                                            etaint if fx-td @ 1 - 8 * fx-taint + 1 ! end
                                                            ek 2 == if break end
                                                            eneeds dup 0 >= if 1 + end depth &nk &need fx-reach
                                                            enet 1 - depth+!
                                                        end
                                                        1 pc+! continue
                                                    end
                                                    drop
                                                    fv-n @ if o e ce fv-op else 0 end
                                                    dup if
                                                        # (a call with a literal format: what the format takes)
                                                        a an fv-effect
                                                        let fin fout in
                                                            qs fxq-clear
                                                            fin depth &nk &need fx-reach
                                                            depth fout + fin - depth!
                                                        end
                                                        1 pc+! continue
                                                    end
                                                    drop
                                                    # (a string given to a word that works on its
                                                    # cells counts as two there, and any value may
                                                    # be one: not followed; nor one that says it
                                                    # varies)
                                                    ct if a an ct-takes-str? or-if ce dup if fx-varying? end end if pc 1 + gave! break end end
                                                    ops pc o op-known fxq-made
                                                    # (the `@` of a let local: kept-local has put its code there)
                                                    kept pc 1 >= and and-if
                                                        a an "@" s= and-if o LogOp.size - let p:LogOp in p.kind@ 3 == and-if p.n@ 8 > and-if p.a@ 8 "__local_" s= end end end end
                                                    end if 1 else qs a an depth fxq-step end
                                                    a an ce fx-effect-from
                                                    let mk moved ek enet eneeds etaint in
                                                        # (values and a flag, or the flag alone, and a
                                                        # branch right after it: each goes its way)
                                                        ek 0 == ce 0 != and ct not and and-if pc 1 + n < and-if ops pc 1 + LogOp.[] LogOp.kind@ 4 == tgt pc 1 + 8 * + @ 0 != and end end if
                                                            ce fx-two-ways let most in
                                                                most if
                                                                    qs fxq-clear
                                                                    fx-in @ depth &nk &need fx-reach
                                                                    depth fx-in @ - most + 1 - depth!
                                                                    seen pc + 1 + 1 u8!
                                                                    sdep pc 1 + 8 * + depth 1 + !
                                                                    work nw PathLeft.[] dup tgt pc 1 + 8 * + @ 1 - PathLeft.pc! dup depth most - 1 + PathLeft.depth! dup lists PathLeft.open! frames PathLeft.frames!
                                                                    1 nw+!
                                                                    2 pc+! continue
                                                                end
                                                            end
                                                        end
                                                        # (-W memory: what its effect says, or what it was
                                                        # found to do)
                                                        ek 0 == mz-on @ 0 != and ct not and e 0 != and if
                                                            ce mz-effect let known fin fout in
                                                                known if
                                                                    1 loose!
                                                                    qs fxq-clear
                                                                    known 2 == if break end
                                                                    fin depth &nk &need fx-reach
                                                                    depth fout + fin - depth!
                                                                    1 pc+! continue
                                                                end
                                                            end
                                                        end
                                                        ek 0 == if
                                                            ct e 0 == or vary or if pc 1 + gave! break end
                                                            lost 0 == if pc 1 + lost! end pc unknown min unknown! qs fxq-clear pc fx-start depth! 1 pc+! continue
                                                        end
                                                        etaint if fx-td @ 1 - 8 * fx-taint + 1 ! end
                                                        ek 2 == if break end
                                                        eneeds depth &nk &need fx-reach
                                                        moved not if qs depth eneeds enet fxq-used end
                                                        enet depth+!
                                                        mk kept if drop ce kept-result dup not if drop mk end end
                                                        dup if qs depth 1 - rot fxq! else drop end
                                                    end
                                                    end
                                                    1 pc+! continue
                                                end
                                            end
                                            k 4 == if
                                                1 depth &nk &need fx-reach
                                                -1 depth+!
                                                tgt pc 8 * + @
                                                pc and-if o 48 - @ 1 == end
                                                let t cst in
                                                    cst and-if o LogOp.size - LogOp.a@ 0 != end if
                                                        1 pc+!
                                                    elif cst if
                                                        t 0 == if pc 1 + gave! break end
                                                        t 1 - pc!
                                                    else
                                                        t if
                                                            work nw PathLeft.[] dup t 1 - PathLeft.pc! dup depth PathLeft.depth! dup lists PathLeft.open! frames PathLeft.frames!
                                                            1 nw+!
                                                        end
                                                        1 pc+!
                                                    end
                                                end
                                                continue
                                            end
                                            k is? [7 | 8] if
                                                k 7 == if 1 depth &nk &need fx-reach -1 depth+! end
                                                tgt pc 8 * + @
                                                let t in
                                                    # (a for whose body leaves another depth: after a
                                                    # known number of rounds the depth is known, else
                                                    # it is taken as after none)
                                                    k 8 == t 0 != and and-if seen t + u8@ end if
                                                        sdep t 8 * + @
                                                        let start in
                                                            depth start fx-same-start? not if
                                                                lost 0 == if pc 1 + lost! end pc unknown min unknown!
                                                                pc fx-start depth!
                                                            elif depth start != if
                                                                ops t 1 - rounds-known
                                                                let count known in
                                                                    known if
                                                                        count 0 <= if break end
                                                                        us.counted@ not if t us.over.head! depth start - us.over.net! pc us.over.last! end
                                                                        1 us.counted!
                                                                        start depth start - count * + depth!
                                                                        depth 0 < if 0 depth &nk &need fx-reach end
                                                                    else
                                                                        vary if pc 1 + gave! break end
                                                                        us t depth start - pc uneven-add
                                                                        start depth!
                                                                    end
                                                                end
                                                            end
                                                        end
                                                        0 t!
                                                    end
                                                    k 7 == if ops pc rounds-known if 0 > if 0 t! end else drop end end
                                                    t if
                                                        work nw PathLeft.[] dup t PathLeft.pc! dup depth PathLeft.depth! dup lists PathLeft.open! frames PathLeft.frames!
                                                        1 nw+!
                                                    end
                                                end
                                                1 pc+! continue
                                            end
                                            k 5 == if
                                                tgt pc 8 * + @
                                                let t in
                                                    t 0 == if pc 1 + gave! break end
                                                    pc from!
                                                    t 1 - pc!
                                                end
                                                continue
                                            end
                                            # (what is under an error's zeros is counted from the word's start)
                                            k 17 == k 9 == or and-if depth 0 fx-same-start? not end if break end
                                            k 17 == if
                                                e o err-exits o.a@ ErrorExit.[] depth &nk &need fx-err-exit depth!
                                                1 pc+! continue
                                            end
                                            k 9 == if
                                                # (an error's: checked against the word's
                                                # returns, see fx-qrets)
                                                o.a@ 1 == e 0 != and if
                                                    # (each op is gone through once: at most n)
                                                    qx nq PathExit.[] dup depth PathExit.depth! pc PathExit.pc! 1 nq+!
                                                else
                                                    depth pc ex &nex fx-exit
                                                end
                                                break
                                            end
                                            k 10 == if
                                                ct not e 0 != and o.a@ 0 != and if e o.a@ fx-guards end
                                                # (the value gone, each clause is a way on; past all
                                                # of them too when there is no default and the values
                                                # are no enum's: enum.sl sees to its members)
                                                o.a@ ct fx-match-cells
                                                let cells in cells depth &nk &need fx-reach depth cells - depth! end
                                                o fx-match-empty? if 1 pc+! continue end
                                                pc 1 + 0
                                                let p last in
                                                    begin
                                                        work nw PathLeft.[] dup p PathLeft.pc! dup depth PathLeft.depth! dup lists PathLeft.open! frames PathLeft.frames!
                                                        1 nw+!
                                                        ops n p fx-clause-next last! p!
                                                        last if break end
                                                    again
                                                    # (a value that is no member's still goes past: the
                                                    # effect is not exact, no register body may trust it)
                                                    o.n@ 2 == fx-td @ 0 > and if fx-td @ 1 - 8 * fx-taint + 1 ! end
                                                    o.n@ 1 != if break end
                                                    p pc!
                                                end
                                                continue
                                            end
                                            1 pc+!
                                        end
                                    end
                                again
                            end
                        end
                        gave note or us.n@ or us.counted@ or if n unknown! end
                        gave not if lost gave! end
                        loose if
                            gave note or us.n@ or us.counted@ or nex 1 > or fv-seeing @ or not if
                                1 mz-only!
                                e ops n sdep seen tgt heads nex if ex @ else 0 end mind 0 need - min ents kw-ents! kd-walk
                                0 mz-only!
                            end
                            gave not if -1 gave! end
                        end
                        gave if e ops n gave 1 - e 0 != ct not and fv-seeing @ not and kx-on @ not and err-exits-lost end
                        nq gave not and us.n@ 0 == and if e ops n qx nq nex 1 == if ex @ 1 else 0 0 end fx-qrets end
                        # (the kinds, with what the paths say of each op)
                        # (or, of a definition with a %v, all there are)
                        fv-seeing @ if
                            gave ct or e 0 == or or-if e fv-pending? not end
                        else
                            gave note or us.n@ or us.counted@ or ct or nex 1 > or e 0 == or kd-off @ cp-n @ 0 == and mz-on @ 0 == and or
                        end not if
                            e ops n sdep seen tgt heads nex if ex @ else 0 end mind 0 need - min ents kw-ents! kd-walk
                        else
                            mz-on @ e 0 != and ct not and fv-seeing @ not and if
                                e ops n tgt us.n@ us.counted@ or gave mz-not-walked
                                may-on @ if may-not-walked end
                            end
                            gave us.n@ or us.counted@ or ct not and e 0 != and kd-off @ fv-seeing @ or not and
                        if
                            e ops n
                            unknown n < kx-on @ not and if
                                e ops n sdep seen tgt heads 0 mind 0 need - min unknown ents kw-ents! kd-walk-start
                            else 0 end
                            kw-beside
                        end end
                        base fx-room-to
                        ops fx-lt-ops! tgt fx-lt-tgt! seen fx-lt-seen! sdep fx-lt-sdep! n fx-lt-n! nex if ex @ else 0 end fx-lt-end!
                        e if e fx-rec 0 mind - FxRec.drops! end
                        gave if
                            # (where two paths meet that are both known, what was found is certain)
                            note 0 != lost 0 != and e 0 != and if e note fx-problem end
                            0 0 -1 ret
                        end
                        us.n@ if
                            # (compile-time code without a comment: a string is one
                            # value there, or two cells for a word that runs in a
                            # program too)
                            e and-if e fx-decl ct not fd-hi @ fd-ho @ and or end if
                                note if e note fx-problem else us e ops n ex nex sdep nk if need else -1 end uneven-check end
                            end
                            note not e 0 != and ct not and fv-seeing @ not and if us e ops n 0 uneven-main end
                            # (what the first round takes is known)
                            note 0 == e 0 != and ct not and nk need 0 > and and if us e ops n seen sdep need fx-empty end
                            0 0 -1 ret
                        end
                        us.counted@ note not and nex 1 == and e 0 != and ct not and fv-seeing @ not and if us e ops n ex PathExit.depth@ uneven-main end
                        us.counted@ ct and if e and-if e fx-decl fd-hi @ fd-ho @ and end not if 0 0 -1 ret end end
                        note 0 == nex 1 > and vary not and if
                            # (sorted by depth)
                            1
                            let i in
                                while i nex < do
                                    i
                                    let j in
                                        while j 0 > and-if ex j 1 - PathExit.[] PathExit.depth@ ex j PathExit.[] PathExit.depth@ > end do
                                            ex j PathExit.[] ex j 1 - PathExit.[]
                                            let x:PathExit y:PathExit in
                                                x.depth@ x.pc@ y.depth@ y.pc@
                                                let xd xp yd yp in
                                                    yd x.depth! yp x.pc! xd y.depth! xp y.pc!
                                                end
                                            end
                                            -1 j+!
                                        end
                                    end
                                    1 i+!
                                end
                            end
                            ct-tb-n @
                            let s in
                                "returns with different stack effects: " tb-append
                                0
                                let i in
                                    while i nex < do
                                        i if ", " tb-append end
                                        ex i PathExit.[] PathExit.depth@ tb-sdec " (at " tb-append
                                        ops ex i PathExit.[] PathExit.pc@ n fx-where tb-append ")" tb-append
                                        1 i+!
                                    end
                                end
                                s tb-take note!
                            end
                        end
                        note if e if e note fx-problem end 0 0 -1 ret end
                        e and-if nk need 0 > and end if 0 as UnevenLoops e ops n seen sdep need fx-empty end
                        nex 0 == if 2 0 -1 ret end
                        nex 1 == if
                            e if
                                e ex @ nk if need else -1 end fx-compare
                                # (a `q( )`: where the last cell it leaves is from)
                                e fx-rec let r:FxRec in
                                    r.note@ 0 == e Entry.name@ e Entry.name_len@ "quot_" index_of 0 >= and if
                                        0 n ex @ 1 - fx-left-at dup if let o:LogOp in o.line@ r.line! end else drop end
                                    end
                                end
                            end
                            0 fx-lt-ops!
                            1 ex @ nk if need else -1 end ret
                        end
                        0 0 -1
                    end
                end
            end
        end
    end
end

# The program evaluates text: that may put values on the stack.
[*] -> [* | bool]
word fx-evals?
    "eval-ok?" find-name if 1 ret end
    nwords @ for i in
        dict i Entry.[]
        let e:Entry in
            e.kind@ 7 == if e.name@ e.name_len@ "eval" contains? if 1 ret end end
        end
    end
    0
end

# An op the call check knows the depth after: a literal, a call of a known effect.
[* | op:LogOp] -> [* | bool]
word fx-call-checked?
    let o:LogOp in
        o.kind@
        match
            [1 | 2 | 12 | 16] => 1
            [3] => o.a@ o.n@ fx-entry dup if callee-effect nip nip else drop o.a@ o.n@ builtin-effect nip nip end
            [_] => 0
        end
    end
end

# Where the op takes what is not there: its place, or the word's that it calls, when that
# is another file's and has no effect (a script's code outside of words, in a main that a
# library writes around it).
[* | op:LogOp] -> [*, file:File, line:int | column:int]
word fx-taken-at
    let o:LogOp in
        o.kind@ 3 == and-if o.a@ o.n@ fx-entry end if
            o.a@ o.n@ fx-entry let w:Entry in
                w lw-rec Def.effect@ 0 == if
                    w def-place let f:File line col in
                        line 0 > f o.file@ != and and-if f own-file? end if f line col ret end
                    end
                end
            end
        end
        o.file@ o.line@ o.col@
    end
end

# A main without an effect that takes cells: the stack is empty when
# the program starts.  A call that takes them before the first branch is the
# call check's to tell.
# (us: the loops that change the depth, 0 when there are none: what one leaves the op may take)
[*, us:UnevenLoops, entry:Entry, ops:LogOp, n:int, seen:ptr, sdep:ptr | need:int] -> [*]
word fx-empty
    let us:UnevenLoops e:Entry ops n seen sdep need in
        e.name@ e.name_len@ "main" s= e ct-def? not and if fx-evals? if ret end else ret end
        e fx-decl
        fd-hi @ fd-ho @ and if ret end
        # (the first op that goes below the start; the last when none is seen to)
        0 1
        let at plain in
            while at 1 + n < and-if seen at 1 + + u8@ if sdep at 1 + 8 * + @ 0 >= else 1 end end do
                ops at LogOp.[] fx-call-checked? not if 0 plain! end
                1 at+!
            end
            us if us.n@ for i in us.loops.addr i UnevenLoop.[] let l:UnevenLoop in l.net@ 0 > l.head@ at <= and if ret end end end end
            ops at LogOp.[]
            let o:LogOp in
                plain o fx-call-checked? and if ret end
                # (a compile-time word: an error of its own)
                o.kind@ 3 == if o.a@ o.n@ fx-entry 0 == if o.a@ o.n@ ct-effect nip nip if ret end end end
                o fx-taken-at
                ct-tb-n @
                let f:File line col s in
                    "takes " tb-append need tb-dec need 1 == if " cell" else " cells" end tb-append
                    " that nothing has put there: the stack is empty when the program starts" tb-append
                    # (`10 for let i in`: only the let's own ops between the two)
                    o nr-token "in" s= at 0 > and and-if at begin 1 - dup 0 <= or-if dup ops swap LogOp.[] LogOp.kind@ 3 != end if break end again ops swap 0 max LogOp.[] LogOp.kind@ 7 == end if
                        "; a `for` names its counter itself: `10 for i in ... end`" tb-append
                    end
                    o nr-token let t tn in
                        # (a struct's braces stand right after its name)
                        tn 0 > and-if t tn + u8@ '{' == end if
                            "; `" tb-append t tn tb-append "{ ... }` writes into the memory before it: `" tb-append t tn tb-append ".size alloc " tb-append t tn tb-append "{ ... }`" tb-append
                        end
                    end
                    o.kind@ 7 == if "; the count stands before the `for`: `10 for i in ... end`" tb-append end
                    f line fx-tb-own drop
                    e s tb-take fx-problem
                    e fx-rec let r:FxRec in f r.file! line r.line! col r.col! 3 r.side! end
                end
            end
        end
    end
end

# A return with an error at that depth: the word's effect says how many zeros go under
# it.  The depth after it.  (Without an effect the stack stays as it is, and has to be
# as at the word's other returns, see fx-qrets.)
[*, entry:Entry, op:LogOp, x:ErrorExit, depth:int, nk:any | need:any] -> [* | depth:int]
word fx-err-exit
    let e o x:ErrorExit depth nk need in
        1 x.known! 0 x.drop! 0 x.zeros!
        1 depth nk need fx-reach
        e if e fx-decl fd-hi @ fd-ho @ and fd-out @ 0 > and else 0 end not if depth ret end
        x.entry@ e == kx-on @ not and if e o err-exit-place end
        fd-in @ depth + dup 1 < if drop depth ret end
        let all in
            all depth nk need fx-reach
            all 1 - x.drop! fd-out @ 1 - x.zeros!
        end
        fd-out @ fd-in @ -
    end
end

# The word returns with an error, and its effect has another type last: told.
[*, entry:Entry | op:LogOp] -> [*]
word err-exit-place
    let e o in
        e kf-of let s:Sig in
            s 100 < if ret end
            s s.ins@ 0xffffffff band s.outs@ + 1 - kf-cell let c:SigCell in
                c.kind@ 0 == or-if c.kind@ err-kind? end if ret end
                ct-tb-n @ let t in
                    "[emission-early-return-depth] '" tb-append e Entry.name@ e Entry.name_len@ fx-source-name tb-append
                    "' returns with an error here, but leaves " tb-append c kw-tb-item
                    " last: what a word that can fail leaves last is the error, `-> [*, VALUES | err:Err]`" tb-append
                    o t tb-take err-exit-problem
                end
            end
        end
    end
end

# The word could not be followed past the op `at`: how many cells lie under the errors
# it returns with is not known, which is told of a word with code (not for the compile
# time, which finds it as it runs).  A definition that names a word there is none of has
# that error instead.
[*, entry:Entry, ops:LogOp, n:int, at:int | tell:bool] -> [*]
word err-exits-lost
    let e ops n at tell in
        tell and-if e fv-unknown end if 0 tell! end
        n for i in
            ops i LogOp.[] let o:LogOp in
                o.kind@ 17 != if continue end
                err-exits o.a@ ErrorExit.[] 0 ErrorExit.known!
                tell if
                    0 tell!
                    ct-tb-n @ let s in
                        "[emission-early-return-depth] '" tb-append e Entry.name@ e Entry.name_len@ fx-source-name tb-append
                        "' returns with an error here, but how many cells lie under it is not known" tb-append
                        ops at LogOp.[] let c:LogOp in
                            c.kind@ 3 == if
                                ": the effect of `" tb-append c.a@ c.n@ fx-source-name tb-append "` on line " tb-append c.line@ tb-dec " is not known" tb-append
                                c op-known "call" s= if " (`p:ptr(int -> int)` says what the code at p does)" tb-append
                                elif c op-known "qcall" s= if " (`q:(int -> int)` says what the quotation does)" tb-append end
                            end
                        end
                        o s tb-take err-exit-problem
                    end
                end
            end
        end
    end
end

# An error at the word's return with an error.
[*, op:LogOp | text:ptr] -> [*]
word err-exit-problem
    let o:LogOp s in
        dg-col o.col@ ! dg-len 8 ! dg-line o.line@ !
        s str-text 0 0 o.file@ o.line@ dg-error 2drop
        dg-col 0 ! dg-len 0 !
    end
end

# The word's returns with an error (nq of them at qx: their depths and places): each must
# return with the stack as its returns do, its declared effect's depth (or
# its other returns' when it declares none).
[*, entry:Entry, ops:LogOp, n:int, qx:PathExit, nq:int, end-depth:any | end-known:int] -> [*]
word fx-qrets
    let e ops n qx nq ed ek in
        e fx-decl
        fd-hi @ fd-ho @ and if fd-out @ fd-in @ - 1 else ed ek end
        let want known in
            known not if ret end
            nq for
                qx r@ 1 - PathExit.[]
                let q:PathExit in
                    q.depth@ want != if
                        ops q.pc@ LogOp.[]
                        let o:LogOp in
                            ct-tb-n @
                            let s in
                                fd-hi @ fd-ho @ and if
                                    "[emission-early-return-depth] '" tb-append e Entry.name@ e Entry.name_len@ fx-source-name tb-append
                                    "' returns with an error here, but its effect says it leaves nothing: what a word that can fail leaves last is the error, `-> [* | err:Err]`" tb-append
                                else
                                    "[emission-early-return-depth] the return with an error in '" tb-append e Entry.name@ e Entry.name_len@ fx-source-name tb-append
                                    "' returns with the stack at " tb-append q.depth@ tb-sdec
                                    " from the word's start, its other returns at " tb-append want tb-sdec
                                    ": with its effect above it, the word returns zeros under the error, whatever lies there" tb-append
                                end
                                o s tb-take err-exit-problem
                            end
                        end
                    end
                end
            end
        end
    end
end

# A runtime match's when guards: each gets a copy of the
# value (one cell, two for a string) and must leave one flag.
[*, entry:Entry | match:MatchCells] -> [*]
word fx-guards
    let e m:MatchCells in
        m.cells@ 2 == if 2 else 1 end
        let cells in
            m.first@
            let g:MatchGuard in
                while g do
                    g.ops@ g.ops_end@
                    let gs ge in
                        ge gs > if
                            0 lg-buf gs + ge gs - LogOp.size / fx-follow-ops
                            let k net needs in
                                k 1 == net 1 cells - != and if
                                    ct-tb-n @
                                    let s in
                                        "has a match guard (line " tb-append lg-buf gs + LogOp.line@ tb-dec
                                        ") that changes the stack by " tb-append net tb-sdec
                                        ": it gets a copy of the value (" tb-append cells tb-dec
                                        cells 1 != if " cells" else " cell" end tb-append
                                        ") and must leave one flag (a change of " tb-append 1 cells - tb-sdec ")" tb-append
                                        e s tb-take fx-problem
                                    end
                                end
                            end
                        end
                    end
                    g.next@ g!
                end
            end
        end
    end
end


# Each definition selected followed.
[*] -> [*]
word fx-follow-all
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.name@ e Entry.name_len@ find-name e == if
                    e lw-rec Def.logged@ e Entry.flags@ 16 band or if
                        e Entry.name@ e Entry.name_len@ fx-effect-of drop drop drop drop
                    end
                end
            end
            1 i+!
        end
    end
end

# --emit-types: the definitions gone through again with the kinds found, those
# that are sure first.
[*] -> [*]
word kx-rounds
    kx-tab nwords @ 8 * halloc dup nwords @ 8 * 0 fill-bytes !
    kx-sigs
    3 kx-level!
    1 kx-on!
    9 for i in
        fx-room-reset fx-td 0 !
        fx-tab nwords @ FxRec.size * 0 fill-bytes
        kx-round-start
        fx-follow-all
        i 5 >= if 5 i - else 3 i - 1 max end kx-level!
        kx-apply
        kx-sigs
    end
    0 kx-on!
end

# The tables of the walk, with nothing found yet.
[*] -> [*]
word fx-begin
    kw-begin mz-begin may-begin
    fx-room-reset fx-td 0 !
    fx-tab nwords @ FxRec.size * 0 fill-bytes
end

# The check, on the definitions selected, in the order they were
# made; its problems told, in the order of their names.
[*] -> [*]
word fx-analyse
    opt-nofx @ if err-exits-ready ret end
    fx-begin
    fx-follow-all
    opt-eff @ 4 == if kx-rounds ret end
    dfr-check-bodies
    "warning: '" 48 "warning-stack-effect" fx-report
    sf-types-known
    ef-types-known
    kw-report
    mz-report-all
end

global err-exits-ok             # of so many it was found

# What the error returns do to the stack found, where no check has: of the words
# compiled last.
[*] -> [*]
word err-exits-ready
    err-exits-ok @ err-exits-n @ >= if ret end
    fx-begin
    err-exits-ok @ 1 max let i in
        while i err-exits-n @ < do
            err-exits i ErrorExit.[] let x:ErrorExit in
                1 i+!
                x.known@ if continue end
                x.entry@ dup Entry.name@ over Entry.name_len@ rot fx-effect-from 2drop 2drop
            end
        end
    end
    err-exits-n @ err-exits-ok!
end

# The cells the definition takes and leaves, as fx-analyse found them
# (-1 taken: it did not find them; -1 left: it does not return).
[* | entry:Entry] -> [*, cells:int | left:int]
word fx-found
    fx-rec
    let r:FxRec in
        r.known@ if r.kind@ else 0 end
        let k in
            k 0 == if -1 -1 ret end
            # (the cells it reads, or those it drops, or below the lowest
            # depth it reaches)
            r.needs@ 0 max r.drops@ max
            k 2 == if -1 ret end
            0 r.net@ - max
            dup r.net@ +
        end
    end
end

# Its line of --emit-effects: the name, the cells it takes and leaves (?
# when the check did not find them; noreturn for leaves when it does not
# return), its file and line, and `commented` when it has an effect
# above it.
[* | entry:Entry] -> [*]
word fx-emit-one
    dup fx-found ct-tb-n @
    let e cells out s in
        e Entry.name@ e Entry.name_len@ fx-source-name tb-append
        cells 0 < if
            " ? ?" tb-append
        else
            ' ' tb-byte cells tb-dec
            out 0 < if " noreturn" else ' ' tb-byte out tb-dec "" end tb-append
        end
        e lw-rec
        let lr:Def in
            ' ' tb-byte
            lr.file@ if lr.file@ file-abs-path str-text tb-append else '-' tb-byte end
            ':' tb-byte lr.line@ tb-dec
        end
        e fx-read fx-ok @ if " commented" tb-append end
        '\n' tb-byte
        1 ct-tb s + ct-tb-n @ s - write-all
        ct-tb-n s !
    end
end

# --emit-effects: the effect the stack check found for each definition
# it followed (fx-analyse's), in the order they were made, on stdout.
[*] -> [*]
word fx-emit-effects
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.name@ e Entry.name_len@ find-name e == if
                    e lw-rec Def.logged@ e Entry.flags@ 16 band or if e fx-emit-one end
                end
            end
            1 i+!
        end
    end
end

# ---- The return stack check (--check-rstack) -------------------------------
# Each word's return stack depth followed on its ops (>r, r>, rdrop, for
# counters, let frames, and the words it calls, each with its own net
# effect); a word must return with the depth it started with on every path.  A
# word that uses jmp, or calls one whose effect is not known (a stack switch),
# is not checked.

# What the word does against what its R: effect (fx-rok and the rest) says:
# a note (0: none).
[*, net:int | need:int] -> [* | note:StrRec|0]
word rs-compare
    let got nd in
        fx-rok @ fx-rkn @ not and if 0 ret end
        fx-rok @ if fx-rout @ fx-rin @ - else 0 end
        fx-rok @ if fx-rin @ else 0 end
        let net rin in
            ct-tb-n @
            let s in
                got net != if
                    fx-rok @ not if
                        got 0 > if
                            "leaves " tb-append got tb-dec " extra cell" tb-append got plural-s tb-append " on the return stack" tb-append
                        else
                            "removes " tb-append 0 got - tb-dec " cell" tb-append 0 got - plural-s tb-append " of its caller's from the return stack" tb-append
                        end
                    else
                        "has the effect R: [" tb-append fx-rin @ tb-dec " in] -> [" tb-append fx-rout @ tb-dec
                        " out] (net " tb-append net tb-sdec ") but its net effect on the return stack is " tb-append
                        got tb-sdec
                    end
                    s tb-take ret
                end
                nd rin > if
                    "reaches " tb-append nd tb-dec " cell" tb-append nd 1 != if "s" tb-append end
                    fx-rok @ not if
                        " of its caller's return stack, but its effect has no R:" tb-append
                    else
                        " of its caller's return stack, but its R: effect takes " tb-append rin tb-dec
                    end
                    s tb-take ret
                end
                0
            end
        end
    end
end

# A compile-time built-in's return stack effect: >r, r>, r@, rdrop, rswap
# (rpick: its cell's, its literal counted in rs-follow), the others none.
[* | id:int] -> [*, net:int | need:int]
word rs-builtin
    match
        [12] => 1 0
        [13] => -1 1
        [14] => 0 1
        [15] => -1 1
        [16] => 0 1
        [17] => 0 2
        [_] => 0 0
    end
end

# How many cells of its caller's return stack the word reaches (after
# rs-effect-from).
[*, addr:ptr, n:int | entry:Entry] -> [* | need:int]
word rs-need-of
    dup if rs-rec RsRec.needs@ nip nip ret end
    drop ct-builtin-id rs-builtin nip
end

# A word's net return stack effect (-1000000000 not known,
# -999999999 it does not return).
[*, addr:ptr | n:int] -> [* | cells:any]
word rs-effect-of 2dup fx-entry rs-effect-from end

# The same with the word's entry found already (0: there is none).
[*, addr:ptr, n:int | entry:Entry] -> [* | cells:any]
word rs-effect-from
    let a n e in
        e 0 == if
            a n ct-builtin-id dup if rs-builtin drop ret end drop
            a n "CT" s= if 0 else -1000000000 end ret
        end
        e Entry.kind@ 7 == if 0 ret end
        e rs-rec
        let r:RsRec in
            r.known@ if r.net@ ret end
            r.busy@ if 0 ret end
            # (`R: ?`: not known, so the paths calling it are not checked
            # on)
            e rq-word? if -1000000000 r.net! 1 r.known! -1000000000 ret end
            e Entry.flags@ 16 band if
                e Entry.asmtext@ str-text rs-asm-effect
                e fx-rdecl
                let got nd in
                    # (an R: effect it declares is taken over its code's)
                    fx-rok @ fx-rkn @ and rs-raw @ not and if
                        -1000000000 got!
                    end
                    got -1000000000 == if
                        # (a stack switch: its effect says, when it has an R: effect)
                        fx-rok @ fx-rkn @ and if
                            fx-rin @ r.needs! fx-rout @ fx-rin @ -
                        else got end
                    else
                        got nd rs-compare
                        let note in
                            note if note r.note! end
                            note fx-rok @ fx-rkn @ and and rs-raw @ not and if
                                fx-rin @ r.needs! fx-rout @ fx-rin @ -
                            else
                                nd r.needs! got
                            end
                        end
                    end
                end
            else
                e lw-rec Def.logged@ if
                    1 r.busy!
                    e rs-follow
                    0 r.busy!
                else 0 end
            end
            dup r.net! 1 r.known!
        end
    end
end

# Its paths followed.
[* | entry:Entry] -> [* | cells:any]
word rs-follow
    dup lw-rec
    let e lr:Def in
        lr.ops@ lr.ops_end@ over - LogOp.size /
        dup 104 * 4608 + fx-room
        let ops n base in
            base
            base n 8 * +
            dup n 2 + + 7 + -8 band
            dup n 1 + + 7 + -8 band
            dup n 1 + 8 * +
            dup n 2 + 2 * PathLeft.size * +
            dup n 1 + PathNode.size * +
            dup 64 PathExit.size * +
            let tgt heads seen sdep work nodes ex top in
                top fx-room-to
                heads n 2 + 0 fill-bytes
                seen n 1 + 0 fill-bytes
                ops n tgt top fx-targets
                0
                let i in
                    while i n < do
                        ops i LogOp.[] LogOp.kind@
                        let k in
                            k 7 == if heads i 1 + + 1 u8! end
                            k is? [4 | 5] if
                                tgt i 8 * + @
                                let t in
                                    t and-if t 1 - i <= end if heads t 1 - + 1 u8! end
                                end
                            end
                        end
                        1 i+!
                    end
                end
                0
                let nex in
                    0 0 0 0 0 0
                    let nw note result done nn nd in
                        work 0 PathLeft.pc! work 0 PathLeft.depth! work 0 PathLeft.open! 1 nw!
                        while nw 0 > done not and do
                            -1 nw+!
                            work nw PathLeft.[] dup PathLeft.pc@ over PathLeft.depth@ rot PathLeft.open@
                            let pc depth frames in
                                begin
                                    pc n >= if depth pc ex &nex fx-exit break end
                                    seen pc + u8@ if
                                        sdep pc 8 * + @ depth != if
                                            heads pc + u8@ if
                                                rs-raw @ if -1000000000 else 0 end result! 1 done! 0 note! break
                                            end
                                            note 0 == if
                                                ct-tb-n @
                                                let s in
                                                    "has " tb-append sdep pc 8 * + @ tb-dec " of its cells on the return stack on one path and " tb-append
                                                    depth tb-dec " on another where they meet" tb-append
                                                    " (a loop or branch pushes or pops without undoing it)" tb-append
                                                    s tb-take note!
                                                end
                                            end
                                        end
                                        break
                                    end
                                    seen pc + 1 u8!
                                    sdep pc 8 * + depth !
                                    ops pc LogOp.[]
                                    let o:LogOp in
                                        o.kind@
                                        let k in
                                            k 3 == if
                                                o.a@ o.n@
                                                let a an in
                                                    a u8@ '`' == if 1 pc+! continue end
                                                    a an fx-entry let ce in
                                                    ce if ce Entry.flags@ 0x800000000 band 0 != else a an ct-noret-name? end if break end
                                                    an 12 > and-if a 12 "__let_enter_" s= end if
                                                        a 12 + an 12 - fx-num drop drop drop
                                                        let cells in
                                                            nodes nn PathNode.[] dup depth PathNode.depth! frames PathNode.next!
                                                            nodes nn PathNode.[] frames! 1 nn+!
                                                            cells 1 + depth+!
                                                        end
                                                        1 pc+! continue
                                                    end
                                                    a an "__let_leave" s= if
                                                        frames if frames PathNode.depth@ depth! frames PathNode.next@ frames! end
                                                        1 pc+! continue
                                                    end
                                                    an 8 >= and-if a 8 "__local_" s= end if 1 pc+! continue end
                                                    a an ce rs-effect-from
                                                    pc 0 > if
                                                        ops pc 1 - LogOp.[] dup LogOp.kind@ 1 == over LogOp.n@ 0 == and if LogOp.a@ else drop -1 end
                                                    else -1 end
                                                    let ef lv in
                                                        # (`2 rpick`: an effect counted by the data
                                                        # stack's top input, a literal here)
                                                        lv 0 >= lv 1048576 < and and-if
                                                            ce dup if fx-rdecl fx-rbt @ else
                                                                # (the built-in rpick: [*, n ... | x])
                                                                drop a an ct-builtin-id 16 == dup if fx-rin 1 ! fx-rout 1 ! end
                                                            end
                                                        end
                                                        if
                                                            fx-rout @ fx-rin @ - ef!
                                                            fx-rin @ lv + depth - dup nd > if nd! else drop end
                                                        else
                                                            ef -1000000000 == if ef result! 1 done! break end
                                                            a an ce rs-need-of depth - dup nd > if nd! else drop end
                                                        end
                                                        ef -999999999 == if break end
                                                        ef depth+!
                                                    end
                                                    end
                                                    1 pc+! continue
                                                end
                                            end
                                            k is? [7 | 8] if
                                                tgt pc 8 * + @
                                                let t in
                                                    t if
                                                        work nw PathLeft.[] dup t PathLeft.pc! dup depth PathLeft.depth! frames PathLeft.open!
                                                        1 nw+!
                                                    end
                                                end
                                                k 7 == if 1 depth+! else -1 depth+! end
                                                1 pc+! continue
                                            end
                                            k 15 == if -1 depth+! 1 pc+! continue end
                                            k 4 == if
                                                tgt pc 8 * + @
                                                let t in
                                                    t if
                                                        work nw PathLeft.[] dup t 1 - PathLeft.pc! dup depth PathLeft.depth! frames PathLeft.open!
                                                        1 nw+!
                                                    end
                                                end
                                                1 pc+! continue
                                            end
                                            k 5 == if
                                                tgt pc 8 * + @
                                                let t in
                                                    t 0 == if -1000000000 result! 1 done! break end
                                                    t 1 - pc!
                                                end
                                                continue
                                            end
                                            k 9 == if depth pc ex &nex fx-exit break end
                                            1 pc+!
                                        end
                                    end
                                again
                            end
                        end
                        base fx-room-to
                        e fx-rdecl
                        # (its own R: effect again: following a word not seen yet
                        # read the callee's)
                        e fx-rdecl
                        done if
                            # (followed no further: its effect says)
                            result -1000000000 == fx-rok @ fx-rkn @ and and if
                                e rs-rec fx-rin @ RsRec.needs! fx-rout @ fx-rin @ - ret
                            end
                            e rs-rec nd RsRec.needs!
                            result ret
                        end
                        begin
                            note 0 == nex 1 > and if
                                1
                                let i in
                                    while i nex < do
                                        i
                                        let j in
                                            while j 0 > and-if ex j 1 - PathExit.[] PathExit.depth@ ex j PathExit.[] PathExit.depth@ > end do
                                                ex j PathExit.[] ex j 1 - PathExit.[]
                                                let x:PathExit y:PathExit in
                                                    x.depth@ x.pc@ y.depth@ y.pc@
                                                    let xd xp yd yp in
                                                        yd x.depth! yp x.pc! xd y.depth! xp y.pc!
                                                    end
                                                end
                                                -1 j+!
                                            end
                                        end
                                        1 i+!
                                    end
                                end
                                ct-tb-n @
                                let s in
                                    "returns with different return stack depths on different paths: " tb-append
                                    0
                                    let i in
                                        while i nex < do
                                            i if ", " tb-append end
                                            ex i PathExit.[] PathExit.depth@ tb-sdec " cells" tb-append
                                            ex i PathExit.[] PathExit.pc@ n < if " (at a ret)" else " (at its end)" end tb-append
                                            1 i+!
                                        end
                                    end
                                    s tb-take note!
                                end
                            elif note 0 == if
                                nex if ex @ elif fx-rok @ fx-rkn @ and if fx-rout @ fx-rin @ - else 0 end
                                nd rs-compare note!
                            end
                            break
                        again
                        note rs-raw @ and if e rs-rec nd RsRec.needs! -1000000000 ret end
                        note if
                            # (reported here; its callers are not: they take what its
                            # effect says)
                            e rs-rec note RsRec.note!
                            fx-rok @ fx-rkn @ and if
                                e rs-rec fx-rin @ RsRec.needs! fx-rout @ fx-rin @ - ret
                            end
                            e rs-rec 0 RsRec.needs! 0 ret
                        end
                        e rs-rec nd RsRec.needs!
                        nex 0 == if -999999999 ret end
                        ex @
                        1
                        let m i in
                            while i nex < do
                                ex i PathExit.[] PathExit.depth@ m < if ex i PathExit.[] PathExit.depth@ m! end
                                1 i+!
                            end
                            m
                        end
                    end
                end
            end
        end
    end
end

# The check (--check-rstack), on the definitions selected, its problems
# told in the order of their names.
[*] -> [*]
word rstack-check
    opt-rs @ not if ret end
    fx-room-reset
    fx-tab nwords @ FxRec.size * 0 fill-bytes
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.name@ e Entry.name_len@ find-name e == if
                    e Entry.flags@ 16 band or-if e lw-rec Def.logged@ end if
                        e Entry.name@ e Entry.name_len@ rs-effect-of drop
                    end
                end
            end
            1 i+!
        end
    end
    "warning: '" 24 "warning-return-stack" fx-report
end

global fx-told           # the first definition problems are told of (`l2 live`: the text's own)

# The program's own word that a library's definition calls in the place of the
# library's (0: none).
[* | entry:Entry] -> [* | own:Entry|0]
word fx-replaced
    lw-rec let r:Def in
        r.file@ and-if r.file@ own-file? not end not if 0 ret end
        r.ops@ r.ops_end@ let p:LogOp end_ in
            while p end_ < do
                p.kind@ 3 == if
                    p.a@ p.n@ fx-entry let w:Entry in
                        w and-if w.before@ 0 != end and-if w lw-rec Def.file@ dup if own-file? end end if w ret end
                    end
                end
                LogOp.size p+!
            end
        end
    end
    0
end

# What is wrong in the library's words that call the program's own word in the
# place of theirs: told once, with the first of them (in their names' order), at
# that word.
[*, first:Entry, own:Entry | note-offset:int] -> [*]
word fx-tell-replaced
    ct-tb-n @ 0 0 let first:Entry own:Entry off s second:Entry more in
        nwords @ for i in
            dict i Entry.[] let e:Entry in
                e first != and-if e fx-rec off + @ end and-if e fx-replaced own == end if
                    e.name@ e.name_len@ first.name@ first.name_len@ strcmp 0 < if ret end
                    second not if e second! else 1 more+! end
                end
            end
        end
        "warning: '" tb-append own.name@ own.name_len@ tb-append
        "' takes the place of the library's word in the whole program, and does something else to the stack: '" tb-append
        first.name@ first.name_len@ tb-append "'" tb-append
        second if more if ", '" else " and '" end tb-append second.name@ second.name_len@ tb-append "'" tb-append end
        more if " and " tb-append more tb-dec " more" tb-append end
        second if " go" else " goes" end tb-append " wrong with it\n" tb-append
        "give it another name, or put it between `private` and `end`: then only this file sees it" help+
        "warning-stack-effect" ct-tb s + ct-tb-n @ s - own lw-rec let r:Def in r.file@ r.line@ r lw-col end chk-notice
        ct-tb-n s !
    end
end

# The definitions with a note (at that
# offset of their fx-tab record), in the order of their names, each
# "PREFIXNAME' NOTE" (a warning of that code, at the definition).
[*, prefix-addr:ptr, prefix-n:int, note-offset:int, code-addr:ptr | code-n:int] -> [*]
word fx-report
    let pa pn off ca cn in
        0
        let last in
            begin
                0
                let best in
                    fx-told @
                    let i in
                        while i nwords @ < do
                            dict i Entry.[]
                            let e:Entry in
                                e fx-rec off + @ and-if e.name@ e.name_len@ "__l2s_top_" starts? not end if
                                    last if e Entry.name@ e Entry.name_len@ last Entry.name@ last Entry.name_len@ strcmp 0 < not
                                        e Entry.name@ e Entry.name_len@ last Entry.name@ last Entry.name_len@ s= not and else 1 end
                                    best if e Entry.name@ e Entry.name_len@ best Entry.name@ best Entry.name_len@ strcmp 0 < else 1 end and if
                                        e best!
                                    end
                                end
                            end
                            1 i+!
                        end
                    end
                    best 0 == if break end
                    best fx-replaced dup if best swap off fx-tell-replaced best last! continue end drop
                    ct-tb-n @
                    let s in
                        pa pn tb-append best Entry.name@ best Entry.name_len@ tb-append "' " tb-append
                        best fx-rec off + @ str-text tb-append best xi-def-tb "\n" tb-append
                        best lw-rec Def.effect@ if
                            best ct-tb s + pn 1 - + ct-tb-n @ s - pn - ct-str str-text best fx-rec FxRec.side@ ef-wrong
                            ct-tb-n s ! best last! continue
                        end
                        # (a main that takes what is not there always fails: an error)
                        opt-werror @ best fx-rec FxRec.side@ 3 == if opt-werror 1 ! end
                        ca cn ct-tb s + ct-tb-n @ s -
                        best fx-rec FxRec.line@ if best fx-rec let r:FxRec in r.file@ r.line@ r.col@ end else best def-place end
                        chk-notice
                        opt-werror swap !
                        ct-tb-n s !
                    end
                    best last!
                end
            again
        end
    end
end
