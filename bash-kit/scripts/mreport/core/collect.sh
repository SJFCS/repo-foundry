# @module core/collect
# Depends: core/bootstrap core/mock system/cpu system/memory system/ntp system/os system/platform system/runtime ui/text/api
# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154

# [STAGE] collect_real_scalars -> 关闭 mock 时的完整真实标量数据。
collect_real_scalars() {
    _profile_begin 'os'
    os_name=$(detect_os_name)
    _profile_end
    _profile_begin 'cpu'
    collect_cpu_scalars
    _profile_end
    _profile_begin 'load'
    collect_load_averages
    _profile_end
    _profile_begin 'uptime'
    collect_uptime
    _profile_end
    _profile_begin 'memory'
    collect_memory_scalars
    _profile_end
}

# [STAGE] collect_shared_scalars -> 标量与元数据（OS/CPU/负载/运行时间/内存）。
collect_shared_scalars() {
    if (( REPORT_MOCK_ENABLED == 1 )); then
        _profile_begin 'mock scalars'
        load_mock_scalars
        _profile_end
    else
        collect_real_scalars
    fi

    # 内核版本始终使用真实值；mock 只影响演示指标。
    _profile_begin 'metadata'
    kernel_version=$(uname -r 2>/dev/null)
    [ -n "$kernel_version" ] || kernel_version=unknown
    kernel_summary="${platform_name} ${kernel_version}"

    hostname=$(hostname 2>/dev/null)
    [ -n "$hostname" ] || hostname='unknown'
    full_hostname=$(hostname -f 2>/dev/null)
    [ -n "$full_hostname" ] || full_hostname='unknown'

    cpu_model_width=$(max_display_width "${cpu_models[@]}")
    if [ -n "${cpu_core_summary:-}" ]; then
        cores=$cpu_core_summary
    else
        cores="${cpu_cores} vCPU(s) / ${cpu_sockets} Socket(s)"
    fi
    _profile_end
}

# 采集厂商、型号、UUID、Locale、登录会话和 NTP 状态。
# 用法: collect_platform_session
collect_platform_session() {
    _profile_begin 'platform'
    platform_prepare_darwin
    server_manufacturer=$(detect_manufacturer)
    server_product_name=$(detect_product_name)
    virt_type=$(detect_virtualization)
    system_uuid=$(detect_system_uuid)
    _profile_end

    _profile_begin 'session'
    locale_name=$(detect_locale)
    timezone_name=$(detect_timezone)
    login_user=$(detect_login_user)
    login_client=$(detect_login_client)
    _profile_end

    _profile_begin 'ntp'
    if (( REPORT_MOCK_ENABLED == 1 )); then
        if (( REPORT_NTP_ENABLED == 0 )); then
            ntp_status='DISABLED'
            ntp_server='-'
            ntp_offset='-'
        fi
    else
        ntp_status='UNKNOWN'
        ntp_server='-'
        ntp_offset='-'
        IFS=$'\t' read -r ntp_status ntp_server ntp_offset \
            < <(collect_ntp_info)
    fi
    _profile_end
}
