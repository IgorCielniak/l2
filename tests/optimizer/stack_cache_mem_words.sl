# +!, the sized loads and stores, cell@ and cell! in registers: no trip
# through the data stack.
import stdlib.sl
import hma.sl

word counts 0 with n in 10 for n 3 +! end n @ end end

word sized
    16 halloc
    with p in
        p @ 0x12345678 u32! p @ 4 + 0xfffe u16! p @ 6 + 0x80 c!
        p @ u32@ puti space p @ 4 + u16@ puti space p @ 4 + i16@ puti space
        p @ 6 + i8@ puti space p @ i32@ puti space
        p @ -1 u32! p @ u32@ puti space p @ i32@ puti cr
        p @ hfree
    end
end

word celled
    80 halloc
    with p in
        10 for p @ r@ 1 - dup 7 * cell! end
        p @ 3 cell@ puti space
        0 with s in 10 for p @ r@ 1 - cell@ s swap +! end s @ puti space end
        p @ 8 + 5 +! p @ 1 cell@ puti cr
        p @ hfree
    end
end

word main counts puti cr sized celled 0 end
