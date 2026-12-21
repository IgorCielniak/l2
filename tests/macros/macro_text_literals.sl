import stdlib.sl

# A text macro splices $NAME only as a whole token outside string and
# character literals; the literals are copied as written ("$e", "\\n",
# '\\'), and so is a $ that names no parameter.
macro lit (e) `"$e" puts cr "c\\d" puts cr '\\' putc cr "$5 each" puts cr $e puti cr` emit ;
macro body (b) `$b` emit ;

word main
    lit 5
    body `"$e c\\d" puts cr`
    0
end
