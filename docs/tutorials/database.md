# A database file

This tutorial builds `runs`, a log of the runs you made: where, how far and how long. It keeps them
in a SQLite database file. You will make tables, write and read rows, find them by an index, and
change many of them in one step that happens as a whole or not at all.

SQLite is the database in most phones and browsers, and its files are documented.
`sqlite/sqlite.sl` reads them and `sqlite/write.sl` writes them, both without SQLite's own
library. Other programs can use the same file, also at the same time.

The whole program is [examples/tutorials/runs.sl](../../examples/tutorials/runs.sl). It uses strings
([strings.md](strings.md)), files ([files.md](files.md)) and `throw` and `catch`
([errors.md](errors.md#throwing)).

## A table and its rows

A database file has *tables*. A table has *columns*, each with a name, and any number of *rows*.
`sq_create` opens a file, and makes it when it is not there. `sq_define` makes a table from a
`CREATE TABLE` statement:

```l2
import stdlib.sl
import fs.sl
import sqlite/write.sl

word main
  "/tmp/runs-" temp_file if "cannot make a file" die end close ignore let path:str in
    path sq_create let db:Sqlite in
      defer db sq_close end
      db "CREATE TABLE run(id INTEGER PRIMARY KEY, route TEXT, km REAL, minutes INT)" sq_define drop
      db "run" sq-insert route:str km:float minutes:int in "park" 5.2 31 end puti cr
      db "run" sq-insert route:str km:float minutes:int in "river" 10.0 58 end puti cr
      db "run" sq_rows sq-each route:str minutes:int in
        route puts
        minutes puti cr
      end
    end
    path unlink ignore
    path str_free
  end
  0
end
```

```output
1
2
park
31
river
58
```

- `sq-insert` takes names of columns and their kinds, as `let` does. The code after `in` leaves a
  value for each. A column that you do not name gets its default, or `NULL`, which is no value.
- `id INTEGER PRIMARY KEY` is the row's number, its *rowid*. When you do not give it, the row gets
  the next number. `sq-insert` leaves it.
- `"run" sq_rows` is a *walk* over all rows, and `sq-each` runs its body for each. It needs only the
  columns that you want, in any order: `:str` for a text, `:float`, and `:int` for the others.
- A text is good until the next row. `str_copy` it to keep it longer.

A name that the table does not have is an error when the program runs. The file is open until
`sq_close`, so `defer` it at once.

### Try it: how far in all

<!-- exercise: distance -->

`distance` shall leave the sum of the kilometers of all runs. The table is `run`, and its column
`km`.

```l2 start
import stdlib.sl
import float.sl
import sqlite/write.sl

[* | db:Sqlite] -> [* | km:float]
word distance
  0.0 let db:Sqlite sum:float in
    # your code goes here
    sum
  end
end
```

```l2 tests
import test.sl
import fs.sl

test "three runs"
  "/tmp/learn-" temp_file 0 assert= close ignore let path:str in
    path sq_create let db:Sqlite in
      db "CREATE TABLE run(id INTEGER PRIMARY KEY, km REAL)" sq_define drop
      db distance 0.0 f== assert-true
      db "run" sq-insert km:float in 5.5 end drop
      db "run" sq-insert km:float in 10.0 end drop
      db "run" sq-insert km:int in 3 end drop
      db distance 18.5 f== assert-true
      db sq_close
    end
    path unlink ignore path str_free
  end
end
```

<details>
<summary>Hints</summary>

1. `db "run" sq_rows` is the walk. `sq-each km:float in ... end` runs its body once for each row.
2. `sum km f+ sum!` adds one. `f+` is the `+` of numbers with a point.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import float.sl
import sqlite/write.sl

[* | db:Sqlite] -> [* | km:float]
word distance
  0.0 let db:Sqlite sum:float in
    db "run" sq_rows sq-each km:float in sum km f+ sum! end
    sum
  end
end
```

Worth keeping: name only the columns you use. The body then says what it needs, and goes on
working when the table gets more of them.

</details>

## One row

A row is found by its rowid, however many there are. `sq_row` is a walk over that one row, or
over none. `sq-update` changes columns of it, and `sq_delete` takes it out. Both leave 1, or 0
when there is no such row:

```l2
import stdlib.sl
import fs.sl
import sqlite/write.sl

[*, db:Sqlite | id:int] -> [*]
word show
  let db:Sqlite id in
    db "run" id sq_row sq-each route:str minutes:int in minutes puti " minutes " write_buf route puts end
  end
end

word main
  "/tmp/runs-" temp_file if "cannot make a file" die end close ignore let path:str in
    path sq_create let db:Sqlite in
      defer db sq_close end
      db "CREATE TABLE run(id INTEGER PRIMARY KEY, route TEXT, minutes INT)" sq_define drop
      db "run" sq-insert route:str minutes:int in "park" 31 end let id in
        db id show
        db "run" id sq-update minutes:int in 30 end puti cr
        db id show
        db "run" id sq_delete puti cr
        db "run" id sq_delete puti cr
        db id show                          # nothing: there is no such row
      end
    end
    path unlink ignore
    path str_free
  end
  0
end
```

```output
31 minutes park
1
30 minutes park
1
0
```

The columns that `sq-update` does not name stay as they are.

### Try it: a counter

<!-- exercise: visit -->

The table `page` counts how often each page was seen, in its column `seen`. `visit` shall add 1
to the row with that id, and leave the new count, or 0 when there is no such page. There is only
the comment yet.

```l2 start
import stdlib.sl
import sqlite/write.sl

[*, db:Sqlite | id:int] -> [* | seen:int]
```

```l2 tests
import test.sl
import fs.sl

test "twice, and a page that is not there"
  "/tmp/learn-" temp_file 0 assert= close ignore let path:str in
    path sq_create let db:Sqlite in
      db "CREATE TABLE page(id INTEGER PRIMARY KEY, name TEXT, seen INT)" sq_define drop
      db "page" sq-insert name:str seen:int in "start" 0 end drop
      db "page" sq-insert name:str seen:int in "help" 41 end drop
      db 1 visit 1 assert=
      db 1 visit 2 assert=
      db 2 visit 42 assert=
      db 3 visit 0 assert=
      db "page" 2 sq_row sq-each name:str seen:int in name "help" assert-str= seen 42 assert= end
      db sq_close
    end
    path unlink ignore path str_free
  end
end
```

<details>
<summary>Hints</summary>

1. Read the row first: `db "page" id sq_row sq-each seen:int in ... end`. When there is no row,
   the body does not run.
2. In the body `db "page" id sq-update seen:int in seen 1 + end drop` writes. A result that is 0
   before the loop and is set in the body is right in both cases.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import sqlite/write.sl

[*, db:Sqlite | id:int] -> [* | seen:int]
word visit
  0 let db:Sqlite id count in
    db "page" id sq_row sq-each seen:int in
      seen 1 + count!
      db "page" id sq-update seen:int in count end drop
    end
    count
  end
end
```

Worth keeping: a walk over no rows is no error. What the word leaves then has to be decided
before it.

</details>

## Rows in order: an index

To find the runs on one route, a program can read all rows and compare. With a million rows that
takes a while. An *index* keeps the rows in the order of some columns, so that finding is a few
steps. It follows every change of the table:

```l2
import stdlib.sl
import fs.sl
import sqlite/write.sl

word main
  "/tmp/runs-" temp_file if "cannot make a file" die end close ignore let path:str in
    path sq_create let db:Sqlite in
      defer db sq_close end
      db "CREATE TABLE run(id INTEGER PRIMARY KEY, route TEXT, minutes INT)" sq_define drop
      db "CREATE INDEX run_route ON run(route, minutes)" sq_define drop
      db "run" sq-insert route:str minutes:int in "park" 31 end drop
      db "run" sq-insert route:str minutes:int in "river" 58 end drop
      db "run" sq-insert route:str minutes:int in "park" 29 end drop
      "park:" puts
      db "run_route" "park" sq_where_text sq-each minutes:int in minutes puti cr end
      "the last in the index:" puts
      db "run_route" sq_rows_by sq_reverse sq-each route:str in route puts break end
    end
    path unlink ignore
    path str_free
  end
  0
end
```

```output
park:
29
31
the last in the index:
river
```

| Walk | The rows |
|---|---|
| `db "run" sq_rows` | of a table, by rowid |
| `db "run_route" sq_rows_by` | of an index's table, in the index's order |
| `db "run_route" "park" sq_where_text` | those whose first column in the index is that text |
| `db "by_age" 7 sq_where_int` | the same for a number |

`run_route` has the routes in order, and for the same route the minutes. So the first row that
`sq_where_text` gives is the fastest. `sq_reverse` turns any walk round. An index makes writing
slower and the file larger: have one for what you look for often.

### Try it: the best time

<!-- exercise: best -->

`best` shall leave the fewest minutes for a route, or -1 when nobody ran it. The table has the index
`run_route` on `(route, minutes)`.

```l2 start
import stdlib.sl
import sqlite/write.sl

[*, db:Sqlite | route:str] -> [* | minutes:int]
```

```l2 tests
import test.sl
import fs.sl

test "best"
  "/tmp/learn-" temp_file 0 assert= close ignore let path:str in
    path sq_create let db:Sqlite in
      db "CREATE TABLE run(id INTEGER PRIMARY KEY, route TEXT, minutes INT)" sq_define drop
      db "CREATE INDEX run_route ON run(route, minutes)" sq_define drop
      db "run" sq-insert route:str minutes:int in "park" 31 end drop
      db "run" sq-insert route:str minutes:int in "river" 58 end drop
      db "run" sq-insert route:str minutes:int in "park" 29 end drop
      db "run" sq-insert route:str minutes:int in "park" 35 end drop
      db "park" best 29 assert=
      db "river" best 58 assert=
      db "moon" best -1 assert=
      # each walk was ended, so the file is free
      db.holds@ 0 assert=
      db sq_close
    end
    path unlink ignore path str_free
  end
end
```

<details>
<summary>Hints</summary>

1. `db "run_route" route sq_where_text` gives the runs on the route, the fastest first. You need
   only the first of them.
2. `ret` in the body of `sq-each` leaves the word, and the walk is ended properly. After the
   loop comes the case without a run.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import sqlite/write.sl

[*, db:Sqlite | route:str] -> [* | minutes:int]
word best
  let db:Sqlite route:str in
    db "run_route" route sq_where_text sq-each minutes:int in minutes ret end
    -1
  end
end
```

Worth keeping: when the index has the right order, the smallest, the last or the newest is one step,
not a loop.

</details>

## All or nothing: transactions

`runs FILE rename park forest` changes many rows. What if the program is stopped in the middle,
or the power fails? Half of the runs would have the old name. A *transaction* prevents that. All
changes between `sq-transaction` and its `end` are in the file together, or none of them:

```l2
import stdlib.sl
import fs.sl
import except.sl
import sqlite/write.sl

word main
  "/tmp/runs-" temp_file if "cannot make a file" die end close ignore let path:str in
    path sq_create let db:Sqlite in
      defer db sq_close end
      db "CREATE TABLE run(id INTEGER PRIMARY KEY, route TEXT NOT NULL)" sq_define drop
      db sq-transaction
        db "run" sq-insert route:str in "park" end drop
        db "run" sq-insert route:str in "river" end drop
      end
      try
        db sq-transaction
          db "run" 1 sq-update route:str in "forest" end drop
          db "run" sq-insert id:int in 7 end drop     # no route: the table does not allow it
        end
      catch let err in
        "not done" puts
        err err_free
      end
      end
      db "run" sq_rows sq-each route:str in route puts end
    end
    path unlink ignore
    path str_free
  end
  0
end
```

```output
not done
park
river
```

The update had worked, but the transaction was left by an error, so it was undone. `break` or
`ret` out of the block keeps the changes.

A write outside of a transaction is one of its own. It waits until the disk has it, which takes
some milliseconds. So transactions also make a program fast: a thousand rows in one take hardly
longer than a single row.

### Try it: from one account to another

<!-- exercise: transfer -->

`transfer` shall move an amount from one account to another, and leave 1. The table does not
know that an account cannot be below 0, so you have to look: when there is not enough, throw an
error with `throw_msg`. The two updates are there. What is missing is that they belong together,
and the test for too little money.

```l2 start
import stdlib.sl
import except.sl
import sqlite/write.sl

[*, db:Sqlite | id:int] -> [* | amount:int]
word balance
  0 let db:Sqlite id sum in
    db "account" id sq_row sq-each amount:int in amount sum! end
    sum
  end
end

[*, db:Sqlite, from:int, to:int | amount:int] -> [*]
word transfer
  let db:Sqlite from to amount in
    db "account" to sq-update amount:int in db to balance amount + end drop
    db "account" from sq-update amount:int in db from balance amount - end drop
  end
end
```

```l2 tests
import test.sl
import fs.sl

test "enough, and too little"
  "/tmp/learn-" temp_file 0 assert= close ignore let path:str in
    path sq_create let db:Sqlite in
      db "CREATE TABLE account(id INTEGER PRIMARY KEY, amount INT)" sq_define drop
      db "account" sq-insert amount:int in 100 end drop
      db "account" sq-insert amount:int in 5 end drop
      db 1 2 30 transfer
      db 1 balance 70 assert=
      db 2 balance 35 assert=
      0 let refused in
        try db 1 2 71 transfer catch err_free 1 refused! end
        refused 1 assert=
      end
      db 1 balance 70 assert=
      db 2 balance 35 assert=
      db 1 2 70 transfer
      db 1 balance 0 assert=
      db sq_close
    end
    path unlink ignore path str_free
  end
end
```

<details>
<summary>Hints</summary>

1. Put both updates in `db sq-transaction ... end`.
2. After them, still in the block, `db from balance 0 < if "not enough" throw_msg end`. The throw
   leaves the block, and both updates are undone.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import except.sl
import sqlite/write.sl

[*, db:Sqlite | id:int] -> [* | amount:int]
word balance
  0 let db:Sqlite id sum in
    db "account" id sq_row sq-each amount:int in amount sum! end
    sum
  end
end

[*, db:Sqlite, from:int, to:int | amount:int] -> [*]
word transfer
  let db:Sqlite from to amount in
    db sq-transaction
      db "account" to sq-update amount:int in db to balance amount + end drop
      db "account" from sq-update amount:int in db from balance amount - end drop
      db from balance 0 < if "not enough" throw_msg end
    end
  end
end
```

Worth keeping: in a transaction you may write first and check after. When the check fails,
throw, and nothing has happened.

</details>

## A table made from a struct

So far the names of the columns were texts, and a wrong one is found when the program runs.
`sqlite/tables.sl` makes the table from a struct, and a word from each query. The compiler then
checks the names and the types:

```l2
import stdlib.sl
import fmt.sl
import fs.sl
import arena.sl
import lang/fill.sl
import sqlite/tables.sl

struct Run
  field id int = 0
  field route str
  field km float
  field minutes int
end

table runs of Run
  index route minutes
end

query runs-on(route:str) -> List(Run)
  SELECT * FROM runs WHERE route = {route} ORDER BY minutes
end

query renamed(old:str, new:str) -> int
  UPDATE runs SET route = {new} WHERE route = {old}
end

query total() -> float
  SELECT sum(km) FROM runs
end

word main
  "/tmp/runs-" temp_file if "cannot make a file" die end close ignore let path:str in
    path sq_create let db in
      defer db sq_close end
      db tables_ready
      arena-scope
        db runs.new Run{ route: "park" km: 5.2 minutes: 31 } runs.add drop
        db runs.new Run{ route: "river" km: 10.0 minutes: 58 } runs.add drop
        db runs.new Run{ route: "park" km: 5.2 minutes: 29 } runs.add drop
        db "park" runs-on foreach let run in run.minutes@ puti cr end end
        db "park" "forest" renamed puti " renamed" puts
        db total "%.1f km\n" printf
      end
    end
    path unlink ignore
    path str_free
  end
  0
end
```

```output
29
31
2 renamed
20.4 km
```

- `table runs of Run` gives a column to each field. `id` is the key. `index route minutes` is the
  index from above, and `tables_ready` makes what the file does not have yet.
- `runs.new` is a struct for a row, `runs.add` puts it into the file and leaves its `id`. There
  are `runs.get`, `runs.save` and `runs.delete` too.
- A `query` is a statement of SQL, the language of databases. `{route}` is a value, and never read
  as a part of the statement, whatever a user typed. What stands after `->` is what the word
  leaves: a list of rows, one row, or one value.
- The rows and their texts live in the `arena-scope` ([memory.md](memory.md)), so nothing has to
  be freed.

Write `SET rout = {new}`, and the compiler says `Run has no field rout`. This is the way for a
program that has its own tables. The words from before are for a file whose tables you do not
know, and for the cases where you want to say how the rows are read.

### Try it: the thick books

<!-- exercise: thick -->

`thick` shall give the books with more than `least` pages, the one with the most pages first. Now
it gives all of them, in any order. Only the statement is to be changed.

```l2 start
import stdlib.sl
import arena.sl
import lang/fill.sl
import sqlite/tables.sl

struct Book
  field id int = 0
  field title str
  field pages int
end

table books of Book end

query thick(least:int) -> List(Book)
  SELECT * FROM books
end
```

```l2 tests
import test.sl
import fs.sl

test "the thick ones, the thickest first"
  "/tmp/learn-" temp_file 0 assert= close ignore let path:str in
    path sq_create let db in
      db tables_ready
      arena-scope
        db books.new Book{ title: "Poems" pages: 60 } books.add drop
        db books.new Book{ title: "The sea" pages: 410 } books.add drop
        db books.new Book{ title: "A long war" pages: 1200 } books.add drop
        db 400 thick let found in
          found da_len 2 assert=
          found 0 da_get as Book let b in b.title@ "A long war" assert-str= end
        end
        db 2000 thick da_len 0 assert=
      end
      db sq_close
    end
    path unlink ignore path str_free
  end
end
```

<details>
<summary>Hints</summary>

1. `WHERE pages > {least}` after the name of the table keeps only some rows.
2. `ORDER BY pages` is from few to many, and `DESC` after it turns that round.

</details>

<details>
<summary>Solution</summary>

```l2 solution
import stdlib.sl
import arena.sl
import lang/fill.sl
import sqlite/tables.sl

struct Book
  field id int = 0
  field title str
  field pages int
end

table books of Book end

query thick(least:int) -> List(Book)
  SELECT * FROM books WHERE pages > {least} ORDER BY pages DESC
end
```

Worth keeping: say in the query which rows you want and in which order. The program needs no loop
for it.

</details>

## When it does not work

Nearly every word of these libraries can fail: the disk is full, the file is damaged, another
program is writing. So they throw. `err_msg` says which file and what is wrong, and `err_code`
is a number with a name:

| Code | When |
|---|---|
| `SQ_CONSTRAINT` | the table does not allow the row: `NOT NULL`, `UNIQUE`, an id that is there |
| `SQ_LOCKED` | another program has the file for longer than `db.wait` milliseconds (5000) |
| `SQ_NOT_FOUND` | no table, index or column has that name |
| `SQ_UNSUPPORTED` | the table has something that these libraries do not write, such as a trigger or a `CHECK` |
| `SQ_NOT_A_DATABASE`, `SQ_DAMAGED` | the file is no database, or a broken one |

`runs` catches them in one place, in `main`:

```l2
# docs:skip-check (a part of examples/tutorials/runs.sl)
    try
        1 arg open-log let db:Sqlite in
            defer db sq_close end
            db command not if "unknown command" throw_msg end
        end
    catch let err in
        err err_msg "runs: %s\n" eprintf
        err err_free
        1 ret
    end
    end
```

Its table is made when the file is opened. `IF NOT EXISTS` makes that harmless the second time:

```l2
# docs:skip-check (a part of examples/tutorials/runs.sl)
# The file with its table and index; both are made the first time.
[* | path:str] -> [* | db:Sqlite]
word open-log
    sq_create let db:Sqlite in
        db sq-transaction
            db "CREATE TABLE IF NOT EXISTS run(id INTEGER PRIMARY KEY, route TEXT NOT NULL, km REAL NOT NULL, minutes INT NOT NULL)" sq_define drop
            db "CREATE INDEX IF NOT EXISTS run_route ON run(route, minutes)" sq_define drop
        end
        db
    end
end
```

And a route is renamed in a walk that changes the rows it goes over, in one transaction:

```l2
# docs:skip-check (a part of examples/tutorials/runs.sl)
# Gives all runs of a route its new name, or none; n: how many.
[*, db:Sqlite, old:str | new:str] -> [* | n:int]
word rename-route
    0 let db:Sqlite old:str new:str n in
        db sq-transaction
            db "run" sq_rows sq-each id:int route:str in
                route old streq if db "run" id sq-update route:str in new end n+! end
            end
        end
        n
    end
end
```

While a walk or a transaction is open, other programs have to wait before they can write. Do not
leave one open while your program waits for a user.

## The whole program

```bash
l2s examples/tutorials/runs.sl -o runs
./runs my.db add park 5.2 31
./runs my.db add river 10 58
./runs my.db add park 5.2 29
./runs my.db
```

```text
[info] built runs
run 1
run 2
run 3
  1  park         5.2 km   31 min
  2  river       10.0 km   58 min
  3  park         5.2 km   29 min
20.4 km
```

```bash
./runs my.db rename park forest
./runs my.db route forest
./runs my.db undo
./runs my.db
./runs my.db add forest far 20 || echo "exit $?"
```

```text
2 renamed
  3  forest       5.2 km   29 min
  1  forest       5.2 km   31 min
  1  forest       5.2 km   31 min
  2  river       10.0 km   58 min
15.2 km
runs: not a number: far
exit 1
```

If you have the program `sqlite3`, `sqlite3 my.db "select * from run"` shows the same rows.

## Exercises

1. Write `clear-short` (`[*, db:Sqlite | km:float] -> [* | n:int]`): it deletes all runs that are
   shorter, in one transaction, and leaves how many.
2. Write `count-of` (`[*, db:Sqlite | route:str] -> [* | n:int]`) with `sq_count`, which tells
   how many rows a walk has. The walk has to be freed with `sq_rows_free`, as no `sq-each` does
   it.

### Solutions

```l2
import stdlib.sl
import float.sl
import fs.sl
import sqlite/write.sl

[*, db:Sqlite | km:float] -> [* | n:int]
word clear-short
  0 let db:Sqlite least:float n in
    db sq-transaction
      db "run" sq_rows sq-each id:int km:float in
        km least f< if db "run" id sq_delete n+! end
      end
    end
    n
  end
end

[*, db:Sqlite | route:str] -> [* | n:int]
word count-of
  let db:Sqlite route:str in
    db "run_route" route sq_where_text dup sq_count swap sq_rows_free
  end
end

word main
  "/tmp/runs-" temp_file if "cannot make a file" die end close ignore let path:str in
    path sq_create let db:Sqlite in
      defer db sq_close end
      db "CREATE TABLE run(id INTEGER PRIMARY KEY, route TEXT, km REAL)" sq_define drop
      db "CREATE INDEX run_route ON run(route)" sq_define drop
      db "run" sq-insert route:str km:float in "park" 5.2 end drop
      db "run" sq-insert route:str km:float in "park" 0.4 end drop
      db "run" sq-insert route:str km:float in "river" 10.0 end drop
      db "park" count-of puti cr
      db 1.0 clear-short puti cr
      db "park" count-of puti cr
    end
    path unlink ignore
    path str_free
  end
  0
end
```

```output
2
1
1
```

## Next steps

- [The reference](../reference/stdlib.md#sqlite-files-sqlitesqlitesl) has the rest: keys of
  several values, tables `WITHOUT ROWID`, locks, what is refused, and how fast it is.
- [examples/dbview.sl](../../examples/dbview.sl) shows what is in any SQLite file.
- [Files and processes](files.md): when a text file is enough.
