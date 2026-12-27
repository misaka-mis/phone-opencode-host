# 一加 13T Droidspaces 部署完成记录

- **完成时间**：2026-12-20 17:07 CST
- **设备**：OnePlus 13T（PKX110，国行，ColorOS 17 / Android 17，PKX110_17.0.0.104(CN01)）
- **状态**：已刷入自定义内核并运行 Ubuntu 容器，SSH 可从电脑登录

---

## 1. 内核（已刷入）

- **内核**：6.6.118-android15-8-o-4k（官方入口方案：common + msm-kernel + modules/devicetree，35 官方依赖；Droidspaces 20 项配置 + 001/007/008 补丁 + 原厂证书信任）
- **来源**：https://github.com/misaka-mis/op13t-droidspaces-official 运行 50544470467（全流程 success）
- **刷入**：fastboot flash boot_a pack-official/new-boot-official.img（SHA256 376b534f92d04a1dec1a8c651f5a79b068fdaff81342b943cd3f9dcc59d03da0），槽位 _a
- **刷后验收**：
  - 系统 PKX110_17.0.0.104(CN01) 正常启动（sys.boot_completed=1），SELinux Enforcing
  - Magisk 31.1 Root 正常，现有 4 个模块保留
  - 700 个模块加载（与原厂基线一致）；msm_drm、camera、qca_cld3_peach_v2、btpower、ipam、rmnet_core、cnss2、cfg80211、oplus_bsp_midas、sched_walt、oplus_bsp_sched_assist、oplus_bsp_mm_osvelte、msm_sysstats 等关键模块全部在线
  - dmesg 无版本不符、未知符号、导出拒绝、panic/oops
  - 20 项 Droidspaces 配置全部 =y；MODULE_SIG_PROTECT=y、MODVERSIONS=y

## 2. Droidspaces 后端

- App：com.droidspaces.app v7.6.0（SHA256 527aab30…cc2a9）
- 后端已安装到 /data/local/Droidspaces/bin，Magisk 模块 /data/adb/modules/droidspaces，droidspaces daemon 开机自启运行中
- droidspaces check：MUST HAVE 全部 ✓；RECOMMENDED 中仅 CPU limit（CFS_BANDWIDTH）与 Process limit（CGROUP_PIDS）为预期 ✗（为保 kABI 关闭）；其余（devtmpfs、cgroup v2、cgroup ns、新挂载 API、IPv6 NAT、memory/swap limit、user namespaces 等）全部 ✓

## 3. 容器：ubuntu

- **系统**：Ubuntu 24.04.5 LTS (Noble)，systemd 为 PID 1（systemctl is-system-running = running）
- **配置**：特权容器、NAT 网络、8 GB 稀疏 ext4 镜像、未启用硬件直通/Android 存储/GPU 等附加项
- **位置**：/data/local/Droidspaces/Containers/ubuntu/（rootfs.img + container.config）
- **端口转发**：2222:22/tcp（SSH）、8080:80/tcp（预留给 Web）
- **开机自启**：run_at_boot=1（已实测，见下）

### 开机自启验证与加固（2026-12-20 17:21 CST）

- 实测发现：Droidspaces 模块自带的 `service.sh` 在开机时被 Magisk 调用（`/cache/magisk.log` 有 `droidspaces: exec [service.sh]`），但本次启动未产生任何日志/未启动容器（手动执行同一脚本则正常）。
- 加固方案（不改 App 模块脚本，避免升级覆盖）：新增 `/data/adb/service.d/99-droidspaces-autostart.sh`（755 root，SELinux 标签沿用 `u:object_r:adb_data_file:s0`），在 late_start service 阶段等待 `sys.boot_completed=1`，随后扫描 `/data/local/Droidspaces/Containers/*/container.config` 中 `run_at_boot=1` 的容器并启动（失败重试 3 次，每次间隔 8 秒）；日志写到 `/data/local/Droidspaces/Logs/autostart-service-d.log`。
- 重启验证：手机重启后仍处于锁屏（`RUNNING_LOCKED`）时，hook 在 `boot_completed=1` 后 7 秒成功启动 `ubuntu`（PID 7229）；锁屏状态下通过 `adb forward tcp:2222 tcp:2222` + SSH 登录成功（`PREUNLOCK_SSH_OK`）。
- 结论：容器现在**开机即自动启动并在后台持续运行**，不依赖打开 Droidspaces App、不依赖解锁屏幕；`service.sh` 自启脚本在重启时可能仍不执行，但不影响 hook 兜底。
- **已装软件**：openssh-server（ssh.socket 监听 22）、sudo、curl
- **SSH**：root 公钥登录（PermitRootLogin 默认按密钥允许）

## 4. 从电脑连接

    # 只要 USB 连着手机（或已有 adb 连接）
    adb -s <DEVICE_SERIAL> forward tcp:2222 tcp:2222
    ssh -i "$env:USERPROFILE\.ssh\droidspaces_ubuntu_ed25519" -p 2222 root@127.0.0.1

- 专用密钥：<USER_HOME>\.ssh\droidspaces_ubuntu_ed25519（公钥已写入容器 /root/.ssh/authorized_keys）
- 电脑端也可直接：adb -s <DEVICE_SERIAL> shell "su -c '/data/local/Droidspaces/bin/droidspaces -n ubuntu enter'" 进容器
- 手机端：Droidspaces App → 容器 → ubuntu 卡片 → 终端

## 5. 回滚方式（若以后需要）

    adb -s <DEVICE_SERIAL> reboot bootloader
    fastboot getvar current-slot          # 应为 a
    fastboot flash boot_a "G:\我的云端硬盘\droidspaces-preflight\backups\boot_a.img"
    fastboot reboot

- 原厂 boot_a.img 备份：G:\我的云端硬盘\droidspaces-preflight\backups\boot_a.img（100,663,296 B，SHA256 65310dde…72cb62）
- init_boot_a.img、vbmeta_a.img、vbmeta_b.img 备份同目录，SHA256SUMS.txt 已记录
- 注意：以后 ColorOS OTA 前先回刷原厂 boot；不要重新锁 bootloader

## 6. 已知取舍

- --cpus / --pids-limit 不可用（CFS_BANDWIDTH / CGROUP_PIDS 未开，保 kABI）
- 内核基于公开 16.0.0 源码，无原厂私有 HMBIRD 风驰调度器（与原厂 task_struct、rq 的差异仅在 KABI 预留区，其余 3 个非调度结构体与 TanCan 可开机基线同类）
- 内核版本串与出厂不同（-android15-8-o-4k），属官方入口构建预期
- 仍为解锁 + Magisk：强完整性/反作弊类 App 的检测状态与刷机前一致（本来强检测就过不了）
