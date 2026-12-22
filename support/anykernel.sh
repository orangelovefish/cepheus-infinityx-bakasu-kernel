### AnyKernel3 Ramdisk Mod Script
## Xiaomi 9 (cepheus / SM8150) - Project Infinity-X 4.3 (Android 17)
## Linux 4.14.357-openela-Dev + BakaSU v1.0.0 + SUSFS v2.3.0
##
## Only Image.gz is shipped.  cepheus uses a separate dtbo partition
## (BOARD_KERNEL_SEPARATED_DTBO=true), so this package leaves the
## device's existing dtbo/vbmeta untouched.

properties() { '
kernel.string=InfinityX-4.3-cepheus-BakaSU-v1.0.0-4.14.357
do.devicecheck=1
do.modules=0
do.systemless=1
do.cleanup=1
do.cleanuponabort=0
device.name1=cepheus
device.name2=cepheuscn
device.name3=cepheus_eea
device.name4=
device.name5=
supported.versions=
supported.patchlevels=
supported.vendorpatchlevels=
'; }

boot_attributes() {
set_perm_recursive 0 0 755 644 $RAMDISK/*;
set_perm_recursive 0 0 750 750 $RAMDISK/init* $RAMDISK/sbin;
}

# Xiaomi 9 (cepheus / SM8150): A-only, legacy boot partition, no slots.
BLOCK=/dev/block/bootdevice/by-name/boot;
IS_SLOT_DEVICE=0;
RAMDISK_COMPRESSION=auto;
PATCH_VBMETA_FLAG=auto;

. tools/ak3-core.sh;

dump_boot;
write_boot;
