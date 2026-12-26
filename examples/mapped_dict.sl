# A dictionary in a file, used without loading it: a search tree of 100000
# words whose pointers are relative (relptr.sl), saved and mapped.
#
#   l2 --run examples/mapped_dict.sl            # makes it, looks words up
#   l2 --run examples/mapped_dict.sl -- time    # and how long each step took,
#                                               # beside reading it from text
import stdlib.sl
import fmt.sl
import fs.sl
import strbuf.sl
import time.sl
import gvars.sl
import relptr.sl

const WORDS 100000

relative struct Entry
    field text rel str
    field value i64
    field left rel Entry
    field right rel Entry
end

relative struct Dict
    field count i64
    field top rel Entry
end

#text_cmp [*, a:str, b:str] -> [* | n:int]
# Below 0, 0 or above 0, as a comes before b, is b or comes after it.
word text_cmp
    let a:str b:str in
        a.ptr b.ptr a.len b.len min memcmp dup 0 == if drop a.len b.len - end
    end
end

#dict_find [*, d:Dict, w:str] -> [* | e:Entry]
# The word's entry, 0 when the dictionary has none.
word dict_find
    let d:Dict w:str in
        d.top@ let e:Entry in
            while e do
                w e.text@ text_cmp let c in
                    c 0 == if break end
                    c 0 < if e.left@ else e.right@ end e!
                end
            end
            e
        end
    end
end

#dict_add [*, b:RelBlock, d:Dict, w:str | value:int] -> [*]
# Adds a word that is not there yet.
word dict_add
    let b d:Dict w:str value in
        b Entry.new_in let new:Entry in
            b w rel_str new.text!
            value new.value!
            d.count@ 1 + d.count!
            d.top@ let e:Entry in
                e not if new d.top! ret end
                begin
                    w e.text@ text_cmp 0 < if
                        e.left@ dup not if drop new e.left! break end
                    else
                        e.right@ dup not if drop new e.right! break end
                    end
                    e!
                again
            end
        end
    end
end

#nth_word [* | i:int] -> [* | w:str]
# The i-th word, in an order that keeps the tree flat (a static buffer).
word nth_word 7368787 * 0xfffff band int>str end

#build [* | b:RelBlock] -> [* | d:Dict]
word build
    let b in
        b Dict.new_in let d in
            WORDS for i in b d i nth_word i dict_add end
            d
        end
    end
end

#from_text [*, b:RelBlock, text:str] -> [* | d:Dict]
# The same from lines `word value`.
word from_text
    let b text:str in
        b Dict.new_in 0 let d at in
            while at text.len < do
                text.ptr at + dup text.len at - 32 index_of_byte let w n in
                    w n + 1 + dup text.len at - n - 1 - 10 index_of_byte let v m in
                        b d w n v m parse_int drop dict_add
                        at n + m + 2 + at!
                    end
                end
            end
            d
        end
    end
end

#to_text [* | text:ptr] -> [* | text:ptr]
word to_text
    let sb in
        WORDS for i in sb i nth_word strbuf_append " " strbuf_append i int>str strbuf_append "\n" strbuf_append sb! end
        sb
    end
end

#look_up [* | d:Dict] -> [* | sum:int]
# Finds every word, and some that are not there.
word look_up
    0 let d sum in
        WORDS for i in d i nth_word dict_find Entry.value@ sum + sum! end
        1000 for i in d i int>hex dict_find if sum 1 + sum! end end
        sum
    end
end

global started

#start [*] -> [*]
word start monotonic_ns started! end

#took [*, what:str] -> [*]
# With an argument: how long it is since start.
word took
    monotonic_ns started @ - 1000 / let what:str us in
        argc 1 > if what us "%-22s %8d us\n" printf end
    end
end

#save_dict [*, path:str] -> [*]
word save_dict
    let path:str in
        1 28 shl rel_new let b in
            start b build let d:Dict in
                "build it" took
                start b d 1 path Dict.save "save it" took
                dup if dup rel_error eputs end drop
                d.count@ puti cr
            end
            b rel_free
        end
    end
end

#use_dict [*, path:str] -> [*]
word use_dict
    1 let path:str version in
        start path version Dict.open let m in
            "open it" took
            m 0 < if m rel_error eputs ret end
            start m Dict.root "7368" dict_find drop "find one word" took
            start m Dict.root look_up "find all, 1000 more" took puti cr
            start m Dict.verify "check every pointer" took puti cr
            start m rel_sum_ok? "check the checksum" took puti cr
            m rel_close
        end
        # (after a change of the program's data, its files are refused)
        path version 1 + Dict.open rel_error puts
    end
end

#time_text [*] -> [*]
word time_text
    2000000 strbuf_new to_text 1 28 shl rel_new let sb b in
        start b sb strbuf_str from_text drop "read it from text" took
        b rel_free
        sb strbuf_free
    end
end

word main
    "/tmp/mapped_dict." temp_file syscall.close drop let path:str in
        path save_dict
        path use_dict
        argc 1 > if time_text end
        path unlink drop
        path str_free
    end
    0
end
