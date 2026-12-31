import stdlib.sl

# A body ct-def-set-body sets may hold a defer, and the word keeps its
# effect; a source ct-def-register-source registers may mark a word
# runtime-only.

[*] -> [* | n:int]
word w 1 end
[*] -> [* | n:int]
word v 1 end

word fix
    "w" `defer "bye" puts end 2` ct-def-set-body
    "v" `3` ct-def-set-body
    "word rt 7 end\nruntime-only\n" ct-def-register-source drop
end
compile-only
compile-time fix

word main w puti cr v puti cr rt puti cr 0 end
