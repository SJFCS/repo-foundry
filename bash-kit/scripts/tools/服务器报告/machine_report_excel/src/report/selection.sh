#
# 列选择与临时字段。
#
# 关键约束：
#   1. 不传 --columns 时使用全部已注册列；
#   2. 终端和 CSV 共用同一个 SELECTED_KEYS；
#   3. --value 新增字段后，也进入同一个注册表和列选择；
#   4. 不维护 CSV 专用的白名单或黑名单。

SELECTED_KEYS=()

# 应用 --value KEY=值。
#
# 已有字段：覆盖 handler 输出。
# 新字段：新增一个固定值列，并自动纳入终端和 CSV。
server_report_apply_value_specs() {
    local spec key value i=0
    while [ "$i" -lt "${#REPORT_VALUE_SPECS[@]}" ]; do
        spec=${REPORT_VALUE_SPECS[$i]}
        case $spec in
            *=*) ;;
            *)
                printf -- '--value 需要 KEY=值: %s\n' "$spec" >&2
                return 1
                ;;
        esac
        key=$(tk_trim "${spec%%=*}")
        value=${spec#*=}
        [ -n "$key" ] || {
            printf -- '--value 缺少字段名: %s\n' "$spec" >&2
            return 1
        }
        if ! column_find "$key"; then
            add_column "$key" "$key" handler_static
        fi
        COLUMN_STATIC_VALUES[COLUMN_INDEX]=$value
        COLUMN_HAS_STATIC[COLUMN_INDEX]=1
        i=$((i + 1))
    done
}

# 应用 --label KEY=标题。只改变终端标题，不改变 CSV 字段名。
server_report_apply_label_specs() {
    local spec key value i=0
    while [ "$i" -lt "${#REPORT_LABEL_SPECS[@]}" ]; do
        spec=${REPORT_LABEL_SPECS[$i]}
        case $spec in
            *=*) ;;
            *)
                printf -- '--label 需要 KEY=标题: %s\n' "$spec" >&2
                return 1
                ;;
        esac
        key=$(tk_trim "${spec%%=*}")
        value=${spec#*=}
        [ -n "$key" ] || {
            printf -- '--label 缺少字段名: %s\n' "$spec" >&2
            return 1
        }
        if ! column_find "$key"; then
            printf '没有这个字段: %s\n' "$key" >&2
            return 1
        fi
        COLUMN_HEADERS[COLUMN_INDEX]=${value:-$key}
        i=$((i + 1))
    done
}

# 检查并追加一个字段到 SELECTED_KEYS。
server_report_select_append() {
    local key=$1 i=0
    while [ "$i" -lt "${#SELECTED_KEYS[@]}" ]; do
        if [ "${SELECTED_KEYS[$i]}" = "$key" ]; then
            printf '--columns 中字段重复: %s\n' "$key" >&2
            return 1
        fi
        i=$((i + 1))
    done
    SELECTED_KEYS+=("$key")
}

# 解析 --columns KEY1,KEY2，保持用户给定顺序。
server_report_parse_columns() {
    local rest=$1 key
    SELECTED_KEYS=()
    while :; do
        key=${rest%%,*}
        key=$(tk_trim "$key")
        if [ -z "$key" ] || ! column_find "$key"; then
            printf '未知字段: %s\n' "$key" >&2
            return 1
        fi
        server_report_select_append "$key" || return 1
        case $rest in
            *,*) rest=${rest#*,} ;;
            *) break ;;
        esac
    done
}

# 终端和 CSV 共用这一套选择结果。
server_report_resolve_selection() {
    if [ -n "$REPORT_COLUMNS_SPEC" ]; then
        server_report_parse_columns "$REPORT_COLUMNS_SPEC" || return 1
    else
        SELECTED_KEYS=("${COLUMN_KEYS[@]}")
    fi
}

# 打印注册表：字段名、终端表头、handler 函数。
server_report_list_columns() {
    local i=0
    while [ "$i" -lt "${#COLUMN_KEYS[@]}" ]; do
        printf '%s\t%s\t%s\n' \
            "${COLUMN_KEYS[$i]}" "${COLUMN_HEADERS[$i]}" \
            "${COLUMN_HANDLERS[$i]}"
        i=$((i + 1))
    done
}
