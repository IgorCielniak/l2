import stdlib.sl

# Alternatives binding different names.
macro m
  match
    [$x | $y] => `1` emit
  end
;
word main m a puti 0 end
