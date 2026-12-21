import stdlib.sl

# A backtick inside a string, a character literal or a comment of a
# quotation does not end the quotation.
macro str `"x`y" puts` emit ;
macro chr `'`' puti` emit ;
macro sum `1
    # add `2` to it
    2 +` emit ;

word main str cr chr cr sum puti cr 0 end
