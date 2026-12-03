import stdlib.sl

# An error of an immediate word's own code after it took input is reported
# at the last token it took.
word probe ct-parser-consume drop nosuchword end immediate

word main probe 1 2 0 end
