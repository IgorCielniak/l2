# uuid.sl: uuid4's version and variant bits, its text, and uuid_parse of
# good and bad text.
import stdlib.sl
import strbuf.sl
import uuid.sl
word main
    16 alloc with b in
        uuid4 2dup b @ uuid_parse puti 32 putc dup puti cr str_free
        b @ 6 + c@ 4 shr puti b @ 8 + c@ 6 shr puti cr
        uuid4 uuid4 with a1 n1 a2 n2 in a1 @ n1 @ a2 @ n2 @ streq puti cr a1 @ n1 @ str_free a2 @ n2 @ str_free end
        "0F8FAD5B-D9CB-469F-A165-70867728950E" b @ uuid_parse puti b @ uuid_format 2dup puts str_free
        "0f8fad5bxd9cb-469f-a165-70867728950e" b @ uuid_parse puti
        "0f8fad5b-d9cb-469f-a165-7086772895" b @ uuid_parse puti
        "0f8fad5b-d9cb-469f-a165-70867728950g" b @ uuid_parse puti cr
        b @ 16 free
    end
    0
end
