# herdr-im-switch

Herdr 插件：**焦点切到带 agent 的 pane 时，自动把系统输入法切换为中文；agent 从当前 pane 上退出时，切回英文。**

跟 agent 对话基本都在打中文，跟 shell 打交道基本都在打英文。这个插件把这件事从肌肉记忆里拿掉。

## 工作原理

订阅两个 Herdr 事件，各管一个方向。

### `pane.focused` → 切中文

每次焦点变化执行一遍 `scripts/on-pane-focused.sh`：

1. 从事件负载 `HERDR_PLUGIN_EVENT_JSON` 里取 `pane_id`
2. `herdr agent get <pane_id>` 判断该 pane 上是否挂着 agent
3. 有 agent → 调用 `macism`（macOS）/ `im-select-mspy.exe`（Windows）切到中文
4. 没有 agent → 直接退出，不碰输入法

焦点离开 agent pane 不做任何事 —— 光是路过一个 shell pane 不该动你的输入法。

### `pane.agent_detected` → 切英文

pane 上的 agent 挂载或退出时触发，执行 `scripts/on-agent-detected.sh`：

1. 负载里 `released` 为 `true` 才继续 —— 这是 agent 退出的方向。挂载时这个字段直接不出现
2. 等 `IM_EN_SETTLE_MS` 毫秒，再 `herdr agent get <pane_id>` 复查一遍 agent 是不是真走了
3. 该 pane 仍是焦点 pane，且确实没有 agent 了 → 切英文
4. 其余情况一律不动输入法

第 2 步是必要的：Herdr 的屏幕检测偶尔会抖一下，`released=true` 之后 100ms 内又把同一个 agent 认回来。只信事件就会在对话中途把输入法切成英文。

第 3 步的焦点守卫同样重要：输入法是全局状态，后台 pane 里的 agent 退出，不该抢走你正在打字的那个 pane 的输入法。

事件负载的实际形状（v0.8.0 实测）：

```json
{"event":"pane_focused","data":{"type":"pane_focused","pane_id":"w8:p1P","workspace_id":"w8"}}
{"event":"pane_agent_detected","data":{"type":"pane_agent_detected","pane_id":"w8:p2F","workspace_id":"w8","agent":"codex","final_status":"idle","released":true}}
{"event":"pane_agent_detected","data":{"type":"pane_agent_detected","pane_id":"w8:p2Q","workspace_id":"w8","agent":"claude"}}
```

`pane_id` 解析有三层兜底：事件负载 → `HERDR_PANE_ID` → `herdr pane current --current`。

## 依赖

| 平台 | 依赖 | 安装 |
| --- | --- | --- |
| macOS | [`macism`](https://github.com/laishulu/macism) | `brew tap laishulu/homebrew && brew install macism` |
| Windows | `im-select-mspy.exe` + 一个能跑 bash 的环境（Git Bash） | 见 im-select-mspy 项目说明 |
| Linux | 暂未实现，插件会静默跳过 | — |

`jq` 是可选的。装了就用 `jq` 解析 JSON，没装则回落到 `grep`/`sed`，功能一致。

需要 Herdr >= 0.8.0。

## 安装

```bash
# 本地开发 / 直接使用
herdr plugin link /path/to/herdr-im-switch

# 从 GitHub 安装
herdr plugin install <owner>/herdr-im-switch
```

链接后立即生效，不需要重启 Herdr。确认一下：

```bash
herdr plugin list --plugin nanoboom.im-switch | jq '.result.plugins[0] | {enabled, events, warnings}'
```

`warnings` 字段不出现，说明 `pane.focused`、`pane.agent_detected` 这两个事件名都被 Herdr 认可了。

## 配置

配置文件**自动生成**，不需要手动拷贝：

```bash
$(herdr plugin config-dir nanoboom.im-switch)/config.env
# macOS 上通常是 ~/.config/herdr/plugins/config/nanoboom.im-switch/config.env
```

生成时机有两个，取先到者：

- `[[startup]]` 钩子 —— server 启动和 live handoff 时跑。注意 Herdr 在 `plugin link` / `plugin enable` 时**不**跑启动钩子，所以刚链接完还不会有文件。
- 第一次真正用到配置时（焦点事件、`probe` 动作）—— 补上上面那个空档。

生成出来的文件里所有配置项都是**注释掉的**，取消注释才算显式覆盖。这样插件以后调整默认值仍然对你生效，不会被一份初始文件钉死。文件已存在时永远不会被覆盖。

改完立即生效，不需要重启 Herdr：每次事件都重新读一遍。

默认值适用于鼠须管（简体）+ 美式键盘：

| 变量 | 默认值 | 说明 |
| --- | --- | --- |
| `IM_ZH_MACOS` | `im.rime.inputmethod.Squirrel.Hans` | macOS 中文输入法标识符 |
| `IM_ZH_WINDOWS` | `中文模式` | Windows 中文模式名 |
| `IM_EN_MACOS` | `com.apple.keylayout.ABC` | macOS 英文输入法标识符 |
| `IM_EN_WINDOWS` | `英文模式` | Windows 英文模式名 |
| `IM_CMD_MACOS` | `macism` | 不在 PATH 上时填绝对路径 |
| `IM_CMD_WINDOWS` | `im-select-mspy.exe` | 同上 |
| `IM_SKIP_IF_ACTIVE` | `1` | 当前已是目标输入法就跳过，省一次外部命令调用 |
| `IM_EN_ON_AGENT_EXIT` | `1` | agent 从焦点 pane 退出时切英文。设为 `0` 就只剩「进 agent pane → 中文」一个方向 |
| `IM_EN_SETTLE_MS` | `400` | 收到退出事件后隔多久复查 agent 是否真的走了。切换太迟钝调小，误切成英文调大 |
| `IM_DEBUG` | `0` | 设为 `1` 输出详细日志 |

查自己的输入法标识符：不带参数跑一次 `macism`，它会打印当前输入法。

用鼠须管自带的中英文切换（不换输入法、只换模式）的话，把 `IM_EN_MACOS` 也设成鼠须管的标识符没有意义 —— 这时候直接 `IM_EN_ON_AGENT_EXIT=0` 更省事。

## 排查

`probe` 动作会打印插件看到的一切，不碰输入法：

```bash
bash scripts/probe.sh                                    # 在终端里直接跑
herdr plugin action invoke nanoboom.im-switch.probe     # 走 Herdr 跑
```

输出形如：

```
herdr 二进制    : /opt/homebrew/bin/herdr
平台            : macos
配置文件        : 已存在
pane_id         : w8:p1P
agent 状态      : yes
agent 名称      : claude
是否焦点 pane   : yes

目标中文输入法  : im.rime.inputmethod.Squirrel.Hans
目标英文输入法  : com.apple.keylayout.ABC
当前输入法      : com.apple.keylayout.ABC
agent 退出切英文: 开启（复查延迟 400 ms）

焦点事件        : 焦点落到此 pane 时会切换为 im.rime.inputmethod.Squirrel.Hans
agent 退出事件  : 此 pane 上的 agent 退出时（焦点仍在此）会切换为 com.apple.keylayout.ABC
```

看每次事件都发生了什么：

```bash
herdr plugin log list --plugin nanoboom.im-switch | jq -r '.result.logs[] | .stderr'
```

打开 `IM_DEBUG=1` 后还会往状态目录写一份日志：

```bash
tail -f "$(herdr plugin config-dir nanoboom.im-switch | sed 's#/config/#/state/#')/im-switch.log"
# macOS 上通常是 ~/.local/state/herdr/plugins/nanoboom.im-switch/im-switch.log
```

### 常见问题

**输入法没切换。** 先跑 `probe` 看 `agent 状态`。如果是 `no`，说明 Herdr 没在那个 pane 上识别出 agent，用 `herdr agent explain <pane_id>` 看检测过程。如果是 `unknown`，是 `herdr agent get` 返回了预期外的响应，打开 `IM_DEBUG=1` 看原始输出。

**切到了错误的输入法。** `macism` 打印的标识符要原样填进 `IM_ZH_MACOS`。鼠须管的简体/繁体/英文是三个不同的标识符。

**agent pane 里想打英文。** 手动切回英文即可，插件不会在你停留在该 pane 期间抢回来。但离开再回到这个 pane 会再切一次中文 —— 这是设计如此。

**退出 agent 后没切成英文。** 打开 `IM_DEBUG=1` 看日志里停在哪一步：

- `released=<缺失>` —— 这条事件是 agent 挂载不是退出，正常
- `不是焦点 pane` —— 退出的那个 pane 当时不是焦点（包括 pane 直接被关掉的情况），按设计不切
- `判定为检测抖动` —— 复查时 agent 又被认回来了，调大 `IM_EN_SETTLE_MS` 或确认 agent 真的退干净了

## 已知边界

- 系统输入法是全局状态。Herdr 窗口不在前台时收到的事件同样会切换输入法，插件不判断应用焦点。
- 关掉整个 agent pane（而不是只退出 agent）时不切英文：pane 没了，焦点会落到另一个 pane，而那个 pane 上可能正挂着 agent。
- 在当前 pane 里启动 agent 不会切中文 —— 焦点没变过，`pane.focused` 不会触发。切出去再切回来即可。
- 焦点快速连续变化时，多个钩子进程可能并发执行。结果是最后一次事件生效，符合预期，没有加锁。
- Linux 后端未实现：`im_switch_to` 在 Linux 上记一条 debug 日志后返回，不报错。要接 fcitx5/ibus，改 `scripts/lib/im.sh` 里的 `linux` 分支即可。

## 目录结构

```
herdr-plugin.toml          # 清单：startup 钩子 + 两个事件钩子 + probe 动作
config.example.env         # 配置模板，自动落到配置目录
scripts/
  on-pane-focused.sh       # pane.focused：进 agent pane 切中文
  on-agent-detected.sh     # pane.agent_detected：agent 从焦点 pane 退出切英文
  seed-config.sh           # 启动钩子：生成默认配置
  probe.sh                 # 排查用，不碰输入法
  lib/
    common.sh              # 配置加载/生成、日志、JSON 取值、herdr 调用
    im.sh                  # 按平台分派的输入法后端
```

## 卸载

```bash
herdr plugin unlink nanoboom.im-switch     # 本地链接的
herdr plugin uninstall nanoboom.im-switch  # GitHub 安装的
```
