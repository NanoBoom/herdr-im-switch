# shellcheck shell=bash
#
# 共享工具：配置加载、日志、JSON 取值、herdr 调用。
# 由 scripts/*.sh 通过 source 引入，本身不可执行。

# Herdr 注入 HERDR_BIN_PATH 指向正在运行的二进制；脱离 Herdr 手动调试时回落到 PATH。
HERDR_BIN="${HERDR_BIN_PATH:-herdr}"

PLUGIN_CONFIG_DIR="${HERDR_PLUGIN_CONFIG_DIR:-}"
PLUGIN_STATE_DIR="${HERDR_PLUGIN_STATE_DIR:-}"

# Herdr 注入 HERDR_PLUGIN_ROOT；手动调试时从本文件位置反推（lib/ 的上两级）。
PLUGIN_ROOT="${HERDR_PLUGIN_ROOT:-$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)}"

CONFIG_TEMPLATE="$PLUGIN_ROOT/config.example.env"

# 本次调用是否新建了配置文件，由 seed_config 设置
CONFIG_SEEDED=0

# ---- 默认配置（可被 $HERDR_PLUGIN_CONFIG_DIR/config.env 覆盖）----

# 中文输入法标识符
IM_ZH_MACOS="im.rime.inputmethod.Squirrel.Hans"
IM_ZH_WINDOWS="中文模式"

# 英文输入法标识符
IM_EN_MACOS="com.apple.keylayout.ABC"
IM_EN_WINDOWS="英文模式"

# 切换命令（不在 PATH 上时可写绝对路径）
IM_CMD_MACOS="macism"
IM_CMD_WINDOWS="im-select-mspy.exe"

# 当前已经是目标输入法时跳过切换，避免重复调用外部命令
IM_SKIP_IF_ACTIVE=1

# agent 从当前焦点 pane 上退出时切回英文
IM_EN_ON_AGENT_EXIT=1

# 收到退出事件后等这么多毫秒再复查一遍 agent 是否真的走了（见 on-agent-detected.sh）
IM_EN_SETTLE_MS=400

# 写详细日志到 $HERDR_PLUGIN_STATE_DIR/im-switch.log
IM_DEBUG=0

# 把配置模板落到配置目录，给用户一个可直接编辑的起点。
#
# 目标文件已存在则原样保留 —— 任何情况下都不覆盖用户改过的内容。
# 模板里所有赋值都是注释掉的，所以新建出来的文件不会把默认值钉死：
# 插件以后调整默认值仍然生效，用户取消注释才算显式覆盖。
seed_config() {
  [ -n "$PLUGIN_CONFIG_DIR" ] || return 1
  [ -e "$PLUGIN_CONFIG_DIR/config.env" ] && return 1
  [ -f "$CONFIG_TEMPLATE" ] || return 1

  mkdir -p "$PLUGIN_CONFIG_DIR" 2>/dev/null || return 1
  cp "$CONFIG_TEMPLATE" "$PLUGIN_CONFIG_DIR/config.env" 2>/dev/null || return 1

  CONFIG_SEEDED=1
  return 0
}

load_config() {
  seed_config || true

  if [ -n "$PLUGIN_CONFIG_DIR" ] && [ -f "$PLUGIN_CONFIG_DIR/config.env" ]; then
    # shellcheck disable=SC1091
    . "$PLUGIN_CONFIG_DIR/config.env"
  fi
}

# 配置文件当前状态，供 probe 展示
config_status() {
  if [ -z "$PLUGIN_CONFIG_DIR" ]; then
    printf '<配置目录未注入，仅使用内置默认值>'
  elif [ "$CONFIG_SEEDED" = "1" ]; then
    printf '本次新建（全部沿用默认值）'
  elif [ -f "$PLUGIN_CONFIG_DIR/config.env" ]; then
    printf '已存在'
  else
    printf '<不存在且无法生成>'
  fi
}

have() { command -v "$1" >/dev/null 2>&1; }

# 等待若干毫秒。macOS / GNU coreutils / Git Bash 的 sleep 都接受小数秒，
# 万一碰上只认整数的实现，退化成睡 1 秒。
settle() {
  local ms="${1:-0}"
  case "$ms" in
    ''|*[!0-9]*) return 0 ;;
  esac
  [ "$ms" -gt 0 ] || return 0
  sleep "$((ms / 1000)).$(printf '%03d' "$((ms % 1000))")" 2>/dev/null || sleep 1
}

_log_to_file() {
  [ "${IM_DEBUG:-0}" = "1" ] || return 0
  [ -n "$PLUGIN_STATE_DIR" ] || return 0
  mkdir -p "$PLUGIN_STATE_DIR" 2>/dev/null || return 0
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" \
    >>"$PLUGIN_STATE_DIR/im-switch.log" 2>/dev/null || true
}

# debug 只在开启 IM_DEBUG 时输出；warn/err 始终写 stderr，
# 会被 `herdr plugin log list --plugin nanoboom.im-switch` 收录。
debug() {
  [ "${IM_DEBUG:-0}" = "1" ] || return 0
  printf '[im-switch][debug] %s\n' "$*" >&2
  _log_to_file "[debug] $*"
}

warn() {
  printf '[im-switch][warn] %s\n' "$*" >&2
  _log_to_file "[warn] $*"
}

err() {
  printf '[im-switch][error] %s\n' "$*" >&2
  _log_to_file "[error] $*"
}

# 取 JSON 中第一个 "key": "value" 的字符串值。
# 有 jq 时递归查找任意层级；无 jq 时用 grep -o 取首个匹配（这些 id 都是扁平字段，够用）。
json_str() {
  local json="$1" key="$2"
  [ -n "$json" ] || return 0

  if have jq; then
    printf '%s' "$json" \
      | jq -r --arg k "$key" \
          'first(.. | objects | select(has($k)) | .[$k] | select(type == "string")) // empty' \
          2>/dev/null
    return 0
  fi

  printf '%s' "$json" \
    | tr -d '\n' \
    | grep -o "\"$key\"[[:space:]]*:[[:space:]]*\"[^\"]*\"" \
    | head -n 1 \
    | sed 's/.*:[[:space:]]*"//; s/"$//'
}

# 取 JSON 中第一个 "key": true|false 的布尔值，输出 true 或 false，取不到则输出空。
# 不能像 json_str 那样用 jq 的 `// empty` 兜底 —— false // empty 会得到 empty，
# 把「明确的 false」和「字段缺失」混成一种结果。
json_bool() {
  local json="$1" key="$2"
  [ -n "$json" ] || return 0

  if have jq; then
    printf '%s' "$json" \
      | jq -r --arg k "$key" \
          'first(.. | objects | select(has($k)) | .[$k] | select(type == "boolean")) | tostring' \
          2>/dev/null
    return 0
  fi

  printf '%s' "$json" \
    | tr -d '\n' \
    | grep -Eo "\"$key\"[[:space:]]*:[[:space:]]*(true|false)" \
    | head -n 1 \
    | sed 's/.*:[[:space:]]*//'
}

# 解析本次事件对应的 pane_id。
# 1) 事件负载 HERDR_PLUGIN_EVENT_JSON —— 最准确，就是刚获得焦点的那个 pane
# 2) Herdr 注入的 HERDR_PANE_ID
# 3) 兜底查询 herdr pane current --current
resolve_pane_id() {
  local id=""

  if [ -n "${HERDR_PLUGIN_EVENT_JSON:-}" ]; then
    id="$(json_str "$HERDR_PLUGIN_EVENT_JSON" pane_id)"
    [ -n "$id" ] && { debug "pane_id 来自事件负载: $id"; printf '%s' "$id"; return 0; }
  fi

  if [ -n "${HERDR_PANE_ID:-}" ]; then
    debug "pane_id 来自 HERDR_PANE_ID: $HERDR_PANE_ID"
    printf '%s' "$HERDR_PANE_ID"
    return 0
  fi

  local out
  out="$("$HERDR_BIN" pane current --current 2>/dev/null)"
  id="$(json_str "$out" pane_id)"
  [ -n "$id" ] && debug "pane_id 来自 pane current: $id"
  printf '%s' "$id"
}

# 判断 pane 上是否挂着 agent。
# 输出 yes | no | unknown，调用方对 unknown 应当保持不动作。
#
# 有 agent:  {"id":"cli:agent:get","result":{"agent":{...},"type":"agent_info"}}
# 无 agent:  {"error":{"code":"agent_not_found",...},"id":"cli:agent:get"}
pane_agent_state() {
  local pane_id="$1" out

  if [ -z "$pane_id" ]; then
    printf 'unknown'
    return 0
  fi

  out="$("$HERDR_BIN" agent get "$pane_id" 2>&1)"

  case "$out" in
    *agent_not_found*)  printf 'no' ;;
    *'"agent_info"'*)   printf 'yes' ;;
    *)                  debug "agent get 返回无法识别的响应: $out"; printf 'unknown' ;;
  esac
}

# pane 是否是当前焦点 pane。
# 输出 yes | no | unknown，pane 已经关掉时也是 unknown（herdr pane get 查不到）。
#
# 存在:   {"id":"cli:pane:get","result":{"pane":{...,"focused":false,...},"type":"pane_info"}}
# 不存在: {"error":{"code":"pane_not_found",...},"id":"cli:pane:get"}
pane_focused_state() {
  local pane_id="$1" out

  if [ -z "$pane_id" ]; then
    printf 'unknown'
    return 0
  fi

  out="$("$HERDR_BIN" pane get "$pane_id" 2>&1)"

  case "$out" in
    *'"pane_info"'*) ;;
    *pane_not_found*) debug "pane $pane_id 已不存在"; printf 'unknown'; return 0 ;;
    *) debug "pane get 返回无法识别的响应: $out"; printf 'unknown'; return 0 ;;
  esac

  case "$(json_bool "$out" focused)" in
    true)  printf 'yes' ;;
    false) printf 'no' ;;
    *)     printf 'unknown' ;;
  esac
}

# agent 名称（claude / codex / ...），无则输出空。仅用于日志与 probe。
pane_agent_name() {
  local pane_id="$1" out
  [ -n "$pane_id" ] || return 0
  out="$("$HERDR_BIN" agent get "$pane_id" 2>/dev/null)"
  json_str "$out" agent
}
