# The stack checks read a compile-time word's literals as a runtime word's:
# a branch on a constant takes its one way, and a syscall's literal count
# says how many arguments it takes, so neither word below is warned about
# (l2s logged a compile-time word's integers as 0: its constant branch took
# the other way, and its syscall took no arguments).
import stdlib.sl

#literal [* | n] -> [*]
# n put in the program where the immediate word calling it stands.
word literal
    ct-parser-current swap int>string token-with-lexeme
    list-new swap list-append ct-parser-inject
end compile-only

#ONE-WAY [*] -> [*]
# A branch on a constant: its other way leaves another depth.
word ONE-WAY 1 if 5 else 6 7 end literal end
immediate compile-only

#PID-SIGN [*] -> [*]
# getpid with a literal count of no arguments, then kill with two.
word PID-SIGN
    0 39 syscall 0 2 62 syscall 0 == if 1 else 0 end literal
end
immediate compile-only

word main ONE-WAY puti cr PID-SIGN puti cr 0 end
