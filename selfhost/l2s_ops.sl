# Of l2s.sl, the compiler, which imports this file in its place: bodies as ops, the stack
# cache, calls written in place.

# ---- Runtime bodies as ops --------------------------------------------------
#
# A runtime definition's body is compiled to a list of ops, and its code is
# written from them once the whole program is read.  An op (CodeOp) is its
# kind and up to three values:
#
#   0 A N     text: N bytes of the parse's output, from its offset A
#   1         push rax
#   2         pop rax
#   3 V       push the integer V
#   4 E       the label of definition E
#   5 E       definition E, read while this one was: its code here
#   6 A N     an :asm body copied here (its address and length; its fourth
#             value the word's entry)
#   7 A N     a call of the word named by the N bytes at A (the word of
#             that name once the program is read: a word called, an
#             :asm body or an inline word's ops copied)
#   8 L       a jump to label L when the value it pops is 0
#   9 L       a jump to label L
#  10 L       label L
#  11 L E     a for loop's start (L its loop's label, E past its end)
#  12 L E     a for loop's end
#  13         a for loop's counter dropped (a break out of it)
#  14         ret
#  15         the body's end: its return
#  16 K N     string S<K> of N bytes pushed (its address, then N)
#  17 D K     the address of cell K of the let frame D frames out
#  18 N       a let frame of N cells entered
#  19         a let frame left
#
# (an op 3's fourth value is 2 for a float's bits)
#
# Ops 7 to 15 are made in a plain build (not --debug, --coverage,
# --annotate-asm, --profile, --leak-check, --check-rstack or
# --check-dstack, whose code is the parse's): then a word's body is
# its ops, and its code is written from them.
#
# While a definition is read, the text its body writes still goes to the
# parse's output (code), and the ops say what of it goes where.  The
# definitions read at the top level are slots of that output (where their
# text starts and ends, 24 bytes each): rc-assemble writes the program's
# code with each slot's text replaced by the code of its ops.  Each
# definition's ops are kept by its entry's number (address and count, 16
# bytes each).

[*] -> [* | p:ptr:rax]
inline :asm rc-ops { lea rax, [rel l2s_vars + 0x2000] } ;      # the ops being made: their address,
[*] -> [* | p:ptr:rax]
inline :asm rc-n { lea rax, [rel l2s_vars + 0x2008] } ;        # count and capacity
[*] -> [* | p:ptr:rax]
inline :asm rc-cap { lea rax, [rel l2s_vars + 0x2010] } ;
[*] -> [* | p:ptr:rax]
inline :asm rc-mark { lea rax, [rel l2s_vars + 0x2018] } ;     # where the text not in an op yet starts
[*] -> [* | p:ptr:rax]
inline :asm rc-cur { lea rax, [rel l2s_vars + 0x2020] } ;      # the definition being read (0: none)
[*] -> [* | p:ptr:rax]
inline :asm rc-defs { lea rax, [rel l2s_vars + 0x2028] } ;     # the definitions' ops, and the table's
[*] -> [* | p:ptr:rax]
inline :asm rc-dcap { lea rax, [rel l2s_vars + 0x2030] } ;     # capacity (entries)
[*] -> [* | p:ptr:rax]
inline :asm rc-slots { lea rax, [rel l2s_vars + 0x2038] } ;    # the slots: their address, count and
[*] -> [* | p:ptr:rax]
inline :asm rc-ns { lea rax, [rel l2s_vars + 0x2040] } ;       # capacity
[*] -> [* | p:ptr:rax]
inline :asm rc-scap { lea rax, [rel l2s_vars + 0x2048] } ;
[*] -> [* | p:ptr:rax]
inline :asm rc-stk { lea rax, [rel l2s_vars + 0x2050] } ;      # the definitions whose reading another
[*] -> [* | p:ptr:rax]
inline :asm rc-sp { lea rax, [rel l2s_vars + 0x2058] } ;       # interrupted (OpenCode), how many
[*] -> [* | p:ptr:rax]
inline :asm rc-start { lea rax, [rel l2s_vars + 0x2060] } ;    # the top-level definition's text's start
[*] -> [* | p:ptr:rax]
inline :asm rc-off { lea rax, [rel l2s_vars + 0x2068] } ;      # the ops are not made (code written)
[*] -> [* | p:ptr:rax]
inline :asm rc-st { lea rax, [rel l2s_vars + 0x2070] } ;       # ops 7 to 15 made (a plain build)
[*] -> [* | p:ptr:rax]
inline :asm rc-mute { lea rax, [rel l2s_vars + 0x2078] } ;     # no ops made (an inline word's text read again)
[*] -> [* | p:ptr:rax]
inline :asm rc-sfx { lea rax, [rel l2s_vars + 0x2080] } ;      # the inline copy being written, plus 1 (0: none)
[*] -> [* | p:ptr:rax]
inline :asm rc-inl { lea rax, [rel l2s_vars + 0x2088] } ;      # inline copies written so far
[*] -> [* | p:ptr:rax]
inline :asm rc-istk { lea rax, [rel l2s_vars + 0x2090] } ;     # the inline words being copied (64 at most),
[*] -> [* | p:ptr:rax]
inline :asm rc-isp { lea rax, [rel l2s_vars + 0x2098] } ;      # how many
[*] -> [* | p:ptr:rax]
inline :asm rc-ep { lea rax, [rel l2s_vars + 0x20a0] } ;       # the body being written: its ops,
[*] -> [* | p:ptr:rax]
inline :asm rc-en { lea rax, [rel l2s_vars + 0x20a8] } ;       # their count,
[*] -> [* | p:ptr:rax]
inline :asm rc-ei { lea rax, [rel l2s_vars + 0x20b0] } ;       # the op being written
[*] -> [* | p:ptr:rax]
inline :asm rc-dep { lea rax, [rel l2s_vars + 0x20b8] } ;      # inline copies around it

[*] -> [* | p:ptr:rax]
inline :asm opt-noai { lea rax, [rel l2s_vars + 0x20d0] } ;    # --no-auto-inline
[*] -> [* | p:ptr:rax]
inline :asm opt-noasm { lea rax, [rel l2s_vars + 0x20d8] } ;   # --no-asm-opt
[*] -> [* | p:ptr:rax]
inline :asm opt-nodedup { lea rax, [rel l2s_vars + 0x20e0] } ; # --no-string-dedup
[*] -> [* | p:ptr:rax]
inline :asm rc-info { lea rax, [rel l2s_vars + 0x20e8] } ;     # what each :asm word's body is (by entry
[*] -> [* | p:ptr:rax]
inline :asm rc-icap { lea rax, [rel l2s_vars + 0x20f0] } ;     # number, 8 bytes each), and the table's capacity

# A definition's text is being made into ops.
[*] -> [* | bool]
word rc? rc-cur @ 0 != and-if obuf @ code == end end

# Ops 7 to 15 are made.
[*] -> [* | bool]
word rc-st? rc? if rc-st @ else 0 end end

# A plain build (its words' code written from their ops).
[*] -> [* | bool]
word rc-plain?
    # (4, ct-program-call-lines', is taken from the ops' places here too)
    opt-debug @ opt-annot @ 3 band opt-rs @ or opt-ds @ or ssa-plain? not and or not
end

# :asm words copied into their callers when small (not --no-auto-inline,
# not --leak-check, which names them).
[*] -> [* | bool]
word rc-auto? opt-noai @ not opt-leak @ not and end

# The stack cache writes the code (not -O0, --no-peephole or
# --no-auto-inline).
[*] -> [* | bool]
word rc-cache? rc-st @ and-if opt-nopass @ 2 band 0 == opt-noai @ not and opt-cov @ not and end end

# In decimal, signed.
[* | n:int] -> [*]
word put-sdec
    dup 0 < if
        dup 0x8000000000000000 == if drop "-9223372036854775808" put ret end
        "-" put neg
    end
    put-dec
end

# A float literal pushed, from its data (flt_N, one per value, numbered as the
# code takes them).
[* | bits:int] -> [*]
word rc-flt
    -1 0
    let v at i in
        while i flt-n @ < do
            flt-tab @ i 8 * + @ v == if i at! flt-n @ i! else 1 i+! end
        end
        at 0 < if
            flt-n @ flt-cap @ >= if
                flt-cap flt-cap @ 2 * 16 max !
                flt-tab @ 0 == if flt-cap @ 8 * halloc else flt-tab @ flt-cap @ 8 * hrealloc end
                flt-tab swap !
            end
            flt-tab @ flt-n @ 8 * + v !
            flt-n @ at! flt-n flt-n @ 1 + !
        end
        "    ; push float from flt_" put at put-dec nl
        "    sub r12, 8" say
        "    mov rax, [rel flt_" put at put-dec "]" say
        "    mov [r12], rax" say
    end
end

# The float literals' data.
[*] -> [*]
word put-flts
    flt-n @ not if ret end
    "[rel flt_" flt-n @ refs-used 1
    let used first in
        flt-n @ for i in
            used if used i + u8@ else 1 end if
                first if "align 8" say 0 first! end
                "flt_" put i put-dec ": dq " put flt-tab @ i 8 * + @ put-hex nl
            end
        end
        used if used hfree end
    end
end

# Pushed, without the stack cache.
[* | v:int] -> [*]
word rc-lit
    "    ; push " put dup put-sdec nl
    "    sub r12, 8" say
    dup is? [-2147483648..2147483647] if
        "    mov qword [r12], " put put-sdec nl
    else
        "    mov rax, " put put-sdec nl
        "    mov [r12], rax" say
    end
end

# An :asm body's line starts with a label (name:).
[*, addr:ptr | n:int] -> [* | bool]
word rc-label-line?
    trim-blanks
    let a n in
        0
        let i in
            while i n < and-if
                a i + u8@
                let c in c is_alnum? c '_' == or c '.' == or c '$' == or c '@' == or end
            end do
                1 i+!
            end
            i 0 > i n < and and-if a i + u8@ ':' == end
        end
    end
end

# Its :asm body is copied into its callers when small (no ret before its end,
# no label, nothing of rsp, no jump (out of the body: a tail jump's target
# would return past the caller), up to 8 lines but ret).
[* | entry:Entry] -> [* | bool]
word rc-asm-small?
    dup Entry.asmtext@ 0 == if drop 0 ret end
    Entry.asmtext@ str-text
    let a n in
        a n asm-returns-early? if 0 ret end
        a n + a 0
        let e p count in
            while p e < do
                p e line-end
                let q in
                    p q trim-span
                    let s t in
                        t s > and-if s t ret-line? not end if
                            s t s - rc-label-line? if 0 ret end
                            s u8@ is? ['j' | 'J'] if 0 ret end
                            s t has-rsp? if 0 ret end
                            1 count+!
                            count 8 > if 0 ret end
                        end
                    end
                    q 1 + p!
                end
            end
        end
        1
    end
end

# What its body is (computed once): 2 copied into its
# callers when small.
[* | entry:Entry] -> [* | info:int]
word rc-ainfo
    dup dict - Entry.size /
    let e i in
        i rc-icap @ >= if
            i 1024 + rc-icap @ 2 * max
            let c in
                rc-info rc-info @ c 8 * hrealloc !
                rc-info @ rc-icap @ 8 * + c rc-icap @ - 8 * 0 fill-bytes
                rc-icap c !
            end
        end
        rc-info @ i 8 * +
        let r in
            r @ 1 band not if
                e rc-asm-small? if 2 else 0 end 1 bor
                r swap !
            end
            r @
        end
    end
end

# An :asm word copied into its callers (inline, or small).
[* | entry:Entry] -> [* | bool]
word rc-asm-inline?
    dup Entry.flags@ 16 band not if drop 0 ret end
    dup Entry.flags@ 128 band if drop 1 ret end
    rc-auto? if rc-ainfo 2 band 0 != else drop 0 end
end

# A line of an :asm body copied (the names of words after call and global as
# their labels, an extern of the runtime's label a comment).
[*, addr:ptr | n:int] -> [*]
word rc-asm-line
    let a n in
        a n "call " has-text? a n "global " has-text? or a n "extern " has-text? or not if
            a n put nl ret
        end
        a n trim-blanks
        let ta tn in
            tn 7 > and-if ta 7 "extern " s= end if
                ta 7 + tn 7 - trim-blanks
                let na nn in
                    na nn rc-runtime-symbol? if
                        a ta a - put "; extern " put na nn put " (defined by the runtime)" say
                        ret
                    end
                end
            end
        end
        0
        let i in
            while i n < do
                a i + n i - rc-keyword
                dup 0 > if
                    let k in
                        a i + k put
                        k i+!
                        # (the name after it)
                        i
                        let j in
                            while j n < and-if a j + u8@ dup is_alnum? swap '_' == or end do 1 j+! end
                            a i + j i - rc-word-ref
                            j i!
                        end
                    end
                else
                    drop
                    a i + 1 put
                    1 i+!
                end
            end
        end
        nl
    end
end

# At a keyword (call, global or extern, after no letter,
# digit or _, then blanks and a name's first letter or _): the length up
# to that name, else 0.
[*, addr:ptr | n:int] -> [* | k:int]
word rc-keyword
    let a n in
        a u8@ 'c' == if 4 elif a u8@ 'g' == if 6 elif a u8@ 'e' == if 6 else 0 end
        let k in
            k 0 == k n >= or if 0 ret end
            a k "call" s= a k "global" s= or a k "extern" s= or not if 0 ret end
            a 1 - u8@ dup is_alnum? swap '_' == or if 0 ret end
            k
            let j in
                while j n < and-if a j + u8@ is? [' ' | '\t'] end do 1 j+! end
                j k == j n >= or if 0 ret end
                a j + u8@ dup is_alpha? swap '_' == or not if 0 ret end
                j
            end
        end
    end
end

# A name in an :asm line: a word's label (not an extern's or a
# register's), else as written.
[*, addr:ptr | n:int] -> [*]
word rc-word-ref
    let a n in
        a n find-name
        let e in
            # (a function pointer's word: its label is wanted, see extern-label?)
            e and-if e extern? if e Entry.body@ as ExternSig fnptr-extern? else 1 end a n rc-register? not and end if
                e extern? if e Entry.flags.addr dup @ 0x1000000 bor ! end
                a n put-name
            else
                a n put
            end
        end
    end
end

# An x86 register's name (any case).
[*, addr:ptr | n:int] -> [* | bool]
word rc-register?
    let a n in
        n 1 < n 4 > or if 0 ret end
        ct-tb-n @
        let s in
            n for
                a n + r@ - u8@
                dup is? ['A'..'Z'] if 32 + end
                tb-byte
            end
            ct-tb s + n
            let b m in
                " rax eax ax al ah rbx ebx bx bl bh rcx ecx cx cl ch rdx edx dx dl dh rsi esi si sil rdi edi di dil rbp ebp bp bpl rsp esp sp spl r8 r8d r8w r8b r9 r9d r9w r9b r10 r10d r10w r10b r11 r11d r11w r11b r12 r12d r12w r12b r13 r13d r13w r13b r14 r14d r14w r14b r15 r15d r15w r15b rip "
                let ra rn in
                    ct-tb-n s !
                    ' ' tb-byte b m tb-append ' ' tb-byte
                    ra rn ct-tb s + m 2 + has-text?
                    ct-tb-n s !
                end
            end
        end
    end
end

# A label of the runtime's (an extern of it is a comment).
[*, addr:ptr | n:int] -> [* | bool]
word rc-runtime-symbol?
    let a n in
        a n "sys_argc" s= a n "sys_argv" s= or a n "dstack" s= or a n "dstack_top" s= or
        a n "rstack" s= or a n "rstack_top" s= or a n "l2_tls_on" s= or a n "__tls_main" s= or
        a n "list_capture_sp" s= or a n "list_capture_stack" s= or a n "data_start" s= or a n "data_end" s= or
    end
end

# Its :asm body in place (no ret, no blank line).
[* | entry:Entry] -> [*]
word rc-asm-copy 0 rc-asm-copy-from end

# Its :asm body in place without its first skip lines.
[*, entry:Entry | skip:int] -> [*]
word rc-asm-copy-from
    swap Entry.asmtext@ str-text il-fresh over +
    let skip p e in
        while p e < do
            p e line-end
            let q in
                p q trim-span
                let s t in
                    t s > and-if s t ret-line? not end if
                        skip 0 > if
                            -1 skip+!
                        else
                            q p -
                            dup 0 > if p over + 1 - u8@ 13 == if 1 - end end
                            p swap rc-asm-line
                        end
                    end
                end
                q 1 + p!
            end
        end
    end
end

# A call of the word (of its name once the program is read; of
# this one when that is compile-time code).
[* | entry:Entry] -> [*]
word rc-word
    let e:Entry in
        7 e.name@ e.name_len@ rc-put
        rc-mute @ not if rc-ops @ rc-n @ 1 - CodeOp.[] e CodeOp.z! end
    end
end

# entry, or 0: the word an op 7 calls.
[* | op:CodeOp] -> [* | entry:Entry]
word rc-callee
    dup CodeOp.x@ over CodeOp.y@ find-name
    let o:CodeOp e in
        e if
            e Entry.flags@ 4 band e Entry.kind@ is? [1 | 4 | 5 | 6] or
            o.z@ 0 != and if o.z@ else e end
        else
            o.z@
        end
    end
end

# A copy of the name, kept (compile-time memory: a failed eval gives it back).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word rc-name
    let a n in
        n 1 max ct-alloc dup a n memmove n
    end
end

# An op at the end of the list.
[*, kind:int, a:any | b:any] -> [*]
word rc-add
    rc-mute @ if drop drop drop ret end
    rc-n @ rc-cap @ >= if
        rc-cap rc-cap @ 2 * !
        rc-ops rc-ops @ rc-cap @ CodeOp.size * hrealloc !
        opt-cfg @ if rc-ln rc-ln @ rc-cap @ 8 * hrealloc ! end
    end
    opt-cfg @ if rc-ln @ rc-n @ 8 * + opt-ov @ tc-checks? or opt-annot @ 12 band or if ov-place else cfg-place end cfg-mark @ bor ! end
    rc-ops @ rc-n @ CodeOp.[]
    let k a b p:CodeOp in
        k p.kind! a p.x! b p.y! 0 p.z!
    end
    rc-n rc-n @ 1 + !
end

# The text written since the last op, an op of its own.
[*] -> [*]
word rc-flush
    rc-mute @ if rc-mark on @ ! ret end
    on @ rc-mark @ < if rc-mark on @ ! end
    on @ rc-mark @ > if
        0 rc-mark @ on @ rc-mark @ - rc-add
        rc-mark on @ !
    end
end

# An op after the text before it.
[*, kind:int, a:any | b:any] -> [*]
word rc-put
    let k a b in
        rc-flush
        k a b rc-add
        # (a call in a match's guard: no pattern of the peephole's takes it: a
        # guard is its match's, not the definition's ops)
        k 7 == rc-fence @ 0 != and if 0 on @ 0 rc-add end
    end
end

[*] -> [* | p:ptr:rax]
inline :asm rc-fence { lea rax, [rel l2s_vars + 0x3648] } ;    # a match's guard being read (see rc-put)

# op, or 0: the last op, when no text follows it.
[*] -> [* | op:CodeOp]
word rc-last
    rc-flush
    rc-n @ 0 == if 0 ret end
    rc-ops @ rc-n @ 1 - CodeOp.[]
end

# Where --debug, --check-rstack, --check-dstack and --annotate-asm copied an
# inline word as its call was read.  A plain build copies it once the program is
# read, so a definition of the name that comes later, or one of a higher
# priority, is the one copied; these copies are put right then (ic-apply).
struct InlineCopy
    field host ptr              # the definition it is in (0: done with)
    field word ptr              # the word copied
    field from int              # its first op, and where in the parse's output
    field from_at int           # its text starts (an op's text may start before)
    field to int                # the op after it, and where its text ends
    field to_at int
end

global ic-tab
global ic-n
global ic-op            # ic-final's op

# A copy of the word was just made, from op `from` and the output's `at` on.
[*, entry:Entry, from:int | at:int] -> [*]
word ic-note
    ic-tab @ 0 == if "ic-tab" grow-table ic-tab! end
    ic-tab @ ic-n @ InlineCopy.[]
    let e from at c:InlineCopy in
        rc-cur @ c.host!  e c.word!  from c.from!  at c.from_at!  rc-n @ c.to!  on @ c.to_at!
    end
    1 ic-n+!
end

# The word that a call of entry is once the program is read.
[* | entry:Entry] -> [* | entry:Entry]
word ic-final
    ic-op @ 0 == if CodeOp.size ct-alloc ic-op! end
    ic-op @
    let e:Entry o:CodeOp in e.name@ o.x!  e.name_len@ o.y!  e o.z!  o rc-callee end
end

# The copy's ops taken out of its definition's, a call of the word in their
# place (op 7).  A definition read inside it stays.
[* | copy:InlineCopy] -> [*]
word ic-replace
    let c:InlineCopy in
        c.host@ rc-rec opt-cfg @ if c.host@ rc-dl-slot @ else 0 end
        let r:CodeOps places in
            r.at@ r.count@ dup 3 + CodeOp.size * halloc 0
            places if r.count@ 3 + 8 * halloc else 0 end
            0
            let ops n new m newp i in
                while i n <= do
                    i c.from@ == if
                        # (the part of a text before the copy)
                        i n < if ops i CodeOp.[] else 0 end
                        let o:CodeOp in
                            o and-if o.kind@ 0 == o.x@ c.from_at@ < and end if
                                new m CodeOp.[]
                                let t:CodeOp in
                                    0 t.kind! o.x@ t.x! c.from_at@ o.x@ - o.y@ min t.y! 0 t.z!
                                end
                                newp if newp m 8 * + places i 8 * + @ ! end
                                1 m+!
                            end
                        end
                        new m CodeOp.[]
                        let t:CodeOp in
                            7 t.kind!  c.word@ Entry.name@ t.x!  c.word@ Entry.name_len@ t.y!  c.word@ t.z!
                        end
                        newp if newp m 8 * + i n < if places i 8 * + @ else 0 end ! end
                        1 m+!
                    end
                    i n < if
                        ops i CodeOp.[]
                        let o:CodeOp in
                            # (the op after it: a text's part behind the copy, or not its)
                            i c.from@ < i c.to@ > or o.kind@ 5 == or
                            i c.to@ == o.kind@ 0 != o.x@ o.y@ + c.to_at@ > or and or
                            if
                                new m CodeOp.[]
                                let t:CodeOp in
                                    o.kind@ t.kind! o.x@ t.x! o.y@ t.y! o.z@ t.z!
                                    i c.to@ == o.kind@ 0 == and o.x@ c.to_at@ < and if
                                        c.to_at@ t.x!  o.x@ o.y@ + c.to_at@ - t.y!
                                    end
                                end
                                newp if newp m 8 * + places i 8 * + @ ! end
                                1 m+!
                            end
                        end
                    end
                    1 i+!
                end
                ops hfree new r.at! m r.count!
                newp if places hfree c.host@ rc-dl-slot newp ! end
            end
        end
    end
end

# The copies in the definition, up to number `last`, put right: the last one
# first, so that the places of those before it stay, and an outer one before
# those in it.
[*, host:Entry | last:int] -> [*]
word ic-host
    # (where the copy put right last begins)
    1 62 shl dup
    let h last lim lim_at in
        while last 0 >= do
            ic-tab @ last InlineCopy.[]
            let c:InlineCopy in
                c.host@ h == if
                    c.to@ lim < c.to@ lim == c.to_at@ lim_at <= and or if
                        c.word@ ic-final c.word@ != if
                            c ic-replace  c.from@ lim!  c.from_at@ lim_at!
                        end
                    end
                    0 c.host!
                end
            end
            -1 last+!
        end
    end
end

# The program is read: the copies made while it was read (inline words, and
# in these builds :asm words) of a word that is not its name's in the end become
# calls of the one that is.
[*] -> [*]
word ic-apply
    ic-n @ 1 -
    let i in
        while i 0 >= do
            ic-tab @ i InlineCopy.[]
            let c:InlineCopy in
                c.host@ if c.word@ ic-final c.word@ != if c.host@ i ic-host end end
            end
            -1 i+!
        end
    end
    0 ic-n!
    rc-st @ if ret end
    # (an :asm word's: only when some is not its name's word)
    0 0
    let some i in
        while i nwords @ < do
            dict i Entry.[]
            let e:Entry in
                e.asm@ if e ic-final e != if 1 some! break end end
            end
            1 i+!
        end
        some not if ret end
    end
    rc-from @
    let i in
        while i nwords @ < do
            dict i Entry.[] rc-rec
            let r:CodeOps in
                r.count@ for
                    r.at@ r@ 1 - CodeOp.[]
                    let o:CodeOp in
                        o.kind@ 6 == if o.z@ else 0 end
                        let e:Entry in
                            e if e ic-final e != if 7 o.kind!  e.name@ o.x!  e.name_len@ o.y! end end
                        end
                    end
                end
            end
            1 i+!
        end
    end
end

# The definition's ops begin, with its label.
[* | entry:Entry] -> [*]
word rc-begin
    let e in
        rc-cur @ if
            rc-flush
            5 e 0 rc-add
            rc-stk @ 0 == if rc-stk 64 OpenCode.size * halloc ! end
            rc-sp @ 64 >= if "definitions read inside definitions nested too deep" die end
            rc-stk @ rc-sp @ OpenCode.[]
            let s:OpenCode in
                rc-ops @ s.ops! rc-n @ s.count! rc-cap @ s.cap! rc-cur @ s.entry! rc-ln @ s.places!
            end
            rc-sp rc-sp @ 1 + !
        else
            rc-start on @ !
            rc-st rc-plain? !
        end
        rc-ops 64 CodeOp.size * halloc ! rc-n 0 ! rc-cap 64 !
        opt-cfg @ if rc-ln 64 8 * halloc ! end
        rc-cur e !
        rc-mark on @ !
        4 e 0 rc-add
    end
end

# Where the definition's ops are kept.
[* | entry:Entry] -> [* | rec:CodeOps]
word rc-rec
    dict - Entry.size /
    let i in
        i rc-dcap @ >= if
            i 1024 + rc-dcap @ 2 * max
            let c in
                rc-defs rc-defs @ c CodeOps.size * hrealloc !
                rc-defs @ rc-dcap @ CodeOps.[] c rc-dcap @ - CodeOps.size * 0 fill-bytes
                rc-dcap c !
            end
        end
        rc-defs @ i CodeOps.[]
    end
end

# The definition's ops end (its text written).
[*] -> [*]
word rc-end
    rc? not if ret end
    rc-flush
    # (as many as there are: most definitions have few)
    rc-n @ 2 * rc-cap @ <= if rc-ops rc-ops @ rc-n @ CodeOp.size * hrealloc ! end
    rc-cur @ rc-rec
    let r:CodeOps in
        r.at@ if r.at@ hfree end
        rc-ops @ r.at! rc-n @ r.count!
    end
    opt-cfg @ if rc-cur @ rc-dl-slot rc-ln @ ! end
    rc-sp @ if
        rc-sp rc-sp @ 1 - !
        rc-stk @ rc-sp @ OpenCode.[]
        let s:OpenCode in
            rc-ops s.ops@ ! rc-n s.count@ ! rc-cap s.cap@ ! rc-cur s.entry@ ! rc-ln s.places@ !
        end
        rc-mark on @ !
    else
        rc-ns @ rc-scap @ >= if
            rc-scap rc-scap @ 2 * 256 max !
            rc-slots rc-slots @ rc-scap @ CodeSlot.size * hrealloc !
        end
        rc-slots @ rc-ns @ CodeSlot.[]
        let s:CodeSlot in
            rc-start @ s.start! on @ s.end! rc-cur @ s.entry!
        end
        rc-ns rc-ns @ 1 + !
        rc-cur 0 !
    end
end

# The definition's ops made final for its reads of loop indexes (see
# li-read): a read's offset (op 28's fourth cell: the cells from r13 to its
# loop's counter) its depth from the loop and a cell for each loop
# between that keeps N; a break out of a loop that keeps N drops both
# cells (op 27); a drop of the outer loops' counters (op 29) their cells.
[*] -> [*]
word li-resolve
    li-used @ not if ret end
    rc-n @ 1 max 8 * halloc 0
    let stk sp in
        0
        let i in
            while i rc-n @ < do
                rc-ops @ i CodeOp.[]
                let o:CodeOp in
                    o.kind@
                    let k in
                        k is? [11 | 30] if stk sp 8 * + o.x@ ! 1 sp+! end
                        k is? [12 | 31] sp 0 > and if -1 sp+! end
                        k 13 == sp 0 > and if
                            stk sp 1 - 8 * + @ li-marked? if 27 o.kind! end
                        end
                        k 28 == if o stk sp li-resolve-read end
                        k 29 == if
                            o.x@ sp min 0
                            let nk c in
                                nk for stk r@ 1 - 8 * + @ li-marked? if 1 c+! end end
                                c o.y+!
                            end
                        end
                    end
                end
                1 i+!
            end
        end
        stk hfree
    end
end

# A read's offset: its depth from its loop's counter, and a cell for each
# loop that keeps N between (the loops open at it on stk, sp of them).
[*, op:CodeOp, stk:ptr | sp:int] -> [*]
word li-resolve-read
    let o:CodeOp stk sp in
        o.x@ sp
        let off j in
            begin
                j 0 == if break end
                -1 j+!
                stk j 8 * + @ o.y@ == if break end
                stk j 8 * + @ li-marked? if 1 off+! end
            again
            off o.z!
        end
    end
end

# The definition taken back (its text dropped from the output):
# not in the program's code.
[* | entry:Entry] -> [*]
word rc-drop
    let e in
        rc-cur @ if
            rc-last dup and-if dup CodeOp.kind@ 5 == over CodeOp.x@ e == and end if
                drop rc-n rc-n @ 1 - !
            else
                drop
            end
            rc-mark @ on @ > if rc-mark on @ ! end
        else
            rc-ns @ 0 > if
                rc-slots @ rc-ns @ 1 - CodeSlot.[] CodeSlot.entry@ e == if rc-ns rc-ns @ 1 - ! end
            end
        end
    end
end

# Its code, from its ops.
[* | entry:Entry] -> [*]
word rc-emit
    tr @ 0 == if rc-emit-ops ret end
    tr @ TimeState.emit_depth@ if tr @ TimeState.emit_depth.addr dup @ 1 + ! rc-emit-ops tr @ TimeState.emit_depth.addr dup @ 1 - ! ret end
    tr @ 1 TimeState.emit_depth!
    tr-tsc swap rc-emit-ops tr-tsc swap - tr @ TimeState.emit_t.addr dup @ rot + !
    tr @ 0 TimeState.emit_depth!
end

[* | entry:Entry] -> [*]
word rc-emit-ops
    dup rc-rec dup CodeOps.at@ swap CodeOps.count@
    rc-ep @ rc-en @ rc-ei @ rc-dep @
    cv-emw @ cv-def @ cv-file @ cv-line @
    let e:Entry p n sp sn si sd ow od of ol in
        rc-ep p ! rc-en n ! rc-ei 0 ! rc-dep 0 !
        # (points in the words written from ops: not :asm words, an inline
        # word only when it is written too (main, preserve, its address
        # taken))
        opt-cov @ if
            e.kind@ dup 0 == swap 2 == and-if
                e.flags@ 0x1800200 band 0 != e.name@ e.name_len@ "main" s= or
            end or
            e.flags@ 0x200010 band 0 == and if e else 0 end
            cv-emw swap ! cv-def 0 ! 0 pt-block!
        end
        opt-cov @ opt-annot @ or if e rc-dl-slot @ else 0 end
        0 crl-site! 0 crl-call! 0 crl-last!
        let pl in
            sc-act @ if sc-reset p n sc-heads-begin else 0 end
            while rc-ei @ n < do
                p rc-ei @ CodeOp.[] pl dup if rc-ei @ 8 * + @ end rc-emit-cov
                rc-ei rc-ei @ 1 + !
            end
            sc-act @ if 0 sc-flush sc-heads-end else drop end
        end
        rc-ep sp ! rc-en sn ! rc-ei si ! rc-dep sd !
        cv-emw ow ! cv-def od ! cv-file of ! cv-line ol !
    end
end

# The op's code, with --coverage its place's point before it (after it
# for a label, which a jump reaches).
[*, op:CodeOp | place:int] -> [*]
word rc-emit-cov
    opt-annot @ if over CodeOp.kind@ over ssa-annot-rc end
    opt-cov @ 0 == if drop rc-emit-op ret end
    over CodeOp.kind@
    let o:CodeOp pl k in
        # (a match guard's mark: no code)
        k 0 == if
            o.y@ 0 == o.x@ is? [-7 | -8] and if
                o.x@ pl cov-guard-point ret
            end
        end
        cv-n @
        let n0 in
            k 10 == if
                pt-blocks @ pt-block!
                o rc-emit-op pl cov-point
            else
                k is? [4 | 5 | 15 | 20 | 21 | 23] not if
                    pl cov-point
                end
                o rc-emit-op
                k 8 == if pt-blocks @ pt-block! end
            end
            pl 7 band 2 == if n0 cov-match-begin end
        end
    end
end

# A match's first op written (n0 the points before it): its guards' points
# go after its own (or before the next one), and are made when the
# match's tests' place is not theirs.
[* | n0:int] -> [*]
word cov-match-begin
    dup cv-n @ < if 20 shl else 20 shl 1 19 shl - end cv-gkey swap !
    cv-gk2 0 !
    cv-ddef cv-def @ ! cv-dfile cv-file @ ! cv-dline cv-line @ !
end

# A match guard's point (among the match's tests); after the first clause's
# (tag -7), the clause's body is after the tests.
[*, tag:int | place:int] -> [*]
word cov-guard-point
    let tag pl in
        pl 0 == cv-emw @ 0 == or if ret end
        pl 47 shr pl 1 47 shl 1 - band -8 band as File
        let ln f in
            f 0 == if ret end
            cv-emw @ cv-ddef @ == f cv-dfile @ == and ln cv-dline @ == and not if
                cv-ddef cv-emw @ ! cv-dfile f ! cv-dline ln !
                cv-tab @ 0 == if "cv-tab" grow-table cv-tab swap ! end
                cv-tab @ cv-n @ CoverPoint.[]
                let t:CoverPoint in
                    f file-abs-path norm-path t.file!
                    ln t.line!
                    cv-emw @ t.entry!
                    cv-gk2 cv-gk2 @ 1 + !
                    cv-gkey @ cv-gk2 @ + t.key!
                end
                put-point
                cv-n cv-n @ 1 + !
            end
            tag -7 == if cv-def cv-ddef @ ! cv-file cv-dfile @ ! cv-line cv-dline @ ! end
        end
    end
end

# --coverage: a byte set when the place (an op's) is not the last one's
# in the word being written, the place recorded for the .covmap (none
# for ops without one or one the parser hid).
[* | place:int] -> [*]
word cov-point
    dup 0 == cv-emw @ 0 == or if drop ret end
    dup 7 band is? [1 | 4] if drop ret end
    dup 47 shr swap 1 47 shl 1 - band -8 band as File
    let ln f in
        f 0 == if ret end
        cv-emw @ cv-def @ == f cv-file @ == and ln cv-line @ == and pt-block @ not and if ret end
        0 pt-block! cv-def cv-emw @ ! cv-file f ! cv-line ln !
        cv-tab @ 0 == if "cv-tab" grow-table cv-tab swap ! end
        cv-tab @ cv-n @ CoverPoint.[]
        let t:CoverPoint in
            f file-abs-path norm-path t.file!
            ln t.line!
            cv-emw @ t.entry!
            cv-n @ 20 shl t.key!
        end
        put-point
        cv-n cv-n @ 1 + !
    end
end

# Its ops' text is an earlier eval's (libl2s): the code buffer holds
# another text there now, so it is not copied.
[* | entry:Entry] -> [* | bool]
word rc-stale-text?
    dup dict - Entry.size / text-floor @ >= if drop 0 ret end
    rc-rec dup CodeOps.at@ swap CodeOps.count@
    let p n in
        n for
            p r@ 1 - CodeOp.[]
            let o:CodeOp in
                o.kind@ 0 == o.y@ 0 > and if 1 ret end
            end
        end
        0
    end
end

# An inline word copied from its ops: they are made, and
# have no text naming a label (which a copy would repeat).
[* | entry:Entry] -> [* | bool]
word rc-inline-ok?
    dup Entry.kind@ 2 != if drop 0 ret end
    dup rc-stale-text? if drop 0 ret end
    rc-rec dup CodeOps.at@ swap CodeOps.count@
    let p n in
        n 0 == if 0 ret end
        n for
            p r@ 1 - CodeOp.[]
            let o:CodeOp in
                o.kind@ 5 == if 0 ret end
                o.kind@ 0 == if
                    code o.x@ + o.y@ "L_" has-text? if 0 ret end
                end
            end
        end
        1
    end
end

# Being copied (an inline word in its own copy).
[* | entry:Entry] -> [* | bool]
word rc-copying?
    rc-isp @
    let e k in
        while k 0 > do
            -1 k+!
            rc-istk @ k 8 * + @ e == if 1 ret end
        end
        0
    end
end

global rc-end-op    # rc-copy-end's op
# The label past the copy of an inline word (10), or a jump to it (9): a
# number no body's label has, the copy's own as theirs are.
[* | kind:int] -> [*]
word rc-copy-end
    rc-end-op @ 0 == if CodeOp.size halloc dup CodeOp.size 0 fill-bytes rc-end-op! end
    rc-end-op @
    let kind op:CodeOp in kind op.kind! 0x3fffffff op.x! op rc-emit-op end
end

global rc-copy-tail   # the op being written is the last of an inline copy in tail position

# Nothing but labels and the return comes after op i of an inline word's ops.
[*, ops:ptr, n:int | i:int] -> [* | bool]
word rc-last-op?
    let p n i in
        begin
            1 i+!
            i n >= if 1 ret end
            p i CodeOp.[] CodeOp.kind@ let k in
                k 14 == if 1 ret end
                k is? [10 | 4 | 15] not if 0 ret end
            end
        again
    end
end

# The inline word about to be copied is called in tail position (not with
# --coverage or --annot, whose points are at the calls' returns).
[*] -> [* | bool]
word rc-copy-tail?
    opt-cov @ opt-annot @ 7 band or if 0 ret end
    rc-dep @ if rc-copy-tail @ else rc-tail? end
end

# An inline word's ops in place of its call, its labels its own.
[* | entry:Entry] -> [*]
word rc-expand
    rc-istk @ 0 == if rc-istk 64 8 * halloc ! end
    # (its room doubled when full: 64, then each power of two: how deep inline
    # words are copied has no limit)
    rc-isp @ 64 >= if rc-isp @ dup 1 - band 0 == if
        rc-istk rc-istk @ rc-isp @ 2 * 8 * hrealloc !
    end end
    rc-sfx @ rc-copy-tail?
    let e ss tail in
        rc-istk @ rc-isp @ 8 * + e !
        rc-isp rc-isp @ 1 + !
        rc-inl rc-inl @ 1 + ! rc-sfx rc-inl @ !
        rc-dep rc-dep @ 1 + !
        e rc-rec dup CodeOps.at@ swap CodeOps.count@ 0
        # (ct-program-call-lines: its ops are at the line of its call)
        opt-cov @ opt-annot @ 11 band or if e rc-dl-slot @ else 0 end
        crl-site @ crl-call @ crl-on? if e crl-enter end
        let p n i pl site call in
            sc-act @ if p n sc-heads-begin else 0 end
            0
            while i n < do
                p i CodeOp.[]
                tail and-if p n i rc-last-op? end rc-copy-tail!
                dup CodeOp.kind@ is? [4 | 15] if
                    drop
                elif dup CodeOp.kind@ 14 == if
                    # (its own ret: past the copy, the last one's there)
                    drop
                    i 1 + n < if drop 1 9 rc-copy-end end
                else
                    pl dup if i 8 * + @ end rc-emit-cov
                end
                1 i+!
            end
            if 10 rc-copy-end end
            sc-act @ if sc-heads-end else drop end
            site crl-site! call crl-call!
        end
        rc-dep rc-dep @ 1 - !
        rc-sfx ss !
        rc-isp rc-isp @ 1 - !
        tail rc-copy-tail!
    end
end

# The word called by the op being written is the body's last
# code (what follows it, through labels and jumps, is a return): a jump
# to it in place of the call.
[*] -> [* | bool]
word rc-tail?
    # (--leak-check names the words on the way: every call returns; so do
    # those of ct-program-call-lines)
    opt-leak @ opt-annot @ 7 band or opt-prof @ 2 band or if 0 ret end
    rc-dep @ if rc-copy-tail @ ret end
    rc-ei @ 1 + 0
    let j hops in
        begin
            while j rc-en @ < and-if rc-ep @ j CodeOp.[] CodeOp.kind@ 10 == end do 1 j+! end
            j rc-en @ >= if 1 ret end
            rc-ep @ j CodeOp.[] CodeOp.kind@
            let k in
                k is? [14 | 15] if 1 ret end
                k 9 != if 0 ret end
            end
            1 hops+!
            hops rc-en @ > if 0 ret end
            rc-ep @ j CodeOp.[] CodeOp.x@ 0
            let t q in
                while q rc-en @ < and-if
                    rc-ep @ q CodeOp.[] dup CodeOp.kind@ 10 == swap CodeOp.x@ t == and not
                end do
                    1 q+!
                end
                q rc-en @ >= if 0 ret end
                q 1 + j!
            end
        again
    end
end

# ---- The stack cache -------------------------------------------------------
#
# In a plain build (not -O0, --fast-build, --no-peephole or --no-auto-inline)
# each definition's ops are written through the stack cache: the stdlib's
# stack words, arithmetic, comparisons, memory access and `let` cells work on
# values held in registers (or known constants, frame addresses, cells of the
# stack not read yet) instead of on the stack in memory.  The stack is written
# back (flushed) before anything the cache does not model: a call, a label, a
# jump, a return, any other word.
#
# A value is two cells, t x.  The low 3 bits of t are its kind: 0 the
# constant x, 1 a register, 2 the stack cell x not read yet (counted from
# the top where r12 points), 3 the frame cell [rbp - x], 4 a comparison's
# flag, 5 a label's address (x where an :asm body names it: [rel name]).
# Bits 3 to 6 are its register (a comparison's left operand), bit 7 set
# when a comparison's right operand is the register x (else the constant
# x), bits 8 to 10 the comparison's condition (e ne l g le ge).
# Registers are numbers: rax rbx rcx rdx rsi rdi r8 r9 r10 r11.  At a loop
# head the top cell is in r10 (8) and a for loop's counter in r9 (7).

[*] -> [* | p:ptr:rax]
inline :asm sc-m { lea rax, [rel l2s_vars + 0x2300] } ;     # the cache's tables
[*] -> [* | p:ptr:rax]
inline :asm sc-act { lea rax, [rel l2s_vars + 0x2308] } ;   # the code is written through the cache
[*] -> [* | p:ptr:rax]
inline :asm sc-base { lea rax, [rel l2s_vars + 0x2310] } ;  # the cells of the stack in memory consumed (r12 not moved yet)
[*] -> [* | p:ptr:rax]
inline :asm sc-n { lea rax, [rel l2s_vars + 0x2318] } ;     # the values cached
[*] -> [* | p:ptr:rax]
inline :asm sc-nh { lea rax, [rel l2s_vars + 0x2320] } ;    # the registers held (the operands of the op being written)
[*] -> [* | p:ptr:rax]
inline :asm sc-rtop { lea rax, [rel l2s_vars + 0x2328] } ;  # the register holding [r13], or -1
[*] -> [* | p:ptr:rax]
inline :asm sc-hp { lea rax, [rel l2s_vars + 0x2330] } ;    # loop heads, the labels a later jump goes back to: their
[*] -> [* | p:ptr:rax]
inline :asm sc-hn { lea rax, [rel l2s_vars + 0x2338] } ;    # numbers (8 bytes each), how many, the room, and the first of
[*] -> [* | p:ptr:rax]
inline :asm sc-hcap { lea rax, [rel l2s_vars + 0x2340] } ;  # the body being written (a word's, or an inline word's copy)
[*] -> [* | p:ptr:rax]
inline :asm sc-hb { lea rax, [rel l2s_vars + 0x2348] } ;

# (the addresses of the tables' items)
[* | i:int] -> [* | value:CacheValue]
inline word sc-val sc-m @ swap CacheTables.values[] end
[* | int] -> [* | ptr]
inline word sc-held sc-m @ swap CacheTables.held[] end
[* | int] -> [* | ptr]
inline word sc-cellp sc-m @ swap CacheTables.cells[] end
[* | int] -> [* | ptr]
inline word sc-framep sc-m @ swap CacheTables.slots[] end
[* | int] -> [* | ptr]
inline word sc-stored sc-m @ swap CacheTables.stored[] end
[* | i:int] -> [* | value:CacheValue]
inline word sc-picked sc-m @ swap CacheTables.picked[] end
[*] -> [* | int]
inline word sc-none -2147483648 end
[* | int] -> [* | int]
inline word sv-kind 7 band end
[* | int] -> [* | int]
inline word sv-reg 3 shr 15 band end
[* | int] -> [*, int | int]
inline word sv-r 3 shl 1 bor 0 end

# A signed 32-bit immediate.
[* | v:int] -> [* | bool]
word sc-imm32? is? [-2147483648..2147483647] end

# A register's name.
[* | r:int] -> [*]
word sc-r
    dup 4 * "rax rbx rcx rdx rsi rdi r8  r9  r10 r11 " drop +
    swap is? [6 | 7] if 2 else 3 end put
end

# Its low byte's name.
[* | r:int] -> [*]
word sc-b
    dup 5 * "al   bl   cl   dl   sil  dil  r8b  r9b  r10b r11b " drop +
    swap dup 4 < if drop 2 elif 8 < if 3 else 4 end put
end

# Its low 32 bits' name.
[* | r:int] -> [*]
word sc-d
    dup 4 * "eax ebx ecx edx esi edi r8d r9d r10dr11d" drop +
    swap 8 < if 3 else 4 end put
end

# Its low 16 bits' name.
[* | r:int] -> [*]
word sc-w
    dup 4 * "ax  bx  cx  dx  si  di  r8w r9w r10wr11w" drop +
    swap dup 6 < if drop 2 elif 8 < if 3 else 4 end put
end

# A condition's name.
[* | cc:int] -> [*]
word sc-cc
    dup 3 * "e  ne l  g  le ge " drop +
    swap dup 1 == swap 4 >= or if 2 else 1 end put
end

# Its inverse.
[* | cc:int] -> [* | cc:int]
word sc-inv dup 2 < if 1 bxor else 7 swap - end end

# With the operands swapped.
[* | cc:int] -> [* | cc:int]
word sc-mir dup 2 >= if 2 - 1 bxor 2 + end end

# An instruction's mnemonic, indented.
[*, addr:ptr | n:int] -> [*]
word sc-i "    " put put " " put end

[*] -> [*]
word sc-c ", " put end

# [r12 + off].
[* | off:int] -> [*]
word sc-cellt
    dup 0 == if drop "[r12]" put ret end
    dup 0 > if "[r12 + " put put-dec else "[r12 - " put neg put-dec end
    "]" put
end

# [rbp - off].
[* | off:int] -> [*]
word sc-ft "[rbp - " put put-dec "]" put end

# A label's memory, [rel name] as the :asm body at addr writes it.
[* | addr:ptr] -> [*]
word sc-lt
    dup
    while dup u8@ ']' != do 1 + end
    over - 1 + put
end

# The memory at a frame address (kind 3) or a label's (kind 5).
[*, t:int | any] -> [*]
word sc-mt swap 5 == if sc-lt else sc-ft end end

# The value is the register or reads it.
[*, t:int, int | reg:int] -> [* | bool]
word sv-has?
    let t x g in
        t sv-kind
        let k in
            k 1 == if t sv-reg g == ret end
            k 4 == if
                t sv-reg g == if 1 ret end
                t 128 band if x g == ret end
            end
            0
        end
    end
end

# Held (not handed out) while the op is written (kept once: there are no
# more than the 16 registers).
[* | reg:int] -> [*]
word sc-hold
    sc-nh @ for r@ 1 - sc-held @ over == if drop ret end end
    sc-nh @ sc-held swap ! sc-nh sc-nh @ 1 + !
end

# Its registers held.
[*, t:int | int] -> [*]
word sc-hold-value
    let t x in
        t sv-kind 1 == if t sv-reg sc-hold end
        t sv-kind 4 == if
            t sv-reg sc-hold
            t 128 band if x sc-hold end
        end
    end
end

# Held, or a cached value is in it.
[* | reg:int] -> [* | bool]
word sc-used?
    let g in
        sc-nh @ for r@ 1 - sc-held @ g == if 1 ret end end
        sc-n @ for r@ 1 - sc-val dup CacheValue.tag@ swap CacheValue.x@ g sv-has? if 1 ret end end
        0
    end
end

# The registers free.
[*] -> [* | n:int]
word sc-free-count 0 10 for r@ 1 - sc-used? not if 1 + end end end

# reg, or -1: the first register free to hand out (the ones
# holding no frame slot first), not except, not rax or rdx with avoid.
[*, except:int | avoid:int] -> [* | reg:int]
word sc-pick
    0
    let ex av pass in
        while pass 2 < do
            0
            let g in
                while g 10 < do
                    g sc-framep @ 0 != pass 1 == == if
                        g ex != and-if g sc-used? not end
                        av if g 0 != g 3 != and and end
                        if g ret end
                    end
                    1 g+!
                end
            end
            1 pass+!
        end
        -1
    end
end

# It holds no stack cell, frame slot or top of the return stack.
[* | reg:int] -> [*]
word sc-claim
    let g in
        g sc-cellp sc-none ! g sc-framep 0 !
        sc-rtop @ g == if sc-rtop -1 ! end
    end
end

[*] -> [*]
word sc-out-of-regs "[internal-emitter] stack cache ran out of registers" l2s-die end

# A free register (not rax or rdx with avoid).
[* | avoid:int] -> [* | reg:int]
word sc-alloc-av
    -1 swap sc-pick
    dup 0 < if sc-out-of-regs end
    dup sc-claim
end

[*] -> [* | int]
word sc-alloc 0 sc-alloc-av end

# A free register but rax and rdx, held.
[*] -> [* | reg:int]
word sc-alloc-bd 1 sc-alloc-av dup sc-hold end

# reg, or -1: the register holding that stack cell.
[* | slot:int] -> [* | reg:int]
word sc-cell-reg
    0
    let s g in
        while g 10 < do
            g sc-cellp @ s == if g ret end
            1 g+!
        end
        -1
    end
end

# The top value, taken (its registers held).
[*] -> [*, t:int | any]
word sc-pop
    sc-n @ if
        sc-n sc-n @ 1 - !
        sc-n @ sc-val dup CacheValue.tag@ swap CacheValue.x@
    else
        2 sc-base @ sc-base sc-base @ 1 + !
    end
    2dup sc-hold-value
end

[*, t:int | any] -> [*]
word sc-push
    sc-n @ 64 >= if "[internal-emitter] stack cache overflow" l2s-die end
    sc-n @ sc-val
    let t x p:CacheValue in t p.tag! x p.x! end
    sc-n sc-n @ 1 + !
end

# A comparison's cmp.
[*, t:int | int] -> [*]
word sc-cmp
    let t x in
        "cmp" sc-i t sv-reg sc-r sc-c
        t 128 band if x sc-r else x put-sdec end nl
    end
end

# A comparison's flag into the register.
[*, t:int, int | reg:int] -> [*]
word sc-setcc
    let t x g in
        t x sc-cmp
        "    set" put t 8 shr 7 band sc-cc " " put g sc-b nl
        "movzx" sc-i g sc-r sc-c g sc-b nl
    end
end

# A register holding the value (maybe shared: read it only).
[*, t:int | any] -> [* | reg:int]
word sc-load
    let t x in
        t sv-kind
        let k in
            k 1 == if t sv-reg ret end
            -1
            let g in
                k 2 == if
                    x sc-cell-reg g!
                    g 0 < if
                        sc-alloc g!
                        "mov" sc-i g sc-r sc-c x 8 * sc-cellt nl
                        g sc-cellp x !
                    end
                    # (every copy of that cell is now in the register)
                    sc-n @ for
                        r@ 1 - sc-val
                        dup CacheValue.tag@ 2 == over CacheValue.x@ x == and if dup g 3 shl 1 bor CacheValue.tag! 0 CacheValue.x! else drop end
                    end
                else
                    sc-alloc g!
                    k 0 == if "mov" sc-i g sc-r sc-c x put-sdec nl end
                    k 3 == if "lea" sc-i g sc-r sc-c x sc-ft nl end
                    k 4 == if t x g sc-setcc end
                    k 5 == if "lea" sc-i g sc-r sc-c x sc-lt nl end
                end
                g sc-hold
                g
            end
        end
    end
end

# The value put in the register (free for it).
[*, t:int, any | reg:int] -> [*]
word sc-load-into
    let t x g in
        t sv-kind
        let k in
            k 0 == if "mov" sc-i g sc-r sc-c x put-sdec nl end
            k 1 == if "mov" sc-i g sc-r sc-c t sv-reg sc-r nl end
            k 2 == if
                "mov" sc-i g sc-r sc-c
                x sc-cell-reg dup 0 >= if sc-r else drop x 8 * sc-cellt end nl
            end
            k 3 == if "lea" sc-i g sc-r sc-c x sc-ft nl end
            k 4 == if t x g sc-setcc end
            k 5 == if "lea" sc-i g sc-r sc-c x sc-lt nl end
        end
        g sc-claim
    end
end

# The values in the register moved to another (with only,
# any but it; else not rax or rdx).
[*, reg:int | only:int] -> [*]
word sc-evict
    let g only in
        only if
            g 0 sc-pick
            dup 0 < if sc-out-of-regs end
            dup sc-claim dup sc-hold
        else
            sc-alloc-bd
        end
        let m in
            sc-nh 0 !
            "mov" sc-i m sc-r sc-c g sc-r nl
            sc-n @ for
                r@ 1 - sc-val
                let p:CacheValue in
                    p.tag@ sv-kind 1 == p.tag@ sv-reg g == and if m 3 shl 1 bor p.tag! end
                    p.tag@ sv-kind 4 == if
                        p.tag@ sv-reg g == if p.tag@ -121 band m 3 shl bor p.tag! end
                        p.tag@ 128 band p.x@ g == and if m p.x! end
                    end
                end
            end
            g sc-cellp @ sc-none != if
                m sc-cellp g sc-cellp @ !
                g sc-cellp sc-none !
            end
        end
    end
end

# The register must keep its value (another value, the
# other operand ot ox (7 0: none) or the top of the return stack is in
# it, or a frame slot).
[*, reg:int, ot:int | ox:int] -> [* | bool]
word sc-shared?
    let g ot ox in
        g sc-rtop @ == g sc-framep @ 0 != or if 1 ret end
        sc-n @ for r@ 1 - sc-val dup CacheValue.tag@ swap CacheValue.x@ g sv-has? if 1 ret end end
        ot ox g sv-has?
    end
end

# The register itself when it may change, else a copy of it.
[* | reg:int] -> [* | reg:int]
word sc-own
    let g in
        sc-alloc
        let f in
            "mov" sc-i f sc-r sc-c g sc-r nl
            f sc-hold f
        end
    end
end

# A register holding the value that may be changed.
[*, t:int, any, ot:int | ox:int] -> [* | reg:int]
word sc-writable
    let t x ot ox in
        t sv-kind
        let k in
            k 1 == if
                t sv-reg
                let g in
                    g ot ox sc-shared? if g sc-own ret end
                    g sc-cellp sc-none ! g sc-framep 0 !
                    g ret
                end
            end
            k 4 == if t x sc-load ret end
            k 2 == if
                x sc-cell-reg
                let g in
                    g 0 >= if
                        g ot ox sc-shared? if g sc-own ret end
                        g sc-cellp sc-none ! g sc-framep 0 !
                        g sc-hold g ret
                    end
                end
            end
            sc-alloc
            let g in
                k 0 == if "mov" sc-i g sc-r sc-c x put-sdec nl end
                k 2 == if "mov" sc-i g sc-r sc-c x 8 * sc-cellt nl end
                k 3 == if "lea" sc-i g sc-r sc-c x sc-ft nl end
                k 5 == if "lea" sc-i g sc-r sc-c x sc-lt nl end
                g sc-hold g
            end
        end
    end
end

# The value as an instruction's source operand (0 the
# register ox, 1 the immediate ox, 2 the stack cell at offset ox).
[*, t:int | int] -> [*, ok:bool | ox:int]
word sc-operand
    let t x in
        t sv-kind
        let k in
            k 1 == if 0 t sv-reg ret end
            k 0 == if x sc-imm32? if 1 x ret end end
            k 2 == if
                x sc-cell-reg dup 0 >= if 0 swap ret end
                drop 2 x 8 * ret
            end
            0 t x sc-load
        end
    end
end

# An operand.
[*, ok:bool | ox:int] -> [*]
word sc-opd
    swap dup 0 == if drop sc-r ret end
    1 == if put-sdec else sc-cellt end
end

# Code not modeled here may change any register (and the stack).
[*] -> [*]
word sc-forget
    sc-rtop -1 !
    10 for r@ 1 - dup sc-cellp sc-none ! sc-framep 0 ! end
end

# The cached values written back, the stack in memory as the code
# not modeled here expects it (with lits, the constants on top, two at most,
# pushed as literals: what code that takes a literal it was given looks for).
[* | lits:int] -> [*]
word sc-flush
    sc-n @ sc-n @
    let lits top old in
        sc-base @ 0 == old 0 == and if ret end
        lits if
            while top 0 > old top - 2 < and and-if top 1 - sc-val CacheValue.tag@ 0 == end do -1 top+! end
        end
        sc-n top !
        top 0 != sc-base @ 0 != or if
            sc-base @ top 0
            let bs nn j in
                while j nn < do
                    j sc-val
                    let p:CacheValue in
                        p.tag@ sv-kind 4 == if
                            p.tag@ p.x@ sc-load
                            let g in g 3 shl 1 bor p.tag! 0 p.x! end
                        end
                    end
                    1 j+!
                end
                0 j!
                while j nn < do
                    j sc-val dup CacheValue.tag@ swap CacheValue.x@
                    let t x in
                        t 2 == x bs 1 - j - != and x bs nn - >= and x bs 1 - <= and if
                            t x sc-load drop
                        end
                    end
                    1 j+!
                end
                10 for r@ 1 - sc-stored sc-none ! end
                0 j!
                while j nn < do
                    j sc-val dup CacheValue.tag@ swap CacheValue.x@ bs 1 - j - 8 *
                    let t x off in
                        t 2 == x bs 1 - j - == and not if
                            t sv-kind 1 == and-if t sv-reg sc-cellp @ bs 1 - j - == end if
                                t sv-reg sc-stored nn 1 - j - !
                            elif t 0 == and-if x sc-imm32? end if
                                "    mov qword " put off sc-cellt sc-c x put-sdec nl
                            else
                                t x sc-load
                                let g in
                                    "mov" sc-i off sc-cellt sc-c g sc-r nl
                                    g sc-stored nn 1 - j - !
                                end
                            end
                        end
                    end
                    1 j+!
                end
                bs nn - 8 *
                dup 0 > if "    add r12, " put dup put-dec nl end
                dup 0 < if "    sub r12, " put dup neg put-dec nl end
                drop
                # (a register stored is the cell it went to, counted from the new top)
                10 for r@ 1 - dup sc-cellp swap sc-stored @ ! end
            end
        else
            10 for r@ 1 - sc-cellp sc-none ! end
        end
        sc-base 0 ! sc-n 0 ! sc-nh 0 !
        while top old < do
            top sc-val CacheValue.x@ rc-lit
            1 top+!
        end
    end
end

# The stack all in memory, nothing cached (around code the cache does
# not model).
[*] -> [*]
word sc-settle 0 sc-flush sc-forget end

# Flushed, the value's registers (taken already) kept.
[*, t:int | int] -> [*]
word sc-flush-keeping
    sc-nh 0 ! sc-hold-value 0 sc-flush sc-nh 0 !
end

# The top value taken into the register and the rest flushed,
# for an :asm body that starts by popping into it (0 when nothing is cached).
[* | reg:int] -> [* | bool]
word sc-pop-into
    let g in
        sc-n @ 0 == if 0 ret end
        sc-nh 0 !
        sc-pop
        let t x in
            0 sc-n @ for r@ 1 - sc-val dup CacheValue.tag@ swap CacheValue.x@ g sv-has? or end
            if g 1 sc-evict sc-nh 0 ! t x sc-hold-value end
            sc-rtop @ g == if sc-rtop -1 ! end
            t sv-kind 1 == t sv-reg g == and not if t x g sc-load-into end
            sc-nh 0 ! g sc-hold
            0 sc-flush
            sc-nh 0 !
            1
        end
    end
end

# More than 5 values are cached, with that many more, but for constants,
# which take no register (a system call's two on its arguments stay known);
# or many of all.
[* | more:int] -> [* | bool]
word sc-full?
    let n in
        n sc-n @ + 6 < if 0 ret end
        sc-n @ 12 > if 1 ret end
        sc-n @ for i in i sc-val CacheValue.tag@ if 1 n+! end end
        n 5 >
    end
end

# Flushed when few registers are left.
[*] -> [*]
word sc-room
    0 sc-full? if 0 sc-flush ret end
    # (of the 10 registers each is in one, a value in two at most)
    sc-n @ 2 * sc-nh @ + 6 > if sc-free-count 4 < if 0 sc-flush end end
end

# For truncating signed division by d (3 or more,
# not a power of two): the high half of n times the multiplier (plus n when it
# is negative), shifted right, plus 1 when n is negative, is n / d.
[* | d:int] -> [*, multiplier:int | shift:int]
word sc-magic
    0x8000000000000000
    let d two in
        two 1 - two d u% -
        let anc in
            two anc u/ two anc u% two d u/ two d u% 63
            let q1 r1 q2 r2 p in
                begin
                    1 p+!
                    q1 2 * q1! r1 2 * r1!
                    r1 anc u< not if 1 q1+! r1 anc - r1! end
                    q2 2 * q2! r2 2 * r2!
                    r2 d u< not if 1 q2+! r2 d - r2! end
                    q1 d r2 - u< q1 d r2 - == r1 0 == and or not if break end
                again
                q2 1 + p 64 -
            end
        end
    end
end
wrapping

# A / d or a % d (truncating, as idiv) without idiv: shifts
# for a power of two, else a multiply by d's reciprocal (rax and rdx free
# for it).
[*, op:int, t:int, any | d:int] -> [*]
word sc-div-const
    let op t x d in
        d 1 == if op 28 == if t x else 0 0 end sc-push ret end
        t sv-kind 1 == and-if t sv-reg dup 0 != swap 3 != and end
        and-if t sv-reg 7 0 sc-shared? not end
        if
            t sv-reg dup sc-cellp sc-none ! dup sc-framep 0 !
        else
            sc-alloc-bd dup t x rot sc-load-into
        end
        let g in
            g sc-hold 0 sc-hold 3 sc-hold
            0 sc-cellp sc-none ! 3 sc-cellp sc-none ! 0 sc-framep 0 ! 3 sc-framep 0 !
            d dup 0 < if neg end 0 -1
            let size k q in
                while 1 k shl size < do 1 k+! end
                size size 1 - band 0 == if
                    "    mov rax, " put g sc-r nl
                    "    sar rax, 63" say
                    "    shr rax, " put 64 k - put-dec nl
                    "    add rax, " put g sc-r nl
                    "    sar rax, " put k put-dec nl
                    0 q!
                else
                    size sc-magic
                    let mul sh in
                        "    mov rax, " put mul put-sdec nl
                        "    imul " put g sc-r nl
                        mul 0 < if "    add rdx, " put g sc-r nl end
                        sh if "    sar rdx, " put sh put-dec nl end
                        "    mov rax, " put g sc-r nl
                        "    shr rax, 63" say
                        "    add rdx, rax" say
                    end
                    3 q!
                end
                op 28 == if
                    d 0 < if "    neg " put q sc-r nl end
                    q sv-r sc-push ret
                end
                # (the remainder: a - quotient * |d|, its sign the dividend's)
                q 0 == if "    shl rax, " put k put-dec nl else "    imul rax, rdx, " put size put-dec nl end
                "    sub " put g sc-r ", rax" say
                g sv-r sc-push
            end
        end
    end
end

# A stack word that moves values: its operands taken
# (count), the results pushed (their operands' indexes, the deepest 0).
[*, count:int, addr:ptr | n:int] -> [*]
word sc-shuffle
    let cnt a n in
        cnt for
            sc-pop r@ 1 - sc-picked
            let t x p:CacheValue in t p.tag! x p.x! end
        end
        n for
            a n r@ - + u8@ '0' - sc-picked
            dup CacheValue.tag@ swap CacheValue.x@ sc-push
        end
    end
end

# + - * band bor bxor.
[* | op:int] -> [*]
word sc-binop
    sc-pop sc-pop
    let op bt bx at ax in
        at 0 == bt 0 == and if
            ax bx
            op 12 == if + elif op 13 == if - elif op 14 == if * else
            op 15 == if band elif op 16 == if bor else bxor end end
            0 swap sc-push ret
        end
        op 13 != if
            bt sv-kind 1 == and-if bt sv-reg at ax sc-shared? not end
            at sv-kind 1 == and-if at sv-reg bt bx sc-shared? not end
            let bf af in
                at 0 == bf af not and or if
                    at ax bt bx ax! at! bx! bt!
                end
            end
        end
        at ax bt bx sc-writable
        let g in
            op 14 == bt 0 == and bx sc-imm32? and if
                "    imul " put g sc-r sc-c g sc-r sc-c bx put-sdec nl
            else
                bt bx sc-operand
                let ok ox in
                    op 12 == if "add" elif op 13 == if "sub" elif op 14 == if "imul" else
                    op 15 == if "and" elif op 16 == if "or" else "xor" end end
                    sc-i g sc-r sc-c ok ox sc-opd nl
                end
            end
            g sv-r sc-push
        end
    end
end

# / and %.
[* | op:int] -> [*]
word sc-divmod
    sc-pop sc-pop
    let op bt bx at ax in
        at 0 == bt 0 == and bx 0 != and ax 0x8000000000000000 == bx -1 == and not and if
            ax bx op 28 == if / else % end 0 swap sc-push ret
        end
        bt 0 == bx sc-imm32? and bx 0 != and bx -1 != and if
            op at ax bx sc-div-const ret
        end
        # (idiv: the dividend in rax, rdx its sign, the divisor anywhere else)
        bt 2 == if
            bx sc-cell-reg dup is? [0 | 3] if sv-r bx! bt! else drop end
        end
        0 0
        let dk dv in
            bt sv-kind 1 == and-if bt sv-reg is? [0 | 3] end if
                sc-alloc-bd dv!
                "mov" sc-i dv sc-r sc-c bt sv-reg sc-r nl
            elif bt 2 == if
                bx sc-cell-reg 0 < if
                    2 dk! bx 8 * dv!
                else
                    bt bx sc-operand dv! drop dv sc-hold
                end
            elif bt sv-kind 1 == if
                bt sv-reg dv! dv sc-hold
            else
                sc-alloc-bd dv!
                bt bx dv sc-load-into
            end
            at sv-kind 1 == at sv-reg 0 == and not if at ax 0 sc-load-into end
            0 sc-hold 3 sc-hold
            0 sc-cellp sc-none ! 3 sc-cellp sc-none ! 0 sc-framep 0 ! 3 sc-framep 0 !
            sc-rtop @ is? [0 | 3] if sc-rtop -1 ! end
            "    cqo" say
            "    idiv " put dk 2 == if "qword " put dv sc-cellt else dv sc-r end nl
            op 28 == if 0 else 3 end sv-r sc-push
        end
    end
end

# Shl shr sar by a constant count.
[* | op:int] -> [*]
word sc-shift
    sc-pop nip 63 band sc-pop
    let op cnt at ax in
        at 0 == if
            ax cnt op 18 == if shl elif op 19 == if shr else sar end
            0 swap sc-push ret
        end
        at ax 7 0 sc-writable
        let g in
            cnt if
                op 18 == if "shl" elif op 19 == if "shr" else "sar" end
                sc-i g sc-r sc-c cnt put-dec nl
            end
            g sv-r sc-push
        end
    end
end

# == != < > <= >=, a comparison's flag.
[* | op:int] -> [*]
word sc-compare
    sc-pop sc-pop
    let op bt bx at ax in
        op 21 -
        let cc in
            at 0 == bt 0 == and if
                ax bx
                cc 0 == if == elif cc 1 == if != elif cc 2 == if < else
                cc 3 == if > elif cc 4 == if <= else >= end end
                if 1 else 0 end 0 swap sc-push ret
            end
            at 0 == if
                at ax bt bx ax! at! bx! bt!
                cc sc-mir cc!
            end
            at ax sc-load
            let left in
                bt 0 == bx sc-imm32? and if
                    left 3 shl 4 bor cc 8 shl bor bx sc-push
                else
                    bt bx sc-load
                    let rb in left 3 shl 4 bor 128 bor cc 8 shl bor rb sc-push end
                end
            end
        end
    end
end

# Not.
[*] -> [*]
word sc-not
    sc-pop
    let t x in
        t sv-kind 4 == if t -1793 band t 8 shr 7 band sc-inv 8 shl bor x sc-push ret end
        t 0 == if 0 x 0 == if 1 else 0 end sc-push ret end
        t x sc-load 3 shl 4 bor 0 sc-push
    end
end

# Neg bnot inc dec.
[* | op:int] -> [*]
word sc-unary
    sc-pop
    let op t x in
        t 0 == if
            op 30 == if 0 x - elif op 31 == if x -1 bxor elif op 32 == if x 1 + else x 1 - end
            0 swap sc-push ret
        end
        t x 7 0 sc-writable
        let g in
            op 30 == if "neg" elif op 31 == if "not" elif op 32 == if "inc" else "dec" end
            sc-i g sc-r nl
            g sv-r sc-push
        end
    end
end

# @, u8@ and the sized loads (u16@ u32@ i32@ i16@ i8@).
[* | op:int] -> [*]
word sc-fetch
    sc-pop
    let op t x in
        t 3 == if
            op 34 == if
                # (a frame slot read before and not changed since: its register)
                10 for
                    10 r@ - sc-framep @ x == if 10 r@ - sv-r sc-push ret end
                end
            end
            sc-alloc
        else
            t 5 == if sc-alloc else t x 7 0 sc-writable end
        end
        let g in
            op match
                [34] => "mov" sc-i g sc-r sc-c
                [36] => "movzx" sc-i g sc-r ", byte " put
                [44] => "movzx" sc-i g sc-r ", word " put
                [45] => "mov" sc-i g sc-d ", dword " put
                [46] => "movsxd" sc-i g sc-r ", dword " put
                [47] => "movsx" sc-i g sc-r ", word " put
                [_] => "movsx" sc-i g sc-r ", byte " put
            end
            t is? [3 | 5] if t x sc-mt else "[" put g sc-r "]" put end nl
            op 34 == t 3 == and if g sc-framep x ! end
            g sv-r sc-push
        end
    end
end

# !, u8!, u16! and u32!.
[* | op:int] -> [*]
word sc-store
    sc-pop sc-pop
    let op vt vx at ax in
        at is? [3 | 5] if -1 else at ax sc-load end
        let tg in
            # (the registers holding the slot no longer do; a store through
            # a pointer may reach any slot)
            10 for
                at 3 != r@ 1 - sc-framep @ ax == or if r@ 1 - sc-framep 0 ! end
            end
            vt 0 == and-if op 35 != vx sc-imm32? or end if
                op match
                    [35] => "    mov qword "
                    [37] => "    mov byte "
                    [49] => "    mov word "
                    [_] => "    mov dword "
                end put
                tg 0 < if at ax sc-mt else "[" put tg sc-r "]" put end sc-c
                op match
                    [35] => vx put-sdec
                    [37] => vx 255 band put-dec
                    [49] => vx 0xffff band put-dec
                    [_] => vx 0xffffffff band put-dec
                end nl
                ret
            end
            vt vx sc-load
            let g in
                "mov" sc-i tg 0 < if at ax sc-mt else "[" put tg sc-r "]" put end sc-c
                op match
                    [35] => g sc-r
                    [37] => g sc-b
                    [49] => g sc-w
                    [_] => g sc-d
                end nl
                op 35 == at 3 == and if g sc-framep ax ! end
            end
        end
    end
end

# cell@ as `3 shl + @`, cell! as `-rot 3 shl + swap !`.
[* | op:int] -> [*]
word sc-cellop
    let op in
        op 52 == if 5 sc-word-emit end
        0 3 sc-push
        sc-nh 0 !
        18 sc-word-emit
        sc-nh 0 !
        12 sc-word-emit
        sc-nh 0 !
        op 52 == if 2 sc-word-emit end
        op 51 == if 34 else 35 end sc-word-emit
    end
end

# +!: an add to the cell in place (minus: the value taken from it).
[* | minus:bool] -> [*]
word sc-addstore
    sc-pop sc-pop
    let minus vt vx at ax in
        # (a constant: its negative added, as `x -1 +!` does)
        minus vt 0 == and vx -2147483648 != and if 0 vx - vx! 0 minus! end
        at is? [3 | 5] if -1 else at ax sc-load end
        let tg in
            10 for
                at 3 != r@ 1 - sc-framep @ ax == or if r@ 1 - sc-framep 0 ! end
            end
            vt 0 == and-if vx sc-imm32? end if
                minus if "    sub qword " else "    add qword " end put
                tg 0 < if at ax sc-mt else "[" put tg sc-r "]" put end sc-c
                vx put-sdec nl
                ret
            end
            vt vx sc-load
            let g in
                minus if "sub" else "add" end sc-i tg 0 < if at ax sc-mt else "[" put tg sc-r "]" put end sc-c
                g sc-r nl
            end
        end
    end
end

# A loop's index (op 28): the N its loop keeps less its counter, from
# the return stack (always written).
[* | op:CodeOp] -> [*]
word sc-loop-index
    sc-alloc
    let o:CodeOp g in
        "mov" sc-i g sc-r ", " put o.z@ 1 + li-rcell nl
        "sub" sc-i g sc-r ", " put o.z@ li-rcell nl
        g sv-r sc-push
    end
end

# r@ and r>.
[* | op:int] -> [*]
word sc-rfetch
    let op in
        op 38 == sc-rtop @ 0 >= and if sc-rtop @ sv-r sc-push ret end
        sc-alloc
        let g in
            "mov" sc-i g sc-r ", [r13]" say
            op 40 == if "    add r13, 8" say sc-rtop -1 ! else sc-rtop g ! end
            g sv-r sc-push
        end
    end
end

# >r.
[*] -> [*]
word sc-tor
    sc-pop
    let t x in
        "    sub r13, 8" say
        t 0 == x sc-imm32? and if
            "    mov qword [r13], " put x put-sdec nl
            sc-rtop -1 !
        else
            t x sc-load
            let g in "    mov [r13], " put g sc-r nl sc-rtop g ! end
        end
    end
end

# Pick at a constant depth: a copy of the value that many cells down
# (a cached one's, or its cell).
[*] -> [*]
word sc-pickop
    sc-pop nip
    let dp in
        dp sc-n @ < if
            sc-n @ 1 - dp - sc-val dup CacheValue.tag@ swap CacheValue.x@ sc-push
        else
            2 sc-base @ dp + sc-n @ - sc-push
        end
    end
end

# A stdlib word's code (by the stack cache's op of it).
[* | op:int] -> [*]
word sc-word-emit
    dup is? [51 | 52] if sc-cellop ret end
    dup 42 == if drop sc-pickop ret end
    dup 43 == if drop 0 sc-addstore ret end
    dup is? [44..48] if sc-fetch ret end
    dup is? [49 | 50] if sc-store ret end
    dup 12 < if
        dup 0 == if drop 1 "00" sc-shuffle ret end
        dup 1 == if drop 1 "" sc-shuffle ret end
        dup 2 == if drop 2 "10" sc-shuffle ret end
        dup 3 == if drop 2 "010" sc-shuffle ret end
        dup 4 == if drop 3 "120" sc-shuffle ret end
        dup 5 == if drop 3 "201" sc-shuffle ret end
        dup 6 == if drop 2 "1" sc-shuffle ret end
        dup 7 == if drop 2 "101" sc-shuffle ret end
        dup 8 == if drop 2 "0101" sc-shuffle ret end
        dup 9 == if drop 2 "" sc-shuffle ret end
        dup 10 == if drop 4 "2301" sc-shuffle ret end
        drop 4 "012301" sc-shuffle ret
    end
    dup 18 < if sc-binop ret end
    dup 21 < if sc-shift ret end
    dup 27 < if sc-compare ret end
    dup 27 == if drop sc-not ret end
    dup 30 < if sc-divmod ret end
    dup 34 < if sc-unary ret end
    dup is? [34 | 36] if sc-fetch ret end
    dup is? [35 | 37] if sc-store ret end
    dup 41 == if drop "    add r13, 8" say sc-rtop -1 ! ret end
    dup 39 == if drop sc-tor ret end
    sc-rfetch
end

# The top is the constant the op needs (a shift's count, a
# pick's depth).
[* | op:int] -> [* | bool]
word sc-ctop?
    let op in
        sc-n @ 0 == if 0 ret end
        sc-n @ 1 - sc-val dup CacheValue.tag@ swap CacheValue.x@
        let t x in
            t 0 != if 0 ret end
            op 42 != x 0 >= x 4096 < and or
        end
    end
end

# The stdlib word written through the cache (0 when it cannot
# be: a shift by a count not known).
[* | op:int] -> [* | bool]
word sc-word
    let op in
        op is? [18..20 | 42]
        let cst in
            cst if op sc-ctop? not if 0 ret end end
            sc-room
            cst if op sc-ctop? not if 0 ret end end
            op is? [28 | 29] if
                # (idiv takes rax and rdx: values below the operands move out)
                sc-rtop @ is? [0 | 3] if sc-rtop -1 ! end
                0 sc-n @ 2 - 0 max for r@ 1 - sc-val dup CacheValue.tag@ swap CacheValue.x@ 0 sv-has? or end
                if 0 0 sc-evict end
                0 sc-n @ 2 - 0 max for r@ 1 - sc-val dup CacheValue.tag@ swap CacheValue.x@ 3 sv-has? or end
                if 3 0 sc-evict end
            end
            sc-nh 0 !
            op sc-word-emit
            sc-nh 0 !
            1
        end
    end
end

# A label's line.
[* | n:int] -> [*]
word sc-def-label put-label ":" say end

# A loop head.
[* | label:int] -> [* | bool]
word sc-head?
    let lb in
        sc-hb @
        let i in
            while i sc-hn @ < do
                sc-hp @ i 8 * + @ lb == if 1 ret end
                1 i+!
            end
        end
        0
    end
end

# On a way into a loop head, after a flush: the top cell in
# r10 and, for a for loop's (counter), [r13] in r9.
[* | counter:int] -> [*]
word sc-establish
    let ctr in
        ctr sc-rtop @ 7 != and if
            "    mov r9, " put sc-rtop @ dup 0 >= if sc-r else drop "[r13]" put end nl
            7 sc-claim sc-rtop 7 !
        end
        8 sc-cellp @ 0 != if
            "    mov r10, " put 0 sc-cell-reg dup 0 >= if sc-r else drop "[r12]" put end nl
            8 sc-claim 8 sc-cellp 0 !
        end
    end
end

# At a loop head's label: what every way in established.
[* | counter:int] -> [*]
word sc-enter
    sc-forget 8 sc-cellp 0 !
    if sc-rtop 7 ! end
end

[* | lb:int] -> [*]
word sc-jump
    let lb in
        0 sc-flush
        lb sc-head? if 0 sc-establish end
        "    jmp " put lb put-label nl
        sc-forget
    end
end

# To the label when the top is 0.
[* | label:int] -> [*]
word sc-branch
    let lb in
        sc-nh 0 !
        sc-pop
        let t x in
            t 2 == if t x sc-load sv-r x! t! end
            lb sc-head?
            let hd in
                hd and-if t x 8 sv-has? end if
                    # (the loop head wants r10: the condition moves out of it)
                    8 0 sc-pick
                    dup 0 < if sc-out-of-regs end
                    let m in
                        m sc-claim m sc-hold
                        "mov" sc-i m sc-r ", r10" say
                        t sv-kind 1 == if
                            m sv-r x! t!
                        else
                            t sv-reg 8 == if t -121 band m 3 shl bor t! end
                            t 128 band x 8 == and if m x! end
                        end
                    end
                end
                t x sc-flush-keeping
                hd if 0 sc-establish end
                t sv-kind
                let k in
                    k 0 == if x 0 == if "    jmp " put lb put-label nl end end
                    k 4 == if
                        t x sc-cmp
                        "    j" put t 8 shr 7 band sc-inv sc-cc " " put lb put-label nl
                    end
                    k 1 == if
                        "test" sc-i t sv-reg sc-r sc-c t sv-reg sc-r nl
                        "    jz " put lb put-label nl
                    end
                end
            end
        end
    end
end

[*, lp:int | en:int] -> [*]
word sc-for-begin
    let lp en in
        sc-nh 0 !
        sc-pop
        let t x in
            t 0 == x sc-imm32? and
            let cst in
                cst if
                    t x sc-flush-keeping
                    x 0 > if
                        lp li-marked? if
                            "    sub r13, 16" say
                            "    mov qword [r13 + 8], " put x put-sdec nl
                        else
                            "    sub r13, 8" say
                        end
                        "    mov qword [r13], " put x put-sdec nl
                        sc-rtop -1 !
                    else
                        "    jmp " put en put-label nl
                    end
                else
                    t x sc-load
                    let g in
                        g sv-r sc-flush-keeping
                        "cmp" sc-i g sc-r ", 0" say
                        "    jle " put en put-label nl
                        lp li-marked? if
                            "    sub r13, 16" say
                            "    mov [r13 + 8], " put g sc-r nl
                        else
                            "    sub r13, 8" say
                        end
                        "    mov [r13], " put g sc-r nl
                        sc-rtop g !
                    end
                end
                cst if x 0 > else 1 end if 1 sc-establish end
                opt-align @ if "    align 16" say end
                lp sc-def-label
                1 sc-enter
            end
        end
    end
end

[*, lp:int | en:int] -> [*]
word sc-for-end
    let lp en in
        0 sc-flush
        1 sc-establish
        "    dec r9" say
        "    mov [r13], r9" say
        "    jg " put lp put-label nl
        lp li-marked? if "    add r13, 16" say else "    add r13, 8" say end
        en sc-def-label
        sc-forget
    end
end

[* | lb:int] -> [*]
word sc-label
    let lb in
        0 sc-flush
        lb sc-head?
        let hd in
            hd if 0 sc-establish end
            lb sc-def-label
            hd if 0 sc-enter else sc-forget end
        end
    end
end

# A loop head of the body being written.
[* | label:int] -> [*]
word sc-head-add
    sc-hn @ sc-hcap @ >= if
        sc-hcap sc-hcap @ 2 * 64 max !
        sc-hp sc-hp @ sc-hcap @ 8 * hrealloc !
    end
    sc-hp @ sc-hn @ 8 * + swap !
    sc-hn sc-hn @ 1 + !
end

# The loop heads of the body (the labels a later jump or
# branch goes back to) in place of those of the body around it (saved,
# for sc-heads-end).
[*, ops:CodeOp | n:int] -> [* | saved:int]
word sc-heads-begin
    sc-hb @
    let p n saved in
        sc-hb sc-hn @ !
        lh-gen lh-gen @ 1 + !
        0
        let i in
            while i n < do
                p i CodeOp.[]
                let o:CodeOp in
                    o.z@ 0 == if
                        o.kind@ 10 == if o.x@ lh-saw end
                        o.kind@ is? [8 | 9] if
                            o.x@
                            let lb in
                                lb lh-seen? if lb sc-head? not if lb sc-head-add end end
                            end
                        end
                    end
                end
                1 i+!
            end
        end
        saved
    end
end

# The label seen by this scan (the table grown to hold it).
[* | label:int] -> [*]
word lh-saw
    let lb in
        lb 0 < if "[internal] a label numbered below 0" l2s-die end
        lb lh-cap @ >= if
            lb 2 * 1024 max
            let cap in
                cap 8 * halloc
                dup cap 8 * 0 fill-bytes
                lh-seen @ if
                    lh-seen @ over lh-cap @ 8 * copy-bytes
                    lh-seen @ hfree
                end
                lh-seen swap ! lh-cap cap !
            end
        end
        lh-seen @ lb 8 * + lh-gen @ !
    end
end

# This scan saw the label (before the place it is at).
[* | label:int] -> [* | bool]
word lh-seen?
    dup lh-cap @ < if 8 * lh-seen @ + @ lh-gen @ == else drop 0 end
end

# The loop heads of the body around it back.
[* | saved:int] -> [*]
word sc-heads-end sc-hn sc-hb @ ! sc-hb swap ! end

# An empty cache.
[*] -> [*]
word sc-reset
    sc-m @ 0 == if sc-m CacheTables.size halloc ! end
    sc-base 0 ! sc-n 0 ! sc-nh 0 !
    sc-forget
end

# The top cached is a constant (a call then copies a larger word
# under -O2, the constant folding into its code).
[*] -> [* | bool]
word sc-top-k?
    sc-act @ 0 == sc-n @ 0 == or if 0 ret end
    sc-n @ 1 - sc-val CacheValue.tag@ 0 ==
end

# op+1, or 0: the stack cache's op of an :asm body's key (a final
# ret left out).
[*, addr:ptr | n:int] -> [* | int]
word rc-sc-key
    let a n in
        a n "mov rax, [r12]\nsub r12, 8\nmov [r12], rax" s= if 1 ret end
        a n "add r12, 8" s= if 2 ret end
        a n "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov [r12], rbx\nmov [r12 + 8], rax" s= if 3 ret end
        a n "mov rax, [r12 + 8]\nsub r12, 8\nmov [r12], rax" s= if 4 ret end
        a n "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\nmov [r12], rcx\nmov [r12 + 8], rax\nmov [r12 + 16], rbx" s= if 5 ret end
        a n "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\nmov [r12], rbx\nmov [r12 + 8], rcx\nmov [r12 + 16], rax" s= if 6 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov [r12], rax" s= if 7 ret end
        a n "mov rax, [r12]\nmov rbx, [r12 + 8]\nsub r12, 8\nmov [r12], rax\nmov [r12 + 8], rbx\nmov [r12 + 16], rax" s= if 8 ret end
        a n "mov rax, [r12]\nmov rbx, [r12 + 8]\nsub r12, 8\nmov [r12], rbx\nsub r12, 8\nmov [r12], rax" s= if 9 ret end
        a n "add r12, 16" s= if 10 ret end
        a n "mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\nmov rdx, [r12 + 24]\nmov [r12], rcx\nmov [r12 + 8], rdx\nmov [r12 + 16], rax\nmov [r12 + 24], rbx" s= if 11 ret end
        a n "mov rax, [r12 + 16]\nmov rbx, [r12 + 24]\nsub r12, 8\nmov [r12], rbx\nsub r12, 8\nmov [r12], rax" s= if 12 ret end
        a n "mov rax, [r12]\nadd r12, 8\nadd qword [r12], rax" s= if 13 ret end
        a n "mov rax, [r12]\nadd r12, 8\nsub qword [r12], rax" s= if 14 ret end
        a n "mov rax, [r12]\nadd r12, 8\nimul qword [r12]\nmov [r12], rax" s= if 15 ret end
        a n "mov rax, [r12]\nadd r12, 8\nand qword [r12], rax" s= if 16 ret end
        a n "mov rax, [r12]\nadd r12, 8\nor qword [r12], rax" s= if 17 ret end
        a n "mov rax, [r12]\nadd r12, 8\nxor qword [r12], rax" s= if 18 ret end
        a n "mov rcx, [r12]\nadd r12, 8\nshl qword [r12], cl" s= if 19 ret end
        a n "mov rcx, [r12]\nadd r12, 8\nsal qword [r12], cl" s= if 19 ret end
        a n "mov rcx, [r12]\nadd r12, 8\nshr qword [r12], cl" s= if 20 ret end
        a n "mov rcx, [r12]\nadd r12, 8\nsar qword [r12], cl" s= if 21 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsete bl\nmov [r12], rbx" s= if 22 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetne bl\nmov [r12], rbx" s= if 23 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetl bl\nmov [r12], rbx" s= if 24 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetg bl\nmov [r12], rbx" s= if 25 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetle bl\nmov [r12], rbx" s= if 26 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\nsetge bl\nmov [r12], rbx" s= if 27 ret end
        a n "mov rax, [r12]\ntest rax, rax\nsetz al\nmovzx rax, al\nmov [r12], rax" s= if 28 ret end
        a n "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\ncqo\nidiv rbx\nmov [r12], rax" s= if 29 ret end
        a n "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\ncqo\nidiv rbx\nmov [r12], rdx" s= if 30 ret end
        a n "mov rax, [r12]\nneg rax\nmov [r12], rax" s= if 31 ret end
        a n "not qword [r12]" s= if 32 ret end
        a n "inc qword [r12]" s= if 33 ret end
        a n "dec qword [r12]" s= if 34 ret end
        a n "mov rax, [r12]\nmov rax, [rax]\nmov [r12], rax" s= if 35 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\nadd r12, 8\nmov [rbx], rax" s= if 36 ret end
        a n "mov rax, [r12]\nmovzx rax, byte [rax]\nmov [r12], rax" s= if 37 ret end
        a n "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\nadd r12, 8\nmov [rbx], al" s= if 38 ret end
        a n "mov rax, [r13]\nsub r12, 8\nmov [r12], rax" s= if 39 ret end
        a n "mov rax, [r12]\nadd r12, 8\nsub r13, 8\nmov [r13], rax" s= if 40 ret end
        a n "mov rax, [r13]\nadd r13, 8\nsub r12, 8\nmov [r12], rax" s= if 41 ret end
        a n "add r13, 8" s= if 42 ret end
        a n "mov rcx, [r12]\nadd r12, 8\nmov rax, [r12 + rcx * 8]\nsub r12, 8\nmov [r12], rax" s= if 43 ret end
        a n "mov rax, [r12]\nmov rdx, [r12 + 8]\nadd r12, 16\nadd [rdx], rax" s= if 44 ret end
        a n "mov rax, [r12]\nmovzx eax, word [rax]\nmov [r12], rax" s= if 45 ret end
        a n "mov rax, [r12]\nmov eax, dword [rax]\nmov [r12], rax" s= if 46 ret end
        a n "mov rax, [r12]\nmovsxd rax, dword [rax]\nmov [r12], rax" s= if 47 ret end
        a n "mov rax, [r12]\nmovsx rax, word [rax]\nmov [r12], rax" s= if 48 ret end
        a n "mov rax, [r12]\nmovsx rax, byte [rax]\nmov [r12], rax" s= if 49 ret end
        a n "mov rax, [r12]\nmov rdx, [r12 + 8]\nadd r12, 16\nmov [rdx], ax" s= if 50 ret end
        a n "mov rax, [r12]\nmov rdx, [r12 + 8]\nadd r12, 16\nmov [rdx], eax" s= if 51 ret end
        a n "mov rax, [r12]\nmov rdx, [r12 + 8]\nadd r12, 8\nmov rax, [rdx + rax * 8]\nmov [r12], rax" s= if 52 ret end
        a n "mov rax, [r12]\nmov rcx, [r12 + 8]\nmov rdx, [r12 + 16]\nadd r12, 24\nmov [rdx + rcx * 8], rax" s= if 53 ret end
        0
    end
end

# An :asm body's key pushing a label's address (lea rax, [rel name] and
# the push; name a label, or a label + an offset: a variable of a
# region, as l2s's are).
[*, addr:ptr | n:int] -> [* | bool]
word rc-label-key?
    let a n in
        n 41 <= if 0 ret end
        a 14 "lea rax, [rel " s= not if 0 ret end
        a n + 27 - 27 "]\nsub r12, 8\nmov [r12], rax" s= not if 0 ret end
        a 14 + n 41 -
        let p m in
            0
            let i in
                while i m < and-if p i + u8@ rc-label-char? end do 1 i+! end
                i 0 == if 0 ret end
                i m == if 1 ret end
                i 4 + m > if 0 ret end
                p i + 3 " + " s= not if 0 ret end
                p i + 3 + m i - 3 - rc-offset-text?
            end
        end
    end
end

# 254 for an :asm body's key storing the top in a label's cell (mov rax,
# [r12] / add r12, 8 / mov [rel name], rax: a global's NAME!), 253 adding
# it (add [rel name], rax: NAME+!), else 0; name as rc-label-key?'s.
[*, addr:ptr | n:int] -> [* | code:int]
word rc-label-store-key
    let a n in
        n 40 <= if 0 ret end
        a 26 "mov rax, [r12]\nadd r12, 8\n" s= not if 0 ret end
        a n + 6 - 6 "], rax" s= not if 0 ret end
        a 26 + 9 "mov [rel " s= if 254 elif a 26 + 9 "add [rel " s= if 253 else 0 ret end
        a 35 + n 41 -
        let c p m in
            0
            let i in
                while i m < and-if p i + u8@ rc-label-char? end do 1 i+! end
                i 0 == if 0 ret end
                i m == if c ret end
                i 4 + m > if 0 ret end
                p i + 3 " + " s= not if 0 ret end
                p i + 3 + m i - 3 - rc-offset-text? if c else 0 end
            end
        end
    end
end

# A byte of a label's name.
[* | c:int] -> [* | bool]
word rc-label-char?
    let c in c is_alnum? c '_' == or c '.' == or c '$' == or c '@' == or end
end

# An offset nasm reads as the number it is: 0x and hex digits, or
# decimal digits not starting with 0.
[*, addr:ptr | n:int] -> [* | bool]
word rc-offset-text?
    let a n in
        n 0 == if 0 ret end
        a u8@ '0' == if
            n 3 < if 0 ret end
            a 1 + u8@ 'x' != if 0 ret end
            2 n 2 - for
                a over + u8@ hex-digit 0 < if drop 0 ret end
                1 +
            end
            drop 1 ret
        end
        n for
            a n r@ - + u8@ is? ['0'..'9'] not if 0 ret end
        end
        1
    end
end

# Where its :asm body's first line (lea rax, [rel name]) names the label
# (its [), or 0.
[* | entry:Entry] -> [* | addr:ptr]
word sc-label-at
    Entry.asmtext@ str-text over +
    let p e in
        while p e < do
            p e line-end
            let q in
                p q trim-span
                let s t in
                    t s > and-if s u8@ ';' != end if
                        t s - 4 < if 0 ret end
                        s 4 "lea " s= not if 0 ret end
                        while s t < and-if s u8@ '[' != end do 1 s+! end
                        t s - 6 < if 0 ret end
                        s 5 "[rel " s= if s else 0 end ret
                    end
                end
                q 1 + p!
            end
        end
        0
    end
end

# A label word's address cached (kind 5), its body not copied.
[* | entry:Entry] -> [*]
word sc-label-push sc-label-at sc-room 5 swap sc-push end

# Where its :asm body first names a label ([rel name]: its [), or 0.
[* | entry:Entry] -> [* | addr:ptr]
word sc-label-ref-at
    Entry.asmtext@ str-text
    let p n in
        n 5 < if 0 ret end
        0 n 4 - for
            p over + 5 "[rel " s= if p + ret end
            1 +
        end
        drop 0
    end
end

# A global's NAME! (code 254) or NAME+! (253) as its label's address,
# swap, and ! or +!: the stack cache's ops for `NAME swap !`.
[*, entry:Entry | code:int] -> [*]
word sc-label-store
    swap sc-label-ref-at sc-room 5 swap sc-push
    2 sc-word drop
    254 == if 35 else 43 end sc-word drop
end

# op+1, or 0: the stack cache's op of an :asm word (by its body),
# found once (255: a label word's; 254 and 253 a label's store and add,
# sc-label-store's).
[* | entry:Entry] -> [* | int]
word rc-esc
    dup rc-irec
    let e:Entry r in
        r @ 0x100000000 band not if
            ct-tb-n @
            let s in
                e.asmtext@ str-text rc-body-key
                ct-tb-n @ s > if ct-tb ct-tb-n @ 1 - + u8@ '\n' == if ct-tb-n ct-tb-n @ 1 - ! end end
                ct-tb-n @ s - 4 >= if
                    ct-tb ct-tb-n @ 4 - + 4 "\nret" s= if ct-tb-n ct-tb-n @ 4 - ! end
                end
                ct-tb s + ct-tb-n @ s - rc-sc-key
                dup 0 == if ct-tb s + ct-tb-n @ s - rc-label-key? e sc-label-at 0 != and if drop 255 end end
                dup 0 == if
                    ct-tb s + ct-tb-n @ s - rc-label-store-key
                    dup if e sc-label-ref-at 0 == if drop 0 end end
                    bor
                end
                ct-tb-n s !
            end
            40 shl r @ bor 0x100000000 bor r swap !
        end
        r @ 40 shr 255 band
    end
end

# A line's code without its comment, its blanks one
# space (into ct-tb).
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word sc-code-of
    ct-tb-n @ 0
    let a n s sp in
        0
        let i in
            while i n < and-if a i + u8@ ';' != end do
                a i + u8@ 33 < if
                    ct-tb-n @ s > sp!
                else
                    sp if ' ' tb-byte end
                    0 sp!
                    a i + u8@ tb-byte
                end
                1 i+!
            end
        end
        ct-tb s + ct-tb-n @ s -
    end
end

# For a call of an :asm word copied in place whose body
# starts by popping the top into a register (mov R, [r12] / add r12, 8):
# the cached top goes straight into R and the rest of the body follows.
[* | entry:Entry] -> [* | bool]
word sc-asm-pop?
    dup dict == if drop 0 ret end
    dup Entry.asmtext@ 0 == if drop 0 ret end
    dup Entry.asmtext@ str-text over + 0 0 0 0
    let e p end1 l1a l1n got l2ok in
        while p end1 < got 2 < and do
            p end1 line-end
            let q in
                p q trim-span
                let s t in
                    t s > and-if s t ret-line? not end if
                        got 0 == if
                            p q p - l1n! l1a!
                        else
                            ct-tb-n @
                            let sv in
                                p q p - sc-code-of "add r12, 8" s= l2ok!
                                ct-tb-n sv !
                            end
                        end
                        1 got+!
                    end
                end
                q 1 + p!
            end
        end
        got 2 < l2ok not or if 0 ret end
        ct-tb-n @ -1
        let sv g in
            l1a l1n sc-code-of
            let a n in
                n 12 >= if
                    a 4 "mov " s= a n + 7 - 7 ", [r12]" s= and if
                        10 for
                            10 r@ -
                            let k in
                                k 4 * "rax rbx rcx rdx rsi rdi r8  r9  r10 r11 " drop +
                                k is? [6 | 7] if 2 else 3 end
                                a 4 + n 11 - s= if k g! end
                            end
                        end
                    end
                end
            end
            ct-tb-n sv !
            g 0 < if 0 ret end
            g sc-pop-into not if 0 ret end
        end
        e 2 rc-asm-copy-from
        sc-forget
        1
    end
end

# The stack cache's op of the word that op i of the list being written
# calls (-1: another op, or a word with none).
[* | i:int] -> [* | code:int]
word la-code
    dup rc-en @ >= if drop -1 ret end
    rc-ep @ swap CodeOp.[]
    let o:CodeOp in
        o.kind@ 7 != if -1 ret end
        o.x@ o.y@ o rc-res
        let a n e:Entry in
            e and-if e.kind@ 0 == end and-if e rc-asm-inline? end not if -1 ret end
            e rc-esc dup 253 >= if drop 0 end 1 -
        end
    end
end

# Op i is the address of the cell (la-cell-of).
[*, i:int | cell:int] -> [* | bool]
word la-cell?
    let i k in
        i rc-en @ >= if 0 ret end
        rc-ep @ i CodeOp.[] let o:CodeOp in o.kind@ 17 == and-if o la-cell-of k == end end
    end
end

# A local's cell: its number in its frame, and how many frames out that is.
[* | op:CodeOp] -> [* | cell:int]
word la-cell-of let o:CodeOp in o.y@ o.x@ 32 shl + end end

# The cell's address pushed: of this frame's the offset, of a block's around
# it a register, reached from frame to frame.
[* | cell:int] -> [*]
word sc-push-cell
    dup 0xffffffff band 1 + 8 * swap 32 shr let off out in
        out 0 == if 3 off sc-push ret end
        sc-nh 0 !
        sc-alloc let g in
            "mov" sc-i g sc-r ", [rbp]" say
            out 1 - for "mov" sc-i g sc-r sc-c "[" put g sc-r "]" say end
            "lea" sc-i g sc-r sc-c "[" put g sc-r " - " put off put-dec "]" say
            g sv-r sc-push
        end
    end
end

# The cell is read from op i on, before a jump, a label or a call.
[*, i:int | cell:int] -> [* | bool]
word la-read-soon?
    let i k in
        while i rc-en @ < do
            i k la-cell? i 1 + la-code 34 == and if 1 ret end
            rc-ep @ i CodeOp.[] CodeOp.kind@
            dup is? [3 | 17] swap 7 == i la-code 0 >= and or not if 0 ret end
            1 i+!
        end
        0
    end
end

# How many cells a word takes that leaves one and only computes or reads
# (0: another word).
[* | code:int] -> [* | n:int]
word la-pops
    match
        [12 | 13 | 14 | 15 | 16 | 17 | 21 | 22 | 23 | 24 | 25 | 26 | 51] => 2
        [27 | 30 | 31 | 32 | 33 | 34 | 36 | 44 | 45 | 46 | 47 | 48] => 1
        [_] => 0
    end
end

# The cell's address is made again, from op i on, before a jump or a
# label (looked for first: no word's name is resolved for it).
[*, i:int | cell:int] -> [* | bool]
word la-again?
    let i k in
        while i rc-en @ < do
            i k la-cell? if 1 ret end
            rc-ep @ i CodeOp.[] CodeOp.kind@ is? [3 | 7 | 17] not if 0 ret end
            1 i+!
        end
        0
    end
end

# From the op being written, the cell's address, on: `x V + x!` or
# `x V - x!`, V code that only computes and reads (`1 +` and `1 -` are ops of
# their own, 32 and 33, by then); or `V x + x!`, what V x+! is.  The + or -'s
# place, or 0: other code, or the cell's value is in a register, or is read soon after
# (the sum is better left in one then).
[* | cell:int] -> [* | i:int]
word la-find
    rc-ei @ 1 +
    let k i in
        i 1 + k la-again? not if 0 ret end
        i la-code 34 != if 0 ret end
        10 for r@ 1 - sc-framep @ k 1 + 8 * == if 0 ret end end
        0
        let d in
            1 i+!
            while i rc-en @ < do
                rc-ep @ i CodeOp.[] i la-code
                let o:CodeOp c in
                    o.kind@ 3 == if
                        o.z@ 2 == if 0 ret end
                        1 d+!
                    elif o.kind@ 17 == if
                        1 d+!
                    elif c is? [12 | 13] d 1 == and c is? [32 | 33 | 12] d 0 == and or if
                        i 1 + k la-cell? i 2 + la-code 2 == and i 3 + la-code 35 == and not if 0 ret end
                        # (a cell of a block around is in no register after)
                        k 32 shr 0 == and-if i 4 + k la-read-soon? end if 0 else i end ret
                    else
                        # (a shift: by the number just before it)
                        c is? [18..20] if
                            rc-ep @ i 1 - CodeOp.[] CodeOp.kind@ 3 == if 2 else 0 end
                        else c la-pops end
                        let n in
                            n 0 == n d > or if 0 ret end
                            d n - 1 + d!
                        end
                    end
                end
                1 i+!
            end
        end
        0
    end
end

global la-inside    # 1: V is being written (`x x + x!`: its x starts no sum)

# `x V + x!` written as `&x V +!`, and - the same, and `V x + x!` as
# `V &x swap +!`: one add in memory.
[* | cell:int] -> [* | bool]
word sc-local-add
    la-inside @ if drop 0 ret end
    dup la-find
    let k at in
        at 0 == if 0 ret end
        sc-room k sc-push-cell
        rc-ei rc-ei @ 2 + !
        # (V was there before the x)
        rc-ei @ at == if at la-code 12 == if sc-nh 0 ! 2 sc-word-emit end end
        1 la-inside!
        while rc-ei @ at < do
            rc-ep @ rc-ei @ CodeOp.[] sc-emit-op
            rc-ei rc-ei @ 1 + !
        end
        0 la-inside!
        sc-room
        sc-nh 0 !
        at la-code let c in
            c is? [32 | 33] if 0 65 c 2 * - sc-push end
            c 13 == sc-addstore
        end
        sc-nh 0 !
        # (past the store: its last op is the one done)
        rc-ei at 3 + !
        1
    end
end

# Its code, through the stack cache.
[* | op:CodeOp] -> [*]
word sc-emit-op
    dup CodeOp.kind@
    let o:CodeOp k in
        k 3 == if o.z@ 2 != if o.x@ sc-room 0 swap sc-push ret end end
        k 17 == if
            o la-cell-of dup sc-local-add if drop else
                # (its value read next: room for that now, or its address is stored)
                rc-ei @ 1 + la-code 34 == if 1 sc-full? if 0 sc-flush end end
                sc-room sc-push-cell
            end ret
        end
        k 7 == if o rc-call ret end
        k 8 == if o.z@ 0 == if o.x@ sc-branch ret end end
        k 9 == if o.z@ 0 == if o.x@ sc-jump ret end end
        k 10 == if o.z@ 0 == if o.x@ sc-label ret end end
        k 11 == if o.x@ o.y@ sc-for-begin ret end
        k 12 == if o.x@ o.y@ sc-for-end ret end
        k 13 == if "    add r13, 8" say sc-rtop -1 ! ret end
        k 27 == if "    add r13, 16" say sc-rtop -1 ! ret end
        k 28 == if o sc-loop-index ret end
        k 4 == if o rc-emit-plain ret end
        k 20 == if 1 sc-flush sc-forget ret end
        k 24 == if ret end
        sc-settle
        o rc-emit-plain
        k 5 == if sc-forget end
    end
end

# The op made last is a construct's own label, jump or branch (a
# list's, a match guard's), not one the stack cache models.
[*] -> [*]
word rc-internal
    rc-st? rc-mute @ not and if rc-ops @ rc-n @ 1 - CodeOp.[] 1 CodeOp.z! end
end

# A word (kind 0), or an inline word compile-time code's flags made one.
[* | entry:Entry] -> [* | bool]
word rc-word-kind?
    dup Entry.kind@ dup 0 == if 2drop 1 ret end
    2 == swap Entry.flags@ 0x10000000000 band 0 != and
end

# An inline word (not one compile-time code's flags made a word:
# 0x10000000000).
[* | entry:Entry] -> [* | bool]
word rc-flag-inline?
    dup Entry.kind@ 2 == swap Entry.flags@ 0x10000000000 band 0 == and
end

# ---- qcall written in place: a quotation of no cells (a q( ... )'s or a
# word's quot) called through its code, one with cells by the stdlib's
# qcall (as a call of a word's address is)

[*] -> [* | p:ptr:rax]
inline :asm qc-labels { lea rax, [rel l2s_vars + 0x17b8] } ;    # the qcalls written in place, which number their labels

# The stdlib's qcall, where calls are copied into their callers.
[* | entry:Entry] -> [* | bool]
word rc-qcall?
    let e:Entry in
        rc-inline-ops 0 == if 0 ret end
        e.name@ e.name_len@ "qcall" s= not if 0 ret end
        e.flags@ 16 band 0 == if 0 ret end
        e lw-rec Def.file@ file-stdlib?
    end
end

# A call of qcall (the entry) in place.
[* | entry:Entry] -> [*]
word rc-qcall-emit
    sc-act @ if 0 sc-flush sc-forget end
    qc-labels @ qc-labels over 1 + !
    let e:Entry id in
        "    mov rax, [r12]" say
        "    cmp qword [rax + 8], 0" say
        "    jne qcall_" put id put-dec "_cells" say
        "    add r12, 8" say
        "    call [rax]" say
        "    jmp qcall_" put id put-dec "_done" say
        "qcall_" put id put-dec "_cells:" say
        "    call " put e.name@ e.name_len@ put-name nl
        "qcall_" put id put-dec "_done:" say
    end
end

# A word's call.
[* | op:CodeOp] -> [*]
word rc-call
    dup CodeOp.x@ over CodeOp.y@ rot rc-res
    let a n e:Entry in
        e if
            e rc-flag-inline? if
                # (not where the text of a body has its return)
                rc-plain? and-if e rc-copying? not and-if e rc-inline-ok? end end if
                    e rc-expand ret
                end
            end
            e.kind@ 0 == and-if e rc-asm-inline? end if
                sc-act @ if
                    e rc-esc dup 255 == if drop e sc-label-push ret end
                    dup 253 >= if e swap sc-label-store ret end
                    dup if 1 - sc-word if ret end else drop end
                    e sc-asm-pop? if ret end
                    sc-settle
                end
                e rc-asm-copy ret
            end
            e rc-qcall? if e rc-qcall-emit ret end
            e rc-auto-inline? if e rc-expand ret end
            # (the builtin syscall takes the literals before it)
            sc-act @ if e dict == sc-flush sc-forget end
            e dict == if rc-syscall ret end
            # (a word's call of itself in its own copy stays a call: one without
            # an end overflows the stack, which is told, and does not hang)
            e rc-word-kind? rc-tail? and e rc-kept-call? not and
            rc-dep @ if e rc-copying? not and end if
                "    jmp " put a n put-name nl
                rc-dep @ if ret end
                rc-ei @ 1 + rc-en @ < if
                    rc-ep @ rc-ei @ 1 + CodeOp.[] CodeOp.kind@ 14 == if rc-ei rc-ei @ 1 + ! end
                end
                ret
            end
        else
            sc-act @ if sc-settle end
        end
        "    call " put a n put-name nl
        # (no tail position, see tail-jumps)
        e if e rc-kept-call? if "    nop" say end end
    end
end

# ---- The builtin syscall written in place ----------------------------------
#
# With its count and number pushed as literals just before it (`<argc>
# <nr>`, or `<nr> <argc>` and a swap), only the registers it takes are
# loaded; else the count is read and clamped to [0, 6].  The literals are
# read back from the code written.

[*] -> [* | p:ptr:rax]
inline :asm sys-labels { lea rax, [rel l2s_vars + 0x2388] } ;    # the clamped syscalls written, which number their labels

# The start of the line of the output that ends at end
# (after its newline).
[* | end:ptr] -> [* | start:ptr]
word out-line-at
    dup 0 <= if drop 0 ret end
    1 -
    while dup 0 > and-if obuf @ over + 1 - u8@ '\n' != end do 1 - end
end

# The output's line from s to e is a n.
[*, s:ptr, e:ptr, a:ptr | n:int] -> [* | bool]
word out-line-is?
    let s e a n in
        e 1 - s - n == and-if obuf @ s + a n memeq end
    end
end

# The output's line from s to e starts with a n.
[*, s:ptr, e:ptr, a:ptr | n:int] -> [* | bool]
word out-line-starts?
    let s e a n in
        e 1 - s - n >= and-if obuf @ s + a n memeq end
    end
end

# A decimal integer (a sign first), spaces around it.
[*, a:ptr | n:int] -> [*, value:int | bool]
word parse-sint
    let a n in
        while n 0 > and-if a u8@ 32 == end do 1 a+! -1 n+! end
        while n 0 > and-if a n + 1 - u8@ 32 == end do -1 n+! end
        n 0 == if 0 0 ret end
        a u8@ '-' ==
        let ng in
            ng if 1 a+! -1 n+! end
            n 0 == if 0 0 ret end
            0 0
            let v i in
                while i n < do
                    a i + u8@ dup '0' < over '9' > or if drop 0 0 ret end
                    '0' - v 10 * + v!
                    1 i+!
                end
                v ng if 0 swap - end 1
            end
        end
    end
end

# The integer of the line from s to e after its
# first skip bytes.
[*, s:ptr, e:ptr | skip:int] -> [*, value:int | bool]
word out-line-int
    let s e k in
        obuf @ s + k + e 1 - s - k - parse-sint
    end
end

# The integer the code written last pushes, taken out of it.
[*] -> [*, value:int | bool]
word out-pop-literal
    on @
    let e in
        e 0 == if 0 0 ret end
        e out-line-at
        let s1 in
            s1 0 == if 0 0 ret end
            s1 out-line-at
            let s2 in
                s2 0 == if 0 0 ret end
                s2 out-line-at
                let s3 in
                    # (a value wider than 32 bits, through rax)
                    s1 e "    mov [r12], rax" out-line-is?
                    s2 s1 "    mov rax, " out-line-starts? and
                    s3 s2 "    sub r12, 8" out-line-is? and
                    s3 0 > and if
                        s3 out-line-at
                        let s4 in
                            s4 s3 "    ; push" out-line-starts? if
                                s2 s1 13 out-line-int
                                dup if on s4 ! end
                                ret
                            end
                        end
                    end
                    s1 e "    mov qword [r12]," out-line-starts?
                    s2 s1 "    sub r12, 8" out-line-is? and
                    s3 s2 "    ; push" out-line-starts? and if
                        s1 e 20 out-line-int
                        dup if on s3 ! end
                        ret
                    end
                    0 0
                end
            end
        end
    end
end

# The line of the code is a %line or the `;%l2at` after one.
[*, start:ptr | end:ptr] -> [* | bool]
word out-place?
    2dup "%line " out-line-starts? if 2drop 1 ret end
    ";%l2at " out-line-starts?
end

# out-pop-literal past the %line lines written last, which
# stay (one before the literal goes with it).
[*] -> [*, value:int | bool]
word out-pop-literal-line
    on @ dup
    while dup 0 > and-if dup out-line-at over out-place? end do out-line-at end
    let e t in
        e t == if out-pop-literal ret end
        e t - dup halloc
        let n buf in
            buf obuf @ t + n memmove
            on t !
            out-pop-literal
            let v ok in
                ok n 0 > and on @ 0 > and if
                    on @ out-line-at
                    dup on @ ";%l2at " out-line-starts? if on swap ! on @ out-line-at end
                    dup on @ "%line " out-line-starts? if on swap ! else drop end
                end
                buf n put-bytes
                v ok
            end
        end
    end
end

# The builtin syscall, in place.
[*] -> [*]
word rc-syscall
    -1 0 0
    let argc nr known in
        out-pop-literal-line if
            nr!
            out-pop-literal-line
            let v ok in
                ok v 0 >= and v 6 <= and if
                    v argc! 1 known!
                else
                    ok if v rc-lit end
                    nr rc-lit
                end
            end
        else
            drop
        end
        known not on @ 0 > and if
            # (`<nr> <argc>` and the swap after them)
            on @ out-line-at
            dup out-line-at
            dup out-line-at
            dup out-line-at
            on @
            let s1 s2 s3 s4 e in
                s1 e "    mov [r12 + 8], rax" out-line-is?
                s2 s1 "    mov [r12], rbx" out-line-is? and
                s3 s2 "    mov rbx, [r12 + 8]" out-line-is? and
                s4 s3 "    mov rax, [r12]" out-line-is? and if
                    on s4 !
                    out-pop-literal-line
                    let a2 ga in
                        ga if out-pop-literal-line else 0 0 end
                        let n2 gn in
                            gn a2 0 >= and a2 6 <= and if
                                a2 argc! n2 nr! 1 known!
                            else
                                gn if n2 rc-lit end
                                ga if a2 rc-lit end
                                "    mov rax, [r12]" say
                                "    mov rbx, [r12 + 8]" say
                                "    mov [r12], rbx" say
                                "    mov [r12 + 8], rax" say
                            end
                        end
                    end
                end
            end
        end
        known if
            nr rc-lit
            "    mov rax, [r12]" say "    add r12, 8" say
            6 for
                6 r@ -
                let k in
                    argc 6 k - >= if
                        "    mov " put k sys-reg put ", [r12]" say
                        "    add r12, 8" say
                    end
                end
            end
            mc-sys? if "    call __l2_mc_sys" say end
            "    syscall" say
            "    sub r12, 8" say "    mov [r12], rax" say
            ret
        end
        sys-labels @ sys-labels over 1 + !
        let id in
            "    mov rax, [r12]" say "    add r12, 8" say
            "    mov rcx, [r12]" say "    add r12, 8" say
            "    ; clamp arg count to [0, 6]" say
            "    cmp rcx, 0" say
            "    jge syscall_" put id put-dec "_count_nonneg" say
            "    xor rcx, rcx" say
            "syscall_" put id put-dec "_count_nonneg:" say
            "    cmp rcx, 6" say
            "    jle syscall_" put id put-dec "_count_clamped" say
            "    mov rcx, 6" say
            "syscall_" put id put-dec "_count_clamped:" say
            6 for
                6 r@ -
                let k in
                    "    cmp rcx, " put 6 k - put-dec nl
                    "    jl syscall_" put id put-dec "_skip_" put k sys-reg say
                    "    mov " put k sys-reg put ", [r12]" say
                    "    add r12, 8" say
                    "syscall_" put id put-dec "_skip_" put k sys-reg put ":" say
                end
            end
            mc-sys? if "    call __l2_mc_sys" say end
            "    syscall" say
            "    sub r12, 8" say "    mov [r12], rax" say
        end
    end
end

# The register of a syscall's argument, the sixth first.
[* | k:int] -> [*, a:ptr | n:int]
word sys-reg
    dup 0 == if drop "r9" ret end
    dup 1 == if drop "r8" ret end
    dup 2 == if drop "r10" ret end
    dup 3 == if drop "rdx" ret end
    4 == if "rsi" ret end
    "rdi"
end

# The integer pushed last is the code written last: taken back (a
# variadic C function's count of extra arguments).
[*] -> [* | bool]
word lit-taken?
    rc? rc-mute @ and if 1 ret end
    rc? if
        rc-last dup and-if dup CodeOp.kind@ 3 == end if
            drop rc-n rc-n @ 1 - ! 1
            ret
        end
        # (--debug's or --annotate-asm's text since: kept, in its place)
        dup if
            dup CodeOp.kind@ 0 == rc-n @ 2 >= and if
                dup 32 - @ 3 == if
                    dup CodeOp.x@ obuf @ + over CodeOp.y@ marks-only? if
                        dup 32 - over 32 memmove
                        opt-cfg @ if rc-ln @ rc-n @ 1 - 8 * + dup 8 - swap @ ! end
                        drop rc-n rc-n @ 1 - ! 1 ret
                    end
                end
            end
        end
        drop 0
        ret
    end
    on @ lit-end @ != if
        # (--debug's, --annotate-asm's or coverage's lines since: kept,
        # in its place)
        lit-end @ 0 > on @ lit-end @ > and and-if obuf @ lit-end @ + on @ lit-end @ - marks-only? end if
            obuf @ lit-at @ + obuf @ lit-end @ + on @ lit-end @ - memmove
            on lit-at @ on @ lit-end @ - + !
            1 ret
        end
        0 ret
    end
    on lit-at @ !
    1
end

# The text there starts with a line of the points' code (up to its %).
[*, addr:ptr | n:int] -> [* | bool]
word point-line?
    pt-code @ str-text
    let a n p m in
        while m 0 > do
            4 p+! -4 m+!
            0 while dup p + u8@ dup '%' != swap '\n' != and do 1 + end
            let k in n k >= if a k p k s= if 1 ret end end end
            p m '\n' index_of_byte 1 + let k in k p+! m k - m! end
        end
    end
    0
end

# The lines are --debug's %line, comments or coverage's marks, no code.
[*, addr:ptr | n:int] -> [* | bool]
word marks-only?
    let a n in
        while n 0 > do
            # (a line, its leading spaces skipped)
            while n 0 > and-if a u8@ 32 == end do 1 a+! -1 n+! end
            n 0 > if
                a u8@ '\n' == a u8@ ';' == or
                n 5 >= and-if a 5 "%line" s= end or
                pt-code @ and-if a n point-line? end or
                not if 0 ret end
            end
            while n 0 > and-if a u8@ '\n' != end do 1 a+! -1 n+! end
            n 0 > if 1 a+! -1 n+! end
        end
        1
    end
end

# Bytes of the output.
[*, addr:ptr | n:int] -> [*]
word put-bytes
    let a n in
        obuf @ on @ + a n memmove
        on on @ n + !
    end
end

# Its code.
[* | op:CodeOp] -> [*]
word rc-emit-op
    sc-act @ if sc-emit-op else rc-emit-plain end
end

# [r13 + 8k], as an operand.
[* | k:int] -> [*]
word li-rcell
    dup 0 == if drop "[r13]" put ret end
    "[r13 + " put 8 * put-dec "]" put
end

# Its code without the stack cache.
[* | op:CodeOp] -> [*]
word rc-emit-plain
    dup CodeOp.kind@
    let o:CodeOp k in
        # (text after a push: the push is not the last code, for a pop to
        # take back; its offset may be one of code since moved)
        k 0 == if
            code o.x@ + o.y@ put-bytes
            o.y@ if pushed -1 ! end
            ret
        end
        k 1 == if push-rax ret end
        k 2 == if pop-rax ret end
        k 3 == if o.z@ 2 == if o.x@ rc-flt else o.x@ rc-lit end ret end
        k 4 == if o.x@ put-def-label ret end
        k 5 == if
            o.x@ dup Entry.label@ 0 >= if dup dce-in-block rc-emit else drop end
            ret
        end
        k 6 == if o.x@ o.y@ inline-body ret end
        k 7 == if o rc-call ret end
        k 8 == if
            "    mov rax, [r12]" say
            "    add r12, 8" say
            "    test rax, rax" say
            "    jz " put o.x@ put-label nl
            ret
        end
        k 9 == if o.x@ jump ret end
        k 10 == if o.x@ def-label ret end
        k 21 == if c-cbs @ if o.x@ rc-c-stacks end ret end
        k 11 == if
            "    mov rax, [r12]" say
            "    add r12, 8" say
            "    cmp rax, 0" say
            "    jle " put o.y@ put-label nl
            o.x@ li-marked? if
                "    sub r13, 16" say
                "    mov [r13 + 8], rax" say
            else
                "    sub r13, 8" say
            end
            "    mov [r13], rax" say
            opt-align @ if "    align 16" say end
            o.x@ def-label
            ret
        end
        k 12 == if
            "    mov rax, [r13]" say
            "    dec rax" say
            "    mov [r13], rax" say
            "    jg " put o.x@ put-label nl
            o.x@ li-marked? if "    add r13, 16" say else "    add r13, 8" say end
            o.y@ def-label
            ret
        end
        k 13 == if "    add r13, 8" say ret end
        k 27 == if "    add r13, 16" say ret end
        k 28 == if
            "    mov rax, " put o.z@ 1 + li-rcell nl
            "    sub rax, " put o.z@ li-rcell nl
            push-rax
            ret
        end
        k 29 == if o.y@ if "    add r13, " put o.y@ 8 * put-dec nl end ret end
        k 30 == if
            o.x@ li-marked? if
                "    sub r13, 16" say
                "    mov [r13 + 8], rax" say
            else
                "    sub r13, 8" say
            end
            "    mov [r13], rax" say
            ret
        end
        k 31 == if o.x@ li-marked? if "    add r13, 16" say else "    add r13, 8" say end ret end
        k 16 == if
            "    ; push S" put o.x@ put-dec nl
            "    sub r12, 8" say
            "    lea rax, [rel S" put o.x@ put-dec "]" say
            "    mov [r12], rax" say
            o.y@ rc-lit
            ret
        end
        k 17 == if
            o.x@ dup 0 == if
                drop "    lea rax, [rbp - " put
            else
                "    mov rax, rbp" say
                for "    mov rax, [rax]" say end
                "    lea rax, [rax - " put
            end
            o.y@ 1 + 8 * put-dec "]" say
            "    sub r12, 8" say
            "    mov [r12], rax" say
            ret
        end
        k 18 == if
            "    sub r13, 8" say
            "    mov [r13], rbp" say
            "    mov rbp, r13" say
            "    sub r13, " put o.x@ 8 * put-dec nl
            ret
        end
        k 19 == if
            "    mov r13, rbp" say
            "    mov rbp, [r13]" say
            "    add r13, 8" say
            ret
        end
        k is? [14 | 15] if "    ret" say ret end
    end
end
