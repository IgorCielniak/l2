# An elif chain, then in the same block an if nested in an else on its
# line with an end each: the chain's one end closes it all (the old
# else-if layout rule's end counting took the later ends as the chain's
# too, and the first arm jumped past the nested if).
import stdlib.sl

word f
    with x in
        x @ 0 == if 10 puti
        elif x @ 1 == if 11 puti
        else 12 puti end
        x @ 5 == if 50 puti else x @ 6 == if 60 puti else x @ 7 == if 70 puti else 80 puti end end end
        cr
    end
end

word main 0 f 1 f 2 f 5 f 6 f 7 f 9 f 0 end
