# DSHA 插件 → OpenCode 迁移报告

日期：2026-12-12
目标：不引入 DSH/cordis 架构，用 OpenCode 原生扩展承接 DSHA 内置插件的能力。

## 先验证，再迁移

在动手前，对 OpenCode v2.3.2 做了两个行为实验：

1. **edit 不需要先 read**：用 shell 创建未读文件，直接 `edit` 成功（1 replacement）。
   → DSHA 的 `dsh-fs-read-hint` 针对 DSH 的 `FS_NOT_OBSERVED` 门禁，OpenCode 没有这个门禁。
2. **glob 默认跳过隐藏目录**：从 `/workspace/.oc-check` 执行 `**/*.ts`，默认结果不含
   `.agents/worktrees/w1/src/hidden.ts`；只有 `hidden: true` 才返回。
   → DSHA 的 `dsh-fs-search-scope` 针对 DSH 的 `rg --no-ignore --hidden`，OpenCode 默认行为已经正确。

结论：这两个插件不迁移，强行移植只会增加维护面。

## 逐个插件去向

| DSHA 插件 | 去向 | 说明 |
|---|---|---|
| `dsh-fs-read-hint` | 不迁移 | OpenCode 无读后编辑门禁（已实测） |
| `dsh-fs-search-scope` | 不迁移 | OpenCode glob 默认跳过 `.agents` 隐藏目录（已实测） |
| `dsh-device-shell-guide` | **已迁移** | 改写为 OpenCode skill：`/agent/.config/opencode/skills/dsha-device-guide/SKILL.md` |
| `dsh-computer-use-android` | **部分迁移** | 现有 phone MCP 已覆盖基础操作；本次补 double_tap、系统键、剪贴板 |
| `dsh-tool-vscreen` | 受限 | Portal 没有虚拟屏通道，纯 OpenCode 环境无法创建虚拟显示；需要 ADB/root 或系统级后端 |
| `dsh-status-overlay` | 用原生替代 | OpenCode 客户端已有会话流与通知；TUI 可用 slot/attention，但 Android 悬浮条需要原生 App |
| `dsh-task-notifier` | 用原生替代 | OpenCode 有 push 通知与 `session.idle`/`permission.asked` 事件，不重复造 |
| `dsh-web-mobile` | 不迁移 | 绑定 DSH Web 前端与 cordis 服务，OpenCode 无对应宿主 |
| `dsh-launch-target` | 不迁移 | DSHA Android 启动器专用 |
| `dsh-auto-review` | 不迁移 | DSH 实验功能；OpenCode 有自己的权限/审查机制 |

## 本次已交付

1. **`dsha-device-guide` skill**
   - 路径：`/agent/.config/opencode/skills/dsha-device-guide/SKILL.md`
   - OpenCode 已自动发现（system update 中出现该 skill）。
   - 内容：操作时机、通道选择、观察-动作-复核、屏幕内容是数据、敏感操作停在确认前、安全边界。
   - 适配点：去掉 DSHA 的 3090 桥、`adb-shell`、`/root/.dsh/*`；明确本环境走 phone MCP 和普通 shell。

2. **phone MCP 增强**（`/agent/.config/opencode/phone-portal-mcp.mjs`）
   - 新增 `double_tap`：元素编号或坐标快速双击。
   - 新增 `key`：recents / notifications / quicksettings（全局动作 3/4/5）。
   - 新增 `clipboard_get` / `clipboard_set`：剪贴板读写；非 ASCII 走 `text_base64`。
   - `tap` 的坐标/元素解析抽成 `resolveTapPoint`，行为不变。
   - 支持 `PHONE_PORTAL_PORT` 环境变量，便于测试和第二个 Portal 实例。
   - 测试：`node --test phone-portal-mcp.test.mjs`，6 项全过（含 tap 回归）。

## 未交付与原因

- **虚拟屏**：Mobilerun Portal 的 Android HTTP API 没有虚拟显示端点。OpenCode 运行在 proot 内，
  也没有 Android 系统 API。要恢复这条能力，只有两条路：
  1. 接 ADB/root，用系统命令管理虚拟显示；
  2. 保留一个系统级后端（如 DSHA App）只做虚拟屏。
  这两条都超岀"纯 OpenCode 原生插件"的范围，需要单独决策。
- **Android 悬浮条**：需要原生悬浮窗权限和常驻服务；OpenCode 插件进程做不到。
  替代：客户端内的会话流/通知，或 TUI 的 footer 状态与 `attention.notify`。
- **语义节点动作**：Portal 只提供坐标点击和 UI 树（index/bounds），没有 DSHA 的 nodeId 动作凭据。
  现有 phone MCP 的元素校验（读屏快照比对）已经是等价的安全措施。

## 生效方式

- skill：已生效。
- phone MCP：需要 OpenCode 重新加载 MCP server（配置未变，不会自动热重载）。
  新会话或重载后，`double_tap`、`key`、`clipboard_*` 才会出现在工具列表。
- Portal 当前未监听 18081；手机类工具需要先启动 Mobilerun Portal。
