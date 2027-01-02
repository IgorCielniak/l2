# tools/lsp/analysis.sl: the language server for L2 (`l2 lsp`, tools/lsp/main.sl), on
# stdlib/lsp.sl
#
#   args l2lsp_run       # -> status; args: a string list, as l2lsp's command line
#
#   l2lsp [--compiler PATH] [--root DIR]      the server, on stdin and stdout
#   l2lsp --stack FILE WORD                   the stack after each token of WORD
#   l2lsp --defs FILE                         the definitions the analysis finds
#
# It answers hover, definition, completion, signature help, references,
# rename (of words defined in the workspace), document and workspace
# symbols, formatting (tools/fmt/layout.sl), folding ranges, semantic tokens,
# inlay hints (the stack after each line of a word) and code actions (the
# compiler's fixes; the selection made a word of its own, tools/extract/pieces.sl), and
# publishes diagnostics when the client is quiet.  A workspace/symbol
# query that starts with `effect:` and holds a stack effect
# (`effect:[*, ptr | int:a] -> [* | int:a]`) finds the documented words whose
# effect has that shape: the same number of inputs and outputs, names
# ignored, `*` the rest, spaces free (as `l2 docs --effect`).  Completion
# and hover know the names of `for` and `range` loops inside their
# bodies.
#
# The analysis of the source is tools/shared/source.sl's.  The diagnostics are
# the compiler's (`--check --diagnostics-format json` on a copy of the
# document beside it), the fixes they carry as code actions.

import stdlib.sl
import str.sl
import strbuf.sl
import fs.sl
import smap.sl
import dyn_arr.sl
import process.sl
import poll.sl
import json.sl
import lsp.sl
import ../fmt/layout.sl
import ../shared/source.sl
import ../extract/pieces.sl
import ../extract/repeats.sl
import lang/short_circuit.sl
import lang/is.sl

# ---------------------------------------------------------------------------
#  The server
# ---------------------------------------------------------------------------

global ls_compiler             # the compiler the diagnostics come from (a path)
global ls_lints:List(str)      # what is asked of it besides (-W NAME), 0: nothing
global ls_compiler_n
global ls_root                 # the workspace's directory (from initialize), or 0
global ls_root_n
global ls_cur_uri              # the document the analysis is of (a string), and its version
global ls_cur_uri_n
global ls_cur_ver
global ls_dirty                # the documents whose diagnostics are to be published (a string list)
global ls_diags:Map(str ptr)   # uri -> the last diagnostics' records (a JSON array, the fixes in them)
global ls_seq                  # the temporary copies' count
global ls_models:Map(str ptr)  # uri -> what compile-time code made in the document's program, as its last
                               # good compile told it (a JSON array of --emit-model's definitions)
global ls_text                 # the text analysed last (a string; 0: none)
global ls_text_n
global ls_disabled             # the client shows code actions that cannot be done
global ls_made_from            # the analysis's definitions from this one on are those (see __ls_add_made)
global ls_makers:List(str)     # and what made each
global ls_made_docs:List(str)  # the documentation compile-time code gave each ("": none)
global ls_written:List(int)    # where each is written, as a template's word: file, place (file -1: nowhere else)

# The keywords, a space between.
[*] -> [*, addr:ptr | len:int]
word __ls_keyword_list
    "word end inline :asm macro const embed type as extern callback import cimport priority compile-time immediate compile-only noinline noreturn returns-twice must-use pure wrapping takes-format throws allocator known-as runtime runtime-only preserve struct cstruct cunion cfield field if else elif for while do begin again break continue match when let defer arena-scope task-group task-group-ms and-if or-if in ret exit static-assert global sized_global"
end

# The keywords (a new string list).
[*] -> [* | sl:List(str)]
word __ls_keywords __ls_keyword_list split_ws end

# What a word is to the compiler, asked of every word of a file: bits, by
# the word (a smap, made when first asked).
const LW_KEYWORD 1      # a keyword (__ls_keyword_list)
const LW_OPENER 2       # opens a block that an end closes (if aside)
const LW_NAMES 4        # the word after it is the name it defines, no local
global __ls_words:Map(str int)

# Adds the bit to what each of the words is.
[*, list:ptr, list_len:int | bit:int] -> [*]
word __ls_words_add
    let bit in
        split_ws
        let sl in
            sl strlist_len for j in
                j sl swap strlist_get
                let a n in
                    __ls_words@ a n smap_find drop
                    bit bor
                    let v in __ls_words@ a n v smap_set __ls_words! end
                end
            end
            sl strlist_free
        end
    end
end

[*, addr:ptr | len:int] -> [* | bits:any]
word __ls_word_bits
    __ls_words@ 0 == if
        256 smap_new __ls_words!
        __ls_keyword_list LW_KEYWORD __ls_words_add
        "word while for range let match struct cstruct cunion begin private" LW_OPENER __ls_words_add
        "const global sized_global field cfield extern callback import embed" LW_NAMES __ls_words_add
    end
    __ls_words@ -rot smap_find drop
end

[*, addr:ptr | len:int] -> [* | bool]
word __ls_keyword? __ls_word_bits LW_KEYWORD band 0 != end

# The document's path (a new string).
[*, uri:ptr | uri_len:int] -> [*, addr:ptr | len:int]
word __ls_path lsp_uri_to_path end

# A side of an effect of so many cells, nobody knows of what: "[*]", "[* | any]",
# "[*, any | any]".
[*, sb:ptr | cells:int] -> [* | sb:ptr]
word __ls_side
    let sb n in
        sb "[*" strbuf_append drop
        n for i in sb i 1 + n == if " | " else ", " end strbuf_append "any" strbuf_append drop end
        sb "]" strbuf_append
    end
end

# The effect of a definition of the compiler's model: the one above it, else
# one of the cells it takes and leaves ("": not known); a new string.
[* | def:ptr] -> [*, addr:ptr | len:int]
word __ls_made_effect
    let d in
        d "effect" json_get json_str dup if str_copy ret end 2drop
        d "in" json_get d "out" json_get
        let ni no in
            ni json_type JSON_INT == no json_type JSON_INT == and not if "" str_copy ret end
            64 strbuf_new ni json_int __ls_side " -> " strbuf_append no json_int __ls_side strbuf_detach
        end
    end
end

# The analysis's file of the path, or -1.
[*, path:ptr | path_len:int] -> [* | f:int]
word __ls_file_index
    let pa pn in
        ll_paths@ strlist_len for j in
            j dup ll_paths@ swap strlist_get pa pn streq if ret end
            drop
        end
        -1
    end
end

# Where the line (from 0) of a file of the analysis starts, as
# lsp_offset gives it: from the last token on it or before it.
[*, file:int | line:int] -> [* | offset:any]
word _ls_line_start
    let f line in
        f _ll_ftoks f _ll_ftext
        let toks ta tn in
            0 toks ll_ntoks
            let lo hi in
                while lo hi < do
                    lo hi + 2 /
                    let mid in toks mid 2 ll_tok line > if mid hi! else mid 1 + lo! end end
                end
                lo 0 == if ta tn line 0 lsp_offset ret end
                lo 1 -
                let i in
                    toks i 0 ll_tok toks i 3 ll_tok -
                    let at in ta at + tn at - line toks i 2 ll_tok - 0 lsp_offset at + end
                end
            end
        end
    end
end

# A {file line column} of the model in the analysis: the file (-1: not one of
# its) and the offset.
[* | place:ptr] -> [*, file:int | at:any]
word __ls_model_place
    let by in
        by if by "file" json_get json_str __ls_file_index else -1 end
        let f in
            f 0 < if -1 0 ret end
            f f _ll_ftext f by "line" json_get json_int 1 - 0 max _ls_line_start
            by "column" json_get json_int 1 - 0 max __ls_chars
        end
    end
end

# Where the definition is written: a template's word for one a make made, else
# its own place.
[* | def:int] -> [*, file:any | at:any]
word __ls_written_at
    let d in
        d ls_made_from @ >= if
            ls_written@ d ls_made_from @ - 2 * da_get
            let f in f 0 >= if f ls_written@ d ls_made_from @ - 2 * 1 + da_get ret end end
        end
        d 3 ll_def d 4 ll_def
    end
end

# The definitions compile-time code made, by the last good compile of the
# document, added to its analysis (those it has not found itself): each at
# the word that made it.
[*, uri:ptr | uri_len:int] -> [*]
word __ls_add_made
    ll_ndefs ls_made_from!
    ls_makers@ if
        ls_makers@ strlist_len for j in j ls_makers@ swap strlist_get str_free end
        ls_makers@ strlist_free
        ls_made_docs@ strlist_len for j in j ls_made_docs@ swap strlist_get str_free end
        ls_made_docs@ strlist_free ls_written@ da_free
    end
    strlist_new ls_makers! strlist_new ls_made_docs! 16 da_new ls_written!
    ls_models@ -rot smap_find not if drop ret end
    let model in
        model json_len for j in
            j model swap json_at
            let d in
                d "name" json_get json_str d "made_by" json_get
                let na nn by in
                    na nn ll_find 0 < if by "file" json_get json_str __ls_file_index else -1 end
                    let f in
                        f 0 >= if
                            by __ls_model_place nip
                            let at in
                                f at ll_tok_index 0 >= if
                                    d __ls_made_effect
                                    let ea en in
                                        na nn str_copy d "kind" json_get json_str "macro" streq if LD_MACRO else LD_FIELD end
                                        f at at ea en _ll_add_def
                                        ea en str_free
                                    end
                                    ls_makers@ by "name" json_get json_str str_copy strlist_push ls_makers!
                                    ls_made_docs@ d "doc" json_get json_str str_copy strlist_push ls_made_docs!
                                    d "written" json_get __ls_model_place
                                    let wf wat in ls_written@ wf da_push wat da_push ls_written! end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# What --emit-model wrote of the document's program (freed; empty: the
# compile failed, the last model stays): its made definitions kept, and
# the analysis made again when they are others.
[*, uri:ptr, uri_len:int, text:ptr | text_len:int] -> [*]
word __ls_set_model
    let ua un ta tn in
        tn 0 == if ta tn str_free ret end
        ta tn lines json_new_array
        let sl arr in
            sl strlist_len for j in
                j sl swap strlist_get trim
                let la ln in
                    la ln "\"made_by\":{" contains? if
                        # (a definition a line, a comma after it)
                        la la ln + 1 - u8@ ',' == if ln 1 - else ln end json_parse
                        dup if arr swap json_push arr! else drop end
                    end
                end
            end
            sl strlist_free ta tn str_free
            ls_models@ ua un smap_find if json_free else drop end
            ls_models@ ua un arr smap_set ls_models!
        end
        ls_cur_uri @ if ls_cur_uri @ ls_cur_uri_n @ ua un streq if ls_cur_uri @ ls_cur_uri_n @ str_free 0 ls_cur_uri! end end
    end
end

# The analysis of the open document (made again when it changed).
[*, uri:ptr | uri_len:int] -> [* | ok:bool]
word __ls_analyse
    let ua un in
        ls_cur_uri @ if
            ls_cur_uri @ ls_cur_uri_n @ ua un streq ls_cur_ver @ ua un lsp_doc_version == and if 1 ret end
        end
        ua un lsp_doc not if 2drop 0 ret end
        let ta tn in
            # (the text's copy: the document's own goes with its next change, and
            # the analysis after that starts from this one's)
            ua un __ls_path ta tn str_copy
            let pa pn ca cn in
                ls_text @ if ls_made_from @ ll_drop_defs pa pn ca cn ll_reanalyse ls_text @ ls_text_n @ str_free
                else pa pn ca cn ll_analyse end
                ca ls_text! cn ls_text_n!
                pa pn str_free
            end
            ua un __ls_add_made
            ls_cur_uri @ if ls_cur_uri @ ls_cur_uri_n @ str_free end
            ua un str_copy ls_cur_uri_n! ls_cur_uri!
            ls_cur_ver ua un lsp_doc_version !
        end
        1
    end
end

# A byte offset of the text as LSP's position, as lsp_position gives it, from
# the line of its token i, which starts at the offset or before it.
[*, text:ptr, text_len:int, toks:ptr, i:int | offset:int] -> [*, line:any | character:any]
word _ls_place
    let ta tn toks i off in
        toks i 0 ll_tok toks i 3 ll_tok -
        let at in
            ta at + tn at - off at - lsp_position swap toks i 2 ll_tok + swap
        end
    end
end

# A byte offset of a file of the analysis as LSP's position.
[*, file:int | offset:int] -> [*, line:any | character:any]
word __ls_pos16
    let f off in
        f off ll_tok_index
        let i in
            i 0 < if f _ll_ftext off lsp_position ret end
            f _ll_ftext f _ll_ftoks i off _ls_place
        end
    end
end

# Token i's range (LSP's units).
[*, file:int | i:int] -> [* | range:ptr]
word __ls_tok_range
    let f i in
        f f _ll_ftoks i 0 ll_tok __ls_pos16 f f _ll_ftoks i 1 ll_tok __ls_pos16 lsp_range
    end
end

# The document's token at the position (the one the position is in or at
# the end of), or -1.  The analysis is the document's.
[*, uri:ptr, uri_len:int, line:int | character:int] -> [* | i:int]
word __ls_tok_at
    let ua un l c in
        ll_doc_text @ ll_doc_n @ l c lsp_offset
        let off in
            0 off ll_tok_index
            let i in
                i 0 < if -1 ret end
                0 _ll_ftoks i 1 ll_tok off < if -1 ret end
                0 i _ll_tok_kind dup LK_WORD == swap LK_PUNCT == not and not if -1 ret end
                i
            end
        end
    end
end

# The definition token i of the document names (&NAME too, a global's NAME@,
# and p.x@ on a let name p with a struct's kind), or -1.
[* | i:int] -> [* | def:any]
word __ls_lookup
    dup 0 swap _ll_tok_text
    over u8@ 38 == over 1 > and if 1 - swap 1 + swap end
    ll_named
    dup 0 < if drop 0 swap ll_field_def else nip end
end

# A file of the analysis as a URI (the document's own for file 0; a new
# string).
[* | file:int] -> [*, addr:ptr | len:int]
word __ls_uri_of
    dup 0 == if drop ls_cur_uri @ ls_cur_uri_n @ str_copy ret end
    ll_paths@ swap strlist_get lsp_path_to_uri
end

# Where the definition is: its name token.
[* | def:int] -> [* | location:ptr]
word __ls_def_location
    __ls_written_at
    let f at in
        f __ls_uri_of
        let ua un in
            ua un f f at ll_tok_index __ls_tok_range
            lsp_location
            ua un str_free
        end
    end
end

# Where the last definition (or directive) that starts at or before the
# document's token i starts (0: none does).
[* | i:int] -> [* | offset:any]
word __ls_toplevel_before
    let i in
        while i 0 >= do
            0 i _ll_toplevel? if 0 _ll_ftoks i 0 ll_tok ret end
            -1 i+!
        end
        0
    end
end

# The stack after the document's token i, when it is in a word's body: its
# text (a new string).
[* | i:int] -> [*, addr:ptr|0, len:int | found:int]
word _ls_stack_at
    dup __ls_toplevel_before 0 _ll_ftoks 2 pick 0 ll_tok
    let i top at in
        ll_ndefs for d in
            # (a word named before the last definition's start ends before it)
            d 3 ll_def 0 == and-if d 2 ll_def LD_WORD == d 4 ll_def top >= and d 4 ll_def at < and end if
                d ll_body
                let from to in
                    i from >= i to < and if
                        d ll_stack_rows
                        let rows in
                            rows da_len 2 / for j in
                                j 2 *
                                let r in
                                    rows r da_get i == if
                                        rows r 1 + da_get ll_stack_text rows ll_rows_free 1 ret
                                    end
                                end
                            end
                            rows ll_rows_free
                        end
                    end
                end
            end
        end
        0 0 0
    end
end

# Drops the last string of the list, when there is one.
[* | sl:List(str)] -> [*]
word __ls_pop
    dup strlist_len 0 > if dup dup strlist_len 1 - 2 * da_truncate drop end
    drop
end

# The name of the loop the `for` or `range` token k of the open
# document starts (`N for NAME in`) when the loop's `in` ends by the
# offset, else "".
[*, k:int | off:int] -> [*, addr:ptr | len:int]
word __ls_loop_name
    let k off in
        0 k _ll_next
        let k1 in
            0 _ll_ftoks ll_ntoks
            let n in
                k1 n >= if "" ret end
                0 k1 _ll_next
                let k2 in
                    k2 n >= if "" ret end
                    0 k1 _ll_tok_kind LK_WORD ==
                    0 k2 _ll_tok_text "in" streq and
                    0 _ll_ftoks k2 1 ll_tok off <= and
                    0 k1 _ll_tok_text __ls_keyword? not and if
                        0 k1 _ll_tok_text
                    else
                        ""
                    end
                end
            end
        end
    end
end

# The open document's token from which the blocks open at the offset are
# counted: the last `word` before it (the blocks start anew there), or 0.
[* | offset:int] -> [* | i:int]
word __ls_scope_from
    let off in
        0 off 1 - ll_tok_index
        while dup 0 > and-if 0 over "word" _ll_tok_is? not end do 1 - end
        0 max
    end
end

# The names of the loops (`N for NAME in`, `A B range NAME in`) whose bodies the offset of the open document is in, as a new
# string list (pointing into the document's text).
[* | offset:int] -> [* | names:ptr]
word __ls_loop_names
    let off in
        strlist_new off __ls_scope_from 0 0
        let stk k pend done_ in
            0 _ll_ftoks ll_ntoks
            let n in
                while k n < done_ not and do
                    0 _ll_ftoks k 0 ll_tok off >= if
                        1 done_!
                    else
                        0 k _ll_tok_kind LK_WORD == if
                            0 k _ll_tok_text
                            let a n2 in
                                a n2 is? ["end" | "again"] if stk __ls_pop end
                                a n2 "word" streq if stk 0 da_truncate drop stk "" strlist_push stk! end
                                a n2 "elif" streq if 1 pend+! end
                                a n2 "if" streq if
                                    pend 0 > if -1 pend+! else stk "" strlist_push stk! end
                                end
                                a n2 is? ["while" | "begin" | "match"] if stk "" strlist_push stk! end
                                a n2 is? ["for" | "range"] if
                                    stk k off __ls_loop_name strlist_push stk!
                                end
                            end
                        end
                        1 k+!
                    end
                end
            end
            strlist_new
            let out_ in
                stk strlist_len for
                    stk stk strlist_len r@ - strlist_get
                    dup if out_ -rot strlist_push out_! else 2drop end
                end
                stk strlist_free
                out_
            end
        end
    end
end

# Whether token i of the open document is the name a loop declares (`for
# NAME in`).
[* | i:int] -> [* | bool]
word __ls_loop_decl?
    let i in
        i 1 < if 0 ret end
        0 i _ll_tok_kind LK_WORD != if 0 ret end
        0 i 1 - _ll_tok_text
        let a n in
            a n is? ["for" | "range"] not if 0 ret end
            i 1 + 0 _ll_ftoks ll_ntoks >= if 0 ret end
            0 i 1 + _ll_tok_text "in" streq
        end
    end
end

# Whether token i of the open document is a loop name inside the loop's
# body, or where it is declared.
[* | i:int] -> [* | bool]
word __ls_loop_local?
    let i in
        0 i _ll_tok_kind LK_WORD != if 0 ret end
        i __ls_loop_decl? if 1 ret end
        0 _ll_ftoks i 0 ll_tok __ls_loop_names
        let names in
            names 0 i _ll_tok_text strlist_contains?
            names strlist_free
        end
    end
end

# A let's name (NAME or NAME:KIND) added
# to the names as four entries: the name, a suffix (a str's parts: .ptr,
# .len), what it is and its kind (each in the document's text or a
# literal: nothing to free); a str's two parts too.
[*, names:ptr, addr:ptr | len:int] -> [* | names:ptr]
word __ls_frame_add
    let sl a n in
        a n 58 _ll_cut
        let na nn in
            nn n < if a nn + 1 + n nn - 1 - else "" end
            let ka kn in
                sl na nn strlist_push "" strlist_push
                "let local (its value)" strlist_push ka kn strlist_push
                ka kn "str" streq if
                    na nn strlist_push ".ptr" strlist_push "the pointer of the str local" strlist_push "" strlist_push
                    na nn strlist_push ".len" strlist_push "the length of the str local" strlist_push "" strlist_push
                end
            end
        end
    end
end

# Local j's name (its suffix added), a new string.
[*, names:ptr | j:int] -> [*, addr:ptr | len:int]
word __ls_frame_label
    let sl j in sl j 4 * strlist_get sl j 4 * 1 + strlist_get str_cat end
end

# What local j is, with its kind, a new string.
[*, names:ptr | j:int] -> [*, addr:ptr | len:int]
word __ls_frame_text
    let sl j in
        sl j 4 * 2 + strlist_get sl j 4 * 3 + strlist_get
        let da dn ka kn in
            kn if da dn ", kind " str_cat let xa xn in xa xn ka kn str_cat xa xn str_free end else da dn str_copy end
        end
    end
end

# The names of the let blocks open at the offset of the open
# document (their `in` before it), four entries each (see
# __ls_frame_add), as a new string list.
[* | offset:int] -> [* | names:ptr]
word __ls_frame_names
    let off in
        16 da_new off __ls_scope_from 0 0
        let stk k pend done_ in
            0 _ll_ftoks ll_ntoks
            let n in
                while k n < done_ not and do
                    0 _ll_ftoks k 0 ll_tok off >= if
                        1 done_!
                    else
                        0 k _ll_tok_kind LK_WORD == if
                            0 k _ll_tok_text
                            let a n2 in
                                a n2 is? ["end" | "again"] if stk da_len if stk da_pop 2drop end end
                                a n2 "word" streq if stk 0 da_truncate drop stk -1 da_push stk! end
                                a n2 "elif" streq if 1 pend+! end
                                a n2 "if" streq if
                                    pend 0 > if -1 pend+! else stk -1 da_push stk! end
                                end
                                a n2 is? ["while" | "begin" | "match" | "for" | "range" | "defer" |
                                    "arena-scope" | "task-group" | "task-group-ms"]
                                if stk -1 da_push stk! end
                                a n2 "let" streq if stk k da_push stk! end
                            end
                        end
                        1 k+!
                    end
                end
            end
            strlist_new 0 _ll_ftoks ll_ntoks
            let out_ nt in
                stk da_len for k in
                    k stk swap da_get
                    let b in
                        b 0 >= if
                            # (its names, seen from its in on)
                            b 1 +
                            let j in
                                while j nt < and-if 0 j _ll_tok_text "in" streq not end do
                                    1 j+!
                                end
                                j nt < and-if 0 _ll_ftoks j 0 ll_tok off < end if
                                    b 1 +
                                    let m in
                                        while m j < do
                                            0 m _ll_tok_text _ll_names_local? if
                                                out_ 0 m _ll_tok_text __ls_frame_add out_!
                                                # (a struct's field: its kind is the field's)
                                                0 m ll_taken_type let t:str in
                                                    t.len if out_ as List(str) __ls_pop out_ t strlist_push out_! end
                                                end
                                            end
                                            1 m+!
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
                stk da_free
                out_
            end
        end
    end
end

# Token i of the document is the q of a `q(`: the quotation, also where a
# local is called q.
[* | i:int] -> [* | bool]
word __ls_quotation?
    let i in
        0 i "q" _ll_tok_is? 0 i 1 + "(" _ll_tok_is? and and-if
            0 i 1 + _ll_tok_text drop 0 i _ll_tok_text drop 1 + ==
        end
    end
end

# What the let local token i of the open document names is
# (NAME, NAME! or NAME+! setting a let local, or &NAME its address), a new string;
# found 0 when it names none.
[* | i:int] -> [*, addr:ptr|0, len:int | found:int]
word __ls_frame_detail
    let i in
        0 i _ll_tok_kind LK_WORD != i __ls_quotation? or if 0 0 0 ret end
        0 _ll_ftoks i 0 ll_tok __ls_frame_names
        0 i _ll_tok_text
        let names a n in
            n 1 > and-if a u8@ '&' == end let addr in
                addr if 1 a+! -1 n+! end
                0 0 0
                names strlist_len 4 / for j in
                    names j __ls_frame_label
                    let na nn in
                        na nn a n streq
                        n nn > addr not and and-if a nn na nn streq a n ll_local_set n nn - == and end if n nn - else 0 end
                        let same st in
                            same st or if
                                rot rot 2dup or if str_free else 2drop end drop
                                names j __ls_frame_text
                                st addr or if st 2 == if "adds to " elif st if "sets " else "the address of the cell of " end 2swap 2dup >r >r str_cat r> r> str_free end 1
                            end
                        end
                        na nn str_free
                    end
                end
                names strlist_free
            end
        end
    end
end

# A hover with the buffer's Markdown (freed) over token i.
[*, sb:ptr | i:int] -> [* | result:ptr]
word __ls_md_hover
    let sb i in
        json_new_object
        json_new_object "kind" "markdown" json_new_str json_set "value" sb strbuf_str json_new_str json_set
        sb strbuf_free
        let r c in
            r "contents" c json_set "range" 0 i __ls_tok_range json_set
        end
    end
end

[* | params:ptr] -> [* | result:ptr|0]
word ls_hover
    let p in
        p lsp_param_uri 2dup __ls_analyse not if 2drop 0 ret end
        p lsp_param_pos __ls_tok_at
        let i in
            i 0 < if 0 ret end
            i __ls_loop_local? if
                256 strbuf_new "`" strbuf_append 0 i _ll_tok_text strbuf_append
                "`: loop index (of `for` or `range`)" strbuf_append i __ls_md_hover ret
            end
            i __ls_frame_detail if
                let da dn in
                    256 strbuf_new "`" strbuf_append 0 i _ll_tok_text strbuf_append "`: " strbuf_append
                    da dn strbuf_append
                    da dn str_free
                    i __ls_md_hover ret
                end
            else
                2drop
            end
            1024 strbuf_new
            let sb in
                i __ls_lookup
                let d in
                    d 0 >= if
                        d 2 ll_def LD_ENUM == if
                            sb "```l2\n" strbuf_append d _ll_form_text strbuf_append "\n```" strbuf_append drop
                        else
                            sb "```l2\n" strbuf_append d ll_def_name strbuf_append " " strbuf_append
                            d ll_hover_effect let ea en in ea en strbuf_append ea en str_free end
                            "\n```" strbuf_append drop
                        end
                        d 2 ll_def LD_MEMBER == if
                            d _ll_member_value if sb "\n\n= " strbuf_append swap strbuf_append_int drop else drop end
                        end
                        d ls_made_from @ >= if ls_made_docs@ d ls_made_from @ - strlist_get else "" end
                        dup if str_copy else 2drop d ll_doc end
                        let da dn in
                            dn if sb "\n\n" strbuf_append da dn strbuf_append drop end
                            da dn str_free
                        end
                        d ls_made_from @ >= if
                            sb "\n\nmade by `" strbuf_append ls_makers@ d ls_made_from @ - strlist_get strbuf_append
                            "` at " strbuf_append ll_paths@ d 3 ll_def strlist_get path_base strbuf_append
                            ":" strbuf_append d ll_def_line
                            strbuf_append_int drop
                        elif d 3 ll_def if
                            sb "\n\ndefined in " strbuf_append ll_paths@ d 3 ll_def strlist_get strbuf_append
                            ":" strbuf_append d ll_def_line
                            strbuf_append_int drop
                        end
                    end
                    i _ls_stack_at if
                        let sa sn in
                            sb strbuf_len if sb "\n\n" strbuf_append drop end
                            sb "stack after `" strbuf_append 0 i _ll_tok_text strbuf_append "`: `" strbuf_append
                            sa sn strbuf_append "`" strbuf_append drop
                            sa sn str_free
                        end
                    else
                        2drop
                    end
                    d 0 < 0 i _ll_tok_text __ls_keyword? and if
                        sb strbuf_len if sb "\n\n" strbuf_append drop end
                        sb "`" strbuf_append 0 i _ll_tok_text strbuf_append "`: keyword" strbuf_append drop
                    end
                end
                sb strbuf_len 0 == if sb strbuf_free 0 ret end
                sb i __ls_md_hover
            end
        end
    end
end

[* | params:ptr] -> [* | result:ptr|0]
word ls_definition
    let p in
        p lsp_param_uri 2dup __ls_analyse not if 2drop 0 ret end
        p lsp_param_pos __ls_tok_at
        dup 0 < if drop 0 ret end
        __ls_lookup
        dup 0 < if drop 0 ret end
        __ls_def_location
    end
end

[*, a:int | b:int] -> [* | order:int]
word __ls_cmp_names swap ll_def_name rot ll_def_name strcmp end

# A completion snippet.
[*, array:ptr, label:ptr, label_len:int, text:ptr | text_len:int] -> [* | array:ptr]
word __ls_snippet
    let arr la ln ta tn in
        json_new_object "label" la ln json_new_str json_set "kind" 15 json_new_int json_set
        "insertText" ta tn json_new_str json_set "insertTextFormat" 2 json_new_int json_set
        "detail" "snippet" json_new_str json_set
        arr swap json_push
    end
end

# A definition's kind as a CompletionItemKind.
[* | kind:any] -> [* | n:int]
word __ls_item_kind
    dup LD_MACRO == if drop 15 ret end
    dup LD_CONST == if drop 21 ret end
    dup LD_GLOBAL == if drop 6 ret end
    dup LD_ENUM == if drop 13 ret end
    dup LD_MEMBER == if drop 20 ret end
    LD_STRUCT == if 22 ret end
    3
end

# A definition's kind as a SymbolKind.
[* | kind:any] -> [* | n:int]
word __ls_symbol_kind
    dup LD_CONST == if drop 14 ret end
    dup LD_GLOBAL == if drop 13 ret end
    dup LD_ENUM == if drop 10 ret end
    dup LD_MEMBER == if drop 22 ret end
    LD_STRUCT == if 23 ret end
    12
end

# The words of a let name with a struct's kind (p.x@, p.x!, ...), completion
# items (items: the array's cell).
[*, name:ptr, name_len:int, kind:ptr, kind_len:int | items:ptr] -> [*]
word __ls_field_items
    let a n ka kn arr in
        kn 0 == if ret end
        ka kn ll_find
        let d in
            d 0 < if ret end
            d 1 +
            while dup ll_ndefs < and-if dup 2 ll_def LD_FIELD == over ll_def_name ka kn starts_with? and end do
                dup ll_def_name
                let xa xn in
                    # (not the struct's own .size and .align)
                    dup 4 ll_def d 4 ll_def != xn kn > and if
                        a n xa kn + xn kn - str_cat
                        let la ln in
                            arr @ json_new_object "label" la ln json_new_str json_set "kind" 5 json_new_int json_set
                            "detail" xa xn json_new_str json_set json_push arr swap !
                            la ln str_free
                        end
                    end
                end
                1 +
            end
            drop
        end
    end
end

# A global's words NAME@, NAME!, NAME+! and NAME-! as completion items (one the
# program defines itself is listed as its own).
[*, array:a, name:ptr | name_len:int] -> [* | array:a]
word __ls_global_items
    let arr na nn in
        "[* | int] -> [*]" "-!" "[* | int] -> [*]" "+!" "[* | a:any] -> [*]" "!" "[*] -> [* | a:any]" "@"
        4 for
            let ea en sa sn in
                na nn sa sn str_cat let la ln in
                    la ln ll_find 0 < if
                        arr json_new_object "label" la ln json_new_str json_set
                        "kind" 6 json_new_int json_set "detail" ea en json_new_str json_set json_push arr!
                    end
                    la ln str_free
                end
            end
        end
        arr
    end
end

# The keywords, snippets for the blocks, and the words in scope (not
# those starting __), each with its effect.
[* | params:ptr] -> [* | result:ptr]
word ls_completion
    let p in
        json_new_array
        __ls_keywords
        let arr kws in
            0
            while dup kws strlist_len < do
                arr json_new_object "label" kws 5 pick strlist_get json_new_str json_set
                "kind" 14 json_new_int json_set json_push arr!
                1 +
            end
            drop
            kws strlist_free
            arr "word" "word ${1:name}\n    $0\nend" __ls_snippet
            "if" "if\n    $0\nend" __ls_snippet
            "if-else" "if\n    $1\nelse\n    $0\nend" __ls_snippet
            "if-elif-else" "if\n    $1\nelif $2 if\n    $3\nelse\n    $0\nend" __ls_snippet
            "for" "for\n    $0\nend" __ls_snippet
            "while" "while $1 do\n    $0\nend" __ls_snippet
            "let" "let ${1:x} in\n    $0\nend" __ls_snippet
            "defer" "defer\n    $0\nend" __ls_snippet
            "arena-scope" "arena-scope\n    $0\nend" __ls_snippet
            "task-group" "task-group\n    $0\nend" __ls_snippet
            "task-group-ms" "${1:1000} task-group-ms\n    $0\nend" __ls_snippet
            "and-if" "and-if $0 end" __ls_snippet
            "or-if" "or-if $0 end" __ls_snippet
            "static-assert" "static-assert $1 \"${2:message}\" end$0" __ls_snippet
            "type" "type ${1:Name} ${2:int}$0" __ls_snippet
            "embed" "embed ${1:NAME} \"${2:path}\"$0" __ls_snippet
            "match" "match\n    $0\nend" __ls_snippet
            "enum" "enum ${1:Name} $0 end" __ls_snippet
            "bits" "bits ${1:Name} $0 end" __ls_snippet
            "variant" "variant ${1:Name}\n    case ${2:name} $0\nend" __ls_snippet
            "grammar" "grammar ${1:Name}\n    skip [' '\\t\\n]*\n    rule ${2:start} -> ${3:int} = $0\nend" __ls_snippet
            "format" "format ${1:Name} ${2:big}\n    field ${3:size} ${4:u32}\n    $0\nend" __ls_snippet
            "page" "page ${1:name}(${2:title}:${3:str})\n    $0\nend" __ls_snippet
            "routes" "routes ${1:site}\n    GET /$2 ${3:home}\n    $0\nend" __ls_snippet
            "template" "template ${1:Name}(${2:T})\n    $0\nend" __ls_snippet
            "make" "make ${1:Ints} ${2:Vec}(${3:int})$0" __ls_snippet arr!
            p lsp_param_uri __ls_analyse if
                # (the loops' names the position is inside)
                ll_doc_text @ ll_doc_n @ p lsp_param_pos lsp_offset __ls_loop_names
                let ln in
                    ln strlist_len for
                        arr json_new_object "label" ln ln strlist_len r@ - strlist_get json_new_str json_set
                        "kind" 6 json_new_int json_set "detail" "loop index" json_new_str json_set
                        json_push arr!
                    end
                    ln strlist_free
                end
                # (the let blocks' names the position is inside)
                ll_doc_text @ ll_doc_n @ p lsp_param_pos lsp_offset __ls_frame_names
                let fns in
                    fns strlist_len 4 / for j in
                        fns j __ls_frame_label fns j __ls_frame_text
                        let la ln2 da dn in
                            arr json_new_object "label" la ln2 json_new_str json_set
                            "kind" 6 json_new_int json_set "detail" da dn json_new_str json_set
                            json_push arr!
                            la ln2 str_free da dn str_free
                            fns j 4 * strlist_get fns j 4 * 3 + strlist_get &arr __ls_field_items
                        end
                    end
                    fns strlist_free
                end
                # (each name once, its newest definition, sorted)
                ll_ndefs da_new 0
                let ids_ d in
                    while d ll_ndefs < do
                        d ll_def_name ll_find d == d ll_def_name "__" starts_with? not and if
                            ids_ d da_push ids_!
                        end
                        1 d+!
                    end
                    ids_ q( __ls_cmp_names ) da_sort_by drop
                    0 d!
                    while d ids_ da_len < do
                        ids_ d da_get
                        let x in
                            arr json_new_object "label" x ll_def_name json_new_str json_set
                            "kind" x 2 ll_def __ls_item_kind json_new_int json_set
                            x ll_effect
                            let ea en in
                                en if "detail" ea en json_new_str json_set end
                            end
                            json_push arr!
                            x 2 ll_def LD_GLOBAL == if arr x ll_def_name __ls_global_items arr! end
                        end
                        1 d+!
                    end
                    ids_ da_free
                end
            end
            json_new_object "isIncomplete" 0 json_new_bool json_set "items" arr json_set
        end
    end
end

# The .sl files under the directory (not in directories starting with .,
# build and node_modules), up to 2000.
[*, list:ptr, dir:ptr | dir_len:int] -> [* | list:ptr]
word __ls_walk
    let sl da dn in
        da dn listdir ignore
        let dl in
            0
            while dup dl dl_len < sl strlist_len 2000 < and do
                dl over dl_name
                let na nn in
                    na u8@ 46 != na nn "build" streq not and na nn "node_modules" streq not and if
                        da dn na nn path_join
                        let pa pn in
                            dl over dl_type DT_DIR == if
                                sl pa pn __ls_walk sl!
                                pa pn str_free
                            elif pa pn ".sl" ends_with? if
                                sl pa pn strlist_push sl!
                            else
                                pa pn str_free
                            end
                        end
                    end
                end
                1 +
            end
            drop
            dl dl_free
        end
        sl
    end
end

global __ls_nopen       # how many of __ls_texts's are open documents

# Frees what __ls_texts gave: the lists, and the strings of the files that
# are not open.
[*, uris:ptr | texts:ptr] -> [*]
word __ls_texts_free
    let uris texts in
        uris strlist_len __ls_nopen @ - 0 max for j in
            j __ls_nopen @ +
            dup uris swap strlist_get str_free
            texts swap strlist_get str_free
        end
        uris strlist_free texts strlist_free
    end
end

# The open documents and the workspace's .sl files that are not open:
# their URIs and texts (string lists: __ls_texts_free).
[*] -> [*, uris:ptr | texts:ptr]
word __ls_texts
    lsp_docs dup strlist_len __ls_nopen! strlist_new
    let uris texts_ in
        0
        while dup uris strlist_len < do
            texts_ uris 2 pick strlist_get lsp_doc drop strlist_push texts_!
            1 +
        end
        drop
        ls_root @ if
            strlist_new ls_root @ ls_root_n @ __ls_walk
            let files in
                0
                while dup files strlist_len < do
                    files over strlist_get lsp_path_to_uri
                    let ua un in
                        ua un lsp_doc nip nip not if
                            files over strlist_get file_read 0 == if
                                let ta tn in
                                    uris ua un strlist_push uris!
                                    texts_ ta tn strlist_push texts_!
                                end
                            else
                                2drop ua un str_free
                            end
                        else
                            ua un str_free
                        end
                    end
                    files over strlist_get str_free
                    1 +
                end
                drop
                files strlist_free
            end
        end
        uris texts_
    end
end

# Where the name starts in the token: 0 for NAME, 1 for &NAME, else -1.  A
# global's NAME@, NAME! and NAME+! name it too.
[*, token:ptr, token_len:int, name:ptr | name_len:int] -> [* | skip:int]
word _ls_name_skip
    let xa xn na nn in
        xn nn < if -1 ret end
        xa xn na nn streq if 0 ret end
        xn 1 > and-if xa u8@ '&' == end if 1 else 0 end
        let skip in
            skip xa+! xn skip - xn!
            xn nn < if -1 ret end
            xa nn na nn streq not if -1 ret end
            xn nn == if skip ret end
            # (longer: one of a global's)
            xa xn ll_global_part nn == if skip else -1 end
        end
    end
end

# The name a rename gives, where the word renamed (old) is a global's NAME@,
# NAME! or NAME+! (name_len NAME's length, 0: it is not) and the new one is
# given like it: without the end the two have.
[*, new:ptr, new_len:int, old:ptr, old_len:int | name_len:int] -> [*, new:ptr | new_len:int]
word _ls_new_name
    let ra rn oa on nn in
        nn if
            ra rn oa nn + on nn - ends_with? rn on nn - > and if ra rn on nn - - ret end
        end
        ra rn
    end
end

# Each token NAME (and &NAME) in the open documents and the workspace's
# files: a JSON array of locations (the name's range in each).
[*, name:ptr | name_len:int] -> [* | locations:ptr]
word __ls_occurrences
    let na nn in
        json_new_array __ls_texts
        let arr uris texts in
            0
            while dup uris strlist_len < do
                texts over strlist_get uris 3 pick strlist_get
                let ta tn ua un in
                    # (the tokens only of a text that has the name)
                    ta tn na nn index_of 0 >= if ta tn else "" end ll_tokens
                    let toks in
                        0
                        while dup toks ll_ntoks < do
                            toks over 4 ll_tok LK_WORD == if
                                dup ta tn toks 3 pick ll_text
                                na nn _ls_name_skip
                                let i skip in
                                    skip 0 >= if
                                        toks i 0 ll_tok skip +
                                        let at in
                                            ta tn toks i at _ls_place ta tn toks i at nn + _ls_place lsp_range
                                            ua un rot lsp_location arr swap json_push arr!
                                        end
                                    end
                                end
                            end
                            1 +
                        end
                        drop
                        toks da_free
                    end
                end
                1 +
            end
            drop
            uris texts __ls_texts_free
            arr
        end
    end
end

# The places of the local at the request's position, as __ls_occurrences gives
# them; 0 when no local is there.
[* | params:ptr] -> [* | locations:ptr|0]
word __ls_local_places
    let p in
        p lsp_param_uri 2dup __ls_analyse not if 2drop 0 ret end
        2dup p lsp_param_pos __ls_tok_at
        let ua un i in
            i 0 < if 0 ret end
            0 0 _ll_ftoks i 0 ll_tok ll_local_places let places in
                places 0 == if 0 ret end
                json_new_array
                places da_len 2 / for k in
                    places k 2 * da_get places k 2 * 1 + da_get let at n in
                        ua un 0 at __ls_pos16 0 at n + __ls_pos16 lsp_range lsp_location json_push
                    end
                end
                places da_free
            end
        end
    end
end

# For each of these places, whether it is a struct's field too (see ll_field_local?);
# 0 when there are none.
[* | params:ptr] -> [* | flags:ptr|0]
word __ls_field_places
    let p in
        p lsp_param_uri p lsp_param_pos __ls_tok_at let i in
            i 0 < if 0 ret end
            0 0 _ll_ftoks i 0 ll_tok ll_local_places let places in
                places 0 == if 0 ret end
                16 da_new let flags in
                    places da_len 2 / for k in flags 0 places k 2 * da_get ll_field_local? da_push flags! end
                    places da_free
                    flags
                end
            end
        end
    end
end

# The name of the word at the request's position (without a &).
[* | params:ptr] -> [*, addr:ptr|0, len:int | ok:bool]
word __ls_name_at
    let p in
        p lsp_param_uri 2dup __ls_analyse not if 2drop 0 0 0 ret end
        p lsp_param_pos __ls_tok_at
        dup 0 < if drop 0 0 0 ret end
        0 swap _ll_tok_text
        over u8@ 38 == over 1 > and if 1 - swap 1 + swap end
        1
    end
end

[* | params:ptr] -> [* | result:ptr]
word ls_references
    dup __ls_local_places dup if nip ret end drop
    __ls_name_at not if 2drop json_new_array ret end
    2dup ll_global_part dup if nip else drop end
    __ls_occurrences
end

# A copy of a range node.
[* | range:ptr] -> [* | range:ptr]
word __ls_range_copy
    let r in
        r "start" json_get "line" json_get json_int r "start" json_get "character" json_get json_int
        r "end" json_get "line" json_get json_int r "end" json_get "character" json_get json_int
        lsp_range
    end
end

# The edits renaming the word everywhere it occurs; an error for a word
# defined outside the workspace.
[* | params:ptr] -> [* | result:ptr|0]
word ls_rename
    let p in
        p __ls_name_at not if 2drop 0 ret end
        2dup ll_global_part p __ls_local_places
        let na nn part local in
            # (a local's is its places' length)
            local if
                local 0 json_at "range" json_get dup "end" json_get "character" json_get json_int
                swap "start" json_get "character" json_get json_int - part!
            end
            na nn let oa on in
            part if part nn! end
            local if -1 else na nn ll_find end
            let d in
                d 0 >= if
                    d 3 ll_def if
                        ll_paths@ d 3 ll_def strlist_get
                        let fa fn in
                            ls_root @ 0 == fa fn ls_root @ ls_root_n @ starts_with? not or if
                                128 strbuf_new "'" strbuf_append na nn strbuf_append
                                "' is defined outside the workspace (" strbuf_append fa fn strbuf_append
                                ")" strbuf_append
                                let sb in LSP_INVALID_PARAMS sb strbuf_str lsp_fail sb strbuf_free end
                                0 ret
                            end
                        end
                    end
                end
            end
            p "newName" json_get json_str oa on part _ls_new_name
            end
            # (the places that are a field's name too: `x: NEW`)
            local if p __ls_field_places else 0 end
            local dup not if drop na nn __ls_occurrences end json_new_object
            let ra rn fields locs changes in
                locs json_len for at in
                    locs at json_at
                    let loc in
                        loc "uri" json_get json_str
                        let ua un in
                            changes ua un json_get 0 == if
                                changes ua un json_new_array json_set changes!
                            end
                            changes ua un json_get
                            json_new_object "range" loc "range" json_get __ls_range_copy json_set
                            "newText"
                            fields and-if fields at da_get end if
                                na part ": " str_cat let b:str in
                                    b ra rn str_cat let t:str in t json_new_str t str_free end
                                    b str_free
                                end
                            else ra rn json_new_str end
                            json_set
                            json_push drop
                        end
                    end
                end
                locs json_free fields if fields da_free end
                json_new_object "changes" changes json_set
            end
        end
    end
end

# The document's definitions (not the words its structs make).
[* | params:ptr] -> [* | result:ptr]
word ls_document_symbols
    let p in
        json_new_array
        p lsp_param_uri __ls_analyse not if ret end
        let arr in
            0
            while dup ll_ndefs < do
                let d in
                    d 3 ll_def 0 == d 2 ll_def LD_FIELD != and if
                        0 d 5 ll_def ll_tok_index 0 d 4 ll_def ll_tok_index
                        let kw nt in
                            0 0 _ll_ftoks kw 0 ll_tok __ls_pos16 0 0 _ll_ftoks nt 1 ll_tok __ls_pos16 lsp_range
                            0 nt __ls_tok_range
                            let r sel in
                                arr json_new_object "name" d ll_def_name json_new_str json_set
                                "kind" d 2 ll_def __ls_symbol_kind json_new_int json_set
                                "range" r json_set "selectionRange" sel json_set json_push arr!
                            end
                        end
                    end
                    d 1 +
                end
            end
            drop
            arr
        end
    end
end

# The numbers of inputs and outputs of the first `[...] -> [...]` in the
# text (names ignored, `*` the rest), ok 0 when there is none or a side
# is not known (`...`).
[*, addr:ptr | len:int] -> [*, nin:int, nout:int | ok:bool]
word __ls_shape
    _ll_effect_in not if 2drop 0 0 0 ret end
    let a n in
        a n "" _ll_items
        let ins outs ok in
            ok not if a n str_free 0 0 0 ret end
            ins strlist_len outs strlist_len
            ins strlist_free outs strlist_free
            a n str_free
            1
        end
    end
end

# Adds the definitions of a file's text to the array: the names holding
# the query, or in mode 1 (an `effect:SHAPE` query) the words whose
# effect has the shape.
[*, arr:ptr, ua:ptr, un:int, ta:ptr, tn:int, qa:ptr, qn:int | mode:bool] -> [* | arr:ptr]
word __ls_symbols_in
    let arr ua un ta tn qa qn mode in
        0 0 0
        let qi qo ok in
            mode if
                qa 7 + qn 7 - __ls_shape ok! qo! qi!
                ok not if arr ret end
            end
            ta tn ll_tokens
            let toks in
                0
                while dup toks ll_ntoks 1 - < arr json_len 1000 < and do
                    dup let ti in
                        ta tn toks ti __ls_symbol_at
                        let kind in
                            kind 0 >= if
                                ta tn toks ti 1 + ll_text
                                let na nn in
                                    mode if
                                        ta tn toks ti 0 ll_tok _ll_effect_above
                                        let s e has in
                                            ta s + e s - __ls_shape
                                            let ni no known in has known and ni qi == and no qo == and end
                                        end
                                    else
                                        na nn to_lower
                                        let xa xn in xa xn qa qn index_of 0 >= qn 0 == or xa xn str_free end
                                    end
                                    if
                                        arr ua un ta tn toks ti 1 + na nn kind __ls_symbol_add arr!
                                    end
                                end
                            end
                        end
                    end
                    1 +
                end
                drop
                toks da_free
            end
            arr
        end
    end
end

# Adds the symbol of token i (the name of a definition) to the array.
[*, arr:ptr, ua:ptr, un:int, ta:ptr, tn:int, toks:ptr, i:int, name:ptr, name_len:int | kind:int] -> [* | arr:ptr]
word __ls_symbol_add
    let arr ua un ta tn toks i na nn kind in
        toks i 0 ll_tok
        let at in
            ta tn toks i at _ls_place ta tn toks i at nn + _ls_place lsp_range
            ua un rot lsp_location
            let loc in
                arr na nn kind loc __ls_symbol_push
            end
        end
    end
end

[*, arr:ptr, name:ptr, name_len:int, kind:int | location:ptr] -> [* | arr:ptr]
word __ls_symbol_push
    let arr na nn kind loc in
        arr json_new_object "name" na nn json_new_str json_set
        "kind" kind json_new_int json_set "location" loc json_set
        json_push
    end
end

# The SymbolKind of what token i defines, the keyword of a name after it, or -1.
[*, text:ptr, text_len:int, toks:ptr | i:int] -> [* | kind:int]
word __ls_symbol_at
    let ta tn toks i in
        toks i 4 ll_tok LK_WORD == toks i 1 + 4 ll_tok LK_WORD == and not if -1 ret end
        ta tn toks i ll_text __ls_symbol_keyword
        # (enum.sl's forms: only in the first column, the
        # words may be a program's own)
        dup 10 == toks i 3 ll_tok 0 != and if drop -1 end
    end
end

# The names a file defines, kept until the file changes: a client asks for the
# workspace's symbols at each letter of a query.
struct LsSymbols
    field changed int           # the file's time of change when it was read
    field names List(str)       # each name, and the same in lower case
    field places List(int)      # its kind, and where it starts and ends: two lines and characters
end

global __ls_symbol_files:Map(str LsSymbols)     # by path

# The symbols of a file (0: it cannot be read).
[*, path:ptr | path_len:int] -> [* | symbols:LsSymbols]
word __ls_file_symbols
    let pa pn in
        __ls_symbol_files@ 0 == if 256 smap_new __ls_symbol_files! end
        pa pn file_mtime_ns ignore
        __ls_symbol_files@ pa pn smap_find
        let changed s:LsSymbols known in
            known if
                changed s.changed@ == changed 0 != and if s ret end
                s.names@ strlist_len for i in s.names@ i strlist_get str_free end
                s.names@ strlist_free s.places@ da_free
            else
                LsSymbols.size halloc s!
                __ls_symbol_files@ pa pn s smap_set __ls_symbol_files!
            end
            strlist_new s.names! 16 da_new s.places! 0 s.changed!
            pa pn file_read if 2drop 0 ret end
            changed s.changed!
            let ta tn in
                ta tn ll_tokens let toks in
                    toks ll_ntoks 1 - 0 max for i in
                        ta tn toks i __ls_symbol_at let kind in
                            kind 0 >= if
                                ta tn toks i 1 + ll_text toks i 1 + 0 ll_tok let na nn at in
                                    s.names@ na nn str_copy strlist_push na nn to_lower strlist_push s.names!
                                    ta tn toks i 1 + at _ls_place ta tn toks i 1 + at nn + _ls_place
                                    let l c el ec in
                                        s.places@ kind da_push l da_push c da_push el da_push ec da_push s.places!
                                    end
                                end
                            end
                        end
                    end
                    toks da_free
                end
                ta tn str_free
            end
            s
        end
    end
end

# The definitions in the workspace's files (and the open documents) whose
# names hold the query (case aside), up to 1000; for a query `effect:`
# and a stack effect (`effect:[*, ptr | int:a] -> [* | int:a]`) the documented
# words whose effect has that shape (the same number of inputs and
# outputs; names ignored, `*` the rest, spaces free).
[* | params:ptr] -> [* | result:ptr]
word ls_workspace_symbols
    "query" json_get json_str to_lower
    json_new_array
    let qa qn arr in
        qa qn "effect:" starts_with? if
            __ls_texts let uris texts in
                uris strlist_len for i in
                    arr json_len 1000 < if arr uris i strlist_get texts i strlist_get qa qn 1 __ls_symbols_in arr! end
                end
                uris texts __ls_texts_free
            end
        else
            lsp_docs let uris:List(str) in
                uris strlist_len for i in
                    arr json_len 1000 < if arr uris i strlist_get 2dup lsp_doc drop qa qn 0 __ls_symbols_in arr! end
                end
                uris strlist_free
            end
            ls_root @ if
                strlist_new ls_root @ ls_root_n @ __ls_walk let files in
                    files strlist_len for i in
                        arr json_len 1000 < if arr files i strlist_get qa qn __ls_symbols_of arr! end
                        files i strlist_get str_free
                    end
                    files strlist_free
                end
            end
        end
        qa qn str_free
        arr
    end
end

# Adds a file's symbols whose names hold the query to the array, up to 1000 (an open
# document's are its text's).
[*, arr:ptr, path:ptr, path_len:int, query:ptr | query_len:int] -> [* | arr:ptr]
word __ls_symbols_of
    let arr pa pn qa qn in
        pa pn lsp_path_to_uri let ua un in
            ua un lsp_doc nip nip if ua un str_free arr ret end
            pa pn __ls_file_symbols let s:LsSymbols in
                s if
                    s.names@ strlist_len 2 / for i in
                        arr json_len 1000 < qn 0 == or-if s.names@ i 2 * 1 + strlist_get qa qn index_of 0 >= end and if
                            s.places@ da_data i 40 * + let c in
                                arr s.names@ i 2 * strlist_get c @
                                c 8 + @ c 16 + @ c 24 + @ c 32 + @ lsp_range ua un rot lsp_location
                                __ls_symbol_push arr!
                            end
                        end
                    end
                end
            end
            ua un str_free
        end
        arr
    end
end

# The SymbolKind of what a defining keyword defines, or -1.
[*, addr:ptr | len:int] -> [* | kind:int]
word __ls_symbol_keyword
    let a n in
        a n is? ["word" | ":asm" | "macro" | "page" | "routes"] if 12 ret end
        a n "const" streq if 14 ret end
        a n is? ["global" | "sized_global"] if 13 ret end
        a n is? ["struct" | "cstruct" | "cunion"] if 23 ret end
        a n is? ["enum" | "bits" | "variant"] if 10 ret end
        a n is? ["format" | "grammar"] if 23 ret end
        -1
    end
end

# The document as l2 fmt writes it: one edit of the whole text (none when
# it is formatted).
[* | params:ptr] -> [* | result:ptr]
word ls_formatting
    let p in
        p lsp_param_uri lsp_doc not if 2drop json_new_array ret end
        let ta tn in
            ta tn l2fmt_format
            let fa fn in
                json_new_array
                fa fn ta tn streq if fa fn str_free ret end
                ta tn tn lsp_position
                let el ec in
                    json_new_object "range" 0 0 el ec lsp_range json_set "newText" fa fn json_new_str json_set
                    json_push
                end
                fa fn str_free
            end
        end
    end
end

# The effect of the word at (or just before) the position: its sides'
# items as the parameters.
[* | params:ptr] -> [* | result:ptr|0]
word ls_signature_help
    let p in
        p lsp_param_uri __ls_analyse not if 0 ret end
        p lsp_param_pos
        let l c in
            ll_doc_text @ ll_doc_n @ l c lsp_offset
            let off in
                0 off 1 - 0 max ll_tok_index
                let i in
                    i 0 < if 0 ret end
                    i __ls_lookup
                    let d in
                        d 0 < if 0 ret end
                        d ll_effect
                        let ea en in
                            en 0 == if 0 ret end
                            64 strbuf_new d ll_def_name strbuf_append " " strbuf_append ea en strbuf_append
                            strbuf_detach
                            let la ln in
                                json_new_array
                                ea en d ll_def_name _ll_items
                                let params ins outs ok in
                                    ok if
                                        0
                                        while dup ins strlist_len < do
                                            params json_new_object "label" ins 5 pick strlist_get json_new_str json_set
                                            json_push params!
                                            1 +
                                        end
                                        drop
                                        ins strlist_free outs strlist_free
                                    end
                                    json_new_object "label" la ln json_new_str json_set "parameters" params json_set
                                    la ln str_free
                                    let sig in
                                        json_new_object "signatures" json_new_array sig json_push json_set
                                        "activeSignature" 0 json_new_int json_set "activeParameter" 0 json_new_int json_set
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end

# A diagnostic's severity as LSP's.
[*, addr:ptr | len:int] -> [* | n:int]
word __ls_severity
    let a n in
        a n "warning" streq if 2 ret end
        a n is? ["note" | "info"] if 3 ret end
        a n "help" streq if 4 ret end
        1
    end
end

# The offset N characters on (UTF-8 sequences; the text's end at most).
[*, text:ptr, text_len:int, offset:int | n:int] -> [* | offset:int]
word __ls_chars
    let ta tn off k in
        k for
            off tn < if
                1 off+!
                while off tn < and-if ta off + u8@ 0xc0 band 0x80 == end do 1 off+! end
            end
        end
        off
    end
end

# The offset of a compiler's place (line and character column from 1).
[*, text:ptr, text_len:int, line:int | column:int] -> [* | offset:int]
word __ls_place
    let ta tn l c in
        ta tn ta tn l 1 - 0 max 0 lsp_offset c 1 - 0 max __ls_chars
    end
end

# The range of LENGTH characters from a compiler's place (line and
# character column from 1) in the text.
[*, text:ptr, text_len:int, line:int, column:int | length:int] -> [* | range:ptr]
word __ls_where
    let ta tn l c k in
        ta tn l c __ls_place
        let off in
            ta tn off lsp_position ta tn ta tn off k 1 max __ls_chars lsp_position
            let l1 c1 l2 c2 in
                # (an end past the line's end: one character on)
                l2 l1 != if l1 c1 l1 c1 1 + else l1 c1 l2 c2 end
                c1 c2 == l1 l2 == and if 1 + end
                lsp_range
            end
        end
    end
end

# The compiler's run on a document, one at a time, while the client is
# served: a change of the document ends it (it is run again once the client
# is quiet).
global ls_job_pid:Pid         # the compiler (0: none runs), the end of the pipe it writes to,
global ls_job_fd
global ls_job_out             # what it wrote (a strbuf),
global ls_job_uri             # the document's URI, the copy checked and the model's file (strings)
global ls_job_uri_n
global ls_job_copy
global ls_job_copy_n
global ls_job_model
global ls_job_model_n
global ls_job_notes           # it is for what the optimizer did, not for the diagnostics
global ls_notes_on            # `l2.optimizer` was asked for
global ls_notes_want          # the documents compiled for it once no other waits (their URIs)
global ls_notes:Map(str ptr)  # URI -> what the compiler said of its lines (a JSON string)
global ls_changed             # when a document was last typed in (monotonic_ns; 0: opened or saved since)

const __LS_QUIET_MS 150     # a document is checked once nothing was typed for that long
const __LS_LIMIT_MS 120000  # a compiler running longer is ended

# The compiler started on the open document (its text in a copy beside its
# file, so its imports resolve as the file's), told to write the program's
# model (--emit-model) too; 0 when it cannot.
[*, uri:ptr | uri_len:int] -> [* | pid:any]
word __ls_job_start
    2dup lsp_doc not if 2drop 2drop 0 ret end
    2over __ls_path
    let ua un ta tn pa pn in
        64 strbuf_new ".l2lsp-" strbuf_append getpid as int strbuf_append_int "-" strbuf_append
        ls_seq @ strbuf_append_int ".sl" strbuf_append
        let name in pa pn path_dir name strbuf_str path_join name strbuf_free end
        1 ls_seq+!
        2dup ls_job_copy_n! ls_job_copy! ".json" str_cat ls_job_model_n! ls_job_model!
        ua un str_copy ls_job_uri_n! ls_job_uri!
        256 strbuf_new ls_job_out! -1 ls_job_fd! 0 ls_job_pid!
        ls_job_copy @ ls_job_copy_n @ ta tn file_write if pa pn str_free __ls_job_end 0 ret end
        ls_compiler @ ls_compiler_n @ cmd_new ls_job_copy @ ls_job_copy_n @ cmd_arg pa pn path_dir cmd_cwd cmd_tied
        # (as an object: a file without a main has its notes too)
        ls_job_notes @ if "-O3" cmd_arg "--opt-notes" cmd_arg "--artifact" cmd_arg "obj" cmd_arg "--no-artifact" cmd_arg
        else
            "--check" cmd_arg "--diagnostics-format" cmd_arg "json" cmd_arg
            "--emit-model" cmd_arg ls_job_model @ ls_job_model_n @ cmd_arg
        end
        ls_lints@ ls_job_notes @ not and if ls_lints@ strlist_len for i in "-W" cmd_arg ls_lints@ i strlist_get cmd_arg end end
        pa pn str_free
        open_pipe
        let cmd r w err in
            err if cmd cmd_free 0 ret end
            cmd -1 w w cmd_spawn_fds
            w close ignore cmd cmd_free
            if drop r close ignore 0 ret end
            r ls_job_fd! dup ls_job_pid!
        end
    end
end

# The compiler's run over: ended if it still runs, its files removed.
[*] -> [*]
word __ls_job_end
    ls_job_uri @ 0 == if ret end
    ls_job_pid@ 0 > if
        ls_job_pid@ SIGKILL kill ignore
        ls_job_pid@ 0 waitpid ignore 2drop
        0 0 0 lsp_on_wait
    end
    ls_job_fd @ 0 >= if ls_job_fd @ close ignore end
    ls_job_copy @ ls_job_copy_n @ unlink ignore ls_job_model @ ls_job_model_n @ unlink ignore
    ls_job_copy @ ls_job_copy_n @ str_free ls_job_model @ ls_job_model_n @ str_free
    ls_job_uri @ ls_job_uri_n @ str_free ls_job_out @ strbuf_free
    0 ls_job_pid! 0 ls_job_uri! 0 ls_job_out! -1 ls_job_fd!
end

# What the compiler wrote, read once (waiting for it): 0 at its end.
[*] -> [* | going:int]
word __ls_job_read
    ls_job_out @ 65536 strbuf_reserve ls_job_out!
    ls_job_fd @ ls_job_out @ strbuf_data ls_job_out @ strbuf_len + 65536 syscall.read
    dup -4 == if drop 1 ret end
    dup 0 <= if drop 0 ret end
    ls_job_out @ 8 + swap over @ + !
    1
end

# The compiler's diagnostics (its output's lines) and its model of the
# program (empty when it failed), of the document and not its copy; new
# strings.
[* | ran:int] -> [*, model:ptr, model_len:int, out:ptr | out_len:int]
word __ls_job_result
    ls_job_uri @ ls_job_uri_n @ __ls_path
    let ran pa pn in
        ls_job_model @ ls_job_model_n @ file_read 0 == if
            2dup ls_job_copy @ ls_job_copy_n @ pa pn replace 2swap str_free
        else
            2drop "" str_copy
        end
        ran if
            ls_job_out @ strbuf_str ls_job_copy @ ls_job_copy_n @ pa pn replace
        else
            256 strbuf_new "{" strbuf_append
            "\"severity\":\"error\",\"message\":\"l2lsp: the compiler did not run: " strbuf_append
            ls_compiler @ ls_compiler_n @ strbuf_append "\",\"line\":1,\"column\":1,\"length\":1}" strbuf_append
            strbuf_detach
        end
        pa pn str_free
    end
end

# The compiler ended (or could not run, or ran too long): its diagnostics
# sent.
[* | ran:int] -> [*]
word __ls_job_done
    ls_job_notes @ if __ls_notes_done ret end
    let ran in
        # (its exit status: 127 when its program could not be started)
        ran ls_job_pid@ 0 > and if ls_job_pid@ wait_code 0 ls_job_pid! dup 0 < swap 127 == or not ran! end
        ls_job_uri @ ls_job_uri_n @ ran __ls_job_result
    end
    __ls_publish
    ls_notes_on @ if ls_job_uri @ ls_job_uri_n @ __ls_notes_mark end
    __ls_job_end
end

# The document is to be compiled for its notes.
[*, uri:ptr | uri_len:int] -> [*]
word __ls_notes_mark
    let ua un in
        ls_notes_want @ ua un strlist_contains? not if ls_notes_want @ ua un str_copy strlist_push ls_notes_want! end
    end
end

# The client is to ask for the hints again.
[*] -> [*]
word __ls_hints_again "workspace/inlayHint/refresh" 0 lsp_request drop end

# The document's notes go.
[*, uri:ptr | uri_len:int] -> [*]
word __ls_notes_drop
    let ua un in
        ls_notes@ ua un smap_find if json_free else drop end
        ls_notes@ ua un smap_remove drop ls_notes!
    end
end

# The compiler ended that ran for a document's notes: kept, the client told.
[* | ran:int] -> [*]
word __ls_notes_done
    drop ls_job_pid@ 0 > if ls_job_pid@ wait_code ignore 0 ls_job_pid! end
    ls_job_uri @ ls_job_uri_n @ __ls_notes_drop
    ls_notes@ ls_job_uri @ ls_job_uri_n @ ls_job_out @ strbuf_str json_new_str smap_set ls_notes!
    __ls_job_end 0 ls_job_notes!
    __ls_hints_again
end

# The compiler started on the next document that waits for its notes.
[*] -> [* | started:int]
word __ls_notes_next
    while ls_notes_want @ strlist_len 0 > do
        ls_notes_want @ 0 strlist_get
        ls_notes_want @ 0 da_remove drop 0 da_remove drop ls_notes_want!
        2dup lsp_doc nip nip not if str_free continue end
        1 ls_job_notes!
        2dup __ls_job_start -rot str_free
        0 > if 1 ret end
        __ls_job_end 0 ls_job_notes!
    end
    0
end

# `l2.optimizer` with a document's URI: what the optimizer does at each line of it is
# shown with the hints, until it is asked for again.
[* | params:ptr] -> [* | result:ptr]
word ls_execute
    let p in
        p "command" json_get json_str "l2.optimizer" streq if
            p "arguments" json_get 0 json_at json_str let ua un in
                ls_notes_on @ not ls_notes_on!
                ls_notes_on @ if un if ua un __ls_notes_mark end
                else
                    ls_job_notes @ if __ls_job_end 0 ls_job_notes! end
                    ls_notes@ foreach let ka kn node:ptr in node json_free end end
                    ls_notes@ smap_clear ls_notes!
                    __ls_hints_again
                end
            end
        end
        0
    end
end

# lsp_on_wait's handler as the compiler runs: its output read, and at its
# end the next document checked.
[* | ready:any] -> [*]
word __ls_job_ready
    if
        __ls_job_read if ls_job_fd @ __LS_LIMIT_MS &__ls_job_ready lsp_on_wait ret end
        1 __ls_job_done
    else
        0 __ls_job_done
    end
    ls_idle
end

# The document's definition of the word the message names ('NAME'), or -1.
[*, message:ptr | message_len:int] -> [* | def:any]
word __ls_word_named
    let a n in
        a n "word '" index_of
        dup 0 < if ret end
        6 + a over + n rot - 2dup 39 index_of_byte
        dup 0 < if drop 2drop -1 ret end
        nip ll_find
        dup 0 >= if dup 3 ll_def 0 != if drop -1 end end
    end
end

# A place (RpPlace) as an item of a diagnostic's relatedInformation.  In
# another file, whose text is not here, its columns are taken as they are.
[*, list:ptr, text:ptr, text_len:int, path:ptr, path_len:int, place:RpPlace, message:ptr | message_len:int] -> [* | list:ptr]
word __ls_related_at
    let list ta tn pa pn p:RpPlace ma mn in
        p.to_line@ 0 == if p.line@ p.to_line! p.col@ 1 + p.to_col! end
        p pa pn rp_in? if
            ta tn ta tn p.line@ p.col@ rp_offset lsp_position ta tn ta tn p.to_line@ p.to_col@ rp_offset lsp_position
        else
            p.line@ 1 - 0 max p.col@ 1 - 0 max p.to_line@ 1 - 0 max p.to_col@ 1 - 0 max
        end
        lsp_range p.path@ p.pathn@ lsp_path_to_uri
        let range ua un in
            list json_new_object "location" json_new_object "uri" ua un json_new_str json_set "range" range json_set json_set
            "message" ma mn json_new_str json_set json_push
            ua un str_free
        end
    end
end

# The other places of the compiler's diagnostic r.
[*, diagnostic:ptr, r:ptr, text:ptr, text_len:int, path:ptr | path_len:int] -> [*]
word __ls_related
    json_new_array RpPlace.size halloc
    let dg r ta tn pa pn list p:RpPlace in
        r "related" json_get
        let l in
            l json_len for i in
                l i json_at
                let q in
                    q "path" json_get json_str p.pathn! p.path!
                    q "line" json_get json_int p.line! q "column" json_get json_int p.col!
                    q "end_line" json_get dup if json_int end p.to_line! q "end_column" json_get dup if json_int end p.to_col!
                    list ta tn pa pn p "related" __ls_related_at list!
                end
            end
        end
        dg "relatedInformation" list json_set drop p hfree
    end
end

# A finding of the lint `repeated`: told at its first place in the document
# (not at all when it has none), the others related; kept for a code action at
# each place here.
[*, diags:ptr, kept:ptr, text:ptr, text_len:int, path:ptr, path_len:int, r:ptr | f:RpFind] -> [*]
word __ls_repeated
    let diags kept ta tn pa pn r f:RpFind in
        f pa pn rp_first json_new_array
        let p:RpPlace list in
            p 0 == if list json_free ret end
            f.places@ da_len for i in
                f.places@ i da_get
                let q in q p != if list ta tn pa pn q "the same code" __ls_related_at list! end end
            end
            f pa pn rp_what
            let ma mn in
                diags json_new_object
                # (underlined on one line: all of it, or what is on the first)
                "range" ta tn p.line@ p.col@ r "length" json_get json_int p.line@ r "line" json_get json_int == not p.path@ p.pathn@ r "path" json_get json_str streq not or if drop 1 end __ls_where json_set
                "severity" r "severity" json_get json_str __ls_severity json_new_int json_set
                "code" "warning-repeated" json_new_str json_set "source" "l2" json_new_str json_set
                "message" ma mn json_new_str json_set "relatedInformation" list json_set json_push drop
                ma mn str_free
            end
            f.places@ da_len for i in
                f.places@ i da_get
                let q:RpPlace in
                    q pa pn rp_in? if
                        kept json_new_object
                        "range" ta tn ta tn q.line@ q.col@ rp_offset lsp_position ta tn ta tn q.to_line@ q.to_col@ rp_offset lsp_position lsp_range json_set
                        "repeated" r json_to_str 2dup json_new_str -rot str_free json_set json_push drop
                    end
                end
            end
        end
    end
end

# The compiler's output and model for the open document (both freed): its
# diagnostics sent, their fixes kept for code actions.
[*, uri:ptr, uri_len:int, model:ptr, model_len:int, out:ptr | out_len:int] -> [*]
word __ls_publish
    let ua un ma mn oa on in
        ua un lsp_doc not if 2drop ma mn str_free oa on str_free ret end
        ua un __ls_analyse drop
        ua un __ls_path
        let ta tn pa pn in
            json_new_array json_new_array
            let diags kept in
                oa on lines
                let sl in
                    0
                    while dup sl strlist_len < do
                        sl over strlist_get trim
                        2dup "{" starts_with? if json_parse else 2drop 0 end
                        let r_ in
                            r_ if r_ rp_find else 0 end
                            let f in
                                f if
                                    diags kept ta tn pa pn r_ f __ls_repeated
                                    f rp_find_free r_ json_free 0 r_!
                                end
                            end
                            r_ if
                                r_ "line" json_get json_int r_ "column" json_get json_int r_ "length" json_get json_int
                                r_ "path" json_get json_str
                                let l c_ k fa fn in
                                    fn if fa fn pa pn streq not if 1 l! 1 c_! 1 k! end end
                                    l 0 == if
                                        r_ "message" json_get json_str __ls_word_named
                                        let d in
                                            d 0 >= if
                                                0 _ll_ftoks 0 d 4 ll_def ll_tok_index
                                                let toks i in
                                                    toks i 2 ll_tok 1 + l!
                                                    toks i 0 ll_tok ta tn toks i 2 ll_tok 0 lsp_offset
                                                    let at ls in
                                                        ta ls + at ls - utf8_count 1 + c_!
                                                    end
                                                end
                                            end
                                        end
                                    end
                                    l 1 max l! c_ 1 max c_!
                                    json_new_object "range" ta tn l c_ k __ls_where json_set
                                    "severity" r_ "severity" json_get json_str __ls_severity json_new_int json_set
                                    r_ "code" json_get json_str
                                    let ca cn in
                                        cn if "code" ca cn json_new_str json_set end
                                    end
                                    "source" "l2" json_new_str json_set
                                    "message" r_ "message" json_get json_str json_new_str json_set
                                    let dg in
                                        r_ "related" json_get dup if json_len end if dg r_ ta tn pa pn __ls_related end
                                        diags dg json_push drop
                                        r_ "fixes" json_get json_len if
                                            kept json_new_object "range" dg "range" json_get __ls_range_copy json_set
                                            "message" r_ "message" json_get json_str json_new_str json_set
                                            "fixes" ta tn r_ "fixes" json_get __ls_fix_edits json_set json_push drop
                                        end
                                    end
                                end
                                r_ json_free
                            end
                        end
                        1 +
                    end
                    drop
                    sl strlist_free
                end
                oa on str_free
                ls_diags@ ua un smap_find if json_free else drop end
                ls_diags@ ua un kept smap_set ls_diags!
                "textDocument/publishDiagnostics"
                json_new_object "uri" ua un json_new_str json_set "diagnostics" diags json_set
                lsp_notify
                ua un ma mn __ls_set_model
            end
            pa pn str_free
        end
    end
end

# The compiler's fixes as text edits of the document.
[*, text:ptr, text_len:int | fixes:ptr] -> [* | edits:ptr]
word __ls_fix_edits
    json_new_array
    let ta tn fx arr in
        0
        while dup fx json_len < do
            fx over json_at
            let f in
                ta tn f "line" json_get json_int f "column" json_get json_int __ls_place
                let off in
                    ta tn off lsp_position ta tn ta tn off f "length" json_get json_int __ls_chars lsp_position
                    lsp_range
                    let rg in
                        arr json_new_object "range" rg json_set
                        "newText" f "replacement" json_get json_str json_new_str json_set
                        # (the compiler's: it is what was meant)
                        f "certain" json_get dup if json_bool end if "certain" 1 json_new_bool json_set end
                        json_push arr!
                    end
                end
            end
            1 +
        end
        drop
        arr
    end
end

# Whether the first position is before (or at) the second.
[*, line1:int, character1:int, line2:int | character2:int] -> [* | bool]
word __ls_before?
    let l1 c1 l2 c2 in
        l1 l2 < if 1 ret end
        l1 l2 == c1 c2 <= and
    end
end

[*, range:ptr, which:ptr | which_len:int] -> [*, line:int | character:int]
word __ls_lc
    json_get dup "line" json_get json_int swap "character" json_get json_int
end

# Whether code actions of the kind are asked for: context.only names the
# kinds, `refactor` for `refactor.extract` too; without it all are.
[*, params:ptr, kind:ptr | kind_len:int] -> [* | bool]
word __ls_only?
    let p ka kn in
        p "context" json_get "only" json_get
        let o in
            o json_type JSON_ARRAY != if 1 ret end
            o json_len for i in
                o i json_at json_str
                let a n in
                    n 0 == if 1 ret end
                    ka kn a n streq if 1 ret end
                    ka kn a n starts_with? if ka n + u8@ '.' == if 1 ret end end
                end
            end
        end
        0
    end
end

# The compiler's fixes of the diagnostics in the range, a quick fix each,
# the repeated code there made a word, and the selection made one.
[* | params:ptr] -> [* | result:ptr]
word ls_code_action
    let p in
        p "quickfix" __ls_only? if p __ls_fix_actions p __ls_repeated_actions else json_new_array end
        p "refactor.extract" __ls_only? if p __ls_extract_actions end
    end
end

# A name for a new word that nothing has yet: extracted, extracted2, ...
# (a new string).
[*] -> [*, name:ptr | name_len:int]
word __ls_extract_name
    "extracted" str_copy
    2
    let a n k in
        begin
            a n lx_name_ok
            let wa wn in wa if wa wn str_free else a n ret end end
            a n str_free
            16 strbuf_new "extracted" strbuf_append k strbuf_append_int strbuf_detach n! a!
            1 k+!
        again
    end
end

# The selection as a word of its own (tools/extract/pieces.sl), before the one it is
# in; when the same code is elsewhere in the document, another action that
# replaces it there too.  When it cannot be done, an action that says why,
# for a client that asks for refactorings only and shows such ones.
[*, actions:ptr | params:ptr] -> [* | actions:ptr]
word __ls_extract_actions
    let arr p in
        p lsp_param_uri __ls_analyse not if arr ret end
        p "range" json_get
        let rg in
            ls_text @ ls_text_n @ rg "start" __ls_lc lsp_offset
            ls_text @ ls_text_n @ rg "end" __ls_lc lsp_offset
        end
        let from to in
            to from <= if arr ret end
            __ls_extract_name
            let na nn in
                from to na nn lx_plan
                let x:LxPlan in
                    x.why@ if
                        ls_disabled @ p "context" json_get "only" json_get json_type JSON_ARRAY == and if
                            arr json_new_object "title" "extract to a new word" json_new_str json_set
                            "kind" "refactor.extract" json_new_str json_set
                            "disabled" json_new_object "reason" x.why@ x.whyn@ json_new_str json_set json_set
                            json_push arr!
                        end
                    else
                        arr p x 0 "refactor.extract" __ls_extract_action arr!
                        x lx_repeats if arr p x 1 "refactor.extract" __ls_extract_action arr! end
                    end
                    x lx_free
                end
                na nn str_free
            end
        end
        arr
    end
end

# The action, of the kind, with a plan's edits (all: in the other places too).
[*, actions:ptr, params:ptr, plan:LxPlan, all:bool, kind:ptr | kind_len:int] -> [* | actions:ptr]
word __ls_extract_action
    let arr p x:LxPlan all ka kn in
        json_new_array x all lx_edits
        let edits changes in
            changes da_len for i in
                changes i da_get
                let c:LxSpot in
                    edits json_new_object
                    "range"
                    ls_text @ ls_text_n @ c.from@ lsp_position ls_text @ ls_text_n @ c.to@ lsp_position lsp_range
                    json_set
                    "newText" c.call@ c.calln@ json_new_str json_set
                    json_push edits!
                end
            end
            changes da_free
            32 strbuf_new x.def@ if "extract to a new word '" else "call '" end strbuf_append x.name@ x.namen@ strbuf_append "'" strbuf_append
            all and-if x.spots@ da_len 0 != end if ", in " strbuf_append x.spots@ da_len 1 + strbuf_append_int " places" strbuf_append end
            strbuf_detach
            let ta tn in
                arr json_new_object "title" ta tn json_new_str json_set ta tn str_free
            end
            "kind" ka kn json_new_str json_set
            "edit" json_new_object "changes" json_new_object p lsp_param_uri edits json_set json_set json_set
            json_push
        end
    end
end

# The repeated code (the lint's findings, when it was asked for) that has a
# place in the range made a word in all its places in the document, or a call
# of the word whose body it is.
[*, actions:ptr | params:ptr] -> [* | actions:ptr]
word __ls_repeated_actions
    "" let arr p sa sn in
        p lsp_param_uri __ls_analyse not if arr ret end
        ls_diags@ p lsp_param_uri smap_find not if drop arr ret end
        p "range" json_get
        let kept rg in
            kept json_len for i in
                kept i json_at
                let k in
                    k "repeated" json_get if
                        k "range" json_get "start" __ls_lc rg "end" __ls_lc __ls_before?
                        rg "start" __ls_lc k "range" json_get "end" __ls_lc __ls_before? and
                        k "repeated" json_get json_str
                        let near a n in
                            # (each once: the range may have more of its places)
                            near a n sa sn streq not and if a sa! n sn! arr p a n __ls_repeated_action arr! end
                        end
                    end
                end
            end
        end
        arr
    end
end

# The action for one, the compiler's record of it.
[*, actions:ptr, params:ptr, record:ptr | record_len:int] -> [* | actions:ptr]
word __ls_repeated_action
    json_parse __ls_extract_name
    let arr p r na nn in
        r rp_find p lsp_param_uri __ls_path
        let f:RpFind pa pn in
            f pa pn na nn rp_plan
            let x:LxPlan in
                x.why@ 0 == if arr p x 1 "quickfix" __ls_extract_action arr! end
                x lx_free
            end
            pa pn str_free f rp_find_free
        end
        na nn str_free r json_free
        arr
    end
end

# The quick fixes for each diagnostic in the range that has the compiler's.
[* | params:ptr] -> [* | result:ptr]
word __ls_fix_actions
    let p in
        json_new_array
        p lsp_param_uri
        let arr ua un in
            # (the fixes come from the document's current diagnostics)
            ls_dirty @ ua un strlist_contains? ua un __ls_job_of? ls_job_notes @ not and or if __ls_settle end
            ls_diags@ ua un smap_find not if drop arr ret end
            p "range" json_get
            let kept rg in
                0
                while dup kept json_len < do
                    kept over json_at
                    let k in
                        k "range" json_get "start" __ls_lc rg "end" __ls_lc __ls_before?
                        rg "start" __ls_lc k "range" json_get "end" __ls_lc __ls_before? and k "fixes" json_get 0 != and if
                            arr ua un k __ls_fixes_of arr!
                        end
                    end
                    1 +
                end
                drop
            end
            arr
        end
    end
end

# The quick fixes of one of the compiler's messages (a line of l2s
# --diagnostics-format json) added to the array of code actions: what the
# server answers, for an editor that runs the compiler itself.
[*, actions:ptr, text:ptr, text_len:int, uri:ptr, uri_len:int | record:ptr] -> [* | actions:ptr]
word ls_fix_list
    let arr ta tn ua un r in
        json_new_object "message" r "message" json_get json_str json_new_str json_set
        "fixes" ta tn r "fixes" json_get __ls_fix_edits json_set
        let d in arr ua un d __ls_fixes_of d json_free end
    end
end

[* | edit:ptr] -> [* | bool]
word __ls_import_edit? "newText" json_get json_str "import " starts_with? end

# The quick fixes of one diagnostic.  Its edits are one, but several imports
# are a choice: each one of its own, the other edits together.  The one whose
# edits are certain (the compiler says it) is the preferred one.
[*, actions:ptr, uri:ptr, uri_len:int | diagnostic:ptr] -> [* | actions:ptr]
word __ls_fixes_of
    let arr ua un d in
        d "fixes" json_get 4 da_new 0
        let fixes rest imports in
            fixes json_len for i in
                fixes i json_at __ls_import_edit? if 1 imports+! end
            end
            fixes json_len for i in
                fixes i json_at let x in
                    x __ls_import_edit? imports 1 > and if
                        arr ua un 1 da_new x da_push __ls_fix_action arr!
                    else rest x da_push rest! end
                end
            end
            rest da_len if arr ua un rest __ls_fix_action arr! else rest da_free end
        end
        arr
    end
end

# What the edits do: "write `puti`", "insert `i in`", "delete it", "add
# import hma.sl", with commas between (a new string).
[* | edits:ptr] -> [*, title:ptr | title_len:int]
word __ls_fix_title
    64 strbuf_new let edits sb in
        edits da_len for i in
            i if sb ", " strbuf_append drop end
            edits i da_get let x in
                x "newText" json_get json_str trim let ta tn in
                    x __ls_import_edit? if sb "add " strbuf_append ta tn strbuf_append drop
                    elif tn 0 == if sb "delete it" strbuf_append drop
                    else
                        x "range" json_get "start" __ls_lc x "range" json_get "end" __ls_lc
                        let l1 c1 l2 c2 in sb l1 l2 == c1 c2 == and if "insert `" else "write `" end strbuf_append drop end
                        ta tn 10 index_of_byte dup 0 < if drop tn end 60 min
                        let k in
                            sb ta k strbuf_append k tn < if "..." strbuf_append end "`" strbuf_append drop
                        end
                    end
                end
            end
        end
        sb strbuf_detach
    end
end

# A quick fix of a document's edits (a dynamic array, freed) added.
[*, actions:ptr, uri:ptr, uri_len:int | edits:ptr] -> [* | actions:ptr]
word __ls_fix_action
    let arr ua un edits in
        json_new_array 1
        let own sure in
            edits da_len for i in
                edits i da_get let x in
                    x "certain" json_get 0 == if 0 sure! end
                    own x __ls_edit_copy json_push own!
                end
            end
            edits __ls_fix_title let ma mn in
                arr json_new_object "title" ma mn json_new_str json_set
                ma mn str_free
            end
            edits da_free
            "kind" "quickfix" json_new_str json_set
            sure if "isPreferred" 1 json_new_bool json_set end
            "edit" json_new_object "changes" json_new_object ua un own json_set json_set json_set json_push
        end
    end
end

# A copy of a text edit.
[* | edit:ptr] -> [* | edit:ptr]
word __ls_edit_copy
    let x in
        json_new_object "range" x "range" json_get __ls_range_copy json_set
        "newText" x "newText" json_get json_str json_new_str json_set
    end
end

# The definitions over several lines, the multi-line asm and quoted
# bodies, and the runs of comment lines.
[* | params:ptr] -> [* | result:ptr]
word ls_folding
    let p in
        json_new_array
        p lsp_param_uri __ls_analyse not if ret end
        let arr in
            0 _ll_ftoks
            let toks in
                # (definitions)
                0
                while dup ll_ndefs < do
                    let d in
                        d 3 ll_def 0 == d 2 ll_def LD_WORD == d 2 ll_def LD_MACRO == or and if
                            toks 0 d 5 ll_def ll_tok_index 2 ll_tok d ll_body nip
                            let l1 e in
                                e toks ll_ntoks < if
                                    toks e 2 ll_tok
                                    let l2 in
                                        l2 l1 > if
                                            arr json_new_object "startLine" l1 json_new_int json_set
                                            "endLine" l2 json_new_int json_set json_push arr!
                                        end
                                    end
                                end
                            end
                        end
                        d 1 +
                    end
                end
                drop
                # (asm and quoted bodies; comment runs)
                -1 -1
                let first last_ in
                    0
                    while dup toks ll_ntoks < do
                        let i in
                            toks i 4 ll_tok
                            let kind in
                                kind is? [LK_ASM | LK_QUOTE] if
                                    toks i 2 ll_tok
                                    0 _ll_ftext toks i toks i 1 ll_tok _ls_place drop
                                    let l1 l2 in
                                        l2 l1 > if
                                            arr json_new_object "startLine" l1 json_new_int json_set
                                            "endLine" l2 json_new_int json_set json_push arr!
                                        end
                                    end
                                end
                                kind LK_COMMENT == if
                                    toks i 2 ll_tok
                                    let l in
                                        l last_ 1 + == if l last_! else
                                            last_ first > if arr first last_ __ls_comment_fold arr! end
                                            l first! l last_!
                                        end
                                    end
                                end
                            end
                            i 1 +
                        end
                    end
                    drop
                    last_ first > if arr first last_ __ls_comment_fold arr! end
                end
            end
            arr
        end
    end
end

[*, array:ptr, first:int | last:int] -> [* | array:ptr]
word __ls_comment_fold
    let arr l1 l2 in
        arr json_new_object "startLine" l1 json_new_int json_set "endLine" l2 json_new_int json_set
        "kind" "comment" json_new_str json_set json_push
    end
end

# The semantic token types, in the legend's order.
const ST_KEYWORD 0
const ST_FUNCTION 1
const ST_MACRO 2
const ST_VARIABLE 3
const ST_NUMBER 4
const ST_STRING 5
const ST_COMMENT 6
const ST_TYPE 7
const ST_PROPERTY 8
const ST_COMPTIME 9     # a word marked immediate or compile-only
const ST_ASM 10         # an :asm word
const ST_LOCAL 11       # a let's name or a named loop's, in its block

[*] -> [* | legend:ptr]
word __ls_legend
    json_new_object "tokenTypes"
    "keyword function macro variable number string comment type property compileTime asm local" split_ws
    json_new_array
    let sl arr in
        0
        while dup sl strlist_len < do
            arr sl 2 pick strlist_get json_new_str json_push arr!
            1 +
        end
        drop
        sl strlist_free
        arr
    end
    json_set "tokenModifiers" json_new_array json_set
end

global __ls_sem_locals        # per token of the document: 1 for a local's name (ls_semantic_tokens's)
global __ls_sem_ct:List(int)  # per definition: 0 not known yet, 1 runtime, 2 compile-time

# Whether the word opens a block that an end closes (if aside).
[*, addr:ptr | len:int] -> [* | bool]
word __ls_opener?
    __ls_word_bits LW_OPENER band 0 !=
end

# The end of the definition whose name is token i (-1 for none): the
# blocks inside counted, elif taking back the if after it.
[*, file:int | i:int] -> [* | e:int]
word __ls_def_end
    let f i in
        0 i 1 +
        let depth j in
            while j f _ll_ftoks ll_ntoks < do
                f j _ll_tok_kind LK_WORD == if
                    f j _ll_tok_text
                    let a n in
                        a n is? ["end" | "again" | "elif"] if
                            depth 0 == if j ret end
                            -1 depth+!
                        elif a n __ls_opener? a n "if" streq or if
                            1 depth+!
                        end
                    end
                end
                1 j+!
            end
            -1
        end
    end
end

# Whether the definition is a word marked immediate or compile-only after
# its end (found once a request).
[* | def:int] -> [* | bool]
word __ls_def_ct?
    let d in
        while __ls_sem_ct@ da_len d <= do __ls_sem_ct@ 0 da_push __ls_sem_ct! end
        __ls_sem_ct@ d da_get
        dup 0 == if
            drop 1
            d 2 ll_def LD_WORD == if
                d 3 ll_def
                let f in
                    f f d 4 ll_def ll_tok_index __ls_def_end
                    let e in
                        e 0 >= if
                            f e 1 + "immediate" _ll_tok_is? f e 1 + "compile-only" _ll_tok_is? or
                            f e 2 + "immediate" _ll_tok_is? or f e 2 + "compile-only" _ll_tok_is? or
                            if drop 2 end
                        end
                    end
                end
            end
            dup __ls_sem_ct@ d rot da_set_at
        end
        2 ==
    end
end

# Whether the file has a word token i.
[*, file:int | i:int] -> [* | bool]
word __ls_word_at?
    let f i in
        i 0 < i f _ll_ftoks ll_ntoks >= or if 0 ret end
        f i _ll_tok_kind LK_WORD ==
    end
end

# Whether the word names one of the locals: as it is, as NAME.part, as
# NAME!, NAME+! or as &NAME.
[*, locals:ptr, addr:ptr | len:int] -> [* | bool]
word __ls_local?
    let sl a n in
        n 1 > and-if a u8@ '&' == end if 1 a+! -1 n+! end
        sl a n strlist_index_of 0 >= if 1 ret end
        sl a n 46 _ll_cut strlist_index_of 0 >= if 1 ret end
        a n ll_local_set for cut in sl a n 1 - cut - strlist_index_of 0 >= if 1 ret end end
        0
    end
end

# Whether token i of the document is the case of a match clause that names
# its fields (`[Shape.rect w h] =>`).
[* | i:int] -> [* | bool]
word __ls_clause?
    let i in
        i 0 == if 0 ret end
        0 i 1 - "[" _ll_tok_is? not if 0 ret end
        0 i 1 + "|" _ll_tok_is? if 0 ret end
        i __ls_lookup dup 0 < if drop 0 ret end
        2 ll_def LD_MEMBER != if 0 ret end
        i 1 +
        while 0 over __ls_word_at? do 1 + end
        dup i 1 + > swap 0 swap "]" _ll_tok_is? and
    end
end

# The flags of the enum.sl form at token i (see __ls_mark_locals); the
# token its end is at + 1.
[*, flags:ptr | i:int] -> [* | j:int]
word __ls_mark_form
    let flags i in
        0 i "variant" _ll_tok_is? 0 _ll_ftoks ll_ntoks 0 i _ll_next
        let var nt j in
            flags i 8 * + ST_KEYWORD 2 + !
            flags j 8 * + ST_TYPE 2 + !
            0 j _ll_next j!
            while j nt < and-if 0 j "end" _ll_tok_is? not end do
                0 j __ls_word_at? if
                    var 0 j "case" _ll_tok_is? and if
                        flags j 8 * + ST_KEYWORD 2 + !
                        0 j _ll_next j!
                        j nt < if flags j 8 * + ST_VARIABLE 2 + ! end
                    elif 0 j _ll_tok_text _ll_number? if
                    else
                        flags j 8 * + var if ST_PROPERTY else ST_VARIABLE end 2 + !
                    end
                end
                0 j _ll_next j!
            end
            j 1 + nt min
        end
    end
end

# Per token of the document (8 bytes each), 1 where it names a local:
# a let's names (to its in), a named for's or range's (NAME in), a variant's fields' or the value's a match clause names, and their uses in the
# block, the operands an :asm word declares (-1: its declaration's * and
# ->). Macro bodies are skipped. The tokens of enum.sl's forms have
# their semantic type, 2 added.
[*] -> [* | flags:ptr]
word __ls_mark_locals
    0 _ll_ftoks ll_ntoks dup 8 * 8 + halloc strlist_new 16 da_new 0 0
    let nt flags locs blk i def in
        nt for j in j flags swap 8 * + 0 ! end
        while i nt < do
            0 i __ls_word_at? if
                0 i _ll_tok_text
                let a n in
                    0 i _ll_form? if
                        flags i __ls_mark_form i!
                    elif i __ls_clause? if
                        1 i+!
                        while 0 i __ls_word_at? do
                            locs 0 i _ll_tok_text strlist_push locs!
                            flags i 8 * + 1 !
                            1 i+!
                        end
                    elif a n "let" streq if
                        blk locs strlist_len da_push blk!
                        1 i+!
                        while i nt < and-if 0 i _ll_tok_kind is? [LK_WORD | LK_PUNCT] end and-if 0 i "in" _ll_tok_is? not end do
                            0 i _ll_tok_text _ll_names_local? if
                                locs 0 i _ll_tok_text 58 _ll_cut strlist_push locs!
                                flags i 8 * + 1 !
                            end
                            1 i+!
                        end
                        1 i+!
                    elif a n is? ["for" | "range"] if
                        blk locs strlist_len da_push blk!
                        0 i 1 + __ls_word_at? 0 i 2 + "in" _ll_tok_is? and if
                            locs 0 i 1 + _ll_tok_text strlist_push locs!
                            flags i 1 + 8 * + 1 !
                            3 i+!
                        else
                            1 i+!
                        end
                    elif a n "macro" streq if
                        while i nt < and-if 0 i _ll_tok_kind LK_PUNCT == if 0 i _ll_tok_text ";" streq not else 1 end end do
                            1 i+!
                        end
                        1 i+!
                    elif a n is? ["end" | "again" | "elif"] if
                        blk da_len if blk da_pop let b2 v in locs v 2 * da_truncate locs! b2 blk! end end
                        1 i+!
                    elif a n __ls_opener? a n "if" streq or if
                        blk locs strlist_len da_push blk!
                        a n is? ["word" | "struct" | "cstruct" | "cunion"] def!
                        1 i+!
                    elif a n ":asm" streq if
                        # (the operands it declares)
                        0 _ll_ftoks i ll_asm_decl_end
                        let j in
                            j i - 2 - 0 max for k in
                                i 2 + k +
                                let o in
                                    flags o 8 * + 0 _ll_ftext 0 _ll_ftoks o ll_asm_operand? if 1 else -1 end !
                                end
                            end
                            j i!
                        end
                    elif a n __ls_word_bits LW_NAMES band if
                        1 def! 1 i+!
                    else
                        def if
                            0 def!
                        elif locs a n __ls_local? i __ls_quotation? not and if
                            flags i 8 * + 1 !
                        end
                        1 i+!
                    end
                end
            elif 0 _ll_ftext 0 _ll_ftoks i ll_effect_tokens i > if
                # (an effect above a word: its items are types, not the words of those names)
                0 _ll_ftext 0 _ll_ftoks i ll_effect_tokens
                let j in
                    while i j < do
                        flags i 8 * + 0 i _ll_tok_kind LK_WORD == and-if 0 i _ll_tok_text drop u8@ "*-|" rot index_of_byte 0 < end
                        if ST_TYPE 2 + elif 0 i _ll_tok_kind LK_COMMENT == if 0 else -1 end !
                        1 i+!
                    end
                end
            else
                0 i nt _ll_clause_name
                let k in
                    k 0 > if
                        locs 0 k _ll_tok_text 58 _ll_cut strlist_push locs!
                        flags k 8 * + 1 !
                    end
                end
                1 i+!
            end
        end
        locs strlist_free blk da_free
        flags
    end
end

# The semantic type of the document's token i, or -1.
[* | i:int] -> [* | type:any]
word __ls_token_type
    let i in
        __ls_sem_locals @ if
            __ls_sem_locals @ i 8 * + @
            dup 1 == if drop ST_LOCAL ret end
            dup 0 < if ret end    # (-1: none)
            dup if 2 - ret end
            drop
        end
        0 i _ll_tok_kind
        let kind in
            kind LK_COMMENT == if ST_COMMENT ret end
            kind is? [LK_STRING | LK_CHAR] if ST_STRING ret end
            kind LK_WORD != if -1 ret end
            0 i _ll_tok_text
            let a n in
                a n _ll_number? if ST_NUMBER ret end
                a n __ls_keyword? if ST_KEYWORD ret end
                i __ls_lookup
                let d in
                    d 0 < if -1 ret end
                    d 2 ll_def
                    let k in
                        k LD_MACRO == if ST_MACRO ret end
                        k LD_ASM == if ST_ASM ret end
                        k LD_WORD == __ls_sem_ct@ 0 != and if d __ls_def_ct? if ST_COMPTIME ret end end
                        k is? [LD_CONST | LD_GLOBAL] if ST_VARIABLE ret end
                        k is? [LD_STRUCT | LD_ENUM] if ST_TYPE ret end
                        k LD_MEMBER == if ST_VARIABLE ret end
                        k LD_FIELD == if ST_PROPERTY ret end
                        ST_FUNCTION
                    end
                end
            end
        end
    end
end

# The document's tokens on one line each, by type, encoded as LSP's
# relative five numbers.
[* | params:ptr] -> [* | result:ptr]
word ls_semantic_tokens
    let p in
        json_new_array
        p lsp_param_uri __ls_analyse if
            __ls_mark_locals __ls_sem_locals!
            __ls_sem_ct@ if __ls_sem_ct@ da_clear __ls_sem_ct! else 16 da_new __ls_sem_ct! end
            0 _ll_ftoks 0 0 0
            let arr toks pl pc i in
                while i toks ll_ntoks < do
                    i __ls_token_type
                    let t in
                        t 0 >= if
                            0 _ll_ftext toks i toks i 0 ll_tok _ls_place
                            0 _ll_ftext toks i toks i 1 ll_tok _ls_place
                            let l1 c1 l2 c2 in
                                l1 l2 == if
                                    arr l1 pl - json_new_int json_push
                                    l1 pl == if c1 pc - else c1 end json_new_int json_push
                                    c2 c1 - json_new_int json_push t json_new_int json_push 0 json_new_int json_push drop
                                    l1 pl! c1 pc!
                                end
                            end
                        end
                    end
                    1 i+!
                end
                __ls_sem_locals @ hfree 0 __ls_sem_locals!
                arr
            end
        end
        let data in
            json_new_object "data" data json_set
        end
    end
end

# Whether the body of the document's definition has tokens on the lines
# from line1 to line2.
[*, def:int, line1:int | line2:int] -> [* | bool]
word __ls_body_in?
    let d l1 l2 in
        0 _ll_ftoks
        let toks in
            # (its name's line first, as the end is looked for)
            toks 0 d 4 ll_def ll_tok_index 2 ll_tok l2 > if 0 ret end
            d ll_body
            let from to in
                from to >= if 0 ret end
                toks from 2 ll_tok l2 <= toks to 1 - 2 ll_tok l1 >= and
            end
        end
    end
end

# A hint at the end of the document's line (from 0), when it is in the range.
[*, hints:ptr, text:ptr, text_len:int, line:int, line1:int, line2:int, label:ptr | label_len:int] -> [* | hints:ptr]
word __ls_end_hint
    0 let arr ta tn l l1 l2 la ln from in
        l l1 < l l2 > or if arr ret end
        l for ta from + tn from - 10 index_of_byte dup 0 < if drop arr ret end 1 + from+! end
        ta from + tn from - 2dup 10 index_of_byte dup 0 >= if nip else drop end let va vn in
            arr json_new_object "position" l va vn lsp_utf16_len lsp_pos json_set
            "label" la ln json_new_str json_set "paddingLeft" 1 json_new_bool json_set json_push
        end
    end
end

# What the optimizer did at the lines of the range (`l2.optimizer`): a hint a line.
[*, hints:ptr, uri:ptr, uri_len:int, line1:int | line2:int] -> [* | hints:ptr]
word __ls_notes_hints
    let arr ua un l1 l2 in
        ls_notes@ ua un smap_find not if drop arr ret end
        ua un lsp_doc not if 2drop drop arr ret end
        -1 64 strbuf_new let node ta tn at sb in
            node json_str lines let ls in
                ls strlist_len for i in
                    ls i strlist_get let a n in
                        # (.l2lsp-N.sl:LINE: KIND: TEXT, of the copy compiled)
                        a n ".l2lsp-" starts_with? not if continue end
                        a n ".sl:" index_of 4 + let k in
                            a k + n k - 2dup 58 index_of_byte let b bn c in
                                b c 0 max parse_int drop 1 - let line in
                                    line at != sb strbuf_len 0 > and if
                                        arr ta tn at l1 l2 sb strbuf_str __ls_end_hint arr! sb strbuf_reset sb!
                                    end
                                    line at!
                                    sb strbuf_len if sb "; " strbuf_append sb! end
                                    b c + 2 + bn c - 2 - 0 max 2dup ": " index_of 2 + let t tn2 d in
                                        sb t d + tn2 d - strbuf_append sb!
                                    end
                                end
                            end
                        end
                    end
                end
                ls strlist_free
            end
            sb strbuf_len if arr ta tn at l1 l2 sb strbuf_str __ls_end_hint arr! end
            sb strbuf_free
        end
        arr
    end
end

# In the words of the range: the stack after the last token of each line
# of their bodies that changes it (as `l2 stack` follows it).
[* | params:ptr] -> [* | result:ptr]
word ls_inlay_hints
    let p in
        json_new_array
        p lsp_param_uri __ls_analyse if
            p "range" json_get
            dup "start" json_get "line" json_get json_int swap "end" json_get "line" json_get json_int
            0 _ll_ftoks 0
            let arr l1 l2 toks d in
                while d ll_ndefs < do
                    d 3 ll_def 0 == d 2 ll_def LD_WORD == and and-if d l1 l2 __ls_body_in? end if
                        d ll_stack_rows
                        let rows in
                            0
                            while dup rows da_len < do
                                let r in
                                    rows r da_get toks over 2 ll_tok
                                    let k line in
                                        # (the line's last row; in the range)
                                        r 2 + rows da_len < and-if
                                            toks rows r 2 + da_get 2 ll_tok line ==
                                        end
                                        not line l1 >= and line l2 <= and if
                                            0 _ll_ftext toks k toks k 1 ll_tok _ls_place
                                            rows r 1 + da_get ll_stack_text
                                            let hl hc sa sn in
                                                arr json_new_object "position" hl hc lsp_pos json_set
                                                "label" sa sn json_new_str json_set "kind" 1 json_new_int json_set
                                                "paddingLeft" 1 json_new_bool json_set json_push arr!
                                                sa sn str_free
                                            end
                                        end
                                    end
                                    r 2 +
                                end
                            end
                            drop
                            rows ll_rows_free
                        end
                    end
                    1 d+!
                end
                ls_notes_on @ if arr p lsp_param_uri l1 l2 __ls_notes_hints arr! end
                arr
            end
        end
    end
end

# The workspace's directory, and what the client can show.
[* | params:ptr] -> [* | result:int]
word ls_initialize
    let p in
        p "capabilities" json_get "textDocument" json_get "codeAction" json_get "disabledSupport" json_get json_bool ls_disabled!
        p "rootUri" json_get json_str
        dup 0 == if 2drop p "workspaceFolders" json_get 0 json_at "uri" json_get json_str end
        let ra rn in
            rn if ra rn lsp_uri_to_path ls_root_n! ls_root! end
        end
        0
    end
end

# The document's diagnostics are to be made again.
[*, uri:ptr | uri_len:int] -> [*]
word __ls_mark
    let ua un in
        ls_dirty @ ua un strlist_contains? not if ls_dirty @ ua un str_copy strlist_push ls_dirty! end
    end
end

# The compiler runs on that document.
[*, uri:ptr | uri_len:int] -> [* | bool]
word __ls_job_of?
    ls_job_uri @ if ls_job_uri @ ls_job_uri_n @ streq else 2drop 0 end
end

# The document's diagnostics, put off until the client is quiet; the
# compiler's run on its text before is ended.
[* | params:ptr] -> [*]
word ls_did_change
    lsp_param_uri
    2dup __ls_job_of? if __ls_job_end 0 ls_job_notes! end
    2dup __ls_notes_drop
    __ls_mark
    monotonic_ns ls_changed!
end

# A document opened or saved: its diagnostics made as soon as no message
# waits (a compiler that runs has its text already).
[* | params:ptr] -> [*]
word ls_did_open
    lsp_param_uri
    2dup __ls_job_of? if 2drop else __ls_mark end
    0 ls_changed!
end

# The closed document's diagnostics cleared.
[* | params:ptr] -> [*]
word ls_did_close
    lsp_param_uri
    let ua un in
        ua un __ls_job_of? if __ls_job_end 0 ls_job_notes! end
        ua un __ls_notes_drop
        "textDocument/publishDiagnostics"
        json_new_object "uri" ua un json_new_str json_set "diagnostics" json_new_array json_set
        lsp_notify
        ls_cur_uri @ if ls_cur_uri @ ls_cur_uri_n @ ua un streq if ls_cur_uri @ ls_cur_uri_n @ str_free 0 ls_cur_uri! end end
    end
end

# The compiler started on the first document that changed (1 when it runs).
[*] -> [* | started:int]
word __ls_next
    while ls_dirty @ strlist_len 0 > do
        ls_dirty @ 0 strlist_get
        ls_dirty @ 0 da_remove drop 0 da_remove drop ls_dirty!
        2dup lsp_doc nip nip not if str_free continue end
        2dup __ls_job_start -rot str_free
        0 > if 1 ret end
        ls_job_uri @ if 0 __ls_job_done end
    end
    0
end

# Every document that changed checked, waiting for the compiler.
[*] -> [*]
word __ls_settle
    begin
        ls_job_uri @ 0 == if __ls_next not if ret end end
        1
        begin
            ls_job_fd @ 1 __LS_LIMIT_MS wait_fd ignore 0 <= if drop 0 break end
            __ls_job_read not if break end
        again
        __ls_job_done
    again
end

# No message waits: the documents that changed checked, one after another,
# the client served meanwhile; all of them to their end before shutdown.
[*] -> [*]
word ls_idle
    lsp_ending? if __ls_settle ret end
    ls_job_uri @ if ret end
    ls_dirty @ strlist_len 0 == if
        __ls_notes_next if ls_job_fd @ __LS_LIMIT_MS &__ls_job_ready lsp_on_wait end
        ret
    end
    ls_changed @ if
        __LS_QUIET_MS monotonic_ns ls_changed @ - 1000000 / -
        dup 0 > if -1 swap &__ls_quiet lsp_on_wait ret end
        drop
    end
    __ls_next if ls_job_fd @ __LS_LIMIT_MS &__ls_job_ready lsp_on_wait end
end

# lsp_on_wait's handler for the pause after a change.
[* | ready:any] -> [*]
word __ls_quiet drop ls_idle end

# The compiler's version (the commit it is built from), or "unknown".
[*] -> [*, addr:ptr | len:int]
word __ls_version
    ls_compiler @ ls_compiler_n @ cmd_new "--version" cmd_arg 10000 cmd_timeout dup cmd_output
    let cmd oa on code in
        cmd cmd_free
        code 0 == if
            oa on trim split_ws
            let sl in
                sl strlist_len 2 >= if sl 1 strlist_get str_copy else "unknown" str_copy end
                sl strlist_free
            end
        else
            "unknown" str_copy
        end
        oa on str_free
    end
end

# The language server, on stdin and stdout.
[*] -> [* | status:any]
word ls_serve
    strlist_new ls_dirty! 16 smap_new ls_diags! 16 smap_new ls_models!
    strlist_new ls_notes_want! 16 smap_new ls_notes!
    "initialize" &ls_initialize lsp_on_request
    "textDocument/hover" &ls_hover lsp_on_request
    "textDocument/definition" &ls_definition lsp_on_request
    "textDocument/completion" &ls_completion lsp_on_request
    "textDocument/references" &ls_references lsp_on_request
    "textDocument/rename" &ls_rename lsp_on_request
    "textDocument/documentSymbol" &ls_document_symbols lsp_on_request
    "workspace/symbol" &ls_workspace_symbols lsp_on_request
    "textDocument/formatting" &ls_formatting lsp_on_request
    "textDocument/signatureHelp" &ls_signature_help lsp_on_request
    "textDocument/codeAction" &ls_code_action lsp_on_request
    "textDocument/foldingRange" &ls_folding lsp_on_request
    "textDocument/semanticTokens/full" &ls_semantic_tokens lsp_on_request
    "textDocument/inlayHint" &ls_inlay_hints lsp_on_request
    "workspace/executeCommand" &ls_execute lsp_on_request
    "textDocument/didOpen" &ls_did_open lsp_on_notify
    "textDocument/didChange" &ls_did_change lsp_on_notify
    "textDocument/didSave" &ls_did_open lsp_on_notify
    "textDocument/didClose" &ls_did_close lsp_on_notify
    &ls_idle lsp_on_idle
    json_new_object
    "hoverProvider" 1 json_new_bool json_set
    "definitionProvider" 1 json_new_bool json_set
    "completionProvider" json_new_object "resolveProvider" 0 json_new_bool json_set json_set
    "referencesProvider" 1 json_new_bool json_set
    "renameProvider" 1 json_new_bool json_set
    "documentSymbolProvider" 1 json_new_bool json_set
    "workspaceSymbolProvider" 1 json_new_bool json_set
    "documentFormattingProvider" 1 json_new_bool json_set
    "signatureHelpProvider" json_new_object "triggerCharacters" json_new_array " " json_new_str json_push json_set json_set
    "codeActionProvider" json_new_object "codeActionKinds" json_new_array "quickfix" json_new_str json_push "refactor.extract" json_new_str json_push json_set json_set
    "foldingRangeProvider" 1 json_new_bool json_set
    "inlayHintProvider" 1 json_new_bool json_set
    "executeCommandProvider" json_new_object "commands" json_new_array "l2.optimizer" json_new_str json_push json_set json_set
    "semanticTokensProvider" json_new_object "legend" __ls_legend json_set "full" 1 json_new_bool json_set json_set
    lsp_capabilities
    "l2lsp" __ls_version lsp_server_info
    lsp_run
    __ls_job_end
end
# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

# `l2 stack FILE WORD`: the word's effect, then each token of its body
# that changes the stack, with its place and the stack after it.
[*, path:ptr, path_len:int, name:ptr | name_len:int] -> [* | status:int]
word ll_print_stack
    let pa pn na nn in
        pa pn realpath if
            2drop "l2 stack: no file " pa pn str_cat puts 1 ret
        end
        let ra rn in
            ra rn file_read if 2drop "l2 stack: cannot read " pa pn str_cat puts 1 ret end
            ra rn 2swap ll_analyse
        end
        na nn ll_find
        let d in
            d 0 < if "l2 stack: no word '" na nn str_cat "' in " str_cat pa pn str_cat puts 1 ret end
            d 2 ll_def LD_WORD == if d ll_stack_rows else 2 da_new end d 3 ll_def
            let rows f in
                4 0
                while dup rows da_len < do
                    f rows 2 pick da_get _ll_tok_text lsp_utf16_len rot max swap
                    2 +
                end
                drop
                let width in
                    na nn " " str_cat d ll_effect str_cat puts
                    0
                    while dup rows da_len < do
                        rows over da_get rows 2 pick 1 + da_get
                        let k st in
                            64 strbuf_new f _ll_ftoks k 2 ll_tok 1 + strbuf_append_int ':' strbuf_append_char
                            f _ll_ftoks k 3 ll_tok 1 + strbuf_append_int
                            let where in
                                "  " write_buf 7 where strbuf_len - 0 max for " " write_buf end where strbuf_str write_buf "  " write_buf
                                where strbuf_free
                            end
                            f k _ll_tok_text let ta tn in
                                ta tn write_buf width ta tn lsp_utf16_len - 0 max for " " write_buf end
                            end
                            "  " write_buf st ll_stack_text 2dup puts str_free
                        end
                        2 +
                    end
                    drop
                end
            end
        end
        0
    end
end

# The definitions the analysis of the file finds, a line each: the name,
# its kind, file and line, and its effect.
[*, path:ptr | path_len:int] -> [* | status:int]
word ll_print_defs
    realpath ignore 2dup file_read ignore ll_analyse
    0
    while dup ll_ndefs < do
        let d in
            d ll_def_name write_buf " " write_buf d 2 ll_def int>str write_buf " " write_buf
            ll_paths@ d 3 ll_def strlist_get path_base write_buf ":" write_buf
            d ll_def_line int>str write_buf
            " " write_buf d ll_effect puts
            d 1 +
        end
    end
    drop 0
end

const __LL_OPTIONS "usage: l2 lsp [--compiler PATH] [--root DIR] [-W NAME]..."

[*] -> [*]
word __ll_usage
    __LL_OPTIONS puts
    "       l2 lsp --stack FILE WORD" puts
    "       l2 lsp --defs FILE" puts
    "" puts
    "Without --stack or --defs: the language server, LSP on stdin and stdout." puts
    "--compiler is the compiler the diagnostics come from (DIR/selfhost/l2s, else" puts
    "l2s in PATH); --root the L2 tree whose stdlib imports resolve in ($L2_ROOT," puts
    "else the one the program is in).  --stack prints the stack after each token" puts
    "of WORD; --defs the definitions the analysis of FILE finds.  -W turns a" puts
    "warning or lint on (l2s --help-all lists them): -W repeated tells code that is" puts
    "there several times, with a code action that makes it a word." puts
end

# The server's command line (a string list).
[* | args:ptr] -> [* | status:any]
word l2lsp_run
    _ll_set_root
    0 0 0
    let args i stack defs in
        while i args strlist_len < do
            args i strlist_get
            let a n in
                a n is? ["-h" | "--help"] if __ll_usage 0 ret end
                i 1 + args strlist_len < if
                    a n "--compiler" streq if
                        args i 1 + strlist_get str_copy ls_compiler_n! ls_compiler! 2 i+! continue
                    end
                    a n "--root" streq if
                        args i 1 + strlist_get realpath if
                            2drop "l2lsp: no directory " args i 1 + strlist_get str_cat eputs 2 ret
                        end
                        ll_root_n! ll_root! 2 i+! continue
                    end
                    a n "-W" streq if
                        ls_lints@ dup 0 == if drop strlist_new end args i 1 + strlist_get strlist_push ls_lints!
                        2 i+! continue
                    end
                    a n "--defs" streq if i 1 + defs! 2 i+! continue end
                end
                i 2 + args strlist_len < a n "--stack" streq and if i 1 + stack! 3 i+! continue end
                "l2 lsp: unknown option " a n str_cat a n __LL_OPTIONS did_you_mean dup 0 == if 2drop " (l2 lsp --help lists them)" end str_cat eputs 2 ret
            end
        end
        stack if args stack strlist_get args stack 1 + strlist_get ll_print_stack ret end
        defs if args defs strlist_get ll_print_defs ret end
        ls_compiler @ 0 == if
            ll_root @ ll_root_n @ "selfhost/l2s" path_join 2dup exists? if
                ls_compiler_n! ls_compiler!
            else
                2drop "l2s" str_copy ls_compiler_n! ls_compiler!
            end
        end
        ls_serve
    end
end

# l2lsp_run on the program's arguments (after its name).
[*] -> [* | status:any]
word l2lsp_main
    strlist_new 1
    let sl i in
        while i argc < do
            sl i arg strlist_push sl!
            1 i+!
        end
        sl l2lsp_run
    end
end
