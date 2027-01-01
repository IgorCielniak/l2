# web/parts - ready-made parts of pages: tabs, long lists in pieces, a search, dialogs, and
# short messages after a form
#
#   import web/parts.sl
#
#   page notes-page(x:HttpExchange, notes:List(Note), more:bool)
#       {"Notes" layout}
#           {x notice}
#           <nav>{x "/notes" "Notes" tab} {x "/settings" "Settings" tab}</nav>
#           {x "found" "Search the notes" search-box}
#           <ul id="found">{notes foreach let n in}<li>{n.title@}</li>{end end}</ul>
#           {x 50 more pager}
#           {"new-note" "New note" dialog}
#               <form method="post" action="/notes"><input name="title" aria-label="Title"><button>Add</button></form>
#           {end}
#       {end}
#   end
#
#   word show-notes
#       let x:HttpExchange in
#           # (one more than is shown says whether there are more)
#           db x "q" req_param drop x pager_skip 51 found-notes let notes:List(Note) in
#               notes 50 pager_cut let more in x notes more x resp_html notes-page end
#           end
#       end
#   end
#
#   word add-note  ...  x "Added." resp_notice  x "/notes" resp_redirect ... end
#
#   {x ADDRESS TITLE tab}         a link, marked with aria-current="page" when it is the page shown
#   {x EACH more? pager}          "Newer" and "Older": `?skip=N`; the rest of the query stays
#   {x ID LABEL search-box}       a field q that sends itself as it is typed in; of the answer the element
#                                 ID is taken over (web/live_pages.sl)
#   {ID TITLE dialog} ... {end}   a button TITLE, and what it opens.  The browser does it: no script is needed
#   {x notice}                    what resp_notice said on the page before, once
#
#   pager_skip          [* | x:HttpExchange] -> [* | n:int]            how many come before
#   pager_cut           [*, l:ptr | each:int] -> [* | more:bool]       a list with one too many loses it
#   resp_notice         [*, x:HttpExchange | text:str] -> [*]
#   req_query_with      [*, x:HttpExchange, name:str | value:str] -> [* | s:str]    `?` and the query with this value,
#                       without the name for "": for links that sort or choose
#
# They have no colors and no class of their own but `tab`, `pager`, `dialog` and `notice`: a style decides.

import ../stdlib.sl
import ../str.sl
import ../strbuf.sl
import ../arena.sl
import ../dyn_arr.sl
import server.sl
import html.sl
import routes.sl
import live_pages.sl
import ../lang/short_circuit.sl

const __WP_NOTICE_SECONDS 60

# ---- Pieces of a list ---------------------------------------------------------------

[*, x:HttpExchange, name:str | value:str] -> [* | s:str]
word req_query_with
    let x:HttpExchange name:str value:str in
        x req_query let q:str in
            q.len value.len 3 * + name.len 3 * + 32 + strbuf_new let sb in
                defer sb strbuf_free end
                sb '?' strbuf_append_char drop
                while q.len do
                    q '&' _web_before let one:str in
                        # (each as it was sent; a name can have been written with %XX)
                        x one '=' _web_before 1 _web_decoded drop name streq not one.len 0 != and if
                            sb strbuf_len 1 > if sb '&' strbuf_append_char drop end
                            sb one strbuf_append drop
                        end
                        q.ptr one.len 1 + + q.len one.len - 1 - 0 max q!
                    end
                end
                value.len if
                    sb strbuf_len 1 > if sb '&' strbuf_append_char drop end
                    name sb html_url_part sb '=' strbuf_append_char drop value sb html_url_part
                end
                arena_current sb strbuf_str arena_strdup
            end
        end
    end
end

[* | x:HttpExchange] -> [* | n:int]
word pager_skip
    "skip" req_param drop parse_int let n ok in ok and-if n 0 > end and-if n 1 40 shl < end if n else 0 end end
end

[*, l:ptr | each:int] -> [* | more:bool]
word pager_cut
    let l each in
        l da_len each > l each da_truncate drop
    end
end

[*, x:HttpExchange | skip:int] -> [* | s:str]
word __wp_at let x:HttpExchange skip in x "skip" skip 0 > if skip int>str else "" end req_query_with end end

page pager(x:HttpExchange, each:int, more:bool)
    {x pager_skip let skip in}
        {skip 0 > more or if}
            <nav class="pager" aria-label="Pages">
                {skip 0 > if}<a href="{x skip each - __wp_at}" rel="prev">Newer</a>{end}
                {more if}<a href="{x skip each + __wp_at}" rel="next">Older</a>{end}
            </nav>
        {end}
    {end}
end

# ---- Tabs, a search, dialogs ------------------------------------------------------------

page tab(x:HttpExchange, address:str, title:str)
    {x req_path address streq if}
        <a class="tab" href="{address}" aria-current="page">{title}</a>
    {else}
        <a class="tab" href="{address}">{title}</a>
    {end}
end

page search-box(x:HttpExchange, id:str, label:str)
    <form role="search" data-live="{id}" data-when="input">
        <input type="search" name="q" value="{x "q" req_param drop}" placeholder="{label}" aria-label="{label}" aria-keyshortcuts="/">
    </form>
end

page dialog(id:str, title:str)
    <button type="button" popovertarget="{id}">{title}</button>
    <div class="dialog" id="{id}" popover role="dialog" aria-label="{title}">{content}</div>
end

# ---- Short messages -----------------------------------------------------------------------

[*, x:HttpExchange | text:str] -> [*]
word resp_notice
    let x:HttpExchange text:str in
        text.len 1000 min text.len!
        text.len 3 * 16 + strbuf_new let sb in
            defer sb strbuf_free end
            text sb html_url_part
            x "notice" sb strbuf_str __WP_NOTICE_SECONDS resp_cookie
        end
    end
end

# (said once)
[* | x:HttpExchange] -> [* | text:str]
word __wp_notice
    let x:HttpExchange in
        x "notice" req_cookie not if 2drop "" ret end
        let kept:str in
            x "notice" "" -1 resp_cookie
            x kept 0 _web_decoded drop
        end
    end
end

page notice(x:HttpExchange)
    {x __wp_notice let text:str in}
        {text.len if}<p class="notice" role="status">{text}</p>{end}
    {end}
end
