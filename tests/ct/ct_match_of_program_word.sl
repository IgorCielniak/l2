import stdlib.sl
import enum.sl
import str.sl

# The match of a program's word tests the value at compile time too: the word
# called by compile-time code gives what it gives when the program runs.

enum Colour red green blue end
variant Shape case circle r:int case rect w:int h:int case none end

#number [* | n:int] -> [* | r:int]
word number match [3] => 10 [5 | 6] => 20 [-7] => 30 [_] => -1 end end
#band-of [* | n:int] -> [* | r:int]
word band-of match [-9..-1] => 1 [0..9] => 2 [10..99] => 3 [_] => -1 end end
#letter [* | c:int] -> [* | r:int]
word letter match ['a'..'f' | 'A'..'F'] => 1 ['\n'] => 2 ['x'] => 5 [_] => -1 end end
#text [*, a:ptr | n:int] -> [* | r:int]
word text match ["one"] => 1 ["two" | "zwei"] => 2 [_] => -1 end end
#colour [* | c:Colour] -> [* | r:int]
word colour match [Colour.red] => 7 [Colour.green] => 8 [Colour.blue] => 9 end end
#guarded [* | n:int] -> [* | r:int]
word guarded match [*] when 0 < => 1 [4] when drop 0 => 2 [*] when 9 > => 3 [_] => 4 end end
# (no clause fits and no default: the value is gone all the same)
word silent match [1] => 11 puti space [2] => 22 puti space end end
#early [* | n:int] -> [* | r:int]
word early
    4 for i in
        dup match [1] => drop 100 ret [2] => drop 200 break [_] => 1 - end
    end
    5 +
end
#nested [*, a:int | b:int] -> [* | r:int]
word nested match [1] => match [2] => 12 [_] => 10 end [_] => drop 0 end end
#area [* | s:Shape] -> [* | r:int]
word area match [Shape.circle r] => r r * 3 * [Shape.rect w h] => w h * [Shape.none] => 0 end end

word results
    depth >r
    3 number puti space 6 number puti space -7 number puti space 7 number puti cr
    -3 band-of puti space 9 band-of puti space 10 band-of puti space 100 band-of puti cr
    'b' letter puti space 'E' letter puti space '\n' letter puti space 'x' letter puti space 'y' letter puti cr
    "one" text puti space "zwei" text puti space "three" text puti cr
    Colour.red colour puti space Colour.green colour puti space Colour.blue colour puti cr
    -1 guarded puti space 4 guarded puti space 10 guarded puti cr
    1 silent 2 silent 3 silent cr
    3 early puti space 4 early puti space 9 early puti cr
    2 1 nested puti space 3 1 nested puti space 2 2 nested puti cr
    2 Shape.circle area puti space 3 4 Shape.rect area puti space Shape.none area puti cr
    depth r> - puti cr
end

word at-parse results end immediate
at-parse
word at-end results end compile-only
compile-time at-end
compile-time results

# (compile-time code's own match reads the tokens after it)
word next-token match [red] => 1 [$n:int] => 42 [_] => -1 end puti cr end immediate
next-token red
next-token 21

word main results 0 end
