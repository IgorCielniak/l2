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

#csv_parse_sep [*, addr:ptr, len:int | sep:int] -> [* | rows:ptr]
# Parses the text with sep between fields: the rows (free them with
# csv_free).
word csv_parse_sep
    with a n sep in
        16 da_new strlist_new 32 strbuf_new 0 0
        with rows row field i quoted in
            begin
                i @ n @ >= if
                    # the last field, unless the text ended with its line
                    field @ strbuf_len 0 > quoted @ or row @ strlist_len 0 > or if
                        field @ strbuf_str str_copy row @ -rot strlist_push row swap !
                        rows @ row @ da_push rows swap !
                    else
                        row @ strlist_free
                    end
                    break
                end
                a @ i @ + c@
                quoted @ 1 == if
                    # inside quotes: "" is a quote, " ends them
                    dup 34 == if
                        drop
                        i @ 1 + n @ < if a @ i @ + 1 + c@ 34 == else 0 end if
                            field @ 34 strbuf_append_char drop i 1 +!
                        else
                            quoted 2 !
                        end
                    else
                        field @ swap strbuf_append_char drop
                    end
                else
                    dup 34 == field @ strbuf_len 0 == and quoted @ 0 == and if
                        drop quoted 1 !
                    elif dup sep @ == if
                        drop
                        field @ strbuf_str str_copy row @ -rot strlist_push row swap !
                        field @ strbuf_reset drop quoted 0 !
                    elif dup 10 == over 13 == or if
                        # \r\n or \n ends the row
                        13 == if
                            i @ 1 + n @ < if a @ i @ + 1 + c@ 10 == if i 1 +! end end
                        end
                        field @ strbuf_str str_copy row @ -rot strlist_push row swap !
                        rows @ row @ da_push rows swap !
                        strlist_new row swap !
                        field @ strbuf_reset drop quoted 0 !
                    else
                        field @ swap strbuf_append_char drop
                    end
                end
                i 1 +!
            again
            field @ strbuf_free
            rows @
        end
    end
end
must-use

#csv_parse [*, addr:ptr | len:int] -> [* | rows:ptr]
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
        0 n @ upto
            a @ + c@ dup 44 == over 34 == or over 10 == or swap 13 == or or
        end
        not if sb @ a @ n @ strbuf_append ret end
        sb @ 34 strbuf_append_char drop
        n @ upto
            a @ + c@ dup 34 == if sb @ 34 strbuf_append_char drop end
            sb @ swap strbuf_append_char drop
        end
        sb @ 34 strbuf_append_char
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
