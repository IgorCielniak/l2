# till - the till of a small cafe
#
# Reads orders from standard input, one a line, and prints the receipt:
#
#   2 coffee milk,sugar
#   1 cake
#
# The sales are also added to a file with C's stdio: till.log, or the file
# named by the first argument.  A bad line is reported and skipped; the exit
# status is the number of bad lines.
#
# The program of docs/tutorials/kinds.md.
#
#   l2 run examples/tutorials/till.sl -- /tmp/till.log < examples/tutorials/till.stdin

import stdlib.sl
import str.sl
import bufio.sl
import enum.sl
import gvars.sl

kind Cents int
kind Count int

enum Item coffee tea cake end
bits Extra milk sugar takeaway end

# A FILE of C's stdio: an address L2 never looks behind.
kind File ptr

extern File *fopen(const char *path, const char *mode)
extern int fprintf(File *f, const char *format, ...)
extern int fclose(File *f)

#cents-print [* | c:Cents] -> [*]
# As 2.50.
word cents-print
  let c in
    c 100 / as int puti '.' putc
    c 100 % let rest in
      rest 10 < if '0' putc end
      rest as int puti
    end
  end
end

#price [* | item:Item] -> [* | c:Cents]
word price
  match
    [Item.coffee] => 250 as Cents
    [Item.tea] => 200 as Cents
    [Item.cake] => 320 as Cents
  end
end

#extras-price [* | e:Extra] -> [* | c:Cents]
# Milk costs 30, a cup to take away 20; sugar is free.
word extras-price
  let e in
    0 as Cents
    e Extra.milk band if 30 + end
    e Extra.takeaway band if 20 + end
  end
end

#line-price [*, n:Count, item:Item | e:Extra] -> [* | c:Cents]
word line-price
  extras-price swap price +       #: [*, n:Count | each:Cents]
  as int swap as int * as Cents
end

#item-named [* | name:str] -> [*, item:Item | ok:flag]
word item-named
  let name:str in
    Item.count for i in
      i as Item Item.name name streq if i as Item 1 ret end
    end
  end
  Item.coffee 0
end

#extra-named [* | name:str] -> [* | e:Extra]
# The extra's bit, or 0 for a name that is none.
word extra-named
  let name:str in
    Extra.count for i in
      i Extra.bit name streq if as Extra ret end
      drop
    end
  end
  0 as Extra
end

#extras-named [* | names:str] -> [*, e:Extra | ok:flag]
# The extras of a list with commas; an empty list has none.
word extras-named
  0 as Extra let rest:str all in
    while rest.len do
      rest ',' str_cut drop rest!
      extra-named dup 0 == if 0 ret end
      all bor all!
    end
    all 1
  end
end

global total
global log

#sell [*, n:Count, item:Item | e:Extra] -> [*]
# Prints the order's line, adds it to the total and to the log.
word sell
  let n item e in
    n item e line-price let price in
      n as int puti ' ' putc item Item.name write_buf
      e if " with " write_buf e Extra.name write_buf end
      "  " write_buf price cents-print cr
      price total+!
      log @ as File "%ld %s %ld\n" drop n item Item.name drop price 3 fprintf drop
    end
  end
end

#order [* | line:str] -> [* | ok:flag]
# One order: a count, an item and maybe extras.
word order
  ' ' str_cut drop let count:str rest:str in
    count parse_int not if drop 0 ret end as Count
    rest ' ' str_cut drop let name:str extras:str in
      name item-named not if 2drop 0 ret end
      extras extras-named not if 2drop drop 0 ret end
      sell 1
    end
  end
end

word main
  argc 1 > if 1 argv@ else "till.log" drop end
  "a" drop fopen log!
  log @ 0 == if "till: cannot open the log" eputs 2 ret end
  0 0 0 4096 br_new let bad number reader in
    defer reader br_free log @ as File fclose drop end
    while reader br_line do
      number 1 + number!
      order not if
        "line " write_buf number puti ": not an order" puts
        bad 1 + bad!
      end
    end
    2drop
    "total " write_buf total @ as Cents cents-print cr
    bad
  end
end
