# Of l2s.sl, the compiler: the words the program reaches from main, by the operations read.

var rch-stk                     # the words reached whose calls are not
var rch-sp                      # followed yet, how many
var rch-idx                     # the calls (cl-tab) by caller: their
var rch-off                     # numbers, each caller's first
var rch-raw                     # mark-reached follows a CT reader's calls as parsed too
var rc-from                     # the first entry the optimizer's passes
                                # read (the library's eval: the text's)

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

# A byte of a label (for the names read in the code).
[* | c:int] -> [* | bool]
word dce-label-char?
    dup is_alnum? over '_' == or over '$' == or over '.' == or over '@' == or swap '?' == or
end

var ct-keep-out                 # the next macro ct-invoke runs adds its
                                # output to the running macro's
var dce-ran                     # syscall's, a C function's) named (a byte
                                # an entry), when drop-unused ran
var dce-nmd                     # the labels written after the words (the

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

# The next string the text names from i on, as the code does ([rel Sk], or
# [rel Sk + N], an offset -O3 folded into it):
# j past its number; j = n when there is none.
[*, addr:ptr, n:int | i:int] -> [*, j:int | k:int]
:asm str-ref-next {
    mov rcx, [r12]
    mov rdx, [r12 + 8]
    mov rsi, [r12 + 16]
    add r12, 8
    mov eax, 0x5b5b5b5b         ; "[[[["
    movd xmm1, eax
    pshufd xmm1, xmm1, 0
.top:
    lea rax, [rcx + 16]
    cmp rax, rdx
    ja .one
    ; (16 bytes at once up to the next [)
    movdqu xmm0, [rsi + rcx]
    pcmpeqb xmm0, xmm1
    pmovmskb eax, xmm0
    test eax, eax
    jnz .found
    add rcx, 16
    jmp .top
.found:
    bsf eax, eax
    add rcx, rax
.one:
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
