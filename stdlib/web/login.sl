# web/login - who is asking: people log in to a site and stay so, in a SQLite file
#
#   import web/login.sl
#
#   # in the word that a login form sends to:
#   db name password kept x login_try match         # kept: the account's password_hash, "" for no account
#       [LoginResult.ok] => db x account.id@ login_begin  x x login_to resp_redirect
#       [LoginResult.wrong] => ...
#       [LoginResult.blocked] => ...                # too many tries
#   end
#
#   # in every word that wants to know who it is:
#   db x login_session let s:LoginSession in s if db s.account@ people.get ... end end
#
# The accounts are the program's own: this knows them by a number, and keeps who is logged in and
# how often somebody tried, in two tables that `tables_ready` makes with the others.
#
#   login_try           [*, db:Sqlite, name:str, password:str, kept:str | x:HttpExchange] -> [* | r:LoginResult]
#                       whether the password is right.  A name that there is not takes as long as
#                       a wrong password, and is refused in the same way: call it with "".
#   login_begin         [*, db:Sqlite, x:HttpExchange | account:int] -> [*]     this browser is logged in from here on
#   login_session       [*, db:Sqlite | x:HttpExchange] -> [* | s:LoginSession|0]   0: it is not
#   login_end           [*, db:Sqlite | x:HttpExchange] -> [*]                  this browser is logged out
#   login_end_others    [*, db:Sqlite | s:LoginSession] -> [* | n:int]          all others of the account: after a new password
#   login_end_all       [*, db:Sqlite | account:int] -> [* | n:int]             when an account is closed
#   login_sessions_of   [*, db:Sqlite | account:int] -> [* | List(LoginSession)]    where somebody is logged in
#   login_ask           [*, x:HttpExchange | page:str] -> [*]       to the login page, which leads back; ends the handler
#   login_to            [* | x:HttpExchange] -> [* | to:str]        where it leads back to: an address of this site
#   login_address?      [* | to:str] -> [* | bool]                  whether an address is one of this site
#
# For a second step after the password (totp.sl), or another way to log in: login_blocked? before it is looked at, and
# login_failed when it was wrong.
#
#   login_blocked?      [*, db:Sqlite, name:str | address:str] -> [* | bool]
#   login_failed        [*, db:Sqlite, name:str | address:str] -> [*]
#
# The browser has a cookie with a key of 160 random bits, which scripts cannot read and forms of other sites do not send;
# the file has only the key's SHA-256.  Somebody who does not come for LOGIN_DAYS is logged out.  After LOGIN_TRIES wrong passwords
# for a name from an address, or LOGIN_TRIES_ALL for either of them, it waits LOGIN_WAIT seconds.
#
# "shop" login_cookie! gives the cookie a name of its own: for two programs on one host.
#
# A program that imports this file is linked with OpenSSL's libcrypto (password.sl).

import ../stdlib.sl
import ../str.sl
import ../strbuf.sl
import ../hma.sl
import ../hash.sl
import ../arena.sl
import ../time.sl
import ../lang/enum.sl
import ../fmt.sl
import ../lang/is.sl
import ../secret.sl
import ../password.sl
import server.sl
import http_head.sl
import routes.sl
import html.sl
import ../sqlite/sqlite.sl
import ../sqlite/write.sl
import ../sqlite/tables.sl
import ../lang/short_circuit.sl

const LOGIN_DAYS 30
const LOGIN_TRIES 10
const LOGIN_TRIES_ALL 50
const LOGIN_WAIT 900
const __LOGIN_KEY 32            # letters: 160 bits

enum LoginResult ok wrong blocked end

type LoginSessionId int
struct LoginSession
    field id LoginSessionId
    field account int           # the program's
    field hash str              # of the key that the browser has
    field created i64           # unix seconds
    field seen i64              # to the hour
    field agent str             # the browser, as it calls itself
    field address str           # where from it was logged in
end
table login_sessions of LoginSession
    unique hash
    index account
    index seen
end

struct LoginTry
    field name str
    field count int
    field since i64
end
table login_tries of LoginTry
    key name
    index since
end

query __login-with(hash:str) -> LoginSession
    SELECT * FROM login_sessions WHERE hash = {hash}
end
query __login-of(account:int) -> List(LoginSession)
    SELECT * FROM login_sessions WHERE account = {account} ORDER BY seen DESC, id DESC
end
query __login-before(at:int) -> int
    DELETE FROM login_sessions WHERE seen < {at}
end
query __login-but(account:int, keep:LoginSessionId) -> int
    DELETE FROM login_sessions WHERE account = {account} AND id <> {keep}
end
query __login-forget(hash:str) -> int
    DELETE FROM login_sessions WHERE hash = {hash}
end
query __login-tries-before(at:int) -> int
    DELETE FROM login_tries WHERE since < {at}
end

global __login_name             # the cookie's, NUL-terminated; 0: "login"
global __login_nobody           # what the password for a name that there is not is compared with

[*] -> [* | at:int]
word __login_now realtime drop end

[* | name:str] -> [*]
word login_cookie! str_copy drop __login_name! end
[*] -> [* | name:str]
word __login_cookie __login_name @ if __login_name @ as ptr dup strlen else "login" end end

# ---- Too many tries --------------------------------------------------------------

[*, db:Sqlite, name:str | most:int] -> [* | bool]
word __login_out?
    let db:Sqlite name:str most in
        db name login_tries.get let t:LoginTry in
            t and-if t.since@ __login_now LOGIN_WAIT - > end and-if t.count@ most >= end
        end
    end
end

[*, db:Sqlite | name:str] -> [*]
word __login_count
    let db:Sqlite name:str in
        db name login_tries.get let t:LoginTry in
            t 0 == if
                login_tries.new t! name t.name! 1 t.count! __login_now t.since! db t login_tries.add
            else
                t.since@ __login_now LOGIN_WAIT - > if 1 t.count+! else 1 t.count! __login_now t.since! end
                db t login_tries.save drop
            end
        end
    end
end

# A new text's copy in the arena-scope; it is freed.
[* | own s:str] -> [* | s:str]
word __login_kept let s:str in arena_current s arena_strdup s str_free end end

[*, a:str, b:str | format:str] -> [* | s:str]
word __login_text sprintf __login_kept end

# The three things that a try counts for: the name from there, the name, there.  (Only the start of a long
# name is kept: nobody has one like that.)
[*, name:str | address:str] -> [*, both:str, name:str | address:str]
word __login_names
    let name:str address:str in
        name.len 200 min name.len!
        name address "both %s %s" __login_text
        "" name "%sname %s" __login_text
        "" address "%sfrom %s" __login_text
    end
end

[*, db:Sqlite, name:str | address:str] -> [* | bool]
word login_blocked?
    __login_names let db:Sqlite both:str name:str from:str in
        db both LOGIN_TRIES __login_out? db name LOGIN_TRIES_ALL __login_out? or db from LOGIN_TRIES_ALL __login_out? or
    end
end

[*, db:Sqlite, name:str | address:str] -> [*]
word login_failed
    __login_names let db:Sqlite both:str name:str from:str in
        db sq-transaction
            db __login_now LOGIN_WAIT - __login-tries-before drop
            db both __login_count db name __login_count db from __login_count
        end
    end
end

[*] -> [* | kept:str]
word __login_nobodys
    __login_nobody @ 0 == if "nobody has this one" password_hash let kept:str in kept.ptr __login_nobody! end end
    __login_nobody @ as ptr dup strlen
end

[*, db:Sqlite, name:str, password:str, kept:str | x:HttpExchange] -> [* | r:LoginResult]
word login_try
    req_peer let db:Sqlite name:str password:str kept:str address:str in
        db name address login_blocked? if LoginResult.blocked ret end
        password kept.len if kept else __login_nobodys end password_check kept.len 0 != and if LoginResult.ok ret end
        db name address login_failed
        LoginResult.wrong
    end
end

# ---- Sessions -------------------------------------------------------------------------

[* | key:str] -> [* | hash:str]
word __login_hash let key:str in arena_current 65 arena_alloc let p in key p sha256_hex end end end

[*, db:Sqlite, x:HttpExchange | account:int] -> [*]
word login_begin
    __LOGIN_KEY secret_text let db:Sqlite x:HttpExchange account key:str in
        defer key str_free end
        login_sessions.new let s:LoginSession in
            account s.account! key __login_hash s.hash! __login_now s.created! __login_now s.seen!
            x "User-Agent" req_field drop 200 min s.agent! x req_peer s.address!
            db sq-transaction
                db __login_now LOGIN_DAYS 86400 * - __login-before drop
                # (the browser may have been somebody else's: that one ends)
                x __login_cookie req_cookie if let old:str in db old __login_hash __login-forget drop end else 2drop end
                db s login_sessions.add drop
            end
        end
        x __login_cookie key LOGIN_DAYS 86400 * resp_cookie
    end
end

[*, db:Sqlite | x:HttpExchange] -> [* | s:LoginSession|0]
word login_session
    let db:Sqlite x:HttpExchange in
        x __login_cookie req_cookie not if 2drop 0 as LoginSession ret end
        let key:str in
            key.len __LOGIN_KEY != if 0 as LoginSession ret end
            db key __login_hash __login-with let s:LoginSession in
                s 0 == or-if s.seen@ __login_now LOGIN_DAYS 86400 * - < end if 0 as LoginSession ret end
                # (written down once an hour, not for every page)
                s.seen@ __login_now 3600 - < if __login_now s.seen! db s login_sessions.save drop end
                s
            end
        end
    end
end

[*, db:Sqlite | x:HttpExchange] -> [*]
word login_end
    let db:Sqlite x:HttpExchange in
        x __login_cookie req_cookie if let key:str in db key __login_hash __login-forget drop end else 2drop end
        x __login_cookie "" -1 resp_cookie
    end
end

[*, db:Sqlite | s:LoginSession] -> [* | n:int]
word login_end_others let db:Sqlite s:LoginSession in db s.account@ s.id@ __login-but end end

[*, db:Sqlite | account:int] -> [* | n:int]
word login_end_all 0 as LoginSessionId __login-but end

[*, db:Sqlite | account:int] -> [* | own l:List(LoginSession)]
word login_sessions_of __login-of end

# ---- The way to the login page and back -------------------------------------------------

# Whether it is an address of this site: what a link says that somebody else wrote may be any.
[* | to:str] -> [* | bool]
word login_address?
    let to:str in
        to.len 0 == or-if to.ptr u8@ '/' != end if 0 ret end
        # (browsers take \ for /, and //HOST is another site)
        to.len 1 > and-if to.ptr 1 + u8@ is? ['/' | '\\'] end if 0 ret end
        to.len for i in to.ptr i + u8@ is? [0..32 | 127] if 0 ret end end
        1
    end
end

[*, x:HttpExchange | page:str] -> [*]
word login_ask
    256 strbuf_new let x:HttpExchange page:str sb in
        defer sb strbuf_free end
        sb page strbuf_append drop
        x req_method "GET" streq if
            sb "?to=" strbuf_append drop
            x HttpExchange.head@ HttpHead.target@ sb html_url_part
        end
        x sb strbuf_str resp_redirect
        http_done
    end
end
noreturn

[* | x:HttpExchange] -> [* | to:str]
word login_to
    let x:HttpExchange in
        x req_method "POST" streq if x "to" form_field else x "to" req_param end drop
        let to:str in to login_address? if to else "/" end end
    end
end
