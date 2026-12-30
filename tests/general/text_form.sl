# A form with `text` in its body (ct-parser-register-definition-form
# "page NAME text"): text with quotes, a # and a \ in it, code in { }, the
# places of the text's characters, and names with prefixes in the code.
import stdlib.sl
import import_helpers/text_def.sl
import import_helpers/text_pages.sl as P

[*] -> [* | str]
word who "it's me" end

page first()
<p class="a">don't "quote" \n # {{ } { x
{who puts}</p> @
end

page empty()
end

# (a name of P's)
[*] -> [*]
word hello "mine" puts end

[*] -> [* | int]
word main first empty P.both hello 0 end
