# time.sl: rfc3339 and iso8601>unix (dates, times, fractions, offsets; bad text and out-of-range fields).
import stdlib.sl
import strbuf.sl
import math.sl
import arr.sl
import time.sl
word p 2dup puts iso8601>unix puti 32 putc puti cr end
word main
  1781690400 0 rfc3339 2dup puts str_free 1781690400 3600 rfc3339 2dup puts str_free 1781690400 -16200 rfc3339 2dup puts str_free
  # (text with no memory behind it: no byte past its end is read)
  0 0 iso8601>unix puti puti cr
  "2026-06-17" p "2026-06-17T10:00:00Z" p "2026-06-17t10:00:00.123456+01:00" p "2026-06-17 10:00-0530" p "2026-06-17T10:00:00+05" p
  "1969-12-31T23:59:59Z" p "2024-02-29T00:00:00Z" p
  "2023-02-29T00:00:00Z" p "2026-13-01" p "2026-06-17X10:00" p "2026-06-17T25:00" p "2026-06-17T10:00:00Zjunk" p "2026-06-17T10:00:00." p "2026-6-17" p
  0
end
