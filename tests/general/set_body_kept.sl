import stdlib.sl

# A body ct-definition-set-body sets may hold a defer, and the word keeps its
# effect comment (the warning: the new body leaves two values); a source
# ct-definition-register-source registers may mark a word runtime-only.

#w [*] -> [* | n]
word w 1 end
#v [*] -> [* | n]
word v 1 end

word fix
    "w" `defer "bye" puts end 2` ct-definition-set-body-by-name drop
    "v" `1 2` ct-definition-set-body-by-name drop
    "word rt 7 end\nruntime-only\n" ct-definition-register-source drop
end
compile-only
compile-time fix

word main w puti cr v puti cr drop rt puti cr 0 end
