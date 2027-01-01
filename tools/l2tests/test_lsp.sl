# The language server (tools/lsp/main.sl over tools/lsp/analysis.sl and stdlib/lsp.sl,
# `l2 lsp`; built by the compiler under test, its diagnostics the compiler
# under test's): scripted sessions over a small workspace (hover,
# definition, references, rename, symbols, formatting, completion,
# signature help, folding, semantic tokens, inlay hints, diagnostics and
# their quick fixes, ranged changes in UTF-16 positions), the protocol's
# errors and exit status, and `l2 stack` (--stack).
#
#   selfhost/l2s tools/l2tests/test_lsp.sl -o build/l2tests/test_lsp
#   build/l2tests/test_lsp

import ./support.sl
import poll.sl

global __lt_in          # the session's messages (a strbuf)
global __lt_msgs        # the server's messages (a JSON array)

[*] -> [*, addr:ptr | len:int]
word lib-text
    "import stdlib.sl

# The square of n.
[* | n:int] -> [* | n2:any]
word sq dup * end
"
end

[*] -> [*, addr:ptr | len:int]
word main-text
    "import lib.sl

[* | n:int] -> [* | n2:any]
word twice
    2 *
end

word main
    3 sq twice puti cr
    0
end
"
end

# The workspace (lib.sl and main.sl) in the scratch directory: its path.
[*] -> [*, addr:ptr | len:int]
word workspace
    "ws" scratch-path 2dup mkdir_p ignore
    "ws/lib.sl" lib-text write-scratch 2drop
    "ws/main.sl" main-text write-scratch 2drop
end

# The URI of a file of the workspace.
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word uri-of "ws/" 2swap str_cat scratch-path "file://" 2swap str_cat end

# The text as a JSON string.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word quoted json_new_str dup json_to_str rot json_free end

# A new session: initialize, the workspace its root.
[*] -> [*]
word begin-session
    1024 strbuf_new __lt_in!
    1 "initialize" "{\"rootUri\":" workspace "file://" 2swap str_cat quoted str_cat "}" str_cat request
end

# A message, framed.
[*, addr:ptr | len:int] -> [*]
word __lt_frame
    let a n in
        __lt_in @ "Content-Length: " strbuf_append n strbuf_append_int "\r\n\r\n" strbuf_append
        a n strbuf_append drop
    end
end

[*, id:int, method:ptr, method_len:int, params:ptr | params_len:int] -> [*]
word request
    let id ma mn pa pn in
        "{\"jsonrpc\":\"2.0\",\"id\":" id int>s str_cat ",\"method\":" str_cat ma mn quoted str_cat
        ",\"params\":" str_cat pa pn str_cat "}" str_cat __lt_frame
    end
end

[*, method:ptr, method_len:int, params:ptr | params_len:int] -> [*]
word notify
    let ma mn pa pn in
        "{\"jsonrpc\":\"2.0\",\"method\":" ma mn quoted str_cat
        ",\"params\":" str_cat pa pn str_cat "}" str_cat __lt_frame
    end
end

# didOpen of the workspace's file (its text as on disk).
[*, name:ptr | name_len:int] -> [*]
word open-doc
    let na nn in
        "ws/" na nn str_cat read-scratch
        let ta tn in
            "textDocument/didOpen"
            "{\"textDocument\":{\"uri\":" na nn uri-of quoted str_cat
            ",\"languageId\":\"l2\",\"version\":1,\"text\":" str_cat ta tn quoted str_cat "}}" str_cat
            notify
        end
    end
end

# {"uri": ...} of the workspace's file.
[*, name:ptr | name_len:int] -> [*, addr:ptr | len:int]
word doc "{\"uri\":" 2swap uri-of quoted str_cat "}" str_cat end

# Text-document-position params.
[*, name:ptr, name_len:int, line:int | character:int] -> [*, addr:ptr | len:int]
word at
    let na nn l c in
        "{\"textDocument\":" na nn doc str_cat ",\"position\":{\"line\":" str_cat l int>s str_cat
        ",\"character\":" str_cat c int>s str_cat "}}" str_cat
    end
end

# shutdown and exit, the server run on the session; its messages kept.
[*] -> [*]
word end-session l2lsp-cmd ended-by end

# end-session with the server asked for the lint `repeated`.
[*] -> [*]
word end-session-repeated l2lsp-cmd "-W" cmd_arg "repeated" cmd_arg ended-by end

[* | cmd:ptr] -> [*]
word ended-by
    999 "shutdown" "null" request
    "exit" "null" notify
    __lt_in @ strbuf_data __lt_in @ strbuf_len cmd_stdin 120000 cmd_timeout run
    code 0 assert=
    code 0 != if err fail-test end
    out messages __lt_msgs!
end

# The framed messages of the output, parsed.
[*, addr:ptr | len:int] -> [* | array:ptr]
word messages
    json_new_array 0
    let a n arr at in
        while at n < do
            a at + n at - "\r\n\r\n" index_of
            let h in
                h 0 < if "a message without its header" fail-test end
                a at + 16 + h 16 - parse_int drop
                let len in
                    at h + 4 +
                    let body in
                        arr a body + len json_parse json_push arr!
                        body len + at!
                    end
                end
            end
        end
        arr
    end
end

# The server's answer to the request.
[* | id:int] -> [* | message:ptr]
word reply
    let id in
        0
        while dup __lt_msgs @ json_len < do
            __lt_msgs @ over json_at
            let m in
                m "id" json_get json_int id == m "id" json_get 0 != and if drop m ret end
            end
            1 +
        end
        drop
        "no answer to request " id int>s str_cat fail-test 0
    end
end

# The answer's result as compact JSON.
[* | id:int] -> [*, addr:ptr | len:int]
word result reply "result" json_get json_to_str end

# The last diagnostics published for the URI, as compact JSON.
[*, uri:ptr | uri_len:int] -> [*, addr:ptr | len:int]
word published
    0
    let ua un last_ in
        0
        while dup __lt_msgs @ json_len < do
            __lt_msgs @ over json_at
            let m in
                m "method" json_get json_str "textDocument/publishDiagnostics" streq if
                    m "params" json_get "uri" json_get json_str ua un streq if m last_! end
                end
            end
            1 +
        end
        drop
        last_ 0 == if "null" ret end
        last_ "params" json_get "diagnostics" json_get json_to_str
    end
end

test "hover, definition, references and rename"
    begin-session
    "main.sl" open-doc
    2 "textDocument/hover" "main.sl" 8 7 at request
    3 "textDocument/definition" "main.sl" 8 7 at request
    4 "textDocument/references" "main.sl" 8 11 at request
    5 "textDocument/rename" "main.sl" 8 11 at 1 - ",\"newName\":\"double\"}" str_cat request
    6 "textDocument/rename" "main.sl" 8 16 at 1 - ",\"newName\":\"x\"}" str_cat request
    7 "textDocument/hover" "main.sl" 4 4 at request
    end-session
    2 result
    2dup "sq [* | n:int] -> [* | n2:any]" assert-contains
    2dup "The square of n." assert-contains
    2dup "lib.sl:5" assert-contains
    2dup "stack after `sq`: `[n2:any]`" assert-contains
    "{\"start\":{\"line\":8,\"character\":6},\"end\":{\"line\":8,\"character\":8}}" assert-contains
    3 result "{\"uri\":" "lib.sl" uri-of quoted str_cat
    ",\"range\":{\"start\":{\"line\":4,\"character\":5},\"end\":{\"line\":4,\"character\":7}}}" str_cat assert-str=
    "main.sl" uri-of quoted
    let u un in
        4 result
        "[{\"uri\":" u un str_cat ",\"range\":{\"start\":{\"line\":3,\"character\":5},\"end\":{\"line\":3,\"character\":10}}},"
        str_cat "{\"uri\":" str_cat u un str_cat
        ",\"range\":{\"start\":{\"line\":8,\"character\":9},\"end\":{\"line\":8,\"character\":14}}}]" str_cat assert-str=
        5 result
        2dup "{\"changes\":{" u un str_cat ":[" str_cat assert-starts-with
        "\"newText\":\"double\"" assert-contains
    end
    # puti is the stdlib's: not renamed
    6 reply "error" json_get
    dup "code" json_get json_int -32602 assert=
    "message" json_get json_str "'puti' is defined outside the workspace" assert-contains
    7 result "stack after `2`: `[n:int 2:int]`" assert-contains
end

test "a global's NAME@, NAME!, NAME+! and NAME-!: hover, definition, references, rename, completion"
    begin-session
    "ws/glob.sl" "import stdlib.sl
import lang/gvars.sl
# How many.
global total
global theirs
word theirs@ 5 end
word main 1 total! 2 total-! total@ total @ + puti &total@ drop theirs@ 1 theirs! puti 0 end
" write-scratch 2drop
    "glob.sl" open-doc
    2 "textDocument/hover" "glob.sl" 6 32 at request
    3 "textDocument/definition" "glob.sl" 6 14 at request
    4 "textDocument/references" "glob.sl" 6 32 at request
    5 "textDocument/rename" "glob.sl" 6 32 at 1 - ",\"newName\":\"sum\"}" str_cat request
    6 "textDocument/rename" "glob.sl" 6 32 at 1 - ",\"newName\":\"sum@\"}" str_cat request
    7 "textDocument/rename" "glob.sl" 4 8 at 1 - ",\"newName\":\"ours\"}" str_cat request
    8 "textDocument/completion" "glob.sl" 6 32 at request
    end-session
    2 result
    2dup "How many." assert-contains
    "stack after `total@`: `[total@]`" assert-contains
    3 result "\"start\":{\"line\":3,\"character\":7}" assert-contains
    4 result "{\"uri\":" count_of 6 assert=
    5 result
    let a n in
        a n "\"newText\":\"sum\"" count_of 6 assert=
        # (total! and &total@: the name alone)
        a n "{\"start\":{\"line\":6,\"character\":12},\"end\":{\"line\":6,\"character\":17}}" assert-contains
        a n "{\"start\":{\"line\":6,\"character\":52},\"end\":{\"line\":6,\"character\":57}}" assert-contains
        6 result a n assert-str=
    end
    # (a word of its own named NAME@ is another word)
    7 result "newText" count_of 2 assert=
    8 result
    2dup "\"label\":\"total@\"" assert-contains
    2dup "\"label\":\"total+!\"" assert-contains
    2dup "\"label\":\"total-!\"" assert-contains
    "\"label\":\"theirs@\"" count_of 1 assert=
end

test "a global with a type: its name ends at the colon"
    begin-session
    "ws/typed.sl" "import stdlib.sl
import lang/gvars.sl
struct P field x int end
# Where.
global here:P
word main P.size alloc here! here@ P.x@ puti 0 end
" write-scratch 2drop
    "typed.sl" open-doc
    2 "textDocument/hover" "typed.sl" 5 30 at request
    3 "textDocument/rename" "typed.sl" 5 30 at 1 - ",\"newName\":\"there\"}" str_cat request
    4 "textDocument/rename" "typed.sl" 4 8 at 1 - ",\"newName\":\"there\"}" str_cat request
    end-session
    2 result "Where." assert-contains
    3 result let a n in
        a n "newText" count_of 3 assert=
        a n "{\"start\":{\"line\":4,\"character\":7},\"end\":{\"line\":4,\"character\":11}}" assert-contains
        4 result a n assert-str=
    end
end

test "a local made of a struct's field keeps the field's name when it is renamed"
    begin-session
    "ws/take.sl" "import stdlib.sl
import lang/fill.sl
struct P field x int field y int end
[* | p:P] -> [*]
word f let { x y: h }:P in x h + puti end end
word main 0 end
" write-scratch 2drop
    "take.sl" open-doc
    2 "textDocument/rename" "take.sl" 4 27 at 1 - ",\"newName\":\"w\"}" str_cat request
    3 "textDocument/rename" "take.sl" 4 29 at 1 - ",\"newName\":\"w\"}" str_cat request
    4 "textDocument/hover" "take.sl" 4 29 at request
    end-session
    4 result "`h`: let local (its value), kind int" assert-contains
    2 result let a n in
        a n "\"newText\":\"x: w\"" count_of 1 assert=
        a n "\"newText\":\"w\"" count_of 1 assert=
    end
    3 result "\"newText\":\"w\"" count_of 2 assert=
end

test "a local's NAME, NAME! and NAME+!: hover, references and rename in its block alone"
    begin-session
    "ws/loc.sl" "import stdlib.sl
struct P field x int end
word f 1 let n in 2 n+! n puti 3 n! &n drop q( n | n puti ) drop
    4 let n in n puti end 5 for n in n puti end n puti end end
word n 7 end
word g 0 let p:P n in 1 p.x+! p.x@ n+! p drop n end n drop end
word main f 0 end
" write-scratch 2drop
    "loc.sl" open-doc
    2 "textDocument/references" "loc.sl" 2 21 at request
    3 "textDocument/rename" "loc.sl" 2 21 at 1 - ",\"newName\":\"count\"}" str_cat request
    4 "textDocument/references" "loc.sl" 3 10 at request
    5 "textDocument/rename" "loc.sl" 5 24 at 1 - ",\"newName\":\"q\"}" str_cat request
    6 "textDocument/references" "loc.sl" 4 5 at request
    7 "textDocument/hover" "loc.sl" 2 21 at request
    8 "textDocument/hover" "loc.sl" 5 25 at request
    end-session
    # (let n, n+!, n, n!, &n, the copy's name and its n, and the last)
    2 result "{\"uri\":" count_of 8 assert=
    3 result
    let a n in
        a n "\"newText\":\"count\"" count_of 8 assert=
        a n "{\"start\":{\"line\":2,\"character\":20},\"end\":{\"line\":2,\"character\":21}}" assert-contains
        a n "{\"start\":{\"line\":2,\"character\":37},\"end\":{\"line\":2,\"character\":38}}" assert-contains
    end
    4 result "{\"uri\":" count_of 2 assert=
    5 result "\"newText\":\"q\"" count_of 4 assert=
    6 result "{\"uri\":" count_of 0 > 1 assert=
    7 result "adds to" assert-contains
    8 result "P.x!" assert-contains
end

test "externs: a function's, a function pointer's word, their stack"
    begin-session
    "ws/ext.sl" "import stdlib.sl

# Calls the visitor.
extern int (*visit)(const char *name, void *user)
extern long labs(long x)
extern void (*bare)(void)
[*, user:any | p:any] -> [*, r:any | n:int]
word go let user p in \"ab\" drop user p visit 1 labs p bare end end
word main 0 end
" write-scratch 2drop
    "ext.sl" open-doc
    2 "textDocument/hover" "ext.sl" 7 41 at request
    3 "textDocument/hover" "ext.sl" 7 49 at request
    4 "textDocument/hover" "ext.sl" 7 56 at request
    5 "textDocument/definition" "ext.sl" 7 41 at request
    6 "textDocument/rename" "ext.sl" 7 41 at 1 - ",\"newName\":\"seen\"}" str_cat request
    end-session
    2 result
    2dup "visit [const char *name, void *user, ptr visit] -> [int]  (C function pointer)" assert-contains
    2dup "Calls the visitor." assert-contains
    "stack after `visit`: `[int]`" assert-contains
    3 result
    2dup "labs [long x] -> [long]  (C function)" assert-contains
    "stack after `labs`: `[int long]`" assert-contains
    4 result
    2dup "bare [ptr bare] -> []  (C function pointer)" assert-contains
    "stack after `bare`: `[int long]`" assert-contains
    5 result "{\"start\":{\"line\":3,\"character\":13}" assert-contains
    # (the * stays)
    6 result
    2dup "{\"start\":{\"line\":3,\"character\":13},\"end\":{\"line\":3,\"character\":18}}" assert-contains
    "{\"start\":{\"line\":7,\"character\":39},\"end\":{\"line\":7,\"character\":44}}" assert-contains
end

test "an :asm word's declared operands: their registers in hover, tokens and the stack"
    begin-session
    "ws/ops.sl" "import stdlib.sl\n\n# x less y.\n[*, a:any:rax\n | b:any:rbx] -> [* | dif:any:rax]\n:asm wsub {\n    sub rax, rbx\n} ;\nword main\n    5 3 wsub puti 0\nend\n" write-scratch 2drop
    "ops.sl" open-doc
    2 "textDocument/hover" "ops.sl" 9 10 at request
    3 "textDocument/semanticTokens/full" "{\"textDocument\":" "ops.sl" doc str_cat "}" str_cat request
    end-session
    2 result
    2dup "wsub [*, a:any:rax | b:any:rbx] -> [* | dif:any:rax]" assert-contains
    2dup "x less y." assert-contains
    "stack after `wsub`: `[dif:any]`" assert-contains
    # (the effect's items are types)
    3 result "11,7,0,1,0,4,0,0,0,5,4,10,0,3,0,4,0,0,0,5,4,1,0,1," assert-contains
end

test "pages and routes: their text is no code, the words in them are found"
    begin-session
    "ws/site.sl" "import web/html.sl\nimport stdlib/web/routes.sl\n\n# A greeting.\npage hello(n:int)\n    <b title=\"it's\">{n}</b> <!-- word x end -->\nend\n\n# Greets.\n[*, x:HttpExchange | n:int] -> [*]\nword greet let x:HttpExchange n in n x resp_html hello end end\n\n# The site.\nroutes site\n    GET /{n:int}    greet\nend\n" write-scratch 2drop
    "site.sl" open-doc
    2 "textDocument/hover" "site.sl" 10 51 at request
    3 "textDocument/definition" "site.sl" 14 21 at request
    4 "textDocument/documentSymbol" "{\"textDocument\":" "site.sl" doc str_cat "}" str_cat request
    5 "textDocument/definition" "site.sl" 10 51 at request
    end-session
    "site.sl" uri-of published "[]" assert-str=
    2 result 2dup "hello [*, n:int | page:ptr] -> [*]" assert-contains "A greeting." assert-contains
    3 result "\"line\":10" assert-contains
    4 result 2dup "\"hello\"" assert-contains 2dup "\"site\"" assert-contains "\"x\"" assert-not-contains
    5 result "\"line\":4" assert-contains
end

test "a language of highlight.sl: its text is no code"
    begin-session
    "ws/tongue.sl" "import web/highlight.sl\n\nlanguage tongue  # mine\n    keywords word x\n    line comment \"\nend\n\n# Says it.\n[* | n:int] -> [* | n:int]\nword greet end\n\nword main 1 greet end\n" write-scratch 2drop
    "tongue.sl" open-doc
    2 "textDocument/hover" "tongue.sl" 11 14 at request
    3 "textDocument/documentSymbol" "{\"textDocument\":" "tongue.sl" doc str_cat "}" str_cat request
    end-session
    "tongue.sl" uri-of published "[]" assert-str=
    2 result "Says it." assert-contains
    3 result 2dup "\"greet\"" assert-contains "\"x\"" assert-not-contains
end

test "loop names in hover and completion"
    begin-session
    "ws/loops.sl" "import stdlib.sl\nword loops\n    3 for idx in\n        idx puti\n    end\n    2 5 range jj in\n        1 if idx else jj puti end\n    end\n    4 for kk in kk end\nend\n" write-scratch 2drop
    "loops.sl" open-doc
    2 "textDocument/hover" "loops.sl" 3 9 at request
    3 "textDocument/hover" "loops.sl" 2 11 at request
    4 "textDocument/hover" "loops.sl" 6 14 at request
    5 "textDocument/hover" "loops.sl" 6 22 at request
    6 "textDocument/completion" "loops.sl" 3 8 at request
    7 "textDocument/completion" "loops.sl" 6 8 at request
    8 "textDocument/completion" "loops.sl" 9 0 at request
    end-session
    2 result "loop index" assert-contains
    3 result "loop index" assert-contains
    4 result "loop index" assert-not-contains
    5 result "loop index" assert-contains
    6 result
    2dup "{\"label\":\"idx\",\"kind\":6,\"detail\":\"loop index\"}" assert-contains
    2dup "{\"label\":\"jj\",\"kind\":6," assert-not-contains
    "{\"label\":\"kk\",\"kind\":6," assert-not-contains
    7 result
    2dup "{\"label\":\"jj\",\"kind\":6,\"detail\":\"loop index\"}" assert-contains
    "{\"label\":\"idx\",\"kind\":6," assert-not-contains
    8 result
    2dup "{\"label\":\"idx\",\"kind\":6," assert-not-contains
    2dup "{\"label\":\"jj\",\"kind\":6," assert-not-contains
    "{\"label\":\"kk\",\"kind\":6," assert-not-contains
end

test "let names in hover and completion"
    begin-session
    "ws/lets.sl" "import stdlib.sl\nword lets\n    1 2 let a n:int in\n        a n +\n        \"x\" let s:str in s.len n! end &n drop\n        7 let w in w drop end\n    end\nend\n" write-scratch 2drop
    "lets.sl" open-doc
    2 "textDocument/hover" "lets.sl" 3 8 at request
    3 "textDocument/hover" "lets.sl" 3 10 at request
    4 "textDocument/hover" "lets.sl" 4 25 at request
    5 "textDocument/hover" "lets.sl" 4 31 at request
    6 "textDocument/hover" "lets.sl" 5 19 at request
    7 "textDocument/completion" "lets.sl" 4 23 at request
    8 "textDocument/completion" "lets.sl" 7 4 at request
    9 "textDocument/hover" "lets.sl" 4 39 at request
    end-session
    2 result "`a`: let local (its value)" assert-contains
    9 result "`&n`: the address of the cell of let local (its value), kind int" assert-contains
    3 result "`n`: let local (its value), kind int" assert-contains
    4 result "`s.len`: the length of the str local" assert-contains
    5 result "`n!`: sets let local (its value), kind int" assert-contains
    6 result "`w`: let local (its value)" assert-contains
    7 result
    2dup "{\"label\":\"a\",\"kind\":6,\"detail\":\"let local (its value)\"}" assert-contains
    2dup "{\"label\":\"s\",\"kind\":6,\"detail\":\"let local (its value), kind str\"}" assert-contains
    2dup "{\"label\":\"s.ptr\",\"kind\":6," assert-contains
    "{\"label\":\"w\",\"kind\":6," assert-not-contains
    8 result
    "{\"label\":\"a\",\"kind\":6," assert-not-contains
end

test "kinds: hover, definition and the document's symbols"
    begin-session
    "ws/kinds.sl" "import stdlib.sl\ntype Fd int\ntype Span (ptr int)\n[*, fd:Fd | s:Span] -> [*]\nword w drop drop drop end\nword v let kind x in kind x + end 3 as Fd w end\n" write-scratch 2drop
    "kinds.sl" open-doc
    2 "textDocument/definition" "kinds.sl" 5 40 at request
    3 "textDocument/documentSymbol" "{\"textDocument\":" "kinds.sl" doc str_cat "}" str_cat request
    end-session
    2 result "\"line\":1,\"character\":5" assert-contains
    3 result
    2dup "\"name\":\"Fd\"" assert-contains
    2dup "\"name\":\"Span\"" assert-contains
    "\"name\":\"x\"" assert-not-contains
end

# enum.sl's forms: their types and members, a word named as a form is none.
test "enums, bit sets and variants"
    begin-session
    "ws/enums.sl" "import stdlib.sl
import lang/enum.sl

# A colour.
enum Color red green 5 blue end
bits Perm read write 8 exec if end
variant Shape
    case circle r:int
    case rect w:int h:int
    case dot
end
private
    enum Side left right end
end

word area
    match
        [Shape.rect w h] => w h *
        [_] => 0
    end
end

word main
    Color.blue Perm.exec Side.left
    3 let bits in
        bits drop
        bits Color.red end
    end
    area
end
" write-scratch 2drop
    "enums.sl" open-doc
    2 "textDocument/hover" "enums.sl" 23 6 at request
    3 "textDocument/hover" "enums.sl" 23 16 at request
    4 "textDocument/hover" "enums.sl" 17 12 at request
    5 "textDocument/hover" "enums.sl" 4 7 at request
    6 "textDocument/definition" "enums.sl" 23 6 at request
    7 "textDocument/documentSymbol" "{\"textDocument\":" "enums.sl" doc str_cat "}" str_cat request
    8 "textDocument/completion" "enums.sl" 23 4 at request
    9 "textDocument/semanticTokens/full" "{\"textDocument\":" "enums.sl" doc str_cat "}" str_cat request
    10 "workspace/symbol" "{\"query\":\"Shape\"}" request
    end-session
    2 result
    2dup "Color.blue [*] -> [* | Color]" assert-contains
    2dup "= 6" assert-contains
    "A colour." assert-contains
    3 result "= 16" assert-contains
    4 result
    2dup "Shape.rect [*, w:int | h:int] -> [* | Shape]" assert-contains
    "= " assert-not-contains
    5 result "enum Color red green 5 blue end" assert-contains
    6 result "\"start\":{\"line\":4,\"character\":23}" assert-contains
    7 result
    2dup "{\"name\":\"Color\",\"kind\":10," assert-contains
    2dup "{\"name\":\"Color.blue\",\"kind\":22," assert-contains
    2dup "{\"name\":\"Perm.if\",\"kind\":22," assert-contains
    2dup "{\"name\":\"Shape.dot\",\"kind\":22," assert-contains
    2dup "{\"name\":\"Side.left\",\"kind\":22," assert-contains
    2dup "\"name\":\"main\"" assert-contains
    2dup "Shape.rect.w" assert-not-contains
    "\"name\":\"Color.red\",\"kind\":10" assert-not-contains
    8 result
    2dup "{\"label\":\"Color.red\",\"kind\":20,\"detail\":\"[*] -> [* | Color]\"}" assert-contains
    2dup "{\"label\":\"Shape\",\"kind\":13}" assert-contains
    2dup "{\"label\":\"Shape.circle.at\",\"kind\":3,\"detail\":\"[*, r:int | ptr] -> [* | Shape]\"}" assert-contains
    2dup "{\"label\":\"Shape.rect.w!\",\"kind\":3," assert-contains
    2dup "{\"label\":\"Perm.all\",\"kind\":3," assert-contains
    2dup "{\"label\":\"Color.all\"" assert-not-contains
    "\"label\":\"variant\",\"kind\":15," assert-contains
    # (enum Color red green 5 blue end: keyword, type, variables, a number)
    9 result "1,0,4,0,0,0,5,5,7,0,0,6,3,3,0,0,4,5,3,0,0,6,1,4,0,0,2,4,3,0,0,5,3,0,0" assert-contains
    10 result "{\"name\":\"Shape\",\"kind\":10," assert-contains
end

test "workspace symbols by stack effect (effect:)"
    begin-session
    "main.sl" open-doc
    2 "workspace/symbol" "{\"query\":\"effect:[* | anything:any] -> [* | else:any]\"}" request
    3 "workspace/symbol" "{\"query\":\"effect:[*, a:any | b:any] -> [* | c:any]\"}" request
    4 "workspace/symbol" "{\"query\":\"effect:nonsense\"}" request
    end-session
    2 result
    2dup "{\"name\":\"sq\",\"kind\":12," assert-contains
    2dup "{\"name\":\"twice\",\"kind\":12," assert-contains
    "{\"name\":\"main\"," assert-not-contains
    3 result "{\"name\":\"sq\"," assert-not-contains
    4 result "[]" assert-str=
end

test "effects written above words"
    begin-session
    "ws/above.sl" "import stdlib.sl
# Adds the two.
[*, a:int     # the first
  | b:int] -> [* | int]
inline
word plus2 + end
[* | str] -> [* | bool]
word any? nip 0 > end
word main 1 2 plus2 \"a\" any? 2drop 0 end
" write-scratch 2drop
    "above.sl" open-doc
    2 "textDocument/hover" "above.sl" 8 15 at request
    3 "textDocument/signatureHelp" "above.sl" 8 19 at request
    4 "workspace/symbol" "{\"query\":\"effect:[*, int | int] -> [* | int]\"}" request
    5 "textDocument/hover" "above.sl" 8 25 at request
    end-session
    2 result
    2dup "plus2 [*, a:int | b:int] -> [* | int]" assert-contains
    2dup "Adds the two." assert-contains
    "the first" assert-not-contains
    3 result
    2dup "plus2 [*, a:int | b:int] -> [* | int]" assert-contains
    "{\"label\":\"a:int\"}" assert-contains
    4 result
    2dup "\"name\":\"plus2\"" assert-contains
    # (a text is two cells)
    "\"name\":\"any?\"" assert-contains
    5 result "any? [* | str] -> [* | bool]" assert-contains
end

test "symbols, formatting, completion, signature help, folding, tokens and hints"
    begin-session
    "ws/messy.sl" "import stdlib.sl\nword  f\n1   2 +\nend\n" write-scratch 2drop
    "main.sl" open-doc
    "messy.sl" open-doc
    2 "textDocument/documentSymbol" "{\"textDocument\":" "main.sl" doc str_cat "}" str_cat request
    3 "textDocument/formatting" "{\"textDocument\":" "messy.sl" doc str_cat ",\"options\":{}}" str_cat request
    4 "textDocument/formatting" "{\"textDocument\":" "main.sl" doc str_cat ",\"options\":{}}" str_cat request
    5 "workspace/symbol" "{\"query\":\"SQ\"}" request
    6 "textDocument/completion" "main.sl" 8 5 at request
    7 "textDocument/signatureHelp" "main.sl" 8 8 at request
    8 "textDocument/foldingRange" "{\"textDocument\":" "main.sl" doc str_cat "}" str_cat request
    9 "textDocument/semanticTokens/full" "{\"textDocument\":" "main.sl" doc str_cat "}" str_cat request
    10 "textDocument/inlayHint" "{\"textDocument\":" "main.sl" doc str_cat
    ",\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":20,\"character\":0}}}" str_cat request
    end-session
    # (the stack after each line's last token)
    10 result "[{\"position\":{\"line\":4,\"character\":7},\"label\":\"[any]\",\"kind\":1,\"paddingLeft\":true},{\"position\":{\"line\":8,\"character\":22},\"label\":\"[]\",\"kind\":1,\"paddingLeft\":true},{\"position\":{\"line\":9,\"character\":5},\"label\":\"[0:int]\",\"kind\":1,\"paddingLeft\":true}]" assert-str=
    2 result
    2dup "{\"name\":\"twice\",\"kind\":12," assert-contains
    "{\"name\":\"main\",\"kind\":12," assert-contains
    3 result "[{\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":4,\"character\":0}},\"newText\":\"import stdlib.sl\\nword f\\n    1 2 +\\nend\\n\"}]" assert-str=
    4 result "[]" assert-str=
    5 result
    2dup "{\"name\":\"sq\",\"kind\":12," assert-contains
    "lib.sl" assert-contains
    6 result
    2dup "{\"label\":\"twice\",\"kind\":3,\"detail\":\"[* | n:int] -> [* | n2:any]\"}" assert-contains
    2dup "{\"label\":\"dup\",\"kind\":3,\"detail\":\"[* | a] -> [*, a | a]\"}" assert-contains
    2dup "{\"label\":\"while\",\"kind\":14}" assert-contains
    2dup "{\"label\":\"elif\",\"kind\":14}" assert-contains
    2dup "\"label\":\"if-elif-else\",\"kind\":15," assert-contains
    "\"label\":\"__" assert-not-contains
    7 result "{\"signatures\":[{\"label\":\"sq [* | n:int] -> [* | n2:any]\",\"parameters\":[{\"label\":\"n:int\"}]}],\"activeSignature\":0,\"activeParameter\":0}" assert-str=
    8 result "[{\"startLine\":3,\"endLine\":5},{\"startLine\":7,\"endLine\":10}]" assert-str=
    # import (keyword), the effect's types, word twice, 2 * (an :asm word), end, ...
    9 result "{\"data\":[0,0,6,0,0,2,5,5,7,0,0,15,6,7,0,1,0,4,0,0,0,5,5,1,0,1,4,1,4,0,0,2,1,10,0,1,0,3,0,0," assert-starts-with
end

test "semantic tokens: compile-time words, :asm words and locals"
    begin-session
    "ws/kinds.sl" "word ct 1 end immediate\nword f\n    let a in a end\n    3 for i in i drop end\n    ct\nend\n" write-scratch 2drop
    "kinds.sl" open-doc
    2 "textDocument/semanticTokens/full" "{\"textDocument\":" "kinds.sl" doc str_cat "}" str_cat request
    end-session
    # ct (9) at its definition and use; a and i (11) declared and read
    2 result "{\"data\":[0,0,4,0,0,0,5,2,9,0,0,3,1,4,0,0,2,3,0,0,0,4,9,0,0,1,0,4,0,0,0,5,1,1,0,1,4,3,0,0,0,4,1,11,0,0,2,2,0,0,0,3,1,11,0,0,2,3,0,0,1,4,1,4,0,0,2,3,0,0,0,4,1,11,0,0,2,2,0,0,0,3,1,11,0,0,7,3,0,0,1,4,2,9,0,1,0,3,0,0]}" assert-str=
end

test "semantic tokens: an effect above a word has types, not the words of those names"
    begin-session
    "ws/above.sl" "import stdlib.sl\n[*, a:int | dup:bool] -> [*]  # x\nword f 2drop end\n" write-scratch 2drop
    "above.sl" open-doc
    2 "textDocument/semanticTokens/full" "{\"textDocument\":" "above.sl" doc str_cat "}" str_cat request
    end-session
    # a:int, dup:bool (7, a type), the comment (6), word (0), 2drop (10, an :asm word)
    2 result "{\"data\":[0,0,6,0,0,1,4,5,7,0,0,8,8,7,0,0,18,3,6,0,1,0,4,0,0,0,5,1,1,0,0,2,5,10,0,0,6,3,0,0]}" assert-starts-with
end

# (`q(`: the quotation, whatever the local q is)
test "semantic tokens: q( where a local is called q"
    begin-session
    "ws/qq.sl" "word f\n    let q in q q( q ) end\nend\n" write-scratch 2drop
    "qq.sl" open-doc
    2 "textDocument/semanticTokens/full" "{\"textDocument\":" "qq.sl" doc str_cat "}" str_cat request
    end-session
    # (the third q is the local, then the fifth)
    2 result ",0,3,1,11,0,0,5,1,11,0," assert-contains
end

test "diagnostics and their quick fixes"
    begin-session
    "ws/bad.sl" "import stdlib.sl\n\nword main\n    \"é\" drop putti cr\n    0\nend\n" write-scratch 2drop
    "bad.sl" open-doc
    2 "textDocument/codeAction" "{\"textDocument\":" "bad.sl" doc str_cat
    ",\"range\":{\"start\":{\"line\":3,\"character\":13},\"end\":{\"line\":3,\"character\":13}},\"context\":{\"diagnostics\":[]}}"
    str_cat request
    end-session
    "bad.sl" uri-of published
    # (é: two bytes, one UTF-16 unit)
    "[{\"range\":{\"start\":{\"line\":3,\"character\":13},\"end\":{\"line\":3,\"character\":19}},\"severity\":1,\"code\":\"emission-unknown-word\",\"source\":\"l2\",\"message\":\"unknown word 'putti'\"}]" assert-str=
    2 result
    2dup "\"title\":\"write `puti`\",\"kind\":\"quickfix\",\"isPreferred\":true" assert-contains
    "{\"range\":{\"start\":{\"line\":3,\"character\":13},\"end\":{\"line\":3,\"character\":18}},\"newText\":\"puti\"}" assert-contains
end

test "an unknown word of a library: the import as a quick fix"
    begin-session
    "ws/imp.sl" "# a program\nimport stdlib.sl\n\nword main\n    8 hallok drop\n    0\nend\n" write-scratch 2drop
    "imp.sl" open-doc
    2 "textDocument/codeAction" "{\"textDocument\":" "imp.sl" doc str_cat
    ",\"range\":{\"start\":{\"line\":4,\"character\":7},\"end\":{\"line\":4,\"character\":7}},\"context\":{\"diagnostics\":[]}}"
    str_cat request
    "ws/imp2.sl" "import stdlib.sl\n\nword main\n    8 halloc drop\n    0\nend\n" write-scratch 2drop
    "imp2.sl" open-doc
    3 "textDocument/codeAction" "{\"textDocument\":" "imp2.sl" doc str_cat
    ",\"range\":{\"start\":{\"line\":3,\"character\":7},\"end\":{\"line\":3,\"character\":7}},\"context\":{\"diagnostics\":[]}}"
    str_cat request
    end-session
    # (the name meant is another: the name and the import)
    2 result
    2dup "\"title\":\"write `halloc`, add import hma.sl\",\"kind\":\"quickfix\",\"edit\"" assert-contains
    2dup "\"newText\":\"halloc\"" assert-contains
    "\"newText\":\"import hma.sl\\n\"" assert-contains
    3 result
    2dup "\"title\":\"add import hma.sl\",\"kind\":\"quickfix\",\"isPreferred\":true" assert-contains
    2dup "write" assert-not-contains
    "{\"range\":{\"start\":{\"line\":1,\"character\":0},\"end\":{\"line\":1,\"character\":0}},\"newText\":\"import hma.sl\\n\"}" assert-contains
end

# A code action's params: the range, and what its context has besides the
# diagnostics.
[*, name:ptr, name_len:int, line1:int, char1:int, line2:int, char2:int, context:ptr | context_len:int] -> [*, addr:ptr | len:int]
word selected
    let na nn l1 c1 l2 c2 xa xn in
        "{\"textDocument\":" na nn doc str_cat
        ",\"range\":{\"start\":{\"line\":" str_cat l1 int>s str_cat ",\"character\":" str_cat c1 int>s str_cat
        "},\"end\":{\"line\":" str_cat l2 int>s str_cat ",\"character\":" str_cat c2 int>s str_cat
        "}},\"context\":{\"diagnostics\":[]" str_cat xa xn str_cat "}}" str_cat
    end
end

test "refactor.extract: the selection a word of its own"
    begin-session
    "ws/ex.sl" "import stdlib.sl

[*, a:int | b:int] -> [* | c:int]
word f
    let a b in
        \"é\" 2drop a b * 1 + dup *
        a b * 1 + dup * +
    end
end
word g if 1 end end
" write-scratch 2drop
    "ex.sl" open-doc
    2 "textDocument/codeAction" "ex.sl" 5 17 5 34 "" selected request
    3 "textDocument/codeAction" "ex.sl" 5 17 5 17 "" selected request
    4 "textDocument/codeAction" "ex.sl" 5 17 5 34 ",\"only\":[\"quickfix\"]" selected request
    5 "textDocument/codeAction" "ex.sl" 5 17 5 34 ",\"only\":[\"refactor\"]" selected request
    6 "textDocument/codeAction" "ex.sl" 9 7 9 11 ",\"only\":[\"refactor.extract\"]" selected request
    end-session
    1 reply json_to_str "\"codeActionKinds\":[\"quickfix\",\"refactor.extract\"]" assert-contains
    2 result
    2dup "\"title\":\"extract to a new word 'extracted'\",\"kind\":\"refactor.extract\"" assert-contains
    2dup "\"title\":\"extract to a new word 'extracted', in 2 places\"" assert-contains
    # (the new word goes above f's comment)
    2dup "{\"range\":{\"start\":{\"line\":2,\"character\":0},\"end\":{\"line\":2,\"character\":0}},\"newText\":\"[*, a:int | b:int] -> [* | int]\\nword extracted * 1 + dup * end\\n\\n\"}" assert-contains
    "\"newText\":\"a b extracted\"" assert-contains
    3 result "[]" assert-str=
    4 result "[]" assert-str=
    5 result "extracted" assert-contains
    # (a client that does not say it shows them gets none that cannot be done)
    6 result "[]" assert-str=
end

test "repeated code (-W repeated): the other places related, and made a word or a call"
    begin-session
    "ws/rep.sl" "import stdlib.sl

word area let x y in x 3 * y 5 * + dup 9 < if drop 9 end dup 100 > if drop 100 end end end
word limit 0 max 50 min dup 25 == if drop 0 end dup 13 == if drop 1 end end
word price
    let x y in
        x 3 * y 5 * + dup 9 < if drop 9 end dup 100 > if drop 100 end 7 +
        0 max 50 min dup 25 == if drop 0 end dup 13 == if drop 1 end
    end
end
word third let x y in x 3 * y 5 * + dup 9 < if drop 9 end dup 100 > if drop 100 end 0 * end end
" write-scratch 2drop
    "rep.sl" open-doc
    2 "textDocument/codeAction" "rep.sl" 6 10 6 10 "" selected request
    3 "textDocument/codeAction" "rep.sl" 7 12 7 12 "" selected request
    4 "textDocument/codeAction" "rep.sl" 0 0 0 1 "" selected request
    end-session-repeated
    "rep.sl" uri-of published
    2dup "\"code\":\"warning-repeated\",\"source\":\"l2\",\"message\":\"21 tokens that are here 3 times" assert-contains
    2dup "\"relatedInformation\":[{\"location\":{\"uri\":" assert-contains
    "\"range\":{\"start\":{\"line\":6,\"character\":8},\"end\":{\"line\":6,\"character\":69}}},\"message\":\"the same code\"}" assert-contains
    2 result
    2dup "[{\"title\":\"extract to a new word 'extracted', in 3 places\",\"kind\":\"quickfix\",\"edit\"" assert-contains
    "\"newText\":\"x y extracted\"" assert-contains
    3 result
    2dup "[{\"title\":\"call 'limit'\",\"kind\":\"quickfix\",\"edit\"" assert-contains
    "\"range\":{\"start\":{\"line\":7,\"character\":8},\"end\":{\"line\":7,\"character\":68}},\"newText\":\"limit\"}]" assert-contains
    4 result "[]" assert-str=
    # (an action leaves nothing in the heap)
    "heapr.sl" "import \"" "tools/lsp/analysis.sl" root-path str_cat "\"
word heap drop halloc_count json_new_int end
word main strlist_new \"repeated\" strlist_push ls_lints! \"" str_cat compiler-path str_cat "\" ls_compiler_n! ls_compiler! \"test/heap\" &heap lsp_on_request ls_serve 0 end
" str_cat write-scratch
    l2s -rot cmd_arg "-o" cmd_arg "heapr" scratch-path cmd_arg "--temp-dir" cmd_arg "heapr-build" scratch-path cmd_arg 60000 cmd_timeout run
    code 0 assert=
    begin-session
    "rep.sl" open-doc
    12 for round in
        10 "textDocument/codeAction" "rep.sl" 6 10 6 10 "" selected request
        11 "textDocument/codeAction" "rep.sl" 7 12 7 12 "" selected request
        round 4 == if 2 "test/heap" "null" request end
    end
    3 "test/heap" "null" request
    root "heapr" scratch-path _sup_command "L2_ROOT" root cmd_env ended-by
    10 result "extracted" assert-contains
    2 result 3 result assert-str=
end

test "the analysis: a local named kind, a field named struct, a str's two cells"
    "a.sl" "import stdlib.sl
struct Tok
    field kind int
    field struct int
    field end
    field cell
    field next int
end
word f 3 let kind in
    kind 2
    kind Tok.size == if 1 else 0 end
end end
[* | s:str] -> [* | n:int]
word g nip end
word h \"ab\" g end
" write-scratch 2drop
    l2lsp-cmd "--defs" cmd_arg "a.sl" scratch-path cmd_arg run
    code 0 assert=
    out
    2dup "Tok.struct@" assert-contains
    2dup "Tok.next@" assert-contains
    2dup "Tok.end@" assert-contains
    2dup "Tok.cell! 7 a.sl:6 [*, Tok | any] -> [*]" assert-contains
    2dup "Tok.size 7 a.sl:2" assert-contains
    2dup "\nint " assert-not-contains
    "\nTok.size 5" assert-not-contains
    "a.sl" "h" stack-of
    out "g     [n:int]" assert-contains
end

test "words compile-time code made: hover, definition and completion"
    begin-session
    "ws/made.sl" "import stdlib.sl
word mk ct-parser-consume token-lexeme let n in
    \"word \" n string-append \".show 1 + end const \" string-append n string-append \".max 9\" string-append \"<mk>\" ct-tokenizer-run list>syntax emit
end end immediate compile-only
# Of points.
mk Point
word main 1 Point.show Point.max + end
" write-scratch 2drop
    "made.sl" open-doc
    # (asked before the compiler has run: not known yet)
    2 "textDocument/hover" "made.sl" 6 14 at request
    3 "textDocument/codeAction" "{\"textDocument\":" "made.sl" doc str_cat
    ",\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":0,\"character\":1}},\"context\":{\"diagnostics\":[]}}"
    str_cat request
    4 "textDocument/hover" "made.sl" 6 14 at request
    5 "textDocument/hover" "made.sl" 6 25 at request
    6 "textDocument/definition" "made.sl" 6 14 at request
    7 "textDocument/completion" "made.sl" 6 14 at request
    8 "textDocument/documentSymbol" "{\"textDocument\":" "made.sl" doc str_cat "}" str_cat request
    end-session
    2 result "made by" assert-not-contains
    4 result "Point.show [* | any] -> [* | any]" assert-contains
    4 result "made by `mk` at made.sl:6" assert-contains
    5 result "Point.max [*] -> [* | any]" assert-contains
    6 result "\"line\":5,\"character\":0" assert-contains
    7 result "\"label\":\"Point.show\"" assert-contains
    8 result "Point.show" assert-not-contains
end

test "a template's words: their documentation, their place in the template"
    begin-session
    "ws/tpl.sl" "import stdlib.sl
import lang/template.sl
# One T.
template Box(T)
    struct Box field v T end
    # The T in it.
    [* | b:Box] -> [* | v:T]
    word Box.get Box.v@ end
end
make IB Box(int)
word main 8 alloc let b:IB in b 5 IB.v! b IB.get end end
" write-scratch 2drop
    "tpl.sl" open-doc
    2 "textDocument/codeAction" "{\"textDocument\":" "tpl.sl" doc str_cat
    ",\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":0,\"character\":1}},\"context\":{\"diagnostics\":[]}}"
    str_cat request
    3 "textDocument/hover" "tpl.sl" 10 47 at request
    4 "textDocument/definition" "tpl.sl" 10 47 at request
    5 "textDocument/hover" "tpl.sl" 9 9 at request
    7 "textDocument/definition" "tpl.sl" 9 9 at request
    6 "textDocument/completion" "tpl.sl" 10 47 at request
    end-session
    3 result "IB.get [* | b:IB] -> [* | v:int]" assert-contains
    3 result "The int in it." assert-contains
    3 result "made by `make` at tpl.sl:10" assert-contains
    # (the word in the template; the template)
    4 result "\"line\":7,\"character\":9" assert-contains
    5 result "One T." assert-contains
    7 result "\"line\":3,\"character\":9" assert-contains
    6 result "\"label\":\"IB.get\"" assert-contains
end

test "a failed compile keeps the words the last good one made"
    begin-session
    "ws/keep.sl" "import stdlib.sl\nword mk \"word made 1 end\" \"<mk>\" ct-tokenizer-run list>syntax emit end immediate compile-only\nmk\nword main made end\n" write-scratch 2drop
    "keep.sl" open-doc
    2 "textDocument/codeAction" "{\"textDocument\":" "keep.sl" doc str_cat
    ",\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":0,\"character\":1}},\"context\":{\"diagnostics\":[]}}"
    str_cat request
    "textDocument/didChange" "{\"textDocument\":{\"uri\":" "keep.sl" uri-of quoted str_cat
    ",\"version\":2},\"contentChanges\":[{\"range\":{\"start\":{\"line\":3,\"character\":14},\"end\":{\"line\":3,\"character\":14}},\"text\":\" if\"}]}" str_cat notify
    3 "textDocument/codeAction" "{\"textDocument\":" "keep.sl" doc str_cat
    ",\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":0,\"character\":1}},\"context\":{\"diagnostics\":[]}}"
    str_cat request
    4 "textDocument/hover" "keep.sl" 3 12 at request
    end-session
    4 result "made by `mk` at keep.sl:3" assert-contains
end

test "the words the last good compile made are the document's after a change in a body too"
    begin-session
    "ws/still.sl" "import stdlib.sl\nword mk \"word made 1 end\" \"<mk>\" ct-tokenizer-run list>syntax emit end immediate compile-only\nmk\nword main made end\n" write-scratch 2drop
    "still.sl" open-doc
    2 "textDocument/codeAction" "{\"textDocument\":" "still.sl" doc str_cat
    ",\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":0,\"character\":1}},\"context\":{\"diagnostics\":[]}}"
    str_cat request
    3 "textDocument/hover" "still.sl" 3 12 at request
    "textDocument/didChange" "{\"textDocument\":{\"uri\":" "still.sl" uri-of quoted str_cat
    ",\"version\":2},\"contentChanges\":[{\"range\":{\"start\":{\"line\":3,\"character\":9},\"end\":{\"line\":3,\"character\":9}},\"text\":\"\\n 1 drop\"}]}" str_cat notify
    4 "textDocument/hover" "still.sl" 4 10 at request
    5 "textDocument/completion" "still.sl" 4 10 at request
    end-session
    3 result "made by `mk` at still.sl:3" assert-contains
    4 result "made by `mk` at still.sl:3" assert-contains
    5 result "\"label\":\"made\"" assert-contains
end

test "ranged changes"
    begin-session
    "main.sl" open-doc
    # (line 8 "    3 sq twice ...": sq becomes 𝄞x sq, two UTF-16 units before it)
    "textDocument/didChange" "{\"textDocument\":{\"uri\":" "main.sl" uri-of quoted str_cat
    ",\"version\":2},\"contentChanges\":[{\"range\":{\"start\":{\"line\":8,\"character\":6},\"end\":{\"line\":8,\"character\":6}},\"text\":\"𝄞x \"}]}"
    str_cat notify
    2 "textDocument/hover" "main.sl" 8 10 at request
    3 "textDocument/hover" "main.sl" 8 7 at request
    end-session
    2 result "{\"start\":{\"line\":8,\"character\":10},\"end\":{\"line\":8,\"character\":12}}" assert-contains
    3 result "stack after `𝄞x`: `[?]`" assert-contains
    "main.sl" uri-of published "unknown word '𝄞x'" assert-contains
end

# The server's output read until it has the part (10 seconds at most).
[*, fd:Fd, heard:ptr, part:ptr | part_len:int] -> [* | heard:ptr]
word hear
    let fd sb pa pn in
        while sb strbuf_str pa pn contains? not do
            fd POLLIN 10000 wait_fd ignore not if "the server did not send " pa pn str_cat fail-test sb ret end
            sb 65536 strbuf_reserve sb!
            fd sb strbuf_data sb strbuf_len + 65536 syscall.read
            dup 0 <= if drop "the server ended" fail-test sb ret end
            sb 8 + swap over @ + !
        end
        sb
    end
end

# The messages made so far sent.
[* | fd:Fd] -> [*]
word say-all
    __lt_in @ strbuf_str write_all 0 assert=
    1024 strbuf_new __lt_in!
end

test "a change ends the compiler's run on the text before; requests are answered during one"
    # (a compiler that takes 20 seconds for a text with `slow` in it)
    "cc" "#!/bin/sh
[ \"$1\" = --version ] && { echo l2s test; exit; }
echo start >> \"$PWD/log\"
grep -q slow \"$1\" && exec sleep 20
echo done >> \"$PWD/log\"
echo '{\"severity\":\"warning\",\"code\":\"\",\"message\":\"checked\",\"path\":\"'\"$1\"'\",\"line\":1,\"column\":1,\"length\":1,\"notes\":[],\"helps\":[],\"fixes\":[]}'
" write-scratch
    2dup 0x1ed chmod ignore
    begin-session
    "ws/busy.sl" "# slow\nword main 0 end\n" write-scratch 2drop
    "ws/log" scratch-path unlink ignore
    "busy.sl" open-doc
    l2lsp-cmd "--compiler" cmd_arg -rot cmd_arg cmd_spawn_pipes 0 assert=
    1024 strbuf_new monotonic_ns
    let pid to from heard t0 in
        pid 0 assert>
        to say-all
        # (the run on the first text has begun, and is not waited for)
        400 sleep_ms
        2 "textDocument/hover" "busy.sl" 1 6 at request
        to say-all
        from heard "\"id\":2" hear heard!
        heard strbuf_str "publishDiagnostics" assert-not-contains
        # (typed: slow, slot, sort: the last is checked)
        3 for
            "textDocument/didChange" "{\"textDocument\":{\"uri\":" "busy.sl" uri-of quoted str_cat
            ",\"version\":2},\"contentChanges\":[{\"range\":{\"start\":{\"line\":0,\"character\":2},\"end\":{\"line\":0,\"character\":6}},\"text\":\"fas"
            str_cat r@ int>s str_cat "\"}]}" str_cat notify
            to say-all
            20 sleep_ms
        end
        from heard "\"message\":\"checked\"" hear heard!
        3 "shutdown" "null" request
        "exit" "null" notify
        to say-all
        from heard "\"id\":3" hear heard!
        to close ignore from close ignore
        pid wait_code 0 assert=
        monotonic_ns t0 - 10000000000 assert<
        "ws/log" read-scratch "start\nstart\ndone\n" assert-str=
        # (the copies are gone)
        "ws" scratch-path listdir ignore
        let dl in
            dl dl_len for dl r@ 1 - dl_name ".l2lsp-" assert-not-contains end
            dl dl_free
        end
    end
end

# The hints of opt.sl asked for.
[*, to:Fd | id:int] -> [*]
word ask-hints
    "textDocument/inlayHint" "{\"textDocument\":" "opt.sl" doc str_cat
    ",\"range\":{\"start\":{\"line\":4,\"character\":0},\"end\":{\"line\":9,\"character\":0}}}" str_cat request
    say-all
end

test "l2.optimizer: what the optimizer did at each line among the hints, until the text changes or it is asked for again"
    begin-session
    # (a library: it has no main)
    "ws/opt.sl" "import stdlib.sl
[* | n:int] -> [* | r:int]
word sq let n in n n * end end
[*, a:ptr | n:int] -> [* | s:int]
word sum
    0 let a n s in
        n for i in a i 8 * + @ sq s + s! end    # é
        s
    end
end
" write-scratch 2drop
    "opt.sl" open-doc
    l2lsp-cmd cmd_spawn_pipes 0 assert=
    1024 strbuf_new
    let pid to from heard in
        pid 0 assert>
        to say-all
        from heard "publishDiagnostics" hear heard!
        "workspace/executeCommand" "{\"command\":\"l2.optimizer\",\"arguments\":[" "opt.sl" uri-of quoted str_cat "]}" str_cat
        let m mn p pn in
            2 m mn p pn request to say-all
            from heard "workspace/inlayHint/refresh" hear heard!
            to 3 ask-hints
            from heard "\"id\":3" hear heard!
            heard strbuf_str
            2dup "\"position\":{\"line\":6,\"character\":51},\"label\":\"`sq` is copied in here; one round after the other: " assert-contains
            "(line 3)\"" assert-contains
            heard strbuf_reset heard!
            # (typed: the notes are of another text, and made again)
            "textDocument/didChange" "{\"textDocument\":{\"uri\":" "opt.sl" uri-of quoted str_cat
            ",\"version\":2},\"contentChanges\":[{\"range\":{\"start\":{\"line\":2,\"character\":19},\"end\":{\"line\":2,\"character\":20}},\"text\":\"3\"}]}"
            str_cat notify
            to 4 ask-hints
            from heard "\"id\":4" hear heard!
            heard strbuf_str "copied in" assert-not-contains
            from heard "workspace/inlayHint/refresh" hear heard!
            to 5 ask-hints
            from heard "copied in here" hear heard!
            heard strbuf_reset heard!
            6 m mn p pn request to say-all
            from heard "workspace/inlayHint/refresh" hear heard!
            to 7 ask-hints
            from heard "\"id\":7" hear heard!
            heard strbuf_str "copied in" assert-not-contains
        end
        8 "shutdown" "null" request
        "exit" "null" notify
        to say-all
        from heard "\"id\":8" hear heard!
        to close ignore from close ignore
        pid wait_code 0 assert=
        "ws" scratch-path listdir ignore
        let dl in
            dl dl_len for dl r@ 1 - dl_name ".l2lsp-" assert-not-contains end
            dl dl_free
        end
    end
end

# Every kind of definition, and a word that uses some (line 17).
[*] -> [*, addr:ptr | len:int]
word leak-text
    "import lib.sl
import nowhere.sl
struct P field x field y end
struct Q field p P field n u32 field arr u8 16 end
cstruct R cfield a int cfield b ptr end
extern int puts2(const char *s, int n)
extern long (*fp)(int a, void *b)
callback int cb(int a, int b)
enum Color red green blue end
bits Flags one two end
variant Shape case circle r case box w, h case none end
const K 5
[*, a:any:rax | b:any:rbx] -> [* | c:any:rax]
:asm add2 { add rax, rbx } ;
macro m 0 1 + ;
# Doc of f.
[*, a:any | b:any] -> [* | c:any]
word f
    let a b:P in a 3 > if a else b end dup if 1 + else 2 + end b.x@ + K + sq end
end
word main 1 2 f puti 7 zork 0 end
"
end

# didChange of leak.sl: the characters of the line replaced.
[*, line:int, from:int, to:int, text:ptr | text_len:int] -> [*]
word change-line
    let l from to_ a n in
        "textDocument/didChange" "{\"textDocument\":{\"uri\":" "leak.sl" uri-of quoted str_cat
        ",\"version\":2},\"contentChanges\":[{\"range\":{\"start\":{\"line\":" str_cat l int>s str_cat
        ",\"character\":" str_cat from int>s str_cat "},\"end\":{\"line\":" str_cat l int>s str_cat
        ",\"character\":" str_cat to_ int>s str_cat "}},\"text\":" str_cat a n quoted str_cat "}]}" str_cat
        notify
    end
end

test "changes and requests leave nothing in the heap or on the stack"
    # (the server with one more request: its blocks in the heap, its stack)
    "heapd.sl" "import \"" "tools/lsp/analysis.sl" root-path str_cat "\"
word heap drop json_new_array halloc_count json_new_int json_push depth json_new_int json_push end
word main \"test/heap\" &heap lsp_on_request ls_serve 0 end
" str_cat write-scratch
    l2s -rot cmd_arg "-o" cmd_arg "heapd" scratch-path cmd_arg "--temp-dir" cmd_arg "heapd-build" scratch-path cmd_arg 60000 cmd_timeout run
    code 0 assert=
    code 0 != if err fail-test end
    begin-session
    "ws/leak.sl" leak-text write-scratch 2drop
    "leak.sl" open-doc
    120 for round in
        # (a letter in a body; every fourth time a definition's name)
        18 4 4 "x " change-line 18 4 6 "" change-line
        round 3 band 0 == if 19 0 3 "end word g 1 end" change-line 19 0 16 "end" change-line end
        10 "textDocument/hover" "leak.sl" 18 74 at request
        11 "textDocument/completion" "leak.sl" 18 9 at request
        12 "textDocument/definition" "leak.sl" 18 74 at request
        13 "textDocument/references" "leak.sl" 18 74 at request
        14 "textDocument/signatureHelp" "leak.sl" 20 12 at request
        "{\"textDocument\":" "leak.sl" doc str_cat "}" str_cat
        let da dn in
            15 "textDocument/documentSymbol" da dn request
            16 "textDocument/semanticTokens/full" da dn request
            17 "textDocument/foldingRange" da dn request
        end
        18 "workspace/symbol" "{\"query\":\"s\"}" request
        19 "textDocument/inlayHint" "{\"textDocument\":" "leak.sl" doc str_cat
        ",\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":21,\"character\":0}}}" str_cat request
        # (an extraction, and one that cannot be done)
        20 "textDocument/codeAction" "leak.sl" 18 17 18 38 ",\"only\":[\"refactor\"]" selected request
        21 "textDocument/codeAction" "leak.sl" 18 17 18 28 ",\"only\":[\"refactor\"]" selected request
        # (the first rounds fill what is kept for good)
        round 20 == if 2 "test/heap" "null" request end
    end
    3 "test/heap" "null" request
    999 "shutdown" "null" request
    "exit" "null" notify
    root "heapd" scratch-path _sup_command "L2_ROOT" root cmd_env
    __lt_in @ strbuf_data __lt_in @ strbuf_len cmd_stdin 60000 cmd_timeout run
    code 0 assert=
    code 0 != if err fail-test end
    out messages __lt_msgs!
    # (the requests did find something)
    10 result "The square of n." assert-contains 13 result "lib.sl" assert-contains
    20 result "extract to a new word" assert-contains
    2 reply "result" json_get 3 reply "result" json_get
    let a b in
        b 0 json_at json_int a 0 json_at json_int - 10 assert<
        b 1 json_at json_int a 1 json_at json_int assert=
    end
end

test "the protocol's errors and exit status"
    1024 strbuf_new __lt_in!
    1 "textDocument/hover" "{}" request
    2 "initialize" "{\"rootUri\":null}" request
    3 "nope/nope" "{}" request
    999 "shutdown" "null" request
    4 "textDocument/hover" "{}" request
    "exit" "null" notify
    l2lsp-cmd __lt_in @ strbuf_data __lt_in @ strbuf_len cmd_stdin 120000 cmd_timeout run
    code 0 assert=
    out messages __lt_msgs!
    1 reply "error" json_get "code" json_get json_int -32002 assert=
    2 reply "result" json_get "serverInfo" json_get "name" json_get json_str "l2lsp" assert-str=
    3 reply "error" json_get "code" json_get json_int -32601 assert=
    4 reply "error" json_get "code" json_get json_int -32600 assert=
    # exit before shutdown: status 1
    1024 strbuf_new __lt_in!
    1 "initialize" "{}" request
    "exit" "null" notify
    l2lsp-cmd __lt_in @ strbuf_data __lt_in @ strbuf_len cmd_stdin 120000 cmd_timeout run
    code 1 assert=
end

test "l2 stack: a letter of an effect is its input's cell"
    "letters.sl" "import stdlib.sl
[* | a] -> [*, a | a]
word two dup end
[*, a:any | a] -> [* | a]
word either drop end
[*, n:int | s:str] -> [* | int]
word all two either drop two two either 1 either either end
" write-scratch
    let pa pn in
        l2lsp-cmd "--stack" cmd_arg pa pn cmd_arg "all" cmd_arg run code 0 assert=
        out "all [*, n:int | s:str] -> [* | int]
     7:10  two     [n:int s.ptr s.len s.len]
     7:14  either  [n:int s.ptr s.len]
     7:21  drop    [n:int s.ptr]
     7:26  two     [n:int s.ptr s.ptr]
" assert-starts-with
        out "either  [n:int 1:int]\n" assert-contains
    end
end

test "l2 stack"
    "stack.sl" "import stdlib.sl

[* | n:int] -> [* | n2:any]
word sq dup * end

[*, w:any | h:any] -> [* | a:any]
word area
    * 2 sq +
    \"hi\" 2drop
    &sq drop
    1 if 3 else 4 end
    drop dup if 5 elif 1 if 6 end
end
" write-scratch
    let pa pn in
        l2lsp-cmd "--stack" cmd_arg pa pn cmd_arg "area" cmd_arg run
        code 0 assert=
        out "area [*, w:any | h:any] -> [* | a:any]
      8:5  *      [any]
      8:7  2      [any 2:int]
      8:9  sq     [any n2:any]
     8:12  +      [any]
      9:5  \"hi\"   [any addr:ptr len:int]
     9:10  2drop  [any]
     10:5  &sq    [any &sq:ptr]
     10:9  drop   [any]
     11:5  1      [any 1:int]
     11:7  if     [any]
    11:10  3      [any 3:int]
    11:17  4      [any 4:int]
     12:5  drop   [any]
    12:10  dup    [any any]
    12:14  if     [any]
    12:17  5      [any 5:int]
    12:24  1      [any 1:int]
    12:26  if     [any]
    12:29  6      [any 6:int]
" assert-str=
        l2lsp-cmd "--stack" cmd_arg pa pn cmd_arg "nope" cmd_arg run
        code 1 assert=
        out "l2 stack: no word 'nope' in " assert-starts-with
    end
end

# Runs `l2 stack` on a word of a scratch file.
[*, file:ptr, file_len:int, word:ptr | word_len:int] -> [*]
word stack-of
    let f fn w wn in
        l2lsp-cmd "--stack" cmd_arg f fn scratch-path cmd_arg w wn cmd_arg run
        code 0 assert=
    end
end

test "l2 stack follows loops with a name, let, defer, match, try and the ways of an if"
    "ways.sl" "import stdlib.sl
import arr.sl
import lang/enum.sl
import lang/gvars.sl
const LIMIT 9
global total
variant Shape case circle r:int case rect w:int h:int end
[* | n:int] -> [* | s:int]
word loops
    0 swap for i in i + end
    2 for j in j + end
    1 3 range k in k 0 loop-index * + end
    0 while dup LIMIT < do 1 + dup 5 == if break end end
    total! 2 *
end
[* | n:int] -> [* | s:int]
word names
    \"me\" let n name:str in
        defer 7 drop end
        name puts
        n 0 < if 1 neg ret end
        n 1 - n! n
    end
    3 +
end
[* | s:Shape] -> [* | n:int]
word area
    match
        [Shape.circle r] => r r *
        [Shape.rect w h] => w h *
    end
    2 *
end
[*, a:any | n:int] -> [* | s:int]
word pick
    match
        [1 | 2] => 1 +
        [*] when 9 > => drop 5
        [_] =>
    end
    dup 1 == if 6 elif dup 2 == if 7 else 1 exit end
    8
end
[* | n:int] -> [* | s:int]
word safe
    try 3 + catch 2drop 0 end 1 +
end
[* | n:int] -> [* | s:int]
word uneven
    if 1 2 else 3 end 4
end
" write-scratch 2drop
    "ways.sl" "loops" stack-of
    out "loops [* | n:int] -> [* | s:int]
     10:5  0           [n:int 0:int]
     10:7  swap        [0:int n:int]
    10:12  for         [0:int]
    10:21  i           [0:int i:int]
    10:23  +           [any]
     11:5  2           [0:int|any 2:int]
     11:7  for         [0:int|any]
    11:16  j           [0:int|any j:int]
    11:18  +           [any]
     12:5  1           [0:int|any 1:int]
     12:7  3           [0:int|any 1:int 3:int]
     12:9  range       [0:int|any]
    12:20  k           [0:int|any k:int]
    12:22  0           [0:int|any k:int 0:int]
    12:24  loop-index  [0:int|any k:int index:int]
    12:35  *           [0:int|any any]
    12:37  +           [any]
     13:5  0           [0:int|any 0:int]
    13:13  dup         [0:int|any 0:int 0:int]
    13:17  LIMIT       [0:int|any 0:int 0:int LIMIT]
    13:23  <           [0:int|any 0:int bool]
    13:25  do          [0:int|any 0:int]
    13:28  1           [0:int|any 0:int 1:int]
    13:30  +           [0:int|any any]
    13:32  dup         [0:int|any any any]
    13:36  5           [0:int|any any any 5:int]
    13:38  ==          [0:int|any any bool]
    13:41  if          [0:int|any any]
     14:5  total!      [0:int|any]
    14:12  2           [0:int|any 2:int]
    14:14  *           [any]
" assert-str=
    "ways.sl" "names" stack-of
    out "names [* | n:int] -> [* | s:int]
     18:5  \"me\"  [n:int addr:ptr len:int]
    19:15  7     [7:int]
    19:17  drop  []
     20:9  name  [name.ptr name.len]
    20:14  puts  []
     21:9  n     [n:int]
    21:11  0     [n:int 0:int]
    21:13  <     [bool]
    21:15  if    []
    21:18  1     [1:int]
    21:20  neg   [any]
     22:9  n     [n:int]
    22:11  1     [n:int 1:int]
    22:13  -     [any]
    22:15  n!    []
    22:18  n     [n:int]
     24:5  3     [n:int 3:int]
     24:7  +     [any]
" assert-str=
    "ways.sl" "area" stack-of
    out "area [* | s:Shape] -> [* | n:int]
    29:29  r     [r]
    29:31  r     [r r]
    29:33  *     [any]
    30:29  w     [w]
    30:31  h     [w h]
    30:33  *     [any]
     32:5  2     [any 2:int]
     32:7  *     [any]
" assert-str=
    "ways.sl" "pick" stack-of
    out "pick [*, a:any | n:int] -> [* | s:int]
    37:20  1     [a:any 1:int]
    37:22  +     [any]
    38:18  9     [a:any n:int 9:int]
    38:20  >     [a:any bool]
    38:25  drop  []
    38:30  5     [5:int]
     41:5  dup   [any|5:int|a:any any|5:int|a:any]
     41:9  1     [any|5:int|a:any any|5:int|a:any 1:int]
    41:11  ==    [any|5:int|a:any bool]
    41:14  if    [any|5:int|a:any]
    41:17  6     [any|5:int|a:any 6:int]
    41:24  dup   [any|5:int|a:any any|5:int|a:any]
    41:28  2     [any|5:int|a:any any|5:int|a:any 2:int]
    41:30  ==    [any|5:int|a:any bool]
    41:33  if    [any|5:int|a:any]
    41:36  7     [any|5:int|a:any 7:int]
    41:43  1     [any|5:int|a:any 1:int]
    41:45  exit  [any|5:int|a:any]
     42:5  8     [any|5:int|a:any 6|7:int 8:int]
" assert-str=
    "ways.sl" "safe" stack-of
    out "safe [* | n:int] -> [* | s:int]
     46:9  3      [n:int 3:int]
    46:11  +      [any]
    46:19  2drop  []
    46:25  0      [0:int]
    46:31  1      [any|0:int 1:int]
    46:33  +      [any]
" assert-str=
    "ways.sl" "uneven" stack-of
    out "uneven [* | n:int] -> [* | s:int]
     50:5  if    []
     50:8  1     [1:int]
    50:10  2     [1:int 2:int]
    50:17  3     [3:int]
    50:23  4     [?]
" assert-str=
end

test "a match clause's name for the value: l2 stack and the tokens"
    "named.sl" "import stdlib.sl
import lang/match_name.sl
[* | n:int] -> [* | r:int]
word f
    match
        [30..37 c] => c 29 -
        [* n:int] when n 900 >= => n
        [_] => 3
    end
end
[* | s:str] -> [* | r:int]
word g match [\"a\" s] => s.len [_ s] => s puts 0 end end
" write-scratch 2drop
    "named.sl" "f" stack-of
    out "f [* | n:int] -> [* | r:int]
     6:23  c     [c]
     6:25  29    [c 29:int]
     6:28  -     [any]
     7:24  n     [n:int]
     7:26  900   [n:int 900:int]
     7:30  >=    [bool]
     7:36  n     [n:int]
     8:16  3     [3:int]
" assert-str=
    "named.sl" "g" stack-of
    out "g [* | s:str] -> [* | r:int]
    12:25  s.len  [s.len]
    12:40  s      [s.ptr s.len]
    12:42  puts   []
    12:47  0      [0:int]
" assert-str=
    begin-session
    "ws/named.sl" "word f\n    match [1 c] => c [_ d:int] => d c end\nend\n" write-scratch 2drop
    "named.sl" open-doc
    2 "textDocument/semanticTokens/full" "{\"textDocument\":" "named.sl" doc str_cat "}" str_cat request
    end-session
    # (c and d:int, and their uses, are locals: 11)
    2 result "{\"data\":[0,0,4,0,0,0,5,1,1,0,1,4,5,0,0,0,7,1,4,0,0,2,1,11,0,0,6,1,11,0,0,5,5,11,0,0,10,1,11,0,0,2,1,11,0,0,2,3,0,0,1,0,3,0,0]}" assert-str=
end

test "l2 stack in an and-if"
    "short.sl" "import stdlib.sl
import lang/short_circuit.sl
[* | p:ptr] -> [* | r:int]
word five?
    let p in
        p 0 != and-if p @ 5 == end if 7 else 8 end
    end
end
" write-scratch 2drop
    "short.sl" "five?" stack-of
    out "five? [* | p:ptr] -> [* | r:int]
      6:9  p     [p:ptr]
     6:11  0     [p:ptr 0:int]
     6:13  !=    [bool]
     6:23  p     [p:ptr]
     6:25  @     [any]
     6:27  5     [any 5:int]
     6:29  ==    [bool]
     6:36  if    []
     6:39  7     [7:int]
     6:46  8     [8:int]
" assert-str=
end

test "l2 stack at an is?"
    "is.sl" "import stdlib.sl
import lang/is.sl
[* | c:int] -> [* | yes:int]
word name?
    let c in c is? ['a'..'z' | '_' | 5] c + end
end
[*, a:ptr | n:int] -> [* | yes:int]
word on? is? [\"on\" | \"yes\"] end
" write-scratch 2drop
    "is.sl" "name?" stack-of
    out "name? [* | c:int] -> [* | yes:int]
     5:14  c     [c:int]
     5:16  is?   [flag:bool]
     5:41  c     [flag:bool c:int]
     5:43  +     [any]
" assert-str=
    "is.sl" "on?" stack-of
    out "8:10  is?   [flag:bool]" assert-contains
end

test "the words of a struct's fields, and a let name's: hover, definition and completion"
    begin-session
    "ws/fields.sl" "import stdlib.sl
struct Point field x i32 field y i32 end
struct Shape field pos Point field tags u32 16 field raw 3 field next Shape* end
cstruct Two cfield a struct Point cfield n unsigned int 4 end
word fields
    0 0 let p:Shape q in
        p.pos.x@ 2 p.tags@[] + q p.next!
        q Shape.pos.y@ Two.n.count + p.tags.size +
    end
end
" write-scratch 2drop
    "fields.sl" open-doc
    2 "textDocument/hover" "fields.sl" 6 12 at request
    3 "textDocument/hover" "fields.sl" 6 22 at request
    4 "textDocument/hover" "fields.sl" 7 14 at request
    5 "textDocument/hover" "fields.sl" 7 25 at request
    6 "textDocument/definition" "fields.sl" 6 12 at request
    7 "textDocument/completion" "fields.sl" 6 10 at request
    8 "textDocument/hover" "fields.sl" 7 39 at request
    end-session
    2 result 2dup "Shape.pos.x@ [* | Shape] -> [* | int]" assert-contains "stack after `p.pos.x@`: `[int]`" assert-contains
    3 result "Shape.tags@[] [*, Shape | index:int] -> [* | int]" assert-contains
    4 result "Shape.pos.y@ [* | Shape] -> [* | int]" assert-contains
    5 result "Two.n.count [*] -> [* | int]" assert-contains
    6 result "\"line\":2,\"character\":19" assert-contains
    7 result
    2dup "{\"label\":\"p.pos.x@\",\"kind\":5,\"detail\":\"Shape.pos.x@\"}" assert-contains
    2dup "{\"label\":\"p.tags![]\",\"kind\":5," assert-contains
    2dup "\"label\":\"Two.a.x@\"" assert-contains
    2dup "\"label\":\"Shape.pos.addr\"" assert-contains
    2dup "\"label\":\"Shape.[]\"" assert-contains
    2dup "\"label\":\"Shape.raw@\"" assert-not-contains
    2dup "\"label\":\"Shape.pos@\"" assert-not-contains
    2dup "\"label\":\"Shape.tags@\"" assert-not-contains
    2dup "\"label\":\"p.size\"" assert-not-contains
    "\"label\":\"q.pos.x@\"" assert-not-contains
    8 result "Shape.tags.size [*] -> [* | int]" assert-contains
end

test "the words of a struct that ends in an array of open length"
    begin-session
    "ws/open.sl" "import stdlib.sl
struct Row field a i32 end
struct Msg field n int field rows Row ... end
word main
    2 Msg.size_for alloc as Msg let m:Msg in 1 m.rows[] Row.a@ end
    drop 0
end
" write-scratch 2drop
    "open.sl" open-doc
    2 "textDocument/hover" "open.sl" 4 10 at request
    3 "textDocument/hover" "open.sl" 4 49 at request
    4 "textDocument/completion" "open.sl" 4 6 at request
    end-session
    2 result "Msg.size_for [* | count:int] -> [* | int]" assert-contains
    3 result "Msg.rows[] [*, Msg | index:int] -> [* | Row]" assert-contains
    4 result
    2dup "\"label\":\"Msg.rows.addr\"" assert-contains
    2dup "\"label\":\"Row.[]\"" assert-contains
    2dup "\"label\":\"Msg.[]\"" assert-not-contains
    2dup "\"label\":\"Msg.rows.count\"" assert-not-contains
    "\"label\":\"Msg.rows.size\"" assert-not-contains
end

test "a format's words: the comments of its fields, and where they are"
    begin-session
    "ws/fmt.sl" "import stdlib.sl
import format.sl
# A packet.
format Packet big
    # How many bytes follow.
    field size u16
    field body bytes size
end
word main
    0 0 Packet.parse let p:Packet in p.size@ p.body@ end
    0 as Packet Packet.size@
end
" write-scratch 2drop
    "fmt.sl" open-doc
    2 "textDocument/codeAction" "{\"textDocument\":" "fmt.sl" doc str_cat
    ",\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":0,\"character\":1}},\"context\":{\"diagnostics\":[]}}"
    str_cat request
    3 "textDocument/hover" "fmt.sl" 10 20 at request
    4 "textDocument/hover" "fmt.sl" 9 12 at request
    5 "textDocument/definition" "fmt.sl" 10 20 at request
    6 "textDocument/completion" "fmt.sl" 10 23 at request
    7 "textDocument/hover" "fmt.sl" 9 40 at request
    end-session
    3 result
    2dup "Packet.size@ [* | v:Packet] -> [* | size:int]" assert-contains
    2dup "\\n\\nHow many bytes follow.\\n\\n" assert-contains
    "made by `format` at fmt.sl:4" assert-contains
    4 result "Packet.free" assert-contains
    5 result "\"line\":3,\"character\":0" assert-contains
    6 result "\"label\":\"Packet.size!\"" assert-contains
    7 result "stack after `p.size@`: `[size:int]`" assert-contains
end
