# web/component - parts of a page with a state of their own, and words that change it
#
#   import web/component.sl
#
#   struct Counter
#       field n int
#       field step int
#   end
#
#   component counter(c:Counter)
#       <p>{c.n@}</p>
#       <label>Step <input type="number" bind="step"></label>
#       <button do="more">+</button>
#       {3 for i in}<button do="set-to {i}">{i}</button>{end}
#   end
#
#   [* | c:Counter] -> [*]
#   word more let c:Counter in c.step@ c.n+! end end
#
#   [*, c:Counter | n:int] -> [*]
#   word set-to let c:Counter n in n c.n! end end
#
#   page home-page(c:Counter)
#       {"Home" layout} {c "top" counter} {end}
#   end
#
#   [* | x:HttpExchange] -> [*]
#   word home
#       counter.new let x:HttpExchange c:Counter in 1 c.step! c x resp_html home-page end
#   end
#
#   routes site
#       GET  /          home
#       GET  /live.js   live-js         # those of web/live_pages.sl
#       GET  /live      live-events
#       POST /live      live-acts       # what a `do` calls
#   end
#
# `component NAME(STATE:STRUCT) HTML end` is a page of html.sl (all of it holds here too) that
# is used in others with its state and an id: {c "top" counter}.  Somebody presses a button,
# the word changes the state, and the component is shown again as it is then: only what
# is different changes in the page.  Nothing of it is a script of yours, and it works in a
# browser that runs none.
#
#   do="WORD VALUES"    on a button: calls the word, with the state and the values between the
#                       blanks, read by the types it takes: numbers and texts.  On a field
#                       with `when`: when that changes.  A word whose first value is an
#                       HttpExchange gets the request too.
#   bind="FIELD"        on an input, a textarea or a select: it shows that field of the state, and
#                       what is typed or chosen is in there before the word is called.  A field for
#                       numbers is an int, a checkbox a bool, the values of a
#                       select and of radio buttons are a text's, a number's or an enum's names.
#   when="input"        on a field: what is typed is sent at once; "change": when it is left
#   part_id             in the component's code: the id it was given
#
# `component NAME(x:HttpExchange, STATE:STRUCT)` is one that looks at the request when it is shown, for who is
# asking: {x c "top" counter}.  (Its address is the page's at first, and that of live-acts after a press.)
#
# One that has no state of its own leaves it out, and its words get none:
#
#   component log-out-button(x:HttpExchange)
#       <button do="log-out">Log out</button>
#   end
#   [* | x:HttpExchange] -> [*]
#   word log-out ... end
#
# A word that is done with a form leads on, with resp_redirect, to another page or to the one it is on: the
# component begins anew then, as that page has it.
#
# Only words that stand in a `do` of the component can be called, and only the fields with
# a `bind` are written.  The values and those fields come from a browser: a word looks at them, and at
# who is asking, as one that answers a form does.
#
# ---- The state
#
# It is in the page: it goes to the browser and comes back with what was pressed, signed, so
# the server keeps nothing, and any process of it can answer.  Whoever sees the page can
# read it: no secrets go in there.  It has ints, bools, enums, floats, texts, other structs
# in place, and Lists of these and of structs.  NAME.new gives one that is empty.  Each time it is made anew, in the memory of
# the request: a word may put a text or a list in it that is there (arena_current's).
#
# A component can stand in another.  When the page around it is fetched again, it keeps its
# state, unless the page gives it another one to begin with.
#
# After a word's  x "/notes" resp_redirect  the browser goes there.
#
# ---- What is wrong with a form
#
#   "title" "Give it a title." live_wrong       [*, field:str | text:str] -> [*]    in the word
#   {"title" live-wrong}                        in the component: the text, when there is one
#   live_wrong?                                 [*] -> [* | bool]     whether anything is
#
# The rest stays as it was typed.  A number that is none, or too large, is told of in the same way, and
# then no word is called.
#
# ---- What changes elsewhere
#
#   <ul id="found" data-on="repos">     in a component: "repos" live_changed shows it again,
#                                       with its state
#
# ---- The key
#
#   live_key!       [* | key:str] -> [*]        before the server starts
#
# signs the states.  Without it each start of the program has its own, and a page from before
# it is fetched again when something in it is pressed.
#
# While compiling: the fields and their types, the words, what they take and how many
# values they are given, and that `routes` has the line for live-acts.

import ../stdlib.sl
import ../str.sl
import ../strbuf.sl
import ../dyn_arr.sl
import ../arena.sl
import ../async.sl
import ../hma.sl
import ../hash.sl
import ../secret.sl
import ../encoding.sl
import ../url.sl
import ../fmt.sl
import ../lang/quot.sl
import server.sl
import http_head.sl
import html.sl
import routes.sl
import live_pages.sl
import ../lang/ct_store.sl
import ../lang/short_circuit.sl
import ../lang/is.sl

const __LIVE_SIGNED 16          # bytes of the signature
const __LIVE_KEY_BYTES 224      # two of hash.sl's SHA-256 contexts

# What was pressed in a page: read from the request, and there while it is answered.
struct LiveAct
    field x HttpExchange*
    field task ptr
    field name str              # the component's
    field id str
    field state ptr             # after the word
    field do str
    field page str              # the address of the page around, "" when only the component is asked for
    field signed str            # the signature, then what it signs
    field at ptr                # what is read next of that
    field inside int            # 1 while it is being shown, more in those in it
    field wrongs List(str)      # a field and a text, and so on
end

global __live_acts:List(LiveAct)  # those that are being answered
global __live_key                 # __LIVE_KEY_BYTES, 0: not made yet
global __live_key_lock            # (core.sl's _tls_lock)

# ---- The key -------------------------------------------------------------------

# Bytes that the kernel gave this program when it began (AT_RANDOM): the same in all of
# its processes.
[*] -> [* | p:ptr:rax]
:asm __live_seed {
    extern sys_argv
    mov rdi, [rel sys_argv]
    xor ecx, ecx            ; past the arguments and the environment
.next:
    mov rax, [rdi]
    add rdi, 8
    test rax, rax
    jnz .next
    inc ecx
    cmp ecx, 2
    jb .next
.aux:
    mov rdx, [rdi]
    mov rax, [rdi + 8]
    add rdi, 16
    cmp rdx, 25
    je .done
    test rdx, rdx
    jnz .aux
    xor eax, eax
.done:
}
;

# The key is kept as what HMAC-SHA-256 begins with under it, the inner hash and the outer
# one: so these two blocks are not hashed again for each signature.
[* | from:str] -> [*]
word __live_key_of
    __LIVE_KEY_BYTES halloc 64 halloc let from:str key pad in
        pad 64 memzero
        from "l2 component" pad hmac_sha256
        64 for i in pad i + dup u8@ 0x36 bxor u8! end
        key sha256_init pad 64 sha256_update drop
        64 for i in pad i + dup u8@ 0x6a bxor u8! end
        key SHA256_CTX_SIZE + sha256_init pad 64 sha256_update drop
        pad 64 secret_wipe pad hfree
        __live_key @ let old in key __live_key! old if old hfree end end
    end
end

# What the states are signed with: one that stays the same lets pages live on when the
# program starts again.  Nobody else may know it.
[* | key:str] -> [*]
word live_key! __live_key_of end

[*] -> [* | key:ptr]
word __live_the_key
    __live_key @ 0 == if
        # (one thread makes it: another that comes now waits, and finds it)
        __live_key_lock _tls_lock
        __live_key @ 0 == if
            __live_seed let seed in
                seed if seed 16 __live_key_of
                # (every process has its own then)
                else 16 halloc let p in p 16 secret_bytes p 16 __live_key_of p hfree end end
            end
        end
        __live_key_lock _tls_unlock
    end
    __live_key @
end

# The signature of the text for a state that is laid out like that, at out (32 bytes): the
# HMAC-SHA-256 of the two with a 0 between them.
[*, layout:str, text:str | out:ptr] -> [*]
word __live_sign
    __live_the_key arena_current SHA256_CTX_SIZE arena_alloc let layout:str text:str out key hash in
        hash key SHA256_CTX_SIZE memcpy 2drop
        # (a literal ends with a 0)
        hash layout sha256_update "" 1 + sha256_update text sha256_update out sha256_final
        hash key SHA256_CTX_SIZE + SHA256_CTX_SIZE memcpy 2drop
        hash out 32 sha256_update out sha256_final
    end
end

# ---- Values in a state -----------------------------------------------------------

[*, n:int | sb:ptr] -> [*]
word _live_put_int swap strbuf_append_int ' ' strbuf_append_char drop end

[*, s:str | sb:ptr] -> [*]
word _live_put_str let s:str sb in s.len sb _live_put_int sb s strbuf_append drop end end

[* | a:LiveAct] -> [* | end:ptr]
word __live_end let a:LiveAct in a.signed@ + end end

# (a text that ends too early is none of ours)
[* | a:LiveAct] -> [* | n:int]
word _live_get_int
    let a:LiveAct in
        a.at@ a __live_end over - let p n in
            p n ' ' index_of_byte let k in
                k 0 < if 409 http_refuse end
                p k 1 + + a.at!
                p k parse_int not if 409 http_refuse end
            end
        end
    end
end

[* | a:LiveAct] -> [* | s:str]
word _live_get_str
    let a:LiveAct in
        a _live_get_int let n in
            n 0 < n a __live_end a.at@ - > or if 409 http_refuse end
            a.at@ n
            a.at@ n + a.at!
        end
    end
end

# ---- What is being answered --------------------------------------------------------

[*] -> [* | task:ptr]
word __live_task sched_current 0 == if 0 as ptr else current_task end end

# The one this task answers, 0 for none.
[*] -> [* | a:LiveAct]
word __live_act
    __live_acts@ 0 == if 0 as LiveAct ret end
    __live_acts@ foreach let a in a.task@ __live_task == if a ret end end end
    0 as LiveAct
end

[* | a:LiveAct] -> [*]
word _live_act_over
    let a:LiveAct in
        __live_acts@ da_len for i in
            __live_acts@ i da_get a == if __live_acts@ i da_remove drop __live_acts! ret end
        end
    end
end

# An address on this site, as a request's head has it.
[* | s:str] -> [* | bool]
word __live_address?
    let s:str in
        s "/" starts_with? s "//" starts_with? not and not if 0 ret end
        s.len for i in s.ptr i + u8@ is? ['!'..'~'] not if 0 ret end end
        1
    end
end

# The address of the page that was asked from, for a browser without scripts.
[* | x:HttpExchange] -> [* | page:str]
word __live_page_of
    let x:HttpExchange in
        x "live-at" form_field if let s:str in s __live_address? if s ret end end else 2drop end
        x "Referer" req_field if
            let s:str in
                s "://" index_of 3 + let i in
                    i 3 < if "/" ret end
                    s.ptr i + s.len i - s!
                end
                s '/' index_of_byte let i in
                    i 0 > and-if s.ptr i x req_host streq_ci end and-if s.ptr i + s.len i - __live_address? end if s.ptr i + s.len i - ret end
                end
            end
        else 2drop end
        "/"
    end
end

# Reads what was pressed.
[* | x:HttpExchange] -> [* | a:LiveAct]
word _live_begin_act
    arena_current LiveAct.size arena_zalloc as LiveAct let x:HttpExchange a:LiveAct in
        x a.x! __live_task a.task!
        2 arena_current arena_memory da_new_in as List(str) a.wrongs!
        x "live-do" form_field drop a.do!
        x "X-Live" req_field nip nip if "" else x __live_page_of end a.page!
        x "live-state" form_field not if 400 http_refuse end
        base64_decode let own:str ok in
            arena_current own arena_strdup a.signed!
            own str_free
            ok a.signed@ nip __LIVE_SIGNED > and not if 400 http_refuse end
        end
        a.signed@ drop __LIVE_SIGNED + a.at!
        a _live_get_str a.name! a _live_get_str a.id!
        __live_acts@ 0 == if 4 da_new __live_acts! end
        __live_acts@ a da_push __live_acts!
        a
    end
end

# Whether it is of the component of that name, and as this program laid out its state.
[*, a:LiveAct, name:str | layout:str] -> [* | bool]
word _live_of?
    let a:LiveAct name:str layout:str in
        a.name@ name streq not if 0 ret end
        arena_current 32 arena_alloc let sum in
            layout a.signed@ let p n in p __LIVE_SIGNED + n __LIVE_SIGNED - end sum __live_sign
            a.signed@ drop __LIVE_SIGNED sum __LIVE_SIGNED secret_eq? not if 409 http_refuse end
        end
        1
    end
end

# After the word: whether the component is to be shown alone.  For a browser without scripts the
# page around it is answered, and takes the state from here.
[*, a:LiveAct | state:ptr] -> [* | bool]
word _live_done
    let a:LiveAct state in
        a.x@ let x:HttpExchange in
            state a.state!
            x.status@ 300 >= x.status@ 400 < and if 0 ret end
            a.page@ nip 0 == if 1 ret end
            x.head@ let h:HttpHead in
                "GET" h.method! a.page@ h.target!
                a.page@ '?' cut_char h.query! h.path!
            end
            x x.conn@ HttpConn.listener@ HttpListener.handler@ call
            0
        end
    end
end

# ---- What is wrong ------------------------------------------------------------------

# What the field has is wrong: the text says why.  In a word that a `do` calls.
[*, field:str | text:str] -> [*]
word live_wrong
    __live_act let field:str text:str a:LiveAct in
        a 0 == if "live_wrong is for the words that a component's `do` calls" die end
        a.wrongs@ arena_current field arena_strdup strlist_push arena_current text arena_strdup strlist_push a.wrongs!
    end
end

# Whether anything is.
[*] -> [* | bool]
word live_wrong? __live_act let a:LiveAct in a and-if a.wrongs@ da_len 0 > end end end

# The text for the field in the component that is being shown, "" for none.
[* | field:str] -> [* | text:str]
word _live_wrong_of
    __live_act let field:str a:LiveAct in
        a and-if a.inside@ 1 == end if
            a.wrongs@ strlist_len 2 / for i in
                a.wrongs@ i 2 * strlist_get field streq if a.wrongs@ i 2 * 1 + strlist_get ret end
            end
        end
        ""
    end
end

page live-wrong(field:str)
    {field _live_wrong_of nip if}<p class="wrong" role="alert">{field _live_wrong_of}</p>{end}
end

[*, field:str | sb:ptr] -> [*]
word _live_invalid
    let sb in _live_wrong_of nip if sb " aria-invalid=\"true\"" strbuf_append drop end end
end

# ---- Fields that were sent ----------------------------------------------------------

[*, a:LiveAct | field:str] -> [*, value:str | sent:bool]
word _live_sent let a:LiveAct field:str in a.x@ field form_field end end

# A text's value: its lines end with \n, however the browser sends them.
[* | s:str] -> [* | s:str]
word _live_text_of
    let s:str in
        s '\r' index_of_byte 0 < if s ret end
        arena_current s.len 1 + arena_alloc 0 let p n in
            s.len for i in
                s.ptr i + u8@ let c in
                    c '\r' == and-if i 1 + s.len < and-if s.ptr i 1 + + u8@ '\n' == end end not if p n + c u8! 1 n+! end
                end
            end
            p n
        end
    end
end

# The number typed in the field, from low to high.
[*, text:str, field:str, low:int | high:int] -> [*, n:int | ok:bool]
word _live_number_of
    let text:str field:str low high in
        text trim text!
        text.len 0 == if 0 1 ret end
        text parse_int let n ok in
            ok not if field "This is no number." live_wrong 0 0 ret end
            n low < n high > or if field low high "It goes from %d to %d." sprintf let own:str in own live_wrong own str_free end 0 0 ret end
            n 1
        end
    end
end

# ---- Values of a `do` ------------------------------------------------------------------

# The next one of WORD VALUE VALUE, still encoded, and what follows it.
[* | rest:str] -> [*, value:str | rest:str]
word _live_next ' ' str_cut drop end

[* | s:str] -> [* | s:str]
word _live_value
    let s:str in s url_decode let own:str ok in arena_current own arena_strdup own str_free ok not if 400 http_refuse end end end
end

[* | s:str] -> [* | n:int]
word _live_int parse_int not if 400 http_refuse end end

# ---- What is written ----------------------------------------------------------------------

# The state after the word when that component is the one that was pressed in, else 0.
[*, name:str | id:str] -> [* | state:ptr]
word _live_state
    __live_act let name:str id:str a:LiveAct in
        a and-if a.id@ id streq end and-if a.name@ name streq end if a.state@ else 0 as ptr end
    end
end

# A buffer for the state of the component: room for the signature, its name and id.
[*, name:str | id:str] -> [* | sb:ptr]
word _live_writing
    let name:str id:str in
        256 arena_current arena_memory strbuf_new_in __LIVE_SIGNED strbuf_append_zeros let sb in
            name sb _live_put_str id sb _live_put_str sb
        end
    end
end

page _live-head(id:str, sum:int, at:str, token:str, around:str)
    <form id="{id}." method="post" action="{at}/live" hidden data-of="{sum}"><input type="hidden" name="live-state" value="{token}">{around nip if}<input type="hidden" name="live-at" value="{around}">{end}</form>
end

# The component's element and its state, signed.
[*, layout:str, id:str, sb:ptr | page:ptr] -> [*]
word _live_open
    __live_act let layout:str id:str sb out a:LiveAct in
        a if a.inside@ 0 > if 1 a.inside+! elif a.id@ id streq if 1 a.inside! end end
        arena_current 32 arena_alloc let sum in
            sb strbuf_str let p n in
                layout p __LIVE_SIGNED + n __LIVE_SIGNED - sum __live_sign
                p sum __LIVE_SIGNED memcpy 2drop
                out "<div data-part id=\"" strbuf_append drop id out html_text out "\">" strbuf_append drop
                p n base64url_encode let token:str in
                    id p __LIVE_SIGNED + n __LIVE_SIGNED - crc32 _live_at_text token a if a.page@ else "" end out _live-head
                    token str_free
                end
            end
        end
    end
end

[* | page:ptr] -> [*]
word _live_close
    "</div>" strbuf_append drop
    __live_act let a:LiveAct in a and-if a.inside@ 0 > end if -1 a.inside+! end end
end

[*, on:bool, text:str | sb:ptr] -> [*]
word _live_flag let on text:str sb in on if sb ' ' strbuf_append_char text strbuf_append drop end end end

# The value of the attribute in that tag, "" without one.
[*, tag:str | name:str] -> [* | value:str]
word __live_attribute
    let tag:str name:str in
        tag name index_of let i in
            i 0 < if "" ret end
            tag.ptr i + name.len + tag.len i - name.len - '"' str_cut 2drop drop
        end
    end
end

# A text as it stands in an attribute.
[* | s:str] -> [* | s:str]
word __live_escaped
    let s:str in
        s.len 2 * 16 + arena_current arena_memory strbuf_new_in let sb in s sb html_text sb strbuf_str end
    end
end

# At the end of a radio button's tag: it is on when its value is that one.
[*, value:str | sb:ptr] -> [*]
word _live_radio
    let value:str sb in
        sb strbuf_str 2dup "<input" last_index_of let p n i in
            p i + n i - " value=\"" __live_attribute value __live_escaped streq if sb " checked" strbuf_append drop end
        end
    end
end

# After a select: the options of that value are chosen.
[*, value:str | sb:ptr] -> [*]
word _live_select
    let value:str sb in
        value.len 6 * 32 + arena_current arena_memory strbuf_new_in " value=\"" strbuf_append let want in
            value want html_text want '"' strbuf_append_char drop
            want strbuf_str let w:str in
                sb strbuf_str "<select" last_index_of let from in
                    begin
                        sb strbuf_str from - swap from + swap w index_of let i in
                            i 0 < if break end
                            from i + w.len + from!
                            sb from " selected" strbuf_insert drop
                        end
                    again
                end
            end
        end
    end
end

[* | n:int] -> [* | s:str]
word _live_digits let n in 24 arena_current arena_memory strbuf_new_in n strbuf_append_int strbuf_str end end

# ---- While compiling ------------------------------------------------------------------------

[*, msg:any | tok:any] -> [*]
word __cp-fail
    let msg tok in
        "error" "component-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

[*, map:any | key:any] -> [* | value:any]
word __cp-get map-get drop end
compile-only

# The strings from the nil on, joined.
[*, nil:any, parts ... | last:any] -> [* | text:any]
word __cp-join
    begin
        swap dup nil? if drop break end
        swap string-append
    again
end
compile-only

[*, name:any | names:any] -> [* | bool]
word __cp-in? " " string-split swap list-contains? end
compile-only

# The text's code at the end of the tokens, placed at tok.
[*, out:any, tok:any | text:any] -> [*]
word __cp-code
    swap ct-tokens-at let out toks in toks list-length for i in out toks i list-get list-append drop end end
end
compile-only

# The description of the type of that name, nil without one.
[* | name:any] -> [* | type:any]
word __cp-type
    let name in
        # (it is made anew each time it is asked for: one is made once)
        name "int str bool float ptr" __cp-in? if nil ret end
        "component-type " name string-append let key in
            key nil ct-store-get-or let known in known nil? not if known ret end end
            name ct-program-type let t in t nil? not if key t ct-store-set end t end
        end
    end
end
compile-only

# What a value of the type is in a state: "int" (and all that is one), "str", "enum", "float",
# "struct", "list", or nil.
[* | type:any] -> [* | what:any]
word __cp-what
    let t in
        t "List(" string-starts-with? if "list" ret end
        t "float" string-equal? if "float" ret end
        t _web-base let base in base "" string-equal? not t "bool" string-equal? or if
            t __cp-type let d in d nil? not and-if d "form" __cp-get "enum" string-equal? end if "enum" ret end end
            base "str" string-equal? if "str" else "int" end ret
        end end
        t __cp-type let d in
            d nil? if nil ret end
            d "form" __cp-get let form in
                form "struct" string-equal? if "struct"
                elif form "enum bits" __cp-in? if "enum"
                else nil end
            end
        end
    end
end
compile-only

# The type of what the list has.
[* | type:any] -> [* | type:any]
word __cp-of let t in t 5 t string-length 1 - string-slice end end
compile-only

# The code that puts a value of the type (it is on the stack) into _sb.
[* | type:any] -> [* | text:any]
word __cp-put
    let t in
        t __cp-what let w in
            w "str" string-equal? if "_sb _live_put_str" ret end
            w "struct" string-equal? if "_sb _live_put." t string-append ret end
            w "list" string-equal? if
                t __cp-of let of in
                    nil "let _l:" t " in _l 0 == if 0 _sb _live_put_int else _l " of __cp-what "str" string-equal? if "strlist_len" else "da_len" end " _sb _live_put_int _l foreach let _e:" of " in _e " of __cp-put " end end end end" __cp-join
                end
                ret
            end
            "as int _sb _live_put_int"
        end
    end
end
compile-only

# The code that reads one from _a.
[* | type:any] -> [* | text:any]
word __cp-read
    let t in
        t __cp-what let w in
            w "str" string-equal? if t "str" string-equal? if "_a _live_get_str" else "_a _live_get_str as " t string-append end ret end
            w "struct" string-equal? if nil "_a arena_current " t ".size arena_zalloc as " t " _live_get." t __cp-join ret end
            w "list" string-equal? if
                t __cp-of let of in
                    nil "_a _live_get_int let _n in _n 4 max arena_current arena_memory da_new_in as " t " let _l:" t " in _n for _l " of __cp-read
                    of __cp-what "str" string-equal? if " strlist_push _l! end _l end end" else " da_push _l! end _l end end" end __cp-join
                end
                ret
            end
            "_a _live_get_int as " t string-append
        end
    end
end
compile-only

# The words that put a struct of that name into a state and read it, made once; what
# it looks like.
[*, type:any, tok:any | out:any] -> [* | layout:any]
word __cp-struct
    let type tok out in
        type __cp-type let d in
            d nil? or-if d "form" __cp-get "struct" string-equal? not end if
                nil "'" type "' is no struct of the lines above" __cp-join tok __cp-fail
            end
            "component-struct " type string-append nil ct-store-get-or let made in made nil? not if made ret end end
            nil "word _live_new." type " let _v:" type " in" __cp-join
            nil "word _live_put." type " let _v:" type " _sb in" __cp-join nil "word _live_get." type " let _a:LiveAct _v:" type " in" __cp-join type "(" string-append
            let new put get layout in
                # (a list of itself: the words are there by then)
                "component-struct " type string-append type ct-store-set
                d "fields" __cp-get let fields in
                    fields list-length for i in
                        fields i list-get let f in
                            f "name" __cp-get f "kind" __cp-get let name kind in
                                f "holds" __cp-get "struct" string-equal? let inside in
                                    f "array?" __cp-get or-if inside not and-if kind __cp-what nil? or-if kind __cp-what "struct" string-equal? end end end
                                    or-if kind __cp-what "list" string-equal? and-if kind __cp-of __cp-what nil? end end if
                                        nil "a state has ints, bools, enums, floats, texts, structs in place and Lists: '" type "." name "' is '" kind "'" __cp-join tok __cp-fail
                                    end
                                    inside if
                                        layout kind tok out __cp-struct string-append layout!
                                        nil put " _v " type "." name ".addr as " kind " _sb _live_put." kind __cp-join put!
                                        nil new " _v " type "." name ".addr as " kind " _live_new." kind __cp-join new!
                                        nil get " _a _v " type "." name ".addr as " kind " _live_get." kind " drop" __cp-join get!
                                    else
                                        kind let k in
                                            while k "List(" string-starts-with? do k __cp-of k! end
                                            k __cp-what "struct" string-equal? if layout k tok out __cp-struct string-append layout! end
                                        end
                                        nil layout name ":" kind "," __cp-join layout!
                                        kind __cp-what "list" string-equal? if nil new " 4 arena_current arena_memory da_new_in as " kind " _v." name "!" __cp-join new! end
                                        nil put " _v." name "@ " kind __cp-put __cp-join put!
                                        nil get " " kind __cp-read " _v." name "!" __cp-join get!
                                    end
                                end
                            end
                        end
                    end
                end
                layout ")" string-append layout!
                "component-struct " type string-append layout ct-store-set
                nil "_live_put." type __cp-join nil "[*, v:" type " | sb:ptr] -> [*]" __cp-join ct-def-set-kinds drop
                nil "_live_get." type __cp-join nil "[*, a:LiveAct | v:" type "] -> [* | v:" type "]" __cp-join ct-def-set-kinds drop
                nil "_live_new." type __cp-join nil "[* | v:" type "] -> [*]" __cp-join ct-def-set-kinds drop
                out tok nil new " end end " put " end end " get " _v end end" __cp-join __cp-code
                layout
            end
        end
    end
end
compile-only

# ---- Its attributes

[*, s:any, name:any | tok:any] -> [* | name:any]
word _component-attribute
    let s name tok in
        name "do bind when" __cp-in? not if nil ret end
        s "tag" __cp-get let tag in
            tag "input select textarea" __cp-in? let field in
                name "do" string-equal? if
                    tag "button" string-equal? if "name=\"live-do\" value" ret end
                    field if "data-do" ret end
                    "do=\"...\" stands on a button, or on a field with when" tok __cp-fail
                end
                field not if name "=\"...\" stands on an input, a select or a textarea" string-append tok __cp-fail end
                name "bind" string-equal? if "name" else "data-when" end
            end
        end
    end
end
compile-only

# What the attribute of the tag has, nil without it; values cannot be in it.
[*, s:any | name:any] -> [* | text:any]
word __cp-plain
    let s name in
        s "vals" __cp-get name map-get not if drop nil ret end
        let v in
            v "text" __cp-get "{}" string-contains? if name "=\"...\" is plain text: no value can stand in it" string-append v "tok" __cp-get __cp-fail end
            v "text" __cp-get
        end
    end
end
compile-only

# The state's field that the tag is bound to.
[*, s:any | name:any] -> [* | field:any]
word __cp-field
    let s name in
        s "hooks" __cp-get "part" __cp-get let part in
            part "fields" __cp-get let fields in
                fields list-length for i in fields i list-get let f in f "name" __cp-get name string-equal? if f ret end end end
            end
            part "type" __cp-get "" string-equal? if nil part "name" __cp-get " has no state, so there is no field " name __cp-join
            else nil part "type" __cp-get " has no field " name __cp-join end s "vals" __cp-get "bind" __cp-get "tok" __cp-get __cp-fail
            nil
        end
    end
end
compile-only

# The code that leaves the field's value as a text.
[*, s:any | field:any] -> [* | code:any]
word __cp-as-text
    let s f in
        nil s "hooks" __cp-get "part" __cp-get "state" __cp-get "." f "name" __cp-get "@" __cp-join
        f "kind" __cp-get let kind in
            kind __cp-what let w in
                w "enum" string-equal? if nil swap " " kind ".name" __cp-join
                elif w "int" string-equal? if " as int _live_digits" string-append end
            end
        end
    end
end
compile-only

[*, s:any | after?:bool] -> [*]
word _component-tag
    let s after in
        s "vals" __cp-get s "tag" __cp-get let vals tag in
            tag "input select textarea" __cp-in? let field in
                vals "do" map-has? vals "bind" map-has? or vals "when" map-has? or field vals "name" map-has? and or not if ret end
                s "tagtok" __cp-get s "hooks" __cp-get "part" __cp-get let tok part in
                    after not if
                        vals "do" map-get if
                            let v in
                                v "open" __cp-get not if "no block can stand in do=\"...\": the button does" v "tok" __cp-get __cp-fail end
                                v "text" __cp-get string-strip " " string-split let ws in
                                    ws 0 list-get dup "" string-equal? swap "{}" string-contains? or if "do=\"...\" begins with the word that is called" v "tok" __cp-get __cp-fail end
                                    part "dos" __cp-get map-new "word" ws 0 list-get map-set "count" ws list-length 1 - map-set "tok" v "tok" __cp-get map-set list-append drop
                                end
                            end
                            tag "button" string-equal? not vals "when" map-has? not and if "a field calls a word when it changes: say when=\"input\" or when=\"change\"" tok __cp-fail end
                        else drop end
                        s "when" __cp-plain let w in
                            w nil? not and-if w "input change" __cp-in? not end if "when is \"input\" (at once) or \"change\" (when the field is left)" vals "when" __cp-get "tok" __cp-get __cp-fail end
                        end
                        # (the state is in a form of its own, which this belongs to)
                        s "form" _html-inside nil? vals "form" map-has? not and if
                            s " form=\\\"" _html-text s tok _html-flush s "part_id _page_out html_text" tok _html-words s ".\\\"" _html-text
                        end
                    end
                    s "bind" __cp-plain let name in
                        name nil? if ret end
                        s name __cp-field let f in
                            f "kind" __cp-get __cp-what let w in
                                w "int str enum" __cp-in? not if
                                    nil "a field of a page is a text, a number, a bool or an enum: " name " is '" f "kind" __cp-get "'" __cp-join vals "bind" __cp-get "tok" __cp-get __cp-fail
                                end
                                s "type" __cp-plain dup nil? if drop "text" end
                                s "hooks" __cp-get "part" __cp-get "state" __cp-get
                                let type state in
                                    after if
                                        tag "textarea" string-equal? if
                                            s "\\n" _html-text s tok _html-flush
                                            s nil s f __cp-as-text " _page_out html_text" __cp-join tok _html-words
                                        elif tag "select" string-equal? if
                                            s "open" __cp-get list-last "bound" s f __cp-as-text map-set drop
                                        elif type "checkbox" string-equal? if
                                            s "<input type=\\\"hidden\\\" value=\\\"0\\\" name=\\\"" _html-text s name _html-text s "\\\" form=\\\"" _html-text s tok _html-flush
                                            s "part_id _page_out html_text" tok _html-words s ".\\\">" _html-text
                                        end
                                        ret
                                    end
                                    vals "name" map-has? if "bind=\"...\" gives the field its name" tok __cp-fail end
                                    part "binds" __cp-get map-new "field" f map-set "tok" vals "bind" __cp-get "tok" __cp-get map-set list-append drop
                                    tag "input" string-equal? if
                                        type "file password submit image reset button" __cp-in? if
                                            nil "an <input type=\"" type "\"> is not kept in a state: give it a name, and read it in the word with form_field" __cp-join tok __cp-fail
                                        end
                                        f "kind" __cp-get "bool" string-equal? type "checkbox" string-equal? != if
                                            "a bool is a checkbox, and a checkbox a bool" tok __cp-fail
                                        end
                                        type "radio" string-equal? vals "value" map-has? != if
                                            type "radio" string-equal? if "a radio button has a value" else "bind=\"...\" gives the field its value" end tok __cp-fail
                                        end
                                        type "checkbox" string-equal? if
                                            s " value=\\\"1\\\"" _html-text s tok _html-flush
                                            s nil state "." name "@ \"checked\" _page_out _live_flag" __cp-join tok _html-words
                                        elif type "radio" string-equal? if
                                            s tok _html-flush s s f __cp-as-text " _page_out _live_radio" string-append tok _html-words
                                        else
                                            s " value=\\\"" _html-text s tok _html-flush
                                            s s f __cp-as-text " _page_out html_text" string-append tok _html-words
                                            s "\\\"" _html-text
                                        end
                                    end
                                    # (what is typed in it is of the state: the script has to know)
                                    s " data-bind" _html-text
                                    s tok _html-flush s nil "\"" name "\" _page_out _live_invalid" __cp-join tok _html-words
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

[*, s:any | elem:any] -> [*]
word _component-close
    let s e in
        e nil? if ret end
        e "bound" map-get if
            let code in s e "tok" __cp-get _html-flush s code " _page_out _live_select" string-append e "tok" __cp-get _html-words end
        else drop end
    end
end
compile-only

# component NAME(STATE:STRUCT) HTML end: see the top.
[*] -> [*]
word component
    ct-parser-current _html-read list-new let name names kinds toks out in
        # (the request may come before the state)
        kinds list-length 0 > and-if kinds 0 list-get "HttpExchange" string-equal? end let asks in
        asks if names 0 list-get token-lexeme else "" end let request in
        asks if names list-pop-front 2drop drop kinds list-pop-front 2drop drop end
        kinds list-length 1 > if "a component takes the request, if it wants to, and its state, if it has one: component counter(c:Counter), component counter(x:HttpExchange, c:Counter)" name __cp-fail end
        # (without a state of its own: the type is "")
        kinds list-length 1 == let has in
        has if kinds 0 list-get names 0 list-get token-lexeme else "" "" end name token-lexeme let type state n in
            has if type name out __cp-struct else "" end let layout in
                map-new "name" n map-set "tok" name map-set "type" type map-set "state" state map-set "layout" layout map-set "asks" asks map-set
                "fields" has if type __cp-type "fields" __cp-get else list-new end map-set "dos" list-new map-set "binds" list-new map-set
                let part in
                    names name "part_id" token-with-lexeme list-append drop
                    kinds "str" list-append drop
                    asks if names 0 name request token-with-lexeme list-insert drop kinds 0 "HttpExchange" list-insert drop end
                    out name nil "word " n " let " asks if "_x:HttpExchange " else "" end has if nil "_c:" type __cp-join else "" end " part_id:str _page_out in
                        " has if nil "\"" n "\" part_id _live_state let _s in _s if _s as " type " _c! end end" __cp-join else "" end "
                        \"" n "\" part_id _live_writing let _sb in
                            " has if nil "_c _sb _live_put." type __cp-join else "" end "
                            \"" layout "\" part_id _sb _page_out _live_open
                        end
                        " asks if "_x " else "" end has if "_c" else "" end " part_id _page_out " n ".view
                        _page_out _live_close
                    end end" __cp-join __cp-code
                    has if out name nil "word " n ".new arena_current " type ".size arena_zalloc as " type " let _c:" type " in _c _live_new." type " _c end end" __cp-join __cp-code
                    n ".new" string-append nil "[*] -> [* | c:" type "]" __cp-join ct-def-set-kinds drop end
                    n nil "[*, " asks if request ":HttpExchange, " string-append else "" end has if nil state ":" type ", " __cp-join else "" end "part_id:str | page:ptr] -> [*]" __cp-join ct-def-set-kinds drop
                    name names kinds toks
                    map-new "attribute" &_component-attribute map-set "tag" &_component-tag map-set "close" &_component-close map-set
                    "word" ".view" map-set "part" part map-set
                    _html-make
                    out ct-parser-inject
                    "components" "components" list-new ct-store-get-or part list-append ct-store-set
                end
            end
        end
        end
        end
        end
    end
end
immediate
compile-only

# ---- What is made when all is read

# The code that puts what was sent for a field into the state.
[* | bind:any] -> [* | text:any]
word __cp-take
    "field" __cp-get let f in
        f "name" __cp-get f "kind" __cp-get let name kind in
            nil "_a \"" name "\" _live_sent if " __cp-join
            kind __cp-what let w in
                kind "bool" string-equal? if nil "\"1\" streq as bool _c." name "! else 2drop end " __cp-join
                elif w "str" string-equal? if
                    nil "_live_text_of " kind "str" string-equal? if "" else nil "as " kind " " __cp-join end "_c." name "! else 2drop end " __cp-join
                elif w "enum" string-equal? if
                    nil "let _t:str in " __cp-join
                    kind __cp-type "fields" __cp-get let fs in
                        fs list-length for i in
                            fs i list-get "name" __cp-get let m in
                                nil swap i 0 == if "" else "elif " end "_t \"" m "\" streq if " kind "." m " _c." name "! " __cp-join
                            end
                        end
                    end
                    "else 400 http_refuse end end else 2drop end " string-append
                else
                    f "size" __cp-get let size in
                        nil "\"" name "\" "
                        size 8 >= if "-9223372036854775808 9223372036854775807"
                        elif f "signed?" __cp-get if
                            nil 0 1 size 8 * 1 - shl - int>string " " 1 size 8 * 1 - shl 1 - int>string __cp-join
                        else "0 " 1 size 8 * shl 1 - int>string string-append end
                        " _live_number_of if as " kind " _c." name "! else drop end else 2drop end " __cp-join
                    end
                end
            end
            string-append
        end
    end
end
compile-only

# The code that calls a word of a `do`, when it is that one.
[*, part:any | d:any] -> [* | text:any]
word __cp-call
    let part d in
        d "word" __cp-get d "tok" __cp-get let name tok in
            name ct-def-exists? not if nil "no word is called " name __cp-join tok __cp-fail end
            name ct-def-kinds let e in
                e nil? if nil name " needs its effect: what values it takes is read there" __cp-join tok __cp-fail end
                e _web-takes let takes in
                    takes list-length 0 > and-if takes 0 list-get "HttpExchange" string-equal? end let asks in
                        asks if takes list-pop-front 2drop drop end
                        part "type" __cp-get let type in
                        # (what is taken first is the state; without one, only the values)
                        type "" string-equal? if takes 0 "" list-insert drop end
                        takes list-length 0 > and-if takes 0 list-get type string-equal? end and-if e "-> [*]" string-ends-with? end not if
                            nil "'" name "' is " e ", but a `do` of " part "name" __cp-get " needs one that is [*, " type "" string-equal? if "" else nil part "state" __cp-get ":" type ", " __cp-join end "values ...] -> [*]" __cp-join tok __cp-fail
                        end
                        takes list-length 1 - d "count" __cp-get != if
                            nil name " takes " takes list-length 1 - int>string type "" string-equal? if " values" else " values after its state" end ", and is given " d "count" __cp-get int>string __cp-join tok __cp-fail
                        end
                        nil "_w \"" name "\" streq if " asks if "_a.x@ " else "" end type "" string-equal? if "" else "_c " end __cp-join
                        takes list-length for i in
                            i 0 > if
                                takes i list-get let t in
                                    t _web-base let base in
                                        base "" string-equal? if nil "a `do` gives numbers and texts, and " name " takes '" t "'" __cp-join tok __cp-fail end
                                        nil swap "_r _live_next _r! " base "int" string-equal? if "_live_int " else "_live_value " end
                                        t base string-equal? if "" else nil "as " t " " __cp-join end __cp-join
                                    end
                                end
                            end
                        end
                        name string-append " ret end " string-append
                        end
                    end
                end
            end
        end
    end
end
compile-only

# Whether a line of `routes` ends in live-acts.
[*] -> [* | bool]
word __cp-routed?
    "web-routes" list-new ct-store-get-or let all in
        all list-length 0 == if 1 ret end
        all list-length for i in
            all i list-get let r in
                r "handler" __cp-get token-lexeme "live-acts" string-equal? and-if r "method" __cp-get "POST" string-equal? end if 1 ret end
            end
        end
        0
    end
end
compile-only

# The word live-acts: which component it is, what it calls.
[*] -> [*]
word _components-made
    "components" list-new ct-store-get-or list-new let parts out in
        ct-parser-current let at in
            parts list-length for i in
                parts i list-get let part in
                    part "tok" __cp-get part "name" __cp-get part "type" __cp-get let tok n type in
                        i 0 == and-if __cp-routed? not end if "no line of routes calls the words of components: POST /live live-acts" tok __cp-fail end
                        nil "word _live_did." n " let _a:LiveAct" type "" string-equal? if "" else nil " _c:" type __cp-join end " in " __cp-join let text in
                        part "binds" __cp-get let binds in
                            list-new let had in
                                binds list-length for j in
                                    binds j list-get let b in
                                        b "field" __cp-get "name" __cp-get let f in
                                            had f list-contains? not if had f list-append drop b __cp-take text swap string-append text! end
                                        end
                                    end
                                end
                            end
                        end
                        text "live_wrong? if ret end _a.do@ _live_next let _w:str _r:str in _w.len 0 == if ret end " string-append text!
                        part "dos" __cp-get let dos in
                            list-new let had in
                                dos list-length for j in
                                    dos j list-get let d in
                                        # (each is looked at, and called by one line)
                                        part d __cp-call had d "word" __cp-get list-contains? if drop else had d "word" __cp-get list-append drop text swap string-append text! end
                                    end
                                end
                            end
                        end
                        out tok text "400 http_refuse end end end" string-append __cp-code
                        end
                        nil "_live_did." n __cp-join type "" string-equal? if "[* | a:LiveAct] -> [*]" else nil "[*, a:LiveAct | c:" type "] -> [*]" __cp-join end ct-def-set-kinds drop
                    end
                end
            end
            "word live-acts let _x:HttpExchange in _x _live_begin_act let _a:LiveAct in defer _a _live_act_over end "
            parts list-length for i in
                parts i list-get let part in
                    part "name" __cp-get part "type" __cp-get let n type in
                        nil swap "_a \"" n "\" \"" part "layout" __cp-get "\" _live_of? if
                            " type "" string-equal? if nil "_a _live_did." n " _a 0 as ptr _live_done if " part "asks" __cp-get if "_x " else "" end "_a.id@ _x resp_html " n " end ret end " __cp-join else nil
                            "_a arena_current " type ".size arena_zalloc as " type " _live_get." type " let _c:" type " in
                                _a _c _live_did." n "
                                _a _c as ptr _live_done if " part "asks" __cp-get if "_x " else "" end "_c _a.id@ _x resp_html " n " end
                            end ret end " __cp-join end __cp-join
                    end
                end
            end
            # (a page from before the program was renewed)
            "409 http_refuse end end end" string-append let text in out at text __cp-code end
            "live-acts" "[* | x:HttpExchange] -> [*]" ct-def-set-kinds drop
            out ct-parser-inject
        end
    end
end
immediate
compile-only

[*] -> [*]
word __cp-on
    `_components-made` syntax>list ct-parser-inject-end
    "component NAME text" ct-parser-register-definition-form
    "component" ct-parser-register-block-opener
end
compile-only
compile-time __cp-on
