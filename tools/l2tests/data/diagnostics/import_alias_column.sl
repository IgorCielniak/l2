# An error in a file imported with an alias: its column in the file as
# written (the names the alias renames are longer in the text read).
import stdlib.sl
import import_alias_column/lib.sl as L
word main L.api 0 end
