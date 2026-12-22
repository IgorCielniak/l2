import stdlib.sl

# A match in runtime code whose range has an end that does not fit in 64
# bits (and one whose ends are the smallest and largest that fit).
word f
  match
    [-9223372036854775808..9223372036854775807] => 1 puti
    [_] => 2 puti
  end
end

word main
  5 f
  1 match
    [-9223372036854775809..0] => 1 puti
    [_] => 2 puti
  end
  0
end
