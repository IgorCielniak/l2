import stdlib.sl

# A word named struct, cstruct or cunion: in a definition its name is a
# call of it, no struct (as a macro of the name is expanded).
word struct 3 end
word cstruct 4 end
macro cunion () `5` emit ;

word main
  struct puti cr
  cstruct puti cr
  cunion puti cr
end
