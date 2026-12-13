#!/usr/bin/env python3
"""Translate a subset of C (main.c's code) into L2 words for l2s.

The memory model: every scalar (int, bool, int64_t, size_t, pointers,
enums) is an 8-byte cell; a char is a byte (in arrays and through
pointers); structs lay their fields out in 8-byte cells (a char array
rounded up).  Scalar locals are `with` cells; struct and array locals live
on a stack of their own (cstk).  Values are kept sign-extended (signed
types) or zero-extended (unsigned ones) in 64 bits.
"""

import re
import sys
from pycparser import c_parser, c_ast

# ---------------------------------------------------------------- types


class Ty:
    def is_int(self):
        return False

    def is_ptr(self):
        return False

    def is_scalar(self):
        return self.is_int() or self.is_ptr()


class TInt(Ty):
    def __init__(self, name, csize, signed, packed=False):
        self.name, self.csize, self.signed = name, csize, signed
        self.packed = packed    # (a 32-bit int field of a packed struct: 4 bytes)

    def is_int(self):
        return True

    def __repr__(self):
        return self.name


class TFloat(Ty):
    def __init__(self, name):
        self.name = name

    def is_int(self):
        return True     # (kept as its bits)

    csize = 8
    signed = True

    def __repr__(self):
        return self.name


class TVoid(Ty):
    def __repr__(self):
        return "void"


class TPtr(Ty):
    def __init__(self, to):
        self.to = to

    def is_ptr(self):
        return True

    def __repr__(self):
        return "%r*" % (self.to,)


class TArr(Ty):
    def __init__(self, of, n):
        self.of, self.n = of, n

    def __repr__(self):
        return "%r[%s]" % (self.of, self.n)


class TStruct(Ty):
    def __init__(self, name, union=False):
        self.name, self.union = name, union
        self.fields = None      # [(name, ty)]
        self._layout = None

    def layout(self):
        if self._layout is None and self.name in PACKED_STRUCTS and not self.union:
            if self.fields is None:
                raise Err("incomplete struct %s" % self.name)
            # (as C lays it out: 4-byte ints, 1-byte bools and chars,
            # each field at its alignment)
            offs, off, align = {}, 0, 1
            for fname, fty in self.fields:
                fty = packed_type(fty)
                s, a = packed_size_align(fty)
                off = (off + a - 1) // a * a
                offs[fname] = (off, fty)
                off += s
                align = max(align, a)
            self._layout = (offs, max((off + 7) // 8 * 8, 8))
        if self._layout is None:
            if self.fields is None:
                raise Err("incomplete struct %s" % self.name)
            offs, off, size = {}, 0, 0
            for fname, fty in self.fields:
                s = msize(fty)
                s = (s + 7) // 8 * 8
                if self.union:
                    offs[fname] = (0, fty)
                    size = max(size, s)
                else:
                    offs[fname] = (off, fty)
                    off += s
                    size = off
            self._layout = (offs, max(size, 8))
        return self._layout

    def field(self, name):
        offs, _ = self.layout()
        if name in offs:
            return offs[name]
        # anonymous members
        for fname, fty in self.fields:
            if fname is None and isinstance(fty, TStruct):
                sub = fty.layout()[0]
                if name in sub:
                    base = offs[None][0] if None in offs else 0
                    return (base + sub[name][0], sub[name][1])
        raise Err("no field %s in %s" % (name, self.name))

    def __repr__(self):
        return "struct %s" % self.name


class TFunc(Ty):
    def __init__(self, ret, params, variadic):
        self.ret, self.params, self.variadic = ret, params, variadic

    def __repr__(self):
        return "fn(%r)->%r" % (self.params, self.ret)


class Err(Exception):
    pass


INT = TInt("int", 4, True)
UINT = TInt("unsigned", 4, False)
LONG = TInt("long", 8, True)
ULONG = TInt("unsigned long", 8, False)
CHAR = TInt("char", 1, True)
SCHAR = TInt("signed char", 1, True)
UCHAR = TInt("unsigned char", 1, False)
BOOL = TInt("bool", 1, False)
VOID = TVoid()

BASIC = {
    "int": INT, "signed": INT, "signed int": INT, "unsigned": UINT, "unsigned int": UINT,
    "long": LONG, "long int": LONG, "long long": LONG, "long long int": LONG, "signed long": LONG,
    "unsigned long": ULONG, "unsigned long int": ULONG, "unsigned long long": ULONG,
    "unsigned long long int": ULONG,
    "char": CHAR, "signed char": SCHAR, "unsigned char": UCHAR, "_Bool": BOOL, "bool": BOOL,
    "short": INT, "unsigned short": UINT,
    "int64_t": LONG, "uint64_t": ULONG, "int32_t": INT, "uint32_t": UINT, "size_t": ULONG,
    "ssize_t": LONG, "uintptr_t": ULONG, "intptr_t": LONG, "uint8_t": UCHAR, "int8_t": SCHAR,
    "uint16_t": UINT, "int16_t": INT, "ptrdiff_t": LONG,
    "double": TFloat("double"), "float": TFloat("float"), "void": VOID,
}


# The structs laid out as C does (4-byte ints, 1-byte bools): the ones
# made in numbers large enough that their size is the form's memory
# traffic.  Their 32-bit int fields are read by ci32@ / cu32@ and written by
# ci32! (selfhost/l2s_ssa.sl), their bools by c@ and c!; a pointer to one of
# those fields cannot be given where an int * or bool * is wanted (an error
# here, not code reading 8 bytes).
PACKED_STRUCTS = {"IrValue", "IrBlock", "IrEdge", "IrState", "IrKey", "IrHoistKey", "IrLin", "IrAsmRegs"}
PINT = TInt("int", 4, True, packed=True)
PUINT = TInt("unsigned", 4, False, packed=True)
PBOOL = TInt("bool", 1, False, packed=True)


def is_bool(t):
    return t is BOOL or t is PBOOL


def packed_type(t):
    """A packed struct's field type: 32-bit ints as 4 bytes, bools as 1."""
    if t is BOOL:
        return PBOOL
    if isinstance(t, TInt) and t.csize == 4 and not t.packed:
        return PINT if t.signed else PUINT
    if isinstance(t, TArr):
        return TArr(packed_type(t.of), t.n)
    return t


def packed_size_align(t):
    if isinstance(t, TInt) and t.packed:
        return t.csize, t.csize
    if isinstance(t, TInt) and t.csize == 1:
        return 1, 1
    if isinstance(t, TArr):
        s, a = packed_size_align(t.of)
        return s * (t.n or 0), a
    if isinstance(t, TStruct):
        return msize(t), 8
    return msize(t), 8


def has_packed(t):
    """A pointer or array to a packed struct's 32-bit int or bool."""
    while isinstance(t, (TPtr, TArr)):
        t = t.to if isinstance(t, TPtr) else t.of
        if isinstance(t, TInt) and t.packed:
            return True
    return False


def msize(t):
    """Bytes the type takes in memory."""
    if isinstance(t, TInt) and t.packed:
        return t.csize
    if isinstance(t, TInt):
        return 1 if t.csize == 1 and t is not BOOL else 8
    if isinstance(t, (TFloat, TPtr)):
        return 8
    if isinstance(t, TArr):
        if t.n is None:
            return 0
        return msize(t.of) * t.n
    if isinstance(t, TStruct):
        return t.layout()[1]
    if isinstance(t, TFunc):
        return 8
    if isinstance(t, TVoid):
        return 1
    raise Err("size of %r" % (t,))


def is_byte(t):
    return isinstance(t, TInt) and msize(t) == 1


def is_agg(t):
    return isinstance(t, (TStruct, TArr))


# ---------------------------------------------------------------- the world


class World:
    def __init__(self):
        self.typedefs = {}
        self.structs = {}
        self.enums = {}
        self.globals = {}       # name -> [ty, offset, init node]
        self.gsize = 0
        self.funcs = {}         # name -> TFunc
        self.bodies = {}        # name -> FuncDef
        self.order = []
        self.statics = {}       # (func, name) -> global name

    def struct(self, kind, name):
        key = (kind, name)
        if key not in self.structs:
            self.structs[key] = TStruct(name, kind == "union")
        return self.structs[key]

    def add_global(self, name, ty, init):
        if isinstance(ty, TArr) and ty.n is None and init is not None:
            ty = TArr(ty.of, init_count(init))
        if name in self.globals:
            g = self.globals[name]
            if init is not None:
                g[2] = init
            if isinstance(g[0], TArr) and g[0].n is None and isinstance(ty, TArr) and ty.n is not None:
                g[0] = ty
            return
        self.globals[name] = [ty, None, init]

    def layout_globals(self):
        off = 0
        for name, g in self.globals.items():
            ty = g[0]
            if isinstance(ty, TArr) and ty.n is None and g[2] is not None:
                g[0] = ty = TArr(ty.of, init_count(g[2]))
            g[1] = off
            off += (msize(ty) + 7) // 8 * 8
        self.gsize = off


W = World()


def desig(d):
    if type(d).__name__ == "ArrayDesignator":
        return const_eval(d.expr)
    if isinstance(d, c_ast.ID):
        return d.name
    return const_eval(d)


def init_count(init):
    if isinstance(init, c_ast.Constant) and init.type == "string":
        return len(unescape(init.value[1:-1])) + 1
    n = 0
    k = 0
    for e in init.exprs:
        if isinstance(e, c_ast.NamedInitializer):
            k = desig(e.name[0])
        k += 1
        n = max(n, k)
    return n


def const_eval(node):
    if isinstance(node, c_ast.Constant):
        return parse_int(node.value) if node.type != "char" else char_value(node.value)
    if isinstance(node, c_ast.ID):
        if node.name in W.enums:
            return W.enums[node.name]
        raise Err("not a constant: %s" % node.name)
    if isinstance(node, c_ast.UnaryOp):
        v = const_eval(node.expr) if node.op != "sizeof" else None
        if node.op == "-":
            return -v
        if node.op == "+":
            return v
        if node.op == "~":
            return ~v
        if node.op == "!":
            return int(not v)
        if node.op == "sizeof":
            return msize(type_of_typename(node.expr))
    if isinstance(node, c_ast.BinaryOp):
        a, b = const_eval(node.left), const_eval(node.right)
        return {"+": lambda: a + b, "-": lambda: a - b, "*": lambda: a * b, "/": lambda: int(a / b),
                "%": lambda: a % b, "<<": lambda: a << b, ">>": lambda: a >> b, "|": lambda: a | b,
                "&": lambda: a & b, "^": lambda: a ^ b}[node.op]()
    if isinstance(node, c_ast.Cast):
        return const_eval(node.expr)
    raise Err("not a constant expression: %r" % (node,))


def parse_int(text):
    t = text.rstrip("uUlL")
    if t.startswith(("0x", "0X")):
        return int(t, 16)
    if t.startswith(("0b", "0B")):
        return int(t[2:], 2)
    if len(t) > 1 and t.startswith("0"):
        return int(t, 8)
    return int(t)


ESC = {"n": 10, "t": 9, "r": 13, "0": 0, "\\": 92, "'": 39, '"': 34, "a": 7, "b": 8, "f": 12, "v": 11, "e": 27}


def unescape(s):
    out = bytearray()
    i = 0
    while i < len(s):
        c = s[i]
        if c == "\\":
            i += 1
            c = s[i]
            if c == "x":
                j = i + 1
                while j < len(s) and s[j] in "0123456789abcdefABCDEF":
                    j += 1
                out.append(int(s[i + 1:j], 16) & 255)
                i = j
                continue
            if c in "01234567" and not (c == "0" and (i + 1 >= len(s) or s[i + 1] not in "01234567")):
                j = i
                while j < len(s) and j < i + 3 and s[j] in "01234567":
                    j += 1
                out.append(int(s[i:j], 8) & 255)
                i = j
                continue
            out.append(ESC[c])
            i += 1
            continue
        out += c.encode("utf-8")
        i += 1
    return bytes(out)


def char_value(text):
    b = unescape(text[1:-1])
    v = b[0]
    return v - 256 if v >= 128 else v


def l2_string(data):
    """An L2 string literal of those bytes."""
    out = ['"']
    for b in data:
        if b == 10:
            out.append("\\n")
        elif b == 9:
            out.append("\\t")
        elif b == 13:
            out.append("\\r")
        elif b == 34:
            out.append('\\"')
        elif b == 92:
            out.append("\\\\")
        elif b == 27:
            out.append("\\e")
        elif b == 0:
            raise Err("a NUL in a string")
        elif b < 32 or b == 127:
            raise Err("a control byte %d in a string" % b)
        else:
            out.append(chr(b) if b < 128 else bytes([b]).decode("latin-1"))
    out.append('"')
    s = "".join(out)
    if any(ord(ch) >= 128 for ch in s):
        # (raw UTF-8 bytes: the source is written as UTF-8)
        s = data.decode("utf-8")
        s = '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n").replace("\t", "\\t") + '"'
    return s


# ---------------------------------------------------------------- declarations


def type_of(node, name_out=None):
    """The Ty of a declaration's type node."""
    if isinstance(node, c_ast.TypeDecl):
        if name_out is not None:
            name_out.append(node.declname)
        return base_type(node.type)
    if isinstance(node, c_ast.PtrDecl):
        return TPtr(type_of(node.type, name_out))
    if isinstance(node, c_ast.ArrayDecl):
        of = type_of(node.type, name_out)
        n = const_eval(node.dim) if node.dim is not None else None
        return TArr(of, n)
    if isinstance(node, c_ast.FuncDecl):
        ret = type_of(node.type, name_out)
        params, variadic = [], False
        if node.args:
            for p in node.args.params:
                if isinstance(p, c_ast.EllipsisParam):
                    variadic = True
                    continue
                pt = type_of(p.type)
                if isinstance(pt, TVoid):
                    continue
                if isinstance(pt, TArr):
                    pt = TPtr(pt.of)
                params.append((p.name, pt))
        return TFunc(ret, params, variadic)
    if isinstance(node, c_ast.Typename):
        return type_of(node.type, name_out)
    raise Err("type node %r" % (node,))


def base_type(node):
    if isinstance(node, c_ast.IdentifierType):
        name = " ".join(node.names)
        if name in BASIC:
            return BASIC[name]
        if name in W.typedefs:
            return W.typedefs[name]
        raise Err("unknown type %s" % name)
    if isinstance(node, (c_ast.Struct, c_ast.Union)):
        kind = "union" if isinstance(node, c_ast.Union) else "struct"
        name = node.name or "anon%d" % id(node)
        st = W.struct(kind, name)
        if node.decls is not None and st.fields is None:
            fields = []
            for d in node.decls:
                nm = []
                ft = type_of(d.type, nm)
                fields.append((d.name, ft))
            st.fields = fields
        return st
    if isinstance(node, c_ast.Enum):
        if node.values is not None:
            v = 0
            for e in node.values.enumerators:
                if e.value is not None:
                    v = const_eval(e.value)
                W.enums[e.name] = v
                v += 1
        return INT
    raise Err("base type %r" % (node,))


def type_of_typename(node):
    if isinstance(node, c_ast.Typename):
        return type_of(node.type)
    raise Err("typename %r" % (node,))


def take_decls(ast):
    for ext in ast.ext:
        if isinstance(ext, c_ast.Typedef):
            W.typedefs[ext.name] = type_of(ext.type)
        elif isinstance(ext, c_ast.Decl):
            if isinstance(ext.type, c_ast.FuncDecl):
                ft = type_of(ext.type)
                W.funcs[ext.name] = ft
            elif ext.name is None:
                if isinstance(ext.type, (c_ast.Struct, c_ast.Union, c_ast.Enum)):
                    base_type(ext.type)     # a struct or enum declared
                else:
                    type_of(ext.type)
            else:
                ty = type_of(ext.type)
                if "extern" in (ext.storage or []) and ext.init is None:
                    W.add_global(ext.name, ty, None)
                else:
                    W.add_global(ext.name, ty, ext.init)
        elif isinstance(ext, c_ast.FuncDef):
            ft = type_of(ext.decl.type)
            W.funcs[ext.decl.name] = ft
            W.bodies[ext.decl.name] = ext
            W.order.append(ext.decl.name)


# ---------------------------------------------------------------- code


RESERVED = set("""in out end with if else while do for begin again break continue ret label goto match
here CT word const import inline macro call jmp syscall exit priority struct cstruct cunion field extern
immediate compile-only compile-time define ifdef ifndef endif elsedef r@ >r r> rdrop""".split())


class Fn:
    """One function's translation."""

    def __init__(self, name, fdef, names_used):
        self.name = name
        self.fdef = fdef
        self.ft = W.funcs[name]
        self.cells = []         # with names, in order (params first)
        self.used = set()
        self.scopes = [{}]
        self.agg = 0            # bytes of the struct and array locals
        self.loops = []         # ('loop', inc code) | ('switch', end label) | ('dowhile', cont label, end label)
        self.labels = 0
        self.lines = []
        self.depth = 1
        self.avoid = names_used
        self.ret_buf = None
        self.static_names = {}

    # -- names
    def fresh(self, cname):
        base = cname
        if base in RESERVED or base in self.avoid:
            base = base + "_"
        n = base
        k = 2
        while n in self.used:
            n = "%s_%d" % (base, k)
            k += 1
        self.used.add(n)
        return n

    def declare(self, cname, ty):
        """A local: ('cell', l2name) or ('agg', offset)."""
        if is_agg(ty):
            size = (msize(ty) + 7) // 8 * 8
            off = self.agg
            self.agg += size
            info = ("agg", off, ty)
        else:
            n = self.fresh(cname)
            self.cells.append(n)
            info = ("cell", n, ty)
        self.scopes[-1][cname] = info
        return info

    def lookup(self, cname):
        for s in reversed(self.scopes):
            if cname in s:
                return s[cname]
        return None

    def label(self, what):
        self.labels += 1
        return "%s_%s_%d" % (what, self.name, self.labels)

    # -- output
    def emit(self, *code):
        text = " ".join(peep([c for c in code if c]))
        if text:
            self.lines.append("    " * self.depth + text)

    def emit_code(self, code):
        if code:
            self.emit(" ".join(code))

    # -- the word
    def translate(self):
        params = []
        for pname, pty in self.ft.params:
            if isinstance(pty, TStruct):
                # (by value: its address, copied in)
                info = self.declare(pname, pty)
                tmp = self.fresh(pname + "_in")
                self.cells.append(tmp)
                params.append((tmp, info))
            else:
                info = self.declare(pname, pty)
                params.append((info[1], None))
        nparams = len(self.cells)
        pre = []
        for tmp, info in params:
            if info is not None:
                pre.append(self.agg_addr(info[1]) + [tmp, "@", str(msize(info[2])), "memmove"])
        body_start = len(self.lines)
        self.stmt(self.fdef.body, top=True)
        if not isinstance(self.ft.ret, TVoid) and not ends_flow(self.fdef.body.block_items or []):
            # (the end of a function that returns a value is not reached;
            # a value there keeps the stack's depth the same on every path)
            self.emit("0" if not isinstance(self.ft.ret, TStruct) else self.ret_global(self.ft.ret))
        body = self.lines[body_start:]
        self.lines = self.lines[:body_start]
        out = []
        doc = getattr(self.fdef, "_doc", None)
        if doc:
            out.extend(doc)
        # (its effect, from the C signature: the SSA form needs no guess at
        # the cells it takes and leaves, which for a word calling itself
        # costs a build for each shape tried)
        ins = [p[0] for p in params]
        if not ins:
            ins_text = "[*]"
        elif len(ins) == 1:
            ins_text = "[* | %s]" % ins[0]
        else:
            ins_text = "[*, %s | %s]" % (", ".join(ins[:-1]), ins[-1])
        out.append("#%s %s -> %s" % (self.name, ins_text, "[*]" if isinstance(self.ft.ret, TVoid) else "[* | r]"))
        sig = "word %s" % self.name
        out.append(sig)
        locals_ = self.cells[nparams:]
        if self.agg:
            locals_.append("fp__")
        params_names = [p[0] for p in params]
        names = params_names + locals_
        if names:
            if locals_:
                # (zeros written out, not a loop: -O3 knows them, and puts
                # each in its slot of the frame)
                n = len(locals_)
                for at in range(0, n, 16):
                    out.append("    " + " ".join(["0"] * min(16, n - at)))
            out.append("    with %s in" % " ".join(names))
            if self.agg:
                out.append("        cstk @ fp__ over ! %d + cstk swap !" % self.agg)
            for p in pre:
                out.append("        " + " ".join(p))
            out.extend("    " + line for line in body)
            if self.agg:
                out.append("        cstk fp__ @ !")
            out.append("    end")
        else:
            out.extend(body)
        out.append("end")
        return out

    def agg_addr(self, off):
        return ["fp__", "@"] + ([str(off), "+"] if off else [])

    # -- statements
    def stmt(self, s, top=False):
        if s is None:
            return
        m = getattr(self, "s_" + type(s).__name__, None)
        if m is None:
            raise Err("statement %s" % type(s).__name__)
        m(s, top) if type(s).__name__ == "Compound" else m(s)

    def s_Compound(self, s, top=False):
        if not top:
            self.scopes.append({})
        for item in s.block_items or []:
            self.stmt(item)
        if not top:
            self.scopes.pop()

    def s_Decl(self, s):
        if s.name is None:
            if isinstance(s.type, (c_ast.Struct, c_ast.Union, c_ast.Enum)):
                base_type(s.type)
                return
        if "static" in (s.storage or []):
            # a static local: a global of its own
            gname = "%s__%s" % (self.name, s.name)
            k = 2
            while gname in W.globals:
                gname = "%s__%s_%d" % (self.name, s.name, k)
                k += 1
            ty = type_of(s.type)
            W.add_global(gname, ty, s.init)
            W.globals[gname][1] = None
            self.scopes[-1][s.name] = ("global", gname, W.globals[gname][0])
            STATIC_SCOPE.setdefault(gname, {}).update(self.static_names)
            self.static_names[s.name] = ("global", gname, W.globals[gname][0])
            STATIC_SCOPE[gname] = dict(self.static_names)
            LATE_GLOBALS.append(gname)
            return
        if isinstance(s.type, c_ast.FuncDecl):
            return
        ty = type_of(s.type)
        if isinstance(ty, TArr) and ty.n is None and s.init is not None:
            ty = TArr(ty.of, init_count(s.init))
        info = self.declare(s.name, ty)
        if s.init is not None:
            self.init_local(info, ty, s.init)
        elif info[0] == "cell":
            self.emit(info[1], "0 !")

    def init_local(self, info, ty, init):
        if info[0] == "cell":
            code = self.conv(init, ty)
            self.emit(info[1], *code, "!")
            return
        addr = self.agg_addr(info[1])
        size = (msize(ty) + 7) // 8 * 8
        if isinstance(init, c_ast.InitList) or (isinstance(init, c_ast.Constant) and init.type == "string"):
            self.emit(*addr, str(size), "0 fill-bytes")
            self.init_list(addr, ty, init)
            return
        code, ity = self.ex(init)
        self.emit(*addr, *code, str(msize(ty)), "memmove")

    def init_list(self, addr, ty, init):
        """Stores of an initializer list at addr (zeroed already)."""
        self.emit(*self.init_tokens(addr, ty, init))

    def init_tokens(self, addr, ty, init):
        out = []
        if isinstance(init, c_ast.Constant) and init.type == "string" and isinstance(ty, TArr):
            data = unescape(init.value[1:-1])
            return out + addr + [l2_string(data), "drop", str(len(data) + 1), "memmove"]
        if isinstance(ty, TArr):
            es = msize(ty.of)
            i = -1
            for e in init.exprs:
                i += 1
                if isinstance(e, c_ast.NamedInitializer):
                    i = desig(e.name[0])
                    e = e.expr
                sub = addr + ([str(i * es), "+"] if i * es else [])
                out += self.init_one(sub, ty.of, e)
            return out
        if isinstance(ty, TStruct):
            fields = [f for f in ty.fields]
            for i, e in enumerate(init.exprs):
                if isinstance(e, c_ast.NamedInitializer):
                    fname = desig(e.name[0])
                    e = e.expr
                else:
                    fname = fields[i][0]
                off, fty = ty.field(fname)
                sub = addr + ([str(off), "+"] if off else [])
                out += self.init_one(sub, fty, e)
            return out
        raise Err("initializer list for %r" % (ty,))

    def init_one(self, sub, ty, e):
        if isinstance(e, c_ast.InitList) or (isinstance(e, c_ast.Constant) and e.type == "string" and isinstance(ty, TArr)):
            return self.init_tokens(sub, ty, e)
        if is_agg(ty):
            code, _ = self.ex(e)
            return sub + code + [str(msize(ty)), "memmove"]
        if self.is_zero(e):
            return []
        return sub + self.conv(e, ty) + [store_word(ty)]

    def e_CompoundLiteral(self, e):
        ty = type_of_typename(e.type)
        size = (msize(ty) + 7) // 8 * 8
        off = self.agg
        self.agg += size
        addr = self.agg_addr(off)
        code = addr + [str(size), "0", "fill-bytes"] + self.init_tokens(addr, ty, e.init) + addr
        return code, ty

    def is_zero(self, e):
        try:
            return const_eval(e) == 0
        except Exception:
            return False

    def s_DeclList(self, s):
        for d in s.decls:
            self.s_Decl(d)

    def s_EmptyStatement(self, s):
        pass

    def s_Typedef(self, s):
        W.typedefs[s.name] = type_of(s.type)

    def s_Return(self, s):
        tail = ["cstk fp__ @ !"] if self.agg else []
        if s.expr is None:
            self.emit(*tail, "ret")
            return
        rt = self.ft.ret
        if isinstance(rt, TStruct):
            code, _ = self.ex(s.expr)
            g = self.ret_global(rt)
            self.emit(g, *code, str(msize(rt)), "memmove", *tail, g, "ret")
            return
        code = self.conv(s.expr, rt)
        self.emit(*code, *tail, "ret")

    def ret_global(self, rt):
        gname = "%s__ret" % self.name
        if gname not in W.globals:
            W.add_global(gname, rt, None)
            LATE_GLOBALS.append(gname)
        return gname

    def s_If(self, s):
        cond = self.cond(s.cond)
        self.emit(*cond, "if")
        self.depth += 1
        self.stmt(s.iftrue)
        self.depth -= 1
        if s.iffalse is not None:
            self.emit("else")
            self.depth += 1
            self.stmt(s.iffalse)
            self.depth -= 1
        self.emit("end")

    def s_While(self, s):
        cond = self.cond(s.cond)
        self.emit("while", *cond, "do")
        self.loops.append(("loop", None))
        self.depth += 1
        self.stmt(s.stmt)
        self.depth -= 1
        self.loops.pop()
        self.emit("end")

    def s_For(self, s):
        self.scopes.append({})
        if s.init is not None:
            if isinstance(s.init, c_ast.DeclList):
                self.s_DeclList(s.init)
            else:
                self.expr_stmt(s.init)
        cond = self.cond(s.cond) if s.cond is not None else ["1"]
        inc = []
        if s.next is not None:
            inc = self.void(s.next)
        self.emit("while", *cond, "do")
        self.loops.append(("loop", inc))
        self.depth += 1
        self.stmt(s.stmt)
        if inc:
            self.emit(*inc)
        self.depth -= 1
        self.loops.pop()
        self.emit("end")
        self.scopes.pop()

    def s_DoWhile(self, s):
        if self.is_zero(s.cond):
            end = self.label("done")
            self.loops.append(("block", end))
            self.stmt(s.stmt)
            self.loops.pop()
            if self.used_labels.get(end):
                self.emit("label", end)
            return
        cont = self.label("again")
        self.emit("begin")
        self.loops.append(("dowhile", cont))
        self.depth += 1
        self.stmt(s.stmt)
        if self.used_labels.get(cont):
            self.emit("label", cont)
        self.emit(*self.cond(s.cond), "not if break end")
        self.depth -= 1
        self.loops.pop()
        self.emit("again")

    used_labels = None

    def s_Break(self, s):
        kind = self.loops[-1]
        if kind[0] in ("loop", "dowhile"):
            self.emit("break")
        else:
            self.used_labels[kind[1]] = True
            self.emit("goto", kind[1])

    def s_Continue(self, s):
        for kind in reversed(self.loops):
            if kind[0] == "loop":
                self.emit(*(kind[1] or []), "continue")
                return
            if kind[0] == "dowhile":
                self.used_labels[kind[1]] = True
                self.emit("goto", kind[1])
                return
            if kind[0] == "block":
                self.used_labels[kind[1]] = True
                self.emit("goto", kind[1])
                return
        raise Err("continue outside a loop")

    def s_Switch(self, s):
        # groups: [labels, stmts]
        groups = []
        cur = None
        items = s.stmt.block_items if isinstance(s.stmt, c_ast.Compound) else [s.stmt]

        def add_case(node):
            nonlocal cur
            if cur is None or cur[1]:
                cur = [[], []]
                groups.append(cur)
            if isinstance(node, c_ast.Case):
                cur[0].append(const_eval(node.expr))
                inner = node.stmts
            else:
                cur[0].append("default")
                inner = node.stmts
            for st in inner or []:
                if isinstance(st, (c_ast.Case, c_ast.Default)):
                    add_case(st)
                else:
                    cur[1].append(st)

        for it in items or []:
            if isinstance(it, (c_ast.Case, c_ast.Default)):
                add_case(it)
            else:
                if cur is None:
                    continue
                cur[1].append(it)
        sel = self.fresh("sw")
        self.cells.append(sel)
        end = self.label("sw_end")
        code = self.conv(s.cond, LONG)
        # the group chosen: its index (-1: none)
        self.emit(sel, *code, "!")
        default = None
        for gi, g in enumerate(groups):
            if "default" in g[0]:
                default = gi
        tests = []
        for gi, g in enumerate(groups):
            vals = [v for v in g[0] if v != "default"]
            if vals:
                tests.append((gi, vals))
        self.emit(sel, sel, "@")
        for gi, vals in tests:
            self.emit("dup %d ==" % vals[0], " ".join("over %d == or" % v for v in vals[1:]), "if drop %d else" % gi)
        self.emit("drop %d" % (default if default is not None else -1))
        if tests:
            self.emit(" ".join(["end"] * len(tests)))
        self.emit("!")
        self.loops.append(("switch", end))
        for gi, g in enumerate(groups):
            self.emit(sel, "@ %d == if" % gi)
            self.depth += 1
            stmts = list(g[1])
            # a break that ends the group: left out
            if stmts and isinstance(stmts[-1], c_ast.Break):
                stmts = stmts[:-1]
                falls = False
            else:
                falls = not ends_flow(stmts)
            for st in stmts:
                self.stmt(st)
            if falls and gi + 1 < len(groups):
                self.emit(sel, "%d !" % (gi + 1))
            elif not falls and gi + 1 < len(groups):
                self.emit(sel, "-1 !")
            self.depth -= 1
            self.emit("end")
        self.loops.pop()
        if self.used_labels.get(end):
            self.emit("label", end)

    def s_Label(self, s):
        self.emit("label", "L_%s_%s" % (self.name, s.name))
        self.stmt(s.stmt)

    def s_Goto(self, s):
        self.emit("goto", "L_%s_%s" % (self.name, s.name))

    def s_Assignment(self, s):
        self.expr_stmt(s)

    def s_UnaryOp(self, s):
        self.expr_stmt(s)

    def s_FuncCall(self, s):
        self.expr_stmt(s)

    def s_ExprList(self, s):
        for e in s.exprs:
            self.expr_stmt(e)

    def s_BinaryOp(self, s):
        self.expr_stmt(s)

    def s_TernaryOp(self, s):
        self.expr_stmt(s)

    def s_Cast(self, s):
        self.expr_stmt(s)

    def s_ID(self, s):
        pass

    def expr_stmt(self, e):
        self.emit(*self.void(e))

    def void(self, e):
        """Code of an expression whose value is not used."""
        if isinstance(e, c_ast.Assignment):
            return self.assign(e, want=False)
        if isinstance(e, c_ast.UnaryOp) and e.op in ("p++", "++", "p--", "--"):
            return self.incdec(e, want=False)
        if isinstance(e, c_ast.ExprList):
            out = []
            for x in e.exprs:
                out += self.void(x)
            return out
        if isinstance(e, c_ast.Cast) and isinstance(type_of_typename(e.to_type), TVoid):
            return self.void(e.expr)
        if isinstance(e, c_ast.TernaryOp):
            return self.cond(e.cond) + ["if"] + self.void(e.iftrue) + ["else"] + self.void(e.iffalse) + ["end"]
        if isinstance(e, c_ast.BinaryOp) and e.op in ("&&", "||"):
            c = self.cond(e.left)
            if e.op == "&&":
                return c + ["if"] + self.void(e.right) + ["end"]
            return c + ["not", "if"] + self.void(e.right) + ["end"]
        code, ty = self.ex(e)
        if isinstance(ty, TVoid):
            return code
        return code + ["drop"]

    # -- expressions
    def cond(self, e):
        """Code leaving a flag (nonzero: true)."""
        code, ty = self.ex(e)
        return code

    def conv(self, e, to):
        """e's value converted to type to (as an assignment converts)."""
        code, ty = self.ex(e)
        return code + convert(ty, to, e)

    def ex(self, e):
        if isinstance(e, (c_ast.UnaryOp, c_ast.BinaryOp)) and e.op not in ("sizeof", "&", "*", "++", "--", "p++", "p--", "&&", "||"):
            try:
                v = const_eval(e)
                ty = self.type_only_plain(e)
                if isinstance(ty, TInt):
                    if ty.csize == 8 or v >= 1 << 63:
                        v = (v + (1 << 63)) % (1 << 64) - (1 << 63) if ty.signed else v % (1 << 64)
                        if v >= 1 << 63:
                            v -= 1 << 64
                    return [str(v)], ty
            except Err:
                pass
            except KeyError:
                pass
        m = getattr(self, "e_" + type(e).__name__, None)
        if m is None:
            raise Err("expression %s" % type(e).__name__)
        return m(e)

    def e_Constant(self, e):
        if e.type == "string":
            return [l2_string(unescape(e.value[1:-1])), "drop"], TPtr(CHAR)
        if e.type == "char":
            return [str(char_value(e.value))], INT
        if e.type in ("double", "float"):
            raise Err("a float constant")
        v = parse_int(e.value)
        low = e.value.lower()
        suf = ""
        while low and low[-1] in "ul":
            suf = low[-1] + suf
            low = low[:-1]
        unsigned = "u" in suf
        if "l" in suf or v > 0x7fffffff:
            ty = ULONG if unsigned or v >= 1 << 63 else LONG
        else:
            ty = UINT if unsigned else INT
        if v >= 1 << 63:
            v -= 1 << 64
        return [str(v)], ty

    def e_ID(self, e):
        n = e.name
        if n in ("NULL", "false"):
            return ["0"], LONG
        if n == "true":
            return ["1"], INT
        if n == "stderr" or n == "stdout":
            return [{"stderr": "2", "stdout": "1"}[n]], LONG
        info = self.lookup(n)
        if info is not None:
            if info[0] == "cell":
                ty = info[2]
                return [info[1], "@"], ty
            if info[0] == "agg":
                return self.agg_addr(info[1]), info[2]
            if info[0] == "global":
                ty = info[2]
                return [info[1]] + load(ty), ty
        if n in W.enums:
            return [str(W.enums[n])], INT
        if n in W.globals:
            ty = W.globals[n][0]
            return [n] + load(ty), ty
        if n in W.funcs:
            return ["&" + n], TPtr(W.funcs[n])
        if n in INT_CONSTS:
            return [str(INT_CONSTS[n])], LONG
        raise Err("unknown name %s" % n)

    def addr(self, e):
        """Code of an lvalue's address, and its type."""
        if isinstance(e, c_ast.ID):
            info = self.lookup(e.name)
            if info is not None:
                if info[0] == "cell":
                    return [info[1]], info[2]
                if info[0] == "agg":
                    return self.agg_addr(info[1]), info[2]
                if info[0] == "global":
                    return [info[1]], info[2]
            if e.name in W.globals:
                return [e.name], W.globals[e.name][0]
            raise Err("no address of %s" % e.name)
        if isinstance(e, c_ast.StructRef):
            if e.type == "->":
                code, ty = self.ex(e.name)
                if not ty.is_ptr():
                    raise Err("-> on %r" % (ty,))
                st = ty.to
            else:
                code, st = self.addr(e.name)
            if not isinstance(st, TStruct):
                raise Err("field of %r" % (st,))
            off, fty = st.field(e.field.name)
            return code + ([str(off), "+"] if off else []), fty
        if isinstance(e, c_ast.ArrayRef):
            bcode, bty = self.ex(e.name)
            if isinstance(bty, TArr):
                et = bty.of
            elif bty.is_ptr():
                et = bty.to
            else:
                raise Err("index of %r" % (bty,))
            icode, ity = self.ex(e.subscript)
            return bcode + scaled(icode, msize(et)) + ["+"], et
        if isinstance(e, c_ast.UnaryOp) and e.op == "*":
            code, ty = self.ex(e.expr)
            if isinstance(ty, TArr):
                return code, ty.of
            return code, ty.to
        if isinstance(e, c_ast.Cast):
            return self.addr(e.expr)
        if isinstance(e, (c_ast.FuncCall, c_ast.TernaryOp, c_ast.CompoundLiteral)):
            code, ty = self.ex(e)
            if isinstance(ty, TStruct):
                return code, ty
        raise Err("not an lvalue: %s" % type(e).__name__)

    def e_StructRef(self, e):
        code, ty = self.addr(e)
        return code + load(ty), ty

    def e_ArrayRef(self, e):
        code, ty = self.addr(e)
        return code + load(ty), ty

    def e_Cast(self, e):
        to = type_of_typename(e.to_type)
        code, ty = self.ex(e.expr)
        if isinstance(to, TVoid):
            return code + ([] if isinstance(ty, TVoid) else ["drop"]), VOID
        return code + cast(ty, to), to

    def e_UnaryOp(self, e):
        op = e.op
        if op == "sizeof":
            if isinstance(e.expr, c_ast.Typename):
                return [str(msize(type_of_typename(e.expr)))], ULONG
            ty = self.type_only(e.expr)
            return [str(msize(ty))], ULONG
        if op == "&":
            if isinstance(e.expr, c_ast.ID) and e.expr.name in W.funcs and self.lookup(e.expr.name) is None:
                return ["&" + e.expr.name], TPtr(W.funcs[e.expr.name])
            code, ty = self.addr(e.expr)
            return code, TPtr(ty)
        if op == "*":
            code, ty = self.addr(e)
            return code + load(ty), ty
        if op in ("++", "--", "p++", "p--"):
            return self.incdec(e, want=True), self.type_only(e.expr)
        code, ty = self.ex(e.expr)
        if op == "-":
            t = promote(ty)
            return code + ["neg"] + fix(t), t
        if op == "+":
            return code, promote(ty)
        if op == "~":
            t = promote(ty)
            return code + ["bnot"] + fix(t), t
        if op == "!":
            return code + ["not"], INT
        raise Err("unary %s" % op)

    def type_only_plain(self, e):
        m = getattr(self, "e_" + type(e).__name__)
        saved = (list(self.lines), set(self.used), list(self.cells), self.agg, self.labels)
        try:
            _, ty = m(e)
        finally:
            self.lines, self.used, self.cells, self.agg, self.labels = saved
        return ty

    def type_only(self, e):
        """An expression's type (its code not used)."""
        saved = (list(self.lines), set(self.used), list(self.cells), self.agg, self.labels)
        try:
            _, ty = self.ex(e)
        finally:
            self.lines, self.used, self.cells, self.agg, self.labels = saved
        return ty

    def incdec(self, e, want):
        code, ty = self.addr(e.expr)
        step = msize(ty.to) if ty.is_ptr() else 1
        opw = "+" if e.op in ("++", "p++") else "-"
        ld = load(ty)
        st = store_word(ty)
        f = fix(ty) if not ty.is_ptr() else []
        if not want:
            return code + ["dup"] + ld + [str(step), opw] + f + [st]
        if e.op in ("p++", "p--"):
            # old value left
            return code + ["dup"] + ld + ["swap", "over", str(step), opw] + f + [st]
        return code + ["dup"] + ld + [str(step), opw] + f + ["dup", "rot", "swap", st]

    def assign(self, e, want):
        op = e.op
        lcode, lty = self.addr(e.lvalue)
        if isinstance(lty, TStruct):
            if op != "=":
                raise Err("struct op=")
            rcode, rty = self.ex(e.rvalue)
            code = lcode + rcode + [str(msize(lty)), "memmove"]
            if want:
                raise Err("struct assignment as a value")
            return code
        if op == "=":
            rcode = self.conv(e.rvalue, lty)
        else:
            bop = op[:-1]
            cur = (["dup"] + load(lty))
            rcode, rty = self.ex(e.rvalue)
            vcode, vty = binop(bop, cur, lty, rcode, rty)
            rcode = vcode + convert(vty, lty, None)
            if want:
                return lcode + rcode + ["dup", "rot", "swap", store_word(lty)]
            return lcode + rcode + [store_word(lty)]
        if want:
            return rcode + ["dup"] + lcode + ["swap", store_word(lty)]
        return lcode + rcode + [store_word(lty)]

    def e_Assignment(self, e):
        return self.assign(e, want=True), self.type_only(e.lvalue)

    def e_BinaryOp(self, e):
        op = e.op
        if op in ("&&", "||"):
            a = self.cond(e.left)
            b = self.cond(e.right)
            nb = [] if boolish(e.right) else ["0", "!="]
            if op == "&&":
                return a + ["if"] + b + nb + ["else", "0", "end"], INT
            return a + ["if", "1", "else"] + b + nb + ["end"], INT
        acode, aty = self.ex(e.left)
        bcode, bty = self.ex(e.right)
        return binop(op, acode, aty, bcode, bty)

    def e_TernaryOp(self, e):
        c = self.cond(e.cond)
        a, aty = self.ex(e.iftrue)
        b, bty = self.ex(e.iffalse)
        ty = aty
        if aty.is_int() and bty.is_int():
            ty = arith(aty, bty)
        elif bty.is_ptr() and not aty.is_ptr():
            ty = bty
        return c + ["if"] + a + ["else"] + b + ["end"], ty

    def e_ExprList(self, e):
        code = []
        for x in e.exprs[:-1]:
            code += self.void(x)
        c, t = self.ex(e.exprs[-1])
        return code + c, t

    def e_FuncCall(self, e):
        name = e.name.name if isinstance(e.name, c_ast.ID) else None
        args = e.args.exprs if e.args else []
        if name in SPECIAL:
            return SPECIAL[name](self, args)
        if name is not None and self.lookup(name) is None and name in W.funcs:
            ft = W.funcs[name]
            code = []
            for i, a in enumerate(args):
                if i < len(ft.params):
                    pt = ft.params[i][1]
                    if isinstance(pt, TStruct):
                        c, _ = self.ex(a)
                        code += c
                    else:
                        code += self.conv(a, pt)
                else:
                    c, t = self.ex(a)
                    code += c
            if ft.variadic:
                code.append(str(len(args) - len(ft.params)))
            CALLED.add(name)
            if name not in W.bodies:
                name = "c-" + name
            return code + [name], ft.ret
        # through a pointer
        fcode, fty = self.ex(e.name)
        ft = fty.to if fty.is_ptr() else fty
        code = []
        for i, a in enumerate(args):
            code += self.conv(a, ft.params[i][1]) if i < len(ft.params) else self.ex(a)[0]
        return code + fcode + ["call"], ft.ret

    def e_InitList(self, e):
        raise Err("an initializer list in an expression")



INTRE = re.compile(r"-?\d+$")


def split_tokens(text):
    """L2 tokens of a line of code (a string literal one token)."""
    toks = []
    i = 0
    n = len(text)
    while i < n:
        if text[i] == " ":
            i += 1
            continue
        if text[i] == '"':
            j = i + 1
            while text[j] != '"':
                if text[j] == "\\":
                    j += 1
                j += 1
            toks.append(text[i:j + 1])
            i = j + 1
            continue
        if text[i] == "'" and i + 2 < n and (text[i + 2] == "'" or text[i + 1] == "\\"):
            j = text.index("'", i + 2 if text[i + 1] != "\\" else i + 3)
            toks.append(text[i:j + 1])
            i = j + 1
            continue
        j = i
        while j < n and text[j] != " ":
            j += 1
        toks.append(text[i:j])
        i = j
    return toks


def peep(code):
    toks = []
    for c in code:
        toks += split_tokens(c)
    out = []
    for t in toks:
        out.append(t)
        while True:
            if len(out) >= 4 and out[-1] == "+" and out[-3] == "+" and INTRE.match(out[-2]) and INTRE.match(out[-4]) \
                    and (len(out) < 5 or not INTRE.match(out[-5])):
                v = int(out[-4]) + int(out[-2])
                out[-4:] = [str(v), "+"]
                continue
            if len(out) >= 2 and out[-1] == "+" and out[-2] == "0":
                out[-2:] = []
                continue
            if len(out) >= 3 and out[-1] == "shl" and INTRE.match(out[-2]) and INTRE.match(out[-3]):
                v = (int(out[-3]) << int(out[-2])) & ((1 << 64) - 1)
                if v >= 1 << 63:
                    v -= 1 << 64
                out[-3:] = [str(v)]
                continue
            if len(out) >= 3 and out[-1] == "*" and INTRE.match(out[-2]) and INTRE.match(out[-3]):
                v = (int(out[-3]) * int(out[-2])) & ((1 << 64) - 1)
                if v >= 1 << 63:
                    v -= 1 << 64
                out[-3:] = [str(v)]
                continue
            break
    return [t for t in out if t]


def boolish(node):
    if isinstance(node, c_ast.BinaryOp) and node.op in ("==", "!=", "<", ">", "<=", ">=", "&&", "||"):
        return True
    if isinstance(node, c_ast.UnaryOp) and node.op == "!":
        return True
    if isinstance(node, c_ast.ID) and node.name in ("true", "false"):
        return True
    if isinstance(node, c_ast.Constant) and node.value in ("0", "1"):
        return True
    return False


def ends_flow(stmts):
    if not stmts:
        return False
    last = stmts[-1]
    if isinstance(last, (c_ast.Return, c_ast.Break, c_ast.Continue, c_ast.Goto)):
        return True
    if isinstance(last, c_ast.Compound):
        return ends_flow(last.block_items or [])
    if isinstance(last, c_ast.FuncCall) and isinstance(last.name, c_ast.ID) and last.name.name in ("exit", "abort"):
        return True
    return False


def load(ty):
    if is_agg(ty) or isinstance(ty, TFunc):
        return []
    if isinstance(ty, TInt) and ty.packed:
        if ty.csize == 1:
            return ["c@"]
        return ["ci32@"] if ty.signed else ["cu32@"]
    if is_byte(ty):
        return ["c@"] + (["sx8"] if ty.signed else [])
    return ["@"]


def store_word(ty):
    if isinstance(ty, TInt) and ty.packed:
        return "c!" if ty.csize == 1 else "ci32!"
    if is_byte(ty):
        return "c!"
    if is_agg(ty):
        raise Err("store of %r" % (ty,))
    return "!"


def scaled(code, size):
    if size == 1:
        return code
    if size & (size - 1) == 0:
        return code + [str(size.bit_length() - 1), "shl"]
    return code + [str(size), "*"]


def promote(t):
    if isinstance(t, TInt) and t.csize < 4:
        return INT
    if isinstance(t, TInt) and t.packed:
        return INT if t.signed else UINT
    return t


def arith(a, b):
    """The usual arithmetic conversions."""
    a, b = promote(a), promote(b)
    if a.is_ptr():
        return a
    if b.is_ptr():
        return b
    if isinstance(a, TFloat) or isinstance(b, TFloat):
        raise Err("float arithmetic")
    if a.csize == b.csize:
        if a.signed == b.signed:
            return a
        return a if not a.signed else b
    big, small = (a, b) if a.csize > b.csize else (b, a)
    return big


def fix(t):
    """Code keeping a value of type t in its range after an operation (none:
    the values of 32-bit ints stay in their range here)."""
    return []


def binop(op, acode, aty, bcode, bty):
    if op in ("+", "-") and (aty.is_ptr() or isinstance(aty, TArr) or bty.is_ptr() or isinstance(bty, TArr)):
        pa = aty.is_ptr() or isinstance(aty, TArr)
        pb = bty.is_ptr() or isinstance(bty, TArr)
        if pa and pb:
            if op != "-":
                raise Err("pointer + pointer")
            et = aty.to if aty.is_ptr() else aty.of
            s = msize(et)
            return acode + bcode + ["-"] + ([str(s), "/"] if s != 1 else []), LONG
        if pa:
            et = aty.to if aty.is_ptr() else aty.of
            pt = aty if aty.is_ptr() else TPtr(aty.of)
            return acode + scaled(bcode, msize(et)) + [op], pt
        et = bty.to if bty.is_ptr() else bty.of
        pt = bty if bty.is_ptr() else TPtr(bty.of)
        return scaled(acode, msize(et)) + bcode + [op], pt
    if op in ("==", "!=", "<", ">", "<=", ">="):
        if aty.is_ptr() or bty.is_ptr() or isinstance(aty, TArr) or isinstance(bty, TArr):
            unsigned = True
        else:
            t = arith(aty, bty)
            unsigned = not t.signed
        w = op
        if unsigned and op not in ("==", "!="):
            w = "u" + op
        return acode + bcode + [w], INT
    t = arith(aty, bty)
    if op in ("<<", ">>"):
        t = promote(aty)
        if op == "<<":
            return acode + bcode + ["shl"] + fix(t), t
        return acode + bcode + (["sar"] if t.signed else ["shr"]), t
    words = {"+": "+", "-": "-", "*": "*", "&": "band", "|": "bor", "^": "bxor"}
    if op in words:
        return acode + bcode + [words[op]] + fix(t), t
    if op == "/":
        return acode + bcode + (["/"] if t.signed else ["u/"]) + fix(t), t
    if op == "%":
        return acode + bcode + (["%"] if t.signed else ["u%"]) + fix(t), t
    raise Err("binary %s" % op)


def cast(frm, to):
    if isinstance(to, TVoid):
        return ["drop"]
    if is_bool(to):
        return [] if is_bool(frm) else ["0", "!="]
    if isinstance(to, TInt) and isinstance(frm, (TInt, TPtr)) or (isinstance(to, TInt) and isinstance(frm, TArr)):
        fs = 8 if not isinstance(frm, TInt) else frm.csize
        fsg = False if not isinstance(frm, TInt) else frm.signed
        if to.csize == 1:
            return ["sx8"] if to.signed else ["255", "band"]
        if to.csize == 4:
            if fs == 4 and fsg == to.signed:
                return []
            if fs < 4:
                return [] if to.signed or not fsg else ["zx32"]
            return ["sx32"] if to.signed else ["zx32"]
        # to 64 bits
        if fs == 4 and not fsg:
            return []
        return []
    return []


def convert(frm, to, node):
    """An implicit conversion (assignment, argument, return)."""
    if has_packed(frm) and not has_packed(to) and not (isinstance(to, TPtr) and isinstance(to.to, TVoid)):
        raise Err("a pointer to a packed struct's int given as %r" % (to,))
    if is_bool(to):
        if is_bool(frm) or boolish(node):
            return []
        if isinstance(node, c_ast.Constant):
            try:
                v = parse_int(node.value)
                if v in (0, 1):
                    return []
            except Exception:
                pass
        return ["0", "!="]
    if isinstance(to, TInt) and isinstance(frm, TInt) and to.csize < frm.csize:
        if isinstance(node, c_ast.Constant):
            return []
        return cast(frm, to)
    return []


INT_CONSTS = {"INT32_MIN": -2 ** 31, "INT32_MAX": 2 ** 31 - 1, "INT64_MIN": -2 ** 63, "INT64_MAX": 2 ** 63 - 1,
              "INT_MAX": 2 ** 31 - 1, "INT_MIN": -2 ** 31, "SIZE_MAX": -1, "UINT64_MAX": -1, "LLONG_MAX": 2 ** 63 - 1,
              "LONG_MAX": 2 ** 63 - 1, "LLONG_MIN": -2 ** 63}

EXPORT_STRUCTS = ["Word", "Definition", "AsmDefinition", "StackEffect", "Op", "EmitContext", "FunctionEmitter",
                  "Parser", "Form", "StrMap", "IrRegWord", "Fx"]
CALLED = set()
STATIC_SCOPE = {}
LATE_GLOBALS = []

# ---------------------------------------------------------------- special calls


def sp_vec_push(fn, args):
    vcode, vty = fn.ex(args[0])
    st = vty.to
    off, dty = st.field("data")
    et = dty.to
    size = msize(et)
    if is_agg(et):
        c, _ = fn.ex(args[1])
        return vcode + c + [str(size), "vec-push-agg"], VOID
    c = fn.conv(args[1], et)
    if size == 1:
        return vcode + c + ["vec-push-byte"], VOID
    return vcode + c + ["vec-push"], VOID


def sp_vec_init(fn, args):
    vcode, vty = fn.ex(args[0])
    return vcode + ["vec-init"], VOID


def sp_vec_free(fn, args):
    vcode, vty = fn.ex(args[0])
    return vcode + ["vec-free"], VOID


def fmt_parts(fmt):
    """A printf format: [('lit', bytes) | ('d'|'u'|'s'|'c'|'.*s'|'x', None)]."""
    out = []
    i = 0
    lit = bytearray()
    while i < len(fmt):
        c = fmt[i]
        if c != ord("%"):
            lit.append(c)
            i += 1
            continue
        j = i + 1
        m = re.match(rb"([-0-9]*)(\.\*)?(hh|h|ll|l|z|j|t)?([diuxXscp%])", fmt[j:])
        if not m:
            raise Err("format %r" % fmt[i:i + 6])
        width, prec, size, conv = m.groups()
        i = j + m.end()
        if conv == b"%":
            lit.append(ord("%"))
            continue
        if lit:
            out.append(("lit", bytes(lit)))
            lit = bytearray()
        if width:
            raise Err("a width in a format")
        if prec:
            if conv != b"s":
                raise Err("precision")
            out.append((".*s", None))
            continue
        k = conv.decode()
        if k == "i":
            k = "d"
        if k in ("x", "X", "p"):
            k = "x"
        out.append((k, None))
    if lit:
        out.append(("lit", bytes(lit)))
    return out


def fmt_code(fn, fmt_node, args):
    """Code appending a formatted text to the text buffer (tx)."""
    if not (isinstance(fmt_node, c_ast.Constant) and fmt_node.type == "string"):
        if isinstance(fmt_node, c_ast.ID) or True:
            c, _ = fn.ex(fmt_node)
            if args:
                raise Err("a format not constant")
            return c + ["tx-cstr"]
    fmt = unescape(fmt_node.value[1:-1])
    parts = fmt_parts(fmt)
    code = []
    ai = 0
    for kind, data in parts:
        if kind == "lit":
            code += [l2_string(data), "tx-append"]
            continue
        if kind == ".*s":
            c1 = fn.conv(args[ai], LONG)
            c2, _ = fn.ex(args[ai + 1])
            ai += 2
            code += c2 + c1 + ["tx-append"]
            continue
        c, t = fn.ex(args[ai])
        ai += 1
        if kind == "d":
            code += c + ["tx-int"]
        elif kind == "u":
            code += c + ["tx-uint"]
        elif kind == "x":
            code += c + ["tx-hex"]
        elif kind == "s":
            code += c + ["tx-cstr"]
        elif kind == "c":
            code += c + ["tx-char"]
    if ai != len(args):
        raise Err("format arguments")
    return code


def sp_str_printf(fn, args):
    return ["tx-begin"] + fmt_code(fn, args[0], args[1:]) + ["tx-string"], TPtr(CHAR)


def sp_snprintf(fn, args):
    bcode, _ = fn.ex(args[0])
    scode = fn.conv(args[1], LONG)
    return ["tx-begin"] + fmt_code(fn, args[2], args[3:]) + bcode + scode + ["tx-into"], INT


def sp_fprintf(fn, args):
    fcode = fn.conv(args[0], LONG)
    return ["tx-begin"] + fmt_code(fn, args[1], args[2:]) + fcode + ["tx-write"], INT


def sp_printf(fn, args):
    return ["tx-begin"] + fmt_code(fn, args[0], args[1:]) + ["1", "tx-write"], INT


def sp_ir_emitf(fn, args):
    lcode, _ = fn.ex(c_ast.StructRef(args[0], "->", c_ast.ID("out")))
    return lcode + ["tx-begin"] + fmt_code(fn, args[1], args[2:]) + ["tx-string", "c-emit_line"], VOID


def sp_sscanf(fn, args):
    code = []
    c, _ = fn.ex(args[0])
    code += c
    c, _ = fn.ex(args[1])
    code += c
    for a in args[2:]:
        c, _ = fn.ex(a)
        code += c
    return code + [str(len(args) - 2), "c-sscanf"], INT


def sp_ctz(fn, args):
    return fn.conv(args[0], ULONG) + ["ctz64"], INT


def sp_va(fn, args):
    raise Err("va_* outside the format words")


SPECIAL = {
    "__vec_push": sp_vec_push, "__vec_init": sp_vec_init, "__vec_free": sp_vec_free,
    "str_printf": sp_str_printf, "snprintf": sp_snprintf, "fprintf": sp_fprintf, "printf": sp_printf,
    "ir_emitf": sp_ir_emitf, "sscanf": sp_sscanf, "__builtin_ctzll": sp_ctz,
}


# ---------------------------------------------------------------- globals


def global_init_code(name, ty, init, fn):
    """Code storing a global's initializer at its address."""
    addr = [name]
    if init is None:
        return []
    if isinstance(init, c_ast.InitList) or (isinstance(init, c_ast.Constant) and init.type == "string" and isinstance(ty, TArr)):
        fn.lines = []
        fn.init_list(addr, ty, init)
        return fn.lines
    fn.lines = []
    if is_agg(ty):
        raise Err("aggregate global from an expression")
    fn.emit(*addr, *fn.conv(init, ty), store_word(ty))
    return fn.lines


# ---------------------------------------------------------------- driver


def main():
    src_path, out_path = sys.argv[1], sys.argv[2]
    names_avoid = set()
    if len(sys.argv) > 3:
        names_avoid = set(open(sys.argv[3]).read().split())
    text = open(src_path).read()
    # (comments before function definitions kept, by the function's name)
    docs = {}
    for m in re.finditer(r"((?:/\*(?:[^*]|\*(?!/))*\*/\s*)+)(?:static\s+)?(?:inline\s+)?[\w\s\*]+?\b(\w+)\s*\(", text):
        docs[m.group(2)] = m.group(1)
    parser = c_parser.CParser()
    ast = parser.parse(text, filename=src_path)
    take_decls(ast)
    out = []
    errors = []
    for name in W.order:
        fdef = W.bodies[name]
        avoid = set(W.funcs) | set(W.globals) | names_avoid | WORDS_USED
        fn = Fn(name, fdef, avoid)
        fn.used_labels = {}
        doc = docs.get(name)
        if doc:
            lines = []
            for c in re.findall(r"/\*((?:[^*]|\*(?!/))*)\*/", doc):
                for l in c.strip().splitlines():
                    l = l.strip()
                    if l.startswith("*"):
                        l = l[1:].strip()
                    lines.append(("# " + l).rstrip())
            fdef._doc = lines
        try:
            out.append("\n".join(fn.translate()))
        except Err as ex:
            errors.append("%s: %s" % (name, ex))
            out.append("# (not translated: %s: %s)" % (name, ex))
    W.layout_globals()
    # the globals' initializers
    gfn = Fn.__new__(Fn)
    gfn.scopes = [{}]
    gfn.depth = 1
    gfn.lines = []
    gfn.used = set()
    gfn.cells = []
    gfn.agg = 0
    gfn.labels = 0
    gfn.loops = []
    gfn.avoid = set()
    gfn.used_labels = {}
    inits = []
    for name, (ty, off, init) in W.globals.items():
        gfn.scopes = [STATIC_SCOPE.get(name, {})]
        try:
            inits.extend(global_init_code(name, ty, init, gfn))
        except Err as ex:
            errors.append("global %s: %s" % (name, ex))
    with open(out_path, "w") as f:
        f.write("# Generated by tools/gen_l2s_ssa.py from main.c's SSA form (-O3): do not edit.\n"
                "# The C translated as c2l2.py does; selfhost/l2s_ssa.sl gives it its C world.\n\n")
        f.write("# -- the globals (%d bytes)\n" % W.gsize)
        for name, (ty, off, init) in W.globals.items():
            f.write("inline word %s cglob @ %d + end\n" % (name, off))
        f.write("\n# -- the layouts of the structs the C world's glue makes and reads\n")
        for sname in EXPORT_STRUCTS:
            st = W.structs.get(("struct", sname))
            offs, size = st.layout()
            f.write("inline word %s.size %d end\n" % (sname, size))
            for fname, (off, fty) in offs.items():
                f.write("inline word %s.%s %d end\n" % (sname, fname, off))
        f.write("\nword cglob-init\n    cglob %d halloc dup %d 0 fill-bytes !\n" % (W.gsize, W.gsize))
        for l in inits:
            f.write(l + "\n")
        f.write("end\n\n")
        for o in out:
            f.write(o + "\n\n")
    for e in errors:
        print("error:", e, file=sys.stderr)
    # the layouts, for hand-written code (with L2S_SSA_LAYOUT set)
    import os
    if os.environ.get("L2S_SSA_LAYOUT"):
        with open(out_path + ".layout", "w") as f:
            for (kind, sname), st in sorted(W.structs.items(), key=lambda kv: kv[0][1]):
                if st.fields is None or sname.startswith("anon"):
                    continue
                offs, size = st.layout()
                f.write("%s %s size %d\n" % (kind, sname, size))
                for fname, (off, fty) in offs.items():
                    f.write("    %s %d %r\n" % (fname, off, fty))
            for n, v in sorted(W.enums.items()):
                f.write("enum %s %d\n" % (n, v))
        print("functions:", len(W.order), "errors:", len(errors), file=sys.stderr)
        print("called but not defined:", sorted(n for n in CALLED if n not in W.bodies), file=sys.stderr)
    if errors:
        sys.exit(1)

WORDS_USED = set("""@ ! c@ c! + - * / % u/ u% shl shr sar band bor bxor bnot not neg == != < > <= >= u< u> u<=
u>= dup drop swap over rot nip memmove fill-bytes sx8 sx32 zx32 vec-push vec-push-byte vec-push-agg vec-init vec-free
tx-begin tx-append tx-int tx-uint tx-hex tx-cstr tx-char tx-string tx-into tx-write tx-emit-line c-sscanf ctz64 cstk
cglob halloc fp__""".split())

if __name__ == "__main__":
    main()
