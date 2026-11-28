import ../stdlib/stdlib.sl
import ../stdlib/io.sl

# eputs writes the string and its newline to stderr; stdout gets nothing.
word main
    "hello stderr" eputs
    "stdout" write_buf
    0
end
