# web/parts.sl: pieces of a list, tabs, a search, dialogs and short messages.  A small site is asked by
# curl, and the dialog's end by live_browser.js.
#
#   tools/l2tests/run.sh tools/l2tests/test_web_parts.sl

import ./support.sl
import web/parts.sl
import fmt.sl
import core/linux.sl
import process.sl

page around(x:HttpExchange)
    <!doctype html><html lang="en"><head><title>x</title>{live-script}</head><body>{x notice}<main>{content}</main></body></html>
end

page list-page(x:HttpExchange, l:List(int), more:bool)
    {x around}
        <nav>{x "/" "All" tab}{x "/other" "Other" tab}</nav>
        {x "found" "Search" search-box}
        <p id="found">{l foreach let n in}{n} {end end}</p>
        {x 3 more pager}
        {"make" "New" dialog}<form id="f" method="post" action="/new"><input name="t" id="t"></form>{end}
    {end}
end

# Eight numbers in all.
[* | x:HttpExchange] -> [*]
word numbers
    8 da_new as List(int) let x:HttpExchange l:List(int) in
        4 for i in x pager_skip i + let n in n 8 < if l n da_push l! end end end
        l 3 pager_cut let more in x l more x resp_html list-page end
        l da_free
    end
end

[* | x:HttpExchange] -> [*]
word new
    let x:HttpExchange in
        x "t" form_field drop let t:str in
            t.len 0 == if x numbers ret end
            x t resp_notice x "/" resp_redirect
        end
    end
end

[* | x:HttpExchange] -> [*]
word with let x:HttpExchange in x x "a" x "v" req_param drop req_query_with resp_write end end

routes site
    GET  /        numbers
    GET  /other   numbers
    GET  /with    with
    POST /new     new
    GET  /live.js live-js
    GET  /live    live-events
end

global the_port
global the_server_pid

before-each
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

[*] -> [* | url:str]
word base the_port @ "http://127.0.0.1:%d" sprintf end

[* | text:str] -> [* | said:str]
word shell
    let text:str in
        "curl" have? not if "needs curl" skip-test end
        "sh" cmd_new "-c" cmd_arg text cmd_arg "U" base cmd_env "S" scratch cmd_env 20000 cmd_timeout run
        err "" assert-str=
        out
    end
end

test "a list in pieces: the rest of the query stays"
    "for q in '' '?skip=3' '?q=a%26b&skip=6&x' '?skip=2&skip=3' '?skip=-3' '?skip=x' '?skip=99999999999999999999'; do curl -s \"$U/$q\" | grep -o '<p id=\"found\">[^<]*\\|<a href=\"?[^>]*>[A-Z][a-z]*'; echo; done" shell
    "<p id=\"found\">0 1 2 \n<a href=\"?skip=3\" rel=\"next\">Older\n\n<p id=\"found\">3 4 5 \n<a href=\"?\" rel=\"prev\">Newer\n<a href=\"?skip=6\" rel=\"next\">Older\n\n<p id=\"found\">6 7 \n<a href=\"?q=a%26b&amp;x&amp;skip=3\" rel=\"prev\">Newer\n\n<p id=\"found\">2 3 4 \n<a href=\"?\" rel=\"prev\">Newer\n<a href=\"?skip=5\" rel=\"next\">Older\n\n<p id=\"found\">0 1 2 \n<a href=\"?skip=3\" rel=\"next\">Older\n\n<p id=\"found\">0 1 2 \n<a href=\"?skip=3\" rel=\"next\">Older\n\n<p id=\"found\">0 1 2 \n<a href=\"?skip=3\" rel=\"next\">Older\n\n" assert-str=
end

test "one value of the query is another"
    "for q in '' '?v=1' '?v=%26%20x&a=old&b=2&a=3' '?a=1' '?%61=1&v=z&&c'; do curl -s \"$U/with$q\"; echo; done" shell
    "?\n?v=1&a=1\n?v=%26%20x&b=2&a=%26%20x\n?\n?v=z&c&a=z\n" assert-str=
end

test "the page shown is marked, and what was searched stays"
    "for p in '/?q=%22%3Cb%3E' /other; do curl -s \"$U$p\" | grep -o '<a class=\"tab.*</a>\\|<input type=\"search\"[^>]*>'; done" shell
    "<a class=\"tab\" href=\"/\" aria-current=\"page\">All</a>\n<a class=\"tab\" href=\"/other\">Other</a>\n<input type=\"search\" name=\"q\" value=\"&quot;&lt;b&gt;\" placeholder=\"Search\" aria-label=\"Search\" aria-keyshortcuts=\"/\">\n<a class=\"tab\" href=\"/\">All</a>\n<a class=\"tab\" href=\"/other\" aria-current=\"page\">Other</a>\n<input type=\"search\" name=\"q\" value=\"\" placeholder=\"Search\" aria-label=\"Search\" aria-keyshortcuts=\"/\">\n" assert-str=
end

test "a message is said once"
    "cd $S; curl -s -c j -b j --data-urlencode 't=Added <b> & \"c\"; é+%' $U/new; for i in 1 2; do curl -s -c j -b j $U/ | grep 'class=\"notice' ; echo; done" shell
    "<p class=\"notice\" role=\"status\">Added &lt;b&gt; &amp; &quot;c&quot;; é+%</p>\n\n\n" assert-str=
end

test "a dialog is closed when its form led on, and stays when it did not"
    "node" have? not if "needs node" skip-test end
    "case.js" "
        let hidden = 0; const watch = () => { $('#make').hidePopover = () => { hidden++; }; };
        watch(); $('#f').requestSubmit(); await b.until(() => !b.world.document.documentElement.hasAttribute('aria-busy')); await b.rest(100); say(hidden);
        watch(); b.type('#t', 'Done'); $('#f').requestSubmit(); await b.until(() => hidden); say(hidden);
    " write-scratch let file:str in
        "node" cmd_new "tools/l2tests/live_browser.js" root-path cmd_arg base "/" str_cat cmd_arg file cmd_arg 20000 cmd_timeout run
    end
    err "" assert-str=
    out "0\n1\n" assert-str=
end
