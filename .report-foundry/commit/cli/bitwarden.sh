#!/usr/bin/env bash

# ==============================================================================
# Bitwarden 凭据适配器
# ==============================================================================
#
# 这是可被 source 的库，不是独立命令。调用方负责：
#
#   1. 提供 run_with_spinner 函数；
#   2. 在需要读取凭据时调用 bitwarden_load_ai_key run_with_spinner；
#   3. 把 stdout 留给凭据值，把进度和错误写入 stderr。
#
# 成功时只导出 CZ_OPENAI_API_KEY，不保留 BW_SESSION，也不把密码写入临时文件。
# 任何一步失败都返回非零，由 prepare-commit-msg.sh 决定是否回退普通提交模式。
#
# 可选环境变量：
#
#   CZG_BITWARDEN_ACCOUNT   Keychain 账户名，默认当前用户
#   CZG_BITWARDEN_SERVICE   Keychain 服务名，默认 bw-duriantouch
#   CZG_BITWARDEN_ITEM      Bitwarden 条目名，默认 deepseek-key
#   CZG_BITWARDEN_FIELD     Bitwarden 自定义字段名，默认 key

# 从 macOS Keychain 读取 Bitwarden 主密码。
#
# `-w` 只输出密码本身；密码不会进入命令行参数或临时文件。函数通过 stdout
# 把密码交给调用方，调用方必须用命令替换捕获，不能直接打印返回值。
bitwarden_read_password() {
  local account=${CZG_BITWARDEN_ACCOUNT:-${USER:?}}
  local service=${CZG_BITWARDEN_SERVICE:-bw-duriantouch}

  /usr/bin/security find-generic-password \
    -a "$account" \
    -s "$service" \
    -w
}

# 从 stdin 读取主密码并输出 BW_SESSION。
#
# 主密码必须走 stdin，不能作为进程参数传入；`--raw` 让 bw 只输出会话字符串，
# 避免把“解锁成功”等说明混入命令替换结果。
bitwarden_unlock_session() {
  command bw unlock \
    --raw \
    --passwordfile /dev/stdin
}

# 从 Bitwarden 条目中读取指定自定义字段。
#
# bw get item 的完整 JSON 可能包含其他敏感字段，因此直接通过管道交给 jq，
# 不把整个条目保存在 shell 变量中。`fields[]?` 允许条目没有自定义字段；
# `.value // empty` 把缺失或 null 统一转换为空字符串。
bitwarden_read_ai_key() {
  local session=${1:?missing Bitwarden session}
  local item=${CZG_BITWARDEN_ITEM:-deepseek-key}
  local field=${CZG_BITWARDEN_FIELD:-key}

  BW_SESSION="$session" command bw get item "$item" \
    | jq -r --arg field "$field" \
      '.fields[]? | select(.name == $field) | .value // empty'
}

# 完成“读取主密码 -> 解锁 -> 读取 AI Key -> 导出环境变量”的完整流程。
#
# 第一个参数是调用方的 spinner 包装函数名。每一步失败都会立即清理局部变量并
# 返回非零；调用方据此回退到普通 czg 模式，不应阻断 Git 提交。
bitwarden_load_ai_key() {
  local spinner=${1:?missing spinner function}
  local password session api_key

  if ! password=$("$spinner" \
    "正在读取 Bitwarden 凭据..." \
    "已读取 Bitwarden 凭据" \
    "读取 Bitwarden 凭据失败" \
    bitwarden_read_password); then
    printf 'bw: 无法读取 Keychain 中的 Bitwarden 主密码（未设置或未授权）。\n' >&2
    printf 'bw: 如需使用 Bitwarden，请先运行 bw-set-password。\n' >&2
    return 1
  fi

  # 解锁步骤不套 spinner，保留 Bitwarden 的 2FA、设备验证和错误提示。
  if ! session=$(printf '%s' "$password" | bitwarden_unlock_session); then
    unset password
    printf 'bw: 解锁失败，使用普通提交模式。\n' >&2
    return 1
  fi
  unset password

  if ! api_key=$("$spinner" \
    "正在读取 AI 密钥..." \
    "已读取 AI 密钥" \
    "读取 AI 密钥失败" \
    bitwarden_read_ai_key "$session"); then
    unset session
    printf 'bw: 无法读取 Bitwarden AI 密钥。\n' >&2
    return 1
  fi
  unset session

  if [[ -z "$api_key" ]]; then
    printf 'bw: Bitwarden 条目缺少 AI Key 字段。\n' >&2
    unset api_key
    return 1
  fi

  export CZ_OPENAI_API_KEY="$api_key"
  unset api_key
  return 0
}
