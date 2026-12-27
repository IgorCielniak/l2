# At -O2 and -O3 a call of a word with a word's address on top is a call of a
# copy of the word, in which each `call` of the address is a call of the word.

import stdlib.sl
import quot.sl

word sq dup * end
word half 2 / end
word plus3 3 + end noinline
#swapped [*, a | b] -> [* | c]
:asm swapped {
    mov rax, [r12]
    add r12, 8
    sub rax, [r12]
    mov [r12], rax
}
;

#each-sum [*, a:ptr, n:int | f] -> [* | sum]
word each-sum let a n f in 0 0 while dup n < do dup 8 * a + @ f call rot + swap 1 + end drop end end

#fold [*, a:ptr, n:int, x | f] -> [* | y]
word fold with a n x f in n @ for i in a @ i 8 * + @ x @ f @ call x swap ! end x @ end end

#tree [*, n | f] -> [* | sum]
# Calls itself with the address; leaves a loop and the word.
word tree
    let n f in
        n 1 <= if 1 f call ret end
        0 begin n 1 - f tree + dup 40 > if break end 1 + again
    end
end

#pass-on [*, a:ptr, n:int | f] -> [* | y]
word pass-on let a n f in a n f each-sum a n 1 - f each-sum - end end

#changed [*, x | f] -> [* | y]
# Its local is set: no copy.
word changed with x f in x @ f @ call f &half ! f @ call end end

#either2 [*, how:flag, x | f:any] -> [* | y]
# Runs an address or a quotation: a copy for each, by what it is given.
word either2 let how x f in how if x f qcall else x f call end end end

#other [*, x | f] -> [* | y]
# Another address called; its own only compared.
word other let x f in x &half call f 0 != if 1 + end end end

#twice [*, x | f] -> [* | y]
word twice let x f in x f call f call end end

word main
    [ 5 3 9 1 7 2 8 6 ] 8 +
    let a in
        a 8 &sq each-sum puti cr
        a 8 &half each-sum puti cr
        a 8 &plus3 each-sum puti cr
        a 8 0 &swapped fold puti cr
        a 8 100 &max fold puti cr
        a 8 0 &+ fold puti cr
        a 8 &sq pass-on puti cr
        a 8 &plus3 pass-on puti cr
        a 8 - 9 8 * free
    end
    4 &plus3 tree puti cr
    3 &sq tree puti cr
    7 &sq changed puti cr
    0 5 &sq either2 puti cr
    1 5 &sq quot dup >r either2 puti cr r> qfree
    1 5 q( 100 + ) either2 puti cr
    0 5 &plus3 either2 puti cr
    50 &sq other puti cr
    3 &sq twice puti cr
    3 &plus3 twice puti cr
    3 argc if &plus3 else &sq end twice puti cr
    0
end
