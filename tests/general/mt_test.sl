# mt.sl: the Mersenne Twister gives Python's random sequence for a seed.
import stdlib.sl
import rand.sl
import float.sl
import arr.sl
import hma.sl
import mt.sl
word main
  12345 mt_new
  5 for dup mt_random 17 f>str_g puts end
  dup 32 mt_getrandbits puti cr dup 64 mt_getrandbits puti cr dup 40 mt_getrandbits puti cr dup 1 mt_getrandbits puti cr
  10 for dup 1 7 mt_randint puti 32 putc end cr
  dup 1000000007 mt_randbelow puti cr dup 1 mt_randbelow puti cr
  [ 0 1 2 3 4 5 6 7 8 9 ] with l in dup l @ arr_data 10 mt_shuffle l @ arr_put l @ arr_free end
  dup 0 mt_seed dup mt_random 17 f>str_g puts
  dup 18446744073 mt_seed dup mt_random 17 f>str_g puts
  dup -5 mt_seed dup mt_random 17 f>str_g puts
  mt_free 0
end
