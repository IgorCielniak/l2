# meta/default.sl - the metaprogram that compiles what its arguments say
#
#   l2s --metaprogram default app.sl -O2 -o app
#
# does what `l2s app.sl -O2 -o app` does.  It is where a metaprogram of
# one's own starts: a copy with the options of a project added, or a
# program that imports it and calls default-main once its own work is done:
#
#   import stdlib.sl
#   import meta/default.sl as default
#
#   word main
#       check-the-headers dup if ret end drop
#       default.default-args default.default-main
#   end
#
# (imported, its main is the importing program's: write `as`.)

import stdlib.sl
# (by its path: the project it is run in may have a build.sl of its own)
import stdlib/build.sl

# The program's arguments, a string list.
[*] -> [* | args:ptr]
word default-args
    strlist_new
    argc 1 - 0 max for i in i 1 + arg strlist_push end
end

# Runs the compiler on the arguments (a string list, without the program's
# name) as they are, on the program's terminal: its exit status.
[* | args:ptr] -> [* | status:int]
word default-main
    let sl in
        compilation-new
        sl strlist_len for i in sl i strlist_get compilation-argument end
        let c in
            c compilation-exec
            c compilation-free
        end
    end
end

[*] -> [* | status:int]
word main default-args default-main end
