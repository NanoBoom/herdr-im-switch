#!/usr/bin/env bash
#
# Herdr 事件钩子：pane.agent_detected
#
# 这个事件在 pane 的 agent 归属发生变化时触发，负载里的 released 区分方向：
#   released=true   agent 从 pane 上退出 —— 焦点还在这个 pane 上就切回英文
#   released=false  agent 挂到 pane 上   —— 不动输入法，切中文交给 pane.focused
#
# 跟 on-pane-focused.sh 一样不使用 set -e：任何一步失败都记日志后安静退出。
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=lib/im.sh
. "$SCRIPT_DIR/lib/im.sh"

main() {
  load_config

  local payload="${HERDR_PLUGIN_EVENT_JSON:-}"
  debug "event=${HERDR_PLUGIN_EVENT:-pane.agent_detected} payload=${payload:-<empty>}"

  if [ "${IM_EN_ON_AGENT_EXIT:-1}" != "1" ]; then
    debug "IM_EN_ON_AGENT_EXIT=0，不处理 agent 退出"
    return 0
  fi

  # 1. 只处理 agent 退出这个方向
  local released
  released="$(json_bool "$payload" released)"
  if [ "$released" != "true" ]; then
    debug "released=${released:-<缺失>}，不是 agent 退出，不做任何处理"
    return 0
  fi

  # 2. 哪个 pane 上的 agent 退出了
  local pane_id
  pane_id="$(json_str "$payload" pane_id)"
  if [ -z "$pane_id" ]; then
    warn "事件负载里没有 pane_id，跳过本次事件"
    return 0
  fi

  # 3. 缓一下再判断。Herdr 的屏幕检测偶尔会抖：released=true 之后 100ms 内
  #    又把同一个 agent 认回来。等这一小会儿，抖动就不会把正在对话的 pane 切成英文。
  settle "${IM_EN_SETTLE_MS:-400}"

  # 4. 焦点守卫。输入法是全局状态，后台 pane 的 agent 退出不该抢走正在打字的那个
  #    pane 的输入法。pane 已经关掉时同样不动 —— 焦点会落到另一个 pane，
  #    而那个 pane 上可能正挂着 agent。
  local focused
  focused="$(pane_focused_state "$pane_id")"
  if [ "$focused" != "yes" ]; then
    # ${focused} 一定要带花括号：bash 3.2 不是多字节安全的，$focused 紧跟全角括号时
    # 会把那个字节当成变量名的一部分，set -u 下直接报 unbound variable。
    debug "pane $pane_id 不是焦点 pane（${focused}），不切换输入法"
    return 0
  fi

  # 5. 事件只是触发器，是否真的没有 agent 了以 herdr 的当前状态为准。
  local state
  state="$(pane_agent_state "$pane_id")"
  if [ "$state" != "no" ]; then
    debug "复查后 pane $pane_id 的 agent 状态是 ${state}，判定为检测抖动，不切换输入法"
    return 0
  fi

  debug "焦点 pane $pane_id 上的 agent（$(json_str "$payload" agent)）已退出，切换输入法为英文"
  im_switch_to_en || return 0

  return 0
}

main "$@"
