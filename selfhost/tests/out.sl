# Output for the tests: features.sl imports this file twice (it is read once).
import ../../stdlib/stdlib.sl
word putn
    dup 0 < if
        '-' putc 0 swap -
    end
    dup 9 > if
        dup 10 / putn
    end
    10 % '0' + putc
end
word sp ' ' putc end
word nl cr end
