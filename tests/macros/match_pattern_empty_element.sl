import stdlib.sl

# An empty element in a pattern.
macro m
  match
    [a, , b] => `1` emit
  end
;
word main m a puti 0 end
