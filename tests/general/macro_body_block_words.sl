# A macro's body goes on past the end of a for or range block in
# it, and of a match around one.
import stdlib.sl
import arr.sl

macro counted ()
    0 4 for j in j + end 6 == if `"counted"` emit else `"wrong"` emit end
;

# (compile-time code: the match tests the token after the macro)
macro named ()
    match
        [one] => 0 1 5 range i in i + end 10 == if `"named"` emit else `"wrong"` emit end
        [_] => `"other"` emit
    end
;

word main
    counted write_buf cr
    named one write_buf cr
    named write_buf cr
    0
end
