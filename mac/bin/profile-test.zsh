#!/bin/zsh
#
# ファイル名: profile-test.zsh
# 説明: 私用と会社用の分離を、仮の HOME で確かめる。この PC の設定は変えない
#       claude・gh・brew・fnm は偽物に差し替え、ネットワークには出ない
# 依存: profile.zsh, git, jq
# 実行: make profile-test

[ -n "$SETUP_DIR" ] || { echo "Usage: make profile-test"; exit 1; }

ROOT="$(mktemp -d)" || exit 1
trap 'command rm -rf "$ROOT"' EXIT
STUBS="$ROOT/stubs"
CALLS="$ROOT/calls.log"
declare -i PASSED=0 FAILED=0

ok() { echo "  ✔ $1"; PASSED+=1 }
ng() { echo "  ✖ $1"; FAILED+=1; echo "$OUT" | sed 's/^/      /' }
# 引数1: 説明、引数2以降: 成功すれば合格のコマンド
assert() { local label=$1; shift; "$@" >/dev/null 2>&1 && ok "$label" || ng "$label" }
refute() { local label=$1; shift; "$@" >/dev/null 2>&1 && ng "$label" || ok "$label" }
shows() { assert "$1" grep -qF -- "$2" <<< "$OUT" }
hides() { refute "$1" grep -qF -- "$2" <<< "$OUT" }
last_line_is_next() { assert "$1: 最後に次の一手を出す" test "$(grep -vE '^(make: |$)' <<< "$OUT" | tail -1 | cut -c1)" = "→" }

make_stubs() {
    mkdir -p "$STUBS"
    ln -s "$(whence -p jq)" "$STUBS/jq"

    # 登録を ~/.claude.json に書く
    cat > "$STUBS/claude" <<'STUB'
#!/bin/bash
echo "claude $*" >> "$CALLS"
[ "$1 $2 $3 $4" = "mcp add-json --scope user" ] || exit 1
[ -f "$HOME/.claude.json" ] || echo '{}' > "$HOME/.claude.json"
jq --arg n "$5" --argjson v "$6" '.mcpServers[$n] = $v' "$HOME/.claude.json" > "$HOME/.claude.json.tmp" \
    && mv "$HOME/.claude.json.tmp" "$HOME/.claude.json"
STUB

    # FAKE_GH: none（未ログイン）/ agent / human / both（使用中は AI 用）/ other / expired / offline / broken（読めない）
    cat > "$STUBS/gh" <<'STUB'
#!/bin/bash
account() { echo "{\"state\":\"$1\",\"active\":$2,\"login\":\"$3\",\"error\":\"$4\"}"; }
case "$1 $2" in
    "auth status")
        case "$FAKE_GH" in
            none) echo '{"hosts":{}}'; exit ;;
            broken) echo 'unknown flag: --json' >&2; exit 1 ;;
            agent) a="$(account success true snoozers-agent)" ;;
            human) a="$(account success true snoozers)" ;;
            both) a="$(account success true snoozers-agent),$(account success false snoozers)" ;;
            other) a="$(account success true someone)" ;;
            expired) a="$(account error true snoozers-agent 'HTTP 401: Bad credentials')" ;;
            offline) a="$(account error true snoozers-agent 'dial tcp: no such host')" ;;
        esac
        echo "{\"hosts\":{\"github.com\":[$a]}}" ;;
    "auth setup-git")
        echo "gh $*" >> "$CALLS"
        printf '[credential "https://github.com"]\n\thelper = "!f() { echo username=snoozers-agent; echo password=dummy-password; }; f"\n' >> "$HOME/.gitconfig" ;;
    "repo clone")
        echo "gh $*" >> "$CALLS"
        [ "$FAKE_CLONE_FAIL" = "$3" ] && exit 1
        mkdir -p "$4/.git" && touch "$4/.git/fake-ok"
        if [ "$3" = snoozers/agent-skills ]; then
            mkdir -p "$4/sample" "$4/second"
            touch "$4"/{sample,second}/SKILL.md
            cat > "$4/setup.sh" <<'SETUP'
echo "setup.sh" >> "$CALLS"
mkdir -p ~/.claude/skills
ln -sfn ~/agent-skills/sample ~/.claude/skills/sample
[ -z "$FAKE_SETUP_FAIL" ] || exit 1
ln -sfn ~/agent-skills/second ~/.claude/skills/second
SETUP
        fi ;;
    *) exit 1 ;;
esac
STUB

    # 偽の clone の中を見るときだけ答え、ほかは本物の git に渡す
    cat > "$STUBS/git" <<'STUB'
#!/bin/bash
if [ "$1" = -C ] && [ -d "$2/.git" ]; then
    case "$3" in
        rev-parse) [ -f "$2/.git/fake-ok" ]; exit ;;
        log) echo "abc1234 2026-01-01"; exit ;;
    esac
fi
exec /usr/bin/git "$@"
STUB

    # 入れたコマンドを、仮の HOME の bin に置く
    cat > "$STUBS/brew" <<'STUB'
#!/bin/bash
echo "brew $* ask=$HOMEBREW_NO_ASK" >> "$CALLS"
pkg="${@: -1}"
[ "$FAKE_BREW_FAIL" = "$pkg" ] && exit 1
mkdir -p "$HOME/bin"
case "$pkg" in
    gh) ln -s "$STUBS/gh" "$HOME/bin/gh" ;;
    awscli) ln -s /usr/bin/true "$HOME/bin/aws" ;;
    uv) ln -s /usr/bin/true "$HOME/bin/uvx" ;;
    fnm) cat > "$HOME/bin/fnm" <<'FNM'
#!/bin/bash
echo "fnm $*" >> "$CALLS"
case "$1" in
    default) mkdir -p "$HOME/.local/share/fnm/aliases"; [ -e "$HOME/.local/share/fnm/aliases/default" ] ;;
    install) mkdir -p "$HOME/.local/share/fnm/aliases"; touch "$HOME/.local/share/fnm/aliases/default" ;;
    env) echo 'export FNM_READY=1' ;;
esac
FNM
        chmod +x "$HOME/bin/fnm" ;;
esac
STUB
    chmod +x "$STUBS"/{claude,gh,git,brew}
    # gh は brew で入るまで見えないようにする
    mkdir -p "$ROOT/path"
    ln -s "$STUBS"/{jq,claude,git,brew} "$ROOT/path/"
}

# 新しい PC に近い HOME を作る（dotfiles は clone 済み、もとの設定が少しある）
new_home() {
    HOME_DIR="$ROOT/home-$1"
    mkdir -p "$HOME_DIR/dotfiles/claude/cmux-state" "$HOME_DIR/.claude"
    printf '[core]\n\teditor = vim' > "$HOME_DIR/.gitconfig"
    printf '# もとの設定\n' > "$HOME_DIR/.zshrc_local"
    printf '{"numStartups":1}\n' > "$HOME_DIR/.claude.json"
    : > "$CALLS"
}

# 仮の HOME で make を動かす。環境は空から作り、PATH に Homebrew を入れない。
# 本物の claude・gh・brew・fnm には届かない
FAKE_GH=none EXTRA_ENV=()
run_make() {
    : > "$CALLS"
    OUT="$(env -i HOME="$HOME_DIR" PATH="$HOME_DIR/bin:$ROOT/path:/usr/bin:/bin:/usr/sbin:/sbin" CALLS="$CALLS" \
        STUBS="$STUBS" GIT_CONFIG_NOSYSTEM=1 FAKE_GH="$FAKE_GH" $EXTRA_ENV \
        make --no-print-directory -C "$SETUP_DIR" "$@" 2>&1)"
    RC=$?
}

# 仮の HOME で本物の git に聞く
ask_git() { env -i HOME="$HOME_DIR" PATH=/usr/bin:/bin GIT_CONFIG_NOSYSTEM=1 git -C "$HOME_DIR" "$@" }

# HOME の中身すべて（ファイルの内容、フォルダー、リンク先）
snapshot() {
    (cd "$HOME_DIR" && { find . -type f -exec shasum {} +; find . -type d; find . -type l -exec stat -f '%N -> %Y' {} +; } | sort)
}

# 引数1: 説明、引数2: 前の snapshot
assert_untouched() {
    assert "$1: HOME が 1 つも変わらない" test "$2" = "$(snapshot)"
    refute "$1: インストール・登録・clone をしない" grep -qE 'install|clone|add-json|setup-git|setup.sh' "$CALLS"
}

make_stubs

echo "選ばなければ、何も入らない"
new_home none; BEFORE="$(snapshot)"
for args in "" "PROFILE=" "PROFILE=Private"; do
    run_make profile $args
    assert "「$args」はエラーで止まる" test $RC -ne 0
    assert_untouched "「$args」" "$BEFORE"
done
last_line_is_next "指定なし"
EXTRA_ENV=(PROFILE=private); run_make profile; EXTRA_ENV=()
assert "環境変数だけの指定ではエラーで止まる" test $RC -ne 0
assert_untouched "環境変数だけ" "$BEFORE"

echo "会社用では、私用の設定が 1 つも入らない"
new_home work; BEFORE="$(snapshot)"
for FAKE_GH in none agent; do
    run_make profile PROFILE=work
    assert "gh が $FAKE_GH: 正常に終わる" test $RC -eq 0
    assert_untouched "gh が $FAKE_GH" "$BEFORE"
done
refute "コミットの作者が私用にならない" grep -q snoozers <<< "$(ask_git var GIT_AUTHOR_IDENT 2>&1)"

echo "dry-run は、何も変えない"
new_home private; BEFORE="$(snapshot)"; FAKE_GH=none
run_make profile-dry-run PROFILE=private
assert "正常に終わる" test $RC -eq 0
shows "予定を表示する" '予定: ~/.gitconfig'
hides "予定のものを済みと表示しない" '✔ git の作者'
assert_untouched "dry-run" "$BEFORE"

echo "1 回目は、ログインの前まで進んで止まる"
run_make profile PROFILE=private
assert "失敗にしない" test $RC -eq 0
shows "AI 用のアカウントでのログインを案内する" 'gh auth login --hostname github.com'
last_line_is_next "未ログイン"
refute "clone しない" grep -q 'repo clone' "$CALLS"
assert "必要なコマンドを入れる" test "$(grep -c '^brew install' "$CALLS")" = 4
assert "Node.js を入れる" grep -q '^fnm install --lts' "$CALLS"
assert "コミットの作者が snoozers の noreply になる" grep -q '^snoozers <[0-9]*+snoozers@users.noreply.github.com>' <<< "$(ask_git var GIT_AUTHOR_IDENT)"
assert "もとの git の設定が残る" test "$(ask_git var GIT_EDITOR)" = vim
assert "SSH の URL が HTTPS に読み替わる" test "$(ask_git ls-remote --get-url git@github.com:snoozers/setup.git)" = "https://github.com/snoozers/setup.git"
assert "MCP が 4 つ登録される" test "$(jq '.mcpServers | length' "$HOME_DIR/.claude.json")" = 4
assert "GitHub の MCP は入れない" test "$(jq '[.mcpServers | keys[] | select(test("github"; "i"))] | length' "$HOME_DIR/.claude.json")" = 0
assert "もとの ~/.zshrc_local が残る" grep -qx '# もとの設定' "$HOME_DIR/.zshrc_local"
assert "cmux-state がリンクされる" test -d "$HOME_DIR/.claude/skills/cmux-state/"

echo "ログイン後の 2 回目で、最後まで進む"
FAKE_GH=agent; run_make profile PROFILE=private
assert "正常に終わる" test $RC -eq 0
refute "済んだものをやり直さない" grep -qE '^(brew|claude|fnm install)' "$CALLS"
assert "git の認証を gh につなぐ" grep -q 'auth setup-git' "$CALLS"
assert "2 つだけ clone する" test "$(grep 'repo clone' "$CALLS" | awk '{print $4}' | xargs)" = "snoozers/external-brain snoozers/agent-skills"
assert "skill がリンクされる" test -L "$HOME_DIR/.claude/skills/sample"
hides "パスワードを表示しない" dummy-password

echo "3 回目は、何も変わらない"
BEFORE="$(snapshot)"; run_make profile PROFILE=private
assert "正常に終わる" test $RC -eq 0
assert_untouched "3 回目" "$BEFORE"

echo "人の認証やトークンがあれば、何も入れずに止まる"
new_home danger; BEFORE="$(snapshot)"
mkdir -p "$HOME_DIR/bin"; ln -s "$STUBS/gh" "$HOME_DIR/bin/gh"; BEFORE="$(snapshot)"
for FAKE_GH in human both broken; do
    run_make profile PROFILE=private
    assert "gh が $FAKE_GH: 失敗にする" test $RC -ne 0
    assert_untouched "gh が $FAKE_GH" "$BEFORE"
    last_line_is_next "gh が $FAKE_GH"
done
FAKE_GH=agent
for name in GH_TOKEN GITHUB_TOKEN GITHUB_PAT; do
    EXTRA_ENV=($name=dummy-value); run_make profile PROFILE=private; EXTRA_ENV=()
    assert "$name: 失敗にする" test $RC -ne 0
    assert_untouched "$name" "$BEFORE"
    hides "$name: 値を表示しない" dummy-value
done
printf '\n[credential]\n\thelper = "!f() { echo username=snoozers; echo password=dummy-password; }; f"\n' >> "$HOME_DIR/.gitconfig"
BEFORE="$(snapshot)"; run_make profile PROFILE=private
assert "git が snoozers: 失敗にする" test $RC -ne 0
assert_untouched "git が snoozers" "$BEFORE"

echo "gh がない PC に人のログインが残っていれば、gh を入れたところで止まる"
for FAKE_GH in human both; do
    new_home "late-$FAKE_GH"
    run_make profile PROFILE=private
    assert "$FAKE_GH: 失敗にする" test $RC -ne 0
    refute "$FAKE_GH: 登録・clone をしない" grep -qE 'clone|add-json|setup-git|setup.sh' "$CALLS"
    refute "$FAKE_GH: ~/.gitconfig を変えない" grep -q include "$HOME_DIR/.gitconfig"
done

echo "fnm を使ったことがない PC でも、dry-run は何も変えない"
FAKE_GH=none; new_home fnm
env -i HOME="$HOME_DIR" PATH=/usr/bin:/bin CALLS="$CALLS" STUBS="$STUBS" "$STUBS/brew" install fnm
BEFORE="$(snapshot)"; run_make profile-dry-run PROFILE=private
assert_untouched "fnm だけある" "$BEFORE"
shows "Node.js の予定を出す" '予定: Node.js'

echo "GitHub の状態が違えば、clone しない"
for FAKE_GH in other offline expired; do
    new_home "gh-$FAKE_GH"
    mkdir -p "$HOME_DIR/bin"; ln -s "$STUBS/gh" "$HOME_DIR/bin/gh"
    run_make profile PROFILE=private
    refute "$FAKE_GH: clone しない" grep -q 'repo clone' "$CALLS"
    last_line_is_next "$FAKE_GH"
    case $FAKE_GH in
        expired) assert "expired: ログインを案内する" test $RC -eq 0 ;;
        *) assert "$FAKE_GH: 失敗にする" test $RC -ne 0; hides "$FAKE_GH: 未ログインとは言わない" 'あなたの番' ;;
    esac
done

echo "一部が失敗しても、残りを進めて知らせる"
FAKE_GH=agent; new_home fail; EXTRA_ENV=(FAKE_CLONE_FAIL=snoozers/agent-skills FAKE_BREW_FAIL=uv); run_make profile PROFILE=private; EXTRA_ENV=()
assert "失敗にする" test $RC -ne 0
shows "件数を出す" '✖ 2 件が失敗しました'
assert "ほかの clone は終わる" test -d "$HOME_DIR/external-brain"
refute "clone できなければ setup.sh を動かさない" grep -qx 'setup.sh' "$CALLS"
last_line_is_next "一部が失敗"
run_make profile PROFILE=private
assert "もう一度実行すると、残りが入る" test $RC -eq 0 -a -L "$HOME_DIR/.claude/skills/sample"
command rm "$HOME_DIR/.claude/skills/second"; EXTRA_ENV=(FAKE_SETUP_FAIL=1); run_make profile PROFILE=private; EXTRA_ENV=()
assert "setup.sh が途中で失敗したら、失敗にする" test $RC -ne 0
run_make profile PROFILE=private
assert "次の実行で、残りの skill もリンクする" test $RC -eq 0 -a -L "$HOME_DIR/.claude/skills/second"
command rm "$HOME_DIR/external-brain/.git/fake-ok"; run_make profile PROFILE=private
assert "途中で切れた clone は失敗にする" test $RC -ne 0
assert "途中で切れた clone を消さない" test -d "$HOME_DIR/external-brain/.git"

echo "cmux が claude を上書きしても、私用のプラグイン設定が付く"
# 引数: cmux の代わりに precmd で claude() を上書きするか（1 か空）、claude に渡す引数
ask_claude() {
    local cmux=$1
    shift
    env -i HOME="$HOME_DIR" PATH=/usr/bin:/bin CMUX="$cmux" /bin/zsh -fc '
        autoload -Uz add-zsh-hook
        fake_cmux() { [ -z "$CMUX" ] || claude() { echo "cmux $*" } }
        add-zsh-hook precmd fake_cmux
        command() { [ "$1" != -v ] || return; shift; echo "direct $*" }
        source "$1"; shift
        for f in $precmd_functions; do $f; done
        claude "$@"' - "$SETUP_DIR/private/zshrc_local.zsh" "$@"
}
SETTINGS="--settings $HOME_DIR/dotfiles/claude/settings.private.json"
OUT="$(ask_claude 1 -c)"; assert "cmux の中" test "$OUT" = "cmux $SETTINGS -c"
OUT="$(ask_claude "" -c)"; assert "cmux の外" test "$OUT" = "direct $SETTINGS -c"
OUT="$(ask_claude 1 mcp list)"; assert "サブコマンドには付けない" test "$OUT" = "cmux mcp list"

echo ""
echo "合格: $PASSED / 不合格: $FAILED"
[ $FAILED -eq 0 ]
