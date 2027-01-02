import stdlib.sl
import lang/gvars.sl

# A global read again with no write between is read once in the SSA form (-O3); one that
# may have been written is read again.

global g:int
global h:int
sized_global room 64

[* | n:int] -> [*]
word put-it g! end noinline

[*] -> [* | r:int]
word three g@ g@ 10 * + g@ 100 * + end noinline

[*] -> [* | r:int]
word behind-if g@ 0 > if g@ 2 * else g@ 3 * end end noinline

# by an address that may be the global's
[*, p:ptr | n:int] -> [* | r:int]
word by-address let p n in g@ p n ! g@ + end end noinline

# by a word called
[* | n:int] -> [* | r:int]
word by-call let n in g@ n put-it g@ + end end noinline

# another global written: the first is what it was
[* | n:int] -> [* | r:int]
word other let n in g@ n h! g@ + h@ + end end noinline

# at a place behind the name
[* | n:int] -> [* | r:int]
word parts let n in room 8 + @ room 16 + n ! room 8 + @ + room 16 + @ + room 8 + n ! room 8 + @ + end end noinline

# in a loop that changes it
[* | n:int] -> [* | r:int]
word counted let n in 0 let s in while g@ n < do g@ s+! 1 g+! end s end end end noinline

word main
    7 g! three puti cr behind-if puti cr -7 g! behind-if puti cr
    5 g! g 6 by-address puti cr h 9 by-address puti cr g 1 by-address puti cr
    3 by-call puti cr 4 other puti cr
    room 8 + 10 ! 20 parts puti cr
    0 g! 5 counted puti cr
    0
end
