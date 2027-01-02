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
import blk.sl
import lang/short_circuit.sl
import lang/is.sl
import smap.sl

# The entry of the section's key, or 0.
[*, ini:ptr, sa:ptr, sn:int, ka:ptr | kn:int] -> [* | entry:ptr]
word __ini_find
    let ini sa sn ka kn in
        ini da_data dup ini da_len cells + let at stop in
            while at stop < do
                at @ let e in
                    # (the lengths first: most entries differ in them)
                    e 24 + @ kn == and-if e 8 + @ sn == end
                    and-if e 16 + @ ka kn memeq end and-if e @ sa sn memeq end if e ret end
                end
                8 at+!
            end
        end
        0
    end
end

# The key's value in the section, or 0 0 0.
[*, ini:ptr, section_addr:ptr, section_len:int, key_addr:ptr | key_len:int] -> [*, addr:ptr in ini, len:int | found:bool]
word ini_get
    __ini_find dup 0 == if 0 0 ret end
    dup 32 + @ swap 40 + @ 1
end

# The number of keys (in all sections).
[* | ini:ptr] -> [* | n:int]
word ini_len da_len end

# Entry i: its section, key and value.
[*, ini:ptr | i:int] -> [*, sa:ptr in ini, sn:int, ka:ptr in ini, kn:int, va:ptr in ini | vn:int]
word ini_entry
    da_get let e in
        e @ e 8 + @ e 16 + @ e 24 + @ e 32 + @ e 40 + @
    end
end

# Frees the ini and its strings.
[* | own ini:ptr] -> [*]
word ini_free
    dup da_len for j in
        j over swap da_get
        dup @ over 8 + @ str_free
        dup 16 + @ over 24 + @ str_free
        dup 32 + @ over 40 + @ str_free
        hfree
    end
    da_free
end

# Stores a copy of the string in the entry's cells at offset.
[*, entry:ptr, offset:int, addr:ptr | len:int] -> [*]
word __ini_put
    str_copy let e off a n in
        e off + a !
        e off + 8 + n !
    end
end

# Sets the key (copies of the strings) and gives its entry.  seen: the
# entries there are, by the section's length in 8 bytes, its name and the key.
[*, ini:ptr, seen:Map(str ptr), sa:ptr, sn:int, ka:ptr, kn:int, va:ptr | vn:int] -> [*, ini:ptr | entry:ptr]
word __ini_set
    let ini seen:Map(str ptr) sa sn ka kn va vn in
        sn kn + 8 + blk_alloc let name in
            name sn !
            name 8 + sa sn memcpy + ka kn memcpy 2drop
            seen name sn kn + 8 + smap_find if
                let e in
                    e 32 + @ e 40 + @ str_free
                    e 32 va vn __ini_put
                    ini e
                end
            else
                drop
                48 halloc let e in
                    e 0 sa sn __ini_put
                    e 16 ka kn __ini_put
                    e 32 va vn __ini_put
                    seen name sn kn + 8 + e smap_set drop
                    ini e da_push e
                end
            end
            name sn kn + 8 + blk_free
        end
    end
end

# 1 for a trimmed line that is empty or a comment (; or #).
[*, addr:ptr | len:int] -> [* | bool]
word __ini_skip?
    0 == if drop 1 ret end
    u8@ is? [59 | 35]
end

# Reads INI text: the ini (free it with ini_free, also after an error),
# and 0, or the number of the first line that is none of the forms (from
# 1; the lines before it are read).
[*, addr:ptr | len:int] -> [*, own ini:ptr | err_line:int]
word ini_parse
    let a n in
        16 da_new 16 smap_new "" str_copy 0 0 1 0
        let ini seen sa sn last_ pos line res in
            begin
                pos n >= if break end
                a pos + n pos - 10 index_of_byte dup 0 < if drop n pos - end
                a pos + swap
                &pos over pos + 1 + !
                2dup trim
                let ra rn ta tn in
                    ta tn __ini_skip? not if
                        ta ra > last_ 0 != and if
                            # an indented line: the last value goes on
                            last_ 32 + @ last_ 40 + @
                            let va vn in
                                vn tn + 2 + strbuf_new
                                va vn strbuf_append 10 strbuf_append_char
                                ta tn strbuf_append strbuf_detach
                                va vn str_free
                                last_ 40 + swap ! last_ 32 + swap !
                            end
                        elif ta u8@ 91 == if
                            ta tn + 1 - u8@ 93 != tn 2 < or if line res! break end
                            sa sn str_free
                            ta 1 + tn 2 - trim str_copy sn! sa!
                            0 last_!
                        else
                            ta tn 61 index_of_byte ta tn 58 index_of_byte
                            2dup 0 < swap 0 < and if 2drop line res! break end
                            # the first of = and :
                            over 0 < if nip elif dup 0 >= if min else drop end
                            let eq in
                                ini seen sa sn
                                ta eq trim
                                ta eq + 1 + tn eq - 1 - trim
                                __ini_set last_! ini!
                            end
                        end
                    end
                end
                1 line+!
            again
            sa sn str_free
            seen smap_free
            ini res
        end
    end
end
