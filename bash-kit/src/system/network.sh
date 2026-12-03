# @module system/network
# Depends: core/boolean
# shellcheck shell=bash
# shellcheck disable=SC2034

# [PLATFORM] collect_network_interfaces -> 输出 IFACE<TAB>IPv4。
# 过滤回环、容器和虚拟隧道接口。
# 用法: while IFS=$'\t' read -r iface ip; do ...; done < <(collect_network_interfaces)
collect_network_interfaces() {
    local iface state address rest

    # macOS 默认没有 ip；Homebrew 的 iproute2mac 单次约 40 ms，
    # 而系统自带 ifconfig 通常只要几毫秒。这里优先用 ifconfig，
    # 并保持与下面 ip 分支相同的接口过滤规则。
    if is_macos &&
        command -v ifconfig >/dev/null 2>&1; then
        LC_ALL=C ifconfig 2>/dev/null | awk '
            /^[A-Za-z0-9_.-]+:/ {
                iface = $1
                sub(/:$/, "", iface)
            }
            $1 == "inet" && $2 != "" && $2 != "127.0.0.1" {
                if (iface ~ /^(lo|docker|virbr|veth|br-|cni|flannel|cali|kube|tun|tap)/)
                    next
                print iface "\t" $2
            }
        '
        return
    fi

    if command -v ip >/dev/null 2>&1; then
        while read -r iface state address rest; do
            [ -n "$iface" ] || continue
            case $iface in
                lo*|docker*|virbr*|veth*|br-*|cni*|flannel*|cali*|\
                kube*|tun*|tap*) continue ;;
            esac
            [ -n "$address" ] || continue
            printf '%s\t%s\n' "$iface" "${address%%/*}"
        done < <(LC_ALL=C ip -4 -br addr 2>/dev/null)
    fi
}

# [PLATFORM] collect_dns_servers -> 去重后以逗号分隔的 DNS 服务器地址。
collect_dns_servers() {
    local dns=''
    if is_macos &&
        command -v scutil >/dev/null 2>&1; then
        dns=$(scutil --dns 2>/dev/null |
            awk '/nameserver\[[0-9]+\]/ { print $3 }')
    fi
    if [ -z "$dns" ] && command -v resolvectl >/dev/null 2>&1; then
        dns=$(resolvectl dns 2>/dev/null | awk '
            {
                sub(/^[^:]*:[[:space:]]*/, "")
                for (i = 1; i <= NF; i++)
                    if ($i ~ /^[0-9A-Fa-f:.]+(%[^ ]+)?$/) print $i
            }
        ')
    fi
    if [ -z "$dns" ] && [ -r /etc/resolv.conf ]; then
        dns=$(awk '$1 == "nameserver" && NF >= 2 { print $2 }' \
            /etc/resolv.conf)
    fi
    printf '%s\n' "$dns" | awk '
        NF && !seen[$1]++ {
            if (out != "") out = out ", "
            out = out $1
        }
        END { if (out != "") print out }
    '
}
