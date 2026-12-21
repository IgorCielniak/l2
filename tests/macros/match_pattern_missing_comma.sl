import stdlib.sl

# Pattern elements without a comma between them: the error once, at the element.
macro m
  match
    [a b] => `1` emit
  end
;
word main m a puti 0 end
