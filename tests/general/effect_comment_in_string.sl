# A word's line is read for its effect comment from its keyword on, past
# its string and character literals: a `#name [...] -> [...]` in a string
# there is the string's (it gave a false stack-effect warning), and a
# comment after them is still the word's.
import stdlib.sl

#banner [*] -> [*, addr | len]
# A string that opens on the word's line.
word banner "#banner [*] -> [* | a | b | c]
banner" end

word hash '#' end # [*] -> [* | c]

word main
    banner puts
    "#x [*] -> [* | a]" drop drop hash putc cr
    0
end
