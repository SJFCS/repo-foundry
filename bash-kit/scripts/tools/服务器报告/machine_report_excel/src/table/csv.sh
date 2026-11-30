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
