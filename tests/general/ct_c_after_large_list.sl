# What compile-time code made before its first C call is there after it: a
# list of 600000 numbers (larger than the tables' small pages hold), a
# string and the list's own copy, read again when C has run, by L2 and (the
# string) by C.
import stdlib.sl

extern long strlen(const char* s)

#literal [* | n] -> [*]
# n put in the program where the immediate word calling it stands.
word literal
    ct-parser-current swap int>string token-with-lexeme
    list-new swap list-append ct-parser-inject
end compile-only

#numbers [* | n:int] -> [* | list]
# The numbers from n down to 1.
word numbers
    list-new swap
    for r@ list-append end
end compile-only

#sum [* | list] -> [* | n:int]
word sum
    0 swap
    dup list-length for
        dup r@ 1 - list-get rot + swap
    end
    drop
end compile-only

#LARGE [*] -> [*]
# The list's sum before the call and after it, the same.
word LARGE
    600000 numbers
    dup sum
    "a string of the compiler's" strlen
    2 pick sum
    let list before n after in
        before after == before 180000300000 == and if n else 0 end
        list list-length 600000 == if 1000 + end
    end
    literal
end
immediate compile-only

word main
    LARGE puti cr
    0
end
