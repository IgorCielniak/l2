import stdlib.sl

# A registered source that does not parse: the parse's own error, at the
# source.
word reg "word broken while end" ct-definition-register-source drop end
compile-time reg

word main 0 end
