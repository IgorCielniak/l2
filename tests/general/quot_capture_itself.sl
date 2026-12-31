# q( &l | BODY ): the body works with the local itself: a list that moves as it grows, a
# struct, a number, a string buffer; in a quotation in it too, by its address or a copy.
import stdlib.sl
import lang/quot.sl
import dyn_arr.sl
import strbuf.sl
struct P
  field x int
  field n P*
end
word main
    1 da_new 0 P.size alloc as P let l:List(P) n p:P in
        5 p.x!
        10 for i in q( &l &n p i | l p da_push l! i n+! 2 n-! p.x@ i + p.x! ) qcall end
        l da_len puti 32 putc n puti 32 putc l 9 da_get let e in e.x@ puti cr end
        p.x@ puti cr p let r in q( &r | 1 r.x+! r.x@ puti cr 0 r! r 0 == puti cr ) qcall r 0 == puti cr end
        q( &n | 7 n! q( n | n 1 + puti cr ) qcall q( &n | 100 n+! ) qcall n puti cr &n @ puti cr ) qcall n puti cr
        16 strbuf_new let sb in 5 for i in q( &sb i | sb i strbuf_append_int " and a longer text" strbuf_append sb! ) qcall end sb strbuf_data sb strbuf_len puts sb strbuf_free end
        l da_free p P.size free
    end 0
end
