#!/usr/bin/env python3
"""Randomized check of l2c's -O3 SSA form: random words of plain stack code
(shuffles, arithmetic, comparisons, constant shifts and divisions (some
where branches tell the dividend's sign, or that of the value a loop
passes round; the same on two ways of three), pick,
memory (a global's cell, a block's cells and bytes at offsets known and
not), the return stack (rswap too), `with` locals, if/else (tests inside tests of
the same value), for, while and begin loops, small words inlined into
them, for loops whose last values have a closed form, fills of the
block's cells and bytes and copies within it) print the same and exit the same
built with -O3 as without any optimization (--no-peephole), and most of
them do go through the SSA form (--ir-report), checked by l2c as built and
after its passes (L2_IR_VERIFY).  Some helpers are not inlined: the words
call them with the stacks written back to memory, or in registers; every
program also has words that take the top cell of their caller's return
stack (one pushed for them, a value left in its place), an :asm word
that is a call (it changes rbx and r14), one put in place that changes
registers without naming them, two put in
place that keep to their cells (their arguments written, the values
below them kept in registers), three put in place on registers (their
arguments loaded first, their results written last), a C function
(labs) and a word calling it, words that recurse, and one of two values in
and two out.  Words call a word through its address (`call`: its effect
not known to the SSA form), pick and rpick at a depth it does not know,
call a variadic C function (snprintf), shift by counts not known, run
loops that leave a cell each round, jump to a word (`jmp`), leave a cell
on the return stack for their caller and take one of their caller's,
match on strings (one longer than 256 bytes) and with guards of control
flow, and pass a local's address to a word or store a byte of a local.

    python3 tools/test_ir.py                  # 150 programs, seed 1
    python3 tools/test_ir.py -n 1000 --seed 7 -v
    L2C=path/to/l2c python3 tools/test_ir.py -n 200   # another build of l2c
"""

from __future__ import annotations

import argparse
import os
import random
import subprocess
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
L2C = Path(os.environ.get("L2C", str(ROOT / "build" / "l2c"))).resolve()

BINARY = ["+", "-", "*", "band", "bor", "bxor", "==", "!=", "<", ">", "<=", ">=", "min", "max"]
UNARY = ["neg", "bnot", "inc", "dec", "not", "abs"]
SHUFFLE = [("dup", 1, 1), ("drop", 1, -1), ("swap", 2, 0), ("over", 2, 1), ("rot", 3, 0), ("-rot", 3, 0),
           ("nip", 2, -1), ("tuck", 2, 1), ("2dup", 2, 2), ("2drop", 2, -2), ("2swap", 4, 0), ("2over", 4, 2)]
CONSTANTS = [0, 1, 2, 3, 7, -1, -5, 13, 100, 2 ** 31, -(2 ** 33), 255, 2 ** 62]
COMPARE = ["<", ">", "<=", ">=", "==", "!=", "u<", "u>", "u<=", "u>="]


IN_PR = False     # making pr's own code (which does not call pr)


def gen_block(rng: random.Random, depth: int, size: int, nest: int, cells: int, helpers: int) -> str:
    """Words that leave the stack `depth` deep (it starts `depth` deep)."""
    out = []
    d = depth
    for _ in range(size):
        extra = rng.random()
        if extra < 0.08 and d >= 2:
            r = rng.random()
            if r < 0.15:
                # a call through a word's address (its effect not known to the SSA form)
                out.append("&dsub call")
                d -= 1
            elif r < 0.3:
                # pick at a depth the SSA form does not know
                out.append(f"zero @ {rng.randrange(min(d, 6))} + pick")
                d += 1
            elif r < 0.42:
                # a variadic C function: the length snprintf would write
                out.append('0 0 "%ld:%ld" drop 4 pick 4 pick 2 snprintf nip nip')
                d -= 1
            elif r < 0.56:
                # a shift by a count not known
                out.append(f"over 63 band {rng.choice(['shl', 'shr', 'sar'])}")
            elif r < 0.68 and IN_PR is False:
                # a loop that leaves a cell each round (depths that differ where it joins)
                n = rng.randint(0, 3)
                out.append(f"0 {n} for r@ 3 * end" + " +" * n)
                d += 1
            elif r < 0.78:
                # a word ending in a jump to another
                out.append("tj")
                d -= 1
            elif r < 0.9:
                # rpick at a depth not known
                out.append(">r >r zero @ 1 + rpick r> r>")
                d += 1
            else:
                # a word leaving a cell on the return stack, one taking it back
                out.append(f"{rng.choice(CONSTANTS[:8])} rl rt +")
            continue
        if extra < 0.07 and d >= 1 and nest < 2:
            # a runtime match on a string
            s1, s2 = rng.sample(["ab", "xyz", "q", "a longer string!", "exactly8", "L" * 300], 2)
            arms = [gen_block(rng, d, rng.randint(1, 3), nest + 1, cells, helpers) for _ in range(3)]
            out.append(f'dup 1 band if "{s1}" else "{s2}" end match ["{s1}"] => {arms[0]} '
                       f'["{s2}" | "zz"] => {arms[1]} [_] => {arms[2]} end')
            continue
        choice = rng.random()
        if choice < 0.16 or d < 1:
            out.append(str(rng.choice(CONSTANTS)))
            d += 1
        elif choice < 0.34 and d >= 2:
            out.append(rng.choice(BINARY))
            d -= 1
        elif choice < 0.40:
            out.append(rng.choice(UNARY))
        elif choice < 0.44 and d >= 1:
            out.append(f"{rng.randint(0, 70)} {rng.choice(['shl', 'shr', 'sar'])}")
        elif choice < 0.48 and d >= 1:
            out.append(f"{rng.choice([3, -7, 1, 10, 8, -16, 1000000007, -1, 2, 64])} {rng.choice(['/', '%'])}")
        elif choice < 0.52 and d >= 1:
            k = rng.randrange(min(d, 6))
            out.append(f"{k} pick")
            d += 1
        elif choice < 0.64:
            name, need, delta = rng.choice(SHUFFLE)
            if d >= need and d + delta >= 1:
                out.append(name)
                d += delta
        elif choice < 0.72 and cells:
            cell = rng.randrange(cells)
            r = rng.random()
            if r < 0.4:
                out.append(f"v{cell} @")
                d += 1
            elif r < 0.6 and d >= 1 and nest < 2:
                # a local's address kept on the stack across a test or a loop
                if rng.random() < 0.5:
                    out.append(f"v{cell} over 0 {rng.choice(COMPARE[:4])} if 7 else v{cell} @ 1 + end !")
                else:
                    out.append(f"v{cell} 0 {rng.randint(0, 3)} for r@ + end !")
            elif r < 0.68:
                # a local's address used as a value: passed to a word, a byte of it stored
                if rng.random() < 0.5:
                    out.append(f"v{cell} bumpp v{cell} @")
                else:
                    out.append(f"v{cell} {rng.choice(CONSTANTS[:8])} c! v{cell} @")
                d += 1
            elif d >= 1:
                out.append(f"v{cell} swap !")
                d -= 1
        elif choice < 0.75:
            r = rng.random()
            if r < 0.25:
                # memory: a cell of the buffer the caller passes on the return stack's side
                out.append("buf @ 1 + buf swap !")
            elif r < 0.62:
                # the block's address kept: a cell read, another cell or a byte written (the same one at
                # times), the first read again
                o1 = 8 * rng.randrange(8)
                o2 = rng.choice([o1, o1 + rng.randrange(8), 8 * rng.randrange(8)])
                store = rng.choice(["!", "!", "c!"]) if o2 % 8 == 0 else "c!"
                out.append(f"mem @ dup {o1} + @ over {o2} + {rng.choice([300, -2, 7])} {store} swap {o1} + @ +")
                d += 1
            elif r < 0.68 and d >= 1:
                # a for loop walking the block's cells (or bytes) by its count: summed, or written
                n = rng.randint(0, 8)
                if rng.random() < 0.5:
                    out.append(f"{n} for mem @ r@ 1 - 8 * + @ + end" if rng.random() < 0.7
                               else f"{n} for mem @ r@ 1 - + c@ + end")
                else:
                    out.append(f"{n} for mem @ r@ 1 - 8 * + over ! end" if rng.random() < 0.7
                               else f"{n} for mem @ r@ 1 - + over c! end")
            elif r < 0.75:
                # a cell or a byte of the block main allocates: at a fixed offset or one from the stack
                if rng.random() < 0.7 or d < 1:
                    out.append(f"mem @ {8 * rng.randrange(8)} + @" if rng.random() < 0.75
                               else f"mem @ {rng.randrange(64)} + c@")
                    d += 1
                else:
                    out.append("7 band 8 * mem @ + @")
            elif d >= 1:
                if rng.random() < 0.7:
                    out.append(f"mem @ {8 * rng.randrange(8)} + swap !" if rng.random() < 0.75
                               else f"mem @ {rng.randrange(64)} + swap c!")
                    d -= 1
                elif d >= 2:
                    out.append("7 band 8 * mem @ + swap !")
                    d -= 2
        elif choice < 0.78 and d >= 1:
            # (the two cells swapped through the return stack, at times)
            r = rng.random()
            if d >= 2 and r < 0.3:
                out.append(">r >r rswap r> r>")
            elif r < 0.45:
                # a word called that swaps the value with the one pushed here
                out.append(f">r {rng.choice(CONSTANTS[:8])} {rng.choice(['pu', 'pu2'])} r> +")
            else:
                out.append(">r r@ r> +")
        elif choice < 0.82 and d >= 2:
            # a helper, the :asm word (on the stack), or two values in and out
            pick = rng.randrange(helpers + (1 if IN_PR else 2))
            if pick == helpers + 1:
                out.append("pr")
            elif rng.random() < 0.3:
                # :asm put in place that keeps to its cells: two values in, one out
                out.append("csub")
                d -= 1
            elif rng.random() < 0.3:
                # :asm put in place on registers: its arguments loaded first, its results written last
                r = rng.random()
                if r < 0.4 and d >= 3:
                    out.append("rmix")
                    d -= 1
                elif r < 0.8:
                    out.append("rret")
                else:
                    out.append("rnone")
                    d -= 2
            else:
                out.append("stk" if pick == helpers else f"h{pick}")
                d -= 1
        elif choice < 0.83 and d >= 1:
            # recursion (bounded), or an :asm word put in place: one value in and out
            out.append(rng.choice(["rec", "trec", "clob", "clob", "cab", "labs"]))
        elif choice < 0.835 and d >= 1:
            # :asm put in place that keeps to its cells: one value in, two out
            out.append("cdup2")
            d += 1
        elif choice < 0.85 and nest < 2 and d >= 1:
            # divisions by constants where branches tell the dividend's sign, or where
            # they tell that of the value passed round a loop (the next one, not this)
            div = f"{rng.choice([2, 4, 8, 3, 10, -4, 7])} {rng.choice(['/', '%'])}"
            test = f"{rng.choice([-3, -1, 0, 1, 4, 10])} {rng.choice(COMPARE)}"
            r = rng.random()
            if r < 0.15:
                # the same division on two ways of three (by -1 too: the least
                # number taking the third, where none is made)
                div = f"{rng.choice([-1, -1, 3, 10, -4])} {rng.choice(['/', '%'])}"
                # (a value the passes do not know: labs of the least number is itself)
                x = rng.choice(["-9223372036854775807 1 - labs", "-9223372036854775807 1 - labs", "5 labs", "-3"])
                out.append(f"{x} dup 0 > if dup {div} + else dup -5 > if dup {div} - end end +")
            elif r < 0.3:
                # a remainder, then the quotient of the same operands (here, on
                # a way below, or in a loop)
                k = rng.choice([3, 7, 10, 1000000007, -7, 6])
                r2 = rng.random()
                if r2 < 0.4:
                    out.append(f"dup {k} % swap {k} / +")
                elif r2 < 0.7:
                    out.append(f"dup {k} % over {test} if swap {k} / bxor else nip end")
                else:
                    out.append(f"0 swap {rng.randint(0, 4)} for dup {k} % rot + swap {k} / end +")
            elif r < 0.55:
                out.append(f"dup {test} if dup {div} + else dup {div} - end")
            else:
                step = rng.choice(["neg", "3 -", "1 +", "-3 *", "2 /", "5 swap -"])
                out.append(f"{rng.choice([-9, -1, 0, 1, 7, 22])} {rng.randint(0, 5)} for "
                           f"dup {step} dup {test} if over {div} >r rot r> + rot rot end nip end drop")
        elif choice < 0.87 and nest < 2 and d >= 1:
            inner = gen_block(rng, d - 1, rng.randint(1, 6), nest + 1, cells, helpers)
            if rng.random() < 0.3:
                out.append(f"if {inner} end")
            else:
                other = gen_block(rng, d - 1, rng.randint(1, 6), nest + 1, cells, helpers)
                out.append(f"if {inner} else {other} end")
            d -= 1
        elif choice < 0.91 and nest < 2 and d >= 1:
            body = gen_block(rng, d, rng.randint(1, 6), nest + 1, cells, helpers)
            out.append(f"{rng.randint(0, 4)} for {body} r@ + end")
        elif choice < 0.95 and nest < 2:
            body = gen_block(rng, d, rng.randint(1, 5), nest + 1, cells, helpers)
            shape = rng.randrange(4)
            if shape == 0:
                out.append(f"0 while dup {rng.randint(0, 3)} < do >r {body} r> 1 + end drop")
            elif shape == 1:
                out.append(f"0 begin 1 + dup {rng.randint(1, 3)} > if break end >r {body} r> again drop")
            elif shape == 2:
                # continue: the test at the head again, on a value made there
                out.append(f"0 begin 1 + dup {rng.randint(1, 4)} > if break end "
                           f"dup {rng.choice(['2 %', '3 band', '1 shr'])} if continue end >r {body} r> again drop")
            else:
                # a loop that runs while a flag is set (some ways clear it)
                out.append(f"1 0 begin over 0 == if break end 1 + dup {rng.randint(1, 3)} > if nip 0 swap end "
                           f">r >r {body} r> r> again 2drop")
        elif d >= 1 and nest < 2 and rng.random() < 0.12:
            # for loops whose last values have a closed form (sums of the count, of
            # invariants, of steps), the count from the stack (0 or more, 1 or more,
            # at least 3) or a constant; or a fill of the block's cells or bytes
            count = rng.choice(["dup 7 band", "dup 7 band 1 +", "dup 3 max 9 min", "dup 15 band 1 +",
                                str(rng.choice([1, 2, 5, 1000, 100003]))])
            if rng.random() < 0.25:
                # (the block is 8 cells)
                n = rng.choice(["dup 7 band", "dup 7 band 1 +", "dup 3 max 8 min", str(rng.randint(1, 8))])
                r = rng.random()
                if r < 0.2:
                    out.append(f"{n} for mem @ r@ 1 - 8 * + over ! end" if rng.random() < 0.7
                               else f"{n} for mem @ r@ 1 - + over c! end")
                elif r < 0.35:
                    # (the block's address read once, not again after each store)
                    out.append(f"mem @ {n} for dup r@ 1 - 8 * + 2 pick ! end drop" if rng.random() < 0.7
                               else f"mem @ {n} for dup r@ 1 - + 2 pick c! end drop")
                elif r < 0.6:
                    # a copy within the block going up (the ways overlapping too)
                    if rng.random() < 0.6:
                        src, dst = rng.randint(0, 4) * 8, rng.randint(0, 4) * 8
                        out.append(f"dup 3 band mem @ swap dup for over {dst} + over r@ - 8 * + "
                                   f"2 pick {src} + 2 pick r@ - 8 * + @ ! end 2drop")
                    else:
                        src, dst = rng.randint(0, 48), rng.randint(0, 48)
                        out.append(f"dup 15 band mem @ swap dup for over {dst} + over r@ - + "
                                   f"2 pick {src} + 2 pick r@ - + c@ c! end 2drop")
                else:
                    out.append(f"{n} for mem @ 64 + r@ 8 * - over ! end" if rng.random() < 0.7
                               else f"{n} for mem @ r@ + 7 + over c! end")
            else:
                steps = ["r@ +", "r@ 3 * +", "r@ -", "7 +", "r@ 2 shl -", "r@ 1 - +", "r@ -5 * + 3 -", "r@ r@ + -"]
                if rng.random() < 0.4:
                    # two values carried round: the second a running sum of the count
                    out.append(f"{count} 0 swap for {rng.choice(steps)} swap r@ + swap end +")
                else:
                    if d >= 2:
                        steps += ["over +", "over r@ * +", "over -"]
                    out.append(f"{count} for {rng.choice(steps)} end")
        elif d >= 1 and nest < 2 and rng.random() < 0.4:
            # tests of the top cell inside tests of it (some settled by the outer ones)
            outer = rng.choice([-1, 0, 1, 5, 9, 10, 24, -(2 ** 63)])
            near = rng.choice([outer, outer, max(outer - 1, -(2 ** 63)), outer + 1, rng.choice([-1, 0, 7, 24])])
            inner = f"dup {near} {rng.choice(COMPARE)} if {gen_block(rng, d, rng.randint(1, 3), nest + 1, cells, helpers)} end"
            other = gen_block(rng, d, rng.randint(1, 3), nest + 1, cells, helpers)
            if rng.random() < 0.5:
                inner = f"{inner} {other}"
            out.append(f"dup {outer} {rng.choice(COMPARE)} if {inner} else {other} end")
        elif d >= 1 and nest < 2 and rng.random() < 0.5:
            # a flag of `c1 if c2 else 0 end`, or of tests and-ed and or-ed,
            # branched on at once
            c = lambda: f"{rng.choice(CONSTANTS[:9])} {rng.choice(COMPARE)}"
            r = rng.random()
            if r < 0.25:
                out.append(f"dup 0 > if dup 50 < else 0 end if 1 + else 2 - end")
            elif r < 0.5:
                out.append(f"dup {c()} over {c()} {rng.choice(['and', 'or'])} if 1 + else 2 - end")
            elif r < 0.75:
                out.append(f"dup {c()} over {c()} {rng.choice(['and', 'or'])} over {c()} {rng.choice(['and', 'or'])}"
                           f" {rng.choice(['not ', '0 == ', ''])}if 3 * else 5 - end")
            else:
                # (a bound on the count either way: at most 100 rounds)
                bound = f"{rng.choice([0, 1, 2, 3, 7, 13, 100])} {rng.choice(['<', '<='])}"
                out.append(f"0 while dup 4 < over {bound} {rng.choice(['and', 'or'])} do 1 + end +")
        elif d >= 1 and nest < 2:
            # a runtime match on the top cell: values, a range, a guard, a default
            clauses = []
            for pattern in rng.sample(["[0]", "[1 | 2]", "[3..9]", "[-5..-1]", "[100]", "[*] when 7 >",
                                       "[*] when dup 0 < if drop 1 else 3 band 2 == end",
                                       "[*] when 0 swap 3 for over + end nip 20 >"], 3):
                clauses.append(f"{pattern} => {gen_block(rng, d - 1, rng.randint(1, 4), nest + 1, cells, helpers)}")
            if rng.random() < 0.7:
                clauses.append(f"[_] => {gen_block(rng, d - 1, rng.randint(1, 4), nest + 1, cells, helpers)}")
            else:
                clauses.append(f"[_] => {gen_block(rng, d - 1, 1, nest + 1, cells, helpers)}")
            out.append("match " + " ".join(clauses) + " end")
            d -= 1
    while d > depth:
        # (two cells for the binary words: none below the block's own)
        out.append(rng.choice(["+", "bxor", "drop", "nip", "-"]) if d >= 2 else "drop")
        d -= 1
    while d < depth:
        out.append("42")
        d += 1
    return " ".join(out)


# Words every program has: an :asm word that is a call (it returns in the
# middle) and changes rbx and r14, one put in place that changes registers
# it names and some it does not (syscall: rcx; a one-operand imul, cqo:
# rdx), a C function and a word that calls it, words that
# recurse (one through a tail call), and a word of two values in and two out.
FIXED = """#stk [*, a | b] -> [* | c]
:asm stk {
    mov rax, [r12]
    add r12, 8
    sub [r12], rax
    mov rbx, 7
    mov r14, 9
    ret
    mov qword [r12], 0
} ;

#clob [* | a] -> [* | b]
:asm clob {
    mov rax, 39
    syscall
    mov rax, [r12]
    mov rsi, rax
    xor rsi, 85
    imul rsi
    cqo
    mov [r12], rax
} ;

#csub [*, a | b] -> [* | c]
:asm csub {
    mov rax, [r12]
    add r12, 8
    sub [r12], rax
} ;

#cdup2 [* | a] -> [*, b | c]
:asm cdup2 {
    mov rax, [r12]
    lea rcx, [rax + 3]
    sub r12, 8
    mov [r12], rcx
} ;

#rmix [*, a, b | c] -> [*, x | y]
:asm rmix {
    mov rcx, [r12]
    mov rdx, [r12 + 8]
    mov rsi, [r12 + 16]
    mov [r12 + 16], rdx
    add r12, 8
    imul rcx, rdx
    sub rcx, rsi
    mov [r12], rcx
} ;

#rret [*, a | b] -> [*, c | d]
:asm rret {
    mov rax, [r12]
    mov rdx, [r12 + 8]
    cmp rax, rdx
    setl al
    movzx eax, al
    mov [r12], rax
} ;

#rnone [*, a | b] -> [*]
:asm rnone {
    mov rax, [r12]
    mov rcx, [r12 + 8]
    add r12, 16
    xor rax, rcx
} ;

extern long labs(long x)
extern int snprintf(char* buf, long size, const char* fmt, ...)

#dsub [*, a | b] -> [* | c]
word dsub - 3 + end noinline

#bumpp [* | p] -> [*]
word bumpp dup @ 5 + ! end noinline

#tj [*, a | b] -> [* | c]
word tj &dsub jmp end noinline

# a cell left on the return stack, and taken back
#rl [* | x] -> [*]
word rl >r end noinline

#rt [*] -> [* | x]
word rt r> end noinline

#cab [* | a] -> [* | b]
word cab labs 3 + end noinline

#rec [* | n] -> [* | m]
word rec 255 band dup 0 > if 1 - rec 3 + else drop 7 end end

#trec [* | n] -> [* | m]
word trec 255 band dup 0 > if 1 - trec else drop 5 end end

# the caller's top return stack cell taken, the value left there in its
# place (not one the SSA form builds: called on the stack), and a word
# calling it
#pu [* | x] -> [* | y]
word pu r> swap >r end noinline

#pu2 [* | x] -> [* | y]
word pu2 pu 1 + end noinline
"""


def gen_program(rng: random.Random) -> str:
    cells = rng.randint(0, 3)
    helpers = rng.randint(0, 2)
    lines = ["import stdlib.sl", "import gvars.sl", "", "global buf", "global mem", "global zero", "", FIXED]
    global IN_PR
    IN_PR = True
    lines += ["#pr [*, a | b] -> [*, c | d]", f"word pr {gen_block(rng, 2, rng.randint(2, 8), 1, 0, 0)} end noinline", ""]
    IN_PR = False
    for h in range(helpers):
        # two values in, one out: a small word the SSA form inlines, or
        # (noinline, its effect in a comment) calls; it may call the
        # helpers before it
        called = rng.random() < 0.5
        lines += [f"#h{h} [*, a | b] -> [* | c]",
                  f"word h{h} {gen_block(rng, 2, rng.randint(2, 8), 1, 0, h)} {rng.choice(['+', '-', 'bxor', '*'])} end"
                  + (" noinline" if called else ""), ""]
    names = " ".join(f"v{i}" for i in range(cells))
    # body takes three values from main's stack, and `cells` more for its locals
    block = gen_block(rng, 3, rng.randint(10, 40), 0, cells, helpers)
    if cells:
        lines += [f"word body with {names} in {block} end end", ""]
    else:
        lines += [f"word body {block} end", ""]
    inits = " ".join(str(rng.randint(-9, 9)) for _ in range(cells))
    lines += ["word main", "    mem 64 alloc !",
              "    0 8 for mem @ over 8 * + over 3 * 1 - ! 1 + end drop",
              f"    11 22 33 {inits} body", "    puti cr puti cr puti cr buf @ puti cr",
              "    0 8 for mem @ over 8 * + @ puti 32 putc 1 + end drop cr", "    0", "end"]
    return "\n".join(lines) + "\n"


def build_and_run(source: Path, exe: Path, flags: list) -> tuple:
    # L2_IR_VERIFY: l2c checks the form as built and after its passes
    env = dict(os.environ, L2_IR_VERIFY="1")
    build = subprocess.run([str(L2C), str(source), "-o", str(exe), "--no-cache", "-l", "libc.so.6", *flags],
                           capture_output=True, text=True, cwd=ROOT, env=env)
    if build.returncode != 0:
        return ("build failed", build.stderr[-2000:]), build.stderr
    try:
        proc = subprocess.run([str(exe)], capture_output=True, text=True, timeout=20)
    except subprocess.TimeoutExpired:
        return ("timeout", ""), build.stderr
    return (proc.returncode, proc.stdout), build.stderr


def check(count: int, seed: int) -> tuple:
    """(failures, programs whose body went through the SSA form)."""
    failures = []
    compiled = 0
    with tempfile.TemporaryDirectory(prefix="l2-ir-") as tmp:
        tmpdir = Path(tmp)

        # (made here, in order: the generator is not shared between threads)
        texts = [gen_program(random.Random(seed * 100003 + i)) for i in range(count)]

        def one(i: int) -> tuple:
            text = texts[i]
            source = tmpdir / f"p{i}.sl"
            source.write_text(text)
            plain, _ = build_and_run(source, tmpdir / f"p{i}_plain", ["--no-peephole"])
            fast, report = build_and_run(source, tmpdir / f"p{i}_o3", ["-O3", "--ir-report"])
            return i, text, plain, fast, "[ir] body: compiled" in report

        with ThreadPoolExecutor() as pool:
            for i, text, plain, fast, took in pool.map(one, range(count)):
                compiled += took
                # (a program neither build takes, or one that crashes, is a
                # failure too: the generator writes valid programs)
                if plain != fast or plain[0] in ("build failed", "timeout") or (isinstance(plain[0], int) and plain[0] < 0):
                    failures.append((i, text, plain, fast))
    return failures, compiled


@unittest.skipUnless(L2C.exists(), "build/l2c is not built")
class IrTests(unittest.TestCase):
    def test_random_words(self) -> None:
        count = 150
        failures, compiled = check(count, 1)
        self.assertEqual([], [(i, text, plain, fast) for i, text, plain, fast in failures[:2]])
        self.assertGreater(compiled, count * 3 // 4, "most bodies go through the SSA form")


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("-n", type=int, default=0)
    parser.add_argument("--seed", type=int, default=1)
    parser.add_argument("-v", action="store_true", help="print the failing programs")
    args, rest = parser.parse_known_args()
    if not args.n:
        unittest.main(argv=[sys.argv[0], *rest])
        return 0
    failures, compiled = check(args.n, args.seed)
    print(f"{args.n} programs, {compiled} through the SSA form, {len(failures)} differ")
    for i, text, plain, fast in failures[:5]:
        print(f"--- program {i}: plain {plain!r}\n    -O3 {fast!r}")
        if args.v:
            print(text)
    return 1 if failures else 0


if __name__ == "__main__":
    sys.exit(main())
