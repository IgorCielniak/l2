# Division and remainder by constants (computed without idiv: shifts for powers
# of two, a multiply by the reciprocal otherwise) agree with idiv's truncation.
import stdlib.sl
word t
    dup 10 / puti cr dup 10 % puti cr dup 7 / puti cr dup 7 % puti cr dup -3 / puti cr dup -3 % puti cr
    dup 8 / puti cr dup 8 % puti cr dup -16 / puti cr dup -16 % puti cr dup 1 / puti cr dup 1 % puti cr
    dup 1000000007 % puti cr drop
end
# A call the compiler cannot see through, so the divisions run.
word one 1 end noinline
word main one 1234566 + t one -98766 - t one 9223372036854775806 + t one -9223372036854775807 - t 0 end wrapping
