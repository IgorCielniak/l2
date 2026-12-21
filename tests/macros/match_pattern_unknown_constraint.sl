import stdlib.sl

# A capture with an unknown constraint.
macro m
  match
    [$x:foo] => `1` emit
  end
;
word main m a puti 0 end
