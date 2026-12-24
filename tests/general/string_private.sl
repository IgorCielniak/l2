# The text of a string is not the file's code: nothing in it is private or
# renamed by an alias, and a lone quote in an assembly comment starts none.
import stdlib.sl
import import_helpers/string_private.sl as S
word main S.src write_buf S.hid puti S.asmc puti cr 0 end
