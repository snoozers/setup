#!/bin/zsh
#
# ファイル名: profile-common.zsh
# 説明: 私用の設定を入れる側（profile.zsh）と確かめる側（check.zsh）で、同じ判定を使うための定義
# 依存: func.zsh, private/
# 実行: 他のスクリプトから source される

source "$SETUP_DIR/bin/func.zsh"

# AI が使う GitHub アカウントと、人のアカウント（コミットの作者）
AI_LOGIN="snoozers-agent"
HUMAN_LOGIN="snoozers"

PRIVATE_DIR="$SETUP_DIR/private"
MCP_JSON="$PRIVATE_DIR/mcp.json"
SKILLS_DIR="$HOME/agent-skills"

# 私用の設定を読み込む行。profile.zsh が書き、check.zsh が探す
GITCONFIG_LINE="	path = $PRIVATE_DIR/gitconfig"
ZSHRC_LINE="source \"$PRIVATE_DIR/zshrc_local.zsh\""

CMUX_STATE_SRC="$HOME/dotfiles/claude/cmux-state"
CMUX_STATE_LINK="$HOME/.claude/skills/cmux-state"

# 私用でだけ使うコマンド（コマンド名:Homebrew のパッケージ名）
# uvx は MCP の aws-mcp、fnm は npx（MCP の drawio）に使う
PRIVATE_TOOLS=(gh:gh aws:awscli uvx:uv fnm:fnm)

# ファイルに、まったく同じ行があるか
has_line() {
    [ -f "$1" ] && grep -qxF -- "$2" "$1"
}

# 引数1: リンク、引数2: リンク先
is_link_to() {
    [ -L "$1" ] && [ "$(readlink "$1")" = "$2" ]
}

# PROFILE は、コマンドラインで private か work を指定したときだけ受け付ける
# （環境変数に残った値で、気づかずに私用の設定が入るのを防ぐ）。引数: make のターゲット名
require_profile() {
    [ "$PROFILE_ORIGIN" = "command line" ] && [[ "$PROFILE" == (private|work) ]] && return
    echo "✖ 私用か会社用かを指定してください。何も変更していません"
    echo "→ 私用の PC: make $1 PROFILE=private"
    echo "→ 会社の PC: make $1 PROFILE=work"
    exit 2
}

# gh のログインの状態を GH_JSON に読み込む。読めなければ空にする（「未ログイン」と混ぜない）
load_gh() {
    GH_JSON='{"hosts":{}}'
    has gh || return 0
    GH_JSON="$(gh auth status --json hosts 2>/dev/null | jq -ce 'select(.hosts | type == "object")' 2>/dev/null)"
}

# gh の状態: none（未ログイン）/ ok / expired（入り直しが要る）/ unknown（調べられない）
gh_state() {
    [ -n "$GH_JSON" ] || { echo unknown; return }
    jq -r '
        [.hosts["github.com"][]? | select(.active)][0] as $a
        | if $a == null then "none"
          elif $a.state == "success" then "ok"
          elif ($a.error // "" | test("401")) then "expired"
          else "unknown" end' <<< "$GH_JSON"
}

# gh に保存されているアカウント。引数に active を渡すと、使用中のものだけ
gh_logins() {
    jq -r --arg only "$1" '.hosts["github.com"][]? | select($only == "" or .active) | .login' <<< "$GH_JSON"
}

# git が github.com で使うアカウント名（パスワードの行は捨てる）
git_login() {
    printf 'protocol=https\nhost=github.com\n\n' \
        | GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=/usr/bin/false SSH_ASKPASS=/usr/bin/false git credential fill 2>/dev/null \
        | sed -n 's/^username=//p'
}

# Node.js の既定の版があるか（fnm を動かすとフォルダーができるので、ファイルを見る）
has_node_default() {
    local dir
    for dir in "$FNM_DIR" "${XDG_DATA_HOME:-$HOME/.local/share}/fnm" "$HOME/Library/Application Support/fnm" "$HOME/.fnm"; do
        [ -n "$dir" ] && [ -e "$dir/aliases/default" ] && return
    done
    return 1
}

# 自作の skill が、1 つ以上あって、すべてリンクされているか
skills_linked() {
    local -a skills=("$SKILLS_DIR"/*/SKILL.md(N:h))
    local skill
    (( $#skills )) || return
    for skill in $skills; do
        is_link_to "$HOME/.claude/skills/${skill:t}" "$skill" || return
    done
}
