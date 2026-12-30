#!/bin/zsh
#
# ファイル名: old-check-test.zsh
# 説明: old-check.zsh の判定と表示を、仮の HOME と偽の git・gh で確かめる。ネットワークには出ない
#       GitHub との比べ方そのものは、本物の git を使う old-check-git-test.zsh で確かめる
# 依存: old-check.zsh, jq
# 実行: make old-check-test

[ -n "$SETUP_DIR" ] || { echo "Usage: make old-check-test"; exit 1; }

ROOT="$(mktemp -d)" || exit 1
trap 'command rm -rf "$ROOT"' EXIT
STUBS="$ROOT/stubs"
declare -i PASSED=0 FAILED=0

ok() { echo "  ✔ $1"; PASSED+=1 }
ng() { echo "  ✖ $1"; FAILED+=1; print -r -- "$OUT" | sed 's/^/      /' }
assert() { local label=$1; shift; "$@" >/dev/null 2>&1 && ok "$label" || ng "$label" }
shows() { grep -qF -- "$2" <<< "$OUT" && ok "$1" || ng "$1" }
hides() { grep -qF -- "$2" <<< "$OUT" && ng "$1" || ok "$1" }

mkdir -p "$STUBS"
ln -s "$(whence -p jq)" "$STUBS/jq"
# 偽の git は、偽のリポジトリの .git に置いたファイルの中身を答える
cat > "$STUBS/git" <<'STUB'
#!/bin/bash
[ "$1" = -C ] || exit 1
g="$2/.git"; shift 2
case "$1 $2" in
    "ls-remote --get-url") cat "$g/origin" 2>/dev/null || echo origin ;;
    "ls-remote --refs") [ ! -e "$g/offline" ] && printf 'aaa\trefs/heads/main\n' || exit 128 ;;
    "rev-parse --is-bare-repository") [ -e "$g/bare" ] && echo true || echo false ;;
    "rev-parse "*) [ ! -e "$g/broken" ] && echo "$g" || exit 128 ;;
    "worktree list") echo "worktree ${g%/.git}"; echo "HEAD aaa"; cat "$g/worktrees" 2>/dev/null ;;
    "stash list") [ ! -e "$g/no-stash" ] || exit 1; cat "$g/stash" 2>/dev/null ;;
    "status --porcelain") [ ! -e "$g/no-status" ] || exit 128
        [ ! -e "$g/warn-status" ] || echo "warning: could not open directory 'data/': Permission denied" >&2
        cat "$g/status" 2>/dev/null ;;
    "ls-files -s") cat "$g/index" 2>/dev/null ;;
    "for-each-ref "*) cat "$g/tags" 2>/dev/null ;;
    "log "*) cat "$g/log" 2>/dev/null ;;
    "cat-file "*) ;;
    *) exit 1 ;;
esac
exit 0
STUB
cat > "$STUBS/gh" <<'STUB'
#!/bin/bash
[ "$FAKE_GH" != offline ] || { echo "dial tcp: no such host"; exit 1; }
case "$2" in
    user) echo "$FAKE_GH" ;;
    */hidden) echo "gh: Not Found (HTTP 404)"; exit 1 ;;
    */forbidden) echo "gh: Forbidden (HTTP 403)"; exit 1 ;;
    *) echo "$2" ;;
esac
STUB
chmod +x "$STUBS"/{git,gh}

new_home() { HOME_DIR="$ROOT/$1"; mkdir -p "$HOME_DIR" }
# 引数1: ホームからのパス、引数2: GitHub での名前（なければ push 先なし）
repo() {
    mkdir -p "$HOME_DIR/$1/.git"
    [ -z "$2" ] || echo "https://github.com/snoozers/$2.git" > "$HOME_DIR/$1/.git/origin"
}
snapshot() { (cd "$HOME_DIR" && { find . -type f -exec shasum {} +; find . -type d; } | sort) }
FAKE_GH=snoozers-agent
run() {
    OUT="$(env -i HOME="$HOME_DIR" PATH="$STUBS:/usr/bin:/bin" FAKE_GH="$FAKE_GH" \
        make --no-print-directory -C "$SETUP_DIR" old-check 2>&1)"
    RC=$?
}

echo "すべて GitHub にあれば、何も見つからない"
new_home clean; repo app app; repo work/private/tool tool; mkdir -p "$HOME_DIR/empty" "$HOME_DIR/Documents"; touch "$HOME_DIR/Documents/memo.txt"
run
assert "正常に終わる" test $RC -eq 0
shows "見つからなかったと出す" "✔ この Mac にしかないものは、見つかりませんでした（リポジトリ 2 個）"
hides "空のフォルダーは出さない" "~/empty"
hides "書類の中は探さない" "memo.txt"
shows "見ていないものを知らせる" "ここでは見ていないもの"

echo "この Mac にしかないものを出す"
new_home only
repo code/commits commits; echo 'abc123 直した' > "$HOME_DIR/code/commits/.git/log"
repo code/stash stash; echo 'stash@{0}: WIP' > "$HOME_DIR/code/stash/.git/stash"
repo code/local
repo code/dirty dirty; printf ' M a.txt\n?? b.txt\n!! node_modules/\n!! secret.plist\n' > "$HOME_DIR/code/dirty/.git/status"
mkdir -p "$HOME_DIR/code/notes"; touch "$HOME_DIR/code/notes/todo.md" "$HOME_DIR/code/loose.zip"
mkdir -p "$HOME_DIR/.claude/projects/x/memory"; touch "$HOME_DIR/.claude/projects/x/memory/a.md"
BEFORE="$(snapshot)"; run
assert "見つかっても、正常に終わる" test $RC -eq 0
assert "何も変えない" test "$BEFORE" = "$(snapshot)"
shows "push していないコミット" "push していないコミット 1 件（最新: abc123 直した）"
shows "stash" "stash 1 件"
shows "push 先がないリポジトリ" "push 先がありません。消すとすべて失われます"
shows "コミットしていない変更" "コミットしていない変更 2 件"
shows "無視しているファイル" "無視しているファイル 1 件: secret.plist"
hides "作り直せるものは、見て決めるものに入れない" "secret.plist node_modules"
shows "git で管理していないフォルダー" "git で管理していません（1 ファイル）"
shows "git で管理していないファイル" "~/code/loose.zip"
shows "Claude Code のメモリ" "Claude Code のメモリ 1 ファイル"
hides "見つからなかったとは言わない" "見つかりませんでした"
shows "作り直せるとみなして除いたものを知らせる" "~/code/dirty: node_modules/"

echo "見て決めるものだけでも、「ない」と言わない"
new_home env; repo app app
printf '!! %s\n' .env a b c d e last.key build/release.keystore > "$HOME_DIR/app/.git/status"; run
hides "見つからなかったとは言わない" "見つかりませんでした"
shows "名前をすべて出す" "無視しているファイル 7 件: .env a b c d e last.key"
shows "除いたフォルダーの中身も名前を出す" "build/release.keystore"

echo "ホーム直下のファイルとリンクを出す"
new_home top; repo app app; touch "$HOME_DIR/memo.txt"; ln -s /private/tmp "$HOME_DIR/work"; run
shows "ファイル" "~/memo.txt"
shows "別の場所へのリンク" "リンク先は見ていません"
shows "隠しファイルは見ていないと知らせる" "~/.zshrc_local"

echo "submodule の中も見る"
new_home submodule; repo app app; repo app/sub sub
printf '160000 aaa 0\tsub\n' > "$HOME_DIR/app/.git/index"; echo 'abc123 sub' > "$HOME_DIR/app/sub/.git/log"; run
shows "submodule のコミットを出す" "~/app/sub"

echo "push していない tag と、GitHub ではない push 先を出す"
new_home remote; repo tag tag; printf 'aaa\trefs/tags/v1\n' > "$HOME_DIR/tag/.git/tags"
repo disk; echo /Volumes/x/disk.git > "$HOME_DIR/disk/.git/origin"
repo other; echo 'https://user:dummy-secret@example.com/o/r.git' > "$HOME_DIR/other/.git/origin"
repo odd odd; print -r -- 'abc123 a\cb' > "$HOME_DIR/odd/.git/log"; run
shows "tag" "push していない tag 1 件"
shows "この Mac の中の push 先" "push 先が、この Mac の中かつないだディスクです"
shows "ほかの push 先" "GitHub ではありません（example.com/o/r.git）"
hides "URL の中の認証を出さない" "dummy-secret"
shows "件名の記号をそのまま出す" 'a\cb）'

echo "worktree は、探す場所の外にあっても見る"
new_home worktree; repo app app; mkdir -p "$HOME_DIR/.hidden/wt/.git"
printf 'worktree %s\nHEAD bbb\n' "$HOME_DIR/.hidden/wt" > "$HOME_DIR/app/.git/worktrees"
echo ' M c.txt' > "$HOME_DIR/.hidden/wt/.git/status"
run
shows "worktree の変更を出す" "~/.hidden/wt"

echo "新しい Mac で取り出せないものを出す"
new_home access; repo app hidden; run
shows "招待漏れを出す" "snoozers-agent では読めません"
shows "招待のしかたを出す" "Settings → Collaborators"
hides "見つからなかったとは言わない" "見つかりませんでした"

echo "調べられないときは、「ない」と言わない"
new_home offline; repo app app; touch "$HOME_DIR/app/.git/offline"; run
assert "GitHub と比べられない: 0 以外で終わる" test $RC -ne 0
shows "GitHub と比べられない: 不完全と言う" "結果は不完全です"
hides "GitHub と比べられない: 見つからなかったとは言わない" "見つかりませんでした"
new_home broken; repo app app; touch "$HOME_DIR/app/.git/broken"; run
shows "読めないリポジトリ: 知らせる" "git のリポジトリとして読めません"
for name in no-status warn-status no-stash; do
    new_home $name; repo app app; touch "$HOME_DIR/app/.git/$name"; run
    assert "$name: 0 以外で終わる" test $RC -ne 0
    hides "$name: 見つからなかったとは言わない" "見つかりませんでした"
done
new_home bare; repo app app; touch "$HOME_DIR/app/.git"/{bare,no-status}; run
assert "作業中のファイルを持たないリポジトリは、不完全にしない" test $RC -eq 0
new_home forbidden; repo app forbidden; run
assert "読めるかを確かめられない: 0 以外で終わる" test $RC -ne 0
new_home locked; repo app app; mkdir "$HOME_DIR/secret"; chmod 000 "$HOME_DIR/secret"; run; chmod 700 "$HOME_DIR/secret"
assert "読めないフォルダー: 0 以外で終わる" test $RC -ne 0
shows "読めないフォルダー: 知らせる" "読めないフォルダーがあります"
new_home gh; repo app app
for FAKE_GH in offline someone; do
    run
    assert "gh が $FAKE_GH: 0 以外で終わる" test $RC -ne 0
    hides "gh が $FAKE_GH: 見つからなかったとは言わない" "見つかりませんでした"
done

echo ""
echo "合格: $PASSED / 不合格: $FAILED"
[ $FAILED -eq 0 ]
