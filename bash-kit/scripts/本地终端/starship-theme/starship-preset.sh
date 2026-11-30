#!/usr/bin/env bash
#
# starship-preset.sh -- fzf live preview for Starship presets.
#
# Requirements: bash, starship, fzf
#               curl + jq (or git) for downloading presets

set -u

PROG=${0##*/}
STARSHIP_BIN=${STARSHIP_BIN:-starship}

XDG_CONFIG_HOME=${XDG_CONFIG_HOME:-$HOME/.config}
XDG_CACHE_HOME=${XDG_CACHE_HOME:-$HOME/.cache}

PRESET_HOME=${STARSHIP_PRESET_HOME:-$XDG_CONFIG_HOME/starship-preset}
OFFICIAL_DIR=$PRESET_HOME/official
THIRD_PARTY_DIR=$PRESET_HOME/third-party
CUSTOM_DIR=$PRESET_HOME/custom
SOURCE_FILE=${STARSHIP_PRESET_SOURCES:-$PRESET_HOME/sources.list}
CACHE_DIR=${STARSHIP_PRESET_CACHE_DIR:-$XDG_CACHE_HOME/starship-preset}
FIXTURE=${STARSHIP_PRESET_FIXTURE:-$CACHE_DIR/demo}
TARGET_CONFIG=${STARSHIP_CONFIG:-$XDG_CONFIG_HOME/starship.toml}
LOGICAL_PATH=${STARSHIP_PRESET_LOGICAL_PATH:-~/Projects/terminal}
PREVIEW_WINDOW=${STARSHIP_PRESET_WINDOW:-up:3:wrap}
PICKER_HEIGHT=${STARSHIP_PRESET_HEIGHT:-90%}
STATUS_CODE=${STARSHIP_PRESET_STATUS:-0}
CMD_DURATION=${STARSHIP_PRESET_DURATION:-4200}

# Format: source|owner/repo|ref|glob|license
# These are MIT-licensed upstream projects or MIT-licensed translations.
DEFAULT_SOURCES='
p10k|nicklambourne/starship-prompt-builder|main|data/presets-inspired/*.toml|MIT
catppuccin|catppuccin/starship|main|starship.toml|MIT
dracula|dracula/starship|master|starship.theme.toml|MIT
rose-pine|rose-pine/starship|main|*.toml|MIT
'

BUILTINS=
APPLY_TMP_CONFIG=
SYNC_TMPDIR=

die() {
    printf '%s: %s\n' "$PROG" "$*" >&2
    exit 1
}

warn() {
    printf '%s: %s\n' "$PROG" "$*" >&2
}

usage() {
    cat <<EOF
用法:
  $PROG                  打开 fzf，实时预览并应用预设
  $PROG list             列出可用预设
  $PROG sync [--quiet]   下载 Starship 官方预设和第三方源
  $PROG preview NAME     在终端中预览单个预设
  $PROG apply NAME       备份并应用预设
  $PROG import FILE|URL  导入单个 TOML
  $PROG sources [list]   查看第三方源清单
  $PROG sources add NAME REPO REF GLOB [LICENSE]
  $PROG sources path     显示用户源清单路径
  $PROG doctor           检查依赖和目录

常用环境变量:
  STARSHIP_CONFIG        目标配置文件（默认 ~/.config/starship.toml）
  STARSHIP_PRESET_HOME   下载的预设目录（默认 ~/.config/starship-preset）
  STARSHIP_PRESET_SOURCES 用户源清单（默认 $SOURCE_FILE）
  STARSHIP_PRESET_WINDOW fzf 预览窗口（默认 up:3:wrap）
  STARSHIP_PRESET_HEIGHT fzf 窗口高度（默认 90%）
  STARSHIP_PRESET_STATUS 预览中的上条命令状态码（默认 0）

快捷键:
  ↑/↓ 选择   Enter 应用并备份   Esc 取消
EOF
}

need_cmd() {
    command -v "$1" >/dev/null 2>&1 || die "找不到命令: $1"
}

valid_name() {
    case ${1:-} in
        ''|.*|*[!A-Za-z0-9._-]*) return 1 ;;
        *) return 0 ;;
    esac
}

script_path() {
    local src=${BASH_SOURCE[0]:-$0}
    case $src in
        */*)
            (cd -P "$(dirname "$src")" >/dev/null 2>&1 &&
                printf '%s/%s\n' "$(pwd)" "$(basename "$src")")
            ;;
        *)
            command -v "$src"
            ;;
    esac
}

load_builtins() {
    need_cmd "$STARSHIP_BIN"
    BUILTINS=$("$STARSHIP_BIN" preset --list 2>/dev/null) ||
        die "无法读取 Starship 内置预设"
}

is_builtin() {
    printf '%s\n' "$BUILTINS" | grep -Fxq -- "$1"
}

preset_file() {
    local name=$1 file candidate
    if [ -f "$CUSTOM_DIR/$name.toml" ]; then
        printf '%s\n' "$CUSTOM_DIR/$name.toml"
    elif [ -f "$THIRD_PARTY_DIR/$name.toml" ]; then
        printf '%s\n' "$THIRD_PARTY_DIR/$name.toml"
    elif [ -f "$OFFICIAL_DIR/$name.toml" ]; then
        printf '%s\n' "$OFFICIAL_DIR/$name.toml"
    elif is_builtin "$name"; then
        printf '%s\n' builtin
    else
        if [ -d "$THIRD_PARTY_DIR" ]; then
            for file in "$THIRD_PARTY_DIR"/*.toml; do
                [ -f "$file" ] || continue
                candidate=${file##*/}
                candidate=${candidate%.toml}
                if [ "$(third_party_display "$candidate")" = "$name" ]; then
                    printf '%s\n' "$file"
                    return 0
                fi
            done
        fi
        return 1
    fi
}

preset_source() {
    local name=$1
    if [ -f "$CUSTOM_DIR/$name.toml" ]; then
        printf '自定义'
    elif [ -f "$THIRD_PARTY_DIR/$name.toml" ]; then
        printf '第三方:%s' "$(third_party_source "$name")"
    elif [ -f "$OFFICIAL_DIR/$name.toml" ]; then
        printf '官方下载'
    else
        printf '内置'
    fi
}

third_party_source() {
    local name=$1
    case $name in
        *--*) printf '%s' "${name%%--*}" ;;
        *) printf 'third-party' ;;
    esac
}

third_party_display() {
    local name=$1 source display
    source=$(third_party_source "$name")
    case $name in
        *--*) display=${name#*--} ;;
        *) display=$name ;;
    esac
    case $display in
        starship|starship.theme|"$source") display=$source ;;
    esac
    printf '%s' "$display"
}

build_list() {
    local dir file name source display
    {
        if [ -d "$CUSTOM_DIR" ]; then
            for file in "$CUSTOM_DIR"/*.toml; do
                [ -f "$file" ] || continue
                name=${file##*/}
                name=${name%.toml}
                valid_name "$name" || continue
                printf '%s\t%-28s %s\n' "$name" "$name" "自定义"
            done
        fi

        if [ -d "$THIRD_PARTY_DIR" ]; then
            for file in "$THIRD_PARTY_DIR"/*.toml; do
                [ -f "$file" ] || continue
                name=${file##*/}
                name=${name%.toml}
                valid_name "$name" || continue
                [ -f "$CUSTOM_DIR/$name.toml" ] && continue
                source=$(third_party_source "$name")
                display=$(third_party_display "$name")
                printf '%s\t%-28s %s\n' "$name" "$display" "第三方:$source"
            done
        fi

        if [ -d "$OFFICIAL_DIR" ]; then
            for file in "$OFFICIAL_DIR"/*.toml; do
                [ -f "$file" ] || continue
                name=${file##*/}
                name=${name%.toml}
                valid_name "$name" || continue
                [ -f "$CUSTOM_DIR/$name.toml" ] && continue
                [ -f "$THIRD_PARTY_DIR/$name.toml" ] && continue
                printf '%s\t%-28s %s\n' "$name" "$name" "官方下载"
            done
        fi

        printf '%s\n' "$BUILTINS" |
            while IFS= read -r name; do
                [ -n "$name" ] || continue
                [ -f "$CUSTOM_DIR/$name.toml" ] && continue
                [ -f "$THIRD_PARTY_DIR/$name.toml" ] && continue
                [ -f "$OFFICIAL_DIR/$name.toml" ] && continue
                printf '%s\t%-28s %s\n' "$name" "$name" "内置"
            done
    } | sort
}

ensure_fixture() {
    local marker=$FIXTURE/.starship-preview-ready
    [ -f "$marker" ] && return 0

    mkdir -p "$FIXTURE/src" || return 1

    cat >"$FIXTURE/README.md" <<'EOF'
# Starship preview fixture

This directory exists only for rendering Starship modules.
EOF

    cat >"$FIXTURE/go.mod" <<'EOF'
module example.com/starship-preview

go 1.22
EOF

    cat >"$FIXTURE/main.go" <<'EOF'
package main

func main() {}
EOF

    cat >"$FIXTURE/package.json" <<'EOF'
{"name":"starship-preview-demo","version":"1.0.0"}
EOF

    cat >"$FIXTURE/Cargo.toml" <<'EOF'
[package]
name = "starship-preview-demo"
version = "0.1.0"
edition = "2021"
EOF

    cat >"$FIXTURE/src/main.rs" <<'EOF'
fn main() {}
EOF

    if command -v git >/dev/null 2>&1; then
        git -C "$FIXTURE" init -q 2>/dev/null || true
        git -C "$FIXTURE" symbolic-ref HEAD refs/heads/main 2>/dev/null || true
        git -C "$FIXTURE" add -A 2>/dev/null || true
        git -C "$FIXTURE" \
            -c user.name='Starship Preview' \
            -c user.email='preview@example.invalid' \
            commit -q -m 'preview fixture' 2>/dev/null || true

        if [ -d "$FIXTURE/.git" ]; then
            printf '\nlocal change for git_status preview\n' >>"$FIXTURE/README.md"
            printf 'untracked preview file\n' >"$FIXTURE/notes.txt"
        fi
    fi

    : >"$marker"
}

cleanup_paths() {
    local path
    for path in "$@"; do
        [ -n "$path" ] && rm -f -- "$path"
    done
}

preview_preset() {
    local name=${1:-}
    local config tmp_config='' err_file='' width term status duration rc
    local left_prompt right_prompt

    if ! valid_name "$name"; then
        printf '\033[31m无效的预设名\033[0m\n' >&2
        return 1
    fi

    config=$(preset_file "$name") || {
        printf '\033[31m未知预设: %s\033[0m\n' "$name" >&2
        return 1
    }

    if [ "$config" = builtin ]; then
        tmp_config=$(mktemp "${TMPDIR:-/tmp}/starship-preset.XXXXXX") ||
            return 1
        if ! "$STARSHIP_BIN" preset "$name" >"$tmp_config" 2>/dev/null; then
            cleanup_paths "$tmp_config"
            printf '\033[31m无法生成预设: %s\033[0m\n' "$name" >&2
            return 1
        fi
        config=$tmp_config
    fi

    ensure_fixture || true

    width=${FZF_PREVIEW_COLUMNS:-${COLUMNS:-100}}
    case $width in
        ''|*[!0-9]*) width=100 ;;
    esac
    if [ "$width" -gt 4 ]; then
        width=$((width - 2))
    else
        width=20
    fi

    term=${TERM:-}
    case $term in
        ''|dumb) term=xterm-256color ;;
    esac

    status=$STATUS_CODE
    case $status in
        ''|*[!0-9-]*) status=0 ;;
    esac

    duration=$CMD_DURATION
    case $duration in
        ''|*[!0-9]*) duration=4200 ;;
    esac

    err_file=$(mktemp "${TMPDIR:-/tmp}/starship-preset-err.XXXXXX") || {
        cleanup_paths "$tmp_config"
        return 1
    }

    left_prompt=$(env -u STARSHIP_SHELL -u STARSHIP_SESSION_KEY \
        "STARSHIP_CONFIG=$config" \
        "TERM=$term" \
        "$STARSHIP_BIN" prompt \
        --path "$FIXTURE" \
        --logical-path "$LOGICAL_PATH" \
        --terminal-width "$width" \
        --status "$status" \
        --cmd-duration "$duration" \
        --jobs 1 2>>"$err_file")
    rc=$?

    if [ "$rc" -ne 0 ]; then
        printf '\033[31mStarship 渲染失败 (exit %s)\033[0m\n' "$rc" >&2
        if [ -s "$err_file" ]; then
            sed -n '1,3p' "$err_file" | sed 's/^/  /' >&2
        fi
    else
        [ -n "$left_prompt" ] && printf '%s\n' "$left_prompt"

        right_prompt=$(env -u STARSHIP_SHELL -u STARSHIP_SESSION_KEY \
            "STARSHIP_CONFIG=$config" \
            "TERM=$term" \
            "$STARSHIP_BIN" prompt --right \
            --path "$FIXTURE" \
            --logical-path "$LOGICAL_PATH" \
            --terminal-width "$width" \
            --status "$status" \
            --cmd-duration "$duration" \
            --jobs 1 2>>"$err_file")
        if [ -n "$right_prompt" ]; then
            printf '\033[2mright:\033[0m %s\n' "$right_prompt"
        fi
    fi

    cleanup_paths "$tmp_config" "$err_file"
    return "$rc"
}

apply_preset() {
    local name=${1:-}
    local config tmp_config='' target backup tmp_target

    if ! valid_name "$name"; then
        die "无效的预设名: $name"
    fi

    load_builtins
    config=$(preset_file "$name") || die "未知预设: $name"

    if [ "$config" = builtin ]; then
        tmp_config=$(mktemp "${TMPDIR:-/tmp}/starship-preset.XXXXXX") ||
            die "无法创建临时文件"
        APPLY_TMP_CONFIG=$tmp_config
        trap 'cleanup_paths "$APPLY_TMP_CONFIG"' EXIT
        "$STARSHIP_BIN" preset "$name" >"$tmp_config" ||
            die "无法生成预设: $name"
        config=$tmp_config
    fi

    [ -s "$config" ] || die "预设内容为空: $name"

    target=$TARGET_CONFIG
    mkdir -p "$(dirname "$target")" || die "无法创建配置目录"

    backup=''
    if [ -e "$target" ] || [ -L "$target" ]; then
        backup=$target.bak.$(date +%Y%m%d-%H%M%S).$$
        cp -p "$target" "$backup" || die "备份失败: $backup"
    fi

    if [ -L "$target" ]; then
        cp "$config" "$target" || die "写入配置失败: $target"
    else
        tmp_target=$target.tmp.$$
        cp "$config" "$tmp_target" || {
            cleanup_paths "$tmp_target"
            die "写入临时配置失败"
        }
        chmod 0644 "$tmp_target" 2>/dev/null || true
        mv "$tmp_target" "$target" || {
            cleanup_paths "$tmp_target"
            die "替换配置失败: $target"
        }
    fi

    printf '已应用预设: %s\n' "$name"
    printf '配置文件: %s\n' "$target"
    if [ -n "$backup" ]; then
        printf '旧配置备份: %s\n' "$backup"
    fi
    printf '新提示符将在下一次命令后生效；如需立即刷新可执行 exec zsh。\n'
}

official_list_from_github() {
    local api=$1 json=$2 list_file=$3
    local curl_opts=(--fail --silent --show-error --location
        --retry 2 --connect-timeout 10)

    if [ -n "${GITHUB_TOKEN:-}" ]; then
        curl_opts+=(-H "Authorization: Bearer $GITHUB_TOKEN")
    elif [ -n "${GH_TOKEN:-}" ]; then
        curl_opts+=(-H "Authorization: Bearer $GH_TOKEN")
    fi

    curl "${curl_opts[@]}" \
        -H 'Accept: application/vnd.github+json' \
        -H 'User-Agent: starship-preset-shell' \
        "$api" -o "$json" 2>/dev/null || return 1

    if command -v jq >/dev/null 2>&1; then
        jq -r '
            .[]
            | select(.type == "file" and (.name | endswith(".toml")))
            | [.name, .download_url]
            | @tsv
        ' "$json" >"$list_file" 2>/dev/null || true
    fi

    [ -s "$list_file" ]
}

fallback_official_list() {
    local list_file=$1
    local name
    printf '%s\n' "$BUILTINS" |
        while IFS= read -r name; do
            [ -n "$name" ] || continue
            printf '%s.toml\thttps://raw.githubusercontent.com/starship/starship/main/docs/public/presets/toml/%s.toml\n' \
                "$name" "$name"
        done >"$list_file"
}

sync_official_presets() {
    local quiet=$1 tmpdir=$2
    local api='https://api.github.com/repos/starship/starship/contents/docs/public/presets/toml'
    local json list_file file url name dest part ok=0 fail=0
    local curl_opts=(--fail --silent --show-error --location
        --retry 2 --connect-timeout 10)

    need_cmd curl
    load_builtins
    mkdir -p "$OFFICIAL_DIR" || die "无法创建目录: $OFFICIAL_DIR"

    json=$tmpdir/official-index.json
    list_file=$tmpdir/official-list.tsv

    if ! official_list_from_github "$api" "$json" "$list_file"; then
        warn "GitHub 目录接口不可用，退回使用 starship preset --list"
        fallback_official_list "$list_file"
    fi

    [ -s "$list_file" ] || die "没有可下载的预设"

    [ -z "$quiet" ] && printf '下载 Starship 官方预设到: %s\n' "$OFFICIAL_DIR"

    while IFS=$'\t' read -r file url; do
        [ -n "${file:-}" ] || continue
        name=${file%.toml}

        if ! valid_name "$name" || [ -z "${url:-}" ]; then
            warn "跳过无效条目: ${file:-?}"
            fail=$((fail + 1))
            continue
        fi

        dest=$OFFICIAL_DIR/$file
        part=$tmpdir/official-$file.part

        if ! curl "${curl_opts[@]}" "$url" -o "$part"; then
            warn "下载失败: $name"
            fail=$((fail + 1))
            continue
        fi

        if [ ! -s "$part" ] || grep -qi '<!DOCTYPE html' "$part"; then
            warn "内容无效: $name"
            fail=$((fail + 1))
            rm -f "$part"
            continue
        fi

        mv "$part" "$dest" || {
            warn "写入失败: $dest"
            fail=$((fail + 1))
            continue
        }

        ok=$((ok + 1))
        [ -z "$quiet" ] && printf '  ↓ %s\n' "$name"
    done <"$list_file"

    printf '官方预设: %s 个成功, %s 个失败\n' "$ok" "$fail"
    [ "$ok" -gt 0 ] || return 1
}

list_sources() {
    if [ "${STARSHIP_PRESET_NO_DEFAULT_SOURCES:-0}" != "1" ]; then
        printf '%s\n' "$DEFAULT_SOURCES"
    fi
    if [ -f "$SOURCE_FILE" ]; then
        cat "$SOURCE_FILE"
    fi
}

sync_third_party() {
    local quiet=$1 tmpdir=$2
    local sources_file=$tmpdir/sources.list
    local tree_dir=$tmpdir/trees
    local source repo ref pattern license api json paths path base id dest url part
    local clone_dir fetch_mode
    local ok=0 fail=0 matched=0
    local curl_opts=(--fail --silent --show-error --location
        --retry 2 --connect-timeout 10)

    need_cmd curl

    mkdir -p "$THIRD_PARTY_DIR" "$tree_dir" ||
        die "无法创建第三方预设目录"

    list_sources | tr -d '\r' >"$sources_file"
    if [ ! -s "$sources_file" ]; then
        printf '第三方预设: 没有配置源\n'
        return 0
    fi

    if [ -n "${GITHUB_TOKEN:-}" ]; then
        curl_opts+=(-H "Authorization: Bearer $GITHUB_TOKEN")
    elif [ -n "${GH_TOKEN:-}" ]; then
        curl_opts+=(-H "Authorization: Bearer $GH_TOKEN")
    fi

    [ -z "$quiet" ] && printf '下载第三方预设到: %s\n' "$THIRD_PARTY_DIR"

    while IFS='|' read -r source repo ref pattern license; do
        case ${source:-} in
            ''|'#'*) continue ;;
        esac

        if ! valid_name "$source" || [ -z "${repo:-}" ] ||
            [ -z "${ref:-}" ] || [ -z "${pattern:-}" ]; then
            warn "跳过无效源: ${source:-?}"
            fail=$((fail + 1))
            continue
        fi

        case $repo in
            */*) ;;
            *)
                warn "跳过无效仓库: $repo"
                fail=$((fail + 1))
                continue
                ;;
        esac
        case $repo in
            *[!A-Za-z0-9._/-]*)
                warn "跳过含非法字符的仓库: $repo"
                fail=$((fail + 1))
                continue
                ;;
        esac
        case $ref in
            *[!A-Za-z0-9._/-]*)
                warn "跳过含非法字符的 ref: $ref"
                fail=$((fail + 1))
                continue
                ;;
        esac

        api="https://api.github.com/repos/$repo/git/trees/$ref?recursive=1"
        json="$tree_dir/$source.json"
        paths="$tree_dir/$source.paths"
        clone_dir="$tree_dir/clone-$source"
        fetch_mode=api

        [ -z "$quiet" ] && printf '  ← %s @ %s\n' "$repo" "$ref"

        if command -v jq >/dev/null 2>&1 &&
            curl "${curl_opts[@]}" \
                -H 'Accept: application/vnd.github+json' \
                -H 'User-Agent: starship-preset-shell' \
                "$api" -o "$json" 2>/dev/null &&
            jq -r '
                .tree[]?
                | select(.type == "blob")
                | .path
            ' "$json" >"$paths" 2>/dev/null &&
            [ -s "$paths" ]; then
            fetch_mode=api
        else
            if ! command -v git >/dev/null 2>&1; then
                warn "GitHub API 和 git 都不可用，无法读取: $repo"
                fail=$((fail + 1))
                continue
            fi

            [ -z "$quiet" ] &&
                printf '    · API 不可用，改用 git clone\n'
            rm -rf "$clone_dir"
            if ! GIT_TERMINAL_PROMPT=0 git clone --quiet --depth 1 \
                --single-branch --branch "$ref" \
                "https://github.com/$repo.git" "$clone_dir" 2>/dev/null; then
                warn "仓库克隆失败: $repo @ $ref"
                fail=$((fail + 1))
                continue
            fi

            (
                cd "$clone_dir" || exit 1
                find . -path './.git' -prune -o -type f -name '*.toml' -print
            ) | sed 's#^\./##' >"$paths"
            fetch_mode=clone
        fi

        matched=0
        while IFS= read -r path; do
            [ -n "$path" ] || continue
            [[ $path == $pattern ]] || continue
            case $path in
                *.toml) ;;
                *) continue ;;
            esac

            base=${path##*/}
            base=${base%.toml}
            [ -n "$base" ] || continue

            id="${source}--${base}"
            if ! valid_name "$id"; then
                warn "跳过非法预设名: $id"
                fail=$((fail + 1))
                continue
            fi

            dest=$THIRD_PARTY_DIR/$id.toml
            url="https://raw.githubusercontent.com/$repo/$ref/$path"
            part=$tmpdir/third-party-$id.toml.part

            if [ "$fetch_mode" = "clone" ]; then
                cp "$clone_dir/$path" "$part" 2>/dev/null || {
                    warn "读取失败: $id"
                    fail=$((fail + 1))
                    continue
                }
            elif ! curl "${curl_opts[@]}" "$url" -o "$part"; then
                warn "下载失败: $id"
                fail=$((fail + 1))
                continue
            fi

            if [ ! -s "$part" ] || grep -qi '<!DOCTYPE html' "$part"; then
                warn "内容无效: $id"
                fail=$((fail + 1))
                rm -f "$part"
                continue
            fi

            mv "$part" "$dest" || {
                warn "写入失败: $dest"
                fail=$((fail + 1))
                continue
            }

            matched=$((matched + 1))
            ok=$((ok + 1))
            [ -z "$quiet" ] && printf '    ↓ %s\n' "$id"
        done <"$paths"

        if [ "$matched" -eq 0 ]; then
            warn "源 $source 没有匹配到文件: $pattern"
            fail=$((fail + 1))
        fi
    done <"$sources_file"

    printf '第三方预设: %s 个成功, %s 个失败\n' "$ok" "$fail"
    [ "$ok" -gt 0 ] || return 1
}

sync_presets() {
    local quiet=${1:-} tmpdir rc=0

    if [ -n "$quiet" ] && [ "$quiet" != "--quiet" ]; then
        die "未知参数: $quiet"
    fi

    tmpdir=$(mktemp -d "${TMPDIR:-/tmp}/starship-preset-sync.XXXXXX") ||
        die "无法创建临时目录"
    SYNC_TMPDIR=$tmpdir
    trap 'rm -rf "$SYNC_TMPDIR"' EXIT

    sync_official_presets "$quiet" "$tmpdir" || rc=1
    sync_third_party "$quiet" "$tmpdir" || rc=1
    return "$rc"
}

cmd_list() {
    load_builtins
    build_list | awk -F '\t' '{ printf "%-38s %s\n", $1, $2 }'
}

cmd_pick() {
    local apply=1 selected name self preview_cmd list

    while [ $# -gt 0 ]; do
        case $1 in
            --no-apply) apply=0 ;;
            -h|--help)
                usage
                return 0
                ;;
            *) die "未知参数: $1" ;;
        esac
        shift
    done

    need_cmd "$STARSHIP_BIN"
    need_cmd fzf
    load_builtins
    ensure_fixture || warn "无法创建演示目录，预览可能不含 Git 信息"

    list=$(build_list)
    [ -n "$list" ] || die "没有可用预设"

    self=$(script_path)
    [ -n "$self" ] || die "无法定位脚本自身路径"
    preview_cmd="$(printf '%q' "$self") __preview {1}"

    selected=$(
        printf '%s\n' "$list" |
            fzf \
                --height="$PICKER_HEIGHT" \
                --min-height=12 \
                --layout=reverse \
                --cycle \
                --no-multi \
                --ansi \
                --border=rounded \
                --border-label=' Starship 预设 ' \
                --preview-label=' 实时预览 ' \
                --info=inline-right \
                --prompt='Starship ❯ ' \
                --pointer='▶' \
                --marker='✓' \
                --header='↑↓ 选择   Enter 应用并备份   Esc 取消' \
                --delimiter=$'\t' \
                --with-nth=2 \
                --preview="$preview_cmd" \
                --preview-window="$PREVIEW_WINDOW"
    )
    local rc=$?

    if [ "$rc" -eq 1 ] || [ "$rc" -eq 130 ] || [ "$rc" -eq 2 ]; then
        return 0
    fi
    [ "$rc" -eq 0 ] || die "fzf 退出异常 (exit $rc)"
    [ -n "$selected" ] || return 0

    name=${selected%%$'\t'*}
    if [ "$apply" -eq 1 ]; then
        apply_preset "$name"
    else
        printf '%s\n' "$name"
    fi
}

cmd_preview() {
    [ $# -ge 1 ] || die "用法: $PROG preview NAME"
    load_builtins
    preview_preset "$1"
}

cmd_apply() {
    [ $# -ge 1 ] || die "用法: $PROG apply NAME"
    apply_preset "$1"
}

cmd_import() {
    local src=${1:-} name=${2:-} source='' tmp='' target
    local curl_opts=(--fail --silent --show-error --location
        --retry 2 --connect-timeout 10)

    [ -n "$src" ] || die "用法: $PROG import FILE|URL [NAME]"

    case $src in
        https://github.com/*/blob/*)
            local rest=${src#https://github.com/}
            local owner=${rest%%/*}
            rest=${rest#*/}
            local repo=${rest%%/*}
            rest=${rest#*/}
            if [ "${rest%%/*}" = "blob" ]; then
                rest=${rest#*/}
            fi
            local ref=${rest%%/*}
            local path=${rest#*/}
            src="https://raw.githubusercontent.com/$owner/$repo/$ref/$path"
            ;;
    esac

    if [ -z "$name" ]; then
        name=${src##*/}
        name=${name%%\?*}
        name=${name%%#*}
        name=${name%.toml}
    fi

    if ! valid_name "$name"; then
        die "无效的预设名: $name"
    fi

    mkdir -p "$CUSTOM_DIR" || die "无法创建目录: $CUSTOM_DIR"
    target=$CUSTOM_DIR/$name.toml
    [ -e "$target" ] && die "预设已存在: $name（换一个 NAME 或先删除旧文件）"

    case $src in
        http://*|https://*)
            need_cmd curl
            tmp=$(mktemp "${TMPDIR:-/tmp}/starship-import.XXXXXX") ||
                die "无法创建临时文件"
            APPLY_TMP_CONFIG=$tmp
            trap 'cleanup_paths "$APPLY_TMP_CONFIG"' EXIT
            curl "${curl_opts[@]}" "$src" -o "$tmp" ||
                die "下载失败: $src"
            source=$tmp
            ;;
        -)
            tmp=$(mktemp "${TMPDIR:-/tmp}/starship-import.XXXXXX") ||
                die "无法创建临时文件"
            APPLY_TMP_CONFIG=$tmp
            trap 'cleanup_paths "$APPLY_TMP_CONFIG"' EXIT
            cat >"$tmp" || die "读取标准输入失败"
            source=$tmp
            ;;
        *)
            [ -f "$src" ] || die "文件不存在: $src"
            source=$src
            ;;
    esac

    if [ ! -s "$source" ] || grep -qi '<!DOCTYPE html' "$source"; then
        die "导入内容无效: $src"
    fi

    cp "$source" "$target" || die "写入失败: $target"
    chmod 0644 "$target" 2>/dev/null || true

    printf '已导入预设: %s\n' "$name"
    printf '文件: %s\n' "$target"
    printf '现在可执行: %s preview %s\n' "$PROG" "$name"
}

cmd_sources() {
    local action=${1:-list} source repo ref pattern license
    [ $# -gt 0 ] && shift

    case $action in
        list)
            printf '内置第三方源:\n'
            printf '%s\n' "$DEFAULT_SOURCES" |
                while IFS='|' read -r source repo ref pattern license; do
                    case ${source:-} in ''|'#'*) continue ;; esac
                    printf '  %-12s %-46s %-7s %s\n' \
                        "$source" "https://github.com/$repo" "$ref" "$pattern"
                done

            printf '\n用户源清单: %s\n' "$SOURCE_FILE"
            if [ -f "$SOURCE_FILE" ]; then
                while IFS='|' read -r source repo ref pattern license; do
                    case ${source:-} in ''|'#'*) continue ;; esac
                    printf '  %-12s %-46s %-7s %s\n' \
                        "$source" "https://github.com/$repo" "$ref" "$pattern"
                done <"$SOURCE_FILE"
            else
                printf '  （不存在；可用 sources add 创建）\n'
            fi
            ;;
        path)
            printf '%s\n' "$SOURCE_FILE"
            ;;
        add)
            [ $# -ge 4 ] ||
                die "用法: $PROG sources add NAME OWNER/REPO REF GLOB [LICENSE]"
            source=$1
            repo=$2
            ref=$3
            pattern=$4
            license=${5:-unknown}
            valid_name "$source" || die "无效的源名称: $source"
            case $repo in
                */*) ;;
                *) die "仓库格式应为 OWNER/REPO" ;;
            esac
            mkdir -p "$(dirname "$SOURCE_FILE")" || die "无法创建源清单目录"
            if [ ! -f "$SOURCE_FILE" ]; then
                printf '%s\n' \
                    '# source|owner/repo|ref|glob|license' \
                    >"$SOURCE_FILE"
            fi
            printf '%s|%s|%s|%s|%s\n' \
                "$source" "$repo" "$ref" "$pattern" "$license" \
                >>"$SOURCE_FILE"
            printf '已添加源: %s -> https://github.com/%s\n' "$source" "$repo"
            printf '运行 %s sync 同步。\n' "$PROG"
            ;;
        *)
            die "用法: $PROG sources [list|path|add NAME REPO REF GLOB [LICENSE]]"
            ;;
    esac
}

cmd_doctor() {
    printf 'starship: '
    if command -v "$STARSHIP_BIN" >/dev/null 2>&1; then
        "$STARSHIP_BIN" --version | head -n 1
    else
        printf '未安装\n'
    fi

    printf 'fzf: '
    if command -v fzf >/dev/null 2>&1; then
        fzf --version | head -n 1
    else
        printf '未安装\n'
    fi

    printf 'curl: '
    command -v curl >/dev/null 2>&1 && printf '%s\n' "$(command -v curl)" ||
        printf '未安装\n'

    printf 'jq: '
    command -v jq >/dev/null 2>&1 && printf '%s\n' "$(command -v jq)" ||
        printf '未安装（第三方源改用 git clone 回退）\n'

    printf '预设目录: %s\n' "$PRESET_HOME"
    printf '缓存目录: %s\n' "$CACHE_DIR"
    printf '目标配置: %s\n' "$TARGET_CONFIG"
    printf '第三方源清单: %s\n' "$SOURCE_FILE"

    if [ -d "$OFFICIAL_DIR" ]; then
        printf '官方预设: %s 个\n' \
            "$(find "$OFFICIAL_DIR" -maxdepth 1 -name '*.toml' 2>/dev/null | wc -l | tr -d ' ')"
    else
        printf '官方预设: 0 个\n'
    fi

    if [ -d "$THIRD_PARTY_DIR" ]; then
        printf '第三方预设: %s 个\n' \
            "$(find "$THIRD_PARTY_DIR" -maxdepth 1 -name '*.toml' 2>/dev/null | wc -l | tr -d ' ')"
    else
        printf '第三方预设: 0 个\n'
    fi
}

main() {
    local cmd=${1:-pick}
    [ $# -gt 0 ] && shift

    case $cmd in
        pick) cmd_pick "$@" ;;
        list) cmd_list "$@" ;;
        sync) sync_presets "${1:-}" ;;
        preview|__preview) cmd_preview "$@" ;;
        apply) cmd_apply "$@" ;;
        import) cmd_import "$@" ;;
        sources) cmd_sources "$@" ;;
        doctor) cmd_doctor "$@" ;;
        -h|--help|help) usage ;;
        *) die "未知命令: $cmd（使用 --help 查看用法）" ;;
    esac
}

main "$@"
