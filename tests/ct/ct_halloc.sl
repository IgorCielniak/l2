import stdlib.sl
import hma.sl

# The hma allocator at compile time: its static region (a .bss label of
# ct-output-append-bss) is memory of the compile-time VM's too.
word inject-int int>string ct-parser-current swap token-with-lexeme list-new swap list-append ct-parser-inject end compile-only

word total
    0 2000 for 24 halloc dup 7 ! dup @ rot + swap hfree end
    100 halloc __hma_static - +
    inject-int
end immediate

word main total puti cr 0 end
