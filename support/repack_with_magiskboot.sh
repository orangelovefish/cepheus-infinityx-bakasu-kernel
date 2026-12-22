#!/usr/bin/env bash
# =============================================================
# Offline boot.img repacker for Project Infinity-X 4.3 (cepheus)
#
# Usage:
#   repack_with_magiskboot.sh <infinityx-4.3-boot.img> <Image.gz> [out-boot.img]
#
# Requirements:
#   - magiskboot in PATH (or set MAGISKBOOT=/path/to/magiskboot)
#   - the ORIGINAL Project Infinity-X 4.3 boot.img for cepheus as base
#     (never use a boot.img from PixelOS or any other ROM)
#
# Safety:
#   - works purely offline in a temporary directory; it NEVER flashes,
#     writes to /dev/block or touches the phone.
#   - preserves the original ramdisk, dtb, cmdline and header settings;
#     aborts if any of them changes after repacking.
#   - checks the new boot image against cepheus's 128 MiB boot partition.
# =============================================================
set -euo pipefail

die()  { echo "ERROR: $*" >&2; exit 1; }
note() { echo "== $*"; }

[ "$#" -ge 2 ] && [ "$#" -le 3 ] || {
    echo "usage: $0 <original-infinityx-4.3-boot.img> <Image.gz> [out-boot.img]" >&2
    exit 2
}

BOOT_IN="$(readlink -f "$1")"
KERNEL_IN="$(readlink -f "$2")"
OUT_BOOT="${3:-$PWD/boot-infinityx-bakasu.img}"
MAGISKBOOT="${MAGISKBOOT:-magiskboot}"
BOOT_PARTITION_MAX=134217728 # BOARD_BOOTIMAGE_PARTITION_SIZE (128 MiB)

[ -s "$BOOT_IN" ] || die "original boot.img not found: $BOOT_IN"
[ -s "$KERNEL_IN" ] || die "kernel image not found: $KERNEL_IN"
if ! command -v "$MAGISKBOOT" >/dev/null 2>&1 && [ ! -x "$MAGISKBOOT" ]; then
    die "magiskboot not found (set MAGISKBOOT=/path/to/magiskboot)"
fi

WORK="$(mktemp -d "${TMPDIR:-/tmp}/cepheus-repack.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
ORIG="$WORK/orig"
NEW="$WORK/new"
mkdir -p "$ORIG" "$NEW"

note "unpacking original boot.img (read-only)"
( cd "$ORIG" && "$MAGISKBOOT" unpack -h "$BOOT_IN" >/dev/null )
[ -f "$ORIG/kernel" ] || die "magiskboot unpack produced no kernel section"

# Determine the format of the original kernel payload.
orig_magic="$(od -An -tx1 -N2 "$ORIG/kernel" | tr -d ' \n')"
orig_is_gzip=0
orig_is_raw=0
if [ "$orig_magic" = "1f8b" ]; then
    orig_is_gzip=1
elif [ "$(dd if="$ORIG/kernel" bs=1 skip=56 count=4 2>/dev/null | od -An -tx1 | tr -d ' \n')" = "41524d64" ]; then
    orig_is_raw=1
fi

if [ "$orig_is_gzip" = 0 ] && [ "$orig_is_raw" = 0 ]; then
    die "unrecognised original kernel format (magic=$orig_magic); expected gzip (Image.gz) or raw arm64 Image"
fi

# Prepare the new kernel payload in the same container format as the original.
WORK_KERNEL="$WORK/kernel.new"
in_magic="$(od -An -tx1 -N2 "$KERNEL_IN" | tr -d ' \n')"
if [ "$in_magic" = "1f8b" ]; then
    in_is_gzip=1
else
    in_is_gzip=0
fi

if [ "$orig_is_gzip" = 1 ] && [ "$in_is_gzip" = 1 ]; then
    cp "$KERNEL_IN" "$WORK_KERNEL"
elif [ "$orig_is_gzip" = 1 ] && [ "$in_is_gzip" = 0 ]; then
    gzip -n -9 -c "$KERNEL_IN" > "$WORK_KERNEL"
elif [ "$orig_is_raw" = 1 ] && [ "$in_is_gzip" = 0 ]; then
    cp "$KERNEL_IN" "$WORK_KERNEL"
else
    # original is raw Image, input is Image.gz
    gzip -dc "$KERNEL_IN" > "$WORK_KERNEL" 2>/dev/null \
        || die "failed to decompress $KERNEL_IN with gunzip"
fi

# Raw (uncompressed) arm64 Image of the new kernel, used for verification.
WORK_RAW="$WORK/Image.raw"
if [ "$in_is_gzip" = 1 ]; then
    gzip -dc "$KERNEL_IN" > "$WORK_RAW" || die "input Image.gz is corrupt"
else
    cp "$KERNEL_IN" "$WORK_RAW"
fi
new_raw_sha="$(sha256sum "$WORK_RAW" | awk '{print $1}')"

# Snapshot the parts that must not change.
sha_of() { [ -f "$1" ] && sha256sum "$1" | awk '{print $1}' || echo "ABSENT"; }
orig_ramdisk_sha="$(sha_of "$ORIG/ramdisk.cpio")"
orig_dtb_sha="$(sha_of "$ORIG/dtb")"
orig_recovery_dtbo_sha="$(sha_of "$ORIG/recovery_dtbo")"
orig_extra_sha="$(sha_of "$ORIG/extra")"
orig_kernel_dtb_sha="$(sha_of "$ORIG/kernel_dtb")"

header_field() {
    # print a single header field (e.g. cmdline=) from magiskboot's header dump
    [ -f "$1" ] || { echo "ABSENT"; return; }
    grep -m1 -i "^$2=" "$1" || echo "ABSENT"
}
orig_cmdline="$(header_field "$ORIG/header" cmdline)"
orig_extra_cmdline="$(header_field "$ORIG/header" extra_cmdline)"
orig_pagesize="$(header_field "$ORIG/header" pagesize)"
orig_header_version="$(header_field "$ORIG/header" header_version)"
orig_os_version="$(header_field "$ORIG/header" os_version)"
orig_os_patch_level="$(header_field "$ORIG/header" os_patch_level)"
orig_board="$(header_field "$ORIG/header" board)"

# Replace the kernel section and repack.
cp "$WORK_KERNEL" "$ORIG/kernel"
note "repacking with magiskboot"
( cd "$ORIG" && "$MAGISKBOOT" repack "$BOOT_IN" "$WORK/boot-new.img" >/dev/null )

# Verify the repacked image by unpacking it into a clean directory.
( cd "$NEW" && "$MAGISKBOOT" unpack -h "$WORK/boot-new.img" >/dev/null )
[ -f "$NEW/kernel" ] || die "repacked image has no kernel section"

new_ramdisk_sha="$(sha_of "$NEW/ramdisk.cpio")"
new_dtb_sha="$(sha_of "$NEW/dtb")"
new_recovery_dtbo_sha="$(sha_of "$NEW/recovery_dtbo")"
new_extra_sha="$(sha_of "$NEW/extra")"
new_kernel_dtb_sha="$(sha_of "$NEW/kernel_dtb")"

[ "$orig_ramdisk_sha" = "$new_ramdisk_sha" ] \
    || die "ramdisk changed after repack (orig=$orig_ramdisk_sha new=$new_ramdisk_sha)"
[ "$orig_dtb_sha" = "$new_dtb_sha" ] \
    || die "dtb changed after repack (orig=$orig_dtb_sha new=$new_dtb_sha)"
[ "$orig_recovery_dtbo_sha" = "$new_recovery_dtbo_sha" ] \
    || die "recovery_dtbo changed after repack"
[ "$orig_extra_sha" = "$new_extra_sha" ] \
    || die "extra section changed after repack"
[ "$orig_kernel_dtb_sha" = "$new_kernel_dtb_sha" ] \
    || die "kernel_dtb changed after repack"

[ "$orig_cmdline" = "$(header_field "$NEW/header" cmdline)" ] \
    || die "boot cmdline changed after repack"
[ "$orig_extra_cmdline" = "$(header_field "$NEW/header" extra_cmdline)" ] \
    || die "extra cmdline changed after repack"
[ "$orig_pagesize" = "$(header_field "$NEW/header" pagesize)" ] \
    || die "page size changed after repack"
[ "$orig_header_version" = "$(header_field "$NEW/header" header_version)" ] \
    || die "boot header version changed after repack"
[ "$orig_os_version" = "$(header_field "$NEW/header" os_version)" ] \
    || die "os_version changed after repack"
[ "$orig_os_patch_level" = "$(header_field "$NEW/header" os_patch_level)" ] \
    || die "os_patch_level changed after repack"
[ "$orig_board" = "$(header_field "$NEW/header" board)" ] \
    || die "board name changed after repack"

# Verify the kernel payload: decompress the repacked kernel and compare the
# raw arm64 Image hash with the supplied kernel.
new_kernel_out="$WORK/kernel.out"
new_magic="$(od -An -tx1 -N2 "$NEW/kernel" | tr -d ' \n')"
if [ "$new_magic" = "1f8b" ]; then
    gzip -dc "$NEW/kernel" > "$new_kernel_out" 2>/dev/null \
        || die "repacked kernel is not valid gzip"
else
    cp "$NEW/kernel" "$new_kernel_out"
fi
new_out_sha="$(sha256sum "$new_kernel_out" | awk '{print $1}')"
[ "$new_raw_sha" = "$new_out_sha" ] \
    || die "kernel payload hash mismatch (expected raw Image $new_raw_sha, got $new_out_sha)"

if ! cmp -s "$WORK_KERNEL" "$NEW/kernel"; then
    echo "NOTE: magiskboot recompressed the kernel container; the decompressed Image is byte-identical." >&2
fi

SIZE="$(stat -c%s "$WORK/boot-new.img")"
[ "$SIZE" -le "$BOOT_PARTITION_MAX" ] \
    || die "new boot.img ($SIZE bytes) exceeds cepheus boot partition limit ($BOOT_PARTITION_MAX bytes)"

mkdir -p "$(dirname "$OUT_BOOT")"
cp "$WORK/boot-new.img" "$OUT_BOOT"

note "repack OK"
echo "  output            : $OUT_BOOT"
echo "  size              : $SIZE bytes (limit $BOOT_PARTITION_MAX)"
echo "  kernel Image sha  : $new_raw_sha"
echo "  ramdisk sha256    : $new_ramdisk_sha (unchanged)"
echo "  dtb sha256        : $new_dtb_sha (unchanged)"
echo "  cmdline           : $orig_cmdline"
echo
echo "Nothing was flashed. To install manually, reboot to recovery/bootloader"
echo "and flash $OUT_BOOT to the boot partition after backing up the original."
