import stdlib.sl

# rswap (the top two cells of the return stack swapped) under -O3: of
# values the word pushed there, the two values swapped where the SSA form
# keeps them (no cells written back around it); of the caller's cells,
# the code itself, and the word not a register body (its callers keep
# their return stack cells in registers), nor one calling it, or another
# word reaching past its cells, with fewer cells of its own there.

# the value looked for and a count kept on the return stack, swapped to
# reach each
[*, a:ptr, n:int | int] -> [* | c:any]
word count_matches
    >r 0 >r
    while dup 0 > do
        1 - 2dup 8 * + @ rswap r@ == rswap if r> 1 + >r end
    end
    2drop r> rdrop
end noinline

# swapped twice in a row, and in a loop with an odd count
[*, a:int | b:int] -> [*, c:any | d:any]
word twice
    >r >r rswap rswap r> r> 3 for >r >r rswap r> r> end
end noinline

# the caller's cells swapped
[*] -> [*]  R: [*, a | b] -> [*, b | a]
word swap_callers rswap end noinline

[*, a:int | b:int] -> [*, c:any | d:any]
word outer >r >r swap_callers r> r> end noinline

[*] -> [*]  R: [*, a | b] -> [*, b | a]
word through swap_callers end noinline

[*, a:int | b:int] -> [*, c:any | d:any]
word outer2 >r >r through r> r> end noinline

# the caller's top cell taken, the value left there in its place
[* | int] -> [* | y:any]  R: [* | y:any] -> [* | any]
word pop_under r> swap >r end noinline

[* | a:int] -> [*, b:any | c:any]
word outer3 7 >r pop_under r> end noinline

word main
    40 alloc
    dup 0 + 7 ! dup 8 + 3 ! dup 16 + 7 ! dup 24 + 7 ! dup 32 + 1 !
    dup 5 7 count_matches puti 32 putc dup 5 3 count_matches puti 32 putc dup 0 7 count_matches puti cr
    40 free
    1 2 twice puti 32 putc puti cr
    1 2 outer puti 32 putc puti cr
    1 2 outer2 puti 32 putc puti 32 putc 9 outer3 puti 32 putc puti cr
    0
end
