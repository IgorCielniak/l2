import stdlib.sl

# A body that does not parse: its error, at the body, with the
# compile-time stack that set it.
word rf 1 end
word reg "rf" `1 while 2` ct-definition-set-body-by-name drop end
compile-time reg

word main rf puti cr 0 end
