# A try in a let block: the locals changed in its body are as they were left when it is
# caught, in loops, with a defer around it, at every -O.
import stdlib.sl
import str.sl
import except.sl

[* | n:int] -> [*]
word boom dup 3 == if drop -7 throw end drop end
[*, n:int | m:int] -> [* | r:int]
word t1 0 let n m r in
  n 1 + n!
  try n 10 * r! m boom n 100 * r! 5 n! m 1 + boom 1 r+! catch drop r n + 1000 + r! end
  r n + m +
end end
[* | n:int] -> [* | r:int]
word t2 0 0 let n s i in
  while i 6 < do
    1 i+!
    try i s+! i boom 10 s+! catch drop 100 s+! end
    i 5 == if s n + ret end
  end
  0
end end
[* | n:int] -> [* | r:int]
word t3 let n in 5 alloc let p in defer p 5 free "f" puts end
  try n boom 1 catch drop 2 end
  n + end end end
[* | n:int] -> [* | r:int]
word t4 0 let n s in 8 for i in try i boom i s+! catch s - s! end end s n + end end
word main 1 2 t1 puti cr 1 3 t1 puti cr 1 5 t1 puti cr 7 t2 puti cr 2 t3 puti cr 3 t3 puti cr 1 t4 puti cr 0 end
