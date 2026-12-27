# Generators with tries, defers and arena-scopes of their own: what a
# generator has open while it is suspended is not its caller's, and what it
# throws goes on from the gen_next that ran it.
import stdlib.sl
import except.sl
import arena.sl
import gen.sl

#thr [* | n] -> [*]
word thr throw end

#deferring [*] -> [*]
word deferring
    defer "  deferring left" puts end
    argc 100 > if 1 thr end
    1 gen_yield
    2 gen_yield
end

# A throw in the caller, inside a try opened before the generator ran and
# after: the suspended generator's defer waits for its own end.
word caller-throws
    "caller throws" puts
    &deferring gen_new
    try dup gen_next 2drop 5 thr catch "caught " write_buf puti cr end
    try 6 thr catch "caught " write_buf puti cr end
    "resumed" puts
    dup gen_next puti cr puti cr
    dup gen_next puti cr puti cr
    gen_free
end

#throwing [*] -> [*]
word throwing
    defer "  throwing left" puts end
    1 gen_yield
    7 thr
end

#using [* | fn] -> [*]
# Frees its generator in a defer, which a throw from the generator runs.
word using
    gen_new
    let g in
        defer g gen_free "  freed" puts end
        begin g gen_next not if drop ret end "  value " write_buf puti cr again
    end
end

word generator-throws
    "generator throws" puts
    try &throwing using catch "caught " write_buf puti cr end
    &throwing gen_new
    dup gen_next 2drop
    try dup gen_next 2drop catch "caught " write_buf puti cr end
    dup gen_done? puti cr
    dup gen_next puti cr puti cr
    gen_free
end

#outer-gen [*] -> [*]
# Drives a generator that throws, one try of its own around the first.
word outer-gen
    defer "  outer-gen left" puts end
    try &throwing using catch 100 + gen_yield end
    10 gen_yield
    &throwing using
end

word nested
    "nested" puts
    &outer-gen gen_new
    try
        begin dup gen_next not if drop break end puti cr again
    catch
        "caught " write_buf puti cr
    end
    dup gen_done? puti cr
    gen_free
    exc_depth puti cr
end

#trying [*] -> [*]
# Yields inside its own try, then throws to it, then to its caller.
word trying
    try 1 gen_yield 8 thr catch gen_yield end
    try 2 gen_yield finally "  finally" puts 3 gen_yield end
    9 thr
end

word own-tries
    "own tries" puts
    &trying gen_new
    dup gen_next drop puti cr
    # (each resume inside another try than the last)
    try dup gen_next drop puti cr catch "wrong " puts drop end
    try try dup gen_next drop puti cr catch "wrong " puts drop end catch "wrong " puts drop end
    try dup gen_next drop puti cr 4 thr catch "caught " write_buf puti cr end
    try dup gen_next 2drop catch "caught " write_buf puti cr end
    gen_free
    exc_depth puti cr
end

#pending [* | n] -> [*]
# Yields in a finally part with its error n pending.
word pending
    let n in try n thr finally 0 gen_yield end end
end

word finallys
    "finally parts" puts
    &pending 21 gen_new_arg &pending 22 gen_new_arg
    let a b in
        try
            try 20 thr finally a gen_next 2drop b gen_next 2drop end
        catch "caught " write_buf puti cr end
        try a gen_next 2drop catch "caught " write_buf puti cr end
        try b gen_next 2drop catch "caught " write_buf puti cr end
        a gen_free b gen_free
    end
end

#in-arena [*] -> [*]
word in-arena
    arena_current gen_yield
    arena-scope
        arena_current gen_yield
        arena_current gen_yield
    end
    arena_current gen_yield
end

word arenas
    "arenas" puts
    &in-arena gen_new
    let g in
        g gen_next drop 0 == puti cr
        g gen_next drop
        arena_current 0 == puti cr
        arena-scope
            arena_current over != puti cr
            g gen_next drop over == puti cr
            arena_current over != puti cr
            g gen_next drop arena_current == puti cr
        end
        drop
        g gen_next puti cr drop
        g gen_free
    end
    arena_current as int puti cr
end

# Generators freed inside their tries and finally parts give those back
# (at most 256 run at once).
word freed-early
    "freed early" puts
    300 for &trying gen_new dup gen_next 2drop gen_free end
    300 for &pending 1 gen_new_arg dup gen_next 2drop gen_free end
    try 3 thr catch "caught " write_buf puti cr end
end

word main
    caller-throws
    generator-throws
    nested
    own-tries
    finallys
    arenas
    freed-early
    0
end
