import stdlib.sl

# A string literal's 0xFF byte is that byte (a \0 escape is apart from it),
# and a match on a string with a \0 compares its bytes (-O3 too).
word main
    "aÿb" drop 1 + u8@ puti cr
    "a\0b" drop 1 + u8@ puti cr
    "a\0b" nip puti cr
    "a\0b" match ["a\0b"] => "nul" ["a"] => "a" [_] => "other" end puts cr
    "a\0c" match ["a\0b"] => "nul" [_] => "other" end puts cr
    0
end
