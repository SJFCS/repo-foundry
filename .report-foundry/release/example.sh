#!/usr/bin/env bash
# demo.sh
# 演示逻辑 UI：加载任务 UI 和演示业务，运行非线性依赖图。
# shellcheck disable=SC1091
# shellcheck disable=SC2034

set -euo pipefail

SCRIPT_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
LIB_DIR="$SCRIPT_DIR/release-simple.d"

source "$LIB_DIR/support/terminal.sh"
source "$LIB_DIR/support/i18n.sh"
source "$LIB_DIR/support/process.sh"
source "$LIB_DIR/task-ui/state.sh"
source "$LIB_DIR/task-ui/style.sh"
source "$LIB_DIR/task-ui/dependencies.sh"
source "$LIB_DIR/task-ui/render.sh"
source "$LIB_DIR/task-ui/prompt.sh"
source "$LIB_DIR/task-ui/exec.sh"
source "$LIB_DIR/task-ui/runtime.sh"

task_ui_install_traps

# demo_business_prepare
# 用途：模拟准备环境，并直接维护任务开始与成功状态。
# 参数：无。
# 返回：0 准备成功；1 任务更新失败。
demo_business_prepare() {
  task_begin prepare "$(msg demo.prepare_spinner)" || return 1
  sleep 0.3
  task_finish_ok "$(msg demo.prepare_ok)" '.demo/ready'
}

# demo_business_lint
# 用途：模拟代码静态检查，并直接维护任务开始与成功状态。
# 参数：无。
# 返回：0 检查成功；1 任务更新失败。
demo_business_lint() {
  task_begin lint "$(msg demo.lint_spinner)" || return 1
  sleep 0.3
  task_finish_ok "$(msg demo.lint_ok)" '0 warnings'
}

# demo_business_build
# 用途：模拟构建；每次调用随机成功或失败，概率各 50%。
# 参数：无。
# 返回：0 构建成功；1 构建随机失败或任务更新失败。
demo_business_build() {
  task_begin build "$(msg demo.build_spinner)" || return 1
  sleep 0.3
  if ((RANDOM % 2 == 0)); then
    task_finish_fail "$(msg demo.build_fail)" 'random failure'
    return 1
  fi
  task_finish_ok "$(msg demo.build_ok)" '.demo/build'
}

# demo_business_package
# 用途：模拟打包产物，并直接维护任务开始与成功状态。
# 参数：无。
# 返回：0 打包成功；1 任务更新失败。
demo_business_package() {
  task_begin package "$(msg demo.package_spinner)" || return 1
  sleep 0.3
  task_finish_ok "$(msg demo.package_ok)" '.demo/package.tar.gz'
}

# demo_business_test
# 用途：模拟运行测试，并直接维护任务开始与成功状态。
# 参数：无。
# 返回：0 测试成功；1 任务更新失败。
demo_business_test() {
  task_begin test "$(msg demo.test_spinner)" || return 1
  sleep 0.3
  task_finish_ok "$(msg demo.test_ok)" '6 passed'
}

# demo_business_deploy
# 用途：模拟发布产物，并直接维护任务开始与成功状态。
# 参数：无。
# 返回：0 发布成功；1 任务更新失败。
demo_business_deploy() {
  task_begin deploy "$(msg demo.deploy_spinner)" || return 1
  sleep 0.3
  task_finish_ok "$(msg demo.deploy_ok)" 'local'
}

# demo_define_tasks
# 用途：定义含三个无依赖任务和多个组合依赖的非线性任务图。
# 参数：无。
# 返回：0 定义成功。
# 依赖图：
#   prepare 无依赖；lint 无依赖
#   build → prepare
#   package 无依赖
#   test → build、lint
#   deploy → test、package
demo_define_tasks() {

  task_reset
  task_panel "$(msg demo.legend_title)" "$(msg demo.legend_subtitle)" \
    "$(msg demo.legend_footer)"
  task_define legend_pending "Pending" "$(msg demo.action_pending)"
  task_define legend_blocked "Waiting" "$(msg demo.action_waiting)" legend_pending
  task_define legend_running "Running" "$(msg demo.action_running)"
  task_define legend_done "Done" "$(msg demo.action_done)"
  task_define legend_unknown "Unknown" "$(msg demo.action_unknown)"
  task_define legend_warning "Warning" "$(msg demo.action_warning)"
  task_define legend_failed "Failed" "$(msg demo.action_failed)"
  task_define legend_skipped "Skipped" "$(msg demo.action_skipped)"

  task_pending legend_pending "$(msg demo.action_pending)"
  task_blocked legend_blocked legend_pending
  task_running legend_running
  task_done legend_done "$(msg demo.action_done)" "$(msg demo.legend_detail)"
  task_unknown legend_unknown "$(msg demo.action_unknown)" \
    "$(msg demo.legend_unknown_detail)"
  task_warning legend_warning "$(msg demo.legend_warning_text)" \
    "$(msg demo.legend_warning_detail)"
  task_failed legend_failed "$(msg demo.action_failed)" \
    "$(msg demo.legend_failed_detail)"
  task_skip legend_skipped
  task_render
  info "$(msg demo.legend_line)"

  task_reset
  task_panel "$(msg demo.tasks_title)" "$(msg demo.tasks_subtitle)"
  # id、label、action、dep
  task_define prepare "Prepare" "$(msg demo.prepare_spinner)"
  task_define lint "Lint" "$(msg demo.lint_spinner)"
  task_define build "Build" "$(msg demo.build_spinner)" prepare
  task_define package "Package" "$(msg demo.package_spinner)"
  task_define test "Test" "$(msg demo.test_spinner)" build lint
  task_define deploy "Deploy" "$(msg demo.deploy_spinner)" test package
  TASK_CANCEL_HINT="$(msg demo.cancel_hint)"
}

# demo_parse_args <arg...>
# 用途：解析演示命令行参数。
# 参数：arg... 原始命令行参数。
# 返回：0 参数有效；未知参数时通过 die 退出 1。
# 副作用：--yes 设置 apply_all=1；--lang 设置 RELEASE_LANG；--help 打印帮助后退出 0。
demo_parse_args() {
  while (($#)); do
    case "$1" in
      -y | --yes) apply_all=1 ;;
      --lang)
        shift
        release_lang_set "${1-}"
        ;;
      --lang=*)
        release_lang_set "${1#--lang=}"
        ;;
      -h | --help)
        if [[ "$RELEASE_LANG" == 'en' ]]; then
          cat <<'EOF'
Usage: ./demo.sh [--lang zh|en] [-y|--yes]

  --lang zh|en  UI language; default: en
  -y, --yes     Run the complete demo without prompts

What it shows:
  1. Independent tasks: Prepare, Lint, Package
  2. Combined dependencies: Test needs Build + Lint; Deploy needs Test + Package
  3. Random build success/failure, retry, and preserved failure state
  4. Skip propagation to downstream tasks
  5. Inline spinners and success/failure/cancel results
EOF
        else
          cat <<'EOF'
用法: ./demo.sh [--lang zh|en] [-y|--yes]

  --lang zh|en  界面语言；默认 en
  -y, --yes  不暂停，自动完成全部演示

演示内容:
  1. 无依赖任务：Prepare、Lint、Package
  2. 组合依赖：Test 依赖 Build + Lint；Deploy 依赖 Test + Package
  3. 模拟构建随机成功/失败、失败保留与重试
  4. 跳过任务及其下游级联跳过
  5. 转圈动画和行内成功/失败/取消结果
EOF
        fi
        exit 0
        ;;
      *) die "$(msg demo.unknown_arg "$1")" ;;
    esac
    shift
  done
}

# demo_main
# 用途：按任务依赖图动态选择可执行任务，处理重试、跳过与最终摘要。
# 参数：无，读取 apply_all。
# 返回：0 完成或跳过；非构建步骤失败时退出非零。
# 说明：主循环不镜像业务状态，也不判断具体任务的失败分支。
#       业务函数自己声明生命周期；task_invoke 统一处理失败与重试提示。
demo_main() {
  local id
  demo_define_tasks
  info "$(msg demo.build_hint)"

  # 主循环是“刷新状态 → 选一个任务 → 交互 → 执行业务”的状态机。
  # 每轮只处理一个任务，避免业务函数互相嵌套或一次更新太多状态。
  while :; do
    # 1. 传播跳过：
    #    某个任务被跳过后，所有直接或间接依赖它的任务也应变为 skipped。
    #    该函数会反复检查直到不再产生新的级联，避免多级依赖漏标。
    task_cascade_all_skipped_deps

    # 2. 刷新依赖文案：
    #    只更新 pending/blocked 的任务。依赖全部完成时显示“待执行”，
    #    仍有依赖未完成时显示“等待 N”。done/failed/skipped 不会被覆盖，
    #    因此已完成或失败的结果会一直保留。
    task_refresh_dependencies "$(msg demo.action_ready)"

    # 3. 绘制顶部面板：
    #    此时任务状态和等待文案已经同步，避免先画再改造成闪烁或旧状态。
    task_render

    # 4. 选择一个当前可执行的任务：
    #    返回第一个“依赖已完成且状态为 pending/failed”的任务 id。
    #    这里用命令替换接收 id；状态为 failed 的任务仍可能被选中，
    #    所以失败后不需要额外写重试分支，下一轮会自然再次执行它。
    #    返回 1 表示没有可执行任务，整个流程结束。
    if ! id=$(task_next_runnable); then
      break
    fi

    # 5. 行内确认：
    #    task_prompt 返回 0 表示执行或已打开 apply_all；
    #    返回 1 表示用户按 s 跳过，本轮不调用业务，下一轮继续调度。
    #    Ctrl-C 由任务 UI 的 trap 统一取消并以 130 退出。
    if task_prompt "$id"; then
      # 6. 调用业务：
      #    按 id 拼接业务函数名，例如 build → demo_business_build。
      #    业务函数自行调用 task_begin/task_finish_ok/task_finish_fail；
      #    task_invoke 统一兜底失败状态并始终返回 0，
      #    因此主循环无需知道哪个任务可能失败，也不会被失败提前打断。
      task_invoke "demo_business_$id"
    fi
  done

  # 退出循环后进行本次结果汇总：
  # SKIPPED_TASKS 非空表示用户至少跳过了一个任务，打印跳过编号和名称。
  # 否则说明依赖图已全部执行完成，输出最终成功信息。
  if task_all_done; then
    success "$(msg demo.complete)"
  elif task_all_done_or_skipped; then
    warn "$(msg demo.skipped "${SKIPPED_TASKS[*]}")"
    info "$(msg demo.resume)"
  else
    error "$(msg demo.incomplete)"
    exit 1
  fi
}

demo_parse_args "$@"
demo_main
