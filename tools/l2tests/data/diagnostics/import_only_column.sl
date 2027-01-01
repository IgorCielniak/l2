# An error after names an import ... only renames: its column as written.
import stdlib.sl
import import_only_column/lib.sl only api
word main api puti cr api nosuch 0 end
