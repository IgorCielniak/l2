# url - splitting URLs and query strings
#
#   "http://user@example.com:8080/a/b?x=1&y=2#top" url_parse
#   dup url_host puts  dup url_port puti  dup url_path puts
#   dup url_query "y" query_get drop puts                # 2
#   url_free
#
# url_parse splits a URL (RFC 3986) into scheme, user info, host, port,
# path, query and fragment.  The parts are pieces of the text given, which
# must outlive the url; they are not percent-decoded (url_decode in
# encoding.sl does that).  A part that is absent is empty; a relative
# reference such as "/a?x" or "page.html" has only the parts it shows.

import stdlib.sl
import hma.sl
import str.sl

# Layout (cells): [0] scheme, [16] user info, [32] host, [48] path,
# [64] query, [80] fragment (addr len each), [96] port (-1: none).

#__url_part [*, url:ptr | offset:int] -> [*, addr:ptr | len:int]
word __url_part + dup @ swap 8 + @ end

#__url_set [*, url:ptr, offset:int, addr:ptr | len:int] -> [*]
word __url_set
    let url off a n in url off + a ! url off + 8 + n ! end
end

#url_scheme [* | url:ptr] -> [*, addr:ptr | len:int]
# "http" for http://..., without the ':'.
word url_scheme 0 __url_part end

#url_user [* | url:ptr] -> [*, addr:ptr | len:int]
# The user info before '@' in the authority ("user:password").
word url_user 16 __url_part end

#url_host [* | url:ptr] -> [*, addr:ptr | len:int]
# The host name or address (an IPv6 address without its brackets).
word url_host 32 __url_part end

#url_path [* | url:ptr] -> [*, addr:ptr | len:int]
# The path, "/" included ("" for "http://host").
word url_path 48 __url_part end

#url_query [* | url:ptr] -> [*, addr:ptr | len:int]
# The query, without the '?'.
word url_query 64 __url_part end

#url_fragment [* | url:ptr] -> [*, addr:ptr | len:int]
# The fragment, without the '#'.
word url_fragment 80 __url_part end

#url_port [* | url:ptr] -> [* | port:int]
# The port given, else the scheme's own (http and ws 80, https and wss
# 443, ftp 21), else -1.
word url_port
    dup 96 + @ dup 0 >= if nip ret end drop
    url_scheme
    let s n in
        s n "http" streq_ci s n "ws" streq_ci or if 80 ret end
        s n "https" streq_ci s n "wss" streq_ci or if 443 ret end
        s n "ftp" streq_ci if 21 else -1 end
    end
end

#url_free [* | url:ptr] -> [*]
word url_free hfree end

#__url_scheme_len [*, addr:ptr | len:int] -> [* | n:int]
# The length of the scheme the text starts with (a letter, then letters,
# digits, + - and ., then ':'), or 0.
word __url_scheme_len
    let a n in
        n 0 == if 0 ret end
        a u8@ 32 bor dup 97 >= swap 122 <= and not if 0 ret end
        1
        while dup n < do
            a over + u8@
            dup 58 == if drop ret end
            dup 32 bor dup 97 >= swap 122 <= and
            over 48 - 10 u< or
            over 43 == or over 45 == or swap 46 == or
            not if drop 0 ret end
            1 +
        end
        drop 0
    end
end

#url_parse [*, addr:ptr | len:int] -> [* | own url:ptr]
# Splits a URL (or a relative reference): a new url (free it with
# url_free), or 0 when its port is not a number from 0 to 65535 or an
# IPv6 host lacks its ']'.
word url_parse
    let a n in
        104 halloc dup 104 memzero dup 96 + -1 !
        0
        with url i in
            a n __url_scheme_len
            dup if url @ 0 a 3 pick __url_set 1 + i swap ! else drop end
            # the authority: after //, up to / ? or #
            i @ 2 + n <= if a i @ + u8@ 47 == a i @ + 1 + u8@ 47 == and else 0 end if
                i 2 +!
                i @
                while dup n < if a over + u8@ dup 47 != over 63 != and swap 35 != and else 0 end do 1 + end
                let e in
                    # user info: up to the last '@'
                    a i @ + e i @ - 64 last_index_of_byte
                    dup 0 >= if
                        url @ 16 a i @ + 3 pick __url_set
                        i swap 1 + +!
                    else drop end
                    i @ e < if a i @ + u8@ 91 == else 0 end if
                        a i @ + e i @ - 93 index_of_byte
                        dup 0 < if drop url @ hfree 0 ret end
                        url @ 32 a i @ + 1 + 3 pick 1 - __url_set
                        1 + i swap +!
                        i @ e < if a i @ + u8@ 58 != if url @ hfree 0 ret end end
                    else
                        a i @ + e i @ - 58 index_of_byte
                        dup 0 < if drop e i @ - end
                        url @ 32 a i @ + 3 pick __url_set
                        i swap +!
                    end
                    # :port
                    i @ e < if
                        i 1 +!
                        i @ e < if
                            0
                            while i @ e < do
                                a i @ + u8@ 48 - dup 10 u< not if 2drop url @ hfree 0 ret end
                                swap 10 * +
                                dup 65535 > if drop url @ hfree 0 ret end
                                i 1 +!
                            end
                            url @ 96 + swap !
                        end
                    end
                    i e !
                end
            end
            # the path, up to ? or #
            i @
            while dup n < if a over + u8@ dup 63 != swap 35 != and else 0 end do 1 + end
            url @ 48 a i @ + 3 pick i @ - __url_set
            i swap !
            i @ n < if a i @ + u8@ 63 == else 0 end if
                i 1 +!
                i @
                while dup n < if a over + u8@ 35 != else 0 end do 1 + end
                url @ 64 a i @ + 3 pick i @ - __url_set
                i swap !
            end
            i @ n < if
                url @ 80 a i @ + 1 + n i @ - 1 - __url_set
            end
            url @
        end
    end
end
must-use

#query_get [*, query_addr:ptr, query_len:int, key_addr:ptr | key_len:int] -> [*, addr:ptr, len:int | found:flag]
# The value of the first key=value pair with the key in a query string
# ("a=1&b=2"; ; separates pairs too), not percent-decoded: "" for a key
# with no '='; 0 0 0 when the key is not there.
word query_get
    let q qn k kn in
        0
        with i in
            while i @ qn <= do
                # the pair runs to the next & or ;
                i @
                while dup qn < if q over + u8@ dup 38 != swap 59 != and else 0 end do 1 + end
                let e in
                    q i @ + e i @ -
                    let pa pn in
                        pn if
                            pa pn 61 index_of_byte dup 0 < if drop pn end
                            let eq in
                                pa eq k kn streq if
                                    eq pn < if pa eq + 1 + pn eq - 1 - else pa pn + 0 end
                                    1 ret
                                end
                            end
                        end
                    end
                    i e 1 + !
                end
            end
            0 0 0
        end
    end
end

#url_query_get [*, url:ptr, key_addr:ptr | key_len:int] -> [*, addr:ptr, len:int | found:flag]
# query_get on the url's query.
word url_query_get
    rot url_query 2swap query_get
end
