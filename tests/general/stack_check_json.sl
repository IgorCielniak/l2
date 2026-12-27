import stdlib.sl

# --diagnostics-format json: what the stack checkers find are records with
# their code and the place of the effect (or of the call).
[* | a:int] -> [* | b:any]
word twice
    dup + 1
end

word main
    3 twice
    drop drop drop
    0
end
