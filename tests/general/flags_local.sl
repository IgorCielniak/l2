import stdlib.sl
# A line starting with a word or local named flags is code: the flags
# directive takes a string (or a -flag).
word main
    7 with flags in
        flags @ puti cr
    end
    0
end
