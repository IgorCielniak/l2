# on_failure - a defer that runs only when its scope fails
#
#   import on_failure.sl
#
# A scope fails when a throw (`?fail` is one) leaves it or a `?ret` of a
# negative value: return an error with `ENOENT neg ?ret`, for a plain `ret`
# is a normal way out, whatever it returns, as are `end`, `break` and
# `continue` (a negative number there may be an ordinary result).
# (After a test: `if ENOENT neg ?ret drop end`; the drop is for the way on
# after a value that is not negative.)
#
#   #store_open [* | s:Store] -> [* | res:int]
#   # Opens the data file and its index: 0, or a negative errno and
#   # neither is open.
#   word store_open
#       let s:Store in
#           "data" O_RDWR 0 open_file ?ret s swap Store.data!
#           defer on-failure s Store.data@ close ignore end
#           "index" O_RDWR 0 open_file ?ret s swap Store.index!
#           0
#       end
#   end
#
# `on-failure` stands in a defer's body: what comes after it, to the body's
# `end`, runs only when the scope fails; what is before it runs always.  All
# else is as for any defer (docs/reference/locals.md): the scope is the
# innermost block of `let`, `with` or a loop, else the word; the latest
# defer runs first, those with and without on-failure in one order; one in an
# `if` runs only when that code ran it.  Every scope a `?ret` or a throw
# leaves fails.  A throw that a try inside the scope catches does not leave
# it.
#
# A generator or a task ended before it finished (gen_free, task_free, a
# group's end) leaves its scopes as a throw does: they fail.  An error that
# no try catches ends the program at once, with no defer run.
#
# At the normal ways out nothing is compiled for the code after on-failure.
# It needs no except.sl: `?ret` alone does without.

import core.sl

#on-failure [*] -> [*]
# Compile time, in a defer's body: the rest of it runs only when the scope
# fails (see the top of the file).
word on-failure
    ct-scope-exit
    dup nil? if
        drop "[on-failure-invalid] 'on-failure' outside a defer's body: write 'defer on-failure CODE end'" ct-parser-error
    end
    dup "throw" string-equal? swap "?ret" string-equal? or if ret end
    # (past the code: its block's end follows)
    ct-parser-collect-block 2drop
    list-new ct-parser-current list-append ct-parser-inject
end
immediate
compile-only
