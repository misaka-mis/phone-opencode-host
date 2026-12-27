# 一加 13T Droidspaces 阶段 1 预检结果

- **时间**：2026-12-20 02:40–03:30 CST
- **预检仓库**：https://github.com/misaka-mis/op13t-droidspaces-oki （fork，commit `2807789`：按官方 GKI 清单修正推荐项）
- **结论一句**：`droidspaces` 变体在两次构建里都 **通过 ✅**；整个工作流仍判失败的唯一原因是 `stock` 对照版与原机 BTF 有残差（公开源码 16.0.0 vs 原厂 17.0.0.104 的差异）。**未刷机，手机未改动。**

---

## 1. 两次 GitHub Actions 运行

| 运行 | 触发参数 | 构建结果 | Pre-flash check | 判定 |
|---|---|---|---|---|
| [50524965275](https://github.com/misaka-mis/op13t-droidspaces-oki/actions/runs/50524965275) | variants=both，无风驰 | stock ✅、droidspaces ✅ | ❌ exit 1 | stock 不通过；droidspaces 通过 |
| [50527418036](https://github.com/misaka-mis/op13t-droidspaces-oki/actions/runs/50527418036) | variants=both，fengchi=true | stock ✅、droidspaces ✅ | ❌ exit 1 | stock 不通过；droidspaces 通过 |

### 第一轮（无风驰）
- stock 构建与原机 BTF 差异：`struct rq`、`struct eventpoll`、`struct hid_data`、`struct pkvm_hyp_vm`、`struct task_struct`；配置差 11 项（含 `HMBIRD_SCHED` 手机 y→构建缺失，`SCHED_CLASS_EXT`/`SLIM_SCHED`/`EXT_GROUP_SCHED` 构建多出）。
- 原因：公开 16.0.0 源码没有原厂私有 HMBIRD（风驰）调度器。

### 第二轮（风驰补丁，向原厂对齐）
- 风驰补丁把 `HMBIRD_SCHED=y` 补回并去掉 `SLIM_SCHED`/`SCHED_CLASS_EXT`/`EXT_GROUP_SCHED` 后：
  - **`struct task_struct`、`struct rq` 与原机一致**（不再出现在差异列表）；
  - 残差缩小到 5 个结构体：`eventpoll`（大小 216 vs 200）、`hid_data`（成员偏移）、`pkvm_hyp_vm`（成员差异）、`hmbird_dispatch_q`（缺 `is_fatal_timeout`）、`hmbird_entity`（缺 `reserve`/`swap_cpu`，多 `kf_mask`）；消失结构体 1 个：`hmbird_sched_cluster`；
  - 配置差从 11 项降到 7 项：`ARCH_WANTS_DYNAMIC_TASK_STRUCT`、`CC_CAN_LINK`、`CC_CAN_LINK_STATIC`、`GKI_DYNAMIC_TASK_STRUCT_SIZE`、`GKI_HACKS_FOR_DEBUG_CONFIG`、`GKI_TASK_STRUCT_VENDOR_SIZE_MAX`、`UAPI_HEADER_TEST`（均为构建期/原厂 abogki 配置派生项，非 Droidspaces 选项）。
- 说明：残差来自“公开 16.0.0 源码 + 泄露风驰补丁版本”与原厂 17.0.0.104 构建的固有差异；oki 的门禁要求 stock 对照版能逐结构体复现原机，因此工作流整体仍 exit 1。

---

## 2. droidspaces 变体通过的全部检查（两轮一致）

| 检查 | 结果 |
|---|---|
| 6 项必需配置 | 全部 `=y`：SYSVIPC、POSIX_MQUEUE、IPC_NS、PID_NS、DEVTMPFS、NETFILTER_XT_MATCH_ADDRTYPE |
| 14 项推荐配置 | 全部 `=y`（USER_NS、IP6_NF_NAT、IP6_NF_TARGET_MASQUERADE、MACVLAN、IP_NF_TARGET_REJECT、IP6_NF_TARGET_REJECT、NETFILTER_XT_TARGET_LOG、NETFILTER_XT_MATCH_RECENT、IP_SET、IP_SET_HASH_IP、IP_SET_HASH_NET、NETFILTER_XT_SET、TMPFS_POSIX_ACL、TMPFS_XATTR） |
| 禁止项 | `CFS_BANDWIDTH`、`CGROUP_PIDS` 保持 `n`，与原厂一致 |
| 保护/版本 | `MODULE_SIG_PROTECT=y`、`MODVERSIONS=y`、`SYSTEM_TRUSTED_KEYS="certs/stock_module_signing.pem"` |
| 导出符号（stock→droidspaces） | 9001 → 9007；CRC 变化 0、删除 0、导出属性变化 0；新增 6 个（`from_kgid`、`from_kgid_munged`、`from_kuid`、`from_kuid_munged`、`make_kgid`、`make_kuid`，来自 USER_NS） |
| 手机模块依赖符号 | 6214 个引用，3907 个由 vmlinux 提供：**3907/3907 CRC 一致、0 缺失**（stock 与 droidspaces 都一样） |
| BTF（stock→droidspaces） | 仅 `struct task_struct` 在空隙/预留槽新增成员（`android_kabi_reserved6/7/8` 改为 union 中的 `sysvsem`/`sysvshm`），0 个结构体成员移位或尺寸变化；新增 107 个结构体（IPC/IP_SET 等），0 个消失 |
| 模块签名证书 | Image 内置 2 张（原厂证书 + 新内核自签），原厂证书已包含 |
| 版本串 | 整行与手机 `/proc/version` 一致 |
| Root 字符串 | 无 KernelSU / SukiSU / SuSFS 字符串 |
| `MODULE_SIG_PROTECT` 生效 | 非保护符号 9197（=KMI 清单）、受保护导出 507、未签名模块需要的符号 3279、**会被拒绝 0** |

---

## 3. 产物与 SHA256

| 文件 | 大小 | SHA256 |
|---|---|---|
| `run-50527418036/artifacts/droidspaces/Image`（风驰版，推荐候选内核） | 37,202,432 B | `2dad5fe3da6d2318352b41ddb5dc2be91c5008bc3263fc597e54e60a912a3a2c` |
| `run-50524965275/artifacts/droidspaces/Image`（无风驰版） | 37,136,896 B | `86b4ede287ccf76e5953238de1e978a379c308f8135a5db148ccda2cc29778f9` |
| **`pack-fengchi/new-boot-fengchi.img`（最终候选 boot，风驰版 Image + 原厂 boot_a 容器）** | 100,663,296 B | `9f406300cca2f3f49723c3419da1190a512e195119ab264d10c72ddb8ca07f38` |
| `pack-dryrun/new-boot-dryrun.img`（第一轮无风驰演练包） | 100,663,296 B | `0126df307afe2635ef49ff02d603a5456827d7887790d749a5244740da3dc79b` |
| `backups/boot_a.img`（原厂内核备份） | 100,663,296 B | `<BOOT_IMG_SHA256>` |
| `backups/init_boot_a.img`（现 Magisk Root 备份） | 8,388,608 B | `<INIT_BOOT_IMG_SHA256>` |
| `backups/vbmeta_a.img` | 65,536 B | `30790f5903d18dc64caab8e2b5e6f82bf3f623eb6255e99c48e9780166ca77d4` |
| `backups/vbmeta_b.img` | 65,536 B | `afec10ae30359333a15432706d6a0eb3c4a6bf6e30c9bffb724524ab66522fa1` |
| `droidspaces-v7.6.0/Droidspaces-universal-v7.6.0.apk` | 7,583,052 B | `527aab302928c87622937448c9daebdeb28a558da7ee1422e7b5d0793afcc2a9`（与官方 SHA256SUMS 一致） |

候选 boot 打包校验（package_boot.sh + tools/bootimg.py 全部 ok）：镜像大小不变 100,663,296 B、解包 kernel 与 Image 逐字节一致、kernel 为 raw、ramdisk 仍为空、boot header 各字段不变、AVB footer 存在、vbmeta blob 与原厂逐字节相同、footer 指向镜像数据末尾。

---

## 4. 还没做 / 需要你决定

1. **刷机（唯一高风险步骤，未执行）**：候选镜像已备好，命令为 `fastboot flash boot_a new-boot-fengchi.img`；回滚为 `fastboot flash boot_a backups/boot_a.img`。
   - 需要你点头再刷。原因：若内核无法启动，手机可能进入 bootloop，需要人手动按“音量下 + 电源”进 fastboot 才能回滚（你睡觉时无法完成）。
   - 刷前会用 `fastboot getvar current-slot`、`fastboot getvar unlocked` 再只读确认。
2. 刷后验证：`scripts/verify_device.sh`（Root 检查项对 Magisk 不适用）+ 模块加载/dmesg/关键功能回归。
3. 安装 Droidspaces APK（已下载）、授予 Magisk root、重启一次、安装 Debian/Ubuntu 容器、配置 SSH 端口转发并验证。
4. 备选方案：若不接受 5 个残余结构体差异的风险，可走 TanCan 官方入口框架（common + msm-kernel + modules/devicetree）合入 Droidspaces 配置重编，或等一加公开 17.x 源码后再编。
