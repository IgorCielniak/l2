# import_data.sl: the errors of import-json, import-csv, import-ini and
# data-words, what a program says of a file that does not fit, the source `show`
# prints put in the program, an alias, a private block, the build's dependency.
#
#   tools/l2tests/run.sh tools/l2tests/test_import_data.sl

import ./support.sl

const HEAD "import stdlib.sl
import import_data.sl
"

const SAMPLE "{\"name\": \"a\", \"port\": 80, \"log level\": 1.5, \"tags\": [\"x\"],
 \"server\": {\"host\": \"h\"}, \"users\": [{\"id\": 1}, {\"id\": 2, \"mail\": \"m\"}], \"any\": [1, \"a\"]}
"

# Compiles HEAD (2 lines) and the source with the arguments (split at spaces),
# beside a.json, a.csv and a.ini.
[*, name:ptr, name_len:int, src:ptr, src_len:int, args:ptr | args_len:int] -> [*]
word compile-src
    let n nn s sn a an in
        "a.json" SAMPLE write-scratch 2drop
        "bad.json" "{\"a\": 1,\n \"b\": tru}\n" write-scratch 2drop
        "three.json" "3\n" write-scratch 2drop
        "a.csv" "id,name,ok\n1,x,true\n2,y,\n" write-scratch 2drop
        "bad.csv" "a,b\n1,2,3\n" write-scratch 2drop
        "a.ini" "debug = true\n[net]\nport = 80\n" write-scratch 2drop
        n nn ".sl" str_cat HEAD s sn str_cat write-scratch
        let p pn in
            scratch l2s-in p pn cmd_arg "--no-cache" cmd_arg a an args run
        end
    end
end

test-each "the errors of the forms"
    ( "import-json" "import-json needs a file and a name: import-json \"data.json\" as Data" "3:1" )
    ( "import-json \"a.json\"" "import-json needs a file and a name: import-json \"data.json\" as Data" "3:1" )
    ( "import-json \"bad.json\" as C" "bad.json:2:7: expected a value" "3:13" )
    ( "import-json \"three.json\" as C" "import: the file is not an object with fields, or an array" "3:13" )
    ( "import-csv \"bad.csv\" as C" "bad.csv:2: more fields than the header names" "3:12" )
    ( "import-json \"a.json\" as C with nam str end" "import: the file has no field 'nam'; +nam TYPE? adds one" "3:32" )
    ( "import-json \"a.json\" as C with name strr end" "import: 'strr' is no type: " "3:37" )
    ( "import-json \"a.json\" as C with +name str end" "import: the file has this field already" "3:38" )
    ( "import-json \"a.json\" as C with +srv.x int end" "import: the file has no field 'srv.x' to add this to" "3:32" )
    ( "import-json \"a.json\" as C with tags u16 end" "import: an array's elements are " "3:37" )
    ( "word w import-json \"a.json\" as C end" "import-json stands at the top level, not in the definition of 'w'" "3:8" )
    ( "struct Z field p ptr end\ndata-words Z json" "data-words: Z.p: a field of the type 'ptr' cannot be read from a file" "4:12" )
    ( "struct Z field p int 3 end\ndata-words Z json" "data-words: Z.p: an array of a fixed COUNT cannot be read from a file" "4:12" )
    ( "data-words Q json" "data-words: 'Q' is no struct" "3:12" )
    ( "struct Z field p int end\ndata-words Z xml" "data-words: the format is json, csv or ini, not 'xml'" "4:14" )
    ( "struct Z field p int end\ndata-words Z csv" "data-words: Z: a CSV file's struct has one field, an array of structs" "4:12" )
    ( "struct Z field p int end\ndata-words Z json with foo end" "data-words: 'foo' is not strict, key, null or array" "4:24" )
    ( "struct Z field p int end\ndata-words Z json\ndata-words Z ini" "data-words: 'Z' has these words already, for one format" "5:12" )
    let s sn m mn w wn in
        "bad" s sn "\nword main 0 end\n" str_cat "--check" compile-src
        code 1 assert=
        err "error[import-data-invalid]: " m mn str_cat assert-contains
        err "bad.sl:" w wn str_cat "\n" str_cat assert-contains
    end
end

test "a file that is not there, and a field that is not"
    "bad" "import-json \"no.json\" as C\nword main 0 end\n" "--check" compile-src
    code 1 assert=
    err "error[embed-unresolved]: cannot embed 'no.json'" assert-contains
    err "bad.sl:3:13\n" assert-contains
    err "1 error(s) emitted" assert-contains
    "bad" "import-json \"a.json\" as C\nword main C.sample C.parse exit_if_error let c:C in c.nmae@ puts end 0 end\n" "--check" compile-src
    code 1 assert=
    err "error[let-field-unknown]: 'c' is a C: the struct 'C' has no field 'nmae'" assert-contains
end

# Compiles `load`, which reads its argument's file and says what is wrong.
[*, format:ptr | format_len:int] -> [*]
word load-prog
    let f fn in
        "load" "import lang/enum.sl\nenum Level debug info warn end\nimport-" f fn str_cat " \"a." str_cat f fn str_cat "\" as C" str_cat
        f fn "json" streq if " with port u16 log_level Level strict users.mail str end" elif f fn "csv" streq if " with id u8 end" else " with net.port u16 strict end" end str_cat
        "\nword main 1 argv@ dup strlen C.load exit_if_error C.free \"ok\" puts 0 end\n" str_cat "-o load" compile-src
        code 0 assert=
        err "" assert-str=
    end
end

# What `load` says of the file.
[*, name:ptr, name_len:int, text:ptr, text_len:int, want:ptr | want_len:int] -> [*]
word loads
    let n nn t tn w wn in
        n nn t tn write-scratch 2drop
        scratch "load" scratch-path _sup_command n nn cmd_arg run
        wn if
            code 1 assert=
            err "error: " w wn str_cat "\n" str_cat assert-str=
        else
            err "" assert-str=
            out "ok\n" assert-str=
        end
    end
end

const GOOD "\"name\": \"\", \"port\": 1, \"log level\": \"warn\", \"tags\": [], \"server\": {\"host\": \"\"}, \"any\": []"

test "what a program says of a JSON file"
    "json" load-prog
    "b.json" "{" GOOD str_cat ", \"users\": []}" str_cat "" loads
    "b.json" "{" GOOD str_cat ", \"users\": [{\"id\": 1, \"mail\": \"\"}, {\"id\": 2}]}" str_cat
    "b.json:1:126: users[1]: the field 'mail' is missing: expected a string" loads
    "b.json" "{\n  \"port\": 65536}" "b.json:2:11: port: expected an int from 0 to 65535, got 65536" loads
    "b.json" "{\"port\": \"80\"}" "b.json:1:10: port: expected an int from 0 to 65535, got \"80\"" loads
    "b.json" "{\"log level\": \"loud\"}" "b.json:1:15: log level: expected debug, info or warn, got \"loud\"" loads
    "b.json" "{\"server\": {\"hots\": 1}}" "b.json:1:13: server: there is no field 'hots'; the fields are host" loads
    "b.json" "{\"tags\": [\"a\",\n2]}" "b.json:2:1: tags[1]: expected a string, got 2" loads
    "b.json" "{\"any\": [1,]}" "b.json:1:12: any[1]: expected a value" loads
    "b.json" "{} x" "b.json:1:1: the field 'name' is missing: expected a string" loads
    "b.json" "" "b.json:1:1: expected an object" loads
end

test "what a program says of a CSV file"
    "csv" load-prog
    "b.csv" "name,id,more\nx,255,1\n" "" loads
    "b.csv" "id,name\n1,x\n256,y\n" "b.csv:3: id: expected an int from 0 to 255, got \"256\"" loads
    "b.csv" "id,ok\n1,\n" "b.csv:1: the field 'name' is missing: expected a string" loads
    "b.csv" "id,name,ok\n1,x,maybe\n" "b.csv:2: ok: expected true or false, got \"maybe\"" loads
end

test "what a program says of an INI file"
    "ini" load-prog
    "b.ini" "debug = false\n\n; c\n[net]\nport = 1\n" "" loads
    "b.ini" "debug = false\n[net]\nport = x\n" "b.ini:3: net.port: expected an int from 0 to 65535, got \"x\"" loads
    "b.ini" "debug = false\n[net]\nprot = 1\n" "b.ini:3: net: there is no field 'prot'; the fields are port" loads
    "b.ini" "[net]\nport = 1\n" "b.ini: the field 'debug' is missing: expected true or false" loads
end

const USE "
word main
    C.sample C.parse exit_if_error let c:C in
        c.name@ puts c.port@ puti 0 c.tags@[] puts c.users.count@ puti
        1 c.users[] let u:C.Users in u.id@ puti u.mail?@ puti u.mail@ puts end
        64 strbuf_new c C.text dup strbuf_str puts strbuf_free
        c C.free
    end
    0
end
"

test "the source that show prints makes the same words"
    "a" "import-json \"a.json\" as C with port u16 show end" USE str_cat "-o a" compile-src
    code 0 assert=
    err "# \"a.json\", read as:\n" assert-contains
    err "" str_cat
    let shown sn in
        "a" scratch-path cmd_new run
        code 0 assert=
        out "" str_cat
        let o on in
            out "a\n80x\n221m\n" assert-starts-with
            "b" shown sn "\nembed C.sample \"a.json\"\n" str_cat USE str_cat "-o b" compile-src
            code 0 assert=
            "b" scratch-path cmd_new run
            out o on assert-str=
        end
    end
    # (the same for every import)
    "a" "import-ini \"a.ini\" as C\nword main 0 end\n" "-D IMPORT_DATA_SHOW --check" compile-src
    err "struct C.Net\n    field port int\nend\n" assert-contains
    err "data-words C ini\n" assert-contains
end

test "imported as something, and in a private block"
    "a.json" SAMPLE write-scratch 2drop
    "lib.sl" "import stdlib.sl\nimport import_data.sl as D\nD.import-json \"a.json\" as Conf\nprivate\nD.import-json \"a.json\" as Own\nend\nword own Own.sample Own.parse exit_if_error let o:Own in o.port@ puti o Own.free end end\n" write-scratch 2drop
    "p" "import ./lib.sl as m\nword main m.own m.Conf.sample m.Conf.parse exit_if_error let c:m.Conf in 1 c.users[] let u:m.Conf.Users in u.id@ puti cr end c m.Conf.free end 0 end\n" "-o p" compile-src
    code 0 assert=
    err "" assert-str=
    "p" scratch-path cmd_new run
    out "802\n" assert-str=
    "p" "import ./lib.sl\nword main Own.sample 2drop 0 end\n" "--check" compile-src
    code 1 assert=
    err "Own.sample" assert-contains
end

test "the program is built again when the file changes"
    "a.json" SAMPLE write-scratch 2drop
    "p.sl" "import stdlib.sl\nimport import_data.sl\nimport-json \"a.json\" as C\nword main C.sample C.parse exit_if_error let c:C in c.port@ puti cr c C.free end 0 end\n" write-scratch
    let p pn in
        scratch l2s-in p pn cmd_arg "-o" cmd_arg "p" cmd_arg run
        code 0 assert=
        scratch l2s-in p pn cmd_arg "-o" cmd_arg "p" cmd_arg run
        out err str_cat "up to date" assert-contains
        "a.json" "{\"port\": 81}" write-scratch 2drop
        scratch l2s-in p pn cmd_arg "-o" cmd_arg "p" cmd_arg run
        code 0 assert=
        "p" scratch-path cmd_new run
        out "81\n" assert-str=
    end
end

test "nothing of it in a program that does not use it"
    "a" "import-json \"a.json\" as C\nword main 0 end\n" "-O3 --emit-asm -o a.asm" compile-src
    code 0 assert=
    "a.asm" read-scratch "expected" assert-not-contains
    "a.asm" read-scratch "log level" assert-not-contains
end

# (a memory fault: the structs' field words that only compile-time code runs)
test "--ct-profile of an import"
    "a" "import-json \"a.json\" as C\nword main 0 end\n" "--ct-profile -o a" compile-src
    code 0 assert=
    err "C.sample-read" assert-contains
end
