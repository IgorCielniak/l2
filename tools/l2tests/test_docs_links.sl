# The documents' links: every relative link of README.md, CONTRIBUTING.md,
# docs/ and the README files names a file that is there, and its #part a
# heading of that file (its anchor as GitHub makes it); every page of docs/
# is linked from another; and the documents that sources and texts name
# are there.  Code blocks and code spans hold no links.
#
#   selfhost/l2s tools/l2tests/test_docs_links.sl -o build/l2tests/test_docs_links
#   build/l2tests/test_docs_links

import ./parity_support.sl
import regex_words.sl

global g_wrong                  # what a test found wrong (a string list)

# Notes something wrong.
[*, addr:ptr | len:int] -> [*]
word wrong g_wrong @ -rot strlist_push g_wrong! end

# Fails the test with what was noted, when anything was.
[*] -> [*]
word none-wrong
    g_wrong @ strlist_len 0 > if
        g_wrong @ "\n" join fail-test
    end
end

# The documents, as paths in the tree.
[*] -> [* | sl:ptr]
word pages
    strlist_new "README.md" strlist_push "CONTRIBUTING.md" strlist_push "CHANGELOG.md" strlist_push
    "examples/README.md" strlist_push "selfhost/README.md" strlist_push
    "docs" ".md" files-under strlist_extend
end

# A file's text (the test fails when it cannot be read).
[*, page:ptr | page_len:int] -> [*, addr:ptr | len:int]
word page-text
    let p:str in
        p root-path file_read if ret end
        2drop "cannot read " p str_cat fail-test ""
    end
end

# The text with its code blocks' lines empty.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word without-code
    lines
    let ls in
        4096 strbuf_new 0
        let fence in
            ls strlist_foreach
                let l:str in
                    l ltrim "```" starts_with? if
                        fence not fence!
                    elif fence not if
                        l strbuf_append
                    end
                    10 strbuf_append_char
                end
            end
        end
        ls strlist_free
        strbuf_detach
    end
end

regex Heading "^#{1,6} "
regex LinkText "\\[([^\\]]*)\\]\\([^)]*\\)"
regex Code "`[^`\\n]*`"
regex Link "\\]\\((?P<target>[^)\\s]+)\\)"
regex Named "\\bdocs/[A-Za-z0-9_/]+\\.(md|txt)\\b"

# A heading's anchor: links' words alone, small letters, digits, _ and -
# (a space gives a -), bytes above 127 as they are.
[*, addr:ptr | len:int] -> [*, addr:ptr | len:int]
word anchor
    "\\1" LinkText.replace to_lower
    let s:str in
        s.len 1 + strbuf_new
        s.len for i in
            s.ptr i + u8@
            let c in
                c 32 == if
                    45 strbuf_append_char
                elif c is_alnum? c 95 == or c 45 == or c 127 > or if
                    c strbuf_append_char
                end
            end
        end
        strbuf_detach
    end
end

# The anchors of a document's headings (a second one of a name has -1, a
# third -2).
[*, page:ptr | page_len:int] -> [* | sl:ptr]
word anchors
    page-text without-code lines
    strlist_new strlist_new
    let ls out_ seen_ in
        ls strlist_foreach
            let l:str in
                l Heading.matches? not if continue end
                l 32 str_cut drop 2swap 2drop trim anchor
                let a:str in
                    0 seen_ strlist_foreach a streq + end
                    let k in
                        a k 0 > if "-" str_cat k int>str str_cat end
                        out_ -rot strlist_push out_!
                    end
                    seen_ a strlist_push seen_!
                end
            end
        end
        out_
    end
end

# The targets of a document's links, but the ones of other places
# (https://...).
[*, page:ptr | page_len:int] -> [* | sl:ptr]
word links
    page-text without-code "" Code.replace
    Link.size halloc dup Link.size memzero
    let text:str m:Link in
        strlist_new
        let out_ in
            while m text Link.next do
                m.target@
                let t:str in
                    t "://" contains? t "mailto:" starts_with? or not if
                        out_ t strlist_push out_!
                    end
                end
            end
            m hfree
            out_
        end
    end
end

# The file a link of the page names (its own for "#part"), in the tree.
[*, page:ptr, page_len:int, target:ptr | target_len:int] -> [*, addr:ptr | len:int]
word link-file
    35 str_cut drop 2drop
    let page:str t:str in
        t.len 0 == if page str_copy ret end
        page path_dir t path_join
        let p:str in p path_normalize end
    end
end

# Notes each link of the page that leads nowhere.
[*, page:ptr | page_len:int] -> [*]
word check-links
    let page:str in
        page links strlist_foreach
            let t:str in
                page t link-file
                let f:str in
                    f root-path exists? not if
                        page ": no file for the link " str_cat t str_cat wrong
                        continue
                    end
                    t 35 str_cut
                    let a:str part:str found in
                        found f ".md" ends_with? and if
                            f anchors part strlist_contains? not if
                                page ": no such heading: " str_cat t str_cat wrong
                            end
                        end
                    end
                end
            end
        end
    end
end

@timeout 300000
test "each link leads somewhere"
    strlist_new g_wrong!
    pages strlist_foreach check-links end
    none-wrong
end

@timeout 300000
test "each page of docs/ is linked"
    strlist_new g_wrong!
    strlist_new
    pages strlist_foreach
        let p:str in
            p links strlist_foreach
                let t:str in p t link-file strlist_push end
            end
        end
    end
    let linked in
        "docs" ".md" files-under strlist_foreach
            let p:str in
                linked p strlist_contains? p "docs/README.md" streq or not if
                    p " is linked from no document" str_cat wrong
                end
            end
        end
    end
    none-wrong
end

@timeout 300000
test "the documents named in sources and texts are there"
    strlist_new g_wrong!
    pages
    "stdlib" ".sl" files-under strlist_extend "libs" ".sl" files-under strlist_extend
    "tools" ".sl" files-under strlist_extend
    "selfhost" ".sl" files-under strlist_extend "examples" ".sl" files-under strlist_extend
    "build.sl" strlist_push
    let files in
        files strlist_foreach
            let f:str in
                f "CHANGELOG.md" streq f "/vendor/" contains? or if continue end
                f page-text Named.find_all
                strlist_foreach
                    let d:str in
                        d root-path exists? not if f " names " str_cat d str_cat wrong end
                    end
                end
            end
        end
    end
    none-wrong
end
