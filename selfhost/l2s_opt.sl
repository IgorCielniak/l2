# Of l2s.sl, the compiler, which imports this file in its place: the optimizer, copies
# for quotations, hot words, dead code.

# ---- The optimizer: passes over the ops
#
# On the definitions the program reaches, before their code is written,
# in this order: constant for loops of up to 8 rounds unrolled, the peephole
# rules (shuffles that cancel or merge, identities of a literal and a word, a
# flag of `if ... else 0 end` branched on, code after a jump), integers folded
# through stdlib :asm operations, then the peephole and the folding again
# while they change the body (8 rounds at most).  L2_OPT_DISABLE names rules
# to leave out.

[*] -> [* | p:ptr:rax]
inline :asm rc-nm { lea rax, [rel l2s_vars + 0x20f8] } ;       # the names the rules name (id -> addr, length)
[*] -> [* | p:ptr:rax]
inline :asm rc-pp { lea rax, [rel l2s_vars + 0x2100] } ;       # the word rule of a pair of names' ids
[*] -> [* | p:ptr:rax]
inline :asm rc-rules { lea rax, [rel l2s_vars + 0x2108] } ;    # the word rules (PairRule)
[*] -> [* | p:ptr:rax]
inline :asm rc-lrules { lea rax, [rel l2s_vars + 0x2110] } ;   # the literal rules (PairRule), how many:
[*] -> [* | p:ptr:rax]
inline :asm rc-nlr { lea rax, [rel l2s_vars + 0x2118] } ;
[*] -> [* | p:ptr:rax]
inline :asm rc-use { lea rax, [rel l2s_vars + 0x2120] } ;      # each name's word, when a rewrite may put it in
[*] -> [* | p:ptr:rax]
inline :asm rc-ob { lea rax, [rel l2s_vars + 0x2128] } ;       # the ops a pass makes: address,
[*] -> [* | p:ptr:rax]
inline :asm rc-on { lea rax, [rel l2s_vars + 0x2130] } ;       # count, capacity
[*] -> [* | p:ptr:rax]
inline :asm rc-ocap { lea rax, [rel l2s_vars + 0x2138] } ;
[*] -> [* | p:ptr:rax]
inline :asm rc-wp { lea rax, [rel l2s_vars + 0x2140] } ;       # the ops a pass reads: address,
[*] -> [* | p:ptr:rax]
inline :asm rc-wn { lea rax, [rel l2s_vars + 0x2148] } ;       # count, capacity
[*] -> [* | p:ptr:rax]
inline :asm rc-wcap { lea rax, [rel l2s_vars + 0x2150] } ;
[*] -> [* | p:ptr:rax]
inline :asm rc-unr { lea rax, [rel l2s_vars + 0x2158] } ;      # loops unrolled so far
[*] -> [* | p:ptr:rax]
inline :asm rc-lsfx { lea rax, [rel l2s_vars + 0x2160] } ;     # a label of an unrolled copy: the label it copies
[*] -> [* | p:ptr:rax]
inline :asm rc-lcap { lea rax, [rel l2s_vars + 0x2168] } ;     # and the copy (by label, CopyLabel), capacity
[*] -> [* | p:ptr:rax]
inline :asm rc-off3 { lea rax, [rel l2s_vars + 0x2170] } ;     # the other rules off (bits: 1 rot rot rot,
# 2 lit dup, 4 lit drop, 8 lit lit 2drop, 16 lit lit swap, 32 2^n *, 64
# dead ops after jump, 128 and-branch)
[*] -> [* | p:ptr:rax]
inline :asm rc-chg { lea rax, [rel l2s_vars + 0x2178] } ;      # a pass changed the body

# The names: an id each, from 1.
[*] -> [*, ptr | int]
word rc-names
    "dup drop swap over nip 2dup 2drop 2swap rot -rot inc dec neg bitnot bnot abs tuck + * == != band bor bxor and or min max - / % shl shr not sar >r r> r@ rdrop rswap rpick 2>r 2r> 2rdrop rover jmp call ret < <= > >= "
end

global rc-nameh     # the names by rc-name-hash: 256 cells, the id of the first of
                    # each (0: none), then by id its text and the next one's id

# Of a name of 1 byte or more.
[*, addr:ptr | n:int] -> [* | h:int]
word rc-name-hash
    let a n in a u8@ 5 * a n 1 - + u8@ 3 * + a n 1 shr + u8@ + n 7 * + 255 band end
end

# rc-nameh made.
[*] -> [*]
word rc-names-index
    256 32 * zero-pages
    rc-names 1
    let t:ptr s l id in
        while l 0 > do
            0
            let k in
                while s k + u8@ ' ' != do 1 k+! end
                t 2048 + id 24 * +
                let r in
                    r s ! r 8 + k !
                    # (the first of a name given twice is its id)
                    s k rc-name-hash 8 * t +
                    let c in
                        begin
                            c @ 0 == if c id ! break end
                            t 2048 + c @ 24 * + 16 + c!
                        again
                    end
                end
                k 1 + s+! l k - 1 - l! 1 id+!
            end
        end
        t rc-nameh!
    end
end

# id, or 0.
[*, addr:ptr | n:int] -> [* | id:int]
word rc-name-id
    rc-nameh @ 0 == if rc-names-index end
    let a n in
        n 0 <= if 0 ret end
        rc-nameh @ a n rc-name-hash 8 * + @
        while dup do
            dup 24 * 2048 + rc-nameh @ +
            let r in
                r @ r 8 + @ a n s= if ret end
                drop r 16 + @
            end
        end
    end
end

# L2_OPT_DISABLE names the rule.
[*, addr:ptr | n:int] -> [* | bool]
word rc-rule-off?
    "L2_OPT_DISABLE" env-value
    let a n v in
        v 0 == if 0 ret end
        v dup strlen
        let p len in
            begin
                0
                let k in
                    while k len < and-if p k + u8@ ',' != end do 1 k+! end
                    p k trim-blanks a n s= if 1 ret end
                    k len >= if 0 ret end
                    k 1 + p+! len k - 1 - len!
                end
            again
        end
    end
end

# A rule's names (ids) and replacement (ids, or
# 1000 plus an integer), off when L2_OPT_DISABLE names it.
[*, rec:PairRule, w1:int, w2:int, r1:int | r2:int] -> [*]
word rc-rule-set
    let r:PairRule w1 w2 r1 r2 in
        w1 r.first! w2 r.second! r1 r.out1! r2 r.out2!
    end
end

# The name's text.
[* | id:int] -> [*, addr:ptr | n:int]
word rc-nm-text rc-nm @ swap Text.[] dup Text.at@ swap Text.len@ end

# A word rule (eq: it has a replacement).
[*, w1a:ptr, w1n:int, w2a:ptr, w2n:int, r1:int, r2:int | eq:bool] -> [*]
word rc-wrule
    let w1a w1n w2a w2n r1 r2 eq in
        rc-rules @ rc-nlr @ PairRule.[]
        let r:PairRule in
            r w1a w1n rc-name-id w2a w2n rc-name-id r1 r2 rc-rule-set
            eq r.whole!
            ct-tb-n @
            let s in
                w1a w1n tb-append ' ' tb-byte w2a w2n tb-append
                ct-tb s + ct-tb-n @ s - rc-rule-off? r.off!
                ct-tb-n s !
            end
            rc-pp @ r.first@ 64 * r.second@ + + rc-nlr @ 1 + u8!
        end
        rc-nlr rc-nlr @ 1 + !
    end
end

# A replacement word's id.
[*, addr:ptr | n:int] -> [* | id:int]
word rw rc-name-id end

global rc-lrw       # the words of the literal rules (a bit each, by id modulo 64)

# A literal rule.
[*, k:int, addr:ptr, n:int, r1:int | r2:int] -> [*]
word rc-lrule
    let k wa wn r1 r2 in
        rc-lrules @ rc-nlr @ PairRule.[]
        let r:PairRule in
            r k wa wn rc-name-id dup 63 band 1 swap shl rc-lrw @ bor rc-lrw! r1 r2 rc-rule-set
            ct-tb-n @
            let s in
                k tb-dec ' ' tb-byte wa wn tb-append
                ct-tb s + ct-tb-n @ s - rc-rule-off? r.off!
                ct-tb-n s !
            end
        end
        rc-nlr rc-nlr @ 1 + !
    end
end


# The real path of the file (its links followed, as realpath gives it),
# in ct-tb's room past ct-tb-n (used before ct-tb grows again); n' 0 when
# it cannot be opened.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word real-path-of
    ct-tb-n @
    let a n s in
        a n tb-append 0 tb-byte
        ct-tb s + 0x200000 0 syscall.open
        let fd in
            ct-tb-n s !
            fd 0 < if 0 0 ret end
            "/proc/self/fd/" tb-append fd tb-dec 0 tb-byte
            ct-tb s + ct-tb s + 8192 + 4096 syscall.readlink
            fd syscall.close drop
            ct-tb-n s !
            dup 0 > if ct-tb s + 8192 + swap else drop 0 0 end
        end
    end
end

# The file (a files entry; 0: none, a built-in's) is in the stdlib's
# directory (the second import directory, its real path) (the optimizer's
# rules take only the stdlib's words for what they mean).
[* | file:File] -> [* | bool]
word file-stdlib?
    dup 0 == if drop 1 ret end
    dup std-cache 8 + @ == if drop std-cache 16 + @ ret end
    let f:File in
        std-cache @ 0 == if
            1 incs entry dup Text.at@ swap Text.len@ real-path-of
            let a n in
                ct-tb-n @
                let s in
                    a n tb-append n 0 > if '/' tb-byte end
                    # (kept: not in compile-time memory, which an eval that fails gives back)
                    ct-tb s + ct-tb-n @ s -
                    let pa pn in
                        StrRec.size pn + 1 + halloc
                        dup pn StrRec.len! dup StrRec.size + pa pn memmove
                        std-cache swap !
                    end
                    ct-tb-n s !
                end
            end
        end
        f.path@ f.path_len@ real-path-of
        std-cache @ str-text
        let a n sa sn in
            sn 0 > n sn > and and-if a sn sa sn s= end
            std-cache 8 + f ! std-cache 16 + over !
        end
    end
end

# The rules, each name's word (when usable), the rules turned off.
[*] -> [*]
word rc-opt-init
    rc-nm @ if ret end
    rc-nm 64 Text.size * halloc !
    rc-nm @ 64 Text.size * 0 fill-bytes
    rc-names 1
    let s l i in
        while l 0 > do
            0
            let k in
                while s k + u8@ ' ' != do 1 k+! end
                rc-nm @ i Text.[] dup s Text.at! k Text.len!
                k 1 + s+! l k - 1 - l! 1 i+!
            end
        end
    end
    rc-use 64 8 * halloc !
    rc-use @ 64 8 * 0 fill-bytes
    1
    let i in
        while i 64 < do
            rc-nm @ i Text.[] Text.at@ if
                i rc-nm-text find-name
                let e in
                    # (the stdlib's: file-stdlib?)
                    e and-if e Entry.flags@ 4 band 0 == e Entry.kind@ 6 != and end
                    and-if e lw-rec Def.file@ file-stdlib? end if
                        rc-use @ i 8 * + e !
                    end
                end
            end
            1 i+!
        end
    end
    rc-pp 64 64 * halloc !
    rc-pp @ 64 64 * 0 fill-bytes
    rc-rules 40 PairRule.size * halloc !
    rc-nlr 0 !
    "dup" "drop" 0 0 0 rc-wrule "swap" "swap" 0 0 0 rc-wrule "over" "drop" 0 0 0 rc-wrule
    "dup" "nip" 0 0 0 rc-wrule "2dup" "2drop" 0 0 0 rc-wrule "2swap" "2swap" 0 0 0 rc-wrule
    "rot" "-rot" 0 0 0 rc-wrule "-rot" "rot" 0 0 0 rc-wrule
    "drop" "drop" "2drop" rw 0 1 rc-wrule "over" "over" "2dup" rw 0 1 rc-wrule
    "inc" "dec" 0 0 0 rc-wrule "dec" "inc" 0 0 0 rc-wrule "neg" "neg" 0 0 0 rc-wrule
    "bitnot" "bitnot" 0 0 0 rc-wrule "bnot" "bnot" 0 0 0 rc-wrule "abs" "abs" "abs" rw 0 1 rc-wrule
    "swap" "drop" "nip" rw 0 1 rc-wrule "swap" "over" "tuck" rw 0 1 rc-wrule "swap" "nip" "drop" rw 0 1 rc-wrule
    "nip" "drop" "2drop" rw 0 1 rc-wrule "tuck" "drop" "swap" rw 0 1 rc-wrule
    "swap" "+" "+" rw 0 1 rc-wrule "swap" "*" "*" rw 0 1 rc-wrule "swap" "==" "==" rw 0 1 rc-wrule
    "swap" "!=" "!=" rw 0 1 rc-wrule "swap" "band" "band" rw 0 1 rc-wrule "swap" "bor" "bor" rw 0 1 rc-wrule
    "swap" "bxor" "bxor" rw 0 1 rc-wrule "swap" "and" "and" rw 0 1 rc-wrule "swap" "or" "or" rw 0 1 rc-wrule
    "swap" "min" "min" rw 0 1 rc-wrule "swap" "max" "max" rw 0 1 rc-wrule
    "dup" "bor" 0 0 0 rc-wrule "dup" "band" 0 0 0 rc-wrule
    "dup" "bxor" "drop" rw 1000 1 rc-wrule "dup" "==" "drop" rw 1001 1 rc-wrule "dup" "-" "drop" rw 1000 1 rc-wrule
    rc-lrules 24 PairRule.size * halloc !
    rc-nlr 0 !
    0 "+" 0 0 rc-lrule 0 "-" 0 0 rc-lrule 1 "*" 0 0 rc-lrule 1 "/" 0 0 rc-lrule
    0 "*" "drop" rw 1000 rc-lrule -1 "*" "neg" rw 0 rc-lrule
    0 "band" "drop" rw 1000 rc-lrule -1 "band" 0 0 rc-lrule
    -1 "bor" "drop" rw 999 rc-lrule 0 "bor" 0 0 rc-lrule
    0 "bxor" 0 0 rc-lrule
    1 "%" "drop" rw 1000 rc-lrule
    0 "==" "not" rw 0 rc-lrule
    0 "shl" 0 0 rc-lrule 0 "shr" 0 0 rc-lrule 0 "sar" 0 0 rc-lrule
    1 "+" "inc" rw 0 rc-lrule -1 "+" "dec" rw 0 rc-lrule 1 "-" "dec" rw 0 rc-lrule -1 "-" "inc" rw 0 rc-lrule
    0
    "rot rot rot" rc-rule-off? if 1 bor end
    "lit dup" rc-rule-off? if 2 bor end
    "lit drop" rc-rule-off? if 4 bor end
    "lit lit 2drop" rc-rule-off? if 8 bor end
    "lit lit swap" rc-rule-off? if 16 bor end
    "2^n *" rc-rule-off? if 32 bor end
    "dead ops after jump" rc-rule-off? if 64 bor end
    "and-branch" rc-rule-off? if 128 bor end
    rc-off3 swap !
end

# That rule is on.
[* | bit:int] -> [* | bool]
word rc-on3? rc-off3 @ band 0 == end

# Room in it for entry i.
[* | i:int] -> [*]
word rc-irec-room
    1024 + rc-icap @ 2 * max
    let c in
        rc-info rc-info @ c 8 * hrealloc !
        rc-info @ rc-icap @ 8 * + c rc-icap @ - 8 * 0 fill-bytes
        rc-icap c !
    end
end

# Its record in the table of what each word's body is.
[* | entry:Entry] -> [* | rec:ptr]
inline word rc-irec
    dict - Entry.size /
    dup rc-icap @ >= if dup rc-irec-room end
    8 * rc-info @ +
end

# Its name's id (0: none the rules name).
[* | entry:Entry] -> [* | id:int]
word rc-enid
    dup rc-irec
    let e:Entry r in
        r @ 4 band not if
            # (a word of a rule's name that is not the stdlib's: none of
            # the rules is its)
            e.name@ e.name_len@ rc-name-id
            dup if e lw-rec Def.file@ file-stdlib? not if drop 0 end end
            r r @ rot 8 shl bor 4 bor !
        end
        r @ 8 shr 255 band
    end
end

# entry, or 0: the word an op 7 calls, found once.
[* | op:CodeOp] -> [* | entry:Entry]
word rc-res
    dup CodeOp.z@ dup 62 shr 1 == if nip 0x7fffffffffff band ret end
    drop
    dup rc-callee
    let o:CodeOp e in
        e 0x4000000000000000 bor o.z!
        e
    end
end

# Op i of the ops a pass reads.
[* | i:int] -> [* | op:CodeOp]
word rc-op rc-wp @ swap CodeOp.[] end

# Op i's name's id when it calls a word (else 0); a name no word has
# (a stack word without the stdlib) is the rules' too.
[* | i:int] -> [* | id:int]
word rc-ni
    dup rc-wn @ >= if drop 0 ret end
    rc-op dup CodeOp.kind@ 7 != if drop 0 ret end
    # (found once: in the call's z, above the entry's address)
    dup CodeOp.z@ 48 shr dup 0x100 band if nip 255 band ret end drop
    dup rc-res
    let o:CodeOp e in
        e if e rc-enid dup 0x100 bor 48 shl o.z@ bor o.z! ret end
        o.x@ o.y@ rc-name-id
    end
end

global rc-kept      # the ops read from here on are not copied yet (rc-skip)

# No ops made yet.
[*] -> [*]
word rc-out-reset
    rc-on 0 ! rc-kept 0 !
    opt-cfg @ if rc-lln 0 ! rc-cpl -1 ! rc-ohw 0 ! end
end

# An op made.
[*, kind:int, a:any, b:int | c:int] -> [*]
word rc-out4
    rc-on @ rc-ocap @ >= if
        rc-ocap rc-ocap @ 2 * 256 max !
        rc-ob rc-ob @ rc-ocap @ CodeOp.size * hrealloc !
        opt-cfg @ if rc-ol rc-ol @ rc-ocap @ 8 * hrealloc ! end
    end
    rc-ob @ rc-on @ CodeOp.[]
    let k a b c p:CodeOp in
        k p.kind! a p.x! b p.y! c p.z!
        opt-cfg @ if
            rc-ol @ rc-on @ 8 * +
            # (an op the pass read, made again: its place; one made in
            # place of ops taken back: the first one's)
            rc-cpl @ dup -1 == if drop p cfg-same-place end
            dup -1 == if
                drop rc-on @ rc-ohw @ < if
                    rc-ol @ rc-on @ 8 * + @
                else
                    rc-wn @ 0 > if rc-lln @ rc-wn @ 1 - min 8 * rc-wl @ + @ else 0 end
                end
            end
            !
            rc-ohw rc-ohw @ rc-on @ 1 + max !
        end
    end
    rc-on rc-on @ 1 + !
end

# A copy of it made.
[* | op:CodeOp] -> [*]
word rc-out
    # (its place, when it is an op read)
    opt-cfg @ if
        dup rc-wp @ - dup 0 >= over rc-wn @ CodeOp.size * < and if
            CodeOp.size / dup 1 + rc-lln swap ! 8 * rc-wl @ + @ rc-cpl swap !
        else drop end
    end
    dup CodeOp.kind@ over CodeOp.x@ 2 pick CodeOp.y@ 3 pick CodeOp.z@ rc-out4 drop
    opt-cfg @ if rc-cpl -1 ! end
end

# The ops read before i that are not copied yet are (they are as they
# were), those from i to j are left out: a pass that changes little copies
# little.
[*, i:int | j:int] -> [*]
word rc-skip
    rc-kept @
    let i j k in
        rc-kept j !
        i k - 0 max
        let n in
            n 0 == if ret end
            while rc-on @ n + rc-ocap @ > do
                rc-ocap rc-ocap @ 2 * 256 max !
                rc-ob rc-ob @ rc-ocap @ CodeOp.size * hrealloc !
                opt-cfg @ if rc-ol rc-ol @ rc-ocap @ 8 * hrealloc ! end
            end
            rc-ob @ rc-on @ CodeOp.[] k rc-op n CodeOp.size * memmove
            opt-cfg @ if
                rc-ol @ rc-on @ 8 * + rc-wl @ k 8 * + n 8 * memmove
                rc-lln i !
                rc-ohw rc-ohw @ rc-on @ n + max !
            end
            rc-on rc-on @ n + !
        end
    end
end

# The rest copied, and rc-turn; nothing when all ops were kept.
[*] -> [*]
word rc-turn-kept
    rc-kept @ 0 == if rc-on @ 0 == if ret end end
    rc-wn @ dup rc-skip
    rc-turn
end

# The ops made next take read op i's place (a rewrite's first op's), until
# rc-at-end.
[* | i:int] -> [*]
word rc-at
    opt-cfg @ if 8 * rc-wl @ + @ rc-cpl swap ! else drop end
end

[*] -> [*]
word rc-at-end opt-cfg @ if rc-cpl -1 ! end end

# A replacement's word (an id) or integer (1000 plus it).
[* | item:int] -> [*]
word rc-out-item
    dup 0 == if drop ret end
    dup 500 > if 1000 - 3 swap 0 0 rc-out4 ret end
    dup rc-nm-text rot rc-use @ swap 8 * + @ 0x4000000000000000 bor
    let a n c in 7 a n c rc-out4 end
end

# The replacement's words are the program's.
[*, r1:int | r2:int] -> [* | bool]
word rc-usable?
    let r1 r2 in
        r1 dup 0 > swap 500 < and if rc-use @ r1 8 * + @ 0 == if 0 ret end end
        r2 dup 0 > swap 500 < and if rc-use @ r2 8 * + @ 0 == if 0 ret end end
        1
    end
end

# The ops made are the ops read next (the buffers swapped).
[*] -> [*]
word rc-turn
    rc-wp @ rc-wcap @
    rc-ob @ rc-wp swap ! rc-on @ rc-wn swap ! rc-ocap @ rc-wcap swap !
    rc-ocap swap ! rc-ob swap !
    rc-on 0 !
    opt-cfg @ if rc-wl @ rc-ol @ rc-wl swap ! rc-ol swap ! end
end

# The peephole's word patterns, while they change the body.
[*] -> [*]
word rc-pp-words
    1
    let changed in
        while changed do
            0 changed!
            rc-out-reset
            0 0 rc-ni
            let i b in
                while i rc-wn @ < do
                    b i 1 + rc-ni b!
                    let a in
                        a 9 == b 9 == and and-if 1 rc-on3? and-if i 2 + rc-ni 9 == end end if
                            i i 3 + rc-skip
                            3 i+! 1 changed! i rc-ni b! continue
                        end
                        a if
                            a 64 * b + rc-pp @ + u8@
                            dup if
                                rc-rules @ swap 1 - PairRule.[]
                                let r:PairRule in
                                    r.off@ not and-if
                                        r.whole@ if r.out1@ r.out2@ rc-usable? else 1 end
                                    end
                                    if
                                        i i 2 + rc-skip
                                        r.whole@ if
                                            i rc-at
                                            r.out1@ rc-out-item r.out2@ rc-out-item
                                            rc-at-end
                                        end
                                        2 i+! 1 changed! i rc-ni b! continue
                                    end
                                end
                            else
                                drop
                            end
                        end
                        1 i+!
                    end
                end
            end
            changed if rc-chg 1 ! end
            rc-turn-kept
        end
    end
end

# rule, or 0: the literal rule of an integer and a word.
[*, k:int | id:int] -> [* | rule:PairRule]
word rc-lrule-of
    let k w in
        rc-lrw @ w 63 band shr 1 band not if 0 ret end
        0
        let i in
            while i rc-nlr @ < do
                rc-lrules @ i PairRule.[]
                let r:PairRule in
                    r.first@ k == r.second@ w == and r.off@ not and if
                        r.out1@ r.out2@ rc-usable? if r ret end
                    end
                end
                1 i+!
            end
        end
        0
    end
end

# The peephole's literal rules, while they change the body.
[*] -> [*]
word rc-pp-lits
    1
    let changed in
        while changed do
            0 changed!
            rc-out-reset
            0
            let i in
                while i rc-wn @ < do
                    i rc-op
                    let o:CodeOp in
                        o.kind@ 3 == i 1 + rc-wn @ < and if
                            i 1 + rc-op
                            let b:CodeOp in
                                i 1 + rc-ni
                                let bn in
                                    bn 1 == 2 rc-on3? and if
                                        i i 2 + rc-skip o rc-out o rc-out 2 i+! 1 changed! continue
                                    end
                                    bn 2 == 4 rc-on3? and if
                                        i i 2 + rc-skip
                                        2 i+! 1 changed! continue
                                    end
                                    b.kind@ 3 == i 2 + rc-wn @ < and if
                                        i 2 + rc-ni
                                        let cn in
                                            cn 7 == 8 rc-on3? and if
                                                i i 3 + rc-skip
                                                3 i+! 1 changed! continue
                                            end
                                            cn 3 == 16 rc-on3? and if
                                                i i 3 + rc-skip b rc-out o rc-out 3 i+! 1 changed! continue
                                            end
                                        end
                                    end
                                    o.z@ 2 != b.kind@ 7 == and bn and if
                                        o.x@ bn rc-lrule-of
                                        dup if
                                            i i 2 + rc-skip i rc-at
                                            dup PairRule.out1@ rc-out-item PairRule.out2@ rc-out-item
                                            rc-at-end
                                            2 i+! 1 changed! continue
                                        end
                                        drop
                                        o.x@
                                        let k in
                                            bn 19 == 32 rc-on3? and k 1 > and and-if k k 1 - band 0 == end
                                            and-if rc-use @ 32 8 * + @ 0 != end
                                            if
                                                0
                                                let bits in
                                                    while 1 bits 1 + shl k <= bits 62 < and do 1 bits+! end
                                                    i i 2 + rc-skip i rc-at
                                                    3 bits 0 0 rc-out4 32 rc-out-item
                                                    rc-at-end
                                                end
                                                2 i+! 1 changed! continue
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        1 i+!
                    end
                end
            end
            changed if rc-chg 1 ! end
            rc-turn-kept
        end
    end
end

# The jumps (and jumps when 0) to it, in the ops a pass reads (rc-wp,
# rc-wn), 2 for more.
[* | label:int:rdx] -> [* | count:int:rax]
:asm rc-refs {
    mov rsi, [rel l2s_vars + 0x2140]
    mov rcx, [rel l2s_vars + 0x2148]
    xor eax, eax
.next:
    test rcx, rcx
    jle .done
    mov r8, [rsi]
    cmp r8, 8
    je .jump
    cmp r8, 9
    jne .skip
.jump:
    cmp [rsi + 8], rdx
    jne .skip
    inc rax
    cmp rax, 2
    je .done
.skip:
    add rsi, 32
    dec rcx
    jmp .next
.done:
} ;

# `branch_zero Lf, c2..., jump Le, Lf, 0, Le:, branch_zero Lx`
# (nothing else reaching Lf or Le) as `branch_zero Lx, c2...,
# branch_zero Lx`: the first such place.
[*] -> [* | bool]
word rc-and-branch
    0
    let j in
        while j 4 + rc-wn @ < do
            j rc-op
            let jo:CodeOp in
                jo.kind@ 9 == if
                    j 1 + rc-op j 2 + rc-op j 3 + rc-op j 4 + rc-op
                    let lf:CodeOp z:CodeOp le:CodeOp t:CodeOp in
                        lf.kind@ 10 == z.kind@ 3 == and z.z@ 2 != and z.x@ 0 == and
                        le.kind@ 10 == and le.x@ jo.x@ == and t.kind@ 8 == and
                        lf.x@ le.x@ != and
                        if
                            j
                            let i in
                                begin
                                    i 0 == if break end
                                    -1 i+!
                                    i rc-op dup CodeOp.kind@ 8 == swap CodeOp.x@ lf.x@ == and if
                                        lf.x@ rc-refs 1 == if le.x@ rc-refs 1 != else 1 end if break end
                                        i rc-op t.x@ CodeOp.x!
                                        jo t CodeOp.size memmove
                                        rc-wp @ j 1 + CodeOp.[] rc-wp @ j 5 + CodeOp.[] rc-wn @ j - 5 - CodeOp.size * memmove
                                        opt-cfg @ if
                                            # (the branch copied keeps its
                                            # place)
                                            rc-wl @ j 8 * + rc-wl @ j 4 + 8 * + @ !
                                            rc-wl @ j 1 + 8 * + rc-wl @ j 5 + 8 * + rc-wn @ j - 5 - 8 * memmove
                                        end
                                        rc-wn rc-wn @ 4 - !
                                        1 ret
                                    end
                                again
                            end
                        end
                    end
                end
            end
            1 j+!
        end
        0
    end
end

# Code after a jump, up to a label (a for loop's start or end kept,
# and the ops whose text the parse wrote).
[*] -> [*]
word rc-dead
    rc-out-reset
    0 0
    let i dead in
        while i rc-wn @ < do
            i rc-op
            let o:CodeOp in
                o.kind@
                let k in
                    dead if
                        k is? [10 | 11 | 12 | 15] k 7 < k 3 != and or if
                            0 dead!
                        else
                            i i 1 + rc-skip
                            rc-chg 1 !
                        end
                    else
                        k 9 == if 1 dead! end
                    end
                end
            end
            1 i+!
        end
    end
    rc-turn-kept
end

# Op i calls the stdlib's word of that name.
[*, i:int, addr:ptr | n:int] -> [* | bool]
word rc-std-call?
    let i a n in
        i rc-wn @ >= if 0 ret end
        i rc-op
        let o:CodeOp in
            o.kind@ 7 != if 0 ret end
            o.x@ o.y@ a n s= not if 0 ret end
            o rc-res dup 0 == if drop 0 ret end
            lw-rec Def.file@ file-stdlib?
        end
    end
end

# Op i is a call of NAME_qb, the static block of the quotation of word NAME
# (or its code, `call w_NAME_qb`, for a name its label writes as it is).
[*, i:int, addr:ptr | n:int] -> [* | bool]
word rc-qb-call?
    let i a n in
        i rc-wn @ >= if 0 ret end
        n 0 == if 0 ret end
        a u8@ is? ['0'..'9'] if 0 ret end
        n for
            a n + r@ - u8@ dup is_alnum? swap '_' == or not if 0 ret end
        end
        i rc-op
        let o:CodeOp in
            o.kind@ 7 == o.y@ n 3 + == and if o.x@ a n memeq o.x@ n + 3 "_qb" s= and ret end
            o.kind@ 0 != o.y@ n 15 + != or if 0 ret end
            o.x@ code +
            let t in
                t 11 "    call w_" s= not if 0 ret end
                t 11 + a n memeq not if 0 ret end
                t 11 + n + 4 "_qb\n" s=
            end
        end
    end
end

# The word of that name is a runtime word a call may name.
[*, addr:ptr | n:int] -> [* | bool]
word rc-qfold-word?
    find-name
    let e in
        e 0 == if 0 ret end
        e Entry.flags@ 5 band if 0 ret end
        e rc-word-kind? e rc-flag-inline? or
    end
end

# The word whose address op i pushes (its name), and the ops that do (0: none).
[* | i:int] -> [*, addr:ptr, n:int | count:int]
word rc-addr-at
    dup rc-op
    let i o:CodeOp in
        o.kind@ 22 != if 0 0 0 ret end
        o.x@ 1 != o.y@ 0 == or if 0 0 0 ret end
        o.y@ str-text i 1 +
        let a n j in
            while j rc-wn @ < and-if j rc-op CodeOp.kind@ 23 != end do 1 j+! end
            j rc-wn @ >= if 0 0 0 ret end
            a n rc-qfold-word? not if 0 0 0 ret end
            a n j 1 + i -
        end
    end
end

# The word the quotation made from op i on runs (its name), and the ops
# that make it (0: none): `&NAME quot`, or a q( ... )'s
# `&NAME NAME_qb _quot_static`.
[* | i:int] -> [*, addr:ptr, n:int | count:int]
word rc-quot-at
    dup rc-op
    let i o:CodeOp in
        o.kind@ 22 != if 0 0 0 ret end
        o.x@ 1 != o.y@ 0 == or if 0 0 0 ret end
        o.y@ str-text i 1 +
        let a n j in
            while j rc-wn @ < and-if j rc-op CodeOp.kind@ 23 != end do 1 j+! end
            j rc-wn @ >= if 0 0 0 ret end
            a n rc-qfold-word? not if 0 0 0 ret end
            j 1 + "quot" rc-std-call? if a n j 2 + i - ret end
            j 1 + a n rc-qb-call? if
                j 2 + "_quot_static" rc-std-call? if a n j 3 + i - ret end
            end
            0 0 0
        end
    end
end

# The call a quotation's call from op i on is (its word's name), and
# the ops it takes (0: none): one of rc-quot-at's, then qcall.
[* | i:int] -> [*, addr:ptr, n:int | count:int]
word rc-qfold-at
    dup rc-quot-at
    let i a n c in
        c if i c + "qcall" rc-std-call? if a n c 1 + ret end end
        0 0 0
    end
end

# A call of a quotation the code makes just before (`q( ... ) qcall`,
# `&NAME quot qcall`): a call of its word.
[*] -> [*]
word rc-qfold
    rc-out-reset
    0
    let i in
        while i rc-wn @ < do
            i rc-qfold-at
            let a n c in
                c if
                    i i c + rc-skip
                    i rc-at 7 a n 0 rc-out4 rc-at-end
                    c i+! rc-chg 1 !
                else
                    1 i+!
                end
            end
        end
    end
    rc-turn-kept
end

# The peephole.
[*] -> [*]
word rc-peephole
    1
    let any in
        while any do
            0 any!
            rc-chg @
            rc-chg 0 !
            rc-inline-ops 0 > if rc-qfold end
            rc-pp-words
            rc-pp-lits
            128 rc-on3? if rc-and-branch if rc-chg 1 ! end end
            64 rc-on3? if rc-dead end
            rc-chg @ any!
            rc-chg @ or rc-chg swap !
        end
    end
end

# The fold op (plus 1) and arity (times 256) of an :asm
# body's key, 0 for none.
[*, addr:ptr | n:int] -> [* | info:int]
word rc-fold-key
    let a n in
        a n "mov rax, [r12]\nadd r12, 8\nadd qword [r12], rax" s= if 513 ret end
        a n "mov rax, [r12]\nadd r12, 8\nsub qword [r12], rax" s= if 514 ret end
        a n "mov rax, [r12]\nadd r12, 8\nimul qword [r12]\nmov [r12], rax" s= if 515 ret end
        a n "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\ncqo\nidiv rbx\nmov [r12], rax" s= if 516 ret end
        a n "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\ncqo\nidiv rbx\nmov [r12], rdx" s= if 517 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsete bl\nmov [r12], rbx" s= if 518 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetne bl\nmov [r12], rbx" s= if 519 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetl bl\nmov [r12], rbx" s= if 520 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetg bl\nmov [r12], rbx" s= if 521 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetle bl\nmov [r12], rbx" s= if 522 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetge bl\nmov [r12], rbx" s= if 523 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ntest rax, rax\nsetnz cl\ntest rbx, rbx\nsetnz dl\nmovzx rcx, cl\nmovzx rdx, dl\nand rcx, rdx\nmov [r12], rcx" s= if 524 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ntest rax, rax\nsetnz cl\ntest rbx, rbx\nsetnz dl\nmovzx rcx, cl\nmovzx rdx, dl\nor rcx, rdx\nmov [r12], rcx" s= if 525 ret end
        a n "mov rax, [r12]\ntest rax, rax\nsetz al\nmovzx rax, al\nmov [r12], rax" s= if 270 ret end
        a n "mov rax, [r12]\nneg rax\nmov [r12], rax" s= if 271 ret end
        a n "mov rax, [r12]\ntest rax, rax\njge .done\nneg rax\n.done:\nmov [r12], rax" s= if 272 ret end
        a n "mov rax, [r12]\nxor rax, 1\nmov [r12], rax" s= if 273 ret end
        a n "mov rax, [r12]\nadd r12, 8\nand qword [r12], rax" s= if 530 ret end
        a n "mov rax, [r12]\nadd r12, 8\nor qword [r12], rax" s= if 531 ret end
        a n "mov rax, [r12]\nadd r12, 8\nxor qword [r12], rax" s= if 532 ret end
        a n "not qword [r12]" s= if 277 ret end
        a n "mov rcx, [r12]\nadd r12, 8\nshl qword [r12], cl" s= if 534 ret end
        a n "mov rcx, [r12]\nadd r12, 8\nsal qword [r12], cl" s= if 534 ret end
        a n "mov rcx, [r12]\nadd r12, 8\nshr qword [r12], cl" s= if 535 ret end
        a n "mov rcx, [r12]\nadd r12, 8\nsar qword [r12], cl" s= if 536 ret end
        a n "mov rcx, [r12]\nadd r12, 8\nrol qword [r12], cl" s= if 537 ret end
        a n "mov rcx, [r12]\nadd r12, 8\nmov rax, [r12]\nrol rax, cl\nmov [r12], rax" s= if 537 ret end
        a n "mov rcx, [r12]\nadd r12, 8\nror qword [r12], cl" s= if 538 ret end
        a n "mov rcx, [r12]\nadd r12, 8\nmov rax, [r12]\nror rax, cl\nmov [r12], rax" s= if 538 ret end
        a n "inc qword [r12]" s= if 283 ret end
        a n "dec qword [r12]" s= if 284 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovg rbx, rax\nmov [r12], rbx" s= if 541 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovl rbx, rax\nmov [r12], rbx" s= if 542 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetb bl\nmov [r12], rbx" s= if 544 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nseta bl\nmov [r12], rbx" s= if 545 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetbe bl\nmov [r12], rbx" s= if 546 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetae bl\nmov [r12], rbx" s= if 547 ret end
        a n "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\nxor edx, edx\ndiv rbx\nmov [r12], rax" s= if 548 ret end
        a n "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\nxor edx, edx\ndiv rbx\nmov [r12], rdx" s= if 549 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmova rbx, rax\nmov [r12], rbx" s= if 550 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\ncmovb rbx, rax\nmov [r12], rbx" s= if 551 ret end
        a n "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\ncmp rcx, rbx\ncmovl rcx, rbx\ncmp rcx, rax\ncmovg rcx, rax\nmov [r12 + 16], rcx\nadd r12, 16" s= if 799 ret end
        0
    end
end


# An :asm body's key, into ct-tb (each line's code up to a ;, its blanks one
# space, no blank line).
[*, addr:ptr | n:int] -> [*]
word rc-body-key
    over +
    let p e in
        while p e < do
            p e line-end
            let q in
                ct-tb-n @ 0 0
                let ls sp sc in
                    p
                    let c in
                        while c q < do
                            c u8@ ';' == if break end
                            c u8@ dup 33 < swap 0 != and c u8@ 0 == or if
                                ct-tb-n @ ls > sp!
                            else
                                sp if ' ' tb-byte end
                                0 sp!
                                c u8@ tb-byte
                            end
                            1 c+!
                        end
                    end
                    ct-tb-n @ ls > if '\n' tb-byte end
                end
                q 1 + p!
            end
        end
    end
end

# Its :asm body's fold op (plus 1) and arity (times 256),
# found once (0: none).
[* | entry:Entry] -> [* | info:int]
word rc-efold
    dup rc-irec
    let e:Entry r in
        r @ 8 band not if
            0
            e.flags@ 16 band e.kind@ 0 == and e.asmtext@ 0 != and e extern? not and if
                drop
                ct-tb-n @
                let s in
                    e.asmtext@ str-text rc-body-key
                    ct-tb-n @ s > if ct-tb ct-tb-n @ 1 - + u8@ '\n' == if ct-tb-n ct-tb-n @ 1 - ! end end
                    ct-tb s + ct-tb-n @ s - rc-fold-key
                    ct-tb-n s !
                end
            end
            16 shl r @ bor 8 bor r swap !
        end
        r @ 16 shr 0xffff band
    end
end

# The fold op (plus 1) and arity (times 256) of the word an op
# 7 calls, 0 for none.
[* | op:CodeOp] -> [* | info:int]
word rc-fold-of
    dup rc-res
    let o:CodeOp e in
        e 0 == if
            o.x@ o.y@ rc-name-id
            let id in
                id 18 == if 1 512 + ret end
                id 29 == if 2 512 + ret end
                id 19 == if 3 512 + ret end
                id 30 == if 4 512 + ret end
                id 31 == if 5 512 + ret end
                id 20 == if 6 512 + ret end
                id 21 == if 7 512 + ret end
                id 49 == if 8 512 + ret end
                id 51 == if 9 512 + ret end
                id 50 == if 10 512 + ret end
                id 52 == if 11 512 + ret end
                id 34 == if 14 256 + ret end
            end
            0 ret
        end
        e rc-efold
    end
end

# Unsigned order as signed.
[*, a:int | b:int] -> [*, a:int | b:int]
word rc-unsigned 0x8000000000000000 bxor swap 0x8000000000000000 bxor swap end

# An operation of integers (0 0 when it traps).
[*, a:int, b:int, c:int | op:int] -> [*, result:any | bool]
word rc-compute
    let a b c op in
        op 0 == if a b + 1 ret end
        op 1 == if a b - 1 ret end
        op 2 == if a b * 1 ret end
        op is? [3 | 4] if
            b 0 == a 0x8000000000000000 == b -1 == and or if 0 0 ret end
            op 3 == if a b / else a b % end 1 ret
        end
        op 5 == if a b == 1 ret end
        op 6 == if a b != 1 ret end
        op 7 == if a b < 1 ret end
        op 8 == if a b > 1 ret end
        op 9 == if a b <= 1 ret end
        op 10 == if a b >= 1 ret end
        op 11 == if a 0 != b 0 != and 1 ret end
        op 12 == if a 0 != b 0 != or 1 ret end
        op 13 == if a 0 == 1 ret end
        op 14 == if 0 a - 1 ret end
        op 15 == if a 0 < if 0 a - else a end 1 ret end
        op 16 == if a 1 bxor 1 ret end
        op 17 == if a b band 1 ret end
        op 18 == if a b bor 1 ret end
        op 19 == if a b bxor 1 ret end
        op 20 == if a -1 bxor 1 ret end
        op 21 == if a b 63 band shl 1 ret end
        op 22 == if a b 63 band shr 1 ret end
        op 23 == if a b 63 band sar 1 ret end
        op is? [24 | 25] if
            b 63 band
            let s in
                s 0 == if a 1 ret end
                op 24 == if a s shl a 64 s - shr bor else a s shr a 64 s - shl bor end 1 ret
            end
        end
        op 26 == if a 1 + 1 ret end
        op 27 == if a 1 - 1 ret end
        op 28 == if a b min 1 ret end
        op 29 == if a b max 1 ret end
        op 30 == if a b max c min 1 ret end
        op 31 == if a b rc-unsigned < 1 ret end
        op 32 == if a b rc-unsigned > 1 ret end
        op 33 == if a b rc-unsigned <= 1 ret end
        op 34 == if a b rc-unsigned >= 1 ret end
        op is? [35 | 36] if
            # (by 0 it traps: left to the program)
            b 0 == if 0 0 ret end
            op 35 == if a b u/ else a b u% end 1 ret
        end
        op 37 == if a b rc-unsigned < if a else b end 1 ret end
        op 38 == if a b rc-unsigned > if a else b end 1 ret end
        0 0
    end
end
wrapping

# v onto the folding stack (0: it is full).
[* | v:int] -> [* | bool]
word pz-push
    pz-sp @ 4096 >= if drop 0 ret end
    pz-stk @ pz-sp @ 8 * + swap !
    pz-sp pz-sp @ 1 + !
    1
end

# Cell k of the folding stack (0 the top).
[* | k:int] -> [* | addr:ptr]
word pz-at pz-sp @ swap - 1 - 8 * pz-stk @ + end

# A stack word (its rc-name-id) run on the folding stack (0: not one
# folding runs, or too few cells).
[* | id:int] -> [* | bool]
word pz-shuffle
    let id in
        id is? [1 | 2 | 4] if
            pz-sp @ id 4 == if 2 else 1 end < if 0 ret end
        else
            id is? [3 | 5 | 6 | 7 | 17]
            pz-sp @ 2 >= and
            id is? [9 | 10] pz-sp @ 3 >= and or
            id 8 == pz-sp @ 4 >= and or
            not if 0 ret end
        end
        id 1 == if 0 pz-at @ pz-push ret end
        id 2 == if pz-sp pz-sp @ 1 - ! 1 ret end
        id 4 == if 1 pz-at @ pz-push ret end
        id 7 == if pz-sp pz-sp @ 2 - ! 1 ret end
        id 6 == if 1 pz-at @ pz-push drop 1 pz-at @ pz-push ret end
        id 5 == if 1 pz-at 0 pz-at @ ! pz-sp pz-sp @ 1 - ! 1 ret end
        id 3 == if
            0 pz-at @ 1 pz-at @
            let b a in 0 pz-at a ! 1 pz-at b ! end
            1 ret
        end
        id 17 == if
            0 pz-at @ pz-push not if 0 ret end
            2 pz-at @ 1 pz-at @
            let a b in 1 pz-at a ! 2 pz-at b ! end
            1 ret
        end
        2 pz-at @ 1 pz-at @ 0 pz-at @
        let a b c in
            id 9 == if 2 pz-at b ! 1 pz-at c ! 0 pz-at a ! 1 ret end
            id 10 == if 2 pz-at c ! 1 pz-at a ! 0 pz-at b ! 1 ret end
            3 pz-at @
            let d in
                # (2swap: [a b c d] -> [c d a b], d the deepest here)
                3 pz-at b ! 2 pz-at c ! 1 pz-at d ! 0 pz-at a !
            end
        end
        1
    end
end

# A cell of the locals' frames pure folding makes.
[* | addr:ptr] -> [* | bool]
word pz-local?
    dup pz-frm @ >= swap pz-frm @ 8192 8 * + < and
end

# The index after the label's op 10, or after the op 12 of the for loop it
# ends (-1: none).
[*, ops:CodeOp, n:int | label:int] -> [* | i:int]
word pz-label
    let p n l in
        n for j in
            p j CodeOp.[]
            let o:CodeOp in
                o.kind@ 10 == o.x@ l == and o.kind@ 12 == o.y@ l == and or if j 1 + ret end
            end
        end
        -1
    end
end

# A for loop pure folding is in.
struct FoldLoop
    field label int         # its op 11's
    field left int          # its counter
    field total int         # the count it started with
    field frames int        # pz-ftop there (r@ reads the counter only when no
                            # frame of locals is above it)
end
global pz-loops         # FoldLoop, 1024 of them
global pz-ln            # how many
global pz-lbase         # those from here on are the word's that runs

# The index after the op 11 or 12 of the for loop of that label (-1: none).
[*, ops:CodeOp, n:int, label:int | kind:int] -> [* | i:int]
word pz-loop-op
    let p n l k in
        n for j in p j CodeOp.[] dup CodeOp.kind@ k == swap CodeOp.x@ l == and if j 1 + ret end end
        -1
    end
end

# The word's innermost loop of that label, or its innermost one (-1); 0:
# there is none.
[* | label:int] -> [* | l:FoldLoop]
word pz-loop
    pz-ln @
    let l i in
        while i pz-lbase @ > do
            -1 i+!
            pz-loops @ as FoldLoop i FoldLoop.[]
            l 0 < if ret end
            dup FoldLoop.label@ l == if ret end
            drop
        end
        0
    end
end

# An op 11 to 13 or 27: the loop entered, its next turn or its end, or its
# counter (and the count beside it) dropped.  The next op's index (-1: it cannot be run).
[*, p:CodeOp, n:int | o:CodeOp] -> [* | i:int]
word pz-for
    let p n o:CodeOp in
        o.kind@ 11 == if
            pz-sp @ 1 < pz-ln @ 1024 >= or if -1 ret end
            pz-sp pz-sp @ 1 - !
            pz-stk @ pz-sp @ 8 * + @
            let count in
                count 0 <= if p n o.x@ 12 pz-loop-op ret end
                pz-loops @ as FoldLoop pz-ln @ FoldLoop.[]
                let l:FoldLoop in o.x@ l.label! count l.left! count l.total! pz-ftop @ l.frames! end
                pz-ln pz-ln @ 1 + !
            end
            p n o.x@ 11 pz-loop-op ret
        end
        -1 pz-loop
        let l:FoldLoop in
            l 0 == if -1 ret end
            o.kind@ 12 == if
                l.label@ o.x@ != if -1 ret end
                -1 l.left+!
                l.left@ 0 > if p n o.x@ 11 pz-loop-op ret end
            end
        end
        pz-ln pz-ln @ 1 - !
        o p - CodeOp.size / 1 +
    end
end

# r@ in a for loop (0: the return stack's top is no loop's counter).
[*] -> [* | bool]
word pz-counter
    -1 pz-loop
    let l:FoldLoop in
        l 0 == if 0 ret end
        l.frames@ pz-ftop @ != if 0 ret end
        l.left@ pz-push
    end
end

# The word an op 7 calls, run on the folding stack: a pure word's ops,
# an integer operation the folding knows, a stack word.
[* | op:CodeOp] -> [* | bool]
word pz-call
    dup rc-res
    let o:CodeOp e:Entry in
        e if
            e.flags@ dup 0x200000000000 band 0 != swap 16 band 0 == and e.kind@ 0 == and if
                e pz-run ret
            end
        end
        o.x@ o.y@ "@" s= if
            pz-sp @ 1 < if 0 ret end
            0 pz-at @ dup pz-local? not if drop 0 ret end
            @ 0 pz-at swap ! 1 ret
        end
        o.x@ o.y@ "!" s= if
            pz-sp @ 2 < if 0 ret end
            1 pz-at @ dup pz-local? not if drop 0 ret end
            0 pz-at @ !
            pz-sp pz-sp @ 2 - ! 1 ret
        end
        o rc-fold-of
        dup if
            dup 8 shr swap 255 band 1 -
            let ar op in
                pz-sp @ ar < if 0 ret end
                ar 1 - pz-at @
                ar 1 > if ar 2 - pz-at @ else 0 end
                ar 2 > if 0 pz-at @ else 0 end
                op rc-compute
                not if drop 0 ret end
                pz-sp pz-sp @ ar - !
                pz-push
            end
            ret
        end
        drop
        o.x@ o.y@ "r@" s= e if e.asm@ 0 != e.asmtext@ 0 != or else 1 end and if pz-counter ret end
        e if e rc-enid else o.x@ o.y@ rc-name-id end
        dup 0 == if drop 0 ret end
        pz-shuffle
    end
end

# The ops run on the folding stack: literals, calls (pz-call), branches,
# jumps, labels, for loops and returns (0: another op, or pz-steps used up).
[*, ops:CodeOp | n:int] -> [* | bool]
word pz-ops
    0
    let p n i in
        while i n < do
            pz-steps @ 0 <= if 0 ret end
            pz-steps pz-steps @ 1 - !
            p i CodeOp.[]
            let o:CodeOp in
                o.kind@
                let k in
                    k is? [4 | 10] if
                        1 i+!
                    elif k 3 == if
                        o.z@ 2 == if 0 ret end
                        o.x@ pz-push not if 0 ret end
                        1 i+!
                    elif k is? [14 | 15] if
                        1 ret
                    elif k 9 == if
                        p n o.x@ pz-label dup 0 < if drop 0 ret end i!
                    elif k 8 == if
                        pz-sp @ 1 < if 0 ret end
                        pz-sp pz-sp @ 1 - !
                        pz-sp @ 8 * pz-stk @ + @ if
                            1 i+!
                        else
                            p n o.x@ pz-label dup 0 < if drop 0 ret end i!
                        end
                    elif k 7 == if
                        o pz-call not if 0 ret end
                        1 i+!
                    elif k is? [11..13 | 27] if
                        p n o pz-for dup 0 < if drop 0 ret end i!
                    elif k 28 == if
                        # (a loop's index: the turns done)
                        o.y@ pz-loop
                        let l:FoldLoop in
                            l 0 == if 0 ret end
                            l.total@ l.left@ - pz-push not if 0 ret end
                        end
                        1 i+!
                    elif k 18 == if
                        # (locals: a frame of o+8 cells, the one it is in
                        # before them)
                        pz-ftop @ o.x@ + 1 + 8192 > if 0 ret end
                        pz-frm @ pz-ftop @ 8 * + pz-fp @ !
                        pz-fp pz-ftop @ !
                        pz-ftop pz-ftop @ o.x@ + 1 + !
                        1 i+!
                    elif k 19 == if
                        pz-ftop pz-fp @ !
                        pz-fp pz-frm @ pz-fp @ 8 * + @ !
                        1 i+!
                    elif k 17 == if
                        # (a local's address: o+16 of the frame o+8 out)
                        pz-fp @ o.x@
                        let f d in
                            while d 0 > do pz-frm @ f 8 * + @ f! -1 d+! end
                            pz-frm @ f 1 + o.y@ + 8 * + pz-push not if 0 ret end
                        end
                        1 i+!
                    else
                        0 ret
                    end
                end
            end
        end
        1
    end
end

# A pure word's ops run on the folding stack (0: one it cannot run, a
# trap, more than pz-steps ops or 200 calls nested).
[* | entry:Entry] -> [* | bool]
word pz-run
    dup rc-rec dup CodeOps.at@ swap CodeOps.count@
    pz-lbase @
    let e p n base in
        n 0 == pz-depth @ 200 >= or if 0 ret end
        pz-depth pz-depth @ 1 + !
        pz-lbase pz-ln @ !
        p n pz-ops
        pz-ln pz-lbase @ ! pz-lbase base !
        pz-depth pz-depth @ 1 - !
    end
end

# The last op a call of a pure word (one with an effect) whose
# arguments are integer literals: the integers it leaves, in their
# place, when it runs at compile time (pz-run: a million ops at most).
[*] -> [*]
word rc-fold-pure
    rc-on @ 0 == if ret end
    rc-ob @ rc-on @ 1 - CodeOp.[]
    let last:CodeOp in
        last.kind@ 7 != if ret end
        last rc-res
        let e:Entry in
            e 0 == if ret end
            e.flags@ dup 0x200000000000 band 0 == swap 16 band 0 != or if ret end
            e.kind@ 0 != if ret end
            e fx-decl
            fd-hi @ fd-ho @ and not if ret end
            fd-in @ fd-out @ 0
            let ni no j in
                rc-on @ ni 1 + < if ret end
                rc-ob @ rc-on @ 1 - ni - CodeOp.[]
                let v in
                    while j ni < do
                        v j CodeOp.[] dup CodeOp.kind@ 3 != swap CodeOp.z@ 2 == or if ret end
                        1 j+!
                    end
                    pz-stk @ 0 == if pz-stk 4096 8 * halloc ! pz-frm 8192 8 * halloc ! pz-loops 1024 FoldLoop.size * halloc ! end
                    pz-sp 0 ! pz-steps 1000000 ! pz-depth 0 ! pz-fp 0 ! pz-ftop 0 ! pz-ln 0 ! pz-lbase 0 !
                    0 j!
                    while j ni < do v j CodeOp.[] CodeOp.x@ pz-push drop 1 j+! end
                    e pz-run not if ret end
                    pz-sp @ no != if ret end
                    opt-cfg @ if rc-ol @ rc-on @ 1 - ni - 8 * + @ rc-cpl swap ! end
                    rc-on rc-on @ ni 1 + - !
                    0 j!
                    while j no < do 3 pz-stk @ j 8 * + @ 0 0 rc-out4 1 j+! end
                    rc-at-end
                    rc-chg 1 !
                end
            end
        end
    end
end

# Op i calls a word, after an integer or a pure one.
[* | i:int] -> [* | bool]
word rc-may-fold?
    let i in
        i rc-op CodeOp.kind@ 7 != if 0 ret end
        i rc-kept @ > if
            i 1 - rc-op
        elif rc-on @ 0 > if
            rc-ob @ rc-on @ 1 - CodeOp.[]
        else
            0 as CodeOp
        end
        dup if
            dup CodeOp.kind@ 3 == swap CodeOp.z@ 2 != and if 1 ret end
        else drop end
        i rc-op rc-res dup if Entry.flags@ 0x200000000000 band 0 != end
    end
end

# Integers folded through the stdlib's :asm operations.
[*] -> [*]
word rc-fold
    rc-out-reset
    0
    let i in
        while i rc-wn @ < do
            i rc-may-fold? not if 1 i+! continue end
            i i 1 + rc-skip
            i rc-op rc-out
            rc-fold-pure
            begin
                rc-on @ 0 == if break end
                rc-ob @ rc-on @ 1 - CodeOp.[]
                let last:CodeOp in
                    last.kind@ 7 != if break end
                    last rc-fold-of
                    dup 0 == if drop break end
                    dup 8 shr swap 255 band 1 -
                    let ar op in
                        ar 1 < rc-on @ ar 1 + < or if break end
                        rc-ob @ rc-on @ 1 - ar - CodeOp.[]
                        let v:CodeOp in
                            1
                            ar for
                                v ar r@ - CodeOp.[]
                                let x:CodeOp in x.kind@ 3 == x.z@ 2 != and and end
                            end
                            not if break end
                            v.x@
                            ar 1 > if v 1 CodeOp.[] CodeOp.x@ else 0 end
                            ar 2 > if v 2 CodeOp.[] CodeOp.x@ else 0 end
                            op rc-compute
                            not if drop break end
                            # (its place the first operand's)
                            opt-cfg @ if rc-ol @ rc-on @ 1 - ar - 8 * + @ rc-cpl swap ! end
                            rc-on rc-on @ ar 1 + - !
                            3 swap 0 0 rc-out4
                            rc-at-end
                            rc-chg 1 !
                        end
                    end
                end
            again
            1 i+!
        end
    end
    rc-turn-kept
end

# Ops that use the return stack (its words, an :asm
# word's body naming r13, an inline word's ops that do).
[*, p:ptr, n:int | depth:int] -> [* | bool]
word rc-rstack-ops
    let p n d in
        0
        let i in
            while i n < do
                p i CodeOp.[]
                let o:CodeOp in
                    o.kind@ 7 == if
                        o rc-res
                        let e:Entry in
                            e if
                                # (a word whose effect gives an R: one: it uses its
                                # caller's return stack, a loop's counter there)
                                e fx-rdecl
                                fx-rok @ and-if fx-rkn @ not fx-rin @ 0 != or fx-rout @ 0 != or end if 1 ret end
                                # (a definition called: its paths followed, rc-rs-pre)
                                e.kind@ 0 == e.flags@ 16 band 0 == and if
                                    e rc-rs-reach? if 1 ret end
                                end
                                e.flags@ 16 band e.kind@ 0 == and if
                                    e.asmtext@ if e.asmtext@ str-text "r13" has-text? if 1 ret end end
                                end
                                e.kind@ 2 == d 16 < and if
                                    e rc-rec dup CodeOps.at@ swap CodeOps.count@ d 1 + rc-rstack-ops if 1 ret end
                                end
                            end
                        end
                    end
                end
                1 i+!
            end
        end
        0
    end
end

# A label of an unrolled copy (copy k of loop u).
[*, label:int, u:int | k:int] -> [* | label:int]
word rc-unr-label
    new-label
    let l u k m in
        m rc-lcap @ >= if
            m 4096 + rc-lcap @ 2 * max
            let c in
                rc-lsfx rc-lsfx @ c CopyLabel.size * hrealloc !
                rc-lsfx @ rc-lcap @ CopyLabel.[] c rc-lcap @ - CopyLabel.size * 0 fill-bytes
                rc-lcap c !
            end
        end
        rc-lsfx @ m CopyLabel.[]
        let r:CopyLabel in l 1 + r.of! u r.loop! k r.copy! end
        m
    end
end

# A label's name.
[* | n:int] -> [*]
word rc-lname
    dup rc-lcap @ < if
        rc-lsfx @ over CopyLabel.[] dup CopyLabel.of@ if
            let n r:CopyLabel in
                r.of@ 1 - rc-lname "__unr" put r.loop@ put-dec "_" put r.copy@ put-dec
            end
            ret
        end
        drop
    end
    # (a plain build's labels named: L_KIND_N; ct-op-emit's as given)
    rc-st @ cel-n @ 0 > and if
        dup 0 cl-name dup if rot drop put ret end drop drop
    end
    rc-st @ if
        dup pv-lmc @ < if
            # (a list's copy loop: L_list_N_copy_loop and _copy_done)
            dup 8 * pv-lm @ + @
            dup 32 shr 13 - 2 u< if
                nip
                "L_list_" put dup 0xffffffff band put-dec
                32 shr 13 == if "_copy_loop" else "_copy_done" end put
                ret
            end
            32 shr
            dup if "L_" put pv-prefix put "_" put dup put-dec label-renamed? if "_b" put end ret end
            drop
        end
    end
    "L_" put put-dec
end

# The label's copy (labels not in the map: as they
# are).
[*, map:LabelPair, n:int | label:int] -> [* | label:int]
word rc-map-label
    let m n l in
        n for
            m r@ 1 - LabelPair.[]
            dup LabelPair.from@ l == if LabelPair.to@ ret end
            drop
        end
        l
    end
end

# Constant for loops of up to 8 rounds unrolled.
[*] -> [*]
word rc-unroll
    rc-wn @
    let n in
        n 1 max 8 * halloc n 1 max 8 * halloc 0 0
        let pair stk sp any in
            0
            let i in
                while i n < do
                    pair i 8 * + -1 !
                    i rc-op CodeOp.kind@ 11 == if stk sp 8 * + i ! 1 sp+! end
                    i rc-op CodeOp.kind@ 12 == sp 0 > and if
                        -1 sp+!
                        stk sp 8 * + @
                        let b in pair b 8 * + i ! pair i 8 * + b ! end
                        1 any!
                    end
                    1 i+!
                end
            end
            stk hfree
            any not if pair hfree ret end
            rc-out-reset
            0 -1
            let i last in
                while i n < do
                    i rc-op
                    let o:CodeOp in
                        o.kind@ 11 == i 0 > and and-if pair i 8 * + @ -1 != end if
                            i 1 - rc-op
                            last i 1 - ==
                            let pv:CodeOp plast in
                                pv.kind@ 3 == pv.z@ 2 != and if
                                    pv.x@ pair i 8 * + @
                                    let count stop in
                                        count 0 <= if
                                            plast if rc-on rc-on @ 1 - ! end
                                            stop 1 + i! rc-chg 1 ! continue
                                        end
                                        0 0
                                        let breaks raw in
                                            i 1 + stop over - 0 max
                                            let k m in
                                                m for
                                                    k m + r@ - rc-op CodeOp.kind@
                                                    let ok in
                                                        ok 13 == if 1 breaks! end
                                                        ok 7 < ok 3 != and if 1 raw! end
                                                        # (a loop's index read: its offsets count
                                                        # the counters around it)
                                                        ok is? [27..29] if 1 raw! end
                                                    end
                                                end
                                            end
                                            count 8 <= breaks not and raw not and and-if
                                                rc-wp @ i 1 + CodeOp.[] stop i - 1 - 0 rc-rstack-ops not
                                            end
                                            if
                                                plast if rc-on rc-on @ 1 - ! end
                                                # (the labels of the body: renamed in each copy)
                                                stop i - 2 * 1 max LabelPair.size * halloc 0
                                                let map nm in
                                                    i 1 +
                                                    let k in
                                                        while k stop < do
                                                            k rc-op
                                                            let q:CodeOp in
                                                                q.kind@ 10 == if map nm LabelPair.[] q.x@ LabelPair.from! 1 nm+! end
                                                                q.kind@ is? [11 | 12] if
                                                                    map nm LabelPair.[] q.x@ LabelPair.from! 1 nm+!
                                                                    map nm LabelPair.[] q.y@ LabelPair.from! 1 nm+!
                                                                end
                                                            end
                                                            1 k+!
                                                        end
                                                    end
                                                    0
                                                    let copy in
                                                        while copy count < do
                                                            nm for
                                                                map r@ 1 - LabelPair.[]
                                                                dup LabelPair.from@ rc-unr @ copy rc-unr-label LabelPair.to!
                                                            end
                                                            i 1 +
                                                            let k in
                                                                while k stop < do
                                                                    k rc-op rc-out
                                                                    rc-ob @ rc-on @ 1 - CodeOp.[]
                                                                    let q:CodeOp in
                                                                        q.kind@ is? [8 | 9 | 10] if
                                                                            map nm q.x@ rc-map-label q.x!
                                                                        end
                                                                        q.kind@ is? [11 | 12] if
                                                                            map nm q.x@ rc-map-label q.x!
                                                                            map nm q.y@ rc-map-label q.y!
                                                                        end
                                                                    end
                                                                    1 k+!
                                                                end
                                                            end
                                                            1 copy+!
                                                        end
                                                    end
                                                    map hfree
                                                end
                                                -1 last!
                                                rc-unr rc-unr @ 1 + !
                                                stop 1 + i! rc-chg 1 ! continue
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        o rc-out
                        i last!
                        1 i+!
                    end
                end
            end
            pair hfree
            rc-turn
        end
    end
end

# ---- -v: what the passes and the emission did ------------------------------
#
# The lines of -v, on stderr: -v 1 the definitions and the optimizations on,
# each pass's time, the definitions DCE leaves out, the call-site check, how
# many definitions are emitted, the times of the emission and the compile, the
# asm post-opt's rewrites; 2 each definition (its ops as read), what the
# peephole and the folding did to one, DCE's names, the rewrites by kind; 3
# each emitted definition's ops; 4 each change as a diff (difflib's) and each
# asm post-opt pass's rewrites.  The ops after the passes are those the code
# is written from (see "Runtime bodies as ops").
#
# The state (vb) is a Verbose.

# "[v1] LABEL: Xms", the time since t0 (ns), in ms with two decimals.
[*, label:ptr, label_n:int | t0:int] -> [*]
word vb-time
    now-ns swap -
    ct-tb-n @
    let a n t s in
        "[v1] " tb-append a n tb-append ": " tb-append
        t 10000 / dup 100 / tb-dec '.' tb-byte
        100 % dup 10 < if '0' tb-byte end tb-dec "ms\n" tb-append
        s vb-say
    end
end

# -v's line of a pass over the words (0 unroll, 1 peephole, 2 folding):
# its time since t0.
[*, pass:int | t0:int] -> [*]
word vb-pass-time
    let p t0 in
        p
        match
            [0] => "loop unrolling"
            [1] => "peephole optimization"
            [_] => "constant folding"
        end
        t0 vb-time
    end
end

[* | byte:int] -> [*]
word tb-vb-hex2
    dup 4 shr "0123456789abcdef" drop + u8@ tb-byte
    15 band "0123456789abcdef" drop + u8@ tb-byte
end

# Text as Python's repr writes a string (in single quotes, or double
# ones when it has a single quote and no double one).
[*, addr:ptr | n:int] -> [*]
word tb-vb-repr
    let a n in
        0 0
        let sq dq in
            n for
                a n + r@ - u8@
                dup '\'' == if 1 sq! end
                '"' == if 1 dq! end
            end
            sq dq not and if '"' else '\'' end
            let q in
                q tb-byte
                0
                let i in
                    while i n < do
                        a i + u8@
                        let c in
                            c is? [q | '\\'] if
                                '\\' tb-byte c tb-byte
                            else
                                c '\n' == if
                                    "\\n" tb-append
                                else
                                    c '\t' == if
                                        "\\t" tb-append
                                    else
                                        c '\r' == if
                                            "\\r" tb-append
                                        else
                                            c 32 < c 127 == or if
                                                "\\x" tb-append c tb-vb-hex2
                                            else
                                                c tb-byte
                                            end
                                        end
                                    end
                                end
                            end
                        end
                        1 i+!
                    end
                end
                q tb-byte
            end
        end
    end
end

# The op's kind as it is shown ("": one not shown).
[* | op:CodeOp] -> [*, addr:ptr | n:int]
word vb-kind
    # (a word's address named, a C call)
    dup @ 22 == if
        dup CodeOp.x@ 2 == if drop "word" ret end
        dup CodeOp.x@ 1 == swap CodeOp.y@ 0 != and if "word_ptr" else "" end ret
    end
    @
    match
        [3] => "literal" [16] => "literal" [20] => "literal"
        [7] => "word" [17] => "word" [18] => "word" [19] => "word"
        [8] => "branch_zero" [9] => "jump" [10] => "label"
        [11] => "for_begin" [12] => "for_end" [13] => "for_drop" [14] => "ret"
        [_] => ""
    end
end

# An op shown.
[* | op:CodeOp] -> [* | bool]
word vb-op? vb-kind nip 0 != end

# How many of the ops are shown.
[*, ops:CodeOp | n:int] -> [* | count:int]
word vb-count
    let p n in
        0
        n for
            p n r@ - CodeOp.[] vb-op? +
        end
    end
end

# A word op's name: the word's, or the one a let frame's word is shown by.
[* | op:CodeOp] -> [*]
word tb-vb-name
    dup CodeOp.kind@
    let o:CodeOp k in
        k 7 == if o.x@ o.y@ tb-append ret end
        k 22 == if o.y@ dup Entry.name@ swap Entry.name_len@ tb-append ret end
        k 17 == if "__wl_" tb-append o.x@ tb-dec '_' tb-byte o.y@ tb-dec ret end
        k 18 == if "__with_enter_" tb-append o.x@ tb-dec ret end
        "__with_leave" tb-append
    end
end

# A label's name in quotes, as Python's repr.
[* | label:int] -> [*]
word tb-vb-label '\'' tb-byte tb-vb-lname '\'' tb-byte end

# A for loop's end label's name: one named by its prefix alone has
# a number after the loop label's (an unrolled copy's: its original's, with
# the copy's __unrU_K).
[*, loop:int | end:int] -> [*]
word tb-vb-end
    let lp en in
        en 0 >= en rc-lcap @ < and lp 0 >= and lp rc-lcap @ < and if
            rc-lsfx @ en CopyLabel.[] rc-lsfx @ lp CopyLabel.[]
            let re:CopyLabel rl:CopyLabel in
                re.of@ rl.of@ 0 != and if
                    rl.of@ 1 - re.of@ 1 - tb-vb-end
                    "__unr" tb-append re.loop@ tb-dec '_' tb-byte re.copy@ tb-dec ret
                end
            end
        end
        lp dup 0 >= over pv-lmc @ < and if pv-lm @ swap 8 * + @ else drop 0 end
        en dup 0 >= over pv-lmc @ < and if pv-lm @ swap 8 * + @ else drop 0 end
        let lv ev in
            lv 0 != ev 0xffffffff band 0 == and ev 0 != and if
                "L_" tb-append ev 32 shr pv-prefix tb-append '_' tb-byte
                lv 0xffffffff band 1 + tb-dec ret
            end
        end
        en tb-vb-lname
    end
end

# A label's name as shown (rc-lname's, into ct-tb): an unrolled copy's with
# its __unrU_K, compile-time code's as given.
[* | label:int] -> [*]
word tb-vb-lname
    dup 0 >= over rc-lcap @ < and if
        rc-lsfx @ over CopyLabel.[] dup CopyLabel.of@ if
            nip
            dup CopyLabel.of@ 1 - tb-vb-lname "__unr" tb-append dup CopyLabel.loop@ tb-dec '_' tb-byte CopyLabel.copy@ tb-dec ret
        end
        drop
    end
    rc-st @ cel-n @ 0 > and if
        dup 1 cl-name dup if tb-append drop ret end 2drop
    end
    tb-pv-label
end

# A finite non-zero double's exact decimal digits (no leading or
# trailing zeros; a heap buffer) and where its point is: the value is
# 0.DIGITS times 10 to point.
[* | bits:int] -> [*, digits:ptr, n:int | point:int]
word vb-digits
    dup 52 shr 0x7ff band swap 0xfffffffffffff band
    let ex fr in
        # (the value: m times 2 to e2)
        ex 0 == if fr -1074 else fr 1 52 shl bor ex 1075 - end
        let m e2 in
            # (m times 2^e2, or m times 5^-e2 over 10^-e2, in base 1e9
            # limbs, the lowest first)
            200 8 * halloc 0
            let lim nl in
                lim m 1000000000 % !
                lim 8 + m 1000000000 / 1000000000 % !
                lim 16 + m 1000000000 / 1000000000 / !
                3 nl!
                e2 0 >= if 2 e2 else 5 0 e2 - end
                let f times in
                    times for
                        0
                        let carry in
                            0
                            let i in
                                while i nl < do
                                    lim i 8 * + dup @ f * carry +
                                    let a v in
                                        a v 1000000000 % !
                                        v 1000000000 / carry!
                                    end
                                    1 i+!
                                end
                            end
                            carry if lim nl 8 * + carry ! 1 nl+! end
                        end
                    end
                end
                while nl 1 > and-if lim nl 1 - 8 * + @ 0 == end do -1 nl+! end
                # (the digits: the top limb's, then 9 of each)
                nl 9 * 16 + halloc 0
                let d nd in
                    lim nl 1 - 8 * + @
                    let top in
                        top 0 == if
                            d '0' u8! 1 nd!
                        else
                            20 halloc 0
                            let t nt in
                                while top 0 > do t nt + top 10 % '0' + u8! 1 nt+! top 10 / top! end
                                nt for d nd + t r@ 1 - + u8@ u8! 1 nd+! end
                                t hfree
                            end
                        end
                    end
                    nl 1 - for
                        lim r@ 1 - 8 * + @
                        9 for
                            dup r@ 1 - for 10 / end 10 %
                            '0' + d nd + swap u8! 1 nd+!
                        end
                        drop
                    end
                    lim hfree
                    # (the point: past the integer's digits, or that many
                    # places in from the right)
                    e2 0 >= if nd else nd e2 + end
                    let pt in
                        while nd 1 > and-if d nd 1 - + u8@ '0' == end do -1 nd+! end
                        d nd pt
                    end
                end
            end
        end
    end
end

# The digits rounded to p of them (half to even, by the exact rest): a
# new buffer, and its point.
[*, digits:ptr, n:int, point:int | p:int] -> [*, digits:ptr, n:int | point:int]
word vb-round
    let d n pt p in
        p 2 + halloc
        let r in
            n p <= if
                r d n memmove r n pt ret
            end
            r d p memmove
            # (up: the rest over a half, or a half and the last digit odd)
            d p + u8@ '5' >
            d p + u8@ '5' == if
                n p 1 + > or-if d p 1 - + u8@ '0' - 1 band end or
            end
            if
                p
                let i in
                    begin
                        i 0 == if
                            # (all nines: 1 and one more place)
                            r '1' u8! p 1 > if r 1 + p 1 - '0' fill-bytes end
                            r p pt 1 + ret
                        end
                        r i 1 - + dup u8@ '9' == if '0' u8! -1 i+! else dup u8@ 1 + u8! break end
                    again
                end
            end
            p
            let k in
                while k 1 > and-if r k 1 - + u8@ '0' == end do -1 k+! end
                r k pt
            end
        end
    end
end

# The digits as d.ddde+XX.
[*, digits:ptr, n:int | point:int] -> [*]
word tb-vb-sci
    let d n pt in
        d u8@ tb-byte
        n 1 > if '.' tb-byte d 1 + n 1 - tb-append end
        'e' tb-byte pt 1 -
        dup 0 < if '-' tb-byte 0 swap - else '+' tb-byte end
        dup 10 < if '0' tb-byte end tb-dec
    end
end

# A double as Python's repr writes it: the fewest digits that read back,
# fixed when its exponent is -4 to 15.
[* | bits:int] -> [*]
word tb-vb-float
    let b in
        b 63 shr if '-' tb-byte end
        b 52 shr 0x7ff band 0x7ff == if
            b 0xfffffffffffff band if "nan" else "inf" end tb-append ret
        end
        b 0x7fffffffffffffff band 0 == if "0.0" tb-append ret end
        b 0x7fffffffffffffff band vb-digits
        let d n pt in
            1
            let p in
                begin
                    d n pt p vb-round
                    let rd rn rp in
                        # (read back: the shortest that gives the bits)
                        ct-tb-n @
                        let s in
                            rd rn rp tb-vb-sci
                            ct-tb s + ct-tb-n @ s - str>float drop
                            ct-tb-n s !
                            b as float fabs f== p 17 >= or if
                                rp 1 -
                                let x in
                                    x -4 >= x 16 < and if
                                        rp 0 <= if
                                            "0." tb-append 0 rp - for '0' tb-byte end rd rn tb-append
                                        else
                                            rp rn >= if
                                                rd rn tb-append rp rn - for '0' tb-byte end ".0" tb-append
                                            else
                                                rd rp tb-append '.' tb-byte rd rp + rn rp - tb-append
                                            end
                                        end
                                    else
                                        rd rn rp tb-vb-sci
                                    end
                                end
                                rd hfree d hfree ret
                            end
                        end
                        rd hfree
                    end
                    1 p+!
                again
            end
        end
    end
end


# The op's data as Python's repr would write it (None when it has none).
[* | op:CodeOp] -> [*]
word tb-vb-data
    dup CodeOp.kind@
    let o:CodeOp k in
        k 3 == if
            o.z@ 2 == if o.x@ tb-vb-float else o.x@ tb-dec end
            ret
        end
        k 16 == if o.x@ strings entry dup Text.at@ swap Text.len@ tb-vb-repr ret end
        k 20 == if o.y@ tb-idec ret end
        k 7 == if o.x@ o.y@ tb-vb-repr ret end
        k 22 == if
            o.x@ 2 == if o.y@ dup Text.at@ swap Text.len@ else o.y@ str-text end tb-vb-repr ret
        end
        k is? [17..19] if '\'' tb-byte o tb-vb-name '\'' tb-byte ret end
        k is? [8..10] if o.x@ tb-vb-label ret end
        k is? [11 | 12] if
            "{'loop': " tb-append o.x@ tb-vb-label
            ", 'end': " tb-append
            '\'' tb-byte o.x@ o.y@ tb-vb-end '\'' tb-byte
            '}' tb-byte
            ret
        end
        "None" tb-append
    end
end

# The op as -v 4's diff shows it: a literal or a word as written,
# another op as [kind] data.
[* | op:CodeOp] -> [*]
word tb-vb-line
    "  " tb-append
    dup CodeOp.kind@
    let o:CodeOp k in
        k is? [3 | 16 | 20] if o tb-vb-data ret end
        k is? [7 | 17..19] if o tb-vb-name ret end
        k 22 == o.x@ 2 == and if o tb-vb-name ret end
        '[' tb-byte o vb-kind tb-append ']' tb-byte
        k is? [13 | 14] not if ' ' tb-byte o tb-vb-data end
    end
end

# The ops shown as -v 4's lines.
[*, ops:CodeOp | n:int] -> [*, list:Text | count:int]
word vb-lines
    over over vb-count
    let p n c in
        c Text.size * 16 max halloc 0
        let l k in
            0
            let i in
                while i n < do
                    p i CodeOp.[]
                    dup vb-op? if
                        ct-tb-n @ swap tb-vb-line tb-take str-text
                        l k Text.[]
                        let ta tn r:Text in ta r.at! tn r.len! end
                        1 k+!
                    else
                        drop
                    end
                    1 i+!
                end
            end
            l c
        end
    end
end

# The two lists of lines are the same.
[*, list:Text, count:int, list2:Text | count2:int] -> [* | bool]
word vb-same?
    let a n b m in
        n m != if 0 ret end
        n for
            a n r@ - Text.[] dup Text.at@ swap Text.len@
            b n r@ - Text.[] dup Text.at@ swap Text.len@
            s= not if 0 ret end
        end
        1
    end
end

# A diff's lists in vb at 6496: the ids of a's lines and b's (a line's
# id: the first equal line's index, a's then b's), b's lines too common
# to match by (difflib's autojunk), a row of match lengths and the one
# before it, a's and b's lengths, then a's and b's lines.
[*] -> [* | ptr]
word vb-ia vb @ Verbose.ia@ end
[*] -> [* | ptr]
word vb-ib vb @ Verbose.ib@ end
[*] -> [* | ptr]
word vb-pop vb @ Verbose.pop@ end
[*] -> [* | ptr]
word vb-cur vb @ Verbose.cur@ end
[*] -> [* | ptr]
word vb-prev vb @ Verbose.prev@ end

# The diff's lists made for the lines of a and b.
[*, a:ptr, n:int, b:Text | m:int] -> [*]
word vb-ids
    let a n b m in
        vb @ n 8 * 8 + halloc Verbose.ia!
        vb @ m 8 * 8 + halloc Verbose.ib!
        vb @ m 8 + halloc Verbose.pop!
        vb @ m 8 * 8 + halloc Verbose.cur!
        vb @ m 8 * 8 + halloc Verbose.prev!
        vb-pop m 8 + 0 fill-bytes
        n m +
        let t in
            0
            let i in
                while i t < do
                    i n < if a i Text.[] else b i n - Text.[] end
                    dup Text.at@ swap Text.len@
                    let la ln in
                        0
                        let j in
                            while j i < do
                                j n < if a j Text.[] else b j n - Text.[] end
                                dup Text.at@ swap Text.len@ la ln s= if break end
                                1 j+!
                            end
                            i n < if vb-ia i 8 * + else vb-ib i n - 8 * + end j !
                        end
                    end
                    1 i+!
                end
            end
        end
        # (difflib's autojunk: in a b of 200 lines or more, a line more
        # than 1% of them is not matched by)
        m 200 >= if
            m 100 / 1 +
            let ntest in
                0
                let j in
                    while j m < do
                        0
                        let cnt in
                            m for
                                vb-ib m r@ - 8 * + @ vb-ib j 8 * + @ == if 1 cnt+! end
                            end
                            cnt ntest > if vb-pop j + 1 u8! end
                        end
                        1 j+!
                    end
                end
            end
        end
    end
end

[*] -> [*]
word vb-ids-free
    vb-ia hfree vb-ib hfree vb-pop hfree vb-cur hfree vb-prev hfree
end

# difflib's find_longest_match: the longest run of equal lines of
# a[alo:ahi] and b[blo:bhi] (the earliest in a, then in b).
[*, alo:int, ahi:int, blo:int | bhi:int] -> [*, i:int, j:int | k:int]
word vb-longest
    let alo ahi blo bhi in
        alo blo 0
        let bi bj bk in
            vb-prev blo 8 * + bhi blo - 8 * 0 fill-bytes
            alo
            let i in
                while i ahi < do
                    vb-ia i 8 * + @
                    let x in
                        blo
                        let j in
                            while j bhi < do
                                vb-ib j 8 * + @ x == vb-pop j + u8@ 0 == and if
                                    j blo > if vb-prev j 1 - 8 * + @ else 0 end 1 +
                                    let k in
                                        vb-cur j 8 * + k !
                                        k bk > if
                                            k bk! i k - 1 + bi! j k - 1 + bj!
                                        end
                                    end
                                else
                                    vb-cur j 8 * + 0 !
                                end
                                1 j+!
                            end
                        end
                    end
                    # (the row made the one before)
                    vb-prev blo 8 * + vb-cur blo 8 * + bhi blo - 8 * memmove
                    1 i+!
                end
            end
            while bi alo > bj blo > and and-if vb-ia bi 1 - 8 * + @ vb-ib bj 1 - 8 * + @ == end do
                -1 bi+! -1 bj+! 1 bk+!
            end
            while bi bk + ahi < bj bk + bhi < and
                and-if vb-ia bi bk + 8 * + @ vb-ib bj bk + 8 * + @ == end do
                1 bk+!
            end
            bi bj bk
        end
    end
end

# difflib's get_matching_blocks: the runs of equal lines (i, j, k: 24
# bytes each) in order, adjacent ones joined, then (n, m, 0).
[*, n:int | m:int] -> [*, blocks:DiffBlock | count:int]
word vb-blocks
    let n m in
        n m + 2 + DiffBlock.size * halloc 0
        n m + 2 + DiffRange.size * halloc 0
        let bl nb q:DiffRange nq in
            # (the ranges to look in: alo, ahi, blo, bhi)
            0 q.alo! n q.ahi! 0 q.blo! m q.bhi! 1 nq!
            while nq 0 > do
                -1 nq+!
                q nq DiffRange.[]
                dup DiffRange.alo@ over DiffRange.ahi@ 2 pick DiffRange.blo@ 3 pick DiffRange.bhi@
                let r alo ahi blo bhi in
                    alo ahi blo bhi vb-longest
                    let i j k in
                        k if
                            bl nb DiffBlock.[]
                            dup i DiffBlock.a! dup j DiffBlock.b! k DiffBlock.count!
                            1 nb+!
                            alo i < blo j < and if
                                q nq DiffRange.[]
                                dup alo DiffRange.alo! dup i DiffRange.ahi! dup blo DiffRange.blo! j DiffRange.bhi!
                                1 nq+!
                            end
                            i k + ahi < j k + bhi < and if
                                q nq DiffRange.[]
                                dup i k + DiffRange.alo! dup ahi DiffRange.ahi! dup j k + DiffRange.blo! bhi DiffRange.bhi!
                                1 nq+!
                            end
                        end
                    end
                end
            end
            q hfree
            # (in order: an insertion sort by i, then j)
            1
            let x in
                while x nb < do
                    bl x DiffBlock.[] dup DiffBlock.a@ over DiffBlock.b@ rot DiffBlock.count@ x
                    let ti tj tk y in
                        while y 0 > and-if
                            bl y 1 - DiffBlock.[] dup DiffBlock.a@ ti > swap dup DiffBlock.a@ ti == swap DiffBlock.b@ tj > and or
                        end do
                            bl y DiffBlock.[] bl y 1 - DiffBlock.[] DiffBlock.size memmove
                            -1 y+!
                        end
                        bl y DiffBlock.[] dup ti DiffBlock.a! dup tj DiffBlock.b! tk DiffBlock.count!
                    end
                    1 x+!
                end
            end
            # (adjacent runs joined)
            0 0
            let x w in
                while x nb < do
                    bl x DiffBlock.[]
                    let b:DiffBlock in
                        w 0 > if
                            bl w 1 - DiffBlock.[]
                            let l:DiffBlock in
                                l.a@ l.count@ + b.a@ == l.b@ l.count@ + b.b@ == and if
                                    b.count@ l.count+!
                                else
                                    bl w DiffBlock.[] b DiffBlock.size memmove 1 w+!
                                end
                            end
                        else
                            bl w DiffBlock.[] b DiffBlock.size memmove 1 w+!
                        end
                    end
                    1 x+!
                end
                bl w DiffBlock.[]
                dup n DiffBlock.a! dup m DiffBlock.b! 0 DiffBlock.count!
                bl w 1 +
            end
        end
    end
end

# difflib's get_opcodes: the tag (1 equal, 2 replace, 3 delete, 4
# insert) and i1, i2, j1, j2 of each run.
[*, blocks:DiffBlock | count:int] -> [*, codes:DiffCode | ncodes:int]
word vb-codes
    let bl nb in
        nb 2 * 1 + DiffCode.size * halloc 0 0 0
        let c nc i j in
            0
            let x in
                while x nb < do
                    bl x DiffBlock.[]
                    dup DiffBlock.a@ over DiffBlock.b@ rot DiffBlock.count@
                    let ai bj sz in
                        0
                        i ai < j bj < and if drop 2 end
                        dup 0 == i ai < and if drop 3 end
                        dup 0 == j bj < and if drop 4 end
                        let tag in
                            tag if
                                c nc DiffCode.[]
                                dup tag DiffCode.tag! dup i DiffCode.a1! dup ai DiffCode.a2! dup j DiffCode.b1! bj DiffCode.b2!
                                1 nc+!
                            end
                        end
                        ai sz + i! bj sz + j!
                        sz if
                            c nc DiffCode.[]
                            dup 1 DiffCode.tag! dup ai DiffCode.a1! dup i DiffCode.a2! dup bj DiffCode.b1! j DiffCode.b2!
                            1 nc+!
                        end
                    end
                    1 x+!
                end
            end
            c nc
        end
    end
end

# A range of a hunk's header, as difflib writes it.
[*, start:int | stop:int] -> [*]
word tb-vb-range
    let a b in
        b a -
        let len in
            len 1 == if a 1 + tb-dec ret end
            len 0 == if a tb-dec ",0" tb-append ret end
            a 1 + tb-dec ',' tb-byte len tb-dec
        end
    end
end

# The diff being written: (in vb at 6544) its two lists of lines, the
# definition's name and the pass's.
[*] -> [* | ptr]
word vb-da vb @ Verbose.da@ end
[*] -> [* | ptr]
word vb-db vb @ Verbose.db@ end

# "[v4]  PREFIX LINE".
[*, list:Text, i:int, prefix:ptr | prefix_n:int] -> [*]
word vb-diff-line
    let l i pa pn in
        ct-tb-n @
        let s in
            "[v4]     " tb-append pa pn tb-append
            l i Text.[] dup Text.at@ swap Text.len@ tb-append '\n' tb-byte
            s vb-say
        end
    end
end

# A hunk of the diff: its header, its lines.
[*, group:DiffCode | count:int] -> [*]
word vb-hunk
    let g:DiffCode ng in
        ng 1 == and-if g.tag@ 1 == end if ret end
        ct-tb-n @
        let s in
            "[v4]   " tb-append vb @ Verbose.pass@ vb @ Verbose.pass_len@ tb-append " '" tb-append
            vb @ Verbose.name@ vb @ Verbose.name_len@ tb-append "' @@ -" tb-append
            g.a1@ g ng 1 - DiffCode.[] DiffCode.a2@ tb-vb-range " +" tb-append
            g.b1@ g ng 1 - DiffCode.[] DiffCode.b2@ tb-vb-range " @@\n" tb-append
            s vb-say
        end
        0
        let x in
            while x ng < do
                g x DiffCode.[]
                dup DiffCode.tag@ over DiffCode.a1@ 2 pick DiffCode.a2@ 3 pick DiffCode.b1@ 4 pick DiffCode.b2@
                let c tag i1 i2 j1 j2 in
                    tag 1 == if
                        i2 i1 - for vb-da i2 r@ - " " vb-diff-line end
                    else
                        i2 i1 - for vb-da i2 r@ - "- " vb-diff-line end
                        j2 j1 - for vb-db j2 r@ - "+ " vb-diff-line end
                    end
                end
                1 x+!
            end
        end
    end
end

# -v 4: the change a pass made to a definition (a's lines to b's), as a
# unified diff with one line of context (by difflib).
[*, name:ptr, name_n:int, pass:ptr, pass_n:int, a:ptr, n:int, b:Text | m:int] -> [*]
word vb-diff
    let na nn pa pn a n b m in
        vb @ a Verbose.da! vb @ b Verbose.db! vb @ na Verbose.name! vb @ nn Verbose.name_len!
        vb @ pa Verbose.pass! vb @ pn Verbose.pass_len!
        a n b m vb-ids
        n m vb-blocks
        over swap vb-codes
        rot hfree
        vb-ids-free
        let c:DiffCode nc in
            nc 0 == if c hfree ret end
            # (the first and last runs of equal lines cut to one line)
            c.tag@ 1 == if
                c.a1@ c.a2@ 1 - max c.a1!
                c.b1@ c.b2@ 1 - max c.b1!
            end
            c nc 1 - DiffCode.[]
            let l:DiffCode in
                l.tag@ 1 == if
                    l.a2@ l.a1@ 1 + min l.a2!
                    l.b2@ l.b1@ 1 + min l.b2!
                end
            end
            nc 2 * 2 + DiffCode.size * halloc 0
            let g:DiffCode ng in
                0
                let x in
                    while x nc < do
                        c x DiffCode.[]
                        dup DiffCode.tag@ over DiffCode.a1@ 2 pick DiffCode.a2@ 3 pick DiffCode.b1@ 4 pick DiffCode.b2@
                        let r tag i1 i2 j1 j2 in
                            tag 1 == i2 i1 - 2 > and if
                                g ng DiffCode.[]
                                dup 1 DiffCode.tag! dup i1 DiffCode.a1! dup i1 1 + DiffCode.a2! dup j1 DiffCode.b1! j1 1 + DiffCode.b2!
                                1 ng+!
                                g ng vb-hunk
                                0 ng!
                                i2 1 - i1! j2 1 - j1!
                            end
                            g ng DiffCode.[]
                            dup tag DiffCode.tag! dup i1 DiffCode.a1! dup i2 DiffCode.a2! dup j1 DiffCode.b1! j2 DiffCode.b2!
                            1 ng+!
                        end
                        1 x+!
                    end
                end
                ng if g ng vb-hunk end
                g hfree
            end
            c hfree
        end
    end
end

# -v 2 and up, before the peephole or the folding over a word: its ops'
# count (kept in vb) and with 4 their lines.
[* | pass:int] -> [*]
word vb-before
    vb-level 2 < over 0 == or if drop ret end
    drop
    rc-wp @ rc-wn @ vb-count vb @ swap Verbose.count!
    vb-level 4 >= if
        rc-wp @ rc-wn @ vb-lines vb @ swap Verbose.nlines! vb @ swap Verbose.lines!
    end
end

# "[v2] PASS 'NAME': WAS -> NOW ops (N removed)" ("folded" for the
# folding).
[*, pass:ptr, pass_n:int, entry:Entry, was:int, now:int | pass_id:int] -> [*]
word vb-change
    let pa pn e:Entry was now p in
        ct-tb-n @
        let s in
            "[v2] " tb-append pa pn tb-append " '" tb-append e.name@ e.name_len@ tb-append "': " tb-append
            was tb-dec " -> " tb-append now tb-dec " ops (" tb-append was now - tb-dec
            p 1 == if " removed)\n" else " folded)\n" end tb-append
            s vb-say
        end
    end
end

# -v 2 and up, after the peephole or the folding over a word: what it
# did ("[v2] PASS 'NAME': A -> B ops (C removed)", with 4 the diff).
[*, pass:int | entry:Entry] -> [*]
word vb-after
    let p e:Entry in
        vb-level 2 < p 0 == or if ret end
        p 1 == if "peephole" else "constant-fold" end
        vb @ Verbose.count@ rc-wp @ rc-wn @ vb-count
        let pa pn was now in
            vb-level 4 >= if
                rc-wp @ rc-wn @ vb-lines
                let bl bn in
                    vb @ Verbose.lines@ vb @ Verbose.nlines@ bl bn vb-same? not if
                        pa pn e was now p vb-change
                        e.name@ e.name_len@ pa pn vb @ Verbose.lines@ vb @ Verbose.nlines@ bl bn vb-diff
                    end
                    bl hfree
                end
                vb @ Verbose.lines@ hfree
            else
                was now != if pa pn e was now p vb-change end
            end
        end
    end
end

# -v 3: an emitted definition and its ops (after the passes).
[* | entry:Entry] -> [*]
word vb-emit-ops
    let e:Entry in
        ct-tb-n @
        let s in
            e.flags@ 0x200010 band if
                "[v3] emit asm '" tb-append e.name@ e.name_len@ tb-append "' (body ops: 0)\n" tb-append
                s vb-say
                ret
            end
            e rc-rec dup CodeOps.at@ swap CodeOps.count@
            let p n in
                "[v3] emit def '" tb-append e.name@ e.name_len@ tb-append "' (body ops: " tb-append
                p n vb-count tb-dec ")\n" tb-append
                s vb-say
                0 0
                let i k in
                    while i n < do
                        p i CodeOp.[]
                        dup vb-op? if
                            ct-tb-n @
                            let o t in
                                "[v3]   [" tb-append k tb-dec "] " tb-append o vb-kind tb-append '(' tb-byte
                                o tb-vb-data ")\n" tb-append
                                t vb-say
                            end
                            1 k+!
                        else
                            drop
                        end
                        1 i+!
                    end
                end
            end
        end
    end
end

# An asm post-opt rewrite of that kind (0 collapsed_blank_runs, 1
# forwarded_stack_loads, 2 inverted_conditional_branches, 3
# removed_dead_stack_stores, 4 removed_jump_to_next_label, 5
# removed_nops, 6 removed_redundant_labels, 7 removed_self_moves, 8
# removed_trivial_arith, 9 removed_unreachable_after_terminator, 10
# threaded_jump_targets), counted for -v.
[* | kind:int] -> [*]
word vb-ao+
    vb @ dup 0 == if 2drop ret end
    swap Verbose.kinds[] dup @ 1 + !
end

# Rewrites of a region (round-pass -1: as it is written back, -2: n its
# rounds), with its DCE block, for vb-ao-drop.
[*, round-pass:int, kind:int | n:int] -> [*]
word vb-ao-log
    vb @ 0 == if drop drop drop ret end
    let rp k n in
        ao-vn @ ao-vcap @ >= if
            ao-vcap ao-vcap @ 2 * 256 max !
            ao-vlog @ if ao-vlog @ ao-vcap @ AsmRewrites.size * hrealloc else ao-vcap @ AsmRewrites.size * halloc end
            ao-vlog swap !
        end
        ao-vlog @ ao-vn @ AsmRewrites.[]
        let g:AsmRewrites in
            dce-cur @ g.block! rp g.round! k g.kind! n g.count!
        end
        ao-vn ao-vn @ 1 + !
    end
end

# The rewrites in the blocks drop-unused drops taken back and the rounds
# the most of the others': the count is of the program without its dead code.
[*] -> [*]
word vb-ao-drop
    vb @ 0 == if ret end
    vb @ 0 Verbose.rounds!
    0
    let i in
        while i ao-vn @ < do
            ao-vlog @ i AsmRewrites.[]
            let g:AsmRewrites in
                g.block@ dup if 1 - dce-kept @ + u8@ else drop 1 end if
                    g.round@ -2 == if vb @ dup Verbose.rounds@ g.count@ max Verbose.rounds! end
                else
                    g.round@ -2 != if
                        vb @ g.kind@ Verbose.kinds[] dup @ g.count@ - !
                        g.round@ 0 >= if
                            vb @ g.round@ 11 * g.kind@ + Verbose.passkinds[] dup @ g.count@ - !
                        end
                    end
                end
            end
            1 i+!
        end
    end
end

# The rewrites' counts as a region's rounds begin.
[*] -> [*]
word vb-ao-snap
    vb @ 0 == if ret end
    vb @ dup Verbose.was.addr swap 11 8 * memmove
end

# A pass of a round over a region (A to G: 0 to 6): what it rewrote,
# added to its round's for -v 4.
[*, round:int | pass:int] -> [*]
word vb-ao-pass
    vb @ 0 == if 2drop ret end
    let r p in
        r 7 * p + 
        let rp in
            vb @ rp 1 Verbose.ran![]
            11 for
                11 r@ -
                let k in
                    vb @ k Verbose.kinds@[] vb @ k Verbose.was@[] -
                    let d in
                        vb @ rp 11 * k + Verbose.passkinds[] dup @ d + !
                        d if rp k d vb-ao-log end
                    end
                end
            end
        end
    end
    vb-ao-snap
end

# How many rounds a region took (the most of them kept).
[* | rounds:int] -> [*]
word vb-ao-rounds
    vb @ 0 == if drop ret end
    dup -2 0 rot vb-ao-log
    vb @ dup Verbose.rounds@ rot max Verbose.rounds!
end
# Its ops, the ops the passes read.
[* | entry:Entry] -> [*]
word rc-load
    opt-cfg @ if dup rc-dl-slot @ else 0 end swap
    rc-rec dup CodeOps.at@ swap CodeOps.count@
    let pl p n in
        n rc-wcap @ > if
            rc-wp @ if rc-wp @ hfree end
            rc-wcap n 2 * 64 max ! rc-wp rc-wcap @ CodeOp.size * halloc !
            opt-cfg @ if rc-wl @ if rc-wl @ hfree end rc-wl rc-wcap @ 8 * halloc ! end
        end
        rc-wp @ p n CodeOp.size * memmove
        rc-wn n !
        opt-cfg @ if
            pl if rc-wl @ pl n 8 * memmove else rc-wl @ n 8 * 0 fill-bytes end
        end
    end
end

# Its ops, the passes' (when they changed them).
[* | entry:Entry] -> [*]
word rc-save
    opt-cfg @ if
        dup rc-dl-slot rc-wn @ 1 max 8 * halloc dup rc-wl @ rc-wn @ 8 * memmove !
    end
    rc-rec
    let r:CodeOps in
        r.at@ if r.at@ hfree end
        rc-wn @ 1 max CodeOp.size * halloc dup rc-wp @ rc-wn @ CodeOp.size * memmove r.at!
        rc-wn @ r.count!
    end
end

# Its ops are optimized (a runtime word the program
# reaches, not an :asm one).
[* | entry:Entry] -> [* | bool]
word rc-opt?
    dup rc-rec CodeOps.count@ 0 == if drop 0 ret end
    dup Entry.flags@ 16 band if drop 0 ret end
    dup Entry.kind@ is? [0 | 2] not if drop 0 ret end
    reached swap dict - Entry.size / + u8@ 0 !=
end

# One pass (0 unroll, 1 peephole, 2 folding) over each word.
[* | pass:int] -> [*]
word rc-pass-all
    rc-from @ now-ns
    let pass i t0 in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e rc-opt? if
                    e rc-load rc-chg 0 !
                    pass vb-before
                    pass 0 == if rc-unroll end
                    pass 1 == if rc-peephole end
                    pass 2 == if rc-fold end
                    pass e vb-after
                    rc-chg @ if e rc-save end
                end
            end
            1 i+!
        end
        vb-level 1 >= if pass t0 vb-pass-time end
    end
end

# Which definitions reach their caller's return stack (rs-effect-of on
# each, its paths as they are: one a comment would cover is not known),
# as bits of their rc-irec: a loop whose body calls one is not unrolled
# (its counter is there).  Before fx-analyse, which takes fx-tab.
[*] -> [*]
word rc-rs-pre
    fx-room-reset fx-tab nwords @ FxRec.size * 0 fill-bytes
    rs-raw 1 !
    rc-from @
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.kind@ 0 == e Entry.flags@ 16 band 0 == and if
                    e Entry.name@ e Entry.name_len@ find-name e == if e Entry.name@ e Entry.name_len@ rs-effect-of drop end
                end
            end
            1 i+!
        end
    end
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e fx-rec
                let r:FxRec in
                    r.known@ if
                        r.kind@ r.busy@
                        let net need in
                            # (not known; reaches below its own cells; leaves
                            # some there or takes some)
                            net -1000000000 == need 0 > or net 0 != net -999999999 != and or
                            if 0x3000000000000 else 0x1000000000000 end
                            e rc-irec dup @ 0xfffcffffffffffff band rot bor !
                        end
                    end
                end
            end
            1 i+!
        end
    end
    rs-raw 0 !
end

# The definition reaches its caller's return stack (rc-rs-pre's bits; of
# the word of its name when it is not that one; not found: taken as so).
[* | entry:Entry] -> [* | bool]
word rc-rs-reach?
    dup rc-irec @ 0x1000000000000 band 0 == if
        dup Entry.name@ swap Entry.name_len@ find-name
        dup 0 == if drop 1 ret end
        dup rc-irec @ 0x1000000000000 band 0 == if drop 1 ret end
    end
    rc-irec @ 0x2000000000000 band 0 !=
end

# ---- Copies of words for a known quotation (-O2, -O3) ----------------------
#
# `a n &cmp quot sort_by` (or `q( ... ) sort_by`) calls a copy of sort_by,
# `sort_by[cmp]`, whose qcalls of the quotation are calls of cmp, which the
# code generators then write as any call (copied in place when small, its
# arguments in registers at -O3).  A word has one when its quotation is the
# top cell it takes, bound at once by a `let` whose local is only
# read, and some read of it is run (`f qcall`) or
# given to a word that has one itself (sort_by's __sort_merge); the copy
# takes the quotation as the word does.  So does a word given a word's
# address, `a n &square each`, which it runs with `call`: `each[&square]`.
# L2_OPT_DISABLE=quotation-copies turns it off.

# Op i runs the quotation on top (addr: the word whose address is).
[*, i:int | addr:bool] -> [* | bool]
word qs-runs? if "call" else "qcall" end rc-std-call? end

# The ops read (rc-load) that push the address of the local the body binds
# its top argument to, each before an `@`: their indexes put in out, how
# many (-1: it binds none at once, or something else is done with it).
[* | out:ptr] -> [* | n:int]
word qs-refs
    rc-wn @ 6 < if drop -1 ret end
    0 rc-op CodeOp.kind@ 4 == 1 rc-op CodeOp.kind@ 18 == and 2 rc-op CodeOp.kind@ 17 == and not if drop -1 ret end
    1 rc-op CodeOp.x@ 1 -
    let out k in
        2 rc-op CodeOp.x@ 0 == 2 rc-op CodeOp.y@ k == and not if -1 ret end
        3 "swap" rc-std-call? 4 "!" rc-std-call? and not if -1 ret end
        rc-wn @ LabelFrames.size * halloc 0 1 0 5
        let labs nl cur n i in
            # (cur: the frames open at the op, -1 where nothing falls in to)
            while i rc-wn @ < do
                i rc-op
                let o:CodeOp in
                    o.kind@
                    dup is? [8 | 9 | 11] if
                        labs nl LabelFrames.[]
                        over 11 == if o.y@ else o.x@ end over swap LabelFrames.label!
                        cur LabelFrames.frames!
                        1 nl+!
                    end
                    dup is? [9 | 14 | 15] if -1 cur!
                    elif dup 10 == cur -1 == and if
                        nl for
                            labs r@ 1 - LabelFrames.[]
                            dup LabelFrames.label@ o.x@ == if LabelFrames.frames@ cur! else drop end
                        end
                    elif dup 18 == cur 0 == and if -1 n! drop break
                    elif dup 18 == cur 0 > and if 1 cur+!
                    elif dup 19 == cur 0 > and if -1 cur+!
                    elif dup 17 == if
                        cur 0 < if -1 n! drop break end
                        o.x@ cur 1 - == o.y@ k == and if
                            i 1 + "@" rc-std-call? not if -1 n! drop break end
                            out n 8 * + i ! 1 n+!
                        end
                    end
                    drop
                end
                1 i+!
            end
            labs hfree
            n
        end
    end
end

# A word whose ops can be copied under another name: of a middling size,
# with no definition inside it and no text naming a label.
[* | entry:Entry] -> [* | bool]
word qs-plain?
    dup rc-word-kind? not if drop 0 ret end
    dup Entry.flags@ 0x200215 band if drop 0 ret end
    dup rc-stale-text? if drop 0 ret end
    dup Entry.name@ over Entry.name_len@ "main" s= if drop 0 ret end
    rc-rec dup CodeOps.at@ swap CodeOps.count@
    let p n in
        n 0 == n 400 > or if 0 ret end
        n for
            p r@ 1 - CodeOp.[]
            let o:CodeOp in
                o.kind@ 5 == if 0 ret end
                o.kind@ 0 == if code o.x@ + o.y@ "L_" has-text? if 0 ret end end
            end
        end
        1
    end
end

# A copy of the word for a quotation it is given runs it by name: its own
# qcalls, or a word's it passes it on to (depth of these on the way).
[*, entry:Entry, addr:bool | depth:int] -> [* | bool]
word qs-takes?
    2 pick 0 == over 3 > or if 2drop drop 0 ret end
    2 pick qs-plain? not if 2drop drop 0 ret end
    2 pick rc-load
    rc-wn @ 8 * halloc
    let e ad d refs in
        refs qs-refs 0
        let n i in
            n 0 <= if refs hfree 0 ret end
            while i n < do
                refs i 8 * + dup @ 2 +
                dup ad qs-runs? if 2drop refs hfree 1 ret end
                dup rc-wn @ < if rc-op dup CodeOp.kind@ 7 == if rc-res else drop 0 end else drop 0 end
                dup e == if drop 0 end
                !
                1 i+!
            end
            0
            n for refs r@ 1 - 8 * + @ over if drop elif ad d 1 + qs-takes? if drop 1 end end
            refs hfree
        end
    end
end

# The copy's label for one of the word's (map: how many, then pairs).
[*, map:LabelMap | label:int] -> [* | label:int]
word qs-label
    let m:LabelMap l in
        m.count@ for j in
            m LabelMap.size + j LabelPair.[] dup LabelPair.from@ l == if LabelPair.to@ ret end drop
        end
        new-label
        let new in
            l li-marked? if new li-mark end
            m LabelMap.size + m.count@ LabelPair.[] dup l LabelPair.from! new LabelPair.to!
            1 m.count+!
            new
        end
    end
end

# The op's labels, the copy's.
[*, map:LabelMap | op:CodeOp] -> [*]
word qs-label-op
    let m o:CodeOp in
        o.kind@
        let k in
            k is? [8..12 | 30 | 31] if m o.x@ qs-label o.x! end
            k is? [11 | 12 | 28] if m o.y@ qs-label o.y! end
        end
    end
end

# The word's ops, the copy's: its labels its own, a qcall of the quotation
# a call of the word named a n.
[*, entry:Entry, copy:Entry, a:ptr, n:int | addr:bool] -> [*]
word qs-copy-ops
    let e c a n ad in
        e rc-load
        rc-wn @ 8 * halloc rc-wn @ 2 * LabelPair.size * LabelMap.size + halloc
        let refs map:LabelMap in
            0 map.count!
            refs qs-refs 0 0
            let nr r i in
                rc-out-reset
                while i rc-wn @ < do
                    r nr < and-if refs r 8 * + @ i == end
                    dup if 1 r+! end
                    and-if i 2 + ad qs-runs? end if
                        i rc-at 7 a n 0 rc-out4 rc-at-end
                        3 i+!
                    else
                        i rc-op rc-out
                        rc-ob @ rc-on @ 1 - CodeOp.[]
                        dup CodeOp.kind@ 4 == if dup c CodeOp.x! end
                        map swap qs-label-op
                        1 i+!
                    end
                end
            end
            refs hfree map hfree
        end
        rc-turn
        c rc-save
    end
end

global qs-nw    # the words and the calls reach-index's tables have, those
global qs-nc    # past them the copies' own

# The call, made by cur-def too.
[* | r:CallSite] -> [*]
word qs-call-copy
    let r:CallSite in
        r.by@ 1 band r.name@ r.name_len@ call-add
        cl-tab ncalls @ 1 - CallSite.[] dup CallSite.by@ rot bor CallSite.by!
    end
end

# What the word names besides its ops' calls (cl-tab), named by the copy.
[*, entry:Entry | copy:Entry] -> [*]
word qs-calls
    # (mark-reached makes no tables when each word is written)
    rch-off @ 0 == if reach-index nwords @ qs-nw! ncalls @ qs-nc! end
    cur-def @ ncalls @ 3 pick dict - Entry.size /
    let e c cd n w in
        cur-def c !
        w qs-nw @ < if
            rch-off @ w 1 + 8 * + @
            while dup do dup cl-tab swap 1 - CallSite.[] qs-call-copy 1 - 8 * rch-idx @ + @ end
            drop
        end
        qs-nc @
        while dup n < do
            cl-tab over CallSite.[] dup CallSite.by@ -2 band as Entry e == if qs-call-copy else drop end
            1 +
        end
        drop
        cur-def cd !
    end
end

# A definition of the word's name and [a n] (or [&a n]), in the program after it (flag
# 0x20000000000000: no definition of the program's to those that read it).
[*, entry:Entry, a:ptr, n:int | addr:bool] -> [* | copy:Entry]
word qs-define
    dict nwords @ Entry.[]
    let e:Entry a n ad cp:Entry in
        e cp 128 copy-bytes
        e lw-rec cp lw-rec 64 copy-bytes
        e.name@ e.name_len@ n + 2 + ad +
        let w wn in
            wn halloc
            let t in
                w t e.name_len@ copy-bytes
                t e.name_len@ + '[' u8!
                ad if t e.name_len@ + 1 + '&' u8! end
                a t e.name_len@ + 1 + ad + n copy-bytes
                t wn + 1 - ']' u8!
                nwords nwords @ 1 + !
                cp t wn link-entry
                t hfree
            end
        end
        1 cp.seen!
        0 cp.before!
        cp.flags@ 0x20000000000000 bor cp.flags!
        reached cp dict - Entry.size / + 1 u8!
        # (its record made: not an earlier word's of that number)
        cp rc-rec dup 0 CodeOps.at! 0 CodeOps.count!
        cp rc-irec e rc-irec @ -8 band !
        e cp qs-calls
        cp
    end
end

# The copy's code written after the word's (0: the word is in no slot).
[*, entry:Entry | copy:Entry] -> [* | bool]
word qs-slot
    let e c in
        rc-ns @ for i in
            rc-slots @ i CodeSlot.[] CodeSlot.entry@ e == if
                rc-ns @ rc-scap @ >= if
                    rc-scap rc-scap @ 2 * 256 max !
                    rc-slots rc-slots @ rc-scap @ CodeSlot.size * hrealloc !
                end
                rc-slots @ i 1 + CodeSlot.[]
                let s:CodeSlot in
                    s CodeSlot.size + s rc-ns @ i - 1 - CodeSlot.size * memmove
                    s CodeSlot.size - CodeSlot.end@ dup s.start! s.end! c s.entry!
                end
                rc-ns rc-ns @ 1 + !
                1 ret
            end
        end
        0
    end
end

# Each name the word calls has a definition.
[* | entry:Entry] -> [* | bool]
word qs-named?
    let d in
        nrefs @ for i in
            i refs entry
            let e:Ref in
                e.by@ d == if e.name@ e.name_len@ find-name 0 == if 0 ret end end
            end
        end
        1
    end
end

# The word's copy for a quotation of the word named a n, made when there is
# none yet (0: it has none).
[*, tab:QuotCopies, entry:Entry, a:ptr, n:int | addr:bool] -> [* | copy:Entry]
word qs-copy
    let tab:QuotCopies e a n ad in
        tab.count@ for i in
            i tab.copies[]
            let q:QuotCopy in
                q.of@ e == q.addr@ ad == and if q.name@ q.name_len@ a n s= if reached q.copy@ dict - Entry.size / + 2 u8! q.copy@ ret end end
            end
        end
        tab.count@ 256 >= if 0 ret end
        e ad 0 qs-takes? not if 0 ret end
        # (the error of a name no word has is at its place in the word)
        e qs-named? not if 0 ret end
        # (a slot of its own, or it is read inside another definition)
        0 rc-ns @ for i in rc-slots @ i CodeSlot.[] CodeSlot.entry@ e == or end not if 0 ret end
        e a n ad qs-define
        let c in
            e c qs-slot drop
            tab.count@ tab.copies[]
            let q:QuotCopy in c q.copy! e q.of! a q.name! n q.name_len! ad q.addr! end
            1 tab.count+!
            e c a n ad qs-copy-ops
            c
        end
    end
end

# Op j of the entry's (those read) calls a word with the quotation of a n
# (addr: its address) on top: a call of its copy, when it has one.
[*, tab:QuotCopies, entry:Entry, j:int, a:ptr, n:int | addr:bool] -> [*]
word qs-call
    let tab e j a n ad in
        j rc-wn @ >= if ret end
        j rc-op CodeOp.kind@ 7 != if ret end
        j rc-op rc-res
        let w in
            w 0 == if ret end
            tab w a n ad qs-copy
            let c in
                e rc-load
                c if
                    j rc-op
                    let o:CodeOp in c Entry.name@ o.x! c Entry.name_len@ o.y! 0 o.z! end
                    e rc-save
                end
            end
        end
    end
end

# The entry's calls with a known quotation on top: one it makes just
# before, or (a copy) its own.
[*, tab:QuotCopies | entry:Entry] -> [*]
word qs-word
    let tab:QuotCopies e in
        e rc-load
        0
        let j in
            while j rc-wn @ < do
                j rc-op CodeOp.kind@ 22 == if
                    j rc-quot-at
                    let a n c in
                        c if tab e j c + a n 0 qs-call
                        else
                            j rc-addr-at
                            let b m k in k if tab e j k + b m 1 qs-call end end
                        end
                    end
                end
                1 j+!
            end
        end
        tab.count@ for i in
            i tab.copies[]
            let q:QuotCopy in
                q.copy@ e == if
                    rc-wn @ 8 * halloc
                    let refs in
                        refs qs-refs for r in
                            tab e refs r 8 * + @ 2 + q.name@ q.name_len@ q.addr@ qs-call
                        end
                        refs hfree
                    end
                    ret
                end
            end
        end
    end
end

# It may have such a call: it takes a word's address, or is a copy.
[*, tab:QuotCopies | entry:Entry] -> [* | bool]
word qs-quot?
    let tab:QuotCopies e in
        tab.count@ for i in i tab.copies[] QuotCopy.copy@ e == if 1 ret end end
        e rc-rec CodeOps.at@ e rc-rec CodeOps.count@
        let p n in n for i in p i CodeOp.[] CodeOp.kind@ 22 == if 1 ret end end end
        0
    end
end

# Copies are made for quotations (rc-quot-copies).
[*] -> [* | bool]
word rc-copies?
    opt-o2 @ hot-build? or not rc-inline-ops 0 == or rc-from @ 0 != or text-floor @ 0 != or if 0 ret end
    "quotation-copies" rc-rule-off? not
end

# The calls with a known quotation, of the words the program reaches and of
# the copies made.
[*] -> [*]
word rc-quot-copies
    QuotCopies.size halloc nwords @ qs-nw! ncalls @ qs-nc!
    let tab in
        tab 0 !
        0
        let i in
            while i nwords @ < do
                dict i Entry.[]
                let e in
                    e rc-opt? if
                        tab e qs-quot? if tab e qs-word end
                    end
                end
                1 i+!
            end
        end
        tab hfree
    end
end

# The optimizer's passes over the ops of the words the program reaches.
[*] -> [*]
word rc-optimize
    rc-st @ not if ret end
    opt-nopass @ 7 band 7 == if ret end
    # (the library's eval: no fx-analyse after it)
    opt-nopass @ 1 band 0 == if rc-rsd @ if rc-rsd 0 ! else rc-rs-pre end end
    rc-opt-init
    "reached words" tr-in rc-copies? rch-keep! rch-off 0 ! rch-idx 0 ! mark-reached tr-out
    rch-keep @ if
        0 rch-keep!
        "copies for quotations" tr-in rc-quot-copies tr-out
        rch-idx @ hfree rch-off @ hfree
    end
    opt-nopass @ 1 band 0 == if "loop unrolling" tr-in 0 rc-pass-all tr-out end
    opt-nopass @ 2 band 0 == if "peephole" tr-in 1 rc-pass-all tr-out end
    opt-nopass @ 4 band 0 == if "constant folding" tr-in 2 rc-pass-all tr-out end
    "peephole and folding rounds" tr-in
    opt-nopass @ 6 band 0 == if
        rc-from @
        let i in
            while i nwords @ < do
                dict i Entry.[]
                let e in
                    e rc-opt? if
                        e rc-load
                        0 0
                        let round any in
                            while round 8 < do
                                rc-chg 0 !
                                rc-peephole rc-fold
                                rc-chg @ not if break end
                                1 any!
                                1 round+!
                            end
                            any if e rc-save end
                        end
                    end
                end
                1 i+!
            end
        end
    end
    tr-out
end

# The most ops of a word copied into its callers (0: none).
[*] -> [* | n:int]
word rc-inline-ops
    # (--profile: each word's samples its own)
    opt-o0 @ opt-noai @ or opt-rs @ or opt-leak @ or opt-prof @ or if 0 ret end
    # (-O3's data stack checks: each word's, as the parser's)
    ssa-chk? if 0 ret end
    opt-o2 @ if 16 else 6 end
end

# ---- --hot-words: the words a profile found the program spends its time in
# (l2prof --hot writes the file), inlined at their calls when up
# to 32 ops, as a word called with a constant at -O2

[*] -> [* | p:ptr:rax]
inline :asm hot-ws { lea rax, [rel l2s_vars + 0x1df0] } ;      # the words (address and length each)
[*] -> [* | p:ptr:rax]
inline :asm hot-n { lea rax, [rel l2s_vars + 0x1df8] } ;       # how many

# The words of the file's text, one a line (# starts a comment).
[*, a:ptr | n:int] -> [*]
word hot-read
    over +
    let p e in
        hot-ws @ 0 == if "hot-ws" grow-table hot-ws swap ! end
        while p e < do
            p e line-end
            let q in
                p
                while dup q < and-if dup u8@ '#' != end do 1 + end
                p swap trim-span
                let s t in
                    t s > if
                        hot-ws @ hot-n @ Text.[]
                        let h:Text in s h.at! t s - h.len! end
                        hot-n hot-n @ 1 + !
                    end
                end
                q 1 + p!
            end
        end
    end
end

# A word --hot-words lists.
[* | entry:Entry] -> [* | bool]
word hot-word?
    hot-n @ 0 == if drop 0 ret end
    dup Entry.name@ swap Entry.name_len@
    let a n in
        hot-n @ for
            hot-ws @ r@ 1 - Text.[]
            dup Text.at@ swap Text.len@ a n s= if 1 ret end
        end
        0
    end
end

# A small word copied into its callers (auto-inlining: up to rc-inline-ops ops
# of plain code, not noinline).
[* | entry:Entry] -> [* | bool]
word rc-auto-inline?
    dup rc-word-kind? not if drop 0 ret end
    dup Entry.flags@ 0x40000014 band if drop 0 ret end
    # (-O2: a call with a constant on top gets a copy of a larger word,
    # where the constant folds into its code)
    rc-inline-ops dup 16 >= sc-top-k? and if drop 32 end
    # (--hot-words: a word it lists, up to 32 ops too)
    dup 0 > if over hot-word? if 32 max end end
    let e lim in
        lim 0 == if 0 ret end
        e rc-copying? if 0 ret end
        e rc-stale-text? if 0 ret end
        e rc-rec dup CodeOps.at@ swap CodeOps.count@ 0
        let p n c in
            n 0 == if 0 ret end
            0
            let i in
                while i n < do
                    p i CodeOp.[]
                    let o:CodeOp in
                        o.kind@
                        let k in
                            # (a C call or a word's address: one op, and
                            # a variadic call's count before it another)
                            k 22 == if
                                while i 1 + n < and-if p i 1 + CodeOp.[] CodeOp.kind@ 23 != end do 1 i+! end
                                1 i+!
                            end
                            k is? [4 | 15 | 23] not if
                                1 c+!
                                c lim > if 0 ret end
                                k is? [20 | 22] not if k 7 == if
                                    o.x@ o.y@ rc-name-id is? [46..48] if 0 ret end
                                else
                                    k is? [3 | 8..13 | 16..19] not if 0 ret end
                                end end
                            end
                        end
                    end
                    1 i+!
                end
            end
            1
        end
    end
end

# The definition written right after slot i's, the text between them
# blank lines and comments (0: none, or one not seen: rename-labels gives
# its label another name).
[* | i:int] -> [* | entry:Entry]
word rc-next-label
    opt-align @ if drop 0 ret end
    rc-slots @ over CodeSlot.[] CodeSlot.end@
    let i from in
        i 1 +
        let j in
            while j rc-ns @ < do
                rc-slots @ j CodeSlot.[]
                let s:CodeSlot in
                    code from + code s.start@ +
                    let a e in
                        while a e < do
                            a u8@ is? [32 | 9 | 10] if
                                1 a+!
                            else
                                a u8@ ';' != if 0 ret end
                                a e line-end a!
                            end
                        end
                    end
                    s.entry@ Entry.label@ 0 >= if
                        s.entry@ Entry.seen@ if s.entry@ else 0 end ret
                    end
                    s.end@ from!
                end
                1 j+!
            end
        end
        0
    end
end

# rc-slot, its time the definition's emission, counted as the code from
# its ops', the assembly pass's and (-O3) the SSA form's.
[* | entry:Entry] -> [*]
word tr-slot
    # (the SSA form's setup and its plan of register calls, made at its
    # first definition: a phase of its own)
    ssa-on? if ssa-ready @ not if "SSA setup and register plan" tr-in ssa-setup tr-out end end
    let e in
        tr @ TimeState.emit_t@ tr @ TimeState.asm_t@ tr-tsc
        let p0 a0 t0 in
            e rc-slot
            tr-tsc t0 - tr @ TimeState.emit_t@ p0 - tr @ TimeState.asm_t@ a0 -
            let el pe ae in
                e tr-def-slot DefTime.emit.addr dup @ el + !
                "code from the ops" pe tr-took
                "assembly pass" ae tr-took
                opt-o3 @ if "SSA form" el pe - ae - 0 max tr-took end
            end
        end
    end
end

# The line at p, of the code that ends the output, has the name for its
# label when it is a label wr_NAME.
[*, p:ptr, end:ptr, name:ptr | len:int] -> [*]
word wr-relabel
    let p en a n in
        p en line-end 1 -
        let q in
            p 3 + q < and-if p 3 "wr_" s= q u8@ ':' == and end not if ret end
            p n + q en q - memmove
            a p n copy-bytes
            on on @ p n + q - + !
        end
    end
end

# An :asm word's register entry (wr_NAME, ad-wr-emit) in the word's code,
# written from start on: a block of its own for drop-unused (block), its
# place kept for the crash handler; taken out when no call is made to it
# (ssa-decl-ra).
[*, entry:Entry, start:int | block:int] -> [*]
word ad-wr-split
    let e st bk in
        e ad-rec dup 0 == if drop ret end
        dup AsmDecl.flags@ 2 band 0 == if drop ret end
        AsmDecl.wrl@ str-text 5 - swap 5 + swap
        let a n in
            obuf @ on @ + obuf @ st +
            let en p in
                while p en < do
                    # (a renamed definition's has its old name still: wr-rename)
                    e Entry.flags@ 64 band if p en a n wr-relabel obuf @ on @ + en! end
                    p n + en < and-if p n + u8@ ':' == end and-if p n a n s= end
                    if
                        p obuf @ -
                        let at in
                            # (taken out: no place for rename-labels to write to)
                            e ad-rec ssa-decl-ra 0 == if e ad-rec -1 AsmDecl.wrat! on at ! ret end
                            e ad-rec e Entry.flags@ 64 band if -1 else at end AsmDecl.wrat!
                            e at crash-rpos!
                            bk dce-cur @ 0 != and if
                                e at dce-rblock-begin
                                # (the word's own block ends where it begins)
                                dce-blk @ dce-nb @ 2 - CodeBlock.[] at CodeBlock.end!
                            end
                        end
                        ret
                    end
                    p en line-end 1 + p!
                end
            end
        end
    end
end

# No one takes an event of the emission (a subscription to others, such as
# program.parsed, is no reason to emit; --check tells neither
# program.emitted nor program.built).
[*] -> [* | bool]
word emission-quiet?
    ev-quiet? if 1 ret end
    "optimization.begin" ev-taken? "optimization.end" ev-taken? or if 0 ret end
    "dce.eliminate" ev-taken? "emit.section" ev-taken? or if 0 ret end
    "word.compile.end" ev-taken? "compile.end" ev-taken? or not
end

# --check with nothing asked for that is made from the program's code:
# none is written (what is checked is the ops, before it).
[*] -> [* | bool]
word check-only?
    "--check" given? not opt-asm @ or opt-ir @ or ct-main? or if 0 ret end
    emission-quiet? opt-verbose @ 1 < and opt-irrep @ 0 == and opt-prev @ not and opt-cfg @ 1 != and
end

# rc-assemble without the code, for check-only?: the optimizer's passes
# (the words the program reaches are those its rewritten ops name).
[*] -> [*]
word rc-checked
    rc-off @ if ret end
    pure-check
    rc-optd @ if rc-optd 0 ! else rc-optimize end
    rc-off 1 !
    mark-reached
end

# The program's code: the parse's output, each slot's text replaced by
# the code of the definition's ops (written after it, then moved to its
# place); a definition the program does not reach is left out (see
# mark-reached), and each one written is a block drop-unused reads.
[*] -> [*]
word rc-assemble 0 rc-assemble-at end

# A program with a callback it does not use runs as one without (see
# put-threads-init).
[*] -> [*]
word callbacks-used
    c-cbs @ not if ret end
    nwords @ for i in
        dict i Entry.[] Entry.flags@ 0x200000 band if reached i + u8@ if ret end end
    end
    c-cbs 0 !
end

# That of the output from start on (the library's eval: the
# text's, its definitions from rc-from on).
[* | start:int] -> [*]
word rc-assemble-at
    rc-off @ if drop ret end
    ic-apply
    # (before the folding runs their calls)
    pure-check
    rc-optd @ if rc-optd 0 ! else rc-optimize end
    rc-off 1 !
    sc-act rc-cache? !
    # (the optimizer's rewrites may call words the parse did not)
    # (without dead code removal, an inline word's code is a block too:
    # dropped when nothing names it, its calls all copied; but --debug's code
    # calls one defined after it)
    mark-reached dce-unreached dce-reset hot-plan
    dce-on? if callbacks-used end
    dce-on? if 1 elif opt-wt @ if 0 else 2 end
    crash-rpos-reset
    on @ 4095 + -4096 band on @
    let start blocks fb stop in
        # (written from fb on, at the offsets it will have from start)
        obuf code fb + start - ! on start !
        start 0
        let prev i in
            while i rc-ns @ < do
                rc-slots @ i CodeSlot.[]
                let s:CodeSlot in
                    code prev + s.start@ prev - put-bytes
                    s.entry@ dup Entry.label@ 0 >= if
                        blocks over dce-blocked?
                        let e bk in
                            bk if e on @ dce-block-begin end
                            rc-plain? if ao-next i rc-next-label ! end
                            on @ e tr @ if tr-slot else rc-slot end
                            # (a plain build's tail calls are the optimizer's)
                            dup rc-plain? if drop else tail-jumps end
                            e swap bk ad-wr-split
                            bk if dce-block-end end
                        end
                    else
                        drop
                    end
                    s.end@ prev!
                end
                1 i+!
            end
            blocks hot-wr-end
            code prev + stop prev - put-bytes
        end
        code start + code fb + on @ start - memmove
        obuf code !
    end
    sc-act 0 !
end

# ---- Dead code: the words the program does not use left out ----------------
#
# The words main reaches (and the program's own _start, and the words kept
# whole by preserve), through the words each one's body calls or points to
# (its ops, once the optimizer has rewritten them) and the names after
# `call` in an :asm body, are the program's: the others are not written.  Then
# the code of a word written but no longer named (every call of it copied
# inline) goes: a word's code is kept when it is main, _start or preserve, or
# when its label is named outside the words' code (the start, compile-time
# code's text, and its data that stays: l2s_data.sl) or in a word's code kept.  Neither without main, in a
# library, with --no-dce, nor (the second) with --word-table.

[*] -> [* | p:ptr:rax]
inline :asm dce-blk { lea rax, [rel l2s_vars + 0x2910] } ;      # the blocks: entry, start, end, the bytes
[*] -> [* | p:ptr:rax]
inline :asm dce-nb { lea rax, [rel l2s_vars + 0x2918] } ;       # dropped before it (CodeBlock), how
[*] -> [* | p:ptr:rax]
inline :asm dce-bcap { lea rax, [rel l2s_vars + 0x2920] } ;     # many, the room
[*] -> [* | p:ptr:rax]
inline :asm dce-eb { lea rax, [rel l2s_vars + 0x2928] } ;       # each entry's block, plus 1 (0: none)
[*] -> [* | p:ptr:rax]
inline :asm dce-cur { lea rax, [rel l2s_vars + 0x2930] } ;      # the block being written, plus 1
[*] -> [* | p:ptr:rax]
inline :asm rch-stk { lea rax, [rel l2s_vars + 0x2938] } ;      # the words reached whose calls are not
[*] -> [* | p:ptr:rax]
inline :asm rch-sp { lea rax, [rel l2s_vars + 0x2940] } ;       # followed yet, how many
[*] -> [* | p:ptr:rax]
inline :asm rch-idx { lea rax, [rel l2s_vars + 0x2948] } ;      # the calls (cl-tab) by caller: their
[*] -> [* | p:ptr:rax]
inline :asm rch-off { lea rax, [rel l2s_vars + 0x2950] } ;      # numbers, each caller's first
[*] -> [* | p:ptr:rax]
inline :asm dce-ht { lea rax, [rel l2s_vars + 0x2958] } ;       # the labels: (text, length, entry) by
[*] -> [* | p:ptr:rax]
inline :asm dce-hcap { lea rax, [rel l2s_vars + 0x2960] } ;     # hash (LabelOwner), and how many
[*] -> [* | p:ptr:rax]
inline :asm dce-kept { lea rax, [rel l2s_vars + 0x2968] } ;     # the blocks kept (a byte each)
[*] -> [* | p:ptr:rax]
inline :asm dce-work { lea rax, [rel l2s_vars + 0x2970] } ;     # the blocks kept whose code is not read
[*] -> [* | p:ptr:rax]
inline :asm dce-wn { lea rax, [rel l2s_vars + 0x2978] } ;       # yet, how many
[*] -> [* | p:ptr:rax]
inline :asm rc-from { lea rax, [rel l2s_vars + 0x2990] } ;      # the first entry the optimizer's passes
                                        # read (the library's eval: the text's)
[*] -> [* | p:ptr:rax]
inline :asm ct-keep-out { lea rax, [rel l2s_vars + 0x2998] } ;  # the next macro ct-invoke runs adds its
                                        # output to the running macro's
[*] -> [* | p:ptr:rax]
inline :asm opt-libdce { lea rax, [rel l2s_vars + 0x29a0] } ;   # --library-dce: a library's dead code left
                                        # out (its roots its preserve words)
[*] -> [* | p:ptr:rax]
inline :asm dce-nmd { lea rax, [rel l2s_vars + 0x2980] } ;      # the labels written after the words (the
[*] -> [* | p:ptr:rax]
inline :asm dce-ran { lea rax, [rel l2s_vars + 0x2988] } ;      # syscall's, a C function's) named (a byte
                                        # an entry), when drop-unused ran

# Words are left out (main defined, not a library; or a library
# built with --library-dce; not --no-dce).
[*] -> [* | bool]
word dce-on?
    "main" find-name 0 != opt-lib @ not and dce-lib? or no-dce @ not and
end

# A library built with --library-dce: its words those its preserve
# words reach (main and _start no roots).
[*] -> [* | bool]
word dce-lib? opt-lib @ opt-libdce @ and end

# Marked reached now (not before): its calls followed later.
[* | entry:Entry] -> [* | bool]
word reach-push
    let t in
        reached t dict - Entry.size / +
        dup u8@ if drop 0 ret end
        1 u8!
        rch-stk @ rch-sp @ 8 * + t !
        rch-sp rch-sp @ 1 + !
        1
    end
end

# entry, or 0: a word a reached one calls or points to (an immediate word
# runs as it is read: no call, but its address).
[* | entry:Entry] -> [*]
word reach-call
    let t:Entry in
        t 0 == if ret end
        t.flags@ 0x1000001 band 1 == if ret end
        t reach-push not if reached t dict - Entry.size / + 2 u8! end
    end
end

# la ln is the label of the name a n (w_ and the name as
# put-mangled writes it).
[*, a:ptr, n:int, la:ptr | ln:int] -> [* | bool]
word label-of?
    let a n la ln in
        ln 3 < if 0 ret end
        la 2 "w_" s= not if 0 ret end
        n 0 == if ln 3 == and-if la 2 + u8@ 'a' == end ret end
        2
        let p in
            a u8@ is? ['0'..'9'] if
                la p + u8@ '_' != if 0 ret end
                1 p+!
            end
            0
            let i in
                while i n < do
                    a i + u8@
                    let c in
                        c is_alnum? c '_' == or if
                            p ln >= if 0 ret end
                            la p + u8@ c != if 0 ret end
                            1 p+!
                        else
                            p 3 + ln > if 0 ret end
                            la p + u8@ '_' != if 0 ret end
                            la p + 1 + u8@ c 4 shr hex_char != if 0 ret end
                            la p + 2 + u8@ c 15 band hex_char != if 0 ret end
                            3 p+!
                        end
                    end
                    1 i+!
                end
            end
            p ln ==
        end
    end
end

# The word an :asm body calls by that name, or by its label
# (w_ and the name), reached.
[*, addr:ptr | n:int] -> [*]
word reach-name
    let a n in
        a n find-name
        dup 0 == n 2 > and if
            a 2 "w_" s= if
                drop 0
                0
                let r i in
                    while i nwords @ < r 0 == and do
                        dict i Entry.[]
                        let e in
                            e Entry.seen@ if
                                e Entry.name@ e Entry.name_len@ a n label-of? if e r! end
                            end
                        end
                        1 i+!
                    end
                    r
                end
            end
        end
        dup if reach-push drop else drop end
    end
end

# The words an :asm body calls or names: the name after each `call` (a
# space before and after it).
[*, addr:ptr | n:int] -> [*]
word reach-asm
    dce-lib? if reach-asm-labels ret end
    # (a word's label named otherwise too: `lea rax, [rel w_NAME]`, `jmp
    # w_NAME`, `dq w_NAME`)
    over over reach-asm-labels
    0
    let a n i in
        while i 4 + n < do
            a i + 4 "call" s=
            i 0 == or-if a i + 1 - u8@ c-space? end and
            a i + 4 + u8@ c-space? and if
                i 4 +
                let q in
                    while q n < and-if a q + u8@ is? [32 | 9] end do 1 q+! end
                    q
                    let s in
                        while q n < and-if
                            a q + u8@ dup c-space? not over ';' != and swap ']' != and
                        end do
                            1 q+!
                        end
                        q s > if a s + q s - reach-name end
                    end
                end
            end
            1 i+!
        end
    end
end

# (a library built with --library-dce) the words of each w_ label
# the body names, called or not (an entry's lea of a word's address).
[*, a:ptr | n:int] -> [*]
word reach-asm-labels
    0
    let a n i in
        while i 2 + n < do
            a i + 2 "w_" s=
            i 0 == or-if a i + 1 - u8@ dce-label-char? not end and if
                i
                let q in
                    while q n < and-if a q + u8@ dce-label-char? end do 1 q+! end
                    a i + q i - reach-name
                    q i!
                end
            else
                1 i+!
            end
        end
    end
end

# entry, or 0: the word of the name an op 7 has (the one rc-res found, but
# where it is not the name's: see rc-callee).
[* | op:CodeOp] -> [* | entry:Entry]
word reach-callee
    # (from the optimizer on, each found once)
    rch-keep @ if dup rc-res drop end
    let o:CodeOp in
        o.z@ 62 shr 1 == if
            o.z@ 0x7fffffffffff band as Entry
            dup if dup Entry.flags@ 4 band 0 == over Entry.kind@ 0 == and if ret end end
            drop
        end
        o.x@ o.y@ find-name
    end
end

# The words its ops call (the optimizer's rewrites too).
[* | entry:Entry] -> [*]
word reach-ops
    dict - Entry.size /
    dup rc-dcap @ >= if drop ret end
    rc-defs @ swap CodeOps.[] dup CodeOps.at@ swap CodeOps.count@
    let p n in
        p 0 == if ret end
        n for
            p n r@ - CodeOp.[]
            dup CodeOp.kind@ 7 == if
                reach-callee reach-call
            else
                drop
            end
        end
    end
end

# A clone has no code: its name is another label of its original's, which is
# reached with it (b-clone).
[* | entry:Entry] -> [*]
word reach-clone
    let e:Entry in
        e.label@ 0 >= if ret end
        nalias @ for
            aliases nalias @ r@ - LabelAlias.[]
            let al:LabelAlias in
                al.name@ str-text e.name@ e.name_len@ s= if al.entry@ reach-push drop end
            end
        end
    end
end

global rch-keep     # reach-index's tables stay after mark-reached

# The calls (cl-tab) by caller, each caller's in their order: rch-off's cell
# i + 1 the first of entry i, plus 1 (0: none), rch-idx's cell of a call the
# one after it.
[*] -> [*]
word reach-index
    rch-off nwords @ 1 + 8 * dup halloc dup rot 0 memset_bytes !
    rch-idx ncalls @ 1 max 8 * halloc !
    rch-off @ rch-idx @ ncalls @
    let off idx i in
        while i 0 > do
            cl-tab i 1 - CallSite.[] CallSite.by@ as ptr dict - Entry.size / 1 + 8 * off +
            let c in
                idx i 1 - 8 * + c @ !
                c i !
            end
            -1 i+!
        end
    end
end

# An inline word whose code is only in its callers: not main, not kept
# whole (preserve), its address not taken (no code of it is written).
[* | entry:Entry] -> [* | bool]
word inline-only?
    let e:Entry in
        e.kind@ 2 == e.flags@ 0x800000 band 0 == and e.flags@ 128 band 0 != or
        e.flags@ 0x1000200 band 0 == and
        dup if e.name@ e.name_len@ "main" s= not and end
    end
end

[* | entry:Entry] -> [*]
word reach-start reach-push drop end

# The words main reaches marked (every word, without main, in a
# library, or with --no-dce; but for the words made for a body that was
# replaced: those only when another reaches them).
[*] -> [*]
word mark-reached
    md-stales
    dce-on? not md-stale @ 0 == and if reached nwords @ 2 memset_bytes ret end
    reached nwords @ 0 memset_bytes
    reach-index
    rch-stk nwords @ 1 max 8 * halloc ! rch-sp 0 !
    dce-on? not if
        nwords @ for i in
            dict i Entry.[] dup Entry.flags@ 0x4000000000000 band 0 == if reach-push drop else drop end
        end
    elif dce-lib? not if
        "main" find-name reach-push drop
        # (a _start of the program's own is one too)
        "_start" find-name dup if reach-push drop else drop end
        # (and the words ct-program-at-start was given)
        &reach-start each-start
    end
    # (and the words kept whole, preserve: the walk starts at them too)
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e Entry.flags@ 512 band e Entry.seen@ 0 != and if e reach-push drop end
            end
            1 i+!
        end
    end
    while rch-sp @ 0 > do
        rch-sp rch-sp @ 1 - !
        rch-stk @ rch-sp @ 8 * + @
        let e in
            rch-off @ e dict - Entry.size / 1 + 8 * + @
            let s in
                # (not the calls its ops make: those as the optimizer left
                # them, below)
                while s do
                    cl-tab s 1 - CallSite.[]
                    dup CallSite.by@ 1 band rch-raw @ 0 == e Entry.flags@ 0x400000 band 0 == or and if drop else dup CallSite.name@ swap CallSite.name_len@ find-name reach-call end
                    rch-idx @ s 1 - 8 * + @ s!
                end
            end
            e Entry.flags@ 16 band if
                e Entry.asmtext@ dup if str-text reach-asm else drop end
            end
            e reach-ops
            nalias @ if e reach-clone end
        end
    end
    rch-stk @ hfree
    rch-keep @ not if rch-idx @ hfree rch-off @ hfree end
end

# The definitions the program does not reach not written (their
# labels none).
[*] -> [*]
word dce-unreached
    0
    let i in
        while i nwords @ < do
            reached i + u8@ 0 == if dict i Entry.[] -1 Entry.label! end
            1 i+!
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm dce-rb { lea rax, [rel l2s_vars + 0x1e08] } ;      # each definition's -O3 register body's block (its number + 1; 0: in the word's)

# The entries dce-eb and dce-rb have room for, for n: by the thousand, as
# each eval that defines a word has more of them (arrays of just their size
# would each time be too large for the place of the last ones).
[* | n:int] -> [* | room:int]
inline word dce-room 1023 + -1024 band end

# No blocks yet, no entry's block.
[*] -> [*]
word dce-reset
    dce-nb 0 ! dce-cur 0 ! dce-xcap 0 !
    nwords @ 1 + dce-room
    let n in
        dce-eb @ 0 == dce-ebn @ dce-room n != or if
            dce-eb @ if dce-eb @ hfree dce-rb @ hfree end
            dce-eb n 8 * halloc !
            dce-rb n 8 * halloc !
        end
    end
    dce-eb @ nwords @ 1 + 8 * 0 memset_bytes
    dce-rb @ nwords @ 1 + 8 * 0 memset_bytes
    dce-ebn nwords @ 1 + !
end

# The block's code before the pass over it, kept for what it names, the words
# it calls are kept though the pass drops the calls (code after a jump).
[*, addr:ptr | n:int] -> [*]
word dce-text-before
    let a n in
        dce-xcap @ dce-cur @ < if
            dce-bcap @ dce-cur @ max 256 max
            let c in
                dce-xcap @ 0 == if c Text.size * halloc else dce-xt @ c Text.size * hrealloc end dce-xt swap !
                dce-xt @ dce-xcap @ Text.[] c dce-xcap @ - Text.size * 0 memset_bytes
                dce-xcap c !
            end
        end
        dce-xt @ dce-cur @ 1 - Text.[]
        let x:Text in
            n halloc dup a n memmove x.at! n x.len!
        end
    end
end

# A definition's -O3 register body begins: a block of its
# own (kept when wr_ and its name is read), so a stub nothing calls goes.
[*, entry:Entry | start:int] -> [*]
word dce-rblock-begin
    dce-cur @ 0 == if drop drop ret end
    dce-block-end dce-rblock-new
end

# That block, no other open.
[*, entry:Entry | start:int] -> [*]
word dce-rblock-new
    dce-nb @ dce-bcap @ >= if
        dce-bcap dce-bcap @ 2 * 256 max !
        dce-blk @ if dce-blk @ dce-bcap @ CodeBlock.size * hrealloc else dce-bcap @ CodeBlock.size * halloc end
        dce-blk swap !
    end
    dce-blk @ dce-nb @ CodeBlock.[]
    let e st b:CodeBlock in
        e b.entry! st b.start! st b.end! 0 b.gone!
        dce-nb dce-nb @ 1 + !
        dce-cur dce-nb @ !
        e dict - Entry.size /
        dup dce-ebn @ < if 8 * dce-rb @ + dce-nb @ ! else drop end
    end
end

# A definition's code begins (a block).
[*, entry:Entry | start:int] -> [*]
word dce-block-begin
    dce-nb @ dce-bcap @ >= if
        dce-bcap dce-bcap @ 2 * 256 max !
        dce-blk @ if dce-blk @ dce-bcap @ CodeBlock.size * hrealloc else dce-bcap @ CodeBlock.size * halloc end
        dce-blk swap !
    end
    dce-blk @ dce-nb @ CodeBlock.[]
    let e st b:CodeBlock in
        e b.entry! st b.start! st b.end! 0 b.gone!
        dce-nb dce-nb @ 1 + !
        dce-cur dce-nb @ !
        e dce-in-block
    end
end

# The definition's code is the block's being written.
[* | entry:Entry] -> [*]
word dce-in-block
    dce-cur @ 0 == if drop ret end
    dict - Entry.size /
    # (a word defined since the maps were made: none)
    dup dce-ebn @ >= if drop ret end
    8 * dce-eb @ + dce-cur @ !
end

# The block's code ends.
[*] -> [*]
word dce-block-end
    dce-blk @ dce-cur @ 1 - CodeBlock.[] on @ CodeBlock.end!
    dce-cur 0 !
end

[*, addr:ptr | n:int] -> [* | h:int]
word dce-hash
    1469598103
    let a n h in
        n for
            h a n + r@ - u8@ bxor 1099511628211 * h!
        end
        h
    end
end
wrapping

# entry, or 0: the definition whose label it is.
[*, addr:ptr | n:int] -> [* | entry:Entry]
word dce-look
    let a n in
        a n dce-hash dce-hcap @ 1 - band
        begin
            dce-ht @ over LabelOwner.[]
            let i s:LabelOwner in
                s.entry@ 0 == if 0 ret end
                s.name_len@ n == if
                    s.name@ n a n s= if s.entry@ ret end
                end
                i 1 + dce-hcap @ 1 - band
            end
        again
    end
end

# Its label (the first of a text kept).
[*, addr:ptr, n:int | entry:Entry] -> [*]
word dce-label-add
    let a n e in
        a n dce-hash dce-hcap @ 1 - band
        begin
            dce-ht @ over LabelOwner.[]
            let i s:LabelOwner in
                s.entry@ 0 == if
                    a s.name! n s.name_len! e s.entry!
                    ret
                end
                s.name_len@ n == if
                    s.name@ n a n s= if ret end
                end
                i 1 + dce-hcap @ 1 - band
            end
        again
    end
end

# Two words whose labels are the same (`a-` and `a_2d`: both w_a_2d, as
# put-mangled keeps `_`) would be one block of code, the other's calls
# going to it: an error naming both.  The words seen with code of their own:
# not externs, consts, macros or compile-only ones.
[*] -> [*]
word label-clash-check
    256 smap_new 0
    let sm i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e label-clash-entry? if
                    e Entry.name_len@ 3 * 4 + halloc
                    let b in
                        e Entry.name@ e Entry.name_len@ b mangle-at
                        let ln in
                            sm b ln smap_find
                            if
                                let o:Entry in
                                    o.name@ o.name_len@ e Entry.name@ e Entry.name_len@ s= not if
                                        o e b ln label-clash-fail
                                    end
                                end
                            else
                                drop sm b ln e smap_set drop
                            end
                        end
                        b hfree
                    end
                end
            end
            1 i+!
        end
        sm smap_free
    end
end

# A word seen with code of its own (a word, an inline word or an :asm
# word; not an extern or a compile-only word).
[* | entry:Entry] -> [* | bool]
word label-clash-entry?
    dup Entry.seen@ 0 == if drop 0 ret end
    dup extern? if drop 0 ret end
    dup Entry.flags@ 4 band if drop 0 ret end
    Entry.kind@ is? [0 | 2]
end

[*, first:Entry, second:Entry, label:ptr | label-n:int] -> [*]
word label-clash-fail
    ct-tb-n @
    let f:Entry sc:Entry la ln s in
        "[emission-symbol-collision] words '" tb-append f.name@ f.name_len@ tb-append
        "' and '" tb-append sc.name@ sc.name_len@ tb-append
        "' have the same label " tb-append la ln tb-append "; rename one" tb-append
        s tb-take str-text
        ltok-file @ 0 == if fail end
        ltok-at fail-at
    end
end noreturn

# w_ and the name, as put-name writes it, at dst.
[*, addr:ptr, n:int | dst:ptr] -> [* | n:int]
word mangle-at
    let a n d in
        d 'w' u8! d 1 + '_' u8!
        n 0 == if d 2 + 'a' u8! 3 ret end
        2
        let k in
            a u8@ is? ['0'..'9'] if d k + '_' u8! 1 k+! end
            0
            let i in
                while i n < do
                    a i + u8@
                    dup is_alnum? over '_' == or if
                        d k + swap u8! 1 k+!
                    else
                        d k + '_' u8!
                        dup 4 shr hex_char d k + 1 + swap u8!
                        15 band hex_char d k + 2 + swap u8!
                        3 k+!
                    end
                    1 i+!
                end
            end
            k
        end
    end
end

# The entry's code a block: blocks 1, every word's; 2, an inline one's
# (see inline-only?).
[*, blocks:int | entry:Entry] -> [* | bool]
word dce-blocked?
    swap dup 1 == if 2drop 1 ret end
    2 == if inline-only? else drop 0 end
end

# block+1, or 0.
[* | entry:Entry] -> [* | int]
word dce-block-of
    dict - Entry.size /
    dup dce-ebn @ >= if drop 0 ret end
    8 * dce-eb @ + @
end

# entry, or 0: its block kept, its code to be read (a label written after
# the words: named).
[* | entry:Entry] -> [*]
word dce-keep
    dup 0 == if drop ret end
    dup dce-block-of dup 0 == if drop dict - Entry.size / dce-nmd @ + 1 u8! ret end
    nip
    1 - dce-keep-block
end

# Block b (from 0) kept, its code to be read.
[* | b:int] -> [*]
word dce-keep-block
    dce-kept @ over + dup u8@ if 2drop ret end
    1 u8!
    dce-work @ dce-wn @ 8 * + swap !
    dce-wn dce-wn @ 1 + !
end

# entry, or 0: its -O3 register body kept (its block, else the word's).
[* | entry:Entry] -> [*]
word dce-rkeep
    dup 0 == if drop ret end
    dup dict - Entry.size / dup dce-ebn @ < if 8 * dce-rb @ + @ else drop 0 end
    dup 0 == if drop dce-keep ret end
    nip 1 - dce-keep-block
end

# A byte of a label (for the names read in the code).
[* | c:int] -> [* | bool]
word dce-label-char?
    dup is_alnum? over '_' == or over '$' == or over '.' == or over '@' == or swap '?' == or
end

# A name in the code: the block of the word it labels kept
# (w_ and its name, wr_ and it, or a --leak-check LA and its number).
[*, addr:ptr | n:int] -> [*]
word dce-name
    let a n in
        n 3 < if ret end
        a u8@ 'w' == a 1 + u8@ '_' == and if
            a n dce-look dce-keep ret
        end
        # (-O3's register body, wr_ and the name: a block of its own,
        # after the stub's)
        a u8@ 'w' == a 1 + u8@ 'r' == and a 2 + u8@ '_' == and if
            a 1 + 'w' u8!
            a 1 + n 1 - dce-look
            a 1 + 'r' u8!
            dce-rkeep ret
        end
        opt-leak @ a u8@ 'L' == and a 1 + u8@ 'A' == and if
            0 2
            let v i in
                while i n < do
                    a i + u8@ dup is? ['0'..'9'] not if drop ret end
                    '0' - v 10 * + v!
                    1 i+!
                end
                v nwords @ < if dict v Entry.[] dce-keep end
            end
        end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm dce-cls { lea rax, [rel l2s_vars + 0x4730] } ;      # 256 bytes, 1 for a label's (dce-label-char?), made once

# dce-cls made.
[*] -> [*]
word dce-cls-init
    dce-cls @ if ret end
    256 halloc dup 0 == if "out of memory" l2s-die end
    let t in
        0
        let ch in
            while ch 256 < do
                ch is? ['0'..'9' | 'a'..'z' | 'A'..'Z' | '_' | '$' | '.' | '@' | '?']
                t ch + swap u8!
                1 ch+!
            end
        end
        dce-cls t !
    end
end

# The next run of label bytes (dce-label-char?, dce-cls) from i that
# dce-name may take (3 bytes or more, starting w_, wr or LA), skipping from a
# ; to the end of its line when strip; s = n at the end.
[*, addr:ptr, n:int, i:int | strip:bool] -> [*, s:int | len:int]
:asm dce-next-name {
    mov r10, [r12]
    mov rcx, [r12 + 8]
    mov rdx, [r12 + 16]
    mov rsi, [r12 + 24]
    add r12, 16
    mov r11, [rel l2s_vars + 0x4730]
    mov r8, rcx
    lea r9, [rdx - 17]
    mov eax, 0x77777777
    movd xmm1, eax
    pshufd xmm1, xmm1, 0
    mov eax, 0x5f5f5f5f
    movd xmm2, eax
    pshufd xmm2, xmm2, 0
    mov eax, 0x72727272
    movd xmm3, eax
    pshufd xmm3, xmm3, 0
    mov eax, 0x3b3b3b3b
    movd xmm4, eax
    pshufd xmm4, xmm4, 0
    mov eax, 0x4c4c4c4c
    movd xmm5, eax
    pshufd xmm5, xmm5, 0
    mov eax, 0x41414141
    movd xmm6, eax
    pshufd xmm6, xmm6, 0
.block:
    cmp rcx, r9
    jg .tail
    movdqu xmm0, [rsi + rcx]
    movdqu xmm7, [rsi + rcx + 1]
    movdqa xmm8, xmm7
    movdqa xmm9, xmm7
    pcmpeqb xmm7, xmm2
    pcmpeqb xmm8, xmm3
    pcmpeqb xmm9, xmm6
    por xmm7, xmm8
    movdqa xmm8, xmm0
    pcmpeqb xmm8, xmm1
    pand xmm7, xmm8
    movdqa xmm8, xmm0
    pcmpeqb xmm8, xmm5
    pand xmm9, xmm8
    pcmpeqb xmm0, xmm4
    por xmm0, xmm7
    por xmm0, xmm9
    pmovmskb eax, xmm0
    test eax, eax
    jnz .some
    add rcx, 16
    jmp .block
.some:
    bsf eax, eax
    add rcx, rax
    movzx eax, byte [rsi + rcx]
.at:
    cmp al, 59
    je .comment
    ; (the start of a run: after another byte)
    cmp rcx, r8
    je .run
    movzx eax, byte [rsi + rcx - 1]
    cmp byte [r11 + rax], 0
    je .run
.skip1:
    inc rcx
    jmp .block
.comment:
    test r10, r10
    jz .skip1
.line:
    inc rcx
    cmp rcx, rdx
    jae .none
    cmp byte [rsi + rcx], 10
    jne .line
    jmp .block
.tail:
    cmp rcx, rdx
    jae .none
    movzx eax, byte [rsi + rcx]
    cmp al, 59
    je .at
    cmp al, 119
    je .at
    cmp al, 76
    je .at
    inc rcx
    jmp .tail
.run:
    mov rdi, rcx
.in:
    movzx eax, byte [rsi + rcx]
    cmp byte [r11 + rax], 0
    je .end
    inc rcx
    cmp rcx, rdx
    jb .in
.end:
    mov rax, rcx
    sub rax, rdi
    cmp rax, 3
    jb .block
    mov [r12 + 8], rdi
    mov [r12], rax
    jmp .out
.none:
    mov [r12 + 8], rdx
    mov qword [r12], 0
.out:
}
;

# The names in the text read (after a ; on a line, not
# when strip).
[*, addr:ptr, n:int | strip:bool] -> [*]
word dce-scan
    dce-cls-init
    let a n strip in
        0
        begin
            a n rot strip dce-next-name
            over n >= if 2drop ret end
            over a + over dce-name
            +
        again
    end
end

# The labels of the words written, by hash (dce-look), their
# text in the arena.
[*] -> [* | arena:ptr]
word dce-labels
    0 0
    let i size in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e dce-block-of e extern-label? or if e Entry.name_len@ 3 * 4 + size+! end
            end
            1 i+!
        end
        nalias @ for
            aliases nalias @ r@ - LabelAlias.[] LabelAlias.name@ @ 3 * 4 + size+!
        end
        dce-hcap 1024 !
        while dce-hcap @ nwords @ nalias @ + 2 * < do dce-hcap dce-hcap @ 2 * ! end
        dce-ht dce-hcap @ LabelOwner.size * halloc !
        dce-ht @ dce-hcap @ LabelOwner.size * 0 memset_bytes
        size 1 max halloc
        let arena in
            arena
            let p in
                # (a definition seen and not renamed: its label w_ and its
                # name; an alias names the entry's label too)
                0 i!
                while i nwords @ < do
                    dict i Entry.[]
                    let e in
                        e dce-block-of e extern-label? or
                        e Entry.seen@ 0 != and e Entry.flags@ 64 band 0 == and if
                            e Entry.name@ e Entry.name_len@ p mangle-at
                            p swap e dce-label-add
                            e Entry.name_len@ 3 * 4 + p+!
                        end
                    end
                    1 i+!
                end
                nalias @ for
                    aliases nalias @ r@ - LabelAlias.[]
                    let al:LabelAlias in
                        al.entry@ dce-block-of if
                            al.name@ str-text p mangle-at
                            p swap al.entry@ dce-label-add
                            al.name@ @ 3 * 4 + p+!
                        end
                    end
                end
                # (the built-in syscall's, written after the words)
                "w_syscall" dict dce-label-add
            end
            arena
        end
    end
end

# The next string the text names from i on, as the code does ([rel Sk], or
# [rel Sk + N], an offset -O3 folded into it):
# j past its number; j = n when there is none.
[*, addr:ptr, n:int | i:int] -> [*, j:int | k:int]
:asm str-ref-next {
    mov rcx, [r12]
    mov rdx, [r12 + 8]
    mov rsi, [r12 + 16]
    add r12, 8
.top:
    lea rax, [rcx + 6]
    cmp rax, rdx
    jae .none
    cmp byte [rsi + rcx], 91
    jne .next
    cmp dword [rsi + rcx + 1], 0x206c6572
    jne .next
    cmp byte [rsi + rcx + 5], 83
    jne .next
    add rcx, 6
    mov r8, rcx
    xor eax, eax
.dig:
    cmp rcx, rdx
    jae .none
    movzx r9d, byte [rsi + rcx]
    sub r9d, 48
    cmp r9d, 10
    jae .end
    imul rax, rax, 10
    add rax, r9
    inc rcx
    jmp .dig
.end:
    cmp rcx, r8
    je .top
    cmp byte [rsi + rcx], 93
    je .ref
    cmp byte [rsi + rcx], 32
    jne .top
.ref:
    mov [r12 + 8], rcx
    mov [r12], rax
    jmp .out
.next:
    inc rcx
    jmp .top
.none:
    mov [r12 + 8], rdx
    mov qword [r12], 0
.out:
}
;

# A byte a string, nonzero when the code written names it; 0 (all of
# them written) when no dead code was dropped.
[*] -> [* | used:ptr]
word str-used
    dce-ran @ 0 == nstrings @ 0 == or if 0 ret end
    nstrings @ halloc
    dup nstrings @ 0 memset_bytes
    0
    let used i in
        begin
            obuf @ on @ i str-ref-next
            let j k in
                j on @ >= if used ret end
                k nstrings @ < if used k + 1 u8! end
                j i!
            end
        again
    end
end

# A byte for each of the count cells the code names by the text and their
# number ("[rel flt_"): nonzero when it does; 0 (all are written) when no dead
# code was dropped.
[*, text:ptr, n:int | count:int] -> [* | used:ptr]
word refs-used
    dce-ran @ 0 == if 2drop drop 0 ret end
    dup halloc dup 2 pick 0 memset_bytes 0
    let a n count used i in
        begin
            obuf @ i + on @ i - a n text-find let k in
                k 0 < if used ret end
                i k + n + i!
            end
            0 while i on @ < and-if obuf @ i + u8@ is? ['0'..'9'] end do
                10 * obuf @ i + u8@ '0' - + 1 i+!
            end
            dup count < if used + 1 u8! else drop end
        again
    end
end

# A label written after the words is: the built-in
# syscall's (unless drop-unused found nothing naming it), a C function's
# (see put-extern-labels).
[* | entry:Entry] -> [* | bool]
word dce-named?
    dce-ran @ 0 == if drop 1 ret end
    dict - Entry.size / dce-nmd @ + u8@ 0 !=
end

# The code of the words nothing names any more dropped (see above).
[*] -> [*]
word drop-unused
    data-free
    dce-ran 0 !
    dce-nb @ 0 == if ret end
    opt-wt @ if ret end
    dce-nmd @ if dce-nmd @ hfree end
    dce-nmd nwords @ 1 max halloc !
    dce-nmd @ nwords @ 1 max 0 memset_bytes
    dce-ran 1 !
    dce-labels data-units
    dce-kept dce-nb @ halloc !
    dce-kept @ dce-nb @ 0 memset_bytes
    dce-work dce-nb @ 8 * halloc ! dce-wn 0 !
    # (main, _start and the words kept whole)
    0
    let i in
        while i nwords @ < do
            dict i Entry.[]
            let e in
                e dce-block-of if
                    e Entry.name@ e Entry.name_len@ "main" s= e Entry.name@ e Entry.name_len@ "_start" s= or dce-lib? not and
                    e Entry.flags@ 512 band 0 != or if e dce-keep end
                end
            end
            1 i+!
        end
    end
    dce-lib? not if &dce-keep each-start end
    # (the text outside the words' code, and compile-time code's)
    0 0
    let prev b in
        while b dce-nb @ < do
            dce-blk @ b CodeBlock.[]
            let r:CodeBlock in
                obuf @ prev + r.start@ prev - 2dup 0 dce-scan 0 data-scan
                r.end@ prev!
            end
            1 b+!
        end
        obuf @ prev + on @ prev - 2dup 0 dce-scan 0 data-scan
    end
    du-tab @ not if ct-data ct-data-n @ 0 dce-scan end
    ct-pre ct-pre-n @ 2dup 0 dce-scan 0 data-scan
    begin
        du-next dup if 2dup 0 dce-scan 0 data-scan continue end 2drop
        dce-wn @ 0 > not if break end
        dce-wn dce-wn @ 1 - !
        dce-work @ dce-wn @ 8 * + @
        let wb in
            dce-blk @ wb CodeBlock.[]
            dup CodeBlock.start@ obuf @ + swap CodeBlock.end@ over obuf @ - - 2dup 1 dce-scan data-code-scan
            wb dce-xcap @ < if
                dce-xt @ wb Text.[] dup Text.at@ swap Text.len@ dup if 1 dce-scan else 2drop end
            end
        end
    again
    # (the code kept moved down over the code dropped)
    0 0
    let b gone in
        while b dce-nb @ < do
            dce-blk @ b CodeBlock.[]
            let r:CodeBlock in
                gone r.gone!
                dce-kept @ b + u8@ 0 == if
                    r.end@ r.start@ - gone+!
                end
            end
            1 b+!
        end
        gone 0 > if
            0 0
            let prev w in
                0 b!
                while b dce-nb @ < do
                    dce-blk @ b CodeBlock.[]
                    let r:CodeBlock in
                        dce-kept @ b + u8@ 0 == if
                            obuf @ w + obuf @ prev + r.start@ prev - memmove
                            r.start@ prev - w+!
                            r.end@ prev!
                        end
                    end
                    1 b+!
                end
                obuf @ w + obuf @ prev + on @ prev - memmove
                on w on @ prev - + !
            end
            # (the labels' places: in a block dropped none, else as far
            # down as the code dropped before them)
            0
            let i in
                while i nwords @ < do
                    dict i Entry.[]
                    let e in
                        e Entry.label@ 0 >= if
                            e dce-block-of
                            dup if
                                1 -
                                dce-kept @ over + u8@ if
                                    dce-blk @ swap CodeBlock.[] CodeBlock.gone@ e Entry.label@ swap - e swap Entry.label!
                                else
                                    drop e -1 Entry.label!
                                end
                            else
                                drop
                                0 0
                                let k sh in
                                    while k dce-nb @ < do
                                        dce-blk @ k CodeBlock.[]
                                        let r:CodeBlock in
                                            r.end@ e Entry.label@ <= dce-kept @ k + u8@ 0 == and if
                                                r.end@ r.start@ - sh+!
                                            end
                                        end
                                        1 k+!
                                    end
                                    e Entry.label.addr dup @ sh - !
                                end
                            end
                        end
                    end
                    1 i+!
                end
            end
            pushed -1 ! lit-end -1 !
        end
    end
    # (the register bodies' labels the crash handler names: in their
    # blocks, gone with them)
    0
    let i in
        while i crash-rcap @ < i dce-ebn @ < and do
            crash-rpos @ i 8 * + dup @ 0 >= dce-rb @ i 8 * + @ 0 != and if
                dce-rb @ i 8 * + @ 1 -
                dce-kept @ over + u8@ if
                    dce-blk @ swap CodeBlock.[] CodeBlock.gone@ over @ swap - !
                else
                    drop -1 !
                end
            else
                drop
            end
            1 i+!
        end
    end
    # (and those rename-labels writes to: a word renamed or cloned by
    # compile-time code is kept when a later one has its name)
    0
    let i in
        while i nwords @ < i dce-ebn @ < and do
            dce-rb @ i 8 * + @ dict i Entry.[] ad-rec
            let bn r:AsmDecl in
                bn 0 != r 0 != and if
                    r.wrat@ 0 >= if
                        dce-kept @ bn + 1 - u8@ if
                            r.wrat@ dce-blk @ bn 1 - CodeBlock.[] CodeBlock.gone@ - r.wrat!
                        else
                            -1 r.wrat!
                        end
                    end
                end
            end
            1 i+!
        end
    end
    hfree
    vb-ao-drop
    dce-ht @ hfree dce-kept @ hfree dce-work @ hfree
end
