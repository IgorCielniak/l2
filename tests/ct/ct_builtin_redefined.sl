import stdlib.sl

# A definition of a built-in compile-time word's name: compile-time code
# still runs the built-in (unless the definition is immediate or
# compile-only); the program runs the definition.
word string-length drop 7 end

word measure "abc" string-length 3 == static-assert end compile-only
compile-time measure

word main
    "abc" string-length puti cr
    0
end
