import stdlib.sl

# A quotation's string and character literals and its comments are its
# text as they are: a $ in them is no splice, a ) in a literal does not end
# a $( ), and an escaped backslash is two bytes.
macro sq
  match
    [$x] => `"a $x b" puts cr "$x" puts cr $x puti cr "c\\d" puts cr # $nope $( 1 2 )
      '$' putc cr` emit
  end
;
macro tq
  match
    [$s:syntax] => `$s` emit
  end
;
word w2
  `$( ')' ) puti cr` emit
end compile-only immediate
word main sq 7 tq `"e\\f" puts cr '#' putc cr` w2 0 end
