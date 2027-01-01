# Without the stdlib, @ (as !, and, or, band, bor, shl, shr, neg, abs,
# min, max) is no word in compile-time code: it is not read as memory.
macro peek () 1 @ ;
word main peek 0 end
