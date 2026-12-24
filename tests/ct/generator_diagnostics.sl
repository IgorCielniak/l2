# Compile-only words run inside a generator (a context of the compile-time
# VM of its own) say where they are: ct-diagnostic-note in one, before and
# after a yield and in a word it calls, a word first compiled there too.
import stdlib.sl
import gen.sl

word helper "from helper" ct-diagnostic-note end
compile-only

word noting
    "first" ct-diagnostic-note
    1 gen_yield
    helper
    "second" ct-diagnostic-note
    2 gen_yield
end
compile-only

word start
    &noting gen_new
    dup gen_next 2drop
    dup gen_next 2drop
    gen_free
    helper
    ct-diagnostic-list list-length int>string "notes: " swap string-append puts
end
compile-only
compile-time start

word main 0 end
