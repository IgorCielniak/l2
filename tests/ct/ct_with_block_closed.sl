import stdlib.sl

# A with block of compile-time code is closed at its end: a do after it has no while.
word foo
  1 with x in end
  do
end compile-only
compile-time foo
word main 0 end
