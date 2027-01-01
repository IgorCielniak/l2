# In a macro's match, a [ ... ] in a clause's body is a list (its end is
# the error), not the next clause's header; and match needs a clause.
macro listed () match [ $x ] => [ 1 end ] [ $y , $z ] => 3 end ;
macro bare () match 1 [ 1 ] => 2 end ;
word main 0 end
