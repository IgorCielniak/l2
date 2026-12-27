import stdlib.sl

# A comment that disagrees with the code.
[* | a:any] -> [* | b:any]
word bad dup end

# Branches that meet with different depths.
word branchy if 1 else 1 2 end end

# Returns with different effects.
word early dup 0 == if ret end drop end

# Reads deeper than its comment says.
[* | a] -> [* | a]
word deep over drop end

# A modifier line between the comment and the word.
[* | a:any] -> [*]
inline
word shown drop drop end

# Agrees with its comment: no warning.
[*, a:any | b:any] -> [* | sum:any]
word fine + end

# A side with `...` varies: not compared.
[*, ... | n:int] -> [*]
word many for drop end end

# A loop that changes the depth is not followed.
word grow 3 for 1 end end

# `while 1 do` never takes its exit branch.
word forever while 1 do 1 drop end end

# Recursion trusts the comment.
[* | n:int] -> [*]
word count dup 0 > if 1 - count else drop end end

# Never returns: exit ends the path.
word quit 0 exit end

word main 0 end
