#!/bin/bash
# PVE 9.2 换清华源脚本 (Debian 13 Trixie)

# 1. 备份现有源文件
echo "正在备份现有源文件..."
BACKUP_DIR="/etc/apt/sources.list.d/backup_$(date +%Y%m%d)"
mkdir -p "$BACKUP_DIR"
sver=$(cat /etc/debian_version | awk -F"." '{print $1}')
echo "当前 Debian 版本：$sver"
# 需要备份的源文件列表（.sources 新格式 + .list 旧格式）
SOURCE_FILES=(
    "/etc/apt/sources.list.d/ceph.sources"
    "/etc/apt/sources.list.d/debian.sources"
    "/etc/apt/sources.list.d/pve-enterprise.sources"
    "/usr/share/perl5/PVE/CLI/pveceph.pm"
)

# 循环复制
echo "正在备份现有源文件到 $BACKUP_DIR ..."
for f in "${SOURCE_FILES[@]}"; do
    if [ -f "$f" ]; then
        cp -v "$f" "$BACKUP_DIR/"
    else
        echo "跳过（不存在）：$f"
    fi
done
# 2. 替换 Debian 系统源
echo "正在替换 Debian 系统源..."
cat > /etc/apt/sources.list.d/debian.sources << 'EOF'
Types: deb
URIs: https://mirrors.tuna.tsinghua.edu.cn/debian
Suites: trixie trixie-updates trixie-backports
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

# # 以下安全更新软件源为官方源配置
# Types: deb
# URIs: https://security.debian.org/debian-security
# Suites: trixie-security
# Components: main contrib non-free non-free-firmware
# Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg

Types: deb
URIs: https://mirrors.tuna.tsinghua.edu.cn/debian-security
Suites: trixie-security
Components: main contrib non-free non-free-firmware
Signed-By: /usr/share/keyrings/debian-archive-keyring.gpg
EOF

# 3. 替换 Proxmox VE 源 (无订阅源)
echo "正在替换 Proxmox VE 源..."
cat > /etc/apt/sources.list.d/pve-no-subscription.sources << 'EOF'
Types: deb
URIs: https://mirrors.tuna.tsinghua.edu.cn/proxmox/debian/pve
Suites: trixie
Components: pve-no-subscription
Signed-By: /usr/share/keyrings/proxmox-archive-keyring.gpg
EOF

# web会重写覆盖这个
# 4. 替换 Ceph 源 
echo "正在替换 Ceph 源..."
# 注意：请根据你实际使用的 Ceph 版本（如 squid, reef）调整路径中的版本号
cat > /etc/apt/sources.list.d/ceph.sources << 'EOF'
Types: deb
URIs: https://mirrors.tuna.tsinghua.edu.cn/proxmox/debian/ceph-squid
Suites: trixie
Components: no-subscription
Signed-By: /usr/share/keyrings/proxmox-archive-keyring.gpg
EOF
# pveceph 内部也可能写死官方下载地址，尽量同步替换为国内镜像。
sed -i 's|http://download.proxmox.com|https://mirrors.ustc.edu.cn/proxmox|g' /usr/share/perl5/PVE/CLI/pveceph.pm

# 5. 禁用企业源 (防止报错)
if [ -f /etc/apt/sources.list.d/pve-enterprise.sources ]; then
    echo "正在禁用 PVE 企业源..."
    mv /etc/apt/sources.list.d/pve-enterprise.sources /etc/apt/sources.list.d/pve-enterprise.sources.disabled
fi

# 6. 更新软件包列表
echo "正在更新软件包列表..."
apt update

echo "换源完成！"