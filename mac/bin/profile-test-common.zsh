#!/bin/zsh
#
# ファイル名: profile-test-common.zsh
# 説明: 私用の設定と状態の確認のテストで使う、仮の HOME・偽のコマンド・合否の判定
# 依存: git, jq
# 実行: 他のテストから source される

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
        rev-parse)
            [ -z "$GIT_DIR" ] || exit 128
            if [ "$4" = --git-common-dir ]; then
                [ ! -f "$2/.git/config" ] || { echo .git; exit; }
            else
                [ -f "$2/.git/fake-ok" ]; exit
            fi ;;
        var) [ ! -f "$2/.git/fake-ident" ] || { cat "$2/.git/fake-ident"; exit; } ;;
        log) echo "abc1234 2026-01-01"; exit ;;
    esac
fi
exec /usr/bin/git "$@"
STUB

    # 入れたコマンドを、仮の HOME の bin に置く
    cat > "$STUBS/brew" <<'STUB'
#!/bin/bash
echo "brew $* ask=$HOMEBREW_NO_ASK" >> "$CALLS"
if [ "$1" = list ]; then
    [ -z "$FAKE_BREW_LIST_FAIL" ] || exit 1
    jq -r '(.formula.packages[], .cask.groups[][]) | .name' "$PACKAGES_JSON" | grep -vxF "${FAKE_MISSING:-なし}" | head -n "${FAKE_INSTALLED:-99}"
    exit
fi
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
    # FAKE_FILEVAULT: on / off / broken（読めない）
    cat > "$STUBS/fdesetup" <<'STUB'
#!/bin/bash
case "$FAKE_FILEVAULT" in
    on) echo 'FileVault is On.' ;;
    off) echo 'FileVault is Off.' ;;
    *) echo 'Error' >&2; exit 1 ;;
esac
STUB
    chmod +x "$STUBS"/{claude,gh,git,brew,fdesetup}
    # gh は brew で入るまで見えないようにする
    mkdir -p "$ROOT/path"
    ln -s "$STUBS"/{jq,claude,git,brew,fdesetup} "$ROOT/path/"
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
FAKE_GH=none FAKE_FILEVAULT=on EXTRA_ENV=()
run_make() {
    : > "$CALLS"
    OUT="$(env -i HOME="$HOME_DIR" PATH="$HOME_DIR/bin:$ROOT/path:/usr/bin:/bin:/usr/sbin:/sbin" CALLS="$CALLS" \
        STUBS="$STUBS" GIT_CONFIG_NOSYSTEM=1 FAKE_GH="$FAKE_GH" FAKE_FILEVAULT="$FAKE_FILEVAULT" \
        APPS_DIR="$ROOT/apps" BREW_BIN="$ROOT/no-brew" $EXTRA_ENV \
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
