# Errors in a macro's body of code inside list literals: the frame named
# is the innermost, a list's or a block's opened in it, an else's from the
# else on; an 'end' in a list is an error after the block it closes.
macro in-list () [ 1 struct P ] ;
macro in-block-in-list () [ 1 if struct Q ] ;
macro in-list-in-else () 1 if 2 else 3 [ struct R ] end ;
macro after-else () 1 if 2 else struct S end ;
macro end-in-list () [ 1 if 2 end ] ;
macro again-in-list () [ 1 again ] ;
word main 0 end
