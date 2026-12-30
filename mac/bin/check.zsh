#!/bin/zsh
#
# ファイル名: check.zsh
# 説明: この PC の状態を見て、次にやることを 1 つ出す。何も変更しない。認証や環境変数の値は表示しない
#       private: 私用の設定がそろっているか / work: 私用の設定が混ざっていないか
# 依存: profile-common.zsh, brew-packages.json
# 実行: make check PROFILE=private|work
# 終了コード: 0=そろっている・人の番 / 1=危険・調べられないものがある / 2=PROFILE の指定が正しくない

if [ -z "$SETUP_DIR" ]; then
    echo "Error: このスクリプトは直接実行できません。"
    echo "Usage: make check PROFILE=private|work"
    exit 1
fi

source "$SETUP_DIR/bin/profile-common.zsh"

# テストから差し替えられるようにする
BREW_BIN="${BREW_BIN:-/opt/homebrew/bin/brew}"
APPS_DIR="${APPS_DIR:-/Applications}"

# 呼び出し元の git の指定を引き継がない。gh と brew に、更新の確認や利用状況の記録をさせない
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR
export GIT_OPTIONAL_LOCKS=0 GH_NO_UPDATE_NOTIFIER=1 GH_TELEMETRY=false HOMEBREW_NO_AUTO_UPDATE=1

# 会社の PC で、私用のリポジトリを探さない場所（macOS が許可を求めるため）
SKIP_DIRS='Applications|Desktop|Documents|Downloads|Library|Movies|Music|Pictures|Public'

CLAUDE_JSON="$HOME/.claude.json"
GH_HOSTS="${GH_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/gh}/hosts.yml"
CHECK="make check PROFILE=$PROFILE"
MAKE_PROFILE="make profile PROFILE=private"
# 会社の PC では、入れてよいものだけを選ぶ
MAKE_INSTALL="make install"
[ "$PROFILE" = work ] && MAKE_INSTALL="make install-interactive（要るものだけを選ぶ）"
AUTHOR_NAME="$(sed -n 's/^[[:space:]]*name = //p' "$PRIVATE_DIR/gitconfig")"
AUTHOR_EMAIL="$(sed -n 's/^[[:space:]]*email = //p' "$PRIVATE_DIR/gitconfig")"

# 判定を 1 件ためる。最後に show_* がまとめて表示する。直す順番に呼ぶ
# 引数1: 段階（0 は、段階より先に直すもの）
# 引数2: ok（済み）/ todo（人の番）/ bad（失敗・危険）/ unknown（調べられない）/ note（補足）
# 引数3: 表示する文、引数4: 次にすること（todo・bad・unknown のとき）
typeset -a STAGES STATES TEXTS ACTIONS
add() {
    STAGES+=("$1") STATES+=("$2") TEXTS+=("$3") ACTIONS+=("$4")
}

# 作者の「名前 <アドレス>」（日時は除く）。引数: 見るフォルダー、GIT_AUTHOR_IDENT か GIT_COMMITTER_IDENT
git_ident() {
    git -C "$1" var "$2" 2>/dev/null | sed 's/>.*/>/'
}

is_private_author() {
    [ "$(git_ident "$1" GIT_AUTHOR_IDENT)" = "$AUTHOR_NAME <$AUTHOR_EMAIL>" ] \
        && [ "$(git_ident "$1" GIT_COMMITTER_IDENT)" = "$AUTHOR_NAME <$AUTHOR_EMAIL>" ]
}

# ~/.claude.json を読めるか（ないのは、読めないのとは違う）
claude_json_readable() {
    [ ! -e "$CLAUDE_JSON" ] || jq -e 'type == "object"' "$CLAUDE_JSON" >/dev/null 2>&1
}

has_mcp() {
    [ -e "$CLAUDE_JSON" ] && jq -e --arg n "$1" '.mcpServers[$n]' "$CLAUDE_JSON" >/dev/null 2>&1
}

# ファイルに、正規表現に合う行があるか（読めるかは check_readable が見る）
has_match() {
    [ -e "$2" ] && grep -qE -- "$1" "$2" 2>/dev/null
}

# --- 段階 0: 先に直すもの -------------------------------------------------

# 設定を読めないと、あとの判定が「該当なし」と区別できない
check_readable() {
    local file
    for file in "$HOME/.gitconfig" "$HOME/.zshrc_local"; do
        [ ! -e "$file" ] || [ -r "$file" ] \
            || add 0 unknown "~/${file:t} を読めません" "ls -l ~/${file:t} で持ち主と権限を見て、読めるようにする"
    done
    GIT_EDITOR=: git -C "$HOME" var GIT_EDITOR >/dev/null 2>&1 \
        || add 0 unknown "git の設定を読めません（書き方の誤りなど）" "git -C ~ var GIT_EDITOR で出るエラーを直す"
}

check_danger() {
    local name
    for name in GH_TOKEN GITHUB_TOKEN GITHUB_PAT; do
        printenv "$name" >/dev/null || continue
        add 0 bad "環境変数 $name があります（値は表示しません）。AI がこのトークンの権限で動いてしまいます" \
            "~/.zshrc_local などから $name の行を消し、新しいターミナルを開く"
    done
    if [ -z "$GH_JSON" ]; then
        add 0 unknown "gh のログインの状態を読めません。人のアカウントがないことを確かめられません" "brew upgrade gh で gh を新しくする"
    elif gh_logins | grep -qxF "$HUMAN_LOGIN"; then
        add 0 bad "gh に人のアカウント（$HUMAN_LOGIN）があります。AI が承認やマージをできてしまいます" \
            "gh auth logout --hostname github.com --user $HUMAN_LOGIN"
    fi
    if [ "$GIT_LOGIN" = "$HUMAN_LOGIN" ]; then
        add 0 bad "git が人のアカウント（$HUMAN_LOGIN）を使っています" "キーチェーンアクセスで github.com の項目を消す"
    fi
}

is_private_login() {
    [[ "$1" == ($AI_LOGIN|$HUMAN_LOGIN) ]]
}

# push 先のどれかの持ち主が、私用のアカウントか（公開で、会社の PC でも使う 2 つを除く）
# 戻り値: 0=私用 / 1=私用ではない / 2=調べられない
has_private_remote() {
    local git_dir url urls repo
    # 上のフォルダーのリポジトリを、このフォルダーのものと間違えない
    git_dir="$(GIT_CEILING_DIRECTORIES="${1:h}" git -C "$1" rev-parse --git-common-dir 2>/dev/null)" || return 2
    [[ "$git_dir" == /* ]] || git_dir="$1/$git_dir"
    # URL にトークンが書かれていることもあるので、表示しない
    [ -r "$git_dir/config" ] || return 2
    # submodule の url は、このリポジトリの push 先ではない
    urls="$(sed -nE '/^[[:space:]]*\[remote /,/^[[:space:]]*\[/s/^[[:space:]]*(push)?url[[:space:]]*=[[:space:]]*//p' "$git_dir/config")" || return 2
    for url in ${(f)urls}; do
        [[ "${url:l}" == *[:/]($HUMAN_LOGIN|$AI_LOGIN)/* ]] || continue
        repo="${${${url%/}:t}%.git}"
        [[ "${url:l}" == *[:/]$HUMAN_LOGIN/* && "${repo:l}" == (setup|dotfiles) ]] || return 0
    done
    return 1
}

# 会社の PC に、私用の設定が混ざっていないか
check_mixed() {
    local login dir
    local decide="会社の PC に置いてよいものか確かめ、要らなければ消す"
    if [ -z "$GH_JSON" ]; then
        add 0 unknown "gh のログインの状態を読めません" "brew upgrade gh で gh を新しくする"
    elif ! has gh && [ -e "$GH_HOSTS" ]; then
        add 0 unknown "gh の設定（${GH_HOSTS/#$HOME/~}）がありますが、gh を使えないので、だれのログインか分かりません" \
            "gh を使うなら、使えるようにする（Homebrew が使えないなら eval \"\$($BREW_BIN shellenv zsh)\"）。使わないなら、このファイルを消す"
    else
        for login in ${(f)"$(gh_logins)"}; do
            is_private_login "$login" || continue
            if printenv GH_TOKEN >/dev/null || printenv GITHUB_TOKEN >/dev/null; then
                add 0 bad "gh が私用のアカウント（$login）を使っています。環境変数のトークンのこともあります" \
                    "~/.zshrc_local などから GH_TOKEN と GITHUB_TOKEN の行を消して新しいターミナルを開き、まだ残れば gh auth logout --hostname github.com --user $login"
            else
                add 0 bad "gh に私用のアカウント（$login）があります" "gh auth logout --hostname github.com --user $login"
            fi
        done
    fi
    if is_private_login "$GIT_LOGIN"; then
        add 0 bad "git が私用のアカウント（$GIT_LOGIN）を使っています" "キーチェーンアクセスで github.com の項目を消す"
    fi

    if has_match '^[^#;]*private/gitconfig' "$HOME/.gitconfig"; then
        add 0 bad "~/.gitconfig が、私用の git の設定を読み込んでいます" "~/.gitconfig から private/gitconfig の行を消す"
    elif [[ "$(git_ident "$HOME" GIT_AUTHOR_IDENT)$(git_ident "$HOME" GIT_COMMITTER_IDENT)" == *("$AUTHOR_NAME <"|"$AUTHOR_EMAIL")* ]]; then
        add 0 bad "コミットの作者が私用のものです" \
            "git config --show-origin user.name と user.email で書いてあるファイルを見て、会社のものに直す。環境変数 GIT_AUTHOR_*・GIT_COMMITTER_* があれば消す"
    fi
    if has_match '^[^#]*(private/zshrc_local\.zsh|settings\.private\.json)' "$HOME/.zshrc_local"; then
        add 0 bad "~/.zshrc_local が、私用のシェルの設定を読み込んでいます" \
            "~/.zshrc_local から private/zshrc_local.zsh と settings.private.json の行を消す"
    fi
    if [ -e "$CMUX_STATE_LINK" ] || [ -L "$CMUX_STATE_LINK" ]; then
        add 0 bad "~/.claude/skills/cmux-state（私用のプラグイン）があります" "~/.claude/skills/cmux-state を消す"
    fi

    for dir in external-brain workspace/private; do
        if [ -e "$HOME/$dir" ] || [ -L "$HOME/$dir" ]; then
            add 0 bad "~/$dir があります" "$decide"
        fi
    done
    # macOS が許可を求めるフォルダーは見ない（最後に知らせる）
    for dir in "$HOME"/*(N-/); do
        [[ "${dir:t}" == ($~SKIP_DIRS|external-brain) ]] && continue
        [[ "${dir:A}/" == "${HOME:A}"/($~SKIP_DIRS)/* ]] && continue
        if [ ! -r "$dir" ] || [ ! -x "$dir" ]; then
            add 0 unknown "~/${dir:t} の中を見られません" "ls -ld ~/${dir:t} で持ち主と権限を見て、読めるようにする。要らなければ消す"
            continue
        fi
        [ -e "$dir/.git" ] || [ -L "$dir/.git" ] || continue
        has_private_remote "$dir"
        case $? in
            0) add 0 bad "~/${dir:t} は私用のリポジトリです" "$decide" ;;
            2) add 0 unknown "~/${dir:t} の push 先を読めません" "~/${dir:t} で git status を実行し、原因を直す。要らなければ消す" ;;
        esac
    done
}

# --- 段階 2: 初期設定 -----------------------------------------------------

check_filevault() {
    case "$(fdesetup status 2>/dev/null)" in
        *"FileVault is On"*) add 2 ok "FileVault オン" ;;
        *"FileVault is Off"*) add 2 todo "FileVault がオフです" "システム設定 → プライバシーとセキュリティ → FileVault をオンにする" ;;
        *) add 2 unknown "FileVault の状態を読めません" "システム設定 → プライバシーとセキュリティ → FileVault がオンかを見る" ;;
    esac
}

# --- 段階 3: 共通のツール -------------------------------------------------

# Homebrew を使わずに入れたアプリもある。引数: cask 名
has_app() {
    setopt local_options extended_glob
    local -a found=("$APPS_DIR"/(#i)${1//-/ }.app(N))
    (( $#found ))
}

TOOLS_TEXT="入っています"
check_packages() {
    if ! has brew; then
        if [ -x "$BREW_BIN" ]; then
            add 3 todo "Homebrew が、このターミナルから使えません" "eval \"\$($BREW_BIN shellenv zsh)\" を打つ"
        else
            add 3 todo "Homebrew が入っていません" "docs/pc-migration.md の段階 3 のとおりに Homebrew を入れる"
        fi
        return
    fi

    local installed pkg source target
    if ! installed="$(brew list --formula -1 2>/dev/null && brew list --cask -1 2>/dev/null)"; then
        add 3 unknown "入っているツールの一覧を読めません" "brew list を実行し、原因を直す"
        return
    fi
    local -a missing
    for pkg in ${(f)"$(jq -r '(.formula.packages[], .cask.groups[][]) | .name' "$PACKAGES_JSON")"}; do
        grep -qxF -- "$pkg" <<< "$installed" || has_app "$pkg" || missing+=("$pkg")
    done
    # Homebrew を使わずに入れた claude もある
    has claude && missing=(${missing:#claude-code})
    local -i total=$(jq '[.formula.packages[], .cask.groups[][]] | length' "$PACKAGES_JSON")
    local -i found=$(( total - $#missing ))
    (( found < total )) && TOOLS_TEXT="$total 件中 $found 件"
    # 会社では Claude Code を使えないことがある
    if has claude; then
        :
    elif [ "$PROFILE" = private ]; then
        add 3 todo "claude（Claude Code）が使えません" "make install"
    else
        add 3 note "claude（Claude Code）は入っていません"
    fi
    missing=(${missing:#claude-code})

    # アプリが入っているのに、設定ファイルがリンクされていないもの
    jq -r '(.formula.packages[], .cask.groups[][]) | .name as $n | .configs[]? | [$n, .source, .target] | @tsv' "$PACKAGES_JSON" \
        | while IFS=$'\t' read -r pkg source target; do
            (( $missing[(Ie)$pkg] )) || is_link_to "${target/#\~/$HOME}" "$SETUP_DIR/$source" \
                || add 3 todo "$pkg の設定ファイル（$target）がリンクされていません" "$MAKE_INSTALL"
        done
    if (( $#missing )); then
        # 少しだけ選んで入れることもあるので、ほぼ何もない（jq と claude だけなど）ときに、make install がまだと見る
        if (( found <= 2 )); then
            add 3 todo "共通のツールが $total 件中 $found 件しか入っていません" "$MAKE_INSTALL"
        fi
        add 3 note "Homebrew で入っていないもの: ${(j:、:)missing}（自分で外したか、別の方法で入れたなら、このままで問題ありません）"
    fi
}

check_dotfiles() {
    local file
    local -a missing
    if [ ! -d "$HOME/dotfiles" ]; then
        add 3 todo "~/dotfiles がありません" "git clone https://github.com/snoozers/dotfiles.git ~/dotfiles && bash ~/dotfiles/bin/setup.sh"
        return
    fi
    for file in .zshrc .zshenv .zprofile .vimrc; do
        is_link_to "$HOME/$file" "$HOME/dotfiles/$file" || missing+=("~/$file")
    done
    local settings="$HOME/.claude/settings.json"
    if ! is_link_to "$settings" "$HOME/dotfiles/claude/settings.json"; then
        # setup.sh は、ほかの場所へのリンクを直さない
        if [ -L "$settings" ]; then
            add 3 todo "~/.claude/settings.json が、dotfiles ではない場所へのリンクです" \
                "rm ~/.claude/settings.json のあと、bash ~/dotfiles/bin/setup.sh"
        else
            missing+=("~/.claude/settings.json")
        fi
    fi
    # 途中で止まると、中身のないフォルダーだけが残る
    [ -f "$HOME/.oh-my-zsh/oh-my-zsh.sh" ] || missing+=("~/.oh-my-zsh")
    if (( $#missing )); then
        add 3 todo "dotfiles の設定が入っていません: ${(j:、:)missing}" "bash ~/dotfiles/bin/setup.sh"
    fi
}

# --- 段階 4: 私用の設定 ---------------------------------------------------

check_private() {
    local tool name dir
    local -a missing
    for tool in $PRIVATE_TOOLS; do
        has "${tool%%:*}" || missing+=("${tool%%:*}")
    done
    (( $#missing )) && add 4 todo "コマンドがありません: ${(j:、:)missing}" "$MAKE_PROFILE"
    has_node_default || add 4 todo "Node.js がありません" "$MAKE_PROFILE"

    if ! has_line "$HOME/.gitconfig" "$GITCONFIG_LINE"; then
        add 4 todo "私用の git の設定（コミットの作者など）が入っていません" "$MAKE_PROFILE"
    elif ! is_private_author "$HOME"; then
        add 4 bad "コミットの作者が、ほかの設定で上書きされています" "~/.gitconfig の [user] と、環境変数 GIT_AUTHOR_*・GIT_COMMITTER_* を消す"
    fi
    has_line "$HOME/.zshrc_local" "$ZSHRC_LINE" || add 4 todo "私用のシェルの設定が入っていません" "$MAKE_PROFILE"
    if [ ! -d "$CMUX_STATE_SRC" ]; then
        add 4 todo "~/dotfiles に claude/cmux-state がありません" "git -C ~/dotfiles pull で dotfiles を新しくする"
    elif ! is_link_to "$CMUX_STATE_LINK" "$CMUX_STATE_SRC"; then
        add 4 todo "cmux の入力待ち表示（cmux-state）が入っていません" "$MAKE_PROFILE"
    fi

    if ! claude_json_readable; then
        add 4 unknown "~/.claude.json を読めないので、MCP を確かめられません" "claude を起動して、エラーが出るかを見る"
    else
        missing=()
        for name in ${(f)"$(jq -r 'keys[]' "$MCP_JSON")"}; do
            has_mcp "$name" || missing+=("$name")
        done
        (( $#missing )) && add 4 todo "Claude Code の MCP がありません: ${(j:、:)missing}" "$MAKE_PROFILE"
        check_github_mcp
    fi

    check_github
    for name in external-brain agent-skills; do
        dir="$HOME/$name"
        if [ ! -e "$dir" ]; then
            add 4 todo "~/$name がありません" "$MAKE_PROFILE"
        elif ! git -C "$dir" rev-parse HEAD >/dev/null 2>&1 || [ ! -e "$dir/.git" ]; then
            add 4 bad "~/$name は、clone が途中で止まったか、git のリポジトリではありません" "中を見て、要らなければ消してから $MAKE_PROFILE"
        elif has_line "$HOME/.gitconfig" "$GITCONFIG_LINE" && is_private_author "$HOME" && ! is_private_author "$dir"; then
            add 4 bad "~/$name の中で、コミットの作者が上書きされています" "~/$name/.git/config の [user] を消す"
        elif [ "$name" = agent-skills ] && ! skills_linked; then
            add 4 todo "自作の skill がリンクされていません" "$MAKE_PROFILE"
        fi
    done

    # シェルの設定が入っていれば、新しいターミナルで PATH に入る
    if has_node_default && ! has npx; then
        add 4 todo "npx が、このターミナルから使えません" "新しいターミナルを開く"
    fi
}

# GitHub の MCP は別の認証を持つので、gh を AI 用のアカウントにしても効かない
# 登録は、すべてのフォルダーに効くもの（user）と、1 つのフォルダーだけのもの（local）がある
check_github_mcp() {
    [ -e "$CLAUDE_JSON" ] || return 0
    local name dir
    jq -r '
        ({dir: "", servers: .mcpServers}, (.projects // {} | to_entries[] | {dir: .key, servers: .value.mcpServers}))
        | .dir as $dir | .servers // {} | to_entries[]
        | select((.key | test("^github$|github[-_ ]?mcp|mcp[-_ ]?github"; "i"))
            or (.value | tostring | test("githubcopilot\\.com|github-mcp-server|server-github"; "i")))
        | [.key, $dir] | @tsv' "$CLAUDE_JSON" \
        | while IFS=$'\t' read -r name dir; do
            if [ -z "$dir" ]; then
                add 4 bad "Claude Code に GitHub の MCP（$name）があります。gh とは別の認証で動きます" "claude mcp remove --scope user $name"
            elif [ -d "$dir" ]; then  # フォルダーを消したあとに残った登録は、使われない
                add 4 bad "${dir/#$HOME/~} だけで使う GitHub の MCP（$name）があります。gh とは別の認証で動きます" \
                    "cd ${(q)dir} && claude mcp remove --scope local $name"
            fi
        done
}

check_github() {
    local state="$(gh_state)" login="$(gh_logins active)"
    case "$state" in
        none) add 4 todo "GitHub にログインしていません" "$MAKE_PROFILE（ログインのしかたを案内します）" ;;
        expired) add 4 todo "GitHub のログインの期限が切れています" "$MAKE_PROFILE（ログインのしかたを案内します）" ;;
        ok)
            if [ "$login" != "$AI_LOGIN" ]; then
                [ "$login" = "$HUMAN_LOGIN" ] || add 4 bad "gh が $AI_LOGIN ではなく $login でログインしています" \
                    "gh auth logout --hostname github.com --user $login"
            elif [ "$GIT_LOGIN" != "$AI_LOGIN" ]; then
                [ "$GIT_LOGIN" = "$HUMAN_LOGIN" ] || add 4 todo "git の認証が gh につながっていません" "$MAKE_PROFILE"
            fi ;;
        # 読めないときは、段階 0 で知らせている
        *) [ -z "$GH_JSON" ] || add 4 unknown "GitHub の状態を調べられません" "ネットワークと gh auth status を確かめる" ;;
    esac
}

# --- 表示 -----------------------------------------------------------------

# 1 つの段階を表示する。残りがなければ 1 行にまとめる
# 引数1: 段階、引数2: 名前（幅をそろえたもの）、引数3: 済んだときの文
show_stage() {
    local -a left notes
    local -i i
    for i in {1..$#STAGES}; do
        [ "$STAGES[i]" = "$1" ] || continue
        case "$STATES[i]" in
            todo|bad|unknown) left+=("$TEXTS[i]") ;;
            note) notes+=("$TEXTS[i]") ;;
        esac
    done
    if (( $#left )); then
        echo "✖ 段階 $1 $2残り $#left 件"
        printf '    %s\n' $left
    else
        echo "✔ 段階 $1 $2$3"
    fi
    (( $#notes )) && printf '  ・ %s\n' $notes
    return 0
}

# 段階より先に直すものを、直し方と一緒に表示する
show_first() {
    local -i i
    for i in {1..$#STAGES}; do
        [ "$STAGES[i]" = 0 ] || continue
        echo "✖ $TEXTS[i]"
        echo "    直し方: $ACTIONS[i]"
    done
    echo ""
}

# 次にすることを 1 つだけ選んで表示する
show_next() {
    local -i i
    if (( $STAGES[(Ie)0] )); then
        echo "→ 次: 上の「直し方」を行い、もう一度 $CHECK"
        return
    fi
    for i in {1..$#STAGES}; do
        [[ "$STATES[i]" == (todo|bad|unknown) ]] || continue
        echo "→ 次: $ACTIONS[i]"
        echo "  終わったら、もう一度 $CHECK"
        return
    done
    if [ "$PROFILE" = private ]; then
        echo "→ 次: 移行の Issue のチェック欄の残りを進める。まだ古い Mac を初期化しないでください（docs/pc-migration.md の段階 7）"
    else
        echo "終わりです。コミットの作者と認証は、会社の決まりに沿って設定してください"
    fi
}

require_profile check

if [ "$PROFILE" = private ]; then
    echo "私用の PC の状態（何も変更しません）"
else
    echo "会社の PC の状態（何も変更しません）"
fi
echo ""

# jq がないと、認証も設定も調べられない
if ! has jq; then
    echo "✖ jq がないので、状態を調べられません"
    if has brew; then
        echo "→ 次: brew install jq のあと、もう一度 $CHECK"
    else
        echo "→ 次: docs/pc-migration.md の段階 3 のとおりに Homebrew を入れ、brew install jq のあと、もう一度 $CHECK"
    fi
    exit 1
fi

load_gh || true
GIT_LOGIN="$(git_login)"

check_readable
if [ "$PROFILE" = private ]; then check_danger; else check_mixed; fi
check_filevault
check_packages
check_dotfiles
[ "$PROFILE" = private ] && check_private

(( $STAGES[(Ie)0] )) && show_first
show_stage 2 "初期設定       " "FileVault オン"
show_stage 3 "共通のツール   " "$TOOLS_TEXT"
if [ "$PROFILE" = private ]; then
    show_stage 4 "私用の設定     " "入っています"
    echo "・ 段階 5 戻す           この Mac からは分かりません。移行の Issue のチェック欄を見てください"
else
    echo ""
    (( $STAGES[(Ie)0] )) || echo "✔ 私用の設定は見つかりませんでした"
    for name in GH_TOKEN GITHUB_TOKEN GITHUB_PAT; do
        printenv "$name" >/dev/null && echo "・ 環境変数 $name があります（値は表示しません）。私用のトークンなら、設定しているファイルから消してください"
    done
    echo "・ 見たもの: GitHub の認証、コミットの作者（ホームでの設定）、シェルの設定、cmux-state、ホーム直下のリポジトリ（push 先で判定）、~/workspace/private"
    echo "・ 見ていないもの: ${SKIP_DIRS//|/、} の中、ブラウザ、Apple Account、Claude のサインイン"
    if ! claude_json_readable; then
        echo "・ ~/.claude.json を読めないので、Claude Code の MCP は確かめていません"
    else
        typeset -a mcp
        for name in ${(f)"$(jq -r 'keys[]' "$MCP_JSON")"}; do
            has_mcp "$name" && mcp+=("$name")
        done
        (( $#mcp )) && echo "・ Claude Code の MCP: ${(j:、:)mcp}（会社の決まりで入れたなら問題ありません）"
    fi
fi
echo ""
show_next
(( ! $STATES[(Ie)bad] && ! $STATES[(Ie)unknown] ))
