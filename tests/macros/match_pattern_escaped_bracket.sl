import stdlib.sl

# A pattern whose ] is escaped: no clause after the match.
macro m
  match
    [a, \] => `1` emit
  end
;
word main m a puti 0 end
