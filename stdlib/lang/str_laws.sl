# lang/str_laws - laws (law.sl) for the words of texts and output: opt-in
#
#   import lang/str_laws.sl
#
# or, with the source as it is, l2s -p ./stdlib/lang/str_laws.sl app.sl.  The
# program's own words then do with one word what they did with two:
# comparisons that only ask for equality compare the lengths first, a list
# that is only counted is not made, and a number printed is not made a text.
# `l2 fuzz --laws stdlib/lang/str_laws.sl` tests them.  A left side that made memory
# nobody freed makes less of it here.
#
# None of them drops a word that writes.  `-p law=cost` tells how often they
# were used; docs/reference/laws.md has what they bring, which is little for
# most programs.

import ../stdlib.sl
import ../str.sl
import law.sl

# Equality needs no order.
law strcmp 0 == => streq
law strcmp 0 != => streq not
law strcasecmp 0 == => streq_ci
law strcasecmp 0 != => streq_ci not

# The parts, only counted.
law split strlist_len => count_of 1 +
law split_char strlist_len => count_byte 1 +

# A number, only printed.
law [* | n:int] int>str write_buf => puti
law [* | n:int] int>str puts => putiln

# Done already.
law trim trim => trim
law trim ltrim => trim
law trim rtrim => trim
law ltrim ltrim => ltrim
law rtrim rtrim => rtrim

# One copy is enough.
law str_copy to_upper => to_upper
law str_copy to_lower => to_lower
law to_upper to_upper => to_upper
law to_lower to_lower => to_lower
law to_upper to_lower => to_lower
law to_lower to_upper => to_upper
law to_upper str_copy => to_upper
law to_lower str_copy => to_lower
