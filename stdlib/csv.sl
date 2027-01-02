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
import lang/short_circuit.sl

# How many bytes there are before the first separator, newline or carriage
# return (len when there is none).
[*, addr:ptr:rsi, len:int:rcx | sep:int:rdx] -> [* | n:int:rax]
:asm __csv_run {
    ; 16 bytes at a time: xmm1 holds the separator, xmm2 newlines, xmm3 carriage
    ; returns; the block may go past the bytes, but not into the next page
    xor eax, eax
    test rcx, rcx
    jle .done
    movzx edi, dl
    imul edi, edi, 0x01010101
    movd xmm1, edi
    pshufd xmm1, xmm1, 0
    mov edi, 0x0a0a0a0a
    movd xmm2, edi
    pshufd xmm2, xmm2, 0
    mov edi, 0x0d0d0d0d
    movd xmm3, edi
    pshufd xmm3, xmm3, 0
.block:
    lea r8, [rsi + rax]
    mov edi, r8d
    and edi, 4095
    cmp edi, 4080
    ja .edge
.load:
    movdqu xmm0, [r8]
    movdqa xmm4, xmm0
    pcmpeqb xmm4, xmm1
    movdqa xmm5, xmm0
    pcmpeqb xmm5, xmm2
    pcmpeqb xmm0, xmm3
    por xmm4, xmm5
    por xmm0, xmm4
    pmovmskb edi, xmm0
    test edi, edi
    jnz .found
    add rax, 16
    cmp rax, rcx
    jb .block
    mov rax, rcx
    jmp .done
.found:
    bsf edi, edi
    add rax, rdi
    cmp rax, rcx
    cmova rax, rcx
    jmp .done
.edge:
    lea rdi, [rcx - 16]
    cmp rax, rdi
    jle .load
.byte:
    movzx edi, byte [rsi + rax]
    cmp dil, dl
    je .done
    cmp edi, 10
    je .done
    cmp edi, 13
    je .done
    inc rax
    cmp rax, rcx
    jb .byte
.done:
}
;

# Reads the field whose opening quote is just before i into sb: up to the
# closing one ("" is a quote), then what follows it as it is; the place of
# the byte that ends the field (n at the end of the text).
[*, a:ptr, n:int, i:int, sep:int | sb:ptr] -> [* | i:int]
word __csv_quoted
    let a n i sep sb in
        begin
            a i + n i - 34 index_of_byte let k in
                k 0 < if sb a i + n i - 0 max strbuf_append drop n ret end
                sb a i + k strbuf_append drop
                k 1 + i+!
            end
            i n < and-if a i + u8@ 34 == end not if break end
            sb 34 strbuf_append_char drop
            1 i+!
        again
        a i + n i - sep __csv_run let k in
            sb a i + k strbuf_append drop
            i k +
        end
    end
end

# Parses the text with sep between fields: the rows (free them with
# csv_free).
[*, addr:ptr, len:int | sep:int] -> [* | own rows:ptr]
word csv_parse_sep
    let a n sep in
        16 da_new strlist_new 0
        let rows row i in
            begin
                # a field: the bytes up to its end, or a quoted one
                i n < and-if a i + u8@ 34 == end if
                    32 strbuf_new let sb in
                        a n i 1 + sep sb __csv_quoted i!
                        sb strbuf_detach
                    end
                    1
                else
                    a i + n i - sep __csv_run
                    a i + over str_copy
                    rot dup i+!
                end
                let s:str some in
                    i n >= if
                        # the last field, unless the text ended with its line
                        some row strlist_len or if
                            row s strlist_push rows swap da_push rows!
                        else
                            s str_free
                            row strlist_free
                        end
                        break
                    end
                    row s strlist_push row!
                    a i + u8@ dup sep == if
                        drop
                    else
                        # \r\n or \n (or a \r) ends the row
                        13 == if
                            i 1 + n < if a i + 1 + u8@ 10 == if 1 i+! end end
                        end
                        rows row da_push rows!
                        # (room for as many fields as this one has)
                        row da_len da_new row!
                    end
                    1 i+!
                end
            again
            rows
        end
    end
end
must-use

# csv_parse_sep with a comma.
[*, addr:ptr | len:int] -> [* | own rows:ptr]
word csv_parse 44 csv_parse_sep end
must-use

# Frees the rows, their fields and the strings in them.
[* | own rows:ptr] -> [*]
word csv_free
    dup da_len for j in
        j over swap da_get
        dup strlist_len for k in k over swap strlist_get str_free end
        strlist_free
    end
    da_free
end

# Appends a field, in double quotes (each " doubled) when it holds a
# comma, a quote, a newline or a carriage return.
[*, sb:ptr, addr:ptr | len:int] -> [* | sb:ptr]
word strbuf_append_csv_field
    let sb a n in
        a n 34 index_of_byte 0 < if
            a n 44 __csv_run n >= if sb a n strbuf_append ret end
        end
        sb 34 strbuf_append_char drop
        begin
            # up to a quote and the quote, then that again
            a n 34 index_of_byte let k in
                k 0 < if break end
                sb a k 1 + strbuf_append 34 strbuf_append_char drop
                k 1 + a+! k 1 + neg n+!
            end
        again
        sb a n strbuf_append 34 strbuf_append_char
    end
end

# Appends a string list as one row: the fields with commas between them,
# then \n.  A lone empty field is written as "": other programs pass over an
# empty line.
[*, sb:ptr | fields:ptr] -> [* | sb:ptr]
word csv_append_row
    let sb fields in
        fields strlist_len 1 == and-if fields 0 strlist_get nip 0 == end if sb "\"\"" strbuf_append drop end
        fields strlist_len for j in
            j dup if sb 44 strbuf_append_char drop end
            sb fields rot strlist_get strbuf_append_csv_field drop
        end
        sb 10 strbuf_append_char
    end
end
