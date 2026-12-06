# Output for the tests: features.sl imports this file twice (it is read once).
import ../prims.sl
word puts 1 rot rot sys-write drop end
word putc
    with c in
        1 c 1 sys-write drop
    end
end
word cr '\n' putc end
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
