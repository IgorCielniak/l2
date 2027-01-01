# stdlib/web/debug_pages.sl: `l2 run --debug` of a web application takes in what is saved in its files
# while it runs, and its pages show it.  The application is the one `l2 new --web` makes; the
# browser's side runs in live_browser.js, with node.
#
#   tools/l2tests/run.sh tools/l2tests/test_web_debug.sl

import ./support.sl
import fmt.sl
import core/linux.sl
import process.sl
import net.sl
import time.sl

global the_port
global the_server_pid

[*] -> [* | url:str]
word base the_port @ "http://127.0.0.1:%d" sprintf end

# A port that is free now.
[*] -> [* | port:int]
word free-port
    "127.0.0.1" ipv4_parse drop 0 1 tcp_listen 0 assert= let fd in

        fd sock_local_port 0 assert=
        fd close ignore
    end
end

# A shell in the application's directory: what it prints.
#   h                 the login page's heading
#   log TEXT [N]      waits until the program has said that N times
[* | script:str] -> [* | text:str]
word sh
    "U=$1; L=$2; h() { curl -s $U/login | grep -o '<h1>[^<]*'; }
     log() { for i in $(seq 700); do n=$(grep -c \"$1\" $L 2>/dev/null); test ${n:-0} -ge ${2:-1} && return; sleep 0.05; done; echo \"never said: $1\"; tail -n 30 $L; }
     " 2swap str_cat let script:str in
        "sh" cmd_new "-c" cmd_arg script cmd_arg "sh" cmd_arg base cmd_arg "log" scratch-path cmd_arg "app" scratch-path cmd_cwd 110000 cmd_timeout run
        script str_free
        err "" assert-str=
        out
    end
end

before-each
    "curl" have? not if "needs curl" skip-test end
    free-port the_port! 0 the_server_pid!
    "build/l2" root-path let l2:str in
        l2 cmd_new "new" cmd_arg "--web" cmd_arg "app" cmd_arg scratch cmd_cwd run
        code 0 assert=
        "sh" cmd_new "-c" cmd_arg "exec \"$1\" run --debug --compiler \"$2\" -- 127.0.0.1 $3 > ../log 2>&1" cmd_arg
        "sh" cmd_arg l2 cmd_arg "selfhost/l2s" root-path cmd_arg the_port @ int>str cmd_arg
        "app" scratch-path cmd_cwd cmd_spawn 0 assert= the_server_pid!
    end
    "log 'as their files are'" sh "" assert-str=
end
after-each
    the_server_pid @ 0 > if the_server_pid @ SIGTERM kill ignore the_server_pid @ wait_code ignore end
end

test "what is saved is in the running program; what is wrong is told, and the old goes on"
    "h; curl -s $U/login | grep -c '<script src=\"/-l2/debug.js\" defer></script></head>'
     sed -i 's/<h1>Log in/<h1>Come in/' src/main.sl; log 'main.sl is in'; h
     # a style that a word embeds
     echo '/* new */' >> src/style.css; log 'main.sl is in' 2; curl -s $U/style.css | tail -n 1
     # wrong HTML: told once, with its place
     sed -i 's#Come in</h1>#Come in</h2>#' src/main.sl; log '</h2>, but the <h1>'; h; grep -c 'src/main.sl:[0-9]*:' $L
     # another file is wrong too, one is mended
     echo 'word broken' >> src/data.sl; log 'unclosed definition'; sed -i 's#Come in</h2>#Go in</h1>#' src/main.sl; log 'main.sl is in' 3; h
     sed -i '/broken/d' src/data.sl; log 'data.sl is in'
     # a page and its address, in a new file
     printf 'import stdlib.sl\\nimport stdlib/web/routes.sl\\npage about-page()\\n<p>one</p>\\nend\\n[* | x:HttpExchange] -> [*]\\nword about resp_html about-page end\\n' > src/about.sl
     sed -i 's#^import ./data.sl#import ./data.sl\\nimport ./about.sl#; s#^routes site#routes site\\n    GET /about about#' src/main.sl; log 'main.sl is in' 4; curl -s $U/about; echo
     sed -i 's/one/two/' src/about.sl; log 'about.sl is in'; curl -s $U/about; echo; grep -c 'building it anew' $L"
    sh "<h1>Log in\n1\n<h1>Come in\n/* new */\n<h1>Come in\n1\n<h1>Go in\n<p>one</p>\n<p>two</p>\n0\n" assert-str=
end

test "a change that a running program cannot take builds it anew, and it starts again"
    "sed -i 's/^    field to str .*/    field more int\\n&/; s/<h1>Log in/<h1>Come in/' src/main.sl; log 'as their files are' 2; h; grep -c 'building it anew' $L
     # one that cannot be built: the program goes on
     sed -i 's/^    field more int/    field to int/; s/<h1>Come in/<h1>Go in/' src/main.sl; log 'error'; h
     sed -i 's/^    field to int/    field less int/' src/main.sl; log 'as their files are' 3; h"
    sh "<h1>Come in\n1\n<h1>Come in\n<h1>Go in\n" assert-str=
    # (it is the same process)
    the_server_pid @ 0 kill 0 assert=
end

@timeout 130000
test "the browser shows the page again, and what is wrong over it"
    "node" have? not if "needs node" skip-test end
    "app/b.js" scratch-path "
        const fs = b.world.fs, main = 'src/main.sl', edit = (from, to) => fs.writeFileSync(main, fs.readFileSync(main, 'utf8').replace(from, to));
        const long = async (f) => { for (let i = 0; i < 20; i++) if (await b.until(f)) return true; return false; };
        const box = () => b.doc.documentElement.childNodes.find((n) => n.hasAttribute && n.hasAttribute('data-debug'));
        await b.until(() => b.heard.length);
        b.type('input[autocomplete=\"username\"]', 'ann');
        edit('<h1>Log in', '<h1>Come in');
        say(await long(() => $('h1').textContent === 'Come in'), $('input[autocomplete=\"username\"]').value, b.loads);
        edit('Come in</h1>', 'Come in</h2>');
        say(await long(box), /<\\/h2>, but the <h1>/.test(box().textContent), $('h1').textContent);
        edit('Come in</h2>', 'Go in</h1>');
        say(await long(() => !box() && $('h1').textContent === 'Go in'), b.loads);
        edit('field to str ', 'field more int\\n    field to str ');
        say(await long(() => b.loads === 2), $('h1').textContent);
    " file_write ignore
    "node" cmd_new "tools/l2tests/live_browser.js" root-path cmd_arg "/login" base 2swap str_cat cmd_arg "app/b.js" scratch-path cmd_arg "app" scratch-path cmd_cwd 110000 cmd_timeout run
    err "" assert-str=
    out "true ann 1\ntrue true Come in\ntrue 1\ntrue Go in\n" assert-str=
end
