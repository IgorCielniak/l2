import stdlib.sl
import str.sl
import bufio.sl

# Numbers turned into text at compile time: the digits are computed (a
# string literal is one value at compile time, not an address to index).
word ct-check
    -905 int>str dup 4 == static-assert
    drop dup u8@ 45 == static-assert
    dup 1 + u8@ 57 == static-assert
    3 + u8@ 53 == static-assert
    3054 int>hex 3 == static-assert
    dup u8@ 98 == static-assert
    2 + u8@ 101 == static-assert
    35 36 int>base 1 == static-assert u8@ 122 == static-assert
    # bufio writes with `syscall` (run for real at compile time)
    2 64 bw_new 255 bw_hex bw_flush bw_free
end compile-only
compile-time ct-check

word main 3054 int>hex puts -905 int>str puts 0 end
