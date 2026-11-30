export PS1=$'\\[\E[1m\E[34m\\]┌─[\\[\E[1m\E[33m\\]\D{%H:%M.%S}\\[\E[1m\E[34m\\]] \\[\E[1m\E[32m\\]\\u@\h \\[\E[1m\E[35m\\]\\w\\[\E[1m\E[34m\\]]\n\\[\E[1m\E[34m\\]└──○ \\[\E[1m\E[31m\\]生产环境 \\[\E[1m\E[34m\\]\\$\\[\E[0;10m\\] '



prompt_k8s(){
  local ctx
  ctx=$(kubectl config current-context 2>/dev/null)
  if [[ -n "$ctx" ]]; then
    # 简单映射一下生产环境
    if [[ "$ctx" == *"prod"* ]]; then
      echo -e "\e[1;31m[$ctx]\e[0m "
    else
      echo -e "\e[1;33m[$ctx]\e[0m "
    fi
  fi
}


brew install kube-ps1
source /path/to/kube-ps1.sh   # 替换为实际路径，如 /opt/homebrew/share/kube-ps1.sh
PROMPT="$PROMPT"'$(kube_ps1) '
KUBE_PS1_CONTEXT_COLOR="yellow"
KUBE_PS1_CONTEXT_BOLD=true
KUBE_PS1_NS_COLOR="cyan"
# 在 source kube-ps1.sh 之后定义
_kube_ps1_custom() {
  local raw=$(_kube_ps1_get_context)
  # 简单替换，根据你的实际 context 名调整
  raw=${raw/production-cluster/生产环境}
  raw=${raw/test-cluster/测试环境}
  # 输出（这里简化了，实际需要保留 kube-ps1 的格式和颜色）
  echo "$raw"
}



startship

[kubernetes]
disabled = false
# 可以自定义显示格式，例如：⎈ 生产环境 (namespace)
format = '[$symbol $context( \($namespace\))]($style)'

# 匹配生产环境（假设你的 context 名包含 prod 或 production）
[[kubernetes.contexts]]
context_pattern = ".*prod.*"
context_alias = "生产环境"
style = "bold red"
symbol = "🔥 "

# 匹配测试环境
[[kubernetes.contexts]]
context_pattern = ".*test.*"
context_alias = "测试环境"
style = "green"
symbol = "🧪 "

https://github.com/jonmosco/kube-ps1