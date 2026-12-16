#!/usr/bin/env python3
"""l2prof: the profile of an L2 program built with --profile.

    l2prof.py PROGRAM [SAMPLES]       the words the program spent its time in
                                      (SAMPLES: l2prof.out by default)
    options:
      --top N                         the N busiest words (default 20)
      --lines                         also the busiest source lines (a --debug build)
      --callers WORD                  the words WORD was called from, by the time
                                      spent in WORD and its callees (repeatable)
      --callees WORD                  the words WORD called, likewise (repeatable)
      --chains                        for each of the --top busiest words, its most
                                      common callers' chains (WORD <- CALLER <- ...)
      --depth N                       the callers --chains shows (default 4)
      --tree                          the call tree from main down, each word with
                                      the time spent in it and its callees
      --min PERCENT                   the least share of the samples --tree shows,
                                      and that --hot takes (default 1 for --tree,
                                      2 for --hot)
      --collapsed FILE                write the samples' call chains as collapsed
                                      stacks (root;...;word COUNT), the input of
                                      flame graph tools (flamegraph.pl, speedscope)
      --hot FILE                      write the words with at least --min percent of
                                      the samples to FILE, for --hot-words (profile-guided
                                      inlining)

A program built with --profile writes, every millisecond of its CPU time, a
sample to l2prof.out in its working directory: the address it runs at and
the return addresses of the words it is in (l2c and l2s builds; the
compiler emits a table of how far rsp is from the return address at each
point of the code, and the profiler walks the stack with it, up to 64
words deep).  Each address is counted for the word whose code holds it
(inlined words count for the word they were inlined into); the runtime's
own code (_start, the stdlib's assembly) counts under its labels.  A
word's "self" time is the samples taken in its own code, its total time
those taken in it or in a word it called (each sample once, recursion or
not).  A chain the walk could not finish starts at "[unknown]" in --tree and
--collapsed (code whose frame is not known: a C function's, a coroutine's
switch), "[deeper]" (past the depth limit) or "[other stack]" (a thread's
or coroutine's own stack).  Profiles of the Python compiler's builds hold the
addresses alone (no callers).  `l2 prof FILE [ARGS]` builds, runs and
reports in one go.
"""

from __future__ import annotations

import bisect
import os
import re
import struct
import subprocess
import sys
from collections import Counter, defaultdict
from pathlib import Path
from typing import Dict, List, Optional, Tuple

_LABEL_ESCAPE = re.compile(r"_([0-9a-f]{2})")

# The first cell of a profile with call chains ("L2PROF\0\2").
MAGIC = struct.unpack("<Q", b"L2PROF\x00\x02")[0]
# Why a sample's chain ends: at the program's start (or where its code
# returns to code outside it), and the walk's stops.
COMPLETE, UNKNOWN_FRAME, DEPTH_LIMIT, OTHER_STACK = 0, 1, 2, 3
# What stands for the callers a chain the walk did not finish lacks.
OUTER = {UNKNOWN_FRAME: "[unknown]", DEPTH_LIMIT: "[deeper]", OTHER_STACK: "[other stack]"}


def word_name(symbol: str) -> str:
    """The source name of a word label (w_NAME, the bytes of NAME's UTF-8
    other than ASCII letters, digits and `_` written _XX), or the symbol
    itself; a register body wr_NAME (l2c -O3) is the word too."""
    if symbol.startswith("wr_"):
        symbol = "w_" + symbol[3:]
    if not symbol.startswith("w_"):
        return symbol
    text = symbol[2:]

    def escaped(at: int) -> Optional[int]:
        match = _LABEL_ESCAPE.match(text, at)
        return int(match.group(1), 16) if match else None

    # (_XX is a byte written so only where it could be: ASCII other than
    # letters, digits and _, or a whole UTF-8 character; ir_address is
    # "ir_address", not "ir" and the byte 0xad)
    out = bytearray()
    at = 0
    while at < len(text):
        byte = escaped(at)
        if byte is not None and byte < 0x80 and not (chr(byte).isalnum() or byte == 0x5F):
            out.append(byte)
            at += 3
            continue
        if byte is not None and byte >= 0xC2:
            sequence, follow = [byte], at + 3
            while len(sequence) < (2 if byte < 0xE0 else 3 if byte < 0xF0 else 4):
                more = escaped(follow)
                if more is None or not 0x80 <= more < 0xC0:
                    break
                sequence.append(more)
                follow += 3
            try:
                bytes(sequence).decode("utf-8")
            except UnicodeDecodeError:
                sequence = []
            if sequence:
                out.extend(sequence)
                at = follow
                continue
        out.extend(text[at].encode("utf-8"))
        at += 1
    return out.decode("utf-8", errors="replace")


def code_symbols(program: str) -> Tuple[List[int], List[str]]:
    """The program's code labels (sorted addresses and names), without
    nasm's local labels (NAME.local, and the profiler's ..@ ones) and the
    compiler's branch labels."""
    result = subprocess.run(["nm", "-n", program], capture_output=True, text=True)
    if result.returncode != 0:
        raise SystemExit(f"l2prof: cannot read the symbols of {program}: {result.stderr.strip()}")
    listing = result.stdout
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


class Profile:
    """The samples of l2prof.out: each a chain of addresses (the address
    the program ran at, then the return addresses, innermost first), and
    why the chain ends."""

    def __init__(self, chains: List[Tuple[int, ...]], ends: List[int], base: Optional[int], walked: bool) -> None:
        self.chains = chains
        self.ends = ends
        self.base = base        # where the program loaded __l2_install_profiler
        self.walked = walked    # chains (a profile without them has one address each)


def read_profile(path: str) -> Profile:
    data = Path(path).read_bytes()
    count = len(data) // 8
    cells = struct.unpack(f"<{count}Q", data[:count * 8])
    if not cells or cells[0] != MAGIC:
        # (the addresses alone: the Python compiler's builds)
        return Profile([(cell,) for cell in cells], [UNKNOWN_FRAME] * len(cells), None, False)
    base = cells[1]
    chains: List[Tuple[int, ...]] = []
    ends: List[int] = []
    at = 3
    while at < len(cells):
        head = cells[at]
        n = head & 0xFFFFFFFF
        if n == 0 or at + 1 + n > len(cells):
            break           # (a sample cut short: the program was killed while writing it)
        chains.append(tuple(cells[at + 1:at + 1 + n]))
        ends.append(head >> 32)
        at += 1 + n
    return Profile(chains, ends, base, True)


def read_samples(path: str) -> List[int]:
    """The address each sample was taken at."""
    return [chain[0] for chain in read_profile(path).chains]


class Symbols:
    def __init__(self, program: str, base: Optional[int]) -> None:
        self.addresses, self.names = code_symbols(program)
        # (a position-independent program runs where it was loaded)
        self.slide = 0
        if base is not None and "__l2_install_profiler" in self.names:
            self.slide = base - self.addresses[self.names.index("__l2_install_profiler")]
        self.cache: Dict[int, str] = {}

    def symbol(self, address: int) -> str:
        found = self.cache.get(address)
        if found is None:
            index = bisect.bisect_right(self.addresses, address - self.slide) - 1
            found = self.names[index] if index >= 0 else "?"
            self.cache[address] = found
        return found

    def words(self, chain: Tuple[int, ...]) -> List[str]:
        """The words of a chain, innermost first: the first address is where
        the program ran, the others return addresses (the call is the byte
        before).  A word's -O3 entry calling its register body is one word."""
        symbols = [self.symbol(address if k == 0 else address - 1) for k, address in enumerate(chain)]
        words: List[str] = []
        for k, symbol in enumerate(symbols):
            if k and symbol.startswith("w_") and symbols[k - 1] == "wr_" + symbol[2:]:
                continue
            words.append(word_name(symbol))
        return words


def profile(program: str, samples: List[int]) -> Counter:
    symbols = Symbols(program, None)
    counts: Counter = Counter()
    for address in samples:
        counts[word_name(symbols.symbol(address))] += 1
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


def percent(count: int, total: int) -> float:
    return 100.0 * count / total if total else 0.0


def related(stacks: List[List[str]], ends: List[int], word: str, step: int) -> Tuple[Counter, int]:
    """The words a word was called from (step 1) or called (step -1): per
    sample, each one once (recursion of the word itself left out), and the
    samples the word is in.  A caller the walk did not reach is [unknown]
    (or [deeper], [other stack]), the time in the word's own code (step -1)
    (self)."""
    counts: Counter = Counter()
    within = 0
    for words, end in zip(stacks, ends):
        if word not in words:
            continue
        within += 1
        seen = set()
        for k, name in enumerate(words):
            if name != word:
                continue
            j = k + step
            if j < 0:
                other = "(self)"
            elif j >= len(words):
                other = "(root)" if end == COMPLETE else OUTER[end]
            else:
                other = words[j]
            if other != word:
                seen.add(other)
        counts.update(seen)
    return counts, within


def rooted(words: List[str], end: int) -> List[str]:
    """A chain outermost first, [unknown] (or [deeper], [other stack])
    before one the walk did not finish."""
    path = list(reversed(words))
    return path if end == COMPLETE else [OUTER[end], *path]


def print_tree(stacks: List[List[str]], ends: List[int], total: int, minimum: float) -> None:
    tree: dict = {}
    for words, end in zip(stacks, ends):
        node = tree
        for name in rooted(words, end):
            entry = node.setdefault(name, [0, {}])
            entry[0] += 1
            node = entry[1]

    def show(node: dict, indent: int) -> None:
        for name, (count, children) in sorted(node.items(), key=lambda item: -item[1][0]):
            if percent(count, total) < minimum:
                continue
            print(f"{percent(count, total):6.2f} {count:8d}  {'  ' * indent}{name}")
            show(children, indent + 1)

    print(f"{'total%':>6} {'samples':>8}  call tree (at least {minimum:g}%)")
    show(tree, 0)


def main(argv: List[str]) -> int:
    top = 20
    hot: Optional[str] = None
    minimum: Optional[float] = None
    lines = False
    callers: List[str] = []
    callees: List[str] = []
    chains = False
    depth = 4
    tree = False
    collapsed: Optional[str] = None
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
        elif arg == "--callers":
            callers.append(args.pop(0))
        elif arg == "--callees":
            callees.append(args.pop(0))
        elif arg == "--chains":
            chains = True
        elif arg == "--depth":
            depth = int(args.pop(0))
        elif arg == "--tree":
            tree = True
        elif arg == "--collapsed":
            collapsed = args.pop(0)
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
    if not os.path.isfile(program):
        print(f"l2prof: no program {program} (give the executable the profile was taken of)", file=sys.stderr)
        return 2
    if not os.path.isfile(samples_path):
        print(f"l2prof: no profile {samples_path} (run a --profile build first)", file=sys.stderr)
        return 2
    recorded = read_profile(samples_path)
    if not recorded.chains:
        print(f"l2prof: no samples in {samples_path} (did the program run for at least a millisecond of CPU time?)")
        return 1
    symbols = Symbols(program, recorded.base)
    stacks = [symbols.words(chain) for chain in recorded.chains]
    ends = recorded.ends
    total = len(stacks)
    counts: Counter = Counter(words[0] for words in stacks)
    inclusive: Counter = Counter()
    for words in stacks:
        inclusive.update(set(words))
    if recorded.walked:
        whole = sum(1 for end in ends if end == COMPLETE)
        print(f"{total} samples ({total} ms of CPU time); {percent(whole, total):.1f}% with their whole call chain")
    else:
        print(f"{total} samples ({total} ms of CPU time)")
    busiest = counts.most_common(top)
    width = max((len(name) for name, _ in busiest), default=4)
    print(f"{'%':>6} {'samples':>8}  {'word':<{width}}" + ("  total%" if recorded.walked else ""))
    for name, count in busiest:
        row = f"{percent(count, total):6.2f} {count:8d}  {name:<{width}}"
        print(row + f"  {percent(inclusive[name], total):6.2f}" if recorded.walked else row)
    if recorded.walked and (top > 0):
        print()
        print(f"{'total%':>6} {'samples':>8}  word (in it or its callees)")
        for name, count in sorted(inclusive.items(), key=lambda item: (-item[1], item[0]))[:top]:
            print(f"{percent(count, total):6.2f} {count:8d}  {name}")
    for title, words, step in [("callers", w, 1) for w in callers] + [("callees", w, -1) for w in callees]:
        found, within = related(stacks, ends, words, step)
        print()
        if not within:
            print(f"{title} of {words}: no samples in it")
            continue
        print(f"{title} of {words} ({percent(counts[words], total):.2f}% of the samples in it, "
              f"{percent(within, total):.2f}% with its callees)")
        print(f"{'%':>6} {'of all':>7} {'samples':>8}  {title[:-1]}")
        for name, count in found.most_common(top):
            print(f"{percent(count, within):6.2f} {percent(count, total):7.2f} {count:8d}  {name}")
    if chains:
        for name, count in busiest:
            paths: Counter = Counter()
            for words, end in zip(stacks, ends):
                if words[0] != name:
                    continue
                path = words[:depth + 1]
                if len(words) <= depth:
                    path = path + ([] if end == COMPLETE else [OUTER[end]])
                paths[" <- ".join(path)] += 1
            print()
            print(f"{name}: {percent(count, total):.2f}% of the samples, by its callers")
            for path, n in paths.most_common(5):
                print(f"{percent(n, count):6.2f} {n:8d}  {path}")
    if tree:
        print()
        print_tree(stacks, ends, total, 1.0 if minimum is None else minimum)
    if collapsed is not None:
        folded: Counter = Counter(";".join(rooted(words, end)) for words, end in zip(stacks, ends))
        Path(collapsed).write_text("".join(f"{path} {n}\n" for path, n in sorted(folded.items())))
        print(f"wrote {len(folded)} call chain{'s' if len(folded) != 1 else ''} to {collapsed}")
    if lines:
        print()
        print(f"{'%':>6} {'samples':>8}  source line")
        firsts = [chain[0] - symbols.slide for chain in recorded.chains]
        for where, count in source_lines(program, firsts).most_common(top):
            print(f"{percent(count, total):6.2f} {count:8d}  {where}")
    if hot is not None:
        floor = 2.0 if minimum is None else minimum
        chosen = [name for name, count in counts.most_common()
                  if percent(count, total) >= floor and not name.startswith(("_", "__"))]
        Path(hot).write_text("".join(f"{name}\n" for name in chosen))
        print(f"wrote {len(chosen)} hot word{'s' if len(chosen) != 1 else ''} to {hot}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
