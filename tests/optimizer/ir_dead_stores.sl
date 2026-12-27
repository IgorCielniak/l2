import stdlib.sl

# A store a later store in its block writes over, nothing that may read
# the memory between, is dropped in the SSA form (-O3): a node's field set
# to 0 then to its value; kept when a load of the same cell, a load
# through another pointer (may be the same memory), or a call is between;
# a byte then a cell (different widths: both kept).

#node [*, p | v] -> [* | p]
word node
    over 0 ! over 8 + 0 ! over 16 + 0 !
    over 16 + swap !
    dup 8 + 7 !
end noinline

#read_between [* | p] -> [* | v]
word read_between dup 5 ! dup @ swap dup 6 ! @ + end noinline

#other [*, p | q] -> [* | v]
word other over 1 ! dup @ swap 2 ! drop @ end noinline

#noop [*] -> [*]
word noop end noinline

#called [* | p] -> [* | v]
word called dup 3 ! noop dup 4 ! @ end noinline

#widths [* | p] -> [* | v]
word widths dup 300 u8! dup 1234567 ! dup 9 u8! @ end noinline

word main
    32 alloc
    dup 42 node dup @ puti 32 putc dup 8 + @ puti 32 putc dup 16 + @ puti cr
    dup read_between puti 32 putc dup @ puti cr
    dup dup other puti 32 putc dup dup 8 + other puti 32 putc dup @ puti cr
    dup called puti 32 putc dup widths puti cr
    32 free
    0
end
