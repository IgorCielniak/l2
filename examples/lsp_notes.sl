# A language server for plain-text notes, on stdlib/lsp.sl: hovering a word
# shows how often it occurs in the note, and each line with TODO in it is
# a warning.  The library keeps the open documents (their changes applied)
# and answers initialize, shutdown and exit; the server gives a handler for
# each method it answers.
#
# An editor starts it and talks LSP over stdin and stdout; the .stdin file
# is such a session (initialize, open a note, hover a word, change a line,
# shut down), each message after its Content-Length header.
#
#   l2 run examples/lsp_notes.sl < examples/lsp_notes.stdin

import fmt.sl
import lsp.sl
import lang/short_circuit.sl

# A letter, digit or a byte of a UTF-8 sequence.
[* | byte:int] -> [* | bool]
word word-byte?
    let c in c 128 >= c is_alnum? or end
end

# The word around the offset (start = stop when there is none).
[*, text:str | offset:int] -> [*, start:int | stop:int]
word word-at
    dup let text:str start stop in
        while start 0 > and-if text.ptr start + 1 - u8@ word-byte? end do 1 start-! end
        while stop text.len < and-if text.ptr stop + u8@ word-byte? end do 1 stop+! end
        start stop
    end
end

# The occurrences of the word as a whole word.
[*, text:str | w:str] -> [* | n:int]
word count-word
    0 0
    let text:str w:str n at in
        while at text.len < do
            text.ptr at + u8@ word-byte? if
                # (a word starts here: the whole of it, then past it)
                text at word-at
                let start stop in
                    text.ptr start + stop start - w streq if 1 n+! end
                    stop at!
                end
            else
                1 at+!
            end
        end
        n
    end
end

# How often the word is in the note (a new string).
[*, text:str | w:str] -> [* | message:str]
word times-in
    let text:str w:str in
        text w count-word let n in
            n 1 == if w "**%s**: once in this note" sprintf else w n "**%s**: %d times in this note" sprintf end
        end
    end
end

# How often the word under the mouse is in the note, for a request to hover.
[* | params:ptr] -> [* | result:ptr|0]
word hover
    let p in
        p lsp_param_uri lsp_doc not if 2drop 0 ret end
        let text:str in
            text text p lsp_param_pos lsp_offset word-at
            let start stop in
                start stop == if 0 ret end
                text.ptr start + stop start -
                let w:str in
                    text w times-in
                    let message:str in
                        json_new_object
                        "contents"
                            json_new_object
                            "kind" "markdown" json_new_str json_set
                            "value" message json_new_str json_set
                        json_set
                        "range" text start lsp_position text stop lsp_position lsp_range json_set
                        message str_free
                    end
                end
            end
        end
    end
end

# A warning over each TODO.
[* | text:str] -> [* | diagnostics:ptr]
word todo-diagnostics
    json_new_array 0
    let text:str found at in
        begin
            text.ptr at + text.len at - "TODO" index_of
            dup 0 < if drop found ret end
            at +
            let start in
                found
                json_new_object
                "range" text start lsp_position text start 4 + lsp_position lsp_range json_set
                "severity" 2 json_new_int json_set
                "source" "notes" json_new_str json_set
                "message" "something left to do" json_new_str json_set
                json_push found!
                start 4 + at!
            end
        again
    end
end

# The note's warnings, sent again (didOpen and didChange; the library has
# applied the change).
[* | params:ptr] -> [*]
word changed
    lsp_param_uri
    let uri:str in
        uri lsp_doc not if 2drop ret end
        todo-diagnostics
        let diags in
            "textDocument/publishDiagnostics"
            json_new_object "uri" uri json_new_str json_set "diagnostics" diags json_set
            lsp_notify
        end
    end
end

word main
    json_new_object "hoverProvider" 1 json_new_bool json_set lsp_capabilities
    "notes" "1.0" lsp_server_info
    "textDocument/hover" &hover lsp_on_request
    "textDocument/didOpen" &changed lsp_on_notify
    "textDocument/didChange" &changed lsp_on_notify
    lsp_run
end
