# immediate after a word is found while the word is read, wherever it stands: in the macro's
# text that makes the word, after it in the file, and after a word that makes the word.
# (A word that runs while it is read makes the number main prints.)
import stdlib.sl

[* | text:any] -> [*]
word make "<made>" ct-tokenizer-run ct-parser-inject end
compile-only

macro in-text (name text) `[*] -> [*]
word $name $text make end
immediate compile-only` emit ;
macro before (name text what) `[*] -> [*]
word $name $text $what end` emit ;
macro two (a b) `before $a "const THIRD 3" make
immediate compile-only
before $b "const FOURTH 4" make` emit ;

in-text one "const FIRST 1"
one
before other "const SECOND 2" make
immediate compile-only
other
two aa bb
immediate compile-only
aa bb
before last "no modifier: at run time" puts

[*] -> [*]
word maker "[*] -> [*] word made \"const FIFTH 5\" make end" "<maker>" ct-tokenizer-run ct-parser-inject end
immediate compile-only
maker
immediate compile-only
made

[*] -> [* | int]
word main FIRST puti SECOND puti THIRD puti FOURTH puti FIFTH puti cr last 0 end
