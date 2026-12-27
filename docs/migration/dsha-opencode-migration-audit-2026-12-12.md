# DSHA → OpenCode 迁移报道书（独立核实版）

- 日期：2026-12-12
- 核实对象：`/workspace/opencode-extras/dsha-to-opencode-report.md`
- 交付物：
  - `/agent/.config/opencode/skills/dsha-device-guide/SKILL.md`
  - `/agent/.config/opencode/phone-portal-mcp.mjs`
  - `/agent/.config/opencode/phone-portal-mcp.test.mjs`
- 环境：OpenCode v2.3.2，proot alpine，aarch64，工作区 `/workspace`，home `/agent`
- 核实方式：复跑测试、端到端 mock Portal、对照 DSHA 源码与文档、检查 skill/配置/端口
- 用途：供其他模型独立复核

> **重要更正**：本报道书第 4.2 节撤回我在审查过程中提出的一条错误意见（关于 `dsh-fs-search-scope`）。请以本报道书为准。

---

## 0. 结论摘要

原报道的交付基本属实：skill 已生效，测试 6/6 通过，tap 重构无回归，当前 MCP 进程确为旧代码。

但有 1 个已确认的功能缺陷、1 组未真机验证的工具、1 处归因过简、1 处 skill 冲突、1 处覆盖度未说明：

| 编号 | 级别 | 问题 |
|---|---|---|
| 3.1 | P1 | `clipboard_get` 对 Portal 返回的字符串再次 `JSON.parse`，会改坏 JSON 剪贴板内容 |
| 3.2 | P1/P2 | `key`、`double_tap`、`clipboard_*` 只有 mock 测试，没有真实 Portal 证据 |
| 3.3 | P2 | Portal 18081 的归因过简：只写“未监听”，忽略了历史上“监听但不响应”的另一种状态 |
| 3.4 | P2 | 两个手机 skill 并存冲突：`phone-computer-use` 仍声称 Portal 在运行并要求 Python SDK |
| 3.5 | P2 | “`dsh-computer-use-android` 部分迁移”没有对照表，缺 5 类工具和截图凭据 |
| 3.6 | P3 | “元素校验等价于 nodeId 凭据”措辞过强：坐标路径完全没有校验 |
| 3.7 | P3 | 若干小问题：空剪贴板、空文本、敏感面板、测试覆盖、错别字等 |

---

## 1. 核实环境

### 1.1 OpenCode 版本

```text
$ opencode --version
opencode v2.3.2
```

### 1.2 容器与挂载

`/proc/11716/cmdline`（当前 OpenCode proot 进程）：

```text
proot -r /data/data/com.termux/files/home/.phone-agent-host/alpine
  -b /dev -b /proc -b /sys
  -b /data/data/com.termux/files/home/.phone-agent-host/workspace:/workspace
  -b /data/data/com.termux/files/home/.phone-agent-host/opencode-home:/agent
  -w /workspace /usr/local/bin/opencode serve --hostname <HOST_LOCAL_IP> --port 49375
```

结论：容器只挂载了 `/workspace` 和 `/agent`，**没有挂载** `/storage/emulated/0` 或 Termux home。这是第 3.4 节和“读手机文件”相关问题的环境背景。

### 1.3 Portal 状态

```text
$ netstat -ltn | grep 18081
（无输出）

$ curl -s -o /dev/null -w '%{http_code}' --max-time 2 http://127.0.0.1:18081/state
000
```

当前 Portal 未监听 18081。

### 1.4 DSHA 源码

`/workspace/dsha-modular`，git HEAD：

```text
1c43923 refactor: TerminalRuntimeProtection 迁入 :feature-terminal
```

内置插件清单：`app/src/main/assets/builtin-plugins.json`，包含 `dsh-computer-use-android`、`dsh-tool-vscreen`、`dsh-status-overlay`、`dsh-task-notifier`、`dsh-fs-read-hint`、`dsh-fs-search-scope` 等。

---

## 2. 原报道属实的部分

以下逐项复跑或对照过：

1. **skill 已生效**：系统 `available_skills` 中存在 `dsha-device-guide`，描述和正文可读。
2. **测试 6/6 通过**：见 6.1 节的完整输出。
3. **tap 重构无回归**：`phone-portal-mcp.mjs.before-observe` 中的 tap 逻辑与新文件中的 `resolveTapPoint` 逐字一致；测试验证 tap 只发送一次 `/tap`。
4. **当前 MCP 进程是旧代码**：当前会话的 phone 工具列表里没有 `double_tap`、`key`、`clipboard_get`、`clipboard_set`。这不等于代码有问题，只说明需要重载 MCP。
5. **`PHONE_PORTAL_PORT` 环境变量**：`phone-portal-mcp.mjs:10-11` 读取并校验；测试用它连接随机端口的 mock server。
6. **OpenCode 事件名**：`session.idle`、`permission.asked`、`session.updated` 在 `/usr/local/bin/opencode` 二进制中可检索到，原报道“用原生事件替代任务通知”的说法有依据。
7. **`dsh-fs-read-hint` 不迁移**：DSHA 文档 `docs/fs-read-hint-plugin.md:9` 说明 DSH 有 `FS_NOT_OBSERVED` 门禁；OpenCode 的 `edit` 不需要先 `read`。结论成立。
8. **`dsh-fs-search-scope` 不迁移**：DSHA 文档 `docs/fs-search-scope-plugin.md:9` 说明 DSH 的 `glob` 固定执行 `rg --files --no-ignore --hidden`，`grep` 不带 `--no-ignore`、`.gitignore` 生效；该插件只接管 `glob`。OpenCode 的 `glob` 默认跳过隐藏目录，实测一致。结论成立。
9. **`dsh-tool-vscreen` 需要系统级后端**：DSHA 的 `dsh-tool-vscreen/lib/server.cjs:5` 读取 `/root/.dsh/.bridge_token`，经 `127.0.0.1:3090/app/vscreen/*` 调 `HttpShellService`；真正的虚拟屏由 App 的 `VirtualScreenManager`/`DisplayManager` 持有。Mobilerun Portal 的 HTTP API 没有对应端点，纯 OpenCode 插件无法复现。原报道结论成立。
10. **`dsh-status-overlay` / `dsh-task-notifier` 的“原生替代”**：DSHA 的悬浮条是 Android 原生 `OverlayController`，任务通知走认证原生桥（`docs/design/terminal-20261025/main-tabs-source-map.md:81-82`）。OpenCode 客户端有会话流/通知，但没有 Android 悬浮条；原报道也明确说了悬浮条做不到。

---

## 3. 问题详情

### 3.1 P1：`clipboard_get` 会改坏 JSON 剪贴板内容

**位置**：`/agent/.config/opencode/phone-portal-mcp.mjs:171-179`

```js
case 'clipboard_get': {
  const result = await portal('/clipboard/get');
  let text = result;
  if (typeof result === 'string') {
    try { text = JSON.parse(result); } catch { text = result; }
  }
  if (typeof text !== 'string') text = String(text ?? '');
  return text.slice(0, 4000);
}
```

**真实协议**：Mobilerun SDK 的 `portal_http.py` 中 `clipboard_text()` 依赖的 `envelope_result()` 注释明确写着 “string results are not JSON-decoded”；`clipboard_text()` 对空剪贴板/拒绝访问返回空字符串。也就是说，Portal 的 `result` 就是原始文本，不应再次解析。

**端到端复现**：用 mock Portal 按真实格式返回 `result: '{"a":1}'`，spawn 当前 `phone-portal-mcp.mjs`，通过 JSON-RPC 调 `clipboard_get`：

```text
Portal result : "{\"a\":1}"
MCP returned  : "[object Object]"
Match         : false
```

纯解析逻辑的其他情况：

```text
"hello"      -> "hello"
"\"quoted\"" -> "quoted"      # 丢引号
"{\"a\":1}"  -> "[object Object]"
"null"       -> ""
```

**影响**：剪贴板里只要是合法 JSON（对象、数组、带引号的字符串、`null`、数字），读出来就会变形。复制 JSON 配置、API 响应、`"use strict"` 这类代码片段时，内容会被悄悄改坏。

**为什么测试没抓到**：`phone-portal-mcp.test.mjs:34` 的 mock 返回 `JSON.stringify('clipboard text')`，即带引号的 `"clipboard text"`；真实 Portal 返回不带引号的 `clipboard text`。测试数据迎合了错误的二次解析，所以 6/6 通过不能证明 `clipboard_get` 正确。

**修法**：按 SDK 协议不再二次解析，直接 `String(result ?? '').slice(0, 4000)`。如果确实要兼容旧版 Portal 的双重编码，只在 `JSON.parse` 结果是字符串且能确认是双重编码时采用，不能把对象/数字/布尔/null 也用上。补测试：JSON 对象、带引号字符串、`null`、纯文本、空剪贴板错误。

---

### 3.2 P1/P2：`key` / `double_tap` / clipboard 没有真实 Portal 证据

**位置**：

- `phone-portal-mcp.mjs:157-163`（`double_tap`）
- `phone-portal-mcp.mjs:164-170`（`key`）
- `phone-portal-mcp.mjs:171-184`（clipboard）
- `phone-portal-mcp.test.mjs:22-53`（mock server）

**现象**：

1. 6 个测试全部跑在 mock HTTP server 上，没有一次连真实 Portal。
2. `key` 的 `/global` 动作 3/4/5 是按 Android `GLOBAL_ACTION_RECENTS/NOTIFICATIONS/QUICK_SETTINGS` 的常量推断的；旧代码只实际用过 1（back）和 2（home），见 `phone-portal-mcp.mjs.before-observe:153-156`。
3. `/global` 端点不在 Mobilerun SDK 的 `portal_client.py` 里，是这台手机 Portal 的私有接口；Portal 端是否把 3/4/5 直接透传给 `performGlobalAction`，没有证据。
4. `double_tap` 用两次 `/tap` 加 100ms 延迟；加上两次 HTTP 请求开销，实际间隔可能 150–300ms。Android 双击超时通常 300ms，理论可行，但没有真机验证。
5. `clipboard_get` 在 SDK 里注明需要 “Mobilerun Keyboard selected”；MCP 工具没有提示这个前提。
6. `clipboard_set` 的测试只覆盖 ASCII `hello`，没有覆盖非 ASCII 的 `text_base64` 分支；`key` 只测了 `recents`；`double_tap` 只测了坐标路径，没测元素路径。

**影响**：真机上 `key` 可能直接报错，或动作编号与预期不符；`double_tap` 可能被识别成两次单击；剪贴板在键盘未选中时可能返回空或错误。原报道把“代码和 mock 测试已就绪”写成“已交付”，读者容易以为功能已经可用。

**修法**：报道改成“代码和 mock 测试已就绪，待真机验证”。Portal 起来后逐个验证：先读屏，按 `key recents`，再读屏确认最近任务面板；`notifications`/`quicksettings` 同理；`double_tap` 在安全界面（图片查看器等）测试；剪贴板先确认键盘选中。每次只做一个动作并复核。

---

### 3.3 P2：Portal 18081 的归因过简

**位置**：原报道 `:66`：“Portal 当前未监听 18081；手机类工具需要先启动 Mobilerun Portal。”

**实际状态**：

- 当前 `netstat` 里没有 18081，`curl /state` 返回 `000`，确实没监听。
- 但历史证据显示还有另一种状态。`/workspace/zzz-lab/evidence/portal-timeout.md:9-13`：

```text
17:23:34  phone_screen        MCP 报 Request timed out
17:24:00  Portal 连接         connect ETIMEDOUT 127.0.0.1:18081
17:25     curl /phone_state   连续 4–6 秒超时
17:25     端口状态            :::18081 仍 LISTEN，但没有可用响应
```

`portal-status.json` 的结论也是：“Portal 进程仍占用监听端口，但不再响应新请求；MCP 只能超时。”

**影响**：把“18081 没监听”和“18081 监听但不响应”混成一句“启动 Portal”，恢复步骤可能不对。前者可能是 Portal 服务没起或 Termux 侧转发没建；后者是 Portal 工作线程卡住，重启 app 或排查转发都可能需要。

**修法**：报告写清楚两种状态和分层判断：先 `netstat -ltn | grep 18081` 看有没有监听，再 `curl /phone_state` 看有没有响应；两种状态给不同的恢复动作。不要只写“启动 Mobilerun Portal”。

---

### 3.4 P2：两个手机 skill 并存且互相冲突

**位置**：

- `/agent/.config/opencode/skills/phone-computer-use/SKILL.md:5`：要求用 `/workspace/.phone-computer-use/python/bin/python3.13` + Mobilerun Core SDK。
- 同文件 `:9`：仍然写着 “Portal is running at http://127.0.0.1:18081 on the 13T.”，与当前事实矛盾。
- `/agent/.config/opencode/skills/dsha-device-guide/SKILL.md:9`：明确说设备操作走 phone MCP。
- 同文件 `:3`：description 写着“或需要在设备上执行受管命令时使用”，但 `:21` 说“本环境没有 ADB/Shizuku/root 通道”。
- 同文件 `:20`：工具列表只有 `screen / find_app / open_app / tap / swipe / type_text / back / home / screenshot`，没有新增的 `double_tap`、`key`、`clipboard_get`、`clipboard_set`，也没有 `zzz_observe`/`zzz_combo`。

**现象**：两个 skill 都出现在系统的 `available_skills` 里，用户说“操作手机”时都可能被加载。模型会同时收到“走 phone MCP”和“走 Python SDK”两条通道建议，而且旧 skill 声称 Portal 正在运行。

**影响**：模型可能选错通道、直接调用 Python SDK 结果连不上，或者相信 Portal 在线而不先探测。新 skill 的 description 会在“需要设备 shell”时触发，加载后却发现没有 shell；工具列表缺新工具，重载后模型可能不知道它们存在。

**修法**：二选一合并，或明确优先级（phone MCP 优先，Python SDK 仅在 phone MCP 不可用时作为备选）。旧 skill 的静态“Portal is running”改成“先探测 18081”。新 skill 的 description 去掉“受管命令”，工具列表补上新工具，或者写“以 MCP `tools/list` 为准”。

---

### 3.5 P2：“`dsh-computer-use-android` 部分迁移”没有对照表

**位置**：原报道 `:25`：“现有 phone MCP 已覆盖基础操作；本次补 double_tap、系统键、剪贴板。”

**DSHA 原工具清单**（`app/src/main/assets/builtin-plugins/dsh-computer-use-android/lib/server.cjs:13-26`，共 12 个）：

| DSHA 工具 | phone MCP 对应 | 状态 |
|---|---|---|
| `android_control`（begin/finish 任务生命周期） | 无 | **缺** |
| `android_get_state`（语义树、treeId/nodeId、supportedActions） | `screen`（只返回 text/id，无 treeId/nodeId） | 部分 |
| `android_history`（屏幕活动历史） | 无 | **缺** |
| `android_node`（click/long_click/scroll_forward/scroll_backward/focus 语义动作） | 无（只有坐标 tap） | **缺** |
| `android_screenshot`（带 observationId 凭据） | `screenshot`（无 observationId） | 部分 |
| `android_read_image`（读取共享存储图片） | 无 | **缺** |
| `android_click`（需 observationId） | `tap`（index 快照校验） | 部分 |
| `android_double_click`（需 observationId，一次原子手势） | `double_tap`（两次 /tap，未验证） | 部分 |
| `android_long_press`（需 observationId，500–5000ms） | 无 | **缺** |
| `android_type` | `type_text` | 有 |
| `android_key`（back/home/recents/notifications/quicksettings） | `key` + `back` + `home` | 部分（3/4/5 未验证） |
| `android_swipe`（需 observationId，ms） | `swipe`（无凭据，固定 350ms） | 部分 |

**补充**：DSHA 的 computer-use 没有 clipboard 工具；`clipboard_get`/`clipboard_set` 是新增能力，不是迁移。原报道把它们列在“补”里没问题，但不应算作“computer-use 迁移”。

**影响**：读者看到“部分迁移”无法判断缺什么。至少缺 `android_control`、`android_history`、`android_node`、`android_read_image`、`android_long_press`，以及截图 observationId 凭据。这些不是小差距：语义节点动作、任务生命周期、长按都是常用的手机操作。

**修法**：原报道补一张对照表，明确“已覆盖 / 部分 / 缺”，或者把标题改成“基础坐标操作迁移”，不要用“部分迁移”这种模糊表述。

---

### 3.6 P3：“元素校验等价于 nodeId 凭据”措辞过强

**位置**：原报道 `:58-59`：“现有 phone MCP 的元素校验（读屏快照比对）已经是等价的安全措施。”

**实际代码**：`resolveTapPoint`（`phone-portal-mcp.mjs:110-125`）只对 `index` 路径做校验：

- 比较上次读屏和当前屏幕的 app/activity；
- 比较元素的 text/id/bounds；
- 敏感元素拒绝点击。

坐标路径 `args.index === undefined` 时直接 `number(args.x)`、`number(args.y)` 发送，没有任何屏幕校验。

**DSHA 的对应机制**：`android_node` 用 treeId/nodeId，凭据绑定任务、目标与代次，30 秒内一次有效；`android_click` 用 observationId，绑定最新截图、30 秒、一次手势。phone MCP 的 index 校验是客户端快照比对，不是服务端凭据；坐标路径完全无凭据。

**影响**：说“等价”会让人以为坐标操作也有同等保护。实际坐标路径完全依赖调用方先读屏，点错坐标不会被拦截。

**修法**：改成“index 路径有读屏快照校验；坐标路径依赖调用方先读屏，没有服务端凭据校验”。

---

### 3.7 P3：小问题

1. **`clipboard_set` 拒绝空文本**：`phone-portal-mcp.mjs:181` 用 `!args.text.trim()` 拒绝，但 SDK 的 `clipboard_payload` 允许空字符串（用于清空剪贴板）。行为不一致。
2. **`clipboard_get` 空剪贴板会报错**：SDK 把 `Clipboard is empty or access was denied` 转成空字符串；MCP 的 `portal()` 对 `status:error` 直接 reject，用户看到的是错误而不是空结果。
3. **`clipboard_get` 可能读到密码**：剪贴板内容没有敏感标记，skill 也没把“读取剪贴板”列入需要确认的操作。工具描述只写了“不要外传”，没有使用条件。
4. **`key quicksettings` 打开敏感面板**：快捷设置里有 Wi-Fi、飞行模式、亮度等开关，skill 禁止修改系统设置，但 `key` 没有对应的确认规则。
5. **`double_tap` 元素路径第二次点击不校验**：`phone-portal-mcp.mjs:157-163` 第一次 tap 后把 `previousScreen` 置空，第二次直接用同一坐标。如果第一次点击导致界面跳转，第二次会点在旧坐标的新界面上。建议第二次点击前重新快照校验，或限制 `double_tap` 只在坐标路径使用。
6. **`key` 的 `actions[args.name]` 有原型链问题**：`actions['__proto__']` 返回 `Object.prototype`，不是 `undefined`，会发送 `{}`。schema 的 enum 通常能挡住，但 MCP 客户端不保证校验。用 `Object.hasOwn(actions, args.name)` 更稳。
7. **测试覆盖缺口**：`clipboard_set` 只测了 ASCII `hello`，没测非 ASCII 的 `text_base64` 分支；`key` 只测了 `recents`；`double_tap` 只测了坐标路径，没测元素路径；没测 `PHONE_PORTAL_PORT` 无效值。
8. **原报道错别字**：`:55` “超岀”应为“超出”。
9. **`fs-read-hint` 实验不可复现**：`.oc-check/unread.txt` 还在（内容 `hello world`），但无法从当前状态确认当时 `edit` 的输入和结果。结论（OpenCode 没有读后编辑门禁）可信，但报告里的实验记录只能算残留证据。
10. **`vscreen` 结论没有在报告中给证据**：原报道只说“Portal 没有虚拟屏通道”，没有给 API 探测结果或文档依据。本报道 2.9 节补上了 DSHA 侧的 `server.cjs`/ADR 证据，结论成立，但原报告应注明证据来源。

---

## 4. 对原报道 fs 结论的复核

### 4.1 `dsh-fs-read-hint`：原报道成立

DSHA 文档 `docs/fs-read-hint-plugin.md:9-13`：DSH 默认挂载 `fs-observation-policy`，同一会话必须先 `read` 同一路径才允许 `edit`/覆盖 `write`/`str_replace_editor`，否则报 `FS_NOT_OBSERVED`。插件只是在报错末尾追加“你可能读了同名不同路径”的提示，门禁仍然拒绝。

OpenCode 的 `edit` 没有“先读后写”门禁，直接改未读文件成功。结论成立。

证据强度说明：`.oc-check/unread.txt` 仍在，但实验的输入/输出没有完整记录，无法从当前状态复现；不过 OpenCode 的行为本身与结论一致。

### 4.2 `dsh-fs-search-scope`：原报道成立，我此前的质疑撤回

DSHA 文档 `docs/fs-search-scope-plugin.md:9` 原文：

> DSH 的 `glob` 固定执行 `rg --files --no-ignore --hidden --sort=modified`，只排除 `.git` 等版本库目录。……`grep` 不带 `--no-ignore`，`.gitignore` 生效，不受影响。

插件的行为（同文档 `:13-18`）：只在 ripgrep 参数里加排除项，剪掉 `.agents/worktrees` 和链接工作树；检索根在工作树内时不接管。它只接管 `glob`，不接管 `grep`。

OpenCode 实测：

| 操作 | 结果 |
|---|---|
| `glob **/*.ts` 默认 | 只返回 `visible.ts` |
| `glob **/*.ts` + `hidden: true` | 返回 `visible.ts` + `.agents/worktrees/w1/src/hidden.ts` |
| `grep "export const x"` 默认 | 返回 `.agents/worktrees/w1/src/hidden.ts` |
| `grep` + `include: "!**/.agents/**"` | `No matches found`（否定模式不生效） |

**结论**：原报道“`fs-search-scope` 不迁移”成立。OpenCode 的 `glob` 默认跳过隐藏目录，已经满足该插件要解决的场景。

**我此前的错误**：我在审查过程中说“`fs-search-scope` 的结论只对 glob 成立（高）”，并把 OpenCode 的 `grep` 会搜隐藏目录当成该插件的迁移缺口。这是混淆了插件职责：DSHA 的 `grep` 本来就不受 `--no-ignore --hidden` 影响，`fs-search-scope` 也从未修 `grep`。OpenCode 的 `grep` 默认搜隐藏目录是 OpenCode 自身的独立现象，不是原报道的错误，也不构成“该插件应该迁移”的理由。

**独立备注（与原文无关）**：OpenCode 的 `grep` 默认会命中 `.agents/worktrees` 副本，且 `include` 的否定模式实测不生效。如果未来在 OpenCode 里做多工作树，搜索噪音可能需要单独处理（例如限制 `path` 或写包装工具）。但这不属于本次迁移报道的范围。

---

## 5. 未验证 / 无法验证

1. **真实 Portal 端点**：当前 18081 未监听，`/global` 3/4/5、`/clipboard/get`、`/clipboard/set` 的真实响应格式没有在真机上验证。SDK 里有 `/clipboard/*` 的实现，但 `phone-portal-mcp.mjs` 的调用方式仍需真机确认。
2. **`double_tap` 的实际双击识别**：100ms 间隔 + HTTP 开销是否落在 Android 双击窗口内，未验证。
3. **重载后新工具是否出现**：需要新会话或重启 OpenCode；当前会话的工具列表仍是旧的 15 个工具（无新增 4 个）。
4. **`fs-read-hint` 实验的完整复现**：残留文件只能证明文件存在，不能证明当时的 `edit` 结果。
5. **纯 OpenCode 原生复现 vscreen**：需要 Android app 的 `VirtualScreenManager`/`DisplayManager` 和系统级输入通道，当前 proot 容器没有。
6. **Android 悬浮条**：需要原生悬浮窗权限和常驻服务，OpenCode 插件进程做不到；原报道也明确说了。
7. **Google Drive 上传**：本次核实尚未完成。容器没有 `rclone`/`gdrive`/`gsutil`，也没有 Google 凭据；手机存储未挂载到容器。需要用户提供 `rclone.conf` 或分享链接。

---

## 6. 复现命令

### 6.1 复跑 phone MCP 测试

```bash
cd /agent/.config/opencode
/usr/bin/node --test phone-portal-mcp.test.mjs
```

实际输出：

```text
✔ 新工具已注册 (103.898542ms)
✔ tap 坐标只发送一次点击（重构无回归） (18.5125ms)
✔ double_tap 发送两次点击 (108.403489ms)
✔ key 把 recents 映射为全局动作 3 (5.11ms)
✔ clipboard_set 转发文本 (4.2197ms)
✔ clipboard_get 返回文本 (4.0458ms)
ℹ tests 6
ℹ pass 6
ℹ fail 0
```

### 6.2 复现 `clipboard_get` 的 JSON 损坏

解析逻辑演示：

```bash
node -e '
const cases = ["hello", "\"quoted\"", "{\"a\":1}", "null", "123", "true"];
for (const result of cases) {
  let text = result;
  if (typeof result === "string") { try { text = JSON.parse(result); } catch { text = result; } }
  if (typeof text !== "string") text = String(text ?? "");
  console.log(JSON.stringify(result), "->", JSON.stringify(text));
}'
```

输出：

```text
"hello"      -> "hello"
"\"quoted\"" -> "quoted"
"{\"a\":1}"  -> "[object Object]"
"null"       -> ""
"123"        -> "123"
"true"       -> "true"
```

端到端复现（mock Portal 返回真实格式，spawn MCP 调 `clipboard_get`）：

```text
Portal result : "{\"a\":1}"
MCP returned  : "[object Object]"
Match         : false
```

### 6.3 复现 glob/grep 差异

在 `/workspace/.oc-check`（含 `.agents/worktrees/w1/src/hidden.ts`）：

- `glob **/*.ts` 默认只返回 `/workspace/.oc-check/visible.ts`。
- `glob **/*.ts` + `hidden: true` 额外返回 `.agents/worktrees/w1/src/hidden.ts`。
- `grep "export const x"` 默认返回 `.agents/worktrees/w1/src/hidden.ts`。
- `grep` + `include: "!**/.agents/**"` 返回 `No matches found`。

### 6.4 检查 Portal 状态

```bash
netstat -ltn | grep 18081
curl -s -o /dev/null -w '%{http_code}\n' --max-time 2 http://127.0.0.1:18081/state
```

当前预期：`netstat` 无输出，`curl` 返回 `000`。

### 6.5 检查两个手机 skill

```bash
sed -n '1,12p' /agent/.config/opencode/skills/phone-computer-use/SKILL.md
sed -n '1,25p' /agent/.config/opencode/skills/dsha-device-guide/SKILL.md
```

重点看：`phone-computer-use` 第 9 行的 “Portal is running...” 和 `dsha-device-guide` 第 3、20、21 行。

---

## 7. 建议修复顺序

1. **修 `clipboard_get`**：去掉二次 `JSON.parse`，补 JSON/纯文本/空剪贴板测试。这是唯一一个已确认会改坏用户数据的功能缺陷。
2. **真机验证**：Portal 起来后验证 `key` 的 3/4/5、`double_tap`、`clipboard_*`；验证通过前，原报道的“已交付”改为“待验证”。
3. **合并/清理两个手机 skill**：明确 phone MCP 优先，更新 `phone-computer-use` 的静态声明；新 skill 的 description 和工具列表同步。
4. **补 `dsh-computer-use-android` 对照表**：至少列出缺 `android_control`、`android_history`、`android_node`、`android_read_image`、`android_long_press` 和截图凭据。
5. **修正原报道措辞**：Portal 18081 的两种状态、“元素校验等价”、错别字“超岀”。
6. **可选**：为 OpenCode 的多工作树搜索噪音单独写备注/包装工具；这不影响本次迁移结论。

---

## 8. 文件清单与哈希（SHA-256）

被审查文件：

```text
b8ba2b59c720429138805491d9f29a9ddb4082799b15d61f791e91508c812c2c  /workspace/opencode-extras/dsha-to-opencode-report.md
04eeb2fb197c03f2cd179e8d973294c04ecafec5bfaefd1494c2d0342022621d  /agent/.config/opencode/skills/dsha-device-guide/SKILL.md
e9da51d8899d3ce89148e640c1ac6fbd9057281d2a2e8e1554f5b7b328c1f20c  /agent/.config/opencode/phone-portal-mcp.mjs
ac1e5c5caea349c705a5f27787bd5e0fb08b50d4cb07bca242abe3009b8fc3ff  /agent/.config/opencode/phone-portal-mcp.test.mjs
59fe81cf4e3b8d9d654aa31192fb9762bc86d5271cedc47148abe79741d605ea  /agent/.config/opencode/skills/phone-computer-use/SKILL.md
```

证据文件：

```text
/workspace/zzz-lab/evidence/portal-timeout.md
/workspace/zzz-lab/evidence/portal-status.json
/workspace/dsha-modular/docs/fs-read-hint-plugin.md
/workspace/dsha-modular/docs/fs-search-scope-plugin.md
/workspace/dsha-modular/docs/virtual-screen-architecture.md
/workspace/dsha-modular/app/src/main/assets/builtin-plugins/dsh-computer-use-android/lib/server.cjs
/workspace/dsha-modular/app/src/main/assets/builtin-plugins/dsh-tool-vscreen/lib/server.cjs
```

---

## 9. 附：DSHA computer-use 与 phone MCP 的完整对照

| DSHA 工具 | 作用 | phone MCP 对应 | 差距 |
|---|---|---|---|
| `android_control` | 任务开始/结束，绑定会话与轮次，显示原生状态 | 无 | 无任务生命周期 |
| `android_get_state` | 语义树、treeId/nodeId、supportedActions | `screen` | 无 treeId/nodeId，只有 index/text/id |
| `android_history` | 屏幕活动历史（约 120 秒/64 条） | 无 | 无历史 |
| `android_node` | 语义节点 click/long_click/scroll_forward/scroll_backward/focus | 无 | 只能坐标点击 |
| `android_screenshot` | 截图 + observationId 凭据 | `screenshot` | 无 observationId |
| `android_read_image` | 读取共享存储 PNG/JPEG/WebP | 无 | 不能读手机图片 |
| `android_click` | 坐标点击，需 observationId，30 秒一次 | `tap` | index 路径有快照校验；坐标路径无凭据 |
| `android_double_click` | 原子双击，需 observationId | `double_tap` | 两次 `/tap`，未验证 |
| `android_long_press` | 长按，需 observationId，500–5000ms | 无 | 无长按 |
| `android_type` | 输入文字 | `type_text` | 有 |
| `android_key` | back/home/recents/notifications/quicksettings | `key`+`back`+`home` | 3/4/5 未真机验证 |
| `android_swipe` | 坐标滑动，需 observationId，ms | `swipe` | 无凭据，固定 350ms |

---

*本报道书由 OpenCode build agent 生成，所有结论均基于 2026-12-12 当前容器内的文件和命令输出。未修改被审查文件。*
