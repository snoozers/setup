# 私用 PC 専用のシェルの設定。
# make profile PROFILE=private が、~/.zshrc_local からこのファイルを読み込む設定を足す。

# Node.js のバージョン管理（MCP の drawio が使う npx も、ここで PATH に入る）
if command -v fnm >/dev/null; then eval "$(fnm env --use-on-cd --shell zsh)"; fi

# claude に、プラグインとマーケットプレイスの設定（dotfiles の settings.private.json）を渡す。
# cmux は最初のプロンプトの直前に claude() を上書きするので、そのあとで包み直す
_private_claude_wrap() {
  add-zsh-hook -d precmd _private_claude_wrap
  (( $+functions[_private_claude_base] )) && return
  if (( $+functions[claude] )); then
    functions -c claude _private_claude_base
  else
    _private_claude_base() { command claude "$@" }
  fi
  claude() {
    # mcp や update などのサブコマンドには付けない
    if [[ "$1" =~ '^[a-z][a-z-]*$' ]]; then
      _private_claude_base "$@"
    else
      _private_claude_base --settings "$HOME/dotfiles/claude/settings.private.json" "$@"
    fi
  }
}
autoload -Uz add-zsh-hook && add-zsh-hook precmd _private_claude_wrap
