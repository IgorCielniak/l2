# Private types whose names enum_private_b.sl has too.
import stdlib.sl
import lang/enum.sl
private
    enum Color red green end
    bits Perm read
        write
    end
    variant Shape
        case circle r:int
        case dot
    end
    word bits_local 3 let bits in
        bits 1 +
        end
    end
end
word enum_a_run
    Color.green dup as int puti Color.name write_buf cr
    Color.green match [Color.red] => 1 [Color.green] => 2 end puti cr
    Perm.read Perm.write bor Perm.name write_buf cr
    5 Shape.circle match [Shape.circle r] => r puti [Shape.dot] => 0 puti end cr
    bits_local puti cr
end
