# invoice - prints an aligned invoice from lines of text
#
# Each line of the input is  NAME ; QUANTITY ; PRICE  with the price in
# units and hundredths ("12.50").  Blank lines and lines starting with # are
# skipped.  A bad line is reported on stderr, and the exit status is then 1.
#
# The program of docs/tutorials/strings.md.
#
#   l2 run examples/tutorials/invoice.sl < examples/tutorials/invoice.stdin

import stdlib.sl
import str.sl
import strbuf.sl
import fmt.sl
import unicode.sl
import bufio.sl
import gvars.sl

const NAME_WIDTH 16

global line-no
global bad-lines
global total            # in hundredths

#parse-cents [*, addr | len] -> [*, cents | ok]
# "12.50", "12.5" or "12" in hundredths: 1250, 1250, 1200.
word parse-cents
  2dup '-' index_of_byte 0 >= if 2drop 0 0 ret end
  '.' str_cut drop                # the text before and after the point
  let units:str dec:str in
    units parse_int not if 0 ret end
    100 *
    dec.len match
      [0] => 0
      [1] => dec parse_int not if 2drop 0 0 ret end 10 *
      [2] => dec parse_int not if 2drop 0 0 ret end
      [_] => drop 0 0 ret
    end
    + 1
  end
end

#cents>str [* | cents] -> [*, addr | len]
# 1250 is "12.50" (a new string).
word cents>str
  let n in 16 strbuf_new n 2 strbuf_append_fixed strbuf_detach end
end

#put-name [*, addr | len] -> [*]
# The name in NAME_WIDTH columns, cut with "..." when it is longer.
word put-name
  let name:str in
    name str_width NAME_WIDTH <= if
      name write_buf
      NAME_WIDTH name str_width - spaces
    else
      name NAME_WIDTH 3 - utf8_truncate 2dup write_buf "..." write_buf
      str_width NAME_WIDTH 3 - swap - spaces
    end
  end
end

#put-row [*, name, name_len, quantity | cents] -> [*]
# One row: the name, the quantity, the price and the sum.
word put-row
  let name:str quantity cents in
    name put-name
    quantity "%5d" printf
    cents cents>str 2dup "%10s" printf str_free
    cents quantity * cents>str 2dup "%12s\n" printf str_free
  end
end

#bad-line [*, addr | len] -> [*]
# Reports the line on stderr.
word bad-line
  let why:str in
    line-no @ why "line %d: %s\n" eprintf
    1 bad-lines+!
  end
end

#item [*, addr | len] -> [*]
# One line of the input: its row, or why it is bad.
word item
  ';' str_cut drop ';' str_cut drop
  let name:str quantity:str price:str in
    quantity trim parse_int not if drop "bad quantity" bad-line ret end
    price trim parse-cents not if 2drop "bad price" bad-line ret end
    let n cents in
      name trim n cents put-row
      n cents * total+!
    end
  end
end

word main
  "item" "qty" "price" "sum" "%-16s%5s%10s%12s\n" printf
  '-' NAME_WIDTH 27 + rule
  0 4096 br_new
  let reader in
    while reader br_line do
      1 line-no+!
      trim
      let line:str in
        line.len 0 == if continue end
        line "#" starts_with? if continue end
        line item
      end
    end
    2drop
    reader br_free
  end
  '-' NAME_WIDTH 27 + rule
  "total" total @ cents>str
  let sum:str in "%-16s" printf sum "%27s\n" printf sum str_free end
  bad-lines @ 0 >
end

#rule [*, byte | n] -> [*]
# A line of n times the byte.
word rule for dup putc end drop cr end
