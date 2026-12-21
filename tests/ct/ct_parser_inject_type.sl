import stdlib.sl

# ct-parser-inject takes tokens: a string in the list is an error naming
# its index and kind.
word inj list-new "puts" list-append ct-parser-inject end immediate

word main "hi" inj 0 end
