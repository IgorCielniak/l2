import stdlib.sl

# A body set from compile-time code replaces the word's without a
# redefinition warning (it is no new definition).
word rf 1 end
word reg "rf" `5 2 +` ct-def-set-body end
compile-time reg

word main rf puti cr 0 end
