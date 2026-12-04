import stdlib.sl

# A name only mentioned (in another word's body) is no definition whose
# body can be set: the setter finds nothing, and the name stays unknown.
word other rf 1 end
word reg "rf" `5 2 +` ct-definition-set-body-by-name drop end
compile-time reg

word main rf puti cr 0 end
