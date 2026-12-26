# runs - a log of your runs, in a SQLite database file
#
#   runs FILE add ROUTE KM MINUTES    one more run
#   runs FILE                         all runs, and how far that was
#   runs FILE route ROUTE             those on a route, the fastest first
#   runs FILE rename OLD NEW          another name for a route
#   runs FILE undo                    takes the last run out
#
# The program of docs/tutorials/database.md.

import stdlib.sl
import fmt.sl
import str.sl
import except.sl
import float.sl
import sqlite_write.sl

#open-log [* | path:str] -> [* | db:Sqlite]
# The file with its table and index; both are made the first time.
word open-log
    sq_create let db:Sqlite in
        db sq-transaction
            db "CREATE TABLE IF NOT EXISTS run(id INTEGER PRIMARY KEY, route TEXT NOT NULL, km REAL NOT NULL, minutes INT NOT NULL)" sq_define drop
            db "CREATE INDEX IF NOT EXISTS run_route ON run(route, minutes)" sq_define drop
        end
        db
    end
end

#show-run [*, id:int, route:str, km:float | minutes:int] -> [*]
word show-run
    let id route:str km:float minutes in id route km minutes "%3d  %-10s %5.1f km  %3d min\n" printf end
end

#show-all [* | db:Sqlite] -> [*]
word show-all
    0.0 let db:Sqlite sum:float in
        db "run" sq_rows sq-each id:int route:str km:float minutes:int in
            id route km minutes show-run
            sum km f+ sum!
        end
        sum "%.1f km\n" printf
    end
end

#show-route [*, db:Sqlite | route:str] -> [*]
word show-route
    let db:Sqlite route:str in
        db "run_route" route sq_where_text sq-each id:int route:str km:float minutes:int in
            id route km minutes show-run
        end
    end
end

#rename-route [*, db:Sqlite, old:str | new:str] -> [* | n:int]
# Gives all runs of a route its new name, or none; n: how many.
word rename-route
    0 let db:Sqlite old:str new:str n in
        db sq-transaction
            db "run" sq_rows sq-each id:int route:str in
                route old streq if db "run" id sq-update route:str in new end n + n! end
            end
        end
        n
    end
end

#undo [* | db:Sqlite] -> [*]
# Deletes the run with the highest id.
word undo
    let db:Sqlite in
        db "run" sq_rows sq_reverse sq-each id:int in
            db "run" id sq_delete drop
            ret
        end
    end
end

#number [* | text:str] -> [* | x:float]
word number
    let text:str in
        text str>float not if drop text "not a number: %s" sprintf throw_msg end
    end
end

#takes [* | n:int] -> [*]
# Whether the command has so many arguments: an error when not.
word takes 3 + argc != if "wrong number of arguments" throw_msg end end

#command [* | db:Sqlite] -> [* | known:flag]
# Does what the arguments after the file say.
word command
    let db:Sqlite in
        argc 2 == if db show-all 1 ret end
        2 arg match
            ["add"] =>
                3 takes
                db "run" sq-insert route:str km:float minutes:float in 3 arg 4 arg number 5 arg number end
                "run %d\n" printf 1
            ["route"] => 1 takes db 3 arg show-route 1
            ["rename"] => 2 takes db 3 arg 4 arg rename-route "%d renamed\n" printf 1
            ["undo"] => 0 takes db undo 1
            [_] => 0
        end
    end
end

word main
    argc 2 < if "usage: runs FILE [add ROUTE KM MINUTES | route ROUTE | rename OLD NEW | undo]" eputs 2 ret end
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
    0
end
