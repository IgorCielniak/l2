# Without the stdlib, band is no word (only compile-time code has one): an
# unknown word, as + is, not a compile-only one.  (nosuchq: eval's session
# has the stdlib's band.)
word main 1 2 band nosuchq 0 end
