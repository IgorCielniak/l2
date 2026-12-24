# The documents' links: every relative link of README.md, CONTRIBUTING.md,
# docs/ and the README files names a file that is there, and its #part a
# heading of that file (its anchor as GitHub makes it); every page of docs/
# is linked from another; and the documents that sources and texts name
# are there.  Code blocks and code spans hold no links.
#
#   selfhost/l2s tools/l2tests/test_docs_links.sl -o build/l2tests/test_docs_links
#   build/l2tests/test_docs_links

import ./parity_support.sl

global g_wrong                  # what a test found wrong (a string list)

#wrong [*, addr | len] -> [*]
# Notes something wrong.
word wrong g_wrong @ -rot strlist_push g_wrong! end

#none-wrong [*] -> [*]
# Fails the test with what was noted, when anything was.
word none-wrong
    g_wrong @ strlist_len 0 > if
        g_wrong @ "\n" join fail-test
    end
end

#pages [*] -> [* | sl]
# The documents, as paths in the tree.
word pages
    strlist_new "README.md" strlist_push "CONTRIBUTING.md" strlist_push "CHANGELOG.md" strlist_push
    "examples/README.md" strlist_push "selfhost/README.md" strlist_push
    "docs" ".md" files-under strlist_extend
end

#page-text [*, page | page_len] -> [*, addr | len]
# A file's text (the test fails when it cannot be read).
word page-text
    let p:str in
        p root-path file_read if ret end
        2drop "cannot read " p str_cat fail-test ""
    end
end

#without-code [*, addr | len] -> [*, addr | len]
# The text with its code blocks' lines empty.
word without-code
    lines
    let ls in
        4096 strbuf_new 0
        with fence in
            ls strlist_foreach
                let l:str in
                    l ltrim "```" starts_with? if
                        fence fence @ not !
                    elif fence @ not if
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

#replaced [*, addr, len, pattern, pattern_len, by | by_len] -> [*, addr | len]
# The text with each match of the pattern replaced.
word replaced
    let s:str p:str by:str in
        p REGEX_MULTILINE regex_compile
        let re in re s by regex_replace re regex_free end
    end
end

#anchor [*, addr | len] -> [*, addr | len]
# A heading's anchor: links' words alone, small letters, digits, _ and -
# (a space gives a -), bytes above 127 as they are.
word anchor
    "\\[([^\\]]*)\\]\\([^)]*\\)" "\\1" replaced to_lower
    let s:str in
        s.len 1 + strbuf_new
        s.len for i in
            s.ptr i + c@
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

#anchors [*, page | page_len] -> [* | sl]
# The anchors of a document's headings (a second one of a name has -1, a
# third -2).
word anchors
    page-text without-code lines
    strlist_new strlist_new
    with ls out seen in
        ls @ strlist_foreach
            let l:str in
                l "^#{1,6} " regex_matches? not if continue end
                l 32 str_cut drop 2swap 2drop trim anchor
                let a:str in
                    0 seen @ strlist_foreach a streq + end
                    let k in
                        a k 0 > if "-" str_cat k int>str str_cat end
                        out @ -rot strlist_push out swap !
                    end
                    seen @ a strlist_push seen swap !
                end
            end
        end
        out @
    end
end

#links [*, page | page_len] -> [* | sl]
# The targets of a document's links, but the ones of other places
# (https://...).
word links
    page-text without-code "`[^`\\n]*`" "" replaced
    "\\]\\(([^)\\s]+)\\)" 0 regex_compile
    let text:str re in
        strlist_new 0
        with out at in
            while re text at @ regex_search_from do
                re 0 regex_group nip at swap !
                re 1 regex_group over - swap text.ptr + swap
                let t:str in
                    t "://" contains? t "mailto:" starts_with? or not if
                        out out @ t strlist_push !
                    end
                end
            end
            re regex_free
            out @
        end
    end
end

#link-file [*, page, page_len, target | target_len] -> [*, addr | len]
# The file a link of the page names (its own for "#part"), in the tree.
word link-file
    35 str_cut drop 2drop
    let page:str t:str in
        t.len 0 == if page str_copy ret end
        page path_dir t path_join
        let p:str in p path_normalize end
    end
end

#check-links [*, page | page_len] -> [*]
# Notes each link of the page that leads nowhere.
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
                            f anchors part strlist_has? not if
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
                linked p strlist_has? p "docs/README.md" streq or not if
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
    "\\bdocs/[A-Za-z0-9_/]+\\.(md|txt)\\b" 0 regex_compile
    let files re in
        files strlist_foreach
            let f:str in
                f "CHANGELOG.md" streq f "/vendor/" contains? or if continue end
                re f page-text regex_find_all
                strlist_foreach
                    let d:str in
                        d root-path exists? not if f " names " str_cat d str_cat wrong end
                    end
                end
            end
        end
        re regex_free
    end
    none-wrong
end
