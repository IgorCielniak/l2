# A with in a macro's body has its end looked for before its block is
# read, as in a definition: a struct's end is the struct's own.
macro mk () 1 2 with a b in struct Q end ;
word main 0 end
