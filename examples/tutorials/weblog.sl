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
import json.sl
import smap.sl
import dyn_arr.sl
import quot.sl
import gvars.sl
import math.sl

struct Page
    field path ptr
    field len i64
    field hits i64
    field errors i64
    field bytes i64
end

global pages                    # path -> Page
global rules                    # the rules' root node

#Page.name [* | p:Page] -> [* | s:str]
word Page.name let p:Page in p.path@ p.len@ end end

#Page.free [* | p:Page] -> [*]
word Page.free dup Page.name str_free hfree end

#page-of [* | path:str] -> [* | p:Page]
# The page's record, a new one the first time its path is seen.
word page-of
    let path:str in
        pages @ path smap_get if nip as Page ret end
        2drop
        Page.size halloc dup Page.size memzero let p:Page in
            path str_copy p.len! p.path!
            pages @ path p smap_set pages!
            p
        end
    end
end

#group [*, re, text:str | n:int] -> [* | s:str]
# What group n matched in the text (an empty string when it took no part).
word group
    let re text:str n in
        re n regex_group over - swap text.ptr + swap
    end
end

#skipped? [*, skip | path:str] -> [* | flag]
# Whether one of the patterns (an array of compiled ones) fits the path.
word skipped?
    let skip path:str in
        skip da_foreach path regex_search if 1 ret end end
        0
    end
end

#add-line [*, re, skip | line:str] -> [*]
# Counts a line of the log; one of another form is reported.
word add-line
    let re skip line:str in
        re line regex_search not if line "weblog: not a log line: %s\n" eprintf ret end
        skip re line 1 group skipped? if ret end
        re line 1 group page-of let p:Page in
            p.hits@ 1 + p.hits!
            p.bytes@ re line 3 group parse_int drop + p.bytes!
            re line 2 group parse_int drop 400 >= if p.errors@ 1 + p.errors! end
        end
    end
end

#read-log [* | skip] -> [*]
# Counts every line of standard input.
word read-log
    "\"[A-Z]+ ([^ ?\"]+)[^\"]*\" (\\d{3}) (\\d+|-)" 0 regex_compile
    0 65536 br_new
    let skip re input in
        while input br_line do let line:str in re skip line add-line end end
        2drop
        input br_free re regex_free
    end
end

#patterns [* | list] -> [* | skip]
# The regular expressions of a JSON array, compiled; a bad one ends the
# program.
word patterns
    let list in
        4 da_new
        list json_len for i in
            list i json_at json_str 0 regex_compile
            dup 0 == if
                drop list i json_at json_str regex_error "weblog: bad pattern %s: %s\n" eprintf
                1 exit
            end
            da_push
        end
    end
end

#by-hits [*, a:Page | b:Page] -> [* | n]
# The page with more hits first; of two alike, the one with the smaller path.
word by-hits
    let a:Page b:Page in
        b.hits@ a.hits@ cmp
        dup 0 == if drop a Page.name b Page.name strcmp end
    end
end

#ranked [*] -> [* | arr]
# The pages in a new array, the busiest first.
word ranked
    16 da_new
    pages @ q( nip nip da_push ) smap_each
    q( by-hits ) da_sort_by
end

#print-table [* | arr] -> [*]
word print-table
    "path" "hits" "errors" "bytes" "%-16s%6s%8s%9s\n" printf
    q( let p:Page in p Page.name p.hits@ p.errors@ p.bytes@ "%-16s%6d%8d%9d\n" printf end ) da_each
end

#page-json [* | p:Page] -> [* | node]
word page-json
    let p:Page in
        json_new_object
        "path" p Page.name json_new_str json_set
        "hits" p.hits@ json_new_int json_set
        "errors" p.errors@ json_new_int json_set
        "bytes" p.bytes@ json_new_int json_set
    end
end

#print-json [* | arr] -> [*]
word print-json
    json_new_array swap q( page-json json_push ) da_each
    let list in
        256 strbuf_new list 2 json_emit_pretty
        dup strbuf_str puts strbuf_free
        list json_free
    end
end

#load-rules [* | file:str] -> [*]
# The rules' tree into rules; an unreadable file ends the program.
word load-rules
    let file:str in
        file file_read not if 2drop file "weblog: cannot read %s\n" eprintf 1 exit end
        let text:str in
            text json_parse rules!
            text str_free
        end
        rules @ 0 == if
            file json_error_line json_error "weblog: %s:%d:%d: %s\n" eprintf
            1 exit
        end
    end
end

word main
    argc 2 != if "usage: weblog RULES.json < access.log" eputs 2 exit end
    1 arg load-rules
    64 smap_new pages!
    rules @ "skip" json_get patterns
    let skip in
        skip read-log
        skip q( regex_free ) da_each skip da_free
    end
    ranked let arr in
        arr rules @ "top" json_get json_int arr da_len min 0 max da_truncate
        rules @ "format" json_get json_str "json" streq if print-json else print-table end
        arr da_free
    end
    pages @ q( nip nip Page.free ) smap_each
    pages @ smap_free
    rules @ json_free
    0
end
