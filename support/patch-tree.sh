#!/usr/bin/env bash
# =============================================================
# Project Infinity-X 4.3 / cepheus / Linux 4.14.357-openela
# Tree patcher:
#   BakaSU v1.0.0 (SUSFS inline-hook mode, UAPI 7, driver 35341)
#   + in-tree SUSFS v2.3.0 gaps needed by BakaSU v1.0.0
#
# Input kernel tree: JoK3rLeE/android_kernel_xiaomi_sm8150 @ 17.0-stable
# (bfdb12b2f739f96d1767cd506dade16ac063a36f).
#
# The tree already carries SUSFS v2.3.0, but its hook call sites were
# written for KernelSU-Next (old bool flags, do_execve() hook, 2-arg
# fillattr spoofer). BakaSU v1.0.0 requires:
#   - static-key based sucompat/initrc/input hooks
#   - pre/post execveat hooks inside __do_execve_file with a NULL guard
#   - struct filename * based stat/faccessat hooks + ksu_handle_vfs_fstat
#   - SUSFS API stubs for the UAPI additions it calls
#
# All edits live in support/patches/*.patch; this script only applies
# them in order and then runs context-scoped semantic assertions.
# Idempotent: re-running makes no further changes.
# =============================================================
set -euo pipefail

K="${KERNEL_DIR:-kernel}"
HERE="$(cd "$(dirname "$0")" && pwd)"
cd "$K"

fail() { echo "::error::$*"; exit 1; }
note() { echo "==   $*"; }

P_MAIN="$HERE/patches/01-susfs-bakasu-v1.0.0-hooks.patch"
P_AVC="$HERE/patches/02-susfs-avc-stubs.patch"
P_UIDF="$HERE/patches/03-susfs-sus-path-uidfilter-stubs.patch"
P_WLAN="$HERE/patches/04-wlan-debugfs-nonfatal.patch"
P_THRONE="$HERE/patches/05-bakasu-throne-tracker-susfs-include.patch"
P_LEAKF="$HERE/patches/06-kallsyms-lto-ksu-symbols-filter.patch"
for p in "$P_MAIN" "$P_AVC" "$P_UIDF" "$P_WLAN" "$P_THRONE" "$P_LEAKF"; do
    [ -f "$p" ] || fail "patch file missing: $p"
done

# BakaSU driver must already be linked at drivers/kernelsu
if [ -f drivers/kernelsu/Kbuild ]; then
    grep -q 'REPO_NAME := BakaSU' drivers/kernelsu/Kbuild \
        || fail "drivers/kernelsu is not BakaSU v1.0.0"
    grep -q '^config KSU_SUSFS$' drivers/kernelsu/Kconfig \
        || fail "drivers/kernelsu/Kconfig lacks KSU_SUSFS"
    note "BakaSU driver present at drivers/kernelsu"
else
    fail "drivers/kernelsu/BakaSU missing — link BakaSU/kernel first"
fi

# 1) Hook / SUSFS glue patch
if grep -q 'is_su_session' fs/exec.c; then
    note "BakaSU/SUSFS hook patch already applied, skipping"
else
    note "applying $P_MAIN"
    git apply --verbose "$P_MAIN" || fail "git apply failed: $P_MAIN"
fi

# 2) SELinux policy recording hooks BakaSU calls while loading policy.
#    This SUSFS generation has no such implementation and nothing in
#    BakaSU reads the recorded data back, so they are accepted and dropped.
if grep -q 'int susfs_add_sus_type' fs/susfs.c; then
    note "SUSFS AVC stubs already applied, skipping"
else
    note "applying $P_AVC"
    git apply --verbose "$P_AVC" || fail "git apply failed: $P_AVC"
fi

# 3) SUS_PATH uid-filter command added in newer SUSFS UAPI-6/BakaSU.
#    BakaSU dispatches CMD_SUSFS_SET_SUS_PATH_UID_FILTER and refreshes
#    the bitmap from track_throne(); this tree has no such filter, so
#    the setter/refresher are no-ops while keeping identical prototypes.
if grep -q 'susfs_set_sus_path_uid_filter' fs/susfs.c; then
    note "SUSFS SUS_PATH uid-filter stubs already applied, skipping"
else
    note "applying $P_UIDF"
    git apply --verbose "$P_UIDF" || fail "git apply failed: $P_UIDF"
fi

# 4) qcacld WLAN: treat absent debugfs as non-fatal (user builds do not
#    mount debugfs; qdf_debugfs_init() failing would abort hdd_module_init
#    and leave the device without wlan0).
if grep -q 'IS_ERR_OR_NULL(qdf_debugfs_root)' \
        drivers/staging/qca-wifi-host-cmn/qdf/linux/src/qdf_debugfs.c 2>/dev/null; then
    note "WLAN debugfs patch already applied, skipping"
else
    note "applying $P_WLAN"
    git apply --verbose "$P_WLAN" || fail "git apply failed: $P_WLAN"
fi

# 5) BakaSU v1.0.0 upstream regression: manager/throne_tracker.c includes
#    <linux/susfs.h> only when CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER is set,
#    yet calls susfs_parse_sus_path_app_strings() whenever SUS_PATH is on.
#    This SUSFS v2.3.0 has no priority filter (so PRIORITY_UID_FILTER=n),
#    which left the call without a prototype (-Wimplicit-function-declaration).
#    drivers/kernelsu is a symlink to the BakaSU checkout and git apply
#    refuses paths beyond a symlink, so patch the resolved directory.
#    (Tested against BakaSU v1.0.0; the already-patched guard makes this
#    idempotent and keeps newer BakaSU revisions working if they fix it.)
KSU_DIR="$(readlink -f drivers/kernelsu)"
KSU_ROOT="$(dirname "$KSU_DIR")"
if grep -q 'defined(CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER) || defined(CONFIG_KSU_SUSFS_SUS_PATH)' \
        "$KSU_DIR/manager/throne_tracker.c"; then
    note "BakaSU throne_tracker SUSFS include fix already applied, skipping"
else
    note "applying $P_THRONE"
    if command -v patch >/dev/null 2>&1; then
        patch --batch --forward --no-backup-if-mismatch -p1 -d "$KSU_DIR" < "$P_THRONE" \
            || fail "patch failed: $P_THRONE"
    elif git -C "$KSU_ROOT" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
        git -C "$KSU_ROOT" apply --verbose --directory="$(basename "$KSU_DIR")" "$P_THRONE" \
            || fail "git apply failed: $P_THRONE"
    else
        fail "neither patch(1) nor a BakaSU git checkout is available for $P_THRONE"
    fi
fi
grep -q 'defined(CONFIG_KSU_SUSFS_PRIORITY_UID_FILTER) || defined(CONFIG_KSU_SUSFS_SUS_PATH)' \
    "$KSU_DIR/manager/throne_tracker.c" \
    || fail "throne_tracker.c SUSFS include guard not fixed"

# 6) The tree is built with CONFIG_LTO_CLANG=y: module_init(kernelsu_init)
#    becomes __initcall_<counter>_<line>_kernelsu_init6 and clang emits
#    __func__.<fn>.llvm.<hash> string symbols for KSU functions that use
#    __func__ (pr_err paths). Those names bypassed the s_show() prefix
#    filter and leaked through /proc/kallsyms. Extend the runtime filter
#    and mirror the rules in support/check-kallsyms-leak.py.
if grep -q 'strstr(iter->name, "kernelsu")' kernel/kallsyms.c; then
    note "kallsyms LTO/__func__ filter already applied, skipping"
else
    note "applying $P_LEAKF"
    git apply --verbose "$P_LEAKF" || fail "git apply failed: $P_LEAKF"
fi
grep -q 'strstr(iter->name, "kernelsu")' kernel/kallsyms.c \
    || fail "kallsyms LTO/__func__ filter not applied"

# ------------------------------------------------------------------
# Semantic assertions: function-scope, not bare grep -F
# ------------------------------------------------------------------
python3 - <<'PYEOF'
import re
import sys

errs = []

def read(p):
    try:
        with open(p, encoding="utf-8", errors="surrogateescape") as f:
            return f.read()
    except OSError as e:
        errs.append("cannot read %s: %s" % (p, e))
        return ""

def fn_body(src, sig):
    i = src.find(sig)
    if i < 0:
        return None
    j = src.index("{", i)
    d = 0
    for k in range(j, len(src)):
        if src[k] == "{":
            d += 1
        elif src[k] == "}":
            d -= 1
            if d == 0:
                return src[j:k]
    return None

# ---- fs/exec.c -------------------------------------------------------
src = read("fs/exec.c")
b = fn_body(src, "static int __do_execve_file(int fd, struct filename *filename,")
if b is None:
    errs.append("fs/exec.c: __do_execve_file body not found")
else:
    i_err = b.find("if (IS_ERR(filename))")
    i_null = b.find("if (!filename)")
    i_pre = [x for x in (b.find("ksu_handle_execveat_sucompat(&fd"),
                         b.find("ksu_handle_execveat(&fd")) if x >= 0]
    i_post = b.find("ksu_handle_post_execveat_sucompat(&fd")
    i_ok = b.find("/* execve succeeded */")

    if i_null < 0:
        errs.append("fs/exec.c: missing NULL guard for usermodehelper exec")
    elif i_err < 0 or i_null < i_err:
        errs.append("fs/exec.c: NULL guard is not after the IS_ERR check")
    if not i_pre:
        errs.append("fs/exec.c: pre-hook missing inside __do_execve_file")
    elif i_err < 0 or min(i_pre) < i_err:
        errs.append("fs/exec.c: pre-hook is not after the IS_ERR guard")
    if i_post < 0:
        errs.append("fs/exec.c: post-hook missing inside __do_execve_file")
    elif i_ok < 0 or i_post > i_ok:
        errs.append("fs/exec.c: post-hook is not on the execve success path")
if "ksu_handle_execveat((int *)AT_FDCWD" in src:
    errs.append("fs/exec.c: legacy do_execve() hook still present")
if "ksu_execveat_hook" in src:
    errs.append("fs/exec.c: incompatible ksu_execveat_hook present")
if "if (likely(filename) && static_branch_likely(&ksu_su_compat_enabled))" not in src:
    errs.append("fs/exec.c: pre-hook lacks the filename NULL guard")

# ---- fs/read_write.c / drivers/input/input.c -------------------------
for path, bad, good in (
        ("fs/read_write.c", "ksu_init_rc_hook", "ksu_is_init_rc_hook_enabled"),
        ("drivers/input/input.c", "ksu_input_hook", "ksu_is_input_hook_enabled")):
    t = read(path)
    if bad in t:
        errs.append("%s: stale %s reference" % (path, bad))
    if good not in t:
        errs.append("%s: missing %s" % (path, good))

# ---- fs/stat.c -------------------------------------------------------
st = read("fs/stat.c")
if "ksu_handle_vfs_fstat" not in st:
    errs.append("fs/stat.c: missing ksu_handle_vfs_fstat")
if "ksu_handle_stat" not in st:
    errs.append("fs/stat.c: missing ksu_handle_stat")
if "struct filename **filename, int *flags);" not in st:
    errs.append("fs/stat.c: ksu_handle_stat not in SUSFS struct-filename form")
if st.count("susfs_generic_fillattr_spoofer(inode, stat, STATX_SUS_KSTAT)") != 2:
    errs.append("fs/stat.c: spoofer call sites not 3-arg")
if "ksu_init_rc_hook" in st:
    errs.append("fs/stat.c: incompatible ksu_init_rc_hook present")
if "ksu_handle_vfs_fstat(fd, &stat->size)" not in st:
    errs.append("fs/stat.c: ksu_handle_vfs_fstat call site missing")

# ---- fs/open.c -------------------------------------------------------
op = read("fs/open.c")
if "ksu_handle_faccessat(&dfd, &fname, &mode, NULL)" not in op:
    errs.append("fs/open.c: faccessat not in SUSFS struct-filename form")
if "filename_lookup(dfd, fname, lookup_flags, &path, NULL)" not in op:
    errs.append("fs/open.c: faccessat bypasses filename_lookup")

# ---- fs/namei.c ------------------------------------------------------
nm = read("fs/namei.c")
if "\nstatic int filename_lookup(int dfd" in nm:
    errs.append("fs/namei.c: filename_lookup still static")
if "\nint filename_lookup(int dfd" not in nm:
    errs.append("fs/namei.c: filename_lookup export missing")

# ---- fs/namespace.c --------------------------------------------------
ns = read("fs/namespace.c")
if "#include <linux/susfs_def.h>" not in ns:
    errs.append("fs/namespace.c: susfs_def.h not included")
guard = ns.find("#include <linux/susfs_def.h>")
if guard > 0 and "CONFIG_KSU_SUSFS_SUS_MOUNT" in ns[max(0, guard-160):guard]:
    errs.append("fs/namespace.c: susfs_def.h still guarded by SUS_MOUNT")

# ---- include/linux/susfs_def.h --------------------------------------
sd = read("include/linux/susfs_def.h")
for need in (
        "#define TIF_PROC_NO_SU 34",
        "#define TIF_PROC_UMOUNTED_FOR_ZYGOTE_NEXT 35",
        "static inline bool susfs_is_current_proc_no_su(void)",
        "static inline void susfs_set_current_proc_no_su(void)",
        "static inline void susfs_clear_current_proc_no_su(void)",
        "#define CMD_SUSFS_SET_SUS_PATH_UID_FILTER 0x60040"):
    if need not in sd:
        errs.append("include/linux/susfs_def.h: missing %s" % need)

# ---- fs/susfs.c ------------------------------------------------------
su = read("fs/susfs.c")
if "extern bool susfs_is_avc_log_spoofing_enabled;" not in su:
    errs.append("fs/susfs.c: avc log symbol must stay extern")
avc = read("security/selinux/avc.c")
if "bool susfs_is_avc_log_spoofing_enabled" not in avc:
    errs.append("security/selinux/avc.c: avc log symbol definition missing")
for need in (
        "int susfs_add_sus_type(const char *secctx, u32 type_value)",
        "int susfs_add_sus_avd_allowed_by_type(u32 s_type, u32 t_type, u32 c_type,",
        "void susfs_set_sus_path_uid_filter(void __user **user_info)",
        "void susfs_parse_sus_path_app_strings(void)",
        "buf_ptr[tmp_size] = '\\0';"):
    if need not in su:
        errs.append("fs/susfs.c: missing %s" % need)
if "susfs_is_sdcard_android_data_not_decrypted" in su:
    errs.append("fs/susfs.c: dead sdcard static key was re-introduced")

sh = read("include/linux/susfs.h")
for need in (
        "void susfs_set_sus_path_uid_filter(void __user **user_info);",
        "void susfs_parse_sus_path_app_strings(void);",
        "int susfs_add_sus_type(const char *secctx, u32 type_value);",
        "int susfs_add_sus_avd_allowed_by_type(u32 s_type, u32 t_type, u32 c_type,"):
    if need not in sh:
        errs.append("include/linux/susfs.h: missing %s" % need)

# ---- BakaSU v1.0.0 throne_tracker include regression ----------------
# do_track_throne() calls susfs_parse_sus_path_app_strings() under
# CONFIG_KSU_SUSFS_SUS_PATH, but stock BakaSU v1.0.0 gates
# <linux/susfs.h> on PRIORITY_UID_FILTER only. Require SUS_PATH in the
# guard that precedes the include (or an unconditional include).
tt = read("drivers/kernelsu/manager/throne_tracker.c")
if "susfs_parse_sus_path_app_strings" not in tt:
    errs.append("drivers/kernelsu/manager/throne_tracker.c: SUS_PATH refresh call missing")
else:
    inc = re.search(r"(#if[^\n]*\n)?#include <linux/susfs\.h>", tt)
    if not inc:
        errs.append("drivers/kernelsu/manager/throne_tracker.c: <linux/susfs.h> not included")
    elif inc.group(1) and "CONFIG_KSU_SUSFS_SUS_PATH" not in inc.group(1):
        errs.append("drivers/kernelsu/manager/throne_tracker.c: <linux/susfs.h> guarded without CONFIG_KSU_SUSFS_SUS_PATH")

# ---- security/inode.c ------------------------------------------------
ino = read("security/inode.c")
if "strchrnul(p, ',')" not in ino:
    errs.append("security/inode.c: lsm_read does not filter ksu")
if "if (!lsm_names)" not in ino:
    errs.append("security/inode.c: lsm_read lacks the NULL guard")
if "n + (n ? 1 : 0) + len >= sizeof(tmp)" not in ino:
    errs.append("security/inode.c: lsm_read separator bound is not checked")

# ---- WLAN debugfs must tolerate an unmounted debugfs ------------------
qdf = read("drivers/staging/qca-wifi-host-cmn/qdf/linux/src/qdf_debugfs.c")
if "IS_ERR_OR_NULL(qdf_debugfs_root)" not in qdf:
    errs.append("qdf_debugfs.c: qdf_debugfs_init still fails when debugfs is absent")
if "return QDF_STATUS_E_FAILURE;" in qdf.split("qdf_debugfs_exit")[0]:
    errs.append("qdf_debugfs.c: qdf_debugfs_init still returns E_FAILURE")

# ---- inline_hook_check.mk rejected anchors --------------------------
for path, bad in (("fs/read_write.c", "ksu_vfs_read_hook"),
                  ("fs/exec.c", "ksu_execveat_hook"),
                  ("fs/stat.c", "ksu_init_rc_hook"),
                  ("drivers/input/input.c", "ksu_input_hook"),
                  ("fs/read_write.c", "ksu_init_rc_hook")):
    if bad in read(path):
        errs.append("%s: incompatible anchor %s" % (path, bad))

# ---- required anchors -----------------------------------------------
for path, need in (("kernel/sys.c", "ksu_handle_setresuid"),
                   ("fs/exec.c", "ksu_handle_execveat"),
                   ("fs/open.c", "ksu_handle_faccessat"),
                   ("fs/read_write.c", "ksu_handle_sys_read"),
                   ("fs/stat.c", "ksu_handle_stat"),
                   ("fs/stat.c", "ksu_handle_vfs_fstat"),
                   ("kernel/reboot.c", "ksu_handle_sys_reboot"),
                   ("drivers/input/input.c", "ksu_handle_input_handle_event")):
    if need not in read(path):
        errs.append("%s: missing required anchor %s" % (path, need))

# ---- declaration ordering: every hook symbol must be declared before use
DECLCHK = {
    "fs/stat.c": ["ksu_handle_stat", "ksu_handle_vfs_fstat", "filename_lookup",
                  "ksu_su_compat_enabled", "__ksu_is_allow_uid_for_current",
                  "susfs_generic_fillattr_spoofer"],
    "fs/open.c": ["ksu_handle_faccessat", "filename_lookup", "ksu_su_compat_enabled"],
    "fs/exec.c": ["ksu_handle_execveat_sucompat", "ksu_handle_post_execveat_sucompat"],
}
for path, syms in DECLCHK.items():
    src = read(path)
    for sym in syms:
        d = [m.start() for m in re.finditer(r"extern[^;]*\b" + sym + r"\b[^;]*;", src)]
        u = [m.start() for m in re.finditer(r"\b" + sym + r"\b", src)]
        if not d or not u:
            errs.append("%s: %s not declared or not used" % (path, sym))
        elif min(d) > min(u):
            errs.append("%s: %s used before its extern declaration" % (path, sym))

# ---- ksu_handle_sys_read must keep the real 3-arg prototype -----
rw = read("fs/read_write.c")
PROTO_RW = ("extern int ksu_handle_sys_read(unsigned int fd,\n"
            "\t\t\t\tchar __user **buf_ptr, size_t *count_ptr);")
if PROTO_RW not in rw:
    errs.append("fs/read_write.c: ksu_handle_sys_read prototype is not 3-arg")
if "ksu_handle_sys_read(fd, &buf, &count);" not in rw:
    errs.append("fs/read_write.c: ksu_handle_sys_read call is not 3-arg")

# ---- kallsyms filter must cover every symbol prefix we found ----
kk = read("kernel/kallsyms.c")
for pfx in ("anon_ksu_", "do_ksu_", "is_ksud_", "is_task_ksu_",
            "setup_ksu_", "__initcall_kernelsu"):
    if 'susfs_starts_with(iter->name, "%s")' % pfx not in kk:
        errs.append("kernel/kallsyms.c: filter missing prefix %s" % pfx)
for need in ("strstr(iter->name, \"kernelsu\")",
             'susfs_starts_with(iter->name, "__func__.")',
             'susfs_starts_with(iter->name + 9, "ksu_")',
             'susfs_starts_with(iter->name + 9, "__ksu_")',
             'susfs_starts_with(iter->name + 9, "susfs_")',
             'susfs_starts_with(iter->name + 9, "ksud")',
             'susfs_starts_with(iter->name + 9, "kernelsu")',
             "#include <linux/string.h>"):
    if need not in kk:
        errs.append("kernel/kallsyms.c: LTO/__func__ leak filter missing %s" % need)

if errs:
    for e in errs:
        print("::error::" + e)
    sys.exit(1)
print("semantic assertions: all passed")
PYEOF

# CONFIG_KSU_MANUAL_HOOK must not appear in the hooked files: it would
# trip BakaSU's inline_hook_check manual-guard warning.
if grep -rn 'CONFIG_KSU_MANUAL_HOOK' fs/open.c fs/stat.c fs/exec.c \
        fs/read_write.c kernel/sys.c kernel/reboot.c drivers/input/input.c >/dev/null 2>&1; then
    fail "CONFIG_KSU_MANUAL_HOOK guard still present in a hooked file"
fi
note "no manual-hook guards in hooked files"

# ---- strip qcacld debug cppflags that turn diagnostics into panics ----
# qcacld's Kbuild defines MEMORY_DEBUG / TIMER_MANAGER / PANIC_ON_BUG
# outside .config control (MEMORY_DEBUG+TIMER_MANAGER come from
# CONFIG_LEAK_DETECTION; PANIC_ON_BUG from the WLAN config).  On this
# 4.14 QCOM driver a single QDF_BUG assertion then panics the kernel
# (banner: "wlan: Loading driver ... +TIMER_MANAGER +MEMORY_DEBUG
# +PANIC_ON_BUG").  The only consumption point is
#   KBUILD_CPPFLAGS += $(cppflags-y)
# so append a filter-out after it.
QD_KBLD="drivers/staging/qcacld-3.0/Kbuild"
if [ -f "$QD_KBLD" ]; then
    if ! grep -q 'filter-out -DMEMORY_DEBUG' "$QD_KBLD"; then
        cat >> "$QD_KBLD" <<'KBEOF'

# infinityx: strip qcacld debug cppflags that turn diagnostics into panics
KBUILD_CPPFLAGS := $(filter-out -DMEMORY_DEBUG -DTIMER_MANAGER -DPANIC_ON_BUG,$(KBUILD_CPPFLAGS))
KBEOF
    fi
    grep -q 'filter-out -DMEMORY_DEBUG' "$QD_KBLD" \
        || fail "qcacld cppflags strip not applied to $QD_KBLD"
    note "qcacld debug cppflags stripped (MEMORY_DEBUG/TIMER_MANAGER/PANIC_ON_BUG)"
else
    fail "$QD_KBLD missing"
fi

echo "== tree patching OK"
