import stdlib.sl
# Drops two cells; a callback would be [* | any] -> [*].
[*, a:any | b:any] -> [*]
word f 2drop end
# Its header is wrong: it drops two.
[* | a:any] -> [*]
word g 2drop end
word main 1 2 f 1 2 g 0 end
