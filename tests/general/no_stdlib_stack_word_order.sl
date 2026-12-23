# Without the stdlib, the stack words exist only for compile-time code:
# a use of one the peephole leaves is the error where it comes, before an
# unknown word after it (--emit-ir too).
word main 1 nip nosuchq 0 end
