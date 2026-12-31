# Types for an import with an alias.
import stdlib.sl
import lang/enum.sl
enum Color red green end
bits Perm read write end
variant Shape case circle r:int case dot end
word shape_r match [Shape.circle r] => r [Shape.dot] => 0 end end
