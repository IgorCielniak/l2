import stdlib.sl

# A quotation outside a definition is a top-level literal (reported at its
# opening backtick), its `$( )` included; one never closed is reported, and
# the parse goes on after its backtick.
` a $( 1 ) `
` macro t$( $n x ) (x) 1 ;

word main 0 end
