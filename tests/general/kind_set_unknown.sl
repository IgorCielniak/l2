# A kind that is none in the effect compile-time code gives a word: the
# warning is shown at the word, as the text of the effect is in no file.
import stdlib.sl

word drop-it drop end
word mk "drop-it" "[* | x:f64] -> [*]" ct-definition-set-kinds drop end
compile-only
compile-time mk

word main 1 drop-it 0 end
