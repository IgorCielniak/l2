# tools/dbview/output - a query's answer as a text, for `l2 dbview FILE --query SQL`
# (tools/dbview/main.sl)
#
#   f.db@ "SELECT * FROM users" sq_select let q:SqSelect in
#       q 1 as Fd SqSelectForm.csv sq_select_write        # 0, or a negative errno
#       q sq_select_free
#   end
#
# The rows are written as they are found, so an answer can be longer than the
# memory; one that is sorted or grouped is kept until it is whole.
#
#   table   columns side by side, NULL as such; the first rows say how wide
#           they are
#   csv     the names, then the rows: NULL is an empty field, an empty text ""
#   json    an array of objects
#
# A blob is x'0102' in csv and json.  Numbers with a point have as many digits
# there as it takes to read the same number again.

import stdlib.sl
import csv.sl
import lang/enum.sl
import float.sl
import core/io.sl
import json.sl
import lang/on_failure.sl
import str.sl
import strbuf.sl
import model.sl
import sqlite/select.sl
import tui/tui.sl
import lang/short_circuit.sl
import lang/is.sl

enum SqSelectForm table csv json end

const _SQS_SAMPLE 1000          # so many rows say how wide the columns are
const _SQS_WIDEST 60            # and no column is wider

# The double, so that the same is read again; always with a point or an
# exponent.
[*, sb:ptr | float] -> [* | sb:ptr]
word __dbo_real
    let sb x:float in
        x finf? if sb x 0.0 f< if "-9e999" else "9e999" end strbuf_append ret end
        x f>str_short let s:str in
            sb s strbuf_append
            s '.' index_of_byte 0 < s 'e' index_of_byte 0 < and if ".0" strbuf_append end
        end
    end
end

[*, sb:ptr | v:SqValue] -> [* | sb:ptr]
word __dbo_blob
    let sb v:SqValue in
        sb "x'" strbuf_append v.n@ 2 * strbuf_reserve sb!
        v.n@ for i in v.v@ as ptr i + u8@ let b in sb b 16 < if '0' strbuf_append_char end b strbuf_append_hex sb! end end
        sb "'" strbuf_append
    end
end

# The text as JSON: what is not UTF-8 in it is U+FFFD.
[*, sb:ptr | s:str] -> [* | sb:ptr]
word __dbo_utf8
    let sb s:str in
        s utf8_valid? if sb s json_emit_string ret end
        s.len 16 + strbuf_new let good in
            while s.len do
                s utf8_decode let c n in
                    good c strbuf_append_utf8 good!
                    s.ptr n + s.len n - s!
                end
            end
            sb good strbuf_str json_emit_string
            good strbuf_free
        end
    end
end

[*, sb:ptr | v:SqValue] -> [* | sb:ptr]
word __dbo_csv
    let sb v:SqValue in
        v.kind@ match
            [SqKind.null] => sb
            [SqKind.int] => sb v.v@ strbuf_append_int
            [SqKind.real] => sb v.v@ as float __dbo_real
            [SqKind.blob] => sb v __dbo_blob
            [_] => v.n@ if sb v.v@ as ptr v.n@ strbuf_append_csv_field else sb "\"\"" strbuf_append end
        end
    end
end

[*, sb:ptr | v:SqValue] -> [* | sb:ptr]
word __dbo_json
    let sb v:SqValue in
        v.kind@ match
            [SqKind.null] => sb "null" strbuf_append
            [SqKind.int] => sb v.v@ strbuf_append_int
            [SqKind.real] => sb v.v@ as float __dbo_real
            [SqKind.blob] => sb '"' strbuf_append_char v __dbo_blob '"' strbuf_append_char
            [_] => sb v.v@ as ptr v.n@ __dbo_utf8
        end
    end
end

# The value for one line of the screen, as dbv_cell_text has it; of a text no
# more than so many bytes.
[*, sb:ptr, v:SqValue | most:int] -> [* | sb:ptr]
word sq_value_line
    DbvCell.size halloc as DbvCell let sb v:SqValue most cell:DbvCell in
        v.kind@ as int cell.kind!  v.v@ cell.v!  v.n@ cell.n!  v.n@ cell.total!
        v.kind@ SqKind.text == v.n@ most > and if
            # (not in the middle of a character)
            while most 0 > and-if v.v@ as ptr most + u8@ 0xc0 band 0x80 == end do -1 most+! end
            most cell.n!
        end
        sb cell dbv_cell_text
        cell hfree
    end
end

# A column's name for one line of the terminal.
[*, sb:ptr | name:str] -> [* | sb:ptr]
word __dbo_name
    SqValue.size halloc as SqValue let sb name:str v:SqValue in
        SqKind.text v.kind!  name.ptr as int v.v!  name.len v.n!
        sb v name.len sq_value_line
        v hfree
    end
end

# Blanks for what was appended since `from`, after it or before.
[*, sb:ptr, from:int, width:int | right:bool] -> [* | sb:ptr]
word __dbo_pad
    let sb from width right in
        width sb strbuf_str from - let a n in a from + n end tui_width - let k in
            k 0 > if
                right if
                    k for i in sb from " " strbuf_insert sb! end
                else k for i in sb ' ' strbuf_append_char sb! end end
            end
        end
        sb
    end
end

# From the names and the rows that are there.
[*, q:SqSelect, widths:ptr | right:ptr] -> [*]
word __dbo_widths
    64 strbuf_new let q:SqSelect widths right sb in
        q.width@ for col in
            sb strbuf_reset q col sq_select_name __dbo_name sb! sb strbuf_str tui_width 0 0 let most numbers others in
                q sq_select_rows _SQS_SAMPLE min for row in
                    q row col sq_select_value let v:SqValue in
                        v.kind@ is? [SqKind.int | SqKind.real] if 1 numbers! elif v.kind@ SqKind.null != if 1 others! end
                        sb strbuf_reset v 4 _SQS_WIDEST * sq_value_line sb!
                        sb strbuf_str tui_width most max most!
                    end
                end
                widths col 8 * + most _SQS_WIDEST min !
                right col 8 * + numbers others not and !
            end
        end
        sb strbuf_free
    end
end

# The line's end, without the blanks before it.
[* | sb:ptr] -> [* | sb:ptr]
word __dbo_line
    let sb in
        while sb strbuf_len and-if sb strbuf_str + 1 - u8@ ' ' == end do sb sb strbuf_len 1 - strbuf_truncate sb! end
        sb '\n' strbuf_append_char
    end
end

[*, q:SqSelect, sb:ptr, form:SqSelectForm, row:int, first:bool, widths:ptr | right:ptr] -> [* | sb:ptr]
word __dbo_row
    let q:SqSelect sb form:SqSelectForm row first widths right in
        form match
            [SqSelectForm.csv] =>
                q.width@ for col in
                    col if sb ',' strbuf_append_char sb! end
                    sb q row col sq_select_value __dbo_csv sb!
                end
                sb '\n' strbuf_append_char
            [SqSelectForm.json] =>
                sb first if "[{" else ",\n{" end strbuf_append sb!
                q.width@ for col in
                    col if sb ',' strbuf_append_char sb! end
                    sb q col sq_select_name __dbo_utf8 ':' strbuf_append_char q row col sq_select_value __dbo_json sb!
                end
                sb '}' strbuf_append_char
            [_] =>
                q.width@ for col in
                    col if sb "  " strbuf_append sb! end
                    sb strbuf_len let from in
                        sb q row col sq_select_value 0x7fffffffffffffff sq_value_line from widths col 8 * + @ right col 8 * + @ __dbo_pad sb!
                    end
                end
                sb __dbo_line
        end
    end
end

# What comes before the rows.
[*, q:SqSelect, sb:ptr, form:SqSelectForm, widths:ptr | right:ptr] -> [* | sb:ptr]
word __dbo_head
    let q:SqSelect sb form:SqSelectForm widths right in
        form match
            [SqSelectForm.csv] =>
                q.width@ for col in
                    col if sb ',' strbuf_append_char sb! end
                    sb q col sq_select_name strbuf_append_csv_field sb!
                end
                sb '\n' strbuf_append_char
            [SqSelectForm.json] => sb
            [_] =>
                q.width@ for col in
                    col if sb "  " strbuf_append sb! end
                    sb strbuf_len let from in sb q col sq_select_name __dbo_name from widths col 8 * + @ right col 8 * + @ __dbo_pad sb! end
                end
                sb __dbo_line sb!
                q.width@ for col in
                    col if sb "  " strbuf_append sb! end
                    widths col 8 * + @ for i in sb '-' strbuf_append_char sb! end
                end
                sb '\n' strbuf_append_char
        end
    end
end

# Works on the query until its end and writes the rows: 0, or the negative
# errno of a write that failed.  Errors of the query are thrown; what was
# found before is written then.
[*, q:SqSelect, fd:Fd | form:SqSelectForm] -> [* | err:int]
word sq_select_write
    let q:SqSelect fd:Fd form:SqSelectForm in
        65536 strbuf_new q.width@ 8 * 8 + halloc q.width@ 8 * 8 + halloc 0 0 let sb widths right begun wrote in
            defer sb strbuf_free widths hfree right hfree end
            begin
                q monotonic_ns 100000000 + sq_select_step let done in
                    # (the first rows wait for some more, to know how wide they are)
                    q sq_select_rows_come? q sq_select_rows _SQS_SAMPLE >= begun or and done or if
                        begun not if
                            q widths right __dbo_widths
                            q sb form widths right __dbo_head sb!
                            1 begun!
                        end
                        q sq_select_rows for row in
                            q sb form row wrote not widths right __dbo_row sb!
                            1 wrote!
                            sb strbuf_len 60000 > if
                                fd sb strbuf_str write_all let n in n 0 < if n ret end end
                                sb strbuf_reset sb!
                            end
                        end
                        q sq_select_taken
                    end
                    done if break end
                end
            again
            form SqSelectForm.json == if sb wrote if "]\n" else "[]\n" end strbuf_append sb! end
            fd sb strbuf_str write_all 0 min
        end
    end
end
