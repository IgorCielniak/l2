# A defer runs when a throw leaves its scope that a compile-time word put there: ?fail's, one of
# the program's own, one whose helper names the word that throws, a block word's.
import stdlib.sl
import except.sl
import core/control.sl

[* | n:int] -> [* | n:int]
word low let n in defer "  low's defer" puts end n 500 - checked ?fail "too low" end end

[* | name:any] -> [*]
word put-call ct-parser-current list-new swap 2 pick token-with-lexeme list-append nip ct-parser-inject end
compile-only

[*] -> [*]
word bad 7 throw end

[*] -> [*]
word go-wrong "bad" put-call end
immediate compile-only

[* | n:int] -> [* | n:int]
word wrong let n in defer "  wrong's defer" puts end n 1 == if go-wrong end n end end

[*] -> [*]
word open-wrong "opened" puts bad end
[*] -> [*]
word close-it "closed" puts end
block-word opened leave close-it   word open-wrong ;

[*] -> [*]
word nested defer "  nested's defer" puts end opened "in it" puts end end

[* | n:int] -> [*]
word shown "error " write_buf puti cr end

word main
    try 600 low puti cr catch err_code shown end
    try 1 low puti cr catch err_code shown end
    try 2 wrong puti cr catch shown end
    try 1 wrong puti cr catch shown end
    try nested catch shown end
    0
end
