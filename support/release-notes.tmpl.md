# Xiaomi 9 (cepheus) · Project Infinity-X 4.3 (Android 17) · BakaSU v1.0.0 + SUSFS v2.3.0

Linux 4.14.357-openela non-GKI kernel build for **Project Infinity-X 4.3 (Android 17)** on **Xiaomi Mi 9 (`cepheus` / SM8150)**.
Built automatically by GitHub Actions — [workflow run #{{RUN_NUMBER}}]({{RUN_URL}}) on {{BUILD_DATE}}.

## 适用 ROM / 设备 / 镜像格式

- ROM: **Project Infinity-X 4.3** — Android 17, GAPPS, UNOFFICIAL (JoK3rLeE, 2026-12-13)
- Device: Xiaomi Mi 9 `cepheus` (SM8150), Linux 4.14 non-GKI
- Partition scheme: Retrofit dynamic partitions, legacy non-A/B (`TARGET_IS_LEGACY=true`), boot partition `/dev/block/bootdevice/by-name/boot`
- Boot image format: **header v2**, kernel **`Image.gz`**, `BOARD_BOOTIMAGE_PARTITION_SIZE=128 MiB`
- `dtbo` is a separate partition (`BOARD_KERNEL_SEPARATED_DTBO=true`): this package ships **only `Image.gz`** and never touches `dtbo` / `vbmeta`
- **底包必须使用 Project Infinity-X 4.3 原版 `boot.img`**；严禁混用 PixelOS 或其他 ROM 的 `boot.img`

## 内核与工具链基线

- Kernel: `JoK3rLeE/android_kernel_xiaomi_sm8150` branch `17.0-stable`, ref `{{KERNEL_REF}}` @ `{{KERNEL_COMMIT}}`
- Base version: Linux `4.14.357-openela`; `CONFIG_LOCALVERSION="-Dev"`, `CONFIG_LOCALVERSION_AUTO=n` → clean `uname -r`: **`4.14.357-openela-Dev`** (no `-dirty`, `-g<sha>`, `+`, `bakasu` or `susfs` suffix)
- Config pipeline: `vendor/sm8150-perf_defconfig` + `vendor/xiaomi/sm8150-common.config` + `vendor/xiaomi/cepheus.config` + `support/override.config`
- Toolchain: AOSP Clang `{{CLANG_VERSION}}` (`LLVM=1 LLVM_IAS=1`), matching the Android 17 kernel build path of the device tree (`TARGET_KERNEL_NO_GCC=true`)
- Build host identity sanitised (`KBUILD_BUILD_USER=android-build`, `KBUILD_BUILD_HOST=localhost`)

## BakaSU v1.0.0 集成信息

- Project: **BakaSU** `https://github.com/Baka-SU/BakaSU`
- Release/Tag: **v1.0.0**, commit **`{{BAKASU_COMMIT}}`** (full 40-char SHA)
- Driver version: **{{BAKASU_DRIVER}}** (`KSU_VERSION = 30000 + commit_count + 700`)
- Kernel UAPI version: **{{BAKASU_UAPI}}** (`KERNEL_SU_UAPI_VERSION = {{BAKASU_UAPI}}`)
- Hook mode: **SUSFS inline hook** (`CONFIG_KSU_SUSFS=y`; tracepoint redirect = GKI 2.0 only, manual hook = off)
- Manager APK (**must match UAPI {{BAKASU_UAPI}} / driver {{BAKASU_DRIVER}}**):
  - File: `{{MANAGER_APK}}` (arm64-v8a)
  - Download: {{MANAGER_URL}}
  - Package id: `com.resukisu.resukisu` (BakaSU Manager v1.0.0)
  - 旧的 KernelSU-Next Manager 与 BakaSU 驱动不匹配，请卸载/停用后再安装本 APK

## 隐藏与安全配置

- **SUSFS v2.3.0** 保留自内核树（`fs/susfs.c`, `include/linux/susfs.h`, `include/linux/susfs_def.h`），并与 BakaSU v1.0.0 的 inline hook 完整对接；补充了 BakaSU UAPI 所需的空实现（`susfs_add_sus_type` / `susfs_add_sus_avd_allowed_by_type`、`susfs_set_sus_path_uid_filter` / `susfs_parse_sus_path_app_strings`），未引入 6.6 GKI 专属补丁
- Enabled (8): `SUS_PATH`, `SUS_MOUNT`, `SUS_KSTAT`, `SPOOF_UNAME`, `SPOOF_CMDLINE_OR_BOOTCONFIG`, `HIDE_KSU_SUSFS_SYMBOLS`, `SUS_MAP`, `OPEN_REDIRECT`
- Disabled: `KSU_SUSFS_ENABLE_LOG=n`, `KSU_DEBUG=n`, `KSU_SUSFS_PRIORITY_UID_FILTER=n`（该 SUSFS 代无实现）, `KSU_SUSFS_SUS_MEMFD` / `KSU_SUSFS_TRY_UMOUNT`（BakaSU v1.0.0 无此 Kconfig 符号）
- ⚠️ **`SUS_MOUNT=y` 为实机重点观察项**：树内 4.14 SUSFS v2.3.0 已包含完整 mount-id/mnt_group_id 与 namespace 改写，但这是 4.14 风险最高的 SUSFS 特性。如出现挂载异常、应用读不到存储或 SystemUI 卡死，请先执行 `su -c 'ksu_susfs hide_sus_mnts_for_non_su_procs 0'` 或 `su -c 'ksud susfs config disable'` 排除配置互盖；仍异常则回退原版 boot 或重新构建 `CONFIG_KSU_SUSFS_SUS_MOUNT=n` 版本
- 日志/符号隐藏：BakaSU `pr_info` 编译期静音（无 `do_execveat_common su found` 等 dmesg 横幅）；`/proc/kallsyms` 过滤 ksu/susfs/ksud 符号；`/sys/kernel/security/lsm` 隐藏 `ksu`；SELinux 保持 Enforcing 完整（未关闭/未弱化）
- Android 17 必需：`CONFIG_IKCONFIG=y`、`CONFIG_IKCONFIG_PROC=y`（缺失会导致 system_server `b/151092221` 启动中止）。已知取舍：`/proc/config.gz` 可被应用读取 `CONFIG_KSU*`
- 调试裁剪：`DEBUG_INFO`、`DEBUG_LIST`、`BUG_ON_DATA_CORRUPTION`、`DEBUG_SPINLOCK*`、`DEBUG_MUTEXES`、`DEBUG_PREEMPT`、`DEBUG_ATOMIC_SLEEP`、`DEBUG_OBJECTS*`、`PREEMPTIRQ_EVENTS`、`PREEMPT_TRACER`、`SLUB_DEBUG_ON/PANIC_ON` 全部关闭；qcacld `-DMEMORY_DEBUG -DTIMER_MANAGER -DPANIC_ON_BUG` 已从 Kbuild 过滤，避免 Wi-Fi 驱动断言被放大为 panic/重启
- 网络/ZRAM：`BBR` 可运行时切换（默认仍 `cubic`），`FQ/FQ_CODEL/HTB/TBF/INGRESS/U32/ACT/HASHLIMIT` 启用；`RD_LZ4`、`CRYPTO_LZ4/LZ4HC/ZSTD`、`PSTORE(_RAM/_CONSOLE)` 启用
- 硬件驱动未裁剪：QCA WLAN (`CONFIG_QCA_CLD_WLAN=y`)、蓝牙 (WCN3990/BTFM_SLIM)、NFC NQ、屏下指纹 (FPC/Goodix, UDFPS)、相机 (SPECTRA/VCM_AK7374)、音频 (CS35L41/TAS/TFA)、快充 (SMB5/QNOVO5/SMB1390)、无线充电 (IDT P9220)、触控/IR/振动/UFS 均保留

## 刷机前必读

1. **务必先备份 Project Infinity-X 4.3 原版 `boot.img`**（例如 TWRP 备份 boot 分区，或 `dd if=/dev/block/bootdevice/by-name/boot of=/sdcard/boot-infinityx43-backup.img`）。没有原版备份不要刷入。
2. **从 KernelSU-Next 切换到 BakaSU**：
   - 先备份 `/data/adb/modules` 的模块列表与重要配置，以及 `/data/adb/ksu`、`/data/adb/ksud` 中需要保留的数据
   - 旧 KernelSU-Next Manager 请卸载/停用；刷入后如 root/模块异常，关机前建议清理旧 `/data/adb/ksu`、`/data/adb/ksud` 残留后重启，让 BakaSU 重新初始化（模块需按需重装）
   - 不要同时保留两个管理器（KernelSU-Next Manager 与 BakaSU Manager）
3. 刷入本 Release 的 AnyKernel3 zip（推荐，recovery 中刷入，自动保留原 ramdisk/dtb/dtbo），或使用附件 `repack_with_magiskboot.sh` 基于**原版 Infinity-X 4.3 boot.img** 离线重打包后刷 boot 分区
4. 首次开机后安装匹配 UAPI {{BAKASU_UAPI}} 的 **{{MANAGER_APK}}**，确认驱动版本 {{BAKASU_DRIVER}}
5. **SUSFS 配置互盖提醒**：BakaSU v1.0.0 自带 `ksud susfs` 持久化（`/data/adb/ksu/.susfs.json`）。如同时使用第三方 `susfs4ksu` 模块，请只保留一套配置：
   - 走模块：执行 `su -c 'ksud susfs config disable'`，然后由模块接管
   - 走 BakaSU 原生持久化：停用/卸载 `susfs4ksu` 模块，用 Manager 或 `ksud susfs config` 管理
   - 两者同时写会在开机时互相覆盖，导致隐藏规则失效或异常
6. 本包不修改 `dtbo` / `vbmeta`，不需要清除数据；刷入前仍建议完整备份

## 验证命令

```bash
# 1) 内核版本必须是干净字符串
uname -r
# 期望: 4.14.357-openela-Dev

# 2) BakaSU 驱动/管理器版本与 UAPI
su -c 'ksud --version'
su -c 'ksud debug info'    # uapi_version 应为 {{BAKASU_UAPI}}，version 应为 {{BAKASU_DRIVER}}

# 3) SUSFS 状态
su -c 'ksu_susfs show version'
su -c 'ksu_susfs show enabled_features'
su -c 'ksu_susfs show variant'

# 4) 内核配置与关键开关（Android 17 需要 /proc/config.gz）
zcat /proc/config.gz | grep -E 'CONFIG_KSU(_SUSFS)?=|CONFIG_IKCONFIG_PROC=|CONFIG_QCA_CLD_WLAN='
```

硬件功能检查清单（开机后逐项确认）：

- [ ] Wi-Fi 扫描/连接（QCA_CLD_WLAN，`wlan0` 存在）
- [ ] 蓝牙开关与配对（WCN3990）
- [ ] NFC 开关与读卡
- [ ] 屏下指纹录入/解锁（UDFPS）
- [ ] 后置/前置相机拍照与录像（含长焦/广角）
- [ ] 扬声器/听筒/麦克风
- [ ] 有线快充与电量显示
- [ ] 无线充电
- [ ] 触控、自动亮度、距离感应
- [ ] 红外遥控、振动马达
- [ ] 重启后仍能正常开机、root 授权正常

## 回退步骤

1. 重启到 recovery 或 bootloader，刷回步骤 1 备份的**原版 Project Infinity-X 4.3 `boot.img`**（recovery 刷镜像，或 `fastboot flash boot boot-infinityx43-backup.img`）
2. 卸载 BakaSU Manager；按需恢复/清理 `/data/adb/ksu`、`/data/adb/ksud` 及 `/data/adb/modules` 中被改动的内容
3. 重启；如需回到 KernelSU-Next，刷回其对应内核/管理器并恢复其配置备份
4. 若仅遇到 SUS_MOUNT 疑似问题：先执行 `su -c 'ksud susfs config disable'` 或停用 susfs4ksu 模块判断是否为配置互盖；确认是 SUS_MOUNT 时回退原版 boot，等待 `SUS_MOUNT=n` 构建

## 附件与校验

- `cepheus-infinityx-a17-bakasu-{{RUN_NUMBER}}.zip` — AnyKernel3 卡刷包（仅含 `Image.gz` + AnyKernel3 工具，不含 dtb/dtbo）
- `Image.gz` — 原始内核镜像（Image.gz，header v2 兼容）
- `kernel.config` — 构建用最终 `.config`
- `System.map` — 内核符号表
- `ikconfig.extracted` — 从 `Image.gz` 内嵌 IKCONFIG 提取的配置（已校验与 `kernel.config` 一致）
- `repack_with_magiskboot.sh` — 离线重打包辅助脚本（需自备原版 Infinity-X 4.3 boot.img 与 magiskboot）
- `SHA256SUMS.txt` — 所有产物校验和

刷入前请先校验 SHA-256：

```bash
sha256sum -c SHA256SUMS.txt
```

> 本 Release 为 community prerelease；内核与 BakaSU/SUSFS 集成仅供 Project Infinity-X 4.3 / cepheus 使用。作者不对数据丢失或设备损坏负责，请自行备份并确认底包匹配。
