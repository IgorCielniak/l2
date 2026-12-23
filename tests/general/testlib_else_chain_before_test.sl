import stdlib.sl
import test.sl

# An else-if chain closed by one `end` in a word followed by test.sl's
# declarations: test, test-each, property and the fixtures open blocks
# (test.sl registers them as block openers), so the ends in their bodies
# are not counted as the chain's.

#classify [* | n] -> [* | class]
# 1 for a negative number, 2 for 0, 3 for a positive one.
word classify
    dup 0 < if
        drop 1
    elif dup 0 == if
        drop 2
    else
        drop 3
    end
end

#sign-name [* | n] -> [*, addr | len]
# "negative", "zero" or "positive".
word sign-name
    dup 0 < if drop "negative"
    elif dup 0 == if drop "zero"
    else drop "positive"
    end
end

suite "chains"

before-each 7 1 if 0 drop end end
after-each 1 if drop end end

test "classifies"
    -1 classify 1 assert=
    0 classify 2 assert=
    5 classify 3 assert=
    1 if 2 drop end
end

test-each "names" ( -4 "negative" ) ( 0 "zero" ) ( 9 "positive" )
    rot sign-name 2swap assert-str=
    1 if 2 drop end
end

property "a class from 1 to 3" ( -50 50 gen-int )
    classify 1 3 assert-in-range
    1 if 2 drop end
end

end-suite
