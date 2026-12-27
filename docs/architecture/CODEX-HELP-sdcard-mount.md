# 求助：让 OpenCode 容器挂载手机 /sdcard

## 目标

OpenCode 跑在 proot 容器里，目前只挂了 `/workspace` 和 `/agent`。需要把手机存储 `/storage/emulated/0` 挂到容器的 `/sdcard`，让容器内能直接读手机文件。

## 当前状态

- 启动脚本（宿主 Termux）：`/data/data/com.termux/files/home/.phone-agent-host/control`
- 脚本第 38–39 行是 proot 启动命令。
- 已有一个改好的副本：
  - 宿主：`/data/data/com.termux/files/home/.phone-agent-host/workspace/control`
  - 容器内：`/workspace/control`
- 改好的副本已加入：`-b /storage/emulated/0:/sdcard`
- `sh -n` 语法检查通过。
- **但当前运行的 proot 进程（PID 11716）cmdline 里没有这个参数**，容器内 `/sdcard` 不存在。
- 说明旧的 OpenCode 服务没有被真正重启；用户重开 app 只是重开界面，后台 `opencode serve` 还在跑。

当前进程（容器内可见）：

```text
11716 1 /data/data/com.termux/files/usr/bin/proot -r /data/data/com.termux/files/home/.phone-agent-host/alpine \
  -b /dev -b /proc -b /sys \
  -b /data/data/com.termux/files/home/.phone-agent-host/workspace:/workspace \
  -b /data/data/com.termux/files/home/.phone-agent-host/opencode-home:/agent \
  -w /workspace /usr/local/bin/opencode serve --hostname <HOST_LOCAL_IP> --port 49375
```

## 已尝试但失败

- `/workspace/restart-opencode.sh` 用 `ps -ef` 找进程，但 Termux 的 `ps` 不支持这个写法，`before`/`after` 都是空，旧进程没被杀。
- 用户执行过 `kill -9 11716 11824`（或类似命令），但 PID 11716 仍然存活，需要实际核对。
- `control start-opencode` 是否真正执行、是否因端口 49375 被占用而失败，未确认。

## 建议步骤

### 1. 确认脚本已更新

```bash
grep -n 'sdcard' ~/.phone-agent-host/control
```

如果没有输出：

```bash
cp ~/.phone-agent-host/workspace/control ~/.phone-agent-host/control
chmod +x ~/.phone-agent-host/control
```

### 2. 找进程（Termux 里）

优先用：

```bash
ps -A -o pid,ppid,args | grep -E 'proot|opencode' | grep -v grep
```

如果 `ps` 不支持，用 `/proc`：

```bash
for p in /proc/[0-9]*; do
  cmd=$(tr '\0' ' ' < "$p/cmdline" 2>/dev/null) || continue
  case "$cmd" in
    *phone-agent-host/alpine*|*opencode\ serve*) echo "${p##*/} $cmd" ;;
  esac
done
```

### 3. 杀掉旧的 proot/opencode

```bash
kill -9 <旧 PID>
```

注意：

- 不要杀 `termux`、`sshd`、`codex` 自身。
- 不要按端口反查强杀；用 cmdline 里的 `phone-agent-host/alpine` 或 `opencode serve` 识别。
- 旧 PID 可能不只一个（proot 和它的子进程），都要杀。

### 4. 清 pid 文件并启动

```bash
rm -f ~/.phone-agent-host/run/opencode.pid
~/.phone-agent-host/control start-opencode
```

### 5. 验证新进程参数

```bash
ps -A -o pid,args | grep 'phone-agent-host/alpine' | grep -v grep
```

应能看到：

```text
-b /storage/emulated/0:/sdcard
```

### 6. 在 OpenCode 新会话里验证

```bash
ls /sdcard
ls /sdcard/Download
```

## 回滚

如果新进程起不来：

```bash
cp ~/.phone-agent-host/control.bak ~/.phone-agent-host/control
chmod +x ~/.phone-agent-host/control
rm -f ~/.phone-agent-host/run/opencode.pid
~/.phone-agent-host/control start-opencode
```

`control.bak` 是复制新脚本前备份的。如果不存在，把 `control` 第 38–39 行的 `-b /storage/emulated/0:/sdcard` 删掉即可。

## 注意

- 重启会断开当前 OpenCode 会话，历史在数据库里，重开即可。
- 挂载源 `/storage/emulated/0` 需要 Termux 有存储权限。先 `ls /storage/emulated/0` 确认；如果为空或报错，需要 `termux-setup-storage`（可能弹系统授权，交给用户确认）。
- 不要动 `/workspace` 和 `/agent` 以外的文件；不要改 OpenCode 的数据目录。
- 如果 Codex 自己运行在 Termux 里，不要杀掉自己的进程。
- 这个任务只负责挂载；OpenCode 里报道书和 phone MCP 的问题不用管。

## 验证成功的标准

1. 容器内 `ls /sdcard` 能看到手机根目录（Download、DCIM、Documents 等）。
2. 容器内 `ls /sdcard/Download` 能看到下载文件。
3. proot cmdline 含 `-b /storage/emulated/0:/sdcard`。

## 相关文件

- `/workspace/control`：改好的启动脚本副本。
- `/workspace/restart-opencode.sh`：失败的重启脚本（可参考，不要直接依赖 `ps -ef`）。
- `/workspace/opencode-extras/dsha-opencode-migration-audit-2026-12-12.md`：另一个任务的报道书，和本任务无关。
