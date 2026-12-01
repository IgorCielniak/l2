import stdlib.sl

# pick with a constant depth: a copy of a value the stack cache holds, or a
# reference to a cell of the stack below it.  The arguments come from the
# caller, in memory; some words go on to consume the picked cell, which a
# later write-back must read before it overwrites it.

word show4 >r >r >r puti 32 putc r> puti 32 putc r> puti 32 putc r> puti cr end

# Cached: the values are pushed here.
word cached 1 2 3 4 5 3 pick end noinline

# The cells below: a b c d -> a b c d a b
word deep 3 pick 3 pick end noinline

# The picked cell consumed: a b c -> c a
word consumed 2 pick rot drop rot drop end noinline

# Picked, then the cells it came from dropped and pushed over.
word shadowed 2 pick nip nip nip 10 20 + + end noinline

# A depth known only at run time goes through the word itself.
word runtime_depth pick end noinline

# In a loop: the counter and the top in registers.
word loop_sum 0 5 for 2 pick + end nip nip end noinline

word main
    cached puti cr 2drop 2drop drop
    1 2 3 4 deep show4 puti 32 putc puti cr
    7 8 9 consumed puti 32 putc puti cr
    5 6 7 shadowed puti cr
    11 22 33 2 runtime_depth puti cr 2drop drop
    100 3 loop_sum puti cr
    0
end
