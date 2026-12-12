import stdlib.sl

# A clone's or a rename's new name is one a definition could declare.
word helper 40 + end
word setup "helper" "one two" ct-definition-clone-by-name drop drop end
compile-time setup

word main 0 end
