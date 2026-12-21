import stdlib.sl

# A `{ }` list's `:N` size suffix is read only when N is an integer: a word
# whose name starts with ':' after the list is that word, called.
word :x 5 end

word main
    { 1 2 } :x puti cr drop
    { 1 2 }:4 24 + @ puti cr
    { 'a' -1 } 8 + @ puti cr
    0
end
