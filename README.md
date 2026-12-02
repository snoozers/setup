# 開発環境セットアップ

<img width="2000" alt="logo" src="https://user-images.githubusercontent.com/49787185/128835360-5d75746a-a123-49bb-bcb2-5c77a61821e0.png">

## 概要

macOS用の開発環境セットアップ自動化スクリプトです。

## 使い方

`make install` は、`brew-packages.json` のツールをインストールし、そのツールの設定ファイル（`configs`）もシンボリックリンクで配置します。

### 初回セットアップ

```bash
cd ~/setup/mac
```

```bash
make install
```

### インストール前の確認（Dry-run）

```bash
make dry-run
```

実際には何も変更せず、本番と同じ判定で予定を表示します。

- インストール済みのパッケージ → `Already installed (skip)`
- 未インストールのパッケージ → `Would install`
- Homebrew 以外（.dmg など）で `/Applications` に入っているアプリ → 警告を表示し、インストールをスキップ（設定ファイルは配置する）
- 設定ファイル → `Would link`（既にリンク済みなら何もしない）

### インタラクティブインストール

fzfを使用してインストールするパッケージを対話的に選択できます：

```bash
make install-interactive
```

**使い方:**
- `↑`/`↓` キーで移動
- `SPACE` キーで選択/選択解除
- `Ctrl-A` キーで表示中の全アイテムをトグル
- `ENTER` キーで確定

### カテゴリ別インストール

```bash
# Homebrew Formulaのみインストール
make install-formula

# Homebrew Caskのみインストール
make install-cask
```

### パッケージの追加・削除

`mac/brew-packages.json` を編集してください。

詳細な構造については [brew-packages.json の構造](#brew-packagesjson-の構造) を参照してください。

### テスト実行

```bash
make test
```

### ログの確認

```bash
# 最新のログ内容を表示
make show-install-logs

# エラーログの内容を表示
make show-error-logs

# ログファイルのクリーンアップ
make clean-logs
```

### Homebrewの更新

```bash
make update
```

## ディレクトリ構造

```
mac/
├── Makefile                # メインのビルドファイル
├── brew-packages.json      # インストールするパッケージの定義
├── bin/                    # 実行スクリプト
│   ├── install.zsh         # インストール・設定ファイル配置スクリプト
│   ├── select-packages.zsh # パッケージ選択スクリプト
│   ├── update.zsh          # 更新スクリプト
│   ├── test.zsh            # テストスクリプト
│   ├── func.zsh            # 共通関数ライブラリ
│   └── logo.zsh            # ロゴ表示スクリプト
├── logs/                   # ログファイル
├── iterm2/                 # iTerm2設定ファイル
└── cmux/                   # cmux設定ファイル
    ├── cmux.json           # アプリ設定・ショートカット
    └── config.ghostty      # テーマ・透過・フォント・端末キー
```

## cmux の設定

iTerm2（`mac/iterm2/com.googlecode.iterm2.plist`）の設定を cmux に移植したものです。

`make install`（`install-interactive` で cmux を選んだ場合も）で、以下のシンボリックリンクが作成されます。既存のファイルは `.backup.<日時>` に退避されます。

| リポジトリ | 配置先 |
|---|---|
| `mac/cmux/cmux.json` | `~/.config/cmux/cmux.json` |
| `mac/cmux/config.ghostty` | `~/Library/Application Support/com.cmuxterm.app/config.ghostty` |

`config.ghostty` は cmux 専用の場所に置くため、スタンドアロンの Ghostty の設定には影響しません。

| 項目 | iTerm2 | cmux |
|---|---|---|
| テーマ | Solarized Dark | 同じ配色を `palette` などで指定 |
| 透過 | Transparency 0.30 / Blur 2 | `background-opacity = 0.8` / `background-blur = 2` |
| フォント | MesloLGS Nerd Font 16 | 同じ |
| Option キー | Esc+ | `macos-option-as-alt = true` |
| Shift+Return | `\n` を送信 | `keybind = shift+enter=text:\n` |
| Option+← / → | 単語移動（ESC b / ESC f） | `keybind = alt+left=esc:b` / `alt+right=esc:f` |
| Cmd+T | 新規タブ | `newSurface`（既定値と同じ） |
| タイトルバー | — | `app.minimalMode = true` で非表示 |


## brew-packages.json の構造

brew-packages.json は以下の構造になっています：

```json
{
  "formula": {
    "description": "Command-line tools and utilities",
    "packages": [
      {
        "name": "パッケージ名",
        "description": "説明"
      }
    ]
  },
  "cask": {
    "description": "GUI applications",
    "groups": {
      "development": [...],
      "browsers": [...],
      "communication": [...],
      "utilities": [...],
      "productivity": [...]
    }
  }
}
```

### パッケージの追加方法

**Formula の追加:**

```json
{
  "name": "新しいパッケージ",
  "description": "パッケージの説明"
}
```

**Cask の追加:**

```json
{
  "name": "新しいアプリ",
  "description": "アプリの説明",
  "options": ["--オプション"]  // オプション（省略可能）
}
```

**設定ファイルの指定（Formula・Cask 共通、省略可能）:**

```json
{
  "name": "cmux",
  "description": "Ghostty-based terminal for AI coding agents",
  "configs": [  // インストール後に配置する設定ファイル
    {
      "source": "cmux/cmux.json",           // mac/ からの相対パス
      "target": "~/.config/cmux/cmux.json"  // リンク先（~ 可）
    }
  ]
}
```

- `configs` は、そのパッケージをインストールしたとき（インストール済みの場合も）にシンボリックリンクで配置されます。インストールに失敗した場合は配置しません
- 既存のファイルは `.backup.<日時>` に退避されます。既に同じリンクがあれば何もしません
- `make install-interactive` では、選んだパッケージの設定ファイルだけが配置されます
- `make dry-run` で、配置内容を事前に確認できます
- `make test` で、設定ファイルがリンクされているかも確認できます

### カテゴリ

Cask は以下のカテゴリに分類されています：

**development** - 開発ツール
- Docker: コンテナプラットフォーム
- Visual Studio Code: コードエディタ
- iTerm2: ターミナルエミュレータ
- cmux: AIコーディングエージェント向けのGhosttyベースのターミナル（設定ファイルも配置）
- Postman: API開発プラットフォーム
- DBeaver: データベース管理ツール
- Stoplight Studio: API設計ツール
- Claude Code: AI駆動コーディングアシスタント

**browsers** - Webブラウザ
- Google Chrome
- Firefox

**communication** - コミュニケーションツール
- Slack: チームコミュニケーション
- Zoom: ビデオ会議

**utilities** - ユーティリティ
- xbar: メニューバーカスタマイズ
- Rectangle: ウィンドウ管理
- Stats: システムモニター
- Clipy: クリップボードマネージャー
- Alt-Tab: Windowsスタイルのウィンドウスイッチャー
- VoiceInk: 音声書き起こしユーティリティ

**productivity** - 生産性ツール
- Notion: オールインワンワークスペース

### 主要なコマンドラインツール (Formula)

- **bash**: Bourne-Again SHell
- **trash**: ゴミ箱へ移動するCLIツール
- **jq**: JSONプロセッサー（前提条件）
- **tig**: Git リポジトリ用テキストインターフェース
- **bat**: シンタックスハイライト付きcatクローン
- **vim**: 高機能テキストエディタ
- **fzf**: コマンドラインファジーファインダー
- **xcbeautify**: Xcodeビルド出力フォーマッター
- **ripgrep**: 高速検索ツール (rg)

## 必要要件

### システム要件
- macOS 10.15以降
- インターネット接続
- 管理者権限

### 前提条件

このスクリプトを実行する前に、以下をインストールしておく必要があります：

**必須:**
- [Homebrew](https://brew.sh/): macOSのパッケージマネージャー
  ```bash
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  ```
- [jq](https://stedolan.github.io/jq/): コマンドラインJSONプロセッサー
  ```bash
  brew install jq
  ```

**インタラクティブモード使用時のみ:**
- [fzf](https://github.com/junegunn/fzf): ファジーファインダー
  ```bash
  brew install fzf
  ```

## ライセンス

MIT License
