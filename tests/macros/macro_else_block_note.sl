import stdlib.sl

# An error in an else block of a macro's body: the note names the else.
macro m
  0 if 1 else 2
;
word q undefined2 end
word main 0 end
