# 解决 Bitwarden CLI 无法调用 Touch ID

## 结论

根因是 Bitwarden CLI 使用自己的 `Device-Identifier` 请求功能配置时，服务端返回：

```text
biometrics-sdk-ipc = false
```

因此 CLI 会静默跳过 Touch ID，直接回退到主密码输入。桌面端和浏览器插件使用不同的客户端身份，所以它们仍能正常使用指纹。

## 环境

| 项目              | 版本或状态                                                         |
| ----------------- | ------------------------------------------------------------------ |
| Bitwarden CLI     | `2026.11.0`                                                        |
| Bitwarden Desktop | `2026.11.0`                                                        |
| CLI 可执行文件    | `/opt/homebrew/bin/bw`                                             |
| Desktop 应用      | `/Applications/Bitwarden.app`                                      |
| CLI 状态文件      | `/Users/admin/Library/Application Support/Bitwarden CLI/data.json` |

### 2. 检查服务端配置返回

因此问题来自 Bitwarden 的灰度功能开关，不是本机缺少 Touch ID 能力。

开启这个能力

```bash
FILE="$HOME/Library/Application Support/Bitwarden CLI/data.json"
jq '."global_config_byServer"."https://api.bitwarden.com"."featureStates"."biometrics-sdk-ipc" = true' "$FILE" > "$FILE.tmp" && mv "$FILE.tmp" "$FILE"
```
