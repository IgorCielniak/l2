import stdlib.sl
#f [*, a | b] -> [*]
# Drops two cells; a callback would be [* | x] -> [*].
word f 2drop end
#g [* | a] -> [*]
# Its header is wrong: it drops two.
word g 2drop end
word main 1 2 f 1 2 g 0 end
