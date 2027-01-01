# The event stream of the compiler under test (support.sl's compiler-path):
# --events-stream, --events-filter, --no-events and --no-events-json, the
# compile-time words that emit events, subscribe to them and switch the
# stream.  Each test compiles a program in its scratch directory.
#
#   selfhost/l2s tools/l2tests/test_c_events.sl -o build/l2tests/test_c_events
#   build/l2tests/test_c_events

import ./support.sl
import json.sl

# Source emitting an event whose payload holds a cycle: it cannot be
# written as JSON.
[*] -> [*, addr:ptr | len:int]
word cycle-event
    "map-new list-new dup list-append \"cycle\" swap map-set \"bad.row\" swap ct-event-emit drop"
end

# The compiler under test compiling SRC (written to prog.sl in the scratch
# directory) with no artifact, run in the scratch directory.
[*, src:ptr | src_len:int] -> [* | cmd:ptr]
word prog
    "prog.sl" 2swap write-scratch
    let p pn in
        scratch l2s-in p pn cmd_arg "--no-artifact" cmd_arg "--temp-dir" cmd_arg "build" scratch-path cmd_arg
    end
end

# The records of the JSONL stream NAME in the scratch directory, each
# parsed (a dyn_arr of JSON nodes; a line that does not parse is a 0).
[*, name:ptr | name_len:int] -> [* | rows:ptr]
word rows
    read-scratch lines
    let sl in
        16 da_new
        sl strlist_len for
            sl sl strlist_len r@ - strlist_get json_parse da_push
        end
    end
end

# The event names of the records.
[* | rows:ptr] -> [* | sl:List(str)]
word names
    let rs in
        strlist_new
        rs da_len for
            rs rs da_len r@ - da_get "event" json_get json_str strlist_push
        end
    end
end

# Whether the list holds the string.
[*, sl:List(str), addr:ptr | len:int] -> [* | bool]
word has?
    let sl a n in
        0
        sl strlist_len for
            sl sl strlist_len r@ - strlist_get a n streq if drop 1 end
        end
    end
end

# The last record of the event (0 when there is none), as a dictionary
# keyed by event name keeps it.
[*, rows:ptr, event:ptr | event_len:int] -> [* | node:any]
word row
    let rs a n in
        0
        rs da_len for
            rs rs da_len r@ - da_get
            dup "event" json_get json_str a n streq if nip else drop end
        end
    end
end

# The node written as compact JSON (a new string).
[* | node:ptr] -> [*, addr:ptr | len:int]
word json>s 128 strbuf_new swap json_emit strbuf_detach end

# Whether every object in the node has its keys in order, and no key twice.
[* | node:ptr] -> [* | bool]
word sorted?
    let node in
        node json_type JSON_OBJECT == node json_type JSON_ARRAY == or not if 1 ret end
        1
        node json_len for
            node json_len r@ -
            let i in
                node json_type JSON_OBJECT == i 0 > and if
                    node i 1 - json_key_at node i json_key_at strcmp 0 >= if drop 0 end
                end
                node i json_at sorted? not if drop 0 end
            end
        end
    end
end

test "a typed projection of the stream"
    "import stdlib.sl
word setup
  map-new 7 \"seven\" map-set \"intkeys\" swap ct-event-emit drop
  \"careful\" ct-diagnostic-warning
end compile-only
compile-time setup
emit-event here
word main 0 end
" prog "--events-stream" cmd_arg "events.jsonl" cmd_arg run
    code 0 assert=
    "events.jsonl" rows
    let rs in
        rs da_len 0 assert>
        0 rs da_len for
            rs over da_get
            dup json_len 3 assert=
            dup "event" json_get json_type JSON_STRING assert=
            dup "timestamp_ns" json_get json_type JSON_INT assert=
            "payload" json_get 0 assert!=
            1 +
        end
        drop
        rs "intkeys" row "payload" json_get json>s
        "{\"entries\":[[7,\"seven\"]],\"kind\":\"Map\"}" assert-str=
        rs "here" row "payload" json_get "source-origin" json_get
        dup "kind" json_get json_str "SourceOrigin" assert-str=
        dup "start_line" json_get json_int 7 assert=
        "path" json_get json_str "prog.sl" scratch-path assert-str=
        rs "compile.diagnostic" row "payload" json_get "diagnostic" json_get
        dup "kind" json_get json_str "Diagnostic" assert-str=
        dup "code" json_get json_str "ct-warning-raised" assert-str=
        "severity" json_get json_str "warning" assert-str=
        # compact, with sorted keys: Python's json.dumps(sort_keys=True,
        # separators=(",", ":"))
        rs 0 da_get dup sorted? assert-true
        json>s "events.jsonl" read-scratch lines 0 strlist_get assert-str=
    end
end

# A program whose compile-time word calls step 60000 times: 120000 events.
[*, body:ptr, body_len:int, handlers:ptr | handlers_len:int] -> [*, addr:ptr | len:int]
word calls-prog
    let b bn h hn in
        "import stdlib.sl\nword step 1 + end\n" h hn str_cat "word many " str_cat b bn str_cat
        " 0 60000 for step end 60000 == static-assert end compile-only\ncompile-time many\nword main 0 end\n" str_cat
    end
end

# (each event's payload is about 1 KB of compile-time memory: kept, 120000
# would be over the limit many times)
test-each "the events of compile-time calls keep no memory"
    ( "" "" "" )
    ( "a filter that leaves them out" "" "--events-filter compile.*" )
    ( "a handler of other events" "\"compile.*\" \"seen\" nil ct-event-subscribe drop" "" )
    let t tn b bn o on in
        b bn "word seen drop end compile-only\n" calls-prog
        prog "--events-stream" cmd_arg "e.jsonl" cmd_arg o on args "--ct-memory-limit" cmd_arg "8" cmd_arg run
        err "" assert-str=
        code 0 assert=
        "e.jsonl" read-scratch lines strlist_len on 0 == if 120000 assert>= else 200 assert< end
        "e.jsonl" scratch-path unlink ignore
    end
end

# (3.6 million events and more, nearly all of compile-time calls)
@timeout 1800000
test-each "the whole stream of a program with millions of events" ( "tools/lev/main.sl" ) ( "tests/general/max_stack_test.sl" )
    let p pn in
        l2s p pn root-path cmd_arg "--no-cache" cmd_arg "--no-artifact" cmd_arg "--temp-dir" cmd_arg "build" scratch-path cmd_arg
        "--events-stream" cmd_arg "/dev/null" cmd_arg 1700000 cmd_timeout run
        err "" assert-str=
        code 0 assert=
    end
end

# The payloads kept (the map, and only its string) are what they were, with
# events of other calls written before, between and after them.
test "a handler keeps events while the stream is written"
    "import stdlib.sl
import lang/ct_store.sl
word step 1 + end
word other 2 * end
word keep
  dup \"word\" event-payload-get drop \"step\" string-equal? if
    dup \"kept\" ct-store-get drop swap list-append \"kept\" swap ct-store-set
    \"word\" event-payload-get drop \"names\" ct-store-get drop swap list-append \"names\" swap ct-store-set
  else drop end
end compile-only
word check
  \"kept\" ct-store-get drop dup list-length 6 == static-assert
  6 for i in
    dup i list-get
    dup \"event\" map-get drop \"ct.execute.begin\" string-equal? static-assert
    dup \"payload\" map-get drop map-length 2 == static-assert
    \"payload\" map-get drop \"word\" map-get static-assert \"step\" string-equal? static-assert
  end
  drop
  \"names\" ct-store-get drop dup list-length 6 == static-assert
  6 for i in dup i list-get \"step\" string-equal? static-assert end
  drop
end compile-only
word many
  \"kept\" list-new ct-store-set \"names\" list-new ct-store-set
  1 500 for drop 3 other end drop
  \"ct.execute.begin\" \"keep\" nil ct-event-subscribe
  0 6 for step end drop
  ct-event-unsubscribe drop
  1 500 for drop 3 other end drop
end compile-only
compile-time many
compile-time check
word main 0 end
" prog "--events-stream" cmd_arg "e.jsonl" cmd_arg run
    err "" assert-str=
    code 0 assert=
end

# A file of 70 nested ifndef levels around a definition, an elsedef at the
# deepest.
[*] -> [*, addr:ptr | len:int]
word deep-ifdefs
    256 strbuf_new
    70 for "ifndef NOPE\n" strbuf_append end
    "word inc_value 7 end\nelsedef\nword inc_value 8 end\n" strbuf_append
    70 for "endif\n" strbuf_append end
    strbuf_detach
end

test "an import's events with more ifdef levels than 64"
    "inc.sl" deep-ifdefs write-scratch 2drop
    "import stdlib.sl
import inc.sl
word main inc_value drop 0 end
" prog "--events-stream" cmd_arg "e.jsonl" cmd_arg run
    code 0 assert=
    "e.jsonl" rows names
    dup "import.begin" has? assert-true
    "import.end" has? assert-true
end

test "a value the stream cannot write fails the compile"
    "import stdlib.sl\nword setup " cycle-event str_cat " end\ncompile-time setup\nword main 0 end\n" str_cat
    prog "--events-stream" cmd_arg "e.jsonl" cmd_arg run
    code 0 assert!=
    err "event-stream-output-failed" assert-contains
end

test "a resumed stream failure continues and bypasses the stream"
    "import stdlib.sl
word fixer drop ct-recovery-resume drop end compile-only
word setup
  \"compiler.error.event_stream_error\" \"fixer\" nil ct-event-subscribe drop
  " cycle-event str_cat "
  \"after.row\" nil ct-event-emit drop
end compile-only
compile-time setup
word main 0 end
" str_cat prog "--events-stream" cmd_arg "e.jsonl" cmd_arg run
    code 0 assert=
    "e.jsonl" rows names
    dup "after.row" has? assert-true
    dup "bad.row" has? assert-false
    "compiler.error.event_stream_error" has? assert-false
end

# (the word a rewrite made is in no file: its column was counted through
# whatever lay before its text in memory)
test "the restore point at a word a rewrite made"
    l2s "tests/ct/ct_rewrite_loop_detected.sl" root-path cmd_arg "--no-artifact" cmd_arg
    "--temp-dir" cmd_arg "build" scratch-path cmd_arg "--events-stream" cmd_arg "e.jsonl" scratch-path cmd_arg run
    code 1 assert=
    "e.jsonl" rows "compiler.error" row "payload" json_get "restore-point" json_get
    dup "lexeme" json_get json_str "b" assert-str=
    dup "line" json_get json_int 11 assert=
    "column" json_get json_int 0 assert=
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
end compile-only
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
end compile-only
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
    err "ct-event-subscribe: events are disabled for this compilation (--no-events)" assert-contains
    # (ct-event-set-enabled does not turn --no-events' events back on)
    "import stdlib.sl
word en 1 ct-event-set-enabled drop end
compile-time en
word h drop \"handled\" puts end on-event my
word fire \"my\" nil ct-event-emit drop end
compile-time fire
word main 0 end
" prog "--no-events" cmd_arg run
    code 0 assert!=
    out "handled" assert-not-contains
    err "ct-event-set-enabled: events are disabled for this compilation (--no-events)" assert-contains
    "import stdlib.sl
word off 0 ct-event-set-enabled repr puts ct-event-enabled? repr puts end compile-only
compile-time off
word main 0 end
" prog "--no-events" cmd_arg run
    code 0 assert=
    out "0\n0\n" assert-contains
end

test "disabled events reject subscriptions"
    "import stdlib.sl
word setup 0 ct-event-set-enabled drop \"app.evt\" nil ct-event-emit drop end
compile-time setup
word main 0 end
" prog run
    code 0 assert!=
    err "ct-event-emit: events are disabled (ct-event-set-enabled)" assert-contains
    "import stdlib.sl
word off 0 ct-event-set-enabled drop end
compile-time off
word h drop end on-event my
word main 0 end
" prog run
    code 0 assert!=
    err "ct-event-subscribe: events are disabled (ct-event-set-enabled)" assert-contains
end

test "--no-events-json"
    "word main 0 end\n" prog "--no-events-json" cmd_arg "--events-stream" cmd_arg "x.jsonl" scratch-path cmd_arg run
    code 0 assert!=
    err "--no-events-json" assert-contains
    "import stdlib.sl
word h drop \"handled\" puts end
word setup \"app.evt\" \"h\" nil ct-event-subscribe drop \"app.evt\" nil ct-event-emit drop end compile-only
compile-time setup
word main 0 end
" prog "--no-events-json" cmd_arg run
    code 0 assert=
    out "handled" assert-contains
end

test "--events-filter"
    "import stdlib.sl\nword main 0 end\n" prog
    "--events-stream" cmd_arg "events.jsonl" scratch-path cmd_arg
    "--events-filter" cmd_arg "compile.*" cmd_arg run
    code 0 assert=
    "events.jsonl" rows names
    let sl in
        0 sl strlist_len for
            sl over strlist_get
            2dup "compile.begin" streq -rot "compile.end" streq or assert-true
            1 +
        end
        drop
        sl "compile.begin" has? assert-true
        sl "compile.end" has? assert-true
    end
    "word main 0 end\n" prog "--events-filter" cmd_arg "compile.*" cmd_arg run
    code 0 assert!=
    err "--events-filter needs --events-stream" assert-contains
    # (an option no more)
    "word main 0 end\n" prog "--events-ring" cmd_arg "16" cmd_arg run
    code 0 assert!=
    err "--events-ring" assert-contains
end

test "compile events reach handlers"
    "import stdlib.sl
word marker 0 drop end
word counter event-payload \"word\" map-get drop \"marker\" string-equal? if \"marker call seen\" puts end end compile-only
word setup \"ct.execute.begin\" \"counter\" nil ct-event-subscribe drop end compile-only
compile-time setup
word run marker end
compile-time run
word main 0 end
" prog run
    code 0 assert=
    out "marker call seen" assert-contains
end

# ---------------------------------------------------------------------------
#  The compiler's own events on whole programs
# ---------------------------------------------------------------------------
#
# The events that name the program's own file are compared with those
# recorded in tools/l2tests/data/goldens/test_c_events.json.  Timestamps, handle ids,
# intrinsic flags, sizes of generated code, rewrite.applied's start and
# end (positions in the parser's own token list) and the positions in
# other files are left out, so the stdlib's changes do not
# change them.

# Removes the object's members whose key is not one of KEYS (separated by
# spaces).
[*, node:ptr, keys:ptr | keys_len:int] -> [*]
word keep-only
    32 split_char
    let o keys in
        0
        while dup o json_len < do
            o over json_key_at keys -rot strlist_contains? if
                1 +
            else
                o o 2 pick json_key_at json_remove 2drop
            end
        end
        drop
        keys strlist_free
    end
end

# Removes the object's members with any of KEYS (separated by spaces).
[*, node:ptr, keys:ptr | keys_len:int] -> [*]
word remove-keys
    32 split_char
    let o keys in
        keys strlist_len for
            keys keys strlist_len r@ - strlist_get
            let k kn in
                begin o k kn json_remove nip not if break end again
            end
        end
        keys strlist_free
    end
end

# Whether the node is an object whose "kind" is the string.
[*, node:ptr, kind:ptr | kind_len:int] -> [* | bool]
word kind?
    let o k kn in
        o json_type JSON_OBJECT != if 0 ret end
        o "kind" json_get dup json_type JSON_STRING != if drop 0 ret end
        json_str k kn streq
    end
end

# Whether the node stands for a handle (its id is left out).
[* | node:ptr] -> [* | bool]
word handle?
    let o in
        o "DefinitionHandle" kind? o "RewriteHandle" kind? or
        o "TokenHookHandle" kind? or o "EventSubscriptionHandle" kind? or
    end
end

# Removes from the payload (in place) what changes from run to run or
# with other files: see above.  OWN is the program's path.
[*, node:ptr, own:ptr | own_len:int] -> [*]
word clean
    let n own ownn in
        n json_type match
            [JSON_ARRAY] =>
                n json_len for j in j n swap json_at own ownn clean end
            [JSON_OBJECT] =>
                n handle? if n "kind" keep-only ret end
                n "SourceOrigin" kind? if
                    n "path" json_get dup if json_str own ownn streq else drop 0 end
                    not if n "kind path" keep-only ret end
                end
                n "timestamp_ns duration_ns restore-point-id size_bytes compile-time-intrinsic? runtime-intrinsic? emission-intrinsic?" remove-keys
                n json_len for j in j 24 * n 8 + @ + 16 + @ own ownn clean end
                n "restore-point" json_get dup json_type JSON_OBJECT == if "id pos" remove-keys else drop end
            [_] => 0 drop
        end
    end
end

# The compiler's events naming the program's own file, a line each:
# "EVENT PAYLOAD" (the payload cleaned and written as Python's json.dumps
# with sorted keys), with the root's path as <root>.
[*, program:ptr | program_len:int] -> [*, addr:ptr | len:int]
word program-events
    let p pn in
        p pn root-path
        let own ownn in
            l2s p pn cmd_arg "--no-artifact" cmd_arg "--temp-dir" cmd_arg "build" scratch-path cmd_arg
            "--events-stream" cmd_arg "events.jsonl" scratch-path cmd_arg run
            code 0 assert=
            256 strbuf_new
            "events.jsonl" read-scratch lines
            let sb sl in
                sl strlist_len for
                    sl sl strlist_len r@ - strlist_get
                    2dup own ownn contains? if
                        json_parse
                        let row in
                            row "payload" json_get
                            dup own ownn clean
                            row "event" json_get json_str
                            let pl ev evn in
                                ev evn "rewrite.applied" streq if pl "start end" remove-keys end
                                sb ev evn strbuf_append 32 strbuf_append_char
                                pl py-json strbuf_append 10 strbuf_append_char drop
                            end
                        end
                    else 2drop end
                end
                sb strbuf_str rel-root
            end
        end
    end
end

@timeout 300000
test-each "a program's own events are the recorded ones" ( "tests/fib.sl" ) ( "tests/general/let_frames.sl" )
    ( "tests/general/const_decl.sl" ) ( "tests/macros/match_repetition.sl" )
    ( "tests/ct/meta_rewrite_superpowers.sl" ) ( "tests/general/http_lib.sl" )
    ( "extra_tests/fn_dsl_test.sl" ) ( "tests/general/import_alias.sl" )
    let p pn in
        "test_c_events" p pn p pn program-events golden
    end
end
