import stdlib.sl
import debug.sl

# frdump prints the n cells asked for (it printed three for n below 3,
# repeating some, and read above the return stack for 0); realloc copies as
# many bytes as both blocks have (shrinking, it wrote past the new block).

word main
    11 >r 22 >r 33 >r
    3 frdump 1 frdump 0 frdump
    rdrop rdrop rdrop
    16 alloc dup 5 ! dup 8 + 6 !
    16 8 realloc dup @ puti cr 8 free
    8 alloc dup 7 !
    8 16 realloc dup @ puti cr dup 8 + @ puti cr 16 free
    0
end
