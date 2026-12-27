# Loops whose body takes or leaves cells.
import stdlib.sl
import arr.sl

# A for pushes nothing: the let takes a cell of the caller's each round.
#eats-for [* | n:int] -> [*]
word eats-for
    for let by in by drop end end
end

# An input more, for something else.
#eats-for-under [*, a | n:int] -> [*]
word eats-for-under
    for let by in by drop end end drop
end

# The index pushed: nothing takes it.
#leaves-index [* | n:int] -> [*]
word leaves-index for j in j 1 drop end end

#eats-over-index [* | n:int] -> [*]
word eats-over-index for j in j + drop end end

#leaves-while [* | n:int] -> [*]
word leaves-while
    while dup 0 > do
        1 -
        dup
    end
    drop
end

# One of two ways round.
#eats-begin [* | n:int] -> [*]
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

#eats-foreach [* | list:ptr] -> [*]
word eats-foreach foreach drop drop end end

# (no comment: only what takes a caller's cells is told)
word eats-no-comment for drop end end
word leaves-no-comment for 1 end end

# In a loop that takes no cells itself.
#eats-inner [* | n:int] -> [*]
word eats-inner
    let n in n for i in i for drop end end end
end

# No way out.
#never-ends [*] -> [*]
word never-ends begin 1 again end

# An if in a loop with a way that leaves more.
#uneven-if [* | n:int] -> [*]
word uneven-if
    let n in
        n for i in
            i 3 == if 7 end
        end
    end
end

# How often it runs is known: counted.
#three [*] -> [*, a, b | c]
word three 3 for r@ end end
#three-more [*] -> [*, a, b | c]
word three-more 4 for r@ end end
#take-three [*, a, b | c] -> [*]
word take-three 3 for drop end end
#take-two [*, a, b | c] -> [*]
word take-two 2 for drop end end
#none [*] -> [*]
word none 0 for drop end end

# Meant so: nothing is told.
#pushed-and-taken [* | n:int] -> [*]
word pushed-and-taken let n in n for i in i end n for drop end end end
#by-depth [*] -> [*]
word by-depth depth let d in 5 dup for 1 end while depth d > do drop end end end
#many [*, ... | n:int] -> [*]
word many for drop end end
#own-cells [*] -> [*]
word own-cells 0 1 2 3 while dup do drop end drop end

word main 0 end
