# A name in a string over several lines, with a private block in the text.
import stdlib.sl
word src "
private
    word hid 1 end
    enum Side left end
end
word after_it hid
" end
word hid 5 end
word asmc 1 end
:asm odd { ; a lone " in a comment
    ret
} ;
