#!/usr/bin/env bash
#
# Herdr 启动钩子：首次运行时把配置模板写进插件配置目录。
#
# 启动钩子是一次性初始化命令，不是常驻进程：做完事就退出。
# 注意 Herdr 只在 server 启动和 live handoff 时跑它，link/enable 插件时不跑 ——
# 所以 load_config 里也做了同样的兜底，首次焦点事件同样能把文件建出来。
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=lib/common.sh
. "$SCRIPT_DIR/lib/common.sh"

if seed_config; then
  printf '已生成默认配置: %s\n' "$PLUGIN_CONFIG_DIR/config.env"
elif [ -e "${PLUGIN_CONFIG_DIR:-}/config.env" ]; then
  printf '配置已存在，保持不动: %s\n' "$PLUGIN_CONFIG_DIR/config.env"
else
  # 注意：变量后面紧跟全角标点时必须用 ${} 包起来，否则 bash 会把标点算进变量名
  warn "无法生成配置文件（配置目录=${PLUGIN_CONFIG_DIR:-<未注入>} 模板=${CONFIG_TEMPLATE}）"
fi
