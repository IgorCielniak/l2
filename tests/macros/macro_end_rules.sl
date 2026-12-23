import stdlib.sl

# The ends of a code macro's if and else blocks as l2c's parser matches
# them: an end more closes the chain's ifs one by one, an end fewer closes
# the if blocks open inside the one it closes.
macro m1
  0 if `1` else 0 if `2` else `3` end end emit
;
macro m2
  0 if `4` elif 0 if `5` else `6` end emit
;
macro m3
  1 if 1 if `7` emit end end
;
macro m4
  3 for 0 if `8` else 1 if `9` else `10` end end end emit emit emit
;
word main m1 puti cr m2 puti cr m3 puti cr m4 + + puti cr 0 end
