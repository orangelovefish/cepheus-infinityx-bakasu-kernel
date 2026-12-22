#!/usr/bin/env python3
"""Compare the ikconfig extracted from the built Image.gz with the
kernel.config shipped in the artifact package and assert no option was
silently changed or lost.

Usage: check-ikconfig.py <ikconfig-extracted> <kernel.config>
"""
import re
import sys


def parse(path):
    vals = {}
    with open(path, encoding="utf-8", errors="replace") as fh:
        for raw in fh:
            line = raw.strip()
            if not line:
                continue
            m = re.match(r"^(CONFIG_[A-Za-z0-9_]+)=(.*)$", line)
            if m:
                vals[m.group(1)] = m.group(2)
                continue
            m = re.match(r"^# (CONFIG_[A-Za-z0-9_]+) is not set$", line)
            if m:
                vals[m.group(1)] = "n"
    return vals


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: check-ikconfig.py <extracted> <kernel.config>",
              file=sys.stderr)
        return 2
    a = parse(sys.argv[1])
    b = parse(sys.argv[2])
    errs = []
    for k in sorted(set(a) | set(b)):
        if k not in b:
            errs.append("extracted ikconfig has extra option %s" % k)
        elif k not in a:
            errs.append("kernel.config option missing from built Image: %s" % k)
        elif a[k] != b[k]:
            errs.append("%s differs: image=%r config=%r" % (k, a[k], b[k]))
    if errs:
        for e in errs[:80]:
            print("::error::" + e)
        print("::error::ikconfig mismatch: %d differences" % len(errs))
        return 1
    print("ikconfig matches kernel.config exactly (%d options)" % len(b))
    return 0


if __name__ == "__main__":
    sys.exit(main())
