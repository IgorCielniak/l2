# Editor support in editors/: the tree-sitter grammar (grammar.js loads,
# the queries name only nodes and fields the grammar has, the external
# scanner compiles; with the tree-sitter CLI: generate, the corpus, and
# every .sl file in the repository parsed), the VS Code extension
# (manifest, files it names, language configuration, TextMate grammar
# regexes), the Vim runtime files (load cleanly, highlight the main
# constructs, indent a sample, typed lines and formatted stdlib files as
# `l2 fmt` does) and the Emacs mode (balanced; with emacs: byte-compiles
# cleanly, indents as `l2 fmt` does), and `l2 editor`, which installs them
# (into a scratch home).  Parts whose tools (node, cc,
# tree-sitter, vim, nvim, emacs) are missing are skipped.
#
# The formatter is tools/l2fmt.sl, built by the compiler under test and
# run as a program.  The VS Code regexes are Oniguruma's (TextMate's); they
# are checked, converted where they can be, with stdlib/regex.sl (Python's
# re syntax, look-arounds and named groups included), as the Python test
# did with Python's re.
#
#   selfhost/l2s tools/l2tests/test_editors.sl -o build/l2tests/test_editors
#   build/l2tests/test_editors

import ./tools_support.sl
import dyn_arr.sl
import regex.sl

#sample [*] -> [*, addr | len]
# A program using most of the syntax, formatted as `l2 fmt` formats it
# (checked below); the indentation tests strip its indentation and expect
# an editor to put it back.
word sample
    "import stdlib.sl
import gen.sl as g

# a comment
#classify [* | n] -> [* | addr, len]
word classify
    dup 0 < if
        drop \"negative\"
    elif dup 0 == if
        drop \"zero\"
    else
        match
            [1 | 2] => \"small\"
            [*] when dup 100 > => \"large\"
            [_] => \"other\"
        end
    end
end

#size [* | n] -> [* | addr, len]
word size
    dup 0 < if
        drop \"minus\"
    elif dup 10 < if
        dup 5 < if drop \"small\"
        elif dup 7 < if drop \"medium\"
        else drop \"big\"
        end
    elif
        dup with x in x @ 100 < end if
        drop \"large\"
    elif dup with x in
            x @ 1000 <
        end if
        drop \"huge\"
    else
        drop \"vast\"
    end
end

word loops
    10 for
        r@ puti
    end
    begin
        1 break
    again
    while dup 0 > do
        1 -
    end
    with a b in
        a @ b @ +
    end
    1 if 2 else 3 end drop
    0 1 Row.cells@[] drop
end

macro twice (x)
    `$x $x +` emit
;

struct Point
    field x 8
    field y 8
end

enum Key
    left right
    if for 10
end
bits Perm read write end
variant Shape
    case circle r:int
    case dot
end

grammar Sum
    rule sum -> int = a:num ( \"+\" b:num { a b + a! } )* {
        a }
    token digits = <[0-9]+>
end

format Chunk big
    field size u32
    match size
        [0] => pad 4
        [_] =>
            field a u8
            if a
                field b u16
            end
    end
end

template Box(T) needs T.eq
    struct Box field v T end
    word Box.each
        1
    end
end

make Ints Box(int)

word sum
    Ints.foreach
        puti
    end
end

private
    enum Side front back end
    word helper
        1
    end
end

:asm raw {
    mov rax, [r12]
    ret
} ;

:asm sum [*, a:rax | b:rbx] -> [* | c:rax] {
    add rax, rbx
} ;

:asm sum3 [*, a:rax, b:rbx
    | c:rcx] ->
    [* | d:rax]
{
    add rax, rbx
    add rax, rcx
} ;

extern long labs(long n)
const SIZE 4096

word main
    0 classify puts
    [1 2 3] drop
    0
end

import str.sl as s only contains? starts_with?

private
    word hidden 1 end
end

word later
    let n:int in
        n as Fd
    end
end
returns-twice
"
end

#dsl-stub [*] -> [*, addr | len]
# Evaluates grammar.js (node dsl.js GRAMMAR) with a stand-in for
# tree-sitter's DSL and prints the grammar as grammar.json (the format
# `tree-sitter generate` writes).
word dsl-stub
    "
const path = require('path');
function norm(v) {
  if (typeof v === 'string') return { type: 'STRING', value: v };
  if (v instanceof RegExp) return { type: 'PATTERN', value: v.source };
  if (v === undefined || v === null) throw new Error('undefined rule');
  return v;
}
global.seq = (...m) => ({ type: 'SEQ', members: m.map(norm) });
global.choice = (...m) => ({ type: 'CHOICE', members: m.map(norm) });
global.optional = (x) => ({ type: 'CHOICE', members: [norm(x), { type: 'BLANK' }] });
global.repeat = (x) => ({ type: 'REPEAT', content: norm(x) });
global.repeat1 = (x) => ({ type: 'REPEAT1', content: norm(x) });
global.blank = () => ({ type: 'BLANK' });
global.field = (name, x) => ({ type: 'FIELD', name, content: norm(x) });
const aliases = new Set();
global.alias = (x, v) => {
  if (typeof v === 'string') return { type: 'ALIAS', content: norm(x), named: false, value: v };
  aliases.add(v.name);
  return { type: 'ALIAS', content: norm(x), named: true, value: v.name };
};
global.token = (x) => ({ type: 'TOKEN', content: norm(x) });
global.token.immediate = (x) => ({ type: 'IMMEDIATE_TOKEN', content: norm(x) });
const precf = (t) => (a, b) => (b === undefined ? { type: t, value: 0, content: norm(a) }
                                               : { type: t, value: a, content: norm(b) });
global.prec = precf('PREC');
global.prec.left = precf('PREC_LEFT');
global.prec.right = precf('PREC_RIGHT');
global.prec.dynamic = precf('PREC_DYNAMIC');
const used = new Set();
const $ = new Proxy({}, { get(_, name) { used.add(name); return { type: 'SYMBOL', name }; } });
global.grammar = (o) => {
  const g = { name: o.name, rules: {}, extras: [], externals: [] };
  for (const [k, fn] of Object.entries(o.rules)) g.rules[k] = norm(fn($));
  if (o.word) g.word = o.word($).name;
  if (o.extras) g.extras = o.extras($).map(norm);
  if (o.externals) g.externals = o.externals($).map(norm);
  const known = new Set([...Object.keys(g.rules), ...g.externals.map((e) => e.name), ...aliases]);
  const missing = [...used].filter((n) => !known.has(n));
  if (missing.length) { console.error('undefined symbols: ' + missing.join(' ')); process.exit(1); }
  return g;
};
process.stdout.write(JSON.stringify(require(path.resolve(process.argv[2]))));
"
end

#tslexer-stub [*] -> [*, addr | len]
# tree_sitter/parser.h as much of it as the external scanner uses.
word tslexer-stub
    "
#ifndef TREE_SITTER_PARSER_H_
#define TREE_SITTER_PARSER_H_
#include <stdbool.h>
#include <stdint.h>
typedef uint16_t TSSymbol;
typedef struct TSLexer TSLexer;
struct TSLexer {
  int32_t lookahead;
  TSSymbol result_symbol;
  void (*advance)(TSLexer *, bool);
  void (*mark_end)(TSLexer *);
  uint32_t (*get_column)(TSLexer *);
  bool (*is_at_included_range_start)(const TSLexer *);
  bool (*eof)(const TSLexer *);
  void (*log)(const TSLexer *, const char *, ...);
};
#endif
"
end

#vim-checks [*] -> [*, addr | len]
# The Vim script run in the editor: settings, the syntax groups at the
# probes, the sample reindented, lines typed, the repository's files
# reindented; what it finds goes to g:l2_result.
word vim-checks
    "
let s:out = []
function! s:Stack(lnum, col) abort
  return join(map(synstack(a:lnum, a:col), 'synIDattr(v:val, \"name\")'), ',')
endfunction
try
  execute 'edit ' . fnameescape(g:l2_sample)
  call add(s:out, 'filetype=' . &filetype)
  call add(s:out, 'syntax=' . get(b:, 'current_syntax', ''))
  call add(s:out, 'commentstring=' . &commentstring)
  call add(s:out, 'shiftwidth=' . &shiftwidth)
  call add(s:out, 'expandtab=' . &expandtab)
  for [s:lnum, s:col] in g:l2_probes
    call add(s:out, printf('syn %d:%d %s', s:lnum, s:col, s:Stack(s:lnum, s:col)))
  endfor
  \" Indentation: the sample with its indentation stripped, reindented.
  enew!
  setlocal filetype=l2
  call setline(1, readfile(g:l2_dedented))
  silent normal! gg=G
  call writefile(getline(1, '$'), g:l2_reindented)
  \" Typing: Enter indents the next line, `end`, `elif` and `else` go back.
  enew!
  setlocal filetype=l2
  execute \"normal! iword f\\<CR>dup if\\<CR>drop\\<CR>elif dup if\\<CR>2\\<CR>else\\<CR>1\\<CR>end\\<CR>end\"
  call writefile(getline(1, '$'), g:l2_typed)
  \" The repository's files, formatted, reindented.
  for [s:src, s:dst] in g:l2_files
    enew!
    setlocal filetype=l2
    call setline(1, readfile(s:src))
    silent normal! gg=G
    call writefile(getline(1, '$'), s:dst)
  endfor
  call add(s:out, 'errmsg=' . v:errmsg)
catch
  call add(s:out, 'exception=' . v:exception . ' at ' . v:throwpoint)
endtry
call writefile(s:out, g:l2_result)
qa!
"
end

# ---------------------------------------------------------------------------
#  Helpers
# ---------------------------------------------------------------------------

#ed-path [*, rel | rel_len] -> [*, addr | len]
# editors/REL, absolute (a new string).
word ed-path "editors/" 2swap str_cat root-path end

#/rest [*, addr, len | n] -> [*, addr | len]
# The string without its first n bytes.
word /rest tuck - -rot + swap end

#read-file [*, path | path_len] -> [*, addr | len]
# The file's contents (the test fails when it cannot be read).
word read-file
    2dup file_read if 2swap 2drop ret end
    2drop "cannot read " 2swap str_cat fail-test ""
end

#format-text [*, text | text_len] -> [*, addr | len]
# The text as the formatter writes it (tools/l2fmt.sl's -, reading stdin;
# a new string).
word format-text
    l2fmt-cmd "-" cmd_arg -rot cmd_stdin
    120000 cmd_timeout run
    out "" str_cat
end

#add [*, list, addr | len] -> [*]
# Adds the string to the string list kept in the global LIST.
word add
    let g a n in g @ a n strlist_push g swap ! end
end

#uniq [* | sl] -> [* | sl]
# A new list of the list's strings, sorted, each once.
word uniq
    strlist_sort strlist_new
    with sl out in
        sl @ strlist_len upto
            let i in
                sl @ i strlist_get
                i 0 > if
                    2dup sl @ i 1 - strlist_get streq if 2drop else out @ -rot strlist_push out swap ! end
                else out @ -rot strlist_push out swap ! end
            end
        end
        out @
    end
end

#minus [*, a | b] -> [*, addr | len]
# The strings of list A that list B does not hold, sorted, each once,
# separated by spaces ("" when there are none).
word minus
    let a b in
        strlist_new
        a strlist_len upto
            a swap strlist_get
            2dup b -rot strlist_contains? if 2drop else strlist_push end
        end
        uniq " " join
    end
end

#problem [*, list, what, what_len, items | items_len] -> [*]
# Adds "WHAT: ITEMS" to the string list kept in the global LIST when
# ITEMS is not empty.
word problem
    let g w wn s sn in
        sn if g w wn ": " str_cat s sn str_cat add end
    end
end

#jget [*, node, key | key_len] -> [* | node]
# The member KEY of the JSON object (the test fails when there is none).
word jget
    let o k kn in
        o 0 == if "no object for " k kn str_cat fail-test 0 ret end
        o json_type JSON_OBJECT != if "not an object: no " k kn str_cat fail-test 0 ret end
        o k kn json_get
        dup 0 == if drop "no member " k kn str_cat fail-test 0 end
    end
end

#jstr [*, node, key | key_len] -> [*, addr | len]
# The string member KEY of the JSON object (the test fails when there is
# none).
word jstr
    jget dup json_type JSON_STRING != if drop "not a string" fail-test "" ret end
    json_str
end

#json-file [*, path | path_len] -> [* | node]
# The file's JSON (the test fails when it does not parse).
word json-file
    2dup read-file json_parse
    dup 0 == if drop " is not JSON" str_cat fail-test 0 else nip nip end
end

#key-of? [*, object, key | key_len] -> [* | flag]
# Whether the JSON object has a member KEY.
word key-of? json_get 0 != end

#array-has? [*, array, addr | len] -> [* | flag]
# Whether the JSON array holds the string.
word array-has?
    let a s n in
        0
        a json_len upto
            a swap json_at
            dup json_type JSON_STRING == if json_str s n streq or else drop end
        end
    end
end

#c-compiler [*] -> [*, addr, len | found]
# cc, gcc or clang, the first on PATH.
word c-compiler
    "cc" which if 1 ret end 2drop
    "gcc" which if 1 ret end 2drop
    "clang" which
end

#need [*, program | program_len] -> [*]
# Skips the test, "PROGRAM is not installed", unless the program is on
# PATH.
word need
    2dup have? if 2drop ret end
    " is not installed" str_cat skip-test
end

#sample-lines [*] -> [* | sl]
# The sample's lines (without its final newline).
word sample-lines
    sample
    while dup 0 > if 2dup + 1 - u8@ 10 == else 0 end do 1 - end
    10 split_char
end

#dedented-sample [*] -> [*, addr | len]
# The sample with the indentation of every line stripped.
word dedented-sample
    sample-lines
    let sl in
        "" sl strlist_len upto
            sl swap strlist_get
            while dup 0 > if over u8@ dup 32 == swap 9 == or else 0 end do 1 - swap 1 + swap end
            str_cat "\n" str_cat
        end
    end
end

test "the sample is formatted"
    sample format-text sample assert-str=
end

# ---------------------------------------------------------------------------
#  tree-sitter: the grammar (with node)
# ---------------------------------------------------------------------------

#grammar [*] -> [* | node]
# grammar.js evaluated with dsl-stub: the grammar as grammar.json.
word grammar
    "dsl.js" dsl-stub write-scratch
    let s sn in
        "node" cmd_new s sn cmd_arg "tree-sitter-l2/grammar.js" ed-path cmd_arg run
        code 0 != if "grammar.js did not load:\n" err str_cat fail-test end
        out json_parse
        dup 0 == if "grammar.js printed no JSON" fail-test end
    end
end

global __named
global __anon
global __fields

#walk-rule [* | rule] -> [*]
# Adds the node types and fields a rule names: strings are anonymous
# nodes, aliases named or anonymous ones, fields' names fields; tokens
# are not looked into.
word walk-rule
    let r in
        r "type" jstr
        let k kn in
            k kn "STRING" streq if __anon r "value" jstr add ret end
            k kn "TOKEN" streq k kn "IMMEDIATE_TOKEN" streq or if ret end
            k kn "ALIAS" streq if
                r "named" jget json_bool if __named else __anon end r "value" jstr add
                r "content" jget walk-rule ret
            end
            k kn "FIELD" streq if
                __fields r "name" jstr add
                r "content" jget walk-rule ret
            end
            k kn "SEQ" streq k kn "CHOICE" streq or if
                r "members" jget
                let m in m json_len upto m swap json_at walk-rule end end
                ret
            end
            r "content" json_get dup if walk-rule else drop end
        end
    end
end

#grammar-nodes [* | grammar] -> [*]
# The grammar's named node types (its rules and externals not starting
# with _), anonymous node types and field names, into __named, __anon and
# __fields.
word grammar-nodes
    strlist_new __named! strlist_new __anon! strlist_new __fields!
    let g in
        g "rules" jget
        let rules in
            rules json_len upto
                let i in
                    rules i json_key_at 2dup "_" starts_with? if 2drop else __named -rot add end
                    rules i json_at walk-rule
                end
            end
        end
        g "externals" jget
        let ext in
            ext json_len upto
                ext swap json_at "name" json_get
                dup if
                    dup json_type JSON_STRING == if
                        json_str 2dup "_" starts_with? if 2drop else __named -rot add end
                    else drop end
                else drop end
            end
        end
    end
end

#item [*, kind, kind_len, text | text_len] -> [* | node]
# A query token: {"k": KIND ("str" or "sym"), "v": TEXT}.
word item
    let k kn t tn in
        json_new_object "k" k kn json_new_str json_set "v" t tn json_new_str json_set
    end
end

#query-sym-end? [* | byte] -> [* | flag]
# Whether the byte ends a symbol of a query: white space, ( ) [ ] " or ;.
word query-sym-end?
    dup is_space? if drop 1 ret end
    dup 40 == over 41 == or over 91 == or over 93 == or over 34 == or swap 59 == or
end

#parse-query [*, text | text_len] -> [* | forms]
# The query as nested lists: a JSON array of items (see item) and lists,
# a list being an array whose first value is its opening "(" or "[" (the
# test fails when they are unbalanced).  Comments (; to the end of the
# line) are left out; a string's text is its JSON value.
word parse-query
    let t n in
        16 da_new json_new_array da_push 0
        with st i in
            while i @ n < do
                t i @ + u8@
                let c in
                    c 34 == if
                        # a string, up to its closing quote (with backslash
                        # escapes); an unclosed one is skipped
                        i @ 1 +
                        while dup n < if t over + u8@ 34 != else 0 end do
                            t over + u8@ 92 == if 2 + else 1 + end
                        end
                        dup n < if
                            t i @ + over i @ - 1 + json_parse
                            dup 0 == if "a query string is not JSON" fail-test end
                            json_str "str" 2swap item
                            st @ da_last swap json_push drop
                            1 + i swap !
                        else drop i @ 1 + i swap ! end
                    else
                        c 59 == if
                            while i @ n < if t i @ + u8@ 10 != else 0 end do i @ 1 + i swap ! end
                        else
                            c 40 == c 91 == or if
                                st @ json_new_array t i @ + 1 json_new_str json_push da_push drop
                                i @ 1 + i swap !
                            else
                                c 41 == c 93 == or if
                                    st @ da_len 2 < if "unbalanced query" fail-test end
                                    st @ da_pop
                                    let done in
                                        done json_len 0 == if "unbalanced query" fail-test end
                                        done 0 json_at
                                        dup json_type JSON_STRING != if "unbalanced query" fail-test end
                                        json_str c 41 == if "(" else "[" end streq not if
                                            "unbalanced query" fail-test
                                        end
                                        st @ da_last done json_push drop
                                    end
                                    drop
                                    i @ 1 + i swap !
                                else
                                    c is_space? if
                                        i @ 1 + i swap !
                                    else
                                        i @
                                        while dup n < if t over + u8@ query-sym-end? not else 0 end do 1 + end
                                        "sym" t i @ + 3 pick i @ - item
                                        st @ da_last swap json_push drop
                                        i swap !
                                    end
                                end
                            end
                        end
                    end
                end
            end
            st @ da_len 1 != if "unbalanced query" fail-test end
            st @ 0 da_get
        end
    end
end

global __qnodes
global __qstrings
global __qfields

#sym? [* | node] -> [* | flag]
# Whether the query value is a symbol item.
word sym?
    dup json_type JSON_OBJECT != if drop 0 ret end
    "k" json_get json_str "sym" streq
end

#query-walk [*, items | from] -> [*]
# Adds the node types (a list's head symbol, but `_` and predicates
# #...), anonymous strings and fields (NAME: and !NAME) the items from
# index FROM on use, into __qnodes, __qstrings and __qfields.
word query-walk
    with items i in
        while i @ items @ json_len < do
            items @ i @ json_at
            let it in
                it json_type JSON_ARRAY == if
                    it 0 json_at json_str "(" streq
                    it json_len 1 > if it 1 json_at sym? else 0 end
                    and if
                        it 1 json_at "v" json_get json_str
                        let h hn in
                            h hn "#" starts_with? not if
                                h hn "_" streq if
                                    it 1 query-walk
                                else
                                    __qnodes h hn add
                                    it 2 query-walk
                                end
                            end
                        end
                    else it 1 query-walk end
                else
                    it "v" json_get json_str
                    it "k" json_get json_str "str" streq if
                        __qstrings -rot add
                    else
                        2dup ":" ends_with? if
                            1 - __qfields -rot add
                        else
                            2dup "!" starts_with? if
                                1 - swap 1 + swap __qfields -rot add
                            else
                                2drop
                            end
                        end
                    end
                end
            end
            i @ 1 + i swap !
        end
    end
end

#sorted-files [*, dir, dir_len, ext | ext_len] -> [* | sl]
# The files of DIR (absolute) whose name ends with EXT, as absolute paths,
# in order.
word sorted-files
    let d dn e en in
        strlist_new
        d dn listdir
        dup 0 < if drop ret end
        let dl in
            dl dl_len upto
                dl swap dl_name
                2dup e en ends_with? if
                    d dn 2swap path_join strlist_push
                else 2drop end
            end
        end
        strlist_sort
    end
end

test "grammar.js loads and has the rules"
    "node" need
    grammar
    let g in
        g "name" jstr "l2" assert-str=
        g "word" jstr "word" assert-str=
        g "rules" jget
        let rules in
            "source_file word_definition asm_definition macro_definition quotation match_block match_arm import_statement extern_declaration callback_declaration struct_definition enum_definition variant_definition variant_case asm_operands string char number comment"
            32 split_char
            let names in
                strlist_new
                names strlist_len upto
                    names swap strlist_get 2dup rules -rot key-of? if 2drop else strlist_push end
                end
                # (the rules grammar.js does not define)
                " " join "" assert-str=
            end
        end
    end
end

test "the queries use the grammar's nodes"
    "node" need
    grammar grammar-nodes
    strlist_new
    "tree-sitter-l2/queries" ed-path ".scm" sorted-files
    with probs queries in
        queries @ strlist_len 0 assert>
        queries @ strlist_len upto
            queries @ swap strlist_get
            let q qn in
                strlist_new __qnodes! strlist_new __qstrings! strlist_new __qfields!
                q qn read-file parse-query 0 query-walk
                q qn path_base
                let b bn in
                    probs b bn " unknown node types" str_cat __qnodes @ __named @ minus problem
                    probs b bn " unknown anonymous nodes" str_cat __qstrings @ __anon @ minus problem
                    probs b bn " unknown fields" str_cat __qfields @ __fields @ minus problem
                end
            end
        end
        probs @ "\n" join "" assert-str=
    end
end

#word-byte? [* | byte] -> [* | flag]
# Whether the byte is a letter, a digit or _ (\w).
word word-byte? dup is_alnum? swap 95 == or end

#word-end [*, text, text_len | i] -> [* | j]
# Where the run of word bytes from i ends.
word word-end
    let t n i in
        i while dup n < if t over + u8@ word-byte? else 0 end do 1 + end
    end
end

#tree-names [*, text | text_len] -> [*]
# Adds to __qnodes the words right after a "(" in the text (\((\w+)),
# and to __qfields those right before a ":" ((\w+):).
word tree-names
    let t n in
        0
        while dup n < do
            dup t + u8@ 40 == if
                1 + t n 2 pick word-end
                let s j in
                    j s > if __qnodes t s + j s - add end
                    j
                end
            else 1 + end
        end
        drop
        0
        while dup n < do
            dup t + u8@ word-byte? if
                t n 2 pick word-end
                let s j in
                    j n < if t j + u8@ 58 == else 0 end
                    if
                        __qfields t s + j s - add
                    end
                    j
                end
            else 1 + end
        end
        drop
    end
end

#rule-line? [*, line, line_len | byte] -> [* | flag]
# Whether the line is three or more of the byte and nothing else.
word rule-line?
    let a n b in
        n 3 < if 0 ret end
        1 n upto a + u8@ b == and end
    end
end

test "the corpus names the grammar's nodes"
    "node" need
    grammar grammar-nodes
    __named "ERROR" add
    strlist_new
    "tree-sitter-l2/test/corpus" ed-path ".txt" sorted-files
    with probs corpus in
        corpus @ strlist_len 0 assert>
        corpus @ strlist_len upto
            corpus @ swap strlist_get
            let c cn in
                strlist_new __qnodes! strlist_new __qfields!
                # (each tree: after a line of ---, up to a line of ===)
                c cn read-file lines 0
                with sl inside in
                    sl @ strlist_len upto
                        sl @ swap strlist_get
                        2dup 45 rule-line? if
                            2drop 1 inside swap !
                        else
                            2dup 61 rule-line? if
                                2drop 0 inside swap !
                            else
                                inside @ if
                                    tree-names
                                else
                                    2drop
                                end
                            end
                        end
                    end
                end
                c cn path_base
                let b bn in
                    probs b bn " unknown node types" str_cat __qnodes @ __named @ minus problem
                    probs b bn " unknown fields" str_cat __qfields @ __fields @ minus problem
                end
            end
        end
        probs @ "\n" join "" assert-str=
    end
end

# ---------------------------------------------------------------------------
#  tree-sitter: the external scanner (with a C compiler)
# ---------------------------------------------------------------------------

test "the scanner compiles cleanly"
    c-compiler not if "no C compiler" skip-test end
    let cc ccn in
        "tree_sitter" scratch-path mkdir_p drop
        "tree_sitter/parser.h" tslexer-stub write-scratch 2drop
        cc ccn cmd_new "-std=c11" cmd_arg "-Wall" cmd_arg "-Wextra" cmd_arg "-Werror" cmd_arg
        "-c" cmd_arg "-I" cmd_arg scratch cmd_arg "tree-sitter-l2/src/scanner.c" ed-path cmd_arg
        "-o" cmd_arg "scanner.o" scratch-path cmd_arg run
        code 0 assert=
        code 0 != if err fail-test end
    end
end

# ---------------------------------------------------------------------------
#  tree-sitter: the CLI (generate, the corpus, the repository's files)
# ---------------------------------------------------------------------------

#broken-on-purpose? [*, rel | rel_len] -> [* | flag]
# Whether the file (a path from the root) is written to fail: it parses
# with errors on purpose.
word broken-on-purpose?
    let r rn in
        r rn "tools/diagnostic_cases/" starts_with?
        r rn "tests/general/if_missing_definition_end.sl" starts_with? or
        r rn "tests/general/py_definition_rejected.sl" starts_with? or
    end
end

global __copy_from
global __copy_fromn
global __copy_to
global __copy_ton

#__copy_visit [*, path, path_len | type] -> [*]
# walk's callback for copy-tree: makes the directory or copies the file,
# leaving out node_modules and build (and what is in them).
word __copy_visit
    let p pn type in
        p pn __copy_fromn @ /rest
        let r rn in
            "/" r rn str_cat "/" str_cat
            2dup "/node_modules/" contains? -rot "/build/" contains? or if ret end
            __copy_to @ __copy_ton @ r rn str_cat
            type DT_DIR == if mkdir_p drop else p pn 2swap copy_file ignore end
        end
    end
end

#copy-tree [*, from, from_len, to | to_len] -> [*]
# Copies the directory FROM to TO (made), without node_modules and build
# directories (shutil.copytree with ignore_patterns).
word copy-tree
    2dup mkdir_p drop
    __copy_ton! __copy_to! __copy_fromn! __copy_from!
    __copy_from @ __copy_fromn @ q( __copy_visit ) walk ignore
end

#ts-dir [*] -> [*, addr | len]
# A copy of the grammar in the scratch directory, where `tree-sitter
# generate` has run (so the generated parser stays out of the source
# tree): its path; the test fails when generate fails or reports a
# conflict.
word ts-dir
    "tree-sitter-l2" scratch-path
    let d dn in
        "tree-sitter-l2" ed-path d dn copy-tree
        "tree-sitter" cmd_new "generate" cmd_arg d dn cmd_cwd 600000 cmd_timeout run
        code 0 assert=
        code 0 != if err fail-test end
        d dn
    end
end

@timeout 900000
test "tree-sitter generate"
    "tree-sitter" need
    ts-dir 2drop
    err to_lower "conflict" assert-not-contains
end

@timeout 900000
test "tree-sitter test: the corpus"
    "tree-sitter" need
    ts-dir
    let d dn in
        "tree-sitter" cmd_new "test" cmd_arg d dn cmd_cwd 600000 cmd_timeout run
        code 0 assert=
        code 0 != if out+err fail-test end
    end
end

test "tree-sitter indents: elif and else are branches of the if block"
    "tree-sitter-l2/queries/indents.scm" ed-path read-file
    2dup "(if_block)" assert-contains
    2dup "\"elif\"" assert-contains
    "\"else\"" assert-contains
end

@timeout 900000
test "tree-sitter parse: the sample's elif chains are one if block"
    "tree-sitter" need
    ts-dir
    let d dn in
        "sample.sl" sample write-scratch
        let sp spn in
            "tree-sitter" cmd_new "parse" cmd_arg sp spn cmd_arg d dn cmd_cwd 120000 cmd_timeout run
            code 0 assert=
            code 0 != if err fail-test end
            out "ERROR" assert-not-contains
            out "MISSING" assert-not-contains
            out "elif_clause" assert-contains
        end
    end
end

global __sl_files

#__sl_visit [*, path, path_len | type] -> [*]
# walk's callback: keeps a .sl file (a copy of its path) outside
# node_modules.
word __sl_visit
    DT_REG != if 2drop ret end
    2dup ".sl" ends_with? not if 2drop ret end
    2dup "/node_modules/" contains? if 2drop ret end
    str_copy __sl_files @ -rot strlist_push __sl_files!
end

#repository-sl-files [*] -> [* | sl]
# Every .sl file of the repository but those in build/, .claude/ and
# .git/ at its root and in node_modules directories, as absolute paths,
# in order.
word repository-sl-files
    strlist_new __sl_files!
    root listdir
    let dl in
        dl dl_len upto
            dl swap dl_name
            let nm nmn in
                nm nmn "build" streq nm nmn ".claude" streq or nm nmn ".git" streq or not if
                    nm nmn root-path
                    2dup is_dir? if q( __sl_visit ) walk ignore else DT_REG __sl_visit end
                end
            end
        end
    end
    __sl_files @ strlist_sort
end

@timeout 1800000
test "tree-sitter parse: the repository's sources"
    "tree-sitter" need
    ts-dir
    strlist_new repository-sl-files
    with d dn failures files in
        files @ strlist_len upto
            files @ swap strlist_get
            let p pn in
                p pn root nip 1 + /rest
                let r rn in
                    r rn broken-on-purpose? not if
                        "tree-sitter" cmd_new "parse" cmd_arg "--quiet" cmd_arg p pn cmd_arg
                        d @ dn @ cmd_cwd 120000 cmd_timeout run
                        code 0 != out "ERROR" contains? or out "MISSING" contains? or if
                            failures r rn add
                        end
                    end
                end
            end
        end
        # (the files that did not parse)
        failures @ "\n" join "" assert-str=
    end
end

# ---------------------------------------------------------------------------
#  VS Code
# ---------------------------------------------------------------------------

#vscode-path [*, rel | rel_len] -> [*, addr | len]
# editors/vscode/REL, absolute.
word vscode-path "vscode" ed-path 2swap path_join end

#find-by [*, array, key, key_len, value | value_len] -> [* | node]
# The first object of the array whose member KEY is the string VALUE (the
# test fails when there is none).
word find-by
    let a k kn v vn in
        a json_len upto
            a swap json_at
            dup k kn json_get
            dup if dup json_type JSON_STRING == if json_str v vn streq else drop 0 end else drop 0 end
            if ret end drop
        end
        "no entry with " k kn str_cat " " str_cat v vn str_cat fail-test 0
    end
end

test "VS Code: the manifest"
    "package.json" vscode-path json-file
    let manifest in
        manifest "contributes" jget
        let contributes in
            contributes "languages" jget "id" "l2" find-by
            let lang in
                lang "extensions" jget ".sl" array-has? assert-true
                lang "configuration" jstr vscode-path is_file? assert-true
            end
            contributes "grammars" jget "language" "l2" find-by
            let g in
                g "scopeName" jstr "source.l2" assert-str=
                g "path" jstr vscode-path is_file? assert-true
            end
            contributes "snippets" json_get
            dup 0 == if drop json_new_array end
            let snippets in
                snippets json_len upto
                    snippets swap json_at "path" jstr
                    let s sn in
                        s sn vscode-path is_file? assert-true
                        s sn vscode-path json-file drop
                    end
                end
            end
            manifest "main" jstr vscode-path is_file? assert-true
            manifest "activationEvents" jget "onLanguage:l2" array-has? assert-true
            contributes "configuration" jget "properties" jget "l2.serverCommand" jget
            "default" jstr "l2" assert-str=
            # (nothing from npm: `l2 editor vscode` packs these files alone)
            manifest "dependencies" key-of? assert-false
            contributes "commands" json_get
            dup 0 == if drop 0 else "command" "l2.restartServer" find-by end
            0 assert!=
            contributes "breakpoints" jget "language" "l2" find-by 0 assert!=
            manifest "activationEvents" jget "onDebug" array-has? assert-true
            contributes "debuggers" jget "type" "l2" find-by
            let d in
                d "configurationAttributes" jget "launch" jget "properties" jget "program" jget drop
                d "initialConfigurations" jget "request" "launch" find-by "program" jstr "${file}" assert-str=
            end
        end
    end
end

# The extension with a stand-in for VS Code: what F5 gives without a
# launch.json, what is started for it, and the list of processes.
test "VS Code: the debugger"
    "node" need
    "node" cmd_new "-e" cmd_arg "
const Module = require('module'), load = Module._load, got = {};
class Client { constructor() {} async start() {} async stop() {} dispose() {} }
const settings = { get: (k, d) => k === 'serverCommand' ? '/opt/l2' : d };
const any = () => ({ dispose() {} });
const vscode = {
  workspace: { getConfiguration: () => settings, onDidChangeConfiguration: any },
  window: {
    createOutputChannel: any, activeTextEditor: { document: { languageId: 'l2', fileName: '/w/a.sl' } },
    showQuickPick: async (l) => l.find((i) => i.description === String(process.pid)),
  },
  commands: { registerCommand: (n, f) => { got[n] = f; } },
  debug: {
    registerDebugConfigurationProvider: (t, p) => { got.provider = p; },
    registerDebugAdapterDescriptorFactory: (t, f) => { got.factory = f; },
  },
  DebugAdapterExecutable: class { constructor(c, a) { this.line = [c, ...a].join(' '); } },
};
Module._load = (n, ...r) => n === 'vscode' ? vscode : n === './client' ? { Client } : load(n, ...r);
require(process.argv[1]).activate({ subscriptions: [] }).then(async () => {
  const c = got.provider.resolveDebugConfiguration(undefined, {});
  console.log(c.type, c.request, c.program, c.cwd);
  console.log(got.provider.resolveDebugConfiguration({ uri: { fsPath: '/w' } }, { type: 'l2', request: 'launch', program: 'b' }).cwd);
  console.log(got.factory.createDebugAdapterDescriptor().line);
  console.log(await got['l2.pickProcess']() === String(process.pid));
});
" cmd_arg "extension.js" vscode-path cmd_arg run ok
    out "l2 launch /w/a.sl /w\n/w\n/opt/l2 db --dap\ntrue\n" assert-str=
end

test "VS Code: no node_modules in the tree"
    "git" cmd_new "ls-files" cmd_arg "editors" cmd_arg root cmd_cwd run
    out "node_modules/" assert-not-contains
end

#onig>re [*, pattern | pattern_len] -> [*, addr, len | ok]
# The pattern for regex.sl (Python's re syntax), or ok 0 when it uses
# Oniguruma syntax re has no equivalent for (\G \K \g \k \p{ (?~): named groups (?<name> as
# (?P<name>, \h and \H as hexadecimal digits and their complement, \z as
# \Z.
word onig>re
    let p pn in
        p pn "\\G" contains? p pn "\\K" contains? or p pn "\\g" contains? or
        p pn "\\k" contains? or p pn "\\p{" contains? or p pn "(?~" contains? or
        if "" 0 ret end
        pn 8 + strbuf_new 0
        with sb i in
            while i @ pn < do
                p i @ + pn i @ - "(?<" starts_with?
                i @ 3 + pn < and if p i @ + 3 + u8@ dup is_alpha? swap 95 == or else 0 end
                if
                    p pn i @ 4 + word-end
                    let j in
                        j pn < if p j + u8@ 62 == else 0 end
                        if
                            sb @ "(?P<" strbuf_append p i @ + 3 + j i @ - 3 - strbuf_append
                            ">" strbuf_append drop
                            j 1 + i swap !
                        else
                            sb @ p i @ + u8@ strbuf_append_char drop i @ 1 + i swap !
                        end
                    end
                else
                    sb @ p i @ + u8@ strbuf_append_char drop i @ 1 + i swap !
                end
            end
            sb @ strbuf_detach
        end
        "\\h" "[0-9A-Fa-f]" replace "\\H" "[^0-9A-Fa-f]" replace "\\z" "\\Z" replace 1
    end
end

#re-run [* | request] -> [* | response]
# regex.sl on the request, {"compile": [PATTERN...], "search":
# [[PATTERN, TEXT]...]}: {"compile": [null or the error...], "search":
# [true or false...]} (regex_compile, regex_search).
word re-run
    json_new_object "compile" json_new_array json_set "search" json_new_array json_set
    let req out in
        req "compile" json_get
        let cs in
            cs json_len upto
                cs swap json_at json_str 0 regex_compile
                dup 0 == if
                    drop regex_error json_new_str
                else
                    regex_free json_new_null
                end
                out "compile" json_get swap json_push drop
            end
        end
        req "search" json_get
        let ss in
            ss json_len upto
                ss swap json_at
                let pair in
                    pair 0 json_at json_str 0 regex_compile
                    dup 0 == if
                        drop 0
                    else
                        dup pair 1 json_at json_str regex_search swap regex_free
                    end
                    json_new_bool
                    out "search" json_get swap json_push drop
                end
            end
        end
        out
    end
end

#re-request [*] -> [* | request]
# An empty request for re-run.
word re-request
    json_new_object "compile" json_new_array json_set "search" json_new_array json_set
end

#re-compile [*, request, pattern | pattern_len] -> [*]
# Adds a pattern to compile to the request.
word re-compile
    json_new_str swap "compile" json_get swap json_push drop
end

#re-search [*, request, pattern, pattern_len, text | text_len] -> [*]
# Adds a search of the pattern in the text to the request.
word re-search
    let r p pn t tn in
        r "search" json_get json_new_array p pn json_new_str json_push
        t tn json_new_str json_push json_push drop
    end
end

#mismatches [*, found, from, lines | want] -> [*, addr | len]
# The lines whose search result (the JSON booleans of FOUND from index
# FROM on, one a line) is not WANT, separated by " | ".
word mismatches
    let f from sl want in
        strlist_new
        sl strlist_len upto
            let i in
                f from i + json_at json_bool 0 != want != if sl i strlist_get strlist_push end
            end
        end
        " | " join
    end
end

test "VS Code: the language configuration"
    "language-configuration.json" vscode-path json-file
    let config in
        config "comments" jget "lineComment" jstr "#" assert-str=
        config "indentationRules" jget
        let rules in
            rules "increaseIndentPattern" jstr rules "decreaseIndentPattern" jstr
            let inc incn dec decn in
                re-request
                let req in
                    # both convert and compile
                    inc incn onig>re assert-true req -rot re-compile
                    dec decn onig>re assert-true req -rot re-compile
                    # lines that open a block, lines that do not; lines that
                    # close one, lines that do not
                    "word main\n    dup 0 < if\n    else dup 0 == if\n    elif dup 0 == if\nmacro twice (x)\n    10 for\n    with a b in\n    match\nstruct Point\nenum Kw if\nvariant Shape\nbits P\nformat Chunk big\ngrammar G\n:asm raw {\n    begin"
                    10 split_char
                    "word cr 10 putc end\n    1 if 2 else 3 end drop\n# word comment\n    \"if\" puts\n    r@ puti\nenum Color red green end\nbits P a end # x\n    bits x +\nformat A field x u8 end\n    format puts\n    grammar puts\ninline word sign match [0] => 0 [_] => -1 end end"
                    10 split_char
                    "end\n    end\n    else\n    elif\nagain\n;\n} ;\n    else dup 0 == if\n    elif dup 0 == if"
                    10 split_char
                    "    endian\n    1 if 2 end\nword end-of"
                    10 split_char
                    let opens others closes rest in
                        opens strlist_len upto req inc incn opens 4 pick strlist_get re-search drop end
                        others strlist_len upto req inc incn others 4 pick strlist_get re-search drop end
                        closes strlist_len upto req dec decn closes 4 pick strlist_get re-search drop end
                        rest strlist_len upto req dec decn rest 4 pick strlist_get re-search drop end
                        req re-run
                        let res in
                            res "compile" jget 0 json_at json_type JSON_NULL assert=
                            res "compile" jget 1 json_at json_type JSON_NULL assert=
                            res "search" jget
                            let found in
                                # (the lines whose result is not the expected one)
                                found 0 opens 1 mismatches "" assert-str=
                                found opens strlist_len others 0 mismatches "" assert-str=
                                found opens strlist_len others strlist_len + closes 1 mismatches
                                "" assert-str=
                                found opens strlist_len others strlist_len + closes strlist_len +
                                rest 0 mismatches "" assert-str=
                            end
                        end
                    end
                end
            end
        end
    end
end

global __tm_wheres
global __tm_patterns
global __tm_includes

#textmate-regexes [*, node, where | where_len] -> [*]
# Adds the grammar's regexes (the string values of match, begin, end and
# while members, anywhere) and where they are ($.repository.x.match) to
# __tm_patterns and __tm_wheres, and the include members' strings to
# __tm_includes.
word textmate-regexes
    let n w wn in
        n json_type JSON_OBJECT == if
            n json_len upto
                let i in
                    n i json_key_at n i json_at
                    let k kn v in
                        w wn "." str_cat k kn str_cat
                        let at atn in
                            k kn "match" streq k kn "begin" streq or k kn "end" streq or
                            k kn "while" streq or v json_type JSON_STRING == and if
                                __tm_wheres at atn add
                                __tm_patterns v json_str add
                            else
                                k kn "include" streq v json_type JSON_STRING == and if
                                    __tm_includes v json_str add
                                end
                                v at atn textmate-regexes
                            end
                        end
                    end
                end
            end
        else
            n json_type JSON_ARRAY == if
                n json_len upto
                    let i in
                        n i json_at w wn "[" str_cat i int>s str_cat "]" str_cat textmate-regexes
                    end
                end
            end
        end
    end
end

test "VS Code: the TextMate grammar"
    "syntaxes/l2.tmLanguage.json" vscode-path json-file
    let g in
        g "scopeName" jstr "source.l2" assert-str=
        g "repository" json_get dup 0 == if drop json_new_object end
        strlist_new __tm_wheres! strlist_new __tm_patterns! strlist_new __tm_includes!
        g "$" textmate-regexes
        let repo in
            # (includes of repository entries it does not have)
            strlist_new
            __tm_includes @ strlist_len upto
                __tm_includes @ swap strlist_get
                2dup "#" starts_with? if
                    2dup 1 /rest repo -rot key-of? if 2drop else strlist_push end
                else 2drop end
            end
            " " join "" assert-str=
        end
        # every pattern that converts compiles
        re-request strlist_new strlist_new
        with req wheres pats in
            __tm_patterns @ strlist_len upto
                let i in
                    __tm_patterns @ i strlist_get onig>re if
                        2dup req @ -rot re-compile
                        pats -rot add
                        wheres __tm_wheres @ i strlist_get add
                    else 2drop end
                end
            end
            req @ re-run "compile" jget
            let res in
                strlist_new 0
                pats @ strlist_len upto
                    let i in
                        res i json_at dup json_type JSON_NULL == if
                            drop 1 +
                        else
                            json_str
                            let e en in
                                swap wheres @ i strlist_get ": " str_cat pats @ i strlist_get str_cat
                                ": " str_cat e en str_cat strlist_push swap
                            end
                        end
                    end
                end
                let failures compiled in
                    # (the patterns regex.sl refuses)
                    failures "\n" join "" assert-str=
                    compiled 20 assert>
                end
            end
        end
    end
end

test "VS Code: the extension's script parses"
    "node" need
    "node" cmd_new "--check" cmd_arg "extension.js" vscode-path cmd_arg run ok
    "node" cmd_new "--check" cmd_arg "client.js" vscode-path cmd_arg run ok
end

#vscode-stub [*] -> [*, addr | len]
# Runs the extension (node stub.js EXTENSION L2LSP ARG...) against the real
# server, with a stand-in for VS Code's API: a document with an error is
# opened, hovered, asked for its symbols, corrected, and the extension
# stopped.  A line for each step.
word vscode-stub
    "'use strict';
const Module = require('module');
const [extension, command, ...args] = process.argv.slice(2);
const made = (...names) => class { constructor(...a) { names.forEach((n, i) => { this[n] = a[i]; }); } };
const event = () => { const on = new Set(); const f = (h) => { on.add(h); return { dispose: () => on.delete(h) }; }; f.fire = (e) => on.forEach((h) => h(e)); return f; };
const providers = {}, documents = [], commands = {};
let shown = null;
const config = { serverCommand: command, serverArgs: args };
const register = (name) => (selector, provider) => { providers[name] = provider; return { dispose: () => delete providers[name] }; };
const vscode = {
  Position: made('line', 'character'), Range: made('start', 'end'), Location: made('uri', 'range'),
  TextEdit: made('range', 'newText'), Diagnostic: made('range', 'message', 'severity'), Hover: made('contents', 'range'),
  MarkdownString: made('value'), SemanticTokensLegend: made('types', 'modifiers'), SemanticTokens: made('data'),
  DocumentSymbol: made('name', 'detail', 'kind', 'range', 'selectionRange'), CodeActionKind: { QuickFix: 'quickfix' },
  SymbolInformation: made('name', 'kind', 'containerName', 'location'),
  CompletionItem: made('label', 'kind'), CompletionList: made('items', 'isIncomplete'), SnippetString: made('value'),
  Uri: { parse: (s) => ({ scheme: s.split(':')[0], toString: () => s }) },
  commands: { registerCommand: (name, run) => { commands[name] = run; return { dispose() {} }; } },
  debug: { registerDebugConfigurationProvider: () => ({ dispose() {} }), registerDebugAdapterDescriptorFactory: () => ({ dispose() {} }) },
  window: {
    createOutputChannel: () => ({ append() {}, appendLine() {}, dispose() {} }),
    showErrorMessage: (text) => console.log('error: ' + text),
  },
  workspace: {
    textDocuments: documents,
    getConfiguration: () => ({ get: (key, other) => (key in config ? config[key] : other) }),
    onDidOpenTextDocument: event(), onDidChangeTextDocument: event(), onDidSaveTextDocument: event(),
    onDidCloseTextDocument: event(), onDidChangeConfiguration: event(),
  },
  languages: new Proxy({
    match: (selector, document) => (document.languageId === 'l2' ? 10 : 0),
    createDiagnosticCollection: () => ({ set: (uri, list) => { if (shown) { shown(list); } }, delete() {}, clear() {}, dispose() {} }),
  }, { get: (own, name) => own[name] || register(name) }),
};
const load = Module._load;
Module._load = (name, ...rest) => (name === 'vscode' ? vscode : load(name, ...rest));
const { activate, deactivate } = require(extension);
const diagnosed = () => new Promise((resolve) => { shown = resolve; });
(async () => {
  let text = 'import stdlib.sl\\n\\n#twice [* | n] -> [* | n]\\n# Two of n.\\nword twice 2 * end\\n\\nword main 4 twcie puti 0 end\\n';
  const document = { uri: vscode.Uri.parse('file://' + process.cwd() + '/vs.sl'), languageId: 'l2', version: 1, getText: () => text };
  documents.push(document);
  let answer = diagnosed();
  await activate({ subscriptions: [] });
  let list = await answer;
  console.log('diagnostics: ' + list.length + ' severity ' + list[0].severity + ' line ' + list[0].range.start.line + ' ' + list[0].message);
  const hover = await providers.registerHoverProvider.provideHover(document, new vscode.Position(4, 6));
  console.log('hover: ' + /Two of n/.test(hover.contents.value));
  const symbols = await providers.registerDocumentSymbolProvider.provideDocumentSymbols(document);
  console.log('symbols: ' + symbols.map((s) => s.name).join(' '));
  const items = await providers.registerCompletionItemProvider.provideCompletionItems(document, new vscode.Position(6, 14));
  console.log('completion: ' + items.items.some((i) => i.label === 'twice'));
  answer = diagnosed();
  text = text.replace('twcie', 'twice');
  document.version = 2;
  const change = new vscode.Range(new vscode.Position(6, 12), new vscode.Position(6, 17));
  vscode.workspace.onDidChangeTextDocument.fire({ document, contentChanges: [{ range: change, text: 'twice' }] });
  console.log('corrected: ' + (await answer).length);
  await commands['l2.restartServer']();
  console.log('restarted: ' + ('registerHoverProvider' in providers));
  await deactivate();
  console.log('stopped: ' + Object.keys(providers).length);
  config.serverCommand = '/no/such/l2';
  await commands['l2.restartServer']();
})().catch((err) => { console.log('failed: ' + err.stack); process.exit(1); });
"
end

test "VS Code: the client and the language server"
    "node" need
    "stub.js" vscode-stub write-scratch
    let s sn in
        "node" cmd_new s sn cmd_arg "extension.js" vscode-path cmd_arg
        l2lsp-path cmd_arg "--root" cmd_arg root cmd_arg "--compiler" cmd_arg compiler-path cmd_arg
        scratch cmd_cwd 120000 cmd_timeout run ok
    end
    out "diagnostics: 1 severity 0 line 6 " assert-contains
    out "hover: true\nsymbols: twice main\ncompletion: true\ncorrected: 0\nrestarted: true\nstopped: 0\nerror: L2: could not start the language server (/no/such/l2" assert-contains
end

# ---------------------------------------------------------------------------
#  Vim and Neovim
# ---------------------------------------------------------------------------
#
# The runtime files (editors/vim) in an editor: vim-run runs the editor
# once (before-all, in the runner) on vim-checks; the tests read what it
# left in its directory.

#indent-files [*] -> [* | sl]
# The formatted repository files the indentation is compared on.
word indent-files
    "stdlib/core.sl stdlib/str.sl stdlib/mem.sl stdlib/json.sl stdlib/gen.sl stdlib/arr.sl stdlib/hashmap.sl libs/fn.sl examples/snake.sl stdlib/ini.sl stdlib/test.sl tools/l2tests/support.sl tools/l2tests/test_tui.sl tests/general/except_try_catch.sl tests/general/except_finally_defer.sl tests/defer_test.sl tests/general/evloop_watch_child_fd.sl tests/general/evloop_accuracy_async.sl stdlib/evloop.sl tests/general/import_helpers/variant_cases.sl"
    32 split_char
end

#probes [*] -> [* | sl]
# Where to look at the highlighting: lines "NEEDLE\tOFFSET\tGROUP": the
# text to find in the sample, the offset from its first character and
# the syntax group expected there.
word probes
    strlist_new
    "only contains?\t0\tl2ImportOnly" strlist_push
    "only contains?\t5\tl2ImportName" strlist_push
    "private\t0\tl2Keyword" strlist_push
    "let n:int\t4\tl2Local" strlist_push
    "let n:int\t6\tl2LocalKind" strlist_push
    "as Fd\t0\tl2Keyword" strlist_push
    "as Fd\t3\tl2TypeName" strlist_push
    "returns-twice\t0\tl2Modifier" strlist_push
    "word classify\t0\tl2Define" strlist_push
    "word classify\t5\tl2DefName" strlist_push
    "# a comment\t0\tl2Comment" strlist_push
    "#classify\t0\tl2EffectComment" strlist_push
    "\"negative\"\t1\tl2String" strlist_push
    "< if\t2\tl2Conditional" strlist_push
    "elif dup 10\t0\tl2Conditional" strlist_push
    "10 for\t3\tl2Repeat" strlist_push
    "mov rax\t0\tl2AsmBody" strlist_push
    "`$x\t1\tl2Splice" strlist_push
    "`$x\t4\tl2Quotation" strlist_push
    "4096\t0\tl2Number" strlist_push
    "import stdlib\t0\tl2Include" strlist_push
    "import stdlib\t7\tl2ImportPath" strlist_push
    "macro twice\t6\tl2MacroName" strlist_push
    "(x)\t1\tl2Param" strlist_push
    "with a b\t5\tl2Local" strlist_push
    "struct Point\t7\tl2TypeName" strlist_push
    "Row.cells@[]\t11\tl2ArrayWord" strlist_push
    "enum Key\t0\tl2Structure" strlist_push
    "enum Key\t5\tl2TypeName" strlist_push
    "enum Side\t0\tl2Structure" strlist_push
    "bits Perm\t0\tl2Structure" strlist_push
    "case dot\t0\tl2Field" strlist_push
    "case dot\t5\tl2ConstName" strlist_push
    "labs(\t0\tl2CFunction" strlist_push
end

#probe [*, sl | i] -> [*, needle, needle_len, line, col, group | group_len]
# A probe: its text, the line and column (1-based) it is at in the sample
# (the first line holding the text; the test fails when none does) and
# the group expected.
word probe
    strlist_get 9 split_char
    let parts in
        parts 0 strlist_get parts 1 strlist_get parse_int drop
        let nd ndn off in
            sample-lines
            let sl in
                0 0
                sl strlist_len upto
                    let i in
                        dup 0 == if
                            sl i strlist_get nd ndn index_of
                            dup 0 >= if nip nip i 1 + swap 1 + else drop end
                        end
                    end
                end
                over 0 == if "the sample has no " nd ndn str_cat fail-test end
                let line col in
                    nd ndn line col off + parts 2 strlist_get
                end
            end
        end
    end
end

global __vim_dir
global __vim_dirn
global __nvim_dir
global __nvim_dirn

#editor-dir! [*, editor, editor_len, dir | dir_len] -> [*]
# Keeps the directory vim-run left for the editor.
word editor-dir!
    let e en d dn in
        e en "vim" streq if
            d __vim_dir! dn __vim_dirn!
        else
            d __nvim_dir! dn __nvim_dirn!
        end
    end
end

#editor-dir@ [*, editor | editor_len] -> [*, addr | len]
# The directory vim-run left for the editor ("" before it ran).
word editor-dir@
    "vim" streq if __vim_dir @ __vim_dirn @ else __nvim_dir @ __nvim_dirn @ end
end

#vim-run [*, editor | editor_len] -> [*]
# Runs the editor (vim or nvim) on vim-checks, in a directory of its own
# in the scratch directory: the sample, the sample without indentation,
# the formatted repository files (inN.sl), the probes; it writes
# result.txt (KEY=VALUE and "syn LINE:COL GROUPS" lines), reindented.sl,
# typed.sl and outN.sl; its stderr is kept in stderr.txt.  Nothing when
# the editor is not installed or has run in this process.
word vim-run
    let e en in
        e en have? not if ret end
        e en editor-dir@ nip if ret end
        e en scratch-path
        let d dn in
            d dn mkdir_p drop
            d dn "sample.sl" path_join sample file_write ignore
            d dn "dedented.sl" path_join dedented-sample file_write ignore
            d dn "check.vim" path_join vim-checks file_write ignore
            # the probes' places, as [[LINE, COL], ...]
            probes strlist_new
            with ps places in
                ps @ strlist_len upto
                    ps @ swap probe
                    let nd ndn line col g gn in
                        places "[" line int>s str_cat ", " str_cat col int>s str_cat "]" str_cat add
                    end
                end
                "[" places @ ", " join str_cat "]" str_cat
            end
            # the repository's files, formatted, as [['inN.sl', 'outN.sl'], ...]
            indent-files strlist_new
            with fs pairs in
                fs @ strlist_len upto
                    let i in
                        d dn "in" i int>s str_cat ".sl" str_cat path_join
                        2dup fs @ i strlist_get root-path read-file format-text file_write ignore
                        d dn "out" i int>s str_cat ".sl" str_cat path_join
                        let src srcn dst dstn in
                            pairs "['" src srcn str_cat "', '" str_cat dst dstn str_cat "']" str_cat add
                        end
                    end
                end
                "[" pairs @ ", " join str_cat "]" str_cat
            end
            let pl pln fl fln in
                e en cmd_new "-Nu" cmd_arg "NONE" cmd_arg "-i" cmd_arg "NONE" cmd_arg "-n" cmd_arg "-es" cmd_arg
                "--cmd" cmd_arg "set rtp^=" "vim" ed-path str_cat cmd_arg
                "--cmd" cmd_arg "filetype plugin indent on" cmd_arg
                "--cmd" cmd_arg "syntax on" cmd_arg
                "l2_sample sample.sl l2_dedented dedented.sl l2_reindented reindented.sl l2_typed typed.sl l2_result result.txt"
                32 split_char
                let settings in
                    settings strlist_len 2 / upto
                        let cmd i in
                            cmd "--cmd" cmd_arg
                            "let g:" settings i 2 * strlist_get str_cat " = '" str_cat
                            d dn settings i 2 * 1 + strlist_get path_join str_cat "'" str_cat cmd_arg
                        end
                    end
                end
                "--cmd" cmd_arg "let g:l2_probes = " pl pln str_cat cmd_arg
                "--cmd" cmd_arg "let g:l2_files = " fl fln str_cat cmd_arg
                "-S" cmd_arg d dn "check.vim" path_join cmd_arg
                "" cmd_stdin 300000 cmd_timeout run
            end
            d dn "stderr.txt" path_join err file_write ignore
            e en d dn "" str_cat editor-dir!
        end
    end
end

#vim-dir [*, editor | editor_len] -> [*, addr | len]
# The directory vim-run left for the editor (it runs now when the runner
# did not run it); the test is skipped when the editor is not installed.
word vim-dir
    let e en in
        e en have? not if e en " is not installed" str_cat skip-test end
        e en vim-run
        e en editor-dir@
    end
end

#vim-file [*, editor, editor_len, name | name_len] -> [*, addr, len | found]
# A file vim-run's editor wrote.
word vim-file
    2swap vim-dir 2swap path_join file_read
end

#vim-stderr [*, editor | editor_len] -> [*, addr | len]
# What the editor wrote on stderr.
word vim-stderr "stderr.txt" vim-file drop end

#vim-result [*, editor | editor_len] -> [* | sl]
# The lines of result.txt (none when the editor did not write it).
word vim-result
    "result.txt" vim-file if lines else 2drop strlist_new end
end

#vim-value [*, editor, editor_len, key | key_len] -> [*, addr | len]
# The value of the result's first KEY=VALUE line (the test fails when it
# has none).
word vim-value
    let e en k kn in
        k kn "=" str_cat
        let p pn in
            e en vim-result
            let sl in
                sl strlist_len upto
                    sl swap strlist_get
                    2dup p pn starts_with? if pn /rest ret end 2drop
                end
                "no " k kn str_cat " in the result (" str_cat e en vim-stderr str_cat ")" str_cat
                fail-test ""
            end
        end
    end
end

suite "vim"

before-all "vim" vim-run "nvim" vim-run end

test-each "loads without errors" ( "vim" ) ( "nvim" )
    let e en in
        e en vim-dir 2drop
        e en vim-result
        let sl in
            0 sl strlist_len upto sl swap strlist_get "exception=" starts_with? or end
            assert-false
        end
        e en "errmsg" vim-value "" assert-str=
        e en "filetype" vim-value "l2" assert-str=
        e en "syntax" vim-value "l2" assert-str=
    end
end

test-each "the ftplugin's settings" ( "vim" ) ( "nvim" )
    let e en in
        e en vim-dir 2drop
        e en "commentstring" vim-value "# %s" assert-str=
        e en "shiftwidth" vim-value "4" assert-str=
        e en "expandtab" vim-value "1" assert-str=
    end
end

test-each "highlighting" ( "vim" ) ( "nvim" )
    let e en in
        e en vim-dir 2drop
        e en vim-result probes strlist_new
        with sl ps wrong in
            ps @ strlist_len upto
                ps @ swap probe
                let nd ndn line col g gn in
                    "syn " line int>s str_cat ":" str_cat col int>s str_cat " " str_cat
                    let p pn in
                        # the groups at the probe's place (the first such line)
                        0 0 0
                        with stack stackn found in
                            sl @ strlist_len upto
                                sl @ swap strlist_get
                                2dup p pn starts_with? found @ not and if
                                    pn /rest stackn swap ! stack swap ! 1 found swap !
                                else 2drop end
                            end
                            found @ not if
                                wrong nd ndn ": no syntax stack" str_cat add
                            else
                                stack @ stackn @ 44 split_char g gn strlist_contains? not if
                                    wrong nd ndn ": " str_cat g gn str_cat " not in " str_cat
                                    stack @ stackn @ str_cat add
                                end
                            end
                        end
                    end
                end
            end
            # (the probes whose group is not there)
            wrong @ "\n" join "" assert-str=
        end
    end
end

test-each "indenting the sample as the formatter does" ( "vim" ) ( "nvim" )
    let e en in
        e en "reindented.sl" vim-file
        not if 2drop "the editor wrote no reindented.sl: " e en vim-stderr str_cat fail-test "" end
        sample assert-str=
    end
end

test-each "indenting while typing" ( "vim" ) ( "nvim" )
    let e en in
        e en "typed.sl" vim-file
        not if 2drop "the editor wrote no typed.sl: " e en vim-stderr str_cat fail-test "" end
        "word f\n    dup if\n        drop\n    elif dup if\n        2\n    else\n        1\n    end\nend\n" assert-str=
    end
end

global __scan_quote

#closing [*, line, line_len, i | quote] -> [* | j]
# The index of the byte closing a string ('"', with backslash escapes) or
# quotation ('`') from i on, or -1 (libs/l2fmt.sl's __lf_closing).
word closing
    let a n i q in
        i
        while dup n < if a over + u8@ q != else 0 end do
            q 34 == if a over + u8@ 92 == else 0 end
            if 2 + else 1 + end
        end
        dup n < not if drop -1 end
    end
end

#split-tokens [*, line | line_len] -> [* | sl]
# The line's code tokens as libs/l2fmt.sl's __lf_split finds them (a string or
# quotation in a token is part of it; one open at the end of the line
# stays open in __scan_quote, its closing byte, for the next line).
word split-tokens
    strlist_new 0
    with a n sl i in
        while i @ n @ < do
            __scan_quote @ if
                a @ n @ i @ __scan_quote @ closing
                dup 0 < if drop sl @ ret end
                1 + i swap ! 0 __scan_quote!
            else
                a @ i @ + u8@
                let c in
                    c 32 == c 9 == or if
                        i @ 1 + i swap !
                    else
                        c 35 == if
                            sl @ ret
                        else
                            i @
                            let start in
                                while i @ n @ < if a @ i @ + u8@ dup 32 != swap 9 != and else 0 end do
                                    a @ i @ + u8@ dup 34 == swap 96 == or if
                                        a @ n @ i @ 1 + a @ i @ + u8@ closing
                                        dup 0 < if
                                            drop a @ i @ + u8@ __scan_quote!
                                            sl @ a @ start + n @ start - strlist_push ret
                                        end
                                        i swap !
                                    end
                                    i @ 1 + i swap !
                                end
                                sl @ a @ start + i @ start - strlist_push sl swap !
                            end
                        end
                    end
                end
            end
        end
        sl @
    end
end

#kept-lines [*, text | text_len] -> [* | sl]
# The numbers (1-based, as decimal strings) of the lines l2fmt keeps as
# they are: the inside of :asm bodies and the rest of multi-line strings
# and quotations (tools/test_editors.py's formatter_kept_lines).
word kept-lines
    10 split_char strlist_new 0
    0 __scan_quote!
    with ls kept inasm in
        ls @ strlist_len upto
            let i in
                ls @ i strlist_get
                let r rn in
                    inasm @ if
                        kept i 1 + int>s add
                        r rn 59 str_cut drop 2drop 125 count_byte 0 >
                        r rn trim "}" starts_with? or if 0 inasm swap ! end
                    else
                        __scan_quote @ if
                            kept i 1 + int>s add
                            r rn split-tokens drop
                        else
                            r rn
                            while dup 0 > if over u8@ dup 32 == swap 9 == or else 0 end do 1 - swap 1 + swap end
                            split-tokens
                            let toks in
                                toks ":asm" strlist_index_of
                                dup 0 >= if
                                    # the tokens from :asm on, joined by spaces
                                    strlist_new swap toks strlist_len range
                                        toks swap strlist_get strlist_push
                                    end
                                    " " join
                                    let s sn in
                                        s sn 123 str_cut
                                        if
                                            let h hn t tn in t tn 125 count_byte 0 == end
                                        else 2drop 2drop 0 end
                                        inasm swap !
                                    end
                                else drop end
                            end
                        end
                    end
                end
            end
        end
        kept @
    end
end

test-each "indenting the repository's files" ( "vim" ) ( "nvim" )
    with e en in
        e @ en @ vim-dir
        indent-files strlist_new
        with d dn fs wrong in
            fs @ strlist_len upto
                with i in
                    d @ dn @ "in" i @ int>s str_cat ".sl" str_cat path_join read-file
                    d @ dn @ "out" i @ int>s str_cat ".sl" str_cat path_join file_read
                    not if
                        2drop 2drop
                        wrong fs @ i @ strlist_get ": not written (" str_cat e @ en @ vim-stderr str_cat ")" str_cat add
                    else
                        with f fn o on in
                            f @ fn @ kept-lines f @ fn @ 10 split_char o @ on @ 10 split_char
                            let kept want got in
                                got strlist_len want strlist_len != if
                                    wrong fs @ i @ strlist_get ": " str_cat got strlist_len int>s str_cat
                                    " lines, not " str_cat want strlist_len int>s str_cat add
                                else
                                    # (the first five lines not as formatted, but the kept ones)
                                    0
                                    want strlist_len upto
                                        let k in
                                            dup 5 < kept k 1 + int>s strlist_contains? not and if
                                                got k strlist_get want k strlist_get streq not if
                                                    wrong fs @ i @ strlist_get ":" str_cat k 1 + int>s str_cat
                                                    ": " str_cat got k strlist_get str_cat add
                                                    1 +
                                                end
                                            end
                                        end
                                    end
                                    drop
                                end
                            end
                        end
                    end
                end
            end
            wrong @ "\n" join "" assert-str=
        end
    end
end

end-suite

# ---------------------------------------------------------------------------
#  Emacs
# ---------------------------------------------------------------------------

#emacs-file [*] -> [*, addr | len]
# editors/emacs/l2-mode.el, absolute.
word emacs-file "emacs/l2-mode.el" ed-path end

#elisp-balanced? [*, text | text_len] -> [* | flag]
# Whether the parentheses of the Emacs Lisp text balance, outside
# comments, strings and character literals (?x, ?\x) and past escapes.
word elisp-balanced?
    0 0
    with t n level i in
        while i @ n @ < do
            t @ i @ + u8@
            let c in
                c 59 == if
                    t @ i @ + n @ i @ - 10 index_of_byte
                    dup 0 < if drop n @ else i @ + end i swap !
                else
                    c 34 == if
                        i @ 1 +
                        while dup n @ < if t @ over + u8@ 34 != else 0 end do
                            t @ over + u8@ 92 == if 2 + else 1 + end
                        end
                        1 + i swap !
                    else
                        c 63 == if
                            i @ 1 + n @ < if t @ i @ + 1 + u8@ 92 == else 0 end
                            if 3 else 2 end i @ + i swap !
                        else
                            c 92 == if
                                i @ 2 + i swap !
                            else
                                c 40 == if level @ 1 + level swap ! end
                                c 41 == if
                                    level @ 1 - level swap !
                                    level @ 0 < if 0 ret end
                                end
                                i @ 1 + i swap !
                            end
                        end
                    end
                end
            end
        end
        level @ 0 ==
    end
end

test "Emacs: the parentheses balance"
    emacs-file read-file elisp-balanced? assert-true
end

test "Emacs: byte-compiles cleanly"
    "emacs" need
    "l2-mode.el" emacs-file read-file write-scratch
    let c cn in
        "emacs" cmd_new "--batch" cmd_arg "-Q" cmd_arg "--eval" cmd_arg "(setq byte-compile-error-on-warn t)" cmd_arg
        "-f" cmd_arg "batch-byte-compile" cmd_arg c cn cmd_arg 300000 cmd_timeout run
        code 0 assert=
        code 0 != if err fail-test end
        err "Warning" assert-not-contains
    end
end

test "Emacs: indents as the formatter does"
    "emacs" need
    "dedented.sl" dedented-sample write-scratch
    "out.sl" scratch-path
    let s sn o on in
        "emacs" cmd_new "--batch" cmd_arg "-Q" cmd_arg "--eval" cmd_arg
        "(progn (load \"" emacs-file str_cat "\") (find-file \"" str_cat s sn str_cat
        "\") (l2-mode) (indent-region (point-min) (point-max)) (write-region (point-min) (point-max) \"" str_cat
        o on str_cat "\"))" str_cat cmd_arg 300000 cmd_timeout run
        code 0 assert=
        code 0 != if err fail-test end
        o on read-file sample assert-str=
    end
end

# ---------------------------------------------------------------------------
#  All of them: the language's words
# ---------------------------------------------------------------------------

#text-words [*, text | text_len] -> [* | sl]
# The text's runs of letters, digits, _ and - (a \\- is a -), sorted, each
# once.
word text-words
    "\\\\-" "-" replace
    let ta tn in
        strlist_new -1
        let from in
            tn 1 + upto
                let i in
                    i tn < if ta i + u8@ dup word-byte? swap 45 == or else 0 end if
                        from 0 < if i from! end
                    elif from 0 >= if
                        ta from + i from - strlist_push -1 from!
                    end
                end
            end
        end
    end
    uniq
end

test-each "every keyword of the language server is known" ( "vim/syntax/l2.vim" ) ( "emacs/l2-mode.el" ) ( "vscode/syntaxes/l2.tmLanguage.json" ) ( "tree-sitter-l2/grammar.js" )
    # (the tree-sitter grammar's, or its queries': exit is a plain word)
    ed-path read-file "tree-sitter-l2/queries/highlights.scm" ed-path read-file
    let fa fn qa qn in
        fa fn "module.exports" contains? if fa fn qa qn str_cat else fa fn end
    end
    text-words
    # (the keywords: the string in __ls_keyword_list)
    "libs/l2lsp.sl" root-path read-file
    2dup "word __ls_keyword_list\n    \"" index_of dup 0 < if "no __ls_keyword_list in libs/l2lsp.sl" fail-test end
    "word __ls_keyword_list\n    \"" nip + /rest
    2dup "\"" index_of nip
    let known ka kn in
        # (global and sized_global are gvars.sl's words, not keywords)
        ka kn ":asm" "asm" replace " sized_global" "" replace " global" "" replace " private only" str_cat split_ws
        known minus "" assert-str=
    end
end

# ---------------------------------------------------------------------------
#  l2 editor: the installation
# ---------------------------------------------------------------------------
#
# Into a home directory in the scratch directory, with only the scratch
# directory's bin and the system's on the PATH; the editors' commands that
# may be missing here are stand-ins in bin.

#l2-editor [*, args | args_len] -> [*]
# `l2 editor ARGS` run in the scratch directory.
word l2-editor
    let a an in
        "l2" root-path cmd_new "editor" cmd_arg a an args scratch cmd_cwd
        "HOME" "home" scratch-path cmd_env "XDG_DATA_HOME" "" cmd_env "XDG_CONFIG_HOME" "" cmd_env
        "PATH" "bin" scratch-path ":/usr/bin:/bin" str_cat cmd_env 300000 cmd_timeout run
    end
end

#stand-in [*, name, name_len, script | script_len] -> [*]
# A command of that name, a shell script.
word stand-in
    let na nn sa sn in
        "bin" mkdir-scratch 2drop
        "bin/" na nn str_cat "#!/bin/sh\n" sa sn str_cat write-scratch 493 chmod ignore
    end
end

#tree-sitter-stand-in [*] -> [*]
# A tree-sitter whose generate writes an empty parser.
word tree-sitter-stand-in
    "parser.h" tslexer-stub write-scratch
    let ha hn in
        "tree-sitter" "test \"$1\" = generate && test -f grammar.js && mkdir -p src/tree_sitter && cp '" ha hn str_cat
        "' src/tree_sitter/ && echo 'int l2_parser;' > src/parser.c\n" str_cat stand-in
    end
end

#there [*, name | name_len] -> [*]
# The file is in the scratch directory.
word there 2dup scratch-path is_file? if 2drop else " is missing" str_cat fail-test end end

test "l2 editor: the usage"
    "" l2-editor ok out "usage: l2 editor NAME" assert-contains
    "ed" l2-editor code 2 assert= err "no editor 'ed'" assert-contains
end

test "l2 editor vim: installed as a package that loads, its server registered"
    "vim" l2-editor ok
    "home/.vim/pack/l2/start/l2/old.vim" "" write-scratch 2drop
    "vim" l2-editor ok
    "home/.vim/pack/l2/start/l2/old.vim" scratch-path exists? assert-false
    "home/.vim/pack/l2/start/l2/syntax/l2.vim" there
    "vim" need
    "x.sl" "word main 0 end\n" write-scratch 2drop
    "rc.vim" "set nocompatible
let &runtimepath .= ',' . getcwd() . '/lsp'
filetype plugin indent on
syntax on
" write-scratch 2drop
    "lsp/autoload" mkdir-scratch 2drop
    "lsp/autoload/lsp.vim" "function! lsp#register_server(server) abort
  let g:server = a:server
endfunction
" write-scratch 2drop
    "vim" cmd_new "-u" cmd_arg "rc.vim" cmd_arg "-i" cmd_arg "NONE" cmd_arg "-n" cmd_arg "-es" cmd_arg
    "-c" cmd_arg "doautocmd User lsp_setup" cmd_arg "-c" cmd_arg
    "call writefile([b:current_syntax, g:server.name . ' ' . join(g:server.cmd), &formatprg], 'vim.txt') | qa!" cmd_arg
    "x.sl" cmd_arg scratch cmd_cwd "HOME" "home" scratch-path cmd_env "" cmd_stdin 60000 cmd_timeout run
    "l2" root-path
    let l ln in
        "vim.txt" read-scratch "l2\nl2 " l ln str_cat " lsp\n'" str_cat l ln str_cat "' fmt -\n" str_cat assert-str=
    end
end

test "l2 editor nvim: the runtime files, the parser and its queries"
    "nvim" l2-editor ok
    "home/.local/share/nvim/site/pack/l2/start/l2/lua/l2.lua" there
    c-compiler not if "no C compiler" skip-test end 2drop
    tree-sitter-stand-in
    # (l2 on the PATH: the copy names it so)
    "l2" "" stand-in
    "nvim" l2-editor ok
    "home/.local/share/nvim/site/pack/l2/start/l2/parser/l2.so" there
    "home/.local/share/nvim/site/pack/l2/start/l2/queries/l2/highlights.scm" there
    "home/.local/share/nvim/site/pack/l2/start/l2/plugin/l2.vim" read-scratch "'l2_command', 'l2')" assert-contains
end

test "l2 editor helix: its languages.toml gets one entry and keeps the rest"
    "home/.config/helix/languages.toml" "[[language]]\nname = \"x\"\n"
    let na nn ta tn in
        "home/.config/helix" mkdir-scratch 2drop
        na nn ta tn write-scratch 2drop
        "helix" l2-editor ok "helix" l2-editor ok
        na nn read-scratch
        let ga gn in
            ga gn ta tn starts_with? assert-true
            ga gn "name = \"l2\"" count_of 1 assert=
            ga gn "command = \"" "l2" root-path str_cat "\"\nargs = [\"lsp\"]" str_cat assert-contains
        end
    end
    c-compiler not if "no C compiler" skip-test end 2drop
    tree-sitter-stand-in
    "helix" l2-editor ok
    "home/.config/helix/runtime/grammars/l2.so" there
    "home/.config/helix/runtime/queries/l2/highlights.scm" there
end

test "l2 editor emacs: the mode as a package, with the l2 command"
    "emacs" "f=$(echo \"$3\" | sed 's/.*package-install-file \"\\([^\"]*\\)\".*/\\1/')\ncp \"$f\" installed.el\n" stand-in
    "emacs" l2-editor ok
    "installed.el" read-scratch "(defcustom l2-command \"" "l2" root-path str_cat "\"" str_cat assert-contains
end

test "l2 editor vscode: a .vsix with the extension"
    "code" "test \"$1\" = --install-extension && cp \"$2\" installed.vsix\n" stand-in
    "vscode" l2-editor ok
    "vscode --vsix l2.vsix" l2-editor ok
    "installed.vsix" read-scratch "l2.vsix" read-scratch assert-str=
    "python3" need
    "python3 -m zipfile -t l2.vsix && python3 -m zipfile -e l2.vsix x" sh-ok
    "x/extension.vsixmanifest" read-scratch "Id=\"l2\"" assert-contains
    "x/[Content_Types].xml" there
    "x/extension/package.json" scratch-path json-file
    let m in
        m "main" jstr "x/extension" scratch-path 2swap path_join is_file? assert-true
        m "contributes" jget "configuration" jget "properties" jget "l2.serverCommand" jget
        "default" jstr "l2" root-path assert-str=
        m "contributes" jget "grammars" jget 0 json_at "path" jstr "x/extension" scratch-path 2swap path_join is_file? assert-true
    end
    "x/extension/client.js" read-scratch "client.js" vscode-path read-file assert-str=
end
