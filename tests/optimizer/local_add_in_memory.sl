# `x V + x!` and `x V - x!` as one add or sub in memory, as `&x V +!` is,
# where the local is in no register and not read again soon: in a word
# without a loop.
import stdlib.sl

word yes 1 end noinline

word by-number 5 let n in yes if n 1001 + n! end n end end
word less-number 5 let n in yes if n 1002 - n! end n end end
word by-local 5 7 let n m in yes if n m + n! end n end end
word less-local 5 7 let n m in yes if n m - n! end n end end
word by-code 5 7 let n m in yes if n m 8 * 1003 + + n! end n end end
word by-itself 5 let n in yes if n n + n! end n end end
word by-shift 5 7 let n m in yes if n 1 m shl + n! end n end end
word by-pointer 5 16 alloc let n p in p 9 ! yes if n p @ - n! end p 16 free n end end
word lowest 5 let n in yes if n -2147483648 - n! end n end end
word far 5 let n in yes if n 5000000000 + n! end n end end
word by-one 5 let n in yes if n 1 + n! end n end end
word less-one 5 let n in yes if n 1 - n! end n end end

# (one of a block around: its address in a register)
word outer 5 let n in 7 let m in yes if n m + n! end end n end end
word outer-number 5 let n in 7 let m in 8 let k in yes if n 1006 + n! m 1007 - m! n m + k! end k end end n + end end
word outer-set 5 let n in 7 let m in yes if 1008 n! end m end n + end end

# (left as it is: the value read again, one it is not the first part of, one
# a call may change)
word read-again 5 let n in yes if n 1004 + n! n puti end n end end
word turned 5 7 let n m in yes if m n 1005 - - n! end n end end
word change let p in p p @ 100 + ! 1 end end noinline
word by-call 5 let n in yes if n &n change + n! end n end end

word main
    by-number puti cr less-number puti cr by-local puti cr less-local puti cr
    by-code puti cr by-itself puti cr by-shift puti cr by-pointer puti cr
    lowest puti cr far puti cr read-again puti cr turned puti cr
    by-call puti cr outer puti cr
    by-one puti cr less-one puti cr outer-number puti cr outer-set puti cr
    0
end
