#!/usr/bin/env python3
"""Neutralise absolute build paths baked into *third-party prebuilt* binaries.

    scrub_paths.py --prefix REGEX [--prefix REGEX ...] FILE...

Each match of a prefix regex (ASCII and UTF-16LE) is overwritten in place with a
same-length run of "./" so the remaining relative path stays readable and no
offset in the file changes (e.g. C:/Users/x/src/lib/a.c -> ./././././lib/a.c).
Use it only for prebuilt binaries we cannot rebuild; our own code and the
dependencies we build use compiler path maps instead (see README.md).
"""
import argparse, re, sys

def filler(n):
    s = "./" * (n // 2)
    return s + ("/" if n % 2 else "")

def scrub(data, rx):
    count = 0
    out = bytearray(data)
    for m in re.finditer(rx.encode("ascii"), data):
        out[m.start():m.end()] = filler(m.end() - m.start()).encode("ascii"); count += 1
    # UTF-16LE: match on the even-byte projection of wide strings
    wide = re.compile(b"(?:[\x20-\x7e]\x00){6,}")
    for w in wide.finditer(bytes(out)):
        text = w.group().decode("utf-16le")
        new, n = re.subn(rx, lambda m: filler(len(m.group())), text)
        if n:
            out[w.start():w.end()] = new.encode("utf-16le"); count += n
    return bytes(out), count

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--prefix", action="append", required=True)
    ap.add_argument("files", nargs="+")
    a = ap.parse_args()
    for f in a.files:
        data = open(f, "rb").read()
        total = 0
        for rx in a.prefix:
            data, n = scrub(data, rx); total += n
        if total:
            open(f, "wb").write(data)
        print(f"{total:5d}  {f}")

if __name__ == "__main__":
    sys.exit(main())
