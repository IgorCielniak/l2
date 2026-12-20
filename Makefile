# L2: build, test and install.
#
#   make                       build/l2c, build/libl2.a, build/libl2.so (and libl2c, main.c's)
#   make L2_LIB_FROM=main.c    the same, libl2 main.c's instead of l2s's
#   make libl2s-l2             build/libl2s-l2.a: l2s's library for L2 programs only, without
#                              the C API (L2S_LIB=build/libl2s-l2.a makes l2s link it for eval.sl)
#   make test                  the corpus through tools/l2test.sl with l2c
#   make matrix                every suite (build/l2matrix, tools/matrix.sl; MATRIX_ARGS="--target l2s"
#                              for l2s's, "-j 8", "--only TEXT", "--list"; keystone built
#                              first when tools/vendor/libkeystone.a is missing)
#   make man                   build/man/man1/l2c.1 and l2.1
#   make asan                  build/asan/l2c with AddressSanitizer and UBSan
#   make warnings              main.c with -Wall -Wextra -Werror (library, program, PIC)
#   make install [PREFIX=/usr/local] [DESTDIR=]
#   make uninstall [PREFIX=/usr/local]
#
# An install puts l2c and l2 in PREFIX/bin, the libraries in PREFIX/lib (with
# pkgconfig/libl2.pc), l2.h in PREFIX/include, the man pages in
# PREFIX/share/man/man1, and the stdlib, l2s, the tools, the texts the
# documentation explorer shows (docs/, LICENSE) and the vendored keystone
# in PREFIX/share/l2, where the installed compilers look.
#
# libl2 is l2s's library (selfhost/libl2s.sl, built by selfhost/l2s with
# tools/build_libl2s.sh: build/libl2s.a and .so), or with
# L2_LIB_FROM=main.c main.c's (build/libl2c.a and .so, always built);
# build/libl2.a and .so are copies of the one chosen.  Without
# selfhost/l2s, l2c builds it from selfhost/l2s.sl first.

PREFIX ?= /usr/local
DESTDIR ?=
CC ?= cc
CFLAGS ?= -O2
L2_LIB_FROM ?= l2s
L2S ?= selfhost/l2s

BUILD := build
ROOT := $(CURDIR)
SHARE := $(PREFIX)/share/l2
# No version numbers: the commit is the version (--version, libl2.pc, an
# install's COMMIT file).
VERSION := $(shell git rev-parse --short=12 HEAD 2>/dev/null || echo unknown)$(shell git status --porcelain --untracked-files=no 2>/dev/null | grep -q . && echo -dirty)

# Keystone linked into l2c when tools/build_keystone_static.sh has built
# it (the ks_* functions pulled in by name: main.c refers to them weakly,
# and libl2 loads libkeystone.so instead).
KS_STATIC := $(wildcard tools/vendor/libkeystone.a)
KS_UNDEF := -Wl,-u,ks_open,-u,ks_close,-u,ks_asm,-u,ks_free,-u,ks_errno,-u,ks_strerror,-u,ks_option
KS_LINK := $(if $(KS_STATIC),$(KS_UNDEF) $(KS_STATIC) -lstdc++)

ifeq ($(L2_LIB_FROM),l2s)
LIBL2_STEM := libl2s
else ifeq ($(L2_LIB_FROM),main.c)
LIBL2_STEM := libl2c
else
$(error L2_LIB_FROM must be l2s or main.c, not '$(L2_LIB_FROM)')
endif
# (what l2s's library is built from)
L2S_SOURCES := selfhost/libl2s.sl selfhost/l2s.sl selfhost/l2s_ssa.sl selfhost/l2s_ssa_c.sl

all: $(BUILD)/l2c $(BUILD)/libl2.a $(BUILD)/libl2.so $(BUILD)/libl2c.a $(BUILD)/libl2c.so \
     $(BUILD)/l2fmt $(BUILD)/l2cov $(BUILD)/l2prof $(BUILD)/l2lsp $(BUILD)/l2docs $(BUILD)/lev $(BUILD)/l2db $(BUILD)/l2

$(BUILD):
	mkdir -p $@

$(BUILD)/l2_shared.o: main.c | $(BUILD)
	$(CC) $(CFLAGS) -fPIC -DL2_AS_LIBRARY -DL2_SOURCE_ROOT=\"$(ROOT)\" -c main.c -o $@

$(BUILD)/l2_static.o: main.c | $(BUILD)
	$(CC) $(CFLAGS) -DL2_SOURCE_ROOT=\"$(ROOT)\" -c main.c -o $@

$(BUILD)/libl2c.so: $(BUILD)/l2_shared.o
	$(CC) -shared -o $@ $< -ldl

$(BUILD)/libl2c.a: $(BUILD)/l2_static.o
	rm -f $@
	ar rcs $@ $<

# (only when there is none: an l2s there, built by itself, is kept)
$(L2S): | $(BUILD)/l2c
	$(BUILD)/l2c selfhost/l2s.sl -O3 -o $@

$(BUILD)/libl2s.a $(BUILD)/libl2s.so &: $(L2S_SOURCES) $(L2S) | $(BUILD)
	L2S=$(abspath $(L2S)) bash tools/build_libl2s.sh

# (optional: the library without its C API, for L2 programs)
$(BUILD)/libl2s-l2.a: $(L2S_SOURCES) $(L2S) | $(BUILD)
	L2S=$(abspath $(L2S)) bash tools/build_libl2s.sh --l2-only

libl2s-l2: $(BUILD)/libl2s-l2.a

# The library libl2 is made from: another choice copies the other one.
$(BUILD)/libl2.from: FORCE | $(BUILD)
	@echo '$(L2_LIB_FROM)' | cmp -s - $@ || echo '$(L2_LIB_FROM)' > $@

$(BUILD)/libl2.so: $(BUILD)/$(LIBL2_STEM).so $(BUILD)/libl2.from
	cp -f $< $@

$(BUILD)/libl2.a: $(BUILD)/$(LIBL2_STEM).a $(BUILD)/libl2.from
	cp -f $< $@

$(BUILD)/l2c: tools/l2c_main.c $(BUILD)/l2_shared.o $(KS_STATIC)
	$(CC) $(CFLAGS) -rdynamic -o $@ tools/l2c_main.c $(BUILD)/l2_shared.o $(KS_LINK) -ldl -lm

# The tools are L2 programs, built by l2s (the main compiler; l2c builds
# l2s when there is none).
#
# The formatter (`l2 fmt`), a program written in L2.
$(BUILD)/l2fmt: tools/l2fmt.sl libs/l2fmt.sl $(wildcard stdlib/*.sl) $(L2S)
	$(L2S) tools/l2fmt.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/l2cov: tools/l2cov.sl libs/l2cov.sl $(wildcard stdlib/*.sl) $(L2S)
	$(L2S) tools/l2cov.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/l2prof: tools/l2prof.sl libs/l2prof.sl libs/elf.sl $(wildcard stdlib/*.sl) $(L2S)
	$(L2S) tools/l2prof.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

# The debugger (`l2 db`), on libs/elf.sl.
$(BUILD)/l2db: tools/l2db.sl libs/elf.sl $(wildcard stdlib/*.sl) $(L2S)
	$(L2S) tools/l2db.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/l2: tools/l2.sl $(wildcard stdlib/*.sl) $(L2S)
	$(L2S) tools/l2.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/l2lsp: tools/l2lsp.sl libs/l2lsp.sl libs/lsp.sl libs/l2fmt.sl $(wildcard stdlib/*.sl) $(L2S)
	$(L2S) tools/l2lsp.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

# The documentation explorer (`l2 docs`), on the TUI library libs/tui.sl.
$(BUILD)/l2docs: tools/l2docs.sl libs/tui.sl $(wildcard stdlib/*.sl) $(L2S)
	$(L2S) tools/l2docs.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

# The editor (`l2 lev`), on libs/text.sl, libs/tui.sl, evloop.sl and libs/l2lsp.sl,
# with l2s's eval (build/libl2.a, which its flags pragma links) for scripts.
$(BUILD)/lev: tools/lev.sl libs/text.sl libs/tui.sl libs/tui_ev.sl libs/l2lsp.sl libs/l2fmt.sl $(wildcard stdlib/*.sl) $(L2S) $(BUILD)/libl2.a
	$(L2S) tools/lev.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

# The installed build looks for the stdlib in $(SHARE), compiled in: the
# stamp holds it and changes with PREFIX, so another prefix rebuilds it.
$(BUILD)/install/share.stamp: FORCE
	@mkdir -p $(BUILD)/install
	@echo '$(SHARE)' | cmp -s - $@ || echo '$(SHARE)' > $@

$(BUILD)/install/l2_shared.o: main.c $(BUILD)/install/share.stamp
	mkdir -p $(BUILD)/install
	$(CC) $(CFLAGS) -fPIC -DL2_AS_LIBRARY -DL2_SOURCE_ROOT=\"$(SHARE)\" -c main.c -o $@

$(BUILD)/install/l2_static.o: main.c $(BUILD)/install/share.stamp
	mkdir -p $(BUILD)/install
	$(CC) $(CFLAGS) -DL2_SOURCE_ROOT=\"$(SHARE)\" -c main.c -o $@

$(BUILD)/install/libl2c.so: $(BUILD)/install/l2_shared.o
	$(CC) -shared -o $@ $< -ldl

$(BUILD)/install/libl2c.a: $(BUILD)/install/l2_static.o
	rm -f $@
	ar rcs $@ $<

$(BUILD)/install/libl2s.a $(BUILD)/install/libl2s.so &: $(L2S_SOURCES) $(L2S) $(BUILD)/install/share.stamp
	L2S=$(abspath $(L2S)) L2S_OUT=$(abspath $(BUILD)/install) L2S_ROOT='$(SHARE)' bash tools/build_libl2s.sh

$(BUILD)/install/libl2.so: $(BUILD)/install/$(LIBL2_STEM).so $(BUILD)/libl2.from
	cp -f $< $@

$(BUILD)/install/libl2.a: $(BUILD)/install/$(LIBL2_STEM).a $(BUILD)/libl2.from
	cp -f $< $@

$(BUILD)/install/l2c: tools/l2c_main.c $(BUILD)/install/l2_shared.o $(KS_STATIC)
	$(CC) $(CFLAGS) -rdynamic -o $@ tools/l2c_main.c $(BUILD)/install/l2_shared.o $(KS_LINK) -ldl -lm

# (l2s finds its stdlib beside it, in SHARE)
$(BUILD)/install/l2s: selfhost/l2s.sl $(wildcard stdlib/*.sl) $(BUILD)/l2c
	@mkdir -p $(BUILD)/install
	$(BUILD)/l2c selfhost/l2s.sl -O3 --no-cache --temp-dir $(BUILD)/install/tmp -o $@ >/dev/null

$(BUILD)/install/libl2.pc: $(BUILD)/install/share.stamp
	mkdir -p $(BUILD)/install
	printf '%s\n' "prefix=$(PREFIX)" 'libdir=$${prefix}/lib' 'includedir=$${prefix}/include' '' \
	    'Name: libl2' 'Description: the L2 compiler, compile-time VM and eval runtime' 'Version: $(VERSION)' \
	    'Libs: -L$${libdir} -ll2 -ldl' 'Cflags: -I$${includedir}' > $@

$(BUILD)/gen_man: tools/gen_man.sl $(wildcard stdlib/*.sl) $(BUILD)/l2c
	$(BUILD)/l2c tools/gen_man.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

# (the pages from build/l2c --help and build/l2 --help)
man: $(BUILD)/gen_man $(BUILD)/l2
	$(BUILD)/gen_man $(BUILD)/man

asan: | $(BUILD)
	mkdir -p $(BUILD)/asan
	$(CC) -O1 -g -fno-omit-frame-pointer -fsanitize=address,undefined -fPIC -DL2_AS_LIBRARY \
	    -DL2_SOURCE_ROOT=\"$(ROOT)\" -c main.c -o $(BUILD)/asan/l2_shared.o
	$(CC) -O1 -g -fsanitize=address,undefined -rdynamic -o $(BUILD)/asan/l2c tools/l2c_main.c \
	    $(BUILD)/asan/l2_shared.o $(KS_LINK) -ldl -lm

warnings:
	$(CC) -O2 -Wall -Wextra -Werror -fsyntax-only main.c
	$(CC) -O2 -Wall -Wextra -Werror -fsyntax-only -DL2_AS_LIBRARY main.c
	$(CC) -O2 -Wall -Wextra -Werror -fsyntax-only -fPIC -DL2_AS_LIBRARY main.c
	$(CC) -O2 -Wall -Wextra -Werror -fsyntax-only tools/l2c_main.c

# (the corpus through tools/l2test.sl, the runner written in L2)
test: all
	bash tools/l2tests/run.sh tools/l2test.sl -- --compiler $(BUILD)/l2c

# (keystone first, as build.sh gets it, when tools/vendor/libkeystone.a is
# missing: the keystone backend's suites and the tests of l2s's helper need
# it; the rest then built by a make that links it into l2c)
matrix:
	@if [ ! -f tools/vendor/libkeystone.a ]; then \
	    echo "[make] tools/vendor/libkeystone.a: fetching and building keystone (once)"; \
	    bash tools/build_keystone_static.sh || { echo "make matrix: building keystone failed (tools/build_keystone_static.sh needs git, network access, a C++ compiler and python3 or cmake and ninja)" >&2; exit 1; }; \
	fi
	$(MAKE) all $(BUILD)/l2matrix
	$(BUILD)/l2matrix $(MATRIX_ARGS)

# (the sanitizer sweep, make asan's build/asan/l2c over every test program,
# and the compile-time and runtime benchmarks)
$(BUILD)/sanitize_sweep: tools/sanitize_sweep.sl $(wildcard stdlib/*.sl) $(BUILD)/l2c
	$(BUILD)/l2c tools/sanitize_sweep.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/bench_compile: tools/bench_compile.sl $(wildcard stdlib/*.sl) $(BUILD)/l2c
	$(BUILD)/l2c tools/bench_compile.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/bench_runtime: tools/bench_runtime.sl $(wildcard stdlib/*.sl) $(BUILD)/l2c
	$(BUILD)/l2c tools/bench_runtime.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

$(BUILD)/l2matrix: tools/matrix.sl $(wildcard stdlib/*.sl) $(BUILD)/l2c
	$(BUILD)/l2c tools/matrix.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

install: $(BUILD)/install/l2c $(BUILD)/install/l2s $(BUILD)/install/libl2.a $(BUILD)/install/libl2.so $(BUILD)/install/libl2.pc man \
         $(BUILD)/l2fmt $(BUILD)/l2cov $(BUILD)/l2prof $(BUILD)/l2lsp $(BUILD)/l2docs $(BUILD)/lev $(BUILD)/l2db $(BUILD)/l2
	install -d $(DESTDIR)$(PREFIX)/bin $(DESTDIR)$(PREFIX)/lib/pkgconfig $(DESTDIR)$(PREFIX)/include \
	    $(DESTDIR)$(PREFIX)/share/man/man1 $(DESTDIR)$(SHARE)
	install -m 755 $(BUILD)/install/l2c $(DESTDIR)$(PREFIX)/bin/l2c
	install -m 644 $(BUILD)/install/libl2.a $(DESTDIR)$(PREFIX)/lib/libl2.a
	install -m 755 $(BUILD)/install/libl2.so $(DESTDIR)$(PREFIX)/lib/libl2.so
	install -m 644 $(BUILD)/install/libl2.pc $(DESTDIR)$(PREFIX)/lib/pkgconfig/libl2.pc
	install -m 644 libs/l2.h $(DESTDIR)$(PREFIX)/include/l2.h
	install -m 644 $(BUILD)/man/man1/l2c.1 $(BUILD)/man/man1/l2.1 $(DESTDIR)$(PREFIX)/share/man/man1/
	cp -r stdlib libs $(DESTDIR)$(SHARE)/
	install -m 755 $(BUILD)/l2 $(DESTDIR)$(SHARE)/l2
	install -m 755 $(BUILD)/install/l2s $(DESTDIR)$(SHARE)/l2s
	echo '$(VERSION)' > $(DESTDIR)$(SHARE)/COMMIT
	install -d $(DESTDIR)$(SHARE)/tools/gdb
	install -m 644 tools/gdb/l2.py $(DESTDIR)$(SHARE)/tools/gdb/l2.py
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
	if [ -f tools/vendor/libkeystone.so ]; then \
	    install -d $(DESTDIR)$(SHARE)/tools/vendor; \
	    install -m 755 tools/vendor/libkeystone.so $(DESTDIR)$(SHARE)/tools/vendor/libkeystone.so; \
	fi

uninstall:
	rm -f $(DESTDIR)$(PREFIX)/bin/l2c $(DESTDIR)$(PREFIX)/bin/l2 $(DESTDIR)$(PREFIX)/bin/l2s $(DESTDIR)$(PREFIX)/lib/libl2.a \
	    $(DESTDIR)$(PREFIX)/lib/libl2.so $(DESTDIR)$(PREFIX)/lib/pkgconfig/libl2.pc \
	    $(DESTDIR)$(PREFIX)/include/l2.h $(DESTDIR)$(PREFIX)/share/man/man1/l2c.1 \
	    $(DESTDIR)$(PREFIX)/share/man/man1/l2.1
	rm -rf $(DESTDIR)$(SHARE)

clean:
	rm -rf $(BUILD)/l2_shared.o $(BUILD)/l2_static.o $(BUILD)/install $(BUILD)/asan $(BUILD)/man

FORCE:

.PHONY: all libl2s-l2 man asan warnings test matrix install uninstall clean FORCE
