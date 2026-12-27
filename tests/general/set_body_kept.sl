import stdlib.sl

# A body ct-definition-set-body sets may hold a defer, and the word keeps its
# effect; a source ct-definition-register-source registers may mark a word
# runtime-only.

[*] -> [* | n:int]
word w 1 end
[*] -> [* | n:int]
word v 1 end

word fix
    "w" `defer "bye" puts end 2` ct-definition-set-body-by-name drop
    "v" `3` ct-definition-set-body-by-name drop
    "word rt 7 end\nruntime-only\n" ct-definition-register-source drop
end
compile-only
compile-time fix

word main w puti cr v puti cr rt puti cr 0 end
