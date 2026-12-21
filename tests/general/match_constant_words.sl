import stdlib.sl

# A runtime match's names: a const or a word whose body is one integer or
# character literal, defined before the match or after it (read when the
# program is whole).
const BEFORE 3
word ONE 1 end
inline word TWO 2 end
word CH 'z' end

word f
    match
        [BEFORE] => "before"
        [ONE | TWO] => "one or two"
        [CH] => "z"
        [AFTER] => "after"
        [LATER] => "later"
        [_] => "other"
    end puts
end

const AFTER 7
word LATER -4 end

word main 3 f 1 f 2 f 'z' f 7 f -4 f 9 f 0 end
