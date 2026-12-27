# 《2026-12-19-droidspaces-oneplus13t-可行性报告》复核意见

- **复核时间**：2026-12-20 02:20–02:40 CST
- **复核对象**：`G:\我的云端硬盘\reports\2026-12-19-droidspaces-oneplus13t-可行性报告.md`
- **复核方式**：手机只读实测（adb + root，未改任何分区/配置）、手机上的本地研究仓库对照、GitHub API 在线核对
- **未做**：未重启手机、未进 fastboot、未刷写、未把 boot 镜像拉到电脑

---

## 1. 复核结论

**主结论成立**：原厂内核确实缺 6 项必需配置，目前没有 13T 的 Droidspaces 成品内核；技术路线只能自编内核、只替换 `boot`，走预检 → 打包 → 备份 → 刷机 → 回滚这条路。风险清单和五阶段思路方向正确。

但作为执行依据，报告有 **2 处事实错误**、**3 项关键遗漏**、**1 个未闭环的反证**，建议修正后再进阶段 1：

1. 推荐选项清单自相矛盾（正文写 14 项，表格只有 13 项），且沿用了 oki 仓库漏列/误列过的清单；实际“14 项全部缺失”不成立。
2. 报告没写 oki 仓库已经带有打包脚本、刷后验收脚本和可选风驰补丁；阶段 2/3 不必从零设计。
3. 报告只给了“历史文档记录已备份”，没写当前备份在哪、是否有效；实测备份只在手机上且**没有 vbmeta 备份**。
4. 报告把编译环境写成“云端/电脑”，但本机 PC 没有 WSL 发行版、磁盘也不足；实际只能走 GitHub Actions（本机 gh 已登录、fastboot/adb 齐全）。
5. 最大未验证点：oki 仓库只用 common 树纯 make 编出 Image，至今没有任何真机启动记录；TanCan 实测可开机的是官方入口（common + msm-kernel + modules/devicetree，35 个依赖）。报告没有把这条写进预检门禁。

---

## 2. 已核实属实的关键事实

| 报告内容 | 复核结果 |
|---|---|
| 系统 `PKX110_17.0.0.104(CN01)`，Android 17，内核 `6.6.118-android15-8-g9bc34d5b0c79-abogki537459655-4k` | 属实 |
| Bootloader 已解锁（`verifiedbootstate=orange`、`flash.locked=0`、`vbmeta.device_state=unlocked`），当前槽位 `_a` | 属实 |
| SELinux Enforcing；Magisk 31.1（31100）；模块 hma_oss_zygisk、playintegrityfix、zygisk-assistant、termux_codex_dot | 属实（报告未提 termux_codex_dot，小事） |
| 6 项必需配置全部缺失：SYSVIPC、POSIX_MQUEUE 未设，IPC_NS 不存在，PID_NS、DEVTMPFS、NETFILTER_XT_MATCH_ADDRTYPE 未设 | 属实 |
| 基线配置与 `baseline/stock.config` 排序后 diff 0 行（各 7756 行）；uname/proc_version 与 baseline 一致 | 属实（已复跑） |
| NAMESPACES/UTS_NS/NET_NS/SECCOMP/SECCOMP_FILTER/OVERLAY_FS/EXT4_FS/BLK_DEV_LOOP/FUSE_FS/TUN/CGROUPS/MEMCG/CPUSETS 已开 | 属实 |
| CFS_BANDWIDTH、CGROUP_PIDS 未开；MODVERSIONS、MODULE_SIG、MODULE_SIG_PROTECT 已开 | 属实 |
| cgroup2 根控制器只有 `memory`，cpu/cpuset 等走 cgroup v1 | 属实（`/sys/fs/cgroup/cgroup.controllers` = `memory`） |
| `ssyclr/op13t-droidspaces-oki`：只 main 分支、无 Release、无标签、最近提交 2026-10-31（21ec2c6）、README 标注“尚未产出可刷机的内核，请勿刷入” | 属实（GitHub API 核对：releases/tags 均为空） |
| Droidspaces-OSS 最新版本 v7.6.0（2026-12-16 发布；main 最新提交 2026-12-16） | 属实 |
| TanCan 仓库：用公开 16.0.0 源码 + 官方入口在 ColorOS 17 实测可开机，关键模块加载；未开 Droidspaces 配置；`CONFIG_MODULE_SIG_PROTECT` 关闭；SukiSU Nova + SUSFS | 属实（详见下方表述修正） |
| 一加公开仓库 13T 相关只有 16.0.0（`4d611c32bedc`）与 15.0.2 两个分支，无 17.x | 属实 |
| 报告日期时“未对手机执行任何系统层改动” | 属实；本次复核同样只读 |

动态数值提醒：存储现在 `/data` 可用约 **52 GB**（报告为 ~61 GB）；`MemAvailable` 现在约 **2.7 GB**（报告为调研时 ~5.1 GB）。属正常波动，建议报告标注“调研时点值”。

---

## 3. 必须修正的错误

### 3.1 推荐选项清单（P1）

- 官方 GKI 文档的推荐清单是 **14 项**，其中包含 `CONFIG_IP_NF_TARGET_REJECT`、`CONFIG_IP6_NF_TARGET_REJECT`，**不包含** `CONFIG_NETFILTER_XT_TARGET_REJECT`。
- oki 仓库的 `config/droidspaces_options.txt` 把 `NETFILTER_XT_TARGET_REJECT` 列成了推荐项（官方清单没有），又漏列了上面两项（导致它自己只有 13 行）；报告表格照抄 oki 清单，于是出现“表格 13 行、正文 14 项”的矛盾。
- 手机实测：`CONFIG_IP_NF_TARGET_REJECT=y`、`CONFIG_IP6_NF_TARGET_REJECT=y`（原厂已开），`CONFIG_NETFILTER_XT_TARGET_REJECT` 在原厂配置中不存在。
- **正确表述**：官方 14 项推荐中，原厂已开 2 项（IP_NF_TARGET_REJECT、IP6_NF_TARGET_REJECT），实际缺失 12 项：USER_NS、IP6_NF_NAT、IP6_NF_TARGET_MASQUERADE、MACVLAN、NETFILTER_XT_TARGET_LOG、NETFILTER_XT_MATCH_RECENT、IP_SET、IP_SET_HASH_IP、IP_SET_HASH_NET、NETFILTER_XT_SET、TMPFS_POSIX_ACL、TMPFS_XATTR。另外 oki 多要求 1 项 NETFILTER_XT_TARGET_REJECT（非官方推荐，可开可不开，取决于是否修正清单）。
- 建议：若 fork oki 跑 Actions，先把 `config/droidspaces_options.txt` 按官方 GKI 清单修正（加上 IP_NF_TARGET_REJECT、IP6_NF_TARGET_REJECT，删掉或单列 NETFILTER_XT_TARGET_REJECT），否则 ABI 报告和配置验收会与官方“要求页面”不完全对应。

### 3.2 TanCan 结果的表述（P2）

- README 实证是：10 个关键 vendor 模块（msm_drm、qca_cld3_peach_v2、camera、camera_extension、btpower、ipam、rmnet_core、cnss2、cfg80211、wlan_firmware_service）全部加载；WiFi 连 5G、相机可用；ping 223.5.5.5 与 www.baidu.com 0% 丢包；602 个模块加载、0 个 disagrees about version。
- **没有**“蓝牙配对/通话/基带业务”的单独实测记录。报告“Wi-Fi、相机、蓝牙、基带等关键功能正常”应改为“关键模块加载正常，Wi-Fi/相机/联网已实测；蓝牙、基带业务未单独验证”。

### 3.3 附录证据命令笔误（P2）

- 报告 10.1 节 `diff <(sort baseline/stock.config) <(sort /proc/config.gz)` 写错：`/proc/config.gz` 是压缩文件，应改为 `diff <(sort baseline/stock.config) <(zcat /proc/config.gz | sort)`。

---

## 4. 关键遗漏（建议补进方案）

### 4.1 oki 仓库已有配套脚本，阶段 2/3 可直接复用（P1）

- `scripts/trust_stock_cert.sh`：把原厂模块签名证书加入 `CONFIG_SYSTEM_TRUSTED_KEYS`，在保留 `MODULE_SIG_PROTECT=y` 的前提下让 system_dlkm 96 个签名模块继续验签通过（vendor_dlkm 464、vendor_boot 520 未签名）。报告阶段 1 第 7 步只写了“处理 MODULE_SIG_PROTECT 与证书信任”，可以直接点名这个脚本。
- `scripts/package_boot.sh` + `tools/bootimg.py`：在手机侧用 magiskboot 把 `Image` 塞回原厂 boot 并逐字节校验（解包后的 kernel 必须等于编译产物 `Image`），自动去掉拆出的 `kernel_dtb` 以免把原厂 dtb 拼到新 Image 后面。报告阶段 2 可以改为“直接用该脚本”。
- `scripts/verify_device.sh`：刷后自动查 uname/proc_version、Root、配置项、`/proc/self/ns`、keyring、dmesg 模块错误、已加载模块与基线差异、unshare/devtmpfs/mqueue 探测，`--stress` 做 PID namespace 压测。注意它的 Root 检查预期是 `kernelsu` 模块，本机 Magisk 会显示没有 kernelsu——属预期，不是故障。
- `scripts/apply_fengchi.sh` + workflow 的 `fengchi` 开关：可打非官方泄露的 HMBIRD（风驰）调度补丁（运行期下载、SHA256 校验、不入库）。报告风险表提到“缺失风驰调度器”，但没提仓库已有这个可选项；若要追原厂调度性能，需要单独评估代码来源与 ABI 风险。
- `FINDINGS.md` 里对 vbmeta 的分析比报告更具体：`boot` 是 vbmeta_a 里的 **CHAIN**（一加签名 footer，公钥 60ce3de1…），`init_boot` 是 **HASH** 描述符且已因 Magisk 不匹配但仍正常开机；保留原厂 footer 时只是 `ERROR_VERIFICATION`（哈希不符），与当前 init_boot 同类，解锁机可继续启动。报告阶段 2 的“理论上”可升级为“有 init_boot 先例与 FINDINGS 分析支持，但需实机确认”。

### 4.2 备份现状（P1，阶段 0 未满足）

- 实测手机上已有：`/data/local/tmp/boot_a.img`（100,663,296 B，sha256 `<BOOT_IMG_SHA256>`）与 `/data/local/tmp/init_boot_a.img`（8,388,608 B，sha256 `<INIT_BOOT_IMG_SHA256>`），与在线分区逐字节一致（`cmp` 通过）。
- **只在手机内部存储**，手机变砖时可能取不出；**没有任何 vbmeta 备份**（`vbmeta_a` 分区本身 65,536 B，sha256 `30790f5903d18dc64caab8e2b5e6f82bf3f623eb6255e99c48e9780166ca77d4`）。
- 建议阶段 0 改为：`adb pull` 两份镜像 + `su -c 'dd if=/dev/block/by-name/vbmeta_a'`（以及 vbmeta_b）到电脑离线保存，记录 SHA256；这一步完成前“回滚流程可用”不成立。

### 4.3 编译环境落地（P1）

- 本机 PC：没有 WSL 发行版；C: 可用约 13 GB、G: 约 46 GB；有 adb、fastboot 37.0.1、gh CLI（已登录，具备 repo 权限）。
- 结论：本地编内核不现实，实际路径应写成“**公开 fork + GitHub Actions 手动触发**”（`gh repo fork` → `gh workflow run build.yml -f variants=both`）。公开仓库的 Actions 标准 runner 足够用；workflow 单 job 超时 350 分钟，产出 `stock`、`droidspaces`、`abi-report` 三组 artifacts。
- 建议报告阶段 1 增加具体命令/入口，而不是“云端/电脑上编译”。

### 4.4 USER_NS 与 008 补丁（P2）

- 官方推荐清单默认开启 `CONFIG_USER_NS`；一旦开启，008 `guard-user-ns-for-non-root` 就是**必带**而非“按需”。
- 如果嫌攻击面不想开 USER_NS，可以只在清单里 skip 它：特权容器仍可启动；但非特权容器、`--allow-sandboxing`（rootless Docker/Podman、Flatpak、bwrap 等）不可用。
- 建议：默认开启 USER_NS + 应用 008；把“skip USER_NS”作为备选而非默认。

### 4.5 MODULE_SIG_PROTECT 的 Plan B（P2）

- oki 路线：保留 `MODULE_SIG_PROTECT=y` + 用原厂证书建立信任（尚未真机验证）。
- TanCan 已验证路线：`MODULE_SIG_PROTECT=n`，Wi-Fi/相机/联网已实测正常（代价是导出保护减少）。
- 建议阶段 3 验收里写明：若 dmesg 出现 `exports protected` / `is rejected` / Wi-Fi 或相机整链加载失败，可回退到 TanCan 已验证的 n 方案重编，并记录取舍。

---

## 5. 未闭环的反证：TanCan 的 `oneplus-13t-kernel-crc-check`（P1）

报告只引用了 oki 的 FINDINGS（“手机模块依赖的 3907 个 vmlinux 符号全部存在且 CRC 一致”），没有提 TanCan 另一个仓库 `oneplus-13t-kernel-crc-check` 的相反说法：

- 该仓库（expected-symbols.json 基线固件写的是 `PKX110_16.0.10.500(CN01)`，不是当前 17.0.0.104）声称：
  - 出厂 vendor_boot_a 的 514 个模块需要 **258 个符号**官方 OSS 源码里不存在（tp_*、cam_*、synx_*、hdcp*、mmrm_*、zs_*_oplus 等）；
  - `walt_rq`、`get_oplus_rq` 两个符号 CRC 漂移（期望 0xaf4e0da5 / 0xfcc2a2c2，公开源码编出 0x9dc93687 / 0x8f15bfff）。
- 我在现机只读核对：这些符号实际由 **vendor_boot 内的预编译模块导出**（kallsyms 里 `synx_create [synx_driver]`、`walt_rq [sched_walt]`、`get_oplus_rq [oplus_bsp_sched_assist]`），所以“源码树里没有”不等于“换内核后缺失”，该仓库的结论不能直接套到 17.0.0.104 的‘只换 boot、保留预编译厂商模块’方案上。
- 但报告也应把这个反证写清楚，并在预检门禁里增加一条可执行检查：**用 oki 构建产物的 `vmlinux.symvers`/导出表，核对 vendor_boot 514 个模块（尤其 msm_drm 依赖的 synx_/hdcp/mmrm_）所需符号是否都在导出表里且 CRC 一致**，而不只是核对 3907 这个汇总数。

**构建路径差异（同样是 P1）**：oki 的 `build_kernel.sh` 只对 `common` 树做 `make gki_defconfig → make Image`（并复现 kleaf 的 KMI 裁剪 + UNUSED_KSYMS_WHITELIST，使 MODULE_SIG_PROTECT 的保护表真正生效）；TanCan 实测能开机的是官方入口 `oplus_build_kernel.sh sun perf`（35 个依赖：common + msm-kernel + modules/devicetree）。两者不是同一条构建路径，而 oki 至今没有真机启动记录。建议：

- Plan A：按 oki workflow 跑出 Image + abi-report 做预检；
- Plan B（兜底/优先）：以 TanCan 官方入口框架合入 Droidspaces 配置 + 001/007/008 补丁重建，或至少把“common-only Image 与官方入口 Image 的差异”核对清楚；
- 不要把 oki 的 ABI 报告当成“可开机”证据。

---

## 6. 对阶段 0–5 的逐条意见

| 阶段 | 复核意见 |
|---|---|
| 0 准备与冻结 | 补：把 boot_a.img / init_boot_a.img 拉到电脑 + 补 vbmeta_a（建议含 vbmeta_b）离线备份并记 SHA256；重启进 fastboot 做“只读确认”需用户选时机（会重启手机），不建议与备份同一步默认执行。 |
| 1 编译与预检 | 补：fork 公开仓库跑 Actions；修正选项清单；008 改为默认必带；点名 trust_stock_cert.sh 与 kleaf KMI 裁剪逻辑；增加 vendor_boot 514 模块符号核对；增加 TanCan 官方入口 Plan B。 |
| 2 打包 | 补：直接用 `scripts/package_boot.sh` + `tools/bootimg.py`（手机侧 magiskboot，解包回验字节一致）；核对镜像 ≤ 100,663,296 B；AVB 说明升级为“保留原厂 footer → 仅哈希不符，参照已修补的 init_boot 先例”。 |
| 3 刷入与验证 | 补：刷前 `fastboot getvar current-slot` / `fastboot getvar unlocked` 只读确认；刷后可用 `scripts/verify_device.sh --stress`（Root 检查项对 Magisk 不适用）；写明 MODULE_SIG_PROTECT=n 的回退选项。 |
| 4 安装容器 | 无重大错误。确认点：Magisk 下 Droidspaces 后端以开机模块 `/data/adb/modules/droidspaces` 方式启动 daemon（已核对源码/文档）；卸载 App 不影响容器（官方文档确认）。 |
| 5 回滚 | 正确。补一句：回滚用的 boot 备份就是当前同版本分区镜像，不涉及降级/ARB 风险；不要重锁 BL。 |

---

## 7. 修订后的下一步建议

1. 按本意见修订报告（P1 项全部修正，P2 项顺手改）。
2. 把 boot_a.img、init_boot_a.img 拉到电脑，补 vbmeta_a 备份，记 SHA256（只读，不改手机）。
3. Fork oki 仓库（公开）→ 修正 `config/droidspaces_options.txt` → 跑 Actions（variants=both, fengchi=false）→ 读 `abi-report` 与新增的 vendor_boot 符号核对。
4. 全部门禁通过后，再单独向用户确认是否执行阶段 3 刷机。
