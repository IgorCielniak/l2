# Without the stdlib, the stack words exist only for compile-time code: a
# pointer to one is a compile-only word's, as a call of one is.  (nosuchq:
# eval's session has the stdlib's drop.)
word main &drop nosuchq 0 end
