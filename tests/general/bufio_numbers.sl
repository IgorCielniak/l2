import stdlib.sl
import bufio.sl

# Numbers of every length written through buffers of 64 to 133 bytes, so that they meet the
# buffer's end at every place.
word main
    70 for i in
        1 as Fd i 64 + bw_new
        1 let n in
            i 8 % 5 + for k in
                n bw_int ' ' bw_char n neg bw_int ' ' bw_char n bw_hex ' ' bw_char n neg bw_hex ' ' bw_char n bw_uint ' ' bw_char
                n 37 * i + k + n!
            end
        end
        -9223372036854775808 bw_int bw_cr 0 bw_int ' ' bw_char -1 bw_uint bw_cr
        bw_free
    end
    0
end
wrapping
