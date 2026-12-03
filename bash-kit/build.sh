#!/usr/bin/env bash
# shellcheck disable=SC2094
# ---------------------------------------------------------------------------
# bash-kit build
#
# 用法: ./build.sh [--strict] scripts/tools-demo.sh [dist/tools-demo.sh]
#
# 设计:
#   1. 入口脚本 source 模块；source 是依赖图的真实来源。
#   2. source 是唯一依赖来源；公开 API 由组件目录结构表达。
#   3. 构建器从入口脚本出发，收集实际调用的库函数。
#   4. 递归扫描被调用函数体，保留传递依赖，剔除未使用函数。
#   5. 输出一个不包含 source、可直接运行的独立 .sh。
#   6. @source-only 区块参与依赖解析，但不会复制到最终产物。
#   7. 注释只跟随紧邻的函数或顶层语句；被空行隔开的分节说明不进入产物。
#   8. @BuildOutput 为入口提供默认输出路径；第二个参数可以覆盖它。
# ---------------------------------------------------------------------------

set -euo pipefail

KIT_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
SRC_ROOT="$KIT_ROOT/src"
WORK_DIR=$(mktemp -d "${TMPDIR:-/tmp}/bash-kit-build.XXXXXX")
STRICT=0
BUILD_SPINNER_ACTIVE=0
BUILD_SPINNER_MESSAGE=""

# shellcheck source=src/core/boolean.sh
source "$SRC_ROOT/core/boolean.sh"
# shellcheck source=src/core/color.sh
source "$SRC_ROOT/core/color.sh"
# shellcheck source=src/core/log.sh
source "$SRC_ROOT/core/log.sh"
# shellcheck source=src/core/utils.sh
source "$SRC_ROOT/core/utils.sh"
# shellcheck source=src/ui/spinner.sh
source "$SRC_ROOT/ui/spinner.sh"

build_spinner_start() {
  ((BUILD_SPINNER_ACTIVE)) && return 0
  is_tty 2 || return 0

  spinner_start "$BUILD_SPINNER_MESSAGE"
  BUILD_SPINNER_ACTIVE=1
}

build_spinner_stop() {
  ((BUILD_SPINNER_ACTIVE)) || return 0

  BUILD_SPINNER_ACTIVE=0
  spinner_stop 0
}

cleanup() {
  build_spinner_stop
  rm -rf -- "$WORK_DIR"
}
trap cleanup EXIT INT TERM HUP

usage() {
  cat <<'EOF'
用法: ./build.sh [--strict] <入口脚本> [输出文件]

  --strict   将模块元数据警告视为错误
  -h, --help 显示帮助

示例:
  ./build.sh scripts/tools-demo.sh
  ./build.sh scripts/tools-demo.sh /tmp/custom-tools-demo.sh

入口脚本可以声明默认输出：
  # @BuildOutput dist/tools-demo.sh
相对路径以仓库根目录为基准；显式传入的输出文件优先。
EOF
}

die() {
  build_spinner_stop
  printf 'build: %s\n' "$*" >&2
  exit 1
}

warn() {
  local restart_spinner=0

  ((BUILD_SPINNER_ACTIVE)) && restart_spinner=1
  build_spinner_stop
  printf 'build: warning: %s\n' "$*" >&2
  if ((STRICT)); then
    exit 1
  fi
  if ((restart_spinner)); then
    build_spinner_start
  fi
  return 0
}

while (($# > 0)); do
  case "$1" in
    --strict) STRICT=1 ;;
    -h|--help)
      usage
      exit 0
      ;;
    --)
      shift
      break
      ;;
    -*)
      die "未知参数: $1"
      ;;
    *)
      break
      ;;
  esac
  shift
done

(( $# == 1 || $# == 2 )) || {
  usage >&2
  exit 2
}

ENTRY_INPUT="$1"
OUTPUT_INPUT="${2:-}"
ENTRY_DIR=$(cd "$(dirname "$ENTRY_INPUT")" && pwd)
ENTRY="$ENTRY_DIR/$(basename "$ENTRY_INPUT")"

[[ -f "$ENTRY" ]] || die "入口脚本不存在: $ENTRY"

ENTRY_SHEBANG='#!/usr/bin/env bash'
ENTRY_BODY="$WORK_DIR/entry-body.sh"
: >"$ENTRY_BODY"
BUILD_OUTPUT_DEFAULT=''
BUILD_SPINNER_MESSAGE="构建 ${ENTRY#"$KIT_ROOT/"}"
build_spinner_start

MODULE_IDS=()
MODULE_FILES=()
MODULE_TOP_FILES=()
MODULE_DECLARED=()

FUNCTION_NAMES=()
FUNCTION_MODULES=()
FUNCTION_FILES=()

SEEN_FILES=()
FILE_MODULES=()

MODULE_FOUND_INDEX=-1
FUNCTION_FOUND_INDEX=-1

safe_name() {
  printf '%s' "$1" | tr '/.' '__'
}

bundle_metadata_comment() {
  case "$1" in
    '# Depends:'*|'# BuildOutput:'*|'# @BuildOutput'*|\
    '# shellcheck shell=bash'|\
    '# shellcheck source='*|'# shellcheck source-path='*)
      return 0
      ;;
  esac
  return 1
}

module_index() {
  local needle="$1" index

  for ((index = 0; index < ${#MODULE_IDS[@]}; index += 1)); do
    if [[ "${MODULE_IDS[index]}" == "$needle" ]]; then
      MODULE_FOUND_INDEX=$index
      return 0
    fi
  done

  MODULE_FOUND_INDEX=-1
  return 1
}

function_index() {
  local needle="$1" index

  for ((index = 0; index < ${#FUNCTION_NAMES[@]}; index += 1)); do
    if [[ "${FUNCTION_NAMES[index]}" == "$needle" ]]; then
      FUNCTION_FOUND_INDEX=$index
      return 0
    fi
  done

  FUNCTION_FOUND_INDEX=-1
  return 1
}

file_seen() {
  local needle="$1" item

  ((${#SEEN_FILES[@]} > 0)) || return 1

  for item in "${SEEN_FILES[@]}"; do
    [[ "$item" == "$needle" ]] && return 0
  done
  return 1
}

module_id_for_file() {
  local file="$1"

  if [[ "$file" == "$SRC_ROOT/"* ]]; then
    local relative="${file#"$SRC_ROOT/"}"
    printf '%s' "${relative%.sh}"
  elif [[ "$file" == "$ENTRY_DIR/"* ]]; then
    local relative="${file#"$ENTRY_DIR/"}"
    printf '%s' "${relative%.sh}"
  else
    printf '%s' "$(basename "$file" .sh)"
  fi
}

module_for_file() {
  local needle="$1" index

  for ((index = 0; index < ${#FILE_MODULES[@]}; index += 1)); do
    if [[ "${SEEN_FILES[index]}" == "$needle" ]]; then
      printf '%s' "${FILE_MODULES[index]}"
      return 0
    fi
  done
  return 1
}

register_module() {
  local id="$1" file="$2" index top

  if module_index "$id"; then
    return 0
  fi

  index=${#MODULE_IDS[@]}
  MODULE_IDS+=("$id")
  MODULE_FILES+=("$file")
  MODULE_DECLARED+=("0")
  top="$WORK_DIR/top-$(safe_name "$id").sh"
  : >"$top"
  MODULE_TOP_FILES+=("$top")
  MODULE_FOUND_INDEX=$index
  return 0
}

register_function() {
  local name="$1" module="$2" file="$3" index

  if function_index "$name"; then
    index=$FUNCTION_FOUND_INDEX
    die "函数重复定义: ${name}（${FUNCTION_MODULES[index]} 与 ${module}）"
  fi

  FUNCTION_NAMES+=("$name")
  FUNCTION_MODULES+=("$module")
  FUNCTION_FILES+=("$file")
}

resolve_source_path() {
  local from_file="$1" raw="$2" path base_dir

  path="$raw"
  path="${path%$'\r'}"
  path="${path#"${path%%[![:space:]]*}"}"
  path="${path%"${path##*[![:space:]]}"}"

  if [[ "$path" == \"*\" && "$path" == *\" ]]; then
    path="${path:1:${#path}-2}"
  elif [[ "$path" == \'*\' && "$path" == *\' ]]; then
    path="${path:1:${#path}-2}"
  fi

  path="${path//\$\{BASH_KIT_ROOT\}/$KIT_ROOT}"
  path="${path//\$BASH_KIT_ROOT/$KIT_ROOT}"
  path="${path//\$\{BASH_KIT_SRC\}/$SRC_ROOT}"
  path="${path//\$BASH_KIT_SRC/$SRC_ROOT}"
  path="${path//\$\{SCRIPT_DIR\}/$(dirname "$from_file")}"
  path="${path//\$SCRIPT_DIR/$(dirname "$from_file")}"
  path="${path//\$\{ENTRY_DIR\}/$ENTRY_DIR}"
  path="${path//\$ENTRY_DIR/$ENTRY_DIR}"

  if [[ "$path" == *'$'* ]]; then
    die "无法解析 source 路径: ${raw}（在 ${from_file}）"
  fi

  if [[ "$path" != /* ]]; then
    path="$(dirname "$from_file")/$path"
  fi

  base_dir=$(cd "$(dirname "$path")" 2>/dev/null && pwd) ||
    die "source 目标目录不存在: ${path}（在 ${from_file}）"
  printf '%s/%s' "$base_dir" "$(basename "$path")"
}

source_argument() {
  local line="$1"

  line="${line#"${line%%[![:space:]]*}"}"
  if [[ "$line" =~ ^(source|\.)[[:space:]]+(.+)$ ]]; then
    printf '%s' "${BASH_REMATCH[2]}"
    return 0
  fi
  return 1
}

function_start_name() {
  local line="$1"

  if [[ "$line" =~ ^[[:space:]]*function[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*(\(\))?[[:space:]]*\{[[:space:]]*$ ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
    return 0
  fi

  if [[ "$line" =~ ^[[:space:]]*([A-Za-z_][A-Za-z0-9_]*)[[:space:]]*\(\)[[:space:]]*\{[[:space:]]*$ ]]; then
    printf '%s' "${BASH_REMATCH[1]}"
    return 0
  fi

  return 1
}

heredoc_marker_start() {
  local line="$1" rest marker

  [[ "$line" == *'<<'* ]] || return 1
  [[ "$line" =~ ^[[:space:]]*# ]] && return 1

  rest="${line#*<<}"
  [[ "$rest" == '<'* ]] && return 1
  rest="${rest#-}"
  rest="${rest#"${rest%%[![:space:]]*}"}"

  case "$rest" in
    \'*\')
      marker="${rest#\'}"
      marker="${marker%%\'*}"
      ;;
    \"*\")
      marker="${rest#\"}"
      marker="${marker%%\"*}"
      ;;
    [A-Za-z_]*)
      marker="${rest%%[!A-Za-z0-9_]*}"
      ;;
    *)
      return 1
      ;;
  esac

  [[ -n "$marker" ]] || return 1
  printf '%s' "$marker"
}

parse_module() {
  local file="$1" module_id module_index_value top_file line source_path
  local current_id="" in_function=0 function_name="" function_file=""
  local module_line=0 heredoc_marker="" next_heredoc=""
  local pending_comments=""

  file_seen "$file" && return 0
  SEEN_FILES+=("$file")
  module_id=$(module_id_for_file "$file")
  register_module "$module_id" "$file"
  module_index_value=$MODULE_FOUND_INDEX
  FILE_MODULES+=("$module_id")
  top_file="${MODULE_TOP_FILES[module_index_value]}"

  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    module_line=$((module_line + 1))

    if [[ -n "$heredoc_marker" ]]; then
      if ((in_function)); then
        printf '%s\n' "$line" >>"$function_file"
      else
        printf '%s\n' "$line" >>"$top_file"
      fi
      if [[ "$line" == "$heredoc_marker" ]]; then
        heredoc_marker=""
      fi
      continue
    fi

    if ((in_function)); then
      printf '%s\n' "$line" >>"$function_file"
      if [[ "$line" == *'<<'* ]] &&
        next_heredoc=$(heredoc_marker_start "$line"); then
        heredoc_marker="$next_heredoc"
        continue
      fi
      if [[ "$line" =~ ^\}[[:space:]]*$ ]]; then
        register_function "$function_name" "$module_id" "$function_file"
        in_function=0
        function_name=""
        function_file=""
      fi
      continue
    fi

    if [[ -z "$line" ]]; then
      pending_comments=""
      printf '\n' >>"$top_file"
      continue
    fi

    case "$line" in
      *'# @module '*)
        pending_comments=""
        current_id="${line#*# @module }"
        current_id="${current_id%"${current_id##*[![:space:]]}"}"
        MODULE_DECLARED[module_index_value]=1
        if [[ "$current_id" != "$module_id" ]]; then
          warn "${file} 声明 @module ${current_id}，但路径推导为 ${module_id}"
        fi
        continue
        ;;
    esac

    if [[ "$line" =~ ^[[:space:]]*# ]]; then
      bundle_metadata_comment "$line" && continue
      pending_comments+="$line"$'\n'
      continue
    fi

    if source_path=$(source_argument "$line"); then
      pending_comments=""
      source_path=$(resolve_source_path "$file" "$source_path")
      [[ -f "$source_path" ]] || die "source 文件不存在: ${source_path}（在 ${file}）"
      parse_module "$source_path"
      continue
    fi

    if function_name=$(function_start_name "$line"); then
      function_file="$WORK_DIR/function-$(safe_name "$module_id")-$(safe_name "$function_name").sh"
      printf '%s%s\n' "$pending_comments" "$line" >"$function_file"
      pending_comments=""
      in_function=1
      continue
    fi

    if [[ -n "$pending_comments" ]]; then
      printf '%s' "$pending_comments" >>"$top_file"
      pending_comments=""
    fi

    if [[ "$line" == *'<<'* ]] &&
      next_heredoc=$(heredoc_marker_start "$line"); then
      heredoc_marker="$next_heredoc"
    fi
    printf '%s\n' "$line" >>"$top_file"
  done <"$file"

  [[ -z "$heredoc_marker" ]] ||
    die "heredoc 未结束: ${heredoc_marker}（${file}:${module_line}）"
  ((in_function == 0)) ||
    die "函数未正确结束: ${function_name}（${file}:${module_line}）"
}

parse_entry() {
  local line source_path first=1 heredoc_marker="" next_heredoc="" source_only=0
  local pending_comments=""

  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"

    if [[ -n "$heredoc_marker" ]]; then
      printf '%s\n' "$line" >>"$ENTRY_BODY"
      if [[ "$line" == "$heredoc_marker" ]]; then
        heredoc_marker=""
      fi
      continue
    fi

    if ((first)); then
      first=0
      if [[ "$line" == '#!'* ]]; then
        ENTRY_SHEBANG="$line"
        continue
      fi
    fi

    if [[ "$line" == '# @source-only-start' ]]; then
      pending_comments=""
      source_only=1
      continue
    fi
    if [[ "$line" == '# @source-only-end' ]]; then
      source_only=0
      continue
    fi

    if source_path=$(source_argument "$line"); then
      pending_comments=""
      source_path=$(resolve_source_path "$ENTRY" "$source_path")
      [[ -f "$source_path" ]] || die "source 文件不存在: $source_path"
      parse_module "$source_path"
      continue
    fi

    ((source_only == 0)) || continue

    if [[ "$line" =~ ^[[:space:]]*#[[:space:]]*@BuildOutput([[:space:]]+(.*))?$ ]]; then
      local build_output="${BASH_REMATCH[2]:-}"
      build_output="${build_output#"${build_output%%[![:space:]]*}"}"
      build_output="${build_output%"${build_output##*[![:space:]]}"}"
      [[ -n "$build_output" ]] ||
        die "@BuildOutput 缺少输出路径（${ENTRY}）"
      [[ -z "$BUILD_OUTPUT_DEFAULT" ]] ||
        die "@BuildOutput 重复声明（${ENTRY}）"
      BUILD_OUTPUT_DEFAULT="$build_output"
      pending_comments=""
      continue
    fi

    if [[ -z "$line" ]]; then
      if [[ -n "$pending_comments" ]]; then
        printf '%s' "$pending_comments" >>"$ENTRY_BODY"
        pending_comments=""
      fi
      printf '\n' >>"$ENTRY_BODY"
      continue
    fi

    if [[ "$line" =~ ^[[:space:]]*# ]]; then
      bundle_metadata_comment "$line" && continue
      pending_comments+="$line"$'\n'
      continue
    fi

    if [[ -n "$pending_comments" ]]; then
      printf '%s' "$pending_comments" >>"$ENTRY_BODY"
      pending_comments=""
    fi

    if [[ "$line" == *'<<'* ]] &&
      next_heredoc=$(heredoc_marker_start "$line"); then
      heredoc_marker="$next_heredoc"
    fi
    printf '%s\n' "$line" >>"$ENTRY_BODY"
  done <"$ENTRY"

  [[ -z "$heredoc_marker" ]] ||
    die "入口脚本 heredoc 未结束: ${heredoc_marker}"
  ((source_only == 0)) ||
    die "入口脚本 @source-only 区块未结束"
  [[ -z "$pending_comments" ]] ||
    printf '%s' "$pending_comments" >>"$ENTRY_BODY"
}

enqueue_token() {
  local token="$1"

  function_index "$token" || return 0
  if ((!FUNCTION_INCLUDED[FUNCTION_FOUND_INDEX])); then
    FUNCTION_INCLUDED[FUNCTION_FOUND_INDEX]=1
    FUNCTION_QUEUE+=("$FUNCTION_FOUND_INDEX")
  fi
}

scan_tokens() {
  local file="$1" token

  while IFS= read -r token; do
    function_index "$token" || continue
    enqueue_token "$token"
  done < <(
    grep -v '^[[:space:]]*#' "$file" 2>/dev/null |
      grep -oE '[A-Za-z_][A-Za-z0-9_]*' || true
  )
}

parse_entry

if [[ -z "$OUTPUT_INPUT" ]]; then
  [[ -n "$BUILD_OUTPUT_DEFAULT" ]] ||
    die "缺少输出文件；请传入第二个参数或在入口声明 # @BuildOutput <路径>"
  case "$BUILD_OUTPUT_DEFAULT" in
    /*) OUTPUT_INPUT="$BUILD_OUTPUT_DEFAULT" ;;
    *) OUTPUT_INPUT="$KIT_ROOT/$BUILD_OUTPUT_DEFAULT" ;;
  esac
fi

OUTPUT_PARENT=$(dirname "$OUTPUT_INPUT")
mkdir -p "$OUTPUT_PARENT"
OUTPUT_DIR=$(cd "$OUTPUT_PARENT" && pwd)
OUTPUT="$OUTPUT_DIR/$(basename "$OUTPUT_INPUT")"

index=0
while ((index < ${#MODULE_IDS[@]})); do
  if ((!MODULE_DECLARED[index])) && [[ "${MODULE_IDS[index]}" != "index" ]]; then
    warn "模块 ${MODULE_IDS[index]} 缺少 @module 元数据"
  fi
  index=$((index + 1))
done

FUNCTION_INCLUDED=()
for ((index = 0; index < ${#FUNCTION_NAMES[@]}; index += 1)); do
  FUNCTION_INCLUDED[index]=0
done
FUNCTION_QUEUE=()

scan_tokens "$ENTRY_BODY"

queue_index=0
while ((queue_index < ${#FUNCTION_QUEUE[@]})); do
  function_index_value=${FUNCTION_QUEUE[queue_index]}
  scan_tokens "${FUNCTION_FILES[function_index_value]}"
  queue_index=$((queue_index + 1))
done

MODULE_INCLUDED=()
for ((index = 0; index < ${#MODULE_IDS[@]}; index += 1)); do
  MODULE_INCLUDED[index]=0
done

INCLUDED_FUNCTIONS=()
for ((index = 0; index < ${#FUNCTION_NAMES[@]}; index += 1)); do
  if ((FUNCTION_INCLUDED[index])); then
    INCLUDED_FUNCTIONS+=("$index")
    function_name="${FUNCTION_NAMES[index]}"
    module_name="${FUNCTION_MODULES[index]}"
    module_index "$module_name"
    MODULE_INCLUDED[MODULE_FOUND_INDEX]=1
  fi
done

INCLUDED_MODULES=()
for ((index = 0; index < ${#MODULE_IDS[@]}; index += 1)); do
  ((MODULE_INCLUDED[index])) && INCLUDED_MODULES+=("$index")
done

OUTPUT_TMP="$WORK_DIR/output.sh"
{
  printf '%s\n' "$ENTRY_SHEBANG"
  printf '# Generated by bash-kit build.sh\n'
  printf '# shellcheck disable=SC2034\n'
  printf '# Entry: %s\n' "${ENTRY#"$KIT_ROOT/"}"
  printf '# Modules:'
  if ((${#INCLUDED_MODULES[@]} > 0)); then
    for index in "${INCLUDED_MODULES[@]}"; do
      printf ' %s' "${MODULE_IDS[index]}"
    done
  fi
  printf '\n# Functions: %d selected, %d available\n\n' \
    "${#INCLUDED_FUNCTIONS[@]}" "${#FUNCTION_NAMES[@]}"

  if ((${#INCLUDED_MODULES[@]} > 0)); then
    for index in "${INCLUDED_MODULES[@]}"; do
      if [[ -s "${MODULE_TOP_FILES[index]}" ]]; then
        cat "${MODULE_TOP_FILES[index]}"
        printf '\n'
      fi
    done
  fi

  if ((${#INCLUDED_FUNCTIONS[@]} > 0)); then
    for index in "${INCLUDED_FUNCTIONS[@]}"; do
      cat "${FUNCTION_FILES[index]}"
      printf '\n'
    done
  fi

  cat "$ENTRY_BODY"
} >"$OUTPUT_TMP"

awk '
  /^[[:space:]]*$/ {
    if (blank) next
    blank = 1
    print
    next
  }
  {
    blank = 0
    print
  }
' "$OUTPUT_TMP" >"$OUTPUT_TMP.squeezed"
mv "$OUTPUT_TMP.squeezed" "$OUTPUT_TMP"

mkdir -p "$OUTPUT_DIR"
mv "$OUTPUT_TMP" "$OUTPUT"
chmod +x "$OUTPUT"

build_spinner_stop
printf 'built %s\n' "$OUTPUT"
printf '  modules:   %d/%d\n' "${#INCLUDED_MODULES[@]}" "${#MODULE_IDS[@]}"
printf '  functions: %d/%d\n' "${#INCLUDED_FUNCTIONS[@]}" "${#FUNCTION_NAMES[@]}"
printf '  size:      %s bytes\n' "$(wc -c <"$OUTPUT" | tr -d ' ')"
