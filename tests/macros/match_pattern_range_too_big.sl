import stdlib.sl

# A range with an end that does not fit in 64 bits.
macro m
  match
    [1..99999999999999999999] => `1` emit
  end
;
word main m a puti 0 end
