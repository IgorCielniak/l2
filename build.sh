#!/bin/sh
# Builds l2s, the libraries and the tools (build.sl has the targets and the
# options): ./build.sh [-f] [-j N] [TARGET...], ./build.sh --help.
cd "$(dirname "$0")" || exit 1
L2S=selfhost/l2s; [ -x "$L2S" ] || L2S=selfhost/seed/l2s
# (the seed may know less of kinds than the stdlib does)
exec "$L2S" --build . -W no-kinds -- "$@"
