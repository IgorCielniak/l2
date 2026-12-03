import stdlib.sl

# A definition named as a built-in form (with, label, struct, ...) shadows
# it, as any word: later uses call the definition.  Its own body still
# reads the form.
word with
    with v in v @ 1 + end
end

word main
    41 with puti cr
    0
end
