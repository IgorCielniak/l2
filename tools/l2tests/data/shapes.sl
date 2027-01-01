# shapes - what test_python makes a Python module of
import stdlib.sl
import except.sl
import dyn_arr.sl
import errno.sl
import float.sl
import str.sl
import fs.sl
import lang/enum.sl

struct Point field x i64 field y i64 end
enum Color red green blue end
type Fd2 int

# The area of a rectangle.
[*, w:float | h:float] -> [* | a:float]
word area f* end

[* | p:Point] -> [* | n:int]
word Point.len2 let p:Point in p.x@ dup * p.y@ dup * + end end

[*, x:int | y:int] -> [* | own p:Point]
word point_new let x y in Point.size halloc as Point let p:Point in x p.x! y p.y! p end end end

[*, a:int | b:int] -> [*, q:int | r:int]
word divmod 2dup / -rot % end

# The text twice.
[* | s:str] -> [* | own t:str]
word twice 2dup str_cat end

[* | c:Color] -> [* | c:Color]
word next_color 1 + 3 % as Color end

[* | path:str] -> [*, own text:str | err:Err]
word slurp file_read end

[* | n:int] -> [* | even:bool]
word even? 2 % 0 == end
[* | xs:List(int)] -> [* | n:int]
word total 0 let xs n in xs foreach let x in x n+! end end n end end
const PI 3.5
const N 7
const S "text"
bits F a b c end
struct Name field first str field c Color field p Point field arr u32 3 field pts Point 2 field sc f32 field u 20 field bb bool field fl float field o Name* field w u16 field l List(int) field rows Point ... end
variant Shape
    case circle r:float
    case rect w:float h:float
end
[* | n:Name] -> [* | w:int]
word nn let n:Name in n.w@ end end
[* | n:Name] -> [* | f:float]
word Name.sum let n:Name in n.sc@ n.fl@ f+ n.p.x@ int>float f+ end end
[*, k:int | n:Name] -> [* | t:str]
word Name.label let k n:Name in n.first@ end end
[* | xs:List(int)] -> [*]
word sort_it da_sort drop end
[* | xs:List(str)] -> [* | n:int]
word joined 0 let xs n in xs strlist_len for i in xs i strlist_get nip n+! end n end end
[* | n:int] -> [* | own xs:List(float)]
word halves let n in n da_new as List(float) n for i in i int>float 2.0 f/ da_push end end end
[* | s:str] -> [* | own xs:List(str)]
word words split_ws end
[* | own p:Point] -> [*]
word point_free Point.size free end
[* | p:Point] -> [* | q:Point|0]
word maybe drop 0 as Point end
[* | flags:F] -> [* | flags:F]
word more 1 bor as F end
[*, f:ptr(int -> int) | n:int] -> [* | int]
word apply swap call end
[*, lambda:int | len:int] -> [* | int]
word mixed + end
[* | n:int] -> [* | own s:Shape]
word shape int>float Shape.circle end
[* | own text:str] -> [* | n:int]
word eats dup -rot str_free end
[* | buf:ptr] -> [*]
word poke 65 u8! end
[* | code:int] -> [* | err:Err]
word fails as Err end
[*] -> [*, b:bool, f:float | c:Color]
word many 1 as bool 2.5 Color.blue end
[*] -> [*, b:bool, f:float, xs:List(int) | p:Point|0]
word many2 0 as bool 2.5 0 as List(int) 0 as Point end
[* | n:int] -> [* | m:int]
word check let n in n 5 > if 77 throw end n 1 + end end
[*] -> [*]
word nix "no such thing" throw_msg end
[*, s:str | n:int] -> [*, own t:str, f:float | err:Err]
word torn let s:str n in n 1 == if ENOENT neg throw end n 2 == if "" 0.0 -13 as Err ret end s str_copy 1.5 0 as Err end end
[*, s:str | n:int] -> [* | xs:List(int)|0]
word deep let s:str n in n check drop 0 as List(int) end end
