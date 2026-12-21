import stdlib.sl

# A string match whose first clause tests no value ([*] with a guard): its
# value is a string's two cells, as the later clauses' patterns say.
word f
    match
        [*] when nip 0 == => "empty"
        ["a"] => "A"
        [_] => "other"
    end puts
end

word main "" f "a" f "b" f 0 end
