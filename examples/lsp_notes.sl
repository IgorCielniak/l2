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

#word-byte? [* | byte] -> [* | flag]
# A letter, digit or a byte of a UTF-8 sequence.
word word-byte?
    dup 128 >= if drop 1 ret end
    dup is_alpha? swap is_digit? or
end

#word-at [*, text, text_len | offset] -> [*, start | end]
# The word around the offset (start = end when there is none).
word word-at
    with a n off in
        off @
        while dup 0 > if a @ over + 1 - c@ word-byte? else 0 end do 1 - end
        off @
        while dup n @ < if a @ over + c@ word-byte? else 0 end do 1 + end
    end
end

#count-word [*, text, text_len, word | word_len] -> [* | n]
# The occurrences of the word as a whole word.
word count-word
    0 0
    with a n wa wn count at in
        while at @ n @ < do
            a @ at @ + c@ word-byte? if
                # (a word starts here: the whole of it, then past it)
                a @ n @ at @ word-at
                with s e in
                    e @ s @ - wn @ == if
                        a @ s @ + wn @ wa @ wn @ streq if count count @ 1 + ! end
                    end
                    at e @ !
                end
            else
                at at @ 1 + !
            end
        end
        count @
    end
end

#times [* | n] -> [*, addr | len]
# "once", "N times".
word times
    dup 1 == if drop "once" ret end
    int>str " times" str_cat
end

#hover [* | params] -> [* | result]
# "WORD: N times in this note", over the word.
word hover
    with p in
        p @ lsp_param_uri lsp_doc not if 2drop 0 ret end
        with ta tn in
            ta @ tn @ p @ lsp_param_pos lsp_offset
            ta @ tn @ rot word-at
            with s e in
                s @ e @ == if 0 ret end
                ta @ s @ + e @ s @ -
                with wa wn in
                    "**" wa @ wn @ str_cat "**: " str_cat ta @ tn @ wa @ wn @ count-word times str_cat
                    " in this note" str_cat
                    with ma mn in
                        json_new_object "kind" "markdown" json_new_str json_set
                        "value" ma @ mn @ json_new_str json_set
                        ma @ mn @ str_free
                        with contents in
                            json_new_object "contents" contents @ json_set
                            "range" ta @ tn @ s @ lsp_position ta @ tn @ e @ lsp_position lsp_range json_set
                        end
                    end
                end
            end
        end
    end
end

#todo-diagnostics [*, text | text_len] -> [* | diagnostics]
# A warning over each TODO.
word todo-diagnostics
    json_new_array 0
    with a n arr at in
        while at @ n @ < do
            a @ at @ + n @ at @ - "TODO" index_of
            dup 0 < if drop arr @ ret end
            at @ +
            with s in
                arr @
                json_new_object
                "range" a @ n @ s @ lsp_position a @ n @ s @ 4 + lsp_position lsp_range json_set
                "severity" 2 json_new_int json_set
                "source" "notes" json_new_str json_set
                "message" "something left to do" json_new_str json_set
                json_push arr swap !
                at s @ 4 + !
            end
        end
        arr @
    end
end

#changed [* | params] -> [*]
# The note's warnings, sent again (didOpen and didChange; the library has
# applied the change).
word changed
    lsp_param_uri
    with ua un in
        ua @ un @ lsp_doc not if 2drop ret end
        todo-diagnostics
        with diags in
            "textDocument/publishDiagnostics"
            json_new_object "uri" ua @ un @ json_new_str json_set "diagnostics" diags @ json_set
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
