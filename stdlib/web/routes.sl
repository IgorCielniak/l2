# web/routes - what a web application needs between web/server.sl and html.sl: which
# word answers which address, the values in an address, a form and a cookie
#
#   import web/routes.sl
#
#   routes site
#       GET  /                      home
#       GET  /{owner}/{repo}        show-repo
#       GET  /notes/{id:int}        show-note
#       POST /notes                 add-note
#       GET  /files/{path...}       show-file
#   end
#
#   [*, x:HttpExchange, owner:str | repo:str] -> [*]
#   word show-repo
#       let x:HttpExchange owner:str repo:str in
#           owner repo x resp_html repo-page        # a `page` of html.sl
#       end
#   end
#
#   s "127.0.0.1" 8080 &site http_listen            # an web/server.sl handler
#
# `routes NAME`, at the top level, makes the word NAME: [* | x:HttpExchange] -> [*].
# Each line is a method, a path and the word that answers.  A part of the path
# between two / is text, or a value: {name} is a text, decoded and not empty,
# {name:int} a number, {name:UserId} one of that type (`type UserId int`), and
# {name...}, at the end, all that is left.  The word gets
# the exchange and the values in their order.  Text goes before a number, a
# number before a text's value, whatever the order of the lines; two lines for the same
# addresses are an error while compiling.  A line may be a # comment.
#
# A GET line answers HEAD too.  An address with no line is a 404, one with lines for
# other methods a 405 that says which (and the answer to OPTIONS).  A
# request that changes something (not GET, HEAD or OPTIONS) and that a browser
# sends for a page of another site is a 403, so forms need no secret of their own.
#
# The addresses of this site in the program's pages (html.sl) are looked at while
# compiling: a link, form, picture or script that no line answers is a warning
# (`-W no-address-unanswered`).
#
#   resp_html      [* | x:HttpExchange] -> [* | sb:ptr]       where a page is written
#   req_param      [*, x:HttpExchange | name:str] -> [*, value:str | found:bool]
#   form_field     [*, x:HttpExchange | name:str] -> [*, value:str | found:bool]
#   req_cookie     [*, x:HttpExchange | name:str] -> [*, value:str | found:bool]
#   resp_cookie    [*, x:HttpExchange, name:str, value:str | seconds:int] -> [*]
#
# Their texts are good until the handler returns.

import ../stdlib.sl
import ../str.sl
import ../strbuf.sl
import server.sl
import http_head.sl
import html.sl
import ../lang/short_circuit.sl
import ../lang/is.sl
import ../lang/ct_store.sl

# ---- Texts of a request ------------------------------------------------------

# The text decoded: %XX is a byte, and + a blank when plus? says so; ok is 0
# when a % has no two hex digits, or a byte is 0.
[*, x:HttpExchange, s:str | plus?:bool] -> [*, s:str | ok:bool]
word _web_decoded
    let x:HttpExchange a n plus in
        a n '%' index_of_byte 0 < plus not a n '+' index_of_byte 0 < or and if a n 1 ret end
        x n 1 + req_alloc 0 0 let p i k in
            while i n < do
                a i + u8@ let c in
                    c '+' == plus and if ' ' c!
                    elif c '%' == if
                        i 2 + n >= if "" 0 ret end
                        a i 1 + + u8@ hex_digit_value a i 2 + + u8@ hex_digit_value let hi lo in
                            hi 0 < lo 0 < or if "" 0 ret end
                            hi 4 shl lo bor c!
                            c 0 == if "" 0 ret end
                        end
                        2 i+!
                    end
                    p k + c u8!
                end
                1 i+! 1 k+!
            end
            p k 1
        end
    end
end

# The value of the name among NAME=VALUE&... texts; a wrong one is a 400.
[*, x:HttpExchange, text:str | name:str] -> [*, value:str | found:bool]
word _web_value_of
    let x:HttpExchange a n name:str in
        begin
            n 0 <= if "" 0 ret end
            a n '&' index_of_byte dup 0 < if drop n end let end_ in
                a end_ '=' index_of_byte dup 0 < if drop end_ end let eq in
                    x a eq 1 _web_decoded not if 400 http_refuse end
                    name streq if
                        eq end_ == if "" 1 ret end
                        x a eq 1 + + end_ eq - 1 - 1 _web_decoded not if 400 http_refuse end
                        1 ret
                    end
                end
                end_ 1 + a+! end_ 1 + neg n+!
            end
        again
    end
end

# A value of the address's query: `?q=two+words`.
[*, x:HttpExchange | name:str] -> [*, value:str in x | found:bool]
word req_param let x:HttpExchange name:str in x x req_query name _web_value_of end end

# A value of the form that was sent, 415 when the body is something else.
[*, x:HttpExchange | name:str] -> [*, value:str in x | found:bool]
word form_field
    let x:HttpExchange name:str in
        x "Content-Type" req_field drop ';' _web_before trim "application/x-www-form-urlencoded" streq_ci not if 415 http_refuse end
        x x req_body name _web_value_of
    end
end

# The text up to that byte.
[*, s:str | c:int] -> [* | s:str]
word _web_before let a n c in a n c index_of_byte dup 0 < if drop n end a swap end end

# A cookie the browser sent.
[*, x:HttpExchange | name:str] -> [*, value:str in x | found:bool]
word req_cookie
    let x:HttpExchange name:str in
        x "Cookie" req_field drop let a n in
            begin
                n 0 <= if "" 0 ret end
                a n ';' _web_before trim let c cn in
                    c cn '=' index_of_byte let eq in
                        eq 0 > and-if c eq name streq end if c eq 1 + + cn eq - 1 - 1 ret end
                    end
                end
                a n ';' _web_before nip 1 + dup a+! neg n+!
            again
        end
    end
end

# Gives the browser a cookie for that many seconds (0: until it is closed, below 0:
# it is to forget it).  Scripts do not see it, requests from other sites'
# forms do not have it, and it is for https alone when this request was.
[*, x:HttpExchange, name:str, value:str | seconds:int] -> [*]
word resp_cookie
    let x:HttpExchange name:str value:str seconds in
        value.len 80 + strbuf_new let sb in
            defer sb strbuf_free end
            sb name strbuf_append "=" strbuf_append value strbuf_append "; Path=/; HttpOnly; SameSite=Lax" strbuf_append drop
            seconds if sb "; Max-Age=" strbuf_append seconds 0 max strbuf_append_int drop end
            x req_secure? if sb "; Secure" strbuf_append drop end
            value ';' index_of_byte 0 >= if EINVAL neg throw end
            x "Set-Cookie" sb strbuf_str resp_header
        end
    end
end

# The answer is a page: the buffer its text goes to.  The page may use nothing from
# other sites, no script or style written in it, and no other site can show it
# in a frame; a header of the same name set before stays with it.
[* | x:HttpExchange] -> [* | sb:ptr]
word resp_html
    let x:HttpExchange in
        x "text/html; charset=utf-8" resp_type
        x "Content-Security-Policy" "default-src 'self'; style-src-attr 'unsafe-inline'; object-src 'none'; base-uri 'none'; form-action 'self'; frame-ancestors 'none'" resp_header
        x "Referrer-Policy" "same-origin" resp_header
        x resp_buffer
    end
end

# ---- What routes calls -------------------------------------------------------

[*] -> [* | n:int]
inline word _WEB_PARTS 32 end

# A request's path in its parts.
struct WebPath
    field x HttpExchange*
    field n int                 # how many, _WEB_PARTS at most
    field starts ptr 32
    field lens int 32
    field end ptr               # the path's
    field method int            # its _web_method_bit
    field allowed int           # the bits of the lines its address has
end

# The methods a line can have, a bit each.
[*, method:ptr | len:int] -> [* | bit:int]
word _web_method_bit
    match
        ["GET" | "HEAD"] => 1 ["POST"] => 2 ["PUT"] => 4 ["PATCH"] => 8 ["DELETE"] => 16 [_] => 0
    end
end

# The request's path in parts.
[* | x:HttpExchange] -> [* | p:WebPath]
word _web_begin
    let x:HttpExchange in
        x req_method _web_method_bit x WebPath.size req_alloc let bit p:WebPath in
            x p.x! 0 p.n! bit p.method! 0 p.allowed!
            bit 1 != and-if x req_method "OPTIONS" streq not end and-if x req_foreign? end if 403 http_refuse end
            x req_path let a n in
                a n + p.end!
                # (`*`, of OPTIONS)
                n 0 == or-if a u8@ '/' != end if 404 http_refuse end
                1 a+! -1 n+!
                while p.n@ _WEB_PARTS < do
                    a n '/' index_of_byte let k in
                        p.n@ p.starts[] a ! p.n@ p.lens[] k 0 < if n else k end !
                        1 p.n+!
                        k 0 < if break end
                        k 1 + a+! k 1 + neg n+!
                    end
                end
            end
            p
        end
    end
end

# That part, as it was sent.
[*, p:WebPath | i:int] -> [* | s:str]
inline word _web_text let p:WebPath i in i p.starts@[] i p.lens@[] end end

# The place of that part among as many as the mask has: what its last 24 bytes are, for routes that
# have many texts there.  (__wb-place is the same while compiling.)
[*, p:WebPath, i:int | mask:int] -> [* | k:int]
word _web_place
    0 let p:WebPath i mask k in
        i p.starts@[] i p.lens@[] let a n in
            n 24 max 24 - n range j in k 33 * a j + u8@ + 0xffffff band k! end
        end
        k mask band
    end
end

[*, p:WebPath | i:int] -> [* | bool]
word _web_any? let p:WebPath i in i p.lens@[] 0 > end end

# The number in that part: 1 to 18 digits, no zero before others.
[*, p:WebPath | i:int] -> [* | bool]
word _web_int?
    let p:WebPath i in
        i p.starts@[] i p.lens@[] let a n in
            n 1 < n 18 > or if 0 ret end
            a u8@ '0' == n 1 > and if 0 ret end
            n for j in a j + u8@ is_digit? not if 0 ret end end
            1
        end
    end
end

[*, p:WebPath | i:int] -> [* | n:int]
word _web_int
    let p:WebPath i in
        0 i p.lens@[] for j in 10 * i p.starts@[] j + u8@ '0' - + end
    end
end

# The value in that part, and all from it on.
[*, p:WebPath | i:int] -> [* | s:str]
word _web_str
    let p:WebPath i in
        p.x@ i p.starts@[] i p.lens@[] 0 _web_decoded not if 400 http_refuse end
    end
end

[*, p:WebPath | i:int] -> [* | s:str]
word _web_rest
    let p:WebPath i in
        i p.starts@[] let a in p.x@ a p.end@ a - 0 _web_decoded not if 400 http_refuse end end
    end
end

# The address is a line's: whether its method is too.
[*, p:WebPath | bit:int] -> [* | bool]
word _web_method?
    let p:WebPath bit in p.allowed@ bit bor p.allowed! p.method@ bit == end
end

# No line answered.
[* | p:WebPath] -> [*]
word _web_none
    let p:WebPath in
        p.allowed@ 0 == if 404 http_refuse end
        64 strbuf_new let sb in
            defer sb strbuf_free end
            p.allowed@ let m in
                sb m 1 band if "GET, HEAD, " else "" end strbuf_append m 2 band if "POST, " else "" end strbuf_append
                m 4 band if "PUT, " else "" end strbuf_append m 8 band if "PATCH, " else "" end strbuf_append
                m 16 band if "DELETE, " else "" end strbuf_append "OPTIONS" strbuf_append drop
            end
            p.x@ let x:HttpExchange in
                x req_method "OPTIONS" streq if x 204 resp_status x "Allow" sb strbuf_str resp_header ret end
                x 405 resp_status x "Allow" sb strbuf_str resp_header
                x "405 Method Not Allowed\n" resp_write
            end
        end
    end
end

# ---- routes --------------------------------------------------------------------
#
# A line read is a map: tok (its method's token), method, bit, handler (a
# token) and parts, a list of maps: kind (0 a text, 1 a number, 2 a text's
# value, 3 the rest), text and tok.

[*, msg:any | tok:any] -> [*]
word __wb-fail
    let msg tok in
        "error" "routes-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

[*, map:any | key:any] -> [* | value:any]
word __wb-get map-get drop end
compile-only

# The strings from the nil on, joined.
[*, nil:any, parts ... | last:any] -> [* | text:any]
word __wb-join
    begin
        swap dup nil? if drop break end
        swap string-append
    again
end
compile-only

# The tokens as lines, each a list of its words, a word a list of the tokens that
# touch: maps with text or value, and tok.
[* | toks:any] -> [* | lines:any]
word __wb-lines
    list-new nil nil 0 0 0 let toks lines line w k row col in
        while k toks list-length < do
            toks k list-get let t in
                t token-line row == not if
                    list-new line! lines line list-append drop
                    t token-line row! -1 col!
                end
                t token-column col == not if list-new w! line w list-append drop end
                t token-lexeme "{" string-equal? if
                    k 2 + toks list-length < and-if toks k 2 + list-get token-lexeme "}" string-equal? end not if
                        "a value is {name}, {name:int} or {name...}" t __wb-fail
                    end
                    toks k 1 + list-get let v in w map-new "value" v token-lexeme map-set "tok" v map-set list-append drop end
                    2 k+!
                    toks k list-get token-column 1 + col!
                else
                    w map-new "text" t token-lexeme map-set "tok" t map-set list-append drop
                    t token-column t token-lexeme string-length + col!
                end
                1 k+!
            end
        end
        lines
    end
end
compile-only

# What the text of a path has; browsers send all else as %XX.
[*, text:any | tok:any] -> [*]
word __wb-text-ok
    let s tok in
        s string-length for i in
            "/abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~!$&()*+,;=:@" s i i 1 + string-slice string-contains? not if
                nil "a path does not have " s i i 1 + string-slice " in it" __wb-join tok __wb-fail
            end
        end
    end
end
compile-only

# int or str when the type is one of them or made of it (`type UserId int`), else "".
[* | type:any] -> [* | base:any]
word _web-base
    let type in
        begin
            type nil? if "" ret end
            type "int" string-equal? type "str" string-equal? or if type ret end
            type ct-kind-info let info in
                info nil? if "" ret end
                info "base" map-get not if drop nil end let base in
                    base nil? or-if base type string-equal? end if "" ret end
                    base type!
                end
            end
        again
    end
end
compile-only

# A value's piece as a part of a path.
[* | piece:any] -> [* | part:any]
word __wb-value
    let piece in
        piece "value" __wb-get piece "tok" __wb-get let v tok in
            v "..." string-ends-with? if 3 v 0 -3 string-slice "str"
            else
                v ":" string-split let ps in
                    ps list-length 2 > if "a value is {name}, {name:int} or {name...}" tok __wb-fail end
                    ps list-length 1 == if "str" else ps 1 list-get end let type in
                        type _web-base let base in
                            base "" string-equal? if nil "'" type "' is no type of numbers or texts" __wb-join tok __wb-fail end
                            base "int" string-equal? if 1 else 2 end ps 0 list-get type
                        end
                    end
                end
            end
            let kind name type in
                name "" string-equal? if "a value is {name}, {name:int} or {name...}" tok __wb-fail end
                map-new "kind" kind map-set "text" name map-set "type" type map-set "tok" tok map-set
            end
        end
    end
end
compile-only

# The parts of a path.
[* | w:any] -> [* | parts:any]
word __wb-path
    list-new "" 0 let w parts text value in
        w 0 list-get let first in
            first "text" map-has? and-if first "text" __wb-get "/" string-starts-with? end not if "a path starts with /" first "tok" __wb-get __wb-fail end
        end
        w list-length for i in
            w i list-get let piece in
                piece "tok" __wb-get let tok in
                    piece "text" map-has? if
                        piece "text" __wb-get tok __wb-text-ok
                        piece "text" __wb-get "/" string-split let ps in
                            ps list-length for j in
                                j 0 > if
                                    # (the one before is whole; the first is before the path's /)
                                    value not if parts map-new "kind" 0 map-set "text" text map-set "tok" tok map-set list-append drop end
                                    "" text! 0 value!
                                end
                                ps j list-get let s in
                                    s "" string-equal? not if
                                        value if "a value is all there is between two /" tok __wb-fail end
                                        text s string-append text!
                                    end
                                end
                            end
                        end
                    else
                        value text "" string-equal? not or if "a value is all there is between two /" tok __wb-fail end
                        parts piece __wb-value list-append drop 1 value!
                    end
                end
            end
        end
        value not if parts map-new "kind" 0 map-set "text" text map-set "tok" w list-last "tok" __wb-get map-set list-append drop end
        # (what is before the first /)
        parts list-pop-front 2drop drop
        parts list-length 16 > if "a path has 16 parts at most" w 0 list-get "tok" __wb-get __wb-fail end
        parts list-length for i in
            parts i list-get let p in
                i parts list-length 1 - < if
                    p "kind" __wb-get 3 == if "{name...} is the end of a path" p "tok" __wb-get __wb-fail end
                    p "kind" __wb-get 0 == and-if p "text" __wb-get "" string-equal? end if "nothing stands between two / of this path" p "tok" __wb-get __wb-fail end
                end
            end
        end
        parts
    end
end
compile-only

[* | line:any] -> [* | route:any]
word __wb-route
    let line in
        line 0 list-get 0 list-get "tok" __wb-get let at in
            line list-length 3 != if "a line is a method, a path and a word: GET /notes/{id:int} show-note" at __wb-fail end
            line 0 list-get 0 list-get dup "text" map-has? if "text" __wb-get else drop "{" end let method in
                "GET POST PUT PATCH DELETE" " " string-split method list-find not if drop "a line starts with GET, POST, PUT, PATCH or DELETE" at __wb-fail end
                let k in
                    line 2 list-get let h in
                        h list-length 1 == and-if h 0 list-get "text" map-has? end not if "a line ends in the word that answers" at __wb-fail end
                        map-new "tok" at map-set "method" method map-set "bit" 1 k shl map-set
                        "handler" h 0 list-get "tok" __wb-get map-set "parts" line 1 list-get __wb-path map-set
                    end
                end
            end
        end
    end
end
compile-only

# Which line is asked first: below 0 a, above b; 0: they are for the same addresses.
[*, a:any | b:any] -> [* | order:int]
word __wb-order
    "parts" __wb-get swap "parts" __wb-get let b a in
        a list-length b list-length min for i in
            a i list-get b i list-get let p q in
                p "kind" __wb-get q "kind" __wb-get - dup if ret end drop
                p "kind" __wb-get 0 == and-if p "text" __wb-get q "text" __wb-get string-equal? not end if
                    # (other texts: no address is both's)
                    1 ret
                end
            end
        end
        a list-length b list-length -
    end
end
compile-only

# The route put among the others, before those it goes before.
[*, routes:any | r:any] -> [*]
word __wb-add
    let routes r in
        routes list-length let n in
            n let at in
                n for i in
                    routes i list-get let q in
                        r q __wb-order let o in
                            o 0 == and-if r "method" __wb-get q "method" __wb-get string-equal? end if
                                nil "line " q "tok" __wb-get token-line int>string " has these addresses already" __wb-join r "tok" __wb-get __wb-fail
                            end
                            o 0 < at n == and if i at! end
                        end
                    end
                end
                routes at r list-insert drop
            end
        end
    end
end
compile-only

[*, out:any, tok:any | words:any] -> [*]
word __wb-words
    " " string-split let out tok ws in
        ws list-length for i in out tok ws i list-get token-with-lexeme list-append drop end
    end
end
compile-only

# The code that calls the route's word, when the request's method is the route's too.
[*, out:any | r:any] -> [*]
word __wb-call
    let out r in
        r "parts" __wb-get r "handler" __wb-get let parts h in
            out h nil "_web_p " r "bit" __wb-get int>string " _web_method? if _web_x" __wb-join __wb-words
            parts list-length for i in
                parts i list-get "kind" __wb-get let kind in
                    kind 0 > if
                        out h nil "_web_p " i int>string kind 1 == if " _web_int" elif kind 2 == if " _web_str" else " _web_rest" end
                        parts i list-get "type" __wb-get let type in
                            type "int" string-equal? type "str" string-equal? or if "" else " as " type string-append end
                        end __wb-join __wb-words
                    end
                end
            end
            out h list-append drop
            out h "ret end" __wb-words
        end
    end
end
compile-only

# The routes whose part i is of the kind.
[*, routes:any, i:int | kind:int] -> [* | routes:any]
word __wb-of-kind
    list-new let routes i kind some in
        routes list-length for k in
            routes k list-get "parts" __wb-get let parts in
                i parts list-length < and-if parts i list-get "kind" __wb-get kind == end if some routes k list-get list-append drop end
            end
        end
        some
    end
end
compile-only

# The routes whose part i is that text, or is not.
[*, routes:any, i:int, text:any | is?:bool] -> [* | routes:any]
word __wb-of-text
    list-new let routes i text is some in
        routes list-length for k in
            routes k list-get "parts" __wb-get i list-get "text" __wb-get text string-equal? is == if some routes k list-get list-append drop end
        end
        some
    end
end
compile-only

# _web_place for that text.
[*, text:any | mask:int] -> [* | k:int]
word __wb-place
    over "." source-cursor-new 0 let text mask c k in
        text string-length let n in
            n for j in c source-cursor-read nip let ch in j n 24 - >= if k 33 * ch + 0xffffff band k! end end end
        end
        k mask band
    end
end
compile-only

# The code that finds the one of the texts that part i is, for routes that all have one there.
[*, out:any, routes:any | i:int] -> [*]
word __wb-texts
    over 0 list-get "handler" __wb-get over int>string let out texts i h at in
        out h nil "_web_p " at " _web_text match" __wb-join __wb-words
        while texts list-empty? not do
            texts 0 list-get "parts" __wb-get i list-get "text" __wb-get let text in
                out h nil "[ \"" text "\" ] =>" __wb-join __wb-words
                out texts i text 1 __wb-of-text i 1 + __wb-code
                texts i text 0 __wb-of-text texts!
            end
        end
        out h "[ _ ] => end" __wb-words
    end
end
compile-only

# The routes whose part i is a text of that place, or of another.
[*, routes:any, i:int, mask:int, place:int | is?:bool] -> [* | routes:any]
word __wb-of-place
    list-new let routes i mask place is some in
        routes list-length for k in
            routes k list-get "parts" __wb-get i list-get "text" __wb-get mask __wb-place place == is == if some routes k list-get list-append drop end
        end
        some
    end
end
compile-only

# The code that looks which of the routes the request is for; they have their first i parts in
# common, and those fit.  A part is looked at once for all routes that go on with it, so that one
# of hundreds is found soon.
[*, out:any, routes:any | i:int] -> [*]
word __wb-code
    over 0 list-get "handler" __wb-get over int>string list-new let out routes i h at longer in
        # those that end here
        routes list-length for k in
            routes k list-get let r in r "parts" __wb-get list-length i > if longer r list-append drop end end
        end
        longer list-length routes list-length < if
            out h nil "_web_p WebPath.n@ " at " == if" __wb-join __wb-words
            routes list-length for k in
                routes k list-get let r in r "parts" __wb-get list-length i == if out r __wb-call end end
            end
            out h "end" __wb-words
        end
        longer list-empty? if ret end
        out h nil "_web_p WebPath.n@ " at " > if" __wb-join __wb-words
        # texts before numbers, these before a text's value, and that before all the rest
        longer i 0 __wb-of-kind let texts in
            texts list-empty? not if
                # (among many the text's place says first which few it can be)
                texts list-length 8 <= if out texts i __wb-texts else
                    8 while dup texts list-length < do 2 * end 1 - let mask in
                        out h nil "_web_p " at " " mask int>string " _web_place match" __wb-join __wb-words
                        while texts list-empty? not do
                            texts 0 list-get "parts" __wb-get i list-get "text" __wb-get mask __wb-place let place in
                                out h nil "[ " place int>string " ] =>" __wb-join __wb-words
                                out texts i mask place 1 __wb-of-place i __wb-texts
                                texts i mask place 0 __wb-of-place texts!
                            end
                        end
                        out h "[ _ ] => end" __wb-words
                    end
                end
            end
        end
        1 3 range kind in
            longer i kind __wb-of-kind let some in
                some list-empty? not if
                    out h nil "_web_p " at kind 1 == if " _web_int? if" else " _web_any? if" end __wb-join __wb-words
                    out some i 1 + __wb-code
                    out h "end" __wb-words
                end
            end
        end
        longer i 3 __wb-of-kind let some in some list-length for k in out some k list-get __wb-call end end
        out h "end" __wb-words
    end
end
compile-only

# What an effect takes: a list of types.
[* | effect:any] -> [* | types:any]
word _web-takes
    list-new let e types in
        e "]" string-split 0 list-get "[" "" string-replace "|" "," string-replace "," string-split let parts in
            parts list-length for i in
                parts i list-get string-strip let p in
                    p "" string-equal? p "*" string-equal? or not if
                        # (a name and own or tmp before the type)
                        p ":" string-split list-last " " string-split list-last types swap list-append drop
                    end
                end
            end
        end
        types
    end
end
compile-only

# Whether a word that takes the one type can be given the other.
[*, takes:any | given:any] -> [* | bool]
word __wb-is?
    let takes given in takes given string-equal? takes "any" string-equal? or takes given _web-base string-equal? or end
end
compile-only

# ---- Addresses in pages --------------------------------------------------------

# Whether what is written between two / of a page's address can be that part of a line's.
[*, given:any | part:any] -> [* | bool]
word __wb-fits?
    let given part in
        part "kind" __wb-get let kind in
            kind 0 == if given part "text" __wb-get string-equal?
            elif kind 1 == if given try-string>int nip
            else given "" string-equal? not end
        end
    end
end
compile-only

# The lines as a tree, part by part, so that lines that begin alike are looked at once: a
# node has the lines that end at it ("ends"), those that take all the rest there ("rest")
# and the nodes after it ("next": a map, by what the part has to be, to its part and node).
[*] -> [* | node:any]
word __wb-node map-new "ends" list-new map-set "rest" list-new map-set "next" map-new map-set end
compile-only

[* | lines:any] -> [* | node:any]
word __wb-tree
    __wb-node let lines top in
        lines list-length for i in
            lines i list-get let line in
                top line "parts" __wb-get let node parts in
                    0 let open in
                        parts list-length for j in
                            parts j list-get let part in
                                part "kind" __wb-get 3 == if node "rest" __wb-get line list-append drop 1 open! break end
                                part "kind" __wb-get 0 == if "=" part "text" __wb-get string-append else part "kind" __wb-get int>string end let key in
                                    node "next" __wb-get let next in
                                        next key map-has? not if next key map-new "part" part map-set "node" __wb-node map-set map-set drop end
                                        next key __wb-get "node" __wb-get node!
                                    end
                                end
                            end
                        end
                        open not if node "ends" __wb-get line list-append drop end
                    end
                end
            end
        end
        top
    end
end
compile-only

# Whether one of the lines answers the method ("": whatever it is); the others' methods are
# put into others.
[*, lines:any, method:any | others:any] -> [* | bool]
word __wb-answers?
    let lines method others in
        lines list-length for i in
            lines i list-get "method" __wb-get let m in
                method "" string-equal? m method string-equal? or if 1 ret end
                others m list-append drop
            end
        end
        0
    end
end
compile-only

# Whether a line answers an address, from its part i on.  A value ({}) may be more than one
# part.
[*, given:any, i:int, node:any, method:any | others:any] -> [* | bool]
word __wb-reached?
    let given i node method others in
        i given list-length == if node "ends" __wb-get method others __wb-answers? ret end
        given i list-get node "next" __wb-get let text next in
            text "{}" string-contains? let open in
                # (a text that is one of the parts as it stands)
                open not if
                    next "=" text string-append map-get if
                        given i 1 + rot "node" __wb-get method others __wb-reached? if 1 ret end
                    else drop end
                end
                next map-keys let keys in
                    keys list-length for k in
                        next keys k list-get __wb-get let way in
                            way "part" __wb-get let part in
                                open or-if part "kind" __wb-get 0 > and-if text part __wb-fits? end end if
                                    given i 1 + way "node" __wb-get method others __wb-reached? if 1 ret end
                                    open and-if given i way "node" __wb-get method others __wb-reached? end if 1 ret end
                                end
                            end
                        end
                    end
                end
            end
        end
        node "rest" __wb-get method others __wb-answers?
    end
end
compile-only

# The text up to the first of the bytes a and b.
[*, text:any, a:any | b:any] -> [* | text:any]
word __wb-until let text a b in text a string-split 0 list-get b string-split 0 list-get end end
compile-only

# Tells of an address on this site that no line answers (method "": whatever it is).
[*, tree:any, val:any | method:any] -> [*]
word __wb-address
    let tree val method in
        val "text" __wb-get "?" "#" __wb-until let at in
            at "/" string-starts-with? not at "//" string-starts-with? or if ret end
            at "/" string-split let given in
                given list-pop-front 2drop drop
                list-new "" let found others in
                    given 0 tree method found __wb-reached? if ret end
                    found list-length for i in
                        found i list-get let m in
                            " " others string-append " " string-append " " m string-append " " string-append string-contains? not if
                                others " " m string-append string-append others!
                            end
                        end
                    end
                    "warning" "address-unanswered" "ct_diagnostic" nil
                    nil "no line of routes answers " method "" string-equal? if "" else method " " string-append end at
                    others "" string-equal? if "" else nil " (only" others ")" __wb-join end __wb-join
                    val "tok" __wb-get token-origin list-new diagnostic-new ct-diagnostic-warning
                end
            end
        end
    end
end
compile-only

# The links, forms and files of the program's pages: each needs a line.
[* | lines:any] -> [*]
word __wb-addresses
    __wb-tree _html-tags let tree tags in
        tags list-length for i in
            tags i list-get dup "tag" __wb-get swap "vals" __wb-get let tag vals in
                vals "href" map-get if tree swap "GET" __wb-address else drop end
                vals "src" map-get if tree swap "GET" __wb-address else drop end
                vals "formaction" map-get if tree swap "" __wb-address else drop end
                vals "action" map-get if
                    vals "method" map-get if "text" __wb-get string-upper else drop "GET" end let val method in
                        tree val method "{}" string-contains? if "" else method end __wb-address
                    end
                else drop end
            end
        end
    end
end
compile-only

# Whether the lines' words take what their lines give them.
[*] -> [*]
word _routes-check
    "web-routes" list-new ct-store-get-or "web-routes" list-new ct-store-set let all in
        all list-empty? if ret end
        all __wb-addresses
        all list-length for i in
            all i list-get let r in
                r "handler" __wb-get r "parts" __wb-get list-new "HttpExchange" list-append let h parts want in
                    parts list-length for j in
                        parts j list-get "kind" __wb-get let kind in
                            kind 0 > if want parts j list-get "type" __wb-get list-append drop end
                        end
                    end
                    h token-lexeme ct-def-kinds let e in
                        e nil? not if
                            e _web-takes let takes in
                                takes list-length want list-length == let ok in
                                    ok if want list-length for j in takes j list-get want j list-get __wb-is? not if 0 ok! end end end
                                    ok not e "-> [*]" string-ends-with? not or if
                                        nil "'" h token-lexeme "' is " e ", but this line needs one that is [*" want list-length for j in j 1 + want list-length == if " | " else ", " end want j list-get end "] -> [*]" __wb-join h __wb-fail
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
immediate
compile-only

# routes NAME LINES end: see the top.
[*] -> [*]
word routes
    ct-parser-current let at in
        ct-parser-definition nil? not if "routes stands at the top level" at __wb-fail end
        ct-parser-consume list-new let name toks in
            begin
                ct-parser-eof? if "these routes have no end" name __wb-fail end
                ct-parser-consume let t in
                    t token-lexeme "end" string-equal? if break end
                    toks t list-append drop
                end
            again
            toks __wb-lines list-new list-new let lines all out in
                lines list-length for i in all lines i list-get __wb-route __wb-add end
                out name nil "word " name token-lexeme " let _web_x:HttpExchange in _web_x _web_begin let _web_p:WebPath in" __wb-join __wb-words
                all list-empty? not if out all 0 __wb-code end
                out name "_web_p _web_none end end end" __wb-words
                name token-lexeme "[* | x:HttpExchange] -> [*]" ct-def-set-kinds drop
                out ct-parser-inject
                # (the words may stand below: they are looked at when all is read)
                "web-routes" list-new ct-store-get-or let waiting in
                    all list-length for i in waiting all i list-get list-append drop end
                    "web-routes" waiting ct-store-set
                end
                `_routes-check` syntax>list ct-parser-inject-end
            end
        end
    end
end
immediate
compile-only

[*] -> [*]
word __wb-forms-on
    "routes NAME end" ct-parser-register-definition-form
    "routes" ct-parser-register-block-opener
end
compile-only
compile-time __wb-forms-on
