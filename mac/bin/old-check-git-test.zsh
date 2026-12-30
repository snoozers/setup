#!/bin/zsh
#
# ファイル名: old-check-git-test.zsh
# 説明: old-check.zsh の「push 済みか」の判定を、本物の git で確かめる
#       一時フォルダーの中だけに git init・git clone でリポジトリを作る。ネットワークには出ない
# 依存: old-check.zsh, git, jq
# 実行: make old-check-git-test

[ -n "$SETUP_DIR" ] || { echo "Usage: make old-check-git-test"; exit 1; }

ROOT="$(mktemp -d)" || exit 1
trap 'command rm -rf "$ROOT"' EXIT
declare -i PASSED=0 FAILED=0

# 呼び出し元の git の指定を引き継ぐと、本物のリポジトリに触れる恐れがある
unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE GIT_COMMON_DIR GIT_OBJECT_DIRECTORY GIT_ALTERNATE_OBJECT_DIRECTORIES
unset GIT_CONFIG_GLOBAL GIT_CONFIG_SYSTEM GIT_CONFIG_COUNT GIT_CONFIG_PARAMETERS GIT_TEMPLATE_DIR XDG_CONFIG_HOME
export HOME="$ROOT/home" GIT_CONFIG_NOSYSTEM=1 OLD_CHECK_ALLOW_LOCAL=1
export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.invalid
mkdir -p "$HOME" "$ROOT/bin"
printf '#!/bin/sh\necho snoozers-agent\n' > "$ROOT/bin/gh"; chmod +x "$ROOT/bin/gh"

commit() { git -C "$1" commit -q --allow-empty -m "$2" }
# push 先（bare）と、そこから clone したリポジトリを作る。引数: 名前
new_repo() {
    git init -q --bare -b main "$ROOT/remote/$1.git"
    git clone -q "$ROOT/remote/$1.git" "$HOME/$1" 2>/dev/null || { echo "clone できません: $1"; exit 1; }
    commit "$HOME/$1" first
    git -C "$HOME/$1" push -q origin HEAD:main
}
# 引数1: 名前、引数2: 出るはずの文（空なら、何も出ないはず）、引数3: 説明
expect() {
    local before after out
    before="$(find "$HOME" -type f -exec shasum {} + 2>/dev/null | sort)"
    out="$(PATH="$ROOT/bin:$PATH" SETUP_DIR="$SETUP_DIR" zsh "$SETUP_DIR/bin/old-check.zsh" 2>&1)"
    after="$(find "$HOME" -type f -exec shasum {} + 2>/dev/null | sort)"
    if [ "$before" != "$after" ]; then
        echo "  ✖ $3（リポジトリが変わった）"; FAILED+=1
    elif { [ -n "$2" ] && grep -qF -- "$2" <<< "$out" } || { [ -z "$2" ] && grep -qF '見つかりませんでした（リポジトリ 1 個）' <<< "$out" }; then
        echo "  ✔ $3"; PASSED+=1
    else
        echo "  ✖ $3"; FAILED+=1; echo "$out" | sed 's/^/      /'
    fi
    command rm -rf "$HOME/$1" "$HOME/$1-wt" 2>/dev/null
}

new_repo pushed
expect pushed "" "すべて push 済みなら、出ない"

new_repo ahead; commit "$HOME/ahead" local
expect ahead "push していないコミット 1 件" "push していないコミットを出す"

new_repo behind; git clone -q "$ROOT/remote/behind.git" "$ROOT/other"; commit "$ROOT/other" newer; git -C "$ROOT/other" push -q origin HEAD:main
expect behind "" "GitHub のほうが進んでいても、誤って出さない"

new_repo squash; git -C "$HOME/squash" switch -qc topic; commit "$HOME/squash" work
git -C "$HOME/squash" push -q origin HEAD:refs/pull/1/head
expect squash "" "squash でマージした PR のブランチは出さない"

new_repo deleted; git -C "$HOME/deleted" switch -qc topic; commit "$HOME/deleted" work
git -C "$HOME/deleted" push -q origin topic; git -C "$ROOT/remote/deleted.git" update-ref -d refs/heads/topic
expect deleted "push していないコミット 1 件" "GitHub で消えたブランチは、手元に記録があっても出す"

new_repo detached; git -C "$HOME/detached" worktree add -q --detach "$HOME/detached-wt"; commit "$HOME/detached-wt" lost
expect detached "push していないコミット 1 件" "ブランチのない worktree のコミットを出す"

new_repo tagged; git -C "$HOME/tagged" tag -a v1 -m v1
expect tagged "push していない tag 1 件" "push していない tag を出す"
new_repo tag-pushed; git -C "$HOME/tag-pushed" tag -a v1 -m v1; git -C "$HOME/tag-pushed" push -q origin v1
expect tag-pushed "" "push 済みの tag は出さない"

new_repo lib; new_repo parent
git -C "$HOME/parent" -c protocol.file.allow=always submodule --quiet add "$ROOT/remote/lib.git" 部品
commit "$HOME/parent" submodule; git -C "$HOME/parent" push -q origin HEAD:main
command rm -rf "$HOME/lib"; commit "$HOME/parent/部品" lost
expect parent "push していないコミット 1 件" "submodule の中の push していないコミットを出す"

new_repo locked; mkdir "$HOME/locked/data"; touch "$HOME/locked/data/a"; chmod 000 "$HOME/locked/data"
expect locked "結果は不完全です" "リポジトリの中に読めないフォルダーがあれば、不完全と言う"
[ ! -d "$HOME/locked" ] || { chmod 700 "$HOME/locked/data"; command rm -rf "$HOME/locked" }

git init -q -b main "$HOME/empty-repo"; touch "$HOME/empty-repo/a"
expect empty-repo "push 先がありません" "コミットも push 先もないリポジトリを出す"

new_repo gone; command rm -rf "$ROOT/remote/gone.git"
expect gone "結果は不完全です" "push 先につながらなければ、不完全と言う"

echo ""
echo "合格: $PASSED / 不合格: $FAILED"
[ $FAILED -eq 0 ]
