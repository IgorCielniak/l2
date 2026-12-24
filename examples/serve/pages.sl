# pages - the HTML serve writes itself: directories and its own status
#
# Every text that comes from outside (a file's name, a path, an address)
# goes through append_html or append_url, so a file named
# `<script>alert(1)</script>` is shown as that and runs nothing.

import stdlib.sl
import str.sl
import strbuf.sl
import quot.sl
import gen.sl
import time.sl
import fs.sl
import test.sl
import ./request.sl
import ./files.sl

# The page every other is made from, in the program itself: one file to
# copy, nothing to install beside it.
embed PAGE "page.html"

#append_html [*, sb, text:str] -> [* | sb]
# The text with what HTML gives a meaning to escaped, in or out of quotes.
word append_html
    let text:str in
        text.len for i in
            text.ptr i + c@
            dup match
                ['&'] => drop "&amp;" strbuf_append
                ['<'] => drop "&lt;" strbuf_append
                ['>'] => drop "&gt;" strbuf_append
                ['"'] => drop "&quot;" strbuf_append
                [39] => drop "&#39;" strbuf_append
                [_] => strbuf_append_char
            end
        end
    end
end

#append_size [*, sb | bytes:int] -> [* | sb]
# "817 B", "1.5 kB", "20.3 MB", ...
word append_size
    dup 1000 < if strbuf_append_int " B" strbuf_append ret end
    # (in tenths of the unit)
    100 / 0
    let tenths unit in
        while tenths 10000 >= unit 3 < and do
            tenths 1000 / tenths!
            unit 1 + unit!
        end
        tenths 1 strbuf_append_fixed ' ' strbuf_append_char
        "kMGT" drop unit + 1 strbuf_append 'B' strbuf_append_char
    end
end

#append_page [*, x, sb, title:str | body] -> [* | sb]
# PAGE with the title and the body filled in.  body is a quotation
# [*, x | sb] -> [* | sb] that writes its part of the page.
word append_page
    PAGE
    let x sb title:str body page:str in
        while page "{{" index_of dup 0 >= do
            let at in
                sb page.ptr at strbuf_append drop
                page.len at - page.ptr at + swap page!
            end
            page '}' str_cut drop
            let name:str rest:str in
                name "{{title" streq if sb title append_html drop
                elif name "{{body" streq if x sb body qcall drop end
                # (the second brace)
                rest 1 - swap 1 + swap page!
            end
        end
        drop
        sb page strbuf_append
    end
end

#append_row [*, sb | e:Entry] -> [* | sb]
# An entry of a directory as a row of its table.
word append_row
    let e:Entry in
        # (./ before the name: "a:b" would be an address of its own)
        "<tr><td><a href=\"./" strbuf_append
        e Entry.text append_url
        e Entry.folder@ if '/' strbuf_append_char end
        "\">" strbuf_append
        e Entry.text append_html
        e Entry.folder@ if '/' strbuf_append_char end
        "</a></td><td class=n>" strbuf_append
        e Entry.folder@ not if e Entry.size@ append_size end
        "</td><td class=n>" strbuf_append
        "%Y-%m-%d %H:%M" e Entry.modified@ 0 strbuf_append_time
        "</td></tr>\n" strbuf_append
    end
end

#append_listing [*, l:Listing | sb] -> [* | sb]
# The table of a directory.  The entries come from a generator, so their
# order and what is left out are entries' business alone.
word append_listing
    let l:Listing sb in
        sb "<table>\n<tr><th>Name</th><th class=n>Size</th><th class=n>Changed (UTC)</th></tr>\n" strbuf_append drop
        l Listing.path@ l Listing.path_len@ "." streq not if
            sb "<tr><td><a href=\"../\">../</a></td><td></td><td></td></tr>\n" strbuf_append drop
        end
        &entries l gen_new_arg
        foreach_gen
            as Entry sb swap append_row drop
        end
        gen_free
        sb "</table>" strbuf_append
    end
end

#listing_page [*, sb | l:Listing] -> [* | sb]
word listing_page
    let sb l:Listing in
        l sb
        l Listing.path@ l Listing.path_len@ 2dup "." streq if 2drop "/" end
        q( append_listing ) append_page
    end
end

word escapes_test
    256 strbuf_new
    let sb in
        defer sb strbuf_free end
        sb "<a href=\"x\" id='y'>&</a>" append_html strbuf_str
        "&lt;a href=&quot;x&quot; id=&#39;y&#39;&gt;&amp;&lt;/a&gt;" assert-str=
        sb strbuf_reset "a b/ł?#%/x:y" append_url strbuf_str "a%20b/%C5%82%3F%23%25/x%3Ay" assert-str=
    end
end test

word sizes_test
    256 strbuf_new
    0 append_size ' ' strbuf_append_char
    999 append_size ' ' strbuf_append_char
    1000 append_size ' ' strbuf_append_char
    1550 append_size ' ' strbuf_append_char
    20345678 append_size ' ' strbuf_append_char
    7000000000000 append_size
    let sb in
        sb strbuf_str "0 B 999 B 1.0 kB 1.5 kB 20.3 MB 7.0 TB" assert-str=
        sb strbuf_free
    end
end test

word page_test
    5 4096 strbuf_new "a & b" q( swap 1 + strbuf_append_int ) append_page
    let sb in
        sb strbuf_str "<title>a &amp; b</title>" assert-contains
        sb strbuf_str "</h1>\n6\n</body>" assert-contains
        sb strbuf_str "{{" assert-not-contains
        sb strbuf_free
    end
end test
