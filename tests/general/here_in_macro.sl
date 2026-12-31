import stdlib.sl
import lang/short_circuit.sl

# `here` emitted by a macro: the place of the `here` token in the macro's
# text (its line and column; the file's name is left out).
macro wh `here` emit ;

# The text after its first ':'.
[*, addr:ptr | n:int] -> [*, addr:ptr | n:int]
word tail
    while dup 0 > and-if over u8@ ':' != end do 1 - swap 1 + swap end
    dup 0 > if 1 - swap 1 + swap end
end

word main wh tail puts cr 0 end
