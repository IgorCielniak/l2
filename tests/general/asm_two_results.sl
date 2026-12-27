# :asm words with two results, each in a register: copied where they are
# called and called, declared and as text, one or both used, in loops, with
# values kept across them, in a branch on one of them, around a throw, a
# syscall and a callback.
import stdlib.sl
import except.sl
import process.sl

extern void qsort(void* base, long n, long size, void* cmp)

# copied where it is called
#div-mod [*, a:int | b:int] -> [*, rest:int | quotient:int]
:asm div-mod [*, a:rax | b:rcx] -> [*, rest:int:rdx | quotient:int:rax] {
    cqo
    idiv rcx
} ;

# called: a loop, room of its own
#digit-sum [*, n:int | base:int] -> [*, sum:int | digits:int]
:asm digit-sum [*, n:rax | base:rdi] -> [*, sum:int:rsi | digits:int:rcx] {
    sub rsp, 16
    mov [rsp], rdi
    xor esi, esi
    xor ecx, ecx
.next:
    xor edx, edx
    div qword [rsp]
    add rsi, rdx
    inc rcx
    test rax, rax
    jnz .next
    add rsp, 16
} ;

# no inputs, the results in the registers of the other one
#two-numbers [*] -> [*, a:int | b:int]
:asm two-numbers [*] -> [*, a:int:rcx | b:int:rax] {
    mov eax, 11
    mov ecx, 22
.end:
} ;

# an input passed on between them, four inputs
#four [*, a:int, b:int, c:int | d:int] -> [*, x:int, b:int | y:int]
:asm four [*, a:rdi, b:rsi, c:rdx | d:rcx] -> [*, x:int:rdx, b | y:int:rdi] {
    add rdi, rcx
    sub rdx, rdi
.end:
} ;

# its loads and stores written out
#text-two [*, a:int | b:int] -> [*, sum:int | difference:int]
:asm text-two {
    mov rax, [r12 + 8]
    mov rcx, [r12]
    lea rdx, [rax + rcx]
    sub rax, rcx
    mov [r12 + 8], rdx
    mov [r12], rax
} ;

# two lines that are a rotation, and its count
#rotate-by [*, x:int | n:int] -> [*, x:int | n:int]
:asm rotate-by [*, x:rax | n:rcx] -> [*, y:int:rax | n:int:rcx] { rol rax, cl } ;

# a flag and a value, for a branch
#half? [* | n:int] -> [*, half:int | even:flag]
:asm half? [* | n:rax] -> [*, half:int:rcx | even:flag:rax] {
    mov rcx, rax
    sar rcx, 1
    not rax
    and eax, 1
.end:
} ;

#steps [* | n:int] -> [* | count:int]
# Collatz: both results used, one of them by the branch.
word steps
    0 let n count in
        while n 1 != do
            n half? if n! else drop n 3 * 1 + n! end
            count 1 + count!
        end
        count
    end
end

#kept [*, a:int, b:int, c:int, d:int, e:int | f:int] -> [* | n:int]
# Many values that live across the calls.
word kept
    let a b c d e f in
        a b div-mod let r q in
            c d digit-sum let s k in
                e f b a four let x m y in
                    a b * c d * + e f * + r 3 * + q 5 * + s 7 * + k 11 * + x 13 * + m 17 * + y 19 * +
                    two-numbers - +
                end
            end
        end
    end
end

#firsts [*, a:int | b:int] -> [* | n:int]
# One of the results dropped.
word firsts
    let a b in
        a b div-mod drop a b div-mod nip 100 * +
        a b digit-sum drop 10000 * + a b digit-sum nip 1000000 * +
    end
end

#may-throw [* | n:int] -> [* | n:int]
word may-throw dup 3 % 0 == if 1000 + throw end end noinline

#around-throw [* | n:int] -> [* | n:int]
word around-throw
    let n in
        n 7 * 5 div-mod let r q in
            try n may-throw catch 2 * end
            n 10 digit-sum let s k in r q 10 * + s 100 * + k 1000 * + + end
        end
    end
end

#around-syscall [* | n:int] -> [* | n:int]
word around-syscall
    let n in
        n 9 div-mod getpid 0 > n half? + + + 100 * +
    end
end

#compare [*, a:ptr | b:ptr] -> [* | order:int]
# By the sum of the digits, then the number.
word compare
    let a b in
        a @ 10 digit-sum drop b @ 10 digit-sum drop -
        dup 0 == if drop a @ 1000 div-mod nip b @ 1000 div-mod nip - end
        dup 0 == if drop a @ b @ - end
    end
end
callback int compare(const void* a, const void* b)

#in-order [* | n:int] -> [*]
word in-order
    let n in
        n 8 * alloc let a in
            n for i in a i 8 * + i 37 * 101 % ! end
            n 17 div-mod let r q in
                a n 8 compare.cb qsort
                r puti 32 putc q puti cr
            end
            n for i in a i 8 * + @ puti 32 putc end cr
            a n 8 * free
        end
    end
end

word main
    27 steps puti cr
    17 5 1234 10 6 7 kept puti cr
    -17 5 99 2 -6 70 kept puti cr
    1234 7 firsts puti cr
    two-numbers puti 32 putc puti cr
    1 2 3 4 four puti 32 putc puti 32 putc puti cr
    50 8 text-two puti 32 putc puti cr
    0x123 60 rotate-by puti 32 putc puti cr
    0x123 4 rotate-by + puti cr
    8 for i in i around-throw puti 32 putc end cr
    8 for i in i 13 * around-syscall puti 32 putc end cr
    20 in-order
    # both results through the return stack, and one of them for a loop
    12345 10 digit-sum >r >r r> r> for 2 * end puti cr
    0 100 for i in i 7 div-mod 3 * + + end puti cr
    0
end
