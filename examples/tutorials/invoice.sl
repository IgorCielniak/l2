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
import lang/gvars.sl

const NAME_WIDTH 16

global line-no
global bad-lines
global total            # in hundredths

# "12.50", "12.5" or "12" in hundredths: 1250, 1250, 1200.
[*, addr:ptr | len:int] -> [*, cents:int | ok:bool]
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

# 1250 is "12.50" (a new string).
[* | cents:int] -> [*, addr:ptr | len:int]
word cents>str
  let n in 16 strbuf_new n 2 strbuf_append_fixed strbuf_detach end
end

# The name in NAME_WIDTH columns, cut with "..." when it is longer.
[*, addr:ptr | len:int] -> [*]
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

# One row: the name, the quantity, the price and the sum.
[*, name:ptr, name_len:int, quantity:int | cents:int] -> [*]
word put-row
  let name:str quantity cents in
    name put-name
    quantity "%5d" printf
    cents cents>str 2dup "%10s" printf str_free
    cents quantity * cents>str 2dup "%12s\n" printf str_free
  end
end

# Reports the line on stderr.
[*, addr:ptr | len:int] -> [*]
word bad-line
  let why:str in
    line-no @ why "line %d: %s\n" eprintf
    1 bad-lines+!
  end
end

# One line of the input: its row, or why it is bad.
[*, addr:ptr | len:int] -> [*]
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

# A line of n times the byte.
[*, byte:int | n:int] -> [*]
word rule for dup putc end drop cr end
