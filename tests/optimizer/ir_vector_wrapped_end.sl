import stdlib.sl
import lang/gvars.sl

# A loop over an array until a counter is a number, which it reaches past the
# largest one (in a word whose numbers wrap): done some elements at a time it
# ends there too.
const LAST 9223372036854775807

sized_global mem 256

[*, a:ptr, from:int | to:int] -> [*]
word fill-to
    let a i to in
        begin
            a i LAST - + 1 u8!
            1 i+!
            i to != not if break end
        again
    end
end noinline wrapping

[*, a:ptr, from:int | to:int] -> [*]
word add-to
    let a i to in
        begin
            a i LAST - 8 * + dup @ 1 + !
            1 i+!
            i to != not if break end
        again
    end
end noinline wrapping

# The bytes changed, and the memory cleared.
[*] -> [*]
word show
    0 256 for i in mem i + u8@ 0 != + end puti 32 putc
    mem 256 0 memset_bytes
end

word main
    12 for n in
        mem 128 + LAST 7 - LAST n 2 * + fill-to show
        mem 128 + LAST 3 - LAST n + add-to show
        cr
    end
    0
end wrapping
