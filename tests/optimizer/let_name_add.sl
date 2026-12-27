# `V x+!` on a let local as one add in memory, where the local is in no
# register and not read again soon: as `x V + x!` is.
import stdlib.sl

word yes 1 end noinline

word by-number 5 let n in yes if 2001 n+! end n end end
word less-number 5 let n in yes if -2002 n+! end n end end
word by-one 5 let n in yes if 1 n+! end n end end
word by-local 5 7 let n m in yes if m n+! end n end end
word by-itself 5 let n in yes if n n+! end n end end
word far 5 let n in yes if 5000000000 n+! end n end end
word by-call 5 let n in yes n+! n end end

# (one of a block around: its address in a register)
word outer 5 let n in 7 let m in yes if m n+! end end n end end
word outer-number 5 let n in 7 let m in yes if 2006 n+! -2007 m+! end m end n + end end

# (left in a register: the value read again)
word read-again 5 let n in yes if 2004 n+! n puti end n end end

# (what V does to the local is done before the add)
word change let p in p p @ 100 + ! 1 end end noinline
word by-change 5 let n in &n change n+! n end end

word main
    by-number puti cr less-number puti cr by-one puti cr by-local puti cr
    by-itself puti cr far puti cr by-call puti cr outer puti cr
    outer-number puti cr read-again puti cr by-change puti cr
    0
end
