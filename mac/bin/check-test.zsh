#!/bin/zsh
#
# ファイル名: check-test.zsh
# 説明: 状態の確認（make check）を、仮の HOME で確かめる。この PC の設定は変えない
#       偽のコマンドを使い、ネットワークには出ない
# 依存: check.zsh, profile.zsh, profile-test-common.zsh
# 実行: make check-test

[ -n "$SETUP_DIR" ] || { echo "Usage: make check-test"; exit 1; }

source "$SETUP_DIR/bin/profile-test-common.zsh"

# 引数1: 説明、引数2: 次の一手に含まれる文
next_is() {
    assert "$1: 次の一手は 1 つだけ" test "$(grep -c '^→' <<< "$OUT")" = 1
    assert "$1: 次は「$2」" grep -qF -- "$2" <<< "$(grep '^→ 次: ' <<< "$OUT")"
}
# 引数1: 説明、引数2: 終了コード（make は「Error 番号」と表示する）
exits() {
    if [ "$2" = 0 ]; then
        assert "$1: 終了コード 0" test $RC -eq 0
    else
        assert "$1: 終了コード $2" grep -qE "Error $2\$" <<< "$OUT"
    fi
}
check() { run_make check PROFILE=$1 }

# make install と dotfiles の setup.sh が終わった HOME を作る
new_ready_home() {
    new_home "$1"
    local file source target
    mkdir -p "$HOME_DIR/.oh-my-zsh"
    touch "$HOME_DIR/.oh-my-zsh/oh-my-zsh.sh"
    for file in .zshrc .zshenv .zprofile .vimrc; do
        ln -s "$HOME_DIR/dotfiles/$file" "$HOME_DIR/$file"
    done
    ln -s "$HOME_DIR/dotfiles/claude/settings.json" "$HOME_DIR/.claude/settings.json"
    jq -r '(.formula.packages[], .cask.groups[][]) | .configs[]? | [.source, .target] | @tsv' "$SETUP_DIR/brew-packages.json" \
        | while IFS=$'\t' read -r source target; do
            target="$HOME_DIR/${target#\~/}"
            mkdir -p "${target:h}" && ln -s "$SETUP_DIR/$source" "$target"
        done
}
# さらに make profile まで終わった HOME を作る（1 回だけ作り、あとは同じ場所に戻す）
new_private_home() {
    FAKE_GH=agent
    if [ ! -d "$ROOT/private-home" ]; then
        new_ready_home private
        run_make profile PROFILE=private
        ln -s /usr/bin/true "$HOME_DIR/bin/npx"
        cp -a "$HOME_DIR" "$ROOT/private-home"
        return
    fi
    HOME_DIR="$ROOT/home-private"
    command rm -rf "$HOME_DIR"
    cp -a "$ROOT/private-home" "$HOME_DIR"
}
# push 先を決めた偽のリポジトリを作る。引数1: フォルダー名、引数2: push 先、引数3: push 先の名前
fake_repo() {
    mkdir -p "$HOME_DIR/$1/.git"
    printf '[remote "%s"]\n\turl = %s\n' "${3:-origin}" "$2" > "$HOME_DIR/$1/.git/config"
}

make_stubs

echo "PROFILE を指定しなければ、調べずに止まる"
new_home none; BEFORE="$(snapshot)"
for args in "" "PROFILE=" "PROFILE=Private"; do
    run_make check $args
    exits "「$args」" 2
    shows "「$args」: 打つものを出す" 'make check PROFILE=private'
done
EXTRA_ENV=(PROFILE=private); run_make check; EXTRA_ENV=()
exits "環境変数だけ" 2
assert_untouched "指定なし" "$BEFORE"

echo "段階の順に、次の一手を 1 つだけ出す"
new_home stages; FAKE_FILEVAULT=off; check private
exits "何も終わっていない" 0
next_is "FileVault がオフ" "FileVault をオンにする"
FAKE_FILEVAULT=on; check private
shows "段階 3 と 4 の両方が残る" '✖ 段階 4'
next_is "段階 3 と 4 が残る" "make install"
new_ready_home ready; check private
exits "段階 4 が残る" 0
shows "段階 3 は済み" '✔ 段階 3'
next_is "段階 4 が残る" "make profile PROFILE=private"
command rm "$HOME_DIR/.zshrc"; check private
next_is "dotfiles のリンクがない" "bash ~/dotfiles/bin/setup.sh"

echo "make profile の途中では、ログインを案内する"
new_ready_home login; FAKE_GH=none; run_make profile PROFILE=private
ln -s /usr/bin/true "$HOME_DIR/bin/npx"; check private
exits "未ログイン" 0
shows "未ログイン" 'GitHub にログインしていません'
next_is "未ログイン" "ログインのしかたを案内します"

echo "make profile が終わっていれば、すべて済みになる"
new_private_home; BEFORE="$(snapshot)"; check private
exits "すべて済み" 0
for stage in 2 3 4; do shows "段階 $stage が済み" "✔ 段階 $stage"; done
hides "問題がない" '✖'
next_is "すべて済み" "まだ古い Mac を初期化しないで"
assert_untouched "private" "$BEFORE"
hides "パスワードを表示しない" dummy-password

echo "段階 4 の 1 つが欠けても見つける"
# 引数1: 説明、引数2: 仮の HOME で動かして欠けさせるコマンド、引数3: 表示、引数4: 次の一手、引数5: 終了コード
broken() {
    new_private_home
    (cd "$HOME_DIR" && eval "$2")
    check private
    shows "$1" "$3"
    next_is "$1" "$4"
    exits "$1" "$5"
}
P="make profile PROFILE=private"
broken "コマンド" 'rm bin/uvx' 'コマンドがありません: uvx' "$P" 0
broken "Node.js" 'rm -r .local/share/fnm' 'Node.js がありません' "$P" 0
broken "npx" 'rm bin/npx' 'npx が、このターミナルから使えません' "新しいターミナルを開く" 0
broken "git の設定" 'grep -v private/gitconfig .gitconfig > g; mv g .gitconfig' '私用の git の設定' "$P" 0
broken "作者の上書き" 'printf "[user]\n\tname = other\n" >> .gitconfig' '上書きされています' ".gitconfig の [user]" 1
broken "シェルの設定" ': > .zshrc_local' '私用のシェルの設定' "$P" 0
broken "cmux-state" 'rm .claude/skills/cmux-state' 'cmux-state' "$P" 0
broken "cmux-state がない古い dotfiles" 'rm -r dotfiles/claude/cmux-state' '~/dotfiles に claude/cmux-state がありません' "git -C ~/dotfiles pull" 0
broken "settings.json" 'rm .claude/settings.json' '~/.claude/settings.json' "bash ~/dotfiles/bin/setup.sh" 0
broken "別の場所への settings.json" 'ln -sf /nowhere .claude/settings.json' 'dotfiles ではない場所へのリンク' "rm ~/.claude/settings.json" 0
broken "途中で止まった oh-my-zsh" 'rm .oh-my-zsh/oh-my-zsh.sh' '~/.oh-my-zsh' "bash ~/dotfiles/bin/setup.sh" 0
broken "コミッターの上書き" 'printf "[committer]\n\tname = other\n" >> .gitconfig' '上書きされています' ".gitconfig の [user]" 1
broken "リポジトリの中での作者の上書き" 'echo "other <a@example.com> 0 +0000" > external-brain/.git/fake-ident' '~/external-brain の中で' "external-brain/.git/config" 1
broken "git のリポジトリではない" 'rm -r agent-skills/.git' '~/agent-skills は、clone が途中' "中を見て" 1
broken "MCP" 'echo "{}" > .claude.json' 'MCP がありません: aws-mcp、context7、drawio、notion' "$P" 0
broken "GitHub の MCP" 'jq ".mcpServers.gh = {url: \"https://api.githubcopilot.com/mcp\", x: \"dummy-value\"}" .claude.json > c; mv c .claude.json' 'GitHub の MCP（gh）' "claude mcp remove --scope user gh" 1
hides "GitHub の MCP: 値を表示しない" dummy-value
broken "1 つのフォルダーだけの GitHub の MCP" 'mkdir "my app"; jq ".projects[\"$HOME_DIR/my app\"].mcpServers.github = {}" .claude.json > c; mv c .claude.json' '~/my app だけで使う GitHub の MCP（github）' "/my\\ app && claude mcp remove --scope local github" 1
broken "壊れた ~/.claude.json" 'echo "{" > .claude.json' '~/.claude.json を読めない' "claude を起動" 1
broken "git の認証" 'grep -v username= .gitconfig > g; mv g .gitconfig' 'git の認証が gh につながっていません' "$P" 0
broken "clone がない" 'rm -r external-brain' '~/external-brain がありません' "$P" 0
broken "途中で切れた clone" 'rm external-brain/.git/fake-ok' 'clone が途中で止まったか' "中を見て" 1
broken "一部の skill" 'rm .claude/skills/second' '自作の skill がリンクされていません' "$P" 0

new_private_home
jq '.mcpServers.serena = {command: "uvx", args: ["--from", "git+https://github.com/example/serena"]}' "$HOME_DIR/.claude.json" > "$ROOT/c"
mv "$ROOT/c" "$HOME_DIR/.claude.json"; check private
exits "GitHub から入れただけの MCP は、問題にしない" 0
jq '.projects["/nowhere"].mcpServers.github = {}' "$HOME_DIR/.claude.json" > "$ROOT/c"
mv "$ROOT/c" "$HOME_DIR/.claude.json"; check private
exits "もうないフォルダーに登録した MCP は、問題にしない" 0
EXTRA_ENV=(GIT_DIR=/nowhere GIT_WORK_TREE=/nowhere); check private; EXTRA_ENV=()
exits "呼び出し元の GIT_DIR に影響されない" 0
next_is "呼び出し元の GIT_DIR に影響されない" "まだ古い Mac を初期化しないで"

echo "危険があれば、段階より先に出す"
new_private_home; FAKE_FILEVAULT=off
for name in GH_TOKEN GITHUB_TOKEN GITHUB_PAT; do
    EXTRA_ENV=($name=dummy-value); check private; EXTRA_ENV=()
    exits "$name" 1
    shows "$name を知らせる" "環境変数 $name があります"
    hides "$name: 値を表示しない" dummy-value
    next_is "$name" "上の「直し方」"
done
for FAKE_GH in human both; do
    check private
    exits "gh が $FAKE_GH" 1
    shows "gh が $FAKE_GH" 'gh auth logout --hostname github.com --user snoozers'
    next_is "gh が $FAKE_GH" "上の「直し方」"
done
FAKE_GH=agent FAKE_FILEVAULT=on
sed -i '' 's/username=snoozers-agent/username=snoozers/' "$HOME_DIR/.gitconfig"; check private
exits "git が人のアカウント" 1
shows "git が人のアカウント" 'キーチェーンアクセス'

echo "調べられないときは、済みとも未ログインとも言わない"
new_private_home
for FAKE_GH in broken offline; do
    check private
    exits "gh が $FAKE_GH" 1
    hides "gh が $FAKE_GH: 未ログインと言わない" 'ログインしていません'
    hides "gh が $FAKE_GH: 済みと言わない" '初期化しないで'
done
FAKE_GH=other; check private; exits "別のアカウント" 1; next_is "別のアカウント" "--user someone"
FAKE_GH=expired; check private; exits "期限切れ" 0; next_is "期限切れ" "ログインのしかた"
FAKE_GH=agent FAKE_FILEVAULT=broken; check private; exits "FileVault を読めない" 1; FAKE_FILEVAULT=on
EXTRA_ENV=(FAKE_BREW_LIST_FAIL=1); check private; EXTRA_ENV=()
exits "brew list の失敗" 1; next_is "brew list の失敗" "brew list"

echo "入っていないアプリは、補足にとどめる"
EXTRA_ENV=(FAKE_MISSING=raycast); command rm "$HOME_DIR/.config/raycast/scripts/toggle-cmux.sh"; check private
exits "raycast がない" 0
shows "raycast がない" 'Homebrew で入っていないもの: raycast'
hides "raycast がない: 全部入っているとは言わない" '共通のツール   入っています'
next_is "raycast がない" "まだ古い Mac を初期化しないで"
mkdir -p "$ROOT/apps/Raycast.app"; check private; EXTRA_ENV=()
hides "Homebrew 以外で入れたものは、入っていると見る" '入っていないもの'
next_is "入っているのに設定がない" "make install"
rmdir "$ROOT/apps/Raycast.app"

echo "make install がまだなら、入っているとは言わない"
new_private_home; EXTRA_ENV=(FAKE_MISSING=claude-code); check private
shows "claude を別の方法で入れたら、入っていると見る" '共通のツール   入っています'
EXTRA_ENV=(FAKE_INSTALLED=1); check private
next_is "private で 1 件だけ" "make install"
hides "private で 1 件だけ" '✔ 段階 3'
EXTRA_ENV=(FAKE_INSTALLED=5); check private
next_is "private で 5 件だけ選んだ" "まだ古い Mac を初期化しないで"
new_ready_home few; FAKE_GH=none; check work
shows "work で 5 件だけ選んだ" '✔ 段階 3'
hides "work で 5 件だけ選んだ" '✖'
EXTRA_ENV=(FAKE_INSTALLED=1); check work; EXTRA_ENV=()
next_is "work で 1 件だけ" "make install-interactive"
command rm "$HOME_DIR/.config/cmux/cmux.json"; mkdir -p "$ROOT/apps/cmux.app"; check work; rmdir "$ROOT/apps/cmux.app"
next_is "work で cmux の設定がない" "make install-interactive"

echo "Homebrew がまだ使えない PC でも動く"
new_home bare; command rm "$ROOT/path/brew"
check private; exits "brew がない" 0; next_is "brew がない" "Homebrew を入れる"
touch "$ROOT/no-brew"; chmod +x "$ROOT/no-brew"; check private
next_is "brew に PATH が通っていない" "shellenv"
command rm "$ROOT/no-brew"; ln -s "$STUBS/brew" "$ROOT/path/brew"

echo "会社の PC で、混ざっていなければ終わりと言う"
FAKE_GH=none; new_ready_home work
fake_repo setup https://github.com/snoozers/setup.git
fake_repo company https://github.com/snoozers-corp/app.git
fake_repo Documents https://github.com/snoozers/sample.git
printf '[submodule "x"]\n\turl = https://github.com/snoozers/sample.git\n' >> "$HOME_DIR/company/.git/config"
fake_repo Documents/inner https://github.com/snoozers/sample.git
ln -s Documents/inner "$HOME_DIR/to-documents"
mkdir -p "$HOME_DIR/plain"; BEFORE="$(snapshot)"; check work
exits "混入なし" 0
shows "混入なし" '✔ 私用の設定は見つかりませんでした'
shows "終わりと言う" '終わりです'
hides "段階 4 と 5 を出さない" '段階 4'
hides "次の一手を出さない" '→'
assert_untouched "work" "$BEFORE"
shows "見ていない場所を知らせる" 'Documents'
EXTRA_ENV=(GH_TOKEN=dummy-value); check work; EXTRA_ENV=()
shows "GH_TOKEN を補足で出す" '環境変数 GH_TOKEN があります'
hides "GH_TOKEN の値を表示しない" dummy-value
jq '.mcpServers.notion = {}' "$HOME_DIR/.claude.json" > "$ROOT/c"; mv "$ROOT/c" "$HOME_DIR/.claude.json"; check work
exits "MCP は不合格にしない" 0
shows "MCP は補足で出す" 'Claude Code の MCP: notion'
mv "$HOME_DIR/.claude.json" "$ROOT/c"; echo '{' > "$HOME_DIR/.claude.json"; check work
shows "~/.claude.json を読めないと知らせる" 'MCP は確かめていません'; mv "$ROOT/c" "$HOME_DIR/.claude.json"
FAKE_FILEVAULT=off; check work; next_is "work で FileVault がオフ" "FileVault をオンにする"; FAKE_FILEVAULT=on

echo "会社の PC に混ざった私用の設定を、1 つずつ見つける"
# 引数1: 説明、引数2: 仮の HOME で動かして混ぜるコマンド、引数3: 表示
mixed() {
    new_ready_home "mixed-$PASSED"
    (cd "$HOME_DIR" && eval "$2")
    check work
    exits "$1" 1
    shows "$1" "$3"
    hides "$1: 見つからなかったと言わない" '✔ 私用の設定は'
    assert "$1: 1 件だけ" test "$(grep -c '直し方: ' <<< "$OUT")" = 1
    next_is "$1" "make check PROFILE=work"
}
GH_BIN='mkdir -p bin; ln -s "$STUBS/gh" bin/gh'
FAKE_GH=agent; mixed "gh の AI 用アカウント" "$GH_BIN" 'gh に私用のアカウント（snoozers-agent）'
FAKE_GH=human; mixed "gh の人のアカウント" "$GH_BIN" 'gh に私用のアカウント（snoozers）'
FAKE_GH=broken; mixed "gh を読めない" "$GH_BIN" 'gh のログインの状態を読めません'
FAKE_GH=none
mixed "git の認証" 'printf "\n[credential]\n\thelper = \"!f() { echo username=snoozers-agent; echo password=x; }; f\"\n" >> .gitconfig' 'git が私用のアカウント'
mixed "git の人のアカウント" 'printf "\n[credential]\n\thelper = \"!f() { echo username=snoozers; echo password=x; }; f\"\n" >> .gitconfig' 'git が私用のアカウント（snoozers）'
mixed "gh がなく、gh の設定だけある" 'mkdir -p .config/gh; echo x > .config/gh/hosts.yml' 'gh を使えないので'
mixed "書き方を誤った ~/.gitconfig" 'printf "\n[broken\n" >> .gitconfig' 'git の設定を読めません'
mixed "読めない ~/.zshrc_local" 'chmod 000 .zshrc_local' '~/.zshrc_local を読めません'
mixed "git の設定の読み込み" 'printf "\n[include]\n\tpath = %s/private/gitconfig\n" "$SETUP_DIR" >> .gitconfig' '私用の git の設定を読み込んでいます'
mixed "コミットの作者" 'printf "\n[user]\n\tname = snoozers\n\temail = a@example.com\n" >> .gitconfig' 'コミットの作者が私用のもの'
mixed "作者のアドレスだけ" 'printf "\n[user]\n\tname = other\n\temail = %s\n" "$(sed -n "s/.*email = //p" "$SETUP_DIR/private/gitconfig")" >> .gitconfig' 'コミットの作者が私用のもの'
mixed "settings.private.json" 'echo "claude --settings ~/dotfiles/claude/settings.private.json" >> .zshrc_local' '私用のシェルの設定'
mixed "シェルの設定" 'echo "source \"/x/private/zshrc_local.zsh\"" >> .zshrc_local' '私用のシェルの設定'
mixed "cmux-state" 'mkdir -p .claude/skills; ln -s /nowhere .claude/skills/cmux-state' 'cmux-state'
mixed "external-brain" 'mkdir external-brain' '~/external-brain があります'
mixed "external-brain へのリンク" 'ln -s /nowhere external-brain' '~/external-brain があります'
mixed "workspace/private" 'mkdir -p workspace/private' '~/workspace/private があります'
mixed "私用のリポジトリ" 'fake_repo sample git@github.com:Snoozers/sample.git' '~/sample は私用のリポジトリ'
mixed "AI 用アカウントのリポジトリ" 'fake_repo sample https://github.com/snoozers-agent/setup.git' '~/sample は私用のリポジトリ'
mixed "origin ではない push 先" 'fake_repo sample https://github.com/snoozers/sample upstream' '~/sample は私用のリポジトリ'
mixed "リンクで置いたリポジトリ" 'fake_repo .real https://github.com/snoozers/sample.git; ln -s .real sample' '~/sample は私用のリポジトリ'
mixed "中を見られないフォルダー" 'mkdir closed; chmod 000 closed' '~/closed の中を見られません'
mixed "push 先を読めない" 'mkdir -p odd/.git' '~/odd の push 先を読めません'

echo ""
echo "合格: $PASSED / 不合格: $FAILED"
[ $FAILED -eq 0 ]
