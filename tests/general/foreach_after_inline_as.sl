# The type an inline word's own `as` gives is not that of a list a few tokens further on.
import stdlib.sl
import arr.sl
import lang/foreach.sl

[* | n:int] -> [* | n:int]
inline word one-as as Err as int end
[* | n:int] -> [* | n:int]
inline word more-as dup drop as Err as int dup drop end

[*, a:int | b:int] -> [*, r:int | err:Err]
word w
    0 let a b sum in
        a checked ?ret drop [ 1 2 3 ] foreach let x:int in x sum+! end end
        a checked ?ret sum+! a sum-! [ 4 ] foreach let x:int in x sum+! end end
        a one-as drop [ 5 ] foreach let x:int in x sum+! end end
        a one-as sum+! a sum-! [ 6 ] foreach let x:int in x sum+! end end
        a more-as [ 7 ] foreach let x:int in x sum+! end end drop
        a more-as drop [ 8 ] foreach let x:int in x sum+! end end
        a more-as drop 1 drop [ 9 ] foreach let x:int in x sum+! end end
        sum 0
    end
end

word main 1 2 w ignore puti cr 0 end
