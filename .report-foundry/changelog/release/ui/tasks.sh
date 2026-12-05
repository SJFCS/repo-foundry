# @module release/ui/tasks
# shellcheck shell=bash
#
# 任务窗格与 Git 窗格的数据模型。调用方只更新状态，渲染由 ui 层完成。

TASK_IDS=()
TASK_LABELS=()
TASK_DETAILS=()
TASK_STATES=()
TASK_STARTED_AT=()
TASK_ENDED_AT=()
TASK_ACTIVE_INDEX=-1
TASK_FOUND_INDEX=-1
UI_RUNNING_TASK_ID=""
UI_CURRENT_STEP="准备发布"

export UI_CURRENT_STEP

GIT_VIEW_KEYS=()
GIT_VIEW_VALUES=()

# 清空任务与 Git 窗格状态。
# 用法: task_reset
task_reset() {
  TASK_IDS=()
  TASK_LABELS=()
  TASK_DETAILS=()
  TASK_STATES=()
  TASK_STARTED_AT=()
  TASK_ENDED_AT=()
  TASK_ACTIVE_INDEX=-1
  TASK_FOUND_INDEX=-1
  UI_RUNNING_TASK_ID=""
  UI_CURRENT_STEP="准备发布"
  git_view_reset
}

# 查找任务 id，结果写入 TASK_FOUND_INDEX。
# 用法: task_find <id>
task_find() {
  local needle="$1" index

  for ((index = 0; index < ${#TASK_IDS[@]}; index += 1)); do
    if [[ "${TASK_IDS[index]}" == "$needle" ]]; then
      TASK_FOUND_INDEX=$index
      return 0
    fi
  done

  TASK_FOUND_INDEX=-1
  return 1
}

# 注册任务；重复 id 只更新标签和详情。
# 用法: task_define <id> <标签> [详情]
task_define() {
  local id="$1" label="$2" detail="${3:-}"

  if task_find "$id"; then
    TASK_LABELS[TASK_FOUND_INDEX]="$label"
    TASK_DETAILS[TASK_FOUND_INDEX]="$detail"
    return 0
  fi

  TASK_IDS+=("$id")
  TASK_LABELS+=("$label")
  TASK_DETAILS+=("$detail")
  TASK_STATES+=("pending")
  TASK_STARTED_AT+=("0")
  TASK_ENDED_AT+=("0")
}

# 设置任务内部状态。
# 用法: task_set <id> <状态> [详情]
task_set() {
  local id="$1" state="$2" detail="${3:-}" index

  task_find "$id" || {
    task_define "$id" "$id" "$detail"
    task_find "$id" || return 1
  }
  index=$TASK_FOUND_INDEX
  TASK_STATES[index]="$state"
  [[ -z "$detail" ]] || TASK_DETAILS[index]="$detail"

  case "$state" in
    running)
      TASK_STARTED_AT[index]=$SECONDS
      TASK_ENDED_AT[index]=0
      TASK_ACTIVE_INDEX=$index
      UI_RUNNING_TASK_ID="$id"
      UI_CURRENT_STEP="${TASK_LABELS[index]} · ${TASK_DETAILS[index]}"
      ;;
    done | skipped | failed | stopped)
      TASK_ENDED_AT[index]=$SECONDS
      if ((TASK_ACTIVE_INDEX == index)); then
        TASK_ACTIVE_INDEX=-1
      fi
      if [[ "$UI_RUNNING_TASK_ID" == "$id" ]]; then
        UI_RUNNING_TASK_ID=""
      fi
      ;;
  esac

  ui_touch
}

# 将任务标记为执行中。
# 用法: task_start <id> [详情]
task_start() {
  task_set "$1" running "${2:-}"
}

# 更新执行中任务的详情。
# 用法: task_progress <id> <详情>
task_progress() {
  local id="$1" detail="$2"

  task_find "$id" || return 1
  TASK_DETAILS[TASK_FOUND_INDEX]="$detail"
  if [[ "$id" == "$UI_RUNNING_TASK_ID" ]]; then
    UI_CURRENT_STEP="${TASK_LABELS[TASK_FOUND_INDEX]} · $detail"
  fi
  ui_touch
}

# 将任务标记为完成。
# 用法: task_done <id> [详情]
task_done() {
  task_set "$1" 'done' "${2:-}"
  task_find "$1" || return 1
  UI_CURRENT_STEP="${TASK_LABELS[TASK_FOUND_INDEX]} · 完成"
}

# 将任务标记为停止/中断。
# 用法: task_stop <id> [原因]
task_stop() {
  task_set "$1" stopped "${2:-}"
}

# 将任务标记为跳过。
# 用法: task_skip <id> [原因]
task_skip() {
  task_set "$1" skipped "${2:-}"
}

# 将任务标记为失败。
# 用法: task_fail <id> [原因]
task_fail() {
  task_set "$1" failed "${2:-}"
}

# 清空 Git 窗格并恢复固定字段顺序。
# 用法: git_view_reset
git_view_reset() {
  GIT_VIEW_KEYS=(repo branch upstream worktree)
  GIT_VIEW_VALUES=("" "" "" "")
}

# 更新 Git 窗格字段。
# 用法: git_view_set <repo|branch|upstream|worktree> <值>
git_view_set() {
  local key="$1" value="$2" index

  for ((index = 0; index < ${#GIT_VIEW_KEYS[@]}; index += 1)); do
    if [[ "${GIT_VIEW_KEYS[index]}" == "$key" ]]; then
      GIT_VIEW_VALUES[index]="$value"
      return 0
    fi
  done

  GIT_VIEW_KEYS+=("$key")
  GIT_VIEW_VALUES+=("$value")
}

# 初始化任务窗格默认任务。
# 用法: task_prepare_release_tasks
task_prepare_release_tasks() {
  task_reset
  task_define tag "Tag" "等待检查"
  task_define changelog "Changelog" "等待检查"
  task_define commit "Commit" "等待检查"
  task_define push "Push" "等待检查"
  task_define release "Release" "等待检查"
  UI_CURRENT_STEP="准备发布"
}
