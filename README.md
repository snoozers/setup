# 開発環境セットアップ

<img width="2000" alt="logo" src="https://user-images.githubusercontent.com/49787185/128835360-5d75746a-a123-49bb-bcb2-5c77a61821e0.png">

> **新しい Mac を使い始める・途中から再開する** → [PC の移行](docs/pc-migration.md)
> すでに clone してあるなら `cd ~/setup/mac && make check PROFILE=private`（会社の PC は `PROFILE=work`）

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
- Homebrew 以外（.dmg など）で入れたアプリやフォント → 警告を表示し、インストールをスキップ（設定ファイルは配置する）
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

### 私用の PC の設定

私用の PC だけに入れる設定は、`make install` に含めず、別のコマンドに分けています。`PROFILE` をコマンドラインで指定しなければ、何も変えずに止まります。会社の PC では実行する必要がなく、`PROFILE=work` を付けても何も入りません。

```bash
make profile PROFILE=private
```

先に予定だけを見るときは、`make profile-dry-run PROFILE=private` を打ちます。

GitHub へのログインが要るところで止まり、すること（`gh auth login`）を表示します。終わったら同じコマンドをもう一度実行すると、続きから進みます。何度実行しても同じ結果になります。

| 入れるもの | 場所 |
|---|---|
| `gh`・`awscli`・`uv`・`fnm` と Node.js | Homebrew、fnm |
| コミットの作者、SSH の URL を HTTPS に読み替える設定 | `~/.gitconfig` から `mac/private/gitconfig` を読み込む |
| Claude Code の私用のプラグイン設定、fnm の設定 | `~/.zshrc_local` から `mac/private/zshrc_local.zsh` を読み込む |
| Claude Code の MCP サーバー（`mac/private/mcp.json`） | `~/.claude.json` |
| cmux の入力待ち表示 | `~/.claude/skills/cmux-state` |
| `external-brain` と `agent-skills` の clone、skill のリンク | `~/external-brain`、`~/agent-skills` |

人のアカウントの認証や、`GH_TOKEN` などの環境変数があるときは、私用の設定を入れずに止まります。

### いまの状態と、次にやること

```bash
make check PROFILE=private
```

会社の PC では、`make check PROFILE=work` を打ちます。

この PC の状態を見て、次にやることを 1 つ表示します。何も変更しません。進み具合を保存せず、毎回いまの状態から判定するので、どこで中断しても同じように使えます。私用の PC では、人の認証や `GH_TOKEN` などの環境変数を、ほかより先に知らせます。

会社の PC では、私用の設定（GitHub の認証、コミットの作者、私用のリポジトリなど）が混ざっていないかを調べます。調べた範囲と、見ていないものも表示します。

### 古い Mac を手放す前の点検

```bash
make old-check
```

この Mac にしかないもの（push していないコミット、stash、コミットしていない変更、git で管理していないファイルなど）と、新しい Mac で使うアカウントから読めないリポジトリを探します。何も変更しません。push 済みかは、手元の記録ではなく、いまの GitHub と比べます。

書類や写真、アプリごとのデータなど、見ていないものは最後に表示します。

### テスト実行

```bash
make test
```

`make install-test` は、インストール処理そのもののテストです。仮の HOME と偽の `brew` を使うので、この PC には何も入りません。`make profile-test` は私用の設定を、`make check-test` は状態の確認を、`make old-check-test` は古い Mac の点検を、同じ方法でテストします。`make old-check-git-test` は、一時フォルダーに本物のリポジトリを作って、push 済みかの判定をテストします。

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
│   ├── install-test.zsh    # インストール処理のテスト
│   ├── profile.zsh         # 私用の PC の設定スクリプト
│   ├── profile-common.zsh  # 私用の設定と状態の確認で使う共通の判定
│   ├── profile-test.zsh    # 私用の設定のテスト
│   ├── profile-test-common.zsh # 上と下のテストの土台
│   ├── check.zsh           # 状態の確認スクリプト
│   ├── check-test.zsh      # 状態の確認のテスト
│   ├── old-check.zsh       # 古い Mac の点検スクリプト
│   ├── old-check-test.zsh  # 古い Mac の点検のテスト
│   ├── old-check-git-test.zsh # push 済みかの判定のテスト
│   ├── func.zsh            # 共通関数ライブラリ
│   └── logo.zsh            # ロゴ表示スクリプト
├── private/                # 私用の PC だけに入れる設定
├── logs/                   # ログファイル
├── cmux/                   # cmux設定ファイル
│   ├── cmux.json           # アプリ設定・ショートカット
│   └── config.ghostty      # テーマ・透過・フォント・端末キー
└── raycast/                # Raycast の Script Command
    └── toggle-cmux.sh      # cmux の表示・非表示を切り替える
```

## cmux の設定

`make install`（`install-interactive` で cmux を選んだ場合も）で、以下のシンボリックリンクが作成されます。既存のファイルは `.backup.<日時>` に退避されます。

| リポジトリ | 配置先 |
|---|---|
| `mac/cmux/cmux.json` | `~/.config/cmux/cmux.json` |
| `mac/cmux/config.ghostty` | `~/Library/Application Support/com.cmuxterm.app/config.ghostty` |

`config.ghostty` は cmux 専用の場所に置くため、スタンドアロンの Ghostty の設定には影響しません。

| 項目 | 設定 |
|---|---|
| テーマ | Solarized Dark（`palette` などで指定） |
| 透過 | `background-opacity = 0.85` / `background-blur = 2` |
| 分割ペイン | `unfocused-split-opacity = 0.5` / `unfocused-split-fill = #000000`（非アクティブなペインを暗くする） |
| フォント | Menlo 16 |
| Option キー | `macos-option-as-alt = true`（Alt として扱う） |
| Shift+Return | `keybind = shift+enter=text:\n`（改行を送信） |
| Option+← / → | `keybind = alt+left=esc:b` / `alt+right=esc:f`（単語移動） |
| Cmd+T | `newSurface`（新規タブ。既定値と同じ） |
| タイトルバー | `app.minimalMode = true` で非表示 |
| cmux-cua スキル | `env = CMUX_COMPUTER_USE_INSTALL_GLOBAL_SKILL=1`（Claude Code・Codex へ自動でリンク） |

cmux-cua スキルを入れたくない PC では、`make install` の前に `~/.zshrc_local` へ `export CMUX_COMPUTER_USE_INSTALL_GLOBAL_SKILL=0` を書きます（[dotfiles](https://github.com/snoozers/dotfiles) の `.zshrc` が読み込みます）。

## Raycast の設定（手動）

Raycast の設定そのものはファイルで管理できません（設定の書き出し `.rayconfig` は暗号化されるため、リポジトリには入れません）。ファイルとして共有できる Script Command だけをリポジトリで管理し、`make install` でシンボリックリンクを作成します。

| リポジトリ | 配置先 |
|---|---|
| `mac/raycast/toggle-cmux.sh` | `~/.config/raycast/scripts/toggle-cmux.sh` |

`make install` で Raycast を入れたあと、以下を手動で設定します。設定画面は Raycast を開いて `⌘,` で表示します。

Raycast は Rectangle（ウィンドウ配置）・Clipy（クリップボード履歴）・AltTab（ウィンドウの切り替え）の代わりです。以前の環境からこれらが残っている場合は、Raycast の設定が終わったらアンインストールしてください。

```bash
brew uninstall --cask rectangle clipy alt-tab
```

### 1. 初期設定

1. Raycast を起動し、初回の案内に沿ってアクセシビリティの権限を許可する
2. **General** → **Launch Raycast at login** をオンにする
3. Raycast 自体の呼び出しキー（**Raycast Hotkey**）を決める。既定は `⌥Space`

### 2. cmux の呼び出し（Control 2 回押し）

アプリに直接ホットキーを割り当てると表示しかできないため、表示・非表示を切り替える Script Command（`toggle-cmux.sh`）にホットキーを割り当てます。

1. **Extensions** → **+** → **Add Script Directory** で `~/.config/raycast/scripts` を追加する（Finder で `⌘⇧.` を押すと隠しフォルダが見える）
2. **Extensions** に出てくる **Toggle cmux** を選ぶ
3. **Hotkey** 欄をクリックし、`Control` を 2 回すばやく押す（`⌃⌃` と表示される）
4. 初めて隠すときに「Raycast が System Events を操作する許可」を求められるので、許可する

`⌃⌃` を押すと cmux が前面に出て、cmux が前面にあるときにもう一度押すと隠れます。

- cmux を最大化（**Window Management** の **Maximize** や、ウィンドウの緑ボタンを Option 押しで）してから隠して戻しても、大きさは保たれます
- フォーカスが外れたときに自動で隠す動作と、表示時のアニメーションはありません

### 3. ウィンドウ配置（Rectangle の置き換え）

1. **Extensions** → **Window Management** を選ぶ
2. **Presets**（他のウィンドウ管理アプリのキー割り当てをまとめて適用する設定）で **Rectangle** を選ぶ

Rectangle の既定のキー割り当てが再現されます。主なものは以下のとおりです（適用後、実際の割り当ては設定画面で確認してください）。

| 操作 | キー |
|---|---|
| 左半分 / 右半分 | `⌃⌥←` / `⌃⌥→` |
| 上半分 / 下半分 | `⌃⌥↑` / `⌃⌥↓` |
| 最大化 | `⌃⌥Return` |
| 中央 | `⌃⌥C` |
| 次のディスプレイ / 前のディスプレイ | `⌃⌥⌘→` / `⌃⌥⌘←` |

大きさや位置を自由に決める自作の配置コマンドは Raycast Pro（有料）の機能です。無料の範囲では、用意されたコマンドだけを使います。

### 4. クリップボード履歴（Clipy の置き換え）

1. **Extensions** → **Clipboard History** を選ぶ
2. **Hotkey** を割り当てる（既定では未設定。例：`⌘⇧V`）
3. **Keep history for** を `3 Months` にする（無料版で選べる最長。6 か月以上は Pro）
4. パスワードマネージャーなど、履歴に残したくないアプリを **Disabled Applications** に追加する

### 5. ウィンドウの切り替え（AltTab の置き換え）

1. **Extensions** → **Switch Windows** の **Hotkey** に `⌥Tab` を割り当てる
2. 必要なら **Extensions** → **Window Management** → **Focus Next App Window**（同じアプリの次のウィンドウ）にも Hotkey を割り当てる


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
  "options": ["--オプション"],  // オプション（省略可能）
  "password": true  // 管理者のパスワードを聞かれるもの（省略可能）。最初にまとめて入れる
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
- cmux: AIコーディングエージェント向けのGhosttyベースのターミナル（設定ファイルも配置）
- Claude Code: AI駆動コーディングアシスタント

**browsers** - Webブラウザ
- Google Chrome

**communication** - コミュニケーションツール
- Zoom: ビデオ会議

**utilities** - ユーティリティ
- Raycast: ランチャー（cmux の呼び出し・ウィンドウ配置・クリップボード履歴。[Raycast の設定](#raycast-の設定手動) を参照）
- Stats: システムモニター
- VoiceInk: 音声書き起こしユーティリティ
- MesloLGS NF: Powerlevel10k 用のフォント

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
- Apple シリコンの Mac と、[Homebrew が対応する macOS](https://docs.brew.sh/Installation)
- インターネット接続
- 管理者権限

### 前提条件

このスクリプトを実行する前に、以下をインストールしておく必要があります：

**必須:**
- [Homebrew](https://brew.sh/): macOSのパッケージマネージャー
  ```bash
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  ```
- [jq](https://jqlang.org/): コマンドラインJSONプロセッサー。最近の macOS には入っています。`jq --version` が失敗するときだけ入れます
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
