# law.sl and str_laws.sl: the program prints the same with its laws, and the
# words they put in place of others are the ones it runs (`calls`).

import stdlib.sl
import str.sl
import law.sl
import str_laws.sl

global calls

#slow [* | n:int] -> [* | n:int]
word slow calls @ 1 + calls! 2 * end

#fast [* | n:int] -> [* | n:int]
word fast 2 * end

#keep [* | n:int] -> [* | n:int]
# The law is not used here: its right side would call it.
word keep fast end

law $x 0 + => $x
law $x $x - => 0
# (`calls` differs, which the test of the law does not look at)
law slow => fast
law swap swap =>
law $s:string 2drop =>

#area [*, w:int | h:int] -> [* | n:int]
word area let w h in w 0 + h * w w - + end end

#words [* | s:str] -> [* | n:int]
word words " " split strlist_len end

word main
    3 slow puti 4 keep puti calls @ puti cr
    6 7 area puti cr
    1 2 swap swap puti puti "gone" 2drop cr
    "a b c" words puti cr
    "abc" "abc" strcmp 0 == puti "abc" "abd" strcmp 0 != puti
    "ABC" "abc" strcasecmp 0 == puti cr
    "  x  " trim trim "|" write_buf write_buf "|" puts
    -42 int>str puts
    3 for i in i int>str write_buf end cr
    0
end
