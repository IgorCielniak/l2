import stdlib.sl

# A with block's locals inside a quotation's $( ) code: that code is the
# word's own (the quotation's text around it is not).
word mk
    5 2
    with k step in
        `$( k @ step @ + ) puti cr $( `$( k @ ) puti cr` )` emit
    end
end
immediate compile-only

word main mk 0 end
