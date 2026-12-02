import stdlib.sl

# List literals in the SSA form (-O3): `[ ... ]` (mmap'd: the count, then
# the values pushed since `[`, the first pushed first) and `{ ... }` (static
# storage set each time it runs), as the words without it build them.

#nth [*, list | i] -> [* | v]
word nth 8 * 8 + + @ end

#show [* | list] -> [*]
word show
    dup @ 0 swap for over over 1 + 8 * + @ puti 32 putc 1 + end 2drop cr
end

#lfree [* | list] -> [*]
word lfree dup @ 1 + 8 * free end

#squares [* | x] -> [* | list]
word squares dup dup * over 1 + dup * rot 2 + dup * [ 2 pick 2 pick 2 pick ] nip nip nip end noinline

# values from below `[`: the cell dropped is written again by what follows
#below [*, a | b] -> [*, a, c | list]
word below [ drop 7 8 ] end noinline

# a list inside a list
#nested [* | x] -> [* | list]
word nested [ dup [ over 1 + over 2 + ] ] nip end noinline

# a static list set each time it runs (the cell changed is set again)
#counter [* | x] -> [* | v]
word counter { 5 6 } dup 8 + @ over 16 + @ + swap 8 + rot over @ + ! end

#twice [* | x] -> [* | v]
word twice dup counter swap counter + end noinline

word main
    3 squares dup show lfree
    1 2 below dup show lfree puti 32 putc puti cr
    10 nested dup 8 + @ puti 32 putc dup 16 + @ dup show lfree lfree
    { 1 2 3 } dup show drop
    4 twice puti 32 putc 0 twice puti cr
    {}:3 dup show drop
    0
end
