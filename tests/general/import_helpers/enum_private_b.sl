# Private types whose names enum_private_a.sl has too.
import stdlib.sl
import lang/enum.sl
private
    enum Color green blue end
    bits Perm exec
        write
    end
    variant Shape
        case circle x:int y:int
        case dot
    end
    word bits_local 3 let bits in
        bits 1 +
        end
    end
end
word enum_b_run
    Color.green dup as int puti Color.name write_buf cr
    Color.green match [Color.blue] => 1 [Color.green] => 2 end puti cr
    Perm.exec Perm.write bor Perm.name write_buf cr
    5 6 Shape.circle match [Shape.circle x y] => x y + puti [Shape.dot] => 0 puti end cr
    bits_local puti cr
end
