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
