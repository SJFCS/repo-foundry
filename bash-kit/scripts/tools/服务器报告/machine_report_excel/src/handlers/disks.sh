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
