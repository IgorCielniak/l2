# Of l2s.sl: what an :asm word does with memory, read off its text: the inputs it reads or
# writes through, those it stores somewhere, and what each of its outputs is made of.  So
# the checks know an :asm word of any program as they know the library's, without a name.
#
# The text is followed line by line, with what each register is made of; a label has what all
# that come to it have, and the text is read again until no label has more.  Where the text
# cannot tell (a call, a jump out of it, an instruction not known here) `known` is 0.

const AT_MAX_IN 48              # inputs at most; the bits above are:
const AT_LOADED 0x1000000000000     # something read from memory
const AT_PLACE 0x2000000000000      # the address of a place of the program, or a cell of a stack
const AT_CELLS 64               # cells of the stack followed: AT_TOP is the top input's
const AT_TOP 32
const AT_STACK 32               # what is pushed, or kept over [rsp]
const AT_REGS 33                # the general registers, 16 xmm ones, and that

struct AsmTouch
    field known bool
    field nin int
    field nout int
    field reads int             # a bit for each input read through (bit 0: the lowest)
    field writes int            # ... written through
    field keeps int             # ... stored in memory
    field sure int              # ... read or written through on each call
    field asked int             # ... compared with 0
    field given int             # ... given to the kernel, which reads or writes there
    field same int              # the outputs that are just an input
    field other int             # 1 reads, 2 writes at an address that is no input's, 4 a system call
    field outs int*             # what each output is made of: inputs' bits, AT_LOADED, AT_PLACE
    field fact ptr              # the memory check's MemFact of it, as first made
end

const AT_LABELS 96
struct AtLabel
    field name ptr
    field name_len int
    field sp int                # at-sp there
    field regs int 33           # AT_REGS
end

global at-tab                   # the facts by entry (0: not asked for yet), at-cap of them
global at-cap
table at-reg 264                # AT_REGS: what each is made of at the line
table at-exit 264               # and where the text is left
table at-cell 512               # AT_CELLS: what is stored in each
table at-set 512                # a cell was stored
table at-mnem 24                # the instruction, a C string
global at-t                     # the AsmTouch being made
global at-ptrs                  # the inputs that are addresses, by the effect
global at-sp                    # how many bytes of the stack are taken before the line
global at-moved                 # a fact changed: once more
global at-dead                  # the line is not come to from the one before it
global at-labels                # AtLabel, AT_LABELS at most
global at-nlabels
global at-num                   # the number moved to rax last (-1: none)
global at-open                  # no jump came yet
global at-a                     # the line's operands: where they start,
global at-e                     # and its end

# The number of a register's name (rax 0 ... r15 15, xmm0 16 ...), of any size; -1: no register.
[*, a:ptr | n:int] -> [* | r:int]
word at-reg-of
    let a n in
        n 2 < or-if n 5 > end if -1 ret end
        n 3 > and-if a 1 + 2 "mm" s= end and-if a u8@ dup 'x' == swap 'y' == or end if
            a 3 + n 3 - ad-num if 16 + else drop -1 end ret
        end
        a u8@ 'r' == and-if a 1 + u8@ dup '0' >= swap '9' <= and end if
            a 1 + n 1 - let p m in
                p m 1 - + u8@ is? ['d' | 'w' | 'b'] if -1 m+! end
                p m ad-num if dup 8 >= over 15 <= and not if drop -1 end else drop -1 end ret
            end
        end
        a n match
            ["rax" | "eax" | "ax" | "al" | "ah"] => 0 ["rcx" | "ecx" | "cx" | "cl" | "ch"] => 1
            ["rdx" | "edx" | "dx" | "dl" | "dh"] => 2 ["rbx" | "ebx" | "bx" | "bl" | "bh"] => 3
            ["rsp" | "esp"] => 4 ["rbp" | "ebp" | "bp" | "bpl"] => 5
            ["rsi" | "esi" | "si" | "sil"] => 6 ["rdi" | "edi" | "di" | "dil"] => 7
            [_] => -1
        end
    end
end

# The bits added to what register r is made of.
[*, bits:int | r:int] -> [*]
word at-mix 8 * at-reg + dup @ rot bor ! end

# What dst has is added to what is at src, for all registers; 1: that had not all of it.
[*, src:ptr | dst:ptr] -> [* | more:bool]
word at-join
    0 let src dst more in
        AT_REGS for i in
            dst i 8 * + @ dup src i 8 * + @ bor let was new in
                was new != if dst i 8 * + new ! 1 more! end
            end
        end
        more
    end
end

[* | r:int] -> [* | bits:int]
word at-of 8 * at-reg + @ end

# The register (all of it: 32 bits or more) is given something new.
[*, a:ptr | n:int] -> [*]
word at-anew
    let a n in
        a n at-reg-of let r in
            r 0 >= and-if a u8@ is? ['r' | 'e' | 'x' | 'y'] end and-if a n + 1 - u8@ is? ['b' | 'w'] not end if at-reg r 8 * + 0 ! end
        end
    end
end

# The next operand at at-a (length 0: none).
[*] -> [*, a:ptr | n:int]
word at-operand
    at-a @ at-e @ 0 let p e deep in
        while p e < and-if p u8@ ' ' <= end do 1 p+! end
        p let q in
            while q e < and-if q u8@ ',' != deep or end do
                q u8@ dup '[' == if 1 deep! end ']' == if 0 deep! end
                1 q+!
            end
            q 1 + e min at-a!
            p q p - trim-blanks
        end
    end
end

# An operand in memory: at an address.
[*, a:ptr | n:int] -> [* | bool]
word at-memory? let a n in a n '[' index_of_byte 0 >= end end

# The registers named in the brackets, by what they are made of; the stack's by *sp (1: an
# address in the L2 stack, 2: over rsp) and the offset there.
[*, a:ptr | n:int] -> [*, bits:int, sp:int | offset:int]
word at-address
    0 0 0 1 let a n bits sp off sign in
        a n '[' index_of_byte 1 + dup a+! n swap - n!
        while n 0 > and-if a u8@ ']' != end do
            a u8@ let c in
                c '-' == if -1 sign! 1 a+! -1 n+! continue end
                c '+' == if 1 sign! 1 a+! -1 n+! continue end
                c word-byte? not if 1 a+! -1 n+! continue end
            end
            0 while dup n < and-if a over + u8@ word-byte? end do 1 + end
            let k in
                a k at-reg-of let r in
                    r 12 == if 1 sp! elif r 4 == or-if r 5 == and-if 5 at-of AT_PLACE == end end if 2 sp!
                    elif r 13 == if AT_PLACE bits bor bits!
                    elif r 0 >= if
                        # (an index that is multiplied is no address)
                        a k + n k - "*" starts_with? and-if a k + n k - "*1" starts_with? not end not if r at-of bits bor bits! end
                    elif a u8@ dup '0' >= swap '9' <= and if
                        a k parse_int if sign * off+! else drop end
                    else AT_PLACE bits bor bits! end
                end
                k a+! n k - n!
            end
        end
        bits sp off
    end
end

[* | c:int] -> [* | bool]
word word-byte? dup '_' == over '.' == or over '$' == or swap c-isalnum or end

# Of what the address is made of, the inputs it is an address in.
[* | bits:int] -> [* | bits:int]
word at-inputs
    AT_LOADED 1 - band dup at-ptrs @ band dup if nip else drop end
end

# The cell of the stack at the offset (-1: too far).
[* | offset:int] -> [* | cell:int]
word at-cell-at
    at-sp @ + dup 7 band if drop -1 ret end
    8 / AT_TOP + dup 0 < over AT_CELLS >= or if drop -1 end
end

# What the operand is made of; one in memory is read.
[*, a:ptr | n:int] -> [* | bits:int]
word at-read
    let a n in
        n 0 == if 0 ret end
        a n at-memory? if
            a n at-address let bits sp off in
                sp 1 == if
                    off at-cell-at let c in
                        c 0 < if at-give-up 0 ret end
                        at-t @ as AsmTouch AsmTouch.nin@ 1 - c AT_TOP - - let i in
                            at-cell c 8 * + @ i 0 >= c AT_TOP >= and if 1 i shl bor elif at-set c 8 * + @ not if AT_LOADED bor end ret
                        end
                    end
                end
                sp 2 == if AT_STACK at-of ret end
                bits at-through-read AT_LOADED ret
            end
        end
        a n at-reg-of let r in
            r 0 >= if
                r 12 == r 13 == or r 4 == or if AT_PLACE else r at-of end ret
            end
        end
        # (a number, or the address of a place)
        a u8@ dup '0' >= over '9' <= and swap dup '-' == swap '\'' == or or if 0 else AT_PLACE end
    end
end

[* | bits:int] -> [*]
word at-through-read
    dup at-inputs at-t @ as AsmTouch let bits in_ t:AsmTouch in
        in_ 0 == if t.other@ 1 bor t.other! end
        t.reads@ in_ bor t.reads!
        at-open @ if t.sure@ in_ bor t.sure! end
    end
end

[*] -> [*]
word at-give-up at-t @ as AsmTouch 0 AsmTouch.known! end

# The bits put in the operand (merely: besides what is there; a write all the same).
[*, bits:int, a:ptr | n:int] -> [*]
word at-write
    at-t @ as AsmTouch let bits a n t:AsmTouch in
        a n at-memory? if
            a n at-address let ab sp off in
                sp 1 == if
                    off at-cell-at let c in
                        c 0 < if at-give-up ret end
                        at-set c 8 * + 1 !
                        at-cell c 8 * + let p in p @ bits bor dup p @ != if p swap ! 1 at-moved! else drop end end
                    end
                    ret
                end
                sp 2 == if bits AT_STACK at-mix ret end
                ab at-inputs let in_ in
                    in_ 0 == if t.other@ 2 bor t.other! end
                    t.writes@ in_ bor t.writes!
                    at-open @ if t.sure@ in_ bor t.sure! end
                end
                t.keeps@ bits AT_LOADED 1 - band bor t.keeps!
            end
            ret
        end
        a n at-reg-of let r in
            r 0 < if at-give-up ret end
            # (the stacks' registers: `add r12, N`, see at-stack-moved; else not followed)
            r 12 == r 13 == or r 4 == or if at-give-up ret end
            bits r at-mix
            r 0 == if -1 at-num! end
        end
    end
end

# add, sub or lea of r12 by a number: the stack's top moved.  0: the line is no such one.
[*] -> [* | bool]
word at-stack-moved?
    at-a @ at-operand at-operand let was a n b bn in
        # (room taken over rsp, and given back)
        a n "rsp" s= if
            at-mnem dup strlen match
                ["add" | "sub" | "and" | "lea"] =>
                ["mov"] => b bn "rbp" s= not if at-give-up end
                [_] => at-give-up
            end
            1 ret
        end
        a n "r12" s= not if was at-a! 0 ret end
        at-mnem dup strlen match
            ["add"] => b bn parse_int not if drop at-give-up 0 end at-sp+!
            ["sub"] => b bn parse_int not if drop at-give-up 0 end neg at-sp+!
            ["lea"] =>
                b bn at-address let bits sp off in
                    sp 1 == bits 0 == and if off at-sp+! else at-give-up end
                end
            [_] => at-give-up
        end
        1
    end
end

# The label of the name, with what comes to it from here.
[*, a:ptr | n:int] -> [* | l:AtLabel|0]
word at-to
    at-labels @ 0 == if AT_LABELS AtLabel.size * halloc at-labels! end
    let a n in
        at-nlabels @ for i in
            at-labels @ i AtLabel.[] let l:AtLabel in
                l.name@ l.name_len@ a n s= if
                    at-dead @ not if
                        l.sp@ at-sp @ != if at-give-up end
                        at-reg l.regs.addr at-join if 1 at-moved! end
                    end
                    l ret
                end
            end
        end
        at-dead @ if 0 ret end
        at-nlabels @ AT_LABELS >= if at-give-up 0 ret end
        at-labels @ at-nlabels @ AtLabel.[] let l:AtLabel in
            1 at-nlabels+! 1 at-moved!
            a l.name! n l.name_len! at-sp @ l.sp!
            at-reg l.regs.addr AT_REGS 8 * copy-bytes
            l
        end
    end
end

# The label here.
[*, a:ptr | n:int] -> [*]
word at-label
    0 at-open! -1 at-num!
    at-to let l:AtLabel in
        l 0 == if ret end
        l.sp@ at-sp!
        l.regs.addr at-reg AT_REGS 8 * copy-bytes
        0 at-dead!
    end
end

# The text is left here.
[*] -> [*]
word at-left
    at-dead @ if ret end
    at-reg at-exit at-join drop
    at-end-sp @ -1 == if at-sp @ at-end-sp! elif at-end-sp @ at-sp @ != if at-give-up end
    at-cut
end

# What follows is come to only by a label.
[*] -> [*]
word at-cut 1 at-dead! 0 at-open! at-reg AT_REGS 8 * 0 fill-bytes end

global at-end-sp                # at-sp where the text is left (-1: not yet)

# The registers that an instruction uses without naming them.
[*] -> [* | known:bool]
word at-string-op?
    at-mnem dup strlen let a n in
        n 5 != or-if a 4 + u8@ is? ['b' | 'w' | 'd' | 'q'] not end if 0 ret end
        at-operand nip if 0 ret end
        a 4 match
            ["movs"] => 6 at-of at-through-read 7 at-of at-through-write AT_LOADED 7 at-of at-through-keep
            ["stos"] => 7 at-of at-through-write 0 at-of 7 at-of at-through-keep
            ["lods"] => 6 at-of at-through-read AT_LOADED 0 at-mix
            ["scas"] => 7 at-of at-through-read
            ["cmps"] => 6 at-of at-through-read 7 at-of at-through-read
            [_] => 0 ret
        end
        1
    end
end

[* | bits:int] -> [*]
word at-through-write
    at-inputs at-t @ as AsmTouch let in_ t:AsmTouch in
        in_ 0 == if t.other@ 2 bor t.other! end
        t.writes@ in_ bor t.writes!
        at-open @ if t.sure@ in_ bor t.sure! end
    end
end

# What is stored by an instruction that names no operand.
[*, bits:int | at:int] -> [*]
word at-through-keep
    drop at-t @ as AsmTouch let bits t:AsmTouch in t.keeps@ bits AT_LOADED 1 - band bor t.keeps! end
end

# One that writes its first operand, made of the others only.
[* | mnem:str] -> [* | bool]
word at-moves?
    let a n in
        a n "mov" starts_with? if
            a n match ["movhps" | "movlps" | "movhpd" | "movlpd" | "movhlps" | "movlhps"] => 0 [_] => 1 end ret
        end
        a n "vmov" starts_with? or-if a n "cvt" starts_with? end or-if a n "sqrt" starts_with? end or-if a n "pmovmskb" s= end
        or-if a n "pshuf" starts_with? end or-if a n "lddqu" s= end or-if a n "round" starts_with? end
        or-if a n match ["bsf" | "bsr" | "lzcnt" | "tzcnt" | "popcnt"] => 1 [_] => 0 end end
    end
end

# An SSE instruction's mnemonic (lowercase, a C string) that writes only
# its first operand: movsd as the string instruction has no operands.
[* | mnem:ptr] -> [* | bool]
word ir_sse_mnem?
    dup c-strlen
    match
        ["movq"] => 1 ["movd"] => 1 ["movsd"] => 1 ["movss"] => 1 ["movapd"] => 1 ["movaps"] => 1
        ["movupd"] => 1 ["movups"] => 1 ["addsd"] => 1 ["addss"] => 1 ["subsd"] => 1 ["subss"] => 1
        ["mulsd"] => 1 ["mulss"] => 1 ["divsd"] => 1 ["divss"] => 1 ["sqrtsd"] => 1 ["sqrtss"] => 1
        ["minsd"] => 1 ["minss"] => 1 ["maxsd"] => 1 ["maxss"] => 1 ["andpd"] => 1 ["andps"] => 1
        ["andnpd"] => 1 ["andnps"] => 1 ["orpd"] => 1 ["orps"] => 1 ["xorpd"] => 1 ["xorps"] => 1
        ["ucomisd"] => 1 ["ucomiss"] => 1 ["comisd"] => 1 ["comiss"] => 1 ["cvtsi2sd"] => 1
        ["cvtsi2ss"] => 1 ["cvttsd2si"] => 1 ["cvttss2si"] => 1 ["cvtsd2si"] => 1 ["cvtss2si"] => 1
        ["cvtsd2ss"] => 1 ["cvtss2sd"] => 1 ["roundsd"] => 1 ["roundss"] => 1 ["pxor"] => 1
        ["unpcklpd"] => 1 ["movmskpd"] => 1
        # the integer ones (SSE2)
        ["movdqu"] => 1 ["movdqa"] => 1 ["movhlps"] => 1 ["movlhps"] => 1 ["pmovmskb"] => 1
        ["pshufd"] => 1 ["pshuflw"] => 1 ["pshufhw"] => 1 ["punpcklbw"] => 1 ["punpcklwd"] => 1
        ["punpckldq"] => 1 ["punpcklqdq"] => 1 ["punpckhbw"] => 1 ["punpckhwd"] => 1
        ["punpckhdq"] => 1 ["punpckhqdq"] => 1 ["pcmpeqb"] => 1 ["pcmpeqw"] => 1 ["pcmpeqd"] => 1
        ["pcmpgtb"] => 1 ["pcmpgtw"] => 1 ["pcmpgtd"] => 1 ["pand"] => 1 ["pandn"] => 1 ["por"] => 1
        ["paddb"] => 1 ["paddw"] => 1 ["paddd"] => 1 ["paddq"] => 1 ["psubb"] => 1 ["psubw"] => 1
        ["psubd"] => 1 ["psubq"] => 1 ["psadbw"] => 1 ["pmuludq"] => 1 ["pmullw"] => 1
        ["pmaddwd"] => 1 ["pminub"] => 1 ["pmaxub"] => 1 ["packuswb"] => 1 ["packsswb"] => 1
        ["pslldq"] => 1 ["psrldq"] => 1 ["psllw"] => 1 ["pslld"] => 1 ["psllq"] => 1 ["psrlw"] => 1
        ["psrld"] => 1 ["psrlq"] => 1 ["psraw"] => 1 ["psrad"] => 1
        [_] => 0
    end
end

# One that changes its first operand by the others (or itself alone).
[* | mnem:str] -> [* | bool]
word at-changes?
    let a n in
        a n match
            ["add" | "sub" | "and" | "or" | "xor" | "adc" | "sbb" | "shl" | "shr" | "sal" | "sar"] => 1
            ["rol" | "ror" | "rcl" | "rcr" | "shld" | "shrd" | "inc" | "dec" | "neg" | "not"] => 1
            ["bts" | "btr" | "btc" | "bswap" | "crc32" | "bextr" | "pinsrw" | "pinsrq" | "pinsrd"] => 1
            ["movhps" | "movlps" | "movhpd" | "movlpd" | "movhlps" | "movlhps"] => 1
            ["shufps" | "shufpd" | "unpckhpd" | "unpcklps" | "haddpd" | "aesenc" | "aesenclast"] => 1
            ["aesdec" | "aesdeclast" | "aesimc" | "aeskeygenassist" | "pclmulqdq"] => 1
            [_] => 0
        end
        or-if at-mnem ir_sse_mnem? end or-if n 4 > and-if a n "ps" ends_with? a n "pd" ends_with? or a n "ss" ends_with? or a n "sd" ends_with? or end end or-if a n "cmov" starts_with? end or-if a n "sha" starts_with? end
        # (AVX: the first is made of the others)
        or-if a u8@ 'v' == end
        or-if a u8@ 'p' == and-if a n "pop" starts_with? not end and-if a n match ["push" | "pushfq" | "prefetchnta" | "prefetcht0" | "pause"] => 0 [_] => 1 end end end
    end
end

# A system call the kernel keeps an address of, or takes the memory in, or one not known.
[* | number:int] -> [* | bool]
word at-kept?
    is? [-1 | 9 | 10 | 11 | 12 | 13 | 25 | 28 | 56 | 58 | 131 | 157 | 158 | 206..210 | 218 | 233 | 273 | 425..427 | 435]
end

# An instruction of the x87: what it stores is computed.
[*] -> [*]
word at-x87
    at-mnem dup strlen at-operand let m n a an in
        an 0 == or-if a an at-memory? not end if ret end
        m n "fst" starts_with? m n "fist" starts_with? or m n "fnst" starts_with? or if 0 a an at-write else a an at-read drop end
    end
end

# The line's instruction (at-mnem), its operands at at-a.
[*] -> [*]
word at-insn
    at-mnem dup strlen let m n in
        m n match
            ["cmp" | "test" | "ucomisd" | "ucomiss" | "comisd" | "comiss" | "bt" | "ptest"] =>
                at-operand at-operand let a an b bn in
                    a an at-read b bn at-read let x y in
                        # (with itself or 0: whether there is one)
                        a an b bn s= b bn "0" s= or if at-t @ as AsmTouch let t:AsmTouch in t.asked@ x AT_LOADED 1 - band bor t.asked! end end
                    end
                end
                ret
            ["syscall"] =>
                at-t @ as AsmTouch let t:AsmTouch in
                    t.other@ 7 bor t.other!
                    7 at-of 6 at-of bor 2 at-of bor 10 at-of bor 8 at-of bor 9 at-of bor AT_LOADED 1 - band let bits in
                        at-num @ at-kept? if t.keeps@ bits bor t.keeps! else t.given@ bits at-inputs bor t.given! end
                    end
                end
                "rax" at-anew AT_LOADED 0 at-mix -1 at-num! ret
            ["rdtsc" | "rdtscp" | "cpuid" | "nop" | "pause" | "cld" | "std" | "mfence" | "lfence" | "sfence" | "vzeroupper" | "extern" | "ud2" | "int3" | "emms"] => ret
            ["cqo" | "cdq"] => "rdx" at-anew 0 at-of 2 at-mix ret
            ["cdqe" | "cwde"] => ret
            ["ret"] => at-left ret
            ["lea"] =>
                at-operand at-operand let a an b bn in
                    b bn at-address let bits sp off in sp if AT_PLACE bits bor bits! end a an at-anew bits a an at-write end
                end
                ret
            ["push"] => at-operand at-read AT_STACK at-mix ret
            ["pop"] => at-operand let a an in a an at-anew AT_STACK at-of a an at-write end ret
            ["mul" | "div" | "idiv"] =>
                at-operand at-read 0 at-of bor 2 at-of bor dup 0 at-mix 2 at-mix ret
            ["imul"] =>
                at-operand at-operand let a an b bn in
                    bn 0 == if a an at-read 0 at-of bor dup 0 at-mix 2 at-mix ret end
                    at-operand let c cn in
                        b bn at-read cn 0 == if a an at-read bor else a an at-anew end a an at-write
                    end
                end
                ret
            ["xchg" | "xadd" | "cmpxchg"] =>
                at-operand at-operand let a an b bn in
                    a an at-read b bn at-read let x y in
                        y a an at-write m n "cmpxchg" s= if x 0 at-mix else x b bn at-write end
                    end
                end
                ret
            [_] =>
        end
        m n "set" starts_with? if
            # (a byte of it is 0 or 1, and the rest is cleared before or after)
            at-operand let a an in
                a an at-memory? if 0 a an at-write else a an at-reg-of 0 max 8 * at-reg + 0 ! end
            end
            ret
        end
        m n "prefetch" starts_with? if ret end
        m u8@ 'j' == if
            at-operand let a an in
                # (--check-overflow's jump to a report does not come back)
                an and-if a a an + ov-jump? end if ret end
                an 0 == or-if a u8@ '.' != end if at-give-up ret end
                a an at-to drop 0 at-open!
                m n "jmp" s= if at-cut end
            end
            ret
        end
        m u8@ 'f' == if at-x87 ret end
        at-a @ let was in
            at-string-op? if ret end
            was at-a!
        end
        m n at-moves? let moves in
            moves or-if m n at-changes? end not if at-give-up ret end
            at-operand at-operand let a an b bn in
                # (a register by itself is 0)
                moves not and-if a an b bn s= end and-if m n "xor" s= or-if m n "pxor" s= end or-if m n "xorps" s= end or-if m n "xorpd" s= end end if a an at-anew a an at-reg-of 0 == if 0 at-num! end ret end
                b bn at-read at-operand at-read bor at-operand at-read bor
                moves if a an at-anew else a an at-read bor end
                a an at-write
                # (the number of a system call)
                moves and-if a an "rax" s= or-if a an "eax" s= end end if b bn parse_int not if drop -1 end at-num! end
            end
        end
    end
end

[*, a:ptr | e:ptr] -> [*]
word at-line
    let a e in
        # (its comment left out)
        a let p in while p e < and-if p u8@ ';' != end do 1 p+! end p e! end
        a e a - trim-blanks let n in a!
            n 0 == if ret end
            a n ':' index_of_byte let c in
                c 0 >= and-if a c '[' index_of_byte 0 < end if
                    a c trim-blanks at-label
                    c 1 + a+! n c - 1 - n! a n trim-blanks n! a!
                    n 0 == if ret end
                end
            end
            begin
                0 while dup n < and-if a over + u8@ ' ' > end do 1 + end
                let k in
                    k 20 > if at-give-up ret end
                    k for i in a i + u8@ dup 'A' >= over 'Z' <= and if 32 + end at-mnem i + swap u8! end
                    at-mnem k + 0 u8!
                    a k + at-a! a n + at-e!
                    at-mnem k match
                        ["lock" | "rep" | "repe" | "repz" | "repne" | "repnz"] =>
                            k a+! n k - n! a n trim-blanks n! a!
                            n 0 == if at-give-up ret end
                            # (a count of 0: nothing is read)
                            at-mnem k "lock" s= not if 0 at-open! end
                            continue
                        [_] =>
                    end
                end
                break
            again
            at-stack-moved? not if at-insn end
        end
    end
end

# The text read through once.
[*, a:ptr | n:int] -> [*]
word at-lines
    1 at-open! -1 at-num! 0 at-sp! 0 at-dead!
    let a n in
        a n + let e in
            while a e < do
                a while dup e < and-if dup u8@ '\n' != end do 1 + end
                let q in a q at-line q 1 + a! end
            end
        end
    end
end

# The inputs whose type is an address's, or says nothing, by the effect fx-read has just read.
[* | nin:int] -> [* | bits:int]
word at-addresses
    0 let nin bits in
        nin AT_MAX_IN min for i in
            fx-ina @ fx-inn @ i mz-item let a n in
                a n ":ptr" contains? a n "ptr" starts_with? or a n "*" contains? or if 1 i shl bits bor bits! end
            end
        end
        bits
    end
end

# The inputs in the registers they are declared in.
[* | r:AsmDecl] -> [*]
word at-inputs-in
    let r:AsmDecl in r.nins@ for i in 1 r.nins@ 1 - i - shl i r ad-in OperandIn.gen@ at-mix end end
end

# What is known of the :asm word (0: it is none, or nothing is).
[* | entry:Entry] -> [* | touch:AsmTouch|0]
word asm-touch
    dup entry-no let e:Entry k in
        k at-cap @ >= if
            k 1024 + at-cap @ 2 * max let c in
                at-tab @ if at-tab @ c 8 * hrealloc else c 8 * halloc end at-tab!
                at-tab @ at-cap @ 8 * + c at-cap @ - 8 * 0 fill-bytes
                c at-cap!
            end
        end
        at-tab @ k 8 * + let at:ptr in
            at @ let had in had 1 == if 0 ret end had if had as AsmTouch ret end end
            at 1 !
            e.flags@ 16 band 0 == e.asmtext@ 0 == or if 0 ret end
            e mz-read
            fx-ok @ fx-in @ 0 >= and fx-out @ 0 >= and not if 0 ret end
            fx-in @ AT_MAX_IN > fx-out @ AT_TOP >= or if 0 ret end
            AsmTouch.size halloc let t:AsmTouch in
                t AsmTouch.size 0 fill-bytes
                t at-t! 1 t.known! fx-in @ t.nin! fx-out @ t.nout!
                fx-in @ at-addresses at-ptrs!
                at-cell AT_CELLS 8 * 0 fill-bytes at-set AT_CELLS 8 * 0 fill-bytes
                e ad-rec let r:AsmDecl in
                    r and-if r.mid@ end let mid in
                        0 at-nlabels! -1 at-end-sp! at-exit AT_REGS 8 * 0 fill-bytes
                        begin
                            0 at-moved!
                            at-reg AT_REGS 8 * 0 fill-bytes
                            mid if r at-inputs-in end
                            mid if r.mid@ else e.asmtext@ end str-text at-lines
                            at-left
                            t.known@ not if t hfree 0 ret end
                            at-moved @ not if break end
                        again
                        # (it does not come back)
                        at-end-sp @ -1 == if 0 at-end-sp! end
                        t.nout@ 8 * 8 + halloc t.outs!
                        t.nout@ for i in
                            t.outs@ i 8 * +
                            mid if
                                # (ad-in and ad-out count from the top)
                                t.nout@ 1 - i - r ad-out let o:OperandOut in
                                    o.cell@ 0 >= o.input@ 0 >= or if t.same@ 1 i shl bor t.same! end
                                    o.cell@ 0 >= if 1 t.nin@ 1 - o.cell@ - shl elif o.input@ 0 >= if 1 t.nin@ 1 - o.input@ - shl else at-exit o.gen@ 8 * + @ end
                                end
                            else
                                at-end-sp @ 8 / AT_TOP + t.nout@ 1 - i - + let c in
                                    at-set c 8 * + @ if at-cell c 8 * + @
                                    else t.nin@ 1 - c AT_TOP - - let j in j 0 >= j t.nin@ < and if t.same@ 1 i shl bor t.same! 1 j shl else AT_LOADED end end end
                                end
                            end
                            !
                        end
                    end
                end
                at t ! t
            end
        end
    end
end

global at-warmed                # the entries gone through, + 1 (0: at-warm was not called yet)

# What is known of the :asm words found before the check of an input, from the second on: that
# check is a process of its own, and would find it for itself each time.
[*] -> [*]
word at-warm
    at-warmed @ 0 == if 1 at-warmed! ret end
    at-warmed @ 1 - nwords @ range i in
        dict i Entry.[] let e:Entry in e.flags@ 16 band and-if e.asmtext@ end if e asm-touch drop end end
    end
    nwords @ 1 + at-warmed!
end

# --emit-touches: each :asm word that the program calls, and what it does.
[*] -> [*]
word at-show
    nwords @ for i in
        dict i Entry.[] let e:Entry in
            e.flags@ 16 band 0 != and-if e.asmtext@ end and-if e Entry.seen@ end if
                e asm-touch let t:AsmTouch in
                    ct-tb-n @ let s in
                        e.name@ e.name_len@ tb-append
                        t 0 == if ": not known" tb-append else
                            t.nin@ for k in
                                " " tb-append
                                t.reads@ t.writes@ bor t.keeps@ bor k shr 1 band not if "-" tb-append end
                                t.reads@ k shr 1 band if "r" tb-append end t.writes@ k shr 1 band if "w" tb-append end
                                t.keeps@ k shr 1 band if "k" tb-append end t.sure@ k shr 1 band if "!" tb-append end
                                t.given@ k shr 1 band if "s" tb-append end
                            end
                            " ->" tb-append
                            t.nout@ for k in
                                " " tb-append t.same@ k shr 1 band if "=" tb-append end t.outs@ k 8 * + @ let b in
                                    t.nin@ for j in b j shr 1 band if j tb-dec end end
                                    b AT_LOADED band if "m" tb-append end b AT_PLACE band if "p" tb-append end
                                    b 0 == if "c" tb-append end
                                end
                            end
                            t.other@ if " other " tb-append t.other@ tb-dec end
                        end
                        "\n" tb-append
                        1 s tb-take str-text write-all
                    end
                end
            end
        end
    end
end

# ---- Whether what a mark says is so

# An error at the definition (its mark): the message is in ct-tb from lint-s on.
[* | entry:Entry] -> [*]
word at-mark-error
    let e:Entry in
        lint-s @ tb-take str-text e lw-rec let a n r:Def in
            "error" "definition-modifier-invalid" a n r.file@ file-abs-path str-text r.line@ r lw-col 4 dg-render
        end
        dg-errs dg-errs @ 1 + !
    end
end

# An :asm word marked pure: it stores nothing, and makes no system call.
[* | entry:Entry] -> [*]
word pure-check-asm
    dup asm-touch let e:Entry t:AsmTouch in
        t 0 == if ret end
        t.writes@ t.other@ 6 band bor 0 == if ret end
        e pure-head
        t.writes@ if "writes at an address it is given" elif t.other@ 4 band if "makes a system call" else "writes to memory of its own" end tb-append
        e at-mark-error
    end
end

# A word marked known-as: the library has the word, and it takes and leaves as many cells.
[* | entry:Entry] -> [*]
word known-as-check
    let e:Entry in
        e lw-rec Def.known_as@ let as_:ptr in
            as_ 0 == if ret end
            as_ str-text find-name let k:Entry in
                k and-if k lw-rec Def.file@ file-stdlib? end let there in
                    there and-if
                        k mz-read fx-ok @ fx-in @ fx-out @ let ok in_ out_ in
                            e mz-read ok 0 == fx-ok @ 0 == or or-if in_ fx-in @ == out_ fx-out @ == and end
                        end
                    end if ret end
                    lint-s ct-tb-n @ !
                    "'" tb-append e.name@ e.name_len@ tb-append "' is marked known-as '" tb-append as_ str-text tb-append
                    there if "', which takes or leaves other cells" else "', which is no word of the library (one it imports)" end tb-append
                    e at-mark-error
                end
            end
        end
    end
end
