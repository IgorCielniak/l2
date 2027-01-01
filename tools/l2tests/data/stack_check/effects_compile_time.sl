import stdlib.sl

# A compile-time word's values: a string literal is one.
[* | a:any] -> [*]
word takes drop end compile-only

[*] -> [*]
word helper "x" drop list-new drop takes swap drop end compile-only

[* | s:any] -> [*]
word stringy "x" 2drop drop end compile-only

word main 0 end
