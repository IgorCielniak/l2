# tools/lev/hex - a binary file's bytes (a part of tools/lev/main.sl): :hex FILE shows
# them in hex and as text, :hex FILE FORMAT with the fields of a format
# described with format.sl, each in a colour of its own, listed beside the
# bytes with their values.
#
# A view (an Hx) has two buffers.  The bytes' buffer holds only the lines its
# window shows, made again (hx-page) when the window is scrolled, so a file of
# any size costs a screenful: they are read with pread.  The fields' buffer
# has a line for each field and is an ordinary text; hx-sync, after a key and
# before a draw, takes the cursor of one to where the other's is.
#
# A format of stdlib/formats.sl is in lev: its FORMAT.fields calls hx-field for
# each field while the file is mapped.  Any other is described in an L2 file,
# an open one or the one named: a program with its text is built, which writes
# the fields.  What is kept of a field is where it is and its line in the
# listing.

import stdlib.sl
import strbuf.sl
import core/linux.sl
import map_guard.sl
import format.sl
import formats.sl
import lang/short_circuit.sl
import lang/is.sl

const HX_ROW 16                 # the bytes of a line
const HX_FIELDS 20000           # the fields listed at most
const HX_VALUE 100              # the bytes of a field's line

struct Hx
    field buf                   # the bytes' buffer, and the fields' (0: no format)
    field side
    field path                  # the file (a string)
    field pathn
    field fd                    # it, open
    field size
    field top                   # the offset of the first byte shown, and the cursor's
    field at
    field rows                  # the lines shown
    field put                   # where the cursor was put in the bytes' text, and on
    field line                  # which line in the fields'
    field pg                    # the bytes shown (rows * 16), and the field each is in (cells: -1 none)
    field own
    field fields                # the fields: HF_CELLS cells each (a da)
    field bad                   # where the format was not the file's (-1: it is)
end

# A field's cells: its offset, its size, its FF_.
const HF_CELLS 3

global g_hxs                    # the views (a da; 0: none yet)
global g_hx_g                   # a g typed in the bytes: another goes to the start
global g_hx_sb                  # the listing being made
global g_hx_new                 # and its view
global g_hx_err                 # 1: the message was an error at the last draw

# ---------------------------------------------------------------------------
#  The bytes
# ---------------------------------------------------------------------------

# The view the buffer is one of, or 0.
[* | buf:Buf] -> [* | hx:Hx|0]
word hx-of
    let b in
        g_hxs @ 0 == if 0 ret end
        g_hxs @ da_len for i in
            g_hxs @ i da_get let h:Hx in h.buf@ b == h.side@ b == h.side@ 0 != and or if h ret end end
        end
        0
    end
end

[* | buf:Buf] -> [* | bool]
word hex? hx-of 0 != end

# The file a view's buffer shows.
[* | buf:Buf] -> [*, addr:ptr | len:int]
word hx-path hx-of let h:Hx in h if h.path@ h.pathn@ else "" end end end

# The buffer of a view's bytes.
[* | buf:Buf] -> [* | bool]
word hx-bytes? dup hx-of dup if Hx.buf@ == else nip end end

# The digits of an offset.
[* | hx:Hx] -> [* | n:int]
word hx-digits Hx.size@ 32 shr if 12 else 8 end end

# Where the byte i of a line stands in it, its two digits.
[*, hx:Hx | i:int] -> [* | col:int]
word hx-col let h i in h hx-digits 2 + i 3 * + i 7 > if 1 + end end end

# Where the bytes as text start.
[* | hx:Hx] -> [* | col:int]
word hx-text-col HX_ROW hx-col 2 + end

# A line: 00000010  7f 45 4c 46 ...  |.ELF|
[*, sb:ptr, hx:Hx | row:int] -> [* | sb:ptr]
word hx-line
    let sb h:Hx row in
        row HX_ROW * h.top@ + let off in
            h hx-digits for i in
                sb off h hx-digits 1 - i - 4 * shr 15 band dup 9 > if 87 else 48 end + strbuf_append_char drop
            end
            h.size@ off - HX_ROW min let n in
                sb "  " strbuf_append drop
                HX_ROW for i in
                    i 8 == if sb 32 strbuf_append_char drop end
                    i n < if
                        h.pg@ row HX_ROW * + i + u8@ let c in
                            sb c 4 shr "0123456789abcdef" drop + u8@ strbuf_append_char c 15 band "0123456789abcdef" drop + u8@ strbuf_append_char 32 strbuf_append_char drop
                        end
                    else sb "   " strbuf_append drop end
                end
                sb " |" strbuf_append drop
                n for i in
                    sb h.pg@ row HX_ROW * + i + u8@ dup 32 < over 126 > or if drop 46 end strbuf_append_char drop
                end
                sb "|" strbuf_append
            end
        end
    end
end

# The field each byte shown is in: the last one with it, as what is in a
# field comes after it (a number's parts are left out).
[* | hx:Hx] -> [*]
word hx-owners
    let h:Hx in
        h.rows@ HX_ROW * for i in h.own@ i 8 * + -1 ! end
        h.side@ 0 == if ret end
        h.top@ h.top@ h.rows@ HX_ROW * + h.fields@ let from to fs in
            fs da_len HF_CELLS / for i in
                fs i HF_CELLS * da_get fs i HF_CELLS * 1 + da_get let at n in
                    at to < at n + from > and if
                        fs i HF_CELLS * 2 + da_get FF_PART != if
                            at from max let k in
                                while k at n + to min < do h.own@ k from - 8 * + i ! 1 k+! end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The bytes from top read and shown.
[* | hx:Hx] -> [*]
word hx-page
    let h:Hx in
        h.rows@ HX_ROW * let n in
            h.pg@ n memzero
            0 let k in
                while k n < do
                    h.fd@ h.pg@ k + n k - h.top@ k + syscall.pread64 let got in got 0 <= if break end got k+! end
                end
            end
        end
        h hx-owners
        1024 strbuf_new let sb in
            h.rows@ for i in
                h.top@ i HX_ROW * + h.size@ < if i if sb 10 strbuf_append_char drop end sb h i hx-line drop end
            end
            h.buf@ sb strbuf_str tb_from dup tb_mark_saved buf-retext
            sb strbuf_free
        end
    end
end

# A window that shows the buffer (the current one first), 0 for none.
[* | buf:Buf] -> [* | win:any]
word hx-window
    let b in
        b 0 == if 0 ret end
        cbuf b == if g_win @ ret end
        g_wins @ da_len for i in g_wins @ i da_get dup Win.buf@ b == if ret end drop end
        0
    end
end

# The cursor put on the byte at `at`, the lines shown moved to have it.
[* | hx:Hx] -> [*]
word hx-place
    let h:Hx in
        h.at@ h.size@ 1 - min 0 max h.at!
        h.at@ HX_ROW / HX_ROW * let row in
            row h.top@ < if row h.top! h hx-page
            elif row h.top@ h.rows@ 1 - HX_ROW * + > if row h.rows@ 1 - HX_ROW * - 0 max h.top! h hx-page end
        end
        h.buf@ Buf.tb@ h.at@ h.top@ - let tb k in
            tb k HX_ROW / tb_line_start h k HX_ROW % hx-col + h.put!
            g_wins @ da_len for i in
                g_wins @ i da_get let w:Win in w.buf@ h.buf@ == if w.cur@ h.put@ tb_mark_set 0 w.top! end end
            end
        end
    end
end

# The cursor moved in the bytes by something else (a click, a search): on the
# byte it is at, in hex or as text.
[* | hx:Hx] -> [*]
word hx-take
    let h:Hx in
        h.buf@ hx-window let w:Win in
            w 0 == if ret end
            w.cur@ tb_mark_pos h.put@ == if ret end
            h.buf@ Buf.tb@ w.cur@ tb_mark_pos let tb p in
                tb p tb_line_of let l in
                    p tb l tb_line_start - let c in
                        c h hx-text-col >= if c h hx-text-col -
                        else
                            0 let i in while i 1 + HX_ROW < and-if h i 1 + hx-col c <= end do 1 i+! end i end
                        end
                        HX_ROW 1 - min l HX_ROW * + h.top@ + h.at!
                    end
                end
            end
            h hx-place
        end
    end
end

# ---------------------------------------------------------------------------
#  The fields
# ---------------------------------------------------------------------------

# A field: where it is, and its line (the value's text after the name).
[*, what:int, at:int, size:int, depth:int, index:int, name:ptr, name_len:int, value:ptr | value_len:int] -> [*]
word hx-add
    g_hx_new @ g_hx_sb @
    let what at size depth index a n va vn h:Hx sb in
        sb strbuf_len if sb 10 strbuf_append_char drop end
        sb strbuf_len let from in
            depth what FF_PART == if 1 + end for sb "  " strbuf_append drop end
            index 0 >= if sb "[" strbuf_append index strbuf_append_int "]" strbuf_append drop end
            sb a n strbuf_append what is? [FF_FORMAT | FF_ARRAY] if " " else ": " end strbuf_append va vn strbuf_append drop
            sb strbuf_len from - HX_VALUE > if sb from HX_VALUE + strbuf_truncate "..." strbuf_append drop end
        end
        h.fields@ at da_push size da_push what da_push h.fields!
    end
end

# T.fields calls it (its ctx: where the file is).
[* | f:FormatField] -> [* | in:int]
word hx-field
    let f:FormatField in
        f.what@ is? [FF_FORMAT_END | FF_ARRAY_END] if 1 ret end
        g_hx_new @ Hx.fields@ da_len HF_CELLS / HX_FIELDS >= if 0 ret end
        64 strbuf_new f format_field_append let v in
            f.what@ f.at@ as int f.ctx@ - f.size@ f.depth@ f.index@ f.name@ f.name_len@ v strbuf_str hx-add
            v strbuf_free
        end
        1
    end
end

# What is wrong with the file: the last line, and said.
[*, message:ptr, message_len:int | at:int] -> [*]
word hx-bad
    g_hx_new @ let a n at h:Hx in
        at 0 max h.size@ 1 - min h.bad!
        g_hx_sb @ dup strbuf_len if 10 strbuf_append_char end "! " strbuf_append a n strbuf_append drop
        h.fields@ h.bad@ da_push 1 da_push FF_BYTES da_push h.fields!
        a n say-err
    end
end

# The file read as one of the formats lev has.
[*, hx:Hx | fields:ptr] -> [* | ok:bool]
word hx-parse
    let h:Hx fields in
        0 h.size@ PROT_READ MAP_PRIVATE h.fd@ 0 mmap let map in
            map as int 0 < if "cannot map the file" say-err 0 ret end
            # (a file cut shorter meanwhile reads as zeros there)
            map h.size@ map_watch ignore
            map h.size@ &hx-field map fields call not if format_error format_error_at hx-bad end
            map map_cut? if "the file was cut shorter meanwhile" h.size@ hx-bad end
            map map_unwatch map h.size@ munmap ignore
        end
        1
    end
end

# What a description's program has after its text: %N is the format.  It writes a line for each: hx-add's numbers, a
# space after each, the name, a tab, the value; at the end what was wrong.
const HX_PROGRAM "
import stdlib.sl
import strbuf.sl
import fs.sl
import core/linux.sl
import format.sl
global __lev_sb
global __lev_n
word __lev_field
    let f:FormatField in
        f.what@ FF_FORMAT_END == f.what@ FF_ARRAY_END == or if 1 ret end
        __lev_n @ __lev_max >= if 0 ret end
        1 __lev_n+!
        __lev_sb @ f.what@ strbuf_append_int 32 strbuf_append_char f.at@ as int f.ctx@ - strbuf_append_int 32 strbuf_append_char
        f.size@ strbuf_append_int 32 strbuf_append_char f.depth@ strbuf_append_int 32 strbuf_append_char
        f.index@ strbuf_append_int 32 strbuf_append_char f.name@ f.name_len@ strbuf_append 9 strbuf_append_char
        f format_field_append 10 strbuf_append_char drop
        1
    end
end
word main
    65536 strbuf_new __lev_sb!
    1 argv@ dup strlen O_RDONLY 0 open_file if drop 1 ret end let __fd in
        0 __fd 0 2 seek ignore PROT_READ MAP_PRIVATE __fd 0 mmap let __at in
            __at __fd 0 2 seek ignore &__lev_field __at %N.fields not if
                __lev_sb @ \"! \" strbuf_append format_error_at strbuf_append_int 32 strbuf_append_char format_error strbuf_append 10 strbuf_append_char drop
            end
        end
    end
    1 __lev_sb @ strbuf_str write_all 0 !=
end
"

# A line of the program's.
[*, addr:ptr | len:int] -> [*]
word hx-read-line
    let a n in
        a n split_ws let w in
            a u8@ 33 == if
                w 1 strlist_get let p pn in p pn + 1 + a n + over - p pn parse_int drop hx-bad end
            else
                5 for i in w i strlist_get parse_int drop end
                a n 9 index_of_byte let tab in
                    # (the name after the fifth space)
                    a 5 for while dup u8@ 32 != do 1 + end 1 + end let na in
                        na a tab + na - a tab + 1 + n tab - 1 - hx-add
                    end
                end
            end
            w strlist_free
        end
    end
end

# The file read as a format an L2 file describes (path, its text): by a
# program of that text, built and run, so that nothing of it is in the editor.
[*, hx:Hx, name:ptr, name_len:int, path:ptr, path_len:int, text:ptr | text_len:int] -> [* | ok:bool]
word hx-program
    find-compiler
    let h:Hx a n pa pn ta tn in
        64 strbuf_new ".lev-" strbuf_append getpid as int strbuf_append_int "-hex-" strbuf_append pa pn path_base_of strbuf_append strbuf_detach
        2dup pa pn path_dir 2swap path_join 2swap str_free
        "TMPDIR" getenv drop dup 0 == if 2drop "/tmp" end 64 strbuf_new -rot strbuf_append "/lev-hex-" strbuf_append getpid as int strbuf_append_int strbuf_detach
        let ca cn xa xn in
            tn HX_PROGRAM nip + 256 + strbuf_new ta tn strbuf_append let sb in
                # (its own main has another name)
                ta tn lv-main-off dup 0 >= if sb strbuf_data + 95 u8! else drop end
                sb "\nconst __lev_max " strbuf_append HX_FIELDS strbuf_append_int drop
                HX_PROGRAM "%N" a n replace let xt xtn in sb xt xtn strbuf_append drop xt xtn str_free end
                ca cn sb strbuf_str file_write sb strbuf_free
                if "no copy can be written beside the file" say-err ca cn str_free xa xn str_free 0 ret end
            end
            g_compiler @ g_compiler_n @ cmd_new ca cn cmd_arg "-o" cmd_arg xa xn cmd_arg "--no-cache" cmd_arg pa pn path_dir cmd_cwd 60000 cmd_timeout
            let cmd in cmd cmd_capture cmd cmd_free end
            ca cn unlink ignore ca cn str_free
            let oa on ea en code in
                code if
                    ea en "error" index_of 0 max let k in
                        ea k + en k - 10 index_of_byte let e in
                            pa pn path_base_of str_copy " does not build: " str_cat ea k + e 0 < if en k - else e end str_cat say-err-str
                        end
                    end
                end
                oa on str_free ea en str_free
                code if xa xn str_free 0 ret end
            end
            xa xn cmd_new h.path@ h.pathn@ cmd_arg 60000 cmd_timeout
            let cmd in cmd cmd_output cmd cmd_free end
            xa xn unlink ignore xa xn str_free
            let oa on code in
                oa on 10 split_char let ls in
                    ls strlist_len for i in ls i strlist_get dup if hx-read-line else 2drop end end
                    ls strlist_free
                end
                oa on str_free
                code if "the program that reads it failed" h.at@ hx-bad end
            end
            1
        end
    end
end

# A line of the text begins the format.
[*, text:ptr, text_len:int, name:ptr | name_len:int] -> [* | bool]
word hx-describes?
    let ta tn a n in
        "\nformat " a n str_cat let fa fn in
            0 let from in
                begin
                    ta from + tn from - fa fn index_of let k in
                        k 0 < if break end
                        from k + fn + from!
                        from tn >= if break end
                        ta from + u8@ 33 < if fa fn str_free 1 ret end
                    end
                again
            end
            fa fn str_free
            # (at the start of the text)
            ta tn "format " starts_with? if ta 7 + tn 7 - a n starts_with? tn 7 n + > and if ta 7 + n + u8@ 33 < ret end end
            0
        end
    end
end

# The open L2 file that describes the format, or 0.
[*, name:ptr | name_len:int] -> [* | buf:ptr]
word hx-source
    let a n in
        g_bufs @ da_len for i in
            g_bufs @ i da_get let b in
                b file-buf? and-if b l2-file? end if
                    b Buf.tb@ tb_text let ta tn in ta tn a n hx-describes? ta tn str_free if b ret end end
                end
            end
        end
        0
    end
end

# The listing made, by the format (described in the L2 file, "" for one of
# lev's or an open file's); 0 with what is wrong said.
[*, hx:Hx, name:ptr, name_len:int, file:ptr | file_len:int] -> [* | ok:bool]
word hx-list
    let h:Hx a n fa fn in
        h.fields@ da_clear drop -1 h.bad!
        h g_hx_new! 4096 strbuf_new g_hx_sb!
        fn if
            fa fn file_read if 2drop "cannot read " fa fn str_cat say-err-str 0 else
                let ta tn in fa fn path_abs let pa pn in h a n pa pn ta tn hx-program pa pn str_free end ta tn str_free end
            end
        else
            a n format_named let fields in
                fields if h fields hx-parse else
                    a n hx-source let b in
                        b if b buf-abs b Buf.tb@ tb_text let pa pn ta tn in h a n pa pn ta tn hx-program pa pn str_free ta tn str_free end else
                            "no format " a n str_cat ": lev has none, and no open file describes it (:hex FILE FORMAT SOURCE.sl)" str_cat say-err-str 0
                        end
                    end
                end
            end
        end
        let ok in
            h.fields@ da_len HF_CELLS / HX_FIELDS >= if g_hx_sb @ "\n... the first " strbuf_append HX_FIELDS strbuf_append_int " fields" strbuf_append drop end
            ok if
                "[" a n str_cat "]" str_cat 2dup hx-buf h.side! str_free
                h.side@ g_hx_sb @ strbuf_str tb_from dup tb_mark_saved buf-retext
            end
            g_hx_sb @ strbuf_free
            ok
        end
    end
end

# The field the cursor's byte is in, or -1.
[* | hx:Hx] -> [* | i:int]
word hx-field-at let h:Hx in h.at@ h.top@ - let k in k 0 >= k h.rows@ HX_ROW * < and if h.own@ k 8 * + @ else -1 end end end end

# The listing's cursor on the field i.
[*, hx:Hx | i:int] -> [*]
word hx-side-to
    let h:Hx i in
        i 0 < if ret end
        i h.line!
        h.side@ hx-window let w:Win in
            w 0 == if ret end
            g_win @ let was in
                w g_win!
                i first-nonblank cpos! scroll-to-cursor
                was g_win!
            end
        end
    end
end

# "N bytes at 0xAT" of a field.
[*, sb:ptr, hx:Hx | i:int] -> [* | sb:ptr]
word hx-where
    let sb h:Hx i in
        h.fields@ i HF_CELLS * da_get h.fields@ i HF_CELLS * 1 + da_get let at n in
            sb n strbuf_append_int n 1 == if " byte at 0x" else " bytes at 0x" end strbuf_append at strbuf_append_hex
        end
    end
end

# What is at the cursor: the field and its value, or the numbers the bytes
# there are.
[* | hx:Hx] -> [*]
word hx-say
    let h:Hx in
        128 strbuf_new let sb in
            sb "0x" strbuf_append h.at@ strbuf_append_hex "  " strbuf_append drop
            h.side@ if h hx-field-at else -1 end let i in
                i 0 >= if
                    h.side@ Buf.tb@ i tb_line let a n in
                        sb a n trim strbuf_append drop
                        # (a number over 9 in hex too)
                        a n 58 index_of_byte let k in
                            k 0 > if a k + 1 + n k - 1 - trim parse_int let v ok in ok v 9 > and if sb " = 0x" strbuf_append v strbuf_append_hex drop end end end
                        end
                        a n str_free
                    end
                    sb "  (" strbuf_append h i hx-where ")" strbuf_append drop
                else
                    h.pg@ h.at@ h.top@ - + let p in
                        sb "u8 " strbuf_append p u8@ strbuf_append_uint drop
                        h.size@ h.at@ - h.rows@ HX_ROW * h.at@ h.top@ - - min let left in
                            left 2 >= if sb "  u16 " strbuf_append p u16@ strbuf_append_uint " be " strbuf_append p be16@ strbuf_append_uint drop end
                            left 4 >= if sb "  u32 " strbuf_append p u32@ strbuf_append_uint " be " strbuf_append p be32@ strbuf_append_uint drop end
                            left 8 >= if sb "  u64 " strbuf_append p @ strbuf_append_uint drop end
                        end
                    end
                end
            end
            sb strbuf_str say
            sb strbuf_free
        end
    end
end

# ---------------------------------------------------------------------------
#  Both kept together
# ---------------------------------------------------------------------------

# To a byte, the listing with it.
[*, hx:Hx | at:int] -> [*]
word hx-with
    let h:Hx at in
        at h.at! h hx-place
        h.side@ if h h hx-field-at hx-side-to end
    end
end

# To a byte, and what it is said.
[*, hx:Hx | at:int] -> [*]
word hx-go let h at in h at hx-with h hx-say end end

# Whether the message is an error's not shown yet (a command moved the cursor
# and failed): it stays.
[*] -> [* | bool]
word error-said? g_msg_err @ g_msg @ strbuf_len 0 != and g_hx_err @ not and end

# As many lines as the window has.
[* | hx:Hx] -> [*]
word hx-fit
    let h:Hx in
        h.buf@ hx-window let w:Win in
            w 0 == if ret end
            w.h@ 1 max let n in
                n h.rows@ == if ret end
                h.pg@ hfree h.own@ hfree
                n h.rows! n HX_ROW * halloc h.pg! n HX_ROW * 8 * halloc h.own!
                h hx-page h hx-place
            end
        end
    end
end

# Before a draw: the views' lines for their windows' sizes, and the cursor of
# one buffer where the other's is.
[*] -> [*]
word hx-sync
    g_hxs @ 0 == if ret end
    g_hxs @ da_len for i in
        g_hxs @ i da_get let h:Hx in
            h hx-fit
            cbuf h.side@ == h.side@ 0 != and if
                cline h.line@ != if
                    cline h.line! h.line@ HF_CELLS * h.fields@ da_len < if
                        h.fields@ h.line@ HF_CELLS * da_get h.at! h hx-place error-said? not if h hx-side-say end
                    end
                end
            elif cbuf h.buf@ == if
                h.put@ cpos != if h hx-take h h.at@ hx-with error-said? not if h hx-say end end
            end
        end
    end
    g_msg_err @ g_msg @ strbuf_len 0 != and g_hx_err!
end

# Where the listing's field is.
[* | hx:Hx] -> [*]
word hx-side-say
    let h:Hx in
        64 strbuf_new h h.line@ hx-where
        dup strbuf_str say strbuf_free
    end
end

# To the next field with bytes of its own (by 1), or the one before (-1).
[*, hx:Hx | by:int] -> [*]
word hx-step
    let h:Hx by in
        h.side@ 0 == if h h.at@ by 4 * + -4 band hx-go ret end
        h hx-field-at dup 0 < if drop h.line@ end let i in
            h.at@ let from in
                begin
                    by i+!
                    i 0 < i HF_CELLS * h.fields@ da_len >= or if break end
                    h.fields@ i HF_CELLS * da_get h.fields@ i HF_CELLS * 1 + da_get let at n in
                        at from != n 0 > and if
                            at h.at! h hx-place
                            # (a format's or an array's first field, not the whole)
                            h hx-field-at i == by 0 > or if h at hx-go ret end
                        end
                    end
                again
                h from hx-go
            end
        end
    end
end

# Classes a line's bytes into g_hl: each field's in a colour, the one at the
# cursor reversed, the offsets dim; in the listing the fields' names.
[*, buf:Buf, line:int | n:int] -> [*]
word hx-hl
    let b l n in
        b hx-of let h:Hx in
            h 0 == if ret end
            g_hl @ strbuf_reset n 0 strbuf_pad_to drop
            h.side@ b == if
                l h.line@ == if 0 n HL_HERE hl-set ret end
                l HF_CELLS * h.fields@ da_len < if
                    b Buf.tb@ l tb_line let a an in
                        a an 58 index_of_byte let k in k 0 > if 0 k l hx-class hl-set else 0 n HL_NAME hl-set end end
                        a an str_free
                    end
                end
                ret
            end
            0 h hx-digits HL_COMMENT hl-set
            h hx-field-at let here in
                HX_ROW for i in
                    l HX_ROW * i + let k in
                        k h.rows@ HX_ROW * < if
                            h.own@ k 8 * + @ let f in
                                f 0 >= if
                                    f here == if HL_HERE else f hx-class end let c in
                                        h i hx-col let x in
                                            # (the space to the next one too, in the same field)
                                            x x 2 + i HX_ROW 1 - < if h.own@ k 1 + 8 * + @ f == if h i 1 + hx-col nip end end n min c hl-set
                                        end
                                        h hx-text-col i + dup 1 + n min c hl-set
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# The colour of the field i.
[* | i:int] -> [* | class:int]
word hx-class 5 % match [0] => HL_STRING [1] => HL_NUMBER [2] => HL_KEYWORD [3] => HL_EFFECT [_] => HL_ASM end end

# ---------------------------------------------------------------------------
#  The keys and the command
# ---------------------------------------------------------------------------

[*, hx:Hx | lines:int] -> [*]
word hx-scroll
    let h:Hx n in
        h.at@ n HX_ROW * + let at in
            # (over the start or the end: on its line)
            at 0 < if h.at@ HX_ROW % at! end
            at h.size@ >= if h.size@ 1 - at! end
            h.top@ n HX_ROW * + h.size@ 1 - HX_ROW / HX_ROW * min 0 max h.top!
            h hx-page h at hx-go
        end
    end
end

# A key in the bytes, nothing half typed; in the fields only q.
[* | key:int] -> [* | done:bool]
word hx-key
    let k in
        cbuf hx-of let h:Hx in
            h 0 == if 0 ret end
            cbuf h.side@ == if k 113 == dup if h hx-close end ret end
            h hx-fit h hx-take
            h.at@ HX_ROW % h.rows@ let col rows in
                g_hx_g @ if
                    0 g_hx_g!
                    k 103 == if h 0 hx-go 1 ret end
                    # (g and another key: as anywhere)
                    103 normal-key 0 ret
                end
                k 103 == if 1 g_hx_g! 1 ret end
                k 113 == if h hx-close 1 ret end
                k is? [104 | TUI_KEY_LEFT | TUI_KEY_BACKSPACE] if h h.at@ 1 - 0 max hx-go 1 ret end
                k is? [108 | TUI_KEY_RIGHT | 32] if h h.at@ 1 + hx-go 1 ret end
                k is? [106 | TUI_KEY_DOWN] if h.at@ HX_ROW + h.size@ < if h h.at@ HX_ROW + hx-go end 1 ret end
                k is? [107 | TUI_KEY_UP] if h.at@ HX_ROW >= if h h.at@ HX_ROW - hx-go end 1 ret end
                k is? [48 | TUI_KEY_HOME] if h h.at@ col - hx-go 1 ret end
                k is? [36 | TUI_KEY_END] if h h.at@ col - HX_ROW 1 - + hx-go 1 ret end
                k 71 == if h h.size@ 1 - hx-go 1 ret end
                k is? [6 | TUI_KEY_PGDN] if h rows hx-scroll 1 ret end
                k is? [2 | TUI_KEY_PGUP] if h rows neg hx-scroll 1 ret end
                k 4 == if h rows 2 / 1 max hx-scroll 1 ret end
                k 21 == if h rows 2 / 1 max neg hx-scroll 1 ret end
                k is? [119 | TUI_KEY_TAB] if h 1 hx-step 1 ret end
                k is? [98 | TUI_KEY_BACKTAB] if h -1 hx-step 1 ret end
            end
        end
        0
    end
end

# A buffer of a view.
[*, name:ptr | name_len:int] -> [* | buf:Buf]
word hx-buf
    let a n in "" tb_from dup tb_mark_saved buf-new let b:Buf in a n str_copy b.namen! b.name! b end end
end

# A view of the file, 0 when it cannot be read (said).
[*, path:ptr | path_len:int] -> [* | hx:Hx|0]
word hx-open
    let a n in
        a n is_dir? if a n " is a directory" str_cat say-err-str 0 ret end
        a n O_RDONLY 0 open_file let fd err in
            err if "cannot read " a n str_cat ": " str_cat err strerror str_cat say-err-str 0 ret end
            fd 0 2 seek ignore let size in
                size 1 < if fd close ignore a n " has no bytes to show" str_cat say-err-str 0 ret end
                Hx.size halloc dup Hx.size memzero let h:Hx in
                    a n str_copy h.pathn! h.path!
                    fd h.fd! size h.size! 1 h.rows! -1 h.put! -1 h.line! -1 h.bad!
                    HX_ROW halloc h.pg! HX_ROW 8 * halloc h.own! 64 da_new h.fields!
                    "[hex] " a n str_cat 2dup hx-buf h.buf! str_free
                    g_hxs @ 0 == if 4 da_new g_hxs! end
                    g_hxs @ h da_push g_hxs!
                    h hx-page
                    h
                end
            end
        end
    end
end

[* | hx:Hx] -> [*]
word hx-free
    let h:Hx in
        g_hxs @ h da_find let i in i 0 >= if g_hxs @ i da_remove 2drop end end
        h.fd@ close ignore
        h.path@ h.pathn@ str_free
        h.pg@ hfree h.own@ hfree h.fields@ da_free
        h hfree
    end
end

# A buffer goes (:bd): its view too.
[* | buf:Buf] -> [*]
word hx-drop-buf
    let b in
        b hx-of let h:Hx in
            h 0 == if ret end
            h.side@ b == if 0 h.side! h.fields@ da_clear drop h hx-owners ret end
            h.side@ h hx-free
            # (the listing of nothing goes with it)
            dup if dup hx-window dup if win-close else drop end buf-delete else drop end
        end
    end
end

# q: the view gone.
[* | hx:Hx] -> [*]
word hx-close Hx.buf@ buf-delete end

# The listing in a window at the right of the bytes', which stays the
# current one (below it on a narrow screen).
[* | hx:Hx] -> [*]
word hx-side-open
    let h:Hx in
        h.side@ hx-window if ret end
        g_win @ let was in
            h hx-text-col HX_ROW + 26 + g_scr @ tui_cols <= if NK_COLS else NK_ROWS end let kind in
                kind win-room? not if ret end
                kind h.side@ win-split
                kind 0 win-to-edge
                kind NK_COLS == if NK_COLS g_scr @ tui_cols h hx-text-col HX_ROW + 3 + - win-resize end
            end
            was g_win!
        end
    end
end

# :hex +N
[*, addr:ptr | len:int] -> [*]
word hx-goto
    parse_int cbuf hx-of let to ok h:Hx in
        ok not if ":hex +N: an offset, 0x1f0 or 496" say-err ret end
        h 0 == if "no bytes shown here: :hex FILE" say-err ret end
        h hx-fit h to h.size@ 1 - min 0 max hx-go
    end
end

# :hex FILE [FORMAT [SOURCE]], and :hex +N in a view.  A file there is with
# spaces in its name is the file alone.
[*] -> [*]
word ex-hex
    ex-arg 2dup is_file? if strlist_new -rot strlist_push else split_ws end let args in
        args strlist_len let n in
            n 0 == n 3 > or if args strlist_free ":hex FILE [FORMAT [SOURCE.sl]]" say-err ret end
            args 0 strlist_get let a an in
                n 1 == a u8@ 43 == and if a 1 + an 1 - hx-goto args strlist_free ret end
                a an hx-open let h:Hx in
                    h 0 == if args strlist_free ret end
                    n 1 > if
                        h args 1 strlist_get n 2 > if args 2 strlist_get else "" end hx-list not if h hx-close args strlist_free ret end
                    end
                    h hx-show
                    n 1 == if
                        h.pg@ h.size@ h.rows@ HX_ROW * min formats_find let fa fn in
                            fn if a an " begins like the format " str_cat fa fn str_cat ": :hex " str_cat a an str_cat " " str_cat fa fn str_cat say-str else h hx-say end
                        end
                    end
                end
                args strlist_free
            end
        end
    end
end command "hex"

# The new view in the current window, in the place of the view there, its
# listing beside it.
[* | hx:Hx] -> [*]
word hx-show
    cbuf hx-of let h:Hx old:Hx in
        # (from the listing: in the bytes' window)
        old if old.buf@ hx-window dup if g_win! else drop end end
        jump-push g_win @ h.buf@ win-show
        old if
            old.path@ old.pathn@ h.path@ h.pathn@ streq if old.at@ h.at! end
            old hx-close
        end
        h.side@ if h hx-side-open end
        layout-all h hx-fit h hx-page h hx-place
        h.side@ if h h.bad@ 0 >= if h.bad@ hx-with else h.at@ hx-go end end
    end
end

[*] -> [*]
word hx-cmd-docs
    "hex" ":hex FILE [FORMAT [SOURCE.sl]]" "the file's bytes in hex and as text; with FORMAT (ElfFile, PngFile, GzipHead, ZipFile, DnsMessage, or one that an open L2 file or SOURCE.sl describes with format.sl) its fields in colours, listed beside them with their values.  :hex +N: to the byte N (0x1f0 too)" doc-cmd
end

# The hex topic's text.
[* | sb:ptr] -> [* | sb:ptr]
word help-hex
    "HEX

:hex FILE shows the bytes of a file of any size: only what is shown is
read.  Nothing is changed.  Under the text stand the numbers the bytes at
the cursor are.

" strbuf_append
    "h j k l  0 $" "a byte, a line; the line's first and last byte" help-row
    "C-f C-b C-d C-u" "a page, half a page" help-row
    "gg G  :hex +N" "the first byte, the last, the byte N" help-row
    "w b" "the next field and the one before (Tab, S-Tab too); without a format 4 bytes" help-row
    "q" "closes it" help-row
    "
:hex FILE FORMAT reads the file as a format described with format.sl.  Each
field has a colour, and a line in the listing at the right with its value.
The cursor in one of the two takes the other along.  A file that is not
right is shown as far as it can be read, with what is wrong and where.

The formats: those of stdlib/formats.sl (ElfFile, PngFile, GzipHead, ZipFile,
DnsMessage, and their parts), and those an open L2 file or the one named
after the format describes; a program with its text is built for them.

COMMANDS
" strbuf_append
    "hex" help-cmds-of
end
