# A small web application: a list of repositories to look through, search, add to
# and delete from.  Pages of html.sl, routes of web/routes.sl, the server of web/server.sl,
# the table and its queries of sqlite/tables.sl.
# web/live_pages.sl makes it quick: links and forms change the page in place, the search answers
# as it is typed, and who has the list open sees what others add to it.  All of it works
# without scripts too.
#
#   l2 run examples/web/repos.sl                then http://127.0.0.1:8080
#   l2 run examples/web/repos.sl 0.0.0.0 80     for other computers too, on port 80
#
# The repositories are in the SQLite file repos.db of the current directory, which is
# made when it is not there.  Each answer is a line in access.log beside it
# (web/server_log.sl).

import stdlib.sl
import arena.sl
import lang/enum.sl
import web/server.sl
import web/server_log.sl
import web/html.sl
import web/routes.sl
import web/live_pages.sl
import sqlite/tables.sl

enum Language L2 Go C Other end

type RepoId int

struct Repo
    field id RepoId
    field name str
    field about str
    field language Language
    field hidden bool
    field percent int       # of the code that is in this language
end

table repos of Repo
    unique name
    nocase name
end

query found-repos(search:str) -> List(Repo)
    SELECT * FROM repos
    WHERE instr(lower(name), lower({search})) OR instr(lower(about), lower({search}))
    ORDER BY name
end

query repo-named(name:str) -> Repo
    SELECT * FROM repos WHERE name = {name}
end

query repo-count -> int
    SELECT count(*) FROM repos
end

global db:Sqlite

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
        {r.hidden@ if}<span class="tag">private</span>{end}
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
        <h1>{r.name@} {r.hidden@ if}<span class="tag">private</span>{end}</h1>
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

[* | name:str] -> [* | r:Repo]
word repo-or-404 let name:str in db@ name repo-named dup 0 == if 404 http_refuse end end end

[* | x:HttpExchange] -> [*]
word home
    let x:HttpExchange in
        x "q" req_param drop let search:str in db@ search found-repos search x resp_html home-page end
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
        db@ name repo-named 0 != if "There is one with this name." ret end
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
        db@ r.id@ repos.delete drop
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

[*, name:str, about:str, language:Language, hidden:bool | percent:int] -> [*]
word add-repo
    repos.new let name:str about:str language hidden percent r:Repo in
        name r.name! about r.about! language r.language! hidden r.hidden! percent r.percent!
        db@ r repos.add drop
    end
end

[*] -> [* | exit_code:int]
word main
    "repos.db" sq_create db!
    db@ tables_ready
    db@ repo-count 0 == if
        arena-scope
            "l2" "A stack language that compiles itself" Language.L2 0 97 add-repo
            "lpm" "A package manager with <sandboxed> builds & rollbacks" Language.Go 0 88 add-repo
            "notes" "Not for everyone's eyes" Language.Other 1 60 add-repo
        end
    end
    http_server_new let s:HttpServer in
        1 arg dup 0 == if 2drop "127.0.0.1" end 2 arg parse_int not if drop 8080 end let address:str port in
            s address port &site http_listen
            s "access.log" http_log_to drop
            "http://" write_buf address write_buf ":" write_buf port puti cr
        end
        s http_run
        db@ sq_close
    end
end
