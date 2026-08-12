#!/usr/bin/env bash
#
# Herdr 事件钩子：pane.focused
#
# 焦点落到某个 pane 时：该 pane 上有 agent 就把输入法切成中文，没有则什么都不做。
#
# 不使用 set -e：事件钩子每次焦点变化都会跑一遍，任何一步失败都应记录日志后安静退出，
# 而不是让 Herdr 反复报告非零退出。
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=lib/im.sh
. "$SCRIPT_DIR/lib/im.sh"

main() {
  load_config

  debug "event=${HERDR_PLUGIN_EVENT:-pane.focused} payload=${HERDR_PLUGIN_EVENT_JSON:-<empty>}"

  # 1. 当前 pane_id
  local pane_id
  pane_id="$(resolve_pane_id)"
  if [ -z "$pane_id" ]; then
    warn "无法解析 pane_id，跳过本次事件"
    return 0
  fi

  # 2. 该 pane 上是否有 agent
  local state
  state="$(pane_agent_state "$pane_id")"

  case "$state" in
    yes)
      # 3. 有 agent：切中文
      debug "pane $pane_id 上有 agent（$(pane_agent_name "$pane_id")），切换输入法"
      im_switch_to_zh || return 0
      ;;
    no)
      # 4. 没有 agent：什么都不做
      debug "pane $pane_id 上没有 agent，不做任何处理"
      ;;
    *)
      warn "pane $pane_id 的 agent 状态未知，不做任何处理"
      ;;
  esac

  return 0
}

main "$@"
