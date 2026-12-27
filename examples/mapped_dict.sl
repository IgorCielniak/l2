# mapped_dict - a dictionary in a file, used without loading it
#
#   l2 run examples/mapped_dict.sl              # makes it, looks words up
#   l2 run examples/mapped_dict.sl time         # and how long each step took,
#                                               # beside reading it from text
#
# A search tree of 100000 words whose pointers are relative (relptr.sl): each
# is kept as the distance to what it points to.  So the tree means the same at
# any address, and is saved as it lies in memory; to use it again the file is
# mapped, and nothing is read or built first.
#
# docs/projects/mapped_dict.md builds this program step by step.

import stdlib.sl
import fmt.sl
import fs.sl
import gvars.sl
import relptr.sl
import str.sl
import strbuf.sl
import time.sl

const WORDS 100000
const VERSION 1             # of the program's data: files of another one are refused

relative struct Entry
    field text rel str
    field value i64
    field left rel Entry    # the words before this one
    field right rel Entry   # those after it
end

relative struct Dict
    field count i64
    field top rel Entry
end

# ── The tree ──────────────────────────────────────────────────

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
        d.top@
        let e:Entry in
            while e do
                w e.text@ text_cmp
                let c in
                    c 0 == if break end
                    c 0 < if e.left@ else e.right@ end e!
                end
            end
            e
        end
    end
end

#entry_new [*, b:RelBlock, w:str | value:int] -> [* | e:Entry]
# An entry in the block, with a copy of the word.
word entry_new
    let b w:str value in
        b Entry.new_in let e:Entry in b w rel_str e.text! value e.value! e end
    end
end

#dict_add [*, b:RelBlock, d:Dict, w:str | value:int] -> [*]
# The word has the value from now on; it gets an entry when it has none.
word dict_add
    let b d:Dict w:str value in
        d.top@
        let e:Entry in
            e not if b w value entry_new d.top! d.count@ 1 + d.count! ret end
            begin
                w e.text@ text_cmp
                let c in
                    c 0 == if value e.value! ret end
                    c 0 < if e.left@ else e.right@ end
                    let next:Entry in
                        next not if
                            b w value entry_new c 0 < if e.left! else e.right! end
                            d.count@ 1 + d.count! ret
                        end
                        next e!
                    end
                end
            again
        end
    end
end

# ── Many words ────────────────────────────────────────────────

#nth_word [* | i:int] -> [* | w:str]
# The i-th word, in an order that keeps the tree flat (in a buffer that the
# next call uses again).
word nth_word 7368787 * 0xfffff band int>str end

#build [* | b:RelBlock] -> [* | d:Dict]
# The dictionary of WORDS words in the block, the i-th one with the value i.
word build
    dup Dict.new_in
    let b d in
        WORDS for i in b d i nth_word i dict_add end
        d
    end
end

#look_up [* | d:Dict] -> [* | sum:int]
# The sum of all words' values, each looked up; and 1 for each of 1000 more,
# hexadecimal numbers, that is there (those with a letter are not).
word look_up
    0
    let d sum in
        WORDS for i in d i nth_word dict_find Entry.value@ sum + sum! end
        1000 for i in d i int>hex dict_find if sum 1 + sum! end end
        sum
    end
end

# ── The same as text, to compare ──────────────────────────────

#to_text [*] -> [* | text:ptr]
# The words as lines `word value`, in a strbuf.
word to_text
    2000000 strbuf_new
    let text in
        WORDS for i in text i nth_word strbuf_append " " strbuf_append i strbuf_append_int "\n" strbuf_append text! end
        text
    end
end

#from_text [*, b:RelBlock, text:str] -> [* | d:Dict]
# The dictionary from such lines; empty ones are passed over.
word from_text
    2 pick Dict.new_in
    let b text:str d in
        while text.len do
            text '\n' str_cut drop
            let line:str rest:str in
                line.len if
                    line ' ' str_cut drop
                    let name:str value:str in b d name value parse_int drop dict_add end
                end
                rest text.len! text.ptr!
            end
        end
        d
    end
end

# ── The program ───────────────────────────────────────────────

global started              # when the step that is measured began

#start [*] -> [*]
word start monotonic_ns started! end

#took [*, what:str] -> [*]
# With an argument: how long it is since start.
word took
    monotonic_ns started @ - 1000 /
    let what:str us in
        argc 1 > if what us "%-22s %8d us\n" printf end
    end
end

#save_dict [*, path:str] -> [*]
# Builds the dictionary and saves it; prints how many words it has.
word save_dict
    1 28 shl rel_new
    let path:str b in
        start b build
        let d:Dict in
            "build it" took
            start b d VERSION path Dict.save
            let err in
                "save it" took
                err if err rel_error eputs else d.count@ puti cr end
            end
        end
        b rel_free
    end
end

#use_dict [*, path:str] -> [*]
# Opens the file and uses it as it lies there.
word use_dict
    let path:str in
        start path VERSION Dict.open
        let m in
            "open it" took
            m 0 < if m as int rel_error eputs ret end
            start m Dict.root "7368" dict_find drop "find one word" took
            start m Dict.root look_up "find all, 1000 more" took puti cr
            start m Dict.verify "check every pointer" took puti cr
            start m rel_sum_ok? "check the checksum" took puti cr
            m rel_close
        end
        # (after a change of the program's data, its files are refused)
        path VERSION 1 + Dict.open as int rel_error puts
    end
end

#time_text [*] -> [*]
# How long the same takes from text.
word time_text
    to_text 1 28 shl rel_new
    let text b in
        start b text strbuf_str from_text drop "read it from text" took
        b rel_free text strbuf_free
    end
end

word main
    "/tmp/mapped_dict." temp_file close ignore
    let path:str in
        path save_dict
        path use_dict
        argc 1 > if time_text end
        path unlink ignore path str_free
    end
    0
end
