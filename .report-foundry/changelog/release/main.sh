# @module release/main
# shellcheck shell=bash
#
# 发布脚本入口层：加载模块、解析参数、判断终端能力、安装清理 trap。

RELEASE_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

# shellcheck source=ui/core.sh
source "$RELEASE_DIR/ui/core.sh"
# shellcheck source=ui/tasks.sh
source "$RELEASE_DIR/ui/tasks.sh"
# shellcheck source=ui/screen.sh
source "$RELEASE_DIR/ui/screen.sh"
# shellcheck source=flow.sh
source "$RELEASE_DIR/flow.sh"

MAIN_UI_REQUEST="auto"
MAIN_INTERACTIVE_REQUEST="auto"
MAIN_AUTO=0
MAIN_VERSION_ARG=""
OLD_EXIT_TRAP=""

# 在进入 UI 前报告参数或环境错误。
# 用法: main_error <文本>
main_error() {
  printf '✗ %s\n' "$*" >&2
  exit 2
}

# 输出脚本帮助。
# 用法: main_usage
main_usage() {
  cat <<'EOF'
用法:
  ./.report-foundry/changelog/release.sh [界面选项] [交互选项] [自动化选项] [版本]
  ./.report-foundry/changelog/release.sh --help

界面:
  --tui          尝试使用全屏控制台；不可交互时警告并回退
  --force-tui    强制全屏控制台；没有可用终端时失败
  --no-tui       使用简洁的逐行交互输出

交互:
  --interactive       stdin 不是终端时从 /dev/tty 接管输入
  --non-interactive  不提问，只创建安全的本地 annotated Tag

自动化:
  -y, --yes, --auto  跳过逐步确认，连续执行剩余步骤

控制台按键:
  Enter  执行当前步骤
  s      跳过当前步骤并暂停
  a      连续执行当前及后续步骤
  q      退出并保留已完成步骤
  Ctrl-C 中断，下次运行继续补全

环境变量:
  NO_COLOR        禁用颜色
  NO_TUI          默认使用行内输出
  GITHUB_TOKEN    优先使用该 Token；未设置时从 gh auth token 读取
EOF
}

# 设置唯一界面请求，拒绝互相冲突的参数。
# 用法: main_set_ui_request <auto|tui|force-tui|no-tui>
main_set_ui_request() {
  if [[ "$MAIN_UI_REQUEST" != "auto" && "$MAIN_UI_REQUEST" != "$1" ]]; then
    main_error "界面参数冲突: --$MAIN_UI_REQUEST 与 --$1"
  fi
  MAIN_UI_REQUEST="$1"
}

# 设置唯一交互请求。
# 用法: main_set_interactive_request <interactive|non-interactive>
main_set_interactive_request() {
  if [[ "$MAIN_INTERACTIVE_REQUEST" != "auto" && "$MAIN_INTERACTIVE_REQUEST" != "$1" ]]; then
    main_error "交互参数冲突: --$MAIN_INTERACTIVE_REQUEST 与 --$1"
  fi
  MAIN_INTERACTIVE_REQUEST="$1"
}

# 解析命令行。
# 用法: main_parse_args "$@"
main_parse_args() {
  local version_count=0

  while (($# > 0)); do
    case "$1" in
      -h | --help)
        main_usage
        exit 0
        ;;
      --tui) main_set_ui_request tui ;;
      --force-tui) main_set_ui_request force-tui ;;
      --no-tui) main_set_ui_request no-tui ;;
      --interactive) main_set_interactive_request interactive ;;
      --non-interactive) main_set_interactive_request non-interactive ;;
      -y | --yes | --auto) MAIN_AUTO=1 ;;
      --)
        shift
        while (($# > 0)); do
          ((version_count == 0)) || main_error '只能指定一个版本。'
          MAIN_VERSION_ARG="$1"
          version_count=1
          shift
        done
        break
        ;;
      -*)
        main_error "未知选项: $1；使用 --help 查看帮助。"
        ;;
      *)
        ((version_count == 0)) || main_error '只能指定一个版本。'
        MAIN_VERSION_ARG="$1"
        version_count=1
        ;;
    esac
    shift
  done
}

# 安装终端清理和中断 trap。
# 用法: main_install_traps
main_install_traps() {
  OLD_EXIT_TRAP=$(trap -p EXIT)

  # shellcheck disable=SC2329
  on_interrupt() {
    trap - INT TERM
    if [[ -n "$UI_CHILD_PID" ]]; then
      kill "$UI_CHILD_PID" 2>/dev/null || true
      wait "$UI_CHILD_PID" 2>/dev/null || true
      UI_CHILD_PID=""
    fi
    if [[ -n "$UI_RUNNING_TASK_ID" ]]; then
      task_stop "$UI_RUNNING_TASK_ID" "操作已中断"
    fi
    ui_cleanup
    printf '\n! 操作已中断；下次运行会继续检测未完成的任务。\n' >&2
    exit 130
  }

  # shellcheck disable=SC2329
  cleanup() {
    local status=$?
    ui_cleanup
    if [[ -n "$OLD_EXIT_TRAP" ]]; then
      eval "$OLD_EXIT_TRAP"
    fi
    return "$status"
  }

  trap cleanup EXIT
  trap on_interrupt INT TERM
}

# 判断当前终端能否进入全屏 TUI。
# 用法: main_can_use_tui
main_can_use_tui() {
  [[ -t 0 && -t 2 ]] && [[ "${TERM:-}" != "dumb" ]]
}

# 解析界面与交互模式。
# 用法: main_resolve_modes
main_resolve_modes() {
  local interactive=0 tui_mode=0

  if [[ "$MAIN_INTERACTIVE_REQUEST" == "non-interactive" ]]; then
    interactive=0
  elif [[ "$MAIN_INTERACTIVE_REQUEST" == "interactive" ]] && [[ ! -t 0 ]]; then
    if ! { exec 0</dev/tty; } 2>/dev/null; then
      main_error '--interactive 需要可用的控制终端（/dev/tty）。'
    fi
    interactive=1
  elif [[ -t 0 ]]; then
    interactive=1
  fi

  case "$MAIN_UI_REQUEST" in
    no-tui)
      tui_mode=0
      ;;
    tui)
      if ((interactive)) && main_can_use_tui && [[ -z "${NO_TUI+x}" ]]; then
        tui_mode=1
      else
        printf '! --tui 需要可交互的 stdin 和 stderr，已回退到行内输出。\n' >&2
        tui_mode=0
      fi
      ;;
    force-tui)
      if [[ ! -t 0 ]]; then
        if ! { exec 0</dev/tty; } 2>/dev/null; then
          main_error '--force-tui 需要可用的控制终端（/dev/tty）。'
        fi
        interactive=1
      fi
      main_can_use_tui \
        || main_error '--force-tui 需要交互式 stdin 和 stderr，当前环境无法满足。'
      tui_mode=1
      ;;
    *)
      if ((interactive)) && main_can_use_tui && [[ -z "${NO_TUI+x}" ]]; then
        tui_mode=1
      fi
      ;;
  esac

  if ((tui_mode)); then
    UI_MODE="tui"
  else
    UI_MODE="plain"
  fi
  FLOW_INTERACTIVE=$interactive
  if ((interactive)); then
    FLOW_NONINTERACTIVE=0
  else
    FLOW_NONINTERACTIVE=1
  fi
  UI_AUTO=$MAIN_AUTO
}

# 脚本主入口。
# 用法: main "$@"
main() {
  local root

  START_TIME=$SECONDS
  export GH_PROMPT_DISABLED=1
  export GIT_TERMINAL_PROMPT=0
  main_parse_args "$@"
  ui_color_init
  main_resolve_modes
  main_install_traps

  flow_require_command git
  root=$(git rev-parse --show-toplevel 2>/dev/null) \
    || main_error '当前目录不是 Git 仓库。'
  cd "$root" || main_error "无法进入仓库根目录: $root"
  git rev-parse --verify --quiet HEAD >/dev/null \
    || main_error '仓库还没有任何提交，无法创建 Tag。'

  FLOW_ROOT="$root"
  FLOW_VERSION_ARG="$MAIN_VERSION_ARG"

  flow_preflight
  ui_start
  flow_run
}
