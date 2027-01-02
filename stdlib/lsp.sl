# lsp.sl: language servers in L2 (the Language Server Protocol, JSON-RPC
# over stdin and stdout)
#
#   import lsp.sl
#
#   [* | params:any] -> [* | result:any]
#   word hover
#       dup lsp_param_uri lsp_doc not if 2drop drop 0 ret end ...
#       "some text" json_new_str ...    # the result: a JSON node (json.sl), or 0 for null
#   end
#
#   word main
#       json_new_object "hoverProvider" 1 json_new_bool json_set lsp_capabilities
#       "my-server" "1.0" lsp_server_info
#       "textDocument/hover" &hover lsp_on_request
#       "textDocument/didSave" &saved lsp_on_notify
#       lsp_run                          # serves until `exit`; the exit status
#   end
#
# A request's handler [* | params:any] -> [* | result:any] answers with the node it
# returns (0: null; the library frees it once sent); lsp_fail in it answers
# with an error instead.  A notification's handler [* | params:any] -> [*]
# answers nothing.  The params node is the message's (0 when it has none)
# and is freed after the handler.
#
# The library answers initialize (the capabilities given, with
# textDocumentSync 2, incremental, unless they say otherwise, and the
# server's name and version; a handler of initialize sees its params
# first, its result unused), shutdown and exit, and keeps the open
# documents: didOpen, didChange (whole texts or ranges, in UTF-16 code
# units as LSP counts them) and didClose update the store before the
# server's own handler of the notification, if any, runs.  A request
# before initialize gets ServerNotInitialized, one after shutdown
# InvalidRequest, one nobody handles MethodNotFound; a notification
# nobody handles is ignored ($/cancelRequest too: requests are answered
# one at a time, in order).  exit ends lsp_run with 0 after shutdown,
# else 1, as is the end of the input.
#
# lsp_on_idle's handler runs when no message is waiting and before
# shutdown is answered: work put off while the client sends, such as the
# diagnostics of a document that changed.  Work done by another program
# need not keep the client waiting: lsp_on_wait has the server call a
# handler when a descriptor has input, or after a time, while it waits for
# the next message (a compiler's output, a pause in the typing).
#
# lsp_notify sends a notification (textDocument/publishDiagnostics, ...),
# lsp_log a window/logMessage.  The position words convert between LSP's
# (line, UTF-16 character) and byte offsets in a text, the URI words
# between file: URIs and paths, and the JSON words build positions,
# ranges and locations.

import stdlib.sl
import str.sl
import strbuf.sl
import json.sl
import time.sl
import smap.sl
import dyn_arr.sl
import lang/short_circuit.sl
import lang/is.sl

# JSON-RPC's and LSP's error codes.
const LSP_PARSE_ERROR -32700
const LSP_INVALID_REQUEST -32600
const LSP_METHOD_NOT_FOUND -32601
const LSP_INVALID_PARAMS -32602
const LSP_INTERNAL_ERROR -32603
const LSP_SERVER_NOT_INITIALIZED -32002
const LSP_REQUEST_FAILED -32803
const LSP_REQUEST_CANCELLED -32800

# window/logMessage's types.
const LSP_LOG_ERROR 1
const LSP_LOG_WARNING 2
const LSP_LOG_INFO 3
const LSP_LOG_LOG 4

global __lsp_requests                     # method -> handler
global __lsp_notes                        # method -> handler
global __lsp_caps                         # the capabilities (a JSON object), or 0
global __lsp_name                         # the server's name and version (strings), or 0
global __lsp_name_n
global __lsp_version
global __lsp_version_n
global __lsp_state                        # 0 before initialize, 1 running, 2 shut down
global __lsp_err_code                     # the error lsp_fail gave the request (0: none)
global __lsp_err_msg                      # its message (a string of its own)
global __lsp_err_n
global __lsp_in                           # the input read and not taken yet (a strbuf)
global __lsp_in_at                        # where in it the next message starts
global __lsp_docs:Map(str int)            # uri -> the document's index in __lsp_doc_*
global __lsp_doc_uris:List(str)           # the open documents' URIs (copies; "" once closed)
global __lsp_doc_texts:List(ptr)          # their texts (a strbuf each, 0 once closed)
global __lsp_doc_vers:List(int)           # their versions
global __lsp_next_id                      # the next id of a request the server sends
global __lsp_idle:ptr( -> )               # the idle handler, or 0
global __lsp_ending                       # shutdown is being answered
global __lsp_wait_fn:ptr(ready:bool -> )  # lsp_on_wait's handler, or 0
global __lsp_wait_fd                      # its descriptor (-1: none)
global __lsp_wait_end                     # when its time is up (monotonic_ns; 0: never)

# The tables, the first time.
[*] -> [*]
word __lsp_init
    __lsp_requests @ if ret end
    32 smap_new __lsp_requests! 32 smap_new __lsp_notes!
    16 smap_new __lsp_docs! strlist_new __lsp_doc_uris!
    16 da_new __lsp_doc_texts! 16 da_new __lsp_doc_vers!
    65536 strbuf_new __lsp_in!
    1 __lsp_next_id!
end

# handler answers requests of the method.
[*, method:ptr, method_len:int | handler:ptr(params:any -> result:any)] -> [*]
word lsp_on_request
    __lsp_init
    let a n f in
        __lsp_requests @ a n f smap_set __lsp_requests!
    end
end

# handler takes notifications of the method.
[*, method:ptr, method_len:int | handler:ptr(params:any -> )] -> [*]
word lsp_on_notify
    __lsp_init
    let a n f in
        __lsp_notes @ a n f smap_set __lsp_notes!
    end
end

# handler runs whenever no message is waiting (before the
# server waits for the next) and before shutdown is answered: work put
# off until the client stops sending, such as diagnostics after a burst
# of changes.
[* | handler:ptr( -> )] -> [*]
word lsp_on_idle __lsp_idle! end

# In an idle handler: it runs before shutdown is answered, and none runs
# after it (what it would put off or leave to lsp_on_wait is done now).
[*] -> [* | bool]
word lsp_ending? __lsp_ending @ end

# While the server waits for the next message, handler
# is called once: with 1 when the descriptor has input or has ended, with
# 0 when ms milliseconds from now have passed before that (fd -1: only the
# time, ms -1: only the descriptor).  It replaces the one set before, and
# may set the next; a handler of 0 takes it away.
[*, fd:int, ms:int | handler:ptr(ready:bool -> )] -> [*]
word lsp_on_wait
    __lsp_wait_fn!
    dup 0 < if drop 0 else 1000000 * monotonic_ns + end __lsp_wait_end!
    __lsp_wait_fd!
end

# The capabilities initialize answers with (a JSON object, the library's
# from then on).
[* | caps:ptr] -> [*]
word lsp_capabilities __lsp_caps! end

# The serverInfo initialize answers with.
[*, name:ptr, name_len:int, version:ptr | version_len:int] -> [*]
word lsp_server_info
    str_copy __lsp_version_n! __lsp_version!
    str_copy __lsp_name_n! __lsp_name!
end

# Answers the request being handled with this error (what its handler
# returns is dropped).
[*, code:int, message:ptr | message_len:int] -> [*]
word lsp_fail
    str_copy __lsp_err_n! __lsp_err_msg! __lsp_err_code!
end

# ---------------------------------------------------------------------------
#  The transport
# ---------------------------------------------------------------------------

# More input (the bytes read; 0 at its end, or on an error).
[*] -> [* | n:int]
word __lsp_fill
    __lsp_in @
    let sb in
        # (what was taken goes)
        __lsp_in_at @ 0 > if
            sb strbuf_data dup __lsp_in_at @ + sb strbuf_len __lsp_in_at @ - memmove
            sb sb strbuf_len __lsp_in_at @ - strbuf_truncate drop
            0 __lsp_in_at!
        end
        sb 65536 strbuf_reserve __lsp_in!
        __lsp_in @ sb!
        -4 while dup -4 == do drop 0 sb strbuf_data sb strbuf_len + 65536 syscall.read end
        dup 0 <= if drop 0 ret end
        dup sb 8 + sb strbuf_len rot + !
    end
end

# The first message in bytes read, as LSP and the Debug Adapter Protocol frame
# it: where its content starts, and its size (-1: the headers give none).
# start is -1 when the headers have not all come yet; whether the content has
# is for the caller to see (start size + is not more than len).
[*, addr:ptr | len:int] -> [*, start:int | size:int]
word lsp_frame_find
    let a n in
        a n "\r\n\r\n" index_of
        let k in
            k 0 < if -1 -1 ret end
            k 4 + a over __lsp_length
        end
    end
end

# A message (JSON, freed) with its headers, as it is sent: a new string.
[* | own node:ptr] -> [*, own addr:ptr | len:int]
word lsp_frame
    1024 strbuf_new over json_emit
    let m sb in
        m json_free
        64 strbuf_new "Content-Length: " strbuf_append sb strbuf_len strbuf_append_int "\r\n\r\n" strbuf_append
        sb strbuf_str strbuf_append strbuf_detach
        sb strbuf_free
    end
end

# The Content-Length the headers give (-1: none).
[*, addr:ptr | len:int] -> [* | n:int]
word __lsp_length
    lines -1 0
    let sl n i in
        while i sl strlist_len < do
            sl i strlist_get
            let a l in
                l 0 > if
                    a l + 1 - u8@ 13 == if -1 l+! end
                end
                a l 58 index_of_byte
                let c in
                    c 0 > if
                        a c to_lower
                        2dup "content-length" streq
                        let ka kn yes in
                            ka kn str_free
                            yes if
                                a c + 1 + l c - 1 - trim parse_int if n! else drop end
                            end
                        end
                    end
                end
            end
            1 i+!
        end
        sl strlist_free
        n
    end
end

# The input read and not yet taken.
[*] -> [*, addr:ptr | len:int]
word __lsp_unread __lsp_in @ strbuf_data __lsp_in_at @ + __lsp_in @ strbuf_len __lsp_in_at @ - end

# The next message's content (a string of its own); 0 at the end of the
# input.
[*] -> [*, addr:ptr|0, len:int | ok:bool]
word __lsp_read
    begin
        __lsp_unread
        let a n in
            a n lsp_frame_find
            let start size in
                start 0 >= if
                    # (no length: the headers are dropped, the next message read)
                    size 0 < if start __lsp_in_at+! continue end
                    start size + n <= if
                        start size + __lsp_in_at+!
                        a start + size str_copy 1 ret
                    end
                end
            end
        end
        __lsp_fill 0 == if 0 0 0 ret end
    again
end

# Writes the message (and frees it).
[* | node:ptr] -> [*]
word __lsp_send
    lsp_frame let a n in
        1 a n write_all ignore
        a n str_free
    end
end

# A new message object, {"jsonrpc": "2.0"}.
[*] -> [* | node:ptr]
word __lsp_message
    json_new_object "jsonrpc" "2.0" json_new_str json_set
end

# The answer to request ID (a JSON node, taken): with the result, or the
# error (a JSON object) when it is not 0.
[*, id:ptr, result:ptr | error:ptr] -> [*]
word __lsp_respond
    let id r e in
        __lsp_message "id" id json_set
        e if
            r json_free "error" e json_set
        else
            "result" r dup 0 == if drop json_new_null end json_set
        end
        __lsp_send
    end
end

# {"code": CODE, "message": MESSAGE}.
[*, code:int, message:ptr | message_len:int] -> [* | node:ptr]
word __lsp_error_node
    let c a n in
        json_new_object "code" c json_new_int json_set "message" a n json_new_str json_set
    end
end

# Sends a notification (PARAMS: a JSON node, taken; 0 for none).
[*, method:ptr, method_len:int | params:ptr] -> [*]
word lsp_notify
    let a n p in
        __lsp_message "method" a n json_new_str json_set
        p if "params" p json_set end
        __lsp_send
    end
end

# Sends a request to the client (PARAMS taken); its answer, when it
# comes, is read and dropped.
[*, method:ptr, method_len:int | params:ptr] -> [* | id:any]
word lsp_request
    let a n p in
        __lsp_next_id @
        __lsp_message "id" 3 pick json_new_int json_set "method" a n json_new_str json_set
        p if "params" p json_set end
        __lsp_send
        1 __lsp_next_id+!
    end
end

# A window/logMessage (TYPE: LSP_LOG_ERROR ... LSP_LOG_LOG).
[*, type:int, message:ptr | message_len:int] -> [*]
word lsp_log
    let t a n in
        "window/logMessage"
        json_new_object "type" t json_new_int json_set "message" a n json_new_str json_set
        lsp_notify
    end
end

# ---------------------------------------------------------------------------
#  Positions, URIs, JSON
# ---------------------------------------------------------------------------

# The byte offset of a position in the text (line from 0, character in
# UTF-16 code units from 0), clamped to its line's end and the text's.
[*, text:ptr, text_len:int, line:int | character:int] -> [* | offset:int]
word lsp_offset
    0 0
    let a n line ch at k in
        # (the line's start)
        while k line < at n < and do
            a at + n at - 10 index_of_byte
            dup 0 < if drop n at! else &at at rot + 1 + ! 1 k+! end
        end
        0
        while dup ch < at n < and do
            a at + u8@ 10 == if drop at ret end
            a at + n at - utf8_decode
            let cp size in
                cp 65535 > if 2 else 1 end +
                size at+!
            end
        end
        drop at
    end
end

# The position (line, UTF-16 character, from 0) of a byte offset in the
# text.
[*, text:ptr, text_len:int | offset:int] -> [*, line:any | character:any]
word lsp_position
    0 0 0
    let a n off line ch_ at in
        # (the lines before it)
        off n min
        let e in
            begin
                e at > if a at + e at - 10 index_of_byte else -1 end
                dup 0 < if drop break end
                &at at rot + 1 + ! 1 line+!
            again
        end
        while at off < at n < and do
            a at + u8@ 10 == if
                1 line+! 0 ch_! 1 at+!
            elif a at + u8@ 128 < if
                1 ch_+! 1 at+!
            else
                a at + n at - utf8_decode
                let cp size in
                    cp 65535 > if 2 else 1 end ch_+!
                    size at+!
                end
            end
        end
        line ch_
    end
end

# The UTF-16 code units of the UTF-8 text (LSP's length of it).
[*, addr:ptr | len:int] -> [* | n:int]
word lsp_utf16_len
    0
    let a n c_ in
        while n 0 > do
            a u8@ 128 < if
                1 c_+! 1 a+! -1 n+!
            else
                a n utf8_decode
                let cp size in
                    cp 65535 > if 2 else 1 end c_+!
                    size a+! n size - n!
                end
            end
        end
        c_
    end
end

# {"line": LINE, "character": CHARACTER}.
[*, line:int | character:int] -> [* | own node:ptr]
word lsp_pos
    let l c in
        json_new_object "line" l json_new_int json_set "character" c json_new_int json_set
    end
end

# {"start": ..., "end": ...}.
[*, line:int, character:int, end_line:int | end_character:int] -> [* | own node:ptr]
word lsp_range
    let l c el ec in
        json_new_object "start" l c lsp_pos json_set "end" el ec lsp_pos json_set
    end
end

# {"uri": URI, "range": RANGE}.
[*, uri:ptr, uri_len:int | range:ptr] -> [* | own node:ptr]
word lsp_location
    let a n r in
        json_new_object "uri" a n json_new_str json_set "range" r json_set
    end
end

# A byte a URI's path writes as it is.
[* | byte:int] -> [* | bool]
word __lsp_unreserved?
    let b in
        b is_alnum? if 1 ret end
        b is? [45 | 46 | 95 | 126 | 47]
    end
end

# The uppercase hexadecimal digit of 0 .. 15.
[* | value:int] -> [* | byte:int]
word __lsp_hex_upper hex_char dup 96 > if 32 - end end

# The file: URI of an absolute path (a new string).
[*, path:ptr | path_len:int] -> [*, own addr:ptr | len:int]
word lsp_path_to_uri
    let a n in
        n 8 + strbuf_new "file://" strbuf_append 0
        let sb i in
            while i n < do
                a i + u8@
                let b in
                    b __lsp_unreserved? if
                        sb b strbuf_append_char sb!
                    else
                        sb 37 strbuf_append_char b 4 shr __lsp_hex_upper strbuf_append_char
                        b 15 band __lsp_hex_upper strbuf_append_char sb!
                    end
                end
                1 i+!
            end
            sb strbuf_detach
        end
    end
end

# The path of a file: URI (%XX decoded; a new string); any other URI as it
# is.
[*, uri:ptr | uri_len:int] -> [*, own addr:ptr | len:int]
word lsp_uri_to_path
    2dup "file://" starts_with? not if str_copy ret end
    7 - swap 7 + swap
    # (file://host/path: the path)
    2dup 47 index_of_byte
    dup 0 > if
        let a n s in a s + n s - end
    else
        drop
    end
    let a n in
        n 1 + strbuf_new 0
        let sb i in
            while i n < do
                a i + u8@
                let b in
                    b 37 == i 2 + n < and if
                        a i + 1 + u8@ hex_digit_value a i + 2 + u8@ hex_digit_value
                        let h l in
                            h 0 >= l 0 >= and if
                                sb h 16 * l + strbuf_append_char sb!
                                3 i+!
                            else
                                sb b strbuf_append_char sb!
                                1 i+!
                            end
                        end
                    else
                        sb b strbuf_append_char sb!
                        1 i+!
                    end
                end
            end
            sb strbuf_detach
        end
    end
end

# params.textDocument.uri (0 0 when it has none).
[* | params:ptr] -> [*, addr:ptr | len:int]
word lsp_param_uri "textDocument" json_get "uri" json_get json_str end

# params.position's line and character.
[* | params:ptr] -> [*, line:int | character:int]
word lsp_param_pos
    "position" json_get
    dup "line" json_get json_int swap "character" json_get json_int
end

# ---------------------------------------------------------------------------
#  Documents
# ---------------------------------------------------------------------------

# The open document's index, or -1.
[*, uri:ptr | uri_len:int] -> [* | index:int]
word __lsp_doc_index
    __lsp_docs@ -rot smap_find not if drop -1 end
end

# The text of an open document (valid until it changes).
[*, uri:ptr | uri_len:int] -> [*, addr:ptr|0, len:int | found:int]
word lsp_doc
    __lsp_init
    __lsp_doc_index
    dup 0 < if drop 0 0 0 ret end
    __lsp_doc_texts@ swap da_get dup strbuf_data swap strbuf_len 1
end

# The version the client gave the open document (-1: not open).
[*, uri:ptr | uri_len:int] -> [* | version:any]
word lsp_doc_version
    __lsp_doc_index dup 0 < if ret end
    __lsp_doc_vers@ swap da_get
end

# The URIs of the open documents (a new string list of the store's
# strings; strlist_free it).
[*] -> [* | own sl:List(str)]
word lsp_docs
    __lsp_init
    strlist_new 0
    let sl i in
        while i __lsp_doc_uris@ strlist_len < do
            __lsp_doc_texts@ i da_get if sl __lsp_doc_uris@ i strlist_get strlist_push sl! end
            1 i+!
        end
        sl
    end
end

# The document's text (a new one, or the open one's replaced).
[*, uri:ptr, uri_len:int, text:ptr, text_len:int | version:int] -> [*]
word __lsp_open
    let ua un ta tn v in
        ua un __lsp_doc_index
        dup 0 < if
            drop
            ua un str_copy
            let ca cn in
                __lsp_doc_uris@ strlist_len
                __lsp_doc_uris@ ca cn strlist_push __lsp_doc_uris!
                __lsp_docs@ ca cn 3 pick smap_set __lsp_docs!
                __lsp_doc_texts@ 0 da_push __lsp_doc_texts!
                __lsp_doc_vers@ 0 da_push __lsp_doc_vers!
            end
        end
        let i in
            __lsp_doc_texts@ i da_get dup if strbuf_free else drop end
            tn 1 + strbuf_new ta tn strbuf_append
            __lsp_doc_texts@ i rot da_set_at
            __lsp_doc_vers@ i v da_set_at
        end
    end
end

[*, uri:ptr | uri_len:int] -> [*]
word __lsp_close
    __lsp_doc_index
    dup 0 < if drop ret end
    let i in
        __lsp_doc_texts@ i da_get strbuf_free
        __lsp_doc_texts@ i 0 da_set_at
        __lsp_docs@ __lsp_doc_uris@ i strlist_get smap_remove 2drop
    end
end

# A change of didChange applied to document INDEX: its text, in place of
# its range's (or of the whole text, without a range).
[*, index:int | change:ptr] -> [*]
word __lsp_edit
    let i c in
        __lsp_doc_texts@ i da_get
        c "text" json_get json_str
        c "range" json_get
        let sb ta tn r in
            r 0 == if
                sb 0 strbuf_truncate ta tn strbuf_append drop ret
            end
            sb strbuf_data sb strbuf_len
            r "start" json_get dup "line" json_get json_int swap "character" json_get json_int lsp_offset
            sb strbuf_data sb strbuf_len
            r "end" json_get dup "line" json_get json_int swap "character" json_get json_int lsp_offset
            let s e in
                e s < if s e! end
                # (the text after the range, kept, then the new text and it)
                sb strbuf_data e + sb strbuf_len e - str_copy
                let ka kn in
                    sb s strbuf_truncate ta tn strbuf_append ka kn strbuf_append drop
                    ka kn str_free
                end
            end
        end
    end
end

# The store's part of a notification: didOpen, didChange and didClose.
[*, method:ptr, method_len:int | params:ptr] -> [*]
word __lsp_store
    let a n p in
        a n "textDocument/didOpen" streq if
            p "textDocument" json_get
            let d in
                d "uri" json_get json_str d "text" json_get json_str d "version" json_get json_int __lsp_open
            end
            ret
        end
        a n "textDocument/didChange" streq if
            p lsp_param_uri __lsp_doc_index
            let i in
                i 0 < if ret end
                p "contentChanges" json_get
                let cs in
                    0
                    while dup cs json_len < do
                        i cs 2 pick json_at __lsp_edit
                        1 +
                    end
                    drop
                end
                __lsp_doc_vers@ p "textDocument" json_get "version" json_get json_int i swap da_set_at
            end
            ret
        end
        a n "textDocument/didClose" streq if
            p lsp_param_uri __lsp_close
        end
    end
end

# ---------------------------------------------------------------------------
#  Dispatch
# ---------------------------------------------------------------------------

# initialize's answer: the capabilities, with textDocumentSync 2 unless
# they give it, and serverInfo.
[* | params:any] -> [* | result:ptr]
word __lsp_initialize
    drop
    __lsp_caps @ dup 0 == if drop json_new_object end
    dup "textDocumentSync" json_get 0 == if "textDocumentSync" 2 json_new_int json_set end
    0 __lsp_caps!
    let caps in
        json_new_object "capabilities" caps json_set
        __lsp_name @ if
            json_new_object "name" __lsp_name @ __lsp_name_n @ json_new_str json_set
            "version" __lsp_version @ __lsp_version_n @ json_new_str json_set
            let info in
                "serverInfo" info json_set
            end
        end
    end
end

# A request answered.
[*, id:any, method:ptr, method_len:int | params:any] -> [*]
word __lsp_request
    let id a n p in
        0 __lsp_err_code!
        __lsp_state @ 0 == a n "initialize" streq not and if
            id 0 LSP_SERVER_NOT_INITIALIZED "the server is not initialized" __lsp_error_node __lsp_respond ret
        end
        __lsp_state @ 2 == if
            id 0 LSP_INVALID_REQUEST "the server is shut down" __lsp_error_node __lsp_respond ret
        end
        a n "initialize" streq if
            # (the server's own handler sees the params; the library answers)
            __lsp_requests @ "initialize" smap_find if p swap call json_free else drop end
            1 __lsp_state! id p __lsp_initialize 0 __lsp_respond ret
        end
        a n "shutdown" streq if
            # (the work put off, done before the server stops)
            __lsp_idle@ if 1 __lsp_ending! __lsp_idle@ call 0 __lsp_ending! end
            2 __lsp_state! id 0 0 __lsp_respond ret
        end
        __lsp_requests @ a n smap_find not if
            drop id 0 LSP_METHOD_NOT_FOUND "method not found: " a n str_cat __lsp_error_node __lsp_respond ret
        end
        p swap call
        let r in
            __lsp_err_code @ if
                id r __lsp_err_code @ __lsp_err_msg @ __lsp_err_n @ __lsp_error_node __lsp_respond
                __lsp_err_msg @ __lsp_err_n @ str_free
            else
                id r 0 __lsp_respond
            end
        end
    end
end

# A message handled: 0 after exit.
[* | message:any] -> [* | going:any]
word __lsp_handle
    let m in
        m "method" json_get json_str m "id" json_get m "params" json_get
        let a n id p in
            n 0 == if 1 ret end
            id if
                id json_type JSON_NULL != if
                    # (an id of its own: the message is freed after)
                    id json_type JSON_INT == if id json_int json_new_int else id json_str json_new_str end
                    a n p __lsp_request 1 ret
                end
            end
            a n "exit" streq if 0 ret end
            a n p __lsp_store
            __lsp_notes @ a n smap_find if p swap call else drop end
            1
        end
    end
end

# Whether a message is waiting: a whole one read, or input to read.
[*] -> [* | bool]
word __lsp_waiting?
    __lsp_unread lsp_frame_find drop 0 >= if 1 ret end
    8 blk_alloc
    let pfd in
        pfd 0 u32! pfd 4 + 1 u16!
        pfd 1 0 syscall.poll
        pfd 8 blk_free
        0 >
    end
end

# Waits for the next message, lsp_on_wait's handler called on the way.
[*] -> [*]
word __lsp_wait
    16 blk_alloc
    let pfd in
        while __lsp_wait_fn@ and-if __lsp_unread lsp_frame_find drop 0 < end do
            pfd 0 u32! pfd 4 + 1 u32!
            pfd 8 + __lsp_wait_fd @ u32! pfd 12 + 1 u32!
            pfd 2
            __lsp_wait_end @ dup if monotonic_ns - 999999 + 1000000 / 0 max else drop -1 end
            syscall.poll
            let n in
                n 0 < n -4 != and if break end
                n 0 > if pfd 4 + u32@ 16 shr if break end end
                n 0 > n 0 == __lsp_wait_end @ monotonic_ns <= and or if
                    __lsp_wait_fn@ 0 __lsp_wait_fn! n 0 > swap call
                end
            end
        end
        pfd 16 blk_free
    end
end

# The library's state freed (lsp_run's end): the handlers, the documents,
# the input and the strings it keeps.
[*] -> [*]
word __lsp_free
    __lsp_requests @ 0 == if ret end
    __lsp_requests @ smap_free __lsp_notes @ smap_free __lsp_docs@ smap_free
    0
    while dup __lsp_doc_uris@ strlist_len < do
        __lsp_doc_uris@ over strlist_get str_free
        __lsp_doc_texts@ over da_get dup if strbuf_free else drop end
        1 +
    end
    drop
    __lsp_doc_uris@ strlist_free __lsp_doc_texts@ da_free __lsp_doc_vers@ da_free
    __lsp_in @ strbuf_free
    __lsp_name @ if __lsp_name @ __lsp_name_n @ str_free __lsp_version @ __lsp_version_n @ str_free end
    __lsp_caps @ if __lsp_caps @ json_free end
    0 __lsp_requests! 0 __lsp_name! 0 __lsp_caps! 0 __lsp_wait_fn!
end

# Serves the client on stdin and stdout until exit (0 after shutdown,
# else 1) or the end of the input (1).
[*] -> [* | status:any]
word lsp_run
    __lsp_init
    while
        __lsp_idle@ if __lsp_waiting? not if __lsp_idle@ call end end
        __lsp_wait
        __lsp_read
    do
        let a n in
            a n json_parse
            let m in
                m 0 == if
                    json_new_null 0 LSP_PARSE_ERROR json_error __lsp_error_node __lsp_respond
                else
                    m __lsp_handle
                    m json_free
                    not if
                        a n str_free
                        __lsp_free
                        __lsp_state @ 2 == if 0 else 1 end ret
                    end
                end
            end
            a n str_free
        end
    end
    2drop
    __lsp_free
    1
end
