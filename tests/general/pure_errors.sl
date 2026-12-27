import stdlib.sl

# pure words that are not: each error names what is not pure.

[* | addr:ptr] -> [* | any]
word peek @ end
pure

[*, addr:ptr | any] -> [*]
word poke ! end
pure

[*, addr:ptr | len:int] -> [*]
word shout puts end
pure

[*] -> [* | list:ptr]
word items [ 1 2 ] end
pure

[* | int] -> [* | int]
word helper 1 + end

[* | int] -> [* | int]
word uses helper end
pure

# The string's address, not the local's.
[* | any] -> [* | y:any]
word str-at let x in &x "abc" drop @ nip end end
pure

[* | any] -> [* | y:any]
word local-ok let x in 1 x+! x end end
pure

word main 0 end
