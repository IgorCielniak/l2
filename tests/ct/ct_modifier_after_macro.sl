# immediate after a word is found while the word is read, wherever it stands: in the macro's
# text that makes the word, after it in the file, and after a word that makes the word
import stdlib.sl

macro in-text (name text) `[*] -> [*]
word $name $text puts end
immediate compile-only` emit ;
macro before (name text) `[*] -> [*]
word $name $text puts end` emit ;
macro only-modifier (x) `immediate compile-only` emit ;
macro two (a b) `before $a "first of two"
immediate compile-only
before $b "second of two"` emit ;

in-text one "in the macro's text"
one
before other "after it in the file"
immediate compile-only
other
two aa bb
immediate compile-only
aa bb
before last "no modifier: at run time"

[*] -> [*]
word maker "[*] -> [*] word made \"by a word\" puts end" "<maker>" ct-tokenizer-run ct-parser-inject end
immediate compile-only
maker
immediate compile-only
made

[*] -> [* | int]
word main last 0 end
