# web/live_pages - pages that change in place: links and forms without a new page, parts of a
# page answered alone, and pages that follow what changes on the server
#
#   import web/live_pages.sl
#
#   page layout(title:str)
#       <!doctype html>
#       <html lang="en">
#           <head><meta charset="utf-8"><title>{title}</title>{live-script}</head>
#           <body><main>{content}</main></body>
#       </html>
#   end
#
#   routes site
#       GET /          home
#       GET /live.js   live-js          # the script {live-script} names
#       GET /live      live-events      # what it hears of changes by
#   end
#
# All of it is HTML of html.sl and words of web/routes.sl, on the server.  The script makes
# what is there better: a page has to work without it, as links and forms do, and then
# it does for a browser that runs no scripts too.  Each of these is there to be used or not.
#
# ---- 1. Links and forms
#
# With {live-script} in a page, its links to this site and its forms no longer load a
# page: the new one is fetched and what is different is changed in the one shown.  The
# focus, what is typed, opened and scrolled stays when the page is the same one.
#
#   data-plain          on an element: the links and forms in it work as without the script
#   data-key="{ID}"     on what a list repeats: it is moved, not made again (an id does too)
#   data-keep           what is in the element is not touched: it is a script's
#   data-ask="Delete?"  on a form or a button: it is asked before it is sent
#   data-copy="ID"      on a button: copies the text of the element with that id
#   aria-keyshortcuts="n"   on a link, a button or a field: the key goes there (of
#                         two with the same key to the one that stands last)
#   data-walk             on a list: j and k go from the link of one of its entries to
#                         the next one's.  ? shows which keys the page has, in a
#                         <dialog class="keys">
#
# <html> has data-scripts then, so a style can hide what needs it:
#   html:not([data-scripts]) [data-copy] { display: none; }
#
# ---- 2. Parts
#
#   <form action="/" data-live="found" data-when="input">
#       <input name="q" value="{search}">
#   </form>
#   <ul id="found"> ... </ul>
#
#   data-live="ID"      on a link or a form: of the page that it answers, only the element
#                       with that id is taken over
#   data-when="input"   the form is sent as it is typed in; "change": when a field is left
#
# The word that answers need not know of it.  It can leave out the rest of the page:
#
#   x "found" live_part? if found x resp_html found-list else found x resp_html home-page end
#
# ---- 3. What changes
#
#   <ul id="found" data-on="repos">         on an element with an id: when "repos" changes,
#                                           it is fetched again (several names: blanks between)
#   "repos" live_changed                    where they change
#
# Every browser that shows such an element, and is looked at, gets the new one: the page is
# asked for again, as its reader would, so nobody sees more than what they may.  A name says
# only that something changed; live_may says who may hear even that.
# With web/workers.sl all processes are told.
#
#   live_changed    [* | name:str] -> [*]
#   live_part?      [*, x:HttpExchange | id:str] -> [* | bool]
#   live_at!        [* | path:str] -> [*]          "/-" live_at!: the two addresses are /-/live.js and /-/live
#   live_may!       [* | may:ptr(HttpExchange ptr int -> bool)] -> [*]
#
# ---- A script of your own
#
# A page may have one, in a file: <script src="/my.js" defer></script>.  In it
#   live.on("canvas.chart", (e) => ...)     runs for each such element, now and when one comes
#   live.go("/notes")                       a link's work
#   live.refresh("found")                   an element fetched again; live.refresh() the page
# and the document gets the events live:changed, and live:failed when a form was not sent.
#
# While compiling, a data-live="ID" that no page of the program has an element for is an
# error, and so is a data-on without an id.

import ../stdlib.sl
import ../str.sl
import ../strbuf.sl
import ../dyn_arr.sl
import ../hma.sl
import ../hash.sl
import ../time.sl
import ../lang/quot.sl
import server.sl
import files.sl
import html.sl
import routes.sl
import ../lang/ct_store.sl
import ../lang/short_circuit.sl

embed __LIVE_JS "live_pages.js"

const __LIVE_KEPT 512       # how many changes are remembered, for who missed them
const __LIVE_NAMES 64       # the most names a page can wait for
const __LIVE_QUIET_MS 25000 # after which something is sent, so that nobody cuts the line

# One browser that listens.
struct __Listener
    field x HttpExchange*
    field names str         # between blanks: " repos notes "
    field out ptr           # a strbuf: what it is to be sent
    field all bool          # "*" is in it: everything is fetched again
    field place int         # in the lists below
end

struct __Rights
    field may ptr(HttpExchange ptr int -> bool)
end

struct __Change
    field name str
    field at int            # monotonic ms
end

global __live_listeners:List(__Listener)
global __live_marks         # a list as long: the bits of each one's names (__live_bits)
global __live_changes:__Change  # the last changes, a ring
global __live_changes_n         # how many there were
global __live_since             # what changed before this is not known (monotonic ms; 0: not begun)
global __live_rights:__Rights   # live_may!'s
global __live_version
global __live_at                # what comes before /live.js and /live (NUL-terminated, 0: nothing)

[*] -> [* | ms:int]
word __live_now monotonic_ns 1000000 / end

# What comes before the addresses of live-js and live-events in `routes`: for a site whose
# /live is something else.
[* | path:str] -> [*]
word live_at! str_copy drop __live_at! end

[*] -> [* | path:str]
word _live_at_text __live_at @ if __live_at @ as ptr dup strlen else "" end end

# The word that says whether a browser may hear of changes of that name.
[* | may:ptr(HttpExchange ptr int -> bool)] -> [*]
word live_may!
    __Rights.size halloc as __Rights let may r:__Rights in may r.may! r __live_rights! end
end

[*] -> [*]
word __live_begin
    __live_since @ if ret end
    __live_now __live_since!
    16 da_new __live_listeners! 16 da_new __live_marks!
    __LIVE_KEPT __Change.size * halloc let all in
        all __LIVE_KEPT __Change.size * memzero
        all __live_changes!
    end
    http_server &__live_told HttpServer.told!
end

# ---- Changes -----------------------------------------------------------------

[*, l:__Listener, name:str | at:int] -> [*]
word __live_say
    let l:__Listener name:str at in
        l.all@ if ret end
        name "*" streq if 1 l.all! end
        l.out@ "id: " strbuf_append at strbuf_append_int "\ndata: " strbuf_append name strbuf_append "\n\n" strbuf_append drop
    end
end

# Two bits of 64 for a name, by which most of who does not wait for it is passed over.
[* | name:str] -> [* | bits:int]
word __live_bits crc32 let h in 1 h 63 band shl 1 h 6 shr 63 band shl bor end end

# Whether it waits for that name.
[*, l:__Listener | name:str] -> [* | bool]
word __live_waits?
    let l:__Listener name:str in
        l.names@ let all:str in
            begin
                all name index_of let i in
                    i 0 < if 0 ret end
                    all.ptr i + 1 - u8@ ' ' == all.ptr i + name.len + u8@ ' ' == and if 1 ret end
                    all.ptr i + 1 + all.len i - 1 - all!
                end
            again
        end
    end
end

# "AT NAME", from this process or another: noted, and said to those who wait for it.
[*, text:ptr | n:int] -> [*]
word __live_told
    ' ' str_cut drop let at:str name:str in
        at parse_int drop let ms in
            __live_changes@ __live_changes_n @ __LIVE_KEPT % __Change.size * + as __Change let c:__Change in
                # (what is thrown away is not known any more)
                c.at@ if c.at@ __live_since! c.name@ str_free end
                name str_copy c.name! ms c.at!
            end
            1 __live_changes_n+!
            # (a name with a blank may be two of somebody's)
            name ' ' index_of_byte 0 >= if 0 else name __live_bits end
            __live_marks@ let bits marks in
                marks da_len for i in
                    marks i da_get bits band bits == if
                        __live_listeners@ i da_get let l in
                            l name __live_waits? if l name ms __live_say l.x@ http_wake end
                        end
                    end
                end
            end
        end
    end
end

# What the name stands for has changed: every page that shows an element with
# data-on="NAME" fetches it again.  Called by the server's handlers and tasks; in
# a program that has no server (a tool that writes to the same database) nothing
# happens.
[* | name:str] -> [*]
word live_changed
    http_server 0 == if 2drop ret end
    __live_begin
    let name:str in
        name.len 40 + strbuf_new let sb in
            defer sb strbuf_free end
            sb __live_now strbuf_append_int ' ' strbuf_append_char name strbuf_append strbuf_str http_tell
        end
    end
end

# Says what of its names changed after that time.
[*, l:__Listener | since:int] -> [*]
word __live_catch_up
    let l:__Listener since in
        since __live_since @ < if l "*" __live_now __live_say ret end
        __live_changes_n @ let n in
            n __LIVE_KEPT min let k in k for i in
                # (the oldest first)
                __live_changes@ n k - i + __LIVE_KEPT % __Change.size * + as __Change let c:__Change in
                    # (in the same millisecond: rather once too often)
                    c.at@ since >= and-if l c.name@ __live_waits? end if l c.name@ c.at@ __live_say end
                end
            end end
        end
    end
end

# ---- Who listens -------------------------------------------------------------

[* | l:__Listener] -> [*]
word __live_come
    let l:__Listener in
        0 l.names@ let bits names:str in
            while names.len do
                names ' ' str_cut drop names! let name:str in name.len if name __live_bits bits bor bits! end end
            end
            __live_marks@ bits da_push __live_marks!
        end
        __live_listeners@ da_len l.place!
        __live_listeners@ l da_push __live_listeners!
    end
end

[* | l:__Listener] -> [*]
word __live_leave
    let l:__Listener in
        # (the last one takes its place)
        __live_listeners@ da_pop swap drop __live_marks@ da_pop swap drop let last:__Listener bits in
            last l != if
                __live_listeners@ l.place@ last da_set_at
                __live_marks@ l.place@ bits da_set_at
                l.place@ last.place!
            end
        end
        l.names@ str_free l.out@ strbuf_free l hfree
    end
end

[*, x:HttpExchange | name:str] -> [* | bool]
word __live_allowed?
    __live_rights@ let r in r if r.may@ call else 2drop drop 1 end end
end

# The names asked for that may be heard, between blanks.
[*, x:HttpExchange | asked:str] -> [* | own names:str]
word __live_names
    dup 2 + strbuf_new ' ' strbuf_append_char 0 let x:HttpExchange asked:str sb n in
        while asked.len 0 > do
            asked ' ' str_cut drop asked! let name:str in
                name.len 0 == if continue end
                1 n+! n __LIVE_NAMES > if sb strbuf_free 400 http_refuse end
                x name __live_allowed? if
                    sb name strbuf_append ' ' strbuf_append_char drop
                end
            end
        end
        sb strbuf_str str_copy sb strbuf_free
    end
end

# The answer that goes on: a line for each change of a name it was asked for, as an
# EventSource of a browser reads it.
[* | x:HttpExchange] -> [*]
word live-events
    __live_begin
    let x:HttpExchange in
        x "on" req_param not if 400 http_refuse end
        x -rot __live_names
        x "since" req_param drop parse_int drop
        # (after a break the browser says itself what it saw last)
        x "Last-Event-ID" req_field if parse_int drop max else 2drop end
        __Listener.size halloc as __Listener let names:str since l:__Listener in
            x l.x! names l.names! 256 strbuf_new l.out! 0 l.all!
            l __live_come
            defer l __live_leave end
            x "text/event-stream" resp_type
            x "Cache-Control" "no-store" resp_header
            x "X-Accel-Buffering" "no" resp_header
            x "retry: 2000\n\n" resp_write
            l since __live_catch_up
            begin
                l.out@ strbuf_len if x l.out@ strbuf_str resp_write l.out@ strbuf_reset drop 0 l.all! else x ":\n\n" resp_write end
                x resp_flush
                x __LIVE_QUIET_MS http_wait drop
                http_stopping? if break end
            again
        end
    end
end

# ---- The script ----------------------------------------------------------------

[*] -> [* | version:int]
word __live_js_version
    __live_version @ 0 == if __LIVE_JS crc32 1 bor __live_version! end
    __live_version @
end

# Answers with the script.  Its address has a number of its text: it is kept for ever.
[* | x:HttpExchange] -> [*]
word live-js
    let x:HttpExchange in
        x "Cache-Control" x "v" req_param drop parse_int drop __live_js_version == if "public, max-age=31536000, immutable" else "no-cache" end resp_header
        x __LIVE_JS "text/javascript; charset=utf-8" resp_embedded
    end
end

page _live-script-at(at:str, version:int, now:int)
    <script src="{at}/live.js?v={version}" data-now="{now}" data-events="{at}/live" defer></script>
end

# In a page's head: {live-script}.
page live-script()
    {__live_begin}{_live_at_text __live_js_version __live_now _live-script-at}
end

# Whether only the element with that id of the page is asked for: then the answer may be it
# alone.
[*, x:HttpExchange | id:str] -> [* | bool]
word live_part?
    let x:HttpExchange id:str in
        x "Vary" "X-Live-Part" resp_header
        x "X-Live-Part" req_field if id streq else 2drop 0 end
    end
end

# ---- While compiling -------------------------------------------------------------

[*, message:any | val:any] -> [*]
word __lv-fail
    let msg val in
        "error" "live-invalid" "ct_diagnostic" nil msg val "tok" map-get drop token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

# The attribute's value in the tag: its map, or nil.
[*, tag:any | name:any] -> [* | val:any]
word __lv-val swap "vals" map-get drop swap map-get not if drop nil end end
compile-only

# Whether an element with that id is in a page; an id made of values may be any.
[*, ids:any | id:any] -> [* | bool]
word __lv-there?
    let ids id in
        id "{}" string-contains? if 1 ret end
        ids list-length for i in
            ids i list-get let k in
                k id string-equal? if 1 ret end
                k "{}" string-contains? and-if id k "{}" string-split 0 list-get string-starts-with? end if 1 ret end
            end
        end
        0
    end
end
compile-only

# Whether what the program's pages say of parts is there, once all is read.
[*] -> [*]
word _live-check
    _html-tags list-new let tags ids in
        tags list-length for i in
            tags i list-get "id" __lv-val let v in v nil? not if ids v "text" map-get drop list-append drop end end
        end
        tags list-length for i in
            tags i list-get let t in
                "data-live data-copy" " " string-split let names in
                    names list-length for j in
                        t names j list-get __lv-val let v in
                            v nil? not if
                                v "text" map-get drop let id in
                                    ids id __lv-there? not if
                                        names j list-get "=\"" string-append id string-append "\": no page has an element with this id" string-append v __lv-fail
                                    end
                                end
                            end
                        end
                    end
                end
                t "data-on" __lv-val let v in
                    v nil? not and-if t "id" __lv-val nil? end if
                        "an element with data-on has an id: by it the new one is found" v __lv-fail
                    end
                end
            end
        end
    end
end
immediate
compile-only

[*] -> [*]
word __lv-on `_live-check` syntax>list ct-parser-inject-end end
compile-only
compile-time __lv-on
