import stdlib.sl

# A match in runtime code whose integer does not fit in 64 bits.
word main
  1 match
    [99999999999999999999] => 1 puti
    [_] => 2 puti
  end
  0
end
