import stdlib.sl
import import_helpers/two_paths_lib.sl

# A file imported by two paths (`stdlib.sl` here, ../../../stdlib/stdlib.sl
# in the helper) is one file, read once: its words are not
# defined again, with a warning for each.

word main two_paths_value puti cr 0 end
