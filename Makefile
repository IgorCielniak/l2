# make's names for ./build.sh, which builds, tests and installs L2 (build.sl
# has its targets and options: ./build.sh --help), and what main.c's retired
# compiler, l2c, needs, which is built here alone.
#
#   make, make install PREFIX=..., make matrix MATRIX_ARGS="-j 8", ...
#                              the same as ./build.sh, ./build.sh install PREFIX=...,
#                              ./build.sh matrix -- -j 8
#   make l2c                   build/l2c, build/libl2c.a and build/libl2c.so (a C compiler)
#   make asan                  build/asan/l2c with AddressSanitizer and UBSan
#   make warnings              main.c with -Wall -Wextra -Werror (library, program, PIC)
#   make build/sanitize_sweep  the sanitizer sweep, for build/asan/l2c

CC ?= cc
CFLAGS ?= -O2
BUILD := build
ROOT := $(CURDIR)

all bench libl2s-full man test install uninstall clean:
	./build.sh $@

matrix:
	./build.sh matrix -- $(MATRIX_ARGS)

$(BUILD):
	mkdir -p $@

# ---------------------------------------------------------------------------
# main.c's compiler and library, retired: built only when asked for.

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
$(BUILD)/sanitize_sweep: tools/sanitize_sweep.sl FORCE
	./build.sh l2s
	selfhost/l2s tools/sanitize_sweep.sl --no-cache --temp-dir $(BUILD)/tools -o $@ >/dev/null

Makefile: ;

FORCE:

.PHONY: all bench libl2s-full man test matrix install uninstall clean l2c asan warnings FORCE
