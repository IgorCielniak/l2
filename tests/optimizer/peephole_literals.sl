import stdlib.sl

# One word per peephole rule of a literal and a word, and for the removal
# of code after a jump; the .asm.golden file pins what each compiles to
# (see peephole_words.sl).

word l-lit-dup 5 dup + + end noinline
word l-lit-drop 5 drop end noinline
word l-lit-lit-2drop 5 6 2drop end noinline
word l-lit-lit-swap 5 6 swap - - end noinline
word l-0-+ 0 + end noinline
word l-0-- 0 - end noinline
word l-1-* 1 * end noinline
word l-1-/ 1 / end noinline
word l-0-* 0 * end noinline
word l--1-* -1 * end noinline
word l-0-band 0 band end noinline
word l--1-band -1 band end noinline
word l--1-bor -1 bor end noinline
word l-0-bor 0 bor end noinline
word l-0-bxor 0 bxor end noinline
word l-1-% 1 % end noinline
word l-0-== 0 == end noinline
word l-0-shl 0 shl end noinline
word l-0-shr 0 shr end noinline
word l-0-sar 0 sar end noinline
word l-1-+ 1 + end noinline
word l--1-+ -1 + end noinline
word l-1-- 1 - end noinline
word l--1-- -1 - end noinline
word l-2^n-* 8 * end noinline
# `break` jumps out of the loop: the `1 +` after it never runs.
word l-dead-after-jump for break 1 + end end noinline

word a argc 6 + end     # 7
word show puti 32 putc end

word main
    a l-lit-dup show
    a l-lit-drop show
    a l-lit-lit-2drop show
    a l-lit-lit-swap show
    cr
    a l-0-+ show
    a l-0-- show
    a l-1-* show
    a l-1-/ show
    a l-0-* show
    a l--1-* show
    a l-0-band show
    a l--1-band show
    a l--1-bor show
    a l-0-bor show
    a l-0-bxor show
    a l-1-% show
    a l-0-== show
    cr
    a l-0-shl show
    a l-0-shr show
    a l-0-sar show
    a l-1-+ show
    a l--1-+ show
    a l-1-- show
    a l--1-- show
    a l-2^n-* show
    a 3 l-dead-after-jump show
    cr
    0
end
