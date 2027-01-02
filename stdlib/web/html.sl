# web/html - pages: HTML with L2 values in it, checked while the program is compiled
#
#   import web/html.sl
#
#   page repo-line(r:Repo)
#       <li class="repo">
#           <a href="{r.address@}">{r.name@}</a>
#           {r.private?@ if}<span>private</span>{end}
#       </li>
#   end
#
#   page repo-list(repos:List(Repo))
#       <ul>
#           {repos foreach let r in}{r repo-line}{end end}
#       </ul>
#   end
#
#   repos sb repo-list                  # written after what is in the strbuf sb
#
# `page NAME(VALUE:TYPE, ...)` makes the word NAME: [*, values ... | sb:ptr] -> [*].
# Its body is text up to the `end` in the column of `page`; `{` starts L2
# code, up to its `}` (`{ ` and `{}` are text, and `{{` is one `{`).  `VALUE:TYPE|0` may be 0:
# nobody, nothing; the page asks for it with `if`.
#
#   {CODE}              the value CODE leaves, by its type: a text (str), with
#                       its & < > " ' written so that they are only text; an
#                       int; an enum's name.  Code that leaves nothing prints
#                       nothing.
#   {E if} {elif E if} {else} {end}
#   {xs foreach let x in} {end end}   and the other blocks: code is as L2 has it
#   {r repo-line}       another page
#   {text raw-html}     a text that is HTML already, as it is
#   {# TEXT }           a comment
#   {content}           in a page around others: where their part goes.  It
#                       is used as a block: {"Home" layout} ... {end}, and may be in
#                       another such block of the page
#
# checked="{CODE}", and so selected, disabled, required, hidden, open and the others
# that are there or not: CODE leaves a bool, and without it the attribute is left out.
#
# In an address (href, src, action ...) a value is written as a part of one: at the
# start the whole address, and one that is not http, https, mailto, tel or a
# place on this site becomes "#"; after it a part of the path; after a ? or #
# a part of the query.  In a style only numbers can stand; in a script, in an
# on... attribute and outside of quotes no value can.
#
# Checked: every element is known and closed, in the right order; what a block
# opens it closes; attributes are known, once each, their values in quotes;
# an img has an alt; no div or list in a p, no link in a link, no li
# outside of a list, and the like.  Comments and the space at the lines' starts are
# left out.

import ../stdlib.sl
import ../str.sl
import ../strbuf.sl
import ../lang/ct_store.sl
import ../lang/short_circuit.sl
import ../lang/is.sl
import spans.sl

# ---- What a page calls ------------------------------------------------------

# The text as it is.
[*, s:str | sb:ptr] -> [*]
word _html_put -rot strbuf_append drop end

# The text, its & < > " and ' as names of characters.
[*, s:str | sb:ptr] -> [*]
word html_text
    let a n sb in
        begin
            sb 8 + @ n + 24 + sb 16 + @ > if
                a sb @ - let off in
                    sb n 24 + strbuf_reserve drop
                    # (a text in the buffer itself has moved with it)
                    off sb 8 + @ u< if sb @ off + a! end
                end
            end
            sb @ sb 8 + @ + a n sb @ sb 16 + @ + 24 - _escape_into let to left in
                sb 8 + to sb @ - !
                left 0 == if ret end
                # (the names took more than there was)
                a n + left - a!  left n!
            end
        again
    end
end

[*, n:int | sb:ptr] -> [*]
word _html_int swap strbuf_append_int drop end

# An attribute that is there or not.
[*, on:int, sb:ptr | name:str] -> [*]
word _html_flag let on sb name:str in on if sb name strbuf_append drop end end end

# The text as a part of an address: %XX for each byte that is not in the set that low and
# high say (spans.sl): the letters, digits and -._~, and more.
[*, s:str, low:int, high:int | sb:ptr] -> [*]
word _html_url
    # (a & that may stand there is written as a character's name)
    dup let a n low high sb to in
        while n 0 > do
            a n low 0x4000000000 bnot band high _span let k in
                k if sb a k strbuf_append drop end
                k n >= if ret end
                a k + u8@ let c in
                    c '&' == low 0x4000000000 band 0 != and if sb "&amp;" strbuf_append drop
                    else
                        sb 3 strbuf_reserve strbuf_str + to!
                        to '%' u8! "0123456789ABCDEF" drop let hex in
                            to 1 + hex c 4 shr + u8@ u8!  to 2 + hex c 15 band + u8@ u8!
                        end
                        sb 8 + 3 +!
                    end
                end
                a k + 1 + a!  n k - 1 - n!
            end
        end
    end
end

# A value in a path (with /:@!$*+,;= as they are), and in a query.
[*, s:str | sb:ptr] -> [*]
word html_url_path let sb in 0x2ffffc1200000000 0x47fffffe87ffffff sb _html_url end end

[*, s:str | sb:ptr] -> [*]
word html_url_part let sb in 0x3ff600000000000 0x47fffffe87fffffe sb _html_url end end

# Whether an address given whole may stand in a page: its scheme is one of
# those that run nothing, or it has none.
[* | s:str] -> [* | bool]
word html_url_safe?
    let s:str in
        0 let n in
            # (a browser skips blanks before a scheme, and tabs and line ends in it)
            s let a len in
                len for i in
                    a i + u8@ let c in
                        c 33 < c 127 == or if 0 ret end
                        c is? ['/' | '?' | '#'] if break end
                        c ':' == if i n! break end
                    end
                end
                n 0 == if len 0 == or-if a u8@ ':' != end ret end
                a n "http" streq_ci a n "https" streq_ci or a n "mailto" streq_ci or a n "tel" streq_ci or
            end
        end
    end
end

# A whole address.
[*, s:str | sb:ptr] -> [*]
word html_url
    let s:str sb in
        s trim s!
        # (with /:@!$*+,;=%?#&()[] as they are)
        s html_url_safe? if s 0xafffff7a00000000 0x47fffffeafffffff sb _html_url else "#" sb _html_put end
    end
end

# ---- The page as it is read --------------------------------------------------
#
# A page is read once, its text and code in turn, with what is open in a map (s):
#   mode     "text", "tag" (between a tag's < and >), "value" (an attribute's),
#            "raw" (a script's or style's text)
#   open     the elements that are open, each a map: name, tok (where)
#   blocks   the blocks of code that are open: tok, mode, open (how many
#            elements then), page (one with {content}, or nil) and
#            close (the words before its end)
#   tag, attrs, attr, quote, url    of the tag and the attribute being read
#   text     the parts of the text not written yet, gap the space before the next
#   out      the tokens of the word
#   hooks    what a library adds to the tags (web/live_pages.sl's components), nil without: a map
#            of compile-time words. attribute: [*, s:any, name:any | tok:any] -> [* | name:any],
#            how an attribute of its own is written, nil for all others; tag: [*, s:any |
#            after?:bool] -> [*], before and after a tag's >; close: [*, s:any | elem:any] -> [*],
#            after an end tag. word: what follows the page's name in the name of its word.

type _HtmlMark int

[*, msg:any | tok:any] -> [*]
word __ht-fail
    let msg tok in
        "error" "html-invalid" "ct_diagnostic" nil msg tok token-origin list-new
        diagnostic-new ct-diagnostic-raise
    end
end
compile-only

[*, map:any | key:any] -> [* | value:any]
word __ht-get map-get drop end
compile-only

[*, map:any, key:any | value:any] -> [*]
word __ht-put map-set drop end
compile-only

[*, list:any | value:any] -> [*]
word __ht-add list-append drop end
compile-only

# The strings from the nil on, joined.
[*, nil:any, parts ... | last:any] -> [* | text:any]
word __ht-join
    begin
        swap dup nil? if drop break end
        swap string-append
    again
end
compile-only

# (nil is none of them)
[*, name:any | names:any] -> [* | bool]
word __ht-in?
    let name names in
        name nil? if 0 ret end
        " " names string-append " " string-append " " name string-append " " string-append string-contains?
    end
end
compile-only

# (nil is no text)
[*, a:any | b:any] -> [* | bool]
word __ht-is? over nil? if 2drop 0 else string-equal? end end
compile-only

# The names the checks know.
[*] -> [* | names:any]
word __ht-elements
    "html head title base link meta style script noscript template slot body article section nav aside h1 h2 h3 h4 h5 h6 hgroup header footer address main search p hr pre blockquote ol ul menu li dl dt dd figure figcaption div a em strong small s cite q dfn abbr ruby rt rp data time code var samp kbd sub sup i b u mark bdi bdo span br wbr ins del picture source img iframe embed object video audio track map area svg math table caption colgroup col tbody thead tfoot tr td th form label input button select datalist optgroup option textarea output progress meter fieldset legend details summary dialog canvas"
end
compile-only

[*] -> [* | names:any]
word __ht-voids "area base br col embed hr img input link meta source track wbr" end
compile-only

[*] -> [* | names:any]
word __ht-attributes
    "accesskey autocapitalize autocorrect autofocus class contenteditable dir draggable enterkeyhint hidden id inert inputmode is itemid itemprop itemref itemscope itemtype lang nonce part popover role slot spellcheck style tabindex title translate writingsuggestions abbr accept accept-charset action allow allowfullscreen alt as async autocomplete autoplay blocking charset checked cite color cols colspan content controls coords crossorigin data datetime decoding default defer dirname disabled download enctype fetchpriority for form formaction formenctype formmethod formnovalidate formtarget headers height high href hreflang http-equiv imagesizes imagesrcset integrity ismap kind label list loading loop low max maxlength media method min minlength multiple muted name nomodule novalidate open optimum pattern ping placeholder playsinline popovertarget popovertargetaction poster preload readonly referrerpolicy rel required reversed rows rowspan sandbox scope selected shape size sizes span src srcdoc srclang srcset start step summary target type usemap value width wrap xmlns closedby command commandfor"
end
compile-only

# Those that are there or not.
[*] -> [* | names:any]
word __ht-flags "allowfullscreen async autofocus autoplay checked controls default defer disabled formnovalidate hidden inert ismap itemscope loop multiple muted nomodule novalidate open playsinline readonly required reversed selected" end
compile-only

# Those whose value is an address.
[*] -> [* | names:any]
word __ht-addresses "action cite data formaction href itemid ping poster src xlink:href" end
compile-only

# The elements that end a p, in a browser.
[*] -> [* | names:any]
word __ht-blocks
    "address article aside blockquote details dialog div dl fieldset figcaption figure footer form h1 h2 h3 h4 h5 h6 header hgroup hr main menu nav ol p pre search section table ul"
end
compile-only

# Where an element must stand: its parents.
[* | name:any] -> [* | parents:any]
word __ht-parents
    let name in
        name "li" __ht-is? if "ul ol menu" ret end
        name "dt dd" __ht-in? if "dl div" ret end
        name "tr" __ht-is? if "table thead tbody tfoot" ret end
        name "td th" __ht-in? if "tr" ret end
        name "thead tbody tfoot caption colgroup" __ht-in? if "table" ret end
        name "col" __ht-is? if "colgroup" ret end
        name "option" __ht-is? if "select datalist optgroup" ret end
        name "optgroup" __ht-is? if "select" ret end
        name "summary" __ht-is? if "details" ret end
        name "legend" __ht-is? if "fieldset" ret end
        name "figcaption" __ht-is? if "figure" ret end
        nil
    end
end
compile-only

# "line 4" of an element or a block.
[* | tok:any] -> [* | text:any]
word __ht-line token-line int>string "line " swap string-append end
compile-only

# ---- What is written -------------------------------------------------------

# A part of the text, as a string literal has it.
[*, s:any | part:any] -> [*]
word _html-text
    let s part in
        s "gap" __ht-get let gap in
            gap "" __ht-is? not if s "text" __ht-get gap __ht-add s "gap" "" __ht-put end
        end
        s "text" __ht-get part __ht-add
    end
end
compile-only

# Tokens for the words of the text.
[*, s:any, words:any | tok:any] -> [*]
word _html-words
    let s words tok in
        words " " string-split let ws in
            ws list-length for i in s "out" __ht-get tok ws i list-get token-with-lexeme __ht-add end
        end
    end
end
compile-only

# The text so far written by the word.
[*, s:any | tok:any] -> [*]
word _html-flush
    let s tok in
        s "gap" __ht-get "" __ht-is? not if s "" _html-text end
        s "text" __ht-get "" string-join let text in
            text "" __ht-is? if ret end
            s "text" list-new __ht-put
            s "out" __ht-get tok nil "\"" text "\"" __ht-join token-with-lexeme __ht-add
            s "_page_out _html_put" tok _html-words
        end
    end
end
compile-only

# ---- Elements ----------------------------------------------------------------

# What the library has for that place, 0 without one.
[*, s:any | key:any] -> [* | word:any]
word __ht-hook
    let s key in
        s "hooks" __ht-get let h in h nil? if 0 else h key map-get not if drop 0 end end end
    end
end
compile-only

[*, s:any | after?:bool] -> [*]
word __ht-at-tag let s after in s "tag" __ht-hook let w in w if s after w call end end end end
compile-only

# The number of open elements that the innermost block did not open.
[* | s:any] -> [* | n:int]
word __ht-floor
    "blocks" __ht-get dup list-empty? if drop 0 else list-last "open" __ht-get end
end
compile-only

[*, s:any | names:any] -> [* | elem:any]
word _html-inside
    # (the innermost open one of those, nil when there is none)
    let s names in
        s "open" __ht-get let open in
            open list-length for i in
                open open list-length 1 - i - list-get let e in
                    e "name" __ht-get names __ht-in? if e ret end
                end
            end
        end
        nil
    end
end
compile-only

# May the element stand where it is?
[*, s:any, name:any | tok:any] -> [*]
word __ht-place
    let s name tok in
        s "svg math" _html-inside nil? not if ret end
        name __ht-elements __ht-in? name "-" string-contains? or not if
            nil "HTML has no element <" name ">" __ht-join tok __ht-fail
        end
        name __ht-blocks __ht-in? if
            s "p button" _html-inside let e in
                e nil? not and-if e "name" __ht-get "p" __ht-is? end if
                    nil "<" name "> cannot stand in the <p> of " e "tok" __ht-get __ht-line ": a browser ends the <p> before it" __ht-join tok __ht-fail
                end
            end
        end
        name "a button form" __ht-in? if
            s name _html-inside let e in
                e nil? not if nil "<" name "> in the <" name "> of " e "tok" __ht-get __ht-line __ht-join tok __ht-fail end
            end
        end
        name __ht-parents let parents in
            parents nil? not and-if s "open" __ht-get list-empty? not end if
                s "open" __ht-get list-last let e in
                    e "name" __ht-get parents __ht-in? e "name" __ht-get "template" __ht-is? or not if
                        nil "<" name "> stands in <" parents " " string-split "> or <" string-join ">, not in <" e "name" __ht-get ">" __ht-join tok __ht-fail
                    end
                end
            end
        end
    end
end
compile-only

# The tag's >: its element is open from here (void?: it has no end).
[*, s:any | closed?:bool] -> [*]
word __ht-opened
    let s closed in
        s "tag" __ht-get s "tagtok" __ht-get let name tok in
            name "img" __ht-is? and-if s "attrs" __ht-get "alt" list-contains? not end if
                "an <img> says in alt=\"...\" what it shows (alt=\"\" for an ornament)" tok __ht-fail
            end
            name __ht-voids __ht-in? let void in
                closed void not and and-if s "svg math" _html-inside nil? name "svg" __ht-is? not and end if
                    nil "/> does not end a <" name "> in HTML: write <" name "></" name ">" __ht-join tok __ht-fail
                end
                void closed or not if
                    s "open" __ht-get map-new "name" name map-set "tok" tok map-set __ht-add
                end
            end
            s "mode" name "script style" __ht-in? closed not and if "raw" else "text" end __ht-put
            s __ht-note-tag
        end
    end
end
compile-only

# </NAME>.
[*, s:any, name:any | tok:any] -> [*]
word __ht-close
    let s name tok in
        s "open" __ht-get let open in
            name __ht-voids __ht-in? if nil "<" name "> has no end tag" __ht-join tok __ht-fail end
            open list-empty? if nil "</" name "> ends nothing: no element is open" __ht-join tok __ht-fail end
            open list-last let e in
                open list-length s __ht-floor <= if
                    nil "</" name "> ends an element from outside of the block of " s "blocks" __ht-get list-last "tok" __ht-get __ht-line
                    ": what is opened outside is closed outside" __ht-join tok __ht-fail
                end
                e "name" __ht-get name __ht-is? not if
                    nil "</" name ">, but the <" e "name" __ht-get "> of " e "tok" __ht-get __ht-line " is open" __ht-join tok __ht-fail
                end
            end
            open list-pop 2drop drop
        end
    end
end
compile-only

# An attribute's name, and what a value in it is.
[*, s:any, name:any | tok:any] -> [*]
word __ht-attribute
    let s name tok in
        s "attribute" __ht-hook let w in s "written" w if s name tok w call else nil end __ht-put end
        s "written" __ht-get nil? s "svg math" _html-inside nil? and s "tag" __ht-get "svg math" __ht-in? not and if
            name __ht-attributes __ht-in? name "data-" string-starts-with? or name "aria-" string-starts-with? or name "on" string-starts-with? or
            s "tag" __ht-get "-" string-contains? or not if
                nil "HTML has no attribute " name __ht-join tok __ht-fail
            end
        end
        s "attrs" __ht-get name list-contains? if nil "<" s "tag" __ht-get "> has " name " twice" __ht-join tok __ht-fail end
        s "attrs" __ht-get name __ht-add
        s "attr" name __ht-put
        s "vals" __ht-get name map-new "text" "" map-set "tok" tok map-set "open" 1 map-set __ht-put
        # (the values of a library's attribute stand between blanks: each is written as one)
        s "url" name __ht-addresses __ht-in? if "start" elif s "written" __ht-get nil? not if "query" else "" end __ht-put
    end
end
compile-only

# More of the value the attribute has; with last? what follows is not known.
[*, s:any, text:any | last?:bool] -> [*]
word __ht-value-part
    let s text last in
        s "vals" __ht-get s "attr" __ht-get __ht-get let v in
            v "open" __ht-get if
                v "text" v "text" __ht-get text string-append __ht-put
                last if v "open" 0 __ht-put end
            end
        end
    end
end
compile-only

# The tags whose addresses or names a library checks when all is read (web/routes.sl,
# web/live_pages.sl): maps of tag and vals, those by attribute: text ({} for a value) and tok.
[*] -> [* | tags:any]
word _html-tags "html-tags" list-new ct-store-get-or end
compile-only

[* | s:any] -> [*]
word __ht-note-tag
    let s in
        s "vals" __ht-get let vals in
            "href action formaction src id data-live data-on data-copy" " " string-split let names in
                names list-length for i in
                    vals names i list-get map-has? if
                        _html-tags map-new "tag" s "tag" __ht-get map-set "vals" vals map-set list-append "html-tags" swap ct-store-set
                        ret
                    end
                end
            end
        end
    end
end
compile-only

# ---- Text ----------------------------------------------------------------------

# A string literal read: a map of its token (tok), lexeme (lex), its characters
# (chars) and where each is in the lexeme (at; a \ before one is not one).
[* | tok:any] -> [* | x:any]
word __ht-read
    list-new list-new let tok chars places in
        tok token-lexeme "." source-cursor-new let c in
            c source-cursor-read 2drop
            begin
                c source-cursor-pos c source-cursor-read nip let at ch in
                    places at __ht-add
                    ch '"' == if break end
                    ch '\\' == if c source-cursor-read nip ch! end
                    chars ch __ht-add
                end
            again
        end
        map-new "tok" tok map-set "lex" tok token-lexeme map-set "chars" chars map-set "at" places map-set
    end
end
compile-only

# The character at i, -1 past the end.
[*, x:any | i:int] -> [* | c:int]
word __ht-char
    let x i in x "chars" __ht-get let chars in i chars list-length < if chars i list-get else -1 end end end
end
compile-only

# The text from i to j, as it is in the literal; and as a token, for a place.
[*, x:any, i:int | j:int] -> [* | text:any]
word __ht-part
    let x i j in x "lex" __ht-get x "at" __ht-get i list-get x "at" __ht-get j list-get string-slice end
end
compile-only

[*, x:any, i:int | j:int] -> [* | tok:any]
word __ht-tok
    let x i j in x "tok" __ht-get x "at" __ht-get i list-get x "at" __ht-get j list-get token-slice end
end
compile-only

[* | c:int] -> [* | bool]
word __ht-space? is? [' ' | '\t' | '\n' | '\r' | '\f'] end
compile-only

# Past the blanks from i on.
[*, x:any | i:int] -> [* | i:int]
word __ht-skip let x i in while x i __ht-char __ht-space? do 1 i+! end i end end
compile-only

# Past the name that starts at i.
[*, x:any | i:int] -> [* | i:int]
word __ht-name
    let x i in
        while x i __ht-char is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '-' | '_' | ':' | '.'] do 1 i+! end
        i
    end
end
compile-only

# The text is at i.
[*, x:any, i:int | text:any] -> [* | bool]
word __ht-here?
    let x i text in
        i text string-length + let j in
            j x "chars" __ht-get list-length <= and-if x i j __ht-part string-lower text __ht-is? end
        end
    end
end
compile-only

# Where the text is from i on (-1: nowhere).
[*, x:any, i:int | text:any] -> [* | i:int]
word __ht-find
    let x i text in
        while i x "chars" __ht-get list-length < do
            x i text __ht-here? if i ret end
            1 i+!
        end
        -1
    end
end
compile-only

# Blanks at i, one written for all of them (none at the page's start): past them.
[*, s:any, x:any | i:int] -> [* | i:int]
word __ht-blanks
    let s x i in
        x i __ht-skip let j in
            s "gap" __ht-get "\n" __ht-is? not and-if s "out" __ht-get list-empty? s "text" __ht-get list-empty? and s "half" __ht-get nil? and not end if
                s "gap" " " __ht-put
                x i j __ht-part "\n" string-contains? if s "gap" "\n" __ht-put end
            end
            j
        end
    end
end
compile-only

# What a page's head ends with in a program that shows its pages as their files are now
# (l2 run --debug: see web/debug_pages.sl), "" in others.
ifdef L2_WEB_DEBUG
[*] -> [* | text:any]
word __ht-debug "<script src=\"/-l2/debug.js\" defer></script>" end
elsedef
[*] -> [* | text:any]
word __ht-debug "" end
endif
compile-only

# An end tag at i: past it.
[*, s:any, x:any | i:int] -> [* | i:int]
word __ht-end-tag
    let s x i in
        i 2 + x i 2 + __ht-name let from to in
            to from == if "an end tag has a name after </" x i i 1 + __ht-tok __ht-fail end
            x from to __ht-part let name in
                # (HTML's names are the same in capitals, SVG's are not)
                s "svg math" _html-inside nil? if name string-lower name! end
                s "open" __ht-get list-empty? if nil else s "open" __ht-get list-last end let e in
                    s name x i to __ht-tok __ht-close
                    name "head" string-equal? if s __ht-debug _html-text end
                    s nil "</" name ">" __ht-join _html-text
                    s "close" __ht-hook let w in w if s e w call end end
                end
            end
            x to __ht-skip to!
            x to __ht-char '>' != if "this end tag has no >" x i from __ht-tok __ht-fail end
            to 1 +
        end
    end
end
compile-only

# A < in text, at i: past what it starts.
[*, s:any, x:any | i:int] -> [* | i:int]
word __ht-tag
    let s x i in
        x i 1 + __ht-char let c in
            x i "<!--" __ht-here? if
                x i "-->" __ht-find let j in
                    j 0 < if "this comment has no --> (values cannot stand in one; {# ... } is a comment of the page's own)" x i i 4 + __ht-tok __ht-fail end
                    j 3 + ret
                end
            end
            x i "<!doctype" __ht-here? if
                x i ">" __ht-find let j in
                    j 0 < if "this <!doctype has no >" x i i 1 + __ht-tok __ht-fail end
                    s x i j 1 + __ht-part _html-text j 1 + ret
                end
            end
            c '/' == if s x i __ht-end-tag ret end
            c is? ['a'..'z' | 'A'..'Z'] not if "a < that starts no tag is written &lt;" x i i 1 + __ht-tok __ht-fail end
            i 1 + x i 1 + __ht-name let from to in
                x from to __ht-part x i to __ht-tok let name tok in
                    s "svg math" _html-inside nil? if name string-lower name! end
                    s name tok __ht-place
                    s "tag" name __ht-put s "tagtok" tok __ht-put s "attrs" list-new __ht-put s "vals" map-new __ht-put
                    s "<" name string-append _html-text
                    s "mode" "tag" __ht-put
                    to
                end
            end
        end
    end
end
compile-only

# In a page's text, from i on: to the next < or the end.
[*, s:any, x:any | i:int] -> [* | i:int]
word __ht-in-text
    let s x i in
        x i __ht-char '<' == if s x i __ht-tag ret end
        s "pre textarea" _html-inside nil? let packed in
            packed and-if x i __ht-char __ht-space? end if s x i __ht-blanks ret end
            i x "chars" __ht-get let j chars in
                chars list-length let n in
                while j n < do
                    chars j list-get let c in
                        c '<' == if break end
                        packed and-if c 32 <= and-if c __ht-space? end end if break end
                        # ({# ... } is a comment)
                        c '{' == and-if x j 1 + __ht-char '#' == end if
                            x j "}" __ht-find let k in
                                k 0 < if "this comment has no }" x j j 2 + __ht-tok __ht-fail end
                                j i > if s x i j __ht-part _html-text end
                                k 1 + ret
                            end
                        end
                        # ({{ is a {)
                        c '{' == and-if x j 1 + __ht-char '{' == end if s x i j 1 + __ht-part _html-text j 2 + ret end
                    end
                    1 j+!
                end
                end
                s x i j __ht-part _html-text
                j
            end
        end
    end
end
compile-only

# In a tag, from i on: past an attribute's name and the quote of its value, or
# the tag's end.
[*, s:any, x:any | i:int] -> [* | i:int]
word __ht-in-tag
    let s x i in
        x i __ht-char let c in
            c __ht-space? if x i __ht-skip let j in x j __ht-char '>' != if s " " _html-text end j ret end end
            c '>' == if s 0 __ht-at-tag s ">" _html-text s 0 __ht-opened s 1 __ht-at-tag i 1 + ret end
            c '/' == and-if x i 1 + __ht-char '>' == end if s 0 __ht-at-tag s "/>" _html-text s 1 __ht-opened s 1 __ht-at-tag i 2 + ret end
            x i __ht-name let to in
                to i == if "this cannot stand in a tag" x i i 1 + __ht-tok __ht-fail end
                x i to __ht-part let name in
                    s "svg math" _html-inside nil? and-if s "tag" __ht-get "svg" __ht-is? not end if name string-lower name! end
                    s name x i to __ht-tok __ht-attribute
                    # (one of a library's has another name in HTML)
                    s "written" __ht-get nil? not if s "written" __ht-get name! end
                    s "attrtok" x i to __ht-tok __ht-put
                    x to __ht-skip let j in
                        x j __ht-char '=' != if s name _html-text to ret end
                        x j 1 + __ht-skip j!
                        x j __ht-char let q in
                            q is? ['"' | '\''] not if nil "the value of " name " stands in quotes: " name "=\"...\"" __ht-join x i to __ht-tok __ht-fail end
                            s "quote" q __ht-put s "mode" "value" __ht-put
                            # (selected="{...}": the name is written with the value, or is not)
                            name __ht-flags __ht-in? and-if x j 1 + __ht-char 0 < end if s "flag" name __ht-put
                            else s nil name "=" x j j 1 + __ht-part __ht-join _html-text end
                            j 1 +
                        end
                    end
                end
            end
        end
    end
end
compile-only

# In an attribute's value, from i on: to its end or a value's place.
[*, s:any, x:any | i:int] -> [* | i:int]
word __ht-in-value
    let s x i in
        i s "quote" __ht-get let j q in
            s "flag" __ht-get nil? not if
                s "flag" __ht-get "" __ht-is? not or-if x j __ht-char q != end if
                    nil s "attr" __ht-get " is there or not: its value is one { } that leaves a bool" __ht-join s "attrtok" __ht-get __ht-fail
                end
                s "flag" nil __ht-put  s "mode" "tag" __ht-put
                x j 1 + __ht-char is? ['>' | '/' | -1] or-if x j 1 + __ht-char __ht-space? end not if
                    "a blank stands between two attributes" x j 1 + j 2 + __ht-tok __ht-fail
                end
                j 1 + ret
            end
            x i "javascript:" __ht-here? s "url" __ht-get "start" __ht-is? and if "a script stands in a file of its own, not in an address" x i i 11 + __ht-tok __ht-fail end
            begin
                x j __ht-char let c in
                    c 0 < if s x i j __ht-part _html-text s x i j __ht-part 0 __ht-value-part j ret end
                    c q == if
                        s x i j __ht-part 0 __ht-value-part
                        s x i j 1 + __ht-part _html-text s "mode" "tag" __ht-put
                        x j 1 + __ht-char is? ['>' | '/' | -1] or-if x j 1 + __ht-char __ht-space? end not if
                            "a blank stands between two attributes" x j 1 + j 2 + __ht-tok __ht-fail
                        end
                        j 1 + ret
                    end
                    c '{' == x j 1 + __ht-char '{' == and if
                        s x i j 1 + __ht-part _html-text s x i j 1 + __ht-part 0 __ht-value-part j 2 + ret
                    end
                    s "url" __ht-get "" __ht-is? not if
                        c is? ['?' | '#'] if s "url" "query" __ht-put
                        elif s "url" __ht-get "start" __ht-is? c __ht-space? not and if s "url" "path" __ht-put end
                    end
                end
                1 j+!
            again
        end
    end
end
compile-only

# In a script or a style, from i on: to its end tag.
[*, s:any, x:any | i:int] -> [* | i:int]
word __ht-in-raw
    let s x i in
        x i "</" s "tag" __ht-get string-append __ht-find let j in
            j 0 < if x "chars" __ht-get list-length j! else s "mode" "text" __ht-put end
            j i > if s x i j __ht-part "{{" "{" string-replace _html-text end
            j
        end
    end
end
compile-only

# The text of a literal.
[*, s:any | tok:any] -> [*]
word __ht-scan
    __ht-read 0 let s x i in
        x "chars" __ht-get list-length let n in
            while i n < do
                s x i s "mode" __ht-get let mode in
                    mode "text" __ht-is? if __ht-in-text
                    elif mode "tag" __ht-is? if __ht-in-tag
                    elif mode "value" __ht-is? if __ht-in-value
                    else __ht-in-raw end
                end i!
            end
        end
    end
end
compile-only

# ---- Code ------------------------------------------------------------------------

# The page of that name: its values' types (kinds) and whether it has a {content}.  Each is kept
# on its own, for this is asked for each word of the pages' code.
[* | name:any] -> [*, page:any | found:any]
word __ht-page "html-page " swap string-append ct-store-get end
compile-only

[*, name:any | page:any] -> [*]
word __ht-page! swap "html-page " swap string-append swap ct-store-set end
compile-only

[* | name:any] -> [* | bool]
word __ht-around? __ht-page if "content" __ht-get else drop 0 end end
compile-only

# The code's tokens for the word: a page called gets the buffer.
[*, s:any | t:any] -> [*]
word __ht-code-token
    let s t in
        t token-lexeme s "out" __ht-get let x out in
            x __ht-page let page found in
                found if
                    page "content" __ht-get if nil x " is a page around others: {... " x "} ... {end}" __ht-join t __ht-fail end
                    s t __ht-text-only
                    # (one that is an element of its own stands where that can)
                    page "element" map-get if s swap t __ht-place else drop end
                    s "_page_out" t _html-words
                elif x "raw-html" __ht-is? if
                    s t __ht-text-only
                    s "_page_out _html_put" t _html-words ret
                end
                out t __ht-add
            end
        end
    end
end
compile-only

# HTML goes where text can.
[*, s:any | t:any] -> [*]
word __ht-text-only
    let s t in
        s "mode" __ht-get "text" __ht-is? not s "title textarea" _html-inside nil? not or if
            nil t token-lexeme " writes HTML: it stands between tags, not in one" __ht-join t __ht-fail
        end
    end
end
compile-only

# What the value of the code at tok is in: "text", "" (an attribute),
# "start", "path" or "query" (of an address), "number".
[*, s:any | tok:any] -> [* | where:any]
word __ht-where
    let s tok in
        s "mode" __ht-get let mode in
            mode "text" __ht-is? if "text" ret end
            mode "tag" __ht-is? if "a value in a tag stands in quotes: name=\"{...}\"" tok __ht-fail end
            mode "raw" __ht-is? if
                nil "no value can stand in a <" s "tag" __ht-get ">: give it in an attribute, data-NAME=\"{...}\" (a { with a blank after it is text)" __ht-join tok __ht-fail
            end
        end
        s "{}" 0 __ht-value-part
        s "attr" __ht-get let name in
            s "flag" __ht-get nil? not if
                s "flag" __ht-get "" __ht-is? if nil name " is there or not: its value is one { } that leaves a bool" __ht-join s "attrtok" __ht-get __ht-fail end
                s "flag" "" __ht-put "flag:" name string-append ret
            end
            name "on" string-starts-with? name "srcdoc srcset imagesrcset" __ht-in? or if
                nil "no value can stand in " name __ht-join tok __ht-fail
            end
            name "style" __ht-is? if "number" ret end
        end
        s "url" __ht-get
        s "url" __ht-get "start" __ht-is? if s "url" "path" __ht-put end
    end
end
compile-only

# A block opened at tok (page: the one around its part, or nil; close: what stands
# before its end).
[*, s:any, tok:any, page:any | close:any] -> [*]
word __ht-open-block
    let s tok page close in
        # (what the value is depends on the block)
        s "mode" __ht-get "value" __ht-is? if s "{}" 1 __ht-value-part end
        s "blocks" __ht-get
        map-new "tok" tok map-set "page" page map-set "close" close map-set
        "mode" s "mode" __ht-get map-set "open" s "open" __ht-get list-length map-set
        "attrs" s "attrs" __ht-get list-clone map-set
        __ht-add
    end
end
compile-only

# A block's part ends at tok: what it opened is closed.
[*, s:any, tok:any | what:any] -> [* | block:any]
word __ht-part-end
    let s tok what in
        s "blocks" __ht-get list-empty? if nil what " belongs to no block" __ht-join tok __ht-fail end
        s "blocks" __ht-get list-last let b in
            s "open" __ht-get list-length b "open" __ht-get > if
                s "open" __ht-get list-last let e in
                    nil "<" e "name" __ht-get "> of " e "tok" __ht-get __ht-line " is still open: what a block opens it closes" __ht-join tok __ht-fail
                end
            end
            s "mode" __ht-get b "mode" __ht-get __ht-is? not if
                nil "the block of " b "tok" __ht-get __ht-line " starts " b "mode" __ht-get __ht-mode-text " and ends " s "mode" __ht-get __ht-mode-text __ht-join tok __ht-fail
            end
            b
        end
    end
end
compile-only

[* | mode:any] -> [* | text:any]
word __ht-mode-text
    let m in
        m "text" __ht-is? if "between tags" elif m "tag" __ht-is? if "in a tag" elif m "value" __ht-is? if "in an attribute's value" else "in a script or style" end
    end
end
compile-only

# {ARGS PAGE}: the start of a page around what follows, up to {end}.
[*, s:any | toks:any] -> [*]
word __ht-around
    let s toks in
        toks list-last list-new list-new let name lets given in
            s name __ht-text-only
            name token-lexeme __ht-page drop "kinds" __ht-get let kinds in
                kinds list-length for i in
                    "page_value" gensym let v in
                        lets kinds i list-get "str" string-starts-with? if v ":str" string-append else v end __ht-add
                        given v __ht-add
                    end
                end
            end
            s "out" __ht-get list-length let begun in
                toks 0 -1 list-slice let args in args list-length for i in s args i list-get __ht-code-token end end
                lets list-empty? not if s nil "let " lets " " string-join " in" __ht-join name _html-words end
                s "out" __ht-get dup list-length begun swap list-slice let again_ in
                    s nil given " " string-join " _page_out " name token-lexeme ".open" __ht-join string-strip name _html-words
                    # (with no values there is no let, so no end)
                    s name name token-lexeme nil given " " string-join " _page_out " name token-lexeme ".close" __ht-join string-strip __ht-open-block
                    s "blocks" __ht-get list-last "again" again_ map-set "named?" lets list-empty? not map-set drop
                end
            end
        end
    end
end
compile-only

# The blocks the language and its libraries have, by what opens and what ends one.
[*] -> [* | names:any]
word __ht-openers "if and-if or-if for while begin let match foreach range defer unless repeat arena-scope try" end
compile-only

# The code of a { } (toks, at the { tok).
[*, s:any, toks:any | tok:any] -> [*]
word __ht-code
    let s toks tok in
        toks list-length let n in
            n 0 == if ret end
            toks 0 list-get token-lexeme toks n 1 - list-get token-lexeme let first last in
                n 1 == first "content" __ht-is? and s "slot?" __ht-get and if s tok __ht-content ret end
                s tok _html-flush
                last __ht-around? if s toks __ht-around ret end
                first "else elif catch finally" __ht-in? or-if last "=>" __ht-is? end let part in
                    0 0 let depth down in
                        # (an elif's if goes on with the block)
                        0 let chain in
                            n for i in
                                toks i list-get token-lexeme let x in
                                    x "elif" __ht-is? if 1 chain!
                                    elif x __ht-openers __ht-in? if
                                        chain x "if" __ht-is? and if 0 chain! else 1 depth+! end
                                    elif x "end again until" __ht-in? if
                                        depth 0 > if -1 depth+! else 1 down+! end
                                    end
                                end
                            end
                        end
                        part if
                            s toks 0 list-get first __ht-part-end let b in
                                b "page" __ht-get nil? not if nil first " belongs to no block" __ht-join tok __ht-fail end
                                s "attrs" b "attrs" __ht-get list-clone __ht-put
                            end
                        end
                        down for i in
                            s toks i list-get first __ht-part-end drop
                            s "blocks" __ht-get list-pop drop let b in
                                drop
                                b "close" __ht-get "" __ht-is? not if s b "close" __ht-get tok _html-words end
                                b "page" __ht-get nil? not and-if b "close" __ht-get "_page_out" string-starts-with? end if toks list-pop-front 2drop drop -1 n+! end
                            end
                        end
                        # (what ends in a page leaves no value)
                        part depth or down or last "raw-html" __ht-is? or last __ht-page nip or if
                            n for i in s toks i list-get __ht-code-token end
                            depth for i in s tok nil "" __ht-open-block end
                        else
                            # (what is under the value says how many cells it has)
                            s "mode" __ht-get "text" __ht-is? if "text" else s tok __ht-where end let where in
                                s "0 as _HtmlMark" tok _html-words
                                n for i in s toks i list-get __ht-code-token end
                                s "_html-value" tok _html-words
                                # (with the names in the code)
                                n for i in toks i list-get let t in t identifier? if nil where " " t token-lexeme __ht-join where! end end end
                                s "out" __ht-get tok nil "\"" where "\"" __ht-join token-with-lexeme __ht-add
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# {content}: the word's first half ends here.  When it stands in pages around it, the first
# half opens them and the second closes them, with the same values: their code is in both.
[*, s:any | tok:any] -> [*]
word __ht-content
    let s tok in
        s "blocks" __ht-get list-new let blocks again_ in
            blocks list-length for i in
                blocks i list-get let b in
                    b "page" __ht-get nil? if "{content} stands in no block but a page around it" tok __ht-fail end
                    again_ b "again" __ht-get list-extend drop
                end
            end
            s tok __ht-text-only
            s "half" __ht-get nil? not if "a page has one {content}" tok __ht-fail end
            s tok _html-flush
            blocks list-length for i in blocks i list-get "named?" __ht-get if s "end" tok _html-words end end
            s "half" s "out" __ht-get __ht-put
            s "out" again_ __ht-put
        end
    end
end
compile-only

# The mark's type, by the name it has here (after an import as P, P's).
[*] -> [* | name:any]
word __ht-mark `_HtmlMark` syntax>list 0 list-get token-lexeme end
compile-only

# In a page, after a value: the words that write it, by its type; the string
# after it says where it stands (__ht-where), and the names in its code.
[*] -> [*]
word _html-value
    ct-parser-consume let tok in
        tok token-lexeme 1 -1 string-slice " " string-split dup 0 list-get swap 0 ct-kind-top 1 ct-kind-top 2 ct-kind-top let where names top under third in
            nil let put in
                top __ht-mark __ht-is? if "" put!
                elif under __ht-mark __ht-is? if
                    top nil? if "the type of this value is not known here: say it, {... as int}" tok __ht-fail end
                    where "flag:" string-starts-with? if
                        top "bool" __ht-is? not if nil where 5 where string-length string-slice " is there or not: its value is a bool, and this is '" top "'" __ht-join tok __ht-fail end
                    end
                    top ct-kind-info let info in
                        where "flag:" string-starts-with? if nil "as int _page_out \"" where 5 where string-length string-slice "\" _html_flag" __ht-join put!
                        elif info "form" __ht-get "enum" __ht-is? where "number" __ht-is? not and if
                            nil top ".name _page_out " where __ht-writer __ht-join put!
                        elif info "base" __ht-get "int" __ht-is? top "int" __ht-is? or top "bool" __ht-is? not and if "as int _page_out _html_int" put!
                        else
                            nil "a page writes texts and numbers, not a '" top "'" top "bool" __ht-is? if ": {... if}yes{else}no{end}" else "" end __ht-join tok __ht-fail
                        end
                    end
                elif third __ht-mark __ht-is? if
                    top nil? or-if top "int" __ht-is? end under nil? or-if under "ptr" __ht-is? end and not if
                        "this leaves two values, and a { } writes one" tok __ht-fail
                    end
                    where "flag:" string-starts-with? if nil where 5 where string-length string-slice " is there or not: its value is a bool, and this is a text" __ht-join tok __ht-fail end
                    where "number" __ht-is? if "in a style only a number can stand: give the element a class" tok __ht-fail end
                    "_page_out " where __ht-writer string-append put!
                else
                    # (an unknown word: the compiler tells of it)
                    names list-length 1 - for i in
                        names i 1 + list-get dup ct-def-exists? swap ct-parser-local-kind nil? not or not if ret end
                    end
                    "a { } writes one value, a text or a number, and this leaves something else, or calls what stands later in the file" tok __ht-fail
                end
                list-new let out in
                    put " drop" string-append string-strip " " string-split let ws in
                        ws list-length for i in out tok ws i list-get token-with-lexeme __ht-add end
                    end
                    out ct-parser-inject
                end
            end
        end
    end
end
immediate
compile-only

[* | where:any] -> [* | word:any]
word __ht-writer
    let w in
        w "start" __ht-is? if "html_url" elif w "path" __ht-is? if "html_url_path" elif w "query" __ht-is? if "html_url_part" else "html_text" end
    end
end
compile-only

# ---- page --------------------------------------------------------------------------

# The values in ( ): their names and types.
[* | at:any] -> [*, names:any | kinds:any]
word __ht-values
    list-new list-new let at names kinds in
        0 ct-parser-peek dup nil? if drop "" else token-lexeme end "(" __ht-is? if
            ct-parser-consume drop
            "(" ")" ct-parser-collect-balanced not if "this ( has no )" at __ht-fail end
            nil "" let toks name type in
                toks at "," token-with-lexeme list-append toks!
                toks list-length for i in
                    toks i list-get let t in
                        t token-lexeme let x in
                            x "," __ht-is? if
                                name nil? not if
                                    type "" __ht-is? if nil "say the type of " name token-lexeme ": " name token-lexeme ":str" __ht-join name __ht-fail end
                                    names name __ht-add kinds type __ht-add
                                end
                                nil name! "" type!
                            elif name nil? if
                                x ":" string-split let ps in
                                    t ps 0 list-get token-with-lexeme identifier? not if "a value's name has letters, digits and _ , as a let's has" t __ht-fail end
                                    t name! ps list-length 1 > if t t token-lexeme ":" string-split 0 list-get token-with-lexeme name! ps 1 ps list-length list-slice ":" string-join type! end
                                end
                            else type x string-append type! end
                        end
                    end
                end
            end
        end
        names kinds
    end
end
compile-only

# A word of a page: its name, the values, the code.
[*, s:any, name:any, full:any | code:any] -> [*]
word __ht-word
    let s name full code in
        s "values" __ht-get s "kinds" __ht-get "[*, " let names kinds effect in
            list-new let out in
                s "out" out __ht-put
                s nil "word " full " let" __ht-join name _html-words
                names list-length for i in
                    names i list-get kinds i list-get let v kind in
                        nil effect v token-lexeme ":" kind ", " __ht-join effect!
                        # (a value that may be 0 is said in the effect; a local has only the type)
                        out v nil v token-lexeme ":" kind dup "|0" string-ends-with? if 0 -2 string-slice end __ht-join token-with-lexeme __ht-add
                    end
                end
                s "_page_out in" name _html-words
                out code list-extend drop
                s "end end" name _html-words
                full nil effect 0 -2 string-slice " | page:ptr] -> [*]" __ht-join ct-def-set-kinds drop
                s "all" __ht-get out list-extend drop
            end
        end
    end
end
compile-only

# What stands behind `page`: the name, the values' names and types, the text's tokens.
[* | at:any] -> [*, name:any, names:any, kinds:any | toks:any]
word _html-read
    let at in
        ct-parser-definition nil? not if at token-lexeme " stands at the top level" string-append at __ht-fail end
        ct-parser-consume at __ht-values list-new let name names kinds toks in
            begin
                ct-parser-eof? if nil "this " at token-lexeme " has no end" __ht-join name __ht-fail end
                ct-parser-consume let t in
                    toks t __ht-add
                    t token-lexeme "\"" string-starts-with? t token-lexeme "{" __ht-is? or not if break end
                    t token-lexeme "{" __ht-is? if
                        "{" "}" ct-parser-collect-balanced drop let code in toks code __ht-add end
                    end
                end
            again
            name names kinds toks
        end
    end
end
compile-only

# Makes the page's word (hooks: see `s` above, nil for a plain page).
[*, name:any, names:any, kinds:any, toks:any | hooks:any] -> [*]
word _html-make
    let name names kinds toks hooks in
        map-new "mode" "text" map-set "open" list-new map-set "blocks" list-new map-set "attrs" list-new map-set
        "text" list-new map-set "gap" "" map-set "out" list-new map-set "all" list-new map-set "url" "" map-set
        "values" names map-set "kinds" kinds map-set "slot?" 1 map-set "hooks" hooks map-set
        let s in
            # (a page may call itself)
            hooks nil? if nil else hooks "word" __ht-get end let more in
                name token-lexeme map-new "kinds" kinds map-set "content" 0 map-set more nil? not if "element" "div" map-set end __ht-page!
                0 let i in
                    while i toks list-length 1 - < do
                        toks i list-get let t in
                            t token-lexeme "{" __ht-is? if
                                1 i+! s toks i list-get t __ht-code
                            else s t __ht-scan end
                        end
                        1 i+!
                    end
                end
                toks list-last let last in
                    s "blocks" __ht-get list-empty? not if "this block has no {end}" s "blocks" __ht-get list-last "tok" __ht-get __ht-fail end
                    s "mode" __ht-get "text" __ht-is? not if nil "this <" s "tag" __ht-get "> does not end" __ht-join s "tagtok" __ht-get __ht-fail end
                    s "open" __ht-get list-empty? not if
                        s "open" __ht-get list-last let e in nil "this <" e "name" __ht-get "> is not closed: </" e "name" __ht-get ">" __ht-join e "tok" __ht-get __ht-fail end
                    end
                    s "gap" "" __ht-put
                    s last _html-flush
                end
                s "half" __ht-get s "out" __ht-get let half code in
                    half nil? if s name name token-lexeme more nil? not if more string-append end code __ht-word
                    else
                        more nil? not if "only a page has {content}" name __ht-fail end
                        name token-lexeme map-new "kinds" kinds map-set "content" 1 map-set __ht-page!
                        s name name token-lexeme ".open" string-append half __ht-word
                        s name name token-lexeme ".close" string-append code __ht-word
                    end
                end
                s "all" __ht-get ct-parser-inject
            end
        end
    end
end
compile-only

# page NAME(VALUES) TEXT end: see the top.
[*] -> [*]
word page ct-parser-current _html-read nil _html-make end
immediate
compile-only

[*] -> [*]
word __ht-forms-on
    "page NAME text" ct-parser-register-definition-form
    "page" ct-parser-register-block-opener
end
compile-only
compile-time __ht-forms-on
