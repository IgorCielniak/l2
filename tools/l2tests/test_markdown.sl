# markdown.sl: what each part of Markdown becomes, that nothing of a stranger's text gets out
# of its place (tags, attributes, addresses, also in random mixes), and that no text takes long.
#
#   tools/l2tests/run.sh tools/l2tests/test_markdown.sl

import ./support.sl
import web/markdown.sl
import web/html.sl
import rand.sl
import lang/short_circuit.sl

[*, text:str | want:str] -> [*]
word gives
    let text:str want:str in
        text 0 as Markdown markdown_html let got:str in got want assert-str= got str_free end
    end
end

[*, text:str | want:str] -> [*]
word gives-part
    let text:str want:str in
        text 0 as Markdown markdown_html let got:str in got want assert-contains got str_free end
    end
end

# The two texts have the same HTML.
[*, a:str | b:str] -> [*]
word same
    0 as Markdown markdown_html let a:str want:str in a want gives want str_free end
end

# ---------------------------------------------------------------------------
#  Blocks
# ---------------------------------------------------------------------------

test-each "paragraphs, headings and rules"
    ( "" "" )
    ( " \n\t\n" "" )
    ( "one\n  two\n\n\nthree  " "<p>one\ntwo</p>\n<p>three</p>\n" )
    ( "# One #\n##\n### a#b ##c \\#\n#five\n####### seven" "<h1 id=\"doc-one\">One</h1>\n<h2></h2>\n<h3 id=\"doc-ab-c-\">a#b ##c #</h3>\n<p>#five\n####### seven</p>\n" )
    ( "One\ntwo\n===\nThree\n---\n" "<h1 id=\"doc-one-two\">One\ntwo</h1>\n<h2 id=\"doc-three\">Three</h2>\n" )
    ( "***\n- - -\n_ _\n" "<hr>\n<hr>\n<p>_ _</p>\n" )
    ( "a\n***\nb\n\n---\n===\n" "<p>a</p>\n<hr>\n<p>b</p>\n<hr>\n<p>===</p>\n" )
    ( "a\r\nb\rc" "<p>a\nb\nc</p>\n" )
    ( "\xef\xbb\xbf# a" "<h1 id=\"doc-a\">a</h1>\n" )
    let text:str want:str in text want gives end
end

test-each "code"
    ( "    a\n\n      b\n\t<c>\n\n\nd" "<pre><code>a\n\n  b\n&lt;c&gt;\n</code></pre>\n<p>d</p>\n" )
    ( "a\n    b" "<p>a\nb</p>\n" )
    ( "```\n<a>\n*b*\n``\n```\nc" "<pre><code>&lt;a&gt;\n*b*\n``\n</code></pre>\n<p>c</p>\n" )
    ( "~~~ l2  more\nx\n~~~~\n" "<pre><code class=\"language-l2\">x\n</code></pre>\n" )
    ( "  ```\n   a\n b\n  ```" "<pre><code> a\nb\n</code></pre>\n" )
    ( "```\nopen\n\nto the end" "<pre><code>open\n\nto the end\n</code></pre>\n" )
    ( "``` a`b\nc" "<p>``` a`b\nc</p>\n" )
    ( "> ```\n> a\nb" "<blockquote>\n<pre><code>a\n</code></pre>\n</blockquote>\n<p>b</p>\n" )
    ( "```c&#9;x&quot;\n```" "<pre><code class=\"language-c\"></code></pre>\n" )
    ( "```\"><b>\n```" "<pre><code class=\"language-&quot;&gt;&lt;b&gt;\"></code></pre>\n" )
    let text:str want:str in text want gives end
end

test-each "quotes"
    ( "> a\nb\n> c\n\nd" "<blockquote>\n<p>a\nb\nc</p>\n</blockquote>\n<p>d</p>\n" )
    ( ">a\n>\n>> b" "<blockquote>\n<p>a</p>\n<blockquote>\n<p>b</p>\n</blockquote>\n</blockquote>\n" )
    ( "> # a\n> - b\n" "<blockquote>\n<h1 id=\"doc-a\">a</h1>\n<ul>\n<li>b</li>\n</ul>\n</blockquote>\n" )
    ( ">" "<blockquote>\n</blockquote>\n" )
    ( ">\t\ta" "<blockquote>\n<pre><code>  a\n</code></pre>\n</blockquote>\n" )
    ( "> a\n---" "<blockquote>\n<p>a</p>\n</blockquote>\n<hr>\n" )
    let text:str want:str in text want gives end
end

test-each "lists"
    ( "- a\n- b\n* c" "<ul>\n<li>a</li>\n<li>b</li>\n</ul>\n<ul>\n<li>c</li>\n</ul>\n" )
    ( "- a\n\n- b" "<ul>\n<li>\n<p>a</p>\n</li>\n<li>\n<p>b</p>\n</li>\n</ul>\n" )
    ( "- a\n  - b\n    1. c\n- d" "<ul>\n<li>a\n<ul>\n<li>b\n<ol>\n<li>c</li>\n</ol>\n</li>\n</ul>\n</li>\n<li>d</li>\n</ul>\n" )
    ( "- a\n\n  b\n- c" "<ul>\n<li>\n<p>a</p>\n<p>b</p>\n</li>\n<li>\n<p>c</p>\n</li>\n</ul>\n" )
    ( "- a\n  - b\n\n  - c\n- d" "<ul>\n<li>a\n<ul>\n<li>\n<p>b</p>\n</li>\n<li>\n<p>c</p>\n</li>\n</ul>\n</li>\n<li>d</li>\n</ul>\n" )
    ( "- ```\n  a\n\n  b\n  ```\n- c" "<ul>\n<li>\n<pre><code>a\n\nb\n</code></pre>\n</li>\n<li>c</li>\n</ul>\n" )
    ( "7. a\n8. b\n9) c" "<ol start=\"7\">\n<li>a</li>\n<li>b</li>\n</ol>\n<ol start=\"9\">\n<li>c</li>\n</ol>\n" )
    ( "a\n2. b\n1. c" "<p>a\n2. b</p>\n<ol>\n<li>c</li>\n</ol>\n" )
    ( "-\n- a\n-   \n" "<ul>\n<li></li>\n<li>a</li>\n<li></li>\n</ul>\n" )
    ( "-\n\n  a" "<ul>\n<li></li>\n</ul>\n<p>a</p>\n" )
    ( "- a\nlazy\n\nb" "<ul>\n<li>a\nlazy</li>\n</ul>\n<p>b</p>\n" )
    ( "1234567890. a\n-b" "<p>1234567890. a\n-b</p>\n" )
    ( "-     code\n" "<ul>\n<li>\n<pre><code>code\n</code></pre>\n</li>\n</ul>\n" )
    ( "- # a\n- b\n  ---" "<ul>\n<li>\n<h1 id=\"doc-a\">a</h1>\n</li>\n<li>\n<h2 id=\"doc-b\">b</h2>\n</li>\n</ul>\n" )
    let text:str want:str in text want gives end
end

test "tasks"
    "- [ ] a\n- [x] *b*\n- [y] c\n- [X]\n1. [X] d\n\n[ ] e" "<ul>
<li class=\"task\"><input type=\"checkbox\" disabled> a</li>
<li class=\"task\"><input type=\"checkbox\" disabled checked> <em>b</em></li>
<li>[y] c</li>
<li>[X]</li>
</ul>
<ol>
<li class=\"task\"><input type=\"checkbox\" disabled checked> d</li>
</ol>
<p>[ ] e</p>
" gives
end

test-each "tables"
    ( "| a | b |\n|---|---|\n| 1 | *2* |\n\nc" "<table>\n<thead>\n<tr>\n<th>a</th>\n<th>b</th>\n</tr>\n</thead>\n<tbody>\n<tr>\n<td>1</td>\n<td><em>2</em></td>\n</tr>\n</tbody>\n</table>\n<p>c</p>\n" )
    ( "a|b|c\n:-|:-:|-:" "<table>\n<thead>\n<tr>\n<th align=\"left\">a</th>\n<th align=\"center\">b</th>\n<th align=\"right\">c</th>\n</tr>\n</thead>\n</table>\n" )
    ( "|a|b|\n|-|-|\n|1\n|1|2|3|" "<table>\n<thead>\n<tr>\n<th>a</th>\n<th>b</th>\n</tr>\n</thead>\n<tbody>\n<tr>\n<td>1</td>\n<td></td>\n</tr>\n<tr>\n<td>1</td>\n<td>2</td>\n</tr>\n</tbody>\n</table>\n" )
    ( "|`a\\|b`|\\||\n|-|-|" "<table>\n<thead>\n<tr>\n<th><code>a|b</code></th>\n<th>|</th>\n</tr>\n</thead>\n</table>\n" )
    ( "a|b\n-|-|-\n" "<p>a|b\n-|-|-</p>\n" )
    ( "text\n|a|\n|-|\n> q" "<p>text</p>\n<table>\n<thead>\n<tr>\n<th>a</th>\n</tr>\n</thead>\n</table>\n<blockquote>\n<p>q</p>\n</blockquote>\n" )
    ( "> |a|\n> |-|\nb" "<blockquote>\n<table>\n<thead>\n<tr>\n<th>a</th>\n</tr>\n</thead>\n</table>\n</blockquote>\n<p>b</p>\n" )
    ( "[a]: /b\n-|-\n" "<p>-|-</p>\n" )
    let text:str want:str in text want gives end
end

# ---------------------------------------------------------------------------
#  Text
# ---------------------------------------------------------------------------

test-each "emphasis"
    ( "*a* _b_ **c** __d__ ***e***" "<p><em>a</em> <em>b</em> <strong>c</strong> <strong>d</strong> <em><strong>e</strong></em></p>\n" )
    ( "a_b_c a*b*c * d * 2*3" "<p>a_b_c a<em>b</em>c * d * 2*3</p>\n" )
    ( "**a*b**c*" "<p><strong>a*b</strong>c*</p>\n" )
    ( "*a **b* c**" "<p><em>a <em><em>b</em> c</em></em></p>\n" )
    ( "**a* b*" "<p><em><em>a</em> b</em></p>\n" )
    ( "*a**b*" "<p><em>a**b</em></p>\n" )
    ( "**a *b* c**d" "<p><strong>a <em>b</em> c</strong>d</p>\n" )
    ( "****a****" "<p><strong><strong>a</strong></strong></p>\n" )
    ( "**a*" "<p>*<em>a</em></p>\n" )
    ( "*(a)*b \"*c*\" _(d)_." "<p>*(a)*b &quot;<em>c</em>&quot; <em>(d)</em>.</p>\n" )
    ( "a*\xe2\x80\x9cb\xe2\x80\x9d* *\xc2\xa0d* \xe2\x82\xac*e*" "<p>a*\xe2\x80\x9cb\xe2\x80\x9d* *\xc2\xa0d* \xe2\x82\xac<em>e</em></p>\n" )
    ( "~~a~~ ~b~ ~~c~ ~~~d~~~ e" "<p><del>a</del> <del>b</del> ~~c~ ~~~d~~~ e</p>\n" )
    ( "\\*a\\* *b\\*c*" "<p>*a* <em>b*c</em></p>\n" )
    let text:str want:str in text want gives end
end

test-each "code in a line, breaks and characters"
    ( "`a` `` b`c `` ` ` `d\ne`" "<p><code>a</code> <code>b`c</code> <code> </code> <code>d e</code></p>\n" )
    ( "`a ``b` c`` `d" "<p><code>a ``b</code> c`` `d</p>\n" )
    ( "`*a*\\` *`b*`" "<p><code>*a*\\</code> *<code>b*</code></p>\n" )
    ( "a  \nb\\\nc \nd  " "<p>a<br>\nb<br>\nc\nd</p>\n" )
    ( "&lt;b&gt; &amp;amp; &#65;&#x42; &eacute; &rarr; &nosuch; &#0; &#xD800; & &a" "<p>&lt;b&gt; &amp;amp; AB \xc3\xa9 \xe2\x86\x92 &amp;nosuch; \xef\xbf\xbd \xef\xbf\xbd &amp; &amp;a</p>\n" )
    ( "\\a \\\\ \\& \\<b>" "<p>\\a \\ &amp; &lt;b&gt;</p>\n" )
    ( "a\0b \xff\xc3(" "<p>a\xef\xbf\xbdb \xef\xbf\xbd\xef\xbf\xbd(</p>\n" )
    let text:str want:str in text want gives end
end

test-each "links and images"
    ( "[a](/b \"c\") [d]() [e](<f g>)" "<p><a href=\"/b\" title=\"c\">a</a> <a href=\"\">d</a> <a href=\"f%20g\">e</a></p>\n" )
    ( "[*a* `b]`](c(d)e) [f](g h) [i](\nj\n'k'\n)" "<p><a href=\"c(d)e\"><em>a</em> <code>b]</code></a> [f](g h) <a href=\"j\" title=\"k\">i</a></p>\n" )
    ( "![a *b* [c](d) `e`](f.png 'g')" "<p><img src=\"f.png\" alt=\"a b c e\" title=\"g\"></p>\n" )
    ( "[a [b](c) d](e)" "<p>[a <a href=\"c\">b</a> d](e)</p>\n" )
    ( "[![a](b)](c)" "<p><a href=\"c\"><img src=\"b\" alt=\"a\"></a></p>\n" )
    ( "*[a*](b)" "<p>*<a href=\"b\">a*</a></p>\n" )
    ( "[a](b\\)c&amp;d%20\xc3\xa9\"[])" "<p><a href=\"b)c&amp;d%20%C3%A9%22%5B%5D\">a</a></p>\n" )
    ( "\\[a](b) !\\[c](d)" "<p>[a](b) ![c](d)</p>\n" )
    ( "[a] [b][] [c][a] [d]\n\n[a]: /x 'y'\n[B]:\n  <z>\n(t)\n[d]: x y" "<p><a href=\"/x\" title=\"y\">a</a> <a href=\"z\" title=\"t\">b</a> <a href=\"/x\" title=\"y\">c</a> [d]</p>\n<p>[d]: x y</p>\n" )
    ( "[\xc3\x84  b]\n\n[\xc3\xa4 B]: /x\n[\xc3\x84 b]: /later" "<p><a href=\"/x\">\xc3\x84  b</a></p>\n" )
    ( "[a]: /b\n# c\n[a]" "<h1 id=\"doc-c\">c</h1>\n<p><a href=\"/b\">a</a></p>\n" )
    ( "[ ]\n\n[ ]: /x" "<p>[ ]</p>\n<p>[ ]: /x</p>\n" )
    let text:str want:str in text want gives end
end

test-each "bare addresses"
    ( "<http://a.b/c?d=e&f> <a@b.c> <x b:c>" "<p><a href=\"http://a.b/c?d=e&amp;f\" rel=\"nofollow noopener\">http://a.b/c?d=e&amp;f</a> <a href=\"mailto:a@b.c\">a@b.c</a> &lt;x b:c&gt;</p>\n" )
    ( "at http://a.b/c_d_e, (https://f.g/(h)) or www.i.j." "<p>at <a href=\"http://a.b/c_d_e\" rel=\"nofollow noopener\">http://a.b/c_d_e</a>, (<a href=\"https://f.g/(h)\" rel=\"nofollow noopener\">https://f.g/(h)</a>) or <a href=\"http://www.i.j\" rel=\"nofollow noopener\">www.i.j</a>.</p>\n" )
    ( "**http://a.b** http://a.b/c&copy; xhttp://a.b http:// www.a_b.c" "<p><strong><a href=\"http://a.b\" rel=\"nofollow noopener\">http://a.b</a></strong> <a href=\"http://a.b/c\" rel=\"nofollow noopener\">http://a.b/c</a>\xc2\xa9 xhttp://a.b http:// www.a_b.c</p>\n" )
    ( "[http://a.b](/c) [see http://a.b/c](/d)" "<p><a href=\"/c\">http://a.b</a> <a href=\"/d\">see http://a.b/c</a></p>\n" )
    let text:str want:str in text want gives end
end

test "footnotes"
    "a[^x] b[^Two] c[^x] d[^none]

[^two]: Second[^3].
[^x]: First

    with *more*

[^3]: - third
[^unused]: no
" "<p>a<sup><a href=\"#doc-note:1\" id=\"doc-ref:1\">1</a></sup> b<sup><a href=\"#doc-note:2\" id=\"doc-ref:2\">2</a></sup> c<sup><a href=\"#doc-note:1\">1</a></sup> d[^none]</p>
<ol>
<li id=\"doc-note:1\">
<p>First</p>
<p>with <em>more</em> <a href=\"#doc-ref:1\" aria-label=\"Back\">\xe2\x86\xa9</a></p>
</li>
<li id=\"doc-note:2\">
<p>Second<sup><a href=\"#doc-note:3\" id=\"doc-ref:3\">3</a></sup>. <a href=\"#doc-ref:2\" aria-label=\"Back\">\xe2\x86\xa9</a></p>
</li>
<li id=\"doc-note:3\">
<ul>
<li>third</li>
</ul>
<a href=\"#doc-ref:3\" aria-label=\"Back\">\xe2\x86\xa9</a>
</li>
</ol>
" gives
end

test "a heading's id"
    "# Hello, `World` & \xc3\x89t\xc3\xa9_1!\n# a\n# a\n# a-1\n# a\n# !?\n[x](#a) ## b [c](d)" "<h1 id=\"doc-hello-world--\xc3\xa9t\xc3\xa9_1\">Hello, <code>World</code> &amp; \xc3\x89t\xc3\xa9_1!</h1>
<h1 id=\"doc-a\">a</h1>
<h1 id=\"doc-a-1\">a</h1>
<h1 id=\"doc-a-1-1\">a-1</h1>
<h1 id=\"doc-a-2\">a</h1>
<h1>!?</h1>
<p><a href=\"#doc-a\">x</a> ## b <a href=\"d\">c</a></p>
" gives
end

# ---------------------------------------------------------------------------
#  A place in a repository
# ---------------------------------------------------------------------------

[*, code:str | language:str] -> [* | own html:str]
word shouted
    64 strbuf_new let code:str language:str sb in
        "<span>" sb _html_put language sb html_text ": " sb _html_put code sb html_text "</span>" sb _html_put
        sb strbuf_detach
    end
end

[*] -> [* | o:Markdown]
word in-repo
    Markdown.size alloc as Markdown let o:Markdown in
        "/r/blob" o.links! "/r/raw/" o.images! "man/en" o.folder! o
    end
end

test-each "addresses in a repository"
    ( "x.md" "/r/blob/man/en/x.md" ) ( "./x.md" "/r/blob/man/en/x.md" ) ( "../x.md?a=/../b#C" "/r/blob/man/x.md?a=/../b#C" ) ( "x.md#C" "/r/blob/man/en/x.md#doc-C" )
    ( "/x" "/r/blob/x" ) ( "../../../../x" "/r/blob/x" ) ( "/../x/" "/r/blob/x/" ) ( ".." "/r/blob/man" ) ( "../.." "/r/blob/" )
    ( "a/../../b/./c" "/r/blob/man/b/c" ) ( "%2e%2e/%2E%2E/.%2e/x" "/r/blob/x" ) ( "..%2f..%2f..%2fx" "/r/blob/x" )
    ( "..\\\\..\\\\x" "/r/blob/man/en/..%5C..%5Cx" ) ( "/%2f/x.y" "/r/blob/x.y" ) ( "%252e%252e/x" "/r/blob/man/en/%252e%252e/x" )
    ( "x.sl#L3" "/r/blob/man/en/x.sl#L3" ) ( "a%20b%3fc" "/r/blob/man/en/a%20b%3Fc" ) ( "#A" "#doc-A" ) ( "http://a/../b" "http://a/../b" )
    ( "//a/../b" "//a/../b" ) ( "?a" "?a" ) ( "mailto:a@b" "mailto:a@b" )
    let to:str want:str in
        "[t](" to str_cat ")" str_cat in-repo let text:str o:Markdown in
            text o markdown_html let got:str in
                got "<p><a href=\"" want str_cat "\"" str_cat assert-contains
            end
        end
    end
end

# Its own HTML for one language, nothing for the others.
[*, code:str | language:str] -> [* | own html:str]
word drawn
    let code:str language:str in
        language "draw" streq if "<hr id=\"" code trim str_cat let a:str in a "\">\n" str_cat a str_free end else 0 as ptr 0 end
    end
end

test "another thing in the place of a block"
    in-repo let o:Markdown in
        &drawn o.block!
        "a\n```draw\nx\n```\n- ```draw\n  y\n  ```\n\n```l2\n1\n```\n\n    draw" o markdown_html
        "<p>a</p>\n<hr id=\"x\">\n<ul>\n<li>\n<hr id=\"y\">\n</li>\n</ul>\n<pre><code class=\"language-l2\">1\n</code></pre>\n<pre><code>draw\n</code></pre>\n" assert-str=
    end
end

test "images and code of a repository"
    in-repo let o:Markdown in
        &shouted o.code!
        "![a](../b.png) <img src=\"/c.png\"> <a href=\"d\">e</a>\n\n```l2 x\n<f>\n```\n\n    g" o markdown_html
        "<p><img src=\"/r/raw/man/b.png\" alt=\"a\"> <img src=\"/r/raw/c.png\" alt=\"\"> <a href=\"/r/blob/man/en/d\">e</a></p>
<pre><code class=\"language-l2\"><span>l2: &lt;f&gt;
</span></code></pre>
<pre><code>g
</code></pre>
" assert-str=
    end
end

# ---------------------------------------------------------------------------
#  A stranger's text
# ---------------------------------------------------------------------------

test-each "addresses that are refused"
    ( "javascript:alert(1)" ) ( "JaVaScRiPt:x" ) ( "java&#x73;cript:x" ) ( "javascript&colon;x" ) ( "java&#9;script:x" ) ( "java&#10;script:x" )
    ( "&#1;javascript:x" ) ( "&#x20;javascript:x" ) ( "vbscript:x" ) ( "data:text/html,x" ) ( "file:///x" ) ( "blob:x" ) ( "x-y+z.1:a" )
    let to:str in
        "[*t*](<" to str_cat ">)" str_cat "<p><em>t</em></p>\n" gives
        "![*t*](<" to str_cat "> 'u')" str_cat "<p>t</p>\n" gives
        "[t]\n\n[t]: <" to str_cat ">" str_cat "<p>t</p>\n" gives
        "s <a href=\"" to str_cat "\" title=\"u\">t</a>" str_cat "<p>s <a title=\"u\">t</a></p>\n" gives
        "s <img alt=\"t\" src='" to str_cat "'>" str_cat "<p>s t</p>\n" gives
    end
end

test-each "tags"
    ( "a <b>c</b> <B CLASS=x onclick=y style='z' id=q>d</B><br/>" "<p>a <b>c</b> <b>d</b><br></p>\n" )
    ( "<b>a\n\nb</b>" "<p><b>a</b></p>\n<p>b</p>\n" )
    ( "<b><i>a</b>c</i>" "<p><b><i>a</i></b>c</p>\n" )
    ( "*a <b>c* d</b>" "<p><em>a <b>c</b></em> d</p>\n" )
    ( "a <script>x('<b>')</script> <style>*{}</style>b <!-- c --> <?d?> <!E f> <![CDATA[g]]>h" "<p>a  b    h</p>\n" )
    ( "<script>\na\n\nb</script>\nc" "<p>c</p>\n" )
    ( "<div><script>a</script >b<script>c" "<div>b\n</div>" )
    ( "a <iframe src=x></iframe><form><input>" "<p>a &lt;iframe src=x&gt;&lt;/iframe&gt;&lt;form&gt;&lt;input&gt;</p>\n" )
    ( "<svg/onload=x> <a href=x\nonmouseover=y>z" "<p>&lt;svg/onload=x&gt; <a href=\"x\">z</a></p>\n" )
    ( "a <div>b</div> <p>c <td>d" "<p>a b c d</p>\n" )
    ( "<div align=\"center\" class=\"x\">\n\n**a**\n\n</div>\n\n</div>\n</section>" "<div align=\"center\">\n<p><strong>a</strong></p>\n</div>\n\n&lt;/section&gt;\n" )
    ( "- <div>\n- </div>a\n" "<ul>\n<li>\n<div>\n</div></li>\n<li>\na\n</li>\n</ul>\n" )
    ( "<p align=center>\n\na\n\n</p>" "<p align=\"center\">\n</p>\n<p>a</p>\n" )
    ( "<table><tr><td>a<td>b<tr><td>c</table>" "<table><tr><td>a</td><td>b</td></tr><tr><td>c</td></tr></table>\n" )
    ( "<table><table></table></table><tr><li>a" "<table></table>a\n" )
    ( "<ul><li>a<li>b</ul></li>" "<ul><li>a</li><li>b</li></ul>\n" )
    ( "<details open><summary>a</summary>\n\nb\n</details>" "<details open><summary>a</summary>\n<p>b</p>\n</details>\n" )
    ( "<a href=\"b\">c [d](e) f</a>" "<p><a href=\"b\">c </a><a href=\"e\">d</a> f</p>\n" )
    ( "[a <a href=x>b</a>](c)" "<p><a href=\"c\">a b</a></p>\n" )
    ( "<img src=\"/a\" alt='\"<b>&lt;' width=\"10%\" height=\"9px\" align=\"x\"><img width=1>" "<p><img src=\"/a\" alt=\"&quot;&lt;b&gt;&lt;\" width=\"10%\" height=\"9\"></p>\n" )
    ( "<picture><source srcset=\"a\"><img src=\"http://b/c\"></picture>" "<p><img src=\"http://b/c\" alt=\"\"></p>\n" )
    ( "<a href=\"http://b\" href=\"javascript:c\" title=\"&quot;>\">d</a>" "<p><a href=\"http://b\" rel=\"nofollow noopener\" title=\"&quot;&gt;\">d</a></p>\n" )
    ( "<b" "<p>&lt;b</p>\n" )
    ( "<b x=\"> *a*" "<p>&lt;b x=&quot;&gt; <em>a</em></p>\n" )
    ( "<pre>\n*a*\n\n<b>c</pre>" "<pre>\n*a*\n\n<b>c</b></pre>\n" )
    let text:str want:str in text want gives end
end

# Whether the HTML has only the elements and attributes that a text can have, each ended in its
# order: a text of what is wrong, "" for nothing.
[* | s:str] -> [* | problem:str]
word html-problem
    64 strbuf_new let s:str open in
        defer open strbuf_free end
        while s.len 0 > do
            s '<' str_cut let before:str after:str cut in
                before '>' index_of_byte 0 >= if "a > in the text" ret end
                cut not if break end
                after s!
            end
            s '>' str_cut not if 2drop 2drop "a tag without end" ret end s! let tag:str in
                tag "/" starts_with? if
                    # (`open` has a / before each)
                    open strbuf_str tag ends_with? not if "an end tag of another element" ret end
                    open open strbuf_len tag.len - strbuf_truncate drop
                    continue
                end
                tag ' ' str_cut drop let name:str rest:str in
                    name is? ["a" | "b" | "i" | "em" | "strong" | "s" | "del" | "ins" | "sub" | "sup" | "kbd" | "code" | "span" | "br"
                    | "img" | "hr" | "p" | "h1" | "h2" | "h3" | "h4" | "h5" | "h6" | "summary" | "pre" | "ul" | "ol" | "li" | "div"
                    | "blockquote" | "details" | "td" | "th" | "table" | "thead" | "tbody" | "tr" | "input"]
                    not if "another element" ret end
                    while rest.len 0 > do
                        rest '"' str_cut let key:str more:str cut in
                            cut not if
                                key trim is? ["open" | "disabled" | "disabled checked"] not if "an attribute without value" ret end
                                break
                            end
                            more '"' str_cut not if 2drop 2drop "a value without end" ret end rest! let value:str in
                                value '<' index_of_byte 0 >= if "a < in a value" ret end
                                key trim key!
                                key is? ["href=" | "src=" | "alt=" | "title=" | "align=" | "width=" | "height=" | "id=" | "class=" | "rel="
                                | "start=" | "colspan=" | "rowspan=" | "type=" | "disabled type=" | "aria-label="] not if "another attribute" ret end
                                key is? ["href=" | "src="] and-if value html_url_safe? value "?" starts_with? or not end if "an address that is not safe" ret end
                                key "id=" streq and-if value "doc-" starts_with? not end if "an id of the page" ret end
                                key "class=" streq and-if value "task" streq value "language-" starts_with? or not end if "a class of the page" ret end
                            end
                        end
                    end
                    name is? ["br" | "img" | "hr" | "input"] not if open '/' strbuf_append_char name strbuf_append drop end
                end
            end
        end
        open strbuf_len if "an element without end" else "" end
    end
end

test "the check of the HTML sees what is wrong"
    "<p>a<br></p><ul><li>b</li></ul>" html-problem "" assert-str=
    "<p><b>a</p></b>" html-problem "an end tag of another element" assert-str=
    "<p>" html-problem "an element without end" assert-str=
    "<x>" html-problem "another element" assert-str=
    "<p onclick=\"a\"></p>" html-problem "another attribute" assert-str=
    "<a href=\"javascript:a\"></a>" html-problem "an address that is not safe" assert-str=
end

const PIECES "* ** *** _ __ ~ ~~ ` `` ``` ~~~ [ ] ![ ]( ) ( < > & ; : | \\ # ## === --- - + 1. > >> ! \" ' a b \xc3\xa9 \xff \x01 \r [a]: [^1] [^1]: [a] [x] http://a.b www.x.y a@b.c javascript: &#x73; &colon; &Tab; |-|-| <!-- --> <? ?> <p> </p> <div> </div> <b> </b> <a </a> href=\"x\" href='javascript:a' src=y <img onclick=x style='y' <table> </table> <tr> <td> </td> <ul> <li> </li> </ul> <h1> </h1> <script> </script> <details> <pre> </pre> <hr> <x>"

test "random mixes stay in their place"
    PIECES split_ws RNG_SIZE alloc let pieces rng in
        rng 2027 xs64_init drop
        3000 for i in
            256 strbuf_new let sb in
                rng 60 rng_below 1 + for
                    sb pieces rng pieces strlist_len rng_below strlist_get strbuf_append drop
                    rng 7 rng_below match
                        [0] => sb '\n' strbuf_append_char drop
                        [1] => sb "\n\n" strbuf_append drop
                        [2 | 3] => sb ' ' strbuf_append_char drop
                        [4] => sb "\n    " strbuf_append drop
                        [_] =>
                    end
                end
                sb strbuf_str 0 as Markdown markdown_html let html:str in
                    html html-problem let problem:str in
                        problem.len if sb strbuf_str write_buf cr html write_buf problem fail-test end
                    end
                    html str_free
                end
                sb strbuf_free
            end
        end
        pieces strlist_free
    end
end

test "nothing is left on the heap"
    halloc_count let before in
        "# a\n- b [c](d&amp;e)\n\n| f |\n|-|\n| &copy; \xe2\x80\x9c*g* |\n\n[^1]\n\n[^1]: h\xff" 0 as Markdown markdown_html str_free
        halloc_count before assert=
    end
end

# ---------------------------------------------------------------------------
#  Texts made to take long
# ---------------------------------------------------------------------------

const LONG 500000

# CPU time in ms.
[*] -> [* | ms:int]
word cpu-ms 2 clock_read 1000000 / swap 1000 * + end

test-each "a long text of"
    ( "" "[" "" ) ( "" "![[[" "" ) ( "" "*a " "" ) ( "" "*a_ " "" ) ( "" "a**b" "" ) ( "" "~a~~ " "" ) ( "" ">" "" ) ( "" "`" "" ) ( "" "<" "" ) ( "" "&" "" )
    ( "" "&a;" "" ) ( "" "\\" "" ) ( "" "\n" "" ) ( "" " " "a" ) ( "" "\t" "a" ) ( "" "- " "a" ) ( "" "* " "a" ) ( "" "1. a\n" "" ) ( "" "a\n" "" )
    ( "" "[a](" "" ) ( "" "[a](<b" "" ) ( "" "[a](b (" "" ) ( "" "[a][" "" ) ( "" "[a](b) " "" ) ( "" "![" "[a](b)" ) ( "" "[a]: b (\n" "" ) ( "" "[^" "" )
    ( "" "<!-- " "" ) ( "" "<?" "" ) ( "" "<a b=\"" "" ) ( "" "<b>" "" ) ( "" "<div>\n\n" "" ) ( "<div>\n" "<style>" "" ) ( "" "<table><tr><td>" "" )
    ( "" "_www._" "" ) ( "http://a.b/" "&a;" "" ) ( "http://a.b/" ")" "" ) ( "" "# a\n" "" ) ( "[^1]: a\n\n" "[^1]" "" ) ( "" "a\n|-|-|\n" "" ) ( "" "|a" "\n|-" )
    let before:str part:str after:str in
        LONG 64 + strbuf_new let sb in
            sb before strbuf_append
            LONG part.len / for part strbuf_append end
            after strbuf_append drop
            cpu-ms let start in
                sb strbuf_str 0 as Markdown markdown_html let html:str in
                    cpu-ms start - 4000 < assert-true
                    html.len LONG 40 * < assert-true
                    html html-problem "" assert-str=
                    html str_free
                end
            end
            sb strbuf_free
        end
    end
end

# The same for texts of two parts.
[*, sb:ptr | what:str] -> [*]
word soon
    cpu-ms let sb what:str start in
        sb strbuf_str 0 as Markdown markdown_html let html:str in
            cpu-ms start - 4000 < if else what fail-test end
            html.len LONG 40 * < if else what fail-test end
            html str_free
        end
        sb strbuf_reset drop
    end
end

[*, sb:ptr, s:str | n:int] -> [* | sb:ptr]
word times let s:str n in n for s strbuf_append end end end

test "a long text of two parts"
    LONG strbuf_new let sb in
        sb "- " 100 times "a\n" 1 times " \n" LONG times "lists in lists, and empty lines" soon
        sb "- " 100 times "```\n" 1 times " \n" LONG times "code in lists" soon
        sb "|a" 5000 times "\n" 1 times "|-" 5000 times "\n" 1 times "a\n" 200000 times "a table's short rows" soon
        sb "|a" 100000 times "\n" 1 times "|-" 100000 times "\n" 1 times "a table's columns" soon
        sb "*" LONG times "a" 1 times "*" LONG times "emphasis in emphasis" soon
        sb "[a]: " 1 times "b" 50000 times "\n\n" 1 times "[a] " 100000 times "a long definition used often" soon
        sb "![" 200000 times "[a](b)" 80000 times "links behind images" soon
        1000 for i in sb "  " i times "- a\n" 1 times drop end sb "deep lists" soon
        1500 for i in sb "`" i times " " 1 times drop end sb "runs of `, each longer" soon
        50000 for i in sb "[^" strbuf_append i strbuf_append_int "]: [^" strbuf_append i 1 + strbuf_append_int "]\n\n" strbuf_append drop end
        sb "[^0]" 1 times "footnotes in footnotes" soon
        sb strbuf_free
    end
end
