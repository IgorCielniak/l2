import stdlib.sl
import test.sl

# test.sl's gen-bool and gen-char in properties that fail: the input shown
# is the one shrunk to, 1 for a boolean that must be 0 (shrunk towards 0)
# and 'm' (109) for a character that must come before 'm' (shrunk towards
# 'a').  Run as `-q --no-timing -j 1 --seed 11`.

property "booleans are 0" ( gen-bool )
    0 assert=
end

property "characters come before m" ( gen-char )
    109 assert<
end
