# html.sl: what a page writes for its values, the addresses it lets through, and
# the errors of wrong HTML and of values where none can stand, at their place.
#
#   tools/l2tests/run.sh tools/l2tests/test_html.sl

import ./support.sl
import libs/html.sl
import enum.sl

enum Level Low High end
type Count int

struct Repo
    field name str
    field address str
    field stars int
    field private? bool
    field level Level
end

# ---------------------------------------------------------------------------
#  Pages
# ---------------------------------------------------------------------------

page repo-line(r:Repo)
    <li class="repo">
        <a href="{r.address@}">{r.name@}</a>
        {r.private?@ if}<b>private</b>{elif r.stars@ 100 > if}<b>liked</b>{else}<i>-</i>{end}
    </li>
end

page layout(title:str, n:Count)
    <!DOCTYPE html>
    <!-- not in the page -->
    <HTML lang="en"><head><title>{title} ({n})</title></head>
    <body>{# nor this, it's }<main>{content}</main></body></html>
end

page frame()
    <hr>
    {content}
    <hr>
end

page repo-list(repos:List(Repo), more:str)
    {"L2 & more" 3 as Count layout}
        <ul>
            {repos foreach let r in}{r repo-line}{end end}
        </ul>
        {frame}{more raw-html}{end}
    {end}
end

# One that stands in others itself.
page part-of(title:str, n:int)
    {frame}
        {title n 1 + as Count layout}
            <h1>{title}</h1>
            {content}
            <p>{n}</p>
        {end}
        <i>after</i>
    {end}
end

page owner(r:Repo|0, more:str)
    <p>{r if}{r.name@}{else}nobody{end}{more}</p>
end
page inner(s:str)
    {s 4 part-of}<b>{s}</b>{end}
end

page tree(n:int)
    <ul><li>{n}{n 0 > if}{n 1 - tree}{end}</li></ul>
end

page places(s:str, n:int, l:Level)
    <a href="{s}" title='{s}' data-n="{n}">1</a>
    <a href="/x/{s}/y?q={s}#{s}">2</a>
    <a href="/{n}" {n 1 == if}hidden{end} style="width: {n}%">3</a> {l} {n 1 == if "one" else "more" end}
end

page plain(names:List(str))
    <p>it's "so" &copy; {{a}} { b } \n</p>
    <pre>
  a  b
</pre>
    <script>if (a < b) { x = {}; }</script>
    <svg viewBox="0 0 8 8"><path d="M0 0h8"/><linearGradient id="g"/></svg>
    <input name=" a  b " required><br>
    {names foreach let s:str in}<x-tag any="{s}">{s}</x-tag>{end end}
    {0 3 range i in}{i as int}{end}
end

page empty()
end

[*, name:str, address:str, stars:int | private:bool] -> [* | r:Repo]
word repo
    Repo.size alloc let name:str address:str stars private r:Repo in
        name r.name! address r.address! stars r.stars! private r.private?! Level.High r.level! r
    end
end

[* | sb:ptr] -> [* | s:str]
word written strbuf_str str_copy end

test "numbers computed in a page need no `as int`"
    "import libs/html.sl\nword puts-page strbuf_str puts end\npage p(n:int)\n    {n 1 +} {n n *} {3 for i in}{i 2 * n +},{end}\nend\nword main 256 strbuf_new let sb in 5 sb p sb puts-page end 0 end\n" 0
    drop let s:str in "nums.sl" s write-scratch let p:str in scratch l2s-in "--no-artifact" cmd_arg "--script" cmd_arg p cmd_arg run end end
    code 0 assert= out "6 25 5,7,9," assert-contains
end

test "a list of repositories in a layout"
    4 da_new as List(Repo)
    "l2" "/igor/l2" 3 1 repo da_push "a<b>" "javascript:x" 101 0 repo da_push "c" "" 1 0 repo da_push
    64 strbuf_new let repos sb in
        repos "<p>raw</p>" sb repo-list
        sb strbuf_str "<!DOCTYPE html>
<html lang=\"en\"><head><title>L2 &amp; more (3)</title></head>
<body><main>
<ul>
<li class=\"repo\">
<a href=\"/igor/l2\">l2</a>
<b>private</b>
</li><li class=\"repo\">
<a href=\"#\">a&lt;b&gt;</a>
<b>liked</b>
</li><li class=\"repo\">
<a href=\"\">c</a>
<i>-</i>
</li>
</ul>
<hr>
<p>raw</p>
<hr>
</main></body></html>" assert-str=
    end
end

test "a page around others that stands in others"
    64 strbuf_new let sb in
        "<" sb inner
        sb strbuf_str "<hr>

<!DOCTYPE html>
<html lang=\"en\"><head><title>&lt; (5)</title></head>
<body><main>
<h1>&lt;</h1>
<b>&lt;</b>
<p>4</p>
</main></body></html>
<i>after</i>

<hr>" assert-str=
    end
end

page choices(n:int, on:bool)
    <select name="n">
        {3 for i in}<option value="{i}" selected="{i n ==}">{i}</option>{end}
    </select>
    <input type="checkbox" checked="{on}" disabled="{on not}" required>
end

test "attributes that are there or not"
    64 strbuf_new let sb in
        1 1 as bool sb choices
        sb strbuf_str "<select name=\"n\">
<option value=\"0\" >0</option><option value=\"1\" selected>1</option><option value=\"2\" >2</option>
</select>
<input type=\"checkbox\" checked  required>" assert-str=
    end
end

page counted(n:int, m:int)
    <p class="{n 1 == if "one" elif n 2 == and-if m 5 < end if "two" elif n 3 == or-if m 9 == end if "three" else "more" end}">
        {n 1 == and-if m 1 == end if}both{elif n 2 == or-if m 2 == end if}either{else}none{end}
        {n and-if m 7 == end or-if n 9 == end if}odd{end}
    </p>
end

[*, n:int, m:int | text:str] -> [*]
word counted_is
    256 strbuf_new let n m text:str sb in
        n m sb counted
        sb strbuf_str text assert-str=
        sb strbuf_free
    end
end

test "code whose conditions have ends of their own"
    1 1 "<p class=\"one\">\nboth\n\n</p>" counted_is
    2 0 "<p class=\"two\">\neither\n\n</p>" counted_is
    4 7 "<p class=\"more\">\nnone\nodd\n</p>" counted_is
    5 9 "<p class=\"three\">\nnone\n\n</p>" counted_is
end

test "a page that calls itself"
    64 strbuf_new let sb in
        2 sb tree
        sb strbuf_str "<ul><li>2<ul><li>1<ul><li>0</li></ul></li></ul></li></ul>" assert-str=
    end
end

test "a value that may be 0"
    256 strbuf_new let sb in
        0 as Repo "." sb owner
        sb strbuf_str "<p>nobody.</p>" assert-str=
        sb strbuf_free
    end
end

test "a value by the place it is in"
    64 strbuf_new let sb in
        "a&b/?é \"'<" 1 Level.Low sb places
        sb strbuf_str "<a href=\"a&amp;b/?%C3%A9%20%22%27%3C\" title='a&amp;b/?é &quot;&#39;&lt;' data-n=\"1\">1</a>
<a href=\"/x/a%26b/%3F%C3%A9%20%22%27%3C/y?q=a%26b%2F%3F%C3%A9%20%22%27%3C#a%26b%2F%3F%C3%A9%20%22%27%3C\">2</a>
<a href=\"/1\" hidden style=\"width: 1%\">3</a> Low one" assert-str=
    end
end

test "text that is no code, and what stays as it is"
    64 strbuf_new let sb in
        strlist_new "x" strlist_push "<y>" strlist_push sb plain
        sb empty
        sb strbuf_str "<p>it's \"so\" &copy; {a}} { b } \\n</p>
<pre>
  a  b
</pre>
<script>if (a < b) { x = {}; }</script>
<svg viewBox=\"0 0 8 8\"><path d=\"M0 0h8\"/><linearGradient id=\"g\"/></svg>
<input name=\" a  b \" required><br>
<x-tag any=\"x\">x</x-tag><x-tag any=\"&lt;y&gt;\">&lt;y&gt;</x-tag>
012" assert-str=
    end
end

test-each "an address"
    ( "https://a.b/c?d=e#f" 1 ) ( "HTTP://a" 1 ) ( "mailto:a@b" 1 ) ( "/a:b" 1 ) ( "a/b:c" 1 ) ( "?a:b" 1 ) ( "" 1 ) ( "//a" 1 )
    ( "javascript:alert(1)" 0 ) ( "JavaScript:x" 0 ) ( "java\tscript:x" 0 ) ( "java\nscript:x" 0 ) ( "data:text/html,x" 0 )
    ( "\x01javascript:x" 0 ) ( ":x" 0 ) ( "vbscript:x" 0 ) ( "a b" 0 )
    let s:str ok in s html_url_safe? ok assert= end
end

# ---------------------------------------------------------------------------
#  Errors
# ---------------------------------------------------------------------------

test-each "wrong HTML"
    ( "<dvi>x</dvi>" "HTML has no element <dvi>" "3:1" )
    ( "<div>\n  <b>x</i></div>" "</i>, but the <b> of line 4 is open" "4:7" )
    ( "<ul><li>x</ul>" "</ul>, but the <li> of line 3 is open" "3:10" )
    ( "x</p>" "</p> ends nothing: no element is open" "3:2" )
    ( "it's \"x\" <b>y" "this <b> is not closed: </b>" "3:10" )
    ( "<br></br>" "<br> has no end tag" "3:5" )
    ( "<div/>" "/> does not end a <div> in HTML: write <div></div>" "3:1" )
    ( "<b" "this <b> does not end" "3:1" )
    ( "a < b" "a < that starts no tag is written &lt;" "3:3" )
    ( "<!-- x" "this comment has no -->" "3:1" )
    ( "{# x" "this comment has no }" "3:1" )
    ( "<b clas=\"x\">y</b>" "HTML has no attribute clas" "3:4" )
    ( "<b id=\"x\" ID=\"y\">y</b>" "<b> has id twice" "3:11" )
    ( "<b id=x>y</b>" "the value of id stands in quotes: id=\"...\"" "3:4" )
    ( "<b id=\"x\"class=\"y\">y</b>" "a blank stands between two attributes" "3:10" )
    ( "<b \"x\">y</b>" "this cannot stand in a tag" "3:4" )
    ( "<img src=\"/x\">" "an <img> says in alt=\"...\" what it shows" "3:1" )
    ( "<p>a<div>b</div></p>" "<div> cannot stand in the <p> of line 3" "3:5" )
    ( "<a href=\"/\"><b><a href=\"/\">x</a></b></a>" "<a> in the <a> of line 3" "3:16" )
    ( "<div><li>x</li></div>" "<li> stands in <ul> or <ol> or <menu>, not in <div>" "3:6" )
    ( "<a href=\"javascript:x()\">x</a>" "a script stands in a file of its own" "3:10" )
    let s:str m:str at:str in s m at wrong end
end

test-each "wrong code in a page"
    ( "{n 1 == if}<b>{end}</b>" "<b> of line 3 is still open: what a block opens it closes" "3:16" )
    ( "<b>{n 1 == if}</b>{end}" "</b> ends an element from outside of the block of line 3" "3:15" )
    ( "{n 1 == if}<b{else}x{end}>y</b>" "the block of line 3 starts between tags and ends in a tag" "3:15" )
    ( "{n 1 == if}x" "this block has no {end}" "3:1" )
    ( "x{end}" "end belongs to no block" "3:3" )
    ( "{else}" "else belongs to no block" "3:2" )
    ( "<b {n}>x</b>" "a value in a tag stands in quotes: name=\"{...}\"" "3:4" )
    ( "<b id={n}>x</b>" "the value of id stands in quotes" "3:4" )
    ( "<script>x({n})</script>" "no value can stand in a <script>" "3:11" )
    ( "<b onclick=\"f({n})\">x</b>" "no value can stand in onclick" "3:15" )
    ( "<b style=\"color: {s}\">x</b>" "in a style only a number can stand" "3:18" )
    ( "{n s}" "a { } writes one value" "3:1" )
    ( "{n if}{content}{end}" "{content} stands in no block but a page around it" "3:7" )
    ( "<input checked=\"{n}\">" "checked is there or not: its value is a bool, and this is 'int'" "3:17" )
    ( "<input checked=\"{s}\">" "checked is there or not: its value is a bool, and this is a text" "3:17" )
    ( "<input checked=\"{b}x\">" "checked is there or not: its value is one { } that leaves a bool" "3:8" )
    ( "<input checked=\"{b}{b}\">" "checked is there or not: its value is one { } that leaves a bool" "3:8" )
    ( "<input checked=\"{n if}{end}\">" "checked is there or not: its value is one { } that leaves a bool" "3:8" )
    ( "{n n}" "this leaves two values, and a { } writes one" "3:1" )
    ( "{b}" "a page writes texts and numbers, not a 'bool': {... if}yes{else}no{end}" "3:1" )
    ( "{p}" "a page writes texts and numbers, not a 'ptr'" "3:1" )
    ( "{p @}" "the type of this value is not known here: say it, {... as int}" "3:1" )
    ( "<b title=\"{n other}\">x</b>" "other writes HTML: it stands between tags, not in one" "3:14" )
    ( "{n around}" "this block has no {end}" "3:4" )
    ( "{n around n}" "around is a page around others: {... around} ... {end}" "3:4" )
    let s:str m:str at:str in s m at wrong end
end

test "an unknown word and a field, in a page"
    "bad.sl" "import libs/html.sl\npage bad(n:int)\n<b title=\"it's\">{n nosuch}</b>\nend\nword main 0 end\n" write-scratch let p:str in
        scratch l2s-in p cmd_arg "--check" cmd_arg run
    end
    code 1 assert=
    err "bad.sl:3:20" assert-contains
end

test "a text that is made in a loop, whose type is not known"
    "bad.sl" "import libs/html.sl\nimport fmt.sl\npage bad(n:int)\n{3 for i in}{i \"%d\" sprintf}{end}\nend\nword main 0 end\n" write-scratch let p:str in
        scratch l2s-in p cmd_arg "--check" cmd_arg run
    end
    code 1 assert=
    err "a { } writes one value, a text or a number, and this leaves something else" assert-contains
    err "bad.sl:4:13" assert-contains
end

test "a page's values have types"
    "bad.sl" "import libs/html.sl\npage bad(a, b:int)\nx\nend\nword main 0 end\n" write-scratch let p:str in
        scratch l2s-in p cmd_arg "--check" cmd_arg run
    end
    code 1 assert=
    err "error[html-invalid]: say the type of a: a:str" assert-contains
    err "bad.sl:2:10" assert-contains
end

[*, a:str, b:str | c:str] -> [* | s:str]
word s+3 str_cat str_cat end

# The body in a page of a program: that error at that line and column.
[*, body:str, message:str | at:str] -> [*]
word wrong
    let s:str m:str at:str in
        "helpers.sl" "import libs/html.sl\npage other(n:int)\nx\nend\npage around(n:int)\n{content}\nend\n" write-scratch 2drop
        "bad.sl" "import helpers.sl\npage bad(n:int, s:str, p:ptr, b:bool)\n" s "\nend\nword main 0 end\n" s+3 write-scratch let p:str in
            scratch l2s-in p cmd_arg "--check" cmd_arg run
        end
        code 1 assert=
        err "error[html-invalid]: " m str_cat assert-contains
        err "bad.sl:" at "\n" s+3 assert-contains
    end
end
