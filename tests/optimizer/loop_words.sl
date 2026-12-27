# Without an -O the words with loops go through the SSA form and the others
# do not: calls between the two in both directions, by name, by address,
# from a callback and a generator, with a throw through either, and with
# :asm words that read the stack pointers.
import stdlib.sl
import gen.sl
import except.sl
import float.sl

extern void qsort(void* base, long n, long size, void* cmp)

[*] -> [* | p:any]
:asm sp-now {
    mov rax, r12
    sub r12, 8
    mov [r12], rax
} ;
[*] -> [* | p:any]
:asm rp-now {
    sub r12, 8
    mov [r12], r13
} ;

# (plain: no loop, called in none)
[* | n:int] -> [* | m:int]
word step 3 * 1 + end noinline

[* | n:int] -> [* | sum:any]
word digits 0 while over 0 > do over 10 % + swap 10 / swap end nip end noinline

# (a loop's word that calls a plain one before and after its loop)
[* | n:int] -> [* | m:int]
word around step 0 swap for r@ + end step end noinline

[* | n:int] -> [* | m:any]
word plain dup digits swap around + end noinline

# (what it calls is known only here)
[*, a:any, n:int | fn:any] -> [* | sum:any]
word apply let a n fn in 0 n for i in a i 8 * + @ fn call + end end end noinline

[*, n:int | fn:any] -> [* | m:any]
word one call end noinline

# (throws from inside two loops, with values under)
[*, a:ptr, n:int | any] -> [* | i:int]
word find
    let a n x in
        n for i in
            100 200
            i for j in a j 8 * + @ x == if j 1000 + throw end end
            2drop
        end
        -1
    end
end noinline

# (a plain word that throws, called in a loop's word)
[* | int] -> [* | int]
word check dup 7 == if 77 throw end end noinline

[* | n:int] -> [* | sum:any]
word until7 0 swap for i in i 1 + check + end end noinline

[*, a:ptr, n:int | any] -> [* | code:any]
word guarded try find catch nip nip nip end end noinline

[* | n:int] -> [*]
word ups for i in i i * digits gen_yield end end noinline

[*] -> [* | sum:any]
word drive 0 &ups 6 gen_new_arg foreach_gen rot + swap end gen_free end noinline

# (the data stack's pointer in each turn, from where it was, and the return
# stack's as before the loop)
[* | n:int] -> [* | sum:any]
word levels
    sp-now
    let n s in
        rp-now 0 n for i in sp-now rp-now drop s - 8 / + end
        rp-now rot == 1000 * +
    end
end noinline

[* | n:int] -> [*]
word hop
    get_addr
    3 for i in i puti end cr
    swap 1 - dup 0 > if swap dup jmp else 2drop end
end noinline

[*, a:ptr | n:int] -> [* | m:float]
word mean let a n in 0.0 n for i in a i 8 * + @ int>float f+ end n int>float f/ end end noinline

[*, a:ptr | b:ptr] -> [* | order:any]
word by-digits u8@ digits swap u8@ digits swap - end
callback int by-digits(const void* a, const void* b)


word main
    64 alloc 8 alloc let nums bytes in
    8 for i in i 37 * 11 + nums i 8 * + swap ! end
    10 plain puti cr
    nums 8 &digits apply puti cr
    nums 8 &step apply puti cr
    nums 8 &plain apply puti cr
    12345 &digits one puti cr
    5 &around one puti cr
    1 2 nums 8 85 guarded puti cr puti puti cr
    1 2 nums 8 1 guarded puti cr puti puti cr
    5 until7 puti cr
    3 4 try 9 until7 puti catch puti end cr puti puti cr
    drive puti cr
    5 levels puti cr
    2 hop
    nums 8 mean fputln
    8 for i in bytes i + i 7 * 13 % 9 * u8! end
    bytes 8 1 by-digits.cb qsort
    8 for i in bytes i + u8@ digits puti space end cr
    nums 64 free bytes 8 free
    end
    0
end
