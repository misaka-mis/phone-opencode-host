# DSHA → OpenCode 插件迁移与模块拆分现状报告

- 报告日期：2026-12-12
- 核实环境：OpenCode v2.3.2 · Alpine proot · aarch64 · 工作区 `/workspace` · Home `/agent`
- 挂载：`/workspace` · `/agent` · `/sdcard`（/storage/emulated/0，v1.1 实测已挂载）
- 报告性质：基于当前容器内文件、测试输出和已留证据的独立核实；不代替真机验收。

## 一句话结论

主要部件已经从旧工具箱搬进新工具箱，也通上电了；但还没有在真手机上验收，而且剪贴板读取有一个会抄错内容的真实缺陷。准确说法是“基础能力已接通、待验证”，不是“完整迁移”。

## 0. 给外行的导读

可以把这件事想成两次搬家：

1. **第一次搬家**：DSHA 是一个旧的手机 AI 工作台 App，里面自带一批“小插件”（读屏、点按、终端、悬浮条等）。现在把这些插件的能力，能搬的搬到 OpenCode 里。
2. **第二次搬家**：DSHA 的安卓代码本身是一个大单体 App，正在被拆成一块块“积木”（Gradle 模块），方便按需组装。这是另一条线，和上面的 JS 插件不是一回事。

本报告两条线都写，但重点在第一条，因为那边有已经确认、会弄坏数据的问题。

## 1. 结论摘要

| 项目 | 状态 | 说明 |
|---|---|---|
| 设备操作规范（skill） | 已生效 | `dsha-device-guide` 已被 OpenCode 发现并加载；旧 `phone-computer-use` 已移出 skills 目录 |
| 手机遥控器（phone MCP） | 已生效 | 当前会话已有 15 个手机工具；高风险工具已加代码级确认门禁 |
| 新增工具真机验证 | 未完成 | 双击、系统键、剪贴板只在模拟服务器上测过；Portal 当前未监听 |
| 剪贴板读取 | 已修复，待真机验证 | 二次 JSON 解析已移除；21 项离线单测全过，仍需真机复核 |
| 两份手机说明 | 已合并清理 | 统一到 `dsha-device-guide`；旧 skill 备份在 `skills-backup/`，不再被加载 |
| 危险命令拦截器 | 按设计保留 | 它是 `destructive-policy` 的构建期策略源，不列入运行时注册表；按用户决策保留不删 |
| 安卓模块拆分 | 进行中 | M1–M8 已拆出 8 个模块；计划中还有 5 个 |

## 2. 背景：两条线分别是什么

### 2.1 DSHA 的 JS 内置插件

DSHA 的插件清单在 `app/src/main/assets/builtin-plugins.json`。当前注册了 **11 条**：10 个普通插件 + 1 个内部插件（`dsh-app-integration`）。插件目录里另有 **1 个未注册**的 `dsh-destructive-guard`，详见 4.5 节。

### 2.2 DSHA 的安卓代码模块化

仓库 `/workspace/dsha-modular`，分支 `refactor/modularize`，从 DSHA v0.2.2（build357）出发，把大 App 按能力边界拆成 Gradle 模块。当前 HEAD 是 `1c43923`。

这条线拆的是“安卓积木”，不是 JS 插件；两者可以同时存在，互不替代。

## 3. 插件迁移清单与去向

| DSHA 插件 | 作用（外行版） | 去向 | 状态 |
|---|---|---|---|
| `dsh-device-shell-guide` | 告诉 AI 怎么安全操作手机 | 改写成 OpenCode skill `dsha-device-guide` | 已迁移并生效 |
| `dsh-computer-use-android` | 读屏、点击、输入、滑动、截图 | phone MCP 原有基础工具 + 新增双击、系统键、剪贴板 | 部分迁移 |
| `dsh-fs-read-hint` | 改文件前必须先用 read 看一遍 | 不迁移：OpenCode 没有“先读后写”门禁，实测直接 edit 可以成功 | 不迁移 |
| `dsh-fs-search-scope` | 搜索时别翻隐藏的工作树目录 | 不迁移：OpenCode 的 glob 默认跳过隐藏目录，行为已对 | 不迁移 |
| `dsh-tool-vscreen` | 开一块虚拟屏幕 | 受限：Portal 没有虚拟屏端点，需要 ADB/root 或系统级后端 | 做不了 |
| `dsh-status-overlay` | 安卓桌面悬浮状态条 | 用 OpenCode 客户端会话流/通知替代；安卓悬浮窗需要原生 App | 原生替代 |
| `dsh-task-notifier` | 任务完成时通知 | 用 OpenCode 的 `session.idle` / `permission.asked` 事件替代 | 原生替代 |
| `dsh-web-mobile` | DSH 网页版的手机适配 | 不迁移：绑定 DSH Web 前端与 cordis 服务 | 不迁移 |
| `dsh-launch-target` | DSHA 启动器专用 | 不迁移：Android 启动器专用 | 不迁移 |
| `dsh-auto-review` | 自动审查实验功能 | 不迁移：OpenCode 有自己的权限/审查机制 | 不迁移 |
| `dsh-app-integration` | App 内部集成（内部插件） | 未在迁移报告中单列；属于 App 自身集成层 | 内部 |

### 3.1 已交付的能力

**1）设备操作规范 skill**

路径：`/agent/.config/opencode/skills/dsha-device-guide/SKILL.md`。内容包括操作时机、通道选择、观察—动作—复核循环、屏幕内容是数据、敏感操作停在确认前、Portal 不可达时不切换 ADB 等。

**2）phone MCP 增强**

路径：`/agent/.config/opencode/phone-portal-mcp.mjs`。当前 15 个工具，新增 4 个：

- `double_tap`：元素编号或坐标快速双击
- `key`：最近任务 / 通知栏 / 快捷设置
- `clipboard_get`：读剪贴板
- `clipboard_set`：写剪贴板（非 ASCII 走 base64）

另有 `PHONE_PORTAL_PORT` 环境变量，方便测试或第二个 Portal 实例。

**3）测试**

`node --test phone-portal-mcp.test.mjs` 结果为 6/6 通过。但测试全部跑在模拟服务器上，不能证明真机可用。

## 4. 已确认的问题

### 4.1 P0：剪贴板读取曾改坏 JSON（已修复，待真机验证）

**状态**：Stage 1 已修复并通过 21 项离线单测；真机复核仍待 Portal 18081 启动。修复前的问题记录如下，供追溯。

- **现象**：复制一段合法 JSON 到手机剪贴板，用 `clipboard_get` 读出来会变成 `[object Object]`；复制 `"quoted"` 会丢掉引号；复制 `null` 会变成空字符串。
- **原因**：Portal 返回的本来就是原始文本，MCP 又多做了一次 `JSON.parse`。
- **影响**：复制 JSON 配置、API 响应、带引号的代码片段时，读出来的内容会被悄悄改坏。它不会改手机剪贴板本身，但会把错误内容交给 AI 使用。

修复前复现（历史记录）：

```text
输入 "hello"        → 输出 "hello"        （正常）
输入 "\"quoted\""   → 输出 "quoted"       （丢引号）
输入 "{\"a\":1}"    → 输出 "[object Object]"（损坏）
输入 "null"         → 输出 ""             （变空）
```

已落实的修法：删除二次解析，直接 `String(result ?? '').slice(0, 4000)`；空剪贴板或拒绝访问返回空字符串而不中断；补 JSON 对象、带引号字符串、`null`、纯文本、空剪贴板五类测试。

新增硬护栏：`clipboard_get` 与 `key(name="quicksettings")` 现在必须带 `confirm: true` 和非空 `reason`；否则代码层直接拒绝，不向 Portal 发任何请求。

### 4.2 P1/P2：四个新工具没有真机证据

当前 Portal 未监听 18081（连接返回 `ECONNREFUSED`）。因此以下能力只有代码和模拟测试：

- `key` 的最近任务/通知栏/快捷设置，动作编号 3/4/5 是按 Android 常量推断的；`/global` 还是这台手机 Portal 的私有接口。
- `double_tap` 元素路径现在会在第一次点击后重新读屏校验；如果界面跳变会中止第二次点击。坐标路径仍是两次 `/tap` 加 100ms 等待，实际间隔可能 150–300ms，可能被系统识别成两次单击。
- `clipboard_get` 在 Mobilerun SDK 里注明需要 “Mobilerun Keyboard selected”，工具描述已提示这个前提。
- `clipboard_set` 已补中文等非 ASCII 的 base64 分支测试，但仍需真机验证。

结论：“按钮已经出现”不等于“真机上能用”。

Portal 故障要分两态：状态 A 是端口未监听（`ECONNREFUSED`），提示用户启动 Portal 或检查 Termux 转发；状态 B 是端口 `LISTEN` 但请求超时无响应（Portal 工作线程卡住），需要重启 App 或排查卡死。两种状态不能混成一句“启动 Portal”。证据见 `/workspace/zzz-lab/evidence/portal-timeout.md`。

### 4.3 P2：两份手机说明曾互相打架（已合并清理）

| 文件 | 原问题 | 后果 | 处理 |
|---|---|---|---|
| `phone-computer-use/SKILL.md` | 仍写 “Portal is running at http://127.0.0.1:18081”，并要求用 Python SDK | AI 可能相信通道已开，或选错通道 | 已移出 skills，备份到 `skills-backup/` |
| `dsha-device-guide/SKILL.md` | 工具列表只有旧 9 个；description 还提“受管命令”，但正文说没有 ADB/root | AI 不知道新工具存在，或以为有设备 shell | 已重写，改为以 tools/list 为准 |

已落实：统一到 `dsha-device-guide` 单一入口；明确 phone MCP 优先、Python SDK 仅在用户允许且 phone MCP 不可用时兜底；删除静态“Portal 在运行”断言，改为两态探测；工具清单改为“以当前会话 MCP tools/list 为准”，并标注新增工具在 Stage 2 前“待真机验证”。

### 4.4 P2：computer-use 只迁了一部分

DSHA 的 `dsh-computer-use-android` 有 12 个工具，当前 phone MCP 的覆盖情况：

| DSHA 工具 | 作用 | phone MCP 对应 | 差距 |
|---|---|---|---|
| `android_control` | 任务开始/结束，绑定会话 | 无 | 缺 |
| `android_get_state` | 语义树、treeId/nodeId | `screen` | 部分：无 treeId/nodeId |
| `android_history` | 屏幕活动历史 | 无 | 缺 |
| `android_node` | 按语义节点点击/长按/滚动 | 无 | 缺 |
| `android_screenshot` | 截图 + observationId 凭据 | `screenshot` | 部分：无凭据 |
| `android_read_image` | 读共享存储图片 | 无 | 缺 |
| `android_click` | 坐标点击，需凭据 | `tap` | 部分：坐标路径无凭据 |
| `android_double_click` | 原子双击，需凭据 | `double_tap` | 部分：两次请求 |
| `android_long_press` | 长按 500–5000ms | 无 | 缺 |
| `android_type` | 输入文字 | `type_text` | 有 |
| `android_key` | 系统键 | `key` + `back`/`home` | 部分：3/4/5 未验证 |
| `android_swipe` | 坐标滑动，可设时长 | `swipe` | 部分：固定 350ms、无凭据 |

明确缺的：任务生命周期、屏幕历史、语义节点动作、长按、读取手机图片，以及截图/点击的 observationId 凭据。

### 4.5 已澄清：危险命令拦截器是构建期策略源（保留不删）

`app/src/main/assets/builtin-plugins/dsh-destructive-guard/` 没有列进 `builtin-plugins.json` 的普通插件注册表，但**并非零引用**：

- `tools/build-dsh-runtime.py` 与 `tools/prepare-destructive-policy.py` 会从该目录复制 `destructive.js`、`workdir.js`，构建出 `app/src/main/assets/destructive-policy/`。
- `tools/test-destructive-guard.mjs`、`tools/test-destructive-guard-pipeline.mjs` 直接 import 该目录的模块。
- `docs/plugin-runtime-and-permissions.md` 明确说明：它不在 8 项注册表中，构建时生成 `destructive-policy`，不是可随意卸载的第 9 个普通插件。

结论：它属于**构建期策略源**，按设计不列入运行时注册表，用于生成 `destructive-policy`。按用户决策**保留不删**，保护 `dsha-modular` 构建链不断裂。原报告“放着没插电”的判断作废。

### 4.6 P3：小问题清单

1. **已修复**：`clipboard_set` 拒绝空文本；现在允许空字符串用于清空剪贴板。
2. **已修复**：`clipboard_get` 遇到空剪贴板返回空字符串，不再抛错中断。
3. **已修复**：`clipboard_get` 已加代码级确认门禁（`confirm: true` + 非空 `reason`），skill 也写明读取条件。
4. **已修复**：`key quicksettings` 已加同样的确认门禁，未确认时不会向 Portal 发请求。
5. **已修复**：`double_tap` 元素路径第一次点击后重新读屏校验；界面跳变会中止第二次点击。
6. **已修复**：`key` 改用 `Object.hasOwn`；`__proto__` 已被拒绝。
7. **已修复**：测试缺口已补：非 ASCII 剪贴板、notifications/quicksettings、`__proto__`、双击元素路径与跳变、非法端口。
8. **保留说明**：迁移报告里的“元素校验等价于 nodeId 凭据”仍属过度表述：index 路径有读屏快照校验，坐标路径没有服务端凭据。
9. **已修正**：原报告错别字“超岀”已改为“超出”。

## 5. 安卓模块拆分进度

目标是把一个大 App 拆成可组装的积木。当前已完成 M1–M8，共 8 个模块：

| 模块 | 类型 | 内容 | 主代码类数 | 测试数 |
|---|---|---|---|---|
| `:lib-util` | 纯 Java 库 | 291 个纯逻辑类，零 Android import | 291 | 230 |
| `:core-bridge` | 纯 Java 库 | 认证失败窗口、路由注册表、请求目标解析、连接处理契约 | 4 | 3（13 项） |
| `:lib-bridge` | 纯 Java 库 | 桥握手、连接描述、启动/剪贴板/外链目标证据 | 5 | 0 |
| `:lib-keystore` | Android 库 | KeyVault：Android Keystore + AES/GCM | 1 | 0 |
| `:feature-accessibility` | Android 库 | 读屏基础件：读取预算、节点动作快照、语义节点、窗口几何、读取调度 | 5 | 4（12 项） |
| `:feature-lan` | Android 库 | 局域网代理、鉴权、登录限流、来源与权限判定 | 5 | 5 |
| `:feature-files` | Android 库 | SAF 授权、路径、树遍历、本地文件描述符 | 4 | 5 |
| `:feature-terminal` | Android 库 | Termux 终端核心：缓冲、屏幕、输入/粘贴队列、会话、JNI | 15 | 3 |

边界规则：能力模块只依赖 `:lib-*` 契约，禁止互相 import；跨模块走桥路由或 AIDL；每个模块自带 Manifest、资源和测试；`:app` 通过 ServiceLoader/路由发现能力；只有 `:integration-dsh` 允许依赖 proot/Node/插件。

计划中：`:feature-device`、`:feature-vscreen`、`:feature-overlay`、`:feature-backup`、`:integration-dsh`。

注意：模块拆分完成度不等于功能完成度。拆出来只代表编译边界清楚了，行为仍要靠测试和真机验证。

## 6. 修复清单（按优先级）

| 优先级 | 动作 | 验收标准 |
|---|---|---|
| P0 已完成 | 修 `clipboard_get` 的二次 JSON 解析 | JSON 对象、带引号字符串、`null`、纯文本、空剪贴板五类测试全过；21 项离线单测全绿。真机复核待 Stage 2 |
| P1 | 真机验证 `key` 3/4/5、`double_tap`、`clipboard_*` | 每次只做一个动作，读屏复核；截图/录屏留证。验证通过前，报告和 skill 都写“待验证” |
| P1 已完成 | 合并/清理两份手机 skill | 只剩 `dsha-device-guide` 一个入口；旧 skill 移到 `skills-backup/`，不再加载；工具列表以 MCP tools/list 为准 |
| P2 | 补 computer-use 对照表与缺口说明 | 明确列出缺的 5 类工具和 observationId 凭据；不再用“部分迁移”这种模糊说法 |
| P2 已闭环 | 处理 `dsh-destructive-guard` | 已确认是 `destructive-policy` 的构建期策略源，按设计不列入运行时注册表；用户决策保留不删，报告已更正，构建链保持不变 |
| P3 已完成 | 清理 4.6 的小问题 | 空剪贴板、敏感面板确认、双击二次校验、原型链、测试缺口均已处理 |
| P3 | 继续模块拆分 | 按 `docs/MODULES.md` 的边界规则推进；每个模块自带测试，禁止能力模块互相 import |

## 7. 证据与复现

### 7.1 关键文件

- 迁移报告：`/workspace/opencode-extras/dsha-to-opencode-report.md`
- 独立审计：`/workspace/opencode-extras/dsha-opencode-migration-audit-2026-12-12.md`
- phone MCP：`/agent/.config/opencode/phone-portal-mcp.mjs`
- phone MCP 测试：`/agent/.config/opencode/phone-portal-mcp.test.mjs`
- 新 skill：`/agent/.config/opencode/skills/dsha-device-guide/SKILL.md`
- 旧 skill 备份：`/agent/.config/opencode/skills-backup/phone-computer-use/SKILL.md`
- 插件清单：`/workspace/dsha-modular/app/src/main/assets/builtin-plugins.json`
- 危险命令策略源：`/workspace/dsha-modular/app/src/main/assets/builtin-plugins/dsh-destructive-guard/`
- 策略构建产物：`/workspace/dsha-modular/app/src/main/assets/destructive-policy/`
- Portal 卡死证据：`/workspace/zzz-lab/evidence/portal-timeout.md`
- 模块说明：`/workspace/dsha-modular/docs/MODULES.md`

### 7.2 复现命令

```bash
# phone MCP 测试
cd /agent/.config/opencode
/usr/bin/node --test phone-portal-mcp.test.mjs

# 检查 Portal 状态
netstat -ltn | grep 18081
curl -s -o /dev/null -w '%{http_code}\n' --max-time 2 http://127.0.0.1:18081/state

# 看两份 skill 的冲突点
sed -n '1,12p' /agent/.config/opencode/skills/phone-computer-use/SKILL.md
sed -n '1,25p' /agent/.config/opencode/skills/dsha-device-guide/SKILL.md

# 模块测试（需要 Android SDK）
cd /workspace/dsha-modular
./gradlew :feature-lan:test
./gradlew :feature-files:test
```

## 8. 术语表

| 词 | 外行解释 |
|---|---|
| DSHA | 旧的安卓手机 AI 工作台 App，自带一批插件 |
| OpenCode | 现在用的 AI 编程/操作环境，运行在手机的 proot 容器里 |
| 插件 | 给 AI 增加能力的“小工具”，比如读屏、点按、终端 |
| skill | 给 AI 看的“操作说明书”，规定什么时候用什么工具、哪些事不能做 |
| MCP | AI 和外部工具之间的标准接口；phone MCP 就是手机遥控器这一头 |
| Portal | 手机上的本地服务，负责真正执行读屏、点击、截图 |
| Gradle 模块 | 安卓代码的“积木”，可以单独编译、按需组装 |
| rclone | 命令行云盘同步工具，本报告用它上传到 Google Drive |

---

本报告由 OpenCode 生成并更新。初版基于 2026-12-12 容器内的文件、测试输出和已有审计记录；Stage 1 更新补入 MCP 修复、确认门禁、skill 合并与 destructive-guard 的引用核查结果；Stage 3B 更新补入 M7（`:core-bridge`）与 M8（`:feature-accessibility`）的模块拆分进度。真机验收完成前，4 个新增工具仍标记为“待真机验证”。
