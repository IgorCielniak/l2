# mux_wire - what a script of `l2 mux` (mux_api.sl) and the server
# (mux_scripts.sl) say to each other, on a socket that only the two have
#
# A message: the length of what follows the header (u32), its kind (u32),
# both little-endian.  In it numbers are 8 bytes, texts their length as a
# number and the bytes.  The first number of all that a script says is the
# call it does it in (0: none).
#
#   script -> server: each is answered with ANSWER, but for DONE and READY
#     COMMAND  text                 run it, as at `:`; the answer is what it says
#     BIND     table, key, repeat, id
#     DEFINE   name, id             a command
#     DOC      kind, name, text     of a key (kind: its table) or a command ("")
#     SAY      how, text            MuxSaid: a message, an error
#     TYPE     pane, text           for the program in a pane (0: the call's)
#     KEYS     text                 as if the user typed them: `C-b %`
#     ON       event, id            have it run when that happens
#     PART     name, text           what #{name} is from now on
#     READY    stays                the file has run; stays: there is more to do
#     DONE     ok, text             the call is over; why not, when it failed
#   server -> script
#     ANSWER   ok, text
#     CALL     call, id, session, window, pane, text   run what has that id

import stdlib.sl
import str.sl
import strbuf.sl
import enum.sl

const MUX_WIRE_MAX 4194304      # a message that is longer is not read
const MUX_WIRE_HEAD 8

enum MuxWire
    command bind define doc say type keys on part ready done
    answer call
end

enum MuxSaid message error end

#mux_wire_int [*, sb:ptr | n:int] -> [* | sb:ptr]
word mux_wire_int 8 strbuf_append_le end

#mux_wire_str [*, sb:ptr | s:str] -> [* | sb:ptr]
word mux_wire_str let sb s:str in sb s.len mux_wire_int s strbuf_append end end

#mux_wire_begin [*, sb:ptr | kind:MuxWire] -> [*, sb:ptr | at:int]
# A message's header at the end of the buffer; its length is filled in by
# mux_wire_end with that place.
word mux_wire_begin
    let sb kind in
        sb strbuf_len let at in sb 0 4 strbuf_append_le kind as int 4 strbuf_append_le at end
    end
end

#mux_wire_end [*, sb:ptr | at:int] -> [* | sb:ptr]
word mux_wire_end
    let sb at in sb strbuf_data at + sb strbuf_len at - MUX_WIRE_HEAD - u32! sb end
end

#mux_wire_take_int [* | s:str] -> [*, n:int | rest:str]
# The number a message goes on with; 0 when it is too short.
word mux_wire_take_int
    let s:str in s.len 8 < if 0 "" else s.ptr @ s.ptr 8 + s.len 8 - end end
end

#mux_wire_take_str [* | s:str] -> [*, text:str | rest:str]
# The text it goes on with (in the message's bytes), "" when it is too short.
word mux_wire_take_str
    mux_wire_take_int let n s:str in
        n s.len u<= if s.ptr n s.ptr n + s.len n - else "" "" end
    end
end

#mux_wire_next [* | s:str] -> [*, kind:int, body:str | whole:int]
# The first message of what came: its bytes in all, 0 when it is not all
# there yet, -1 for one no one would write.
word mux_wire_next
    let s:str in
        s.len MUX_WIRE_HEAD < if 0 "" 0 ret end
        s.ptr u32@ let n in
            n MUX_WIRE_MAX > if 0 "" -1 ret end
            s.len MUX_WIRE_HEAD n + < if 0 "" 0 ret end
            s.ptr 4 + u32@ s.ptr MUX_WIRE_HEAD + n MUX_WIRE_HEAD n +
        end
    end
end
