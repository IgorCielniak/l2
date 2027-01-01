# test_python - l2 python (tools/l2/main.sl, stdlib/plugins/python.sl): a Python module out of an L2
# library, used from Python.  The library is data/shapes.sl, what is done with it data/shapes_test.py.

import ./tools_support.sl

[*] -> [*]
word require-python "python3" have? not if "Python is not installed" skip-test end end

# `l2 python ARGS` in the scratch directory.
[* | args:str] -> [*]
word l2-python
    let a:str in
        "l2" root-path cmd_new "python" cmd_arg a args "." scratch-path cmd_cwd "NO_COLOR" "1" cmd_env
        "XDG_CACHE_HOME" ".cache" scratch-path cmd_env "L2_COMPILER" compiler-path cmd_env 120000 cmd_timeout run
    end
end

# Python on the file, each warning an error.
[* | file:str] -> [*]
word python
    "python3" cmd_new "-W" cmd_arg "error" cmd_arg "-B" cmd_arg -rot cmd_arg "." scratch-path cmd_cwd "PYTHONPATH" "." cmd_env 120000 cmd_timeout run
end

test "a module of a library, its words used from Python"
    require-python
    "tools/l2tests/data/shapes.sl" root-path file_read ignore let text:str in "shapes.sl" text write-scratch 2drop end
    "tools/l2tests/data/shapes_test.py" root-path file_read ignore let text:str in "shapes_test.py" text write-scratch 2drop end
    "-O2 shapes.sl out" l2-python ok
    out "made out/shapes.py and out/libshapes.so\n" assert-str=
    "shapes.h" scratch-path exists? assert-false "libshapes.h" scratch-path exists? assert-false
    "mv out/shapes.py out/libshapes.so ." sh-ok
    "shapes_test.py" python ok
    out "12.0 (3, 1) 3.5 7 text [* | n:Name] -> [* | w:int]
'ab\\x00żab\\x00ż' b'\\xff\\xff' ''
True False <Color.red: 0> <F.a|b: 3> (True, 2.5, <Color.blue: 2>) (False, 2.5, None, None)
FileNotFoundError | [Errno 2] No such file or directory
True
Point(x=3, y=4) 25 5 None
TypeError | the word keeps or frees what it is given: only what a function of this module made can be
TypeError | the word keeps or frees what it is given: only what a function of this module made can be
ArgumentError | argument 1: TypeError: must be real number, not str
OverflowError | 1180591620717411303424 does not fit in 64 bits
TypeError | a text or bytes, not 3
TypeError | a Point, not 'p'
L2Error | error -5000
PermissionError | [Errno 13] Permission denied
L2Error | File descriptor in bad state
L2Error | no such thing
FileNotFoundError | [Errno 2] No such file or directory
PermissionError | [Errno 13] Permission denied
L2Error | File descriptor in bad state
3 ('a', 1.5) None None
13.5 zażółć zażółć [0, 9, 0] Point(x=10, y=0) False
[1, 2, 3] 45 0 4 [0.0, 0.5, 1.0, 1.5] ['a', 'bc', 'd']
bytearray(b'Ayz') 5 3 True False
grew False
" assert-str=
end

test "one without the library, its module's name"
    require-python
    "my-lib.sl" "[*, a:int | b:int] -> [* | n:int]\nword len + end\n[*, from:int | to:int] -> [* | n:int]\nword between - end\n" write-scratch 2drop
    "my-lib.sl" l2-python ok
    out "made ./my_lib.py and ./libmy_lib.so\n" assert-str=
    # (a name of Python's own gets a `_`)
    "t.py" "import my_lib\nprint(my_lib.len_(2, 3), my_lib.between(from_=7, to=2))\n" write-scratch 2drop
    "t.py" python ok
    out "5 5\n" assert-str=
end

test "errors"
    "a.sl" "import stdlib.sl\nword w nosuch end\n" write-scratch 2drop
    "a.sl" l2-python code 0 == assert-false err "nosuch" assert-contains
    "a.py" scratch-path exists? assert-false
    "" l2-python code 1 assert= err "usage: l2 python [OPTIONS] FILE.sl [DIR]" assert-contains
    # (the plugin alone, without what it needs)
    "b.sl" "import stdlib.sl\n[*] -> [*]\nword w end\n" write-scratch 2drop
    compiler-path cmd_new "b.sl -p python --artifact shared --c-abi -o libb.so" args "." scratch-path cmd_cwd run
    code 0 == assert-false err "error[python]: the plugin needs --emit-header" assert-contains
end
