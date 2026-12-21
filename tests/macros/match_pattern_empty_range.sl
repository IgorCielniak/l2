import stdlib.sl

# A range whose start is past its end.
macro m
  match
    [5..1] => `1` emit
  end
;
word main m a puti 0 end
