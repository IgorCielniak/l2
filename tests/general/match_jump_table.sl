import stdlib.sl

# A match of integers alone (at least 4 values, dense enough) picks its
# clause from a jump table: duplicates go to the first clause testing the
# value, values between the clauses' and outside them to the default, a
# constant is its value, and matches nest.
const K 7

word f
    match
        [1] => 10 [2 | 3] => 23 [K] => 70 [-1] => -10 [5] => 50 [2] => 99
        [_] => 0
    end
end

# No default: a value no clause tests leaves nothing.
word g
    match
        [10] => 1 [11] => 2 [12] => 3 [13] => 4
    end
end

# Too sparse for a table: the clauses' tests, one after another.
word h
    match
        [1] => 1 [1000] => 2 [5] => 3 [9] => 4 [_] => 0
    end
end

word nest
    match
        [0] => match [0] => 100 [1] => 101 [2] => 102 [3] => 103 [_] => 109 end
        [1] => 1 [2] => 2 [3] => 3
        [_] => -1
    end
end

word main
    -2 f puti space -1 f puti space 0 f puti space 1 f puti space 2 f puti space
    3 f puti space 4 f puti space 5 f puti space 7 f puti space 8 f puti cr
    9 g 99 puti space 10 g puti space 13 g puti space 14 g 99 puti cr
    1 h puti space 1000 h puti space 9 h puti space 2 h puti cr
    0 0 nest puti space 3 0 nest puti space 9 0 nest puti space 2 nest puti space 7 nest puti cr
    0
end
