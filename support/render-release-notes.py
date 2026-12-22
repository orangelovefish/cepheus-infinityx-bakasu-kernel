#!/usr/bin/env python3
"""Render support/release-notes.tmpl.md by replacing {{KEY}} with env vars.

Usage: render-release-notes.py <template> <output>
"""
import os
import re
import sys


def main() -> int:
    if len(sys.argv) != 3:
        print("usage: render-release-notes.py <template> <output>",
              file=sys.stderr)
        return 2
    src = open(sys.argv[1], encoding="utf-8").read()
    missing = []

    def repl(m):
        key = m.group(1)
        if key not in os.environ:
            missing.append(key)
            return m.group(0)
        return os.environ[key]

    out = re.sub(r"\{\{([A-Z0-9_]+)\}\}", repl, src)
    if missing:
        print("::error::missing template env vars: " + ", ".join(sorted(set(missing))))
        return 1
    with open(sys.argv[2], "w", encoding="utf-8") as fh:
        fh.write(out)
    print("rendered release notes -> %s (%d bytes)" % (sys.argv[2], len(out)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
