#!/bin/zsh
#
# ファイル名: profile.zsh
# 説明: 私用 PC だけに入れる設定を入れる。work では何も変更しない。
#       人の操作が要るところで止まり、もう一度実行すると続きから進む
# 依存: func.zsh, private/
# 実行: make profile PROFILE=private|work / make profile-dry-run PROFILE=private|work
# 終了コード: 0=済み・人の番 / 1=失敗・危険 / 2=PROFILE の指定が正しくない

if [ -z "$SETUP_DIR" ]; then
    echo "Error: このスクリプトは直接実行できません。"
    echo "Usage: make profile PROFILE=private|work"
    exit 1
fi

source "$SETUP_DIR/bin/func.zsh"

# AI が使う GitHub アカウントと、人のアカウント（コミットの作者）
AI_LOGIN="snoozers-agent"
HUMAN_LOGIN="snoozers"

PRIVATE_DIR="$SETUP_DIR/private"
MCP_JSON="$PRIVATE_DIR/mcp.json"
SKILLS_DIR="$HOME/agent-skills"

# 私用でだけ使うコマンド（コマンド名:Homebrew のパッケージ名）
# uvx は MCP の aws-mcp、fnm は npx（MCP の drawio）に使う
PRIVATE_TOOLS=(gh:gh aws:awscli uvx:uv fnm:fnm)

declare -i FAILED=0 PLANNED=0

# 済んだことを表示する（dry-run で予定が残っているときは出さない）
ok() {
    (( PLANNED )) || echo "✔ $1"
    PLANNED=0
}
bad() { echo "✖ $1"; FAILED+=1 }
next() { echo "→ $1" }

# 続けられないので、ここで終わる。引数: 次にすること
stop() { next "$1"; exit 1 }

# 変更を 1 つ行う（dry-run では予定だけを表示する）
# 引数1: 表示する説明、引数2以降: 実行するコマンド
run() {
    local label=$1
    shift
    if [ "$DRY_RUN" = true ]; then
        echo "  [DRY-RUN] 予定: $label"
        PLANNED=1
    elif "$@"; then
        echo "  変更: $label"
    else
        bad "失敗: $label"
        return 1
    fi
}

# ファイルに、まったく同じ行があるか
has_line() {
    [ -f "$1" ] && grep -qxF -- "$2" "$1"
}

# ファイルの末尾に追記する（末尾に改行がなければ補う）
append() {
    if [ -s "$1" ] && [ -n "$(tail -c 1 "$1")" ]; then
        printf '\n' >> "$1" || return 1
    fi
    printf '%s\n' "$2" >> "$1"
}

# PROFILE は、コマンドラインで private か work を指定したときだけ受け付ける
# （環境変数に残った値で、気づかずに私用の設定が入るのを防ぐ）
require_profile() {
    [ "$PROFILE_ORIGIN" = "command line" ] && [[ "$PROFILE" == (private|work) ]] && return
    local target=profile
    [ "$DRY_RUN" = true ] && target=profile-dry-run
    echo "✖ 私用か会社用かを指定してください。何も変更していません"
    next "私用の PC: make $target PROFILE=private"
    next "会社の PC: make $target PROFILE=work"
    exit 2
}

# gh の状態: none（未ログイン）/ ok / expired（入り直しが要る）/ unknown（調べられない）
gh_state() {
    has gh || { echo none; return }
    gh auth status --json hosts 2>/dev/null | jq -r '
        [.hosts["github.com"][]? | select(.active)][0] as $a
        | if $a == null then "none"
          elif $a.state == "success" then "ok"
          elif ($a.error // "" | test("401")) then "expired"
          else "unknown" end' 2>/dev/null || echo unknown
}

# gh に保存されているアカウント。引数に active を渡すと、使用中のものだけ
gh_logins() {
    has gh || return
    gh auth status --json hosts 2>/dev/null \
        | jq -r --arg only "$1" '.hosts["github.com"][]? | select($only == "" or .active) | .login' 2>/dev/null
}

# git が github.com で使うアカウント名（パスワードの行は捨てる）
git_login() {
    printf 'protocol=https\nhost=github.com\n\n' \
        | GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=/usr/bin/false SSH_ASKPASS=/usr/bin/false git credential fill 2>/dev/null \
        | sed -n 's/^username=//p'
}

# 人の認証があると、AI が承認やマージをできてしまう。何かを入れる前に止める
check_danger() {
    local name
    for name in GH_TOKEN GITHUB_TOKEN GITHUB_PAT; do
        if printenv "$name" >/dev/null; then
            echo "✖ 環境変数 $name があります（値は表示しません）。何も入れずに止めました"
            echo "  AI が、このトークンの権限で動いてしまいます"
            stop "~/.zshrc_local などから $name の行を消し、新しいターミナルで make profile PROFILE=private"
        fi
    done
    if gh_logins | grep -qxF "$HUMAN_LOGIN"; then
        echo "✖ gh に人のアカウント（$HUMAN_LOGIN）があります。何も入れずに止めました"
        echo "  この PC に人の認証を置くと、AI が承認やマージをできてしまいます"
        stop "gh auth logout --hostname github.com --user $HUMAN_LOGIN のあと、もう一度 make profile PROFILE=private"
    fi
    if [ "$(git_login)" = "$HUMAN_LOGIN" ]; then
        echo "✖ git が人のアカウント（$HUMAN_LOGIN）を使っています。何も入れずに止めました"
        stop "キーチェーンアクセスで github.com の項目を消し、もう一度 make profile PROFILE=private"
    fi
}

setup_tools() {
    local tool cmd pkg
    local -i before=$FAILED
    for tool in $PRIVATE_TOOLS; do
        cmd=${tool%%:*} pkg=${tool#*:}
        has "$cmd" || run "brew install $pkg" brew install --quiet "$pkg"
    done
    if has fnm && ! fnm default >/dev/null 2>&1; then
        run "Node.js（fnm install --lts）" fnm install --lts
    elif ! has fnm && [ "$DRY_RUN" = true ]; then
        echo "  [DRY-RUN] 予定: Node.js（fnm install --lts）"
        PLANNED=1
    fi
    [ $FAILED -eq $before ] && ok "コマンド（gh、awscli、uv、fnm）と Node.js"
}

setup_git() {
    local line="	path = $PRIVATE_DIR/gitconfig"
    has_line "$HOME/.gitconfig" "$line" \
        || run "~/.gitconfig から private/gitconfig を読み込む" append "$HOME/.gitconfig" "[include]
$line" || return
    ok "git の作者と、SSH の URL の読み替え"
}

setup_shell() {
    local line="source \"$PRIVATE_DIR/zshrc_local.zsh\""
    has_line "$HOME/.zshrc_local" "$line" \
        || run "~/.zshrc_local から private/zshrc_local.zsh を読み込む" append "$HOME/.zshrc_local" "$line" || return
    ok "シェルの設定（Claude Code の私用のプラグイン設定、fnm）"
}

setup_mcp() {
    if ! has claude; then
        bad "claude がないので、MCP を登録できません"
        next "make install のあと、もう一度 make profile PROFILE=private"
        return
    fi
    local name
    local -i before=$FAILED
    for name in ${(f)"$(jq -r 'keys[]' "$MCP_JSON")"}; do
        # 登録済みのものは、中身が違っても上書きしない
        jq -e --arg n "$name" '.mcpServers[$n]' "$HOME/.claude.json" >/dev/null 2>&1 \
            || run "MCP の $name を登録" claude mcp add-json --scope user "$name" "$(jq -c --arg n "$name" '.[$n]' "$MCP_JSON")"
    done
    [ $FAILED -eq $before ] && ok "Claude Code の MCP"
}

link() {
    mkdir -p "${2:h}" && ln -s "$1" "$2"
}

setup_cmux_state() {
    local src="$HOME/dotfiles/claude/cmux-state" dest="$HOME/.claude/skills/cmux-state"
    if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
        :
    elif [ -e "$dest" ] || [ -L "$dest" ]; then
        bad "~/.claude/skills/cmux-state に、別のものがあります"
        next "中を見て、要らなければ消してから、もう一度 make profile PROFILE=private"
        return
    elif [ ! -d "$src" ]; then
        bad "~/dotfiles/claude/cmux-state がありません"
        next "dotfiles を ~/dotfiles に clone してから、もう一度 make profile PROFILE=private"
        return
    else
        run "~/.claude/skills/cmux-state をリンク" link "$src" "$dest" || return
    fi
    ok "cmux の入力待ち表示"
}

# GitHub に AI 用のアカウントで入っているかを見る。入っていなければ、案内して終わる
require_github() {
    local state="$(gh_state)" login="$(gh_logins active)"
    if [ "$state" = ok ] && [ "$login" != "$AI_LOGIN" ]; then
        bad "gh が $AI_LOGIN ではなく $login でログインしています。clone せずに止めました"
        stop "gh auth logout --hostname github.com --user $login のあと、もう一度 make profile PROFILE=private"
    elif [ "$state" = unknown ]; then
        bad "GitHub の状態を調べられませんでした"
        stop "ネットワークと gh auth status を確かめて、もう一度 make profile PROFILE=private"
    elif [ "$state" != ok ]; then
        if [ "$DRY_RUN" = true ]; then
            echo "  [DRY-RUN] ここで止まり、GitHub へのログインを案内します"
            return
        fi
        echo ""
        [ $FAILED -eq 0 ] || echo "✖ 上の $FAILED 件が失敗しています。ログインのあと、もう一度実行すると、そこもやり直します"
        echo "ここからは、あなたの番です: GitHub に AI 用のアカウント（$AI_LOGIN）でログインする"
        echo "  1. ブラウザで、AI 用のプロファイルの窓を手前に出す"
        echo "  2. 次を打つ"
        echo "     gh auth login --hostname github.com --git-protocol https --web --scopes workflow"
        echo "  3. 開いた画面のアカウントが $AI_LOGIN なのを見て、承認する"
        echo "     違っていたら承認せず、https://github.com/login/device を AI 用のプロファイルで開く"
        next "終わったら、もう一度 make profile PROFILE=private（続きから進みます）"
        [ $FAILED -eq 0 ]
        exit
    fi

    if [ "$(git_login)" != "$AI_LOGIN" ]; then
        run "git の認証を gh につなぐ（gh auth setup-git）" gh auth setup-git --hostname github.com || return
        if [ "$DRY_RUN" != true ] && [ "$(git_login)" != "$AI_LOGIN" ]; then
            bad "git が $AI_LOGIN を使うようになりませんでした"
            stop "gh auth status を確かめて、もう一度 make profile PROFILE=private"
        fi
    fi
    ok "GitHub（$AI_LOGIN）"
}

# 引数1: owner/repo、引数2: clone 先
clone_repo() {
    local label="${2/#$HOME/~}"
    if [ ! -e "$2" ]; then
        run "$1 を $label に clone" gh repo clone "$1" "$2" -- --quiet && ok "$label" && return
        next "$AI_LOGIN が招待されているか、ネットワークを確かめて、もう一度 make profile PROFILE=private"
        return 1
    elif git -C "$2" rev-parse HEAD >/dev/null 2>&1; then
        ok "$label"
    else
        bad "$label は、clone が途中で止まったか、git のリポジトリではありません"
        next "中を見て、要らなければ消してから、もう一度 make profile PROFILE=private"
        return 1
    fi
}

# 自作の skill のリンク。済んでいれば setup.sh を動かさない
# （あとから変わったスクリプトが、ふだんの make profile で動くのを防ぐ）
setup_skills() {
    local -a linked=("$HOME"/.claude/skills/*(N@))
    local target
    for target in $linked; do
        [[ "$(readlink "$target")" == "$SKILLS_DIR"/* ]] && { ok "自作の skill"; return }
    done
    if [ "$DRY_RUN" = true ]; then
        echo "  [DRY-RUN] 予定: ~/agent-skills/setup.sh で skill をリンク"
        return
    fi
    echo "  実行: ~/agent-skills/setup.sh（$(git -C "$SKILLS_DIR" log -1 --format='%h %cs')）"
    if bash "$SKILLS_DIR/setup.sh" | sed 's/^/  /' && [ ${pipestatus[1]} -eq 0 ]; then
        ok "自作の skill"
    else
        bad "~/agent-skills/setup.sh が失敗しました"
        next "上の表示を確かめて、もう一度 make profile PROFILE=private"
    fi
}

require_profile
if [ "$PROFILE" = work ]; then
    ok "会社用です。私用の設定は入れません。何も変更していません"
    exit 0
fi

echo "私用の設定を入れます$([ "$DRY_RUN" = true ] && echo '（dry-run: 予定だけを表示し、何も変更しません）')"
if ! has jq || ! has brew; then
    bad "brew か jq が見つかりません"
    stop "先に make install を終わらせ、新しいターミナルで make profile PROFILE=private"
fi

check_danger
setup_tools
setup_git
setup_shell
setup_mcp
setup_cmux_state
require_github
clone_repo snoozers/external-brain "$HOME/external-brain"
clone_repo snoozers/agent-skills "$SKILLS_DIR" && setup_skills

echo ""
if [ $FAILED -gt 0 ]; then
    echo "✖ $FAILED 件が失敗しました。ほかは入っています"
    stop "上の → を行ってから、もう一度 make profile PROFILE=private"
elif [ "$DRY_RUN" = true ]; then
    next "入れるときは make profile PROFILE=private"
else
    ok "私用の設定が入りました"
    next "新しいターミナルを開くと、すべての設定が効きます"
fi
