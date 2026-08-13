# shellcheck shell=bash
#
# 输入法后端：按平台分派读取/切换命令。
# 依赖 common.sh 中的 have/debug/warn/err 与配置变量，需在其之后 source。

im_platform() {
  case "$(uname -s 2>/dev/null)" in
    Darwin)                      printf 'macos' ;;
    Linux)                       printf 'linux' ;;
    MINGW*|MSYS*|CYGWIN*|Windows_NT) printf 'windows' ;;
    *)                           printf 'unknown' ;;
  esac
}

# 当前输入法标识符，读不到就输出空（调用方据此跳过“已是目标”判断）。
im_current() {
  case "$(im_platform)" in
    macos)
      have "$IM_CMD_MACOS" || return 0
      "$IM_CMD_MACOS" 2>/dev/null | head -n 1
      ;;
    windows)
      have "$IM_CMD_WINDOWS" || return 0
      "$IM_CMD_WINDOWS" 2>/dev/null | head -n 1
      ;;
    *)
      return 0
      ;;
  esac
}

# 本平台上某种语言（zh|en）的输入法标识符
im_target() {
  local lang="$1"
  case "$(im_platform)/$lang" in
    macos/zh)   printf '%s' "$IM_ZH_MACOS" ;;
    macos/en)   printf '%s' "$IM_EN_MACOS" ;;
    windows/zh) printf '%s' "$IM_ZH_WINDOWS" ;;
    windows/en) printf '%s' "$IM_EN_WINDOWS" ;;
    *)          return 0 ;;
  esac
}

im_target_zh() { im_target zh; }
im_target_en() { im_target en; }

# 把输入法切到 lang（zh|en）。0 = 已生效或已跳过，1 = 失败。
im_switch_to() {
  local lang="$1" platform target current cmd
  platform="$(im_platform)"

  case "$platform" in
    macos)   cmd="$IM_CMD_MACOS" ;;
    windows) cmd="$IM_CMD_WINDOWS" ;;
    linux)
      # Linux 后端暂未实现：在 config.env 里覆盖 im_switch_to 之前保持静默不动作。
      debug "Linux 暂不支持输入法切换，跳过"
      return 0
      ;;
    *)
      debug "未识别的平台 $(uname -s 2>/dev/null)，跳过"
      return 0
      ;;
  esac

  target="$(im_target "$lang")"
  if [ -z "$target" ]; then
    err "未配置 $platform 的 $lang 输入法标识符"
    return 1
  fi

  if ! have "$cmd"; then
    err "找不到切换命令 ${cmd}，请安装后重试或在 config.env 中设置绝对路径"
    return 1
  fi

  if [ "${IM_SKIP_IF_ACTIVE:-1}" = "1" ]; then
    current="$(im_current)"
    if [ -n "$current" ] && [ "$current" = "$target" ]; then
      debug "当前已是 ${target}，跳过切换"
      return 0
    fi
  fi

  if ! "$cmd" "$target" >/dev/null 2>&1; then
    err "$cmd $target 执行失败"
    return 1
  fi

  debug "输入法已切换为 $target"
  return 0
}

# 语言别名。config.env 里想接管某一个方向（比如给 Linux 补后端），覆盖这两个函数即可。
im_switch_to_zh() { im_switch_to zh; }
im_switch_to_en() { im_switch_to en; }
