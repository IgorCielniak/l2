# A Dec that is none: a message, not a fault.
import stdlib.sl
import decimal.sl
word main
    0 as Dec dec_free
    "1,5" dec_parse drop dec_to_str puts
    0
end
