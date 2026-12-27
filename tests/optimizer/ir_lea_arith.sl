import stdlib.sl

# Products by 2, 3, 4, 5, 8 and 9 in the SSA form (-O3) are lea, and with
# a constant added after them one lea (x + x*2 + k); others take two steps
# (ir_mul_steps.sl) or imul.

[* | int] -> [* | y:int]
word mul_add
    dup 3 * 7 + over 5 * -2 + + over 9 * 1000 + + over 2 * 1 + + over 7 * 3 + +
    over 4 * 11 + + swap 8 * -9 + +
end noinline
wrapping

# a shift into another register
[* | int] -> [*, y:int | z:int]
word shifts dup 1 shl over 3 shl + swap 2 shl end noinline

# the product read twice: its own lea, the add another instruction
[* | int] -> [*, y:int | z:int]
word shared 3 * dup 4 + end noinline

word main
    5 mul_add puti 32 putc -5 mul_add puti 32 putc 0 mul_add puti cr
    9223372036854775807 mul_add puti cr
    6 shared puti 32 putc puti cr
    5 shifts puti 32 putc puti cr
    0
end
