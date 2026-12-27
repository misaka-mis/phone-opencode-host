# Third-Party Notices

本仓库只包含本人原创或改写的宿主脚本、MCP 适配器、技能与实测文档，**未内置（vendored）任何第三方源码或二进制**。以下列出本方案对接、部署或参考的开源项目与作者：

| 项目 | 上游仓库 / 作者 | 许可证 | 本仓库使用方式 |
|---|---|---|---|
| OpenCode | [anomalyco/opencode](https://github.com/anomalyco/opencode) | MIT | 目标宿主运行时；本仓库提供启动封装、MCP 与技能 |
| Open-AutoGLM | [zai-org/Open-AutoGLM](https://github.com/zai-org/Open-AutoGLM)（智谱 AI） | Apache-2.0 | 概念与模型生态来源 |
| Open-AutoGLM-Android | [xinzezhu/Open-AutoGLM-Android](https://github.com/xinzezhu/Open-AutoGLM-Android) | 仓库 `LICENSE` 为 **GPL-3.0**（README 标注 MIT，以官方仓库 `LICENSE` 为准） | `mcp/phone-autoglm-mcp.mjs` 对接本地 `127.0.0.1:18082` 桥接接口 |
| Mobilerun Portal（原 Droidrun） | [droidrun/mobilerun-portal](https://github.com/droidrun/mobilerun-portal) | 以官方仓库各分支协议为准（核心框架 MIT） | 前代 `mcp/phone-portal-mcp.mjs` 对接接口（现已退役） |
| DSHA | [DSH-APP/DSHA](https://github.com/DSH-APP/DSHA) | MIT（内含第三方依赖见上游声明） | `skills/dsha-device-guide` 与迁移报告参考来源 |
| Droidspaces-OSS | [ravindu644/Droidspaces-OSS](https://github.com/ravindu644/Droidspaces-OSS) | 以官方仓库为准 | `99-droidspaces-autostart.sh` 与可行性报告所对接容器框架 |
| op13t-droidspaces-oki | [ssyclr/op13t-droidspaces-oki](https://github.com/ssyclr/op13t-droidspaces-oki) | 以官方仓库为准 | DroidSpaces 内核研究参考 |
| oneplus-13t-coloros17-kernel-build / crc-check | [TanCan1998](https://github.com/TanCan1998/oneplus-13t-coloros17-kernel-build) | 以官方仓库为准 | OnePlus 13T 内核构建与 CRC 校验参考 |
| HMA-OSS | [frknkrc44/HMA-OSS](https://github.com/frknkrc44/HMA-OSS) | 以官方仓库为准 | 架构文档提及的宿主应用 |
| AVNC | [gujjwal00/avnc](https://github.com/gujjwal00/avnc) | 以官方仓库为准 | 文档提及的 Android VNC 客户端 |
| superpowers | [obra/superpowers](https://github.com/obra/superpowers)（Jesse Vincent） | MIT | 仅在架构文档中提及，未复制其源码 |
| opencode-output-styles | [capyBearista/opencode-plugins](https://github.com/capyBearista/opencode-plugins) | MPL-2.0 | 仅在架构文档中提及，未复制其源码 |
| cloudflared | [cloudflare/cloudflared](https://github.com/cloudflare/cloudflared) | Apache-2.0 | `64-mcode-cloudflared.sh` 调用外部二进制 |
| Termux / proot / Alpine Linux / Magisk / Zygisk Assistant / PlayIntegrityFix | 各自官方开源社区 | 各自官方许可证 | 运行环境组件，本仓库不打包 |
| pngjs | [pngjs/pngjs](https://github.com/pngjs/pngjs) | MIT | `mcp/zzz-combat.mjs` 与 `mcp/zzz-observe.mjs` 的外部 npm 依赖 |
