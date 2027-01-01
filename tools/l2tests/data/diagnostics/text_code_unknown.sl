# an unknown word in a text's code: its place, after a quote and a string
import ../../../../stdlib/stdlib.sl
import ../../../../tests/general/import_helpers/text_def.sl

page a()
  don't "x" {nosuch}
end

[*] -> [* | int]
word main a 0 end
