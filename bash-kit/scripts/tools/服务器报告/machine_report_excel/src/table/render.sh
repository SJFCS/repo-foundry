#
# 终端表格渲染。
#
# 表格宽度策略：
#   auto   宽度略紧时压缩长列，超出较多时自动拆成多张表；
#   split  超出终端宽度就拆表；
#   shrink 始终压缩，保持一张表。
#
# 最外层宽度由 TABLE_MAX_WIDTH 控制。服务器报告在真实终端中会调用
# tk_terminal_width，读取 /dev/tty、tput 或 COLUMNS。

# 连续压缩最宽列，直到总宽度不超过 max_width。
tk_limit_widths() {
    local max_width=$1 min_cell=${2:-4}
    local total=1 n=${#TK_TABLE_WIDTHS[@]} i widest widest_width
    local floor has_floors=0
    [ "$n" -gt 0 ] || return 0
    if [ "${#TK_TABLE_FLOORS[@]}" -eq "$n" ]; then
        has_floors=1
    fi
    i=0
    while [ "$i" -lt "$n" ]; do
        total=$((total + TK_TABLE_WIDTHS[i] + 3))
        i=$((i + 1))
    done
    while [ "$total" -gt "$max_width" ]; do
        widest=-1
        widest_width=0
        i=0
        while [ "$i" -lt "$n" ]; do
            floor=$min_cell
            [ "$has_floors" -eq 1 ] && floor=${TK_TABLE_FLOORS[$i]}
            if [ "${TK_TABLE_WIDTHS[$i]}" -gt "$floor" ] &&
                [ "${TK_TABLE_WIDTHS[$i]}" -gt "$widest_width" ]; then
                widest=$i
                widest_width=${TK_TABLE_WIDTHS[$i]}
            fi
            i=$((i + 1))
        done
        [ "$widest" -ge 0 ] || break
        TK_TABLE_WIDTHS[widest]=$((TK_TABLE_WIDTHS[widest] - 1))
        total=$((total - 1))
    done
    while [ "$total" -gt "$max_width" ]; do
        widest=-1
        widest_width=$min_cell
        i=0
        while [ "$i" -lt "$n" ]; do
            if [ "${TK_TABLE_WIDTHS[$i]}" -gt "$widest_width" ]; then
                widest=$i
                widest_width=${TK_TABLE_WIDTHS[$i]}
            fi
            i=$((i + 1))
        done
        [ "$widest" -ge 0 ] || break
        TK_TABLE_WIDTHS[widest]=$((TK_TABLE_WIDTHS[widest] - 1))
        total=$((total - 1))
    done
}

# 读取当前终端宽度。
#
# 优先从 /dev/tty 读取，避免标准输出被重定向时拿到错误宽度；失败后依次
# 尝试 tput 和 COLUMNS，最后回退到 120。
tk_terminal_width() {
    local cols='' rows=''
    if [ -r /dev/tty ]; then
        IFS=' ' read -r rows cols <<<"$(stty size </dev/tty 2>/dev/null || true)"
    fi
    case $cols in
        ''|*[!0-9]*|0) cols='' ;;
    esac
    if [ -z "$cols" ]; then
        if command -v tput >/dev/null 2>&1; then
            cols=$(tput cols 2>/dev/null || true)
        fi
        case $cols in
            ''|*[!0-9]*|0) cols='' ;;
        esac
    fi
    if [ -z "$cols" ]; then
        cols=${COLUMNS:-}
        case $cols in
            ''|*[!0-9]*|0) cols='' ;;
        esac
    fi
    printf '%s' "${cols:-120}"
}

# 计算一段多行文本的最大显示宽度。
tk_table_width() {
    local max=0 line w
    while IFS= read -r line; do
        w=$(tk_dwidth "$line")
        [ "$w" -gt "$max" ] && max=$w
    done <<<"$1"
    printf '%s' "$max"
}

# 输出表格边框。
tk_table_border() {
    local left=$1 middle=$2 right=$3 out i last
    out=$left
    last=$((${#TK_TABLE_WIDTHS[@]} - 1))
    for i in "${!TK_TABLE_WIDTHS[@]}"; do
        out+=$(tk_repeat ─ $((${TK_TABLE_WIDTHS[$i]} + 2)))
        [ "$i" -lt "$last" ] && out+=$middle
    done
    out+=$right
    printf '%s\n' "$out"
}

# 判断某一列是否右对齐。列号从 1 开始。
tk_table_is_right() {
    case " $TK_TABLE_RIGHT " in
        *" $1 "*) return 0 ;;
    esac
    return 1
}

# 输出一行表格。
tk_table_row() {
    local out='│' i cell
    for i in "${!TK_TABLE_WIDTHS[@]}"; do
        cell=$(tk_fit "${1:-}" "${TK_TABLE_WIDTHS[$i]}")
        shift
        if tk_table_is_right "$((i + 1))"; then
            out+=" $(tk_rpad "$cell" "${TK_TABLE_WIDTHS[$i]}") │"
        else
            out+=" $(tk_pad "$cell" "${TK_TABLE_WIDTHS[$i]}") │"
        fi
    done
    printf '%s\n' "$out"
}

# tk_render_table TSV TITLE [右对齐列号，空格分隔]
#
# 输入必须满足：
#   - 第一行是 TAB 分隔的表头；
#   - 后续每行是一条数据；
#   - 单元格内没有真实换行。
tk_render_table() {
    local tsv=$1 title=${2:-} right_cols=${3:-}
    local header_line body line row i w max_cell max_width min_cell
    local width_mode repeat_cols split_needed total groups_count
    local group group_width group_title group_tsv local_right
    local start next_start last col group_total
    local -a headers=() rows=()
    local -a TK_TABLE_WIDTHS=()
    local -a TK_TABLE_FLOORS=()
    local -a groups=() group_columns=() group_cells=()
    local TK_TABLE_RIGHT=$right_cols

    max_cell=${TABLE_MAX_CELL:-56}
    case $max_cell in
        ''|*[!0-9]*|0) max_cell=56 ;;
    esac
    max_width=${TABLE_MAX_WIDTH:-0}
    case $max_width in
        ''|*[!0-9]*) max_width=0 ;;
    esac
    min_cell=${TABLE_MIN_CELL:-6}
    case $min_cell in
        ''|*[!0-9]*|0) min_cell=6 ;;
    esac
    width_mode=${TABLE_WIDTH_MODE:-auto}
    case $width_mode in
        auto|split|shrink) ;;
        *) width_mode=auto ;;
    esac
    repeat_cols=${TABLE_REPEAT_COLUMNS:-0}
    case $repeat_cols in
        ''|*[!0-9]*) repeat_cols=0 ;;
    esac

    header_line=$(printf '%s\n' "$tsv" | head -n 1)
    tk_split_tsv "$header_line"
    headers=("${TK_TSV_CELLS[@]}")
    body=$(printf '%s\n' "$tsv" | tail -n +2)
    if [ -n "$body" ]; then
        while IFS= read -r line; do
            [ -n "$line" ] && rows+=("$line")
        done <<<"$body"
    fi

    for i in "${!headers[@]}"; do
        TK_TABLE_WIDTHS[i]=$(tk_dwidth "${headers[$i]}")
        TK_TABLE_FLOORS[i]=${TK_TABLE_WIDTHS[$i]}
    done
    for row in "${rows[@]}"; do
        tk_split_tsv "$row"
        for i in "${!headers[@]}"; do
            w=$(tk_dwidth "${TK_TSV_CELLS[$i]:-}")
            [ "$w" -gt "${TK_TABLE_WIDTHS[$i]}" ] &&
                TK_TABLE_WIDTHS[i]=$w
        done
    done
    for i in "${!TK_TABLE_WIDTHS[@]}"; do
        [ "${TK_TABLE_WIDTHS[$i]}" -gt "$max_cell" ] &&
            TK_TABLE_WIDTHS[i]=$max_cell
    done

    if [ "$max_width" -gt 0 ] && [ "${#TK_TABLE_WIDTHS[@]}" -gt 1 ]; then
        total=1
        for i in "${!TK_TABLE_WIDTHS[@]}"; do
            total=$((total + TK_TABLE_WIDTHS[i] + 3))
        done
        split_needed=0
        if [ "$total" -gt "$max_width" ]; then
            case $width_mode in
                split) split_needed=1 ;;
                shrink) split_needed=0 ;;
                *)
                    if [ "${#TK_TABLE_WIDTHS[@]}" -ge 4 ] &&
                        [ $((total * 100)) -gt $((max_width * 112)) ]; then
                        split_needed=1
                    fi
                    ;;
            esac
        fi
        if [ "$split_needed" -eq 1 ]; then
            [ "$repeat_cols" -lt "${#TK_TABLE_WIDTHS[@]}" ] ||
                repeat_cols=0
            start=0
            while [ "$start" -lt "${#TK_TABLE_WIDTHS[@]}" ]; do
                group_columns=()
                group_width=1
                if [ "$start" -gt 0 ]; then
                    i=0
                    while [ "$i" -lt "$repeat_cols" ] && [ "$i" -lt "$start" ]; do
                        group_columns+=("$i")
                        group_width=$((group_width + TK_TABLE_WIDTHS[i] + 3))
                        i=$((i + 1))
                    done
                fi
                i=$start
                last=$start
                while [ "$i" -lt "${#TK_TABLE_WIDTHS[@]}" ]; do
                    if [ "$i" -gt "$start" ] &&
                        [ "${#group_columns[@]}" -gt 0 ] &&
                        [ $((group_width + TK_TABLE_WIDTHS[i] + 3)) -gt "$max_width" ]; then
                        break
                    fi
                    group_columns+=("$i")
                    group_width=$((group_width + TK_TABLE_WIDTHS[i] + 3))
                    last=$i
                    i=$((i + 1))
                done
                [ "${#group_columns[@]}" -gt 0 ] || {
                    group_columns+=("$start")
                    last=$start
                }
                group=''
                for col in "${group_columns[@]}"; do
                    group="${group:+$group }$col"
                done
                groups+=("$group")
                next_start=$((last + 1))
                if [ "$next_start" -le "$start" ]; then
                    next_start=$((start + 1))
                fi
                start=$next_start
            done
            groups_count=${#groups[@]}
            if [ "$groups_count" -gt 1 ]; then
                i=0
                while [ "$i" -lt "$groups_count" ]; do
                    group=${groups[$i]}
                    group_columns=()
                    group_cells=()
                    for col in $group; do
                        group_columns+=("$col")
                        group_cells+=("${headers[$col]:-}")
                    done
                    group_tsv=$(tk_join_tsv "${group_cells[@]}")
                    for row in "${rows[@]}"; do
                        tk_split_tsv "$row"
                        group_cells=()
                        for col in "${group_columns[@]}"; do
                            group_cells+=("${TK_TSV_CELLS[$col]:-}")
                        done
                        group_tsv+=$'\n'$(tk_join_tsv "${group_cells[@]}")
                    done
                    local_right=''
                    group_total=1
                    for col in "${group_columns[@]}"; do
                        case " $right_cols " in
                            *" $((col + 1)) "*)
                                local_right="${local_right:+$local_right }$group_total"
                                ;;
                        esac
                        group_total=$((group_total + 1))
                    done
                    group_title=$title
                    if [ -n "$group_title" ]; then
                        group_title="$title $((i + 1))/$groups_count"
                    fi
                    [ "$i" -eq 0 ] || printf '\n'
                    TABLE_MAX_WIDTH=$max_width TABLE_WIDTH_MODE=shrink \
                        TABLE_REPEAT_COLUMNS=0 \
                        tk_render_table "$group_tsv" "$group_title" "$local_right"
                    i=$((i + 1))
                done
                return 0
            fi
        fi
    fi
    if [ "$max_width" -gt 0 ]; then
        tk_limit_widths "$max_width" "$min_cell"
    fi

    if [ -n "$title" ]; then
        printf '%s%s%s\n' "${TABLE_TITLE_COLOR:-}" "$title" \
            "${TABLE_TITLE_COLOR:+${C0:-$'\033[0m'}}"
    fi
    tk_table_border ╭ ┬ ╮
    tk_table_row "${headers[@]}"
    tk_table_border ├ ┼ ┤
    for row in "${rows[@]}"; do
        tk_split_tsv "$row"
        tk_table_row "${TK_TSV_CELLS[@]}"
    done
    tk_table_border ╰ ┴ ┘
}
