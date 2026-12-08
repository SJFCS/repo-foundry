#!/usr/bin/env bash

# ==============================================================================
# Git prepare-commit-msg 钩子
# ==============================================================================
#
# 调用示例：
#
#   prepare-commit-msg.sh <commit-message-file> [source] [commit-sha]
#
# Git 传入的参数含义：
#
#   $1  commit-message-file
#       本次提交即将使用的消息文件，例如 .git/COMMIT_EDITMSG。
#       后续会原样传给 commit.cjs，由 czg 和 commitlint 继续处理。
#
#   $2  source
#       提交消息来源，可能是 message、template、merge、squash 或 commit。
#       该参数在部分调用场景下可能不存在，因此视为可选参数。
#
#   $3  commit-sha
#       被复用消息的提交 SHA。仅在 source 为 commit 时由 Git 提供。
#       当前脚本不直接使用，调用链无需读取或保存该参数。
#
# 本脚本只负责 Git 钩子生命周期：
#
#   1. 解析 Git 参数并切换到仓库根目录；
#   2. 根据 CZG_CREDENTIAL_PROVIDER 选择可选的凭据适配器；
#   3. 把控制权交给 commit.cjs，由它完成 AI、czg 和提交消息处理。
#
# 设计原则：
#
#   - 钩子入口与凭据来源解耦，Bitwarden 逻辑位于 cli/bitwarden.sh；
#   - 凭据不可用时不阻断提交，而是回退到普通 czg 提交模式；
#   - 交互提示和 spinner 写入 stderr，避免污染 stdout 中的凭据数据。
#
# 可选环境变量：
#
#   CZG_NO_SPINNER=1
#       禁用等待动画，始终改为输出普通状态文字。
#
#   CZG_CREDENTIAL_PROVIDER=bitwarden|none
#       选择凭据适配器。默认 bitwarden；设为 none 时不读取 Keychain/Bitwarden。
#       bitwarden.sh 还支持 CZG_BITWARDEN_ACCOUNT、CZG_BITWARDEN_SERVICE、
#       CZG_BITWARDEN_ITEM 和 CZG_BITWARDEN_FIELD。
#
# ==============================================================================

# -e：任何未显式处理的命令失败都立即退出。
# -u：读取未定义变量时退出，避免凭据变量为空却继续执行。
# -o pipefail：管道中任意一段失败，整个管道都返回失败状态。
set -euo pipefail

# ==============================================================================
# 一、解析 Git 钩子参数
# ==============================================================================

# $1 是 Git 提供的提交消息文件，属于必需参数。
# `:?` 会在参数缺失时输出指定错误并终止脚本，而不是继续传递空路径。
message_file=${1:?missing commit message file}

# $2 表示消息来源；未提供时使用空字符串。
source_name=${2:-}

# 当 source 为 message 时，用户通过 `git commit -m`、`git commit -F` 等
# 非交互方式提供了完整消息，不需要再启动 czg 修改提交内容。
#
# 注意：这里正常退出（状态码 0），不是错误退出。
if [[ "$source_name" == "message" ]]; then
  exit 0
fi

# ==============================================================================
# 二、切换到仓库根目录
# ==============================================================================

# Git 钩子可能从子目录或其他工作目录触发。后续的 .report-foundry/commit/cli/commit.cjs
# 使用仓库根目录相对路径，因此先解析顶层目录并统一切换过去。
repo_root=$(git rev-parse --show-toplevel)
cd "$repo_root"

# ==============================================================================
# 三、spinner 配置与通用执行函数
# ==============================================================================

# 读取凭据时 Node 进程尚未启动，所以这里用 Bash 实现一个轻量 spinner。
# 每个元素是一帧 Braille 字符，按数组顺序循环形成旋转效果。
spinner_frames=('⠋' '⠙' '⠹' '⠸' '⠼' '⠴' '⠦' '⠧' '⠇' '⠏')

# 每帧间隔 0.08 秒，既足够流畅，又不会产生过多终端刷新。
spinner_interval=0.08

# 命令成功或失败时显示的符号和 ANSI 颜色。
# ANSI 只在 TTY 中输出，避免日志文件或 CI 页面出现控制字符。
success_mark='✔'
failure_mark='✖'
color_green=$'\033[32m'
color_red=$'\033[31m'
color_reset=$'\033[0m'

# 判断当前环境是否适合显示动态 spinner。
#
# 只有同时满足以下条件才启用：
#
#   1. stderr 已连接到终端；
#   2. TERM 不是 dumb；
#   3. 用户没有通过 CZG_NO_SPINNER=1 显式禁用。
#
# 重定向到文件、CI、编辑器集成终端等场景通常不是 TTY，此时应输出普通文字，
# 避免把不可见的控制字符写进日志。
spinner_enabled() {
  [[ -t 2 ]] \
    && [[ ${TERM:-dumb} != dumb ]] \
    && [[ ${CZG_NO_SPINNER:-0} != 1 ]]
}

# 在 spinner 动画中执行命令，并完整保留被包装命令的退出状态。
#
# 用法：
#
#   run_with_spinner "正在处理..." "已处理完成" "处理失败" command arg1 arg2
#
# 执行流程：
#
#   1. 提取并移除运行中、成功、失败三段提示文字，剩余参数视为待执行命令；
#   2. 非 TTY 环境打印开始提示并执行命令；
#   3. TTY 环境启动后台子 shell 循环绘制动画；
#   4. 同步等待目标命令完成并记录其退出码；
#   5. 无论成功或失败都停止动画、清除等待行；
#   6. 成功时显示绿色 ✔，失败时显示红色 ✖；
#   7. 返回目标命令原本的退出码，交给调用方决定是否回退。
run_with_spinner() {
  # 第一个参数是执行中的提示文案，不能为空。
  local message=${1:?missing spinner message}

  # 第二个参数是成功后的提示文案，不能为空。
  local done_message=${2:?missing spinner completion message}

  # 第三个参数是失败后的提示文案，不能为空。
  local failure_message=${3:?missing spinner failure message}

  # 移除三段提示文案后，$@ 中只剩真正要执行的命令及其参数。
  shift 3

  # result_code 保存目标命令退出码。
  # spinner_pid 保存后台动画子进程 PID。
  # frame 保存当前动画帧索引。
  local result_code=0 spinner_pid='' frame=0

  if spinner_enabled; then
    # 在后台子 shell 中运行无限循环，持续刷新同一行动画。
    #
    # 子 shell 的作用：
    #
    #   - 隔离循环变量和控制字符输出；
    #   - 捕获 INT/TERM 后正常退出，避免终端留下后台循环；
    #   - 不改变父 shell 的 trap 和变量状态。
    (
      trap 'exit 0' INT TERM
      while :; do
        # \r 回到行首；\033[K 清除当前行；随后绘制新一帧。
        printf '\r\033[K%s %s' \
          "${spinner_frames[$frame]}" \
          "$message" >&2

        # 递增帧索引，并用取模运算实现循环播放。
        frame=$(((frame + 1) % ${#spinner_frames[@]}))

        # 使用小数秒控制刷新频率。
        sleep "$spinner_interval"
      done
    ) &

    # 记录后台动画 PID，稍后用于向该进程发送终止信号。
    spinner_pid=$!
  else
    # 非交互环境不做动画，但要保留一行人类可读的状态说明。
    printf '%s\n' "$message" >&2
  fi

  # 这里不能直接写 `"$@"`：
  #
  # 在 `set -e` 下，目标命令非零退出会立即结束脚本，导致后台 spinner
  # 没有机会被清理。使用 `|| result_code=$?` 捕获退出状态，再继续收尾。
  "$@" || result_code=$?

  # 只有启动过后台动画时才需要停止并回收子进程。
  if [[ -n "$spinner_pid" ]]; then
    # 目标命令结束后停止后台动画。
    # 即使进程已经自行退出，这里的失败也可以安全忽略。
    kill "$spinner_pid" 2>/dev/null || true

    # 回收后台子进程，避免留下僵尸进程。
    wait "$spinner_pid" 2>/dev/null || true

    # 清除只包含 spinner 的当前行，避免提示残留。
    printf '\r\033[K' >&2
  fi

  # 根据退出码选择成功或失败状态，避免把失败命令误标为成功。
  local status_mark status_message status_color
  if ((result_code == 0)); then
    status_mark=$success_mark
    status_message=$done_message
    status_color=$color_green
  else
    status_mark=$failure_mark
    status_message=$failure_message
    status_color=$color_red
  fi

  if [[ -t 2 && ${TERM:-dumb} != dumb ]]; then
    # TTY 中成功使用绿色、失败使用红色，并恢复默认颜色。
    printf '%s%s%s %s\n' \
      "$status_color" \
      "$status_mark" \
      "$color_reset" \
      "$status_message" >&2
  else
    # 非 TTY 环境只输出纯文本，确保日志可读且易于检索。
    printf '%s %s\n' "$status_mark" "$status_message" >&2
  fi

  # 把目标命令的原始状态码返回给调用方。
  return "$result_code"
}

# ==============================================================================
# 四、选择凭据适配器
# ==============================================================================

# 环境变量已提供 AI Key，或用户显式关闭 AI 时，不加载任何凭据适配器。
# CZ_OPENAI_TOKEN 是 ai/client.cjs 支持的另一个变量，也应被视为“已有 Key”。
credential_provider=${CZG_CREDENTIAL_PROVIDER:-bitwarden}
if [[ -z "${CZ_OPENAI_TOKEN:-}" && -z "${CZ_OPENAI_API_KEY:-}" && ${CZG_NO_AI:-0} != 1 ]]; then
  case "$credential_provider" in
    bitwarden)
      # 适配器只导出 CZ_OPENAI_API_KEY，不修改 Git 钩子参数或提交流程。
      # 动态 source 让用户可以在不删除 Bitwarden 配置的情况下选择其他 provider。
      cli_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
      # shellcheck source=bitwarden.sh
      source "$cli_dir/bitwarden.sh"
      if ! bitwarden_load_ai_key run_with_spinner; then
        printf 'bw: 未加载 AI Key，使用普通提交模式。\n' >&2
      fi
      ;;
    none)
      # 显式跳过凭据读取；commit.cjs 仍可读取 .czrc 或环境变量。
      ;;
    *)
      printf '未知凭据适配器: %s，使用普通提交模式。\n' "$credential_provider" >&2
      ;;
  esac
fi

# ==============================================================================
# 五、进入 commit.cjs 交互流程
# ==============================================================================

# commit.cjs 负责读取暂存区、生成 AI 摘要、启动 czg 并写入提交消息。
#
# `--hook` 表示当前由 Git 钩子触发；`"$message_file"` 告诉它最终写入哪个文件。
# `< /dev/tty` 把交互输入显式接到控制终端：
#
#   - Git 钩子的 stdin 不保证可用于交互；
#   - czg 的选择列表需要读取真实键盘输入；
#   - 凭据适配器在 Node 子进程启动前完成，AI 调用由 Node 子进程完成。
#
# 该命令是脚本最后一步，其退出码会原样成为 prepare-commit-msg 钩子的结果；
# 非零状态会阻止 Git 创建提交。
node ".report-foundry/commit/cli/commit.cjs" --hook "$message_file" </dev/tty
