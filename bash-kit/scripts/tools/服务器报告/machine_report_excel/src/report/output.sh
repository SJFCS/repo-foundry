#
# 终端与 CSV 输出。
#
# 两种输出都从 REPORT_DATA_* 投影：
#   - build_tsv labels 取 REPORT_DATA_LABELS；
#   - build_tsv keys   取 REPORT_DATA_KEYS；
#   - 两种模式的数据单元格都取 REPORT_DATA_VALUES。
#
# 这就是“注册一次、两个出口自动绑定”的实现位置。

# 生成汇总 TSV。
#
# mode=labels：终端表头
# mode=keys：CSV 字段名
server_report_build_tsv() {
    local mode=$1 i=0 header_text='' value_text='' header
    while [ "$i" -lt "${#REPORT_DATA_KEYS[@]}" ]; do
        if [ "$mode" = keys ]; then
            header=${REPORT_DATA_KEYS[$i]}
        else
            header=${REPORT_DATA_LABELS[$i]}
        fi
        if [ "$i" -gt 0 ]; then
            header_text+=$'\t'
            value_text+=$'\t'
        fi
        header_text+=$header
        value_text+=${REPORT_DATA_VALUES[$i]}
        i=$((i + 1))
    done
    printf '%s\n%s\n' "$header_text" "$value_text"
}

# 根据已选字段计算终端右对齐列号。
server_report_right_columns() {
    local position=1 key out=''
    for key in "${REPORT_DATA_KEYS[@]}"; do
        case $key in
            CORES|LOAD1|LOAD5|LOAD15|\
            MEM_USED_GIB|MEM_AVAIL_GIB|MEM_TOTAL_GIB|MEM_PCT|DISK_COUNT|\
            GPU_MEM|GPU_UTIL)
                out="${out:+$out }$position"
                ;;
        esac
        position=$((position + 1))
    done
    printf '%s' "$out"
}

# 初始化 ANSI 颜色。
#
# CSV 模式始终不启用颜色，因此 ENV 等字段导出时是纯文本。
server_report_setup_colors() {
    if [ -t 1 ] && [ -z "$REPORT_NO_COLOR_SET" ] &&
        [ -z "$REPORT_CSV_DIR" ]; then
        C0=$'\033[0m'
        CB=$'\033[1m'
        CC=$'\033[36m'
        CG=$'\033[32m'
        CY=$'\033[33m'
        CR=$'\033[31m'
    else
        C0=''
        CB=''
        CC=''
        CG=''
        CY=''
        CR=''
    fi
    TABLE_TITLE_COLOR="$CC$CB"
}

# 读取指定字段的当前值。
#
# 已选字段直接复用采集结果；未选字段仍可从注册表取值，供 CSV 文件名
# 使用，因此 --csv-name-by IP 不受 --columns 是否包含 IP 影响。
server_report_field_value() {
    local key=$1 i=0 raw_value
    while [ "$i" -lt "${#REPORT_DATA_KEYS[@]}" ]; do
        if [ "${REPORT_DATA_KEYS[$i]}" = "$key" ]; then
            printf '%s' "${REPORT_DATA_VALUES[$i]}"
            return 0
        fi
        i=$((i + 1))
    done

    column_find "$key" || {
        printf '未知字段: %s\n' "$key" >&2
        return 1
    }
    if [ "${COLUMN_HAS_STATIC[$COLUMN_INDEX]}" -eq 1 ]; then
        printf '%s' "${COLUMN_STATIC_VALUES[$COLUMN_INDEX]}"
        return 0
    fi
    if ! raw_value=$("${COLUMN_HANDLERS[$COLUMN_INDEX]}"); then
        printf '取值失败: %s（字段 %s）\n' \
            "${COLUMN_HANDLERS[$COLUMN_INDEX]}" "$key" >&2
        return 1
    fi
    server_report_join_handler_output "$raw_value"
}

# 把字段值转换成安全的文件名片段。
server_report_csv_name_slug() {
    local name=$1
    name=${name%%$'\n'*}
    name=$(printf '%s' "$name" | LC_ALL=C tr -c 'A-Za-z0-9._-' '-')
    while [ "${name#-}" != "$name" ]; do
        name=${name#-}
    done
    while [ "${name%-}" != "$name" ]; do
        name=${name%-}
    done
    [ "${#name}" -le 80 ] || name=${name:0:80}
    printf '%s' "$name"
}

# 生成 CSV 文件名中的机器标识。
#
# 默认字段为 IP；IP 为空或 unknown 时回退 HOST，避免多台机器都写成
# unknown。字段值中的路径分隔符等字符会替换为 "-"。
server_report_csv_identity() {
    local key=${REPORT_CSV_NAME_BY:-IP}
    local name
    name=$(server_report_field_value "$key") || return 1
    if { [ -z "$name" ] || [ "$name" = unknown ]; } && [ "$key" = IP ]; then
        key=HOST
        name=$(server_report_field_value "$key") || return 1
    fi
    name=$(server_report_csv_name_slug "$name")
    [ -n "$name" ] || {
        printf '无法生成 CSV 文件名: 字段 %s 为空\n' "$key" >&2
        return 1
    }
    printf '%s' "$name"
}

# 导出 summary-<名称>.csv；有物理磁盘明细时再导出 disks-<名称>.csv。
server_report_export_csv() {
    local summary_tsv disks_tsv='' identity summary_csv disks_csv
    local export_disks=0
    local -a csv_opts=()
    summary_tsv=$(server_report_build_tsv keys) || return 1
    if [ "${#DISK_ROWS[@]}" -gt 0 ]; then
        disks_tsv=$(server_disks_tsv keys) || return 1
        export_disks=1
    fi
    identity=$(server_report_csv_identity) || return 1
    summary_csv="$REPORT_CSV_DIR/summary-$identity.csv"
    disks_csv="$REPORT_CSV_DIR/disks-$identity.csv"

    mkdir -p "$REPORT_CSV_DIR" || {
        printf '无法创建目录: %s\n' "$REPORT_CSV_DIR" >&2
        return 1
    }
    [ "$REPORT_CSV_BOM" -eq 1 ] && csv_opts+=(--bom)
    [ "$REPORT_CSV_CRLF" -eq 1 ] && csv_opts+=(--crlf)
    [ "$REPORT_CSV_APPEND" -eq 1 ] && csv_opts+=(--append)

    if [ "${#csv_opts[@]}" -gt 0 ]; then
        tk_export_csv "$summary_tsv" "$summary_csv" \
            "${csv_opts[@]}" || {
            printf '导出失败: %s\n' "$summary_csv" >&2
            return 1
        }
    else
        tk_export_csv "$summary_tsv" "$summary_csv" || {
            printf '导出失败: %s\n' "$summary_csv" >&2
            return 1
        }
    fi
    if [ "$export_disks" -eq 1 ]; then
        if [ "${#csv_opts[@]}" -gt 0 ]; then
            tk_export_csv "$disks_tsv" "$disks_csv" \
                "${csv_opts[@]}" || {
                printf '导出失败: %s\n' "$disks_csv" >&2
                return 1
            }
        else
            tk_export_csv "$disks_tsv" "$disks_csv" || {
                printf '导出失败: %s\n' "$disks_csv" >&2
                return 1
            }
        fi
    fi
    if [ "$REPORT_CSV_APPEND" -eq 1 ]; then
        printf '已追加: %s\n' "$summary_csv" >&2
        [ "$export_disks" -eq 0 ] ||
            printf '已追加: %s\n' "$disks_csv" >&2
    else
        printf '已导出: %s\n' "$summary_csv" >&2
        [ "$export_disks" -eq 0 ] ||
            printf '已导出: %s\n' "$disks_csv" >&2
    fi
}

# 渲染终端报告。
server_report_render_terminal() {
    local summary_tsv disks_tsv right_columns report term_cols
    case $REPORT_MAX_CELL in
        ''|*[!0-9]*|0) REPORT_MAX_CELL=56 ;;
    esac
    case $REPORT_MAX_WIDTH in
        ''|*[!0-9]*) REPORT_MAX_WIDTH=0 ;;
    esac
    case $REPORT_WIDTH_MODE in
        auto|split|shrink) ;;
        *)
            printf '未知的 --fit 模式: %s（可用 auto、split、shrink）\n' \
                "$REPORT_WIDTH_MODE" >&2
            return 2
            ;;
    esac

    TABLE_MAX_CELL=$REPORT_MAX_CELL
    TABLE_MAX_WIDTH=$REPORT_MAX_WIDTH
    TABLE_WIDTH_MODE=$REPORT_WIDTH_MODE
    TABLE_REPEAT_COLUMNS=1
    if [ -t 1 ] && [ "$TABLE_MAX_WIDTH" -eq 0 ]; then
        term_cols=$(tk_terminal_width)
        TABLE_MAX_WIDTH=$((term_cols - 1))
    fi

    summary_tsv=$(server_report_build_tsv labels) || return 1
    right_columns=$(server_report_right_columns)
    report=$(tk_render_table "$summary_tsv" 'SERVER REPORT' "$right_columns")
    if [ "$DISK_MODE" = lsblk ]; then
        disks_tsv=$(server_disks_tsv labels) || return 1
        report+=$'\n\n'
        report+=$(tk_render_table "$disks_tsv" 'PHYSICAL DISKS' '4')
    fi
    printf '%s\n' "$report"
}
