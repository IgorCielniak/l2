import stdlib.sl

# $( )* of bindings of different lengths: the error at the quotation.
macro e1
  match
    [$( $a:int ),+, \;, $( $b:int ),+] => `$( $a $b )* 0` emit
  end
;
word main e1 1 , 2 ; 3 0 end
