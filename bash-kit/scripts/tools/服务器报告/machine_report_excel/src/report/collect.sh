#
# 统一取值。
#
# 同一个已选字段在这里只取一次，结果同时绑定到三组数组：
#   REPORT_DATA_KEYS     CSV 表头
#   REPORT_DATA_LABELS   终端表头
#   REPORT_DATA_VALUES   实际单元格内容
#
# 后续终端和 CSV 都只从这三组数组投影，因此注册列、列顺序和值不会分叉。

REPORT_DATA_KEYS=()
REPORT_DATA_LABELS=()
REPORT_DATA_VALUES=()
CELL_MULTI_SEPARATOR=${CELL_MULTI_SEPARATOR-'; '}

# 把 handler 的多行输出合并成一个单元格。
#
# 处理规则：
#   - 去掉 CR；
#   - TAB 替换为空格，避免破坏 TSV；
#   - 去掉每行两端空白；
#   - 跳过空行；
#   - 多行用 CELL_MULTI_SEPARATOR 连接。
server_report_join_handler_output() {
    local text=$1 line joined=''
    while IFS= read -r line; do
        line=${line%$'\r'}
        line=${line//$'\t'/ }
        line=$(tk_trim "$line")
        [ -n "$line" ] || continue
        joined="${joined:+$joined$CELL_MULTI_SEPARATOR}$line"
    done <<<"$text"
    printf '%s' "$joined"
}

# 按 SELECTED_KEYS 顺序采集，生成一份同时供表格和 CSV 使用的数据。
server_report_collect_selected() {
    local key header handler raw_value value
    local i=0
    REPORT_DATA_KEYS=()
    REPORT_DATA_LABELS=()
    REPORT_DATA_VALUES=()

    while [ "$i" -lt "${#SELECTED_KEYS[@]}" ]; do
        key=${SELECTED_KEYS[$i]}
        column_find "$key" || {
            printf '未知字段: %s\n' "$key" >&2
            return 1
        }
        header=${COLUMN_HEADERS[$COLUMN_INDEX]}
        handler=${COLUMN_HANDLERS[$COLUMN_INDEX]}

        if [ "${COLUMN_HAS_STATIC[$COLUMN_INDEX]}" -eq 1 ]; then
            raw_value=${COLUMN_STATIC_VALUES[$COLUMN_INDEX]}
        elif ! raw_value=$("$handler"); then
            printf '取值失败: %s（字段 %s）\n' "$handler" "$key" >&2
            return 1
        fi

        value=$(server_report_join_handler_output "$raw_value")
        REPORT_DATA_KEYS+=("$key")
        REPORT_DATA_LABELS+=("$header")
        REPORT_DATA_VALUES+=("$value")
        i=$((i + 1))
    done
}
