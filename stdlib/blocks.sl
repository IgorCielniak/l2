# if, else, elif, for, while, do, begin, again, let, defer and match: the words that open, go on
# with and close blocks.  The compiler carries this text and reads it before a program: how such a word
# works is said here and nowhere else.  Words of your own are written the same way (block-word,
# control.sl); importing this file changes nothing.
import control.sl

# `COND if ... end`: the block runs when the value on top is not zero.
block-word if                  branch_zero if_false               => label if_false ;
block-word if after elif       branch_zero if_false    # (a chain has one end)
                                                   => label if_false label if_end ;

# `COND if ... else ... end`: what runs when the test was zero.
block-word else after if       jump if_end label if_false         => label if_end ;

# `COND if ... elif COND if ... end`: another test, when the ones before it were zero; the
# chain has one `end`.
block-word elif after if then if   jump if_end label if_false ;

# `while COND do ... end`: a loop, its test before each turn.
block-word while as while_open with end then do   label begin ;

# The loop's body: it runs while the test before it left a value that is not zero.
block-word do after while_open as while loop begin end
                               branch_zero end                    => jump begin label end ;

# `N for ... end` and `N for i in ... end`: the block N times.
block-word for loop for_continue for_break
                               for_begin for_loop for_end         => for_end for_loop for_end ;

# `V let a b:KIND in ... end`: names for the values on top; NAME! sets one.
block-word let names scope ;

# `defer ... end`: what is run where the block it is in is left, whichever way.
block-word defer later ;

# `begin ... again`: a loop without a test, left with break or ret.
block-word begin loop begin again_end then again   label begin ;

# The end of a `begin` loop: its next turn.
block-word again after begin   jump begin label again_end ;

# `VALUE match [PATTERN] => BODY ... end`: the body of the first clause whose pattern fits.
block-word match clauses ;
