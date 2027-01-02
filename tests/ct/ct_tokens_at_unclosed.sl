import stdlib.sl

# A text that compile-time code made has a string that is not closed: the error stands where the
# macro does, for the text is in no file.
word made
    ct-parser-consume let name in "1 \"two" name ct-tokens-at ct-parser-inject end
end immediate compile-only

word main made it 0 end
