# lev_fake_lsp - a language server for test_lev.sl's tests of lev's LSP
# client, on libs/lsp.sl: scripted answers from the documents' text.
#
#   lev_fake_lsp [--log PATH] [--full] [--die PATH]
#
#   --log PATH   each message's method appended to PATH, a line each
#                (didOpen, didChange and didSave with the version), and
#                "end STATUS" when it ends
#   --full       the changes sent whole (textDocumentSync 1), not as ranges
#   --die PATH   it ends (exit 3) after initialized, the first time (while
#                PATH is not there; it makes it)
#
# What it answers, from the open document's text (positions in UTF-16):
#   diagnostics     "bad" an error, "meh" a warning, at each one
#   hover           "hover WORD" (WORD "crash": it ends, exit 3)
#   definition      WORD on the line "def WORD"; declaration on "decl WORD"
#   references      each WORD
#   completion      alpha (a snippet: alpha(${1:x}, ${2:y})$0), alps, beta
#                   (a textEdit: beta_edit)
#   signatureHelp   "f(a, b)", the parameter the commas before the cursor
#                   (after the last '(') say
#   rename          each WORD (documentChanges), and in other.fk beside the
#                   document when lev does not have it open (version null)
#   codeAction      "Replace bad with good" (an edit of the lines' "bad"s),
#                   "Insert header" (the command fake.cmd: the server asks
#                   lev to apply an edit, "header\n" at the top), "Lazy"
#                   (codeAction/resolve gives its edit: "lazy " at the top)
#   formatting      the spaces at the lines' ends taken away
#   inlayHint       ": int" after X of each "let X"
#   semanticTokens  each "fn" a keyword, each number a number
#   documentSymbol  each "def NAME" (a function); workspace/symbol those of
#                   every document with the query in their names (the
#                   query logged: "query QUERY")
#   didSave         the document's text written to its path with .srv added

import stdlib.sl
import str.sl
import strbuf.sl
import json.sl
import fs.sl
import process.sl
import quot.sl
import ../../libs/lsp.sl

#opt [*, name | name_len] -> [*, addr, len | found]
# The argument after --NAME (found 0 without one; for a flag, "").
word opt
    with na nn in
        argc upto
            with i in
                i @ arg na @ nn @ streq if
                    i @ 1 + argc < if i @ 1 + arg else "" end 1 ret
                end
            end
        end
        0 0 0
    end
end

#log [*, addr | len] -> [*]
# A line on --log's file.
word log
    with a n in
        "--log" opt not if 2drop ret end
        with pa pn in
            a @ n @ "\n" str_cat
            with la ln in pa @ pn @ la @ ln @ file_append drop la @ ln @ str_free end
        end
    end
end

#log-ver [*, method, method_len | params] -> [*]
# The method and the document's version, logged.
word log-ver
    with a n p in
        64 strbuf_new a @ n @ strbuf_append
        p @ "textDocument" json_get "version" json_get
        dup if json_int swap " v" strbuf_append swap strbuf_append_int else drop end
        strbuf_detach 2dup log str_free
    end
end

#word-byte? [* | byte] -> [* | flag]
word word-byte? dup is_alnum? swap 95 == or end

#doc-of [* | params] -> [*, addr, len | ok]
# The text of the document the params name.
word doc-of lsp_param_uri lsp_doc end

#at-offset [* | params] -> [*, text, text_len | offset]
# The document's text and the byte offset of the params' position.
word at-offset
    dup doc-of drop
    with p a n in
        a @ n @ a @ n @ p @ lsp_param_pos lsp_offset
    end
end

#word-at [*, text, text_len | offset] -> [*, start | end]
# The word around the offset (start = end: none).
word word-at
    with a n o in
        o @ o @
        with s e in
            while s @ 0 > if a @ s @ 1 - + c@ word-byte? else 0 end do s s @ 1 - ! end
            while e @ n @ < if a @ e @ + c@ word-byte? else 0 end do e e @ 1 + ! end
            s @ e @
        end
    end
end

#range-of [*, text, text_len, start | end] -> [* | node]
# The LSP range of the bytes.
word range-of
    with a n s e in
        a @ n @ s @ lsp_position a @ n @ e @ lsp_position lsp_range
    end
end

#whole? [*, text, text_len, at | len] -> [* | flag]
# Whether the bytes are a whole word (no word byte just before or after).
word whole?
    with a n at k in
        at @ 0 > if a @ at @ 1 - + c@ word-byte? if 0 ret end end
        at @ k @ + n @ < if a @ at @ k @ + + c@ word-byte? if 0 ret end end
        1
    end
end

#each-word [*, acc, text, text_len, word, word_len | q] -> [* | acc]
# q [*, acc | at] -> [* | acc] at each whole occurrence of the word.
word each-word
    with a n wa wn q in
        wn @ 0 == if ret end
        0
        with pos in
            begin
                a @ n @ wa @ wn @ pos @ index_of_from
                dup 0 < if drop ret end
                dup pos swap 1 + !
                a @ n @ 2 pick wn @ whole? if q @ qcall else drop end
            again
        end
    end
end

#diags [*, uri, uri_len, text | text_len] -> [*]
# textDocument/publishDiagnostics: "bad" an error, "meh" a warning.
word diags
    with ua un a n in
        json_new_array
        a @ n @ "bad" q( a n | with arr at in arr @ json_new_object "range" a @ n @ at @ dup 3 + range-of json_set "severity" 1 json_new_int json_set "message" "bad word" json_new_str json_set "source" "fake" json_new_str json_set json_push end ) each-word
        a @ n @ "meh" q( a n | with arr at in arr @ json_new_object "range" a @ n @ at @ dup 3 + range-of json_set "severity" 2 json_new_int json_set "message" "meh word" json_new_str json_set json_push end ) each-word
        with arr in
            "textDocument/publishDiagnostics"
            json_new_object "uri" ua @ un @ json_new_str json_set "diagnostics" arr @ json_set
            lsp_notify
        end
    end
end

#did [*, method, method_len | params] -> [*]
# didOpen, didChange: logged, the diagnostics sent.
word did
    with a n p in
        a @ n @ p @ log-ver
        p @ lsp_param_uri
        with ua un in
            ua @ un @ lsp_doc if ua @ un @ 2swap diags else 2drop end
        end
    end
end

word did-open "didOpen" rot did end
word did-change "didChange" rot did end

#did-save [* | params] -> [*]
# Logged, the text written beside the file (.srv).
word did-save
    "didSave" over log-ver
    lsp_param_uri
    with ua un in
        ua @ un @ lsp_doc if
            ua @ un @ lsp_uri_to_path ".srv" str_cat 2swap file_write drop
        else 2drop end
    end
end

word did-close drop "didClose" log end

#initialized [* | params] -> [*]
# Logged; with FAKE_DIE, the server ends the first time.
word initialized
    drop "initialized" log
    "--die" opt not if 2drop ret end
    with pa pn in
        pa @ pn @ exists? if ret end
        pa @ pn @ "" file_write drop
        "died" log
        3 exit
    end
end

#hover [* | params] -> [* | result]
word hover
    "hover" log
    at-offset
    with a n o in
        a @ n @ o @ word-at
        with s e in
            a @ s @ + e @ s @ - "crash" streq if "crashed" log 3 exit end
            json_new_object "contents" json_new_object "kind" "markdown" json_new_str json_set
            "value" "```fake\nhover " a @ s @ + e @ s @ - str_cat "\n```" str_cat json_new_str json_set json_set
            "range" a @ n @ s @ e @ range-of json_set
        end
    end
end

#find-line [*, text, text_len, prefix, prefix_len, word | word_len] -> [* | at]
# Where WORD is on the line "PREFIX WORD", -1 for none.
word find-line
    with a n pa pn wa wn in
        pa @ pn @ " " str_cat wa @ wn @ str_cat
        with la ln in
            a @ n @ la @ ln @ index_of
            la @ ln @ str_free
            dup 0 >= if pn @ + 1 + end
        end
    end
end

#goto [*, params, prefix | prefix_len] -> [* | result]
# The Location of the word at the position on the line "PREFIX WORD".
word goto
    with p pa pn in
        p @ at-offset
        with a n o in
            a @ n @ o @ word-at
            with s e in
                a @ n @ pa @ pn @ a @ s @ + e @ s @ - find-line
                dup 0 < if drop 0 ret end
                with at in
                    p @ lsp_param_uri a @ n @ at @ dup e @ s @ - + range-of lsp_location
                end
            end
        end
    end
end

word definition "definition" log "def" goto end
word declaration "declaration" log "decl" goto end

#references [* | params] -> [* | result]
word references
    "references" log
    with p in
        p @ at-offset
        with a n o in
            a @ n @ o @ word-at
            with s e in
                json_new_array
                a @ n @ a @ s @ + e @ s @ -
                p @ lsp_param_uri e @ s @ -
                with ua un k in
                    q( ua un a n k | with arr at in arr @ ua @ un @ a @ n @ at @ dup k @ + range-of lsp_location json_push end ) each-word
                end
            end
        end
    end
end

#item [*, label, label_len, kind | detail, detail_len] -> [* | node]
word item
    with la ln k da dn in
        json_new_object "label" la @ ln @ json_new_str json_set "kind" k @ json_new_int json_set
        "detail" da @ dn @ json_new_str json_set
    end
end

#completion [* | params] -> [* | result]
word completion
    "completion" log
    with p in
        p @ at-offset
        with a n o in
            a @ n @ o @ word-at drop
            with s in
                json_new_array
                "alpha" 3 "fn alpha" item "insertTextFormat" 2 json_new_int json_set
                "insertText" "alpha(${1:x}, ${2:y})$0" json_new_str json_set json_push
                "alps" 6 "var" item json_push
                "beta" 3 "fn beta" item
                "textEdit" json_new_object "range" a @ n @ s @ o @ range-of json_set
                "newText" "beta_edit" json_new_str json_set json_set json_push
            end
        end
    end
end

#signature-help [* | params] -> [* | result]
word signature-help
    "signatureHelp" log
    at-offset
    with a n o in
        o @ 0
        with i commas in
            while i @ 0 > if a @ i @ 1 - + c@ 40 != else 0 end do
                a @ i @ 1 - + c@ 44 == if commas commas @ 1 + ! end
                i i @ 1 - !
            end
            json_new_object
            "signatures" json_new_array
                json_new_object "label" "f(a, b)" json_new_str json_set
                "parameters" json_new_array json_new_object "label" "a" json_new_str json_set json_push
                json_new_object "label" "b" json_new_str json_set json_push json_set
            json_push json_set
            "activeSignature" 0 json_new_int json_set
            "activeParameter" commas @ json_new_int json_set
        end
    end
end

#edits-of [*, text, text_len, word, word_len, new | new_len] -> [* | node]
# A TextEdit for each whole WORD of the text.
word edits-of
    with a n wa wn ra rn in
        json_new_array
        a @ n @ wa @ wn @
        q( a n wn ra rn | with arr at in arr @ json_new_object "range" a @ n @ at @ dup wn @ + range-of json_set "newText" ra @ rn @ json_new_str json_set json_push end ) each-word
    end
end

#do-rename [* | params] -> [* | result]
word do-rename
    "rename" log
    with p in
        p @ at-offset
        with a n o in
            a @ n @ o @ word-at
            with s e in
                a @ s @ + e @ s @ - str_copy p @ "newName" json_get json_str
                with wa wn ra rn in
                    json_new_array
                        json_new_object "textDocument" json_new_object "uri" p @ lsp_param_uri json_new_str json_set
                        "version" p @ lsp_param_uri lsp_doc_version json_new_int json_set json_set
                        "edits" a @ n @ wa @ wn @ ra @ rn @ edits-of json_set
                    json_push
                    # (other.fk beside it, on disk, when lev does not have it open)
                    p @ lsp_param_uri lsp_uri_to_path
                    with da dn in
                        da @ dn @ path_dir "other.fk" path_join
                        with oa on in
                            oa @ on @ lsp_path_to_uri
                            with ua un in
                                ua @ un @ lsp_doc nip nip not oa @ on @ is_file? and if
                                    oa @ on @ file_read drop
                                    with ta tn in
                                        json_new_object "textDocument" json_new_object "uri" ua @ un @ json_new_str json_set
                                        "version" json_new_null json_set json_set
                                        "edits" ta @ tn @ wa @ wn @ ra @ rn @ edits-of json_set json_push
                                        ta @ tn @ str_free
                                    end
                                end
                                ua @ un @ str_free
                            end
                            oa @ on @ str_free
                        end
                        da @ dn @ str_free
                    end
                    wa @ wn @ str_free
                    with dc in json_new_object "documentChanges" dc @ json_set end
                end
            end
        end
    end
end

#code-action [* | params] -> [* | result]
word code-action
    "codeAction" log
    with p in
        p @ doc-of drop
        with a n in
            p @ "range" json_get "start" json_get "line" json_get json_int
            p @ "range" json_get "end" json_get "line" json_get json_int
            with l1 l2 in
                a @ n @ l1 @ 0 lsp_offset a @ n @ l2 @ 1 + 0 lsp_offset
                with s e in
                    json_new_array
                    json_new_object "title" "Replace bad with good" json_new_str json_set "kind" "quickfix" json_new_str json_set
                    "edit" json_new_object "changes" json_new_object p @ lsp_param_uri
                    json_new_array a @ n @ "bad" q( a n s e | with arr at in at @ s @ >= at @ e @ < and if arr @ json_new_object "range" a @ n @ at @ dup 3 + range-of json_set "newText" "good" json_new_str json_set json_push else arr @ end end ) each-word
                    json_set json_set json_set json_push
                    json_new_object "title" "Insert header" json_new_str json_set
                    "command" json_new_object "title" "Insert header" json_new_str json_set
                    "command" "fake.cmd" json_new_str json_set
                    "arguments" json_new_array p @ lsp_param_uri json_new_str json_push json_set json_set json_push
                    json_new_object "title" "Lazy" json_new_str json_set "data" p @ lsp_param_uri json_new_str json_set json_push
                end
            end
        end
    end
end

#resolve-action [* | params] -> [* | result]
# Lazy resolved: "lazy " put at the top of the document its data names.
word resolve-action
    "resolve" log
    "data" json_get json_str
    with ua un in
        json_new_object "title" "Lazy" json_new_str json_set
        "edit" json_new_object "changes" json_new_object ua @ un @
        json_new_array json_new_object "range" 0 0 0 0 lsp_range json_set "newText" "lazy " json_new_str json_set json_push
        json_set json_set json_set
    end
end

#execute-command [* | params] -> [* | result]
# fake.cmd: lev asked to put "header\n" at the top of the document named.
word execute-command
    "executeCommand" log
    "arguments" json_get 0 json_at json_str
    with ua un in
        "workspace/applyEdit"
        json_new_object "edit" json_new_object "changes" json_new_object ua @ un @
        json_new_array json_new_object "range" 0 0 0 0 lsp_range json_set "newText" "header\n" json_new_str json_set json_push
        json_set json_set json_set
        lsp_request drop
    end
    0
end

#formatting [* | params] -> [* | result]
word formatting
    "formatting" log
    doc-of drop
    with a n in
        json_new_array
        0
        with i in
            while i @ n @ < do
                a @ i @ + n @ i @ - 10 index_of_byte dup 0 < if drop n @ i @ - end i @ +
                with le in
                    le @
                    while dup i @ > if a @ over 1 - + c@ 32 == else 0 end do 1 - end
                    with ts in
                        ts @ le @ < if json_new_object "range" a @ n @ ts @ le @ range-of json_set "newText" "" json_new_str json_set json_push end
                    end
                    i le @ 1 + !
                end
            end
        end
    end
end

#inlay-hint [* | params] -> [* | result]
word inlay-hint
    "inlayHint" log
    doc-of drop
    with a n in
        json_new_array
        a @ n @ "let" q( a n | with arr at in a @ n @ at @ 4 + word-at nip
            with e in arr @ json_new_object "position" a @ n @ e @ lsp_position lsp_pos json_set "label" ": int" json_new_str json_set "paddingLeft" 0 json_new_bool json_set json_push end end ) each-word
    end
end

#sem-push [*, arr, line, ch, pline, pch, len | type] -> [*, arr, line | ch]
# A token's five numbers, relative to the one before.
word sem-push
    with arr l c pl pc k t in
        arr @ l @ pl @ - json_new_int json_push
        l @ pl @ == if c @ pc @ - else c @ end json_new_int json_push
        k @ json_new_int json_push t @ json_new_int json_push 0 json_new_int json_push
        l @ c @
    end
end

#semantic-tokens [* | params] -> [* | result]
word semantic-tokens
    "semanticTokens" log
    doc-of drop
    with a n in
        json_new_array 0 0 0
        with arr pl pc i in
            while i @ n @ < do
                a @ i @ + c@
                with b in
                    i @ 0 > if a @ i @ 1 - + c@ word-byte? else 0 end
                    if
                        i i @ 1 + !
                    elif b @ is_digit? if
                        i @
                        while i @ n @ < if a @ i @ + c@ is_digit? else 0 end do i i @ 1 + ! end
                        with st in
                            a @ n @ st @ lsp_position
                            with l c in arr @ l @ c @ pl @ pc @ i @ st @ - 1 sem-push pc swap ! pl swap ! drop end
                        end
                    elif a @ i @ + n @ i @ - "fn" starts_with? a @ n @ i @ 2 whole? and if
                        a @ n @ i @ lsp_position
                        with l c in arr @ l @ c @ pl @ pc @ 2 0 sem-push pc swap ! pl swap ! drop end
                        i i @ 2 + !
                    else
                        i i @ 1 + !
                    end
                end
            end
            json_new_object "data" arr @ json_set
        end
    end
end

#symbols-of [*, arr, uri, uri_len, text, text_len, query, query_len | flat] -> [* | arr]
# The "def NAME" of the text with the query in NAME: DocumentSymbols
# (flat 0) or SymbolInformations (flat 1).
word symbols-of
    with arr ua un a n qa qn flat in
        0
        begin
            a @ n @ "def " 4 pick index_of_from
            dup 0 < if 2drop arr @ ret end
            nip
            dup 0 > if a @ over 1 - + c@ 10 == else 1 end if
                dup 4 + a @ n @ rot word-at
                with s e in
                    a @ s @ + e @ s @ - qa @ qn @ contains? e @ s @ > and if
                        a @ n @ s @ e @ range-of
                        with r in
                            json_new_object "name" a @ s @ + e @ s @ - json_new_str json_set "kind" 12 json_new_int json_set
                            flat @ if
                                "location" ua @ un @ r @ lsp_location json_set
                            else
                                "range" r @ json_set "selectionRange" a @ n @ s @ e @ range-of json_set
                            end
                            arr @ swap json_push drop
                        end
                    end
                end
            end
            1 +
        again
    end
end

#document-symbol [* | params] -> [* | result]
word document-symbol
    "documentSymbol" log
    with p in
        p @ doc-of drop
        with a n in json_new_array p @ lsp_param_uri a @ n @ "" 0 symbols-of end
    end
end

#workspace-symbol [* | params] -> [* | result]
word workspace-symbol
    "workspaceSymbol" log
    "query" json_get json_str
    with qa qn in
        "query " qa @ qn @ str_cat 2dup log str_free
        json_new_array
        lsp_docs
        with sl in
            sl @ strlist_len upto
                sl @ swap strlist_get
                with ua un in ua @ un @ ua @ un @ lsp_doc drop qa @ qn @ 1 symbols-of end
            end
            sl @ strlist_free
        end
    end
end

#caps [*] -> [* | node]
word caps
    json_new_object
    "textDocumentSync" json_new_object "openClose" 1 json_new_bool json_set
        "change" "--full" opt if 2drop 1 else 2drop 2 end json_new_int json_set
        "save" json_new_object json_set json_set
    "hoverProvider" 1 json_new_bool json_set
    "definitionProvider" 1 json_new_bool json_set
    "declarationProvider" 1 json_new_bool json_set
    "referencesProvider" 1 json_new_bool json_set
    "completionProvider" json_new_object "triggerCharacters" json_new_array "." json_new_str json_push json_set json_set
    "signatureHelpProvider" json_new_object "triggerCharacters" json_new_array "(" json_new_str json_push "," json_new_str json_push json_set json_set
    "renameProvider" 1 json_new_bool json_set
    "codeActionProvider" json_new_object "resolveProvider" 1 json_new_bool json_set json_set
    "executeCommandProvider" json_new_object "commands" json_new_array "fake.cmd" json_new_str json_push json_set json_set
    "documentFormattingProvider" 1 json_new_bool json_set
    "inlayHintProvider" 1 json_new_bool json_set
    "semanticTokensProvider" json_new_object
        "legend" json_new_object "tokenTypes" json_new_array "keyword" json_new_str json_push "number" json_new_str json_push json_set
        "tokenModifiers" json_new_array json_set json_set
        "full" 1 json_new_bool json_set json_set
    "documentSymbolProvider" 1 json_new_bool json_set
    "workspaceSymbolProvider" 1 json_new_bool json_set
end

#initialize [* | params] -> [* | result]
word initialize drop "initialize" log 0 end

word main
    caps lsp_capabilities
    "fake" "1" lsp_server_info
    "initialize" &initialize lsp_on_request
    "textDocument/hover" &hover lsp_on_request
    "textDocument/definition" &definition lsp_on_request
    "textDocument/declaration" &declaration lsp_on_request
    "textDocument/references" &references lsp_on_request
    "textDocument/completion" &completion lsp_on_request
    "textDocument/signatureHelp" &signature-help lsp_on_request
    "textDocument/rename" &do-rename lsp_on_request
    "textDocument/codeAction" &code-action lsp_on_request
    "workspace/executeCommand" &execute-command lsp_on_request
    "codeAction/resolve" &resolve-action lsp_on_request
    "textDocument/formatting" &formatting lsp_on_request
    "textDocument/inlayHint" &inlay-hint lsp_on_request
    "textDocument/semanticTokens/full" &semantic-tokens lsp_on_request
    "textDocument/documentSymbol" &document-symbol lsp_on_request
    "workspace/symbol" &workspace-symbol lsp_on_request
    "initialized" &initialized lsp_on_notify
    "textDocument/didOpen" &did-open lsp_on_notify
    "textDocument/didChange" &did-change lsp_on_notify
    "textDocument/didSave" &did-save lsp_on_notify
    "textDocument/didClose" &did-close lsp_on_notify
    lsp_run
    dup int>str "end " 2swap str_cat log
end
