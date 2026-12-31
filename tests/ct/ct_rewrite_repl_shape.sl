import stdlib.sl

# A replacement naming a sequence capture as one token: the message names
# the capture and the reference to write.
word setup
  list-new "a" list-append "$x*" list-append
  list-new "$x" list-append
  "grammar" nil ct-rewrite-add drop
end
compile-time setup

word main 0 end
