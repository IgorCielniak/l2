import stdlib.sl

# `when` guards of a runtime match get a copy of the value (one cell, two
# for a string) and must leave one flag: these leave too much.

[* | n:int] -> [*]
word large
    match
        [*] when dup 100 > => "large" puts
        [_] => "small" puts
    end
end

[*, addr:ptr | len:int] -> [*]
word short
    match
        ["hi"] => "hello" puts
        [*] when 1 == => "one char" puts
        [_] => "other" puts
    end
end

# These are right: no warning.
[* | n:int] -> [*]
word fine
    match
        [*] when 100 > => "large" puts
        [_] => "small" puts
    end
end

word main 500 large "q" short 5 fine 0 end
