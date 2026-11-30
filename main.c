#ifndef _GNU_SOURCE
#define _GNU_SOURCE  /* for dladdr / Dl_info (used by the JIT loader) */
#endif
#include <stdio.h>
#include <fnmatch.h>
#include <time.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>
#include <ctype.h>
#include <stdarg.h>
#include <errno.h>
#include <limits.h>
#include <unistd.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <sys/mman.h>
#include <dlfcn.h>
#include <dirent.h>
#include <fcntl.h>
#include <setjmp.h>
#include <signal.h>
#include <sys/ptrace.h>
#include <sys/user.h>
#include <sys/prctl.h>
#include <linux/filter.h>
#include <linux/seccomp.h>

/* Errors in this file end the process with exit().  While a guard is set
 * (see l2_eval_seed_embedded_program), a failing exit() jumps back to it
 * instead, so a step that may fail does not take the host process down. */
static jmp_buf *g_l2_exit_guard = NULL;

/* While a compile error may still be recovered (see parser_run_loop),
 * stderr writes go to a memory stream: the message of an error a handler
 * repairs is dropped; anything else is passed on to the real stderr. */
static FILE *g_l2_stderr_real = NULL;
static char *g_l2_capture_buf = NULL;
static size_t g_l2_capture_len = 0;

static void l2_capture_end(void) {
    if (!g_l2_stderr_real) return;
    fflush(stderr);
    FILE *cap = stderr;
    stderr = g_l2_stderr_real;
    g_l2_stderr_real = NULL;
    if (g_l2_capture_len) fwrite(g_l2_capture_buf, 1, g_l2_capture_len, stderr);
    fflush(stderr);
    fclose(cap);
    free(g_l2_capture_buf);
    g_l2_capture_buf = NULL;
    g_l2_capture_len = 0;
}

static void l2_exit(int code) {
    if (code != 0 && g_l2_exit_guard) {
        jmp_buf *guard = g_l2_exit_guard;
        g_l2_exit_guard = NULL;
        longjmp(*guard, 1);
    }
    l2_capture_end();
    exit(code);
}
#define exit(code) l2_exit(code)

static void l2_capture_begin(void) {
    if (g_l2_stderr_real) return;
    fflush(stderr);
    FILE *cap = open_memstream(&g_l2_capture_buf, &g_l2_capture_len);
    if (!cap) return;
    g_l2_stderr_real = stderr;
    stderr = cap;
}

/* Pass what was captured so far on to the real stderr. */
static void l2_capture_flush(void) {
    if (!g_l2_stderr_real) return;
    fflush(stderr);
    if (!g_l2_capture_len) return;
    l2_capture_end();
    l2_capture_begin();
}

/* What was captured since the last flush (caller frees); capture ends. */
static char *l2_capture_take(void) {
    if (!g_l2_stderr_real) return strdup("");
    fclose(stderr);     /* sets the buffer and its length */
    stderr = g_l2_stderr_real;
    g_l2_stderr_real = NULL;
    char *text = strndup(g_l2_capture_buf ? g_l2_capture_buf : "", g_l2_capture_len);
    free(g_l2_capture_buf);
    g_l2_capture_buf = NULL;
    g_l2_capture_len = 0;
    return text;
}

/* Nesting depth of eval runs (eval'd code can call host words that eval);
 * an error inside one names the flags that expose the host's words. */
static int g_l2_eval_depth = 0;

/* The file an eval reads (eval_file), or NULL for source text: its path
 * names the source and its directory resolves relative imports. */
static const char *g_l2_eval_path = NULL;

/* Program mode (l2_eval_program_mode): eval'd code runs as a compiled
 * program would. */
static bool g_l2_program_mode = false;
static void ct_data_reset(void);

#define ARRAY_LEN(x) (sizeof(x) / sizeof((x)[0]))

int l2_cli(int argc, char **argv);
void eval_env(const char *source, long source_len, long stack_top_addr);
int eval_program(const char *source, long source_len);
int eval_program_cstr(const char *source);
const char *l2_source_catalog_lookup(const char *name, long name_len, long *out_len);
void l2_set_embedded_source(const char *source, long source_len);
void l2_set_eval_stack_top(uintptr_t stack_top_addr);
typedef enum {
    L2_EVAL_STATUS_OK = 0,
    L2_EVAL_STATUS_ERROR = 1
} l2_eval_status_t;
l2_eval_status_t l2_eval_ex(const char *source, long source_len, int64_t *out_result);
// Legacy aliases for backward compatibility
int l2_eval(const char *source, long source_len);
int l2_eval_cstr(const char *source);
int l2_eval_program(const char *source, long source_len);
int l2_eval_inline(const char *source, long source_len);
int l2_eval_inline_cstr(const char *source);
void eval(const char *source, long source_len);
int eval_cstr(const char *source);
/* eval of a file: as eval, with the file's path for here, diagnostics and
 * its relative imports. */
void eval_file(const char *path, long path_len);
void l2_eval_program_mode(long on);
int eval_scalar(const char *source, long source_len);

// Runtime compilation returns an executable L2-ABI trampoline; release it with
// l2_release. Snippets use the C CT VM fallback when native JIT is unavailable.

void *l2_compile(const char *source, long source_len);
void *l2_compile_cstr(const char *source);
void l2_release(void *fn_ptr);
uint64_t l2_invoke_trampoline(void *fn, uint64_t r12_in);

// Keystone is loaded lazily. JIT code uses L2's r12 stack ABI and is released
// with l2_jit_release; set L2_KEYSTONE_PATH to select a library explicitly.
int l2_ks_available(void);
int l2_ks_assemble(const char *asm_src, uint8_t **out_buf, size_t *out_len);
/* Like l2_ks_assemble, without the error message (for attempts that have a
 * fallback). */
static bool g_ks_quiet = false;
static int l2_ks_assemble_quiet(const char *asm_src, uint8_t **out_buf, size_t *out_len) {
    g_ks_quiet = true;
    int rc = l2_ks_assemble(asm_src, out_buf, out_len);
    g_ks_quiet = false;
    return rc;
}
static void *l2_jit_install(const uint8_t *bytes, size_t len);
void *l2_jit_from_asm(const char *asm_src, long src_len);
void *l2_jit_from_asm_cstr(const char *asm_src);
void l2_jit_release(void *fn_ptr);



static void *xmalloc(size_t size) {
    void *ptr = malloc(size);
    if (!ptr) {
        fprintf(stderr, "[error] out of memory\n");
        exit(1);
    }
    return ptr;
}




static void *xrealloc(void *ptr, size_t size) {
    void *out = realloc(ptr, size);
    if (!out) {
        fprintf(stderr, "[error] out of memory\n");
        exit(1);
    }
    return out;
}

static char *str_dup(const char *src) {
    if (!src) {
        return NULL;
    }
    size_t len = strlen(src);
    char *out = (char *)xmalloc(len + 1);
    memcpy(out, src, len + 1);
    return out;
}

static char *str_printf(const char *fmt, ...) {
    va_list args;
    va_start(args, fmt);
    va_list args2;
    va_copy(args2, args);
    int needed = vsnprintf(NULL, 0, fmt, args2);
    va_end(args2);
    if (needed < 0) {
        va_end(args);
        return str_dup("");
    }
    char *buf = (char *)xmalloc((size_t)needed + 1);
    vsnprintf(buf, (size_t)needed + 1, fmt, args);
    va_end(args);
    return buf;
}

static bool str_starts_with(const char *text, const char *prefix) {
    if (!text || !prefix) {
        return false;
    }
    size_t len = strlen(prefix);
    return strncmp(text, prefix, len) == 0;
}

static bool str_equals(const char *a, const char *b) {
    if (!a || !b) {
        return false;
    }
    return strcmp(a, b) == 0;
}

static uint64_t hash_str(const char *text) {
    uint64_t hash = 1469598103934665603ULL;
    while (*text) {
        hash ^= (unsigned char)(*text++);
        hash *= 1099511628211ULL;
    }
    return hash;
}

#define VEC_DECL(name, type) \
    typedef struct { \
        type *data; \
        size_t len; \
        size_t cap; \
    } name

#define VEC_INIT(vec) do { (vec)->data = NULL; (vec)->len = 0; (vec)->cap = 0; } while (0)

#define VEC_FREE(vec) do { free((vec)->data); (vec)->data = NULL; (vec)->len = 0; (vec)->cap = 0; } while (0)

#define VEC_PUSH(vec, value) do { \
    if ((vec)->len + 1 > (vec)->cap) { \
        (vec)->cap = (vec)->cap ? (vec)->cap * 2 : 8; \
        (vec)->data = xrealloc((vec)->data, (vec)->cap * sizeof(*(vec)->data)); \
    } \
    (vec)->data[(vec)->len++] = (value); \
} while (0)

#define VEC_POP(vec) ((vec)->len ? (vec)->data[--(vec)->len] : (vec)->data[0])

VEC_DECL(StrVec, char *);
VEC_DECL(IntVec, int);

/* Concatenate strings in linear time.  NULL items are skipped; `sep` (may be
 * NULL) is written between consecutive items and `suffix` (may be NULL)
 * after every item.  Repeated strcat() would rescan the growing buffer on
 * every append, which is quadratic in the output size. */
static char *str_join_parts(char *const *items, size_t count, const char *sep, const char *suffix) {
    size_t sep_len = sep ? strlen(sep) : 0;
    size_t suffix_len = suffix ? strlen(suffix) : 0;
    size_t total = 0;
    size_t present = 0;
    for (size_t i = 0; i < count; i++) {
        if (!items[i]) {
            continue;
        }
        total += strlen(items[i]) + suffix_len;
        present++;
    }
    if (present > 1) {
        total += sep_len * (present - 1);
    }
    char *out = (char *)xmalloc(total + 1);
    char *cursor = out;
    bool first = true;
    for (size_t i = 0; i < count; i++) {
        if (!items[i]) {
            continue;
        }
        if (!first && sep_len) {
            memcpy(cursor, sep, sep_len);
            cursor += sep_len;
        }
        first = false;
        size_t len = strlen(items[i]);
        memcpy(cursor, items[i], len);
        cursor += len;
        if (suffix_len) {
            memcpy(cursor, suffix, suffix_len);
            cursor += suffix_len;
        }
    }
    *cursor = '\0';
    return out;
}

static bool strvec_contains(StrVec *vec, const char *value) {
    if (!vec || !value) {
        return false;
    }
    for (size_t i = 0; i < vec->len; i++) {
        if (strcmp(vec->data[i], value) == 0) {
            return true;
        }
    }
    return false;
}

typedef struct {
    char *lexeme;
    int line;
    int column;
    int start;
    int end;
    /* The text the token was read from (start/end are byte offsets in it)
     * and its path, for token-origin; NULL for a made-up token. */
    const char *src;
    const char *src_path;
    /* The transformations that made the token (macro expansions, rewrites,
     * token hooks), innermost last; shared, never changed. */
    const struct ExpFrame *chain;
    /* An origin given explicitly (token-from-origin): a SourceOrigin map. */
    const void *origin;
    /* Made by a custom frontend: read as it is (no rewrites or hooks). */
    bool canonical;
} Token;

/* Where an error is to be reported when its raiser knows better than the
 * parser's last token (an unterminated string's start, a macro's keyword);
 * diag_line > 0 replaces the line in that token's file (ct-parser-error-at). */
static Token g_diag_at;
static bool g_diag_at_set = false;
static int g_diag_line = 0, g_diag_column = 0;

/* One transformation applied to a token: its kind ("macro", "reader",
 * "grammar", "token-hook"), the macro/rule/hook name, the token that
 * triggered it and, for a macro, its Word (the definition origin). */
typedef struct ExpFrame {
    const char *kind;
    char *name;
    Token call_site;
    struct Word *def;
    const struct ExpFrame *parent;
} ExpFrame;

VEC_DECL(TokenVec, Token);

typedef struct {
    char *path;
    int line;
    int column;
    /* The file's path as read (path is its basename), or NULL. */
    const char *full_path;
} SourceLocation;

typedef struct {
    char *path;
    int start_line;
    int end_line;
    int local_start_line;
} FileSpan;

VEC_DECL(FileSpanVec, FileSpan);

typedef enum {
    OP_LITERAL,
    OP_WORD,
    OP_BRANCH_ZERO,
    OP_JUMP,
    OP_LABEL,
    OP_FOR_BEGIN,
    OP_FOR_END,
    OP_FOR_DROP,
    OP_BSS_LIST,
    OP_LIST_BEGIN,
    OP_LIST_END,
    OP_RET,
    OP_SYNTAX,   /* push a quotation's Syntax value (data.ptr: QuoteTemplate) */
    OP_BINDING,  /* push the value bound to a macro parameter (data.word) */
    OP_WORD_PTR, /* push the address of a word (`&name`; data.word) */
    OP_MATCH_SELECT, /* pick a `match` clause by the input (data.ptr: MatchSpec) */
    OP_MATCH_LEAVE,  /* drop the bindings of the clause just run */
    OP_OTHER         /* an op of another name (ct-op-emit), holding its data by
                      * reference (data.ptr: OtherOp); not emitted or run */
} OpKind;

/* A parsed quotation: literal tokens, `$name` splices, and `$( )` unquotes
 * (whose values the code before the quotation op left on the VM's unquote
 * stack). */
typedef struct QuotePart {
    int kind;        /* 0 token, 1 splice, 2 unquote, 3 repetition */
    char *lexeme;    /* token text, or the splice name */
    char *prefix;    /* unquote: text pasted before / after its value */
    char *suffix;
    int line;
    int column;
    /* `$( ... )*` (kind 3): the parts repeated once per element of the
     * list-bound names they use, the separator between, the minimum. */
    struct QuotePart *inner;
    size_t inner_len;
    char *separator;
    int minimum;
    /* A splice whose name no enclosing macro or match clause bound where the
     * quotation was written: expanding it is an error, whatever the caller
     * binds (as in the Python compiler). */
    bool unbound;
} QuotePart;

typedef struct {
    QuotePart *parts;
    size_t len;
    size_t unquotes;
} QuoteTemplate;

/* A `match` over the parser's input: each clause's pattern is a sequence of
 * elements, a literal lexeme, the wildcard `*`, or a capture `$name` with an
 * optional constraint (`$x:int`); `[_]` is the default clause. */
typedef struct MatchElem {
    int kind;            /* 0 literal, 1 wildcard, 2 capture, 3 repetition group */
    char *text;          /* the literal, or the capture's name */
    char *constraint;    /* capture constraint, or NULL */
    /* A `$( ... )*` / `$( ... )+` group (optionally `$( ... ),*` with a
     * separator): its elements, the separator, and the minimum count. */
    struct MatchElem *inner;
    size_t inner_len;
    char *separator;
    int minimum;
} MatchElem;

typedef struct {
    MatchElem *elems;
    size_t len;
    char *label;         /* the clause body */
} MatchClause;

typedef struct {
    MatchClause *clauses;
    size_t len;
    size_t cap;
    char *default_label;
    int line;
} MatchSpec;

typedef enum {
    LIT_INT,
    LIT_FLOAT,
    LIT_STRING
} LiteralKind;

typedef struct {
    OpKind kind;
    LiteralKind lit_kind;
    SourceLocation *loc;
    union {
        int64_t i64;
        double f64;
        char *str;
        char *word;
        char *label;
        struct {
            char *loop;
            char *end;
        } loop;
        void *ptr;
    } data;
} Op;

/* A `{ ... }` list: `size` cells after a count header, the first ones set
 * from `values` each time the literal runs (static storage, as in a
 * compiled program). */
typedef struct {
    int64_t size;
    size_t value_count;
    int64_t *values;
    int64_t *ct_storage;   /* the compile-time VM's copy of the storage */
} BssList;

VEC_DECL(OpVec, Op);

/* A definition's stack effect: from its `[...] -> [...]` comment (items:
 * cells for a runtime word, values for a compile-time one), or declared in
 * cells (ct-definition-set-effect: exact).  A side not known (absent, or
 * written with `...`) has has_in / has_out false. */
typedef struct {
    bool comment;
    bool exact;
    bool has_in;
    bool has_out;
    int in;
    int out;
} StackEffect;

typedef struct {
    char *name;
    OpVec body;
    bool immediate;
    bool compile_only;
    bool runtime_only;
    char *terminator;
    bool inline_def;
    bool preserve_def;
    /* The compile-time stack depth when the definition started: what
     * immediate words in its body leave there is dropped at its end, as the
     * Python compiler's separate compile-time stack never reaches the
     * program. */
    size_t ct_depth;
    StackEffect fx;
} Definition;

typedef struct {
    char *name;
    char *body;
    bool immediate;
    bool compile_only;
    bool runtime_only;
    bool effect_string_io;
    bool inline_def;
    bool preserve_def;
    /* The compile-time VM's code for the body, and the replaced-bss
     * generation its symbols were resolved in (+1; 0: none yet). */
    void *ct_jit_fn;
    int ct_jit_gen;
    StackEffect fx;
    int ct_required_depth;   /* asm_required_depth + 1; 0: not yet known */
} AsmDefinition;

typedef enum {
    FORM_DEF,
    FORM_ASM
} FormKind;

typedef struct {
    FormKind kind;
    void *ptr;
} Form;

VEC_DECL(FormVec, Form);

typedef struct {
    StrVec text;
    StrVec data;
    StrVec bss;
} Emission;

typedef struct {
    StrVec *text;
    bool debug_enabled;
    SourceLocation *current_loc;
} FunctionEmitter;

typedef struct Word Word;
static Token token_derive(const Token *template, const char *lexeme, const char *kind, const char *name,
                          const Token *trigger, Word *def);
typedef struct CompileTimeVM CompileTimeVM;
typedef struct Parser Parser;

/* forward-declare ct intrinsic used in bootstrap */
static void ct_intrinsic_eval_program(CompileTimeVM *vm);
static void parser_run_loop(Parser *parser);
static void match_elem_names(struct MatchElem *elems, size_t n, StrVec *names);
static bool repetition_group(Token *toks, size_t limit, size_t i, size_t *close_out, char **separator, int *minimum, size_t *after);


typedef void (*MacroFn)(Parser *parser);
typedef void (*IntrinsicEmitter)(FunctionEmitter *builder);
typedef void (*CompileTimeIntrinsic)(CompileTimeVM *vm);

struct Word {
    char *name;
    bool immediate;
    bool compile_only;
    bool runtime_only;
    bool compile_time_override;
    bool is_extern;
    int extern_inputs;
    int extern_outputs;
    char **extern_arg_types;
    int extern_arg_count;
    /* A C signature ending in `...`: a call passes, on top, the number of
     * extra arguments below it. */
    bool extern_variadic;
    char *extern_ret_type;
    bool inline_def;
    Definition *definition;
    Definition *ct_definition;
    Definition *prev_definition;
    AsmDefinition *asm_def;
    AsmDefinition *ct_asm_def;
    AsmDefinition *prev_asm_def;
    MacroFn macro;
    IntrinsicEmitter intrinsic;
    CompileTimeIntrinsic ct_intrinsic;
    char **macro_expansion;
    int macro_param_count;
    /* A general macro: its compile-time body and parameter names. */
    Definition *macro_body;
    char **macro_params;
    /* Its body's tokens (ct-macro-get) and metadata map (ct-macro-set). */
    TokenVec *macro_tokens;
    struct CtMap *macro_metadata;
    /* A stack effect declared in cells (ct-definition-set-effect); -1 when
     * unknown. */
    int64_t effect_inputs;
    int64_t effect_outputs;
    bool effect_declared;
    /* ct-definition-* support: a handle id (0 until first asked for), the
     * definition's source text, and where a `word` definition started. */
    int handle_id;
    char *source_text;
    const char *source_src;
    int source_start;
    /* The token that started the definition (its definition origin). */
    Token def_token;
    /* A built-in that is compile-time only (l2_ct_only_words). */
    bool ct_only;
    /* Marked `compile-only` in the source (compile_only is also set for a
     * word that uses compile-time words). */
    bool explicit_compile_only;
    bool has_def_token;
    bool prefer_l2;
    /* Set for words eval read from the host program's embedded source: the
     * definition it read, so a later redefinition by eval'd code is not
     * mistaken for the host's word (see ct_word_call_native). */
    bool host_seeded;
    Definition *host_definition;
    /* Set by ct-control-register-override: the parser runs this (immediate)
     * word for its name instead of the built-in control structure. */
    bool control_override;
    /* The hidden words of `with` blocks (WITH_ENTER with with_a cells,
     * WITH_LEAVE, WITH_CELL: cell with_b of the frame with_a levels out);
     * the VM runs them on its own frame stack. */
    int with_op;
    int with_a;
    int with_b;
    /* `priority N` of the installed definition (0 by default). */
    int64_t priority;
    /* A definition that lost to a higher-priority one: parsed, never
     * installed or emitted. */
    bool shadowed;
};

enum { WITH_NONE = 0, WITH_ENTER, WITH_LEAVE, WITH_CELL };

typedef struct {
    char **keys;
    void **values;
    size_t cap;
    size_t len;
} StrMap;

static void strmap_init(StrMap *map) {
    map->keys = NULL;
    map->values = NULL;
    map->cap = 0;
    map->len = 0;
}

static void strmap_free(StrMap *map) {
    free(map->keys);
    free(map->values);
    map->keys = NULL;
    map->values = NULL;
    map->cap = 0;
    map->len = 0;
}

static void strmap_grow(StrMap *map) {
    size_t new_cap = map->cap ? map->cap * 2 : 128;
    char **new_keys = (char **)xmalloc(new_cap * sizeof(char *));
    void **new_vals = (void **)xmalloc(new_cap * sizeof(void *));
    for (size_t i = 0; i < new_cap; i++) {
        new_keys[i] = NULL;
        new_vals[i] = NULL;
    }
    if (map->keys) {
        for (size_t i = 0; i < map->cap; i++) {
            if (!map->keys[i]) {
                continue;
            }
            uint64_t hash = hash_str(map->keys[i]);
            size_t idx = (size_t)(hash & (new_cap - 1));
            while (new_keys[idx]) {
                idx = (idx + 1) & (new_cap - 1);
            }
            new_keys[idx] = map->keys[i];
            new_vals[idx] = map->values[i];
        }
    }
    free(map->keys);
    free(map->values);
    map->keys = new_keys;
    map->values = new_vals;
    map->cap = new_cap;
}

static void strmap_set(StrMap *map, const char *key, void *value) {
    if (!map->cap || (map->len + 1) * 3 >= map->cap * 2) {
        strmap_grow(map);
    }
    uint64_t hash = hash_str(key);
    size_t idx = (size_t)(hash & (map->cap - 1));
    while (map->keys[idx]) {
        if (strcmp(map->keys[idx], key) == 0) {
            map->values[idx] = value;
            return;
        }
        idx = (idx + 1) & (map->cap - 1);
    }
    map->keys[idx] = str_dup(key);
    map->values[idx] = value;
    map->len++;
}

static void *strmap_get(StrMap *map, const char *key) {
    if (!map->cap) {
        return NULL;
    }
    uint64_t hash = hash_str(key);
    size_t idx = (size_t)(hash & (map->cap - 1));
    size_t start = idx;
    while (map->keys[idx]) {
        if (strcmp(map->keys[idx], key) == 0) {
            return map->values[idx];
        }
        idx = (idx + 1) & (map->cap - 1);
        if (idx == start) {
            break;
        }
    }
    return NULL;
}

static bool strmap_has(StrMap *map, const char *key) {
    return strmap_get(map, key) != NULL;
}

typedef struct {
    StrMap words;
    /* name -> CandList: the definitions registered under each name (see
     * cand_register). */
    StrMap cands;
} Dictionary;

typedef struct {
    int id;              /* the handle; ids are never reused */
    char *handler;       /* word called with the token: [* | token] -> [* | handled?] */
    int64_t priority;
    bool enabled;
} LangHook;

typedef struct LangPack {
    char *name;
    bool active;
    struct CtMap *metadata;
    LangHook *hooks;
    size_t hook_len, hook_cap;
    char **owned;        /* words and macros the pack owns */
    bool *owned_macro;
    struct Word **hidden; /* their definitions while the pack is inactive */
    size_t owned_len, owned_cap;
} LangPack;

static void dictionary_init(Dictionary *dict) {
    strmap_init(&dict->words);
    strmap_init(&dict->cands);
}

static Word *dictionary_lookup(Dictionary *dict, const char *name) {
    return (Word *)strmap_get(&dict->words, name);
}

/* Definition candidates: see cand_register. */
typedef struct {
    Word *state;
    int64_t handle;
    int64_t seq;
    char *owner;
} WordCand;

typedef struct {
    WordCand *items;
    size_t len, cap;
} CandList;

static int64_t g_cand_seq = 0;

static CandList *cand_list(Dictionary *dict, const char *name, bool create) {
    CandList *list = (CandList *)strmap_get(&dict->cands, name);
    if (!list && create) {
        list = (CandList *)xmalloc(sizeof(CandList));
        memset(list, 0, sizeof(*list));
        strmap_set(&dict->cands, name, list);
    }
    return list;
}



static void dictionary_register(Dictionary *dict, Word *word) {
    strmap_set(&dict->words, word->name, word);
}

typedef struct {
    StrVec custom_tokens;
    StrVec token_order;
} Reader;

static void reader_init(Reader *reader) {
    VEC_INIT(&reader->custom_tokens);
    VEC_INIT(&reader->token_order);
    const char *defaults[] = {"(", ")", "{", "}", ";", ",", "[", "]"};
    for (size_t i = 0; i < ARRAY_LEN(defaults); i++) {
        VEC_PUSH(&reader->custom_tokens, str_dup(defaults[i]));
    }
    for (size_t i = 0; i < reader->custom_tokens.len; i++) {
        VEC_PUSH(&reader->token_order, reader->custom_tokens.data[i]);
    }
}

typedef struct {
    const char *source;
    size_t length;
    size_t index;
    int line;
    int column;
    Reader *reader;
    const char *path;       /* for the tokens' origins (NULL: "<eval>") */
    /* Raw `:asm` bodies, as in the Python reader: `:asm NAME [( .. )] {`
     * outside a quotation makes the body one raw token; inside a quotation the
     * body stays tokenized, but a `;` comment is one token to the line end. */
    int asm_state;
    bool in_quotation;
    bool quoted_asm;
    bool raw_pending;
} Tokenizer;

static void tokenizer_init(Tokenizer *tokenizer, Reader *reader, const char *source) {
    tokenizer->source = source;
    tokenizer->length = strlen(source);
    tokenizer->index = 0;
    tokenizer->line = 1;
    tokenizer->column = 0;
    tokenizer->reader = reader;
    tokenizer->path = NULL;
    tokenizer->asm_state = 0;
    tokenizer->in_quotation = false;
    tokenizer->quoted_asm = false;
    tokenizer->raw_pending = false;
}

static bool tokenizer_next_basic(Tokenizer *tokenizer, Token *out);
static bool tokenizer_next_impl(Tokenizer *tokenizer, Token *out);

static bool tokenizer_next(Tokenizer *tokenizer, Token *out) {
    if (!tokenizer_next_impl(tokenizer, out)) return false;
    out->src = tokenizer->source;
    out->src_path = tokenizer->path;
    out->chain = NULL;
    out->origin = NULL;
    out->canonical = false;
    return true;
}

/* Index of the `}` closing a raw :asm body that starts at `pos`, or -1:
 * `;` comments run to the line end and quotes to their match (or the line
 * end), so neither can close the body. */
static long asm_raw_body_end(const char *src, size_t len, size_t pos) {
    size_t i = pos;
    while (i < len) {
        char ch = src[i];
        if (ch == '}') return (long)i;
        if (ch == ';') {
            while (i < len && src[i] != '\n') i++;
            continue;
        }
        if (ch == '\'' || ch == '"' || ch == '`') {
            size_t j = i + 1;
            while (j < len && src[j] != '\n' && src[j] != ch) j++;
            i = (j < len && src[j] == ch) ? j + 1 : j;
            continue;
        }
        i++;
    }
    return -1;
}

static void tokenizer_advance_to(Tokenizer *tokenizer, size_t target) {
    while (tokenizer->index < target) {
        if (tokenizer->source[tokenizer->index] == '\n') {
            tokenizer->line++;
            tokenizer->column = 0;
        } else {
            tokenizer->column++;
        }
        tokenizer->index++;
    }
}

static bool tokenizer_take_span(Tokenizer *tokenizer, size_t start, size_t end, Token *out) {
    tokenizer_advance_to(tokenizer, start);
    out->line = tokenizer->line;
    out->column = tokenizer->column;
    out->start = (int)start;
    out->end = (int)end;
    out->lexeme = (char *)xmalloc(end - start + 1);
    memcpy(out->lexeme, tokenizer->source + start, end - start);
    out->lexeme[end - start] = '\0';
    tokenizer_advance_to(tokenizer, end);
    return true;
}

/* Feed one lexeme to the `:asm NAME [( .. )] {` recognizer. */
static bool tokenizer_asm_header(Tokenizer *tokenizer, const char *lex) {
    switch (tokenizer->asm_state) {
    case 0:
        if (strcmp(lex, ":asm") == 0) tokenizer->asm_state = 1;
        return false;
    case 1:
        tokenizer->asm_state = 2;
        return false;
    case 2:
        if (strcmp(lex, "(") == 0) {
            tokenizer->asm_state = 3;
            return false;
        }
        tokenizer->asm_state = strcmp(lex, ":asm") == 0 ? 1 : 0;
        return strcmp(lex, "{") == 0;
    default:
        if (strcmp(lex, ")") == 0) tokenizer->asm_state = 2;
        return false;
    }
}

static bool tokenizer_next_impl(Tokenizer *tokenizer, Token *out) {
    const char *src = tokenizer->source;
    size_t len = tokenizer->length;
    if (tokenizer->raw_pending) {
        tokenizer->raw_pending = false;
        long close = asm_raw_body_end(src, len, tokenizer->index);
        if (close >= 0) {
            size_t body = tokenizer->index;
            while (body < (size_t)close && isspace((unsigned char)src[body])) body++;
            if (body < (size_t)close) {
                return tokenizer_take_span(tokenizer, body, (size_t)close, out);
            }
            tokenizer_advance_to(tokenizer, (size_t)close);
        }
    }
    if (tokenizer->quoted_asm) {
        size_t i = tokenizer->index;
        while (i < len && isspace((unsigned char)src[i])) i++;
        if (i < len && src[i] == ';') {
            size_t end = i;
            while (end < len && src[end] != '\n') end++;
            return tokenizer_take_span(tokenizer, i, end, out);
        }
    }
    if (!tokenizer_next_basic(tokenizer, out)) {
        return false;
    }
    const char *lex = out->lexeme;
    if (strcmp(lex, "`") == 0) {
        tokenizer->in_quotation = !tokenizer->in_quotation;
        tokenizer->quoted_asm = false;
    } else if (tokenizer->quoted_asm) {
        if (strcmp(lex, "}") == 0) tokenizer->quoted_asm = false;
    } else if (tokenizer_asm_header(tokenizer, lex)) {
        if (tokenizer->in_quotation) {
            tokenizer->quoted_asm = true;
        } else {
            tokenizer->raw_pending = true;
        }
    }
    return true;
}

static bool tokenizer_next_basic(Tokenizer *tokenizer, Token *out) {
    const char *src = tokenizer->source;
    size_t len = tokenizer->length;
    size_t idx = tokenizer->index;
    int line = tokenizer->line;
    int col = tokenizer->column;

    while (idx < len) {
        char ch = src[idx];
        if (ch == '"') {
            size_t start = idx;
            int token_line = line;
            int token_col = col;
            idx++;
            col++;
            bool escape = false;
            while (idx < len) {
                char c = src[idx++];
                if (c == '\n') {
                    line++;
                    col = 0;
                } else {
                    col++;
                }
                if (escape) {
                    escape = false;
                    continue;
                }
                if (c == '\\') {
                    escape = true;
                    continue;
                }
                if (c == '"') {
                    size_t end = idx;
                    size_t tok_len = end - start;
                    char *lex = (char *)xmalloc(tok_len + 1);
                    memcpy(lex, src + start, tok_len);
                    lex[tok_len] = '\0';
                    out->lexeme = lex;
                    out->line = token_line;
                    out->column = token_col;
                    out->start = (int)start;
                    out->end = (int)end;
                    tokenizer->index = idx;
                    tokenizer->line = line;
                    tokenizer->column = col;
                    return true;
                }
            }
            /* Where the string starts, for the report. */
            memset(&g_diag_at, 0, sizeof g_diag_at);
            g_diag_at.lexeme = (char *)"\"";
            g_diag_at.line = token_line;
            g_diag_at.column = token_col;
            g_diag_at_set = true;
            fprintf(stderr, "[error] unterminated string literal\n");
            exit(1);
        }
        if (ch == '\'' && idx + 2 < len) {
            /* A character literal is one token, even ' ' (a space). */
            size_t j = idx + 1;
            unsigned char first = (unsigned char)src[j];
            if (first == '\\') {
                j += (j + 1 < len && src[j + 1] == 'x') ? 4 : 2;
            } else {
                j += first >= 0xF0 ? 4 : first >= 0xE0 ? 3 : first >= 0xC0 ? 2 : 1;
            }
            if (j < len && src[j] == '\'' && first != '\'' && first != '\n') {
                size_t tok_len = j + 1 - idx;
                char *lex = (char *)xmalloc(tok_len + 1);
                memcpy(lex, src + idx, tok_len);
                lex[tok_len] = '\0';
                out->lexeme = lex;
                out->line = line;
                out->column = col;
                out->start = (int)idx;
                out->end = (int)(j + 1);
                tokenizer->index = j + 1;
                tokenizer->line = line;
                tokenizer->column = col + (int)tok_len;
                return true;
            }
        }
        if (ch == '#') {
            while (idx < len && src[idx] != '\n' && src[idx] != '\r') {
                idx++;
            }
            continue;
        }
        /* Fixed backtick rule: '`' and the escaped backtick '\`' are always
         * tokens of their own and end a word in progress. */
        if (ch == '`' || (ch == '\\' && idx + 1 < len && src[idx + 1] == '`')) {
            size_t tok_len = ch == '`' ? 1 : 2;
            char *lex = (char *)xmalloc(tok_len + 1);
            memcpy(lex, src + idx, tok_len);
            lex[tok_len] = '\0';
            out->lexeme = lex;
            out->line = line;
            out->column = col;
            out->start = (int)idx;
            out->end = (int)(idx + tok_len);
            tokenizer->index = idx + tok_len;
            tokenizer->line = line;
            tokenizer->column = col + (int)tok_len;
            return true;
        }

        bool matched = false;
        const char *matched_tok = NULL;
        for (size_t i = 0; i < tokenizer->reader->token_order.len; i++) {
            const char *tok = tokenizer->reader->token_order.data[i];
            size_t tok_len = strlen(tok);
            if (tok_len == 0) {
                continue;
            }
            if (idx + tok_len <= len && strncmp(src + idx, tok, tok_len) == 0) {
                matched = true;
                matched_tok = tok;
                size_t start = idx;
                int token_line = line;
                int token_col = col;
                idx += tok_len;
                col += (int)tok_len;
                out->lexeme = str_dup(matched_tok);
                out->line = token_line;
                out->column = token_col;
                out->start = (int)start;
                out->end = (int)idx;
                tokenizer->index = idx;
                tokenizer->line = line;
                tokenizer->column = col;
                return true;
            }
        }
        if (matched) {
            continue;
        }
        if (isspace((unsigned char)ch)) {
            if (ch == '\n') {
                line++;
                col = 0;
            } else {
                col++;
            }
            idx++;
            continue;
        }
        size_t start = idx;
        int token_line = line;
        int token_col = col;
        while (idx < len) {
            char c = src[idx];
            bool is_sep = isspace((unsigned char)c) || c == '"' || c == '#' || c == '`' ||
                          (c == '\\' && idx + 1 < len && src[idx + 1] == '`');
            if (is_sep) {
                break;
            }
            bool token_hit = false;
            for (size_t i = 0; i < tokenizer->reader->token_order.len; i++) {
                const char *tok = tokenizer->reader->token_order.data[i];
                size_t tok_len = strlen(tok);
                if (tok_len && idx + tok_len <= len && strncmp(src + idx, tok, tok_len) == 0) {
                    token_hit = true;
                    break;
                }
            }
            if (token_hit) {
                break;
            }
            idx++;
            col++;
        }
        size_t tok_len = idx - start;
        if (tok_len) {
            char *lex = (char *)xmalloc(tok_len + 1);
            memcpy(lex, src + start, tok_len);
            lex[tok_len] = '\0';
            out->lexeme = lex;
            out->line = token_line;
            out->column = token_col;
            out->start = (int)start;
            out->end = (int)idx;
            tokenizer->index = idx;
            tokenizer->line = line;
            tokenizer->column = col;
            return true;
        }
        idx++;
        col++;
    }

    tokenizer->index = idx;
    tokenizer->line = line;
    tokenizer->column = col;
    return false;
}

struct Parser {
    Dictionary *dictionary;
    Reader *reader;
    TokenVec tokens;
    size_t pos;
    Tokenizer tokenizer;
    bool tokenizer_exhausted;
    struct {
        FormVec forms;
        StrMap variables;
        StrVec *prelude;
        StrVec *bss;
    } module;
    Definition *current_def;
    Word **definition_stack;
    size_t definition_stack_len;
    size_t definition_stack_cap;
    Word *last_defined;
    FileSpanVec file_spans;
    char *source;
    struct {
        char *name;
        StrVec tokens;
        int param_count;
        bool active;
        int64_t priority;
    } macro_recording;
    struct {
        bool active;
        char *name;
        char **params;
        int param_count;
        size_t control_depth;
        Definition *def;
        int64_t priority;
        size_t token_start;     /* the body's first token */
        Token start_token;      /* `macro` */
    } macro_body;
    /* Set by `priority N` for the next definition. */
    bool has_pending_priority;
    /* Emits made while the parser has not advanced join in call order:
     * the input position of the first and the tokens emitted since. */
    bool emit_anchor_set;
    size_t emit_anchor_pos;
    size_t emit_anchor_len;
    /* Compile-error recovery: parser_run_loop nesting, and the outermost
     * token list while a nested parse (subparse, macro recompile) runs on
     * its own. */
    int run_depth;
    int nested_tokens;
    /* The frontend units whose output is being read, innermost last. */
    size_t *fe_stack;
    size_t fe_len, fe_cap;
    /* cstruct layouts by name: (size << 16) | align. */
    StrMap cstructs;
    bool cstructs_ready;
    TokenVec outer_tokens;
    bool outer_exhausted;
    int64_t pending_priority;
    /* Quotations waiting for their `$( )` expressions to be parsed. */
    QuoteTemplate **pending_quotes;
    size_t pending_quote_len;
    struct {
        char *type;
        char *false_label;
        char *end_label;
        char *begin_label;
        char *loop_label;
        int line;
        int column;
        StrVec with_names;
        /* A frame pushed by ct-control-push (NULL for built-in frames): a
         * map whose "close_ops" list `end` emits. */
        struct CtMap *frame;
        /* A `match`: its clauses, whether a clause body is open, and the
         * names that clause binds (`$name` in its body). */
        MatchSpec *match_spec;
        bool match_open;
        StrVec match_names;
        StrVec match_keys;      /* the shapes of its clauses' patterns */
        /* The `else` frames an `else <cond> if` chain on one line merged
         * into this frame (see parser_flexible_end). */
        int chain;
        bool do_seen;       /* a `while` frame: its `do` was read */
        int else_line;      /* an `else` frame: the line of its `else` */
    } *control_stack;
    size_t control_len;
    size_t control_cap;
    int label_counter;
    int gensym_counter;
    char *token_hook;
    /* Running transformations whose injected tokens get a frame (token
     * hooks), and the macros whose bodies run (ct-macro-context). */
    struct { const char *kind; char *name; Token trigger; } *exp_ctx;
    size_t exp_ctx_len, exp_ctx_cap;
    struct { char *name; struct Word *word; Token trigger; } *macro_ctx;
    size_t macro_ctx_len, macro_ctx_cap;
    /* Language packs (ct-lang-*): each owns token hooks and words, which
     * work only while it is active. */
    struct LangPack *packs;
    size_t pack_len;
    size_t pack_cap;
    int hook_counter;
    struct RwEngine *rewrites;       /* NULL until a rewrite word is used */
    /* Open ct-parser-session-begin sessions, innermost last: the token
     * list, cursor and last token each saved. */
    struct ParserSession *sessions;
    size_t session_len, session_cap;
    int session_counter;
    Token last_token;
    bool has_last_token;
    StrMap variable_labels;
    CompileTimeVM *ct_vm;
    /* Assembly output buffers: CT .text and .data fragments, and
     * the runtime BSS buffer, which holds the standard layout until it is
     * replaced or cleared (bss_replaced). */
    StrVec *custom_prelude;
    StrVec *custom_data;
    StrVec *custom_bss;
    bool bss_replaced;
    bool pending_inline_def;
    bool pending_preserve_def;
    bool uses_libc;
    bool uses_libm;
    char *primary_path;
};

/* forward declarations for helpers used by CT eval intrinsic */
static char *path_dirname(const char *path);
static char *l2_default_root_dir(void);
static char *expand_imports_from_source(const char *content, const char *base_dir, StrVec *include_dirs, StrMap *visited, FileSpanVec *spans, int *line_counter);
static void parse_tokens(Parser *parser, const char *source);
static void parse_tokens_continue(Parser *parser, const char *source);

typedef enum {
    CT_NIL,
    CT_INT,
    CT_STR,
    CT_TOKEN,
    CT_LIST,
    CT_MAP,
    CT_SYNTAX,  /* a quotation value: as.list holds CT_TOKEN items */
    CT_HANDLE   /* a rewrite rule's or token hook's handle: as.i64 its id, sub its type */
} CtValueKind;

/* The types of CT_HANDLE values (as the Python compiler's handle classes). */
enum { CT_HANDLE_REWRITE = 1, CT_HANDLE_TOKEN_HOOK = 2, CT_HANDLE_DEFINITION = 3 };

typedef struct CtValue CtValue;

VEC_DECL(CtValueVec, CtValue);

typedef struct {
    CtValueVec items;
} CtList;

/* CT map: insertion-ordered entries with typed keys
 * (string, integer, or nil), plus an index from an encoded key to the entry
 * position.  Updating an existing key keeps its stored key and position. */
typedef struct CtMap {
    CtValue *keys;
    CtValue *values;
    size_t cap;
    size_t len;
    StrMap index;
} CtMap;

struct CtValue {
    CtValueKind kind;
    int sub;        /* CT_HANDLE: its type */
    union {
        int64_t i64;
        char *str;
        Token token;
        CtList *list;
        CtMap *map;
    } as;
};

/* The Diagnostic of an error raised with ct-diagnostic-raise, used for its
 * compiler.error event. */
static CtValue g_pending_error_diag;
/* The diagnostic code of the error being raised, when its raiser knows it
 * (ct-parser-error); otherwise it is told from the message. */
static const char *g_pending_error_code;

/* The VM compile errors found outside it (emission) are dispatched on. */
static CompileTimeVM *g_recovery_vm;
/* The compiler program (l2c): errors are reported as the Python compiler
 * reports them (diag_report), parsing goes on after a parse error, and
 * compile-only marks do not spread to the words using them. */
static bool g_cli_diagnostics = false;
/* -W NAME / -W all, --Werror (as the Python compiler: they apply to the
 * warnings of a category, `redefine`). */
static bool g_warn_redefine = false;
static bool g_werror = false;
struct Parser;
static void diag_ct_note(const char *level, const char *code, const char *message);
static int g_diag_errors = 0;
static const int g_diag_max_errors = 20;
/* The op the compile-time VM runs and the one being emitted (with its
 * word), for the location of their errors. */
static SourceLocation *g_ct_op_loc = NULL;
static SourceLocation *g_emit_loc = NULL;
static const char *g_emit_word = NULL;
static bool g_in_emission = false;

static bool recovery_retry_inline(CompileTimeVM *vm, const char *message);
static void recovery_inline_succeeded(CompileTimeVM *vm);

struct CompileTimeVM {
    Parser *parser;
    Dictionary *dictionary;
    CtValueVec stack;
    CtValueVec rstack;
    IntVec loop_remaining;
    IntVec loop_begin;
    IntVec loop_initial;
    /* The return stack depth below each loop's counter. */
    IntVec loop_rdepth;
    StrVec call_stack;
    /* Macro expansion: the running body's parameter bindings and output. */
    char **binding_names;
    CtValue *binding_values;
    size_t binding_len;
    TokenVec *emit_out;
    /* `$( )` values awaiting their quotation, and expression stack depths. */
    CtValueVec unquote_values;
    IntVec unquote_depths;
    /* Running a program's code (an eval's top level and the words it calls)
     * rather than compile-time code: a string literal is then its runtime
     * (address, length) cells, as in a compiled program. */
    bool runtime_mode;
    /* Set by `exit`: every running word returns, and the eval ends. */
    bool exit_requested;
    /* Bindings in force before each `match` clause running (restored by
     * OP_MATCH_LEAVE), innermost last. */
    char ***match_saved_names;
    CtValue **match_saved_values;
    size_t *match_saved_lens;
    size_t match_saved_len;
    size_t match_saved_cap;
    /* Frames of the `with` blocks running, innermost last. */
    int64_t **with_frames;
    size_t with_len;
    size_t with_cap;
};

static CtList *rw_pack_rules(Parser *parser, const char *pack, int stage);

static CtValue ct_make_nil(void) {
    CtValue v = {0};
    v.kind = CT_NIL;
    return v;
}

static CtValue ct_make_int(int64_t i) {
    CtValue v = {0};
    v.kind = CT_INT;
    v.as.i64 = i;
    return v;
}

static CtValue ct_make_str(const char *s) {
    CtValue v = {0};
    v.kind = CT_STR;
    v.as.str = str_dup(s);
    return v;
}

static CtValue ct_make_token(Token token) {
    CtValue v = {0};
    v.kind = CT_TOKEN;
    v.as.token = token;
    return v;
}

static CtValue ct_make_list(CtList *list) {
    CtValue v = {0};
    v.kind = CT_LIST;
    v.as.list = list;
    return v;
}

static CtValue ct_make_map(CtMap *map) {
    CtValue v = {0};
    v.kind = CT_MAP;
    v.as.map = map;
    return v;
}


static void ct_stack_init(CtValueVec *vec) {
    VEC_INIT(vec);
}

static void ct_stack_push(CtValueVec *vec, CtValue value) {
    VEC_PUSH(vec, value);
}

static CtValue ct_stack_pop(CtValueVec *vec) {
    if (!vec->len) {
        CtValue v = ct_make_nil();
        return v;
    }
    return VEC_POP(vec);
}

static CtValue ct_stack_peek(CtValueVec *vec) {
    if (!vec->len) {
        CtValue v = ct_make_nil();
        return v;
    }
    return vec->data[vec->len - 1];
}

static bool try_parse_int(const char *lexeme, int64_t *out);

static int64_t ct_value_to_int(CtValue v) {
    if (v.kind == CT_INT) {
        return v.as.i64;
    }
    if (v.kind == CT_STR && v.as.str) {
        int64_t parsed = 0;
        if (try_parse_int(v.as.str, &parsed)) {
            return parsed;
        }
    }
    if (v.kind == CT_TOKEN && v.as.token.lexeme) {
        int64_t parsed = 0;
        if (try_parse_int(v.as.token.lexeme, &parsed)) {
            return parsed;
        }
    }
    return 0;
}

static CtList *ct_list_new(void) {
    CtList *list = (CtList *)xmalloc(sizeof(CtList));
    VEC_INIT(&list->items);
    return list;
}

static CtMap *ct_map_new(void) {
    CtMap *map = (CtMap *)xmalloc(sizeof(CtMap));
    map->keys = NULL;
    map->values = NULL;
    map->cap = 0;
    map->len = 0;
    strmap_init(&map->index);
    return map;
}

/* Encode a supported map key; returns NULL for unsupported key kinds. */
static char *ct_map_encode_key(CtValue key) {
    switch (key.kind) {
        case CT_STR:
            return str_printf("s%s", key.as.str ? key.as.str : "");
        case CT_INT:
            return str_printf("i%lld", (long long)key.as.i64);
        case CT_NIL:
            return str_dup("n");
        default:
            return NULL;
    }
}

static long ct_map_find(CtMap *map, const char *encoded) {
    void *slot = strmap_get(&map->index, encoded);
    return slot ? (long)((uintptr_t)slot - 1) : -1;
}

/* Insert or update; the key must already be validated as supported. */
static void ct_map_put(CtMap *map, CtValue key, CtValue value) {
    char *encoded = ct_map_encode_key(key);
    long found = ct_map_find(map, encoded);
    if (found >= 0) {
        map->values[found] = value;
        free(encoded);
        return;
    }
    if (map->len + 1 > map->cap) {
        map->cap = map->cap ? map->cap * 2 : 8;
        map->keys = (CtValue *)xrealloc(map->keys, map->cap * sizeof(CtValue));
        map->values = (CtValue *)xrealloc(map->values, map->cap * sizeof(CtValue));
    }
    CtValue stored_key = key.kind == CT_STR ? ct_make_str(key.as.str ? key.as.str : "") : key;
    map->keys[map->len] = stored_key;
    map->values[map->len] = value;
    map->len++;
    strmap_set(&map->index, encoded, (void *)(uintptr_t)map->len);
    free(encoded);
}

static bool ct_map_lookup(CtMap *map, CtValue key, CtValue *out) {
    char *encoded = ct_map_encode_key(key);
    if (!encoded) {
        return false;
    }
    long found = ct_map_find(map, encoded);
    free(encoded);
    if (found < 0) {
        return false;
    }
    *out = map->values[found];
    return true;
}

static void ct_map_clear_entries(CtMap *map) {
    map->len = 0;
    strmap_init(&map->index);
}

static void emit_line(FunctionEmitter *builder, const char *line) {
    VEC_PUSH(builder->text, str_dup(line));
}

static void emitter_init(FunctionEmitter *builder, StrVec *text, bool debug) {
    builder->text = text;
    builder->debug_enabled = debug;
    builder->current_loc = NULL;
}

static char *sanitize_label(const char *name) {
    size_t len = strlen(name);
    char *out = (char *)xmalloc(len * 4 + 2);
    size_t pos = 0;
    for (size_t i = 0; i < len; i++) {
        unsigned char ch = (unsigned char)name[i];
        if (isalnum(ch) || ch == '_') {
            out[pos++] = ch;
        } else {
            pos += (size_t)sprintf(out + pos, "_%02x", ch);
        }
    }
    if (pos == 0) {
        out[pos++] = 'a';
    }
    if (isdigit((unsigned char)out[0])) {
        memmove(out + 1, out, pos);
        out[0] = '_';
        pos++;
    }
    out[pos] = '\0';
    return out;
}

static char *path_basename(const char *path);
static char *path_join(const char *a, const char *b);

static SourceLocation *location_for_token(Parser *parser, Token token) {
    for (size_t i = 0; i < parser->file_spans.len; i++) {
        FileSpan span = parser->file_spans.data[i];
        if (token.line >= span.start_line && token.line < span.end_line) {
            int local_line = span.local_start_line + (token.line - span.start_line);
            SourceLocation *loc = (SourceLocation *)xmalloc(sizeof(SourceLocation));
            loc->path = path_basename(span.path);
            loc->line = local_line;
            loc->column = token.column;
            loc->full_path = span.path;
            return loc;
        }
    }
    SourceLocation *loc = (SourceLocation *)xmalloc(sizeof(SourceLocation));
    loc->path = parser->primary_path ? path_basename(parser->primary_path) : str_dup("<source>");
    loc->line = token.line;
    loc->column = token.column;
    loc->full_path = parser->primary_path;
    return loc;
}

/* "line:column" of a token in its file, as messages give it. */
static char *parser_token_at(Parser *parser, Token t) {
    SourceLocation *loc = location_for_token(parser, t);
    char *at = str_printf("%d:%d", loc->line, loc->column + 1);
    free(loc->path);
    free(loc);
    return at;
}

static void parser_push_control(Parser *parser, const char *type) {
    if (parser->control_len + 1 > parser->control_cap) {
        parser->control_cap = parser->control_cap ? parser->control_cap * 2 : 16;
        parser->control_stack = xrealloc(parser->control_stack, parser->control_cap * sizeof(*parser->control_stack));
    }
    parser->control_stack[parser->control_len].type = str_dup(type);
    parser->control_stack[parser->control_len].false_label = NULL;
    parser->control_stack[parser->control_len].end_label = NULL;
    parser->control_stack[parser->control_len].begin_label = NULL;
    parser->control_stack[parser->control_len].loop_label = NULL;
    parser->control_stack[parser->control_len].line = parser->has_last_token ? parser->last_token.line : 0;
    parser->control_stack[parser->control_len].column = parser->has_last_token ? parser->last_token.column : 0;
    VEC_INIT(&parser->control_stack[parser->control_len].with_names);
    parser->control_stack[parser->control_len].frame = NULL;
    parser->control_stack[parser->control_len].match_spec = NULL;
    parser->control_stack[parser->control_len].chain = 0;
    parser->control_stack[parser->control_len].do_seen = false;
    parser->control_stack[parser->control_len].else_line = -1;
    parser->control_stack[parser->control_len].match_open = false;
    VEC_INIT(&parser->control_stack[parser->control_len].match_keys);
    VEC_INIT(&parser->control_stack[parser->control_len].match_names);
    parser->control_len++;
}

static int parser_pop_control(Parser *parser, const char *expected_type) {
    if (!parser->control_len) {
        return -1;
    }
    if (expected_type && strcmp(parser->control_stack[parser->control_len - 1].type, expected_type) != 0) {
        return -2;
    }
    parser->control_len--;
    return 0;
}

static void parser_emit_op(Parser *parser, Op op) {
    if (op.loc == NULL && parser->has_last_token) {
        op.loc = location_for_token(parser, parser->last_token);
    }
    if (parser->current_def) {
        VEC_PUSH(&parser->current_def->body, op);
    } else {
        /* Top-level code: consecutive ops share one `<top>` definition, so
         * an `if` or a loop keeps its labels and jumps together. */
        if (parser->module.forms.len > 0) {
            Form *last = &parser->module.forms.data[parser->module.forms.len - 1];
            Definition *prev = last->kind == FORM_DEF ? (Definition *)last->ptr : NULL;
            if (prev && prev->name && strcmp(prev->name, "<top>") == 0) {
                VEC_PUSH(&prev->body, op);
                return;
            }
        }
        Form form = {0};
        form.kind = FORM_DEF;
        Definition *dummy = (Definition *)xmalloc(sizeof(Definition));
        *dummy = (Definition){0};
        dummy->name = str_dup("<top>");
        VEC_INIT(&dummy->body);
        VEC_PUSH(&dummy->body, op);
        form.ptr = dummy;
        VEC_PUSH(&parser->module.forms, form);
    }
}

static void parser_init(Parser *parser, Dictionary *dict, Reader *reader) {
    parser->dictionary = dict;
    parser->reader = reader;
    VEC_INIT(&parser->tokens);
    parser->pos = 0;
    parser->emit_anchor_set = false;
    parser->emit_anchor_len = 0;
    parser->tokenizer_exhausted = false;
    VEC_INIT(&parser->module.forms);
    strmap_init(&parser->module.variables);
    parser->module.prelude = NULL;
    parser->module.bss = NULL;
    parser->current_def = NULL;
    parser->definition_stack = NULL;
    parser->definition_stack_len = 0;
    parser->definition_stack_cap = 0;
    parser->last_defined = NULL;
    VEC_INIT(&parser->file_spans);
    parser->source = NULL;
    parser->macro_recording.active = false;
    memset(&parser->macro_body, 0, sizeof(parser->macro_body));
    parser->pending_quotes = NULL;
    parser->pending_quote_len = 0;
    parser->control_stack = NULL;
    parser->control_len = 0;
    parser->control_cap = 0;
    parser->label_counter = 0;
    parser->gensym_counter = 0;
    parser->token_hook = NULL;
    parser->has_last_token = false;
    strmap_init(&parser->variable_labels);
    parser->ct_vm = NULL;
    parser->custom_prelude = NULL;
    parser->custom_data = NULL;
    parser->custom_bss = NULL;
    parser->bss_replaced = false;
    parser->pending_inline_def = false;
    parser->pending_preserve_def = false;
    parser->uses_libc = false;
    parser->uses_libm = false;
    parser->primary_path = NULL;
}

/* The built-in `syscall` (emitted inline by l2c, see emit_syscall_inline). */
static AsmDefinition *g_builtin_syscall_def = NULL;

static void register_builtin_syscall(Parser *parser) {
    AsmDefinition *def = (AsmDefinition *)xmalloc(sizeof(AsmDefinition));
    memset(def, 0, sizeof(AsmDefinition));
    g_builtin_syscall_def = def;
    def->name = str_dup("syscall");
    def->body = str_dup(
        "    mov rax, [r12]\n"
        "    add r12, 8\n"
        "    mov rcx, [r12]\n"
        "    add r12, 8\n"
        "    cmp rcx, 6\n"
        "    jle .sys_args\n"
        "    mov rcx, 6\n"
        ".sys_args:\n"
        "    cmp rcx, 6\n"
        "    jl .arg5\n"
        "    mov r9, [r12]\n"
        "    add r12, 8\n"
        ".arg5:\n"
        "    cmp rcx, 5\n"
        "    jl .arg4\n"
        "    mov r8, [r12]\n"
        "    add r12, 8\n"
        ".arg4:\n"
        "    cmp rcx, 4\n"
        "    jl .arg3\n"
        "    mov r10, [r12]\n"
        "    add r12, 8\n"
        ".arg3:\n"
        "    cmp rcx, 3\n"
        "    jl .arg2\n"
        "    mov rdx, [r12]\n"
        "    add r12, 8\n"
        ".arg2:\n"
        "    cmp rcx, 2\n"
        "    jl .arg1\n"
        "    mov rsi, [r12]\n"
        "    add r12, 8\n"
        ".arg1:\n"
        "    cmp rcx, 1\n"
        "    jl .do_syscall\n"
        "    mov rdi, [r12]\n"
        "    add r12, 8\n"
        ".do_syscall:\n"
        "    syscall\n"
        "    sub r12, 8\n"
        "    mov [r12], rax\n"
    );

    Word *word = dictionary_lookup(parser->dictionary, def->name);
    if (!word) {
        word = (Word *)xmalloc(sizeof(Word));
        memset(word, 0, sizeof(Word));
        word->name = str_dup(def->name);
        dictionary_register(parser->dictionary, word);
    }
    word->asm_def = def;
    Form form = {0};
    form.kind = FORM_ASM;
    form.ptr = def;
    VEC_PUSH(&parser->module.forms, form);
}

static void ensure_tokens(Parser *parser, size_t upto) {
    if (parser->tokenizer_exhausted) {
        return;
    }
    while (parser->tokens.len <= upto && !parser->tokenizer_exhausted) {
        Token tok = {0};
        if (!tokenizer_next(&parser->tokenizer, &tok)) {
            parser->tokenizer_exhausted = true;
            break;
        }
        VEC_PUSH(&parser->tokens, tok);
    }
}

static bool parser_eof(Parser *parser) {
    ensure_tokens(parser, parser->pos);
    return parser->pos >= parser->tokens.len;
}

static Token parser_peek_token(Parser *parser) {
    ensure_tokens(parser, parser->pos);
    if (parser->pos >= parser->tokens.len) {
        Token empty = {0};
        empty.lexeme = NULL;
        return empty;
    }
    return parser->tokens.data[parser->pos];
}

static Token parser_next_token(Parser *parser) {
    ensure_tokens(parser, parser->pos);
    if (parser->pos >= parser->tokens.len) {
        Token empty = {0};
        empty.lexeme = NULL;
        return empty;
    }
    Token tok = parser->tokens.data[parser->pos++];
    parser->last_token = tok;
    parser->has_last_token = true;
    return tok;
}

static char *parser_new_label(Parser *parser, const char *prefix) {
    char *label = str_printf("L_%s_%d", prefix, parser->label_counter++);
    return label;
}

static void ct_vm_init(CompileTimeVM *vm, Parser *parser) {
    g_recovery_vm = vm;
    vm->parser = parser;
    vm->dictionary = parser->dictionary;
    ct_stack_init(&vm->stack);
    ct_stack_init(&vm->rstack);
    VEC_INIT(&vm->loop_remaining);
    VEC_INIT(&vm->loop_begin);
    VEC_INIT(&vm->loop_initial);
    VEC_INIT(&vm->loop_rdepth);
    VEC_INIT(&vm->call_stack);
    vm->binding_names = NULL;
    vm->binding_values = NULL;
    vm->binding_len = 0;
    vm->emit_out = NULL;
    ct_stack_init(&vm->unquote_values);
    VEC_INIT(&vm->unquote_depths);
}

static void ct_vm_reset(CompileTimeVM *vm) {
    vm->stack.len = 0;
    vm->rstack.len = 0;
    vm->loop_remaining.len = 0;
    vm->loop_begin.len = 0;
    vm->loop_initial.len = 0;
    vm->loop_rdepth.len = 0;
    vm->call_stack.len = 0;
}

static bool try_parse_int(const char *lexeme, int64_t *out);
static void parser_inject_tokens(Parser *parser, TokenVec *injected);
static void parser_emit_word(Parser *parser, const char *name);
static void parser_loop_exit(Parser *parser, bool is_break);
static void parser_handle_bss_list(Parser *parser, Token open);
static char *asm_reconstruct_from_tokens(StrVec *toks);
static char *ct_intern_string(const char *text);
static void ct_value_type_error(CompileTimeVM *vm, const char *word, const char *expected, CtValue got);

static void ct_trace_error(CompileTimeVM *vm, const char *msg) {
    fprintf(stderr, "[error] %s\n", msg);
    if (vm && vm->call_stack.len) {
        fprintf(stderr, "[error] compile-time call stack:\n");
        for (size_t i = 0; i < vm->call_stack.len; i++) {
            fprintf(stderr, "  - %s\n", vm->call_stack.data[i]);
        }
    }
    exit(1);
}

// Pop the data stack; popping an empty one is an error, as in the Python
// compile-time VM (it used to yield nil, so `drop` on an empty stack passed).
static CtValue ct_pop(CompileTimeVM *vm) {
    if (!vm->stack.len) {
        const char *word = vm->call_stack.len ? vm->call_stack.data[vm->call_stack.len - 1] : "?";
        char *msg = str_printf("stack underflow in '%s': the stack is empty", word);
        ct_trace_error(vm, msg);
        free(msg);
    }
    return VEC_POP(&vm->stack);
}

static int64_t ct_pop_int(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind == CT_STR) {
        int64_t out = 0;
        if (try_parse_int(v.as.str, &out)) {
            return out;
        }
    }
    if (v.kind != CT_INT) {
        const char *kind = "unknown";
        const char *extra = "";
        if (v.kind == CT_NIL) {
            kind = "nil";
        } else if (v.kind == CT_STR) {
            kind = "string";
            extra = v.as.str ? v.as.str : "";
        } else if (v.kind == CT_TOKEN) {
            kind = "token";
            extra = v.as.token.lexeme ? v.as.token.lexeme : "";
        } else if (v.kind == CT_LIST) {
            kind = "list";
        } else if (v.kind == CT_MAP) {
            kind = "map";
        }
        char *msg = NULL;
        if (extra[0] != '\0') {
            msg = str_printf("expected integer on compile-time stack (got %s: %s)", kind, extra);
        } else {
            msg = str_printf("expected integer on compile-time stack (got %s)", kind);
        }
        ct_trace_error(vm, msg);
        free(msg);
    }
    return v.as.i64;
}


static char *ct_pop_str(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind == CT_TOKEN) {
        return str_dup(v.as.token.lexeme);
    }
    if (v.kind != CT_STR) {
        ct_trace_error(vm, "expected string on compile-time stack");
    }
    return str_dup(v.as.str);
}

static CtList *ct_pop_list(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_LIST) {
        ct_trace_error(vm, "expected list on compile-time stack");
    }
    return v.as.list;
}

static Token ct_pop_token(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind == CT_TOKEN) {
        return v.as.token;
    }
    if (v.kind == CT_STR) {
        Token tok = {0};
        tok.lexeme = v.as.str;
        tok.line = 0;
        tok.column = 0;
        tok.start = 0;
        tok.end = 0;
        return tok;
    }
    ct_trace_error(vm, "expected token on compile-time stack");
    Token tok = {0};
    tok.lexeme = str_dup("");
    return tok;
}

static void ct_word_call(CompileTimeVM *vm, Word *word);
static char *ct_string_from_value(CtValue v);
// Try a JIT-safe :asm word on an integer-only CT stack; otherwise use the
// existing CT execution path.
static bool ct_try_asm_jit(CompileTimeVM *vm, Word *word, AsmDefinition *asm_def);

static const char *ct_kind_name(CtValueKind kind);

/* An :asm word neither ct_try_asm_io nor ct_try_asm_jit could run.  Its
 * machine code works on raw 8-byte cells, so it cannot take a list, map,
 * string, token or syntax value; carrying on would leave the stack as it was
 * and fail later with a confusing underflow, so stop here instead. */
static void ct_asm_unrunnable(CompileTimeVM *vm, Word *word) {
    char *msg = NULL;
    for (size_t i = vm->stack.len; i-- > 0;) {
        if (vm->stack.data[i].kind != CT_INT) {
            msg = str_printf("asm word '%s' cannot run at compile time on a %s value (stack item %zu from the top); "
                             "asm works on integer cells only", word->name,
                             ct_kind_name(vm->stack.data[i].kind), vm->stack.len - 1 - i);
            break;
        }
    }
    if (!msg) {
        msg = l2_ks_available()
            ? str_printf("asm word '%s' could not be run at compile time: its body could not be JIT-compiled", word->name)
            : str_printf("asm word '%s' cannot run at compile time: the Keystone assembler is not available "
                         "(set L2_KEYSTONE_PATH)", word->name);
    }
    ct_trace_error(vm, msg);
    free(msg);
}

static bool ct_try_asm_io(CompileTimeVM *vm, Word *word, AsmDefinition *asm_def) {
    if (strcmp(word->name, "puti") == 0) {
        int64_t v = ct_pop_int(vm);
        fprintf(stdout, "%lld", (long long)v);
        fflush(stdout);
        return true;
    }
    if (strcmp(word->name, "putu") == 0) {
        int64_t v = ct_pop_int(vm);
        fprintf(stdout, "%llu", (unsigned long long)v);
        fflush(stdout);
        return true;
    }
    if (strcmp(word->name, "print") == 0) {
        CtValue v = ct_pop(vm);
        if (v.kind == CT_STR) {
            fputs(v.as.str ? v.as.str : "", stdout);
        } else if (v.kind == CT_TOKEN) {
            fputs(v.as.token.lexeme ? v.as.token.lexeme : "", stdout);
        } else if (v.kind == CT_INT) {
            fprintf(stdout, "%lld", (long long)v.as.i64);
        } else {
            char *txt = ct_string_from_value(v);
            fputs(txt, stdout);
            free(txt);
        }
        fputc('\n', stdout);
        fflush(stdout);
        return true;
    }
    if (asm_def && asm_def->effect_string_io) {
        CtValue v = ct_pop(vm);
        if (v.kind == CT_STR) {
            FILE *out = stdout;
            if (strcmp(word->name, "ewrite_buf") == 0) {
                out = stderr;
            }
            fputs(v.as.str ? v.as.str : "", out);
            fflush(out);
        } else if (v.kind == CT_TOKEN) {
            FILE *out = stdout;
            if (strcmp(word->name, "ewrite_buf") == 0) {
                out = stderr;
            }
            fputs(v.as.token.lexeme ? v.as.token.lexeme : "", out);
            fflush(out);
        } else {
            /* A string as runtime cells: address below, length on top. */
            CtValue addr = ct_pop(vm);
            if (v.kind == CT_INT && addr.kind == CT_INT && addr.as.i64 && v.as.i64 > 0) {
                FILE *out = strcmp(word->name, "ewrite_buf") == 0 ? stderr : stdout;
                fwrite((const void *)(intptr_t)addr.as.i64, 1, (size_t)v.as.i64, out);
                fflush(out);
            }
        }
        return true;
    }
    if (strcmp(word->name, "putc") == 0) {
        CtValue v = ct_pop(vm);
        int ch = 0;
        if (v.kind == CT_INT) {
            ch = (int)v.as.i64;
        } else if (v.kind == CT_STR && v.as.str && v.as.str[0]) {
            ch = (unsigned char)v.as.str[0];
        }
        fputc(ch, stdout);
        fflush(stdout);
        return true;
    }
    return false;
}

static CtValue ct_eval_quotation(CompileTimeVM *vm, QuoteTemplate *tpl);
static bool ct_lookup_binding(CompileTimeVM *vm, const char *name, CtValue *out);

/* ---- Calling the host program's native words from eval ----------------
 * A program that uses eval gets `l2_word_table` from the compiler: a count,
 * then (name pointer, name bytes, code address) records of its emitted
 * words.  When eval'd code calls one of the host's own words, eval runs the
 * word's machine code in place (L2 calling convention: r12 data stack, r13
 * return stack) instead of interpreting a copy of its source. */
#if defined(__GNUC__)
extern const unsigned long long l2_word_table[] __attribute__((weak));
#else
extern const unsigned long long l2_word_table[];
#endif

static void *l2_native_word_address(const char *name) {
    if (&l2_word_table == NULL || l2_word_table == NULL || !name) {
        return NULL;
    }
    size_t name_len = strlen(name);
    unsigned long long count = l2_word_table[0];
    const unsigned long long *record = l2_word_table + 1;
    for (unsigned long long i = 0; i < count; i++, record += 3) {
        if ((size_t)record[1] == name_len && memcmp((const char *)(uintptr_t)record[0], name, name_len) == 0) {
            return (void *)(uintptr_t)record[2];
        }
    }
    return NULL;
}

/* Call native L2 code: r12 and r13 are set to the given stacks, every
 * callee-saved register is preserved (L2 code uses rbx, rbp and r12-r15
 * freely), and the call is made with a 16-byte aligned stack outside any
 * red zone.  Returns the final r12. */
#if defined(__x86_64__)
uint64_t l2_native_call(void *fn, uint64_t r12_in, uint64_t r13_in);
__asm__(
    ".text\n"
    ".globl l2_native_call\n"
    ".hidden l2_native_call\n"
    ".type l2_native_call, @function\n"
    "l2_native_call:\n"
    "    pushq %rbp\n"
    "    movq %rsp, %rbp\n"
    "    pushq %rbx\n"
    "    pushq %r12\n"
    "    pushq %r13\n"
    "    pushq %r14\n"
    "    pushq %r15\n"
    "    subq $8, %rsp\n"
    "    movq %rsi, %r12\n"
    "    movq %rdx, %r13\n"
    "    callq *%rdi\n"
    "    movq %r12, %rax\n"
    "    leaq -40(%rbp), %rsp\n"
    "    popq %r15\n"
    "    popq %r14\n"
    "    popq %r13\n"
    "    popq %r12\n"
    "    popq %rbx\n"
    "    popq %rbp\n"
    "    ret\n"
    ".size l2_native_call, .-l2_native_call\n"
);
#define L2_HAVE_NATIVE_CALL 1
#endif

#define L2_NATIVE_DSTACK_CELLS (64 * 1024)
#define L2_NATIVE_RSTACK_CELLS (16 * 1024)

/* Run `word` from the host program natively when it is the host's own
 * definition (not one eval'd code defined or replaced) and a native
 * address exists.  Integers move as one cell and strings as (pointer,
 * length), as at runtime; any other value kind on the stack keeps the
 * word in the compile-time VM.  Returns false when the word did not run. */
/* A process that runs eval without a native word table (the compiler
 * running `main` at compile time) can supply this hook instead: it runs the
 * host word `name` on the data stack cells [sp, top), with room down to
 * `top - capacity` cells, and returns the new stack pointer, or 0 when it has
 * no such word. */
typedef uint64_t (*L2HostWordCaller)(const char *name, uint64_t sp, uint64_t top, uint64_t capacity);
static L2HostWordCaller g_l2_host_word_caller = NULL;

void l2_set_host_word_caller(L2HostWordCaller caller) {
    g_l2_host_word_caller = caller;
}

static bool ct_word_call_native(CompileTimeVM *vm, Word *word) {
#if defined(L2_HAVE_NATIVE_CALL)
    if (word->macro_body || word->macro_expansion || word->immediate || word->compile_only ||
        word->is_extern || word->ct_intrinsic || word->ct_definition || word->asm_def || word->ct_asm_def) {
        return false;
    }
    bool host_word = word->definition == NULL ||
                     (word->host_seeded && word->definition == word->host_definition);
    if (!host_word) {
        return false;
    }
    void *fn = l2_native_word_address(word->name);
    if (!fn && !g_l2_host_word_caller) {
        return false;
    }
    size_t cells = 0;
    for (size_t i = 0; i < vm->stack.len; i++) {
        CtValueKind kind = vm->stack.data[i].kind;
        if (kind == CT_INT || kind == CT_NIL) {
            cells += 1;
        } else if (kind == CT_STR || kind == CT_TOKEN) {
            cells += 2;
        } else {
            return false;
        }
    }
    if (cells >= L2_NATIVE_DSTACK_CELLS / 2) {
        return false;
    }
    uint64_t *dstack = (uint64_t *)xmalloc(L2_NATIVE_DSTACK_CELLS * sizeof(uint64_t));
    uint64_t *rstack = (uint64_t *)xmalloc(L2_NATIVE_RSTACK_CELLS * sizeof(uint64_t));
    uint64_t *top = dstack + L2_NATIVE_DSTACK_CELLS;
    /* Bottom value first, so the top of the stack ends up at the lowest address. */
    uint64_t *sp = top;
    size_t *value_cell = (size_t *)xmalloc((vm->stack.len + 1) * sizeof(size_t));
    for (size_t i = 0; i < vm->stack.len; i++) {
        uint64_t pair[2];
        size_t count = 0;
        CtValue *value = &vm->stack.data[i];
        if (value->kind == CT_INT) {
            pair[0] = (uint64_t)value->as.i64;
            count = 1;
        } else if (value->kind == CT_NIL) {
            pair[0] = 0;
            count = 1;
        } else {
            const char *text = value->kind == CT_STR ? value->as.str : value->as.token.lexeme;
            text = text ? text : "";
            pair[0] = (uint64_t)(uintptr_t)text;
            pair[1] = (uint64_t)strlen(text);
            count = 2;
        }
        value_cell[i] = (size_t)(top - sp);
        for (size_t c = 0; c < count; c++) {
            *--sp = pair[c];
        }
    }
    value_cell[vm->stack.len] = (size_t)(top - sp);
    uint64_t *snapshot = (uint64_t *)xmalloc((cells + 1) * sizeof(uint64_t));
    memcpy(snapshot, sp, cells * sizeof(uint64_t));

    uint64_t *new_sp;
    if (fn) {
        new_sp = (uint64_t *)(uintptr_t)l2_native_call(
            fn, (uint64_t)(uintptr_t)sp, (uint64_t)(uintptr_t)(rstack + L2_NATIVE_RSTACK_CELLS));
    } else {
        new_sp = (uint64_t *)(uintptr_t)g_l2_host_word_caller(
            word->name, (uint64_t)(uintptr_t)sp, (uint64_t)(uintptr_t)top, (uint64_t)L2_NATIVE_DSTACK_CELLS);
        if (!new_sp) {
            free(snapshot);
            free(value_cell);
            free(rstack);
            free(dstack);
            return false;
        }
    }
    if (new_sp > top || new_sp < dstack) {
        fprintf(stderr, "[error] native word '%s' left an invalid data stack pointer\n", word->name);
        exit(1);
    }
    size_t new_cells = (size_t)(top - new_sp);
    /* Values at the bottom that the word did not touch keep their kind (a
     * string stays a string); everything from the first changed cell up is
     * read back as integers. */
    size_t keep = 0;
    while (keep < vm->stack.len && value_cell[keep + 1] <= new_cells) {
        size_t lo = value_cell[keep];
        size_t hi = value_cell[keep + 1];
        bool same = true;
        for (size_t c = lo; c < hi; c++) {
            /* cell index c counts from the bottom: address top - 1 - c */
            if (top[-1 - (ptrdiff_t)c] != snapshot[cells - 1 - c]) {
                same = false;
                break;
            }
        }
        if (!same) {
            break;
        }
        keep++;
    }
    vm->stack.len = keep;
    for (size_t c = value_cell[keep]; c < new_cells; c++) {
        ct_stack_push(&vm->stack, ct_make_int((int64_t)top[-1 - (ptrdiff_t)c]));
    }
    free(snapshot);
    free(value_cell);
    free(rstack);
    free(dstack);
    return true;
#else
    (void)vm;
    (void)word;
    return false;
#endif
}

/* Word pointers (`&name`) made at compile time: the value is the Word's
 * address, recorded here so `call`/`jmp` can tell it from a native address. */
static Word **g_ct_word_ptrs;
static size_t g_ct_word_ptr_len;
static size_t g_ct_word_ptr_cap;

static int64_t ct_word_ptr_handle(Word *word) {
    for (size_t i = 0; i < g_ct_word_ptr_len; i++) {
        if (g_ct_word_ptrs[i] == word) {
            return (int64_t)(uintptr_t)word;
        }
    }
    if (g_ct_word_ptr_len == g_ct_word_ptr_cap) {
        g_ct_word_ptr_cap = g_ct_word_ptr_cap ? g_ct_word_ptr_cap * 2 : 16;
        g_ct_word_ptrs = (Word **)xrealloc(g_ct_word_ptrs, g_ct_word_ptr_cap * sizeof(Word *));
    }
    g_ct_word_ptrs[g_ct_word_ptr_len++] = word;
    return (int64_t)(uintptr_t)word;
}

static Word *ct_word_ptr_target(int64_t value) {
    for (size_t i = 0; i < g_ct_word_ptr_len; i++) {
        if ((int64_t)(uintptr_t)g_ct_word_ptrs[i] == value) {
            return g_ct_word_ptrs[i];
        }
    }
    return NULL;
}

static void ct_execute_nodes_body(CompileTimeVM *vm, OpVec *nodes);
static const char *ct_match_select(CompileTimeVM *vm, MatchSpec *spec);
static void ct_match_leave(CompileTimeVM *vm);

/* Runs a node list; loops it leaves early (ret, exit) do not leak their
 * state into the caller's loops. */
static void ct_execute_nodes(CompileTimeVM *vm, OpVec *nodes) {
    size_t loops = vm->loop_remaining.len;
    ct_execute_nodes_body(vm, nodes);
    /* A loop left by `ret`: its counter goes when it is still on top of the
     * return stack; a word that dropped it first (`rdrop ret`) keeps the
     * rest. */
    for (size_t k = vm->loop_rdepth.len; k > loops; k--) {
        if (vm->rstack.len == (size_t)vm->loop_rdepth.data[k - 1] + 1) vm->rstack.len--;
    }
    vm->loop_remaining.len = loops;
    vm->loop_rdepth.len = loops;
    vm->loop_begin.len = loops;
    vm->loop_initial.len = loops;
}

static void ct_intrinsic_emit(CompileTimeVM *vm);

static void ct_execute_nodes_body(CompileTimeVM *vm, OpVec *nodes) {
    StrMap labels;
    strmap_init(&labels);
    for (size_t i = 0; i < nodes->len; i++) {
        Op *node = &nodes->data[i];
        if (node->kind == OP_LABEL) {
            /* Positions are stored plus one: 0 would read back as missing. */
            strmap_set(&labels, node->data.label, (void *)(uintptr_t)(i + 1));
        } else if (node->kind == OP_FOR_END && node->data.loop.end) {
            /* A `for` loop's end label is just after its OP_FOR_END (where
             * `break` and an empty loop go). */
            strmap_set(&labels, node->data.loop.end, (void *)(uintptr_t)(i + 2));
        }
    }

    IntVec begin_stack;
    VEC_INIT(&begin_stack);
    IntVec list_depths;
    VEC_INIT(&list_depths);
    size_t ip = 0;
    while (ip < nodes->len) {
        if (vm->exit_requested) {
            return;
        }
        Op node = nodes->data[ip];
        g_ct_op_loc = node.loc;
        if (node.kind == OP_LITERAL) {
            if (node.lit_kind == LIT_INT) {
                ct_stack_push(&vm->stack, ct_make_int(node.data.i64));
            } else if (node.lit_kind == LIT_FLOAT) {
                /* A float is its IEEE-754 bit pattern, as at runtime. */
                int64_t bits;
                memcpy(&bits, &node.data.f64, sizeof(bits));
                ct_stack_push(&vm->stack, ct_make_int(bits));
            } else if (node.lit_kind == LIT_STRING) {
                if (vm->runtime_mode) {
                    char *text = ct_intern_string(node.data.str ? node.data.str : "");
                    ct_stack_push(&vm->stack, ct_make_int((int64_t)(intptr_t)text));
                    ct_stack_push(&vm->stack, ct_make_int((int64_t)strlen(text)));
                } else {
                    ct_stack_push(&vm->stack, ct_make_str(node.data.str));
                }
            }
            ip++;
            continue;
        }
        if (node.kind == OP_WORD) {
            const char *name = node.data.word;
            if (vm->runtime_mode && name[0] == 'g' && strcmp(name, "get_addr") == 0) {
                /* The address of the next instruction: its index here, which
                 * `jmp` in the same word goes back to. */
                ct_stack_push(&vm->stack, ct_make_int((int64_t)ip + 1));
                ip++;
                continue;
            }
            if (vm->runtime_mode && name[0] == 'j' && strcmp(name, "jmp") == 0 && vm->stack.len > 0 &&
                vm->stack.data[vm->stack.len - 1].kind == CT_INT) {
                int64_t target = vm->stack.data[vm->stack.len - 1].as.i64;
                if (!ct_word_ptr_target(target) && target >= 0 && (size_t)target <= nodes->len) {
                    vm->stack.len--;
                    ip = (size_t)target;
                    continue;
                }
            }
            if (!vm->runtime_mode && name[0] == 'e' && strcmp(name, "emit") == 0) {
                /* At compile time `emit` is always the built-in splice, so a
                 * user's `emit` never changes a macro. */
                ct_intrinsic_emit(vm);
                ip++;
                continue;
            }
            if (strcmp(name, "begin") == 0) {
                VEC_PUSH(&begin_stack, (int)ip);
                ip++;
                continue;
            }
            if (strcmp(name, "again") == 0) {
                if (!begin_stack.len) {
                    fprintf(stderr, "[error] 'again' without matching 'begin'\n");
                    exit(1);
                }
                ip = (size_t)begin_stack.data[begin_stack.len - 1] + 1;
                continue;
            }
            if (strcmp(name, "continue") == 0) {
                if (!begin_stack.len) {
                    fprintf(stderr, "[error] 'continue' outside begin/again loop\n");
                    exit(1);
                }
                ip = (size_t)begin_stack.data[begin_stack.len - 1] + 1;
                continue;
            }
            if (strcmp(name, "exit") == 0) {
                /* In a running program (eval's runtime mode) `exit` ends it:
                 * every running word returns, and the exit code stays on top
                 * of the stack as the eval's result.  In compile-time code it
                 * returns from the current word. */
                if (vm->runtime_mode) {
                    vm->exit_requested = true;
                }
                return;
            }
            Word *word = dictionary_lookup(vm->dictionary, name);
            if (!word) {
                fprintf(stderr, "[error] unknown word '%s' during compile-time execution\n", name);
                exit(1);
            }
            ct_word_call(vm, word);
            ip++;
            continue;
        }
        if (node.kind == OP_WORD_PTR) {
            Word *target = dictionary_lookup(vm->dictionary, node.data.word);
            if (!target) {
                fprintf(stderr, "[error] unknown word '%s' referenced by pointer during compile-time execution\n",
                        node.data.word);
                exit(1);
            }
            ct_stack_push(&vm->stack, ct_make_int(ct_word_ptr_handle(target)));
            ip++;
            continue;
        }
        if (node.kind == OP_SYNTAX) {
            ct_stack_push(&vm->stack, ct_eval_quotation(vm, (QuoteTemplate *)node.data.ptr));
            ip++;
            continue;
        }
        if (node.kind == OP_BINDING) {
            CtValue value;
            if (!ct_lookup_binding(vm, node.data.word, &value)) {
                char msg[256];
                snprintf(msg, sizeof(msg), "unbound '$%s'", node.data.word);
                ct_trace_error(vm, msg);
            }
            ct_stack_push(&vm->stack, value);
            ip++;
            continue;
        }
        if (node.kind == OP_BRANCH_ZERO) {
            CtValue v = ct_pop(vm);
            bool flag = false;
            if (v.kind == CT_INT) {
                flag = v.as.i64 != 0;
            }
            if (!flag) {
                void *target = strmap_get(&labels, node.data.label);
                if (!target) {
                    fprintf(stderr, "[error] unknown label '%s' during compile-time execution\n", node.data.label);
                    exit(1);
                }
                ip = (size_t)(uintptr_t)target - 1;
            } else {
                ip++;
            }
            continue;
        }
        if (node.kind == OP_MATCH_SELECT) {
            const char *label = ct_match_select(vm, (MatchSpec *)node.data.ptr);
            void *target = strmap_get(&labels, label);
            if (!target) {
                fprintf(stderr, "[error] unknown match clause label '%s'\n", label);
                exit(1);
            }
            ip = (size_t)(uintptr_t)target - 1;
            continue;
        }
        if (node.kind == OP_MATCH_LEAVE) {
            ct_match_leave(vm);
            ip++;
            continue;
        }
        if (node.kind == OP_JUMP) {
            void *target = strmap_get(&labels, node.data.label);
            if (!target) {
                fprintf(stderr, "[error] unknown label '%s' during compile-time execution\n", node.data.label);
                exit(1);
            }
            ip = (size_t)(uintptr_t)target - 1;
            continue;
        }
        if (node.kind == OP_FOR_BEGIN) {
            int64_t count = ct_pop_int(vm);
            if (count <= 0) {
                /* No iterations: skip the body. */
                void *target = node.data.loop.end ? strmap_get(&labels, node.data.loop.end) : NULL;
                ip = target ? (size_t)(uintptr_t)target - 1 : ip + 1;
                continue;
            }
            /* The counter is on the return stack, as in a compiled program
             * (`r@` in the body reads it). */
            VEC_PUSH(&vm->loop_rdepth, (int)vm->rstack.len);
            ct_stack_push(&vm->rstack, ct_make_int(count));
            VEC_PUSH(&vm->loop_remaining, (int)count);
            VEC_PUSH(&vm->loop_begin, (int)ip);
            VEC_PUSH(&vm->loop_initial, (int)count);
            ip++;
            continue;
        }
        if (node.kind == OP_LIST_BEGIN) {
            VEC_PUSH(&list_depths, (int)vm->stack.len);
            ip++;
            continue;
        }
        if (node.kind == OP_LIST_END) {
            if (!list_depths.len) {
                ct_trace_error(vm, "']' without matching '['");
            }
            size_t depth = (size_t)list_depths.data[--list_depths.len];
            size_t count = vm->stack.len > depth ? vm->stack.len - depth : 0;
            /* Count header then the items, in memory a program can free
             * with arr_free (munmap), as a compiled list literal. */
            size_t bytes = (count + 1) * sizeof(int64_t);
            int64_t *list = (int64_t *)mmap(NULL, bytes, PROT_READ | PROT_WRITE, MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
            if (list == MAP_FAILED) {
                ct_trace_error(vm, "list literal: mmap failed");
            }
            list[0] = (int64_t)count;
            for (size_t k = 0; k < count; k++) {
                CtValue item = vm->stack.data[depth + k];
                if (item.kind != CT_INT) {
                    ct_trace_error(vm, "list literal items must be integers");
                }
                list[1 + k] = item.as.i64;
            }
            vm->stack.len = depth;
            ct_stack_push(&vm->stack, ct_make_int((int64_t)(intptr_t)list));
            ip++;
            continue;
        }
        if (node.kind == OP_BSS_LIST) {
            BssList *bss = (BssList *)node.data.ptr;
            if (!bss->ct_storage) {
                bss->ct_storage = (int64_t *)calloc((size_t)bss->size + 1, sizeof(int64_t));
            }
            bss->ct_storage[0] = bss->size;
            for (size_t k = 0; k < bss->value_count; k++) {
                bss->ct_storage[1 + k] = bss->values[k];
            }
            ct_stack_push(&vm->stack, ct_make_int((int64_t)(intptr_t)bss->ct_storage));
            ip++;
            continue;
        }
        if (node.kind == OP_FOR_DROP) {
            /* `break` out of a `for`: forget its counter. */
            if (vm->loop_remaining.len) {
                vm->loop_remaining.len--;
                vm->loop_begin.len--;
                vm->loop_initial.len--;
                vm->loop_rdepth.len--;
                if (vm->rstack.len) vm->rstack.len--;
            }
            ip++;
            continue;
        }
        if (node.kind == OP_FOR_END) {
            if (!vm->loop_remaining.len) {
                fprintf(stderr, "[error] 'next' without matching 'for'\n");
                exit(1);
            }
            int idx = (int)vm->loop_remaining.len - 1;
            /* Count down the counter on the return stack. */
            int64_t left = 0;
            if (vm->rstack.len && vm->rstack.data[vm->rstack.len - 1].kind == CT_INT) {
                left = --vm->rstack.data[vm->rstack.len - 1].as.i64;
            }
            vm->loop_remaining.data[idx] = (int)left;
            if (left > 0) {
                ip = (size_t)vm->loop_begin.data[idx] + 1;
            } else {
                if (vm->rstack.len) vm->rstack.len--;
                vm->loop_remaining.len--;
                vm->loop_begin.len--;
                vm->loop_initial.len--;
                vm->loop_rdepth.len--;
                ip++;
            }
            continue;
        }
        if (node.kind == OP_RET) {
            return;
        }
        ip++;
    }
}

static void parser_macro_expand_into(Parser *parser, Word *word, TokenVec *out);

/* The hidden words of `with` blocks, on the VM's frame stack. */
static void ct_with_word(CompileTimeVM *vm, Word *word) {
    if (word->with_op == WITH_ENTER) {
        if (vm->with_len == vm->with_cap) {
            vm->with_cap = vm->with_cap ? vm->with_cap * 2 : 16;
            vm->with_frames = (int64_t **)realloc(vm->with_frames, vm->with_cap * sizeof(int64_t *));
            if (!vm->with_frames) {
                fprintf(stderr, "[error] out of memory\n");
                exit(1);
            }
        }
        int64_t *cells = (int64_t *)xmalloc((size_t)(word->with_a > 0 ? word->with_a : 1) * sizeof(int64_t));
        memset(cells, 0, (size_t)(word->with_a > 0 ? word->with_a : 1) * sizeof(int64_t));
        vm->with_frames[vm->with_len++] = cells;
        return;
    }
    if (word->with_op == WITH_LEAVE) {
        if (vm->with_len == 0) {
            ct_trace_error(vm, "`with` frame ended twice");
            return;
        }
        free(vm->with_frames[--vm->with_len]);
        return;
    }
    if ((size_t)word->with_a >= vm->with_len) {
        ct_trace_error(vm, "`with` local used outside its block");
        return;
    }
    int64_t *cells = vm->with_frames[vm->with_len - 1 - (size_t)word->with_a];
    ct_stack_push(&vm->stack, ct_make_int((int64_t)(intptr_t)(cells + word->with_b)));
}

static bool ct_type_is_float(const char *type) {
    return type && (strstr(type, "double") || strstr(type, "float"));
}

/* An `extern` C function called from the VM: found in the process with
 * dlsym and called with up to six integer or pointer arguments (a string is
 * a pointer to its bytes), as a compiled program would. */
static bool l2_vm_stack_eval(CompileTimeVM *vm, const char *name);
static const char *extern_symbol(const char *name);
static char *l2_read_eval_file(const char *path, long *out_len);

static void ct_call_extern(CompileTimeVM *vm, Word *word) {
    /* eval and eval_env take the caller's data stack (r12): the VM runs
     * them on its own stack. */
    if (l2_vm_stack_eval(vm, word->name)) return;
    int argc = word->extern_arg_count > 0 ? word->extern_arg_count : word->extern_inputs;
    if (word->extern_variadic) {
        /* The count of extra arguments, on top (not passed to C). */
        int64_t extra = ct_pop_int(vm);
        if (extra < 0) ct_trace_error(vm, "a variadic extern's argument count must not be negative");
        argc += (int)extra;
    }
    bool returns = word->extern_arg_count > 0
        ? !(word->extern_ret_type && strcmp(word->extern_ret_type, "void") == 0)
        : word->extern_outputs > 0;
    if (argc > 6) {
        ct_trace_error(vm, "an extern called at compile time takes at most 6 arguments");
        return;
    }
    if (ct_type_is_float(word->extern_ret_type)) {
        ct_trace_error(vm, "an extern returning a float cannot be called at compile time");
        return;
    }
    for (int i = 0; i < word->extern_arg_count; i++) {
        if (ct_type_is_float(word->extern_arg_types[i])) {
            ct_trace_error(vm, "an extern taking a float cannot be called at compile time");
            return;
        }
    }
    void *fn = dlsym(RTLD_DEFAULT, extern_symbol(word->name));
    if (!fn) {
        char *msg = str_printf("extern '%s' is not a function in this process", word->name);
        ct_trace_error(vm, msg);
        free(msg);
        return;
    }
    int64_t args[6] = {0};
    for (int i = argc - 1; i >= 0; i--) {
        CtValue v = ct_pop(vm);
        if (v.kind == CT_INT) {
            args[i] = v.as.i64;
        } else if (v.kind == CT_STR) {
            args[i] = (int64_t)(intptr_t)ct_intern_string(v.as.str ? v.as.str : "");
        } else if (v.kind == CT_TOKEN) {
            args[i] = (int64_t)(intptr_t)ct_intern_string(v.as.token.lexeme ? v.as.token.lexeme : "");
        } else if (v.kind == CT_NIL) {
            args[i] = 0;
        } else {
            ct_value_type_error(vm, word->name, "an integer or a string", v);
            return;
        }
    }
    /* Called as variadic: al = 0 vector registers, harmless for a
     * fixed-argument function and right for printf and friends. */
    typedef int64_t (*extern_fn)(int64_t, ...);
    int64_t result = ((extern_fn)fn)(args[0], args[1], args[2], args[3], args[4], args[5]);
    if (!returns) {
        return;
    }
    const char *ret = word->extern_ret_type;
    if (ret) {
        /* Narrow return types: only the low bits of rax are set. */
        bool is_unsigned = strstr(ret, "unsigned") || strstr(ret, "uint") || strstr(ret, "size_t") || strstr(ret, "bool");
        if (strstr(ret, "char") || strstr(ret, "int8") || strstr(ret, "bool")) {
            result = is_unsigned ? (int64_t)(uint8_t)result : (int64_t)(int8_t)result;
        } else if (strstr(ret, "short") || strstr(ret, "int16")) {
            result = is_unsigned ? (int64_t)(uint16_t)result : (int64_t)(int16_t)result;
        } else if ((strcmp(ret, "int") == 0 || strstr(ret, "int32") || strcmp(ret, "unsigned") == 0 ||
                    strcmp(ret, "unsigned int") == 0) && !strstr(ret, "*")) {
            result = is_unsigned ? (int64_t)(uint32_t)result : (int64_t)(int32_t)result;
        }
    }
    ct_stack_push(&vm->stack, ct_make_int(result));
}

/* The data stack cells an :asm body certainly uses: the deepest [r12+k]
 * operand of its straight-line start (before a label, jump, call, or an
 * instruction that changes r12 other than add/sub of a constant), with
 * r12's movement followed.  That part always runs, so a smaller stack would
 * be read out of bounds (as the Python compiler checks it). */
static int asm_required_depth(const char *body) {
    int depth = 0;
    long moved = 0;
    const char *p = body ? body : "";
    while (*p) {
        const char *eol = strchr(p, '\n');
        size_t n = eol ? (size_t)(eol - p) : strlen(p);
        char line[512];
        size_t k = 0;
        for (size_t i = 0; i < n && p[i] != ';' && k + 1 < sizeof line; i++) line[k++] = (char)tolower((unsigned char)p[i]);
        line[k] = 0;
        p = eol ? eol + 1 : p + n;
        char *a = line;
        while (*a && isspace((unsigned char)*a)) a++;
        size_t al = strlen(a);
        while (al && isspace((unsigned char)a[al - 1])) a[--al] = 0;
        if (!al) continue;
        size_t ml = strcspn(a, " \t");
        char mnemonic[32];
        snprintf(mnemonic, sizeof mnemonic, "%.*s", (int)(ml < 31 ? ml : 31), a);
        static const char *const stops[] = {"call", "ret", "loop", "loope", "loopne", "syscall", "int", "ud2", "hlt",
                                            NULL};
        bool stop = a[al - 1] == ':' || mnemonic[strlen(mnemonic) - 1] == ':' || mnemonic[0] == 'j';
        for (size_t i = 0; stops[i] && !stop; i++) stop = strcmp(mnemonic, stops[i]) == 0;
        if (stop) break;
        bool plain_operand = false, indexed = false;
        for (const char *b = strchr(a, '['); b; b = strchr(b + 1, '[')) {
            const char *close = strchr(b, ']');
            if (!close) break;
            const char *q = b + 1;
            while (isspace((unsigned char)*q)) q++;
            bool r12_word = false;
            for (const char *r = b; r + 3 <= close; r++) {
                if (strncmp(r, "r12", 3) == 0 && !(isalnum((unsigned char)r[-1]) || r[-1] == '_')
                    && !(isalnum((unsigned char)r[3]) || r[3] == '_')) r12_word = true;
            }
            if (strncmp(q, "r12", 3) == 0) {
                const char *t = q + 3;
                while (isspace((unsigned char)*t)) t++;
                long offset = 0;
                bool ok = true;
                if (*t == '+' || *t == '-') {
                    int sign = *t == '-' ? -1 : 1;
                    t++;
                    while (isspace((unsigned char)*t)) t++;
                    char *e;
                    if (!isdigit((unsigned char)*t)) ok = false;
                    else {
                        offset = sign * strtol(t, &e, 0);
                        t = e;
                        while (isspace((unsigned char)*t)) t++;
                    }
                }
                if (ok && t == close) {
                    plain_operand = true;
                    long position = moved + offset;
                    if (position >= 0 && position / 8 + 1 > depth) depth = (int)(position / 8 + 1);
                    continue;
                }
            }
            if (r12_word) indexed = true;
        }
        if (indexed && !plain_operand) break;   /* an indexed r12 operand: not followed */
        if ((strcmp(mnemonic, "add") == 0 || strcmp(mnemonic, "sub") == 0)) {
            const char *t = a + ml;
            while (isspace((unsigned char)*t)) t++;
            if (strncmp(t, "r12", 3) == 0) {
                t += 3;
                while (isspace((unsigned char)*t)) t++;
                if (*t == ',') {
                    t++;
                    while (isspace((unsigned char)*t)) t++;
                    char *e;
                    long amount = strtol(t, &e, 0);
                    if (e != t && *e == 0) {
                        moved += mnemonic[0] == 'a' ? amount : -amount;
                        continue;
                    }
                }
            }
        }
        const char *ops = a + ml;
        while (isspace((unsigned char)*ops)) ops++;
        size_t ol = strcspn(ops, ",");
        while (ol && isspace((unsigned char)ops[ol - 1])) ol--;
        bool r12_dest = (ol == 3 || (ol == 4 && strchr("dwb", ops[3]))) && strncmp(ops, "r12", 3) == 0;
        bool r12_any = strstr(a, "r12") != NULL;
        if (r12_dest || ((strcmp(mnemonic, "xchg") == 0 || strcmp(mnemonic, "push") == 0
                          || strcmp(mnemonic, "pop") == 0) && r12_any)) break;
    }
    return depth;
}

static bool builtin_effect_lookup(const char *name, int *in, int *out);

static void ct_word_call(CompileTimeVM *vm, Word *word) {
    /* A stack built-in given fewer values than it takes (as the Python
     * compiler checks them). */
    int need_in, need_out;
    if (!vm->runtime_mode && vm->stack.len < 3 && !word->definition
        && builtin_effect_lookup(word->name, &need_in, &need_out)
        && vm->stack.len < (size_t)need_in) {
        VEC_PUSH(&vm->call_stack, str_dup(word->name));
        char *msg = str_printf("stack underflow in '%s': needs %d value(s), has %zu", word->name, need_in,
                               vm->stack.len);
        ct_trace_error(vm, msg);
    }
    /* An :asm word given fewer cells than it reads (a string counts two);
     * compile-time code only, as in the Python compiler. */
    if (!vm->runtime_mode && word->asm_def && !word->definition && word->asm_def->body) {
        if (!word->asm_def->ct_required_depth) {
            word->asm_def->ct_required_depth = asm_required_depth(word->asm_def->body) + 1;
        }
        int needed = word->asm_def->ct_required_depth - 1;
        if (needed && vm->stack.len < (size_t)needed) {
            size_t available = vm->stack.len;
            for (size_t i = 0; i < vm->stack.len; i++) available += vm->stack.data[i].kind == CT_STR;
            if (available < (size_t)needed) {
                VEC_PUSH(&vm->call_stack, str_dup(word->name));
                char *msg = str_printf("stack underflow in '%s': needs %d value(s), has %zu", word->name, needed,
                                       vm->stack.len);
                ct_trace_error(vm, msg);
            }
        }
    }
    char first = word->name[0];
    if ((first == 'c' || first == 'j' || first == 'e')
        && (strcmp(word->name, "call") == 0 || strcmp(word->name, "jmp") == 0
            || strcmp(word->name, "exec_word_ptr") == 0) && vm->stack.len > 0) {
        /* `&name call` (or exec_word_ptr): a word pointer made at compile
         * time names a Word, not native code, so the call runs that word
         * here. */
        CtValue top = vm->stack.data[vm->stack.len - 1];
        Word *target = top.kind == CT_INT ? ct_word_ptr_target(top.as.i64) : NULL;
        if (target) {
            vm->stack.len--;
            ct_word_call(vm, target);
            return;
        }
    }
    if (word->with_op != WITH_NONE) {
        ct_with_word(vm, word);
        return;
    }
    if (ct_word_call_native(vm, word)) {
        return;
    }
    if (word->macro_body || word->macro_expansion) {
        /* A macro called from compile-time code reads its arguments from the
         * input and adds its output to the running macro's output (or, from
         * other code, to the input read next). */
        TokenVec local;
        VEC_INIT(&local);
        parser_macro_expand_into(vm->parser, word, vm->emit_out ? vm->emit_out : &local);
        if (!vm->emit_out) parser_inject_tokens(vm->parser, &local);
        return;
    }
    VEC_PUSH(&vm->call_stack, str_dup(word->name));
    if (word->runtime_only) {
        fprintf(stderr, "[error] word '%s' is runtime-only and cannot be executed at compile time\n", word->name);
        exit(1);
    }
    if (vm->runtime_mode && word->ct_only && word->ct_intrinsic && !word->definition && !word->asm_def
        && !word->host_seeded) {
        /* A compile-time-only built-in: a running program cannot call it
         * (a compiled one could not contain it). */
        fprintf(stderr, "[error] word '%s' is compile-time only and cannot be used at runtime\n", word->name);
        exit(1);
    }
    if (word->compile_time_override) {
        if (word->ct_definition) {
            ct_execute_nodes(vm, &word->ct_definition->body);
            vm->call_stack.len--;
            return;
        }
        if (word->definition) {
            ct_execute_nodes(vm, &word->definition->body);
            vm->call_stack.len--;
            return;
        }
        if (word->ct_intrinsic) {
            word->ct_intrinsic(vm);
            vm->call_stack.len--;
            return;
        }
        if (word->ct_asm_def) {
            if (ct_try_asm_io(vm, word, word->ct_asm_def)) {
                vm->call_stack.len--;
                return;
            }
            if (ct_try_asm_jit(vm, word, word->ct_asm_def)) {
                vm->call_stack.len--;
                return;
            }
            ct_asm_unrunnable(vm, word);
            vm->call_stack.len--;
            return;
        }
    }
    bool prefer_def = (word->definition && (word->immediate || word->compile_only));
    if (!prefer_def && word->ct_intrinsic) {
        word->ct_intrinsic(vm);
        vm->call_stack.len--;
        return;
    }
    Definition *def = word->definition;
    if (word->compile_only && word->ct_definition) {
        def = word->ct_definition;
    }
    if (!def) {
        if (word->ct_intrinsic) {
            word->ct_intrinsic(vm);
            vm->call_stack.len--;
            return;
        }
        if (word->asm_def || word->ct_asm_def) {
            AsmDefinition *asm_def = word->ct_asm_def ? word->ct_asm_def : word->asm_def;
            if (ct_try_asm_io(vm, word, asm_def)) {
                vm->call_stack.len--;
                return;
            }
            if (ct_try_asm_jit(vm, word, asm_def)) {
                vm->call_stack.len--;
                return;
            }
            ct_asm_unrunnable(vm, word);
            vm->call_stack.len--;
            return;
        }
        if (word->is_extern) {
            ct_call_extern(vm, word);
            vm->call_stack.len--;
            return;
        }
        char *message;
        if (g_l2_eval_depth > 0 && !word->host_seeded) {
            message = str_printf(
                    "[error] eval: unknown word '%s'\n"
                    "[error] if it is one of the program's own words, build the program with "
                    "--source-embed (eval reads its source) or with --word-table plus --no-dce or "
                    "`preserve word` (eval calls its native code)\n",
                    word->name);
        } else {
            message = str_printf("[error] word '%s' has no compile-time definition\n", word->name);
        }
        /* In a running program the word may still be supplied by a
         * compiler.error handler (the emit stage); at compile time the
         * parser's recovery handles it. */
        if (vm->runtime_mode && recovery_retry_inline(vm, message)) {
            free(message);
            vm->call_stack.len--;
            Word *now = dictionary_lookup(vm->dictionary, word->name);
            ct_word_call(vm, now ? now : word);
            recovery_inline_succeeded(vm);
            return;
        }
        if (!vm->runtime_mode) fputs(message, stderr);
        free(message);
        exit(1);
    }
    ct_execute_nodes(vm, &def->body);
    vm->call_stack.len--;
}

static bool ct_truthy(CtValue v) {
    if (v.kind == CT_NIL) {
        return false;
    }
    if (v.kind == CT_INT) {
        return v.as.i64 != 0;
    }
    if (v.kind == CT_STR) {
        return v.as.str && v.as.str[0] != '\0';
    }
    return true;
}

static char *ct_string_from_value(CtValue v) {
    if (v.kind == CT_TOKEN) {
        return str_dup(v.as.token.lexeme);
    }
    if (v.kind == CT_STR) {
        return str_dup(v.as.str);
    }
    if (v.kind == CT_INT) {
        return str_printf("%lld", (long long)v.as.i64);
    }
    return str_dup("");
}

static void ct_intrinsic_dup(CompileTimeVM *vm) {
    CtValue v = ct_stack_peek(&vm->stack);
    ct_stack_push(&vm->stack, v);
}

static void ct_intrinsic_drop(CompileTimeVM *vm) {
    ct_pop(vm);
}

static void ct_intrinsic_swap(CompileTimeVM *vm) {
    CtValue a = ct_pop(vm);
    CtValue b = ct_pop(vm);
    ct_stack_push(&vm->stack, a);
    ct_stack_push(&vm->stack, b);
}

static void ct_intrinsic_over(CompileTimeVM *vm) {
    if (vm->stack.len < 2) {
        fprintf(stderr, "[error] over expects at least 2 items\n");
        exit(1);
    }
    CtValue v = vm->stack.data[vm->stack.len - 2];
    ct_stack_push(&vm->stack, v);
}

static void ct_intrinsic_rot(CompileTimeVM *vm) {
    if (vm->stack.len < 3) {
        fprintf(stderr, "[error] rot expects at least 3 items\n");
        exit(1);
    }
    CtValue a = vm->stack.data[vm->stack.len - 3];
    CtValue b = vm->stack.data[vm->stack.len - 2];
    CtValue c = vm->stack.data[vm->stack.len - 1];
    vm->stack.data[vm->stack.len - 3] = b;
    vm->stack.data[vm->stack.len - 2] = c;
    vm->stack.data[vm->stack.len - 1] = a;
}

static void ct_intrinsic_pick(CompileTimeVM *vm) {
    int64_t idx = ct_pop_int(vm);
    if (idx < 0 || (size_t)(idx + 1) > vm->stack.len) {
        fprintf(stderr, "[error] pick index out of range\n");
        exit(1);
    }
    CtValue v = vm->stack.data[vm->stack.len - 1 - (size_t)idx];
    ct_stack_push(&vm->stack, v);
}

static void ct_intrinsic_rpick(CompileTimeVM *vm) {
    int64_t idx = ct_pop_int(vm);
    if (idx < 0 || (size_t)(idx + 1) > vm->rstack.len) {
        fprintf(stderr, "[error] rpick index out of range\n");
        exit(1);
    }
    CtValue v = vm->rstack.data[vm->rstack.len - 1 - (size_t)idx];
    ct_stack_push(&vm->stack, v);
}

static void ct_intrinsic_to_r(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    ct_stack_push(&vm->rstack, v);
}

static void ct_intrinsic_from_r(CompileTimeVM *vm) {
    CtValue v = ct_stack_pop(&vm->rstack);
    ct_stack_push(&vm->stack, v);
}

static void ct_intrinsic_r_fetch(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_stack_peek(&vm->rstack));
}

static void ct_intrinsic_rdrop(CompileTimeVM *vm) {
    ct_stack_pop(&vm->rstack);
}

static void ct_intrinsic_rswap(CompileTimeVM *vm) {
    if (vm->rstack.len < 2) {
        ct_trace_error(vm, "rswap needs two return stack cells");
    }
    CtValue top = vm->rstack.data[vm->rstack.len - 1];
    vm->rstack.data[vm->rstack.len - 1] = vm->rstack.data[vm->rstack.len - 2];
    vm->rstack.data[vm->rstack.len - 2] = top;
}

/* An operand of a native-equivalent word (arithmetic, comparisons): an
 * integer, or a string as its runtime (address, length) cells, as in the
 * Python compiler: the length is the cell on top. */
static int64_t ct_pop_cell(CompileTimeVM *vm) {
    if (vm->stack.len && vm->stack.data[vm->stack.len - 1].kind == CT_STR) {
        CtValue v = ct_stack_pop(&vm->stack);
        char *text = ct_intern_string(v.as.str ? v.as.str : "");
        ct_stack_push(&vm->stack, ct_make_int((int64_t)(intptr_t)text));
        return (int64_t)strlen(text);
    }
    return ct_pop_int(vm);
}

static void ct_intrinsic_add(CompileTimeVM *vm) {
    int64_t b = ct_pop_cell(vm);
    int64_t a = ct_pop_cell(vm);
    ct_stack_push(&vm->stack, ct_make_int(a + b));
}

static void ct_intrinsic_sub(CompileTimeVM *vm) {
    int64_t b = ct_pop_cell(vm);
    int64_t a = ct_pop_cell(vm);
    ct_stack_push(&vm->stack, ct_make_int(a - b));
}

static void ct_intrinsic_mul(CompileTimeVM *vm) {
    int64_t b = ct_pop_cell(vm);
    int64_t a = ct_pop_cell(vm);
    ct_stack_push(&vm->stack, ct_make_int(a * b));
}

static void ct_intrinsic_div(CompileTimeVM *vm) {
    int64_t b = ct_pop_cell(vm);
    int64_t a = ct_pop_cell(vm);
    if (b == 0 || (a == INT64_MIN && b == -1)) {
        ct_trace_error(vm, "integer division overflow or division by zero at compile time");
    }
    ct_stack_push(&vm->stack, ct_make_int(a / b));
}

static void ct_intrinsic_mod(CompileTimeVM *vm) {
    int64_t b = ct_pop_cell(vm);
    int64_t a = ct_pop_cell(vm);
    if (b == 0 || (a == INT64_MIN && b == -1)) {
        ct_trace_error(vm, "integer division overflow or division by zero at compile time");
    }
    ct_stack_push(&vm->stack, ct_make_int(a % b));
}

static bool ct_values_equal(CtValue a, CtValue b);

static void ct_intrinsic_eq(CompileTimeVM *vm) {
    /* A string is its cells (the length on top), as in the Python compiler. */
    if (vm->stack.len >= 2 && (vm->stack.data[vm->stack.len - 1].kind == CT_STR
                               || vm->stack.data[vm->stack.len - 2].kind == CT_STR)) {
        int64_t cb = ct_pop_cell(vm);
        int64_t ca = ct_pop_cell(vm);
        ct_stack_push(&vm->stack, ct_make_int(ca == cb));
        return;
    }
    CtValue b = ct_pop(vm);
    CtValue a = ct_pop(vm);
    if (a.kind == CT_INT && b.kind == CT_INT) {
        ct_stack_push(&vm->stack, ct_make_int(a.as.i64 == b.as.i64));
        return;
    }
    if (a.kind == CT_HANDLE || b.kind == CT_HANDLE) {
        ct_stack_push(&vm->stack, ct_make_int(ct_values_equal(a, b)));
        return;
    }
    char *sa = ct_string_from_value(a);
    char *sb = ct_string_from_value(b);
    bool eq = strcmp(sa, sb) == 0;
    free(sa);
    free(sb);
    ct_stack_push(&vm->stack, ct_make_int(eq));
}

static void ct_intrinsic_gt(CompileTimeVM *vm) {
    int64_t b = ct_pop_cell(vm);
    int64_t a = ct_pop_cell(vm);
    ct_stack_push(&vm->stack, ct_make_int(a > b));
}

static void ct_intrinsic_lt(CompileTimeVM *vm) {
    int64_t b = ct_pop_cell(vm);
    int64_t a = ct_pop_cell(vm);
    ct_stack_push(&vm->stack, ct_make_int(a < b));
}

static void ct_intrinsic_ge(CompileTimeVM *vm) {
    int64_t b = ct_pop_cell(vm);
    int64_t a = ct_pop_cell(vm);
    ct_stack_push(&vm->stack, ct_make_int(a >= b));
}

static void ct_intrinsic_le(CompileTimeVM *vm) {
    int64_t b = ct_pop_cell(vm);
    int64_t a = ct_pop_cell(vm);
    ct_stack_push(&vm->stack, ct_make_int(a <= b));
}

static void ct_intrinsic_ne(CompileTimeVM *vm) {
    /* A string is its cells (the length on top), as in the Python compiler. */
    if (vm->stack.len >= 2 && (vm->stack.data[vm->stack.len - 1].kind == CT_STR
                               || vm->stack.data[vm->stack.len - 2].kind == CT_STR)) {
        int64_t cb = ct_pop_cell(vm);
        int64_t ca = ct_pop_cell(vm);
        ct_stack_push(&vm->stack, ct_make_int(ca != cb));
        return;
    }
    CtValue b = ct_pop(vm);
    CtValue a = ct_pop(vm);
    if (a.kind == CT_INT && b.kind == CT_INT) {
        ct_stack_push(&vm->stack, ct_make_int(a.as.i64 != b.as.i64));
        return;
    }
    if (a.kind == CT_HANDLE || b.kind == CT_HANDLE) {
        ct_stack_push(&vm->stack, ct_make_int(!ct_values_equal(a, b)));
        return;
    }
    char *sa = ct_string_from_value(a);
    char *sb = ct_string_from_value(b);
    bool ne = strcmp(sa, sb) != 0;
    free(sa);
    free(sb);
    ct_stack_push(&vm->stack, ct_make_int(ne));
}

static void ct_intrinsic_not(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    ct_stack_push(&vm->stack, ct_make_int(!ct_truthy(v)));
}

/* ---------------------------------------------------------------------------
 * CT data and value words (nil, lists, maps, strings) for the C compile-time VM.
 * Same names, stack effects, and strict inputs as the Python compiler:
 * reads consume their subject, mutations return the subject first, invalid
 * types/indexes/keys are CT errors raised before any mutation.
 * ------------------------------------------------------------------------- */

static const char *ct_kind_name(CtValueKind kind) {
    switch (kind) {
        case CT_NIL: return "nil";
        case CT_INT: return "integer";
        case CT_STR: return "string";
        case CT_TOKEN: return "token";
        case CT_LIST: return "list";
        case CT_MAP: return "map";
        case CT_SYNTAX: return "syntax";
        case CT_HANDLE: return "handle";
    }
    return "unknown";
}

static CtValue ct_make_handle(int type, int64_t id) {
    CtValue v;
    memset(&v, 0, sizeof v);
    v.kind = CT_HANDLE;
    v.sub = type;
    v.as.i64 = id;
    return v;
}

static void ct_value_type_error(CompileTimeVM *vm, const char *word, const char *expected, CtValue got) {
    char *msg = str_printf("%s expects %s, got %s", word, expected, ct_kind_name(got.kind));
    ct_trace_error(vm, msg);
    free(msg);
}

/* Strict string pop: tokens and integers are not coerced. */
static char *ct_strict_pop_string(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_STR) {
        ct_value_type_error(vm, word, "a string", v);
    }
    return str_dup(v.as.str ? v.as.str : "");
}

static int64_t ct_strict_pop_index(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_INT) {
        ct_value_type_error(vm, word, "an integer index", v);
    }
    return v.as.i64;
}

static CtList *ct_strict_pop_list(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_LIST) {
        ct_value_type_error(vm, word, "a list", v);
    }
    return v.as.list;
}

static CtMap *ct_strict_pop_map(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_MAP) {
        ct_value_type_error(vm, word, "a map", v);
    }
    return v.as.map;
}

static void ct_check_map_key(CompileTimeVM *vm, const char *word, CtValue key) {
    if (key.kind == CT_STR || key.kind == CT_INT || key.kind == CT_NIL) {
        return;
    }
    char *msg = str_printf("%s: unsupported map key type %s; keys must be strings, integers, booleans, or nil",
                           word, ct_kind_name(key.kind));
    ct_trace_error(vm, msg);
    free(msg);
}

/* Normalize a Python-style index for an existing element. */
static size_t ct_checked_index(CompileTimeVM *vm, const char *word, CtList *list, int64_t index) {
    int64_t len = (int64_t)list->items.len;
    if (index < -len || index >= len) {
        char *msg = str_printf("%s: index %lld out of range for list of length %lld",
                               word, (long long)index, (long long)len);
        ct_trace_error(vm, msg);
        free(msg);
    }
    return (size_t)(index < 0 ? index + len : index);
}

/* Decode one UTF-8 code point starting at *p; advances *p.  Invalid bytes
 * decode as themselves so scanning always makes progress. */
static uint32_t utf8_next(const unsigned char **p) {
    const unsigned char *s = *p;
    uint32_t c = s[0];
    int extra = 0;
    if (c >= 0xF0 && c <= 0xF4) { c &= 0x07; extra = 3; }
    else if (c >= 0xE0) { c &= 0x0F; extra = 2; }
    else if (c >= 0xC2 && c < 0xE0) { c &= 0x1F; extra = 1; }
    else { *p = s + 1; return c; }
    for (int i = 1; i <= extra; i++) {
        if ((s[i] & 0xC0) != 0x80) { *p = s + 1; return s[0]; }
        c = (c << 6) | (s[i] & 0x3F);
    }
    *p = s + extra + 1;
    return c;
}

/* The Unicode White_Space property, frozen as part of the L2 spec. */
static bool l2_is_whitespace_cp(uint32_t c) {
    return (c >= 0x09 && c <= 0x0D) || c == 0x20 || c == 0x85 || c == 0xA0 || c == 0x1680 ||
           (c >= 0x2000 && c <= 0x200A) || c == 0x2028 || c == 0x2029 || c == 0x202F ||
           c == 0x205F || c == 0x3000;
}

static size_t utf8_codepoint_count(const char *text) {
    size_t count = 0;
    for (const unsigned char *p = (const unsigned char *)text; *p; p++) {
        if ((*p & 0xC0) != 0x80) {
            count++;
        }
    }
    return count;
}

/* L2 identifier rule: first code point is an ASCII letter, `_`, or any code
 * point >= U+0080; later ones may also be ASCII digits.  In UTF-8 every
 * byte of a non-ASCII code point is >= 0x80, so a byte test is exact. */
static bool l2_is_identifier(const char *text) {
    if (!text || !*text) {
        return false;
    }
    for (const unsigned char *p = (const unsigned char *)text; *p; p++) {
        unsigned char c = *p;
        bool ok = c == '_' || (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c >= 0x80 ||
                  (p != (const unsigned char *)text && c >= '0' && c <= '9');
        if (!ok) {
            return false;
        }
    }
    return true;
}

/* try-string>int parser.  The C VM has 64-bit integers, so values outside
 * that range fail to parse (the Python VM uses arbitrary precision). */
static bool l2_parse_int(const char *text, int64_t *out) {
    const unsigned char *start = (const unsigned char *)text;
    const unsigned char *end = start + strlen(text);
    /* trim leading White_Space */
    while (start < end) {
        const unsigned char *next = start;
        uint32_t c = utf8_next(&next);
        if (!l2_is_whitespace_cp(c)) break;
        start = next;
    }
    /* trim trailing White_Space: scan forward remembering the last non-space end */
    const unsigned char *last_end = start;
    for (const unsigned char *p = start; p < end;) {
        uint32_t c = utf8_next(&p);
        if (!l2_is_whitespace_cp(c)) last_end = p;
    }
    end = last_end;
    if (start >= end) return false;
    bool negative = false;
    if (*start == '+' || *start == '-') {
        negative = *start == '-';
        start++;
    }
    int base = 10;
    if (end - start >= 2 && start[0] == '0') {
        char k = (char)(start[1] | 0x20);
        if (k == 'x') base = 16;
        else if (k == 'b') base = 2;
        else if (k == 'o') base = 8;
        if (base != 10) start += 2;
    }
    if (start >= end) return false;
    unsigned __int128 value = 0;
    bool previous_underscore = true;
    for (const unsigned char *p = start; p < end; p++) {
        unsigned char c = *p;
        if (c == '_') {
            if (previous_underscore) return false;
            previous_underscore = true;
            continue;
        }
        int digit = -1;
        if (c >= '0' && c <= '9') digit = c - '0';
        else if ((c | 0x20) >= 'a' && (c | 0x20) <= 'f') digit = (c | 0x20) - 'a' + 10;
        if (digit < 0 || digit >= base) return false;
        value = value * (unsigned)base + (unsigned)digit;
        if (value > (unsigned __int128)INT64_MAX + 1) return false;
        previous_underscore = false;
    }
    if (previous_underscore) return false;
    if (!negative && value > (unsigned __int128)INT64_MAX) return false;
    *out = negative ? (int64_t)(-(__int128)value) : (int64_t)value;
    return true;
}

static void ct_intrinsic_nil(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_nil());
}

static void ct_intrinsic_nilp(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    ct_stack_push(&vm->stack, ct_make_int(v.kind == CT_NIL));
}

static void ct_intrinsic_string_equal(CompileTimeVM *vm) {
    char *b = ct_strict_pop_string(vm, "string-equal?");
    char *a = ct_strict_pop_string(vm, "string-equal?");
    bool eq = strcmp(a, b) == 0;
    free(a);
    free(b);
    ct_stack_push(&vm->stack, ct_make_int(eq));
}

static void ct_intrinsic_string_length(CompileTimeVM *vm) {
    char *s = ct_strict_pop_string(vm, "string-length");
    ct_stack_push(&vm->stack, ct_make_int((int64_t)utf8_codepoint_count(s)));
    free(s);
}

static void ct_intrinsic_string_append(CompileTimeVM *vm) {
    char *b = ct_strict_pop_string(vm, "string-append");
    char *a = ct_strict_pop_string(vm, "string-append");
    char *out = str_printf("%s%s", a, b);
    free(a);
    free(b);
    ct_stack_push(&vm->stack, ct_make_str(out));
    free(out);
}

static void ct_intrinsic_try_string_to_int(CompileTimeVM *vm) {
    char *s = ct_strict_pop_string(vm, "try-string>int");
    int64_t out = 0;
    bool ok = l2_parse_int(s, &out);
    ct_stack_push(&vm->stack, ct_make_int(ok ? out : 0));
    ct_stack_push(&vm->stack, ct_make_int(ok ? 1 : 0));
    free(s);
}

static void ct_intrinsic_int_to_string(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_INT) {
        ct_value_type_error(vm, "int>string", "an integer", v);
    }
    char *out = str_printf("%lld", (long long)v.as.i64);
    ct_stack_push(&vm->stack, ct_make_str(out));
    free(out);
}

static void ct_intrinsic_identifierp(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    const char *text = NULL;
    if (v.kind == CT_STR) text = v.as.str;
    else if (v.kind == CT_TOKEN) text = v.as.token.lexeme;
    ct_stack_push(&vm->stack, ct_make_int(text && l2_is_identifier(text)));
}

static void ct_intrinsic_list_new(CompileTimeVM *vm) {
    CtList *list = ct_list_new();
    ct_stack_push(&vm->stack, ct_make_list(list));
}

static void ct_intrinsic_list_append(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    CtList *list = ct_strict_pop_list(vm, "list-append");
    VEC_PUSH(&list->items, v);
    ct_stack_push(&vm->stack, ct_make_list(list));
}

/* list-pop / list-pop-front: list -- list value found? */
static void ct_intrinsic_list_pop(CompileTimeVM *vm) {
    CtList *list = ct_strict_pop_list(vm, "list-pop");
    ct_stack_push(&vm->stack, ct_make_list(list));
    if (!list->items.len) {
        ct_stack_push(&vm->stack, ct_make_nil());
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    CtValue v = VEC_POP(&list->items);
    ct_stack_push(&vm->stack, v);
    ct_stack_push(&vm->stack, ct_make_int(1));
}

static void ct_intrinsic_list_pop_front(CompileTimeVM *vm) {
    CtList *list = ct_strict_pop_list(vm, "list-pop-front");
    ct_stack_push(&vm->stack, ct_make_list(list));
    if (!list->items.len) {
        ct_stack_push(&vm->stack, ct_make_nil());
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    CtValue v = list->items.data[0];
    memmove(&list->items.data[0], &list->items.data[1], (list->items.len - 1) * sizeof(CtValue));
    list->items.len--;
    ct_stack_push(&vm->stack, v);
    ct_stack_push(&vm->stack, ct_make_int(1));
}

static void ct_intrinsic_list_peek_front(CompileTimeVM *vm) {
    CtList *list = ct_strict_pop_list(vm, "list-peek-front");
    if (!list->items.len) {
        ct_trace_error(vm, "list-peek-front: list is empty");
    }
    ct_stack_push(&vm->stack, list->items.data[0]);
}

static void ct_intrinsic_list_push_front(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    CtList *list = ct_strict_pop_list(vm, "list-push-front");
    if (list->items.len + 1 > list->items.cap) {
        size_t new_cap = list->items.cap ? list->items.cap * 2 : 8;
        list->items.data = xrealloc(list->items.data, new_cap * sizeof(CtValue));
        list->items.cap = new_cap;
    }
    memmove(&list->items.data[1], &list->items.data[0], list->items.len * sizeof(CtValue));
    list->items.data[0] = v;
    list->items.len++;
    ct_stack_push(&vm->stack, ct_make_list(list));
}

static void ct_intrinsic_list_length(CompileTimeVM *vm) {
    CtList *list = ct_strict_pop_list(vm, "list-length");
    ct_stack_push(&vm->stack, ct_make_int((int64_t)list->items.len));
}

static void ct_intrinsic_list_empty(CompileTimeVM *vm) {
    CtList *list = ct_strict_pop_list(vm, "list-empty?");
    ct_stack_push(&vm->stack, ct_make_int(list->items.len == 0));
}

static void ct_intrinsic_list_get(CompileTimeVM *vm) {
    int64_t idx = ct_strict_pop_index(vm, "list-get");
    CtList *list = ct_strict_pop_list(vm, "list-get");
    size_t at = ct_checked_index(vm, "list-get", list, idx);
    ct_stack_push(&vm->stack, list->items.data[at]);
}

static void ct_intrinsic_list_set(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    int64_t idx = ct_strict_pop_index(vm, "list-set");
    CtList *list = ct_strict_pop_list(vm, "list-set");
    size_t at = ct_checked_index(vm, "list-set", list, idx);
    list->items.data[at] = v;
    ct_stack_push(&vm->stack, ct_make_list(list));
}

static void ct_intrinsic_list_extend(CompileTimeVM *vm) {
    CtList *source = ct_strict_pop_list(vm, "list-extend");
    CtList *target = ct_strict_pop_list(vm, "list-extend");
    size_t count = source->items.len;  /* snapshot: self-extension appends once */
    for (size_t i = 0; i < count; i++) {
        VEC_PUSH(&target->items, source->items.data[i]);
    }
    ct_stack_push(&vm->stack, ct_make_list(target));
}

static void ct_intrinsic_list_reverse(CompileTimeVM *vm) {
    CtList *list = ct_strict_pop_list(vm, "list-reverse");
    if (list->items.len > 1) {
        size_t i = 0;
        size_t j = list->items.len - 1;
        while (i < j) {
            CtValue tmp = list->items.data[i];
            list->items.data[i] = list->items.data[j];
            list->items.data[j] = tmp;
            i++;
            j--;
        }
    }
    ct_stack_push(&vm->stack, ct_make_list(list));
}

static void ct_intrinsic_list_clear(CompileTimeVM *vm) {
    CtList *list = ct_strict_pop_list(vm, "list-clear");
    list->items.len = 0;
    ct_stack_push(&vm->stack, ct_make_list(list));
}

static void ct_intrinsic_list_last(CompileTimeVM *vm) {
    CtList *list = ct_strict_pop_list(vm, "list-last");
    if (!list->items.len) {
        ct_trace_error(vm, "list-last: list is empty");
    }
    ct_stack_push(&vm->stack, list->items.data[list->items.len - 1]);
}

/* list-clone: list -- new-list (shallow). */
static void ct_intrinsic_list_clone(CompileTimeVM *vm) {
    CtList *list = ct_strict_pop_list(vm, "list-clone");
    CtList *out = ct_list_new();
    for (size_t i = 0; i < list->items.len; i++) {
        VEC_PUSH(&out->items, list->items.data[i]);
    }
    ct_stack_push(&vm->stack, ct_make_list(out));
}

static void ct_intrinsic_map_new(CompileTimeVM *vm) {
    CtMap *map = ct_map_new();
    ct_stack_push(&vm->stack, ct_make_map(map));
}

static void ct_intrinsic_map_set(CompileTimeVM *vm) {
    CtValue val = ct_pop(vm);
    CtValue key = ct_pop(vm);
    CtMap *map = ct_strict_pop_map(vm, "map-set");
    ct_check_map_key(vm, "map-set", key);
    ct_map_put(map, key, val);
    ct_stack_push(&vm->stack, ct_make_map(map));
}

/* map-get: map key -- value found? */
static void ct_intrinsic_map_get(CompileTimeVM *vm) {
    CtValue key = ct_pop(vm);
    CtMap *map = ct_strict_pop_map(vm, "map-get");
    ct_check_map_key(vm, "map-get", key);
    CtValue out = ct_make_nil();
    bool ok = ct_map_lookup(map, key, &out);
    ct_stack_push(&vm->stack, ok ? out : ct_make_nil());
    ct_stack_push(&vm->stack, ct_make_int(ok));
}

/* map-has?: map key -- found? */
static void ct_intrinsic_map_has(CompileTimeVM *vm) {
    CtValue key = ct_pop(vm);
    CtMap *map = ct_strict_pop_map(vm, "map-has?");
    ct_check_map_key(vm, "map-has?", key);
    CtValue out = ct_make_nil();
    ct_stack_push(&vm->stack, ct_make_int(ct_map_lookup(map, key, &out)));
}

static void ct_intrinsic_map_length(CompileTimeVM *vm) {
    CtMap *map = ct_strict_pop_map(vm, "map-length");
    ct_stack_push(&vm->stack, ct_make_int((int64_t)map->len));
}

static void ct_intrinsic_map_empty(CompileTimeVM *vm) {
    CtMap *map = ct_strict_pop_map(vm, "map-empty?");
    ct_stack_push(&vm->stack, ct_make_int(map->len == 0));
}

static void ct_intrinsic_map_clear(CompileTimeVM *vm) {
    CtMap *map = ct_strict_pop_map(vm, "map-clear");
    ct_map_clear_entries(map);
    ct_stack_push(&vm->stack, ct_make_map(map));
}

static void ct_intrinsic_map_keys(CompileTimeVM *vm) {
    CtMap *map = ct_strict_pop_map(vm, "map-keys");
    CtList *out = ct_list_new();
    for (size_t i = 0; i < map->len; i++) {
        VEC_PUSH(&out->items, map->keys[i]);
    }
    ct_stack_push(&vm->stack, ct_make_list(out));
}

static void ct_intrinsic_map_values(CompileTimeVM *vm) {
    CtMap *map = ct_strict_pop_map(vm, "map-values");
    CtList *out = ct_list_new();
    for (size_t i = 0; i < map->len; i++) {
        VEC_PUSH(&out->items, map->values[i]);
    }
    ct_stack_push(&vm->stack, ct_make_list(out));
}

static void ct_intrinsic_string_contains(CompileTimeVM *vm) {
    char *needle = ct_strict_pop_string(vm, "string-contains?");
    char *text = ct_strict_pop_string(vm, "string-contains?");
    bool found = strstr(text, needle) != NULL;
    free(text);
    free(needle);
    ct_stack_push(&vm->stack, ct_make_int(found));
}

static void ct_intrinsic_string_starts_with(CompileTimeVM *vm) {
    char *prefix = ct_strict_pop_string(vm, "string-starts-with?");
    char *text = ct_strict_pop_string(vm, "string-starts-with?");
    size_t plen = strlen(prefix);
    bool ok = strncmp(text, prefix, plen) == 0;
    free(text);
    free(prefix);
    ct_stack_push(&vm->stack, ct_make_int(ok));
}

static void ct_intrinsic_string_ends_with(CompileTimeVM *vm) {
    char *suffix = ct_strict_pop_string(vm, "string-ends-with?");
    char *text = ct_strict_pop_string(vm, "string-ends-with?");
    size_t slen = strlen(suffix);
    size_t tlen = strlen(text);
    bool ok = false;
    if (slen <= tlen) {
        ok = strcmp(text + (tlen - slen), suffix) == 0;
    }
    free(text);
    free(suffix);
    ct_stack_push(&vm->stack, ct_make_int(ok));
}

/* Strict token pop for the Token accessor words: strings are not coerced. */
static Token ct_strict_pop_token(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_TOKEN) {
        ct_value_type_error(vm, word, "a token", v);
    }
    return v.as.token;
}

static void ct_intrinsic_token_lexeme(CompileTimeVM *vm) {
    Token tok = ct_strict_pop_token(vm, "token-lexeme");
    ct_stack_push(&vm->stack, ct_make_str(tok.lexeme));
}

/* token-with-lexeme: token lexeme -- new-token.  The C VM has no source
 * provenance, so the new token keeps the template's coordinates. */
static void ct_intrinsic_token_with_lexeme(CompileTimeVM *vm) {
    char *lexeme = ct_strict_pop_string(vm, "token-with-lexeme");
    if (!*lexeme) {
        ct_trace_error(vm, "token-with-lexeme: lexeme must not be empty");
    }
    Token tok = ct_strict_pop_token(vm, "token-with-lexeme");
    tok.lexeme = lexeme;
    ct_stack_push(&vm->stack, ct_make_token(tok));
}

/* A line of the combined source as a line of its own file. */
static int ct_file_line(Parser *parser, int line) {
    for (size_t i = 0; i < parser->file_spans.len; i++) {
        FileSpan span = parser->file_spans.data[i];
        if (line >= span.start_line && line < span.end_line) return span.local_start_line + (line - span.start_line);
    }
    return line;
}

/* A line of the file being parsed as a line of the combined source (the
 * file of the parser's last token). */
static int ct_combined_line(Parser *parser, int local) {
    if (!parser->has_last_token) return local;
    int at = parser->last_token.line;
    for (size_t i = 0; i < parser->file_spans.len; i++) {
        FileSpan span = parser->file_spans.data[i];
        if (at >= span.start_line && at < span.end_line) return span.start_line + (local - span.local_start_line);
    }
    return local;
}

static void ct_intrinsic_token_line(CompileTimeVM *vm) {
    Token tok = ct_strict_pop_token(vm, "token-line");
    /* Its line in its own file (as the Python compiler numbers them). */
    ct_stack_push(&vm->stack, ct_make_int(vm->parser ? ct_file_line(vm->parser, tok.line) : tok.line));
}

/* Columns are 1-based in the CT API (the tokenizer counts from 0). */
static void ct_intrinsic_token_column(CompileTimeVM *vm) {
    Token tok = ct_strict_pop_token(vm, "token-column");
    ct_stack_push(&vm->stack, ct_make_int(tok.column + 1));
}

static void ct_intrinsic_parser_consume(CompileTimeVM *vm) {
    Token tok = parser_next_token(vm->parser);
    if (!tok.lexeme) {
        ct_trace_error(vm, "ct-parser-consume: unexpected end of input");
    }
    ct_stack_push(&vm->stack, ct_make_token(tok));
}

static void ct_intrinsic_parser_peek(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_INT) {
        char *msg = str_printf("ct-parser-peek expects an integer offset, got %s", ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    if (v.as.i64 < 0) {
        char *msg = str_printf("ct-parser-peek: offset must not be negative, got %lld", (long long)v.as.i64);
        ct_trace_error(vm, msg);
    }
    Parser *parser = vm->parser;
    size_t idx = parser->pos + (size_t)v.as.i64;
    ensure_tokens(parser, idx);
    if (idx >= parser->tokens.len) {
        ct_stack_push(&vm->stack, ct_make_nil());
        return;
    }
    ct_stack_push(&vm->stack, ct_make_token(parser->tokens.data[idx]));
}

static void ct_intrinsic_parser_eof(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_int(parser_eof(vm->parser) ? 1 : 0));
}

static void ct_intrinsic_parser_inject(CompileTimeVM *vm) {
    CtList *list = ct_pop_list(vm);
    for (size_t i = 0; i < list->items.len; i++) {
        if (list->items.data[i].kind != CT_TOKEN) {
            char *msg = str_printf("ct-parser-inject: element %zu is %s, expected token",
                                   i, ct_kind_name(list->items.data[i].kind));
            ct_trace_error(vm, msg);
        }
    }
    TokenVec injected;
    VEC_INIT(&injected);
    Parser *parser = vm->parser;
    for (size_t i = 0; i < list->items.len; i++) {
        Token *t = &list->items.data[i].as.token;
        if (parser->exp_ctx_len) {
            /* Inside a token hook: the tokens gain its frame. */
            __typeof__(parser->exp_ctx[0]) *ctx = &parser->exp_ctx[parser->exp_ctx_len - 1];
            VEC_PUSH(&injected, token_derive(t, t->lexeme, ctx->kind, ctx->name, &ctx->trigger, NULL));
        } else {
            VEC_PUSH(&injected, *t);
        }
    }
    parser_inject_tokens(parser, &injected);
}

static void parser_push_exp_ctx(Parser *parser, const char *kind, const char *name, Token trigger) {
    if (parser->exp_ctx_len == parser->exp_ctx_cap) {
        parser->exp_ctx_cap = parser->exp_ctx_cap ? parser->exp_ctx_cap * 2 : 4;
        parser->exp_ctx = xrealloc(parser->exp_ctx, parser->exp_ctx_cap * sizeof(*parser->exp_ctx));
    }
    parser->exp_ctx[parser->exp_ctx_len].kind = kind;
    parser->exp_ctx[parser->exp_ctx_len].name = str_dup(name);
    parser->exp_ctx[parser->exp_ctx_len].trigger = trigger;
    parser->exp_ctx_len++;
}

static void parser_pop_exp_ctx(Parser *parser) {
    if (parser->exp_ctx_len) free(parser->exp_ctx[--parser->exp_ctx_len].name);
}

static void ct_intrinsic_set_token_hook(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_STR || !v.as.str || !v.as.str[0]) {
        ct_trace_error(vm, "ct-parser-set-token-hook: handler name must be a nonempty string");
    }
    char *name = str_dup(v.as.str);
    /* As the Python compiler: a hook is a word with a definition. */
    Word *word = dictionary_lookup(vm->dictionary, name);
    const char *reason = NULL;
    if (!word) reason = "is not defined";
    else if (word->macro_body || word->macro_expansion) reason = "is a macro, not an ordinary word";
    else if (!word->definition && !word->asm_def) reason = "has only a built-in implementation";
    if (reason) {
        char *msg = strcmp(reason, "is a macro, not an ordinary word") == 0
                        ? str_printf("ct-parser-set-token-hook: '%s' %s", name, reason)
                        : str_printf("ct-parser-set-token-hook: '%s' %s; a hook needs a word definition", name, reason);
        g_pending_error_code = "token-hook-handler-invalid";
        ct_trace_error(vm, msg);
    }
    if (vm->parser->token_hook) {
        free(vm->parser->token_hook);
    }
    vm->parser->token_hook = name;
}

static void ct_intrinsic_clear_token_hook(CompileTimeVM *vm) {
    if (vm->parser->token_hook) {
        free(vm->parser->token_hook);
        vm->parser->token_hook = NULL;
    }
}

/* The call stack of compile-time code that raised an error, and where. */
static void ct_raise_notes(CompileTimeVM *vm) {
    if (vm && vm->call_stack.len) {
        fprintf(stderr, "[error] compile-time call stack:\n");
        for (size_t i = 0; i < vm->call_stack.len; i++) fprintf(stderr, "  - %s\n", vm->call_stack.data[i]);
    }
    if (g_ct_op_loc) {
        const char *path = g_ct_op_loc->full_path ? g_ct_op_loc->full_path : g_ct_op_loc->path;
        char *absolute = path ? realpath(path, NULL) : NULL;
        fprintf(stderr, "[error] note: raised by compile-time code at: %s:%d:%d\n", absolute ? absolute : path,
                g_ct_op_loc->line, g_ct_op_loc->column + 1);
        free(absolute);
    }
}

static void ct_intrinsic_parse_error(CompileTimeVM *vm) {
    char *msg = ct_pop_str(vm);
    fprintf(stderr, "[error] %s\n", msg);
    free(msg);
    if (g_cli_diagnostics) ct_raise_notes(vm);
    g_pending_error_code = "ct-parser-error-raised";
    exit(1);
}

static StrVec *ct_output_buffer(StrVec **slot) {
    if (!*slot) {
        *slot = (StrVec *)xmalloc(sizeof(StrVec));
        VEC_INIT(*slot);
    }
    return *slot;
}

/* fragment -- */
static void ct_note_data_line(CompileTimeVM *vm, const char *line);

static void ct_output_append(CompileTimeVM *vm, StrVec **slot, const char *word) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_STR) {
        ct_value_type_error(vm, word, "a string", v);
    }
    VEC_PUSH(ct_output_buffer(slot), str_dup(v.as.str));
    if (slot == &vm->parser->custom_data || slot == &vm->parser->custom_bss) {
        ct_note_data_line(vm, v.as.str);
    }
}

/* fragment-list -- : validated in full before the buffer changes. */
static void ct_output_set(CompileTimeVM *vm, StrVec **slot, const char *word) {
    CtList *list = ct_strict_pop_list(vm, word);
    for (size_t i = 0; i < list->items.len; i++) {
        if (list->items.data[i].kind != CT_STR) {
            ct_value_type_error(vm, word, "a list of strings", list->items.data[i]);
        }
    }
    StrVec *buffer = ct_output_buffer(slot);
    buffer->len = 0;
    for (size_t i = 0; i < list->items.len; i++) {
        VEC_PUSH(buffer, str_dup(list->items.data[i].as.str));
        if (slot == &vm->parser->custom_data || slot == &vm->parser->custom_bss) {
            ct_note_data_line(vm, list->items.data[i].as.str);
        }
    }
}

static void ct_intrinsic_output_append_text_preamble(CompileTimeVM *vm) {
    ct_output_append(vm, &vm->parser->custom_prelude, "ct-output-append-text-preamble");
}

static void ct_intrinsic_output_set_text_preamble(CompileTimeVM *vm) {
    ct_output_set(vm, &vm->parser->custom_prelude, "ct-output-set-text-preamble");
}

static void ct_intrinsic_output_clear_text_preamble(CompileTimeVM *vm) {
    ct_output_buffer(&vm->parser->custom_prelude)->len = 0;
}

static void ct_intrinsic_output_append_data(CompileTimeVM *vm) {
    ct_output_append(vm, &vm->parser->custom_data, "ct-output-append-data");
}

static void ct_intrinsic_output_set_data(CompileTimeVM *vm) {
    ct_output_set(vm, &vm->parser->custom_data, "ct-output-set-data");
}

static void ct_intrinsic_output_clear_data(CompileTimeVM *vm) {
    ct_output_buffer(&vm->parser->custom_data)->len = 0;
}

/* Appending keeps the standard runtime BSS layout; set and clear replace it. */
static void ct_intrinsic_output_append_bss(CompileTimeVM *vm) {
    ct_output_append(vm, &vm->parser->custom_bss, "ct-output-append-bss");
}

/* The last bss that replaced the runtime's, kept for asm run by later evals
 * (whose parse starts with none), as data lines are (ct_note_data_line). */
static StrVec g_ct_replaced_bss;
static int g_ct_replaced_bss_gen;

static void ct_intrinsic_output_set_bss(CompileTimeVM *vm) {
    ct_output_set(vm, &vm->parser->custom_bss, "ct-output-set-bss");
    vm->parser->bss_replaced = true;
    StrVec *bss = vm->parser->custom_bss;
    g_ct_replaced_bss.len = 0;
    for (size_t i = 0; bss && i < bss->len; i++) VEC_PUSH(&g_ct_replaced_bss, str_dup(bss->data[i]));
    g_ct_replaced_bss_gen++;
}

static void ct_intrinsic_output_clear_bss(CompileTimeVM *vm) {
    ct_output_buffer(&vm->parser->custom_bss)->len = 0;
    vm->parser->bss_replaced = true;
}

/* ct-definition-prefer-l2-by-name: name -- ok?  Marks the selected
 * definition to run its L2 body at compile time instead of the name's
 * compile-time intrinsic.  A missing name (or one with no definition)
 * pushes 0. */
static void ct_intrinsic_definition_prefer_l2_by_name(CompileTimeVM *vm) {
    char *name = ct_pop_str(vm);
    Word *word = dictionary_lookup(vm->dictionary, name);
    if (!word || (!word->definition && !word->ct_definition)) {
        free(name);
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    if (word->runtime_only) {
        fprintf(stderr, "[error] ct-definition-prefer-l2-by-name: '%s' is runtime-only and cannot run at compile time\n", word->name);
        exit(1);
    }
    word->compile_time_override = true;
    free(name);
    ct_stack_push(&vm->stack, ct_make_int(1));
}

static void ct_intrinsic_ct_flag(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_int(1));
}

static CtList *ct_list_from_tokens(const char **tokens, size_t count) {
    CtList *list = ct_list_new();
    for (size_t i = 0; i < count; i++) {
        VEC_PUSH(&list->items, ct_make_str(tokens[i]));
    }
    return list;
}

static void ct_intrinsic_parser_current(CompileTimeVM *vm) {
    if (vm->parser && vm->parser->has_last_token) {
        ct_stack_push(&vm->stack, ct_make_token(vm->parser->last_token));
        return;
    }
    ct_stack_push(&vm->stack, ct_make_nil());
}

/* ---- Syntax values, quotations, and macros ---------------- */

static CtValue ct_make_syntax(CtList *list) {
    CtValue v = {0};
    v.kind = CT_SYNTAX;
    v.as.list = list;
    return v;
}

static Token token_copy_with(const Token *source, const char *lexeme) {
    Token tok = {0};
    tok.lexeme = str_dup(lexeme);
    if (source) {
        tok.line = source->line;
        tok.column = source->column;
    }
    return tok;
}

/* A token with `template`'s provenance and one more expansion frame. */
static Token token_derive(const Token *template, const char *lexeme, const char *kind, const char *name,
                          const Token *trigger, Word *def) {
    Token tok = template ? *template : (Token){0};
    tok.lexeme = str_dup(lexeme);
    ExpFrame *frame = (ExpFrame *)xmalloc(sizeof(ExpFrame));
    frame->kind = kind;
    frame->name = str_dup(name);
    frame->call_site = trigger ? *trigger : (Token){0};
    frame->def = def;
    frame->parent = template ? template->chain : NULL;
    tok.chain = frame;
    return tok;
}

static void ct_list_push_token(CtList *list, Token tok) {
    VEC_PUSH(&list->items, ct_make_token(tok));
}

/* Append one `$( )` value to a quotation being built. */
static void ct_unquote_append(CompileTimeVM *vm, CtList *out, CtValue value, const QuotePart *part) {
    CtValue single[1];
    CtValue *items = single;
    size_t count = 1;
    single[0] = value;
    if (value.kind == CT_SYNTAX || value.kind == CT_LIST) {
        items = value.as.list->items.data;
        count = value.as.list->items.len;
    }
    bool pasting = (part->prefix && part->prefix[0]) || (part->suffix && part->suffix[0]);
    if (pasting && count != 1) {
        ct_trace_error(vm, "`$( )` pastes text onto its value, which needs exactly one token");
    }
    for (size_t i = 0; i < count; i++) {
        CtValue item = items[i];
        char numbuf[32];
        const char *text = NULL;
        if (item.kind == CT_TOKEN) {
            text = item.as.token.lexeme;
        } else if (item.kind == CT_INT) {
            snprintf(numbuf, sizeof(numbuf), "%lld", (long long)item.as.i64);
            text = numbuf;
        } else if (item.kind == CT_STR) {
            text = item.as.str;
            bool blank = !text[0];
            for (const char *c = text; *c; c++) {
                if (isspace((unsigned char)*c)) blank = true;
            }
            if (blank) {
                ct_trace_error(vm, "an unquoted string must be one non-empty word");
            }
        } else {
            char msg[128];
            snprintf(msg, sizeof(msg), "cannot unquote a %s; use a token, syntax, string, integer, or a list of them",
                     ct_kind_name(item.kind));
            ct_trace_error(vm, msg);
        }
        char *lexeme = str_printf("%s%s%s", pasting && part->prefix ? part->prefix : "", text,
                                  pasting && part->suffix ? part->suffix : "");
        Token tok = {0};
        tok.lexeme = lexeme;
        tok.line = part->line;
        tok.column = part->column;
        ct_list_push_token(out, tok);
    }
}

static bool ct_lookup_binding(CompileTimeVM *vm, const char *name, CtValue *out) {
    for (size_t i = vm->binding_len; i > 0; i--) {
        if (strcmp(vm->binding_names[i - 1], name) == 0) {
            *out = vm->binding_values[i - 1];
            return true;
        }
    }
    return false;
}

static void ct_quote_expand(CompileTimeVM *vm, QuotePart *parts, size_t n, CtList *out, size_t *next_value);

static CtValue ct_eval_quotation(CompileTimeVM *vm, QuoteTemplate *tpl) {
    CtList *out = ct_list_new();
    size_t base = vm->unquote_values.len;
    if (tpl->unquotes) {
        if (vm->unquote_values.len < tpl->unquotes) {
            ct_trace_error(vm, "quotation is missing its `$( )` values");
        }
        base = vm->unquote_values.len - tpl->unquotes;
    }
    size_t next = base;
    ct_quote_expand(vm, tpl->parts, tpl->len, out, &next);
    vm->unquote_values.len = base;
    return ct_make_syntax(out);
}

static void ct_match_enter(CompileTimeVM *vm, char **names, CtValue *values, size_t count);
static void ct_match_leave(CompileTimeVM *vm);

static void quote_splice_names(QuotePart *parts, size_t n, StrVec *names) {
    for (size_t i = 0; i < n; i++) {
        if (parts[i].kind == 1) {
            bool known = false;
            for (size_t k = 0; k < names->len && !known; k++) known = strcmp(names->data[k], parts[i].lexeme) == 0;
            if (!known) VEC_PUSH(names, parts[i].lexeme);
        } else if (parts[i].kind == 3) {
            quote_splice_names(parts[i].inner, parts[i].inner_len, names);
        }
    }
}

/* `$( ... )*` in a quotation: its parts once per element of the repeated
 * (list-bound) names they use, with the separator between. */
static void ct_quote_expand_repetition(CompileTimeVM *vm, QuotePart *part, CtList *out, size_t *next) {
    StrVec names;
    VEC_INIT(&names);
    quote_splice_names(part->inner, part->inner_len, &names);
    char **rep_names = (char **)xmalloc((names.len ? names.len : 1) * sizeof(char *));
    CtList **rep_lists = (CtList **)xmalloc((names.len ? names.len : 1) * sizeof(CtList *));
    size_t repeated = 0;
    for (size_t i = 0; i < names.len; i++) {
        CtValue value;
        if (ct_lookup_binding(vm, names.data[i], &value) && value.kind == CT_LIST) {
            rep_names[repeated] = names.data[i];
            rep_lists[repeated++] = value.as.list;
        }
    }
    if (!repeated) {
        ct_trace_error(vm, "$( ... )* repeats nothing: it uses no binding from a repetition group");
    }
    size_t count = rep_lists[0]->items.len;
    for (size_t i = 1; i < repeated; i++) {
        if (rep_lists[i]->items.len != count) {
            ct_trace_error(vm, "$( ... )* repeats bindings of different lengths");
        }
    }
    if ((int)count < part->minimum) {
        ct_trace_error(vm, "$( ... )+ needs at least one repetition");
    }
    CtValue *values = (CtValue *)xmalloc(repeated * sizeof(CtValue));
    for (size_t index = 0; index < count; index++) {
        if (index && part->separator) {
            Token sep = {0};
            sep.lexeme = str_dup(part->separator);
            sep.line = part->line;
            sep.column = part->column;
            ct_list_push_token(out, sep);
        }
        for (size_t k = 0; k < repeated; k++) values[k] = rep_lists[k]->items.data[index];
        ct_match_enter(vm, rep_names, values, repeated);
        ct_quote_expand(vm, part->inner, part->inner_len, out, next);
        ct_match_leave(vm);
    }
    free(values);
    free(rep_names);
    free(rep_lists);
    free(names.data);
}

static void ct_quote_expand(CompileTimeVM *vm, QuotePart *parts, size_t n, CtList *out, size_t *next_value) {
    size_t next = *next_value;
    for (size_t i = 0; i < n; i++) {
        QuotePart *part = &parts[i];
        if (part->kind == 3) {
            ct_quote_expand_repetition(vm, part, out, &next);
            continue;
        }
        if (part->kind == 0) {
            Token tok = {0};
            tok.lexeme = str_dup(part->lexeme);
            tok.line = part->line;
            tok.column = part->column;
            ct_list_push_token(out, tok);
        } else if (part->kind == 1) {
            CtValue value;
            if (part->unbound || !ct_lookup_binding(vm, part->lexeme, &value)) {
                char msg[256];
                snprintf(msg, sizeof(msg), "[syntax-binding-unbound] unbound '$%s' in quotation", part->lexeme);
                ct_trace_error(vm, msg);
            }
            if (value.kind == CT_TOKEN) {
                ct_list_push_token(out, token_copy_with(&value.as.token, value.as.token.lexeme));
            } else if (value.kind == CT_SYNTAX) {
                for (size_t j = 0; j < value.as.list->items.len; j++) {
                    Token *t = &value.as.list->items.data[j].as.token;
                    ct_list_push_token(out, token_copy_with(t, t->lexeme));
                }
            } else if (value.kind == CT_LIST) {
                char msg[256];
                snprintf(msg, sizeof(msg), "'$%s' is repeated (bound by a $( )* group); splice it inside $( ... )*",
                         part->lexeme);
                ct_trace_error(vm, msg);
            } else {
                char msg[256];
                snprintf(msg, sizeof(msg), "'$%s' is a %s; only a token or syntax can be spliced",
                         part->lexeme, ct_kind_name(value.kind));
                ct_trace_error(vm, msg);
            }
        } else {
            ct_unquote_append(vm, out, vm->unquote_values.data[next++], part);
        }
    }
    *next_value = next;
}

static CtList *ct_pop_syntax(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_SYNTAX) {
        ct_value_type_error(vm, word, "a syntax value", v);
    }
    return v.as.list;
}

static void parser_inject_tokens(Parser *parser, TokenVec *injected);

/* emit [* | syntax] -> [*]: add the tokens to the running macro's output, or
 * (outside a macro) to the input read next. */
static void ct_intrinsic_emit(CompileTimeVM *vm) {
    CtList *syntax = ct_pop_syntax(vm, "emit");
    TokenVec local;
    VEC_INIT(&local);
    TokenVec *out = vm->emit_out ? vm->emit_out : &local;
    for (size_t i = 0; i < syntax->items.len; i++) {
        Token *t = &syntax->items.data[i].as.token;
        VEC_PUSH(out, token_copy_with(t, t->lexeme));
    }
    if (!vm->emit_out) {
        Parser *parser = vm->parser;
        if (parser->emit_anchor_set && parser->emit_anchor_pos == parser->pos &&
            parser->pos + parser->emit_anchor_len <= parser->tokens.len) {
            parser->pos += parser->emit_anchor_len;
            parser_inject_tokens(parser, &local);
            parser->pos -= parser->emit_anchor_len;
            parser->emit_anchor_len += local.len;
        } else {
            parser_inject_tokens(parser, &local);
            parser->emit_anchor_set = true;
            parser->emit_anchor_pos = parser->pos;
            parser->emit_anchor_len = local.len;
        }
        VEC_FREE(&local);
    }
}

static void ct_intrinsic_list_to_syntax(CompileTimeVM *vm) {
    CtList *list = ct_strict_pop_list(vm, "list>syntax");
    CtList *out = ct_list_new();
    for (size_t i = 0; i < list->items.len; i++) {
        if (list->items.data[i].kind != CT_TOKEN) {
            ct_value_type_error(vm, "list>syntax", "a list of tokens", list->items.data[i]);
        }
        VEC_PUSH(&out->items, list->items.data[i]);
    }
    ct_stack_push(&vm->stack, ct_make_syntax(out));
}

static void ct_intrinsic_syntax_to_list(CompileTimeVM *vm) {
    CtList *syntax = ct_pop_syntax(vm, "syntax>list");
    CtList *out = ct_list_new();
    for (size_t i = 0; i < syntax->items.len; i++) {
        VEC_PUSH(&out->items, syntax->items.data[i]);
    }
    ct_stack_push(&vm->stack, ct_make_list(out));
}

static void ct_intrinsic_syntax_length(CompileTimeVM *vm) {
    CtList *syntax = ct_pop_syntax(vm, "syntax-length");
    ct_stack_push(&vm->stack, ct_make_int((int64_t)syntax->items.len));
}

#define L2_UNQUOTE_BEGIN "\001unquote-begin"
#define L2_UNQUOTE_END "\001unquote-end"
#define L2_QUOTE_MARKER "\001quote:"

static void ct_intrinsic_unquote_begin(CompileTimeVM *vm) {
    VEC_PUSH(&vm->unquote_depths, (int)vm->stack.len);
}

/* The value is the top of the stack; the expression may consume one value
 * below it (net change 0 or +1), as in the Python compiler. */
static void ct_intrinsic_unquote_end(CompileTimeVM *vm) {
    int depth = vm->unquote_depths.len ? vm->unquote_depths.data[--vm->unquote_depths.len] : (int)vm->stack.len - 1;
    long left = (long)vm->stack.len - depth;
    if ((left != 0 && left != 1) || vm->stack.len == 0) {
        ct_trace_error(vm, "`$( )` must leave one value: it may consume at most one value and must push one");
    }
    VEC_PUSH(&vm->unquote_values, ct_pop(vm));
}

static Word *register_ct_intrinsic(Dictionary *dict, const char *name, CompileTimeIntrinsic fn) {
    Word *word = dictionary_lookup(dict, name);
    if (!word) {
        word = (Word *)xmalloc(sizeof(Word));
        memset(word, 0, sizeof(Word));
        word->name = str_dup(name);
        dictionary_register(dict, word);
    }
    word->ct_intrinsic = fn;
    word->compile_only = true;
    return word;
}

/* ---- Control frames and ops built by compile-time code -----------------
 * The Python compiler lets library code define control structures
 * (stdlib/control.sl): words make labels, emit ops, and push frames whose
 * "close_ops" the parser emits at the matching `end`.  A frame is a map; a
 * built-in frame is shown to CT code as a map of its type and labels. */

static CtValue ct_str_key(const char *key) {
    CtValue v = {0};
    v.kind = CT_STR;
    v.as.str = (char *)key;
    return v;
}

static CtMap *ct_map_copy(const CtMap *src) {
    CtMap *map = ct_map_new();
    for (size_t i = 0; i < src->len; i++) {
        ct_map_put(map, src->keys[i], src->values[i]);
    }
    return map;
}

static CtValue ct_map_get_or_nil(CtMap *map, const char *key) {
    CtValue out;
    if (ct_map_lookup(map, ct_str_key(key), &out)) {
        return out;
    }
    return ct_make_nil();
}

/* The name and data of an OP_OTHER. */
typedef struct {
    char *name;
    CtValue value;
} OtherOp;

/* Build the op named `name` from `data`; false when the pair is unusable.
 * A name the compiler does not know makes an OP_OTHER (as the Python
 * compiler keeps any op). */
static bool ct_build_op(const char *name, CtValue data, Op *out) {
    Op op = {0};
    if (strcmp(name, "label") == 0 || strcmp(name, "jump") == 0 || strcmp(name, "branch_zero") == 0) {
        if (data.kind != CT_STR) {
            return false;
        }
        op.kind = name[0] == 'l' ? OP_LABEL : name[0] == 'j' ? OP_JUMP : OP_BRANCH_ZERO;
        op.data.label = str_dup(data.as.str ? data.as.str : "");
    } else if (strcmp(name, "for_begin") == 0 || strcmp(name, "for_end") == 0) {
        if (data.kind != CT_MAP) {
            return false;
        }
        CtValue loop = ct_map_get_or_nil(data.as.map, "loop");
        CtValue end = ct_map_get_or_nil(data.as.map, "end");
        if (loop.kind != CT_STR || end.kind != CT_STR) {
            return false;
        }
        op.kind = name[4] == 'b' ? OP_FOR_BEGIN : OP_FOR_END;
        op.data.loop.loop = str_dup(loop.as.str);
        op.data.loop.end = str_dup(end.as.str);
    } else if (strcmp(name, "word") == 0 || strcmp(name, "word_ptr") == 0) {
        if (data.kind != CT_STR || !data.as.str || !*data.as.str) {
            return false;
        }
        op.kind = name[4] == '_' ? OP_WORD_PTR : OP_WORD;
        op.data.word = str_dup(data.as.str);
    } else if (strcmp(name, "literal") == 0) {
        op.kind = OP_LITERAL;
        if (data.kind == CT_INT) {
            op.lit_kind = LIT_INT;
            op.data.i64 = data.as.i64;
        } else if (data.kind == CT_STR) {
            op.lit_kind = LIT_STRING;
            op.data.str = str_dup(data.as.str ? data.as.str : "");
        } else {
            return false;
        }
    } else {
        static const char *const known[] = {"list_begin", "list_end", "list_literal", "bss_list_literal", "ret",
                                            "for_drop", "syntax", "match_select", "match_leave", "binding", NULL};
        for (size_t i = 0; known[i]; i++) {
            if (strcmp(known[i], name) == 0) return false;
        }
        OtherOp *other = (OtherOp *)xmalloc(sizeof(OtherOp));
        other->name = str_dup(name);
        other->value = data;
        op.kind = OP_OTHER;
        op.data.ptr = other;
    }
    *out = op;
    return true;
}

static void ct_emit_built_op(CompileTimeVM *vm, const char *word, const char *name, CtValue data) {
    Op op;
    if (!ct_build_op(name, data, &op)) {
        char *msg = str_printf("%s: cannot build a '%s' op from a %s", word, name, ct_kind_name(data.kind));
        ct_trace_error(vm, msg);
        free(msg);
        return;
    }
    parser_emit_op(vm->parser, op);
}

static char *ct_pop_op_name(CompileTimeVM *vm, const char *word) {
    char *name = ct_strict_pop_string(vm, word);
    if (!*name) {
        char *msg = str_printf("%s: op name must not be empty", word);
        ct_trace_error(vm, msg);
        free(msg);
    }
    return name;
}

/* ct-label-new [* | prefix] -> [* | label] */
static void ct_intrinsic_label_new(CompileTimeVM *vm) {
    char *prefix = ct_strict_pop_string(vm, "ct-label-new");
    char *label = parser_new_label(vm->parser, prefix);
    ct_stack_push(&vm->stack, ct_make_str(label));
    free(label);
    free(prefix);
}

/* ct-op-emit [*, op | data] -> [*] */
static void ct_intrinsic_op_emit(CompileTimeVM *vm) {
    CtValue data = ct_pop(vm);
    char *name = ct_pop_op_name(vm, "ct-op-emit");
    ct_emit_built_op(vm, "ct-op-emit", name, data);
    free(name);
}

/* ct-control-frame-new [* | type] -> [* | frame] */
static void ct_intrinsic_control_frame_new(CompileTimeVM *vm) {
    char *type = ct_strict_pop_string(vm, "ct-control-frame-new");
    CtMap *frame = ct_map_new();
    ct_map_put(frame, ct_str_key("type"), ct_make_str(type));
    free(type);
    ct_stack_push(&vm->stack, ct_make_map(frame));
}

/* ct-control-set [*, frame, key | value] -> [* | frame] */
static void ct_intrinsic_control_set(CompileTimeVM *vm) {
    CtValue value = ct_pop(vm);
    char *key = ct_strict_pop_string(vm, "ct-control-set");
    CtMap *frame = ct_strict_pop_map(vm, "ct-control-set");
    ct_map_put(frame, ct_str_key(key), value);
    free(key);
    ct_stack_push(&vm->stack, ct_make_map(frame));
}

/* ct-control-get [*, frame | key] -> [*, value | found?] */
static void ct_intrinsic_control_get(CompileTimeVM *vm) {
    char *key = ct_strict_pop_string(vm, "ct-control-get");
    CtMap *frame = ct_strict_pop_map(vm, "ct-control-get");
    CtValue value;
    bool found = ct_map_lookup(frame, ct_str_key(key), &value);
    free(key);
    ct_stack_push(&vm->stack, found ? value : ct_make_nil());
    ct_stack_push(&vm->stack, ct_make_int(found ? 1 : 0));
}

/* ct-control-get? [*, frame | key] -> [* | value-or-nil] */
static void ct_intrinsic_control_get_or_nil(CompileTimeVM *vm) {
    char *key = ct_strict_pop_string(vm, "ct-control-get?");
    CtMap *frame = ct_strict_pop_map(vm, "ct-control-get?");
    ct_stack_push(&vm->stack, ct_map_get_or_nil(frame, key));
    free(key);
}

/* ct-control-add-close-op [*, frame, op | data] -> [* | frame] */
static void ct_intrinsic_control_add_close_op(CompileTimeVM *vm) {
    CtValue data = ct_pop(vm);
    char *name = ct_pop_op_name(vm, "ct-control-add-close-op");
    CtMap *frame = ct_strict_pop_map(vm, "ct-control-add-close-op");
    CtValue close_ops = ct_map_get_or_nil(frame, "close_ops");
    if (close_ops.kind == CT_NIL) {
        close_ops = ct_make_list(ct_list_new());
        ct_map_put(frame, ct_str_key("close_ops"), close_ops);
    } else if (close_ops.kind != CT_LIST) {
        ct_value_type_error(vm, "ct-control-add-close-op", "a frame whose close_ops is a list or nil", close_ops);
    }
    CtMap *descriptor = ct_map_new();
    ct_map_put(descriptor, ct_str_key("op"), ct_make_str(name));
    ct_map_put(descriptor, ct_str_key("data"), data);
    VEC_PUSH(&close_ops.as.list->items, ct_make_map(descriptor));
    free(name);
    ct_stack_push(&vm->stack, ct_make_map(frame));
}

/* The control frame at `index` as CT code sees it (a fresh map). */
static CtMap *parser_control_frame_map(Parser *parser, size_t index) {
    if (parser->control_stack[index].frame) {
        return ct_map_copy(parser->control_stack[index].frame);
    }
    CtMap *map = ct_map_new();
    ct_map_put(map, ct_str_key("type"), ct_make_str(parser->control_stack[index].type));
    const char *keys[] = {"false", "end", "begin", "loop"};
    char *labels[] = {
        parser->control_stack[index].false_label, parser->control_stack[index].end_label,
        parser->control_stack[index].begin_label, parser->control_stack[index].loop_label,
    };
    for (int i = 0; i < 4; i++) {
        if (labels[i]) {
            ct_map_put(map, ct_str_key(keys[i]), ct_make_str(labels[i]));
        }
    }
    ct_map_put(map, ct_str_key("line"), ct_make_int(ct_file_line(parser, parser->control_stack[index].line)));
    ct_map_put(map, ct_str_key("column"), ct_make_int(parser->control_stack[index].column));
    return map;
}

/* ct-control-push [* | frame] -> [*] (pushes a shallow copy) */
static void ct_intrinsic_control_push(CompileTimeVM *vm) {
    CtMap *frame = ct_map_copy(ct_strict_pop_map(vm, "ct-control-push"));
    CtValue type = ct_map_get_or_nil(frame, "type");
    Parser *parser = vm->parser;
    parser_push_control(parser, type.kind == CT_STR && type.as.str ? type.as.str : "");
    CtValue line = ct_map_get_or_nil(frame, "line");
    CtValue column = ct_map_get_or_nil(frame, "column");
    if (line.kind != CT_INT || column.kind != CT_INT) {
        /* Compile-time code sees the line in its file. */
        line = ct_make_int(ct_file_line(parser, parser->control_stack[parser->control_len - 1].line));
        column = ct_make_int(parser->control_stack[parser->control_len - 1].column);
        ct_map_put(frame, ct_str_key("line"), line);
        ct_map_put(frame, ct_str_key("column"), column);
    }
    parser->control_stack[parser->control_len - 1].line = ct_combined_line(parser, (int)line.as.i64);
    parser->control_stack[parser->control_len - 1].column = (int)column.as.i64;
    parser->control_stack[parser->control_len - 1].frame = frame;
}

/* ct-control-pop [*] -> [* | frame] */
static void ct_intrinsic_control_pop(CompileTimeVM *vm) {
    Parser *parser = vm->parser;
    if (!parser->control_len) {
        ct_trace_error(vm, "ct-control-pop: control stack underflow");
        return;
    }
    CtMap *frame = parser_control_frame_map(parser, parser->control_len - 1);
    parser->control_len--;
    ct_stack_push(&vm->stack, ct_make_map(frame));
}

/* ct-control-peek [*] -> [* | frame-or-nil] */
static void ct_intrinsic_control_peek(CompileTimeVM *vm) {
    Parser *parser = vm->parser;
    ct_stack_push(&vm->stack, parser->control_len
        ? ct_make_map(parser_control_frame_map(parser, parser->control_len - 1))
        : ct_make_nil());
}

/* ct-control-depth [*] -> [* | n] */
static void ct_intrinsic_control_depth(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_int((int64_t)vm->parser->control_len));
}

/* ct-parser-last-line [*] -> [* | line] */
static void ct_intrinsic_parser_last_line(CompileTimeVM *vm) {
    Parser *parser = vm->parser;
    ct_stack_push(&vm->stack, ct_make_int(parser->has_last_token ? ct_file_line(parser, parser->last_token.line) : 0));
}

/* ct-parser-register-block-opener [* | name] -> [*].  The Python compiler
 * uses the set when it scans ahead for a block's `end`; this parser does no
 * such scan, so the name is only checked. */
static void ct_intrinsic_parser_register_block_opener(CompileTimeVM *vm) {
    free(ct_pop_op_name(vm, "ct-parser-register-block-opener"));
}

static char *ct_pop_control_override_name(CompileTimeVM *vm, const char *word) {
    char *name = ct_strict_pop_string(vm, word);
    static const char *const overridable[] = {"if", "else", "for", "while", "do", NULL};
    for (int i = 0; overridable[i]; i++) {
        if (strcmp(name, overridable[i]) == 0) {
            return name;
        }
    }
    char *msg = str_printf("%s: only if, else, for, while, and do can be overridden, got '%s'", word, name);
    free(name);
    ct_trace_error(vm, msg);
    free(msg);
    return NULL;
}

/* ct-control-register-override [* | name] -> [*] */
static void ct_intrinsic_control_register_override(CompileTimeVM *vm) {
    char *name = ct_pop_control_override_name(vm, "ct-control-register-override");
    Word *word = dictionary_lookup(vm->dictionary, name);
    if (!word) {
        word = (Word *)xmalloc(sizeof(Word));
        memset(word, 0, sizeof(Word));
        word->name = str_dup(name);
        dictionary_register(vm->dictionary, word);
    }
    word->control_override = true;
    free(name);
}

/* ct-control-unregister-override [* | name] -> [*] */
static void ct_intrinsic_control_unregister_override(CompileTimeVM *vm) {
    char *name = ct_pop_control_override_name(vm, "ct-control-unregister-override");
    Word *word = dictionary_lookup(vm->dictionary, name);
    if (word) {
        word->control_override = false;
    }
    free(name);
}

/* `end` of a frame pushed by ct-control-push: check every close op, then pop
 * the frame and emit them, so a bad descriptor changes nothing. */
static void parser_close_ct_frame(Parser *parser) {
    CtMap *frame = parser->control_stack[parser->control_len - 1].frame;
    CtValue close_ops = ct_map_get_or_nil(frame, "close_ops");
    const char *type = parser->control_stack[parser->control_len - 1].type;
    if (close_ops.kind != CT_NIL && close_ops.kind != CT_LIST) {
        fprintf(stderr, "[error] 'end' of a '%s' frame: close_ops must be a list or nil\n", type);
        exit(1);
    }
    size_t count = close_ops.kind == CT_LIST ? close_ops.as.list->items.len : 0;
    Op *staged = (Op *)xmalloc((count + 1) * sizeof(Op));
    for (size_t i = 0; i < count; i++) {
        CtValue descriptor = close_ops.as.list->items.data[i];
        CtValue name = descriptor.kind == CT_MAP ? ct_map_get_or_nil(descriptor.as.map, "op") : ct_make_nil();
        CtValue data = descriptor.kind == CT_MAP ? ct_map_get_or_nil(descriptor.as.map, "data") : ct_make_nil();
        if (name.kind != CT_STR || !ct_build_op(name.as.str, data, &staged[i])) {
            fprintf(stderr, "[error] 'end' of a '%s' frame: close_ops[%zu] is not a usable op\n", type, i);
            exit(1);
        }
    }
    parser->control_len--;
    for (size_t i = 0; i < count; i++) {
        parser_emit_op(parser, staged[i]);
    }
    free(staged);
}

/* Whether a ct-control-register-override handler replaces the built-in
 * control word `lexeme`.  The handler must be an immediate word; it never
 * falls back to the built-in silently. */
static bool parser_control_overridden(Parser *parser, const char *lexeme) {
    if (lexeme[0] != 'i' && lexeme[0] != 'e' && lexeme[0] != 'f' && lexeme[0] != 'w' && lexeme[0] != 'd') {
        return false;
    }
    Word *word = dictionary_lookup(parser->dictionary, lexeme);
    if (!word || !word->control_override) {
        return false;
    }
    if (!word->immediate || word->runtime_only) {
        fprintf(stderr, "[error] control override '%s' is registered but its handler %s\n", lexeme,
                word->runtime_only ? "is runtime-only" : "is not immediate");
        exit(1);
    }
    return true;
}

/* syntax-concat [*, left | right] -> [* | syntax] */
static void ct_intrinsic_syntax_concat(CompileTimeVM *vm) {
    CtList *right = ct_pop_syntax(vm, "syntax-concat");
    CtList *left = ct_pop_syntax(vm, "syntax-concat");
    CtList *out = ct_list_new();
    for (size_t i = 0; i < left->items.len; i++) {
        VEC_PUSH(&out->items, left->items.data[i]);
    }
    for (size_t i = 0; i < right->items.len; i++) {
        VEC_PUSH(&out->items, right->items.data[i]);
    }
    ct_stack_push(&vm->stack, ct_make_syntax(out));
}

static void ct_intrinsic_nip(CompileTimeVM *vm) {
    CtValue top = ct_pop(vm);
    ct_pop(vm);
    ct_stack_push(&vm->stack, top);
}

static void ct_intrinsic_tuck(CompileTimeVM *vm) {
    CtValue b = ct_pop(vm);
    CtValue a = ct_pop(vm);
    ct_stack_push(&vm->stack, b);
    ct_stack_push(&vm->stack, a);
    ct_stack_push(&vm->stack, b);
}

static void ct_intrinsic_rot_back(CompileTimeVM *vm) {
    CtValue c = ct_pop(vm);
    CtValue b = ct_pop(vm);
    CtValue a = ct_pop(vm);
    ct_stack_push(&vm->stack, c);
    ct_stack_push(&vm->stack, a);
    ct_stack_push(&vm->stack, b);
}

static void ct_intrinsic_2dup(CompileTimeVM *vm) {
    CtValue b = ct_pop(vm);
    CtValue a = ct_pop(vm);
    ct_stack_push(&vm->stack, a);
    ct_stack_push(&vm->stack, b);
    ct_stack_push(&vm->stack, a);
    ct_stack_push(&vm->stack, b);
}

static void ct_intrinsic_2drop(CompileTimeVM *vm) {
    ct_pop(vm);
    ct_pop(vm);
}

/* Read the rest of the input into the token buffer (for words that need the
 * stream's full length). */
static void parser_tokenize_all(Parser *parser) {
    while (!parser->tokenizer_exhausted) {
        ensure_tokens(parser, parser->tokens.len);
    }
}

/* ct-parser-get-pos [*] -> [* | pos] */
static void ct_intrinsic_parser_get_pos(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_int((int64_t)vm->parser->pos));
}

/* ct-parser-remaining [*] -> [* | n]: tokens left in the stream. */
static void ct_intrinsic_parser_remaining(CompileTimeVM *vm) {
    Parser *parser = vm->parser;
    parser_tokenize_all(parser);
    size_t left = parser->tokens.len > parser->pos ? parser->tokens.len - parser->pos : 0;
    ct_stack_push(&vm->stack, ct_make_int((int64_t)left));
}

/* ct-parser-set-pos [* | pos] -> [* | old-pos] */
static void ct_intrinsic_parser_set_pos(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_INT) {
        ct_value_type_error(vm, "ct-parser-set-pos", "an integer position", v);
    }
    Parser *parser = vm->parser;
    parser_tokenize_all(parser);
    if (v.as.i64 < 0 || (uint64_t)v.as.i64 > parser->tokens.len) {
        char *msg = str_printf("ct-parser-set-pos: position %lld is outside the token stream [0, %zu]",
                               (long long)v.as.i64, parser->tokens.len);
        ct_trace_error(vm, msg);
    }
    size_t old_pos = parser->pos;
    parser->pos = (size_t)v.as.i64;
    parser->has_last_token = parser->pos > 0;
    if (parser->pos > 0) {
        parser->last_token = parser->tokens.data[parser->pos - 1];
    }
    ct_stack_push(&vm->stack, ct_make_int((int64_t)old_pos));
}

/* ct-parser-collect-balanced [*, open | close] -> [*, tokens | found?]:
 * consume tokens up to the `close` that matches (nested open/close pairs
 * are kept in the result); found? is 0 when the input ran out first. */
static void ct_intrinsic_parser_collect_balanced(CompileTimeVM *vm) {
    char *close = ct_strict_pop_string(vm, "ct-parser-collect-balanced");
    char *open = ct_strict_pop_string(vm, "ct-parser-collect-balanced");
    if (!*open || !*close) {
        ct_trace_error(vm, "ct-parser-collect-balanced: delimiter must not be empty");
    }
    bool nests = strcmp(open, close) != 0;
    CtList *out = ct_list_new();
    size_t depth = 0;
    int found = 0;
    for (;;) {
        Token tok = parser_next_token(vm->parser);
        if (!tok.lexeme) {
            break;
        }
        if (strcmp(tok.lexeme, close) == 0) {
            if (depth == 0) {
                found = 1;
                break;
            }
            depth--;
        } else if (nests && strcmp(tok.lexeme, open) == 0) {
            depth++;
        }
        VEC_PUSH(&out->items, ct_make_token(tok));
    }
    free(open);
    free(close);
    ct_stack_push(&vm->stack, ct_make_list(out));
    ct_stack_push(&vm->stack, ct_make_int(found));
}

/* gensym [* | prefix] -> [* | name]: the prefix made an identifier
 * ([A-Za-z0-9_], trimmed of '_', "g" if empty, "g_" before a leading
 * digit) plus "_N", skipping names already in the dictionary. */
static void ct_intrinsic_gensym(CompileTimeVM *vm) {
    char *prefix = ct_strict_pop_string(vm, "gensym");
    for (char *c = prefix; *c; c++) {
        if (!isalnum((unsigned char)*c) && *c != '_') {
            *c = '_';
        }
    }
    char *start = prefix;
    while (*start == '_') {
        start++;
    }
    size_t len = strlen(start);
    while (len && start[len - 1] == '_') {
        start[--len] = '\0';
    }
    char *safe = !*start ? str_dup("g")
               : isdigit((unsigned char)*start) ? str_printf("g_%s", start)
               : str_dup(start);
    free(prefix);
    Parser *parser = vm->parser;
    char *candidate = NULL;
    for (;;) {
        candidate = str_printf("%s_%d", safe, ++parser->gensym_counter);
        if (!dictionary_lookup(vm->dictionary, candidate)) {
            break;
        }
        free(candidate);
    }
    free(safe);
    ct_stack_push(&vm->stack, ct_make_str(candidate));
    free(candidate);
}

/* string-replace [*, text, old | new] -> [* | text'] (every occurrence) */
static void ct_intrinsic_string_replace(CompileTimeVM *vm) {
    char *repl = ct_strict_pop_string(vm, "string-replace");
    char *old = ct_strict_pop_string(vm, "string-replace");
    char *text = ct_strict_pop_string(vm, "string-replace");
    if (!*old) {
        ct_trace_error(vm, "string-replace: substring to replace must not be empty");
    }
    size_t old_len = strlen(old), repl_len = strlen(repl);
    size_t count = 0;
    for (const char *p = strstr(text, old); p; p = strstr(p + old_len, old)) {
        count++;
    }
    char *out = (char *)xmalloc(strlen(text) + count * repl_len + 1);
    char *w = out;
    const char *r = text;
    for (const char *p = strstr(r, old); p; p = strstr(r, old)) {
        memcpy(w, r, (size_t)(p - r));
        w += p - r;
        memcpy(w, repl, repl_len);
        w += repl_len;
        r = p + old_len;
    }
    strcpy(w, r);
    ct_stack_push(&vm->stack, ct_make_str(out));
    free(out);
    free(text);
    free(old);
    free(repl);
}

/* ---- More data, string and definition words -----------------------------
 * The same words, stack effects and errors as the Python compile-time VM. */

static char *ct_strndup(const char *s, size_t n) {
    char *out = (char *)xmalloc(n + 1);
    memcpy(out, s, n);
    out[n] = '\0';
    return out;
}

typedef struct {
    const void *a;
    const void *b;
} CtPtrPair;

VEC_DECL(CtPtrPairVec, CtPtrPair);

/* Structural, cycle-safe equality (list-find, list-contains?): tokens and
 * syntax compare by lexeme, lists and maps by contents. */
static bool ct_values_equal_rec(CtValue a, CtValue b, CtPtrPairVec *seen) {
    bool a_seq = a.kind == CT_SYNTAX, b_seq = b.kind == CT_SYNTAX;
    if (a_seq || b_seq) {
        if (!(a_seq && b_seq) || a.as.list->items.len != b.as.list->items.len) return false;
        for (size_t i = 0; i < a.as.list->items.len; i++) {
            const char *x = a.as.list->items.data[i].as.token.lexeme;
            const char *y = b.as.list->items.data[i].as.token.lexeme;
            if (strcmp(x ? x : "", y ? y : "") != 0) return false;
        }
        return true;
    }
    if (a.kind == CT_TOKEN || b.kind == CT_TOKEN) {
        if (a.kind != b.kind) return false;
        return strcmp(a.as.token.lexeme ? a.as.token.lexeme : "", b.as.token.lexeme ? b.as.token.lexeme : "") == 0;
    }
    if (a.kind != b.kind) return false;
    switch (a.kind) {
        case CT_NIL: return true;
        case CT_INT: return a.as.i64 == b.as.i64;
        case CT_HANDLE: return a.sub == b.sub && a.as.i64 == b.as.i64;
        case CT_STR: return strcmp(a.as.str ? a.as.str : "", b.as.str ? b.as.str : "") == 0;
        case CT_LIST:
        case CT_MAP: {
            const void *pa = a.kind == CT_LIST ? (const void *)a.as.list : (const void *)a.as.map;
            const void *pb = a.kind == CT_LIST ? (const void *)b.as.list : (const void *)b.as.map;
            for (size_t i = 0; i < seen->len; i++) {
                if (seen->data[i].a == pa && seen->data[i].b == pb) return true;
            }
            CtPtrPair pair = {pa, pb};
            VEC_PUSH(seen, pair);
            if (a.kind == CT_LIST) {
                if (a.as.list->items.len != b.as.list->items.len) return false;
                for (size_t i = 0; i < a.as.list->items.len; i++) {
                    if (!ct_values_equal_rec(a.as.list->items.data[i], b.as.list->items.data[i], seen)) return false;
                }
                return true;
            }
            if (a.as.map->len != b.as.map->len) return false;
            for (size_t i = 0; i < a.as.map->len; i++) {
                CtValue other;
                if (!ct_map_lookup(b.as.map, a.as.map->keys[i], &other)) return false;
                if (!ct_values_equal_rec(a.as.map->values[i], other, seen)) return false;
            }
            return true;
        }
        default: return false;
    }
}

static bool ct_values_equal(CtValue a, CtValue b) {
    CtPtrPairVec seen;
    VEC_INIT(&seen);
    bool eq = ct_values_equal_rec(a, b, &seen);
    free(seen.data);
    return eq;
}

/* list-contains? [*, list | value] -> [* | flag] */
static void ct_intrinsic_list_contains(CompileTimeVM *vm) {
    CtValue needle = ct_pop(vm);
    CtList *list = ct_strict_pop_list(vm, "list-contains?");
    bool found = false;
    for (size_t i = 0; i < list->items.len && !found; i++) {
        found = ct_values_equal(list->items.data[i], needle);
    }
    ct_stack_push(&vm->stack, ct_make_int(found));
}

/* list-find [*, list | value] -> [*, index | found] (-1 0 when absent) */
static void ct_intrinsic_list_find(CompileTimeVM *vm) {
    CtValue needle = ct_pop(vm);
    CtList *list = ct_strict_pop_list(vm, "list-find");
    for (size_t i = 0; i < list->items.len; i++) {
        if (ct_values_equal(list->items.data[i], needle)) {
            ct_stack_push(&vm->stack, ct_make_int((int64_t)i));
            ct_stack_push(&vm->stack, ct_make_int(1));
            return;
        }
    }
    ct_stack_push(&vm->stack, ct_make_int(-1));
    ct_stack_push(&vm->stack, ct_make_int(0));
}

/* list-insert [*, list, index | value] -> [* | list] (index may be the length) */
static void ct_intrinsic_list_insert(CompileTimeVM *vm) {
    CtValue value = ct_pop(vm);
    int64_t index = ct_strict_pop_index(vm, "list-insert");
    CtList *list = ct_strict_pop_list(vm, "list-insert");
    int64_t len = (int64_t)list->items.len;
    if (index < -len || index > len) {
        char *msg = str_printf("list-insert: index %lld out of range for list of length %lld",
                               (long long)index, (long long)len);
        ct_trace_error(vm, msg);
        free(msg);
    }
    size_t at = (size_t)(index < 0 ? index + len : index);
    VEC_PUSH(&list->items, value);   /* grow by one */
    memmove(&list->items.data[at + 1], &list->items.data[at], (list->items.len - 1 - at) * sizeof(CtValue));
    list->items.data[at] = value;
    ct_stack_push(&vm->stack, ct_make_list(list));
}

/* list-remove [*, list | index] -> [*, list | value] */
static void ct_intrinsic_list_remove(CompileTimeVM *vm) {
    int64_t index = ct_strict_pop_index(vm, "list-remove");
    CtList *list = ct_strict_pop_list(vm, "list-remove");
    size_t at = ct_checked_index(vm, "list-remove", list, index);
    CtValue value = list->items.data[at];
    memmove(&list->items.data[at], &list->items.data[at + 1], (list->items.len - at - 1) * sizeof(CtValue));
    list->items.len--;
    ct_stack_push(&vm->stack, ct_make_list(list));
    ct_stack_push(&vm->stack, value);
}

/* A Python slice bound: negative counts from the end, then clamped. */
static size_t ct_slice_bound(int64_t index, size_t len) {
    if (index < 0) {
        index += (int64_t)len;
        if (index < 0) index = 0;
    }
    return (size_t)index > len ? len : (size_t)index;
}

/* list-slice [*, list, start | end] -> [* | new-list] */
static void ct_intrinsic_list_slice(CompileTimeVM *vm) {
    int64_t end = ct_strict_pop_index(vm, "list-slice");
    int64_t start = ct_strict_pop_index(vm, "list-slice");
    CtList *list = ct_strict_pop_list(vm, "list-slice");
    size_t from = ct_slice_bound(start, list->items.len);
    size_t to = ct_slice_bound(end, list->items.len);
    CtList *out = ct_list_new();
    for (size_t i = from; i < to; i++) {
        VEC_PUSH(&out->items, list->items.data[i]);
    }
    ct_stack_push(&vm->stack, ct_make_list(out));
}

static CtValue ct_deep_clone(CtValue value, CtPtrPairVec *memo) {
    if (value.kind != CT_LIST && value.kind != CT_MAP) {
        return value;
    }
    const void *src = value.kind == CT_LIST ? (const void *)value.as.list : (const void *)value.as.map;
    for (size_t i = 0; i < memo->len; i++) {
        if (memo->data[i].a == src) {
            return value.kind == CT_LIST ? ct_make_list((CtList *)memo->data[i].b)
                                         : ct_make_map((CtMap *)memo->data[i].b);
        }
    }
    if (value.kind == CT_LIST) {
        CtList *copy = ct_list_new();
        CtPtrPair pair = {src, copy};
        VEC_PUSH(memo, pair);
        for (size_t i = 0; i < value.as.list->items.len; i++) {
            VEC_PUSH(&copy->items, ct_deep_clone(value.as.list->items.data[i], memo));
        }
        return ct_make_list(copy);
    }
    CtMap *copy = ct_map_new();
    CtPtrPair pair = {src, copy};
    VEC_PUSH(memo, pair);
    for (size_t i = 0; i < value.as.map->len; i++) {
        ct_map_put(copy, value.as.map->keys[i], ct_deep_clone(value.as.map->values[i], memo));
    }
    return ct_make_map(copy);
}

/* list-deep-clone [* | list] -> [* | new-list] (nested lists and maps copied) */
static void ct_intrinsic_list_deep_clone(CompileTimeVM *vm) {
    CtList *list = ct_strict_pop_list(vm, "list-deep-clone");
    CtPtrPairVec memo;
    VEC_INIT(&memo);
    CtValue out = ct_deep_clone(ct_make_list(list), &memo);
    free(memo.data);
    ct_stack_push(&vm->stack, out);
}

/* map-clone [* | map] -> [* | new-map] (shallow) */
static void ct_intrinsic_map_clone(CompileTimeVM *vm) {
    CtMap *map = ct_strict_pop_map(vm, "map-clone");
    ct_stack_push(&vm->stack, ct_make_map(ct_map_copy(map)));
}

/* map-delete [*, map | key] -> [*, map | existed] (the order of the rest is kept) */
static void ct_intrinsic_map_delete(CompileTimeVM *vm) {
    CtValue key = ct_pop(vm);
    CtMap *map = ct_strict_pop_map(vm, "map-delete");
    ct_check_map_key(vm, "map-delete", key);
    char *encoded = ct_map_encode_key(key);
    long found = ct_map_find(map, encoded);
    free(encoded);
    if (found >= 0) {
        size_t at = (size_t)found;
        memmove(&map->keys[at], &map->keys[at + 1], (map->len - at - 1) * sizeof(CtValue));
        memmove(&map->values[at], &map->values[at + 1], (map->len - at - 1) * sizeof(CtValue));
        map->len--;
        strmap_init(&map->index);
        for (size_t i = 0; i < map->len; i++) {
            char *k = ct_map_encode_key(map->keys[i]);
            strmap_set(&map->index, k, (void *)(uintptr_t)(i + 1));
            free(k);
        }
    }
    ct_stack_push(&vm->stack, ct_make_map(map));
    ct_stack_push(&vm->stack, ct_make_int(found >= 0));
}

/* map-merge [*, target | source] -> [* | target] (source's entries win) */
static void ct_intrinsic_map_merge(CompileTimeVM *vm) {
    CtMap *source = ct_strict_pop_map(vm, "map-merge");
    CtMap *target = ct_strict_pop_map(vm, "map-merge");
    if (source != target) {
        size_t count = source->len;
        for (size_t i = 0; i < count; i++) {
            ct_map_put(target, source->keys[i], source->values[i]);
        }
    }
    ct_stack_push(&vm->stack, ct_make_map(target));
}

/* string-join [*, list | separator] -> [* | string] (every item a string) */
static void ct_intrinsic_string_join(CompileTimeVM *vm) {
    char *sep = ct_strict_pop_string(vm, "string-join");
    CtList *list = ct_strict_pop_list(vm, "string-join");
    size_t sep_len = strlen(sep), total = 1;
    for (size_t i = 0; i < list->items.len; i++) {
        CtValue item = list->items.data[i];
        if (item.kind != CT_STR) {
            char *msg = str_printf("string-join: element %zu is %s, expected string "
                                   "(convert integers with int>string)", i, ct_kind_name(item.kind));
            ct_trace_error(vm, msg);
            free(msg);
        }
        total += strlen(item.as.str ? item.as.str : "") + sep_len;
    }
    char *out = (char *)xmalloc(total);
    char *w = out;
    for (size_t i = 0; i < list->items.len; i++) {
        if (i) {
            memcpy(w, sep, sep_len);
            w += sep_len;
        }
        const char *s = list->items.data[i].as.str ? list->items.data[i].as.str : "";
        size_t n = strlen(s);
        memcpy(w, s, n);
        w += n;
    }
    *w = '\0';
    ct_stack_push(&vm->stack, ct_make_str(out));
    free(out);
    free(sep);
}

/* string-split [*, text | separator] -> [* | list] (separator not empty) */
static void ct_intrinsic_string_split(CompileTimeVM *vm) {
    char *sep = ct_strict_pop_string(vm, "string-split");
    char *text = ct_strict_pop_string(vm, "string-split");
    if (!*sep) {
        ct_trace_error(vm, "string-split: separator must not be empty");
    }
    size_t sep_len = strlen(sep);
    CtList *out = ct_list_new();
    const char *r = text;
    for (const char *p = strstr(r, sep); p; p = strstr(r, sep)) {
        char *part = ct_strndup(r, (size_t)(p - r));
        VEC_PUSH(&out->items, ct_make_str(part));
        free(part);
        r = p + sep_len;
    }
    VEC_PUSH(&out->items, ct_make_str(r));
    ct_stack_push(&vm->stack, ct_make_list(out));
    free(text);
    free(sep);
}

/* string-strip [* | text] -> [* | text'] (L2 white space at both ends) */
static void ct_intrinsic_string_strip(CompileTimeVM *vm) {
    char *text = ct_strict_pop_string(vm, "string-strip");
    const unsigned char *start = (const unsigned char *)text;
    const unsigned char *end = start + strlen(text);
    while (start < end) {
        const unsigned char *next = start;
        if (!l2_is_whitespace_cp(utf8_next(&next))) break;
        start = next;
    }
    const unsigned char *last_end = start;
    for (const unsigned char *p = start; p < end;) {
        if (!l2_is_whitespace_cp(utf8_next(&p))) last_end = p;
    }
    char *out = ct_strndup((const char *)start, (size_t)(last_end - start));
    ct_stack_push(&vm->stack, ct_make_str(out));
    free(out);
    free(text);
}

static void ct_string_case(CompileTimeVM *vm, const char *word, bool upper) {
    char *text = ct_strict_pop_string(vm, word);
    for (char *p = text; *p; p++) {
        if (upper && *p >= 'a' && *p <= 'z') *p = (char)(*p - 'a' + 'A');
        else if (!upper && *p >= 'A' && *p <= 'Z') *p = (char)(*p - 'A' + 'a');
    }
    ct_stack_push(&vm->stack, ct_make_str(text));
    free(text);
}

/* string-lower / string-upper [* | text] -> [* | text'] (ASCII letters only) */
static void ct_intrinsic_string_lower(CompileTimeVM *vm) { ct_string_case(vm, "string-lower", false); }
static void ct_intrinsic_string_upper(CompileTimeVM *vm) { ct_string_case(vm, "string-upper", true); }

/* string-utf8-length [* | text] -> [* | bytes] */
static void ct_intrinsic_string_utf8_length(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_STR) {
        char *msg = str_printf("string-utf8-length expects a string, got %s", ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
        free(msg);
    }
    ct_stack_push(&vm->stack, ct_make_int((int64_t)strlen(v.as.str ? v.as.str : "")));
}

/* static-assert [* | condition] -> [*] (fails the compile when it is 0) */
static void ct_intrinsic_static_assert(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_INT) {
        char *msg = str_printf("static-assert expects a boolean or integer condition, got %s", ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
        free(msg);
    }
    if (!v.as.i64) {
        if (g_ct_op_loc) {
            const char *path = g_ct_op_loc->full_path ? g_ct_op_loc->full_path : g_ct_op_loc->path;
            char *absolute = path ? realpath(path, NULL) : NULL;
            char *msg = str_printf("static assertion failed at %s:%d:%d", absolute ? absolute : path, g_ct_op_loc->line,
                                   g_ct_op_loc->column + 1);
            ct_trace_error(vm, msg);
        }
        ct_trace_error(vm, "static assertion failed");
    }
}

/* token? [* | value] -> [* | flag] */
static void ct_intrinsic_tokenp(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    ct_stack_push(&vm->stack, ct_make_int(v.kind == CT_TOKEN));
}

/* A growable string for repr. */
typedef struct {
    char *data;
    size_t len;
    size_t cap;
} CtText;

static void ct_text_put(CtText *t, const char *s, size_t n) {
    if (t->len + n + 1 > t->cap) {
        size_t cap = t->cap ? t->cap * 2 : 64;
        while (cap < t->len + n + 1) cap *= 2;
        t->data = (char *)xrealloc(t->data, cap);
        t->cap = cap;
    }
    memcpy(t->data + t->len, s, n);
    t->len += n;
    t->data[t->len] = '\0';
}

static void ct_text_puts(CtText *t, const char *s) { ct_text_put(t, s, strlen(s)); }

/* A JSON string literal, non-ASCII as \u escapes (Python's ensure_ascii). */
static void ct_text_json_string(CtText *t, const char *s) {
    ct_text_puts(t, "\"");
    for (const unsigned char *p = (const unsigned char *)s; *p;) {
        unsigned char c = *p;
        char buf[16];
        if (c >= 0x80) {
            uint32_t cp = utf8_next(&p);
            if (cp >= 0x10000) {
                cp -= 0x10000;
                snprintf(buf, sizeof buf, "\\u%04x\\u%04x", 0xD800 + (cp >> 10), 0xDC00 + (cp & 0x3FF));
            } else {
                snprintf(buf, sizeof buf, "\\u%04x", cp);
            }
            ct_text_puts(t, buf);
            continue;
        }
        p++;
        switch (c) {
            case '"': ct_text_puts(t, "\\\""); break;
            case '\\': ct_text_puts(t, "\\\\"); break;
            case '\n': ct_text_puts(t, "\\n"); break;
            case '\r': ct_text_puts(t, "\\r"); break;
            case '\t': ct_text_puts(t, "\\t"); break;
            case '\b': ct_text_puts(t, "\\b"); break;
            case '\f': ct_text_puts(t, "\\f"); break;
            default:
                if (c < 0x20) {
                    snprintf(buf, sizeof buf, "\\u%04x", c);
                    ct_text_puts(t, buf);
                } else {
                    ct_text_put(t, (const char *)&c, 1);
                }
        }
    }
    ct_text_puts(t, "\"");
}

/* A map key as Python's str() shows it. */
static char *ct_repr_key(CtValue key) {
    switch (key.kind) {
        case CT_STR: return str_dup(key.as.str ? key.as.str : "");
        case CT_INT: return str_printf("%lld", (long long)key.as.i64);
        case CT_TOKEN: return str_dup(key.as.token.lexeme ? key.as.token.lexeme : "");
        default: return str_dup("None");
    }
}

static int ct_repr_key_cmp(const void *a, const void *b) {
    return strcmp(*(char *const *)a, *(char *const *)b);
}

static void ct_repr_value(CtText *t, CtValue v, int depth) {
    char buf[32];
    if (depth > 200) {
        ct_text_puts(t, "\"...\"");
        return;
    }
    switch (v.kind) {
        case CT_NIL: ct_text_puts(t, "null"); return;
        case CT_INT:
            snprintf(buf, sizeof buf, "%lld", (long long)v.as.i64);
            ct_text_puts(t, buf);
            return;
        case CT_HANDLE: {
            char *text = str_printf("<%s %lld>", v.sub == CT_HANDLE_REWRITE ? "RewriteHandle"
                                                 : v.sub == CT_HANDLE_TOKEN_HOOK ? "TokenHookHandle" : "DefinitionHandle",
                                    (long long)v.as.i64);
            ct_text_json_string(t, text);
            free(text);
            return;
        }
        case CT_STR: ct_text_json_string(t, v.as.str ? v.as.str : ""); return;
        case CT_TOKEN: ct_text_json_string(t, v.as.token.lexeme ? v.as.token.lexeme : ""); return;
        case CT_SYNTAX: {
            CtText inner = {0};
            ct_text_puts(&inner, "`");
            for (size_t i = 0; i < v.as.list->items.len; i++) {
                if (i) ct_text_puts(&inner, " ");
                const char *lx = v.as.list->items.data[i].as.token.lexeme;
                ct_text_puts(&inner, lx ? lx : "");
            }
            ct_text_puts(&inner, "`");
            ct_text_json_string(t, inner.data);
            free(inner.data);
            return;
        }
        case CT_LIST:
            ct_text_puts(t, "[");
            for (size_t i = 0; i < v.as.list->items.len; i++) {
                if (i) ct_text_puts(t, ",");
                ct_repr_value(t, v.as.list->items.data[i], depth + 1);
            }
            ct_text_puts(t, "]");
            return;
        case CT_MAP: {
            /* Keys as strings, sorted (json.dumps sort_keys); a later key
             * with the same text replaces an earlier one, as in a dict. */
            size_t n = v.as.map->len;
            char **keys = (char **)xmalloc((n ? n : 1) * sizeof(char *));
            size_t *order = (size_t *)xmalloc((n ? n : 1) * sizeof(size_t));
            size_t kept = 0;
            for (size_t i = 0; i < n; i++) {
                char *k = ct_repr_key(v.as.map->keys[i]);
                size_t j = 0;
                while (j < kept && strcmp(keys[j], k) != 0) j++;
                if (j < kept) {
                    free(keys[j]);
                    keys[j] = k;
                    order[j] = i;
                } else {
                    keys[kept] = k;
                    order[kept] = i;
                    kept++;
                }
            }
            /* sort indexes by key text */
            for (size_t i = 1; i < kept; i++) {
                for (size_t j = i; j > 0 && strcmp(keys[j - 1], keys[j]) > 0; j--) {
                    char *tk = keys[j]; keys[j] = keys[j - 1]; keys[j - 1] = tk;
                    size_t to = order[j]; order[j] = order[j - 1]; order[j - 1] = to;
                }
            }
            ct_text_puts(t, "{");
            for (size_t i = 0; i < kept; i++) {
                if (i) ct_text_puts(t, ",");
                ct_text_json_string(t, keys[i]);
                ct_text_puts(t, ":");
                ct_repr_value(t, v.as.map->values[order[i]], depth + 1);
                free(keys[i]);
            }
            ct_text_puts(t, "}");
            free(keys);
            free(order);
            return;
        }
    }
}

/* repr [* | value] -> [* | string] (compact JSON, map keys sorted) */
static void ct_intrinsic_repr(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    CtText t = {0};
    ct_text_puts(&t, "");
    ct_repr_value(&t, v, 0);
    ct_stack_push(&vm->stack, ct_make_str(t.data));
    free(t.data);
}

static char *ct_pop_definition_string(CompileTimeVM *vm, const char *word, const char *what) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_STR) {
        char *msg = str_printf("%s expects a string %s, got %s", word, what, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
        free(msg);
    }
    if (strcmp(what, "name") == 0 && !*v.as.str) {
        char *msg = str_printf("%s: definition name must not be empty", word);
        ct_trace_error(vm, msg);
        free(msg);
    }
    return v.as.str;
}

/* ct-definition-exists? [* | name] -> [* | flag] */
static void ct_intrinsic_definition_exists(CompileTimeVM *vm) {
    const char *name = ct_pop_definition_string(vm, "ct-definition-exists?", "name");
    /* As the Python compiler: a registered candidate or a built-in; a
     * definition still being parsed is not visible yet. */
    CandList *list = cand_list(vm->dictionary, name, false);
    Word *word = dictionary_lookup(vm->dictionary, name);
    bool exists = list && list->len;
    if (!exists && word) {
        Parser *parser = vm->parser;
        bool in_progress = parser && ((parser->current_def && word->definition == parser->current_def)
                                      || (parser->macro_body.active && parser->macro_body.name
                                          && strcmp(parser->macro_body.name, name) == 0));
        exists = !in_progress;
    }
    ct_stack_push(&vm->stack, ct_make_int(exists));
}

/* The dictionary's names starting with `prefix`, sorted. */
static void ct_push_definition_names(CompileTimeVM *vm, const char *prefix) {
    StrMap *words = &vm->dictionary->words;
    size_t plen = strlen(prefix);
    char **names = (char **)xmalloc((words->len ? words->len : 1) * sizeof(char *));
    size_t n = 0;
    for (size_t i = 0; i < words->cap; i++) {
        const char *key = words->keys[i];
        if (key && words->values[i] && key[0] != '\001' && strncmp(key, prefix, plen) == 0) {
            names[n++] = (char *)key;
        }
    }
    qsort(names, n, sizeof(char *), ct_repr_key_cmp);
    CtList *out = ct_list_new();
    for (size_t i = 0; i < n; i++) {
        VEC_PUSH(&out->items, ct_make_str(names[i]));
    }
    free(names);
    ct_stack_push(&vm->stack, ct_make_list(out));
}

/* ct-definition-list-names [*] -> [* | list] */
static void ct_intrinsic_definition_list_names(CompileTimeVM *vm) {
    ct_push_definition_names(vm, "");
}

/* ct-definition-list-names-prefix [* | prefix] -> [* | list] */
static void ct_intrinsic_definition_list_names_prefix(CompileTimeVM *vm) {
    const char *prefix = ct_pop_definition_string(vm, "ct-definition-list-names-prefix", "prefix");
    ct_push_definition_names(vm, prefix);
}

/* ---- Parser slices, token pieces and macro records -------------------- */

/* lexeme [* | token-or-string] -> [* | string] */
static void ct_intrinsic_lexeme(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind == CT_TOKEN) {
        ct_stack_push(&vm->stack, ct_make_str(v.as.token.lexeme ? v.as.token.lexeme : ""));
    } else if (v.kind == CT_STR) {
        ct_stack_push(&vm->stack, v);
    } else {
        char *msg = str_printf("lexeme expects a token or a string, got %s", ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
}

/* The byte offset of code point `index` in `text`. */
static size_t utf8_offset_of(const char *text, int64_t index) {
    const unsigned char *p = (const unsigned char *)text;
    for (int64_t i = 0; i < index && *p; i++) {
        utf8_next(&p);
    }
    return (size_t)(p - (const unsigned char *)text);
}

/* token-slice [*, token, start | end] -> [* | token]: code points [start, end) */
static void ct_intrinsic_token_slice(CompileTimeVM *vm) {
    CtValue end = ct_pop(vm);
    CtValue start = ct_pop(vm);
    Token token = ct_strict_pop_token(vm, "token-slice");
    if (start.kind != CT_INT || end.kind != CT_INT) {
        ct_trace_error(vm, "token-slice: start and end must be integers");
    }
    const char *lexeme = token.lexeme ? token.lexeme : "";
    int64_t length = (int64_t)utf8_codepoint_count(lexeme);
    if (!(0 <= start.as.i64 && start.as.i64 < end.as.i64 && end.as.i64 <= length)) {
        char *msg = str_printf("token-slice: [%lld, %lld) is not a non-empty range of '%s'",
                               (long long)start.as.i64, (long long)end.as.i64, lexeme);
        ct_trace_error(vm, msg);
    }
    size_t from = utf8_offset_of(lexeme, start.as.i64);
    size_t to = utf8_offset_of(lexeme, end.as.i64);
    Token piece = token;
    piece.lexeme = ct_strndup(lexeme + from, to - from);
    piece.column = token.column + (int)start.as.i64;
    piece.start = token.start + (int)from;
    piece.end = token.start + (int)to;
    ct_stack_push(&vm->stack, ct_make_token(piece));
}

/* ct-parser-tail [*] -> [* | list]: the tokens not read yet */
static void ct_intrinsic_parser_tail(CompileTimeVM *vm) {
    Parser *parser = vm->parser;
    parser_tokenize_all(parser);
    CtList *out = ct_list_new();
    for (size_t i = parser->pos; i < parser->tokens.len; i++) {
        ct_list_push_token(out, parser->tokens.data[i]);
    }
    ct_stack_push(&vm->stack, ct_make_list(out));
}

static size_t ct_pop_position(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    Parser *parser = vm->parser;
    if (v.kind != CT_INT) {
        char *msg = str_printf("%s expects an integer position, got %s", word, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    if (v.as.i64 < 0 || (size_t)v.as.i64 > parser->tokens.len) {
        char *msg = str_printf("%s: position %lld is outside the token stream [0, %zu]", word,
                               (long long)v.as.i64, parser->tokens.len);
        ct_trace_error(vm, msg);
    }
    return (size_t)v.as.i64;
}

/* ct-parser-slice [*, start | end] -> [* | list]: tokens [start, end) */
static void ct_intrinsic_parser_slice(CompileTimeVM *vm) {
    parser_tokenize_all(vm->parser);
    size_t end = ct_pop_position(vm, "ct-parser-slice");
    size_t start = ct_pop_position(vm, "ct-parser-slice");
    size_t lo = start <= end ? start : end;
    size_t hi = start <= end ? end : start;
    CtList *out = ct_list_new();
    for (size_t i = lo; i < hi; i++) {
        ct_list_push_token(out, vm->parser->tokens.data[i]);
    }
    ct_stack_push(&vm->stack, ct_make_list(out));
}

/* ct-parser-expected [* | lexeme-or-list] -> [*, token | 1] or [*, nil | 0]:
 * the next token, without consuming it, when it is one of those expected. */
static void ct_intrinsic_parser_expected(CompileTimeVM *vm) {
    CtValue expected = ct_pop(vm);
    CtValue *items = &expected;
    size_t count = 1;
    if (expected.kind == CT_LIST) {
        items = expected.as.list->items.data;
        count = expected.as.list->items.len;
        if (!count) {
            ct_trace_error(vm, "ct-parser-expected: expected list must not be empty");
        }
    }
    for (size_t i = 0; i < count; i++) {
        const char *text = items[i].kind == CT_TOKEN ? items[i].as.token.lexeme
                         : items[i].kind == CT_STR ? items[i].as.str : NULL;
        if (!text) {
            char *msg = str_printf("ct-parser-expected expects a string, token, or list of them, got %s",
                                   ct_kind_name(items[i].kind));
            ct_trace_error(vm, msg);
        }
        if (!*text) {
            ct_trace_error(vm, "ct-parser-expected: expected lexeme must not be empty");
        }
    }
    Token next = parser_peek_token(vm->parser);
    for (size_t i = 0; next.lexeme && i < count; i++) {
        const char *text = items[i].kind == CT_TOKEN ? items[i].as.token.lexeme : items[i].as.str;
        if (strcmp(text, next.lexeme) == 0) {
            ct_stack_push(&vm->stack, ct_make_token(next));
            ct_stack_push(&vm->stack, ct_make_int(1));
            return;
        }
    }
    ct_stack_push(&vm->stack, ct_make_nil());
    ct_stack_push(&vm->stack, ct_make_int(0));
}

/* ct-parser-error-at [*, message, line | column] -> (does not return) */
static void ct_intrinsic_parser_error_at(CompileTimeVM *vm) {
    CtValue column = ct_pop(vm);
    CtValue line = ct_pop(vm);
    char *message = ct_pop_str(vm);
    if (line.kind != CT_INT || column.kind != CT_INT) {
        char *msg = str_printf("ct-parser-error-at: line and column must be integers, got %s and %s",
                               ct_kind_name(line.kind), ct_kind_name(column.kind));
        ct_trace_error(vm, msg);
    }
    if (line.as.i64 < 1 || column.as.i64 < 1) {
        char *msg = str_printf("ct-parser-error-at: line and column are 1-based, got %lld:%lld",
                               (long long)line.as.i64, (long long)column.as.i64);
        ct_trace_error(vm, msg);
    }
    if (g_cli_diagnostics) {
        /* At that line and column of the file being parsed. */
        fprintf(stderr, "[error] %s\n", message);
        ct_raise_notes(vm);
        if (vm->parser && vm->parser->has_last_token) {
            g_diag_at = vm->parser->last_token;
            g_diag_at_set = true;
            g_diag_line = (int)line.as.i64;
            g_diag_column = (int)column.as.i64;
        }
    } else {
        fprintf(stderr, "[error] %s (at %lld:%lld)\n", message, (long long)line.as.i64, (long long)column.as.i64);
    }
    free(message);
    g_pending_error_code = "ct-parser-error-raised";
    exit(1);
}

/* A general macro's record: {"parameters", "body", "metadata"}. */
static CtValue ct_macro_record(Word *word) {
    CtMap *record = ct_map_new();
    CtList *params = ct_list_new();
    for (int i = 0; i < word->macro_param_count; i++) {
        VEC_PUSH(&params->items, ct_make_str(word->macro_params[i]));
    }
    CtList *body = ct_list_new();
    if (word->macro_tokens) {
        for (size_t i = 0; i < word->macro_tokens->len; i++) {
            ct_list_push_token(body, word->macro_tokens->data[i]);
        }
    }
    CtPtrPairVec memo;
    VEC_INIT(&memo);
    CtValue metadata = word->macro_metadata ? ct_deep_clone(ct_make_map(word->macro_metadata), &memo)
                                            : ct_make_map(ct_map_new());
    free(memo.data);
    ct_map_put(record, ct_str_key("parameters"), ct_make_list(params));
    ct_map_put(record, ct_str_key("body"), ct_make_syntax(body));
    ct_map_put(record, ct_str_key("metadata"), metadata);
    return ct_make_map(record);
}

/* ct-macro-get-by-name [* | name] -> [*, record | 1] or [*, nil | 0] */
static void ct_intrinsic_macro_get_by_name(CompileTimeVM *vm) {
    const char *name = ct_pop_definition_string(vm, "ct-macro-get-by-name", "name");
    Word *word = dictionary_lookup(vm->dictionary, name);
    if (!word || !word->macro_body) {
        ct_stack_push(&vm->stack, ct_make_nil());
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    ct_stack_push(&vm->stack, ct_macro_record(word));
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* Compile a macro's body again from tokens, as `macro name (params) body ;`
 * would: the parser runs on the body's tokens alone, then carries on. */
/* A nested parse is about to run on its own token list: the outermost one
 * is kept where compile-error recovery can put it back. */
static void parser_enter_nested_tokens(Parser *parser) {
    if (parser->nested_tokens++ == 0) {
        parser->outer_tokens = parser->tokens;
        parser->outer_exhausted = parser->tokenizer_exhausted;
    }
}

static void parser_recompile_macro(Parser *parser, Word *word, char **params, int param_count, CtList *body) {
    TokenVec saved_tokens = parser->tokens;
    size_t saved_pos = parser->pos;
    bool saved_exhausted = parser->tokenizer_exhausted;
    Definition *saved_def = parser->current_def;
    size_t saved_control = parser->control_len;
    Token saved_last = parser->last_token;
    bool saved_has_last = parser->has_last_token;
    __typeof__(parser->macro_body) saved_macro = parser->macro_body;

    TokenVec tokens;
    VEC_INIT(&tokens);
    for (size_t i = 0; i < body->items.len; i++) {
        VEC_PUSH(&tokens, body->items.data[i].as.token);
    }
    Token end = token_copy_with(body->items.len ? &body->items.data[body->items.len - 1].as.token : NULL, ";");
    VEC_PUSH(&tokens, end);
    parser_enter_nested_tokens(parser);
    parser->tokens = tokens;
    parser->pos = 0;
    parser->tokenizer_exhausted = true;

    Definition *def = (Definition *)xmalloc(sizeof(Definition));
    memset(def, 0, sizeof(Definition));
    def->name = str_dup(word->name);
    VEC_INIT(&def->body);
    def->compile_only = true;
    def->terminator = str_dup(";");
    parser->current_def = def;
    parser->macro_body.active = true;
    parser->macro_body.priority = word->priority;
    parser->macro_body.name = str_dup(word->name);
    parser->macro_body.params = params;
    parser->macro_body.param_count = param_count;
    parser->macro_body.control_depth = parser->control_len;
    parser->macro_body.def = def;
    parser->macro_body.token_start = 0;
    parser->macro_body.start_token = word->def_token;
    parser_run_loop(parser);
    if (parser->macro_body.active) {
        fprintf(stderr, "[error] ct-macro-set: the body of macro '%s' does not end where it should\n", word->name);
        exit(1);
    }

    parser->tokens = saved_tokens;
    parser->pos = saved_pos;
    parser->tokenizer_exhausted = saved_exhausted;
    parser->nested_tokens--;
    parser->current_def = saved_def;
    parser->control_len = saved_control;
    parser->last_token = saved_last;
    parser->has_last_token = saved_has_last;
    parser->macro_body = saved_macro;
}

/* ct-macro-set-by-name [*, name | patch] -> [* | ok]: the patch map sets any
 * of "parameters" (a list of names), "body" (a Syntax value), "metadata". */
static void ct_intrinsic_macro_set_by_name(CompileTimeVM *vm) {
    const char *word_name = "ct-macro-set-by-name";
    CtMap *patch = ct_strict_pop_map(vm, word_name);
    CtValue params_v = ct_make_nil(), body_v = ct_make_nil(), meta_v = ct_make_nil();
    bool has_params = false, has_body = false, has_meta = false;
    for (size_t i = 0; i < patch->len; i++) {
        CtValue key = patch->keys[i];
        CtValue value = patch->values[i];
        const char *k = key.kind == CT_STR ? key.as.str : "";
        if (key.kind == CT_STR && strcmp(k, "parameters") == 0) {
            if (value.kind != CT_LIST) {
                ct_trace_error(vm, "ct-macro-set-by-name: parameters must be a list of strings");
            }
            for (size_t j = 0; j < value.as.list->items.len; j++) {
                CtValue p = value.as.list->items.data[j];
                if (p.kind != CT_STR) {
                    ct_trace_error(vm, "ct-macro-set-by-name: parameters must be a list of strings");
                }
                if (!l2_is_identifier(p.as.str)) {
                    char *msg = str_printf("ct-macro-set-by-name: invalid parameter name '%s'", p.as.str);
                    ct_trace_error(vm, msg);
                }
                for (size_t q = 0; q < j; q++) {
                    if (strcmp(value.as.list->items.data[q].as.str, p.as.str) == 0) {
                        ct_trace_error(vm, "ct-macro-set-by-name: duplicate parameter names");
                    }
                }
            }
            params_v = value;
            has_params = true;
        } else if (key.kind == CT_STR && strcmp(k, "body") == 0) {
            if (value.kind != CT_SYNTAX) {
                ct_trace_error(vm, "ct-macro-set-by-name: body must be a Syntax value");
            }
            body_v = value;
            has_body = true;
        } else if (key.kind == CT_STR && strcmp(k, "metadata") == 0) {
            if (value.kind != CT_MAP) {
                ct_trace_error(vm, "ct-macro-set-by-name: metadata must be a map with string keys");
            }
            for (size_t j = 0; j < value.as.map->len; j++) {
                if (value.as.map->keys[j].kind != CT_STR) {
                    ct_trace_error(vm, "ct-macro-set-by-name: metadata must be a map with string keys");
                }
            }
            meta_v = value;
            has_meta = true;
        } else {
            char *shown = ct_repr_key(key);
            char *msg = str_printf("ct-macro-set-by-name: unknown or read-only macro field '%s'", shown);
            ct_trace_error(vm, msg);
        }
    }
    const char *name = ct_pop_definition_string(vm, word_name, "name");
    Word *word = dictionary_lookup(vm->dictionary, name);
    if (!word) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    if (!word->macro_body) {
        char *msg = str_printf("ct-macro-set-by-name: '%s' is not a macro", name);
        ct_trace_error(vm, msg);
    }
    if (has_meta) {
        CtPtrPairVec memo;
        VEC_INIT(&memo);
        word->macro_metadata = ct_deep_clone(meta_v, &memo).as.map;
        free(memo.data);
    }
    if (has_params || has_body) {
        char **params = word->macro_params;
        int param_count = word->macro_param_count;
        if (has_params) {
            param_count = (int)params_v.as.list->items.len;
            params = param_count ? (char **)xmalloc((size_t)param_count * sizeof(char *)) : NULL;
            for (int i = 0; i < param_count; i++) {
                params[i] = str_dup(params_v.as.list->items.data[i].as.str);
            }
        }
        CtList *body = has_body ? body_v.as.list : ct_list_new();
        if (!has_body && word->macro_tokens) {
            for (size_t i = 0; i < word->macro_tokens->len; i++) {
                ct_list_push_token(body, word->macro_tokens->data[i]);
            }
        }
        parser_recompile_macro(vm->parser, word, params, param_count, body);
    }
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ---- `match` at run time ---------------------------------------------- */

static bool l2_is_int_lexeme(const char *lexeme) {
    int64_t value;
    size_t n = strlen(lexeme);
    return n && !isspace((unsigned char)lexeme[0]) && !isspace((unsigned char)lexeme[n - 1])
           && l2_parse_int(lexeme, &value);
}

/* [+-]?(\d+\.\d*|\.\d+)([eE][+-]?\d+)? */
static bool l2_is_float_lexeme(const char *s) {
    if (*s == '+' || *s == '-') s++;
    const char *p = s;
    size_t before = 0, after = 0;
    while (isdigit((unsigned char)*p)) { p++; before++; }
    if (*p != '.') return false;
    p++;
    while (isdigit((unsigned char)*p)) { p++; after++; }
    if (!before && !after) return false;
    if (*p == 'e' || *p == 'E') {
        p++;
        if (*p == '+' || *p == '-') p++;
        if (!isdigit((unsigned char)*p)) return false;
        while (isdigit((unsigned char)*p)) p++;
    }
    return *p == '\0';
}

static bool ct_match_kind(const char *lexeme, const char *constraint) {
    if (strcmp(constraint, "any") == 0) return true;
    if (strcmp(constraint, "ident") == 0) return l2_is_identifier(lexeme);
    size_t n = strlen(lexeme);
    bool is_int = l2_is_int_lexeme(lexeme);
    bool is_float = !is_int && l2_is_float_lexeme(lexeme);
    bool is_string = n >= 2 && lexeme[0] == '"' && lexeme[n - 1] == '"';
    bool is_char = n >= 3 && lexeme[0] == '\'' && lexeme[n - 1] == '\'';
    if (strcmp(constraint, "int") == 0) return is_int;
    if (strcmp(constraint, "float") == 0) return is_float;
    if (strcmp(constraint, "number") == 0) return is_int || is_float;
    if (strcmp(constraint, "string") == 0) return is_string;
    if (strcmp(constraint, "char") == 0) return is_char;
    if (strcmp(constraint, "literal") == 0) return is_int || is_float || is_string || is_char;
    return false;
}

/* The input value at token index *index, without consuming it: a token, or
 * a whole backtick quotation as one Syntax value; advances *index past it. */
static bool ct_match_read_value(Parser *parser, size_t *index, CtValue *out) {
    ensure_tokens(parser, *index);
    if (*index >= parser->tokens.len) return false;
    Token tok = parser->tokens.data[*index];
    if (strcmp(tok.lexeme, "`") != 0) {
        *out = ct_make_token(tok);
        (*index)++;
        return true;
    }
    CtList *list = ct_list_new();
    for (size_t i = *index + 1;; i++) {
        ensure_tokens(parser, i);
        if (i >= parser->tokens.len) return false;          /* unterminated */
        Token inner = parser->tokens.data[i];
        if (strcmp(inner.lexeme, "`") == 0) {
            *index = i + 1;
            break;
        }
        if (strcmp(inner.lexeme, "\\`") == 0) inner = token_copy_with(&inner, "`");
        else if (strcmp(inner.lexeme, "\\\\") == 0) inner = token_copy_with(&inner, "\\");
        else if (inner.lexeme[0] == '\\' && inner.lexeme[1] == '$') inner = token_copy_with(&inner, inner.lexeme + 1);
        ct_list_push_token(list, inner);
    }
    *out = ct_make_syntax(list);
    return true;
}

/* Bind names to values on top of the bindings in force (until MATCH_LEAVE). */
static void ct_match_enter(CompileTimeVM *vm, char **names, CtValue *values, size_t count) {
    if (vm->match_saved_len + 1 > vm->match_saved_cap) {
        vm->match_saved_cap = vm->match_saved_cap ? vm->match_saved_cap * 2 : 8;
        vm->match_saved_names = xrealloc(vm->match_saved_names, vm->match_saved_cap * sizeof(char **));
        vm->match_saved_values = xrealloc(vm->match_saved_values, vm->match_saved_cap * sizeof(CtValue *));
        vm->match_saved_lens = xrealloc(vm->match_saved_lens, vm->match_saved_cap * sizeof(size_t));
    }
    vm->match_saved_names[vm->match_saved_len] = vm->binding_names;
    vm->match_saved_values[vm->match_saved_len] = vm->binding_values;
    vm->match_saved_lens[vm->match_saved_len] = vm->binding_len;
    vm->match_saved_len++;
    size_t total = vm->binding_len + count;
    char **new_names = (char **)xmalloc((total ? total : 1) * sizeof(char *));
    CtValue *new_values = (CtValue *)xmalloc((total ? total : 1) * sizeof(CtValue));
    for (size_t i = 0; i < vm->binding_len; i++) {
        new_names[i] = vm->binding_names[i];
        new_values[i] = vm->binding_values[i];
    }
    for (size_t i = 0; i < count; i++) {
        new_names[vm->binding_len + i] = names[i];
        new_values[vm->binding_len + i] = values[i];
    }
    vm->binding_names = new_names;
    vm->binding_values = new_values;
    vm->binding_len = total;
}

static void ct_match_leave(CompileTimeVM *vm) {
    if (!vm->match_saved_len) return;
    vm->match_saved_len--;
    vm->binding_names = vm->match_saved_names[vm->match_saved_len];
    vm->binding_values = vm->match_saved_values[vm->match_saved_len];
    vm->binding_len = vm->match_saved_lens[vm->match_saved_len];
}

/* The input values a match reads, peeked from the parser as needed. */
typedef struct {
    Parser *parser;
    CtValue *values;
    size_t *ends;            /* token index after each value */
    size_t len, cap;
    size_t next_index;
    bool exhausted;
} MatchInput;

static bool match_input_get(MatchInput *in, size_t i, CtValue *out) {
    while (i >= in->len && !in->exhausted) {
        CtValue value;
        size_t index = in->next_index;
        if (!ct_match_read_value(in->parser, &index, &value)) {
            in->exhausted = true;
            break;
        }
        if (in->len + 1 > in->cap) {
            in->cap = in->cap ? in->cap * 2 : 16;
            in->values = (CtValue *)xrealloc(in->values, in->cap * sizeof(CtValue));
            in->ends = (size_t *)xrealloc(in->ends, in->cap * sizeof(size_t));
        }
        in->values[in->len] = value;
        in->ends[in->len++] = index;
        in->next_index = index;
    }
    if (i >= in->len) return false;
    *out = in->values[i];
    return true;
}

typedef struct {
    char **names;
    CtValue *values;
    size_t len, cap;
} MatchBinds;

static MatchBinds match_binds_copy(const MatchBinds *b) {
    MatchBinds out = {0};
    out.cap = b->len + 8;
    out.names = (char **)xmalloc(out.cap * sizeof(char *));
    out.values = (CtValue *)xmalloc(out.cap * sizeof(CtValue));
    for (size_t i = 0; i < b->len; i++) {
        out.names[i] = b->names[i];
        out.values[i] = b->values[i];
    }
    out.len = b->len;
    return out;
}

static void match_binds_add(MatchBinds *b, char *name, CtValue value) {
    if (b->len + 1 > b->cap) {
        b->cap = b->cap ? b->cap * 2 : 8;
        b->names = (char **)xrealloc(b->names, b->cap * sizeof(char *));
        b->values = (CtValue *)xrealloc(b->values, b->cap * sizeof(CtValue));
    }
    b->names[b->len] = name;
    b->values[b->len++] = value;
}

static long match_binds_find(const MatchBinds *b, const char *name) {
    for (size_t i = 0; i < b->len; i++) {
        if (strcmp(b->names[i], name) == 0) return (long)i;
    }
    return -1;
}

/* Match elems[ei:] against the input from value vi: on success the
 * bindings (*b, extended) and the index after the last value used.  A
 * repetition group is greedy and gives back iterations when the rest of
 * the pattern needs them; each name inside it binds to a list. */
static bool match_seq(MatchElem *elems, size_t n, size_t ei, size_t vi, MatchInput *in, MatchBinds *b,
                      size_t *end) {
    if (ei == n) {
        *end = vi;
        return true;
    }
    MatchElem *elem = &elems[ei];
    if (elem->kind == 3) {
        size_t *iter_end = NULL;
        MatchBinds *iter_binds = NULL;
        size_t iters = 0, iter_cap = 0;
        size_t position = vi;
        for (;;) {
            size_t start = position;
            if (iters && elem->separator) {
                CtValue sep;
                if (!match_input_get(in, start, &sep) || sep.kind != CT_TOKEN
                        || strcmp(sep.as.token.lexeme, elem->separator) != 0) {
                    break;
                }
                start++;
            }
            MatchBinds inner = {0};
            size_t inner_end;
            if (!match_seq(elem->inner, elem->inner_len, 0, start, in, &inner, &inner_end) || inner_end == start) {
                break;
            }
            if (iters + 1 > iter_cap) {
                iter_cap = iter_cap ? iter_cap * 2 : 8;
                iter_end = (size_t *)xrealloc(iter_end, iter_cap * sizeof(size_t));
                iter_binds = (MatchBinds *)xrealloc(iter_binds, iter_cap * sizeof(MatchBinds));
            }
            iter_end[iters] = inner_end;
            iter_binds[iters++] = inner;
            position = inner_end;
        }
        StrVec names;
        VEC_INIT(&names);
        match_elem_names(elem->inner, elem->inner_len, &names);
        for (long count = (long)iters; count >= elem->minimum; count--) {
            MatchBinds combined = match_binds_copy(b);
            bool clash = false;
            for (size_t k = 0; k < names.len && !clash; k++) clash = match_binds_find(&combined, names.data[k]) >= 0;
            if (clash) return false;
            for (size_t k = 0; k < names.len; k++) {
                CtList *list = ct_list_new();
                for (long it = 0; it < count; it++) {
                    long at = match_binds_find(&iter_binds[it], names.data[k]);
                    VEC_PUSH(&list->items, at >= 0 ? iter_binds[it].values[at] : ct_make_nil());
                }
                match_binds_add(&combined, names.data[k], ct_make_list(list));
            }
            size_t after = count ? iter_end[count - 1] : vi;
            if (match_seq(elems, n, ei + 1, after, in, &combined, end)) {
                *b = combined;
                return true;
            }
        }
        return false;
    }
    CtValue value;
    if (!match_input_get(in, vi, &value)) return false;
    if (elem->kind == 0) {
        if (value.kind != CT_TOKEN || strcmp(value.as.token.lexeme, elem->text) != 0) return false;
        return match_seq(elems, n, ei + 1, vi + 1, in, b, end);
    }
    if (elem->kind == 1) {
        return match_seq(elems, n, ei + 1, vi + 1, in, b, end);
    }
    if (elem->constraint) {
        if (strcmp(elem->constraint, "syntax") == 0) {
            if (value.kind != CT_SYNTAX) return false;
        } else if (strcmp(elem->constraint, "any") != 0) {
            if (value.kind != CT_TOKEN || !ct_match_kind(value.as.token.lexeme, elem->constraint)) return false;
        }
    }
    long at = match_binds_find(b, elem->text);
    if (at >= 0) {
        if (!ct_values_equal(b->values[at], value)) return false;     /* a repeated name: same value */
        return match_seq(elems, n, ei + 1, vi + 1, in, b, end);
    }
    MatchBinds bound = match_binds_copy(b);
    match_binds_add(&bound, elem->text, value);
    if (!match_seq(elems, n, ei + 1, vi + 1, in, &bound, end)) return false;
    *b = bound;
    return true;
}

/* Test the clauses against the input in order, without consuming; consume
 * what the first that fits matched, bind its captures, and return its body
 * label.  The default clause consumes nothing. */
static const char *ct_match_select(CompileTimeVM *vm, MatchSpec *spec) {
    Parser *parser = vm->parser;
    MatchInput in = {0};
    in.parser = parser;
    in.next_index = parser->pos;
    for (size_t c = 0; c < spec->len; c++) {
        MatchClause *clause = &spec->clauses[c];
        MatchBinds binds = {0};
        size_t end;
        if (!match_seq(clause->elems, clause->len, 0, 0, &in, &binds, &end)) continue;
        if (end) {
            parser->pos = in.ends[end - 1];
            parser->last_token = parser->tokens.data[parser->pos - 1];
            parser->has_last_token = true;
        }
        ct_match_enter(vm, binds.names, binds.values, binds.len);
        return clause->label;
    }
    if (spec->default_label) {
        ct_match_enter(vm, NULL, NULL, 0);
        return spec->default_label;
    }
    CtText upcoming = {0};
    size_t index = parser->pos;
    for (int i = 0; i < 4; i++) {
        CtValue value;
        if (!ct_match_read_value(parser, &index, &value)) break;
        if (i) ct_text_puts(&upcoming, " ");
        ct_text_puts(&upcoming, value.kind == CT_TOKEN ? value.as.token.lexeme : "`...`");
    }
    char *msg = str_printf("no match clause fits the input (%s) and there is no '[_]' default",
                           upcoming.data ? upcoming.data : "end of input");
    ct_trace_error(vm, msg);
    return NULL;
}

/* ---- Random numbers, diagnostics and event objects --------------------- */

/* MT19937 seeded and drawn from as CPython's random.Random is, so a seed
 * gives the same numbers as the Python compiler's ct-rng words. */
typedef struct {
    uint32_t mt[624];
    int index;
    bool ready;
} L2Rng;

static L2Rng l2_ct_rng;

static void rng_init_genrand(L2Rng *r, uint32_t s) {
    r->mt[0] = s;
    for (int i = 1; i < 624; i++) {
        r->mt[i] = 1812433253U * (r->mt[i - 1] ^ (r->mt[i - 1] >> 30)) + (uint32_t)i;
    }
    r->index = 624;
}

static void rng_init_by_array(L2Rng *r, const uint32_t *key, size_t len) {
    rng_init_genrand(r, 19650218U);
    size_t i = 1, j = 0;
    for (size_t k = 624 > len ? 624 : len; k; k--) {
        r->mt[i] = (r->mt[i] ^ ((r->mt[i - 1] ^ (r->mt[i - 1] >> 30)) * 1664525U)) + key[j] + (uint32_t)j;
        i++;
        j++;
        if (i >= 624) {
            r->mt[0] = r->mt[623];
            i = 1;
        }
        if (j >= len) j = 0;
    }
    for (size_t k = 623; k; k--) {
        r->mt[i] = (r->mt[i] ^ ((r->mt[i - 1] ^ (r->mt[i - 1] >> 30)) * 1566083941U)) - (uint32_t)i;
        i++;
        if (i >= 624) {
            r->mt[0] = r->mt[623];
            i = 1;
        }
    }
    r->mt[0] = 0x80000000U;
    r->index = 624;
}

/* random.seed(n) for 0 <= n < 2**64: the key is n's 32-bit words. */
static void rng_seed(L2Rng *r, uint64_t seed) {
    uint32_t key[2] = {(uint32_t)seed, (uint32_t)(seed >> 32)};
    rng_init_by_array(r, key, key[1] ? 2 : 1);
    r->ready = true;
}

static uint32_t rng_next32(L2Rng *r) {
    if (!r->ready) rng_seed(r, 0x1A2B3C4DU);     /* the Python compiler's default seed */
    if (r->index >= 624) {
        for (int i = 0; i < 624; i++) {
            uint32_t y = (r->mt[i] & 0x80000000U) | (r->mt[(i + 1) % 624] & 0x7fffffffU);
            r->mt[i] = r->mt[(i + 397) % 624] ^ (y >> 1) ^ ((y & 1U) ? 0x9908b0dfU : 0U);
        }
        r->index = 0;
    }
    uint32_t y = r->mt[r->index++];
    y ^= y >> 11;
    y ^= (y << 7) & 0x9d2c5680U;
    y ^= (y << 15) & 0xefc60000U;
    y ^= y >> 18;
    return y;
}

/* getrandbits(k), 1 <= k <= 64 */
static uint64_t rng_bits(L2Rng *r, int k) {
    if (k <= 32) return rng_next32(r) >> (32 - k);
    uint64_t low = rng_next32(r);
    uint64_t high = rng_next32(r) >> (64 - k);
    return low | (high << 32);
}

/* randrange(n), 1 <= n <= 2**63: as _randbelow_with_getrandbits */
static uint64_t rng_below(L2Rng *r, uint64_t n) {
    int k = 0;
    for (uint64_t v = n; v; v >>= 1) k++;
    uint64_t value = rng_bits(r, k);
    while (value >= n) value = rng_bits(r, k);
    return value;
}

static int64_t ct_rng_pop_int(CompileTimeVM *vm, const char *word, const char *argument) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_INT) {
        char *msg = str_printf("%s: %s must be an integer, got %s", word, argument, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    return v.as.i64;
}

/* ct-rng-seed [* | seed] -> [*]: the seed is taken modulo 2**64 */
static void ct_intrinsic_rng_seed(CompileTimeVM *vm) {
    rng_seed(&l2_ct_rng, (uint64_t)ct_rng_pop_int(vm, "ct-rng-seed", "seed"));
}

/* ct-rng-int [* | bound] -> [* | n]: n in [0, bound) */
static void ct_intrinsic_rng_int(CompileTimeVM *vm) {
    int64_t bound = ct_rng_pop_int(vm, "ct-rng-int", "bound");
    if (bound <= 0) {
        char *msg = str_printf("ct-rng-int: bound must be > 0, got %lld", (long long)bound);
        ct_trace_error(vm, msg);
    }
    ct_stack_push(&vm->stack, ct_make_int((int64_t)rng_below(&l2_ct_rng, (uint64_t)bound)));
}

/* ct-rng-range [*, lo | hi] -> [* | n]: n in [lo, hi] */
static void ct_intrinsic_rng_range(CompileTimeVM *vm) {
    int64_t hi = ct_rng_pop_int(vm, "ct-rng-range", "hi");
    int64_t lo = ct_rng_pop_int(vm, "ct-rng-range", "lo");
    if (lo > hi) {
        char *msg = str_printf("ct-rng-range: lo (%lld) must be <= hi (%lld)", (long long)lo, (long long)hi);
        ct_trace_error(vm, msg);
    }
    uint64_t width = (uint64_t)hi - (uint64_t)lo + 1;
    if (width == 0 || width > ((uint64_t)1 << 63)) {
        ct_trace_error(vm, "ct-rng-range: the range is wider than 2**63 (not supported by the C compiler)");
    }
    ct_stack_push(&vm->stack, ct_make_int((int64_t)((uint64_t)lo + rng_below(&l2_ct_rng, width))));
}

/* ct-diagnostic-error [* | message] -> (does not return) */
static void ct_intrinsic_diagnostic_error(CompileTimeVM *vm) {
    char *message = ct_strict_pop_string(vm, "ct-diagnostic-error");
    fprintf(stderr, "[error] %s\n", message);
    g_pending_error_code = "ct-diagnostic-raised";
    exit(1);
}

/* ct-diagnostic-error-at [*, message, line | column] -> (does not return) */
static void ct_intrinsic_diagnostic_error_at(CompileTimeVM *vm) {
    CtValue column = ct_pop(vm);
    CtValue line = ct_pop(vm);
    char *message = ct_strict_pop_string(vm, "ct-diagnostic-error-at");
    if (line.kind != CT_INT || column.kind != CT_INT) {
        ct_trace_error(vm, "ct-diagnostic-error-at: line and column must be integers");
    }
    if (line.as.i64 < 1 || column.as.i64 < 1) {
        ct_trace_error(vm, "ct-diagnostic-error-at: line and column are 1-based");
    }
    fprintf(stderr, "[error] %s (at %lld:%lld)\n", message, (long long)line.as.i64, (long long)column.as.i64);
    g_pending_error_code = "ct-diagnostic-raised";
    exit(1);
}

/* ct-diagnostic-warning / ct-diagnostic-note [* | message] -> [*] */
static CtList *l2_diagnostics;     /* recorded warnings and notes (ct-diagnostic-list) */

static void ct_record_diagnostic(const char *severity, const char *code, const char *message) {
    if (!l2_diagnostics) l2_diagnostics = ct_list_new();
    CtMap *d = ct_map_new();
    ct_map_put(d, ct_str_key("severity"), ct_make_str(severity));
    ct_map_put(d, ct_str_key("code"), ct_make_str(code));
    ct_map_put(d, ct_str_key("category"), ct_make_nil());
    ct_map_put(d, ct_str_key("phase"), ct_make_str("ct-diagnostic"));
    ct_map_put(d, ct_str_key("message"), ct_make_str(message));
    ct_map_put(d, ct_str_key("primary"), ct_make_nil());
    ct_map_put(d, ct_str_key("related"), ct_make_list(ct_list_new()));
    VEC_PUSH(&l2_diagnostics->items, ct_make_map(d));
}

static void ct_intrinsic_diagnostic_warning(CompileTimeVM *vm) {
    char *message = ct_strict_pop_string(vm, "ct-diagnostic-warning");
    if (g_cli_diagnostics) diag_ct_note("warning", "ct-warning-raised", message);
    else fprintf(stderr, "warning[ct-warning-raised]: %s\n", message);
    ct_record_diagnostic("warning", "ct-warning-raised", message);
    free(message);
}

static void ct_intrinsic_diagnostic_note(CompileTimeVM *vm) {
    char *message = ct_strict_pop_string(vm, "ct-diagnostic-note");
    if (g_cli_diagnostics) diag_ct_note("note", "ct-note-raised", message);
    else fprintf(stderr, "note[ct-note-raised]: %s\n", message);
    ct_record_diagnostic("note", "ct-note-raised", message);
    free(message);
}

/* An event object: a map with an "event" name and a "payload" map. */
static CtMap *ct_pop_event(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    CtValue name, payload;
    if (v.kind != CT_MAP || !ct_map_lookup(v.as.map, ct_str_key("event"), &name) || name.kind != CT_STR
            || !ct_map_lookup(v.as.map, ct_str_key("payload"), &payload) || payload.kind != CT_MAP) {
        char *msg = str_printf("%s expects an event map with 'event' and 'payload', got %s", word,
                               ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    return v.as.map;
}

/* event-new [* | name] -> [* | event] */
static void ct_intrinsic_event_new(CompileTimeVM *vm) {
    CtValue name = ct_pop(vm);
    if (name.kind != CT_STR || !name.as.str[0]) {
        char *msg = str_printf("event-new: event name must be a non-empty string, got %s", ct_kind_name(name.kind));
        ct_trace_error(vm, msg);
    }
    CtMap *event = ct_map_new();
    ct_map_put(event, ct_str_key("event"), ct_make_str(name.as.str));
    ct_map_put(event, ct_str_key("payload"), ct_make_map(ct_map_new()));
    ct_stack_push(&vm->stack, ct_make_map(event));
}

/* event-name [* | event] -> [* | name] */
static void ct_intrinsic_event_name(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_map_get_or_nil(ct_pop_event(vm, "event-name"), "event"));
}

/* event-payload [* | event] -> [* | payload] */
static void ct_intrinsic_event_payload(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_map_get_or_nil(ct_pop_event(vm, "event-payload"), "payload"));
}

/* event-payload-get [*, event | key] -> [*, value | found] */
static void ct_intrinsic_event_payload_get(CompileTimeVM *vm) {
    CtValue key = ct_pop(vm);
    CtMap *event = ct_pop_event(vm, "event-payload-get");
    ct_check_map_key(vm, "event-payload-get", key);
    CtValue payload = ct_map_get_or_nil(event, "payload");
    CtValue value = ct_make_nil();
    bool found = ct_map_lookup(payload.as.map, key, &value);
    ct_stack_push(&vm->stack, found ? value : ct_make_nil());
    ct_stack_push(&vm->stack, ct_make_int(found));
}

/* event-payload-set [*, event, key | value] -> [* | event] */
static void ct_intrinsic_event_payload_set(CompileTimeVM *vm) {
    CtValue value = ct_pop(vm);
    CtValue key = ct_pop(vm);
    CtMap *event = ct_pop_event(vm, "event-payload-set");
    ct_check_map_key(vm, "event-payload-set", key);
    ct_map_put(ct_map_get_or_nil(event, "payload").as.map, key, value);
    ct_stack_push(&vm->stack, ct_make_map(event));
}

/* event-timestamp [* | event] -> [*, ns | found] */
static void ct_intrinsic_event_timestamp(CompileTimeVM *vm) {
    CtMap *event = ct_pop_event(vm, "event-timestamp");
    CtValue ts;
    bool found = ct_map_lookup(event, ct_str_key("timestamp_ns"), &ts);
    ct_stack_push(&vm->stack, found ? ts : ct_make_nil());
    ct_stack_push(&vm->stack, ct_make_int(found));
}

/* ---- Tokenizer configuration, token origins, collect-until ------------- */

/* The default separators, and the order the tokenizer tries them in:
 * longest first. */
static void reader_set_separators(Reader *reader, StrVec *separators) {
    reader->custom_tokens.len = 0;
    reader->token_order.len = 0;
    for (size_t i = 0; i < separators->len; i++) VEC_PUSH(&reader->custom_tokens, separators->data[i]);
    for (size_t i = 0; i < separators->len; i++) VEC_PUSH(&reader->token_order, separators->data[i]);
    for (size_t i = 1; i < reader->token_order.len; i++) {        /* stable: longest first */
        for (size_t j = i; j > 0 && strlen(reader->token_order.data[j - 1]) < strlen(reader->token_order.data[j]); j--) {
            char *t = reader->token_order.data[j];
            reader->token_order.data[j] = reader->token_order.data[j - 1];
            reader->token_order.data[j - 1] = t;
        }
    }
}

/* ct-tokenizer-get-config [*] -> [* | config]: {"separators": [...]} */
static void ct_intrinsic_tokenizer_get_config(CompileTimeVM *vm) {
    Reader *reader = vm->parser->reader;
    CtList *seps = ct_list_new();
    for (size_t i = 0; i < reader->custom_tokens.len; i++) VEC_PUSH(&seps->items, ct_make_str(reader->custom_tokens.data[i]));
    CtMap *config = ct_map_new();
    ct_map_put(config, ct_str_key("separators"), ct_make_list(seps));
    ct_stack_push(&vm->stack, ct_make_map(config));
}

/* ct-tokenizer-set-config [* | config] -> [*] */
static void ct_intrinsic_tokenizer_set_config(CompileTimeVM *vm) {
    const char *word = "ct-tokenizer-set-config";
    CtValue v = ct_pop(vm);
    if (v.kind != CT_MAP) {
        char *msg = str_printf("%s: expected a map, got %s", word, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    CtValue list = ct_make_nil();
    for (size_t i = 0; i < v.as.map->len; i++) {
        CtValue key = v.as.map->keys[i];
        if (key.kind != CT_STR || strcmp(key.as.str, "separators") != 0) {
            char *shown = ct_repr_key(key);
            char *msg = str_printf("%s: unknown key '%s'", word, shown);
            ct_trace_error(vm, msg);
        }
        list = v.as.map->values[i];
    }
    if (list.kind == CT_NIL) {
        char *msg = str_printf("%s: missing required key 'separators'", word);
        ct_trace_error(vm, msg);
    }
    if (list.kind != CT_LIST) {
        char *msg = str_printf("%s: 'separators' must be a list of strings, got %s", word, ct_kind_name(list.kind));
        ct_trace_error(vm, msg);
    }
    StrVec seps;
    VEC_INIT(&seps);
    for (size_t i = 0; i < list.as.list->items.len; i++) {
        CtValue item = list.as.list->items.data[i];
        if (item.kind != CT_STR || !item.as.str[0]) {
            char *msg = str_printf("%s: separator %zu must be a non-empty string", word, i);
            ct_trace_error(vm, msg);
        }
        for (const char *c = item.as.str; *c; c++) {
            if (isspace((unsigned char)*c) || strchr("\"'`#", *c)) {
                char *msg = str_printf("%s: separator '%s' may not contain white space or any of \" ' ` #",
                                       word, item.as.str);
                ct_trace_error(vm, msg);
            }
        }
        bool seen = false;
        for (size_t k = 0; k < seps.len && !seen; k++) seen = strcmp(seps.data[k], item.as.str) == 0;
        if (!seen) VEC_PUSH(&seps, str_dup(item.as.str));
    }
    reader_set_separators(vm->parser->reader, &seps);
}

/* A token's place in its text: the code point offsets, 1-based line and
 * column of its start and end, as a map read by the source-origin-* words. */
static CtValue ct_token_origin_value(Token *tok) {
    if (tok->origin) return ct_make_map((CtMap *)tok->origin);
    CtMap *origin = ct_map_new();
    int64_t vals[6] = {0, 0, 1, 1, 1, 1};     /* start end start_line start_column end_line end_column */
    if (tok->src) {
        int64_t offset = 0, line = 1, column = 1;
        size_t limit = (size_t)(tok->end > tok->start ? tok->end : tok->start);
        for (size_t i = 0; i <= limit; i++) {
            if ((int)i == tok->start) {
                vals[0] = offset;
                vals[2] = line;
                vals[3] = column;
            }
            if ((int)i == tok->end) {
                vals[1] = offset;
                vals[4] = line;
                vals[5] = column;
                break;
            }
            unsigned char c = (unsigned char)tok->src[i];
            if (!c) break;
            if ((c & 0xC0) != 0x80) offset++;
            if (c == '\n' || (c == '\r' && tok->src[i + 1] != '\n')) {
                line++;
                column = 1;
            } else if ((c & 0xC0) != 0x80 && c != '\r') {
                column++;
            }
        }
    }
    static const char *keys[6] = {"start", "end", "start_line", "start_column", "end_line", "end_column"};
    ct_map_put(origin, ct_str_key("path"), ct_make_str(tok->src_path ? tok->src_path : "<eval>"));
    for (int i = 0; i < 6; i++) ct_map_put(origin, ct_str_key(keys[i]), ct_make_int(vals[i]));
    return ct_make_map(origin);
}

/* token-origin [* | token] -> [* | origin] */
static void ct_intrinsic_token_origin(CompileTimeVM *vm) {
    Token tok = ct_strict_pop_token(vm, "token-origin");
    ct_stack_push(&vm->stack, ct_token_origin_value(&tok));
}

static void ct_origin_field(CompileTimeVM *vm, const char *word, const char *key) {
    CtValue v = ct_pop(vm);
    CtValue out;
    if (v.kind != CT_MAP || !ct_map_lookup(v.as.map, ct_str_key(key), &out)) {
        char *msg = str_printf("%s expects a source origin, got %s", word, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    ct_stack_push(&vm->stack, out);
}

/* ---- Expansion frames ---------------------------------------------------- *
 * A frame is a map {expansion-frame: 1, kind, name, call-site, definition-
 * origin}: one transformation that made a token. */

static CtValue ct_word_origin_value(Word *word) {
    if (!word || !word->has_def_token || (!word->def_token.src && !word->def_token.origin)) return ct_make_nil();
    return ct_token_origin_value(&word->def_token);
}

static CtValue ct_frame_value(const ExpFrame *f) {
    CtMap *m = ct_map_new();
    ct_map_put(m, ct_str_key("expansion-frame"), ct_make_int(1));
    ct_map_put(m, ct_str_key("kind"), ct_make_str(f->kind));
    ct_map_put(m, ct_str_key("name"), ct_make_str(f->name));
    Token site = f->call_site;
    ct_map_put(m, ct_str_key("call-site"), ct_token_origin_value(&site));
    ct_map_put(m, ct_str_key("definition-origin"), ct_word_origin_value(f->def));
    return ct_make_map(m);
}

/* token-expansion-chain [* | token] -> [* | frames] (outermost first) */
static void ct_intrinsic_token_expansion_chain(CompileTimeVM *vm) {
    Token tok = ct_strict_pop_token(vm, "token-expansion-chain");
    size_t n = 0;
    for (const ExpFrame *f = tok.chain; f; f = f->parent) n++;
    CtList *out = ct_list_new();
    for (size_t i = 0; i < n; i++) VEC_PUSH(&out->items, ct_make_nil());
    size_t i = n;
    for (const ExpFrame *f = tok.chain; f; f = f->parent) out->items.data[--i] = ct_frame_value(f);
    ct_stack_push(&vm->stack, ct_make_list(out));
}

static void ct_frame_field(CompileTimeVM *vm, const char *word, const char *key) {
    CtValue v = ct_pop(vm);
    CtValue mark, out;
    if (v.kind != CT_MAP || !ct_map_lookup(v.as.map, ct_str_key("expansion-frame"), &mark)
        || !ct_map_lookup(v.as.map, ct_str_key(key), &out)) {
        char *msg = str_printf("%s expects an ExpansionFrame, got %s", word, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    ct_stack_push(&vm->stack, out);
}

/* expansion-frame-* [* | frame] -> [* | field] */
static void ct_intrinsic_frame_kind(CompileTimeVM *vm) { ct_frame_field(vm, "expansion-frame-kind", "kind"); }
static void ct_intrinsic_frame_name(CompileTimeVM *vm) { ct_frame_field(vm, "expansion-frame-name", "name"); }
static void ct_intrinsic_frame_call_site(CompileTimeVM *vm) {
    ct_frame_field(vm, "expansion-frame-call-site", "call-site");
}
static void ct_intrinsic_frame_definition_origin(CompileTimeVM *vm) {
    ct_frame_field(vm, "expansion-frame-definition-origin", "definition-origin");
}

/* token-from-origin [*, lexeme | origin] -> [* | token] */
static void ct_intrinsic_token_from_origin(CompileTimeVM *vm) {
    CtValue origin = ct_pop(vm);
    CtValue start_line, start_column, start, end;
    if (origin.kind != CT_MAP || !ct_map_lookup(origin.as.map, ct_str_key("start_line"), &start_line)
        || !ct_map_lookup(origin.as.map, ct_str_key("start_column"), &start_column)
        || !ct_map_lookup(origin.as.map, ct_str_key("start"), &start)
        || !ct_map_lookup(origin.as.map, ct_str_key("end"), &end)) {
        char *msg = str_printf("token-from-origin expects a SourceOrigin, got %s", ct_kind_name(origin.kind));
        ct_trace_error(vm, msg);
    }
    CtValue lexeme = ct_pop(vm);
    const char *text = lexeme.kind == CT_STR ? lexeme.as.str
                       : lexeme.kind == CT_TOKEN ? lexeme.as.token.lexeme : NULL;
    if (!text) {
        char *msg = str_printf("token-from-origin expects a lexeme string, got %s", ct_kind_name(lexeme.kind));
        ct_trace_error(vm, msg);
    }
    if (!*text) ct_trace_error(vm, "token-from-origin: lexeme must not be empty");
    Token tok = {0};
    tok.lexeme = str_dup(text);
    tok.line = (int)start_line.as.i64;
    tok.column = start_column.as.i64 > 0 ? (int)start_column.as.i64 - 1 : 0;
    tok.start = (int)start.as.i64;
    tok.end = (int)end.as.i64;
    tok.origin = origin.as.map;
    ct_stack_push(&vm->stack, ct_make_token(tok));
}

/* ct-macro-context [*] -> [* | context]: the running macro's name,
 * definition origin and call site, and the trace of the macros running. */
static void ct_intrinsic_macro_context(CompileTimeVM *vm) {
    Parser *parser = vm->parser;
    if (!parser->macro_ctx_len) ct_trace_error(vm, "ct-macro-context is only available while a macro body runs");
    CtList *trace = ct_list_new();
    CtMap *current = NULL;
    for (size_t i = 0; i < parser->macro_ctx_len; i++) {
        CtMap *m = ct_map_new();
        ct_map_put(m, ct_str_key("macro"), ct_make_str(parser->macro_ctx[i].name));
        ct_map_put(m, ct_str_key("definition-origin"), ct_word_origin_value(parser->macro_ctx[i].word));
        ct_map_put(m, ct_str_key("call-site"), ct_token_origin_value(&parser->macro_ctx[i].trigger));
        VEC_PUSH(&trace->items, ct_make_map(m));
        current = m;
    }
    CtMap *out = ct_map_new();
    ct_map_put(out, ct_str_key("macro"), ct_map_get_or_nil(current, "macro"));
    ct_map_put(out, ct_str_key("definition-origin"), ct_map_get_or_nil(current, "definition-origin"));
    ct_map_put(out, ct_str_key("call-site"), ct_map_get_or_nil(current, "call-site"));
    ct_map_put(out, ct_str_key("expansion-trace"), ct_make_list(trace));
    ct_stack_push(&vm->stack, ct_make_map(out));
}

/* source-origin-* [* | origin] -> [* | field] */
static void ct_intrinsic_origin_path(CompileTimeVM *vm) { ct_origin_field(vm, "source-origin-path", "path"); }
static void ct_intrinsic_origin_start(CompileTimeVM *vm) { ct_origin_field(vm, "source-origin-start", "start"); }
static void ct_intrinsic_origin_end(CompileTimeVM *vm) { ct_origin_field(vm, "source-origin-end", "end"); }
static void ct_intrinsic_origin_start_line(CompileTimeVM *vm) {
    ct_origin_field(vm, "source-origin-start-line", "start_line");
}
static void ct_intrinsic_origin_start_column(CompileTimeVM *vm) {
    ct_origin_field(vm, "source-origin-start-column", "start_column");
}
static void ct_intrinsic_origin_end_line(CompileTimeVM *vm) { ct_origin_field(vm, "source-origin-end-line", "end_line"); }
static void ct_intrinsic_origin_end_column(CompileTimeVM *vm) {
    ct_origin_field(vm, "source-origin-end-column", "end_column");
}

/* ct-tokenizer-run [*, text | path] -> [* | tokens]: the text read with the
 * current separators, each token knowing its place in it. */
static void ct_intrinsic_tokenizer_run(CompileTimeVM *vm) {
    char *path = ct_strict_pop_string(vm, "ct-tokenizer-run");
    char *text = ct_strict_pop_string(vm, "ct-tokenizer-run");
    Tokenizer tokenizer;
    tokenizer_init(&tokenizer, vm->parser->reader, text);     /* text stays alive: the tokens point into it */
    tokenizer.path = path;
    CtList *out = ct_list_new();
    Token tok;
    while (tokenizer_next(&tokenizer, &tok)) ct_list_push_token(out, tok);
    ct_stack_push(&vm->stack, ct_make_list(out));
}

/* ct-parser-collect-until [* | delimiter] -> [*, tokens | found]: the tokens
 * up to the delimiter, which is consumed too (found 0 at the end of input). */
static void ct_intrinsic_parser_collect_until(CompileTimeVM *vm) {
    char *delimiter = ct_strict_pop_string(vm, "ct-parser-collect-until");
    if (!*delimiter) ct_trace_error(vm, "ct-parser-collect-until: delimiter must not be empty");
    Parser *parser = vm->parser;
    CtList *out = ct_list_new();
    int found = 0;
    while (!parser_eof(parser)) {
        Token tok = parser_next_token(parser);
        if (strcmp(tok.lexeme, delimiter) == 0) {
            found = 1;
            break;
        }
        ct_list_push_token(out, tok);
    }
    free(delimiter);
    ct_stack_push(&vm->stack, ct_make_list(out));
    ct_stack_push(&vm->stack, ct_make_int(found));
}


/* ---- Language packs ---------------------------------------------------- */

static LangPack *lang_find(Parser *parser, const char *name) {
    for (size_t i = 0; i < parser->pack_len; i++) {
        if (strcmp(parser->packs[i].name, name) == 0) return &parser->packs[i];
    }
    return NULL;
}

static const char *ct_pop_pack_name(CompileTimeVM *vm, const char *word, const char *what) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_STR || !v.as.str[0]) {
        char *msg = str_printf("%s: %s must be a nonempty string, got %s", word, what, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    return v.as.str;
}

static LangPack *ct_pop_pack(CompileTimeVM *vm, const char *word) {
    const char *name = ct_pop_pack_name(vm, word, "pack name");
    LangPack *pack = lang_find(vm->parser, name);
    if (!pack) {
        char *msg = str_printf("%s: unknown language pack '%s'", word, name);
        ct_trace_error(vm, msg);
    }
    return pack;
}

/* The pack's words are in the dictionary only while it is active. */
/* ---- Definition candidates (as the Python compiler's dictionary) ---------
 *
 * Every completed definition of a name (word, :asm, macro) is a candidate:
 * a private copy of the word's state with its own handle, its registration
 * order and the language pack owning it, if any.  The dictionary's word has
 * the selected candidate's state: the highest priority, then the newest,
 * among the eligible ones (unowned, or owned by an active pack).
 * Unregistering a candidate, a pack adopting one, and a pack's activation
 * select again. */

static int l2_handle_counter;

static bool cand_eligible(Parser *parser, WordCand *c) {
    if (!c->owner) return true;
    LangPack *pack = lang_find(parser, c->owner);
    return pack && pack->active;
}

static WordCand *cand_best(Parser *parser, CandList *list) {
    WordCand *best = NULL;
    for (size_t i = 0; list && i < list->len; i++) {
        WordCand *c = &list->items[i];
        if (!cand_eligible(parser, c)) continue;
        if (!best || c->state->priority > best->state->priority
            || (c->state->priority == best->state->priority && c->seq > best->seq)) best = c;
    }
    return best;
}

/* The candidate the word's state is now (the selected one), or NULL. */
static WordCand *cand_selected(Dictionary *dict, Word *word) {
    CandList *list = word ? cand_list(dict, word->name, false) : NULL;
    for (size_t i = 0; list && i < list->len; i++) {
        if (list->items[i].handle == word->handle_id) return &list->items[i];
    }
    return NULL;
}

/* The dictionary's word gets the best eligible candidate's state (none: it
 * has no definition). */
static void cand_select(Parser *parser, const char *name) {
    Dictionary *dict = parser->dictionary;
    CandList *list = cand_list(dict, name, false);
    if (!list) return;
    WordCand *best = cand_best(parser, list);
    Word *live = dictionary_lookup(dict, name);
    if (!best) {
        if (live) {
            live->definition = NULL;
            live->asm_def = NULL;
            live->macro_body = NULL;
            live->macro_expansion = NULL;
            live->macro_tokens = NULL;
            live->handle_id = 0;
        }
        return;
    }
    if (live && live->handle_id == best->handle) return;
    /* The word's state is the selected candidate's, changed since (flags
     * set after `end`): it goes back to that candidate first. */
    for (size_t i = 0; live && i < list->len; i++) {
        if (list->items[i].handle == live->handle_id) *list->items[i].state = *live;
    }
    bool fresh = !live;
    if (fresh) live = (Word *)xmalloc(sizeof(Word));
    *live = *best->state;
    if (fresh) dictionary_register(dict, live);
}

/* A definition of `word` is complete (`registered`: it is the dictionary's
 * word; else it lost to a higher priority and only becomes a candidate). */
static void diag_warn(Parser *parser, const char *code, const char *message, const Token *at);

static void cand_register(Parser *parser, Word *word) {
    Dictionary *dict = parser->dictionary;
    CandList *list = cand_list(dict, word->name, true);
    WordCand *previous = cand_best(parser, list);
    if (previous && g_cli_diagnostics) {
        /* As the Python compiler reports shadowing. */
        long long now = (long long)word->priority, before = (long long)previous->state->priority;
        if (now > before) {
            fprintf(stderr, "[note] word %s: using priority %lld over %lld\n", word->name, now, before);
        } else if (now < before) {
            fprintf(stderr, "[note] word %s: priority %lld is below the selected priority %lld; retained as a "
                            "shadowed candidate\n", word->name, now, before);
        } else if (g_warn_redefine || g_werror) {
            char *msg = str_printf("redefining word %s (priority %lld)", word->name, now);
            Token at = parser->has_last_token ? parser->last_token : (Token){0};
            diag_warn(parser, "warning-redefine", msg, &at);
            free(msg);
        } else {
            fprintf(stderr, "[warn] redefining word %s (priority %lld)\n", word->name, now);
        }
    }
    word->handle_id = ++l2_handle_counter;
    if (list->len == list->cap) {
        list->cap = list->cap ? list->cap * 2 : 4;
        list->items = (WordCand *)xrealloc(list->items, list->cap * sizeof(WordCand));
    }
    WordCand *c = &list->items[list->len++];
    c->state = (Word *)xmalloc(sizeof(Word));
    *c->state = *word;
    c->handle = word->handle_id;
    c->seq = ++g_cand_seq;
    c->owner = NULL;
    cand_select(parser, word->name);
}

/* The candidate with that handle, with its list and index. */
static WordCand *cand_by_handle(Dictionary *dict, int64_t handle, CandList **list_out, size_t *index_out) {
    for (size_t i = 0; i < dict->cands.cap; i++) {
        CandList *list = dict->cands.keys && dict->cands.keys[i] ? (CandList *)dict->cands.values[i] : NULL;
        for (size_t k = 0; list && k < list->len; k++) {
            if (list->items[k].handle == handle) {
                if (list_out) *list_out = list;
                if (index_out) *index_out = k;
                return &list->items[k];
            }
        }
    }
    return NULL;
}

static void event_subs_drop_owner(int64_t owner);

/* Removes a candidate and selects again. */
static void cand_remove(Parser *parser, CandList *list, size_t index) {
    char *name = str_dup(list->items[index].state->name);
    event_subs_drop_owner(list->items[index].handle);
    memmove(&list->items[index], &list->items[index + 1], (list->len - index - 1) * sizeof(WordCand));
    list->len--;
    cand_select(parser, name);
    if (!list->len) strmap_set(&parser->dictionary->words, name, NULL);
    free(name);
}

/* The candidate of `name` that `pack` owns, or NULL. */
static WordCand *cand_owned_by(Dictionary *dict, const char *name, const char *pack, size_t *index) {
    CandList *list = cand_list(dict, name, false);
    for (size_t i = 0; list && i < list->len; i++) {
        if (list->items[i].owner && strcmp(list->items[i].owner, pack) == 0) {
            if (index) *index = i;
            return &list->items[i];
        }
    }
    return NULL;
}

static void lang_show_owned(Parser *parser, LangPack *pack, bool show) {
    for (size_t i = 0; i < pack->owned_len; i++) {
        if (cand_list(parser->dictionary, pack->owned[i], false)) {
            cand_select(parser, pack->owned[i]);    /* its owned candidate is (in)eligible now */
            continue;
        }
        if (show) {
            if (pack->hidden[i]) {
                dictionary_register(parser->dictionary, pack->hidden[i]);
                pack->hidden[i] = NULL;
            }
        } else {
            Word *word = dictionary_lookup(parser->dictionary, pack->owned[i]);
            if (word) {
                pack->hidden[i] = word;
                strmap_set(&parser->dictionary->words, pack->owned[i], NULL);
            }
        }
    }
}

/* ct-lang-create [* | name] -> [* | created] */
static void ct_intrinsic_lang_create(CompileTimeVM *vm) {
    Parser *parser = vm->parser;
    const char *name = ct_pop_pack_name(vm, "ct-lang-create", "pack name");
    if (lang_find(parser, name)) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    if (parser->pack_len + 1 > parser->pack_cap) {
        parser->pack_cap = parser->pack_cap ? parser->pack_cap * 2 : 4;
        parser->packs = (LangPack *)xrealloc(parser->packs, parser->pack_cap * sizeof(LangPack));
    }
    LangPack *pack = &parser->packs[parser->pack_len++];
    memset(pack, 0, sizeof(*pack));
    pack->name = str_dup(name);
    pack->metadata = ct_map_new();
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ct-lang-exists? [* | name] -> [* | flag] */
static void ct_intrinsic_lang_exists(CompileTimeVM *vm) {
    const char *name = ct_pop_pack_name(vm, "ct-lang-exists?", "pack name");
    ct_stack_push(&vm->stack, ct_make_int(lang_find(vm->parser, name) != NULL));
}

static void ct_lang_set_active(CompileTimeVM *vm, const char *word, bool active) {
    LangPack *pack = ct_pop_pack(vm, word);
    if (pack->active == active) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    pack->active = active;
    lang_show_owned(vm->parser, pack, active);
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ct-lang-activate / ct-lang-deactivate [* | name] -> [* | changed] */
static void ct_intrinsic_lang_activate(CompileTimeVM *vm) { ct_lang_set_active(vm, "ct-lang-activate", true); }
static void ct_intrinsic_lang_deactivate(CompileTimeVM *vm) { ct_lang_set_active(vm, "ct-lang-deactivate", false); }

static int lang_hook_cmp(const void *a, const void *b) {
    const LangHook *x = *(const LangHook *const *)a, *y = *(const LangHook *const *)b;
    if (x->priority != y->priority) return x->priority > y->priority ? -1 : 1;    /* higher first */
    return x->id > y->id ? -1 : (x->id < y->id);                                 /* later first */
}

/* ct-lang-status [* | name] -> [*, status | found] */
static void ct_intrinsic_lang_status(CompileTimeVM *vm) {
    const char *name = ct_pop_pack_name(vm, "ct-lang-status", "pack name");
    LangPack *pack = lang_find(vm->parser, name);
    if (!pack) {
        ct_stack_push(&vm->stack, ct_make_nil());
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    LangHook **order = (LangHook **)xmalloc((pack->hook_len ? pack->hook_len : 1) * sizeof(LangHook *));
    for (size_t i = 0; i < pack->hook_len; i++) order[i] = &pack->hooks[i];
    qsort(order, pack->hook_len, sizeof(LangHook *), lang_hook_cmp);
    CtList *hooks = ct_list_new();
    for (size_t i = 0; i < pack->hook_len; i++) {
        CtMap *h = ct_map_new();
        ct_map_put(h, ct_str_key("handle"), ct_make_handle(CT_HANDLE_TOKEN_HOOK, order[i]->id));
        ct_map_put(h, ct_str_key("handler"), ct_make_str(order[i]->handler));
        ct_map_put(h, ct_str_key("priority"), ct_make_int(order[i]->priority));
        ct_map_put(h, ct_str_key("enabled?"), ct_make_int(order[i]->enabled));
        ct_map_put(h, ct_str_key("active?"), ct_make_int(order[i]->enabled && pack->active));
        VEC_PUSH(&hooks->items, ct_make_map(h));
    }
    free(order);
    CtList *words = ct_list_new(), *macros = ct_list_new();
    for (size_t i = 0; i < pack->owned_len; i++) {
        VEC_PUSH(&(pack->owned_macro[i] ? macros : words)->items, ct_make_str(pack->owned[i]));
    }
    CtMap *status = ct_map_new();
    CtPtrPairVec memo;
    VEC_INIT(&memo);
    ct_map_put(status, ct_str_key("name"), ct_make_str(pack->name));
    ct_map_put(status, ct_str_key("active"), ct_make_int(pack->active));
    ct_map_put(status, ct_str_key("metadata"), ct_deep_clone(ct_make_map(pack->metadata), &memo));
    ct_map_put(status, ct_str_key("token_hooks"), ct_make_list(hooks));
    ct_map_put(status, ct_str_key("words"), ct_make_list(words));
    ct_map_put(status, ct_str_key("macros"), ct_make_list(macros));
    ct_map_put(status, ct_str_key("reader_rewrites"), ct_make_list(rw_pack_rules(vm->parser, pack->name, 0)));
    ct_map_put(status, ct_str_key("grammar_rewrites"), ct_make_list(rw_pack_rules(vm->parser, pack->name, 1)));
    free(memo.data);
    ct_stack_push(&vm->stack, ct_make_map(status));
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ct-lang-add-token-hook [*, pack | handler] -> [* | handle] */
static void ct_intrinsic_lang_add_token_hook(CompileTimeVM *vm) {
    const char *handler = ct_pop_pack_name(vm, "ct-lang-add-token-hook", "handler name");
    LangPack *pack = ct_pop_pack(vm, "ct-lang-add-token-hook");
    if (pack->hook_len + 1 > pack->hook_cap) {
        pack->hook_cap = pack->hook_cap ? pack->hook_cap * 2 : 4;
        pack->hooks = (LangHook *)xrealloc(pack->hooks, pack->hook_cap * sizeof(LangHook));
    }
    LangHook *hook = &pack->hooks[pack->hook_len++];
    hook->id = ++vm->parser->hook_counter;
    hook->handler = str_dup(handler);
    hook->priority = 0;
    hook->enabled = true;
    ct_stack_push(&vm->stack, ct_make_handle(CT_HANDLE_TOKEN_HOOK, hook->id));
}

/* ct-lang-remove-token-hook [* | handle] -> [* | removed] */
static void ct_intrinsic_lang_remove_token_hook(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_HANDLE || v.sub != CT_HANDLE_TOKEN_HOOK) {
        char *msg = str_printf("ct-lang-remove-token-hook expects a TokenHookHandle, got %s",
                               ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    Parser *parser = vm->parser;
    for (size_t p = 0; p < parser->pack_len; p++) {
        LangPack *pack = &parser->packs[p];
        for (size_t i = 0; i < pack->hook_len; i++) {
            if (pack->hooks[i].id == v.as.i64) {
                memmove(&pack->hooks[i], &pack->hooks[i + 1], (pack->hook_len - i - 1) * sizeof(LangHook));
                pack->hook_len--;
                ct_stack_push(&vm->stack, ct_make_int(1));
                return;
            }
        }
    }
    ct_stack_push(&vm->stack, ct_make_int(0));
}

static void ct_lang_adopt(CompileTimeVM *vm, const char *word_name, bool macro) {
    const char *name = ct_pop_pack_name(vm, word_name, "resource name");
    LangPack *pack = ct_pop_pack(vm, word_name);
    Word *word = dictionary_lookup(vm->parser->dictionary, name);
    bool is_macro = word && (word->macro_body || word->macro_expansion);
    /* A name whose candidates are all ineligible is still of their kind. */
    CandList *kinds = word && !word->handle_id ? cand_list(vm->parser->dictionary, name, false) : NULL;
    if (kinds && kinds->len) is_macro = kinds->items[0].state->macro_body || kinds->items[0].state->macro_expansion;
    if (!word || is_macro != macro) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    /* The pack owns the selected candidate (not one already owned). */
    WordCand *selected = cand_selected(vm->parser->dictionary, word);
    if (selected) {
        if (selected->owner) {
            ct_stack_push(&vm->stack, ct_make_int(0));
            return;
        }
        int64_t handle = selected->handle;
        /* It replaces the candidate the pack owned under that name. */
        size_t old_index;
        if (cand_owned_by(vm->parser->dictionary, name, pack->name, &old_index)) {
            cand_remove(vm->parser, cand_list(vm->parser->dictionary, name, false), old_index);
        }
        selected = cand_by_handle(vm->parser->dictionary, handle, NULL, NULL);
        selected->owner = str_dup(pack->name);
    }
    for (size_t i = 0; i < pack->owned_len; i++) {
        if (strcmp(pack->owned[i], name) == 0) {
            if (selected && !pack->active) cand_select(vm->parser, name);
            ct_stack_push(&vm->stack, ct_make_int(selected ? 1 : 1));
            return;
        }
    }
    if (pack->owned_len + 1 > pack->owned_cap) {
        pack->owned_cap = pack->owned_cap ? pack->owned_cap * 2 : 8;
        pack->owned = (char **)xrealloc(pack->owned, pack->owned_cap * sizeof(char *));
        pack->owned_macro = (bool *)xrealloc(pack->owned_macro, pack->owned_cap * sizeof(bool));
        pack->hidden = (Word **)xrealloc(pack->hidden, pack->owned_cap * sizeof(Word *));
    }
    pack->owned[pack->owned_len] = str_dup(name);
    pack->owned_macro[pack->owned_len] = macro;
    pack->hidden[pack->owned_len] = NULL;
    pack->owned_len++;
    if (selected) {
        if (!pack->active) cand_select(vm->parser, name);
    } else if (!pack->active) {
        lang_show_owned(vm->parser, pack, false);
    }
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ct-lang-register-word / -macro [*, pack | name] -> [* | ok]: the pack owns
 * the word, which then works only while the pack is active. */
static void ct_intrinsic_lang_register_word(CompileTimeVM *vm) { ct_lang_adopt(vm, "ct-lang-register-word", false); }
static void ct_intrinsic_lang_register_macro(CompileTimeVM *vm) { ct_lang_adopt(vm, "ct-lang-register-macro", true); }

/* Run the active packs' token hooks on a token, highest priority (then
 * latest) first; a hook leaving a true value consumes the token. */
static bool parser_run_pack_hooks(Parser *parser, Token token) {
    size_t total = 0;
    for (size_t p = 0; p < parser->pack_len; p++) {
        if (parser->packs[p].active) total += parser->packs[p].hook_len;
    }
    if (!total) return false;
    LangHook **chain = (LangHook **)xmalloc(total * sizeof(LangHook *));
    char **handlers = (char **)xmalloc(total * sizeof(char *));
    size_t n = 0;
    for (size_t p = 0; p < parser->pack_len; p++) {
        if (!parser->packs[p].active) continue;
        for (size_t i = 0; i < parser->packs[p].hook_len; i++) {
            if (parser->packs[p].hooks[i].enabled) chain[n++] = &parser->packs[p].hooks[i];
        }
    }
    qsort(chain, n, sizeof(LangHook *), lang_hook_cmp);
    for (size_t i = 0; i < n; i++) handlers[i] = chain[i]->handler;    /* pinned: hooks may change the packs */
    bool handled = false;
    for (size_t i = 0; i < n && !handled; i++) {
        Word *hook = dictionary_lookup(parser->dictionary, handlers[i]);
        if (!hook) {
            fprintf(stderr, "[error] token hook '%s' is not defined (on token '%s')\n", handlers[i], token.lexeme);
            exit(1);
        }
        size_t depth = parser->ct_vm->stack.len;
        ct_stack_push(&parser->ct_vm->stack, ct_make_token(token));
        parser_push_exp_ctx(parser, "token-hook", handlers[i], token);
        ct_word_call(parser->ct_vm, hook);
        parser_pop_exp_ctx(parser);
        if (parser->ct_vm->stack.len != depth + 1) {
            fprintf(stderr, "[error] token hook '%s' must have the stack effect [* | token] -> [* | handled?]\n",
                    handlers[i]);
            exit(1);
        }
        handled = ct_truthy(ct_stack_pop(&parser->ct_vm->stack));
    }
    free(chain);
    free(handlers);
    return handled;
}

/* ---- Declared stack effects -------------------------------------------- */

static int64_t ct_pop_effect_count(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    if (v.kind == CT_NIL) return -1;
    if (v.kind != CT_INT || v.as.i64 < 0) {
        char *msg = str_printf("%s: a count must be a non-negative integer or nil, got %s", word, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    return v.as.i64;
}

/* ct-definition-set-effect [*, name, inputs | outputs] -> [* | ok]: declare
 * a word's stack effect in cells (nil: unknown). */
static void ct_intrinsic_definition_set_effect(CompileTimeVM *vm) {
    int64_t outputs = ct_pop_effect_count(vm, "ct-definition-set-effect");
    int64_t inputs = ct_pop_effect_count(vm, "ct-definition-set-effect");
    const char *name = ct_pop_definition_string(vm, "ct-definition-set-effect", "name");
    Word *word = dictionary_lookup(vm->dictionary, name);
    if (!word || !(word->definition || word->asm_def)) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    word->effect_inputs = inputs;
    word->effect_outputs = outputs;
    word->effect_declared = true;
    StackEffect *fx = word->definition ? &word->definition->fx : &word->asm_def->fx;
    fx->has_in = inputs >= 0;
    fx->has_out = outputs >= 0;
    fx->in = inputs >= 0 ? (int)inputs : 0;
    fx->out = outputs >= 0 ? (int)outputs : 0;
    fx->exact = fx->has_in && fx->has_out;
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ct-definition-effect [* | name] -> [*, inputs, outputs | found] */
static void ct_intrinsic_definition_effect(CompileTimeVM *vm) {
    const char *name = ct_pop_definition_string(vm, "ct-definition-effect", "name");
    Word *word = dictionary_lookup(vm->dictionary, name);
    if (!word || !(word->definition || word->asm_def)) {
        ct_stack_push(&vm->stack, ct_make_nil());
        ct_stack_push(&vm->stack, ct_make_nil());
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    bool known = word->effect_declared;
    ct_stack_push(&vm->stack, known && word->effect_inputs >= 0 ? ct_make_int(word->effect_inputs) : ct_make_nil());
    ct_stack_push(&vm->stack, known && word->effect_outputs >= 0 ? ct_make_int(word->effect_outputs) : ct_make_nil());
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ---- The rewrite engine -------------------------------------------------
 * Reader- and grammar-stage rewrites, as in the Python compiler: a rule's
 * pattern is matched on the tokens at the parser's cursor (reader rules
 * before token hooks, grammar rules after them), and the matched tokens are
 * replaced; the parser then reads the replacement.  Rules carry a priority,
 * an enabled flag, a pipeline (only rules on an active pipeline apply), an
 * optional guard word and an owning language pack.  A step budget and loop
 * detection stop runaway rewriting.  Handles are integer ids. */

enum { RW_LIT, RW_WILD, RW_CAP };

typedef struct {
    int kind;
    char *text;          /* literal, or capture name */
    char *constraint;
    bool negated;
    int min_count;
    int max_count;       /* -1: unbounded */
    bool multi;          /* a capture bound to a lexeme sequence */
} RwPiece;

typedef struct {
    int kind;            /* 0 literal, 1 single capture, 2 sequence capture */
    char *text;
} RwRepl;

typedef struct RwRule {
    int id;
    int stage;           /* 0 reader, 1 grammar */
    int order;
    char *name;
    StrVec pattern;      /* as given, for payloads */
    StrVec replacement;
    RwPiece *pieces;
    size_t npieces;
    int *min_suffix;
    RwRepl *repl;
    size_t nrepl;
    int64_t priority;
    bool enabled;
    char *pipeline;
    char *guard;
    char *owner;         /* language pack, or NULL */
    int64_t applied;
} RwRule;

typedef struct {
    int64_t step;
    RwRule *rule;
} RwSeen;

typedef struct {
    bool valid;
    size_t start, tail, length;
    StrMap states;       /* "length\x1emiddle" -> RwSeen */
} RwWindow;

typedef struct {
    int64_t count;
    int64_t limit;       /* -1: the engine's max_steps */
    RwWindow windows[2];
    CtList *patches;     /* NULL for the live parse */
} RwRun;

typedef struct RwEngine {
    RwRule **rules[2];
    size_t nrules[2], caprules[2];
    StrVec pipelines[2];
    StrVec *scope_stack;           /* pairs: reader, grammar */
    size_t scope_len, scope_cap;
    int64_t max_steps;
    bool loop_detection;
    CtList *loop_reports;
    int next_id;
    int generated;
    RwRun live;
} RwEngine;

static const char *rw_stage_names[2] = {"reader", "grammar"};

static RwEngine *rw_engine(Parser *parser) {
    if (!parser->rewrites) {
        RwEngine *e = (RwEngine *)xmalloc(sizeof(RwEngine));
        memset(e, 0, sizeof(*e));
        for (int s = 0; s < 2; s++) {
            VEC_INIT(&e->pipelines[s]);
            VEC_PUSH(&e->pipelines[s], str_dup("default"));
        }
        e->max_steps = 100000;
        e->loop_detection = true;
        e->loop_reports = ct_list_new();
        e->live.limit = -1;
        parser->rewrites = e;
    }
    return parser->rewrites;
}

static bool rw_pipeline_active(RwEngine *e, int stage, const char *name) {
    for (size_t i = 0; i < e->pipelines[stage].len; i++) {
        if (strcmp(e->pipelines[stage].data[i], name) == 0) return true;
    }
    return false;
}

static bool rw_eligible(Parser *parser, RwEngine *e, RwRule *rule) {
    if (!rule->enabled || !rw_pipeline_active(e, rule->stage, rule->pipeline)) return false;
    if (!rule->owner) return true;
    LangPack *pack = lang_find(parser, rule->owner);
    return pack && pack->active;
}

/* priority descending, then registration order */
static int rw_rank_cmp(const void *a, const void *b) {
    const RwRule *x = *(RwRule *const *)a, *y = *(RwRule *const *)b;
    if (x->priority != y->priority) return x->priority > y->priority ? -1 : 1;
    return x->order - y->order;
}

static void rw_sort(RwEngine *e, int stage) {
    qsort(e->rules[stage], e->nrules[stage], sizeof(RwRule *), rw_rank_cmp);
}

static RwRule *rw_resolve(RwEngine *e, int64_t id) {
    for (int s = 0; s < 2; s++) {
        for (size_t i = 0; i < e->nrules[s]; i++) {
            if (e->rules[s][i]->id == id) return e->rules[s][i];
        }
    }
    return NULL;
}

/* -- Compiling a rule -- */

static void rw_bad_piece(CompileTimeVM *vm, const char *piece, const char *reason) {
    char *msg = str_printf("invalid rewrite pattern element '%s': %s", piece, reason);
    ct_trace_error(vm, msg);
}

static bool rw_capture_parts(const char *body, bool *variadic, char **name, char **constraint) {
    /* \$(\*?)([A-Za-z_][A-Za-z0-9_]*|[0-9]+)(?::(.*))? */
    const char *p = body + 1;
    *variadic = false;
    if (*p == '*') {
        *variadic = true;
        p++;
    }
    const char *start = p;
    if (isdigit((unsigned char)*p)) {
        while (isdigit((unsigned char)*p)) p++;
    } else if (isalpha((unsigned char)*p) || *p == '_') {
        while (isalnum((unsigned char)*p) || *p == '_') p++;
    } else {
        return false;
    }
    *name = ct_strndup(start, (size_t)(p - start));
    *constraint = NULL;
    if (*p == ':') {
        *constraint = str_dup(p + 1);
    } else if (*p) {
        return false;
    }
    return true;
}

static bool rw_constraint_known(const char *c) {
    static const char *known[] = {"any", "ident", "int", "float", "number", "string", "char", "literal", NULL};
    for (int i = 0; known[i]; i++) {
        if (strcmp(known[i], c) == 0) return true;
    }
    return false;
}

static void rw_quantifier(char q, int *min_count, int *max_count) {
    *min_count = 1;
    *max_count = 1;
    if (q == '?') { *min_count = 0; *max_count = 1; }
    else if (q == '*') { *min_count = 0; *max_count = -1; }
    else if (q == '+') { *min_count = 1; *max_count = -1; }
}

static RwPiece rw_parse_piece(CompileTimeVM *vm, const char *piece) {
    RwPiece out = {0};
    if (!*piece) rw_bad_piece(vm, piece, "pattern elements must be nonempty strings");
    char *body = str_dup(piece);
    size_t len = strlen(body);
    if (body[0] == '!' && len > 1) {
        out.negated = true;
        memmove(body, body + 1, len);
        len--;
    }
    if (body[0] == '\\') {
        if (len == 1) rw_bad_piece(vm, piece, "an element of only '\\' is invalid");
        out.kind = RW_LIT;
        out.text = str_dup(body + 1);
        out.min_count = out.max_count = 1;
        return out;
    }
    if (body[0] == '$' && len > 1) {
        char q = 0;
        if (len > 2 && strchr("?*+", body[len - 1])) {
            q = body[len - 1];
            body[--len] = '\0';
        }
        bool variadic;
        char *name, *constraint;
        if (!rw_capture_parts(body, &variadic, &name, &constraint)) {
            rw_bad_piece(vm, piece, "malformed capture; write '\\' before it to match the text literally");
        }
        if (constraint && !rw_constraint_known(constraint)) {
            if (strcmp(constraint, "syntax") == 0) {
                rw_bad_piece(vm, piece, "the 'syntax' constraint is only valid in match patterns; rewrites see Tokens");
            }
            rw_bad_piece(vm, piece, "unknown constraint; use one of any, char, float, ident, int, literal, number, "
                                    "string");
        }
        if (out.negated && (variadic || q)) {
            rw_bad_piece(vm, piece, "negation cannot combine with a variadic capture or a quantifier");
        }
        if (variadic && q) rw_bad_piece(vm, piece, "a '$*' sequence capture cannot take a quantifier");
        out.kind = RW_CAP;
        out.text = name;
        out.constraint = constraint;
        if (out.negated) {
            out.min_count = out.max_count = 1;
        } else if (variadic) {
            out.min_count = 0;
            out.max_count = -1;
            out.multi = true;
        } else {
            rw_quantifier(q, &out.min_count, &out.max_count);
            out.multi = q != 0;
        }
        return out;
    }
    if (strcmp(body, "*") == 0) {
        if (out.negated) rw_bad_piece(vm, piece, "the wildcard '*' cannot be negated");
        out.kind = RW_WILD;
        out.text = str_dup("*");
        out.min_count = out.max_count = 1;
        return out;
    }
    char q = 0;
    if (len > 1 && strchr("?*+", body[len - 1])) {
        q = body[len - 1];
        body[--len] = '\0';
        if (strcmp(body, "*") == 0) {
            rw_bad_piece(vm, piece, "the wildcard '*' cannot take a quantifier; write '\\*' for a literal '*'");
        }
        if (out.negated) rw_bad_piece(vm, piece, "negation cannot combine with a quantifier");
    }
    out.kind = RW_LIT;
    out.text = body;
    rw_quantifier(q, &out.min_count, &out.max_count);
    return out;
}

static StrVec rw_pop_strings(CompileTimeVM *vm, const char *what) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_LIST) {
        char *msg = str_printf("rewrite %s must be a list of strings, got %s", what, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    StrVec out;
    VEC_INIT(&out);
    for (size_t i = 0; i < v.as.list->items.len; i++) {
        CtValue item = v.as.list->items.data[i];
        if (item.kind != CT_STR) {
            char *msg = str_printf("rewrite %s must be a list of strings, got a %s in it", what,
                                   ct_kind_name(item.kind));
            ct_trace_error(vm, msg);
        }
        VEC_PUSH(&out, str_dup(item.as.str));
    }
    return out;
}

static RwRule *rw_compile(CompileTimeVM *vm, StrVec pattern, StrVec replacement) {
    RwRule *rule = (RwRule *)xmalloc(sizeof(RwRule));
    memset(rule, 0, sizeof(*rule));
    rule->pattern = pattern;
    rule->replacement = replacement;
    rule->npieces = pattern.len;
    rule->pieces = (RwPiece *)xmalloc((pattern.len ? pattern.len : 1) * sizeof(RwPiece));
    int total_min = 0;
    for (size_t i = 0; i < pattern.len; i++) {
        rule->pieces[i] = rw_parse_piece(vm, pattern.data[i]);
        total_min += rule->pieces[i].min_count;
    }
    for (size_t i = 0; i < rule->npieces; i++) {
        RwPiece *a = &rule->pieces[i];
        if (a->kind != RW_CAP || a->negated) continue;
        for (size_t j = 0; j < i; j++) {
            RwPiece *b = &rule->pieces[j];
            if (b->kind == RW_CAP && !b->negated && strcmp(a->text, b->text) == 0 && a->multi != b->multi) {
                char *msg = str_printf("rewrite capture '%s' mixes single-token and sequence shapes", a->text);
                ct_trace_error(vm, msg);
            }
        }
    }
    if (total_min < 1) ct_trace_error(vm, "a rewrite pattern must match at least one token");
    rule->min_suffix = (int *)xmalloc((rule->npieces + 1) * sizeof(int));
    rule->min_suffix[rule->npieces] = 0;
    for (size_t i = rule->npieces; i > 0; i--) {
        rule->min_suffix[i - 1] = rule->min_suffix[i] + rule->pieces[i - 1].min_count;
    }
    rule->nrepl = replacement.len;
    rule->repl = (RwRepl *)xmalloc((replacement.len ? replacement.len : 1) * sizeof(RwRepl));
    for (size_t i = 0; i < replacement.len; i++) {
        const char *el = replacement.data[i];
        RwRepl *r = &rule->repl[i];
        if (!*el) ct_trace_error(vm, "rewrite replacement elements must be nonempty strings");
        if (el[0] == '\\') {
            if (!el[1]) ct_trace_error(vm, "a replacement element of only '\\' is invalid");
            r->kind = 0;
            r->text = str_dup(el + 1);
            continue;
        }
        if (el[0] != '$' || !el[1]) {
            r->kind = 0;
            r->text = str_dup(el);
            continue;
        }
        bool sequence;
        char *name, *constraint;
        if (!rw_capture_parts(el, &sequence, &name, &constraint) || constraint) {
            char *msg = str_printf("invalid replacement reference '%s': references are '$name' or '$*name' without "
                                   "a constraint; write '\\%s' for the literal", el, el);
            ct_trace_error(vm, msg);
        }
        int shape = -1;
        for (size_t j = 0; j < rule->npieces; j++) {
            RwPiece *p = &rule->pieces[j];
            if (p->kind == RW_CAP && !p->negated && strcmp(p->text, name) == 0) shape = p->multi;
        }
        if (shape < 0) {
            char *msg = str_printf("replacement reference '%s' is not bound by the pattern", el);
            ct_trace_error(vm, msg);
        }
        if (sequence != (bool)shape) {
            char *msg = sequence
                ? str_printf("replacement reference '%s' needs a sequence capture; '$%s' binds one token", el, name)
                : str_printf("replacement reference '%s' needs a single-token capture; '%s' binds a sequence, use "
                             "'$*%s'", el, name, name);
            ct_trace_error(vm, msg);
        }
        r->kind = sequence ? 2 : 1;
        r->text = name;
    }
    rule->priority = 0;
    rule->enabled = true;
    rule->pipeline = str_dup("default");
    return rule;
}

static int64_t rw_register(CompileTimeVM *vm, int stage, const char *name, StrVec pattern, StrVec replacement,
                           const char *owner) {
    RwEngine *e = rw_engine(vm->parser);
    RwRule *rule = rw_compile(vm, pattern, replacement);
    rule->stage = stage;
    rule->id = ++e->next_id;
    rule->order = rule->id;
    rule->name = name ? str_dup(name) : str_printf("%s-rewrite-%d", rw_stage_names[stage], e->generated++);
    rule->owner = owner ? str_dup(owner) : NULL;
    if (e->nrules[stage] + 1 > e->caprules[stage]) {
        e->caprules[stage] = e->caprules[stage] ? e->caprules[stage] * 2 : 8;
        e->rules[stage] = (RwRule **)xrealloc(e->rules[stage], e->caprules[stage] * sizeof(RwRule *));
    }
    e->rules[stage][e->nrules[stage]++] = rule;
    rw_sort(e, stage);
    return rule->id;
}

/* -- Matching -- */

typedef struct {
    char **names;
    bool *multi;
    char **single;
    StrVec *seq;
    size_t len, cap;
} RwCaptures;

static RwCaptures rw_caps_copy(const RwCaptures *c, size_t extra) {
    RwCaptures out = {0};
    out.cap = c->len + extra + 1;
    out.names = (char **)xmalloc(out.cap * sizeof(char *));
    out.multi = (bool *)xmalloc(out.cap * sizeof(bool));
    out.single = (char **)xmalloc(out.cap * sizeof(char *));
    out.seq = (StrVec *)xmalloc(out.cap * sizeof(StrVec));
    for (size_t i = 0; i < c->len; i++) {
        out.names[i] = c->names[i];
        out.multi[i] = c->multi[i];
        out.single[i] = c->single[i];
        out.seq[i] = c->seq[i];
    }
    out.len = c->len;
    return out;
}

static long rw_caps_find(const RwCaptures *c, const char *name) {
    for (size_t i = 0; i < c->len; i++) {
        if (strcmp(c->names[i], name) == 0) return (long)i;
    }
    return -1;
}

static bool rw_accepts(const RwPiece *p, const char *lexeme) {
    if (p->kind == RW_LIT) return strcmp(lexeme, p->text) == 0;
    if (p->kind == RW_WILD) return true;
    return !p->constraint || ct_match_kind(lexeme, p->constraint);
}

/* Match pieces[index:] from token pos; repetitions try larger counts
 * first and backtrack.  On success *end and *caps are set. */
static bool rw_step(RwRule *rule, Token *tokens, size_t count, size_t index, size_t pos, RwCaptures *caps,
                    size_t *end) {
    if (index == rule->npieces) {
        *end = pos;
        return true;
    }
    RwPiece *piece = &rule->pieces[index];
    long budget = (long)count - (long)pos - rule->min_suffix[index + 1];
    long low = piece->min_count;
    if (budget < low) return false;
    if (piece->negated) {
        if (rw_accepts(piece, tokens[pos].lexeme)) return false;
        return rw_step(rule, tokens, count, index + 1, pos + 1, caps, end);
    }
    long high = piece->max_count < 0 ? budget : (budget < piece->max_count ? budget : piece->max_count);
    long run = 0;
    while (run < high && rw_accepts(piece, tokens[pos + (size_t)run].lexeme)) run++;
    if (run < low) return false;
    for (long take = run; take >= low; take--) {
        RwCaptures next = *caps;
        bool fresh = false;
        if (piece->kind == RW_CAP) {
            long at = rw_caps_find(caps, piece->text);
            if (at >= 0) {
                bool same;
                if (piece->multi) {
                    same = caps->seq[at].len == (size_t)take;
                    for (long k = 0; same && k < take; k++) {
                        same = strcmp(caps->seq[at].data[k], tokens[pos + (size_t)k].lexeme) == 0;
                    }
                } else {
                    same = strcmp(caps->single[at], tokens[pos].lexeme) == 0;
                }
                if (!same) continue;
            } else {
                next = rw_caps_copy(caps, 1);
                fresh = true;
                next.names[next.len] = piece->text;
                next.multi[next.len] = piece->multi;
                next.single[next.len] = piece->multi ? NULL : tokens[pos].lexeme;
                VEC_INIT(&next.seq[next.len]);
                if (piece->multi) {
                    for (long k = 0; k < take; k++) VEC_PUSH(&next.seq[next.len], tokens[pos + (size_t)k].lexeme);
                }
                next.len++;
            }
        }
        if (rw_step(rule, tokens, count, index + 1, pos + (size_t)take, &next, end)) {
            *caps = next;
            return true;
        }
        (void)fresh;
    }
    return false;
}

static StrVec rw_build(RwRule *rule, RwCaptures *caps) {
    StrVec out;
    VEC_INIT(&out);
    for (size_t i = 0; i < rule->nrepl; i++) {
        RwRepl *r = &rule->repl[i];
        if (r->kind == 0) {
            VEC_PUSH(&out, r->text);
            continue;
        }
        long at = rw_caps_find(caps, r->text);
        if (r->kind == 1) {
            VEC_PUSH(&out, caps->single[at]);
        } else {
            for (size_t k = 0; k < caps->seq[at].len; k++) VEC_PUSH(&out, caps->seq[at].data[k]);
        }
    }
    return out;
}

static CtList *rw_string_list(StrVec *v, size_t from, size_t to) {
    CtList *list = ct_list_new();
    for (size_t i = from; i < to; i++) VEC_PUSH(&list->items, ct_make_str(v->data[i]));
    return list;
}

static CtList *rw_token_lexemes(Token *tokens, size_t from, size_t to) {
    CtList *list = ct_list_new();
    for (size_t i = from; i < to; i++) VEC_PUSH(&list->items, ct_make_str(tokens[i].lexeme));
    return list;
}

static bool rw_run_guard(CompileTimeVM *vm, RwRule *rule, size_t start, size_t end, RwCaptures *caps) {
    Word *word = dictionary_lookup(vm->dictionary, rule->guard);
    if (!word) {
        char *msg = str_printf("%s rewrite '%s' (handle %d) guard '%s': the word is not defined",
                               rw_stage_names[rule->stage], rule->name, rule->id, rule->guard);
        ct_trace_error(vm, msg);
    }
    CtMap *payload = ct_map_new();
    ct_map_put(payload, ct_str_key("stage"), ct_make_str(rw_stage_names[rule->stage]));
    ct_map_put(payload, ct_str_key("handle"), ct_make_handle(CT_HANDLE_REWRITE, rule->id));
    ct_map_put(payload, ct_str_key("rule"), ct_make_str(rule->name));
    ct_map_put(payload, ct_str_key("start"), ct_make_int((int64_t)start));
    ct_map_put(payload, ct_str_key("end"), ct_make_int((int64_t)end));
    ct_map_put(payload, ct_str_key("pattern"), ct_make_list(rw_string_list(&rule->pattern, 0, rule->pattern.len)));
    ct_map_put(payload, ct_str_key("replacement"),
               ct_make_list(rw_string_list(&rule->replacement, 0, rule->replacement.len)));
    CtMap *captures = ct_map_new();
    for (size_t i = 0; i < caps->len; i++) {
        ct_map_put(captures, ct_str_key(caps->names[i]),
                   caps->multi[i] ? ct_make_list(rw_string_list(&caps->seq[i], 0, caps->seq[i].len))
                                  : ct_make_str(caps->single[i]));
    }
    ct_map_put(payload, ct_str_key("captures"), ct_make_map(captures));
    size_t depth = vm->stack.len;
    ct_stack_push(&vm->stack, ct_make_map(payload));
    ct_word_call(vm, word);
    if (vm->stack.len != depth + 1 || vm->stack.data[depth].kind != CT_INT) {
        char *msg = str_printf("%s rewrite '%s' (handle %d) guard '%s': stack effect must be 'payload -- applies?' "
                               "with an integer or boolean result", rw_stage_names[rule->stage], rule->name,
                               rule->id, rule->guard);
        ct_trace_error(vm, msg);
    }
    return ct_truthy(ct_stack_pop(&vm->stack));
}

/* -- Loop detection: the sequences seen since the stage was entered at
 * this cursor, keyed by length and the lexemes between the cursor and the
 * part of the original tail that is still unchanged. -- */

static char *rw_join(Token *tokens, size_t from, size_t to, StrVec *before, size_t bfrom, size_t bto) {
    CtText t = {0};
    ct_text_puts(&t, "");
    bool first = true;
    for (size_t i = bfrom; before && i < bto; i++) {
        if (!first) ct_text_puts(&t, "\x1f");
        ct_text_puts(&t, before->data[i]);
        first = false;
    }
    for (size_t i = from; i < to; i++) {
        if (!first) ct_text_puts(&t, "\x1f");
        ct_text_puts(&t, tokens[i].lexeme);
        first = false;
    }
    return t.data;
}

static void rw_check_loop(CompileTimeVM *vm, RwEngine *e, RwRun *run, RwRule *rule, Token *tokens, size_t length,
                          size_t start, size_t end, StrVec *replaced) {
    RwWindow *w = &run->windows[rule->stage];
    if (!w->valid || w->start != start || w->length != length) {
        w->valid = true;
        w->start = start;
        w->tail = length - start;
        w->length = length;
        strmap_init(&w->states);
        RwSeen *seen = (RwSeen *)xmalloc(sizeof(RwSeen));
        seen->step = run->count;
        seen->rule = NULL;
        char *key = str_printf("%zu\x1e", length);
        strmap_set(&w->states, key, seen);
        free(key);
    }
    size_t unchanged = length - end;
    if (unchanged < w->tail) {
        char *ext = rw_join(tokens, length - w->tail, length - unchanged, NULL, 0, 0);
        StrMap rebuilt;
        strmap_init(&rebuilt);
        for (size_t i = 0; i < w->states.cap; i++) {
            if (!w->states.keys[i] || !w->states.values[i]) continue;
            const char *old = w->states.keys[i];
            const char *middle = strchr(old, '\x1e') + 1;      /* "length\x1emiddle" */
            char *full = str_printf("%s%s%s", old, (*middle && *ext) ? "\x1f" : "", ext);
            strmap_set(&rebuilt, full, w->states.values[i]);
            free(full);
        }
        w->states = rebuilt;
        w->tail = unchanged;
        free(ext);
    }
    size_t new_length = length - (end - start) + replaced->len;
    char *middle = rw_join(tokens, end, length - w->tail, replaced, 0, replaced->len);
    char *key = str_printf("%zu\x1e%s", new_length, middle);
    RwSeen *previous = (RwSeen *)strmap_get(&w->states, key);
    int64_t step = run->count + 1;
    if (previous) {
        CtMap *report = ct_map_new();
        CtList *sequence = rw_token_lexemes(tokens, 0, start);
        for (size_t i = 0; i < replaced->len; i++) VEC_PUSH(&sequence->items, ct_make_str(replaced->data[i]));
        for (size_t i = end; i < length; i++) VEC_PUSH(&sequence->items, ct_make_str(tokens[i].lexeme));
        ct_map_put(report, ct_str_key("phase"), ct_make_str("rewrite-loop"));
        ct_map_put(report, ct_str_key("stage"), ct_make_str(rw_stage_names[rule->stage]));
        ct_map_put(report, ct_str_key("handle"), ct_make_handle(CT_HANDLE_REWRITE, rule->id));
        ct_map_put(report, ct_str_key("rule"), ct_make_str(rule->name));
        ct_map_put(report, ct_str_key("step"), ct_make_int(step));
        ct_map_put(report, ct_str_key("previous_step"), ct_make_int(previous->step));
        ct_map_put(report, ct_str_key("previous_handle"),
                   previous->rule ? ct_make_handle(CT_HANDLE_REWRITE, previous->rule->id) : ct_make_nil());
        ct_map_put(report, ct_str_key("previous_rule"),
                   previous->rule ? ct_make_str(previous->rule->name) : ct_make_nil());
        ct_map_put(report, ct_str_key("sequence"), ct_make_list(sequence));
        VEC_PUSH(&e->loop_reports->items, ct_make_map(report));
        char *seen = previous->rule
            ? str_printf("step %lld (%s rewrite '%s')", (long long)previous->step, rw_stage_names[rule->stage],
                         previous->rule->name)
            : str_printf("the sequence at entry to the %s stage (step %lld)", rw_stage_names[rule->stage],
                         (long long)previous->step);
        char *msg = str_printf("rewrite loop detected: %s rewrite '%s' (handle %d) at step %lld repeats %s",
                               rw_stage_names[rule->stage], rule->name, rule->id, (long long)step, seen);
        ct_trace_error(vm, msg);
    }
    RwSeen *seen = (RwSeen *)xmalloc(sizeof(RwSeen));
    seen->step = step;
    seen->rule = rule;
    strmap_set(&w->states, key, seen);
    free(key);
    free(middle);
}

/* Replace tokens[start:end] with the replacement, each token placed at the
 * first matched token. */
static void rw_splice(TokenVec *tokens, size_t start, size_t end, StrVec *replaced, RwRule *rule) {
    Token template = tokens->data[start];
    size_t old_len = tokens->len;
    size_t new_len = old_len - (end - start) + replaced->len;
    if (new_len > tokens->cap) {
        tokens->cap = new_len + 16;
        tokens->data = xrealloc(tokens->data, tokens->cap * sizeof(Token));
    }
    memmove(&tokens->data[start + replaced->len], &tokens->data[end], (old_len - end) * sizeof(Token));
    for (size_t i = 0; i < replaced->len; i++) {
        tokens->data[start + i] = token_derive(&template, replaced->data[i], rw_stage_names[rule->stage], rule->name,
                                               &template, NULL);
    }
    tokens->len = new_len;
}

static void rw_commit(CompileTimeVM *vm, RwEngine *e, RwRun *run, RwRule *rule, TokenVec *tokens, size_t start,
                      size_t end, StrVec *replaced) {
    int64_t limit = run->limit < 0 ? e->max_steps : run->limit;
    if (run->count >= limit) {
        char *msg = str_printf("rewrite step budget (%lld) exhausted: %s rewrite '%s' (handle %d) matched after "
                               "%lld committed application(s)", (long long)limit, rw_stage_names[rule->stage],
                               rule->name, rule->id, (long long)run->count);
        ct_trace_error(vm, msg);
    }
    if (e->loop_detection) {
        rw_check_loop(vm, e, run, rule, tokens->data, tokens->len, start, end, replaced);
    }
    CtList *before = rw_token_lexemes(tokens->data, start, end);
    rw_splice(tokens, start, end, replaced, rule);
    run->count++;
    rule->applied++;
    if (e->loop_detection) run->windows[rule->stage].length = tokens->len;
    if (run->patches) {
        CtMap *patch = ct_map_new();
        ct_map_put(patch, ct_str_key("stage"), ct_make_str(rw_stage_names[rule->stage]));
        ct_map_put(patch, ct_str_key("handle"), ct_make_handle(CT_HANDLE_REWRITE, rule->id));
        ct_map_put(patch, ct_str_key("rule"), ct_make_str(rule->name));
        ct_map_put(patch, ct_str_key("start"), ct_make_int((int64_t)start));
        ct_map_put(patch, ct_str_key("end"), ct_make_int((int64_t)end));
        ct_map_put(patch, ct_str_key("before"), ct_make_list(before));
        ct_map_put(patch, ct_str_key("after"), ct_make_list(rw_string_list(replaced, 0, replaced->len)));
        ct_map_put(patch, ct_str_key("priority"), ct_make_int(rule->priority));
        VEC_PUSH(&run->patches->items, ct_make_map(patch));
    }
}

/* Apply the first eligible rule (by priority, then registration) that
 * matches at `start`. */
static bool rw_apply_at(CompileTimeVM *vm, RwEngine *e, RwRun *run, int stage, TokenVec *tokens, size_t start) {
    size_t n = e->nrules[stage];
    if (!n || start >= tokens->len) return false;
    RwRule **snapshot = (RwRule **)xmalloc(n * sizeof(RwRule *));
    memcpy(snapshot, e->rules[stage], n * sizeof(RwRule *));
    bool applied = false;
    for (size_t i = 0; i < n && !applied; i++) {
        RwRule *rule = snapshot[i];
        if (!rw_eligible(vm->parser, e, rule)) continue;
        if (start + (size_t)rule->min_suffix[0] > tokens->len) continue;
        RwCaptures caps = {0};
        size_t end;
        if (!rw_step(rule, tokens->data, tokens->len, 0, start, &caps, &end)) continue;
        if (rule->guard && !rw_run_guard(vm, rule, start, end, &caps)) continue;
        StrVec replaced = rw_build(rule, &caps);
        rw_commit(vm, e, run, rule, tokens, start, end, &replaced);
        applied = true;
    }
    free(snapshot);
    return applied;
}

static bool rw_stage_has_rules(Parser *parser, RwEngine *e, int stage) {
    for (size_t i = 0; i < e->nrules[stage]; i++) {
        if (rw_eligible(parser, e, e->rules[stage][i])) return true;
    }
    return false;
}

/* The parser just read the token at pos-1: rewrite there if a rule of the
 * stage matches, and read again from the replacement. */
static bool parser_try_rewrite(Parser *parser, int stage) {
    RwEngine *e = parser->rewrites;
    if (!e || !rw_stage_has_rules(parser, e, stage) || parser->pos == 0) return false;
    parser_tokenize_all(parser);
    size_t start = parser->pos - 1;
    if (rw_apply_at(parser->ct_vm, e, &e->live, stage, &parser->tokens, start)) {
        parser->pos = start;
        return true;
    }
    return false;
}

/* -- Words -- */

static int rw_pop_stage(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    if (v.kind == CT_STR) {
        if (strcmp(v.as.str, "reader") == 0) return 0;
        if (strcmp(v.as.str, "grammar") == 0) return 1;
    }
    char *msg = str_printf("%s: stage must be \"reader\" or \"grammar\"", word);
    ct_trace_error(vm, msg);
    return 0;
}

static const char *rw_pop_name(CompileTimeVM *vm, const char *word, const char *what) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_STR || !v.as.str[0]) {
        char *msg = str_printf("%s: %s must be a nonempty string", word, what);
        ct_trace_error(vm, msg);
    }
    return v.as.str;
}

static bool rw_pop_flag(CompileTimeVM *vm, const char *word, const char *what) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_INT) {
        char *msg = str_printf("%s: %s must be an integer or boolean, got %s", word, what, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    return v.as.i64 != 0;
}

static int64_t rw_pop_handle(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_HANDLE || v.sub != CT_HANDLE_REWRITE) {
        char *msg = str_printf("%s expects a RewriteHandle, got %s", word, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    return v.as.i64;
}

static void ct_rw_add(CompileTimeVM *vm, int stage, bool named, const char *word) {
    StrVec replacement = rw_pop_strings(vm, "replacement");
    StrVec pattern = rw_pop_strings(vm, "pattern");
    const char *name = named ? rw_pop_name(vm, word, "rule name") : NULL;
    ct_stack_push(&vm->stack, ct_make_handle(CT_HANDLE_REWRITE, rw_register(vm, stage, name, pattern, replacement, NULL)));
}

/* ct-rewrite-add-reader / -grammar [*, pattern | replacement] -> [* | handle]
 * (-named: [*, name, pattern | replacement]) */
static void ct_intrinsic_rw_add_reader(CompileTimeVM *vm) { ct_rw_add(vm, 0, false, "ct-rewrite-add-reader"); }
static void ct_intrinsic_rw_add_reader_named(CompileTimeVM *vm) { ct_rw_add(vm, 0, true, "ct-rewrite-add-reader-named"); }
static void ct_intrinsic_rw_add_grammar(CompileTimeVM *vm) { ct_rw_add(vm, 1, false, "ct-rewrite-add-grammar"); }
static void ct_intrinsic_rw_add_grammar_named(CompileTimeVM *vm) {
    ct_rw_add(vm, 1, true, "ct-rewrite-add-grammar-named");
}

static void ct_lang_rw_add(CompileTimeVM *vm, int stage, const char *word) {
    StrVec replacement = rw_pop_strings(vm, "replacement");
    StrVec pattern = rw_pop_strings(vm, "pattern");
    const char *name = rw_pop_name(vm, word, "rule name");
    LangPack *pack = ct_pop_pack(vm, word);
    ct_stack_push(&vm->stack, ct_make_handle(CT_HANDLE_REWRITE, rw_register(vm, stage, name, pattern, replacement, pack->name)));
}

/* ct-lang-add-reader/grammar-rewrite-named [*, pack, name, pattern | replacement] -> [* | handle] */
static void ct_intrinsic_lang_add_reader_rewrite(CompileTimeVM *vm) {
    ct_lang_rw_add(vm, 0, "ct-lang-add-reader-rewrite-named");
}
static void ct_intrinsic_lang_add_grammar_rewrite(CompileTimeVM *vm) {
    ct_lang_rw_add(vm, 1, "ct-lang-add-grammar-rewrite-named");
}

/* ct-rewrite-remove [* | handle] -> [* | removed] */
static void ct_intrinsic_rw_remove(CompileTimeVM *vm) {
    int64_t id = rw_pop_handle(vm, "ct-rewrite-remove");
    RwEngine *e = rw_engine(vm->parser);
    for (int s = 0; s < 2; s++) {
        for (size_t i = 0; i < e->nrules[s]; i++) {
            if (e->rules[s][i]->id == id) {
                memmove(&e->rules[s][i], &e->rules[s][i + 1], (e->nrules[s] - i - 1) * sizeof(RwRule *));
                e->nrules[s]--;
                ct_stack_push(&vm->stack, ct_make_int(1));
                return;
            }
        }
    }
    ct_stack_push(&vm->stack, ct_make_int(0));
}

/* ct-rewrite-clear-reader / -grammar [*] -> [* | removed]: the rules no pack owns */
static void ct_rw_clear(CompileTimeVM *vm, int stage) {
    RwEngine *e = rw_engine(vm->parser);
    size_t kept = 0, removed = 0;
    for (size_t i = 0; i < e->nrules[stage]; i++) {
        if (e->rules[stage][i]->owner) e->rules[stage][kept++] = e->rules[stage][i];
        else removed++;
    }
    e->nrules[stage] = kept;
    ct_stack_push(&vm->stack, ct_make_int((int64_t)removed));
}
static void ct_intrinsic_rw_clear_reader(CompileTimeVM *vm) { ct_rw_clear(vm, 0); }
static void ct_intrinsic_rw_clear_grammar(CompileTimeVM *vm) { ct_rw_clear(vm, 1); }

static int rw_order_cmp(const void *a, const void *b) {
    return (*(RwRule *const *)a)->order - (*(RwRule *const *)b)->order;
}

/* ct-rewrite-list-reader / -grammar [*] -> [* | [{handle, name}...]] in registration order */
static void ct_rw_list(CompileTimeVM *vm, int stage) {
    RwEngine *e = rw_engine(vm->parser);
    size_t n = e->nrules[stage];
    RwRule **sorted = (RwRule **)xmalloc((n ? n : 1) * sizeof(RwRule *));
    memcpy(sorted, e->rules[stage], n * sizeof(RwRule *));
    qsort(sorted, n, sizeof(RwRule *), rw_order_cmp);
    CtList *out = ct_list_new();
    for (size_t i = 0; i < n; i++) {
        CtMap *entry = ct_map_new();
        ct_map_put(entry, ct_str_key("handle"), ct_make_handle(CT_HANDLE_REWRITE, sorted[i]->id));
        ct_map_put(entry, ct_str_key("name"), ct_make_str(sorted[i]->name));
        VEC_PUSH(&out->items, ct_make_map(entry));
    }
    free(sorted);
    ct_stack_push(&vm->stack, ct_make_list(out));
}
static void ct_intrinsic_rw_list_reader(CompileTimeVM *vm) { ct_rw_list(vm, 0); }
static void ct_intrinsic_rw_list_grammar(CompileTimeVM *vm) { ct_rw_list(vm, 1); }

/* ct-rewrite-set-loop-detection [* | enabled] -> [*]; ct-rewrite-loop-detection? [*] -> [* | flag] */
static void ct_intrinsic_rw_set_loop_detection(CompileTimeVM *vm) {
    rw_engine(vm->parser)->loop_detection = rw_pop_flag(vm, "ct-rewrite-set-loop-detection", "enabled");
}
static void ct_intrinsic_rw_loop_detection_p(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_int(rw_engine(vm->parser)->loop_detection));
}

/* ct-rewrite-get-loop-reports [*] -> [* | reports]; ct-rewrite-clear-loop-reports [*] -> [* | count] */
static void ct_intrinsic_rw_get_loop_reports(CompileTimeVM *vm) {
    CtPtrPairVec memo;
    VEC_INIT(&memo);
    ct_stack_push(&vm->stack, ct_deep_clone(ct_make_list(rw_engine(vm->parser)->loop_reports), &memo));
    free(memo.data);
}
static void ct_intrinsic_rw_clear_loop_reports(CompileTimeVM *vm) {
    RwEngine *e = rw_engine(vm->parser);
    int64_t count = (int64_t)e->loop_reports->items.len;
    e->loop_reports->items.len = 0;
    ct_stack_push(&vm->stack, ct_make_int(count));
}

/* ct-rewrite-set-max-steps [* | limit] -> [*]; ct-rewrite-get-max-steps [*] -> [* | limit] */
static void ct_intrinsic_rw_set_max_steps(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_INT || v.as.i64 < 0) {
        ct_trace_error(vm, "ct-rewrite-set-max-steps: limit must be a nonnegative integer");
    }
    rw_engine(vm->parser)->max_steps = v.as.i64;
}
static void ct_intrinsic_rw_get_max_steps(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_int(rw_engine(vm->parser)->max_steps));
}

/* ct-rewrite-set-pipeline-active [*, stage, pipeline | enabled] -> [*] */
static void ct_intrinsic_rw_set_pipeline_active(CompileTimeVM *vm) {
    const char *word = "ct-rewrite-set-pipeline-active";
    bool enabled = rw_pop_flag(vm, word, "enabled");
    const char *pipeline = rw_pop_name(vm, word, "pipeline");
    int stage = rw_pop_stage(vm, word);
    RwEngine *e = rw_engine(vm->parser);
    StrVec *set = &e->pipelines[stage];
    for (size_t i = 0; i < set->len; i++) {
        if (strcmp(set->data[i], pipeline) == 0) {
            if (!enabled) {
                memmove(&set->data[i], &set->data[i + 1], (set->len - i - 1) * sizeof(char *));
                set->len--;
            }
            return;
        }
    }
    if (enabled) VEC_PUSH(set, str_dup(pipeline));
}

/* ct-rewrite-list-active-pipelines [* | stage] -> [* | names] (sorted) */
static void ct_intrinsic_rw_list_active_pipelines(CompileTimeVM *vm) {
    int stage = rw_pop_stage(vm, "ct-rewrite-list-active-pipelines");
    StrVec *set = &rw_engine(vm->parser)->pipelines[stage];
    char **names = (char **)xmalloc((set->len ? set->len : 1) * sizeof(char *));
    memcpy(names, set->data, set->len * sizeof(char *));
    qsort(names, set->len, sizeof(char *), ct_repr_key_cmp);
    CtList *out = ct_list_new();
    for (size_t i = 0; i < set->len; i++) VEC_PUSH(&out->items, ct_make_str(names[i]));
    free(names);
    ct_stack_push(&vm->stack, ct_make_list(out));
}

static StrVec rw_copy_set(StrVec *src) {
    StrVec out;
    VEC_INIT(&out);
    for (size_t i = 0; i < src->len; i++) VEC_PUSH(&out, src->data[i]);
    return out;
}

/* ct-rewrite-scope-push [*] -> [* | depth]; ct-rewrite-scope-pop [*] -> [* | popped] */
static void ct_intrinsic_rw_scope_push(CompileTimeVM *vm) {
    RwEngine *e = rw_engine(vm->parser);
    if (e->scope_len + 2 > e->scope_cap) {
        e->scope_cap = e->scope_cap ? e->scope_cap * 2 : 8;
        e->scope_stack = (StrVec *)xrealloc(e->scope_stack, e->scope_cap * sizeof(StrVec));
    }
    e->scope_stack[e->scope_len++] = rw_copy_set(&e->pipelines[0]);
    e->scope_stack[e->scope_len++] = rw_copy_set(&e->pipelines[1]);
    ct_stack_push(&vm->stack, ct_make_int((int64_t)(e->scope_len / 2)));
}
static void ct_intrinsic_rw_scope_pop(CompileTimeVM *vm) {
    RwEngine *e = rw_engine(vm->parser);
    if (!e->scope_len) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    e->pipelines[1] = e->scope_stack[--e->scope_len];
    e->pipelines[0] = e->scope_stack[--e->scope_len];
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* Forward-cursor traversal with local retry over a lexeme list. */
static void ct_rw_simulate(CompileTimeVM *vm, int stage, StrVec *lexemes, int64_t limit) {
    RwEngine *e = rw_engine(vm->parser);
    TokenVec tokens;
    VEC_INIT(&tokens);
    Token template = vm->parser->has_last_token ? vm->parser->last_token : (Token){0};
    for (size_t i = 0; i < lexemes->len; i++) {
        Token t = template;
        t.lexeme = str_dup(lexemes->data[i]);
        VEC_PUSH(&tokens, t);
    }
    RwRun run;
    memset(&run, 0, sizeof(run));
    run.limit = limit;
    run.patches = ct_list_new();
    size_t pos = 0;
    while (pos < tokens.len) {
        if (!rw_apply_at(vm, e, &run, stage, &tokens, pos)) pos++;
    }
    ct_stack_push(&vm->stack, ct_make_list(rw_token_lexemes(tokens.data, 0, tokens.len)));
    ct_stack_push(&vm->stack, ct_make_list(run.patches));
}

/* ct-rewrite-run-on-list [*, stage | lexemes] -> [*, result | patches] */
static void ct_intrinsic_rw_run_on_list(CompileTimeVM *vm) {
    StrVec lexemes = rw_pop_strings(vm, "lexeme-list");
    int stage = rw_pop_stage(vm, "ct-rewrite-run-on-list");
    ct_rw_simulate(vm, stage, &lexemes, rw_engine(vm->parser)->max_steps);
}

/* ct-rewrite-dry-run [*, stage, lexemes | max_steps] -> [*, result | patches] */
static void ct_intrinsic_rw_dry_run(CompileTimeVM *vm) {
    CtValue limit = ct_pop(vm);
    if (limit.kind != CT_INT || limit.as.i64 < 0) {
        ct_trace_error(vm, "ct-rewrite-dry-run: max_steps must be a nonnegative integer");
    }
    StrVec lexemes = rw_pop_strings(vm, "lexeme-list");
    int stage = rw_pop_stage(vm, "ct-rewrite-dry-run");
    ct_rw_simulate(vm, stage, &lexemes, limit.as.i64);
}

/* ct-rewrite-rule-set-<prop> [*, handle | value] -> [* | ok] */
static void ct_rw_rule_set(CompileTimeVM *vm, const char *prop) {
    char *word = str_printf("ct-rewrite-rule-set-%s", prop);
    CtValue value = ct_pop(vm);
    int64_t id = rw_pop_handle(vm, word);
    if (strcmp(prop, "priority") == 0 && value.kind != CT_INT) {
        char *msg = str_printf("%s: priority must be an integer", word);
        ct_trace_error(vm, msg);
    }
    if (strcmp(prop, "enabled") == 0 && value.kind != CT_INT) {
        char *msg = str_printf("%s: enabled must be an integer or boolean", word);
        ct_trace_error(vm, msg);
    }
    if (strcmp(prop, "pipeline") == 0 && (value.kind != CT_STR || !value.as.str[0])) {
        char *msg = str_printf("%s: pipeline must be a nonempty string", word);
        ct_trace_error(vm, msg);
    }
    if (strcmp(prop, "guard") == 0 && value.kind != CT_NIL && (value.kind != CT_STR || !value.as.str[0])) {
        char *msg = str_printf("%s: guard must be nil or a nonempty handler name", word);
        ct_trace_error(vm, msg);
    }
    RwEngine *e = rw_engine(vm->parser);
    RwRule *rule = rw_resolve(e, id);
    if (!rule) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    if (strcmp(prop, "priority") == 0) {
        rule->priority = value.as.i64;
        rw_sort(e, rule->stage);
    } else if (strcmp(prop, "enabled") == 0) {
        rule->enabled = value.as.i64 != 0;
    } else if (strcmp(prop, "pipeline") == 0) {
        rule->pipeline = str_dup(value.as.str);
    } else {
        rule->guard = value.kind == CT_NIL ? NULL : str_dup(value.as.str);
    }
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ct-rewrite-rule-get-<prop> [* | handle] or [*, stage | name] -> [*, value | found] */
static void ct_rw_rule_get(CompileTimeVM *vm, const char *prop) {
    char *word = str_printf("ct-rewrite-rule-get-%s", prop);
    RwEngine *e = rw_engine(vm->parser);
    CtValue target = ct_pop(vm);
    RwRule *rule = NULL;
    if (target.kind == CT_HANDLE && target.sub == CT_HANDLE_REWRITE) {
        rule = rw_resolve(e, target.as.i64);
    } else if (target.kind == CT_STR) {
        if (!target.as.str[0]) {
            char *msg = str_printf("%s: rule name must be nonempty", word);
            ct_trace_error(vm, msg);
        }
        int stage = rw_pop_stage(vm, word);
        int found = 0;
        for (size_t i = 0; i < e->nrules[stage]; i++) {
            if (strcmp(e->rules[stage][i]->name, target.as.str) == 0) {
                rule = e->rules[stage][i];
                found++;
            }
        }
        if (found > 1) {
            char *msg = str_printf("%s rewrite name '%s' is ambiguous", rw_stage_names[stage], target.as.str);
            ct_trace_error(vm, msg);
        }
    } else {
        char *msg = str_printf("%s expects a RewriteHandle or a stage and rule name, got %s", word,
                               ct_kind_name(target.kind));
        ct_trace_error(vm, msg);
    }
    if (!rule) {
        ct_stack_push(&vm->stack, ct_make_nil());
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    if (strcmp(prop, "priority") == 0) ct_stack_push(&vm->stack, ct_make_int(rule->priority));
    else if (strcmp(prop, "enabled") == 0) ct_stack_push(&vm->stack, ct_make_int(rule->enabled));
    else if (strcmp(prop, "pipeline") == 0) ct_stack_push(&vm->stack, ct_make_str(rule->pipeline));
    else ct_stack_push(&vm->stack, rule->guard ? ct_make_str(rule->guard) : ct_make_nil());
    ct_stack_push(&vm->stack, ct_make_int(1));
}

static void ct_intrinsic_rw_set_priority(CompileTimeVM *vm) { ct_rw_rule_set(vm, "priority"); }
static void ct_intrinsic_rw_set_enabled(CompileTimeVM *vm) { ct_rw_rule_set(vm, "enabled"); }
static void ct_intrinsic_rw_set_pipeline(CompileTimeVM *vm) { ct_rw_rule_set(vm, "pipeline"); }
static void ct_intrinsic_rw_set_guard(CompileTimeVM *vm) { ct_rw_rule_set(vm, "guard"); }
static void ct_intrinsic_rw_get_priority(CompileTimeVM *vm) { ct_rw_rule_get(vm, "priority"); }
static void ct_intrinsic_rw_get_enabled(CompileTimeVM *vm) { ct_rw_rule_get(vm, "enabled"); }
static void ct_intrinsic_rw_get_pipeline(CompileTimeVM *vm) { ct_rw_rule_get(vm, "pipeline"); }
static void ct_intrinsic_rw_get_guard(CompileTimeVM *vm) { ct_rw_rule_get(vm, "guard"); }

/* A pack's live rewrites, for ct-lang-status. */
static CtList *rw_pack_rules(Parser *parser, const char *pack, int stage) {
    CtList *out = ct_list_new();
    RwEngine *e = parser->rewrites;
    if (!e) return out;
    size_t n = e->nrules[stage];
    RwRule **sorted = (RwRule **)xmalloc((n ? n : 1) * sizeof(RwRule *));
    memcpy(sorted, e->rules[stage], n * sizeof(RwRule *));
    qsort(sorted, n, sizeof(RwRule *), rw_order_cmp);
    for (size_t i = 0; i < n; i++) {
        if (!sorted[i]->owner || strcmp(sorted[i]->owner, pack) != 0) continue;
        CtMap *entry = ct_map_new();
        ct_map_put(entry, ct_str_key("handle"), ct_make_handle(CT_HANDLE_REWRITE, sorted[i]->id));
        ct_map_put(entry, ct_str_key("name"), ct_make_str(sorted[i]->name));
        VEC_PUSH(&out->items, ct_make_map(entry));
    }
    free(sorted);
    return out;
}

/* ---- Parser sessions and checkpoints ----------------------------------- */

typedef struct ParserSession {
    int id;
    TokenVec tokens;
    size_t pos;
    Token last_token;
    bool has_last_token;
} ParserSession;

/* ct-parser-session-begin [*] -> [* | session] */
static void ct_intrinsic_parser_session_begin(CompileTimeVM *vm) {
    Parser *parser = vm->parser;
    /* The saved list must hold every token: one read later, after the
     * save, would be lost by a rollback. */
    parser_tokenize_all(parser);
    if (parser->session_len + 1 > parser->session_cap) {
        parser->session_cap = parser->session_cap ? parser->session_cap * 2 : 4;
        parser->sessions = (ParserSession *)xrealloc(parser->sessions, parser->session_cap * sizeof(ParserSession));
    }
    ParserSession *session = &parser->sessions[parser->session_len++];
    session->id = ++parser->session_counter;
    VEC_INIT(&session->tokens);
    for (size_t i = 0; i < parser->tokens.len; i++) VEC_PUSH(&session->tokens, parser->tokens.data[i]);
    session->pos = parser->pos;
    session->last_token = parser->last_token;
    session->has_last_token = parser->has_last_token;
    CtMap *handle = ct_map_new();
    ct_map_put(handle, ct_str_key("parser-session"), ct_make_int(session->id));
    ct_stack_push(&vm->stack, ct_make_map(handle));
}

/* The session if it is this parser's innermost open one (strict LIFO). */
static ParserSession *ct_pop_session(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    CtValue id;
    if (v.kind != CT_MAP || !ct_map_lookup(v.as.map, ct_str_key("parser-session"), &id) || id.kind != CT_INT) {
        char *msg = str_printf("%s expects a ParserSession, got %s", word, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    Parser *parser = vm->parser;
    if (!parser->session_len || parser->sessions[parser->session_len - 1].id != id.as.i64) return NULL;
    return &parser->sessions[--parser->session_len];
}

/* ct-parser-session-commit [* | session] -> [* | ok] */
static void ct_intrinsic_parser_session_commit(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_int(ct_pop_session(vm, "ct-parser-session-commit") != NULL));
}

/* ct-parser-session-rollback [* | session] -> [* | ok]: the token list,
 * cursor and last token as they were at its begin. */
static void ct_intrinsic_parser_session_rollback(CompileTimeVM *vm) {
    ParserSession *session = ct_pop_session(vm, "ct-parser-session-rollback");
    if (!session) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    Parser *parser = vm->parser;
    parser->tokens = session->tokens;
    parser->pos = session->pos;
    parser->last_token = session->last_token;
    parser->has_last_token = session->has_last_token;
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ct-parser-checkpoint [*] -> [* | checkpoint] */
static void ct_intrinsic_parser_checkpoint(CompileTimeVM *vm) {
    Parser *parser = vm->parser;
    CtMap *cp = ct_map_new();
    ct_map_put(cp, ct_str_key("parser-checkpoint"), ct_make_int((int64_t)parser->pos));
    ct_map_put(cp, ct_str_key("last"), parser->has_last_token ? ct_make_token(parser->last_token) : ct_make_nil());
    ct_stack_push(&vm->stack, ct_make_map(cp));
}

/* ct-parser-restore [* | checkpoint] -> [* | ok] */
static void ct_intrinsic_parser_restore(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    CtValue pos, last;
    if (v.kind != CT_MAP || !ct_map_lookup(v.as.map, ct_str_key("parser-checkpoint"), &pos) || pos.kind != CT_INT) {
        char *msg = str_printf("ct-parser-restore expects a ParserCheckpoint, got %s", ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    Parser *parser = vm->parser;
    if ((size_t)pos.as.i64 > parser->tokens.len) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    parser->pos = (size_t)pos.as.i64;
    if (ct_map_lookup(v.as.map, ct_str_key("last"), &last) && last.kind == CT_TOKEN) {
        parser->last_token = last.as.token;
        parser->has_last_token = true;
    }
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ct-lang-active? [* | name] -> [* | flag] */
static void ct_intrinsic_lang_active(CompileTimeVM *vm) {
    const char *name = ct_pop_pack_name(vm, "ct-lang-active?", "pack name");
    LangPack *pack = lang_find(vm->parser, name);
    ct_stack_push(&vm->stack, ct_make_int(pack && pack->active));
}

/* ---- More language-pack words ----------------------------------------- */

static CtList *lang_names(Parser *parser, bool active_only) {
    char **names = (char **)xmalloc((parser->pack_len ? parser->pack_len : 1) * sizeof(char *));
    size_t n = 0;
    for (size_t i = 0; i < parser->pack_len; i++) {
        if (!active_only || parser->packs[i].active) names[n++] = parser->packs[i].name;
    }
    qsort(names, n, sizeof(char *), ct_repr_key_cmp);
    CtList *out = ct_list_new();
    for (size_t i = 0; i < n; i++) VEC_PUSH(&out->items, ct_make_str(names[i]));
    free(names);
    return out;
}

/* ct-lang-list / ct-lang-list-active [*] -> [* | names] (sorted) */
static void ct_intrinsic_lang_list(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_list(lang_names(vm->parser, false)));
}
static void ct_intrinsic_lang_list_active(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_list(lang_names(vm->parser, true)));
}

/* Pack metadata: nil, integers, strings, lists and string-keyed maps. */
static bool lang_portable(CtValue v) {
    switch (v.kind) {
        case CT_NIL: case CT_INT: case CT_STR: return true;
        case CT_LIST:
            for (size_t i = 0; i < v.as.list->items.len; i++) {
                if (!lang_portable(v.as.list->items.data[i])) return false;
            }
            return true;
        case CT_MAP:
            for (size_t i = 0; i < v.as.map->len; i++) {
                if (v.as.map->keys[i].kind != CT_STR || !lang_portable(v.as.map->values[i])) return false;
            }
            return true;
        default: return false;
    }
}

/* ct-lang-set-meta [*, name | metadata] -> [* | 1]; ct-lang-get-meta [* | name] -> [*, metadata | found] */
static void ct_intrinsic_lang_set_meta(CompileTimeVM *vm) {
    CtValue meta = ct_pop(vm);
    LangPack *pack = ct_pop_pack(vm, "ct-lang-set-meta");
    if (meta.kind == CT_NIL) {
        pack->metadata = ct_map_new();
    } else {
        if (meta.kind != CT_MAP || !lang_portable(meta)) {
            ct_trace_error(vm, "ct-lang-set-meta: metadata must be a string-keyed map of portable CT data, or nil");
        }
        CtPtrPairVec memo;
        VEC_INIT(&memo);
        pack->metadata = ct_deep_clone(meta, &memo).as.map;
        free(memo.data);
    }
    ct_stack_push(&vm->stack, ct_make_int(1));
}
static void ct_intrinsic_lang_get_meta(CompileTimeVM *vm) {
    const char *name = ct_pop_pack_name(vm, "ct-lang-get-meta", "pack name");
    LangPack *pack = lang_find(vm->parser, name);
    if (!pack) {
        ct_stack_push(&vm->stack, ct_make_nil());
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    CtPtrPairVec memo;
    VEC_INIT(&memo);
    ct_stack_push(&vm->stack, ct_deep_clone(ct_make_map(pack->metadata), &memo));
    free(memo.data);
    ct_stack_push(&vm->stack, ct_make_int(1));
}

static LangHook *lang_hook_by_id(Parser *parser, int64_t id) {
    for (size_t p = 0; p < parser->pack_len; p++) {
        for (size_t i = 0; i < parser->packs[p].hook_len; i++) {
            if (parser->packs[p].hooks[i].id == id) return &parser->packs[p].hooks[i];
        }
    }
    return NULL;
}

static LangHook *ct_pop_hook(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_HANDLE || v.sub != CT_HANDLE_TOKEN_HOOK) {
        char *msg = str_printf("%s expects a TokenHookHandle, got %s", word, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    return lang_hook_by_id(vm->parser, v.as.i64);
}

/* ct-lang-set-token-hook-priority [*, handle | priority] -> [* | ok] */
static void ct_intrinsic_lang_set_hook_priority(CompileTimeVM *vm) {
    CtValue priority = ct_pop(vm);
    LangHook *hook = ct_pop_hook(vm, "ct-lang-set-token-hook-priority");
    if (priority.kind != CT_INT) ct_trace_error(vm, "ct-lang-set-token-hook-priority: priority must be an integer");
    if (hook) hook->priority = priority.as.i64;
    ct_stack_push(&vm->stack, ct_make_int(hook != NULL));
}

/* ct-lang-set-token-hook-enabled [*, handle | enabled] -> [* | ok] */
static void ct_intrinsic_lang_set_hook_enabled(CompileTimeVM *vm) {
    CtValue enabled = ct_pop(vm);
    LangHook *hook = ct_pop_hook(vm, "ct-lang-set-token-hook-enabled");
    if (enabled.kind != CT_INT) {
        ct_trace_error(vm, "ct-lang-set-token-hook-enabled: enabled must be an integer or boolean");
    }
    if (hook) hook->enabled = enabled.as.i64 != 0;
    ct_stack_push(&vm->stack, ct_make_int(hook != NULL));
}

static long lang_owned_index(LangPack *pack, const char *name) {
    for (size_t i = 0; i < pack->owned_len; i++) {
        if (strcmp(pack->owned[i], name) == 0) return (long)i;
    }
    return -1;
}

static Word *lang_resource_word(Parser *parser, LangPack *pack, long index) {
    if (index < 0) return NULL;
    return pack->hidden[index] ? pack->hidden[index] : dictionary_lookup(parser->dictionary, pack->owned[index]);
}

/* ct-lang-set-resource-priority [*, pack, resource | priority] -> [* | ok] */
static void ct_intrinsic_lang_set_resource_priority(CompileTimeVM *vm) {
    CtValue priority = ct_pop(vm);
    if (priority.kind != CT_INT) ct_trace_error(vm, "ct-lang-set-resource-priority: priority must be an integer");
    const char *resource = ct_pop_pack_name(vm, "ct-lang-set-resource-priority", "resource name");
    LangPack *pack = ct_pop_pack(vm, "ct-lang-set-resource-priority");
    WordCand *owned = cand_owned_by(vm->dictionary, resource, pack->name, NULL);
    if (owned) {
        Word *live = dictionary_lookup(vm->dictionary, resource);
        if (live && live->handle_id == owned->handle) {
            live->priority = priority.as.i64;
            *owned->state = *live;
            live->handle_id = 0;        /* select again by the new priority */
        } else {
            owned->state->priority = priority.as.i64;
        }
        cand_select(vm->parser, resource);
        ct_stack_push(&vm->stack, ct_make_int(1));
        return;
    }
    Word *word = lang_resource_word(vm->parser, pack, lang_owned_index(pack, resource));
    if (word) word->priority = priority.as.i64;
    ct_stack_push(&vm->stack, ct_make_int(word != NULL));
}

/* ct-lang-get-resource-priority [*, pack | resource] -> [*, priority | found] */
static void ct_intrinsic_lang_get_resource_priority(CompileTimeVM *vm) {
    const char *resource = ct_pop_pack_name(vm, "ct-lang-get-resource-priority", "resource name");
    LangPack *pack = ct_pop_pack(vm, "ct-lang-get-resource-priority");
    CandList *list = cand_list(vm->dictionary, resource, false);
    for (size_t i = 0; list && i < list->len; i++) {
        if (list->items[i].owner && strcmp(list->items[i].owner, pack->name) == 0) {
            ct_stack_push(&vm->stack, ct_make_int(list->items[i].state->priority));
            ct_stack_push(&vm->stack, ct_make_int(1));
            return;
        }
    }
    Word *word = lang_resource_word(vm->parser, pack, lang_owned_index(pack, resource));
    ct_stack_push(&vm->stack, word ? ct_make_int(word->priority) : ct_make_nil());
    ct_stack_push(&vm->stack, ct_make_int(word != NULL));
}

static void lang_drop_owned(Parser *parser, LangPack *pack, long index) {
    size_t cand_index;
    if (cand_owned_by(parser->dictionary, pack->owned[index], pack->name, &cand_index)) {
        /* Its owned candidate goes; another may be selected. */
        cand_remove(parser, cand_list(parser->dictionary, pack->owned[index], false), cand_index);
    } else if (!pack->hidden[index]) {
        strmap_set(&parser->dictionary->words, pack->owned[index], NULL);
    }
    memmove(&pack->owned[index], &pack->owned[index + 1], (pack->owned_len - (size_t)index - 1) * sizeof(char *));
    memmove(&pack->owned_macro[index], &pack->owned_macro[index + 1],
            (pack->owned_len - (size_t)index - 1) * sizeof(bool));
    memmove(&pack->hidden[index], &pack->hidden[index + 1], (pack->owned_len - (size_t)index - 1) * sizeof(Word *));
    pack->owned_len--;
}

/* ct-lang-unregister-resource [*, pack | resource] -> [* | ok]: the word is gone */
static void ct_intrinsic_lang_unregister_resource(CompileTimeVM *vm) {
    const char *resource = ct_pop_pack_name(vm, "ct-lang-unregister-resource", "resource name");
    LangPack *pack = ct_pop_pack(vm, "ct-lang-unregister-resource");
    long index = lang_owned_index(pack, resource);
    if (index >= 0) lang_drop_owned(vm->parser, pack, index);
    ct_stack_push(&vm->stack, ct_make_int(index >= 0));
}

/* ct-lang-remove [* | name] -> [* | removed]: the pack, its words, hooks and rewrites */
static void ct_intrinsic_lang_remove(CompileTimeVM *vm) {
    const char *name = ct_pop_pack_name(vm, "ct-lang-remove", "pack name");
    Parser *parser = vm->parser;
    LangPack *pack = lang_find(parser, name);
    if (!pack) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    while (pack->owned_len) lang_drop_owned(parser, pack, 0);
    RwEngine *e = parser->rewrites;
    for (int s = 0; e && s < 2; s++) {
        size_t kept = 0;
        for (size_t i = 0; i < e->nrules[s]; i++) {
            RwRule *rule = e->rules[s][i];
            if (!rule->owner || strcmp(rule->owner, name) != 0) e->rules[s][kept++] = rule;
        }
        e->nrules[s] = kept;
    }
    size_t at = (size_t)(pack - parser->packs);
    memmove(&parser->packs[at], &parser->packs[at + 1], (parser->pack_len - at - 1) * sizeof(LangPack));
    parser->pack_len--;
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ---- Syntax values ------------------------------------------------------ */

/* syntax-get [*, syntax | index] -> [* | token] */
static void ct_intrinsic_syntax_get(CompileTimeVM *vm) {
    int64_t index = ct_strict_pop_index(vm, "syntax-get");
    CtList *tokens = ct_pop_syntax(vm, "syntax-get");
    int64_t len = (int64_t)tokens->items.len;
    if (index < -len || index >= len) {
        char *msg = str_printf("syntax-get: index %lld out of range for Syntax of length %lld", (long long)index,
                               (long long)len);
        ct_trace_error(vm, msg);
    }
    ct_stack_push(&vm->stack, tokens->items.data[index < 0 ? index + len : index]);
}

/* syntax-slice [*, syntax, start | end] -> [* | syntax] */
static void ct_intrinsic_syntax_slice(CompileTimeVM *vm) {
    int64_t end = ct_strict_pop_index(vm, "syntax-slice");
    int64_t start = ct_strict_pop_index(vm, "syntax-slice");
    CtList *tokens = ct_pop_syntax(vm, "syntax-slice");
    size_t from = ct_slice_bound(start, tokens->items.len), to = ct_slice_bound(end, tokens->items.len);
    CtList *out = ct_list_new();
    for (size_t i = from; i < to; i++) VEC_PUSH(&out->items, tokens->items.data[i]);
    ct_stack_push(&vm->stack, ct_make_syntax(out));
}

/* ---- Source cursors: a map {source-cursor: text, path, pos}, shared by
 * reference, positions in code points ------------------------------------ */

static CtMap *ct_pop_cursor(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    CtValue text;
    if (v.kind != CT_MAP || !ct_map_lookup(v.as.map, ct_str_key("source-cursor"), &text) || text.kind != CT_STR) {
        char *msg = str_printf("%s: expected a source cursor, got %s", word, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    return v.as.map;
}

static const char *cursor_text(CtMap *c) { return ct_map_get_or_nil(c, "source-cursor").as.str; }
static int64_t cursor_pos(CtMap *c) { return ct_map_get_or_nil(c, "pos").as.i64; }

/* An origin over code points [start, end) of text. */
static CtValue text_origin(const char *text, const char *path, int64_t start, int64_t end) {
    Token tok = {0};
    tok.src = text;
    tok.src_path = path;
    tok.start = (int)utf8_offset_of(text, start);
    tok.end = (int)utf8_offset_of(text, end);
    return ct_token_origin_value(&tok);
}

/* source-cursor-new [*, text | path] -> [* | cursor] */
static void ct_intrinsic_cursor_new(CompileTimeVM *vm) {
    CtValue path = ct_pop(vm);
    CtValue text = ct_pop(vm);
    if (text.kind != CT_STR) ct_trace_error(vm, "source-cursor-new: source text must be a string");
    if (path.kind != CT_STR) ct_trace_error(vm, "source-cursor-new: path must be a string");
    CtMap *c = ct_map_new();
    ct_map_put(c, ct_str_key("source-cursor"), ct_make_str(text.as.str));
    ct_map_put(c, ct_str_key("path"), ct_make_str(path.as.str));
    ct_map_put(c, ct_str_key("pos"), ct_make_int(0));
    ct_stack_push(&vm->stack, ct_make_map(c));
}

static int64_t cursor_next(CompileTimeVM *vm, CtMap *c, const char *word) {
    const char *text = cursor_text(c);
    int64_t pos = cursor_pos(c);
    if (pos >= (int64_t)utf8_codepoint_count(text)) {
        CtValue origin = text_origin(text, ct_map_get_or_nil(c, "path").as.str, pos, pos);
        char *msg = str_printf("%s: at end of source (%s:%lld:%lld)", word, ct_map_get_or_nil(c, "path").as.str,
                               (long long)ct_map_get_or_nil(origin.as.map, "start_line").as.i64,
                               (long long)ct_map_get_or_nil(origin.as.map, "start_column").as.i64);
        ct_trace_error(vm, msg);
    }
    const unsigned char *p = (const unsigned char *)text + utf8_offset_of(text, pos);
    return (int64_t)utf8_next(&p);
}

/* source-cursor-read [* | cursor] -> [*, cursor | codepoint] */
static void ct_intrinsic_cursor_read(CompileTimeVM *vm) {
    CtMap *c = ct_pop_cursor(vm, "source-cursor-read");
    int64_t cp = cursor_next(vm, c, "source-cursor-read");
    ct_map_put(c, ct_str_key("pos"), ct_make_int(cursor_pos(c) + 1));
    ct_stack_push(&vm->stack, ct_make_map(c));
    ct_stack_push(&vm->stack, ct_make_int(cp));
}

/* source-cursor-peek [* | cursor] -> [* | codepoint] */
static void ct_intrinsic_cursor_peek(CompileTimeVM *vm) {
    CtMap *c = ct_pop_cursor(vm, "source-cursor-peek");
    ct_stack_push(&vm->stack, ct_make_int(cursor_next(vm, c, "source-cursor-peek")));
}

/* source-cursor-eof? / source-cursor-pos [* | cursor] -> [* | flag / pos] */
static void ct_intrinsic_cursor_eof(CompileTimeVM *vm) {
    CtMap *c = ct_pop_cursor(vm, "source-cursor-eof?");
    ct_stack_push(&vm->stack, ct_make_int(cursor_pos(c) >= (int64_t)utf8_codepoint_count(cursor_text(c))));
}
static void ct_intrinsic_cursor_pos(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_int(cursor_pos(ct_pop_cursor(vm, "source-cursor-pos"))));
}

static int64_t cursor_offset(CompileTimeVM *vm, CtMap *c, CtValue v, const char *word, const char *what) {
    int64_t n = (int64_t)utf8_codepoint_count(cursor_text(c));
    if (v.kind != CT_INT) {
        char *msg = str_printf("%s: %s must be an integer, got %s", word, what, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    if (v.as.i64 < 0 || v.as.i64 > n) {
        char *msg = str_printf("%s: %s %lld is outside [0, %lld]", word, what, (long long)v.as.i64, (long long)n);
        ct_trace_error(vm, msg);
    }
    return v.as.i64;
}

/* source-cursor-set-pos [*, cursor | offset] -> [* | cursor] */
static void ct_intrinsic_cursor_set_pos(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    CtMap *c = ct_pop_cursor(vm, "source-cursor-set-pos");
    ct_map_put(c, ct_str_key("pos"), ct_make_int(cursor_offset(vm, c, v, "source-cursor-set-pos", "offset")));
    ct_stack_push(&vm->stack, ct_make_map(c));
}

static CtMap *cursor_range(CompileTimeVM *vm, const char *word, int64_t *start, int64_t *end) {
    CtValue e = ct_pop(vm);
    CtValue s = ct_pop(vm);
    CtMap *c = ct_pop_cursor(vm, word);
    *start = cursor_offset(vm, c, s, word, "start");
    *end = cursor_offset(vm, c, e, word, "end");
    if (*start > *end) {
        char *msg = str_printf("%s: start %lld is after end %lld", word, (long long)*start, (long long)*end);
        ct_trace_error(vm, msg);
    }
    return c;
}

/* source-cursor-slice [*, cursor, start | end] -> [* | text] */
static void ct_intrinsic_cursor_slice(CompileTimeVM *vm) {
    int64_t start, end;
    CtMap *c = cursor_range(vm, "source-cursor-slice", &start, &end);
    const char *text = cursor_text(c);
    size_t from = utf8_offset_of(text, start), to = utf8_offset_of(text, end);
    char *piece = ct_strndup(text + from, to - from);
    ct_stack_push(&vm->stack, ct_make_str(piece));
    free(piece);
}

/* source-cursor-span [*, cursor, start | end] -> [* | origin] */
static void ct_intrinsic_cursor_span(CompileTimeVM *vm) {
    int64_t start, end;
    CtMap *c = cursor_range(vm, "source-cursor-span", &start, &end);
    ct_stack_push(&vm->stack, text_origin(cursor_text(c), ct_map_get_or_nil(c, "path").as.str, start, end));
}

/* ---- Diagnostic objects: a map {diagnostic: 1, severity, code, category,
 * phase, message, primary, related} ---------------------------------------- */

static bool category_ok(const char *c) {
    if (!islower((unsigned char)*c)) return false;
    bool underscore = false;
    for (const char *p = c; *p; p++) {
        if (*p == '_') {
            if (underscore || !p[1]) return false;
            underscore = true;
        } else if (islower((unsigned char)*p) || isdigit((unsigned char)*p)) {
            underscore = false;
        } else {
            return false;
        }
    }
    return true;
}

static bool is_origin(CtValue v) {
    CtValue x;
    return v.kind == CT_MAP && ct_map_lookup(v.as.map, ct_str_key("path"), &x)
           && ct_map_lookup(v.as.map, ct_str_key("start_line"), &x);
}

/* diagnostic-new [*, severity, code, category, phase, message, primary | related] -> [* | diagnostic] */
static void ct_intrinsic_diagnostic_new(CompileTimeVM *vm) {
    CtValue related = ct_pop(vm), primary = ct_pop(vm), message = ct_pop(vm), phase = ct_pop(vm);
    CtValue category = ct_pop(vm), code = ct_pop(vm), severity = ct_pop(vm);
    const char *sev = severity.kind == CT_STR ? severity.as.str : "";
    if (strcmp(sev, "error") && strcmp(sev, "warning") && strcmp(sev, "note")) {
        ct_trace_error(vm, "diagnostic-new: severity must be error, warning, or note");
    }
    if (code.kind != CT_STR || !code.as.str[0]) ct_trace_error(vm, "diagnostic-new: code must be a non-empty string");
    if (strcmp(sev, "error") == 0) {
        if (category.kind != CT_STR || !category_ok(category.as.str)) {
            ct_trace_error(vm, "diagnostic-new: an error needs a lowercase snake_case category");
        }
    } else if (category.kind != CT_NIL) {
        char *msg = str_printf("diagnostic-new: a %s must have category nil", sev);
        ct_trace_error(vm, msg);
    }
    if (phase.kind != CT_NIL && (phase.kind != CT_STR || !phase.as.str[0])) {
        ct_trace_error(vm, "diagnostic-new: phase must be a non-empty string or nil");
    }
    if (message.kind != CT_STR) ct_trace_error(vm, "diagnostic-new: message must be a string");
    if (!is_origin(primary)) ct_trace_error(vm, "diagnostic-new: primary must be a SourceOrigin");
    if (related.kind != CT_LIST) ct_trace_error(vm, "diagnostic-new: related must be a list");
    CtList *records = ct_list_new();
    for (size_t i = 0; i < related.as.list->items.len; i++) {
        CtValue item = related.as.list->items.data[i];
        CtValue kind, msgv, origin;
        if (item.kind != CT_MAP) ct_trace_error(vm, "diagnostic-new: a related record must be a map");
        for (size_t k = 0; k < item.as.map->len; k++) {
            CtValue key = item.as.map->keys[k];
            if (key.kind != CT_STR || (strcmp(key.as.str, "kind") && strcmp(key.as.str, "message")
                                       && strcmp(key.as.str, "origin"))) {
                ct_trace_error(vm, "diagnostic-new: a related record has an unknown key");
            }
        }
        if (!ct_map_lookup(item.as.map, ct_str_key("kind"), &kind) || kind.kind != CT_STR || !kind.as.str[0]) {
            ct_trace_error(vm, "diagnostic-new: a related record needs a non-empty string 'kind'");
        }
        bool has_msg = ct_map_lookup(item.as.map, ct_str_key("message"), &msgv);
        if (has_msg && msgv.kind != CT_STR) ct_trace_error(vm, "diagnostic-new: a related 'message' must be a string");
        if (!ct_map_lookup(item.as.map, ct_str_key("origin"), &origin) || !is_origin(origin)) {
            ct_trace_error(vm, "diagnostic-new: a related record needs a SourceOrigin 'origin'");
        }
        CtMap *rec = ct_map_new();
        ct_map_put(rec, ct_str_key("kind"), kind);
        if (has_msg) ct_map_put(rec, ct_str_key("message"), msgv);
        ct_map_put(rec, ct_str_key("origin"), origin);
        VEC_PUSH(&records->items, ct_make_map(rec));
    }
    CtMap *d = ct_map_new();
    ct_map_put(d, ct_str_key("diagnostic"), ct_make_int(1));
    ct_map_put(d, ct_str_key("severity"), severity);
    ct_map_put(d, ct_str_key("code"), code);
    ct_map_put(d, ct_str_key("category"), category);
    ct_map_put(d, ct_str_key("phase"), phase);
    ct_map_put(d, ct_str_key("message"), message);
    ct_map_put(d, ct_str_key("primary"), primary);
    ct_map_put(d, ct_str_key("related"), ct_make_list(records));
    ct_stack_push(&vm->stack, ct_make_map(d));
}

static CtMap *ct_pop_diagnostic(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    CtValue mark;
    if (v.kind != CT_MAP || !ct_map_lookup(v.as.map, ct_str_key("diagnostic"), &mark)) {
        char *msg = str_printf("%s expects a Diagnostic, got %s", word, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    return v.as.map;
}

static void ct_diag_field(CompileTimeVM *vm, const char *word, const char *key) {
    CtMap *d = ct_pop_diagnostic(vm, word);
    CtValue value = ct_map_get_or_nil(d, key);
    if (strcmp(key, "related") == 0) {
        CtPtrPairVec memo;
        VEC_INIT(&memo);
        value = ct_deep_clone(value, &memo);
        free(memo.data);
    }
    ct_stack_push(&vm->stack, value);
}

/* diagnostic-<field> [* | diagnostic] -> [* | value] */
static void ct_intrinsic_diag_severity(CompileTimeVM *vm) { ct_diag_field(vm, "diagnostic-severity", "severity"); }
static void ct_intrinsic_diag_code(CompileTimeVM *vm) { ct_diag_field(vm, "diagnostic-code", "code"); }
static void ct_intrinsic_diag_category(CompileTimeVM *vm) { ct_diag_field(vm, "diagnostic-category", "category"); }
static void ct_intrinsic_diag_phase(CompileTimeVM *vm) { ct_diag_field(vm, "diagnostic-phase", "phase"); }
static void ct_intrinsic_diag_message(CompileTimeVM *vm) { ct_diag_field(vm, "diagnostic-message", "message"); }
static void ct_intrinsic_diag_primary(CompileTimeVM *vm) { ct_diag_field(vm, "diagnostic-primary", "primary"); }
static void ct_intrinsic_diag_related(CompileTimeVM *vm) { ct_diag_field(vm, "diagnostic-related", "related"); }

/* ct-diagnostic-raise [* | diagnostic] -> (does not return) */
static void ct_intrinsic_diagnostic_raise(CompileTimeVM *vm) {
    CtMap *d = ct_pop_diagnostic(vm, "ct-diagnostic-raise");
    const char *severity = ct_map_get_or_nil(d, "severity").as.str;
    if (strcmp(severity, "error") != 0) {
        char *msg = str_printf("ct-diagnostic-raise accepts only error Diagnostics, got a %s; use "
                               "ct-diagnostic-warning or ct-diagnostic-note", severity);
        ct_trace_error(vm, msg);
    }
    fprintf(stderr, "error[%s]: %s\n", ct_map_get_or_nil(d, "code").as.str, ct_map_get_or_nil(d, "message").as.str);
    g_pending_error_diag = ct_make_map(d);
    exit(1);
}

/* ct-diagnostic-list [*] -> [* | diagnostics]: warnings and notes so far */
static void ct_intrinsic_diagnostic_list(CompileTimeVM *vm) {
    if (!l2_diagnostics) l2_diagnostics = ct_list_new();
    CtPtrPairVec memo;
    VEC_INIT(&memo);
    ct_stack_push(&vm->stack, ct_deep_clone(ct_make_list(l2_diagnostics), &memo));
    free(memo.data);
}

/* ---- User events: subscriptions matched by fnmatch patterns ------------ */

typedef struct {
    int id;
    char *pattern;
    char *handler;
    int64_t owner;      /* the definition candidate owning it (0: none) */
} EventSub;

static EventSub *l2_event_subs;
static size_t l2_event_sub_len, l2_event_sub_cap;
static int l2_event_sub_counter;
static bool l2_events_enabled = true;

/* ct-event-subscribe [*, pattern, handler | owner] -> [* | handle] (owner: nil) */
static void ct_intrinsic_event_subscribe(CompileTimeVM *vm) {
    CtValue owner = ct_pop(vm), handler = ct_pop(vm), pattern = ct_pop(vm);
    if (pattern.kind != CT_STR || !pattern.as.str[0]) {
        ct_trace_error(vm, "ct-event-subscribe: pattern must be a non-empty string");
    }
    if (handler.kind != CT_STR || !handler.as.str[0]) {
        ct_trace_error(vm, "ct-event-subscribe: handler must be a non-empty word name");
    }
    int64_t owner_handle = 0;
    if (owner.kind != CT_NIL) {
        if (owner.kind != CT_HANDLE || owner.sub != CT_HANDLE_DEFINITION) {
            char *msg = str_printf("ct-event-subscribe: owner must be nil or a DefinitionHandle, got %s",
                                   ct_kind_name(owner.kind));
            g_pending_error_code = "ct-argument-type";
            ct_trace_error(vm, msg);
        }
        if (!cand_by_handle(vm->dictionary, owner.as.i64, NULL, NULL)) {
            g_pending_error_code = "definition-argument-invalid";
            ct_trace_error(vm, "ct-event-subscribe: the owner definition candidate is stale");
        }
        owner_handle = owner.as.i64;
    }
    if (l2_event_sub_len + 1 > l2_event_sub_cap) {
        l2_event_sub_cap = l2_event_sub_cap ? l2_event_sub_cap * 2 : 8;
        l2_event_subs = (EventSub *)xrealloc(l2_event_subs, l2_event_sub_cap * sizeof(EventSub));
    }
    EventSub *sub = &l2_event_subs[l2_event_sub_len++];
    sub->id = ++l2_event_sub_counter;
    sub->pattern = str_dup(pattern.as.str);
    sub->handler = str_dup(handler.as.str);
    sub->owner = owner_handle;
    CtMap *handle = ct_map_new();
    ct_map_put(handle, ct_str_key("event-subscription"), ct_make_int(sub->id));
    ct_stack_push(&vm->stack, ct_make_map(handle));
}

/* ct-event-unsubscribe [* | handle] -> [* | removed] */
static void ct_intrinsic_event_unsubscribe(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    CtValue id;
    if (v.kind != CT_MAP || !ct_map_lookup(v.as.map, ct_str_key("event-subscription"), &id)) {
        char *msg = str_printf("ct-event-unsubscribe expects an EventSubscriptionHandle, got %s", ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    for (size_t i = 0; i < l2_event_sub_len; i++) {
        if (l2_event_subs[i].id == id.as.i64) {
            memmove(&l2_event_subs[i], &l2_event_subs[i + 1], (l2_event_sub_len - i - 1) * sizeof(EventSub));
            l2_event_sub_len--;
            ct_stack_push(&vm->stack, ct_make_int(1));
            return;
        }
    }
    ct_stack_push(&vm->stack, ct_make_int(0));
}

/* The handler whose failure is being dispatched ({event, subscription,
 * dispatch-index, handler}, for the error's payload), and the subscriptions
 * a dispatch skips: those whose failure is being dispatched. */
static CtValue g_recovery_event_context;
static int *g_excluded_subs = NULL;
static size_t g_excluded_len = 0, g_excluded_cap = 0;

static bool recovery_continue(CompileTimeVM *vm, const char *stage, const char *text);
static bool recovery_listening(void);

/* A handler failed (its message in `text`): dispatched as a recoverable
 * error (as in the Python compiler), with that subscription excluded while
 * it is; true when a handler resumed it and the dispatch goes on. */
static bool ct_event_handler_failed(CompileTimeVM *vm, const char *name, EventSub *sub, size_t index, const char *text) {
    if (!recovery_listening()) return false;
    CtMap *context = ct_map_new();
    ct_map_put(context, ct_str_key("event"), ct_make_str(name));
    CtMap *handle = ct_map_new();
    ct_map_put(handle, ct_str_key("event-subscription"), ct_make_int(sub->id));
    ct_map_put(context, ct_str_key("subscription"), ct_make_map(handle));
    ct_map_put(context, ct_str_key("dispatch-index"), ct_make_int((int64_t)index));
    ct_map_put(context, ct_str_key("handler"), ct_make_str(sub->handler));
    if (g_excluded_len == g_excluded_cap) {
        g_excluded_cap = g_excluded_cap ? g_excluded_cap * 2 : 8;
        g_excluded_subs = (int *)xrealloc(g_excluded_subs, g_excluded_cap * sizeof(int));
    }
    size_t saved_len = g_excluded_len;
    g_excluded_subs[g_excluded_len++] = sub->id;
    CtValue saved_context = g_recovery_event_context;
    g_recovery_event_context = ct_make_map(context);
    bool resumed = recovery_continue(vm, "event-dispatch", text);
    g_recovery_event_context = saved_context;
    g_excluded_len = saved_len;
    return resumed;
}

/* Subscriptions owned by a removed candidate go with it. */
static void event_subs_drop_owner(int64_t owner) {
    size_t k = 0;
    for (size_t i = 0; i < l2_event_sub_len; i++) {
        if (l2_event_subs[i].owner != owner) l2_event_subs[k++] = l2_event_subs[i];
    }
    l2_event_sub_len = k;
}

/* Each matching handler gets its own copy of {event, timestamp_ns, payload}
 * and consumes it.  A failing handler's error is dispatched; when resumed,
 * the next handler runs. */
static void ct_event_publish(CompileTimeVM *vm, const char *name, CtValue payload, CtValue *stamp) {
    if (!l2_events_enabled) return;
    struct timespec ts;
    clock_gettime(CLOCK_REALTIME, &ts);
    int64_t now = (int64_t)ts.tv_sec * 1000000000LL + ts.tv_nsec;
    size_t n = l2_event_sub_len;
    EventSub *snapshot = (EventSub *)xmalloc((n ? n : 1) * sizeof(EventSub));
    memcpy(snapshot, l2_event_subs, n * sizeof(EventSub));
    size_t index = 0;
    for (size_t i = 0; i < n; i++) {
        if (fnmatch(snapshot[i].pattern, name, 0) != 0) continue;
        bool excluded = false;
        for (size_t k = 0; k < g_excluded_len && !excluded; k++) excluded = g_excluded_subs[k] == snapshot[i].id;
        if (excluded) continue;
        if (snapshot[i].owner) {
            WordCand *owner = cand_by_handle(vm->dictionary, snapshot[i].owner, NULL, NULL);
            if (!owner || !cand_eligible(vm->parser, owner)) continue;
        }
        index++;
        Word *word = dictionary_lookup(vm->dictionary, snapshot[i].handler);
        if (!word) {
            char *text = str_printf("[error] event handler '%s' failed: word '%s' is not defined\n",
                                    snapshot[i].handler, snapshot[i].handler);
            g_pending_error_code = "event-handler-failed";
            if (ct_event_handler_failed(vm, name, &snapshot[i], index, text)) {
                free(text);
                continue;
            }
            fputs(text, stderr);
            exit(1);
        }
        CtPtrPairVec memo;
        VEC_INIT(&memo);
        CtMap *event = ct_map_new();
        ct_map_put(event, ct_str_key("event"), ct_make_str(name));
        ct_map_put(event, ct_str_key("timestamp_ns"), stamp ? *stamp : ct_make_int(now));
        ct_map_put(event, ct_str_key("payload"), ct_deep_clone(payload, &memo));
        free(memo.data);
        size_t depth = vm->stack.len;
        size_t call_len = vm->call_stack.len, rstack_len = vm->rstack.len, loop_len = vm->loop_remaining.len;
        size_t with_len = vm->with_len;
        /* A handler is compile-time code, also when a running program's
         * error published the event. */
        bool saved_mode = vm->runtime_mode;
        vm->runtime_mode = false;
        bool capturing = g_l2_stderr_real != NULL;
        if (recovery_listening()) {
            l2_capture_flush();
            l2_capture_begin();
        }
        char *text = NULL;
        jmp_buf guard;
        jmp_buf *outer = g_l2_exit_guard;
        if (setjmp(guard) == 0) {
            g_l2_exit_guard = &guard;
            ct_stack_push(&vm->stack, ct_make_map(event));
            ct_word_call(vm, word);
            g_l2_exit_guard = outer;
            if (vm->stack.len != depth) {
                text = str_printf("[error] event handler '%s' failed: stack effect must be 'event --', left %zu "
                                  "value(s)\n", snapshot[i].handler, vm->stack.len - depth);
                g_pending_error_code = "event-handler-failed";
            }
        } else {
            g_l2_exit_guard = outer;
            text = l2_capture_take();
            if (capturing) l2_capture_begin();
        }
        vm->runtime_mode = saved_mode;
        if (text) {
            vm->stack.len = depth;
            vm->call_stack.len = call_len;
            if (vm->rstack.len > rstack_len) vm->rstack.len = rstack_len;
            vm->loop_remaining.len = vm->loop_begin.len = vm->loop_initial.len = vm->loop_rdepth.len = loop_len;
            if (vm->with_len > with_len) vm->with_len = with_len;
            vm->exit_requested = false;
            if (ct_event_handler_failed(vm, name, &snapshot[i], index, text)) {
                free(text);
                continue;
            }
            fputs(text, stderr);
            free(text);
            exit(1);
        }
    }
    free(snapshot);
}

/* ct-event-emit [*, name | payload] -> [* | 1] (payload: a map or nil) */
static void ct_intrinsic_event_emit(CompileTimeVM *vm) {
    CtValue payload = ct_pop(vm);
    CtValue name = ct_pop(vm);
    if (name.kind != CT_STR || !name.as.str[0]) {
        ct_trace_error(vm, "ct-event-emit: event name must be a non-empty string");
    }
    if (payload.kind == CT_NIL) payload = ct_make_map(ct_map_new());
    if (payload.kind != CT_MAP) ct_trace_error(vm, "ct-event-emit: payload must be a map or nil");
    ct_event_publish(vm, name.as.str, payload, NULL);
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ct-event-emit-object [* | event] -> [* | 1] */
static void ct_intrinsic_event_emit_object(CompileTimeVM *vm) {
    CtMap *event = ct_pop_event(vm, "ct-event-emit-object");
    CtValue stamp;
    bool has_stamp = false;
    for (size_t i = 0; i < event->len; i++) {
        const char *k = event->keys[i].kind == CT_STR ? event->keys[i].as.str : "";
        if (strcmp(k, "event") && strcmp(k, "payload") && strcmp(k, "timestamp_ns")) {
            ct_trace_error(vm, "ct-event-emit-object: events have only event, timestamp_ns, and payload");
        }
    }
    if (ct_map_lookup(event, ct_str_key("timestamp_ns"), &stamp)) {
        if (stamp.kind != CT_INT) ct_trace_error(vm, "ct-event-emit-object: timestamp_ns must be an integer");
        has_stamp = true;
    }
    const char *name = ct_map_get_or_nil(event, "event").as.str;
    if (!name[0]) ct_trace_error(vm, "ct-event-emit-object: event name must not be empty");
    (void)has_stamp;      /* validated; the event is stamped when it is published, as in Python */
    ct_event_publish(vm, name, ct_map_get_or_nil(event, "payload"), NULL);
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ---- Compile-error recovery -------------------------------------------- *
 * As in the Python compiler: each token the parser handles is a restore
 * point (stage "parse"); an unknown word found when emitting or running a
 * program is one of stage "emit".  A compile error publishes
 * compiler.error.<category> and compiler.error; a handler may repair the
 * cause (define the missing word), pick a restore point (ct-recovery-jump)
 * and resume (ct-recovery-resume): the parse goes on from that point, or
 * the word is looked up again.  Consecutive retries of one error form a
 * chain bounded by the retry limit in force when it started. */

typedef struct {
    int64_t id;
    const char *stage;
    size_t pos;
    Token token;
    bool has_token;
    Token last;
    bool has_last;
} RestorePoint;

#define L2_RESTORE_POINTS 512
static RestorePoint g_restore_points[L2_RESTORE_POINTS];
static size_t g_restore_point_count, g_restore_point_next;
static int64_t g_restore_point_counter;
static int64_t g_recovery_retry_limit = 8;

static struct {
    bool active, started, retrying;
    const char *stage;
    int64_t limit, attempt;
    CtValue last_diag;
} g_recovery_chain;

static struct {
    bool active, resume;
    const char *stage;
    int64_t point_id;
} g_active_recovery;
static int g_recovery_dispatch_depth;

static int64_t restore_point_add(const char *stage, size_t pos, const Token *token, const Token *last) {
    RestorePoint *p = &g_restore_points[g_restore_point_next];
    g_restore_point_next = (g_restore_point_next + 1) % L2_RESTORE_POINTS;
    if (g_restore_point_count < L2_RESTORE_POINTS) g_restore_point_count++;
    p->id = ++g_restore_point_counter;
    p->stage = stage;
    p->pos = pos;
    p->has_token = token && token->lexeme;
    if (p->has_token) p->token = *token;
    p->has_last = last && last->lexeme;
    if (p->has_last) p->last = *last;
    return p->id;
}

static RestorePoint *restore_point_find(int64_t id) {
    for (size_t k = 0; k < g_restore_point_count; k++) {
        size_t i = (g_restore_point_next + L2_RESTORE_POINTS - 1 - k) % L2_RESTORE_POINTS;
        if (g_restore_points[i].id == id) return &g_restore_points[i];
    }
    return NULL;
}

/* {id, stage, pos, lexeme, line, column} */
static CtValue restore_point_value(RestorePoint *p) {
    CtMap *m = ct_map_new();
    ct_map_put(m, ct_str_key("id"), ct_make_int(p->id));
    ct_map_put(m, ct_str_key("stage"), ct_make_str(p->stage));
    ct_map_put(m, ct_str_key("pos"), ct_make_int((int64_t)p->pos));
    ct_map_put(m, ct_str_key("lexeme"), ct_make_str(p->has_token ? p->token.lexeme : ""));
    ct_map_put(m, ct_str_key("line"), ct_make_int(p->has_token ? p->token.line : 0));
    ct_map_put(m, ct_str_key("column"), ct_make_int(p->has_token ? p->token.column : 0));
    return ct_make_map(m);
}

static bool recovery_listening(void) {
    return l2_events_enabled && l2_event_sub_len > 0;
}

/* The Python compiler's diagnostic code for a C compiler error, told from
 * its message, with the code's category and phase (as Python registers
 * them). */
static const struct { const char *needle, *code, *category, *phase; } l2_error_codes[] = {
    {"unterminated string literal", "lexer-unterminated-string", "lexer_error", "tokenize"},
    {"integer division overflow or division by zero", "ct-argument-invalid", "ct_execution_error", "ct-execution"},
    {"unclosed definition at EOF", "parser-definition-unclosed", "parser_error", "parse"},
    {"' without a matching '", "parser-control-underflow", "parser_error", "parse"},
    {"' outside a loop", "parser-loop-control-outside-loop", "parser_error", "parse"},
    {"definition name missing after", "parser-definition-name-missing", "parser_error", "parse"},
    {"unterminated macro definition", "parser-macro-unterminated", "parser_error", "parse"},
    {"during emission", "emission-unknown-word", "emission_error", "emit"},
    {"compile-time only and cannot be used at runtime", "emission-compile-only-word", "emission_error", "emit"},
    {"unknown word '", "ct-word-unavailable", "ct_execution_error", "ct-execution"},
    {"has no compile-time definition", "ct-word-unavailable", "ct_execution_error", "ct-execution"},
    {"stack underflow", "ct-stack-underflow", "ct_execution_error", "ct-execution"},
    {"is compile-time only and cannot be used at runtime", "emission-compile-only-word", "emission_error", "emit"},
    {"static assertion failed", "static-assertion-failed", "ct_execution_error", "ct-execution"},
    {"used outside of a for loop", "ct-loop-index-unavailable", "ct_execution_error", "ct-execution"},
    {"is runtime-only", "ct-runtime-only-target", "ct_execution_error", "ct-execution"},
    {"could not be run at compile time", "ct-asm-failed", "ct_execution_error", "ct-execution"},
    {"expected integer on compile-time stack", "ct-argument-type", "ct_execution_error", "ct-execution"},
    {" expects ", "ct-argument-type", "ct_execution_error", "ct-execution"},
    {"unexpected 'end'", "parser-unexpected-end", "parser_error", "parse"},
    {"parser-control-mismatch", "parser-control-mismatch", "parser_error", "parse"},
    {"parser-definition-name-missing", "parser-definition-name-missing", "parser_error", "parse"},
    {"parser-loop-control-outside-loop", "parser-loop-control-outside-loop", "parser_error", "parse"},
    {"parser-control-underflow", "parser-control-underflow", "parser_error", "parse"},
    {"parser-unexpected-end", "parser-unexpected-end", "parser_error", "parse"},
    {"macro-signature-invalid", "macro-signature-invalid", "macro_error", "macro-expansion"},
    {"lexer-unterminated-string", "lexer-unterminated-string", "lexer_error", "tokenize"},
    {"parser-py-invalid", "parser-py-invalid", "parser_error", "parse"},
    {"match-pattern-invalid", "match-pattern-invalid", "macro_error", "match"},
    {"definition-source-invalid", "definition-source-invalid", "definition_error", "definition"},
    {"ct-runtime-only-target", "ct-runtime-only-target", "ct_execution_error", "ct-execution"},
    {"definition-owned", "definition-owned", "definition_error", "definition"},
    {"event-handler-failed", "event-handler-failed", "recovery_error", "event-dispatch"},
    {"emission-op-unsupported", "emission-op-unsupported", "emission_error", "emit"},
    {"token-hook-handler-invalid", "token-hook-handler-invalid", "lexer_error", "token-hook"},
    {"expects a RewriteHandle", "rewrite-handle-invalid", "rewrite_error", "rewrite-mutation"},
    {"expects a TokenHookHandle", "language-pack-handle-invalid", "language_pack_error", "language-pack"},
    {"syntax-escape-invalid", "syntax-escape-invalid", "lexer_error", "quotation"},
    {"syntax-binding-unbound", "syntax-binding-unbound", "ct_execution_error", "ct-execution"},
    {"loops close with 'again'", "parser-control-mismatch", "parser_error", "parse"},
    {"parser-directive-invalid", "parser-directive-invalid", "parser_error", "parse"},
    {"emission-top-level-form", "emission-top-level-form", "emission_error", "emit"},
    {"nested definitions are not supported", "parser-nested-definition", "parser_error", "parse"},
    {"unclosed control structure", "parser-control-unclosed", "parser_error", "parse"},
    {"not enough macro parameters", "macro-insufficient-arguments", "macro_error", "macro-arguments"},
    {"[frontend-header-invalid]", "frontend-header-invalid", "frontend_error", "frontend-header"},
    {"[frontend-implementation-unavailable]", "frontend-implementation-unavailable", "frontend_error", "frontend-load"},
    {"[frontend-entry-unavailable]", "frontend-entry-unavailable", "frontend_error", "frontend-entry"},
    {"[frontend-entry-failed]", "frontend-entry-failed", "frontend_error", "frontend-entry"},
    {"[frontend-invalid-result]", "frontend-invalid-result", "frontend_error", "frontend-entry"},
    {"[import-malformed]", "import-malformed", "import_error", "import"},
    {"[import-unresolved]", "import-unresolved", "import_error", "import"},
    /* Set by their raisers. */
    {"\001", "ct-parser-error-raised", "parser_error", "parse"},
    {"\001", "ct-diagnostic-raised", "ct_diagnostic", "ct-diagnostic"},
};

/* The code its raiser gave the last error, kept for its report after a
 * recovery dispatch read it (l2c). */
static const char *g_last_raised_code = NULL;

static void l2_error_code_of(const char *message, const char **code, const char **category, const char **phase) {
    *code = "compile-error";
    *category = "unclassified_error";
    *phase = NULL;
    const char *known = g_pending_error_code;
    g_pending_error_code = NULL;
    if (known) g_last_raised_code = known;
    for (size_t i = 0; i < ARRAY_LEN(l2_error_codes); i++) {
        if (known ? strcmp(known, l2_error_codes[i].code) == 0 : strstr(message, l2_error_codes[i].needle) != NULL) {
            *code = l2_error_codes[i].code;
            *category = l2_error_codes[i].category;
            *phase = l2_error_codes[i].phase;
            return;
        }
    }
}

/* The Diagnostic of an error whose message the C compiler printed: the
 * text of its first "[error] " line. */
static CtValue recovery_diagnostic(const char *text, RestorePoint *point, const char *note) {
    if (g_pending_error_diag.kind == CT_MAP && !note) {
        CtValue d = g_pending_error_diag;
        g_pending_error_diag = ct_make_nil();
        return d;
    }
    g_pending_error_diag = ct_make_nil();
    const char *start = text;
    const char *tag = strstr(text, "[error] ");
    if (tag) start = tag + 8;
    else while (*start && isspace((unsigned char)*start)) start++;
    size_t len = strcspn(start, "\n");
    char *message = note ? str_printf("%.*s (%s)", (int)len, start, note) : ct_strndup(start, len);
    Token none = {0};
    const char *code, *category, *phase;
    l2_error_code_of(message, &code, &category, &phase);
    CtMap *d = ct_map_new();
    ct_map_put(d, ct_str_key("diagnostic"), ct_make_int(1));
    ct_map_put(d, ct_str_key("severity"), ct_make_str("error"));
    ct_map_put(d, ct_str_key("code"), ct_make_str(code));
    ct_map_put(d, ct_str_key("category"), ct_make_str(category));
    ct_map_put(d, ct_str_key("phase"), ct_make_str(phase ? phase : point ? point->stage : "parse"));
    ct_map_put(d, ct_str_key("message"), ct_make_str(message));
    ct_map_put(d, ct_str_key("primary"), ct_token_origin_value(point && point->has_token ? &point->token : &none));
    ct_map_put(d, ct_str_key("related"), ct_make_list(ct_list_new()));
    free(message);
    return ct_make_map(d);
}

static CtValue recovery_progress(void) {
    CtMap *m = ct_map_new();
    ct_map_put(m, ct_str_key("attempt"), ct_make_int(g_recovery_chain.attempt));
    ct_map_put(m, ct_str_key("limit"), ct_make_int(g_recovery_chain.limit));
    return ct_make_map(m);
}

static void recovery_publish_error(CompileTimeVM *vm, CtMap *payload) {
    CtValue diag = ct_map_get_or_nil(payload, "diagnostic");
    const char *category = "unclassified_error";
    if (diag.kind == CT_MAP) {
        CtValue c = ct_map_get_or_nil(diag.as.map, "category");
        if (c.kind == CT_STR && c.as.str[0]) category = c.as.str;
    }
    char *name = str_printf("compiler.error.%s", category);
    ct_event_publish(vm, name, ct_make_map(payload), NULL);
    free(name);
    ct_event_publish(vm, "compiler.error", ct_make_map(payload), NULL);
}

/* The open chain of `stage` ends: compile.recovery.end when it started. */
static void recovery_finish_chain(CompileTimeVM *vm, const char *stage, const char *outcome, CtValue terminal) {
    if (!g_recovery_chain.active || strcmp(g_recovery_chain.stage, stage) != 0) return;
    g_recovery_chain.active = false;
    if (!g_recovery_chain.started) return;
    CtMap *payload = ct_map_new();
    ct_map_put(payload, ct_str_key("diagnostic"), g_recovery_chain.last_diag);
    ct_map_put(payload, ct_str_key("recovery"), recovery_progress());
    ct_map_put(payload, ct_str_key("outcome"), ct_make_str(outcome));
    if (terminal.kind != CT_NIL) ct_map_put(payload, ct_str_key("terminal-diagnostic"), terminal);
    ct_event_publish(vm, "compile.recovery.end", ct_make_map(payload), NULL);
}

/* Publish a compile error (its message in `text`) found at restore point
 * `point_id`.  Returns the restore point a handler resumed at, or NULL when
 * the error stands; then *note is set when the retry limit ended it. */
static RestorePoint *recovery_dispatch(CompileTimeVM *vm, const char *stage, int64_t point_id, const char *text,
                                       char **note) {
    *note = NULL;
    RestorePoint *point = restore_point_find(point_id);
    bool chained = g_recovery_chain.active && strcmp(g_recovery_chain.stage, stage) == 0
                   && g_recovery_dispatch_depth == 0;
    bool recoverable = point && recovery_listening();
    if (chained && (!recoverable || g_recovery_chain.attempt >= g_recovery_chain.limit)) {
        if (recoverable) *note = str_printf("error recovery retry limit (%lld) reached",
                                            (long long)g_recovery_chain.limit);
        CtValue terminal = recovery_diagnostic(text, point, *note);
        g_recovery_chain.last_diag = terminal;
        CtMap *payload = ct_map_new();
        ct_map_put(payload, ct_str_key("diagnostic"), terminal);
        ct_map_put(payload, ct_str_key("recoverable"), ct_make_int(0));
        ct_map_put(payload, ct_str_key("terminal"), ct_make_int(1));
        recovery_publish_error(vm, payload);
        recovery_finish_chain(vm, stage, "error", terminal);
        return NULL;
    }
    CtValue diag = recovery_diagnostic(text, point, NULL);
    if (!recoverable) {
        if (l2_events_enabled) {
            CtMap *payload = ct_map_new();
            ct_map_put(payload, ct_str_key("diagnostic"), diag);
            ct_map_put(payload, ct_str_key("recoverable"), ct_make_int(0));
            recovery_publish_error(vm, payload);
        }
        return NULL;
    }
    if (!chained) {
        g_recovery_chain.active = true;
        g_recovery_chain.started = false;
        g_recovery_chain.retrying = false;
        g_recovery_chain.stage = stage;
        g_recovery_chain.limit = g_recovery_retry_limit;
        g_recovery_chain.attempt = 0;
    }
    g_recovery_chain.attempt++;
    g_recovery_chain.last_diag = diag;
    CtMap *payload = ct_map_new();
    ct_map_put(payload, ct_str_key("diagnostic"), diag);
    ct_map_put(payload, ct_str_key("recoverable"), ct_make_int(1));
    ct_map_put(payload, ct_str_key("recovery"), recovery_progress());
    ct_map_put(payload, ct_str_key("restore-point-id"), ct_make_int(point_id));
    ct_map_put(payload, ct_str_key("restore-point"), restore_point_value(point));
    if (g_recovery_event_context.kind == CT_MAP) {
        ct_map_put(payload, ct_str_key("event-handler"), g_recovery_event_context);
    }
    __typeof__(g_active_recovery) previous = g_active_recovery;
    g_active_recovery.active = true;
    g_active_recovery.resume = false;
    g_active_recovery.stage = stage;
    g_active_recovery.point_id = point_id;
    g_recovery_dispatch_depth++;
    recovery_publish_error(vm, payload);
    g_recovery_dispatch_depth--;
    bool resume = g_active_recovery.resume;
    int64_t selected_id = g_active_recovery.point_id;
    g_active_recovery = previous;
    if (!resume) {
        recovery_finish_chain(vm, stage, "error", diag);
        return NULL;
    }
    RestorePoint *selected = restore_point_find(selected_id);
    if (!selected || strcmp(selected->stage, stage) != 0) {
        fprintf(stderr, "[error] compile error handler selected an invalid restore point\n");
        exit(1);
    }
    g_recovery_chain.retrying = false;
    if (!g_recovery_chain.started) {
        g_recovery_chain.started = true;
        CtMap *start = ct_map_new();
        ct_map_put(start, ct_str_key("diagnostic"), diag);
        ct_map_put(start, ct_str_key("recovery"), recovery_progress());
        ct_event_publish(vm, "compile.recovery.start", ct_make_map(start), NULL);
    }
    return selected;
}

/* An error whose recovery continues in place (a failing event handler):
 * dispatched with a restore point of its own, the outer chain kept; true
 * when a handler resumed it. */
static bool recovery_continue(CompileTimeVM *vm, const char *stage, const char *text) {
    __typeof__(g_recovery_chain) saved = g_recovery_chain;
    g_recovery_chain.active = false;
    Parser *parser = vm->parser;
    int64_t id = restore_point_add(stage, parser ? parser->pos : 0, NULL,
                                   parser && parser->has_last_token ? &parser->last_token : NULL);
    char *note = NULL;
    RestorePoint *selected = recovery_dispatch(vm, stage, id, text, &note);
    if (selected) recovery_finish_chain(vm, stage, "success", ct_make_nil());
    free(note);
    g_recovery_chain = saved;
    return selected != NULL;
}

/* An error found when emitting or running a program (an unknown word),
 * dispatched where it happens: true when a handler resumed it, and the
 * caller looks again.  Otherwise its message has been printed. */
static bool recovery_retry_inline(CompileTimeVM *vm, const char *message) {
    if (!vm || !recovery_listening()) {
        fputs(message, stderr);
        return false;
    }
    Parser *parser = vm->parser;
    int64_t id = restore_point_add("emit", parser ? parser->pos : 0, NULL,
                                   parser && parser->has_last_token ? &parser->last_token : NULL);
    char *note = NULL;
    RestorePoint *selected = recovery_dispatch(vm, "emit", id, message, &note);
    if (selected) return true;
    fputs(message, stderr);
    if (note) fprintf(stderr, "[error] note: %s\n", note);
    free(note);
    return false;
}

/* The lookup that failed succeeded after a resume: the chain is done. */
static void recovery_inline_succeeded(CompileTimeVM *vm) {
    if (g_recovery_chain.active && strcmp(g_recovery_chain.stage, "emit") == 0) {
        recovery_finish_chain(vm, "emit", "success", ct_make_nil());
    }
}

/* ct-recovery-list-restore-points [*] -> [* | points] (oldest first) */
static void ct_intrinsic_recovery_list(CompileTimeVM *vm) {
    CtList *out = ct_list_new();
    for (size_t k = g_restore_point_count; k > 0; k--) {
        size_t i = (g_restore_point_next + L2_RESTORE_POINTS - k) % L2_RESTORE_POINTS;
        VEC_PUSH(&out->items, restore_point_value(&g_restore_points[i]));
    }
    ct_stack_push(&vm->stack, ct_make_list(out));
}

static int64_t ct_pop_restore_point_id(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_INT) {
        char *msg = str_printf("%s expects an integer restore-point id, got %s", word, ct_kind_name(v.kind));
        ct_trace_error(vm, msg);
    }
    return v.as.i64;
}

/* ct-recovery-get-restore-point [* | id] -> [* | point] */
static void ct_intrinsic_recovery_get(CompileTimeVM *vm) {
    int64_t id = ct_pop_restore_point_id(vm, "ct-recovery-get-restore-point");
    RestorePoint *p = restore_point_find(id);
    if (!p) {
        char *msg = str_printf("unknown restore point %lld", (long long)id);
        ct_trace_error(vm, msg);
    }
    ct_stack_push(&vm->stack, restore_point_value(p));
}

/* ct-recovery-jump [* | id] -> [*]: resume at that restore point */
static void ct_intrinsic_recovery_jump(CompileTimeVM *vm) {
    int64_t id = ct_pop_restore_point_id(vm, "ct-recovery-jump");
    if (!g_active_recovery.active) {
        ct_trace_error(vm, "ct-recovery-jump is only available while a recoverable error is being dispatched");
    }
    RestorePoint *p = restore_point_find(id);
    if (!p || strcmp(p->stage, g_active_recovery.stage) != 0) {
        char *msg = str_printf("restore point %lld is not valid for this error", (long long)id);
        ct_trace_error(vm, msg);
    }
    g_active_recovery.point_id = id;
}

/* ct-recovery-resume [*] -> [* | 1] */
static void ct_intrinsic_recovery_resume(CompileTimeVM *vm) {
    if (!g_active_recovery.active) {
        ct_trace_error(vm, "ct-recovery-resume is only available while a recoverable error is being dispatched");
    }
    g_active_recovery.resume = true;
    ct_stack_push(&vm->stack, ct_make_int(1));
}

/* ct-recovery-get-retry-limit [*] -> [* | limit] */
static void ct_intrinsic_recovery_get_limit(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_int(g_recovery_retry_limit));
}

/* ct-recovery-set-retry-limit [* | limit] -> [* | previous] */
static void ct_intrinsic_recovery_set_limit(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_INT || v.as.i64 < 1) {
        char *shown = ct_string_from_value(v);
        char *msg = str_printf("ct-recovery-set-retry-limit expects a positive integer, got %s", shown);
        ct_trace_error(vm, msg);
    }
    int64_t previous = g_recovery_retry_limit;
    g_recovery_retry_limit = v.as.i64;
    ct_stack_push(&vm->stack, ct_make_int(previous));
}

/* ct-event-enabled? [*] -> [* | flag]; ct-event-set-enabled [* | flag] -> [* | previous] */
static void ct_intrinsic_event_enabled(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_int(l2_events_enabled));
}
static void ct_intrinsic_event_set_enabled(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_INT) ct_trace_error(vm, "ct-event-set-enabled expects an integer or boolean");
    int64_t previous = l2_events_enabled;
    l2_events_enabled = v.as.i64 != 0;
    ct_stack_push(&vm->stack, ct_make_int(previous));
}

/* ct-event-stream-enabled? [*] -> [* | 0]: the C compiler writes no event stream */
static void ct_intrinsic_event_stream_enabled(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_int(0));
}
static void ct_intrinsic_event_stream_set_enabled(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_INT) ct_trace_error(vm, "ct-event-stream-set-enabled expects an integer or boolean");
    if (v.as.i64) {
        ct_trace_error(vm, "ct-event-stream-set-enabled: no event stream is configured "
                           "(use --events-stream PATH; not with --no-events or --no-events-json)");
    }
    ct_stack_push(&vm->stack, ct_make_int(0));
}

/* ---- Definitions: records, bodies, and changes --------------------------
 * The C dictionary has one definition per name, so a name has at most one
 * candidate: it is the one selected.  A DefinitionHandle is a CT_HANDLE. */


static int word_handle(Word *word) {
    if (!word->handle_id) word->handle_id = ++l2_handle_counter;
    return word->handle_id;
}

static Word *word_by_handle(Dictionary *dict, int64_t id) {
    WordCand *cand = cand_by_handle(dict, id, NULL, NULL);
    if (cand) {
        Word *live = dictionary_lookup(dict, cand->state->name);
        if (live && live->handle_id == id) return live;
    }
    StrMap *words = &dict->words;
    for (size_t i = 0; i < words->cap; i++) {
        Word *word = words->keys[i] ? (Word *)words->values[i] : NULL;
        if (word && word->handle_id == id) return word;
    }
    return NULL;
}

static const char *word_owner(Parser *parser, Word *word) {
    WordCand *cand = cand_selected(parser->dictionary, word);
    if (cand) return cand->owner;
    for (size_t p = 0; p < parser->pack_len; p++) {
        if (lang_owned_index(&parser->packs[p], word->name) >= 0) return parser->packs[p].name;
    }
    return NULL;
}

static const char *word_kind(Word *word) {
    if (word->macro_body || word->macro_expansion) return "macro";
    if (word->is_extern) return "external";
    if (word->asm_def) return "assembly";
    if (word->definition) return "l2";
    if (word->ct_intrinsic || word->intrinsic || word->macro) return "python";
    return "l2";
}

/* The DefinitionCandidate map of a word. */
static CtValue word_record(Parser *parser, Word *word) {
    CtMap *r = ct_map_new();
    const char *owner = word_owner(parser, word);
    bool preserve = (word->definition && word->definition->preserve_def) || (word->asm_def && word->asm_def->preserve_def);
    ct_map_put(r, ct_str_key("handle"), ct_make_handle(CT_HANDLE_DEFINITION, word_handle(word)));
    ct_map_put(r, ct_str_key("name"), ct_make_str(word->name));
    ct_map_put(r, ct_str_key("owner"), owner ? ct_make_str(owner) : ct_make_nil());
    ct_map_put(r, ct_str_key("eligible?"), ct_make_int(1));
    ct_map_put(r, ct_str_key("priority"), ct_make_int(word->priority));
    ct_map_put(r, ct_str_key("selected?"), ct_make_int(1));
    ct_map_put(r, ct_str_key("kind"), ct_make_str(word_kind(word)));
    ct_map_put(r, ct_str_key("immediate?"), ct_make_int(word->immediate));
    ct_map_put(r, ct_str_key("compile-only?"), ct_make_int(word->compile_only));
    ct_map_put(r, ct_str_key("runtime-only?"), ct_make_int(word->runtime_only));
    ct_map_put(r, ct_str_key("inline?"), ct_make_int(word->inline_def));
    ct_map_put(r, ct_str_key("preserve?"), ct_make_int(preserve));
    ct_map_put(r, ct_str_key("prefer-l2?"), ct_make_int(word->prefer_l2));
    ct_map_put(r, ct_str_key("compile-time-intrinsic?"), ct_make_int(word->ct_intrinsic != NULL));
    ct_map_put(r, ct_str_key("runtime-intrinsic?"), ct_make_int(0));
    ct_map_put(r, ct_str_key("emission-intrinsic?"), ct_make_int(word->intrinsic != NULL));
    return ct_make_map(r);
}

/* The word a handle or (for -by-name words) a name names; NULL when gone. */
static Word *ct_pop_definition_target(CompileTimeVM *vm, const char *word, bool by_name) {
    if (by_name) {
        const char *name = ct_pop_definition_string(vm, word, "name");
        return dictionary_lookup(vm->dictionary, name);
    }
    CtValue v = ct_pop(vm);
    if (v.kind != CT_HANDLE || v.sub != CT_HANDLE_DEFINITION) {
        char *msg = str_printf("%s expects a DefinitionHandle, got %s", word, ct_kind_name(v.kind));
        g_pending_error_code = "ct-argument-type";
        ct_trace_error(vm, msg);
    }
    return word_by_handle(vm->dictionary, v.as.i64);
}

static void push_found(CompileTimeVM *vm, CtValue value, bool found) {
    ct_stack_push(&vm->stack, found ? value : ct_make_nil());
    ct_stack_push(&vm->stack, ct_make_int(found));
}

/* ct-definition-get(-by-name) [* | target] -> [*, record | found] */
static void ct_definition_get(CompileTimeVM *vm, bool by_name) {
    Word *word = ct_pop_definition_target(vm, by_name ? "ct-definition-get-by-name" : "ct-definition-get", by_name);
    push_found(vm, word ? word_record(vm->parser, word) : ct_make_nil(), word != NULL);
}
static void ct_intrinsic_definition_get(CompileTimeVM *vm) { ct_definition_get(vm, false); }
static void ct_intrinsic_definition_get_by_name(CompileTimeVM *vm) { ct_definition_get(vm, true); }

/* ct-definition-candidates [* | name] -> [* | records] */
static void ct_intrinsic_definition_candidates(CompileTimeVM *vm) {
    const char *name = ct_pop_definition_string(vm, "ct-definition-candidates", "name");
    Word *word = dictionary_lookup(vm->dictionary, name);
    CtList *out = ct_list_new();
    CandList *list = cand_list(vm->dictionary, name, false);
    if (list && list->len) {
        /* By descending priority, newest first (as the Python compiler). */
        WordCand **order = (WordCand **)xmalloc(list->len * sizeof(WordCand *));
        for (size_t i = 0; i < list->len; i++) {
            order[i] = &list->items[i];
            if (word && list->items[i].handle == word->handle_id) *list->items[i].state = *word;
        }
        for (size_t i = 1; i < list->len; i++) {
            for (size_t j = i; j > 0; j--) {
                WordCand *a = order[j - 1], *b = order[j];
                bool swap = b->state->priority > a->state->priority
                            || (b->state->priority == a->state->priority && b->seq > a->seq);
                if (!swap) break;
                order[j - 1] = b;
                order[j] = a;
            }
        }
        for (size_t i = 0; i < list->len; i++) {
            CtValue record = word_record(vm->parser, order[i]->state);
            ct_map_put(record.as.map, ct_str_key("handle"), ct_make_handle(CT_HANDLE_DEFINITION, order[i]->handle));
            ct_map_put(record.as.map, ct_str_key("owner"),
                       order[i]->owner ? ct_make_str(order[i]->owner) : ct_make_nil());
            ct_map_put(record.as.map, ct_str_key("eligible?"), ct_make_int(cand_eligible(vm->parser, order[i])));
            ct_map_put(record.as.map, ct_str_key("selected?"), ct_make_int(word && word->handle_id == order[i]->handle));
            VEC_PUSH(&out->items, record);
        }
        free(order);
    } else if (word && (word->definition || word->asm_def || word->macro_body || word->macro_expansion
                        || word->is_extern)) {
        VEC_PUSH(&out->items, word_record(vm->parser, word));
    }
    ct_stack_push(&vm->stack, ct_make_list(out));
}

static const char *op_name(OpKind kind) {
    switch (kind) {
        case OP_LITERAL: return "literal";
        case OP_WORD: return "word";
        case OP_BRANCH_ZERO: return "branch_zero";
        case OP_JUMP: return "jump";
        case OP_LABEL: return "label";
        case OP_FOR_BEGIN: return "for_begin";
        case OP_FOR_END: return "for_end";
        case OP_FOR_DROP: return "for_drop";
        case OP_BSS_LIST: return "bss_list_literal";
        case OP_LIST_BEGIN: return "list_begin";
        case OP_LIST_END: return "list_end";
        case OP_RET: return "ret";
        case OP_SYNTAX: return "syntax";
        case OP_BINDING: return "binding";
        case OP_WORD_PTR: return "word_ptr";
        case OP_MATCH_SELECT: return "match_select";
        case OP_MATCH_LEAVE: return "match_leave";
        case OP_OTHER: return "other";
    }
    return "other";
}

static CtValue op_data(Op *op) {
    switch (op->kind) {
        case OP_LITERAL:
            if (op->lit_kind == LIT_INT) return ct_make_int(op->data.i64);
            if (op->lit_kind == LIT_STRING) return ct_make_str(op->data.str);
            return ct_make_nil();
        case OP_WORD: case OP_BINDING: case OP_WORD_PTR: return ct_make_str(op->data.word);
        case OP_BRANCH_ZERO: case OP_JUMP: case OP_LABEL: case OP_LIST_BEGIN: case OP_LIST_END:
            return op->data.label ? ct_make_str(op->data.label) : ct_make_nil();
        case OP_FOR_BEGIN: case OP_FOR_END: {
            CtMap *m = ct_map_new();
            ct_map_put(m, ct_str_key("loop"), ct_make_str(op->data.loop.loop ? op->data.loop.loop : ""));
            ct_map_put(m, ct_str_key("end"), ct_make_str(op->data.loop.end ? op->data.loop.end : ""));
            return ct_make_map(m);
        }
        case OP_OTHER: return ((OtherOp *)op->data.ptr)->value;
        default: return ct_make_nil();
    }
}

/* ct-definition-body(-by-name) [* | target] -> [*, ops | found]: [{op, data} ...] */
static void ct_definition_body(CompileTimeVM *vm, bool by_name) {
    Word *word = ct_pop_definition_target(vm, by_name ? "ct-definition-body-by-name" : "ct-definition-body", by_name);
    Definition *def = word ? (word->macro_body ? word->macro_body : word->definition) : NULL;
    if (!def) {
        push_found(vm, ct_make_nil(), false);
        return;
    }
    CtList *ops = ct_list_new();
    for (size_t i = 0; i < def->body.len; i++) {
        CtMap *m = ct_map_new();
        Op *at = &def->body.data[i];
        ct_map_put(m, ct_str_key("op"), ct_make_str(at->kind == OP_OTHER ? ((OtherOp *)at->data.ptr)->name
                                                                         : op_name(at->kind)));
        ct_map_put(m, ct_str_key("data"), op_data(&def->body.data[i]));
        VEC_PUSH(&ops->items, ct_make_map(m));
    }
    push_found(vm, ct_make_list(ops), true);
}
static void ct_intrinsic_definition_body(CompileTimeVM *vm) { ct_definition_body(vm, false); }
static void ct_intrinsic_definition_body_by_name(CompileTimeVM *vm) { ct_definition_body(vm, true); }

/* __meta-runtime-source (behind stdlib meta-runtime-get-source), at compile
 * time: [* | name] -> [*, source | byte length] of the selected definition
 * ("" 0 when there is none).  A running program has no embedded catalog
 * here: [*, addr | len] -> [*, 0 | 0]. */
static void ct_intrinsic_meta_runtime_source(CompileTimeVM *vm) {
    if (vm->runtime_mode) {
        ct_pop(vm);
        ct_pop(vm);
        ct_stack_push(&vm->stack, ct_make_int(0));
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    CtValue name = ct_pop(vm);
    if (name.kind != CT_STR) {
        char *msg = str_printf("meta-runtime-get-source expects a name string, got %s", ct_kind_name(name.kind));
        g_pending_error_code = "ct-argument-type";
        ct_trace_error(vm, msg);
    }
    Word *word = dictionary_lookup(vm->dictionary, name.as.str ? name.as.str : "");
    const char *source = word && (word->definition || word->asm_def) && word->source_text ? word->source_text : "";
    ct_stack_push(&vm->stack, ct_make_str(source));
    ct_stack_push(&vm->stack, ct_make_int((int64_t)strlen(source)));
}

/* ct-definition-asm(-by-name) [* | target] -> [*, text | found] */
static void ct_definition_asm(CompileTimeVM *vm, bool by_name) {
    Word *word = ct_pop_definition_target(vm, by_name ? "ct-definition-asm-by-name" : "ct-definition-asm", by_name);
    bool found = word && word->asm_def;
    push_found(vm, found ? ct_make_str(word->asm_def->body) : ct_make_nil(), found);
}
static void ct_intrinsic_definition_asm(CompileTimeVM *vm) { ct_definition_asm(vm, false); }
static void ct_intrinsic_definition_asm_by_name(CompileTimeVM *vm) { ct_definition_asm(vm, true); }

/* ct-definition-source(-by-name) [* | target] -> [*, text | found] */
static void ct_definition_source(CompileTimeVM *vm, bool by_name) {
    Word *word = ct_pop_definition_target(vm, by_name ? "ct-definition-source-by-name" : "ct-definition-source",
                                          by_name);
    bool found = word && word->source_text;
    push_found(vm, found ? ct_make_str(word->source_text) : ct_make_nil(), found);
}
static void ct_intrinsic_definition_source(CompileTimeVM *vm) { ct_definition_source(vm, false); }
static void ct_intrinsic_definition_source_by_name(CompileTimeVM *vm) { ct_definition_source(vm, true); }

/* ct-definition-set-priority(-by-name) [*, target | priority] -> [* | ok] */
static void ct_owned_error(CompileTimeVM *vm, const char *op, const char *name, const char *owner) {
    char *msg = str_printf("%s: definition '%s' is owned by language pack '%s'; use that pack's operations", op, name,
                           owner);
    g_pending_error_code = "definition-owned";
    ct_trace_error(vm, msg);
}

static void ct_definition_set_priority(CompileTimeVM *vm, bool by_name) {
    const char *name = by_name ? "ct-definition-set-priority-by-name" : "ct-definition-set-priority";
    CtValue priority = ct_pop(vm);
    if (priority.kind != CT_INT) {
        char *msg = str_printf("%s: priority must be an integer", name);
        ct_trace_error(vm, msg);
    }
    Word *word = ct_pop_definition_target(vm, name, by_name);
    WordCand *cand = word ? cand_selected(vm->dictionary, word) : NULL;
    if (cand && cand->owner) ct_owned_error(vm, name, word->name, cand->owner);
    if (word) word->priority = priority.as.i64;
    if (cand) {
        *cand->state = *word;
        word->handle_id = 0;        /* select again by the new priority */
        cand_select(vm->parser, word->name);
    }
    ct_stack_push(&vm->stack, ct_make_int(word != NULL));
}
static void ct_intrinsic_definition_set_priority(CompileTimeVM *vm) { ct_definition_set_priority(vm, false); }
static void ct_intrinsic_definition_set_priority_by_name(CompileTimeVM *vm) { ct_definition_set_priority(vm, true); }

/* ct-definition-set-flags(-by-name) [*, target | flags] -> [* | ok]: any of
 * immediate, compile-only, runtime-only, inline, preserve */
static void ct_definition_set_flags(CompileTimeVM *vm, bool by_name) {
    const char *name = by_name ? "ct-definition-set-flags-by-name" : "ct-definition-set-flags";
    CtValue flags = ct_pop(vm);
    if (flags.kind != CT_MAP) {
        char *msg = str_printf("%s expects a flag map, got %s", name, ct_kind_name(flags.kind));
        ct_trace_error(vm, msg);
    }
    static const char *known[] = {"immediate", "compile-only", "runtime-only", "inline", "preserve", NULL};
    for (size_t i = 0; i < flags.as.map->len; i++) {
        CtValue key = flags.as.map->keys[i];
        bool ok = false;
        for (int k = 0; known[k] && key.kind == CT_STR; k++) ok = ok || strcmp(key.as.str, known[k]) == 0;
        if (!ok) {
            char *shown = ct_repr_key(key);
            char *msg = str_printf("%s: unknown definition flag '%s'", name, shown);
            ct_trace_error(vm, msg);
        }
        if (flags.as.map->values[i].kind != CT_INT) {
            char *msg = str_printf("%s: flag '%s' expects an integer or boolean", name, key.as.str);
            ct_trace_error(vm, msg);
        }
    }
    Word *word = ct_pop_definition_target(vm, name, by_name);
    if (!word) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    for (size_t i = 0; i < flags.as.map->len; i++) {
        const char *key = flags.as.map->keys[i].as.str;
        bool on = flags.as.map->values[i].as.i64 != 0;
        if (strcmp(key, "immediate") == 0) word->immediate = on;
        else if (strcmp(key, "compile-only") == 0) word->compile_only = on;
        else if (strcmp(key, "runtime-only") == 0) word->runtime_only = on;
        else if (strcmp(key, "inline") == 0) word->inline_def = on;
        if (word->definition) {
            if (strcmp(key, "immediate") == 0) word->definition->immediate = on;
            else if (strcmp(key, "compile-only") == 0) word->definition->compile_only = on;
            else if (strcmp(key, "runtime-only") == 0) word->definition->runtime_only = on;
            else if (strcmp(key, "inline") == 0) word->definition->inline_def = on;
            else if (strcmp(key, "preserve") == 0) word->definition->preserve_def = on;
        }
        if (word->asm_def) {
            if (strcmp(key, "immediate") == 0) word->asm_def->immediate = on;
            else if (strcmp(key, "compile-only") == 0) word->asm_def->compile_only = on;
            else if (strcmp(key, "runtime-only") == 0) word->asm_def->runtime_only = on;
            else if (strcmp(key, "inline") == 0) word->asm_def->inline_def = on;
            else if (strcmp(key, "preserve") == 0) word->asm_def->preserve_def = on;
        }
    }
    ct_stack_push(&vm->stack, ct_make_int(1));
}
static void ct_intrinsic_definition_set_flags(CompileTimeVM *vm) { ct_definition_set_flags(vm, false); }
static void ct_intrinsic_definition_set_flags_by_name(CompileTimeVM *vm) { ct_definition_set_flags(vm, true); }

/* ct-definition-set-asm(-by-name) [*, target | text] -> [* | ok] */
static void ct_definition_set_asm(CompileTimeVM *vm, bool by_name) {
    const char *name = by_name ? "ct-definition-set-asm-by-name" : "ct-definition-set-asm";
    char *source = ct_strict_pop_string(vm, name);
    Word *word = ct_pop_definition_target(vm, name, by_name);
    if (!word) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    if (!word->asm_def) {
        char *msg = str_printf("%s: '%s' is a %s definition, not assembly", name, word->name, word_kind(word));
        ct_trace_error(vm, msg);
    }
    word->asm_def->body = source;
    word->asm_def->ct_jit_fn = NULL;      /* its code is made again */
    word->asm_def->ct_jit_gen = 0;
    ct_stack_push(&vm->stack, ct_make_int(1));
}
static void ct_intrinsic_definition_set_asm(CompileTimeVM *vm) { ct_definition_set_asm(vm, false); }
static void ct_intrinsic_definition_set_asm_by_name(CompileTimeVM *vm) { ct_definition_set_asm(vm, true); }

/* Parse tokens with the parser on them alone (as `ct-macro-set` does). */
static void parser_subparse(Parser *parser, TokenVec tokens) {
    TokenVec saved_tokens = parser->tokens;
    size_t saved_pos = parser->pos;
    bool saved_exhausted = parser->tokenizer_exhausted;
    Definition *saved_def = parser->current_def;
    size_t saved_control = parser->control_len;
    size_t saved_defs = parser->definition_stack_len;
    Token saved_last = parser->last_token;
    bool saved_has_last = parser->has_last_token;
    parser_enter_nested_tokens(parser);
    parser->tokens = tokens;
    parser->pos = 0;
    parser->tokenizer_exhausted = true;
    parser->current_def = NULL;
    parser_run_loop(parser);
    if (parser->current_def) {
        fprintf(stderr, "[error] the source does not end its definition\n");
        exit(1);
    }
    parser->tokens = saved_tokens;
    parser->pos = saved_pos;
    parser->tokenizer_exhausted = saved_exhausted;
    parser->nested_tokens--;
    parser->current_def = saved_def;
    parser->control_len = saved_control;
    parser->definition_stack_len = saved_defs;
    parser->last_token = saved_last;
    parser->has_last_token = saved_has_last;
}

/* ct-definition-set-body(-by-name) [*, target | syntax] -> [* | ok]: the
 * Syntax parsed as the word's new body; flags and priority are kept. */
static void ct_definition_set_body(CompileTimeVM *vm, bool by_name) {
    const char *name = by_name ? "ct-definition-set-body-by-name" : "ct-definition-set-body";
    CtValue body = ct_pop(vm);
    if (body.kind != CT_SYNTAX) {
        char *msg = str_printf("%s expects a Syntax body, got %s", name, ct_kind_name(body.kind));
        ct_trace_error(vm, msg);
    }
    Word *word = ct_pop_definition_target(vm, name, by_name);
    if (!word) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    if (word->macro_body || word->macro_expansion) {
        char *msg = str_printf("%s: '%s' is a macro; use ct-macro-set", name, word->name);
        ct_trace_error(vm, msg);
    }
    if (!word->definition) {
        char *msg = str_printf("%s: '%s' is a %s definition, not an L2 word", name, word->name, word_kind(word));
        ct_trace_error(vm, msg);
    }
    Definition old = *word->definition;
    bool immediate = word->immediate, compile_only = word->compile_only, runtime_only = word->runtime_only;
    bool inline_def = word->inline_def;
    int64_t priority = word->priority;
    char *source = word->source_text;
    TokenVec tokens;
    VEC_INIT(&tokens);
    Token head = body.as.list->items.len ? body.as.list->items.data[0].as.token : (Token){0};
    VEC_PUSH(&tokens, token_copy_with(&head, "word"));
    VEC_PUSH(&tokens, token_copy_with(&head, word->name));
    for (size_t i = 0; i < body.as.list->items.len; i++) VEC_PUSH(&tokens, body.as.list->items.data[i].as.token);
    VEC_PUSH(&tokens, token_copy_with(&head, "end"));
    parser_subparse(vm->parser, tokens);
    Word *now = dictionary_lookup(vm->dictionary, old.name);
    if (now && now->definition) {
        now->definition->immediate = immediate;
        now->definition->compile_only = compile_only;
        now->definition->runtime_only = runtime_only;
        now->definition->inline_def = inline_def;
        now->definition->preserve_def = old.preserve_def;
        now->immediate = immediate;
        now->compile_only = compile_only;
        now->runtime_only = runtime_only;
        now->inline_def = inline_def;
        now->priority = priority;
        now->source_text = source;
    }
    ct_stack_push(&vm->stack, ct_make_int(1));
}
static void ct_intrinsic_definition_set_body(CompileTimeVM *vm) { ct_definition_set_body(vm, false); }
static void ct_intrinsic_definition_set_body_by_name(CompileTimeVM *vm) { ct_definition_set_body(vm, true); }

static const char *ct_pop_new_name(CompileTimeVM *vm, const char *word) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_STR || !v.as.str[0]) {
        char *msg = str_printf("%s: the new name must be a non-empty string", word);
        ct_trace_error(vm, msg);
    }
    return v.as.str;
}

/* ct-definition-rename(-by-name) [*, target | new_name] -> [* | ok] */
static void ct_definition_rename(CompileTimeVM *vm, bool by_name) {
    const char *name = by_name ? "ct-definition-rename-by-name" : "ct-definition-rename";
    const char *new_name = ct_pop_new_name(vm, name);
    Word *word = ct_pop_definition_target(vm, name, by_name);
    if (!word) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    /* Its candidate moves to the new name; the old name selects again. */
    CandList *old_list = NULL;
    size_t old_index = 0;
    WordCand *cand = cand_selected(vm->dictionary, word);
    WordCand moved = {0};
    char *old_name = word->name;
    if (cand) {
        cand_by_handle(vm->dictionary, cand->handle, &old_list, &old_index);
        moved = *cand;
        memmove(&old_list->items[old_index], &old_list->items[old_index + 1],
                (old_list->len - old_index - 1) * sizeof(WordCand));
        old_list->len--;
    }
    strmap_set(&vm->dictionary->words, old_name, NULL);
    word->name = str_dup(new_name);
    if (word->definition) word->definition->name = word->name;
    if (word->asm_def) word->asm_def->name = word->name;
    dictionary_register(vm->dictionary, word);
    if (cand) {
        *moved.state = *word;
        CandList *list = cand_list(vm->dictionary, word->name, true);
        if (list->len == list->cap) {
            list->cap = list->cap ? list->cap * 2 : 4;
            list->items = (WordCand *)xrealloc(list->items, list->cap * sizeof(WordCand));
        }
        list->items[list->len++] = moved;
        cand_select(vm->parser, word->name);
        cand_select(vm->parser, old_name);
    }
    ct_stack_push(&vm->stack, ct_make_int(1));
}
static void ct_intrinsic_definition_rename(CompileTimeVM *vm) { ct_definition_rename(vm, false); }
static void ct_intrinsic_definition_rename_by_name(CompileTimeVM *vm) { ct_definition_rename(vm, true); }

/* ct-definition-clone(-by-name) [*, target | new_name] -> [*, handle | found] */
static void ct_definition_clone(CompileTimeVM *vm, bool by_name) {
    const char *name = by_name ? "ct-definition-clone-by-name" : "ct-definition-clone";
    const char *new_name = ct_pop_new_name(vm, name);
    Word *word = ct_pop_definition_target(vm, name, by_name);
    if (!word) {
        push_found(vm, ct_make_nil(), false);
        return;
    }
    Word *copy = (Word *)xmalloc(sizeof(Word));
    *copy = *word;
    copy->name = str_dup(new_name);
    copy->handle_id = 0;
    if (word->definition) {
        Definition *def = (Definition *)xmalloc(sizeof(Definition));
        *def = *word->definition;
        def->name = copy->name;
        copy->definition = def;
    }
    if (word->asm_def) {
        AsmDefinition *def = (AsmDefinition *)xmalloc(sizeof(AsmDefinition));
        *def = *word->asm_def;
        def->name = copy->name;
        copy->asm_def = def;
    }
    if (word->macro_metadata) {
        CtPtrPairVec memo;
        VEC_INIT(&memo);
        copy->macro_metadata = ct_deep_clone(ct_make_map(word->macro_metadata), &memo).as.map;
        free(memo.data);
    }
    dictionary_register(vm->dictionary, copy);
    cand_register(vm->parser, copy);      /* a candidate of its new name */
    push_found(vm, ct_make_handle(CT_HANDLE_DEFINITION, word_handle(copy)), true);
}
static void ct_intrinsic_definition_clone(CompileTimeVM *vm) { ct_definition_clone(vm, false); }
static void ct_intrinsic_definition_clone_by_name(CompileTimeVM *vm) { ct_definition_clone(vm, true); }

/* ct-definition-unregister(-by-name) [* | target] -> [* | ok] */
static void ct_definition_unregister(CompileTimeVM *vm, bool by_name) {
    const char *op = by_name ? "ct-definition-unregister-by-name" : "ct-definition-unregister";
    /* A candidate (by its handle, or the selected one by name) is removed,
     * and the next selected. */
    CandList *list = NULL;
    size_t index = 0;
    WordCand *cand = NULL;
    if (by_name) {
        const char *name = ct_pop_definition_string(vm, op, "name");
        Word *live = dictionary_lookup(vm->dictionary, name);
        cand = live ? cand_selected(vm->dictionary, live) : NULL;
        if (cand) cand_by_handle(vm->dictionary, cand->handle, &list, &index);
        if (!cand) {
            ct_stack_push(&vm->stack, ct_make_str(name));
            by_name = true;
        }
    } else {
        CtValue v = ct_stack_peek(&vm->stack);
        if (v.kind == CT_HANDLE && v.sub == CT_HANDLE_DEFINITION) {
            cand = cand_by_handle(vm->dictionary, v.as.i64, &list, &index);
        }
        if (cand) ct_pop(vm);
    }
    if (cand) {
        if (cand->owner) ct_owned_error(vm, op, cand->state->name, cand->owner);
        cand_remove(vm->parser, list, index);
        ct_stack_push(&vm->stack, ct_make_int(1));
        return;
    }
    Word *word = ct_pop_definition_target(vm, op, by_name);
    bool ok = word && (word->definition || word->asm_def || word->macro_body || word->macro_expansion
                       || word->is_extern);
    if (ok) strmap_set(&vm->dictionary->words, word->name, NULL);
    ct_stack_push(&vm->stack, ct_make_int(ok));
}
static void ct_intrinsic_definition_unregister(CompileTimeVM *vm) { ct_definition_unregister(vm, false); }
static void ct_intrinsic_definition_unregister_by_name(CompileTimeVM *vm) { ct_definition_unregister(vm, true); }

/* ct-definition-prefer-l2 [* | handle] -> [* | ok] */
static void ct_intrinsic_definition_prefer_l2(CompileTimeVM *vm) {
    Word *word = ct_pop_definition_target(vm, "ct-definition-prefer-l2", false);
    if (word) {
        word->prefer_l2 = true;
        word->compile_time_override = true;
    }
    ct_stack_push(&vm->stack, ct_make_int(word != NULL));
}

/* ct-definition-register-source [* | source] -> [* | handles]: the source's
 * word and :asm definitions, parsed and registered now. */
static long scan_to_block_close(TokenVec *tokens, size_t start, int depth);

static void ct_intrinsic_definition_register_source(CompileTimeVM *vm) {
    char *source = ct_strict_pop_string(vm, "ct-definition-register-source");
    Parser *parser = vm->parser;
    Tokenizer tokenizer;
    tokenizer_init(&tokenizer, parser->reader, source);
    tokenizer.path = "<ct-definition-register-source>";
    TokenVec tokens;
    VEC_INIT(&tokens);
    Token tok;
    while (tokenizer_next(&tokenizer, &tok)) VEC_PUSH(&tokens, tok);
    /* Validated before anything is registered (as the Python compiler): the
     * source holds only word and :asm definitions (and their modifiers). */
    for (size_t i = 0; i < tokens.len; i++) {
        const char *lx = tokens.data[i].lexeme;
        bool ok = true;
        if (strcmp(lx, "word") == 0) {
            long close = scan_to_block_close(&tokens, i + 2, 1);
            if (close < 0) ok = false;
            else i = (size_t)close;
        } else if (strcmp(lx, ":asm") == 0) {
            size_t k = i + 1;
            while (k < tokens.len && strcmp(tokens.data[k].lexeme, "}") != 0) k++;
            if (k + 1 >= tokens.len || strcmp(tokens.data[k + 1].lexeme, ";") != 0) ok = false;
            else i = k + 1;
        } else if (strcmp(lx, "priority") == 0 && i + 1 < tokens.len) {
            i++;
        } else if (strcmp(lx, "inline") != 0 && strcmp(lx, "preserve") != 0 && strcmp(lx, "immediate") != 0
                   && strcmp(lx, "compile-only") != 0 && strcmp(lx, "runtime") != 0) {
            ok = false;
        }
        if (!ok) {
            g_pending_error_code = "definition-source-invalid";
            ct_trace_error(vm, "ct-definition-register-source source must contain only word or :asm definitions");
        }
    }
    size_t forms_before = parser->module.forms.len;
    parser_subparse(parser, tokens);
    CtList *handles = ct_list_new();
    for (size_t i = forms_before; i < parser->module.forms.len; i++) {
        Form *form = &parser->module.forms.data[i];
        const char *name = form->kind == FORM_DEF ? ((Definition *)form->ptr)->name : ((AsmDefinition *)form->ptr)->name;
        Word *word = dictionary_lookup(vm->dictionary, name);
        if (word) VEC_PUSH(&handles->items, ct_make_handle(CT_HANDLE_DEFINITION, word_handle(word)));
    }
    ct_stack_push(&vm->stack, ct_make_list(handles));
}

/* The index of the token closing the `depth` blocks open at `start` (`end`,
 * or `again` for a `begin`), or -1; an `if` on the line of the preceding
 * `else` continues its chain; quotations are skipped. */
static long scan_to_block_close(TokenVec *tokens, size_t start, int depth) {
    int else_line = -1;
    for (size_t i = start; i < tokens->len; i++) {
        const char *lx = tokens->data[i].lexeme;
        if (strcmp(lx, "`") == 0) {
            i++;
            while (i < tokens->len && strcmp(tokens->data[i].lexeme, "`") != 0) i++;
        } else if (strcmp(lx, "end") == 0 || strcmp(lx, "again") == 0) {
            if (--depth <= 0) return (long)i;
        } else if (strcmp(lx, "if") == 0) {
            if (else_line != tokens->data[i].line) depth++;
        } else if (strcmp(lx, "else") == 0) {
            else_line = tokens->data[i].line;
        } else if (strcmp(lx, "match") == 0 || strcmp(lx, "with") == 0 || strcmp(lx, "for") == 0
                   || strcmp(lx, "while") == 0 || strcmp(lx, "begin") == 0) {
            depth++;
        }
    }
    return -1;
}

/* ct-definition-predeclare-all [*] -> [*]: every `word ... end` after the
 * current position (after the word being defined, inside one) is defined
 * now, so compile-time code can call words written further down; the
 * normal parse defines each again where it stands. */
static void ct_intrinsic_definition_predeclare_all(CompileTimeVM *vm) {
    Parser *parser = vm->parser;
    parser_tokenize_all(parser);
    size_t scan = parser->pos;
    if (parser->current_def) {
        long close = scan_to_block_close(&parser->tokens, scan, 1 + (int)parser->control_len);
        if (close < 0) ct_trace_error(vm, "ct-definition-predeclare-all could not find the end of the current word");
        scan = (size_t)close + 1;
    }
    while (scan + 1 < parser->tokens.len) {
        if (strcmp(parser->tokens.data[scan].lexeme, "word") != 0) {
            scan++;
            continue;
        }
        const char *name = parser->tokens.data[scan + 1].lexeme;
        long close = scan_to_block_close(&parser->tokens, scan + 2, 1);
        if (close < 0) {
            char *msg = str_printf("ct-definition-predeclare-all could not find the end of word '%s'", name);
            ct_trace_error(vm, msg);
        }
        TokenVec def;
        VEC_INIT(&def);
        for (size_t i = scan; i <= (size_t)close; i++) VEC_PUSH(&def, parser->tokens.data[i]);
        /* The definition's form is added by the normal parse, not here. */
        size_t forms = parser->module.forms.len;
        parser_subparse(parser, def);
        parser->module.forms.len = forms;
        scan = (size_t)close + 1;
    }
}

/* ---- Loop index, expansion limit, block openers ------------------------ */

/* i [*] -> [* | index]: the innermost compile-time `for` loop's index */
static void ct_intrinsic_loop_index(CompileTimeVM *vm) {
    if (!vm->loop_remaining.len) ct_trace_error(vm, "'i' used outside of a for loop");
    size_t top = vm->loop_remaining.len - 1;
    ct_stack_push(&vm->stack, ct_make_int((int64_t)vm->loop_initial.data[top] - vm->loop_remaining.data[top]));
}

/* The nesting limit of macro and rewrite expansion (kept for the words;
 * the C compiler's step budget bounds rewriting). */
static int64_t l2_expansion_limit = 64;

/* ct-expansion-get-depth-limit [*] -> [* | limit]; ct-expansion-set-depth-limit [* | limit] -> [*] */
static void ct_intrinsic_expansion_get_limit(CompileTimeVM *vm) {
    ct_stack_push(&vm->stack, ct_make_int(l2_expansion_limit));
}
static void ct_intrinsic_expansion_set_limit(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_INT || v.as.i64 < 1) {
        ct_trace_error(vm, "ct-expansion-set-depth-limit expects a positive integer");
    }
    l2_expansion_limit = v.as.i64;
}

/* ct-parser-unregister-block-opener [* | name] -> [*] (block openers are not
 * tracked separately by the C parser) */
static void ct_intrinsic_parser_unregister_block_opener(CompileTimeVM *vm) {
    CtValue v = ct_pop(vm);
    if (v.kind != CT_STR || !v.as.str[0]) {
        ct_trace_error(vm, "ct-parser-unregister-block-opener: name must be a non-empty string");
    }
}

/* ct-macro-get [* | handle] -> [*, record | found]; ct-macro-set [*, handle | patch] -> [* | ok]:
 * the -by-name words, on the word a handle names */
static void ct_intrinsic_macro_get(CompileTimeVM *vm) {
    Word *word = ct_pop_definition_target(vm, "ct-macro-get", false);
    if (!word || !word->macro_body) {
        push_found(vm, ct_make_nil(), false);
        return;
    }
    ct_stack_push(&vm->stack, ct_macro_record(word));
    ct_stack_push(&vm->stack, ct_make_int(1));
}
static void ct_intrinsic_macro_set(CompileTimeVM *vm) {
    CtValue patch = ct_pop(vm);
    Word *word = ct_pop_definition_target(vm, "ct-macro-set", false);
    if (!word) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }
    ct_stack_push(&vm->stack, ct_make_str(word->name));
    ct_stack_push(&vm->stack, patch);
    ct_intrinsic_macro_set_by_name(vm);
}

/* The built-in words that are compile-time only (the Python compiler's
 * compile_only words): a running program cannot call them.  The C VM's other
 * built-ins (stack words, arithmetic) are fast paths for runtime words.
 * tools/test_c_vm_parity.py checks this list against the Python compiler. */
static const char *const l2_ct_only_words[] = {
    "ct-control-add-close-op", "ct-control-depth", "ct-control-frame-new", "ct-control-get",
    "ct-control-get?", "ct-control-peek", "ct-control-pop", "ct-control-push",
    "ct-control-register-override", "ct-control-set", "ct-control-unregister-override", "ct-definition-asm",
    "ct-definition-asm-by-name", "ct-definition-body", "ct-definition-body-by-name",
    "ct-definition-candidates", "ct-definition-clone", "ct-definition-clone-by-name", "ct-definition-effect",
    "ct-definition-exists?", "ct-definition-get", "ct-definition-get-by-name", "ct-definition-list-names",
    "ct-definition-list-names-prefix", "ct-definition-predeclare-all", "ct-definition-prefer-l2",
    "ct-definition-prefer-l2-by-name", "ct-definition-register-source", "ct-definition-rename",
    "ct-definition-rename-by-name", "ct-definition-set-asm", "ct-definition-set-asm-by-name",
    "ct-definition-set-body", "ct-definition-set-body-by-name", "ct-definition-set-effect",
    "ct-definition-set-flags", "ct-definition-set-flags-by-name", "ct-definition-set-priority",
    "ct-definition-set-priority-by-name", "ct-definition-source", "ct-definition-source-by-name",
    "ct-definition-unregister", "ct-definition-unregister-by-name", "ct-diagnostic-error",
    "ct-diagnostic-error-at", "ct-diagnostic-list", "ct-diagnostic-note", "ct-diagnostic-raise",
    "ct-diagnostic-warning", "ct-event-emit", "ct-event-emit-object", "ct-event-enabled?",
    "ct-event-set-enabled", "ct-event-stream-enabled?", "ct-event-stream-set-enabled", "ct-event-subscribe",
    "ct-event-unsubscribe", "ct-expansion-get-depth-limit", "ct-expansion-set-depth-limit", "ct-label-new",
    "ct-lang-activate", "ct-lang-active?", "ct-lang-add-grammar-rewrite-named",
    "ct-lang-add-reader-rewrite-named", "ct-lang-add-token-hook", "ct-lang-create", "ct-lang-deactivate",
    "ct-lang-exists?", "ct-lang-get-meta", "ct-lang-get-resource-priority", "ct-lang-list",
    "ct-lang-list-active", "ct-lang-register-macro", "ct-lang-register-word", "ct-lang-remove",
    "ct-lang-remove-token-hook", "ct-lang-set-meta", "ct-lang-set-resource-priority",
    "ct-lang-set-token-hook-enabled", "ct-lang-set-token-hook-priority", "ct-lang-status",
    "ct-lang-unregister-resource", "ct-macro-context", "ct-macro-get", "ct-macro-get-by-name",
    "ct-macro-set", "ct-macro-set-by-name", "ct-op-emit", "ct-output-append-bss", "ct-output-append-data",
    "ct-output-append-text-preamble", "ct-output-clear-bss", "ct-output-clear-data",
    "ct-output-clear-text-preamble", "ct-output-set-bss", "ct-output-set-data",
    "ct-output-set-text-preamble", "ct-parser-checkpoint", "ct-parser-clear-token-hook",
    "ct-parser-collect-balanced", "ct-parser-collect-until", "ct-parser-consume", "ct-parser-current",
    "ct-parser-eof?", "ct-parser-error", "ct-parser-error-at", "ct-parser-expected", "ct-parser-get-pos",
    "ct-parser-inject", "ct-parser-last-line", "ct-parser-peek", "ct-parser-register-block-opener",
    "ct-parser-remaining", "ct-parser-restore", "ct-parser-session-begin", "ct-parser-session-commit",
    "ct-parser-session-rollback", "ct-parser-set-pos", "ct-parser-set-token-hook", "ct-parser-slice",
    "ct-parser-tail", "ct-parser-unregister-block-opener", "ct-recovery-get-restore-point",
    "ct-recovery-get-retry-limit", "ct-recovery-jump", "ct-recovery-list-restore-points",
    "ct-recovery-resume", "ct-recovery-set-retry-limit", "ct-rewrite-add-grammar",
    "ct-rewrite-add-grammar-named", "ct-rewrite-add-reader", "ct-rewrite-add-reader-named",
    "ct-rewrite-clear-grammar", "ct-rewrite-clear-loop-reports", "ct-rewrite-clear-reader",
    "ct-rewrite-dry-run", "ct-rewrite-get-loop-reports", "ct-rewrite-get-max-steps",
    "ct-rewrite-list-active-pipelines", "ct-rewrite-list-grammar", "ct-rewrite-list-reader",
    "ct-rewrite-loop-detection?", "ct-rewrite-remove", "ct-rewrite-rule-get-enabled",
    "ct-rewrite-rule-get-guard", "ct-rewrite-rule-get-pipeline", "ct-rewrite-rule-get-priority",
    "ct-rewrite-rule-set-enabled", "ct-rewrite-rule-set-guard", "ct-rewrite-rule-set-pipeline",
    "ct-rewrite-rule-set-priority", "ct-rewrite-run-on-list", "ct-rewrite-scope-pop",
    "ct-rewrite-scope-push", "ct-rewrite-set-loop-detection", "ct-rewrite-set-max-steps",
    "ct-rewrite-set-pipeline-active", "ct-rng-int", "ct-rng-range", "ct-rng-seed", "ct-tokenizer-get-config",
    "ct-tokenizer-run", "ct-tokenizer-set-config", "diagnostic-category", "diagnostic-code",
    "diagnostic-message", "diagnostic-new", "diagnostic-phase", "diagnostic-primary", "diagnostic-related",
    "diagnostic-severity", "emit", "event-name", "event-new", "event-payload", "event-payload-get",
    "event-payload-set", "event-timestamp", "expansion-frame-call-site", "expansion-frame-definition-origin",
    "expansion-frame-kind", "expansion-frame-name", "gensym", "i", "identifier?", "int>string", "lexeme",
    "list-append", "list-clear", "list-clone", "list-contains?", "list-deep-clone", "list-empty?",
    "list-extend", "list-find", "list-get", "list-insert", "list-last", "list-length", "list-new",
    "list-peek-front", "list-pop", "list-pop-front", "list-push-front", "list-remove", "list-reverse",
    "list-set", "list-slice", "list>syntax", "map-clear", "map-clone", "map-delete", "map-empty?", "map-get",
    "map-has?", "map-keys", "map-length", "map-merge", "map-new", "map-set", "map-values", "nil", "nil?",
    "repr", "source-cursor-eof?", "source-cursor-new", "source-cursor-peek", "source-cursor-pos",
    "source-cursor-read", "source-cursor-set-pos", "source-cursor-slice", "source-cursor-span",
    "source-origin-end", "source-origin-end-column", "source-origin-end-line", "source-origin-path",
    "source-origin-start", "source-origin-start-column", "source-origin-start-line", "static-assert",
    "string-append", "string-contains?", "string-ends-with?", "string-equal?", "string-join",
    "string-length", "string-lower", "string-replace", "string-split", "string-starts-with?", "string-strip",
    "string-upper", "string-utf8-length", "syntax-concat", "syntax-get", "syntax-length", "syntax-slice",
    "syntax>list", "token-column", "token-expansion-chain", "token-from-origin", "token-lexeme",
    "token-line", "token-origin", "token-slice", "token-with-lexeme", "token?", "try-string>int",
    NULL
};

static void bootstrap_dictionary(Dictionary *dict, Parser *parser, CompileTimeVM *vm) {
    (void)parser;
    register_ct_intrinsic(dict, "ct-label-new", ct_intrinsic_label_new);
    register_ct_intrinsic(dict, "ct-parser-get-pos", ct_intrinsic_parser_get_pos);
    register_ct_intrinsic(dict, "ct-parser-remaining", ct_intrinsic_parser_remaining);
    register_ct_intrinsic(dict, "ct-parser-set-pos", ct_intrinsic_parser_set_pos);
    register_ct_intrinsic(dict, "ct-parser-collect-balanced", ct_intrinsic_parser_collect_balanced);
    register_ct_intrinsic(dict, "gensym", ct_intrinsic_gensym);
    register_ct_intrinsic(dict, "string-replace", ct_intrinsic_string_replace);
    register_ct_intrinsic(dict, "ct-op-emit", ct_intrinsic_op_emit);
    register_ct_intrinsic(dict, "ct-control-frame-new", ct_intrinsic_control_frame_new);
    register_ct_intrinsic(dict, "ct-control-set", ct_intrinsic_control_set);
    register_ct_intrinsic(dict, "ct-control-get", ct_intrinsic_control_get);
    register_ct_intrinsic(dict, "ct-control-get?", ct_intrinsic_control_get_or_nil);
    register_ct_intrinsic(dict, "ct-control-add-close-op", ct_intrinsic_control_add_close_op);
    register_ct_intrinsic(dict, "ct-control-push", ct_intrinsic_control_push);
    register_ct_intrinsic(dict, "ct-control-pop", ct_intrinsic_control_pop);
    register_ct_intrinsic(dict, "ct-control-peek", ct_intrinsic_control_peek);
    register_ct_intrinsic(dict, "ct-control-depth", ct_intrinsic_control_depth);
    register_ct_intrinsic(dict, "ct-parser-last-line", ct_intrinsic_parser_last_line);
    register_ct_intrinsic(dict, "ct-parser-register-block-opener", ct_intrinsic_parser_register_block_opener);
    register_ct_intrinsic(dict, "ct-control-register-override", ct_intrinsic_control_register_override);
    register_ct_intrinsic(dict, "ct-control-unregister-override", ct_intrinsic_control_unregister_override);
    register_ct_intrinsic(dict, "syntax-concat", ct_intrinsic_syntax_concat);
    register_ct_intrinsic(dict, "nip", ct_intrinsic_nip);
    register_ct_intrinsic(dict, "tuck", ct_intrinsic_tuck);
    register_ct_intrinsic(dict, "-rot", ct_intrinsic_rot_back);
    register_ct_intrinsic(dict, "2dup", ct_intrinsic_2dup);
    register_ct_intrinsic(dict, "2drop", ct_intrinsic_2drop);
    register_ct_intrinsic(dict, "dup", ct_intrinsic_dup);
    register_ct_intrinsic(dict, "drop", ct_intrinsic_drop);
    register_ct_intrinsic(dict, "swap", ct_intrinsic_swap);
    register_ct_intrinsic(dict, "over", ct_intrinsic_over);
    register_ct_intrinsic(dict, "rot", ct_intrinsic_rot);
    register_ct_intrinsic(dict, "pick", ct_intrinsic_pick);
    register_ct_intrinsic(dict, "rpick", ct_intrinsic_rpick);
    register_ct_intrinsic(dict, ">r", ct_intrinsic_to_r);
    register_ct_intrinsic(dict, "r>", ct_intrinsic_from_r);
    register_ct_intrinsic(dict, "rdrop", ct_intrinsic_rdrop);
    register_ct_intrinsic(dict, "rswap", ct_intrinsic_rswap);
    register_ct_intrinsic(dict, "r@", ct_intrinsic_r_fetch);
    register_ct_intrinsic(dict, "+", ct_intrinsic_add);
    register_ct_intrinsic(dict, "-", ct_intrinsic_sub);
    register_ct_intrinsic(dict, "*", ct_intrinsic_mul);
    register_ct_intrinsic(dict, "/", ct_intrinsic_div);
    register_ct_intrinsic(dict, "%", ct_intrinsic_mod);
    register_ct_intrinsic(dict, "==", ct_intrinsic_eq);
    register_ct_intrinsic(dict, "!=", ct_intrinsic_ne);
    register_ct_intrinsic(dict, ">", ct_intrinsic_gt);
    register_ct_intrinsic(dict, "<", ct_intrinsic_lt);
    register_ct_intrinsic(dict, ">=", ct_intrinsic_ge);
    register_ct_intrinsic(dict, "<=", ct_intrinsic_le);
    register_ct_intrinsic(dict, "not", ct_intrinsic_not);
    register_ct_intrinsic(dict, "nil", ct_intrinsic_nil);
    register_ct_intrinsic(dict, "nil?", ct_intrinsic_nilp);
    register_ct_intrinsic(dict, "string-equal?", ct_intrinsic_string_equal);
    register_ct_intrinsic(dict, "string-length", ct_intrinsic_string_length);
    register_ct_intrinsic(dict, "string-append", ct_intrinsic_string_append);
    register_ct_intrinsic(dict, "try-string>int", ct_intrinsic_try_string_to_int);
    register_ct_intrinsic(dict, "string-contains?", ct_intrinsic_string_contains);
    register_ct_intrinsic(dict, "string-starts-with?", ct_intrinsic_string_starts_with);
    register_ct_intrinsic(dict, "string-ends-with?", ct_intrinsic_string_ends_with);
    register_ct_intrinsic(dict, "int>string", ct_intrinsic_int_to_string);
    register_ct_intrinsic(dict, "identifier?", ct_intrinsic_identifierp);
    register_ct_intrinsic(dict, "emit", ct_intrinsic_emit);
    register_ct_intrinsic(dict, "list>syntax", ct_intrinsic_list_to_syntax);
    register_ct_intrinsic(dict, "syntax>list", ct_intrinsic_syntax_to_list);
    register_ct_intrinsic(dict, "syntax-length", ct_intrinsic_syntax_length);
    register_ct_intrinsic(dict, L2_UNQUOTE_BEGIN, ct_intrinsic_unquote_begin);
    register_ct_intrinsic(dict, L2_UNQUOTE_END, ct_intrinsic_unquote_end);
    register_ct_intrinsic(dict, "list-new", ct_intrinsic_list_new);
    register_ct_intrinsic(dict, "list-append", ct_intrinsic_list_append);
    register_ct_intrinsic(dict, "list-pop", ct_intrinsic_list_pop);
    register_ct_intrinsic(dict, "list-pop-front", ct_intrinsic_list_pop_front);
    register_ct_intrinsic(dict, "list-peek-front", ct_intrinsic_list_peek_front);
    register_ct_intrinsic(dict, "list-push-front", ct_intrinsic_list_push_front);
    register_ct_intrinsic(dict, "list-reverse", ct_intrinsic_list_reverse);
    register_ct_intrinsic(dict, "list-clear", ct_intrinsic_list_clear);
    register_ct_intrinsic(dict, "list-length", ct_intrinsic_list_length);
    register_ct_intrinsic(dict, "list-empty?", ct_intrinsic_list_empty);
    register_ct_intrinsic(dict, "list-get", ct_intrinsic_list_get);
    register_ct_intrinsic(dict, "list-set", ct_intrinsic_list_set);
    register_ct_intrinsic(dict, "list-extend", ct_intrinsic_list_extend);
    register_ct_intrinsic(dict, "list-last", ct_intrinsic_list_last);
    register_ct_intrinsic(dict, "list-clone", ct_intrinsic_list_clone);
    register_ct_intrinsic(dict, "map-new", ct_intrinsic_map_new);
    register_ct_intrinsic(dict, "map-set", ct_intrinsic_map_set);
    register_ct_intrinsic(dict, "map-get", ct_intrinsic_map_get);
    register_ct_intrinsic(dict, "map-has?", ct_intrinsic_map_has);
    register_ct_intrinsic(dict, "map-length", ct_intrinsic_map_length);
    register_ct_intrinsic(dict, "map-empty?", ct_intrinsic_map_empty);
    register_ct_intrinsic(dict, "map-clear", ct_intrinsic_map_clear);
    register_ct_intrinsic(dict, "map-keys", ct_intrinsic_map_keys);
    register_ct_intrinsic(dict, "map-values", ct_intrinsic_map_values);
    register_ct_intrinsic(dict, "token-lexeme", ct_intrinsic_token_lexeme);
    register_ct_intrinsic(dict, "token-with-lexeme", ct_intrinsic_token_with_lexeme);
    register_ct_intrinsic(dict, "token-line", ct_intrinsic_token_line);
    register_ct_intrinsic(dict, "token-column", ct_intrinsic_token_column);
    register_ct_intrinsic(dict, "list-contains?", ct_intrinsic_list_contains);
    register_ct_intrinsic(dict, "list-find", ct_intrinsic_list_find);
    register_ct_intrinsic(dict, "list-insert", ct_intrinsic_list_insert);
    register_ct_intrinsic(dict, "list-remove", ct_intrinsic_list_remove);
    register_ct_intrinsic(dict, "list-slice", ct_intrinsic_list_slice);
    register_ct_intrinsic(dict, "list-deep-clone", ct_intrinsic_list_deep_clone);
    register_ct_intrinsic(dict, "map-clone", ct_intrinsic_map_clone);
    register_ct_intrinsic(dict, "map-delete", ct_intrinsic_map_delete);
    register_ct_intrinsic(dict, "map-merge", ct_intrinsic_map_merge);
    register_ct_intrinsic(dict, "string-join", ct_intrinsic_string_join);
    register_ct_intrinsic(dict, "string-split", ct_intrinsic_string_split);
    register_ct_intrinsic(dict, "string-strip", ct_intrinsic_string_strip);
    register_ct_intrinsic(dict, "string-lower", ct_intrinsic_string_lower);
    register_ct_intrinsic(dict, "string-upper", ct_intrinsic_string_upper);
    register_ct_intrinsic(dict, "string-utf8-length", ct_intrinsic_string_utf8_length);
    register_ct_intrinsic(dict, "static-assert", ct_intrinsic_static_assert);
    register_ct_intrinsic(dict, "repr", ct_intrinsic_repr);
    register_ct_intrinsic(dict, "token?", ct_intrinsic_tokenp);
    register_ct_intrinsic(dict, "ct-definition-exists?", ct_intrinsic_definition_exists);
    register_ct_intrinsic(dict, "ct-definition-list-names", ct_intrinsic_definition_list_names);
    register_ct_intrinsic(dict, "ct-definition-list-names-prefix", ct_intrinsic_definition_list_names_prefix);
    register_ct_intrinsic(dict, "lexeme", ct_intrinsic_lexeme);
    register_ct_intrinsic(dict, "token-slice", ct_intrinsic_token_slice);
    register_ct_intrinsic(dict, "ct-parser-tail", ct_intrinsic_parser_tail);
    register_ct_intrinsic(dict, "ct-parser-slice", ct_intrinsic_parser_slice);
    register_ct_intrinsic(dict, "ct-parser-expected", ct_intrinsic_parser_expected);
    register_ct_intrinsic(dict, "ct-parser-error-at", ct_intrinsic_parser_error_at);
    register_ct_intrinsic(dict, "ct-macro-get-by-name", ct_intrinsic_macro_get_by_name);
    register_ct_intrinsic(dict, "ct-macro-set-by-name", ct_intrinsic_macro_set_by_name);
    register_ct_intrinsic(dict, "ct-rng-seed", ct_intrinsic_rng_seed);
    register_ct_intrinsic(dict, "ct-rng-int", ct_intrinsic_rng_int);
    register_ct_intrinsic(dict, "ct-rng-range", ct_intrinsic_rng_range);
    register_ct_intrinsic(dict, "ct-diagnostic-error", ct_intrinsic_diagnostic_error);
    register_ct_intrinsic(dict, "ct-diagnostic-error-at", ct_intrinsic_diagnostic_error_at);
    register_ct_intrinsic(dict, "ct-diagnostic-warning", ct_intrinsic_diagnostic_warning);
    register_ct_intrinsic(dict, "ct-diagnostic-note", ct_intrinsic_diagnostic_note);
    register_ct_intrinsic(dict, "event-new", ct_intrinsic_event_new);
    register_ct_intrinsic(dict, "event-name", ct_intrinsic_event_name);
    register_ct_intrinsic(dict, "event-payload", ct_intrinsic_event_payload);
    register_ct_intrinsic(dict, "event-payload-get", ct_intrinsic_event_payload_get);
    register_ct_intrinsic(dict, "event-payload-set", ct_intrinsic_event_payload_set);
    register_ct_intrinsic(dict, "event-timestamp", ct_intrinsic_event_timestamp);
    register_ct_intrinsic(dict, "ct-definition-set-effect", ct_intrinsic_definition_set_effect);
    register_ct_intrinsic(dict, "ct-definition-effect", ct_intrinsic_definition_effect);
    register_ct_intrinsic(dict, "__meta-runtime-source", ct_intrinsic_meta_runtime_source);
    register_ct_intrinsic(dict, "ct-tokenizer-get-config", ct_intrinsic_tokenizer_get_config);
    register_ct_intrinsic(dict, "ct-tokenizer-set-config", ct_intrinsic_tokenizer_set_config);
    register_ct_intrinsic(dict, "ct-tokenizer-run", ct_intrinsic_tokenizer_run);
    register_ct_intrinsic(dict, "ct-parser-collect-until", ct_intrinsic_parser_collect_until);
    register_ct_intrinsic(dict, "token-origin", ct_intrinsic_token_origin);
    register_ct_intrinsic(dict, "token-expansion-chain", ct_intrinsic_token_expansion_chain);
    register_ct_intrinsic(dict, "token-from-origin", ct_intrinsic_token_from_origin);
    register_ct_intrinsic(dict, "expansion-frame-kind", ct_intrinsic_frame_kind);
    register_ct_intrinsic(dict, "expansion-frame-name", ct_intrinsic_frame_name);
    register_ct_intrinsic(dict, "expansion-frame-call-site", ct_intrinsic_frame_call_site);
    register_ct_intrinsic(dict, "expansion-frame-definition-origin", ct_intrinsic_frame_definition_origin);
    register_ct_intrinsic(dict, "ct-macro-context", ct_intrinsic_macro_context);
    register_ct_intrinsic(dict, "source-origin-path", ct_intrinsic_origin_path);
    register_ct_intrinsic(dict, "source-origin-start", ct_intrinsic_origin_start);
    register_ct_intrinsic(dict, "source-origin-end", ct_intrinsic_origin_end);
    register_ct_intrinsic(dict, "source-origin-start-line", ct_intrinsic_origin_start_line);
    register_ct_intrinsic(dict, "source-origin-start-column", ct_intrinsic_origin_start_column);
    register_ct_intrinsic(dict, "source-origin-end-line", ct_intrinsic_origin_end_line);
    register_ct_intrinsic(dict, "source-origin-end-column", ct_intrinsic_origin_end_column);
    register_ct_intrinsic(dict, "ct-lang-create", ct_intrinsic_lang_create);
    register_ct_intrinsic(dict, "ct-lang-exists?", ct_intrinsic_lang_exists);
    register_ct_intrinsic(dict, "ct-lang-activate", ct_intrinsic_lang_activate);
    register_ct_intrinsic(dict, "ct-lang-deactivate", ct_intrinsic_lang_deactivate);
    register_ct_intrinsic(dict, "ct-lang-status", ct_intrinsic_lang_status);
    register_ct_intrinsic(dict, "ct-lang-register-macro", ct_intrinsic_lang_register_macro);
    register_ct_intrinsic(dict, "ct-lang-register-word", ct_intrinsic_lang_register_word);
    register_ct_intrinsic(dict, "ct-lang-add-token-hook", ct_intrinsic_lang_add_token_hook);
    register_ct_intrinsic(dict, "ct-lang-remove-token-hook", ct_intrinsic_lang_remove_token_hook);
    register_ct_intrinsic(dict, "ct-lang-add-grammar-rewrite-named", ct_intrinsic_lang_add_grammar_rewrite);
    register_ct_intrinsic(dict, "ct-lang-add-reader-rewrite-named", ct_intrinsic_lang_add_reader_rewrite);
    register_ct_intrinsic(dict, "ct-rewrite-add-grammar", ct_intrinsic_rw_add_grammar);
    register_ct_intrinsic(dict, "ct-rewrite-add-grammar-named", ct_intrinsic_rw_add_grammar_named);
    register_ct_intrinsic(dict, "ct-rewrite-add-reader", ct_intrinsic_rw_add_reader);
    register_ct_intrinsic(dict, "ct-rewrite-add-reader-named", ct_intrinsic_rw_add_reader_named);
    register_ct_intrinsic(dict, "ct-rewrite-remove", ct_intrinsic_rw_remove);
    register_ct_intrinsic(dict, "ct-macro-get", ct_intrinsic_macro_get);
    register_ct_intrinsic(dict, "ct-macro-set", ct_intrinsic_macro_set);
    register_ct_intrinsic(dict, "i", ct_intrinsic_loop_index);
    register_ct_intrinsic(dict, "ct-expansion-get-depth-limit", ct_intrinsic_expansion_get_limit);
    register_ct_intrinsic(dict, "ct-expansion-set-depth-limit", ct_intrinsic_expansion_set_limit);
    register_ct_intrinsic(dict, "ct-parser-unregister-block-opener", ct_intrinsic_parser_unregister_block_opener);
    register_ct_intrinsic(dict, "ct-definition-get", ct_intrinsic_definition_get);
    register_ct_intrinsic(dict, "ct-definition-get-by-name", ct_intrinsic_definition_get_by_name);
    register_ct_intrinsic(dict, "ct-definition-candidates", ct_intrinsic_definition_candidates);
    register_ct_intrinsic(dict, "ct-definition-body", ct_intrinsic_definition_body);
    register_ct_intrinsic(dict, "ct-definition-body-by-name", ct_intrinsic_definition_body_by_name);
    register_ct_intrinsic(dict, "ct-definition-asm", ct_intrinsic_definition_asm);
    register_ct_intrinsic(dict, "ct-definition-asm-by-name", ct_intrinsic_definition_asm_by_name);
    register_ct_intrinsic(dict, "ct-definition-source", ct_intrinsic_definition_source);
    register_ct_intrinsic(dict, "ct-definition-source-by-name", ct_intrinsic_definition_source_by_name);
    register_ct_intrinsic(dict, "ct-definition-set-priority", ct_intrinsic_definition_set_priority);
    register_ct_intrinsic(dict, "ct-definition-set-priority-by-name", ct_intrinsic_definition_set_priority_by_name);
    register_ct_intrinsic(dict, "ct-definition-set-flags", ct_intrinsic_definition_set_flags);
    register_ct_intrinsic(dict, "ct-definition-set-flags-by-name", ct_intrinsic_definition_set_flags_by_name);
    register_ct_intrinsic(dict, "ct-definition-set-asm", ct_intrinsic_definition_set_asm);
    register_ct_intrinsic(dict, "ct-definition-set-asm-by-name", ct_intrinsic_definition_set_asm_by_name);
    register_ct_intrinsic(dict, "ct-definition-set-body", ct_intrinsic_definition_set_body);
    register_ct_intrinsic(dict, "ct-definition-set-body-by-name", ct_intrinsic_definition_set_body_by_name);
    register_ct_intrinsic(dict, "ct-definition-rename", ct_intrinsic_definition_rename);
    register_ct_intrinsic(dict, "ct-definition-rename-by-name", ct_intrinsic_definition_rename_by_name);
    register_ct_intrinsic(dict, "ct-definition-clone", ct_intrinsic_definition_clone);
    register_ct_intrinsic(dict, "ct-definition-clone-by-name", ct_intrinsic_definition_clone_by_name);
    register_ct_intrinsic(dict, "ct-definition-unregister", ct_intrinsic_definition_unregister);
    register_ct_intrinsic(dict, "ct-definition-unregister-by-name", ct_intrinsic_definition_unregister_by_name);
    register_ct_intrinsic(dict, "ct-definition-prefer-l2", ct_intrinsic_definition_prefer_l2);
    register_ct_intrinsic(dict, "ct-definition-register-source", ct_intrinsic_definition_register_source);
    register_ct_intrinsic(dict, "ct-definition-predeclare-all", ct_intrinsic_definition_predeclare_all);
    register_ct_intrinsic(dict, "ct-lang-list", ct_intrinsic_lang_list);
    register_ct_intrinsic(dict, "ct-lang-list-active", ct_intrinsic_lang_list_active);
    register_ct_intrinsic(dict, "ct-lang-set-meta", ct_intrinsic_lang_set_meta);
    register_ct_intrinsic(dict, "ct-lang-get-meta", ct_intrinsic_lang_get_meta);
    register_ct_intrinsic(dict, "ct-lang-set-token-hook-priority", ct_intrinsic_lang_set_hook_priority);
    register_ct_intrinsic(dict, "ct-lang-set-token-hook-enabled", ct_intrinsic_lang_set_hook_enabled);
    register_ct_intrinsic(dict, "ct-lang-set-resource-priority", ct_intrinsic_lang_set_resource_priority);
    register_ct_intrinsic(dict, "ct-lang-get-resource-priority", ct_intrinsic_lang_get_resource_priority);
    register_ct_intrinsic(dict, "ct-lang-unregister-resource", ct_intrinsic_lang_unregister_resource);
    register_ct_intrinsic(dict, "ct-lang-remove", ct_intrinsic_lang_remove);
    register_ct_intrinsic(dict, "syntax-get", ct_intrinsic_syntax_get);
    register_ct_intrinsic(dict, "syntax-slice", ct_intrinsic_syntax_slice);
    register_ct_intrinsic(dict, "source-cursor-new", ct_intrinsic_cursor_new);
    register_ct_intrinsic(dict, "source-cursor-read", ct_intrinsic_cursor_read);
    register_ct_intrinsic(dict, "source-cursor-peek", ct_intrinsic_cursor_peek);
    register_ct_intrinsic(dict, "source-cursor-eof?", ct_intrinsic_cursor_eof);
    register_ct_intrinsic(dict, "source-cursor-pos", ct_intrinsic_cursor_pos);
    register_ct_intrinsic(dict, "source-cursor-set-pos", ct_intrinsic_cursor_set_pos);
    register_ct_intrinsic(dict, "source-cursor-slice", ct_intrinsic_cursor_slice);
    register_ct_intrinsic(dict, "source-cursor-span", ct_intrinsic_cursor_span);
    register_ct_intrinsic(dict, "diagnostic-new", ct_intrinsic_diagnostic_new);
    register_ct_intrinsic(dict, "diagnostic-severity", ct_intrinsic_diag_severity);
    register_ct_intrinsic(dict, "diagnostic-code", ct_intrinsic_diag_code);
    register_ct_intrinsic(dict, "diagnostic-category", ct_intrinsic_diag_category);
    register_ct_intrinsic(dict, "diagnostic-phase", ct_intrinsic_diag_phase);
    register_ct_intrinsic(dict, "diagnostic-message", ct_intrinsic_diag_message);
    register_ct_intrinsic(dict, "diagnostic-primary", ct_intrinsic_diag_primary);
    register_ct_intrinsic(dict, "diagnostic-related", ct_intrinsic_diag_related);
    register_ct_intrinsic(dict, "ct-diagnostic-raise", ct_intrinsic_diagnostic_raise);
    register_ct_intrinsic(dict, "ct-diagnostic-list", ct_intrinsic_diagnostic_list);
    register_ct_intrinsic(dict, "ct-event-subscribe", ct_intrinsic_event_subscribe);
    register_ct_intrinsic(dict, "ct-recovery-list-restore-points", ct_intrinsic_recovery_list);
    register_ct_intrinsic(dict, "ct-recovery-get-restore-point", ct_intrinsic_recovery_get);
    register_ct_intrinsic(dict, "ct-recovery-jump", ct_intrinsic_recovery_jump);
    register_ct_intrinsic(dict, "ct-recovery-resume", ct_intrinsic_recovery_resume);
    register_ct_intrinsic(dict, "ct-recovery-get-retry-limit", ct_intrinsic_recovery_get_limit);
    register_ct_intrinsic(dict, "ct-recovery-set-retry-limit", ct_intrinsic_recovery_set_limit);
    register_ct_intrinsic(dict, "ct-event-unsubscribe", ct_intrinsic_event_unsubscribe);
    register_ct_intrinsic(dict, "ct-event-emit", ct_intrinsic_event_emit);
    register_ct_intrinsic(dict, "ct-event-emit-object", ct_intrinsic_event_emit_object);
    register_ct_intrinsic(dict, "ct-event-enabled?", ct_intrinsic_event_enabled);
    register_ct_intrinsic(dict, "ct-event-set-enabled", ct_intrinsic_event_set_enabled);
    register_ct_intrinsic(dict, "ct-event-stream-enabled?", ct_intrinsic_event_stream_enabled);
    register_ct_intrinsic(dict, "ct-event-stream-set-enabled", ct_intrinsic_event_stream_set_enabled);
    register_ct_intrinsic(dict, "ct-parser-session-begin", ct_intrinsic_parser_session_begin);
    register_ct_intrinsic(dict, "ct-parser-session-commit", ct_intrinsic_parser_session_commit);
    register_ct_intrinsic(dict, "ct-parser-session-rollback", ct_intrinsic_parser_session_rollback);
    register_ct_intrinsic(dict, "ct-parser-checkpoint", ct_intrinsic_parser_checkpoint);
    register_ct_intrinsic(dict, "ct-parser-restore", ct_intrinsic_parser_restore);
    register_ct_intrinsic(dict, "ct-lang-active?", ct_intrinsic_lang_active);
    register_ct_intrinsic(dict, "ct-rewrite-clear-reader", ct_intrinsic_rw_clear_reader);
    register_ct_intrinsic(dict, "ct-rewrite-clear-grammar", ct_intrinsic_rw_clear_grammar);
    register_ct_intrinsic(dict, "ct-rewrite-list-reader", ct_intrinsic_rw_list_reader);
    register_ct_intrinsic(dict, "ct-rewrite-list-grammar", ct_intrinsic_rw_list_grammar);
    register_ct_intrinsic(dict, "ct-rewrite-loop-detection?", ct_intrinsic_rw_loop_detection_p);
    register_ct_intrinsic(dict, "ct-rewrite-get-loop-reports", ct_intrinsic_rw_get_loop_reports);
    register_ct_intrinsic(dict, "ct-rewrite-clear-loop-reports", ct_intrinsic_rw_clear_loop_reports);
    register_ct_intrinsic(dict, "ct-rewrite-get-max-steps", ct_intrinsic_rw_get_max_steps);
    register_ct_intrinsic(dict, "ct-rewrite-dry-run", ct_intrinsic_rw_dry_run);
    register_ct_intrinsic(dict, "ct-rewrite-rule-set-priority", ct_intrinsic_rw_set_priority);
    register_ct_intrinsic(dict, "ct-rewrite-rule-get-priority", ct_intrinsic_rw_get_priority);
    register_ct_intrinsic(dict, "ct-rewrite-rule-set-enabled", ct_intrinsic_rw_set_enabled);
    register_ct_intrinsic(dict, "ct-rewrite-rule-get-enabled", ct_intrinsic_rw_get_enabled);
    register_ct_intrinsic(dict, "ct-rewrite-rule-get-pipeline", ct_intrinsic_rw_get_pipeline);
    register_ct_intrinsic(dict, "ct-rewrite-rule-set-guard", ct_intrinsic_rw_set_guard);
    register_ct_intrinsic(dict, "ct-rewrite-rule-get-guard", ct_intrinsic_rw_get_guard);
    register_ct_intrinsic(dict, "ct-rewrite-list-active-pipelines", ct_intrinsic_rw_list_active_pipelines);
    register_ct_intrinsic(dict, "ct-rewrite-rule-set-pipeline", ct_intrinsic_rw_set_pipeline);
    register_ct_intrinsic(dict, "ct-rewrite-run-on-list", ct_intrinsic_rw_run_on_list);
    register_ct_intrinsic(dict, "ct-rewrite-scope-push", ct_intrinsic_rw_scope_push);
    register_ct_intrinsic(dict, "ct-rewrite-scope-pop", ct_intrinsic_rw_scope_pop);
    register_ct_intrinsic(dict, "ct-rewrite-set-loop-detection", ct_intrinsic_rw_set_loop_detection);
    register_ct_intrinsic(dict, "ct-rewrite-set-max-steps", ct_intrinsic_rw_set_max_steps);
    register_ct_intrinsic(dict, "ct-rewrite-set-pipeline-active", ct_intrinsic_rw_set_pipeline_active);
    register_ct_intrinsic(dict, "ct-parser-consume", ct_intrinsic_parser_consume);
    register_ct_intrinsic(dict, "ct-parser-peek", ct_intrinsic_parser_peek);
    register_ct_intrinsic(dict, "ct-parser-eof?", ct_intrinsic_parser_eof);
    register_ct_intrinsic(dict, "ct-parser-inject", ct_intrinsic_parser_inject);
    register_ct_intrinsic(dict, "ct-parser-current", ct_intrinsic_parser_current);
    register_ct_intrinsic(dict, "ct-output-append-data", ct_intrinsic_output_append_data);
    register_ct_intrinsic(dict, "ct-output-clear-data", ct_intrinsic_output_clear_data);
    register_ct_intrinsic(dict, "ct-output-set-data", ct_intrinsic_output_set_data);
    register_ct_intrinsic(dict, "ct-parser-set-token-hook", ct_intrinsic_set_token_hook);
    register_ct_intrinsic(dict, "ct-parser-clear-token-hook", ct_intrinsic_clear_token_hook);
    register_ct_intrinsic(dict, "ct-parser-error", ct_intrinsic_parse_error);
    register_ct_intrinsic(dict, "ct-output-clear-text-preamble", ct_intrinsic_output_clear_text_preamble);
    register_ct_intrinsic(dict, "ct-output-append-text-preamble", ct_intrinsic_output_append_text_preamble);
    register_ct_intrinsic(dict, "ct-output-set-text-preamble", ct_intrinsic_output_set_text_preamble);
    register_ct_intrinsic(dict, "ct-output-clear-bss", ct_intrinsic_output_clear_bss);
    register_ct_intrinsic(dict, "ct-output-append-bss", ct_intrinsic_output_append_bss);
    register_ct_intrinsic(dict, "ct-output-set-bss", ct_intrinsic_output_set_bss);
    register_ct_intrinsic(dict, "eval_program", ct_intrinsic_eval_program);
    register_ct_intrinsic(dict, "ct-definition-prefer-l2-by-name", ct_intrinsic_definition_prefer_l2_by_name);

    Word *ct_word = dictionary_lookup(dict, "CT");
    if (!ct_word) {
        ct_word = (Word *)xmalloc(sizeof(Word));
        memset(ct_word, 0, sizeof(Word));
        ct_word->name = str_dup("CT");
        dictionary_register(dict, ct_word);
    }
    ct_word->ct_intrinsic = ct_intrinsic_ct_flag;
    ct_word->compile_only = false;
    ct_word->runtime_only = false;
    ct_word->compile_time_override = false;

    AsmDefinition *ct_asm = (AsmDefinition *)xmalloc(sizeof(AsmDefinition));
    memset(ct_asm, 0, sizeof(AsmDefinition));
    ct_asm->name = str_dup("CT");
    ct_asm->body = str_dup(
        "    mov rax, 0x4C3243545F464C47\n"
        "    shr rax, 63\n"
        "    sub r12, 8\n"
        "    mov [r12], rax\n"
    );
    ct_word->asm_def = ct_asm;

    Form ct_form = {0};
    ct_form.kind = FORM_ASM;
    ct_form.ptr = ct_asm;
    VEC_PUSH(&parser->module.forms, ct_form);

    for (size_t i = 0; l2_ct_only_words[i]; i++) {
        Word *word = dictionary_lookup(dict, l2_ct_only_words[i]);
        if (word) word->ct_only = true;
    }
    vm->dictionary = dict;
}

static void emit_push_literal(FunctionEmitter *builder, int64_t value) {
    emit_line(builder, str_printf("    ; push %lld", (long long)value));
    emit_line(builder, "    sub r12, 8");
    if (value >= INT32_MIN && value <= INT32_MAX) {
        emit_line(builder, str_printf("    mov qword [r12], %lld", (long long)value));
    } else {
        /* A store takes a 32-bit immediate: a wider value goes through rax. */
        emit_line(builder, str_printf("    mov rax, %lld", (long long)value));
        emit_line(builder, "    mov [r12], rax");
    }
}

static void emit_push_literal_u64(FunctionEmitter *builder, uint64_t value) {
    emit_line(builder, str_printf("    ; push %llu", (unsigned long long)value));
    emit_line(builder, "    sub r12, 8");
    emit_line(builder, str_printf("    mov rax, %llu", (unsigned long long)value));
    emit_line(builder, "    mov [r12], rax");
}

static void emit_push_label(FunctionEmitter *builder, const char *label) {
    emit_line(builder, str_printf("    ; push %s", label));
    emit_line(builder, str_printf("    lea rax, [rel %s]", label));
    emit_line(builder, "    sub r12, 8");
    emit_line(builder, "    mov [r12], rax");
}

static void emit_push_from(FunctionEmitter *builder, const char *reg) {
    emit_line(builder, "    sub r12, 8");
    emit_line(builder, str_printf("    mov [r12], %s", reg));
}

static void emit_pop_to(FunctionEmitter *builder, const char *reg) {
    emit_line(builder, str_printf("    mov %s, [r12]", reg));
    emit_line(builder, "    add r12, 8");
}

/* Library emission (--artifact shared/static/obj, as the Python compiler):
 * every runtime word is emitted and exported, extern calls go through the
 * PLT and there is no _start.  With emit_c_abi, each word also gets a SysV
 * wrapper l2_NAME(argc, ...) and emit_c_header receives their declarations. */
static void fx_read_comment(const Token *token, const char *name, StackEffect *fx);
static bool asm_auto_inline_ok(AsmDefinition *def);
static bool emit_library_mode = false;
/* l2c's optimizations and stack check (eval compiles without them). */
static bool emit_stack_check = false;
static bool emit_peephole = false;
static bool emit_folding = false;
static bool emit_unroll = false;
static bool emit_auto_inline = false;
/* --check-rstack: words check their return stack at each return. */
static bool emit_rstack_check = false;
static const char *g_rstack_fail_label = NULL;
static bool emit_c_abi = false;
static const char *emit_module_name = "l2";
static char *emit_c_header = NULL;

static void emission_init(Emission *emission) {
    VEC_INIT(&emission->text);
    VEC_INIT(&emission->data);
    VEC_INIT(&emission->bss);
}

typedef struct {
    Emission *emission;
    Dictionary *dictionary;
    StrMap string_labels;
    StrMap externs;
    StrMap label_cache;
    int unique_id;
    bool debug;
    /* The extra-argument count of the variadic extern called next (the
     * literal before it), or -1. */
    int64_t pending_va;
    /* The words emitted (emit_reachable_words), or NULL for all. */
    StrMap *reach;
    /* A checked word was emitted: the report routine follows. */
    bool rstack_fail_used;
} EmitContext;

static void emit_reach_walk(Dictionary *dict, StrMap *reach, StrVec *work_vec);
static void emit_asm_inline(EmitContext *ctx, FunctionEmitter *builder, AsmDefinition *def);

static void emit_extern(EmitContext *ctx, const char *name) {
    name = extern_symbol(name);
    if (strmap_has(&ctx->externs, name)) {
        return;
    }
    strmap_set(&ctx->externs, name, (void *)1);
    /* `$name`: a name to NASM even when it is a keyword (abs) or a mnemonic. */
    VEC_PUSH(&ctx->emission->text, str_printf("extern $%s", extern_symbol(name)));
}

static const char *emit_string_literal(EmitContext *ctx, const char *value) {
    char *label = (char *)strmap_get(&ctx->string_labels, value);
    if (label) {
        return label;
    }
    label = str_printf("__str_%d", ctx->unique_id++);
    strmap_set(&ctx->string_labels, value, label);
    StrVec bytes;
    VEC_INIT(&bytes);
    for (const unsigned char *p = (const unsigned char *)value; *p; p++) {
        VEC_PUSH(&bytes, str_printf("%u", (unsigned int)*p));
    }
    VEC_PUSH(&bytes, str_dup("0"));
    char *joined_bytes = str_join_parts(bytes.data, bytes.len, ", ", NULL);
    char *line = str_printf("%s: db %s", label, joined_bytes);
    free(joined_bytes);
    VEC_PUSH(&ctx->emission->data, line);
    return label;
}

static const char *emit_word_label(EmitContext *ctx, const char *name) {
    char *label = (char *)strmap_get(&ctx->label_cache, name);
    if (label) {
        return label;
    }
    if (strcmp(name, "_start") == 0) return "_start";     /* the entry point, as named */
    char *sanitized = sanitize_label(name);
    label = str_printf("w_%s", sanitized);
    free(sanitized);
    strmap_set(&ctx->label_cache, name, label);
    return label;
}

static bool inline_stack_has(StrVec *stack, const char *name) {
    for (size_t i = 0; i < stack->len; i++) {
        if (strcmp(stack->data[i], name) == 0) {
            return true;
        }
    }
    return false;
}

static bool is_float_type(const char *type) {
    return type && (strcmp(type, "double") == 0 || strcmp(type, "float") == 0);
}

/* A call of a C function, as the Python compiler makes it: the arguments
 * from the data stack into registers, the stack aligned to 16 bytes, the
 * result pushed.  A legacy `extern NAME IN OUT` takes IN longs and returns
 * a long when OUT; a variadic one takes the extra arguments its count (the
 * literal before the call) names. */
static void emit_extern_call(EmitContext *ctx, FunctionEmitter *builder, Word *word) {
    emit_extern(ctx, word->name);
    int argc = word->extern_arg_types ? word->extern_arg_count : word->extern_inputs;
    const char *ret_type = word->extern_arg_types ? word->extern_ret_type
                           : (word->extern_outputs > 0 ? "long" : "void");
    if (word->extern_variadic) {
        if (ctx->pending_va < 0) {
            fprintf(stderr, "[error] variadic extern '%s' requires a literal arg count on TOS\n", word->name);
            exit(1);
        }
        argc += (int)ctx->pending_va;
    }
    ctx->pending_va = -1;
    const char *int_regs[] = {"rdi", "rsi", "rdx", "rcx", "r8", "r9"};
    const char *float_regs[] = {"xmm0", "xmm1", "xmm2", "xmm3", "xmm4", "xmm5", "xmm6", "xmm7"};
    int int_idx = 0;
    int float_idx = 0;
    for (int i = 0; i < argc; i++) {
        const char *type = word->extern_arg_types && i < word->extern_arg_count ? word->extern_arg_types[i] : "long";
        int offset = (argc - 1 - i) * 8;
        if (is_float_type(type)) {
            if (float_idx >= 8) {
                fprintf(stderr, "[error] too many float args for extern %s\n", word->name);
                exit(1);
            }
            emit_line(builder, str_printf("    movq %s, [r12 + %d]", float_regs[float_idx], offset));
            float_idx++;
        } else {
            if (int_idx >= 6) {
                fprintf(stderr, "[error] too many int args for extern %s\n", word->name);
                exit(1);
            }
            emit_line(builder, str_printf("    mov %s, [r12 + %d]", int_regs[int_idx], offset));
            int_idx++;
        }
    }
    if (argc) emit_line(builder, str_printf("    add r12, %d", argc * 8));
    emit_line(builder, "    mov r11, rsp");
    emit_line(builder, "    and r11, 15");
    char *align_label = str_printf(".L_align_%d", ctx->unique_id++);
    emit_line(builder, str_printf("    cmp r11, 0"));
    emit_line(builder, str_printf("    je %s", align_label));
    emit_line(builder, "    sub rsp, 8");
    emit_line(builder, "    xor eax, eax");
    emit_line(builder, str_printf("    mov al, %d", float_idx));
    emit_line(builder, str_printf(emit_library_mode ? "    call $%s wrt ..plt" : "    call $%s",
                                  extern_symbol(word->name)));
    emit_line(builder, "    add rsp, 8");
    emit_line(builder, str_printf("    jmp %s_done", align_label));
    emit_line(builder, str_printf("%s:", align_label));
    emit_line(builder, "    xor eax, eax");
    emit_line(builder, str_printf("    mov al, %d", float_idx));
    emit_line(builder, str_printf(emit_library_mode ? "    call $%s wrt ..plt" : "    call $%s",
                                  extern_symbol(word->name)));
    emit_line(builder, str_printf("%s_done:", align_label));
    free(align_label);
    if (!ret_type || strcmp(ret_type, "void") == 0) {
        return;
    }
    if (is_float_type(ret_type)) {
        emit_line(builder, "    sub r12, 8");
        emit_line(builder, "    movq [r12], xmm0");
    } else {
        emit_push_from(builder, "rax");
    }
}

static void emit_ops(EmitContext *ctx, FunctionEmitter *builder, OpVec *body, StrVec *inline_stack);

/* A word the parser only saw used, never defined. */
static bool emit_word_undefined(Word *word) {
    return !word->definition && !word->asm_def && !word->is_extern && !word->macro_body && !word->macro_expansion
           && !word->ct_intrinsic;
}

static bool emit_line_is(const char *line, const char *text) {
    while (*line == ' ' || *line == '\t') line++;
    return strcmp(line, text) == 0;
}

static bool emit_line_starts(const char *line, const char *prefix) {
    while (*line == ' ' || *line == '\t') line++;
    return strncmp(line, prefix, strlen(prefix)) == 0;
}

static bool emit_parse_int(const char *text, int64_t *out) {
    while (*text == ' ') text++;
    char *end;
    errno = 0;
    long long v = strtoll(text, &end, 10);
    if (end == text || errno) return false;
    while (*end == ' ') end++;
    if (*end) return false;
    *out = v;
    return true;
}

/* When the last emitted instructions push a literal: removes them and gives
 * its value. */
static bool emit_pop_preceding_literal(FunctionEmitter *builder, int64_t *value) {
    StrVec *t = builder->text;
    size_t n = t->len;
    if (n >= 4 && emit_line_is(t->data[n - 1], "mov [r12], rax") && emit_line_is(t->data[n - 3], "sub r12, 8")
        && emit_line_starts(t->data[n - 4], "; push") && emit_line_starts(t->data[n - 2], "mov rax, ")) {
        const char *num = strstr(t->data[n - 2], "mov rax, ") + 9;
        if (!emit_parse_int(num, value)) return false;
        t->len -= 4;
        return true;
    }
    if (n < 3 || !emit_line_is(t->data[n - 2], "sub r12, 8") || !emit_line_starts(t->data[n - 1], "mov qword [r12],")
        || !emit_line_starts(t->data[n - 3], "; push")) return false;
    const char *num = strchr(t->data[n - 1], ',') + 1;
    if (!emit_parse_int(num, value)) return false;
    t->len -= 3;
    return true;
}

static int g_syscall_label_counter = 0;

/* `syscall` inline (as the Python compiler's intrinsic): with the count and
 * number as literals before it (`<argc> <nr>` or `<nr> <argc> ___linux_swap`),
 * just the registers it uses; else the count is read and clamped. */
static void emit_syscall_inline(FunctionEmitter *builder) {
    int64_t argc = -1, nr = 0;
    bool known = false;
    if (emit_pop_preceding_literal(builder, &nr)) {
        if (emit_pop_preceding_literal(builder, &argc) && argc >= 0 && argc <= 6) known = true;
        else {
            if (argc != -1) emit_push_literal(builder, argc);
            emit_push_literal(builder, nr);
        }
    }
    StrVec *t = builder->text;
    if (!known && t->len >= 4 && emit_line_is(t->data[t->len - 4], "mov rax, [r12]")
        && emit_line_is(t->data[t->len - 3], "mov rbx, [r12 + 8]") && emit_line_is(t->data[t->len - 2], "mov [r12], rbx")
        && emit_line_is(t->data[t->len - 1], "mov [r12 + 8], rax")) {
        t->len -= 4;
        int64_t a2 = 0, n2 = 0;
        bool got_a = emit_pop_preceding_literal(builder, &a2);
        bool got_n = got_a && emit_pop_preceding_literal(builder, &n2);
        if (got_a && got_n && a2 >= 0 && a2 <= 6) {
            argc = a2;
            nr = n2;
            known = true;
        } else {
            if (got_n) emit_push_literal(builder, n2);
            if (got_a) emit_push_literal(builder, a2);
            emit_line(builder, "    mov rax, [r12]");
            emit_line(builder, "    mov rbx, [r12 + 8]");
            emit_line(builder, "    mov [r12], rbx");
            emit_line(builder, "    mov [r12 + 8], rax");
        }
    }
    static const char *const regs[] = {"r9", "r8", "r10", "rdx", "rsi", "rdi"};
    if (known) {
        emit_push_literal(builder, nr);
        emit_pop_to(builder, "rax");
        for (int k = 0; k < 6; k++) {
            if (argc >= 6 - k) emit_pop_to(builder, regs[k]);
        }
        emit_line(builder, "    syscall");
        emit_push_from(builder, "rax");
        return;
    }
    int id = g_syscall_label_counter++;
    emit_pop_to(builder, "rax");
    emit_pop_to(builder, "rcx");
    emit_line(builder, "    ; clamp arg count to [0, 6]");
    emit_line(builder, "    cmp rcx, 0");
    emit_line(builder, str_printf("    jge syscall_%d_count_nonneg", id));
    emit_line(builder, "    xor rcx, rcx");
    emit_line(builder, str_printf("syscall_%d_count_nonneg:", id));
    emit_line(builder, "    cmp rcx, 6");
    emit_line(builder, str_printf("    jle syscall_%d_count_clamped", id));
    emit_line(builder, "    mov rcx, 6");
    emit_line(builder, str_printf("syscall_%d_count_clamped:", id));
    for (int k = 0; k < 6; k++) {
        emit_line(builder, str_printf("    cmp rcx, %d", 6 - k));
        emit_line(builder, str_printf("    jl syscall_%d_skip_%s", id, regs[k]));
        emit_pop_to(builder, regs[k]);
        emit_line(builder, str_printf("syscall_%d_skip_%s:", id, regs[k]));
    }
    emit_line(builder, "    syscall");
    emit_push_from(builder, "rax");
}

static void emit_word_call(EmitContext *ctx, FunctionEmitter *builder, const char *name, StrVec *inline_stack) {
    Word *word = dictionary_lookup(ctx->dictionary, name);
    if (word && emit_word_undefined(word)) word = NULL;
    while (!word) {
        char *message = str_printf("[error] unknown word '%s' during emission\n", name);
        bool resumed = recovery_retry_inline(g_recovery_vm, message);
        free(message);
        if (!resumed) exit(1);
        word = dictionary_lookup(ctx->dictionary, name);
        if (word && emit_word_undefined(word)) word = NULL;
        if (word) {
            recovery_inline_succeeded(g_recovery_vm);
            /* Defined by the handler: emitted too (its form comes later). */
            if (ctx->reach) {
                StrVec work;
                VEC_INIT(&work);
                VEC_PUSH(&work, str_dup(name));
                emit_reach_walk(ctx->dictionary, ctx->reach, &work);
                VEC_FREE(&work);
            }
        }
    }
    if (g_cli_diagnostics && !word->is_extern
        && (word->compile_only || (word->ct_intrinsic && !word->definition && !word->asm_def && !word->intrinsic
                                   && !word->macro_body && !word->macro_expansion))) {
        fprintf(stderr, "[error] word '%s' is compile-time only and cannot be used at runtime\n", word->name);
        exit(1);
    }
    if (word->inline_def && word->definition) {
        if (inline_stack_has(inline_stack, word->name)) {
            fprintf(stderr, "[error] recursive inline word '%s'\n", word->name);
            exit(1);
        }
        VEC_PUSH(inline_stack, word->name);
        emit_ops(ctx, builder, &word->definition->body, inline_stack);
        inline_stack->len--;
        return;
    }
    if (word->is_extern && !word->extern_arg_types) {
        emit_extern_call(ctx, builder, word);
        return;
    }
    if (g_cli_diagnostics && word->asm_def && word->asm_def == g_builtin_syscall_def && !word->definition) {
        emit_syscall_inline(builder);
        return;
    }
    if (word->asm_def && !word->definition && (word->inline_def || (emit_auto_inline && asm_auto_inline_ok(word->asm_def)))) {
        emit_asm_inline(ctx, builder, word->asm_def);
        return;
    }
    if (word->asm_def) {
        emit_line(builder, str_printf("    call %s", emit_word_label(ctx, word->name)));
        return;
    }
    if (word->is_extern && word->extern_arg_types) {
        emit_extern_call(ctx, builder, word);
        return;
    }
    emit_line(builder, str_printf("    call %s", emit_word_label(ctx, word->name)));
}

static void emit_op(EmitContext *ctx, FunctionEmitter *builder, Op *op, StrVec *inline_stack) {
    if (op->loc) g_emit_loc = op->loc;
    if (op->kind == OP_MATCH_SELECT || op->kind == OP_MATCH_LEAVE) {
        fprintf(stderr, "[error] match and $name bindings are compile-time only and cannot be compiled into "
                        "runtime code; mark the word compile-only\n");
        exit(1);
    }
    if (op->kind == OP_SYNTAX || op->kind == OP_BINDING) {
        fprintf(stderr, "[error] a quotation is a compile-time value and cannot be compiled into runtime code; "
                        "mark the word compile-only\n");
        exit(1);
    }
    if (op->kind == OP_OTHER) {
        fprintf(stderr, "[error] [emission-op-unsupported] unsupported operation '%s'\n", ((OtherOp *)op->data.ptr)->name);
        exit(1);
    }
    switch (op->kind) {
        case OP_OTHER: break;
        case OP_LITERAL: {
            if (op->lit_kind == LIT_INT) {
                emit_push_literal(builder, op->data.i64);
            } else if (op->lit_kind == LIT_FLOAT) {
                union { double f; uint64_t u; } conv;
                conv.f = op->data.f64;
                emit_push_literal_u64(builder, conv.u);
            } else if (op->lit_kind == LIT_STRING) {
                const char *label = emit_string_literal(ctx, op->data.str);
                emit_push_label(builder, label);
                emit_push_literal(builder, (int64_t)strlen(op->data.str));
            }
            break;
        }
        case OP_WORD:
            emit_word_call(ctx, builder, op->data.word, inline_stack);
            break;
        case OP_WORD_PTR: {
            Word *target = dictionary_lookup(ctx->dictionary, op->data.word);
            if (!target) {
                fprintf(stderr, "[error] unknown word '%s' referenced by pointer\n", op->data.word);
                exit(1);
            }
            if (target->is_extern) {
                emit_extern(ctx, target->name);
                emit_push_label(builder, target->name);
            } else {
                emit_push_label(builder, emit_word_label(ctx, target->name));
            }
            break;
        }
        case OP_BRANCH_ZERO:
            emit_pop_to(builder, "rax");
            emit_line(builder, "    cmp rax, 0");
            emit_line(builder, str_printf("    je %s", op->data.label));
            break;
        case OP_JUMP:
            emit_line(builder, str_printf("    jmp %s", op->data.label));
            break;
        case OP_LABEL:
            emit_line(builder, str_printf("%s:", op->data.label));
            break;
        case OP_FOR_BEGIN:
            emit_pop_to(builder, "rax");
            emit_line(builder, "    cmp rax, 0");
            emit_line(builder, str_printf("    jle %s", op->data.loop.end));
            emit_line(builder, "    sub r13, 8");
            emit_line(builder, "    mov [r13], rax");
            emit_line(builder, str_printf("%s:", op->data.loop.loop));
            break;
        case OP_FOR_DROP:
            emit_line(builder, "    add r13, 8");
            break;
        case OP_BSS_LIST: {
            BssList *bss = (BssList *)op->data.ptr;
            char *label = str_printf("bss_list_%d", ctx->unique_id++);
            VEC_PUSH(&ctx->emission->bss, str_printf("%s: resq %lld", label, (long long)bss->size + 1));
            emit_line(builder, str_printf("    lea rax, [rel %s]", label));
            emit_line(builder, str_printf("    mov rcx, %lld", (long long)bss->size));
            emit_line(builder, "    mov [rax], rcx");
            for (size_t k = 0; k < bss->value_count; k++) {
                emit_line(builder, str_printf("    mov rcx, %lld", (long long)bss->values[k]));
                emit_line(builder, str_printf("    mov [rax + %zu], rcx", 8 * (k + 1)));
            }
            emit_line(builder, "    sub r12, 8");
            emit_line(builder, "    mov [r12], rax");
            free(label);
            break;
        }
        case OP_FOR_END:
            emit_line(builder, "    mov rax, [r13]");
            emit_line(builder, "    dec rax");
            emit_line(builder, "    mov [r13], rax");
            emit_line(builder, "    cmp rax, 0");
            emit_line(builder, str_printf("    jg %s", op->data.loop.loop));
            emit_line(builder, "    add r13, 8");
            emit_line(builder, str_printf("%s:", op->data.loop.end));
            break;
        case OP_LIST_BEGIN:
            emit_line(builder, "    mov rax, [rel list_capture_sp]");
            emit_line(builder, "    mov [rax], r12");
            emit_line(builder, "    add rax, 8");
            emit_line(builder, "    mov [rel list_capture_sp], rax");
            break;
        case OP_LIST_END:
            char *list_done = str_printf(".list_copy_done_%d", ctx->unique_id++);
            char *list_loop = str_printf(".list_copy_loop_%d", ctx->unique_id++);
            emit_line(builder, "    mov rax, [rel list_capture_sp]");
            emit_line(builder, "    sub rax, 8");
            emit_line(builder, "    mov [rel list_capture_sp], rax");
            emit_line(builder, "    mov rbx, [rax]");
            emit_line(builder, "    mov rcx, rbx");
            emit_line(builder, "    sub rcx, r12");
            emit_line(builder, "    shr rcx, 3");
            emit_line(builder, "    mov r15, rcx");
            emit_line(builder, "    mov rdi, 0");
            emit_line(builder, "    mov rsi, rcx");
            emit_line(builder, "    add rsi, 1");
            emit_line(builder, "    shl rsi, 3");
            emit_line(builder, "    mov rdx, 3");
            emit_line(builder, "    mov r10, 34");
            emit_line(builder, "    mov r8, -1");
            emit_line(builder, "    mov r9, 0");
            emit_line(builder, "    mov rax, 9");
            emit_line(builder, "    syscall");
            emit_line(builder, "    mov [rax], r15");
            emit_line(builder, "    mov rcx, r15");
            emit_line(builder, "    cmp rcx, 0");
            emit_line(builder, str_printf("    je %s", list_done));
            emit_line(builder, "    lea rsi, [r12 + rcx*8 - 8]");
            emit_line(builder, "    lea rdi, [rax + 8]");
            emit_line(builder, str_printf("%s:", list_loop));
            emit_line(builder, "    mov rdx, [rsi]");
            emit_line(builder, "    mov [rdi], rdx");
            emit_line(builder, "    sub rsi, 8");
            emit_line(builder, "    add rdi, 8");
            emit_line(builder, "    dec rcx");
            emit_line(builder, str_printf("    jnz %s", list_loop));
            emit_line(builder, str_printf("%s:", list_done));
            emit_line(builder, "    mov r12, rbx");
            emit_line(builder, "    sub r12, 8");
            emit_line(builder, "    mov [r12], rax");
            free(list_done);
            free(list_loop);
            break;
        case OP_RET:
            if (g_rstack_fail_label) {
                emit_line(builder, "    cmp r13, [rsp]");
                emit_line(builder, str_printf("    jne %s", g_rstack_fail_label));
                emit_line(builder, "    lea rsp, [rsp + 8]");
            }
            emit_line(builder, "    ret");
            break;
    }
}

static void emit_ops(EmitContext *ctx, FunctionEmitter *builder, OpVec *body, StrVec *inline_stack) {
    for (size_t i = 0; i < body->len; i++) {
        Op *op = &body->data[i];
        if (op->kind == OP_LITERAL && op->lit_kind == LIT_INT && i + 1 < body->len
            && body->data[i + 1].kind == OP_WORD) {
            Word *next = dictionary_lookup(ctx->dictionary, body->data[i + 1].data.word);
            if (next && next->is_extern && next->extern_variadic) {
                ctx->pending_va = op->data.i64;      /* the count, not an argument */
                continue;
            }
        }
        emit_op(ctx, builder, op, inline_stack);
    }
}

static void emit_definition(EmitContext *ctx, Definition *def) {
    g_emit_word = def->name;
    g_emit_loc = NULL;
    FunctionEmitter builder;
    emitter_init(&builder, &ctx->emission->text, ctx->debug);
    const char *label = emit_word_label(ctx, def->name);
    if (strcmp(def->name, "main") == 0) {
        emit_line(&builder, str_printf("global %s", label));
    }
    emit_line(&builder, str_printf("%s:", label));
    StrVec inline_stack;
    VEC_INIT(&inline_stack);
    /* --check-rstack (as the Python compiler): the word saves r13 and checks
     * it at each return; one using `jmp` may leave for good or loop within
     * itself, which cannot be told apart, so it is not checked. */
    bool checked = emit_rstack_check;
    for (size_t i = 0; checked && i < def->body.len; i++) {
        Op *op = &def->body.data[i];
        if (op->kind == OP_WORD && op->data.word && strcmp(op->data.word, "jmp") == 0) checked = false;
    }
    if (checked) {
        char *fail = str_printf("%s__rstack_fail", label);
        g_rstack_fail_label = fail;
        emit_line(&builder, "    push r13");
        emit_ops(ctx, &builder, &def->body, &inline_stack);
        Op ret = {0};
        ret.kind = OP_RET;
        emit_op(ctx, &builder, &ret, &inline_stack);
        g_rstack_fail_label = NULL;
        emit_line(&builder, str_printf("%s:", fail));
        emit_line(&builder, "    call __l2_rstack_fail");
        char *bytes = str_dup("");
        for (const unsigned char *c = (const unsigned char *)def->name; *c; c++) {
            char *more = str_printf("%s%d,", bytes, *c);
            free(bytes);
            bytes = more;
        }
        emit_line(&builder, str_printf("    db %s10", bytes));
        ctx->rstack_fail_used = true;
        return;
    }
    /* A call in tail position (last, or before a `ret`) of a word that would
     * be called becomes a jump (with the optimizations). */
    OpVec body = def->body;
    if (emit_auto_inline && !emit_rstack_check && body.len) {
        size_t last = body.len - 1;
        size_t at = body.data[last].kind == OP_RET && last > 0 ? last - 1 : last;
        Op *op = &body.data[at];
        Word *word = op->kind == OP_WORD && op->data.word ? dictionary_lookup(ctx->dictionary, op->data.word) : NULL;
        if (word && !emit_word_undefined(word) && !word->is_extern && !word->compile_only && !word->inline_def
            && !(g_cli_diagnostics && word->asm_def == g_builtin_syscall_def)
            && (word->definition || (word->asm_def && !asm_auto_inline_ok(word->asm_def)))) {
            OpVec head = body;
            head.len = at;
            emit_ops(ctx, &builder, &head, &inline_stack);
            if (ctx->reach && !strmap_has(ctx->reach, word->name)) {
                StrVec work;
                VEC_INIT(&work);
                VEC_PUSH(&work, str_dup(word->name));
                emit_reach_walk(ctx->dictionary, ctx->reach, &work);
                VEC_FREE(&work);
            }
            emit_line(&builder, str_printf("    jmp %s", emit_word_label(ctx, word->name)));
            emit_line(&builder, "    ret");
            return;
        }
    }
    emit_ops(ctx, &builder, &body, &inline_stack);
    emit_line(&builder, "    ret");
}

/* Whether an :asm word is small enough to inline at its call sites (as the
 * Python compiler): up to 8 instructions besides `ret`, no labels (they
 * would repeat), nothing using rsp (its call frame). */
static bool asm_auto_inline_ok(AsmDefinition *def) {
    if (!def || !def->body) return false;
    int count = 0;
    const char *p = def->body;
    while (*p) {
        const char *eol = strchr(p, '\n');
        size_t n = eol ? (size_t)(eol - p) : strlen(p);
        size_t a = 0, b = n;
        while (a < b && isspace((unsigned char)p[a])) a++;
        while (b > a && isspace((unsigned char)p[b - 1])) b--;
        if (b > a && !(b - a == 3 && strncmp(p + a, "ret", 3) == 0)) {
            if (p[b - 1] == ':') return false;
            for (size_t k = a; k + 3 <= b; k++) {
                if (strncmp(p + k, "rsp", 3) == 0) return false;
            }
            if (++count > 8) return false;
        }
        p = eol ? eol + 1 : p + n;
    }
    return true;
}

/* An asm line with `call NAME` of a word rewritten to call its label, or
 * NULL when it has none. */
static char *asm_rewrite_call(EmitContext *ctx, const char *line) {
    const char *trim = line;
    while (*trim && isspace((unsigned char)*trim)) trim++;
    if (strncmp(trim, "call", 4) != 0 || (trim[4] != ' ' && trim[4] != '\t')) return NULL;
    const char *t = trim + 4;
    while (*t == ' ' || *t == '\t') t++;
    size_t tl = 0;
    while (t[tl] && !isspace((unsigned char)t[tl]) && t[tl] != ';') tl++;
    if (!tl) return NULL;
    char *target = ct_strndup(t, tl);
    Word *callee = dictionary_lookup(ctx->dictionary, target);
    char *rewritten = NULL;
    if (callee && (callee->definition || callee->asm_def) && !callee->is_extern) {
        rewritten = str_printf("%.*scall %s%s", (int)(trim - line), line, emit_word_label(ctx, target), t + tl);
    }
    free(target);
    return rewritten;
}

/* An :asm body at a call site: its lines but `ret`. */
static void emit_asm_inline(EmitContext *ctx, FunctionEmitter *builder, AsmDefinition *def) {
    const char *p = def->body;
    while (*p) {
        const char *eol = strchr(p, '\n');
        size_t n = eol ? (size_t)(eol - p) : strlen(p);
        char *line = ct_strndup(p, n);
        p = eol ? eol + 1 : p + n;
        const char *a = line;
        while (*a && isspace((unsigned char)*a)) a++;
        size_t al = strlen(a);
        while (al && isspace((unsigned char)a[al - 1])) al--;
        if (!al || (al == 3 && strncmp(a, "ret", 3) == 0)) {
            free(line);
            continue;
        }
        char *rewritten = asm_rewrite_call(ctx, line);
        emit_line(builder, rewritten ? rewritten : line);
        if (rewritten) free(line);
    }
}

static void emit_asm_definition(EmitContext *ctx, AsmDefinition *def) {
    if (!def || !def->body) {
        return;
    }
    VEC_PUSH(&ctx->emission->text, str_printf("%s:", emit_word_label(ctx, def->name)));
    const char *cursor = def->body;
    while (*cursor) {
        const char *line_end = strchr(cursor, '\n');
        size_t len = line_end ? (size_t)(line_end - cursor) : strlen(cursor);
        char *line = (char *)xmalloc(len + 1);
        memcpy(line, cursor, len);
        line[len] = '\0';
        if (len > 0) {
            char *trim = line;
            while (*trim && isspace((unsigned char)*trim)) {
                trim++;
            }
            /* `call NAME` of a word calls its label (as the Python compiler
             * rewrites it); other targets are left as written. */
            if (strncmp(trim, "call", 4) == 0 && (trim[4] == ' ' || trim[4] == '\t')) {
                char *t = trim + 4;
                while (*t == ' ' || *t == '\t') t++;
                size_t tl = 0;
                while (t[tl] && !isspace((unsigned char)t[tl]) && t[tl] != ';') tl++;
                char *target = ct_strndup(t, tl);
                Word *callee = tl ? dictionary_lookup(ctx->dictionary, target) : NULL;
                if (callee && (callee->definition || callee->asm_def) && !callee->is_extern) {
                    char *rewritten = str_printf("%.*scall %s%s", (int)(trim - line), line,
                                                 emit_word_label(ctx, target), t + tl);
                    free(line);
                    line = rewritten;
                    trim = line;
                    while (*trim && isspace((unsigned char)*trim)) trim++;
                }
                free(target);
            }
            size_t trim_len = strlen(trim);
            if (trim_len > 0 && trim[trim_len - 1] == ':') {
                VEC_PUSH(&ctx->emission->text, str_dup(trim));
                free(line);
            } else {
                VEC_PUSH(&ctx->emission->text, line);
            }
        } else {
            free(line);
        }
        if (!line_end) {
            break;
        }
        cursor = line_end + 1;
    }
    VEC_PUSH(&ctx->emission->text, str_dup("    ret"));
}

/* `own_start`: the program defines its own _start (then the runtime's is
 * left out, as in the Python compiler). */
static void emit_default_prelude(Emission *emission, bool own_start) {
    VEC_PUSH(&emission->text, str_dup("%define DSTK_BYTES 65536"));
    VEC_PUSH(&emission->text, str_dup("%define RSTK_BYTES 65536"));
    VEC_PUSH(&emission->text, str_dup("%define PRINT_BUF_BYTES 4096"));
    VEC_PUSH(&emission->text, str_dup("global dstack_top"));
    VEC_PUSH(&emission->text, str_dup("global rstack_top"));
    VEC_PUSH(&emission->text, str_dup("global _start"));
    if (own_start) return;
    VEC_PUSH(&emission->text, str_dup("_start:"));
    VEC_PUSH(&emission->text, str_dup("    mov rbx, rsp"));
    VEC_PUSH(&emission->text, str_dup("    mov rax, [rbx]"));
    VEC_PUSH(&emission->text, str_dup("    mov [rel sys_argc], rax"));
    VEC_PUSH(&emission->text, str_dup("    lea rax, [rbx + 8]"));
    VEC_PUSH(&emission->text, str_dup("    mov [rel sys_argv], rax"));
    VEC_PUSH(&emission->text, str_dup("    lea r12, [rel dstack_top]"));
    VEC_PUSH(&emission->text, str_dup("    lea r13, [rel rstack_top]"));
    VEC_PUSH(&emission->text, str_dup("    lea rax, [rel list_capture_stack]"));
    VEC_PUSH(&emission->text, str_dup("    mov [rel list_capture_sp], rax"));
    VEC_PUSH(&emission->text, str_dup("    call w_main"));
    VEC_PUSH(&emission->text, str_dup("    mov rax, [r12]"));
    VEC_PUSH(&emission->text, str_dup("    mov rdi, rax"));
    VEC_PUSH(&emission->text, str_dup("    mov rax, 60"));
    VEC_PUSH(&emission->text, str_dup("    syscall"));
}

static void emit_libc_prelude(Emission *emission) {
    VEC_PUSH(&emission->text, str_dup("%define DSTK_BYTES 65536"));
    VEC_PUSH(&emission->text, str_dup("%define RSTK_BYTES 65536"));
    VEC_PUSH(&emission->text, str_dup("%define PRINT_BUF_BYTES 4096"));
    VEC_PUSH(&emission->text, str_dup("global dstack_top"));
    VEC_PUSH(&emission->text, str_dup("global rstack_top"));
    VEC_PUSH(&emission->text, str_dup("global main"));
    VEC_PUSH(&emission->text, str_dup("main:"));
    VEC_PUSH(&emission->text, str_dup("    mov [rel sys_argc], rdi"));
    VEC_PUSH(&emission->text, str_dup("    mov [rel sys_argv], rsi"));
    VEC_PUSH(&emission->text, str_dup("    lea r12, [rel dstack_top]"));
    VEC_PUSH(&emission->text, str_dup("    lea r13, [rel rstack_top]"));
    VEC_PUSH(&emission->text, str_dup("    lea rax, [rel list_capture_stack]"));
    VEC_PUSH(&emission->text, str_dup("    mov [rel list_capture_sp], rax"));
    VEC_PUSH(&emission->text, str_dup("    call w_main"));
    VEC_PUSH(&emission->text, str_dup("    mov rax, [r12]"));
    VEC_PUSH(&emission->text, str_dup("    ret"));
}

static void emit_default_bss(Emission *emission) {
    VEC_PUSH(&emission->bss, str_dup("align 16"));
    VEC_PUSH(&emission->bss, str_dup("dstack: resb DSTK_BYTES"));
    VEC_PUSH(&emission->bss, str_dup("dstack_top:"));
    VEC_PUSH(&emission->bss, str_dup("align 16"));
    VEC_PUSH(&emission->bss, str_dup("rstack: resb RSTK_BYTES"));
    VEC_PUSH(&emission->bss, str_dup("rstack_top:"));
    VEC_PUSH(&emission->bss, str_dup("align 16"));
    VEC_PUSH(&emission->bss, str_dup("print_buf: resb PRINT_BUF_BYTES"));
    VEC_PUSH(&emission->bss, str_dup("print_buf_end:"));
    VEC_PUSH(&emission->bss, str_dup("align 16"));
    VEC_PUSH(&emission->bss, str_dup("persistent: resb 64"));
    VEC_PUSH(&emission->bss, str_dup("persistent_end:"));
    VEC_PUSH(&emission->bss, str_dup("align 16"));
    VEC_PUSH(&emission->bss, str_dup("list_capture_sp: resq 1"));
    VEC_PUSH(&emission->bss, str_dup("list_capture_tmp: resq 1"));
    VEC_PUSH(&emission->bss, str_dup("list_capture_stack: resq 1024"));
}

/* The words a program uses, as the Python compiler emits them: those reached
 * from main (and a program's own _start, and preserved words) through the
 * words their bodies call or point to, and the names after `call` in asm
 * bodies.  NULL when there is no main (everything is emitted). */
static StrMap *emit_reachable_words(Parser *parser, Dictionary *dict) {
    if (!dictionary_lookup(dict, "main")) return NULL;
    StrMap *reach = (StrMap *)xmalloc(sizeof(StrMap));
    strmap_init(reach);
    StrVec work;
    VEC_INIT(&work);
    VEC_PUSH(&work, str_dup("main"));
    if (dictionary_lookup(dict, "_start")) VEC_PUSH(&work, str_dup("_start"));
    for (size_t i = 0; i < parser->module.forms.len; i++) {
        Form form = parser->module.forms.data[i];
        if (form.kind == FORM_DEF && ((Definition *)form.ptr)->preserve_def) {
            VEC_PUSH(&work, str_dup(((Definition *)form.ptr)->name));
        } else if (form.kind == FORM_ASM && ((AsmDefinition *)form.ptr)->preserve_def) {
            VEC_PUSH(&work, str_dup(((AsmDefinition *)form.ptr)->name));
        }
    }
    emit_reach_walk(dict, reach, &work);
    VEC_FREE(&work);
    return reach;
}

/* Adds the words reached from those in `work` to `reach`. */
static void emit_reach_walk(Dictionary *dict, StrMap *reach, StrVec *work_vec) {
    StrVec work = *work_vec;
    while (work.len) {
        char *name = work.data[--work.len];
        if (strmap_has(reach, name)) { free(name); continue; }
        strmap_set(reach, name, (void *)1);
        Word *word = dictionary_lookup(dict, name);
        free(name);
        if (!word) continue;
        if (word->definition) {
            OpVec *body = &word->definition->body;
            for (size_t k = 0; k < body->len; k++) {
                Op *op = &body->data[k];
                if ((op->kind == OP_WORD || op->kind == OP_WORD_PTR) && op->data.word) {
                    VEC_PUSH(&work, str_dup(op->data.word));
                }
            }
        }
        if (word->asm_def && word->asm_def->body) {
            for (const char *c = strstr(word->asm_def->body, "call"); c; c = strstr(c + 4, "call")) {
                if (c != word->asm_def->body && !isspace((unsigned char)c[-1])) continue;
                const char *q = c + 4;
                if (!isspace((unsigned char)*q)) continue;
                while (*q == ' ' || *q == '\t') q++;
                size_t len = 0;
                while (q[len] && !isspace((unsigned char)q[len]) && q[len] != ';' && q[len] != ']') len++;
                if (len) {
                    char *callee = ct_strndup(q, len);
                    VEC_PUSH(&work, callee);
                }
            }
        }
    }
    *work_vec = work;
}

/* ---- Stack effects and the stack check (as the Python compiler) ---------
 *
 * Every definition's data stack effect is followed without running it:
 * each path through a word with its depth (literals, the words it calls,
 * each with its own effect, `for` counts, branch conditions, list
 * literals); every path must leave the same depth, which must be what its
 * `[...] -> [...]` comment (or a declared effect) says, and a word may not
 * reach deeper than the inputs its comment lists.  An :asm word's effect is
 * read from its add/sub of r12 and its [r12 + N] operands, a compile-time
 * built-in's from the compile-time reference.  Problems are warnings
 * ("warning: stack effect: word 'NAME' ..."); call sites that underflow
 * are reported after the optimizations ("[stack-check] warning: ..."). */

/* The documented effects of the compile-time built-ins, in values (the CT
 * reference in docs.py; tools/test_c_stack_check.py keeps it in step). */
static const struct { const char *name; int in, out; } ct_effect_table[] = {
    {"CT", 0, 1},
    {"ct-control-add-close-op", 3, 1},
    {"ct-control-depth", 0, 1},
    {"ct-control-frame-new", 1, 1},
    {"ct-control-get", 2, 2},
    {"ct-control-get?", 2, 1},
    {"ct-control-peek", 0, 1},
    {"ct-control-pop", 0, 1},
    {"ct-control-push", 1, 0},
    {"ct-control-register-override", 1, 0},
    {"ct-control-set", 3, 1},
    {"ct-control-unregister-override", 1, 0},
    {"ct-definition-asm", 1, 2},
    {"ct-definition-asm-by-name", 1, 2},
    {"ct-definition-body", 1, 2},
    {"ct-definition-body-by-name", 1, 2},
    {"ct-definition-candidates", 1, 1},
    {"ct-definition-clone", 2, 2},
    {"ct-definition-clone-by-name", 2, 2},
    {"ct-definition-effect", 1, 3},
    {"ct-definition-exists?", 1, 1},
    {"ct-definition-get", 1, 2},
    {"ct-definition-get-by-name", 1, 2},
    {"ct-definition-list-names", 0, 1},
    {"ct-definition-list-names-prefix", 1, 1},
    {"ct-definition-predeclare-all", 0, 0},
    {"ct-definition-prefer-l2", 1, 1},
    {"ct-definition-prefer-l2-by-name", 1, 1},
    {"ct-definition-register-source", 1, 1},
    {"ct-definition-rename", 2, 1},
    {"ct-definition-rename-by-name", 2, 1},
    {"ct-definition-set-asm", 2, 1},
    {"ct-definition-set-asm-by-name", 2, 1},
    {"ct-definition-set-body", 2, 1},
    {"ct-definition-set-body-by-name", 2, 1},
    {"ct-definition-set-effect", 3, 1},
    {"ct-definition-set-flags", 2, 1},
    {"ct-definition-set-flags-by-name", 2, 1},
    {"ct-definition-set-priority", 2, 1},
    {"ct-definition-set-priority-by-name", 2, 1},
    {"ct-definition-source", 1, 2},
    {"ct-definition-source-by-name", 1, 2},
    {"ct-definition-unregister", 1, 1},
    {"ct-definition-unregister-by-name", 1, 1},
    {"ct-diagnostic-list", 0, 1},
    {"ct-diagnostic-note", 1, 0},
    {"ct-diagnostic-warning", 1, 0},
    {"ct-event-emit", 2, 1},
    {"ct-event-emit-object", 1, 1},
    {"ct-event-enabled?", 0, 1},
    {"ct-event-set-enabled", 1, 1},
    {"ct-event-stream-enabled?", 0, 1},
    {"ct-event-stream-set-enabled", 1, 1},
    {"ct-event-subscribe", 3, 1},
    {"ct-event-unsubscribe", 1, 1},
    {"ct-expansion-get-depth-limit", 0, 1},
    {"ct-expansion-set-depth-limit", 1, 0},
    {"ct-label-new", 1, 1},
    {"ct-lang-activate", 1, 1},
    {"ct-lang-active?", 1, 1},
    {"ct-lang-add-grammar-rewrite-named", 4, 1},
    {"ct-lang-add-reader-rewrite-named", 4, 1},
    {"ct-lang-add-token-hook", 2, 1},
    {"ct-lang-create", 1, 1},
    {"ct-lang-deactivate", 1, 1},
    {"ct-lang-exists?", 1, 1},
    {"ct-lang-get-meta", 1, 2},
    {"ct-lang-get-resource-priority", 2, 2},
    {"ct-lang-list", 0, 1},
    {"ct-lang-list-active", 0, 1},
    {"ct-lang-register-macro", 2, 1},
    {"ct-lang-register-word", 2, 1},
    {"ct-lang-remove", 1, 1},
    {"ct-lang-remove-token-hook", 1, 1},
    {"ct-lang-set-meta", 2, 1},
    {"ct-lang-set-resource-priority", 3, 1},
    {"ct-lang-set-token-hook-enabled", 2, 1},
    {"ct-lang-set-token-hook-priority", 2, 1},
    {"ct-lang-status", 1, 2},
    {"ct-lang-unregister-resource", 2, 1},
    {"ct-macro-context", 0, 1},
    {"ct-macro-get", 1, 2},
    {"ct-macro-get-by-name", 1, 2},
    {"ct-macro-set", 2, 1},
    {"ct-macro-set-by-name", 2, 1},
    {"ct-op-emit", 2, 0},
    {"ct-output-append-bss", 1, 0},
    {"ct-output-append-data", 1, 0},
    {"ct-output-append-text-preamble", 1, 0},
    {"ct-output-clear-bss", 0, 0},
    {"ct-output-clear-data", 0, 0},
    {"ct-output-clear-text-preamble", 0, 0},
    {"ct-output-set-bss", 1, 0},
    {"ct-output-set-data", 1, 0},
    {"ct-output-set-text-preamble", 1, 0},
    {"ct-parser-checkpoint", 0, 1},
    {"ct-parser-clear-token-hook", 0, 0},
    {"ct-parser-collect-balanced", 2, 2},
    {"ct-parser-collect-until", 1, 2},
    {"ct-parser-consume", 0, 1},
    {"ct-parser-current", 0, 1},
    {"ct-parser-eof?", 0, 1},
    {"ct-parser-expected", 1, 2},
    {"ct-parser-get-pos", 0, 1},
    {"ct-parser-inject", 1, 0},
    {"ct-parser-last-line", 0, 1},
    {"ct-parser-peek", 1, 1},
    {"ct-parser-register-block-opener", 1, 0},
    {"ct-parser-remaining", 0, 1},
    {"ct-parser-restore", 1, 1},
    {"ct-parser-session-begin", 0, 1},
    {"ct-parser-session-commit", 1, 1},
    {"ct-parser-session-rollback", 1, 1},
    {"ct-parser-set-pos", 1, 1},
    {"ct-parser-set-token-hook", 1, 0},
    {"ct-parser-slice", 2, 1},
    {"ct-parser-tail", 0, 1},
    {"ct-parser-unregister-block-opener", 1, 0},
    {"ct-recovery-get-restore-point", 1, 1},
    {"ct-recovery-get-retry-limit", 0, 1},
    {"ct-recovery-jump", 1, 0},
    {"ct-recovery-list-restore-points", 0, 1},
    {"ct-recovery-resume", 0, 1},
    {"ct-recovery-set-retry-limit", 1, 1},
    {"ct-rewrite-add-grammar", 2, 1},
    {"ct-rewrite-add-grammar-named", 3, 1},
    {"ct-rewrite-add-reader", 2, 1},
    {"ct-rewrite-add-reader-named", 3, 1},
    {"ct-rewrite-clear-grammar", 0, 1},
    {"ct-rewrite-clear-loop-reports", 0, 1},
    {"ct-rewrite-clear-reader", 0, 1},
    {"ct-rewrite-dry-run", 3, 2},
    {"ct-rewrite-get-loop-reports", 0, 1},
    {"ct-rewrite-get-max-steps", 0, 1},
    {"ct-rewrite-list-active-pipelines", 1, 1},
    {"ct-rewrite-list-grammar", 0, 1},
    {"ct-rewrite-list-reader", 0, 1},
    {"ct-rewrite-loop-detection?", 0, 1},
    {"ct-rewrite-remove", 1, 1},
    {"ct-rewrite-rule-get-enabled", 1, 2},
    {"ct-rewrite-rule-get-guard", 1, 2},
    {"ct-rewrite-rule-get-pipeline", 1, 2},
    {"ct-rewrite-rule-get-priority", 1, 2},
    {"ct-rewrite-rule-set-enabled", 2, 1},
    {"ct-rewrite-rule-set-guard", 2, 1},
    {"ct-rewrite-rule-set-pipeline", 2, 1},
    {"ct-rewrite-rule-set-priority", 2, 1},
    {"ct-rewrite-run-on-list", 2, 2},
    {"ct-rewrite-scope-pop", 0, 1},
    {"ct-rewrite-scope-push", 0, 1},
    {"ct-rewrite-set-loop-detection", 1, 0},
    {"ct-rewrite-set-max-steps", 1, 0},
    {"ct-rewrite-set-pipeline-active", 3, 0},
    {"ct-rng-int", 1, 1},
    {"ct-rng-range", 2, 1},
    {"ct-rng-seed", 1, 0},
    {"ct-tokenizer-get-config", 0, 1},
    {"ct-tokenizer-run", 2, 1},
    {"ct-tokenizer-set-config", 1, 0},
    {"diagnostic-category", 1, 1},
    {"diagnostic-code", 1, 1},
    {"diagnostic-message", 1, 1},
    {"diagnostic-new", 7, 1},
    {"diagnostic-phase", 1, 1},
    {"diagnostic-primary", 1, 1},
    {"diagnostic-related", 1, 1},
    {"diagnostic-severity", 1, 1},
    {"emit", 1, 0},
    {"eval", 1, 0},
    {"event-name", 1, 1},
    {"event-new", 1, 1},
    {"event-payload", 1, 1},
    {"event-payload-get", 2, 2},
    {"event-payload-set", 3, 1},
    {"event-timestamp", 1, 2},
    {"expansion-frame-call-site", 1, 1},
    {"expansion-frame-definition-origin", 1, 1},
    {"expansion-frame-kind", 1, 1},
    {"expansion-frame-name", 1, 1},
    {"gensym", 1, 1},
    {"i", 0, 1},
    {"identifier?", 1, 1},
    {"int>string", 1, 1},
    {"lexeme", 1, 1},
    {"list-append", 2, 1},
    {"list-clear", 1, 1},
    {"list-clone", 1, 1},
    {"list-contains?", 2, 1},
    {"list-deep-clone", 1, 1},
    {"list-empty?", 1, 1},
    {"list-extend", 2, 1},
    {"list-find", 2, 2},
    {"list-get", 2, 1},
    {"list-insert", 3, 1},
    {"list-last", 1, 1},
    {"list-length", 1, 1},
    {"list-new", 0, 1},
    {"list-peek-front", 1, 1},
    {"list-pop", 1, 3},
    {"list-pop-front", 1, 3},
    {"list-push-front", 2, 1},
    {"list-remove", 2, 2},
    {"list-reverse", 1, 1},
    {"list-set", 3, 1},
    {"list-slice", 3, 1},
    {"list>syntax", 1, 1},
    {"map-clear", 1, 1},
    {"map-clone", 1, 1},
    {"map-delete", 2, 2},
    {"map-empty?", 1, 1},
    {"map-get", 2, 2},
    {"map-has?", 2, 1},
    {"map-keys", 1, 1},
    {"map-length", 1, 1},
    {"map-merge", 2, 1},
    {"map-new", 0, 1},
    {"map-set", 3, 1},
    {"map-values", 1, 1},
    {"nil", 0, 1},
    {"nil?", 1, 1},
    {"repr", 1, 1},
    {"source-cursor-eof?", 1, 1},
    {"source-cursor-new", 2, 1},
    {"source-cursor-peek", 1, 1},
    {"source-cursor-pos", 1, 1},
    {"source-cursor-read", 1, 2},
    {"source-cursor-set-pos", 2, 1},
    {"source-cursor-slice", 3, 1},
    {"source-cursor-span", 3, 1},
    {"source-origin-end", 1, 1},
    {"source-origin-end-column", 1, 1},
    {"source-origin-end-line", 1, 1},
    {"source-origin-path", 1, 1},
    {"source-origin-start", 1, 1},
    {"source-origin-start-column", 1, 1},
    {"source-origin-start-line", 1, 1},
    {"static-assert", 1, 0},
    {"string-append", 2, 1},
    {"string-contains?", 2, 1},
    {"string-ends-with?", 2, 1},
    {"string-equal?", 2, 1},
    {"string-join", 2, 1},
    {"string-length", 1, 1},
    {"string-lower", 1, 1},
    {"string-replace", 3, 1},
    {"string-split", 2, 1},
    {"string-starts-with?", 2, 1},
    {"string-strip", 1, 1},
    {"string-upper", 1, 1},
    {"string-utf8-length", 1, 1},
    {"syntax-concat", 2, 1},
    {"syntax-get", 2, 1},
    {"syntax-length", 1, 1},
    {"syntax-slice", 3, 1},
    {"syntax>list", 1, 1},
    {"token-column", 1, 1},
    {"token-expansion-chain", 1, 1},
    {"token-from-origin", 2, 1},
    {"token-lexeme", 1, 1},
    {"token-line", 1, 1},
    {"token-origin", 1, 1},
    {"token-slice", 3, 1},
    {"token-with-lexeme", 2, 1},
    {"token?", 1, 1},
    {"try-string>int", 1, 2},
};

static bool ct_effect_lookup(const char *name, int *in, int *out) {
    size_t lo = 0, hi = ARRAY_LEN(ct_effect_table);
    while (lo < hi) {
        size_t mid = (lo + hi) / 2;
        int c = strcmp(ct_effect_table[mid].name, name);
        if (c == 0) {
            *in = ct_effect_table[mid].in;
            *out = ct_effect_table[mid].out;
            return true;
        }
        if (c < 0) lo = mid + 1; else hi = mid;
    }
    return false;
}

/* The stack built-ins' effects, for compile-time call sites and runtime
 * call sites. */
static const struct { const char *name; int in, out; } builtin_stack_effects[] = {
    {"dup", 1, 2}, {"drop", 1, 0}, {"swap", 2, 2}, {"over", 2, 3}, {"rot", 3, 3}, {"nip", 2, 1},
    {"tuck", 2, 3}, {"+", 2, 1}, {"-", 2, 1}, {"*", 2, 1}, {"/", 2, 1}, {"mod", 2, 1}, {"=", 2, 1},
    {"!=", 2, 1}, {"<", 2, 1}, {">", 2, 1}, {"<=", 2, 1}, {">=", 2, 1}, {"and", 2, 1}, {"or", 2, 1},
    {"xor", 2, 1}, {"not", 1, 1}, {"shl", 2, 1}, {"shr", 2, 1}, {"neg", 1, 1}, {"@", 1, 1}, {"!", 2, 0},
    {"@8", 1, 1}, {"!8", 2, 0}, {"@16", 1, 1}, {"!16", 2, 0}, {"@32", 1, 1}, {"!32", 2, 0},
};

static bool builtin_effect_lookup(const char *name, int *in, int *out) {
    for (size_t i = 0; i < ARRAY_LEN(builtin_stack_effects); i++) {
        if (strcmp(builtin_stack_effects[i].name, name) == 0) {
            *in = builtin_stack_effects[i].in;
            *out = builtin_stack_effects[i].out;
            return true;
        }
    }
    return false;
}

/* Words after which a path does not go on. */
static bool fx_no_return_word(const char *name) {
    static const char *const words[] = {"exit", "ct-parser-error", "ct-parser-error-at", "ct-diagnostic-raise",
                                        "ct-recovery-jump", "ct-diagnostic-error", "ct-diagnostic-error-at",
                                        "die", "abort", NULL};
    for (size_t i = 0; words[i]; i++) {
        if (strcmp(words[i], name) == 0) return true;
    }
    return false;
}

/* Items on one side of `[...]`: those separated by ',' or '|' other than
 * `*`; -1 (varying) when the side has `...`. */
static int fx_count_side(const char *s, size_t n) {
    for (size_t i = 0; i + 2 < n; i++) {
        if (s[i] == '.' && s[i + 1] == '.' && s[i + 2] == '.') return -1;
    }
    int count = 0;
    size_t start = 0;
    for (size_t i = 0; i <= n; i++) {
        if (i == n || s[i] == ',' || s[i] == '|') {
            size_t a = start, b = i;
            while (a < b && isspace((unsigned char)s[a])) a++;
            while (b > a && isspace((unsigned char)s[b - 1])) b--;
            if (b > a && !(b - a == 1 && s[a] == '*')) count++;
            start = i + 1;
        }
    }
    return count;
}

/* `[ins] -> [outs]` in a line's comment (after its first '#'). */
static bool fx_parse_comment_line(const char *line, size_t n, StackEffect *fx) {
    const char *hash = memchr(line, '#', n);
    if (!hash) return false;
    const char *end = line + n;
    for (const char *p = hash + 1; p < end; p++) {
        if (*p != '[') continue;
        const char *close = memchr(p + 1, ']', (size_t)(end - p - 1));
        if (!close) return false;
        const char *q = close + 1;
        while (q < end && isspace((unsigned char)*q)) q++;
        if (end - q < 2 || q[0] != '-' || q[1] != '>') continue;
        q += 2;
        while (q < end && isspace((unsigned char)*q)) q++;
        if (q >= end || *q != '[') continue;
        const char *close2 = memchr(q + 1, ']', (size_t)(end - q - 1));
        if (!close2) continue;
        int in = fx_count_side(p + 1, (size_t)(close - p - 1));
        int out = fx_count_side(q + 1, (size_t)(close2 - q - 1));
        fx->comment = true;
        fx->has_in = in >= 0;
        fx->has_out = out >= 0;
        fx->in = in < 0 ? 0 : in;
        fx->out = out < 0 ? 0 : out;
        return true;
    }
    return false;
}

/* A line of definition modifiers (`inline`, `priority 5`, ...), which may
 * sit between a comment and its definition. */
static bool fx_modifier_line(const char *s, size_t n) {
    size_t i = 0;
    int items = 0;
    while (i < n && isspace((unsigned char)s[i])) i++;
    while (i < n) {
        static const char *const words[] = {"inline", "preserve", "runtime", NULL};
        bool matched = false;
        for (size_t w = 0; words[w] && !matched; w++) {
            size_t wl = strlen(words[w]);
            if (n - i >= wl && strncmp(s + i, words[w], wl) == 0) {
                i += wl;
                matched = true;
            }
        }
        if (!matched && n - i >= 8 && strncmp(s + i, "priority", 8) == 0) {
            size_t j = i + 8;
            if (j >= n || !isspace((unsigned char)s[j])) return false;
            while (j < n && isspace((unsigned char)s[j])) j++;
            if (j < n && s[j] == '-') j++;
            if (j >= n || !isdigit((unsigned char)s[j])) return false;
            while (j < n && isdigit((unsigned char)s[j])) j++;
            i = j;
            matched = true;
        }
        if (!matched) return false;
        items++;
        while (i < n && isspace((unsigned char)s[i])) i++;
    }
    return items > 0;
}

/* The `[...] -> [...]` comment of the definition that `token` (`word`,
 * `:asm`) starts, written on its line or in the comment block just above
 * it.  Only a definition written in its source has one. */
static void fx_read_comment(const Token *token, const char *name, StackEffect *fx) {
    const char *src = token->src;
    if (!src || !token->lexeme || token->start < 0 || token->end < token->start) return;
    size_t tl = (size_t)(token->end - token->start);
    if (tl != strlen(token->lexeme) || strncmp(src + token->start, token->lexeme, tl) != 0) return;
    const char *after = src + token->end;
    size_t skipped = 0;
    while (*after && isspace((unsigned char)*after) && skipped < 512) after++, skipped++;
    if (strncmp(after, name, strlen(name)) != 0) return;
    const char *line_start = src + token->start;
    while (line_start > src && line_start[-1] != '\n') line_start--;
    const char *line_end = src + token->start;
    while (*line_end && *line_end != '\n') line_end++;
    if (fx_parse_comment_line(line_start, (size_t)(line_end - line_start), fx)) return;
    const char *cursor = line_start;
    int checked = 1;
    while (cursor > src && checked < 40) {
        const char *prev_end = cursor - 1;
        const char *prev_start = prev_end;
        while (prev_start > src && prev_start[-1] != '\n') prev_start--;
        size_t len = (size_t)(prev_end - prev_start);
        const char *t = prev_start;
        while (t < prev_end && isspace((unsigned char)*t)) t++;
        if (t >= prev_end || *t != '#') {
            if (checked == 1 && fx_modifier_line(prev_start, len)) {
                checked++;
                cursor = prev_start;
                continue;
            }
            break;
        }
        if (fx_parse_comment_line(prev_start, len, fx)) return;
        checked++;
        cursor = prev_start;
    }
}

/* (net cells pushed, cells below the entry top read or written) of an asm
 * body that only moves r12 by constants on its one path; needs is -1 when
 * an address is not a constant offset of r12.  False when it sets r12
 * another way or branches around its stack moves. */
static bool fx_asm_effect(const char *body, int *net, int *needs) {
    int cells = 0;
    int need = 0;
    bool need_known = true, jumps = false, moves = false;
    const char *p = body ? body : "";
    while (*p) {
        const char *eol = strchr(p, '\n');
        size_t n = eol ? (size_t)(eol - p) : strlen(p);
        char code[512];
        size_t cn = 0;
        for (size_t i = 0; i < n && p[i] != ';' && cn + 1 < sizeof code; i++) {
            code[cn++] = (char)tolower((unsigned char)p[i]);
        }
        code[cn] = 0;
        p = eol ? eol + 1 : p + n;
        const char *s = code;
        while (*s && isspace((unsigned char)*s)) s++;
        const char *m = s;
        while (*s && isalnum((unsigned char)*s)) s++;
        size_t ml = (size_t)(s - m);
        bool ws_after = *s && isspace((unsigned char)*s);
        if (ml >= 2 && m[0] == 'j' && ws_after) {
            bool letters = true;
            for (size_t i = 0; i < ml; i++) letters = letters && isalpha((unsigned char)m[i]);
            if (letters) jumps = true;
        }
        const char *a = s;
        while (*a && isspace((unsigned char)*a)) a++;
        bool r12_first = ws_after && strncmp(a, "r12", 3) == 0 && !(isalnum((unsigned char)a[3]) || a[3] == '_');
        /* add/sub r12, N  and  lea r12, [r12 +- N] */
        if (r12_first && ml == 3 && (strncmp(m, "add", 3) == 0 || strncmp(m, "sub", 3) == 0 || strncmp(m, "lea", 3) == 0)) {
            const char *q = a + 3;
            while (*q && isspace((unsigned char)*q)) q++;
            if (*q == ',') {
                q++;
                while (*q && isspace((unsigned char)*q)) q++;
                bool pops = false;
                bool ok = false;
                long amount = 0;
                if (m[0] != 'l' && isdigit((unsigned char)*q)) {
                    char *e;
                    amount = strtol(q, &e, 10);
                    while (*e && isspace((unsigned char)*e)) e++;
                    ok = *e == 0;
                    pops = m[0] == 'a';
                } else if (m[0] == 'l' && *q == '[') {
                    q++;
                    while (*q && isspace((unsigned char)*q)) q++;
                    if (strncmp(q, "r12", 3) == 0) {
                        q += 3;
                        while (*q && isspace((unsigned char)*q)) q++;
                        if (*q == '+' || *q == '-') {
                            pops = *q == '+';
                            q++;
                            while (*q && isspace((unsigned char)*q)) q++;
                            if (isdigit((unsigned char)*q)) {
                                char *e;
                                amount = strtol(q, &e, 10);
                                while (*e && isspace((unsigned char)*e)) e++;
                                if (*e == ']') {
                                    e++;
                                    while (*e && isspace((unsigned char)*e)) e++;
                                    ok = *e == 0;
                                }
                            }
                        }
                    }
                }
                if (ok) {
                    if (amount % 8) return false;
                    cells += pops ? -(int)(amount / 8) : (int)(amount / 8);
                    moves = true;
                    continue;
                }
            }
        }
        if (r12_first) {
            static const char *const setters[] = {"mov", "lea", "xchg", "pop", "add", "sub", "inc", "dec",
                                                  "and", "or", "xor", NULL};
            bool sets = ml >= 4 && strncmp(m, "cmov", 4) == 0;
            for (size_t i = 0; setters[i] && !sets; i++) {
                sets = strlen(setters[i]) == ml && strncmp(m, setters[i], ml) == 0;
            }
            if (sets) return false;
        }
        if (need_known) {
            for (const char *b = strchr(code, '['); b; b = strchr(b + 1, '[')) {
                const char *close = strchr(b, ']');
                if (!close) break;
                bool uses = false;
                for (const char *r = b; r + 3 <= close; r++) {
                    if (strncmp(r, "r12", 3) == 0 && (r == b || !(isalnum((unsigned char)r[-1]) || r[-1] == '_'))
                        && !(isalnum((unsigned char)r[3]) || r[3] == '_')) {
                        uses = true;
                    }
                }
                if (!uses) continue;
                const char *q = b + 1;
                while (isspace((unsigned char)*q)) q++;
                long offset = 0;
                bool plain = strncmp(q, "r12", 3) == 0;
                if (plain) {
                    q += 3;
                    while (isspace((unsigned char)*q)) q++;
                    if (*q == '+' || *q == '-') {
                        int sign = *q == '-' ? -1 : 1;
                        q++;
                        while (isspace((unsigned char)*q)) q++;
                        if (!isdigit((unsigned char)*q)) {
                            plain = false;
                        } else {
                            char *e;
                            offset = sign * strtol(q, &e, 10);
                            q = e;
                            while (isspace((unsigned char)*q)) q++;
                        }
                    }
                    plain = plain && q == close;
                }
                if (!plain || offset % 8) {
                    need_known = false;
                    break;
                }
                int k = (int)(offset / 8) + 1 - cells;
                if (k > need) need = k;
                b = close;
            }
        }
    }
    if (jumps && moves) return false;
    *net = cells;
    *needs = need_known ? need : -1;
    return true;
}

typedef enum { FX_NONE, FX_EFFECT, FX_NORET } FxKind;
typedef struct {
    FxKind kind;
    int net;
    int needs;   /* -1: not known */
} Fx;

typedef struct {
    bool is_asm;
    Definition *def;
    AsmDefinition *asm_def;
} FxDef;

static StackEffect *fxdef_effect(FxDef d) { return d.is_asm ? &d.asm_def->fx : &d.def->fx; }
static const char *fxdef_name(FxDef d) { return d.is_asm ? d.asm_def->name : d.def->name; }
static bool fxdef_ct(FxDef d) {
    return d.is_asm ? (d.asm_def->compile_only || d.asm_def->immediate) : (d.def->compile_only || d.def->immediate);
}

typedef struct {
    Dictionary *dict;
    StrMap by_name;     /* name -> FxDef* */
    StrMap effects;     /* name -> Fx* */
    StrMap busy;        /* name -> non-NULL while followed */
    StrMap inexact;     /* effects taken from a comment or a callee's */
    StrMap problems;    /* name -> note */
    bool *tainted;
    size_t tainted_len, tainted_cap;
} FxCtx;

static bool fx_declared(StackEffect *fx, int *net) {
    if (!fx->has_in || !fx->has_out) return false;
    *net = fx->out - fx->in;
    return true;
}

static Fx fx_declared_effect(StackEffect *fx) {
    Fx r = {FX_NONE, 0, -1};
    int net;
    if (fx_declared(fx, &net)) {
        r.kind = FX_EFFECT;
        r.net = net;
        r.needs = fx->in;
    }
    return r;
}

static bool fx_varying(StackEffect *fx) {
    int net;
    return fx->comment && !fx_declared(fx, &net);
}

static void fx_problem(FxCtx *c, const char *name, char *note) {
    char *old = (char *)strmap_get(&c->problems, name);
    free(old);
    strmap_set(&c->problems, name, note);
}

static void fx_compare(FxCtx *c, FxDef d, int net, int needs) {
    StackEffect *fx = fxdef_effect(d);
    int expected;
    if (!fx_declared(fx, &expected)) return;
    const char *how = fx->exact ? "declares" : "has the comment";
    if (expected != net) {
        fx_problem(c, fxdef_name(d), str_printf("%s [%d in] -> [%d out] (net %+d) but its net effect is %+d", how,
                                                fx->in, fx->out, expected, net));
    } else if (needs >= 0 && needs > fx->in) {
        fx_problem(c, fxdef_name(d), str_printf("%s [%d in] but reads %d cells below its entry (it uses values its "
                                                "caller did not pass)", how, fx->in, needs));
    }
}

static Fx fx_effect_of(FxCtx *c, const char *name);

typedef struct FxList {
    int depth;
    struct FxList *next;
} FxList;

typedef struct {
    size_t pc;
    int depth;
    FxList *lists;
} FxWork;
VEC_DECL(FxWorkVec, FxWork);

static const char *fx_where(OpVec *body, size_t pc, char *buf, size_t n) {
    if (pc >= body->len) return "its end";
    SourceLocation *loc = body->data[pc].loc;
    if (loc) snprintf(buf, n, "line %d", loc->line);
    else snprintf(buf, n, "op %zu", pc);
    return buf;
}

static size_t fx_label_index(StrMap *labels, const char *label) {
    void *v = label ? strmap_get(labels, label) : NULL;
    return v ? (size_t)(intptr_t)v : 0;   /* index + 1; 0: none */
}

/* Follows each path through a definition (see above). */
static Fx fx_follow(FxCtx *c, FxDef d) {
    Fx none = {FX_NONE, 0, -1};
    Definition *def = d.def;
    OpVec *body = &def->body;
    size_t n = body->len;
    StackEffect *fx = &def->fx;
    bool ct_values = def->compile_only || def->immediate;
    StrMap labels, loop_begin, loop_end;
    strmap_init(&labels);
    strmap_init(&loop_begin);
    strmap_init(&loop_end);
    for (size_t i = 0; i < n; i++) {
        Op *op = &body->data[i];
        if (op->kind == OP_LABEL && op->data.label) strmap_set(&labels, op->data.label, (void *)(intptr_t)(i + 1));
        if (op->kind == OP_FOR_BEGIN && op->data.loop.loop)
            strmap_set(&loop_begin, op->data.loop.loop, (void *)(intptr_t)(i + 1));
        if (op->kind == OP_FOR_END && op->data.loop.loop)
            strmap_set(&loop_end, op->data.loop.loop, (void *)(intptr_t)(i + 1));
    }
    bool *heads = (bool *)calloc(n + 2, sizeof(bool));
    bool *seen = (bool *)calloc(n + 1, sizeof(bool));
    int *seen_depth = (int *)calloc(n + 1, sizeof(int));
    for (size_t i = 0; i < n; i++) {
        Op *op = &body->data[i];
        if (op->kind == OP_FOR_BEGIN) heads[i + 1] = true;
        if (op->kind == OP_JUMP || op->kind == OP_BRANCH_ZERO) {
            size_t t = fx_label_index(&labels, op->data.label);
            if (t && t - 1 <= i) heads[t - 1] = true;
        }
    }
    int exit_depth[64];
    size_t exit_pc[64];
    size_t exits = 0;
    int needs = 0;
    bool needs_known = true;
    char *note = NULL;
    FxWorkVec work;
    VEC_INIT(&work);
    VEC_DECL(FxListVec, FxList *);
    FxListVec nodes;
    VEC_INIT(&nodes);
    FxWork first = {0, 0, NULL};
    VEC_PUSH(&work, first);
    Fx result = none;
    bool gave_up = false;
#define FX_REACH(callee_needs, at)                                         \
    do {                                                                   \
        if (needs_known) {                                                 \
            if ((callee_needs) < 0) needs_known = false;                   \
            else if ((callee_needs) - (at) > needs) needs = (callee_needs) - (at); \
        }                                                                  \
    } while (0)
#define FX_EXIT(dep, at)                                                   \
    do {                                                                   \
        bool have = false;                                                 \
        for (size_t e_ = 0; e_ < exits; e_++) have = have || exit_depth[e_] == (dep); \
        if (!have && exits < 64) { exit_depth[exits] = (dep); exit_pc[exits] = (at); exits++; } \
    } while (0)
    while (work.len && !gave_up) {
        FxWork w = work.data[--work.len];
        size_t pc = w.pc;
        int depth = w.depth;
        FxList *lists = w.lists;
        for (;;) {
            if (pc >= n) {
                FX_EXIT(depth, pc);
                break;
            }
            if (seen[pc]) {
                if (seen_depth[pc] != depth) {
                    if (heads[pc] || fx_varying(fx)) {
                        gave_up = true;    /* the depth depends on the data */
                        break;
                    }
                    if (!note) {
                        char where[64];
                        note = str_printf("leaves the stack %+d on one path and %+d on another where they meet (%s)",
                                          seen_depth[pc], depth, fx_where(body, pc, where, sizeof where));
                    }
                }
                break;
            }
            seen[pc] = true;
            seen_depth[pc] = depth;
            Op *op = &body->data[pc];
            bool stop = false;
            switch (op->kind) {
                case OP_LITERAL:
                    depth += (op->lit_kind == LIT_STRING && !ct_values) ? 2 : 1;
                    pc++;
                    break;
                case OP_WORD_PTR: case OP_BSS_LIST: case OP_SYNTAX: case OP_BINDING:
                    depth++;
                    pc++;
                    break;
                case OP_LIST_BEGIN: {
                    FxList *node = (FxList *)xmalloc(sizeof(FxList));
                    node->depth = depth;
                    node->next = lists;
                    VEC_PUSH(&nodes, node);
                    lists = node;
                    pc++;
                    break;
                }
                case OP_LIST_END:
                    if (lists) {
                        depth = lists->depth + 1;
                        lists = lists->next;
                    }
                    pc++;
                    break;
                case OP_WORD: {
                    const char *name = op->data.word ? op->data.word : "";
                    if (strcmp(name, "jmp") == 0) { gave_up = true; stop = true; break; }
                    if (fx_no_return_word(name)) { stop = true; break; }
                    if (strncmp(name, "__wl_", 5) == 0) {
                        depth++;
                    } else if (strncmp(name, "__with_", 7) == 0) {
                        /* frames: the cells are stored by `!` */
                    } else if (strcmp(name, "syscall") == 0) {
                        /* `<args> <nr> <argc> ___linux_swap syscall` or `<args> <argc> <nr> syscall` */
                        bool known = false;
                        int64_t argc = 0;
                        Op *b1 = pc >= 1 ? &body->data[pc - 1] : NULL;
                        Op *b2 = pc >= 2 ? &body->data[pc - 2] : NULL;
                        if (pc >= 3 && b1->kind == OP_WORD && b1->data.word && strcmp(b1->data.word, "___linux_swap") == 0
                            && b2->kind == OP_LITERAL && b2->lit_kind == LIT_INT) {
                            argc = b2->data.i64;
                            known = true;
                        } else if (pc >= 2 && b1->kind == OP_LITERAL && b2->kind == OP_LITERAL && b2->lit_kind == LIT_INT) {
                            argc = b2->data.i64;
                            known = true;
                        }
                        if (!known) { gave_up = true; stop = true; break; }
                        FX_REACH((int)argc + 2, depth);
                        depth -= (int)argc + 1;
                    } else {
                        Fx e = fx_effect_of(c, name);
                        if (e.kind == FX_NONE) { gave_up = true; stop = true; break; }
                        if (strmap_get(&c->inexact, name) || strmap_get(&c->busy, name)) {
                            c->tainted[c->tainted_len - 1] = true;
                        }
                        if (e.kind == FX_NORET) { stop = true; break; }
                        FX_REACH(e.needs, depth);
                        depth += e.net;
                    }
                    pc++;
                    break;
                }
                case OP_BRANCH_ZERO: {
                    FX_REACH(1, depth);
                    depth--;
                    size_t t = fx_label_index(&labels, op->data.label);
                    Op *before = pc ? &body->data[pc - 1] : NULL;
                    bool constant = before && before->kind == OP_LITERAL && before->lit_kind == LIT_INT;
                    if (constant && before->data.i64 != 0) {
                        pc++;            /* never taken (`while 1 do`) */
                    } else if (constant) {
                        if (!t) { gave_up = true; stop = true; break; }
                        pc = t - 1;
                    } else {
                        if (t) {
                            FxWork next = {t - 1, depth, lists};
                            VEC_PUSH(&work, next);
                        }
                        pc++;
                    }
                    break;
                }
                case OP_FOR_BEGIN: {
                    FX_REACH(1, depth);
                    depth--;
                    size_t end = fx_label_index(&loop_end, op->data.loop.loop);
                    if (end) {
                        FxWork next = {end, depth, lists};
                        VEC_PUSH(&work, next);
                    }
                    pc++;
                    break;
                }
                case OP_FOR_END: {
                    size_t begin = fx_label_index(&loop_begin, op->data.loop.loop);
                    if (begin) {
                        FxWork next = {begin, depth, lists};
                        VEC_PUSH(&work, next);
                    }
                    pc++;
                    break;
                }
                case OP_JUMP: {
                    size_t t = fx_label_index(&labels, op->data.label);
                    if (!t) { gave_up = true; stop = true; break; }
                    pc = t - 1;
                    break;
                }
                case OP_RET:
                    FX_EXIT(depth, pc);
                    stop = true;
                    break;
                case OP_MATCH_SELECT: case OP_MATCH_LEAVE:
                    gave_up = true;
                    stop = true;
                    break;
                default:
                    pc++;
                    break;
            }
            if (stop) break;
        }
    }
#undef FX_REACH
#undef FX_EXIT
    if (!gave_up) {
        if (!note && exits > 1 && !fx_varying(fx)) {
            /* sorted by depth */
            for (size_t i = 1; i < exits; i++) {
                for (size_t j = i; j > 0 && exit_depth[j - 1] > exit_depth[j]; j--) {
                    int td = exit_depth[j]; exit_depth[j] = exit_depth[j - 1]; exit_depth[j - 1] = td;
                    size_t tp = exit_pc[j]; exit_pc[j] = exit_pc[j - 1]; exit_pc[j - 1] = tp;
                }
            }
            note = str_dup("returns with different stack effects: ");
            for (size_t i = 0; i < exits; i++) {
                char where[64];
                char *more = str_printf("%s%s%+d (at %s)", note, i ? ", " : "", exit_depth[i],
                                        fx_where(body, exit_pc[i], where, sizeof where));
                free(note);
                note = more;
            }
        }
        if (note) {
            fx_problem(c, def->name, note);
            note = NULL;
        } else if (!exits) {
            result.kind = FX_NORET;
        } else if (exits == 1) {
            fx_compare(c, d, exit_depth[0], needs_known ? needs : -1);
            result.kind = FX_EFFECT;
            result.net = exit_depth[0];
            result.needs = needs_known ? needs : -1;
        }
    }
    free(note);
    for (size_t i = 0; i < nodes.len; i++) free(nodes.data[i]);
    VEC_FREE(&nodes);
    VEC_FREE(&work);
    free(heads);
    free(seen);
    free(seen_depth);
    strmap_free(&labels);
    strmap_free(&loop_begin);
    strmap_free(&loop_end);
    return result;
}

static Fx fx_cache(FxCtx *c, const char *name, Fx e) {
    Fx *slot = (Fx *)xmalloc(sizeof(Fx));
    *slot = e;
    strmap_set(&c->effects, name, slot);
    return e;
}

static Fx fx_effect_of(FxCtx *c, const char *name) {
    Fx none = {FX_NONE, 0, -1};
    Fx *cached = (Fx *)strmap_get(&c->effects, name);
    if (cached) return *cached;
    FxDef *found = (FxDef *)strmap_get(&c->by_name, name);
    FxDef d;
    Word *word = dictionary_lookup(c->dict, name);
    if (found) {
        d = *found;
    } else {
        if (!word) return none;
        if (word->is_extern) {
            int in = word->extern_arg_types ? word->extern_arg_count : word->extern_inputs;
            int out = word->extern_arg_types ? (word->extern_ret_type && strcmp(word->extern_ret_type, "void") ? 1 : 0)
                                             : word->extern_outputs;
            Fx e = {FX_EFFECT, out - in, in};
            return e;
        }
        if (word->definition) {
            d.is_asm = false; d.def = word->definition; d.asm_def = NULL;
        } else if (word->asm_def) {
            d.is_asm = true; d.def = NULL; d.asm_def = word->asm_def;
        } else {
            if (fx_no_return_word(name)) {
                Fx r = {FX_NORET, 0, -1};
                return r;
            }
            int in, out;
            if (!ct_effect_lookup(name, &in, &out)) return none;
            strmap_set(&c->inexact, name, (void *)1);
            Fx e = {FX_EFFECT, out - in, in};
            return e;
        }
    }
    StackEffect *fx = fxdef_effect(d);
    if (strmap_get(&c->busy, name)) return fx_declared_effect(fx);   /* recursion: trust the comment */
    if (d.is_asm) {
        /* One whose comment says its effect varies (`call`: the called
         * word's) is not read from its own instructions. */
        int net, needs;
        if (!fx_varying(fx) && fx_asm_effect(d.asm_def->body, &net, &needs)) {
            fx_compare(c, d, net, needs);
            Fx e = {FX_EFFECT, net, needs};
            return fx_cache(c, name, e);
        }
        strmap_set(&c->inexact, name, (void *)1);
        return fx_cache(c, name, fx_declared_effect(fx));
    }
    strmap_set(&c->busy, name, (void *)1);
    if (c->tainted_len == c->tainted_cap) {
        c->tainted_cap = c->tainted_cap ? c->tainted_cap * 2 : 16;
        c->tainted = (bool *)realloc(c->tainted, c->tainted_cap * sizeof(bool));
    }
    c->tainted[c->tainted_len++] = fxdef_ct(d);
    Fx e = fx_follow(c, d);
    strmap_set(&c->busy, name, NULL);
    if (c->tainted[--c->tainted_len] || e.kind == FX_NONE) strmap_set(&c->inexact, name, (void *)1);
    return fx_cache(c, name, e.kind != FX_NONE ? e : fx_declared_effect(fx));
}

static int fx_strcmp(const void *a, const void *b) {
    return strcmp(*(const char *const *)a, *(const char *const *)b);
}

/* The selected definitions of the module, in order. */
static void fx_selected(Parser *parser, Dictionary *dict, FxDef **out, size_t *count) {
    size_t cap = parser->module.forms.len + 1;
    FxDef *defs = (FxDef *)xmalloc(sizeof(FxDef) * cap);
    size_t n = 0;
    for (size_t i = 0; i < parser->module.forms.len; i++) {
        Form form = parser->module.forms.data[i];
        if (form.kind == FORM_DEF) {
            Definition *def = (Definition *)form.ptr;
            Word *word = dictionary_lookup(dict, def->name);
            if (word && word->definition == def) {
                FxDef d = {false, def, NULL};
                defs[n++] = d;
            }
        } else if (form.kind == FORM_ASM) {
            AsmDefinition *def = (AsmDefinition *)form.ptr;
            Word *word = dictionary_lookup(dict, def->name);
            /* A `with` frame's hidden words are not definitions of the
             * program (the analysis knows their effects). */
            if (word && word->asm_def == def && word->with_op == WITH_NONE) {
                FxDef d = {true, NULL, def};
                defs[n++] = d;
            }
        }
    }
    *out = defs;
    *count = n;
}

/* Runs the data stack analysis: prints its problems, and fills `exact`
 * (name -> Fx*) with the effects that follow from the words' code alone. */
static void fx_analyse(Parser *parser, Dictionary *dict, FxDef *defs, size_t count, StrMap *exact) {
    FxCtx c;
    memset(&c, 0, sizeof c);
    c.dict = dict;
    strmap_init(&c.by_name);
    strmap_init(&c.effects);
    strmap_init(&c.busy);
    strmap_init(&c.inexact);
    strmap_init(&c.problems);
    (void)parser;
    for (size_t i = 0; i < count; i++) strmap_set(&c.by_name, fxdef_name(defs[i]), &defs[i]);
    for (size_t i = 0; i < count; i++) fx_effect_of(&c, fxdef_name(defs[i]));
    StrVec names;
    VEC_INIT(&names);
    for (size_t i = 0; i < c.problems.cap; i++) {
        if (c.problems.keys && c.problems.keys[i] && c.problems.values[i]) VEC_PUSH(&names, c.problems.keys[i]);
    }
    qsort(names.data, names.len, sizeof(char *), fx_strcmp);
    for (size_t i = 0; i < names.len; i++) {
        fprintf(stderr, "warning: stack effect: word '%s' %s\n", names.data[i],
                (char *)strmap_get(&c.problems, names.data[i]));
    }
    VEC_FREE(&names);
    for (size_t i = 0; i < c.effects.cap; i++) {
        if (!c.effects.keys || !c.effects.keys[i]) continue;
        Fx *e = (Fx *)c.effects.values[i];
        if (e && e->kind == FX_EFFECT && !strmap_get(&c.inexact, c.effects.keys[i])) {
            Fx *copy = (Fx *)xmalloc(sizeof(Fx));
            *copy = *e;
            strmap_set(exact, c.effects.keys[i], copy);
        }
    }
    free(c.tainted);
}

/* A word's declared effect (ct-definition-set-effect), in cells. */
static bool fx_word_declared(Word *word, int *in, int *out) {
    StackEffect *fx = word->definition ? &word->definition->fx : word->asm_def ? &word->asm_def->fx : NULL;
    if (!fx || !fx->exact || !fx->has_in || !fx->has_out) return false;
    *in = fx->in;
    *out = fx->out;
    return true;
}

/* A runtime word's comment effect (in cells). */
static bool fx_word_comment(Word *word, int *in, int *out) {
    StackEffect *fx = NULL;
    if (word->definition && !word->definition->compile_only && !word->definition->immediate) fx = &word->definition->fx;
    if (word->asm_def && !word->asm_def->compile_only && !word->asm_def->immediate) fx = &word->asm_def->fx;
    if (!fx || word->compile_only || word->immediate || !fx->has_in || !fx->has_out) return false;
    *in = fx->in;
    *out = fx->out;
    return true;
}

/* The cells a word whose effect follows from its code takes (those it
 * reads, at least those it removes) and leaves. */
static bool fx_inferred(Fx *inf, int *in, int *out) {
    if (!inf) return false;
    int reads = inf->needs < 0 ? 0 : inf->needs;
    *in = reads > -inf->net ? reads : -inf->net;
    *out = *in + inf->net;
    return true;
}

typedef struct {
    bool known;
    int depth;
} FxDepth;
VEC_DECL(FxDepthVec, FxDepth);

/* Underflowing calls in the runtime words (in cells: a string literal is
 * two), from main's empty stack or the inputs a comment lists, with each
 * callee's effect from the built-in table, a declared effect, the effect
 * read from its code, or its comment; and extern calls given too few
 * arguments.  A declared effect's outputs are checked at the end. */
static void fx_check_call_sites(Dictionary *dict, Definition **defs, size_t count, StrMap *inferred, bool check_stack) {
    StrVec extern_issues, stack_issues;
    VEC_INIT(&extern_issues);
    VEC_INIT(&stack_issues);
    for (size_t i = 0; i < count; i++) {
        Definition *def = defs[i];
        int known_entry = def->fx.has_in ? def->fx.in : strcmp(def->name, "main") == 0 ? 0 : -1;
        FxDepth depth = {true, known_entry >= 0 ? known_entry : 0};
        FxDepthVec lists;
        VEC_INIT(&lists);
        for (size_t k = 0; k < def->body.len; k++) {
            Op *op = &def->body.data[k];
            if (op->kind == OP_LIST_BEGIN) {
                VEC_PUSH(&lists, depth);
                continue;
            }
            if (op->kind == OP_LIST_END) {
                FxDepth outer = {false, 0};
                if (lists.len) outer = lists.data[--lists.len];
                if (!outer.known || !depth.known) depth.known = false;
                else depth.depth = outer.depth + 1;
                continue;
            }
            if (!depth.known) continue;
            switch (op->kind) {
                case OP_LITERAL:
                    depth.depth += op->lit_kind == LIT_STRING ? 2 : 1;
                    break;
                case OP_WORD_PTR: case OP_BSS_LIST: case OP_SYNTAX: case OP_BINDING:
                    depth.depth++;
                    break;
                case OP_MATCH_SELECT:
                case OP_BRANCH_ZERO: case OP_JUMP: case OP_LABEL: case OP_FOR_BEGIN: case OP_FOR_END:
                    depth.known = false;
                    break;
                case OP_WORD: {
                    const char *name = op->data.word;
                    Word *word = name ? dictionary_lookup(dict, name) : NULL;
                    if (!word) {
                        depth.known = false;
                        break;
                    }
                    int in, out;
                    Fx *inf = (Fx *)strmap_get(inferred, name);
                    if (word->is_extern && word->extern_arg_types) {
                        in = word->extern_arg_count;
                        out = word->extern_ret_type && strcmp(word->extern_ret_type, "void") ? 1 : 0;
                        if (known_entry >= 0 && depth.depth < in) {
                            VEC_PUSH(&extern_issues, str_printf("in '%s': extern '%s' expects %d argument%s, but only %d "
                                                                "value%s on the stack", def->name, name, in,
                                                                in != 1 ? "s" : "", depth.depth,
                                                                depth.depth != 1 ? "s" : ""));
                        }
                        depth.depth += out - in;
                    } else if (builtin_effect_lookup(name, &in, &out) || fx_word_declared(word, &in, &out)
                               || fx_inferred(inf, &in, &out) || fx_word_comment(word, &in, &out)) {
                        if (known_entry >= 0 && depth.depth < in) {
                            if (check_stack) {
                                VEC_PUSH(&stack_issues, str_printf("in '%s': '%s' needs %d value%s, but only %d on the "
                                                                   "stack", def->name, name, in, in != 1 ? "s" : "",
                                                                   depth.depth));
                            }
                            depth.known = false;
                        } else {
                            depth.depth += out - in;
                        }
                    } else {
                        depth.known = false;
                    }
                    break;
                }
                default:
                    break;
            }
        }
        VEC_FREE(&lists);
        if (check_stack && def->fx.exact && def->fx.has_out && depth.known && known_entry >= 0
            && depth.depth != def->fx.out) {
            VEC_PUSH(&stack_issues, str_printf("'%s' declares %d output%s but leaves %d", def->name, def->fx.out,
                                               def->fx.out != 1 ? "s" : "", depth.depth));
        }
    }
    for (size_t i = 0; i < extern_issues.len; i++) printf("[extern-type-check] warning: %s\n", extern_issues.data[i]);
    for (size_t i = 0; i < stack_issues.len; i++) printf("[stack-check] warning: %s\n", stack_issues.data[i]);
    fflush(stdout);
}

/* Underflowing calls in compile-time words, whose stack holds values (a
 * string is one): from the entry depth their comment gives, each call is
 * checked with the callee's effect in values (the stack built-ins, the
 * compile-time built-ins' reference, or another compile-time word's
 * comment).  A call with no such effect ends the tracking. */
static void fx_check_ct_call_sites(Dictionary *dict, FxDef *defs, size_t count) {
    for (size_t i = 0; i < count; i++) {
        if (defs[i].is_asm || !fxdef_ct(defs[i]) || !defs[i].def->fx.has_in) continue;
        Definition *def = defs[i].def;
        FxDepth depth = {true, def->fx.in};
        FxDepthVec lists;
        VEC_INIT(&lists);
        for (size_t k = 0; k < def->body.len && depth.known; k++) {
            Op *op = &def->body.data[k];
            switch (op->kind) {
                case OP_LIST_BEGIN:
                    VEC_PUSH(&lists, depth);
                    break;
                case OP_LIST_END: {
                    FxDepth outer = {false, 0};
                    if (lists.len) outer = lists.data[--lists.len];
                    depth.known = outer.known;
                    depth.depth = outer.depth + 1;
                    break;
                }
                case OP_LITERAL: case OP_WORD_PTR: case OP_BSS_LIST: case OP_SYNTAX: case OP_BINDING:
                    depth.depth++;
                    break;
                case OP_WORD: {
                    const char *name = op->data.word;
                    int in = 0, out = 0;
                    bool have = builtin_effect_lookup(name, &in, &out);
                    if (!have) {
                        Word *word = dictionary_lookup(dict, name);
                        if (word && word->definition && (word->compile_only || word->immediate)
                            && word->definition->fx.has_in && word->definition->fx.has_out) {
                            in = word->definition->fx.in;
                            out = word->definition->fx.out;
                            have = true;
                        } else if (word && !word->definition && !word->asm_def) {
                            have = ct_effect_lookup(name, &in, &out);
                        }
                    }
                    if (!have) {
                        depth.known = false;
                    } else if (depth.depth < in) {
                        printf("[stack-check] warning: in '%s': '%s' needs %d value%s, but only %d on the stack\n",
                               def->name, name, in, in != 1 ? "s" : "", depth.depth);
                        depth.known = false;
                    } else {
                        depth.depth += out - in;
                    }
                    break;
                }
                default:
                    depth.known = false;
                    break;
            }
        }
        VEC_FREE(&lists);
    }
    fflush(stdout);
}

/* ---- Optimizations (as the Python compiler's) ---------------------------
 * On the definitions a program reaches (all of a library's), before
 * emission: constant `for` loops of up to 8 rounds are unrolled; stack
 * shuffles that cancel or merge, and literal-word identities, are
 * rewritten (peephole); `lit ... word` folds into one literal when the word
 * is a stdlib :asm operation; small :asm words are inlined at their call
 * sites, and a call in tail position becomes a jump. */

static Op opt_word_op(const char *name, SourceLocation *loc) {
    Op op;
    memset(&op, 0, sizeof op);
    op.kind = OP_WORD;
    op.data.word = str_dup(name);
    op.loc = loc;
    return op;
}

static Op opt_int_op(int64_t value, SourceLocation *loc) {
    Op op;
    memset(&op, 0, sizeof op);
    op.kind = OP_LITERAL;
    op.lit_kind = LIT_INT;
    op.data.i64 = value;
    op.loc = loc;
    return op;
}

static bool opt_is_word(Op *op, const char *name) {
    return op->kind == OP_WORD && op->data.word && strcmp(op->data.word, name) == 0;
}

/* (pattern, replacement); "#N" in a replacement is the literal N. */
static const char *const peephole_rules[][5] = {
    {"dup", "drop", NULL, NULL, NULL}, {"swap", "swap", NULL, NULL, NULL}, {"over", "drop", NULL, NULL, NULL},
    {"dup", "nip", NULL, NULL, NULL}, {"2dup", "2drop", NULL, NULL, NULL}, {"2swap", "2swap", NULL, NULL, NULL},
    {"rot", "-rot", NULL, NULL, NULL}, {"-rot", "rot", NULL, NULL, NULL},
    {"drop", "drop", "=", "2drop", NULL}, {"over", "over", "=", "2dup", NULL},
    {"inc", "dec", NULL, NULL, NULL}, {"dec", "inc", NULL, NULL, NULL}, {"neg", "neg", NULL, NULL, NULL},
    {"bitnot", "bitnot", NULL, NULL, NULL}, {"bnot", "bnot", NULL, NULL, NULL}, {"abs", "abs", "=", "abs", NULL},
    {"swap", "drop", "=", "nip", NULL}, {"swap", "over", "=", "tuck", NULL}, {"swap", "nip", "=", "drop", NULL},
    {"nip", "drop", "=", "2drop", NULL}, {"tuck", "drop", "=", "swap", NULL},
    {"swap", "+", "=", "+", NULL}, {"swap", "*", "=", "*", NULL}, {"swap", "==", "=", "==", NULL},
    {"swap", "!=", "=", "!=", NULL}, {"swap", "band", "=", "band", NULL}, {"swap", "bor", "=", "bor", NULL},
    {"swap", "bxor", "=", "bxor", NULL}, {"swap", "and", "=", "and", NULL}, {"swap", "or", "=", "or", NULL},
    {"swap", "min", "=", "min", NULL}, {"swap", "max", "=", "max", NULL},
    {"dup", "bor", NULL, NULL, NULL}, {"dup", "band", NULL, NULL, NULL},
    {"dup", "bxor", "=", "drop", "#0"}, {"dup", "==", "=", "drop", "#1"}, {"dup", "-", "=", "drop", "#0"},
};

static void opt_push_repl(OpVec *out, const char *const *repl, SourceLocation *loc) {
    for (size_t r = 0; r < 2 && repl[r]; r++) {
        if (repl[r][0] == '#') VEC_PUSH(out, opt_int_op(strtoll(repl[r] + 1, NULL, 10), loc));
        else VEC_PUSH(out, opt_word_op(repl[r], loc));
    }
}

static void peephole_optimize(Definition *def) {
    OpVec nodes = def->body;
    if (!nodes.len) return;
    bool any_changed = true;
    while (any_changed) {
        any_changed = false;
        /* Pass 1: word patterns. */
        bool changed = true;
        while (changed) {
            changed = false;
            OpVec out;
            VEC_INIT(&out);
            for (size_t i = 0; i < nodes.len;) {
                Op *node = &nodes.data[i];
                if (node->kind == OP_WORD && i + 2 < nodes.len && opt_is_word(node, "rot")
                    && opt_is_word(&nodes.data[i + 1], "rot") && opt_is_word(&nodes.data[i + 2], "rot")) {
                    i += 3;
                    changed = true;
                    continue;
                }
                bool done = false;
                if (node->kind == OP_WORD && i + 1 < nodes.len && nodes.data[i + 1].kind == OP_WORD) {
                    for (size_t r = 0; r < ARRAY_LEN(peephole_rules); r++) {
                        if (opt_is_word(node, peephole_rules[r][0]) && opt_is_word(&nodes.data[i + 1], peephole_rules[r][1])) {
                            if (peephole_rules[r][2]) opt_push_repl(&out, &peephole_rules[r][3], node->loc);
                            i += 2;
                            changed = done = true;
                            break;
                        }
                    }
                }
                if (!done) {
                    VEC_PUSH(&out, *node);
                    i++;
                }
            }
            if (changed) any_changed = true;
            nodes = out;
        }
        /* Pass 2: literal and word identities. */
        changed = true;
        while (changed) {
            changed = false;
            OpVec out;
            VEC_INIT(&out);
            size_t n = nodes.len;
            for (size_t i = 0; i < n;) {
                Op *node = &nodes.data[i];
                if (node->kind == OP_WORD && i + 1 < n && nodes.data[i + 1].kind == OP_WORD) {
                    const char *wa = node->data.word, *wb = nodes.data[i + 1].data.word;
                    if ((strcmp(wa, "neg") == 0 && strcmp(wb, "neg") == 0)
                        || (strcmp(wa, "bitnot") == 0 && strcmp(wb, "bitnot") == 0)
                        || (strcmp(wa, "bnot") == 0 && strcmp(wb, "bnot") == 0)
                        || (strcmp(wa, "inc") == 0 && strcmp(wb, "dec") == 0)
                        || (strcmp(wa, "dec") == 0 && strcmp(wb, "inc") == 0)) {
                        i += 2;
                        changed = true;
                        continue;
                    }
                    if (strcmp(wa, "abs") == 0 && strcmp(wb, "abs") == 0) {
                        VEC_PUSH(&out, *node);
                        i += 2;
                        changed = true;
                        continue;
                    }
                }
                if (node->kind == OP_LITERAL && node->lit_kind != LIT_STRING && i + 1 < n) {
                    Op *b = &nodes.data[i + 1];
                    if (opt_is_word(b, "dup")) {
                        VEC_PUSH(&out, *node);
                        VEC_PUSH(&out, *node);
                        i += 2;
                        changed = true;
                        continue;
                    }
                    if (opt_is_word(b, "drop")) {
                        i += 2;
                        changed = true;
                        continue;
                    }
                    if (b->kind == OP_LITERAL && b->lit_kind != LIT_STRING && i + 2 < n) {
                        Op *c = &nodes.data[i + 2];
                        if (opt_is_word(c, "2drop")) {
                            i += 3;
                            changed = true;
                            continue;
                        }
                        if (opt_is_word(c, "swap")) {
                            VEC_PUSH(&out, *b);
                            VEC_PUSH(&out, *node);
                            i += 3;
                            changed = true;
                            continue;
                        }
                    }
                    if (node->lit_kind == LIT_INT && b->kind == OP_WORD) {
                        int64_t k = node->data.i64;
                        const char *w = b->data.word;
                        SourceLocation *loc = node->loc ? node->loc : b->loc;
                        int action = 0;   /* 1: remove; 2: drop + literal R; 3: one word W; 4: literal + shl */
                        int64_t r = 0;
                        const char *word = NULL;
                        if ((strcmp(w, "+") == 0 && k == 0) || (strcmp(w, "-") == 0 && k == 0)
                            || (strcmp(w, "*") == 0 && k == 1) || (strcmp(w, "/") == 0 && k == 1)) action = 1;
                        else if (strcmp(w, "*") == 0 && k == 0) { action = 2; r = 0; }
                        else if (strcmp(w, "*") == 0 && k == -1) { action = 3; word = "neg"; }
                        else if (strcmp(w, "*") == 0 && k > 1 && (k & (k - 1)) == 0) { action = 4; }
                        else if (strcmp(w, "band") == 0 && k == 0) { action = 2; r = 0; }
                        else if (strcmp(w, "band") == 0 && k == -1) action = 1;
                        else if (strcmp(w, "bor") == 0 && k == -1) { action = 2; r = -1; }
                        else if (strcmp(w, "bor") == 0 && k == 0) action = 1;
                        else if (strcmp(w, "bxor") == 0 && k == 0) action = 1;
                        else if (strcmp(w, "%") == 0 && k == 1) { action = 2; r = 0; }
                        else if (strcmp(w, "==") == 0 && k == 0) { action = 3; word = "not"; }
                        else if ((strcmp(w, "shl") == 0 || strcmp(w, "shr") == 0 || strcmp(w, "sar") == 0) && k == 0) action = 1;
                        else if (strcmp(w, "+") == 0 && k == 1) { action = 3; word = "inc"; }
                        else if (strcmp(w, "+") == 0 && k == -1) { action = 3; word = "dec"; }
                        else if (strcmp(w, "-") == 0 && k == 1) { action = 3; word = "dec"; }
                        else if (strcmp(w, "-") == 0 && k == -1) { action = 3; word = "inc"; }
                        if (action) {
                            if (action == 2) {
                                VEC_PUSH(&out, opt_word_op("drop", loc));
                                VEC_PUSH(&out, opt_int_op(r, loc));
                            } else if (action == 3) {
                                VEC_PUSH(&out, opt_word_op(word, loc));
                            } else if (action == 4) {
                                int bits = 0;
                                while ((INT64_C(1) << (bits + 1)) <= k && bits < 62) bits++;
                                VEC_PUSH(&out, opt_int_op(bits, loc));
                                VEC_PUSH(&out, opt_word_op("shl", loc));
                            }
                            i += 2;
                            changed = true;
                            continue;
                        }
                    }
                }
                VEC_PUSH(&out, *node);
                i++;
            }
            if (changed) any_changed = true;
            nodes = out;
        }
        /* Pass 3: code after an unconditional jump, up to a label (loop
         * delimiters are kept so for_begin/for_end stay paired). */
        OpVec out;
        VEC_INIT(&out);
        bool dead = false;
        for (size_t i = 0; i < nodes.len; i++) {
            Op *node = &nodes.data[i];
            if (dead) {
                if (node->kind == OP_LABEL || node->kind == OP_FOR_END || node->kind == OP_FOR_BEGIN) {
                    dead = false;
                    VEC_PUSH(&out, *node);
                } else {
                    any_changed = true;
                }
                continue;
            }
            VEC_PUSH(&out, *node);
            if (node->kind == OP_JUMP) dead = true;
        }
        nodes = out;
    }
    def->body = nodes;
}

/* The pure stdlib :asm operations, by normalized body (comments dropped,
 * spaces collapsed, blank lines dropped), with x86-64 semantics. */
typedef enum {
    FOLD_ADD, FOLD_SUB, FOLD_MUL, FOLD_DIV, FOLD_MOD, FOLD_EQ, FOLD_NE, FOLD_LT, FOLD_GT, FOLD_LE, FOLD_GE,
    FOLD_LAND, FOLD_LOR, FOLD_NOT, FOLD_NEG, FOLD_ABS, FOLD_XOR1, FOLD_BAND, FOLD_BOR, FOLD_BXOR, FOLD_BNOT,
    FOLD_SHL, FOLD_SHR, FOLD_SAR, FOLD_ROL, FOLD_ROR, FOLD_INC, FOLD_DEC, FOLD_MIN, FOLD_MAX, FOLD_CLAMP
} FoldOp;

#define FOLD_POP_TOP "mov rax, [r12]\nadd r12, 8\n"
#define FOLD_COMPARE(set) FOLD_POP_TOP "mov rbx, [r12]\ncmp rbx, rax\nmov rbx, 0\n" set "\nmov [r12], rbx"
#define FOLD_LOGICAL(op) FOLD_POP_TOP "mov rbx, [r12]\ntest rax, rax\nsetnz cl\ntest rbx, rbx\nsetnz dl\n" \
                         "movzx rcx, cl\nmovzx rdx, dl\n" op " rcx, rdx\nmov [r12], rcx"
#define FOLD_DIVIDE(reg) "mov rbx, [r12]\nadd r12, 8\nmov rax, [r12]\ncqo\nidiv rbx\nmov [r12], " reg
#define FOLD_SHIFT(op) "mov rcx, [r12]\nadd r12, 8\n" op " qword [r12], cl"
#define FOLD_MINMAX(op) "mov rax, [r12]\nadd r12, 8\nmov rbx, [r12]\ncmp rbx, rax\n" op " rbx, rax\nmov [r12], rbx"

static const struct { const char *key; FoldOp op; int arity; } fold_bodies[] = {
    {FOLD_POP_TOP "add qword [r12], rax", FOLD_ADD, 2},
    {FOLD_POP_TOP "sub qword [r12], rax", FOLD_SUB, 2},
    {FOLD_POP_TOP "imul qword [r12]\nmov [r12], rax", FOLD_MUL, 2},
    {FOLD_DIVIDE("rax"), FOLD_DIV, 2},
    {FOLD_DIVIDE("rdx"), FOLD_MOD, 2},
    {FOLD_COMPARE("sete bl"), FOLD_EQ, 2},
    {FOLD_COMPARE("setne bl"), FOLD_NE, 2},
    {FOLD_COMPARE("setl bl"), FOLD_LT, 2},
    {FOLD_COMPARE("setg bl"), FOLD_GT, 2},
    {FOLD_COMPARE("setle bl"), FOLD_LE, 2},
    {FOLD_COMPARE("setge bl"), FOLD_GE, 2},
    {FOLD_LOGICAL("and"), FOLD_LAND, 2},
    {FOLD_LOGICAL("or"), FOLD_LOR, 2},
    {"mov rax, [r12]\ntest rax, rax\nsetz al\nmovzx rax, al\nmov [r12], rax", FOLD_NOT, 1},
    {"mov rax, [r12]\nneg rax\nmov [r12], rax", FOLD_NEG, 1},
    {"mov rax, [r12]\ntest rax, rax\njge .done\nneg rax\n.done:\nmov [r12], rax", FOLD_ABS, 1},
    {"mov rax, [r12]\nxor rax, 1\nmov [r12], rax", FOLD_XOR1, 1},
    {FOLD_POP_TOP "and qword [r12], rax", FOLD_BAND, 2},
    {FOLD_POP_TOP "or qword [r12], rax", FOLD_BOR, 2},
    {FOLD_POP_TOP "xor qword [r12], rax", FOLD_BXOR, 2},
    {"not qword [r12]", FOLD_BNOT, 1},
    {FOLD_SHIFT("shl"), FOLD_SHL, 2},
    {FOLD_SHIFT("sal"), FOLD_SHL, 2},
    {FOLD_SHIFT("shr"), FOLD_SHR, 2},
    {FOLD_SHIFT("sar"), FOLD_SAR, 2},
    {FOLD_SHIFT("rol"), FOLD_ROL, 2},
    {FOLD_SHIFT("ror"), FOLD_ROR, 2},
    {"inc qword [r12]", FOLD_INC, 1},
    {"dec qword [r12]", FOLD_DEC, 1},
    {FOLD_MINMAX("cmovg"), FOLD_MIN, 2},
    {FOLD_MINMAX("cmovl"), FOLD_MAX, 2},
    {"mov rax, [r12]\nmov rbx, [r12 + 8]\nmov rcx, [r12 + 16]\ncmp rcx, rbx\ncmovl rcx, rbx\n"
     "cmp rcx, rax\ncmovg rcx, rax\nmov [r12 + 16], rcx\nadd r12, 16", FOLD_CLAMP, 3},
};

/* Without a definition of that name at all (no stdlib), these fold with
 * the stdlib's meaning. */
static const struct { const char *name; FoldOp op; int arity; } fold_undefined[] = {
    {"+", FOLD_ADD, 2}, {"-", FOLD_SUB, 2}, {"*", FOLD_MUL, 2}, {"/", FOLD_DIV, 2}, {"%", FOLD_MOD, 2},
    {"==", FOLD_EQ, 2}, {"!=", FOLD_NE, 2}, {"<", FOLD_LT, 2}, {"<=", FOLD_LE, 2}, {">", FOLD_GT, 2},
    {">=", FOLD_GE, 2}, {"not", FOLD_NOT, 1},
};

static char *asm_body_key(const char *body) {
    size_t n = strlen(body);
    char *out = (char *)xmalloc(n + 1);
    size_t k = 0;
    const char *p = body;
    while (*p) {
        const char *eol = strchr(p, '\n');
        const char *end = eol ? eol : p + strlen(p);
        const char *semi = memchr(p, ';', (size_t)(end - p));
        const char *stop = semi ? semi : end;
        size_t line_start = k;
        bool space = false;
        for (const char *c = p; c < stop; c++) {
            if (isspace((unsigned char)*c)) {
                space = k > line_start;
            } else {
                if (space) out[k++] = ' ';
                space = false;
                out[k++] = *c;
            }
        }
        if (k > line_start) out[k++] = '\n';
        p = eol ? eol + 1 : end;
    }
    if (k && out[k - 1] == '\n') k--;
    out[k] = 0;
    return out;
}

static bool fold_compute(FoldOp op, const int64_t *v, int64_t *result) {
    uint64_t a = (uint64_t)v[0], b = (uint64_t)(op == FOLD_CLAMP ? v[1] : v[1]);
    int64_t sa = v[0], sb = v[1];
    switch (op) {
        case FOLD_ADD: *result = (int64_t)(a + b); return true;
        case FOLD_SUB: *result = (int64_t)(a - b); return true;
        case FOLD_MUL: *result = (int64_t)(a * b); return true;
        case FOLD_DIV: case FOLD_MOD:
            if (sb == 0 || (sa == INT64_MIN && sb == -1)) return false;   /* traps: left to the program */
            *result = op == FOLD_DIV ? sa / sb : sa % sb;
            return true;
        case FOLD_EQ: *result = sa == sb; return true;
        case FOLD_NE: *result = sa != sb; return true;
        case FOLD_LT: *result = sa < sb; return true;
        case FOLD_GT: *result = sa > sb; return true;
        case FOLD_LE: *result = sa <= sb; return true;
        case FOLD_GE: *result = sa >= sb; return true;
        case FOLD_LAND: *result = sa && sb; return true;
        case FOLD_LOR: *result = sa || sb; return true;
        case FOLD_NOT: *result = sa == 0; return true;
        case FOLD_NEG: *result = (int64_t)(0 - a); return true;
        case FOLD_ABS: *result = sa < 0 ? (int64_t)(0 - a) : sa; return true;
        case FOLD_XOR1: *result = sa ^ 1; return true;
        case FOLD_BAND: *result = sa & sb; return true;
        case FOLD_BOR: *result = sa | sb; return true;
        case FOLD_BXOR: *result = sa ^ sb; return true;
        case FOLD_BNOT: *result = ~sa; return true;
        case FOLD_SHL: *result = (int64_t)(a << (b & 63)); return true;
        case FOLD_SHR: *result = (int64_t)(a >> (b & 63)); return true;
        case FOLD_SAR: *result = sa >> (b & 63); return true;
        case FOLD_ROL: { unsigned s = (unsigned)(b & 63); *result = (int64_t)(s ? (a << s) | (a >> (64 - s)) : a); return true; }
        case FOLD_ROR: { unsigned s = (unsigned)(b & 63); *result = (int64_t)(s ? (a >> s) | (a << (64 - s)) : a); return true; }
        case FOLD_INC: *result = (int64_t)(a + 1); return true;
        case FOLD_DEC: *result = (int64_t)(a - 1); return true;
        case FOLD_MIN: *result = sa < sb ? sa : sb; return true;
        case FOLD_MAX: *result = sa > sb ? sa : sb; return true;
        case FOLD_CLAMP: {
            int64_t c = v[0], lo = v[1], hi = v[2];   /* x lo hi: min(max(x, lo), hi) */
            if (c < lo) c = lo;
            if (c > hi) c = hi;
            *result = c;
            return true;
        }
    }
    return false;
}

static bool fold_lookup(Dictionary *dict, const char *name, FoldOp *op, int *arity) {
    Word *word = dictionary_lookup(dict, name);
    if (!word) {
        for (size_t i = 0; i < ARRAY_LEN(fold_undefined); i++) {
            if (strcmp(fold_undefined[i].name, name) == 0) {
                *op = fold_undefined[i].op;
                *arity = fold_undefined[i].arity;
                return true;
            }
        }
        return false;
    }
    if (!word->asm_def || !word->asm_def->body || word->definition) return false;
    char *key = asm_body_key(word->asm_def->body);
    bool found = false;
    for (size_t i = 0; i < ARRAY_LEN(fold_bodies) && !found; i++) {
        if (strcmp(fold_bodies[i].key, key) == 0) {
            *op = fold_bodies[i].op;
            *arity = fold_bodies[i].arity;
            found = true;
        }
    }
    free(key);
    return found;
}

static void fold_constants(Dictionary *dict, Definition *def) {
    OpVec out;
    VEC_INIT(&out);
    for (size_t i = 0; i < def->body.len; i++) {
        VEC_PUSH(&out, def->body.data[i]);
        while (out.len) {
            Op *last = &out.data[out.len - 1];
            if (last->kind != OP_WORD || !last->data.word) break;
            FoldOp op;
            int arity;
            if (!fold_lookup(dict, last->data.word, &op, &arity)) break;
            if (arity < 1 || out.len < (size_t)arity + 1) break;
            int64_t v[3];
            bool ints = true;
            for (int a = 0; a < arity; a++) {
                Op *operand = &out.data[out.len - 1 - (size_t)arity + (size_t)a];
                ints = ints && operand->kind == OP_LITERAL && operand->lit_kind == LIT_INT;
                v[a] = operand->data.i64;
            }
            int64_t result;
            if (!ints || !fold_compute(op, v, &result)) break;
            SourceLocation *loc = out.data[out.len - 1 - (size_t)arity].loc;
            if (!loc) loc = last->loc;
            out.len -= (size_t)arity + 1;
            VEC_PUSH(&out, opt_int_op(result, loc));
        }
    }
    def->body = out;
}

static bool opt_uses_return_stack(Dictionary *dict, OpVec *ops, size_t from, size_t to, StrMap *seen) {
    static const char *const rwords[] = {">r", "r>", "r@", "rdrop", "rswap", "rpick", "2>r", "2r>", "2rdrop",
                                         "rover", NULL};
    for (size_t i = from; i < to; i++) {
        Op *op = &ops->data[i];
        if (op->kind != OP_WORD || !op->data.word) continue;
        for (size_t r = 0; rwords[r]; r++) {
            if (strcmp(rwords[r], op->data.word) == 0) return true;
        }
        Word *word = dictionary_lookup(dict, op->data.word);
        if (!word || strmap_has(seen, op->data.word)) continue;
        if (word->asm_def && !word->definition) {
            if (word->asm_def->body && strstr(word->asm_def->body, "r13")) return true;
        } else if (word->definition && word->inline_def) {
            strmap_set(seen, op->data.word, (void *)1);
            if (opt_uses_return_stack(dict, &word->definition->body, 0, word->definition->body.len, seen)) return true;
        }
    }
    return false;
}

static int opt_unroll_counter = 0;

static char *opt_remap(StrMap *internal, StrMap *map, const char *label, const char *suffix) {
    if (!label || !strmap_has(internal, label)) return label ? str_dup(label) : NULL;
    char *mapped = (char *)strmap_get(map, label);
    if (!mapped) {
        mapped = str_printf("%s__unr%s", label, suffix);
        strmap_set(map, label, mapped);
    }
    return str_dup(mapped);
}

/* `N for ... end` with a literal N of up to 8 is replaced by N copies of
 * its body (labels renamed apart); N <= 0 by nothing.  A body that leaves
 * with `break` or uses the return stack (`r@` reads the counter) stays a
 * loop. */
static void unroll_constant_loops(Dictionary *dict, Definition *def) {
    const int threshold = 8;
    OpVec *nodes = &def->body;
    size_t n = nodes->len;
    size_t *pair = (size_t *)xmalloc(sizeof(size_t) * (n + 1));
    size_t *stack = (size_t *)xmalloc(sizeof(size_t) * (n + 1));
    size_t sp = 0;
    bool any = false;
    for (size_t i = 0; i < n; i++) {
        pair[i] = (size_t)-1;
        if (nodes->data[i].kind == OP_FOR_BEGIN) stack[sp++] = i;
        else if (nodes->data[i].kind == OP_FOR_END && sp) {
            size_t b = stack[--sp];
            pair[b] = i;
            pair[i] = b;
            any = true;
        }
    }
    free(stack);
    if (!any) {
        free(pair);
        return;
    }
    OpVec out;
    VEC_INIT(&out);
    size_t last_src = (size_t)-1;   /* the op of nodes last copied to out as it is */
    for (size_t i = 0; i < n;) {
        Op *node = &nodes->data[i];
        if (node->kind == OP_FOR_BEGIN && i > 0 && pair[i] != (size_t)-1) {
            Op *prev = &nodes->data[i - 1];
            bool prev_last = last_src == i - 1;
            if (prev->kind == OP_LITERAL && prev->lit_kind == LIT_INT) {
                int64_t count = prev->data.i64;
                size_t end = pair[i];
                if (count <= 0) {
                    if (prev_last) out.len--;
                    i = end + 1;
                    continue;
                }
                bool breaks = false;
                for (size_t k = i + 1; k < end; k++) breaks = breaks || nodes->data[k].kind == OP_FOR_DROP;
                StrMap seen;
                strmap_init(&seen);
                bool rstack = !breaks && count <= threshold && opt_uses_return_stack(dict, nodes, i + 1, end, &seen);
                strmap_free(&seen);
                if (count <= threshold && !breaks && !rstack) {
                    if (prev_last) out.len--;
                    StrMap internal;
                    strmap_init(&internal);
                    for (size_t k = i + 1; k < end; k++) {
                        Op *op = &nodes->data[k];
                        if (op->kind == OP_LABEL && op->data.label) strmap_set(&internal, op->data.label, (void *)1);
                        if (op->kind == OP_FOR_BEGIN || op->kind == OP_FOR_END) {
                            if (op->data.loop.loop) strmap_set(&internal, op->data.loop.loop, (void *)1);
                            if (op->data.loop.end) strmap_set(&internal, op->data.loop.end, (void *)1);
                        }
                    }
                    for (int64_t copy = 0; copy < count; copy++) {
                        char suffix[48];
                        snprintf(suffix, sizeof suffix, "%d_%lld", opt_unroll_counter, (long long)copy);
                        StrMap map;
                        strmap_init(&map);
                        for (size_t k = i + 1; k < end; k++) {
                            Op op = nodes->data[k];
                            if (op.kind == OP_LABEL || op.kind == OP_JUMP || op.kind == OP_BRANCH_ZERO) {
                                op.data.label = opt_remap(&internal, &map, op.data.label, suffix);
                            } else if (op.kind == OP_FOR_BEGIN || op.kind == OP_FOR_END) {
                                op.data.loop.loop = opt_remap(&internal, &map, op.data.loop.loop, suffix);
                                op.data.loop.end = opt_remap(&internal, &map, op.data.loop.end, suffix);
                            }
                            VEC_PUSH(&out, op);
                        }
                    }
                    last_src = (size_t)-1;
                    strmap_free(&internal);
                    opt_unroll_counter++;
                    i = end + 1;
                    continue;
                }
            }
        }
        VEC_PUSH(&out, *node);
        last_src = i;
        i++;
    }
    free(pair);
    def->body = out;
}

/* ---- The return stack check (--check-rstack, as the Python compiler) ----
 * Each path through a word is followed with its return stack depth (`>r`,
 * `r>`, `rdrop`, `for` counters, `with` frames, and the words it calls,
 * each with its own net effect); a word must return with the depth it
 * started with on every path.  A word that uses `jmp`, or calls one whose
 * effect is unknown (a stack switch), is not checked. */

#define RS_UNKNOWN INT_MIN
#define RS_NORETURN (INT_MIN + 1)

typedef struct {
    Dictionary *dict;
    StrMap by_name;      /* name -> FxDef* */
    StrMap effects;      /* name -> int* */
    StrMap in_progress;
    StrMap problems;     /* name -> note */
} RsCtx;

/* The net return stack cells an asm body pushes, moving r13 only by add /
 * sub of constants; RS_UNKNOWN otherwise. */
static int rs_asm_effect(const char *body) {
    int cells = 0;
    const char *p = body ? body : "";
    while (*p) {
        const char *eol = strchr(p, '\n');
        size_t n = eol ? (size_t)(eol - p) : strlen(p);
        char line[512];
        size_t k = 0;
        for (size_t i = 0; i < n && k + 1 < sizeof line; i++) line[k++] = (char)tolower((unsigned char)p[i]);
        line[k] = 0;
        p = eol ? eol + 1 : p + n;
        const char *a = line;
        while (isspace((unsigned char)*a)) a++;
        size_t ml = strcspn(a, " \t");
        const char *b = a + ml;
        while (isspace((unsigned char)*b)) b++;
        bool r13 = strncmp(b, "r13", 3) == 0 && !isalnum((unsigned char)b[3]);
        if (!r13) continue;
        const char *c = b + 3;
        while (isspace((unsigned char)*c)) c++;
        if (*c != ',') continue;
        bool setter = (ml == 3 && (strncmp(a, "mov", 3) == 0 || strncmp(a, "lea", 3) == 0 || strncmp(a, "pop", 3) == 0))
                      || (ml == 4 && strncmp(a, "xchg", 4) == 0) || (ml >= 4 && strncmp(a, "cmov", 4) == 0);
        if (setter) return RS_UNKNOWN;
        if (ml == 3 && (strncmp(a, "add", 3) == 0 || strncmp(a, "sub", 3) == 0)) {
            c++;
            while (isspace((unsigned char)*c)) c++;
            char *e;
            long amount = strtol(c, &e, 10);
            while (isspace((unsigned char)*e)) e++;
            if (e == c || (*e && *e != ';')) continue;
            if (amount % 8) return RS_UNKNOWN;
            cells += a[0] == 's' ? (int)(amount / 8) : -(int)(amount / 8);
        }
    }
    return cells;
}

static int rs_effect_of(RsCtx *c, const char *name);

static int rs_analyze(RsCtx *c, Definition *def) {
    OpVec *body = &def->body;
    size_t n = body->len;
    StrMap labels, loop_begin, loop_end;
    strmap_init(&labels);
    strmap_init(&loop_begin);
    strmap_init(&loop_end);
    for (size_t i = 0; i < n; i++) {
        Op *op = &body->data[i];
        if (op->kind == OP_LABEL && op->data.label) strmap_set(&labels, op->data.label, (void *)(intptr_t)(i + 1));
        if (op->kind == OP_FOR_BEGIN && op->data.loop.loop)
            strmap_set(&loop_begin, op->data.loop.loop, (void *)(intptr_t)(i + 1));
        if (op->kind == OP_FOR_END && op->data.loop.loop)
            strmap_set(&loop_end, op->data.loop.loop, (void *)(intptr_t)(i + 1));
    }
    bool *heads = (bool *)calloc(n + 2, sizeof(bool));
    bool *seen = (bool *)calloc(n + 1, sizeof(bool));
    int *seen_depth = (int *)calloc(n + 1, sizeof(int));
    for (size_t i = 0; i < n; i++) {
        Op *op = &body->data[i];
        if (op->kind == OP_FOR_BEGIN) heads[i + 1] = true;
        if (op->kind == OP_JUMP || op->kind == OP_BRANCH_ZERO) {
            size_t t = fx_label_index(&labels, op->data.label);
            if (t && t - 1 <= i) heads[t - 1] = true;
        }
    }
    typedef struct { size_t pc; int depth; FxList *frames; } RsWork;
    RsWork *work = (RsWork *)xmalloc(sizeof(RsWork) * (n * 2 + 4));
    size_t work_len = 0, work_cap = n * 2 + 4;
    VEC_DECL(RsNodeVec, FxList *);
    RsNodeVec nodes;
    VEC_INIT(&nodes);
    int exit_depth[64];
    size_t exit_pc[64];
    size_t exits = 0;
    char *note = NULL;
    int result = 0;
    bool done = false;
    work[work_len++] = (RsWork){0, 0, NULL};
    while (work_len && !done) {
        RsWork w = work[--work_len];
        size_t pc = w.pc;
        int depth = w.depth;
        FxList *frames = w.frames;
        for (;;) {
            if (pc >= n) {
                bool have = false;
                for (size_t e = 0; e < exits; e++) have = have || exit_depth[e] == depth;
                if (!have && exits < 64) { exit_depth[exits] = depth; exit_pc[exits++] = pc; }
                break;
            }
            if (seen[pc]) {
                if (seen_depth[pc] != depth && heads[pc]) { result = 0; done = true; note = NULL; break; }
                if (seen_depth[pc] != depth && !note) {
                    note = str_printf("two paths reach op %zu with return stack depths %d and %d (a loop or branch "
                                      "pushes or pops without undoing it)", pc, seen_depth[pc], depth);
                }
                break;
            }
            seen[pc] = true;
            seen_depth[pc] = depth;
            Op *op = &body->data[pc];
            bool stop = false;
            if (work_len + 2 >= work_cap) {
                work_cap *= 2;
                work = (RsWork *)xrealloc(work, sizeof(RsWork) * work_cap);
            }
            switch (op->kind) {
                case OP_WORD: {
                    const char *name = op->data.word ? op->data.word : "";
                    if (strcmp(name, "jmp") == 0) { result = RS_UNKNOWN; done = true; stop = true; break; }
                    if (strcmp(name, "exit") == 0 || strcmp(name, "ct-parser-error") == 0
                        || strcmp(name, "ct-parser-error-at") == 0 || strcmp(name, "ct-diagnostic-raise") == 0
                        || strcmp(name, "ct-recovery-jump") == 0) { stop = true; break; }
                    int cells;
                    if (strncmp(name, "__with_enter_", 13) == 0 && sscanf(name + 13, "%d", &cells) == 1) {
                        FxList *node = (FxList *)xmalloc(sizeof(FxList));
                        node->depth = depth;
                        node->next = frames;
                        VEC_PUSH(&nodes, node);
                        frames = node;
                        depth += cells + 1;
                    } else if (strcmp(name, "__with_leave") == 0) {
                        if (frames) {
                            depth = frames->depth;
                            frames = frames->next;
                        }
                    } else if (strncmp(name, "__wl_", 5) != 0) {
                        int e = rs_effect_of(c, name);
                        if (e == RS_UNKNOWN) { result = RS_UNKNOWN; done = true; stop = true; break; }
                        if (e == RS_NORETURN) { stop = true; break; }
                        depth += e;
                    }
                    pc++;
                    break;
                }
                case OP_FOR_BEGIN: {
                    size_t end = fx_label_index(&loop_end, op->data.loop.loop);
                    if (end) work[work_len++] = (RsWork){end, depth, frames};
                    depth++;
                    pc++;
                    break;
                }
                case OP_FOR_END: {
                    size_t begin = fx_label_index(&loop_begin, op->data.loop.loop);
                    if (begin) work[work_len++] = (RsWork){begin, depth, frames};
                    depth--;
                    pc++;
                    break;
                }
                case OP_FOR_DROP:
                    depth--;
                    pc++;
                    break;
                case OP_BRANCH_ZERO: {
                    size_t t = fx_label_index(&labels, op->data.label);
                    if (t) work[work_len++] = (RsWork){t - 1, depth, frames};
                    pc++;
                    break;
                }
                case OP_JUMP: {
                    size_t t = fx_label_index(&labels, op->data.label);
                    if (!t) { result = RS_UNKNOWN; done = true; stop = true; break; }
                    pc = t - 1;
                    break;
                }
                case OP_RET: {
                    bool have = false;
                    for (size_t e = 0; e < exits; e++) have = have || exit_depth[e] == depth;
                    if (!have && exits < 64) { exit_depth[exits] = depth; exit_pc[exits++] = pc; }
                    stop = true;
                    break;
                }
                default:
                    pc++;
                    break;
            }
            if (stop) break;
        }
    }
    if (!done) {
        static const char *const rwords[] = {">r", "r>", "r@", "rdrop", "rswap", "rpick", "2>r", "2r>", "2rdrop",
                                             "rover", NULL};
        bool rword = false;
        for (size_t i = 0; rwords[i]; i++) rword = rword || strcmp(rwords[i], def->name) == 0;
        if (!note && exits > 1) {
            for (size_t i = 1; i < exits; i++) {
                for (size_t j = i; j > 0 && exit_depth[j - 1] > exit_depth[j]; j--) {
                    int td = exit_depth[j]; exit_depth[j] = exit_depth[j - 1]; exit_depth[j - 1] = td;
                    size_t tp = exit_pc[j]; exit_pc[j] = exit_pc[j - 1]; exit_pc[j - 1] = tp;
                }
            }
            note = str_dup("returns with different return stack depths on different paths: ");
            for (size_t i = 0; i < exits; i++) {
                char *more = str_printf("%s%s%+d cells%s", note, i ? ", " : "", exit_depth[i],
                                        exit_pc[i] < n ? " (at a ret)" : " (at its end)");
                free(note);
                note = more;
            }
        } else if (!note && exits == 1 && exit_depth[0] != 0 && !rword) {
            note = exit_depth[0] > 0 ? str_printf("leaves %d extra cells on the return stack", exit_depth[0])
                                     : str_printf("removes %d cells of its caller's from the return stack",
                                                  -exit_depth[0]);
        }
        if (note) {
            strmap_set(&c->problems, def->name, note);
            result = 0;             /* reported here; its callers are not */
        } else if (!exits) {
            result = RS_NORETURN;
        } else {
            result = exit_depth[0];
            for (size_t i = 1; i < exits; i++) if (exit_depth[i] < result) result = exit_depth[i];
        }
    }
    for (size_t i = 0; i < nodes.len; i++) free(nodes.data[i]);
    VEC_FREE(&nodes);
    free(work);
    free(heads);
    free(seen);
    free(seen_depth);
    strmap_free(&labels);
    strmap_free(&loop_begin);
    strmap_free(&loop_end);
    return result;
}

static int rs_effect_of(RsCtx *c, const char *name) {
    int *cached = (int *)strmap_get(&c->effects, name);
    if (cached) return *cached;
    if (strmap_get(&c->in_progress, name)) return 0;     /* recursion: taken as balanced */
    FxDef *found = (FxDef *)strmap_get(&c->by_name, name);
    FxDef d;
    if (found) {
        d = *found;
    } else {
        Word *word = dictionary_lookup(c->dict, name);
        if (!word) return RS_UNKNOWN;
        if (word->definition) { d.is_asm = false; d.def = word->definition; d.asm_def = NULL; }
        else if (word->asm_def) { d.is_asm = true; d.def = NULL; d.asm_def = word->asm_def; }
        else return 0;          /* intrinsics and externs keep r13 */
    }
    int *slot = (int *)xmalloc(sizeof(int));
    if (d.is_asm) {
        *slot = rs_asm_effect(d.asm_def->body);
    } else {
        strmap_set(&c->in_progress, name, (void *)1);
        *slot = rs_analyze(c, d.def);
        strmap_set(&c->in_progress, name, NULL);
    }
    strmap_set(&c->effects, name, slot);
    return *slot;
}

static void rs_check(Dictionary *dict, FxDef *defs, size_t count) {
    RsCtx c;
    memset(&c, 0, sizeof c);
    c.dict = dict;
    strmap_init(&c.by_name);
    strmap_init(&c.effects);
    strmap_init(&c.in_progress);
    strmap_init(&c.problems);
    for (size_t i = 0; i < count; i++) strmap_set(&c.by_name, fxdef_name(defs[i]), &defs[i]);
    for (size_t i = 0; i < count; i++) {
        if (!defs[i].is_asm) rs_effect_of(&c, defs[i].def->name);
    }
    StrVec names;
    VEC_INIT(&names);
    for (size_t i = 0; i < c.problems.cap; i++) {
        if (c.problems.keys && c.problems.keys[i] && c.problems.values[i]) VEC_PUSH(&names, c.problems.keys[i]);
    }
    qsort(names.data, names.len, sizeof(char *), fx_strcmp);
    for (size_t i = 0; i < names.len; i++) {
        fprintf(stderr, "warning: return stack: word '%s' %s\n", names.data[i],
                (char *)strmap_get(&c.problems, names.data[i]));
    }
    VEC_FREE(&names);
}

/* Before emission (l2c): the data stack analysis on the selected
 * definitions, the optimizations on those a program reaches (a library's:
 * all), then the call-site checks on the runtime words it reaches and on
 * the compile-time words. */
static void emit_prepare(Parser *parser, Dictionary *dict) {
    if (g_cli_diagnostics) {
        for (size_t i = 0; i < parser->module.forms.len; i++) {
            Form form = parser->module.forms.data[i];
            Definition *top = form.kind == FORM_DEF ? (Definition *)form.ptr : NULL;
            if (!top || !top->name || strcmp(top->name, "<top>") != 0 || !top->body.len) continue;
            Op *op = &top->body.data[0];
            g_emit_loc = op->loc;
            g_emit_word = NULL;
            g_in_emission = true;
            if (op->kind == OP_WORD && op->data.word) {
                const char *name = op->data.word;
                Word *known = dictionary_lookup(dict, name);
                bool defined = known && !emit_word_undefined(known);
                bool gvars = strcmp(name, "global") == 0 || strcmp(name, "sized_global") == 0;
                fprintf(stderr, "[error] [emission-top-level-form] %s '%s' %s\n", defined ? "word" : "unknown word", name,
                        defined ? "used outside a definition" : "outside a definition");
                if (gvars && !defined) fprintf(stderr, "[error] note: '%s' is defined in gvars.sl: add `import gvars.sl`\n", name);
                else fprintf(stderr, "[error] note: only definitions (word, :asm, ...) may appear at the top level\n");
            } else {
                fprintf(stderr, "[error] [emission-top-level-form] top-level literals or word references are not "
                                "supported yet\n");
                fprintf(stderr, "[error] note: only definitions (word, :asm, ...) may appear at the top level\n");
            }
            exit(1);
        }
    }
    FxDef *defs;
    size_t count;
    fx_selected(parser, dict, &defs, &count);
    StrMap exact;
    strmap_init(&exact);
    if (emit_rstack_check) rs_check(dict, defs, count);
    if (emit_stack_check) fx_analyse(parser, dict, defs, count, &exact);
    if (emit_unroll || emit_peephole || emit_folding) {
        StrMap *early = emit_library_mode ? NULL : emit_reachable_words(parser, dict);
        for (int pass = 0; pass < 3; pass++) {
            if ((pass == 0 && !emit_unroll) || (pass == 1 && !emit_peephole) || (pass == 2 && !emit_folding)) continue;
            for (size_t i = 0; i < count; i++) {
                if (defs[i].is_asm || (early && !strmap_has(early, defs[i].def->name))) continue;
                if (pass == 0) unroll_constant_loops(dict, defs[i].def);
                else if (pass == 1) peephole_optimize(defs[i].def);
                else fold_constants(dict, defs[i].def);
            }
        }
        if (early) strmap_free(early);
    }
    if (emit_stack_check) {
        StrMap *reach = emit_library_mode ? NULL : emit_reachable_words(parser, dict);
        Definition **runtime = (Definition **)xmalloc(sizeof(Definition *) * (count + 1));
        size_t n = 0;
        for (size_t i = 0; i < count; i++) {
            if (defs[i].is_asm || defs[i].def->compile_only) continue;
            if (reach && !strmap_has(reach, defs[i].def->name)) continue;
            runtime[n++] = defs[i].def;
        }
        fx_check_call_sites(dict, runtime, n, &exact, true);
        fx_check_ct_call_sites(dict, defs, count);
        free(runtime);
        if (reach) strmap_free(reach);
    }
    strmap_free(&exact);
    free(defs);
}

/* The C name of a word: [^A-Za-z0-9_] as '_', a leading digit after '_'. */
static char *c_abi_name(const char *name) {
    size_t n = strlen(name);
    char *out = (char *)xmalloc(n + 2);
    size_t k = 0;
    if (isdigit((unsigned char)name[0])) out[k++] = '_';
    for (size_t i = 0; i < n; i++) out[k++] = (isalnum((unsigned char)name[i]) || name[i] == '_') ? name[i] : '_';
    out[k] = 0;
    return out;
}

/* SysV wrappers, as the Python compiler's --c-abi: int64_t l2_NAME(size_t
 * argc, ...) pushes its argc arguments onto a fresh data stack, calls the
 * word and returns the value on top.  Names that sanitize alike get the hex
 * of the word's name appended. */
static void emit_sysv_wrappers(EmitContext *ctx, StrVec *words) {
    if (!words->len) return;
    StrVec *text = &ctx->emission->text;
    static const char *const arg_regs[] = {"rsi", "rdx", "rcx", "r8", "r9"};
    char **base = (char **)xmalloc(sizeof(char *) * words->len);
    for (size_t i = 0; i < words->len; i++) base[i] = c_abi_name(words->data[i]);
    StrMap used;
    strmap_init(&used);
    char *decls = str_dup("");
    VEC_PUSH(text, str_dup(""));
    VEC_PUSH(text, str_dup("; SysV C ABI wrappers"));
    for (size_t i = 0; i < words->len; i++) {
        size_t same = 0;
        for (size_t j = 0; j < words->len; j++) same += strcmp(base[i], base[j]) == 0;
        char *c_name;
        if (same > 1) {
            const unsigned char *w = (const unsigned char *)words->data[i];
            size_t wn = strlen((const char *)w);
            char *hex = (char *)xmalloc(wn * 2 + 1);
            for (size_t k = 0; k < wn; k++) snprintf(hex + 2 * k, 3, "%02x", w[k]);
            c_name = str_printf("%s__%s", base[i], hex);
            free(hex);
            for (;;) {
                bool clash = strmap_has(&used, c_name);
                for (size_t j = 0; j < words->len && !clash; j++) clash = strcmp(base[j], c_name) == 0;
                if (!clash) break;
                char *longer = str_printf("%s_", c_name);
                free(c_name);
                c_name = longer;
            }
        } else {
            if (strmap_has(&used, base[i])) {
                fprintf(stderr, "[error] [emission-symbol-collision] function '%s' collides with another SysV "
                                "wrapper symbol 'l2_%s'\n", words->data[i], base[i]);
                exit(1);
            }
            c_name = str_dup(base[i]);
        }
        strmap_set(&used, c_name, (void *)1);
        const char *lines[] = {
            "global l2_%1$s", "l2_%1$s:", "    push rbp", "    mov rbp, rsp", "    push rbx", "    push r12",
            "    push r13", "    sub rsp, 56", "    mov [rbp - 80], rdi", NULL};
        for (size_t k = 0; lines[k]; k++) VEC_PUSH(text, str_printf(lines[k], c_name));
        for (int r = 0; r < 5; r++) VEC_PUSH(text, str_printf("    mov [rbp - %d], %s", 72 - 8 * r, arg_regs[r]));
        const char *loop[] = {
            "    lea r12, [rel dstack_top]", "    lea r13, [rel rstack_top]", "    xor ecx, ecx",
            ".l2_%1$s_args_loop:", "    cmp rcx, [rbp - 80]", "    jae .l2_%1$s_args_done", "    cmp rcx, 5",
            "    jae .l2_%1$s_stack_arg", "    mov rax, [rbp + rcx * 8 - 72]", "    jmp .l2_%1$s_push_arg",
            ".l2_%1$s_stack_arg:", "    mov rax, [rbp + rcx * 8 - 24]", ".l2_%1$s_push_arg:", "    sub r12, 8",
            "    mov [r12], rax", "    inc rcx", "    jmp .l2_%1$s_args_loop", ".l2_%1$s_args_done:", NULL};
        for (size_t k = 0; loop[k]; k++) VEC_PUSH(text, str_printf(loop[k], c_name));
        VEC_PUSH(text, str_printf("    call %s", emit_word_label(ctx, words->data[i])));
        const char *tail[] = {"    mov rax, [r12]", "    add r12, 8", "    add rsp, 56", "    pop r13", "    pop r12",
                              "    pop rbx", "    pop rbp", "    ret", "", NULL};
        for (size_t k = 0; tail[k]; k++) VEC_PUSH(text, str_dup(tail[k]));
        char *more = str_printf("%sint64_t l2_%s(size_t argc, ...);\n", decls, c_name);
        free(decls);
        decls = more;
        free(c_name);
    }
    char *guard = c_abi_name(emit_module_name);
    for (char *g = guard; *g; g++) *g = (char)toupper((unsigned char)*g);
    free(emit_c_header);
    emit_c_header = str_printf(
        "/* Auto-generated by L2 compiler with --c-abi. Do not edit. */\n"
        "#ifndef L2_WRAPPERS_%1$s_H\n#define L2_WRAPPERS_%1$s_H\n\n#include <stdint.h>\n\n#include <stddef.h>\n\n"
        "#ifdef __cplusplus\nextern \"C\" {\n#endif\n\n%2$s\n#ifdef __cplusplus\n}\n#endif\n\n"
        "#endif /* L2_WRAPPERS_%1$s_H */\n", guard, decls);
    free(guard);
    free(decls);
    for (size_t i = 0; i < words->len; i++) free(base[i]);
    free(base);
}

static Emission emit_module(Parser *parser, Dictionary *dict, bool debug) {
    Emission emission;
    emission_init(&emission);
    EmitContext ctx;
    ctx.emission = &emission;
    ctx.dictionary = dict;
    strmap_init(&ctx.string_labels);
    strmap_init(&ctx.externs);
    strmap_init(&ctx.label_cache);
    ctx.unique_id = 0;
    ctx.debug = debug;
    ctx.pending_va = -1;
    ctx.reach = NULL;
    ctx.rstack_fail_used = false;
    emit_prepare(parser, dict);
    g_in_emission = true;

    if (emit_library_mode) {
        VEC_PUSH(&emission.text, str_dup("%define DSTK_BYTES 65536"));
        VEC_PUSH(&emission.text, str_dup("%define RSTK_BYTES 65536"));
        VEC_PUSH(&emission.text, str_dup("%define PRINT_BUF_BYTES 4096"));
        VEC_PUSH(&emission.text, str_dup("global sys_argc"));
        VEC_PUSH(&emission.text, str_dup("global sys_argv"));
    } else if (parser->uses_libc) {
        emit_libc_prelude(&emission);
    } else {
        Word *start = dictionary_lookup(dict, "_start");
        emit_default_prelude(&emission, start && (start->definition || start->asm_def));
    }
    /* The CT text preamble follows the runtime prelude; it never replaces it. */
    if (parser->custom_prelude) {
        for (size_t i = 0; i < parser->custom_prelude->len; i++) {
            if (parser->custom_prelude->data[i][0]) {  /* empty fragments emit nothing */
                VEC_PUSH(&emission.text, str_dup(parser->custom_prelude->data[i]));
            }
        }
    }

    VEC_PUSH(&emission.data, str_dup("sys_argc: dq 0"));
    VEC_PUSH(&emission.data, str_dup("sys_argv: dq 0"));
    if (parser->custom_data) {
        for (size_t i = 0; i < parser->custom_data->len; i++) {
            if (parser->custom_data->data[i][0]) {  /* empty fragments emit nothing */
                VEC_PUSH(&emission.data, str_dup(parser->custom_data->data[i]));
            }
        }
    }

    if (!parser->bss_replaced) {
        emit_default_bss(&emission);
    }
    if (parser->custom_bss) {
        for (size_t i = 0; i < parser->custom_bss->len; i++) {
            if (parser->custom_bss->data[i][0]) {  /* empty fragments emit nothing */
                VEC_PUSH(&emission.bss, str_dup(parser->custom_bss->data[i]));
            }
        }
    }

    StrMap *reach = emit_library_mode ? NULL : emit_reachable_words(parser, dict);
    ctx.reach = reach;
    StrVec exported;   /* library mode: the emitted words, in order */
    VEC_INIT(&exported);
    for (size_t i = 0; i < parser->module.forms.len; i++) {
        Form form = parser->module.forms.data[i];
        if (form.kind == FORM_DEF) {
            Definition *def = (Definition *)form.ptr;
            if (def->compile_only || (reach && !strmap_has(reach, def->name))) {
                continue;
            }
            Word *word = dictionary_lookup(dict, def->name);
            if (!word || word->definition != def) {
                continue;
            }
            if (emit_library_mode) {
                VEC_PUSH(&emission.text, str_printf("global %s", emit_word_label(&ctx, def->name)));
                if (!def->immediate) VEC_PUSH(&exported, str_dup(def->name));
            }
            emit_definition(&ctx, def);
        } else if (form.kind == FORM_ASM) {
            AsmDefinition *def = (AsmDefinition *)form.ptr;
            if (def->compile_only || (reach && !strmap_has(reach, def->name))) {
                continue;
            }
            Word *word = dictionary_lookup(dict, def->name);
            if (!word || word->asm_def != def) {
                continue;
            }
            if (emit_library_mode) {
                VEC_PUSH(&emission.text, str_printf("global %s", emit_word_label(&ctx, def->name)));
                if (!def->immediate) VEC_PUSH(&exported, str_dup(def->name));
            }
            emit_asm_definition(&ctx, def);
        }
    }
    if (ctx.rstack_fail_used) {
        /* Reports the word (its name follows the call) and exits 134. */
        static const char *const routine[] = {
            "__l2_rstack_fail:", "    mov rax, 1", "    mov rdi, 2", "    lea rsi, [rel __l2_rstack_msg]",
            "    mov rdx, 37", "    syscall", "    pop rsi", "    mov rdx, rsi", ".scan:", "    cmp byte [rdx], 10",
            "    je .found", "    inc rdx", "    jmp .scan", ".found:", "    sub rdx, rsi", "    inc rdx",
            "    mov rax, 1", "    mov rdi, 2", "    syscall", "    mov rax, 60", "    mov rdi, 134", "    syscall",
            "__l2_rstack_msg:", NULL};
        for (size_t i = 0; routine[i]; i++) VEC_PUSH(&emission.text, str_dup(routine[i]));
        const char *message = "error: return stack changed by word: ";
        char *bytes = str_dup("    db ");
        for (const unsigned char *c = (const unsigned char *)message; *c; c++) {
            char *more = str_printf("%s%s%d", bytes, c == (const unsigned char *)message ? "" : ",", *c);
            free(bytes);
            bytes = more;
        }
        VEC_PUSH(&emission.text, bytes);
    }
    if (emit_library_mode && emit_c_abi) emit_sysv_wrappers(&ctx, &exported);
    for (size_t i = 0; i < exported.len; i++) free(exported.data[i]);
    VEC_FREE(&exported);

    for (size_t i = 0; i < parser->variable_labels.cap; i++) {
        if (!parser->variable_labels.keys || !parser->variable_labels.keys[i]) {
            continue;
        }
        const char *label = (const char *)parser->variable_labels.values[i];
        if (label) {
            VEC_PUSH(&emission.data, str_printf("%s: dq 0", label));
        }
    }
    g_in_emission = false;
    return emission;
}

static bool ends_with_line_terminator(const char *text) {
    size_t n = strlen(text);
    return n > 0 && (text[n - 1] == '\n' || text[n - 1] == '\r');
}

/* Join emitted segments with the fragment boundary rule (as the Python
 * compiler): one LF between two segments only when neither side has a line
 * terminator there, and a final LF when the last segment lacks one.  Compiler
 * lines never carry terminators, so for them this is a plain line join. */
static char *join_segments(char *const *items, size_t count) {
    size_t total = 1;
    for (size_t i = 0; i < count; i++) {
        if (items[i]) total += strlen(items[i]) + 1;
    }
    char *out = (char *)xmalloc(total);
    char *cursor = out;
    const char *prev = NULL;
    for (size_t i = 0; i < count; i++) {
        const char *item = items[i];
        if (!item) continue;
        if (prev && !ends_with_line_terminator(prev) && item[0] != '\n' && item[0] != '\r') {
            *cursor++ = '\n';
        }
        size_t n = strlen(item);
        memcpy(cursor, item, n);
        cursor += n;
        prev = item;
    }
    if (prev && !ends_with_line_terminator(prev)) {
        *cursor++ = '\n';
    }
    *cursor = '\0';
    return out;
}

static char *emission_snapshot(Emission *emission) {
    StrVec parts;
    VEC_INIT(&parts);
    if (emission->text.len) {
        VEC_PUSH(&parts, str_dup("section .text"));
        for (size_t i = 0; i < emission->text.len; i++) {
            if (emission->text.data[i]) {
                VEC_PUSH(&parts, str_dup(emission->text.data[i]));
            }
        }
    }
    if (emission->data.len) {
        VEC_PUSH(&parts, str_dup("section .data"));
        VEC_PUSH(&parts, str_dup("data_start:"));
        for (size_t i = 0; i < emission->data.len; i++) {
            if (emission->data.data[i]) {
                VEC_PUSH(&parts, str_dup(emission->data.data[i]));
            }
        }
        VEC_PUSH(&parts, str_dup("data_end:"));
    }
    if (emission->bss.len) {
        VEC_PUSH(&parts, str_dup("section .bss"));
        for (size_t i = 0; i < emission->bss.len; i++) {
            if (emission->bss.data[i]) {
                VEC_PUSH(&parts, str_dup(emission->bss.data[i]));
            }
        }
    }
    VEC_PUSH(&parts, str_dup("section .note.GNU-stack noalloc noexec nowrite"));
    char *buf = join_segments(parts.data, parts.len);
    return buf;
}

/* helper prototypes (defined later) */
static Emission emit_module(Parser *parser, Dictionary *dict, bool debug);
static char *emission_snapshot(Emission *emission);
static char *make_eval_workdir(void);
static void write_file(const char *path, const char *data);
static void run_nasm(const char *asm_path, const char *obj_path, bool debug);
static void run_linker(const char *obj_path, const char *exe_path, bool debug, StrVec *libs, bool shared, bool use_libc);
static void run_cmd(char *const argv[]);
static void cleanup_eval_workdir(const char *work_dir);

static void ct_intrinsic_eval_program(CompileTimeVM *vm) {
    long source_len = -1;
    char *source = NULL;
    if (vm->runtime_mode && vm->stack.len >= 2 && vm->stack.data[vm->stack.len - 1].kind == CT_INT
        && vm->stack.data[vm->stack.len - 2].kind == CT_INT) {
        /* A running program's string: its address and length. */
        source_len = (long)ct_pop_int(vm);
        int64_t addr = ct_pop_int(vm);
        source = source_len >= 0 && addr ? ct_strndup((const char *)(intptr_t)addr, (size_t)source_len) : NULL;
    } else if (vm->stack.len >= 2 && vm->stack.data[vm->stack.len - 1].kind == CT_INT && vm->stack.data[vm->stack.len - 2].kind == CT_STR) {
        source_len = (long)ct_pop_int(vm);
        source = ct_pop_str(vm);
    } else {
        source = ct_pop_str(vm);
        if (source) {
            source_len = (long)strlen(source);
        }
    }
    if (!source) {
        ct_stack_push(&vm->stack, ct_make_int(0));
        return;
    }

    /* Call the runtime eval_program which uses the CT VM internally.
       This ensures IO (puti, print, etc.) is executed at compile time. */
    int result = eval_program(source, source_len);
    ct_stack_push(&vm->stack, ct_make_int((int64_t)result));
    free(source);
}

static void write_file(const char *path, const char *data) {
    FILE *f = fopen(path, "w");
    if (!f) {
        fprintf(stderr, "[error] failed to write %s: %s\n", path, strerror(errno));
        exit(1);
    }
    fputs(data, f);
    fclose(f);
}

static void run_cmd(char *const argv[]) {
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[error] fork failed: %s\n", strerror(errno));
        exit(1);
    }
    if (pid == 0) {
        execvp(argv[0], argv);
        fprintf(stderr, "[error] failed to exec %s: %s\n", argv[0], strerror(errno));
        _exit(1);
    }
    int status = 0;
    if (waitpid(pid, &status, 0) < 0) {
        fprintf(stderr, "[error] waitpid failed: %s\n", strerror(errno));
        exit(1);
    }
    if (!WIFEXITED(status) || WEXITSTATUS(status) != 0) {
        fprintf(stderr, "[error] command failed\n");
        exit(1);
    }
}

static int run_cmd_status(char *const argv[]) {
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[error] fork failed: %s\n", strerror(errno));
        return 127;
    }
    if (pid == 0) {
        execvp(argv[0], argv);
        fprintf(stderr, "[error] failed to exec %s: %s\n", argv[0], strerror(errno));
        _exit(127);
    }
    int status = 0;
    if (waitpid(pid, &status, 0) < 0) {
        fprintf(stderr, "[error] waitpid failed: %s\n", strerror(errno));
        return 127;
    }
    if (WIFEXITED(status)) {
        return WEXITSTATUS(status);
    }
    if (WIFSIGNALED(status)) {
        return 128 + WTERMSIG(status);
    }
    return 127;
}

static int run_l2_cli_in_child(int argc, char **argv) {
    pid_t pid = fork();
    if (pid < 0) {
        fprintf(stderr, "[error] fork failed: %s\n", strerror(errno));
        return 127;
    }
    if (pid == 0) {
        int rc = l2_cli(argc, argv);
        fflush(NULL);
        _exit(rc == 0 ? 0 : 1);
    }
    int status = 0;
    if (waitpid(pid, &status, 0) < 0) {
        fprintf(stderr, "[error] waitpid failed: %s\n", strerror(errno));
        return 127;
    }
    if (WIFEXITED(status)) {
        return WEXITSTATUS(status);
    }
    if (WIFSIGNALED(status)) {
        return 128 + WTERMSIG(status);
    }
    return 127;
}

typedef struct {
    bool initialized;
    Dictionary dict;
    Reader reader;
    Parser parser;
    CompileTimeVM vm;
    StrVec include_dirs;
    char *root_dir;
    char *stdlib_dir;
    bool embedded_seeded;
    /* eval_program runs its `main` with compile-time values (a string
     * literal stays one string); eval and eval_env run code as a compiled
     * program would (a string literal is its address and length). */
    bool compile_time_strings;
} L2EvalContext;

static L2EvalContext g_eval_ctx;
static L2EvalContext g_eval_env_ctx;
/* Evals started by eval'd code (an eval inside an eval) get contexts of
 * their own, one per nesting depth: the outer one is still running. */
#define L2_EVAL_NESTING 8
static L2EvalContext g_nested_eval_ctx[L2_EVAL_NESTING];
static L2EvalContext g_nested_env_ctx[L2_EVAL_NESTING];

static L2EvalContext *l2_eval_ctx_pick(L2EvalContext *top, L2EvalContext *nested) {
    int depth = g_l2_eval_depth;
    if (depth <= 0) return top;
    if (depth > L2_EVAL_NESTING) {
        fprintf(stderr, "[error] eval nested more than %d deep\n", L2_EVAL_NESTING);
        exit(1);
    }
    return &nested[depth - 1];
}

static uintptr_t g_l2_eval_stack_top_override = 0;
static char *g_l2_source_embed_owned = NULL;
static const unsigned char *g_l2_source_embed_ptr = NULL;
static size_t g_l2_source_embed_len = 0;

static const unsigned char *l2_eval_get_embedded_source(size_t *out_len);

void l2_set_eval_stack_top(uintptr_t stack_top_addr) {
    g_l2_eval_stack_top_override = stack_top_addr;
}

void l2_set_embedded_source(const char *source, long source_len) {
    free(g_l2_source_embed_owned);
    g_l2_source_embed_owned = NULL;
    g_l2_source_embed_ptr = NULL;
    g_l2_source_embed_len = 0;

    if (!source || source_len <= 0) {
        return;
    }

    size_t len = (size_t)source_len;
    g_l2_source_embed_owned = (char *)xmalloc(len + 1);
    memcpy(g_l2_source_embed_owned, source, len);
    g_l2_source_embed_owned[len] = '\0';
    g_l2_source_embed_ptr = (const unsigned char *)g_l2_source_embed_owned;
    g_l2_source_embed_len = len;
}

#ifdef L2_AS_LIBRARY
extern unsigned char dstack_top __attribute__((weak));
static unsigned char l2_eval_fallback_stack[8 * 1024 * 1024];

static uintptr_t l2_eval_stack_top_addr(void) {
    if (g_l2_eval_stack_top_override != 0) {
        return g_l2_eval_stack_top_override;
    }
    if (&dstack_top != NULL) {
        return (uintptr_t)&dstack_top;
    }
    return (uintptr_t)(l2_eval_fallback_stack + sizeof(l2_eval_fallback_stack));
}
#else
extern unsigned char dstack_top;

static uintptr_t l2_eval_stack_top_addr(void) {
    if (g_l2_eval_stack_top_override != 0) {
        return g_l2_eval_stack_top_override;
    }
    return (uintptr_t)&dstack_top;
}
#endif

static char *l2_default_root_dir(void);

static void l2_eval_ctx_init(L2EvalContext *ctx) {
    if (ctx->initialized) {
        return;
    }
    dictionary_init(&ctx->dict);
    reader_init(&ctx->reader);
    parser_init(&ctx->parser, &ctx->dict, &ctx->reader);
    ct_vm_init(&ctx->vm, &ctx->parser);
    ctx->parser.ct_vm = &ctx->vm;
    bootstrap_dictionary(&ctx->dict, &ctx->parser, &ctx->vm);
    register_builtin_syscall(&ctx->parser);
    ctx->root_dir = l2_default_root_dir();
    ctx->stdlib_dir = path_join(ctx->root_dir, "stdlib");
    VEC_INIT(&ctx->include_dirs);
    /* As the Python compiler's default include path: the working directory
     * first, then the install. */
    VEC_PUSH(&ctx->include_dirs, str_dup("."));
    VEC_PUSH(&ctx->include_dirs, str_dup("./stdlib"));
    VEC_PUSH(&ctx->include_dirs, str_dup(ctx->root_dir));
    VEC_PUSH(&ctx->include_dirs, str_dup(ctx->stdlib_dir));
    ctx->embedded_seeded = false;
    ctx->initialized = true;
}

static void l2_eval_ctx_prepare_parser(L2EvalContext *ctx) {
    parser_init(&ctx->parser, &ctx->dict, &ctx->reader);
    ctx->parser.ct_vm = &ctx->vm;
    ctx->vm.parser = &ctx->parser;
    ctx->vm.dictionary = &ctx->dict;
    ctx->vm.loop_remaining.len = 0;
    ctx->vm.loop_begin.len = 0;
    ctx->vm.loop_initial.len = 0;
    ctx->vm.loop_rdepth.len = 0;
    ctx->vm.call_stack.len = 0;
}

static void l2_eval_seed_embedded_program(L2EvalContext *ctx) {
    if (!ctx || ctx->embedded_seeded) {
        return;
    }
    size_t embed_len = 0;
    const unsigned char *embed_source = l2_eval_get_embedded_source(&embed_len);
    if (!embed_source || embed_len == 0) {
        ctx->embedded_seeded = true;
        return;
    }

    char *owned_source = (char *)xmalloc(embed_len + 1);
    memcpy(owned_source, embed_source, embed_len);
    owned_source[embed_len] = '\0';
    char *root_dir = str_dup(ctx->root_dir ? ctx->root_dir : l2_default_root_dir());
    StrMap visited;
    FileSpanVec spans;
    VEC_INIT(&spans);
    strmap_init(&visited);
    int line_counter = 1;

    /* The host program may rely on compile-time words that only the Python
     * compiler has (stdlib/control.sl's `ct-label-new`, gvars.sl's
     * `syntax-concat`, ...), and this VM exits on those.  Seed under an exit
     * guard with stderr muted; on failure drop the half-seeded context and
     * go on with a fresh one, so eval runs without the host's words.  The
     * value stack is set aside first: eval_env has already filled it. */
    CtValueVec saved_stack = ctx->vm.stack;
    ct_stack_init(&ctx->vm.stack);
    fflush(stderr);
    int saved_stderr = dup(STDERR_FILENO);
    int devnull = open("/dev/null", O_WRONLY | O_CLOEXEC);
    if (saved_stderr >= 0 && devnull >= 0) {
        dup2(devnull, STDERR_FILENO);
    }
    if (devnull >= 0) {
        close(devnull);
    }
    char *volatile expanded = NULL;
    jmp_buf guard;
    jmp_buf *outer_guard = g_l2_exit_guard;
    volatile bool seeded = false;
    if (setjmp(guard) == 0) {
        g_l2_exit_guard = &guard;
        expanded = expand_imports_from_source(owned_source, root_dir, &ctx->include_dirs, &visited, &spans, &line_counter);
        if (expanded && *expanded) {
            parse_tokens(&ctx->parser, expanded);
        }
        seeded = true;
    }
    g_l2_exit_guard = outer_guard;
    fflush(stderr);
    if (saved_stderr >= 0) {
        dup2(saved_stderr, STDERR_FILENO);
        close(saved_stderr);
    }

    if (seeded) {
        /* Remember which definitions came from the host program, so eval
         * calls the host's native code for them until eval'd code redefines
         * one. */
        StrMap *words = &ctx->dict.words;
        for (size_t i = 0; i < words->cap; i++) {
            Word *word = words->keys && words->keys[i] ? (Word *)words->values[i] : NULL;
            if (word && word->definition) {
                word->host_seeded = true;
                word->host_definition = word->definition;
            }
        }
        VEC_FREE(&ctx->vm.stack);
        ctx->vm.stack = saved_stack;
    } else {
        /* The abandoned context is leaked: the jump may have left any part
         * of it inconsistent, so freeing it is not safe. */
        memset(ctx, 0, sizeof(*ctx));
        l2_eval_ctx_init(ctx);
        l2_eval_ctx_prepare_parser(ctx);
        ctx->vm.stack = saved_stack;
        static bool warned = false;
        if (!warned) {
            warned = true;
            fprintf(stderr, "[warn] eval: the host program uses compile-time words the eval runtime "
                            "lacks; eval'd code runs without the host's definitions\n");
        }
    }

    for (size_t i = 0; i < spans.len; i++) {
        free(spans.data[i].path);
    }
    VEC_FREE(&spans);
    strmap_free(&visited);
    free(expanded);
    free(root_dir);
    free(owned_source);
    ctx->embedded_seeded = true;
}

static int l2_eval_inline_with_ctx(L2EvalContext *ctx, const char *source, long source_len);

static char *make_eval_workdir(void) {
    char *tmpl = str_dup("/tmp/l2eval_XXXXXX");
    int fd = mkstemp(tmpl);
    if (fd < 0) {
        fprintf(stderr, "[error] mkstemp failed: %s\n", strerror(errno));
        free(tmpl);
        return NULL;
    }
    close(fd);
    if (unlink(tmpl) != 0) {
        fprintf(stderr, "[error] unlink failed for %s: %s\n", tmpl, strerror(errno));
        free(tmpl);
        return NULL;
    }
    if (mkdir(tmpl, 0700) != 0) {
        fprintf(stderr, "[error] mkdir failed for %s: %s\n", tmpl, strerror(errno));
        free(tmpl);
        return NULL;
    }
    return tmpl;
}

static int remove_tree(const char *path) {
    struct stat st;
    if (lstat(path, &st) != 0) {
        return -1;
    }
    if (S_ISDIR(st.st_mode)) {
        DIR *dir = opendir(path);
        if (!dir) {
            return -1;
        }
        int rc = 0;
        struct dirent *ent = NULL;
        while ((ent = readdir(dir)) != NULL) {
            if (strcmp(ent->d_name, ".") == 0 || strcmp(ent->d_name, "..") == 0) {
                continue;
            }
            char *child = path_join(path, ent->d_name);
            if (remove_tree(child) != 0) {
                rc = -1;
            }
            free(child);
        }
        closedir(dir);
        if (rmdir(path) != 0) {
            rc = -1;
        }
        return rc;
    }
    return unlink(path) == 0 ? 0 : -1;
}

static void cleanup_eval_workdir(const char *work_dir) {
    if (!work_dir) {
        return;
    }
    if (!str_starts_with(work_dir, "/tmp/l2eval_")) {
        return;
    }
    (void)remove_tree(work_dir);
}

static void run_nasm(const char *asm_path, const char *obj_path, bool debug) {
    char *argv[8];
    int idx = 0;
    argv[idx++] = "nasm";
    argv[idx++] = "-f";
    argv[idx++] = "elf64";
    if (debug) {
        argv[idx++] = "-g";
        argv[idx++] = "-F";
        argv[idx++] = "dwarf";
    }
    argv[idx++] = "-o";
    argv[idx++] = (char *)obj_path;
    argv[idx++] = (char *)asm_path;
    argv[idx++] = NULL;
    run_cmd(argv);
}

static void run_linker(const char *obj_path, const char *exe_path, bool debug, StrVec *libs, bool shared, bool use_libc) {
    const char *linker = NULL;
    if (use_libc) {
        if (access("/usr/bin/cc", X_OK) == 0) {
            linker = "cc";
        } else if (access("/usr/bin/gcc", X_OK) == 0) {
            linker = "gcc";
        } else {
            fprintf(stderr, "[error] no C compiler found for libc linking\n");
            exit(1);
        }
    } else if (access("/usr/bin/ld.lld", X_OK) == 0) {
        linker = "ld.lld";
    } else if (access("/usr/bin/ld", X_OK) == 0) {
        linker = "ld";
    } else {
        fprintf(stderr, "[error] no linker found\n");
        exit(1);
    }
    StrVec argv;
    VEC_INIT(&argv);
    VEC_PUSH(&argv, str_dup((char *)linker));
    if (!use_libc && strstr(linker, "lld")) {
        VEC_PUSH(&argv, str_dup("-m"));
        VEC_PUSH(&argv, str_dup("elf_x86_64"));
    }
    if (shared) {
        VEC_PUSH(&argv, str_dup("-shared"));
    }
    VEC_PUSH(&argv, str_dup("-o"));
    VEC_PUSH(&argv, str_dup((char *)exe_path));
    VEC_PUSH(&argv, str_dup((char *)obj_path));
    if (use_libc) {
        VEC_PUSH(&argv, str_dup("-no-pie"));
    } else if (!shared && (!libs || libs->len == 0)) {
        VEC_PUSH(&argv, str_dup("-nostdlib"));
        VEC_PUSH(&argv, str_dup("-static"));
    } else if (!shared) {
        const char *candidates[] = {
            "/lib64/ld-linux-x86-64.so.2",
            "/lib/x86_64-linux-gnu/ld-linux-x86-64.so.2",
            "/lib/ld-linux-x86-64.so.2",
            "/lib/ld64.so.1"
        };
        const char *interp = NULL;
        for (size_t i = 0; i < ARRAY_LEN(candidates); i++) {
            if (access(candidates[i], R_OK) == 0) {
                interp = candidates[i];
                break;
            }
        }
        if (interp) {
            VEC_PUSH(&argv, str_dup("-dynamic-linker"));
            VEC_PUSH(&argv, str_dup(interp));
        }
    }
    if (libs) {
        for (size_t i = 0; i < libs->len; i++) {
            VEC_PUSH(&argv, str_dup(libs->data[i]));
        }
    }
    if (debug) {
        VEC_PUSH(&argv, str_dup("-g"));
    }
    VEC_PUSH(&argv, NULL);
    run_cmd(argv.data);
}

static char *read_text_file(const char *path) {
    FILE *f = fopen(path, "r");
    if (!f) {
        return NULL;
    }
    fseek(f, 0, SEEK_END);
    long size = ftell(f);
    fseek(f, 0, SEEK_SET);
    if (size < 0) {
        fclose(f);
        return NULL;
    }
    char *buf = (char *)xmalloc((size_t)size + 1);
    size_t n = fread(buf, 1, (size_t)size, f);
    buf[n] = '\0';
    fclose(f);
    return buf;
}

static bool file_exists(const char *path) {
    return access(path, R_OK) == 0;
}

static char *path_dirname(const char *path) {
    const char *slash = strrchr(path, '/');
    if (!slash) {
        return str_dup(".");
    }
    size_t len = (size_t)(slash - path);
    if (len == 0) {
        return str_dup("/");
    }
    char *out = (char *)xmalloc(len + 1);
    memcpy(out, path, len);
    out[len] = '\0';
    return out;
}

static char *path_basename(const char *path) {
    if (!path) {
        return str_dup("");
    }
    const char *slash = strrchr(path, '/');
    if (!slash || !slash[1]) {
        return str_dup(path);
    }
    return str_dup(slash + 1);
}

static char *path_join(const char *a, const char *b) {
    if (!a || !*a) {
        return str_dup(b);
    }
    if (!b || !*b) {
        return str_dup(a);
    }
    size_t len_a = strlen(a);
    bool has_sep = a[len_a - 1] == '/';
    return str_printf("%s%s%s", a, has_sep ? "" : "/", b);
}

#if defined(__GNUC__)
extern const unsigned char l2_source_embed[] __attribute__((weak));
extern const unsigned long long l2_source_embed_len __attribute__((weak));
#else
extern const unsigned char l2_source_embed[];
extern const unsigned long long l2_source_embed_len;
#endif

static const unsigned char *l2_eval_get_embedded_source(size_t *out_len) {
    if (out_len) {
        *out_len = 0;
    }

    if (g_l2_source_embed_ptr && g_l2_source_embed_len > 0) {
        if (out_len) {
            *out_len = g_l2_source_embed_len;
        }
        return g_l2_source_embed_ptr;
    }

    if (&l2_source_embed_len == NULL || &l2_source_embed == NULL) {
        return NULL;
    }
    size_t len = (size_t)l2_source_embed_len;
    if (len == 0) {
        return NULL;
    }
    if (out_len) {
        *out_len = len;
    }
    return l2_source_embed;
}

static void rstrip_inplace(char *text) {
    if (!text) {
        return;
    }
    size_t len = strlen(text);
    while (len > 0 && isspace((unsigned char)text[len - 1])) {
        text[--len] = '\0';
    }
}

static bool source_token_equals(const char *source, size_t start, size_t end, const char *text) {
    size_t text_len = strlen(text);
    return (end >= start) && (end - start == text_len) && memcmp(source + start, text, text_len) == 0;
}

static bool source_next_token(const char *source, size_t source_len, size_t *cursor, size_t *start_out, size_t *end_out) {
    size_t pos = *cursor;
    while (pos < source_len) {
        unsigned char ch = (unsigned char)source[pos];
        if (isspace(ch)) {
            pos++;
            continue;
        }
        if (ch == '#') {
            while (pos < source_len && source[pos] != '\n') {
                pos++;
            }
            continue;
        }
        break;
    }
    if (pos >= source_len) {
        *cursor = pos;
        return false;
    }

    size_t start = pos;
    char ch = source[pos];
    if (ch == '"') {
        pos++;
        while (pos < source_len) {
            if (source[pos] == '\\' && pos + 1 < source_len) {
                pos += 2;
                continue;
            }
            if (source[pos] == '"') {
                pos++;
                break;
            }
            pos++;
        }
    } else if (ch == '(' || ch == ')' || ch == '{' || ch == '}' || ch == '[' || ch == ']' || ch == ';') {
        pos++;
    } else {
        while (pos < source_len) {
            ch = source[pos];
            if (isspace((unsigned char)ch) || ch == '#' || ch == '(' || ch == ')' || ch == '{' || ch == '}' || ch == '[' || ch == ']' || ch == ';') {
                break;
            }
            pos++;
        }
    }

    *cursor = pos;
    *start_out = start;
    *end_out = pos;
    return true;
}

static char *trim_definition_source_text(char *text) {
    if (!text) {
        return NULL;
    }
    rstrip_inplace(text);
    return text;
}

static char *copy_embedded_source_slice(size_t start, size_t end, long *out_len) {
    if (out_len) {
        *out_len = 0;
    }
    size_t source_len = 0;
    const unsigned char *embed_source = l2_eval_get_embedded_source(&source_len);
    if (!embed_source) {
        return NULL;
    }
    if (source_len == 0 || start >= end || end > source_len) {
        return NULL;
    }
    char *copy = (char *)xmalloc((end - start) + 1);
    memcpy(copy, embed_source + start, end - start);
    copy[end - start] = '\0';
    trim_definition_source_text(copy);
    if (out_len) {
        *out_len = (long)strlen(copy);
    }
    return copy;
}

static const char *find_embedded_definition_source(const char *func_name, long *out_len) {
    if (out_len) {
        *out_len = 0;
    }
    if (!func_name || !*func_name) {
        return NULL;
    }

    size_t source_len = 0;
    const unsigned char *embed_source = l2_eval_get_embedded_source(&source_len);
    if (!embed_source) {
        return NULL;
    }

    const char *source = (const char *)embed_source;
    if (source_len == 0) {
        return NULL;
    }

    char *best_copy = NULL;
    long best_len = 0;

    size_t cursor = 0;
    while (true) {
        size_t start = 0;
        size_t end = 0;
        if (!source_next_token(source, source_len, &cursor, &start, &end)) {
            break;
        }
        if (!source_token_equals(source, start, end, "word")) {
            continue;
        }

        size_t name_start = 0;
        size_t name_end = 0;
        if (!source_next_token(source, source_len, &cursor, &name_start, &name_end)) {
            break;
        }
        if (!source_token_equals(source, name_start, name_end, func_name)) {
            continue;
        }

        size_t body_start = start;
        size_t depth = 0;
        while (true) {
            size_t body_tok_start = 0;
            size_t body_tok_end = 0;
            if (!source_next_token(source, source_len, &cursor, &body_tok_start, &body_tok_end)) {
                break;
            }
            if (source_token_equals(source, body_tok_start, body_tok_end, "if") ||
                source_token_equals(source, body_tok_start, body_tok_end, "for") ||
                source_token_equals(source, body_tok_start, body_tok_end, "while") ||
                source_token_equals(source, body_tok_start, body_tok_end, "with")) {
                depth++;
                continue;
            }
            if (source_token_equals(source, body_tok_start, body_tok_end, "end")) {
                if (depth == 0) {
                    free(best_copy);
                    best_copy = copy_embedded_source_slice(body_start, body_tok_end, &best_len);
                    goto next_definition_word;
                }
                depth--;
            }
        }

next_definition_word:
        continue;
    }

    cursor = 0;
    while (true) {
        size_t start = 0;
        size_t end = 0;
        if (!source_next_token(source, source_len, &cursor, &start, &end)) {
            break;
        }
        if (!source_token_equals(source, start, end, ":asm")) {
            continue;
        }

        size_t name_start = 0;
        size_t name_end = 0;
        if (!source_next_token(source, source_len, &cursor, &name_start, &name_end)) {
            break;
        }
        if (!source_token_equals(source, name_start, name_end, func_name)) {
            continue;
        }

        size_t body_start = start;
        size_t brace_depth = 0;
        while (true) {
            size_t body_tok_start = 0;
            size_t body_tok_end = 0;
            if (!source_next_token(source, source_len, &cursor, &body_tok_start, &body_tok_end)) {
                break;
            }
            if (source_token_equals(source, body_tok_start, body_tok_end, "{")) {
                brace_depth++;
                continue;
            }
            if (source_token_equals(source, body_tok_start, body_tok_end, "}")) {
                if (brace_depth == 0) {
                    free(best_copy);
                    best_copy = copy_embedded_source_slice(body_start, body_tok_end, &best_len);
                    goto next_definition_asm;
                }
                brace_depth--;
            }
        }

next_definition_asm:
        continue;
    }

    if (best_copy && out_len) {
        *out_len = best_len;
    }
    return best_copy;
}

#if defined(__GNUC__)
extern const unsigned long long l2_source_catalog[] __attribute__((weak));
#else
extern const unsigned long long l2_source_catalog[];
#endif

/* Embedded selected-definition sources (--source-embed): exact-name lookup
 * in the compiler's catalog of final selected definitions (a count, then
 * name ptr, name bytes, source ptr, source bytes per record).  Returns NULL
 * and *out_len = 0 when the name has no selected definition with retained
 * source or no catalog was embedded; it never scans the program text. */
const char *l2_source_catalog_lookup(const char *name, long name_len, long *out_len) {
    if (out_len) {
        *out_len = 0;
    }
    if (&l2_source_catalog == NULL || l2_source_catalog == NULL || name == NULL || name_len < 0) {
        return NULL;
    }
    unsigned long long count = l2_source_catalog[0];
    const unsigned long long *record = l2_source_catalog + 1;
    for (unsigned long long i = 0; i < count; i++, record += 4) {
        if ((long)record[1] == name_len && memcmp((const char *)(uintptr_t)record[0], name, (size_t)name_len) == 0) {
            if (out_len) {
                *out_len = (long)record[3];
            }
            return (const char *)(uintptr_t)record[2];
        }
    }
    return NULL;
}

static bool l2_eval_token_candidate(const char *token) {
    if (!token || !*token) {
        return false;
    }
    if (token[0] == '"') {
        return false;
    }
    if (strlen(token) == 1 && strchr("(){}[];:+-*/%<>=!&|^~,", token[0]) != NULL) {
        return false;
    }

    int64_t parsed = 0;
    if (try_parse_int(token, &parsed)) {
        return false;
    }

    static const char *keywords[] = {
        "word", "end", ":asm", "if", "else", "for", "while", "with", "begin",
        "do", "ret", "return", "extern", "priority", "compile-time", "immediate",
        "runtime", "runtime-only", "inline", "struct", "cstruct", "macro",
        "import", "include", "bss", "list", "var", "const"
    };
    for (size_t i = 0; i < sizeof(keywords) / sizeof(keywords[0]); i++) {
        if (strcmp(token, keywords[i]) == 0) {
            return false;
        }
    }

    return true;
}

static bool l2_eval_strvec_contains(const StrVec *vec, const char *value) {
    if (!vec || !value) {
        return false;
    }
    for (size_t i = 0; i < vec->len; i++) {
        if (strcmp(vec->data[i], value) == 0) {
            return true;
        }
    }
    return false;
}

static void l2_eval_preload_word_from_embedded(
    L2EvalContext *ctx,
    const char *word_name,
    StrVec *visited,
    int depth
) {
    if (!ctx || !word_name || !*word_name || depth > 64) {
        return;
    }
    if (l2_eval_strvec_contains(visited, word_name)) {
        return;
    }
    VEC_PUSH(visited, str_dup(word_name));

    /* Already the host's own definition, read when the host program was
     * seeded: parsing it again would make it look like eval's own word, and
     * eval would interpret it instead of calling the host's code. */
    Word *existing = dictionary_lookup(&ctx->dict, word_name);
    if (existing && existing->host_seeded && existing->definition == existing->host_definition) {
        return;
    }

    long def_len = 0;
    const char *def_src = find_embedded_definition_source(word_name, &def_len);
    if (!def_src || def_len <= 0) {
        return;
    }

    size_t cursor = 0;
    size_t source_len = (size_t)def_len;
    while (true) {
        size_t tok_start = 0;
        size_t tok_end = 0;
        if (!source_next_token(def_src, source_len, &cursor, &tok_start, &tok_end)) {
            break;
        }
        size_t tok_len = tok_end - tok_start;
        char *token = (char *)xmalloc(tok_len + 1);
        memcpy(token, def_src + tok_start, tok_len);
        token[tok_len] = '\0';

        if (l2_eval_token_candidate(token) && !dictionary_lookup(&ctx->dict, token)) {
            l2_eval_preload_word_from_embedded(ctx, token, visited, depth + 1);
        }
        free(token);
    }

    parse_tokens(&ctx->parser, def_src);
}

static void l2_eval_preload_eval_dependencies(L2EvalContext *ctx, const char *source) {
    if (!ctx || !source) {
        return;
    }
    size_t embed_len = 0;
    if (!l2_eval_get_embedded_source(&embed_len) || embed_len == 0) {
        return;
    }

    StrVec visited;
    VEC_INIT(&visited);

    size_t cursor = 0;
    size_t source_len = strlen(source);
    while (true) {
        size_t tok_start = 0;
        size_t tok_end = 0;
        if (!source_next_token(source, source_len, &cursor, &tok_start, &tok_end)) {
            break;
        }

        size_t tok_len = tok_end - tok_start;
        char *token = (char *)xmalloc(tok_len + 1);
        memcpy(token, source + tok_start, tok_len);
        token[tok_len] = '\0';

        if (l2_eval_token_candidate(token)) {
            l2_eval_preload_word_from_embedded(ctx, token, &visited, 0);
        }
        free(token);
    }

    for (size_t i = 0; i < visited.len; i++) {
        free(visited.data[i]);
    }
    VEC_FREE(&visited);
}

static char *l2_default_root_dir(void) {
    const char *env_root = getenv("L2_ROOT");
    if (env_root && env_root[0] != '\0') {
        return str_dup(env_root);
    }
#ifdef L2_SOURCE_ROOT
    if (L2_SOURCE_ROOT[0] != '\0') {
        return str_dup(L2_SOURCE_ROOT);
    }
#endif
    if (__FILE__[0] == '/') {
        return path_dirname(__FILE__);
    }
    char cwd[PATH_MAX];
    if (getcwd(cwd, sizeof(cwd)) != NULL) {
        return str_dup(cwd);
    }
    return str_dup(".");
}

static char *resolve_import(const char *base_dir, const char *import_path, StrVec *include_dirs) {
    if (!import_path || !*import_path) {
        return NULL;
    }
    if (import_path[0] == '/') {
        return file_exists(import_path) ? str_dup(import_path) : NULL;
    }
    if (base_dir) {
        char *candidate = path_join(base_dir, import_path);
        if (file_exists(candidate)) {
            return candidate;
        }
        free(candidate);
    }
    if (include_dirs) {
        for (size_t i = 0; i < include_dirs->len; i++) {
            char *candidate = path_join(include_dirs->data[i], import_path);
            if (file_exists(candidate)) {
                return candidate;
            }
            free(candidate);
        }
    }
    return NULL;
}

/* A growing text buffer. */
typedef struct { char *data; size_t len, cap; } CBuf;

static void cbuf_putn(CBuf *b, const char *s, size_t n) {
    if (b->len + n + 1 > b->cap) {
        b->cap = (b->len + n + 1) * 2;
        b->data = (char *)xrealloc(b->data, b->cap);
    }
    memcpy(b->data + b->len, s, n);
    b->len += n;
    b->data[b->len] = '\0';
}
static void cbuf_puts(CBuf *b, const char *s) { cbuf_putn(b, s, strlen(s)); }

/* ---- Custom frontends ----------------------------------------------------- *
 * As the Python compiler: a file whose first nonblank line is
 * `frontend "impl.sl" [entry]` is read by the entry word (frontend-parse by
 * default) of the implementation file: [*, text | path] -> [* | tokens].
 * Import expansion leaves a marker line for the file; the parser runs the
 * frontend there (loading the implementation once) and reads its tokens as
 * they are.  In a frontend's output, `import "path"` imports a file, which
 * uses the same frontend unless it names its own. */

typedef struct {
    char *path;         /* the file */
    char *text;         /* its whole text */
    char *impl;         /* the implementation file */
    char *entry;
    Token header;       /* where the frontend was selected */
} FrontendUnit;

static FrontendUnit *g_fe_units;
static size_t g_fe_unit_len, g_fe_unit_cap;
/* The files imported by the compilation running (frontend output imports
 * and implementations are loaded while parsing), and its include path. */
static StrMap g_l2_imports_seen;
static bool g_l2_imports_seen_ready;
static StrVec *g_l2_include_dirs;

static void l2_imports_seen_reset(StrVec *include_dirs) {
    if (g_l2_imports_seen_ready) strmap_free(&g_l2_imports_seen);
    strmap_init(&g_l2_imports_seen);
    g_l2_imports_seen_ready = true;
    g_l2_include_dirs = include_dirs;
}

static bool l2_import_seen(const char *path) {
    if (!g_l2_imports_seen_ready) l2_imports_seen_reset(g_l2_include_dirs);
    if (strmap_has(&g_l2_imports_seen, path)) return true;
    strmap_set(&g_l2_imports_seen, path, (void *)1);
    return false;
}

static void frontend_header_error(const char *path, int line, const char *message) {
    fprintf(stderr, "[error] [frontend-header-invalid] %s:%d: %s\n", path, line, message);
    exit(1);
}

/* The header of `text`, if it has one: implementation path, entry name and
 * the header's place (a token over `frontend`). */
static bool frontend_header(const char *text, const char *path, char **impl, char **entry, Token *at) {
    const char *p = text;
    int line = 1;
    for (;;) {
        const char *e = p;
        while (*e && *e != '\n' && isspace((unsigned char)*e)) e++;
        if (*e == '\n') { p = e + 1; line++; continue; }
        p = e;
        break;
    }
    if (strncmp(p, "frontend", 8) != 0) return false;
    char next = p[8];
    if (!(next == '\0' || next == '"' || next == '#' || isspace((unsigned char)next))) return false;
    /* The line's words: `frontend`, a string, an entry; a # comment ends it. */
    const char *q = p + 8;
    char *words[4] = {0};
    bool quoted[4] = {0};
    int count = 1;
    for (;;) {
        while (*q == ' ' || *q == '\t' || *q == '\r') q++;
        if (!*q || *q == '\n' || *q == '#') break;
        if (count >= 4) { count++; break; }
        if (*q == '"') {
            const char *s0 = ++q;
            CBuf b = {0};
            cbuf_puts(&b, "");
            while (*q && *q != '"' && *q != '\n') {
                if (*q == '\\' && q[1]) q++;
                cbuf_putn(&b, q, 1);
                q++;
            }
            (void)s0;
            if (*q != '"') frontend_header_error(path, line, "unterminated string in the frontend header");
            q++;
            words[count] = b.data;
            quoted[count] = true;
        } else if (strchr("(){};,[]", *q)) {
            words[count] = ct_strndup(q, 1);
            q++;
        } else {
            const char *s0 = q;
            while (*q && !isspace((unsigned char)*q) && !strchr("(){};,[]\"", *q)) q++;
            words[count] = ct_strndup(s0, (size_t)(q - s0));
        }
        count++;
    }
    if (count < 2 || count > 3) frontend_header_error(path, line, "expected: frontend \"path\" [entry]");
    if (!quoted[1]) frontend_header_error(path, line, "the frontend path must be a string literal");
    if (!words[1][0]) frontend_header_error(path, line, "the frontend path must not be empty");
    *impl = words[1];
    if (count == 3) {
        const char *w = words[2];
        if (quoted[2] || !(isalpha((unsigned char)w[0]) || w[0] == '_' || (unsigned char)w[0] >= 0x80)) {
            frontend_header_error(path, line, "the frontend entry must be an identifier");
        }
        *entry = words[2];
    } else {
        *entry = str_dup("frontend-parse");
    }
    Token tok = {0};
    tok.lexeme = str_dup("frontend");
    tok.line = line;
    tok.column = 0;
    tok.src = text;
    tok.src_path = path;
    tok.start = (int)(p - text);
    tok.end = tok.start + 8;
    *at = tok;
    return true;
}

/* A unit for `path` read with impl/entry (selected at `at`). */
static size_t frontend_unit_add(const char *path, char *text, char *impl, char *entry, Token at) {
    if (g_fe_unit_len == g_fe_unit_cap) {
        g_fe_unit_cap = g_fe_unit_cap ? g_fe_unit_cap * 2 : 8;
        g_fe_units = (FrontendUnit *)xrealloc(g_fe_units, g_fe_unit_cap * sizeof(FrontendUnit));
    }
    g_fe_units[g_fe_unit_len] = (FrontendUnit){str_dup(path), text, impl, entry, at};
    return g_fe_unit_len++;
}

static char *resolve_import(const char *base_dir, const char *import_path, StrVec *include_dirs);
static void import_emit_segment(StrVec *parts, const char *text, size_t from, size_t to, const char *span_path,
                                int local_line, FileSpanVec *spans, int *line_counter);

/* The text standing for a file with a frontend header (NULL without one):
 * a marker line the parser expands. */
static char *frontend_marker(const char *content, const char *path, StrVec *include_dirs, FileSpanVec *spans,
                             int *line_counter) {
    char *impl = NULL, *entry = NULL;
    Token at;
    if (!frontend_header(content, path, &impl, &entry, &at)) return NULL;
    char *dir = path_dirname(path[0] == '<' ? "." : path);
    char *resolved = resolve_import(dir, impl, include_dirs);
    free(dir);
    if (!resolved) {
        fprintf(stderr, "[error] [frontend-implementation-unavailable] frontend implementation '%s' not found for "
                        "%s:%d\n", impl, path, at.line);
        exit(1);
    }
    char *text = str_dup(content);
    at.src = text;
    size_t index = frontend_unit_add(path, text, resolved, entry, at);
    free(impl);
    char *line = str_printf("\001frontend-unit %zu\n", index);
    StrVec parts;
    VEC_INIT(&parts);
    import_emit_segment(&parts, line, 0, strlen(line), path, at.line, spans, line_counter);
    free(line);
    char *out = parts.len ? parts.data[0] : str_dup("");
    VEC_FREE(&parts);
    return out;
}

static bool import_is_separator(char c) {
    return c == '(' || c == ')' || c == '{' || c == '}' || c == ';' || c == ',' || c == '[' || c == ']';
}

/* Reads an import path token at text[*pos]: a "quoted" path (for paths with
 * spaces; \" and \\ are escapes) or a bare one, up to whitespace.  Returns
 * the path, or NULL when there is none. */
static char *import_read_path(const char *text, size_t n, size_t *pos) {
    size_t i = *pos;
    if (i >= n) {
        return NULL;
    }
    if (text[i] == '"') {
        i++;
        size_t cap = 64, len = 0;
        char *out = (char *)xmalloc(cap);
        while (i < n && text[i] != '"') {
            char c = text[i];
            if (c == '\\' && i + 1 < n) {
                c = text[++i];
            }
            if (len + 2 > cap) {
                cap *= 2;
                out = (char *)realloc(out, cap);
            }
            out[len++] = c;
            i++;
        }
        if (i >= n) {
            free(out);
            return NULL;
        }
        out[len] = '\0';
        *pos = i + 1;
        return out;
    }
    size_t start = i;
    while (i < n && !isspace((unsigned char)text[i])) {
        i++;
    }
    if (i == start) {
        return NULL;
    }
    char *out = (char *)xmalloc(i - start + 1);
    memcpy(out, text + start, i - start);
    out[i - start] = '\0';
    *pos = i;
    return out;
}

/* Appends text[from, to) (starting at local line `local_line` of span_path)
 * to the output, recording its file span.  The output always ends with a
 * newline afterwards. */
static void import_emit_segment(StrVec *parts, const char *text, size_t from, size_t to, const char *span_path,
                                int local_line, FileSpanVec *spans, int *line_counter) {
    if (to <= from) {
        return;
    }
    FileSpan span = {0};
    span.path = str_dup(span_path);
    span.start_line = *line_counter;
    span.local_start_line = local_line;
    char *piece = (char *)xmalloc(to - from + 2);
    memcpy(piece, text + from, to - from);
    size_t len = to - from;
    for (size_t k = 0; k < len; k++) {
        if (piece[k] == '\n') {
            (*line_counter)++;
        }
    }
    if (piece[len - 1] != '\n') {
        piece[len++] = '\n';
        (*line_counter)++;
    }
    piece[len] = '\0';
    VEC_PUSH(parts, piece);
    span.end_line = *line_counter;
    VEC_PUSH(spans, span);
}

static char *expand_imports(const char *path, StrVec *include_dirs, StrMap *visited, FileSpanVec *spans, int *line_counter);
static char *expand_imports_aliased(const char *path, const char *alias, StrVec *include_dirs, StrMap *visited,
                                    FileSpanVec *spans, int *line_counter);

/* Symbols set by `define NAME` lines, for ifdef / ifndef. */
static StrMap g_pp_defines;
static bool g_pp_defines_ready = false;

/* Forgets the defines: each eval and each compile starts with none (then
 * the CLI's -D names). */
static void pp_defines_reset(void) {
    if (g_pp_defines_ready) {
        strmap_free(&g_pp_defines);
    }
    strmap_init(&g_pp_defines);
    g_pp_defines_ready = true;
}

static void pp_define(const char *name) {
    if (!g_pp_defines_ready) {
        pp_defines_reset();
    }
    strmap_set(&g_pp_defines, name, (void *)1);
}

static bool pp_defined(const char *name) {
    return g_pp_defines_ready && strmap_has(&g_pp_defines, name);
}

/* The word after a directive on its line, or NULL. */
static char *pp_directive_arg(const char *text, size_t n, size_t pos) {
    while (pos < n && (text[pos] == ' ' || text[pos] == '\t')) pos++;
    size_t start = pos;
    while (pos < n && !isspace((unsigned char)text[pos]) && text[pos] != '#') pos++;
    if (pos == start) return NULL;
    char *arg = (char *)xmalloc(pos - start + 1);
    memcpy(arg, text + start, pos - start);
    arg[pos - start] = '\0';
    return arg;
}

/* Expands `import PATH` wherever it appears as a token (not inside a
 * string, comment, character literal or backtick quotation): the file's
 * text, itself expanded, takes its place.  A file is included once.
 *
 * Lines starting with `ifdef NAME`, `ifndef NAME`, `elsedef`, `endif` and
 * `define NAME` are conditional compilation, as in the Python compiler: the
 * lines of an inactive branch are left out (imports in them too). */
/* A `flags "..."` line: its -I/--include paths (relative to the file's
 * directory) join the include path; link flags are left to the program
 * build, as eval runs in a process that is already linked. */
static void import_apply_flags(const char *args, size_t len, const char *base_dir, StrVec *include_dirs,
                               const char *span_path, int line) {
    StrVec words;
    VEC_INIT(&words);
    /* Shell-style words; a quoted bundle is split again into its words. */
    for (int pass = 0; pass < 2; pass++) {
        StrVec next;
        VEC_INIT(&next);
        const char *p = pass == 0 ? args : NULL;
        size_t sources = pass == 0 ? 1 : words.len;
        for (size_t s = 0; s < sources; s++) {
            const char *src = pass == 0 ? p : words.data[s];
            size_t n = pass == 0 ? len : strlen(src);
            size_t k = 0;
            while (k < n) {
                while (k < n && isspace((unsigned char)src[k])) k++;
                if (k >= n) break;
                char *w = (char *)xmalloc(n + 1);
                size_t wl = 0;
                while (k < n && !isspace((unsigned char)src[k])) {
                    char c = src[k];
                    if (c == '"' || c == '\'') {
                        k++;
                        while (k < n && src[k] != c) w[wl++] = src[k++];
                        if (k < n) k++;
                        continue;
                    }
                    if (c == '#' && wl == 0) { k = n; break; }
                    w[wl++] = c;
                    k++;
                }
                w[wl] = '\0';
                if (wl) VEC_PUSH(&next, w); else free(w);
            }
        }
        if (pass == 0) {
            if (next.len != 1) {
                fprintf(stderr, "[error] %s:%d: flags directive expects a single quoted string\n", span_path, line);
                exit(1);
            }
        }
        for (size_t s = 0; s < words.len; s++) free(words.data[s]);
        VEC_FREE(&words);
        words = next;
    }
    for (size_t k = 0; k < words.len; k++) {
        const char *w = words.data[k];
        const char *dir = NULL;
        if ((strcmp(w, "-I") == 0 || strcmp(w, "--include") == 0) && k + 1 < words.len) dir = words.data[++k];
        else if (strncmp(w, "-I", 2) == 0) dir = w + 2;
        else if (strncmp(w, "--include=", 10) == 0) dir = w + 10;
        if (dir && include_dirs) {
            char *full = dir[0] == '/' || !base_dir ? str_dup(dir) : path_join(base_dir, dir);
            VEC_PUSH(include_dirs, full);
        }
    }
    for (size_t s = 0; s < words.len; s++) free(words.data[s]);
    VEC_FREE(&words);
}

/* ---- Import aliases ------------------------------------------------------ *
 * `import "x.sl" as m` / `cimport "x.h" as m`, as the Python compiler: the
 * names the imported text defines become `m.NAME` (its references to them
 * too, `&NAME` pointers included); names it uses from elsewhere stay.  The
 * text is read with L2's lexical rules: strings, char literals and comments
 * are left alone. */

typedef struct { size_t start, end; bool name; int line; } AliasTok;

static bool alias_separator(char c) { return c && strchr("(){};,[]", c) != NULL; }

static AliasTok *alias_lex(const char *text, size_t *count) {
    size_t n = strlen(text), len = 0, cap = 64;
    AliasTok *out = (AliasTok *)xmalloc(cap * sizeof(AliasTok));
    int line = 1;
    for (size_t i = 0; i < n;) {
        char c = text[i];
        if (c == '\n') { line++; i++; continue; }
        if (isspace((unsigned char)c)) { i++; continue; }
        if (c == '#') { while (i < n && text[i] != '\n') i++; continue; }
        if (len == cap) { cap *= 2; out = (AliasTok *)xrealloc(out, cap * sizeof(AliasTok)); }
        if (alias_separator(c)) {
            out[len++] = (AliasTok){i, i + 1, false, line};
            i++;
            continue;
        }
        if (c == '"' || c == '\'') {
            size_t j = i + 1;
            while (j < n && text[j] != c && text[j] != '\n') j += text[j] == '\\' ? 2 : 1;
            if (j > n) j = n;
            j = j < n ? j + 1 : n;
            out[len++] = (AliasTok){i, j, false, line};
            i = j;
            continue;
        }
        size_t j = i;
        while (j < n && !isspace((unsigned char)text[j]) && !alias_separator(text[j]) && text[j] != '"'
               && text[j] != '\'') j++;
        out[len++] = (AliasTok){i, j, true, line};
        i = j;
    }
    *count = len;
    return out;
}

static bool alias_tok_is(const char *text, AliasTok *t, const char *word) {
    size_t l = strlen(word);
    return t->end - t->start == l && memcmp(text + t->start, word, l) == 0;
}

/* The names the text defines (the word after a defining word; for extern,
 * the word before the `(` of a C signature on its line, else the word after
 * it), and the struct names whose generated words are `NAME.field...`. */
static void alias_names(const char *text, StrMap *names, StrMap *prefixes) {
    static const char *const defining[] = {"word", ":asm", ":py", "macro", "const", "struct", "cstruct", "global",
                                           "sized_global", NULL};
    strmap_init(names);
    strmap_init(prefixes);
    size_t n = 0;
    AliasTok *toks = alias_lex(text, &n);
    for (size_t k = 0; k < n; k++) {
        if (!toks[k].name) continue;
        bool def = false, is_struct = false;
        for (size_t d = 0; defining[d]; d++) {
            if (alias_tok_is(text, &toks[k], defining[d])) {
                def = true;
                is_struct = d == 5 || d == 6;
            }
        }
        if (def) {
            if (k + 1 < n && toks[k + 1].name) {
                char *name = ct_strndup(text + toks[k + 1].start, toks[k + 1].end - toks[k + 1].start);
                strmap_set(names, name, (void *)1);
                if (is_struct) strmap_set(prefixes, name, (void *)1);
                free(name);
            }
        } else if (alias_tok_is(text, &toks[k], "extern")) {
            const AliasTok *found = NULL;
            for (size_t m = k + 1; m < n && toks[m].line == toks[k].line; m++) {
                if (alias_tok_is(text, &toks[m], "(")) {
                    if (m - 1 > k && toks[m - 1].name) found = &toks[m - 1];
                    break;
                }
            }
            if (!found && k + 1 < n && toks[k + 1].name) found = &toks[k + 1];
            if (found) {
                char *name = ct_strndup(text + found->start, found->end - found->start);
                strmap_set(names, name, (void *)1);
                free(name);
            }
        }
    }
    free(toks);
}

/* `text` with the names it defines, and its references to them, as
 * alias.NAME (a new string). */
static char *alias_rename_text(const char *text, const char *alias) {
    StrMap names, prefixes;
    alias_names(text, &names, &prefixes);
    size_t n = 0;
    AliasTok *toks = alias_lex(text, &n);
    CBuf out = {0};
    cbuf_puts(&out, "");
    size_t last = 0;
    for (size_t k = 0; k < n; k++) {
        if (!toks[k].name) continue;
        const char *w = text + toks[k].start;
        size_t wl = toks[k].end - toks[k].start;
        bool amp = wl > 1 && w[0] == '&';
        const char *core = amp ? w + 1 : w;
        size_t cl = amp ? wl - 1 : wl;
        char *word = ct_strndup(core, cl);
        bool hit = strmap_has(&names, word);
        if (!hit) {
            for (size_t i = 0; i < prefixes.cap && !hit; i++) {
                const char *p = prefixes.keys[i];
                if (!p || !prefixes.values[i]) continue;
                size_t pl = strlen(p);
                if (cl > pl + 1 && strncmp(word, p, pl) == 0 && word[pl] == '.') hit = true;
            }
        }
        if (hit) {
            cbuf_putn(&out, text + last, toks[k].start - last);
            if (amp) cbuf_puts(&out, "&");
            cbuf_puts(&out, alias);
            cbuf_puts(&out, ".");
            cbuf_puts(&out, word);
            last = toks[k].end;
        }
        free(word);
    }
    cbuf_puts(&out, text + last);
    free(toks);
    strmap_free(&names);
    strmap_free(&prefixes);
    return out.data;
}

/* `as NAME` after an import's path, on its line: the alias (NULL without
 * one); *pos moves past it. */
static char *import_read_alias(const char *text, size_t n, size_t *pos) {
    size_t p = *pos;
    while (p < n && (text[p] == ' ' || text[p] == '\t')) p++;
    if (p + 2 >= n || text[p] != 'a' || text[p + 1] != 's' || !(text[p + 2] == ' ' || text[p + 2] == '\t')) return NULL;
    p += 2;
    while (p < n && (text[p] == ' ' || text[p] == '\t')) p++;
    size_t s0 = p;
    if (p < n && (isalpha((unsigned char)text[p]) || text[p] == '_')) {
        while (p < n && (isalnum((unsigned char)text[p]) || text[p] == '_' || text[p] == '-')) p++;
    }
    if (p == s0) {
        fprintf(stderr, "[error] [import-malformed] an import alias must be a name\n");
        exit(1);
    }
    *pos = p;
    return ct_strndup(text + s0, p - s0);
}

/* The C symbol of extern `name`: an aliased extern (c.abs) calls the
 * function after the last dot. */
static const char *extern_symbol(const char *name) {
    const char *dot = strrchr(name, '.');
    return dot ? dot + 1 : name;
}

/* ---- cimport: C header declarations as L2 ------------------------------ *
 * As the Python compiler: the header (run through `cc -E` when there is
 * one) gives `extern RET NAME(PARAMS)` lines for its function declarations
 * and `cstruct NAME cfield FIELD TYPE ... end` lines for its structs. */


static bool c_word_char(char c) { return isalnum((unsigned char)c) || c == '_'; }

static bool c_identifier(const char *s, size_t n) {
    if (!n || !(isalpha((unsigned char)s[0]) || s[0] == '_')) return false;
    for (size_t i = 1; i < n; i++) if (!c_word_char(s[i])) return false;
    return true;
}

/* Comments removed, then lines starting with `#` (only at a line's start:
 * `directive_lines`) or every `#...` to the end of its line, joined
 * continuation lines, whitespace collapsed to single spaces. */
static char *c_header_clean(const char *text, bool directive_lines) {
    CBuf b = {0};
    cbuf_puts(&b, "");
    size_t n = strlen(text);
    bool line_start = true;
    for (size_t i = 0; i < n;) {
        if (text[i] == '/' && i + 1 < n && text[i + 1] == '*') {
            const char *end = strstr(text + i + 2, "*/");
            i = end ? (size_t)(end - text) + 2 : n;
            cbuf_puts(&b, " ");
            continue;
        }
        if (text[i] == '/' && i + 1 < n && text[i + 1] == '/') {
            while (i < n && text[i] != '\n') i++;
            continue;
        }
        if (text[i] == '#' && (!directive_lines || line_start)) {
            while (i < n && text[i] != '\n') i++;
            continue;
        }
        if (text[i] == '\\' && i + 1 < n && text[i + 1] == '\n') {
            cbuf_puts(&b, " ");
            i += 2;
            continue;
        }
        if (text[i] == '\n') line_start = true;
        else if (!isspace((unsigned char)text[i])) line_start = false;
        cbuf_putn(&b, text + i, 1);
        i++;
    }
    /* Collapse whitespace. */
    CBuf out = {0};
    cbuf_puts(&out, "");
    bool space = false;
    for (size_t i = 0; i < b.len; i++) {
        if (isspace((unsigned char)b.data[i])) {
            space = true;
            continue;
        }
        if (space && out.len) cbuf_puts(&out, " ");
        space = false;
        cbuf_putn(&out, b.data + i, 1);
    }
    if (space) cbuf_puts(&out, " ");
    free(b.data);
    return out.data;
}

static char *c_trim_dup(const char *s, size_t n);

/* The typedefs of collapsed header text, as the Python compiler reads
 * them: `typedef TYPE NAME;` (TYPE words and stars), `typedef struct ...
 * {...} NAME;` (struct NAME) and `typedef R (*NAME)(...);` (void *). */
static void c_header_typedefs(const char *text, StrMap *out) {
    strmap_init(out);
    size_t n = strlen(text);
    for (const char *t = strstr(text, "typedef "); t; t = strstr(t + 1, "typedef ")) {
        const char *semi = strchr(t, ';');
        if (!semi) break;
        const char *body = t + 8;
        /* A struct body holds `;`s: the typedef ends after its `}`. */
        const char *brace = strchr(body, '{');
        if (brace && brace < semi && (!strncmp(body, "struct", 6) || !strncmp(body, "union", 5))) {
            const char *close = strchr(brace + 1, '}');
            const char *inner = strchr(brace + 1, '{');
            if (close && (!inner || inner > close)) {
                const char *after = strchr(close, ';');
                if (after) semi = after;
            }
        }
        size_t len = (size_t)(semi - body);
        char *decl = ct_strndup(body, len);
        char *d = decl;
        size_t dl = strlen(d);
        while (dl && d[dl - 1] == ' ') d[--dl] = '\0';
        bool has_brace = strchr(d, '{') != NULL, has_paren = strchr(d, '(') != NULL;
        if ((strncmp(d, "struct", 6) == 0 || strncmp(d, "union", 5) == 0) && has_brace) {
            /* typedef struct [tag] { fields } NAME; (no nested braces) */
            const char *open = strchr(d, '{');
            const char *close = strchr(open + 1, '}');
            bool nested = memchr(open + 1, '{', (size_t)(close ? close - open - 1 : 0)) != NULL;
            if (close && !nested && !strchr(close + 1, '{')) {
                const char *nm = close + 1;
                while (*nm == ' ') nm++;
                size_t nl = 0;
                while (c_word_char(nm[nl])) nl++;
                const char *rest = nm + nl;
                while (*rest == ' ') rest++;
                if (nl && !*rest && (isalpha((unsigned char)nm[0]) || nm[0] == '_')) {
                    char *name = ct_strndup(nm, nl);
                    if (!strmap_has(out, name)) strmap_set(out, name, str_printf("struct %s", name));
                    free(name);
                }
            }
        } else if (has_paren && !has_brace) {
            /* typedef R (*NAME)(params); */
            const char *open = strchr(d, '(');
            const char *q = open + 1;
            while (*q == ' ') q++;
            if (*q == '*') {
                q++;
                while (*q == ' ') q++;
                size_t nl = 0;
                while (c_word_char(q[nl])) nl++;
                const char *r = q + nl;
                while (*r == ' ') r++;
                if (nl && *r == ')') {
                    r++;
                    while (*r == ' ') r++;
                    const char *last = d + strlen(d);
                    if (*r == '(' && last > r && last[-1] == ')') {
                        char *name = ct_strndup(q, nl);
                        if (!strmap_has(out, name)) strmap_set(out, name, str_dup("void *"));
                        free(name);
                    }
                }
            }
        } else if (!has_brace && !has_paren) {
            /* typedef TYPE NAME; : the last word is the name. */
            size_t e = strlen(d);
            size_t ns = e;
            while (ns && c_word_char(d[ns - 1])) ns--;
            if (ns < e && ns > 0 && (isalpha((unsigned char)d[ns]) || d[ns] == '_')) {
                bool ok = isalpha((unsigned char)d[0]) || d[0] == '_';
                for (size_t k = 0; k < ns && ok; k++) {
                    if (!(c_word_char(d[k]) || d[k] == ' ' || d[k] == '*')) ok = false;
                }
                /* Stars only at the end of TYPE. */
                size_t tl = ns;
                while (tl && d[tl - 1] == ' ') tl--;
                size_t stars = tl;
                while (stars && d[stars - 1] == '*') stars--;
                for (size_t k = 0; k < stars && ok; k++) if (d[k] == '*') ok = false;
                if (ok && tl > 0) {
                    char *type = c_trim_dup(d, tl);
                    /* Python's pattern: words, then ` *`-style stars. */
                    char *name = ct_strndup(d + ns, e - ns);
                    strmap_set(out, name, type);
                    free(name);
                }
            }
        }
        free(decl);
        (void)n;
    }
}

/* A `__name` the header typedefs stands for its type (followed through
 * other typedefs; `void *` for a built-in like __builtin_va_list); any other
 * `__name` is dropped (NULL). */
static const char *c_header_resolve_type(const char *name, StrMap *typedefs) {
    const char *resolved = name;
    int seen = 0;
    void *next;
    while (seen < 16 && (next = strmap_get(typedefs, resolved)) != NULL) {
        resolved = (const char *)next;
        seen++;
    }
    if (!seen) return NULL;
    if (resolved[0] == '_' && resolved[1] == '_') return "void *";
    return resolved;
}

/* GCC extensions dropped: `__name((...))` first, then each `__name` (also
 * inside a word, as the Python compiler's `__\w+`) unless the header
 * typedefs it, which stands for its type. */
static char *c_header_strip_extensions(const char *text) {
    CBuf pass1 = {0};
    cbuf_puts(&pass1, "");
    size_t n = strlen(text);
    for (size_t i = 0; i < n;) {
        if (text[i] == '_' && i + 1 < n && text[i + 1] == '_') {
            size_t j = i + 2;
            while (j < n && c_word_char(text[j])) j++;
            size_t k = j;
            while (k < n && text[k] == ' ') k++;
            if (k + 1 < n && text[k] == '(' && text[k + 1] == '(') {
                const char *close = strchr(text + k + 2, ')');
                if (close && close[1] == ')') {
                    i = (size_t)(close - text) + 2;
                    continue;
                }
            }
            cbuf_putn(&pass1, text + i, j - i);
            i = j;
            continue;
        }
        cbuf_putn(&pass1, text + i, 1);
        i++;
    }
    StrMap typedefs;
    c_header_typedefs(pass1.data, &typedefs);
    CBuf out = {0};
    cbuf_puts(&out, "");
    const char *t = pass1.data;
    size_t m = pass1.len;
    for (size_t i = 0; i < m;) {
        if (t[i] == '_' && i + 1 < m && t[i + 1] == '_') {
            size_t j = i + 2;
            while (j < m && c_word_char(t[j])) j++;
            char *name = ct_strndup(t + i, j - i);
            size_t k = j;
            while (k < m && t[k] == ' ') k++;
            if (k < m && t[k] == '(' && !strmap_has(&typedefs, name)) {
                cbuf_puts(&out, name);      /* a function's name (__asprintf) */
            } else {
                const char *type = c_header_resolve_type(name, &typedefs);
                if (type) cbuf_puts(&out, type);
            }
            free(name);
            i = j;
            continue;
        }
        cbuf_putn(&out, t + i, 1);
        i++;
    }
    free(pass1.data);
    return out.data;
}

static char *c_trim_dup(const char *s, size_t n) {
    while (n && isspace((unsigned char)*s)) { s++; n--; }
    while (n && isspace((unsigned char)s[n - 1])) n--;
    return ct_strndup(s, n);
}

static bool c_keep_upper(const char *t) {
    return strcmp(t, "FILE") == 0 || strcmp(t, "DIR") == 0 || strcmp(t, "EOF") == 0
           || strcmp(t, "NULL") == 0 || strcmp(t, "BOOL") == 0;
}

/* An API macro such as RLAPI: 3+ characters, uppercase, digits, `_`. */
static bool c_api_macro(const char *t) {
    size_t n = strlen(t);
    if (n < 3 || !(isupper((unsigned char)t[0]) || t[0] == '_')) return false;
    for (size_t i = 1; i < n; i++) {
        if (!(isupper((unsigned char)t[i]) || isdigit((unsigned char)t[i]) || t[i] == '_')) return false;
    }
    return !c_keep_upper(t);
}

static void c_header_externs(const char *header, CBuf *out) {
    char *clean0 = c_header_clean(header, true);
    char *text = c_header_strip_extensions(clean0);
    free(clean0);
    size_t n = strlen(text);
    size_t last_end = 0;
    for (size_t p = 0; p < n; p++) {
        if (text[p] != '(') continue;
        const char *close = strchr(text + p + 1, ')');
        if (!close) break;
        size_t q = (size_t)(close - text);
        size_t k = q + 1;
        while (k < n && text[k] == ' ') k++;
        if (k >= n || text[k] != ';') continue;
        /* The run of word characters, spaces and stars before `(`. */
        size_t s = p;
        while (s > last_end && (c_word_char(text[s - 1]) || text[s - 1] == ' ' || text[s - 1] == '*')) s--;
        while (s < p && !c_word_char(text[s])) s++;
        if (p - s < 2) continue;
        char *prefix = c_trim_dup(text + s, p - s);
        char *params = c_trim_dup(text + p + 1, q - p - 1);
        last_end = k + 1;
        p = k;
        bool variadic = strstr(params, "...") != NULL;
        if (variadic) {
            char *dots = strstr(params, "...");
            size_t cut = (size_t)(dots - params);
            while (cut && (params[cut - 1] == ' ' || params[cut - 1] == ',')) {
                if (params[cut - 1] == ',') { cut--; break; }
                cut--;
            }
            while (cut && params[cut - 1] == ' ') cut--;
            params[cut] = '\0';
        }
        StrVec toks;
        VEC_INIT(&toks);
        char *tok_save = NULL;
        for (char *t = strtok_r(prefix, " ", &tok_save); t; t = strtok_r(NULL, " ", &tok_save)) VEC_PUSH(&toks, t);
        if (toks.len >= 2 && strcmp(toks.data[0], "typedef") != 0) {
            const char *last = toks.data[toks.len - 1];
            size_t stars = 0;
            while (last[stars] == '*') stars++;
            const char *fname = last + stars;
            if (c_identifier(fname, strlen(fname))) {
                CBuf ret = {0};
                cbuf_puts(&ret, "");
                for (size_t i = 0; i + 1 < toks.len; i++) {
                    const char *t = toks.data[i];
                    if (!strcmp(t, "extern") || !strcmp(t, "static") || !strcmp(t, "inline") || c_api_macro(t)) continue;
                    if (ret.len) cbuf_puts(&ret, " ");
                    cbuf_puts(&ret, t);
                }
                if (stars) {
                    cbuf_puts(&ret, " ");
                    for (size_t i = 0; i < stars; i++) cbuf_puts(&ret, "*");
                }
                char *rtype = c_trim_dup(ret.data, ret.len);
                const char *param_str = (!params[0] || !strcmp(params, "void")) ? "void" : params;
                cbuf_puts(out, "extern ");
                cbuf_puts(out, rtype[0] ? rtype : "int");
                cbuf_puts(out, " ");
                cbuf_puts(out, fname);
                cbuf_puts(out, "(");
                cbuf_puts(out, param_str);
                if (variadic) cbuf_puts(out, ", ...");
                cbuf_puts(out, ")\n");
                free(rtype);
                free(ret.data);
            }
        }
        VEC_FREE(&toks);
        free(prefix);
        free(params);
    }
    free(text);
}

static const char *c_field_type(const char *ctype) {
    static const char *const table[][2] = {
        {"char", "i8"}, {"signed char", "i8"}, {"unsigned char", "u8"}, {"short", "i16"},
        {"unsigned short", "u16"}, {"short int", "i16"}, {"int", "i32"}, {"unsigned int", "u32"},
        {"unsigned", "u32"}, {"long", "i64"}, {"unsigned long", "u64"}, {"long int", "i64"},
        {"long long", "i64"}, {"unsigned long long", "u64"}, {"float", "f32"}, {"double", "f64"},
        {"size_t", "u64"}, {"ssize_t", "i64"}, {"int8_t", "i8"}, {"uint8_t", "u8"}, {"int16_t", "i16"},
        {"uint16_t", "u16"}, {"int32_t", "i32"}, {"uint32_t", "u32"}, {"int64_t", "i64"}, {"uint64_t", "u64"},
    };
    for (size_t i = 0; i < ARRAY_LEN(table); i++) if (!strcmp(table[i][0], ctype)) return table[i][1];
    return "ptr";
}

static void c_header_structs(const char *header, CBuf *out) {
    char *text = c_header_clean(header, false);
    size_t n = strlen(text);
    for (size_t i = 0; i + 6 <= n; i++) {
        if (memcmp(text + i, "struct", 6) != 0) continue;
        size_t k = i + 6;
        while (k < n && text[k] == ' ') k++;
        size_t name_start = k;
        while (k < n && c_word_char(text[k])) k++;
        size_t name_end = k;
        while (k < n && text[k] == ' ') k++;
        if (k >= n || text[k] != '{') continue;
        const char *close = strchr(text + k + 1, '}');
        if (!close) continue;
        size_t body_start = k + 1, body_end = (size_t)(close - text);
        size_t m = body_end + 1;
        while (m < n && text[m] == ' ') m++;
        size_t alias_start = m;
        while (m < n && c_word_char(text[m])) m++;
        size_t alias_end = m;
        while (m < n && text[m] == ' ') m++;
        if (m >= n || text[m] != ';') continue;
        i = m;
        char *name = alias_end > alias_start ? ct_strndup(text + alias_start, alias_end - alias_start)
                                             : ct_strndup(text + name_start, name_end - name_start);
        if (!name[0] || name[0] == '_') { free(name); continue; }
        CBuf fields = {0};
        cbuf_puts(&fields, "");
        char *body = ct_strndup(text + body_start, body_end - body_start);
        char *decl_save = NULL;
        for (char *decl = strtok_r(body, ";", &decl_save); decl; decl = strtok_r(NULL, ";", &decl_save)) {
            char *d = c_trim_dup(decl, strlen(decl));
            if (!d[0] || strchr(d, ':') || ((strstr(d, "struct ") || strstr(d, "union ")) && !strchr(d, '*'))) {
                free(d);
                continue;
            }
            char *last_space = strrchr(d, ' ');
            if (!last_space) { free(d); continue; }
            const char *fname = last_space + 1;
            while (*fname == '*') fname++;
            if (!c_identifier(fname, strlen(fname))) { free(d); continue; }
            const char *ftype;
            if (strchr(d, '*')) {
                ftype = "ptr";
            } else {
                CBuf t = {0};
                cbuf_puts(&t, "");
                *last_space = '\0';
                char *copy = str_dup(d);
                char *word_save = NULL;
                for (char *w = strtok_r(copy, " ", &word_save); w; w = strtok_r(NULL, " ", &word_save)) {
                    if (!strcmp(w, "const") || !strcmp(w, "volatile") || !strcmp(w, "static") || !strcmp(w, "register")
                        || !strcmp(w, "restrict") || !strcmp(w, "_Atomic")) continue;
                    if (t.len) cbuf_puts(&t, " ");
                    cbuf_puts(&t, w);
                }
                free(copy);
                ftype = c_field_type(t.data);
                free(t.data);
            }
            cbuf_puts(&fields, " cfield ");
            cbuf_puts(&fields, fname);
            cbuf_puts(&fields, " ");
            cbuf_puts(&fields, ftype);
            free(d);
        }
        free(body);
        if (fields.len) {
            cbuf_puts(out, "cstruct ");
            cbuf_puts(out, name);
            cbuf_puts(out, fields.data);
            cbuf_puts(out, " end\n");
        }
        free(fields.data);
        free(name);
    }
    free(text);
}

/* The header's text through the C preprocessor (as the Python compiler
 * runs it), or as it is when there is no `cc`. */
static char *c_header_preprocess(const char *path, const char *raw) {
    char *cmd = str_printf("cc -E -P '-D__attribute__(x)=' -D__extension__= -D__restrict= '-D__asm__(x)=' '%s' 2>/dev/null",
                           path);
    FILE *pipe = popen(cmd, "r");
    free(cmd);
    if (!pipe) return str_dup(raw);
    CBuf b = {0};
    cbuf_puts(&b, "");
    char chunk[4096];
    size_t got;
    while ((got = fread(chunk, 1, sizeof chunk, pipe)) > 0) cbuf_putn(&b, chunk, got);
    int status = pclose(pipe);
    bool blank = true;
    for (size_t i = 0; i < b.len; i++) if (!isspace((unsigned char)b.data[i])) { blank = false; break; }
    if (status != 0 || blank) {
        free(b.data);
        return str_dup(raw);
    }
    return b.data;
}

/* The L2 declarations `cimport` puts in place of its line. */
static char *c_header_declarations(const char *path) {
    FILE *f = fopen(path, "rb");
    if (!f) return NULL;
    CBuf raw = {0};
    cbuf_puts(&raw, "");
    char chunk[4096];
    size_t got;
    while ((got = fread(chunk, 1, sizeof chunk, f)) > 0) cbuf_putn(&raw, chunk, got);
    fclose(f);
    char *text = c_header_preprocess(path, raw.data);
    free(raw.data);
    CBuf out = {0};
    cbuf_puts(&out, "");
    c_header_externs(text, &out);
    c_header_structs(text, &out);
    cbuf_puts(&out, "\n");
    free(text);
    return out.data;
}

static char *expand_imports_text(const char *text, const char *span_path, const char *base_dir,
                                 StrVec *include_dirs, StrMap *visited, FileSpanVec *spans, int *line_counter) {
    StrVec parts;
    VEC_INIT(&parts);
    size_t n = strlen(text);
    size_t i = 0;
    size_t seg_start = 0;
    int seg_line = 1;
    int line = 1;
    bool line_start = true;
    /* One entry per open ifdef: whether its current branch is active. */
    IntVec cond;
    VEC_INIT(&cond);
    size_t inactive = 0;
    while (i < n) {
        char c = text[i];
        if (c == '\n') {
            line++;
            i++;
            line_start = true;
            continue;
        }
        if (isspace((unsigned char)c) || (!inactive && import_is_separator(c))) {
            i++;
            line_start = line_start && isspace((unsigned char)c);
            continue;
        }
        bool first_on_line = line_start;
        line_start = false;
        size_t tok = i;
        size_t tok_end = i;
        while (tok_end < n && !isspace((unsigned char)text[tok_end])) tok_end++;
        size_t word_len = tok_end - tok;
        bool directive = false;
        if (first_on_line) {
            directive = (word_len == 5 && memcmp(text + tok, "ifdef", 5) == 0) ||
                        (word_len == 6 && memcmp(text + tok, "ifndef", 6) == 0) ||
                        (word_len == 7 && memcmp(text + tok, "elsedef", 7) == 0) ||
                        (word_len == 5 && memcmp(text + tok, "endif", 5) == 0) ||
                        (!inactive && word_len == 6 && memcmp(text + tok, "define", 6) == 0);
        }
        if (directive) {
            if (!inactive) {
                import_emit_segment(&parts, text, seg_start, tok, span_path, seg_line, spans, line_counter);
            }
            char *arg = pp_directive_arg(text, n, tok_end);
            bool needs_arg = text[tok] == 'i' || text[tok] == 'd';
            if (needs_arg && !arg) {
                fprintf(stderr, "[error] %s:%d: %.*s missing symbol name\n", span_path, line, (int)word_len, text + tok);
                exit(1);
            }
            if (text[tok] == 'i') {
                bool active = !inactive && (text[tok + 2] == 'n' ? !pp_defined(arg) : pp_defined(arg));
                VEC_PUSH(&cond, active ? 1 : 0);
                if (!active) inactive++;
            } else if (text[tok] == 'd') {
                pp_define(arg);
            } else if (!cond.len) {
                fprintf(stderr, "[error] %s:%d: %.*s without matching ifdef/ifndef\n", span_path, line,
                        (int)word_len, text + tok);
                exit(1);
            } else if (text[tok + 1] == 'l') {
                /* elsedef: switch branches, unless an enclosing one is off. */
                int was = cond.data[cond.len - 1];
                bool parent_active = inactive == (was ? 0u : 1u);
                if (parent_active) {
                    cond.data[cond.len - 1] = !was;
                    if (was) inactive++; else inactive--;
                }
            } else {
                if (!cond.data[--cond.len]) inactive--;
            }
            free(arg);
            while (i < n && text[i] != '\n') i++;
            seg_start = i;
            seg_line = line;
            continue;
        }
        if (inactive) {
            /* An inactive branch: its lines are left out. */
            while (i < n && text[i] != '\n') i++;
            seg_start = i;
            seg_line = line;
            continue;
        }
        if (c == '#') {
            while (i < n && text[i] != '\n') {
                i++;
            }
            continue;
        }
        if (c == '"' || c == '`' || c == '\'') {
            char close = c;
            i++;
            while (i < n && text[i] != close) {
                if (text[i] == '\\' && i + 1 < n) {
                    i++;
                }
                if (text[i] == '\n') {
                    line++;
                }
                i++;
            }
            i++;
            continue;
        }
        while (i < n && !isspace((unsigned char)text[i]) && !import_is_separator(text[i])) {
            i++;
        }
        if (first_on_line && i - tok == 5 && memcmp(text + tok, "flags", 5) == 0) {
            import_emit_segment(&parts, text, seg_start, tok, span_path, seg_line, spans, line_counter);
            size_t line_end = i;
            while (line_end < n && text[line_end] != '\n') line_end++;
            /* Source with no file (eval): relative to the working directory. */
            import_apply_flags(text + i, line_end - i, span_path[0] == '<' ? NULL : base_dir, include_dirs,
                               span_path, line);
            i = line_end;
            seg_start = i;
            seg_line = line;
            continue;
        }
        if (i - tok == 7 && memcmp(text + tok, "cimport", 7) == 0) {
            size_t p = i;
            while (p < n && (text[p] == ' ' || text[p] == '\t')) p++;
            char *header = import_read_path(text, n, &p);
            if (!header) {
                fprintf(stderr, "[error] %s:%d: 'cimport' must be followed by a header path\n", span_path, line);
                exit(1);
            }
            char *resolved = resolve_import(base_dir, header, include_dirs);
            char *decls = resolved ? c_header_declarations(resolved) : NULL;
            if (!decls) {
                fprintf(stderr, "[error] cimport cannot read %s\n", header);
                exit(1);
            }
            char *calias = import_read_alias(text, n, &p);
            if (calias) {
                /* The header's functions and structs as calias.NAME (each
                 * extern still calls its C function). */
                char *renamed = alias_rename_text(decls, calias);
                free(decls);
                decls = renamed;
                free(calias);
            }
            import_emit_segment(&parts, text, seg_start, tok, span_path, seg_line, spans, line_counter);
            import_emit_segment(&parts, decls, 0, strlen(decls), resolved, 1, spans, line_counter);
            free(decls);
            free(resolved);
            free(header);
            i = p;
            seg_start = p;
            seg_line = line;
            continue;
        }
        if (i - tok != 6 || memcmp(text + tok, "import", 6) != 0) {
            continue;
        }
        size_t p = i;
        int path_line = line;
        while (p < n && isspace((unsigned char)text[p])) {
            if (text[p] == '\n') {
                path_line++;
            }
            p++;
        }
        char *import_path = import_read_path(text, n, &p);
        if (!import_path) {
            fprintf(stderr, "[error] %s:%d: 'import' must be followed by a file path\n", span_path, line);
            exit(1);
        }
        char *resolved = resolve_import(base_dir, import_path, include_dirs);
        if (!resolved) {
            char *importer = realpath(span_path, NULL);
            fprintf(stderr, "[error] [import-unresolved] cannot import '%s' from %s\n", import_path,
                    importer ? importer : span_path);
            exit(1);
        }
        char *alias = import_read_alias(text, n, &p);
        import_emit_segment(&parts, text, seg_start, tok, span_path, seg_line, spans, line_counter);
        char *expanded = alias ? expand_imports_aliased(resolved, alias, include_dirs, visited, spans, line_counter)
                               : expand_imports(resolved, include_dirs, visited, spans, line_counter);
        free(alias);
        if (expanded && *expanded) {
            VEC_PUSH(&parts, expanded);
            size_t len = strlen(expanded);
            if (expanded[len - 1] != '\n') {
                VEC_PUSH(&parts, str_dup("\n"));
                (*line_counter)++;
            }
        } else {
            free(expanded);
        }
        free(resolved);
        free(import_path);
        i = p;
        line = path_line;
        seg_start = p;
        seg_line = path_line;
    }
    if (cond.len) {
        fprintf(stderr, "[error] %s: ifdef/ifndef without endif\n", span_path);
        exit(1);
    }
    VEC_FREE(&cond);
    if (!inactive) {
        import_emit_segment(&parts, text, seg_start, n, span_path, seg_line, spans, line_counter);
    }
    char *out = str_join_parts(parts.data, parts.len, NULL, NULL);
    for (size_t k = 0; k < parts.len; k++) {
        free(parts.data[k]);
    }
    VEC_FREE(&parts);
    return out;
}

static char *expand_imports(const char *path, StrVec *include_dirs, StrMap *visited, FileSpanVec *spans, int *line_counter) {
    if (strmap_has(visited, path)) {
        return str_dup("");
    }
    strmap_set(visited, path, (void *)1);
    if (g_l2_imports_seen_ready) strmap_set(&g_l2_imports_seen, path, (void *)1);
    char *content = read_text_file(path);
    if (!content) {
        fprintf(stderr, "[error] failed to read %s\n", path);
        exit(1);
    }
    char *marker = frontend_marker(content, path, include_dirs, spans, line_counter);
    if (marker) {
        free(content);
        return marker;
    }
    char *base_dir = path_dirname(path);
    char *out = expand_imports_text(content, path, base_dir, include_dirs, visited, spans, line_counter);
    free(content);
    free(base_dir);
    return out;
}

/* `import PATH as ALIAS`: the file's own names as ALIAS.NAME.  The file may
 * also be imported plainly, or under another alias. */
static char *expand_imports_aliased(const char *path, const char *alias, StrVec *include_dirs, StrMap *visited,
                                    FileSpanVec *spans, int *line_counter) {
    char *key = str_printf("%s\001as:%s", path, alias);
    if (strmap_has(visited, key)) {
        free(key);
        return str_dup("");
    }
    strmap_set(visited, key, (void *)1);
    free(key);
    char *content = read_text_file(path);
    if (!content) {
        fprintf(stderr, "[error] failed to read %s\n", path);
        exit(1);
    }
    char *impl = NULL, *entry = NULL;
    Token at;
    if (frontend_header(content, path, &impl, &entry, &at)) {
        fprintf(stderr, "[error] [import-malformed] import ... as %s: %s has a custom frontend\n", alias, path);
        exit(1);
    }
    char *renamed = alias_rename_text(content, alias);
    free(content);
    char *base_dir = path_dirname(path);
    char *out = expand_imports_text(renamed, path, base_dir, include_dirs, visited, spans, line_counter);
    free(renamed);
    free(base_dir);
    return out;
}

static char *expand_imports_from_source(const char *content, const char *base_dir, StrVec *include_dirs, StrMap *visited, FileSpanVec *spans, int *line_counter) {
    pp_defines_reset();     /* each eval starts with no defines */
    l2_imports_seen_reset(include_dirs);
    char *marker = frontend_marker(content, g_l2_eval_path ? g_l2_eval_path : "<eval>", include_dirs, spans,
                                   line_counter);
    if (marker) return marker;
    const char *key = "<eval_source>";
    if (strmap_has(visited, key)) {
        return str_dup("");
    }
    strmap_set(visited, key, (void *)1);
    if (g_l2_eval_path) {
        char *dir = path_dirname(g_l2_eval_path);
        char *out = expand_imports_text(content, g_l2_eval_path, dir, include_dirs, visited, spans, line_counter);
        free(dir);
        return out;
    }
    return expand_imports_text(content, "<eval>", base_dir, include_dirs, visited, spans, line_counter);
}

/* 'c' is the character's code: one byte, or an escape (\n \t \r \0 \\
 * \' \" \e, \xNN). */
static bool parse_char_literal(const char *lexeme, int64_t *out) {
    size_t len = strlen(lexeme);
    if (len < 3 || lexeme[0] != '\'' || lexeme[len - 1] != '\'') {
        return false;
    }
    const char *body = lexeme + 1;
    size_t body_len = len - 2;
    if (body_len == 1 && body[0] != '\\') {
        *out = (unsigned char)body[0];
        return true;
    }
    if ((unsigned char)body[0] >= 0xC0) {
        /* One UTF-8 character: its code point, as the Python compiler. */
        unsigned char lead = (unsigned char)body[0];
        size_t need = lead >= 0xF0 ? 4 : lead >= 0xE0 ? 3 : 2;
        if (body_len != need) {
            return false;
        }
        int64_t cp = lead & (need == 2 ? 0x1F : need == 3 ? 0x0F : 0x07);
        for (size_t k = 1; k < need; k++) {
            if (((unsigned char)body[k] & 0xC0) != 0x80) {
                return false;
            }
            cp = (cp << 6) | ((unsigned char)body[k] & 0x3F);
        }
        *out = cp;
        return true;
    }
    if (body[0] != '\\') {
        return false;
    }
    if (body_len == 2) {
        switch (body[1]) {
            case 'n': *out = '\n'; return true;
            case 't': *out = '\t'; return true;
            case 'r': *out = '\r'; return true;
            case '0': *out = 0; return true;
            case 'e': *out = 27; return true;
            case '\\': *out = '\\'; return true;
            case '\'': *out = '\''; return true;
            case '"': *out = '"'; return true;
            default: return false;
        }
    }
    if (body_len == 4 && body[1] == 'x' && isxdigit((unsigned char)body[2]) && isxdigit((unsigned char)body[3])) {
        char hex[3] = {body[2], body[3], 0};
        *out = strtol(hex, NULL, 16);
        return true;
    }
    return false;
}

static bool parse_string_literal(const char *lexeme, char **out) {
    size_t len = strlen(lexeme);
    if (len < 2 || lexeme[0] != '"' || lexeme[len - 1] != '"') {
        return false;
    }
    const char *body = lexeme + 1;
    size_t body_len = len - 2;
    char *buf = (char *)xmalloc(body_len + 1);
    size_t pos = 0;
    for (size_t i = 0; i < body_len; i++) {
        char ch = body[i];
        if (ch != '\\') {
            buf[pos++] = ch;
            continue;
        }
        i++;
        if (i >= body_len) {
            fprintf(stderr, "[error] unterminated escape sequence\n");
            exit(1);
        }
        char esc = body[i];
        if (esc == 'n') {
            buf[pos++] = '\n';
        } else if (esc == 't') {
            buf[pos++] = '\t';
        } else if (esc == 'r') {
            buf[pos++] = '\r';
        } else if (esc == 'e') {
            buf[pos++] = 27;
        } else if (esc == '0') {
            buf[pos++] = '\0';
        } else if (esc == '"') {
            buf[pos++] = '"';
        } else if (esc == '\\') {
            buf[pos++] = '\\';
        } else {
            fprintf(stderr, "[error] unsupported escape sequence \\%c\n", esc);
            exit(1);
        }
    }
    buf[pos] = '\0';
    *out = buf;
    return true;
}

static bool try_parse_int(const char *lexeme, int64_t *out) {
    char *end = NULL;
    errno = 0;
    long long val = strtoll(lexeme, &end, 0);
    if (errno == ERANGE && lexeme[0] != '-' && end && *end == '\0') {
        /* Up to 2**64-1, wrapped to 64 bits as at runtime. */
        errno = 0;
        unsigned long long u = strtoull(lexeme, &end, 0);
        if (errno != 0 || !end || *end != '\0') {
            return false;
        }
        *out = (int64_t)u;
        return true;
    }
    if (errno != 0 || !end || *end != '\0') {
        return false;
    }
    *out = (int64_t)val;
    return true;
}

static bool try_parse_float(const char *lexeme, double *out) {
    if (!strchr(lexeme, '.') && !strchr(lexeme, 'e') && !strchr(lexeme, 'E')) {
        return false;
    }
    char *end = NULL;
    errno = 0;
    double val = strtod(lexeme, &end);
    if (errno != 0 || !end || *end != '\0') {
        return false;
    }
    *out = val;
    return true;
}

static void parser_inject_tokens(Parser *parser, TokenVec *injected) {
    if (!injected || injected->len == 0) {
        return;
    }
    if (parser->pos > parser->tokens.len) {
        parser->pos = parser->tokens.len;
    }
    size_t new_len = parser->tokens.len + injected->len;
    if (new_len > parser->tokens.cap) {
        parser->tokens.cap = new_len + 16;
        parser->tokens.data = xrealloc(parser->tokens.data, parser->tokens.cap * sizeof(Token));
    }
    memmove(&parser->tokens.data[parser->pos + injected->len],
            &parser->tokens.data[parser->pos],
            (parser->tokens.len - parser->pos) * sizeof(Token));
    for (size_t i = 0; i < injected->len; i++) {
        parser->tokens.data[parser->pos + i] = injected->data[i];
    }
    parser->tokens.len = new_len;
}

/* The priority of the definition starting now (`priority N` before it, 0
 * otherwise). */
static int64_t parser_take_priority(Parser *parser) {
    int64_t priority = parser->has_pending_priority ? parser->pending_priority : 0;
    parser->has_pending_priority = false;
    return priority;
}

/* Whether a new definition of priority `priority` replaces `existing`: not
 * when the existing definition has a higher priority (as the Python
 * compiler: the lower one is kept only as a shadowed candidate). */
static bool priority_replaces(Word *existing, int64_t priority) {
    if (!existing) {
        return true;
    }
    bool defined = existing->definition || existing->asm_def || existing->macro_body ||
                   existing->macro_expansion || existing->is_extern;
    return !defined || priority >= existing->priority;
}

static void parser_start_macro(Parser *parser, const char *name, int param_count) {
    if (parser->macro_recording.active) {
        fprintf(stderr, "[error] nested macro definitions are not supported\n");
        exit(1);
    }
    parser->macro_recording.active = true;
    parser->macro_recording.priority = parser_take_priority(parser);
    parser->macro_recording.name = str_dup(name);
    VEC_INIT(&parser->macro_recording.tokens);
    parser->macro_recording.param_count = param_count;
}

static void parser_finish_macro(Parser *parser) {
    if (!parser->macro_recording.active) {
        fprintf(stderr, "[error] unexpected ';' closing a macro\n");
        exit(1);
    }
    Word *word = (Word *)xmalloc(sizeof(Word));
    memset(word, 0, sizeof(Word));
    word->name = str_dup(parser->macro_recording.name);
    word->priority = parser->macro_recording.priority;
    word->shadowed = !priority_replaces(dictionary_lookup(parser->dictionary, word->name), word->priority);
    word->macro_expansion = (char **)xmalloc((parser->macro_recording.tokens.len + 1) * sizeof(char *));
    word->macro_param_count = parser->macro_recording.param_count;
    for (size_t i = 0; i < parser->macro_recording.tokens.len; i++) {
        word->macro_expansion[i] = str_dup(parser->macro_recording.tokens.data[i]);
    }
    word->macro_expansion[parser->macro_recording.tokens.len] = NULL;
    if (!word->shadowed) {
        dictionary_register(parser->dictionary, word);
    }
    cand_register(parser, word);
    parser->macro_recording.active = false;
    memset(&parser->macro_body, 0, sizeof(parser->macro_body));
    parser->pending_quotes = NULL;
    parser->pending_quote_len = 0;
}

static void parser_emit_literal(Parser *parser, LiteralKind kind, int64_t i64, double f64, const char *str) {
    Op op = {0};
    op.kind = OP_LITERAL;
    op.lit_kind = kind;
    if (kind == LIT_INT) {
        op.data.i64 = i64;
    } else if (kind == LIT_FLOAT) {
        op.data.f64 = f64;
    } else {
        op.data.str = str_dup(str);
    }
    parser_emit_op(parser, op);
}

static void parser_handle_token(Parser *parser, Token token);

/* Whether `lex` can be part of the return type and name before the `(` of
 * a C-style extern (`unsigned`, `char*`, `*name`).  Counts, L2 keywords and
 * anything else end the C form: it is then a legacy `extern name` and the
 * parser must not read on into the declarations that follow. */
static bool c_extern_prefix_token(const char *lex) {
    static const char *stop_words[] = {
        "word", "end", ":asm", ":py", "extern", "import", "priority", "macro", "inline",
        "preserve", "ret", "if", "else", "for", "while", "do", "begin", "again", "break",
        "continue", "match",
    };
    if (!lex || !*lex) {
        return false;
    }
    for (size_t i = 0; i < sizeof(stop_words) / sizeof(stop_words[0]); i++) {
        if (strcmp(lex, stop_words[i]) == 0) {
            return false;
        }
    }
    bool has_ident = false, seen_dot = false;
    for (const char *p = lex; *p; p++) {
        unsigned char ch = (unsigned char)*p;
        if (ch == '*') {
            continue;
        }
        if (isalnum(ch) || ch == '_') {
            if (!has_ident && isdigit(ch)) {
                return false;
            }
            has_ident = true;
            continue;
        }
        /* An aliased name (`alias.name`, from `import ... as alias`): the
         * alias may hold `-`. */
        if (ch == '.' && has_ident && p[1] && (isalpha((unsigned char)p[1]) || p[1] == '_')) {
            seen_dot = true;
            continue;
        }
        if (ch == '-' && has_ident && !seen_dot) {
            continue;
        }
        return false;
    }
    return true;
}

/* Join C type tokens into one type name: qualifiers dropped, words joined
 * by spaces, pointer stars appended (`const char *` -> "char*"). */
static char *c_extern_type_name(char **parts, size_t count, int extra_stars) {
    size_t cap = 16;
    size_t len = 0;
    int stars = extra_stars;
    char *out = (char *)xmalloc(cap);
    out[0] = '\0';
    for (size_t i = 0; i < count; i++) {
        const char *part = parts[i];
        char word[256];
        size_t wlen = 0;
        for (const char *p = part; *p; p++) {
            if (*p == '*') {
                stars++;
            } else if (wlen + 1 < sizeof(word)) {
                word[wlen++] = *p;
            }
        }
        word[wlen] = '\0';
        if (wlen == 0 || strcmp(word, "const") == 0 || strcmp(word, "volatile") == 0 ||
            strcmp(word, "restrict") == 0 || strcmp(word, "register") == 0) {
            continue;
        }
        size_t need = len + wlen + 2;
        if (need > cap) {
            while (cap < need) cap *= 2;
            out = (char *)xrealloc(out, cap);
        }
        if (len) {
            out[len++] = ' ';
        }
        memcpy(out + len, word, wlen);
        len += wlen;
        out[len] = '\0';
    }
    if (len == 0) {
        free(out);
        out = str_dup("long");
        len = strlen(out);
        cap = len + 1;
    }
    if (stars) {
        out = (char *)xrealloc(out, len + (size_t)stars + 1);
        for (int i = 0; i < stars; i++) {
            out[len++] = '*';
        }
        out[len] = '\0';
    }
    return out;
}

/* `extern <return type> <name>(<params>)`, with multi-token types such as
 * `const char *name(const char *s, long n)`, `long long`, `struct Pair p`
 * and a trailing `...`.  `first` is the token after `extern`.  Returns false,
 * with the input position unchanged, when this is not the C form. */
static bool parser_parse_c_extern(Parser *parser, Token first) {
    size_t saved_pos = parser->pos;
    StrVec prefix;
    VEC_INIT(&prefix);
    if (!c_extern_prefix_token(first.lexeme)) {
        VEC_FREE(&prefix);
        return false;
    }
    VEC_PUSH(&prefix, first.lexeme);
    while (true) {
        Token tok = parser_peek_token(parser);
        if (!tok.lexeme) {
            parser->pos = saved_pos;
            VEC_FREE(&prefix);
            return false;
        }
        if (strcmp(tok.lexeme, "(") == 0) {
            parser_next_token(parser);
            break;
        }
        if (!c_extern_prefix_token(tok.lexeme)) {
            parser->pos = saved_pos;
            VEC_FREE(&prefix);
            return false;
        }
        VEC_PUSH(&prefix, tok.lexeme);
        parser_next_token(parser);
    }
    /* The name is the last token, without its leading pointer stars. */
    const char *name_tok = prefix.data[prefix.len - 1];
    int ret_stars = 0;
    while (*name_tok == '*') {
        name_tok++;
        ret_stars++;
    }
    if (!*name_tok || strchr(name_tok, '*') != NULL) {
        fprintf(stderr, "[error] extern expected a function name before '(' but got '%s'\n",
                prefix.data[prefix.len - 1]);
        exit(1);
    }
    char *name = str_dup(name_tok);
    char *ret_type = c_extern_type_name(prefix.data, prefix.len - 1, ret_stars);
    VEC_FREE(&prefix);

    Word *word = dictionary_lookup(parser->dictionary, name);
    if (!word) {
        word = (Word *)xmalloc(sizeof(Word));
        memset(word, 0, sizeof(Word));
        word->name = str_dup(name);
        dictionary_register(parser->dictionary, word);
    }
    word->is_extern = true;
    word->extern_ret_type = ret_type;
    parser->uses_libc = true;
    bool is_printf = strcmp(name, "printf") == 0;
    if (!is_printf && (strcmp(ret_type, "double") == 0 || strcmp(ret_type, "float") == 0)) {
        parser->uses_libm = true;
    }
    word->extern_arg_types = NULL;
    word->extern_arg_count = 0;
    word->extern_variadic = false;
    int cap = 0;
    Token peek = parser_peek_token(parser);
    if (peek.lexeme && strcmp(peek.lexeme, ")") == 0) {
        parser_next_token(parser);
        free(name);
        return true;
    }
    while (true) {
        StrVec parts;
        VEC_INIT(&parts);
        Token sep = {0};
        while (true) {
            Token tok = parser_next_token(parser);
            if (!tok.lexeme) {
                fprintf(stderr, "[error] unterminated extern signature for '%s'\n", name);
                exit(1);
            }
            if (strcmp(tok.lexeme, ",") == 0 || strcmp(tok.lexeme, ")") == 0) {
                sep = tok;
                break;
            }
            VEC_PUSH(&parts, tok.lexeme);
        }
        bool closing = strcmp(sep.lexeme, ")") == 0;
        if (parts.len == 1 && strcmp(parts.data[0], "...") == 0) {
            VEC_FREE(&parts);
            if (!closing) {
                fprintf(stderr, "[error] expected ')' after '...' in extern '%s'\n", name);
                exit(1);
            }
            word->extern_variadic = true;
            break;
        }
        if (parts.len == 0) {
            fprintf(stderr, "[error] missing parameter type in extern '%s'\n", name);
            exit(1);
        }
        if (parts.len == 1 && strcmp(parts.data[0], "void") == 0 && word->extern_arg_count == 0 && closing) {
            VEC_FREE(&parts);
            break;
        }
        /* Drop a trailing parameter name (`char *s`: the stars stay with the type). */
        size_t type_count = parts.len;
        int param_stars = 0;
        if (parts.len > 1) {
            const char *last = parts.data[parts.len - 1];
            while (*last == '*') {
                last++;
                param_stars++;
            }
            if (*last && strchr(last, '*') == NULL) {
                type_count--;
            } else {
                param_stars = 0;
            }
        }
        char *type = c_extern_type_name(parts.data, type_count, param_stars);
        VEC_FREE(&parts);
        if (word->extern_arg_count + 1 > cap) {
            cap = cap ? cap * 2 : 4;
            word->extern_arg_types = xrealloc(word->extern_arg_types, (size_t)cap * sizeof(char *));
        }
        word->extern_arg_types[word->extern_arg_count++] = type;
        if (!is_printf && (strcmp(type, "double") == 0 || strcmp(type, "float") == 0)) {
            parser->uses_libm = true;
        }
        if (closing) {
            break;
        }
    }
    free(name);
    return true;
}

/* Parse `source`.  With `continue_state` false this starts a fresh parse
 * (resetting definition, control, label and hook state).  With it true the
 * parser keeps that state, so parsing A and then continuing with B behaves
 * like one parse of A followed by B; the eval warm cache relies on this to
 * parse stdlib once and then only the user code. */
static void parser_finish_macro_body(Parser *parser);
static void parser_parse_quotation(Parser *parser);
static void parser_emit_syntax(Parser *parser, QuoteTemplate *tpl);

/* ---- `match` over the parser's input --------------------------------- */

static char *parser_token_at(Parser *parser, Token t);

static void parser_match_error(Token tok, const char *msg) {
    Parser *parser = g_recovery_vm ? g_recovery_vm->parser : NULL;
    char *at = parser ? parser_token_at(parser, tok) : str_printf("%d:%d", tok.line, tok.column + 1);
    g_diag_at = tok;
    g_diag_at_set = true;
    fprintf(stderr, "[error] [match-pattern-invalid] %s at %s\n", msg, at);
    exit(1);
}

/* When the `[` at token index `open` starts a `[pattern] =>` clause header,
 * the index of its `=>`; else 0.  A lone `\` escapes the next token. */
static size_t parser_match_header_end(Parser *parser, size_t open) {
    for (size_t i = open + 1;; i++) {
        ensure_tokens(parser, i + 1);
        if (i >= parser->tokens.len) return 0;
        const char *lx = parser->tokens.data[i].lexeme;
        if (strcmp(lx, "\\") == 0) {
            i++;
            continue;
        }
        if (strcmp(lx, "]") == 0) {
            return (i + 1 < parser->tokens.len && strcmp(parser->tokens.data[i + 1].lexeme, "=>") == 0) ? i + 1 : 0;
        }
    }
}

static bool match_constraint_known(const char *c) {
    static const char *known[] = {"any", "ident", "int", "float", "number", "string", "char", "literal", "syntax",
                                  NULL};
    for (int i = 0; known[i]; i++) {
        if (strcmp(known[i], c) == 0) return true;
    }
    return false;
}

/* The capture names of a pattern (inside repetition groups too). */
static void match_elem_names(MatchElem *elems, size_t n, StrVec *names) {
    for (size_t i = 0; i < n; i++) {
        if (elems[i].kind == 2) {
            bool known = false;
            for (size_t k = 0; k < names->len && !known; k++) known = strcmp(names->data[k], elems[i].text) == 0;
            if (!known) VEC_PUSH(names, str_dup(elems[i].text));
        } else if (elems[i].kind == 3) {
            match_elem_names(elems[i].inner, elems[i].inner_len, names);
        }
    }
}

/* The elements of a pattern, tokens [first, last): comma-separated
 * literals, `\x` escapes, `*`, `$name[:constraint]` and `$( ... )*` groups. */
static MatchElem *match_parse_elems(Token *tokens, size_t first, size_t last, Token open_tok, size_t *len_out) {
    MatchElem *elems = NULL;
    size_t len = 0, cap = 0;
    bool expect_element = true;
    for (size_t i = first; i < last; i++) {
        const char *lx = tokens[i].lexeme;
        if (!expect_element) {
            if (strcmp(lx, ",") != 0) {
                char *msg = str_printf("expected ',' between pattern elements, got '%s'", lx);
                parser_match_error(tokens[i], msg);
            }
            expect_element = true;
            continue;
        }
        if (strcmp(lx, ",") == 0) parser_match_error(tokens[i], "empty pattern element");
        MatchElem elem = {0};
        size_t close, after;
        char *separator;
        int minimum;
        if (repetition_group(tokens, last, i, &close, &separator, &minimum, &after)) {
            elem.kind = 3;
            elem.inner = match_parse_elems(tokens, i + 2, close, tokens[i], &elem.inner_len);
            elem.separator = separator;
            elem.minimum = minimum;
            i = after - 1;
        } else if (strcmp(lx, "\\") == 0) {
            if (i + 1 >= last) parser_match_error(tokens[i], "a trailing '\\' escapes nothing");
            elem.text = str_dup(tokens[++i].lexeme);
        } else if (lx[0] == '\\') {
            elem.text = str_dup(lx + 1);
        } else if (strcmp(lx, "*") == 0) {
            elem.kind = 1;
        } else if (strncmp(lx, "$*", 2) == 0) {
            char *msg = str_printf("'%s' is a rewrite-only form; write '\\%s' for the literal", lx, lx);
            parser_match_error(tokens[i], msg);
        } else if (lx[0] == '!' && lx[1]) {
            char *msg = str_printf("'%s' (negation) is a rewrite-only form; write '\\%s' for the literal", lx, lx);
            parser_match_error(tokens[i], msg);
        } else if (strlen(lx) > 1 && strchr("?*+", lx[strlen(lx) - 1])) {
            char *msg = str_printf("'%s' ends with the rewrite quantifier '%c'; write '\\%s' for the literal", lx,
                                   lx[strlen(lx) - 1], lx);
            parser_match_error(tokens[i], msg);
        } else if (lx[0] == '$' && lx[1]) {
            elem.kind = 2;
            const char *colon = strchr(lx + 1, ':');
            elem.text = colon ? ct_strndup(lx + 1, (size_t)(colon - lx - 1)) : str_dup(lx + 1);
            if (!l2_is_identifier(elem.text)) {
                char *msg = str_printf("invalid binding '%s'", lx);
                parser_match_error(tokens[i], msg);
            }
            static const char *const reserved[] = {"if", "else", "for", "while", "do", "word", "with", "begin", "end",
                                                   "again", "continue", "break", "exit", "get_addr", NULL};
            for (size_t r = 0; reserved[r]; r++) {
                if (strcmp(reserved[r], elem.text) == 0) {
                    char *msg = str_printf("'%s' is a reserved word and cannot be a binding name", elem.text);
                    parser_match_error(tokens[i], msg);
                }
            }
            if (colon) {
                if (!match_constraint_known(colon + 1)) {
                    char *msg = str_printf("unknown constraint '%s'; use one of any, char, float, ident, int, "
                                           "literal, number, string, syntax", colon + 1);
                    parser_match_error(tokens[i], msg);
                }
                elem.constraint = str_dup(colon + 1);
            }
        } else {
            elem.text = str_dup(lx);
        }
        if (len + 1 > cap) {
            cap = cap ? cap * 2 : 4;
            elems = (MatchElem *)xrealloc(elems, cap * sizeof(MatchElem));
        }
        elems[len++] = elem;
        expect_element = false;
    }
    if (!len) parser_match_error(open_tok, "a pattern must match at least one value");
    if (expect_element) parser_match_error(tokens[last - 1], "trailing ',' in pattern");
    *len_out = len;
    return elems;
}

static void diag_warning_at(Parser *parser, const char *code, const char *message, const Token *at);

/* A pattern's shape for the duplicate-pattern warning: binding names as
 * their first-occurrence order. */
static void match_elem_key(MatchElem *elems, size_t n, StrVec *order, char **key) {
    for (size_t i = 0; i < n; i++) {
        char *part;
        if (elems[i].kind == 0) part = str_printf("L%s", elems[i].text);
        else if (elems[i].kind == 1) part = str_dup("W");
        else if (elems[i].kind == 2) {
            size_t k = 0;
            while (k < order->len && strcmp(order->data[k], elems[i].text) != 0) k++;
            if (k == order->len) VEC_PUSH(order, elems[i].text);
            part = str_printf("C%zu:%s", k, elems[i].constraint ? elems[i].constraint : "");
        } else {
            char *inner = str_dup("");
            match_elem_key(elems[i].inner, elems[i].inner_len, order, &inner);
            part = str_printf("R(%s)%s:%d", inner, elems[i].separator ? elems[i].separator : "", elems[i].minimum);
            free(inner);
        }
        char *more = str_printf("%s\001%s", *key, part);
        free(*key);
        free(part);
        *key = more;
    }
}

/* Parse the clause header `[ ... ] =>` (tokens open .. arrow) and open its
 * body: the previous clause, if any, ends here. */
static void parser_start_match_clause(Parser *parser, size_t open, size_t arrow) {
    __typeof__(parser->control_stack[0]) *frame = &parser->control_stack[parser->control_len - 1];
    MatchSpec *spec = frame->match_spec;
    Token *tokens = parser->tokens.data;
    Token open_tok = tokens[open];
    size_t first = open + 1, last = arrow - 1;      /* elements: [first, last) */
    bool is_default = last - first == 1 && strcmp(tokens[first].lexeme, "_") == 0;
    MatchClause clause = {0};
    if (!is_default) {
        clause.elems = match_parse_elems(tokens, first, last, open_tok, &clause.len);
    }
    parser->pos = arrow + 1;
    parser->last_token = tokens[arrow];
    parser->has_last_token = true;
    if (spec->default_label) parser_match_error(open_tok, "the default clause '[_]' must be the last clause");
    if (!is_default && g_cli_diagnostics) {
        StrVec order;
        VEC_INIT(&order);
        char *key = str_dup("");
        match_elem_key(clause.elems, clause.len, &order, &key);
        VEC_FREE(&order);
        bool duplicate = false;
        for (size_t k = 0; k < frame->match_keys.len && !duplicate; k++) {
            duplicate = strcmp(frame->match_keys.data[k], key) == 0;
        }
        if (duplicate) {
            diag_warning_at(parser, "match-duplicate-pattern", "duplicate match pattern; this clause can never be "
                            "selected", &open_tok);
            free(key);
        } else {
            VEC_PUSH(&frame->match_keys, key);
        }
    }
    if (is_default) {
        ensure_tokens(parser, arrow + 2);
        tokens = parser->tokens.data;
        if (arrow + 2 < parser->tokens.len && strcmp(tokens[arrow + 1].lexeme, "_") == 0
            && strcmp(tokens[arrow + 2].lexeme, "end") == 0) {
            parser_match_error(tokens[arrow + 1], "'[_] => _' was removed; an empty default body passes input through");
        }
    }
    if (frame->match_open) {
        Op leave = {0};
        leave.kind = OP_MATCH_LEAVE;
        parser_emit_op(parser, leave);
        Op jump = {0};
        jump.kind = OP_JUMP;
        jump.data.label = str_dup(frame->end_label);
        parser_emit_op(parser, jump);
    }
    char *label = parser_new_label(parser, "match_clause");
    Op op = {0};
    op.kind = OP_LABEL;
    op.data.label = str_dup(label);
    parser_emit_op(parser, op);
    frame->match_names.len = 0;
    if (is_default) {
        spec->default_label = label;
    } else {
        clause.label = label;
        if (spec->len + 1 > spec->cap) {
            spec->cap = spec->cap ? spec->cap * 2 : 4;
            spec->clauses = (MatchClause *)xrealloc(spec->clauses, spec->cap * sizeof(MatchClause));
        }
        spec->clauses[spec->len++] = clause;
        match_elem_names(clause.elems, clause.len, &frame->match_names);
    }
    frame->match_open = true;
}

/* Whether `name` is bound by an enclosing `match` clause. */
static bool parser_match_binds(Parser *parser, const char *name) {
    for (size_t f = parser->control_len; f > 0; f--) {
        __typeof__(parser->control_stack[0]) *frame = &parser->control_stack[f - 1];
        if (!frame->match_spec) continue;
        for (size_t i = 0; i < frame->match_names.len; i++) {
            if (strcmp(frame->match_names.data[i], name) == 0) return true;
        }
    }
    return false;
}

/* ---- `end` with if/else shorthand ------------------------------------- *
 * As in the Python compiler: when fewer `end`s follow than blocks are open,
 * trailing if/else blocks are closed implicitly (a shorthand `if` inside a
 * loop ends with the loop); an `else <cond> if` chain on one line shares one
 * `end`, unless more `end`s follow than the other open blocks need: then the
 * chain is nested blocks closed one `end` each. */

static bool parser_is_if_frame(Parser *parser, size_t index) {
    const char *type = parser->control_stack[index].type;
    return !parser->control_stack[index].frame && !parser->control_stack[index].match_spec
           && (strcmp(type, "if") == 0 || strcmp(type, "elif") == 0 || strcmp(type, "else") == 0);
}

static bool definition_keyword(const char *lexeme) {
    return strcmp(lexeme, "word") == 0 || strcmp(lexeme, ":asm") == 0 || strcmp(lexeme, ":py") == 0
           || strcmp(lexeme, "extern") == 0 || strcmp(lexeme, "inline") == 0;
}

/* `end`s from token `start` on that close blocks opened before it. */
static int parser_free_end_count(Parser *parser, size_t start) {
    parser_tokenize_all(parser);
    Token *toks = parser->tokens.data;
    size_t n = parser->tokens.len;
    bool in_definition = parser->current_def != NULL;
    bool in_macro = parser->macro_body.active;
    int free_ends = 0, depth = 0, else_line = -1;
    for (size_t i = start; i < n; i++) {
        const char *lx = toks[i].lexeme;
        if (strcmp(lx, "`") == 0) {
            size_t close = i + 1;
            while (close < n && strcmp(toks[close].lexeme, "`") != 0) close++;
            i = close;
            continue;
        }
        if (in_definition && toks[i].column == 0 && definition_keyword(lx)) break;
        if (strcmp(lx, "end") == 0) {
            if (depth) depth--;
            else free_ends++;
        } else if (strcmp(lx, "if") == 0) {
            if (else_line != toks[i].line) depth++;
        } else if (strcmp(lx, "else") == 0) {
            else_line = toks[i].line;
        } else if (strcmp(lx, "match") == 0 || strcmp(lx, "word") == 0 || strcmp(lx, "with") == 0
                   || strcmp(lx, "for") == 0 || strcmp(lx, "while") == 0) {
            depth++;
        } else if (strcmp(lx, ";") == 0 && in_macro && depth == 0) {
            break;
        }
    }
    return free_ends;
}

/* Split `levels` merged else frames back out below the chain's frame; they
 * share its end label, emitted by the outermost. */
static void parser_unmerge_else_chain(Parser *parser, int levels) {
    size_t top = parser->control_len - 1;
    char *end_label = parser->control_stack[top].end_label;
    int chain = parser->control_stack[top].chain;
    parser->control_stack[top].end_label = NULL;
    parser->control_stack[top].chain = 0;
    __typeof__(parser->control_stack[0]) saved = parser->control_stack[top];
    parser->control_len--;
    for (int k = 0; k < levels; k++) {
        parser_push_control(parser, "else");
        parser->control_stack[parser->control_len - 1].end_label = k == 0 ? end_label : NULL;
        parser->control_stack[parser->control_len - 1].chain = k == 0 ? chain - levels : 0;
    }
    if (parser->control_len + 1 > parser->control_cap) {
        parser->control_cap = parser->control_cap * 2 + 16;
        parser->control_stack = xrealloc(parser->control_stack, parser->control_cap * sizeof(*parser->control_stack));
    }
    parser->control_stack[parser->control_len++] = saved;
}

static void parser_close_if_frame(Parser *parser) {
    __typeof__(parser->control_stack[0]) *f = &parser->control_stack[parser->control_len - 1];
    Op op = {0};
    op.kind = OP_LABEL;
    if (strcmp(f->type, "else") != 0 && f->false_label) {
        op.data.label = str_dup(f->false_label);
        parser_emit_op(parser, op);
    }
    if (f->end_label) {
        op.data.label = str_dup(f->end_label);
        parser_emit_op(parser, op);
    }
    parser->control_len--;
}

/* Before an `end` closes the innermost if/else frame. */
static void parser_flexible_end(Parser *parser) {
    bool in_definition = parser->current_def && parser->current_def->terminator
                         && strcmp(parser->current_def->terminator, "end") == 0;
    int open_controls = 0;
    for (size_t i = 0; i < parser->control_len; i++) {
        /* `begin ... again` frames ("loop" here) close with `again`, not `end`. */
        if (strcmp(parser->control_stack[i].type, "loop") != 0) open_controls++;
    }
    int chain = parser->control_stack[parser->control_len - 1].chain;
    int free_after = -1;
    if (chain) {
        free_after = parser_free_end_count(parser, parser->pos);
        int surplus = free_after - (in_definition ? 1 : 0) - (open_controls - 1);
        if (surplus > 0) {
            int levels = surplus < chain ? surplus : chain;
            parser_unmerge_else_chain(parser, levels);
            open_controls += levels;
        }
    }
    if (parser->control_len == 1) return;
    if (free_after < 0) free_after = parser_free_end_count(parser, parser->pos);
    int later_ends = free_after - (in_definition ? 1 : 0);
    if (later_ends < 0) later_ends = 0;
    /* Close trailing if/else frames this `end` would otherwise leave open,
     * keeping the innermost for the `end` itself. */
    int to_close = open_controls - 1 - later_ends;
    while (to_close > 0 && parser->control_len > 1 && parser_is_if_frame(parser, parser->control_len - 1)) {
        parser_close_if_frame(parser);
        to_close--;
    }
}

/* The parser and VM state when the current token started, put back when a
 * compile error in it is resumed. */
typedef struct {
    int64_t point_id;
    size_t pos;
    Token last;
    bool has_last;
    size_t control_len, definition_stack_len, forms_len, body_len, exp_ctx_len, macro_ctx_len;
    Definition *current_def;
    bool macro_body_active, macro_recording_active;
    CtValueVec stack;
    size_t rstack_len, call_len, loop_len, with_len, unquote_len;
    TokenVec *emit_out;
} ParseSnapshot;

static ParseSnapshot g_parse_snapshot;
static bool g_parse_snapshot_set;

static void parser_mark_restore_point(Parser *parser) {
    if (g_recovery_chain.active && strcmp(g_recovery_chain.stage, "parse") == 0) {
        if (g_recovery_chain.retrying) {
            /* The retried token went through: recovery succeeded. */
            recovery_finish_chain(parser->ct_vm, "parse", "success", ct_make_nil());
        } else {
            g_recovery_chain.retrying = true;
        }
    }
    /* Each token is a restore point; the state to put back, and the
     * message of an error a handler may repair, are kept only while
     * someone listens for errors. */
    Token next = parser_peek_token(parser);
    Token *token = next.lexeme ? &next : NULL;
    int64_t point_id = restore_point_add("parse", parser->pos, token,
                                         parser->has_last_token ? &parser->last_token : NULL);
    g_ct_op_loc = NULL;
    g_diag_at_set = false;
    g_diag_line = 0;
    g_last_raised_code = NULL;
    if (!recovery_listening()) {
        g_parse_snapshot_set = false;
        if (g_cli_diagnostics) {
            /* l2c reports errors from what they print: what came before passes on. */
            l2_capture_flush();
            l2_capture_begin();
        } else {
            l2_capture_end();
        }
        return;
    }
    l2_capture_flush();
    l2_capture_begin();
    ParseSnapshot *snap = &g_parse_snapshot;
    CompileTimeVM *vm = parser->ct_vm;
    snap->point_id = point_id;
    snap->pos = parser->pos;
    snap->last = parser->last_token;
    snap->has_last = parser->has_last_token;
    snap->control_len = parser->control_len;
    snap->exp_ctx_len = parser->exp_ctx_len;
    snap->macro_ctx_len = parser->macro_ctx_len;
    snap->definition_stack_len = parser->definition_stack_len;
    snap->forms_len = parser->module.forms.len;
    snap->current_def = parser->current_def;
    snap->body_len = parser->current_def ? parser->current_def->body.len : 0;
    snap->macro_body_active = parser->macro_body.active;
    snap->macro_recording_active = parser->macro_recording.active;
    if (vm) {
        snap->stack.len = 0;
        for (size_t i = 0; i < vm->stack.len; i++) VEC_PUSH(&snap->stack, vm->stack.data[i]);
        snap->rstack_len = vm->rstack.len;
        snap->call_len = vm->call_stack.len;
        snap->loop_len = vm->loop_remaining.len;
        snap->with_len = vm->with_len;
        snap->unquote_len = vm->unquote_depths.len;
        snap->emit_out = vm->emit_out;
    }
    g_parse_snapshot_set = true;
}

static void parser_restore_snapshot(Parser *parser, RestorePoint *selected) {
    ParseSnapshot *snap = &g_parse_snapshot;
    CompileTimeVM *vm = parser->ct_vm;
    if (parser->nested_tokens) {
        parser->tokens = parser->outer_tokens;
        parser->tokenizer_exhausted = parser->outer_exhausted;
        parser->nested_tokens = 0;
    }
    parser->control_len = snap->control_len;
    parser->exp_ctx_len = snap->exp_ctx_len;
    parser->macro_ctx_len = snap->macro_ctx_len;
    parser->definition_stack_len = snap->definition_stack_len;
    /* Forms stay: a handler may have registered definitions (as in the
     * Python compiler, which keeps them too). */
    parser->current_def = snap->current_def;
    if (snap->current_def && snap->current_def->body.len > snap->body_len) snap->current_def->body.len = snap->body_len;
    parser->macro_body.active = snap->macro_body_active;
    parser->macro_recording.active = snap->macro_recording_active;
    parser->emit_anchor_set = false;
    if (vm) {
        vm->stack.len = 0;
        for (size_t i = 0; i < snap->stack.len; i++) VEC_PUSH(&vm->stack, snap->stack.data[i]);
        if (vm->rstack.len > snap->rstack_len) vm->rstack.len = snap->rstack_len;
        vm->call_stack.len = snap->call_len;
        vm->loop_remaining.len = vm->loop_begin.len = vm->loop_initial.len = snap->loop_len;
        vm->loop_rdepth.len = snap->loop_len;
        if (vm->with_len > snap->with_len) vm->with_len = snap->with_len;
        vm->unquote_depths.len = snap->unquote_len;
        vm->emit_out = snap->emit_out;
        vm->exit_requested = false;
    }
    parser->pos = selected->pos;
    parser->has_last_token = selected->has_last;
    if (selected->has_last) parser->last_token = selected->last;
}

/* ---- Diagnostics of the compiler program (l2c) --------------------------
 *
 * As the Python compiler reports errors: `error[code]: message`, the
 * location (absolute path:line:column), the source line with a caret under
 * the token, the code's note and the context's (the definition, macro or
 * block being parsed, the compile-time call stack, the word being
 * emitted), then the code's help.  A parse error is reported and parsing
 * goes on at the next top-level form; other errors end the compile.  The
 * count follows ("N error(s) emitted"). */


/* Each code's note and help, as the Python compiler gives them. */
static const struct { const char *code, *hint, *help1, *help2; } diag_help[] = {
    {"parser-unexpected-eof", "the parser reached end-of-file before closing the current construct",
     "add the missing closing token such as `end`, `;`, `}`, `)`, or `]`", NULL},
    {"lexer-unterminated-string", "string literal started but was never closed", "add a closing double quote (\")",
     "escape embedded quotes inside strings"},
    {"parser-unexpected-end", "`end` must close an active definition or control block",
     "remove this `end` or add its matching opener earlier",
     "check nesting around `if`/`else`/`for`/`while`/`begin`/`word`"},
    {"parser-control-underflow", "a control keyword appeared without a matching opener",
     "ensure `else` follows an `if`, and `do` follows `while`",
     "check that every control block starts before it is closed"},
    {"parser-control-mismatch", "a control keyword tried to close a different control frame",
     "verify proper control flow order: `while ... do ... end`, `if ... else ... end`, `for ... end`",
     "check source location notes for where the block was opened"},
    {"parser-macro-unterminated", "macro declarations must end with ';'", "add ';' at the end of the macro body", NULL},
    {"parser-definition-unclosed", "a definition was opened but not closed before end-of-file",
     "add a matching `end` for the current definition", NULL},
    {"parser-control-unclosed", "control-flow blocks must be explicitly closed",
     "add missing `end` tokens for open `if`/`else`/`for`/`while`/`begin` blocks", NULL},
    {"parser-priority-invalid", "priority directives must be immediately followed by a definition",
     "place `word`, `:asm`, `:py`, or `extern` right after `priority`", NULL},
    {"ct-loop-index-unavailable", "`i` is only valid while executing an active `for ... end` loop body",
     "move `i` into the body of a `for ... end` loop", "if you need a manual counter, track it in a variable"},
    {"ct-stack-underflow", "a compile-time word popped more values than were available",
     "check the stack effect of preceding words", "add missing literals/values before this operation"},
    {"emission-unknown-word", "runtime emission could not resolve the referenced word",
     "check spelling and ensure the word is defined/imported before use",
     "if this word is compile-time only, avoid calling it from runtime code"},
    {"emission-compile-only-word", "compile-time-only words cannot be emitted into runtime code",
     "replace with a runtime word, or run the caller at compile time",
     "remove `compile-only` if runtime use is intended"},
    {"emission-extern-variadic-count", "variadic extern lowering requires an explicit literal variadic arg count",
     "push a literal count before the variadic extern word",
     "example: `2 printf` means two extra variadic arguments"},
    {"emission-extern-signature", "extern signature metadata does not match declared stack arity",
     "align extern type list length with declared input count", NULL},
    {"internal-emitter", "the emitter encountered an IR node it cannot lower",
     "check preceding macro/rewrite output for malformed ops", NULL},
    {"internal-parser", "the parser raised an unexpected internal exception",
     "re-run with a minimal reproduction and report this as a compiler bug", NULL},
    {"internal-ct-exception", "unexpected exception while executing compile-time code",
     "re-run with a reduced repro and report this as a compiler bug", NULL},
};

/* L2_FORCE_COLOR, CLICOLOR_FORCE, NO_COLOR, CLICOLOR, then whether stderr
 * is a terminal. */
static int diag_env_flag(const char *name) {
    const char *v = getenv(name);
    if (!v) return -1;
    if (!strcasecmp(v, "1") || !strcasecmp(v, "true") || !strcasecmp(v, "yes") || !strcasecmp(v, "on")) return 1;
    if (!strcasecmp(v, "0") || !strcasecmp(v, "false") || !strcasecmp(v, "no") || !strcasecmp(v, "off")) return 0;
    return -1;
}

static bool diag_color(void) {
    int forced = diag_env_flag("L2_FORCE_COLOR");
    if (forced >= 0) return forced == 1;
    if (diag_env_flag("CLICOLOR_FORCE") == 1) return true;
    if (getenv("NO_COLOR")) return false;
    if (diag_env_flag("CLICOLOR") == 0) return false;
    return isatty(fileno(stderr));
}

typedef struct {
    const char *path;   /* absolute when it can be resolved */
    int line;
    int column;         /* 1-based; 0: none */
    int length;
} DiagWhere;

static const char *diag_absolute(const char *path) {
    static StrMap cache;
    static bool ready = false;
    if (!path) return NULL;
    if (!ready) {
        strmap_init(&cache);
        ready = true;
    }
    const char *known = (const char *)strmap_get(&cache, path);
    if (known) return known;
    char *resolved = realpath(path, NULL);
    char *value = resolved ? resolved : str_dup(path);
    strmap_set(&cache, path, value);
    return value;
}

static DiagWhere diag_where_loc(SourceLocation *loc, int length) {
    DiagWhere w = {0};
    if (!loc) return w;
    w.path = diag_absolute(loc->full_path ? loc->full_path : loc->path);
    w.line = loc->line;
    w.column = loc->column + 1;
    w.length = length > 0 ? length : 1;
    return w;
}

static DiagWhere diag_where_token(Parser *parser, const Token *t) {
    DiagWhere w = {0};
    if (!parser || !t || !t->lexeme) return w;
    size_t n = strlen(t->lexeme);
    return diag_where_loc(location_for_token(parser, *t), strchr(t->lexeme, '\n') ? 1 : (int)n);
}

/* Line `line` of the file, or NULL. */
static char *diag_source_line(const char *path, int line) {
    static char *cached_path = NULL;
    static char *cached_text = NULL;
    if (!path || line <= 0) return NULL;
    if (!cached_path || strcmp(cached_path, path) != 0) {
        free(cached_path);
        free(cached_text);
        cached_path = str_dup(path);
        cached_text = read_text_file(path);
    }
    if (!cached_text) return NULL;
    const char *p = cached_text;
    for (int k = 1; k < line; k++) {
        p = strchr(p, '\n');
        if (!p) return NULL;
        p++;
    }
    size_t len = strcspn(p, "\n");
    if (len && p[len - 1] == '\r') len--;
    if (!*p && line > 1) return NULL;
    return ct_strndup(p, len);
}

/* The diagnostics of the compile, as printed, in the order they came (the
 * Python compiler prints them together at the end), and the warnings
 * among them. */
static StrVec g_diag_out;
static int g_diag_warnings = 0;

static void diag_print_level(const char *level, const char *code, const char *message, DiagWhere where, StrVec *notes,
                             StrVec *helps) {
    bool color = diag_color();
    const char *red = !color ? "" : strcmp(level, "error") == 0 ? "\033[1;31m"
                                     : strcmp(level, "warning") == 0 ? "\033[1;33m" : "\033[1;34m";
    const char *blue = color ? "\033[1;34m" : "";
    const char *cyan = color ? "\033[1;36m" : "", *bold = color ? "\033[1m" : "";
    const char *dim = color ? "\033[2m" : "", *rst = color ? "\033[0m" : "";
    char *text = NULL;
    size_t text_len = 0;
    FILE *out = open_memstream(&text, &text_len);
    if (code && *code) fprintf(out, "%s%s%s[%s]%s%s: %s%s\n", red, level, dim, code, rst, bold, message, rst);
    else fprintf(out, "%s%s%s%s: %s%s\n", red, level, rst, bold, message, rst);
    if (where.path && where.line > 0) {
        fprintf(out, "  %s-->%s %s:%d", blue, rst, where.path, where.line);
        if (where.column > 0) fprintf(out, ":%d", where.column);
        fputc('\n', out);
        char *src = diag_source_line(where.path, where.line);
        if (src) {
            char line_no[16];
            snprintf(line_no, sizeof line_no, "%d", where.line);
            int pad = (int)strlen(line_no);
            fprintf(out, "  %s%*s |%s\n", blue, pad, "", rst);
            fprintf(out, "  %s%s |%s %s\n", blue, line_no, rst, src);
            if (where.column > 0) {
                fprintf(out, "  %s%*s |%s %*s%s", blue, pad, "", rst, where.column - 1, "", red);
                for (int k = 0; k < (where.length > 0 ? where.length : 1); k++) fputc('^', out);
                fprintf(out, "%s\n", rst);
            }
            for (size_t i = 0; i < notes->len; i++) {
                fprintf(out, "  %s%*s |%s %s= note: %s%s\n", blue, pad, "", rst, cyan, notes->data[i], rst);
            }
            if (helps->len) {
                fprintf(out, "  %s%*s |%s\n", blue, pad, "", rst);
                for (size_t i = 0; i < helps->len; i++) {
                    fprintf(out, "  %s%*s = %shelp%s: %s\n", blue, pad, "", cyan, rst, helps->data[i]);
                }
            }
            free(src);
        }
    } else {
        for (size_t i = 0; i < notes->len; i++) fprintf(out, "  %s= note: %s%s\n", cyan, notes->data[i], rst);
        for (size_t i = 0; i < helps->len; i++) fprintf(out, "  %shelp%s: %s\n", cyan, rst, helps->data[i]);
    }
    fclose(out);
    VEC_PUSH(&g_diag_out, text);
    if (strcmp(level, "warning") == 0) g_diag_warnings++;
}

static void diag_print(const char *code, const char *message, DiagWhere where, StrVec *notes, StrVec *helps) {
    diag_print_level("error", code, message, where, notes, helps);
}

/* Prints the diagnostics recorded so far, then their count ("N error(s)
 * and M warning(s) emitted"). */
static void diag_flush(void) {
    l2_capture_end();
    for (size_t i = 0; i < g_diag_out.len; i++) {
        fputs(g_diag_out.data[i], stderr);
        free(g_diag_out.data[i]);
    }
    g_diag_out.len = 0;
    if (g_diag_errors && g_diag_warnings) {
        fprintf(stderr, "\n%d error(s) and %d warning(s) emitted\n", g_diag_errors, g_diag_warnings);
    } else if (g_diag_errors) {
        fprintf(stderr, "\n%d error(s) emitted\n", g_diag_errors);
    } else if (g_diag_warnings) {
        fprintf(stderr, "\n%d warning(s) emitted\n", g_diag_warnings);
    }
    g_diag_warnings = 0;
    fflush(stderr);
}

/* The name of a control frame, as the Python compiler names it. */
static const char *diag_frame_name(Parser *parser, size_t index) {
    /* C's `while` frame is "begin", its `begin` frame "loop". */
    const char *type = parser->control_stack[index].type;
    if (strcmp(type, "begin") == 0) return parser->control_stack[index].do_seen ? "while" : "while_open";
    if (strcmp(type, "loop") == 0) return "begin";
    if (strcmp(type, "elif") == 0) return "if";
    return type;
}

static void diag_context_notes(Parser *parser, StrVec *notes) {
    if (!parser) return;
    if (parser->current_def) VEC_PUSH(notes, str_printf("while parsing definition '%s'", parser->current_def->name));
    if (parser->macro_body.active && parser->macro_body.name) {
        VEC_PUSH(notes, str_printf("while parsing macro '%s'", parser->macro_body.name));
    }
    if (parser->control_len) {
        size_t top = parser->control_len - 1;
        const char *name = diag_frame_name(parser, top);
        if (parser->control_stack[top].line > 0) {
            Token at = {0};
            at.lexeme = (char *)"";
            at.line = parser->control_stack[top].line;
            at.column = parser->control_stack[top].column;
            SourceLocation *loc = location_for_token(parser, at);
            VEC_PUSH(notes, str_printf("inside '%s' block opened at %d:%d", name, loc->line, loc->column + 1));
        } else {
            VEC_PUSH(notes, str_printf("inside '%s' block", name));
        }
    }
}

/* Whether an error of this category stops the compile (as an error the
 * Python compiler raises past its parser) or parsing goes on. */
static bool diag_recoverable(const char *category) {
    /* A lexer error is not among them: the Python compiler reads all the
     * tokens before it parses. */
    static const char *const kinds[] = {"parser_error", "macro_error", "definition_error", "import_error",
                                        "preprocessor_error", NULL};
    for (size_t i = 0; kinds[i]; i++) {
        if (category && strcmp(category, kinds[i]) == 0) return true;
    }
    return false;
}

static void diag_add_unique(StrVec *notes, char *note) {
    for (size_t i = 0; i < notes->len; i++) {
        if (strcmp(notes->data[i], note) == 0) {
            free(note);
            return;
        }
    }
    VEC_PUSH(notes, note);
}

/* Reports an error the C compiler printed (`text`, its captured stderr):
 * other output is passed on, the first "[error] " line is the message (a
 * leading "[code] " names the code), "compile-time call stack:" and its
 * "  - word" lines become a note, other error lines notes.  Returns whether
 * parsing may go on. */
static bool diag_report_text(Parser *parser, const char *text, const char *extra_note) {
    char *message = NULL;
    StrVec notes, helps, stack;
    VEC_INIT(&notes);
    VEC_INIT(&helps);
    VEC_INIT(&stack);
    bool in_stack = false;
    const char *p = text ? text : "";
    while (*p) {
        size_t len = strcspn(p, "\n");
        char *line = ct_strndup(p, len);
        p += len + (p[len] == '\n');
        if (in_stack && strncmp(line, "  - ", 4) == 0) {
            VEC_PUSH(&stack, str_dup(line + 4));
            free(line);
            continue;
        }
        in_stack = false;
        if (strncmp(line, "[error] ", 8) != 0) {
            if (!message) {
                fputs(line, stderr);      /* the program's own output */
                fputc('\n', stderr);
            } else if (*line) {
                diag_add_unique(&notes, str_dup(line));
            }
            free(line);
            continue;
        }
        const char *body = line + 8;
        if (strcmp(body, "compile-time call stack:") == 0) {
            in_stack = true;
        } else if (strncmp(body, "note: ", 6) == 0) {
            diag_add_unique(&notes, str_dup(body + 6));
        } else if (!message) {
            message = str_dup(body);
        } else {
            diag_add_unique(&notes, str_dup(body));
        }
        free(line);
    }
    if (!message) message = str_dup("compilation failed");
    /* "[code] message" */
    char *code_given = NULL;
    if (message[0] == '[') {
        const char *close = strstr(message, "] ");
        if (close && close - message > 1 && !memchr(message, ' ', (size_t)(close - message))) {
            code_given = ct_strndup(message + 1, (size_t)(close - message - 1));
            char *rest = str_dup(close + 2);
            free(message);
            message = rest;
        }
    }
    const char *code = NULL, *category = NULL, *phase = NULL;
    if (code_given) g_pending_error_code = code_given;
    else if (!g_pending_error_code && g_last_raised_code) g_pending_error_code = g_last_raised_code;
    g_last_raised_code = NULL;
    l2_error_code_of(message, &code, &category, &phase);
    if (code_given && strcmp(code, code_given) != 0) {
        code = code_given;            /* a code the table does not list */
        category = strncmp(code_given, "parser-", 7) == 0 ? "parser_error"
                   : strncmp(code_given, "macro-", 6) == 0 ? "macro_error"
                   : strncmp(code_given, "import-", 7) == 0 ? "import_error" : "unclassified_error";
    }
    if (strcmp(code, "compile-error") == 0) code = NULL;   /* not one the Python compiler names */
    /* The emitter's message names its phase; the Python compiler's does not. */
    size_t ml = strlen(message);
    if (code && strcmp(code, "emission-unknown-word") == 0 && ml > 16
        && strcmp(message + ml - 16, " during emission") == 0) {
        message[ml - 16] = 0;
    }
    bool ct_error = category && (strcmp(category, "ct_execution_error") == 0 || strcmp(category, "ct_diagnostic") == 0);
    DiagWhere where = {0};
    if (g_diag_at_set) {
        where = diag_where_token(parser, &g_diag_at);
        if (g_diag_line > 0) {
            where.line = g_diag_line;
            where.column = g_diag_column;
            where.length = 1;
            char *src = diag_source_line(where.path, where.line);
            if (src && where.column > 0 && (size_t)where.column <= strlen(src)) {
                size_t n = 0;
                while (src[where.column - 1 + n] && !isspace((unsigned char)src[where.column - 1 + n])) n++;
                if (n) where.length = (int)n;
            }
            free(src);
        }
        g_diag_at_set = false;
        g_diag_line = 0;
    } else if (g_in_emission && g_emit_loc) {
        where = diag_where_loc(g_emit_loc, 1);
    } else if (ct_error && g_ct_op_loc) {
        where = diag_where_loc(g_ct_op_loc, 1);
    } else if (parser && parser->has_last_token) {
        where = diag_where_token(parser, &parser->last_token);
    }
    StrVec all;
    VEC_INIT(&all);
    for (size_t i = 0; code && i < ARRAY_LEN(diag_help); i++) {
        if (strcmp(diag_help[i].code, code) == 0) {
            VEC_PUSH(&all, str_dup(diag_help[i].hint));
            if (diag_help[i].help1) VEC_PUSH(&helps, str_dup(diag_help[i].help1));
            if (diag_help[i].help2) VEC_PUSH(&helps, str_dup(diag_help[i].help2));
        }
    }
    if (stack.len) {
        char *joined = str_dup("compile-time stack: ");
        for (size_t i = 0; i < stack.len; i++) {
            char *more = str_printf("%s%s%s", joined, i ? " -> " : "", stack.data[i]);
            free(joined);
            joined = more;
        }
        VEC_PUSH(&all, joined);
    }
    StrVec related;
    VEC_INIT(&related);
    for (size_t i = 0; i < notes.len; i++) {
        if (strncmp(notes.data[i], "raised by compile-time code at: ", 32) == 0) VEC_PUSH(&related, notes.data[i]);
        else VEC_PUSH(&all, notes.data[i]);
    }
    if (extra_note) VEC_PUSH(&all, str_dup(extra_note));
    if (g_in_emission && g_emit_word) {
        VEC_PUSH(&all, str_printf("while emitting '%s'", g_emit_word));
    } else if (!ct_error && !(category && strcmp(category, "lexer_error") == 0)) {
        diag_context_notes(parser, &all);
    }
    for (size_t i = 0; i < related.len; i++) VEC_PUSH(&all, related.data[i]);
    diag_print(code, message, where, &all, &helps);
    g_diag_errors++;
    bool go_on = diag_recoverable(category) && !g_in_emission;
    free(message);
    free(code_given);
    return go_on;
}

/* Reports an error found at `at` with a known code (the checks at the end
 * of the input). */
static void diag_report(Parser *parser, const char *code, const char *message, const Token *at) {
    StrVec notes, helps;
    VEC_INIT(&notes);
    VEC_INIT(&helps);
    for (size_t i = 0; i < ARRAY_LEN(diag_help); i++) {
        if (strcmp(diag_help[i].code, code) == 0) {
            VEC_PUSH(&notes, str_dup(diag_help[i].hint));
            if (diag_help[i].help1) VEC_PUSH(&helps, str_dup(diag_help[i].help1));
            if (diag_help[i].help2) VEC_PUSH(&helps, str_dup(diag_help[i].help2));
        }
    }
    diag_print(code, message, diag_where_token(parser, at), &notes, &helps);
    g_diag_errors++;
}

/* The errors reported: their count, and the compile fails. */
static void diag_finish(void) {
    if (!g_diag_errors) return;
    diag_flush();
    g_l2_exit_guard = NULL;
    exit(1);
}


/* A warning (or, under --Werror, an error) of a category, at a token. */
static void diag_warn(Parser *parser, const char *code, const char *message, const Token *at) {
    StrVec notes, helps;
    VEC_INIT(&notes);
    VEC_INIT(&helps);
    diag_print_level(g_werror ? "error" : "warning", code, message, diag_where_token(parser, at), &notes, &helps);
    if (g_werror) g_diag_errors++;
}

/* A warning at a token (one -W does not govern). */
static void diag_warning_at(Parser *parser, const char *code, const char *message, const Token *at) {
    StrVec notes, helps;
    VEC_INIT(&notes);
    VEC_INIT(&helps);
    diag_print_level("warning", code, message, diag_where_token(parser, at), &notes, &helps);
}

/* A warning or note at the compile-time op running (ct-diagnostic-*). */
static void diag_ct_note(const char *level, const char *code, const char *message) {
    StrVec notes, helps;
    VEC_INIT(&notes);
    VEC_INIT(&helps);
    diag_print_level(level, code, message, diag_where_loc(g_ct_op_loc, 1), &notes, &helps);
}

/* A control keyword whose frame is not the innermost open one (as the
 * Python compiler words it): no frame open, or another one. */
static void parser_control_error(Parser *parser, const char *keyword, const char *wanted) {
    if (!parser->control_len) {
        fprintf(stderr, "[error] [parser-control-underflow] '%s' without a matching %s\n", keyword, wanted);
        exit(1);
    }
    size_t top = parser->control_len - 1;
    char *opened = str_dup("");
    if (parser->control_stack[top].line > 0) {
        Token at = {0};
        at.lexeme = (char *)"";
        at.line = parser->control_stack[top].line;
        at.column = parser->control_stack[top].column;
        free(opened);
        opened = str_printf(" (opened at %s)", parser_token_at(parser, at));
    }
    fprintf(stderr, "[error] [parser-control-mismatch] '%s' needs an open %s, but the innermost open block is '%s'%s\n",
            keyword, wanted, diag_frame_name(parser, top), opened);
    exit(1);
}

/* After a parse error: on to the next top-level form.  Inside a word
 * definition that is the `end` in column 0 that ends it, or the next
 * definition keyword (outside a quotation); inside a macro body its `;`;
 * at top level the next `;`, `end` or definition keyword.  The state of the
 * form being parsed is dropped. */
static void parser_skip_to_recovery_point(Parser *parser) {
    static const char *const resume[] = {"word", ":asm", ":py", "extern", "macro", "const", "import", "inline",
                                         "preserve", "priority", NULL};
    if (parser->nested_tokens) {
        parser->tokens = parser->outer_tokens;
        parser->tokenizer_exhausted = parser->outer_exhausted;
        parser->nested_tokens = 0;
    }
    bool in_word = parser->current_def != NULL;
    bool in_macro = parser->macro_body.active || parser->macro_recording.active;
    bool in_quotation = false;
    for (;;) {
        Token t = parser_peek_token(parser);
        if (!t.lexeme) break;
        const char *lex = t.lexeme;
        bool is_resume = false;
        for (size_t i = 0; resume[i] && !is_resume; i++) is_resume = strcmp(lex, resume[i]) == 0;
        if (strcmp(lex, "`") == 0) {
            in_quotation = !in_quotation;
        } else if (in_quotation) {
            /* quoted code is data */
        } else if (is_resume) {
            break;                    /* the main loop picks the next form up */
        } else if (in_word) {
            if (strcmp(lex, "end") == 0 && t.column == 0) {
                parser_next_token(parser);
                break;
            }
        } else if (strcmp(lex, ";") == 0 || (strcmp(lex, "end") == 0 && !in_macro)) {
            parser_next_token(parser);
            break;
        }
        parser_next_token(parser);
    }
    parser->control_len = 0;
    parser->current_def = NULL;
    parser->definition_stack_len = 0;
    parser->macro_body.active = false;
    parser->macro_recording.active = false;
    parser->pending_inline_def = false;
    parser->pending_preserve_def = false;
    parser->emit_anchor_set = false;
    parser->exp_ctx_len = 0;
    parser->macro_ctx_len = 0;
}

static void parser_run_loop_body(Parser *parser);

/* ---- Frontend units in the parser ---------------------------------------- */

static void frontend_error(const char *code, const char *message) {
    fprintf(stderr, "[error] [%s] %s\n", code, message);
    exit(1);
}

/* The implementation file of a frontend, defined (once per compilation). */
static void parser_load_frontend(Parser *parser, const char *impl) {
    char *key = str_printf("\001frontend-impl:%s", impl);
    bool seen = l2_import_seen(key);
    free(key);
    if (seen) return;
    StrMap visited;
    strmap_init(&visited);
    FileSpanVec spans;
    VEC_INIT(&spans);
    int lines = 1;
    /* Files the compilation already imported are not read again. */
    if (g_l2_imports_seen_ready) {
        for (size_t i = 0; i < g_l2_imports_seen.cap; i++) {
            if (g_l2_imports_seen.keys[i] && g_l2_imports_seen.values[i]) {
                strmap_set(&visited, g_l2_imports_seen.keys[i], (void *)1);
            }
        }
    }
    char *text = expand_imports(impl, g_l2_include_dirs, &visited, &spans, &lines);
    strmap_free(&visited);
    Tokenizer tokenizer;
    tokenizer_init(&tokenizer, parser->reader, text);      /* text stays alive: the tokens point into it */
    tokenizer.path = str_dup(impl);
    TokenVec tokens;
    VEC_INIT(&tokens);
    Token tok;
    while (tokenizer_next(&tokenizer, &tok)) VEC_PUSH(&tokens, tok);
    parser_subparse(parser, tokens);
}

/* Runs the frontend of unit `index`: its tokens (and an end marker) are read
 * next. */
static void parser_frontend_unit(Parser *parser, size_t index) {
    FrontendUnit *unit = &g_fe_units[index];
    parser_load_frontend(parser, unit->impl);
    unit = &g_fe_units[index];
    CompileTimeVM *vm = parser->ct_vm;
    Word *word = dictionary_lookup(parser->dictionary, unit->entry);
    if (!word || word->runtime_only) {
        char *msg = str_printf("frontend entry point '%s' %s (implementation %s, selected at %s:%d)", unit->entry,
                               word ? "is runtime-only" : "is not defined", unit->impl, unit->path,
                               unit->header.line);
        frontend_error("frontend-entry-unavailable", msg);
    }
    size_t depth = vm->stack.len;
    ct_stack_push(&vm->stack, ct_make_str(unit->text));
    ct_stack_push(&vm->stack, ct_make_str(unit->path));
    jmp_buf guard;
    jmp_buf *outer = g_l2_exit_guard;
    if (setjmp(guard) == 0) {
        g_l2_exit_guard = &guard;
        ct_word_call(vm, word);
        g_l2_exit_guard = outer;
    } else {
        g_l2_exit_guard = outer;
        char *msg = str_printf("frontend entry point '%s' failed on %s", unit->entry, unit->path);
        frontend_error("frontend-entry-failed", msg);
    }
    if (vm->stack.len != depth + 1 || vm->stack.data[depth].kind != CT_LIST) {
        char *msg = str_printf("frontend entry point '%s' must leave exactly one token list for %s, left %zu "
                               "value(s)", unit->entry, unit->path, vm->stack.len - depth);
        frontend_error("frontend-invalid-result", msg);
    }
    CtList *result = vm->stack.data[depth].as.list;
    vm->stack.len = depth;
    TokenVec out;
    VEC_INIT(&out);
    for (size_t i = 0; i < result->items.len; i++) {
        CtValue item = result->items.data[i];
        if (item.kind != CT_TOKEN) {
            char *msg = str_printf("frontend entry point '%s' returned a %s at index %zu for %s; expected tokens",
                                   unit->entry, ct_kind_name(item.kind), i, unit->path);
            frontend_error("frontend-invalid-result", msg);
        }
        Token t = token_derive(&item.as.token, item.as.token.lexeme, "frontend", unit->entry, &unit->header, NULL);
        t.canonical = true;
        VEC_PUSH(&out, t);
    }
    Token end = token_copy_with(&unit->header, "\001frontend-end");
    VEC_PUSH(&out, end);
    if (parser->fe_len == parser->fe_cap) {
        parser->fe_cap = parser->fe_cap ? parser->fe_cap * 2 : 4;
        parser->fe_stack = xrealloc(parser->fe_stack, parser->fe_cap * sizeof(size_t));
    }
    parser->fe_stack[parser->fe_len++] = index;
    parser_inject_tokens(parser, &out);
}

/* `import "path"` in a frontend's output. */
static void parser_frontend_import(Parser *parser, Token import_tok) {
    FrontendUnit *current = &g_fe_units[parser->fe_stack[parser->fe_len - 1]];
    Token target = parser_next_token(parser);
    char *path = NULL;
    if (!target.lexeme || !parse_string_literal(target.lexeme, &path) || !path[0]) {
        frontend_error("import-malformed", "in a frontend's output, import takes a \"quoted\" path");
    }
    char *dir = path_dirname(current->path[0] == '<' ? "." : current->path);
    char *resolved = resolve_import(dir, path, g_l2_include_dirs);
    free(dir);
    if (!resolved) {
        char *msg = str_printf("cannot import '%s' from %s", path, current->path);
        frontend_error("import-unresolved", msg);
    }
    free(path);
    if (l2_import_seen(resolved)) {
        free(resolved);
        return;
    }
    char *text = read_text_file(resolved);
    if (!text) {
        char *msg = str_printf("cannot read %s", resolved);
        frontend_error("import-unresolved", msg);
    }
    char *impl = NULL, *entry = NULL;
    Token at;
    size_t index;
    if (frontend_header(text, resolved, &impl, &entry, &at)) {
        char *rdir = path_dirname(resolved);
        char *found = resolve_import(rdir, impl, g_l2_include_dirs);
        free(rdir);
        if (!found) {
            char *msg = str_printf("frontend implementation '%s' not found for %s:%d", impl, resolved, at.line);
            frontend_error("frontend-implementation-unavailable", msg);
        }
        at.src = text;
        index = frontend_unit_add(resolved, text, found, entry, at);
        free(impl);
    } else {
        /* A file without a header uses the importing file's frontend. */
        index = frontend_unit_add(resolved, text, str_dup(current->impl), str_dup(current->entry), import_tok);
    }
    free(resolved);
    parser_frontend_unit(parser, index);
}

/* word.compile.begin and compile (a definition starts), word.compile.end
 * (it is complete), as the Python compiler publishes them. */
static void parser_publish_definition(Parser *parser, const char *name, const char *kind, Token *at, size_t size) {
    if (!l2_events_enabled || !l2_event_sub_len || !parser->ct_vm) return;
    CtMap *payload = ct_map_new();
    ct_map_put(payload, ct_str_key("name"), ct_make_str(name));
    ct_map_put(payload, ct_str_key("kind"), ct_make_str(kind));
    if (at) {
        CtMap *loc = ct_map_new();
        ct_map_put(loc, ct_str_key("path"), ct_make_str(at->src_path ? at->src_path : "<eval>"));
        ct_map_put(loc, ct_str_key("line"), ct_make_int(at->line));
        ct_map_put(loc, ct_str_key("column"), ct_make_int(at->column));
        ct_map_put(payload, ct_str_key("source_location"), ct_make_map(loc));
        ct_map_put(payload, ct_str_key("phase"), ct_make_str("begin"));
        ct_event_publish(parser->ct_vm, "word.compile.begin", ct_make_map(payload), NULL);
        ct_event_publish(parser->ct_vm, "compile", ct_make_map(payload), NULL);
    } else {
        ct_map_put(payload, ct_str_key("duration_ns"), ct_make_int(0));
        ct_map_put(payload, ct_str_key("size_bytes"), ct_make_int((int64_t)size));
        ct_event_publish(parser->ct_vm, "word.compile.end", ct_make_map(payload), NULL);
    }
}

/* The parser's main loop: handles tokens until the input ends.  Also run
 * on a token list of its own to recompile a macro body (ct-macro-set).  The
 * outermost run catches compile errors for recovery (see
 * recovery_dispatch); nested runs leave them to it. */
static void parser_run_loop(Parser *parser) {
    if (parser->run_depth > 0) {
        parser->run_depth++;
        parser_run_loop_body(parser);
        parser->run_depth--;
        return;
    }
    for (;;) {
        jmp_buf guard;
        jmp_buf *outer = g_l2_exit_guard;
        parser->run_depth = 1;
        g_parse_snapshot_set = false;
        if (setjmp(guard) == 0) {
            g_l2_exit_guard = &guard;
            parser_run_loop_body(parser);
            g_l2_exit_guard = outer;
            parser->run_depth = 0;
            l2_capture_end();
            return;
        }
        g_l2_exit_guard = outer;
        parser->run_depth = 0;
        char *text = l2_capture_take();
        char *note = NULL;
        RestorePoint *selected = NULL;
        if (g_parse_snapshot_set && parser->ct_vm) {
            /* Handlers may parse (ct-definition-register-source): those
             * runs are nested ones, which neither mark restore points nor
             * catch errors. */
            parser->run_depth = 1;
            selected = recovery_dispatch(parser->ct_vm, "parse", g_parse_snapshot.point_id, text, &note);
            parser->run_depth = 0;
        }
        if (!selected && g_cli_diagnostics) {
            bool go_on = diag_report_text(parser, text, note);
            free(text);
            free(note);
            if (!go_on || g_diag_errors >= g_diag_max_errors) diag_finish();
            parser_skip_to_recovery_point(parser);
            continue;
        }
        if (!selected) {
            fputs(text, stderr);
            if (note) fprintf(stderr, "[error] note: %s\n", note);
            free(text);
            free(note);
            exit(1);
        }
        free(text);
        parser_restore_snapshot(parser, selected);
    }
}

static void parser_run_loop_body(Parser *parser) {
    while (!parser_eof(parser)) {
        if (parser->run_depth == 1) parser_mark_restore_point(parser);
        Token token = parser_next_token(parser);
        if (!token.lexeme) {
            break;
        }
        if (token.lexeme[0] == '\001') {
            if (strcmp(token.lexeme, "\001frontend-unit") == 0) {
                Token index = parser_next_token(parser);
                parser_frontend_unit(parser, (size_t)strtoul(index.lexeme ? index.lexeme : "0", NULL, 10));
                continue;
            }
            if (strcmp(token.lexeme, "\001frontend-end") == 0) {
                if (parser->fe_len) parser->fe_len--;
                continue;
            }
        }
        if (parser->fe_len && token.canonical && strcmp(token.lexeme, "import") == 0) {
            parser_frontend_import(parser, token);
            continue;
        }
        if (parser->macro_recording.active) {
            if (strcmp(token.lexeme, ";") == 0) {
                parser_finish_macro(parser);
            } else {
                VEC_PUSH(&parser->macro_recording.tokens, str_dup(token.lexeme));
            }
            continue;
        }
        /* Reader rewrites, then the language packs' token hooks, then
         * grammar rewrites: a rewrite replaces tokens at the cursor and the
         * loop reads the replacement. */
        /* A frontend's tokens are read as they are. */
        if (!token.canonical) {
            if (parser->rewrites && parser_try_rewrite(parser, 0)) continue;
            if (parser->pack_len && parser_run_pack_hooks(parser, token)) continue;
            if (parser->rewrites && parser_try_rewrite(parser, 1)) continue;
        }
        if (parser->macro_body.active && strcmp(token.lexeme, ";") == 0
                && parser->control_len == parser->macro_body.control_depth) {
            parser_finish_macro_body(parser);
            continue;
        }
        if (parser->current_def && strcmp(token.lexeme, "`") == 0) {
            parser_parse_quotation(parser);
            continue;
        }
        if (strncmp(token.lexeme, L2_QUOTE_MARKER, strlen(L2_QUOTE_MARKER)) == 0) {
            size_t index = (size_t)strtoul(token.lexeme + strlen(L2_QUOTE_MARKER), NULL, 10);
            parser_emit_syntax(parser, parser->pending_quotes[index]);
            continue;
        }
        if (token.lexeme[0] == '$' && token.lexeme[1] && parser_match_binds(parser, token.lexeme + 1)) {
            Op op = {0};
            op.kind = OP_BINDING;
            op.data.word = str_dup(token.lexeme + 1);
            parser_emit_op(parser, op);
            continue;
        }
        if (parser->macro_body.active && token.lexeme[0] == '$' && token.lexeme[1]) {
            bool bound = false;
            for (int i = 0; i < parser->macro_body.param_count && !bound; i++) {
                if (strcmp(token.lexeme + 1, parser->macro_body.params[i]) == 0) {
                    Op op = {0};
                    op.kind = OP_BINDING;
                    op.data.word = str_dup(token.lexeme + 1);
                    parser_emit_op(parser, op);
                    bound = true;
                }
            }
            if (bound) continue;
        }
        if (strcmp(token.lexeme, "{") == 0) {
            parser_handle_bss_list(parser, token);
            continue;
        }
        if (strcmp(token.lexeme, "[") == 0 && parser->control_len
                && parser->control_stack[parser->control_len - 1].match_spec) {
            size_t arrow = parser_match_header_end(parser, parser->pos - 1);
            if (arrow) {
                parser_start_match_clause(parser, parser->pos - 1, arrow);
                continue;
            }
        }
        if (strcmp(token.lexeme, "[") == 0) {
            Op op = {0};
            op.kind = OP_LIST_BEGIN;
            op.data.label = parser_new_label(parser, "list");
            parser_emit_op(parser, op);
            parser_push_control(parser, "list");
            parser->control_stack[parser->control_len - 1].begin_label = op.data.label;
            continue;
        }
        if (strcmp(token.lexeme, "]") == 0) {
            if (!parser->control_len || strcmp(parser->control_stack[parser->control_len - 1].type, "list") != 0) {
                fprintf(stderr, "[error] [parser-control-underflow] ']' without a matching '['\n");
                exit(1);
            }
            char *label = parser->control_stack[parser->control_len - 1].begin_label;
            parser->control_len--;
            Op op = {0};
            op.kind = OP_LIST_END;
            op.data.label = str_dup(label);
            parser_emit_op(parser, op);
            continue;
        }
        if (strcmp(token.lexeme, "word") == 0) {
            if (parser->current_def && !parser->macro_body.active) {
                fprintf(stderr, "[error] 'word' inside the definition of '%s': nested definitions are not "
                        "supported; is an 'end' missing before it, to close '%s'?\n",
                        parser->current_def->name, parser->current_def->name);
                exit(1);
            }
            Token name_tok = parser_next_token(parser);
            if (!name_tok.lexeme) {
                fprintf(stderr, "[error] [parser-definition-name-missing] definition name missing after 'word' at %s\n",
                        parser_token_at(parser, token));
                exit(1);
            }
            Definition *def = (Definition *)xmalloc(sizeof(Definition));
            memset(def, 0, sizeof(Definition));
            def->name = str_dup(name_tok.lexeme);
            VEC_INIT(&def->body);
            def->terminator = str_dup("end");
            fx_read_comment(&token, def->name, &def->fx);
            def->inline_def = parser->pending_inline_def;
            def->preserve_def = parser->pending_preserve_def;
            parser->pending_inline_def = false;
            parser->pending_preserve_def = false;
            parser->current_def = def;
            int64_t priority = parser_take_priority(parser);
            Word *word = dictionary_lookup(parser->dictionary, def->name);
            if (!priority_replaces(word, priority)) {
                /* Loses to a higher-priority definition: parse it, keep the
                 * other. */
                word = (Word *)xmalloc(sizeof(Word));
                memset(word, 0, sizeof(Word));
                word->name = str_dup(def->name);
                word->shadowed = true;
            } else if (!word) {
                word = (Word *)xmalloc(sizeof(Word));
                memset(word, 0, sizeof(Word));
                word->name = str_dup(def->name);
                dictionary_register(parser->dictionary, word);
            }
            word->priority = priority;
            word->prev_definition = word->definition;
            word->prev_asm_def = word->asm_def;
            word->immediate = false;
            word->compile_only = false;
            word->explicit_compile_only = false;
            word->runtime_only = false;
            word->definition = def;
            word->asm_def = NULL;
            /* A word definition replaces a macro or built-in compile-time
             * word of the same name (`emit` inside compile-time code stays
             * the built-in; see ct_execute_nodes_body). */
            /* The stdlib's runtime body of the internal source word keeps its
             * compile-time intrinsic (as in the Python compiler). */
            if (!word->shadowed && strcmp(word->name, "__meta-runtime-source") != 0) {
                word->ct_intrinsic = NULL;
                word->ct_only = false;
            }
            word->macro_body = NULL;
            word->macro_expansion = NULL;
            word->macro_tokens = NULL;
            word->inline_def = def->inline_def;
            word->source_src = token.src;
            word->source_start = token.start;
            word->def_token = token;
            word->has_def_token = true;
            if (parser->definition_stack_len + 1 > parser->definition_stack_cap) {
                parser->definition_stack_cap = parser->definition_stack_cap ? parser->definition_stack_cap * 2 : 8;
                parser->definition_stack = xrealloc(parser->definition_stack, parser->definition_stack_cap * sizeof(Word *));
            }
            parser->definition_stack[parser->definition_stack_len++] = word;
            def->ct_depth = parser->ct_vm ? parser->ct_vm->stack.len : 0;
            {
                /* As in the Python compiler: handlers see the definition's
                 * keyword last, and the definition is not current yet. */
                Token saved_last = parser->last_token;
                Definition *saved_def = parser->current_def;
                parser->last_token = token;
                parser->current_def = NULL;
                parser_publish_definition(parser, def->name, "regular", &name_tok, 0);
                parser->last_token = saved_last;
                parser->current_def = saved_def;
            }
            continue;
        }
        if (strcmp(token.lexeme, "end") == 0) {
            if (parser->control_len && strcmp(parser->control_stack[parser->control_len - 1].type, "list") == 0) {
                fprintf(stderr, "[error] [parser-control-mismatch] 'end' inside an unclosed '[' list literal (missing "
                                "']')\n");
                exit(1);
            }
            if (parser->control_len && parser->control_stack[parser->control_len - 1].frame) {
                parser_close_ct_frame(parser);
                continue;
            }
            if (parser->control_len && parser->control_stack[parser->control_len - 1].match_spec) {
                __typeof__(parser->control_stack[0]) *frame = &parser->control_stack[parser->control_len - 1];
                Op op = {0};
                if (frame->match_open) {
                    op.kind = OP_MATCH_LEAVE;
                    parser_emit_op(parser, op);
                }
                op.kind = OP_LABEL;
                op.data.label = str_dup(frame->end_label);
                parser_emit_op(parser, op);
                parser->control_len--;
                continue;
            }
            if (parser->control_len && parser_is_if_frame(parser, parser->control_len - 1)) {
                parser_flexible_end(parser);
            }
            if (parser->control_len) {
                const char *type = parser->control_stack[parser->control_len - 1].type;
                if (strcmp(type, "if") == 0 || strcmp(type, "elif") == 0) {
                    if (parser->control_stack[parser->control_len - 1].false_label) {
                        Op op = {0};
                        op.kind = OP_LABEL;
                        op.data.label = str_dup(parser->control_stack[parser->control_len - 1].false_label);
                        parser_emit_op(parser, op);
                    }
                    if (parser->control_stack[parser->control_len - 1].end_label) {
                        Op op = {0};
                        op.kind = OP_LABEL;
                        op.data.label = str_dup(parser->control_stack[parser->control_len - 1].end_label);
                        parser_emit_op(parser, op);
                    }
                    parser->control_len--;
                    continue;
                }
                if (strcmp(type, "else") == 0) {
                    if (parser->control_stack[parser->control_len - 1].end_label) {
                        Op op = {0};
                        op.kind = OP_LABEL;
                        op.data.label = str_dup(parser->control_stack[parser->control_len - 1].end_label);
                        parser_emit_op(parser, op);
                    }
                    parser->control_len--;
                    continue;
                }
                if (strcmp(type, "begin") == 0 && !parser->control_stack[parser->control_len - 1].do_seen) {
                    fprintf(stderr, "[error] [parser-control-mismatch] 'while' loop has no 'do': write "
                                    "'while <condition> do <body> end'\n");
                    exit(1);
                }
                if (strcmp(type, "begin") == 0) {
                    Op op = {0};
                    op.kind = OP_JUMP;
                    op.data.label = str_dup(parser->control_stack[parser->control_len - 1].begin_label);
                    parser_emit_op(parser, op);
                    op.kind = OP_LABEL;
                    op.data.label = str_dup(parser->control_stack[parser->control_len - 1].end_label);
                    parser_emit_op(parser, op);
                    parser->control_len--;
                    continue;
                }
                if (strcmp(type, "loop") == 0) {
                    fprintf(stderr, "[error] 'begin' loops close with 'again', not 'end'\n");
                    exit(1);
                }
                if (strcmp(type, "for") == 0) {
                    if (parser->control_stack[parser->control_len - 1].begin_label) {
                        /* Where `continue` goes: the counter test. */
                        Op next = {0};
                        next.kind = OP_LABEL;
                        next.data.label = str_dup(parser->control_stack[parser->control_len - 1].begin_label);
                        parser_emit_op(parser, next);
                    }
                    Op op = {0};
                    op.kind = OP_FOR_END;
                    op.data.loop.loop = str_dup(parser->control_stack[parser->control_len - 1].loop_label);
                    op.data.loop.end = str_dup(parser->control_stack[parser->control_len - 1].end_label);
                    parser_emit_op(parser, op);
                    parser->control_len--;
                    continue;
                }
                if (strcmp(type, "with") == 0) {
                    parser_emit_word(parser, "__with_leave");
                    StrVec *with_names = &parser->control_stack[parser->control_len - 1].with_names;
                    for (size_t i = 0; i < with_names->len; i++) {
                        free(with_names->data[i]);
                    }
                    VEC_FREE(with_names);
                    parser->control_len--;
                    continue;
                }
            }
            if (parser->current_def) {
                Definition *def = parser->current_def;
                Word *word = parser->definition_stack[parser->definition_stack_len - 1];
                def->immediate = word->immediate;
                def->compile_only = word->compile_only;
                def->runtime_only = word->runtime_only;
                def->inline_def = word->inline_def;
                if (!word->shadowed) {
                    Form form = {0};
                    form.kind = FORM_DEF;
                    form.ptr = def;
                    VEC_PUSH(&parser->module.forms, form);
                }
                if (word->source_src && word->source_src == token.src && token.end > word->source_start) {
                    word->source_text = ct_strndup(token.src + word->source_start,
                                                   (size_t)(token.end - word->source_start));
                }
                parser->current_def = NULL;
                parser->definition_stack_len--;
                cand_register(parser, word);
                parser->last_defined = dictionary_lookup(parser->dictionary, word->name) == word
                                           ? word : parser->last_defined;
                if (word->shadowed) parser->last_defined = word;
                if (parser->ct_vm && parser->ct_vm->stack.len > def->ct_depth) {
                    parser->ct_vm->stack.len = def->ct_depth;
                }
                parser_publish_definition(parser, def->name, "regular", NULL, def->body.len);
                continue;
            }
            fprintf(stderr, "[error] [parser-unexpected-end] unexpected 'end' at %s\n", parser_token_at(parser, token));
            exit(1);
        }
        if (strcmp(token.lexeme, ":py") == 0) {
            fprintf(stderr, "[error] [parser-py-invalid] `:py` definitions are not part of L2 at %s: write the "
                            "word in L2 (compile-only words, macros and the compile-time API)\n",
                    parser_token_at(parser, token));
            exit(1);
        }
        if (strcmp(token.lexeme, ":asm") == 0) {
            bool inline_def = parser->pending_inline_def;
            bool preserve_def = parser->pending_preserve_def;
            parser->pending_inline_def = false;
            parser->pending_preserve_def = false;
            Token name_tok = parser_next_token(parser);
            if (!name_tok.lexeme) {
                fprintf(stderr, "[error] definition name missing after ':asm'\n");
                exit(1);
            }
            bool effect_string_io = false;
            Token brace = parser_next_token(parser);
            if (brace.lexeme && strcmp(brace.lexeme, "(") == 0) {
                while (!parser_eof(parser)) {
                    Token meta = parser_next_token(parser);
                    if (!meta.lexeme) {
                        break;
                    }
                    if (strcmp(meta.lexeme, ")") == 0) {
                        break;
                    }
                    if (strcmp(meta.lexeme, "string-io") == 0) {
                        effect_string_io = true;
                    }
                }
                brace = parser_next_token(parser);
            }
            if (!brace.lexeme || strcmp(brace.lexeme, "{") != 0) {
                fprintf(stderr, "[error] expected '{' after asm name, got '%s'\n", brace.lexeme ? brace.lexeme : "<eof>");
                exit(1);
            }
            size_t body_start = (size_t)brace.end;
            size_t body_end = body_start;
            /* Collect the body tokens; used as fallback when the tokens
             * were injected (via ct-parser-inject) and don't carry valid
             * source positions we can slice from parser->source. */
            StrVec asm_body_toks;
            VEC_INIT(&asm_body_toks);
            while (!parser_eof(parser)) {
                Token next = parser_next_token(parser);
                if (next.lexeme && strcmp(next.lexeme, "}") == 0) {
                    body_end = (size_t)next.start;
                    break;
                }
                if (next.lexeme) {
                    VEC_PUSH(&asm_body_toks, str_dup(next.lexeme));
                }
            }
            char *body = NULL;
            if (body_end > body_start && parser->source) {
                size_t body_len = body_end - body_start;
                body = (char *)xmalloc(body_len + 1);
                memcpy(body, parser->source + body_start, body_len);
                body[body_len] = '\0';
            } else if (asm_body_toks.len > 0) {
                /* Reconstruct body from tokens (injected via ct-parser-inject). */
                body = asm_reconstruct_from_tokens(&asm_body_toks);
            } else {
                fprintf(stderr, "[error] missing '}' to terminate asm body\n");
                exit(1);
            }
            for (size_t i = 0; i < asm_body_toks.len; i++) {
                free(asm_body_toks.data[i]);
            }
            VEC_FREE(&asm_body_toks);
            AsmDefinition *def = (AsmDefinition *)xmalloc(sizeof(AsmDefinition));
            memset(def, 0, sizeof(AsmDefinition));
            def->name = str_dup(name_tok.lexeme);
            def->body = body;
            def->effect_string_io = effect_string_io;
            fx_read_comment(&token, def->name, &def->fx);
            def->inline_def = inline_def;
            def->preserve_def = preserve_def;
            Token term = parser_next_token(parser);
            if (!term.lexeme || strcmp(term.lexeme, ";") != 0) {
                fprintf(stderr, "[error] expected ';' after asm definition\n");
                exit(1);
            }
            int64_t priority = parser_take_priority(parser);
            Word *word = dictionary_lookup(parser->dictionary, def->name);
            if (!priority_replaces(word, priority)) {
                continue;   /* a higher-priority definition stays */
            }
            if (!word) {
                word = (Word *)xmalloc(sizeof(Word));
                memset(word, 0, sizeof(Word));
                word->name = str_dup(def->name);
                dictionary_register(parser->dictionary, word);
            }
            word->priority = priority;
            word->prev_definition = word->definition;
            word->prev_asm_def = word->asm_def;
            word->immediate = false;
            word->compile_only = false;
            word->explicit_compile_only = false;
            word->runtime_only = false;
            word->asm_def = def;
            word->definition = NULL;
            word->inline_def = def->inline_def;
            Form form = {0};
            form.kind = FORM_ASM;
            form.ptr = def;
            VEC_PUSH(&parser->module.forms, form);
            cand_register(parser, word);
            parser->last_defined = word;
            {
                /* As in the Python compiler: handlers see the definition's
                 * keyword last, and the definition is not current yet. */
                Token saved_last = parser->last_token;
                Definition *saved_def = parser->current_def;
                parser->last_token = token;
                parser->current_def = NULL;
                parser_publish_definition(parser, def->name, "asm", &name_tok, 0);
                parser->last_token = saved_last;
                parser->current_def = saved_def;
            }
            parser_publish_definition(parser, def->name, "asm", NULL, strlen(def->body));
            continue;
        }
        if (strcmp(token.lexeme, "extern") == 0) {
            Token tok1 = parser_next_token(parser);
            if (!tok1.lexeme) {
                fprintf(stderr, "[error] extern missing name or return type\n");
                exit(1);
            }
            Token peek = parser_peek_token(parser);
            if (peek.lexeme && isdigit((unsigned char)peek.lexeme[0])) {
                Word *word = dictionary_lookup(parser->dictionary, tok1.lexeme);
                if (!word) {
                    word = (Word *)xmalloc(sizeof(Word));
                    memset(word, 0, sizeof(Word));
                    word->name = str_dup(tok1.lexeme);
                    dictionary_register(parser->dictionary, word);
                }
                word->is_extern = true;
                parser_next_token(parser);
                word->extern_inputs = atoi(peek.lexeme);
                Token next = parser_peek_token(parser);
                if (next.lexeme && isdigit((unsigned char)next.lexeme[0])) {
                    parser_next_token(parser);
                    word->extern_outputs = atoi(next.lexeme);
                } else {
                    word->extern_outputs = 0;
                }
                continue;
            }
            if (parser_parse_c_extern(parser, tok1)) {
                continue;
            }
            /* Legacy `extern name` without counts: nothing else to read. */
            Word *word = dictionary_lookup(parser->dictionary, tok1.lexeme);
            if (!word) {
                word = (Word *)xmalloc(sizeof(Word));
                memset(word, 0, sizeof(Word));
                word->name = str_dup(tok1.lexeme);
                dictionary_register(parser->dictionary, word);
            }
            word->is_extern = true;
            continue;
        }
        if (parser_control_overridden(parser, token.lexeme)) {
            parser_handle_token(parser, token);
            continue;
        }
        if (strcmp(token.lexeme, "if") == 0) {
            if (parser->control_len) {
                __typeof__(parser->control_stack[0]) *top = &parser->control_stack[parser->control_len - 1];
                if (!top->frame && !top->match_spec && strcmp(top->type, "else") == 0 && top->else_line == token.line) {
                    /* `else <cond> if` on one line: the chain goes on; the new
                     * branch shares the else's end label. */
                    char *false_label = parser_new_label(parser, "if_false");
                    Op br = {0};
                    br.kind = OP_BRANCH_ZERO;
                    br.data.label = str_dup(false_label);
                    parser_emit_op(parser, br);
                    top->type = str_dup("elif");
                    top->chain++;
                    top->false_label = false_label;
                    top->else_line = -1;
                    continue;
                }
            }
            char *false_label = parser_new_label(parser, "if_false");
            Op op = {0};
            op.kind = OP_BRANCH_ZERO;
            op.data.label = str_dup(false_label);
            parser_emit_op(parser, op);
            parser_push_control(parser, "if");
            parser->control_stack[parser->control_len - 1].false_label = false_label;
            continue;
        }
        if (strcmp(token.lexeme, "else") == 0) {
            if (!parser->control_len || (strcmp(parser->control_stack[parser->control_len - 1].type, "if") != 0 && strcmp(parser->control_stack[parser->control_len - 1].type, "elif") != 0)) {
                parser_control_error(parser, "else", "'if'");
            }
            char *end_label = parser->control_stack[parser->control_len - 1].end_label;
            if (!end_label) {
                end_label = parser_new_label(parser, "if_end");
            }
            Op jump = {0};
            jump.kind = OP_JUMP;
            jump.data.label = str_dup(end_label);
            parser_emit_op(parser, jump);
            Op label = {0};
            label.kind = OP_LABEL;
            label.data.label = str_dup(parser->control_stack[parser->control_len - 1].false_label);
            parser_emit_op(parser, label);
            /* An `if` later on this line continues the chain (as in the
             * Python compiler); the condition between is read normally, so
             * macros and constants in it expand in place. */
            parser->control_stack[parser->control_len - 1].type = str_dup("else");
            parser->control_stack[parser->control_len - 1].end_label = end_label;
            parser->control_stack[parser->control_len - 1].else_line = token.line;
            parser->control_stack[parser->control_len - 1].line = token.line;      /* the else block opens here */
            parser->control_stack[parser->control_len - 1].column = token.column;
            continue;
        }
        if (strcmp(token.lexeme, "for") == 0) {
            char *loop_label = parser_new_label(parser, "for_loop");
            char *end_label = parser_new_label(parser, "for_end");
            Op op = {0};
            op.kind = OP_FOR_BEGIN;
            op.data.loop.loop = str_dup(loop_label);
            op.data.loop.end = str_dup(end_label);
            parser_emit_op(parser, op);
            parser_push_control(parser, "for");
            parser->control_stack[parser->control_len - 1].loop_label = loop_label;
            parser->control_stack[parser->control_len - 1].end_label = end_label;
            continue;
        }
        if (strcmp(token.lexeme, "while") == 0) {
            char *begin_label = parser_new_label(parser, "begin");
            char *end_label = parser_new_label(parser, "end");
            Op label = {0};
            label.kind = OP_LABEL;
            label.data.label = str_dup(begin_label);
            parser_emit_op(parser, label);
            parser_push_control(parser, "begin");
            parser->control_stack[parser->control_len - 1].begin_label = begin_label;
            parser->control_stack[parser->control_len - 1].end_label = end_label;
            continue;
        }
        if (strcmp(token.lexeme, "match") == 0 && !dictionary_lookup(parser->dictionary, "match")) {
            /* `match [pattern] => body ... end`: the first clause whose
             * pattern fits the input that follows (read, not yet parsed)
             * runs, with its captures bound as $name. */
            if (!parser->current_def) parser_match_error(token, "'match' must be inside a definition");
            MatchSpec *spec = (MatchSpec *)xmalloc(sizeof(MatchSpec));
            memset(spec, 0, sizeof(MatchSpec));
            spec->line = token.line;
            Op op = {0};
            op.kind = OP_MATCH_SELECT;
            op.data.ptr = spec;
            parser_emit_op(parser, op);
            parser_push_control(parser, "match");
            parser->control_stack[parser->control_len - 1].end_label = parser_new_label(parser, "match_end");
            parser->control_stack[parser->control_len - 1].match_spec = spec;
            ensure_tokens(parser, parser->pos);
            size_t arrow = 0;
            if (parser->pos < parser->tokens.len && strcmp(parser->tokens.data[parser->pos].lexeme, "[") == 0) {
                arrow = parser_match_header_end(parser, parser->pos);
            }
            if (!arrow) parser_match_error(token, "'match' must be followed by a '[pattern] =>' clause");
            parser_start_match_clause(parser, parser->pos, arrow);
            continue;
        }
        if (strcmp(token.lexeme, "begin") == 0) {
            char *begin_label = parser_new_label(parser, "loop");
            char *end_label = parser_new_label(parser, "loop_end");
            Op label = {0};
            label.kind = OP_LABEL;
            label.data.label = str_dup(begin_label);
            parser_emit_op(parser, label);
            parser_push_control(parser, "loop");
            parser->control_stack[parser->control_len - 1].begin_label = begin_label;
            parser->control_stack[parser->control_len - 1].end_label = end_label;
            continue;
        }
        if (strcmp(token.lexeme, "again") == 0) {
            if (!parser->control_len || strcmp(parser->control_stack[parser->control_len - 1].type, "loop") != 0) {
                parser_control_error(parser, "again", "'begin'");
                exit(1);
            }
            Op op = {0};
            op.kind = OP_JUMP;
            op.data.label = str_dup(parser->control_stack[parser->control_len - 1].begin_label);
            parser_emit_op(parser, op);
            op.kind = OP_LABEL;
            op.data.label = str_dup(parser->control_stack[parser->control_len - 1].end_label);
            parser_emit_op(parser, op);
            parser->control_len--;
            continue;
        }
        if (strcmp(token.lexeme, "break") == 0 || strcmp(token.lexeme, "continue") == 0) {
            parser_loop_exit(parser, strcmp(token.lexeme, "break") == 0);
            continue;
        }
        if (strcmp(token.lexeme, "do") == 0) {
            if (!parser->control_len || strcmp(parser->control_stack[parser->control_len - 1].type, "begin") != 0) {
                parser_control_error(parser, "do", "'while'");
                exit(1);
            }
            Op op = {0};
            op.kind = OP_BRANCH_ZERO;
            op.data.label = str_dup(parser->control_stack[parser->control_len - 1].end_label);
            parser_emit_op(parser, op);
            parser->control_stack[parser->control_len - 1].do_seen = true;
            continue;
        }
        parser_handle_token(parser, token);
    }
}

static void parse_tokens_impl(Parser *parser, const char *source, bool continue_state) {
    parser->source = str_dup(source);
    /* The parser's own copy: tokens point into it (token-origin). */
    tokenizer_init(&parser->tokenizer, parser->reader, parser->source);
    parser->tokenizer_exhausted = false;
    /* Drop tokens buffered from a previous source.  Without this, resetting
     * pos to 0 made a second parse on the same parser replay every token of
     * the earlier source before reaching the new one. */
    parser->tokens.len = 0;
    parser->pos = 0;
    parser->run_depth = 0;      /* a failed recovery may have left it set */
    parser->nested_tokens = 0;
    if (!continue_state) {
        parser->current_def = NULL;
        parser->control_len = 0;
        parser->label_counter = 0;
        parser->token_hook = NULL;
        parser->has_last_token = false;
        parser->custom_prelude = NULL;
        parser->custom_data = NULL;
        parser->custom_bss = NULL;
        parser->bss_replaced = false;
        parser->pending_inline_def = false;
        parser->pending_preserve_def = false;
    }

    parser_run_loop(parser);
    if (g_cli_diagnostics) {
        /* As the Python compiler: each open construct is reported. */
        Token at = {0};
        if (parser->has_last_token) at = parser->last_token;
        if (parser->macro_recording.active) {
            diag_report(parser, "parser-macro-unterminated", "unterminated macro definition", &at);
        }
        if (parser->current_def) diag_report(parser, "parser-definition-unclosed", "unclosed definition at EOF", &at);
        if (parser->control_len) diag_report(parser, "parser-control-unclosed", "unclosed control structure at EOF", &at);
        diag_finish();
    }
    if (parser->macro_recording.active) {
        fprintf(stderr, "[error] unterminated macro definition\n");
        exit(1);
    }
    if (parser->control_len) {
        fprintf(stderr, "[error] unclosed control structure\n");
        exit(1);
    }
    if (parser->current_def) {
        fprintf(stderr, "[error] unclosed definition at EOF\n");
        exit(1);
    }
}

static void parse_tokens(Parser *parser, const char *source) {
    parse_tokens_impl(parser, source, false);
}

static void parse_tokens_continue(Parser *parser, const char *source) {
    parse_tokens_impl(parser, source, true);
}


static bool quote_is_separator(const char *lexeme) {
    static const char *seps[] = {"`", "(", ")", "{", "}", "[", "]", ";", ",", NULL};
    for (int i = 0; seps[i]; i++) {
        if (strcmp(lexeme, seps[i]) == 0) return true;
    }
    return false;
}

/* When toks[i] starts `$( ... )*` or `$( ... )+` (or with a separator
 * written against the quantifier, `$( ... ),*`): true, with the index of the
 * `)`, the separator (or NULL), the minimum count and the index after the
 * group.  Tokens of a group are written against each other. */
static bool repetition_group(Token *toks, size_t limit, size_t i, size_t *close_out, char **separator,
                             int *minimum, size_t *after) {
    if (i + 1 >= limit || strcmp(toks[i].lexeme, "$") != 0) return false;
    Token *open = &toks[i + 1];
    if (strcmp(open->lexeme, "(") != 0 || open->start != toks[i].end || open->end <= 0) return false;
    size_t close = i + 1;
    int depth = 0;
    for (; close < limit; close++) {
        if (strcmp(toks[close].lexeme, "(") == 0) depth++;
        else if (strcmp(toks[close].lexeme, ")") == 0 && --depth == 0) break;
    }
    if (close + 1 >= limit) return false;
    Token *next = &toks[close + 1];
    if (next->start != toks[close].end || next->end <= 0) return false;
    if (strcmp(next->lexeme, "*") == 0 || strcmp(next->lexeme, "+") == 0) {
        *close_out = close;
        *separator = NULL;
        *minimum = strcmp(next->lexeme, "+") == 0;
        *after = close + 2;
        return true;
    }
    if (close + 2 < limit && (strcmp(toks[close + 2].lexeme, "*") == 0 || strcmp(toks[close + 2].lexeme, "+") == 0)
            && toks[close + 2].start == next->end) {
        *close_out = close;
        *separator = str_dup(next->lexeme);
        *minimum = strcmp(toks[close + 2].lexeme, "+") == 0;
        *after = close + 3;
        return true;
    }
    return false;
}

static bool quote_opens_unquote(TokenVec *tokens, size_t index) {
    const char *lex = tokens->data[index].lexeme;
    size_t len = strlen(lex);
    if (!len || lex[len - 1] != '$' || lex[0] == '\\' || index + 1 >= tokens->len) return false;
    Token *next = &tokens->data[index + 1];
    if (!(strcmp(next->lexeme, "(") == 0 && next->start == tokens->data[index].end && next->end > 0)) return false;
    size_t close, after;
    char *separator;
    int minimum;
    return !repetition_group(tokens->data, tokens->len, index, &close, &separator, &minimum, &after);
}

static bool quote_splice_name(const char *lexeme);

/* The parts of a `$( ... )*` group's tokens [from, to): tokens, escapes,
 * `$name` splices and nested groups (no `$( expr )` unquotes). */
/* The parser of the quotation being built (the scope of its splices). */
static Parser *g_quote_parser = NULL;

/* Whether `$name` written here is bound: by the macro whose body is being
 * parsed, or by an enclosing match clause. */
static bool parser_name_in_scope(Parser *parser, const char *name) {
    if (!parser) return true;
    if (parser_match_binds(parser, name)) return true;
    if (parser->macro_body.active) {
        for (int i = 0; i < parser->macro_body.param_count; i++) {
            if (strcmp(parser->macro_body.params[i], name) == 0) return true;
        }
    }
    return false;
}

static QuotePart *quote_build_rep_parts(Token *toks, size_t from, size_t to, size_t *len_out) {
    QuotePart *parts = (QuotePart *)xmalloc((to - from + 1) * sizeof(QuotePart));
    size_t len = 0;
    for (size_t i = from; i < to;) {
        Token *tok = &toks[i];
        QuotePart *part = &parts[len++];
        memset(part, 0, sizeof(*part));
        part->line = tok->line;
        part->column = tok->column;
        size_t close, after;
        char *separator;
        int minimum;
        if (repetition_group(toks, to, i, &close, &separator, &minimum, &after)) {
            part->kind = 3;
            part->inner = quote_build_rep_parts(toks, i + 2, close, &part->inner_len);
            part->separator = separator;
            part->minimum = minimum;
            i = after;
            continue;
        }
        const char *lex = tok->lexeme;
        size_t n = strlen(lex);
        if (n && lex[n - 1] == '$' && lex[0] != '\\' && i + 1 < to && strcmp(toks[i + 1].lexeme, "(") == 0
                && toks[i + 1].start == tok->end) {
            fprintf(stderr, "[error] `$( expr )` cannot be used inside a `$( ... )*` repetition at %d:%d\n",
                    tok->line, tok->column + 1);
            exit(1);
        }
        if (strcmp(lex, "\\`") == 0) {
            part->lexeme = str_dup("`");
        } else if (strcmp(lex, "\\\\") == 0) {
            part->lexeme = str_dup("\\");
        } else if (lex[0] == '\\' && lex[1] == '$') {
            part->lexeme = str_dup(lex + 1);
        } else if (quote_splice_name(lex)) {
            part->kind = 1;
            part->lexeme = str_dup(lex + 1);
            part->unbound = g_quote_parser && !parser_name_in_scope(g_quote_parser, part->lexeme);
        } else {
            part->lexeme = str_dup(lex);
        }
        i++;
    }
    *len_out = len;
    return parts;
}

static bool quote_splice_name(const char *lexeme) {
    if (lexeme[0] != '$' || !lexeme[1]) return false;
    return l2_is_identifier(lexeme + 1);
}

static void parser_emit_syntax(Parser *parser, QuoteTemplate *tpl) {
    Op op = {0};
    op.kind = OP_SYNTAX;
    op.data.ptr = tpl;
    parser_emit_op(parser, op);
}

/* A backtick quotation in a definition or macro body (the opening backtick
 * is consumed).  `$( )` expressions are parsed as ordinary code before the
 * quotation op, each between the unquote begin/end words, as in the Python
 * compiler. */
static void parser_parse_quotation(Parser *parser) {
    g_quote_parser = parser;
    TokenVec inner;
    VEC_INIT(&inner);
    int depth = 0;
    for (;;) {
        Token tok = parser_next_token(parser);
        if (!tok.lexeme) {
            fprintf(stderr, "[error] unterminated quotation\n");
            exit(1);
        }
        if (depth == 0 && strcmp(tok.lexeme, "`") == 0) break;
        /* Escapes: \$name, \` and \\ only (as in the Python compiler). */
        if (depth == 0 && tok.lexeme[0] == '\\' && strcmp(tok.lexeme, "\\`") != 0 && strcmp(tok.lexeme, "\\\\") != 0
            && !(tok.lexeme[1] == '$' && tok.lexeme[2])) {
            g_diag_at = tok;
            g_diag_at_set = true;
            fprintf(stderr, "[error] [syntax-escape-invalid] invalid escape '%s' in quotation at %s; only \\$name, "
                            "\\` and \\\\ are allowed\n", tok.lexeme, parser_token_at(parser, tok));
            exit(1);
        }
        VEC_PUSH(&inner, tok);
        if (depth > 0) {
            if (strcmp(tok.lexeme, "(") == 0) depth++;
            else if (strcmp(tok.lexeme, ")") == 0) depth--;
            continue;
        }
        size_t len = strlen(tok.lexeme);
        if (len && tok.lexeme[len - 1] == '$' && tok.lexeme[0] != '\\') {
            Token next = parser_peek_token(parser);
            if (next.lexeme && strcmp(next.lexeme, "(") == 0 && next.start == tok.end && next.end > 0) {
                VEC_PUSH(&inner, parser_next_token(parser));
                depth = 1;
            }
        }
    }
    QuoteTemplate *tpl = (QuoteTemplate *)xmalloc(sizeof(QuoteTemplate));
    tpl->parts = (QuotePart *)xmalloc((inner.len + 1) * sizeof(QuotePart));
    tpl->len = 0;
    tpl->unquotes = 0;
    TokenVec injected;
    VEC_INIT(&injected);
    for (size_t i = 0; i < inner.len;) {
        Token *tok = &inner.data[i];
        QuotePart *part = &tpl->parts[tpl->len++];
        memset(part, 0, sizeof(*part));
        part->line = tok->line;
        part->column = tok->column;
        {
            size_t close, after;
            char *separator;
            int minimum;
            if (repetition_group(inner.data, inner.len, i, &close, &separator, &minimum, &after)) {
                part->kind = 3;
                part->inner = quote_build_rep_parts(inner.data, i + 2, close, &part->inner_len);
                part->separator = separator;
                part->minimum = minimum;
                i = after;
                continue;
            }
        }
        if (quote_opens_unquote(&inner, i)) {
            size_t close = i + 1;
            int d = 0;
            for (; close < inner.len; close++) {
                if (strcmp(inner.data[close].lexeme, "(") == 0) d++;
                else if (strcmp(inner.data[close].lexeme, ")") == 0 && --d == 0) break;
            }
            size_t len = strlen(tok->lexeme);
            part->kind = 2;
            part->prefix = (char *)xmalloc(len);
            memcpy(part->prefix, tok->lexeme, len - 1);
            part->prefix[len - 1] = '\0';
            size_t after = close + 1;
            if (after < inner.len && inner.data[after].start == inner.data[close].end && inner.data[after].end > 0
                    && !quote_is_separator(inner.data[after].lexeme) && !quote_opens_unquote(&inner, after)) {
                part->suffix = str_dup(inner.data[after].lexeme);
                after++;
            }
            Token begin = token_copy_with(tok, L2_UNQUOTE_BEGIN);
            VEC_PUSH(&injected, begin);
            for (size_t k = i + 2; k < close; k++) VEC_PUSH(&injected, inner.data[k]);
            VEC_PUSH(&injected, token_copy_with(tok, L2_UNQUOTE_END));
            tpl->unquotes++;
            i = after;
            continue;
        }
        const char *lex = tok->lexeme;
        if (strcmp(lex, "\\`") == 0) {
            part->lexeme = str_dup("`");
        } else if (strcmp(lex, "\\\\") == 0) {
            part->lexeme = str_dup("\\");
        } else if (lex[0] == '\\' && lex[1] == '$') {
            part->lexeme = str_dup(lex + 1);
        } else if (quote_splice_name(lex)) {
            part->kind = 1;
            part->lexeme = str_dup(lex + 1);
            part->unbound = g_quote_parser && !parser_name_in_scope(g_quote_parser, part->lexeme);
        } else {
            part->lexeme = str_dup(lex);
        }
        i++;
    }
    if (!tpl->unquotes) {
        parser_emit_syntax(parser, tpl);
        return;
    }
    parser->pending_quotes = (QuoteTemplate **)xrealloc(parser->pending_quotes,
                                                        (parser->pending_quote_len + 1) * sizeof(QuoteTemplate *));
    size_t index = parser->pending_quote_len++;
    parser->pending_quotes[index] = tpl;
    Token marker = {0};
    marker.lexeme = str_printf("%s%zu", L2_QUOTE_MARKER, index);
    VEC_PUSH(&injected, marker);
    parser_inject_tokens(parser, &injected);
}

static void parser_finish_macro_body(Parser *parser) {
    Word *word = dictionary_lookup(parser->dictionary, parser->macro_body.name);
    if (!priority_replaces(word, parser->macro_body.priority)) {
        parser->current_def = NULL;
        parser->macro_body.active = false;
        return;
    }
    if (!word) {
        word = (Word *)xmalloc(sizeof(Word));
        memset(word, 0, sizeof(Word));
        word->name = str_dup(parser->macro_body.name);
        dictionary_register(parser->dictionary, word);
    }
    word->priority = parser->macro_body.priority;
    TokenVec *body_tokens = (TokenVec *)xmalloc(sizeof(TokenVec));
    VEC_INIT(body_tokens);
    for (size_t i = parser->macro_body.token_start; i + 1 < parser->pos && i < parser->tokens.len; i++) {
        VEC_PUSH(body_tokens, parser->tokens.data[i]);   /* up to the closing `;` */
    }
    word->macro_tokens = body_tokens;
    word->def_token = parser->macro_body.start_token;
    word->has_def_token = parser->macro_body.start_token.lexeme != NULL;
    word->macro_body = parser->macro_body.def;
    word->macro_params = parser->macro_body.params;
    word->macro_param_count = parser->macro_body.param_count;
    word->macro_expansion = NULL;
    word->definition = NULL;
    word->asm_def = NULL;
    word->immediate = false;
    parser->current_def = NULL;
    parser->macro_body.active = false;
    cand_register(parser, word);
}

/* One macro argument: a single token, or a whole backtick quotation. */
static TokenVec parser_macro_argument(Parser *parser, const char *macro_name, bool *is_quotation) {
    TokenVec arg;
    VEC_INIT(&arg);
    *is_quotation = false;
    Token tok = parser_next_token(parser);
    if (!tok.lexeme) {
        fprintf(stderr, "[error] not enough macro parameters for '%s'\n", macro_name);
        exit(1);
    }
    if (strcmp(tok.lexeme, "`") != 0) {
        VEC_PUSH(&arg, tok);
        return arg;
    }
    *is_quotation = true;
    for (;;) {
        Token inner = parser_next_token(parser);
        if (!inner.lexeme) {
            fprintf(stderr, "[error] unterminated quotation argument for macro '%s'\n", macro_name);
            exit(1);
        }
        if (strcmp(inner.lexeme, "`") == 0) break;
        VEC_PUSH(&arg, inner);
    }
    return arg;
}

/* Expand `word` at the parser's input, appending its output to `out`. */
static void parser_macro_expand_into(Parser *parser, Word *word, TokenVec *out) {
    /* A macro runs at compile time (as the Python compiler checks it). */
    if (word->runtime_only) {
        fprintf(stderr, "[error] [ct-runtime-only-target] macro '%s' is runtime-only and cannot run at compile time\n",
                word->name);
        exit(1);
    }
    Token trigger = parser->has_last_token ? parser->last_token : (Token){0};
    size_t out_start = out->len;
    int param_count = word->macro_param_count;
    TokenVec *args = param_count > 0 ? (TokenVec *)xmalloc((size_t)param_count * sizeof(TokenVec)) : NULL;
    bool *quoted = param_count > 0 ? (bool *)xmalloc((size_t)param_count * sizeof(bool)) : NULL;
    for (int i = 0; i < param_count; i++) {
        args[i] = parser_macro_argument(parser, word->name, &quoted[i]);
    }
    if (word->macro_body) {
        CompileTimeVM *vm = parser->ct_vm;
        CtValue *values = param_count > 0 ? (CtValue *)xmalloc((size_t)param_count * sizeof(CtValue)) : NULL;
        for (int i = 0; i < param_count; i++) {
            if (quoted[i]) {
                CtList *list = ct_list_new();
                for (size_t k = 0; k < args[i].len; k++) ct_list_push_token(list, args[i].data[k]);
                values[i] = ct_make_syntax(list);
            } else {
                values[i] = ct_make_token(args[i].data[0]);
            }
        }
        /* The body runs on its own data stack with its parameters bound. */
        CtValueVec saved_stack = vm->stack;
        char **saved_names = vm->binding_names;
        CtValue *saved_values = vm->binding_values;
        size_t saved_len = vm->binding_len;
        TokenVec *saved_out = vm->emit_out;
        VEC_INIT(&vm->stack);
        vm->binding_names = word->macro_params;
        vm->binding_values = values;
        vm->binding_len = (size_t)param_count;
        vm->emit_out = out;
        VEC_PUSH(&vm->call_stack, word->name);
        if (parser->macro_ctx_len == parser->macro_ctx_cap) {
            parser->macro_ctx_cap = parser->macro_ctx_cap ? parser->macro_ctx_cap * 2 : 4;
            parser->macro_ctx = xrealloc(parser->macro_ctx, parser->macro_ctx_cap * sizeof(*parser->macro_ctx));
        }
        parser->macro_ctx[parser->macro_ctx_len].name = word->name;
        parser->macro_ctx[parser->macro_ctx_len].word = word;
        parser->macro_ctx[parser->macro_ctx_len].trigger = trigger;
        parser->macro_ctx_len++;
        size_t ctx_len = parser->macro_ctx_len - 1;
        ct_execute_nodes(vm, &word->macro_body->body);
        parser->macro_ctx_len = ctx_len;
        vm->call_stack.len--;
        VEC_FREE(&vm->stack);
        vm->stack = saved_stack;
        vm->binding_names = saved_names;
        vm->binding_values = saved_values;
        vm->binding_len = saved_len;
        vm->emit_out = saved_out;
        free(values);
    } else {
        for (size_t i = 0; word->macro_expansion && word->macro_expansion[i]; i++) {
            const char *item = word->macro_expansion[i];
            if (item && item[0] == '$' && isdigit((unsigned char)item[1])) {
                int idx = atoi(item + 1) - 1;
                if (idx >= 0 && idx < param_count) {
                    for (size_t k = 0; k < args[idx].len; k++) {
                        VEC_PUSH(out, token_copy_with(&args[idx].data[k], args[idx].data[k].lexeme));
                    }
                    continue;
                }
            }
            Token tok = {0};
            tok.lexeme = str_dup(item);
            VEC_PUSH(out, tok);
        }
    }
    /* The output carries the expansion's frame. */
    for (size_t i = out_start; i < out->len; i++) {
        out->data[i] = token_derive(&out->data[i], out->data[i].lexeme, "macro", word->name, &trigger, word);
    }
    free(args);
    free(quoted);
}

static void parser_expand_macro(Parser *parser, Word *word) {
    TokenVec injected;
    VEC_INIT(&injected);
    parser_macro_expand_into(parser, word, &injected);
    parser_inject_tokens(parser, &injected);
}

/* The size and alignment of a C type, as the Python compiler lays out a
 * cstruct (a type it does not know is 8 bytes; `void` is 0). */
static void c_type_size_align(Parser *parser, const char *type, int64_t *size, int64_t *align) {
    static const struct { const char *name; int size, align; } scalars[] = {
        {"char", 1, 1}, {"signed char", 1, 1}, {"unsigned char", 1, 1}, {"short", 2, 2}, {"short int", 2, 2},
        {"unsigned short", 2, 2}, {"unsigned short int", 2, 2}, {"int", 4, 4}, {"unsigned int", 4, 4},
        {"int32_t", 4, 4}, {"uint32_t", 4, 4}, {"long", 8, 8}, {"unsigned long", 8, 8}, {"long long", 8, 8},
        {"unsigned long long", 8, 8}, {"int64_t", 8, 8}, {"uint64_t", 8, 8}, {"size_t", 8, 8},
        {"ssize_t", 8, 8}, {"void", 0, 1}, {"float", 4, 4}, {"double", 8, 8},
    };
    *size = 8;
    *align = 8;
    size_t n = strlen(type);
    if (n && type[n - 1] == '*') return;
    for (size_t i = 0; i < ARRAY_LEN(scalars); i++) {
        if (strcmp(scalars[i].name, type) == 0) {
            *size = scalars[i].size;
            *align = scalars[i].align;
            return;
        }
    }
    if (strncmp(type, "struct ", 7) == 0) {
        void *layout = parser->cstructs_ready ? strmap_get(&parser->cstructs, type + 7) : NULL;
        if (!layout) {
            fprintf(stderr, "[error] unknown cstruct '%s' used in a cfield\n", type + 7);
            exit(1);
        }
        *size = (int64_t)((uintptr_t)layout >> 16);
        *align = (int64_t)((uintptr_t)layout & 0xFFFF);
    }
}

static const char *c_type_alias(const char *t) {
    static const char *const aliases[][2] = {
        {"i8", "int8_t"}, {"u8", "uint8_t"}, {"i16", "int16_t"}, {"u16", "uint16_t"}, {"i32", "int32_t"},
        {"u32", "uint32_t"}, {"i64", "int64_t"}, {"u64", "uint64_t"}, {"isize", "long"}, {"usize", "size_t"},
        {"f32", "float"}, {"f64", "double"}, {"ptr", "void*"},
    };
    for (size_t i = 0; i < ARRAY_LEN(aliases); i++) if (!strcmp(aliases[i][0], t)) return aliases[i][1];
    return t;
}

static void cstruct_emit(TokenVec *out, Token *at, const char *name, const char **body, size_t n) {
    VEC_PUSH(out, token_copy_with(at, "word"));
    VEC_PUSH(out, token_copy_with(at, name));
    for (size_t i = 0; i < n; i++) VEC_PUSH(out, token_copy_with(at, body[i]));
    VEC_PUSH(out, token_copy_with(at, "end"));
}

/* cstruct NAME (cfield FIELD TYPE)* end: a C-compatible layout, and the
 * words NAME.size, NAME.align, NAME.FIELD.size, NAME.FIELD.offset and, for
 * 8-byte fields, NAME.FIELD@ and NAME.FIELD! (as the Python compiler). */
static void parser_handle_cstruct(Parser *parser, Token token) {
    (void)token;
    Token name_tok = parser_next_token(parser);
    if (!name_tok.lexeme) {
        fprintf(stderr, "[error] cstruct name missing after 'cstruct'\n");
        exit(1);
    }
    typedef struct { char *name; int64_t size, offset; } CField;
    CField *fields = NULL;
    size_t len = 0, cap = 0;
    int64_t offset = 0, max_align = 1;
    for (;;) {
        Token t = parser_next_token(parser);
        if (!t.lexeme) {
            fprintf(stderr, "[error] unterminated cstruct definition (missing 'end')\n");
            exit(1);
        }
        if (strcmp(t.lexeme, "end") == 0) break;
        if (strcmp(t.lexeme, "cfield") != 0) {
            fprintf(stderr, "[error] expected 'cfield' or 'end' in cstruct '%s' definition\n", name_tok.lexeme);
            exit(1);
        }
        Token fname = parser_next_token(parser);
        Token ftype = parser_next_token(parser);
        if (!fname.lexeme || !ftype.lexeme) {
            fprintf(stderr, "[error] field name or type missing in cstruct '%s'\n", name_tok.lexeme);
            exit(1);
        }
        char *type;
        if (strcmp(ftype.lexeme, "struct") == 0) {
            Token sname = parser_next_token(parser);
            if (!sname.lexeme) {
                fprintf(stderr, "[error] struct field type missing name in cstruct '%s'\n", name_tok.lexeme);
                exit(1);
            }
            type = str_printf("struct %s", sname.lexeme);
            Token peek = parser_peek_token(parser);
            if (peek.lexeme && peek.lexeme[0] == '*' && strspn(peek.lexeme, "*") == strlen(peek.lexeme)) {
                char *ptr = str_printf("%s%s", type, peek.lexeme);
                free(type);
                type = ptr;
                parser_next_token(parser);
            }
        } else {
            type = str_dup(c_type_alias(ftype.lexeme));
        }
        int64_t size, align;
        c_type_size_align(parser, type, &size, &align);
        if (size <= 0) {
            fprintf(stderr, "[error] invalid cfield type '%s' for '%s' in cstruct '%s'\n", type, fname.lexeme,
                    name_tok.lexeme);
            exit(1);
        }
        free(type);
        if (align > 1) offset = (offset + align - 1) / align * align;
        if (len == cap) {
            cap = cap ? cap * 2 : 8;
            fields = xrealloc(fields, cap * sizeof(CField));
        }
        fields[len++] = (CField){str_dup(fname.lexeme), size, offset};
        offset += size;
        if (align > max_align) max_align = align;
    }
    int64_t total = max_align > 1 ? (offset + max_align - 1) / max_align * max_align : offset;
    if (!parser->cstructs_ready) {
        strmap_init(&parser->cstructs);
        parser->cstructs_ready = true;
    }
    strmap_set(&parser->cstructs, name_tok.lexeme, (void *)(uintptr_t)(((uint64_t)total << 16) | (uint64_t)max_align));
    TokenVec out;
    VEC_INIT(&out);
    const char *s = name_tok.lexeme;
    char *buf = str_printf("%lld", (long long)total);
    char *w = str_printf("%s.size", s);
    cstruct_emit(&out, &name_tok, w, (const char *[]){buf}, 1);
    free(w); free(buf);
    buf = str_printf("%lld", (long long)max_align);
    w = str_printf("%s.align", s);
    cstruct_emit(&out, &name_tok, w, (const char *[]){buf}, 1);
    free(w); free(buf);
    for (size_t i = 0; i < len; i++) {
        char *size_word = str_printf("%s.%s.size", s, fields[i].name);
        char *offset_word = str_printf("%s.%s.offset", s, fields[i].name);
        buf = str_printf("%lld", (long long)fields[i].size);
        cstruct_emit(&out, &name_tok, size_word, (const char *[]){buf}, 1);
        free(buf);
        buf = str_printf("%lld", (long long)fields[i].offset);
        cstruct_emit(&out, &name_tok, offset_word, (const char *[]){buf}, 1);
        free(buf);
        if (fields[i].size == 8) {
            w = str_printf("%s.%s@", s, fields[i].name);
            cstruct_emit(&out, &name_tok, w, (const char *[]){offset_word, "+", "@"}, 3);
            free(w);
            w = str_printf("%s.%s!", s, fields[i].name);
            cstruct_emit(&out, &name_tok, w, (const char *[]){"swap", offset_word, "+", "swap", "!"}, 5);
            free(w);
        }
        free(size_word);
        free(offset_word);
        free(fields[i].name);
    }
    free(fields);
    parser_inject_tokens(parser, &out);
}

static void parser_handle_struct(Parser *parser) {
    Token name_tok = parser_next_token(parser);
    if (!name_tok.lexeme) {
        fprintf(stderr, "[error] struct missing name\n");
        exit(1);
    }
    typedef struct {
        char *name;
        int64_t size;
        int64_t offset;
    } Field;
    Field *fields = NULL;
    size_t field_len = 0;
    size_t field_cap = 0;
    int64_t offset = 0;
    while (!parser_eof(parser)) {
        Token tok = parser_next_token(parser);
        if (!tok.lexeme) {
            break;
        }
        if (strcmp(tok.lexeme, "end") == 0) {
            break;
        }
        if (strcmp(tok.lexeme, "field") != 0) {
            fprintf(stderr, "[error] unexpected token '%s' in struct\n", tok.lexeme);
            exit(1);
        }
        Token field_name = parser_next_token(parser);
        Token field_size = parser_next_token(parser);
        if (!field_name.lexeme || !field_size.lexeme) {
            fprintf(stderr, "[error] malformed struct field\n");
            exit(1);
        }
        int64_t size = 0;
        if (!try_parse_int(field_size.lexeme, &size)) {
            fprintf(stderr, "[error] invalid struct field size '%s'\n", field_size.lexeme);
            exit(1);
        }
        if (field_len + 1 > field_cap) {
            field_cap = field_cap ? field_cap * 2 : 8;
            fields = xrealloc(fields, field_cap * sizeof(Field));
        }
        fields[field_len++] = (Field){str_dup(field_name.lexeme), size, offset};
        offset += size;
    }
    TokenVec injected;
    VEC_INIT(&injected);
    Token tok = {0};
    tok.lexeme = str_dup("word");
    VEC_PUSH(&injected, tok);
    tok.lexeme = str_printf("%s.size", name_tok.lexeme);
    VEC_PUSH(&injected, tok);
    tok.lexeme = str_printf("%lld", (long long)offset);
    VEC_PUSH(&injected, tok);
    tok.lexeme = str_dup("end");
    VEC_PUSH(&injected, tok);
    for (size_t i = 0; i < field_len; i++) {
        Field f = fields[i];
        Token t = {0};
        t.lexeme = str_dup("word");
        VEC_PUSH(&injected, t);
        t.lexeme = str_printf("%s.%s.size", name_tok.lexeme, f.name);
        VEC_PUSH(&injected, t);
        t.lexeme = str_printf("%lld", (long long)f.size);
        VEC_PUSH(&injected, t);
        t.lexeme = str_dup("end");
        VEC_PUSH(&injected, t);

        t.lexeme = str_dup("word");
        VEC_PUSH(&injected, t);
        t.lexeme = str_printf("%s.%s.offset", name_tok.lexeme, f.name);
        VEC_PUSH(&injected, t);
        t.lexeme = str_printf("%lld", (long long)f.offset);
        VEC_PUSH(&injected, t);
        t.lexeme = str_dup("end");
        VEC_PUSH(&injected, t);

        t.lexeme = str_dup("word");
        VEC_PUSH(&injected, t);
        t.lexeme = str_printf("%s.%s@", name_tok.lexeme, f.name);
        VEC_PUSH(&injected, t);
        t.lexeme = str_printf("%s.%s.offset", name_tok.lexeme, f.name);
        VEC_PUSH(&injected, t);
        t.lexeme = str_dup("+");
        VEC_PUSH(&injected, t);
        t.lexeme = str_dup("@");
        VEC_PUSH(&injected, t);
        t.lexeme = str_dup("end");
        VEC_PUSH(&injected, t);

        t.lexeme = str_dup("word");
        VEC_PUSH(&injected, t);
        t.lexeme = str_printf("%s.%s!", name_tok.lexeme, f.name);
        VEC_PUSH(&injected, t);
        t.lexeme = str_dup("swap");
        VEC_PUSH(&injected, t);
        t.lexeme = str_printf("%s.%s.offset", name_tok.lexeme, f.name);
        VEC_PUSH(&injected, t);
        t.lexeme = str_dup("+");
        VEC_PUSH(&injected, t);
        t.lexeme = str_dup("swap");
        VEC_PUSH(&injected, t);
        t.lexeme = str_dup("!");
        VEC_PUSH(&injected, t);
        t.lexeme = str_dup("end");
        VEC_PUSH(&injected, t);
        free(f.name);
    }
    free(fields);
    parser_inject_tokens(parser, &injected);
}

/* The hidden word `name` of a `with` block's frame, created on first use:
 * __with_enter_N (a frame of N cells), __with_leave, or __wl_D_K (the
 * address of cell K of the frame D levels out).  Frames live on the return
 * stack: rbp points at the current frame, which holds the caller's rbp, and
 * the cells are below it. */
static const char *parser_with_word(Parser *parser, const char *name) {
    Word *word = dictionary_lookup(parser->dictionary, name);
    if (word && word->with_op != WITH_NONE) {
        return word->name;
    }
    if (!word) {
        word = (Word *)xmalloc(sizeof(Word));
        memset(word, 0, sizeof(Word));
        word->name = str_dup(name);
        dictionary_register(parser->dictionary, word);
    }
    char *body = NULL;
    int a = 0, b = 0;
    if (strcmp(name, "__with_leave") == 0) {
        word->with_op = WITH_LEAVE;
        body = str_dup("    mov r13, rbp\n    mov rbp, [r13]\n    add r13, 8\n");
    } else if (sscanf(name, "__with_enter_%d", &a) == 1) {
        word->with_op = WITH_ENTER;
        body = str_printf("    sub r13, 8\n    mov [r13], rbp\n    mov rbp, r13\n    sub r13, %d\n", 8 * a);
    } else if (sscanf(name, "__wl_%d_%d", &a, &b) == 2) {
        word->with_op = WITH_CELL;
        if (a == 0) {
            body = str_printf("    lea rax, [rbp - %d]\n    sub r12, 8\n    mov [r12], rax\n", 8 * (b + 1));
        } else {
            char *walk = str_dup("    mov rax, rbp\n");
            for (int k = 0; k < a; k++) {
                char *next = str_printf("%s    mov rax, [rax]\n", walk);
                free(walk);
                walk = next;
            }
            body = str_printf("%s    lea rax, [rax - %d]\n    sub r12, 8\n    mov [r12], rax\n", walk, 8 * (b + 1));
            free(walk);
        }
    } else {
        fprintf(stderr, "[error] internal: unknown with word '%s'\n", name);
        exit(1);
    }
    word->with_a = a;
    word->with_b = b;
    AsmDefinition *def = (AsmDefinition *)xmalloc(sizeof(AsmDefinition));
    memset(def, 0, sizeof(AsmDefinition));
    def->name = str_dup(name);
    def->body = body;
    word->asm_def = def;
    /* At the front, so the definition never splits the top-level code
     * around the `with` block that uses it. */
    Form form = {0};
    form.kind = FORM_ASM;
    form.ptr = def;
    VEC_PUSH(&parser->module.forms, form);
    memmove(&parser->module.forms.data[1], &parser->module.forms.data[0],
            (parser->module.forms.len - 1) * sizeof(Form));
    parser->module.forms.data[0] = form;
    return word->name;
}

static void parser_emit_word(Parser *parser, const char *name) {
    Op op = {0};
    op.kind = OP_WORD;
    op.data.word = str_dup(name);
    parser_emit_op(parser, op);
}

/* `with` blocks open in the definition being parsed. */
static size_t parser_with_depth(Parser *parser) {
    size_t depth = 0;
    for (size_t i = 0; i < parser->control_len; i++) {
        if (strcmp(parser->control_stack[i].type, "with") == 0) {
            depth++;
        }
    }
    return depth;
}

/* A local of an open `with` block: the frame it is in (counted from the
 * innermost block) and its cell.  The innermost block naming it wins. */
static bool parser_find_with_local(Parser *parser, const char *name, int *depth, int *slot) {
    int d = 0;
    for (size_t i = parser->control_len; i-- > 0;) {
        if (strcmp(parser->control_stack[i].type, "with") != 0) {
            continue;
        }
        StrVec *names = &parser->control_stack[i].with_names;
        for (size_t k = 0; k < names->len; k++) {
            if (strcmp(names->data[k], name) == 0) {
                *depth = d;
                *slot = (int)k;
                return true;
            }
        }
        d++;
    }
    return false;
}

/* An asm body from tokens that carry no source text (injected by a macro):
 * a new line at each instruction mnemonic or label, no spaces inside
 * brackets or before commas.  As the Python compiler's
 * _reconstruct_asm_from_tokens. */
static char *asm_reconstruct_from_tokens(StrVec *toks) {
    static const char *starters[] = {
        "mov", "movzx", "movsx", "movsxd", "lea", "push", "pop", "add", "sub", "imul", "mul", "idiv", "div",
        "and", "or", "xor", "not", "neg", "inc", "dec", "cmp", "test", "call", "jmp", "je", "jne", "jg",
        "jge", "jl", "jle", "ja", "jae", "jb", "jbe", "jnz", "jz", "ret", "syscall", "nop", "sal", "sar",
        "shl", "shr", "rol", "ror", "loop", "cld", "std", "cmpsb", "stosb", "lodsb", "rep", "repe", "repne",
        "section", "global", "extern", "db", "dw", "dd", "dq", "resb", "resw", "resd", "resq", NULL,
    };
    size_t cap = 64, len = 0;
    char *out = (char *)xmalloc(cap);
    out[0] = '\0';
    bool line_start = true;
    char prev_last = 0;
    for (size_t i = 0; i < toks->len; i++) {
        const char *lex = toks->data[i];
        size_t lex_len = strlen(lex);
        bool starter = lex_len > 0 && lex[lex_len - 1] == ':';
        for (int k = 0; !starter && starters[k]; k++) {
            if (strcasecmp(lex, starters[k]) == 0) starter = true;
        }
        const char *sep = "";
        if (!line_start) {
            if (starter) {
                sep = "\n";
            } else if (prev_last == '[' || lex[0] == ']' || lex[0] == ',') {
                sep = "";
            } else {
                sep = " ";
            }
        }
        size_t need = len + strlen(sep) + lex_len + 2;
        if (need > cap) {
            cap = need * 2;
            out = (char *)realloc(out, cap);
        }
        len += (size_t)sprintf(out + len, "%s%s", sep, lex);
        line_start = false;
        prev_last = lex_len ? lex[lex_len - 1] : 0;
        if (lex[0] == ';') {
            out[len++] = '\n';
            out[len] = '\0';
            line_start = true;
            prev_last = 0;
        }
    }
    return out;
}

/* `{ v1 v2 ... }` or `{ ... }:N`: a list in static storage of N cells (the
 * number of values by default), set from the integer or character literal
 * values each time it runs. */
static void parser_handle_bss_list(Parser *parser, Token open) {
    BssList *bss = (BssList *)xmalloc(sizeof(BssList));
    memset(bss, 0, sizeof(BssList));
    size_t cap = 0;
    while (true) {
        Token tok = parser_next_token(parser);
        if (!tok.lexeme) {
            fprintf(stderr, "[error] %d:%d: unterminated '{' list (missing '}')\n", open.line, open.column + 1);
            exit(1);
        }
        if (strcmp(tok.lexeme, "}") == 0) {
            break;
        }
        int64_t value = 0;
        if (!try_parse_int(tok.lexeme, &value) && !parse_char_literal(tok.lexeme, &value)) {
            fprintf(stderr, "[error] %d:%d: only int/char literals are allowed in '{}' lists; got '%s'\n",
                    tok.line, tok.column + 1, tok.lexeme);
            exit(1);
        }
        if (bss->value_count == cap) {
            cap = cap ? cap * 2 : 8;
            bss->values = (int64_t *)realloc(bss->values, cap * sizeof(int64_t));
        }
        bss->values[bss->value_count++] = value;
    }
    bss->size = (int64_t)bss->value_count;
    Token next = parser_peek_token(parser);
    if (next.lexeme && next.lexeme[0] == ':' && next.lexeme[1]) {
        int64_t size = 0;
        if (try_parse_int(next.lexeme + 1, &size)) {
            parser_next_token(parser);
            if (size < (int64_t)bss->value_count) {
                fprintf(stderr, "[error] %d:%d: '{}' list has more values than its size %lld\n",
                        open.line, open.column + 1, (long long)size);
                exit(1);
            }
            bss->size = size;
        }
    }
    Op op = {0};
    op.kind = OP_BSS_LIST;
    op.data.ptr = bss;
    parser_emit_op(parser, op);
}

/* `break` (leave) or `continue` (next iteration) of the innermost loop:
 * `for`, `while ... do ... end` (control type "begin") or `begin ... again`
 * ("loop").  The frames of `with` blocks inside the loop are dropped first,
 * and `break` out of a `for` drops its counter. */
/* Adds a `label` close op to a custom control frame, at the front (before
 * the loop's own close ops) or at the back. */
static void parser_frame_add_label(CtMap *frame, const char *label, bool front) {
    CtValue close_ops = ct_map_get_or_nil(frame, "close_ops");
    if (close_ops.kind != CT_LIST) {
        close_ops = ct_make_list(ct_list_new());
        ct_map_put(frame, ct_str_key("close_ops"), close_ops);
    }
    CtMap *descriptor = ct_map_new();
    ct_map_put(descriptor, ct_str_key("op"), ct_make_str("label"));
    ct_map_put(descriptor, ct_str_key("data"), ct_make_str(label));
    CtValueVec *items = &close_ops.as.list->items;
    VEC_PUSH(items, ct_make_map(descriptor));
    if (front) {
        CtValue added = items->data[items->len - 1];
        memmove(&items->data[1], &items->data[0], (items->len - 1) * sizeof(CtValue));
        items->data[0] = added;
    }
}

static char *parser_frame_label(CtMap *frame, const char *key) {
    CtValue v = ct_map_get_or_nil(frame, key);
    return v.kind == CT_STR && v.as.str ? str_dup(v.as.str) : NULL;
}

/* `break` (leave) or `continue` (next iteration) of the innermost loop:
 * `for`, `while ... do ... end` (control type "begin"), `begin ... again`
 * ("loop"), or a loop frame a control override pushed ("for", "while",
 * "begin" with its labels in the frame map), as the Python compiler.  The
 * frames of `with` blocks inside the loop are dropped first, and `break`
 * out of a `for` drops its counter. */
static void parser_loop_exit(Parser *parser, bool is_break) {
    size_t withs = 0;
    for (size_t i = parser->control_len; i-- > 0;) {
        const char *type = parser->control_stack[i].type;
        CtMap *frame = parser->control_stack[i].frame;
        if (!frame && strcmp(type, "with") == 0) {
            withs++;
            continue;
        }
        bool is_for = strcmp(type, "for") == 0;
        bool is_loop = is_for || strcmp(type, "begin") == 0 ||
                       (!frame && strcmp(type, "loop") == 0) || (frame && strcmp(type, "while") == 0);
        if (!is_loop) {
            continue;
        }
        for (size_t k = 0; k < withs; k++) {
            parser_emit_word(parser, "__with_leave");
        }
        Op op = {0};
        char *target = NULL;
        if (frame) {
            if (is_for) {
                const char *key = is_break ? "break" : "continue";
                target = parser_frame_label(frame, key);
                if (!target) {
                    target = parser_new_label(parser, is_break ? "for_break" : "for_continue");
                    ct_map_put(frame, ct_str_key(key), ct_make_str(target));
                    parser_frame_add_label(frame, target, !is_break);
                }
            } else {
                target = parser_frame_label(frame, is_break ? "end" : "begin");
            }
        } else if (is_break) {
            target = str_dup(parser->control_stack[i].end_label);
        } else {
            if (is_for && !parser->control_stack[i].begin_label) {
                parser->control_stack[i].begin_label = parser_new_label(parser, "for_next");
            }
            target = str_dup(parser->control_stack[i].begin_label);
        }
        if (!target) {
            fprintf(stderr, "[error] '%s': the loop frame has no label to jump to\n", is_break ? "break" : "continue");
            exit(1);
        }
        if (is_break && is_for) {
            op.kind = OP_FOR_DROP;
            parser_emit_op(parser, op);
        }
        op.kind = OP_JUMP;
        op.data.label = target;
        parser_emit_op(parser, op);
        return;
    }
    fprintf(stderr, "[error] [parser-loop-control-outside-loop] '%s' outside a loop at %s\n",
            is_break ? "break" : "continue", parser_token_at(parser, parser->last_token));
    exit(1);
}

static void parser_handle_with(Parser *parser) {
    StrVec names;
    VEC_INIT(&names);
    while (!parser_eof(parser)) {
        Token tok = parser_next_token(parser);
        if (!tok.lexeme) {
            fprintf(stderr, "[error] unterminated with block\n");
            exit(1);
        }
        if (strcmp(tok.lexeme, "in") == 0) {
            break;
        }
        VEC_PUSH(&names, str_dup(tok.lexeme));
    }
    char *enter = str_printf("__with_enter_%zu", names.len);
    parser_emit_word(parser, parser_with_word(parser, enter));
    free(enter);
    parser_with_word(parser, "__with_leave");

    parser_push_control(parser, "with");
    parser->control_stack[parser->control_len - 1].with_names = names;
    /* Fill the frame from the stack: the last name takes the top value. */
    TokenVec injected;
    VEC_INIT(&injected);
    for (size_t i = names.len; i-- > 0;) {
        Token t = {0};
        char *cell = str_printf("__wl_0_%zu", i);
        t.lexeme = str_dup(parser_with_word(parser, cell));
        free(cell);
        VEC_PUSH(&injected, t);
        t.lexeme = str_dup("swap");
        VEC_PUSH(&injected, t);
        t.lexeme = str_dup("!");
        VEC_PUSH(&injected, t);
    }
    parser_inject_tokens(parser, &injected);
    names.data = NULL;
    names.len = 0;
    names.cap = 0;
}

static bool parser_run_pack_hooks(Parser *parser, Token token);
static bool parser_try_rewrite(Parser *parser, int stage);

static void parser_handle_token(Parser *parser, Token token) {
    if (parser->token_hook) {
        Word *hook = dictionary_lookup(parser->dictionary, parser->token_hook);
        if (!hook) {
            fprintf(stderr, "[error] unknown token hook '%s'\n", parser->token_hook);
            exit(1);
        }
        ct_stack_push(&parser->ct_vm->stack, ct_make_token(token));
        char *hook_name = str_dup(parser->token_hook);
        parser_push_exp_ctx(parser, "token-hook", hook_name, token);
        ct_word_call(parser->ct_vm, hook);
        parser_pop_exp_ctx(parser);
        free(hook_name);
        CtValue handled = ct_stack_pop(&parser->ct_vm->stack);
        if (ct_truthy(handled)) {
            return;
        }
    }

    if (strcmp(token.lexeme, "const") == 0) {
        /* `const NAME value` expands NAME to the single token `value`
         * (the Python compiler creates the macro lazily; here it is eager). */
        Token name = parser_next_token(parser);
        Token value = parser_next_token(parser);
        if (!name.lexeme || !value.lexeme) {
            fprintf(stderr, "[error] 'const' needs a name and a value: const NAME value\n");
            exit(1);
        }
        parser_start_macro(parser, name.lexeme, 0);
        VEC_PUSH(&parser->macro_recording.tokens, str_dup(value.lexeme));
        parser_finish_macro(parser);
        return;
    }

    if (strcmp(token.lexeme, "macro") == 0) {
        /* `macro name [(params)] body ;`: the body is compile-time code with
         * the parameters bound as $name; it ends at `;` at its own top level. */
        Token macro_token = token;
        Token name = parser_next_token(parser);
        if (!name.lexeme) {
            fprintf(stderr, "[error] macro missing name\n");
            exit(1);
        }
        if (parser->current_def || parser->macro_body.active) {
            fprintf(stderr, "[error] macro definitions must be top-level forms\n");
            exit(1);
        }
        char **params = NULL;
        int param_count = 0;
        int param_cap = 0;
        Token peek = parser_peek_token(parser);
        if (peek.lexeme && strcmp(peek.lexeme, "(") == 0) {
            parser_next_token(parser);
            for (;;) {
                Token param = parser_next_token(parser);
                if (!param.lexeme) {
                    fprintf(stderr, "[error] unterminated parameter list for macro '%s'\n", name.lexeme);
                    exit(1);
                }
                if (strcmp(param.lexeme, ")") == 0) break;
                /* As the Python compiler: a name, not a reserved word (or a
                 * block opener), given once. */
                {
                    static const char *const reserved[] = {"if", "else", "for", "while", "do", "word", "with",
                                                           "begin", "end", "again", "continue", "break", "exit",
                                                           "get_addr", NULL};
                    const char *pl = param.lexeme;
                    bool ident = (isalpha((unsigned char)pl[0]) || pl[0] == '_' || (unsigned char)pl[0] >= 0x80)
                                 && !strpbrk(pl, "(){};,[]\"'`$");
                    if (!ident) {
                        g_diag_at = macro_token;
                        g_diag_at_set = true;
                        fprintf(stderr, "[error] [macro-signature-invalid] invalid macro parameter name '%s' in macro "
                                        "'%s' at %s\n", pl, name.lexeme, parser_token_at(parser, param));
                        exit(1);
                    }
                    for (size_t r = 0; reserved[r]; r++) {
                        if (strcmp(pl, reserved[r]) == 0) {
                            g_diag_at = macro_token;
                        g_diag_at_set = true;
                        fprintf(stderr, "[error] [macro-signature-invalid] '%s' is a reserved word and cannot be a "
                                            "parameter of macro '%s'\n", pl, name.lexeme);
                            exit(1);
                        }
                    }
                    for (int k = 0; k < param_count; k++) {
                        if (strcmp(params[k], pl) == 0) {
                            g_diag_at = macro_token;
                        g_diag_at_set = true;
                        fprintf(stderr, "[error] [macro-signature-invalid] duplicate macro parameter '%s' in macro "
                                            "'%s'\n", pl, name.lexeme);
                            exit(1);
                        }
                    }
                }
                if (param_count + 1 > param_cap) {
                    param_cap = param_cap ? param_cap * 2 : 4;
                    params = (char **)xrealloc(params, (size_t)param_cap * sizeof(char *));
                }
                params[param_count++] = str_dup(param.lexeme);
            }
        }
        Definition *def = (Definition *)xmalloc(sizeof(Definition));
        memset(def, 0, sizeof(Definition));
        def->name = str_dup(name.lexeme);
        VEC_INIT(&def->body);
        def->compile_only = true;
        def->terminator = str_dup(";");
        parser->current_def = def;
        parser->macro_body.active = true;
        parser->macro_body.priority = parser_take_priority(parser);
        parser->macro_body.name = str_dup(name.lexeme);
        parser->macro_body.params = params;
        parser->macro_body.param_count = param_count;
        parser->macro_body.control_depth = parser->control_len;
        parser->macro_body.def = def;
        parser->macro_body.token_start = parser->pos;
        parser->macro_body.start_token = token;
        return;
    }

    if (strcmp(token.lexeme, "inline") == 0) {
        parser->pending_inline_def = true;
        return;
    }
    if (strcmp(token.lexeme, "priority") == 0) {
        Token value = parser_next_token(parser);
        int64_t priority = 0;
        if (!value.lexeme || !try_parse_int(value.lexeme, &priority)) {
            fprintf(stderr, "[error] 'priority' needs an integer: priority N <definition>\n");
            exit(1);
        }
        parser->has_pending_priority = true;
        parser->pending_priority = priority;
        return;
    }
    if (strcmp(token.lexeme, "preserve") == 0) {
        parser->pending_preserve_def = true;
        return;
    }

    if (strcmp(token.lexeme, "immediate") == 0) {
        if (!parser->last_defined) {
            fprintf(stderr, "[error] immediate used without a preceding definition\n");
            exit(1);
        }
        if (parser->last_defined->runtime_only) {
            fprintf(stderr, "[error] word '%s' is runtime-only and cannot be immediate\n", parser->last_defined->name);
            exit(1);
        }
        parser->last_defined->immediate = true;
        if (parser->last_defined->definition) {
            parser->last_defined->definition->immediate = true;
        }
        if (parser->last_defined->asm_def) {
            parser->last_defined->asm_def->immediate = true;
        }
        return;
    }

    if (strcmp(token.lexeme, "on-event") == 0 || strcmp(token.lexeme, "emit-event") == 0) {
        bool subscribe = token.lexeme[0] == 'o';
        Token pattern_tok = parser_next_token(parser);
        if (!pattern_tok.lexeme || (subscribe && (strcmp(pattern_tok.lexeme, "{") == 0
                                                  || strcmp(pattern_tok.lexeme, "where") == 0))) {
            fprintf(stderr, "[error] %s\n", subscribe ? "on-event requires an event pattern after the word definition"
                                                      : "emit-event requires a non-empty event name");
            exit(1);
        }
        char *pattern = NULL;
        if (!parse_string_literal(pattern_tok.lexeme, &pattern)) pattern = str_dup(pattern_tok.lexeme);
        if (!pattern[0]) {
            fprintf(stderr, "[error] %s\n", subscribe ? "on-event requires a non-empty event pattern"
                                                      : "emit-event requires a non-empty event name");
            exit(1);
        }
        CompileTimeVM *vm = parser->ct_vm;
        if (!subscribe) {
            /* emit-event NAME: publishes NAME with the directive's origin. */
            if (!l2_events_enabled) {
                fprintf(stderr, "[error] emit-event: events are disabled\n");
                exit(1);
            }
            CtMap *payload = ct_map_new();
            ct_map_put(payload, ct_str_key("source-origin"), ct_token_origin_value(&pattern_tok));
            ct_event_publish(vm, pattern, ct_make_map(payload), NULL);
            free(pattern);
            return;
        }
        /* `word h ... end on-event PATTERN`: h becomes a compile-only
         * handler of the events PATTERN matches. */
        Word *word = parser->last_defined;
        if (!word) {
            g_diag_at = token;
            g_diag_at_set = true;
            fprintf(stderr, "[error] [parser-directive-invalid] suffix 'on-event' requires a preceding word definition\n");
            exit(1);
        }
        if (word->runtime_only || word->immediate) {
            fprintf(stderr, "[error] event listener '%s' must be compile-only\n", word->name);
            exit(1);
        }
        word->compile_only = true;
        if (word->definition) word->definition->compile_only = true;
        ct_stack_push(&vm->stack, ct_make_str(pattern));
        ct_stack_push(&vm->stack, ct_make_str(word->name));
        ct_stack_push(&vm->stack, ct_make_nil());
        ct_intrinsic_event_subscribe(vm);
        ct_pop(vm);
        free(pattern);
        return;
    }

    if (strcmp(token.lexeme, "compile-only") == 0) {
        if (!parser->last_defined) {
            fprintf(stderr, "[error] compile-only used without a preceding definition\n");
            exit(1);
        }
        if (parser->last_defined->runtime_only) {
            fprintf(stderr, "[error] word '%s' is runtime-only and cannot be compile-only\n", parser->last_defined->name);
            exit(1);
        }
        parser->last_defined->compile_only = true;
        parser->last_defined->explicit_compile_only = true;
        if (parser->last_defined->definition) {
            parser->last_defined->definition->compile_only = true;
        }
        if (parser->last_defined->asm_def) {
            parser->last_defined->asm_def->compile_only = true;
        }
        if (parser->last_defined->prev_definition) {
            parser->last_defined->ct_definition = parser->last_defined->definition;
            parser->last_defined->definition = parser->last_defined->prev_definition;
            parser->last_defined->prev_definition = NULL;
        }
        if (parser->last_defined->prev_asm_def) {
            parser->last_defined->ct_asm_def = parser->last_defined->asm_def;
            parser->last_defined->asm_def = parser->last_defined->prev_asm_def;
            parser->last_defined->prev_asm_def = NULL;
        }
        return;
    }

    if (strcmp(token.lexeme, "runtime") == 0 || strcmp(token.lexeme, "runtime-only") == 0) {
        if (!parser->last_defined) {
            fprintf(stderr, "[error] runtime used without a preceding definition\n");
            exit(1);
        }
        if (parser->last_defined->immediate) {
            fprintf(stderr, "[error] word '%s' is immediate and cannot be runtime-only\n", parser->last_defined->name);
            exit(1);
        }
        if (parser->last_defined->explicit_compile_only) {
            fprintf(stderr, "[error] word '%s' is compile-only and cannot be runtime-only\n", parser->last_defined->name);
            exit(1);
        }
        /* A word made compile-only by the words it uses is runtime-only now,
         * as the Python compiler lets it be. */
        parser->last_defined->compile_only = false;
        if (parser->last_defined->definition) parser->last_defined->definition->compile_only = false;
        parser->last_defined->runtime_only = true;
        if (parser->last_defined->definition) {
            parser->last_defined->definition->runtime_only = true;
        }
        if (parser->last_defined->asm_def) {
            parser->last_defined->asm_def->runtime_only = true;
        }
        return;
    }

    if (strcmp(token.lexeme, "compile-time") == 0) {
        Token name = parser_next_token(parser);
        if (!name.lexeme) {
            fprintf(stderr, "[error] compile-time missing word name\n");
            exit(1);
        }
        Word *word = dictionary_lookup(parser->dictionary, name.lexeme);
        if (!word) {
            fprintf(stderr, "[error] unknown word '%s' for compile-time\n", name.lexeme);
            exit(1);
        }
        if (word->runtime_only) {
            fprintf(stderr, "[error] word '%s' is runtime-only\n", name.lexeme);
            exit(1);
        }
        /* What it leaves is compile-time data, not the program's (in eval
         * the two share a stack). */
        size_t depth = parser->ct_vm->stack.len;
        ct_word_call(parser->ct_vm, word);
        if (parser->ct_vm->stack.len > depth) parser->ct_vm->stack.len = depth;
        if (parser->current_def) {
            Op op = {0};
            op.kind = OP_WORD;
            op.data.word = str_dup(name.lexeme);
            parser_emit_op(parser, op);
        }
        return;
    }

    if (strcmp(token.lexeme, "here") == 0) {
        SourceLocation *loc = location_for_token(parser, token);
        char *text = str_printf("%s:%d:%d", loc->path, loc->line, loc->column);
        parser_emit_literal(parser, LIT_STRING, 0, 0.0, text);
        free(text);
        return;
    }

    if (strcmp(token.lexeme, "label") == 0) {
        Token name = parser_next_token(parser);
        if (!name.lexeme) {
            fprintf(stderr, "[error] label missing name\n");
            exit(1);
        }
        Op op = {0};
        op.kind = OP_LABEL;
        op.data.label = str_dup(name.lexeme);
        parser_emit_op(parser, op);
        return;
    }

    if (strcmp(token.lexeme, "goto") == 0) {
        Token name = parser_next_token(parser);
        if (!name.lexeme) {
            fprintf(stderr, "[error] goto missing label\n");
            exit(1);
        }
        Op op = {0};
        op.kind = OP_JUMP;
        op.data.label = str_dup(name.lexeme);
        parser_emit_op(parser, op);
        return;
    }

    if (strcmp(token.lexeme, "ret") == 0) {
        /* Returning from inside `with` blocks drops their frames. */
        for (size_t i = parser_with_depth(parser); i > 0; i--) {
            parser_emit_word(parser, "__with_leave");
        }
        Op op = {0};
        op.kind = OP_RET;
        parser_emit_op(parser, op);
        return;
    }

    if (strcmp(token.lexeme, "struct") == 0) {
        parser_handle_struct(parser);
        return;
    }

    if (strcmp(token.lexeme, "cstruct") == 0) {
        parser_handle_cstruct(parser, token);
        return;
    }

    if (strcmp(token.lexeme, "with") == 0) {
        parser_handle_with(parser);
        return;
    }

    char *str_lit = NULL;
    if (parse_string_literal(token.lexeme, &str_lit)) {
        parser_emit_literal(parser, LIT_STRING, 0, 0.0, str_lit);
        free(str_lit);
        return;
    }
    int64_t int_val = 0;
    if (try_parse_int(token.lexeme, &int_val) || parse_char_literal(token.lexeme, &int_val)) {
        parser_emit_literal(parser, LIT_INT, int_val, 0.0, NULL);
        return;
    }
    double float_val = 0.0;
    if (try_parse_float(token.lexeme, &float_val)) {
        parser_emit_literal(parser, LIT_FLOAT, 0, float_val, NULL);
        return;
    }

    if (token.lexeme[0] == '&') {
        if (token.lexeme[1] == '\0') {
            fprintf(stderr, "[error] missing word name after '&' at %d:%d\n", token.line, token.column + 1);
            exit(1);
        }
        Op op = {0};
        op.kind = OP_WORD_PTR;
        op.data.word = str_dup(token.lexeme + 1);
        parser_emit_op(parser, op);
        return;
    }

    int with_depth = 0, with_slot = 0;
    if (parser_find_with_local(parser, token.lexeme, &with_depth, &with_slot)) {
        /* A `with` local's name pushes its cell's address, like a global:
         * `x @` reads it and `x value !` writes it. */
        char *cell = str_printf("__wl_%d_%d", with_depth, with_slot);
        parser_emit_word(parser, parser_with_word(parser, cell));
        free(cell);
        return;
    }

    Word *word = dictionary_lookup(parser->dictionary, token.lexeme);
    if (word && (word->macro_expansion || word->macro_body)) {
        if (parser->macro_body.active) {
            /* Inside a macro body a macro name is a direct call. */
            Op op = {0};
            op.kind = OP_WORD;
            op.data.word = str_dup(word->name);
            parser_emit_op(parser, op);
            return;
        }
        parser_expand_macro(parser, word);
        return;
    }
    if (word && word->immediate) {
        /* What an immediate word emits is read right after it, in order. */
        CompileTimeVM *vm = parser->ct_vm;
        TokenVec emitted;
        VEC_INIT(&emitted);
        TokenVec *saved_out = vm->emit_out;
        vm->emit_out = &emitted;
        ct_word_call(parser->ct_vm, word);
        vm->emit_out = saved_out;
        /* It ran: nothing of it is compiled (as in the Python compiler). */
        parser_inject_tokens(parser, &emitted);
        return;
    }
    /* A word using a compile-time-only built-in (or one marked compile-only)
     * is compile-time code too.  Words that only share a name with a C VM
     * fast path (eval_program, the stack words) do not count. */
    if (word && (word->ct_only || word->explicit_compile_only) && parser->current_def
        && parser->definition_stack_len && !g_cli_diagnostics) {
        Word *current = parser->definition_stack[parser->definition_stack_len - 1];
        current->compile_only = true;
        if (current->definition) {
            current->definition->compile_only = true;
        }
    }

    if (!word) {
        word = (Word *)xmalloc(sizeof(Word));
        memset(word, 0, sizeof(Word));
        word->name = str_dup(token.lexeme);
        dictionary_register(parser->dictionary, word);
    }
    Op op = {0};
    op.kind = OP_WORD;
    op.data.word = str_dup(token.lexeme);
    parser_emit_op(parser, op);
}

/* ---- --leak-check (as the Python compiler's) -----------------------------
 *
 * The program is built and run under ptrace; the memory mappings and file
 * descriptors its own code makes and releases (the system call instruction
 * is in the executable's code, so the dynamic loader's and libc's are not
 * counted) are recorded, each with its call site: the word making the call
 * and its callers, found from the return addresses on the native stack.
 * Mappings still there at exit, descriptors still open (but the standard
 * streams), and releases of what the program never had are reported. */

#define LK_PAGE 4096
#define LK_MAX_FRAMES 6
#define LK_STACK_SCAN 1024

typedef struct {
    uint64_t *addrs;     /* the call instruction's address, then return addresses in the program's code */
    size_t len;
} LkSite;

typedef struct {
    uint64_t start, len;
    LkSite site;
} LkRegion;

typedef struct {
    char *what;
    LkSite site;
} LkAnomaly;

typedef struct {
    LkRegion *regions;
    size_t len, cap;
    long mmap_calls, munmap_calls, mremap_calls;
    LkAnomaly *anomalies;
    size_t anomaly_len, anomaly_cap;
} LkMaps;

typedef struct {
    int fd;
    char *how;
    LkSite site;
} LkFd;

typedef struct {
    LkFd *live;
    size_t len, cap;
    int *inherited;
    size_t inherited_len;
    long opened, closed;
    LkAnomaly *anomalies;
    size_t anomaly_len, anomaly_cap;
} LkFds;

/* The executable's code, for naming call sites. */
typedef struct {
    const char *exe;
    uint64_t (*ranges)[3];       /* start, end, file offset */
    size_t range_len;
    uint64_t *starts;            /* function starts (from nm), ascending */
    char **names;
    size_t fn_len;
    bool loaded;
    StrMap *label_names;         /* assembly label -> word name */
} LkSites;

static void lk_anomaly(LkAnomaly **list, size_t *len, size_t *cap, char *what, LkSite site) {
    if (*len == *cap) {
        *cap = *cap ? *cap * 2 : 8;
        *list = (LkAnomaly *)xrealloc(*list, *cap * sizeof(LkAnomaly));
    }
    (*list)[(*len)++] = (LkAnomaly){what, site};
}

static void lk_add(LkMaps *m, uint64_t start, uint64_t len, LkSite site) {
    if (m->len == m->cap) {
        m->cap = m->cap ? m->cap * 2 : 16;
        m->regions = (LkRegion *)xrealloc(m->regions, m->cap * sizeof(LkRegion));
    }
    m->regions[m->len++] = (LkRegion){start, len, site};
}

/* Removes [lo, lo + length rounded up to pages) from the regions it
 * overlaps, keeping what is left of each; the bytes of tracked regions it
 * covered, and the call site of the first (lowest) one. */
static uint64_t lk_release(LkMaps *m, uint64_t lo, uint64_t length, LkSite *site_out) {
    uint64_t hi = lo + ((length + LK_PAGE - 1) / LK_PAGE) * LK_PAGE;
    uint64_t covered = 0;
    uint64_t first_start = UINT64_MAX;
    LkSite first_site = {0};
    size_t i = 0;
    size_t initial = m->len;
    for (size_t seen = 0; seen < initial && i < m->len; seen++) {
        LkRegion r = m->regions[i];
        uint64_t end = r.start + r.len;
        if (r.start >= hi || end <= lo) {
            i++;
            continue;
        }
        if (r.start < first_start) {
            first_start = r.start;
            first_site = r.site;
        }
        memmove(&m->regions[i], &m->regions[i + 1], (m->len - i - 1) * sizeof(LkRegion));
        m->len--;
        covered += (end < hi ? end : hi) - (r.start > lo ? r.start : lo);
        if (r.start < lo) lk_add(m, r.start, lo - r.start, r.site);
        if (end > hi) lk_add(m, hi, end - hi, r.site);
    }
    if (site_out) *site_out = first_site;
    return covered;
}

static void lk_mmap(LkMaps *m, int64_t length, int64_t result, LkSite site) {
    m->mmap_calls++;
    if (result < 0 || length <= 0) return;
    lk_release(m, (uint64_t)result, (uint64_t)length, NULL);   /* a mapping over one replaces it */
    lk_add(m, (uint64_t)result, (uint64_t)length, site);
}

static void lk_munmap(LkMaps *m, uint64_t addr, int64_t length, int64_t result, LkSite site) {
    m->munmap_calls++;
    if (result != 0 || length <= 0) return;
    if (!lk_release(m, addr, (uint64_t)length, NULL)) {
        lk_anomaly(&m->anomalies, &m->anomaly_len, &m->anomaly_cap,
                   str_printf("munmap of 0x%llx (%lld bytes), which the program did not map", (unsigned long long)addr,
                              (long long)length), site);
    }
}

static void lk_mremap(LkMaps *m, uint64_t old_addr, int64_t old_len, int64_t new_len, int64_t result, LkSite site) {
    m->mremap_calls++;
    if (result < 0) return;
    if (old_len <= 0 || new_len <= 0) {
        lk_anomaly(&m->anomalies, &m->anomaly_len, &m->anomaly_cap,
                   str_printf("mremap of 0x%llx from %lld to %lld bytes", (unsigned long long)old_addr,
                              (long long)old_len, (long long)new_len), site);
        return;
    }
    LkSite mapped_at = {0};
    uint64_t covered = lk_release(m, old_addr, (uint64_t)old_len, &mapped_at);
    if (covered < (uint64_t)old_len) {
        lk_anomaly(&m->anomalies, &m->anomaly_len, &m->anomaly_cap,
                   str_printf("mremap of 0x%llx (%lld bytes), which the program %s", (unsigned long long)old_addr,
                              (long long)old_len, covered == 0 ? "did not map" : "mapped only in part"), site);
    }
    lk_release(m, (uint64_t)result, (uint64_t)new_len, NULL);
    lk_add(m, (uint64_t)result, (uint64_t)new_len, mapped_at.len ? mapped_at : site);
}

static void lk_inherited_drop(LkFds *f, int fd) {
    size_t k = 0;
    for (size_t i = 0; i < f->inherited_len; i++) if (f->inherited[i] != fd) f->inherited[k++] = f->inherited[i];
    f->inherited_len = k;
}

static long lk_fd_index(LkFds *f, int fd) {
    for (size_t i = 0; i < f->len; i++) if (f->live[i].fd == fd) return (long)i;
    return -1;
}

static void lk_fd_remove(LkFds *f, long index) {
    memmove(&f->live[index], &f->live[index + 1], (f->len - (size_t)index - 1) * sizeof(LkFd));
    f->len--;
}

static void lk_fd_open(LkFds *f, int fd, const char *how, LkSite site) {
    if (fd < 0) return;
    f->opened++;
    lk_inherited_drop(f, fd);
    long at = lk_fd_index(f, fd);
    if (at >= 0) lk_fd_remove(f, at);
    if (f->len == f->cap) {
        f->cap = f->cap ? f->cap * 2 : 16;
        f->live = (LkFd *)xrealloc(f->live, f->cap * sizeof(LkFd));
    }
    f->live[f->len++] = (LkFd){fd, str_dup(how), site};
}

static void lk_fd_replace(LkFds *f, int fd, const char *how, LkSite site) {
    if (fd < 0) return;
    long at = lk_fd_index(f, fd);
    if (at >= 0) {
        f->closed++;
        lk_fd_remove(f, at);
    }
    lk_fd_open(f, fd, how, site);
}

static void lk_fd_close(LkFds *f, int fd, int64_t result, LkSite site) {
    if (result == -9) {    /* EBADF: it was not open */
        lk_anomaly(&f->anomalies, &f->anomaly_len, &f->anomaly_cap,
                   str_printf("close of fd %d, which is not open (closed twice?)", fd), site);
        return;
    }
    long at = lk_fd_index(f, fd);
    if (at >= 0) {
        f->closed++;
        lk_fd_remove(f, at);
    } else {
        lk_inherited_drop(f, fd);
    }
}

static void lk_fd_close_range(LkFds *f, int64_t first, int64_t last, int64_t result) {
    if (result != 0) return;
    for (size_t i = 0; i < f->len;) {
        if (f->live[i].fd >= first && f->live[i].fd <= last) {
            f->closed++;
            lk_fd_remove(f, (long)i);
        } else {
            i++;
        }
    }
    size_t k = 0;
    for (size_t i = 0; i < f->inherited_len; i++) {
        if (!(f->inherited[i] >= first && f->inherited[i] <= last)) f->inherited[k++] = f->inherited[i];
    }
    f->inherited_len = k;
}

/* A word's name from its assembly label (sanitize_label, reversed). */
static char *lk_demangle(const char *label) {
    if (strncmp(label, "w_", 2) != 0) return str_dup(label);
    const char *body = label + 2;
    if (body[0] == '_' && isdigit((unsigned char)body[1])) body++;
    char *out = (char *)xmalloc(strlen(body) + 1);
    size_t k = 0;
    for (const char *p = body; *p;) {
        if (p[0] == '_' && isxdigit((unsigned char)p[1]) && isxdigit((unsigned char)p[2])
            && !isupper((unsigned char)p[1]) && !isupper((unsigned char)p[2])) {
            char hex[3] = {p[1], p[2], 0};
            int c = (int)strtol(hex, NULL, 16);
            if (!(isalnum(c) || c == 0x5f)) {
                out[k++] = (char)c;
                p += 3;
                continue;
            }
        }
        out[k++] = *p++;
    }
    out[k] = 0;
    return out;
}

static void lk_sites_load(LkSites *s) {
    s->loaded = true;
    char *cmd = str_printf("nm -n --defined-only '%s' 2>/dev/null", s->exe);
    FILE *nm = popen(cmd, "r");
    free(cmd);
    if (!nm) return;
    char line[1024];
    size_t cap = 0;
    while (fgets(line, sizeof line, nm)) {
        char addr[64], type[8], label[900];
        if (sscanf(line, "%63s %7s %899s", addr, type, label) != 3) continue;
        if ((strcmp(type, "t") != 0 && strcmp(type, "T") != 0) || strchr(label, '.')) continue;
        if (s->fn_len == cap) {
            cap = cap ? cap * 2 : 256;
            s->starts = (uint64_t *)xrealloc(s->starts, cap * sizeof(uint64_t));
            s->names = (char **)xrealloc(s->names, cap * sizeof(char *));
        }
        s->starts[s->fn_len] = strtoull(addr, NULL, 16);
        const char *known = s->label_names ? (const char *)strmap_get(s->label_names, label) : NULL;
        s->names[s->fn_len++] = known ? str_dup(known) : lk_demangle(label);
    }
    pclose(nm);
}

static long lk_function(LkSites *s, uint64_t addr) {
    long lo = 0, hi = (long)s->fn_len;
    while (lo < hi) {
        long mid = (lo + hi) / 2;
        if (s->starts[mid] <= addr) lo = mid + 1;
        else hi = mid;
    }
    return lo - 1;
}

/* Bytes of the executable's code at a run-time address, read from the file. */
static bool lk_code_bytes(LkSites *s, uint64_t addr, unsigned char *out, size_t size) {
    for (size_t i = 0; i < s->range_len; i++) {
        if (s->ranges[i][0] <= addr && addr + size <= s->ranges[i][1]) {
            FILE *fp = fopen(s->exe, "rb");
            if (!fp) return false;
            bool ok = fseek(fp, (long)(s->ranges[i][2] + (addr - s->ranges[i][0])), SEEK_SET) == 0
                      && fread(out, 1, size, fp) == size;
            fclose(fp);
            return ok;
        }
    }
    return false;
}

/* "word <- caller <- ..." of a raw call site; "" when unknown. */
static char *lk_resolve(LkSites *s, LkSite site) {
    if (!site.len) return str_dup("");
    if (!s->loaded) lk_sites_load(s);
    if (!s->fn_len) return str_dup("");
    long current = lk_function(s, site.addrs[0]);
    if (current < 0) return str_dup("");
    long frames[LK_MAX_FRAMES];
    size_t n = 0;
    frames[n++] = current;
    for (size_t i = 1; i < site.len; i++) {
        if (n >= LK_MAX_FRAMES || strcmp(s->names[frames[n - 1]], "main") == 0
            || strcmp(s->names[frames[n - 1]], "_start") == 0) break;
        uint64_t ret = site.addrs[i];
        unsigned char insn[5];
        if (!lk_code_bytes(s, ret - 5, insn, 5) || insn[0] != 0xE8) continue;
        int32_t rel;
        memcpy(&rel, insn + 1, 4);
        uint64_t target = ret + (int64_t)rel;
        if (lk_function(s, target) != frames[n - 1]) continue;
        long caller = lk_function(s, ret - 1);
        if (caller < 0) break;
        frames[n++] = caller;
    }
    char *text = str_dup("");
    bool first = true;
    for (size_t i = 0; i < n; i++) {
        if (strcmp(s->names[frames[i]], "_start") == 0) continue;
        char *more = str_printf("%s%s%s", text, first ? "" : " <- ", s->names[frames[i]]);
        free(text);
        text = more;
        first = false;
    }
    return text;
}

/* Report lines grouped by (kind, call site), the biggest groups first. */
typedef struct {
    char *kind;
    char *site;
    size_t count;
    int64_t sum;            /* bytes (regions) */
    uint64_t addr, size;    /* the first item (regions) */
    StrVec fds;
} LkGroup;

static LkGroup *lk_group(LkGroup **groups, size_t *len, size_t *cap, const char *kind, const char *site) {
    for (size_t i = 0; i < *len; i++) {
        if (strcmp((*groups)[i].kind, kind) == 0 && strcmp((*groups)[i].site, site) == 0) return &(*groups)[i];
    }
    if (*len == *cap) {
        *cap = *cap ? *cap * 2 : 8;
        *groups = (LkGroup *)xrealloc(*groups, *cap * sizeof(LkGroup));
    }
    LkGroup *g = &(*groups)[(*len)++];
    memset(g, 0, sizeof(*g));
    g->kind = str_dup(kind);
    g->site = str_dup(site);
    VEC_INIT(&g->fds);
    return g;
}

static void lk_sort_groups(LkGroup *groups, size_t len) {
    for (size_t i = 1; i < len; i++) {           /* stable, by size, biggest first */
        for (size_t j = i; j > 0 && groups[j - 1].count < groups[j].count; j--) {
            LkGroup t = groups[j];
            groups[j] = groups[j - 1];
            groups[j - 1] = t;
        }
    }
}

static void lk_print_details(FILE *out, LkGroup *groups, size_t len, bool fds) {
    lk_sort_groups(groups, len);
    size_t limit = 12;
    for (size_t i = 0; i < len && i < limit; i++) {
        LkGroup *g = &groups[i];
        const char *site = g->site;
        if (strncmp(g->kind, "anomaly:", 8) == 0) {
            fprintf(out, "[ctvm]   %s", g->kind + 8);
            if (g->count > 1) fprintf(out, " (x%zu)", g->count);
            if (*site) fprintf(out, ", in %s", site);
        } else if (!fds) {
            if (g->count == 1) fprintf(out, "[ctvm]   %llu bytes at 0x%llx still mapped", (unsigned long long)g->size,
                                       (unsigned long long)g->addr);
            else fprintf(out, "[ctvm]   %zu regions, %lld bytes still mapped", g->count, (long long)g->sum);
            if (*site) fprintf(out, ", mapped in %s", site);
        } else {
            char *list = str_dup("");
            for (size_t k = 0; k < g->fds.len && k < 8; k++) {
                char *more = str_printf("%s%s%s", list, k ? ", " : "", g->fds.data[k]);
                free(list);
                list = more;
            }
            if (g->fds.len > 8) {
                char *more = str_printf("%s, ...", list);
                free(list);
                list = more;
            }
            if (g->count == 1) fprintf(out, "[ctvm]   fd %s (%s) still open", list, g->kind);
            else fprintf(out, "[ctvm]   %zu fds (%s: %s) still open", g->count, g->kind, list);
            if (*site) fprintf(out, ", opened in %s", site);
            free(list);
        }
        fputc('\n', out);
    }
    if (len > limit) fprintf(out, "[ctvm]   ... and %zu more call sites\n", len - limit);
}

static bool lk_report_maps(LkMaps *m, LkSites *s) {
    int64_t bytes = 0;
    for (size_t i = 0; i < m->len; i++) bytes += (int64_t)m->regions[i].len;
    bool issues = m->len > 0 || m->anomaly_len > 0;
    FILE *out = issues ? stderr : stdout;
    fprintf(out, "[ctvm] mmap leak check %s: leaked_regions=%zu leaked_bytes=%lld mmap_calls=%ld munmap_calls=%ld "
                 "mremap_calls=%ld anomalies=%zu\n", issues ? "failed" : "passed", m->len, (long long)bytes,
            m->mmap_calls, m->munmap_calls, m->mremap_calls, m->anomaly_len);
    if (issues) {
        LkGroup *groups = NULL;
        size_t len = 0, cap = 0;
        for (size_t i = 0; i < m->len; i++) {
            char *site = lk_resolve(s, m->regions[i].site);
            LkGroup *g = lk_group(&groups, &len, &cap, "leak", site);
            if (!g->count) {
                g->addr = m->regions[i].start;
                g->size = m->regions[i].len;
            }
            g->count++;
            g->sum += (int64_t)m->regions[i].len;
            free(site);
        }
        for (size_t i = 0; i < m->anomaly_len; i++) {
            char *site = lk_resolve(s, m->anomalies[i].site);
            char *kind = str_printf("anomaly:%s", m->anomalies[i].what);
            lk_group(&groups, &len, &cap, kind, site)->count++;
            free(kind);
            free(site);
        }
        lk_print_details(out, groups, len, false);
    }
    fflush(out);
    return issues;
}

static bool lk_report_fds(LkFds *f, LkSites *s) {
    size_t leaked = 0;
    for (size_t i = 0; i < f->len; i++) leaked += f->live[i].fd > 2;
    bool issues = leaked > 0 || f->anomaly_len > 0;
    FILE *out = issues ? stderr : stdout;
    fprintf(out, "[ctvm] fd leak check %s: leaked_fds=%zu opened=%ld closed=%ld anomalies=%zu\n",
            issues ? "failed" : "passed", leaked, f->opened, f->closed, f->anomaly_len);
    if (issues) {
        /* By descriptor number. */
        for (size_t i = 1; i < f->len; i++) {
            for (size_t j = i; j > 0 && f->live[j - 1].fd > f->live[j].fd; j--) {
                LkFd t = f->live[j];
                f->live[j] = f->live[j - 1];
                f->live[j - 1] = t;
            }
        }
        LkGroup *groups = NULL;
        size_t len = 0, cap = 0;
        for (size_t i = 0; i < f->len; i++) {
            if (f->live[i].fd <= 2) continue;
            char *site = lk_resolve(s, f->live[i].site);
            LkGroup *g = lk_group(&groups, &len, &cap, f->live[i].how, site);
            g->count++;
            VEC_PUSH(&g->fds, str_printf("%d", f->live[i].fd));
            free(site);
        }
        for (size_t i = 0; i < f->anomaly_len; i++) {
            char *site = lk_resolve(s, f->anomalies[i].site);
            char *kind = str_printf("anomaly:%s", f->anomalies[i].what);
            lk_group(&groups, &len, &cap, kind, site)->count++;
            free(kind);
            free(site);
        }
        lk_print_details(out, groups, len, true);
    }
    fflush(out);
    return issues;
}

/* [lowest, highest) address of a non-PIE x86-64 executable's code (its
 * executable PT_LOAD segments); false for a PIE or another file. */
static bool lk_elf_code_range(const char *path, uint64_t *lo_out, uint64_t *hi_out) {
    FILE *fp = fopen(path, "rb");
    if (!fp) return false;
    unsigned char header[64];
    bool ok = fread(header, 1, 64, fp) == 64 && memcmp(header, "\177ELF", 4) == 0 && header[4] == 2;
    uint16_t e_type = 0, phentsize = 0, phnum = 0;
    uint64_t phoff = 0;
    if (ok) {
        memcpy(&e_type, header + 16, 2);
        memcpy(&phoff, header + 32, 8);
        memcpy(&phentsize, header + 54, 2);
        memcpy(&phnum, header + 56, 2);
        ok = e_type == 2 && phentsize >= 56;
    }
    uint64_t lo = UINT64_MAX, hi = 0;
    for (uint16_t i = 0; ok && i < phnum; i++) {
        unsigned char ph[64];
        if (fseek(fp, (long)(phoff + (uint64_t)i * phentsize), SEEK_SET) != 0 || fread(ph, 1, 56, fp) != 56) {
            ok = false;
            break;
        }
        uint32_t p_type, p_flags;
        uint64_t p_vaddr, p_memsz;
        memcpy(&p_type, ph, 4);
        memcpy(&p_flags, ph + 4, 4);
        memcpy(&p_vaddr, ph + 16, 8);
        memcpy(&p_memsz, ph + 40, 8);
        if (p_type == 1 && (p_flags & 1)) {
            if (p_vaddr < lo) lo = p_vaddr;
            if (p_vaddr + p_memsz > hi) hi = p_vaddr + p_memsz;
        }
    }
    fclose(fp);
    if (!ok || lo == UINT64_MAX || (lo >> 32) != ((hi - 1) >> 32)) return false;
    *lo_out = lo;
    *hi_out = hi;
    return true;
}

static const struct { int nr; const char *name; } lk_fd_openers[] = {
    {2, "open"}, {257, "openat"}, {437, "openat2"}, {85, "creat"}, {41, "socket"}, {43, "accept"},
    {288, "accept4"}, {32, "dup"}, {213, "epoll_create"}, {291, "epoll_create1"}, {284, "eventfd"},
    {290, "eventfd2"}, {283, "timerfd_create"}, {282, "signalfd"}, {289, "signalfd4"}, {253, "inotify_init"},
    {294, "inotify_init1"}, {319, "memfd_create"}, {300, "fanotify_init"}, {323, "userfaultfd"},
    {298, "perf_event_open"}, {434, "pidfd_open"}, {424, "pidfd_getfd"},
};
enum { LK_MMAP = 9, LK_MUNMAP = 11, LK_MREMAP = 25, LK_CLOSE = 3, LK_DUP2 = 33, LK_DUP3 = 292, LK_FCNTL = 72,
       LK_CLOSE_RANGE = 436, LK_PIPE = 22, LK_PIPE2 = 293, LK_SOCKETPAIR = 53 };

static const char *lk_opener(long nr) {
    for (size_t i = 0; i < ARRAY_LEN(lk_fd_openers); i++) if (lk_fd_openers[i].nr == nr) return lk_fd_openers[i].name;
    return NULL;
}

static bool lk_traced(long nr) {
    return nr == LK_MMAP || nr == LK_MUNMAP || nr == LK_MREMAP || nr == LK_CLOSE || nr == LK_DUP2 || nr == LK_DUP3
           || nr == LK_FCNTL || nr == LK_CLOSE_RANGE || nr == LK_PIPE || nr == LK_PIPE2 || nr == LK_SOCKETPAIR
           || lk_opener(nr);
}

/* A seccomp program returning SECCOMP_RET_TRACE for the traced calls made
 * from [lo, hi) (the executable's code; any address without one) and
 * SECCOMP_RET_ALLOW for every other. */
static struct sock_filter *lk_seccomp_filter(bool have_range, uint64_t lo, uint64_t hi, unsigned short *len_out) {
    long numbers[64];
    size_t count = 0;
    long fixed[] = {LK_CLOSE, LK_MMAP, LK_MUNMAP, LK_PIPE, LK_DUP2, LK_SOCKETPAIR, LK_MREMAP, LK_FCNTL, LK_DUP3,
                    LK_PIPE2, LK_CLOSE_RANGE};
    for (size_t i = 0; i < ARRAY_LEN(fixed); i++) numbers[count++] = fixed[i];
    for (size_t i = 0; i < ARRAY_LEN(lk_fd_openers); i++) numbers[count++] = lk_fd_openers[i].nr;
    struct sock_filter *prog = (struct sock_filter *)xmalloc((count + 16) * sizeof(struct sock_filter));
    size_t n = 0;
    /* jumps to "allow" / "trace" are patched once their places are known */
    size_t allow_jf[8], allow_jt[8], trace_jt[64];
    size_t ajf = 0, ajt = 0, tj = 0;
    prog[n++] = (struct sock_filter)BPF_STMT(BPF_LD | BPF_W | BPF_ABS, 4);
    allow_jf[ajf++] = n;
    prog[n++] = (struct sock_filter)BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, 0xC000003E, 0, 0);
    if (have_range) {
        prog[n++] = (struct sock_filter)BPF_STMT(BPF_LD | BPF_W | BPF_ABS, 12);
        allow_jf[ajf++] = n;
        prog[n++] = (struct sock_filter)BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, (uint32_t)(lo >> 32), 0, 0);
        prog[n++] = (struct sock_filter)BPF_STMT(BPF_LD | BPF_W | BPF_ABS, 8);
        allow_jf[ajf++] = n;
        prog[n++] = (struct sock_filter)BPF_JUMP(BPF_JMP | BPF_JGE | BPF_K, (uint32_t)lo, 0, 0);
        allow_jt[ajt++] = n;
        prog[n++] = (struct sock_filter)BPF_JUMP(BPF_JMP | BPF_JGE | BPF_K, (uint32_t)hi, 0, 0);
    }
    prog[n++] = (struct sock_filter)BPF_STMT(BPF_LD | BPF_W | BPF_ABS, 0);
    for (size_t i = 0; i < count; i++) {
        trace_jt[tj++] = n;
        prog[n++] = (struct sock_filter)BPF_JUMP(BPF_JMP | BPF_JEQ | BPF_K, (uint32_t)numbers[i], 0, 0);
    }
    size_t allow_at = n;
    prog[n++] = (struct sock_filter)BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_ALLOW);
    prog[n++] = (struct sock_filter)BPF_STMT(BPF_RET | BPF_K, SECCOMP_RET_TRACE);
    for (size_t i = 0; i < ajf; i++) prog[allow_jf[i]].jf = (unsigned char)(allow_at - allow_jf[i] - 1);
    for (size_t i = 0; i < ajt; i++) prog[allow_jt[i]].jt = (unsigned char)(allow_at - allow_jt[i] - 1);
    for (size_t i = 0; i < tj; i++) prog[trace_jt[i]].jt = (unsigned char)(allow_at + 1 - trace_jt[i] - 1);
    *len_out = (unsigned short)n;
    return prog;
}

/* Runs `exe` traced, reports its mappings and descriptors; its exit status
 * (*issues set when there were leaks), or -1 when it cannot be traced here. */
static int lk_run(const char *exe_in, char *const argv[], StrMap *label_names, bool *issues_out) {
    char *exe = realpath(exe_in, NULL);
    if (!exe) return -1;
    uint64_t lo = 0, hi = 0;
    bool have_range = lk_elf_code_range(exe, &lo, &hi);
    unsigned short prog_len = 0;
    struct sock_filter *prog = lk_seccomp_filter(have_range, lo, hi, &prog_len);
    fflush(stdout);
    fflush(stderr);
    int report[2];
    if (pipe2(report, O_CLOEXEC) != 0) return -1;
    pid_t pid = fork();
    if (pid < 0) return -1;
    if (pid == 0) {
        close(report[0]);
        if (ptrace(PTRACE_TRACEME, 0, NULL, NULL) != 0) _exit(126);
        bool filtered = false;
        struct sock_fprog fprog = {prog_len, prog};
        if (prctl(PR_SET_NO_NEW_PRIVS, 1, 0, 0, 0) == 0) {
            filtered = prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, &fprog, 0, 0) == 0;
        }
        if (write(report[1], filtered ? "1" : "0", 1) != 1) _exit(127);
        execv(exe, argv);
        _exit(127);
    }
    close(report[1]);
    char flag = '0';
    if (read(report[0], &flag, 1) != 1) flag = '0';
    close(report[0]);
    bool filtered = flag == '1';
    int status;
    waitpid(pid, &status, 0);
    if (!WIFSTOPPED(status)) return -1;
    long options = PTRACE_O_TRACESYSGOOD | PTRACE_O_EXITKILL;
    if (filtered) options |= PTRACE_O_TRACESECCOMP | PTRACE_O_TRACEFORK | PTRACE_O_TRACEVFORK | PTRACE_O_TRACECLONE;
    ptrace(PTRACE_SETOPTIONS, pid, NULL, (void *)options);

    /* The executable's code: only system calls made from it are the program's. */
    uint64_t (*ranges)[3] = NULL;
    size_t range_len = 0;
    char *maps_path = str_printf("/proc/%d/maps", (int)pid);
    FILE *maps = fopen(maps_path, "r");
    free(maps_path);
    char line[4096];
    while (maps && fgets(line, sizeof line, maps)) {
        unsigned long long start, end, offset;
        char perms[8], path[3000] = "";
        int n = sscanf(line, "%llx-%llx %7s %llx %*s %*s %2999s", &start, &end, perms, &offset, path);
        if (n < 5 || !strchr(perms, 'x')) continue;
        char *real = realpath(path, NULL);
        bool own = real && strcmp(real, exe) == 0;
        free(real);
        if (!own) continue;
        ranges = (uint64_t (*)[3])xrealloc(ranges, (range_len + 1) * sizeof(*ranges));
        ranges[range_len][0] = start;
        ranges[range_len][1] = end;
        ranges[range_len][2] = offset;
        range_len++;
    }
    if (maps) fclose(maps);
    LkFds fds;
    memset(&fds, 0, sizeof fds);
    char *fd_path = str_printf("/proc/%d/fd", (int)pid);
    DIR *dir = opendir(fd_path);
    free(fd_path);
    if (dir) {
        struct dirent *ent;
        while ((ent = readdir(dir))) {
            if (!isdigit((unsigned char)ent->d_name[0])) continue;
            fds.inherited = (int *)xrealloc(fds.inherited, (fds.inherited_len + 1) * sizeof(int));
            fds.inherited[fds.inherited_len++] = atoi(ent->d_name);
        }
        closedir(dir);
    }
    char *mem_path = str_printf("/proc/%d/mem", (int)pid);
    int mem_fd = open(mem_path, O_RDONLY);
    free(mem_path);
    LkSites sites = {exe, ranges, range_len, NULL, NULL, 0, false, label_names};
    LkMaps maps_ledger;
    memset(&maps_ledger, 0, sizeof maps_ledger);

#define LK_OWN(rip) ({ bool own_ = false; \
        for (size_t r_ = 0; r_ < range_len && !own_; r_++) own_ = ranges[r_][0] <= (rip) && (rip) <= ranges[r_][1]; \
        own_; })

    struct user_regs_struct regs;
    bool in_call = false;
    bool have_pending = false;
    long p_nr = 0;
    uint64_t p_args[4] = {0};
    LkSite p_site = {0};
    int deliver = 0;
    long resume = filtered ? PTRACE_CONT : PTRACE_SYSCALL;
    int exit_status = 0;
    pid_t *children = NULL;
    size_t child_len = 0;
    bool resume_main = true;
    for (;;) {
        if (resume_main) {
            ptrace((enum __ptrace_request)resume, pid, NULL, (void *)(intptr_t)deliver);
            deliver = 0;
        }
        resume_main = true;
        pid_t wpid = filtered ? waitpid(-1, &status, __WALL) : waitpid(pid, &status, 0);
        if (wpid < 0) break;
        if (wpid != pid) {
            /* One of the program's children: let it run. */
            resume_main = false;
            if (!WIFSTOPPED(status)) {
                for (size_t i = 0; i < child_len; i++) if (children[i] == wpid) children[i] = 0;
                continue;
            }
            bool known = false;
            for (size_t i = 0; i < child_len; i++) known = known || children[i] == wpid;
            if (!known) {
                children = (pid_t *)xrealloc(children, (child_len + 1) * sizeof(pid_t));
                children[child_len++] = wpid;
            }
            int sig = WSTOPSIG(status);
            int passed = ((status >> 16) || sig == SIGTRAP || sig == SIGSTOP) ? 0 : sig;
            ptrace(PTRACE_CONT, wpid, NULL, (void *)(intptr_t)passed);
            continue;
        }
        if (WIFEXITED(status)) {
            exit_status = WEXITSTATUS(status);
            break;
        }
        if (WIFSIGNALED(status)) {
            exit_status = 128 + WTERMSIG(status);
            break;
        }
        if (!WIFSTOPPED(status)) continue;
        int stop = WSTOPSIG(status);
        int seccomp_stop = SIGTRAP | (PTRACE_EVENT_SECCOMP << 8);
        if (filtered && (status >> 16) && (status >> 8) != seccomp_stop) continue;   /* fork / clone / exec */
        if (filtered && (status >> 8) == seccomp_stop) {
            ptrace(PTRACE_GETREGS, pid, NULL, &regs);
            have_pending = false;
            if (LK_OWN(regs.rip)) {
                p_nr = (long)regs.orig_rax;
                p_args[0] = regs.rdi; p_args[1] = regs.rsi; p_args[2] = regs.rdx; p_args[3] = regs.r10;
                p_site = (LkSite){0};
                if (mem_fd >= 0) {
                    unsigned char stack[LK_STACK_SCAN];
                    ssize_t got = pread(mem_fd, stack, sizeof stack, (off_t)regs.rsp);
                    size_t words = got > 0 ? (size_t)got / 8 : 0;
                    p_site.addrs = (uint64_t *)xmalloc((words + 1) * sizeof(uint64_t));
                    p_site.addrs[p_site.len++] = regs.rip;
                    for (size_t w = 0; w < words; w++) {
                        uint64_t value;
                        memcpy(&value, stack + w * 8, 8);
                        if (LK_OWN(value)) p_site.addrs[p_site.len++] = value;
                    }
                }
                have_pending = true;
            }
            in_call = true;
            resume = PTRACE_SYSCALL;          /* to this call's exit */
            continue;
        }
        if (stop != (SIGTRAP | 0x80)) {
            deliver = stop == SIGTRAP ? 0 : stop;   /* a signal for the program */
            continue;
        }
        ptrace(PTRACE_GETREGS, pid, NULL, &regs);
        if (filtered) {
            if ((int64_t)regs.rax == -38 && in_call && have_pending && (long)regs.orig_rax == p_nr) continue;
            resume = PTRACE_CONT;
        } else if (!in_call) {
            in_call = true;
            long nr = (long)regs.orig_rax;
            if (lk_traced(nr) && LK_OWN(regs.rip)) {
                p_nr = nr;
                p_args[0] = regs.rdi; p_args[1] = regs.rsi; p_args[2] = regs.rdx; p_args[3] = regs.r10;
                p_site = (LkSite){0};
                if (mem_fd >= 0) {
                    unsigned char stack[LK_STACK_SCAN];
                    ssize_t got = pread(mem_fd, stack, sizeof stack, (off_t)regs.rsp);
                    size_t words = got > 0 ? (size_t)got / 8 : 0;
                    p_site.addrs = (uint64_t *)xmalloc((words + 1) * sizeof(uint64_t));
                    p_site.addrs[p_site.len++] = regs.rip;
                    for (size_t w = 0; w < words; w++) {
                        uint64_t value;
                        memcpy(&value, stack + w * 8, 8);
                        if (LK_OWN(value)) p_site.addrs[p_site.len++] = value;
                    }
                }
                have_pending = true;
            }
            continue;
        }
        in_call = false;
        if (!have_pending) continue;
        have_pending = false;
        int64_t result = (int64_t)regs.rax;
        int32_t fd0 = (int32_t)p_args[0];
        switch (p_nr) {
            case LK_MMAP: lk_mmap(&maps_ledger, (int64_t)p_args[1], result, p_site); break;
            case LK_MUNMAP: lk_munmap(&maps_ledger, p_args[0], (int64_t)p_args[1], result, p_site); break;
            case LK_MREMAP:
                lk_mremap(&maps_ledger, p_args[0], (int64_t)p_args[1], (int64_t)p_args[2], result, p_site);
                break;
            case LK_CLOSE: lk_fd_close(&fds, fd0, result, p_site); break;
            case LK_DUP2: case LK_DUP3:
                lk_fd_replace(&fds, (int)result, p_nr == LK_DUP2 ? "dup2" : "dup3", p_site);
                break;
            case LK_FCNTL:
                if (p_args[1] == 0 || p_args[1] == 1030) lk_fd_open(&fds, (int)result, "fcntl F_DUPFD", p_site);
                break;
            case LK_CLOSE_RANGE: lk_fd_close_range(&fds, (int64_t)p_args[0], (int64_t)p_args[1], result); break;
            case LK_PIPE: case LK_PIPE2: case LK_SOCKETPAIR:
                if (result == 0 && mem_fd >= 0) {
                    int pair[2];
                    uint64_t at = p_nr == LK_SOCKETPAIR ? p_args[3] : p_args[0];
                    if (pread(mem_fd, pair, 8, (off_t)at) == 8) {
                        const char *how = p_nr == LK_PIPE ? "pipe" : p_nr == LK_PIPE2 ? "pipe2" : "socketpair";
                        lk_fd_open(&fds, pair[0], how, p_site);
                        lk_fd_open(&fds, pair[1], how, p_site);
                    }
                }
                break;
            default: {
                const char *how = lk_opener(p_nr);
                if (how) lk_fd_open(&fds, (int)result, how, p_site);
                break;
            }
        }
    }
#undef LK_OWN
    /* The program's children still running are let go. */
    for (size_t i = 0; i < child_len; i++) {
        if (!children[i]) continue;
        kill(children[i], SIGSTOP);
        for (int k = 0; k < 1000; k++) {
            int st;
            if (waitpid(children[i], &st, __WALL) < 0 || !WIFSTOPPED(st)) break;
            if (WSTOPSIG(st) == SIGSTOP && (st >> 16) == 0) {
                ptrace(PTRACE_DETACH, children[i], NULL, NULL);
                kill(children[i], SIGCONT);
                break;
            }
            ptrace(PTRACE_CONT, children[i], NULL, NULL);
        }
    }
    bool issues = lk_report_maps(&maps_ledger, &sites);
    issues = lk_report_fds(&fds, &sites) || issues;
    if (mem_fd >= 0) close(mem_fd);
    *issues_out = issues;
    return exit_status & 0xFF;
}

/* ---- The pass over the emitted assembly (as the Python compiler's) ------
 * Up to ten rounds, until nothing changes: (A) no-ops, self moves and
 * trivial arithmetic go; (B) jumps to a `jmp` go straight to its target,
 * and a `jmp` to the next label goes; (C) code after an unconditional
 * jmp / ret / ud2 up to the next label goes; (D) `jcc L1; jmp L2; L1:`
 * becomes `jncc L2; L1:`; (E) of adjacent labels, an unreferenced one goes
 * and its users take the next.  Runs of blank lines are collapsed. */

static bool ao_label_char(char c) {
    return isalnum((unsigned char)c) || c == '_' || c == '.' || c == '$' || c == '@';
}

static bool ao_label_name(const char *s, size_t n) {
    if (!n) return false;
    for (size_t i = 0; i < n; i++) if (!ao_label_char(s[i])) return false;
    return true;
}

/* The label a line is (nothing else on it), into buf; false when not one. */
static bool ao_label_only(const char *line, char *buf, size_t cap) {
    const char *a = line;
    while (isspace((unsigned char)*a)) a++;
    size_t n = strlen(a);
    while (n && isspace((unsigned char)a[n - 1])) n--;
    if (n < 2 || a[n - 1] != ':' || !ao_label_name(a, n - 1) || n - 1 >= cap) return false;
    memcpy(buf, a, n - 1);
    buf[n - 1] = 0;
    return true;
}

static bool ao_is_code(const char *line) {
    const char *a = line;
    while (isspace((unsigned char)*a)) a++;
    return *a && *a != ';';
}

/* The mnemonic (first token, lowercased) of an instruction line; "" for
 * a blank, comment, directive or label line. */
static void ao_hint(const char *line, char *buf, size_t cap) {
    const char *a = line;
    while (isspace((unsigned char)*a)) a++;
    buf[0] = 0;
    if (!*a || *a == ';' || *a == '%') return;
    size_t n = 0;
    while (a[n] && !isspace((unsigned char)a[n]) && a[n] != ';' && n + 1 < cap) {
        buf[n] = (char)tolower((unsigned char)a[n]);
        n++;
    }
    buf[n] = 0;
    if (n && buf[n - 1] == ':') buf[0] = 0;
}

#define AO_MAX_OPS 8
typedef struct {
    char mnem[32];
    char ops[AO_MAX_OPS][128];
    int nops;
} AoInsn;

static bool ao_parse(const char *line, AoInsn *out) {
    char code[512];
    size_t n = strcspn(line, ";");
    if (n >= sizeof code) return false;
    memcpy(code, line, n);
    code[n] = 0;
    char *a = code;
    while (isspace((unsigned char)*a)) a++;
    size_t len = strlen(a);
    while (len && isspace((unsigned char)a[len - 1])) a[--len] = 0;
    if (!len || *a == '%') return false;
    if (!strncasecmp(a, "section ", 8) || !strncasecmp(a, "global ", 7) || !strncasecmp(a, "extern ", 7)) return false;
    char label[256];
    if (ao_label_only(a, label, sizeof label)) return false;
    size_t m = strcspn(a, " \t");
    if (m >= sizeof out->mnem) return false;
    for (size_t i = 0; i < m; i++) out->mnem[i] = (char)tolower((unsigned char)a[i]);
    out->mnem[m] = 0;
    out->nops = 0;
    const char *p = a + m;
    while (*p) {
        while (*p == ' ' || *p == '\t' || *p == ',') p++;
        if (!*p) break;
        const char *e = strchr(p, ',');
        size_t l = e ? (size_t)(e - p) : strlen(p);
        size_t t = l;
        while (t && isspace((unsigned char)p[t - 1])) t--;
        if (t) {
            if (out->nops >= AO_MAX_OPS || t >= sizeof out->ops[0]) return false;
            memcpy(out->ops[out->nops], p, t);
            out->ops[out->nops][t] = 0;
            out->nops++;
        }
        p += l;
    }
    return true;
}

static char *ao_render(const char *mnem, const char *op, const char *original) {
    size_t indent = 0;
    while (original[indent] == ' ' || original[indent] == '\t') indent++;
    if (!indent) return str_printf("    %s %s", mnem, op);
    return str_printf("%.*s%s %s", (int)indent, original, mnem, op);
}

static const char *ao_invert(const char *mnem) {
    static const char *const pairs[][2] = {
        {"je", "jne"}, {"jne", "je"}, {"jz", "jnz"}, {"jnz", "jz"}, {"jg", "jle"}, {"jge", "jl"}, {"jl", "jge"},
        {"jle", "jg"}, {"ja", "jbe"}, {"jae", "jb"}, {"jb", "jae"}, {"jbe", "ja"}, {"jo", "jno"}, {"jno", "jo"},
        {"js", "jns"}, {"jns", "js"}, {"jp", "jnp"}, {"jnp", "jp"}};
    for (size_t i = 0; i < ARRAY_LEN(pairs); i++) if (strcmp(pairs[i][0], mnem) == 0) return pairs[i][1];
    return NULL;
}

static bool ao_is_jump_mnem(const char *mnem) {
    if (mnem[0] != 'j' || !mnem[1]) return false;
    for (const char *c = mnem + 1; *c; c++) if (!isalpha((unsigned char)*c)) return false;
    return true;
}

static long ao_next_code(StrVec *lines, size_t i) {
    for (size_t j = i; j < lines->len; j++) if (ao_is_code(lines->data[j])) return (long)j;
    return -1;
}

static void ao_set(StrVec *lines, size_t i, char *text) {
    free(lines->data[i]);
    lines->data[i] = text;
}

static void ao_label_positions(StrVec *lines, StrMap *pos) {
    strmap_init(pos);
    char label[256];
    for (size_t i = 0; i < lines->len; i++) {
        if (ao_label_only(lines->data[i], label, sizeof label)) strmap_set(pos, label, (void *)(intptr_t)(i + 1));
    }
}

static const char *ao_resolve_chain(const char *target, StrVec *lines, StrMap *pos) {
    StrMap seen;
    strmap_init(&seen);
    const char *cur = target;
    while (!strmap_has(&seen, cur)) {
        strmap_set(&seen, cur, (void *)1);
        size_t at = (size_t)(intptr_t)strmap_get(pos, cur);
        if (!at) break;
        long nxt = ao_next_code(lines, at);
        if (nxt < 0) break;
        AoInsn insn;
        if (!ao_parse(lines->data[nxt], &insn) || strcmp(insn.mnem, "jmp") != 0 || insn.nops != 1
            || !ao_label_name(insn.ops[0], strlen(insn.ops[0]))) break;
        static char held[16][128];      /* the targets followed (a chain is short) */
        static int slot = 0;
        snprintf(held[slot], sizeof held[slot], "%s", insn.ops[0]);
        cur = held[slot];
        slot = (slot + 1) % 16;
    }
    strmap_free(&seen);
    return cur;
}

static char *asm_optimize(const char *text) {
    StrVec lines;
    VEC_INIT(&lines);
    for (const char *p = text; *p;) {
        const char *e = strchr(p, '\n');
        size_t n = e ? (size_t)(e - p) : strlen(p);
        VEC_PUSH(&lines, ct_strndup(p, n));
        if (!e) break;
        p = e + 1;
    }
    char hint[64], label[256];
    for (int round = 0; round < 10; round++) {
        bool changed = false;
        /* A: local no-ops */
        size_t k = 0;
        for (size_t i = 0; i < lines.len; i++) {
            AoInsn insn;
            bool drop = false;
            ao_hint(lines.data[i], hint, sizeof hint);
            static const char *const cand[] = {"nop", "mov", "xchg", "lea", "add", "sub", "or", "xor", "shl", "shr",
                                               "sar", "imul", "mul", NULL};
            bool candidate = false;
            for (size_t c = 0; cand[c] && !candidate; c++) candidate = strcmp(cand[c], hint) == 0;
            if (candidate && ao_parse(lines.data[i], &insn)) {
                const char *m = insn.mnem;
                if (strcmp(m, "nop") == 0) drop = true;
                else if ((strcmp(m, "mov") == 0 || strcmp(m, "xchg") == 0) && insn.nops == 2
                         && strcmp(insn.ops[0], insn.ops[1]) == 0) drop = true;
                else if (strcmp(m, "lea") == 0 && insn.nops == 2 && insn.ops[1][0] == '[') {
                    const char *in = insn.ops[1] + 1;
                    while (isspace((unsigned char)*in)) in++;
                    size_t l = 0;
                    while (ao_label_char(in[l])) l++;
                    const char *after = in + l;
                    while (isspace((unsigned char)*after)) after++;
                    if (l && strcmp(after, "]") == 0 && strlen(insn.ops[0]) == l && strncmp(insn.ops[0], in, l) == 0) drop = true;
                } else if ((strcmp(m, "add") == 0 || strcmp(m, "sub") == 0 || strcmp(m, "or") == 0 || strcmp(m, "xor") == 0
                            || strcmp(m, "shl") == 0 || strcmp(m, "shr") == 0 || strcmp(m, "sar") == 0)
                           && insn.nops == 2 && (strcmp(insn.ops[1], "0") == 0 || strcmp(insn.ops[1], "0x0") == 0)) drop = true;
                else if ((strcmp(m, "imul") == 0 || strcmp(m, "mul") == 0) && insn.nops == 2
                         && (strcmp(insn.ops[1], "1") == 0 || strcmp(insn.ops[1], "0x1") == 0)) drop = true;
            }
            if (drop) {
                free(lines.data[i]);
                changed = true;
            } else {
                lines.data[k++] = lines.data[i];
            }
        }
        lines.len = k;
        /* B: jump threading, jumps to the next label */
        StrMap pos;
        ao_label_positions(&lines, &pos);
        for (size_t i = 0; i < lines.len; i++) {
            ao_hint(lines.data[i], hint, sizeof hint);
            if (hint[0] != 'j') continue;
            AoInsn insn;
            if (!ao_parse(lines.data[i], &insn) || insn.nops != 1 || !ao_label_name(insn.ops[0], strlen(insn.ops[0]))) continue;
            if (strcmp(insn.mnem, "jmp") != 0 && !ao_is_jump_mnem(insn.mnem)) continue;
            const char *target = ao_resolve_chain(insn.ops[0], &lines, &pos);
            char new_target[128];
            snprintf(new_target, sizeof new_target, "%s", target);
            if (strcmp(new_target, insn.ops[0]) != 0) {
                ao_set(&lines, i, ao_render(insn.mnem, new_target, lines.data[i]));
                changed = true;
            }
            if (strcmp(insn.mnem, "jmp") == 0) {
                long j = ao_next_code(&lines, i + 1);
                if (j >= 0 && ao_label_only(lines.data[j], label, sizeof label) && strcmp(label, new_target) == 0) {
                    ao_set(&lines, i, str_dup(""));
                    changed = true;
                }
            }
        }
        strmap_free(&pos);
        /* C: code after an unconditional terminator, up to a label */
        bool unreachable = false;
        for (size_t i = 0; i < lines.len; i++) {
            if (ao_label_only(lines.data[i], label, sizeof label)) unreachable = false;
            if (!ao_is_code(lines.data[i])) continue;
            AoInsn insn;
            bool parsed = ao_parse(lines.data[i], &insn);
            if (unreachable && parsed) {
                ao_set(&lines, i, str_dup(""));
                changed = true;
                continue;
            }
            if (parsed && (strcmp(insn.mnem, "jmp") == 0 || strcmp(insn.mnem, "ret") == 0 || strcmp(insn.mnem, "ud2") == 0)) {
                unreachable = true;
            }
        }
        /* D: jcc L1; jmp L2; L1:  ->  jncc L2; L1: */
        for (size_t i = 0; i < lines.len;) {
            ao_hint(lines.data[i], hint, sizeof hint);
            AoInsn insn, jump;
            const char *inv = NULL;
            long j = -1, k2 = -1;
            if (hint[0] == 'j' && strcmp(hint, "jmp") != 0 && ao_parse(lines.data[i], &insn)
                && (inv = ao_invert(insn.mnem)) && insn.nops == 1 && ao_label_name(insn.ops[0], strlen(insn.ops[0]))
                && (j = ao_next_code(&lines, i + 1)) >= 0 && ao_parse(lines.data[j], &jump)
                && strcmp(jump.mnem, "jmp") == 0 && jump.nops == 1 && (k2 = ao_next_code(&lines, (size_t)j + 1)) >= 0
                && ao_label_only(lines.data[k2], label, sizeof label) && strcmp(label, insn.ops[0]) == 0) {
                ao_set(&lines, i, ao_render(inv, jump.ops[0], lines.data[i]));
                ao_set(&lines, (size_t)j, str_dup(""));
                changed = true;
                i = (size_t)k2 + 1;
                continue;
            }
            i++;
        }
        /* E: adjacent labels */
        bool adjacent = false, pending = false;
        for (size_t i = 0; i < lines.len && !adjacent; i++) {
            if (ao_label_only(lines.data[i], label, sizeof label)) {
                if (pending) adjacent = true;
                pending = true;
                continue;
            }
            if (ao_is_code(lines.data[i])) pending = false;
        }
        if (adjacent) {
            StrMap referenced, alias;
            strmap_init(&referenced);
            strmap_init(&alias);
            for (size_t i = 0; i < lines.len; i++) {
                AoInsn insn;
                if (!ao_parse(lines.data[i], &insn)) continue;
                for (int o = 0; o < insn.nops; o++) {
                    if (ao_label_name(insn.ops[o], strlen(insn.ops[o]))) {
                        strmap_set(&referenced, insn.ops[o], (void *)1);
                        continue;
                    }
                    for (const char *q = insn.ops[o]; *q; q++) {
                        const char *start = NULL;
                        if (!strncasecmp(q, "rel", 3) && (q == insn.ops[o] || !isalnum((unsigned char)q[-1]))
                            && isspace((unsigned char)q[3])) {
                            start = q + 3;
                        } else if (!strncasecmp(q, "rip", 3) && (q == insn.ops[o] || !isalnum((unsigned char)q[-1]))) {
                            const char *r = q + 3;
                            while (isspace((unsigned char)*r)) r++;
                            if (*r == '+') start = r + 1;
                        }
                        if (!start) continue;
                        while (isspace((unsigned char)*start)) start++;
                        size_t l = 0;
                        while (ao_label_char(start[l])) l++;
                        if (l) {
                            char *name = ct_strndup(start, l);
                            strmap_set(&referenced, name, (void *)1);
                            free(name);
                        }
                    }
                }
            }
            for (size_t i = 0; i < lines.len;) {
                char src[256];
                if (!ao_label_only(lines.data[i], src, sizeof src)) {
                    i++;
                    continue;
                }
                size_t j = i + 1;
                while (j < lines.len) {
                    if (!ao_is_code(lines.data[j])) {
                        j++;
                        continue;
                    }
                    char dst[256];
                    if (ao_label_only(lines.data[j], dst, sizeof dst) && !strmap_has(&referenced, src)) {
                        strmap_set(&alias, src, str_dup(dst));
                        ao_set(&lines, i, str_dup(""));
                        changed = true;
                    }
                    break;
                }
                i = j;
            }
            for (size_t i = 0; i < lines.len; i++) {
                AoInsn insn;
                if (!ao_parse(lines.data[i], &insn) || insn.nops != 1 || !ao_label_name(insn.ops[0], strlen(insn.ops[0]))) continue;
                const char *mapped = insn.ops[0];
                for (int hops = 0; hops < 64; hops++) {
                    const char *next = (const char *)strmap_get(&alias, mapped);
                    if (!next) break;
                    mapped = next;
                }
                if (strcmp(mapped, insn.ops[0]) != 0) {
                    ao_set(&lines, i, ao_render(insn.mnem, mapped, lines.data[i]));
                    changed = true;
                }
            }
            strmap_free(&referenced);
        }
        if (!changed) break;
    }
    /* Runs of blank lines become one. */
    size_t total = 1;
    for (size_t i = 0; i < lines.len; i++) total += strlen(lines.data[i]) + 1;
    char *out = (char *)xmalloc(total);
    size_t k = 0;
    int blank = 0;
    for (size_t i = 0; i < lines.len; i++) {
        const char *a = lines.data[i];
        while (isspace((unsigned char)*a)) a++;
        if (!*a) {
            if (++blank > 1) {
                free(lines.data[i]);
                continue;
            }
        } else {
            blank = 0;
        }
        if (k) out[k++] = '\n';
        size_t n = strlen(lines.data[i]);
        memcpy(out + k, lines.data[i], n);
        k += n;
        free(lines.data[i]);
    }
    out[k++] = '\n';
    out[k] = 0;
    VEC_FREE(&lines);
    return out;
}

/* The CT word's value in the code: 0 in a compiled program; a --leak-check
 * run switches the constant to make it 1 (as the Python compiler does). */
#define L2_CT_FLAG_OFF "0x4C3243545F464C47"
#define L2_CT_FLAG_ON "0xCC3243545F464C47"

int l2_cli(int argc, char **argv) {
    StrVec inputs;
    StrVec include_dirs;
    StrVec libs;
    VEC_INIT(&inputs);
    VEC_INIT(&include_dirs);
    VEC_INIT(&libs);
    const char *output = NULL;
    const char *artifact = "exe";
    bool c_abi = false;
    bool o0 = false, o2 = false, no_stack_check = false, no_peephole = false, no_folding = false;
    bool no_loop_unroll = false, no_auto_inline = false, leak_check = false, no_asm_opt = false;
    const char *temp_dir = "build";
    bool emit_asm = false;
    bool debug = false;
    bool ct_run_main = false;
    bool no_artifact = false;
    pp_defines_reset();

    for (int i = 1; i < argc; i++) {
        const char *arg = argv[i];
        if (strcmp(arg, "-D") == 0 && i + 1 < argc) {
            pp_define(argv[++i]);       /* for ifdef / ifndef */
            continue;
        }
        if (strncmp(arg, "-D", 2) == 0 && arg[2]) {
            pp_define(arg + 2);
            continue;
        }
        if (strcmp(arg, "-o") == 0 && i + 1 < argc) {
            output = argv[++i];
            continue;
        }
        if (strcmp(arg, "--emit-asm") == 0) {
            emit_asm = true;
            continue;
        }
        if (strcmp(arg, "--artifact") == 0 && i + 1 < argc) {
            artifact = argv[++i];
            if (strcmp(artifact, "exe") && strcmp(artifact, "shared") && strcmp(artifact, "static")
                && strcmp(artifact, "obj")) {
                fprintf(stderr, "[error] --artifact must be exe, shared, static or obj (got '%s')\n", artifact);
                return 1;
            }
            continue;
        }
        if (strcmp(arg, "--c-abi") == 0) {
            c_abi = true;
            continue;
        }
        if (strcmp(arg, "-O0") == 0) { o0 = true; continue; }
        if (strcmp(arg, "-O2") == 0) { o2 = true; continue; }
        if (strcmp(arg, "--no-stack-check") == 0) { no_stack_check = true; continue; }
        if (strcmp(arg, "--no-peephole") == 0) { no_peephole = true; continue; }
        if (strcmp(arg, "--no-folding") == 0) { no_folding = true; continue; }
        if (strcmp(arg, "--no-loop-unroll") == 0) { no_loop_unroll = true; continue; }
        if (strcmp(arg, "--no-auto-inline") == 0) { no_auto_inline = true; continue; }
        if (strcmp(arg, "--check-rstack") == 0) { emit_rstack_check = true; continue; }
        if (strcmp(arg, "--leak-check") == 0) { leak_check = true; continue; }
        if (strcmp(arg, "--no-asm-opt") == 0) { no_asm_opt = true; continue; }
        if (strcmp(arg, "--Werror") == 0) { g_werror = true; continue; }
        if ((strcmp(arg, "-W") == 0 && i + 1 < argc) || (strncmp(arg, "-W", 2) == 0 && arg[2])) {
            const char *name = arg[2] ? arg + 2 : argv[++i];
            if (strcmp(name, "redefine") == 0 || strcmp(name, "all") == 0) g_warn_redefine = true;
            continue;
        }
        if (strcmp(arg, "--no-cache") == 0 || strcmp(arg, "--no-daemon") == 0) continue;   /* nothing to cache */
        if (strcmp(arg, "--dbg") == 0) {
            debug = true;
            continue;
        }
        if (strcmp(arg, "--ct-run-main") == 0) {
            ct_run_main = true;
            continue;
        }
        if (strcmp(arg, "--no-artifact") == 0) {
            no_artifact = true;
            continue;
        }
        if (strcmp(arg, "--script") == 0) {
            ct_run_main = true;
            no_artifact = true;
            continue;
        }
        if ((strcmp(arg, "-I") == 0 || strcmp(arg, "--include") == 0) && i + 1 < argc) {
            VEC_PUSH(&include_dirs, str_dup(argv[++i]));
            continue;
        }
        if (strncmp(arg, "-I", 2) == 0 && strlen(arg) > 2) {
            VEC_PUSH(&include_dirs, str_dup(arg + 2));
            continue;
        }
        if ((strcmp(arg, "-l") == 0) && i + 1 < argc) {
            const char *lib = argv[++i];
            if (strchr(lib, '/')) {
                VEC_PUSH(&libs, str_dup(lib));      /* a path: linked as it is */
            } else if (strstr(lib, ".so") || strstr(lib, ".a")) {
                VEC_PUSH(&libs, str_printf("-l:%s", lib));
            } else {
                VEC_PUSH(&libs, str_printf("-l%s", lib));
            }
            continue;
        }
        if (strncmp(arg, "-l", 2) == 0 && strlen(arg) > 2) {
            VEC_PUSH(&libs, str_dup(arg));
            continue;
        }
        if (strcmp(arg, "--temp-dir") == 0 && i + 1 < argc) {
            temp_dir = argv[++i];
            continue;
        }
        if (arg[0] == '-') {
            fprintf(stderr, "[error] unknown option: %s\n", arg);
            return 1;
        }
        VEC_PUSH(&inputs, str_dup(arg));
    }

    if (inputs.len == 0) {
        fprintf(stderr, "usage: %s <source.sl> [-o output] [-D NAME] [-I dir] [-l lib] [--artifact exe|shared|static|obj] "
                        "[--c-abi] [--emit-asm] [--ct-run-main] [--no-artifact] [--script]\n", argv[0]);
        return 1;
    }
    bool library = strcmp(artifact, "exe") != 0;
    /* As the Python compiler: -O2 compiles fastest (no optimizations, no
     * checks), -O0 has no optimizations but inlining. */
    emit_stack_check = !no_stack_check && !o2;
    emit_peephole = !no_peephole && !o0 && !o2;
    emit_folding = !no_folding && !o0 && !o2;
    emit_unroll = !no_loop_unroll && !o0 && !o2;
    emit_auto_inline = !no_auto_inline && !o2;
    {
        /* As the Python compiler: L2_CHECK_RSTACK also asks for it. */
        const char *env = getenv("L2_CHECK_RSTACK");
        if (env && *env && strcasecmp(env, "0") && strcasecmp(env, "false") && strcasecmp(env, "no")) {
            emit_rstack_check = true;
        }
    }
    if (c_abi && !library) {
        fprintf(stderr, "[error] --c-abi requires --artifact shared, static, or obj\n");
        return 1;
    }
    /* The source's stem: the name of a library, its default output and its
     * C header guard. */
    char *stem;
    {
        const char *b = strrchr(inputs.data[0], '/');
        b = b ? b + 1 : inputs.data[0];
        const char *dot = strrchr(b, '.');
        stem = dot && dot != b ? ct_strndup(b, (size_t)(dot - b)) : str_dup(b);
    }
    const char *explicit_output = output;
    if (!output) {
        if (emit_asm) output = str_printf("%s.asm", stem);
        else if (strcmp(artifact, "shared") == 0) output = str_printf("lib%s.so", stem);
        else if (strcmp(artifact, "static") == 0) output = str_printf("lib%s.a", stem);
        else if (strcmp(artifact, "obj") == 0) output = str_printf("%s.o", stem);
        else output = "a.out";
    }

    VEC_PUSH(&include_dirs, str_dup("."));
    VEC_PUSH(&include_dirs, str_dup("./stdlib"));

    /* Errors from here to the end of emission are reported as the Python
     * compiler reports them (diag_report_text). */
    g_cli_diagnostics = true;
    static jmp_buf cli_guard;
    static Parser *cli_parser = NULL;
    l2_capture_begin();
    if (setjmp(cli_guard) != 0) {
        g_l2_exit_guard = NULL;
        char *text = l2_capture_take();
        diag_report_text(cli_parser, text, NULL);
        diag_finish();
        return 1;
    }
    g_l2_exit_guard = &cli_guard;

    StrMap visited;
    strmap_init(&visited);
    StrVec sources;
    VEC_INIT(&sources);
    FileSpanVec file_spans;
    VEC_INIT(&file_spans);
    int line_counter = 1;
    for (size_t i = 0; i < inputs.len; i++) {
        if (i == 0) l2_imports_seen_reset(&include_dirs);
        char *expanded = expand_imports(inputs.data[i], &include_dirs, &visited, &file_spans, &line_counter);
        VEC_PUSH(&sources, expanded);
    }
    char *combined = str_join_parts(sources.data, sources.len, NULL, NULL);

    /* Zeroed, as the eval contexts (static) are: fields an init does not
     * set start empty. */
    static Dictionary dict;
    dictionary_init(&dict);
    static Reader reader;
    reader_init(&reader);
    static Parser parser;
    parser_init(&parser, &dict, &reader);
    cli_parser = &parser;
    parser.file_spans = file_spans;
    parser.primary_path = inputs.len ? str_dup(inputs.data[0]) : NULL;
    static CompileTimeVM vm;
    ct_vm_init(&vm, &parser);
    parser.ct_vm = &vm;
    bootstrap_dictionary(&dict, &parser, &vm);
    register_builtin_syscall(&parser);

    parse_tokens(&parser, combined);
    l2_capture_begin();       /* the parser's loop ends it */

    if (leak_check) {
        /* The program, built with CT on, runs traced (lk_run). */
        Emission emission = emit_module(&parser, &dict, debug);
        char *asm_text = emission_snapshot(&emission);
        if (!o0 && !o2 && !no_asm_opt) asm_text = asm_optimize(asm_text);
        g_l2_exit_guard = NULL;
        l2_capture_end();
        diag_flush();
        for (char *at = strstr(asm_text, L2_CT_FLAG_OFF); at; at = strstr(at, L2_CT_FLAG_OFF)) {
            memcpy(at, L2_CT_FLAG_ON, strlen(L2_CT_FLAG_ON));
        }
        mkdir(temp_dir, 0755);
        char *asm_path = str_printf("%s/%s.ctrun.asm", temp_dir, stem);
        char *obj_path = str_printf("%s/%s.ctrun.o", temp_dir, stem);
        char *exe_path = str_printf("%s/%s.ctrun", temp_dir, stem);
        write_file(asm_path, asm_text);
        if (parser.uses_libc && !strvec_contains(&libs, "-lc")) VEC_PUSH(&libs, str_dup("-lc"));
        if (parser.uses_libm && !strvec_contains(&libs, "-lm")) VEC_PUSH(&libs, str_dup("-lm"));
        run_nasm(asm_path, obj_path, debug);
        unlink(exe_path);
        run_linker(obj_path, exe_path, debug, &libs, false, parser.uses_libc);
        /* Call sites are named by the words' labels. */
        StrMap labels;
        strmap_init(&labels);
        for (size_t i = 0; i < dict.words.cap; i++) {
            Word *w = dict.words.keys && dict.words.keys[i] ? (Word *)dict.words.values[i] : NULL;
            if (!w || !w->name) continue;
            char *sanitized = sanitize_label(w->name);
            char *label = str_printf("w_%s", sanitized);
            strmap_set(&labels, label, w->name);
            free(sanitized);
            free(label);
        }
        char *argv0 = str_printf("./%s", explicit_output ? explicit_output : stem);
        char *run_argv[] = {argv0, NULL};
        bool issues = false;
        int code = lk_run(exe_path, run_argv, &labels, &issues);
        if (code < 0) {
            fprintf(stderr, "[error] --leak-check: cannot trace the program here\n");
            return 1;
        }
        if (issues) return 1;
        printf("[info] skipped artifact generation (--no-artifact)\n");
        fflush(stdout);
        return code;
    }

    if (ct_run_main) {
        Word *entry = dictionary_lookup(&dict, "main");
        if (!entry) {
            fprintf(stderr, "[error] --ct-run-main requested but 'main' is not defined\n");
            return 1;
        }
        ct_vm_reset(&vm);
        ct_word_call(&vm, entry);
    }

    if (no_artifact) {
        /* Compiled through emission as the Python compiler does: its checks run. */
        emit_library_mode = library;
        (void)emit_module(&parser, &dict, debug);
        emit_library_mode = false;
        g_l2_exit_guard = NULL;
        l2_capture_end();
        diag_flush();
        printf("[info] skipped artifact generation (--no-artifact)\n");
        return 0;
    }

    if (parser.uses_libc && !strvec_contains(&libs, "-lc")) {
        VEC_PUSH(&libs, str_dup("-lc"));
    }
    if (parser.uses_libm && !strvec_contains(&libs, "-lm")) {
        VEC_PUSH(&libs, str_dup("-lm"));
    }

    emit_library_mode = library;
    emit_c_abi = c_abi;
    emit_module_name = stem;
    Emission emission = emit_module(&parser, &dict, debug);
    char *asm_text = emission_snapshot(&emission);
    if (!o0 && !o2 && !no_asm_opt) asm_text = asm_optimize(asm_text);   /* as the Python compiler */
    emit_library_mode = false;
    emit_c_abi = false;
    g_l2_exit_guard = NULL;
    l2_capture_end();
    diag_flush();
    /* A C ABI artifact carries its declarations: OUTPUT with .h for its suffix. */
    if (c_abi && emit_c_header) {
        const char *b = strrchr(output, '/');
        b = b ? b + 1 : output;
        const char *dot = strrchr(b, '.');
        size_t keep = dot && dot != b ? (size_t)(dot - output) : strlen(output);
        char *header_path = str_printf("%.*s.h", (int)keep, output);
        write_file(header_path, emit_c_header);
        printf("[info] wrote %s\n", header_path);
        free(header_path);
    }

    char *asm_path = NULL;
    char *obj_path = NULL;
    if (emit_asm) {
        asm_path = str_dup(output);
    } else {
        mkdir(temp_dir, 0755);
        const char *base = strrchr(output, '/');
        base = base ? base + 1 : output;
        asm_path = str_printf("%s/%s.asm", temp_dir, base);
        obj_path = str_printf("%s/%s.o", temp_dir, base);
    }

    write_file(asm_path, asm_text);
    if (emit_asm) {
        return 0;
    }
    run_nasm(asm_path, obj_path, debug);
    if (strcmp(artifact, "obj") == 0) {
        char *cmd[] = {"cp", obj_path, (char *)output, NULL};
        run_cmd(cmd);
    } else if (strcmp(artifact, "static") == 0) {
        unlink(output);
        char *cmd[] = {"ar", "rcs", (char *)output, obj_path, NULL};
        run_cmd(cmd);
    } else if (library) {
        run_linker(obj_path, output, debug, &libs, true, false);
    } else {
        run_linker(obj_path, output, debug, &libs, false, parser.uses_libc);
    }
    return 0;
}

static int eval_program_in_process(const char *source, long source_len) {
    int result = -1;
    char *owned_source = NULL;
    char *root_dir = NULL;
    char *stdlib_dir = NULL;
    char *combined = NULL;
    StrMap visited;
    FileSpanVec spans;
    L2EvalContext ctx = {0};

    if (!source) {
        fprintf(stderr, "[error] l2_eval received null source\n");
        return -1;
    }
    if (source_len < 0) {
        fprintf(stderr, "[error] l2_eval received negative source length\n");
        return -1;
    }

    size_t src_len = (size_t)source_len;
    owned_source = (char *)xmalloc(src_len + 1);
    memcpy(owned_source, source, src_len);
    owned_source[src_len] = '\0';

    root_dir = l2_default_root_dir();
    stdlib_dir = path_join(root_dir, "stdlib");

    l2_eval_ctx_init(&ctx);
    VEC_PUSH(&ctx.include_dirs, str_dup("."));
    VEC_PUSH(&ctx.include_dirs, str_dup("./stdlib"));
    VEC_PUSH(&ctx.include_dirs, str_dup(root_dir));
    VEC_PUSH(&ctx.include_dirs, str_dup(stdlib_dir));

    strmap_init(&visited);
    VEC_INIT(&spans);
    int line_counter = 1;
    combined = expand_imports_from_source(owned_source, root_dir, &ctx.include_dirs, &visited, &spans, &line_counter);

    l2_eval_ctx_prepare_parser(&ctx);
    ctx.parser.file_spans = spans;
    ctx.parser.primary_path = str_dup("<eval>");
    ctx.compile_time_strings = true;
    char *program = str_printf("%s\nmain\n", combined);
    result = l2_eval_inline_with_ctx(&ctx, program, (long)strlen(program));
    free(program);

cleanup:
    if (owned_source) {
        free(owned_source);
    }
    free(combined);
    free(root_dir);
    free(stdlib_dir);
    if (ctx.parser.primary_path) {
        free(ctx.parser.primary_path);
    }
    return result;
}

/* ---------------------------------------------------------------------------
 * eval_program warm cache: parse stdlib once per process.
 *
 * Every eval_program call forks a child that, on the cold path, expands and
 * parses the whole program including stdlib.  When a program starts with
 * imports that all resolve inside the stdlib directory, the parent keeps a
 * context with exactly that stdlib prefix already parsed; each forked child
 * inherits it and only parses the user body.  The child's text is padded with
 * newlines so diagnostics keep the line numbers of the cold-path text.
 *
 * The cache is bypassed (cold path, unchanged behavior) when the host program
 * has embedded source, when any top-level import resolves outside stdlib or
 * appears after user code, or when the warm parse fails in a probe child.
 * ------------------------------------------------------------------------- */

typedef struct {
    char *key;           /* newline-joined resolved top-level import paths */
    L2EvalContext *ctx;  /* parsed stdlib prefix, or NULL if the warm parse failed */
    int prefix_lines;    /* lines of the expanded prefix in the cold-path text */
} L2EvalWarmEntry;

#define L2_EVAL_WARM_MAX 4
static L2EvalWarmEntry g_eval_warm[L2_EVAL_WARM_MAX];
static size_t g_eval_warm_len = 0;

/* Same import-directive test as the import expanders.  On success returns
 * true and sets the path range and the remainder after the path (leading
 * whitespace skipped). */
static bool l2_eval_line_import(const char *line, const char **path_start, const char **path_end, const char **remainder) {
    const char *trim = line;
    while (*trim && isspace((unsigned char)*trim)) {
        trim++;
    }
    if (!(str_starts_with(trim, "import") && (trim[6] == ' ' || trim[6] == '\t'))) {
        return false;
    }
    trim += 6;
    while (*trim && isspace((unsigned char)*trim)) {
        trim++;
    }
    const char *end = trim;
    if (*trim == '"') {
        /* A quoted path: up to the closing quote. */
        end = strchr(trim + 1, '"');
        if (!end) {
            return false;
        }
        end++;
    } else {
        while (*end && !isspace((unsigned char)*end) && *end != '#') {
            end++;
        }
    }
    if (end == trim) {
        return false;
    }
    const char *rest = end;
    while (*rest && isspace((unsigned char)*rest)) {
        rest++;
    }
    *path_start = trim;
    *path_end = end;
    *remainder = rest;
    return true;
}

static int l2_eval_count_newlines(const char *text) {
    int count = 0;
    for (const char *p = text; *p; p++) {
        if (*p == '\n') {
            count++;
        }
    }
    return count;
}

/* Split `source` into a stdlib-only import prefix and the user body.
 * Returns false when the program does not qualify for the warm cache. */
static bool l2_eval_split_stdlib_prefix(const char *source, char **out_prefix, char **out_body, char **out_key) {
    char *root_dir = l2_default_root_dir();
    char *stdlib_dir = path_join(root_dir, "stdlib");
    char stdlib_real[PATH_MAX];
    if (!realpath(stdlib_dir, stdlib_real)) {
        free(stdlib_dir);
        free(root_dir);
        return false;
    }
    char *stdlib_prefix = str_printf("%s/", stdlib_real);
    StrVec include_dirs;
    VEC_INIT(&include_dirs);
    VEC_PUSH(&include_dirs, str_dup(root_dir));
    VEC_PUSH(&include_dirs, str_dup(stdlib_dir));

    StrVec prefix_lines;
    StrVec keys;
    VEC_INIT(&prefix_lines);
    VEC_INIT(&keys);
    char *body = NULL;
    bool ok = true;

    const char *cursor = source;
    while (*cursor) {
        const char *line_end = strchr(cursor, '\n');
        size_t len = line_end ? (size_t)(line_end - cursor) : strlen(cursor);
        char *line = (char *)xmalloc(len + 1);
        memcpy(line, cursor, len);
        line[len] = '\0';
        const char *next = line_end ? line_end + 1 : cursor + len;

        const char *trim = line;
        while (*trim && isspace((unsigned char)*trim)) {
            trim++;
        }
        const char *path_start = NULL;
        const char *path_end = NULL;
        const char *remainder = NULL;
        if (*trim == '\0' || *trim == '#') {
            VEC_PUSH(&prefix_lines, line);
        } else if (l2_eval_line_import(line, &path_start, &path_end, &remainder)) {
            size_t path_pos = 0;
            char *import_path = import_read_path(path_start, (size_t)(path_end - path_start), &path_pos);
            char *resolved = import_path ? resolve_import(root_dir, import_path, &include_dirs) : NULL;
            free(import_path);
            /* Compare canonical paths so `../` cannot escape the stdlib
             * directory while still matching its textual prefix. */
            char resolved_real[PATH_MAX];
            if (!resolved || !realpath(resolved, resolved_real) ||
                !str_starts_with(resolved_real, stdlib_prefix)) {
                free(resolved);
                free(line);
                ok = false;
                break;
            }
            VEC_PUSH(&keys, resolved);
            size_t head_len = (size_t)(path_end - line);
            char *head = (char *)xmalloc(head_len + 1);
            memcpy(head, line, head_len);
            head[head_len] = '\0';
            VEC_PUSH(&prefix_lines, head);
            if (*remainder && *remainder != '#') {
                body = str_printf("%s\n%s", remainder, next);
                free(line);
                break;
            }
            free(line);
        } else {
            body = str_printf("%s\n%s", line, next);
            free(line);
            break;
        }
        if (!line_end) {
            break;
        }
        cursor = line_end + 1;
    }

    if (ok && keys.len == 0) {
        ok = false;
    }
    if (ok && body) {
        /* A later import would change the visited set mid-body; keep those
         * programs on the cold path. */
        const char *scan = body;
        while (*scan) {
            const char *line_end = strchr(scan, '\n');
            size_t len = line_end ? (size_t)(line_end - scan) : strlen(scan);
            char *line = (char *)xmalloc(len + 1);
            memcpy(line, scan, len);
            line[len] = '\0';
            const char *a = NULL, *b = NULL, *c = NULL;
            bool is_import = l2_eval_line_import(line, &a, &b, &c);
            free(line);
            if (is_import) {
                ok = false;
                break;
            }
            if (!line_end) {
                break;
            }
            scan = line_end + 1;
        }
    }

    if (ok) {
        *out_prefix = str_join_parts(prefix_lines.data, prefix_lines.len, NULL, "\n");
        *out_body = body ? body : str_dup("");
        *out_key = str_join_parts(keys.data, keys.len, NULL, "\n");
        body = NULL;
    }

    free(body);
    for (size_t i = 0; i < prefix_lines.len; i++) {
        free(prefix_lines.data[i]);
    }
    VEC_FREE(&prefix_lines);
    for (size_t i = 0; i < keys.len; i++) {
        free(keys.data[i]);
    }
    VEC_FREE(&keys);
    for (size_t i = 0; i < include_dirs.len; i++) {
        free(include_dirs.data[i]);
    }
    VEC_FREE(&include_dirs);
    free(stdlib_prefix);
    free(stdlib_dir);
    free(root_dir);
    return ok;
}

/* Expand text that contains no imports the way the cold path's second
 * expansion pass does, returning the text and its file spans. */
static char *l2_eval_expand_plain(L2EvalContext *ctx, const char *text, FileSpanVec *spans) {
    StrMap visited;
    strmap_init(&visited);
    VEC_INIT(spans);
    int line_counter = 1;
    char *out = expand_imports_from_source(text, ctx->root_dir, &ctx->include_dirs, &visited, spans, &line_counter);
    strmap_free(&visited);
    return out;
}

/* Build a context with the stdlib prefix parsed, mirroring the cold path's
 * setup.  May exit() on a parse error, so the parent only calls it after a
 * probe child has succeeded. */
static L2EvalContext *l2_eval_warm_build(const char *prefix_source, int *out_prefix_lines) {
    L2EvalContext *ctx = (L2EvalContext *)xmalloc(sizeof(L2EvalContext));
    memset(ctx, 0, sizeof(L2EvalContext));
    l2_eval_ctx_init(ctx);

    StrMap visited;
    strmap_init(&visited);
    FileSpanVec first_spans;
    VEC_INIT(&first_spans);
    int line_counter = 1;
    char *expanded = expand_imports_from_source(prefix_source, ctx->root_dir, &ctx->include_dirs, &visited, &first_spans, &line_counter);
    strmap_free(&visited);

    FileSpanVec spans;
    char *text = l2_eval_expand_plain(ctx, expanded, &spans);
    l2_eval_ctx_prepare_parser(ctx);
    l2_eval_seed_embedded_program(ctx);
    ctx->parser.file_spans = spans;
    ctx->parser.primary_path = str_dup("<eval>");
    parse_tokens(&ctx->parser, text);

    *out_prefix_lines = l2_eval_count_newlines(text);
    for (size_t i = 0; i < first_spans.len; i++) {
        free(first_spans.data[i].path);
    }
    VEC_FREE(&first_spans);
    free(expanded);
    free(text);
    return ctx;
}

/* Find or create the warm entry for `key`.  Returns NULL when the cache is
 * full; an entry whose ctx is NULL means "use the cold path". */
static L2EvalWarmEntry *l2_eval_warm_get(const char *key, const char *prefix_source) {
    for (size_t i = 0; i < g_eval_warm_len; i++) {
        if (str_equals(g_eval_warm[i].key, key)) {
            return &g_eval_warm[i];
        }
    }
    if (g_eval_warm_len >= L2_EVAL_WARM_MAX) {
        return NULL;
    }
    L2EvalWarmEntry *entry = &g_eval_warm[g_eval_warm_len++];
    entry->key = str_dup(key);
    entry->ctx = NULL;
    entry->prefix_lines = 0;

    /* Probe: a parse error exits the process, so prove the warm parse
     * succeeds in a throwaway child before running it in this process. */
    fflush(stdout);
    fflush(stderr);
    pid_t probe = fork();
    if (probe < 0) {
        return entry;
    }
    if (probe == 0) {
        int devnull = open("/dev/null", O_WRONLY);
        if (devnull >= 0) {
            dup2(devnull, STDOUT_FILENO);
            dup2(devnull, STDERR_FILENO);
            close(devnull);
        }
        int lines = 0;
        (void)l2_eval_warm_build(prefix_source, &lines);
        _exit(0);
    }
    int status = 0;
    pid_t waited;
    do {
        waited = waitpid(probe, &status, 0);
    } while (waited < 0 && errno == EINTR);
    if (waited == probe && WIFEXITED(status) && WEXITSTATUS(status) == 0) {
        entry->ctx = l2_eval_warm_build(prefix_source, &entry->prefix_lines);
    }
    return entry;
}

/* Child side: continue the inherited warm parse with only the user body,
 * then run the top-level forms exactly as l2_eval_inline_with_ctx does. */
static int l2_eval_run_warm(L2EvalWarmEntry *entry, const char *body) {
    L2EvalContext *ctx = entry->ctx;
    FileSpanVec body_spans;
    char *body_text = l2_eval_expand_plain(ctx, body, &body_spans);
    for (size_t i = 0; i < body_spans.len; i++) {
        free(body_spans.data[i].path);
    }
    VEC_FREE(&body_spans);

    size_t pad = (size_t)entry->prefix_lines;
    size_t body_len = strlen(body_text);
    const char *tail = "\nmain\n";
    size_t tail_len = strlen(tail);
    char *program = (char *)xmalloc(pad + body_len + tail_len + 1);
    memset(program, '\n', pad);
    memcpy(program + pad, body_text, body_len);
    memcpy(program + pad + body_len, tail, tail_len + 1);
    free(body_text);

    FileSpanVec spans;
    char *text = l2_eval_expand_plain(ctx, program, &spans);
    free(program);
    ctx->parser.file_spans = spans;
    ctx->vm.exit_requested = false;
    parse_tokens_continue(&ctx->parser, text);
    ctx->vm.exit_requested = false;
    free(text);

    for (size_t i = 0; i < ctx->parser.module.forms.len; i++) {
        Form form = ctx->parser.module.forms.data[i];
        if (form.kind != FORM_DEF) {
            continue;
        }
        Definition *def = (Definition *)form.ptr;
        if (def && str_equals(def->name, "<top>")) {
            ct_execute_nodes(&ctx->vm, &def->body);
            if (ctx->vm.exit_requested) {
                break;      /* `exit` ended the program */
            }
        }
    }
    int result = 0;
    if (ctx->vm.stack.len > 0) {
        result = (int)ct_value_to_int(ct_stack_peek(&ctx->vm.stack));
    }
    return result;
}

int eval_program(const char *source, long source_len) {
    if (!source || source_len < 0) {
        return eval_program_in_process(source, source_len);
    }

    L2EvalWarmEntry *warm = NULL;
    char *warm_body = NULL;
    size_t embed_len = 0;
    if (getenv("L2_EVAL_NO_WARM") == NULL &&
        (!l2_eval_get_embedded_source(&embed_len) || embed_len == 0)) {
        char *owned = (char *)xmalloc((size_t)source_len + 1);
        memcpy(owned, source, (size_t)source_len);
        owned[source_len] = '\0';
        char *prefix = NULL;
        char *key = NULL;
        if (l2_eval_split_stdlib_prefix(owned, &prefix, &warm_body, &key)) {
            warm = l2_eval_warm_get(key, prefix);
            if (!warm || !warm->ctx) {
                warm = NULL;
            }
            free(prefix);
            free(key);
        }
        free(owned);
    }

    int result_pipe[2];
    if (pipe(result_pipe) != 0) {
        fprintf(stderr, "[error] eval_program pipe failed: %s\n", strerror(errno));
        free(warm_body);
        return -1;
    }
    fflush(stdout);
    fflush(stderr);

    pid_t child_pid = fork();
    if (child_pid < 0) {
        int saved_errno = errno;
        close(result_pipe[0]);
        close(result_pipe[1]);
        fprintf(stderr, "[error] eval_program fork failed: %s\n", strerror(saved_errno));
        free(warm_body);
        return -1;
    }
    if (child_pid == 0) {
        close(result_pipe[0]);
        int result = warm ? l2_eval_run_warm(warm, warm_body)
                          : eval_program_in_process(source, source_len);
        fflush(stdout);
        fflush(stderr);
        ssize_t written;
        do {
            written = write(result_pipe[1], &result, sizeof(result));
        } while (written < 0 && errno == EINTR);
        close(result_pipe[1]);
        _exit(written == (ssize_t)sizeof(result) ? 0 : 1);
    }

    free(warm_body);
    close(result_pipe[1]);
    int result = -1;
    size_t received = 0;
    while (received < sizeof(result)) {
        ssize_t count = read(result_pipe[0], (char *)&result + received, sizeof(result) - received);
        if (count < 0 && errno == EINTR) {
            continue;
        }
        if (count <= 0) {
            break;
        }
        received += (size_t)count;
    }
    close(result_pipe[0]);

    int wait_status = 0;
    pid_t waited;
    do {
        waited = waitpid(child_pid, &wait_status, 0);
    } while (waited < 0 && errno == EINTR);
    if (waited != child_pid || !WIFEXITED(wait_status) || WEXITSTATUS(wait_status) != 0 || received != sizeof(result)) {
        return -1;
    }
    return result;
}

static int l2_eval_inline_run(L2EvalContext *ctx, const char *source, long source_len) {
    char *owned_source = NULL;
    char *work_dir = NULL;
    char *source_path = NULL;
    char *root_dir = NULL;
    char *stdlib_dir = NULL;
    char *combined = NULL;
    int result = -1;

    if (!source) {
        fprintf(stderr, "[error] l2_eval_inline received null source\n");
        return -1;
    }
    if (source_len < 0) {
        fprintf(stderr, "[error] l2_eval_inline received negative source length\n");
        return -1;
    }

    size_t src_len = (size_t)source_len;
    owned_source = (char *)xmalloc(src_len + 1);
    memcpy(owned_source, source, src_len);
    owned_source[src_len] = '\0';

    root_dir = l2_default_root_dir();
    stdlib_dir = path_join(root_dir, "stdlib");
    (void)stdlib_dir;

    StrMap visited;
    strmap_init(&visited);
    FileSpanVec spans;
    VEC_INIT(&spans);
    int line_counter = 1;
    combined = expand_imports_from_source(owned_source, root_dir, &ctx->include_dirs, &visited, &spans, &line_counter);

    l2_eval_ctx_prepare_parser(ctx);
    l2_eval_seed_embedded_program(ctx);
    ctx->parser.file_spans = spans;
    ctx->parser.primary_path = str_dup(g_l2_eval_path ? g_l2_eval_path : "<eval>");
    l2_eval_preload_eval_dependencies(ctx, combined);
    bool saved_parse_mode = ctx->vm.runtime_mode;
    ctx->vm.runtime_mode = false;      /* macros and immediate words */
    ctx->vm.exit_requested = false;
    /* In program mode compile-time output is the compiler's, not the
     * program's: it goes to stderr. */
    int saved_stdout = -1;
    if (g_l2_program_mode) {
        fflush(stdout);
        saved_stdout = dup(STDOUT_FILENO);
        dup2(STDERR_FILENO, STDOUT_FILENO);
    }
    parse_tokens(&ctx->parser, combined);
    if (saved_stdout >= 0) {
        fflush(stdout);
        dup2(saved_stdout, STDOUT_FILENO);
        close(saved_stdout);
    }
    ctx->vm.runtime_mode = saved_parse_mode;
    ctx->vm.exit_requested = false;
    /* ... and the program starts with its data as declared, not as
     * compile-time code left it. */
    if (g_l2_program_mode) ct_data_reset();

    for (size_t i = 0; i < ctx->parser.module.forms.len; i++) {
        Form form = ctx->parser.module.forms.data[i];
        if (form.kind != FORM_DEF) {
            continue;
        }
        Definition *def = (Definition *)form.ptr;
        if (def && str_equals(def->name, "<top>")) {
            bool saved_mode = ctx->vm.runtime_mode;
            ctx->vm.runtime_mode = !ctx->compile_time_strings;
            ct_execute_nodes(&ctx->vm, &def->body);
            ctx->vm.runtime_mode = saved_mode;
            if (ctx->vm.exit_requested) {
                break;      /* `exit` ended the program */
            }
        }
    }
    result = 0;
    if (ctx->vm.stack.len > 0) {
        result = (int)ct_value_to_int(ct_stack_peek(&ctx->vm.stack));
    }

cleanup:
    free(owned_source);
    free(combined);
    free(root_dir);
    free(stdlib_dir);
    return result;
}

/* Whether the last eval run stopped on an error; see l2_eval_last_failed. */
static bool g_l2_eval_failed = false;
/* Run eval'd source under an exit guard: an error in it (an unknown word,
 * a stack underflow, ...) is reported and ends this eval only, leaving the
 * context's stacks empty and returning -1, instead of ending the process.
 * Definitions the source made before the error stay in the context. */
static int l2_eval_inline_with_ctx(L2EvalContext *ctx, const char *source, long source_len) {
    jmp_buf guard;
    jmp_buf *outer_guard = g_l2_exit_guard;
    volatile int result = -1;
    g_l2_eval_depth++;
    if (setjmp(guard) == 0) {
        g_l2_exit_guard = &guard;
        result = l2_eval_inline_run(ctx, source, source_len);
        g_l2_eval_failed = false;
    } else {
        ctx->vm.stack.len = 0;
        ctx->vm.rstack.len = 0;
        ctx->vm.call_stack.len = 0;
        g_l2_eval_failed = true;
        result = -1;
    }
    g_l2_exit_guard = outer_guard;
    g_l2_eval_depth--;
    return result;
}

/* `addr len eval` / `addr len stack_top eval_env` called by a running
 * program (eval'd code): the eval runs in the context of its nesting depth,
 * on the VM's stack, as the r12 entry points would on the program's: eval
 * adds its results, eval_env gives the code the whole stack and leaves its
 * results (the stack as it was when it fails). */
static bool l2_vm_stack_eval(CompileTimeVM *vm, const char *name) {
    bool env = strcmp(name, "eval_env") == 0;
    bool file = strcmp(name, "eval_file") == 0;
    if (!env && !file && strcmp(name, "eval") != 0) return false;
    if (env) ct_pop_int(vm);                 /* stack_top: the VM's stack is used instead */
    int64_t len = ct_pop_int(vm);
    int64_t addr = ct_pop_int(vm);
    if (len < 0 || (!addr && len)) {
        fprintf(stderr, "[error] %s received an invalid source\n", name);
        g_l2_eval_failed = true;
        return true;
    }
    char *source = ct_strndup((const char *)(intptr_t)addr, (size_t)len);
    char *path = NULL;
    if (file) {
        path = source;
        source = l2_read_eval_file(path, &len);
        if (!source) {
            free(path);
            g_l2_eval_failed = true;
            return true;
        }
    }
    L2EvalContext *ctx = env ? l2_eval_ctx_pick(&g_eval_env_ctx, g_nested_env_ctx)
                             : l2_eval_ctx_pick(&g_eval_ctx, g_nested_eval_ctx);
    l2_eval_ctx_init(ctx);
    ctx->vm.stack.len = 0;
    ctx->vm.rstack.len = 0;
    if (env) {
        for (size_t i = 0; i < vm->stack.len; i++) ct_stack_push(&ctx->vm.stack, vm->stack.data[i]);
    }
    const char *saved_path = g_l2_eval_path;
    if (path) g_l2_eval_path = path;
    l2_eval_inline_with_ctx(ctx, source, (long)len);
    g_l2_eval_path = saved_path;
    free(source);
    free(path);
    if (g_l2_eval_failed) return true;
    if (env) vm->stack.len = 0;
    for (size_t i = 0; i < ctx->vm.stack.len; i++) ct_stack_push(&vm->stack, ctx->vm.stack.data[i]);
    return true;
}

/* 1 when the last eval, eval_env or eval_scalar call stopped on an error
 * (its message is on stderr), else 0.  A failed eval_env leaves the data
 * stack as it was before the call, minus eval_env's own arguments. */
int l2_eval_last_failed(void) {
    return g_l2_eval_failed ? 1 : 0;
}

static bool ct_value_to_runtime_cells(const CtValue *value, uint64_t cells[2], size_t *cell_count) {
    if (!value || !cells || !cell_count) {
        return false;
    }
    switch (value->kind) {
        case CT_INT:
            cells[0] = (uint64_t)value->as.i64;
            *cell_count = 1;
            return true;
        case CT_STR: {
            const char *str = value->as.str ? value->as.str : "";
            cells[0] = (uint64_t)(uintptr_t)str;
            cells[1] = (uint64_t)strlen(str);
            *cell_count = 2;
            return true;
        }
        case CT_TOKEN: {
            const char *str = value->as.token.lexeme ? value->as.token.lexeme : "";
            cells[0] = (uint64_t)(uintptr_t)str;
            cells[1] = (uint64_t)strlen(str);
            *cell_count = 2;
            return true;
        }
        case CT_NIL:
            cells[0] = 0;
            *cell_count = 1;
            return true;
        default:
            return false;
    }
}

uintptr_t l2_eval_env_compute(const char *source, long source_len, long stack_top_addr) {
    /* If eval_env's normal source argument is unavailable, retry against the
     * embedded host program instead of returning an invalid stack pointer. */
    if (!source) {
        size_t embed_len = 0;
        const unsigned char *embed_source = l2_eval_get_embedded_source(&embed_len);
        if (embed_source && embed_len > 0) {
            source = (const char *)embed_source;
            source_len = (long)embed_len;
        } else {
            fprintf(stderr, "[error] eval_env received null source\n");
            return (uintptr_t)stack_top_addr + (uintptr_t)(2 * 8);
        }
    }
    if (source_len <= 0) {
        size_t embed_len = 0;
        const unsigned char *embed_source = l2_eval_get_embedded_source(&embed_len);
        if (source_len == 0 && embed_source && embed_len > 0) {
            source = (const char *)embed_source;
            source_len = (long)embed_len;
        } else if (source_len < 0) {
            fprintf(stderr, "[error] eval_env received negative source length\n");
            return (uintptr_t)stack_top_addr + (uintptr_t)(2 * 8);
        }
    }

    L2EvalContext *env_ctx = l2_eval_ctx_pick(&g_eval_env_ctx, g_nested_env_ctx);
    l2_eval_ctx_init(env_ctx);
    env_ctx->vm.stack.len = 0;
    env_ctx->vm.rstack.len = 0;

    uintptr_t context_sp = (uintptr_t)stack_top_addr + (uintptr_t)(2 * 8);
    uintptr_t dstack_top_addr = l2_eval_stack_top_addr();
    if (context_sp > dstack_top_addr) {
        fprintf(stderr, "[error] eval_env stack pointer is above dstack_top\n");
        return context_sp;
    }
    uintptr_t depth_bytes = dstack_top_addr - context_sp;
    if ((depth_bytes & 7) != 0) {
        fprintf(stderr, "[error] eval_env stack pointer is misaligned\n");
        return context_sp;
    }
    size_t depth = (size_t)(depth_bytes / 8);
    for (size_t idx = depth; idx-- > 0;) {
        uint64_t cell = *(uint64_t *)(context_sp + (uintptr_t)(idx * 8));
        ct_stack_push(&env_ctx->vm.stack, ct_make_int((int64_t)cell));
    }

    int rc = l2_eval_inline_with_ctx(env_ctx, source, source_len);
    // rc is the top stack value, not a status code; negative results are valid.
    (void)rc;
    if (g_l2_eval_failed) {
        return context_sp;
    }

    for (size_t i = 0; i < env_ctx->vm.stack.len; i++) {
        uint64_t cells[2];
        size_t cell_count = 0;
        if (!ct_value_to_runtime_cells(&env_ctx->vm.stack.data[i], cells, &cell_count)) {
            fprintf(stderr, "[error] eval_env cannot export compile-time value kind %d\n", env_ctx->vm.stack.data[i].kind);
            return context_sp;
        }
    }

    uintptr_t new_sp = dstack_top_addr;
    for (size_t i = 0; i < env_ctx->vm.stack.len; i++) {
        uint64_t cells[2];
        size_t cell_count = 0;
        if (!ct_value_to_runtime_cells(&env_ctx->vm.stack.data[i], cells, &cell_count)) {
            fprintf(stderr, "[error] eval_env cannot export compile-time value kind %d\n", env_ctx->vm.stack.data[i].kind);
            return context_sp;
        }
        for (size_t c = 0; c < cell_count; c++) {
            new_sp -= 8;
            *(uint64_t *)new_sp = cells[c];
        }
    }
    return new_sp;
}

#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
__attribute__((naked))
void eval_env(const char *source, long source_len, long stack_top_addr) {
    __asm__ volatile(
        "sub $8, %rsp\n"
        "call l2_eval_env_compute\n"
        "add $8, %rsp\n"
        "mov %rax, %r12\n"
        "ret\n"
    );
}
#else
void eval_env(const char *source, long source_len, long stack_top_addr) {
    (void)source;
    (void)source_len;
    (void)stack_top_addr;
    fprintf(stderr, "[error] eval_env is only supported on x86_64 with GCC/Clang\n");
}
#endif

uintptr_t l2_eval_compute(const char *source, long source_len, long stack_top_addr) {
    if (!source) {
        fprintf(stderr, "[error] eval received null source\n");
        return (uintptr_t)stack_top_addr;
    }
    if (source_len < 0) {
        fprintf(stderr, "[error] eval received negative source length\n");
        return (uintptr_t)stack_top_addr;
    }

    L2EvalContext *eval_ctx = l2_eval_ctx_pick(&g_eval_ctx, g_nested_eval_ctx);
    l2_eval_ctx_init(eval_ctx);
    eval_ctx->vm.stack.len = 0;
    eval_ctx->vm.rstack.len = 0;

    int rc = l2_eval_inline_with_ctx(eval_ctx, source, source_len);
    // A negative result can equal the error sentinel; an empty CT stack
    // distinguishes setup failure from a valid negative result.
    if (g_l2_eval_failed || (rc < 0 && eval_ctx->vm.stack.len == 0)) {
        return (uintptr_t)stack_top_addr;
    }

    uintptr_t new_sp = (uintptr_t)stack_top_addr;
    if (new_sp == 0) {
        new_sp = l2_eval_stack_top_addr();
    }
    for (size_t i = 0; i < eval_ctx->vm.stack.len; i++) {
        uint64_t cells[2];
        size_t cell_count = 0;
        if (!ct_value_to_runtime_cells(&eval_ctx->vm.stack.data[i], cells, &cell_count)) {
            fprintf(stderr, "[error] eval cannot export compile-time value kind %d\n", eval_ctx->vm.stack.data[i].kind);
            return (uintptr_t)stack_top_addr;
        }
        for (size_t c = 0; c < cell_count; c++) {
            new_sp -= 8;
            *(uint64_t *)new_sp = cells[c];
        }
    }
    return new_sp;
}

#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
__attribute__((naked))
void eval(const char *source, long source_len) {
    __asm__ volatile(
        "mov %r12, %rdx\n"
        "sub $8, %rsp\n"
        "call l2_eval_compute\n"
        "add $8, %rsp\n"
        "mov %rax, %r12\n"
        "ret\n"
    );
}
#else
void eval(const char *source, long source_len) {
    (void)source; (void)source_len;
    fprintf(stderr, "[error] eval (stack-returning) is only supported on x86_64 with GCC/Clang\n");
}
#endif

/* The file at path read into memory (caller frees), or NULL with an error. */
static char *l2_read_eval_file(const char *path, long *out_len) {
    FILE *f = fopen(path, "rb");
    if (!f) {
        fprintf(stderr, "[error] eval_file: cannot read %s: %s\n", path, strerror(errno));
        return NULL;
    }
    fseek(f, 0, SEEK_END);
    long n = ftell(f);
    fseek(f, 0, SEEK_SET);
    char *buf = (char *)xmalloc((size_t)(n > 0 ? n : 0) + 1);
    size_t got = fread(buf, 1, (size_t)(n > 0 ? n : 0), f);
    fclose(f);
    buf[got] = '\0';
    *out_len = (long)got;
    return buf;
}

uintptr_t l2_eval_file_compute(const char *path, long path_len, long stack_top_addr) {
    if (!path || path_len < 0) {
        fprintf(stderr, "[error] eval_file received an invalid path\n");
        g_l2_eval_failed = true;
        return (uintptr_t)stack_top_addr;
    }
    char *name = ct_strndup(path, (size_t)path_len);
    long len = 0;
    char *source = l2_read_eval_file(name, &len);
    if (!source) {
        free(name);
        g_l2_eval_failed = true;
        return (uintptr_t)stack_top_addr;
    }
    const char *saved = g_l2_eval_path;
    g_l2_eval_path = name;
    uintptr_t sp = l2_eval_compute(source, len, stack_top_addr);
    g_l2_eval_path = saved;
    free(source);
    free(name);
    return sp;
}

#if defined(__x86_64__) && (defined(__GNUC__) || defined(__clang__))
__attribute__((naked))
void eval_file(const char *path, long path_len) {
    __asm__ volatile(
        "mov %r12, %rdx\n"
        "sub $8, %rsp\n"
        "call l2_eval_file_compute\n"
        "add $8, %rsp\n"
        "mov %rax, %r12\n"
        "ret\n"
    );
}
#else
void eval_file(const char *path, long path_len) {
    (void)path; (void)path_len;
    fprintf(stderr, "[error] eval_file (stack-returning) is only supported on x86_64 with GCC/Clang\n");
}
#endif

/* Program mode on (1) or off (0): from now on eval runs code as a compiled
 * program: compile-time output goes to stderr, and the program's data and
 * bss start as declared (compile-time code's changes undone). */
void l2_eval_program_mode(long on) {
    g_l2_program_mode = on != 0;
}

int eval_scalar(const char *source, long source_len) {
    if (!source) {
        return -1;
    }
    uintptr_t sp = l2_eval_compute(source, source_len, 0);
    if (sp == 0) {
        return -1;
    }
    if (sp >= l2_eval_stack_top_addr()) {
        return 0;
    }
    int64_t result = *(int64_t *)sp;
    return (int)result;
}

l2_eval_status_t l2_eval_ex(const char *source, long source_len, int64_t *out_result) {
    if (!source || source_len < 0 || !out_result) {
        return L2_EVAL_STATUS_ERROR;
    }

    L2EvalContext *eval_ctx = l2_eval_ctx_pick(&g_eval_ctx, g_nested_eval_ctx);
    l2_eval_ctx_init(eval_ctx);
    eval_ctx->vm.stack.len = 0;
    eval_ctx->vm.rstack.len = 0;

    int result = l2_eval_inline_with_ctx(eval_ctx, source, source_len);
    if (g_l2_eval_failed || (result < 0 && eval_ctx->vm.stack.len == 0)) {
        return L2_EVAL_STATUS_ERROR;
    }
    if (eval_ctx->vm.stack.len == 0) {
        *out_result = 0;
        return L2_EVAL_STATUS_OK;
    }

    CtValue top = ct_stack_peek(&eval_ctx->vm.stack);
    if (top.kind != CT_INT) {
        return L2_EVAL_STATUS_ERROR;
    }
    *out_result = top.as.i64;
    return L2_EVAL_STATUS_OK;
}

int eval_cstr(const char *source) {
    if (!source) {
        return -1;
    }
    return eval_scalar(source, (long)strlen(source));
}

int eval_program_cstr(const char *source) {
    if (!source) {
        return -1;
    }
    return eval_program(source, (long)strlen(source));
}

// Legacy aliases for backward compatibility
int l2_eval(const char *source, long source_len) {
    return eval_scalar(source, source_len);
}

int l2_eval_cstr(const char *source) {
    return eval_cstr(source);
}

int l2_eval_program(const char *source, long source_len) {
    return eval_program(source, source_len);
}

int l2_eval_inline(const char *source, long source_len) {
    return eval_scalar(source, source_len);
}

int l2_eval_inline_cstr(const char *source) {
    return eval_cstr(source);
}

// l2_compile / l2_release implementation. The SysV trampoline and source share
// an executable mapping, with the source after the reserved trampoline slot.

#if defined(__x86_64__)

typedef struct l2_compiled_entry {
    void *page;
    size_t size;
    struct l2_compiled_entry *next;
} l2_compiled_entry_t;

static l2_compiled_entry_t *g_l2_compiled_head = NULL;

#define L2_COMPILE_TRAMPOLINE_SLOT 64

// Compile snippets to native code with Keystone when they use supported
// r12-based operations; all other snippets use the eval trampoline.

static L2EvalContext g_l2_ct_jit_ctx;
static bool g_l2_ct_jit_ctx_ready = false;
static long g_l2_ct_jit_seq = 0;

// Convert NASM size prefixes and strip comments for Keystone's Intel syntax.
// Returns a new string and frees the input.
static char *l2_ct_asm_intelize(char *asm_text) {
    if (!asm_text) return NULL;
    size_t in_len = strlen(asm_text);
    size_t cap = in_len * 2 + 64;
    char *out = (char *)xmalloc(cap);
    size_t o = 0;
    static const char *sizes[] = { "qword", "dword", "word", "byte", "tword", NULL };
    for (size_t i = 0; i < in_len;) {
        char c = asm_text[i];
        // Skip ';' comments up to end of line.
        if (c == ';') {
            while (i < in_len && asm_text[i] != '\n') i++;
            continue;
        }
        bool matched = false;
        for (int s = 0; sizes[s]; s++) {
            size_t slen = strlen(sizes[s]);
            if (i + slen + 1 > in_len) continue;
            if (memcmp(asm_text + i, sizes[s], slen) != 0) continue;
            if (i > 0) {
                char prev = asm_text[i - 1];
                if (prev != ' ' && prev != '\t' && prev != '\n') continue;
            }
            size_t j = i + slen;
            if (j >= in_len || asm_text[j] != ' ') continue;
            size_t k = j + 1;
            while (k < in_len && asm_text[k] == ' ') k++;
            if (k >= in_len || asm_text[k] != '[') continue;
            memcpy(out + o, sizes[s], slen); o += slen;
            memcpy(out + o, " ptr", 4); o += 4;
            i = j;
            matched = true;
            break;
        }
        if (!matched) {
            out[o++] = asm_text[i++];
        }
        if (o + 8 >= cap) {
            cap = cap * 2;
            out = (char *)realloc(out, cap);
        }
    }
    out[o] = '\0';
    free(asm_text);
    return out;
}

static void l2_ct_jit_ctx_init_once(void) {
    if (g_l2_ct_jit_ctx_ready) {
        return;
    }
    l2_eval_ctx_init(&g_l2_ct_jit_ctx);
    l2_eval_seed_embedded_program(&g_l2_ct_jit_ctx);

    // Prime the context with stdlib :asm words, loading stdlib.sl from disk
    // when this library was built without embedded source.
    char *primer = str_dup("import stdlib/stdlib.sl\n");
    StrMap visited;
    strmap_init(&visited);
    FileSpanVec spans;
    VEC_INIT(&spans);
    int line_counter = 1;
    char *expanded = expand_imports_from_source(primer,
                                                 g_l2_ct_jit_ctx.root_dir,
                                                 &g_l2_ct_jit_ctx.include_dirs,
                                                 &visited, &spans, &line_counter);
    if (expanded && *expanded) {
        parse_tokens(&g_l2_ct_jit_ctx.parser, expanded);
    }
    for (size_t i = 0; i < spans.len; i++) free(spans.data[i].path);
    VEC_FREE(&spans);
    strmap_free(&visited);
    free(expanded);
    free(primer);

    g_l2_ct_jit_ctx_ready = true;
}

// Bare JIT pages initialize only r12, so reject runtime symbols, syscalls,
// externs, and r13 references that require the normal runtime environment.
static bool l2_ct_asm_is_jit_safe(const char *asm_text) {
    if (!asm_text) return false;
    /* `[rel X]` is resolved before this check (ct_asm_resolve_symbols);
     * l2_invoke_trampoline gives r13 a return stack. */
    static const char *banned[] = {
        "[rel ",
        "extern ",
        "section ",
        "[abs ",
        NULL,
    };
    for (int i = 0; banned[i]; i++) {
        if (strstr(asm_text, banned[i])) {
            return false;
        }
    }
    return true;
}

// Render a flat snippet with its entry point first, followed by JIT-safe
// stdlib :asm definitions needed to resolve calls.
static char *l2_ct_render_snippet_asm(const char *source, long source_len) {
    l2_ct_jit_ctx_init_once();
    L2EvalContext *ctx = &g_l2_ct_jit_ctx;

    long uid = ++g_l2_ct_jit_seq;
    char snippet_name[64];
    snprintf(snippet_name, sizeof(snippet_name), "__l2_ct_snip_%ld", uid);

    char *wrapped = str_printf("word %s\n%.*s\nend\n",
                                snippet_name, (int)source_len, source);
    if (!wrapped) return NULL;

    size_t forms_before = ctx->parser.module.forms.len;
    // parse_tokens reuses its token vector, so discard the primer tokens.
    for (size_t i = 0; i < ctx->parser.tokens.len; i++) {
        free(ctx->parser.tokens.data[i].lexeme);
    }
    ctx->parser.tokens.len = 0;
    parse_tokens(&ctx->parser, wrapped);
    free(wrapped);

    Definition *snippet_def = NULL;
    for (size_t i = ctx->parser.module.forms.len; i > forms_before; i--) {
        Form form = ctx->parser.module.forms.data[i - 1];
        if (form.kind == FORM_DEF) {
            Definition *d = (Definition *)form.ptr;
            if (d && str_equals(d->name, snippet_name)) {
                snippet_def = d;
                break;
            }
        }
    }
    if (!snippet_def) return NULL;

    Emission emission;
    emission_init(&emission);
    EmitContext ectx;
    ectx.emission = &emission;
    ectx.dictionary = &ctx->dict;
    strmap_init(&ectx.string_labels);
    strmap_init(&ectx.externs);
    strmap_init(&ectx.label_cache);
    ectx.unique_id = 0;
    ectx.debug = false;

    // Keep the entry point at the start of the assembled blob.
    VEC_PUSH(&emission.text, str_dup("l2_ct_entry:"));
    FunctionEmitter builder;
    emitter_init(&builder, &emission.text, false);
    StrVec inline_stack;
    VEC_INIT(&inline_stack);
    emit_ops(&ectx, &builder, &snippet_def->body, &inline_stack);
    emit_line(&builder, "    ret");
    VEC_FREE(&inline_stack);

    // Use the dictionary to avoid duplicate forms; unsafe bodies are skipped
    // and cause JIT fallback if referenced.
    StrMap *dwords = &ctx->dict.words;
    for (size_t i = 0; i < dwords->cap; i++) {
        if (!dwords->keys || !dwords->keys[i]) continue;
        Word *word = (Word *)dwords->values[i];
        if (!word || !word->asm_def) continue;
        AsmDefinition *def = word->asm_def;
        if (def->compile_only || !def->body) continue;
        if (!l2_ct_asm_is_jit_safe(def->body)) continue;
        emit_asm_definition(&ectx, def);
    }

    // Keystone consumes flat instruction text, not section directives.
    char *asm_text = str_join_parts(emission.text.data, emission.text.len, NULL, "\n");

    for (size_t i = 0; i < emission.text.len; i++) free(emission.text.data[i]);
    for (size_t i = 0; i < emission.data.len; i++) free(emission.data.data[i]);
    for (size_t i = 0; i < emission.bss.len; i++) free(emission.bss.data[i]);
    VEC_FREE(&emission.text);
    VEC_FREE(&emission.data);
    VEC_FREE(&emission.bss);
    strmap_free(&ectx.string_labels);
    strmap_free(&ectx.externs);
    strmap_free(&ectx.label_cache);

    return asm_text;
}

// Return an executable page on success, or -1 so the caller can use the
// eval trampoline.
static int l2_compile_try_jit(const char *source, long source_len,
                               void **out_page, size_t *out_size) {
    if (!source || source_len < 0) return -1;
    if (!out_page || !out_size) return -1;

    char *asm_text = l2_ct_render_snippet_asm(source, source_len);
    if (!asm_text) return -1;

    if (!l2_ct_asm_is_jit_safe(asm_text)) {
        free(asm_text);
        return -1;
    }

    // Keystone uses Intel syntax and rejects NASM size qualifiers/comments.
    asm_text = l2_ct_asm_intelize(asm_text);
    if (!asm_text) return -1;

    uint8_t *bytes = NULL;
    size_t len = 0;
    int rc = l2_ks_assemble(asm_text, &bytes, &len);
    free(asm_text);
    if (rc != 0 || !bytes || len == 0) {
        free(bytes);
        return -1;
    }

    long page_size = sysconf(_SC_PAGESIZE);
    if (page_size <= 0) page_size = 4096;
    size_t alloc = ((len + (size_t)page_size - 1) / (size_t)page_size) * (size_t)page_size;

    void *page = mmap(NULL, alloc, PROT_READ | PROT_WRITE,
                      MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (page == MAP_FAILED) {
        free(bytes);
        return -1;
    }
    memcpy(page, bytes, len);
    free(bytes);
    if (mprotect(page, alloc, PROT_READ | PROT_EXEC) != 0) {
        munmap(page, alloc);
        return -1;
    }
    __builtin___clear_cache((char *)page, (char *)page + len);

    *out_page = page;
    *out_size = alloc;
    return 0;
}

// Per-word JIT cache; entries live as long as the primed CT context.
typedef struct AsmJitCacheEntry {
    char *word_name;
    void *entry_pt;
    size_t page_size;
    struct AsmJitCacheEntry *next;
} AsmJitCacheEntry;

static AsmJitCacheEntry *g_asm_jit_word_cache = NULL;

static void *asm_jit_cache_lookup(const char *name) {
    if (!name) return NULL;
    for (AsmJitCacheEntry *e = g_asm_jit_word_cache; e; e = e->next) {
        if (strcmp(e->word_name, name) == 0) return e->entry_pt;
    }
    return NULL;
}

static void asm_jit_cache_insert(const char *name, void *entry_pt, size_t page_size) {
    AsmJitCacheEntry *e = (AsmJitCacheEntry *)xmalloc(sizeof(*e));
    e->word_name = str_dup(name);
    e->entry_pt = entry_pt;
    e->page_size = page_size;
    e->next = g_asm_jit_word_cache;
    g_asm_jit_word_cache = e;
}

// JIT a CT :asm call when safe; otherwise preserve its normal handling.
/* ---- Memory for asm words run by the compile-time VM ------------------
 *
 * A compiled program's asm words use the runtime's buffers and the data its
 * definitions declared (`[rel persistent]`, a `global`'s label, ...).  When
 * the VM runs such a word, those symbols get memory of their own, created on
 * first use and kept for the life of the process. */

static StrMap g_ct_symbols;
static bool g_ct_symbols_ready = false;
static StrMap g_ct_interned;
static bool g_ct_interned_ready = false;

/* A string's bytes at a fixed address (NUL-terminated), the same address
 * for the same text. */
static char *ct_intern_string(const char *text) {
    if (!g_ct_interned_ready) {
        strmap_init(&g_ct_interned);
        g_ct_interned_ready = true;
    }
    char *found = (char *)strmap_get(&g_ct_interned, text);
    if (found) {
        return found;
    }
    char *copy = str_dup(text);
    strmap_set(&g_ct_interned, text, copy);
    return copy;
}

/* The host program's argument cells, when it exports them. */
extern uint64_t sys_argc __attribute__((weak));
extern uint64_t sys_argv __attribute__((weak));

static int64_t ct_data_int(const char *text) {
    while (*text == ' ' || *text == '\t') text++;
    if (text[0] == '\'' && text[1] && text[2] == '\'') {
        return (unsigned char)text[1];
    }
    return (int64_t)strtoll(text, NULL, 0);
}

/* Bytes of a data or bss declaration `NAME: <directive> ...`, filled in;
 * NULL when it is not one this understands. */
/* The memory the VM gave each data or bss name, with its first contents:
 * eval's program mode (l2_eval_program_mode) puts them back before the
 * program runs, as a fresh process would have them. */
typedef struct { void *mem; size_t size; uint8_t *init; } CtDataBlock;
static CtDataBlock *g_ct_data_blocks;
static size_t g_ct_data_block_len, g_ct_data_block_cap;

static void *ct_data_register(void *mem, size_t size) {
    if (g_ct_data_block_len == g_ct_data_block_cap) {
        g_ct_data_block_cap = g_ct_data_block_cap ? g_ct_data_block_cap * 2 : 32;
        g_ct_data_blocks = (CtDataBlock *)xrealloc(g_ct_data_blocks, g_ct_data_block_cap * sizeof(CtDataBlock));
    }
    uint8_t *init = (uint8_t *)xmalloc(size ? size : 1);
    memcpy(init, mem, size);
    g_ct_data_blocks[g_ct_data_block_len++] = (CtDataBlock){mem, size, init};
    return mem;
}

static void ct_data_reset(void) {
    for (size_t i = 0; i < g_ct_data_block_len; i++) {
        memcpy(g_ct_data_blocks[i].mem, g_ct_data_blocks[i].init, g_ct_data_blocks[i].size);
    }
}

static void *ct_data_from_line(const char *line, const char *name) {
    size_t name_len = strlen(name);
    const char *p = line;
    while (*p == ' ' || *p == '\t') p++;
    if (strncmp(p, name, name_len) != 0 || p[name_len] != ':') {
        return NULL;
    }
    p += name_len + 1;
    while (*p == ' ' || *p == '\t') p++;
    int64_t times = 1;
    if (strncmp(p, "times", 5) == 0 && (p[5] == ' ' || p[5] == '\t')) {
        p += 5;
        char *end = NULL;
        times = strtoll(p, &end, 0);
        p = end;
        while (*p == ' ' || *p == '\t') p++;
    }
    size_t unit = 0;
    bool reserve = false;
    if (p[0] == 'd' && (p[1] == 'b' || p[1] == 'w' || p[1] == 'd' || p[1] == 'q')) {
        unit = p[1] == 'b' ? 1 : p[1] == 'w' ? 2 : p[1] == 'd' ? 4 : 8;
    } else if (strncmp(p, "res", 3) == 0 && (p[3] == 'b' || p[3] == 'w' || p[3] == 'd' || p[3] == 'q')) {
        unit = p[3] == 'b' ? 1 : p[3] == 'w' ? 2 : p[3] == 'd' ? 4 : 8;
        reserve = true;
    } else {
        return NULL;
    }
    p += reserve ? 4 : 2;
    if (reserve) {
        int64_t count = strtoll(p, NULL, 0);
        size_t size = (size_t)(count > 0 ? count : 0) * unit;
        void *mem = calloc(1, size + 16);
        return ct_data_register(mem, size);
    }
    /* Initial values: comma-separated integers or "strings" (db). */
    size_t cap = 64, len = 0;
    uint8_t *bytes = (uint8_t *)calloc(1, cap);
    while (*p) {
        while (*p == ' ' || *p == '\t' || *p == ',') p++;
        if (!*p || *p == ';') break;
        if (*p == '"' || *p == '`') {
            char close = *p++;
            while (*p && *p != close) {
                if (len + 1 > cap) { cap *= 2; bytes = (uint8_t *)realloc(bytes, cap); }
                bytes[len++] = (uint8_t)*p++;
            }
            if (*p) p++;
            continue;
        }
        int64_t value = ct_data_int(p);
        while (*p && *p != ',') p++;
        if (len + unit > cap) { cap = (cap + unit) * 2; bytes = (uint8_t *)realloc(bytes, cap); }
        memcpy(bytes + len, &value, unit);
        len += unit;
    }
    size_t total = len * (size_t)(times > 0 ? times : 0);
    uint8_t *mem = (uint8_t *)calloc(1, total + 16);
    for (int64_t k = 0; k < times; k++) {
        memcpy(mem + (size_t)k * len, bytes, len);
    }
    free(bytes);
    return ct_data_register(mem, total);
}

/* The labels of a bss that replaced the runtime's (ct-output-set-bss), laid
 * out in one block as the assembler would: `align N`, `NAME: resX COUNT`,
 * and bare `NAME:` labels (the address after what precedes them). */
static void *ct_replaced_bss_address(StrVec *bss, const char *name) {
    static int cached_gen = -1;
    static StrMap labels;
    static bool ready;
    if (!bss) return NULL;
    if (!ready || cached_gen != g_ct_replaced_bss_gen) {
        if (ready) strmap_free(&labels);
        strmap_init(&labels);
        ready = true;
        cached_gen = g_ct_replaced_bss_gen;
        size_t offset = 0;
        for (size_t pass = 0; pass < 2; pass++) {
            uint8_t *base = NULL;
            if (pass == 1) base = (uint8_t *)ct_data_register(calloc(1, offset + 16), offset);
            offset = 0;
            for (size_t i = 0; i < bss->len; i++) {
                const char *p = bss->data[i];
                while (*p == ' ' || *p == '\t') p++;
                if (strncmp(p, "align", 5) == 0 && isspace((unsigned char)p[5])) {
                    long a = strtol(p + 6, NULL, 0);
                    if (a > 1) offset = (offset + (size_t)a - 1) / (size_t)a * (size_t)a;
                    continue;
                }
                const char *colon = strchr(p, ':');
                if (!colon) continue;
                bool label = true;
                for (const char *q = p; q < colon; q++) if (isspace((unsigned char)*q)) label = false;
                if (!label) continue;
                if (pass == 1) {
                    char *lname = ct_strndup(p, (size_t)(colon - p));
                    strmap_set(&labels, lname, base + offset);
                    free(lname);
                }
                const char *d = colon + 1;
                while (*d == ' ' || *d == '\t') d++;
                if (strncmp(d, "res", 3) == 0 && strchr("bwdq", d[3]) && d[3]) {
                    size_t unit = d[3] == 'b' ? 1 : d[3] == 'w' ? 2 : d[3] == 'd' ? 4 : 8;
                    long long count = strtoll(d + 4, NULL, 0);
                    offset += (size_t)(count > 0 ? count : 0) * unit;
                }
            }
        }
    }
    return strmap_get(&labels, name);
}

/* The address a compile-time asm word uses for `name`, or NULL. */
#define L2_CT_DSTACK_CELLS 65536

static void *ct_symbol_address(CompileTimeVM *vm, const char *name) {
    if (!g_ct_symbols_ready) {
        strmap_init(&g_ct_symbols);
        g_ct_symbols_ready = true;
        /* The runtime's buffers (see the program prelude). */
        uint8_t *persistent = (uint8_t *)ct_data_register(calloc(1, 4096), 4096);
        strmap_set(&g_ct_symbols, "persistent", persistent);
        strmap_set(&g_ct_symbols, "persistent_end", persistent + 64);
        uint8_t *print_buf = (uint8_t *)calloc(1, 128 + 16);
        strmap_set(&g_ct_symbols, "print_buf", print_buf);
        strmap_set(&g_ct_symbols, "print_buf_end", print_buf + 128);
        /* The data stack :asm code runs on in the VM (ct_try_asm_jit). */
        uint64_t *dstack = (uint64_t *)calloc(L2_CT_DSTACK_CELLS, sizeof(uint64_t));
        strmap_set(&g_ct_symbols, "dstack", dstack);
        strmap_set(&g_ct_symbols, "dstack_top", dstack + L2_CT_DSTACK_CELLS);
        /* The program's list-literal capture stack (is_brk_heap_addr reads
         * past its end to find the start of the brk heap). */
        uint64_t *capture = (uint64_t *)calloc(1024 + 1, sizeof(uint64_t));
        strmap_set(&g_ct_symbols, "list_capture_stack", capture);
        strmap_set(&g_ct_symbols, "list_capture_sp", capture + 1024);
        static uint64_t no_argc = 0, no_argv = 0;
        strmap_set(&g_ct_symbols, "sys_argc", &sys_argc ? (void *)&sys_argc : (void *)&no_argc);
        strmap_set(&g_ct_symbols, "sys_argv", &sys_argv ? (void *)&sys_argv : (void *)&no_argv);
    }
    /* A replaced bss gives its labels their places, except the buffers the
     * VM runs on itself (its data stack, the list capture stack). */
    bool vm_buffer = strncmp(name, "dstack", 6) == 0 || strncmp(name, "rstack", 6) == 0
                     || strncmp(name, "list_capture_", 13) == 0;
    if (g_ct_replaced_bss.len && !vm_buffer) {
        void *replaced = ct_replaced_bss_address(&g_ct_replaced_bss, name);
        if (replaced) return replaced;
    }
    void *found = strmap_get(&g_ct_symbols, name);
    if (found) {
        return found;
    }
    StrVec *sources[2] = {
        vm && vm->parser ? vm->parser->custom_data : NULL,
        vm && vm->parser ? vm->parser->custom_bss : NULL,
    };
    for (int k = 0; k < 2; k++) {
        if (!sources[k]) continue;
        for (size_t i = 0; i < sources[k]->len; i++) {
            void *mem = ct_data_from_line(sources[k]->data[i], name);
            if (mem) {
                strmap_set(&g_ct_symbols, name, mem);
                return mem;
            }
        }
    }
    return NULL;
}

/* A data or bss line `NAME: ...` declared now: its memory is set up at once,
 * so asm run by a later eval (whose parse starts with no declarations) still
 * finds NAME.  A name declared again keeps its memory and value. */
static void ct_note_data_line(CompileTimeVM *vm, const char *line) {
    const char *p = line;
    while (*p == ' ' || *p == '\t') p++;
    const char *colon = strchr(p, ':');
    if (!colon || colon == p) return;
    for (const char *q = p; q < colon; q++) {
        if (isspace((unsigned char)*q)) return;
    }
    char *name = (char *)xmalloc((size_t)(colon - p) + 1);
    memcpy(name, p, (size_t)(colon - p));
    name[colon - p] = '\0';
    ct_symbol_address(vm, "persistent");     /* sets up the table */
    if (!strmap_get(&g_ct_symbols, name)) {
        void *mem = ct_data_from_line(line, name);
        if (mem) {
            strmap_set(&g_ct_symbols, name, mem);
        }
    }
    free(name);
}

/* The asm body with every `[rel NAME(+off)]` turned into an absolute
 * address: `lea r, [rel X]` becomes `mov r, ADDR`; another operand goes
 * through a scratch register saved around the instruction.  NULL when a
 * symbol is unknown. */
static char *ct_asm_drop_externs(const char *body) {
    /* `extern NAME` only declares a symbol the code uses through [rel NAME]. */
    CtText t = {0};
    ct_text_puts(&t, "");
    const char *cursor = body;
    while (*cursor) {
        const char *end = strchr(cursor, '\n');
        size_t len = end ? (size_t)(end - cursor) + 1 : strlen(cursor);
        const char *p = cursor;
        while (*p == ' ' || *p == '\t') p++;
        if (strncmp(p, "extern ", 7) != 0) ct_text_put(&t, cursor, len);
        cursor += len;
    }
    return t.data;
}

static char *ct_asm_resolve_symbols_impl(CompileTimeVM *vm, const char *body);

static char *ct_asm_resolve_symbols(CompileTimeVM *vm, const char *body) {
    char *plain = strstr(body, "extern ") ? ct_asm_drop_externs(body) : str_dup(body);
    char *out = ct_asm_resolve_symbols_impl(vm, plain);
    free(plain);
    return out;
}

static char *ct_asm_resolve_symbols_impl(CompileTimeVM *vm, const char *body) {
    if (!strstr(body, "[rel ")) {
        return str_dup(body);
    }
    static const char *scratch_regs[] = {"r11", "r10", "r9", "r8", "rsi", "rdi", "rdx", "rcx", "rbx", NULL};
    StrVec out;
    VEC_INIT(&out);
    const char *cursor = body;
    bool ok = true;
    while (*cursor && ok) {
        const char *line_end = strchr(cursor, '\n');
        size_t len = line_end ? (size_t)(line_end - cursor) : strlen(cursor);
        char *line = (char *)xmalloc(len + 1);
        memcpy(line, cursor, len);
        line[len] = '\0';
        char *rel = strstr(line, "[rel ");
        char *comment = strchr(line, ';');
        if (rel && (!comment || rel < comment)) {
            char *close = strchr(rel, ']');
            if (!close) {
                ok = false;
                free(line);
                break;
            }
            char expr[256];
            size_t elen = (size_t)(close - (rel + 5));
            if (elen >= sizeof(expr)) elen = sizeof(expr) - 1;
            memcpy(expr, rel + 5, elen);
            expr[elen] = '\0';
            char sym[200];
            size_t si = 0;
            const char *e = expr;
            while (*e == ' ') e++;
            while (*e && *e != ' ' && *e != '+' && *e != '-' && si + 1 < sizeof(sym)) sym[si++] = *e++;
            sym[si] = '\0';
            int64_t offset = 0;
            while (*e == ' ') e++;
            if (*e == '+' || *e == '-') {
                bool neg = *e == '-';
                e++;
                offset = strtoll(e, NULL, 0);
                if (neg) offset = -offset;
            }
            void *addr = ct_symbol_address(vm, sym);
            if (!addr) {
                ok = false;
                free(line);
                break;
            }
            uint64_t value = (uint64_t)(uintptr_t)addr + (uint64_t)offset;
            const char *t = line;
            while (*t == ' ' || *t == '\t') t++;
            if (strncmp(t, "lea", 3) == 0 && (t[3] == ' ' || t[3] == '\t')) {
                /* lea REG, [rel X]  ->  mov REG, ADDR */
                const char *reg = t + 3;
                while (*reg == ' ' || *reg == '\t') reg++;
                const char *comma = strchr(reg, ',');
                char *patched = str_printf("    mov %.*s, 0x%llx", (int)(comma - reg), reg, (unsigned long long)value);
                VEC_PUSH(&out, patched);
            } else {
                const char *scratch = NULL;
                for (int k = 0; scratch_regs[k]; k++) {
                    if (!strstr(line, scratch_regs[k])) {
                        scratch = scratch_regs[k];
                        break;
                    }
                }
                if (!scratch) {
                    ok = false;
                    free(line);
                    break;
                }
                VEC_PUSH(&out, str_printf("    push %s", scratch));
                VEC_PUSH(&out, str_printf("    mov %s, 0x%llx", scratch, (unsigned long long)value));
                VEC_PUSH(&out, str_printf("%.*s[%s]%s", (int)(rel - line), line, scratch, close + 1));
                VEC_PUSH(&out, str_printf("    pop %s", scratch));
            }
            free(line);
        } else {
            VEC_PUSH(&out, line);
        }
        if (!line_end) break;
        cursor = line_end + 1;
    }
    char *result = NULL;
    if (ok) {
        result = str_join_parts(out.data, out.len, "\n", NULL);
    }
    for (size_t i = 0; i < out.len; i++) free(out.data[i]);
    VEC_FREE(&out);
    return result;
}

/* A value travelling through native code as an opaque cell. */
#define CT_HANDLE_TAG 0x4C32480000000000ULL

/* Lists, maps and other objects passed to native code as handles.  The
 * table lasts as long as the process, so a handle the code stored in
 * memory (a `with` local, a global) is still the object when read back;
 * the same object always gets the same handle. */
static CtValueVec g_ct_handles;
static StrMap g_ct_handle_index;
static bool g_ct_handles_ready;

static uint64_t ct_handle_for(const CtValue *v) {
    if (!g_ct_handles_ready) {
        VEC_INIT(&g_ct_handles);
        strmap_init(&g_ct_handle_index);
        g_ct_handles_ready = true;
    }
    char key[48];
    snprintf(key, sizeof key, "%d:%p", (int)v->kind, (void *)v->as.list);
    void *found = strmap_get(&g_ct_handle_index, key);
    if (found) return CT_HANDLE_TAG | (uint64_t)((uintptr_t)found - 1);
    size_t index = g_ct_handles.len;
    VEC_PUSH(&g_ct_handles, *v);
    strmap_set(&g_ct_handle_index, key, (void *)(uintptr_t)(index + 1));
    return CT_HANDLE_TAG | (uint64_t)index;
}

static bool ct_handle_lookup(uint64_t cell, CtValue *out) {
    if ((cell & 0xFFFFFFFF00000000ULL) != CT_HANDLE_TAG || !g_ct_handles_ready) return false;
    uint64_t index = cell & 0xFFFFFFFFULL;
    if (index >= g_ct_handles.len) return false;
    *out = g_ct_handles.data[index];
    return true;
}

static bool ct_try_asm_jit(CompileTimeVM *vm, Word *word, AsmDefinition *asm_def) {
    if (!vm || !word || !word->name) return false;
    if (!asm_def || !asm_def->body) return false;
    /* The definition's code, made once: the symbols it uses keep their
     * memory, unless a bss replaced since gives them new places. */
    void *fn = asm_def->ct_jit_gen == g_ct_replaced_bss_gen + 1 ? asm_def->ct_jit_fn : NULL;
    if (fn) goto run;
    char *body = ct_asm_resolve_symbols(vm, asm_def->body);
    if (!body) return false;
    if (!l2_ct_asm_is_jit_safe(body)) {
        free(body);
        return false;
    }

    // Cached by body text: the program's own :asm words (and redefinitions
    // of stdlib ones) get their own code.
    fn = asm_jit_cache_lookup(body);
    if (!fn) {
        // Assemble the body itself as a function (the trampoline sets r12
        // and calls it).  A body that calls other words cannot be assembled
        // alone; then compile a call in the primed stdlib context instead.
        char *text = l2_ct_asm_intelize(str_printf("%s\nret\n", body));
        uint8_t *bytes = NULL;
        size_t len = 0;
        if (text && l2_ks_assemble_quiet(text, &bytes, &len) == 0 && bytes && len) {
            fn = l2_jit_install(bytes, len);
        }
        free(bytes);
        free(text);
        if (!fn) {
            void *page = NULL;
            size_t sz = 0;
            if (l2_compile_try_jit(word->name, (long)strlen(word->name),
                                    &page, &sz) != 0) {
                free(body);
                return false;
            }
            fn = page;
        }
        asm_jit_cache_insert(body, fn, 0);
    }
    free(body);
    asm_def->ct_jit_fn = fn;
    asm_def->ct_jit_gen = g_ct_replaced_bss_gen + 1;

run:;
    // The stack as runtime cells: a string is its (address, length), nil is
    // 0, a list, map or token travels as a handle and is restored afterwards.
    size_t cells = 0;
    for (size_t i = 0; i < vm->stack.len; i++) {
        CtValueKind kind = vm->stack.data[i].kind;
        cells += kind == CT_STR ? 2 : 1;
    }
    size_t headroom = 64;
    size_t cap = cells + headroom;
    /* The data stack the code runs on: the persistent one (the program's
     * `dstack` .. `dstack_top`, so depth and stack-bounds checks see the
     * VM's cells), or a larger one of its own. */
    bool persistent = cap <= L2_CT_DSTACK_CELLS;
    static uint64_t *jit_dstack;
    if (persistent && !jit_dstack) jit_dstack = (uint64_t *)ct_symbol_address(vm, "dstack");
    uint64_t *scratch = persistent ? jit_dstack : (uint64_t *)xmalloc(cap * sizeof(uint64_t));
    if (persistent) {
        cap = L2_CT_DSTACK_CELLS;       /* not cleared: a program's stack is not either */
    } else {
        memset(scratch, 0, cap * sizeof(uint64_t));
    }
    uintptr_t base = (uintptr_t)(scratch + cap);
    uintptr_t sp = base;
    // Push bottom first so TOS ends up at [sp].
    for (size_t i = 0; i < vm->stack.len; i++) {
        CtValue *v = &vm->stack.data[i];
        if (v->kind == CT_INT) {
            sp -= 8;
            *(uint64_t *)sp = (uint64_t)v->as.i64;
        } else if (v->kind == CT_STR) {
            /* A token is an object (a handle), as in the Python compiler. */
            const char *text = v->as.str ? v->as.str : "";
            char *interned = ct_intern_string(text);
            sp -= 8;
            *(uint64_t *)sp = (uint64_t)(uintptr_t)interned;
            sp -= 8;
            *(uint64_t *)sp = (uint64_t)strlen(interned);
        } else if (v->kind == CT_NIL) {
            sp -= 8;
            *(uint64_t *)sp = 0;
        } else {
            sp -= 8;
            *(uint64_t *)sp = ct_handle_for(v);
        }
    }

    uintptr_t new_sp = (uintptr_t)l2_invoke_trampoline(fn, (uint64_t)sp);
    if (new_sp > base || new_sp < (uintptr_t)scratch) {
        // Reject an invalid stack pointer without altering the CT stack.
        if (!persistent) free(scratch);
        return false;
    }

    size_t new_len = (base - new_sp) / 8;
    vm->stack.len = 0;
    // Push bottom-first into the CT VM stack so TOS remains the same.
    for (ssize_t i = (ssize_t)new_len - 1; i >= 0; i--) {
        uint64_t cell = *(uint64_t *)(new_sp + (uintptr_t)(i * 8));
        CtValue object;
        if (ct_handle_lookup(cell, &object)) {
            ct_stack_push(&vm->stack, object);
        } else {
            ct_stack_push(&vm->stack, ct_make_int((int64_t)cell));
        }
    }
    if (!persistent) free(scratch);
    return true;
}

void *l2_compile(const char *source, long source_len) {
    if (!source || source_len < 0) {
        fprintf(stderr, "[error] l2_compile received invalid source\n");
        return NULL;
    }

    // Try native JIT first.  On any failure fall back to the eval
    // trampoline that dispatches through l2_eval_compute at call time.
    void *jit_page = NULL;
    size_t jit_size = 0;
    if (l2_compile_try_jit(source, source_len, &jit_page, &jit_size) == 0) {
        l2_compiled_entry_t *entry = (l2_compiled_entry_t *)malloc(sizeof(*entry));
        if (entry) {
            entry->page = jit_page;
            entry->size = jit_size;
            entry->next = g_l2_compiled_head;
            g_l2_compiled_head = entry;
        }
        return jit_page;
    }

    long page_size = sysconf(_SC_PAGESIZE);
    if (page_size <= 0) {
        page_size = 4096;
    }

    size_t needed = (size_t)L2_COMPILE_TRAMPOLINE_SLOT + (size_t)source_len + 1;
    size_t alloc = ((needed + (size_t)page_size - 1) / (size_t)page_size) * (size_t)page_size;

    void *page = mmap(NULL, alloc, PROT_READ | PROT_WRITE | PROT_EXEC,
                      MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (page == MAP_FAILED) {
        fprintf(stderr, "[error] l2_compile mmap failed: %s\n", strerror(errno));
        return NULL;
    }

    uint8_t *code = (uint8_t *)page;
    char *src_slot = (char *)page + L2_COMPILE_TRAMPOLINE_SLOT;
    memcpy(src_slot, source, (size_t)source_len);
    src_slot[source_len] = '\0';

    size_t off = 0;
    // Build the SysV trampoline and pass the live L2 data stack to the VM.
    code[off++] = 0x55;
    code[off++] = 0x48; code[off++] = 0x89; code[off++] = 0xE5;
    code[off++] = 0x48; code[off++] = 0x83; code[off++] = 0xE4; code[off++] = 0xF0;
    code[off++] = 0x48; code[off++] = 0xBF;
    void *src_ptr_val = src_slot;
    memcpy(code + off, &src_ptr_val, sizeof(void *)); off += 8;
    code[off++] = 0x48; code[off++] = 0xBE;
    int64_t slen_val = (int64_t)source_len;
    memcpy(code + off, &slen_val, 8); off += 8;
    code[off++] = 0x4C; code[off++] = 0x89; code[off++] = 0xE2;
    code[off++] = 0x48; code[off++] = 0xB8;
    void *fn_ptr = (void *)&l2_eval_compute;
    memcpy(code + off, &fn_ptr, sizeof(void *)); off += 8;
    code[off++] = 0xFF; code[off++] = 0xD0;
    code[off++] = 0x49; code[off++] = 0x89; code[off++] = 0xC4;
    code[off++] = 0x48; code[off++] = 0x89; code[off++] = 0xEC;
    code[off++] = 0x5D;
    code[off++] = 0xC3;

    if (off > (size_t)L2_COMPILE_TRAMPOLINE_SLOT) {
        // Keep the generated code within its reserved slot.
        fprintf(stderr, "[error] l2_compile trampoline overflow (%zu > %d)\n",
                off, L2_COMPILE_TRAMPOLINE_SLOT);
        munmap(page, alloc);
        return NULL;
    }

    l2_compiled_entry_t *entry = (l2_compiled_entry_t *)malloc(sizeof(*entry));
    if (entry) {
        entry->page = page;
        entry->size = alloc;
        entry->next = g_l2_compiled_head;
        g_l2_compiled_head = entry;
    }
    // Flush the instruction cache after writing executable bytes.
    __builtin___clear_cache((char *)page, (char *)page + off);
    return page;
}

void *l2_compile_cstr(const char *source) {
    if (!source) {
        return NULL;
    }
    return l2_compile(source, (long)strlen(source));
}

void l2_release(void *fn_ptr) {
    if (!fn_ptr) {
        return;
    }
    l2_compiled_entry_t **prev = &g_l2_compiled_head;
    while (*prev) {
        if ((*prev)->page == fn_ptr) {
            l2_compiled_entry_t *victim = *prev;
            *prev = victim->next;
            if (munmap(victim->page, victim->size) != 0) {
                fprintf(stderr, "[warn] l2_release munmap failed: %s\n", strerror(errno));
            }
            free(victim);
            return;
        }
        prev = &(*prev)->next;
    }
    fprintf(stderr, "[warn] l2_release: pointer %p not tracked\n", fn_ptr);
}

/* SysV bridge that invokes an L2 function with a caller-supplied r12 stack.
 * It goes through l2_native_call, which saves every register L2 code may
 * change (rbx, rbp, r12-r15) and calls with an aligned stack.  The callee
 * also gets a return stack of its own in r13: a slice of a per-thread
 * buffer, one slice per nesting level (L2 code can call back into eval,
 * which can come back here), or a fresh one past the preallocated levels. */
#if defined(L2_HAVE_NATIVE_CALL)
#define L2_TRAMPOLINE_RSTACK_CELLS 4096
#define L2_TRAMPOLINE_LEVELS 8
static __thread uint64_t *g_l2_trampoline_rstacks = NULL;
static __thread size_t g_l2_trampoline_depth = 0;

uint64_t l2_invoke_trampoline(void *fn, uint64_t r12_in) {
    if (!g_l2_trampoline_rstacks) {
        g_l2_trampoline_rstacks = (uint64_t *)xmalloc(
            (size_t)L2_TRAMPOLINE_LEVELS * L2_TRAMPOLINE_RSTACK_CELLS * sizeof(uint64_t));
    }
    uint64_t *owned = NULL;
    uint64_t *base;
    if (g_l2_trampoline_depth < L2_TRAMPOLINE_LEVELS) {
        base = g_l2_trampoline_rstacks + g_l2_trampoline_depth * L2_TRAMPOLINE_RSTACK_CELLS;
    } else {
        owned = (uint64_t *)xmalloc(L2_TRAMPOLINE_RSTACK_CELLS * sizeof(uint64_t));
        base = owned;
    }
    g_l2_trampoline_depth++;
    uint64_t r12_out = l2_native_call(fn, r12_in, (uint64_t)(uintptr_t)(base + L2_TRAMPOLINE_RSTACK_CELLS));
    g_l2_trampoline_depth--;
    free(owned);
    return r12_out;
}
#else
uint64_t l2_invoke_trampoline(void *fn, uint64_t r12_in) {
    (void)fn; (void)r12_in;
    fprintf(stderr, "[error] l2_invoke_trampoline unimplemented on this arch\n");
    return r12_in;
}
#endif

// -----------------------------------------------------------------------------
// Keystone-backed JIT implementation.
// -----------------------------------------------------------------------------

// Declare Keystone's stable C ABI directly so development headers are optional.
typedef int l2_ks_arch_t;
struct l2_ks_engine_opaque;
typedef struct l2_ks_engine_opaque l2_ks_engine_t;

#define L2_KS_ARCH_X86  4  /* KS_ARCH_X86  == 4 in keystone.h */
#define L2_KS_MODE_64   8  /* KS_MODE_64   == 1 << 3         */
#define L2_KS_OPT_SYNTAX        1  /* KS_OPT_SYNTAX          */
#define L2_KS_OPT_SYNTAX_NASM   2  /* KS_OPT_SYNTAX_NASM     */

typedef int (*l2_ks_open_fn)(l2_ks_arch_t arch, int mode, l2_ks_engine_t **ks);
typedef int (*l2_ks_close_fn)(l2_ks_engine_t *ks);
typedef int (*l2_ks_asm_fn)(l2_ks_engine_t *ks, const char *string,
                            uint64_t address, unsigned char **encoding,
                            size_t *encoding_size, size_t *stat_count);
typedef void (*l2_ks_free_fn)(unsigned char *p);
typedef int (*l2_ks_errno_fn)(l2_ks_engine_t *ks);
typedef const char *(*l2_ks_strerror_fn)(int err);
typedef int (*l2_ks_option_fn)(l2_ks_engine_t *ks, int type, size_t value);

typedef struct {
    void *handle;
    l2_ks_engine_t *engine;
    l2_ks_open_fn open_fn;
    l2_ks_close_fn close_fn;
    l2_ks_asm_fn asm_fn;
    l2_ks_free_fn free_fn;
    l2_ks_errno_fn errno_fn;
    l2_ks_strerror_fn strerror_fn;
    l2_ks_option_fn option_fn;
    int available;   // 1 iff engine successfully opened
    int probed;      // 1 iff we've attempted to load
} l2_ks_state_t;

static l2_ks_state_t g_ks_state = {0};

static const char *l2_ks_lib_candidates[] = {
    /* system fallbacks: use whatever the loader finds on default paths */
    "libkeystone.so.0",
    "libkeystone.so",
    "/usr/lib/x86_64-linux-gnu/libkeystone.so.0",
    "/usr/lib/x86_64-linux-gnu/libkeystone.so",
    "/usr/local/lib/libkeystone.so.0",
    "/usr/local/lib/libkeystone.so",
    NULL,
};

/* Compile-time vendored paths.  build_l2_lib.sh defines
 * L2_SOURCE_ROOT so we can find tools/vendor/libkeystone.so shipped
 * with the repository (see tools/fetch_keystone.sh). */
static const char *l2_ks_vendored_paths[] = {
#ifdef L2_SOURCE_ROOT
    L2_SOURCE_ROOT "/tools/vendor/libkeystone.so",
    L2_SOURCE_ROOT "/build/libkeystone.so",
#endif
    NULL,
};

/* Try to locate a vendored libkeystone.so sitting next to the loaded
 * libl2.so on disk.  Only relevant for the shared build. */
static void *l2_ks_try_sibling_of_libl2(void) {
#ifdef L2_AS_LIBRARY
    Dl_info info;
    /* pass any symbol defined in this TU; use ourselves */
    if (!dladdr((void *)&l2_ks_try_sibling_of_libl2, &info) || !info.dli_fname) {
        return NULL;
    }
    const char *fname = info.dli_fname;
    const char *slash = strrchr(fname, '/');
    if (!slash) return NULL;
    size_t dirlen = (size_t)(slash - fname);
    /* candidate patterns to try relative to libl2's directory */
    static const char *rels[] = {
        "/libkeystone.so",
        "/libkeystone.so.0",
        "/../tools/vendor/libkeystone.so",
        NULL,
    };
    char buf[4096];
    for (const char **r = rels; *r; ++r) {
        if (dirlen + strlen(*r) + 1 >= sizeof(buf)) continue;
        memcpy(buf, fname, dirlen);
        strcpy(buf + dirlen, *r);
        void *h = dlopen(buf, RTLD_NOW | RTLD_LOCAL);
        if (h) return h;
    }
#endif
    return NULL;
}

static int l2_ks_init(void) {
    if (g_ks_state.probed) {
        return g_ks_state.available;
    }
    g_ks_state.probed = 1;

    const char *env_path = getenv("L2_KEYSTONE_PATH");
    void *h = NULL;
    if (env_path && *env_path) {
        h = dlopen(env_path, RTLD_NOW | RTLD_LOCAL);
        if (!h) {
            fprintf(stderr, "[warn] l2_jit: dlopen(%s) failed: %s\n",
                    env_path, dlerror());
        }
    }
    /* Prefer the vendored copy that ships with the repo before
     * consulting system paths, so libl2 stays self-contained. */
    for (const char **p = l2_ks_vendored_paths; !h && *p; ++p) {
        h = dlopen(*p, RTLD_NOW | RTLD_LOCAL);
    }
    if (!h) {
        h = l2_ks_try_sibling_of_libl2();
    }
    for (const char **p = l2_ks_lib_candidates; !h && *p; ++p) {
        h = dlopen(*p, RTLD_NOW | RTLD_LOCAL);
    }
    if (!h) {
        fprintf(stderr, "[warn] l2_jit: libkeystone not found; "
                        "run tools/fetch_keystone.sh or set "
                        "L2_KEYSTONE_PATH to override\n");
        return 0;
    }
    g_ks_state.handle      = h;
    g_ks_state.open_fn     = (l2_ks_open_fn)     dlsym(h, "ks_open");
    g_ks_state.close_fn    = (l2_ks_close_fn)    dlsym(h, "ks_close");
    g_ks_state.asm_fn      = (l2_ks_asm_fn)      dlsym(h, "ks_asm");
    g_ks_state.free_fn     = (l2_ks_free_fn)     dlsym(h, "ks_free");
    g_ks_state.errno_fn    = (l2_ks_errno_fn)    dlsym(h, "ks_errno");
    g_ks_state.strerror_fn = (l2_ks_strerror_fn) dlsym(h, "ks_strerror");
    g_ks_state.option_fn   = (l2_ks_option_fn)   dlsym(h, "ks_option");

    if (!g_ks_state.open_fn || !g_ks_state.close_fn ||
        !g_ks_state.asm_fn  || !g_ks_state.free_fn) {
        fprintf(stderr, "[warn] l2_jit: libkeystone missing required symbols\n");
        dlclose(h);
        memset(&g_ks_state, 0, sizeof(g_ks_state));
        g_ks_state.probed = 1;
        return 0;
    }

    int rc = g_ks_state.open_fn(L2_KS_ARCH_X86, L2_KS_MODE_64, &g_ks_state.engine);
    if (rc != 0 || !g_ks_state.engine) {
        fprintf(stderr, "[warn] l2_jit: ks_open failed (rc=%d)\n", rc);
        dlclose(h);
        memset(&g_ks_state, 0, sizeof(g_ks_state));
        g_ks_state.probed = 1;
        return 0;
    }
    // Keystone rejects x86-64 NASM syntax; emitted code is converted to Intel syntax.
    g_ks_state.available = 1;
    return 1;
}

int l2_ks_available(void) {
    return l2_ks_init();
}

int l2_ks_assemble(const char *asm_src, uint8_t **out_buf, size_t *out_len) {
    if (!asm_src || !out_buf || !out_len) {
        return -1;
    }
    *out_buf = NULL;
    *out_len = 0;
    if (!l2_ks_init()) {
        return -1;
    }

    unsigned char *encoding = NULL;
    size_t size = 0;
    size_t stat_count = 0;
    int rc = g_ks_state.asm_fn(g_ks_state.engine, asm_src, 0,
                               &encoding, &size, &stat_count);
    if (rc != 0) {
        int err = g_ks_state.errno_fn ? g_ks_state.errno_fn(g_ks_state.engine) : -1;
        const char *msg = (g_ks_state.strerror_fn && err >= 0)
                          ? g_ks_state.strerror_fn(err) : "unknown";
        if (!g_ks_quiet) {
            fprintf(stderr, "[error] l2_ks_assemble: keystone error %d: %s\n", err, msg);
        }
        if (encoding) {
            g_ks_state.free_fn(encoding);
        }
        return -1;
    }
    if (!encoding || size == 0) {
        if (encoding) {
            g_ks_state.free_fn(encoding);
        }
        fprintf(stderr, "[error] l2_ks_assemble: keystone produced no bytes\n");
        return -1;
    }
    uint8_t *out = (uint8_t *)malloc(size);
    if (!out) {
        g_ks_state.free_fn(encoding);
        return -1;
    }
    memcpy(out, encoding, size);
    g_ks_state.free_fn(encoding);
    *out_buf = out;
    *out_len = size;
    return 0;
}

// Executable-memory manager (W^X): mmap RW, copy, mprotect RX.  Pages
// are tracked in an intrusive list so l2_jit_release can find their
// size for munmap without a lookup table.
typedef struct l2_jit_entry {
    void *page;
    size_t size;
    struct l2_jit_entry *next;
} l2_jit_entry_t;

static l2_jit_entry_t *g_l2_jit_head = NULL;

static void *l2_jit_install(const uint8_t *bytes, size_t len) {
    if (!bytes || len == 0) {
        return NULL;
    }
    long page_size = sysconf(_SC_PAGESIZE);
    if (page_size <= 0) {
        page_size = 4096;
    }
    size_t alloc = ((len + (size_t)page_size - 1) / (size_t)page_size) * (size_t)page_size;

    void *page = mmap(NULL, alloc, PROT_READ | PROT_WRITE,
                      MAP_PRIVATE | MAP_ANONYMOUS, -1, 0);
    if (page == MAP_FAILED) {
        fprintf(stderr, "[error] l2_jit_install: mmap failed: %s\n", strerror(errno));
        return NULL;
    }
    memcpy(page, bytes, len);
    if (mprotect(page, alloc, PROT_READ | PROT_EXEC) != 0) {
        fprintf(stderr, "[error] l2_jit_install: mprotect failed: %s\n", strerror(errno));
        munmap(page, alloc);
        return NULL;
    }
    __builtin___clear_cache((char *)page, (char *)page + len);

    l2_jit_entry_t *entry = (l2_jit_entry_t *)malloc(sizeof(*entry));
    if (entry) {
        entry->page = page;
        entry->size = alloc;
        entry->next = g_l2_jit_head;
        g_l2_jit_head = entry;
    }
    return page;
}

void *l2_jit_from_asm(const char *asm_src, long src_len) {
    if (!asm_src || src_len < 0) {
        return NULL;
    }
    // Keystone reads asm_src until NUL, so ensure a NUL-terminated copy
    // when the caller passed a length.  L2 string literals are already
    // NUL-terminated but we don't want to rely on that.
    char *nul_src = (char *)malloc((size_t)src_len + 1);
    if (!nul_src) {
        return NULL;
    }
    memcpy(nul_src, asm_src, (size_t)src_len);
    nul_src[src_len] = '\0';

    uint8_t *bytes = NULL;
    size_t len = 0;
    int rc = l2_ks_assemble(nul_src, &bytes, &len);
    free(nul_src);
    if (rc != 0) {
        return NULL;
    }
    void *fn = l2_jit_install(bytes, len);
    free(bytes);
    return fn;
}

void *l2_jit_from_asm_cstr(const char *asm_src) {
    if (!asm_src) {
        return NULL;
    }
    return l2_jit_from_asm(asm_src, (long)strlen(asm_src));
}

void l2_jit_release(void *fn_ptr) {
    if (!fn_ptr) {
        return;
    }
    l2_jit_entry_t **prev = &g_l2_jit_head;
    while (*prev) {
        if ((*prev)->page == fn_ptr) {
            l2_jit_entry_t *victim = *prev;
            *prev = victim->next;
            if (munmap(victim->page, victim->size) != 0) {
                fprintf(stderr, "[warn] l2_jit_release: munmap failed: %s\n", strerror(errno));
            }
            free(victim);
            return;
        }
        prev = &(*prev)->next;
    }
    fprintf(stderr, "[warn] l2_jit_release: pointer %p not tracked\n", fn_ptr);
}

#else  /* !__x86_64__ */

void *l2_compile(const char *source, long source_len) {
    (void)source; (void)source_len;
    fprintf(stderr, "[error] l2_compile is only supported on x86_64\n");
    return NULL;
}

void *l2_compile_cstr(const char *source) {
    (void)source;
    return NULL;
}

void l2_release(void *fn_ptr) {
    (void)fn_ptr;
}

int l2_ks_available(void) { return 0; }

int l2_ks_assemble(const char *asm_src, uint8_t **out_buf, size_t *out_len) {
    (void)asm_src;
    if (out_buf) *out_buf = NULL;
    if (out_len) *out_len = 0;
    fprintf(stderr, "[error] l2_ks_assemble is only supported on x86_64\n");
    return -1;
}

void *l2_jit_from_asm(const char *asm_src, long src_len) {
    (void)asm_src; (void)src_len;
    fprintf(stderr, "[error] l2_jit_from_asm is only supported on x86_64\n");
    return NULL;
}

void *l2_jit_from_asm_cstr(const char *asm_src) {
    (void)asm_src;
    return NULL;
}

void l2_jit_release(void *fn_ptr) {
    (void)fn_ptr;
}

#endif  /* __x86_64__ */

#ifndef L2_AS_LIBRARY
int main(int argc, char **argv) {
    return l2_cli(argc, argv);
}
#endif
