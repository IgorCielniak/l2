import stdlib.sl

# A pattern with no ] in a macro's body.
macro m
  match
    [a, b
  end
;
word main m a puti 0 end
