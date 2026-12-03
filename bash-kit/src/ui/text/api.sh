# @module ui/text/api
# Depends: ui/text/internal ui/text/width
# shellcheck shell=bash

# shellcheck source-path=SCRIPTDIR
# shellcheck source=internal.sh
source "${BASH_KIT_SRC}/ui/text/internal.sh"
# shellcheck source-path=SCRIPTDIR
# shellcheck source=width.sh
source "${BASH_KIT_SRC}/ui/text/width.sh"

# 初始化文本宽度引擎；需要 Perl 的路径也会自动懒初始化。
# 用法: ui_display_init
ui_display_init() {
  _ui_text_engine_init
}

# 清洗终端控制序列，并将结果写入目标变量。
# 用法: ui_text_sanitize_to <目标变量> <文本>
ui_text_sanitize_to() {
  _ui_text_sanitize_to "$@"
}

# 清洗终端控制序列并输出结果。
# 用法: ui_text_sanitize <文本>
ui_text_sanitize() {
  local result=""

  _ui_text_sanitize_to result "${1:-}"
  printf '%s' "$result"
}

# 计算文本的终端显示宽度，并写入目标变量。
# 用法: ui_text_width_to <目标变量> <文本>
ui_text_width_to() {
  _ui_text_fast_width_to "$@"
}

# 计算文本的终端显示列数。
# 用法: width=$(display_width "$text")
display_width() {
  _ui_text_display_width "$@"
}

# 按终端显示宽度截断文本，并将结果写入目标变量。
# 用法: ui_text_clip_to <目标变量> <文本> <最大宽度>
ui_text_clip_to() {
  _ui_text_fast_clip_to "$@"
}

# 按显示列数截断，超宽时以“…”结尾。
# 用法: fitted=$(fit_display "$text" 40)
fit_display() {
  _ui_text_fit_display "$@"
}

# 截断或补空格使文本恰好占据指定显示宽度。
# 用法: ui_text_fit_to <目标变量> <文本> <宽度>
ui_text_fit_to() {
  _ui_text_fast_fit_to "$@"
}

# 左对齐并用 ASCII 空格补齐到指定显示宽度。
# 用法: padded=$(pad_display "$text" 20)
pad_display() {
  _ui_text_pad_display "$@"
}

# 重复单列字符，用于边框和条形图。
# 用法: line=$(repeat_char '─' 20)
repeat_char() {
  _ui_text_repeat_char "$@"
}

# 返回所有参数中的最大显示列数。
# 用法: width=$(max_display_width "${labels[@]}")
max_display_width() {
  _ui_text_max_display_width "$@"
}

# 返回 TSV 指定列的最大显示宽度。
# 用法: width=$(max_tsv_column_width 1 "${rows[@]}")
max_tsv_column_width() {
  _ui_text_max_tsv_column_width "$@"
}

# 生成指定长度的水平分隔线，并写入目标变量。
# 用法: ui_text_rule_to <目标变量> <数量>
ui_text_rule_to() {
  _ui_text_fast_rule_to "$@"
}

# 生成指定长度的水平分隔线并输出。
# 用法: ui_text_rule <数量>
ui_text_rule() {
  local result=""

  ui_text_rule_to result "${1:-0}"
  printf '%s' "$result"
}

# 批量渲染居中行和两列表格行，输出 NUL 分隔记录。
# 用法: ui_text_render_table <内宽> <居中行数> <行数> <名字列宽> <值列宽> <记录...>
ui_text_render_table() {
  _ui_text_render_table "$@"
}
