import stdlib.sl

# A name ct-definition-predeclare-all registered once is not registered
# again by a later one, even after its own definition: compile-time code
# between that and the name's next definition runs the one it has.
word a ct-definition-predeclare-all end compile-time a
word later 8 end
word b ct-definition-predeclare-all end compile-time b
word c later 8 == static-assert end compile-only compile-time c
word later 9 end

word main later puti cr 0 end
