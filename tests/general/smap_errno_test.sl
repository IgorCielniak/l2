import stdlib.sl
import smap.sl
import errno.sl
import str.sl

# smap.sl's string-keyed map (owned and borrowed keys, growth, removal,
# reuse of removed slots) and errno.sl's names and messages.

# Adds the value to the global total.
global total
[*, ka:any, kn:any | v:int] -> [*]
word each_sum nip nip total swap +! end

# Writes the key's value and found flag.
[*, sm:ptr, addr:ptr | len:int] -> [* | sm:ptr]
word get 2 pick -rot smap_find swap puti space puti space end

word main
    4 smap_new
    "one" 1 smap_set "two" 2 smap_set "three" 3 smap_set
    "two" 22 smap_set
    dup smap_len puti space
    "two" get "four" get
    dup "one" smap_contains? puti dup "" smap_contains? puti space
    "" 0 smap_set "" get cr

    # growth past the first table, then every key back (int>str's buffer
    # is static: the map keeps copies)
    1000 for j in
        j dup int>str let i ka kn in ka kn i smap_set end
    end
    dup smap_len puti space
    0 1000 for j in
        j dup int>str let i ka kn in
            swap dup ka kn smap_find swap i == and rot +
        end
    end
    puti space
    # removal leaves the rest findable; a removed key can come back
    500 for j in
        j int>str let ka kn in ka kn smap_remove drop end
    end
    "7" smap_remove puti space
    dup smap_len puti space
    "700" get "7" get
    "7" 77 smap_set "7" get
    0 total! dup as Map(str int) foreach each_sum end total @ puti cr
    smap_clear dup smap_len puti dup smap_empty? puti cr
    smap_free

    # borrowed keys: the map keeps the caller's addresses
    0 smap_new_borrowed "k" 5 smap_set "k" get cr smap_free

    2 errno_name puts -2 errno_name puts 110 errno_name puts 9999 errno_name puts
    2 strerror puts -13 strerror puts 11 strerror puts 9999 strerror puts
    ENOENT puti space EAGAIN puti space EWOULDBLOCK puti space ETIMEDOUT puti cr
    0
end
