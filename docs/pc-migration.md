# PC の移行

新しい Mac を使い始めてから、古い Mac を初期化するまでの手順です。上から順に進めます。

**迷ったら、新しい Mac で次を打ちます。** いまの状態を見て、次にやることを 1 つ表示します。何も変更しないので、いつ打ってもかまいません。会社の PC では、`private` を `work` に変えます。

```bash
cd ~/setup/mac && make check PROFILE=private
```

## いまどこ?

| いまの状態 | 行くところ |
|---|---|
| 古い Mac があり、まだ何もしていない | [段階 1](#段階-1-持ち出す) |
| 新しい Mac の箱を開けた | [段階 2](#段階-2-初期設定) |
| 新しい Mac でターミナルが使える | [段階 3](#段階-3-共通のツール) |
| 新しい Mac に `~/setup` がある | `make check` を打つ |
| 会社の PC | [会社の PC](#会社の-pc) |

## 全体

| 段階 | どこで | 自動（コマンドがする） | 人の操作が要る | やり直し不要（自然に戻る） |
|---|---|---|---|---|
| 1 持ち出す | 古い Mac | ここにしかないものを探す（`make old-check`） | push する・運ぶ・捨てるを決める | GitHub に push 済みのもの |
| 2 初期設定 | 新しい Mac、iPhone | − | 初期設定、FileVault、macOS の更新 | − |
| 3 共通のツール | 新しい Mac | アプリ、フォント、設定ファイル（`make install`、dotfiles の `setup.sh`） | Homebrew を入れる、パスワードの入力、Raycast の設定 | − |
| 4 私用の設定 | 新しい Mac | git・GitHub の接続・MCP・skill（`make profile`） | ブラウザのプロファイル、Claude と GitHub へのサインイン | Claude のアカウントに保存された skill |
| 5 戻す | 両方の Mac、iPhone | − | ファイルを運ぶ、アプリへのサインイン | Notion など、サインインすると戻るもの |
| 6 併用 | 新しい Mac | − | 1 週間、新しい Mac だけで作業する | − |
| 7 片付け | 両方の Mac | 古い Mac の再点検（`make old-check`） | 認証を外す、初期化する | − |

コマンドは、途中で止まっても、同じものをもう一度打てば続きから進みます。

## 段階 1 持ち出す

古い Mac にしかないものをなくします。新しい Mac が届く前から始められます。

```bash
cd ~/setup && git pull && cd mac && make old-check
```

- [ ] 移行の Issue を、非公開のリポジトリに作る。Claude に「setup の docs/pc-migration.md のチェック欄から、移行の Issue を作って」と頼む。先頭に、この手順書の URL と `make check` のコマンドを書く
- [ ] `make old-check` に出たものを、push する・運ぶ・捨てるに分け、Issue に書く（値や中身は書かない）
- [ ] `make old-check` の最後に出る「ここでは見ていないもの」を、1 つずつ自分で見て、同じように分ける（アプリごとのデータは、VoiceInk の辞書、VS Code の設定、LINE の履歴、ブラウザのブックマークなど）
- [ ] 秘密のファイルは、作り直せるものは作り直す。作り直せないものは、パスワード管理アプリに入れる。新しい Mac に平文で置かない
- [ ] AI 用のアカウント（GitHub と AWS）の 2 要素認証が、古い Mac の外（iPhone など）にある
- [ ] 新しい Mac の控えの取り方を決める。すすめるのは、暗号化した外付けディスクへの Time Machine

**終わりの条件**: `make old-check` に出るものが、Issue で「運ぶ」か「捨てる」と決めたものだけになっている。

## 段階 2 初期設定

新しい Mac で行います。まだ何も入っていないので、この手順書は iPhone で開きます。

- [ ] **移行アシスタントを使わない**（消したい古い認証や設定まで移るため）
- [ ] ユーザー名を、古い Mac と同じにする（Claude Code のメモリを、そのまま置けるようにするため）
- [ ] Apple Account でサインインする
- [ ] FileVault をオンにし、回復キーを Mac の外に置く。初期設定の中でオンになっていたら、「パスワード」の同期をオフにする前に、「パスワード」アプリで回復キーを探して控える
- [ ] システム設定 → Apple Account → iCloud で、「パスワード」の同期をオフにする（すすめる設定。AI が動く Mac に、人のパスワードとパスキーを置かないため）。残すか消すかを聞かれたら、この Mac から消すほうを選ぶ。**同期がオンのまま、項目を手で消さない**（iPhone からも消えるため）
- [ ] macOS を更新し、再起動する
- [ ] 人の認証コードが、AI が動く Mac に届かないようにする。新しい Mac の「メッセージ」で、「iCloud にメッセージを保管」をオフにする（聞かれたら、この Mac だけを選ぶ。メッセージを使わないなら、サインアウトする）。そのあと iPhone の設定で、「テキストメッセージ転送」と「ほかのデバイスでの通話」から新しい Mac を外す。iPhone ミラーリングは設定しない

**終わりの条件**: macOS の更新が残っていない。FileVault がオン。

## 段階 3 共通のツール

新しい Mac のブラウザでこの手順書を開き、ターミナルに上から貼ります。**はじめの数分は、管理者のパスワードを聞かれるので席を離れないでください。**

- [ ] Homebrew を入れる（[brew.sh](https://brew.sh/) と同じコマンド）

  ```bash
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  ```

- [ ] 同じターミナルで、共通のツールを入れる

  ```bash
  eval "$(/opt/homebrew/bin/brew shellenv zsh)"
  git clone https://github.com/snoozers/setup.git ~/setup
  git clone https://github.com/snoozers/dotfiles.git ~/dotfiles
  cd ~/setup/mac && make install
  ```

- [ ] シェル、vim、Claude Code の共通の設定を入れる

  ```bash
  bash ~/dotfiles/bin/setup.sh
  ```

- [ ] 使うターミナルのフォントを `MesloLGS NF` にする
- [ ] [Raycast を設定する](../README.md#raycast-の設定手動)
- [ ] 新しいターミナルで `cd ~/setup/mac && make check PROFILE=private` を打つ

**終わりの条件**: `make check` の段階 3 が `✔` になる。

## 段階 4 私用の設定

- [ ] ブラウザのプロファイルを 2 つ作る。人用（`snoozers`）と AI 用（`snoozers-agent`）。人用では、ブラウザの同期をオンにしない（パスワードとパスキーが、この Mac に同期されるため）
- [ ] AI 用のプロファイルで Claude Code にサインインする（`claude` を起動する）。ここから先は、困ったら新しい Mac の Claude に聞ける
- [ ] 私用の設定を入れる。GitHub へのログインが要るところで止まるので、表示のとおりにログインする

  ```bash
  cd ~/setup/mac && make profile PROFILE=private
  ```

- [ ] もう一度 `make profile PROFILE=private` を打つ。残りが進む
- [ ] 新しいターミナルで `cd ~/setup/mac && make check PROFILE=private` を打つ

**終わりの条件**: `make check` の段階 4 が `✔` になる。

## 段階 5 戻す

ファイルを運ぶだけなら、段階 2 のあとから始められます。

- [ ] 「運ぶ」と決めたものを、AirDrop か暗号化した外付けディスクで移し、**新しい Mac で開いて確かめる**
- [ ] Claude Code のメモリ（`~/.claude/projects/<フォルダー名>/memory`）を、同じ場所に置く
- [ ] `~/.zshrc_local` は写さず、要る行だけを書く。トークンは書かない
- [ ] Claude Code の `/mcp` で Notion を認証する
- [ ] AWS を使うなら、AWS のリポジトリの手順書に沿って、AI 用のユーザーでつなぐ（使わないなら飛ばしてよい）
- [ ] AI 用のアカウントに、古い Mac を使わずにサインインできる
- [ ] 人のアカウントには、人用のプロファイルから、iPhone の QR コードかセキュリティキーでサインインする。**この Mac にパスキーを保存しない。** 終わったらサインアウトする
- [ ] 使うアプリを入れ、サインインする（iOS アプリを作るなら Xcode も）
- [ ] 段階 1 で決めた控えを取り始める
- [ ] macOS の設定を、[下の表](#macos-の設定)を見て直す

**終わりの条件**: Issue の段階 5 のチェックがすべて付いている。`make check` に `✖` がない。

## 段階 6 併用

1 週間、新しい Mac だけで作業します。古い Mac で新しい作業をすると、取り残しがまた増えます。

- [ ] 古い Mac を開いたら、開いた理由を Issue に 1 行書き、新しい Mac で足りるようにする

**終わりの条件**: 最後に古い Mac が必要になってから、7 日たった。

## 段階 7 片付け

ここからは、元に戻せない操作があります。順番を変えないでください。

### 7-1 もう一度、点検する

古い Mac で打ちます。

```bash
cd ~/setup && git pull && cd mac && make old-check
```

### 関門 A: 古い Mac の認証を外す前

認証を外すと、古い Mac から push できなくなります。1 つでも欠けていれば、先へ進みません。

- [ ] 最後に古い Mac が必要になってから、7 日たった
- [ ] `make old-check` に出たものは、Issue で「運んだ」か「捨てる」と決めたものだけ。「調べられなかったもの」があれば、GitHub の画面などで 1 件ずつ確かめ、結果を Issue に書いた
- [ ] 「ここでは見ていないもの」を、もう一度自分で見た（併用の間に増えたものも含む）
- [ ] 運んだものを、新しい Mac で開けた
- [ ] 秘密のファイルの扱いが済んだ
- [ ] AI 用のアカウントに、新しい Mac だけでサインインできた

### 7-2 古い Mac の認証を外す

- [ ] 古い Mac で、AWS と GitHub からログアウトする

  ```bash
  aws logout --all
  aws sso logout
  brew upgrade --yes gh && gh auth logout --hostname github.com --user snoozers-agent
  ```

  `gh auth logout` は、古い Mac のトークンも取り消します（古い版の gh は取り消さないので、先に新しくします）。失敗したら、もう一度打ちます。それでもだめなときだけ、GitHub の画面で AI 用のアカウントの「GitHub CLI」の許可を取り消します。**このとき、新しい Mac の gh も使えなくなるので、`make profile` でログインし直します。**
- [ ] iPhone か、新しい Mac の人用のプロファイルで、人と AI 用のアカウントの SSH 鍵、個人トークン、AWS のアクセスキーの一覧を見て、古い Mac のものがあれば消す。どこで使っているか分からないものは、使っている場所を先に探す
- [ ] 古い Mac だけにあるパスキー（ブラウザに保存したものなど）を、それぞれのアカウントの設定から消す。先に、**消すパスキーを使わずにサインインできる**ことを確かめる。iCloud で同期しているパスキーは、iPhone でも使うので消さない
- [ ] 古い Mac の Claude Code で `/logout` を打つ。ブラウザの claude.ai からもログアウトする

### 関門 B: 初期化する前

初期化すると、古い Mac のものはすべてなくなります。

- [ ] 認証を外したあとも、新しい Mac で `make check` に `✖` が 1 つもなく、`git pull` が成功する

  ```bash
  cd ~/setup/mac && make check PROFILE=private
  git -C ~/external-brain pull
  ```

- [ ] 人のアカウントに、古い Mac を使わずにサインインできる
- [ ] 新しい Mac の控えがある
- [ ] 目の前の Mac が古いほうだと、「この Mac について」で確かめた

### 7-3 初期化する

- [ ] 古い Mac で、システム設定 → 一般 → 転送またはリセット → 「すべてのコンテンツと設定を消去」
- [ ] Apple Account のデバイス一覧に古い Mac が残っていれば、外す
- [ ] この手順書の間違いを直す PR を、Claude に頼む（次に使うのは数年後なので、直せるのはいまだけ）
- [ ] 移行の Issue を閉じる

## 会社の PC

段階 2 と 3 だけを行います。会社の決まりがあれば、そちらを優先します。

**先に確かめること**: Homebrew と各アプリを入れてよいか（Docker Desktop は、会社の規模によって有料）。Claude Code を使ってよいか。

- [ ] [段階 2](#段階-2-初期設定) の「移行アシスタントを使わない」、FileVault、macOS の更新を行う。個人の Apple Account でサインインしない
- [ ] [段階 3](#段階-3-共通のツール) の Homebrew を入れる
- [ ] 同じターミナルで、入れるアプリを選んで入れる

  ```bash
  eval "$(/opt/homebrew/bin/brew shellenv zsh)"
  git clone https://github.com/snoozers/setup.git ~/setup
  git clone https://github.com/snoozers/dotfiles.git ~/dotfiles
  brew install --yes fzf
  cd ~/setup/mac && make install-interactive
  ```

- [ ] 共通の設定を入れる: `bash ~/dotfiles/bin/setup.sh`
- [ ] 使うターミナルのフォントを `MesloLGS NF` にする（一覧の `font-meslo-for-powerlevel10k`）
- [ ] 新しいターミナルで `cd ~/setup/mac && make check PROFILE=work` を打つ

**終わりの条件**: `make check` の最後に「終わりです」と出る。

**しないこと**
- 個人の Apple Account、`snoozers`、`snoozers-agent` でサインインしない
- `make profile PROFILE=private` を打たない
- 私用の `~/.zshrc_local` を写さない
- `setup` と `dotfiles` を直しても、会社の PC から push しない（公開リポジトリに、会社の情報を出さないため）

## 困ったとき

| 起きたこと | すること |
|---|---|
| `brew` が見つからない | `eval "$(/opt/homebrew/bin/brew shellenv zsh)"` を打つか、新しいターミナルを開く |
| `make install` で一部が失敗した | もう一度 `make install`（会社の PC では `make install-interactive` で、失敗したものだけを選ぶ）。同じものがまた失敗したら、そのまま先へ進む（`claude-code` だけは、入るまで進まない） |
| GitHub のログイン画面が、人用のアカウントで開いた | 承認せず、https://github.com/login/device を AI 用のプロファイルで開く |
| `setup` か `dotfiles` の間違いを見つけた | 移行を止めず、その場は手で直して進む。直すことは Issue に書き、段階 4 のあとで PR にする |

## macOS の設定

いまの設定です。気になるものだけ直します。

| 場所 | 設定 |
|---|---|
| 外観 | ダークモード |
| キーボード → 入力ソース | ABC と日本語（ローマ字）。ライブ変換、自動スペル修正、ピリオドの自動入力はオフ |
| デスクトップと Dock | Dock を自動的に隠す。最近のアプリを表示しない |
| Finder | すべての拡張子とステータスバーを表示。カラム表示。新しいウインドウはホーム。外付けディスクをデスクトップに表示 |
| スクリーンショット（⌘⇧5 → オプション） | 保存先は `~/Pictures/スクリーンショット`（先にフォルダーを作る） |
