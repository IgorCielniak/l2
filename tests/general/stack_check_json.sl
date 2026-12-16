import stdlib.sl

# --diagnostics-format json: the stack checkers' warnings are records with
# their code and the place of the word (or of the call).
#twice [* | a] -> [* | b]
word twice
    dup + 1
end

word main
    3 twice
    drop drop drop
    0
end
