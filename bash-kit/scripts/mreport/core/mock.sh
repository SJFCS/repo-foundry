# @module core/mock
# Depends: none
# shellcheck shell=bash
# shellcheck disable=SC2034
#
# 报告演示数据。真实采集能力位于 src/system/，mock 只负责提供稳定的
# 展示数据，不参与任何平台探测。

# 加载固定标量演示数据。
# 用法: load_mock_scalars
load_mock_scalars() {
    os_name='Ubuntu 24.04 Noble'
    kernel_version='6.8.0'
    cpu_labels=('CPU Socket 0' '' '' '' 'CPU Socket 1' '' '')
    cpu_models=(
        '12th Gen Intel(R) Core(TM) i9-12900H'
        ''
        ''
        ''
        'AMD EPYC 9354'
        ''
        ''
    )
    cpu_freqs=(
        '20 vCPUs 14C'
        '· 4 vCPUs P(2T) 0.40–5.00 GHz'
        '· 8 vCPUs P(2T) 0.40–4.90 GHz'
        '· 8 vCPUs E(1T) 0.40–3.80 GHz'
        '64 vCPUs 32C'
        '· 32 vCPUs C(2T) 3.25–3.75 GHz'
        '· 32 vCPUs C(2T) 3.10–3.55 GHz'
    )
    cpu_summary_label='SUM CORES'
    cpu_core_summary='84 vCPUs · 46C · 6×P(2T) + 8×E(1T) + 32×C(2T) · 2 Sockets'
    cpu_cores=84
    cpu_sockets=2
    load1='16.80'
    load5='8.40'
    load15='4.20'
    uptime='2h 10m'
    mem_total='16'
    mem_used='13.2'
    mem_cache='9.6'
    mem_free='3.2'
    mem_shared='0.8'
    mem_available='1.4'
    ntp_status='SYNCED'
    ntp_server='time.cloudflare.com (162.159.200.1)'
    ntp_offset='+0.284 ms'
}

# [MOCK] demo_gpu_rows -> 两块 A100 的 GPU 演示 TSV。
# 字段：NAME<TAB>TOTAL_MIB<TAB>USED_MIB<TAB>UTIL%<TAB>MIN_MHZ<TAB>MAX_MHZ<TAB>METRICS。
# 用法：demo_gpu_rows
demo_gpu_rows() {
    printf '%s\n' \
        $'NVIDIA A100-SXM4-80GB\t81920\t64000\t91\t1095\t1410\t1' \
        $'NVIDIA A100-SXM4-80GB\t81920\t20480\t27\t1095\t1410\t1'
}

# [MOCK] demo_disk_rows -> 三块物理盘的演示 TSV。
# 字段：NAME SIZE MEDIA MOUNTS PCT USED AVAIL FORMAT HEALTH WEAR ERR_LABEL ERR。
# 用法：demo_disk_rows
demo_disk_rows() {
    printf '%s\n' \
        $'sda\t100G\tSSD\t/\t42.5\t42.5G\t57.5G\text4\tPASSED\t4\tCRC\t0' \
        $'nvme0n1\t1.8T\tSSD\t/data,/srv\t67.3\t1.2T\t588G\txfs\tPASSED\t2\tINTEG\t0' \
        $'sdb\t4T\tHDD\t/backup\t81.2\t3.2T\t752G\txfs\tPASSED\t62\tCRC\t8'
}
