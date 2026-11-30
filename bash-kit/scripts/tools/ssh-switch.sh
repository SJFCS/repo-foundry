#!/bin/bash

cmd=$(cat <<EOF | fzf --with-nth=1 --delimiter="|" | cut -d"|" -f2-
jump1                        :172.29.26.70        | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost"
jump2(super)                 :172.28.25.40        | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.28.25.40 bash -l'"
rancher-tyy-arm-njb          :172.18.66.2         | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.18.66.2 bash -l'"
rancher-tyy-arm-whb          :172.21.66.1         | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.21.66.1 bash -l'"
rancher-nj                   :172.28.45.11        | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.28.45.11 bash -l'"
rancher-njb                  :172.28.45.213       | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.28.45.213 bash -l'"
rancher-wh                   :172.25.48.14        | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.25.48.14 bash -l'"
rancher-whb                  :172.25.48.23        | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.25.48.23 bash -l'"
bcos2-mid01-nj               :172.28.32.171       | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.28.32.171 bash -l'"
bcos2-mid01-wh               :172.25.32.54        | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.25.32.54 bash -l'"
dubbo-admin-sh:bcos-mid-01   :172.28.192.23       | ssh -qt 172.29.26.70 "ssh -qt maintain@localhost 'ssh -qt 172.28.192.23 bash -l'"

EOF
)

if [ -n "$cmd" ]; then
    eval "$cmd"
fi

# 扫描本地的ssh配置，子窗口

#!/bin/bash
# 1. LXC 容器
for vmid in $(pct list | awk 'NR>1 && $2=="running" {print $1}'); do
  name=$(pct config "$vmid" | awk -F': ' '/^hostname:/ {print $2}')
  ips=$(pct exec "$vmid" -- ip -4 -o addr show scope global 2>/dev/null | awk '{split($4,a,"/"); printf "%s ", a[1]}')
  echo "${name:-CT-$vmid}: ${ips:-无IP}"
done

# 2. KVM 虚拟机（需在客户机内运行 qemu-guest-agent）
for vmid in $(qm list | awk 'NR>1 && $3=="running" {print $1}'); do
  name=$(qm config "$vmid" | awk -F': ' '/^name:/ {print $2}')
  ips=$(qm guest cmd "$vmid" network-get-interfaces 2>/dev/null | grep -oE '"ip-address": *"([0-9]{1,3}\.){3}[0-9]{1,3}"' | awk -F'"' '{print $4}' | grep -v '^127\.' | tr '\n' ' ')
  echo "${name:-VM-$vmid}: ${ips:-无IP}"
done

# ssh root@192.168.1.10 '
# for vmid in $(pct list | awk '\''NR>1 && $2=="running" {print $1}'\''); do
#   name=$(pct config "$vmid" | awk -F": " '\''/^hostname:/ {print $2}'\'')
#   ips=$(pct exec "$vmid" -- ip -4 -o addr show scope global 2>/dev/null | awk '\''{split($4,a,"/"); printf "%s ", a[1]}'\'')
#   echo "${name:-CT-$vmid}: ${ips:-无IP}"
# done
# '

# PVE_HOST="https://192.168.1.10:8006"
# NODE="pve"
# TOKEN_ID="root@pam!mac-view"
# TOKEN_SECRET="你的Token密钥"

# curl -sk -H "Authorization: PVEAPIToken=${TOKEN_ID}=${TOKEN_SECRET}" \
#   "${PVE_HOST}/api2/json/nodes/${NODE}/lxc" | \
#   jq -r '.data[] | select(.status=="running") | "\(.name // ("CT-" + (.vmid|tostring))): \(.ip // "无IP")"'