import stdlib.sl

# A guard on the default clause.
macro m
  match
    [_] when 1 => `1` emit
  end
;
word main m a puti 0 end
