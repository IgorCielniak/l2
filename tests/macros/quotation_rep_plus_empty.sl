import stdlib.sl

# $( )+ of no values: the error at the quotation.
macro e3
  match
    [$( $a:int )*, x] => `$( $a )+ puti cr` emit
  end
;
word main e3 x 0 end
