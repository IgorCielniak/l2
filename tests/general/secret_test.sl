import stdlib.sl
import hma.sl
import gvars.sl
import hash.sl
import secret.sl

# secret.sl: equal and different strings of every length from 0 to 40, a
# difference at each place and in each bit; a wipe of all the bytes given and
# of no other.

sized_global one 64
sized_global two 64

#fill [* | addr:ptr] -> [*]
word fill let p in 64 for i in p i + i 7 * 3 + u8! end end end

#sum [* | addr:ptr] -> [* | n:int]
word sum let p in 0 64 for i in p i + u8@ + end end end

#places [* | len:int] -> [* | wrong:int]
# How often secret_eq? was wrong for two strings of the length that are equal,
# or differ in one bit of one byte.
word places
    let n in
        one n two n secret_eq? 1 !=
        n for i in
            two i + let at in
                at u8@ let was in
                    8 for b in
                        at was 1 b shl bxor u8!
                        one n two n secret_eq? +
                    end
                    at was u8!
                end
            end
        end
        # (and what stands after the strings does not count)
        two n + u8@ let was in
            two n + was 1 bxor u8!
            one n two n secret_eq? 1 != +
            two n + was u8!
        end
    end
end

word main
    one fill two fill
    0 41 for n in n places + end puti cr                   # 0
    "token" "token" secret_eq? puti                        # 1
    "token" "tokem" secret_eq? puti                        # 0
    "token" "token2" secret_eq? puti                       # 0
    "" "a" secret_eq? puti                                 # 0
    "" "" secret_eq? puti cr                               # 1

    one sum puti cr
    one 8 + 0 secret_wipe one 8 + -5 secret_wipe one sum two sum == puti cr      # 1
    one 8 + 20 secret_wipe
    one 7 + u8@ puti space one 8 + u8@ puti space one 27 + u8@ puti space one 28 + u8@ puti cr
    one 64 secret_wipe one sum puti cr                     # 0

    # a mac checked
    96 halloc let mac in
        "key" "The quick brown fox jumps over the lazy dog" mac hmac_sha256
        mac 32 mac 32 + hex_encode 2drop
        mac 32 + 8 "f7bc83f4" secret_eq? puti cr           # 1
        mac 96 secret_wipe
        mac 0 96 for i in over i + u8@ + end nip puti cr     # 0
        mac hfree
    end
    0
end
