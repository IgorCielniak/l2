import stdlib.sl

# $( )* that uses no binding of a repetition: the error at the quotation.
macro e1
  match
    [$( $a:int ),+] => `$( 7 )* 0` emit
  end
;
word main e1 1 0 end
