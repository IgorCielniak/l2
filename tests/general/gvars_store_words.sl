import stdlib.sl
import lang/gvars.sl

# A global's store words: NAME! stores the top of the stack in it and
# NAME+! adds the top of the stack to it, for `global` and `sized_global`
# (their first 8 bytes) and for names an assembler label cannot hold;
# its neighbours are left as they were.

global before
global counter
global after
global line-no
global café
sized_global buf 24

[* | n:int] -> [*]
word bump counter+! end

[*] -> [* | n:int]
word total counter @ line-no @ + end

word main
  -1 before! -1 after!
  5 counter!
  counter @ puti cr
  3 bump 4 bump
  counter @ puti cr
  -20 counter+!
  counter @ puti cr
  before @ puti 32 putc after @ puti cr
  0 counter!
  counter @ puti cr
  7 line-no! 1 line-no+! 1 line-no+!
  line-no @ puti cr
  2 café! 40 café+!
  café @ puti cr
  buf 8 + 77 ! buf 16 + 88 !
  0x7fffffffffffffff buf! 1 buf+!
  buf @ puti cr
  buf 8 + @ puti 32 putc buf 16 + @ puti cr
  9 counter! total puti cr
  # NAME-! subtracts, a variable value and a literal
  4 counter-! counter @ puti cr
  2 line-no @ 1 - line-no-! line-no @ puti cr drop
  1 café-! café @ puti cr
  7 buf! 9 buf-! buf @ puti 32 putc buf 8 + @ puti cr
  0
end
