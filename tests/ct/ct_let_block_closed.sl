import stdlib.sl

# A let block of compile-time code is closed at its end: a do after it has no while.
word foo
  1 let x in end
  do
end compile-only
compile-time foo
word main 0 end
