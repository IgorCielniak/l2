# A struct in a let of a macro's body: a struct's end is the struct's own.
macro mk () 1 2 let a b in struct Q end ;
word main 0 end
