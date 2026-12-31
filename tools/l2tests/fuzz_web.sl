# Words over the web library's readers and writers for `l2 fuzz`, as
# fuzz_stdlib.sl's: what a stranger sends (a request's head, its body in
# chunks, HTTP/2's and 3's packed headers) and what strangers' texts become in
# a page (Markdown, code in colours, addresses).
#
#   l2 fuzz tools/l2tests/fuzz_web.sl fuzz_head --leaks
#
# test_stdlib_fuzz.sl runs all of them.

import stdlib.sl
import str.sl
import strbuf.sl
import hma.sl
import arena.sl
import search.sl
import web/http_head.sl
import web/hpack.sl
import web/qpack.sl
import web/html.sl
import web/markdown.sl
import web/highlight.sl
import lang/is.sl
import lang/short_circuit.sl

# ---- A request's head

# The piece stands in the text, or is empty.
[*, piece:str | text:str] -> [*]
word inside
    let p:str t:str in
        p.len if p.ptr t.ptr < p.ptr p.len + t.ptr t.len + > or if "a piece from outside of the text" die end end
    end
end

# The texts are one piece of memory, so a place in the text is the same in both.
[*, a:HttpHead | b:HttpHead] -> [*]
word same_head
    let a:HttpHead b:HttpHead in
        a.method@ b.method@ streq a.path@ b.path@ streq and a.query@ b.query@ streq and a.host@ b.host@ streq and
        a.bytes@ b.bytes@ == and a.length@ b.length@ == and a.chunked@ b.chunked@ == and a.keep@ b.keep@ == and
        a.count@ b.count@ == and not if "another head with more bytes after it" die end
    end
end

# A head is read the same with more behind it, and not before its end has come.
[*, text:str | cut:int] -> [*]
word fuzz_head
    let raw:str cut in
        raw "\n" "\r\n" replace raw "\r\n\r\nrest" str_cat
        let lines:str text:str in
            HttpHead.size alloc as HttpHead HttpHead.size alloc as HttpHead let h:HttpHead g:HttpHead in
                # (as it is, and with the line ends a head has)
                2 for k in
                    k if text else lines end let t:str in
                        h t http_head_parse let status in
                            status 200 == if
                                h.method@ t inside h.path@ t inside h.query@ t inside h.host@ t inside h.target@ t inside
                                h.bytes@ t.len > h.bytes@ 4 < or if "a head of another length" die end
                                h "Host" http_head_field drop h.host@ streq not h.target@ "http" starts_with? not and if "another host" die end
                                g t.ptr h.bytes@ http_head_parse 200 != if "not read without what follows" die end
                                h g same_head
                                cut 0 max h.bytes@ % let n in
                                    g t.ptr n http_head_parse 200 == if "read before it has ended" die end
                                end
                            end
                        end
                    end
                end
                h HttpHead.size free g HttpHead.size free
            end
            lines str_free text str_free
        end
    end
end

# A body in chunks: all that is told of it, the text given in pieces of `step`.
[*, text:str | step:int] -> [*, own body:str | status:int]
word chunks_of
    let text:str step in
        HttpChunks.size halloc as HttpChunks 64 strbuf_new 0 0 let c:HttpChunks sb at end_ in
            c HttpChunks.size memzero
            begin
                end_ step + text.len min end_!
                begin
                    c text.ptr at + end_ at - http_chunks_next let piece:str used status in
                        piece text inside
                        used 0 < used end_ at - > or if "used more than there is" die end
                        used at+!
                        sb piece strbuf_append sb!
                        status if c hfree sb strbuf_detach status ret end
                        used 0 == if break end
                    end
                again
                end_ text.len == if c hfree sb strbuf_detach 0 ret end
            again
        end
    end
end

# However it comes, a body in chunks is the same.
[*, text:str | step:int] -> [*]
word fuzz_chunks
    let raw:str step in
        raw "\n" "\r\n" replace let text:str in
            text text.len 1 max chunks_of text step 63 band 1 + chunks_of
            let a:str sa b:str sb in
                sa sb != if "another status in pieces" die end
                sa 200 == a b streq not and if "another body in pieces" die end
                a str_free b str_free
            end
            text str_free
        end
    end
end

# ---- Packed headers

[*, text:str | most:int] -> [* | own r:HpackReader]
word reader
    let text:str most in
        HpackReader.size halloc as HpackReader let r:HpackReader in
            r HpackReader.size memzero
            text r.text! 4096 arena_new_heap r.memory! most r.most!
            r
        end
    end
end

[* | own r:HpackReader] -> [*]
word reader_free
    let r:HpackReader in r hpack_end r.table@ if r.table@ hpack_free end r.memory@ arena_free r hfree end
end

# Any bytes: read, or wrong; never more than was allowed.
[*, a:str, b:str | most:int] -> [*]
word fuzz_hpack
    let a:str b:str most in
        a most 0xffff band reader let r:HpackReader in
            4096 hpack_new r.table!
            # (two heads: the second one with the table as the first has left it)
            2 for k in
                k if b r.text! 0 r.taken! 0 r.much! 0 r.begun! end
                while r hpack_next do
                    r.name@ drop drop r.name@ nip r.value@ nip + r.most@ > if "more than was allowed" die end
                end
                r.wrong@ if break end
            end
            r reader_free
        end
    end
end

[*, a:str | most:int] -> [*]
word fuzz_qpack
    let a:str most in
        a most 0xffff band reader let r:HpackReader in
            r qpack_open
            while r qpack_next do r.name@ nip r.value@ nip + r.most@ > if "more than was allowed" die end end
            r reader_free
        end
    end
end

# What is packed reads back, also what the table remembers of it.
[*, name:str, value:str, other:str | how:int] -> [*]
word fuzz_hpack_put
    let raw:str value:str other:str how in
        raw to_lower 64 strbuf_new 4096 hpack_new let name:str sb t:HpackTable in
            how 3 % abs let k in
                3 for i in t sb name i 1 == if other else value end k as HpackKeep hpack_put sb! end
            end
            sb strbuf_str 1000000 reader let r:HpackReader in
                4096 hpack_new r.table!
                3 for i in
                    r hpack_next not if "a header is missing" die end
                    r.name@ name streq r.value@ i 1 == if other else value end streq and not if "a header reads back otherwise" die end
                end
                r hpack_next if "a header too many" die end
                r.wrong@ if "what was packed is wrong" die end
                r reader_free
            end
            t hpack_free sb strbuf_free name str_free
        end
        64 strbuf_new qpack_begin raw to_lower let sb name:str in
            sb name value how 3 % abs as HpackKeep qpack_put sb!
            sb strbuf_str 1000000 reader let r:HpackReader in
                r qpack_open
                r qpack_next not if "a header is missing" die end
                r.name@ name streq r.value@ value streq and not if "a header reads back otherwise" die end
                r qpack_next r.wrong@ or if "more than was packed" die end
                r reader_free
            end
            sb strbuf_free name str_free
        end
    end
end

# ---- In a page

# The HTML's elements are closed in order, and none of them or of their
# attributes runs anything.
[* | html:str] -> [*]
word check_page
    let h:str in
        16000 halloc 0 0 let open depth at in
            while at h.len < do
                h.ptr at + u8@ '<' != if 1 at+! continue end
                h.ptr at + h.len at - let rest:str in
                    rest '>' index_of_byte let e in
                        e 0 < if "a tag without its end" die end
                        rest.ptr 1 + e 1 - let tag:str in
                            tag "/" starts_with? if
                                depth 0 == if "an element is closed that is not open" die end
                                1 depth-!
                                open depth 16 * + let p in
                                    p @ p 8 + @ tag 1 - swap 1 + swap streq not if "elements closed out of order" die end
                                end
                            else
                                tag ' ' index_of_byte dup 0 < if drop tag.len end let n in
                                    tag.ptr n let name:str in
                                        name.len 0 == if "a tag without a name" die end
                                        name "script" streq name "style" streq or name "iframe" streq or if "an element that runs something" die end
                                        tag "=\"javascript:" contains? if "an address that runs something" die end
                                        name "br" streq name "hr" streq or name "img" streq or name "input" streq or name "wbr" streq or name "col" streq or not if
                                            depth 999 >= if "too deep" die end
                                            open depth 16 * + let p in p name.ptr ! p 8 + name.len ! end
                                            1 depth+!
                                        end
                                    end
                                end
                            end
                        end
                        e 1 + at+!
                    end
                end
            end
            depth if "an element is not closed" die end
            open hfree
        end
    end
end

[* | text:str] -> [*]
word fuzz_markdown
    0 as Markdown markdown_html let h:str in h check_page h str_free end
end

# The code in colours without its spans is the code.
[*, code:str | language:int] -> [*]
word fuzz_highlight
    let code:str language in
        language 15 % abs match
            [0] => "l2" [1] => "c" [2] => "python" [3] => "js" [4] => "json" [5] => "html" [6] => "css" [7] => "sh"
            [8] => "go" [9] => "rust" [10] => "sql" [11] => "yaml" [12] => "toml" [13] => "diff" [_] => "asm"
        end
        let name:str in
            code name highlight_html let h:str in
                h check_page
                h.len 16 + strbuf_new 256 strbuf_new let plain want in
                    0 let at in
                        while at h.len < do
                            h.ptr at + h.len at - let rest:str in
                                rest "<span" starts_with? rest "</span>" starts_with? or if rest '>' index_of_byte 1 + at+!
                                else plain rest.ptr u8@ strbuf_append_char plain! 1 at+! end
                            end
                        end
                    end
                    code want html_text
                    # (a page's text has more characters escaped)
                    want strbuf_str "&#39;" "'" replace plain strbuf_str "&#39;" "'" replace let w:str p:str in
                        w "&quot;" "\"" replace p "&quot;" "\"" replace let ww:str pp:str in
                            ww pp streq not if "the text is another one" die end
                            ww str_free pp str_free
                        end
                        w str_free p str_free
                    end
                    plain strbuf_free want strbuf_free
                end
                h str_free
            end
            code name highlight_lines let h:str rows:List(str) in h str_free rows strlist_free end
            code code language_of 2drop
        end
    end
end

# An address in a page ends where it should, and runs nothing.
[* | s:str] -> [*]
word fuzz_url
    let s:str in
        3 for k in
            64 strbuf_new let sb in
                k match [0] => s sb html_url [1] => s sb html_url_path [_] => s sb html_url_part end
                sb strbuf_str let t:str in
                    t.len for i in t.ptr i + u8@ is? ['"' | '<' | '>' | '\'' | ' ' | '\n' | 0] if "a character that ends the address" die end end
                    k 0 == if t to_lower let l:str in
                        l "javascript:" starts_with? l "data:" starts_with? or l "vbscript:" starts_with? or if "an address that runs something" die end
                        l str_free
                    end end
                end
                sb strbuf_free
            end
        end
    end
end

# ---- Search

[*, names:str, text:str, query:str | weight:int] -> [*]
word fuzz_search
    let names:str text:str query:str weight in
        search_new let ix:SearchIndex in
            ix names "head" text weight 7 band 1 + search_add ix text "" names 1 search_add 2drop
            ix search_sort
            ix query search_find let n in
                n 0 < n 2 > or if "more hits than texts" die end
                n for i in ix i search_hit drop end
            end
            ix search_free
        end
    end
end

word main 0 end
