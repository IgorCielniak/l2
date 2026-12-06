import stdlib.sl
import gvars.sl

# -O3 compiles words whose code it cannot follow cell by cell: a call
# through a word's address (r12 where the callee leaves it, the code after
# it as at -O2), pick at a depth not known, a variadic C function's call
# and a match on strings.

global zero

word sq dup * end
word two 2 end

#apply [*, x | xt] -> [* | y]
word apply call end

#twice [*, x | xt] -> [* | y]
word twice dup >r call r> call end

#each [*, n | xt] -> [*]
word each
    with n xt in
        0 while dup n @ < do
            dup xt @ call puti cr
            1 +
        end drop
    end
end

#vary [*, n | xt] -> [*]
# a value called for on one way, a constant on the other
word vary
    swap 0 > if call else drop 5 end puti cr
end

#loopcall [* | n] -> [*]
word loopcall
    0 swap for &two call + end puti cr
end

#mixed [* | n] -> [*]
# a call on one way only
word mixed
    dup 0 > if 1 &two call drop else 0 end + puti cr
end

#deep [* | k] -> [* | x]
word deep
    >r 10 20 30 40 r> zero @ + pick nip nip nip nip
end

extern int snprintf(char* buf, long size, const char* fmt, ...)

#formatted [*, a | b] -> [*]
word formatted
    64 alloc
    with a b buf in
        buf @ 64 "%ld-%ld" drop a @ b @ 2 snprintf puti cr
        buf @ 64 "%s!" drop "abc" drop 1 snprintf puti cr
        buf @ dup strlen write_buf cr
        buf @ 64 free
    end
end

#cmd [*, addr | len] -> [* | n]
word cmd
    match
        ["hi"] => 1
        ["bye" | "ciao"] => 2
        ["a much longer command name"] => 3
        ["exactly8"] => 4
        [""] => 5
        [*] when swap drop 1 == => 6
        [_] => 0
    end
end

word main
    5 &sq apply puti cr
    5 &two twice puti cr
    4 &sq each
    1 &two vary
    0 &two vary
    5 loopcall
    3 mixed
    0 3 for dup deep puti 32 putc 1 + end drop cr
    3 4 formatted
    "hi" cmd puti 32 putc "bye" cmd puti 32 putc "ciao" cmd puti 32 putc
    "a much longer command name" cmd puti 32 putc "a much longer command namE" cmd puti 32 putc
    "exactly8" cmd puti 32 putc "exactly9" cmd puti 32 putc "" cmd puti 32 putc
    "x" cmd puti 32 putc "hj" cmd puti cr
    0
end
