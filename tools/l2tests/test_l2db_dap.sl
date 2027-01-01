# test_l2db_dap - l2db as a debug adapter (tools/db/dap.sl, `l2 db --dap`):
# a client of the Debug Adapter Protocol starts it, asks what editors ask, and
# checks each message, its own too, against the protocol's schema
# (dap_schema.json, parts of the published one).  A file built and launched,
# breakpoints of all kinds, steps, values opened and changed, errors, going
# back, requests while the program runs, one attached to, one in the client's
# terminal, a core file, memory and instructions, what goes wrong.

import ./tools_support.sl
import ./db_target.sl
import poll.sl
import json.sl
import lsp.sl
import lang/short_circuit.sl

global __db_tool            # the debugger this test built (a path), or 0
global g_a                  # the adapter's pid, its input and output
global g_a_in
global g_a_out
global g_a_buf              # what came of it (a strbuf)
global g_seq                # the last request's number
global g_events             # events come and not looked at yet (a dyn_arr of nodes)
global g_schema             # the protocol's definitions
global g_last               # the answer or event asked for last

# ---------------------------------------------------------------------------
#  The client
# ---------------------------------------------------------------------------

# JSON written with ' for its quotes and ~ for the scratch directory.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word js "'" "\"" replace "~" scratch replace end

[*, path:ptr, path_len:int, what:ptr | what_len:int] -> [*]
word complain
    let pa pn a n in "the message " g_last @ dup if json_to_str else drop "" end str_cat ": " str_cat pa pn str_cat " " str_cat a n str_cat fail-test end
end

[*, node:ptr, name:ptr | len:int] -> [* | bool]
word type-ok?
    let v a n in
        v json_type
        let t in
            a n match
                ["object"] => t JSON_OBJECT ==
                ["array"] => t JSON_ARRAY ==
                ["string"] => t JSON_STRING ==
                ["integer"] => t JSON_INT ==
                ["number"] => t JSON_INT == t JSON_NUMBER == or
                ["boolean"] => t JSON_BOOL ==
                ["null"] => t JSON_NULL ==
                [_] => 0
            end
        end
    end
end

# The node is as the schema says; a member the schema does not know is a
# mistake too.
[*, node:ptr, schema:ptr, path:ptr | path_len:int] -> [*]
word check-shape
    let v s pa pn in
        s "$ref" json_get let r in r if v g_schema @ r json_str json_get pa pn check-shape ret end end
        s "type" json_get let t in
            t json_type JSON_STRING == if v t json_str type-ok? not if pa pn "is not " t json_str str_cat complain end end
            t json_type JSON_ARRAY == if
                0 t json_len for i in v t i json_at json_str type-ok? or end
                not if pa pn "is of a type not allowed" complain end
            end
        end
        s "enum" json_get let e in
            e if
                0 e json_len for i in e i json_at json_str v json_str streq or end
                not if pa pn "is not one of the names allowed" complain end
            end
        end
        s "required" json_get let q in
            q json_len for i in
                v q i json_at json_str json_get not if pa pn "has no " q i json_at json_str str_cat complain end
            end
        end
        s "properties" json_get let ps in
            ps and-if v json_type JSON_OBJECT == end if
                v json_len for i in
                    v i json_key_at let ka kn in
                        ps ka kn json_get dup not if pa pn "has a member nobody knows: " ka kn str_cat complain end
                        v i json_at swap pa pn "." str_cat ka kn str_cat check-shape
                    end
                end
            end
        end
        s "items" json_get let it in
            it if v json_len for i in v i json_at it pa pn "[]" str_cat check-shape end end
        end
    end
end

# setBreakpoints, Response: SetBreakpointsResponse.
[*, name:ptr, name_len:int, ending:ptr | ending_len:int] -> [*, addr:ptr | len:int]
word def-name
    let a n ea en in
        a n ea en str_cat let ra rn in ra ra u8@ 32 - u8! ra rn end
    end
end

# A message of the adapter's is one the protocol has.
[* | node:ptr] -> [*]
word check-message
    let m in
        m g_last!
        m "type" json_get json_str match
            ["event"] => m "event" json_get json_str "Event" def-name
            ["request"] => m "command" json_get json_str "Request" def-name
            [_] =>
                m "success" json_get json_bool if m "command" json_get json_str "Response" def-name else "ErrorResponse" end
        end
        let a n in
            g_schema @ a n json_get let s in
                # (Response is the shape of an answer without a body of its own)
                s not if "" "is of a kind the protocol has not: " a n str_cat complain end
                m s a n check-shape
            end
        end
    end
end

[* | node:ptr] -> [*]
word send-node lsp_frame let a n in g_a_in @ a n write_all 0 assert= end end

# A request sent (its arguments with js).
[*, command:ptr, command_len:int, arguments:ptr | arguments_len:int] -> [* | seq:any]
word ask-start
    let ca cn aa an in
        1 g_seq+!
        aa an js json_parse let args in
            args 0 assert!=
            g_schema @ ca cn "Arguments" def-name json_get dup not if drop g_schema @ ca cn "RequestArguments" def-name json_get end
            let s in
                # (launch's and attach's are the adapter's own)
                s ca cn "launch" streq ca cn "attach" streq or not and if args g_last! args s ca cn check-shape end
            end
            json_new_object "seq" g_seq @ json_new_int json_set "type" "request" json_new_str json_set
            "command" ca cn json_new_str json_set "arguments" args json_set send-node
        end
        g_seq @
    end
end

# The adapter's next message, checked.
[*] -> [* | node:ptr]
word next-message
    begin
        g_a_buf @ strbuf_str lsp_frame_find
        let start size in
            start 0 >= and-if start size + g_a_buf @ strbuf_len <= end if
                g_a_buf @ strbuf_str drop let a in
                    a start + size json_parse
                    a start + size + g_a_buf @ strbuf_len start size + - str_copy
                    let m ra rn in
                        g_a_buf @ strbuf_reset ra rn strbuf_append g_a_buf!
                        m 0 assert!= m check-message m ret
                    end
                end
            end
        end
        g_a_out @ POLLIN 60000 wait_fd ignore not if "the adapter says nothing for a minute" fail-test end
        g_a_buf @ 65536 strbuf_reserve g_a_buf!
        g_a_out @ g_a_buf @ strbuf_data g_a_buf @ strbuf_len + 65536 syscall.read
        dup 0 <= if drop "the adapter ended" fail-test end
        g_a_buf @ 8 + swap +!
    again
end

# Waits for the answer: g_last.
[* | seq:int] -> [*]
word answer-to
    let seq in
        begin
            next-message let m in
                m "type" json_get json_str "response" streq m "request_seq" json_get json_int seq == and if m g_last! ret end
                g_events @ m da_push g_events!
            end
        again
    end
end

# A request that succeeds: its answer is g_last.
[*, command:ptr, command_len:int, arguments:ptr | arguments_len:int] -> [*]
word ask
    ask-start answer-to
    g_last @ "success" json_get json_bool not if "" "is a refusal" complain end
end

# A request that is refused, for that reason.
[*, command:ptr, command_len:int, arguments:ptr, arguments_len:int, why:ptr | why_len:int] -> [*]
word refused
    let ca cn aa an wa wn in
        ca cn aa an ask-start answer-to
        g_last @ "success" json_get json_bool assert-false
        g_last @ "message" json_get json_str wa wn assert-contains
    end
end

# (a request of the adapter's too: runInTerminal)
[*, node:ptr, name:ptr | name_len:int] -> [* | bool]
word is-event?
    let m a n in m "event" json_get json_str a n streq m "type" json_get json_str "request" streq m "command" json_get json_str a n streq and or end
end

# Waits for the event: g_last.  Those before it stay for later.
[*, name:ptr | name_len:int] -> [*]
word event
    let a n in
        g_events @ da_len for i in
            g_events @ i da_get let m in m a n is-event? if g_events @ i da_remove 2drop m g_last! ret end end
        end
        begin
            next-message let m in
                m a n is-event? if m g_last! ret end
                # (it will not come)
                m "success" json_get dup if json_bool not end if "" "came, not the event " a n str_cat complain end
                g_events @ m da_push g_events!
            end
        again
    end
end

[*, reason:ptr | reason_len:int] -> [*]
word stopped "stopped" event "reason" 2swap said-body end

# What came as output of the category so far (taken).
[*, category:ptr | category_len:int] -> [*, addr:ptr | len:int]
word output-of
    let ca cn in
        256 strbuf_new 0
        let sb i in
            while i g_events @ da_len < do
                g_events @ i da_get let m in
                    m "output" is-event? and-if m "body" json_get "category" json_get json_str ca cn streq end if
                        sb m "body" json_get "output" json_get json_str strbuf_append sb! g_events @ i da_remove 2drop
                    else 1 i+! end
                end
            end
            sb strbuf_detach
        end
    end
end

# variables.0.name of a node.
[*, node:ptr, path:ptr | path_len:int] -> [* | node:ptr]
word at-path
    let m pa pn in
        pn 0 == if m ret end
        pa pn "." split let f in
            f strlist_len for i in
                f i strlist_get let a n in a n parse_int let k ok in m ok if k json_at else a n json_get end m! end end
            end
            m
        end
    end
end

# A value of the last message's body: a string's text, else its JSON ("":
# there is none).
[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word body
    g_last @ "body" json_get -rot at-path
    dup if dup json_type JSON_STRING == if json_str else json_to_str end else drop "" end
end

[*, path:ptr, path_len:int, text:ptr | text_len:int] -> [*]
word said-body let pa pn a n in pa pn body a n assert-str= end end

[*, path:ptr | path_len:int] -> [* | n:int]
word body-int body parse_int drop end

# The adapter started, and initialize asked.
[*] -> [*]
word adapter
    "tools/l2tests/dap_schema.json" root-path file_read 0 assert= json_parse "definitions" json_get g_schema!
    8 da_new g_events! 4096 strbuf_new g_a_buf! 0 g_seq!
    __db_tool "l2db" _sup_tool dup strlen cmd_new "--dap" cmd_arg "l2" root-path cmd_arg
    scratch cmd_cwd cmd_tied "NO_COLOR" "1" cmd_env "XDG_CACHE_HOME" ".cache" scratch-path cmd_env "L2_COMPILER" "l2s" cmd_env
    cmd_spawn_pipes 0 assert= g_a_out! g_a_in! g_a!
    g_a @ 0 assert>
    "initialize" "{'adapterID':'l2','supportsRunInTerminalRequest':true,'supportsVariableType':true}" ask
end

# launch, the breakpoints (a request's arguments; "": none) of p.sl, and
# configurationDone; launch is answered.
[*, arguments:ptr, arguments_len:int, before:ptr | before_len:int] -> [*]
word launch
    let aa an ba bn in
        "launch" aa an ask-start let seq in
            "initialized" event
            bn if "setBreakpoints" "{'source':{'path':'~/p.sl'},'breakpoints':" ba bn str_cat "}" str_cat ask end
            "setExceptionBreakpoints" "{'filters':['uncaught','check']}" ask
            "configurationDone" "{}" ask
            g_events @ da_len for i in g_events @ i da_get "request_seq" json_get json_int seq == if ret end end
            seq answer-to
            g_last @ "success" json_get json_bool assert-true
        end
    end
end

# disconnect: the adapter ends.
[*] -> [*]
word goodbye
    "disconnect" "{}" ask
    g_a @ wait_code 0 assert=
    g_a_in @ close ignore g_a_out @ close ignore
end

# Where thread 1 is: "WORD LINE".
[*, text:ptr | text_len:int] -> [*]
word top-is
    "stackTrace" "{'threadId':1,'levels':1}" ask
    "stackFrames.0.name" body " " str_cat "stackFrames.0.line" body str_cat 2swap assert-str=
end

# The n-th scope of thread 1's frame.
[*, frame:int | n:int] -> [* | ref:int]
word scope
    let f n in
        "scopes" "{'frameId':" 256 f + int>s str_cat "}" str_cat ask
        "scopes." n int>s str_cat ".variablesReference" str_cat body-int
    end
end

[* | ref:int] -> [*]
word children let r in "variables" "{'variablesReference':" r int>s str_cat "}" str_cat ask end end

# The last variables: "name=value|...".
[*] -> [*, addr:ptr | len:int]
word shown
    256 strbuf_new "variables" body json_parse
    let sb l in
        l json_len for i in
            i if sb "|" strbuf_append sb! end
            sb l i json_at "name" json_get json_str strbuf_append "=" strbuf_append l i json_at "value" json_get json_str strbuf_append sb!
        end
        sb strbuf_detach
    end
end

[*, ref:int, name:ptr, name_len:int, value:ptr | value_len:int] -> [*, arguments:ptr | len:int]
word set-to
    let r na nn va vn in
        "{'variablesReference':" r int>s str_cat ",'name':'" str_cat na nn str_cat "','value':'" str_cat va vn str_cat "'}" str_cat
    end
end

# What evaluate says in thread 1's innermost frame.
[*, expression:ptr, len:int, context:ptr, context_len:int, value:ptr | value_len:int] -> [*]
word value-is
    let ea en ca cn va vn in
        "evaluate" "{'frameId':256,'context':'" ca cn str_cat "','expression':'" str_cat ea en str_cat "'}" str_cat ask
        "result" va vn said-body
    end
end

# A line in the console.
[*, line:ptr | len:int] -> [*]
word typed let a n in "evaluate" "{'context':'repl','expression':'" a n str_cat "'}" str_cat ask end end

[*] -> [*]
word go-on "continue" "{'threadId':1}" ask end

# ---------------------------------------------------------------------------
#  The programs
# ---------------------------------------------------------------------------

const PROG "import stdlib.sl no-effects
import lang/enum.sl
import lang/gvars.sl
import except.sl

enum Color red green blue end
struct Point field x int field y int end
struct Box
    field name ptr field name_len int
    field pos Point field tags u8 4 field w f64 field next Box*
end
global g_n

word twice
    2 *
end

word look
    let b:Box c:Color in
        b drop
        c drop
    end
end noinline

word sum
    0 3 for i in
        i twice +
    end
end

word boom
    let e in
        e throw
    end
end

word main
    Box.size alloc Box.size alloc let b:Box d:Box in
        b Box.size 0 memset_bytes d Box.size 0 memset_bytes
        \"first\" b.name_len! b.name! \"żółw\" d.name_len! d.name!
        3 b.pos.x! 4 b.pos.y! 1.5 b.w! d b.next! 2 9 b.tags![]
        b Color.green look
        sum g_n! g_n @ puti cr
        \"err\\n\" ewrite_buf
        argc 1 > if 1 argv@ dup strlen puts end
        \"text\" 77
        drop 2drop
        argc 1 > if
            try 2 boom catch drop end
            7 boom
        end
    end
    5
end
"

# PROG as p.sl in the scratch directory, built with --debug and the options as p.
[*, options:ptr | options_len:int] -> [*]
word prog-built "p.sl" PROG write-scratch 2drop "p.sl --debug -O0 --no-cache -o p " 2swap str_cat comp ok end

# ---------------------------------------------------------------------------

test "a source file built and launched: breakpoints, a log point, stack, values, steps, its output and end"
    "selfhost/l2s" root-path "the l2 entry point's compiler" require
    "p.sl" PROG write-scratch 2drop
    adapter
    "supportsStepBack" "true" said-body
    "exceptionBreakpointFilters.0.filter" "uncaught" said-body
    "{'program':'p.sl','cwd':'~'}"
    "[{'line':20},{'line':27,'condition':'i 1 =='},{'line':15,'logMessage':'twice of {dup} {what'},{'line':999}]" launch
    "breakpoint" stopped
    "threads" "{}" ask "threads.0.name" "main" said-body
    "stackTrace" "{'threadId':1}" ask
    "stackFrames.0.name" "look" said-body "stackFrames.0.line" "20" said-body "stackFrames.0.source.path" "~/p.sl" js said-body
    "stackFrames.1.name" "main" said-body "stackFrames.1.line" "42" said-body "totalFrames" "3" said-body
    0 0 scope children
    shown "c=Color.green|b=Box(name: \"first\", name_len: 5, pos: Point(x: 3, y: 4), tags: [0, 0, 9, 0], w: 1.5, next: 0x" assert-starts-with
    "variables.1.type" "Box" said-body
    "variables.1.variablesReference" body-int children
    shown "name=\"first\"|name_len=5|pos=Point(x: 3, y: 4)|tags=[0, 0, 9, 0]|w=1.5|next=Box(name: \"żółw\", name_len: 7" assert-starts-with
    "variables.2.variablesReference" body-int "variables.3.variablesReference" body-int "variables.5.variablesReference" body-int
    let pos tags next in
        pos children shown "x=3|y=4" assert-str= "variables.1.evaluateName" "b.pos.y@" said-body
        tags children shown "[0]=0|[1]=0|[2]=9|[3]=0" assert-str=
        "variables.2.evaluateName" body "watch" "9" value-is
        "variables" "{'variablesReference':" tags int>s str_cat ",'start':2,'count':1}" str_cat ask shown "[2]=9" assert-str=
        next children shown "name=\"żółw\"|name_len=7|" assert-starts-with
    end
    "b.pos.y@" "hover" "4" value-is
    "b" "watch" "Box(name: \"first\"" let a n in "evaluate" "{'frameId':256,'context':'watch','expression':'b'}" ask "result" body a n assert-starts-with 2drop 2drop end
    "evaluate" "{'frameId':256,'context':'hover','expression':'dup'}" "not a value's name" refused
    "b.pos.x@ 10 *" "repl" "30" value-is
    "where" typed "result" body "#0  look at p.sl:20\n#1  main at p.sl:42" assert-contains
    "evaluate" "{'context':'repl','expression':'s'}" "unknown word 's'" refused
    "stepOut" "{'threadId':1}" ask "step" stopped "main 43" top-is
    "next" "{'threadId':1}" ask "breakpoint" stopped "sum 27" top-is
    "i" "watch" "1" value-is
    "console" output-of "twice of 0 {what\n" assert-str=
    "stepIn" "{'threadId':1}" ask "step" stopped "twice 15" top-is
    go-on
    "terminated" event
    "stdout" output-of "6\n" assert-str= "stderr" output-of "err\n" assert-str= "console" output-of "twice of 1 {what\ntwice of 2 {what\n" assert-str=
    "exited" event "exitCode" "5" said-body
    goodbye
end

test "breakpoints: what the client is told of them, on a word, with a count of hits, taken away"
    "" prog-built
    adapter
    "launch" "{'program':'~/p'}" ask-start drop
    "initialized" event
    "setBreakpoints" "{'source':{'path':'~/p.sl'},'breakpoints':[{'line':14},{'line':999},{'line':27,'hitCondition':'3'},{'line':15,'hitCondition':'often'}]}" ask
    "breakpoints.0.verified" "true" said-body "breakpoints.0.line" "15" said-body
    "breakpoints.1.verified" "false" said-body "breakpoints.1.message" "there is no code on this line or after it" said-body
    "breakpoints.3.message" body "it stops each time" assert-contains
    "breakpoints.2.id" body-int let id in
        "setBreakpoints" "{'source':{'path':'~/p.sl'},'breakpoints':[{'line':27,'hitCondition':'3'}]}" ask
        # (one that was there keeps its number)
        "breakpoints.0.id" body-int id assert=
        "setBreakpoints" "{'source':{'path':'~/other.sl'},'breakpoints':[{'line':3}]}" ask
        "breakpoints.0.message" "the program has no code from this file" said-body
        "setFunctionBreakpoints" "{'breakpoints':[{'name':'look'},{'name':'nosuch'}]}" ask
        "breakpoints.0.line" "19" said-body "breakpoints.1.message" body "no word or macro of this name" assert-contains
        "configurationDone" "{}" ask
        "function breakpoint" stopped "look 19" top-is
        go-on "breakpoint" stopped "hitBreakpointIds.0" body-int id assert= "i" "watch" "2" value-is
    end
    "setBreakpoints" "{'source':{'path':'~/p.sl'},'breakpoints':[]}" ask
    go-on "exited" event
    goodbye
end

test "values changed: a local, fields, an enum by its name, a float, stack cells; what cannot be"
    "" prog-built
    adapter
    "{'program':'~/p'}" "[{'line':20},{'line':47}]" launch
    "breakpoint" stopped
    0 0 scope let locals in
        "setVariable" locals "c" "Color.blue" set-to ask "value" "Color.blue" said-body
        "setVariable" locals "c" "red" set-to ask "value" "Color.red" said-body
        "setVariable" locals "nosuch" "1" set-to "no such local" refused
        "setVariable" locals "c" "1 0 /" set-to "a division by 0" refused
        locals children "variables.1.variablesReference" body-int let box in
            "setVariable" box "w" "3" set-to ask "value" body "3.0" assert-str=
            "setVariable" box "name_len" "2" set-to ask
            "setVariable" box "name_len" "1.5" set-to "a float has no place there" refused
            "setVariable" box "pos" "1" set-to "its parts can be set" refused
            box children shown "name=\"fi\"|name_len=2|" assert-starts-with
            "variables.3.variablesReference" body-int let tags in "setVariable" tags "[1]" "300" set-to ask "value" "44" said-body tags children shown "[0]=0|[1]=44|[2]=9|[3]=0" assert-str= end
        end
    end
    "setExpression" "{'frameId':256,'expression':'b.pos.x@','value':'b.pos.y@ 1 +'}" ask "value" "5" said-body
    "setExpression" "{'frameId':256,'expression':'1 2 +','value':'3'}" "no place in the memory" refused
    go-on "breakpoint" stopped
    # (the text's address, its length over it, and what is on top)
    0 1 scope let cells in
        cells children shown "[0]=77|[1]=4|[2]=" assert-starts-with shown " \"text\"" assert-ends-with
        "setVariable" cells "[0]" "g_n @ 1 +" set-to ask "value" "7" said-body
        "setVariable" cells "[9]" "1" set-to "no such cell" refused
        go-on "exited" event
        "variables" "{'variablesReference':" cells int>s str_cat "}" str_cat "no such variable" refused
    end
    goodbye
end

test "errors: thrown, uncaught, a signal with its address, a failed check"
    "" prog-built
    adapter
    "launch" "{'program':'~/p','args':['x']}" ask-start drop "initialized" event
    "setExceptionBreakpoints" "{'filters':['uncaught'],'filterOptions':[{'filterId':'throw','condition':'dup 2 =='}]}" ask
    "configurationDone" "{}" ask
    "exception" stopped "text" "error thrown: 2 (No such file or directory)" said-body
    "exceptionInfo" "{'threadId':1}" ask "breakMode" "always" said-body
    "stackTrace" "{'threadId':1}" ask
    "stackFrames.0.presentationHint" "subtle" said-body "stackFrames.1.name" "boom" said-body "stackFrames.1.line" "33" said-body
    go-on "exception" stopped
    "exceptionInfo" "{'threadId':1}" ask
    "exceptionId" "uncaught error" said-body "breakMode" "unhandled" said-body "description" "uncaught error: 7 (Argument list too long)" said-body
    go-on "exited" event "exitCode" "70" said-body "stderr" output-of "uncaught error: " assert-contains
    goodbye
    "bad.sl" "import stdlib.sl\nword few drop drop drop drop end noinline\nword main argc 1 > if few few few else 16 @ drop end 0 end\n" write-scratch 2drop
    "bad.sl --debug -O0 --no-cache -o bad" comp ok
    adapter "{'program':'~/bad'}" "" launch
    "exception" stopped "text" "SIGSEGV: address 0x10, where nothing is mapped" said-body "main 3" top-is
    "exceptionInfo" "{'threadId':1}" ask "exceptionId" "SIGSEGV" said-body
    go-on "exited" event "exitCode" "139" said-body goodbye
    adapter "{'program':'~/bad','args':['x']}" "" launch
    "exception" stopped "text" "the data stack has fewer cells than the word takes" said-body
    "stackTrace" "{'threadId':1}" ask "stackFrames.1.name" "few" said-body
    go-on "exited" event "exitCode" "134" said-body goodbye
end

test "going back: stepBack, reverseContinue, the start and the end; only what was recorded"
    "" prog-built
    adapter
    "{'program':'~/p','record':true}" "[{'line':20},{'line':15}]" launch
    "breakpoint" stopped go-on "breakpoint" stopped go-on "breakpoint" stopped go-on "breakpoint" stopped
    go-on "pause" stopped "description" body "The program is about to end with exit code 5" assert-starts-with
    "stdout" output-of "6\n" assert-str=
    "reverseContinue" "{'threadId':1}" ask "breakpoint" stopped "twice 15" top-is
    # (over the calls before it, not into them)
    "stepBack" "{'threadId':1}" ask "step" stopped "sum 27" top-is "i" "watch" "2" value-is
    "stepBack" "{'threadId':1,'granularity':'instruction'}" ask "step" stopped
    "reverseContinue" "{'threadId':1}" ask "breakpoint" stopped "reverseContinue" "{'threadId':1}" ask "breakpoint" stopped "twice 15" top-is
    "reverseContinue" "{'threadId':1}" ask "breakpoint" stopped "look 20" top-is
    "setVariable" 0 0 scope "c" "red" set-to "the program is recorded" refused
    "last-write b.pos.y@" typed "data breakpoint" stopped "main 41" top-is
    "reverseContinue" "{'threadId':1}" ask "step" stopped "description" "The start of the recording" said-body
    go-on "breakpoint" stopped "look 20" top-is
    # (nothing is written twice)
    "stdout" output-of "" assert-str=
    goodbye
    adapter
    "{'program':'~/p'}" "[{'line':20}]" launch
    "capabilities" event "capabilities.supportsStepBack" "false" said-body
    "breakpoint" stopped
    "stepBack" "{'threadId':1}" "nothing is recorded" refused
    "record" typed
    "capabilities" event "capabilities.supportsStepBack" "true" said-body
    "next" "{'threadId':1}" ask "step" stopped "look 21" top-is
    "stepBack" "{'threadId':1}" ask "step" stopped "look 20" top-is
    # (by the commands, for clients without a button for it)
    "next" typed "step" stopped "look 21" top-is "rnext" typed "step" stopped "look 20" top-is
    goodbye
end

const LOOP "import stdlib.sl
import lang/gvars.sl
import time.sl
global g_n
word tick
    1 g_n+!
    1 sleep_ms
end noinline
word main
    \"FOO\" getenv drop puts \"BAR\" getenv nip nip puti cr
    64 alloc let b in 0 b 64 syscall.read b swap write_buf end
    \"ready\" puts
    begin tick again
    0
end
"

# Waits until its output has the text.
[*, text:ptr | text_len:int] -> [*]
word output-has
    let a n in
        256 strbuf_new let sb in
            begin
                "output" event sb "output" body strbuf_append sb!
                sb strbuf_str a n contains? if ret end
            again
        end
    end
end

test "while it runs: the threads, breakpoints set, pause; other requests are refused; disconnect ends it"
    "p.sl" LOOP write-scratch 2drop "p.sl --debug -O0 --no-cache -o p" comp ok
    adapter
    "{'program':'~/p','env':{'FOO':'of the client','BAR':null},'stopOnEntry':true}" "" launch
    "entry" stopped "main 10" top-is
    go-on "of the client\n0\nready\n" output-has
    "threads" "{}" ask "threads.0.id" "1" said-body
    "stackTrace" "{'threadId':1}" "notStopped" refused
    "evaluate" "{'expression':'g_n'}" "notStopped" refused
    "setBreakpoints" "{'source':{'path':'~/p.sl'},'breakpoints':[{'line':6,'hitCondition':'% 5'}]}" ask "breakpoints.0.verified" "true" said-body
    "breakpoint" stopped "evaluate" "{'expression':'g_n @','context':'watch'}" ask "result" body-int let n in
        go-on "breakpoint" stopped "evaluate" "{'expression':'g_n @','context':'watch'}" ask "result" body-int n - 5 assert=
    end
    "setBreakpoints" "{'source':{'path':'~/p.sl'},'breakpoints':[]}" ask
    go-on
    "pause" "{'threadId':1}" ask "pause" stopped
    "until 6" typed "step" stopped "tick 6" top-is
    go-on
    "process" event "systemProcessId" body-int as Pid let pid in
        goodbye
        pid 0 kill 0 assert<
    end
end

test "attach: a program that runs, its threads; it goes on when the client leaves"
    "--debug -O0" target-build target-start
    adapter
    "attach" "{'pid':" g_target @ int>s str_cat "}" str_cat ask-start let seq in
        "initialized" event
        "setFunctionBreakpoints" "{'breakpoints':[{'name':'tick'}]}" ask
        "configurationDone" "{}" ask
    end
    "function breakpoint" stopped "threadId" body-int let id in
        id 1 assert>
        "threads" "{}" ask "threads.2.name" "thread 3" said-body
        "stackTrace" "{'threadId':" id int>s str_cat "}" str_cat ask "stackFrames.0.name" "tick" said-body "stackFrames.1.name" "worker" said-body
        "stackTrace" "{'threadId':1}" ask "stackFrames" body "serve" assert-contains
        "next" "{'threadId':" id int>s str_cat "}" str_cat ask "stopped" event
    end
    "setFunctionBreakpoints" "{'breakpoints':[]}" ask
    go-on
    goodbye
    target-ends
    adapter
    "attach" "{'pid':999999999}" "no process 999999999" refused
    "attach" "{}" "is missing" refused
    goodbye
end

# The client starts what runInTerminal says: the program has the terminal's
# input and output, and is not the adapter's child.
test "in the client's terminal"
    "p.sl" LOOP write-scratch 2drop "p.sl --debug -O0 --no-cache -o p" comp ok
    adapter
    "launch" "{'program':'~/p','console':'integratedTerminal','cwd':'~','env':{'FOO':'there'}}" ask-start let seq in
        "initialized" event
        "setBreakpoints" "{'source':{'path':'~/p.sl'},'breakpoints':[{'line':6}]}" ask
        "configurationDone" "{}" ask
        "runInTerminal" event
        g_last @ "arguments" json_get g_last @ "seq" json_get json_int
        let how from in
            how "kind" json_get json_str "integrated" assert-str=
            how "args" json_get let l in
                l 0 json_at json_str cmd_new l json_len 1 - for i in l i 1 + json_at json_str cmd_arg end
                how "cwd" json_get json_str cmd_cwd "FOO" how "env.FOO" at-path json_str cmd_env cmd_tied cmd_spawn_pipes 0 assert=
            end
            let pid to from_ in
                pid 0 assert>
                json_new_object "seq" 999 json_new_int json_set "type" "response" json_new_str json_set "request_seq" from json_new_int json_set
                "command" "runInTerminal" json_new_str json_set "success" 1 json_new_bool json_set "body" json_new_object json_set send-node
                seq answer-to g_last @ "success" json_get json_bool assert-true
                "process" event "systemProcessId" body-int pid assert=
                to "typed\n" write_all ignore
                "breakpoint" stopped "tick 6" top-is
                64 alloc let b in
                    from_ POLLIN 20000 wait_fd 0 assert= 0 assert>
                    0 let n in
                        while n 20 < do from_ b n + 64 n - syscall.read dup 0 <= if drop break end n+! end
                        b n "there\n" assert-starts-with b n "typed\n" assert-contains
                    end
                end
                goodbye
                pid 0 waitpid ignore nip wifexited assert-false
                to close ignore from_ close ignore
            end
        end
    end
    # (it could not)
    adapter
    "launch" "{'program':'~/p','console':'externalTerminal'}" ask-start let seq in
        "initialized" event "configurationDone" "{}" ask "runInTerminal" event
        json_new_object "seq" 999 json_new_int json_set "type" "response" json_new_str json_set "request_seq" g_last @ "seq" json_get json_set
        "command" "runInTerminal" json_new_str json_set "success" 0 json_new_bool json_set "message" "no terminal here" json_new_str json_set send-node
        seq answer-to g_last @ "message" json_get json_str "no terminal here" assert-contains
    end
    "terminated" event
    goodbye
end

test "a core file: where it crashed; nothing runs"
    "bad.sl" "import stdlib.sl\nword main\n    5 let n in\n        16 as ptr @ drop\n    end\n    0\nend\n" write-scratch 2drop
    "bad.sl --debug -O0 --no-cache -o bad" comp ok
    adapter "{'program':'~/bad'}" "" launch "exception" stopped
    "gcore bad.core" typed "result" body "Core file of " assert-starts-with
    goodbye
    adapter
    "attach" "{'core':'~/bad.core'}" ask-start drop "initialized" event
    "configurationDone" "{}" ask
    "exception" stopped "text" "SIGSEGV: address 0x10, where nothing is mapped" said-body
    "main 4" top-is "n" "watch" "5" value-is
    "continue" "{'threadId':1}" "a core file is what was left of a program" refused
    "setVariable" 0 0 scope "n" "1" set-to "it cannot be changed" refused
    goodbye
end

test "memory and instructions"
    "" prog-built
    adapter
    "{'program':'~/p'}" "[{'line':20}]" launch
    "breakpoint" stopped
    0 0 scope children "variables.1.memoryReference" body let ma mn in
        "readMemory" "{'memoryReference':'" ma mn str_cat "','offset':16,'count':9}" str_cat ask "data" "AwAAAAAAAAAE" said-body
        "writeMemory" "{'memoryReference':'" ma mn str_cat "','offset':16,'data':'CAA='}" str_cat ask "bytesWritten" "2" said-body
    end
    "b.pos.x@" "watch" "8" value-is
    "readMemory" "{'memoryReference':'0x10','count':8}" ask "unreadableBytes" "8" said-body
    "stackTrace" "{'threadId':1}" ask "stackFrames.0.instructionPointerReference" body let pa pn in
        "stepIn" "{'threadId':1,'granularity':'instruction'}" ask "step" stopped
        "stackTrace" "{'threadId':1}" ask "stackFrames.0.instructionPointerReference" body let na nn in
            na nn pa pn assert-str!=
            "setInstructionBreakpoints" "{'breakpoints':[{'instructionReference':'" pa pn str_cat "','offset':0},{'instructionReference':'x'}]}" str_cat ask
            "breakpoints.0.verified" "true" said-body "breakpoints.0.line" "20" said-body
            "objdump" which nip nip if
                "disassemble" "{'memoryReference':'" na nn str_cat "','instructionOffset':-1,'instructionCount':3}" str_cat ask
                "instructions.0.address" pa pn said-body "instructions.1.address" na nn said-body "instructions.0.line" "20" said-body
                "disassemble" "{'memoryReference':'" na nn str_cat "','instructionOffset':-100000,'instructionCount':2}" str_cat ask
                "instructions.1.presentationHint" "invalid" said-body
            end
        end
    end
    goodbye
end

test "what cannot be launched, and requests nobody knows"
    "selfhost/l2s" root-path "the l2 entry point's compiler" require
    "p.sl" "import stdlib.sl\nword main nosuch 0 end\n" write-scratch 2drop
    adapter
    "launch" "{'program':'~/none'}" "there is no " refused
    "launch" "{}" "is missing" refused
    "launch" "{'program':'~/p.sl'}" "it was not built" refused
    "console" output-of "nosuch" assert-contains
    # (a text file: the message has the client's braces kept out of format)
    "a{b}" "no program" write-scratch 2drop
    "launch" "{'program':'~/a{b}'}" "not an x86-64 ELF program" refused
    g_last @ "body.error.format" at-path json_str "{text}" assert-str=
    "next" "{'threadId':1}" "not running" refused
    json_new_object "seq" 77 json_new_int json_set "type" "request" json_new_str json_set "command" "dance" json_new_str json_set send-node
    77 answer-to g_last @ "message" json_get json_str "l2db does not know the request dance" assert-str=
    g_a_in @ "Content-Length: 5\r\n\r\n{\"a\":" write_all ignore
    "threads" "{}" ask
    "p.sl" "import stdlib.sl\nword main 3 puti cr 0 end\n" write-scratch 2drop
    "{'program':'~/p.sl','noDebug':true}" "[{'line':2}]" launch
    "exited" event "exitCode" "0" said-body "stdout" output-of "3\n" assert-str=
    goodbye
end
