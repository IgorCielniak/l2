# A name bound by a $( )* group spliced outside of a repetition group.
import stdlib.sl

macro sum-all
  match
    [ $( $x:int )*, \; ] => `0 $x +` emit
  end
;

word main
  sum-all 1 2 3 ; puti cr
  0
end
