# 一加 13T 部署 Droidspaces 可行性调研报告书

- **报告日期**：2026-12-19
- **调研对象**：OnePlus 13T（PKX110，国行，ColorOS 17 / Android 17）
- **调研主题**：通过 Droidspaces-OSS 将手机作为标准 Linux 服务端运行
- **报告性质**：可行性调研；截至本报告生成时**未对手机执行任何系统层改动**
- **主要资料来源**：Droidspaces-OSS 仓库、一加 13T 社区适配仓库、本机 `/proc/config.gz` 与系统文档
- **修订记录**：2026-12-20 依据《2026-12-20-droidspaces-报告复核意见.md》修订：修正推荐选项清单、补充 `op13t-droidspaces-oki` 仓库现成脚本、备份现状、构建路径与预检门禁

---

## 1. 结论摘要

Droidspaces-OSS 是当前最接近“在手机原生运行真 Linux 服务端”的开源方案之一：不需要虚拟机或指令模拟，容器直接使用手机内核，但拥有独立 init（systemd/OpenRC）、网络与文件系统，可运行 SSH、Nginx、Docker 等标准服务。对外部客户端而言，映射出去的服务就是一台普通 Linux 服务器。

但对本机而言：

1. **原厂内核不支持 Droidspaces**。项目要求的 6 项必需内核配置在当前内核中全部缺失，其中 `PID_NS`、`IPC_NS` 缺失会导致容器直接无法启动。
2. **Root 无法补足这些功能**。这些选项在内核编译时决定，缺失意味着对应代码没有编入内核，不是运行时开关。
3. **目前没有可直接刷入的 13T Droidspaces 内核成品**。最贴近的社区工程 `ssyclr/op13t-droidspaces-oki` 仍处于验证阶段，README 明确标注“尚未产出可刷机的内核，请勿刷入”。
4. **技术路线可行，但需要自行编译并替换 `boot` 分区内核**。系统本身、数据、ColorOS 用户空间和 `init_boot` 中的 Magisk 可保留。该工程至今没有真机启动记录；TanCan 已实测可开机的是官方入口构建（common + msm-kernel + modules/devicetree），预检同时把官方入口作为兜底路线。
5. **建议分阶段推进**：先完成“编译 + ABI 预检 + 镜像打包校验”，全部通过并确认回滚方案后再申请刷机；不建议跳过预检直接刷入。预检通过 GitHub Actions 在公开 fork 上执行（本机无 WSL 发行版、磁盘不足以本地编译）。

---

## 2. 背景与目标

目标是在一加 13T 上运行完整 Linux 容器，使手机可以作为标准 Linux 服务端被电脑或其他设备访问，例如：

- SSH 远程登录开发；
- 运行 Web、Git、文件同步、媒体、自动化等服务；
- 在容器内运行 Docker/Podman；
- 通过 Tailscale 或其他方式远程接入。

Droidspaces 方案与现有 Termux + proot Alpine 的区别在于：proot 属于用户态路径翻译/假 root，缺少真正的 init、命名空间和嵌套容器能力；Droidspaces 依赖内核原生容器设施，性能和兼容性更接近标准 Linux 服务器。

---

## 3. Droidspaces-OSS 项目概况

| 项目 | 内容 |
|---|---|
| 仓库 | https://github.com/ravindu644/Droidspaces-OSS |
| 许可证 | GPL-3.0 |
| 本次核对的版本 | v7.6.0（远程标签存在；仓库主分支最近更新 2026-12-16） |
| 形态 | Android App + 约 450 KB 静态后端二进制 |
| 运行方式 | 共享宿主内核的 LXC 风格容器，非虚拟机、非 proot |
| 容器 init | 可运行 systemd、OpenRC 等，作为容器内 PID 1 |
| 嵌套容器 | 容器内可运行 Docker、Podman（需 rootfs 支持，官方推荐 ext4 稀疏镜像） |
| 网络模式 | NAT（默认）、host、gateway、macvlan、none；NAT 支持 `--port` 端口转发 |
| 显示/桌面 | 可选 Termux:X11 / Anland、VirGL/Turnip、PulseAudio |
| 远程接入示例 | 容器内安装 Tailscale + SSH，手机开机自启容器 |
| Root 支持 | KernelSU 推荐，Magisk、APatch 也可用；不支持 SuSFS；GrapheneOS 不支持 |
| 内核要求 | 至少 Linux 3.10；需要命名空间、IPC、cgroup、网络等选项；GKI 5.4+ 需按官方 kABI 方案处理 |
| 安全模型 | 默认容器为特权模式，容器内 root = 手机 root；非特权容器依赖 `USER_NS` |

### 3.1 与本机需求对应的能力

- **标准服务端识别**：容器里可运行标准 OpenSSH、Nginx、systemd 服务；只要端口可达，电脑侧看到的就是常规 Linux 服务。
- **端口转发**：NAT 模式下可用 `--port=22:22`、`--port=8080:80` 把容器端口映射到手机端口。
- **长期运行**：支持开机自启，App 关闭或卸载后容器仍可保持运行。
- **可维护性**：容器为独立 rootfs 镜像，便于备份、迁移和重建。

---

## 4. 本机现状（实测）

### 4.1 设备与系统

| 项目 | 现状 |
|---|---|
| 机型 | OnePlus 13T，型号 PKX110，代号 sun，SoC sm8750（骁龙 8 Elite 级） |
| 系统 | ColorOS 17 / Android 17，`PKX110_17.0.0.104(CN01)` |
| 内核 | `6.6.118-android15-8-g9bc34d5b0c79-abogki537459655-4k` |
| 架构 | arm64，4K 页，GKI 内核 |
| 内存 | 12 GB 物理内存；调研时可用约 5.1 GB（2026-12-20 复核时约 2.7 GB，随负载波动） |
| 存储 | `/data` 220 GB，已用约 159 GB，剩余约 61 GB（复核时已用约 168 GB，剩余约 52 GB） |
| SELinux | Enforcing |
| Bootloader | 已解锁（`verifiedbootstate=orange`） |
| 当前槽位 | `_a`（`/proc/bootconfig` 中 `androidboot.slot_suffix = "_a"`） |
| Root | Magisk 31.1（31100），Zygisk 开启；另有 Zygisk Assistant、Play Integrity Fix、HMA-OSS 等模块 |
| 现有备份记录 | 已核实：手机 `/data/local/tmp/boot_a.img`（100,663,296 B，SHA256 `65310dde…72cb62`）与 `/data/local/tmp/init_boot_a.img`（8,388,608 B，SHA256 `9a1f4c79…c706ed4`）均与在线分区逐字节一致；**但只在手机内部存储，且尚未备份 `vbmeta_a`**（复核时 `vbmeta_a` SHA256 `30790f59…66ca77d4`） |

> 说明：内核版本字符串中的 `android15` 是 GKI 分支标识，不代表 Android 系统版本；本机系统实际为 Android 17。

### 4.2 当前内核配置与 Droidspaces 要求对比

从运行中的 `/proc/config.gz` 读取配置，并与社区 `ssyclr/op13t-droidspaces-oki` 仓库的 `baseline/stock.config` 对照：**内容完全一致（排序后 diff 为 0 行）**，且 `baseline/uname.txt`、`baseline/proc_version.txt` 与本机一致。说明该仓库的基线正是同一机型、同一系统版本。

当前内核缺失的 Droidspaces 编译选项：

| 分类 | 配置项 | 当前状态 |
|---|---|---|
| 必需 | `CONFIG_SYSVIPC` | 未设置 |
| 必需 | `CONFIG_POSIX_MQUEUE` | 未设置 |
| 必需 | `CONFIG_IPC_NS` | 不存在 |
| 必需 | `CONFIG_PID_NS` | 未设置 |
| 必需 | `CONFIG_DEVTMPFS` | 未设置 |
| 必需 | `CONFIG_NETFILTER_XT_MATCH_ADDRTYPE` | 未设置 |
| 推荐 | `CONFIG_USER_NS` | 未设置 |
| 推荐 | `CONFIG_IP6_NF_NAT` | 未设置 |
| 推荐 | `CONFIG_IP6_NF_TARGET_MASQUERADE` | 不存在 |
| 推荐 | `CONFIG_MACVLAN` | 未设置 |
| 推荐 | `CONFIG_IP_NF_TARGET_REJECT` | **已开启（=y）** |
| 推荐 | `CONFIG_IP6_NF_TARGET_REJECT` | **已开启（=y）** |
| 推荐 | `CONFIG_NETFILTER_XT_TARGET_LOG` | 未设置 |
| 推荐 | `CONFIG_NETFILTER_XT_MATCH_RECENT` | 未设置 |
| 推荐 | `CONFIG_IP_SET` | 未设置 |
| 推荐 | `CONFIG_IP_SET_HASH_IP` | 不存在 |
| 推荐 | `CONFIG_IP_SET_HASH_NET` | 不存在 |
| 推荐 | `CONFIG_NETFILTER_XT_SET` | 不存在 |
| 推荐 | `CONFIG_TMPFS_POSIX_ACL` | 未设置 |
| 推荐 | `CONFIG_TMPFS_XATTR` | 未设置 |

**结论**：按 Droidspaces 官方 GKI 清单，6 项必需选项全部缺失；官方 14 项推荐选项中，原厂已开启 `IP_NF_TARGET_REJECT`、`IP6_NF_TARGET_REJECT` 两项（`gki_defconfig` 中同为 `=y`），其余 12 项缺失。`droidspaces check` 会在 PID/IPC 命名空间等必需检查上失败，容器无法启动。

> 清单勘误（2026-12-20）：`ssyclr/op13t-droidspaces-oki` 的 `config/droidspaces_options.txt` 把 `NETFILTER_XT_TARGET_REJECT` 误列为推荐项，并漏列了 `IP_NF_TARGET_REJECT`、`IP6_NF_TARGET_REJECT`（二者原厂已开，漏列无实际影响）。预检所用 fork 已按官方 GKI 清单修正该文件。

其他观察：

- `CONFIG_NAMESPACES=y`、`CONFIG_UTS_NS=y`、`CONFIG_NET_NS=y` 已开启；
- `CONFIG_SECCOMP=y`、`CONFIG_SECCOMP_FILTER=y` 已开启；
- `CONFIG_OVERLAY_FS=y`、`CONFIG_EXT4_FS=y`、`CONFIG_BLK_DEV_LOOP=y`、`CONFIG_FUSE_FS=y`、`CONFIG_TUN=y` 已开启；
- `CONFIG_CGROUPS=y`、`CONFIG_MEMCG=y`、`CONFIG_CPUSETS=y` 已开启；但 `CONFIG_CFS_BANDWIDTH`、`CONFIG_CGROUP_PIDS` 未开启（GKI 上不开启这两个是已知取舍，否则影响 kABI）；
- Android 当前使用混合 cgroup 布局：cgroup2 根控制器仅见 `memory`，cpu/cpuset 等通过 cgroup v1 挂载；后续资源限制需实测确认；
- `CONFIG_MODVERSIONS=y`、`CONFIG_MODULE_SIG=y`、`CONFIG_MODULE_SIG_PROTECT=y` 开启，对自定义内核的厂商模块兼容和签名保护提出额外要求。

---

## 5. 一加 13T 社区适配进展

### 5.1 `ssyclr/op13t-droidspaces-oki`（最贴近本机的 Droidspaces 内核工程）

- 仓库：https://github.com/ssyclr/op13t-droidspaces-oki
- 定位：为一加 13T 国行（PKX110，ColorOS 17）编译开启 Droidspaces 所需选项的内核，尽量保持原厂 kABI。
- 最近提交：2026-10-31（`21ec2c6`）；**没有 Release，没有标签，只有 `main` 分支**。
- README 明确状态：**“正在验证公开源码能否复现原厂 ABI。尚未产出可刷机的内核，请勿刷入。”**
- 基线：与本机完全相同（见 4.2 节）。
- 工具链：原厂 `/proc/version` 中的 clang r510928。
- 源码：`OnePlusOSS/android_kernel_common_oneplus_sm8750` @ `4d611c32bedc`（16.0.0 分支；原厂 17.0.0 构建提交 `9bc34d5b0c79` 未公开）。
- 已准备补丁：
  - `001.GKI-below-6.12-fix_sysvipc_kabi_6_7_8.patch`：GKI 6.6 的 SYSVIPC/IPC kABI 补丁；
  - `007.ghost-task-for-oplus-midas.patch`：处理 `oplus_bsp_midas.ko` 在新建 PID namespace 时可能引发的崩溃；
  - `008.guard-user-ns-for-non-root.patch`：非 root 用户命名空间保护调整。
- 已有 GitHub Actions 工作流：可同时编译 `stock` 与 `droidspaces` 两个变体，并生成 ABI 对比报告、`Image`、`System.map`、配置等产物；**当前不直接产出 `boot.img` 或一键刷机包**。
- 仓库已提供的配套脚本（初版报告未列）：
  - `scripts/trust_stock_cert.sh`：把原厂模块签名证书写入 `CONFIG_SYSTEM_TRUSTED_KEYS`，在保留 `MODULE_SIG_PROTECT=y` 的前提下让 system_dlkm 的 96 个签名模块继续验签；
  - `scripts/package_boot.sh` + `tools/bootimg.py`：在手机侧用 magiskboot 把新 `Image` 装回原厂 `boot`，并做解包后的字节级校验；
  - `scripts/verify_device.sh`：刷后只读验收（uname、配置、命名空间、devtmpfs/mqueue、模块差异、dmesg、`--stress` 压测）；其 Root 检查预期 `kernelsu` 模块，本机 Magisk 环境该项不适用；
  - `scripts/apply_fengchi.sh` + workflow 的 `fengchi` 开关：可选打非官方泄露的 HMBIRD（风驰）调度补丁（运行期下载、SHA256 锁定、不入库），需单独评估来源与 ABI 风险。
- 其 `FINDINGS.md` 声称（尚未由本报告独立复现）：
  - 用公开源码 + clang r510928 编译出的内核，手机模块依赖的 3907 个 vmlinux 符号全部存在且 CRC 一致；
  - 与原厂 Image 共有的 9000 个导出符号，CRC 和导出属性无差异；
  - 但公开源码不是原厂构建所用版本，原厂私有/未公开的 HMBIRD（风驰）调度器内核部分不在公开源码中。
- `FINDINGS.md` 的 vbmeta 分析：`boot` 由 vbmeta_a 的 CHAIN 描述符校验（footer 由一加签名，公钥 `60ce3de1…`）；`init_boot` 是 HASH 描述符且已因 Magisk 修补而不匹配但仍正常开机。保留原厂 footer 只产生哈希不符（`ERROR_VERIFICATION`），与当前 init_boot 同类，解锁设备可继续启动。
- 脚本假设的 Root 形态：README 称 `init_boot` 中由 KernelSU-Next LKM 提供 Root；**本机当前是 Magisk 31.1**，虽然只替换 `boot` 理论上不直接影响 `init_boot`，但需实际确认模块加载、Root 和隐藏方案兼容性。

### 5.2 `TanCan1998/oneplus-13t-coloros17-kernel-build`（可参考的已开机案例）

- 仓库：https://github.com/TanCan1998/oneplus-13t-coloros17-kernel-build
- 该仓库作者用一加公开的 16.0.0 源码 + 官方构建入口（common + msm-kernel + modules/devicetree，35 个依赖），在 ColorOS 17.0.0.104 上实测自编译内核可以开机：10 个关键 vendor 模块（msm_drm、qca_cld3_peach_v2、camera、camera_extension、btpower、ipam、rmnet_core、cnss2、cfg80211、wlan_firmware_service）全部加载，Wi-Fi 连 5G、相机可用、联网 0% 丢包；蓝牙与基带业务未单独实测。
- 该仓库的早期探测仓库 `TanCan1998/oneplus-13t-kernel-crc-check`（基线固件 `PKX110_16.0.10.500(CN01)`）曾声称官方 OSS 源码缺 258 个 vendor_boot 模块所需符号、`walt_rq`/`get_oplus_rq` CRC 漂移；复核时在 17.0.0.104 实机看到这些符号实际由 vendor_boot 预编译模块导出（`[synx_driver]`、`[sched_walt]`、`[oplus_bsp_sched_assist]`），不能直接套用于“只换 boot、保留预编译模块”的方案。**该项需在预检中显式核对 vendor_boot 514 个模块所需符号是否都在导出表内，报告初版未提及此反证。**
- 构建路径差异：`op13t-droidspaces-oki` 只对 `common` 树做纯 `make` 编译且尚无真机启动记录；TanCan 实测可开机的是官方入口构建。预检应把官方入口作为兜底路线（见阶段 1）。
- 但它是 **SukiSU Nova + 原生 SUSFS** 路线，不是 Droidspaces 内核：
  - 未启用 Droidspaces 所需的 6 项配置；
  - 为适配厂商模块关闭了 `CONFIG_MODULE_SIG_PROTECT`；
  - 会把 Root 方案换成 SukiSU 体系，与本机现有 Magisk 31.1 + Zygisk Assistant/PIF/HMA 架构不同；
  - Droidspaces 官方还不支持 SuSFS。
- 因此它只能作为“公开源码在 ColorOS 17 上可开机”的参考证据，**不能直接作为本机 Droidspaces 成品刷入**。

### 5.3 一加官方源码现状

- 本次检查 `OnePlusOSS/android_kernel_common_oneplus_sm8750` 远程分支，13T 相关只看到：
  - `oneplus/sm8750_b_16.0.0_oneplus_13t` @ `4d611c32bedc`；
  - `oneplus/sm8750_v_15.0.2_oneplus_13t`。
- **没有看到 ColorOS 17.0.0 对应的内核源码分支**。
- 本机运行的原厂内核构建于 2026-07-22，提交 `9bc34d5b0c79`，该提交不在公开仓库中。

---

## 6. 推荐实施方案

> 本节仅描述计划，不代表已经执行。所有涉及 `boot` 分区的写入都必须先完成预检、备份，并在用户明确确认后由具备 fastboot 环境的宿主/电脑侧执行；容器内无法直接完成刷机。

### 阶段 0：准备与冻结

1. 确认电脑侧具备可用的 `fastboot`/`adb` 环境，驱动正常，电量充足（复核时：PC 已有 adb、fastboot 37.0.1、gh CLI；无 WSL 发行版，C 盘约 13 GB、G 盘约 46 GB 空闲，本地编译不可行）。
2. 备份并离线保存（复核现状：手机上已有 `boot_a.img`、`init_boot_a.img` 且与在线分区一致，但缺 `vbmeta_a` 备份，且备份只在手机内）：
   - `boot_a`（原厂内核）；
   - `init_boot_a`（现 Magisk Root）；
   - `vbmeta_a`（建议一并备份 `vbmeta_b`）；
   - 把上述镜像 `adb pull`/`dd` 到电脑离线保存，记录各分区 SHA256。
3. 回滚可用性确认：重启进 fastboot 做只读确认（`fastboot getvar current-slot`、`fastboot getvar unlocked`）需用户选择时机，会重启手机但不变更分区。
4. 记录当前 Root 模块、SELinux 策略与隐藏方案状态；收集当前已加载厂商模块列表作为基线。

### 阶段 1：内核编译与 ABI 预检（不刷机）

1. 公开 fork `ssyclr/op13t-droidspaces-oki`，在 fork 中先按官方 GKI 清单修正 `config/droidspaces_options.txt`（加入 `IP_NF_TARGET_REJECT`、`IP6_NF_TARGET_REJECT`，去掉 `NETFILTER_XT_TARGET_REJECT`）。
2. 通过该仓库的 GitHub Actions 手动触发 `build.yml`（`variants=both`、`fengchi=false`），使用锁定版本的源码 `4d611c32bedc`、clang r510928 与补丁；单 job 超时 350 分钟，产出 `stock`、`droidspaces`、`abi-report` 三组 artifacts。
3. 编译两个变体：`stock` 对照版与 `droidspaces` 变体。
4. 必须包含：
   - 001 GKI kABI 补丁（缺失直接开机死循环/ABI 破坏风险；如仍 bootloop，可按官方文档换同目录的 1_2_3 / 3_4_5 填充槽版本）；
   - 007 `oplus_bsp_midas` 补丁（13T 特有，PID namespace 压测必需）；
   - 008 user namespace 补丁（默认清单开启 `CONFIG_USER_NS`，因此必带；若明确 skip `USER_NS` 才可省略，代价是非特权容器与 `--allow-sandboxing` 不可用）。
5. 不开启 `CFS_BANDWIDTH`、`CGROUP_PIDS`（GKI ABI 敏感，除非同步重编全部厂商模块且能完整校验）。
6. 构建脚本须复现 kleaf 的 KMI 裁剪（`TRIM_UNUSED_KSYMS` + `UNUSED_KSYMS_WHITELIST`），否则 `MODULE_SIG_PROTECT` 的保护表为空、保护实际不生效（见仓库 `FINDINGS.md` 与 `build_kernel.sh`）。
7. 导出并检查编译后配置：确认必需 6 项均为 `=y`，核对推荐项；`trust_stock_cert.sh` 必须生效（把原厂模块签名证书加入 `CONFIG_SYSTEM_TRUSTED_KEYS`），避免 system_dlkm 模块验签失败。
8. 对比 ABI 报告与导出表：
   - 3907 个模块符号 CRC/存在性一致；
   - **新增门禁**：用 `vmlinux.symvers`/导出表核对 vendor_boot 514 个模块（尤其 `msm_drm` 依赖的 `synx_*`/`hdcp*`/`mmrm_*`）所需符号均在导出表且 CRC 一致；
   - 导出符号与白名单符合预期；保护导出表 507 项与原厂一致；
   - `uname -r`、`/proc/version` 与基线一致（或明确接受差异）。
9. 记录产物 SHA256：`Image`、`System.map`、`.config`、ABI 报告、日志。
10. **兜底路线（Plan B）**：`op13t-droidspaces-oki` 只编译 `common` 树纯 `make`，至今无真机启动记录；TanCan 实测可开机的是官方入口（common + msm-kernel + modules/devicetree，35 个依赖，云端约 47 分钟）。若 oki 构建产物无法满足门禁或首次启动失败，改以 TanCan 官方入口框架合入 Droidspaces 配置与 001/007/008 补丁重建。
11. **MODULE_SIG_PROTECT 回退选项**：若刷后出现 `exports protected`/`is rejected`、Wi-Fi 或相机整链加载失败，可改用 TanCan 已验证的 `CONFIG_MODULE_SIG_PROTECT=n` 方案重编（减少导出保护，需记录取舍）。
12. **Go/No-Go 门禁**：任何必需项缺失、ABI 报告有差异、vendor_boot 符号核对未通过或编译告警无法解释，停止，不进入刷机阶段。

### 阶段 2：打包 `boot` 镜像

1. 使用原厂 `boot_a.img` 作为容器，替换内核 `Image`，保留原厂 boot 头/页大小/无 ramdisk 结构，避免把 stock kernel_dtb 等无关数据叠加到新 Image。
2. 直接使用仓库 `scripts/package_boot.sh` + `tools/bootimg.py`：在手机侧以 shell 用户运行 magiskboot，把新 `Image` 装回原厂 `boot.img`（自动丢弃拆出的 `kernel_dtb`，避免把原厂 dtb 拼到新 Image 后），并重新解包校验 kernel 与 `Image` 字节级一致；确认镜像 ≤ 100,663,296 B（boot 分区 96 MiB）。
3. 不修改 `init_boot`、`vendor_boot`、`dtbo`、`super`，不切槽位。
4. 关于 AVB/verity：
   - 保留原厂 boot footer（`boot` 是 vbmeta_a 的 CHAIN 描述符，footer 由一加签名）只产生哈希不符（`ERROR_VERIFICATION`），与当前已被 Magisk 修补且能正常开机的 `init_boot`（HASH 描述符）同类，有先例支持，但仍需实机确认；
   - 若采用 AOSP testkey 重签的 kleaf `boot.img`（如 TanCan 路线），必须按说明执行 `fastboot --disable-verity --disable-verification flash vbmeta`，否则 AVB 链不匹配；会进一步削弱系统完整性，需单独评估；
   - 优先选择对分区改动最少、可验证的打包方案（保留原厂 footer）。

### 阶段 3：刷入与启动验证（需单独确认）

1. 再次核对当前槽位、镜像 SHA256、分区大小；只读确认 `fastboot getvar current-slot` 与 `fastboot getvar unlocked`。
2. 仅写入当前槽位 `boot_a`：例如 `fastboot flash boot_a new-boot.img`。
3. 重启后验证（可直接运行仓库 `scripts/verify_device.sh`，其 Root 检查项对 Magisk 不适用）：
   - 正常进入系统，`sys.boot_completed=1`；
   - 系统版本、槽位正确；
   - `su -c id` 为 root（Magisk 仍正常）；
   - 内核配置必需项存在；
   - 关键厂商模块（Wi-Fi、相机、蓝牙、基带、快充、显示等）加载正常，`dmesg` 无 `disagrees about version`、未知符号、`is rejected`、`exports protected`、panic/oops；
   - 现有 Magisk 模块（Zygisk Assistant、PIF、HMA 等）和 Root 隐藏状态回归检查；
   - 若 Wi-Fi/相机整链加载失败，按阶段 1 第 11 条回退到 `MODULE_SIG_PROTECT=n` 重编。
4. 命名空间功能测试：
   - `unshare -m -u -i -n true`、`unshare -U true`、`unshare -p -f true`；
   - devtmpfs、mqueue 挂载测试；
   - 在确认 007 补丁生效后再做 PID namespace 压测（`verify_device.sh --stress`）并观察 `dmesg`。
5. 若无法开机：立即通过 fastboot 回刷备份的原厂 `boot_a.img`；必要时恢复 `vbmeta_a`。

### 阶段 4：安装 Droidspaces 并搭建服务端

1. 安装 Droidspaces 最新稳定 APK；允许 Magisk 授予 root；由 App 安装后端并写入 `/data/adb/modules/droidspaces`。
2. 按 App 要求重启一次，让开机模块应用 SELinux 规则并启动 daemon。
3. 打开 Requirements 检查，确认 `[MUST HAVE]` 全部通过；检查 `USER_NS` 等推荐项。
4. 从官方仓库或文件安装 Debian/Ubuntu（systemd）容器：
   - 存储选 ext4 稀疏镜像；
   - 首次先用特权容器验证，后续运行不可信负载可用非特权容器；
   - 网络默认 NAT，并配置端口转发（如 `--port=22:22`、`--port=8080:80`）。
5. 容器内安装 OpenSSH、Nginx、Tailscale、UFW 等服务并验证外部访问。
6. 回归检查手机原有功能、Root 隐藏、银行/支付/游戏等敏感 App 是否受影响。

### 阶段 5：回滚方案

- 触发条件：无法开机、关键硬件失效、频繁 panic、Root/隐藏方案不可接受、Droidspaces 检查失败无法修复。
- 操作：
  1. 进入 fastboot；
  2. 回刷 `boot_a.img`（若改过 `vbmeta_a`，一并回刷）；
  3. 重启验证系统恢复；
  4. 不要重新锁定 bootloader；保留解锁状态避免变砖。
- 回滚后按需停用/删除 `/data/adb/modules/droidspaces`。

---

## 7. 代价与风险清单

| 风险/代价 | 说明 | 缓解措施 |
|---|---|---|
| 救砖/无法开机 | 自编内核与厂商模块不兼容、打包错误、ABI 变化均可导致 bootloop | 先 ABI 预检；保留备份并验证 fastboot；只刷 boot 当前槽位；不要锁 BL |
| 无现成成品 | 13T Droidspaces 内核仍在 WIP，需自行构建 | 先在 GitHub Actions/本地完成构建与报告，不刷半成品 |
| 厂商模块兼容 | Wi-Fi、相机、基带、蓝牙、充电、指纹等依赖原厂模块；`oplus_bsp_midas.ko` 在 PID namespace 下可能崩 | 必须带 001 + 007 补丁；核对 3907 符号 CRC；刷后逐项验收 |
| 源码错配 | 系统为 ColorOS 17，官方只公开 16.0.0 源码；17.0 原厂提交不公开 | 接受风险或等待官方 17.0 源码；以 ABI 报告和实测为准 |
| 构建路径/反证未闭环 | oki 仅编译 `common` 树纯 `make` 且无真机启动记录；TanCan 的 `oneplus-13t-kernel-crc-check`（16.0.10.500 基线）曾称缺 258 个符号、`walt_rq`/`get_oplus_rq` CRC 漂移 | 预检增加 vendor_boot 514 个模块所需符号核对；把 TanCan 官方入口作为 Plan B |
| 缺失风驰调度器 | 公开源码不含原厂 HMBIRD 内核部分，性能/功耗可能不同于原厂 | 服务端用途可接受，但需实测发热/续航；不满意可回滚。仓库另有可选 `fengchi` 补丁（非官方泄露代码、运行期下载、SHA256 锁定），如追原厂调度需单独评估来源与 ABI 风险 |
| 安全补丁与完整性 | 非原厂签名内核；可能需关闭 vbmeta/verity；解锁+定制内核可能影响 Play Integrity、银行、支付、反作弊 | 保留备份；刷后逐项测试敏感 App；接受无法通过部分检测 |
| OTA 更新 | OTA 可能覆盖 boot 或因 verity/内核变化失败 | 更新前恢复原厂 boot；每次 OTA 后重新适配编译与验证 |
| Root 体系兼容 | 本机是 Magisk 31.1 + Zygisk Assistant/PIF/HMA；社区脚本默认 KernelSU-Next，且 Droidspaces 不支持 SuSFS | 只换 boot，保留 init_boot Magisk；不换 SukiSU/SUSFS；回归隐藏测试 |
| SELinux/模块冲突 | Droidspaces 安装 Magisk 模块并在重启时应用 SELinux 规则，可能与现有 Zygisk/隐藏模块交互 | 单独验证；保留模块备份；异常时停用模块回滚 |
| 第三方仓库可信度 | WIP 个人仓库、star 少、无 Release；不可直接信预编译镜像 | 只从公开源码自编译；核对 SHA、补丁来源、构建日志；不刷陌生人上传的 boot |
| 容器安全 | 默认特权容器内 root 即手机 root；内核漏洞可影响宿主 | 不可信服务用非特权容器（需 `USER_NS`）；最小权限；不要在容器内随便运行 root 代码 |
| GKI 资源限制 | 不能开 `CFS_BANDWIDTH`、`CGROUP_PIDS`；`--cpus` 和 `--pids-limit` 不可用；Android 混合 cgroup 布局需验证 | 内存限制可用；服务端负载自行限流；避免跑重负载 |
| 长期运行成本 | 12 GB 内存、可用约 5 GB；常驻容器/系统服务耗电发热，手机需长期插电 | 轻量发行版或 Alpine；控制容器数量；关注温度与电池 |
| 网络暴露 | 把 SSH/HTTP 暴露到局域网或公网会增加攻击面 | 优先 Tailscale + 防火墙；不直接暴露公网；强密码/密钥登录 |
| 时间成本 | 编译、ABI 校验、打包、测试需多轮；本地全量编译耗时较长 | 用云端 runner 先做预检；记录产物与哈希，按门禁推进 |
| 存储占用 | rootfs 稀疏镜像、Docker 镜像、备份文件占空间；当前剩约 61 GB | 预留 10–20 GB；容器几张即可；清理不必要镜像 |

---

## 8. 验收标准

刷入前（必须全部满足）：

- [ ] 已确认当前槽位与备份镜像（`boot_a`、`init_boot_a`、`vbmeta_a`）SHA256，且备份已离线保存到电脑；
- [ ] 已确认回滚流程可用；
- [ ] `droidspaces` 变体编译成功，必需 6 项配置均为 `=y`；推荐项清单已按官方 GKI 14 项核对；
- [ ] 001、007、008 补丁已应用且无 fuzz/异常；
- [ ] ABI 报告无符号缺失/CRC 差异；厂商模块基线对照通过；vendor_boot 514 个模块所需符号在导出表内且 CRC 一致；
- [ ] `MODULE_SIG_PROTECT` 保护表生效（507 项受保护导出与原厂一致）且原厂签名证书已信任；
- [ ] 新 `boot.img` 解包后的 kernel 与 `Image` 字节一致，镜像 ≤ 100,663,296 B；
- [ ] 用户明确同意执行刷机。

刷入后（建议至少满足）：

- [ ] 正常开机，无 bootloop/panic/oops；
- [ ] Magisk Root、现有模块与关键隐藏功能正常；
- [ ] Wi-Fi、蜂窝、相机、蓝牙、音频、充电、指纹等关键功能正常；
- [ ] 开机加载模块数接近基线，`dmesg` 无版本错配/未知符号；
- [ ] `unshare` 对 PID/UTS/IPC/mount/network/user 命名空间测试通过；
- [ ] Droidspaces Requirements 的 MUST HAVE 全部通过；
- [ ] Debian/Ubuntu 容器启动，systemd 为 PID 1；
- [ ] 容器内 SSH/HTTP 服务可从电脑通过手机 IP 或 Tailscale 访问；
- [ ] 连续运行观察（建议 24–48 小时）无重启、无崩溃、温控可接受。

---

## 9. 结论与建议

1. **技术上可行，但尚无真机首次启动验证**：主要卡点是内核——原厂 ColorOS 17 内核缺少 Droidspaces 必需的 PID/IPC 命名空间等 6 项配置；官方 14 项推荐中原厂已开 2 项、缺 12 项。
2. **不存在开箱即用路径**：目前 `op13t-droidspaces-oki` 没有可刷成品且无真机启动记录；`TanCan` 的已开机内核是 SukiSU/SUSFS 路线，不能直接替代，但其官方入口构建框架可作兜底。
3. **建议先做零风险预检**：通过公开 fork + GitHub Actions 编译 `droidspaces` 变体，拿到 ABI 报告和配置证据，确认 001/007/008 补丁、vendor_boot 符号与厂商模块兼容；预检通过后再备份并评估刷机。
4. **不建议**直接把第三方预编译 `boot.img` 刷进手机；必须自己核对源码、补丁、配置、哈希与 ABI 报告。
5. **如果不想动内核**：Podroid（免 root，独立 Alpine 虚拟机，有 QEMU/UML/AVF 后端）或继续使用 proot 是更低风险路线；其中本机 `/proc/cmdline` 含 `kvm-arm.mode=protected`，提示存在 pKVM/AVF 支持，Podroid 的 AVF 后端值得另行调研。

---

## 10. 附录

### 10.1 关键证据

```text
# 本机内核
$ uname -r
6.6.118-android15-8-g9bc34d5b0c79-abogki537459655-4k

$ zcat /proc/config.gz | grep -E 'CONFIG_(SYSVIPC|POSIX_MQUEUE|IPC_NS|PID_NS|DEVTMPFS|USER_NS|MACVLAN)'
# CONFIG_SYSVIPC is not set
# CONFIG_POSIX_MQUEUE is not set
# CONFIG_PID_NS is not set
# CONFIG_USER_NS is not set
# CONFIG_DEVTMPFS is not set
# CONFIG_MACVLAN is not set
（CONFIG_IPC_NS 不在配置中）

# 当前槽位
/proc/bootconfig: androidboot.slot_suffix = "_a"

# 基线配置比对
$ diff <(sort baseline/stock.config) <(zcat /proc/config.gz | sort)
（0 行差异）
```

### 10.2 参考链接

- Droidspaces-OSS：https://github.com/ravindu644/Droidspaces-OSS
- Droidspaces 内核配置文档：`Documentation/Kernel-Configuration.md`
- Droidspaces Android 安装文档：`Documentation/Installation-Android.md`
- 一加 13T Droidspaces 内核研究：https://github.com/ssyclr/op13t-droidspaces-oki
- 一加 13T ColorOS 17 可开机自编译内核参考：https://github.com/TanCan1998/oneplus-13t-coloros17-kernel-build
- 一加官方公共内核：https://github.com/OnePlusOSS/android_kernel_common_oneplus_sm8750 （13T 16.0.0 分支 `oneplus/sm8750_b_16.0.0_oneplus_13t`）

### 10.3 术语表

| 术语 | 含义 |
|---|---|
| GKI | Generic Kernel Image，Android 通用内核镜像；厂商模块需与内核保持 kABI 兼容 |
| kABI | 内核二进制接口；结构布局/符号 CRC 变化会导致预编译厂商模块加载失败 |
| `PID_NS` | PID 命名空间；让容器拥有独立进程树和 PID 1 |
| `IPC_NS` | IPC 命名空间；隔离 System V IPC、POSIX 消息队列等 |
| `USER_NS` | 用户命名空间；支持非特权容器/沙箱（本机当前未开启） |
| Droidspaces | 基于内核容器机制、带独立 init 的 Android Linux 容器运行时 |
| proot | 用户态路径翻译方案；无需内核命名空间但不是真正隔离容器 |
| AVF / pKVM | Android Virtualization Framework / 受保护 KVM，可在支持的设备上运行独立 Linux 虚拟机 |
| AVB / vbmeta | Android Verified Boot / 校验元数据；影响系统完整性与刷机校验 |

---

## 11. 阶段 1 预检执行结果（2026-12-20）

- 预检在公开 fork https://github.com/misaka-mis/op13t-droidspaces-oki （commit `2807789`）上通过 GitHub Actions 执行两次：
  - 运行 `50524965275`（无风驰）：stock ✅ / droidspaces ✅；Pre-flash check ❌ —— stock 对照版 BTF 与原机在 `struct rq`、`eventpoll`、`hid_data`、`pkvm_hyp_vm`、`task_struct` 上有差异（公开源码缺 HMBIRD）。
  - 运行 `50527418036`（`fengchi=true`）：stock ✅ / droidspaces ✅；Pre-flash check ❌ —— 风驰补丁使 `task_struct`、`struct rq` 与原机一致，残差为 5 个结构体（`eventpoll`、`hid_data`、`pkvm_hyp_vm`、`hmbird_dispatch_q`、`hmbird_entity`）、1 个消失结构体（`hmbird_sched_cluster`）与 7 项配置派生差异。
- 两轮中 `droidspaces` 变体均 **通过**：20/20 配置项 `=y`；导出符号 0 CRC 变化（新增 6 个 USER_NS 符号）；手机模块依赖的 3907 个 vmlinux 符号 CRC 全一致；BTF 相对 stock 仅 `task_struct` 在预留槽新增；证书、版本串、无 root 字符串、保护表（507 受保护导出、0 个会被拒绝）全部通过。
- 候选 `boot` 镜像已用原厂 `boot_a.img` 容器打包并校验（`new-boot-fengchi.img`，100,663,296 B，SHA256 `9f406300…7f38`）；**尚未刷机**。
- 详细结果与产物清单见 `2026-12-20-droidspaces-阶段1预检结果.md`。

---

*报告完成时间：2026-12-19 17:55 UTC（2026-12-20 01:55 CST）*
*修订时间：2026-12-20 02:40 CST（依据复核意见修订）*
*补充阶段 1 结果：2026-12-20 03:35 CST*
