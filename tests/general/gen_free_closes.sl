# gen_free of a generator that has not finished: its open defers, finally
# parts and arena-scopes run, the innermost first; what a defer throws, and
# the tries of the generator around it.
import stdlib.sl
import except.sl
import arena.sl
import gen.sl

[*, addr:ptr | n:int] -> [*]
word say "  " write_buf puts end

[* | n:int] -> [*]
word thr throw end

[* | err:ptr] -> [*]
word caught "caught " write_buf err_code puti cr end

# The generator, run to its first value (printed).
[* | fn:ptr] -> [* | gen:ptr]
word started gen_new dup gen_next drop puti cr end

# ---- Only defers (no try, no throw) ----

[* | n:int] -> [*]
word inner
    let n in
        defer "inner's defer " write_buf n puti cr end
        n gen_yield
        "not here" say
    end
end

[*] -> [*]
word defers
    defer "first" say end
    defer "second" say end
    3 for
        defer "loop " write_buf 0 loop-index puti cr end
        0 loop-index 1 == if 7 inner end
    end
    defer "not reached" say end
end

# ---- Tries, finally parts and arena-scopes between them ----

[*] -> [*]
word mixed
    defer "outermost" say end
    try
        try
            defer "in the try" say end
            arena-scope
                defer "in the arena-scope " write_buf arena_current 0 != puti cr end
                try
                    1 arena_redirect 100 alloc ignore
                    1 gen_yield
                finally
                    "inner finally" say
                end
            end
            "not here" say
        catch
            drop "no catch part" say
        end
        "not here" say
    finally
        "outer finally" say
        # (a try of its own is as ever)
        try 3 thr catch "caught in finally " write_buf puti cr end
    end
    "not here" say
end

[*] -> [*]
word dropping
    defer "dropping's" say end
    try 1 gen_yield end
    "not here" say
end

# Yields in a finally part, an error pending, and in a catch part.
[*] -> [*]
word in-finally
    defer "in-finally's" say end
    try
        try 9 thr catch drop defer "catch part's" say end 5 gen_yield end
    finally
        "finally" say
    end
end

[*] -> [*]
word pending
    defer "pending's" say end
    try 1 thr finally defer "finally's" say end 6 gen_yield "not here" say end
end

# ---- Errors ----

# Yields the value, its defer throws n.
[*, value:int | n:int] -> [*]
word throwing let v n in defer n thr end v gen_yield end end

[*] -> [*]
word two
    defer "two's first" say end
    defer 21 thr end
    defer "two's last" say end
    1 gen_yield
end

# The later error goes on.
[*] -> [*]
word replaced
    defer "replaced's" say end
    try 1 31 throwing finally 32 thr end
end

# A catch part is given a defer's error, and the generator goes on.
[*] -> [*]
word handles
    defer "handles'" say end
    try 1 41 throwing catch "handled " write_buf puti cr end
    "to its end" say
end

# ---- What runs nothing ----

[*] -> [*]
word new-one defer "not run" say end 1 gen_yield end

[*] -> [*]
word plain 1 gen_yield 2 gen_yield end

# ---- Generators in generators ----

# Holds a suspended generator, freed by its defer.
[*] -> [*]
word outer
    &defers gen_new
    let g in
        defer "outer frees" say g gen_free end
        g gen_next drop 10 + gen_yield
    end
end

# A loop left early, the generator freed in a defer.
[*] -> [* | value:any]
word first
    &mixed gen_new
    let g in
        defer g gen_free end
        g dup foreach ret end
        0
    end
end

[*] -> [*]
word arena-of
    arena-scope arena_current gen_yield end
end

word main
    "defers" puts &defers started gen_free
    "mixed" puts &mixed started gen_free
    "dropping" puts &dropping started gen_free
    "in a catch part" puts &in-finally started gen_free
    "in a finally part" puts &pending started gen_free
    "a defer throws" puts
    try &two started gen_free catch caught end
    &two started let g in try defer "around gen_free" say end g gen_free "not here" say catch caught end end
    "another throws" puts
    try &replaced started gen_free catch caught end
    "handled" puts &handles started gen_free
    "nothing to run" puts
    &new-one gen_new gen_free
    &plain started gen_free
    &plain started dup gen_next 2drop dup gen_next 2drop gen_free
    "nested" puts &outer started gen_free
    "left early" puts first puti cr
    "arenas" puts
    arena-scope
        arena_current
        &arena-of gen_new
        dup gen_next drop arena_current != puti cr
        gen_free
        arena_current == puti cr
    end
    arena_current as int puti cr
    # (nothing is left behind: at most 256 tries run at once)
    0 300 for &plain gen_new dup gen_next drop swap gen_free + end puti cr
    600 for &quiet gen_new dup gen_next 2drop gen_free end
    exc_depth puti cr
    0
end

[*] -> [*]
word quiet
    try try 1 gen_yield finally end finally try 1 thr catch drop end end
end
