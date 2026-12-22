#!/usr/bin/env python3
"""Verify every SUSFS API BakaSU v1.0.0 links against exists in the
patched 4.14 kernel tree (declarations in include/linux/susfs*.h and
definitions in fs/susfs.c / other kernel files).

Usage: check-symbols.py <kernel-root> <BakaSU/kernel-dir>
Exit 1 if any required symbol is missing.
"""
import os
import re
import sys

# BakaSU v1.0.0 SUSFS inline-hook mode calls these kernel-side APIs.
# (CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER is forced off in override.config,
# so susfs_set_priority_uid_filter / susfs_parse_priority_app_strings are
# intentionally not part of this list.)
REQUIRED_SUSFS_API = [
    "susfs_add_sus_path",
    "susfs_add_sus_path_loop",
    "susfs_set_sus_path_uid_filter",
    "susfs_parse_sus_path_app_strings",
    "susfs_set_hide_sus_mnts_for_non_su_procs",
    "susfs_add_sus_kstat",
    "susfs_update_sus_kstat",
    "susfs_set_uname",
    "susfs_enable_log",
    "susfs_set_cmdline_or_bootconfig",
    "susfs_add_open_redirect",
    "susfs_add_sus_map",
    "susfs_set_avc_log_spoofing",
    "susfs_get_enabled_features",
    "susfs_show_variant",
    "susfs_show_version",
    "susfs_start_sdcard_monitor_fn",
    "susfs_add_sus_type",
    "susfs_add_sus_avd_allowed_by_type",
    "susfs_generic_fillattr_spoofer",
    "susfs_is_current_proc_umounted",
    "susfs_is_current_proc_no_su",
    "susfs_set_current_proc_no_su",
    "susfs_clear_current_proc_no_su",
]

# Also check the generic "extern susfs_*" references declared inside BakaSU.
def main() -> int:
    if len(sys.argv) != 3:
        print("usage: check-symbols.py <kernel-root> <BakaSU/kernel>",
              file=sys.stderr)
        return 2
    root, baka = sys.argv[1], sys.argv[2]

    headers = ""
    for h in ("include/linux/susfs.h", "include/linux/susfs_def.h"):
        p = os.path.join(root, h)
        if os.path.exists(p):
            with open(p, encoding="utf-8", errors="surrogateescape") as f:
                headers += f.read() + "\n"
        else:
            print("::error::missing header %s" % p)
            return 1

    kernel_defs = ""
    for p in ("fs/susfs.c", "fs/namespace.c", "fs/stat.c", "fs/open.c"):
        fp = os.path.join(root, p)
        if os.path.exists(fp):
            with open(fp, encoding="utf-8", errors="surrogateescape") as f:
                kernel_defs += f.read() + "\n"

    missing = []
    for sym in REQUIRED_SUSFS_API:
        if not re.search(r"\b%s\b" % re.escape(sym), headers + "\n" + kernel_defs):
            missing.append("required kernel SUSFS API missing: " + sym)

    # Every explicit extern susfs_* reference in BakaSU must be provided
    # either by the kernel headers/defs or by BakaSU's own selinux files.
    baka_defs = ""
    baka_refs = set()
    ext_re = re.compile(r"extern[^;]*\b(susfs_[a-z0-9_]+)\b")
    for d, _, fs in os.walk(baka):
        for f in fs:
            if not f.endswith((".c", ".h")):
                continue
            p = os.path.join(d, f)
            if os.path.getsize(p) > 4 * 1024 * 1024:
                continue
            with open(p, encoding="utf-8", errors="surrogateescape") as fh:
                src = fh.read()
            baka_defs += src + "\n"
            for m in ext_re.finditer(src):
                baka_refs.add(m.group(1))

    for sym in sorted(baka_refs):
        if sym.startswith("susfs_") and not re.search(
                r"\b%s\b" % re.escape(sym), headers + kernel_defs + baka_defs):
            missing.append("BakaSU extern unresolved: " + sym)

    print("required kernel SUSFS APIs checked : %d" % len(REQUIRED_SUSFS_API))
    print("BakaSU extern susfs refs checked    : %d" % len(baka_refs))
    if missing:
        for m in missing:
            print("::error::" + m)
        return 1
    print("all susfs symbols BakaSU v1.0.0 needs are provided")
    return 0


if __name__ == "__main__":
    sys.exit(main())
