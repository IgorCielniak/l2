# search.sl: random queries on a random index give the same hits, scores, marks and
# corrections as when every word of the index was looked at for each term (as a hash).
import stdlib.sl
import str.sl
import strbuf.sl
import search.sl
import dyn_arr.sl

global g_seed
global g_hash

const WORDS "copy copies copying write writes writing written delete deletes deleted window windows split splitting splits close closed closes search searches searching y yank yanks e edit editor file files filed save saves saved saving undo redo line lines word words move moved moving tab tabs <Esc> <C-w> ctrl-w ctrl w :w :wq ]d repeat repeated :repeat try tries tried x ok fix fixes buf buffer buffers find finds finding replace replaced zz Zoom zoomed"

[* | n:int] -> [* | k:int]
word random g_seed @ 1103515245 * 12345 + 0x7fffffff band g_seed! g_seed @ 12 shr swap % end

[* | x:int] -> [*]
word note g_hash @ 31 * + 0xffffffffffffff band g_hash! end

[* | s:str] -> [*]
word note-text for dup u8@ note 1 + end drop 7 note end

# So many of the words, in any order, some cut short or with a letter changed.
[*, words:List(str), n:int | spoil:int] -> [* | own sb:ptr]
word some-words
    64 strbuf_new let words:List(str) n spoil sb in
        n for
            words dup strlist_len random strlist_get let w:ptr wn in
                spoil and-if 4 random 0 == end if
                    sb w wn 1 + 2 / strbuf_append sb!
                elif spoil and-if 5 random 0 == wn 3 > and end if
                    sb w wn 2 - strbuf_append 26 random 97 + strbuf_append_char w wn + 1 - 1 strbuf_append sb!
                else sb w wn strbuf_append sb! end
            end
            sb 32 strbuf_append_char sb!
        end
        sb
    end
end

[*] -> [* | int]
word main
    1 g_seed! WORDS split_ws let words:List(str) in
        4 for round in
            search_new let ix:SearchIndex in
                ix SEARCH_ENGLISH search_stop_words
                ix "copy yank duplicate" search_same ix "close exit leave" search_same ix "save write" search_same
                round 3 * 1 + 20 * for
                    words 2 random 1 + 0 some-words words 2 0 some-words words 12 1 some-words let names head text in
                        ix names strbuf_str head strbuf_str text strbuf_str 100 search_add drop
                        names strbuf_free head strbuf_free text strbuf_free
                    end
                end
                300 for
                    words 3 random 1 + 1 some-words let q in
                        ix q strbuf_str search_find let n in
                            n note
                            n for i in ix i search_hit let h:SearchHit in h.entry@ note h.score@ note h.pos@ note end end
                        end
                        ix.fixed@ strlist_len for i in ix.fixed@ i strlist_get note-text end
                        ix.unknown@ strlist_len for i in ix.unknown@ i strlist_get note-text end
                        ix.near@ strlist_len for i in ix.near@ i strlist_get note-text end
                        ix 16 da_new WORDS search_marks let pairs:List(int) in
                            pairs da_len for i in pairs i da_get note end
                            pairs da_free
                        end
                        q strbuf_free
                    end
                end
                ix search_free
            end
            g_hash @ puti cr
        end
        words strlist_free
    end
    0
end
