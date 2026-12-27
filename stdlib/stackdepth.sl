# stackdepth - how deep code takes its stacks, read from the assembly the
# compiler writes for it
#
# max_stack.sl's promise and `l2 stack-depth` use it; a program does not need
# it.  The text is that of ct-program-code or of l2s --emit-asm: the code as
# the optimizer left it, so what is found is true of this build: its copies of
# words, its frames, its saved registers.
#
#   text sd_new                        # sd_free frees it all
#   s "w_main" sd_need                 # a SdNeed: see sd_need
#
# How: a word's code is followed along every way through it, with what is known
# of each register: a number, the address of a label, or the value a register
# had at the word's start plus so many bytes.  r12, r13 and rsp, the data, the
# return and the native stack, are such values, and the lowest one of each, or
# the lowest cell read or written through one, is how deep the word goes.  Cells
# written to the stacks are remembered too: that is how a frame pointer is put
# back, and how an address (`&f da_each`) is followed to the call.  A call adds
# the depth of the word called.  A word given an address it calls is followed
# once for each address.
#
# What it takes for granted: code writes through a pointer it computed only
# where it has room (no word overwrites its caller's saved registers).
#
# (Compile-time code's string is one value, and the words here work on addresses
# and lengths: a literal goes through __sd_text.)

import core.sl
import ct_store.sl
import gvars.sl
import mem.sl

# ---- What is known -------------------------------------------------------------

# What a register or a cell holds: 3 cells, its form and two numbers.
const SD_TOP 0          # not known
const SD_INT 1          # the number lo
const SD_REG 2          # what register base had at the start + lo..hi
const SD_LAB 3          # the address of the label lo, + hi
const SD_CELL 4         # what the cell at register base's value + lo held at the start
const SD_KEPT 5         # what is kept at the label lo

struct SdVal
    field form int      # SD_ + the base register << 8
    field lo int
    field hi int
end

# A cell of a stack written since the word's start.
struct SdSlot
    field base int
    field off int
    field form int
    field lo int
    field hi int
end

const SD_SLOTS 48

struct SdState
    field regs SdVal 16
    field dirty int 16  # cells of register i's stack below this are not as they were
    field n int
    field slots SdSlot 48
    field put int       # 1: rsp was put away, as run.saved has it; 2: and a stack
                        # is another's now
    field nlists int    # the list literals begun, and what r12 was at each
    field lists SdVal 8
end

# rax rcx rdx rbx rsp rbp rsi rdi r8 to r15
const SD_RSP 4
const SD_RBP 5
const SD_R12 12
const SD_R13 13

const SD_FAR 0x40000000

# ---- The code -------------------------------------------------------------------

struct SdLabel
    field name ptr
    field len int
    field hash int
    field next ptr      # the next with its hash
    field at ptr        # its text, after the colon
    field to ptr        # where the next label is
    field after ptr     # that label
    field first ptr     # its first instruction (0: not read yet)
    field funs ptr      # its SdFun records
    field given ptr     # its SdGiven
    field outside int   # 1: the text only names it (data, a C function)
end

# An operand.
const SD_NONE 0
const SD_R 1            # a register: reg, size
const SD_I 2            # a number: num
const SD_M 3            # memory: reg (-1 none), num, name (a label's: rel), index
const SD_N 4            # a name

struct SdArg
    field form int
    field reg int
    field num int
    field name ptr
    field len int
    field index int     # 1: with more than that; 2: of the thread's segment
    field size int
    field ireg int      # the index register + 1 (0: none), its scale
    field scale int
    field label ptr     # the label of the name, once looked up (-1: none)
end

struct SdIns
    field op int
    field a SdArg
    field b SdArg
    field args int
    field text ptr      # its line
    field next ptr      # the one after it in the text
    field in ptr        # the label it is under
    field local ptr     # a local label's name (op SD_O_LABEL)
    field local_len int
    field reach ptr     # how it is reached, a label (SdReach)
end

# How a run reaches a label.
struct SdReach
    field run ptr       # the run
    field under ptr     # what an outer run knows of it
    field ins ptr
    field next ptr      # the run's
    field joins int
    field queued int
    field later ptr     # the next to go on from
    field state SdState
end

# One way through a word's code.
struct SdRun
    field fun ptr
    field w ptr         # what holds where it is (SdState)
    field ins ptr       # the instruction
    field reached ptr   # SdReach records
    field queue ptr     # those to go on from
    field cmp ptr       # the last cmp of two numbers, and how they are: -1, 0, 1
    field order int
    field below int     # 1: the first is below the second, unsigned
    field saved ptr     # what held when rsp was put away (SdState), for a word that
                        # goes on on other stacks
end

# A word, or a word given some addresses.
struct SdFun
    field label ptr
    field next ptr
    field nbound int    # what it is given
    field bound ptr     # SdBound records
    field open int      # it is being followed: its place among those, from 1
    field depth int 3   # how many bytes each stack goes below where it was
    field at int 3      # where the deepest way leaves the word's own code
    field via ptr 3     # the word called there (0: it is its own code)
    field where ptr 3   # the line
    field throws int 3  # how deep a throw is (-1: none)
    field again int 3   # how deep it calls head again (-1: not)
    field head ptr      # the word still open it calls
    field returns int
    field exit SdState  # what holds at its return
    field holes ptr     # what cannot be followed (SdHole)
    field needs ptr     # what it would have to be given (SdNeeds)
    field calls ptr     # the words it calls (SdLink)
    field defers ptr    # the defers' code in it (SdLink)
    field sites ptr     # its calls that can throw (SdLink)
    field more int 3    # how deep the throws of the defers under it add up to
    field summed int    # 1: more is known; 2: being asked for
    field mark int
    field round int
    field multi int     # it calls two words that are still open
    field guess int     # what it leaves is not known for sure
    field done int
end

struct SdBound
    field form int      # of the input: SD_REG or SD_CELL + base << 8
    field at int        # a cell's offset
    field vform int
    field vlo int
    field vhi int
end

struct SdLink
    field next ptr
    field to ptr
end

const SD_H_CALL 1       # a call of an address
const SD_H_C 2          # of a C function: name
const SD_H_MOVE 3       # a stack pointer set to what is not known
const SD_H_LOOP 4       # a loop that moves a stack
const SD_H_AGAIN 5      # a word that calls itself: name
const SD_H_RET 6        # a word that does not leave the native stack as it was
const SD_H_UNKNOWN 7    # an instruction or a jump it cannot follow
const SD_H_LEAVES 8     # a word whose depths are given, but not how many cells it leaves

struct SdHole
    field next ptr
    field kind int
    field fun ptr       # the word it is in
    field ins ptr
    field name ptr
    field len int
end

struct SdNeeds
    field next ptr
    field form int
    field at int
end

# What is given for a word's depth (sd_give).
struct SdGiven
    field depth int 3
    field nested int    # how many of it are open at once at most (0: not said)
    field has int       # depth is given
    field net int       # what it leaves on the data stack - what it takes, in bytes
end

struct Sd
    field room ptr      # where the next record goes, and the end of its mapping
    field end ptr
    field maps ptr      # the mappings: [the next, size] at each one's start
    field text ptr
    field len int
    field slots ptr     # labels by hash
    field mask int
    field ops ptr       # mnemonics
    field open int
    field round int
    field first ptr     # the first label
    field str ptr 2
    field mark int
    field handlers int
    field out ptr       # what is said, SD_OUT bytes
    field outn int
    field spawned ptr   # the words whose address went to a word that starts a
                        # thread or a task (SdLink)
end

const SD_OUT 65536
const SD_MAP 1048576

global __sd_now

#__sd_index [*, a:ptr, n, b | m] -> [* | i]
# Where b is in a (-1: nowhere).
word __sd_index
    let a n b m in
        0 let i in
            while i m + n <= do
                a i + n i - m - 1 + b u8@ index_of_byte dup 0 < if ret end
                i + i!
                a i + m b m streq if i ret end
                i 1 + i!
            end
        end
        -1
    end
end

#__sd [*] -> [* | s:Sd]
inline word __sd __sd_now @ as Sd end

#__sd_put_text [*, a, n | to] -> [*]
:asm __sd_put_text [*, a:ptr:rdi, n:rsi | to:ptr:rdx] -> [*] {
    mov [rdx], rdi
    mov [rdx + 8], rsi
}
;

#__sd_text [*, a, n | to] -> [*, addr:ptr | len:int]
# A string as two cells, in compile-time code too; to is 16 bytes.
word __sd_text dup >r __sd_put_text r@ @ as ptr r> 8 + @ end

#__sd_new_rec [* | size] -> [* | p:ptr]
# Zeroed memory of the analysis, until sd_free.
word __sd_new_rec
    7 + -8 band let size in
        __sd Sd.room@ size + __sd Sd.end@ > if
            size 16 + SD_MAP max dup map_alloc let bytes m in
                m __sd Sd.maps@ ! m 8 + bytes !
                __sd m Sd.maps! __sd m 16 + Sd.room! __sd m bytes + Sd.end!
            end
        end
        __sd Sd.room@ __sd Sd.room.addr size +!
    end
end

# ---- Reading the text ----------------------------------------------------------

#__sd_skip [*, p:ptr | e:ptr] -> [* | q:ptr]
# Past the blanks.
:asm __sd_skip [*, p:ptr:rdi | e:ptr:rsi] -> [* | q:ptr:rax] {
    mov rax, rdi
.top:
    cmp rax, rsi
    jae .done
    cmp byte [rax], 32
    je .on
    cmp byte [rax], 9
    jne .done
.on:
    inc rax
    jmp .top
.done:
}
;

#__sd_word_end [*, p:ptr | e:ptr] -> [* | q:ptr]
# The end of the name, number or register at p (p: there is none).
:asm __sd_word_end [*, p:ptr:rdi | e:ptr:rsi] -> [* | q:ptr:rax] {
    mov rax, rdi
.top:
    cmp rax, rsi
    jae .done
    movzx ecx, byte [rax]
    cmp ecx, 128
    jae .on
    cmp ecx, 97
    jae .low
    cmp ecx, 63             ; ? @ A-Z
    jb .digit
    cmp ecx, 90
    jbe .on
    cmp ecx, 95
    je .on
    jmp .done
.low:
    cmp ecx, 122
    jbe .on
    cmp ecx, 126
    je .on
    jmp .done
.digit:
    cmp ecx, 48
    jb .mark
    cmp ecx, 57
    jbe .on
    jmp .done
.mark:
    cmp ecx, 46             ; . $ #
    je .on
    cmp ecx, 36
    je .on
    cmp ecx, 35
    jne .done
.on:
    inc rax
    jmp .top
.done:
}
;

#__sd_hash [*, a:ptr | n:int] -> [* | hash:int]
:asm __sd_hash [*, a:ptr:rdi | n:int:rcx] -> [* | hash:int:rax] {
    mov eax, 5381
    test rcx, rcx
    jle .done
.top:
    movzx edx, byte [rdi]
    imul eax, eax, 33
    xor eax, edx
    inc rdi
    dec rcx
    jnz .top
.done:
}
;

#__sd_pack [*, a:ptr | n:int] -> [* | v:int]
# A name of up to 8 letters as a number, in lower case (0: longer).
:asm __sd_pack [*, a:ptr:rdi | n:int:rcx] -> [* | v:int:rax] {
    xor eax, eax
    cmp rcx, 8
    ja .done
.top:
    dec rcx
    js .done
    movzx edx, byte [rdi + rcx]
    lea r8d, [rdx - 65]
    cmp r8d, 25
    ja .low
    or edx, 32
.low:
    shl rax, 8
    or rax, rdx
    jmp .top
.done:
}
;

#__sd_code_end [*, p:ptr | e:ptr] -> [* | q:ptr]
# Where the line's code ends: at its end, or before a comment.
:asm __sd_code_end [*, p:ptr:rdi | e:ptr:rsi] -> [* | q:ptr:rax] {
    mov rax, rdi
    xor edx, edx            ; the quote it is in
.top:
    cmp rax, rsi
    jae .done
    movzx ecx, byte [rax]
    cmp ecx, 10
    je .done
    test edx, edx
    jnz .in
    cmp ecx, 59
    je .done
    cmp ecx, 34
    je .quote
    cmp ecx, 39
    je .quote
    cmp ecx, 96
    jne .on
.quote:
    mov edx, ecx
    jmp .on
.in:
    cmp ecx, edx
    jne .on
    xor edx, edx
.on:
    inc rax
    jmp .top
.done:
}
;

#__sd_arg_end [*, p:ptr | e:ptr] -> [* | q:ptr]
# The operand's end: a comma outside brackets and quotes.
:asm __sd_arg_end [*, p:ptr:rdi | e:ptr:rsi] -> [* | q:ptr:rax] {
    mov rax, rdi
    xor edx, edx
.top:
    cmp rax, rsi
    jae .done
    movzx ecx, byte [rax]
    test edx, edx
    jnz .in
    cmp ecx, 44
    je .done
    cmp ecx, 91
    jne .quoted
    mov edx, 93
    jmp .on
.quoted:
    cmp ecx, 34
    je .open
    cmp ecx, 39
    je .open
    cmp ecx, 96
    jne .on
.open:
    mov edx, ecx
    jmp .on
.in:
    cmp ecx, edx
    jne .on
    xor edx, edx
.on:
    inc rax
    jmp .top
.done:
}
;

# What an instruction does, as far as registers and stacks go.
const SD_O_OTHER 0      # writes its first operand
const SD_O_MOV 1
const SD_O_LEA 2
const SD_O_ADD 3
const SD_O_SUB 4
const SD_O_PUSH 5
const SD_O_POP 6
const SD_O_CALL 7
const SD_O_JMP 8
const SD_O_JCC 9
const SD_O_RET 10
const SD_O_READS 11     # writes nothing (cmp, test)
const SD_O_MUL 13       # rax and rdx
const SD_O_RDX 14
const SD_O_CPUID 15     # rax rbx rcx rdx
const SD_O_TSC 16       # rax rcx rdx
const SD_O_STRING 17    # movsb and the like: rax rcx rsi rdi
const SD_O_SYSCALL 18
const SD_O_XCHG 19      # both operands
const SD_O_CMPXCHG 20
const SD_O_STOP 21      # the program ends
const SD_O_AND 22
const SD_O_INC 23
const SD_O_DEC 24
const SD_O_XOR 25
const SD_O_LEAVE 26
const SD_O_PUSHF 27
const SD_O_POPF 28
const SD_O_DATA 29
const SD_O_CMOV 31
const SD_O_PREFIX 32    # rep, lock
const SD_O_SKIP 33      # a line for the assembler
const SD_O_STRANGE 34   # not followed
const SD_O_LABEL 40

#__sd_op_names [*] -> [*, a | n]
word __sd_op_names
    "imul=13 mulx=34 mov=1 movabs=1 lea=2 add=3 sub=4 push=5 pop=6 call=7 jmp=8 loop=9 loope=9 loopne=9 loopz=9 loopnz=9 ret=10 retn=10 retq=10 cmp=11 test=11 nop=11 bt=11 comisd=11 comiss=11 ucomisd=11 ucomiss=11 ptest=11 fnstcw=50 fstcw=50 fnstsw=50 fstsw=50 stmxcsr=51 fnstenv=52 fstenv=52 fnsave=53 fsave=53 fxsave=54 fxsave64=54 movsd=55 movlpd=55 movhpd=55 movlps=55 movhps=55 movq=55 movss=51 mfence=11 lfence=11 sfence=11 pause=11 cld=11 std=11 clc=11 stc=11 cmc=11 emms=11 endbr64=11 ldmxcsr=11 fldcw=11 fxrstor=11 xrstor=11 clflush=11 mul=13 div=13 idiv=13 xgetbv=13 cdq=14 cqo=14 cwd=14 cbw=16 cwde=16 cdqe=16 lahf=16 cpuid=15 rdtsc=16 rdtscp=16 movsb=17 movsw=17 movsq=17 stosb=17 stosw=17 stosd=17 stosq=17 lodsb=17 lodsw=17 lodsd=17 lodsq=17 scasb=17 scasw=17 scasd=17 scasq=17 cmpsb=17 cmpsw=17 cmpsq=17 syscall=18 int=18 sysenter=34 xchg=19 xadd=19 cmpxchg=20 cmpxchg8=20 ud2=21 hlt=21 int3=11 and=22 inc=23 dec=24 xor=25 leave=26 pushf=27 pushfq=27 popf=28 popfq=28 enter=34 iretq=34 iret=34 sysret=34 sysretq=34 db=29 dw=29 dd=29 dq=29 dt=29 do=29 dy=29 dz=29 resb=29 resw=29 resd=29 resq=29 times=29 incbin=29 cmove=31 cmovz=31 cmovne=31 cmovnz=31 cmovl=31 cmovle=31 cmovg=31 cmovge=31 cmovb=31 cmovbe=31 cmova=31 cmovae=31 cmovs=31 cmovns=31 cmovc=31 cmovnc=31 cmovo=31 cmovno=31 cmovp=31 cmovnp=31 cmovnge=31 cmovng=31 cmovnl=31 cmovnle=31 cmovnae=31 cmovna=31 cmovnb=31 cmovnbe=31 rep=32 repe=32 repz=32 repne=32 repnz=32 lock=32 align=33 alignb=33 section=33 segment=33 global=33 extern=33 default=33 bits=33 static=33 common=33 equ=33 "
end

#__sd_reg_names [*] -> [*, a | n]
# Registers: their number + 16 times their size in bytes.
word __sd_reg_names
    "rax=128 rcx=129 rdx=130 rbx=131 rsp=132 rbp=133 rsi=134 rdi=135 r8=136 r9=137 r10=138 r11=139 r12=140 r13=141 r14=142 r15=143 eax=64 ecx=65 edx=66 ebx=67 esp=68 ebp=69 esi=70 edi=71 r8d=72 r9d=73 r10d=74 r11d=75 r12d=76 r13d=77 r14d=78 r15d=79 ax=32 cx=33 dx=34 bx=35 sp=36 bp=37 si=38 di=39 r8w=40 r9w=41 r10w=42 r11w=43 r12w=44 r13w=45 r14w=46 r15w=47 al=16 cl=17 dl=18 bl=19 spl=20 bpl=21 sil=22 dil=23 r8b=24 r9b=25 r10b=26 r11b=27 r12b=28 r13b=29 r14b=30 r15b=31 ah=16 ch=17 dh=18 bh=19 rel=512 qword=513 dword=514 word=515 byte=516 oword=517 yword=517 zword=517 tword=517 gs=518 fs=518 short=519 near=519 far=519 ptr=519 abs=519 strict=519 nosplit=519 "
end

# The table of names: 1024 pairs (a packed name, its number + 1), those of
# registers and of an operand's words with the name's top bit set.
const SD_NAMES 1024

#__sd_name_slot [* | key] -> [* | at:ptr]
# Its pair, or the free one for it.
word __sd_name_slot
    dup dup 13 shr bxor dup 27 shr bxor SD_NAMES 1 - band
    let key i in
        begin
            __sd Sd.ops@ i 16 * + dup @ dup 0 == swap key == or if ret end drop
            i 1 + SD_NAMES 1 - band i!
        again
    end
end

const SD_REG_KEY 0x4000000000000000

#__sd_names_add [*, a:ptr, n | key-bit] -> [*]
# "name=number " each.
word __sd_names_add
    let a n bit in
        a n + let e in
            while a e < do
                a e __sd_word_end let q in
                    a q a - __sd_pack dup if bit bxor end       # (0: too long)
                    q 1 + a! 0
                    while a u8@ 32 != do 10 * a u8@ + 48 - a 1 + a! end
                    a 1 + a!
                    let key v in key if key __sd_name_slot key over swap ! 8 + v 1 + ! end end
                end
            end
        end
    end
end

#__sd_name [*, a, n | key-bit] -> [* | v]
# Its number; -1.
word __sd_name
    >r __sd_pack dup 0 == if r> 2drop -1 ret end
    r> bxor __sd_name_slot 8 + @ 1 -
end

#__sd_find [*, a | n] -> [* | l:SdLabel]
# The label of the name (0: the text has none; the last of several).
word __sd_find
    2dup __sd_hash
    let a n h in
        __sd Sd.slots@ h __sd Sd.mask@ band 8 * + @ as SdLabel
        let l:SdLabel in
            while l do
                l.hash@ h == if l.name@ l.len@ a n streq else 0 end if l ret end
                l.next@ l!
            end
            0
        end
    end
end

#__sd_named [*, a | n] -> [* | l:SdLabel]
# The label of the name, one that the text only names when it has none.
word __sd_named
    let a n in
        a n __sd_find dup if ret end drop
        SdLabel.size __sd_new_rec let l:SdLabel in
            a l.name! n l.len! 1 l.outside! a n __sd_hash l.hash!
            __sd Sd.slots@ l.hash@ __sd Sd.mask@ band 8 * + dup @ l.next! l !
            l
        end
    end
end

#__sd_add_label [*, a, n, at | last:SdLabel] -> [* | l:SdLabel]
word __sd_add_label
    SdLabel.size __sd_new_rec
    let a n at last:SdLabel l:SdLabel in
        a l.name! n l.len! at l.at! a n __sd_hash l.hash!
        last if a last.to! l last.after! else __sd l Sd.first! end
        __sd Sd.slots@ l.hash@ __sd Sd.mask@ band 8 * + dup @ l.next! l !
        l
    end
end

#__sd_scan [*] -> [*]
# The labels of the text (each from the start of a line, not a local one).
word __sd_scan
    __sd Sd.text@ dup __sd Sd.len@ + 0
    let p e last:SdLabel in
        while p e < do
            p u8@ dup 'A' >= swap '?' == or if
                p e __sd_word_end
                let q in
                    q p > if q e < if q u8@ ':' == else 0 end else 0 end if
                        p q p - q 1 + last __sd_add_label last!
                    end
                end
            end
            p e p - '\n' index_of_byte dup 0 < if drop e p! else p + 1 + p! end
        end
        last if e last.to! end
    end
end

#__sd_number [*, a | n] -> [*, v | ok:flag]
# A decimal, 0x or 'c' number.
word __sd_number
    0 let a n v in
        n 0 <= if 0 0 ret end
        a u8@ dup '\'' == swap '"' == or if
            n 3 == if a 1 + u8@ 1 else 0 0 end ret
        end
        a u8@ dup '0' < swap '9' > or if 0 0 ret end
        n 2 > if a u8@ '0' == a 1 + u8@ 32 bor 'x' == and else 0 end if
            2 let i in
                while i n < do
                    a i + u8@ dup '_' == if drop else
                        dup '9' <= if 48 - else 32 bor 87 - end
                        dup 0 < over 15 > or if drop 0 0 ret end
                        v 4 shl bor v!
                    end
                    i 1 + i!
                end
            end
            v 1 ret
        end
        n for i in
            a i + u8@ dup '0' < over '9' > or if drop 0 0 ret end
            48 - v 10 * + v!
        end
        v 1
    end
end

#__sd_term [*, r:SdArg, a, n, sign | scaled] -> [*]
# A term of an address or a number: a register (times scaled, 0: a plain one),
# a number or a name.
word __sd_term
    let r:SdArg a n sign scaled in
        a n SD_REG_KEY __sd_name
        let g in
            g 0 >= if
                g 512 == if ret end             # rel
                g 518 == if 2 r.index! ret end  # gs, fs
                g 512 > if ret end
                r.reg@ 0 < sign 0 > and scaled 0 == and if g 15 band r.reg! ret end
                r.ireg@ sign 0 < or if 1 r.index! else g 15 band 1 + r.ireg! scaled 1 max r.scale! end
                ret
            end
        end
        a n __sd_number if
            sign * r.num@ + r.num!
        else
            drop
            r.name@ 0 == if a r.name! n r.len! else 1 r.index! end
        end
    end
end

#__sd_terms [*, r:SdArg, p:ptr | e] -> [*]
# base + index*scale + number, a label among them.
word __sd_terms
    1 let r:SdArg p e sign in
        begin
            p e __sd_skip p!
            p e >= if ret end
            p u8@
            let c in
                c '+' == if p 1 + p! continue end
                c '-' == if sign neg sign! p 1 + p! continue end
                c ':' == if p 1 + p! continue end
                c '\'' == c '"' == or if p 3 + e min else p e __sd_word_end end
                let q in
                    q p == if 1 r.index! ret end        # (parentheses and the like)
                    q p - 3 == if p 3 __sd_pack 0x747277 == if ret end end      # wrt
                    q e __sd_skip
                    let t in
                        t e < if t u8@ '*' == else 0 end if
                            # a product: of numbers, or a scaled index
                            t 1 + e __sd_skip
                            let u in
                                u e __sd_word_end
                                let w in
                                    p q p - __sd_number u w u - __sd_number
                                    let x xok y yok in
                                        xok yok and if x y * sign * r.num@ + r.num!
                                        elif xok if r u w u - sign x __sd_term
                                        elif yok if r p q p - sign y __sd_term
                                        else 1 r.index! end
                                    end
                                    w u == if ret end
                                    w p!
                                end
                            end
                        else
                            r p q p - sign 0 __sd_term
                            q p!
                        end
                    end
                    1 sign!
                end
            end
        again
    end
end

#__sd_arg [*, r:SdArg, p:ptr | e:ptr] -> [*]
# The operand from p to e.
word __sd_arg
    let r:SdArg p e in
        -1 r.reg!
        while e p > if e 1 - u8@ 32 == e 1 - u8@ 9 == or else 0 end do e 1 - e! end
        # the words before it: a size, short, rel
        begin
            p e __sd_skip p!
            p e >= if ret end
            p u8@ '[' == if
                SD_M r.form!
                r p 1 + e 1 - __sd_terms ret
            end
            p e __sd_word_end
            let q in
                q p - 0 > if p q p - SD_REG_KEY __sd_name else -1 end
                let g in
                    g 512 >= if
                        g 517 <= if g 513 == if 8 elif g 514 == if 4 elif g 515 == if 2 elif g 516 == if 1 else 16 end r.size! end
                        # (gs:[..], as gs [..])
                        q p! p e < if p u8@ ':' == else 0 end if p 1 + p! end
                        continue
                    end
                    g 0 >= q e == and if
                        SD_R r.form! g 15 band r.reg! g 4 shr r.size! ret
                    end
                end
            end
            break
        again
        r p e __sd_terms
        r.reg@ 0 >= r.index@ or r.ireg@ or if SD_NONE r.form! -1 r.reg! ret end
        r.name@ if SD_N else SD_I end r.form!
    end
end

#__sd_new_ins [*, l:SdLabel, prev:SdIns, p | op] -> [* | i:SdIns]
word __sd_new_ins
    SdIns.size __sd_new_rec
    let l:SdLabel prev:SdIns p op i:SdIns in
        op i.op! p i.text! l i.in!
        prev if i prev.next! else i l.first! end
        i
    end
end

#__sd_read_ins [*, l:SdLabel, prev:SdIns, p:ptr, e | line] -> [* | i:SdIns]
# The instruction from p to e, of the line at line.
word __sd_read_ins
    SD_O_OTHER 0
    let l:SdLabel prev:SdIns p e line op q in
        begin
            p e __sd_word_end q!
            q p == if prev ret end      # (a macro's %, another sign)
            p q p - 0 __sd_name op!
            op SD_O_PREFIX == if
                q e __sd_skip p!
                p e >= if prev ret end
                continue
            end
            break
        again
        op 0 < if
            SD_O_OTHER op!
            p u8@ 32 bor 'j' == if SD_O_JCC op!
            elif q p - 8 > if
                p 7 __sd_pack let mm in
                    mm 0x67686378706d63 == if SD_O_CPUID op!        # cmpxchg16b
                    elif mm 0x63746566657270 == if SD_O_READS op!        # prefetch
                    end
                end
            end
        end
        op SD_O_SKIP == if prev ret end
        l prev line op __sd_new_ins
        let i:SdIns in
            op SD_O_DATA == if i ret end
            op let mm in
                mm 50 == if 2 elif mm 51 == if 4 elif mm 52 == if 28 elif mm 53 == if 108 elif mm 54 == if 512 elif mm 55 == if 8
                else 0
                end
            end
            let wide in
                wide if SD_O_OTHER dup op! i.op! end
            q e __sd_skip p!
            0
            let k in
                while p e < k 3 < and do
                    p e __sd_arg_end q!
                    k 0 == if i.a.addr p q __sd_arg elif k 1 == if i.b.addr p q __sd_arg end
                    k 1 + k!
                    q 1 + p!
                end
                k i.args!
                wide if i.a.addr let g:SdArg in g.form@ SD_M == g.size@ 0 == and if wide g.size! end end end
                # (movsd and cmpsd are two instructions each)
                k 0 == op SD_O_OTHER == and if
                    i.text@ e __sd_skip p!
                    line e line - 'd' index_of_byte 0 >= if SD_O_STRING i.op! end
                end
            end
            end
            i
        end
    end
end

#__sd_read [* | l:SdLabel] -> [* | first:SdIns]
# The label's instructions, read the first time they are asked for: the label
# itself is the first.
word __sd_read
    let l:SdLabel in
        l.first@ if l.first@ ret end
        l 0 l.name@ SD_O_LABEL __sd_new_ins l.at@ l.to@
        let prev p e in
            while p e < do
                p e __sd_code_end
                let z in
                    p z __sd_skip
                    let s in
                        # labels before it on the line
                        begin
                            s z >= if break end
                            s z __sd_word_end
                            let q in
                                q z < if q u8@ ':' == q s > and else 0 end not if break end
                                # (..@ labels leave the local ones alone)
                                s u8@ '.' == if s 1 + u8@ '.' == else 0 end not if
                                    l prev s SD_O_LABEL __sd_new_ins
                                    dup SdIns.local.addr s ! dup SdIns.local_len.addr q s - !
                                    prev!
                                end
                                q 1 + z __sd_skip s!
                            end
                        again
                        s z < if s u8@ '%' != else 0 end if l prev s z s __sd_read_ins prev! end
                    end
                    z e z - '\n' index_of_byte dup 0 < if drop e p! else z + 1 + p! end
                end
            end
        end
        l.first@
    end
end

#__sd_after [* | i:SdIns] -> [* | next:SdIns]
# The instruction after it in the text (0: the text ends).
word __sd_after
    let i:SdIns in
        i.next@ dup if ret end drop
        i.in@ SdLabel.after@ dup if __sd_read end
    end
end

#__sd_local [*, i:SdIns, a | n] -> [* | to:SdIns]
# The local label of the name under i's label (0: none).
word __sd_local
    rot SdIns.in@ __sd_read
    let a n i:SdIns in
        while i do
            i.op@ SD_O_LABEL == i.local@ 0 != and if
                i.local@ i.local_len@ a n streq if i ret end
            end
            i.next@ i!
        end
        0
    end
end

# ---- What holds ----------------------------------------------------------------

#__sd_stack [* | base] -> [* | s]
# The stack a register is of: 0 the data stack, 1 the return stack, 2 the
# native stack, -1 none.
word __sd_stack
    let r in r 12 == if 0 elif r 13 == if 1 elif r 4 == if 2 else -1 end end
end

#__sd_base [* | s] -> [* | base]
word __sd_base let s in s 0 == if 12 elif s 1 == if 13 else 4 end end end

#__sd_val@ [* | v:SdVal] -> [*, form, lo:any | hi]
word __sd_val@ let v:SdVal in v.form@ v.lo@ v.hi@ end end

#__sd_val! [*, form, lo:any, hi | v:SdVal] -> [*]
word __sd_val! let form lo hi v:SdVal in form v.form! lo v.lo! hi v.hi! end end

#__sd_reg@ [*, w:SdState | r] -> [*, form, lo:any | hi]
word __sd_reg@ SdVal.size * swap SdState.regs.addr + __sd_val@ end

#__sd_hole [*, run:SdRun, kind, name | len] -> [*]
# Notes what cannot be followed (once for a place; what follows from an
# earlier one is not noted).
word __sd_hole
    let run:SdRun kind name len in
        run.fun@ let f:SdFun in
            kind SD_H_MOVE == kind SD_H_LOOP == or kind SD_H_RET == or f.holes@ 0 != and if ret end
            f.holes@
            while dup do
                dup SdHole.ins@ run.ins@ == over SdHole.kind@ kind == and if drop ret end
                SdHole.next@
            end
            drop
            SdHole.size __sd_new_rec
            let h:SdHole in
                kind h.kind! f h.fun! run.ins@ h.ins! name h.name! len h.len!
                f.holes@ h.next! h f.holes!
            end
        end
    end
end

#__sd_need [*, f:SdFun, form | at] -> [*]
# It would have to be given that input.
word __sd_need
    let f:SdFun form at in
        f.needs@
        while dup do
            dup SdNeeds.form@ form == over SdNeeds.at@ at == and if drop ret end
            SdNeeds.next@
        end
        drop
        SdNeeds.size __sd_new_rec
        let n:SdNeeds in form n.form! at n.at! f.needs@ n.next! n f.needs! end
    end
end

#__sd_wants [*, run:SdRun, form, lo:any | hi] -> [*]
# A value that has to be known: when it is an input as it was, the word needs
# to be given it.
word __sd_wants
    let run:SdRun form lo hi in
        form 255 band let mm in
            mm 2 == if form 8 shr __sd_stack 0 < lo 0 == and hi 0 == and if run.fun@ form 0 __sd_need end
            elif mm 4 == if run.fun@ form lo __sd_need
            end
        end
    end
end

#__sd_deep [*, run:SdRun, s, bytes:int | via] -> [*]
# The stack s goes bytes below where the word began, at or in the word via.
word __sd_deep
    let run:SdRun s bytes via in
        run.fun@ let f:SdFun in
            bytes f SdFun.depth.addr s 8 * + @ > if
                bytes f SdFun.depth.addr s 8 * + swap !
                via f SdFun.via.addr s 8 * + swap !
                run.ins@ f SdFun.where.addr s 8 * + swap !
            end
        end
    end
end

#__sd_touch [*, run:SdRun, form, lo:any | num:int] -> [*]
# A cell is read or written at the value + num.
word __sd_touch
    let run:SdRun form lo num in
        form 255 band SD_REG == if
            form 8 shr __sd_stack let s in
                s 0 >= if run s lo num + neg 0 __sd_deep end
            end
        end
    end
end

#__sd_reg! [*, run:SdRun, form:int, lo:any, hi | r] -> [*]
word __sd_reg!
    let run:SdRun form lo hi r in
        r __sd_stack 0 >= if
            form SD_REG r 8 shl bor == lo SD_FAR neg > and if
                run r __sd_stack lo neg 0 __sd_deep
            else
                run.w@ SdState.put@ 0 != form SD_REG r 8 shl bor != and if
                    run.w@ 2 SdState.put!
                elif run.w@ r __sd_reg@ 2drop SD_TOP != if
                    run lo SD_FAR neg <= form SD_REG r 8 shl bor == and if SD_H_LOOP else SD_H_MOVE end 0 0 __sd_hole
                end
                SD_TOP form! 0 lo! 0 hi!
            end
        end
        form lo hi run.w@ SdState.regs.addr r SdVal.size * + __sd_val!
    end
end

#__sd_top! [*, run:SdRun | r] -> [*]
word __sd_top! let run r in run SD_TOP 0 0 r __sd_reg! end end

#__sd_slot [*, w:SdState, base | off] -> [* | slot:SdSlot]
# The cell written there (0: none).
word __sd_slot
    let w:SdState base off in
        w SdState.slots.addr as SdSlot let p:SdSlot in
            w.n@ for
                p.off@ off == if p.base@ base == if p ret end end
                p SdSlot.size + p!
            end
        end
        0
    end
end

#__sd_spoil [*, w:SdState, base | to:int] -> [*]
# What the register's stack held below to is not there any more.
word __sd_spoil
    let w base to in
        w SdState.dirty.addr base 8 * + dup @ to max !
    end
end

#__sd_drop_slot [*, w:SdState | slot:SdSlot] -> [*]
word __sd_drop_slot
    let w:SdState p in
        w.n@ 1 - w.n!
        p w SdState.slots.addr w.n@ SdSlot.size * + SdSlot.size memcpy 2drop
    end
end

#__sd_tidy [* | w:SdState] -> [*]
# The cells far below the stacks' pointers forgotten.
word __sd_tidy
    0 let w:SdState i in
        while i w.n@ < do
            w SdState.slots.addr i SdSlot.size * + let p:SdSlot in
                w p.base@ __sd_reg@ drop let form lo in
                    p.base@ __sd_stack 0 >= form SD_REG p.base@ 8 shl bor == and p.off@ lo 128 - < and if
                        w p.base@ p.off@ 8 + __sd_spoil
                        w p __sd_drop_slot
                    else i 1 + i! end
                end
            end
        end
    end
end

#__sd_cell@ [*, w:SdState, base | off] -> [*, form, lo:any | hi]
word __sd_cell@
    let w:SdState base off in
        w base off __sd_slot dup if let p:SdSlot in p.form@ p.lo@ p.hi@ end ret end drop
        off 0 >= off w SdState.dirty.addr base 8 * + @ >= and if SD_CELL base 8 shl bor off off else SD_TOP 0 0 end
    end
end

#__sd_cell! [*, form, lo:any, hi, w:SdState, base | off] -> [*]
word __sd_cell!
    let form lo hi w:SdState base off in
        w base off __sd_slot
        dup 0 == if
            drop
            w.n@ SD_SLOTS == if w __sd_tidy end
            w.n@ SD_SLOTS == if
                # (the first one goes)
                w SdState.slots.addr let p:SdSlot in w p.base@ p.off@ 8 + __sd_spoil w p __sd_drop_slot end
            end
            w SdState.slots.addr w.n@ SdSlot.size * + w.n@ 1 + w.n!
        end
        let p:SdSlot in
            base p.base! off p.off! form p.form! lo p.lo! hi p.hi!
        end
    end
end

#__sd_store [*, run:SdRun, form, lo:any, hi, aform, alo:any, ahi | size] -> [*]
# The value written at the address.
word __sd_store
    let run:SdRun form lo hi aform alo ahi size in
        run aform alo 0 __sd_touch
        aform 255 band SD_REG == if aform 8 shr __sd_stack 0 < else 1 end if
            # (rsp put away, for later)
            form SD_REG SD_RSP 8 shl bor == lo 0 <= and if
                run.saved@ if run.saved@ run.w@ 0 __sd_state_join drop
                else SdState.size __sd_new_rec dup run.saved! run.w@ SdState.size memcpy 2drop end
                run.w@ 1 SdState.put!
            end
        end
        aform 255 band SD_REG != if ret end
        aform 8 shr run.w@ let base w:SdState in
            alo ahi != if
                # (somewhere there, in cells of the word's own)
                0 let i in
                    while i w.n@ < do
                        w SdState.slots.addr i SdSlot.size * + let p:SdSlot in
                            p.base@ base == p.off@ 0 < and p.off@ alo 8 - > and p.off@ ahi 16 + < and if w p __sd_drop_slot else i 1 + i! end
                        end
                    end
                end
                ret
            end
            size 8 == alo 7 band 0 == and if form lo hi w base alo __sd_cell! ret end
            SD_TOP 0 0 w base alo -8 band __sd_cell!
            size 0 == if 16 size! end
            size alo 7 band + 8 > if SD_TOP 0 0 w base alo -8 band 8 + __sd_cell! end
        end
    end
end

#__sd_label_of [* | g:SdArg] -> [* | l:SdLabel]
# The label an operand names (0: it names a local one, or none).
word __sd_label_of
    let g:SdArg in
        g.label@ if g.label@ ret end
        g.name@ 0 == if 0 ret end
        g.name@ u8@ '.' == if 0 ret end
        g.name@ g.len@ __sd_named
        dup g.label!
    end
end

#__sd_code_of [* | g:SdArg] -> [* | l:SdLabel]
# The label in the text an operand names (0: none).
word __sd_code_of __sd_label_of dup if dup SdLabel.outside@ if drop 0 end end end

#__sd_plus [*, form, lo:any, hi | n] -> [*, form, lo:any | hi]
word __sd_plus
    let form lo hi n in
        n 0 == if form lo hi ret end
        form 255 band let mm in
            mm 1 == if form lo n + 0
            elif mm 2 == if form lo n + hi n +
            elif mm 3 == if form lo hi n +
            else SD_TOP 0 0
            end
        end
    end
end

#__sd_addr [*, run:SdRun | g:SdArg] -> [*, form, lo:any | hi]
# The address of a memory operand.
word __sd_addr
    let run:SdRun g:SdArg in
        g.index@ if SD_TOP 0 0 ret end
        g.name@ if
            g.reg@ 0 >= g.ireg@ or if SD_TOP 0 0 ret end
            g __sd_label_of dup if SD_LAB swap g.num@ else drop SD_TOP 0 0 end ret
        end
        g.reg@ 0 < if SD_TOP 0 0 ret end
        run.w@ g.reg@ __sd_reg@ g.num@ __sd_plus
        g.ireg@ if
            run.w@ g.ireg@ 1 - __sd_reg@ let form lo hi in
                form SD_INT == if lo g.scale@ * __sd_plus
                else
                    # (a stack moved by it, see __sd_exec)
                    2drop drop SD_TOP 0 0
                end
            end
        end
    end
end

#__sd_load [*, run:SdRun, form, lo:any, hi | size] -> [*, form, lo:any | hi]
# What is at the address.
word __sd_load
    let run:SdRun form lo hi size in
        run form lo 0 __sd_touch
        form 255 band let mm in
            mm 2 == if
                lo hi == size 8 == and if run.w@ form 8 shr lo __sd_cell@ else SD_TOP 0 0 end
            elif mm 3 == if hi 0 == size 8 == and if SD_KEPT lo 0 else SD_TOP 0 0 end
            else SD_TOP 0 0
            end
        end
    end
end

#__sd_arg@ [*, run:SdRun, g:SdArg | size] -> [*, form, lo:any | hi]
# An operand's value, read as size bytes.
word __sd_arg@
    let run:SdRun g:SdArg size in
        g.form@ let mm in
            mm 1 == if
                run.w@ g.reg@ __sd_reg@
                g.size@ 8 != if 2 pick SD_INT == g.size@ 4 == and not if 2drop drop SD_TOP 0 0 end end
            elif mm 2 == if SD_INT g.num@ 0
            elif mm 3 == if
                g.index@ 2 band if SD_TOP 0 0 else
                    run run g __sd_addr g.size@ dup 0 == if drop size end __sd_load
                end
            else SD_TOP 0 0
            end
        end
    end
end

#__sd_arg! [*, run:SdRun, form, lo:any, hi, g:SdArg | size] -> [*]
# The operand written, size bytes of it when it does not say how many.
word __sd_arg!
    let run:SdRun form lo hi g:SdArg size in
        g.form@ let mm in
            mm 1 == if
                g.size@ 8 == if run form lo hi g.reg@ __sd_reg!
                elif g.size@ 4 == form SD_INT == and if run form lo 0xffffffff band 0 g.reg@ __sd_reg!
                else run g.reg@ __sd_top! end
            elif mm 3 == if
                g.index@ 2 band not if
                    run form lo hi run g __sd_addr g.size@ dup 0 == if drop size end __sd_store
                end
            end
        end
    end
end

# ---- Where ways meet -----------------------------------------------------------

#__sd_join [*, aform, alo:any, ahi:int, bform, blo:any, bhi:int | wide] -> [*, form, lo:any | hi]
# What holds when either does: how far from where a stack was between the two
# (wide: a bound that moved has none), any other value when it is the same.
word __sd_join
    let af al ah bf bl bh wide in
        af bf != if SD_TOP 0 0 ret end
        al bl == ah bh == and if af al ah ret end
        af 255 band SD_REG == if af 8 shr __sd_stack 0 < else 1 end if SD_TOP 0 0 ret end
        af
        al bl <= if al elif wide if SD_FAR neg else bl end
        ah bh >= if ah elif wide if SD_FAR else bh end
    end
end

#__sd_state_join [*, to:SdState, from:SdState | wide] -> [* | changed]
# to: what holds with either.
word __sd_state_join
    0 0 let to:SdState from:SdState wide changed i in
        16 for r in
            to r __sd_reg@ from r __sd_reg@ wide __sd_join
            let form lo hi in
                # (a pointer that a loop moves)
                r __sd_stack 0 < lo SD_FAR neg <= hi SD_FAR >= or and form 255 band SD_REG == and if SD_TOP form! 0 lo! 0 hi! end
                to SdState.regs.addr r SdVal.size * + let v:SdVal in
                    v.form@ form == v.lo@ lo == and v.hi@ hi == and not if 1 changed! form lo hi v __sd_val! end
                end
            end
        end
        # the cells of to as from has them
        while i to.n@ < do
            to SdState.slots.addr i SdSlot.size * + let p:SdSlot in
                p.form@ p.lo@ p.hi@ from p.base@ p.off@ __sd_cell@ wide __sd_join
                let form lo hi in
                    lo SD_FAR neg <= hi SD_FAR >= or form 255 band SD_REG == and if SD_TOP form! 0 lo! 0 hi! end
                    p.form@ form == p.lo@ lo == and p.hi@ hi == and not if 1 changed! form p.form! lo p.lo! hi p.hi! end
                end
                i 1 + i!
            end
        end
        # those only from has
        0 i!
        while i from.n@ < do
            from SdState.slots.addr i SdSlot.size * + let p:SdSlot in
                p.off@ 0 >= if
                    to p.base@ p.off@ __sd_slot 0 == if
                        p.off@ to SdState.dirty.addr p.base@ 8 * + @ >= if
                            1 changed!
                            SD_TOP 0 0 to p.base@ p.off@ __sd_cell!
                        end
                    end
                end
            end
            i 1 + i!
        end
        16 for r in
            to SdState.dirty.addr r 8 * + from SdState.dirty.addr r 8 * + @
            let d v in d @ v < if v d swap ! 1 changed! end end
        end
        from.put@ to.put@ > if from.put@ to.put! 1 changed! end
        # (as many lists begun; else none that is known)
        to.nlists@ from.nlists@ != if
            to.nlists@ if 1 changed! 0 to.nlists! end
        else
            to.nlists@ for i in
                to SdState.lists.addr i SdVal.size * + dup let v:SdVal in v.form@ v.lo@ v.hi@ end
                from SdState.lists.addr i SdVal.size * + let v:SdVal in v.form@ v.lo@ v.hi@ end
                0 __sd_join
                let v:SdVal form lo hi in
                    v.form@ form == v.lo@ lo == and v.hi@ hi == and not if 1 changed! form lo hi v __sd_val! end
                end
            end
        end
        changed
    end
end

#__sd_reach [*, run:SdRun | i:SdIns] -> [*]
# The way goes to the label i.
word __sd_reach
    let run:SdRun i:SdIns in
        run.w@ __sd_tidy
        i.reach@ as SdReach let r:SdReach in
            r if r.run@ run == else 0 end if
                r.joins@ 1 + r.joins!
                r SdReach.state.addr run.w@ r.joins@ 8 > __sd_state_join not if ret end
            else
                SdReach.size __sd_new_rec
                let q:SdReach in
                    run q.run! r q.under! i q.ins! run.reached@ q.next! q run.reached!
                    q SdReach.state.addr run.w@ SdState.size memcpy 2drop
                    q i.reach! q r!
                end
            end
            # (a stack that is not known where they meet)
            3 for s in
                s __sd_base let b in
                    r SdReach.state.addr b __sd_reg@ let form lo hi in
                        form SD_REG b 8 shl bor == lo SD_FAR neg > and not if
                            form SD_TOP != run.w@ b __sd_reg@ 2drop SD_TOP != or if
                                i run.ins!
                                run SD_H_LOOP 0 s __sd_hole
                            end
                            SD_TOP 0 0 r SdReach.state.addr SdState.regs.addr b SdVal.size * + __sd_val!
                        end
                    end
                end
            end
            r.queued@ not if
                1 r.queued!
                run.queue@ r.later! r run.queue!
            end
        end
    end
end

# ---- Calls ---------------------------------------------------------------------

# What a routine of the compiler's checks (__l2_...) takes of the native stack
# at most: they are not in the text yet when a program's words are looked at.
const SD_CHECK_NATIVE 256

#__sd_word? [* | l:SdLabel] -> [* | flag]
# A word's label (w_NAME, or wr_NAME, its entry with inputs in registers), not
# one inside a word.
word __sd_word?
    let l:SdLabel in
        l.len@ 2 < if 0 ret end
        l.name@ u8@ dup '_' == swap 'w' == l.name@ 1 + u8@ dup '_' == swap 'r' == or and or
    end
end

#__sd_fun [*, l:SdLabel, bound | nbound] -> [* | f:SdFun]
# The word given that.
word __sd_fun
    let l:SdLabel bound n in
        l.funs@
        while dup do
            dup let f:SdFun in
                f.nbound@ n == if
                    f.bound@ bound n SdBound.size * memcmp 0 ==
                else 0 end
            end
            if ret end
            SdFun.next@
        end
        drop
        SdFun.size __sd_new_rec
        let f:SdFun in
            l f.label! n f.nbound! l.funs@ f.next! f l.funs!
            n if n SdBound.size * __sd_new_rec bound n SdBound.size * memcpy drop f.bound! end
            f
        end
    end
end

#__sd_link [*, list:ptr | to:ptr] -> [* | list']
# to in the list, once.
word __sd_link
    let list to in
        list while dup do dup SdLink.to@ to == if drop list ret end SdLink.next@ end drop
        SdLink.size __sd_new_rec let k:SdLink in list k.next! to k.to! k end
    end
end

#__sd_through [*, w:SdState, under, form, lo:any | hi] -> [*, form, lo:any | hi]
# A value of the word called, as its caller has it: under is how far below the
# caller's rsp the word's began.
word __sd_through
    let w:SdState under form lo hi in
        form 8 shr let b in
            form 255 band let mm in
                mm 2 == if
                    w b __sd_reg@
                    let f l h in
                        b SD_RSP == if l under - l! h under - h! end
                        lo hi == if f l h lo __sd_plus
                        elif f 255 band SD_REG == if f l lo + h hi +
                        else SD_TOP 0 0 end
                    end
                elif mm 4 == if
                    w b __sd_reg@
                    let f l h in
                        b SD_RSP == if l under - l! h under - h! end
                        f 255 band SD_REG == l h == and if w f 8 shr l lo + __sd_cell@ else SD_TOP 0 0 end
                    end
                else form lo hi
                end
            end
        end
    end
end

#__sd_clobber [* | run:SdRun] -> [*]
# The registers a system or a C call does not keep.
word __sd_clobber
    let run in
        run 0 __sd_top! run 1 __sd_top! run 2 __sd_top! run 6 __sd_top! run 7 __sd_top!
        run 8 __sd_top! run 9 __sd_top! run 10 __sd_top! run 11 __sd_top!
    end
end

#__sd_blind [*, run:SdRun, kind, name | len] -> [*]
# A call of what cannot be followed: taken to leave the stacks as they were.
word __sd_blind
    let run:SdRun kind name len in
        run kind name len __sd_hole
        run __sd_clobber
        run.fun@ 1 SdFun.guess!
    end
end

#__sd_leave [*, run:SdRun, g:SdFun | under] -> [*]
# What holds after a call of g.
word __sd_leave
    SdState.size __sd_new_rec
    let run:SdRun g:SdFun under old:SdState in
        old run.w@ SdState.size memcpy 2drop
        run.w@ let w:SdState in
            16 for r in
                r SD_RSP != if
                    old under g SdFun.exit.addr r __sd_reg@ __sd_through
                    let form lo hi in run form lo hi r __sd_reg! end
                end
            end
            # its stacks' cells: those it may have written are not as they were
            3 for s in
                s __sd_base let b in
                    g SdFun.exit.addr let x:SdState in
                        x SdState.dirty.addr b 8 * + @
                        x.n@ for i in
                            x SdState.slots.addr i SdSlot.size * + let p:SdSlot in
                                p.base@ b == if p.off@ 8 + max end
                            end
                        end
                        old b __sd_reg@ drop let top form lo in
                            b SD_RSP == if lo under - lo! end
                            form 255 band SD_REG == if
                                form 8 shr let b2 in
                                    0 let i in
                                        while i w.n@ < do
                                            w SdState.slots.addr i SdSlot.size * + let p:SdSlot in
                                                p.base@ b2 == p.off@ lo top + < and if w p __sd_drop_slot else i 1 + i! end
                                            end
                                        end
                                    end
                                    w b2 lo top + __sd_spoil
                                    x.n@ for i in
                                        x SdState.slots.addr i SdSlot.size * + let p:SdSlot in
                                            p.base@ b == p.form@ SD_TOP != and if
                                                old under p.form@ p.lo@ p.hi@ __sd_through
                                                w b2 lo p.off@ + __sd_cell!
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
    end
end

#__sd_adds [*, run:SdRun, g:SdFun | under] -> [*]
# The depth of g added to the word's, from where it is.
word __sd_adds
    let run:SdRun g:SdFun under in
        run.fun@ let f:SdFun in
            3 for s in
                run.w@ s __sd_base __sd_reg@ drop
                let form lo in
                    form 255 band SD_REG == if form 8 shr __sd_stack s == else 0 end if
                        s 2 == if lo under - lo! end
                        run s g SdFun.depth.addr s 8 * + @ lo - g __sd_deep
                        g SdFun.throws.addr s 8 * + @ dup 0 >= if
                            lo - f SdFun.throws.addr s 8 * + dup @ rot max !
                            f.sites@ run.ins@ __sd_link f.sites!
                        else drop end
                        g.head@ if
                            g.open@ if 0 else g SdFun.again.addr s 8 * + @ end
                            lo - f SdFun.again.addr s 8 * + dup @ rot max !
                        end
                    end
                end
            end
            g.head@ if
                f.head@ if f.head@ g.head@ != if
                    1 f.multi!
                    g.head@ SdFun.open@ f.head@ SdFun.open@ < if g.head@ f.head! end
                end else g.head@ f.head! end
            end
            g.guess@ if 1 f.guess! end
            g.multi@ if 1 f.multi! end
            f.calls@ g __sd_link f.calls!
            g.holes@ while dup do
                dup let h:SdHole in
                    f.holes@ while dup do dup SdHole.ins@ h.ins@ == if break end SdHole.next@ end
                    0 == if
                        SdHole.size __sd_new_rec let k:SdHole in
                            k h SdHole.size memcpy 2drop f.holes@ k.next! k f.holes!
                        end
                    end
                end
                SdHole.next@
            end drop
        end
    end
end

#__sd_specific [*, run:SdRun, g:SdFun | under] -> [* | g':SdFun]
# g as it is given what holds here for the inputs it has to know.
word __sd_specific
    SdBound.size 8 * __sd_new_rec 0 let run:SdRun g:SdFun under bound n in
        g.nbound@ if bound g.bound@ g.nbound@ SdBound.size * memcpy 2drop g.nbound@ n! end
        n let n0 in
            g.needs@ while dup do
                dup let k:SdNeeds in
                    n 8 < if
                        run.w@ under
                        k.form@ 255 band SD_REG == if k.form@ 0 0 else k.form@ k.at@ k.at@ end
                        __sd_through
                        let form lo hi in
                            form SD_LAB == form SD_INT == or if
                                bound n SdBound.size * + let b:SdBound in
                                    k.form@ b.form! k.at@ b.at! form b.vform! lo b.vlo! hi b.vhi!
                                end
                                n 1 + n!
                            else run form lo hi __sd_wants end
                        end
                    end
                end
                SdNeeds.next@
            end drop
            n n0 == if g else g.label@ bound n __sd_fun end
        end
    end
end

#__sd_open_times [* | f:SdFun] -> [* | n]
# How many of a word are open at once at most, as sd_give said (0: not said).
word __sd_open_times SdFun.label@ SdLabel.given@ dup if SdGiven.nested@ end end

#__sd_settle [* | f:SdFun] -> [*]
# After its code is followed: what it is given for its depth, and the calls of
# itself.
word __sd_settle
    let f:SdFun in
        f.label@ SdLabel.given@ let v:SdGiven in
            f.multi@ f.head@ f != and if
                f.holes@ SdHole.size __sd_new_rec let h:SdHole in
                    h.next! SD_H_AGAIN h.kind! f h.fun! f.label@ SdLabel.first@ h.ins! h f.holes!
                end
            end
            f.head@ f == if
                f __sd_open_times let n in
                    0 3 for s in
                        f SdFun.again.addr s 8 * + @ 0 > if
                            n 0 > if
                                f SdFun.depth.addr s 8 * + dup @ f SdFun.again.addr s 8 * + @ n 1 - * + !
                                f SdFun.throws.addr s 8 * + dup @ 0 >= if
                                    dup @ f SdFun.again.addr s 8 * + @ n 1 - * + !
                                else drop end
                            else drop 1 end
                        end
                    end
                    f.multi@ or if
                        f.holes@ SdHole.size __sd_new_rec let h:SdHole in
                            h.next! SD_H_AGAIN h.kind! f h.fun! f.label@ SdLabel.first@ h.ins! h f.holes!
                        end
                    end
                end
                0 f.head! 3 for s in -1 f SdFun.again.addr s 8 * + swap ! end
            end
            v if
                v.has@ if
                    3 for s in
                        v SdGiven.depth.addr s 8 * + @ f SdFun.depth.addr s 8 * + swap !
                        0 f SdFun.via.addr s 8 * + swap ! 0 f SdFun.where.addr s 8 * + swap !
                        -1 f SdFun.throws.addr s 8 * + swap !
                    end
                    0 f.holes! 0 f.needs! 0 f.defers! 0 f.calls!
                    # (what a call it cannot follow leaves: as its comment says)
                    3 for s in
                        s __sd_base let b in
                            f SdFun.exit.addr b __sd_reg@ 2drop SD_TOP == f.guess@ or
                            s if 0 else v.net@ end let net in
                                dup net SD_FAR == and s 0 == and if
                                    SdHole.size __sd_new_rec let h:SdHole in
                                        SD_H_LEAVES h.kind! f h.fun! f.label@ SdLabel.first@ h.ins! h f.holes! 0 net!
                                    end
                                end
                                net SD_FAR != and if
                                    SD_REG b 8 shl bor net net f SdFun.exit.addr SdState.regs.addr b SdVal.size * + __sd_val!
                                end
                            end
                        end
                    end
                    f SdFun.exit.addr SD_RBP __sd_reg@ 2drop SD_TOP == f.guess@ or if
                        SD_REG SD_RBP 8 shl bor 0 0 f SdFun.exit.addr SdState.regs.addr SD_RBP SdVal.size * + __sd_val!
                    end
                    f.guess@ if 1 f.returns! end
                    0 f.guess!
                end
            end
        end
    end
end

#__sd_start [* | f:SdFun] -> [* | w:SdState]
# What holds where a word begins: each register what it is, but what it is given.
word __sd_start
    SdState.size __sd_new_rec let f:SdFun w:SdState in
        16 for r in SD_REG r 8 shl bor 0 0 w SdState.regs.addr r SdVal.size * + __sd_val! end
        f.nbound@ for i in
            f.bound@ i SdBound.size * + let b:SdBound in
                b.vform@ b.vlo@ b.vhi@
                b.form@ 255 band SD_REG == if w SdState.regs.addr b.form@ 8 shr SdVal.size * + __sd_val!
                else w b.form@ 8 shr b.at@ __sd_cell! end
            end
        end
        w
    end
end

#__sd_switch [* | run:SdRun] -> [* | done]
# Where a way goes on elsewhere: on stacks that were put away (a task's, a
# generator's), when it took all three.  It comes back as it left.
word __sd_switch
    let run:SdRun in
        run.w@ SdState.put@ 2 != if 0 ret end
        run.w@ SD_R12 __sd_reg@ 2drop SD_TOP == run.w@ SD_R13 __sd_reg@ 2drop SD_TOP == and run.w@ SD_RSP __sd_reg@ 2drop SD_TOP == and
        not if run SD_H_MOVE 0 0 __sd_hole 1 ret end
        SdState.size __sd_new_rec run.saved@ SdState.size memcpy drop run.w!
        SD_REG SD_RSP 8 shl bor 0 0 run.w@ SdState.regs.addr SD_RSP SdVal.size * + __sd_val!
        16 for r in r SD_RBP != r __sd_stack 0 < and if run r __sd_top! end end
        run __sd_return
        1
    end
end

#__sd_checks? [* | l:SdLabel] -> [* | flag]
# The code --check-rstack gives an optimized word to return through (L2RC and
# a number).
word __sd_checks?
    let l:SdLabel in
        l.len@ 4 > if l.name@ 4 "L2RC" __sd Sd.str.addr __sd_text streq else 0 end
    end
end

#__sd_check_done [* | run:SdRun] -> [*]
# A ret to that code: it compares r13 with the one kept in the next cell,
# takes that cell off too, and returns.
word __sd_check_done
    let run:SdRun in
        run run.w@ SD_RSP __sd_reg@ 8 __sd_load drop let form lo in
            form SD_LAB == if lo __sd_checks? if
                run run.w@ SD_RSP __sd_reg@ 16 __sd_plus SD_RSP __sd_reg!
            end end
        end
    end
end

#__sd_return [* | run:SdRun] -> [*]
# A ret.
word __sd_return
    let run:SdRun in
        run __sd_check_done
        run __sd_switch if ret end
        run.fun@ run.w@ let f:SdFun w:SdState in
            w SD_RSP __sd_reg@ let form lo hi in
                w SD_RSP 0 __sd_cell@ let cf cl ch in
                    form SD_REG SD_RSP 8 shl bor == lo 0 == and hi 0 == and cf SD_CELL SD_RSP 8 shl bor == and cl 0 == and
                    not if run SD_H_RET 0 0 __sd_hole f 1 SdFun.guess! ret end
                end
            end
            w __sd_tidy
            f.returns@ if
                f SdFun.exit.addr w 0 __sd_state_join drop
            else
                f SdFun.exit.addr w SdState.size memcpy 2drop 1 f.returns!
            end
        end
    end
end

#__sd_ends? [*, a, n, z | m] -> [* | flag]
word __sd_ends? let a n z m in n m < if 0 else a n + m - m z m streq end end end

#__sd_throws? [* | l:SdLabel] -> [* | flag]
# except.sl's throw, whose calls of an address are the open defers' code.
word __sd_throws?
    let l:SdLabel in l.name@ l.len@ "w_throw" __sd Sd.str.addr __sd_text streq l.name@ l.len@ "wr_throw" __sd Sd.str.addr __sd_text streq or end
end

#__sd_oom_set? [* | l:SdLabel] -> [* | flag]
# The text may set mem.sl's out-of-memory handler: its cell is named otherwise
# than in a load (l, _oom_call, or 0, takes its address to read it).
word __sd_oom_set?
    __sd Sd.text@ dup __sd Sd.len@ + 0 let l:SdLabel p e to in
        l if l.after@ to! while to if to __sd_word? not else 0 end do to SdLabel.after@ to! end end
        begin
            p e p - "oom_handler_global" __sd Sd.str.addr __sd_text __sd_index dup 0 < if drop 0 ret end
            p + p!
            # a load: `    mov REG, [rel ...`
            p while dup 1 - u8@ dup '\n' != swap ',' != and do 1 - end 1 - u8@ ',' ==
            p 6 - 6 " [rel " __sd Sd.str.addr __sd_text streq and
            p while dup 1 - u8@ '\n' != do 1 - end p over - 'm' index_of_byte 0 >= and
            p 18 + e < if p 18 + u8@ ':' == else 0 end or
            l if p l SdLabel.at@ >= to if p to SdLabel.at@ < else 1 end and else 0 end or
            not if 1 ret end
            p 18 + p!
        again
    end
end

#__sd_oom? [*, l:SdLabel, form | lo:any] -> [* | flag]
# A call of the out-of-memory handler (what is kept at the label lo, or
# _oom_call's), in a program that sets none.
word __sd_oom?
    let l:SdLabel form lo in
        form SD_KEPT == if lo SdLabel.name@ lo SdLabel.len@ "oom_handler_global" __sd Sd.str.addr __sd_text streq else 0 end
        l.name@ l.len@ "_oom_call" __sd Sd.str.addr __sd_text __sd_ends? or not if 0 ret end
        __sd Sd.handlers@ 0 == if
            __sd
            "w__oom_call" __sd Sd.str.addr __sd_text __sd_find __sd_oom_set? 1 + Sd.handlers!
        end
        __sd Sd.handlers@ 1 ==
    end
end

#__sd_no_allocator? [* | l:SdLabel] -> [* | flag]
# blk.sl's call of an allocator's quotation, in a program that makes none.
word __sd_no_allocator?
    let l:SdLabel in
        l.name@ l.len@ "blk_2esl_3a__a_call_" __sd Sd.str.addr __sd_text __sd_index 0 < if 0 ret end
        "w_allocator_new" __sd Sd.str.addr __sd_text __sd_find dup if SdLabel.outside@ else drop 1 end
        "wr_allocator_new" __sd Sd.str.addr __sd_text __sd_find dup if SdLabel.outside@ else drop 1 end
        and
    end
end

#__sd_redirect [* | l:SdLabel] -> [* | to]
# Where mem.sl's call for an arena-scope that takes alloc's blocks goes: to
# arena.sl's word of that name (-1: the program has none; 0: it is not that
# call).
word __sd_redirect
    64 __sd_new_rec let l:SdLabel b in
        l.name@ l.len@ "mem_2esl_3a__redirect_" __sd Sd.str.addr __sd_text __sd_index let at in
            at 0 < if 0 ret end
            b "w_arena_2esl_3a__arena_scope_" __sd Sd.str.addr __sd_text memcpy 2drop
            b 29 + l.name@ at + 22 + l.len@ at - 22 - memcpy 2drop
            b l.len@ at - 7 + __sd_find dup if else drop -1 end
        end
    end
end

#__sd_call_address [*, run:SdRun, form, lo:any | under] -> [* | goes-on]
# A call of an address that is not known.
word __sd_call_address
    let run:SdRun form lo under in
        run.fun@ SdFun.label@ __sd_throws? if
            3 for s in
                run.w@ s __sd_base __sd_reg@ 2drop SD_TOP != if
                    run.w@ s __sd_base __sd_reg@ drop nip s 2 == if under - end neg
                    run.fun@ SdFun.throws.addr s 8 * + dup @ rot max !
                end
            end
            run __sd_clobber
            # (it takes the frame it is given)
            run run.w@ SD_R12 __sd_reg@ 8 __sd_plus SD_R12 __sd_reg!
            1 ret
        end
        # (those that never happen in this program)
        run.fun@ SdFun.label@ form lo __sd_oom? if 0 ret end
        run.fun@ SdFun.label@ __sd_redirect dup if
            dup -1 == if drop 0 else run swap under __sd_call_label end ret
        end drop
        run SD_H_CALL 0 0 __sd_blind
        run.w@ SD_RSP __sd_reg@ drop nip under - neg run 2 rot 0 __sd_deep
        1
    end
end

#__sd_spawns [*, run:SdRun | l:SdLabel] -> [*]
# A call of a word that starts a thread or a task: the words whose addresses
# it is given.
word __sd_spawns
    let run:SdRun l:SdLabel in
        l.name@ l.len@ "spawn" __sd Sd.str.addr __sd_text __sd_index 0 >=
        l.name@ l.len@ "task_start" __sd Sd.str.addr __sd_text __sd_index 0 >= or
        l.name@ l.len@ "_sched_task" __sd Sd.str.addr __sd_text __sd_index 0 >= or not if ret end
        run.w@ SD_R12 __sd_reg@ drop let form lo in
            12 for i in
                i 6 < if run SD_REG SD_R12 8 shl bor lo i 8 * + run.w@ SD_R12 lo i 8 * + __sd_cell@
                elif i 8 < if run 0 0 run.w@ i __sd_reg@
                else run 0 0 run.w@ i 8 - 3 < if i 6 - else i 2 - end __sd_reg@ end
                let f l h in
                    2drop drop
                    f SD_LAB == if l __sd_word? l SdLabel.outside@ not and else 0 end if
                        __sd Sd.spawned@ l __sd_link __sd swap Sd.spawned!
                    end
                end
            end
        end
    end
end

#__sd_call_label [*, run:SdRun, l:SdLabel | under] -> [* | goes-on]
# A call of the word; under: the bytes of the return address (0: a jump to it).
word __sd_call_label
    0 let run:SdRun l:SdLabel under g:SdFun in
        l.name@ l.len@ "_try_resume" __sd Sd.str.addr __sd_text __sd_ends? if 0 ret end
        l __sd_no_allocator? if 0 ret end
        run l __sd_spawns
        l 0 0 __sd_fun g!
        g __sd_follow
        3 for i in
            g.needs@ if
                run g under __sd_specific let g2 in g2 g == if break end g2 g! g __sd_follow end
            end
        end
        run g under __sd_adds
        g.returns@ if
            run g under __sd_leave
            # (try's returns twice, the second time with a 0)
            l.name@ l.len@ "_try_save" __sd Sd.str.addr __sd_text __sd_ends? if
                run SD_TOP 0 0 run.w@ SD_R12 __sd_reg@ 8 __sd_store
            end
            1
        else 0 end
    end
end

#__sd_call_c [*, run:SdRun, l:SdLabel | under] -> [*]
# A call of a C function: what it takes is what is given.
word __sd_call_c
    let run:SdRun l:SdLabel under in
        l if l.given@ dup if SdGiven.has@ end else 0 end not if
            run SD_H_C l if l.name@ l.len@ else 0 0 end __sd_blind ret
        end
        l 0 0 __sd_fun let g:SdFun in
            g SdFun.depth.addr l.given@ SdGiven.depth.addr 24 memcpy 2drop
            3 for s in -1 g SdFun.throws.addr s 8 * + swap ! end
            run g under __sd_adds
        end
        run __sd_clobber
    end
end

#__sd_starts [*, name | len] -> [*, name | len']
# Its first five letters.
word __sd_starts 5 min end

#__sd_call_name [*, run:SdRun, g:SdArg | under] -> [* | goes-on]
word __sd_call_name
    let run:SdRun g:SdArg under in
        g __sd_code_of dup if run swap under __sd_call_label ret end drop
        run.ins@ g.name@ g.len@ __sd_local if run SD_H_UNKNOWN 0 0 __sd_hole 1 ret end
        # (the compiler's own; those that say what a check found end the program)
        g.name@ g.len@ __sd_starts "__l2_" __sd Sd.str.addr __sd_text streq
        g.name@ g.len@ __sd_starts "L2OV_" __sd Sd.str.addr __sd_text streq
        g.name@ g.len@ "__rstack_fail" __sd Sd.str.addr __sd_text streq or let own over in
            own over or if
                run SD_REG SD_RSP 8 shl bor run.w@ SD_RSP __sd_reg@ drop nip under - SD_CHECK_NATIVE - 0 __sd_touch
                over g.name@ g.len@ "_fail" __sd Sd.str.addr __sd_text __sd_ends? or if 0 ret end
                run __sd_clobber 1 ret
            end
        end
        run g __sd_label_of under __sd_call_c
        1
    end
end

#__sd_table [*, run:SdRun | i:SdIns] -> [* | found]
# A jump by a table: the way goes on at each label the data at i names.
word __sd_table
    SdArg.size __sd_new_rec 0 let run:SdRun i:SdIns g:SdArg found in
        # (the table's label, or the padding before it)
        while i if i.op@ SD_O_LABEL == else 0 end do i __sd_after i! end
        while i if i.op@ SD_O_DATA == else 0 end do
            i.text@ dup __sd Sd.text@ __sd Sd.len@ + __sd_code_end
            let p e in
                p e __sd_skip e __sd_word_end p!       # dd
                while p e < do
                    p e __sd_skip p!
                    p e __sd_word_end
                    let q in
                        p q p - __sd_find dup if
                            run swap __sd_read __sd_reach 1 found!
                        else
                            drop
                            q p > if run.ins@ p q p - __sd_local dup if
                                run swap __sd_reach 1 found!
                            else drop end end
                        end
                        q e __sd_arg_end 1 + p!
                    end
                end
            end
            i __sd_after i!
        end
        found
    end
end

#__sd_goto [*, run:SdRun | g:SdArg] -> [*]
# A jump to the name: inside the word's code, or a last call.
word __sd_goto
    let run:SdRun g:SdArg in
        g.name@ if g.name@ u8@ '.' == else 0 end if
            run.ins@ g.name@ g.len@ __sd_local dup if run swap __sd_reach else drop run SD_H_UNKNOWN 0 0 __sd_hole end
            ret
        end
        g __sd_code_of let l:SdLabel in
            l if l run.fun@ SdFun.label@ == l __sd_word? not or else 0 end if run l __sd_read __sd_reach ret end
            l not if
                run.ins@ g.name@ g.len@ __sd_local dup if run swap __sd_reach ret end drop
            end
        end
        SdState.size __sd_new_rec run.w@ let w old in
            w old SdState.size memcpy 2drop
            w run.w! run g 0 __sd_call_name if run __sd_return end old run.w!
        end
    end
end

#__sd_jump [*, run:SdRun | i:SdIns] -> [*]
# A jump to an address: a table's, a word's, or back (the return address
# popped).
word __sd_jump
    let run:SdRun i:SdIns in
        run __sd_switch if ret end
        run i.a.addr 8 __sd_arg@
        let form lo hi in
            form SD_LAB == hi 0 == and if lo SdLabel.outside@ not else 0 end if
                lo __sd_word? if run lo 0 __sd_call_label if run __sd_return end
                else run lo __sd_read __sd_reach end
                ret
            end
            form SD_CELL SD_RSP 8 shl bor == lo 0 == and if
                run.w@ SD_RSP __sd_reg@ drop nip 8 == if
                    SD_REG SD_RSP 8 shl bor 0 0 run.w@ SdState.regs.addr SD_RSP SdVal.size * + __sd_val!
                    run __sd_return ret
                end
            end
            i.a.addr let g:SdArg in
                g.form@ SD_M == g.name@ 0 != and if
                    g __sd_code_of dup if run swap __sd_read __sd_table if ret end else drop end
                end
            end
            run i __sd_after __sd_table if ret end
            16 for r in
                run.w@ r __sd_reg@ drop let f l in
                    f SD_LAB == if l SdLabel.outside@ not else 0 end if run l __sd_read __sd_table if ret end end
                end
            end
            run form lo hi __sd_wants
            run form lo 0 __sd_call_address if run __sd_return end
        end
    end
end

#__sd_math [*, run:SdRun, i:SdIns | sign] -> [*]
# add, sub.
word __sd_math
    let run:SdRun i:SdIns sign in
        i.a.addr i.b.addr let a:SdArg b:SdArg in
            a.form@ SD_M == if a.size@ dup 0 == if drop b.size@ end dup 0 == if drop 8 end else 8 end
            let size in
                run a size __sd_arg@ run b size __sd_arg@
                let f l h bf bl bh in
                    bf SD_INT == if f l h bl sign * __sd_plus
                    elif f SD_INT == sign 0 > and if bf bl bh l __sd_plus
                    else
                        a.form@ SD_R == if a.reg@ __sd_stack 0 >= if run bf bl bh __sd_wants end end
                        SD_TOP 0 0
                    end
                    let x y z in run x y z a size __sd_arg! end
                end
            end
        end
    end
end

#__sd_push [*, run:SdRun, form, lo:any | hi] -> [*]
word __sd_push
    let run:SdRun form lo hi in
        run run.w@ SD_RSP __sd_reg@ -8 __sd_plus SD_RSP __sd_reg!
        run form lo hi run.w@ SD_RSP __sd_reg@ 8 __sd_store
    end
end

#__sd_list? [* | g:SdArg] -> [* | flag]
# Where a list literal keeps r12 (list_capture_sp's block, by a count).
word __sd_list?
    let g:SdArg in g.form@ SD_M == g.reg@ 11 == and g.ireg@ 1 == and g.scale@ 8 == and g.num@ 8 == and end
end

#__sd_list [*, run:SdRun | i:SdIns] -> [* | done]
# A list literal's begin, which keeps r12, or its end, which takes it.
word __sd_list
    let run:SdRun i:SdIns in
        i.a.addr i.b.addr let a:SdArg b:SdArg in
            run.w@ let w:SdState in
                a __sd_list? b.form@ SD_R == and b.reg@ SD_R12 == and if
                    w.nlists@ 8 < if
                        w SD_R12 __sd_reg@ w SdState.lists.addr w.nlists@ SdVal.size * + __sd_val!
                        w.nlists@ 1 + w.nlists!
                    end
                    1 ret
                end
                b __sd_list? a.form@ SD_R == and w.nlists@ 0 > and if
                    w.nlists@ 1 - w.nlists!
                    run w SdState.lists.addr w.nlists@ SdVal.size * + let v:SdVal in v.form@ v.lo@ v.hi@ end
                    a.reg@ __sd_reg!
                    1 ret
                end
            end
        end
        0
    end
end

#__sd_compare [*, run:SdRun | i:SdIns] -> [*]
# cmp (or test of a register with itself): how its operands are, when both are
# numbers that are known.
word __sd_compare
    let run:SdRun i:SdIns in
        i.a.addr i.b.addr let a:SdArg b:SdArg in
            a.size@ dup 0 == if drop b.size@ end dup 0 == if drop 8 end let size in
                run a size __sd_arg@ run b size __sd_arg@
                let f l h f2 l2 h2 in
                    0 run.cmp!
                    i.text@ u8@ 32 bor 't' == if
                        a.form@ SD_R == b.form@ SD_R == and a.reg@ b.reg@ == and not if ret end
                        0 l2!
                    elif i.text@ u8@ 32 bor 'c' != i.text@ 3 + u8@ 32 > or if ret end
                    f SD_INT == f2 SD_INT == and h 0 == and h2 0 == and size 4 >= and if
                        i run.cmp!
                        l l2 < if -1 elif l l2 > if 1 else 0 end run.order!
                        l l2 u< run.below!
                    end
                end
            end
        end
    end
end

#__sd_taken [*, run:SdRun | i:SdIns] -> [* | flag]
# Whether the jump after such a cmp is taken (-1: not known).
word __sd_taken
    let run:SdRun i:SdIns in
        run.cmp@ if run.cmp@ __sd_after i != else 1 end if -1 ret end
        run.order@ run.below@ let o below in
            i.text@ i.text@ dup 8 + __sd_word_end over - __sd_pack let mm in
                mm 0x656a == if o 0 ==     # je
                elif mm 0x7a6a == if o 0 ==     # jz
                elif mm 0x656e6a == if o 0 !=     # jne
                elif mm 0x7a6e6a == if o 0 !=     # jnz
                elif mm 0x6c6a == if o 0 <     # jl
                elif mm 0x65676e6a == if o 0 <     # jnge
                elif mm 0x656c6a == if o 0 <=     # jle
                elif mm 0x676e6a == if o 0 <=     # jng
                elif mm 0x676a == if o 0 >     # jg
                elif mm 0x656c6e6a == if o 0 >     # jnle
                elif mm 0x65676a == if o 0 >=     # jge
                elif mm 0x6c6e6a == if o 0 >=     # jnl
                elif mm 0x626a == if below     # jb
                elif mm 0x65616e6a == if below     # jnae
                elif mm 0x636a == if below     # jc
                elif mm 0x65626a == if below o 0 == or     # jbe
                elif mm 0x616e6a == if below o 0 == or     # jna
                elif mm 0x616a == if below o 0 == or not     # ja
                elif mm 0x65626e6a == if below o 0 == or not     # jnbe
                elif mm 0x65616a == if below not     # jae
                elif mm 0x626e6a == if below not     # jnb
                elif mm 0x636e6a == if below not     # jnc
                else -1
                end
            end
        end
    end
end

#__sd_exec [*, run:SdRun | i:SdIns] -> [* | goes-on]
# One instruction.
word __sd_exec
    let run:SdRun i:SdIns in
        i.a.addr i.b.addr let a:SdArg b:SdArg in
            i.op@ let mm in
                mm 1 == if
                    run i __sd_list not if
                        a.size@ dup 0 == if drop b.size@ end dup 0 == if drop 8 end let size in
                            run b size __sd_arg@ let f l h in run f l h a size __sd_arg! end
                        end
                    end
                elif mm 2 == if
                    a.form@ SD_R == a.reg@ __sd_stack 0 >= and b.ireg@ 0 != and if
                        run.w@ b.ireg@ 1 - __sd_reg@ let f l h in run f l h __sd_wants end
                    end
                    run b __sd_addr let f l h in
                        f SD_LAB == h 0 == and if
                            # (the code of a defer, which a throw runs)
                            l SdLabel.name@ u8@ 'L' == l SdLabel.outside@ not and l __sd_checks? not and if
                                l __sd_read __sd_after dup if SdIns.op@ SD_O_DATA != end if
                                    run.fun@ let fn:SdFun in fn.defers@ l __sd_link fn.defers! end
                                end
                            end
                        end
                        run f l h a 8 __sd_arg!
                    end
                elif mm 3 == if run i 1 __sd_math
                elif mm 4 == if run i -1 __sd_math
                elif mm 5 == if run a 8 __sd_arg@ let f l h in run f l h __sd_push end
                elif mm 6 == if
                    run run.w@ SD_RSP __sd_reg@ 8 __sd_load let f l h in
                        run run.w@ SD_RSP __sd_reg@ 8 __sd_plus SD_RSP __sd_reg!
                        run f l h a 8 __sd_arg!
                    end
                elif mm 7 == if
                    a.form@ SD_N == if run a 8 __sd_call_name ret end
                    run a 8 __sd_arg@ let f l h in
                        f SD_LAB == h 0 == and if
                            l SdLabel.outside@ if run l 8 __sd_call_c 1 ret end
                            run l 8 __sd_call_label ret
                        end
                        run f l h __sd_wants
                        run f l 8 __sd_call_address ret
                    end
                elif mm 8 == if
                    a.form@ SD_N == if run a __sd_goto else run i __sd_jump end
                    0 ret
                elif mm 9 == if
                    run i __sd_taken let taken in
                        a.form@ SD_N == taken 0 != and if run a __sd_goto i run.ins! end
                        taken 1 == if 0 ret end
                    end
                elif mm 10 == if run __sd_return 0 ret
                elif mm 11 == if run i __sd_compare
                elif mm 13 == if
                    i.args@ 1 > if run a __sd_other
                    else run a 8 __sd_arg@ 2drop drop run 0 __sd_top! run 2 __sd_top! end
                elif mm 14 == if run 2 __sd_top!
                elif mm 15 == if
                    run a 8 __sd_arg@ 2drop drop
                    run 0 __sd_top! run 1 __sd_top! run 2 __sd_top! run 3 __sd_top!
                elif mm 16 == if run 0 __sd_top! run 1 __sd_top! run 2 __sd_top!
                elif mm 17 == if
                    run run.w@ 6 __sd_reg@ drop 0 __sd_touch
                    run run.w@ 7 __sd_reg@ drop 0 __sd_touch
                    run 0 __sd_top! run 1 __sd_top! run 6 __sd_top! run 7 __sd_top!
                elif mm 18 == if
                    run.w@ 0 __sd_reg@ drop let f l in
                        f SD_INT == l 60 == l 231 == or and if 0 ret end
                    end
                    run 0 __sd_top! run 1 __sd_top! run 11 __sd_top!
                elif mm 19 == if
                    i.text@ 1 + u8@ 32 bor 'c' == if
                        run a 8 __sd_arg@ run b 8 __sd_arg@ let f l h f2 l2 h2 in
                            run f2 l2 h2 a 8 __sd_arg! run f l h b 8 __sd_arg!
                        end
                    else run SD_TOP 0 0 a 8 __sd_arg! run SD_TOP 0 0 b 8 __sd_arg! end
                elif mm 20 == if run 0 __sd_top! run SD_TOP 0 0 a 8 __sd_arg!
                elif mm 21 == if 0 ret
                elif mm 22 == if
                    run a 8 __sd_arg@ let f l h in
                        f 255 band SD_REG == a.form@ SD_R == and b.form@ SD_I == and b.num@ 0 < and b.num@ -4096 >= and if
                            run f l b.num@ + 1 + h a 8 __sd_arg!
                        else run a __sd_other end
                    end
                elif mm 23 == if run a a.size@ dup 0 == if drop 8 end __sd_arg@ 1 __sd_plus let f l h in run f l h a 8 __sd_arg! end
                elif mm 24 == if run a a.size@ dup 0 == if drop 8 end __sd_arg@ -1 __sd_plus let f l h in run f l h a 8 __sd_arg! end
                elif mm 25 == if
                    a.form@ SD_R == b.form@ SD_R == and a.reg@ b.reg@ == and a.size@ 4 >= and if run SD_INT 0 0 a.reg@ __sd_reg!
                    else run b 8 __sd_arg@ 2drop drop run a __sd_other end
                elif mm 26 == if
                    run run.w@ SD_RBP __sd_reg@ SD_RSP __sd_reg!
                    run run.w@ SD_RSP __sd_reg@ 8 __sd_load let f l h in
                        run run.w@ SD_RSP __sd_reg@ 8 __sd_plus SD_RSP __sd_reg!
                        run f l h SD_RBP __sd_reg!
                    end
                elif mm 27 == if run SD_TOP 0 0 __sd_push
                elif mm 28 == if run run.w@ SD_RSP __sd_reg@ 8 __sd_plus SD_RSP __sd_reg!
                elif mm 31 == if
                    run a 8 __sd_arg@ run b 8 __sd_arg@ 0 __sd_join let f l h in run f l h a 8 __sd_arg! end
                elif mm 34 == if run SD_H_UNKNOWN 0 0 __sd_hole
                elif mm 0 == if run b 8 __sd_arg@ 2drop drop run a __sd_other
                end
            end
            1
        end
    end
end

#__sd_other [*, run:SdRun | a:SdArg] -> [*]
# An instruction that writes its first operand, with what is not known.
word __sd_other
    let run:SdRun a:SdArg in
        a.form@ SD_M == if run a a.size@ dup 0 == if drop 16 end __sd_arg@ 2drop drop end
        run SD_TOP 0 0 a 0 __sd_arg!
    end
end

#__sd_no_code? [* | i:SdIns] -> [* | flag]
# The way has come to where no instruction is: data (but not an instruction
# written as bytes, `db 0x74, 0x09`), or the text's end.
word __sd_no_code?
    let i:SdIns in
        i 0 == if 1 ret end
        i.op@ SD_O_DATA == if i.text@ 5 "db 0x" __sd Sd.str.addr __sd_text streq not else 0 end
    end
end

#__sd_run [* | f:SdFun] -> [*]
# The word's code followed once along every way.
word __sd_run
    SdRun.size __sd_new_rec let f:SdFun run:SdRun in
        f run.fun! f __sd_start run.w!
        f.label@ __sd_read dup run.ins!
        run swap __sd_reach
        while run.queue@ do
            run.queue@ let r:SdReach in
                r.later@ run.queue! 0 r.queued!
                run.w@ r SdReach.state.addr SdState.size memcpy 2drop
                r.ins@ __sd_after
                let i:SdIns in
                    begin
                        i __sd_no_code? if run SD_H_UNKNOWN 0 0 __sd_hole break end
                        i run.ins!
                        i.op@ SD_O_LABEL == if
                            # (on into another word's code)
                            i.local@ 0 == if i.in@ __sd_word? else 0 end if
                                run i.in@ 0 __sd_call_label if run __sd_return end
                            else run i __sd_reach end
                            break
                        end
                        run i __sd_exec not if break end
                        i __sd_after i!
                    again
                end
            end
        end
        # what an outer run knew of the labels
        run.reached@ while dup do
            dup SdReach.under@ over SdReach.ins@ SdIns.reach.addr swap !
            SdReach.next@
        end drop
    end
end

#__sd_clear [* | f:SdFun] -> [*]
# Nothing is known of it yet.
word __sd_clear
    let f:SdFun in
        3 for s in
            0 f SdFun.depth.addr s 8 * + swap ! 0 f SdFun.via.addr s 8 * + swap ! 0 f SdFun.where.addr s 8 * + swap !
            -1 f SdFun.throws.addr s 8 * + swap ! -1 f SdFun.again.addr s 8 * + swap !
        end
        0 f.head! 0 f.holes! 0 f.needs! 0 f.calls! 0 f.defers! 0 f.sites! 0 f.multi! 0 f.guess! 0 f.done!
    end
end

#__sd_follow [* | f:SdFun] -> [*]
# f followed, when it is not yet.  A word that calls itself is followed again
# until what it leaves is settled.
word __sd_follow
    SdState.size __sd_new_rec 0 let f:SdFun was had in
        f.open@ if
            # (a word that is open: what is known of it so far)
            f f.head! ret
        end
        f.done@ if f.head@ if f.round@ __sd Sd.round@ == else 1 end if ret end end
        __sd Sd.open.addr 1 +! __sd Sd.open@ f.open!
        0 f.returns!
        10 for times in
            f __sd_clear
            f.returns@ had! was f SdFun.exit.addr SdState.size memcpy 2drop
            f __sd_run
            f.head@ 0 == if break end
            f.returns@ had == if was f SdFun.exit.addr SdState.size memcmp 0 == else 0 end if break end
            __sd Sd.round.addr 1 +!
        end
        0 f.open! __sd Sd.open.addr -1 +!
        1 f.done! __sd Sd.round@ f.round!
        f __sd_settle
    end
end

# ---- The words of this module ---------------------------------------------------

#sd_give [*, name:ptr, len:int, data:int, return:int, native:int, nested:int | net:int] -> [*]
# What is known of the word with that label: the bytes it takes of each stack
# (data -1: not said), how many calls of it are open at once at most (0: not
# said), and how many bytes higher than before it leaves the data stack's
# pointer (SD_FAR: not said).
word sd_give
    let a n d r nat nested net in
        a n __sd_named let l:SdLabel in
            SdGiven.size __sd_new_rec let v:SdGiven in
                d 0 >= if 1 v.has! d v SdGiven.depth.addr swap ! r v SdGiven.depth.addr 8 + swap ! nat v SdGiven.depth.addr 16 + swap ! end
                nested v.nested! net v.net! v l.given!
            end
        end
    end
end

#sd_new [*, text:ptr | len:int] -> [*]
# Starts looking at the assembly (one at a time; it stays the caller's).
word sd_new
    let a n in
        # (the record is in the first mapping)
        SD_MAP map_alloc dup 16 + let m s:Sd in
            m 8 + SD_MAP !
            s __sd_now! m s.maps! s Sd.size + s.room! m SD_MAP + s.end!
            a s.text! n s.len!
            SD_NAMES 16 * __sd_new_rec s.ops! SD_OUT __sd_new_rec s.out!
            4096 while dup n 40 / < do 2 * end
            dup 1 - s.mask! 8 * __sd_new_rec s.slots!
            __sd_op_names s Sd.str.addr __sd_text 0 __sd_names_add
            __sd_reg_names s Sd.str.addr __sd_text SD_REG_KEY __sd_names_add
            __sd_scan
            __sd_know
        end
    end
end

#__sd_known [*] -> [*, a | n]
# The stdlib's :asm words that cannot be followed: the bytes they take of the
# data, return and native stacks, and how much higher they leave the data
# stack's pointer.  (sort's: 24 bytes for each part put off, 2 log2 of the
# length at most, and 16; a thread's own way is on its own stacks; clock_read
# calls the kernel's vDSO, which takes about 60, but a kernel may be built otherwise.)
word __sd_known
    "w_sort 0 0 3088 16 w_sort8 0 0 3088 16 w_threads_2esl_3a__thread_clone 0 0 0 0 w_clock_read 8 0 4096 -8 "
end

#__sd_know [*] -> [*]
word __sd_know
    32 __sd_new_rec
    __sd_known __sd Sd.str.addr __sd_text
    let v a n in
        a n + let e in
            while a e < do
                a e __sd_word_end let q in
                    a q a - let name len in
                        q 1 + a!
                        4 for i in
                            a u8@ '-' == dup a + a! a e __sd_word_end let less to in
                                v i 8 * + a to a - __sd_number drop less if neg end !
                                to 1 + a!
                            end
                        end
                        name len v @ v 8 + @ v 16 + @ 0 v 24 + @ sd_give
                    end
                end
            end
        end
    end
end

#sd_text [*, addr | len] -> [*, addr:ptr | len:int]
# A string as two cells, in compile-time code too.
word sd_text __sd Sd.str.addr __sd_text end

#sd_label [*, name:ptr, len:int | reg:flag] -> [*, addr:ptr | len:int]
# The label of the word with that name: w_NAME, or (reg 1) wr_NAME, its entry
# with inputs in registers.
word sd_label
    let a n reg in
        n 3 * 8 + __sd_new_rec 0 let b k in
            b 'w' u8! 1 k!
            reg if b 1 + 'r' u8! 2 k! end
            b k + '_' u8! k 1 + k!
            n 0 == if b k + 'a' u8! b k 1 + ret end
            a u8@ dup '0' >= swap '9' <= and if b k + '_' u8! k 1 + k! end
            n for i in
                a i + u8@ let ch in
                    ch '0' >= ch '9' <= and ch 'a' >= ch 'z' <= and or ch 'A' >= ch 'Z' <= and or ch '_' == or if
                        b k + ch u8! k 1 + k!
                    else
                        b k + '_' u8!
                        2 for j in
                            ch j if 15 band else 4 shr end dup 10 < if 48 + else 87 + end
                            b k + 1 + j + swap u8!
                        end
                        k 3 + k!
                    end
                end
            end
            b k
        end
    end
end

#sd_free [*] -> [*]
word sd_free
    __sd Sd.maps@ let m in
        while m do
            m @ m m 8 + @ map_free m!
        end
    end
    0 __sd_now!
end

# What sd_need finds.
struct SdNeed
    field fun ptr       # the word (SdFun)
    field bytes int 3   # what it takes of each stack, its return address too
    field deferred ptr 3 # the defer's code a throw runs there (SdFun; 0: none)
    field deepest int 3
    field holes ptr     # what cannot be followed (SdHole; 0: it is proved)
end

#__sd_defer_fun [* | l:SdLabel] -> [* | f:SdFun]
# A defer's code: it is given its word's frame on the data stack.
word __sd_defer_fun
    SdBound.size __sd_new_rec let l b:SdBound in
        SD_CELL SD_R12 8 shl bor b.form! 0 b.at! SD_REG SD_R13 8 shl bor b.vform! 0 b.vlo! 0 b.vhi!
        l b 1 __sd_fun dup __sd_follow
    end
end

#__sd_add_hole [*, need:SdNeed, kind | f:SdFun] -> [*]
word __sd_add_hole
    SdHole.size __sd_new_rec let need:SdNeed kind f:SdFun h:SdHole in
        need.holes@ h.next! kind h.kind! f h.fun! f.label@ SdLabel.first@ h.ins! h need.holes!
    end
end

#__sd_gather [*, f:SdFun, list:ptr | mark] -> [* | list']
# f and the words it calls.
word __sd_gather
    let f:SdFun list mark in
        f.mark@ mark == if list ret end
        mark f.mark!
        SdLink.size __sd_new_rec let k:SdLink in list k.next! f k.to! k list! end
        f.calls@ while dup do dup SdLink.to@ list mark __sd_gather list! SdLink.next@ end drop
        list
    end
end

#__sd_defers [*, need:SdNeed, to:SdFun | f:SdFun] -> [*]
# f's defers: what they add to a throw out of to.  A throw in one of them runs
# a word's code for them again (for those that are left), so its code is open
# once more than it has calls that can throw.
word __sd_defers
    let need:SdNeed to:SdFun f:SdFun in
        f.defers@ while dup do
            dup SdLink.to@ __sd_defer_fun let d:SdFun in
                need d __sd_sum
                3 for s in
                    d SdFun.depth.addr s 8 * + @ need SdNeed.deepest.addr s 8 * + let depth at in
                        depth at @ > if at depth ! need SdNeed.deferred.addr s 8 * + d ! end
                    end
                end
                d.sites@ if
                    f.label@ SdLabel.given@ dup if SdGiven.nested@ end if need SD_H_AGAIN f __sd_add_hole end
                    1 d.sites@ while dup do swap 1 + swap SdLink.next@ end drop
                    let times in
                        3 for s in
                            to SdFun.more.addr s 8 * +
                            d SdFun.throws.addr s 8 * + @ 0 max d SdFun.more.addr s 8 * + @ + times * +!
                        end
                    end
                end
            end
            SdLink.next@
        end drop
    end
end

#__sd_sum [*, need:SdNeed | f:SdFun] -> [*]
# f's more, and its defers' depths and holes.
word __sd_sum
    let need:SdNeed f:SdFun in
        f.summed@ 1 == if ret end
        # (a defer whose throw comes to itself)
        f.summed@ 2 == if need SD_H_AGAIN f __sd_add_hole ret end
        2 f.summed!
        f.holes@ if need.holes@ 0 == if f.holes@ need.holes! end end
        __sd Sd.mark.addr 1 +!
        f 0 __sd Sd.mark@ __sd_gather
        while dup do dup SdLink.to@ need swap f swap __sd_defers SdLink.next@ end drop
        1 f.summed!
    end
end

#sd_need [*, name:ptr | len:int] -> [* | need:SdNeed]
# What the word with that label takes of the stacks (0: the text has none).
word sd_need
    __sd_find dup 0 == if ret end
    dup SdLabel.outside@ if drop 0 ret end
    0 0 __sd_fun dup __sd_follow
    SdNeed.size __sd_new_rec let f:SdFun need:SdNeed in
        f need.fun! f.holes@ need.holes!
        3 for s in f SdFun.depth.addr s 8 * + @ s 2 == if 8 + end need SdNeed.bytes.addr s 8 * + swap ! end
        # the defers a throw runs
        f SdFun.throws.addr dup @ 0 >= over 8 + @ 0 >= or swap 16 + @ 0 >= or not if need ret end
        need f __sd_sum
        3 for s in
            f SdFun.throws.addr s 8 * + @ f SdFun.more.addr s 8 * + @ + need SdNeed.deepest.addr s 8 * + @ + s 2 == if 8 + end
            need SdNeed.bytes.addr s 8 * + let sum at in
                sum at @ > need SdNeed.deferred.addr s 8 * + @ and if at sum ! else 0 need SdNeed.deferred.addr s 8 * + swap ! end
            end
        end
        need
    end
end

# ---- What is said ------------------------------------------------------------------

#__sd_put [*, a:ptr | n:int] -> [*]
word __sd_put
    let a n in
        __sd Sd.outn@ n + SD_OUT > if ret end
        __sd Sd.out@ __sd Sd.outn@ + a n memcpy 2drop
        __sd Sd.outn.addr n +!
    end
end

#__sd_say [*, a | n] -> [*]
# A literal, in compile-time code too.
word __sd_say __sd Sd.str.addr __sd_text __sd_put end

#__sd_put_int [* | n:int] -> [*]
word __sd_put_int
    32 __sd_new_rec 32 let n b at in
        n 0 < if "-" __sd_say n neg n! end
        begin
            at 1 - at! b at + n 10 % 48 + u8! n 10 / n!
            n 0 == if break end
        again
        b at + 32 at - __sd_put
    end
end

#__sd_hex [* | p:ptr] -> [* | v]
# The byte two hex digits are; -1.
word __sd_hex
    0 let p v in
        2 for i in
            p i + u8@ let c in
                c '0' >= c '9' <= and if c 48 - elif c 'a' >= c 'f' <= and if c 87 - else -1 ret end
                v 16 * + v!
            end
        end
        v
    end
end

#__sd_put_name [* | l:SdLabel] -> [*]
# The word a label is: without w_ or wr_, _XX the byte it stands for.
word __sd_put_name
    let l:SdLabel in
        l.name@ l.len@ + l.name@ 1 + u8@ '_' == if 2 else 3 end l.name@ + 0 let e p b in
            l __sd_word? not if l.name@ u8@ '$' == if l.name@ 1 + p! else l.name@ p! end end
            8 __sd_new_rec b!
            # (a name that starts with a digit has a _ before it)
            p 1 + e < if p u8@ '_' == p 1 + u8@ '0' >= and p 1 + u8@ '9' <= and else 0 end if
                p p 3 + e < if p 1 + __sd_hex else -1 end 32 > not if 1 + p! else p! end
            end
            while p e < do
                p u8@ '_' == p 2 + e < and if p 1 + __sd_hex else -1 end
                dup 32 > over 127 < and if b swap u8! b 1 __sd_put p 3 + p!
                else drop p 1 __sd_put p 1 + p! end
            end
        end
    end
end

#sd_out [*] -> [*, a:ptr | n:int]
# What was said since the last time.
word sd_out __sd Sd.out@ __sd Sd.outn@ __sd 0 Sd.outn! end

#__sd_same? [*, l:SdLabel | m:SdLabel] -> [* | flag]
# w_NAME and wr_NAME are one word.
word __sd_same?
    let l:SdLabel m:SdLabel in
        l m == if 1 ret end
        l __sd_word? m __sd_word? and not if 0 ret end
        l.name@ l.len@ m.name@ m.len@ let a n b k in
            a 1 + u8@ 'r' == if a 1 + a! n 1 - n! end
            b 1 + u8@ 'r' == if b 1 + b! k 1 - k! end
            a 1 + n 1 - b 1 + k 1 - streq
        end
    end
end

#__sd_put_step [*, f:SdFun, bytes | first] -> [*]
word __sd_put_step
    let f:SdFun bytes first in
        first not if " -> " __sd_say end
        f.label@ __sd_put_name bytes if " " __sd_say bytes __sd_put_int end
    end
end

#__sd_way_on [*, f:SdFun | s:int] -> [*, to:SdFun | adds:int]
# The word called at the deepest place of f's stack s, and the bytes f adds to
# it.  It is 0, and the bytes are all, when that is f's own code, or a word
# the way (Sd.mark) went through before: words that call each other.
word __sd_way_on
    let f:SdFun s in
        __sd Sd.mark@ f.mark!
        f SdFun.via.addr s 8 * + @ f SdFun.depth.addr s 8 * + @ let to:SdFun depth in
            to if to.mark@ __sd Sd.mark@ == else 1 end if 0 depth else to depth to SdFun.depth.addr s 8 * + @ - end
        end
    end
end

#sd_say_way [*, need:SdNeed | s:int] -> [*]
# The deepest way of stack s (0 data, 1 return, 2 native): the words, each with
# the bytes it adds.
word sd_say_way
    let need:SdNeed s in
        __sd Sd.mark.addr 1 +!
        need.fun@ 1 s 2 == if 8 else 0 end let f:SdFun first own in
            begin
                f s __sd_way_on let to:SdFun adds in
                    adds own + own!
                    to if f.label@ to.label@ __sd_same? else 0 end not if f own first __sd_put_step 0 first! 0 own! end
                    to 0 == if break end
                    to f!
                end
            again
        end
        need SdNeed.deferred.addr s 8 * + @ if " (and the defers a throw runs)" __sd_say end
    end
end

#__sd_way_to [*, f:SdFun, to:SdFun | mark] -> [* | way]
# The calls from f to it (SdLink, f's first; 0: there is none).
word __sd_way_to
    let f:SdFun to:SdFun mark in
        f to == if SdLink.size __sd_new_rec dup f SdLink.to! ret end
        f.mark@ mark == if 0 ret end
        mark f.mark!
        f.calls@ while dup do
            dup SdLink.to@ to mark __sd_way_to dup if
                nip SdLink.size __sd_new_rec let rest k:SdLink in f k.to! rest k.next! k end ret
            end drop
            SdLink.next@
        end
    end
end

#__sd_vouch [* | way] -> [* | l:SdLabel]
# The last word on the way that can be named, from the second on (0: none).
word __sd_vouch
    0 let way found in
        way SdLink.next@ while dup do
            dup SdLink.to@ SdFun.label@ let l:SdLabel in
                l.name@ l.len@ "_2esl_3a_" __sd Sd.str.addr __sd_text __sd_index 0 < l.name@ l.len@ "_qcall" __sd Sd.str.addr __sd_text __sd_ends? not and l.name@ l.len@ "w_call" __sd Sd.str.addr __sd_text streq not and
                if l found! end
            end
            SdLink.next@
        end drop
        found
    end
end

#sd_say_holes [* | need:SdNeed] -> [*]
# What cannot be followed: each way to it, why, and what may be said of it.
word sd_say_holes
    0 0 0 let need:SdNeed seen n own in
        need.holes@ while dup do
            dup let h:SdHole in
                __sd Sd.mark.addr 1 +!
                need.fun@ h.fun@ __sd Sd.mark@ __sd_way_to
                dup 0 == if drop SdLink.size __sd_new_rec dup h.fun@ SdLink.to! dup SdLink.size __sd_new_rec dup h.fun@ SdLink.to! SdLink.next! end
                let way in
                    # (what a trust would be of)
                    h.kind@ SD_H_C == if h.name@ h.len@ __sd_find
                    else way __sd_vouch end
                    let l:SdLabel in
                        l if l else h.fun@ SdFun.label@ end let key in
                            seen while dup do dup SdLink.to@ key == if break end SdLink.next@ end
                            0 == if
                                seen key __sd_link seen!
                                n 1 + n!
                                n 6 <= if
                                    "\n  " __sd_say
                                    way while dup do
                                        dup SdLink.to@ SdFun.label@ let m:SdLabel in
                                            SdLink.next@ dup if dup SdLink.to@ SdFun.label@ m __sd_same? else 0 end
                                            not if m __sd_put_name dup if " -> " __sd_say end end
                                        end
                                    end drop
                                    ": " __sd_say
                                    h.kind@ let k in
                                        k SD_H_CALL == if "a call of an address" __sd_say
                                        elif k SD_H_C == if "a call of the C function " __sd_say l __sd_put_name
                                        elif k SD_H_LOOP == if
                                            "a loop that changes how much is on the " __sd_say h.len@ __sd_say_stack
                                        elif k SD_H_AGAIN == if h.fun@ SdFun.label@ __sd_put_name " calls itself" __sd_say
                                        elif k SD_H_LEAVES == if
                                            "how many cells " __sd_say h.fun@ SdFun.label@ __sd_put_name " leaves is not known: write its effect above it (#" __sd_say
                                            h.fun@ SdFun.label@ __sd_put_name " [*, a | b] -> [* | c])" __sd_say
                                        elif k SD_H_MOVE == k SD_H_RET == or if "assembly that sets a stack's pointer to what is not known" __sd_say
                                        else "assembly that cannot be followed" __sd_say end
                                        l k SD_H_LEAVES != and if
                                            "\n    if you know how much it takes: trust " __sd_say l __sd_put_name " max-stack BYTES" __sd_say
                                            k SD_H_AGAIN == if
                                                "\n    if you know how many calls of it are open at once: trust " __sd_say h.fun@ SdFun.label@ __sd_put_name " max-nested N" __sd_say
                                            end
                                        elif k SD_H_AGAIN == if
                                            "\n    if you know how many calls of it are open at once: trust " __sd_say h.fun@ SdFun.label@ __sd_put_name " max-nested N" __sd_say
                                        elif h.fun@ need.fun@ == k SD_H_LEAVES != and if 1 own! end
                                    end
                                end
                            else end
                        end
                    end
                end
            end
            SdHole.next@
        end drop
        n 6 > if "\n  (" __sd_say n 6 - __sd_put_int " more)" __sd_say end
        own if "\n    put what does that in a word of its own (it may be from a word that was inlined), and trust that word" __sd_say end
    end
end

#__sd_say_stack [* | s] -> [*]
word __sd_say_stack
    let s in s 0 == if "data stack" __sd_say elif s 1 == if "return stack" __sd_say else "native stack" __sd_say end end
end

#sd_say_label [* | l:SdLabel] -> [*]
# The word's name.
word sd_say_label __sd_put_name end

#sd_spawned [*] -> [* | list:SdLink]
# The words that what was followed so far starts as threads or tasks.
word sd_spawned __sd Sd.spawned@ end

#sd_say_biggest [*, need:SdNeed, s:int | n:int] -> [*]
# The n words that add the most to the deepest way of stack s.
word sd_say_biggest
    0 0x7fffffffffffffff 0 let need:SdNeed s n total last lastk in
        n for i in
            # the next one: the biggest of those not said yet
            0 0 0 let best bestf:SdFun bestk in
                __sd Sd.mark.addr 1 +!
                need.fun@ 1 let f:SdFun k in
                    while f do
                        f s __sd_way_on let to:SdFun own in
                            own best > own last < own last == k lastk > and or and if own best! f bestf! k bestk! end
                            to f! k 1 + k!
                        end
                    end
                end
                best if
                    total if ", " __sd_say end
                    bestf.label@ __sd_put_name " " __sd_say best __sd_put_int
                    best last! bestk lastk! total 1 + total!
                end
            end
        end
    end
end

# ---- For compile-time code ------------------------------------------------------

#__sd-ascii [*] -> [* | text]
# The characters 32 to 126.
word __sd-ascii " !\"#$%&'()*+,-./0123456789:;<=>?@ABCDEFGHIJKLMNOPQRSTUVWXYZ[\\]^_`abcdefghijklmnopqrstuvwxyz{|}~" end
compile-only

#sd-string [*, addr | len] -> [* | text]
# Bytes of memory as a string.
word sd-string
    list-new let a n out in
        n for i in
            a i + u8@ let c in
                out c 10 == if "\n" elif c 32 >= c 126 <= and if __sd-ascii c 32 - dup 1 + string-slice else "?" end list-append drop
            end
        end
        out "" string-join
    end
end
compile-only

#sd-give-trusts [*] -> [*]
# What max_stack.sl's trusts say of words and C functions, given (sd_give): the
# store's max-stack:trusts, by name a map with "limits" (the three numbers) and
# "nested".
word sd-give-trusts
    "max-stack:trusts" map-new ct-store-get-or dup map-keys let ts names in
        names list-length for i in names i list-get ts over map-get drop __sd-give-trust end
    end
end
compile-only

#__sd-give-trust [*, name | trust] -> [*]
# For the word's labels, or a C function's symbol.
word __sd-give-trust
    let name t in
        t "limits" map-get not if drop nil end t "nested" map-get not if drop 0 end SD_FAR
        let ls nested net in
            name ct-definition-get-by-name if "handle" map-get if
                ct-def-effect over nil? over nil? or if 2drop else - 8 * net! end
            else drop end else drop end
            3 for k in
                k 2 == if "$" name string-append sd_text else name sd_text k sd_label end
                ls nil? if -1 0 0 else
                    ls 0 list-get ls 1 list-get
                    # (its return address is the call's)
                    ls 2 list-get 8 - 0 max
                end
                nested net sd_give
            end
        end
    end
end
compile-only
