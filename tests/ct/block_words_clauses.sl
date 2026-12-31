# A block word with `clauses` is a match by another name, in a program and at compile time.
import stdlib.sl
import core/control.sl

block-word choose clauses ;

[*, text:ptr | len:int] -> [*]
word greet choose ["hi" | "hello"] => "hey" puts [_] => "?" puts end end

[* | n:int] -> [*]
word size
    defer "." puts end
    choose
        [1] => "one" puts
        [2..9] when 5 > => "some" puts
        [2..9] => 0 choose [0] => "few" puts [_] => end
        [_] => 3 for 1 choose [1] => break [_] => end end "many" puts
    end
end

# what follows it is tested, as match does at compile time
[*] -> [*]
word say
    choose
        [red | green] => 1
        [$x] => $x token-lexeme string-length 10 +
    end
    int>string ct-parser-current swap token-with-lexeme list-new swap list-append ct-parser-inject
end
immediate
compile-only

[*] -> [*]
word outer 3 begin dup choose [0] => drop ret [_] => end 1 - again end

word main "hi" greet "yo" greet 1 size 7 size 3 size 20 size outer say red puti cr say blue puti cr 0 end
