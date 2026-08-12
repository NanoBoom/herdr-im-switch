#!/usr/bin/env bash
#
# 排查脚本：打印插件看到的一切。
#
#   直接在终端跑：   bash scripts/probe.sh
#   通过 Herdr 跑：  herdr plugin action invoke nanoboom.im-switch.probe
#                    herdr plugin log list --plugin nanoboom.im-switch
#
# 不碰输入法。唯一的副作用跟其他入口一致：配置文件不存在时会生成一份默认配置。
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"
# shellcheck source=lib/im.sh
. "$SCRIPT_DIR/lib/im.sh"

main() {
  load_config

  local platform pane_id state agent_name target current
  platform="$(im_platform)"
  pane_id="$(resolve_pane_id)"
  state="$(pane_agent_state "$pane_id")"
  agent_name="$(pane_agent_name "$pane_id")"
  target="$(im_target_zh)"
  current="$(im_current)"

  printf 'herdr 二进制    : %s\n' "$HERDR_BIN"
  printf '平台            : %s\n' "$platform"
  printf '配置文件        : %s\n' "$(config_status)"
  printf '配置目录        : %s\n' "${PLUGIN_CONFIG_DIR:-<未注入>}"
  printf '状态目录        : %s\n' "${PLUGIN_STATE_DIR:-<未注入>}"
  printf 'jq              : %s\n' "$(have jq && command -v jq || echo '未安装（使用 grep 兜底解析）')"
  printf '\n'
  printf 'pane_id         : %s\n' "${pane_id:-<解析失败>}"
  printf 'agent 状态      : %s\n' "$state"
  printf 'agent 名称      : %s\n' "${agent_name:-<无>}"
  printf '\n'
  printf '目标中文输入法  : %s\n' "${target:-<该平台未配置>}"
  printf '当前输入法      : %s\n' "${current:-<读取不到>}"
  printf '\n'

  case "$state" in
    yes) printf '结论            : 焦点落到此 pane 时会切换为 %s\n' "${target:-?}" ;;
    no)  printf '结论            : 此 pane 无 agent，焦点事件不做任何处理\n' ;;
    *)   printf '结论            : agent 状态未知，焦点事件不做任何处理\n' ;;
  esac
}

main "$@"
