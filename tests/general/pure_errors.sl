import stdlib.sl

# pure words that are not: each error names what is not pure.

#peek [* | addr] -> [* | x]
word peek @ end
pure

#poke [*, addr | x] -> [*]
word poke ! end
pure

#shout [*, addr | len] -> [*]
word shout puts end
pure

#items [*] -> [* | list]
word items [ 1 2 ] end
pure

#helper [* | x] -> [* | x]
word helper 1 + end

#uses [* | x] -> [* | x]
word uses helper end
pure

#str-at [* | x] -> [* | y]
# The string's address, not the local's.
word str-at with x in x "abc" drop @ nip end end
pure

#local-ok [* | x] -> [* | y]
word local-ok let x in x 1 + x! x end end
pure

word main 0 end
