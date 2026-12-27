# An immediate word in a text that is read on its own (a compile-only word's
# body, the text of an eval) sees the tokens before it, also those another
# immediate word read, and can go back to where it began.
import stdlib.sl

#token-of [* | text] -> [* | tok]
word token-of ct-parser-current swap token-with-lexeme end
compile-only

#before [*] -> [*]
# A string of the three tokens before it, and itself.
word before
    ct-parser-get-pos let p in
        p 4 - 0 max p ct-parser-slice let l in
            "\"<" l list-length for i in l i list-get token-lexeme string-append " " string-append end ">\"" string-append
            let text in list-new text token-of list-append ct-parser-inject end
        end
    end
end
immediate compile-only

#skip-one [*] -> [*]
# Takes the token after it, a number, and reads one more in its place.
word skip-one
    ct-parser-consume token-lexeme try-string>int drop 1 + int>string
    let text in list-new text token-of list-append ct-parser-inject end
end
immediate compile-only

#read-twice [*] -> [*]
# Takes two tokens, goes back to them.
word read-twice
    ct-parser-get-pos ct-parser-consume drop ct-parser-consume drop ct-parser-set-pos drop
end
immediate compile-only

#never-read [*] -> [*]
# Code for 1: there are tokens before it, and none between two places that are
# the same.
word never-read
    ct-parser-get-pos let p in
        0 p ct-parser-slice list-length 0 > p p ct-parser-slice list-length + int>string
        let text in list-new text token-of list-append ct-parser-inject end
    end
end
immediate compile-only

#same [*, text | expected] -> [*]
# Compile-time code found the text (else an error).
word same string-equal? static-assert end
compile-only

#at-compile-time [*] -> [*]
word at-compile-time
    11 22 before "<end 11 22 before >" same +
    skip-one 40 before "<skip-one 40 41 before >" same +
    read-twice 5 6 before "<read-twice 5 6 before >" same + +
    never-read + 86 == static-assert
end
compile-only

compile-time at-compile-time

#first-token [*] -> [*]
word first-token before drop never-read 1 == static-assert end
compile-only

compile-time first-token

word main
    11 22 before puts +
    skip-one 40 before puts +
    read-twice 5 6 before puts + +
    never-read + puti cr
    0
end
