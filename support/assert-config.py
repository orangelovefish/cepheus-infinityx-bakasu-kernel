#!/usr/bin/env python3
"""Hard assertions on a resolved kernel .config (also used on the ikconfig
extracted from the built Image.gz).

Usage: assert-config.py <config-file>
"""
import re
import sys

REQUIRED_Y = [
    # BakaSU v1.0.0
    "CONFIG_KSU",
    "CONFIG_KSU_SUSFS",
    # SUSFS v2.3.0 feature matrix (8 features enabled; logs off)
    "CONFIG_KSU_SUSFS_SUS_PATH",
    "CONFIG_KSU_SUSFS_SUS_MOUNT",
    "CONFIG_KSU_SUSFS_SUS_KSTAT",
    "CONFIG_KSU_SUSFS_SPOOF_UNAME",
    "CONFIG_KSU_SUSFS_SPOOF_CMDLINE_OR_BOOTCONFIG",
    "CONFIG_KSU_SUSFS_HIDE_KSU_SUSFS_SYMBOLS",
    "CONFIG_KSU_SUSFS_SUS_MAP",
    "CONFIG_KSU_SUSFS_OPEN_REDIRECT",
    # Android 17 boot / runtime prerequisites
    "CONFIG_IKCONFIG",
    "CONFIG_IKCONFIG_PROC",
    "CONFIG_BPF",
    "CONFIG_BPF_SYSCALL",
    "CONFIG_CGROUP_BPF",
    "CONFIG_SECCOMP",
    "CONFIG_ANDROID_BINDERFS",
    "CONFIG_SECURITY_SELINUX",
    # KALLSYMS (BakaSU selinux_hide resolves symbols on 4.14)
    "CONFIG_KALLSYMS",
    "CONFIG_KALLSYMS_ALL",
    # Hardware preservation (cepheus / SM8150)
    "CONFIG_QCA_CLD_WLAN",
    "CONFIG_BT",
    "CONFIG_BTFM_SLIM_WCN3990",
    "CONFIG_NFC_NQ",
    "CONFIG_FINGERPRINT_FPC_TEE",
    "CONFIG_FINGERPRINT_GOODIX_TA",
    "CONFIG_INPUT_FINGERPRINT",
    "CONFIG_TOUCHSCREEN_ST_FTS_V521",
    "CONFIG_FTS_FOD_AREA_REPORT",
    "CONFIG_SECURE_TOUCH",
    "CONFIG_SPECTRA_CAMERA",
    "CONFIG_VCM_AK7374",
    "CONFIG_SND_SOC_CS35L41",
    "CONFIG_QPNP_SMB5",
    "CONFIG_QPNP_QNOVO5",
    "CONFIG_SMB1390_CHARGE_PUMP",
    "CONFIG_IDT_P9220",
    "CONFIG_INPUT_AW8697_XM_HAPTIC",
    "CONFIG_IR_SPI",
    "CONFIG_TRUSTY",
    "CONFIG_EXFAT_FS",
    "CONFIG_EROFS_FS",
    "CONFIG_BUILD_ARM64_DT_OVERLAY",
    # Stability / security / optional base
    "CONFIG_PSTORE",
    "CONFIG_PSTORE_RAM",
    "CONFIG_PSTORE_CONSOLE",
    "CONFIG_RD_LZ4",
    "CONFIG_ZRAM",
    "CONFIG_CRYPTO_LZ4",
    "CONFIG_CRYPTO_LZ4HC",
    "CONFIG_CRYPTO_ZSTD",
    "CONFIG_TCP_CONG_ADVANCED",
    "CONFIG_TCP_CONG_BBR",
    "CONFIG_TCP_CONG_CUBIC",
    "CONFIG_NET_SCH_FQ",
    "CONFIG_NET_SCH_FQ_CODEL",
    "CONFIG_NET_SCH_HTB",
    "CONFIG_NET_SCH_TBF",
    "CONFIG_NET_SCH_INGRESS",
    "CONFIG_NET_CLS_U32",
    "CONFIG_NET_CLS_ACT",
    "CONFIG_NETFILTER_XT_MATCH_HASHLIMIT",
]

REQUIRED_N = [
    # Hiding / hook mode
    "CONFIG_LOCALVERSION_AUTO",
    "CONFIG_KSU_DEBUG",
    "CONFIG_KSU_MANUAL_HOOK",
    "CONFIG_KSU_TRACEPOINT_HOOK",
    "CONFIG_KSU_MULTI_MANAGER_SUPPORT",
    "CONFIG_KSU_SUSFS_ENABLE_LOG",
    "CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER",
    "CONFIG_KSU_SUSFS_SUS_MEMFD",
    # Removed KSU-Next-era SUSFS symbol (must not survive)
    "CONFIG_KSU_SUSFS_TRY_UMOUNT",
    # Heavy debug options
    "CONFIG_DEBUG_INFO",
    "CONFIG_DEBUG_SPINLOCK",
    "CONFIG_DEBUG_SPINLOCK_BITE_ON_BUG",
    "CONFIG_DEBUG_SPINLOCK_PANIC_ON_BUG",
    "CONFIG_DEBUG_MUTEXES",
    "CONFIG_DEBUG_PREEMPT",
    "CONFIG_DEBUG_ATOMIC_SLEEP",
    "CONFIG_DEBUG_LIST",
    "CONFIG_DEBUG_OBJECTS",
    "CONFIG_DEBUG_OBJECTS_FREE",
    "CONFIG_DEBUG_OBJECTS_TIMERS",
    "CONFIG_DEBUG_OBJECTS_WORK",
    "CONFIG_DEBUG_OBJECTS_PERCPU_COUNTER",
    "CONFIG_PREEMPTIRQ_EVENTS",
    "CONFIG_PREEMPT_TRACER",
    "CONFIG_BUG_ON_DATA_CORRUPTION",
    "CONFIG_SLUB_DEBUG_ON",
    "CONFIG_SLUB_DEBUG_PANIC_ON",
]

REQUIRED_VALUES = {
    "CONFIG_LOCALVERSION": '"-Dev"',
    "CONFIG_DEFAULT_TCP_CONG": '"cubic"',
    "CONFIG_KSU_FULL_NAME_FORMAT": '"%TAG_NAME%"',
}

# Symbols that MUST be present in the file as "not set" (not merely absent).
MUST_EXIST_N = {
    "CONFIG_LOCALVERSION_AUTO",
    "CONFIG_KSU_DEBUG",
    "CONFIG_KSU_MANUAL_HOOK",
    "CONFIG_KSU_TRACEPOINT_HOOK",
    "CONFIG_KSU_MULTI_MANAGER_SUPPORT",
    "CONFIG_KSU_SUSFS_ENABLE_LOG",
    "CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER",
    "CONFIG_DEBUG_INFO",
    "CONFIG_DEBUG_LIST",
    "CONFIG_BUG_ON_DATA_CORRUPTION",
}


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
    if len(sys.argv) != 2:
        print("usage: assert-config.py <config>", file=sys.stderr)
        return 2
    cfg = parse(sys.argv[1])
    errs = []
    for sym in REQUIRED_Y:
        if cfg.get(sym) != "y":
            errs.append("%s must be =y (got %r)" % (sym, cfg.get(sym)))
    for sym in REQUIRED_N:
        v = cfg.get(sym)
        if v == "y" or v == "m":
            errs.append("%s must be off (got %r)" % (sym, v))
    for sym in MUST_EXIST_N:
        if sym not in cfg:
            errs.append("%s must be explicitly present as 'not set'" % sym)
    for sym, want in REQUIRED_VALUES.items():
        if cfg.get(sym) != want:
            errs.append("%s must be %s (got %r)" % (sym, want, cfg.get(sym)))
    if errs:
        for e in errs:
            print("::error::" + e)
        return 1
    print("config assertions passed: %d =y, %d =n, %d fixed values" %
          (len(REQUIRED_Y), len(REQUIRED_N), len(REQUIRED_VALUES)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
