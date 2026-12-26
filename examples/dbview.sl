# dbview - what is in a SQLite database file, without SQLite
#
#   l2 run examples/dbview.sl                             # books.db: its tables, and two searches
#   l2 run examples/dbview.sl examples/books.db           # the tables of a file
#   l2 run examples/dbview.sl examples/books.db book      # all rows of a table
#   l2 run examples/dbview.sl FILE TABLE COLUMN VALUE     # the rows that have it
#
# books.db was made with sqlite3; sqlite.sl reads the file itself.  Rows with
# a value are found by an index when there is one on that column, else by
# reading the whole table.

import stdlib.sl
import fmt.sl
import except.sl
import sqlite.sl

#show_table [* | t:SqTable] -> [*]
# A table's name, its columns with their types, and its indexes.
word show_table
    let t:SqTable in
        t.form@ SqForm.table == not if
            t.name@ t.form@ SqForm.name "%s (%s)\n" printf ret
        end
        # (sq_count reads no rows, only how many each page has)
        t.name@ t sq_rows_of dup sq_count swap sq_rows_free "%s: %d rows\n" printf
        t sq_column_count for i in
            t i sq_column_at let col:SqColumn in
                col.name@ col.type@ col.primary@ if " (key)" else "" end "    %-10s %s%s\n" printf
            end
        end
        t sq_index_count for i in
            t i sq_index_at let ix:SqIndex in
                ix.name@ "    index %s:" printf
                ix.count@ for k in ix k sq_key_at SqKey.name@ " %s" printf end
                cr
            end
        end
    end
end

#show_row [* | c:SqRows] -> [*]
# The row the walk is on, as a line; NULL as "-".
word show_row
    let c:SqRows in
        c.table@ sq_column_count for i in
            i if " | " write_buf end
            c i sq_null? if "-" write_buf else c i sq_text write_buf end
        end
        cr
    end
end

#index_on [*, t:SqTable | col:int] -> [* | ix:SqIndex]
# An index whose first column is this one, or 0.
word index_on
    let t:SqTable col in
        t sq_index_count for i in
            t i sq_index_at let ix:SqIndex in
                ix 0 sq_key_at SqKey.column@ col == ix.partial@ not and if ix ret end
            end
        end
        0 as SqIndex
    end
end

#show_found [*, db:Sqlite, t:SqTable, column:str | value:str] -> [*]
word show_found
    let db:Sqlite t:SqTable column:str value:str in
        t column sq_column let col in
            col 0 < if column t.name@ "there is no column %s in %s\n" printf ret end
            t col index_on let ix:SqIndex in
                ix if
                    ix.name@ "by the index %s\n" printf
                    # (a text that is a number is one, for a column of numbers)
                    db ix.name@ value sq_where_text sq-each c in c show_row end
                else
                    "reading all rows\n" write_buf
                    db t.name@ sq_rows sq-each c in
                        c col sq_text value streq if c show_row end
                    end
                end
            end
        end
    end
end

#view [*, path:str | n:int] -> [*]
# Does what the n arguments of the program say.
word view
    let path:str n in
        path sq_open let db:Sqlite in
            defer db sq_close end
            n 2 < if
                db sq_table_count for i in db i sq_table_at show_table end
            else
                db 2 arg sq_table let t:SqTable in
                    n 4 < if t sq_rows_of sq-each c in c show_row end else db t 3 arg 4 arg show_found end
                end
            end
        end
    end
end

word main
    argc 1 - let n in
        try
            n if 1 arg n view
            else
                "examples/books.db" 1 view
                "examples/books.db" sq_open let db:Sqlite in
                    defer db sq_close end
                    db db "book" sq_table "author" "1" show_found
                    db db "book" sq_table "price" "28.0" show_found
                end
            end
        catch let err in
            # sqlite.sl throws its errors: which file, and what is wrong
            err err_msg eputs err err_free 1 ret
        end
        end
    end
    0
end
