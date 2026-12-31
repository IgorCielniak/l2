# Variants (enum.sl's variant): the records made and filled, the tags,
# sizes, field words and free, and match on them: fields bound by name or
# skipped, cases with alternatives, [_], nesting, recursion, ret and loops
# (variant_O0, variant_O2, variant_O3 run it at those levels).
import stdlib.sl
import lang/enum.sl

enum Op add mul neg end

variant Shape
    case circle r:int
    case rect w:int h:int
    case dot
end

variant Expr
    case num v:int
    case bin op:Op l:Expr r:Expr
    case un op:Op e:Expr
end

[* | n:int] -> [*]
word show puti 32 putc end

[* | s:Shape] -> [* | n:int]
word area
    match
        [Shape.circle r] => r r * 3 *
        [Shape.rect w h] => w h *
        [Shape.dot] => 0
    end
end

[* | s:ptr] -> [*]
word round
    match
        [Shape.circle | Shape.dot] => "round"
        [_] => "square"
    end
    puts
end

[* | s:Shape] -> [* | n:int]
word wide
    match
        [Shape.rect w _] =>
            w 10 > if 1 ret end
            0
        [_] => 0
    end
end

[* | e:Expr] -> [* | n:int]
word eval
    match
        [Expr.num v] => v
        [Expr.bin op l r] =>
            l eval r eval
            op match
                [Op.add] => +
                [Op.mul] => *
                [_] => drop
            end
        [Expr.un op e] =>
            e eval
            op match
                [Op.neg] => neg
                [_] =>
            end
    end
end

[* | e:Expr] -> [* | n:int]
word leaves
    match
        [Expr.num _] => 1
        [Expr.bin _ l r] => l leaves r leaves +
        [Expr.un _ e] =>
            e match
                [Expr.num] => 1 ret
                [_] =>
            end
            e leaves
    end
end

[* | e:Expr] -> [*]
word expr-free
    dup
    match
        [Expr.num] =>
        [Expr.bin _ l r] => l expr-free r expr-free
        [Expr.un _ e] => e expr-free
    end
    Expr.free
end

word main
    Shape.size show Shape.count show Shape.circle.size show Shape.rect.size show Shape.dot.size show cr
    Shape.circle.tag show Shape.rect.tag show Shape.dot.tag show cr
    2 Shape.circle dup area show dup round dup Shape.tag show dup Shape.circle.r@ show cr Shape.free
    3 4 Shape.rect dup area show dup round dup wide show
    dup 20 Shape.rect.w! dup wide show dup Shape.rect.w@ show dup Shape.rect.h@ show cr Shape.free
    Shape.dot dup area show dup round Shape.tag show cr
    Shape.size alloc
    let mem in
        5 6 mem Shape.rect.at mem == show mem area show
        7 mem Shape.circle.at area show
        mem Shape.dot.at Shape.tag show cr
        mem Shape.size free
    end
    Op.add 2 Expr.num Op.mul 3 Expr.num 4 Expr.num Expr.bin Expr.bin
    Op.neg swap Expr.un
    dup eval show dup leaves show cr
    expr-free
    0
    6 for i in
        i Expr.num dup
        match
            [Expr.num v] => v 2 % if v else 0 end
            [_] => 0
        end
        swap Expr.free +
    end
    show cr
    0
end
