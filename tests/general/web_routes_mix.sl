# Which line of `routes` answers, for lines that overlap in every way and addresses put together at random:
# one number for all answers.

import stdlib.sl
import str.sl
import strbuf.sl
import hma.sl
import hash.sl
import arena.sl
import web/html.sl
import web/http_head.sl
import web/server.sl
import web/routes.sl
import except.sl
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
[*, x:HttpExchange | v0:int] -> [*] word r0 let x:HttpExchange v0:int in 0 noten v0 noten end end
[* | x:HttpExchange] -> [*] word r1 let x:HttpExchange in 1 noten  end end
[*, x:HttpExchange, v0:str, v1:str | v2:str] -> [*] word r2 let x:HttpExchange v0:str v1:str v2:str in 2 noten v0 note v1 note v2 note end end
[* | x:HttpExchange] -> [*] word r3 let x:HttpExchange in 3 noten  end end
[*, x:HttpExchange | v0:str] -> [*] word r4 let x:HttpExchange v0:str in 4 noten v0 note end end
[* | x:HttpExchange] -> [*] word r5 let x:HttpExchange in 5 noten  end end
[*, x:HttpExchange, v0:int | v1:int] -> [*] word r6 let x:HttpExchange v0:int v1:int in 6 noten v0 noten v1 noten end end
[*, x:HttpExchange | v0:str] -> [*] word r7 let x:HttpExchange v0:str in 7 noten v0 note end end
[*, x:HttpExchange, v0:str, v1:str | v2:int] -> [*] word r8 let x:HttpExchange v0:str v1:str v2:int in 8 noten v0 note v1 note v2 noten end end
[* | x:HttpExchange] -> [*] word r9 let x:HttpExchange in 9 noten  end end
[*, x:HttpExchange | v0:int] -> [*] word r10 let x:HttpExchange v0:int in 10 noten v0 noten end end
[*, x:HttpExchange | v0:str] -> [*] word r11 let x:HttpExchange v0:str in 11 noten v0 note end end
[* | x:HttpExchange] -> [*] word r12 let x:HttpExchange in 12 noten  end end
[*, x:HttpExchange | v0:int] -> [*] word r13 let x:HttpExchange v0:int in 13 noten v0 noten end end
[* | x:HttpExchange] -> [*] word r14 let x:HttpExchange in 14 noten  end end
[* | x:HttpExchange] -> [*] word r15 let x:HttpExchange in 15 noten  end end
[*, x:HttpExchange | v0:int] -> [*] word r16 let x:HttpExchange v0:int in 16 noten v0 noten end end
[*, x:HttpExchange | v0:str] -> [*] word r17 let x:HttpExchange v0:str in 17 noten v0 note end end
[*, x:HttpExchange | v0:str] -> [*] word r18 let x:HttpExchange v0:str in 18 noten v0 note end end
[*, x:HttpExchange | v0:str] -> [*] word r19 let x:HttpExchange v0:str in 19 noten v0 note end end
[* | x:HttpExchange] -> [*] word r20 let x:HttpExchange in 20 noten  end end
[*, x:HttpExchange | v0:int] -> [*] word r21 let x:HttpExchange v0:int in 21 noten v0 noten end end
[*, x:HttpExchange, v0:str | v1:int] -> [*] word r22 let x:HttpExchange v0:str v1:int in 22 noten v0 note v1 noten end end
[*, x:HttpExchange | v0:str] -> [*] word r23 let x:HttpExchange v0:str in 23 noten v0 note end end
[*, x:HttpExchange, v0:str | v1:str] -> [*] word r24 let x:HttpExchange v0:str v1:str in 24 noten v0 note v1 note end end
[* | x:HttpExchange] -> [*] word r25 let x:HttpExchange in 25 noten  end end
[* | x:HttpExchange] -> [*] word r26 let x:HttpExchange in 26 noten  end end
[*, x:HttpExchange | v0:str] -> [*] word r27 let x:HttpExchange v0:str in 27 noten v0 note end end
[* | x:HttpExchange] -> [*] word r28 drop 28 noten end
[* | x:HttpExchange] -> [*] word r29 drop 29 noten end
[* | x:HttpExchange] -> [*] word r30 drop 30 noten end
[* | x:HttpExchange] -> [*] word r31 drop 31 noten end
[* | x:HttpExchange] -> [*] word r32 drop 32 noten end
[* | x:HttpExchange] -> [*] word r33 drop 33 noten end
[* | x:HttpExchange] -> [*] word r34 drop 34 noten end
[* | x:HttpExchange] -> [*] word r35 drop 35 noten end
[* | x:HttpExchange] -> [*] word r36 drop 36 noten end
[* | x:HttpExchange] -> [*] word r37 drop 37 noten end
[* | x:HttpExchange] -> [*] word r38 drop 38 noten end
[* | x:HttpExchange] -> [*] word r39 drop 39 noten end
[* | x:HttpExchange] -> [*] word r40 drop 40 noten end
[*, x:HttpExchange | v:str] -> [*] word r41 41 noten note drop end
routes site
  PUT /a/{n:int} r0
  GET /long-part-namf/other r1
  POST /{o}/{r}/{s} r2
  GET /a r3
  GET /a/{r...} r4
  PATCH /a/b r5
  GET /{n:int}/{m:int} r6
  GET /a/b/{r...} r7
  GET /{o}/{r}/{n:int} r8
  GET /a/b/c/d r9
  DELETE /{n:int} r10
  GET /a/{s} r11
  GET /f r12
  GET /a/{n:int}/c r13
  GET /a/ r14
  POST /a r15
  GET /a/{n:int} r16
  GET /{a} r17
  DELETE /a/{s} r18
  GET /f/{p...} r19
  GET / r20
  POST /f/{n:int}/x r21
  POST /{o}/b/{n:int} r22
  PUT /{all...} r23
  GET /{o}/{r}/x r24
  GET /long-part-name/other r25
  GET /a/b r26
  GET /{o}/b/c r27
  GET /g1 r28
  GET /g2 r29
  GET /g3 r30
  GET /g4 r31
  GET /ga r32
  GET /gb r33
  GET /a-text-of-more-than-24-bytes-1 r34
  GET /b-text-of-more-than-24-bytes-1 r35
  GET /b-text-of-more-than-24-bytes-2 r36
  GET /same r37
  GET /mesa r38
  GET /G1 r39
  GET /g r40
  GET /g/g1/{v} r41
  GET /g/g2/{v} r41
  GET /g/g3/{v} r41
  GET /g/g4/{v} r41
  GET /g/ga/{v} r41
  GET /g/gb/{v} r41
  GET /g/a-text-of-more-than-24-bytes-1/{v} r41
  GET /g/b-text-of-more-than-24-bytes-1/{v} r41
  GET /g/b-text-of-more-than-24-bytes-2/{v} r41
  GET /g/same/{v} r41
end
global x:HttpExchange
[* | i:int] -> [* | s:str]
word pc match [0] => "a" [1] => "b" [2] => "f" [3] => "c" [4] => "12" [5] => "007" [6] => "0" [7] => "" [8] => "x" [9] => "d" [10] => "long-part-name" [11] => "long-part-namf" [12] => "other"
  [13] => "%61" [14] => "%zz" [15] => "1234567890123456789" [16] => "b%20c" [17] => "g1" [18] => "g2" [19] => "g3" [20] => "g4" [21] => "ga" [22] => "gb" [23] => "a-text-of-more-than-24-bytes-1" [24] => "b-text-of-more-than-24-bytes-1" [25] => "b-text-of-more-than-24-bytes-2" [26] => "same" [27] => "mesa" [28] => "G1" [29] => "g" [30] => "c-text-of-more-than-24-bytes-1" [31] => "g5" [32] => "masse" [33] => "g 1" [_] => "zz" end end
[* | i:int] -> [* | s:str]
word meth match [0] => "GET" [1] => "HEAD" [2] => "POST" [3] => "PUT" [4] => "PATCH" [5] => "DELETE" [6] => "OPTIONS" [_] => "BREW" end end
word main
  12345 seed! HttpExchange.size halloc as HttpExchange x! x@ HttpExchange.size memzero
  x@ HttpHead.size halloc as HttpHead HttpExchange.head! x@ HttpExchange.head@ HttpHead.size memzero
  x@ 4096 arena_new_heap HttpExchange.memory! x@ 100 strbuf_new HttpExchange.headers! x@ 100 strbuf_new HttpExchange.body!
  100 strbuf_new let b in
    30000 for
      b strbuf_reset drop
      1 20 rnd 0 == if drop 35 rnd end 5 rnd max  6 rnd min for b "/" strbuf_append 35 rnd pc strbuf_append drop end
      20 rnd 0 == if b "/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a/a" strbuf_append drop end
      x@ HttpExchange.head@ let h:HttpHead in b strbuf_str h.path! 8 rnd meth h.method! end
      x@ HttpExchange.memory@ arena_reset drop x@ HttpExchange.headers@ strbuf_reset drop x@ HttpExchange.body@ strbuf_reset drop 200 x@ swap HttpExchange.status!
      try x@ site 0 catch err_code end noten
      x@ HttpExchange.status@ noten x@ HttpExchange.headers@ strbuf_str note
    end
  end
  sum @ puti 10 putc 0
end
