# A language server for plain-text notes, on libs/lsp.sl: hovering a word
# shows how often it occurs in the note, and each line with TODO in it is
# a warning.  The library keeps the open documents (their changes applied)
# and answers initialize, shutdown and exit; the server gives a handler for
# each method it answers.
#
# An editor starts it and talks LSP over stdin and stdout; the .stdin file
# is such a session (initialize, open a note, hover a word, change a line,
# shut down), each message after its Content-Length header.
#
#   ./l2 run examples/lsp_notes.sl < examples/lsp_notes.stdin

import ../libs/lsp.sl
import short_circuit.sl

# A letter, digit or a byte of a UTF-8 sequence.
[* | byte:int] -> [* | bool]
word word-byte?
    dup 128 >= if drop 1 ret end
    dup is_alpha? swap is_digit? or
end

# The word around the offset (start = end when there is none).
[*, text:ptr, text_len:int | offset:int] -> [*, start:any | end:any]
word word-at
    let a n off in
        off
        while dup 0 > and-if a over + 1 - u8@ word-byte? end do 1 - end
        off
        while dup n < and-if a over + u8@ word-byte? end do 1 + end
    end
end

# The occurrences of the word as a whole word.
[*, text:ptr, text_len:int, word:ptr | word_len:int] -> [* | n:int]
word count-word
    0 0
    let a n wa wn count_ at in
        while at n < do
            a at + u8@ word-byte? if
                # (a word starts here: the whole of it, then past it)
                a n at word-at
                let s e in
                    e s - wn == if
                        a s + wn wa wn streq if 1 count_+! end
                    end
                    e at!
                end
            else
                1 at+!
            end
        end
        count_
    end
end

# "once", "N times".
[* | n:int] -> [*, addr:ptr | len:int]
word times
    dup 1 == if drop "once" ret end
    int>str " times" str_cat
end

# "WORD: N times in this note", over the word.
[* | params:ptr] -> [* | result:ptr|0]
word hover
    let p in
        p lsp_param_uri lsp_doc not if 2drop 0 ret end
        let ta tn in
            ta tn p lsp_param_pos lsp_offset
            ta tn rot word-at
            let s e in
                s e == if 0 ret end
                ta s + e s -
                let wa wn in
                    "**" wa wn str_cat "**: " str_cat ta tn wa wn count-word times str_cat
                    " in this note" str_cat
                    let ma mn in
                        json_new_object "kind" "markdown" json_new_str json_set
                        "value" ma mn json_new_str json_set
                        ma mn str_free
                        let contents in
                            json_new_object "contents" contents json_set
                            "range" ta tn s lsp_position ta tn e lsp_position lsp_range json_set
                        end
                    end
                end
            end
        end
    end
end

# A warning over each TODO.
[*, text:ptr | text_len:int] -> [* | diagnostics:ptr]
word todo-diagnostics
    json_new_array 0
    let a n arr at in
        while at n < do
            a at + n at - "TODO" index_of
            dup 0 < if drop arr ret end
            at +
            let s in
                arr
                json_new_object
                "range" a n s lsp_position a n s 4 + lsp_position lsp_range json_set
                "severity" 2 json_new_int json_set
                "source" "notes" json_new_str json_set
                "message" "something left to do" json_new_str json_set
                json_push arr!
                s 4 + at!
            end
        end
        arr
    end
end

# The note's warnings, sent again (didOpen and didChange; the library has
# applied the change).
[* | params:ptr] -> [*]
word changed
    lsp_param_uri
    let ua un in
        ua un lsp_doc not if 2drop ret end
        todo-diagnostics
        let diags in
            "textDocument/publishDiagnostics"
            json_new_object "uri" ua un json_new_str json_set "diagnostics" diags json_set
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
