import stdlib.sl
import test.sl

# test.sl's gen-int in properties that fail for some values only: halving the
# distance to 0 steps over them, and the values next to 0, then those below the
# current one, are tried one by one.  The inputs shown are the smallest that
# fail: 5; 0 and 1; -7; and 1003, far from 0.  Run as `-q --no-timing -j 1
# --seed 3`.

property "no odd number is above 4" ( 0 1000 gen-int )
    let n in n 4 > n 2 % 1 == and 0 assert= end
end

property "differences are even" ( 0 100 gen-int ) ( 0 100 gen-int )
    let a b in a b - 2 % 0 assert= end
end

property "7 does not divide it" ( -1000 -1 gen-int )
    7 % 0 assert!=
end

property "nothing from 1000 on ends in 3" ( 0 100000 gen-int )
    let n in n 1000 >= n 10 % 3 == and 0 assert= end
end
