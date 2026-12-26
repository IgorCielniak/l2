# l2repeat.sl: repeated code made a word: what the lint `repeated` found
# (l2s -W repeated --diagnostics-format json) and the plan to replace it
#
#   out rp_read                     # -> list: the findings in the compiler's output
#   find path rp_here               # -> n: how many of its places are in the file
#   find path "name" rp_plan        # -> plan: they become a word (l2extract.sl's)
#   list rp_free
#
# rp_plan is for the document of the analysis (libs/l2lsp.sl's ll_analyse): a
# word can be seen where it is written and by who imports that, so only the
# places in this file are replaced; rp_elsewhere says how many others there
# are.  A finding whose code is the body of a word there is already calls that
# word.
#
# Used by `l2 extract`, lev and the language server.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import json.sl
import fs.sl

# A place: its first character and the one after its last (from 1).
struct RpPlace
    field path ptr
    field pathn int
    field line int
    field col int
    field to_line int
    field to_col int
end

struct RpFind
    field text ptr          # the lint's message
    field textn int
    field call ptr          # the word whose body it is (0: there is none)
    field calln int
    field places ptr        # RpPlace*, the first is where it is told
end

# (l2lsp.sl imports this file too, and its words take the two structs)
import ./l2lsp.sl

#__rp_int [*, r, key:ptr | key_len:int] -> [* | n:int]
word __rp_int json_get dup if json_int end end

#__rp_place [*, f:RpFind | r] -> [*]
# The record's place added.
word __rp_place
    RpPlace.size halloc
    let f:RpFind r p:RpPlace in
        r "path" json_get json_str str_copy p.pathn! p.path!
        r "line" __rp_int p.line! r "column" __rp_int p.col!
        r "end_line" __rp_int p.to_line! r "end_column" __rp_int p.to_col!
        f.places@ p da_push f.places!
    end
end

#rp_find [* | r] -> [* | f:RpFind]
# The finding of a diagnostic of the compiler's, 0 for any other.
word rp_find
    let r in
        r "code" json_get dup if json_str else drop "" end "warning-repeated" streq not if 0 ret end
        r "end_line" __rp_int 0 == if 0 ret end
        RpFind.size halloc
        let f:RpFind in
            r "message" json_get json_str str_copy f.textn! f.text! 0 f.call! 0 f.calln! 4 da_new f.places!
            # (... the body of 'NAME': call it)
            f.text@ f.textn@ " the body of '" index_of
            let i in
                i 0 >= if
                    f.text@ i + 14 + f.textn@ i - 14 -
                    let a n in
                        a n "': call it" index_of n!
                        # (a private word is FILE.sl:NAME)
                        a n ".sl:" index_of let k in k 0 > if a k + 4 + a! n k - 4 - n! end end
                        n 0 > if a n str_copy f.calln! f.call! end
                    end
                end
            end
            f r __rp_place
            r "related" json_get
            let l in l if l json_len for i in f l i json_at __rp_place end end end
            f
        end
    end
end

#rp_read [*, out:ptr | len:int] -> [* | list:ptr]
# The findings among the lines the compiler wrote with
# `--diagnostics-format json` (RpFind*, a dyn_arr; rp_free frees it).
word rp_read
    lines 8 da_new
    let sl list in
        sl strlist_len for i in
            sl i strlist_get trim 2dup "{" starts_with? if json_parse else 2drop 0 end
            let r in
                r if
                    r rp_find dup if list swap da_push list! else drop end
                    r json_free
                end
            end
        end
        sl strlist_free
        list
    end
end

#rp_find_free [* | f:RpFind] -> [*]
word rp_find_free
    let f:RpFind in
        f.places@ da_len for i in
            f.places@ i da_get let p:RpPlace in p.path@ p.pathn@ str_free p hfree end
        end
        f.places@ da_free
        f.text@ f.textn@ str_free
        f.call@ if f.call@ f.calln@ str_free end
        f hfree
    end
end

#rp_free [* | list:ptr] -> [*]
# Frees rp_read's list.
word rp_free let l in l da_len for i in l i da_get rp_find_free end l da_free end end

#rp_in? [*, p:RpPlace, path:ptr | len:int] -> [* | flag:flag]
# Whether the place is in the file.
word rp_in? let p:RpPlace a n in p.path@ p.pathn@ a n streq end end

#rp_here [*, f:RpFind, path:ptr | len:int] -> [* | n:int]
# How many of the places are in the file.
word rp_here
    let f:RpFind a n in 0 f.places@ da_len for i in f.places@ i da_get a n rp_in? + end end
end

#rp_elsewhere [*, f:RpFind, path:ptr | len:int] -> [* | n:int]
# How many are in other files.
word rp_elsewhere let f:RpFind a n in f.places@ da_len f a n rp_here - end end

#rp_first [*, f:RpFind, path:ptr | len:int] -> [* | p:RpPlace]
# The first place in the file, 0 for none.
word rp_first
    let f:RpFind a n in f.places@ da_len for i in f.places@ i da_get dup a n rp_in? if ret end drop end 0 end
end

#rp_offset [*, text:ptr, text_len:int, line:int | col:int] -> [* | at:int]
# Where the compiler's line and column (both from 1, a column a character)
# are in the text.
word rp_offset
    0
    let a n line col at in
        while line 1 > do
            a at + n at - 10 index_of_byte
            dup 0 < if drop n ret end
            at + 1 + at! line 1 - line!
        end
        while col 1 > at n < and do
            at 1 + at!
            while at n < if a at + c@ 192 band 128 == else 0 end do at 1 + at! end
            col 1 - col!
        end
        at
    end
end

#rp_range [* | p:RpPlace] -> [*, from:int | to:int]
# The place in the document's text.
word rp_range
    let p:RpPlace in
        ll_doc_text @ ll_doc_n @ p.line@ p.col@ rp_offset ll_doc_text @ ll_doc_n @ p.to_line@ p.to_col@ rp_offset
    end
end

#rp_plan [*, f:RpFind, path:ptr, path_len:int, name:ptr | name_len:int] -> [* | p:LxPlan]
# The plan for the finding's places in the document, which is the file: all
# of them become the new word NAME, or the word whose body they are (NAME is
# not used then).  Its `spots` are looked for already (lx_repeats).
word rp_plan
    0
    let f:RpFind pa pn na nn best:LxPlan in
        f.places@ da_len for i in
            f.places@ i da_get
            let q:RpPlace in
                q pa pn rp_in? if
                    q rp_range f.call@ if f.call@ f.calln@ lx_call_plan else na nn lx_plan end
                    let p:LxPlan in
                        p.why@ 0 == if
                            p.spots@ 0 == if p lx_repeats drop end
                            best if best lx_free end
                            p ret
                        end
                        # (why the first cannot, when none can)
                        best if p lx_free else p best! end
                    end
                end
            end
        end
        best 0 == if
            LxPlan.size halloc best! best LxPlan.size 0 memset_bytes
            "" str_copy best.namen! best.name!
            "none of its places is in this file" str_copy best.whyn! best.why!
        end
        best
    end
end

#rp_what [*, f:RpFind, path:ptr | len:int] -> [*, text:ptr | text_len:int]
# The finding in a line for the file: the lint's message, and how many places
# are in other files when some are.
word rp_what
    let f:RpFind pa pn in
        96 strbuf_new f.text@ f.textn@ strbuf_append
        f pa pn rp_elsewhere
        let sb k in
            k if
                sb " (" strbuf_append k strbuf_append_int k 1 == if " is in another file)" else " are in other files)" end strbuf_append drop
            end
            sb strbuf_detach
        end
    end
end
