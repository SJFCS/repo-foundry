#!/usr/bin/env bash
# shellcheck shell=bash
# shellcheck disable=SC2034
#
# 服务器报告：列注册、统一采集、终端表格与 CSV 导出。
#
# 本文件由 build.sh 生成，不要直接编辑。
# 请修改 src/ 下对应模块后重新运行 ./build.sh。

set -u


# ============================================================
# 模块: src/table/text.sh
# ============================================================

#
# 终端文本测量与 TSV 基础工具。
#
# 这里不涉及服务器指标，也不读取任何配置，只负责：
#   - 计算 UTF-8 文本在终端中的显示宽度；
#   - 裁剪、补空格、生成进度条式的重复字符；
#   - 拼接和拆分 TSV 行；
#   - 去掉字段值两端的空白。
#
# 中文、日文、韩文和全角符号按两列宽计算，ANSI 颜色控制符不占宽度。

# 输出 count 个字符 ch。
tk_repeat() {
    local ch=$1 count=$2 out
    [ "$count" -gt 0 ] || return 0
    printf -v out '%*s' "$count" ''
    printf '%s' "${out// /$ch}"
}

# 判断 Unicode 码点是否为东亚宽字符。
tk_is_wide() {
    local cp=$1
    [ "$cp" -ge 4352 ] && [ "$cp" -le 4447 ] && return 0
    [ "$cp" -ge 11904 ] && [ "$cp" -le 42191 ] && return 0
    [ "$cp" -ge 44032 ] && [ "$cp" -le 55203 ] && return 0
    [ "$cp" -ge 63744 ] && [ "$cp" -le 64255 ] && return 0
    [ "$cp" -ge 65072 ] && [ "$cp" -le 65103 ] && return 0
    [ "$cp" -ge 65280 ] && [ "$cp" -le 65376 ] && return 0
    [ "$cp" -ge 65504 ] && [ "$cp" -le 65510 ] && return 0
    return 1
}

# 计算文本的终端显示宽度。
#
# 支持 UTF-8 和常见的 CSI ANSI 颜色序列。例如：
#   tk_dwidth $'\033[31m主机\033[0m'
# 返回 4，而不是转义序列的字节数。
tk_dwidth() {
    local s=$1 i=0 n w=0 b0 b1 b2 cp j k
    local LC_ALL=C
    n=${#s}
    while [ "$i" -lt "$n" ]; do
        printf -v b0 '%d' "'${s:i:1}"
        b0=$((b0 & 255))
        if [ "$b0" -eq 27 ]; then
            i=$((i + 1))
            if [ "$i" -lt "$n" ]; then
                printf -v b1 '%d' "'${s:i:1}"
                b1=$((b1 & 255))
                [ "$b1" -eq 91 ] && i=$((i + 1))
            fi
            while [ "$i" -lt "$n" ]; do
                printf -v b1 '%d' "'${s:i:1}"
                b1=$((b1 & 255))
                i=$((i + 1))
                [ "$b1" -ge 64 ] && [ "$b1" -le 126 ] && break
            done
            continue
        elif [ "$b0" -lt 128 ]; then
            w=$((w + 1))
            i=$((i + 1))
        elif [ "$b0" -lt 224 ]; then
            w=$((w + 1))
            i=$((i + 2))
        elif [ "$b0" -lt 240 ]; then
            j=$((i + 1))
            k=$((i + 2))
            printf -v b1 '%d' "'${s:j:1}"
            printf -v b2 '%d' "'${s:k:1}"
            b1=$((b1 & 255))
            b2=$((b2 & 255))
            cp=$((((b0 & 15) << 12) | ((b1 & 63) << 6) | (b2 & 63)))
            if tk_is_wide "$cp"; then
                w=$((w + 2))
            else
                w=$((w + 1))
            fi
            i=$((i + 3))
        else
            w=$((w + 2))
            i=$((i + 4))
        fi
    done
    printf '%s' "$w"
}

# 左对齐输出文本，并在右侧补齐到 width 列。
tk_pad() {
    local text=$1 width=$2 w
    w=$(tk_dwidth "$text")
    printf '%s' "$text"
    if [ "$w" -lt "$width" ]; then
        printf '%*s' "$((width - w))" ''
    fi
}

# 右对齐输出文本，并在左侧补齐到 width 列。
tk_rpad() {
    local text=$1 width=$2 w
    w=$(tk_dwidth "$text")
    if [ "$w" -lt "$width" ]; then
        printf '%*s' "$((width - w))" ''
    fi
    printf '%s' "$text"
}

# 把文本裁剪到 max 列；被截断时以 ".." 结尾。
tk_fit() {
    local text=$1 max=$2 w out ch cw i n
    [ "$max" -ge 2 ] || max=2
    w=$(tk_dwidth "$text")
    if [ "$w" -le "$max" ]; then
        printf '%s' "$text"
        return
    fi
    out=''
    w=0
    i=0
    n=${#text}
    while [ "$i" -lt "$n" ]; do
        ch=${text:i:1}
        cw=$(tk_dwidth "$ch")
        if [ $((w + cw)) -gt $((max - 2)) ]; then
            break
        fi
        out+=$ch
        w=$((w + cw))
        i=$((i + 1))
    done
    printf '%s..' "$out"
}

# 用 TAB 拼接多个单元格。
tk_join_tsv() {
    local out='' cell first=1
    for cell in "$@"; do
        if [ "$first" -eq 1 ]; then
            first=0
        else
            out+=$'\t'
        fi
        out+=$cell
    done
    printf '%s' "$out"
}

# 按 TAB 拆分一行，结果写入 TK_TSV_CELLS。
tk_split_tsv() {
    TK_TSV_CELLS=()
    local rest=$1 cell
    while :; do
        cell=${rest%%$'\t'*}
        TK_TSV_CELLS+=("$cell")
        [ "$rest" = "$cell" ] && break
        rest=${rest#*$'\t'}
    done
}

# 去掉字符串两端的空格和 TAB。
tk_trim() {
    local value=$1
    value=${value#"${value%%[![:space:]]*}"}
    value=${value%"${value##*[![:space:]]}"}
    printf '%s' "$value"
}

# ============================================================
# 模块: src/table/render.sh
# ============================================================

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

# ============================================================
# 模块: src/table/csv.sh
# ============================================================

#
# TSV 到 CSV 的转换与安全写入。
#
# CSV 表头使用字段名，而不是终端中文标题，便于多台机器合并。写入采用
# 临时文件后原子替换；追加模式会先比较表头，避免不同列结构混在一起。

# 按 RFC 4180 规则转义一个 CSV 单元格。
tk_csv_escape() {
    local value=$1
    case $value in
        *','*|*'"'*|*$'\n'*|*$'\r'*|' '*|*' ')
            value=${value//\"/\"\"}
            printf '"%s"' "$value"
            ;;
        *)
            printf '%s' "$value"
            ;;
    esac
}

# 从标准输入读取 TSV，输出 CSV。参数为换行符，默认 LF。
tk_tsv_to_csv() {
    local eol=${1:-$'\n'} line rest cell out
    while IFS= read -r line || [ -n "$line" ]; do
        out=''
        rest=$line
        while :; do
            cell=${rest%%$'\t'*}
            out+=$(tk_csv_escape "$cell")
            [ "$rest" = "$cell" ] && break
            rest=${rest#*$'\t'}
            out+=,
        done
        printf '%s%s' "$out" "$eol"
    done
}

# 去掉 CSV 表头可能存在的 UTF-8 BOM 和 CR。
tk_csv_header() {
    local header=${1%%$'\n'*}
    header=${header#$'\357\273\277'}
    printf '%s' "${header%$'\r'}"
}

# tk_export_csv TSV OUT [--bom] [--crlf] [--append]
#
# --append 要求已有文件表头完全一致，只追加数据行，方便多台机器汇总。
tk_export_csv() {
    local tsv=$1 out=$2
    local bom=0 append=0 eol=$'\n' eol_set=0
    local input_header existing_header body dir tmp last raw_header
    shift 2
    while [ $# -gt 0 ]; do
        case $1 in
            --bom) bom=1 ;;
            --crlf) eol=$'\r\n'; eol_set=1 ;;
            --append) append=1 ;;
            *) return 2 ;;
        esac
        shift
    done

    input_header=$(printf '%s\n' "${tsv%%$'\n'*}" | tk_tsv_to_csv '')
    body=$tsv
    if [ "$out" = '-' ]; then
        [ "$bom" -eq 1 ] && printf '\357\273\277'
        printf '%s\n' "$tsv" | tk_tsv_to_csv "$eol"
        return 0
    fi

    if [ "$append" -eq 1 ] && [ -s "$out" ]; then
        IFS= read -r existing_header <"$out" || true
        if [ "$(tk_csv_header "$existing_header")" != "$input_header" ]; then
            printf 'CSV 表头不一致，拒绝追加: %s\n' "$out" >&2
            return 1
        fi
        if [ "$eol_set" -eq 0 ]; then
            raw_header=$(head -n 1 "$out")
            case $raw_header in
                *$'\r') eol=$'\r\n' ;;
            esac
        fi
        body=$(printf '%s\n' "$tsv" | tail -n +2)
    fi

    dir=$(dirname "$out")
    mkdir -p "$dir" || return 1
    tmp=$out.tmp.$$
    : >"$tmp" || return 1

    if [ "$append" -eq 1 ] && [ -s "$out" ]; then
        cat "$out" >>"$tmp" || {
            rm -f "$tmp"
            return 1
        }
        last=$(tail -c 1 "$out" 2>/dev/null || true)
        [ -z "$last" ] || printf '\n' >>"$tmp"
    elif [ "$bom" -eq 1 ]; then
        printf '\357\273\277' >>"$tmp"
    fi

    if [ -n "$body" ]; then
        printf '%s\n' "$body" | tk_tsv_to_csv "$eol" >>"$tmp" || {
            rm -f "$tmp"
            return 1
        }
    fi
    mv "$tmp" "$out"
}

# ============================================================
# 模块: src/handlers/collect.sh
# ============================================================

# shellcheck disable=SC2034 # 这里准备的是业务 handler 要读取的全局变量。
#
# Linux 服务器数据采集。
#
# server_handlers_init 只执行一次，把系统信息收集到全局变量，后续每个
# handler_* 函数只负责格式化并输出一列。这样即使同一份数据被多个字段
# 使用，也不会重复调用昂贵的系统命令。
#
# 初始化后可供 handler 使用的变量：
#   HOST IP OS_NAME KERNEL UPTIME_TEXT DATE_TEXT
#   MACHINE_UUID VIRTUALIZATION MACHINE_VENDOR SERVER_MODEL
#   CPU_MODEL CORES_DISPLAY LOAD1 LOAD5 LOAD15
#   MEM_USED_GIB MEM_AVAIL_GIB MEM_TOTAL_GIB MEM_PCT
#   DISK_COUNT DISK_ROWS
#   GPU_NAMES GPU_MEM GPU_UTIL
#   ENV_LABEL ENV_CELL

# 把字节数格式化成易读单位。
server_human_bytes() {
    awk -v b="${1:-0}" 'BEGIN {
        if (b >= 1099511627776) {
            printf "%.1fT", b / 1099511627776
        } else if (b >= 1073741824) {
            printf "%.1fG", b / 1073741824
        } else if (b >= 1048576) {
            v = b / 1048576
            if (v < 10) printf "%.1fM", v
            else printf "%.0fM", v
        } else {
            if (b >= 1024) printf "%dK", b / 1024
            else printf "%dB", b
        }
    }'
}

# 把秒数格式化成 d/h/m。
server_format_uptime() {
    local seconds=$1 days hours minutes
    if [ "$seconds" -le 0 ]; then
        printf 'unknown'
        return
    fi
    days=$((seconds / 86400))
    hours=$(((seconds % 86400) / 3600))
    minutes=$(((seconds % 3600) / 60))
    if [ "$days" -gt 0 ]; then
        printf '%dd %dh %dm' "$days" "$hours" "$minutes"
    elif [ "$hours" -gt 0 ]; then
        printf '%dh %dm' "$hours" "$minutes"
    else
        printf '%dm' "$minutes"
    fi
}

# 读取 Linux 系统已运行秒数。
server_uptime_seconds() {
    if [ -r /proc/uptime ]; then
        awk '{ printf "%d", $1 }' /proc/uptime
        return
    fi
    printf '0'
}

# 取本机首选 IPv4 地址。优先使用默认路由所在接口，避免把回环地址
# 写入报告；拿不到地址时返回空字符串。
server_primary_ip() {
    local addr
    if command -v ip >/dev/null 2>&1; then
        addr=$(ip -4 route get 1.1.1.1 2>/dev/null | awk '
            {
                for (i = 1; i < NF; i++)
                    if ($i == "src") {
                        print $(i + 1)
                        exit
                    }
            }
        ')
        if [ -z "$addr" ]; then
            addr=$(ip -o -4 addr show scope global 2>/dev/null | awk '
                {
                    split($4, parts, "/")
                    if (parts[1] != "127.0.0.1") {
                        print parts[1]
                        exit
                    }
                }
            ')
        fi
    elif command -v hostname >/dev/null 2>&1; then
        addr=$(hostname -I 2>/dev/null | awk '
            {
                for (i = 1; i <= NF; i++)
                    if ($i !~ /^127\./) {
                        print $i
                        exit
                    }
            }
        ')
    fi
    if [ -z "$addr" ] && command -v ifconfig >/dev/null 2>&1; then
        addr=$(ifconfig 2>/dev/null | awk '
            $1 == "inet" && $2 != "127.0.0.1" {
                print $2
                exit
            }
        ')
    fi
    printf '%s' "$addr"
}

# 采集全部基础信息。
#
# 注意：
#   - 多 CPU、多 GPU 等的“数组结果”由 handler 输出多行表示；
#   - 多行最终由 server_report_join_handler_output 合并到一个单元格；
#   - 这里不要把多个值手工拼成 TSV，避免列结构耦合。
server_handlers_init() {
    local line name size rota type model media size_h mounts
    local mdisk mpoint
    local cpu_model gpu_name gpu_used gpu_total gpu_util gpu_mem

    OS_KIND=$(uname -s)
    if [ "$OS_KIND" != Linux ]; then
        printf '仅支持 Linux，当前系统: %s\n' "$OS_KIND" >&2
        return 1
    fi
    ARCH=$(uname -m)
    HOST=$(hostname -f 2>/dev/null)
    [ -n "$HOST" ] || HOST=$(hostname 2>/dev/null || uname -n)
    IP=$(server_primary_ip)
    KERNEL="$OS_KIND $(uname -r)"

    MACHINE_UUID=$(sed -n '1p' /sys/class/dmi/id/product_uuid 2>/dev/null)
    [ -n "$MACHINE_UUID" ] ||
        MACHINE_UUID=$(sed -n '1p' /etc/machine-id 2>/dev/null)
    MACHINE_VENDOR=$(sed -n '1p' /sys/class/dmi/id/sys_vendor 2>/dev/null)
    [ -n "$MACHINE_VENDOR" ] ||
        MACHINE_VENDOR=$(sed -n '1p' /sys/class/dmi/id/board_vendor 2>/dev/null)
    SERVER_MODEL=$(sed -n '1p' /sys/class/dmi/id/product_name 2>/dev/null)
    [ -n "$SERVER_MODEL" ] ||
        SERVER_MODEL=$(sed -n '1p' /sys/class/dmi/id/board_name 2>/dev/null)

    VIRTUALIZATION=''
    if command -v systemd-detect-virt >/dev/null 2>&1; then
        VIRTUALIZATION=$(systemd-detect-virt 2>/dev/null || true)
    fi
    case ${VIRTUALIZATION:-} in
        '')
            if grep -qa 'hypervisor' /proc/cpuinfo 2>/dev/null; then
                VIRTUALIZATION=unknown
            else
                VIRTUALIZATION=physical
            fi
            ;;
        none)
            VIRTUALIZATION=physical
            ;;
    esac

    if [ -r /etc/os-release ]; then
        OS_NAME=$(sed -n 's/^PRETTY_NAME=//p' /etc/os-release |
            tr -d '"' | head -n 1)
        [ -n "$OS_NAME" ] || OS_NAME="Linux ($ARCH)"
    else
        OS_NAME="Linux ($ARCH)"
    fi

    CPU_MODEL=$(awk -F: '/^[[:space:]]*model name/ {
        gsub(/^[ \t]+/, "", $2)
        print $2
        exit
    }' /proc/cpuinfo 2>/dev/null)
    [ -n "$CPU_MODEL" ] || CPU_MODEL=$(lscpu 2>/dev/null |
        awk -F: '/Model name/ {
            gsub(/^[ \t]+/, "", $2)
            print $2
            exit
        }')
    [ -n "$CPU_MODEL" ] || CPU_MODEL=unknown
    CPU_CORES=$(getconf _NPROCESSORS_ONLN 2>/dev/null)
    [ -n "$CPU_CORES" ] || CPU_CORES=$(nproc 2>/dev/null)
    [ -n "$CPU_CORES" ] || CPU_CORES=1
    CORES_DISPLAY=$CPU_CORES
    LOAD=$(awk '{ print $1, $2, $3 }' /proc/loadavg 2>/dev/null)

    CPU_MODELS=()
    while IFS= read -r cpu_model; do
        [ -n "$cpu_model" ] && CPU_MODELS+=("$cpu_model")
    done < <(awk -F: '/^[[:space:]]*model name/ {
        gsub(/^[ \t]+/, "", $2)
        print $2
    }' /proc/cpuinfo 2>/dev/null | sort -u)
    [ "${#CPU_MODELS[@]}" -gt 0 ] || CPU_MODELS=("$CPU_MODEL")

    GPU_NAMES=()
    GPU_MEM=()
    GPU_UTIL=()
    if command -v nvidia-smi >/dev/null 2>&1; then
        while IFS=, read -r gpu_name gpu_used gpu_total gpu_util; do
            gpu_name=$(tk_trim "$gpu_name")
            gpu_used=$(tk_trim "$gpu_used")
            gpu_total=$(tk_trim "$gpu_total")
            gpu_util=$(tk_trim "$gpu_util")
            [ -n "$gpu_name" ] || continue
            gpu_mem=$(awk -v u="$gpu_used" -v t="$gpu_total" 'BEGIN {
                if (u !~ /^[0-9.]+$/ || t !~ /^[0-9.]+$/) {
                    print "-"
                    exit
                }
                printf "%.1f/%.1f GiB", u / 1024, t / 1024
            }')
            case $gpu_util in
                ''|*[!0-9]*) gpu_util='-' ;;
            esac
            GPU_NAMES+=("$gpu_name")
            GPU_MEM+=("$gpu_mem")
            GPU_UTIL+=("$gpu_util")
        done < <(nvidia-smi \
            --query-gpu=name,memory.used,memory.total,utilization.gpu \
            --format=csv,noheader,nounits 2>/dev/null)
    elif command -v lspci >/dev/null 2>&1; then
        while IFS= read -r gpu_name; do
            [ -n "$gpu_name" ] || continue
            GPU_NAMES+=("$gpu_name")
            GPU_MEM+=('-')
            GPU_UTIL+=('-')
        done < <(lspci | awk -F': ' '/VGA|3D controller/ { print $2 }')
    fi

    [ -n "${LOAD:-}" ] || LOAD=$(uptime 2>/dev/null |
        sed -E 's/.*load averages?:[[:space:]]*//')
    LOAD=${LOAD//\{/}
    LOAD=${LOAD//\}/}
    LOAD=${LOAD//,/}
    # shellcheck disable=SC2086 # loadavg 需要按空白拆成三个值。
    set -- $LOAD
    LOAD1=${1:-0}
    LOAD5=${2:-0}
    LOAD15=${3:-0}

    MEM_TOTAL_KB=$(awk '/^MemTotal:/ { print $2; exit }' /proc/meminfo 2>/dev/null)
    MEM_AVAIL_KB=$(awk '/^MemAvailable:/ { print $2; exit }' /proc/meminfo 2>/dev/null)
    if [ -z "${MEM_AVAIL_KB:-}" ]; then
        MEM_AVAIL_KB=$(awk '
            /^MemFree:/ { free = $2 }
            /^Buffers:/ { buffers = $2 }
            /^Cached:/ { cached = $2 }
            END { print free + buffers + cached }
        ' /proc/meminfo 2>/dev/null)
    fi
    MEM_TOTAL_BYTES=$(((${MEM_TOTAL_KB:-0}) * 1024))
    MEM_AVAIL_BYTES=$(((${MEM_AVAIL_KB:-0}) * 1024))

    [ "${MEM_AVAIL_BYTES:-0}" -ge 0 ] || MEM_AVAIL_BYTES=0
    if [ "${MEM_TOTAL_BYTES:-0}" -gt 0 ] &&
        [ "$MEM_AVAIL_BYTES" -gt "$MEM_TOTAL_BYTES" ]; then
        MEM_AVAIL_BYTES=$MEM_TOTAL_BYTES
    fi
    MEM_USED_BYTES=$((MEM_TOTAL_BYTES - MEM_AVAIL_BYTES))

    MEM_PCT=0
    if [ "${MEM_TOTAL_BYTES:-0}" -gt 0 ]; then
        MEM_PCT=$(awk -v u="$MEM_USED_BYTES" -v t="$MEM_TOTAL_BYTES" 'BEGIN {
            printf "%.0f", (u / t) * 100
        }')
        [ "$MEM_PCT" -gt 100 ] && MEM_PCT=100
        [ "$MEM_PCT" -lt 0 ] && MEM_PCT=0
        MEM_USED_GIB=$(awk -v b="$MEM_USED_BYTES" 'BEGIN {
            printf "%.1f", b / 1073741824
        }')
        MEM_AVAIL_GIB=$(awk -v b="$MEM_AVAIL_BYTES" 'BEGIN {
            printf "%.1f", b / 1073741824
        }')
        MEM_TOTAL_GIB=$(awk -v b="$MEM_TOTAL_BYTES" 'BEGIN {
            printf "%.1f", b / 1073741824
        }')
    else
        MEM_USED_GIB=''
        MEM_AVAIL_GIB=''
        MEM_TOTAL_GIB=''
        MEM_PCT=0
    fi

    DISK_ROWS=()
    DISK_MODE=none
    if command -v lsblk >/dev/null 2>&1; then
        DISK_MODE=lsblk
        MOUNT_MAP=$(lsblk -nr -o NAME,TYPE,MOUNTPOINT 2>/dev/null | awk '
            $2 == "disk" {
                current = $1
                mount = $3
                for (i = 4; i <= NF; i++) mount = mount " " $i
                if (mount != "" && mount !~ /^\[.*\]$/) print current "\t" mount
                next
            }
            $2 ~ /^(loop|rom|zram|raid|mpath|nbd|rbd)$/ { current = ""; next }
            {
                if (current == "") next
                mount = $3
                for (i = 4; i <= NF; i++) mount = mount " " $i
                if (mount == "" || mount ~ /^\[.*\]$/) next
                print current "\t" mount
            }
        ')
        while IFS= read -r line; do
            [ -n "$line" ] || continue
            read -r name size rota type model <<<"$line"
            [ "$type" = disk ] || continue
            case $name in
                loop*|zram*|sr*|ram*|fd*|nbd*|rbd*) continue ;;
            esac

            case $name in
                nvme*) media=SSD ;;
                vd*|xvd*) media=VIRT ;;
                mmcblk*) [ "$rota" = 0 ] && media=SSD || media=HDD ;;
                *) [ "$rota" = 0 ] && media=SSD || media=HDD ;;
            esac

            [ -n "$model" ] || model='-'
            size_h=$(server_human_bytes "$size")

            mounts=''
            while IFS=$'\t' read -r mdisk mpoint; do
                [ "$mdisk" = "$name" ] || continue
                [ -n "$mpoint" ] || continue
                case ",$mounts," in
                    *",$mpoint,"*) ;;
                    *) mounts="${mounts:+$mounts,}$mpoint" ;;
                esac
            done <<<"$MOUNT_MAP"
            [ -n "$mounts" ] || mounts='-'

            DISK_ROWS+=("$name"$'\t'"$size_h"$'\t'"$media"$'\t'"$mounts"$'\t'"$model")
        done < <(lsblk -dn -b -o NAME,SIZE,ROTA,TYPE,MODEL 2>/dev/null)
    fi

    UPTIME_TEXT=$(server_format_uptime "$(server_uptime_seconds)")
    DATE_TEXT=$(date '+%Y-%m-%d %H:%M:%S')
    DISK_COUNT=${#DISK_ROWS[@]}

    ENV_LABEL=''
    ENV_CELL=''
    if [ -n "${ENV_TAG:-}" ]; then
        ENV_LABEL=$(printf '%s' "$ENV_TAG" | tr '[:lower:]' '[:upper:]')
        case $ENV_LABEL in
            PROD|PRODUCTION)
                ENV_CELL="${CR:-}${CB:-}${ENV_LABEL}${C0:-}"
                ;;
            TEST|STAGING)
                ENV_CELL="${CY:-}${CB:-}${ENV_LABEL}${C0:-}"
                ;;
            *)
                ENV_CELL="${CC:-}${CB:-}${ENV_LABEL}${C0:-}"
                ;;
        esac
    fi
}

# ============================================================
# 模块: src/handlers/handlers.sh
# ============================================================

#
# 所有服务器报告 handler。
#
# 约定：
#   - 每个函数只向标准输出写一个字段的内容；
#   - handler 可以输出多行，表示数组结果（多 CPU、多 GPU、多挂载点等）；
#   - 多行会被采集层自动合并到同一个单元格；
#   - handler 不关心终端宽度、CSV 转义或列顺序。
#
# 新增字段时：
#   1. 在本文件增加 handler_xxx；
#   2. 到 src/report/columns.sh 增加 add_column。

# 主机名。
handler_host() {
    printf '%s' "$HOST"
}

# 机器 UUID。
handler_machine_uuid() {
    printf '%s' "${MACHINE_UUID:--}"
}

# 虚拟化类型；物理机显示 physical。
handler_virtualization() {
    printf '%s' "${VIRTUALIZATION:-unknown}"
}

# 机器制造商。
handler_machine_vendor() {
    printf '%s' "${MACHINE_VENDOR:--}"
}

# DMI 产品名称，通常是服务器或主板型号。
handler_server_model() {
    printf '%s' "${SERVER_MODEL:--}"
}

# 首选 IPv4 地址；采集不到时显示 unknown。
handler_ip() {
    printf '%s' "${IP:-unknown}"
}

# 操作系统名称与版本。
handler_os() {
    printf '%s' "$OS_NAME"
}

# 内核名称与版本。
handler_kernel() {
    printf '%s' "$KERNEL"
}

# 已运行时间，例如 "3d 4h 12m"。
handler_uptime() {
    printf '%s' "$UPTIME_TEXT"
}

# 本次采集时间。
handler_date() {
    printf '%s' "$DATE_TEXT"
}

# 主 CPU 型号。
handler_cpu() {
    printf '%s' "$CPU_MODEL"
}

# 所有不同的 CPU 型号。
#
# 从 /proc/cpuinfo 读取并去重；读取不到时回退到主 CPU 型号。多行输出
# 在表格和 CSV 中都会合并为同一列，例如 "Xeon 4310; Xeon 4314"。
handler_cpu_models() {
    printf '%s\n' "${CPU_MODELS[@]}"
}

# CPU 核心数。
handler_cores() {
    printf '%s' "$CORES_DISPLAY"
}

# 1 分钟负载。
handler_load1() {
    printf '%s' "$LOAD1"
}

# 5 分钟负载。
handler_load5() {
    printf '%s' "$LOAD5"
}

# 15 分钟负载。
handler_load15() {
    printf '%s' "$LOAD15"
}

# 已用内存，单位 GiB。
handler_mem_used_gib() {
    printf '%s' "${MEM_USED_GIB:-}"
}

# 可用内存，单位 GiB。
handler_mem_avail_gib() {
    printf '%s' "${MEM_AVAIL_GIB:-}"
}

# 总内存，单位 GiB。
handler_mem_total_gib() {
    printf '%s' "${MEM_TOTAL_GIB:-}"
}

# 内存使用率数值，不带百分号，适合 CSV 计算。
handler_mem_pct() {
    printf '%s' "$MEM_PCT"
}

# 物理磁盘数量。
handler_disk_count() {
    printf '%s' "$DISK_COUNT"
}

# 环境标签。
#
# 终端模式输出带颜色的 ENV_CELL；CSV 模式强制输出纯文本 ENV_LABEL，
# 保证导出文件里没有 ANSI 转义序列。
handler_env() {
    if [ -n "${CSV_DIR:-}" ]; then
        printf '%s' "$ENV_LABEL"
    else
        printf '%s' "$ENV_CELL"
    fi
}

# 所有显卡名称。
handler_gpu() {
    printf '%s\n' "${GPU_NAMES[@]}"
}

# 所有显卡显存占用/总量。
handler_gpu_mem() {
    printf '%s\n' "${GPU_MEM[@]}"
}

# 所有显卡使用率，单位为百分比数值。
handler_gpu_util() {
    printf '%s\n' "${GPU_UTIL[@]}"
}

# --value KEY=值 新增的临时列使用此占位 handler。
# 实际内容由列注册表中的固定值覆盖，不会执行这个函数。
handler_static() {
    return 0
}

# ============================================================
# 模块: src/handlers/disks.sh
# ============================================================

#
# 物理磁盘明细表。
#
# 汇总行只包含磁盘数量；具体设备列表是第二张表。终端表格和
# disks-*.csv 使用同一个列集合、同一个顺序和同一份 DISK_ROWS，避免两个
# 出口各自维护字段。

# 输出磁盘表头。mode 为 labels 时使用终端标题，为 keys 时使用 CSV 字段名。
server_disks_header() {
    local mode=$1
    if [ "$mode" = keys ]; then
        printf 'HOST\tIP\tDEVICE\tSIZE\tMEDIA\tMOUNTS\tMODEL\n'
    else
        printf '主机\tIP\t设备\t容量\t介质\t挂载点\t型号\n'
    fi
}

# 输出磁盘 TSV。
#
# DISK_ROWS 每项本身是 TAB 分隔的：
#   DEVICE SIZE_HUMAN MEDIA MOUNTS MODEL
server_disks_tsv() {
    local mode=${1:-labels}
    local row name size_h media mounts model
    server_disks_header "$mode"
    if [ "${#DISK_ROWS[@]}" -eq 0 ]; then
        if [ "$DISK_MODE" = lsblk ]; then
            printf -- '%s\t%s\t-\t-\t-\t-\t-\n' "$HOST" "${IP:-unknown}"
        fi
        return
    fi
    for row in "${DISK_ROWS[@]}"; do
        IFS=$'\t' read -r name size_h media mounts model <<<"$row"
        printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
            "$HOST" "${IP:-unknown}" "$name" "$size_h" \
            "$media" "$mounts" "$model"
    done
}

# ============================================================
# 模块: src/report/args.sh
# ============================================================

#
# server_report.sh 命令行参数。
#
# 参数只影响“选择哪些已注册列”和“如何渲染”，不会定义新的指标 DSL。
# 指标仍然只来自 src/report/columns.sh 的 add_column 注册表。
#
# 解析结果写入 REPORT_* 全局变量，供后续注册表、采集和输出模块读取。

REPORT_ACTION=run
REPORT_NO_COLOR_SET=${NO_COLOR:-}
REPORT_CSV_DIR=''
REPORT_CSV_BOM=0
REPORT_CSV_CRLF=0
REPORT_CSV_APPEND=0
REPORT_CSV_NAME_BY=${REPORT_CSV_NAME_BY:-IP}
REPORT_ENV_TAG=${REPORT_ENV:-}
REPORT_COLUMNS_SPEC=''
REPORT_MAX_CELL=${REPORT_MAX_CELL:-56}
REPORT_MAX_WIDTH=${REPORT_MAX_WIDTH:-0}
REPORT_WIDTH_MODE=${REPORT_WIDTH_MODE:-auto}
REPORT_LABEL_SPECS=()
REPORT_VALUE_SPECS=()

# 打印帮助。帮助中只描述当前真实存在的入口，不保留已删除的配置功能。
server_report_usage() {
    cat <<'EOF'
服务器报告：按脚本中的列定义采集数据并绘制表格。

用法:
  server_report.sh [--no-color] [--env PROD]
  server_report.sh [--columns HOST,CPU,...]
  server_report.sh [--label KEY=标题] [--value KEY=值]
  server_report.sh [--max-width N] [--fit auto|split|shrink]
  server_report.sh --list-columns
  server_report.sh --csv DIR [--csv-bom] [--csv-crlf] [--csv-append]
  server_report.sh --csv DIR --csv-name-by IP|HOST|字段名

列注册:
  编辑 src/report/columns.sh，格式为：
    add_column 字段名 "表头" 内容函数

取值函数:
  编辑 src/handlers/handlers.sh 中对应的 handler_* 函数。

CSV 文件命名:
  - 默认使用 IP 字段，文件名形如 summary-192.168.1.10.csv；
  - 没有 IP 时回退到 HOST；
  - 可用 --csv-name-by 指定任意已注册字段。
  - 没有物理磁盘明细时不生成 disks-*.csv。

输出约定:
  - 不传 --columns 时，终端和 CSV 都自动使用全部已注册列；
  - --columns 使用同一顺序同时约束终端和 CSV；
  - 终端显示中文表头，CSV 使用字段名表头，内容和顺序完全一致。
EOF
}

# 解析命令行。成功返回 0，参数错误返回 2。
server_report_parse_args() {
    REPORT_ACTION=run
    REPORT_NO_COLOR_SET=${NO_COLOR:-}
    REPORT_CSV_DIR=''
    REPORT_CSV_BOM=0
    REPORT_CSV_CRLF=0
    REPORT_CSV_APPEND=0
    REPORT_CSV_NAME_BY=${REPORT_CSV_NAME_BY:-IP}
    REPORT_ENV_TAG=${REPORT_ENV:-}
    REPORT_COLUMNS_SPEC=''
    REPORT_MAX_CELL=${REPORT_MAX_CELL:-56}
    REPORT_MAX_WIDTH=${REPORT_MAX_WIDTH:-0}
    REPORT_WIDTH_MODE=${REPORT_WIDTH_MODE:-auto}
    REPORT_LABEL_SPECS=()
    REPORT_VALUE_SPECS=()

    while [ $# -gt 0 ]; do
        case $1 in
            --no-color)
                REPORT_NO_COLOR_SET=1
                ;;
            --csv)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--csv 需要一个目录' >&2
                    return 2
                }
                REPORT_CSV_DIR=$2
                shift
                ;;
            --csv-bom)
                REPORT_CSV_BOM=1
                ;;
            --csv-crlf)
                REPORT_CSV_CRLF=1
                ;;
            --csv-append)
                REPORT_CSV_APPEND=1
                ;;
            --csv-name-by)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--csv-name-by 需要一个字段名，例如 IP 或 HOST' >&2
                    return 2
                }
                REPORT_CSV_NAME_BY=$2
                shift
                ;;
            --env)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--env 需要一个值，例如 PROD 或 TEST' >&2
                    return 2
                }
                REPORT_ENV_TAG=$2
                shift
                ;;
            --columns)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--columns 需要字段列表，例如 HOST,CPU,LOAD1' >&2
                    return 2
                }
                REPORT_COLUMNS_SPEC=$2
                shift
                ;;
            --label)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--label 需要 KEY=标题' >&2
                    return 2
                }
                REPORT_LABEL_SPECS+=("$2")
                shift
                ;;
            --value)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--value 需要 KEY=值' >&2
                    return 2
                }
                REPORT_VALUE_SPECS+=("$2")
                shift
                ;;
            --max-cell)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--max-cell 需要一个数字' >&2
                    return 2
                }
                REPORT_MAX_CELL=$2
                shift
                ;;
            --max-width)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--max-width 需要一个数字，0 表示不限制' >&2
                    return 2
                }
                REPORT_MAX_WIDTH=$2
                shift
                ;;
            --fit)
                [ $# -ge 2 ] || {
                    printf '%s\n' '--fit 需要 auto、split 或 shrink' >&2
                    return 2
                }
                REPORT_WIDTH_MODE=$2
                shift
                ;;
            --list-columns)
                REPORT_ACTION=list
                ;;
            -h|--help)
                REPORT_ACTION=help
                ;;
            *)
                printf '未知参数: %s\n' "$1" >&2
                return 2
                ;;
        esac
        shift
    done
    return 0
}

# ============================================================
# 模块: src/report/registry.sh
# ============================================================

#
# 列注册表。
#
# 这是终端表格和 CSV 的唯一列来源。每个注册项同时保存：
#   COLUMN_KEYS          字段名（CSV 表头、--columns 名称）
#   COLUMN_HEADERS       中文显示标题（终端表头）
#   COLUMN_HANDLERS      取值函数
#   COLUMN_STATIC_VALUES --value 覆盖值
#   COLUMN_HAS_STATIC    是否使用固定值

COLUMN_KEYS=()
COLUMN_HEADERS=()
COLUMN_HANDLERS=()
COLUMN_STATIC_VALUES=()
COLUMN_HAS_STATIC=()
COLUMN_INDEX=-1

# 查找字段，结果写入 COLUMN_INDEX。
column_find() {
    local key=$1 i=0
    COLUMN_INDEX=-1
    while [ "$i" -lt "${#COLUMN_KEYS[@]}" ]; do
        if [ "${COLUMN_KEYS[$i]}" = "$key" ]; then
            COLUMN_INDEX=$i
            return 0
        fi
        i=$((i + 1))
    done
    return 1
}

# add_column 字段名 "表头" 内容函数
#
# 字段名：
#   CSV 表头，也是 --columns 使用的名字。
# 表头：
#   终端表格中的显示标题。
# 内容函数：
#   src/handlers/handlers.sh 中的 handler_* 函数。
#
# 同名字段重复定义时，后面的定义覆盖前面的定义并保留原位置。
add_column() {
    local key=$1 header=$2 handler=$3 index
    if [ -z "$key" ] || [ -z "$header" ] || [ -z "$handler" ]; then
        printf 'add_column 参数不完整: %s\n' "$*" >&2
        exit 1
    fi
    if ! declare -F "$handler" >/dev/null 2>&1; then
        printf '内容函数不存在: %s（字段 %s）\n' "$handler" "$key" >&2
        exit 1
    fi
    if column_find "$key"; then
        index=$COLUMN_INDEX
        COLUMN_HEADERS[index]=$header
        COLUMN_HANDLERS[index]=$handler
    else
        index=${#COLUMN_KEYS[@]}
        COLUMN_KEYS+=("$key")
        COLUMN_HEADERS+=("$header")
        COLUMN_HANDLERS+=("$handler")
        COLUMN_STATIC_VALUES+=('')
        COLUMN_HAS_STATIC+=(0)
    fi
    COLUMN_INDEX=$index
}

# ============================================================
# 模块: src/report/columns.sh
# ============================================================

#
# ============================================================
# 服务器报告列注册表
# ============================================================
#
# 这个文件就是日常维护的“表头 -> 内容函数”清单：
#
#   add_column 字段名 "终端表头" 内容函数
#
# 字段名：
#   CSV 表头，也是 --columns 使用的名字。
# 终端表头：
#   只影响终端显示，不改变 CSV 字段名。
# 内容函数：
#   在 src/handlers/handlers.sh 中实现。
#
# 注册顺序会原样成为终端和 CSV 的列顺序。删除一行即可同时从两种输出
# 移除该列；增加一行即可同时加入两种输出，不需要再改 CSV 白名单。
#
# 多 CPU、多 GPU、多个挂载点等“数组结果”继续放在一列里：handler 输出
# 多行，采集层会用 CELL_MULTI_SEPARATOR 合并到同一个单元格。

# ------------------------------------------------------------
# 基本系统信息
# ------------------------------------------------------------
add_column HOST          "主机"       handler_host
add_column IP            "IP"         handler_ip
add_column MACHINE_UUID  "机器 UUID"  handler_machine_uuid
add_column VIRTUALIZATION "虚拟化"    handler_virtualization
add_column MACHINE_VENDOR "制造商"    handler_machine_vendor
add_column SERVER_MODEL  "服务器型号" handler_server_model
add_column OS            "系统"       handler_os
add_column KERNEL        "内核"       handler_kernel
add_column UPTIME        "运行时间"   handler_uptime
add_column DATE          "采集时间"   handler_date

# ------------------------------------------------------------
# CPU 与负载
# ------------------------------------------------------------
add_column CPU           "CPU"        handler_cpu
add_column CPU_MODELS    "CPU 列表"   handler_cpu_models
add_column CORES         "核心"       handler_cores
add_column LOAD1         "1 分钟负载" handler_load1
add_column LOAD5         "5 分钟负载" handler_load5
add_column LOAD15        "15 分钟负载" handler_load15

# ------------------------------------------------------------
# 内存
# ------------------------------------------------------------
add_column MEM_USED_GIB  "已用内存"   handler_mem_used_gib
add_column MEM_AVAIL_GIB "可用内存"   handler_mem_avail_gib
add_column MEM_TOTAL_GIB "总内存"     handler_mem_total_gib
add_column MEM_PCT       "内存百分比" handler_mem_pct

# ------------------------------------------------------------
# 磁盘汇总
# ------------------------------------------------------------
# 每个物理磁盘的明细在独立的“物理磁盘”表和 disks-*.csv 中。
add_column DISK_COUNT    "磁盘"       handler_disk_count

# ------------------------------------------------------------
# 环境与扩展硬件
# ------------------------------------------------------------
add_column ENV           "环境"       handler_env
add_column GPU           "显卡"       handler_gpu
add_column GPU_MEM       "显存"       handler_gpu_mem
add_column GPU_UTIL      "显卡使用率" handler_gpu_util

# ============================================================
# 模块: src/report/selection.sh
# ============================================================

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

# ============================================================
# 模块: src/report/collect.sh
# ============================================================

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

# ============================================================
# 模块: src/report/output.sh
# ============================================================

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

# ============================================================
# 模块: src/report/main.sh
# ============================================================

#
# 服务器报告主流程。
#
# 执行顺序：
#   1. 解析参数；
#   2. 应用 --value / --label（它们会更新同一个列注册表）；
#   3. 需要时打印列清单；
#   4. 初始化采集；
#   5. 解析终端/CSV 共用的列选择；
#   6. 统一采集一次数据；
#   7. 只走 CSV 或终端其中一个出口。

server_report_main() {
    server_report_parse_args "$@" || return $?
    case $REPORT_ACTION in
        help)
            server_report_usage
            return 0
            ;;
    esac

    server_report_apply_value_specs || return 1
    server_report_apply_label_specs || return 1
    if [ "$REPORT_ACTION" = list ]; then
        server_report_list_columns
        return 0
    fi

    ENV_TAG=$REPORT_ENV_TAG
    CSV_DIR=$REPORT_CSV_DIR
    server_report_setup_colors
    server_handlers_init || return 1

    server_report_resolve_selection || return 1
    server_report_collect_selected || return 1

    if [ -n "$REPORT_CSV_DIR" ]; then
        server_report_export_csv
        return $?
    fi
    server_report_render_terminal
}

server_report_main "$@"
