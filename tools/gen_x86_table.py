#!/usr/bin/env python3
"""The x86-64 instruction table of the own assembler, from NASM's.

The native encoder (main.c's, which l2s carries translated by
tools/gen_l2s_ssa.py) encodes the instructions it has no hand-written case
for from NASM's instruction table, matched and encoded as NASM matches and
encodes them, so that it writes NASM's bytes.  This script turns NASM's
x86/insns.dat (with the operand flags of include/opflags.h and
include/nasm.h) into the table main.c carries: one line per template of an
instruction valid in 64-bit mode, in NASM's order,

    mnemonic nops opflags... decoflags... iflags bytecode

(numbers in hex; the bytecode is NASM's, as its insns.pl compiles it; the
iflags are the bits below).

    python3 tools/gen_x86_table.py --nasm-src DIR           # rewrite main.c's
    python3 tools/gen_x86_table.py --nasm-src DIR --check   # up to date?

DIR is a NASM 2.16.03 source tree (the table was made from that release).
"""

from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAIN_C = ROOT / "main.c"

C_BEGIN = "/* ---- x86-64 instruction table (tools/gen_x86_table.py; do not edit) ---- */"
C_END = "/* ---- end of the x86-64 instruction table ---- */"

# The template flags the encoder reads (iflags), one bit each; AR<n> is
# kept as n + 1 in IF_AR_SHIFT's three bits.
IFLAG_BITS = {
    "SM": 0, "SM2": 1, "SB": 2, "SW": 3, "SD": 4, "SQ": 5, "SO": 6, "SY": 7, "SZ": 8, "SIZE": 9,
    "ANYSIZE": 10, "SX": 14, "LONG": 15, "OPT": 16, "NOHLE": 17, "BND": 18, "MIB": 19, "SIB": 20,
    "VEX": 21, "EVEX": 22, "LATEVEX": 23, "LOCK": 24, "LOCK1": 25,
}
IF_AR_SHIFT = 11

NASM_NOTICE = """\
Derived from NASM's x86/insns.dat (NASM 2.16.03):
  Copyright 1996-2024 The NASM Authors - All Rights Reserved
  See the file AUTHORS included with the NASM distribution for
  the specific copyright holders.

  Redistribution and use in source and binary forms, with or without
  modification, are permitted provided that the following
  conditions are met:

  * Redistributions of source code must retain the above copyright
    notice, this list of conditions and the following disclaimer.
  * Redistributions in binary form must reproduce the above
    copyright notice, this list of conditions and the following
    disclaimer in the documentation and/or other materials provided
    with the distribution.

    THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND
    CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES,
    INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF
    MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
    DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR
    CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL,
    SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT
    NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
    LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
    HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN
    CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR
    OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE,
    EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE."""


# ---- the operand flags (include/opflags.h, include/nasm.h) ----------------

def c_constants(texts: list) -> dict:
    """The #define NAME value constants of C headers that are expressions
    of numbers, other constants and the OP_GEN* macros."""
    env = {
        "OP_GENMASK": lambda bits, shift: ((1 << bits) - 1) << shift,
        "OP_GENBIT": lambda bit, shift: 1 << (shift + bit),
        "OP_GENVAL": lambda val, bits, shift: (val & ((1 << bits) - 1)) << shift,
    }
    defines = {}
    macros = {}
    for text in texts:
        text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
        for m in re.finditer(r"^#define\s+(\w+)(\(([^)]*)\))?\s+(.+)$", text, re.M):
            name, params, body = m.group(1), m.group(3), m.group(4).strip()
            if params is not None:
                macros[name] = ([p.strip() for p in params.split(",")], body)
            else:
                defines[name] = body
    for name, (params, body) in macros.items():
        if name in env:
            continue
        py = body.replace("UINT64_C", "")
        try:
            env[name] = eval(f"lambda {', '.join(params)}: {py}", env)  # noqa: S307 - our own header text
        except SyntaxError:
            pass
    values = env
    pending = dict(defines)
    for _ in range(20):
        progress = False
        for name, body in list(pending.items()):
            py = body.replace("UINT64_C", "")
            try:
                value = eval(py, env)  # noqa: S307
            except Exception:
                continue
            if isinstance(value, int):
                values[name] = value
                progress = True
            del pending[name]
        if not progress:
            break
    return {name: value for name, value in values.items() if isinstance(value, int)}


# ---- insns.dat, as NASM's insns.pl reads it --------------------------------

CONDS = {"o": 0, "no": 1, "c": 2, "nc": 3, "z": 4, "nz": 5, "na": 6, "a": 7, "s": 8, "ns": 9, "pe": 10,
         "po": 11, "l": 12, "nl": 13, "ng": 14, "g": 15, "ae": 3, "b": 2, "be": 6, "e": 4, "ge": 13,
         "le": 14, "nae": 2, "nb": 3, "nbe": 7, "ne": 5, "nge": 12, "nle": 15, "np": 11, "p": 10}


def relaxed_forms(fields: list) -> list:
    out = [fields]
    ops = fields[1].split(",")
    if "*" not in fields[1]:
        return out
    opmask = 0
    for i, op in enumerate(ops):
        if op.endswith("*") and i:
            opmask |= 1 << i
    for oi in range(1, 1 << len(ops)):
        if oi & ~opmask:
            continue
        kept = [op for j, op in enumerate(ops) if not (oi >> j) & 1]
        out.append([fields[0], ",".join(kept), fields[2], fields[3], oi])
    return out


def conditional_forms(field_list: list) -> list:
    out = []
    for fields in field_list:
        if "cc" not in fields[0]:
            out.append(fields)
            continue
        for cc in sorted(CONDS):
            name = fields[0].replace("cc", cc.upper(), 1)
            code = re.sub(r"\b([0-9a-f]{2})\+c\b", lambda m: f"{int(m.group(1), 16) ^ CONDS[cc]:02x}", fields[2],
                          count=1)
            out.append([name, fields[1], code, fields[3], fields[4]])
    return out


IMM_CODES = {"ib": 0o20, "ib,u": 0o24, "iw": 0o30, "ib,s": 0o274, "iwd": 0o34, "id": 0o40, "id,s": 0o254,
             "iwdq": 0o44, "rel8": 0o50, "iq": 0o54, "rel16": 0o60, "rel": 0o64, "rel32": 0o70, "seg": 0o74}
PLAIN_CODES = {
    "o16": 0o320, "o32": 0o321, "odf": 0o322, "o64": 0o324, "o64nw": 0o323, "a16": 0o310, "a32": 0o311,
    "adf": 0o312, "a64": 0o313, "!osp": 0o364, "!asp": 0o365, "f2i": 0o332, "f3i": 0o333, "mustrep": 0o336,
    "mustrepne": 0o337, "rex.l": 0o334, "norexb": 0o314, "norexx": 0o315, "norexr": 0o316, "norexw": 0o317,
    "repe": 0o335, "nohi": 0o325, "nof3": 0o326, "norep": 0o331, "wait": 0o341, "resb": 0o340, "np": 0o360,
    "jcc8": 0o370, "jmp8": 0o371, "jlen": 0o373, "hlexr": 0o271, "hlenl": 0o272, "hle": 0o273,
    "vsibx": 0o374, "vm32x": 0o374, "vm64x": 0o374, "vsiby": 0o375, "vm32y": 0o375, "vm64y": 0o375,
    "vsibz": 0o376, "vm32z": 0o376, "vm64z": 0o376,
}
TUPLES = {"": 0, "fv": 1, "hv": 2, "fvm": 3, "t1s8": 4, "t1s16": 5, "t1s": 6, "t1f32": 7, "t1f64": 8,
          "t2": 9, "t4": 10, "t8": 11, "hvm": 12, "qvm": 13, "ovm": 14, "m128": 15, "dup": 16}


def byte_code_compile(text: str, relax: int, where: str) -> list:
    m = re.match(r"^(([^\s:]*):*([^\s:]*):|)\s*(.*\S)\s*$", text)
    if not m:
        raise ValueError(f"{where}: cannot parse [{text}]")
    opr, tuple_name, opc = (m.group(2) or "").lower(), (m.group(3) or "").lower(), m.group(4).lower()
    codes: list = []
    oppos: dict = {}
    op = 0
    for c in opr:
        if c == "+":
            op -= 1
        else:
            if relax & 1:
                op -= 1
            relax >>= 1
            oppos[c] = op
            op += 1
    tup = 0o300 + TUPLES[tuple_name]
    last_imm = "h"
    prefix_ok = True
    litix = None
    for tok in re.split(r"\s*(?:\s|(?=[/\\]))", opc):
        if not tok:
            continue
        if tok in PLAIN_CODES:
            codes.append(PLAIN_CODES[tok])
        elif prefix_ok and tok in ("66", "f2", "f3"):
            codes.append({"66": 0o361, "f2": 0o332, "f3": 0o333}[tok])
        elif re.fullmatch(r"[0-9a-f]{2}", tok):
            if litix is not None and litix + codes[litix] + 1 == len(codes) and codes[litix] < 4:
                codes[litix] += 1
                codes.append(int(tok, 16))
            else:
                litix = len(codes)
                codes += [0o1, int(tok, 16)]
            prefix_ok = False
        elif tok == "/r":
            opex = (0o6 if oppos["m"] & 4 else 0) | (0o5 if oppos["r"] & 4 else 0)
            if opex:
                codes.append(opex)
            if "x" in oppos:
                codes.append(0o14 + (oppos["x"] & 3))
            codes.append(0o100 + ((oppos["m"] & 3) << 3) + (oppos["r"] & 3))
            prefix_ok = False
        elif re.fullmatch(r"/[0-7]", tok):
            if oppos["m"] & 4:
                codes.append(0o6)
            codes.append(0o200 + ((oppos["m"] & 3) << 3) + int(tok[1]))
            prefix_ok = False
        elif re.fullmatch(r"/[0-3]?r[0-7]", tok):
            mm = re.fullmatch(r"/([0-3]?)r([0-7])", tok)
            if oppos["r"] & 4:
                codes.append(0o5)
            codes += [0o171, (int(mm.group(1) or 0) << 6) + ((oppos["r"] & 3) << 3) + int(mm.group(2))]
            prefix_ok = False
        elif re.fullmatch(r"(vex|xop)(\..*)?", tok):
            kind = 1 if tok.startswith("xop") else 0
            mval, w, length, p = None, 2, None, 0
            for sub in tok.split(".")[1:]:
                if sub in ("128", "l0", "lz"):
                    length = 0
                elif sub in ("256", "l1"):
                    length = 1
                elif sub == "lig":
                    length = 2
                elif sub in ("w0", "w1", "wig", "ww"):
                    w = {"w0": 0, "w1": 1, "wig": 2, "ww": 3}[sub]
                elif sub in ("np", "p0", "66", "p1", "f3", "p2", "f2", "p3"):
                    p = {"np": 0, "p0": 0, "66": 1, "p1": 1, "f3": 2, "p2": 2, "f2": 3, "p3": 3}[sub]
                elif sub in ("0f", "0f38", "0f3a"):
                    mval = {"0f": 1, "0f38": 2, "0f3a": 3}[sub]
                elif re.fullmatch(r"(m|map)[0-9]+", sub):
                    mval = int(re.sub(r"\D", "", sub))
                elif sub in ("nds", "ndd", "dds"):
                    pass
                else:
                    raise ValueError(f"{where}: VEX subcode {sub}")
            codes += [0o260 + (oppos["v"] & 3) if "v" in oppos else 0o270, (kind << 6) + mval,
                      (w << 4) + (length << 2) + p]
            prefix_ok = False
        elif re.fullmatch(r"evex(\..*)?", tok):
            mval, w, length, p = None, 2, None, 0
            for sub in tok.split(".")[1:]:
                if sub in ("128", "l0", "lz", "lig"):
                    length = 0
                elif sub in ("256", "l1"):
                    length = 1
                elif sub in ("512", "l2"):
                    length = 2
                elif sub in ("w0", "w1", "wig", "ww"):
                    w = {"w0": 0, "w1": 1, "wig": 2, "ww": 3}[sub]
                elif sub in ("np", "p0", "66", "p1", "f3", "p2", "f2", "p3"):
                    p = {"np": 0, "p0": 0, "66": 1, "p1": 1, "f3": 2, "p2": 2, "f2": 3, "p3": 3}[sub]
                elif sub in ("0f", "0f38", "0f3a", "map5", "map6"):
                    mval = {"0f": 1, "0f38": 2, "0f3a": 3, "map5": 5, "map6": 6}[sub]
                elif re.fullmatch(r"m[0-9]+", sub):
                    mval = int(sub[1:])
                elif sub in ("nds", "ndd", "dds"):
                    pass
                else:
                    raise ValueError(f"{where}: EVEX subcode {sub}")
            codes += [0o240 + (oppos["v"] & 3) if "v" in oppos else 0o250, (2 << 6) + mval,
                      (w << 4) + (length << 2) + p, tup]
            prefix_ok = False
        elif tok in IMM_CODES:
            if tok != "seg":
                last_imm = chr(ord(last_imm) + 1)
            if oppos[last_imm] & 4:
                codes.append(0o5)
            codes.append(IMM_CODES[tok] + (oppos[last_imm] & 3))
            prefix_ok = False
        elif tok == "/is4":
            if "i" in oppos:
                codes += [0o172, (oppos["s"] << 3) + oppos["i"]]
            else:
                if oppos["s"] & 4:
                    codes.append(0o5)
                codes.append(0o174 + (oppos["s"] & 3))
            prefix_ok = False
        elif re.fullmatch(r"/is4=[0-9]+", tok):
            codes += [0o173, (oppos["s"] << 4) + int(tok[5:])]
            prefix_ok = False
        elif re.fullmatch(r"[0-9a-f]{2}\+r", tok):
            if oppos["r"] & 4:
                codes.append(0o5)
            codes += [0o10 + (oppos["r"] & 3), int(tok[:2], 16)]
            prefix_ok = False
        elif re.fullmatch(r"\\([0-7]+|x[0-9a-f]{2})", tok):
            codes.append(int(tok[1:], 8))
        else:
            raise ValueError(f"{where}: unknown operation {tok}")
    return codes


def operand_flags(operands: str, codes_text: str, k: dict) -> tuple:
    """(opflags, decoflags) of each operand, as insns.pl's format_insn."""
    if operands == "void":
        return [], []
    operands = operands.replace("*", "").replace(":", "|colon,")
    evex = re.search(r"(^|\s)evex\.", codes_text) is not None
    flags, decos = [], []
    for op in operands.split(","):
        value, deco = 0, 0
        for part in op.split("|"):
            if part in ("b16", "b32", "b64", "mask", "z", "er", "sae"):
                deco |= k[{"mask": "MASK", "z": "Z"}.get(part, part.upper())]
                continue
            names = []
            m = re.search(r"(?<!\d)(8|16|32|64|80|128|256|512)$", part)
            if m:
                part = part[:m.start()]
                bits = f"BITS{m.group(1)}"
            else:
                bits = None
            part = {"mem": "memory", "memory_offs": "mem_offs", "imm": "immediate"}.get(part, part)
            part = re.sub(r"^([a-z]+)rm$", r"rm_\1", part)
            part = {"rm": "rm_gpr", "reg": "reg_gpr"}.get(part, part)
            if not evex:
                part = re.sub(r"^(rm_[xyz]mm)$", r"\1_l16", part)
                part = re.sub(r"^([xyz]mm)reg$", r"\1_l16", part)
            if part:
                names.append(part.upper())
            if bits:
                names.append(bits)
            for name in names:
                value |= k[name]
        flags.append(value)
        decos.append(deco)
    return flags, decos


def constants(src: Path) -> dict:
    k = c_constants([(src / "include" / "opflags.h").read_text(), (src / "include" / "nasm.h").read_text()])
    k["RM_K"] = k["RM_OPMASK"]
    k["KREG"] = k["OPMASKREG"]
    return k


def read_table(src: Path) -> list:
    k = constants(src)
    rows = []
    skip = {"DB", "DW", "DD", "DQ", "DT", "DO", "DY", "DZ", "RESB", "RESW", "RESD", "RESQ", "REST", "RESO",
            "RESY", "RESZ", "INCBIN", "EQU"}
    for lineno, line in enumerate((src / "x86" / "insns.dat").read_text().splitlines(), 1):
        if re.match(r"^\s*(;.*|)$", line):
            continue
        m = re.match(r"^\s*(\S+)\s+(\S+)\s+(\S+|\[.*\])\s+(\S+)\s*$", line)
        if not m:
            continue
        for fields in conditional_forms(relaxed_forms([m.group(1), m.group(2), m.group(3), m.group(4), 0])):
            name, operands, code_text, flag_text, relax = fields
            if name in skip or operands == "ignore":
                continue
            flags = [f for f in flag_text.split(",") if f]
            if "NOLONG" in flags or "IA64" in flags:     # (above NASM's default CPU level)
                continue
            where = f"insns.dat:{lineno}"
            body = re.match(r"^\s*\[([^\]]*)\]\s*$", code_text)
            if not body:
                raise ValueError(f"{where}: raw code string")
            codes = byte_code_compile(body.group(1), relax, where) + [0]
            opflags, decos = operand_flags(operands, code_text, k)
            iflags = 0
            for f in flags:
                if f in IFLAG_BITS:
                    iflags |= 1 << IFLAG_BITS[f]
                elif re.fullmatch(r"AR[0-9]", f):
                    iflags |= (int(f[2]) + 1) << IF_AR_SHIFT
            if re.search(r"evex\.", code_text):
                iflags |= 1 << IFLAG_BITS["EVEX"]
            elif re.search(r"(vex|xop)\.", code_text):
                iflags |= 1 << IFLAG_BITS["VEX"]
            rows.append((name.lower(), opflags, decos, iflags, codes))
    return rows


CONSTANTS = ["REGISTER", "IMMEDIATE", "REGMEM", "MEMORY", "MEMORY_ANY", "MEM_OFFS", "IP_REL", "XMEM", "YMEM",
             "ZMEM", "SIZE_MASK", "SIZE_SHIFT", "BITS8", "BITS16", "BITS32", "BITS64", "BITS80", "BITS128",
             "BITS256", "BITS512", "FAR", "NEAR", "SHORT", "TO", "COLON", "STRICT", "REGSET_MASK", "REG_EA",
             "REG_GPR", "REG8", "REG16", "REG32", "REG64", "REG_HIGH", "XMMREG", "YMMREG", "ZMMREG", "UNITY",
             "SBYTEWORD", "SBYTEDWORD", "SDWORD", "UDWORD", "REG_SREG", "OPMASK_MASK", "Z_MASK", "BRDCAST_MASK",
             "STATICRND_MASK", "SAE_MASK", "BRSIZE_MASK", "BRSIZE_SHIFT", "BRNUM_MASK", "BRNUM_SHIFT", "BR_BITS16",
             "BR_BITS32", "BR_BITS64"]


def registers(src: Path, k: dict) -> list:
    """(name, opflags, number) of each register NASM knows (x86/regs.dat)."""
    out = []
    for line in (src / "x86" / "regs.dat").read_text().splitlines():
        line = line.split("#")[0].strip()
        if not line:
            continue
        name, cls, _, num = line.split()[:4]
        m = re.fullmatch(r"([a-z]+)(\d+)-(\d+)([a-z]*)", name)
        names = [(f"{m.group(1)}{i}{m.group(4)}", i) for i in range(int(m.group(2)), int(m.group(3)) + 1)] \
            if m else [(name, None)]
        base = int(num)
        for j, (reg, i) in enumerate(names):
            out.append((reg, k[cls], base + j))
    return out


def table_text(rows: list) -> str:
    lines = []
    for name, opflags, decos, iflags, codes in rows:
        fields = [name, str(len(opflags))] + [f"{v:x}" for v in opflags] + [f"{v:x}" for v in decos]
        fields += [f"{iflags:x}", "".join(f"{c:02x}" for c in codes[:-1])]
        lines.append(" ".join(fields))
    return "\n".join(lines) + "\n"


def c_block(text: str, regs: list, k: dict) -> str:
    notice = "\n".join((" * " + line).rstrip() for line in NASM_NOTICE.splitlines())
    out = [C_BEGIN, "/*", notice, " */"]
    for name in CONSTANTS:
        out.append(f"#define X86_{name} UINT64_C(0x{k[name]:x})")
    out.append("/* one register a line: name, opflags (hex), number */")
    out.append("static const char *const x86_reg_text =")
    for name, flags, num in regs:
        out.append(f'    "{name} {flags:x} {num}\\n"')
    out.append("    ;")
    out.append("/* one template a line: mnemonic, operand count, opflags..., decoflags...,")
    out.append(" * iflags, NASM's bytecode (all hex) */")
    out.append("static const char *const x86_table_text =")
    for line in text.splitlines():
        out.append(f'    "{line}\\n"')
    out.append("    ;")
    out.append(C_END)
    return "\n".join(out)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--nasm-src", required=True, type=Path, help="a NASM 2.16.03 source tree")
    parser.add_argument("--check", action="store_true", help="only check that main.c's table is up to date")
    parser.add_argument("--print", action="store_true", help="print the table")
    args = parser.parse_args()
    text = table_text(read_table(args.nasm_src))
    k = constants(args.nasm_src)
    regs = registers(args.nasm_src, k)
    if args.print:
        sys.stdout.write(text)
        return 0
    main_text = MAIN_C.read_text()
    start, end = main_text.find(C_BEGIN), main_text.find(C_END)
    if start < 0 or end < 0:
        print("main.c has no x86 table markers", file=sys.stderr)
        return 1
    new_main = main_text[:start] + c_block(text, regs, k) + main_text[end + len(C_END):]
    if args.check:
        if new_main != main_text:
            print("main.c's x86 table is out of date: run tools/gen_x86_table.py", file=sys.stderr)
            return 1
        return 0
    if new_main != main_text:
        MAIN_C.write_text(new_main)
    return 0


if __name__ == "__main__":
    sys.exit(main())
