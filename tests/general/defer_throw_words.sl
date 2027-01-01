# The code that a throw runs for the defers of a scope is a word of its own where the
# word has a loop or at -O3: the locals it reads and those it changes, scopes in scopes,
# loops around one and in one, a match, a loop that throws itself (foreach over a generator).
import stdlib.sl
import str.sl
import strbuf.sl
import dyn_arr.sl
import fmt.sl
import gen.sl
import except.sl

[* | n:int] -> [*]
word boom dup 3 == if "boom" throw_msg end drop end
[* | n:int] -> [* | s:int]
word c1 let n in 800 alloc let p in defer p 800 free "freed " puts n puti cr end 0 100 for i in i + n boom end end end end
[* | n:int] -> [* | s:int]
word c2 let n in 0 let s in defer "one " puts s puti cr end defer "two " puts n puti cr end 10 for i in i s+! i n == if n boom end end s end end end
[* | n:int] -> [* | s:int]
word c3 let n in
  0 let s in
    8 da_new let d in defer "da " puts d da_len puti cr d da_free end
      10 for i in d i da_push d! 1 s+! n i * boom end
      n 5 == if 7 ret end
      n 1 > if defer "inner " puts s puti cr end n boom end
      s
    end
  end
end end
[* | n:int] -> [*]
word tr let n in
  try n c1 puti cr catch drop "caught c1" puts cr end
  try n c2 puti cr catch drop "caught c2" puts cr end
  try n c3 puti cr catch drop "caught c3" puts cr end
end end

# in a clause of a match
[* | k:int] -> [* | int]
word keys let key in
  key match
    ['/'] => 1
    ['i'] => 2
    ['r'] => "abc" str_copy let p n in defer p n str_free end p n str_copy str_free 3 end
    [27] => 4
    [_] => 5
  end
end end

[* | n:int] -> [*]
word boom3 3 == if -7 throw end end
# the index of loops around the scope, in it and in its defer
[* | k:int] -> [* | s:int]
word t1 0 let k s in
  2 for a in
    3 for b in
      a b + let c in
        defer a 100 * b + c + k + s+! end
        4 for d in d b * a + s+! end
        b 1 == if continue end
        k boom3
        a b * s+!
      end
    end
  end
  s
end end
# an unnamed loop, its counter with r@, and cells kept by hand
[* | k:int] -> [* | s:int]
word t2 0 let k s in
  40 >r
  3 for
    k let c in
      defer c s+! end
      2 for r@ s+! end
      c boom3
    end
    r@ s+!
  end
  r> s + end end
[* | k:int] -> [* | s:int]
word t3 0 let k s in
  5 for x in
    while x 2 > do
      k x + let c in defer x c + s+! end x s+! c 0 * boom3 x 3 == if break end break end
    end
  end
  s end end
[* | k:int] -> [*]
word show let k in
  try k t1 puti cr catch puti cr end
  try k t2 puti cr catch puti cr end
  try k t3 puti cr catch puti cr end
end end

# the loop is what throws
[*] -> [*]
word three 3 for i in i 2 == if 9 throw end i gen_yield end end
[*] -> [*]
word pulled
    "x" str_copy let p n in
        defer p n str_free "freed" puts cr end
        &three gen_new let g in
            defer g gen_free end
            g foreach puti cr end
        end
    end
end

word main
    0 tr 1 tr 2 tr 3 tr 5 tr
    'r' 'i' keys puti cr keys puti cr
    2 show 3 show 0 show
    try pulled catch puti cr end
    0
end
