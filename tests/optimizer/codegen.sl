import stdlib.sl
import lang/short_circuit.sl

# Code as the default build emits it, pinned by the .asm.golden file: the
# control flow the asm pass cleans up (a branch to a jump, a jump to the
# next line, a conditional jump over a jump, a label nothing jumps to
# before another), the comparison with 0 that becomes `not`, code after
# `break` that leaves a word unused, :asm bodies with instructions that
# do nothing, and a flag of `if ... else 0 end` branched on.

# else-if chains: the branches end with jumps to the common end.
word classify
    dup 0 < if drop -1
    elif dup 0 == if drop 0
    elif dup 10 < if drop 1
    else drop 2
    end
end noinline

# The odd numbers from n down to 1 (`continue` skips the even ones).
word count-odd
    0 swap                                  # count k
    begin
        dup 0 <= if drop break end
        dup 1 band 0 == if 1 - continue end
        swap 1 + swap 1 -
    again
end noinline

# The pairs (i, j), both below n, that add up to 7: loops in a loop with
# early exits.
word pairs-to-7
    let n in
        0 0                                 # count i
        begin
            dup n >= if drop break end
            0                               # count i j
            begin
                dup n >= if drop break end
                2dup + 7 == if drop swap 1 + swap break end
                1 +
            again
            1 +
        again
    end
end noinline

# A constant condition: the branch not taken goes, its jump then targets
# the next line.
word const-cond 10 1 < if 1 + else 2 + end end noinline

# Nothing to do when the test holds: `jle else; jmp end; else:` becomes
# `jg end`.
word empty-then dup 0 > if else 1 + end end noinline

# The inner `if`'s exit is the outer branch's jump to its end: the inner
# test jumps there directly.
word nested-else dup 0 > if dup 5 > if 1 + end else 2 + end end noinline

# `x 0 == if`: the comparison is `not`.
word is-zero 0 == if 1 else 0 end end noinline

# The word after `break` never runs, so it is not emitted.
word only-after-break 1000 + end noinline
word skip-rest for break only-after-break end end noinline

# Instructions that do nothing, in :asm bodies.
:asm nothing-asm {
    nop
    mov rax, rax
    lea rbx, [rbx]
    add qword [r12], 0
    imul rax, 1
} ;
word uses-asm nothing-asm 1 + end noinline

# A label nothing jumps to, right before another.
:asm labels-asm {
    mov rax, [r12]
    test rax, rax
    jz .skip
    inc rax
.unused:
.skip:
    mov [r12], rax
} ;
word uses-labels labels-asm end noinline

# A flag made by `if ... else 0 end` and branched on at once (a while
# condition and an if): each test branches out itself.
word count-in-range
    0 swap
    while dup 0 > and-if dup 100 < end do
        1 - swap 1 + swap
    end
    drop
end

word both-positive
    over 0 > and-if dup 0 > end if 1 else 0 end nip nip
end

word a argc 6 + end     # 7

# Short once the words after `break` are gone: its caller gets a copy.
word short-then-break begin 3 + break 5 * 7 - 9 bxor again end
word uses-short short-then-break 2 * end noinline

word main
    a classify puti cr
    a neg classify puti cr
    a 7 - classify puti cr
    a 5 + classify puti cr
    a count-odd puti cr
    a pairs-to-7 puti cr
    a is-zero puti cr
    a 7 - is-zero puti cr
    a 3 skip-rest puti cr
    a uses-asm puti cr
    a const-cond puti cr
    a empty-then puti cr
    a neg empty-then puti cr
    a nested-else puti cr
    a 5 - nested-else puti cr
    a neg nested-else puti cr
    a uses-labels puti cr
    a count-in-range puti cr
    a 200 + count-in-range puti cr
    a 3 both-positive puti cr
    a -3 both-positive puti cr
    a uses-short puti cr
    0
end
