# derive_json - what the words `derive json` makes call (derive.sl imports it
# when a type asks for json)

import stdlib.sl
import json.sl
import hma.sl

#_derive_new [* | size:int] -> [* | p:ptr]
# A zeroed block on the heap.
word _derive_new let n in n halloc dup n 0 memset_bytes end end

#_derive_from_int [*, node:ptr, low:int | high:int] -> [*, n:int | ok:flag]
# An integer from low to high.
word _derive_from_int
    let node low high in
        node json_type JSON_INT != if 0 0 ret end
        node json_int
        dup low < over high > or if drop 0 0 else 1 end
    end
end

#_derive_json_uint [* | n] -> [* | node:ptr]
# An unsigned 64-bit number.
word _derive_json_uint as int dup 0 < if uint>str json_parse else json_new_int end end

#_derive_from_uint [* | node:ptr] -> [*, n:int | ok:flag]
word _derive_from_uint
    let node in
        node json_type JSON_INT == if node json_int dup 0 >= ret end
        node json_type JSON_NUMBER != if 0 0 ret end
        # (one past 2^63 - 1 is kept as its text: digits that give it again)
        node json_str 0 let d:ptr n v in
            n for i in v 10 * d i + u8@ 48 - + v! end
            v uint>str d n streq if v 1 else 0 0 end
        end
    end
end
wrapping

#_derive_from_flag [* | node:ptr] -> [*, b:flag | ok:flag]
word _derive_from_flag dup json_bool swap json_type JSON_BOOL == end

#_derive_from_float [* | node:ptr] -> [*, x:float | ok:flag]
# A number, an integer too.
word _derive_from_float
    dup json_float swap json_type dup JSON_NUMBER == swap JSON_INT == or
end

#_derive_text [* | node:ptr] -> [* | s:str]
# A string's text, "" when it is none.
word _derive_text dup json_type JSON_STRING == if json_str else drop "" end end

#_derive_array? [*, node:ptr | n:int] -> [* | flag:flag]
# An array of n values.
word _derive_array? over json_type JSON_ARRAY == -rot swap json_len == and end

#_derive_json_enum [*, v | s:str] -> [* | node:ptr]
# An enum's value by its name, one that has none as a number.
word _derive_json_enum
    let v s:str in s nip if s json_new_str else v as int json_new_int end end
end

#_derive_json_bits [*, v | bit:ptr] -> [* | node:ptr]
# The names of v's bits (bit: the type's T.bit), then those without one as
# a number.
word _derive_json_bits
    json_new_array 0 let v bit out i in
        begin
            i bit call let b s:str in
                s nip 0 == if break end
                v b band if out s json_new_str json_push drop v b bxor v! end
            end
            i 1 + i!
        again
        v if out v json_new_int json_push drop end
        out
    end
end

#_derive_from_bits [*, node:ptr | bit:ptr] -> [*, v | ok:flag]
word _derive_from_bits
    0 let node bit v in
        node json_type JSON_ARRAY != if 0 0 ret end
        node json_len for k in
            node k json_at let e in
                e json_type JSON_INT == if e json_int else
                    0 let i in
                        begin
                            i bit call let b s:str in
                                s nip 0 == if 0 0 ret end
                                e _derive_text s streq if b break end
                            end
                            i 1 + i!
                        again
                    end
                end
                v bor v!
            end
        end
        v 1
    end
end
