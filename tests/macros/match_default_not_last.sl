import stdlib.sl

# A clause after the default one.
macro m
  match
    [_] => `1` emit [a] => `2` emit
  end
;
word main m a puti 0 end
