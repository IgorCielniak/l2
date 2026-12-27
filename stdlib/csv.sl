# csv - comma-separated values (RFC 4180)
#
#   "name,qty\n\"a, b\",2\n" csv_parse        # rows
#   dup 1 da_get 0 strlist_get ...             # the text a, b
#   csv_free
#
#   64 strbuf_new  strlist_new "x" strlist_push "say \"hi\"" strlist_push
#   csv_append_row ...                         # x,"say ""hi"""\n
#
# Parsing gives a dynamic array (dyn_arr.sl) of rows, each a string list
# (str.sl) of fields; every field is a new string, freed with the rest by
# csv_free.  A field in double quotes may hold commas, newlines and ""
# for a quote; lines may end in \n or \r\n, and an empty last line is no
# row.  The separator is a comma, or any byte with csv_parse_sep.

import stdlib.sl
import strbuf.sl
import str.sl
import dyn_arr.sl
import arr.sl

#__csv_run [*, addr:ptr, len:int | sep:int] -> [* | n:int]
# How many bytes there are before the first separator, newline or carriage
# return (len when there is none).
:asm __csv_run [*, addr:ptr:rsi, len:int:rcx | sep:int:rdx] -> [* | n:int:rax] {
    ; rax the place, edi its byte: most are over 13, so two tests each
    xor eax, eax
    jmp .check
.byte:
    movzx edi, byte [rsi + rax]
    cmp rdi, rdx
    je .done
    cmp edi, 13
    ja .next
    je .done
    cmp edi, 10
    je .done
.next:
    inc rax
.check:
    cmp rax, rcx
    jl .byte
.done:
}
;

#__csv_quoted [*, a:ptr, n:int, i:int, sep:int | sb:ptr] -> [* | i:int]
# Reads the field whose opening quote is just before i into sb: up to the
# closing one ("" is a quote), then what follows it as it is; the place of
# the byte that ends the field (n at the end of the text).
word __csv_quoted
    let a n i sep sb in
        begin
            a i + n i - 34 index_of_byte let k in
                k 0 < if sb a i + n i - 0 max strbuf_append drop n ret end
                sb a i + k strbuf_append drop
                i k + 1 + i!
            end
            i n < if a i + u8@ 34 == else 0 end not if break end
            sb 34 strbuf_append_char drop
            i 1 + i!
        again
        a i + n i - sep __csv_run let k in
            sb a i + k strbuf_append drop
            i k +
        end
    end
end

#csv_parse_sep [*, addr:ptr, len:int | sep:int] -> [* | own rows:ptr]
# Parses the text with sep between fields: the rows (free them with
# csv_free).
word csv_parse_sep
    with a n sep in
        16 da_new strlist_new 0
        with rows row i in
            begin
                # a field: the bytes up to its end, or a quoted one
                i @ n @ < if a @ i @ + u8@ 34 == else 0 end if
                    32 strbuf_new let sb in
                        a @ n @ i @ 1 + sep @ sb __csv_quoted i swap !
                        sb strbuf_detach
                    end
                    1
                else
                    a @ i @ + n @ i @ - sep @ __csv_run
                    a @ i @ + over str_copy
                    rot dup i swap +!
                end
                let s:str some in
                    i @ n @ >= if
                        # the last field, unless the text ended with its line
                        some row @ strlist_len or if
                            row @ s strlist_push rows @ swap da_push rows swap !
                        else
                            s str_free
                            row @ strlist_free
                        end
                        break
                    end
                    row @ s strlist_push row swap !
                    a @ i @ + u8@ dup sep @ == if
                        drop
                    else
                        # \r\n or \n (or a \r) ends the row
                        13 == if
                            i @ 1 + n @ < if a @ i @ + 1 + u8@ 10 == if i 1 +! end end
                        end
                        rows @ row @ da_push rows swap !
                        strlist_new row swap !
                    end
                    i 1 +!
                end
            again
            rows @
        end
    end
end
must-use

#csv_parse [*, addr:ptr | len:int] -> [* | own rows:ptr]
# csv_parse_sep with a comma.
word csv_parse 44 csv_parse_sep end
must-use

#csv_free [* | rows:ptr] -> [*]
# Frees the rows, their fields and the strings in them.
word csv_free
    dup da_len upto
        over swap da_get
        dup strlist_len upto over swap strlist_get str_free end
        strlist_free
    end
    da_free
end

#strbuf_append_csv_field [*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
# Appends a field, in double quotes (each " doubled) when it holds a
# comma, a quote, a newline or a carriage return.
word strbuf_append_csv_field
    with sb a n in
        a @ n @ 34 index_of_byte 0 < if
            a @ n @ 44 __csv_run n @ >= if sb @ a @ n @ strbuf_append ret end
        end
        sb @ 34 strbuf_append_char drop
        begin
            # up to a quote and the quote, then that again
            a @ n @ 34 index_of_byte let k in
                k 0 < if break end
                sb @ a @ k 1 + strbuf_append 34 strbuf_append_char drop
                a k 1 + +! n k 1 + neg +!
            end
        again
        sb @ a @ n @ strbuf_append 34 strbuf_append_char
    end
end

#csv_append_row [*, sb:ptr | fields:ptr] -> [* | sb:ptr]
# Appends a string list as one row: the fields with commas between them,
# then \n.
word csv_append_row
    with sb fields in
        fields @ strlist_len upto
            dup if sb @ 44 strbuf_append_char drop end
            sb @ fields @ rot strlist_get strbuf_append_csv_field drop
        end
        sb @ 10 strbuf_append_char
    end
end
