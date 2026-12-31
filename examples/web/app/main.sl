# A web application to start from: people make an account, log in, and keep notes.
#
#   l2 run                      then http://127.0.0.1:8080
#   l2 run --debug              the same, and what is saved in a file shows in the browser at once
#   l2 run -- 0.0.0.0 80        for other computers too, on port 80
#
# data.sl has what is kept, this file the pages and what answers.  All of it is in site.db, which is made in
# the current directory.  Every page works without scripts; with them only what is different changes.

import stdlib.sl
import arena.sl
import enum.sl
import libs/http_server.sl
import libs/html.sl
import libs/web.sl
import libs/live_web.sl
import libs/component.sl
import libs/web_parts.sl
import ./data.sl

const EACH 20                   # notes on a page

global db_
[*] -> [* | db:Sqlite]
word db db_ @ as Sqlite end

# ---- Who asks ----------------------------------------------------------------------------

# The person, 0 for somebody who is not logged in.
[* | x:HttpExchange] -> [* | p:Person|0]
word me let x:HttpExchange in db x login_session let s:LoginSession in s if db s.account@ as PersonId people.get else 0 as Person end end end end

# The same where one has to be: others are asked to log in, and come back.
[* | x:HttpExchange] -> [* | p:Person]
word me-in let x:HttpExchange in x me dup 0 == if x "/login" login_ask end end end

# ---- Pages ---------------------------------------------------------------------------------

page layout(x:HttpExchange, p:Person|0, title:str)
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
                <a href="/"><b>Notes</b></a>
                {p if}
                    <span>{p.name@}</span>
                    <form method="post" action="/logout"><button>Log out</button></form>
                {else}
                    {x "/login" "Log in" tab} {x "/join" "Make an account" tab}
                {end}
            </header>
            <main>{x notice}{content}</main>
        </body>
    </html>
end

# ---- A new note, and one in the list ---------------------------------------------------------

struct NewNote
    field text str
end

component new-note(n:NewNote)
    <input bind="text" aria-label="New note" placeholder="What is there to do?" autofocus>
    <button do="add">Add</button>
    {"text" live-wrong}
end

[*, x:HttpExchange | n:NewNote] -> [*]
word add
    let x:HttpExchange n:NewNote in
        n.text@ trim let text:str in
            text.len 0 == if "text" "Write something first." live_wrong ret end
            text.len 500 > if "text" "It is too long: 500 letters are the most." live_wrong ret end
            db x me-in Person.id@ text note-add drop
        end
        "" n.text!
        "notes" live_changed
    end
end

page note-line(n:Note)
    <li data-key="{n.id@}">
        <form method="post" action="/notes/{n.id@}/done">
            <button aria-label="{n.done@ if "Not done" else "Done" end}" aria-pressed="{n.done@ if "true" else "false" end}">{n.done@ if}✓{end}</button>
        </form>
        <span>{n.text@}</span>
        <form method="post" action="/notes/{n.id@}/delete"><button class="quiet">Delete</button></form>
    </li>
end

page notes-page(x:HttpExchange, p:Person, l:List(Note), more:bool)
    {x p "Notes" layout}
        {new-note.new "new" new-note}
        {x "notes" "Search" search-box}
        <div id="notes" data-on="notes">
            {l da_len 0 == if}<p class="dim">Nothing here.</p>{end}
            <ul class="notes">{l foreach let n in}{n note-line}{end end}</ul>
            {x EACH more pager}
        </div>
    {end}
end

[* | x:HttpExchange] -> [*]
word home
    let x:HttpExchange in
        x me-in let p:Person in
            db p.id@ x "q" req_param drop x pager_skip EACH 1 + notes-of let l:List(Note) in
                l EACH pager_cut let more in x p l more x resp_html notes-page end
            end
        end
    end
end

# The note at this address, for its owner: a page that is not there for others.
[*, x:HttpExchange | id:NoteId] -> [* | n:Note]
word my-note let x:HttpExchange id:NoteId in db x me-in Person.id@ id note-of dup 0 == if 404 http_refuse end end end

# Back to the page the form was on.
[* | x:HttpExchange] -> [*]
word back let x:HttpExchange in "notes" live_changed x "/" resp_redirect end end

[*, x:HttpExchange | id:NoteId] -> [*]
word note-done
    let x:HttpExchange id:NoteId in
        x id my-note let n:Note in n.done@ not n.done! db n notes.save drop end
        x back
    end
end

[*, x:HttpExchange | id:NoteId] -> [*]
word note-delete
    let x:HttpExchange id:NoteId in
        db x id my-note Note.id@ notes.delete drop
        x "Deleted." resp_notice
        x back
    end
end

# ---- Accounts ------------------------------------------------------------------------------------

struct Entry
    field name str
    field to str                # where it goes on
end

component login-form(f:Entry)
    <div class="fields">
        <label>Name <input bind="name" autocomplete="username" autofocus></label>
        <label>Password <input name="password" type="password" autocomplete="current-password"></label>
        {"name" live-wrong}
        <button class="main" do="log-in">Log in</button>
    </div>
end

[*, x:HttpExchange | f:Entry] -> [*]
word log-in
    let x:HttpExchange f:Entry in
        db f.name@ person-named x "password" form_field drop let p:Person password:str in
            db f.name@ password p if p.password@ else "" end x login_try match
                [LoginResult.ok] =>
                    db x p.id@ as int login_begin
                    x f.to@ resp_redirect
                [LoginResult.wrong] => "name" "No such name and password." live_wrong
                [LoginResult.blocked] => "name" "Too many tries. Wait 15 minutes." live_wrong
            end
        end
    end
end

component join-form(f:Entry)
    <div class="fields">
        <label>Name <input bind="name" autocomplete="username" autofocus></label>{"name" live-wrong}
        <label>Password <input name="password" type="password" autocomplete="new-password"></label>{"password" live-wrong}
        <button class="main" do="sign-up">Make an account</button>
    </div>
end

[*, x:HttpExchange | f:Entry] -> [*]
word sign-up
    let x:HttpExchange f:Entry in
        f.name@ trim x "password" form_field drop let name:str password:str in
            name.len 0 == if "name" "Choose a name." live_wrong
            elif name.len 40 > if "name" "It is too long: 40 letters are the most." live_wrong
            elif db name person-named if "name" "Somebody has this name." live_wrong end
            password.len 10 < if "password" "10 characters are the least." live_wrong
            elif password.len 1000 > if "password" "It is too long." live_wrong end
            live_wrong? if ret end
            db x db name password person-add as int login_begin
        end
        x "Welcome." resp_notice
        x "/" resp_redirect
    end
end

page login-page(x:HttpExchange, f:Entry)
    {x 0 as Person "Log in" layout}<h1>Log in</h1>{f "login" login-form}{end}
end
page join-page(x:HttpExchange, f:Entry)
    {x 0 as Person "Make an account" layout}<h1>Make an account</h1>{f "join" join-form}{end}
end

[* | x:HttpExchange] -> [*]
word show-login login-form.new let x:HttpExchange f:Entry in x login_to f.to! x f x resp_html login-page end end

[* | x:HttpExchange] -> [*]
word show-join join-form.new let x:HttpExchange f:Entry in x f x resp_html join-page end end

[* | x:HttpExchange] -> [*]
word log-out let x:HttpExchange in db x login_end x "/login" resp_redirect end end

# ---- The program ----------------------------------------------------------------------------------

embed STYLE "style.css"
[* | x:HttpExchange] -> [*]
word style let x:HttpExchange in x "text/css; charset=utf-8" resp_type x STYLE resp_write end end

routes site
    GET  /                          home
    POST /notes/{id:NoteId}/done    note-done
    POST /notes/{id:NoteId}/delete  note-delete
    GET  /login                     show-login
    GET  /join                      show-join
    POST /logout                    log-out
    GET  /style.css                 style
    GET  /live.js                   live-js
    GET  /live                      live-events
    POST /live                      live-acts
end

[*] -> [* | exit_code:int]
word main
    "site.db" sq_create db_!
    db tables_ready
    http_server_new let s:HttpServer in
        1 arg dup 0 == if 2drop "127.0.0.1" end 2 arg parse_int not if drop 8080 end let address:str port in
            s address port &site http_listen
            "http://" write_buf address write_buf ":" write_buf port puti cr
        end
        s http_run
        db sq_close
    end
end
