import stdlib.sl
import dyn_arr.sl
# (the place is the loop's, also of one inside another)
[* | x:any] -> [*]
word f
    [ 1 ] foreach
        drop
        dup
            foreach drop end
    end
    drop
end
word main 0 end
