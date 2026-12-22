#!/usr/bin/env python3
"""r17: mirror kernel/kallsyms.c s_show() prefix filtering over System.map.

The filter in s_show() only affects what user space sees through
/proc/kallsyms.  This gate replays the same prefix list against the freshly
linked System.map and fails the build if any symbol still carries a
ksu / kernelsu / susfs marker -- that would mean the runtime filter has a
hole we did not notice.

Usage: check-kallsyms-leak.py <System.map>
Exit 0 when clean, 1 when a candidate leak is printed.
"""
import sys

# Keep in sync with kernel/kallsyms.c s_show() (support/susfs-bakasu-r9.patch)
# plus the LTO / __func__ rules below, which mirror the same s_show() block.
PREFIX = [
    "ksu_", "__ksu_", "susfs_", "ksud", "is_ksu_", "is_manager_",
    "escape_to_", "setup_selinux", "track_throne", "on_post_fs_data",
    "try_umount", "kernelsu", "__initcall__kmod_kernelsu",
    "apply_kernelsu", "handle_sepolicy", "getenforce", "setenforce",
    "is_zygote", "anon_ksu_", "do_ksu_", "is_ksud_", "is_task_ksu_",
    "setup_ksu_", "__initcall_kernelsu",
]

# Symbols that legitimately contain the substring but are not KSU/SUSFS.
ALLOW = {
    "calc_chksums", "chksum_digest", "chksum_final", "chksum_finup",
    "chksum_init", "chksum_setkey", "chksum_update",
    "doSingleRegCheckSum", "udplite_checksum_init.descriptor",
}

# Prefixes that carry no KSU meaning and merely embed the letters "ksu"
# inside "checksum"/"cksum" (e.g. __kstrtab_skb_checksum,
# __qdf_nbuf_get_tx_cksum). Stripped before the substring test.
KSTRIP = ("__kstrtab_", "__ksymtab_", "__param_str_", "__param_")

# Mirrors the s_show() rule for clang-generated string symbols:
#   __func__.<fn>.llvm.<hash>
# where <fn> is a KSU/SUSFS helper. Only these prefixes are filtered at
# runtime, so only these count as hidden here.
FUNC_PREFIX = ("ksu_", "__ksu_", "susfs_", "ksud", "kernelsu")

def main() -> int:
    if len(sys.argv) != 2:
        print("usage: check-kallsyms-leak.py <System.map>", file=sys.stderr)
        return 2

    hidden = []
    suspects = []
    total = 0
    try:
        fh = open(sys.argv[1], encoding="utf-8", errors="replace")
    except OSError as exc:
        print("cannot read System.map: %s" % exc, file=sys.stderr)
        return 1

    with fh:
        for line in fh:
            parts = line.split()
            if len(parts) < 3:
                continue
            name = parts[2]
            total += 1
            if any(name.startswith(p) for p in PREFIX):
                hidden.append(name)
                continue
            # Mirror the LTO initcall rule: module_init(kernelsu_init)
            # becomes __initcall_<counter>_<line>_kernelsu_init6.
            if name.startswith("__initcall_") and "kernelsu" in name:
                hidden.append(name)
                continue
            # Mirror the __func__ rule in s_show().
            if name.startswith("__func__."):
                rest = name[len("__func__."):]
                if any(rest.startswith(p) for p in FUNC_PREFIX):
                    hidden.append(name)
                    continue
            if name in ALLOW:
                continue
            core = name
            for pre in KSTRIP:
                if core.startswith(pre):
                    core = core[len(pre):]
                    break
            low = core.lower()
            if "checksum" in low or "cksum" in low or "chksum" in low:
                continue
            if "ksu" in low or "susfs" in low or "kernelsu" in low:
                suspects.append(name)

    print("System.map symbols total : %d" % total)
    print("hidden by s_show() filter: %d" % len(hidden))
    for name in hidden[:10]:
        print("    hidden: %s" % name)
    print("UNFILTERED marker symbols: %d" % len(suspects))
    for name in suspects[:40]:
        print("::error:: kallsyms leak candidate: %s" % name)

    if suspects:
        return 1
    print("OK  zero ksu/kernelsu/susfs symbols survive the filter")
    return 0


if __name__ == "__main__":
    sys.exit(main())