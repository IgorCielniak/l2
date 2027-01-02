# web/markdown - Markdown to HTML that is safe to show, whoever wrote the text
#
#   "# Hi\n\nSome *text*" 0 markdown_html     # own html:str, freed with str_free
#
#   Markdown.size alloc as Markdown let o:Markdown in
#       "/igor/l2/blob/main/" o.links!        # before the links to other files
#       "/igor/l2/raw/main/" o.images!        # and before the images
#       "docs" o.folder!                      # the folder of the file the text is from
#       &highlighted o.code!                  # makes the HTML of a code block
#       &drawn o.block!                       # or something else in the place of some of them
#       text o markdown_html
#   end
#
# It reads CommonMark (0.31) and what GitHub adds: tables, ~~strikethrough~~, task
# lists, bare http://, https:// and www. addresses, and footnotes.  Its HTML has no
# html or body element: it stands in a page of yours, `{text raw-html}` in one of html.sl.
#
# The text may come from a stranger, and no option changes these:
#
# - HTML in the text is never copied.  A tag of a short list (p, div, a, img, table,
#   details, ...) is made anew with the attributes that are harmless; script and style
#   are left out with what is in them, comments too, and other tags are shown as text.
# - Every element that is opened is closed, in order, so the page around stays whole.
# - An address is http, https, mailto or one of this site.  A link with another one is
#   its text only, an image its alt text.  Links to other sites have rel="nofollow noopener".
# - An id is "doc-" and the heading's text as GitHub writes it, so that it is none of the
#   page's; links to "#text" go to "#doc-text".
# - The time and the length of the result grow with the text's length, whatever is in it.
#   Quotes and lists in each other, emphasis and tags in each other: up to 100 deep.

import ../stdlib.sl
import ../str.sl
import ../strbuf.sl
import ../arena.sl
import ../lang/enum.sl
import ../hash.sl
import ../rand.sl
import ../unicode.sl
import html.sl
import ../lang/is.sl
import ../lang/short_circuit.sl

# What markdown_html is told; a field that is 0 or "" says nothing.
struct Markdown
    # what stands before the address of a file in the repository ("guide.md", "../LICENSE"), in a
    # link and in an image; without it such an address stays as it is
    field links str
    field images str
    # the folder of the text's file in the repository, "docs/en": "guide.md" is in that one,
    # "/guide.md" in the first
    field folder str
    # [*, code:str | language:str] -> [* | own html:str]: what stands in the <pre><code> of a
    # block between ``` lines: the code, escaped, with spans in it; it is not looked at again
    field code ptr(ptr int ptr int -> ptr int)
    # the same, but what it makes stands there in place of the whole block, as it is: that it is
    # safe is its maker's duty.  An address of 0 for a block that is none of its own.
    field block ptr(ptr int ptr int -> ptr int)
end

const __MD_DEEP 100         # how deep quotes and lists, tags, and emphasis may be in each other

enum __Block doc quote list item foot para heading code html rule table none end

# A block of the text.  Text is a place in the buffer `text` of __Md, which moves.
struct __Node
    field kind __Block
    field up __Node*
    field next __Node*
    field first __Node*
    field last __Node*
    field line u32          # its first line and its last one
    field until u32
    field from u32          # its text
    field len u32
    field open bool
    field mark u8           # a list's bullet or what is after its number; a fence's character
    field level u8          # a heading's, or the kind of an HTML block (1 to 7)
    field tight bool        # of a list; of an item: it is a task; of code: it has a fence
    field pad u32           # an item's indentation; the length of a fence
    field number u32        # a list's first one; a note's; how far a fence is indented
    field info u32          # the text after a fence
    field infos u32
end

# The parts of a paragraph's or a heading's text, in their order.
enum __Part text code soft hard run bracket link image close tag note end

struct __Tok
    field next __Tok*
    field a ptr             # its text
    field n u32
    field part u8
    field char u8           # a run's
    field opens bool        # what a run can do
    field closes bool
end

# A run of * _ or ~.
struct __Run
    field tok __Tok
    field prev __Run*       # the runs that can still be paired
    field follow __Run*
    field starts __Mark*    # what begins here, the outermost first
    field ends __Mark*      # what ends here, the innermost first
    field tail __Mark*
    field left i64          # its characters that are not used yet
end

# 1 em, 2 strong, 3 del.
struct __Mark
    field next __Mark*
    field tag i64
end

# A [ or ![.
struct __Bracket
    field tok __Tok
    field prev __Bracket*
    field runs __Run*       # the last run before it
    field inner bool        # another one came after it
    field link __Link*
end

struct __Link
    field to str
    field title str
    field close __Tok*
end

# What is found by a name: a link's definition, a footnote, an id, a named character.
struct __Entry
    field next __Entry*
    field hash i64
    field kind i64          # one of the letters l n i c
    field name str
    field value i64
end

struct __Note
    field next __Note*
    field node __Node*
    field number i64
end

struct __Md
    field opts Markdown*
    field arena ptr
    field brief ptr         # another one, for the parts of one text
    field clean ptr         # a strbuf: the text when it had to be made well-formed, or 0
    field text ptr          # strbufs: the blocks' text,
    field out ptr           # the HTML,
    field plain ptr         # and a text for a moment
    # the line that is read
    field line ptr
    field n i64
    field at i64            # up to where, and which column that is
    field col i64
    field split bool        # `at` is in a tab
    field ns i64            # the next character that is no blank, and its column
    field nscol i64
    field indent i64
    field blank bool
    field no i64            # its number
    field ruled i64         # up to there the line is no rule
    field idle bool         # an empty line changes nothing now
    # the blocks
    field doc __Node*
    field box __Node*       # the innermost the line is in
    field tip __Node*       # the innermost that is open
    field old __Node*       # the one before this line
    field kept __Node*      # the innermost that goes on in this line
    field same bool         # all blocks go on
    field depth i64
    field last i64          # where the paragraph's last line begins
    # names
    field slots ptr
    field mask i64
    field k0 i64
    field k1 i64
    field chars bool        # the named characters are in it
    field puncts ptr        # the ranges of the characters that are punctuation, or 0
    field puncts_n i64
    field notes __Note*     # the footnotes used
    field notes_end __Note*
    field notes_n i64
    # what is left to be spent
    field fuel i64          # looks ahead that find nothing
    field spend i64         # text that definitions put in
    field cells i64         # table cells that are not in the text
    field far ptr           # up to where a look ahead went
    # the text that is taken apart
    field start ptr
    field stop ptr
    field run ptr           # text from there has no __Tok yet
    field first __Tok*
    field lasttok __Tok*
    field runs __Run*
    field brackets __Bracket*
    field dead ptr          # a [ before it is in no link any more
    field ticked bool       # `ticks` knows the whole text
    field ticks ptr
    field ticks_n i64       # those from there on are 0
    field pairs ptr
    # the elements that are open
    field stack u8 512
    field top i64
    field raws i64          # tags of the text's own
    field spans i64         # emphasis and links
    field over i64          # those that are too deep, not written
    field in_a i64
end

const __MD_TICKS 256        # the longest run of ` that is code
const __MD_PAIRS 18

# ---------------------------------------------------------------------------
#  Small things
# ---------------------------------------------------------------------------

[*, m:__Md | bytes:int] -> [* | p:ptr]
word __md_new
    let m:__Md n in
        m.arena@ n arena_zalloc dup 0 == if "markdown: out of memory" die end
    end
end

# The same, with anything in it: for a text.
[*, m:__Md | bytes:int] -> [* | p:ptr]
word __md_room
    let m:__Md n in
        m.arena@ n arena_alloc dup 0 == if "markdown: out of memory" die end
    end
end

# For what a text is made of: good until its HTML is written.
[*, m:__Md | bytes:int] -> [* | p:ptr]
word __md_brief
    let m:__Md n in
        m.brief@ n arena_alloc dup 0 == if "markdown: out of memory" die end
    end
end

# A copy that stays.
[*, m:__Md | s:str] -> [* | s:str]
word __md_keep
    let m:__Md s:str in
        m s.len __md_room let p in p s memcpy end
    end
end

[*, m:__Md | s:str] -> [*]
word __md_put let m:__Md s:str in m.out@ s strbuf_append drop end end

[*, m:__Md | c:int] -> [*]
word __md_putc let m:__Md c in m.out@ c strbuf_append_char drop end end

# A text, escaped.
[*, m:__Md | s:str] -> [*]
word __md_text let m:__Md s:str in s m.out@ html_text end end

# A new line, unless one has just begun.
[* | m:__Md] -> [*]
word __md_cr
    let m:__Md in
        m.out@ strbuf_str let s:str in
            s.len 0 > and-if s.ptr s.len + 1 - u8@ '\n' != end if m '\n' __md_putc end
        end
    end
end

[* | c:int] -> [* | bool]
word __md_blank? is? [' ' | '\t' | '\n'] end

[* | c:int] -> [* | bool]
word __md_punct? is? ['!'..'/' | ':'..'@' | '['..'`' | '{'..'~'] end

[*, p:ptr | e:ptr] -> [* | q:ptr]
word __md_skip_blanks
    let p e in
        while p e < and-if p u8@ __md_blank? end do 1 p+! end
        p
    end
end

# The place after blanks with one line end at most among them.
[*, p:ptr | e:ptr] -> [* | q:ptr]
word __md_skip_gap
    0 let p e lines in
        while p e < do
            p u8@ let c in
                c '\n' == if 1 lines+! lines 2 == if break end
                elif c ' ' != c '\t' != and if break end
            end
            1 p+!
        end
        p
    end
end

# The place of the byte, or 0.
[*, m:__Md, p:ptr, e:ptr | c:int] -> [* | q:ptr]
word __md_find
    let m:__Md p e c in
        p e p - c index_of_byte let i in
            i 0 < if e m.far! 0 else p i + end
        end
    end
end

# The place after that text, or 0.
[*, m:__Md, p:ptr, e:ptr | s:str] -> [* | q:ptr]
word __md_find_text
    let m:__Md p e s:str in
        p e p - s index_of let i in
            i 0 < if e m.far! 0 else p i + s.len + end
        end
    end
end

# A look ahead from p that found nothing is paid for: when all is spent, a text is
# taken for what it is at once, so that no text takes long.
[*, m:__Md, p:ptr | q:ptr] -> [* | q:ptr]
word __md_paid
    let m:__Md p q in
        q 0 == if m.far@ p - 0 max 1 + m.fuel-! end
        q
    end
end

[*, a:str | b:str] -> [* | bool]
word __md_starts_ci?
    let a:str b:str in a.len b.len >= and-if a.ptr b.len b streq_ci end end
end

# ---------------------------------------------------------------------------
#  Names
# ---------------------------------------------------------------------------

[*, m:__Md, kind:int | name:str] -> [* | hash:int]
word __md_hash
    let m:__Md kind name:str in m.k0@ kind bxor m.k1@ name siphash24 end
end

# The entry, or 0.
[*, m:__Md, kind:int | name:str] -> [* | e:__Entry]
word __md_named
    let m:__Md kind name:str in
        m kind name __md_hash let h in
            m.slots@ h m.mask@ band cell@ as __Entry let e in
                while e and-if e.hash@ h != or-if e.kind@ kind != end or-if e.name@ name streq not end end do e.next@ e! end
                e
            end
        end
    end
end

# (the name has to stay)
[*, m:__Md, kind:int, name:str | value:int] -> [* | e:__Entry]
word __md_name
    let m:__Md kind name:str value in
        m __Entry.size __md_new as __Entry m kind name __md_hash let e h in
            m.slots@ h m.mask@ band cells + let slot in
                slot @ as __Entry e.next! slot e !
            end
            h e.hash! kind e.kind! name e.name! value e.value!
            e
        end
    end
end

# A label as it is compared: in one case, a blank for all that are side by side.
[*, m:__Md | s:str] -> [* | s:str]
word __md_label_name
    let m:__Md s:str in
        s.ptr s.ptr s.len + m s.len 2 * 4 + __md_room dup let p e to q in
            while p e < do
                p u8@ __md_blank? if
                    p e __md_skip_blanks p!
                    q to > p e < and if q ' ' u8! 1 q+! end
                else
                    p e p - utf8_decode let cp n in
                        n p+!
                        # (the only letter that is two in the other case)
                        cp 0xdf == cp 0x1e9e == or if q 's' u8! q 1 + 's' u8! 2 q+!
                        else q cp uc_fold utf8_encode q+! end
                    end
                end
            end
            to q to -
        end
    end
end

# The named characters, but for & < > ".
const __MD_NAMED "
Tab 9 NewLine 10 excl 33 num 35 dollar 36 percnt 37 apos 39 lpar 40 rpar 41 ast 42 midast 42 plus 43
comma 44 period 46 sol 47 colon 58 semi 59 equals 61 quest 63 commat 64 lbrack 91 lsqb 91 bsol 92 rbrack 93
rsqb 93 Hat 94 lowbar 95 grave 96 lbrace 123 lcub 123 verbar 124 vert 124 rbrace 125 rcub 125
NonBreakingSpace 160 nbsp 160 iexcl 161 cent 162 pound 163 curren 164 yen 165 brvbar 166 sect 167 uml 168
copy 169 ordf 170 laquo 171 not 172 shy 173 reg 174 macr 175 deg 176 plusmn 177 pm 177 sup2 178 sup3 179
acute 180 micro 181 para 182 middot 183 cedil 184 sup1 185 ordm 186 raquo 187 frac14 188 frac12 189 half 189
frac34 190 iquest 191 Agrave 192 Aacute 193 Acirc 194 Atilde 195 Auml 196 Aring 197 AElig 198 Ccedil 199
Egrave 200 Eacute 201 Ecirc 202 Euml 203 Igrave 204 Iacute 205 Icirc 206 Iuml 207 ETH 208 Ntilde 209
Ograve 210 Oacute 211 Ocirc 212 Otilde 213 Ouml 214 times 215 Oslash 216 Ugrave 217 Uacute 218 Ucirc 219
Uuml 220 Yacute 221 THORN 222 szlig 223 agrave 224 aacute 225 acirc 226 atilde 227 auml 228 aring 229
aelig 230 ccedil 231 egrave 232 eacute 233 ecirc 234 euml 235 igrave 236 iacute 237 icirc 238 iuml 239
eth 240 ntilde 241 ograve 242 oacute 243 ocirc 244 otilde 245 ouml 246 div 247 divide 247 oslash 248
ugrave 249 uacute 250 ucirc 251 uuml 252 yacute 253 thorn 254 yuml 255 amacr 257 Abreve 258 abreve 259
Aogon 260 aogon 261 Cacute 262 cacute 263 Ccaron 268 ccaron 269 Dcaron 270 dcaron 271 Dstrok 272 dstrok 273
emacr 275 Eogon 280 eogon 281 Ecaron 282 ecaron 283 Gbreve 286 gbreve 287 imacr 299 Idot 304 inodot 305
Lstrok 321 lstrok 322 Nacute 323 nacute 324 Ncaron 327 ncaron 328 omacr 333 Odblac 336 odblac 337 OElig 338
oelig 339 Rcaron 344 rcaron 345 Sacute 346 sacute 347 Scedil 350 scedil 351 Scaron 352 scaron 353 Tcedil 354
tcedil 355 Tcaron 356 tcaron 357 umacr 363 Uring 366 uring 367 Udblac 368 udblac 369 Yuml 376 Zacute 377
zacute 378 Zdot 379 zdot 380 Zcaron 381 zcaron 382 fnof 402 circ 710 tilde 732 Alpha 913 Beta 914 Gamma 915
Delta 916 Epsilon 917 Zeta 918 Eta 919 Theta 920 Iota 921 Kappa 922 Lambda 923 Mu 924 Nu 925 Xi 926
Omicron 927 Pi 928 Rho 929 Sigma 931 Tau 932 Upsilon 933 Phi 934 Chi 935 Psi 936 Omega 937 alpha 945
beta 946 gamma 947 delta 948 epsilon 949 zeta 950 eta 951 theta 952 iota 953 kappa 954 lambda 955 mu 956
nu 957 xi 958 omicron 959 pi 960 rho 961 sigmaf 962 sigma 963 tau 964 upsilon 965 phi 966 chi 967 psi 968
omega 969 thetasym 977 upsih 978 piv 982 ensp 8194 emsp 8195 thinsp 8201 zwnj 8204 zwj 8205 lrm 8206
rlm 8207 dash 8208 hyphen 8208 ndash 8211 mdash 8212 horbar 8213 lsquo 8216 rsquo 8217 sbquo 8218 ldquo 8220
rdquo 8221 bdquo 8222 dagger 8224 Dagger 8225 bull 8226 hellip 8230 permil 8240 prime 8242 Prime 8243
lsaquo 8249 rsaquo 8250 oline 8254 frasl 8260 euro 8364 image 8465 weierp 8472 real 8476 trade 8482
alefsym 8501 larr 8592 leftarrow 8592 uarr 8593 uparrow 8593 rarr 8594 rightarrow 8594 darr 8595
downarrow 8595 harr 8596 leftrightarrow 8596 varr 8597 nwarr 8598 nearr 8599 searr 8600 swarr 8601 map 8614
crarr 8629 Leftarrow 8656 lArr 8656 uArr 8657 Rightarrow 8658 rArr 8658 dArr 8659 hArr 8660 forall 8704
part 8706 exist 8707 empty 8709 nabla 8711 isin 8712 notin 8713 ni 8715 prod 8719 sum 8721 minus 8722
lowast 8727 radic 8730 prop 8733 infin 8734 ang 8736 and 8743 or 8744 cap 8745 cup 8746 int 8747 there4 8756
sim 8764 cong 8773 approx 8776 asymp 8776 ne 8800 equiv 8801 le 8804 leq 8804 ge 8805 geq 8805 sub 8834
sup 8835 nsub 8836 sube 8838 supe 8839 oplus 8853 otimes 8855 perp 8869 sdot 8901 lceil 8968 rceil 8969
lfloor 8970 rfloor 8971 lang 9001 rang 9002 block 9608 squ 9633 loz 9674 starf 9733 star 9734 phone 9742
female 9792 male 9794 spades 9824 clubs 9827 hearts 9829 diams 9830 sung 9834 flat 9837 natural 9838
sharp 9839 check 10003 checkmark 10003 cross 10007"

# Characters outside of ASCII that are punctuation or symbols (Unicode 15.1): how far a
# range is from the end of the one before it, and its length less one.
const __MD_PUNCTS "
161 8 2 1 2 3 3 0 2 2 3 0 4 0 24 0 32 0 459 3 13 13 6 6 2 0 2 16 118 0 9 0 6 1 2 0 111 0 140 0 216 5 42 6 47
0 2 0 3 0 3 0 45 1 18 9 12 0 2 2 75 3 103 0 10 0 11 0 20 1 2 13 233 3 5 1 49 14 32 0 42 0 220 1 11 0 130 1 7
1 2 0 121 0 122 1 127 0 131 7 125 0 8 0 5 0 203 0 42 0 123 0 75 0 16 0 11 1 166 22 3 5 21 0 2 0 2 0 2 3 72 0
57 7 2 19 112 5 79 1 92 0 613 8 40 9 103 0 621 1 45 1 79 2 72 1 158 2 2 3 37 10 310 5 153 33 31 1 129 6 2 5
173 16 10 10 126 3 60 4 63 1 65 7 12 0 746 0 2 2 12 2 14 2 14 2 14 1 18 23 9 46 28 4 12 4 18 32 64 1 2 3 2 1
11 0 2 2 6 5 2 0 2 0 2 0 5 0 12 1 5 4 6 3 2 0 59 704 82 77 23 629 31 1131 230 5 15 3 2 1 113 0 144 46 2 463
2 3 4 24 16 0 6 1 6 2 92 1 4 0 91 0 149 1 5 9 33 47 17 30 12 29 9 0 16 31 11 38 16 319 6593 63 22161 54 56 1
270 2 100 0 11 0 116 36 10 1 104 1 158 3 11 3 59 3 87 1 41 2 2 0 50 1 48 0 98 12 17 1 125 3 24 2 101 1 17 1
106 0 15 1 128 0 20286 0 137 16 380 17 128 0 45 3 17 9 23 59 150 14 11 6 27 5 27 10 123 14 14 1 259 2 53 8
58 16 3 112 419 0 49 0 415 0 744 0 32 1 167 0 32 0 273 8 39 0 73 0 40 6 67 6 90 3 785 0 168 4 45 3 190 6 110
1 2 3 127 3 49 1 80 3 5 0 14 0 2 2 89 5 108 0 418 4 11 3 105 0 251 22 106 2 29 12 77 0 131 3 252 0 265 2 156
0 93 7 84 2 2 4 94 9 312 4 43 1 646 1 75 12 134 42 1137 4 2941 1 14972 1 134 0 66 8 5 1 850 3 328 0 19642 0
3 0 4785 532 6 2 23 1 8 29 5 147 4 0 187 86 875 0 26 0 32 0 26 0 32 0 26 0 32 0 26 0 32 0 26 0 61 511 56 3
51 7 2 13 2 6 1732 0 432 0 1631 1 845 0 4 0 126 0 450 517 24 2749"

[*, m:__Md | name:str] -> [* | cp:int]
word __md_named_char
    let m:__Md name:str in
        name match ["amp"] => '&' ["lt"] => '<' ["gt"] => '>' ["quot"] => '"' [_] => 0 end
        dup if ret end drop
        m.chars@ not if
            1 m.chars!
            __MD_NAMED let rest:str in
                while rest.len 1 > do
                    rest.ptr 1 + rest.len 1 - ' ' str_cut drop let key:str more:str in
                        more '\n' index_of_byte more ' ' index_of_byte let line blank in
                            blank 0 < or-if line 0 >= line blank < and end if line else blank end
                            dup 0 < if drop more.len end
                            let n in
                                m 'c' key more.ptr n parse_int drop __md_name drop
                                more.ptr n + more.len n - rest!
                            end
                        end
                    end
                end
            end
        end
        m 'c' name __md_named let e in e if e.value@ else 0 end end
    end
end

# The character reference at p (a &) as text, and where it ends; "" and 0 for none.
[*, m:__Md, p:ptr | e:ptr] -> [*, s:str | q:ptr]
word __md_entity
    let m:__Md p e in
        p 1 + 0 let q cp in
            q e < and-if q u8@ '#' == end if
                1 q+!
                10 7 let base most in
                    q e < and-if q u8@ is? ['x' | 'X'] end if 1 q+! 16 base! 6 most! end
                    0 let n in
                        while q e < do
                            q u8@ base digit_value let d in
                                d 0 < if break end
                                n most == if "" 0 ret end
                                cp base * d + cp! 1 n+! 1 q+!
                            end
                        end
                        n 0 == or-if q e == end or-if q u8@ ';' != end if "" 0 ret end
                        cp 0 == if 0xfffd cp! end
                    end
                end
            else
                while q e < and-if q u8@ is_alnum? end and-if q p - 33 < end do 1 q+! end
                q e == or-if q u8@ ';' != end if "" 0 ret end
                m p 1 + q p - 1 - __md_named_char cp!
                cp 0 == if "" 0 ret end
            end
            m 8 __md_brief let to in to to cp utf8_encode q 1 + end
        end
    end
end

# The text without its \ before punctuation (escapes?) and with its character references read.
[*, m:__Md, s:str | escapes?:bool] -> [* | s:str]
word __md_read
    let m:__Md s:str escapes in
        s '&' index_of_byte 0 < s '\\' index_of_byte 0 < escapes not or and if s ret end
        # (no reference is shorter than what it stands for)
        s.ptr s.ptr s.len + m s.len 1 + __md_brief dup let p e to q in
            while p e < do
                p u8@ let c in
                    c '&' == if
                        m p e __md_entity let r:str after in
                            after if q r memcpy + q! after p! continue end
                        end
                    elif c '\\' == escapes and and-if p 1 + e < end and-if p 1 + u8@ __md_punct? end if
                        1 p+! p u8@ c!
                    end
                    q c u8! 1 q+! 1 p+!
                end
            end
            to q to -
        end
    end
end

# ---------------------------------------------------------------------------
#  Links and tags as they are written
#
#  These words read at p, up to e, and give the place after what they read, or 0.
# ---------------------------------------------------------------------------

# [label]: of 999 characters at most, no [ or ] in it.
[*, p:ptr | e:ptr] -> [* | q:ptr]
word __md_label
    let p e in
        p e < and-if p u8@ '[' == end not if 0 ret end
        p 1001 + e min e!
        p 1 + let q in
            while q e < do
                q u8@ let c in
                    c '\\' == and-if q 1 + e < end if 1 q+!
                    elif c '[' == if 0 ret
                    elif c ']' == if q 1 + ret end
                end
                1 q+!
            end
        end
        0
    end
end

# Whether more than blanks is in a [label].
[* | label:str] -> [* | bool]
word __md_label?
    let s:str in s.len 2 > and-if s.ptr 1 + s.ptr s.len + 1 - __md_skip_blanks s.ptr s.len + 1 - < end end
end

# A link's address: <...>, or characters with their ( ) in pairs.
[*, m:__Md, p:ptr | e:ptr] -> [*, to:str | q:ptr]
word __md_address
    0 let m:__Md p e open in
        p e < and-if p u8@ '<' == end if
            p 1 + let q in
                while q e < do
                    q u8@ let c in
                        c '>' == if p 1 + q over - q 1 + ret end
                        c '\n' == c '<' == or if break end
                        c '\\' == and-if q 1 + e < end if 1 q+! end
                    end
                    1 q+!
                end
                q m.far!
            end
            "" 0 ret
        end
        p let q in
            while q e < do
                q u8@ let c in
                    c 33 < c 127 == or if break end
                    c '(' == if
                        1 open+!
                        open 32 > if q m.far! "" 0 ret end
                    elif c ')' == if
                        open 0 == if break end
                        1 open-!
                    elif c '\\' == and-if q 1 + e < and-if q 1 + u8@ __md_punct? end end if 1 q+! end
                end
                1 q+!
            end
            open if q m.far! "" 0 ret end
            p q p - q
        end
    end
end

# A title: "...", '...' or (...).
[*, m:__Md, p:ptr | e:ptr] -> [*, title:str | q:ptr]
word __md_title
    let m:__Md p e in
        p e < not if "" 0 ret end
        p u8@ dup match ['"'] => ['\''] => ['('] => drop ')' [_] => drop 0 end
        let close in
            close 0 == if "" 0 ret end
            p 1 + let q in
                while q e < do
                    q u8@ let c in
                        c close == if p 1 + q over - q 1 + ret end
                        c '(' == close ')' == and if break end
                        c '\\' == if 1 q+! end
                    end
                    1 q+!
                end
                q e min m.far!
            end
        end
        "" 0
    end
end

# An attribute of a tag: q is 0 when none is there or it is not a right one.
[*, m:__Md, p:ptr | e:ptr] -> [*, name:str, value:str | q:ptr]
word __md_attribute
    let m:__Md p e in
        p e < and-if p u8@ is? ['a'..'z' | 'A'..'Z' | '_' | ':'] end not if "" "" 0 ret end
        p let q in
            while q e < and-if q u8@ is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '_' | '.' | ':' | '-'] end do 1 q+! end
            p q p -
            q e __md_skip_blanks let v in
                v e < and-if v u8@ '=' == end not if "" q ret end
                v 1 + e __md_skip_blanks v!
                v e < not if "" 0 ret end
                v u8@ let c in
                    c '"' == c '\'' == or if
                        m v 1 + e c __md_find let z in
                            z 0 == if "" 0 else v 1 + z over - z 1 + end ret
                        end
                    end
                end
                v let z in
                    while z e < and-if z u8@ is? [' ' | '\t' | '\n' | '"' | '\'' | '=' | '<' | '>' | '`'] not end do 1 z+! end
                    v z v - z v == if 0 else z end
                end
            end
        end
    end
end

# The letters and digits a tag's name is made of, from p.
[*, p:ptr | e:ptr] -> [* | q:ptr]
word __md_tag_name
    let p e in
        p e < and-if p u8@ is_alpha? end if
            while p e < and-if p u8@ is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '-'] end do 1 p+! end
        end
        p
    end
end

# A tag's name in small letters; "" when it is longer than any that is known.
[*, m:__Md | name:str] -> [* | low:str]
word __md_small
    let m:__Md name:str in
        name.len 10 > if "" ret end
        m name __md_keep to_lower!
    end
end

# The tags that begin an HTML block which goes on to an empty line, in a paragraph too.
[* | name:str] -> [* | bool]
word __md_html_block?
    is? ["address" | "article" | "aside" | "base" | "basefont" | "blockquote" | "body" | "caption" | "center"
    | "col" | "colgroup" | "dd" | "details" | "dialog" | "dir" | "div" | "dl" | "dt" | "fieldset"
    | "figcaption" | "figure" | "footer" | "form" | "frame" | "frameset" | "h1" | "h2" | "h3" | "h4"
    | "h5" | "h6" | "head" | "header" | "hr" | "html" | "iframe" | "legend" | "li" | "link" | "main"
    | "menu" | "menuitem" | "nav" | "noframes" | "ol" | "optgroup" | "option" | "p" | "param"
    | "search" | "section" | "summary" | "table" | "tbody" | "td" | "tfoot" | "th" | "thead" | "title"
    | "tr" | "track" | "ul"]
end

# The [^name] of a footnote.
[*, p:ptr | e:ptr] -> [* | q:ptr]
word __md_note_label
    let p e in
        p 2 + let q in
            p 1000 + e min e!
            while q e < do
                q u8@ let c in
                    c ']' == if q p 2 + == if 0 else q 1 + end ret end
                    c __md_blank? c '[' == or if break end
                end
                1 q+!
            end
        end
        0
    end
end

# <name ...>, </name>, a comment, <?...?>, <!...>: the place after it, or 0.
[*, m:__Md, p:ptr | e:ptr] -> [* | q:ptr]
word __md_tag_end
    let m:__Md p e in
        p 2 + e >= if 0 ret end
        p 1 + u8@ let c in
            c '!' == if
                p e p - "<!--" starts_with? if
                    p 4 + e p - 4 - ">" starts_with? if p 5 + ret end
                    p 4 + e p - 4 - "->" starts_with? if p 6 + ret end
                    m p 4 + e "-->" __md_find_text ret
                end
                p e p - "<![CDATA[" starts_with? if m p 9 + e "]]>" __md_find_text ret end
                p 2 + u8@ is_alpha? if
                    m p 2 + e '>' __md_find dup if 1 + end ret
                end
                0 ret
            end
            c '?' == if m p 2 + e "?>" __md_find_text ret end
            c '/' == let closes in
                p 1 + closes + let name in
                    name e __md_tag_name let q in
                        q name == if 0 ret end
                        closes not if
                            begin
                                q e __md_skip_blanks let a in
                                    a q == if break end
                                    m a e __md_attribute let z in 2drop 2drop
                                        z 0 == if
                                            # (none, or a wrong one: what follows says it)
                                            a q! break
                                        end
                                        z q!
                                    end
                                end
                            again
                        end
                        q e __md_skip_blanks q!
                        q e < and-if q u8@ '/' == closes not and end if 1 q+! end
                        q e < and-if q u8@ '>' == end if q 1 + else q m.far@ max m.far! 0 end
                    end
                end
            end
        end
    end
end

# The same, paid for.
[*, m:__Md, p:ptr | e:ptr] -> [* | q:ptr]
word __md_tag
    let m:__Md p e in
        m.fuel@ 0 < if 0 ret end
        p m.far!
        m p m p e __md_tag_end __md_paid
    end
end

# ---------------------------------------------------------------------------
#  Blocks: the line
# ---------------------------------------------------------------------------

# The line's byte at i, 0 at its end.
[*, m:__Md | i:int] -> [* | c:int]
word __md_at let m:__Md i in i m.n@ < if m.line@ i + u8@ else 0 end end end

# Finds the next character that is no blank.
[* | m:__Md] -> [*]
word __md_look
    let m:__Md in
        m.at@ m.ns@ > if
            m.at@ m.col@ let i col in
                while i m.n@ < do
                    m.line@ i + u8@ let c in
                        c ' ' == if 1 col+! elif c '\t' == if 4 col 4 % - col+! else break end
                    end
                    1 i+!
                end
                i m.ns! col m.nscol!
            end
        end
        m.nscol@ m.col@ - m.indent!
        m.ns@ m.n@ >= m.blank!
    end
end

# Goes to what __md_look found.
[* | m:__Md] -> [*]
word __md_to_ns let m:__Md in m.ns@ m.at! m.nscol@ m.col! 0 m.split! end end

# Goes on by so many characters that are no tabs.
[*, m:__Md | n:int] -> [*]
word __md_skip let m:__Md n in n m.at+! n m.col+! 0 m.split! end end

# Goes on by so many columns.
[*, m:__Md | n:int] -> [*]
word __md_skip_cols
    let m:__Md n in
        while n 0 > and-if m.at@ m.n@ < end do
            m m.at@ __md_at '\t' == if
                4 m.col@ 4 % - let wide in
                    wide n > m.split!
                    wide n min let k in k m.col+! k n-! end
                    m.split@ not if 1 m.at+! end
                end
            else m 1 __md_skip 1 n-! end
        end
    end
end

[*, m:__Md | i:int] -> [* | bool]
word __md_gap_at? __md_at is? [' ' | '\t'] end

# The rest of the line, from i.
[*, m:__Md | i:int] -> [* | s:str]
word __md_rest let m:__Md i in m.line@ i + m.n@ i - 0 max end end

# ---------------------------------------------------------------------------
#  Blocks: the tree
# ---------------------------------------------------------------------------

[* | k:__Block] -> [* | bool]
word __md_holds_blocks? is? [__Block.doc | __Block.quote | __Block.item | __Block.foot] end

# The node's text.
[*, m:__Md | b:__Node] -> [* | s:str]
word __md_of let m:__Md b:__Node in m.text@ strbuf_data b.from@ + b.len@ end end

# Reads the definition [label]: address "title" at p: the place after it, or 0.
[*, m:__Md, p:ptr | e:ptr] -> [* | q:ptr]
word __md_definition
    let m:__Md p e in
        p e __md_label let q in
            q 0 == or-if q e >= end or-if q u8@ ':' != end if 0 ret end
            p q p - __md_label? not if 0 ret end
            m q 1 + e __md_skip_gap e __md_address let to:str z in
                z 0 == or-if z q 1 + e __md_skip_gap == end if 0 ret end
                "" let title:str in
                    # (a title that is none, or has more after it: then it is no part of this)
                    z let line_end in
                        while line_end e < and-if line_end u8@ is? [' ' | '\t'] end do 1 line_end+! end
                        line_end e < and-if line_end u8@ '\n' != end if 0 line_end! end
                        z e __md_skip_gap let t in
                            t z > if
                                m t e __md_title let s:str after in
                                    after if
                                        while after e < and-if after u8@ is? [' ' | '\t'] end do 1 after+! end
                                        after e == or-if after u8@ '\n' == end if s title! after line_end! end
                                    end
                                end
                            end
                        end
                        line_end 0 == if 0 ret end
                        m p 1 + q p - 2 - __md_label_name let name:str in
                            m 'l' name __md_named not if
                                m __Link.size __md_new as __Link let link:__Link in
                                    m m to 1 __md_read trim __md_keep link.to!
                                    m m title 1 __md_read __md_keep link.title!
                                    m 'l' name link as int __md_name drop
                                end
                            end
                        end
                        line_end e < if line_end 1 + else e end
                    end
                end
            end
        end
    end
end

# Takes the definitions at the start of a paragraph out of it.
[*, m:__Md | b:__Node] -> [*]
word __md_definitions
    let m:__Md b:__Node in
        begin
            m b __md_of let s:str in
                s.len 0 == or-if s.ptr u8@ '[' != end or-if m.fuel@ 0 < end if break end
                s.ptr m.far!
                m s.ptr m s.ptr s.ptr s.len + __md_definition __md_paid let q in
                    q 0 == if break end
                    q s.ptr - b.from+! q s.ptr - b.len-!
                end
            end
        again
    end
end

# The code without the empty lines at its end.
[*, m:__Md | b:__Node] -> [*]
word __md_trim_code
    let m:__Md b:__Node in
        m b __md_of let s:str in
            s.len s.len let n keep in
                while n 0 > do
                    s.ptr n + 1 - u8@ let c in
                        c '\n' == if n keep! elif c ' ' != c '\t' != and if break end
                    end
                    1 n-!
                end
                # (the last line's end stays)
                keep b.len!
                0 while n s.len < do s.ptr n + u8@ '\n' == + 1 n+! end
                1 - 0 max b.until-!
            end
        end
    end
end

# Whether an empty line is between the block and the next one.
[* | b:__Node] -> [* | bool]
word __md_apart? let b:__Node in b.next@ and-if b.next@ __Node.line@ b.until@ 1 + > end end end

[* | list:__Node] -> [* | bool]
word __md_tight?
    let list:__Node in
        list.first@ let item:__Node in
            while item do
                item __md_apart? if 0 ret end
                item.first@ let b:__Node in
                    while b do b __md_apart? if 0 ret end b.next@ b! end
                end
                item.next@ item!
            end
        end
        1
    end
end

# Ends the innermost open block, whose last line is that one.
[*, m:__Md | line:int] -> [*]
word __md_close
    over __Md.tip@ let m:__Md line b:__Node in
        0 b.open!
        line b.until!
        b.kind@ match
            [__Block.para] =>
                m.text@ strbuf_len b.from@ - b.len!
                m b __md_definitions
                m b __md_of trim nip 0 == if __Block.none b.kind! end
            [__Block.code] =>
                m.text@ strbuf_len b.from@ - b.len!
                b.tight@ not if m b __md_trim_code end
            [__Block.html | __Block.table] => m.text@ strbuf_len b.from@ - b.len!
            [__Block.item | __Block.foot] =>
                b.last@ if b.last@ __Node.until@ else b.line@ end b.until!
                1 m.depth-!
            [__Block.quote] => 1 m.depth-!
            [__Block.list] =>
                b.last@ __Node.until@ b.until!
                b __md_tight? b.tight!
            [_] =>
        end
        b.up@ m.tip!
    end
end

# A new block in the innermost open one that can hold it.
[*, m:__Md | kind:__Block] -> [* | b:__Node]
word __md_add
    let m:__Md kind in
        while m.tip@ __Node.kind@ let k in
            kind __Block.item == if k __Block.list == else k __md_holds_blocks? end
        end not do m m.no@ 1 - __md_close end
        m __Node.size __md_new as __Node m.tip@ let b:__Node up:__Node in
            kind b.kind! up b.up! 1 b.open! m.no@ b.line! m.no@ b.until!
            m.text@ strbuf_len b.from!
            up.last@ if up.last@ b __Node.next! else b up.first! end
            b up.last! b m.tip!
            b
        end
    end
end

# Ends the blocks that do not go on in this line.
[* | m:__Md] -> [*]
word __md_close_old
    let m:__Md in
        m.same@ if ret end
        while m.old@ m.kept@ != do
            m.old@ __Node.up@ m.old!
            m m.no@ 1 - __md_close
        end
        1 m.same!
    end
end

# A new block that starts in this line.
[*, m:__Md | kind:__Block] -> [* | b:__Node]
word __md_start let m:__Md kind in m __md_close_old m kind __md_add end end

# The rest of the line, as a line of the innermost block's text.
[* | m:__Md] -> [*]
word __md_add_line
    let m:__Md in
        m.text@ strbuf_len m.last!
        m.split@ if
            1 m.at+!
            4 m.col@ 4 % - for m.text@ ' ' strbuf_append_char drop end
        end
        m.text@ m m.at@ __md_rest strbuf_append '\n' strbuf_append_char drop
    end
end

# ---------------------------------------------------------------------------
#  Blocks: how they begin
#
#  These words look at what __md_look found, and give what they made of it.
# ---------------------------------------------------------------------------

const __MD_NOTHING 0
const __MD_HOLDER 1         # a block that others can begin in, in the same line
const __MD_LEAF 2           # one that takes the rest of the line
const __MD_DONE 3           # nothing of the line is left

[* | m:__Md] -> [* | r:int]
word __md_try_quote
    let m:__Md in
        m.depth@ __MD_DEEP >= if __MD_NOTHING ret end
        m __md_to_ns m 1 __md_skip
        m m.at@ __md_gap_at? if m 1 __md_skip_cols end
        m __Block.quote __md_start drop
        1 m.depth+!
        __MD_HOLDER
    end
end

[* | m:__Md] -> [* | r:int]
word __md_try_heading
    let m:__Md in
        m m.ns@ __md_rest 0 let s:str level in
            while level s.len < and-if s.ptr level + u8@ '#' == end do 1 level+! end
            level 6 > or-if level s.len < and-if s.ptr level + u8@ __md_blank? not end end if __MD_NOTHING ret end
            s.ptr level + s.len level - trim s!
            # (the #s that end it, after a blank)
            s.len let n in
                while n 0 > and-if s.ptr n + 1 - u8@ '#' == end do 1 n-! end
                n 0 == or-if s.ptr n + 1 - u8@ __md_blank? end if s.ptr n rtrim s! end
            end
            m __Block.heading __md_start let b:__Node in
                level b.level! s.len b.len!
                m.text@ s strbuf_append drop
            end
        end
        __MD_DONE
    end
end

# The number of times the character at the start of s stands there.
[* | s:str] -> [* | n:int]
word __md_run_len
    1 let s:str n in
        while n s.len < and-if s.ptr n + u8@ s.ptr u8@ == end do 1 n+! end
        n
    end
end

[* | m:__Md] -> [* | r:int]
word __md_try_fence
    let m:__Md in
        m m.ns@ __md_rest dup if 2dup __md_run_len else 0 end let s:str n in
            n 3 < if __MD_NOTHING ret end
            s.ptr n + s.len n - let info:str in
                s.ptr u8@ '`' == and-if info '`' index_of_byte 0 >= end if __MD_NOTHING ret end
                info trim info!
                m __Block.code __md_start let b:__Node in
                    1 b.tight! s.ptr u8@ b.mark! n b.pad! m.indent@ b.number!
                    m.text@ strbuf_len b.info! info.len b.infos!
                    m.text@ info strbuf_append strbuf_len b.from!
                end
            end
        end
        __MD_DONE
    end
end

# The kind of HTML block (as CommonMark numbers them) that the line begins, or 0.
[*, m:__Md | s:str] -> [* | kind:int]
word __md_html_kind
    let m:__Md s:str in
        s "<!--" starts_with? if 2 ret end
        s "<?" starts_with? if 3 ret end
        s "<![CDATA[" starts_with? if 5 ret end
        s "<!" starts_with? if s.len 3 >= and-if s.ptr 2 + u8@ is_alpha? end if 4 else 0 end ret end
        s.ptr s.len + s "</" starts_with? let e closes in
            s.ptr 1 + closes + let name in
                name e __md_tag_name let q in
                    q name == if 0 ret end
                    m name q name - __md_small let low:str in
                        q e == or-if q u8@ __md_blank? end or-if q u8@ '>' == end let ends in
                            ends closes not and and-if low is? ["script" | "pre" | "style" | "textarea"] end if 1 ret end
                            ends or-if q e q - "/>" starts_with? end and-if low __md_html_block? end if 6 ret end
                        end
                    end
                    m s.ptr e __md_tag let z in
                        z and-if z e __md_skip_blanks e == end if 7 else 0 end
                    end
                end
            end
        end
    end
end

# Whether the HTML block ends in the line.
[* | m:__Md] -> [* | bool]
word __md_html_ends?
    let m:__Md in
        m m.at@ __md_rest let s:str in
            m.tip@ __Node.level@ match
                [1] => s "</script>" contains_ci? s "</pre>" contains_ci? or s "</style>" contains_ci? or s "</textarea>" contains_ci? or
                [2] => s "-->" contains?
                [3] => s "?>" contains?
                [4] => s ">" contains?
                [5] => s "]]>" contains?
                [_] => 0
            end
        end
    end
end

[* | m:__Md] -> [* | r:int]
word __md_try_html
    let m:__Md in
        m m m.ns@ __md_rest __md_html_kind let kind in
            kind 0 == if __MD_NOTHING ret end
            kind 7 == if
                # (not in a paragraph)
                m.box@ __Node.kind@ __Block.para ==
                or-if m.same@ not m.blank@ not and m.tip@ __Node.kind@ __Block.para == and end if __MD_NOTHING ret end
            end
            m __Block.html __md_start let b:__Node in kind b.level! end
        end
        __MD_LEAF
    end
end

# A line of = or - under a paragraph.
[* | m:__Md] -> [* | r:int]
word __md_try_underline
    let m:__Md in
        m m.ns@ __md_rest rtrim let s:str in
            s.len 0 == or-if s __md_run_len s.len != end if __MD_NOTHING ret end
            m.box@ let b:__Node in
                m __md_close_old
                m.text@ strbuf_len b.from@ - b.len!
                m b __md_definitions
                m b __md_of trim nip 0 == if __MD_NOTHING ret end
                __Block.heading b.kind!
                s.ptr u8@ '=' == if 1 else 2 end b.level!
            end
        end
        __MD_DONE
    end
end

# *** or --- or ___, with blanks or without.
[* | m:__Md] -> [* | r:int]
word __md_try_rule
    let m:__Md in
        # (where a character stopped the last look, it stops the next one too)
        m.ns@ m.ruled@ < if __MD_NOTHING ret end
        m m.ns@ __md_at m.ns@ 0 let c i n in
            while i m.n@ < do
                m i __md_at let x in
                    x c == if 1 n+! elif x ' ' != x '\t' != and if break end
                end
                1 i+!
            end
            i m.n@ < n 3 < or if i m.ruled! __MD_NOTHING ret end
        end
        m __Block.rule __md_start drop
        __MD_DONE
    end
end

[* | m:__Md] -> [* | r:int]
word __md_try_item
    let m:__Md in
        m.indent@ 4 >= or-if m.depth@ __MD_DEEP >= end if __MD_NOTHING ret end
        m m.ns@ __md_at 0 1 let mark number wide in
            mark is? ['*' | '+' | '-'] not if
                m.ns@ let i in
                    begin
                        m i __md_at let c in
                            c is_digit? not if break end
                            number 10 * c '0' - + number!
                        end
                        1 i+!
                        i m.ns@ - 9 > if __MD_NOTHING ret end
                    again
                    m i __md_at mark!
                    i m.ns@ == mark '.' != mark ')' != and or if __MD_NOTHING ret end
                    i m.ns@ - 1 + wide!
                end
            end
            m.ns@ wide + m.n@ < and-if m m.ns@ wide + __md_gap_at? not end if __MD_NOTHING ret end
            m.box@ __Node.kind@ __Block.para == if
                # (only one that has text, and begins with 1, can come right after a paragraph)
                wide 1 > number 1 != and if __MD_NOTHING ret end
                m m.ns@ wide + __md_rest trim nip 0 == if __MD_NOTHING ret end
            end
            m.indent@ let indent in
                m __md_to_ns m wide __md_skip
                m.at@ m.col@ let at col in
                    m 1 __md_skip_cols
                    while m.col@ col - 5 < and-if m m.at@ __md_gap_at? end do m 1 __md_skip_cols end
                    m.col@ col - let gap in
                        gap 5 >= gap 1 < or m.at@ m.n@ >= or if
                            at m.at! col m.col! 0 m.split!
                            m m.at@ __md_gap_at? if m 1 __md_skip_cols end
                            1 gap!
                        end
                        m __md_close_old
                        m.tip@ let up:__Node in
                            up.kind@ __Block.list != or-if up.mark@ mark != end if
                                m __Block.list __md_add let list:__Node in mark list.mark! number list.number! wide 1 > list.level! end
                            end
                        end
                        m __Block.item __md_add let item:__Node in indent wide + gap + item.pad! end
                        1 m.depth+!
                    end
                end
            end
        end
        __MD_HOLDER
    end
end

# [^name]: starts a footnote.
[* | m:__Md] -> [* | r:int]
word __md_try_foot
    let m:__Md in
        m m.ns@ __md_rest let s:str in
            s "[^" starts_with? not m.depth@ __MD_DEEP >= or if __MD_NOTHING ret end
            s.ptr s.ptr s.len + __md_note_label let q in
                q 0 == or-if q s.ptr s.len + >= end or-if q u8@ ':' != end if __MD_NOTHING ret end
                m __md_to_ns m q s.ptr - 1 + __md_skip
                m __Block.foot __md_start let b:__Node in
                    1 m.depth+!
                    m s.ptr 2 + q s.ptr - 3 - __md_label_name let name:str in
                        m 'n' name __md_named not if
                            m __Note.size __md_new as __Note let note:__Note in
                                b note.node!
                                m 'n' name note as int __md_name drop
                            end
                        end
                    end
                end
            end
        end
        __MD_HOLDER
    end
end

[* | m:__Md] -> [* | r:int]
word __md_try_indented
    let m:__Md in
        m.blank@ m.tip@ __Node.kind@ __Block.para == or if __MD_NOTHING ret end
        m 4 __md_skip_cols
        m __Block.code __md_start drop
        __MD_LEAF
    end
end

# ---- Tables

# The next cell of a table's row, without the blanks around it, and the place after its |;
# q is 0 after the last one.
[*, p:ptr | e:ptr] -> [*, cell:str | q:ptr]
word __md_cell
    let p e in
        p e >= if "" 0 ret end
        p let q in
            while q e < do
                q u8@ let c in
                    c '|' == if break end
                    c '\\' == if 1 q+! end
                end
                1 q+!
            end
            q e min q!
            p q p - trim q 1 +
        end
    end
end

# A row's text without its outer blanks and its first |.
[* | row:str] -> [*, p:ptr | e:ptr]
word __md_row
    trim let s:str in
        s.ptr s.ptr s.len + let p e in
            p e < and-if p u8@ '|' == end if 1 p+! end
            p e
        end
    end
end

[* | row:str] -> [* | n:int]
word __md_cells
    __md_row 0 let p e n in
        begin
            p e __md_cell p! 2drop
            p 0 == if break end
            1 n+!
        again
        n
    end
end

# How a table's column stands by its cell in the second line: l, r, c or - for not said; 0
# when that is no such cell.
[* | cell:str] -> [* | align:int]
word __md_align
    let s:str in
        s ":" starts_with? s ":" ends_with? let left right in
            left if s.ptr 1 + s.len 1 - s! end
            s.len 0 > right and if s.ptr s.len 1 - s! end
            s.len 0 == or-if s.ptr u8@ '-' != end or-if s __md_run_len s.len != end if 0 ret end
            left right and if 'c' elif left if 'l' elif right if 'r' else '-' end
        end
    end
end

# The second line of a table, under a paragraph's last line.
[* | m:__Md] -> [* | r:int]
word __md_try_table
    let m:__Md in
        m m.ns@ __md_rest let s:str in
            s.len 0 == or-if s.ptr u8@ is? ['|' | '-' | ':'] not end if __MD_NOTHING ret end
            # (the line above was a link's definition)
            m.box@ __Node.from@ m.last@ > if __MD_NOTHING ret end
            # (the row above, and a letter for each column of this line)
            m.text@ strbuf_str let all:str in
                all.ptr m.last@ + all.len m.last@ - let head:str in
                    m.plain@ strbuf_reset head strbuf_append drop
                    s __md_row let p e in
                        begin
                            p e __md_cell p! let cell:str in
                                p 0 == if break end
                                cell __md_align let a in
                                    a 0 == if __MD_NOTHING ret end
                                    m.plain@ a strbuf_append_char drop
                                end
                            end
                        again
                    end
                    head __md_cells m.plain@ strbuf_len head.len - != if __MD_NOTHING ret end
                end
            end
            # (what is before that row stays a paragraph)
            m.text@ m.last@ strbuf_truncate drop
            m.box@ let b:__Node in
                b.from@ m.last@ == if __Block.table b.kind! else m __Block.table __md_start b! end
                m.no@ 1 - b.line!
            end
            m.text@ m.plain@ strbuf_str strbuf_append '\n' strbuf_append_char drop
        end
        __MD_DONE
    end
end

# ---------------------------------------------------------------------------
#  Blocks: a line
# ---------------------------------------------------------------------------

const __MD_ENDS 0           # the block does not go on in this line
const __MD_GOES_ON 1
const __MD_ENDED 2          # the line was its end

# Whether an open block goes on in the line; what belongs to it is read.
[*, m:__Md | b:__Node] -> [* | r:int]
word __md_goes_on
    let m:__Md b:__Node in
        b.kind@ match
            [__Block.quote] =>
                m.indent@ 4 >= or-if m m.ns@ __md_at '>' != end if __MD_ENDS ret end
                m __md_to_ns m 1 __md_skip
                m m.at@ __md_gap_at? if m 1 __md_skip_cols end
            [__Block.item | __Block.foot] =>
                m.blank@ if
                    b.first@ 0 == if __MD_ENDS ret end
                    m __md_to_ns
                else
                    b.kind@ __Block.foot == if 4 else b.pad@ end let pad in
                        m.indent@ pad < if __MD_ENDS ret end
                        m pad __md_skip_cols
                    end
                end
            [__Block.code] =>
                b.tight@ if
                    m.indent@ 4 < and-if m m.ns@ __md_at b.mark@ == end if
                        m m.ns@ __md_rest rtrim let s:str in
                            s __md_run_len s.len == s.len b.pad@ >= and if
                                m m.no@ __md_close
                                __MD_ENDED ret
                            end
                        end
                    end
                    m b.number@ m.indent@ min __md_skip_cols
                elif m.indent@ 4 >= if m 4 __md_skip_cols
                elif m.blank@ if m __md_to_ns
                else __MD_ENDS ret end
            [__Block.html] => m.blank@ b.level@ 6 >= and if __MD_ENDS ret end
            [__Block.para | __Block.table] => m.blank@ if __MD_ENDS ret end
            [__Block.heading | __Block.rule] => __MD_ENDS ret
            [_] =>
        end
        __MD_GOES_ON
    end
end

# Tries what can begin at the next character.
[* | m:__Md] -> [* | r:int]
word __md_try
    let m:__Md in
        m.indent@ 4 >= if m __md_try_indented ret end
        m m.ns@ __md_at let c in
            m.box@ __Node.kind@ __Block.para == let para in
                c match
                    ['>'] => m __md_try_quote
                    ['#'] => m __md_try_heading
                    ['`' | '~'] => m __md_try_fence
                    ['<'] => m __md_try_html
                    ['='] => para if m __md_try_underline else __MD_NOTHING end
                    ['*' | '_' | '+' | '0'..'9' | '-'] =>
                        c '-' == para and if m __md_try_underline else __MD_NOTHING end
                        dup 0 == if drop c is? ['*' | '_' | '-'] if m __md_try_rule else __MD_NOTHING end end
                        dup 0 == if drop c '_' != if m __md_try_item else __MD_NOTHING end end
                    ['['] => m __md_try_foot
                    [_] => __MD_NOTHING
                end
                dup 0 == para and if drop m __md_try_table end
            end
        end
    end
end

# Whether the line is the next one of a paragraph, or of the code between two fences, that is in
# no other block, and begins with what says nothing else: most lines of most texts.
[*, m:__Md, a:ptr | n:int] -> [* | bool]
word __md_plain_line?
    let m:__Md a n in
        m.tip@ let tip:__Node in
            tip.up@ m.doc@ != n 0 == or if 0 ret end
            a u8@ let c in
                tip.kind@ __Block.para == if
                    c is? ['!'..'"' | '$'..')' | ',' | '.'..'/' | ';' | '?'..'Z' | '\\'..'^' | 'a'..'{' | '}'] c 127 > or ret
                end
                tip.kind@ __Block.code == tip.number@ 0 == and and-if tip.tight@ end if
                    0 while c __md_blank? do 1 + dup n >= if drop 0 ret end dup a + u8@ c! end drop
                    c tip.mark@ != ret
                end
            end
        end
        0
    end
end

[*, m:__Md, a:ptr | n:int] -> [*]
word __md_line
    let m:__Md a n in
        m a n __md_plain_line? if
            1 m.no+!  0 m.idle!
            m.text@ strbuf_len m.last!
            m.text@ a n strbuf_append '\n' strbuf_append_char drop
            ret
        end
        a m.line! n m.n! 0 m.at! 0 m.col! 0 m.split! -1 m.ns! 0 m.ruled! 1 m.no+!
        m __md_look
        m.idle@ m.blank@ let was empty in
            # (an empty line after an empty one: all quotes and texts have ended, and in a list only
            # code has it, without its blanks)
            m.tip@ let tip:__Node in
                was empty and and-if tip.kind@ __Block.code != or-if tip.up@ m.doc@ != end end if
                    tip.kind@ __Block.code == if m __md_to_ns m __md_add_line end
                    ret
                end
            end
            0 m.idle!
            m.tip@ m.old!
            1 m.same!
            m.doc@ let b:__Node in
                # the blocks that go on
                while b.last@ and-if b.last@ __Node.open@ end do
                    m __md_look
                    m b.last@ __md_goes_on let r in
                        r __MD_ENDED == if ret end
                        r __MD_ENDS == if break end
                    end
                    b.last@ b!
                end
                b m.box! b m.kept!
                b m.old@ == m.same!
                # those that begin
                b.kind@ is? [__Block.code | __Block.html] not if
                    begin
                        m __md_look
                        m __md_try let r in
                            r __MD_NOTHING == if m __md_to_ns break end
                            m.tip@ m.box!
                            r __MD_DONE == if ret end
                            r __MD_LEAF == if break end
                        end
                    again
                end
                m __md_look
                # the text that is left
                m.same@ not m.blank@ not and m.tip@ __Node.kind@ __Block.para == and if
                    m __md_add_line ret
                end
                m __md_close_old
                m.box@ b!
                b.kind@ is? [__Block.para | __Block.code | __Block.html | __Block.table] if
                    m __md_add_line
                    b.kind@ __Block.html == and-if m __md_html_ends? end if m m.no@ __md_close end
                elif m.blank@ not if
                    m __Block.para __md_add drop
                    m __md_add_line
                end
                empty m.tip@ __Node.kind@ is? [__Block.html | __Block.para | __Block.table] not and m.idle!
            end
        end
    end
end

# The text's blocks.
[*, m:__Md | s:str] -> [*]
word __md_blocks
    let m:__Md s:str in
        m __Node.size __md_new as __Node let doc:__Node in
            __Block.doc doc.kind! 1 doc.open! doc m.doc! doc m.tip!
        end
        while s.len 0 > do
            s '\n' str_cut drop s! let line:str in m line __md_line end
        end
        while m.tip@ m.doc@ != do m m.no@ __md_close end
    end
end

# ---------------------------------------------------------------------------
#  Text: its parts
# ---------------------------------------------------------------------------

# A part of size bytes at the end of the list.
[*, m:__Md, part:__Part, a:ptr, n:int | size:int] -> [* | t:__Tok]
word __md_part
    let m:__Md part a n size in
        m size __md_brief as __Tok let t:__Tok in
            0 as __Tok t.next!  part as int t.part! a t.a! n t.n!
            size __Tok.size > if t __Tok.size + size __Tok.size - memzero end
            m.lasttok@ if m.lasttok@ t __Tok.next! else t m.first! end
            t m.lasttok!
            t
        end
    end
end

# The text before p that is no part yet becomes one.
[*, m:__Md | p:ptr] -> [*]
word __md_flush
    let m:__Md p in
        p m.run@ > if m __Part.text m.run@ p m.run@ - __Tok.size __md_part drop end
        p m.run!
    end
end

# A part that starts at p.
[*, m:__Md, p:ptr, part:__Part, a:ptr, n:int | size:int] -> [* | t:__Tok]
word __md_tok
    let m:__Md p part a n size in
        m p __md_flush
        m part a n size __md_part
    end
end

# What a character is for the marks next to it: 1 a blank, 2 punctuation, 0 another.
[*, m:__Md | cp:int] -> [* | class:int]
word __md_class
    let m:__Md cp in
        cp 128 < if
            cp 33 < cp 127 == or if 1 else cp __md_punct? 2 * end ret
        end
        cp is? [0xa0 | 0x1680 | 0x2000..0x200a | 0x2028 | 0x2029 | 0x202f | 0x205f | 0x3000] if 1 ret end
        m.puncts@ 0 == if
            __MD_PUNCTS split_ws let words in
                m words strlist_len cells __md_new m.puncts!
                0 let at in
                    words strlist_len for i in
                        words i strlist_get parse_int drop at+!
                        m.puncts@ i at cell!
                    end
                end
                words strlist_len 2 / m.puncts_n!
                words strlist_free
            end
        end
        # (the last range that starts at cp or before it)
        0 m.puncts_n@ let low high in
            while low high < do
                low high + 2 / let mid in
                    m.puncts@ mid 2 * cell@ cp <= if mid 1 + low! else mid high! end
                end
            end
            low 0 > and-if m.puncts@ low 2 * 1 - cell@ cp >= end if 2 else 0 end
        end
    end
end

# The character before p, and the one at p.
[*, m:__Md | p:ptr] -> [* | class:int]
word __md_class_before
    let m:__Md p in
        p m.start@ <= if 1 ret end
        p 1 - let q in
            while q m.start@ > and-if q u8@ 0xc0 band 0x80 == end do 1 q-! end
            m q p q - utf8_decode drop __md_class
        end
    end
end

[*, m:__Md | p:ptr] -> [* | class:int]
word __md_class_at
    let m:__Md p in p m.stop@ >= if 1 else m p m.stop@ p - utf8_decode drop __md_class end end
end

# ---- Emphasis

# A run of * _ or ~ at p.
[*, m:__Md | p:ptr] -> [* | q:ptr]
word __md_read_run
    dup let m:__Md p q in
        p u8@ let c in
            while q m.stop@ < and-if q u8@ c == end do 1 q+! end
            c '~' == q p - 2 > and if q ret end
            m p __md_class_before m q __md_class_at let before after in
                after 1 != after 2 != before 0 != or and
                before 1 != before 2 != after 0 != or and
                let left right in
                    m p __Part.run p q p - __Run.size __md_tok as __Run let r:__Run in
                        c r.tok.char!
                        c '_' == if
                            left right not before 2 == or and r.tok.opens!
                            right left not after 2 == or and r.tok.closes!
                        else left r.tok.opens! right r.tok.closes! end
                        q p - r.left!
                        r.tok.opens@ r.tok.closes@ or if
                            m.runs@ r.prev!
                            m.runs@ if r m.runs@ swap __Run.follow! end
                            r m.runs!
                        end
                    end
                end
            end
            q m.run!
            q
        end
    end
end

# The run can not be paired any more.
[*, m:__Md | r:__Run] -> [*]
word __md_drop_run
    let m:__Md r:__Run in
        r.prev@ if r.prev@ r.follow@ __Run.follow! end
        r.follow@ if r.follow@ r.prev@ __Run.prev! else r.prev@ m.runs! end
    end
end

# Which of the last failed searches counts for the run that closes.
[* | r:__Run] -> [* | i:int]
word __md_pair_class
    let r:__Run in
        r.tok.char@ match ['*'] => 0 ['_'] => 6 [_] => 12 end
        r.tok.opens@ 3 * + r.tok.n@ 3 % +
    end
end

[*, o:__Run | r:__Run] -> [* | bool]
word __md_pairs?
    let o:__Run r:__Run in
        o.tok.char@ r.tok.char@ != o.tok.opens@ not or if 0 ret end
        r.tok.char@ '~' == if o.tok.n@ r.tok.n@ == ret end
        # (a run that both opens and closes: the lengths are no multiple of 3 together)
        r.tok.opens@ o.tok.closes@ or not if 1 ret end
        r.tok.n@ 3 % 0 == or-if o.tok.n@ r.tok.n@ + 3 % 0 != end
    end
end

# Pairs the runs after the one given (0: all), and forgets them.
[*, m:__Md | low:__Run] -> [*]
word __md_pair
    let m:__Md low:__Run in
        m.runs@ low == if ret end
        m.pairs@ __MD_PAIRS cells memzero
        m.runs@ let r:__Run in
            while r.prev@ low != do r.prev@ r! end
            while r do
                r.tok.closes@ not if r.follow@ r! continue end
                r __md_pair_class r.prev@ let class o:__Run in
                    # (the place in the text says which run comes first)
                    m.pairs@ class cell@ let least in
                        while o low != and-if o.tok.a@ least u>= end and-if o r __md_pairs? not end do o.prev@ o! end
                        o low == or-if o.tok.a@ least u< end if
                            m.pairs@ class r.tok.a@ cell!
                            r r.follow@ r! as __Run let old:__Run in
                                old.tok.opens@ not if m old __md_drop_run end
                            end
                            continue
                        end
                    end
                    # (what is between the two is no pair)
                    r o.follow! o r.prev!
                    r.tok.char@ '~' == if 3 2 else o.left@ 2 >= r.left@ 2 >= and if 2 2 else 1 1 end end
                    let tag used in
                        r.tok.char@ '~' == if r.left@ used! end
                        used o.left-! used r.left-!
                        m __Mark.size __md_brief as __Mark m __Mark.size __md_brief as __Mark let b:__Mark e:__Mark in
                            tag b.tag! o.starts@ b.next! b o.starts!
                            tag e.tag! 0 as __Mark e.next!
                            r.tail@ if r.tail@ e __Mark.next! else e r.ends! end
                            e r.tail!
                        end
                    end
                    o.left@ 0 == if m o __md_drop_run end
                    r.left@ 0 == if r r.follow@ r! as __Run let old:__Run in m old __md_drop_run end end
                end
            end
        end
        low m.runs!
        low if low 0 __Run.follow! end
    end
end

# ---- Code

# A run of ` at p: code up to the next run as long, or text.
[*, m:__Md | p:ptr] -> [* | q:ptr]
word __md_read_code
    dup let m:__Md p q in
        while q m.stop@ < and-if q u8@ '`' == end do 1 q+! end
        q p - let n in
            n __MD_TICKS >= if q ret end
            # (for each length the last run of it, once all was seen)
            m.ticked@ and-if m.ticks@ n cell@ p u<= end if q ret end
            m.ticked@ not if m.ticks@ m.ticks_n@ cells memzero 0 m.ticks_n! end
            q let z in
                while z m.stop@ < do
                    z m.stop@ z - '`' index_of_byte let i in i 0 < if break end i z+! end
                    z let from in
                        while z m.stop@ < and-if z u8@ '`' == end do 1 z+! end
                        z from - n == if
                            m p __Part.code q from q - __Tok.size __md_tok drop
                            z m.run!
                            z ret
                        end
                        z from - let len in
                            len __MD_TICKS < if m.ticks@ len from cell! m.ticks_n@ len 1 + max m.ticks_n! end
                        end
                    end
                end
            end
            1 m.ticked!
            q
        end
    end
end

# ---- Links

[*, m:__Md, p:ptr, to:str | title:str] -> [* | l:__Link]
word __md_link
    let m:__Md p to:str title:str in
        m __Link.size __md_brief as __Link let l:__Link in to trim l.to! title l.title! 0 as __Tok l.close! l end
    end
end

# A [ at p, or ![ .
[*, m:__Md, p:ptr | n:int] -> [* | q:ptr]
word __md_open_bracket
    let m:__Md p n in
        m p __Part.bracket p n __Bracket.size __md_tok as __Bracket let b:__Bracket in
            m.brackets@ if 1 m.brackets@ swap __Bracket.inner! end
            m.brackets@ b.prev! m.runs@ b.runs! b m.brackets!
        end
        p n + dup m.run!
    end
end

# [^name] at p, when there is such a footnote; else 0.
[*, m:__Md | p:ptr] -> [* | q:ptr]
word __md_read_note
    let m:__Md p in
        p m.stop@ p - "[^" starts_with? not if 0 ret end
        p m.stop@ __md_note_label let q in
            q 0 == if 0 ret end
            m 'n' m p 2 + q p - 3 - __md_label_name __md_named let e:__Entry in
                e 0 == if 0 ret end
                m p __Part.note e.value@ as ptr 0 __Tok.size __md_tok drop
            end
            q dup m.run!
        end
    end
end

# (address "title") at p: the link and the place after it, or 0 0.
[*, m:__Md | p:ptr] -> [*, l:__Link | q:ptr]
word __md_inline_link
    let m:__Md p in
        m.stop@ let e in
            p e < and-if p u8@ '(' == end m.fuel@ 0 >= and not if 0 0 ret end
            p m.far!
            m p 1 + e __md_skip_gap e __md_address let to:str q in
                q if
                    q e __md_skip_gap let t in
                        t q > if m t e __md_title else "" 0 end
                        let title:str after in
                            after if after e __md_skip_gap t! end
                            t e < and-if t u8@ ')' == end if m p m to 1 __md_read m title 1 __md_read __md_link t 1 + ret end
                        end
                        t m.far@ max m.far!
                    end
                end
            end
            m p 0 __md_paid drop
            0 0
        end
    end
end

# The definition for the [label], or 0.
[*, m:__Md | label:str] -> [* | l:__Link]
word __md_defined
    let m:__Md label:str in
        label __md_label? not label.len 1001 > or if 0 ret end
        m 'l' m label.ptr 1 + label.len 2 - __md_label_name __md_named let e:__Entry in
            e 0 == if 0 ret end
            e.value@ as __Link let l:__Link in
                # (a long address used often would make much of a short text)
                l.to@ nip l.title@ nip + m.spend-!
                m.spend@ 0 < if 0 else l end
            end
        end
    end
end

# A ] at p: the end of a link or an image, or text.
[*, m:__Md | p:ptr] -> [* | q:ptr]
word __md_close_bracket
    let m:__Md p in
        m.brackets@ p 1 + let b:__Bracket q in
            b 0 == if q ret end
            b.prev@ m.brackets!
            b.tok.a@ u8@ '!' == let image in
                image not b.tok.a@ m.dead@ u< and if q ret end
                m q __md_inline_link let l:__Link after in
                    l 0 == if
                        q after!
                        q m.stop@ __md_label let z in
                            z and-if z q - 2 > end if m q z q - __md_defined l! z after!
                            else
                                b.inner@ not if m b.tok.a@ image + q over - __md_defined l! end
                                z if z after! end
                            end
                        end
                    end
                    l 0 == if q ret end
                    m b.runs@ __md_pair
                    # (a definition's link is one for many: its end is this one's own)
                    m p l.to@ l.title@ __md_link l!
                    m p __Part.close p 0 __Tok.size __md_tok l.close!
                    l b.link!
                    image if __Part.image else __Part.link b.tok.a@ m.dead! end as int b.tok.part!
                    after dup m.run!
                end
            end
        end
    end
end

# ---- The rest

# <http://...>, <a@b.c>, a tag: at p.
[*, m:__Md, p:ptr, to:str, text:str | q:ptr] -> [* | q:ptr]
word __md_auto_link
    let m:__Md p to:str text:str q in
        m p __Part.bracket text.ptr 0 __Bracket.size __md_tok as __Bracket let b:__Bracket in
            __Part.link as int b.tok.part!
            m p to "" __md_link let l:__Link in
                l b.link!
                m __Part.text text __Tok.size __md_part drop
                m __Part.close q 0 __Tok.size __md_part l.close!
            end
        end
        q m.run!
        q
    end
end

[*, m:__Md, a:str | b:str] -> [* | s:str]
word __md_joined
    let m:__Md a:str b:str in
        m a.len b.len + __md_brief let p in
            p a memcpy drop a.len + b memcpy 2drop
            p a.len b.len +
        end
    end
end

# How long the start of s is an address in < >, up to the >: 0 none, else its length, below 0 when
# it is one of a mail.
[* | s:str] -> [* | n:int]
word __md_auto
    let s:str in
        s '>' index_of_byte let n in
            n 3 < if 0 ret end
            0 let i in
                while i n < and-if s.ptr i + u8@ is? ['a'..'z' | 'A'..'Z' | '0'..'9' | '+' | '.' | '-'] end do 1 i+! end
                s.ptr i + u8@ ':' == i 2 >= i 32 <= and and and-if s.ptr u8@ is_alpha? end if
                    n for k in s.ptr k + u8@ dup 33 < swap '<' == or if 0 ret end end
                    n ret
                end
            end
            s.ptr n '@' index_of_byte let i in
                i 1 < if 0 ret end
                i for k in
                    s.ptr k + u8@ let c in c is_alnum? or-if ".!#$%&'*+/=?^_`{|}~-" c index_of_byte 0 >= end not if 0 ret end end
                end
                i 1 + let from in
                    begin
                        # (a part between points: letters, digits and - inside)
                        from let z in
                            while z n < and-if s.ptr z + u8@ dup is_alnum? swap '-' == or end do 1 z+! end
                            z from == z from - 63 > or if 0 ret end
                            s.ptr from + u8@ '-' == s.ptr z + 1 - u8@ '-' == or if 0 ret end
                            z n == if n neg ret end
                            s.ptr z + u8@ '.' != if 0 ret end
                            z 1 + from!
                        end
                    again
                end
            end
        end
    end
end

# The end of <script> or <style>, whose tag ends at q: after its end tag, or q.
[*, m:__Md, name:str, q:ptr | e:ptr] -> [* | z:ptr]
word __md_skip_raw
    let m:__Md name:str q e in
        q let z in
            begin
                m.fuel@ 0 < if q ret end
                m z e "</" __md_find_text z!
                z 0 == if m q 0 __md_paid drop q ret end
                z e z - name __md_starts_ci? and-if z name.len + e __md_skip_blanks dup e < and-if dup u8@ '>' == end nip end if
                    z e z - '>' index_of_byte z + 1 + ret
                end
            again
        end
    end
end

[*, m:__Md | p:ptr] -> [* | q:ptr]
word __md_read_angle
    let m:__Md p in
        m.stop@ let e in
            p 1 + let a in
                # (no address has a blank or a < in it, so this looks no further)
                a let z in
                    while z e < and-if z u8@ dup 33 < over '<' == or swap '>' == or not end do 1 z+! end
                    z e < and-if z u8@ '>' == end if
                        a z a - 1 + __md_auto let n in
                            n 0 > if m p a n a n z 1 + __md_auto_link ret end
                            n 0 < if m p m "mailto:" a z a - __md_joined a z a - z 1 + __md_auto_link ret end
                        end
                    end
                end
            end
            m p e __md_tag let q in
                q 0 == if p 1 + ret end
                p 1 + q __md_tag_name let z in
                    m p 1 + z over - __md_small let name:str in
                        name is? ["script" | "style"] if m name q e __md_skip_raw q! end
                    end
                end
                m p __Part.tag p q p - __Tok.size __md_tok drop
                q dup m.run!
            end
        end
    end
end

# A bare address at p, http://... or www....
[*, m:__Md | p:ptr] -> [* | q:ptr]
word __md_read_bare
    let m:__Md p in
        m.stop@ p - let left in
            p u8@ 'w' == let www in
                www if p left "www." starts_with? if 4 else 0 end
                elif p left "http://" __md_starts_ci? if 7
                elif p left "https://" __md_starts_ci? if 8
                else 0 end
                let head in
                    head 0 == m.fuel@ 0 < or if p 1 + ret end
                    p m.start@ > if
                        p 1 - u8@ let c in
                            www if c __md_blank? c is? ['*' | '_' | '~' | '(' | '['] or else c is_alnum? not end
                            not if p 1 + ret end
                        end
                    end
                    # the computer's name: no _ in its last two parts
                    p head + 0 0 let q before now in
                        while q m.stop@ < do
                            q u8@ let c in
                                c '.' == if now before! 0 now!
                                elif c '_' == if 1 now!
                                elif c is_alnum? c '-' == or c 127 > or not if break end
                            end
                            1 q+!
                        end
                        q p head + == or-if before now or end if q m.far! m p 0 __md_paid drop p 1 + ret end
                        # the rest, and what of its end is no part of it
                        0 let more in
                            while q m.stop@ < do
                                q u8@ let c in
                                    c 33 < c '<' == or c ']' == m.brackets@ 0 != and or if break end
                                    c '(' == if 1 more+! elif c ')' == if 1 more-! end
                                end
                                1 q+!
                            end
                            while q p head + > do
                                q 1 - u8@ let c in
                                    c ')' == if more 0 >= if break end 1 more+!
                                    elif c ';' == if
                                        q 2 - let z in
                                            while z p > and-if z u8@ is_alnum? end do 1 z-! end
                                            z u8@ '&' == if z 1 + q! end
                                        end
                                    elif c is? ['?' | '!' | '.' | ',' | ':' | '*' | '_' | '~' | '\'' | '"'] not if break end
                                end
                                1 q-!
                            end
                        end
                        q p head + == if p 1 + ret end
                        m p q p - 0 __md_read let text:str in
                            m p www if m "http://" text __md_joined else text end text q __md_auto_link
                        end
                    end
                end
            end
        end
    end
end

# A \ at p.
[*, m:__Md | p:ptr] -> [* | q:ptr]
word __md_read_escape
    let m:__Md p in
        p 1 + m.stop@ < if
            p 1 + u8@ let c in
                c '\n' == if
                    m p __Part.hard p 0 __Tok.size __md_tok drop
                    p 2 + dup m.run! ret
                end
                c __md_punct? if m p __md_flush p 1 + m.run! p 2 + ret end
            end
        end
        p 1 +
    end
end

# A line's end at p; two blanks before it make a <br>.
[*, m:__Md | p:ptr] -> [* | q:ptr]
word __md_read_line_end
    dup let m:__Md p z in
        while z m.run@ > and-if z 1 - u8@ ' ' == end do 1 z-! end
        m z p z - 2 >= if __Part.hard else __Part.soft end p 0 __Tok.size __md_tok drop
        p 1 + m.stop@ __md_skip_blanks dup m.run!
    end
end

# The first byte from p on that may begin more than text, or e: \n ! & * < [ \ ] _ ` ~, and h and
# w of a bare address, by the letter after them.  What it finds may also be none of these.
[*, p:ptr:rdi | e:ptr:rsi] -> [* | q:ptr:rdi]
:asm __md_plain_end {
    ; 16 at a time
    cmp rdi, rsi
    jae .done
    lea rdx, [rel .sets]
    movdqu xmm1, [rdx]
    movdqu xmm2, [rdx + 16]
    movdqu xmm3, [rdx + 32]
    movdqu xmm4, [rdx + 48]
    movdqu xmm5, [rdx + 64]
    movdqu xmm6, [rdx + 80]
    movdqu xmm7, [rdx + 96]
    movdqu xmm8, [rdx + 112]
    movdqu xmm9, [rdx + 128]
    movdqu xmm10, [rdx + 144]
    movdqu xmm11, [rdx + 160]
.block:
    mov rax, rsi
    sub rax, rdi
    cmp rax, 16
    jae .load
    mov eax, edi
    and eax, 4095
    cmp eax, 4080
    ja .done               ; (the next page may not be there: the next byte is looked at alone)
.load:
    movdqu xmm0, [rdi]
    movdqa xmm12, xmm0
    paddb xmm12, xmm1
    pcmpgtb xmm12, xmm2    ; [ to `
    movdqa xmm13, xmm0
    por xmm13, xmm3
    movdqa xmm14, xmm13
    pcmpeqb xmm14, xmm4    ; * and \n
    por xmm12, xmm14
    movdqa xmm14, xmm0
    pcmpeqb xmm14, xmm5
    por xmm12, xmm14
    movdqa xmm14, xmm0
    pcmpeqb xmm14, xmm6
    por xmm12, xmm14
    movdqa xmm14, xmm0
    pcmpeqb xmm14, xmm7
    por xmm12, xmm14
    pcmpeqb xmm0, xmm8
    por xmm12, xmm0
    pmovmskb eax, xmm12
    movdqa xmm0, xmm13
    pcmpeqb xmm0, xmm9
    pmovmskb ecx, xmm0     ; h
    movdqa xmm0, xmm13
    pcmpeqb xmm0, xmm10
    pmovmskb edx, xmm0     ; t
    pcmpeqb xmm13, xmm11
    pmovmskb r8d, xmm13    ; w
    ; (of the last of the 16 the one after it is not known)
    shr edx, 1
    or edx, 0x8000
    and ecx, edx
    or eax, ecx
    mov edx, r8d
    shr edx, 1
    or edx, 0x8000
    and edx, r8d
    or eax, edx
    jnz .found
    add rdi, 16
    cmp rdi, rsi
    jb .block
    mov rdi, rsi
    jmp .done
.sets:
    times 16 db 31         ; makes ` 127, and with it [ to ` more than 121
    times 16 db 121
    times 16 db 32
    times 16 db 42
    times 16 db 33
    times 16 db 38
    times 16 db 60
    times 16 db 126
    times 16 db 104
    times 16 db 116
    times 16 db 119
.found:
    bsf eax, eax
    add rdi, rax
    cmp rdi, rsi
    cmova rdi, rsi
.done:
}
;

# Takes a text apart.
[*, m:__Md | s:str] -> [*]
word __md_parts
    trim let m:__Md s:str in
        s.ptr m.start! s.ptr s.len + m.stop! s.ptr m.run! 0 m.dead!
        0 m.first! 0 m.lasttok! 0 m.runs! 0 m.brackets! 0 m.ticked!
        s.ptr m.stop@ let p e in
            while p e < do
                p e __md_plain_end p!
                p e >= if break end
                p u8@ let c in
                    c match
                        ['*' | '_' | '~'] => m p __md_read_run
                        ['`'] => m p __md_read_code
                        ['['] => m p __md_read_note dup 0 == if drop m p 1 __md_open_bracket end
                        [']'] => m p __md_close_bracket
                        ['!'] => p 1 + e < and-if p 1 + u8@ '[' == end if m p 2 __md_open_bracket else p 1 + end
                        ['\n'] => m p __md_read_line_end
                        ['\\'] => m p __md_read_escape
                        ['<'] => m p __md_read_angle
                        ['&'] =>
                            m p e __md_entity let r:str q in
                                q if m p __Part.text r __Tok.size __md_tok drop q m.run! q else p 1 + end
                            end
                        ['h' | 'H' | 'w'] => m p __md_read_bare
                        [_] => p 1 +
                    end
                    p!
                end
            end
            m e __md_flush
            m 0 as __Run __md_pair
        end
    end
end

# ---------------------------------------------------------------------------
#  The elements that are open
#
#  `stack` has the text's own tags (an __El) and, for each element of the Markdown, a
#  __MD_FRAME: a tag of the text ends in the frame it began in, and none of outside.
# ---------------------------------------------------------------------------

# (in an order that the tests below are made of)
enum __El
    none
    a b i em strong s del ins sub sup kbd code span     # in a line
    br img                                              # these two have no end
    hr
    p h1 h2 h3 h4 h5 h6 summary                         # end where a block of Markdown begins
    pre ul ol
    li div blockquote details td th                     # blocks can be in these
    table thead tbody tr
    script style                                        # left out with what is in them
    picture source                                      # left out
end

const __MD_FRAME 128        # a frame
const __MD_FRAME_A 129      # a link's, whose <a> is written

[* | name:str] -> [* | e:__El]
word __md_element
    match
        ["a"] => __El.a ["b"] => __El.b ["i"] => __El.i ["em"] => __El.em ["strong"] => __El.strong
        ["s"] => __El.s ["del"] => __El.del ["ins"] => __El.ins ["sub"] => __El.sub ["sup"] => __El.sup
        ["kbd"] => __El.kbd ["code"] => __El.code ["span"] => __El.span ["br"] => __El.br ["img"] => __El.img
        ["hr"] => __El.hr ["p"] => __El.p ["h1"] => __El.h1 ["h2"] => __El.h2 ["h3"] => __El.h3
        ["h4"] => __El.h4 ["h5"] => __El.h5 ["h6"] => __El.h6 ["summary"] => __El.summary ["pre"] => __El.pre
        ["ul"] => __El.ul ["ol"] => __El.ol ["li"] => __El.li ["div"] => __El.div
        ["blockquote"] => __El.blockquote ["details"] => __El.details ["td"] => __El.td ["th"] => __El.th
        ["table"] => __El.table ["thead"] => __El.thead ["tbody"] => __El.tbody ["tr"] => __El.tr
        ["script"] => __El.script ["style"] => __El.style ["picture"] => __El.picture ["source"] => __El.source
        [_] => __El.none
    end
end

# The innermost: an __El or a frame.
[* | m:__Md] -> [* | v:int]
word __md_top let m:__Md in m.top@ 1 - m.stack@[] end end

[*, m:__Md | v:int] -> [*]
word __md_push let m:__Md v in m.top@ v m.stack![] 1 m.top+! end end

# Ends the text's innermost tag.
[* | m:__Md] -> [*]
word __md_pop
    let m:__Md in
        m __md_top as __El let e in
            1 m.top-! 1 m.raws-!
            e __El.a == if 1 m.in_a-! end
            m.out@ "</" strbuf_append e __El.name strbuf_append '>' strbuf_append_char drop
        end
    end
end

# Ends the text's tags down to the i-th of the open elements.
[*, m:__Md | i:int] -> [*]
word __md_pop_to let m:__Md i in while m.top@ i > do m __md_pop end end end

# A frame, for what the Markdown opens.
[* | m:__Md] -> [*]
word __md_enter __MD_FRAME __md_push end

# Ends the text's tags in the innermost frame, and that: what the frame was.
[* | m:__Md] -> [* | v:int]
word __md_leave
    let m:__Md in
        while m __md_top __MD_FRAME < do m __md_pop end
        m __md_top 1 m.top-!
    end
end

# Where the innermost tag from lo to hi stands in this frame, -1 for none; what is outside of
# one from `wall` on does not count.
[*, m:__Md, lo:__El, hi:__El | wall:__El] -> [* | i:int]
word __md_open_at
    3 pick __Md.top@ 1 - let m:__Md lo hi wall i in
        begin
            i m.stack@[] dup __MD_FRAME >= if drop -1 ret end
            as __El let e in
                e lo >= e hi <= and if i ret end
                e wall >= if -1 ret end
            end
            1 i-!
        again
    end
end

# Before a block of Markdown: ends the tags it can not stand in.
[* | m:__Md] -> [*]
word __md_block
    let m:__Md in
        begin
            m __md_top let v in
                v __MD_FRAME >= if break end
                v as __El __El.li >= v as __El __El.th <= and if break end
            end
            m __md_pop
        again
        m __md_cr
    end
end

# ---------------------------------------------------------------------------
#  Addresses
# ---------------------------------------------------------------------------

enum __Place refused site mail here file end     # another site, a mail, this page, a file next to it

# (a browser takes line ends and the like out of an address before it looks for the scheme:
# one with such characters is refused, and a blank is written as %20)
[* | to:str] -> [* | place:__Place]
word __md_place
    let s:str in
        s.len 0 == if __Place.here ret end
        s "//" starts_with? if __Place.site ret end
        s.ptr u8@ '#' == if __Place.here ret end
        0 let other in
            s.len for i in
                s.ptr i + u8@ let c in
                    c is? ['/' | '?' | '#'] if break end
                    c 32 < c 127 == or if __Place.refused ret end
                    c ':' == if
                        # (what is before it is no scheme with such a character in it)
                        other if break end
                        s.ptr i "http" streq_ci s.ptr i "https" streq_ci or if __Place.site ret end
                        s.ptr i "mailto" streq_ci if __Place.mail else __Place.refused end ret
                    end
                    c is_alnum? or-if c is? ['+' | '.' | '-'] end not if 1 other! end
                end
            end
        end
        __Place.file
    end
end

# An address's part, written so that it is one in an attribute: what no address has is %XX (of
# the others, /:@!$*+,;=%?#&() stay).
[*, m:__Md | s:str] -> [*]
word __md_put_url let m:__Md s:str in s 0xafffff7a00000000 0x47fffffe87ffffff m.out@ _html_url end end

# The text with its %XX read.
[*, m:__Md | s:str] -> [* | s:str]
word __md_unpercent
    let m:__Md s:str in
        s '%' index_of_byte 0 < if s ret end
        m s.len 1 + __md_room 0 let to n in
            0 let i in
                while i s.len < do
                    s.ptr i + u8@ let c in
                        c '%' == i 2 + s.len < and if
                            s.ptr i + 1 + u8@ hex_digit_value s.ptr i + 2 + u8@ hex_digit_value let h l in
                                h 0 >= l 0 >= and if h 16 * l + c! 2 i+! end
                            end
                        end
                        to n + c u8! 1 n+! 1 i+!
                    end
                end
            end
            to n
        end
    end
end

# Goes through the folders of a path, from where `plain` is: . and .. are taken as they are meant,
# and .. in the first folder stays there.
[*, m:__Md | path:str] -> [*]
word __md_walk
    let m:__Md path:str in
        begin
            path '/' str_cut let part:str more:str cut in
                part ".." streq if
                    m.plain@ strbuf_str '/' last_index_of_byte 0 max m.plain@ swap strbuf_truncate drop
                elif part.len 0 > and-if part "." streq not end if
                    m.plain@ strbuf_len if m.plain@ '/' strbuf_append_char drop end
                    m.plain@ part strbuf_append drop
                end
                cut not if ret end
                more path!
            end
        again
    end
end

[*, m:__Md | base:str] -> [*]
word __md_put_base
    let m:__Md base:str in
        m base __md_text
        base "/" ends_with? not if m '/' __md_putc end
    end
end

# The address of a place in the repository, after `base`.
[*, m:__Md, base:str | to:str] -> [*]
word __md_put_file
    let m:__Md base:str to:str in
        # the path, and the ? or # after it
        0 let n in
            while n to.len < and-if to.ptr n + u8@ is? ['?' | '#'] not end do 1 n+! end
            to.ptr n to.ptr n + to.len n - let path:str rest:str in
                base.len n and if
                    m.plain@ strbuf_reset drop
                    path.ptr u8@ '/' != if m m.opts@ Markdown.folder@ __md_walk end
                    m path __md_unpercent path!
                    m path __md_walk
                    m base __md_put_base
                    # (with /:@!$*+,;=() as they are)
                    m.plain@ strbuf_str 0x2fffff1200000000 0x47fffffe87ffffff m.out@ _html_url
                    m.plain@ strbuf_len path.ptr path.len + 1 - u8@ '/' == and if m '/' __md_putc end
                else m path __md_put_url end
                # (a heading of another text has its id as here)
                rest "#" starts_with? path ".md" ends_with? path ".markdown" ends_with? or and if
                    m "#doc-" __md_put
                    rest.ptr 1 + rest.len 1 - rest!
                end
                m rest __md_put_url
            end
        end
    end
end

# An address that is not refused.
[*, m:__Md, base:str, to:str | place:__Place] -> [*]
word __md_put_address
    let m:__Md base:str to:str place in
        place match
            [__Place.file] => m base to __md_put_file
            [__Place.here] =>
                to.len 1 > if m "#doc-" __md_put m to.ptr 1 + to.len 1 - __md_put_url
                else m to __md_put end
            [_] => m to __md_put_url
        end
    end
end

[*, m:__Md, to:str | place:__Place] -> [*]
word __md_put_href
    let m:__Md to:str place in
        m " href=\"" __md_put
        m m.opts@ Markdown.links@ to place __md_put_address
        m '"' __md_putc
        place __Place.site == if m " rel=\"nofollow noopener\"" __md_put end
    end
end

[*, m:__Md, name:str | value:str] -> [*]
word __md_put_attribute
    let m:__Md name:str value:str in
        m ' ' __md_putc m name __md_put m "=\"" __md_put m value __md_text m '"' __md_putc
    end
end

# ---------------------------------------------------------------------------
#  The text's own HTML
# ---------------------------------------------------------------------------

# A number of at most five digits; percent?: a % may follow, or "px", which says nothing.
[*, value:str | percent?:bool] -> [* | value:str]
word __md_size
    let s:str percent in
        percent if s "px" strip_suffix drop s! end
        s percent if "%" strip_suffix drop end let digits:str in
            digits.len 0 == digits.len 5 > or if "" ret end
            digits.len for i in digits.ptr i + u8@ is_digit? not if "" ret end end
        end
        s
    end
end

# The attribute, if the element may have it with that value; its name is in small letters, the
# value's character references are read.  seen has a bit for each that is written.
[*, m:__Md, e:__El, name:str, value:str | seen:int] -> [* | seen:int]
word __md_put_tag_attribute
    let m:__Md e name:str value:str seen in
        name match
            ["title"] => 1
            ["align"] =>
                e __El.p >= e __El.h6 <= and e is? [__El.div | __El.img | __El.hr | __El.td | __El.th] or e __El.table >= or
                and-if m value __md_small value! value is? ["left" | "right" | "center" | "justify" | "top" | "middle" | "bottom"] end
                if 2 else 0 end
            ["width"] => e is? [__El.img | __El.table | __El.td | __El.th | __El.hr] if 4 else 0 end
            ["height"] => e is? [__El.img | __El.table | __El.td | __El.th] if 8 else 0 end
            ["href"] => e __El.a == if 16 else 0 end
            ["src"] => e __El.img == if 32 else 0 end
            ["alt"] => e __El.img == if 64 else 0 end
            ["open"] => e __El.details == if 128 else 0 end
            ["colspan"] => e is? [__El.td | __El.th] if 256 else 0 end
            ["rowspan"] => e is? [__El.td | __El.th] if 512 else 0 end
            [_] => 0
        end
        let bit in
            bit 0 == seen bit band or if seen ret end
            bit 128 == if m " open" __md_put seen bit bor ret end
            bit 16 == bit 32 == or if
                value trim value!
                value __md_place let place in
                    bit 16 == if
                        place __Place.refused != if m value place __md_put_href end
                        seen bit bor ret
                    end
                    place __Place.file != place __Place.site != and if seen ret end
                    m " src=\"" __md_put m m.opts@ Markdown.images@ value place __md_put_address m '"' __md_putc
                    seen bit bor ret
                end
            end
            bit 4 == bit 8 == or bit 256 == or bit 512 == or if
                value bit 16 < __md_size value!
                value.len 0 == if seen ret end
            end
            m name value __md_put_attribute
            seen bit bor
        end
    end
end

# The tag of the element with its attributes, which are read from p on.
[*, m:__Md, e:__El, p:ptr | q:ptr] -> [*]
word __md_put_tag
    3 pick __Md.out@ strbuf_len 0 let m:__Md e p q from seen in
        m '<' __md_putc m e __El.name __md_put
        "" let alt:str in
            begin
                m p q __md_skip_blanks q __md_attribute let name:str value:str after in
                    after 0 == if break end
                    after p!
                    m name __md_small name!
                    m value 0 __md_read value!
                    e __El.img == and-if name "alt" streq end if value alt! end
                    m e name value seen __md_put_tag_attribute seen!
                end
            again
            e __El.img == if
                seen 32 band 0 == if
                    # (an image from nowhere is its text)
                    m.out@ from strbuf_truncate drop
                    m alt __md_text ret
                end
                seen 64 band 0 == if m " alt=\"\"" __md_put end
            end
        end
        m '>' __md_putc
    end
end

# A start tag: written where the element can stand, else left out.
[*, m:__Md, e:__El, p:ptr, q:ptr | flow?:bool] -> [*]
word __md_start_tag
    let m:__Md e p q flow in
        m.over@ m.raws@ __MD_DEEP >= or if ret end
        # (right in a table or its row, only its parts; and those only there)
        m __md_top let v in
            v __MD_FRAME < and-if v as __El __El.table >= end and-if e __El.td >= e __El.table != and not end if ret end
        end
        e __El.img <= if
            e __El.a == if
                m __El.a __El.a __El.td __md_open_at let i in i 0 >= if m i __md_pop_to end end
                m.in_a@ if ret end
                1 m.in_a+!
            end
        else
            flow not if ret end
            e match
                [__El.li] =>
                    m __El.ul __El.li __El.td __md_open_at let i in
                        i 0 < if ret end
                        m i i m.stack@[] as __El __El.li != + __md_pop_to
                    end
                [__El.td | __El.th] =>
                    m __El.table __El.tr __El.script __md_open_at let i in
                        i 0 < or-if i m.stack@[] as __El __El.tr != end if ret end
                        m i 1 + __md_pop_to
                    end
                [__El.tr] =>
                    m __El.table __El.tbody __El.script __md_open_at let i in
                        i 0 < if ret end
                        m i 1 + __md_pop_to
                    end
                [__El.thead | __El.tbody] =>
                    m __El.table __El.table __El.script __md_open_at let i in
                        i 0 < if ret end
                        m i 1 + __md_pop_to
                    end
                [_] =>
                    m __El.p __El.p __El.td __md_open_at let i in i 0 >= if m i __md_pop_to end end
                    e __El.h1 >= e __El.h6 <= and if
                        m __El.h1 __El.h6 __El.li __md_open_at let i in i 0 >= if m i __md_pop_to end end
                    end
            end
        end
        m e p q __md_put_tag
        e __El.br >= e __El.hr <= and not if m e as int __md_push 1 m.raws+! end
    end
end

# An end tag: written when it ends a tag of this frame.
[*, m:__Md | e:__El] -> [*]
word __md_end_tag
    let m:__Md e in
        m.over@ e __El.br >= e __El.hr <= and or if ret end
        m e e e __El.td >= if __El.script else __El.td end __md_open_at let i in
            i 0 < if ret end
            # (not one from outside of the table or list it is in)
            e __El.td >= e __El.table != and and-if m __El.table __El.table __El.script __md_open_at i > end if ret end
            e __El.li == and-if m __El.ul __El.ol __El.td __md_open_at i > end if ret end
            m i __md_pop_to
        end
    end
end

# A tag, a comment or the like, as the text has it.
[*, m:__Md, s:str | flow?:bool] -> [*]
word __md_put_raw
    let m:__Md s:str flow in
        s.ptr 1 + u8@ let c in
            c '!' == c '?' == or if ret end
            c '/' == s.ptr s.len + let closes e in
                s.ptr 1 + closes + let p in
                    p e __md_tag_name let q in
                        m p q p - __md_small __md_element let el in
                            el __El.none == if m s __md_text ret end
                            el __El.script >= if ret end
                            closes if m el __md_end_tag else m el q e flow __md_start_tag end
                        end
                    end
                end
            end
        end
    end
end

# The text of an HTML block.
[*, m:__Md | s:str] -> [*]
word __md_put_html
    let m:__Md s:str in
        s.ptr s.ptr s.len + let p e in
            # (from `from` on nothing is written yet)
            p let from in
                while p e < do
                    p u8@ let c in
                        c '<' != c '&' != and if 1 p+! continue end
                        c '&' == if
                            m p e __md_entity let r:str q in
                                q if
                                    m from p from - __md_text
                                    m r __md_text
                                    q dup p! from!
                                else 1 p+! end
                            end
                            continue
                        end
                        m p e __md_tag let q in
                            q 0 == if
                                # (a comment without an end goes to the block's)
                                p e p - "<!--" starts_with? if m from p from - __md_text ret end
                                1 p+! continue
                            end
                            m from p from - __md_text
                            m p 1 + p 1 + q __md_tag_name over - __md_small let name:str in
                                name is? ["script" | "style"] if
                                    m name q e __md_skip_raw let z in z q == if ret end z q! end
                                else m p q p - 1 __md_put_raw end
                            end
                            q dup p! from!
                        end
                    end
                end
                m from p from - __md_text
            end
        end
    end
end

# ---------------------------------------------------------------------------
#  HTML: the text of a block
# ---------------------------------------------------------------------------

[* | tag:int] -> [* | name:str]
word __md_mark_name match [1] => "em" [2] => "strong" [_] => "del" end end

# Begins an element in a line, unless that is too deep: then its end is left out too.
[* | m:__Md] -> [* | written:bool]
word __md_span
    let m:__Md in
        m.over@ m.spans@ __MD_DEEP >= or if 1 m.over+! 0 ret end
        1 m.spans+!
        1
    end
end

[*, m:__Md | r:__Run] -> [*]
word __md_put_run
    let m:__Md r:__Run in
        r.ends@ let k:__Mark in
            while k do
                m.over@ if 1 m.over-!
                else
                    m __md_leave drop 1 m.spans-!
                    m "</" __md_put m k.tag@ __md_mark_name __md_put m '>' __md_putc
                end
                k.next@ k!
            end
        end
        m r.tok.a@ r.left@ __md_text
        r.starts@ let k:__Mark in
            while k do
                m __md_span if
                    m '<' __md_putc m k.tag@ __md_mark_name __md_put m '>' __md_putc
                    m __md_enter
                end
                k.next@ k!
            end
        end
    end
end

# The text of the parts up to `stop` in `plain`, for a place where no element can be.
[*, m:__Md, t:__Tok | stop:__Tok] -> [*]
word __md_plain
    let m:__Md t:__Tok stop in
        m.plain@ strbuf_reset drop
        while t stop != do
            t.part@ as __Part match
                [__Part.text | __Part.code | __Part.bracket] => m.plain@ t.a@ t.n@ strbuf_append drop
                [__Part.run] => m.plain@ t.a@ t as __Run __Run.left@ strbuf_append drop
                [__Part.soft | __Part.hard] => m.plain@ ' ' strbuf_append_char drop
                [_] =>
            end
            t.next@ t!
        end
    end
end

# Code: a line's end is a blank, and one blank at both ends is not a part of it.
[*, m:__Md | s:str] -> [*]
word __md_put_code
    let m:__Md s:str in
        s.len 2 > and-if s.ptr u8@ __md_blank? s.ptr s.len + 1 - u8@ __md_blank? and end and-if
            s.ptr s.ptr s.len + __md_skip_blanks s.ptr s.len + < end if s.ptr 1 + s.len 2 - s! end
        m "<code>" __md_put
        begin
            s '\n' str_cut let line:str more:str cut in
                m line __md_text
                cut not if break end
                m ' ' __md_putc
                more s!
            end
        again
        m "</code>" __md_put
    end
end

[*, m:__Md | link:__Link] -> [*]
word __md_start_link
    let m:__Md link:__Link in
        m.over@ if 1 m.over+! ret end
        # (a link of the text's own HTML ends where another one begins)
        m __El.a __El.a __El.td __md_open_at let i in i 0 >= if m i __md_pop_to end end
        link.to@ __md_place let place in
            m.in_a@ place __Place.refused == or if m __md_enter ret end
            m "<a" __md_put
            m link.to@ place __md_put_href
            link.title@ nip if m "title" link.title@ __md_put_attribute end
            m '>' __md_putc
            1 m.in_a+! m __MD_FRAME_A __md_push
        end
    end
end

[* | m:__Md] -> [*]
word __md_stop_link
    let m:__Md in
        m.over@ if 1 m.over-! ret end
        m __md_leave __MD_FRAME_A == if m "</a>" __md_put 1 m.in_a-! end
    end
end

# An image: its text is a line without elements.
[*, m:__Md | b:__Bracket] -> [*]
word __md_put_image
    let m:__Md b:__Bracket in
        b.link@ let link:__Link in
            link.to@ __md_place let place in
                place __Place.file == place __Place.site == or let there in
                    there if
                        m "<img src=\"" __md_put
                        m m.opts@ Markdown.images@ link.to@ place __md_put_address
                        m "\" alt=\"" __md_put
                    end
                    m b.tok.next@ link.close@ __md_plain
                    m m.plain@ strbuf_str __md_text
                    there if
                        m '"' __md_putc
                        link.title@ nip if m "title" link.title@ __md_put_attribute end
                        m '>' __md_putc
                    end
                end
            end
        end
    end
end

# The number of a footnote, a link to it.  The first one has an id, to come back to.
[*, m:__Md | note:__Note] -> [*]
word __md_put_note
    let m:__Md note:__Note in
        note.number@ 0 == let first in
            first if
                1 m.notes_n+! m.notes_n@ note.number!
                m.notes_end@ if m.notes_end@ note __Note.next! else note m.notes! end
                note m.notes_end!
            end
            m "<sup>" __md_put
            m.in_a@ not if
                m "<a href=\"#doc-note:" __md_put m.out@ note.number@ strbuf_append_int drop
                first if m "\" id=\"doc-ref:" __md_put m.out@ note.number@ strbuf_append_int drop end
                m "\">" __md_put
            end
            m.out@ note.number@ strbuf_append_int drop
            m.in_a@ not if m "</a>" __md_put end
            m "</sup>" __md_put
        end
    end
end

# The HTML of the parts, in a frame of its own.
[* | m:__Md] -> [*]
word __md_put_parts
    let m:__Md in
        m __md_enter
        m.first@ let t:__Tok in
            while t do
                t.part@ as __Part match
                    [__Part.text | __Part.bracket] => m t.a@ t.n@ __md_text
                    [__Part.code] => m t.a@ t.n@ __md_put_code
                    [__Part.soft] => m '\n' __md_putc
                    [__Part.hard] => m "<br>\n" __md_put
                    [__Part.run] => m t as __Run __md_put_run
                    [__Part.link] => m t as __Bracket __Bracket.link@ __md_start_link
                    [__Part.close] => m __md_stop_link
                    [__Part.image] =>
                        m t as __Bracket __md_put_image
                        t as __Bracket __Bracket.link@ __Link.close@ t!
                    [__Part.tag] => m t.a@ t.n@ 0 __md_put_raw
                    [__Part.note] => m t.a@ as __Note __md_put_note
                end
                t.next@ t!
            end
        end
        m __md_leave drop
        m.brief@ arena_reset drop
    end
end

# A text's HTML; what it was made of is forgotten.
[*, m:__Md | s:str] -> [*]
word __md_put_text
    let m:__Md s:str in m s __md_parts m __md_put_parts end
end

# ---------------------------------------------------------------------------
#  HTML: the blocks
# ---------------------------------------------------------------------------

# A heading's id: its text as GitHub makes one of it, with a number when it was there before;
# "" for a text without letters.
[*, m:__Md | s:str] -> [* | id:str]
word __md_id
    trim let m:__Md s:str in
        s.ptr s.ptr s.len + m s.len 2 * 24 + __md_room dup let p e to q in
            while p e < do
                p e p - utf8_decode let cp n in
                    n p+!
                    cp ' ' == if q '-' u8! 1 q+!
                    elif cp '-' == cp '_' == or or-if m cp __md_class 0 == end if q cp uc_lower utf8_encode q+! end
                end
            end
            to q to - let name:str in
                name.len 0 == if "" ret end
                m 'i' name __md_named let e:__Entry in
                    e 0 == if m 'i' name 0 __md_name drop name ret end
                    begin
                        e.value@ 1 + e.value!
                        # (behind the name, where there is room for it)
                        q '-' u8! q 1 + e.value@ 10 0 uint>buf let z in
                            m 'i' to z to - __md_named 0 == if
                                m to z to - __md_keep let id:str in m 'i' id 0 __md_name drop id ret end
                            end
                        end
                    again
                end
            end
        end
    end
end

[*, m:__Md | b:__Node] -> [*]
word __md_put_heading
    let m:__Md b:__Node in
        m m b __md_of __md_parts
        m m.first@ 0 as __Tok __md_plain
        m m.plain@ strbuf_str __md_id let id:str in
            m "<h" __md_put m b.level@ '0' + __md_putc
            id.len if m " id=\"doc-" __md_put m id __md_text m '"' __md_putc end
            m '>' __md_putc
        end
        m __md_put_parts
        m "</h" __md_put m b.level@ '0' + __md_putc m ">\n" __md_put
    end
end

[*, m:__Md | b:__Node] -> [*]
word __md_put_code_block
    let m:__Md b:__Node in
        m m.text@ strbuf_data b.info@ + b.infos@ 1 __md_read let language:str in
            # (one word: a blank in it would begin another class)
            0 let n in
                while n language.len < and-if language.ptr n + u8@ 32 > end do 1 n+! end
                language.ptr n language!
            end
            b.tight@ m.opts@ Markdown.block@ 0 != and if
                m b __md_of language m.opts@ Markdown.block@ call let own:str in own.ptr if m own __md_put own str_free ret end end
            end
            m "<pre><code" __md_put
            language.len if m " class=\"language-" __md_put m language __md_text m '"' __md_putc end
            m '>' __md_putc
            m b __md_of
            b.tight@ m.opts@ Markdown.code@ 0 != and if
                language m.opts@ Markdown.code@ call let own:str in m own __md_put own str_free end
            else let code:str in m code __md_text end end
            m "</code></pre>\n" __md_put
        end
    end
end

# A cell's text: \| is a | in it, in code too.
[*, m:__Md | s:str] -> [* | s:str]
word __md_unbar
    let m:__Md s:str in
        s "\\|" contains? not if s ret end
        m s.len 1 + __md_room 0 let to n in
            s.len for i in
                s.ptr i + u8@ let c in
                    c '\\' == i 1 + s.len < and and-if s.ptr i + 1 + u8@ '|' == end not if to n + c u8! 1 n+! end
                end
            end
            to n
        end
    end
end

# A row of a table with a cell for each letter in `aligns`.
[*, m:__Md, row:str, aligns:str | tag:str] -> [*]
word __md_put_row
    let m:__Md row:str aligns:str tag:str in
        m "<tr>\n" __md_put
        row __md_row let p e in
            aligns.len for i in
                p if p e __md_cell p! else "" end let cell:str in
                    # (cells that the text leaves out: not without end)
                    p 0 == if
                        1 m.cells-! m.cells@ 0 < if break end
                    end
                    m '<' __md_putc m tag __md_put
                    aligns.ptr i + u8@ match
                        ['l'] => m " align=\"left\"" __md_put
                        ['c'] => m " align=\"center\"" __md_put
                        ['r'] => m " align=\"right\"" __md_put
                        [_] =>
                    end
                    m '>' __md_putc
                    m m cell __md_unbar __md_put_text
                    m "</" __md_put m tag __md_put m ">\n" __md_put
                end
            end
        end
        m "</tr>\n" __md_put
    end
end

# A table: its lines are the head, a letter for each column, and the rows.
[*, m:__Md | b:__Node] -> [*]
word __md_put_table
    let m:__Md b:__Node in
        m b __md_of '\n' str_cut drop '\n' str_cut drop let head:str aligns:str rows:str in
            m "<table>\n<thead>\n" __md_put
            m head aligns "th" __md_put_row
            m "</thead>\n" __md_put
            rows.len if
                m "<tbody>\n" __md_put
                while rows.len 0 > do
                    rows '\n' str_cut drop rows! let row:str in m row aligns "td" __md_put_row end
                end
                m "</tbody>\n" __md_put
            end
            m "</table>\n" __md_put
        end
    end
end

# What a task's item begins with, [ ] or [x]: 1 or 2, 0 for no task.
[* | s:str] -> [* | task:int]
word __md_task
    let s:str in
        s.len 4 >= and-if s.ptr u8@ '[' == s.ptr 2 + u8@ ']' == and s.ptr 3 + u8@ is? [' ' | '\t'] and end not if 0 ret end
        s.ptr 1 + u8@ match [' '] => 1 ['x' | 'X'] => 2 [_] => 0 end
    end
end

[* | b:__Node] -> [* | bool]
word __md_bare_text?
    let b:__Node in
        b.kind@ __Block.para == and-if b.up@ __Node.kind@ __Block.item == end and-if b.up@ __Node.up@ __Node.tight@ end
    end
end

# The way back from a footnote.
[*, m:__Md | foot:__Node] -> [*]
word __md_put_back
    let m:__Md foot:__Node in
        m "<a href=\"#doc-ref:" __md_put m.out@ foot.number@ strbuf_append_int drop m "\" aria-label=\"Back\">↩</a>" __md_put
    end
end

[*, m:__Md | b:__Node] -> [*]
word __md_put_para
    let m:__Md b:__Node in
        b __md_bare_text? let bare in
            m b __md_of let s:str in
                bare not if m "<p>" __md_put end
                b.up@ __Node.first@ b == b.up@ __Node.kind@ __Block.item == and if
                    s __md_task let task in
                        task if
                            m "<input type=\"checkbox\" disabled" __md_put task 2 == if m " checked" __md_put end m "> " __md_put
                            s.ptr 4 + s.len 4 - s!
                        end
                    end
                end
                m s __md_put_text
                # (the way back, at the end of a footnote)
                b.up@ __Node.kind@ __Block.foot == b.next@ 0 == and if m ' ' __md_putc m b.up@ __md_put_back end
                bare not if m "</p>\n" __md_put end
            end
        end
    end
end

# Begins a block: what is before the blocks in it, or all of one that has none.
[*, m:__Md | b:__Node] -> [*]
word __md_put_start
    let m:__Md b:__Node in
        b.kind@ is? [__Block.none | __Block.foot] if ret end
        b.kind@ __Block.html == if m __md_cr
        elif b.kind@ __Block.item == or-if b __md_bare_text? end not if m __md_block end
        b.kind@ match
            [__Block.quote] => m "<blockquote>\n" __md_put m __md_enter
            [__Block.list] =>
                b.level@ if
                    m "<ol" __md_put
                    b.number@ 1 != if m " start=\"" __md_put m.out@ b.number@ strbuf_append_int drop m '"' __md_putc end
                    m ">\n" __md_put
                else m "<ul>\n" __md_put end
            [__Block.item] =>
                m "<li" __md_put
                b.first@ let first:__Node in
                    first and-if first.kind@ __Block.para == end and-if m first __md_of __md_task end if m " class=\"task\"" __md_put end
                    m '>' __md_putc
                    first and-if first.kind@ __Block.para != b.up@ __Node.tight@ not or end if m '\n' __md_putc end
                end
                m __md_enter
            [__Block.para] => m b __md_put_para
            [__Block.heading] => m b __md_put_heading
            [__Block.code] => m b __md_put_code_block
            [__Block.html] => m m b __md_of rtrim __md_put_html m __md_cr
            [__Block.rule] => m "<hr>\n" __md_put
            [__Block.table] => m b __md_put_table
            [_] =>
        end
    end
end

[*, m:__Md | b:__Node] -> [*]
word __md_put_end
    let m:__Md b:__Node in
        b.kind@ match
            [__Block.quote] => m __md_leave drop m __md_cr m "</blockquote>\n" __md_put
            [__Block.list] => m b.level@ if "</ol>\n" else "</ul>\n" end __md_put
            [__Block.item] => m __md_leave drop m "</li>\n" __md_put
            [_] =>
        end
    end
end

# The HTML of the blocks in the one given.
[*, m:__Md | root:__Node] -> [*]
word __md_put_blocks
    let m:__Md root:__Node in
        root.first@ let b:__Node in
            while b do
                m b __md_put_start
                b.first@ b.kind@ __Block.foot != and if b.first@ b! continue end
                begin
                    m b __md_put_end
                    b.next@ if b.next@ b! break end
                    b.up@ b!
                    b root == if ret end
                again
            end
        end
    end
end

# The footnotes that were used, in the order of their numbers; one can use more of them.
[* | m:__Md] -> [*]
word __md_put_notes
    let m:__Md in
        m.notes@ 0 == if ret end
        m __md_block
        m "<ol>\n" __md_put
        m.notes@ let note:__Note in
            while note do
                note.node@ let foot:__Node in
                    note.number@ foot.number!
                    m "<li id=\"doc-note:" __md_put m.out@ note.number@ strbuf_append_int drop m "\">\n" __md_put
                    m __md_enter
                    m foot __md_put_blocks
                    foot.last@ and-if foot.last@ __Node.kind@ __Block.para == end not if m __md_block m foot __md_put_back end
                    m __md_leave drop
                    m __md_cr
                    m "</li>\n" __md_put
                end
                note.next@ note!
            end
        end
        m "</ol>\n" __md_put
    end
end

# ---------------------------------------------------------------------------
#  The whole
# ---------------------------------------------------------------------------

# The text with \n at all its lines' ends, and U+FFFD for NULs and bytes that are no UTF-8.
[*, m:__Md | s:str] -> [* | s:str]
word __md_well_formed
    let m:__Md s:str in
        s "\xef\xbb\xbf" starts_with? if s.ptr 3 + s.len 3 - s! end
        s 0 index_of_byte 0 < s '\r' index_of_byte 0 < and and-if s utf8_valid? end if s ret end
        s.len 16 + strbuf_new let sb in
            sb m.clean!
            while s.len 0 > do
                s.ptr u8@ let c in
                    c '\r' == if
                        sb '\n' strbuf_append_char drop
                        s.len 1 > and-if s.ptr 1 + u8@ '\n' == end if 2 else 1 end
                    elif c 1 - 127 u< if sb c strbuf_append_char drop 1
                    else
                        s utf8_decode let cp n in
                            sb cp if cp else 0xfffd end strbuf_append_utf8 drop
                            n
                        end
                    end
                    let n in s.ptr n + s.len n - s! end
                end
            end
            sb strbuf_str
        end
    end
end

[* | m:__Md] -> [*]
word __md_free
    let m:__Md in
        m.clean@ if m.clean@ strbuf_free end
        m.text@ strbuf_free m.plain@ strbuf_free
        m.out@ if m.out@ strbuf_free end
        m.brief@ arena_free
        m.arena@ arena_free
    end
end

const __MD_LONGEST 0x20000000

# What the names' hashes are made with, for all texts of the program: nobody outside knows it.
global __md_k0
global __md_k1

# The Markdown as HTML to put in a page; o may be 0.  Free it with str_free.  (Of a text over
# 512 MB only the start is read.)
[*, text:str | o:Markdown] -> [* | own html:str]
word markdown_html
    65536 arena_new dup 0 == if "markdown: out of memory" die end
    let text:str o:Markdown arena in
        # (places in it are 32 bits)
        text.len __MD_LONGEST min text.len!
        arena __Md.size arena_zalloc as __Md let m:__Md in
            arena m.arena!
            text.len 2 * 64 + strbuf_new m.out!
            text.len 64 + strbuf_new m.text!
            256 strbuf_new m.plain!
            8192 arena_new_heap dup 0 == if "markdown: out of memory" die end m.brief!
            defer m __md_free end
            o if o else m Markdown.size __md_new as Markdown end m.opts!
            # (names a stranger chooses must not all fall in one slot)
            __md_k0 @ 0 == if rng_entropy __md_k1! rng_entropy 1 bor __md_k0! end
            __md_k0 @ m.k0! __md_k1 @ m.k1!
            64 while dup text.len 16 / < over 131072 < and do 2 * end
            dup 1 - m.mask! m swap cells __md_new m.slots!
            m __MD_TICKS cells __md_room m.ticks! __MD_TICKS m.ticks_n!
            m __MD_PAIRS cells __md_new m.pairs!
            text.len 8 * 65536 + m.fuel!
            text.len 100000 + m.spend!
            text.len 10000 + m.cells!
            m m text __md_well_formed __md_blocks
            m __md_enter
            m m.doc@ __md_put_blocks
            m __md_leave drop m __md_enter
            m __md_put_notes
            m __md_leave drop
            m.out@ 0 m.out! strbuf_detach
        end
    end
end
must-use
