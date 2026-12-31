# A block word's later definition takes the place of the one before it: here an
# else that calls a word where its branch starts.
import stdlib.sl
import core/control.sl

[*] -> [*]
word else-taken "else: " write_buf end

block-word else after if   jump if_end label if_false word else-taken   => label if_end ;

word main
    1 if 10 else 20 end puti cr
    0 if 10 else 20 end puti cr
    0
end
