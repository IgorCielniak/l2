# The event stream of main.c's compiler (build/l2c): --events-stream,
# --events-filter, --events-ring, --no-events and --no-events-json, the
# compile-time words that emit events, subscribe to them and switch the
# stream, and the compiler's own events compared with the Python
# compiler's (tools/c_events_parity.py).  Each test compiles a program in
# its scratch directory.
#
#   build/l2c tools/l2tests/test_c_events.sl -o build/l2tests/test_c_events
#   build/l2tests/test_c_events

import ./support.sl
import json.sl

#cycle-event [*] -> [*, addr | len]
# Source emitting an event whose payload holds a cycle: it cannot be
# written as JSON.
word cycle-event
    "map-new list-new dup list-append \"cycle\" swap map-set \"bad.row\" swap ct-event-emit drop"
end

#prog [*, src | src_len] -> [* | cmd]
# build/l2c compiling SRC (written to prog.sl in the scratch directory)
# with no artifact, run in the scratch directory.
word prog
    "prog.sl" 2swap write-scratch
    with p pn in
        scratch l2c-in p @ pn @ cmd_arg "--no-artifact" cmd_arg "--temp-dir" cmd_arg "build" scratch-path cmd_arg
    end
end

#rows [*, name | name_len] -> [* | rows]
# The records of the JSONL stream NAME in the scratch directory, each
# parsed (a dyn_arr of JSON nodes; a line that does not parse is a 0).
word rows
    read-scratch lines
    with sl in
        16 da_new
        sl @ strlist_len for
            sl @ sl @ strlist_len r@ - strlist_get json_parse da_push
        end
    end
end

#names [* | rows] -> [* | sl]
# The event names of the records.
word names
    with rs in
        strlist_new
        rs @ da_len for
            rs @ rs @ da_len r@ - da_get "event" json_get json_str strlist_push
        end
    end
end

#has? [*, sl, addr | len] -> [* | flag]
# Whether the list holds the string.
word has?
    with sl a n in
        0
        sl @ strlist_len for
            sl @ sl @ strlist_len r@ - strlist_get a @ n @ streq if drop 1 end
        end
    end
end

#row [*, rows, event | event_len] -> [* | node]
# The last record of the event (0 when there is none), as a dictionary
# keyed by event name keeps it.
word row
    with rs a n in
        0
        rs @ da_len for
            rs @ rs @ da_len r@ - da_get
            dup "event" json_get json_str a @ n @ streq if nip else drop end
        end
    end
end

#json>s [* | node] -> [*, addr | len]
# The node written as compact JSON (a new string).
word json>s 128 strbuf_new swap json_emit strbuf_detach end

#sorted? [* | node] -> [* | flag]
# Whether every object in the node has its keys in order, and no key twice.
word sorted?
    with node in
        node @ json_type JSON_OBJECT == node @ json_type JSON_ARRAY == or not if 1 ret end
        1
        node @ json_len for
            node @ json_len r@ -
            with i in
                node @ json_type JSON_OBJECT == i @ 0 > and if
                    node @ i @ 1 - json_key_at node @ i @ json_key_at strcmp 0 >= if drop 0 end
                end
                node @ i @ json_at sorted? not if drop 0 end
            end
        end
    end
end

test "a typed projection of the stream"
    "import stdlib.sl
word setup
  map-new 7 \"seven\" map-set \"intkeys\" swap ct-event-emit drop
  \"careful\" ct-diagnostic-warning
end
compile-time setup
emit-event here
word main 0 end
" prog "--events-stream" cmd_arg "events.jsonl" cmd_arg run
    code 0 assert=
    "events.jsonl" rows
    with rs in
        rs @ da_len 0 assert>
        0 rs @ da_len for
            rs @ over da_get
            dup json_len 3 assert=
            dup "event" json_get json_type JSON_STRING assert=
            dup "timestamp_ns" json_get json_type JSON_INT assert=
            "payload" json_get 0 assert!=
            1 +
        end
        drop
        rs @ "intkeys" row "payload" json_get json>s
        "{\"entries\":[[7,\"seven\"]],\"kind\":\"Map\"}" assert-str=
        rs @ "here" row "payload" json_get "source-origin" json_get
        dup "kind" json_get json_str "SourceOrigin" assert-str=
        dup "start_line" json_get json_int 7 assert=
        "path" json_get json_str "prog.sl" scratch-path assert-str=
        rs @ "compile.diagnostic" row "payload" json_get "diagnostic" json_get
        dup "kind" json_get json_str "Diagnostic" assert-str=
        dup "code" json_get json_str "ct-warning-raised" assert-str=
        "severity" json_get json_str "warning" assert-str=
        # compact, with sorted keys: Python's json.dumps(sort_keys=True,
        # separators=(",", ":"))
        rs @ 0 da_get dup sorted? assert-true
        json>s "events.jsonl" read-scratch lines 0 strlist_get assert-str=
    end
end

test "a value the stream cannot write fails the compile"
    "import stdlib.sl\nword setup " cycle-event str_cat " end\ncompile-time setup\nword main 0 end\n" str_cat
    prog "--events-stream" cmd_arg "e.jsonl" cmd_arg run
    code 0 assert!=
    err "event-stream-output-failed" assert-contains
end

test "a resumed stream failure continues and bypasses the stream"
    "import stdlib.sl
word fixer drop ct-recovery-resume drop end
word setup
  \"compiler.error.event_stream_error\" \"fixer\" nil ct-event-subscribe drop
  " cycle-event str_cat "
  \"after.row\" nil ct-event-emit drop
end
compile-time setup
word main 0 end
" str_cat prog "--events-stream" cmd_arg "e.jsonl" cmd_arg run
    code 0 assert=
    "e.jsonl" rows names
    dup "after.row" has? assert-true
    dup "bad.row" has? assert-false
    "compiler.error.event_stream_error" has? assert-false
end

test "the stream switched off and on"
    "import stdlib.sl
word setup
  ct-event-stream-enabled? static-assert
  0 ct-event-stream-set-enabled static-assert
  ct-event-stream-enabled? 0 == static-assert
  \"hidden.row\" nil ct-event-emit drop
  1 ct-event-stream-set-enabled 0 == static-assert
  \"shown.row\" nil ct-event-emit drop
end
compile-time setup
word main 0 end
" prog "--events-stream" cmd_arg "s.jsonl" cmd_arg run
    code 0 assert=
    "s.jsonl" rows names
    dup "shown.row" has? assert-true
    "hidden.row" has? assert-false
end

test "the stream's switch without a stream"
    "import stdlib.sl
word check
  ct-event-stream-enabled? 0 == static-assert
  0 ct-event-stream-set-enabled 0 == static-assert
end
compile-time check
word main 0 end
" prog run
    code 0 assert=
    "import stdlib.sl
word check 1 ct-event-stream-set-enabled drop end
compile-time check
word main 0 end
" prog run
    code 0 assert!=
    err "event-bus-disabled" assert-contains
end

test "--no-events"
    "import stdlib.sl\nword main 0 end\n" prog "--no-events" cmd_arg run
    code 0 assert=
    "word main 0 end\n" prog "--no-events" cmd_arg "--events-stream" cmd_arg "/dev/null" cmd_arg run
    code 0 assert!=
    err "--no-events" assert-contains
    "import stdlib.sl
word h drop end on-event t
word main 0 end
" prog "--no-events" cmd_arg run
    code 0 assert!=
    err "event-bus-disabled" assert-contains
    "import stdlib.sl
word setup \"app.evt\" \"h\" nil ct-event-subscribe drop end
compile-time setup
word main 0 end
" prog "--no-events" cmd_arg run
    code 0 assert!=
    err "event-bus-disabled" assert-contains
end

test "disabled events reject subscriptions"
    "import stdlib.sl
word setup 0 ct-event-set-enabled drop \"app.evt\" nil ct-event-emit drop end
compile-time setup
word main 0 end
" prog run
    code 0 assert!=
    err "event-bus-disabled" assert-contains
end

test "--no-events-json"
    "word main 0 end\n" prog "--no-events-json" cmd_arg "--events-stream" cmd_arg "x.jsonl" scratch-path cmd_arg run
    code 0 assert!=
    err "--no-events-json" assert-contains
    "import stdlib.sl
word h drop \"handled\" puts end
word setup \"app.evt\" \"h\" nil ct-event-subscribe drop \"app.evt\" nil ct-event-emit drop end
compile-time setup
word main 0 end
" prog "--no-events-json" cmd_arg run
    code 0 assert=
    out "handled" assert-contains
end

test "--events-filter and --events-ring"
    "import stdlib.sl\nword main 0 end\n" prog
    "--events-stream" cmd_arg "events.jsonl" scratch-path cmd_arg
    "--events-filter" cmd_arg "compile.*" cmd_arg "--events-ring" cmd_arg "16" cmd_arg run
    code 0 assert=
    "events.jsonl" rows names
    with sl in
        0 sl @ strlist_len for
            sl @ over strlist_get
            2dup "compile.begin" streq -rot "compile.end" streq or assert-true
            1 +
        end
        drop
        sl @ "compile.begin" has? assert-true
        sl @ "compile.end" has? assert-true
    end
    "word main 0 end\n" prog "--events-filter" cmd_arg "compile.*" cmd_arg run
    code 0 assert!=
    err "--events-filter needs --events-stream" assert-contains
    "word main 0 end\n" prog "--events-ring" cmd_arg "-1" cmd_arg run
    err "--events-ring must be >= 0" assert-contains
end

test "compile events reach handlers"
    "import stdlib.sl
word marker 0 drop end
word counter event-payload \"word\" map-get drop \"marker\" string-equal? if \"marker call seen\" puts end end
word setup \"ct.execute.begin\" \"counter\" nil ct-event-subscribe drop end
compile-time setup
word run marker end
compile-time run
word main 0 end
" prog run
    code 0 assert=
    out "marker call seen" assert-contains
end

@timeout 300000
test "the events match the Python compiler's"
    root python-in "tools/c_events_parity.py" root-path cmd_arg run
    out+err "0 differ" assert-contains
    code 0 assert=
end
