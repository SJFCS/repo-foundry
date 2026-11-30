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
