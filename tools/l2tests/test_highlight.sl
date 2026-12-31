# highlight.sl: what each language marks, texts that end in the middle of
# something, lines, languages of a program, that the result without its spans is always
# the code, and that no input takes long.
#
#   tools/l2tests/run.sh tools/l2tests/test_highlight.sl

import ./support.sl
import libs/highlight.sl
import rand.sl
import time.sl
import arr.sl

const LANGUAGES "l2 c cpp python shell javascript typescript go rust java csharp zig lua ruby php sql json yaml toml ini html css make dockerfile nasm diff markdown forth haskell nix jai tiny"

# ---------------------------------------------------------------------------
#  A language of this program
# ---------------------------------------------------------------------------

language tiny
    also ty small-one
    files .tiny Tinyfile
    runs tiny
    any-case
    keywords IF Else end a-keyword-that-is-long a-keyword-that-is-lonG2
    types int
    marks when
    defines def when
    letters - ?
    digits '
    keys := first
    line comment //
    line add >> start
    block comment (* *) nested
    block text {{| |}
    quote text " " \
    quote name < > closed
    quote text ' ' unless ' after =
    code mark %%% first
    inside begin-l2 : end-l2 l2
end

# ---------------------------------------------------------------------------
#  Reading the result
# ---------------------------------------------------------------------------

# The code in the HTML, its spans as [k:...] when marks is 1 or gone.  Fails when it
# has another tag, a character that had to be escaped, a span in a span or a line
# end in one.
[*, html:str | marks:bool] -> [* | own code:str]
word read-back
    let a n marks in
        n 16 + strbuf_new 0 0 let sb i open in
            while i n < do
                a i + u8@ let c in
                    c '<' == if
                        a i + n i - "</span>" starts_with? if
                            open assert-true 0 open! 7 i+!
                            marks if sb ']' strbuf_append_char drop end
                            continue
                        end
                        a i + n i - "<span class=\"" starts_with? assert-true
                        open assert-false 1 open!
                        13 i+!
                        a i + n i - '"' index_of_byte let k in
                            "k t m d s c n add del" a i + k strs-word? assert-true
                            marks if sb "[" strbuf_append a i + k strbuf_append ":" strbuf_append drop end
                            k i+!
                        end
                        a i + n i - "\">" starts_with? assert-true 2 i+!
                        continue
                    end
                    c '>' == c '"' == or assert-false
                    c 10 == if open assert-false end
                    c '&' == if
                        a i + n i - ';' index_of_byte let k in
                            a i + k match ["&lt"] => '<' ["&gt"] => '>' ["&amp"] => '&' ["&quot"] => '"' [_] => 0 end
                            dup 0 != assert-true sb swap strbuf_append_char drop
                            k 1 + i+!
                        end
                        continue
                    end
                    sb c strbuf_append_char drop
                end
                1 i+!
            end
            open assert-false
            sb strbuf_detach
        end
    end
end

# Whether the word is one of the text's.
[*, words:str | w:str] -> [* | bool]
word strs-word?
    let words:str w:str in
        while words.len 0 > do words ' ' cut_char words! w streq if 1 ret end end
        0
    end
end

# The code with its marks.
[*, code:str | language:str] -> [* | own s:str]
word marked
    highlight_html let html:str in
        defer html str_free end
        html 1 read-back
    end
end

# The property all have: without the spans it is the code.
[*, code:str | language:str] -> [*]
word check-same
    let code:str language:str in
        code language highlight_html let html:str in
            defer html str_free end
            html 0 read-back let back:str in
                back code streq not if
                    "in " language str_cat puts code str_escape puts back str_escape puts
                    "the code is another one after it" fail-test
                end
                back str_free
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  What is marked
# ---------------------------------------------------------------------------

test-each "a piece of each language"
    ( "l2" "# a\n[*, a:int | b:int] -> [* | int]\nword add? let a b in a -5 + 1+ \"x\\\"\" 'a' '\\'' 2dup q( drop ) end end\n"
      "[c:# a]\n[m:[*, a:int | b:int]] [m:->] [m:[* | int]]\n[k:word] [d:add?] [k:let] a b [k:in] a [n:-5] + 1+ [s:\"x\\\"\"] [s:'a'] [s:'\\''] 2dup [k:q(] drop ) [k:end] [k:end]\n" )
    ( "l2" "inline :asm f {\n mov rax, 1 ; }\n}\n; import a.sl"
      "[k:inline] [k::asm] [d:f] {\n [k:mov] [t:rax], [n:1] [c:; ]}\n}\n; [k:import] a.sl" )
    ( "c" "#define MAX 10\n #  if X\nstatic char *s = \"a\\\nb\", c = '\\''; // d\nstruct p { int x; } y = 1'000 + 0x1Fu + .5e-3f; /* e\n f */"
      "[m:#define] [d:MAX] [n:10]\n [m:#  if] X\n[k:static] [t:char] *s = [s:\"a\\]\n[s:b\"], c = [s:'\\'']; [c:// d]\n[k:struct] [d:p] { [t:int] x; } y = [n:1'000] + [n:0x1Fu] + [n:.5e-3f]; [c:/* e]\n[c: f */]" )
    ( "cpp" "class A : public B { auto s = R\"x(a)\" b)x\"; };" "[k:class] [d:A] : [k:public] B { [k:auto] s = [s:R\"x(a)\" b)x\"]; };" )
    ( "python" "@a.b\nasync def f(x: int):\n    \"\"\"d\n    \"e\"\"\"\"\n    return f'{x}' if x.is else None  # c"
      "[m:@a].b\n[k:async] [k:def] [d:f](x: [t:int]):\n    [s:\"\"\"d]\n[s:    \"e\"\"\"][s:\"]\n    [k:return] f[s:'{x}'] [k:if] x.is [k:else] [k:None]  [c:# c]" )
    ( "shell" "#!/bin/sh\nf() { echo \"$1 #\" $# a#b; }\ncat <<-'X' | wc\n if $a\n\tX\nif [ -n $b ]; then x=${b#c}; fi # d\necho $((1<<n)) don\\'t"
      "[c:#!/bin/sh]\n[d:f]() { [k:echo] [s:\"$1 #\"] [t:$#] a#b; }\ncat [s:<<-'X'] | wc\n[s: if $a]\n[s:\tX]\n[k:if] [ -n [t:$b] ]; [k:then] x=[t:${b#c}]; [k:fi] [c:# d]\n[k:echo] $(([n:1]<<n)) don\\'t" )
    ( "javascript" "const a = `x ${b + `y ${{c: 1}}`} z`, r = /[/\"]\\/x/gi, d = a / 2 / 3; // c\nreturn /'/; x.delete(1); function* g() {}"
      "[k:const] a = [s:`x ${]b + [s:`y ${]{c: [n:1]}[s:}`][s:} z`], r = [s:/[/\"]\\/x/gi], d = a / [n:2] / [n:3]; [c:// c]\n[k:return] [s:/'/]; x.delete([n:1]); [k:function]* [d:g]() {}" )
    ( "typescript" "interface A<T> { a: string }\n@dec class B {}" "[k:interface] [d:A]<T> { a: [t:string] }\n[m:@dec] [k:class] [d:B] {}" )
    ( "go" "package a\nfunc (r *T) Name(x ...int) string { return `a\\` + \"b\" }" "[k:package] [d:a]\n[k:func] (r *T) [d:Name](x ...[t:int]) [t:string] { [k:return] [s:`a\\`] + [s:\"b\"] }" )
    ( "rust" "#[test]\nfn f<'a>(x: &'a str) { ('x', '\\u{1F600}', 'é', r##\"a\"#\"##, 1..2, 1_0u8) } /* a /* b */ c */ struct S;"
      "[m:#[test]]\n[k:fn] [d:f]<[t:'a]>(x: &[t:'a] [t:str]) { ([s:'x'], [s:'\\u{1F600}'], [s:'é'], [s:r##\"a\"#\"##], [n:1]..[n:2], [n:1_0u8]) } [c:/* a /* b */ c */] [k:struct] [d:S];" )
    ( "java" "@Override public class A { String s = \"\"\"\n \"b\" \"\"\"; char c = '\\n'; }" "[m:@Override] [k:public] [k:class] [d:A] { [t:String] s = [s:\"\"\"]\n[s: \"b\" \"\"\"]; [t:char] c = [s:'\\n']; }" )
    ( "c#" "#region a\nvar s = @\"a\\\" + @\"b\"\"c\" + $\"{d}\";" "[m:#region] a\n[k:var] s = [s:@\"a\\\"] + [s:@\"b\"\"c\"] + [s:$\"{d}\"];" )
    ( "zig" "pub fn f() void { const s =\n \\\\a \"b\n; @import(\"std\"); }" "[k:pub] [k:fn] [d:f]() [t:void] { [k:const] s =\n [s:\\\\a \"b]\n; [m:@import]([s:\"std\"]); }" )
    ( "lua" "--[==[ a ]]\nb ]==] local s = [[c]] .. 'd' -- e\nfunction f() return x.end end" "[c:--[==[ a ]]]\n[c:b ]==]] [k:local] s = [s:[[c]]] .. [s:'d'] [c:-- e]\n[k:function] [d:f]() [k:return] x.end [k:end]" )
    ( "ruby" "def empty?(x) = \"a#{x + \"b\"}c\"\nq = <<~SQL\n  if 'x\nSQL\n=begin\n if\n=end\nx = :if; y =~ /#a/"
      "[k:def] [d:empty?](x) = [s:\"a#{]x + [s:\"b\"][s:}c\"]\nq = [s:<<~SQL]\n[s:  if 'x]\n[s:SQL]\n[c:=begin]\n[c: if]\n[c:=end]\nx = [s::if]; y =~ [s:/#a/]" )
    ( "php" "<?php\nFunction f($if) { return $this->class; } # c\n$x = <<<EOT\n \"\nEOT;" "[m:<?php]\n[k:Function] [d:f]($if) { [k:return] $this->class; } [c:# c]\n$x = [s:<<<EOT]\n[s: \"]\n[s:EOT];" )
    ( "sql" "Create TABLE a (b integer); -- c\nselect 'it''s' from \"d\" where e = 1.5" "[k:Create] [k:TABLE] [d:a] (b [t:integer]); [c:-- c]\n[k:select] [s:'it''s'] [k:from] [d:\"d\"] [k:where] e = [n:1.5]" )
    ( "json" "{\"a\": [1, -2.5e+3, true], \"b\" : \"c\\\"d\"}" "{[d:\"a\"]: [[n:1], -[n:2.5e+3], [k:true]], [d:\"b\"] : [s:\"c\\\"d\"]}" )
    ( "yaml" "- a-b: \"c: d\" # e\n  url: http://x#y\n  f: it's, ['g', 1]\n---" "[m:-] [d:a-b]: [s:\"c: d\"] [c:# e]\n  [d:url]: http://x#y\n  [d:f]: it's, [[s:'g'], [n:1]]\n[m:---]" )
    ( "toml" "[a.b]\nc-d = 'e\\' # f\ng = true" "[d:[a.b]]\n[d:c-d] = [s:'e\\'] [c:# f]\n[d:g] = [k:true]" )
    ( "ini" "; a\n[b]\nc.d = it's \"e\" \"f" "[c:; a]\n[d:[b]]\n[d:c.d] = it's [s:\"e\"] \"f" )
    ( "html" "<!doctype html>\n<p class=\"a\">don't &amp; \"x\" 1</p><!-- b\n c --><script a='>'>if (1) \"</p>\"</script><STYLE>.a { b: 1px }</STYLE>"
      "[m:<!doctype] html>\n[k:<p] [d:class]=[s:\"a\"]>don't [n:&amp]; \"x\" 1[k:</p]>[c:<!-- b]\n[c: c -->][k:<script] [d:a]=[s:'>']>if (1) \"[k:</p]>\"[k:</script]>[k:<STYLE]>[t:.a] { [d:b]: [n:1px] }[k:</STYLE]>" )
    ( "html" "<script>if (a<b) { x = '</p>' }</script><b>" "[k:<script]>[k:if] (a<b) { x = [s:'</p>'] }[k:</script]>[k:<b]>" )
    ( "css" "@media (x) { .a:hover { color: #fff !important; margin: -.5em } } /* b */" "[m:@media] (x) { [t:.a]:hover { [d:color]: [n:#fff] [k:!important]; [d:margin]: -[n:.5em] } } [c:/* b */]" )
    ( "make" "CC := gcc\nall: a.o\n\t$(CC) -o $@ $< # b\nifeq (1,2)" "[d:CC] := gcc\n[d:all]: a.o\n\t[t:$(CC)] -o [t:$@] [t:$<] [c:# b]\n[k:ifeq] ([n:1],[n:2])" )
    ( "dockerfile" "# a\nFROM b AS c\nRUN echo \"d\" $E" "[c:# a]\n[k:FROM] b [k:AS] c\n[k:RUN] echo [s:\"d\"] [t:$E]" )
    ( "nasm" "%macro m 1\nstart: MOV eax, [rel .t] ; c\n.t: dq 0x1f, 0ffh, 'a;'" "[m:%macro] [d:m] [n:1]\n[d:start]: [k:MOV] [t:eax], [[m:rel] .t] [c:; c]\n[d:.t]: [m:dq] [n:0x1f], [n:0ffh], [s:'a;']" )
    ( "diff" "diff --git a/x b/x\n--- a/x\n+++ b/x\n@@ -1 +1 @@\n-if \"a\n+b\n c 1 + 2\n++i;" "[m:diff --git a/x b/x]\n[m:--- a/x]\n[m:+++ b/x]\n[t:@@ -1 +1 @@]\n[del:-if \"a]\n[add:+b]\n c 1 + 2\n[add:++i;]" )
    ( "markdown" "# A `b`\n- `c <d>` in 2024 #e\n```py\nif 1: pass\n```\n> f\n````none\n```\n````" "[k:# A `b`]\n[m:-] [s:`c <d>`] in 2024 #e\n[m:```py]\n[k:if] [n:1]: [k:pass]\n[m:```]\n[c:> f]\n[m:````none]\n```\n[m:````]" )
    ( "forth" ": SQ ( n -- n ) Dup * ; \\ c\n.\" hi\" 1+ -5 (a)" "[k::] [d:SQ] [c:( n -- n )] [k:Dup] * [k:;] [c:\\ c]\n[s:.\" hi\"] 1+ [n:-5] (a)" )
    ( "haskell" "{-# X #-}\nmodule M where\nf' :: Int\nf' = 'a' {- a {- b -} -} -- c" "[m:{-# X #-}]\n[k:module] [d:M] [k:where]\n[d:f'] :: [t:Int]\nf' = [s:'a'] [c:{- a {- b -} -}] [c:-- c]" )
    ( "nix" "{ a-b = \"c${toString 1}\"; d = '' e ''' ''${f} ${g} ''; } # h" "{ [d:a-b] = [s:\"c${][t:toString] [n:1][s:}\"]; [d:d] = [s:'' e ''' ''${f} ${]g[s:} '']; } [c:# h]" )
    ( "jai" "main :: () { s := #string END\n if\nEND\n} #import \"Basic\"; /* a /* b */ */" "[d:main] :: () { s := [s:#string END]\n[s: if]\n[s:END]\n} [m:#import] [s:\"Basic\"]; [c:/* a /* b */ */]" )
    let language:str code:str want:str in
        code language marked want assert-str=
        code language check-same
    end
end

test-each "a language of the program"
    ( "if IF iF a" "[k:if] [k:IF] [k:iF] a" )
    ( "def a-b? 1'000 2' int" "[k:def] [d:a-b?] [n:1'000] [n:2]' [t:int]" )
    ( "when X y" "[m:when] [d:X] y" )
    ( "a := 1\n b := a := b == c" "[d:a] := [n:1]\n [d:b] := a := b == c" )
    ( "(* a (* b\n *) c *) d // e" "[c:(* a (* b]\n[c: *) c *)] d [c:// e]" )
    ( "{| a |} {{| b" "[s:{| a |}] {[s:{| b]" )
    ( ">> a\n >> b" "[add:>> a]\n >> b" )
    ( "<a> <b\n<c>" "[d:<a>] <b\n[d:<c>]" )
    ( "='a''b' 'c" "=[s:'a''b'] 'c" )
    ( "a-keyword-that-is-long A-KEYWORD-THAT-IS-LONG2 a-keyword-that-is-lon" "[k:a-keyword-that-is-long] [k:A-KEYWORD-THAT-IS-LONG2] a-keyword-that-is-lon" )
    ( "%%% ty\nif\n%%%\nbegin-l2 x: word a end-l2 word" "[m:%%% ty]\n[k:if]\n[m:%%%]\nbegin-l2 x: [k:word] [d:a] end-l2 word" )
    let code:str want:str in
        code "ty" marked want assert-str=
        code "tiny" check-same
    end
end

test-each "what does not end"
    ( "c" "\"a\nint" "[s:\"a]\n[t:int]" ) ( "c" "/* a\n\nint" "[c:/* a]\n\n[c:int]" ) ( "c" "\"a\\" "[s:\"a\\]" ) ( "c" "'" "[s:']" )
    ( "python" "\"\"\"a\n\"\"" "[s:\"\"\"a]\n[s:\"\"]" ) ( "python" "def" "[k:def]" ) ( "python" "def \n" "[k:def] \n" )
    ( "javascript" "`a ${b" "[s:`a ${]b" ) ( "javascript" "/a\n/" "/a\n/" ) ( "javascript" "}`" "}[s:`]" )
    ( "rust" "r#\"a\"" "[s:r#\"a\"]" ) ( "rust" "'" "'" ) ( "rust" "'\\" "'\\" ) ( "rust" "'a" "[t:'a]" ) ( "rust" "r##" "r##" )
    ( "shell" "a <<X\nif" "a [s:<<X]\n[s:if]" ) ( "shell" "a <<X" "a [s:<<X]" ) ( "shell" "a <<" "a <<" )
    ( "html" "<script>if" "[k:<script]>[k:if]" ) ( "html" "<script" "[k:<script]" ) ( "html" "<" "<" ) ( "html" "<a b=\"c" "[k:<a] [d:b]=[s:\"c]" )
    ( "markdown" "```c\nint" "[m:```c]\n[t:int]" ) ( "markdown" "```" "[m:```]" ) ( "markdown" "a `b" "a `b" )
    ( "l2" ":asm a {\nmov" "[k::asm] [d:a] {\n[k:mov]" ) ( "l2" "[*, a" "[m:[*, a]" ) ( "go" "func (a" "[k:func] (a" )
    ( "json" "{\"a\"" "{[s:\"a\"]" ) ( "c" "1." "[n:1]." ) ( "c" "1e+" "[n:1e]+" ) ( "c" "" "" )
    let language:str code:str want:str in
        code language marked want assert-str=
        code language check-same
    end
end

test "an unknown language is only escaped"
    "if (a < 1 && b > \"c\") 'd'\n" let code:str in
        code "nosuch" highlight_html "if (a &lt; 1 &amp;&amp; b &gt; &quot;c&quot;) 'd'\n" assert-str=
        code "" highlight_html "if (a &lt; 1 &amp;&amp; b &gt; &quot;c&quot;) 'd'\n" assert-str=
        code "nosuch" check-same
    end
end

test "the spans as they are written"
    "+a\n-<b>\n" "diff" highlight_html "<span class=\"add\">+a</span>\n<span class=\"del\">-&lt;b&gt;</span>\n" assert-str=
    "if \"&\" # x\n1" "python" highlight_html "<span class=\"k\">if</span> <span class=\"s\">&quot;&amp;&quot;</span> <span class=\"c\"># x</span>\n<span class=\"n\">1</span>" assert-str=
end

test-each "a language's names, in any case" ( "Python" ) ( "py" ) ( "PYI" ) ( "python3" )
    let language:str in "if" language marked "[k:if]" assert-str= end
end

# ---------------------------------------------------------------------------
#  Lines
# ---------------------------------------------------------------------------

# (what is written for a name: <NAME>, <=NAME> where it is defined, nothing for "plain")
[*, sb:ptr, name:str | defined:bool] -> [* | written:bool]
word named
    let sb name:str defined in
        name "plain" streq if 0 as bool ret end
        sb '<' strbuf_append_char defined if '=' strbuf_append_char end name strbuf_append '>' strbuf_append_char drop
        1 as bool
    end
end

test-each "names that the program writes"
    ( "l2" "word go plain x@ 12 \"s\" if end # c" "<span class=\"k\">word</span> <=go> plain <x@> <span class=\"n\">12</span> <span class=\"s\">&quot;s&quot;</span> <span class=\"k\">if</span> <span class=\"k\">end</span> <span class=\"c\"># c</span>" )
    ( "python" "def f(a): return a&b" "<span class=\"k\">def</span> <=f>(<a>): <span class=\"k\">return</span> <a>&amp;<b>" )
    ( "nothing" "a < b" "a &lt; b" )
    ( "l2" "word plain a" "<span class=\"k\">word</span> <span class=\"d\">plain</span> <a>" )
    let language:str code:str html:str in
        code language &named highlight_html_with let out:str in out html assert-str= out str_free end
    end
end

test "the lines of the result"
    "/* a\n\n b */ int x;\r\n<\n" "c" highlight_lines let html:str rows in
        rows strlist_len 4 assert=
        rows 0 strlist_get "<span class=\"c\">/* a</span>" assert-str=
        rows 1 strlist_get "" assert-str=
        rows 2 strlist_get "<span class=\"c\"> b */</span> <span class=\"t\">int</span> x;\r" assert-str=
        rows 3 strlist_get "&lt;" assert-str=
        rows strlist_free html str_free
    end
    "" "c" highlight_lines let html:str rows in
        rows strlist_len 0 assert= html "" assert-str=
        rows strlist_free html str_free
    end
end

# ---------------------------------------------------------------------------
#  Which language
# ---------------------------------------------------------------------------

test-each "the language of a file"
    ( "a.sl" "" "l2" ) ( "/x/y.d/b.PY" "" "python" ) ( "a.h" "" "c" ) ( "a.b.cpp" "" "cpp" ) ( "Makefile" "" "make" ) ( "x/Dockerfile" "" "dockerfile" )
    ( "Dockerfile.dev" "" "dockerfile" ) ( "Makefile.am" "" "make" ) ( ".bashrc" "" "shell" ) ( "a.tsx" "" "typescript" ) ( "Cargo.lock" "" "toml" )
    ( "a.tiny" "" "tiny" ) ( "Tinyfile" "" "tiny" ) ( "a" "" "" ) ( "" "" "" ) ( "a.nosuch" "" "" ) ( "a." "" "" ) ( "." "" "" ) ( "x/" "" "" ) ( "c" "" "" )
    ( "run" "#!/bin/sh" "shell" ) ( "run" "#!/usr/bin/env python3" "python" ) ( "run" "#! /usr/bin/env -S A=b node --x\nabc" "javascript" )
    ( "run" "#!/usr/bin/python3.12 -u\n" "python" ) ( "run" "#!/opt/tiny" "tiny" ) ( "run" "#!/usr/bin/env" "" ) ( "run" "#!" "" ) ( "run" "#!  " "" ) ( "run" "# !/bin/sh" "" )
    ( "a.py" "#!/bin/sh" "python" ) ( "a.x" "#!/bin/sh" "shell" )
    let path:str line:str want:str in path line language_of want assert-str= end
end

# ---------------------------------------------------------------------------
#  Any input
# ---------------------------------------------------------------------------

# What the languages look for, a blank between.
const PIECES "# ## \" \"\"\" ' ''' ` `` ``` ~~~ // /* */ (* *) {- -} {-# #-} -- --[ --[[ --[= [[ ]] [= ]= [* ] [ { } ${ #{ ( ) < > </ <!-- --> <? <?php ?> <script <script> </script> <style> </style> :asm q( \\ \\\" \\' \\\\ $ $( $' $\" @ @\" $@\" << <<- <<~ <<< <<X <<'X' <<\"X\" <<<X X #string r# r#\" r\" \"# R\"( R\"x( )x\" )\" %{ %w[ =begin =end : :: := = == + - * / % & ; , . .. ... 1 0x1f 1e+5 1'0 .5 é \xff \xc3 \xe2\x82 if def word struct func class -> => |} {{ {| %%% begin-l2 end-l2 md l2 html js ty +++ --- @@ diff ! !! [[ ''$ '' \\u{1} \\x41 a_b c-d"

# A text of n random pieces, blanks, line ends and bytes.
[*, rng:ptr, pieces:List(str) | n:int] -> [* | own s:str]
word random-text
    let rng pieces n in
        256 strbuf_new let sb in
            n for
                rng 16 rng_below let k in
                    k 2 < if sb ' ' strbuf_append_char drop
                    elif k 3 < if sb 10 strbuf_append_char drop
                    elif k 4 < if sb rng 256 rng_below strbuf_append_char drop
                    elif k 5 < if sb "\n\t" strbuf_append drop
                    else sb pieces rng pieces strlist_len rng_below strlist_get strbuf_append drop end
                end
            end
            sb strbuf_detach
        end
    end
end

test-each "random pieces are the same without their spans" ( 1 60 8 ) ( 2 60 40 ) ( 3 8 600 )
    let seed times n in
        16 alloc seed 7 pcg32_init PIECES split_ws LANGUAGES split_ws let rng pieces languages in
            languages foreach let language:str in
                times for
                    rng pieces n random-text let s:str in
                        s language check-same
                        s str_free
                    end
                end
            end end
        end
    end
end

test "every byte, and every short text of some"
    256 strbuf_new let sb in
        256 for i in sb i strbuf_append_char 'a' strbuf_append_char i strbuf_append_char drop end
        LANGUAGES split_ws foreach let language:str in sb strbuf_str language check-same end end
    end
    "\"'`/*{<#\\\n$a" let few:str in
        8 alloc let p in
            LANGUAGES split_ws foreach let language:str in
                few.len few.len * few.len * for i in
                    p few.ptr i few.len % + u8@ u8!
                    p 1 + few.ptr i few.len / few.len % + u8@ u8!
                    p 2 + few.ptr i few.len few.len * / + u8@ u8!
                    p 3 language check-same
                end
            end end
        end
    end
end

test "the end of a text is not read past"
    # (it ends where a page does that nothing comes after)
    0 8192 PROT_READ PROT_WRITE bor MAP_PRIVATE MAP_ANONYMOUS bor -1 0 syscall.mmap let page in
        page 4096 + 4096 0 syscall.mprotect 0 assert=
        LANGUAGES split_ws foreach let language:str in
            "if|\"a|/*|'|r#|<script|1.|a <<X\nb|\\|```c\nint|&&&|a-keyword-that-is-long|x = <<<<" '|' split_char foreach let s:str in
                page 4096 + s.len - s.ptr s.len memcpy 2drop
                page 4096 + s.len - s.len language check-same
            end end
        end end
    end
end

# ---------------------------------------------------------------------------
#  Time
# ---------------------------------------------------------------------------

# The processor's time this program took so far, in ns.
[*] -> [* | ns:int]
word cpu-ns 2 clock_read swap 1000000000 * + end

# The milliseconds of it that the text takes.
[*, code:str | language:str] -> [* | ms:int]
word time-of
    cpu-ns let code:str language:str start in
        code language highlight_html str_free
        cpu-ns start - 1000000 /
    end
end

test-each "no text takes long" ( "" ) ( " " ) ( "\n" )
    # (40 KB of each piece, and with what stands between them; a time that grew with
    # the square of the length would be minutes)
    let between:str in
        PIECES split_ws LANGUAGES split_ws let pieces languages in
            pieces foreach let piece:str in
                piece between str_cat let one:str in
                    one 40000 one.len / str_repeat let code:str in
                        languages foreach let language:str in
                            code language time-of 1000 >= if language puts piece puts "it takes too long" fail-test end
                        end end
                        code str_free
                    end
                    one str_free
                end
            end end
        end
    end
end

test-each "nor does one of two pieces"
    ( "javascript" "/[" ) ( "javascript" "/ " ) ( "javascript" "`${" ) ( "javascript" "`${}" ) ( "lua" "[=" ) ( "lua" "[====" ) ( "rust" "r#####" ) ( "rust" "#[" )
    ( "shell" " <<a" ) ( "shell" " <<a\n" ) ( "shell" "${" ) ( "l2" ":asm " ) ( "l2" ":asm {" ) ( "html" "<script " ) ( "html" "<script>" ) ( "html" "<script></script>" )
    ( "go" "func (" ) ( "go" "func   " ) ( "markdown" "```\n~~~\n" ) ( "markdown" "```a\n" ) ( "markdown" "````md\n```md\n" ) ( "markdown" "** " ) ( "markdown" "](" )
    ( "make" "$(" ) ( "make" "a   " ) ( "haskell" "{{- -" ) ( "haskell" "{-" ) ( "ini" "\"\\\"" ) ( "cpp" "R\"aaaaaaaaaaaa" ) ( "cpp" "R\"a(" ) ( "ruby" "\"#{" ) ( "nix" "''''$" )
    let language:str one:str in
        one 1000000 one.len / str_repeat language time-of 2000 assert<
    end
end

test "a language's files are read quickly"
    # (100 MB/s and more in a program made with -O2; a busy computer is given time)
    "stdlib/str.sl" root-path file_read assert-true 20 str_repeat let code:str in
        code "l2" time-of 1 max let ms in code.len ms / 1000 / 2 assert> end
    end
end

# ---------------------------------------------------------------------------
#  Errors in a declaration
# ---------------------------------------------------------------------------

test-each "a wrong line of a language"
    ( "    colour red" "'colour' says nothing of a language here" "3:5" )
    ( "    also x\n    line red #" "'red' is no class: plain, keyword, type" "4:5" )
    ( "    line comment" "`line` has a class and 1 text after it" "3:5" )
    ( "    block text a" "`block` has a class and 2 texts after it" "3:5" )
    ( "    line comment # twice" "'twice' says nothing here" "3:5" )
    ( "    quote text a b after" "a text is missing after `after`" "3:5" )
    ( "    line comment 123456789" "'123456789' is too long here: 8 bytes at most" "2:10" )
    ( "    keywords A\n    any-case" "`any-case` stands before the words" "4:5" )
    ( "    line comment {x}" "a { that is only a character is written {{ here" "3:18" )
    let s:str m:str at:str in
        "bad.sl" "import libs/highlight.sl\nlanguage bad\n" s str_cat "\nend\nword main 0 end\n" str_cat write-scratch let p:str in
            scratch l2s-in p cmd_arg "--check" cmd_arg run
        end
        code 1 assert=
        err "error[language-invalid]: " m str_cat assert-contains
        err "bad.sl:" at str_cat assert-contains
    end
end

test "a program that imports it under a prefix, and a library"
    "p.sl" "import libs/highlight.sl as h
import stdlib.sl
h.language mine
    keywords foo
end
word main \"foo if\" \"mine\" h.highlight_html puts \"if\" \"py\" h.highlight_html puts \"a.mine\" \"\" h.language_of puts 0 end
" write-scratch let p:str in
        scratch l2s-in p cmd_arg "--run" cmd_arg run
    end
    out "<span class=\"k\">foo</span> if\n<span class=\"k\">if</span>\n" assert-contains
    "lib.sl" "import libs/highlight.sl
language mine
    keywords foo
end
[*] -> [* | n:int]
preserve word marks \"foo\" \"mine\" highlight_html nip end
" write-scratch let p:str in
        scratch l2s-in p cmd_arg "--artifact" cmd_arg "obj" cmd_arg run
    end
    code 0 assert=
end
