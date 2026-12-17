# bigint.sl: add, sub, mul, floored divmod (Python's), cmp, big_to_int,
# big_from_int, big_pow and big_parse, checked against Python.
import stdlib.sl
import hma.sl
import strbuf.sl
import bigint.sl

word show big_to_str 2dup write_buf str_free 32 putc end
word p dup show big_free end

word main
    "1000000000000000000" big_parse drop "1" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "25045589361209097715567576400" big_parse drop "-98765432109876543210" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "5112513323360" big_parse drop "-98765432109876543210" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "1000000000000000000000000000000000001" big_parse drop "-1" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "665418619334437795903030998218145195862228834" big_parse drop "2975160916184875350292331831726987" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "1000000000000000000" big_parse drop "203000915916172598744116287" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "551314241661842943695953355010435415572" big_parse drop "-9223372036854775808" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "-9223372036854775809" big_parse drop "-1" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "9223372036854775808" big_parse drop "-9223372036854775809" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "0" big_parse drop "1000000000000000000000000000000000001" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "203000915916172598744116287" big_parse drop "999999999" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "1000000000" big_parse drop "9223372036854775807" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "5112513323360" big_parse drop "999999999" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "0" big_parse drop "1" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "999999999999999999" big_parse drop "-694532398426659463874" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "25045589361209097715567576400" big_parse drop "-1000000000" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "551314241661842943695953355010435415572" big_parse drop "85459552443022225308" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "1000000000000000000" big_parse drop "999999999999999999" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "-2885073838606059783425523449465" big_parse drop "1000000000000000000" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "84164293617063659225523094884006" big_parse drop "203000915916172598744116287" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "1000000000" big_parse drop "1000000000000000000000000000000000001" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "2975160916184875350292331831726987" big_parse drop "-98765432109876543210" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "999999999" big_parse drop "-98765432109876543210" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "1000000000000000000000000000000000001" big_parse drop "1000000000000000000" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "0" big_parse drop "-9223372036854775808" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "-55015051777462698098883556" big_parse drop "-694532398426659463874" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "665418619334437795903030998218145195862228834" big_parse drop "9223372036854775808" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "-97" big_parse drop "0" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "1000000000000000000" big_parse drop "-1000000000" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "-98765432109876543210" big_parse drop "-55015051777462698098883556" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "-968454192844731607479210644967326046852947" big_parse drop "2975160916184875350292331831726987" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "665418619334437795903030998218145195862228834" big_parse drop "999999999" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "1" big_parse drop "1000000000" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "1000000000000000000" big_parse drop "999999999999999999" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "-9223372036854775808" big_parse drop "0" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "203000915916172598744116287" big_parse drop "-968454192844731607479210644967326046852947" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "-9223372036854775809" big_parse drop "83812" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "9223372036854775808" big_parse drop "-98765432109876543210" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "-1" big_parse drop "-1" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    "-1" big_parse drop "1000000000000000000" big_parse drop
    with a b in a @ b @ big_add p a @ b @ big_sub p a @ b @ big_mul p a @ b @ big_cmp puti 32 putc
        b @ big_zero? not if a @ b @ big_divmod swap p p else "- - " write_buf end
        a @ big_to_int swap puti puti 32 putc a @ big_sign puti cr a @ big_free b @ big_free end
    -5 big_from_int p cr
    0 big_from_int p cr
    9223372036854775807 big_from_int p cr
    -9223372036854775807 1 - big_from_int p cr
    "7" big_parse drop dup 100 big_pow p big_free cr
    "-3" big_parse drop dup 5 big_pow p big_free cr
    "" big_parse puti puti cr
    "-" big_parse puti puti cr
    "12a" big_parse puti puti cr
    "+" big_parse puti puti cr
    " 1" big_parse puti puti cr
    "+42" big_parse drop p cr
    "-0" big_parse drop p cr
    "1" big_parse drop "0" big_parse drop 2dup big_divmod puti puti cr big_free big_free
    halloc_count puti cr
    0
end
