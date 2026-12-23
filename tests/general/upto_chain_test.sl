import stdlib.sl
import arr.sl

# An else-if chain before an upto, range or foreach block at the same
# level: the chain's end is the chain's, the block's end the block's (the
# scans ahead for an end count the block words arr.sl registers).
word chain_then_upto
    5 with s in
        4 upto
            dup 1 < if 8
            elif dup 3 < if 9
            else 6 end
            puti space puti cr
        end
    end
    1 if 2 elif 3 if 4 else 5 end drop
    3 upto puti end cr
    0 2 range puti end cr
end

# An if on the line after a lone else, in an upto's body: a block of its
# own, not the else's chain.
word else_then_if
    3 upto
        dup 1 == if
            drop "one" puts
        else
            dup 0 == if drop "zero" puts else drop "two" puts end
        end
    end
end

# A chain whose inner if spans lines, in a with in an upto.
word nested_chain
    1 with all in
        3 upto
            dup 0 == if
                drop "a" puts
            elif dup 1 == if
                0 0 > if
                    1
                else 0 end
                if
                    drop "b" puts
                else
                    1 if drop "c" puts else drop "d" puts end
                end
            else
                drop "e" puts
            end
        end
    end
end

word main
    chain_then_upto
    else_then_if
    nested_chain
    0
end
