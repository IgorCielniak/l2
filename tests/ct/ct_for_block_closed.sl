import stdlib.sl

# A for block of compile-time code is closed at its end: an else after it has no if.
word foo
  3 for end
  else
end compile-only
compile-time foo
word main 0 end
