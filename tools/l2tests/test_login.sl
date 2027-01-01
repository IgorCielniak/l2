# login.sl: who is asking.  A small site is asked by curl: logging in and out, sessions of several browsers, too
# many tries, and addresses that lead back.
#
#   tools/l2tests/run.sh tools/l2tests/test_login.sl

import ./support.sl
import web/login.sl
import web/component.sl
import arena.sl
import core/linux.sl
import process.sl
import password.sl

type PersonId int
struct Person
    field id PersonId
    field name str
    field password str
end
table people of Person
    unique name
end
query person-named(name:str) -> Person
    SELECT * FROM people WHERE name = {name}
end

global db_
[*] -> [* | db:Sqlite]
word db db_ @ as Sqlite end

struct LoginForm
    field name str
    field to str
end

component login-form(f:LoginForm)
    <input bind="name">{"name" live-wrong}
    <input name="password" type="password">
    <button do="log-in">Log in</button>
end

[*, x:HttpExchange | f:LoginForm] -> [*]
word log-in
    let x:HttpExchange f:LoginForm in
        x "password" form_field drop db f.name@ person-named let password:str p:Person in
            db f.name@ password p if p.password@ else "" end x login_try match
                [LoginResult.ok] => db x p.id@ as int login_begin x f.to@ resp_redirect
                [LoginResult.wrong] => "name" "No such name and password." live_wrong
                [LoginResult.blocked] => "name" "Too many tries." live_wrong
            end
        end
    end
end

page login-page(f:LoginForm)
    <!doctype html><html lang="en"><head><title>x</title>{live-script}</head><body>{f "f" login-form}</body></html>
end

[* | x:HttpExchange] -> [*]
word show-login login-form.new let x:HttpExchange f:LoginForm in x login_to f.to! f x resp_html login-page end end

[* | x:HttpExchange] -> [*]
word me
    let x:HttpExchange in
        db x login_session let s:LoginSession in
            s 0 == if x "/login" login_ask end
            db s.account@ as PersonId people.get let p:Person in x p.name@ resp_write end
        end
    end
end

[* | x:HttpExchange] -> [*]
word log-out let x:HttpExchange in db x login_end x "/" resp_redirect end end

[* | x:HttpExchange] -> [*]
word others let x:HttpExchange in db x login_session let s:LoginSession in s if x resp_buffer db s login_end_others strbuf_append_int drop end end end end

[* | x:HttpExchange] -> [*]
word all-end drop db 1 login_end_all drop end

[* | x:HttpExchange] -> [*]
word browsers
    let x:HttpExchange in
        db 1 login_sessions_of foreach let s in x s.agent@ resp_write x " " resp_write x s.address@ resp_write x "\n" resp_write end end
    end
end

# (as if that many seconds had gone by)
[*, x:HttpExchange | n:int] -> [*]
word later
    let x:HttpExchange n in
        db sq-transaction
            db 1 login_sessions_of foreach let s in s.seen@ n - s.seen! db s login_sessions.save drop end end
            "both ann 127.0.0.1|name ann|from 127.0.0.1" '|' split_char foreach let k:str in
                db k login_tries.get let t:LoginTry in t if t.since@ n - t.since! db t login_tries.save drop end end
            end end
        end
    end
end

routes site
    GET  /              me
    GET  /{x}/deep      deep
    GET  /login         show-login
    POST /out           log-out
    POST /others        others
    POST /all           all-end
    GET  /browsers      browsers
    POST /later/{n:int} later
    GET  /live.js       live-js
    GET  /live          live-events
    POST /live          live-acts
end
[*, x:HttpExchange | s:str] -> [*]
word deep 2drop me end

global the_port
global the_server_pid

before-each
    "site.db" scratch-path sq_create db_!
    db tables_ready
    arena-scope
        people.new let p:Person in "ann" p.name! "right one" password_hash p.password! db p people.add drop end
        people.new let p:Person in "bob" p.name! "bobs" password_hash p.password! db p people.add drop end
    end
    "a key" live_key!
    http_server_new let s:HttpServer in
        s "127.0.0.1" 0 &site http_listen_new let l:HttpListener in
            l http_listener_open 0 assert=
            l http_listener_port the_port!
        end
        fork 0 assert= let pid in
            pid 0 == if 1 SIGKILL 0 0 0 syscall.prctl drop s http_run exit end
            pid the_server_pid!
        end
    end
end
after-each
    the_server_pid @ 0 > if the_server_pid @ SIGTERM kill ignore the_server_pid @ wait_code ignore end
end

# $1 logs in as $2 with $3, going on to $4: the status and where it leads.
[* | text:str] -> [* | said:str]
word shell
    let text:str in
        "curl" have? not if "needs curl" skip-test end
        "sh" cmd_new "-c" cmd_arg
        "cd $S; state() { sed -n 's/.*name=\"live-state\" value=\"\\([^\"]*\\)\".*/\\1/p' $1; }
        login() { curl -s \"$U/login?to=${4:-/}\" > form; curl -s -o out -w '%{http_code} %{redirect_url}\\n' -A \"$1\" -b $1 -c $1 -H 'X-Live: 1' -d live-do=log-in --data-urlencode live-state=$(state form) --data-urlencode \"name=$2\" --data-urlencode \"password=$3\" $U/live | sed \"s|$U||\"; grep -o 'alert\">[^<]*' out; true; }
        get() { curl -s -b $1 -w ' %{http_code} %{redirect_url}\\n' $U$2 | sed \"s|$U||\"; }
        post() { curl -s -b $1 -c $1 -X POST -w ' %{http_code}\\n' $U$2; }
        " text str_cat cmd_arg
        "U" the_port @ "http://127.0.0.1:%d" sprintf cmd_env "S" scratch cmd_env 30000 cmd_timeout run
        err "" assert-str=
        out
    end
end

test "in and out"
    "get a /; get a '/x%20y/deep?q=1&r'; login a ann wrong; login a zed 'right one'; login a ann ''; login a ann 'right one' '/x%2520y/deep?q=1%26r'; get a /; get none /; grep -c HttpOnly a; grep -o 'login	[a-z2-7]*$' a | wc -c
     post a /out; get a /; cat a | grep -c login" shell
    " 303 /login?to=%2F\n 303 /login?to=%2Fx%2520y%2Fdeep%3Fq%3D1%26r\n200 \nalert\">No such name and password.\n200 \nalert\">No such name and password.\n200 \nalert\">No such name and password.\n303 /x%20y/deep?q=1&r\nann 200 \n 303 /login?to=%2F\n1\n39\n 303\n 303 /login?to=%2F\n0\n" assert-str=
end

test "where it leads back to is on this site"
    "for t in //example.org 'https://example.org' '/%5Cexample.org' 'javascript:x' '/a%0Ab' 'x' ''; do login a ann 'right one' \"$t\"; done; login a ann 'right one' /ok" shell
    "303 /\n303 /\n303 /\n303 /\n303 /\n303 /\n303 /\n303 /ok\n" assert-str=
end

test "several browsers of one"
    "login a ann 'right one'; login b ann 'right one'; login c ann 'right one'; login d bob bobs; get b /browsers; post b /others; get a /; get b /; get d /; login d ann 'right one'; get d /; post a /all; get b /; get d /" shell
    "303 /\n303 /\n303 /\n303 /\nc 127.0.0.1\nb 127.0.0.1\na 127.0.0.1\n 200 \n2 200\n 303 /login?to=%2F\nann 200 \nbob 200 \n303 /\nann 200 \n 200\n 303 /login?to=%2F\n 303 /login?to=%2F\n" assert-str=
end

test "somebody who does not come is logged out"
    "login a ann 'right one'; post a /later/2000000; get a /; post a /later/2591000; get a /; post a /later/2592001; get a /" shell
    "303 /\n 200\nann 200 \n 200\nann 200 \n 200\n 303 /login?to=%2F\n" assert-str=
end

test "a key that nobody has"
    "login a ann 'right one'; k=$(grep -o '[a-z2-7]*$' a | tail -1); for c in \"$k\" \"${k}a\" \"a${k%?}\" '' \"$(printf %s \"$k\" | sha256sum | cut -c-64)\"; do curl -s -o /dev/null -w '%{http_code} ' -H \"Cookie: login=$c\" $U/; done" shell
    "303 /\n200 303 303 303 303 " assert-str=
end

test "too many tries"
    "for i in 1 2 3 4 5 6 7 8 9; do login a ann no > /dev/null; done; login a ann no; login a ann 'right one'; login a bob bobs; post a /later/880; login a ann 'right one'; post a /later/21; login a ann 'right one'" shell
    "200 \nalert\">No such name and password.\n200 \nalert\">Too many tries.\n303 /\n 200\n200 \nalert\">Too many tries.\n 200\n303 /\n" assert-str=
end
