# web/live_pages.sl: links and forms that change the page in place, parts of a page, pages that
# follow what changes on the server, in one process and in several; and what is told of
# while compiling.  The browser's script runs in live_browser.js, with node.
#
#   tools/l2tests/run.sh tools/l2tests/test_live_web.sl

import ./support.sl
import web/live_pages.sl
import web/workers.sl
import core/linux.sl
import process.sl

# ---------------------------------------------------------------------------
#  A site: a list of things
# ---------------------------------------------------------------------------

struct Thing
    field name str
end

global things
global asked            # how often a whole page was made

page around(title:str)
    <!doctype html>
    <html lang="en">
        <head><meta charset="utf-8"><title>{title}</title>{live-script}</head>
        <body>
            <nav><a href="/" id="to-home">Home</a> <a href="/new" id="to-new" aria-keyshortcuts="n">New</a>
                <a href="/slow" id="to-slow" data-plain>Plain</a> <a href="/file" id="to-file">File</a></nav>
            <main>{content}</main>
        </body>
    </html>
end

page thing-list(q:str)
    <ul id="things" data-on="things">
        {things @ as List(Thing) foreach let t in}
            {t.name@ q contains? if}<li data-key="{t.name@}">{t.name@}</li>{end}
        {end end}
    </ul>
end

page home-page(q:str)
    {"Things" around}
        <form id="search" action="/" data-live="things" data-when="input">
            <input name="q" id="q" value="{q}" aria-keyshortcuts="/">
        </form>
        {q thing-list}
        <form id="add" method="post" action="/new"><input name="name" id="name" value=""><button id="ok">Add</button></form>
        <form id="gone" method="post" action="/clear" data-ask="All of them?"><button id="clear">Clear</button></form>
        <details id="more"><summary>More</summary><p id="text">to copy</p></details>
        <button type="button" id="copy" data-copy="text">Copy</button>
        <div id="mine" data-keep>server's</div>
    {end}
end

page walk-page()
    {"Walk" around}
        <ul data-walk><li><b>1</b> <a href="/new">one</a> <a href="/slow">x</a></li><li>none</li><li><a href="/file">two</a></li></ul>
        <ul data-walk><li><a href="/">three</a></li></ul>
        <a href="/another" aria-keyshortcuts="n">Another  one</a>
    {end}
end

page new-page(wrong:str, name:str)
    {"New" around}
        {wrong.len if}<p id="wrong">{wrong}</p>{end}
        <form id="add" method="post" action="/new"><input name="name" id="name" value="{name}" autofocus></form>
        <h2 id="below">Below</h2>
    {end}
end

[* | x:HttpExchange] -> [*]
word home
    let x:HttpExchange in
        x "q" req_param drop let q:str in
            x "things" live_part? if q x resp_html thing-list else 1 asked+! q x resp_html home-page end
        end
    end
end

[* | x:HttpExchange] -> [*]
word new-form let x:HttpExchange in "" "" x resp_html new-page end end

[* | name:str] -> [*]
word add-thing
    Thing.size halloc as Thing let name:str t:Thing in
        name str_copy t.name! things @ t da_push things!
    end
end

[* | x:HttpExchange] -> [*]
word add
    let x:HttpExchange in
        x "name" form_field drop let name:str in
            name.len 0 == if x 422 resp_status "It needs a name" name x resp_html new-page ret end
            name "boom" streq if 500 http_refuse end
            name add-thing
        end
        "things" live_changed
        x "/" resp_redirect
    end
end

[* | x:HttpExchange] -> [*]
word clear things @ da_clear things! "things" live_changed "/" resp_redirect end

[* | x:HttpExchange] -> [*]
word file let x:HttpExchange in x "application/octet-stream" resp_type x "bytes" resp_write end end

[* | x:HttpExchange] -> [*]
word slow let x:HttpExchange in "slow" "" x resp_html new-page end end

[* | x:HttpExchange] -> [*]
word how-often let x:HttpExchange in x resp_buffer asked @ strbuf_append_int drop end end

[* | x:HttpExchange] -> [*]
word show-walk resp_html walk-page end

routes site
    GET  /           home
    GET  /new        new-form
    GET  /walk       show-walk
    GET  /another    new-form
    POST /new        add
    POST /clear      clear
    GET  /file       file
    GET  /slow       slow
    GET  /asked      how-often
    GET  /live.js    live-js
    GET  /live       live-events
end

[*, x:HttpExchange, name:ptr | n:int] -> [* | bool]
word may-hear let x:HttpExchange name:str in name "secret" starts_with? not end end

global the_port
global the_server_pid

# (each test has a server of its own: they run beside each other)
before-each
    http_server_new let s:HttpServer in
        s "127.0.0.1" 0 &site http_listen_new let l:HttpListener in
            l http_listener_open 0 assert=
            l http_listener_port the_port!
        end
        8 da_new things!
        "one" add-thing "two" add-thing "three" add-thing
        &may-hear live_may!
        fork 0 assert= let pid in
            pid 0 == if
                1 SIGKILL 0 0 0 syscall.prctl drop
                s http_run exit
            end
            pid the_server_pid!
        end
    end
end

after-each
    the_server_pid @ 0 > if the_server_pid @ SIGTERM kill ignore the_server_pid @ wait_code drop end
end

# What the browser says after it loaded the page and ran the script.
[*, path:str | script:str] -> [* | said:str]
word browse
    let path:str script:str in
        "node" have? not if "needs node" skip-test end
        "case.js" script write-scratch let file:str in
            64 strbuf_new let url in
                defer url strbuf_free end
                url "http://127.0.0.1:" strbuf_append the_port @ strbuf_append_int path strbuf_append drop
                "node" cmd_new "tools/l2tests/live_browser.js" root-path cmd_arg url strbuf_str cmd_arg file cmd_arg 20000 cmd_timeout run
            end
        end
        out "FAILED" contains? if out eputs end
        err "" assert-str=
        out
    end
end

test "a change in a program that has no server"
    "talk-1" live_changed
end

test "a link changes the page in place"
    "/" "
        const body = b.doc.body, nav = $('nav');
        $('#to-new').click();
        await b.until(() => b.doc.title === 'New');
        say(b.world.location.pathname, b.loads, b.doc.body === body, $('nav') === nav, !!$('#things'), b.doc.activeElement.id);
        b.world.history.back();
        await b.until(() => b.doc.title === 'Things');
        say(b.world.location.pathname, b.loads, $('#things').childNodes.length > 0);
    " browse "/new 1 true true false name\n/ 1 true\n" assert-str=
end

test "what is left to the browser: data-plain, another site, new tabs, files"
    "/" "
        const e = b.event('click', { button: 0, ctrlKey: true });
        $('#to-new').dispatchEvent(e); say(e.defaultPrevented);
        const p = b.event('click', { button: 0 });
        $('#to-slow').dispatchEvent(p); say(p.defaultPrevented);
        $('#to-new').setAttribute('href', 'https://example.org/');
        const o = b.event('click', { button: 0 });
        $('#to-new').dispatchEvent(o); say(o.defaultPrevented);
        say(b.asked.length);
    " browse "false\nfalse\nfalse\n0\n" assert-str=
end

test "a form: what was typed stays, the list keeps its elements, the address is the answer's"
    "/" "
        const li = $('#things').querySelectorAll('li');
        $('#more').setAttribute('open', '');
        $('#mine').textContent = 'mine';
        b.type('#q', 't');
        await b.until(() => $('#things').querySelectorAll('li').length === 2);
        say($('#things').textContent.replace(/\\s+/g, ' ').trim(), b.world.location.search, $('#q').value, $('#things').querySelectorAll('li')[0] === li[1]);
        say(b.asked.join());
        b.type('#q', '');
        await b.until(() => $('#things').querySelectorAll('li').length === 3);
        b.type('#name', 'a <b> & c');
        $('#ok').click();
        await b.until(() => $('#things').querySelectorAll('li').length === 4);
        say($('#things').querySelectorAll('li')[3].textContent, b.world.location.pathname, b.loads);
        say($('#more').hasAttribute('open'), $('#mine').textContent);
        $('#clear').click();
        await b.until(() => !$('#things').querySelector('li'));
        say(b.questions.join(), $('#things').querySelectorAll('li').length);
        b.yes = false;
        const n = b.asked.length;
        $('#clear').click();
        say(b.asked.length === n);
    " browse "two three ?q=t t true\nGET /?q=t #things\na <b> & c / 1\ntrue mine\nAll of them? 0\ntrue\n" assert-str=
end

test "a form that is refused, and an error in plain text"
    "/new" "
        $('#add').requestSubmit();
        await b.until(() => $('#wrong'));
        say($('#wrong').textContent, b.world.location.pathname, b.loads);
        b.type('#name', 'boom');
        $('#add').requestSubmit();
        await b.until(() => $('pre'));
        say(b.doc.body.textContent.trim(), b.loads);
    " browse "It needs a name /new 1\n500 Internal Server Error 1\n" assert-str=
end

test "keys and copying"
    "/" "
        b.key('/'); say(b.doc.activeElement.id);
        b.key('n'); say(b.doc.title);
        b.key('Escape'); say(b.doc.activeElement === b.doc.body);
        $('#copy').click(); await b.rest(1); say(b.copied, $('#copy').hasAttribute('data-copied'), $('html').hasAttribute('data-scripts'));
        b.key('n'); await b.until(() => b.doc.title === 'New'); say(b.doc.title);
    " browse "q\nThings\ntrue\nto copy true true\nNew\n" assert-str=
end

# (over http://, but for this machine's own address, a browser gives a page no clipboard)
test "copying where a page has no clipboard"
    "/" "
        b.world.navigator = {}; $('#q').focus();
        $('#copy').click(); await b.rest(1);
        say(b.copied, $('#copy').hasAttribute('data-copied'), b.doc.activeElement === $('#q'), $('textarea') === null);
    " browse "to copy true true true\n" assert-str=
end

test "j and k go through a list, ? shows the keys"
    "/walk" "
        const at = () => b.doc.activeElement.textContent;
        for (const k of 'jjkjjjk') { b.key(k); say(at()); }
        b.key('x'); say(at());
        b.key('?'); say($('dialog').hasAttribute('open'), $('dialog').textContent);
        $('dialog').click(); say($('dialog'));
        b.key('n'); await b.rest(50); say(b.world.location.pathname);
    " browse "one\ntwo\none\ntwo\nthree\nthree\ntwo\ntwo\ntrue nNewnAnother onej k↓ ↑\nnull\n/another\n" assert-str=
end

test "a change reaches who shows it, and is not lost between"
    "/" "
        const post = (p, o) => fetch(b.world.location.origin + p, { method: 'POST', body: new URLSearchParams(o), redirect: 'manual' });
        await b.until(() => b.sources.length === 1 && b.sources[0].readyState === 1);
        const n = $('#things').querySelectorAll('li').length;
        b.type('#name', 'half');
        await post('/new', { name: 'from another' });
        await b.until(() => $('#things').querySelectorAll('li').length === n + 1);
        say($('#things').textContent.includes('from another'), $('#name').value, b.heard.join(), b.asked.join());
        // not looked at: it hears of nothing, and of all of it later
        b.doc.hidden = true; b.doc.dispatchEvent(b.event('visibilitychange'));
        say(b.sources[0].readyState);
        await post('/new', { name: 'meanwhile' });
        await b.rest(30);
        say($('#things').textContent.includes('meanwhile'));
        b.doc.hidden = false; b.doc.dispatchEvent(b.event('visibilitychange'));
        await b.until(() => $('#things').textContent.includes('meanwhile'));
        say($('#things').textContent.includes('meanwhile'), b.loads);
        // a page without such an element closes the line
        $('#to-new').click();
        await b.until(() => b.doc.title === 'New');
        say(b.sources[b.sources.length - 1].readyState);
    " browse "true half things GET / #things\n2\nfalse\ntrue 1\n2\n" assert-str=
end

test "scripts of the page's own"
    "/" "
        const seen = [];
        b.world.live.on('li', (e) => seen.push(e.textContent));
        const n = seen.length;
        b.world.live.refresh('things'); await b.rest(80);
        say(n === $('#things').querySelectorAll('li').length, seen.length === n);
        b.world.live.go('/new'); await b.until(() => b.doc.title === 'New'); say(b.doc.title);
        b.world.live.go('/'); await b.until(() => b.doc.title === 'Things'); await b.rest(5);
        say(seen.length === 2 * n);
    " browse "true true\nNew\ntrue\n" assert-str=
end

# ---------------------------------------------------------------------------
#  Without a browser
# ---------------------------------------------------------------------------

# What the address answers in the first moment.
[*, path:str | headers:str] -> [* | answer:str]
word listen
    1024 strbuf_new INADDR_LOOPBACK the_port @ tcp_connect 0 assert= let path:str headers:str sb fd:Fd in
        defer fd sock_close end
        sb "GET " strbuf_append path strbuf_append " HTTP/1.1\r\nHost: here\r\n" strbuf_append headers strbuf_append "\r\n" strbuf_append drop
        fd sb strbuf_str sock_send_all ignore
        sb strbuf_reset drop
        while fd 150 sock_readable? do
            sb 65536 strbuf_reserve drop
            fd sb strbuf_data sb strbuf_len + 65536 syscall.read
            dup 0 <= if drop break end
            sb 8 + swap +!
        end
        sb strbuf_detach
    end
end

test-each "who listens, and from when"
    ( "/live" "" "HTTP/1.1 400 " "" )
    ( "/live?on=things" "" "data: *" "" )                   # (from the start of time)
    ( "/live?on=things&since=5" "" "data: *" "" )
    ( "/live?on=things&since=99999999999999" "" "\n\n:\n\n" "data:" )
    ( "/live?on=things&since=99999999999999" "Last-Event-ID: 7\r\n" "\n\n:\n\n" "data:" )
    ( "/live?on=things" "" "Content-Type: text/event-stream\r\n" "" )
    let path:str headers:str has:str hasnt:str in
        path headers listen let got:str in
            got has assert-contains
            hasnt.len if got hasnt contains? assert-false end
        end
    end
end

# A change, made by a request.
[* | name:str] -> [*]
word make
    256 strbuf_new INADDR_LOOPBACK the_port @ tcp_connect 0 assert= let name:str sb fd:Fd in
        defer fd sock_close sb strbuf_free end
        sb "POST /new HTTP/1.1\r\nHost: here\r\nConnection: close\r\nContent-Type: application/x-www-form-urlencoded\r\nContent-Length: " strbuf_append
        name.len 5 + strbuf_append_int "\r\n\r\nname=" strbuf_append name strbuf_append drop
        fd sb strbuf_str sock_send_all ignore
        while fd 2000 sock_readable? and-if fd sb strbuf_data 200 syscall.read 0 > end do end
    end
end

test "what changed since then, and what may not be heard"
    # (what was before the first page is not known)
    "/" "Connection: close\r\n" listen 2drop
    monotonic_ns 1000000 / let now in
        "x" make
        64 strbuf_new "/live?on=other+things+secret-things&since=" strbuf_append now strbuf_append_int strbuf_str "" listen let got:str in
            got "data: things" assert-contains
            got "data: *" contains? assert-false
        end
        64 strbuf_new "/live?on=secret&since=" strbuf_append now strbuf_append_int strbuf_str "" listen "data:" contains? assert-false
    end
end

test "only a part"
    "/" "X-Live-Part: things\r\nConnection: close\r\n" listen let got:str in
        got "\r\n\r\n<ul id=\"things\"" assert-contains
        got "Vary: X-Live-Part\r\n" assert-contains
    end
    "/" "Connection: close\r\n" listen "<title>Things</title>" assert-contains
end

test "the script's address is of its text"
    "/live.js" "Connection: close\r\n" listen "Cache-Control: no-cache\r\n" assert-contains
    "/" "Connection: close\r\n" listen let page:str in
        page "/live.js?v=" index_of let i in
            page.ptr i + page.len i - '"' str_cut 2drop drop "Connection: close\r\n" listen "immutable\r\n" assert-contains
        end
    end
end

# ---------------------------------------------------------------------------
#  While compiling
# ---------------------------------------------------------------------------

test-each "what a page says of parts is looked at"
    ( "<a href=\"/\" data-live=\"b\">x</a><p id=\"a\">y</p>" "data-live=\"b\": no page has an element with this id" "3:15" )
    ( "<a href=\"/\" data-live=\"a\">x</a><p id=\"a\">y</p>" "" "" )
    ( "<a href=\"/\" data-live=\"a{n}\">x</a>" "" "" )
    ( "<a href=\"/\" data-live=\"a7\">x</a><p id=\"a{n}\">y</p>" "" "" )
    ( "<a href=\"/\" data-live=\"b7\">x</a><p id=\"a{n}\">y</p>" "data-live=\"b7\": no page has" "3:15" )
    ( "<button data-copy=\"b\">x</button>" "data-copy=\"b\": no page has" "3:11" )
    ( "<p data-on=\"a\">x</p>" "an element with data-on has an id" "3:6" )
    let s:str m:str at:str in
        "bad.sl" "import web/live_pages.sl\npage p(n:int)\n  " s str_cat "\nend\nword main 0 end\n" str_cat write-scratch let p:str in
            scratch l2s-in p cmd_arg "--check" cmd_arg run
        end
        code m.len 0 != assert=
        m.len 0 == if err "" assert-str= ret end
        err "error[live-invalid]: " m str_cat assert-contains
        err "bad.sl:" at str_cat "\n" str_cat assert-contains
    end
end
