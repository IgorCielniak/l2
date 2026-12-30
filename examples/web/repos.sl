# A small web application: a list of repositories to look through, search, add to
# and delete from.  Pages of html.sl, routes of web.sl, the server of http_server.sl.
# live_web.sl makes it quick: links and forms change the page in place, the search answers
# as it is typed, and who has the list open sees what others add to it.  All of it works
# without scripts too.
#
#   l2 examples/web/repos.sl            then http://127.0.0.1:8080
#   l2 examples/web/repos.sl 0.0.0.0 80     for other computers too, on port 80
#
# The repositories are in memory: they are gone when the program ends.

import stdlib.sl
import enum.sl
import http_server.sl
import html.sl
import web.sl
import live_web.sl

enum Language L2 Go C Other end

struct Repo
    field name str
    field about str
    field language Language
    field private? bool
    field percent int       # of the code that is in this language
end

global repos

# ---- Pages -------------------------------------------------------------------

page layout(title:str, search:str)
    <!doctype html>
    <html lang="en">
        <head>
            <meta charset="utf-8">
            <meta name="viewport" content="width=device-width">
            <title>{title}</title>
            <link rel="stylesheet" href="/style.css">
            {live-script}
        </head>
        <body>
            <header>
                <a href="/"><b>repos</b></a>
                <form action="/" data-when="input">
                    <input name="q" value="{search}" placeholder="Search" aria-label="Search" aria-keyshortcuts="/">
                </form>
                <a href="/new" aria-keyshortcuts="n">New</a>
            </header>
            <main>{content}</main>
        </body>
    </html>
end

page repo-line(r:Repo)
    <li data-key="{r.name@}">
        <a href="/r/{r.name@}"><b>{r.name@}</b></a>
        {r.private?@ if}<span class="tag">private</span>{end}
        <p>{r.about@} · {r.language@}</p>
    </li>
end

page home-page(found:List(Repo), search:str)
    {"Repositories" search layout}
        <div id="found" data-on="repos">
        <h1>
            {search.len if}
                {found da_len} found for “{search}”
            {else}
                {found da_len} repositories
            {end}
        </h1>
        {found da_len 0 == if}
            <p class="dim">Nothing here. <a href="/new">Make one?</a></p>
        {else}
            <ul class="repos">
                {found foreach let r in}{r repo-line}{end end}
            </ul>
        {end}
        </div>
    {end}
end

page repo-page(r:Repo)
    {r.name@ "" layout}
        <h1>{r.name@} {r.private?@ if}<span class="tag">private</span>{end}</h1>
        <p>{r.about@}</p>
        <div class="bar"><div style="width: {r.percent@}%"></div></div>
        <p class="dim">{r.language@} {r.percent@}%</p>
        <form method="post" action="/r/{r.name@}/delete" data-ask="Delete {r.name@}?">
            <button>Delete</button>
        </form>
    {end}
end

# The form as it was filled in, and what is wrong with it ("" the first time).
page new-page(wrong:str, name:str, about:str)
    {"New repository" "" layout}
        <h1>New repository</h1>
        {wrong.len if}<p class="error" role="alert">{wrong}</p>{end}
        <form class="fields" method="post" action="/new">
            <label>Name <input name="name" value="{name}" required autofocus></label>
            <label>About <input name="about" value="{about}"></label>
            <label>Language
                <select name="language">
                    {Language.count for l in}<option value="{l}">{l as Language}</option>{end}
                </select>
            </label>
            <label><span><input type="checkbox" name="private" value="1"> Private</span></label>
            <button class="main">Create</button>
        </form>
    {end}
end

# ---- What answers --------------------------------------------------------------

[* | name:str] -> [* | r:Repo|0]
word repo-named
    let name:str in
        repos @ as List(Repo) foreach let r in r.name@ name streq if r ret end end end
        0 as Repo
    end
end

[* | name:str] -> [* | r:Repo]
word repo-or-404 repo-named dup 0 == if 404 http_refuse end end

[* | x:HttpExchange] -> [*]
word home
    let x:HttpExchange in
        x "q" req_param drop 8 da_new let search:str found in
            repos @ as List(Repo) foreach let r in
                r.name@ search contains? r.about@ search contains? or if found r da_push found! end
            end end
            found search x resp_html home-page
            found da_free
        end
    end
end

[*, x:HttpExchange | name:str] -> [*]
word show-repo repo-or-404 swap resp_html repo-page end

[* | x:HttpExchange] -> [*]
word new-form resp_html let page:ptr in "" "" "" page new-page end end

# What is wrong with a name, or "".
[* | name:str] -> [* | wrong:str]
word name-wrong
    let name:str in
        name.len 0 == if "It needs a name." ret end
        name.len 60 > if "The name is too long." ret end
        name.len for i in
            name.ptr i + u8@ let c in
                c is_alnum? c is? ['-' | '_' | '.'] or not if "A name has letters, digits and - _ . only." ret end
            end
        end
        name repo-named 0 != if "There is one with this name." ret end
        ""
    end
end

[* | x:HttpExchange] -> [*]
word create
    let x:HttpExchange in
        x "name" form_field drop trim x "about" form_field drop trim let name:str about:str in
            name name-wrong let wrong:str in
                wrong.len if x 422 resp_status wrong name about x resp_html new-page ret end
            end
            x "language" form_field drop parse_int drop let language in
                language 0 < language Language.count >= or if 400 http_refuse end
                name about language as Language x "private" form_field nip nip 100 add-repo
            end
            "repos" live_changed
            64 strbuf_new "/r/" strbuf_append name strbuf_append let to in
                x to strbuf_str resp_redirect to strbuf_free
            end
        end
    end
end

[*, x:HttpExchange | name:str] -> [*]
word delete-repo
    repo-or-404 let x:HttpExchange r:Repo in
        repos @ da_len for i in
            repos @ i da_get r == if repos @ i da_remove drop repos! break end
        end
        r.name@ str_free r.about@ str_free r Repo.size free
        "repos" live_changed
        x "/" resp_redirect
    end
end

embed STYLE "style.css"

[* | x:HttpExchange] -> [*]
word style let x:HttpExchange in x "text/css; charset=utf-8" resp_type x STYLE resp_write end end

routes site
    GET  /                    home
    GET  /new                 new-form
    POST /new                 create
    GET  /r/{name}            show-repo
    POST /r/{name}/delete     delete-repo
    GET  /style.css           style
    GET  /live.js             live-js
    GET  /live                live-events
end

# ---- The program ---------------------------------------------------------------

# The texts are copied.
[*, name:str, about:str, language:Language, private?:bool | percent:int] -> [*]
word add-repo
    Repo.size alloc let name:str about:str language private percent r:Repo in
        name str_copy r.name! about str_copy r.about!
        language r.language! private r.private?! percent r.percent!
        repos @ r da_push repos!
    end
end

[*] -> [* | exit_code:int]
word main
    8 da_new repos!
    "l2" "A stack language that compiles itself" Language.L2 0 97 add-repo
    "lpm" "A package manager with <sandboxed> builds & rollbacks" Language.Go 0 88 add-repo
    "notes" "Not for everyone's eyes" Language.Other 1 60 add-repo
    http_server_new let s:HttpServer in
        1 arg dup 0 == if 2drop "127.0.0.1" end 2 arg parse_int not if drop 8080 end let address:str port in
            s address port &site http_listen
            "http://" write_buf address write_buf ":" write_buf port puti cr
        end
        s http_run
    end
end
