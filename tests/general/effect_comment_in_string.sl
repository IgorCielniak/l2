# An effect in a string is the string's, not of the word whose line the string
# opens on or of the one after it.
import stdlib.sl

# A string that opens on the word's line.
[*] -> [*, addr:ptr | len:int]
word banner "banner
[*] -> [*, a:any, b:any | c:any]
" end

[*] -> [* | c:int]
word hash '#' end

word main
    banner puts
    "[*] -> [* | a:any]
" drop drop hash putc cr
    0
end
