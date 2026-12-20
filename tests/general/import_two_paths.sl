import stdlib.sl
import import_helpers/two_paths_lib.sl

# A file imported by two paths (`stdlib.sl` here, ../../../stdlib/stdlib.sl
# in the helper) is one file, read once: l2c read it again (each of its
# words redefined, with a warning) where the Python compiler did not.

word main two_paths_value puti cr 0 end
