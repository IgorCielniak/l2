# T{ FIELD: VALUE ... } and fixed data (lang/fill.sl): what is told of a wrong one, where
# the data lies, libraries, and consts made in an eval and in the REPL.  (What they give:
# tests/general/struct_fill.sl.)
#
#   selfhost/l2s tools/l2tests/test_fill.sl -o build/l2tests/test_fill
#   build/l2tests/test_fill

import ./support.sl
import ./repl_support.sl

const FL_LIB "import stdlib.sl
import str.sl
import lang/fill.sl
struct Point field x i32 = 5 field y i32 end
struct Page field path str field at Point field tags i32 3 = 0 field p ptr = 0 end
cunion Either cfield a int cfield b int64_t end
"

# What the compiler says of the text after FL_LIB, checked as a program's.
[*, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word told
    let a n in
        FL_LIB a n str_cat "\n[*] -> [* | int]\nword main 0 end\n" str_cat let t tn in
            "fill.sl" t tn write-scratch 2drop
        end
    end
    scratch l2s-in "fill.sl --no-cache --check" args run err
end

# The same of `T{ ... }` in a word that has the address of a struct.
[*, text:ptr | text_len:int] -> [*, addr:ptr | len:int]
word told-in
    let a n in "[* | m:ptr] -> [*]\nword w let m in m " a n str_cat " drop end end" str_cat told end
end

# The program run in the scratch folder with those arguments.
[*, name:ptr, name_len:int, given:ptr | given_len:int] -> [*]
word run-in let p pn a an in p pn cmd_new a an args scratch cmd_cwd run end end

test "a fill that is right"
    "Point{ y: 1 }" told-in "" assert-str=
    "Page{ path: \"a\" at: Point{ y: 1 } tags: [ 1 2 3 ] }" told-in "" assert-str=
    "Either{ a: 1 }" told-in "" assert-str=
end

test "a field that is missing, unknown, twice or without a value"
    "Point{ x: 1 }" told-in
    "'Point' needs y too: give a value here, or one for all in the declaration (`field NAME TYPE = VALUE`)" assert-contains
    "Point{ y: 1 z: 3 }" told-in "'Point' has no field 'z'" assert-contains
    "Point{ y: 1 y: 3 }" told-in "'y' is given twice" assert-contains
    "Point{ x: 1 y: }" told-in "'y:' has no value" assert-contains
    "Point{ 1 2 }" told-in "expected `FIELD: VALUE`, got '1'" assert-contains
    "Either{ a: 1 b: 2 }" told-in "a cunion has one of its fields, got 2" assert-contains
end

test "a value of another type, a wrong number of elements"
    "Point{ y: \"a\" }" told-in "'y' is of type i32, not a text" assert-contains
    "as Page Point{ y: 1 }" told-in "`Point{ ... }` takes the address of a Point, not a value of the type Page" assert-contains
    "Page{ path: \"a\" at: Page{ } }" told-in "'at' is a Point, not a Page" assert-contains
    "Page{ path: \"a\" at: Point{ y: 1 } tags: [ 1 2 ] }" told-in "'tags' has 3 elements, got 2" assert-contains
end

test "a name that is no struct's, a bracket left open, the library not imported"
    "Pont{ y: 1 }" told-in "the name before this '{' is not one's here" assert-contains
    "Point{ y: 1" told-in "`Point{` has no closing `}`" assert-contains
    "fill.sl" "import stdlib.sl\nstruct P field x end\nconst A P{ x: 1 }\nword main 0 end\n" write-scratch 2drop
    scratch l2s-in "fill.sl --no-cache --check" args run err
    "a const of a struct or a list needs `import lang/fill.sl`" assert-contains
    "fill.sl" "import stdlib.sl\nstruct P field x end\nword main 8 alloc P{ x: 1 } drop 0 end\n" write-scratch 2drop
    scratch l2s-in "fill.sl --no-cache --check" args run err
    "'P{ ... }', a whole struct, needs `import lang/fill.sl`" assert-contains
end

# What the compiler says of a let with those names, for a Page's address.
[*, names:ptr | len:int] -> [*, out:ptr | len:int]
word told-let
    let t:str in
        "fill.sl" FL_LIB "[* | p:Page] -> [*]\nword show let " str_cat t str_cat " in end end\nword main 0 end\n" str_cat write-scratch 2drop
        scratch l2s-in "fill.sl --no-cache --check" args run err
    end
end

test "a struct's fields as a let's names: what is told"
    "{ path size }:Page" told-let "'Page' has no field 'size'" assert-contains
    "{ path }" told-let "write the struct's name after the }" assert-contains
    "{ }:Page" told-let "no fields between the { and }" assert-contains
    "{ path }:Paeg" told-let "'Paeg' is no struct" assert-contains
    "{ path p: }:Page" told-let "'p:' has no name after it for the local" assert-contains
    "{ path p: x:ptr }:Page" told-let "the local has the field's type" assert-contains
    "{ path p: path }:Page" told-let "'path' is there twice among the names" assert-contains
    "{ y }:Point" told-let "`let { ... }:Point` takes the address of a Point, not a value of the type Page" assert-contains
    "fill.sl" "import stdlib.sl\nstruct P field x end\n[* | p:P] -> [*]\nword show let { x }:P in x puti end end\nword main 0 end\n" write-scratch 2drop
    scratch l2s-in "fill.sl --no-cache --check" args run err
    "a struct's fields among the names of a 'let' need `import lang/fill.sl`" assert-contains
end

test "fixed data: what it cannot hold, and the error at its const"
    "const A Page{ path: \"a\" at: Point{ y: 1 } p: 64 alloc }" told
    let a n in
        a n "the field 'p' of 'Page' is an address in the compiler's memory" assert-contains
        a n "fill.sl:7:7" assert-contains
    end
    "const A Point{ x: 1 }" told "'Point' needs y too" assert-contains
    "const A Point{ y: 1 2 }" told "the value of a field leaves more than its field takes" assert-contains
    "const A Point{ y: 1" told "'{' has no closing '}'" assert-contains
end

test "fixed data cannot be written to"
    "ro.sl" FL_LIB "const A Point{ y: 1 }\n[*] -> [* | int]\nword main A 7 Point.y! 0 end\n" str_cat write-scratch 2drop
    scratch l2s-in "ro.sl --no-cache -o ro" args run code 0 assert=
    "./ro" "" run-in signal 11 assert=
end

test "in a shared library: no relocations in the code"
    "so.sl" FL_LIB "const B Point{ y: 9 }\nconst A Page{ path: \"a\" at: B p: B }\n[* | int] -> [* | int]\nword pick if A Page.p@ as Point Point.y@ else A Page.path@ nip end end\n" str_cat write-scratch 2drop
    "so.c" "#include <stdint.h>\n#include <stdio.h>\n#include <stddef.h>\nint64_t l2_pick(size_t n, ...);\nint main(void) { printf(\"%ld %ld\\n\", (long)l2_pick(1, (int64_t)1), (long)l2_pick(1, (int64_t)0)); return 0; }\n" write-scratch 2drop
    scratch l2s-in "so.sl --no-cache --artifact shared --c-abi -o libso.so" args run code 0 assert=
    "readelf" "-d libso.so" run-in out "TEXTREL" contains? 0 assert=
    "gcc" "so.c ./libso.so -o so" run-in code 0 assert=
    "./so" "" run-in out "9 1\n" assert-str=
end

test "in the REPL, made again under the same name"
    "import lang/fill.sl\nstruct P field x int field y int = 4 end\nconst O P{ x: 2 }\nO P.y@ puti cr\nconst O P{ x: 3 y: 6 }\nO P.y@ puti cr\n"
    piped out let a n in
        a n "4\n" assert-contains a n "6\n" assert-contains
    end
end
