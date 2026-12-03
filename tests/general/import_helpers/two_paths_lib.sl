# Imports the standard library by a path of its own (not `stdlib.sl`):
# the same file as the importer's `import stdlib.sl`.
import ../../../stdlib/stdlib.sl

#two_paths_value [*] -> [* | n]
word two_paths_value 42 end
