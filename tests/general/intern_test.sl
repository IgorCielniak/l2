import stdlib.sl
import intern.sl

# String interning: ids in order of first appearance, the same id and the
# same copy for equal strings from different buffers, lookups that do not
# add, and enough strings to grow the tables.

#sp [*] -> [*]
word sp 32 putc end

#num_str [*, buf | i] -> [*, addr | len]
# "s<i>", written at buf.
word num_str
    u>str with b a n in
        b @ 's' c!
        b @ 1 + a @ n @ memcpy 2drop
        b @ n @ 1 +
    end
end

word main
    intern_new
    dup intern_count puti cr                    # 0
    "foo" intern puti sp "bar" intern puti sp "foo" intern puti sp "" intern puti cr   # 0 1 0 2
    dup intern_count puti cr                    # 3
    dup 1 intern_str puts                       # bar
    dup 2 intern_str swap drop puti cr          # 0: the empty string
    "bar" intern_find puti sp "baz" intern_find puti cr      # 1 -1
    dup intern_count puti cr                    # 3: find adds nothing

    # equal strings from different places share one copy
    16 alloc with buf in
        buf @ "foo" memcpy 2drop
        buf @ 3 intern_canon with a1 n1 in
            "foo" intern_canon with a2 n2 in
                a1 @ a2 @ == n1 @ n2 @ == and puti sp      # 1
                a1 @ buf @ != puti cr                      # 1: not the caller's buffer
            end
        end
        buf @ 'g' c!
        buf @ 3 intern puti sp                  # 3: "goo" is new
        "foo" intern puti cr                    # 0
        buf @ 16 free
    end
    dup 0 intern_str drop c@ puti sp dup 0 intern_str + c@ puti cr   # 102 0: NUL-terminated

    # 3000 strings, each interned twice
    32 alloc with buf in
        0 while dup 3000 < do
            swap buf @ 2 pick num_str intern drop swap 1 +
        end drop
        dup intern_count puti cr                # 3004
        0 0 with total i in
            while i @ 3000 < do
                buf @ i @ num_str intern total @ + total swap !
                i i @ 1 + !
            end
            total @ puti cr                     # 4 + 5 + .. + 3003 = 4504500 + 3000*4
        end
        dup buf @ 2999 num_str intern_find puti sp drop
        dup 3003 intern_str puts                # 3003 s2999
        buf @ 32 free
    end
    intern_free
    0
end
