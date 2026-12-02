#!/usr/bin/env python3
"""l2prof: the profile of an L2 program built with --profile.

    l2prof.py PROGRAM [SAMPLES]       the words the program spent its time in
                                      (SAMPLES: l2prof.out by default)
    options:
      --top N                         the N busiest words (default 20)
      --lines                         also the busiest source lines (a --debug build)
      --hot FILE                      write the words with at least --min percent of
                                      the samples to FILE, for --hot-words (profile-guided
                                      inlining)
      --min PERCENT                   the threshold of --hot (default 2)

A program built with --profile writes, every millisecond of its CPU time,
the address it runs at to l2prof.out in its working directory.  Each address
is counted for the word whose code holds it (inlined words count for the
word they were inlined into); the runtime's own code (_start, the stdlib's
assembly) counts under its labels.  `l2 prof FILE [ARGS]` builds, runs and
reports in one go.
"""

from __future__ import annotations

import bisect
import re
import struct
import subprocess
import sys
from collections import Counter
from pathlib import Path
from typing import Dict, List, Optional, Tuple

_LABEL_ESCAPE = re.compile(rb"_([0-9a-f]{2})")


def word_name(symbol: str) -> str:
    """The source name of a word label (w_NAME, the bytes of NAME's UTF-8
    other than ASCII letters, digits and `_` written _XX), or the symbol
    itself; a register body wr_NAME (l2c -O3) is the word too."""
    if symbol.startswith("wr_"):
        symbol = "w_" + symbol[3:]
    if not symbol.startswith("w_"):
        return symbol

    def unescape(match: "re.Match[bytes]") -> bytes:
        byte = int(match.group(1), 16)
        return match.group(0) if byte < 0x80 and (chr(byte).isalnum() or byte == 0x5F) else bytes([byte])

    return _LABEL_ESCAPE.sub(unescape, symbol[2:].encode("utf-8")).decode("utf-8", errors="replace")


def code_symbols(program: str) -> Tuple[List[int], List[str]]:
    """The program's code labels (sorted addresses and names), without
    nasm's local labels (NAME.local) and the compiler's branch labels."""
    listing = subprocess.run(["nm", "-n", program], capture_output=True, text=True, check=True).stdout
    addresses: List[int] = []
    names: List[str] = []
    for line in listing.splitlines():
        parts = line.split()
        if len(parts) != 3 or parts[1] not in "tT":
            continue
        name = parts[2]
        if "." in name or name.startswith(("L_", "l2cb_")):
            continue
        addresses.append(int(parts[0], 16))
        names.append(name)
    return addresses, names


def read_samples(path: str) -> List[int]:
    data = Path(path).read_bytes()
    count = len(data) // 8
    return list(struct.unpack(f"<{count}Q", data[:count * 8]))


def profile(program: str, samples: List[int]) -> Counter:
    addresses, names = code_symbols(program)
    counts: Counter = Counter()
    for address in samples:
        index = bisect.bisect_right(addresses, address) - 1
        counts[word_name(names[index]) if index >= 0 else "?"] += 1
    return counts


def source_lines(program: str, samples: List[int]) -> Counter:
    """Samples per source line (addr2line over a --debug build)."""
    distinct = sorted(set(samples))
    if not distinct:
        return Counter()
    proc = subprocess.run(["addr2line", "-e", program, *[hex(a) for a in distinct]], capture_output=True, text=True)
    where: Dict[int, str] = dict(zip(distinct, proc.stdout.splitlines()))
    counts: Counter = Counter()
    for address in samples:
        counts[where.get(address, "??:0")] += 1
    return counts


def main(argv: List[str]) -> int:
    top = 20
    hot: Optional[str] = None
    minimum = 2.0
    lines = False
    positional: List[str] = []
    args = list(argv)
    while args:
        arg = args.pop(0)
        if arg == "--top":
            top = int(args.pop(0))
        elif arg == "--hot":
            hot = args.pop(0)
        elif arg == "--min":
            minimum = float(args.pop(0))
        elif arg == "--lines":
            lines = True
        elif arg in ("-h", "--help"):
            print(__doc__.strip())
            return 0
        else:
            positional.append(arg)
    if not positional:
        print(__doc__.strip())
        return 2
    program = positional[0]
    samples_path = positional[1] if len(positional) > 1 else "l2prof.out"
    samples = read_samples(samples_path)
    if not samples:
        print(f"l2prof: no samples in {samples_path} (did the program run for at least a millisecond of CPU time?)")
        return 1
    counts = profile(program, samples)
    total = len(samples)
    print(f"{total} samples ({total} ms of CPU time)")
    print(f"{'%':>6} {'samples':>8}  word")
    for name, count in counts.most_common(top):
        print(f"{100.0 * count / total:6.2f} {count:8d}  {name}")
    if lines:
        print()
        print(f"{'%':>6} {'samples':>8}  source line")
        for where, count in source_lines(program, samples).most_common(top):
            print(f"{100.0 * count / total:6.2f} {count:8d}  {where}")
    if hot is not None:
        chosen = [name for name, count in counts.most_common()
                  if 100.0 * count / total >= minimum and not name.startswith(("_", "__"))]
        Path(hot).write_text("".join(f"{name}\n" for name in chosen))
        print(f"wrote {len(chosen)} hot word{'s' if len(chosen) != 1 else ''} to {hot}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
