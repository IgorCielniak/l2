# L2: build, test and install.
#
#   make                       selfhost/l2s (from the seed when there is none), build/libl2.a,
#                              build/libl2.so and the tools (build/l2fmt, build/lev, build/l2, ...)
#   make libl2s-full           build/libl2s-full.a: l2s's static library with l2_cli, l2s's command
#                              line, and l2_build_*, builds in memory (L2S_LIB=build/libl2s-full.a makes l2s
#                              link it for eval.sl and l2build.sl)
#   make test                  the corpus through tools/l2test.sl with l2s
#   make matrix                every suite (build/l2matrix, tools/matrix.sl; MATRIX_ARGS="-j 8",
#                              "--only TEXT", "--list")
#   make man                   build/man/man1/l2s.1 and l2.1
#   make install [PREFIX=/usr/local] [DESTDIR=]
#   make uninstall [PREFIX=/usr/local]
#
# l2s is built from the seed, selfhost/seed/l2s (tools/bootstrap_l2s.sh:
# the seed builds selfhost/l2s.sl, then each l2s the next until two are the
# same); tools/build_l2_lib.sh --rebuild (or ./build.sh) builds it again
# when its sources change, and tools/refresh_seed.sh makes a new seed.
#
# An install puts l2s and l2 in PREFIX/bin, the libraries in PREFIX/lib (with
# pkgconfig/libl2.pc), l2.h in PREFIX/include, the man pages in
# PREFIX/share/man/man1, and the stdlib, l2s, the tools, the editors' files
# (for l2 editor) and the texts the documentation explorer shows (docs/,
# LICENSE) in PREFIX/share/l2, where the installed l2s looks.
#
# libl2 is l2s's library (selfhost/libl2s.sl, built by selfhost/l2s with
# tools/build_libl2s.sh: build/libl2s.a and .so); build/libl2.a and .so are
# copies of it.
#
# main.c's compiler, l2c, is retired: nothing above builds or needs it, and
# these targets alone build it (with a C compiler):
#
#   make l2c                   build/l2c, build/libl2c.a and build/libl2c.so
#   make asan                  build/asan/l2c with AddressSanitizer and UBSan
#   make warnings              main.c with -Wall -Wextra -Werror (library, program, PIC)

PREFIX ?= /usr/local
DESTDIR ?=
CC ?= cc
CFLAGS ?= -O2
L2S ?= selfhost/l2s
SEED := selfhost/seed/l2s

BUILD := build
ROOT := $(CURDIR)
SHARE := $(PREFIX)/share/l2
# No version numbers: the commit is the version (--version, libl2.pc, an
# install's COMMIT file).
VERSION := $(shell git rev-parse --short=12 HEAD 2>/dev/null || echo unknown)$(shell git status --porcelain --untracked-files=no 2>/dev/null | grep -q . && echo -dirty)

# (what l2s's library is built from)
L2S_SOURCES := selfhost/libl2s.sl selfhost/l2s.sl selfhost/l2s_ssa.sl selfhost/l2s_ssa_c.sl selfhost/l2s_ssa_fp.sl selfhost/l2s_elf.sl selfhost/l2s_meta.sl selfhost/l2s_kinds.sl selfhost/l2s_structs.sl selfhost/l2s_dwarf.sl selfhost/l2s_overflow.sl selfhost/l2s_header.sl selfhost/l2s_live.sl selfhost/libl2s_live.sl selfhost/libl2s_build.sl

all: $(BUILD)/libl2.a $(BUILD)/libl2.so \
     $(BUILD)/l2fmt $(BUILD)/l2cov $(BUILD)/l2prof $(BUILD)/l2lsp $(BUILD)/l2docs $(BUILD)/lev $(BUILD)/l2db $(BUILD)/l2

$(BUILD):
	mkdir -p $@

# (only when there is none: an l2s there, at its fixed point, is kept;
# tools/build_l2_lib.sh --rebuild or ./build.sh build it again)
$(L2S): | $(SEED)
	bash tools/bootstrap_l2s.sh --seed $(SEED) -o $@

$(BUILD)/libl2s.a $(BUILD)/libl2s.so $(BUILD)/libl2s-live.a &: $(L2S_SOURCES) $(L2S) | $(BUILD)
	L2S=$(abspath $(L2S)) bash tools/build_libl2s.sh

# (optional: the static library with l2_cli)
$(BUILD)/libl2s-full.a: $(L2S_SOURCES) $(L2S) | $(BUILD)
	L2S=$(abspath $(L2S)) bash tools/build_libl2s.sh --full

libl2s-full: $(BUILD)/libl2s-full.a

$(BUILD)/libl2.so: $(BUILD)/libl2s.so
	cp -f $< $@

$(BUILD)/libl2.a: $(BUILD)/libl2s.a
	cp -f $< $@

# The tools are L2 programs, built by l2s.
#
# The formatter (`l2 fmt`), a program written in L2.
$(BUILD)/l2fmt: tools/l2fmt.sl libs/l2fmt.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/l2fmt.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/l2cov: tools/l2cov.sl libs/l2cov.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/l2cov.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/l2prof: tools/l2prof.sl libs/l2prof.sl libs/elf.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/l2prof.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

# The debugger (`l2 db`), on libs/elf.sl.
$(BUILD)/l2db: tools/l2db.sl libs/elf.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/l2db.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/l2: tools/l2.sl libs/l2editor.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/l2.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

# The migration tool (token-precise rewrites of L2 source for a change of
# the syntax: else-if chains as elif, from l2s's --chain-report).
$(BUILD)/l2migrate: tools/migrate.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/migrate.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/l2lsp: tools/l2lsp.sl libs/l2lsp.sl libs/lsp.sl libs/l2fmt.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/l2lsp.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

# The documentation explorer (`l2 docs`), on the TUI library libs/tui.sl.
$(BUILD)/l2docs: tools/l2docs.sl libs/tui.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/l2docs.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

# The editor (`l2 lev`), on libs/text.sl, libs/tui.sl, evloop.sl and libs/l2lsp.sl,
# with l2s's eval (build/libl2.a, which its flags pragma links) for scripts.
$(BUILD)/lev: tools/lev.sl libs/text.sl libs/tui.sl libs/tui_ev.sl libs/l2lsp.sl libs/l2fmt.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S) $(BUILD)/libl2.a
	$(L2S) tools/lev.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

# The installed build's eval library takes the stdlib from $(SHARE),
# compiled in: the stamp holds it and changes with PREFIX, so another
# prefix rebuilds it.
$(BUILD)/install/share.stamp: FORCE
	@mkdir -p $(BUILD)/install
	@echo '$(SHARE)' | cmp -s - $@ || echo '$(SHARE)' > $@

$(BUILD)/install/libl2s.a $(BUILD)/install/libl2s.so $(BUILD)/install/libl2s-live.a &: $(L2S_SOURCES) $(L2S) $(BUILD)/install/share.stamp
	L2S=$(abspath $(L2S)) L2S_OUT=$(abspath $(BUILD)/install) L2S_ROOT='$(SHARE)' bash tools/build_libl2s.sh

$(BUILD)/install/libl2.so: $(BUILD)/install/libl2s.so
	cp -f $< $@

$(BUILD)/install/libl2.a: $(BUILD)/install/libl2s.a
	cp -f $< $@

$(BUILD)/install/libl2.pc: $(BUILD)/install/share.stamp
	mkdir -p $(BUILD)/install
	printf '%s\n' "prefix=$(PREFIX)" 'libdir=$${prefix}/lib' 'includedir=$${prefix}/include' '' \
	    'Name: libl2' 'Description: the L2 compiler, compile-time VM and eval runtime' 'Version: $(VERSION)' \
	    'Libs: -L$${libdir} -ll2 -ldl' 'Cflags: -I$${includedir}' > $@

$(BUILD)/gen_man: tools/gen_man.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/gen_man.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

# (the pages from selfhost/l2s --help and build/l2 --help)
man: $(BUILD)/gen_man $(BUILD)/l2 $(L2S)
	$(BUILD)/gen_man $(BUILD)/man

# (the corpus through tools/l2test.sl, the runner written in L2)
test: all
	bash tools/l2tests/run.sh tools/l2test.sl -- --compiler $(L2S)

matrix:
	$(MAKE) all $(BUILD)/l2matrix
	$(BUILD)/l2matrix $(MATRIX_ARGS)

# (the compile-time and runtime benchmarks, and their history)
$(BUILD)/bench_compile: tools/bench_compile.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/bench_compile.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/bench_runtime: tools/bench_runtime.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/bench_runtime.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/bench_history: tools/bench_history.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/bench_history.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/l2matrix: tools/matrix.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/matrix.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

# (whether two trees or compilers write the same assembly: tools/asm_same.sl)
$(BUILD)/asm_same: tools/asm_same.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/asm_same.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

install: $(L2S) $(BUILD)/install/libl2.a $(BUILD)/install/libl2.so $(BUILD)/install/libl2s-live.a $(BUILD)/install/libl2.pc man \
         $(BUILD)/l2fmt $(BUILD)/l2cov $(BUILD)/l2prof $(BUILD)/l2lsp $(BUILD)/l2docs $(BUILD)/lev $(BUILD)/l2db $(BUILD)/l2
	install -d $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/lib/pkgconfig $(DESTDIR)$(PREFIX)/include \
	    $(DESTDIR)$(PREFIX)/share/man/man1 $(DESTDIR)$(SHARE)
	install -m 644 $(BUILD)/install/libl2.a $(DESTDIR)$(PREFIX)/lib/libl2.a
	install -m 755 $(BUILD)/install/libl2.so $(DESTDIR)$(PREFIX)/lib/libl2.so
	install -m 644 $(BUILD)/install/libl2.pc $(DESTDIR)$(PREFIX)/lib/pkgconfig/libl2.pc
	install -m 644 libs/l2.h $(DESTDIR)$(PREFIX)/include/l2.h
	install -m 644 $(BUILD)/man/man1/l2s.1 $(BUILD)/man/man1/l2.1 $(DESTDIR)$(PREFIX)/share/man/man1/
	cp -r stdlib libs $(DESTDIR)$(SHARE)/
	rm -rf $(DESTDIR)$(SHARE)/editors
	cp -r editors $(DESTDIR)$(SHARE)/
	install -m 755 $(BUILD)/l2 $(DESTDIR)$(SHARE)/l2
	# (l2s finds its stdlib by looking up from its executable: beside it, in SHARE)
	install -m 755 $(L2S) $(DESTDIR)$(SHARE)/l2s
	echo '$(VERSION)' > $(DESTDIR)$(SHARE)/COMMIT
	# (what --live, eval.sl and l2build.sl link: l2s looks for them in
	# build/ beside its stdlib)
	install -d $(DESTDIR)$(SHARE)/build
	ln -sf ../../../lib/libl2.a $(DESTDIR)$(SHARE)/build/libl2s.a
	ln -sf ../../../lib/libl2.so $(DESTDIR)$(SHARE)/build/libl2s.so
	install -m 644 $(BUILD)/install/libl2s-live.a $(DESTDIR)$(SHARE)/build/libl2s-live.a
	install -d $(DESTDIR)$(SHARE)/tools
	install -m 755 $(BUILD)/l2fmt $(DESTDIR)$(SHARE)/tools/l2fmt
	install -m 755 $(BUILD)/l2cov $(DESTDIR)$(SHARE)/tools/l2cov
	install -m 755 $(BUILD)/l2prof $(DESTDIR)$(SHARE)/tools/l2prof
	install -m 755 $(BUILD)/l2lsp $(DESTDIR)$(SHARE)/tools/l2lsp
	install -m 755 $(BUILD)/l2docs $(DESTDIR)$(SHARE)/tools/l2docs
	install -m 755 $(BUILD)/lev $(DESTDIR)$(SHARE)/tools/lev
	install -m 755 $(BUILD)/l2db $(DESTDIR)$(SHARE)/tools/l2db
	install -d $(DESTDIR)$(SHARE)/docs
	install -m 644 docs/reference.md docs/compile_time_reference.txt docs/faq.txt docs/philosophy.txt \
	    $(DESTDIR)$(SHARE)/docs/
	install -m 644 LICENSE $(DESTDIR)$(SHARE)/LICENSE
	ln -sf $(SHARE)/l2 $(DESTDIR)$(PREFIX)/bin/l2
	ln -sf $(SHARE)/l2s $(DESTDIR)$(PREFIX)/bin/l2s

uninstall:
	rm -f $(DESTDIR)$(PREFIX)/bin/l2c $(DESTDIR)$(PREFIX)/bin/l2 $(DESTDIR)$(PREFIX)/bin/l2s $(DESTDIR)$(PREFIX)/lib/libl2.a \
	    $(DESTDIR)$(PREFIX)/lib/libl2.so $(DESTDIR)$(PREFIX)/lib/pkgconfig/libl2.pc \
	    $(DESTDIR)$(PREFIX)/include/l2.h $(DESTDIR)$(PREFIX)/share/man/man1/l2c.1 \
	    $(DESTDIR)$(PREFIX)/share/man/man1/l2s.1 $(DESTDIR)$(PREFIX)/share/man/man1/l2.1
	rm -rf $(DESTDIR)$(SHARE)

clean:
	rm -rf $(BUILD)/l2_shared.o $(BUILD)/l2_static.o $(BUILD)/install $(BUILD)/asan $(BUILD)/man

# ---------------------------------------------------------------------------
# main.c's compiler and library, retired: built only when asked for (make
# l2c, make asan, make warnings, make build/sanitize_sweep).

l2c: $(BUILD)/l2c $(BUILD)/libl2c.a $(BUILD)/libl2c.so

$(BUILD)/l2_shared.o: main.c | $(BUILD)
	$(CC) $(CFLAGS) -fPIC -DL2_AS_LIBRARY -DL2_SOURCE_ROOT=\"$(ROOT)\" -c main.c -o $@

$(BUILD)/l2_static.o: main.c | $(BUILD)
	$(CC) $(CFLAGS) -DL2_SOURCE_ROOT=\"$(ROOT)\" -c main.c -o $@

$(BUILD)/libl2c.so: $(BUILD)/l2_shared.o
	$(CC) -shared -o $@ $< -ldl

$(BUILD)/libl2c.a: $(BUILD)/l2_static.o
	rm -f $@
	ar rcs $@ $<

$(BUILD)/l2c: tools/l2c_main.c $(BUILD)/l2_shared.o
	$(CC) $(CFLAGS) -rdynamic -o $@ tools/l2c_main.c $(BUILD)/l2_shared.o -ldl -lm

asan: | $(BUILD)
	mkdir -p $(BUILD)/asan
	$(CC) -O1 -g -fno-omit-frame-pointer -fsanitize=address,undefined -fPIC -DL2_AS_LIBRARY \
	    -DL2_SOURCE_ROOT=\"$(ROOT)\" -c main.c -o $(BUILD)/asan/l2_shared.o
	$(CC) -O1 -g -fsanitize=address,undefined -rdynamic -o $(BUILD)/asan/l2c tools/l2c_main.c \
	    $(BUILD)/asan/l2_shared.o -ldl -lm

warnings:
	$(CC) -O2 -Wall -Wextra -Werror -fsyntax-only main.c
	$(CC) -O2 -Wall -Wextra -Werror -fsyntax-only -DL2_AS_LIBRARY main.c
	$(CC) -O2 -Wall -Wextra -Werror -fsyntax-only -fPIC -DL2_AS_LIBRARY main.c
	$(CC) -O2 -Wall -Wextra -Werror -fsyntax-only tools/l2c_main.c

# (the sanitizer sweep: make asan's build/asan/l2c over every test program)
$(BUILD)/sanitize_sweep: tools/sanitize_sweep.sl $(wildcard stdlib/*.sl stdlib/plugins/*.sl stdlib/meta/*.sl) $(L2S)
	$(L2S) tools/sanitize_sweep.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

FORCE:

.PHONY: all libl2s-full l2c man asan warnings test matrix install uninstall clean FORCE
