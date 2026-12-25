import stdlib.sl
import gvars.sl
import arr.sl
import str.sl
import strbuf.sl
import bufio.sl

# br_int on readers whose buffers end at every place of a number, against
# one that has the whole text, and bw_int, bw_uint and bw_hex against the
# strbuf words.

global seed
global bad

#rnd [* | n:int] -> [* | x:int]
word rnd
    seed @ 6364136223846793005 * 1442695040888963407 + dup seed!
    33 shr swap %
end
wrapping

#reader [*, addr:ptr, n:int | cap:int] -> [*, fd:Fd | br:ptr]
# A reader of a pipe with the text (closed after it).
word reader
    let a n cap in
        open_pipe let r w in
            w a n write_all ignore w close ignore
            r r cap br_new
        end
    end
end

#ints [*, addr:ptr, n:int | cap:int] -> [* | sb:ptr]
# What br_int gives until the end of the input, and the bytes it stops at.
word ints
    64 strbuf_new let sb in
        reader let fd br in
            begin
                br br_int let x ok in
                    sb x strbuf_append_int ok if " " else "! " end strbuf_append drop
                    ok not if
                        br br_getc let c in
                            c 0 < if break end
                            sb c strbuf_append_char drop
                        end
                    end
                end
            again
            br br_free fd close ignore
        end
        sb
    end
end

#text [* | n:int] -> [* | sb:ptr]
# Numbers, spaces, signs and other bytes, n pieces.
word text
    16 strbuf_new let sb in
        for
            sb 9 rnd match
                [0] => " " strbuf_append
                [1] => "\n\t\r  " strbuf_append
                [2] => "-" strbuf_append
                [3] => "x" strbuf_append
                [4] => "9223372036854775807 -9223372036854775808 99999999999999999999" strbuf_append
                [5] => " -" strbuf_append 1000000 rnd strbuf_append_int
                [_] => 1 62 rnd shl rnd strbuf_append_int " " strbuf_append
            end drop
        end
        sb
    end
end

word main
    3 seed!
    60 for
        40 rnd text let t in
            t strbuf_str 65536 ints let want in
                16 40 range let cap in
                    t strbuf_str cap ints let got in
                        got strbuf_str want strbuf_str streq not if bad 1 +! got strbuf_str puts want strbuf_str puts end
                        got strbuf_free
                    end
                end end
                want strbuf_free
            end
            t strbuf_free
        end
    end
    "12 -7 +5 - 6 -\n8x9 007 -0" 4096 ints dup strbuf_str puts strbuf_free
    # a writer of the smallest buffer, into a pipe
    open_pipe let r w in
        w 64 bw_new 16 strbuf_new let bw sb in
            [ 0 1 -1 9 10 99 100 255 256 4294967296 9223372036854775807 -9223372036854775808 ]
            dup foreach let x in
                bw x bw_int 32 bw_char x bw_uint 32 bw_char x bw_hex bw_cr drop
                sb x strbuf_append_int 32 strbuf_append_char x strbuf_append_uint 32 strbuf_append_char
                x strbuf_append_hex 10 strbuf_append_char drop
            end end
            arr_free
            bw bw_free w close ignore
            r 4096 br_new let br in
                begin
                    br br_line not if 2drop break end
                    let line:str in
                        sb strbuf_str line contains? not if bad 1 +! end
                        line puts
                    end
                again
                br br_free
            end
            sb strbuf_free
        end
        r close ignore
    end
    bad @ 0 == if "ok" puts end
    0
end
