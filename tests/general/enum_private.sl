# enum, bits and variant types of one name in two private blocks, in a file
# imported under an alias and in the program, and a match on each.
import stdlib.sl
import lang/enum.sl
import import_helpers/enum_private_a.sl
import import_helpers/enum_private_b.sl
import import_helpers/enum_shapes.sl as P
enum Color cyan end
variant Shape case square w:int end
word main enum_a_run enum_b_run
    7 P.Shape.circle dup P.shape_r puti match [P.Shape.circle r] => r puti [P.Shape.dot] => 0 puti end cr
    P.Color.green P.Color.name write_buf P.Perm.read P.Perm.name write_buf cr
    P.Color.red match [P.Color.red] => 10 [P.Color.green] => 11 end puti cr
    Color.cyan Color.name write_buf 3 Shape.square match [Shape.square w] => w puti end cr 0 end
