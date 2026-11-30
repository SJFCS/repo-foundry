## bash 方案

```bash
_ssh_hosts_completions() {
    local cur="${COMP_WORDS[COMP_CWORD]}"
    COMPREPLY=( $(awk '/^Host / {for (i=2; i<=NF; i++) print $i}' ~/.ssh/config | grep "^$cur") )
}

complete -F _ssh_hosts_completions ssh
complete -F _ssh_hosts_completions scp
complete -F _ssh_hosts_completions sftp

connect-ssh() {
  local host=$(awk '/^Host / {for (i=2; i<=NF; i++) print $i}' ~/.ssh/config | fzf)
  [[ -n "$host" ]] && ssh "$host"
}

```

```bash
sudo pacman -S nerd-fonts

parse_git_branch() {
  git rev-parse --is-inside-work-tree &>/dev/null || return
  local branch
  branch=$(git symbolic-ref --short HEAD 2>/dev/null || git rev-parse --short HEAD 2>/dev/null)
  local status=""
  [[ -n $(git status --porcelain 2>/dev/null) ]] && status="*"
  echo -e " $branch$status"
}
parse_k8s_context() {
  command -v kubectl &>/dev/null || return
  local ctx ns
  ctx=$(kubectl config current-context 2>/dev/null) || return
  ns=$(kubectl config view --minify --output 'jsonpath={..namespace}' 2>/dev/null)
  ns=${ns:-default}
  echo -e "⎈ $ctx($ns)"
}
```

```bash
# 颜色定义
RED='\[\e[31m\]'
GREEN='\[\e[32m\]'
YELLOW='\[\e[33m\]'
BLUE='\[\e[34m\]'
MAGENTA='\[\e[35m\]'
CYAN='\[\e[36m\]'
RESET='\[\e[0m\]'

# Git 状态函数
function parse_git() {
  # 只有在 Git 仓库才显示
  if git rev-parse --is-inside-work-tree &>/dev/null; then
    local branch=$(git symbolic-ref --short HEAD 2>/dev/null || echo "(detached)")
    local status=$(git status --porcelain 2>/dev/null)
    local dirty=""
    local conflict=""

    # 判断冲突
    if echo "$status" | grep -q '^UU'; then
      conflict="${RED}⚔"  # 冲突图标
    fi

    # 判断改动但未提交
    if [ -n "$status" ]; then
      dirty="${YELLOW}*"
    fi

    echo "${MAGENTA}${branch}${conflict}${dirty}${RESET}"
  else
    echo ""
  fi
}

# Kubernetes 状态函数
function parse_k8s() {
  # 判断是否安装了 kubectl
  if command -v kubectl &>/dev/null; then
    local context=$(kubectl config current-context 2>/dev/null)
    if [ -n "$context" ]; then
      local ns=$(kubectl config view --minify --output 'jsonpath={..namespace}' 2>/dev/null)
      if [ -z "$ns" ]; then
        ns="default"
      fi
      echo "${CYAN}⛵${context}:${ns}${RESET}"
    else
      echo ""
    fi
  else
    echo ""
  fi
}

# 自定义提示符
function set_prompt() {
  local git_info=$(parse_git)
  local k8s_info=$(parse_k8s)

  PS1="${GREEN}\u@\h${RESET} "    # 用户@主机
  PS1+="${BLUE}\w${RESET} "      # 当前目录
  PS1+="$git_info "              # Git 状态
  PS1+="$k8s_info"               # K8s 状态
  PS1+="\n\$ "                  # 换行，显示 $

}

PROMPT_COMMAND=set_prompt
```
