import stdlib.sl
import except.sl

# -O3: a word calling one that returns twice (try's _try_save) is
# compiled on the stack: the call writes the stacks and reads them again
# after, as its second return (a throw) leaves them; the code after it
# reads nothing made before it but constants, else the word is not
# compiled (a value in a register or a slot is not put back); one inside
# a `with` block is not either.

#risky [* | x] -> [* | y]
# x * 10, or throws -22 when x is 0 or less.
word risky dup 0 <= if drop -22 throw end 10 * end noinline

#safe [*, a | x] -> [*, a | y]
# risky's x, or the error plus 100 (a, below, kept as it was).
word safe try risky catch nip 100 + end end noinline

#twice [* | x] -> [* | y]
# Two tries one after the other, the second's catch rethrowing nothing.
word twice
    try risky catch nip 1000 + end
    try 3 - risky catch nip 2000 + end
end noinline

#loops [* | n] -> [* | caught]
# A try in a loop: the counter (r@) read after it (not compiled).
word loops
    0 swap for try r@ 2 % 0 == if 5 throw end catch drop 1 + end end
end noinline

#cleaned [* | x] -> [* | y]
# try ... finally: the finally part runs either way, the error rethrown.
word cleaned try try risky finally 1 + end catch nip 7 + end end noinline

#main [*] -> [* | code]
word main
    1 5 safe puti 32 putc puti cr
    1 0 safe puti 32 putc puti cr
    1 -4 safe puti 32 putc puti cr
    5 twice puti cr 0 twice puti cr 1 twice puti cr
    6 loops puti cr
    4 cleaned puti cr -1 cleaned puti cr
    0
end
