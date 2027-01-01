# weblog - what a web server's log says about each page
#
#   weblog RULES.json < access.log
#
# The rules are a JSON object: "skip", regular expressions of paths to
# leave out; "top", how many pages to show; "format", "table" or "json".
# The program of docs/tutorials/data.md.

import stdlib.sl
import str.sl
import fmt.sl
import fs.sl
import bufio.sl
import regex.sl
import regex_words.sl
import json.sl
import smap.sl
import dyn_arr.sl
import lang/fill.sl
import lang/gvars.sl
import lang/quot.sl
import math.sl

# What is read of a line: `"GET /docs?page=2 HTTP/1.1" 200 8000`.
regex Request "\"[A-Z]+ (?P<page>[^ ?\"]+)[^\"]*\" (?P<status>\\d{3}) (?P<bytes>\\d+|-)"

struct Page
    field path str
    field hits int = 0
    field errors int = 0
    field bytes int = 0
end

global pages                    # path -> Page
global rules                    # the rules' root node

[*] -> [* | Map(str Page)]
word all-pages pages@ as Map(str Page) end

[* | own p:Page] -> [*]
word Page.free dup Page.path@ str_free hfree end

# The page's record, a new one the first time its path is seen.
[* | path:str] -> [* | p:Page]
word page-of
    let path:str in
        all-pages path smap_find if ret end
        drop
        Page.size halloc Page{ path: path str_copy } let p in
            all-pages path p smap_set pages!
            p
        end
    end
end

# Whether one of the patterns (an array of compiled ones) fits the path.
[*, skip:List(ptr) | path:str] -> [* | bool]
word skipped?
    let skip path:str in
        skip foreach path regex_search if 1 ret end end
        0
    end
end

# Counts a line of the log; one of another form is reported.
[*, skip:List(ptr) | line:str] -> [*]
word add-line
    let skip line:str in
        line Request.search let r:Request in
            r 0 == if line "weblog: not a log line: %s\n" eprintf ret end
            skip r.page@ skipped? if ret end
            r.page@ page-of let p in
                1 p.hits+!
                r.bytes@ parse_int drop p.bytes+!
                r.status@ parse_int drop 400 >= if 1 p.errors+! end
            end
        end
    end
end

# Counts every line of standard input.
[* | skip:List(ptr)] -> [*]
word read-log
    0 65536 br_new let skip input in
        defer input br_free end
        input foreach let line:str in skip line add-line end end
    end
end

# The regular expressions of a JSON array, compiled; a bad one ends the
# program.
[* | list:ptr] -> [* | own skip:List(ptr)]
word patterns
    let list in
        4 da_new
        list json_len for i in
            list i json_at json_str let pattern:str in
                pattern 0 regex_compile let re in
                    re 0 == if pattern regex_error "weblog: bad pattern %s: %s\n" eprintf 1 exit end
                    re da_push
                end
            end
        end
    end
end

# The page with more hits first; of two alike, the one with the smaller path.
[*, a:Page | b:Page] -> [* | n:int]
word by-hits
    let a b in
        b.hits@ a.hits@ cmp
        dup 0 == if drop a.path@ b.path@ strcmp end
    end
end

# The pages in a new array, the busiest first.
[*] -> [* | own pages:List(Page)]
word ranked
    16 da_new as List(Page)
    all-pages foreach nip nip da_push end
    q( by-hits ) da_sort_by
end

[* | pages:List(Page)] -> [*]
word print-table
    let pages in
        "path" "hits" "errors" "bytes" "%-16s%6s%8s%9s\n" printf
        pages foreach let p in p.path@ p.hits@ p.errors@ p.bytes@ "%-16s%6d%8d%9d\n" printf end end
    end
end

[* | p:Page] -> [* | node:ptr]
word page-json
    let p in
        json_new_object
        "path" p.path@ json_new_str json_set
        "hits" p.hits@ json_new_int json_set
        "errors" p.errors@ json_new_int json_set
        "bytes" p.bytes@ json_new_int json_set
    end
end

[* | pages:List(Page)] -> [*]
word print-json
    json_new_array swap foreach page-json json_push end let list in
        256 strbuf_new list 2 json_emit_pretty
        dup strbuf_str puts strbuf_free
        list json_free
    end
end

# The rules' tree into rules; an unreadable file ends the program.
[* | file:str] -> [*]
word load-rules
    let file:str in
        file file_read let text:str err in
            err if file "weblog: cannot read %s\n" eprintf 1 exit end
            text json_parse rules!
            text str_free
        end
        rules@ 0 == if
            file json_error_line json_error "weblog: %s:%d:%d: %s\n" eprintf
            1 exit
        end
    end
end

word main
    argc 2 != if "usage: weblog RULES.json < access.log" eputs 2 exit end
    1 arg load-rules
    defer rules@ json_free end
    64 smap_new pages!
    defer all-pages foreach nip nip Page.free end all-pages smap_free end
    rules@ "skip" json_get patterns let skip in
        skip read-log
        skip foreach regex_free end skip da_free
    end
    ranked let busiest in
        defer busiest da_free end
        busiest rules@ "top" json_get json_int busiest da_len min 0 max da_truncate
        rules@ "format" json_get json_str "json" streq if print-json else print-table end
    end
    0
end
