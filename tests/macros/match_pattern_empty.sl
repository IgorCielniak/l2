import stdlib.sl

# An empty pattern.
macro m
  match
    [] => `1` emit
  end
;
word main m a puti 0 end
