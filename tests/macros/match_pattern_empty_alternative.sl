import stdlib.sl

# An empty alternative in a pattern.
macro m
  match
    [a | ] => `1` emit
  end
;
word main m a puti 0 end
