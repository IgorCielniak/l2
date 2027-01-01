# code in a text with no closing brace
import ../../../../stdlib/stdlib.sl
import ../../../../tests/general/import_helpers/text_def.sl

page a()
  don't {foo "}" x
end

[*] -> [* | int]
word main a 0 end
