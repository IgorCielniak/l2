# a text whose `end` is not at its column
import ../../../../stdlib/stdlib.sl
import ../../../../tests/general/import_helpers/text_def.sl

page a()
  don't
 end

[*] -> [* | int]
word main 0 end
