# errors - what the loaders and parsers of the library leave when a text is wrong
#
# `NAME.load`, `NAME.parse` of import_data.sl and peg.sl leave a text on top,
# empty when all went well.

import stdlib.sl

#exit_if_error [*, err:ptr | len:int] -> [*]
# Nothing for an empty text (what T.load leaves when all went well), else the
# text on stderr and the end of the program, status 1.
word exit_if_error
    dup 0 == if 2drop ret end
    "error: " ewrite_buf ewrite_buf ecr 1 exit
end
