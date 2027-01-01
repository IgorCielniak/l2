# Loops whose body takes or leaves cells.
import stdlib.sl
import arr.sl

# A for pushes nothing: the let takes a cell of the caller's each round.
[* | n:int] -> [*]
word eats-for
    for let by in by drop end end
end

# An input more, for something else.
[*, a:any | n:int] -> [*]
word eats-for-under
    for let by in by drop end end drop
end

# The index pushed: nothing takes it.
[* | n:int] -> [*]
word leaves-index for j in j 1 drop end end

[* | n:int] -> [*]
word eats-over-index for j in j + drop end end

[* | n:int] -> [*]
word leaves-while
    while dup 0 > do
        1 -
        dup
    end
    drop
end

# One of two ways round.
[* | n:int] -> [*]
word eats-begin
    begin
        1 - dup 0 <= if break end
        dup 5 == if
            drop
            continue
        end
    again
    drop
end

[* | list:ptr] -> [*]
word eats-foreach as Arr foreach drop drop end end

# (no comment: only what takes a caller's cells is told)
word eats-no-comment for drop end end
word leaves-no-comment for 1 end end

# In a loop that takes no cells itself.
[* | n:int] -> [*]
word eats-inner
    let n in n for i in i for drop end end end
end

# No way out.
[*] -> [*]
word never-ends begin 1 again end

# An if in a loop with a way that leaves more.
[* | n:int] -> [*]
word uneven-if
    let n in
        n for i in
            i 3 == if 7 end
        end
    end
end

# How often it runs is known: counted.
[*] -> [*, a:any, b:any | c:any]
word three 3 for r@ end end
[*] -> [*, a:any, b:any | c:any]
word three-more 4 for r@ end end
[*, a:any, b:any | c:any] -> [*]
word take-three 3 for drop end end
[*, a:any, b:any | c:any] -> [*]
word take-two 2 for drop end end
[*] -> [*]
word none 0 for drop end end

# Meant so: nothing is told.
[* | n:int] -> [*]
word pushed-and-taken let n in n for i in i end n for drop end end end
[*] -> [*]
word by-depth depth let d in 5 dup for 1 end while depth d > do drop end end end
[*, ... | n:int] -> [*]
word many for drop end end
[*] -> [*]
word own-cells 0 1 2 3 while dup do drop end drop end

word main 0 end
