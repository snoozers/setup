#!/bin/zsh
#
# ファイル名: old-check.zsh
# 説明: 古い Mac を手放す前に、この Mac にしかないものを探す。何も変更しない。
#       リポジトリにも書き込まず、名前・件数・最新のコミットの件名だけを出す（ファイルの中身は読まない）
# 依存: func.zsh, git, gh, jq
# 実行: make old-check
# 終了コード: 0=最後まで調べた（見つかっても 0） / 1=調べられないものがあった

if [ -z "$SETUP_DIR" ]; then
    echo "Error: このスクリプトは直接実行できません。"
    echo "Usage: make old-check"
    exit 1
fi

source "$SETUP_DIR/bin/func.zsh"

AI_LOGIN="snoozers-agent"
OWNER="snoozers"

# macOS が許可を求める場所や、中身を人が見て決める場所は探さない（最後に知らせる）
SKIP_DIRS=(Applications Desktop Documents Downloads Library Movies Music Pictures Public)

# 作り直せるとみなして、無視しているファイルの一覧から分ける名前（除いたものも最後に知らせる）
REBUILDABLE='(^|/)(node_modules|\.next|out|dist|build|DerivedData|xcuserdata|\.DS_Store|\.idea|__pycache__|\.venv|target|coverage|\.terraform|next-env\.d\.ts|logs?)(/|$)'

# 呼び出し元の git の指定を引き継がない
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
# 日本語のファイル名を、記号に置き換えずに出させる（このスクリプトの中だけの指定）
export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=core.quotePath GIT_CONFIG_VALUE_0=false
export GIT_OPTIONAL_LOCKS=0 GIT_TERMINAL_PROMPT=0
export GIT_SSH_COMMAND='ssh -o BatchMode=yes -o ConnectTimeout=10'

TMP="$(mktemp -d)" || exit 1
trap 'command rm -rf "$TMP"' EXIT

typeset -a WORKTREES UNMANAGED ONLY_HERE NO_ACCESS DECIDE UNKNOWN EXCLUDED
typeset -A SEEN

tilde() { print -r -- "${1/#$HOME/~}" }

# リポジトリと、git で管理していないものを探して WORKTREES と UNMANAGED に入れる
scan() {
    local dir=$1 child found readable=1
    if [ -e "$dir/.git" ]; then
        WORKTREES+=("$dir")
        return
    fi
    found="$(find "$dir" -maxdepth 8 -name .git -print -quit 2>/dev/null)" || readable=""
    if [ -n "$found" ]; then
        for child in "$dir"/*(ND/); do scan "$child"; done
        for child in "$dir"/*(ND^/); do
            [ "${child:t}" = .DS_Store ] || UNMANAGED+=("$child")
        done
        return
    fi
    found="$(find "$dir" ! -type d ! -name .DS_Store -print -quit 2>/dev/null)" || readable=""
    if [ -n "$found" ]; then
        UNMANAGED+=("$dir")
    fi
    [ -n "$readable" ] || UNKNOWN+=("$(tilde "$dir")"$'\t'"読めないフォルダーがあります")
}

# push 先の URL（なければ空）。通信しない
origin_url() {
    local url="$(git -C "$1" ls-remote --get-url origin 2>/dev/null)"
    [ "$url" = origin ] || print -r -- "$url"
}

# いまの GitHub にないコミットを「ハッシュ 件名」で出力する。戻り値 2: 調べられなかった
# 手元の記録（origin/…）は古いことがあるので使わない。squash でマージしたブランチは、
# GitHub に残る PR の参照（refs/pull/…）と比べるので出ない
unpushed() { # 引数1: リポジトリ、引数2: 空の一時フォルダー
    local refs common sha ref
    local -a shas missing heads
    refs="$(git -C "$1" ls-remote --refs origin 'refs/heads/*' 'refs/tags/*' 'refs/pull/*/head' 2>/dev/null)" || return 2
    print -r -- "$refs" > "$2.refs"
    common="$(git -C "$1" rev-parse --path-format=absolute --git-common-dir)" || return 2
    # 手元にないコミットは一時フォルダーに取り寄せ、リポジトリには書かない
    local -x GIT_OBJECT_DIRECTORY="$2" GIT_ALTERNATE_OBJECT_DIRECTORIES="$common/objects"
    while IFS=$'\t' read -r sha ref; do
        [ -n "$sha" ] || continue
        shas+=("$sha")
        git -C "$1" cat-file -e "$sha^{commit}" 2>/dev/null || missing+=("$ref")
    done <<< "$refs"
    if (( $#missing )); then
        git -C "$1" fetch --dry-run --quiet --no-tags --recurse-submodules=no --no-auto-maintenance --refmap= origin $missing 2>/dev/null || return 2
    fi
    # ブランチのない worktree のコミットも失うので、すべての HEAD を含める
    heads=(${(f)"$(git -C "$1" worktree list --porcelain | sed -n 's/^HEAD //p' | grep -v '^0*$')"})
    git -C "$1" log --format='%h %s' --branches --tags $heads --not $shas -- 2>/dev/null || return 2
}

# push 先を見る。worktree が複数あっても 1 回だけ
check_repository() {
    local dir=$1 name="$(tilde "$1")"
    local common="$(git -C "$dir" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"
    if [ -z "$common" ]; then
        UNKNOWN+=("$name"$'\t'"git のリポジトリとして読めません")
        return
    fi
    [ -z "$SEEN[$common]" ] || return
    SEEN[$common]=1

    local stashes count
    if stashes="$(git -C "$dir" stash list 2>/dev/null)"; then
        count="$(grep -c . <<< "$stashes")"
        [ "$count" -eq 0 ] || ONLY_HERE+=("$name"$'\t'"stash $count 件")
    else
        UNKNOWN+=("$name"$'\t'"stash の一覧を読めません")
    fi

    local url="$(origin_url "$dir")"
    if [ -z "$url" ]; then
        ONLY_HERE+=("$name"$'\t'"push 先がありません。消すとすべて失われます")
        return
    fi
    # テストでは、仮のフォルダーを GitHub の代わりに使う
    if [[ -z "$OLD_CHECK_ALLOW_LOCAL" && ( "$url" == (/|.|\~|file:)* || -e "$url" ) ]]; then
        ONLY_HERE+=("$name"$'\t'"push 先が、この Mac の中かつないだディスクです")
        return
    fi

    # 新しい Mac で使うアカウントから見えるか。404 は招待漏れか、GitHub にない
    if [[ "$url" =~ "github\.com[:/]$OWNER/([^/]+)$" ]]; then
        local repo="${match[1]%.git}" out
        if [ "$LOGIN" = "$AI_LOGIN" ] && ! out="$(gh api "repos/$OWNER/$repo" --jq .full_name 2>&1)"; then
            if [[ "$out" == *"HTTP 404"* ]]; then
                NO_ACCESS+=("$name"$'\t'"$AI_LOGIN では読めません")
            else
                UNKNOWN+=("$name"$'\t'"$AI_LOGIN で読めるかを確かめられません")
            fi
        fi
    elif [ -z "$OLD_CHECK_ALLOW_LOCAL" ]; then
        # URL に認証が入っていることがあるので、@ の前は出さない
        DECIDE+=("$name"$'\t'"push 先が $OWNER の GitHub ではありません（${url##*@}）。新しい Mac から読めるかは見ていません")
    fi

    local objects="$TMP/$#SEEN" commits
    mkdir "$objects"
    if commits="$(unpushed "$dir" "$objects")"; then
        count="$(grep -c . <<< "$commits")"
        [ "$count" -eq 0 ] || ONLY_HERE+=("$name"$'\t'"push していないコミット $count 件（最新: $(head -1 <<< "$commits")）")
        count="$(git -C "$dir" for-each-ref --format='%(objectname)%09%(refname)' refs/tags | grep -vcxFf "$objects.refs")"
        [ "$count" -eq 0 ] || ONLY_HERE+=("$name"$'\t'"push していない tag $count 件")
    else
        UNKNOWN+=("$name"$'\t'"GitHub と比べられず、push 済みかが分かりません")
    fi
}

# 作業中の変更と、git が無視しているファイル。worktree ごと
check_worktree() {
    local dir=$1 name="$(tilde "$1")" changes ignored
    # 作業中のファイルを持たないリポジトリ（bare）には、調べるものがない
    [ "$(git -C "$dir" rev-parse --is-bare-repository 2>/dev/null)" = true ] && return
    # 読めないフォルダーは、警告が出るだけで成功として終わるので、警告も失敗とみなす
    if ! changes="$(git -C "$dir" status --porcelain --ignored --untracked-files=normal --ignore-submodules=none 2>"$TMP/status.err")" \
        || [ -s "$TMP/status.err" ]; then
        UNKNOWN+=("$name"$'\t'"コミットしていない変更があるかを調べられません")
        return
    fi
    local count="$(grep -vc '^!!' <<< "$changes")"
    [ -z "$changes" ] && count=0
    [ "$count" -eq 0 ] || ONLY_HERE+=("$name"$'\t'"コミットしていない変更 $count 件")
    ignored="$(sed -n 's/^!! //p' <<< "$changes")"
    local keep="$(grep -vE "$REBUILDABLE" <<< "$ignored" | grep .)" drop="$(grep -E "$REBUILDABLE" <<< "$ignored")"
    [ -z "$keep" ] || DECIDE+=("$name"$'\t'"無視しているファイル $(grep -c . <<< "$keep") 件: $(paste -sd ' ' - <<< "$keep")")
    if [ -n "$drop" ]; then
        count="$(grep -c . <<< "$drop")"
        EXCLUDED+=("$name"$'\t'"$(head -10 <<< "$drop" | paste -sd ' ' -)$([ "$count" -gt 10 ] && echo " …ほか $((count - 10)) 件（git status --ignored で見る）")")
    fi
}

# 引数1: 見出し、引数2以降: 「場所<TAB>内容」
show() {
    local title=$1 item last=""
    shift
    (( $# )) || return
    echo "$title: $# 件"
    for item in "$@"; do
        [ "${item%%$'\t'*}" = "$last" ] || print -r -- "  ${item%%$'\t'*}"
        last="${item%%$'\t'*}"
        print -r -- "    ${item#*$'\t'}"
    done
    echo ""
}

echo "古い Mac の点検（何も変更しません。少し時間がかかります）"
echo ""

has git && has jq || die "git か jq が見つかりません"

LOGIN="$(has gh && gh api user --jq .login 2>/dev/null)"
[ "$LOGIN" = "$AI_LOGIN" ] || UNKNOWN+=("GitHub"$'\t'"gh が $AI_LOGIN でログインしていないか、つながりません。新しい Mac から読めるかが分かりません")

for dir in "$HOME"/*(N/); do
    (( $SKIP_DIRS[(Ie)${dir:t}] )) || scan "$dir"
done
# ホーム直下のファイルと、別の場所へのリンク
UNMANAGED+=("$HOME"/*(N^/))
# 探した場所の外にある worktree も加える
for dir in $WORKTREES; do
    git -C "$dir" worktree list --porcelain 2>/dev/null | sed -n 's/^worktree //p'
done | sort -u > "$TMP/worktrees"
for dir in ${(f)"$(<"$TMP/worktrees")"}; do
    [ -d "$dir" ] && (( ! $WORKTREES[(Ie)$dir] )) && WORKTREES+=("$dir")
done

# submodule の中のコミットや stash は、親からは見えないので、別のリポジトリとして加える
for (( i = 1; i <= $#WORKTREES; i++ )); do
    git -C "$WORKTREES[i]" ls-files -s 2>/dev/null | sed -n 's/^160000 [^\t]*\t//p' > "$TMP/submodules"
    for dir in ${(f)"$(<"$TMP/submodules")"}; do
        dir="$WORKTREES[i]/$dir"
        [ -e "$dir/.git" ] && (( ! $WORKTREES[(Ie)$dir] )) && WORKTREES+=("$dir")
    done
done

for dir in $WORKTREES; do
    check_repository "$dir"
    check_worktree "$dir"
done
for item in $UNMANAGED; do
    if [ -L "$item" ]; then
        DECIDE+=("$(tilde "$item")"$'\t'"別の場所へのリンクです。リンク先は見ていません")
    elif [ -d "$item" ]; then
        ONLY_HERE+=("$(tilde "$item")"$'\t'"git で管理していません（$(find "$item" ! -type d ! -name .DS_Store 2>/dev/null | wc -l | tr -d ' ') ファイル）")
    else
        ONLY_HERE+=("$(tilde "$item")"$'\t'"git で管理していません")
    fi
done
memories=("$HOME"/.claude/projects/*/memory/*(N.))
(( $#memories )) && DECIDE+=("~/.claude/projects"$'\t'"Claude Code のメモリ $#memories ファイル")

show "✖ この Mac にしかないもの" $ONLY_HERE
show "✖ 新しい Mac で取り出せないかもしれないもの" $NO_ACCESS
if (( $#NO_ACCESS )); then
    echo "  使うなら、GitHub の Settings → Collaborators で $AI_LOGIN を招待する"
    echo ""
fi
show "・ 見て決めるもの" $DECIDE
show "✖ 調べられなかったもの" $UNKNOWN
if ! (( $#ONLY_HERE + $#NO_ACCESS + $#DECIDE + $#UNKNOWN )); then
    echo "✔ この Mac にしかないものは、見つかりませんでした（リポジトリ $#SEEN 個）"
fi
echo "・ ここでは見ていないもの"
echo "  書類・デスクトップ・ダウンロード・写真など（${(j:、:)SKIP_DIRS}）"
echo "  名前が . で始まるファイルとフォルダー（~/.zshrc_local、~/.ssh など）"
echo "  ホームの外（/Users/Shared、外付けディスクなど）、アプリごとのデータ、パスワードとパスキー"
if (( $#EXCLUDED )); then
    echo "  作り直せるとみなして除いた、無視しているファイル:"
    for item in $EXCLUDED; do
        print -r -- "    ${item%%$'\t'*}: ${item#*$'\t'}"
    done
fi
echo ""

if (( $#UNKNOWN )); then
    echo "✖ 結果は不完全です。「見つからなかった」とは言えません"
    echo "→ 「調べられなかったもの」の原因（招待、ネットワーク、gh auth status など）を直して、もう一度 make old-check"
    echo "→ 新しい Mac で使わないリポジトリなら、GitHub の画面で push 済みかを見る"
    exit 1
fi
echo "→ 1 件ずつ「push する・運ぶ・捨てる」に分け、もう一度 make old-check。「見ていないもの」は自分で確かめる"
