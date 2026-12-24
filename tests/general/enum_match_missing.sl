# A match on an enum without a [_] clause warns, at its end, about the
# names no clause has; a guarded clause covers nothing, a [_] clause
# everything, and a match on numbers is not checked.
import stdlib.sl
import enum.sl

enum Color red green blue end

#warm? [* | c] -> [* | flag]
word warm?
    match
        [Color.red] => 1
        [Color.green] when 0 == => 0
    end
end

#cool? [* | c] -> [* | flag]
word cool?
    match
        [Color.blue] => 1
        [_] => 0
    end
end

#one [* | n] -> [*]
word one
    match
        [1] => "one" puts
    end
end

word main
    Color.red warm? puti Color.blue cool? puti Color.red cool? puti cr
    1 one
    0
end
