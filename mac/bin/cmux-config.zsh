#!/bin/zsh
#
# ファイル名: cmux-config.zsh
# 説明: cmux の設定ファイルをシンボリックリンクで配置する
#       - mac/cmux/cmux.json      -> ~/.config/cmux/cmux.json
#       - mac/cmux/config.ghostty -> ~/Library/Application Support/com.cmuxterm.app/config.ghostty
#       既存ファイルがある場合は <ファイル名>.backup.<日時> に退避する
# 依存: func.zsh
# 実行: make cmux-config

# Makefileから実行されているかチェック
if [ -z "$SETUP_DIR" ]; then
    echo "Error: このスクリプトは直接実行できません。"
    echo "Usage: make cmux-config"
    exit 1
fi

source "$SETUP_DIR/bin/func.zsh"

CMUX_SRC_DIR="$SETUP_DIR/cmux"
CMUX_BUNDLE_ID="com.cmuxterm.app"
TIMESTAMP=$(date +%Y%m%d_%H%M%S)

# シンボリックリンクを作成（既存ファイルはバックアップ）
# 引数1: リンク元（リポジトリ内のファイル）
# 引数2: リンク先
link_config() {
    local src=$1
    local dest=$2
    local label="[cmux] ${dest/#$HOME/~}"

    e_process_waiting "$label"

    if [ ! -f "$src" ]; then
        e_process_fail "$label (not found: $src)"
        return 1
    fi

    # 既に同じリンクが張られていれば何もしない
    if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
        e_process_done "$label (already linked)"
        return 0
    fi

    if [ "$DRY_RUN" = true ]; then
        [ -e "$dest" ] || [ -L "$dest" ] && echo "[DRY-RUN] Would back up: $dest -> $dest.backup.$TIMESTAMP"
        echo "[DRY-RUN] Would link: $dest -> $src"
        e_process_done "$label"
        return 0
    fi

    mkdir -p "$(dirname "$dest")"
    if [ -e "$dest" ] || [ -L "$dest" ]; then
        mv "$dest" "$dest.backup.$TIMESTAMP"
    fi
    ln -s "$src" "$dest"
    e_process_done "$label"
}

main() {
    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "🖥  cmux Configuration"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""

    link_config "$CMUX_SRC_DIR/cmux.json" "$HOME/.config/cmux/cmux.json"
    link_config "$CMUX_SRC_DIR/config.ghostty" \
        "$HOME/Library/Application Support/$CMUX_BUNDLE_ID/config.ghostty"

    # グローバルホットキー（showHideAllWindows）を有効化
    # cmux.json では有効/無効を切り替えられないため UserDefaults に書き込む
    e_process_waiting "[cmux] Enable System-Wide Hotkey"
    if [ "$DRY_RUN" = true ]; then
        echo "[DRY-RUN] Would run: defaults write $CMUX_BUNDLE_ID systemWideHotkey.enabled -bool true"
    else
        if ! defaults write "$CMUX_BUNDLE_ID" systemWideHotkey.enabled -bool true; then
            e_process_fail "[cmux] Enable System-Wide Hotkey"
            return 1
        fi
    fi
    e_process_done "[cmux] Enable System-Wide Hotkey"

    echo ""
    echo "cmux 起動中の場合は Cmd+Shift+, で設定を再読み込みしてください。"
    echo ""
}

main
