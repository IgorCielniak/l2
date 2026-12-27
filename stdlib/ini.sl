# ini - reading INI files
#
#   "[server]\nport = 8080\nname: demo\n" ini_parse     # ini err_line
#   drop dup "server" "port" ini_get ...                # 8080 1
#   ini_free
#
# Lines are trimmed; empty ones and those starting with ; or # are
# skipped.  [name] starts a section (keys before the first are in the
# section ""), and key = value or key: value sets a key (at the first = or
# :, both sides trimmed; a key set again keeps its last value).  An
# indented line after a key continues its value on a new line.  Names are
# compared as they are, case and all.
#
# An ini is a dynamic array of entries, each 6 cells: section, key and
# value (addr len each, new strings), in the order the keys first came.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import arr.sl

#__ini_find [*, ini:ptr, sa:ptr, sn:int, ka:ptr | kn:int] -> [* | entry:ptr]
# The entry of the section's key, or 0.
word __ini_find
    let ini sa sn ka kn in
        0 ini da_len upto
            ini swap da_get
            dup @ over 8 + @ sa sn streq
            over 16 + @ 2 pick 24 + @ ka kn streq and
            if nip break end
            drop
        end
    end
end

#ini_get [*, ini:ptr, section_addr:ptr, section_len:int, key_addr:ptr | key_len:int] -> [*, addr:ptr, len:int | found:flag]
# The key's value in the section, or 0 0 0.
word ini_get
    __ini_find dup 0 == if 0 0 ret end
    dup 32 + @ swap 40 + @ 1
end

#ini_len [* | ini:ptr] -> [* | n:int]
# The number of keys (in all sections).
word ini_len da_len end

#ini_entry [*, ini:ptr | i:int] -> [*, sa:ptr, sn:int, ka:ptr, kn:int, va:ptr | vn:int]
# Entry i: its section, key and value.
word ini_entry
    da_get let e in
        e @ e 8 + @ e 16 + @ e 24 + @ e 32 + @ e 40 + @
    end
end

#ini_free [* | ini:ptr] -> [*]
# Frees the ini and its strings.
word ini_free
    dup da_len upto
        over swap da_get
        dup @ over 8 + @ str_free
        dup 16 + @ over 24 + @ str_free
        dup 32 + @ over 40 + @ str_free
        hfree
    end
    da_free
end

#__ini_put [*, entry:ptr, offset:int, addr:ptr | len:int] -> [*]
# Stores a copy of the string in the entry's cells at offset.
word __ini_put
    str_copy let e off a n in
        e off + a !
        e off + 8 + n !
    end
end

#__ini_set [*, ini:ptr, sa:ptr, sn:int, ka:ptr, kn:int, va:ptr | vn:int] -> [*, ini:ptr | entry:ptr]
# Sets the key (copies of the strings) and gives its entry.
word __ini_set
    let ini sa sn ka kn va vn in
        ini sa sn ka kn __ini_find
        dup if
            dup 32 + @ over 40 + @ str_free
            dup 32 va vn __ini_put
            ini swap ret
        end
        drop
        48 halloc
        dup 0 sa sn __ini_put
        dup 16 ka kn __ini_put
        dup 32 va vn __ini_put
        ini over da_push swap
    end
end

#__ini_skip? [*, addr:ptr | len:int] -> [* | flag:flag]
# 1 for a trimmed line that is empty or a comment (; or #).
word __ini_skip?
    0 == if drop 1 ret end
    u8@ dup 59 == swap 35 == or
end

#ini_parse [*, addr:ptr | len:int] -> [*, own ini:ptr | err_line:int]
# Reads INI text: the ini (free it with ini_free, also after an error),
# and 0, or the number of the first line that is none of the forms (from
# 1; the lines before it are read).
word ini_parse
    let a n in
        16 da_new "" str_copy 0 0 1 0
        with ini sa sn last pos line res in
            begin
                pos @ n >= if break end
                a pos @ + n pos @ - 10 index_of_byte dup 0 < if drop n pos @ - end
                a pos @ + swap
                pos over pos @ + 1 + !
                2dup trim
                let ra rn ta tn in
                    ta tn __ini_skip? not if
                        ta ra > last @ 0 != and if
                            # an indented line: the last value goes on
                            last @ 32 + @ last @ 40 + @
                            let va vn in
                                vn tn + 2 + strbuf_new
                                va vn strbuf_append 10 strbuf_append_char
                                ta tn strbuf_append strbuf_detach
                                va vn str_free
                                last @ 40 + swap ! last @ 32 + swap !
                            end
                        elif ta u8@ 91 == if
                            ta tn + 1 - u8@ 93 != tn 2 < or if res line @ ! break end
                            sa @ sn @ str_free
                            ta 1 + tn 2 - trim str_copy sn swap ! sa swap !
                            last 0 !
                        else
                            ta tn 61 index_of_byte ta tn 58 index_of_byte
                            2dup 0 < swap 0 < and if 2drop res line @ ! break end
                            # the first of = and :
                            over 0 < if nip elif dup 0 >= if min else drop end
                            let eq in
                                ini @ sa @ sn @
                                ta eq trim
                                ta eq + 1 + tn eq - 1 - trim
                                __ini_set last swap ! ini swap !
                            end
                        end
                    end
                end
                line 1 +!
            again
            sa @ sn @ str_free
            ini @ res @
        end
    end
end
