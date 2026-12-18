# float.sl: ffloordivmod, ffloordiv and ffloormod give what Python's divmod,
# // and % give on doubles (each line: x y q r, then // and % alone).
import stdlib.sl
import float.sl

#show [* | xf] -> [*]
word show f>str_short write_buf space end

#case [*, x | y] -> [*]
word case
  with x y in
    x @ show y @ show x @ y @ ffloordivmod swap show show
    x @ y @ ffloordiv show x @ y @ ffloormod f>str_short puts
  end
end

word main
  7.0 2.0 case
  -7.0 2.0 case
  7.0 -2.0 case
  -7.0 -2.0 case
  7.5 2.0 case
  -7.5 2.0 case
  7.5 -2.0 case
  1.0 0.1 case
  -1.0 0.1 case
  0.0 3.0 case
  -0.0 3.0 case
  0.0 -3.0 case
  6.0 -3.0 case
  -6.0 3.0 case
  5.0 1.0 0.0 f/ case
  -5.0 1.0 0.0 f/ case
  1e+308 1e-308 case
  0.3 0.1 case
  # by 0.0: nan twice
  1.0 0.0 ffloordivmod fnan? swap fnan? and puti cr
  0
end
