import stdlib.sl

# A match whose pattern has no => after it.
macro m
  match
    [a] `1` emit
  end
;
word main m a puti 0 end
