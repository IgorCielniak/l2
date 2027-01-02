# The formatter (tools/fmt/main.sl over tools/fmt/layout.sl, `l2 fmt`; built by the
# compiler under test): indentation by block, spacing, effects; strings,
# quotations and :asm bodies kept; the tokens of every .sl file of
# stdlib/, examples/, tests/ (recursively) and extra_tests/
# unchanged by formatting (as the compiler under test's --emit-tokens
# lists them) and formatting idempotent; --check and --diff.
#
#   selfhost/l2s tools/l2tests/test_l2fmt.sl -o build/l2tests/test_l2fmt
#   build/l2tests/test_l2fmt

import ./support.sl

# A program written carelessly.
[*] -> [*, addr:ptr | len:int]
word messy
    "import stdlib.sl

[* | any] -> [* | y:any]
word sq
dup    *     # squared
end

[* | any] -> [*]  R: [*] -> [* | any]
word keep >r end

macro twice ( )
`dup +`   emit
;

:asm raw {
        mov rax, [r12]
   ret
} ;

word main
\t3 sq puti cr
  5 for
  r@ 2 % 0 == if \"even\" puts
  else
  \"odd   spaced\" puts
  end
end
    3 match
        [1 | 2] => 1
    end drop
\"multi
   line\" drop
    0
end
"
end

# The program messy gives, as the formatter writes it.
[*] -> [*, addr:ptr | len:int]
word tidy
    "import stdlib.sl

[* | any] -> [* | y:any]
word sq
    dup *     # squared
end

[* | any] -> [*]  R: [*] -> [* | any]
word keep >r end

macro twice ( )
    `dup +` emit
;

:asm raw {
        mov rax, [r12]
   ret
} ;

word main
    3 sq puti cr
    5 for
        r@ 2 % 0 == if \"even\" puts
        else
            \"odd   spaced\" puts
        end
    end
    3 match
        [1 | 2] => 1
    end drop
    \"multi
   line\" drop
    0
end
"
end

# The formatter, run in the root.
[*] -> [* | cmd:ptr]
word l2fmt l2fmt-cmd end

# The text as the formatter writes it (l2fmt - reads stdin; a new
# string).
[*, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word format
    l2fmt "-" cmd_arg -rot cmd_stdin 120000 cmd_timeout run
    code 0 assert=
    out "" str_cat
end

test "the example"
    messy format tidy assert-str=
    tidy format tidy assert-str=
end

test "effects above words"
    "[*,a:int   |b:int]->[* | int ]   R:[*|int]->[*]  # what\nword f\n0\nend\nprivate\n[*] -> [*]\nword g end\n[*, x:int # one\n     | y:(int->int)]\n   ->   [* | int]\nword h\n0\nend\nend\n" format
    2dup "[*, a:int | b:int] -> [* | int]  R: [* | int] -> [*]  # what\nword f\n    0\nend\nprivate\n    [*] -> [*]\n    word g end\n    [*, x:int # one\n     | y:(int->int)]\n     ->   [* | int]\n    word h\n        0\n    end\nend\n" assert-str=
    2dup format assert-str=
end

# (arr.sl's range blocks; a program's own word of the name is a word)
test "range blocks"
    "word main\n5 for j in\nj puti\nend\n1 4 range j in\n\nend\n0\nend\n" format
    "word main\n    5 for j in\n        j puti\n    end\n    1 4 range j in\n\n    end\n    0\nend\n" assert-str=
    "word range 0 end\nword main\n3 range\ndrop 0\nend\n" format
    "word range 0 end\nword main\n    3 range\n    drop 0\nend\n" assert-str=
end

# (format.sl's at the top level: lines of fields, which may be called anything)
test "a format block"
    "format A big\nfield if u8\nmatch x\n[1] => field   word u16\n[_] =>\nfield b u8\nif b\nfield c u8\nend\nend\nend\nword f\n0\nend\n" format
    "format A big\n    field if u8\n    match x\n        [1] => field word u16\n        [_] =>\n            field b u8\n            if b\n                field c u8\n            end\n    end\nend\nword f\n    0\nend\n" assert-str=
end

# (enum.sl's forms at the top level: what they list opens nothing, a word
# of their name neither)
test "a grammar block"
    "private\ngrammar G\nrule a = \"x\"   { 1 if 2 drop end }\nrule b -> int = \"y\" {\n1 }\nend\nend\nword f\n0\nend\n" format
    "private\n    grammar G\n        rule a = \"x\" { 1 if 2 drop end }\n        rule b -> int = \"y\" {\n            1 }\n    end\nend\nword f\n    0\nend\n" assert-str=
end

test "tokens end where the compiler ends them"
    # (a vertical tab and a form feed are whitespace, \x1c is not)
    "word main\n5 for j in\x0b\nj puti\nend\x0c\n0 a\x1c\nend\n" format
    "word main\n    5 for j in\n        j puti\n    end\n    0 a\x1c\nend\n" assert-str=
end

test "enum, bits and variant blocks"
    "enum Kw\nword 3\n  if   for end\nbits P a b end\nvariant S\n  case c r:int\ncase d\nend\nword f\nbits x\n0\nend\n" format
    "enum Kw\n    word 3\n    if for end\nbits P a b end\nvariant S\n    case c r:int\n    case d\nend\nword f\n    bits x\n    0\nend\n" assert-str=
    "private\nenum C\nr g\nend\nend\nword g 0 end\n" format
    "private\n    enum C\n        r g\n    end\nend\nword g 0 end\n" assert-str=
end

# (template.sl's, and the loops it makes)
test "template blocks"
    "template Box(T) needs T.eq\nstruct Box field v T end\n[*, b:Box | any] -> [*]\nword Box.get\n1\nend\nend\nmake IB Box(int)\nword f\ntemplate x\n0\nend\n" format
    "template Box(T) needs T.eq\n    struct Box field v T end\n    [*, b:Box | any] -> [*]\n    word Box.get\n        1\n    end\nend\nmake IB Box(int)\nword f\n    template x\n    0\nend\n" assert-str=
    "word f\nv foreach\nputi\nend\nend\n" format
    "word f\n    v foreach\n        puti\n    end\nend\n" assert-str=
end

test "a field called as a word that opens a block"
    "struct A\nfield word int\nfield if int\nfield n int\nend\nword f\nlet field in\nfield if\n1 drop\nend\nend\nend\n" format
    "struct A\n    field word int\n    field if int\n    field n int\nend\nword f\n    let field in\n        field if\n            1 drop\n        end\n    end\nend\n" assert-str=
end

test "derive for a type is no loop"
    "derive eq hash for Point\nword f\n1\nend\nstruct P field x end derive eq\nword g\n3 for\n1\nend\nend\n" format
    "derive eq hash for Point\nword f\n    1\nend\nstruct P field x end derive eq\nword g\n    3 for\n        1\n    end\nend\n" assert-str=
end

test "let blocks"
    "word main\n1 2 let a n:int in\na n+!\nend\n0\nend\n" format
    "word main\n    1 2 let a n:int in\n        a n+!\n    end\n    0\nend\n" assert-str=
end

test "structs and lists written as a whole, a let of a struct's fields"
    "const O P{ x: 1 y: 2 }\nconst L [\n1 2\nP{\nx: 3\n}\n]\nword main\n8 alloc P{\nx: 1\nat: Q{\nz: 2 }\n} drop\np let { x\ny: h }:P in\nx h\nend\n[ 1 2 ] drop\n0\nend\n" format
    "const O P{ x: 1 y: 2 }\nconst L [\n    1 2\n    P{\n        x: 3\n    }\n]\nword main\n    8 alloc P{\n        x: 1\n        at: Q{\n            z: 2 }\n    } drop\n    p let { x\n        y: h }:P in\n        x h\n    end\n    [ 1 2 ] drop\n    0\nend\n" assert-str=
end

test "an :asm word's declaration of its operands over several lines, its body kept"
    "[*, a:any:rax,\nb:any:rbx | c:any:rcx\n] -> [* | d:any:rax]\n:asm f\n  {\n  add   rax, rbx ; x\n.l:\n} ;\nword main\n1 2 3 f\nend\n" format
    "[*, a:any:rax,\n b:any:rbx | c:any:rcx\n ] -> [* | d:any:rax]\n:asm f\n{\n  add   rax, rbx ; x\n.l:\n} ;\nword main\n    1 2 3 f\nend\n" assert-str=
    # (one line; the brace alone on its line)
    "[* | a:any:rax] -> [*]\n:asm g { } ;\n:asm h\n{\n   ret\n}\n;\nword main\n1 g\nend\n" format
    "[* | a:any:rax] -> [*]\n:asm g { } ;\n:asm h\n{\n   ret\n}\n;\nword main\n    1 g\nend\n" assert-str=
end

test "static-assert at the top level is a block"
    "static-assert\nN 1 ==\n\"one\"\nend\nword f\n1 static-assert\nend\ncompile-only\n" format
    "static-assert\n    N 1 ==\n    \"one\"\nend\nword f\n    1 static-assert\nend\ncompile-only\n" assert-str=
end

# An `if` after an `else`, on its line too, is a block of its own, which
# its own `end` closes.
test "an if after an else on its line"
    "word f\n1 if 2 else 3 end 4 if\n5\nend\nend\n" format
    "word f\n    1 if 2 else 3 end 4 if\n        5\n    end\nend\n" assert-str=
    "word f\nx if\n6\nelse 1 for 2 end 3 if\n7\nend\nend\nend\n" format
    "word f\n    x if\n        6\n    else 1 for 2 end 3 if\n            7\n        end\n    end\nend\n" assert-str=
    "word f\na if\nb\nelse c if 1 if 2 end\nd\nend\nend\nend\n" format
    "word f\n    a if\n        b\n    else c if 1 if 2 end\n            d\n        end\n    end\nend\n" assert-str=
end

# The test library's blocks, and a word the text makes a block opener; a
# definition's name opens nothing.
test "test blocks and registered block openers"
    "test \"a\"\n1 2 assert=\nend\ntest-each \"b\" ( 1 ) ( 2 )\ndrop\nend\n" format
    "test \"a\"\n    1 2 assert=\nend\ntest-each \"b\" ( 1 ) ( 2 )\n    drop\nend\n" assert-str=
    "\"blk\" ct-parser-register-block-opener\nword f\nblk\n1\nend\nend\n" format
    "\"blk\" ct-parser-register-block-opener\nword f\n    blk\n        1\n    end\nend\n" assert-str=
    # (tabs and more spaces are the same: formatting twice changes nothing more)
    "\"blk\"\t  ct-parser-register-block-opener\nblock-opener\tblo\nword f\nblk\n1\nend\nblo\n2\nend\nend\n" format
    "\"blk\" ct-parser-register-block-opener\nblock-opener blo\nword f\n    blk\n        1\n    end\n    blo\n        2\n    end\nend\n" assert-str=
    "word\t range\n1\nend\nword f\nrange\nend\n" format
    "word range\n    1\nend\nword f\n    range\nend\n" assert-str=
    "word test\n1\nend\nword f\ntest\nend\n" format
    "word test\n    1\nend\nword f\n    test\nend\n" assert-str=
end

# A line opening several blocks is one level; their closers on one line
# go back to it.
test "one level for each line that opens blocks"
    "word f\nwhile dup 3 < if\ndup 1 ==\nelse 0 end do\n1 +\nend\nn @ for i in\ni\nend\nend\n" format
    "word f\n    while dup 3 < if\n        dup 1 ==\n    else 0 end do\n        1 +\n    end\n    n @ for i in\n        i\n    end\nend\n" assert-str=
end

# A match clause's body is one level in from its pattern; the next
# pattern and the match's end go back.
test "match clauses"
    "word f\nmatch\n[1] =>\n2 3\n[_] => 4\nend\nmatch\n[5]\nwhen dup 0 >\n=>\n6\nend\nend\n" format
    "word f\n    match\n        [1] =>\n            2 3\n        [_] => 4\n    end\n    match\n        [5]\n        when dup 0 >\n        =>\n            6\n    end\nend\n" assert-str=
end

# An elif chain shares one end; an if after an else is a nested if, one
# end for each; a begin's block closes with again, not end.
test "else-if chains: elif, or nested ifs"
    "word f\nx if 1\nelif y if 2\nelse 3\nend\n4\nend\n" format
    "word f\n    x if 1\n    elif y if 2\n    else 3\n    end\n    4\nend\n" assert-str=
    "word f\nx if 1\nelse y if 2\nelse 3\nend end\n4\nend\n" format
    "word f\n    x if 1\n    else y if 2\n        else 3\n        end end\n    4\nend\n" assert-str=
    "word f\nbegin\nx if 1 else y if 2 else 3 end end\n5\nagain\nend\n" format
    "word f\n    begin\n        x if 1 else y if 2 else 3 end end\n        5\n    again\nend\n" assert-str=
end

# elif sits as else does; the first if after it in its block continues the
# chain (blocks in the condition between them have their own ifs), which
# one end closes; elif chains nest, in an elif's branch and in an else's.
test "elif chains"
    "word f\nx if\n1\nelif y if\n2\nelif z if\n3\nelse\n4\nend\n5\nend\n" format
    "word f\n    x if\n        1\n    elif y if\n        2\n    elif z if\n        3\n    else\n        4\n    end\n    5\nend\n" assert-str=
    "word f\nx if 1\nelif\ny let a in a end if\n2\nelif for 1 if 2 end end if\n3\nend\nend\n" format
    "word f\n    x if 1\n    elif\n        y let a in a end if\n        2\n    elif for 1 if 2 end end if\n        3\n    end\nend\n" assert-str=
    "word f\nx if 1\nelif let a in\na 0 >\nend if\n2\nend\nend\n" format
    "word f\n    x if 1\n    elif let a in\n            a 0 >\n        end if\n        2\n    end\nend\n" assert-str=
    "word f\nx if\na if 1\nelif b if 2\nend\nelif y if\n3\nend\nend\n" format
    "word f\n    x if\n        a if 1\n        elif b if 2\n        end\n    elif y if\n        3\n    end\nend\n" assert-str=
    "word f\nx if 1\nelif y if 2\nelse z if 3\nelse 4\nend\n5\nend\nend\n" format
    "word f\n    x if 1\n    elif y if 2\n    else z if 3\n        else 4\n        end\n        5\n    end\nend\n" assert-str=
    "word f\nx if 1\nelse y if\nz if 2\nelif w if 3\nend\nend\nend\nend\n" format
    "word f\n    x if 1\n    else y if\n            z if 2\n            elif w if 3\n            end\n        end\n    end\nend\n" assert-str=
    "word f\nx if 1\nelif y if 2\nelif z if 3\nend\n4\nend\n" format
    "word f\n    x if 1\n    elif y if 2\n    elif z if 3\n    end\n    4\nend\n" assert-str=
end

# except.sl's try opens a block, its catch and finally sit as else does
# (in a text that names except.sl and defines no word try); a defer
# opens a block.
test "try, catch and finally; defer"
    "import except.sl\nword f\ntry\n1 throw\ncatch\ndrop\nend\ntry 2\nfinally\n3 drop\nend\nend\n" format
    "import except.sl\nword f\n    try\n        1 throw\n    catch\n        drop\n    end\n    try 2\n    finally\n        3 drop\n    end\nend\n" assert-str=
    "word f\nlet try in\ntry\nend\nend\n" format
    "word f\n    let try in\n        try\n    end\nend\n" assert-str=
    "word g\ndefer h\nend\n1 if\n2\nend\nend\n" format
    "word g\n    defer h\n    end\n    1 if\n        2\n    end\nend\n" assert-str=
end

test "task groups"
    "import taskgroup.sl\nword w\ntask-group\ntry\n5 task-group-ms\nq( x ) task_start\nend\ncatch drop\nend\nend\nend\n" format
    "import taskgroup.sl\nword w\n    task-group\n        try\n            5 task-group-ms\n                q( x ) task_start\n            end\n        catch drop\n        end\n    end\nend\n" assert-str=
end

test "and-if and or-if"
    "word w\nlet p in\np and-if\np @\nend or-if p 8 == end if\n1\nend\nend\nend\n" format
    "word w\n    let p in\n        p and-if\n            p @\n        end or-if p 8 == end if\n            1\n        end\n    end\nend\n" assert-str=
end

test "an is? keeps its elements as they are"
    "word w\nlet c in\nc is? ['a'..'z' |  '_'] if\n1\nend\nc is? [\n1 |\n2] drop\nc is? [\n1\n| 'x'..'z'\n] if\n2\nend\nend\nend\n" format
    "word w\n    let c in\n        c is? ['a'..'z' | '_'] if\n            1\n        end\n        c is? [\n            1 |\n            2] drop\n        c is? [\n            1\n            | 'x'..'z'\n        ] if\n            2\n        end\n    end\nend\n" assert-str=
end

test "a [] right after a word stays there"
    "word f\nlet p:S in\n2  p.t@[]  3 S.t[]\t[ ] f[1]\nend\nend\n" format
    "word f\n    let p:S in\n        2 p.t@[] 3 S.t[] [ ] f[1]\n    end\nend\n" assert-str=
end

# '"' and '`' are characters: they start no string; the spaces ending a
# line inside a string are the string's.
test "character literals and the spaces in a string"
    "word f\ndup '\"' == if\n1\nend\nend\n" format
    "word f\n    dup '\"' == if\n        1\n    end\nend\n" assert-str=
    # (their braces open no block)
    "word f\nif '\\u{7b}' '\\x7b' '\\u{10FFFF}'\n1\nend\nend\n" format
    "word f\n    if '\\u{7b}' '\\x7b' '\\u{10FFFF}'\n        1\n    end\nend\n" assert-str=
    # (right after a bracket too)
    "word f\nis? ['\"' | '`'] if\n\"a\n  b\" puts\nend\nend\n" format
    "word f\n    is? ['\"' | '`'] if\n        \"a\n  b\" puts\n    end\nend\n" assert-str=
    # (the second of a range too)
    "word f\nis? ['['..'`' | 'x'] if\n\"a\n  b\" puts\nend\nend\n" format
    "word f\n    is? ['['..'`' | 'x'] if\n        \"a\n  b\" puts\n    end\nend\n" assert-str=
    "word f\n\"a  \nb \n\" puts  \nend\n" format
    "word f\n    \"a  \nb \n\" puts\nend\n" assert-str=
end

test "a value called test at the start of a line"
    "word f\nlet test in\ntest 1 +\nputi\nend\nend\n" format
    "word f\n    let test in\n        test 1 +\n        puti\n    end\nend\n" assert-str=
    "test \"a\"\n1 drop\nend\n" format "test \"a\"\n    1 drop\nend\n" assert-str=
end

global __fmt_files

# walk's callback: keeps a .sl file (its absolute path, a copy).
[*, path:ptr, path_len:int | type:int] -> [*]
word __fmt_visit
    DT_REG != if 2drop ret end
    2dup ".sl" ends_with? if
        str_copy __fmt_files @ -rot strlist_push __fmt_files!
    else 2drop end
end

# Adds the .sl files directly in DIR (from the root) to the list.
[*, dir:ptr | dir_len:int] -> [*]
word sl-files
    root-path
    let d dn in
        d dn listdir ignore let dl in
            dl dl_len for j in
                j dl swap dl_name
                2dup ".sl" ends_with? if
                    d dn 2swap path_join DT_REG __fmt_visit
                else 2drop end
            end
        end
    end
end

# stdlib/**/*.sl, examples/*.sl, tests/**/*.sl and extra_tests/*.sl
# (absolute paths).
[*] -> [* | sl:any]
word repository-files
    strlist_new __fmt_files!
    "stdlib" root-path q( __fmt_visit ) walk ignore
    "examples" sl-files
    "tests" root-path q( __fmt_visit ) walk ignore
    "extra_tests" sl-files
    __fmt_files @
end

# The file's tokens as the compiler under test lists them (--emit-tokens,
# with the target's settings), a line each without its position (the
# text after the first tab); ok is 0 when it does not tokenize (a test of
# a lexer error).
[*, path:ptr | path_len:int] -> [*, addr:ptr, len:int | ok:bool]
word tokens
    let p pn in
        l2s p pn cmd_arg "--emit-tokens" cmd_arg target-env 60000 cmd_timeout run
        code 0 != if "" 0 ret end
        256 strbuf_new
        out lines
        let sb sl in
            sl strlist_len for j in
                j sl swap strlist_get 9 str_cut drop 2swap 2drop
                sb -rot strbuf_append 10 strbuf_append_char drop
            end
            sb strbuf_detach 1
        end
    end
end

@timeout 900000
test "the repository's tokens are kept"
    compiler-path "the compiler under test (L2C, or tools/scripts/build_l2_lib.sh)" require
    repository-files
    let files in
        files strlist_len 100 assert>
        "before" scratch-path mkdir_p ignore
        "after" scratch-path mkdir_p ignore
        # Copies of each file, a/N.sl as it is and b/N.sl to format: the
        # formatter formats every b/N.sl in place, at once.
        l2fmt
        files strlist_len for j in
            j let cmd i in
                files i strlist_get file_read ignore
                let t tn in
                    "before/" i int>s str_cat ".sl" str_cat scratch-path t tn file_write ignore
                    "after/" i int>s str_cat ".sl" str_cat scratch-path
                    2dup t tn file_write ignore
                    cmd -rot cmd_arg
                end
            end
        end
        600000 cmd_timeout run
        code 0 assert=
        code 0 != if err fail-test end
        # formatting the formatted files changes nothing
        l2fmt "--check" cmd_arg
        files strlist_len for j in
            j int>s "after/" 2swap str_cat ".sl" str_cat scratch-path cmd_arg
        end
        600000 cmd_timeout run
        code 0 assert=
        out "" assert-str=
        files strlist_len for i in
            "before/" i int>s str_cat ".sl" str_cat scratch-path tokens
            let b bn ok in
                ok if
                    "after/" i int>s str_cat ".sl" str_cat scratch-path tokens drop
                    b bn streq not if
                        "the tokens of " files i strlist_get str_cat
                        " changed when formatted" str_cat fail-test
                    end
                end
            end
        end
    end
end

test "a value called page, and a query's text"
    "[* | page:ptr] -> [*]
word w
      let page in
  page  if 1  drop end
end
end
query  a(n:int)  ->  List(A)
   SELECT  *   FROM t
      WHERE a={ n }
end
" format "[* | page:ptr] -> [*]
word w
    let page in
        page if 1 drop end
    end
end
query a(n:int) -> List(A)
   SELECT  *   FROM t
      WHERE a={ n }
end
" assert-str=
end

test "a query without values, and a language's text"
    "import web/highlight.sl
query  a  ->  int
   SELECT  count(*)  FROM t
end
language   b  # c
      quote  text  \" \"  {{
   keywords if (  for
end
word f
let language in
language  drop
end
end
" let text:str in
        text format "import web/highlight.sl
query a -> int
   SELECT  count(*)  FROM t
end
language b  # c
      quote  text  \" \"  {{
   keywords if (  for
end
word f
    let language in
        language drop
    end
end
" assert-str=
    end
end

test "a page's text stays as it is, its first line and its `end` do not"
    "page  a(x:int,   # it's (
  y:int)
      <b>  it's {x   if} </b>
     end
end   # x
private
  page  b
     \\\"  {
  end
word   w   1   end
end
" format "page a(x:int,   # it's (
y:int)
      <b>  it's {x   if} </b>
     end
end   # x
private
    page b
     \\\"  {
    end
    word w 1 end
end
" assert-str=
end

test "the lines of a table"
    "table  repos of Repo
  unique owner   name
    index stars   desc    # the best first
end
word a
1
end
" format "table repos of Repo
    unique owner   name
    index stars   desc    # the best first
end
word a
    1
end
" assert-str=
end

test "the columns of routes stay"
    "routes  site
GET    /{a}/{b:int}   two   # it
  POST /              home
   end
word   w   1   end
" format "routes site
    GET    /{a}/{b:int}   two   # it
    POST /              home
end
word w 1 end
" assert-str=
end

test "block words a text defines: nothing in the definition is a block, and theirs are"
    "block-word unless as if word not branch_zero if_false
=> label if_false ;
modifier-word cold after sets
noinline ;
block-word rep loop next done then until label begin ;
block-word until after rep label next branch_zero begin label done ;
block-word xif branch_zero if_false => label if_false ;
block-word xif after xelif branch_zero if_false => label if_false label if_end ;
block-word xelse after xif jump if_end label if_false => label if_end ;
block-word xelif after xif then xif jump if_end label if_false ;
word a
rep
0 unless
1 puti
end
1 until
1 xif
2 puti
xelif 3 xif
4 puti
xelse
5 puti
end
cr
end
"
    "block-word unless as if word not branch_zero if_false
    => label if_false ;
modifier-word cold after sets
    noinline ;
block-word rep loop next done then until label begin ;
block-word until after rep label next branch_zero begin label done ;
block-word xif branch_zero if_false => label if_false ;
block-word xif after xelif branch_zero if_false => label if_false label if_end ;
block-word xelse after xif jump if_end label if_false => label if_end ;
block-word xelif after xif then xif jump if_end label if_false ;
word a
    rep
        0 unless
            1 puti
        end
        1 until
    1 xif
        2 puti
    xelif 3 xif
        4 puti
    xelse
        5 puti
    end
    cr
end
"
    let a n b m in
        l2fmt "-" cmd_arg a n cmd_stdin run
        code 0 assert= out b m assert-str=
    end
end

test "--check, --diff and l2 fmt"
    "m.sl" messy write-scratch
    let m mn in
        l2fmt "--check" cmd_arg m mn cmd_arg run
        code 1 assert=
        out trim "would reformat " m mn str_cat assert-str=
        l2fmt "--diff" cmd_arg m mn cmd_arg run
        code 1 assert=
        out "+    dup *     # squared" assert-contains
        "l2" root-path cmd_new "fmt" cmd_arg m mn cmd_arg 120000 cmd_timeout run
        code 0 assert=
        code 0 != if err fail-test end
        m mn file_read ignore tidy assert-str=
        l2fmt "--check" cmd_arg m mn cmd_arg run
        code 0 assert=
        out "" assert-str=
    end
end

test "a file is formatted as it is alone, whatever the one before it ended with"
    "b.sl" "[\nconst\n" write-scratch let b bn in
        0 let i in
            while i 7 < do
                "a.sl" i match [0] => "const" [1] => "word" [2] => "is?" [3] => "derive" [4] => "page" [5] => "elif" [_] => ":asm x" end write-scratch let a an in
                    l2fmt a an cmd_arg b bn cmd_arg run
                    b bn file_read ignore "[\nconst\n" assert-str=
                end
                1 i+!
            end
        end
    end
end
