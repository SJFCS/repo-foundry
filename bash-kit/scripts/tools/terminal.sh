#!/bin/bash
set -e
apt install vim git unzip -y
apt install zsh zsh-autosuggestions zsh-syntax-highlighting -y
git clone --depth=1 https://github.com/romkatv/powerlevel10k.git ~/powerlevel10k
{
    echo 'source ~/powerlevel10k/powerlevel10k.zsh-theme'
    # 命令历史自动建议（灰色提示）
    echo 'source /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh'
    # 语法高亮（命令有效性着色）
    echo 'source /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh'
} >>~/.zshrc
chsh -s "$(which zsh)"


# ```

# # 历史记录基础配置
# HISTFILE=~/.zsh_history
# HISTSIZE=10000
# SAVEHIST=10000

# # 推荐选项
# setopt append_history      # 追加而不是覆盖历史文件
# setopt inc_append_history  # 每条命令立即写入，避免异常退出丢失
# setopt extended_history    # 保存时间戳
# setopt hist_ignore_dups    # 忽略连续重复命令
# setopt share_history       # 多个会话共享历史


# autoload -Uz compinit && compinit
# # 自动建议（灰色文字提示）
# source /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh

# # 语法高亮（必须放在最后加载）
# source /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
# ```
# Debian 用户级安装 Maple Mono NF CN 字体（自动获取最新稳定版）

# 1. 通过 GitHub API 获取最新稳定版标签
echo "正在获取最新版本信息..."
# REPO="https://api.github.com/repos/subframe7536/maple-font/releases/latest"
REPO="https://gh-proxy.com/https://api.github.com/repos/subframe7536/maple-font/releases/latest"
LATEST_TAG=$(curl -sL "$REPO" | grep '"tag_name"' | sed -E 's/.*"([^"]+)".*/\1/')
    if [ -z "$LATEST_TAG" ]; then
        echo "错误：无法获取最新版本标签，请检查网络或 GitHub API 限流。"
        exit 1
    fi
echo "检测到最新稳定版：${LATEST_TAG}"

# 2. 拼接下载链接
ZIP_FILE="MapleMono-NF-CN-unhinted.zip"
# URL="https://gh-proxy.com/https://github.com/subframe7536/maple-font/releases/download/${LATEST_TAG}/${ZIP_FILE}"
URL="https://github.com/subframe7536/maple-font/releases/download/${LATEST_TAG}/${ZIP_FILE}"
TMP_DIR=$(mktemp -d)
FONT_DIR="$HOME/.local/share/fonts"

# 3. 下载字体压缩包
echo "正在下载 ${ZIP_FILE}..."
wget -O "${TMP_DIR}/${ZIP_FILE}" "$URL"

# 4. 解压并复制字体文件到用户字体目录
echo "正在安装字体到 ${FONT_DIR}..."
mkdir -p "$FONT_DIR"
unzip -o "${TMP_DIR}/${ZIP_FILE}" -d "$TMP_DIR/extracted"
cp "$TMP_DIR/extracted"/*.ttf "$FONT_DIR/"

# 5. 刷新字体缓存
echo "正在刷新字体缓存..."
fc-cache -fv

# 6. 清理临时文件
rm -rf "$TMP_DIR"

echo "安装完成！字体版本：${LATEST_TAG}"
echo "请在终端设置中将字体改为 'Maple Mono NF CN'。"


source ~/.zshrc
p10k configure