import stdlib.sl

# A name only mentioned (in another word's body) is no definition whose
# body can be set: the setter says so.
word other rf 1 end
word reg "rf" `5 2 +` ct-def-set-body end
compile-time reg

word main rf puti cr 0 end
