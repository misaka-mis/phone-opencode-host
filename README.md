# phone-opencode-host

在 Android 17（OnePlus 13T / Termux + Alpine proot）上自托管 **OpenCode Agent** 的宿主控制脚本、Magisk `service.d` 看护脚本、手机操控 MCP 适配器、设备操作规范技能以及架构/迁移实测报告。

> 说明：本仓库已做脱敏处理（私人域名、ADB 序列号、局域网/容器 IP、UID 及镜像校验和已替换为占位符或环境变量），**不包含任何密钥、令牌、数据库、APK 或第三方二进制/源码**。

## 目录结构

| 目录 | 说明 |
|---|---|
| `host/` | Termux 侧统一入口 `control`、`install`、`restart-opencode.sh`、自检脚本与模型配置模板脚本 |
| `service.d/` | Magisk 开机自启与看护脚本（`50-dsh.sh`、`54-portal-firewall.sh`、`55-flclash-watch.sh`、`59-pkx-fixed-ports.sh`、`60-pkx-opencode.sh`、`62-openautoglm-bridge-autostart.sh`、`63-mcode-gateway.sh`、`64-mcode-cloudflared.sh`、`99-droidspaces-autostart.sh`、`adb-tcp.sh`、`post-fs-data.sh`） |
| `mcp/` | 手机端 MCP 适配器与离线单元测试：`phone-autoglm-mcp.mjs`（现役 18082）、`phone-portal-mcp.mjs`（前代 18081）、`root-gateway-mcp.mjs`，以及 `AGENTS.md` / `CHINESE-THINKING.md` 规范模板 |
| `skills/dsha-device-guide/` | 从 DSHA 迁移并适配为 OpenCode 原生格式的手机安全操作技能 |
| `droidspaces/` | DroidSpace Ubuntu 容器内 Antigravity App + Xvfb/x11vnc `systemd` 自启脚本 |
| `docs/` | 架构快照、DSHA → OpenCode 迁移与审计报告、DroidSpaces 可行性/预检/部署报告 |

## 快速说明与环境变量

在部署到自己的 Android 设备前，请替换或通过环境变量注入以下参数：

- `OPENCODE_HOST`：宿主仅本机可达的 loopback 别名 IP（脚本默认 `10.253.75.1`，可自行调整；搭配 `iptables` 禁止非 `lo` 入站）。
- `TERMUX_UID`：你的 Termux 应用真实 UID（可用 `id -u` 在 Termux 中查看）。
- 手机通道默认对接 [openautoglm-bridge](https://github.com/misaka-mis/openautoglm-bridge)（监听 `127.0.0.1:18082`），Bearer Token 通过独立文件读取，请勿提交到 Git。

运行 MCP 离线单元测试（Node.js 20+，需安装 `pngjs` 供同源复用的 `zzz-combat.mjs` / `zzz-observe.mjs` 使用；`phone-autoglm-mcp.test.mjs` 需存在本机测试 token 文件）：

```sh
npm install pngjs
node --test mcp/phone-autoglm-mcp.test.mjs
node --test mcp/phone-portal-mcp.test.mjs
```

## 安全提醒

- `service.d/adb-tcp.sh` 会开启明文 ADB `5555` 端口，仅建议在可信局域网调试环境使用。
- 手机控制 MCP 遵循「先读屏、后操作、再复核；登录/支付/验证码/授权/删除一律交给用户确认」边界。

## 关联仓库

- [openautoglm-bridge](https://github.com/misaka-mis/openautoglm-bridge) — Open-AutoGLM 本地 HTTP 无障碍桥接与看护
- [mcode-gateway](https://github.com/misaka-mis/mcode-gateway) — PC ↔ 手机双向 MCP 网关与反向命令通道
- [prismlab](https://github.com/misaka-mis/prismlab) — 通用多档位 Agent 编排插件
- [android-agent-widgets](https://github.com/misaka-mis/android-agent-widgets) — 桌面控制开关与悬浮状态气泡
- [agy-mobile-a2a](https://github.com/misaka-mis/agy-mobile-a2a) — PC ↔ 手机 Antigravity 双向 A2A 桥接
- [mobile-task-bridge](https://github.com/misaka-mis/mobile-task-bridge) — Android/Termux 出站任务信箱
- [op13t-droidspaces-official](https://github.com/misaka-mis/op13t-droidspaces-official) / [op13t-droidspaces-oki](https://github.com/misaka-mis/op13t-droidspaces-oki) — OnePlus 13T 内核构建

## 许可证与第三方致谢

本仓库原创脚本、适配器与文档采用 [MIT License](LICENSE)。所对接与参考的开源项目、作者与许可证见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
