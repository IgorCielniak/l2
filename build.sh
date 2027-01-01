#!/bin/sh
# Builds l2s, the libraries and the tools (build.sl has the targets and the
# options): ./build.sh [-f] [-j N] [TARGET...], ./build.sh --help.
cd "$(dirname "$0")" || exit 1
# (this tree's library, also where another compiler is installed)
unset L2_ROOT
# (an l2s from before the seed was renewed may not read the stdlib of today)
L2S=selfhost/l2s; SEED=selfhost/seed/l2s
if [ ! -x "$L2S" ] || [ "$SEED" -nt "$L2S" ]; then L2S=$SEED; fi
# (the seed may know less of kinds than the stdlib does)
exec "$L2S" --build . -W no-kinds -- "$@"
