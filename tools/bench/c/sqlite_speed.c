/* The cases of tools/bench/sqlite_speed.sl with SQLite's own library, for
 * tools/bench/bench_sqlite.sl:  PROGRAM CASE DIRECTORY  does the case and prints
 *
 *     processor-us wall-us check
 *
 * (check: a number made of what was read or written, the same as the L2
 * program's).  Statements are prepared once, reads are in one transaction,
 * the journal is DELETE and synchronous FULL (the defaults).  No header is
 * needed: the functions used are declared here.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <time.h>
#include <unistd.h>

typedef struct sqlite3 sqlite3;
typedef struct sqlite3_stmt stmt;
typedef long long i64;
int sqlite3_open(const char *, sqlite3 **);
int sqlite3_close(sqlite3 *);
int sqlite3_exec(sqlite3 *, const char *, void *, void *, char **);
int sqlite3_prepare_v2(sqlite3 *, const char *, int, stmt **, const char **);
int sqlite3_step(stmt *);
int sqlite3_reset(stmt *);
int sqlite3_finalize(stmt *);
int sqlite3_bind_int64(stmt *, int, i64);
int sqlite3_bind_double(stmt *, int, double);
int sqlite3_bind_null(stmt *, int);
int sqlite3_bind_text(stmt *, int, const char *, int, void (*)(void *));
int sqlite3_bind_blob(stmt *, int, const void *, int, void (*)(void *));
i64 sqlite3_column_int64(stmt *, int);
double sqlite3_column_double(stmt *, int);
const unsigned char *sqlite3_column_text(stmt *, int);
int sqlite3_column_bytes(stmt *, int);
int sqlite3_column_type(stmt *, int);
int sqlite3_column_count(stmt *);
const char *sqlite3_errmsg(sqlite3 *);

enum { ROWS = 200000, MANY = 1000000 };
static sqlite3 *db;
static const char *dir;
static i64 check;
static unsigned long long seed = 1;
static struct { i64 cpu, wall; } start, done;

static void die(const char *what) { fprintf(stderr, "%s: %s\n", what, db ? sqlite3_errmsg(db) : ""); exit(1); }
static void sql(const char *s) { if (sqlite3_exec(db, s, 0, 0, 0)) die(s); }
static stmt *prep(const char *s) { stmt *t; if (sqlite3_prepare_v2(db, s, -1, &t, 0)) die(s); return t; }
static void step(stmt *t) { if (sqlite3_step(t) != 101) die("step"); sqlite3_reset(t); }
static i64 below(i64 n) { seed = seed * 6364136223846793005ull + 1442695040888963407ull; return (i64)((seed >> 33) % (unsigned long long)n); }

static void now(i64 *cpu, i64 *wall) {
    struct rusage r; struct timespec t;
    getrusage(RUSAGE_SELF, &r); clock_gettime(CLOCK_MONOTONIC, &t);
    *cpu = (r.ru_utime.tv_sec + r.ru_stime.tv_sec) * 1000000ll + r.ru_utime.tv_usec + r.ru_stime.tv_usec;
    *wall = t.tv_sec * 1000000ll + t.tv_nsec / 1000;
}
static void begin(void) { now(&start.cpu, &start.wall); }
static void end(void) { now(&done.cpu, &done.wall); }

static void open_db(const char *name) {
    char p[4096]; snprintf(p, sizeof p, "%s/%s", dir, name);
    if (sqlite3_open(p, &db)) die(p);
    sql("PRAGMA cache_size=-65536");
}
static void fresh(const char *name) {
    char p[4096]; snprintf(p, sizeof p, "%s/%s", dir, name); unlink(p);
    open_db(name);
}

/* The rows both programs write: i from 0. */
static int text_of(char *b, i64 i) { return sprintf(b, "name %lld of all", i * 7919 % 1000003); }

static void bind_row(stmt *s, i64 i, i64 key) {
    char b[64]; int n = text_of(b, key);
    sqlite3_bind_int64(s, 1, key * 7919 % 1000003);
    sqlite3_bind_text(s, 2, b, n, (void (*)(void *)) - 1);
    sqlite3_bind_double(s, 3, key * 0.5);
    step(s); check += i;
}

/* The files the reading cases use. */
static void make(void) {
    char b[64]; stmt *s; i64 i; int n;
    fresh("read.db"); sql("BEGIN");
    sql("CREATE TABLE t(id INTEGER PRIMARY KEY, a INT, b TEXT, c REAL, d, e INT, f TEXT, g INT, h TEXT, i REAL)");
    s = prep("INSERT INTO t VALUES(NULL,?,?,?,?,?,?,?,?,?)");
    for (i = 0; i < ROWS; i++) {
        n = text_of(b, i);
        sqlite3_bind_int64(s, 1, i * 7919 % 1000003); sqlite3_bind_text(s, 2, b, n, (void (*)(void *)) - 1);
        sqlite3_bind_double(s, 3, i * 0.5);
        switch (i % 5) {
        case 0: sqlite3_bind_null(s, 4); break;
        case 1: sqlite3_bind_int64(s, 4, i * 31 % 5000); break;
        case 2: sqlite3_bind_double(s, 4, i * 31 % 5000 + 0.25); break;
        case 3: sqlite3_bind_text(s, 4, b, n, (void (*)(void *)) - 1); break;
        case 4: sqlite3_bind_blob(s, 4, b, n, (void (*)(void *)) - 1); break;
        }
        sqlite3_bind_int64(s, 5, i % 100); sqlite3_bind_text(s, 6, "short", 5, 0);
        sqlite3_bind_int64(s, 7, i * i); sqlite3_bind_text(s, 8, "a text that is a little longer than the others", 46, 0);
        sqlite3_bind_double(s, 9, i / 3.0); step(s);
    }
    sqlite3_finalize(s);
    sql("CREATE INDEX ta ON t(a)"); sql("CREATE INDEX tb ON t(b)"); sql("COMMIT");
    sqlite3_close(db);
    fresh("many.db"); sql("BEGIN"); sql("CREATE TABLE m(id INTEGER PRIMARY KEY, name TEXT, age INT, w REAL)");
    s = prep("INSERT INTO m VALUES(NULL,?,?,?)");
    for (i = 0; i < MANY; i++) {
        n = text_of(b, i); sqlite3_bind_text(s, 1, b, n, (void (*)(void *)) - 1);
        sqlite3_bind_int64(s, 2, i % 90); sqlite3_bind_double(s, 3, (double)i); step(s);
    }
    sqlite3_finalize(s); sql("COMMIT"); sqlite3_close(db);
    fresh("long.db"); sql("BEGIN"); sql("CREATE TABLE l(id INTEGER PRIMARY KEY, x TEXT)");
    s = prep("INSERT INTO l VALUES(NULL,?)");
    { char *x = malloc(20000); memset(x, 'x', 20000);
      for (i = 0; i < 2000; i++) { sqlite3_bind_text(s, 1, x, 20000, 0); step(s); } free(x); }
    sqlite3_finalize(s); sql("COMMIT"); sqlite3_close(db);
    fresh("query.db"); sql("BEGIN");
    sql("CREATE TABLE b(id INTEGER PRIMARY KEY, a INT, name TEXT, w REAL)"); sql("CREATE TABLE s(id INTEGER PRIMARY KEY, t TEXT)");
    s = prep("INSERT INTO b VALUES(NULL,?,?,?)");
    for (i = 0; i < MANY; i++) {
        sqlite3_bind_int64(s, 1, below(5000)); n = snprintf(b, sizeof b, "name %lld", below(100000));
        sqlite3_bind_text(s, 2, b, n, (void (*)(void *)) - 1); sqlite3_bind_double(s, 3, below(1000000) / 1000.0); step(s);
    }
    sqlite3_finalize(s); s = prep("INSERT INTO s VALUES(?,'a text')");
    for (i = 0; i < 5000; i++) { sqlite3_bind_int64(s, 1, i); step(s); }
    sqlite3_finalize(s); sql("CREATE INDEX ba ON b(a)");
    sql("CREATE TABLE p(id INTEGER PRIMARY KEY, g INT, name TEXT)"); sql("CREATE TABLE r(id INTEGER PRIMARY KEY, p INT, w REAL, t TEXT)");
    s = prep("INSERT INTO p VALUES(NULL,?,'a name')");
    for (i = 0; i < 100000; i++) { sqlite3_bind_int64(s, 1, below(100000)); step(s); }
    sqlite3_finalize(s); s = prep("INSERT INTO r VALUES(NULL,?,?,'some text')");
    for (i = 0; i < 600000; i++) { sqlite3_bind_int64(s, 1, 1 + below(100000)); sqlite3_bind_double(s, 2, below(10000)); step(s); }
    sqlite3_finalize(s); sql("CREATE INDEX pg ON p(g)"); sql("CREATE INDEX rp ON r(p)"); sql("COMMIT"); sqlite3_close(db);
}

static void scan(const char *q, int which) {
    stmt *s; int k;
    begin(); s = prep(q);
    while (sqlite3_step(s) == 100)
        switch (which) {
        case 0: check += sqlite3_column_int64(s, 0); break;
        case 1: check += sqlite3_column_text(s, 0)[0]; check += sqlite3_column_bytes(s, 0); break;
        case 2:
            check += sqlite3_column_int64(s, 0) + sqlite3_column_int64(s, 1);
            sqlite3_column_text(s, 2); check += sqlite3_column_bytes(s, 2);
            check += (i64)sqlite3_column_double(s, 3);
            sqlite3_column_text(s, 4); check += sqlite3_column_bytes(s, 4);
            check += sqlite3_column_int64(s, 5);
            sqlite3_column_text(s, 6); check += sqlite3_column_bytes(s, 6);
            check += sqlite3_column_int64(s, 7);
            sqlite3_column_text(s, 8); check += sqlite3_column_bytes(s, 8);
            check += (i64)sqlite3_column_double(s, 9);
            break;
        case 3: check += (i64)sqlite3_column_double(s, 0); break;
        }
    k = sqlite3_finalize(s); if (k) die(q); end();
}

/* CREATE TABLE w and the indexes, then n rows, in order or with random keys. */
static void insert(int indexes, int n, int random) {
    stmt *s; i64 i;
    fresh("sqlite_w.db"); begin(); sql("BEGIN");
    sql(indexes < 0 ? "CREATE TABLE w(id INTEGER PRIMARY KEY AUTOINCREMENT, a INT, b TEXT, c REAL)" : "CREATE TABLE w(id INTEGER PRIMARY KEY, a INT, b TEXT, c REAL)");
    if (indexes > 0) sql("CREATE INDEX wa ON w(a)");
    if (indexes > 1) { sql("CREATE INDEX wb ON w(b)"); sql("CREATE INDEX wc ON w(c)"); }
    if (random) {
        s = prep("INSERT INTO w VALUES(?4,?1,?2,?3)");
        for (i = 0; i < n; i++) { sqlite3_bind_int64(s, 4, i * 7919 % 1000003); bind_row(s, i, i); }
    } else {
        s = prep("INSERT INTO w VALUES(NULL,?,?,?)");
        for (i = 0; i < n; i++) bind_row(s, i, i);
    }
    sqlite3_finalize(s); sql("COMMIT"); end();
}

static void index_on(const char *q) { begin(); sql(q); end(); }

static void copy(const char *from) {
    char c[9000]; snprintf(c, sizeof c, "cp %s/%s %s/sqlite_w.db", dir, from, dir);
    if (system(c)) die(c);
    open_db("sqlite_w.db");
}

/* What is in a file: is it whole, and a number made of each table's rows and
 * of each index's order. */
static const char *queries[][2] = {
    { "q-count", "SELECT count(*) FROM b" },
    { "q-sums", "SELECT sum(a), avg(w), max(w) FROM b" },
    { "q-where", "SELECT count(*) FROM b WHERE a * 2 > 1000 AND name LIKE '%99'" },
    { "q-distinct", "SELECT DISTINCT a FROM b ORDER BY 1" },
    { "q-join", "SELECT count(*), sum(b.w) FROM b JOIN s ON b.a = s.id" },
    { "q-join-range", "SELECT count(*), sum(r.w) FROM p JOIN r ON r.p = p.id WHERE p.g BETWEEN 5000 AND 15000" },
    { "q-join-few", "SELECT count(*), sum(r.w) FROM p JOIN r ON r.p = p.id WHERE p.g BETWEEN 100 AND 1100" },
    { "q-join-rowid", "SELECT count(*), sum(r.w), max(p.g) FROM r JOIN p ON p.id = r.p" },
    { "q-join-index", "SELECT count(*), sum(r.id) FROM p JOIN r ON r.p = p.id" },
    { "q-join-left", "SELECT count(*), sum(r.w) FROM p LEFT JOIN r ON r.p = p.g WHERE p.id < 20000" },
    { "q-join-three", "SELECT count(*), sum(r.w) FROM s JOIN p ON p.g = s.id JOIN r ON r.p = p.id" },
    { "q-count-distinct", "SELECT count(DISTINCT a) FROM b" },
    { "q-count-distinct-any", "SELECT count(DISTINCT w), count(DISTINCT name) FROM b" },
    { "q-order", "SELECT id, a FROM b ORDER BY a, id" },
    { "q-sort", "SELECT id, w FROM b ORDER BY w, id" },
    { "q-all", "SELECT * FROM b" },
    { "q-group", "SELECT name, count(*) FROM b GROUP BY name" },
    { "q-group-int", "SELECT a, count(*) FROM b GROUP BY a ORDER BY 2 DESC, 1 LIMIT 3" },
    { "q-group-first", "SELECT a, sum(w) FROM b GROUP BY a LIMIT 50" },
    { "q-range", "SELECT sum(w) FROM b WHERE a BETWEEN 100 AND 200" },
};
static void ask(const char *q) {
    stmt *s; int n, k;
    open_db("query.db"); begin(); s = prep(q); n = sqlite3_column_count(s);
    while (sqlite3_step(s) == 100) for (k = 0; k < n; k++) switch (sqlite3_column_type(s, k)) {
        case 1: check += sqlite3_column_int64(s, k); break;
        case 2: check += (i64)sqlite3_column_double(s, k); break;
        case 3: check += (sqlite3_column_text(s, k), sqlite3_column_bytes(s, k)); break;
    }
    sqlite3_finalize(s); end();
}
static int verify(const char *name) {
    stmt *all, *s; char q[512]; int k;
    open_db(name);
    s = prep("PRAGMA integrity_check"); sqlite3_step(s); printf("%s", sqlite3_column_text(s, 0)); sqlite3_finalize(s);
    all = prep("SELECT type, name, tbl_name, sql FROM sqlite_schema ORDER BY type, name");
    while (sqlite3_step(all) == 100) {
        const char *n = (const char *)sqlite3_column_text(all, 1), *of = (const char *)sqlite3_column_text(all, 2);
        unsigned long long h = 5381; i64 rows = 0;
        if (sqlite3_column_text(all, 0)[0] == 't') snprintf(q, sizeof q, "SELECT * FROM %s NOT INDEXED ORDER BY rowid", n);
        else {
            const char *on = strchr((const char *)sqlite3_column_text(all, 3), '(');
            snprintf(q, sizeof q, "SELECT rowid FROM %s INDEXED BY %s ORDER BY %.*s, rowid", of, n, (int)strlen(on) - 2, on + 1);
        }
        s = prep(q);
        while (sqlite3_step(s) == 100) {
            for (k = 0; k < sqlite3_column_count(s); k++) {
                const unsigned char *t; int i, b;
                h = h * 33 + (unsigned)sqlite3_column_type(s, k);
                t = sqlite3_column_text(s, k); b = sqlite3_column_bytes(s, k);
                for (i = 0; i < b; i++) h = h * 33 + t[i];
            }
            rows++;
        }
        sqlite3_finalize(s); printf(" %s:%lld:%llx", n, rows, h);
    }
    printf("\n"); sqlite3_finalize(all); return 0;
}

int main(int argc, char **argv) {
    const char *c = argv[1]; stmt *s; i64 i; int is;
    dir = argv[2]; (void)argc;
#define CASE(x) else if (!strcmp(c, x))
    if (!strcmp(c, "make")) { make(); return 0; }
    else if (!strncmp(c, "q-", 2)) {
        int k = 0, n = sizeof queries / sizeof *queries;
        while (k < n && strcmp(queries[k][0], c)) k++;
        if (k == n) die("no such query");
        ask(queries[k][1]);
    }
    CASE("verify") return verify(argv[3]);
    CASE("open") {
        begin();
        for (i = 0; i < 1000; i++) {
            open_db("read.db"); s = prep("SELECT b FROM t"); sqlite3_step(s);
            sqlite3_column_text(s, 0); check += sqlite3_column_bytes(s, 0); sqlite3_finalize(s); sqlite3_close(db);
        }
        end();
    }
    CASE("scan-int") { open_db("read.db"); scan("SELECT a FROM t", 0); }
    CASE("scan-text") { open_db("read.db"); scan("SELECT b FROM t", 1); }
    CASE("scan-all") { open_db("read.db"); scan("SELECT * FROM t", 2); }
    CASE("scan-last") { open_db("read.db"); scan("SELECT i FROM t", 3); }
    CASE("scan-million") { open_db("many.db"); scan("SELECT age FROM m", 0); }
    CASE("scan-long") { open_db("long.db"); scan("SELECT x FROM l", 1); }
    CASE("order") { open_db("read.db"); scan("SELECT b FROM t INDEXED BY ta ORDER BY a", 1); }
    CASE("find-rowid") {
        open_db("read.db"); begin(); sql("BEGIN"); s = prep("SELECT a FROM t WHERE id=?");
        for (i = 0; i < ROWS; i++) { sqlite3_bind_int64(s, 1, below(ROWS) + 1); sqlite3_step(s); check += sqlite3_column_int64(s, 0); sqlite3_reset(s); }
        sqlite3_finalize(s); sql("COMMIT"); end();
    }
    CASE("find-int") {
        open_db("read.db"); begin(); sql("BEGIN"); s = prep("SELECT e FROM t WHERE a=?");
        for (i = 0; i < ROWS; i++) {
            sqlite3_bind_int64(s, 1, below(ROWS) * 7919 % 1000003);
            while (sqlite3_step(s) == 100) check += sqlite3_column_int64(s, 0);
            sqlite3_reset(s);
        }
        sqlite3_finalize(s); sql("COMMIT"); end();
    }
    CASE("find-text") {
        char b[64]; int n;
        open_db("read.db"); begin(); sql("BEGIN"); s = prep("SELECT e FROM t WHERE b=?");
        for (i = 0; i < ROWS; i++) {
            n = text_of(b, below(ROWS)); sqlite3_bind_text(s, 1, b, n, 0);
            while (sqlite3_step(s) == 100) check += sqlite3_column_int64(s, 0);
            sqlite3_reset(s);
        }
        sqlite3_finalize(s); sql("COMMIT"); end();
    }
    CASE("range") {
        i64 a;
        open_db("read.db"); begin(); sql("BEGIN"); s = prep("SELECT e FROM t WHERE a BETWEEN ? AND ?");
        for (i = 0; i < 2000; i++) {
            a = below(990000); sqlite3_bind_int64(s, 1, a); sqlite3_bind_int64(s, 2, a + 500);
            while (sqlite3_step(s) == 100) check += sqlite3_column_int64(s, 0);
            sqlite3_reset(s);
        }
        sqlite3_finalize(s); sql("COMMIT"); end();
    }
    CASE("count") {
        open_db("many.db"); begin(); s = prep("SELECT count(*) FROM m");
        for (i = 0; i < 20; i++) { sqlite3_step(s); check += sqlite3_column_int64(s, 0); sqlite3_reset(s); }
        sqlite3_finalize(s); end();
    }
    else if (!strcmp(c, "insert-each") || !strcmp(c, "insert-each-extra")) {
        fresh("sqlite_w.db"); if (c[11]) sql("PRAGMA synchronous=EXTRA"); sql("CREATE TABLE w(id INTEGER PRIMARY KEY, a INT, b TEXT, c REAL)"); begin();
        s = prep("INSERT INTO w VALUES(NULL,?,?,?)"); for (i = 0; i < 100; i++) bind_row(s, i, i);
        sqlite3_finalize(s); end();
    }
    CASE("insert") insert(0, ROWS, 0);
    CASE("insert-auto") insert(-1, ROWS, 0); /* AUTOINCREMENT */
    CASE("insert-1-index") insert(1, ROWS, 0);
    CASE("insert-3-indexes") insert(3, ROWS, 0);
    CASE("insert-random") insert(0, ROWS, 1);
    CASE("insert-million") insert(0, MANY, 0);
    CASE("insert-long") {
        char *x = malloc(20000); memset(x, 'x', 20000);
        fresh("sqlite_w.db"); begin(); sql("BEGIN"); sql("CREATE TABLE l(id INTEGER PRIMARY KEY, x TEXT)");
        s = prep("INSERT INTO l VALUES(NULL,?)");
        for (i = 0; i < 2000; i++) { sqlite3_bind_text(s, 1, x, 20000, 0); step(s); check += i; }
        sqlite3_finalize(s); sql("COMMIT"); end();
    }
    CASE("update") {
        copy("read.db"); begin(); sql("BEGIN"); s = prep("UPDATE t SET e=? WHERE id=?");
        for (i = 0; i < 100000; i++) { sqlite3_bind_int64(s, 1, i); sqlite3_bind_int64(s, 2, below(ROWS) + 1); step(s); check += i; }
        sqlite3_finalize(s); sql("COMMIT"); end();
    }
    CASE("update-index") {
        copy("read.db"); begin(); sql("BEGIN"); s = prep("UPDATE t SET a=? WHERE id=?");
        for (i = 0; i < 100000; i++) { sqlite3_bind_int64(s, 1, below(1000000)); sqlite3_bind_int64(s, 2, below(ROWS) + 1); step(s); check += i; }
        sqlite3_finalize(s); sql("COMMIT"); end();
    }
    CASE("delete") {
        copy("read.db"); begin(); sql("BEGIN"); s = prep("DELETE FROM t WHERE id=?");
        for (i = 0; i < 100000; i++) { sqlite3_bind_int64(s, 1, below(ROWS) + 1); step(s); check += i; }
        sqlite3_finalize(s); sql("COMMIT"); end();
    }
    CASE("index-int") { copy("read.db"); index_on("CREATE INDEX n1 ON t(g)"); }
    CASE("index-real") { copy("read.db"); index_on("CREATE INDEX n1 ON t(i)"); }
    CASE("index-text") { copy("read.db"); index_on("CREATE INDEX n1 ON t(b, a)"); }
    CASE("index-mixed") { copy("read.db"); index_on("CREATE INDEX n1 ON t(d)"); }
    CASE("index-unique") { copy("read.db"); index_on("CREATE UNIQUE INDEX n1 ON t(b COLLATE NOCASE)"); }
    CASE("index-million") { copy("many.db"); index_on("CREATE INDEX n1 ON m(name)"); }
    else die("no such case");
    is = sqlite3_close(db); (void)is;
    printf("%lld %lld %lld\n", done.cpu - start.cpu, done.wall - start.wall, check);
    return 0;
}
