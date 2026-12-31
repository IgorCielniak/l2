# The application that `l2 new --web` makes (examples/web/app): it is made, built, and used by a browser
# (live_browser.js) and by curl without scripts.
#
#   tools/l2tests/run.sh tools/l2tests/test_web_app.sl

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
    "127.0.0.1" ipv4_parse drop 0 1 tcp_listen let fd in
        fd 0 >= assert-true
        fd sock_local_port dup 0 > assert-true
        fd close ignore
    end
end

before-each
    "build/l2" root-path let l2:str in
        l2 cmd_new "new" cmd_arg "--web" cmd_arg "app" cmd_arg scratch cmd_cwd run
        code 0 assert=
        l2 cmd_new "build" cmd_arg "--compiler" cmd_arg "selfhost/l2s" root-path cmd_arg "app" scratch-path cmd_cwd run
        code 0 assert=
    end
    free-port the_port!
    "app/build/app" scratch-path cmd_new "127.0.0.1" cmd_arg the_port @ int>str cmd_arg scratch cmd_cwd cmd_spawn the_server_pid!
    200 for i in
        "127.0.0.1" ipv4_parse drop the_port @ tcp_connect let fd in fd 0 >= if fd close ignore break end end
        10 sleep_ms
    end
end
after-each
    the_server_pid @ 0 > if the_server_pid @ SIGTERM kill ignore the_server_pid @ wait_code ignore end
end

test "its own test passes"
    "build/l2" root-path cmd_new "test" cmd_arg "--compiler" cmd_arg "selfhost/l2s" root-path cmd_arg "app" scratch-path cmd_cwd run
    out "PASS" assert-contains
    code 0 assert=
end

test "an account, notes, and what others see, without scripts"
    "curl" have? not if "needs curl" skip-test end
    "sh" cmd_new "-c" cmd_arg "cd $S
        get() { echo $2 > $1.at; curl -s -b $1 -c $1 -L $U$2 > $1.page; tr '\\n' ' ' < $1.page | grep -o '<h1>[^<]*\\|role=.alert.>[^<]*\\|role=.status.>[^<]*\\|<span>[^<]*\\|Nothing here' | sed 's/.*>//'; echo; }
        act() { who=$1; word=$2; shift 2; curl -s -L -b $who -c $who -e $U$(cat $who.at) -d live-do=$word --data-urlencode live-state=$(sed -n 's/.*name=.live-state. value=.\\([^\\\"]*\\).*/\\1/p' $who.page) --data-urlencode live-at=$(sed -n 's/.*name=.live-at. value=.\\([^\\\"]*\\).*/\\1/p' $who.page) \"$@\" $U/live > $who.next; mv $who.next $who.page; tr '\\n' ' ' < $who.page | grep -o '<h1>[^<]*\\|role=.alert.>[^<]*\\|role=.status.>[^<]*\\|<span>[^<]*\\|Nothing here' | sed 's/.*>//'; echo; }
        get a /; get a /join; act a sign-up -d name= -d password=short; act a sign-up -d name=ann -d 'password=long enough'; echo / > a.at
        act a add -d 'text= '; act a add -d 'text=one <b>'; act a add -d text=two
        get b /join; act b sign-up -d name=Ann -d 'password=long enough'; act b sign-up -d name=bob -d 'password=long enough'; echo / > b.at
        curl -s -o /dev/null -w '%{http_code}\\n' -b b -X POST $U/notes/1/delete; curl -s -o /dev/null -w '%{http_code}\\n' -b b -X POST $U/notes/9/done
        curl -s -b a -c a -X POST $U/notes/1/done; get a '/?q=ONE'; grep -c 'aria-pressed=.true' a.page
        curl -s -b a -c a -X POST $U/notes/2/delete; get a /; get a /
    " cmd_arg "U" base cmd_env "S" scratch cmd_env 20000 cmd_timeout run
    err "" assert-str=
    out "Log in\n\nMake an account\n\nMake an account\nChoose a name.\n10 characters are the least.\n\nann\nWelcome.\nNothing here\n\nann\nWrite something first.\nNothing here\n\nann\none &lt;b&gt;\n\nann\ntwo\none &lt;b&gt;\n\nMake an account\n\nMake an account\nSomebody has this name.\n\nbob\nWelcome.\nNothing here\n\n404\n404\nann\none &lt;b&gt;\n\n1\nann\nDeleted.\none &lt;b&gt;\n\nann\none &lt;b&gt;\n\n" assert-str=
end
