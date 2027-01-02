# What web/html.sl, web/http_head.sl, web/hpack.sl and web/qpack.sl make of many texts put together at
# random: one number for all of it, which stays the same however they work inside.  The texts end at a
# page that cannot be read.

import stdlib.sl
import str.sl
import strbuf.sl
import hma.sl
import hash.sl
import web/html.sl
import web/http_head.sl
import web/hpack.sl
import web/qpack.sl
import arena.sl
import lang/short_circuit.sl

global sum
global buf
global h:HttpHead
[* | s:str] -> [*]
word note let s:str in sum sum @ 31 * s.len + s fnv1a64 bxor ! end end wrapping
[* | n:int] -> [*]
word noten let n in sum sum @ 1000003 * n + ! end end wrapping

# A page's end: reading past the text faults
global edge
global seed
[* | n:int] -> [* | k:int]
word rnd let n in seed seed @ 6364136223846793005 * 1442695040888963407 + ! seed @ 33 shr 0x7fffffff band n % end end wrapping

[*, chars:str | n:int] -> [* | s:str]
word made
  let chars:str n in
    edge @ n - let p in
      n for i in p i + chars.ptr chars.len rnd + u8@ u8! end
      p n
    end
  end
end
global T1:HpackTable
global T2:HpackTable
global rd:HpackReader
global mem
const MIX "abcXYZ019-._~<>&\"'/:@!$*+,;=%?#&()[] \t\n\r\x7f\x80\xff\xc3\xa9"
[* | status:int] -> [*]
word told
  let st in
    st noten
    st 200 == if
      h@ let h:HttpHead in
        h.method@ note h.target@ note h.path@ note h.query@ note h.host@ note h.minor@ noten h.bytes@ noten h.length@ noten
        h.chunked@ noten h.keep@ noten h.expects@ noten h.count@ noten
        h.count@ for i in i h.fields[] let f:HttpField in f.name@ note f.value@ note end end
      end
    end
  end
end
[* | i:int] -> [* | s:str]
word piece
  match
    [0] => "GET / HTTP/1.1\r\n" [1] => "GET /a/b?c=d&e HTTP/1.0\r\n" [2] => "Host: a.b:80\r\n" [3] => "Content-Length: 12\r\n"
    [4] => "Transfer-Encoding: chunked\r\n" [5] => "Connection: close\r\n" [6] => "connection: keep-alive, x\r\n" [7] => "Connection: a , Close\r\n"
    [8] => "Expect: 100-continue\r\n" [9] => "expect: no\r\n" [10] => "X-Long-Header-Name-With-Many: \t some value, with things in it; and more \t \r\n"
    [11] => "\r\n" [12] => "Bad Name: x\r\n" [13] => "X:\r\n" [14] => ": x\r\n" [15] => "X1_2^|~: \x80\xff abc\r\n" [16] => "HOST:\tc\r\n"
    [17] => "POST http://h.i/x HTTP/1.1\r\n" [18] => "OPTIONS * HTTP/1.1\r\n" [19] => "Content-Length: 1x\r\n" [20] => "X: a\x01b\r\n" [21] => "X: a\tb\r\n"
    [22] => "X: a\rb\r\n" [23] => "nocolon\r\n" [24] => "Host: \r\n" [25] => "Host: a b\r\n" [26] => "Content-Lengtx: 4\r\n" [27] => "Transfer-Encoding: gzip\r\n"
    [28] => "GET /\x80 HTTP/1.1\r\n" [29] => " X: folded\r\n" [30] => "X: y\n" [31] => "abcdefghijklmnop: q\r\n" [32] => "abcdefghijklmnopq-: q\r\n" [33] => "A@b: 1\r\n" [34] => "GET /a#b HTTP/1.1\r\n"
    [_] => "Accept: */*\r\n"
  end
end
[* | i:int] -> [* | s:str]
word nm
  match
    [0] => ":status" [1] => "content-type" [2] => "server" [3] => "cookie" [4] => "x-abc" [5] => "" [6] => ":path" [7] => "accept" [8] => "x-frame-options"
    [9] => "strict-transport-security" [10] => "set-cookie" [11] => "vary" [12] => "etag" [13] => "access-control-allow-headers" [_] => "abcdefgh-:x" 9 rnd made str_copy
  end
end
[* | i:int] -> [* | s:str]
word vl
  match
    [0] => "200" [1] => "text/html; charset=utf-8" [2] => "404" [3] => "" [4] => "/" [5] => "gzip, deflate" [6] => "deny" [7] => "sameorigin" [8] => "accept-encoding" [9] => "origin"
    [10] => "max-age=31536000; includesubdomains" [11] => "*" [12] => "content-type" [13] => MIX 40 rnd made [14] => "abcdefghijklmnopqrstuvwxyz0123456789-=;/ ABCDEFGH%." 200 rnd made
    [15] => "\x00\x01\x02\xff\xfe\xf0{}~^|<>\\" 30 rnd made [_] => "abcdef 012" 12 rnd made
  end
end
[* | q:bool] -> [*]
word unpack
  rd@ let q r:HpackReader in
    mem @ arena_reset drop mem @ r.memory! 1500 rnd r.most! 0 r.much! 0 r.wrong! 0 r.taken! 0 r.begun! T2@ r.table!
    q if r qpack_open end
    while q if r qpack_next else r hpack_next end do r.name@ note r.value@ note end
    r.much@ noten r.wrong@ noten
  end
end
[*] -> [*]
word headers-packed
  12345 seed! 4096 hpack_new T1! 4096 hpack_new T2! 65536 arena_new mem! HpackReader.size halloc as HpackReader rd! rd@ HpackReader.size memzero
  2000 for
    100 strbuf_new 1 200 strbuf_new qpack_begin let b go c in
      20 rnd 0 == if T1@ 5000 rnd hpack_limit end
      6 rnd 1 + for
        16 rnd nm let n:str in 17 rnd vl let v:str in
          3 rnd as HpackKeep let k in T1@ b n v k hpack_put b! c n v k qpack_put c! end
        end end
      end
      b strbuf_str note c strbuf_str note
      rd@ b strbuf_str HpackReader.text! 0 unpack
      rd@ c strbuf_str HpackReader.text! 1 unpack
      # damaged
      c strbuf_len 0 > if 3 for c strbuf_str rnd + 256 rnd u8! end rd@ c strbuf_str HpackReader.text! 1 unpack end
      b strbuf_free c strbuf_free
    end
  end
  sum @ puti 10 putc
  # noise
  10000 for
    edge @ 40 rnd - let p in
      edge @ p - for i in p i + 256 rnd u8! end
      rd@ p edge @ p - HpackReader.text! 1 unpack
      rd@ p edge @ p - HpackReader.text! 0 unpack
      T2@ HpackTable.count@ noten
    end
  end
  sum @ puti 10 putc
  mem @ arena_free
end

word main
  69632 alloc 65536 + edge! edge @ 4096 0 syscall.mprotect drop
  100 strbuf_new buf! HttpHead.size halloc as HttpHead h! 12345 seed!
  3000 for
    MIX 90 rnd made let s:str in
      buf @ strbuf_reset drop
      s buf @ html_text s buf @ html_url_path s buf @ html_url_part s buf @ html_url
      buf @ strbuf_str note
      s http_token? noten s http_value? noten
    end
  end
  sum @ puti 10 putc
  # long texts, and one in the buffer itself
  200 for
    "abcdefgh <ijklmnop> qrstuvwxyz & 0123456789 ______________________________________________________________________" 3000 rnd made let s:str in
      20 strbuf_new let b in s b html_text b strbuf_str note b strbuf_free end
    end
  end
  20 strbuf_new let b in b "0123456789abc" strbuf_append drop 6 for b strbuf_str b html_text end b strbuf_str note b strbuf_free end
  sum @ puti 10 putc
  # heads
  200 strbuf_new let b in
    10000 for
      b strbuf_reset drop
      b 10 rnd if 5 rnd match [0] => 1 [1] => 17 [2] => 18 [_] => 0 end else 40 rnd end piece strbuf_append drop
      b 10 rnd if 2 else 40 rnd end piece strbuf_append drop
      7 rnd for b 4 rnd if 10 3 rnd - 10 rnd - 8 rnd + 0 max else 40 rnd end piece strbuf_append drop end
      b "\r\n" strbuf_append drop
      20 rnd 0 == if b strbuf_str rnd + MIX rnd + u8@ u8! end
      b strbuf_str let s:str in
        edge @ s.len - dup s memcpy 2drop let q in q s.len end s!
        h@ s http_head_parse told
      end
      h@ "connection" http_head_field noten note
      h@ "x" "a" http_head_lists? noten
    end
  end
  sum @ puti 10 putc
  # many fields
  70 for n in
    2000 strbuf_new let b in
      b "GET / HTTP/1.1\r\nHost: a\r\n" strbuf_append drop n for b "A: b\r\n" strbuf_append drop end b "\r\n" strbuf_append drop
      h@ b strbuf_str http_head_parse told b strbuf_free
    end
  end
  sum @ puti 10 putc
  # pieces
  5000 for
    h@ "GET" MIX 20 rnd made http_head_start let st in
      st noten
      st 200 == if
        5 rnd for h@ "abcHost-: Connection" 12 rnd made str_copy let a:str in a MIX 12 rnd made http_head_add noten a str_free end end
        h@ http_head_ready told
      end
    end
  end
  sum @ puti 10 putc
  headers-packed
  edge @ 65536 - 69632 free
  0
end
