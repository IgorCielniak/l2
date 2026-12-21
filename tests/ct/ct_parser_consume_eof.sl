import stdlib.sl

# A macro reading past the input's end: ct-parser-consume's error.
macro eat ct-parser-consume drop ;
word main 0 end
eat
