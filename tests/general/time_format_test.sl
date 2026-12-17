# time.sl: strbuf_append_time's conversions (as Python's strftime) at several times and offsets.
import stdlib.sl
import strbuf.sl
import math.sl
import time.sl
word fmt with f fn t off in 64 strbuf_new f @ fn @ t @ off @ strbuf_append_time strbuf_detach 2dup puts str_free end end
word main
  "%Y-%m-%d %H:%M:%S|%y|%e|%I %p|%j|%s|%a %A|%b %B|%u %w|%z %:z|%F %T %R|%%|%q|%" 
  with f fn in
    f @ fn @ 0 0 fmt
    f @ fn @ 1781690400 3600 fmt
    f @ fn @ 1781690400 -19800 fmt
    f @ fn @ 951782400 0 fmt
    f @ fn @ -86401 0 fmt
    f @ fn @ 1735689599 0 fmt
  end
  0
end
