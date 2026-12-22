import stdlib.sl

# A match whose range is every cell, from the least to the greatest: each
# value fits it (its width, past what a signed cell holds, wraps).
word f
  match
    [5] => 3 puti
    [-9223372036854775808..9223372036854775807] => 1 puti
  end
  cr
end

word main 5 f 0 f -9223372036854775807 1 - f 9223372036854775807 f 0 end
