/* The C world the translated code sees: l2c's types, trimmed to what it
 * reads, and the functions l2s gives it (hand-written in L2). */
typedef long int64_t;
typedef unsigned long uint64_t;
typedef int int32_t;
typedef unsigned uint32_t;
typedef unsigned long size_t;
typedef long ssize_t;
typedef unsigned long uintptr_t;
typedef long intptr_t;
typedef unsigned char uint8_t;
typedef _Bool bool;
typedef void FILE;
typedef void *va_list;

#define true 1
#define false 0
#define NULL ((void *)0)
#define INT32_MIN (-2147483647 - 1)
#define INT32_MAX 2147483647
#define INT64_MIN (-9223372036854775807L - 1)
#define INT64_MAX 9223372036854775807L
#define ARRAY_LEN(a) (sizeof(a) / sizeof((a)[0]))

#define VEC_DECL(name, type) typedef struct { type *data; size_t len; size_t cap; } name
#define VEC_INIT(vec) __vec_init(vec)
#define VEC_FREE(vec) __vec_free(vec)
#define VEC_PUSH(vec, value) __vec_push(vec, value)
void __vec_init(void *v);
void __vec_free(void *v);
void __vec_push(void *v, ...);

VEC_DECL(StrVec, char *);
VEC_DECL(IntVec, int);
typedef struct { char *data; size_t len, cap; } CBuf;
#define STRING_NUL 0xFF

typedef struct {
    char **keys;
    void **values;
    size_t cap;
    size_t len;
} StrMap;

typedef struct SourceLocation SourceLocation;

typedef enum {
    OP_LITERAL, OP_WORD, OP_BRANCH_ZERO, OP_JUMP, OP_LABEL, OP_FOR_BEGIN, OP_FOR_END, OP_FOR_DROP, OP_BSS_LIST,
    OP_LIST_BEGIN, OP_LIST_END, OP_RET, OP_SYNTAX, OP_BINDING, OP_WORD_PTR, OP_MATCH_SELECT, OP_MATCH_LEAVE, OP_OTHER
} OpKind;

typedef struct MatchElem {
    int kind;
    int64_t lo, hi;
    char *text;
    char *constraint;
    struct MatchElem *inner;
    size_t inner_len;
    char *separator;
    int minimum;
} MatchElem;

typedef struct {
    MatchElem *elems;
    size_t len;
    char *label;
    MatchElem **alts;
    size_t *alt_lens;
    size_t nalts;
    void *guard;
} MatchClause;

typedef struct {
    MatchClause *clauses;
    size_t len;
    size_t cap;
    char *default_label;
    char *end_label;
    int line;
} MatchSpec;

typedef enum { LIT_INT, LIT_FLOAT, LIT_STRING } LiteralKind;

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

typedef struct {
    int64_t size;
    size_t value_count;
    int64_t *values;
    int64_t *ct_storage;
    char *ir_label;
} BssList;

VEC_DECL(OpVec, Op);

typedef struct {
    bool comment;
    bool exact;
    bool has_in;
    bool has_out;
    int in;
    int out;
    char *in_tag;
    char *out_tag;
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
    size_t ct_depth;
    StackEffect fx;
    StrVec gotos;
    void *l2s_entry;         /* l2s: its dictionary entry */
    bool l2s_refused;        /* l2s: its ops are not all the form's */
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
    StackEffect fx;
    const char *info_body;
    bool info_inline_ok;
    int info_sc_op;
    int info_ir_known;
    char *info_ir_label;
    int info_fold;
    const char *clobber_body;
    int clobber_mask, called_mask;
    const char *rasm_body;
    int rasm_in, rasm_out;
    void *rasm;
    void *l2s_entry;         /* l2s: its dictionary entry */
} AsmDefinition;

typedef enum { FORM_DEF, FORM_ASM } FormKind;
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
} FunctionEmitter;

typedef struct Word Word;
struct Word {
    char *name;
    bool immediate;
    bool compile_only;
    bool runtime_only;
    bool is_extern;
    int extern_inputs;
    int extern_outputs;
    bool in_place;
    char **extern_arg_types;
    int extern_arg_count;
    bool extern_variadic;
    char *extern_ret_type;
    bool inline_def;
    bool noinline;
    Definition *definition;
    AsmDefinition *asm_def;
    void *macro_body;
    char **macro_expansion;
    void *ct_intrinsic;
    void *intrinsic;
    int with_op;
    int with_a;
    int with_b;
    void *l2s_entry;         /* l2s: its dictionary entry */
    bool l2s_refused;        /* l2s: a word the form does not take */
};

enum { WITH_NONE = 0, WITH_ENTER, WITH_LEAVE, WITH_CELL };

typedef struct Dictionary {
    StrMap words;
} Dictionary;

typedef struct Parser Parser;
struct Parser {
    Dictionary *dictionary;
    struct {
        FormVec forms;
    } module;
};

typedef struct {
    Emission *emission;
    Dictionary *dictionary;
    StrMap string_labels;
    StrMap externs;
    StrMap label_cache;
    int unique_id;
    bool debug;
    int64_t pending_va;
    StrMap *reach;
    bool rstack_fail_used;
    int string_counter;
    StrMap float_labels;
    int float_counter;
    int bss_list_counter;
    StrVec generated_bss;
} EmitContext;

typedef enum { FX_NONE, FX_EFFECT, FX_NORET } FxKind;
typedef struct Fx Fx;
struct Fx {
    FxKind kind;
    int net;
    int needs;
};

typedef struct { int kind; int64_t a, b; char *str; size_t len; } RtMatchTest;
typedef struct { RtMatchTest *tests; size_t n; OpVec *guard; const char *label; } RtMatchClause;
typedef struct { bool is_str; RtMatchClause *clauses; size_t n; } RtMatchPlan;

/* l2c's options the form reads */
static int emit_inline_ops;
static bool emit_tail_calls;
static bool emit_no_string_dedup;
static bool emit_ct_run_main;
static AsmDefinition *g_builtin_syscall_def;

/* the C library, as l2s gives it */
void *xmalloc(size_t size);
void *xrealloc(void *p, size_t size);
void *realloc(void *p, size_t size);
void free(void *p);
void *memset(void *p, int c, size_t n);
void *memcpy(void *d, const void *s, size_t n);
void *memmove(void *d, const void *s, size_t n);
int memcmp(const void *a, const void *b, size_t n);
void *memchr(const void *p, int c, size_t n);
size_t strlen(const char *s);
int strcmp(const char *a, const char *b);
int strncmp(const char *a, const char *b, size_t n);
int strncasecmp(const char *a, const char *b, size_t n);
char *strchr(const char *s, int c);
char *strstr(const char *s, const char *t);
size_t strcspn(const char *s, const char *reject);
long strtol(const char *s, char **end, int base);
int atoi(const char *s);
int isspace(int c);
int isalnum(int c);
int isalpha(int c);
int isdigit(int c);
int tolower(int c);
char *getenv(const char *name);
void exit(int code);
void qsort(void *base, size_t n, size_t size, int (*cmp)(const void *, const void *));
int fprintf(FILE *f, const char *fmt, ...);
int snprintf(char *buf, size_t n, const char *fmt, ...);
int sscanf(const char *s, const char *fmt, ...);
char *str_printf(const char *fmt, ...);
int __builtin_ctzll(unsigned long long x);
static FILE *stderr;
static FILE *stdout;
void ir_emitf(void *L, const char *fmt, ...);

/* l2c's emission, as l2s gives it */
Word *dictionary_lookup(Dictionary *dict, const char *name);
const char *emit_word_label(EmitContext *ctx, const char *name);
void emit_extern(EmitContext *ctx, const char *name);
void emit_extern_call(EmitContext *ctx, FunctionEmitter *builder, Word *word);
const char *emit_string_literal(EmitContext *ctx, const char *value);
void emit_asm_inline_from(EmitContext *ctx, FunctionEmitter *builder, AsmDefinition *def, int skip);
void emit_line(FunctionEmitter *builder, const char *line);
bool ct_word_bare_operator(const Word *word);
RtMatchPlan *rt_match_plan_of(Dictionary *dict, MatchSpec *spec);
#define rt_match_plan(d, s) (*rt_match_plan_of(d, s))

/* the own assembler's encoder (main.c's x86 section), as l2s gives it its
 * world: the labels not yet placed, the numbers and equs l2s's */
#define UINT64_C(c) c##UL
typedef struct AsmEncoder AsmEncoder;
typedef struct AsmEqus AsmEqus;
bool asm_value(AsmEqus *equs, const char *term, int64_t *out);
char *asm_qualify(const char *name, const char *scope);
bool asm_resolve(AsmEncoder *enc, const char *name, int64_t *out);
int isxdigit(int c);
char *strrchr(const char *s, int c);
