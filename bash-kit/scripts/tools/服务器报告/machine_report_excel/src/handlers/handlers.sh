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
