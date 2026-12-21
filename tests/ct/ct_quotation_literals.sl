import stdlib.sl

# A quotation's comments and string and character literals are its text
# as they are: a $ in them is no splice, a ) in a literal does not end a
# $( ).
word w1
  `a # $nope
   b` syntax-length puti cr
  `$( ')' ) puti cr x` syntax-length puti cr
  `"$( 1 )"` syntax-length puti cr
  `a # $( "never" puts cr 1 )
   b` syntax-length puti cr
end compile-only
compile-time w1
word main 0 end
