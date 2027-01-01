# python - a Python module out of an L2 library: the plugin of `l2 python`
#
#   l2s -p python geo.sl --artifact shared --c-abi --emit-header
#
# makes libgeo.so and, beside it, geo.py, which has a function for each word of geo.sl,
# with types from the words' effects and the comments above them as descriptions:
#
#   import geo
#   geo.area(3.0, 4.0)                  # 12.0
#   geo.divmod(7, 2)                    # (3, 1)
#   geo.read("/nowhere")                # FileNotFoundError
#   p = geo.Point(x=3, y=4); geo.Point_len2(p); p.len2()
#
# What a type is there, and whose memory it is: docs/reference/c.md.  The module needs nothing but
# Python (3.8 and later): it calls the library by ctypes.

import ../core/core.sl
import ../core/mem.sl
import ../core/io.sl
import ../lang/effect_items.sl
import ../lang/short_circuit.sl

# ---------------------------------------------------------------------------
#  What the module begins with
# ---------------------------------------------------------------------------

[*] -> [* | text:any]
word _py-head
"from __future__ import annotations
import ctypes as _c, enum as _enum, errno as _errno, operator as _operator, os as _os

_lib = _c.CDLL(_os.path.join(_os.path.dirname(_os.path.abspath(__file__)), '%LIB%'))


class L2Error(Exception):
    '''An error of a word that is none of the system: what it said, and its number in code.'''

    def __init__(self, message, code=0):
        super().__init__(message)
        self.code = code


_len = len


def _err(code):
    if -code in _errno.errorcode:
        raise OSError(-code, _os.strerror(-code))
    raise L2Error('error %d' % code, code)


def _int(value):
    value = _operator.index(value)
    if not -(1 << 63) <= value < 1 << 63:
        raise OverflowError('%d does not fit in 64 bits' % value)
    return value


def _bytes(value):
    if isinstance(value, str):
        return value.encode('utf-8', 'surrogateescape')
    if value is None or isinstance(value, int):
        raise TypeError('a text or bytes, not %r' % (value,))
    return bytes(value)


def _ptr(value, kind=None):
    if value is None:
        return None
    if kind is not None and not isinstance(value, (kind, int)):
        raise TypeError('a %s, not %r' % (kind.__name__, value))
    if isinstance(value, (int, bytes)):
        return value
    if isinstance(value, (bytearray, memoryview)):
        return _c.addressof(_c.c_char.from_buffer(value))
    return _c.addressof(value)


def _given(value):
    '''Memory the word takes for good: it has to be the library's.'''
    if value is None or isinstance(value, int):
        return value
    if not getattr(value, '_l2_own', False):
        raise TypeError('the word keeps or frees what it is given: only what a function of this module made can be')
    value._l2_own = False
    return _c.addressof(value)


def _struct(kind, address, own=False):
    if not address:
        return None
    value = kind.from_address(address)
    value._l2_own = own
    return value


def _member(kind, value):
    try:
        return kind(value)
    except ValueError:
        return value


def _text(address, length, free=None):
    data = _c.string_at(address, length) if length > 0 else b''
    if free is not None and address:
        free(address, length)
    return data.decode('utf-8', 'surrogateescape')


class _Struct(_c.Structure):
    def __repr__(self):
        return '%s(%s)' % (type(self).__name__, ', '.join('%s=%r' % (n, getattr(self, n)) for n in self._l2_names))


def _text_field(name):
    def get(self):
        return _text(getattr(self, '_at_' + name) or 0, getattr(self, '_len_' + name))

    def put(self, value):
        data = _bytes(value)
        self.__dict__['_keep_' + name] = data
        setattr(self, '_at_' + name, _c.cast(_c.c_char_p(data), _c.c_void_p))
        setattr(self, '_len_' + name, len(data))
    return property(get, put)
"
end
compile-only

# For a library with lists (dyn_arr.sl): a Python list made one of L2's for a call, and back.
[*] -> [* | text:any]
word _py-lists
"

_lib.py_l2_list.argtypes, _lib.py_l2_list.restype = [_c.c_int64], _c.c_void_p
_lib.py_l2_list_free.argtypes, _lib.py_l2_list_free.restype = [_c.c_void_p], None


class _List:
    '''A list in L2's memory while a word runs; what the word changes in it is changed in the Python one.'''

    def __init__(self, values, kind, own=False):
        self.values, self.kind, self.own, self.address = values, kind, own, None
        if values is None or isinstance(values, int):
            self.address, self.values, self.own = values, None, True
            return
        if kind is str:
            self.keep = [_bytes(v) for v in values]
            cells = [c for b in self.keep for c in (_c.cast(_c.c_char_p(b), _c.c_void_p).value or 0, len(b))]
            if own:
                raise TypeError('the word keeps the texts of the list: only the library can make such a list')
        elif kind is float:
            cells = [float(v) for v in values]
        elif isinstance(kind, type) and issubclass(kind, _c.Structure):
            self.keep = list(values)
            cells = [_ptr(v, kind) or 0 for v in self.keep]
        else:
            cells = [_int(v) for v in values]
        self.array = ((_c.c_double if kind is float else _c.c_int64) * len(cells))(*cells)
        self.address = _lib.py_l2_list(len(cells))
        _c.memmove(_c.cast(self.address + 16, _c.POINTER(_c.c_void_p))[0], self.array, _c.sizeof(self.array))

    def done(self):
        if self.values is None:
            return
        if not self.own:
            count, _, data = _c.cast(self.address, _c.POINTER(_c.c_int64 * 3))[0]
            if isinstance(self.values, list) and (count != len(self.array) or _c.string_at(data, count * 8) != bytes(self.array)):
                self.values[:] = _list(self.address, self.kind)
            _lib.py_l2_list_free(self.address)


def _list(address, kind, own=False):
    if not address:
        return None
    count, _, data = _c.cast(address, _c.POINTER(_c.c_int64 * 3))[0]
    cells = ((_c.c_double if kind is float else _c.c_int64) * count).from_address(data)
    if kind is str:
        values = [_text(cells[i], cells[i + 1]) for i in range(0, count, 2)]
    elif kind is int or kind is float:
        values = list(cells)
    elif kind is bool:
        values = [v != 0 for v in cells]
    elif issubclass(kind, _c.Structure):
        values = [_struct(kind, v) for v in cells]
    else:
        values = [_member(kind, v) for v in cells]
    if own:
        _lib.py_l2_list_free(address)
    return values
"
end
compile-only

# For one with texts (str.sl): what a word gives away is freed once read, what it keeps is copied for it.
[*] -> [* | text:any]
word _py-texts
"

_lib.py_l2_text.argtypes, _lib.py_l2_text.restype = [_c.c_char_p, _c.c_int64, _c.c_void_p, _c.c_void_p], None
_lib.py_l2_text_free.argtypes, _lib.py_l2_text_free.restype = [_c.c_void_p, _c.c_int64], None


def _own_text(data):
    address, length = _c.c_void_p(), _c.c_int64()
    _lib.py_l2_text(data, len(data), _c.byref(address), _c.byref(length))
    return address, length
"
end
compile-only

# For one whose words throw (except.sl).
[*] -> [* | text:any]
word _py-thrown
"

_lib.py_l2_error.argtypes, _lib.py_l2_error.restype = [_c.c_void_p, _c.c_void_p, _c.c_void_p, _c.c_void_p], None


def _thrown(error):
    code, address, length = _c.c_int64(), _c.c_void_p(), _c.c_int64()
    _lib.py_l2_error(error, _c.byref(code), _c.byref(address), _c.byref(length))
    message = _text(address.value, length.value, _lib.py_l2_text_free)
    if -code.value in _errno.errorcode:
        raise OSError(-code.value, message)
    raise L2Error(message, code.value)
"
end
compile-only

# ---------------------------------------------------------------------------
#  Names and types
# ---------------------------------------------------------------------------

[*, map:any | key:any] -> [* | value:any]
word _py-get map-get drop end
compile-only

[*, a:any | b:any] -> [* | bool]
word _py-same? let a b in a nil? b nil? or if 0 ret end a b string-equal? end end
compile-only

[*, name:any | list:any] -> [* | bool]
word _py-in? let n l in " " l string-append " " string-append " " n string-append " " string-append string-contains? end end
compile-only

# The name as Python takes it: a `_` after those of the language, and of what the module calls.
[* | name:any] -> [* | name:any]
word _py-name
    let n in
        n "False None True and as assert async await break class continue def del elif else except finally for from global if import in is lambda nonlocal not or pass raise return try while with yield annotations len bytes int float str bool list type range property isinstance issubclass memoryview bytearray getattr setattr super OSError TypeError ValueError OverflowError L2Error" _py-in?
        if n "_" string-append else n end
    end
end
compile-only

# A type's name in the module.
[* | name:any] -> [* | name:any]
word _py-type-name
    "" let n out in
        n string-length for i in
            n i i 1 + string-slice let c in
                "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_" c string-contains? if c else "_" end out swap string-append out!
            end
        end
        out _py-name
    end
end
compile-only

# The form and what it is of: int, float, bool, err, ptr, text (nil), struct and enum (the type's map), list (the
# elements' type).
[* | kind:any] -> [*, form:any | of:any]
word _py-kind
    let k in
        k nil? if "int" nil ret end
        k "Err" string-equal? if "err" nil ret end
        k "str" string-equal? if "text" nil ret end
        k "List(" string-starts-with? "da_new" ct-def-exists? and if "list" k 5 k string-length 1 - string-slice ret end
        k ct-program-type let t in
            t nil? if else
                t "form" _py-get let f in
                    f "struct" string-equal? f "cstruct" string-equal? or f "cunion" string-equal? or if "struct" t ret end
                    f "enum" string-equal? f "bits" string-equal? or if "enum" t ret end
                end
                "ptr" nil ret
            end
        end
        begin
            k "int" string-equal? k "float" string-equal? or k "bool" string-equal? or k "ptr" string-equal? or if k nil ret end
            k ct-kind-info let i in
                i nil? if "int" nil ret end
                i "base" _py-get let base in
                    base nil? or-if base k string-equal? end if "int" nil ret end
                    base k!
                end
            end
        again
    end
end
compile-only

# The type in Python's words, of elements and in the annotations.
[* | kind:any] -> [* | text:any]
word _py-kind-name
    _py-kind let form of in
        form "struct" string-equal? form "enum" string-equal? or if of "name" _py-get _py-type-name ret end
        form "text" string-equal? if "str" ret end
        form "list" string-equal? if "list[" of _py-kind-name string-append "]" string-append ret end
        form "ptr" string-equal? form "err" string-equal? or if "int" ret end
        form
    end
end
compile-only

# The same, for an argument of _List and _list.
[* | kind:any] -> [* | text:any]
word _py-element let k in k _py-kind-name dup "list[" string-starts-with? if drop "int" end end end
compile-only

# ---------------------------------------------------------------------------
#  Text
# ---------------------------------------------------------------------------

[*, out:any | line:any] -> [*]
word _py-say list-append drop end
compile-only

# A word's description, and its effect, as a docstring with N spaces before it.
[*, out:any, doc:any, effect:any | indent:any] -> [*]
word _py-doc
    let out doc effect indent in
        doc nil? if "" doc! end effect nil? if "" effect! end
        doc "" string-equal? effect "" string-equal? and if ret end
        doc "" string-equal? if effect elif effect "" string-equal? if doc else doc "\n\nL2: " string-append effect string-append end
        "\\" "\\\\" string-replace "\"\"\"" "\\\"\\\"\\\"" string-replace
        dup "\"" string-ends-with? if " " string-append end
        "\n" string-split let lines in
            lines list-length for i in
                i if "" else "\"\"\"" end lines i list-get string-append
                i 1 + lines list-length == if "\"\"\"" string-append end
                let line in out line string-strip "" string-equal? if "" else indent line string-append end _py-say end
            end
        end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Types
# ---------------------------------------------------------------------------

# Whether the field is one Python sees: not of open length.
[* | field:any] -> [* | bool]
word _py-field? "open?" _py-get not end
compile-only

# A field's C type.
[* | field:any] -> [* | type:any]
word _py-field-type
    let f in
        f "size" _py-get f "count" _py-get 1 max / let size in
            f "holds" _py-get "struct" string-equal? if
                f "kind" _py-get _py-kind let form of in
                    form "struct" string-equal? if of "name" _py-get _py-type-name else "_c.c_ubyte * " size int>string string-append end
                end
            elif f "holds" _py-get "bytes" string-equal? if "_c.c_ubyte * " f "size" _py-get int>string string-append ret
            else
                f "kind" _py-get _py-kind drop let form in
                    form "float" string-equal? if size 4 == if "_c.c_float" else "_c.c_double" end
                    elif size 8 == and-if form "ptr" string-equal? form "struct" string-equal? or form "list" string-equal? or end if "_c.c_void_p"
                    else
                        "_c.c_" f "signed?" _py-get if "int" else "uint" end string-append size 8 * int>string string-append
                    end
                end
            end
        end
        f "count" _py-get 1 > f "array?" _py-get or if "(" swap string-append ") * " string-append f "count" _py-get int>string string-append end
    end
end
compile-only

# A struct's class, after those it holds.
[*, out:any, done:any | type:any] -> [*]
word _py-struct
    let out done t in
        done t "name" _py-get map-has? if ret end
        done t "name" _py-get 1 map-set drop
        t "fields" _py-get let fields in
            fields list-length for i in
                fields i list-get let f in
                    f "holds" _py-get "struct" string-equal? if
                        f "kind" _py-get _py-kind swap "struct" string-equal? if out done rot _py-struct else drop end
                    end
                end
            end
            out "" _py-say out "" _py-say
            out "class " t "name" _py-get _py-type-name string-append "(_Struct):" string-append _py-say
            out "" "struct " t "name" _py-get string-append "    " _py-doc
            out "    _layout_ = 'ms'" _py-say
            out "    _pack_ = 1" _py-say
            0 "" "" let at names texts in
                out "    _fields_ = [" _py-say
                fields list-length for i in
                    fields i list-get let f in
                        f _py-field? and-if f "offset" _py-get at < not end if
                            f "offset" _py-get at > if out at f "offset" _py-get _py-gap end
                            f "name" _py-get _py-type-name let name in
                                f "kind" _py-get "str" _py-same? f "count" _py-get 1 == and if
                                    out "        ('_at_" name string-append "', _c.c_void_p), ('_len_" string-append name string-append "', _c.c_int64)," string-append _py-say
                                    texts "    " string-append name string-append " = _text_field('" string-append name string-append "')\n" string-append texts!
                                else
                                    out "        ('" name string-append "', " string-append f _py-field-type string-append ")," string-append _py-say
                                end
                                names "'" string-append name string-append "', " string-append names!
                            end
                            f "offset" _py-get f "size" _py-get + at!
                        end
                    end
                end
                t "size" _py-get at > if out at t "size" _py-get _py-gap end
                out "    ]" _py-say
                texts "" string-equal? not if out texts 0 texts string-length 1 - string-slice _py-say end
                out "    _l2_names = (" names string-append ")" string-append _py-say
            end
        end
    end
end
compile-only

# Bytes between two fields.
[*, out:any, from:any | to:any] -> [*]
word _py-gap
    let out from to in
        out "        ('_gap_" from int>string string-append "', _c.c_ubyte * " string-append to from - int>string string-append ")," string-append _py-say
    end
end
compile-only

[*, out:any, done:any | type:any] -> [*]
word _py-enum
    let out done t in
        done t "name" _py-get map-has? if ret end
        done t "name" _py-get 1 map-set drop
        out "" _py-say out "" _py-say
        out "class " t "name" _py-get _py-type-name string-append
        t "form" _py-get "bits" string-equal? if "(_enum.IntFlag):" else "(_enum.IntEnum):" end string-append _py-say
        t "fields" _py-get let fields in
            fields list-length for i in
                fields i list-get let f in
                    out "    " f "name" _py-get _py-type-name string-append " = " string-append f "value" _py-get int>string string-append _py-say
                end
            end
            fields list-length 0 == if out "    pass" _py-say end
        end
    end
end
compile-only

# The kind's class, when it is one of a struct, an enum or a list of these.
[*, out:any, done:any | kind:any] -> [*]
word _py-need
    let out done kind in
        kind _py-kind let form of in
            form "struct" string-equal? if out done of _py-struct
            elif form "enum" string-equal? if out done of _py-enum
            elif form "list" string-equal? if out done of _py-need end
        end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  Functions
# ---------------------------------------------------------------------------

[* | par:any] -> [* | bool]
word _py-own? "item" _py-get dup nil? if drop 0 else "own " string-starts-with? end end
compile-only

[* | par:any] -> [* | bool]
word _py-or-0? "item" _py-get dup nil? if drop 0 else "|0" string-contains? end end
compile-only

# The ctypes type a parameter or a result is passed as.
[* | par:any] -> [* | type:any]
word _py-c-type
    let p in
        p "out?" _py-get if "_c.c_void_p" ret end
        p "part" _py-get 1 == if p _py-own? if "_c.c_void_p" else "_c.c_char_p" end ret end
        p "part" _py-get 2 == if "_c.c_int64" ret end
        p "class" _py-get "float" string-equal? if "_c.c_double" ret end
        p "class" _py-get "bool" string-equal? if "_c.c_int" ret end
        p "kind" _py-get _py-kind drop let form in
            form "ptr" string-equal? form "struct" string-equal? or form "list" string-equal? or if "_c.c_void_p" else "_c.c_int64" end
        end
    end
end
compile-only

# The value of an output or a result made one of Python's.
[*, par:any | raw:any] -> [* | text:any]
word _py-made
    let p raw in
        p _py-own? if ", True" else "" end let own in
            p "class" _py-get "float" string-equal? if raw ret end
            p "class" _py-get "bool" string-equal? if raw " != 0" string-append ret end
            p "kind" _py-get _py-kind let form of in
                form "struct" string-equal? if "_struct(" of "name" _py-get _py-type-name string-append ", " string-append raw string-append own string-append ")" string-append
                elif form "enum" string-equal? if "_member(" of "name" _py-get _py-type-name string-append ", " string-append raw string-append ")" string-append
                elif form "list" string-equal? if "_list(" raw string-append ", " string-append of _py-element string-append own string-append ")" string-append
                elif form "ptr" string-equal? p _py-or-0? not and if raw " or 0" string-append
                else raw end
            end
        end
    end
end
compile-only

# Whether Python can call it: no input or output is code.
[* | function:any] -> [* | bool]
word _py-callable?
    "def" _py-get ct-def-name ct-def-kinds let effect in
        effect nil? if 1 ret end
        effect "->" string-split list-length 2 > effect "Quot" string-contains? or not
    end
end
compile-only

[*, map:any, key:any | text:any] -> [*]
word _py-add let m k t in m k _py-get t list-append drop end end
compile-only

# A parameter that is an input: what stands in the def's line, what is done before the call,
# and what is given to it.
[*, work:any | par:any] -> [*]
word _py-input
    let m p in
        p "name" _py-get _py-name p "kind" _py-get _py-kind let n form of in
            p "part" _py-get 2 == if ret end
            p "part" _py-get 1 == if
                m "pars" n ": str" string-append _py-add
                m "before" "_at_" n string-append " = _bytes(" string-append n string-append ")" string-append _py-add
                p _py-own? if
                    m "before" "_at_" n string-append " = _own_text(_at_" string-append n string-append ")" string-append _py-add
                    m "args" "*_at_" n string-append _py-add
                else m "args" "_at_" n string-append ", _len(_at_" string-append n string-append ")" string-append _py-add end
                ret
            end
            m "pars" n ": " string-append p "kind" _py-get _py-kind-name string-append _py-add
            p "class" _py-get "float" string-equal? if m "args" n _py-add ret end
            p "class" _py-get "bool" string-equal? if m "args" "1 if " n string-append " else 0" string-append _py-add ret end
            form "struct" string-equal? if
                p _py-own? if m "args" "_given(" n string-append ")" string-append _py-add
                else m "args" "_ptr(" n string-append ", " string-append of "name" _py-get _py-type-name string-append ")" string-append _py-add end
            elif form "list" string-equal? if
                m "before" "_at_" n string-append " = _List(" string-append n string-append ", " string-append of _py-element string-append
                    p _py-own? if ", True" string-append end ")" string-append _py-add
                m "args" "_at_" n string-append ".address" string-append _py-add
                m "lists" "_at_" n string-append ".done()" string-append _py-add
            elif form "ptr" string-equal? if m "args" p _py-own? if "_given(" else "_ptr(" end n string-append ")" string-append _py-add
            else m "args" "_int(" n string-append ")" string-append _py-add end
        end
    end
end
compile-only

# An output a pointer is passed for; length: the next one, when it is a text's address.
[*, work:any, par:any | length:any] -> [*]
word _py-output
    let m p length in
        "_at_" p "name" _py-get string-append let n in
            m "args" "_c.byref(" n string-append ")" string-append _py-add
            m "before" n " = " string-append
                p "part" _py-get 1 == if "_c.c_void_p()"
                elif p "class" _py-get "float" string-equal? if "_c.c_double()"
                elif p "class" _py-get "bool" string-equal? if "_c.c_int()"
                else p "kind" _py-get _py-kind drop dup "ptr" string-equal? over "struct" string-equal? or swap "list" string-equal? or
                    if "_c.c_void_p()" else "_c.c_int64()" end
                end string-append _py-add
            p "kind" _py-get "Err" _py-same? if
                m "checks" "if " n string-append ".value:" string-append _py-add
                m "checks" "    _err(" n string-append ".value)" string-append _py-add
            elif p "part" _py-get 1 == if
                m "gives" "_text(" n string-append ".value, _at_" string-append length "name" _py-get string-append ".value" string-append
                    p _py-own? if ", _lib.py_l2_text_free" string-append end ")" string-append _py-add
                m "hints" "str" _py-add
            elif p "part" _py-get 0 == if
                m "gives" p n ".value" string-append _py-made _py-add
                m "hints" p "kind" _py-get _py-kind-name _py-add
            end
        end
    end
end
compile-only

# The function of the module: the arguments made ready, the call, what it gives.
[*, out:any | function:any] -> [*]
word _py-function
    map-new "pars args before lists checks gives hints" " " string-split let keys in
        keys list-length for i in keys i list-get list-new map-set end
    end
    let out f m in
        f "params" _py-get f "result" _py-get let ps res in
            ps list-length for i in
                ps i list-get let p in
                    p "out?" _py-get if m p i 1 + ps list-length < if ps i 1 + list-get else nil end _py-output
                    else m p _py-input end
                end
            end
            f "throws" map-get nip if "_thrown" elif res nil? if "" elif res "kind" _py-get "Err" _py-same? if "_err" else "" end let fails in
                res nil? fails "" string-equal? not or not if
                    m "gives" res "_result" _py-made _py-add
                    m "hints" res "kind" _py-get _py-kind-name _py-add
                end
                out "" _py-say out "" _py-say
                out "_lib." f "name" _py-get string-append ".argtypes = [" string-append
                    list-new ps list-length for i in ps i list-get _py-c-type list-append end ", " string-join string-append "]" string-append _py-say
                out "_lib." f "name" _py-get string-append ".restype = " string-append res nil? if "None" else res _py-c-type end string-append _py-say
                out "" _py-say out "" _py-say
                m "hints" _py-get let hints in
                    hints list-length 0 == if "None"
                    elif hints list-length 1 == if hints 0 list-get
                    else "tuple[" hints ", " string-join string-append "]" string-append end
                end let hint in
                    out "def " f "python" _py-get _py-name string-append "(" string-append m "pars" _py-get ", " string-join string-append
                        ") -> " string-append hint string-append ":" string-append _py-say
                end
                f "def" _py-get ct-def-name let word_ in out word_ ct-def-doc word_ ct-def-kinds "    " _py-doc end
                m "before" _py-get let before in before list-length for i in out "    " before i list-get string-append _py-say end end
                m "lists" _py-get let lists in
                    lists list-length if out "    try:" _py-say "        " else "    " end
                    res nil? if "" else "_result = " end string-append "_lib." string-append f "name" _py-get string-append
                        "(" string-append m "args" _py-get ", " string-join string-append ")" string-append out swap _py-say
                    lists list-length if
                        out "    finally:" _py-say
                        lists list-length for i in out "        " lists i list-get string-append _py-say end
                    end
                end
                fails "" string-equal? not if
                    out "    if _result:" _py-say out "        " fails string-append "(_result)" string-append _py-say
                end
                m "checks" _py-get let checks in checks list-length for i in out "    " checks i list-get string-append _py-say end end
                m "gives" _py-get let gives in
                    gives list-length if out "    return " gives ", " string-join string-append _py-say end
                end
            end
        end
    end
end
compile-only

# A word `T.NAME` with a T among its inputs is also a method of the class T.
[*, out:any, done:any | function:any] -> [*]
word _py-method
    let out done f in
        f "def" _py-get ct-def-name "." string-split let parts in
            parts list-length 2 == not if ret end
            parts 0 list-get parts 1 list-get _py-type-name let type name in
                done type map-has? not or-if type _py-kind drop "struct" string-equal? not end if ret end
                type ct-program-type "fields" _py-get let fields in
                    fields list-length for i in fields i list-get "name" _py-get name string-equal? if ret end end
                end
                # (its place among those Python sees: a text is one)
                f "params" _py-get 0 let ps at in
                    ps list-length for i in
                        ps i list-get let p in
                            p "out?" _py-get if ret end
                            p "kind" _py-get type _py-same? if
                                out "" _py-say
                                type _py-type-name "." string-append name string-append " = " string-append let left in
                                    at 0 == if out left f "python" _py-get _py-name string-append _py-say
                                    else out left "lambda self, *rest: " string-append f "python" _py-get _py-name string-append
                                        "(*rest[:%], self, *rest[%:])" "%" at int>string string-replace string-append _py-say end
                                end
                                ret
                            end
                            p "part" _py-get 2 == not if 1 at+! end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# A constant of the program's own with a number or a text.
[*, out:any | const:any] -> [*]
word _py-const
    let out d in
        d ct-def-name let name in
            name "." string-contains? if ret end
            d ct-def-ops let ops in
                ops nil? or-if ops list-length 1 == not end if ret end
                ops 0 list-get let op in
                    op "op" _py-get "int" string-equal? op "op" _py-get "literal" string-equal? or not if ret end
                    out name _py-type-name " = " string-append op "data" _py-get
                        # (a text or a float is as it was written, a number a number)
                        repr dup "\"" string-starts-with? if drop op "data" _py-get end string-append _py-say
                end
            end
        end
    end
end
compile-only

# ---------------------------------------------------------------------------
#  The module
# ---------------------------------------------------------------------------

# Whether the word may throw: it calls `throw`, or a word that does.
[*, def:any | seen:any] -> [* | bool]
word _py-throws?
    let d seen in
        d ct-def-callees let calls in
            calls list-length for i in
                calls i list-get let c in
                    c ct-def-name let name in
                        name "throw" string-equal? if 1 ret end
                        seen name map-has? not if
                            seen name 1 map-set drop
                            c seen _py-throws? if 1 ret end
                        end
                    end
                end
            end
        end
        0
    end
end
compile-only

# The word again with what it throws as one more output, 0 when it throws nothing ("": its effect has
# no form this can be added to).
[* | def:any] -> [* | source:any]
word _py-catching
    let d in
        d ct-def-name ct-def-kinds let effect in
            effect nil? or-if effect "..." string-contains? effect "||" string-contains? or effect "R:" string-contains? or end if "" ret end
            effect "->" string-split let sides in
                # (a type with an arrow is code: the word is left out)
                sides list-length 2 == not if "" ret end
                sides 1 list-get string-strip let gives in
                    gives dup "[*]" string-equal? if drop "[* | " else
                        " | " ", " string-replace 0 over string-length 1 - string-slice " | " string-append
                    end "thrown:ptr]" string-append gives!
                    d ct-def-effect let in_ out_ in
                        "" "" let names nothing in
                            in_ for i in names "i" string-append i int>string string-append " " string-append names! end
                            d ct-def-name ct-def-kinds _py-nothing nothing!
                            "\n" sides 0 list-get string-append "-> " string-append gives string-append
                            "\npreserve word py_l2_try_" string-append d ct-def-name string-append " " string-append
                            in_ if "let " string-append names string-append "in " string-append end
                            "try " string-append names string-append d ct-def-name string-append " 0 as ptr catch let thrown in " string-append
                            nothing string-append "thrown end end" string-append
                            in_ if " end" string-append end
                            " end\n" string-append
                        end
                    end
                end
            end
        end
    end
end
compile-only

# Code that leaves what the effect gives, all of it nothing.
[* | effect:any] -> [* | code:any]
word _py-nothing
    "" let effect code in
        effect _vals-sides 1 list-get _vals-side let items in
            items list-length for i in
                items i list-get 1 list-get let kind in
                    code
                        kind nil? if "0 "
                        elif kind "str" string-equal? if "\"\" "
                        elif kind "float" string-equal? if "0.0 "
                        else "0 as " kind string-append " " string-append end
                    string-append code!
                end
            end
        end
        code
    end
end
compile-only

# The words the module needs of the library, put into it.
[* | event:any] -> [*]
word _py-helpers
    "round" event-payload-get drop 1 == not if ret end
    "" let src in
        "str_free" ct-def-exists? if
            src "
[* | own text:str] -> [*]
preserve word py_l2_text_free str_free end
[* | text:str] -> [* | own copy:str]
preserve word py_l2_text str_copy end
" string-append src!
        end
        "throw" ct-def-exists? "str_free" ct-def-exists? and if
            src "
[* | error:ptr] -> [*, code:int | own text:str]
preserve word py_l2_error let error in error err_code error err_msg str_copy error err_free end end
" string-append src!
            ct-program-defs let defs in
                defs list-length for i in
                    defs i list-get let d in
                        d ct-def-own? and-if d ct-def-kind "word" string-equal? d map-new _py-throws? and end if src d _py-catching string-append src! end
                    end
                end
            end
        end
        "da_new" ct-def-exists? if
            src "
[* | n:int] -> [* | own xs:List(any)]
preserve word py_l2_list dup da_new as List(any) let n xs in xs n ! xs end end
[* | own xs:List(any)] -> [*]
preserve word py_l2_list_free da_free end
" string-append src!
        end
        src "" string-equal? not if src ct-program-add-source end
    end
end
compile-only

[* | event:any] -> [*]
word _py-write
    ct-program-c-functions let event functions in
        functions nil? if
            "[python] the plugin needs --emit-header, and --artifact shared --c-abi" ct-parser-error ret
        end
        event "artifact" event-payload-get drop let lib in
            lib "/" string-split let parts in
                parts parts list-length 1 - list-get let file in
                    # (libNAME.so)
                    file dup "lib" string-starts-with? if 3 file string-length string-slice end ".so" "" string-replace _py-type-name let module in
                        lib 0 lib string-length file string-length - string-slice module string-append ".py" string-append let path in
                            functions file module _py-module path swap ct-file-write let bad in
                                bad if "[python] cannot write " path string-append ct-parser-error
                                else "[info] wrote " path string-append puts end
                            end
                        end
                    end
                end
            end
        end
    end
end
compile-only

# The functions Python has: each word's own, or the one that catches what it throws.
[* | functions:any] -> [* | functions:any]
word _py-callers
    map-new list-new let functions catching out in
        functions list-length for i in
            functions i list-get let f in f "def" _py-get ct-def-name let name in
                name "py_l2_try_" string-starts-with? if catching name 10 name string-length string-slice f map-set drop end
            end end
        end
        functions list-length for i in
            functions i list-get let f in f "def" _py-get ct-def-name let name in
                name "py_l2_" string-starts-with? not if
                    f "python" f "name" _py-get map-set drop
                    catching name map-get if
                        map-clone "python" f "name" _py-get map-set "def" f "def" _py-get map-set "throws" 1 map-set f!
                    else drop end
                    out f list-append drop
                end
            end end
        end
        out
    end
end
compile-only

[*, functions:any, file:any | module:any] -> [* | text:any]
word _py-module
    list-new map-new let functions file module out done in
        ct-program-files 0 list-get "/" string-split dup list-length 1 - list-get let source in
            out "\"\"\"" module string-append ": made from " string-append source string-append " by `l2 python`; do not edit." string-append "\"\"\"" string-append _py-say
        end
        functions _py-callers functions!
        # (the head, whose last line has its own end)
        out _py-head "%LIB%" file string-replace
            "py_l2_list" ct-def-exists? if _py-lists string-append end
            "py_l2_text" ct-def-exists? if _py-texts string-append end
            "py_l2_error" ct-def-exists? if _py-thrown string-append end
            string-strip _py-say
        ct-program-defs let defs in
            0 defs list-length for i in
                defs i list-get let d in
                    d ct-def-own? and-if d ct-def-kind "const" string-equal? end if
                        dup 0 == if out "" _py-say out "" _py-say end 1 +
                        out d _py-const
                    end
                end
            end drop
        end
        functions list-length for i in
            functions i list-get let f in
                f "params" _py-get let ps in ps list-length for k in out done ps k list-get "kind" _py-get _py-need end end
                f "result" _py-get nil? not if out done f "result" _py-get "kind" _py-get _py-need end
            end
        end
        ct-program-types let types in
            types list-length for i in
                types i list-get let t in
                    t "own?" _py-get if
                        t "form" _py-get dup "variant" string-equal? if drop
                        else dup "enum" string-equal? swap "bits" string-equal? or if out done t _py-enum else out done t _py-struct end end
                    end
                end
            end
        end
        functions list-length for i in
            functions i list-get let f in
                f _py-callable? if out f _py-function
                else
                    out "" _py-say out "# " f "def" _py-get ct-def-name string-append " takes or leaves code, which only L2 can call." string-append _py-say
                end
            end
        end
        functions list-length for i in functions i list-get let f in f _py-callable? if out done f _py-method end end end
        out "\n" string-join "\n" string-append
    end
end
compile-only

[*] -> [*]
word plugin-init
    "program.parsed" "_py-helpers" nil ct-event-subscribe drop
    "program.built" "_py-write" nil ct-event-subscribe drop
end
compile-only
