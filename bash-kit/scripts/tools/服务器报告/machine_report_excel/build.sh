#!/usr/bin/env bash
#
# 构建服务器报告。
#
# 源码按职责拆在 src/ 下；本脚本把它们合并成根目录唯一的运行文件：
#   ./server_report.sh
#
# 不生成 table_kit.sh、csv_merge.sh 或 dist/。表格渲染、CSV 编码等能力
# 都是 server_report.sh 的内部模块。

set -eu

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
OUT="$ROOT/server_report.sh"
TMP="$OUT.tmp.$$"

TABLE_MODULES=(
    "src/table/text.sh"
    "src/table/render.sh"
    "src/table/csv.sh"
)
HANDLER_MODULES=(
    "src/handlers/collect.sh"
    "src/handlers/handlers.sh"
    "src/handlers/disks.sh"
)
REPORT_MODULES=(
    "src/report/args.sh"
    "src/report/registry.sh"
    "src/report/columns.sh"
    "src/report/selection.sh"
    "src/report/collect.sh"
    "src/report/output.sh"
    "src/report/main.sh"
)

cleanup() {
    rm -f "$TMP"
}
trap cleanup EXIT

emit_header() {
    cat <<'EOF'
#!/usr/bin/env bash
# shellcheck shell=bash
# shellcheck disable=SC2034
#
# 服务器报告：列注册、统一采集、终端表格与 CSV 导出。
#
# 本文件由 build.sh 生成，不要直接编辑。
# 请修改 src/ 下对应模块后重新运行 ./build.sh。
EOF
}

emit_modules() {
    local module
    for module in "$@"; do
        printf '\n# ============================================================\n'
        printf '# 模块: %s\n' "$module"
        printf '# ============================================================\n\n'
        cat "$ROOT/$module"
    done
}

check_syntax() {
    local file
    for file in "$@"; do
        /bin/bash -n "$file" || {
            printf '语法检查失败: %s\n' "$file" >&2
            return 1
        }
    done
}

{
    emit_header
    printf '\nset -u\n\n'
    emit_modules "${TABLE_MODULES[@]}"
    emit_modules "${HANDLER_MODULES[@]}"
    emit_modules "${REPORT_MODULES[@]}"
    printf '\nserver_report_main "$@"\n'
} >"$TMP"

printf '检查源码语法...\n'
check_syntax "$ROOT"/src/table/*.sh "$ROOT"/src/handlers/*.sh \
    "$ROOT"/src/report/*.sh

printf '检查成品语法...\n'
check_syntax "$TMP"

if command -v shellcheck >/dev/null 2>&1; then
    printf '运行 shellcheck（源码与成品）...\n'
    # 源码模块分开检查时，其他模块使用的全局变量会被误报为 SC2034；
    # 成品拼接后仍会执行完整检查，因此这里只忽略这一条跨文件误报。
    shellcheck -s bash -e SC2034 "$ROOT"/src/table/*.sh \
        "$ROOT"/src/handlers/*.sh "$ROOT"/src/report/*.sh
    shellcheck "$TMP"
fi

chmod +x "$TMP"
mv "$TMP" "$OUT"
trap - EXIT

printf '构建完成:\n  %s\n' "$OUT"
