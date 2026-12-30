#!/bin/zsh
#
# ファイル名: install.zsh
# 説明: Homebrew経由で開発ツール・アプリケーションをインストールし、
#       brew-packages.json の configs に書かれた設定ファイルをシンボリックリンクで配置
# 依存: func.zsh, brew-packages.json
# 実行: make install

# Makefileから実行されているかチェック
if [ -z "$SETUP_DIR" ] || [ -z "$INSTALL_LOG_FILE" ] || [ -z "$ERROR_LOG_FILE" ]; then
    echo "Error: このスクリプトは直接実行できません。"
    echo "Usage: make install"
    exit 1
fi

# Makefileから環境変数として受け取る
# SETUP_DIR, INSTALL_LOG_FILE, ERROR_LOG_FILE, PACKAGES_JSON
# DRY_RUN, SKIP_UPDATE, CATEGORY, INTERACTIVE

source "$SETUP_DIR/bin/func.zsh"

# カウンター
declare -i SUCCESS_COUNT=0
declare -i FAILED_COUNT=0
declare -i SKIPPED_COUNT=0
FAILURES=()  # 「名前<TAB>理由」

# テストから差し替えられるようにする
BREW_BIN="${BREW_BIN:-/opt/homebrew/bin/brew}"
APPS_DIR="${APPS_DIR:-/Applications}"

# 処理開始メッセージを表示
# 引数: メッセージ
start() {
    e_process_waiting "$1"
}

# ログファイルに日時付きメッセージを追記
# 引数: メッセージ
log_to_file() {
    echo "[$(date '+%Y-%m-%d %H:%M:%S')] $1" >> "$INSTALL_LOG_FILE"
}

# パッケージが選択されているかチェック
# インタラクティブモードの場合は選択ファイル、非インタラクティブモードの場合は全てインストール
# 引数1: タイプ (formula or cask)
# 引数2: パッケージ名
# 戻り値: 0=選択されている, 1=選択されていない
is_package_selected() {
    local type=$1
    local name=$2

    # インタラクティブモードの場合、選択ファイルをチェック
    if [ "$INTERACTIVE" = true ]; then
        if [ ! -f "$SELECTED_PACKAGES_FILE" ]; then
            return 1
        fi
        grep -q "^${type}:${name}$" "$SELECTED_PACKAGES_FILE"
        return $?
    fi

    # 非インタラクティブモードの場合、全てのパッケージを選択
    return 0
}

# 必須コマンドの存在確認
# Homebrew, jq, fzf（インタラクティブモード時のみ）の存在をチェック
# 戻り値: 0=全て存在, 1=不足あり（処理を中断）
check_requirements() {
    local missing=0

    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "🔍 Checking Requirements"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""

    # Homebrewのチェック
    if ! has "brew" && [ -x "$BREW_BIN" ]; then
        e_error "Homebrew は入っていますが、このターミナルから使えません"
        echo "  次を打ってから、もう一度 make install"
        echo "  eval \"\$($BREW_BIN shellenv zsh)\""
        ((missing++))
    elif ! has "brew"; then
        e_error "Homebrew is not installed"
        echo "  Please install Homebrew first:"
        echo "  /bin/bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""
        ((missing++))
    else
        e_success "Homebrew"
    fi

    # jqのチェック
    if ! has "jq"; then
        e_error "jq is not installed"
        echo "  Please install jq first:"
        echo "  brew install jq"
        ((missing++))
    else
        e_success "jq"
    fi

    # fzfのチェック（インタラクティブモード時のみ必須）
    if [ "$INTERACTIVE" = true ]; then
        if ! has "fzf"; then
            e_error "fzf is not installed (required for interactive mode)"
            echo "  Please install fzf first:"
            echo "  brew install fzf"
            ((missing++))
        else
            e_success "fzf"
        fi
    fi

    # brew-packages.jsonの存在チェック
    if [ ! -f "$PACKAGES_JSON" ]; then
        e_error "brew-packages.json not found: $PACKAGES_JSON"
        ((missing++))
    else
        e_success "brew-packages.json"
    fi

    echo ""

    if [ $missing -gt 0 ]; then
        die "Missing requirements. Please fix the issues above." 1
    fi
}

# 処理完了状態を記録してメッセージを表示
# 引数1: 終了ステータス (0=成功, それ以外=失敗)
# 引数2: ラベル
# 引数3: 失敗の理由（オプション）
finish() {
    local exit_status=$1
    local label=$2
    local reason="${3:-くわしくはログを見てください}"
    if [ $exit_status -eq 0 ]; then
        e_process_done "$label"
        ((SUCCESS_COUNT++))
    else
        e_process_fail "$label"
        ((FAILED_COUNT++))
        FAILURES+=("$label"$'\t'"$reason")
        # エラーログに追記
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] Failed: $label (exit code: $exit_status) $reason" >> "$ERROR_LOG_FILE"
    fi
}

# 設定ファイルのシンボリックリンクを作成
# 既に同じリンクがあれば何もしない。既存ファイルは <ファイル名>.backup.<日時> に退避する
# 引数1: リンク元（SETUP_DIR からの相対パス）
# 引数2: リンク先（~ で始まるパス可）
link_config() {
    local src="$SETUP_DIR/$1"
    local dest="${2/#\~/$HOME}"
    local label="[config] $2"

    start "$label"

    if [ ! -f "$src" ]; then
        log_to_file "Config source not found: $src"
        finish 1 "$label"
        return 1
    fi

    if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
        log_to_file "Already linked: $dest -> $src"
        ((SKIPPED_COUNT++))
        e_process_done "$label"
        return 0
    fi

    if [ "$DRY_RUN" = true ]; then
        if [ -e "$dest" ] || [ -L "$dest" ]; then
            echo "[DRY-RUN] Would back up: $dest -> $dest.backup.$LOG_TIMESTAMP"
        fi
        echo "[DRY-RUN] Would link: $dest -> $src"
        e_process_done "$label"
        ((SUCCESS_COUNT++))
        return 0
    fi

    mkdir -p "$(dirname "$dest")" \
        && { [ ! -e "$dest" ] && [ ! -L "$dest" ] || mv "$dest" "$dest.backup.$LOG_TIMESTAMP"; } \
        && ln -s "$src" "$dest"
    local exit_code=$?
    [ $exit_code -eq 0 ] && log_to_file "Linked: $dest -> $src"
    finish $exit_code "$label"
}

# パッケージに紐づく設定ファイル（configs）をすべて配置
# 引数: パッケージのJSON（brew-packages.json の1要素）
link_package_configs() {
    local item=$1
    echo "$item" | jq -r '.configs // [] | .[] | "\(.source)\t\(.target)"' | while IFS=$'\t' read -r source target; do
        link_config "$source" "$target"
    done
}

# Homebrew以外（.dmg など）で入れたアプリやフォントを探す
# cask の app・font 名（brew info から取得）が決まった場所にあれば、そのパスを出力する
# 引数: cask名
find_unmanaged() {
    local kind name dir
    brew info --cask --json=v2 "$1" 2>/dev/null \
        | jq -r '.casks[0].artifacts[]? | to_entries[] | select(.key == "app" or .key == "font") | .key as $k | .value[]? | strings | "\($k)\t\(.)"' \
        | while IFS=$'\t' read -r kind name; do
            [ "$kind" = app ] && dir="$APPS_DIR" || dir="$HOME/Library/Fonts"
            if [ -e "$dir/$name" ]; then
                echo "$dir/$name"
                return
            fi
        done
}

# brew の出力から、失敗の理由を 1 行にする
# 引数: 出力を書いたファイル
failure_reason() {
    if grep -q '^sudo:' "$1"; then
        echo "管理者のパスワードが入力されませんでした"
    elif grep -qE '^curl:|Download failed' "$1"; then
        echo "ダウンロードに失敗しました"
    else
        grep -m1 '^Error:' "$1" || echo "くわしくはログを見てください"
    fi
}

# Homebrew を最新にする。失敗してもインストールは続ける
update_homebrew() {
    [ "$SKIP_UPDATE" = false ] || return
    local label='[brew] HomeBrewアップデート'
    start "$label"
    if [ "$DRY_RUN" = true ]; then
        echo "[DRY-RUN] Would run: brew update"
        e_process_done "$label"
    elif brew update >> "$INSTALL_LOG_FILE" 2>&1; then
        e_process_done "$label"
    else
        e_process_fail "$label"
        echo "  更新できませんでしたが、インストールは続けます"
        echo "[$(date '+%Y-%m-%d %H:%M:%S')] Failed: $label" >> "$ERROR_LOG_FILE"
    fi
}

# 入れる順に「formula<TAB>JSON」「cask<TAB>JSON」を出力する
# 管理者のパスワードが要る cask を最初にし、あとは席を離れられるようにする
list_packages() {
    jq -r --arg category "$CATEGORY" '
        [.cask.groups[][] | {type: "cask", item: .}] as $casks
        | [.formula.packages[] | {type: "formula", item: .}] as $formulae
        | ($casks | map(select(.item.password))) + $formulae + ($casks | map(select(.item.password | not)))
        | .[] | select($category == "" or .type == $category)
        | "\(.type)\t\(.item | tojson)"' "$PACKAGES_JSON"
}

# パッケージを 1 つ入れて、設定ファイルを配置する
# 引数1: formula か cask、引数2: パッケージのJSON、引数3: 進み具合の表示（[1/20]）
install_package() {
    local type=$1 item=$2 progress=$3
    local pkg="$(jq -r '.name' <<< "$item")"
    local label="$progress $pkg"
    local -a options=(${(f)"$(jq -r '.options // [] | .[]' <<< "$item")"})
    [ "$type" = cask ] && options=(--cask $options)

    start "$label"
    local unmanaged=""
    # dry-run でも本番と同じ判定（インストール済みならスキップ）を行う
    if grep -qxF -- "$pkg" <<< "$INSTALLED[$type]"; then
        [ "$DRY_RUN" = true ] && echo "[DRY-RUN] Already installed (skip): $pkg"
        log_to_file "Already installed: $pkg"
        ((SKIPPED_COUNT++))
        e_process_done "$label"
    elif [ "$type" = cask ] && unmanaged="$(find_unmanaged "$pkg")" && [ -n "$unmanaged" ]; then
        # Homebrew以外で入れたものがあると brew install が失敗するため、インストールを飛ばす
        echo ""
        e_warning "$pkg: $unmanaged は Homebrew 以外でインストールされています。インストールをスキップします"
        log_to_file "Skipped (installed outside Homebrew): $pkg ($unmanaged)"
        ((SKIPPED_COUNT++))
        e_process_done "$label"
    elif [ "$DRY_RUN" = true ]; then
        echo "[DRY-RUN] Would install: $pkg"
        ((SUCCESS_COUNT++))
        e_process_done "$label"
    else
        local output="$(mktemp)"
        brew install $options "$pkg" > "$output" 2>&1
        local exit_code=$?
        cat "$output" >> "$INSTALL_LOG_FILE"
        finish $exit_code "$label" "$(failure_reason "$output")"
        command rm -f "$output"
        # インストールに失敗した場合は設定ファイルを配置しない
        [ $exit_code -eq 0 ] || return
    fi

    link_package_configs "$item"
}

# 選ばれているパッケージを順に入れる
install_packages() {
    local line type item
    local -a targets
    local -i index=0 password_left=0
    typeset -gA INSTALLED
    INSTALLED[formula]="$(brew list --formula)"
    INSTALLED[cask]="$(brew list --cask)"

    for line in ${(f)"$(list_packages)"}; do
        type="${line%%$'\t'*}" item="${line#*$'\t'}"
        if is_package_selected "$type" "$(jq -r '.name' <<< "$item")"; then
            targets+=("$line")
            if jq -e '.password' <<< "$item" >/dev/null && ! grep -qxF -- "$(jq -r '.name' <<< "$item")" <<< "$INSTALLED[$type]"; then
                password_left+=1
            fi
        else
            log_to_file "Skipped (not selected): $(jq -r '.name' <<< "$item")"
        fi
    done

    if (( password_left )) && [ "$DRY_RUN" != true ]; then
        echo "・ はじめに、管理者のパスワードを $password_left 回ほど聞かれます。それまで席を離れないでください"
    fi
    echo "・ くわしい記録: $INSTALL_LOG_FILE"
    echo ""

    for line in $targets; do
        index+=1
        type="${line%%$'\t'*}" item="${line#*$'\t'}"
        if (( password_left )) && ! jq -e '.password' <<< "$item" >/dev/null; then
            [ "$DRY_RUN" = true ] || echo "・ ここから先は、席を離れてかまいません"
            password_left=0
        fi
        install_package "$type" "$item" "[$index/$#targets]"
    done
}

# 失敗したものと、次にすることを表示する
show_result() {
    if [ $FAILED_COUNT -eq 0 ]; then
        if [ "$DRY_RUN" != true ]; then
            e_success "すべて入りました"
            echo "→ 次: はじめての PC なら、bash ~/dotfiles/bin/setup.sh"
        fi
        return 0
    fi
    e_error "$FAILED_COUNT 件が失敗しました。ほかは入っています"
    local failure
    for failure in $FAILURES; do
        echo "  ${failure%%$'\t'*}: ${failure#*$'\t'}"
    done
    if [ "$INTERACTIVE" = true ]; then
        echo "→ もう一度 make install-interactive で、失敗したものを選ぶ"
    else
        echo "→ もう一度 make install（入っているものは飛ばします）"
    fi
    echo "→ 同じものがまた失敗したら、そのまま先（bash ~/dotfiles/bin/setup.sh）へ進めます。理由は make show-install-logs"
    return 1
}

# メイン処理
# ログ初期化、前提条件チェック、パッケージインストールを実行
main() {
    # ログディレクトリの作成（存在しない場合）
    if [ ! -d "$LOG_DIR" ]; then
        mkdir -p "$LOG_DIR"
    fi

    # ログファイルの初期化
    echo "Installation started at $(date)" > "$INSTALL_LOG_FILE"
    log_to_file "SETUP_DIR: $SETUP_DIR"
    log_to_file "PACKAGES_JSON: $PACKAGES_JSON"
    log_to_file "DRY_RUN: $DRY_RUN"
    log_to_file "SKIP_UPDATE: $SKIP_UPDATE"
    log_to_file "CATEGORY: $CATEGORY"
    log_to_file "INTERACTIVE: $INTERACTIVE"
    log_to_file "INSTALL_LOG_FILE: $INSTALL_LOG_FILE"

    check_requirements

    # インタラクティブモードの場合、パッケージ選択UIを表示
    if [ "$INTERACTIVE" = true ]; then
        "$SETUP_DIR/bin/select-packages.zsh"
        if [ $? -ne 0 ] || [ ! -f "$SELECTED_PACKAGES_FILE" ]; then
            die "Package selection cancelled or failed." 1
        fi
        log_to_file "Selected packages file: $SELECTED_PACKAGES_FILE"

        # 選択ファイルが空かチェック
        if [ ! -s "$SELECTED_PACKAGES_FILE" ]; then
            echo "パッケージが選択されていません。インストールを中断します。"
            exit 0
        fi

        # 選択されたパッケージ数をカウント（空行を除外）
        local selected_count=$(grep -c . "$SELECTED_PACKAGES_FILE" 2>/dev/null || echo 0)

        # 確認メッセージを表示
        echo ""
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        printf " 📋 選択されたパッケージ: "
        ink cyan "${selected_count}件"
        echo ""
        echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
        echo ""

        # パッケージ名のリストを表示
        local -i formula_count=$(grep -c "^formula:" "$SELECTED_PACKAGES_FILE" 2>/dev/null | tr -d '\n' || echo 0)
        local -i cask_count=$(grep -c "^cask:" "$SELECTED_PACKAGES_FILE" 2>/dev/null | tr -d '\n' || echo 0)

        if [ $formula_count -gt 0 ]; then
            printf " 🍺 "
            ink cyan "Formula"
            printf " "
            ink cyan "($formula_count)"
            echo ""
            grep "^formula:" "$SELECTED_PACKAGES_FILE" | sed 's/^formula://' | while read -r pkg; do
                printf "    ├─ "
                ink purple "$pkg"
                echo ""
            done
            echo ""
        fi

        if [ $cask_count -gt 0 ]; then
            printf " 📦 "
            ink cyan "Cask"
            printf " "
            ink cyan "($cask_count)"
            echo ""
            grep "^cask:" "$SELECTED_PACKAGES_FILE" | sed 's/^cask://' | while read -r pkg; do
                printf "    ├─ "
                ink purple "$pkg"
                echo ""
            done
            echo ""
        fi

        if [ $formula_count -eq 0 ] && [ $cask_count -eq 0 ]; then
            ink red "パッケージが選択されていません"
            echo ""
        fi

        echo -n "インストールを続行しますか? (y/N): "
        read -k 1 answer
        echo ""  # 改行を追加

        if [[ ! "$answer" =~ ^[Yy]$ ]]; then
            echo "インストールを中断しました。"
            exit 0
        fi
    fi

    echo ""
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    if [ "$DRY_RUN" = true ]; then
        echo "🔍 Dry-run Mode - Installation Preview"
    else
        echo "🚀 Starting Installation"
    fi
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""

    update_homebrew
    install_packages
    echo ""

    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "📊 Installation Summary"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo "  ✅ Success: $SUCCESS_COUNT"
    echo "  ❌ Failed:  $FAILED_COUNT"
    echo "  ⏭  Skipped: $SKIPPED_COUNT"
    echo "━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━"
    echo ""
    show_result
}

# メイン処理の実行
main
