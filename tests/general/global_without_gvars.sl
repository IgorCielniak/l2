import stdlib.sl

# `global` comes from gvars.sl, which is not imported: the error points at
# the `global` line and names the import.

global seed

word rnd
    seed @ 1 +
end

word main
    rnd puti cr
    0
end
