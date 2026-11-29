import stdlib.sl

# A compile-time word's values: a string literal is one.
# takes [* | a] -> [*]
word takes drop end compile-only

# helper [*] -> [*]
word helper "x" drop list-new drop takes swap drop end compile-only

# stringy [* | s] -> [*]
word stringy "x" 2drop drop end compile-only

word main 0 end
