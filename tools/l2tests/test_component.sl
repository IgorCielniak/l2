# component.sl: parts of a page with a state of their own, pressed in a browser with the script and in one
# without it; what a state can have, what is sent by others, and what is told of while compiling.
#
#   tools/l2tests/run.sh tools/l2tests/test_component.sl

import ./support.sl
import web/component.sl
import lang/enum.sl
import lang/is.sl
import arena.sl
import dyn_arr.sl
import web/workers.sl
import core/linux.sl
import process.sl

# ---------------------------------------------------------------------------
#  A site
# ---------------------------------------------------------------------------

[*, a:str | b:str] -> [* | s:str]
word s+2 str_cat end
[*, a:str, b:str | c:str] -> [* | s:str]
word s+3 let a:str b:str c:str in a b str_cat c str_cat end end

type NoteId int
enum Size small medium large end

struct Place
    field x int
    field name str
end

struct Row
    field name str
    field n int
end

# Something of each kind.
struct All
    field n int
    field small i32
    field byte u8
    field on bool
    field size Size
    field id NoteId
    field text str
    field f float
    field at Place
    field rows List(Row)
    field names List(str)
    field nums List(int)
    field deep List(List(int))
end

component all-kinds(c:All)
    <p id="all">{c.n@} {c.small@} {c.byte@} {c.on@ if}on{else}off{end} {c.size@} {c.id@} [{c.text@}] {c.at.x@} {c.at.name@}
        {c.f@ 2.5 f== if}half{end}
        {c.rows@ foreach let r in}({r.name@} {r.n@}){end end}
        {c.names@ foreach let s:str in}({s}){end end}
        {c.nums@ foreach let n in}({n}){end end}
        {c.deep@ foreach let l in}{l foreach let n in}-{n}{end end};{end end}</p>
    <input type="number" bind="n"><input type="number" bind="small"><input type="number" bind="byte">
    <input type="checkbox" bind="on">
    <select bind="size"><option value="small">S</option><option value="medium">M</option><option value="large">L</option></select>
    <input type="radio" bind="size" value="small"><input type="radio" bind="size" value="large">
    <textarea bind="text"></textarea>
    <select bind="id"><option value="1">one</option><option value="12">twelve</option></select>
    {"n" live-wrong}{"small" live-wrong}{"byte" live-wrong}
    <button do="more-rows">more</button><button do="takes {c.id@} {c.text@} {Size.large as int}">takes</button>
end

[* | c:All] -> [*]
word more-rows
    arena_current Row.size arena_zalloc as Row let c:All r:Row in
        "row <&>" r.name! c.rows@ da_len r.n!
        c.rows@ r da_push c.rows!
        c.names@ "a b\"c" strlist_push c.names!
        c.nums@ -7 da_push c.nums!
        c.nums@ let l:List(int) in c.deep@ l da_push c.deep! end
        1 c.n+!
    end
end

[*, x:HttpExchange, c:All, id:NoteId, text:str | n:int] -> [*]
word takes
    let x:HttpExchange c:All id:NoteId text:str n in
        x req_method "POST" streq if id as int n + c.n! end
        arena_current text " and " text s+3 arena_strdup c.text!
    end
end

struct Counter
    field n int
    field step int
    field open bool
end

global stored           # what the server knows
global told

struct Inner
    field n int
end

[* | n:int] -> [* | i:Inner]
word inner-start arena_current Inner.size arena_zalloc as Inner let n i:Inner in n i.n! i end end

component inner(i:Inner)
    <span class="inner">{i.n@}</span><button id="{part_id}-ten" do="ten">x10</button>
end

component counter(c:Counter)
    <p class="n">{c.n@}</p><p class="stored" id="{part_id}-stored" data-on="stored">{stored @ as int}</p>
    <input id="{part_id}-step" type="number" bind="step">{"step" live-wrong}
    <button id="{part_id}-more" do="more">+</button>
    <button id="{part_id}-away" do="away">away</button>
    <button id="{part_id}-boom" do="boom">boom</button>
    <button id="{part_id}-ask" do="more" data-ask="Sure?">ask</button>
    <button id="{part_id}-open" do="open">open</button>
    {c.open@ if}{c.n@ inner-start part_id "-in" s+2 inner}{end}
end

[* | i:Inner] -> [*]
word ten let i:Inner in i.n@ 10 * i.n! end end

[* | c:Counter] -> [*]
word more let c:Counter in c.step@ c.n+! end end

[* | c:Counter] -> [*]
word open let c:Counter in c.open@ not as bool c.open! end end

[*, x:HttpExchange | c:Counter] -> [*]
word away drop "/form" resp_redirect end

[* | c:Counter] -> [*]
word boom drop 500 http_refuse end

struct Form
    field title str
    field found str
end

component form(f:Form)
    <input id="title" bind="title" when="input">{"title" live-wrong}
    <p id="found">{f.found@}</p>
    <input id="word" name="pass" type="password">
    <button id="save" do="save">Save</button>
end

[*, x:HttpExchange | f:Form] -> [*]
word save
    let x:HttpExchange f:Form in
        f.title@ let t:str in
            t.len 3 < if "title" "Too <short>." live_wrong ret end
            x "pass" form_field drop let p:str in arena_current t ":" p s+3 arena_strdup f.found! end
            "" f.title!
        end
    end
end

page around(title:str)
    <!doctype html>
    <html lang="en"><head><title>{title}</title>{live-script}</head><body><a id="to-form" href="/form">form</a><main>{content}</main></body></html>
end

page two-page(a:Counter, b:Counter)
    {"Two" around}<p id="asked">{told @ as int}</p>{a "a" counter}{b "b" counter}{end}
end
page all-page(c:All) {"All" around}{c "all-of-it" all-kinds}{end}
end
page form-page(f:Form) {"Form" around}{f "form" form}{end}
end

[* | n:int] -> [* | c:Counter]
word a-counter counter.new let n c:Counter in n c.n! 1 c.step! c end end

[* | x:HttpExchange] -> [*]
word home let x:HttpExchange in 1 told+! 5 a-counter 50 a-counter x resp_html two-page end end

[* | x:HttpExchange] -> [*]
word show-form let x:HttpExchange in form.new x resp_html form-page end end

[* | x:HttpExchange] -> [*]
word show-all
    all-kinds.new let x:HttpExchange c:All in
        -3 c.n! Size.medium c.size! 12 as NoteId c.id! "x\"y" c.text! 2.5 c.f! 4 c.at.x! "there" c.at.name!
        c x resp_html all-page
    end
end

[* | x:HttpExchange] -> [*]
word store let x:HttpExchange in 1 stored+! "stored" live_changed x "ok" resp_write end end

# One that asks the request, and leads back to its own page when all is right.
struct Note
    field text str
end

component note-form(x:HttpExchange, n:Note)
    <p id="who">{x req_method}</p>
    <input id="text" bind="text">{"text" live-wrong}
    <input id="more" name="more">
    <button id="put" do="put">Put</button>
end

[*, x:HttpExchange | n:Note] -> [*]
word put
    let x:HttpExchange n:Note in
        n.text@ "" streq if "text" "Write something." live_wrong ret end
        1 stored+!
        x "/note" resp_redirect
    end
end

page note-page(x:HttpExchange, n:Note)
    <!doctype html><html lang="en"><head><title>n</title>{live-script}</head><body><p id="puts">{stored @ as int}</p>{x n "note" note-form}</body></html>
end

[* | x:HttpExchange] -> [*]
word show-note let x:HttpExchange in x note-form.new x resp_html note-page end end

# Ones without a state of their own, with the request and without it.
component asking(x:HttpExchange)
    <p class="who">{x req_method} {stored @ as int}</p><button do="store-by 5">by</button><button do="to-note">note</button>
end
[*, x:HttpExchange | n:int] -> [*]
word store-by nip stored+! end
[* | x:HttpExchange] -> [*]
word to-note "/note" resp_redirect end

component bare()
    {"form" live-wrong}<button do="refuse">no</button><button do="store-one">one</button>
end
[*] -> [*]
word refuse "form" "No." live_wrong end
[*] -> [*]
word store-one 1 stored+! end

page plain-page(x:HttpExchange)
    {"Plain" around}
        {x "a" asking}
        {"b" bare}
        {"c" bare}
    {end}
end
[* | x:HttpExchange] -> [*]
word show-plain dup resp_html plain-page end

routes site
    GET  /plain      show-plain
    GET  /note       show-note
    GET  /           home
    GET  /form       show-form
    GET  /all        show-all
    POST /store      store
    GET  /live.js    live-js
    GET  /live       live-events
    POST /live       live-acts
end

global the_port
global the_server_pid

[* | key:str] -> [*]
word begin-server
    http_server_new let key:str s:HttpServer in
        s "127.0.0.1" the_port @ &site http_listen_new let l:HttpListener in
            l http_listener_open 0 assert=
            l http_listener_port the_port!
        end
        fork 0 assert= let pid in
            pid 0 == if
                1 SIGKILL 0 0 0 syscall.prctl drop
                key live_key!
                s http_run exit
            end
            pid the_server_pid!
        end
    end
end
[*] -> [*]
word end-server
    the_server_pid @ 0 > if the_server_pid @ SIGTERM kill ignore the_server_pid @ wait_code ignore 0 the_server_pid! end
end

before-each 0 the_port! 0 stored! "a key" begin-server end
after-each end-server end

[*] -> [* | url:str]
word base the_port @ "http://127.0.0.1:%d" sprintf end

# What the browser says after it loaded the page and ran the script.
[*, path:str | script:str] -> [* | said:str]
word browse
    let path:str script:str in
        "node" have? not if "needs node" skip-test end
        "case.js" script write-scratch let file:str in
            "node" cmd_new "tools/l2tests/live_browser.js" root-path cmd_arg base path s+2 cmd_arg file cmd_arg 20000 cmd_timeout run
        end
        out "FAILED" contains? if out eputs end
        err "" assert-str=
        out
    end
end

# The output of the shell's command: $U the site, $S the scratch folder; state FILE gives the first state in it.
[* | text:str] -> [* | said:str]
word shell
    let text:str in
        "curl" have? not if "needs curl" skip-test end
        "sh" cmd_new "-c" cmd_arg "state() { sed -n 's/.*name=\"live-state\" value=\"\\([^\"]*\\)\".*/\\1/p' $S/$1 | sed -n ${2:-1}p; }; cd $S; " text s+2 cmd_arg
        "U" base cmd_env "S" scratch cmd_env 20000 cmd_timeout run
        out
    end
end

# ---------------------------------------------------------------------------
#  In a browser
# ---------------------------------------------------------------------------

test "a word is called, and only its component changes"
    "/" "
        const p = $('#a').querySelector('.n'), n = b.asked.length;
        $('#a-more').click();
        await b.until(() => p.textContent === '6');
        say(p.textContent, $('#b').querySelector('.n').textContent, $('#a').querySelector('.n') === p, b.asked.slice(n).join());
        b.type('#a-step', '10');
        $('#a-more').click(); $('#a-more').click(); $('#b-more').click();
        await b.until(() => p.textContent === '26' && $('#b').querySelector('.n').textContent === '51');
        say(p.textContent, $('#b').querySelector('.n').textContent, $('#a-step').value, b.loads);
        b.yes = false; $('#a-ask').click();
        b.yes = true; $('#b-ask').click();
        await b.until(() => $('#b').querySelector('.n').textContent === '52');
        say(p.textContent, $('#b').querySelector('.n').textContent, b.questions.length);
    " browse "6 50 true POST /live #a\n26 51 10 1\n26 52 2\n" assert-str=
end

test "a wrong number: no word is called, what was typed stays"
    "/" "
        b.type('#a-step', '1x');
        $('#a-more').click();
        await b.until(() => $('.wrong'));
        say($('.wrong').textContent, $('#a').querySelector('.n').textContent, $('#a-step').value, $('#a-step').getAttribute('aria-invalid'), $('#b').querySelectorAll('.wrong').length);
        b.type('#a-step', '2');
        $('#a-more').click();
        await b.until(() => !$('.wrong'));
        say($('#a').querySelector('.n').textContent, $('#a-step').hasAttribute('aria-invalid'));
    " browse "This is no number. 5 1x true 0\n7 false\n" assert-str=
end

test "what changes on the server is shown with the state"
    "/" "
        const at = b.world.location.origin;
        $('#a-more').click();
        await b.until(() => $('#a').querySelector('.n').textContent === '6');
        await b.until(() => b.sources.length && b.sources[b.sources.length - 1].readyState === 1);
        await fetch(at + '/store', { method: 'POST' });
        await b.until(() => $('#a-stored').textContent === '1' && $('#b-stored').textContent === '1');
        say($('#a-stored').textContent, $('#b-stored').textContent, $('#a').querySelector('.n').textContent, $('#b').querySelector('.n').textContent);
    " browse "1 1 6 50\n" assert-str=
end

test "the page around it is fetched again: a component that was changed keeps its state"
    "/" "
        $('#a-more').click();
        await b.until(() => $('#a').querySelector('.n').textContent === '6');
        const asked = $('#asked').textContent, n = b.asked.length;
        b.world.live.go('/?again');
        await b.until(() => $('#asked').textContent !== asked);
        await b.until(() => b.asked.length === n + 2);
        await b.rest(50);
        say($('#a').querySelector('.n').textContent, $('#b').querySelector('.n').textContent, b.asked.slice(n).join());
        b.world.live.go('/form');
        await b.until(() => b.doc.title === 'Form');
        b.world.live.go('/');
        await b.until(() => b.doc.title === 'Two');
        say($('#a').querySelector('.n').textContent);
    " browse "6 50 GET /?again,POST /live #a\n5\n" assert-str=
end

test "a component in another has its own state"
    "/" "
        $('#a-open').click();
        await b.until(() => $('#a-in'));
        $('#a-in-ten').click();
        await b.until(() => $('.inner').textContent === '50');
        $('#a-open').click();
        await b.until(() => !$('#a-in'));
        $('#a-open').click();
        await b.until(() => $('#a-in'));
        say($('.inner').textContent);
        $('#a-in-ten').click();
        await b.until(() => $('.inner').textContent === '50');
        // (the same one to begin with: it stays; another: it goes)
        b.type('#a-step', '0'); $('#a-more').click();
        await b.until(() => b.asked.filter((x) => x.endsWith('#a-in')).length === 3);
        await b.rest(50);
        say($('.inner').textContent);
        b.type('#a-step', '1'); $('#a-more').click();
        await b.until(() => $('.inner').textContent === '6');
        say($('.inner').textContent, $('#a').querySelector('.n').textContent);
    " browse "5\n50\n6 6\n" assert-str=
end

test "a form: what is wrong, what is typed meanwhile, and what the word empties"
    "/form" "
        b.type('#title', 'ab');
        $('#word').value = 'secret';
        $('#save').click();
        await b.until(() => $('.wrong'));
        say($('.wrong').textContent, $('#title').value, $('#word').value);
        b.type('#title', 'abc');
        $('#save').click();
        await b.until(() => $('#found').textContent);
        say($('#found').textContent, '[' + $('#title').value + ']', b.doc.body.outerHTML.includes('secret\"'));
        // (typed after it was sent: it stays)
        b.type('#title', 'next');
        $('#save').click(); await b.rest(0); b.type('#title', 'later');
        await b.until(() => $('#found').textContent.startsWith('next'));
        say($('#title').value);
    " browse "Too <short>. ab secret\nabc:secret [] false\nlater\n" assert-str=
end

test "one that asks the request, and begins anew when its word led on"
    "/note" "
        const s = () => [$('#who').textContent, $('#puts').textContent, $('#text').value, $('#more').value, !!$('.wrong')].join(' ');
        b.type('#more', 'kept'); $('#put').click(); await b.until(() => $('.wrong')); say(s());
        b.type('#text', 'new'); b.world.document.activeElement = b.world.document.body;
        $('#put').click(); await b.until(() => $('#puts').textContent === '1'); say(s());
    " browse "POST 0  kept true\nGET 1   false\n" assert-str=
end

test "ones without a state"
    "press() { curl -s -D head -H 'X-Live: 1' --data-urlencode live-state=$(state a $1) --data-urlencode \"live-do=$2\" $U/live | tr -d '\\n' | sed 's/<form.*<\\/form>//; s/<button.*//; s/<[^>]*>/ /g'; echo; }
     curl -s $U/plain > a; press 1 'store-by 5'; press 2 refuse; press 3 store-one; press 1 ''; press 1 to-note; grep -i '^location' head | tr -d '\\r'
     curl -s -o /dev/null -w '%{http_code}\\n' -d live-state=$(state a 2) -d live-do=to-note $U/live
     curl -s -e $U/plain -d live-state=$(state a 2) -d live-do=refuse $U/live | grep -o 'No\\.\\|<title>Plain\\|GET 6'"
    shell "  POST 5 \n  No. \n \n  POST 6 \n\nLocation: /note\n400\n<title>Plain\nGET 6\nNo.\n" assert-str=
end

test "elsewhere, and what goes wrong in a word"
    "/" "
        $('#a-away').click();
        await b.until(() => b.doc.title === 'Form');
        say(b.world.location.pathname, b.loads, !!$('#title'));
        b.world.history.back();
        await b.until(() => b.doc.title === 'Two');
        $('#a-boom').click();
        await b.until(() => $('pre'));
        say(b.doc.body.textContent.trim(), b.world.location.pathname);
    " browse "/form 1 true\n500 Internal Server Error /\n" assert-str=
end

test "a page from before the program was another one"
    "/" "
        $('#a-more').click();
        await b.until(() => $('#a').querySelector('.n').textContent === '6');
        const state = $('#a').childNodes[0].childNodes[0]; state.value = state.value.replace(/^..../, 'AAAA');
        const n = b.asked.length;
        $('#a-more').click();
        await b.until(() => $('#a').querySelector('.n').textContent === '5');
        $('#a-more').click();
        await b.until(() => $('#a').querySelector('.n').textContent === '6');
        say($('#a').querySelector('.n').textContent, b.asked.slice(n).join(), b.loads);
    " browse "6 POST /live #a,GET /,POST /live #a 1\n" assert-str=
end

# ---------------------------------------------------------------------------
#  Without the script, and from others
# ---------------------------------------------------------------------------

test "without scripts the page is answered, with the state"
    "press() { curl -s -D head -o page -H \"Referer: $3\" --data-urlencode live-state=$(state $1 ${5:-1}) -d \"live-at=$4\" -d \"live-do=$2\" $U/live; grep -o 'class=\"n\">[0-9]*' page | tr '\\n' ' '; }
     curl -s $U/ > first; press first more \"$U/?x=y\"; grep -c 'live-at\" value=\"/?x=y\"' page; cp page second
     press second more \"$U/live\" '/?x=y'; press first more \"$U/\" '' 2; press first more 'https://example.org/form'; press first more \"$U/\" '//example.org/'; press first more \"$U/\" '/form'; echo; grep -c '<title>Form' page
     press first away \"$U/\"; grep -i '^location\\|^HTTP' head | tr -d '\\r'"
    shell "class=\"n\">6 class=\"n\">50 2\nclass=\"n\">7 class=\"n\">50 class=\"n\">5 class=\"n\">51 class=\"n\">6 class=\"n\">50 class=\"n\">6 class=\"n\">50 \n1\nHTTP/1.1 303 See Other\nLocation: /form\n" assert-str=
end

test "every kind of a value goes there and back"
    "press() { curl -s -H 'X-Live: 1' --data-urlencode live-state=$(state $1) --data-urlencode \"live-do=$2\" $3 $U/live > next; mv next $1; tr '\\n' ' ' < $1 | sed 's/.*<p id=\"all\">\\([^/]*\\)<\\/p>.*/\\1/; s/  */ /g'; echo; }
     curl -s $U/all > a; press a '' '-d on=0'; press a more-rows '-d on=1 -d on=0 -d size=large -d small=-2147483648 -d byte=255 -d id=1'; press a more-rows; press a 'takes 12 a%20%3Cb%3E%26%25 2'
     grep -o 'value=\"[a-z0-9]*\" selected\\|value=\"[a-z]*\" form=\"[^\"]*\" checked\\|value=\"1\" checked' a | tr '\\n' ' '; grep -o '^a &lt;.*<' a
     press a '' '-d small=2147483648 -d byte=256 -d n=-'; grep -o 'alert\">[^<]*' a"
    shell "-3 0 0 off medium 12 [x&quot;y] 4 there half 
-2 -2147483648 255 on large 1 [x&quot;y] 4 there half (row &lt;&amp;&gt; 0) (a b&quot;c) (-7) --7;
-1 -2147483648 255 on large 1 [x&quot;y] 4 there half (row &lt;&amp;&gt; 0)(row &lt;&amp;&gt; 1) (a b&quot;c)(a b&quot;c) (-7)(-7) --7;--7--7;
14 -2147483648 255 on large 1 [a &lt;b&gt;&amp;% and a &lt;b&gt;&amp;%] 4 there half (row &lt;&amp;&gt; 0)(row &lt;&amp;&gt; 1) (a b&quot;c)(a b&quot;c) (-7)(-7) --7;--7--7;
value=\"1\" checked value=\"large\" selected value=\"large\" form=\"all-of-it.\" checked value=\"1\" selected a &lt;b&gt;&amp;% and a &lt;b&gt;&amp;%<
14 -2147483648 255 on large 1 [a &lt;b&gt;&amp;% and a &lt;b&gt;&amp;%] 4 there half (row &lt;&amp;&gt; 0)(row &lt;&amp;&gt; 1) (a b&quot;c)(a b&quot;c) (-7)(-7) --7;--7--7;
alert\">This is no number.
alert\">It goes from -2147483648 to 2147483647.
alert\">It goes from 0 to 255.
" assert-str=
end

test "what nobody was given is refused"
    "code() { curl -s -o /dev/null -w '%{http_code} ' -H 'X-Live: 1' \"$@\" $U/live; }
     curl -s $U/ > a; curl -s $U/form > f; T=$(state a)
     code -d live-state=$T; code -d live-state=$T -d live-do=boom; code -d live-state=$T -d live-do=home; code -d live-state=$T -d live-do=save; code -d live-state=$T -d live-do=ten
     code -d live-state=${T}A; code -d live-state=A$T; code -d live-state=; code -d live-state=AAAA; code -d live-do=more; code -d 'live-state=%%'
     code -H 'Sec-Fetch-Site: cross-site' -d live-state=$T
     # one of another component, or with another word's signature
     F=$(state f); code -d live-state=$(echo $T | cut -c1-22)$(echo $F | cut -c23-)
     # each byte changed
     for i in 1 5 21 23 30 40 45; do c=$(echo $T | cut -c$i); n=A; test $c = A && n=B; code -d live-state=$(echo $T | cut -c-$((i-1)))$n$(echo $T | cut -c$((i+1))-); done"
    shell "200 500 400 400 400 409 409 400 400 400 400 403 409 409 409 409 409 409 409 409 " assert-str=
end

test "the key: the same one, another one"
    "curl -s $U/ > a" shell "" assert-str=
    end-server 0 the_port! "a key" begin-server
    "curl -s -o /dev/null -w '%{http_code}' -H 'X-Live: 1' -d live-state=$(state a) $U/live" shell "200" assert-str=
    end-server 0 the_port! "another" begin-server
    "curl -s -o /dev/null -w '%{http_code}' -H 'X-Live: 1' -d live-state=$(state a) $U/live" shell "409" assert-str=
end

# ---------------------------------------------------------------------------
#  While compiling
# ---------------------------------------------------------------------------

test-each "what is wrong with a component"
    ( "<p>{c.n@}</p><button do=\"up\">x</button>" "" "" )
    ( "<button do=\"upp\">x</button>" "no word is called upp" "13:14" )
    ( "<button do=\"up 3\">x</button>" "up takes 0 values after its state, and is given 1" "13:14" )
    ( "<button do=\"to\">x</button>" "to takes 1 values after its state, and is given 0" "13:14" )
    ( "<button do=\"to {c.n@}\">x</button>" "" "" )
    ( "<button do=\"other\">x</button>" "'other' is [* | n:int] -> [*], but a `do` of part needs one that is [*, c:S, values ...] -> [*]" "13:14" )
    ( "<button do=\"leaves\">x</button>" "'leaves' is [* | c:S] -> [* | int], but" "13:14" )
    ( "<button do=\"\">x</button>" "do=\"...\" begins with the word that is called" "13:14" )
    ( "<button do=\"{c.t@}\">x</button>" "do=\"...\" begins with the word that is called" "13:14" )
    ( "<p do=\"up\">x</p>" "do=\"...\" stands on a button, or on a field with when" "13:9" )
    ( "<input bind=\"n\" do=\"up\">" "a field calls a word when it changes" "13:6" )
    ( "<input bind=\"n\" do=\"up\" when=\"input\">" "" "" )
    ( "<input bind=\"n\" when=\"always\">" "when is \"input\"" "13:22" )
    ( "<input bind=\"m\">" "S has no field m" "13:13" )
    ( "<input bind=\"l\">" "a field of a page is a text, a number, a bool or an enum: l is 'List(int)'" "13:13" )
    ( "<input bind=\"b\">" "a bool is a checkbox, and a checkbox a bool" "13:6" )
    ( "<input type=\"checkbox\" bind=\"n\">" "a bool is a checkbox, and a checkbox a bool" "13:6" )
    ( "<input type=\"password\" bind=\"t\">" "an <input type=\"password\"> is not kept in a state" "13:6" )
    ( "<input type=\"radio\" bind=\"t\">" "a radio button has a value" "13:6" )
    ( "<input bind=\"t\" value=\"x\">" "bind=\"...\" gives the field its value" "13:6" )
    ( "<input bind=\"t\" name=\"x\">" "bind=\"...\" gives the field its name" "13:6" )
    ( "<input bind=\"{c.t@}\">" "bind=\"...\" is plain text" "13:13" )
    ( "<p bind=\"t\">x</p>" "bind=\"...\" stands on an input, a select or a textarea" "13:9" )
    ( "<p>{c \"x\" part}</p>" "<div> cannot stand in the <p>" "13:16" )
    let html:str m:str at:str in
        "bad.sl" "import web/component.sl\nstruct S\n  field n int\n  field t str\n  field b bool\n  field l List(int)\nend\n[* | c:S] -> [*]\nword up drop end\n[*, c:S | n:int] -> [*]\nword to 2drop end\ncomponent part(c:S)\n     " html
        "\nend\n[* | n:int] -> [*]\nword other drop end\n[* | c:S] -> [* | int]\nword leaves drop 1 end\nword main 0 end\n" s+3 write-scratch let p:str in
            scratch l2s-in p cmd_arg "--check" cmd_arg run
        end
        m.len 0 == if err "" assert-str= code 0 assert= ret end
        code 0 != assert-true
        err m assert-contains
        err "bad.sl:" at str_cat "\n" str_cat assert-contains
    end
end

test-each "what a state can have"
    ( "field p ptr" "'S.p' is 'ptr'" )
    ( "field s S*" "'S.s' is 'S'" )
    ( "field m Map(str int)" "'S.m' is 'Map(str int)'" )
    ( "field a int 4" "'S.a' is 'int'" )
    ( "field l List(ptr)" "'S.l' is 'List(ptr)'" )
    ( "field l List(S)" "" )
    let field:str m:str in
        "bad.sl" "import web/component.sl\nimport smap.sl\nstruct S\n  " field "\nend\ncomponent part(c:S)\n  <p>x</p>\nend\nword main 0 end\n" s+3 write-scratch let p:str in
            scratch l2s-in p cmd_arg "--check" cmd_arg run
        end
        m.len 0 == if err "" assert-str= else err "error[component-invalid]: a state has ints, bools" assert-contains err m assert-contains end
    end
end

test-each "what is wrong with one that has no state"
    ( "x:HttpExchange" "<button do=\"asks\">x</button><button do=\"to 1\">x</button>" "" )
    ( "" "<button do=\"to 1\">x</button>" "" )
    ( "" "<button do=\"to\">x</button>" "to takes 1 values, and is given 0" )
    ( "" "<button do=\"leaves\">x</button>" "'leaves' is [*] -> [* | int], but a `do` of part needs one that is [*, values ...] -> [*]" )
    ( "" "<input bind=\"n\">" "part has no state, so there is no field n" )
    ( "a:int, b:int" "<p>x</p>" "a component takes the request, if it wants to, and its state, if it has one" )
    let takes:str html:str m:str in
        "bad.sl" "import web/component.sl\n[* | x:HttpExchange] -> [*]\nword asks drop end\n[* | n:int] -> [*]\nword to drop end\n[*] -> [* | int]\nword leaves 1 end\ncomponent part(" takes
        ")\n     " html "\nend\nword main 0 end\n" s+3 s+3 write-scratch let p:str in
            scratch l2s-in p cmd_arg "--check" cmd_arg run
        end
        m.len 0 == if err "" assert-str= code 0 assert= else code 0 != assert-true err m assert-contains end
    end
end

test "a component whose words no address calls"
    "bad.sl" "import web/component.sl\nimport stdlib/web/server.sl\nimport stdlib/web/routes.sl\nstruct S\n  field n int\nend\ncomponent part(c:S)\n  <p>x</p>\nend\n[* | x:HttpExchange] -> [*]\nword home drop end\nroutes site\n  GET / home\nend\nword main 0 end\n" write-scratch let p:str in
        scratch l2s-in p cmd_arg "--check" cmd_arg run
    end
    err "no line of routes calls the words of components: POST /live live-acts" assert-contains
end
