# `import ... as`: an :asm word's comments may say `word 32` or `the word dup`
import stdlib.sl
import import_helpers/asm_words_lib.sl as m

[*] -> [* | int]
word main
    20 m.plus_one m.twice puti cr
    9 2 m.less puti cr
    0
end
