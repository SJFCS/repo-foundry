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
