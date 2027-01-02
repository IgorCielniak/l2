# Many threads look for keys in one parsed document at once: each finds every key,
# while the objects' indexes are made.
import stdlib.sl
import json.sl
import threads.sl
import strbuf.sl
import fmt.sl
import lang/gvars.sl

const OBJECTS 400
const KEYS 12

global doc
global started
global wrong

[* | arg:any] -> [* | n:int]
word look
    drop
    started 1 atomic_add drop
    while started atomic_load 4 < do end
    OBJECTS for o in
        doc @ o json_at let node in
            6 for r in
                KEYS for k in
                    node k "key%d" sprintf let a n in
                        a n json_get dup 0 == if drop wrong 1 atomic_add drop else json_int o k + != if wrong 1 atomic_add drop end end
                        a n str_free
                    end
                end
            end
        end
    end
    0
end

# The document: an array of objects of 12 keys.
[*] -> [* | text:str]
word text
    65536 strbuf_new let sb in
        sb '[' strbuf_append_char
        OBJECTS for o in
            o if "," strbuf_append end "{" strbuf_append
            KEYS for k in
                k if "," strbuf_append end
                k o k + "\"key%d\":%d" sprintf let a n in a n strbuf_append a n str_free end
            end
            "}" strbuf_append
        end
        "]" strbuf_append strbuf_detach
    end
end

word main
    text let a n in
        20 for
            a n json_parse doc swap !
            started 0 !
            32 alloc let h in
                4 for i in &look 0 thread_spawn ignore h i 8 * + swap ! end
                4 for i in h i 8 * + @ dup thread_join drop thread_free end
                h 32 free
            end
            doc @ json_free
        end
        a n str_free
    end
    wrong @ "%d wrong\n" printf
    0
end
