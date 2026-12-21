import stdlib.sl

# An injected token with a space in it is one token (a word of that
# name), not two.
word pu end
word inj ct-parser-current "pu ts" token-with-lexeme list-new swap list-append ct-parser-inject end immediate

word main "hi" inj cr 0 end
