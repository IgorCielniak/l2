# migrate - token-precise rewrites of L2 source for changes of the
# syntax (build/l2migrate, built by l2s: ./build.sh l2migrate)
#
# `l2 migrate` runs it.
#
#   build/l2migrate [--check | --write | --diff] [--rule NAME]...
#                   [--l2s PATH] [--report FILE]... [--report-cwd DIR]
#                   [--cwd DIR] [-j N] [--timeout S] [-v] FILE|DIR...
#
# (usage-text says what each option does, and the exit status.)
#
# A file is read and its tokens found (lex: words, numbers and
# separators, in a backtick quotation or not, string and character
# literals, backticks, and the text of :asm bodies; comments and white
# space are no tokens), then each rule chosen runs on it.  A rule records
# edits (edit: an offset, a length, the text put in their place and what
# the edit does) and the places it could not decide (undecided: an offset
# and why).  The edits are sorted and checked not to overlap (when two do,
# the file is left as it is and the place listed), then made: every other
# byte of the file (comments, layout, strings) stays as it was.  The next
# rule reads the text the one before it left.
#
# A rule is two words and a line in `rules`:
#
#   NAME-prepare [*] -> [*]   once, before any file is read (in_paths and
#                             in_reals hold the files, in their order):
#                             gathers what the rule needs (0: nothing)
#   NAME-file [*] -> [*]      on each file: reads its text (cur-text), its
#                             tokens (ntoks, tok-kind, tok-off, tok-len,
#                             tok-text, tok-code?, tok=), its index among
#                             the files (cur-index), and calls edit and
#                             undecided
#
#   "NAME" "what it does" &NAME-prepare &NAME-file add-rule
#
# It runs after those before it in `rules`, on the text they left.  One that
# takes Markdown files (and others that are named) too is in any-file?; its
# reading of names and scopes can be bt-walk's (see the rules bytes and order).
# A run without --rule has all of them but those choose-rules leaves out: a
# program is written anew once for every change of the language.
#
# Each rule has a section of its own below.

import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import lang/short_circuit.sl
import arr.sl
import fs.sl
import process.sl
import smap.sl
import hashmap.sl
import diff.sl
import threads.sl
import time.sl
import ../shared/whole.sl
import lang/enum.sl

# The kinds of tokens.
enum Kind
    plain       # a word, number or separator
    quoted      # one in a backtick quotation
    string      # a string literal, its quotes included
    char        # a character literal
    tick        # a backtick, opening or closing a quotation
    raw         # the text of an :asm body
end

import effects.sl
import types.sl
import lang/is.sl

# The command line.
global o_mode                # 0 --check, 1 --write, 2 --diff
global o_verbose
global o_swaps               # 1: the rule order moves no arguments
global o_l2s                 # the compiler (a string, 0 until chosen), and its length
global o_l2s_n
global o_optional            # 1: the rule does without one
global o_seed                # the seed beside the program's tree (a string), or 0
global o_seed_n
global o_cwd                 # --cwd (0: none)
global o_cwd_n
global o_jobs
global o_timeout             # a compile's time limit, in seconds
global o_reports:List(str)   # the --report files
global o_rep_cwds:List(str)  # where each one's relative paths start
global o_rep_cwd             # the --report-cwd in effect (0: the working directory)
global o_rep_cwd_n
global o_rules:List(str)     # the --rule names
global o_written             # 1: the rule effects gives none to a word without one
global o_types:List(str)     # the --types files
global o_args:List(str)      # the files and directories named

# The rules, by index.
global r_names:List(str)
global r_docs:List(str)
global r_prep:List(ptr)  # their prepare words (0: none)
global r_file:List(ptr)  # their file words
global r_on:List(int)    # 1 for those that run

# The files to migrate, by index.
global in_paths:List(str)   # as named, or as found in a directory named
global in_reals:List(str)   # their real paths
global in_set:Map(str int)  # the index of each real path
global in_status            # what compiling each one alone said, when it failed ("": nothing)

# The file being migrated.
global cur_i                # its index
global cur_path             # its path as named, and its length
global cur_path_n
global cur_text             # its text, and its length
global cur_text_n
global cur_toks             # its tokens: kind, offset, length each
global cur_lines:List(int)  # the offsets its lines start at
global cur_edits            # the edits: offset, length, text, text length, rule, what, its length
global cur_notes            # what was not decided: offset, rule, why, its length
global cur_rule             # the rule running

# The totals.
global t_changed           # the files changed (or to change)
global t_edits
global t_noted             # the files with places not decided
global t_quiet             # 1: edits are made, nothing counted or listed
global t_notes
global t_error             # 1 after an error
global t_descs:List(str)   # each rule's kinds of edits ("RULE: WHAT")
global t_desc_n:List(int)  # and how many of each

global out          # what goes to stdout (a strbuf)
global eout         # and to stderr

# (the lexer's state: 0, 1 after :asm, 2 after its name, 3 in its
# effects in parentheses, 4 in those in brackets; :py's body; in a quotation)
global lx_st
global lx_py
global lx_inq

import tokens.sl            # the output, a text's tokens, its edits and their diff

# ---------------------------------------------------------------------------
#  A file
# ---------------------------------------------------------------------------

# Each edit (by offset): "PATH:LINE:COLUMN: RULE: WHAT".
[* | order:ptr] -> [*]
word list-edits
    let ord in
        ord da_len for j in
            j ord swap da_get
            let e in
                out @ e 0 edit-at place ": " strbuf_append r_names@ e 4 edit-at strlist_get strbuf_append
                ": " strbuf_append e 5 edit-at e 6 edit-at strbuf_append 10 strbuf_append_char drop
            end
        end
    end
end

# Each place not decided (by offset): "PATH:LINE:COLUMN: RULE: undecided:
# WHY".
[*] -> [*]
word list-notes
    cur_notes @ 4 by-offset
    let ord in
        ord da_len for j in
            j ord swap da_get
            let k in
                notes-buf k 0 note-at place ": " strbuf_append r_names@ k 1 note-at strlist_get strbuf_append
                ": undecided: " strbuf_append k 2 note-at k 3 note-at strbuf_append 10 strbuf_append_char drop
            end
        end
        ord da_free
    end
end

# The edits of the rule that ran made in the file's text, which the next rule
# reads: how many.  They are listed here, and what it could not decide.
[*] -> [* | made:int]
word rule-made
    0 let made in
        nedits 0 > if
            cur_edits @ 7 by-offset let ord in
                ord apply let na nn ok in
                    ok if
                        ord da_len made!
                        t_quiet @ not if
                            made for i in ord i da_get tally end
                            o_mode @ 0 == if ord list-edits end
                        end
                    end
                    nnotes t_quiet @ not and if nnotes t_notes+! list-notes end
                    ok if cur_text @ cur_text_n @ str_free na cur_text! nn cur_text_n! else na nn str_free end
                end
                ord da_free
            end
        elif nnotes t_quiet @ not and if nnotes t_notes+! list-notes end
        forget-file
        made
    end
end

# The file changes from the old text to cur_text: written or shown, as the
# mode asks.
[*, old:ptr, old_len:int | edits:int] -> [*]
word changed
    let was wasn made in
        1 t_changed+!
        made t_edits+!
        cur_text @ cur_text_n @ let nw nn in
        o_mode @ 0 == if ret end
        o_mode @ 2 == if was wasn nw nn udiff ret end
        in_reals@ cur_i @ strlist_get nw nn write_whole if
            "cannot write" cur_path @ cur_path_n @ error-of ret
        end
        out @ "rewrote " strbuf_append cur_path @ cur_path_n @ strbuf_append " (" strbuf_append
        made strbuf_append_int made 1 == if " edit)\n" else " edits)\n" end strbuf_append drop
        end
    end
end

# Each rule chosen on input k, and what it did made, shown or listed.
[* | k:any] -> [*]
word migrate-file
    let k in
        cur_i k !
        in_paths@ k strlist_get cur_path_n! cur_path!
        in_reals@ k strlist_get file_read if
            2drop "cannot read" cur_path @ cur_path_n @ error-of ret
        end
        cur_text_n! cur_text!
        cur_text @ cur_text_n @ str_copy 0 t_notes @
        let was wasn made notes in
            r_names@ strlist_len for r in
                r_on@ r da_get and-if r any-file? cur_path @ cur_path_n @ ".sl" ends_with? or end if
                    r cur_rule! lex
                    r_file@ r da_get call
                    rule-made made+!
                end
            end
            made 0 > if was wasn made changed end
            t_notes @ notes > if 1 t_noted+! end
            was wasn str_free
        end
        cur_text @ cur_text_n @ str_free
        flush
    end
end

# ---------------------------------------------------------------------------
#  The files
# ---------------------------------------------------------------------------

# A file to migrate (once for each real path).
[*, path:ptr | path_len:int] -> [*]
word add-input
    2dup realpath
    let p pn r rn err in
        err if r rn str_free "cannot open" p pn error-of ret end
        in_set@ r rn smap_contains? if r rn str_free ret end
        in_set@ r rn in_reals@ strlist_len smap_set drop
        in_paths@ p pn str_copy strlist_push in_paths!
        in_reals@ r rn strlist_push in_reals!
    end
end

# The type of entry i of the listing (at path): DT_DIR, DT_LNK, DT_REG
# (asked of the file system when the listing does not tell).
[*, dl:ptr, i:int, path:ptr | path_len:int] -> [* | type:int]
word entry-type
    let dl i p pn in
        dl i dl_type dup DT_UNKNOWN != if ret end
        drop
        p pn is_symlink? if DT_LNK ret end
        p pn is_dir? if DT_DIR else DT_REG end
    end
end

# Whether rule r takes files that are no .sl files.
[* | r:int] -> [* | bool]
word any-file? r_names@ swap strlist_get 2dup " bytes order with upto range add foreach containers effects types folders " 2swap wt-listed? -rot 2drop end

# Whether a file found in a directory is one of those to migrate.
[*, name:ptr | name_len:int] -> [* | bool]
word dir-file?
    2dup ".sl" ends_with? if 2drop 1 ret end
    ".md" ends_with? if
        r_names@ strlist_len for r in r any-file? if r_on@ r da_get if 1 ret end end end
    end
    0
end

# The *.sl files under the directory (and the *.md files, for a rule that takes them), in their names' order (in the
# directories under it too, but for those whose names start with a dot;
# symbolic links to directories are not followed).
[*, dir:ptr | dir_len:int] -> [*]
word add-dir
    let d dn in
        d dn listdir ignore
        dup not if drop "cannot list" d dn error-of ret end
        let dl in
            dl dl_len for i in
                dl i dl_name
                let na nn in
                    d dn na nn path_join
                    let p pn in
                        dl i p pn entry-type DT_DIR == if
                            na u8@ '.' != if p pn add-dir end
                        else
                            na nn dir-file? if p pn add-input end
                        end
                        p pn str_free
                    end
                end
            end
            dl dl_free
        end
    end
end

# The files named, and those in the directories named.
[*] -> [*]
word add-inputs
    o_args@ strlist_len for j in
        j o_args@ swap strlist_get
        let p pn in
            p pn is_dir? if p pn add-dir else p pn add-input end
        end
    end
    strlist_new
    in_reals@ strlist_len for "" strlist_push end
    in_status!
end

# Where the file at the (real) path is compiled: the nearest directory
# above it holding .git (a repository's root, where its builds run), else
# its own directory (a new string).
[*, path:ptr | path_len:int] -> [*, addr:ptr | len:int]
word root-of
    path_dir str_copy
    let d0 d0n in
        d0 d0n str_copy
        let d dn in
            begin
                d dn ".git" path_join
                let g gn in g gn exists? g gn str_free end
                if d0 d0n str_free d dn ret end
                dn 1 <= if break end
                d dn path_dir str_copy d dn str_free dn! d!
            again
            d dn str_free
            d0 d0n
        end
    end
end

import rule_elif.sl         # the rule elif: else-if chains as elif
import rule_gvars.sl        # the rule gvars: a global's stores as its NAME! and NAME+! words
import rule_small.sl        # the rules defer and bytes, and the blocks an end closes
import rule_order.sl        # the rule order: da_set and its like by their names today, the value last
import rule_loops.sl        # the rules with, upto and range: with blocks as let blocks, loops with names
import rule_short.sl        # the rules short, else-if and foreach
import rule_containers.sl   # the rule containers: what stays on the stack
import rule_errors.sl       # the rule errors: an error on top after a call that can fail

# ---------------------------------------------------------------------------
#  The rule folders: where the library's modules are now
# ---------------------------------------------------------------------------

# The name an import had, and the one it has.  Those of libs/ were also found there by a
# program that lay in libs/.
const FOLDERS "blocks.sl core/blocks.sl\ncontrol.sl core/control.sl\ncore.sl core/core.sl\nct_store.sl lang/ct_store.sl\nderive.sl lang/derive.sl\nderive_json.sl lang/derive_json.sl\neffect_items.sl lang/effect_items.sl\nenum.sl lang/enum.sl\ngvars.sl lang/gvars.sl\nhook.sl lang/hook.sl\nio.sl core/io.sl\nis.sl lang/is.sl\nlambda.sl lang/lambda.sl\nlaw.sl lang/law.sl\nlibs/acme.sl web/acme.sl\nlibs/bpf.sl bpf/bpf.sl\nlibs/bpf_code.sl bpf/code.sl\nlibs/bpf_net.sl bpf/packets.sl\nlibs/component.sl web/component.sl\nlibs/elf.sl elf.sl\nlibs/fn.sl lang/fn.sl\nlibs/formats.sl formats.sl\nlibs/highlight.sl web/highlight.sl\nlibs/hpack.sl web/hpack.sl\nlibs/html.sl web/html.sl\nlibs/http.sl web/client.sl\nlibs/http2.sl web/http2.sl\nlibs/http3.sl web/http3.sl\nlibs/http_async.sl web/client_async.sl\nlibs/http_fields.sl web/http_fields.sl\nlibs/http_files.sl web/files.sl\nlibs/http_head.sl web/http_head.sl\nlibs/http_server.sl web/server.sl\nlibs/http_tls.sl web/server_tls.sl\nlibs/http_workers.sl web/workers.sl\nlibs/https.sl web/client_tls.sl\nlibs/live_web.sl web/live_pages.sl\nlibs/login.sl web/login.sl\nlibs/lsp.sl lsp.sl\nlibs/markdown.sl web/markdown.sl\nlibs/metrics_http.sl web/metrics_page.sl\nlibs/multipart.sl web/multipart.sl\nlibs/mux_api.sl tools/mux/api.sl\nlibs/nob.sl nob.sl\nlibs/proc.sl proc.sl\nlibs/qpack.sl web/qpack.sl\nlibs/search.sl search.sl\nlibs/text.sl text.sl\nlibs/tui.sl tui/tui.sl\nlibs/tui_chart.sl tui/charts.sl\nlibs/tui_ev.sl tui/events.sl\nlibs/tui_table.sl tui/table.sl\nlibs/vt.sl tui/vt.sl\nlibs/web.sl web/routes.sl\nlibs/web_debug.sl web/debug_pages.sl\nlibs/web_parts.sl web/parts.sl\nlibs/websocket.sl web/websocket.sl\nlinux.sl core/linux.sl\nlock_guards.sl lang/lock_guards.sl\nmacro_switch.sl lang/macro_switch.sl\nmacro_variadic.sl lang/macro_variadic.sl\nmaptype.sl lang/maptype.sl\nmatch_clauses.sl lang/match_clauses.sl\nmatch_name.sl lang/match_name.sl\nmatch_pattern.sl lang/match_pattern.sl\nmax_stack.sl lang/max_stack.sl\nmem.sl core/mem.sl\nmeta.sl lang/meta.sl\nmetaprogram.sl lang/metaprogram.sl\nmodifier_words.sl core/marks.sl\nmodifiers.sl lang/modifiers.sl\nnever.sl lang/never.sl\non_failure.sl lang/on_failure.sl\nquot.sl lang/quot.sl\nrewrite_trace.sl lang/rewrite_trace.sl\nscope_words.sl lang/scope_words.sl\nshort_circuit.sl lang/short_circuit.sl\nsqlite.sl sqlite/sqlite.sl\nsqlite_select.sl sqlite/select.sl\nsqlite_sql.sl sqlite/sql.sl\nsqlite_tables.sl sqlite/tables.sl\nsqlite_write.sl sqlite/write.sl\nstackdepth.sl lang/stackdepth.sl\nstr_laws.sl lang/str_laws.sl\ntemplate.sl lang/template.sl\ntree.sl lang/tree.sl\ntypeinfo.sl lang/typeinfo.sl\ntypetable.sl lang/typetable.sl\nvalues.sl lang/values.sl"

global fo_names:List(str)   # the lines of FOLDERS
global fo_map:Map(str int)  # name of before -> its line

[*] -> [*]
word fo-prepare
    FOLDERS lines fo_names!
    256 smap_new let m in
        fo_names@ strlist_len for i in m fo_names@ i strlist_get ' ' cut_char 2drop i smap_set m! end
        m fo_map!
    end
end

# An import's file, unless one of the program's own lies there under that name.
[*] -> [*]
word fo-file
    # (the drafts of the rule `with` run it before its turn)
    fo_map@ not if fo-prepare end
    ntoks for i in
        i 0 > and-if i 1 - "import" tok= end not if continue end
        i tok-text let name:str in
            fo_map@ name smap_find let line found in
                found not if continue end
                cur_path @ cur_path_n @ path_dir name path_join let own:str in
                    own exists? own str_free if continue end
                end
                i tok-off name.len fo_names@ line strlist_get ' ' cut_char 2swap 2drop "the module's name of today" edit
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  The rules
# ---------------------------------------------------------------------------

# A rule (see the file's head).
[*, name:ptr, name_len:int, doc:ptr, doc_len:int, prepare:ptr | file:ptr] -> [*]
word add-rule
    let na nn da dn pr fi in
        r_names@ na nn strlist_push r_names!
        r_docs@ da dn strlist_push r_docs!
        r_prep@ pr da_push r_prep!
        r_file@ fi da_push r_file!
        r_on@ 0 da_push r_on!
    end
end

# The rules, in the order they run on a file.
[*] -> [*]
word rules
    "elif" "else-if chains (an if on its else's line) written with elif, and an end that closed blocks besides its own followed by an end for each, as today's parser reads the code (l2s's --chain-report says how)"
    &elif-prepare &elif-file add-rule
    "gvars" "a global's stores (NAME swap !, NAME CODE !) and increments (NAME NAME @ N + !) written with its NAME! and NAME+! words"
    &gv-prepare &gv-file add-rule
    "defer" "defer.sl's func NAME ... fend written as a word, its &W defer as a defer block (defer W end)"
    &df-prepare &df-file add-rule
    "bytes" "c@ and c! written with their names today, u8@ and u8!; a c! that sets a let name c stays (in Markdown files too)"
    &bt-prepare &bt-file add-rule
    "order" "da_set, arr_set, v4f_set and the other simd sets, arr_item_ptr and a Vec's or Soa's NAME.set written with their names today (da_set_at, arr_set_at, v4f_set_lane, arr_addr, NAME.set_at), which take the index before the value; dq_set and a Queue's NAME.set as dq_set_at and NAME.set_at (in Markdown files too)"
    &order-prepare &order-file add-rule
    "with" "with blocks written as let blocks: NAME @ as NAME, NAME swap ! and NAME V ! as V NAME!, NAME V +! as NAME V + NAME!, every other NAME as &NAME; the copies of q( NAMES | BODY ) too (in Markdown files too)"
    &wt-prepare &with-file add-rule
    "upto" "n upto ... end written n for NAME in ... end (in Markdown files too)"
    &wt-prepare &upto-file add-rule
    "range" "lo hi range ... end written with a name, lo hi range NAME in ... end (in Markdown files too)"
    &wt-prepare &range-file add-rule
    "effects" "effects in comments written above their words as syntax, [*, int | int] -> [* | int], with the types the compiler finds in the code where the comment has none; a word without one gets one (in Markdown files too)"
    &effects-prepare &effects-file add-rule
    "types" "the built-in types' names of today: flag is bool, byte is int, WordAddr is ptr; `kind NAME BASE` is `type NAME BASE` (in Markdown files too)"
    &types-prepare &types-file add-rule
    "short" "conditions `A if B else 0 end` and `A if 1 else B end` written with short_circuit.sl's and-if and or-if (those that give a value stay)"
    &sc-prepare &sc-file add-rule
    "else-if" "else A if ... end end, the if the last of the else's code and none in A, written elif A if ... end (what l2s -W else-if tells)"
    &ei-prepare &ei-file add-rule
    "add" "x V + x! and x V - x! (V a number), x a let name or a field of the struct in one, written V x+! (in Markdown files too)"
    &wt-prepare &add-file add-rule
    "is" "c A == c B == or, and c A >= c B <= and in it, where c is a local, a field of one or a value dup and over give again, written c is? [A | C..D] (is.sl, which the file gets an import of)"
    &wt-prepare &is-file add-rule
    "foreach" "da_foreach, strlist_foreach, foreach_gen and a Vec's NAME.foreach written foreach, with the type of what it goes over before it: `xs as List foreach` (which can go where the type is known, as after `let xs:List(int) in`), `g dup as Gen foreach` (in Markdown files too)"
    &fe-prepare &fe-file add-rule
    "containers" "the words that ask a container (hm_get, smap_has?, sset_find, a Map's NAME.get ...) and those that change one (bitset_set, ring_push, strs_clear ...) with the names and effects of today: asking takes the container (smap_find, smap_contains?), changing keeps it (bitset_add), and the dup, drop, nip and rot drop around the calls go (in Markdown files too)"
    &containers-prepare &containers-file add-rule
    "folders" "imports of the library's modules by the names they have in its folders: `import enum.sl` is `import lang/enum.sl`, `import libs/html.sl` is `import web/html.sl` (in Markdown files too)"
    0 &fo-file add-rule
    "errors" "what follows a call of the library's words that can fail, which leave their error on top now (0: none): `dup 0 < if ret end` as ?ret, `drop` as ignore, `file_read not if` as `file_read if`, Errno as Err; the calls it cannot tell are listed (run it on a program once)"
    &errors-prepare &errors-file add-rule
end

# ---------------------------------------------------------------------------
#  The command line
# ---------------------------------------------------------------------------

[*] -> [*, addr:ptr | len:int]
word usage-text
    "l2 migrate: rewrite L2 source for a change of the syntax, token by token.

  l2 migrate [--check | --write | --diff] [OPTIONS] FILE|DIR...

  l2 migrate .                    what every rule would change in this program
  l2 migrate --write .            the same, written
  l2 migrate --rule bytes .       what c@ and c!, now u8@ and u8!, would become

  --check           list each change, and what could not be decided (the default)
  --write           make the changes, in the files that change
  --diff            print the changes as unified diffs (what could not be
                    decided and the totals then go to stderr)
  --rule NAME       run this rule (again for more; default: every rule but
                    elif, which needs an l2s from before that change, and
                    short, else-if, add, is and errors)
  --list-rules      list the rules
  --swaps           the rule order puts a swap before each call and moves no
                    arguments (to compare with)
  --types FILE      types the compiler found (l2s PROG.sl --emit-types), used by
                    the rule effects instead of asking it (again for more)
  --only-written    the rule effects gives no effect to a word without one
  --l2s PATH        the compiler that reports what its parsers decide (default:
                    selfhost/l2s in the repository l2migrate was built in, that
                    is DIR/../selfhost/l2s for DIR/l2migrate, or its seed
                    when only that writes reports; else l2s on PATH); the rule
                    bytes asks it whether a c! that stays is meant
  --report FILE     a report the compiler wrote (l2s PROG.sl --check
                    --chain-report=FILE), used instead of compiling each file
                    alone (again for more)
  --report-cwd DIR  where the relative paths of the --report files after it
                    start (default: the working directory)
  --cwd DIR         where each file is compiled (default: the nearest directory
                    above it holding .git, else its own)
  -j N              compile N files at once (default: one for each CPU)
  --timeout S       a compile's time limit, in seconds (default 300)
  -v                each compile and what it said, on stderr

A DIR stands for the *.sl files under it (not in directories whose names
start with a dot), with the rules bytes, order, effects and types for the *.md
files too; they
take any other file that is named.  The rest of each file (comments, layout, strings) is
left exactly as it is.

Exit status: 0 nothing to change (with --write: the changes made); 1 with
--check or --diff, something would change; 2 something could not be decided
(it is listed; --write still makes the changes that were decided); 3 an
error (the command line, a file that cannot be read or written, the compiler
or a report missing)."
end

# Each rule and what it does.
[*] -> [*]
word list-rules
    r_names@ strlist_len for r in
        64 strbuf_new r_names@ r strlist_get strbuf_append ": " strbuf_append
        r_docs@ r strlist_get strbuf_append dup strbuf_str puts strbuf_free
    end
end

# The value of the option NAME at argument i (the next argument, or what
# follows = in NAME=VALUE, or a one-letter option's -jVALUE), and the
# argument after it; 0 0 and -1 when it has none.
[*, i:int, name:ptr | name_len:int] -> [*, value:ptr|0, value_len:int | next:int]
word opt-value
    let i na nn in
        i arg
        let a n in
            n nn == if
                i 1 + argc >= if 0 0 -1 ret end
                i 1 + arg i 2 + ret
            end
            a nn + u8@ '=' == if a nn + 1 + n nn - 1 - i 1 + ret end
            a nn + n nn - i 1 +
        end
    end
end

# Whether argument i is the option NAME (or NAME=VALUE, or -jVALUE for a
# one-letter one).
[*, i:int, name:ptr | name_len:int] -> [* | bool]
word value-opt?
    let i na nn in
        i arg
        let a n in
            a n na nn streq if 1 ret end
            n nn > and-if a nn na nn streq end not if 0 ret end
            a nn + u8@ '=' == nn 2 == or
        end
    end
end

# The option's value as a number of 1 or more; else an error, and 1.
[*, addr:ptr, len:int, name:ptr | name_len:int] -> [* | n:int]
word positive
    let a n na nn in
        a n parse_int
        let v ok in
            ok v 0 > and if v ret end
            na nn " needs a number of 1 or more" str_cat 2dup error str_free 1
        end
    end
end

# The option at argument i taken: the argument after it (and its value).
[* | i:int] -> [* | next:int]
word parse-option
    let i in
        i arg
        let a n in
            a n "--check" streq if 0 o_mode! i 1 + ret end
            a n "--write" streq if 1 o_mode! i 1 + ret end
            a n "--diff" streq if 2 o_mode! i 1 + ret end
            a n is? ["-v" | "--verbose"] if 1 o_verbose! i 1 + ret end
            a n "--swaps" streq if 1 o_swaps! i 1 + ret end
            a n "--only-written" streq if 1 o_written! i 1 + ret end
            i "--rule" value-opt? if
                i "--rule" opt-value let va vn nx in
                    nx 0 < if "--rule needs a name" error argc ret end
                    o_rules@ va vn strlist_push o_rules! nx
                end ret
            end
            i "--l2s" value-opt? if
                i "--l2s" opt-value let va vn nx in
                    nx 0 < if "--l2s needs a path" error argc ret end
                    o_l2s va ! o_l2s_n vn ! nx
                end ret
            end
            i "--report" value-opt? if
                i "--report" opt-value let va vn nx in
                    nx 0 < if "--report needs a file" error argc ret end
                    o_reports@ va vn strlist_push o_reports!
                    o_rep_cwds@ o_rep_cwd @ if o_rep_cwd @ o_rep_cwd_n @ else getcwd end strlist_push o_rep_cwds!
                    nx
                end ret
            end
            i "--types" value-opt? if
                i "--types" opt-value let va vn nx in
                    nx 0 < if "--types needs a file" error argc ret end
                    o_types@ va vn strlist_push o_types! nx
                end ret
            end
            i "--report-cwd" value-opt? if
                i "--report-cwd" opt-value let va vn nx in
                    nx 0 < if "--report-cwd needs a directory" error argc ret end
                    va vn path_abs o_rep_cwd_n! o_rep_cwd! nx
                end ret
            end
            i "--cwd" value-opt? if
                i "--cwd" opt-value let va vn nx in
                    nx 0 < if "--cwd needs a directory" error argc ret end
                    va vn path_abs o_cwd_n! o_cwd! nx
                end ret
            end
            i "-j" value-opt? if
                i "-j" opt-value let va vn nx in
                    nx 0 < if "-j needs a number" error argc ret end
                    va vn "-j" positive o_jobs! nx
                end ret
            end
            i "--timeout" value-opt? if
                i "--timeout" opt-value let va vn nx in
                    nx 0 < if "--timeout needs a number of seconds" error argc ret end
                    va vn "--timeout" positive o_timeout! nx
                end ret
            end
            "unknown option" a n error-of argc
        end
    end
end

# The command line taken: -1 to go on, else the exit status (after
# --help, --list-rules or a mistake).
[*] -> [* | status:int]
word parse-args
    1 0
    let i rest_ in
        while i argc < do
            i arg
            let a n in
                rest_ not n 1 > and and-if a u8@ '-' == end if
                    a n "--" streq if 1 rest_! 1 i+! continue end
                    a n is? ["-h" | "--help"] if usage-text puts 0 ret end
                    a n "--list-rules" streq if list-rules 0 ret end
                    i parse-option i!
                else
                    o_args@ a n strlist_push o_args! 1 i+!
                end
            end
        end
        t_error @ if 3 ret end
        o_args@ strlist_len 0 == if usage-text eputs 3 ret end
        -1
    end
end

# The rules --rule names chosen to run; without one every rule but elif, for
# which an l2s from before that change is needed, errors, which is for one run, and
# those that change what works as it is.
[*] -> [* | ok:bool]
word choose-rules
    o_rules@ strlist_len 0 == if
        r_names@ strlist_len for r in " elif short else-if add is errors " r_names@ r strlist_get wt-listed? not if r_on@ r 1 da_set_at end end
        1 ret
    end
    o_rules@ strlist_len for j in
        j o_rules@ swap strlist_get
        let na nn in
            r_names@ na nn strlist_index_of
            dup 0 < if drop "no rule" na nn error-of else r_on@ swap 1 da_set_at end
        end
    end
    t_error @ not
end

# The totals.
[*] -> [*]
word summary
    notes-buf
    let sb in
        sb "l2 migrate: " strbuf_append
        t_changed @ 0 == if
            "nothing to change in " strbuf_append in_reals@ strlist_len strbuf_append_int
            in_reals@ strlist_len 1 == if " file" else " files" end strbuf_append
        else
            o_mode @ 1 == if "rewrote " else "would rewrite " end strbuf_append
            t_changed @ strbuf_append_int " of " strbuf_append in_reals@ strlist_len strbuf_append_int
            in_reals@ strlist_len 1 == if " file (" else " files (" end strbuf_append
            t_edits @ strbuf_append_int t_edits @ 1 == if " edit)" else " edits)" end strbuf_append
        end
        t_notes @ if
            "; " strbuf_append t_notes @ strbuf_append_int " undecided, in " strbuf_append
            t_noted @ strbuf_append_int t_noted @ 1 == if " file" else " files" end strbuf_append
        end
        10 strbuf_append_char drop
        t_descs@ strlist_len for k in
            sb "  " strbuf_append t_descs@ k strlist_get strbuf_append ": " strbuf_append
            t_desc_n@ k da_get strbuf_append_int 10 strbuf_append_char drop
        end
    end
    flush
end

word main
    4096 strbuf_new out! 1024 strbuf_new eout!
    strlist_new o_reports! strlist_new o_rep_cwds! strlist_new o_rules! strlist_new o_types!
    strlist_new o_args!
    strlist_new r_names! strlist_new r_docs!
    16 da_new r_prep! 16 da_new r_file! 16 da_new r_on!
    strlist_new in_paths! strlist_new in_reals! 64 smap_new in_set!
    256 da_new cur_edits! 64 da_new cur_notes!
    strlist_new t_descs! 16 da_new t_desc_n!
    cpu_count o_jobs! 300 o_timeout!
    rules
    parse-args dup 0 >= if flush ret end drop
    choose-rules not if 3 ret end
    add-inputs
    t_error @ if 3 ret end
    r_names@ strlist_len for r in
        r_on@ r da_get r_prep@ r da_get and if r_prep@ r da_get call end
    end
    t_error @ if 3 ret end
    in_reals@ strlist_len for j in j migrate-file end
    summary
    t_error @ if 3 ret end
    t_notes @ if 2 ret end
    o_mode @ 1 != t_changed @ and if 1 ret end
    0
end
