#!/bin/zsh
#
# ファイル名: install-test.zsh
# 説明: install.zsh を、仮の HOME と偽の brew で確かめる。この PC には何も入れない
# 依存: install.zsh, jq
# 実行: make install-test

[ -n "$SETUP_DIR" ] || { echo "Usage: make install-test"; exit 1; }

ROOT="$(mktemp -d)" || exit 1
trap 'command rm -rf "$ROOT"' EXIT
STUBS="$ROOT/stubs"
declare -i PASSED=0 FAILED=0

ok() { echo "  ✔ $1"; PASSED+=1 }
ng() { echo "  ✖ $1"; FAILED+=1; echo "$OUT" | sed 's/^/      /' }
# 引数1: 説明、引数2以降: 成功すれば合格のコマンド
assert() { local label=$1; shift; "$@" >/dev/null 2>&1 && ok "$label" || ng "$label" }
refute() { local label=$1; shift; "$@" >/dev/null 2>&1 && ng "$label" || ok "$label" }

mkdir -p "$STUBS"
ln -s "$(whence -p jq)" "$STUBS/jq"
# 入れたものを $STATE に記録する。FAKE_FAIL の「名前=出力」に当たるものは失敗する
cat > "$STUBS/brew" <<'STUB'
#!/bin/bash
case "$1 $2" in
    "list --formula") cat "$STATE/formula" ;;
    "list --cask") cat "$STATE/cask" ;;
    "info --cask")
        case "$4" in
            stats) echo '{"casks":[{"artifacts":[{"app":["Stats.app"]}]}]}' ;;
            font-*) echo '{"casks":[{"artifacts":[{"font":["Sample.ttf"]},{"font":["Sample Bold.ttf"]}]}]}' ;;
            *) echo '{"casks":[{"artifacts":[{"uninstall":[{"quit":"x"}]}]}]}' ;;
        esac ;;
    update*) [ -z "$FAKE_UPDATE_FAIL" ] ;;
    install*)
        kind=formula; [ "$2" = --cask ] && kind=cask
        pkg="${@: -1}"
        echo "$pkg ask=$HOMEBREW_NO_ASK" >> "$STATE/calls"
        if [ "${FAKE_FAIL%%=*}" = "$pkg" ]; then echo "${FAKE_FAIL#*=}" >&2; exit 1; fi
        echo "$pkg" >> "$STATE/$kind" ;;
    *) exit 1 ;;
esac
STUB
chmod +x "$STUBS/brew"

new_pc() {
    PC="$ROOT/$1"
    mkdir -p "$PC/home" "$PC/apps" "$PC/state" "$PC/logs"
    touch "$PC/state"/{formula,cask,calls}
}

# 引数: make に渡すもの。追加の環境変数は EXTRA_ENV に入れる
run_make() {
    : > "$PC/state/calls"
    OUT="$(env -i HOME="$PC/home" PATH="${STUB_PATH-$STUBS:}/usr/bin:/bin" STATE="$PC/state" APPS_DIR="$PC/apps" \
        BREW_BIN="$ROOT/no-brew" $EXTRA_ENV \
        make --no-print-directory -C "$SETUP_DIR" LOG_DIR="$PC/logs" "$@" 2>&1)"
    RC=$?
}

calls() { wc -l < "$PC/state/calls" | tr -d ' ' }
TOTAL=$(jq '[.formula.packages[], .cask.groups[][]] | length' "$PACKAGES_JSON")
EXTRA_ENV=()

echo "dry-run は、何も入れない"
new_pc dry
run_make dry-run
assert "正常に終わる" test $RC -eq 0
assert "brew install を呼ばない" test "$(calls)" = 0
assert "HOME に何も作らない" test -z "$(ls -A "$PC/home")"
assert "すべての予定を出す" test "$(grep -c 'Would install' <<< "$OUT")" = "$TOTAL"

echo "すべて入る"
new_pc clean
run_make install
assert "正常に終わる" test $RC -eq 0
assert "$TOTAL 件を入れる" test "$(calls)" = "$TOTAL"
assert "パスワードが要るものを最初に入れる" test "$(head -2 "$PC/state/calls" | sed 's/ .*//' | sort | xargs)" = "docker-desktop zoom"
assert "パスワードを聞くことを先に知らせる" grep -q '管理者のパスワードを 2 回ほど' <<< "$OUT"
assert "Homebrew の y/n を止める" test "$(grep -c 'ask=1$' "$PC/state/calls")" = "$TOTAL"
assert "設定ファイルをリンクする" test -L "$PC/home/.config/cmux/cmux.json"
run_make install
assert "2 回目も正常に終わる" test $RC -eq 0
assert "2 回目は何も入れない" test "$(calls)" = 0
refute "2 回目はパスワードの案内を出さない" grep -q '管理者のパスワード' <<< "$OUT"

echo "一部が失敗したら、理由と次の一手を出す"
new_pc fail
EXTRA_ENV=("FAKE_FAIL=zoom=sudo: a password is required"); run_make install
assert "0 以外で終わる" test $RC -ne 0
assert "ほかは入る" test "$(cat "$PC/state/formula" "$PC/state/cask" | wc -l | tr -d ' ')" = $((TOTAL - 1))
assert "名前とパスワードの理由を出す" grep -q 'zoom: 管理者のパスワードが入力されませんでした' <<< "$OUT"
assert "次の一手を出す" grep -q '→ もう一度 make install' <<< "$OUT"
new_pc fail-download
EXTRA_ENV=("FAKE_FAIL=notion=curl: (6) Could not resolve host"); run_make install
assert "ダウンロードの失敗と分かる" grep -q 'notion: ダウンロードに失敗しました' <<< "$OUT"
EXTRA_ENV=("FAKE_FAIL=cmux=Error: something broke"); new_pc fail-config; run_make install
assert "ほかの失敗は Error の行を出す" grep -q 'cmux: Error: something broke' <<< "$OUT"
refute "失敗したものの設定ファイルは置かない" test -e "$PC/home/.config/cmux/cmux.json"
EXTRA_ENV=(FAKE_UPDATE_FAIL=1); new_pc update; run_make install; EXTRA_ENV=()
assert "brew update の失敗だけなら、正常に終わる" test $RC -eq 0

echo "Homebrew 以外で入れたものは飛ばす"
new_pc unmanaged
mkdir -p "$PC/apps/Stats.app" "$PC/home/Library/Fonts"; touch "$PC/home/Library/Fonts/Sample.ttf"
run_make install
assert "正常に終わる" test $RC -eq 0
refute "アプリを入れ直さない" grep -q '^stats ' "$PC/state/calls"
refute "フォントを入れ直さない" grep -q '^font-' "$PC/state/calls"

echo "カテゴリを選べる"
new_pc formula; run_make install-formula
assert "Formula だけを入れる" test ! -s "$PC/state/cask" -a -s "$PC/state/formula"
new_pc cask; run_make install-cask
assert "Cask だけを入れる" test ! -s "$PC/state/formula" -a -s "$PC/state/cask"

echo "Homebrew が PATH にない"
new_pc path
printf '#!/bin/sh\n' > "$ROOT/brew-bin"; chmod +x "$ROOT/brew-bin"
STUB_PATH="" EXTRA_ENV=("BREW_BIN=$ROOT/brew-bin")
run_make install
assert "0 以外で終わる" test $RC -ne 0
assert "PATH に入れる方法を出す" grep -q 'shellenv zsh' <<< "$OUT"

echo ""
echo "合格: $PASSED / 不合格: $FAILED"
[ $FAILED -eq 0 ]
