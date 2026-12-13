#!/usr/bin/env python3
"""extract.py MAIN_C PRELUDE OUT: the C the translation reads (c2l2.py),
preprocessed: prelude.h, the tables and helpers of main.c the SSA section
uses, and main.c's SSA section (its -O3 form), with the few changes l2s
needs: ir_emitf left out (its calls are translated in place), the 128-bit
product of a loop's closed form as a call, and the definitions l2s cannot
give the form (refused) failed as the form fails what it cannot build."""
import re
import subprocess
import sys

MAIN = sys.argv[1]
PRELUDE = sys.argv[2]
OUT = sys.argv[3]
src = open(MAIN).read()


def func(name):
    m = re.search(r"^static [^;(=]*\b%s\(" % re.escape(name), src, re.M)
    while m and src[m.end():].split("\n", 1)[0].rstrip().endswith(";"):
        m = re.compile(r"^static [^;(=]*\b%s\(" % re.escape(name), re.M).search(src, m.end())
    if not m:
        raise SystemExit("no function %s" % name)
    i = src.index("{", m.end())
    depth = 0
    j = i
    while True:
        c = src[j]
        if c == "{":
            depth += 1
        elif c == "}":
            depth -= 1
            if depth == 0:
                break
        elif c == '"':
            j += 1
            while src[j] != '"':
                if src[j] == "\\":
                    j += 1
                j += 1
        elif c == "'":
            j += 1
            while src[j] != "'":
                if src[j] == "\\":
                    j += 1
                j += 1
        elif src.startswith("/*", j):
            j = src.index("*/", j) + 1
        j += 1
    # the comment before it
    start = m.start()
    before = src[:start].rstrip()
    if before.endswith("*/"):
        cs = before.rfind("/*")
        start = cs
    return src[start:j + 1] + "\n"


def block(start_pat, end_pat):
    i = src.index(start_pat)
    j = src.index(end_pat, i) + len(end_pat)
    return src[i:j] + "\n"


parts = [open(PRELUDE).read()]
parts.append(func("hash_str"))
for f in ("strmap_init", "strmap_grow", "strmap_key_eq", "strmap_set", "strmap_get", "strmap_has", "strmap_free", "strmap_free_keys",
          "str_dup", "ct_strndup", "cbuf_putn"):
    parts.append(func(f))
parts.append("static void cbuf_puts(CBuf *b, const char *s) { cbuf_putn(b, s, strlen(s)); }\n")
parts.append(block("static char *asm_body_key(const char *body) {", "\n}\n"))
# the stack cache's table of the stdlib words
parts.append(block("typedef enum {\n    SCO_DUP", "} ScOp;"))
parts.append(block("#define SC_POP_TOP", "static bool sc_imm32(int64_t v) { return v >= INT32_MIN && v <= INT32_MAX; }"))
# (the stack cache's struct between is left out)
txt = parts[-1]
txt = txt[:txt.index("typedef struct {\n    FunctionEmitter *builder;")] + \
    "static bool sc_imm32(int64_t v) { return v >= INT32_MIN && v <= INT32_MAX; }\n"
parts[-1] = txt
parts.append("static void asm_def_info(AsmDefinition *def);\nstatic bool asm_auto_inline_ok(AsmDefinition *def);\n")
parts.append(func("sc_word_op"))
parts.append(func("sc_body_op"))
parts.append(block("typedef enum {\n    FOLD_ADD", "} FoldOp;"))
parts.append(block("#define FOLD_POP_TOP", "\n};\n"))
parts.append(func("fold_body_index"))
parts.append(func("division_magic"))
parts.append(func("ao_label_char"))
parts.append(func("ao_is_gpr64"))
parts.append(func("ao_reg_family").replace("strcasecmp(", "strncasecmp_all("))
parts.append("int strncasecmp_all(const char *a, const char *b);\n")
parts.append(func("asm_returns_early"))
parts.append(func("asm_label_prefix"))
parts.append(func("asm_auto_inline_ok"))
parts.append(func("asm_auto_inline_ok_read"))
parts.append(func("fx_word_declared"))
parts.append(func("fx_word_comment"))
parts.append(func("fx_inferred"))
parts.append(func("emit_word_undefined"))
parts.append(func("fx_label_index"))

sec_start = src.index("/* ---- The SSA form (-O3, l2c only)")
sec_end = src.index("static void emit_definition(EmitContext *ctx, Definition *def) {")
sec = src[sec_start:sec_end]
# (the formatted output: ir_emitf's calls are translated in place)
i = sec.index("static void ir_emitf(IrLower *L, const char *fmt, ...) {")
j = sec.index("\n}\n", i) + 3
sec = sec[:i] + sec[j:]
# (n (n + 1) / 2 of a known n, as 64 bits: the 128-bit product's halves)
sec = sec.replace("unsigned __int128 t = (unsigned __int128)(uint64_t)kn * ((uint64_t)kn + 1) / 2;\n"
                  "                sum = ir_const(b, (int64_t)(uint64_t)t);",
                  "sum = ir_const(b, (int64_t)tri_u128((uint64_t)kn));")
parts.append("uint64_t tri_u128(uint64_t n);\n")
# (l2s: a definition whose ops are not all the form's, and a word it does
# not take, refused as the form refuses what it cannot build)
sec = sec.replace("    bool ok = ir_flatten(b, &def->body, ops, &stack, 0, NULL);",
                  "    if (def->l2s_refused) b->fail = str_dup(def->l2s_refused == 1 ? \"l2s: code it writes as text (a match, a { } list, a label or goto, here)\"\n"
                  "        : def->l2s_refused == 6 ? \"l2s: a definition inside it\" : def->l2s_refused == 7 ? \"l2s: an asm body inside it\"\n"
                  "        : \"l2s: ops the form does not take\");\n"
                  "    bool ok = !def->l2s_refused && ir_flatten(b, &def->body, ops, &stack, 0, NULL);")
k = sec.index("static void ir_word(IrBuilder *b, Word *word) {")
k = sec.index("\n", k) + 1
anchor = """                if (word->with_op != WITH_NONE || sc_word_op(word) >= 0) break;
                if (word->asm_def && word->asm_def == g_builtin_syscall_def && !word->definition) break;"""
assert anchor in sec
sec = sec.replace(anchor, """                if (word->l2s_refused) {
                    ir_fail(b, str_printf("l2s: calls %s, which the form does not take", word->name));
                    return 0;
                }
                if (word->definition && word->definition->l2s_refused) {
                    if (word->inline_def && !word->definition->preserve_def) {
                        ir_fail(b, str_printf("l2s: calls the inline word %s, whose ops the form does not take", word->name));
                        return 0;
                    }
                    break;
                }
""" + anchor)
k = sec.index("static void ir_word(IrBuilder *b, Word *word) {")
k = sec.index("\n", k) + 1
sec = sec[:k] + ("    if (word->l2s_refused) {\n        ir_fail(b, str_printf(\"l2s: calls %s, which the form does not take\", word->name));\n"
                 "        return;\n    }\n") + sec[k:]
parts.append(sec)
# the own assembler's encoder (NASM's table, matched and encoded as NASM
# does): its text helpers, main.c's x86 section, and l2s's entry to it
for f in ("asm_trim", "asm_terms", "asm_is_symbol", "asm_split_operands"):
    parts.append(func(f))
x86 = block("/* ---- x86-64 instruction table (tools/gen_x86_table.py; do not edit) ---- */",
            "/* The instruction (as x86_parse read it) encoded at addr; false (why) when")
x86 = x86[:x86.rindex("/* The instruction (as x86_parse read it) encoded at addr; false (why) when")]
parts.append(x86.replace("strcasecmp(", "strncasecmp_all("))
parts.append(open(PRELUDE.replace("prelude.h", "x86_l2s.c")).read())
text = "\n".join(parts)


def name_structs(text):
    """typedef struct { ... } NAME; as typedef struct NAME { ... } NAME;"""
    out = []
    i = 0
    while True:
        j = text.find("typedef struct {", i)
        if j < 0:
            out.append(text[i:])
            break
        k = j + len("typedef struct {")
        depth = 1
        while depth:
            c = text[k]
            if c == "{":
                depth += 1
            elif c == "}":
                depth -= 1
            k += 1
        m = re.match(r"\s*(\w+)\s*;", text[k:])
        out.append(text[i:j])
        if m and "#define" not in text[j:k]:
            out.append("typedef struct %s {" % m.group(1))
        else:
            out.append("typedef struct {")
        i = j + len("typedef struct {")
    return "".join(out)


text = name_structs(text)
pp = subprocess.run(["gcc", "-E", "-P", "-undef", "-nostdinc", "-x", "c", "-", "-o", OUT], input=text, text=True)
if pp.returncode:
    raise SystemExit(1)
