# cc-session-hub

**Dual-account Claude Code + Ghostty session hub, tab title pinner, per-session Git/GitHub identity switcher, and quick-action toolbar for macOS.**

> **English Summary:** `cc-session-hub` packages a zero-daemon workflow for heavy Claude Code users on macOS + Ghostty:
> - **Dual-account commands (`cw` / `cp2`) & statusline** with `CORP` / `PERS` badges, context bar, 5h/7d rate-limit countdowns, and git branch status.
> - **Session Hub HTML Dashboard (`~/ClaudeSessions.html`) & `ghostty-claude://` URL Launcher (`GhosttyClaudeLauncher.app`)** to track active/parked sessions by UUID, pin `💤 <Title>` on Ghostty tabs when exiting, resume in one click from the browser, and safely bulk-close parked sessions (`cc-park`).
> - **Claude Code UI Mods (`git-account` & `quick-buttons`)** adding a per-session Git/GitHub identity switcher (`Ctrl+X G`, `/git-account`) and a prompt toolbar (auto `caffeinate` while thinking, completion chime/notification, screenshot path insert, double-tap `/compact` & `/clear`, Finder/Terminal/Memory openers).
>
> Quick start: `git clone <repo-url> && cd cc-session-hub && ./install.sh` (supports `--dry-run`).

---

## 主な機能

### 1. デュアルアカウント運用 & リッチ Statusline（`cw` / `cp2`）

仕事用（`~/.claude`）と個人用（`~/.claude-personal`）の 2 つの Claude Code プロファイルをワンコマンドで使い分けられます。

- **`cw`**: 既定プロファイル（`~/.claude`）で `claude` を起動
- **`cp2`**: 個人プロファイル（`CLAUDE_CONFIG_DIR="$HOME/.claude-personal"`）で `claude` を起動
- **`statusline.sh`**: フッターに以下を 1 行で表示
  - `CORP` / `PERS` アカウントバッジ（`.oauthAccount.organizationType` / `CLAUDE_CONFIG_DIR` / `CC_PROFILE_BADGE` から判定）
  - 使用中モデル・Effort レベル
  - コンテキスト使用率プログレスバー（`ctx ████░░░░ 48%`）
  - 5 時間 / 7 日間レート制限使用率とリセット時刻・残り時間カウントダウン
  - 作業ディレクトリの Git ブランチ名 & 未コミット変更マーカー（`*`）

### 2. セッション単位 Git / GitHub アカウント切替 Mod（`git-account`）

同じマシン上で仕事用・個人用の GitHub アカウントをセッション単位で安全に切り替えます（グローバルな `~/.gitconfig` や `gh auth switch` を汚しません）。

- プロンプト下の左端ボタン（`git:既定` / `git:CORP` / `git:PERS`）をクリックしてトグル
- ショートカット **`Ctrl+X G`**（または `Ctrl+X Ctrl+G`）で即時切り替え
- スラッシュコマンド `/git-account [corp|pers|toggle|off|reload]` でも操作可能
- `GH_TOKEN` は毎回 `gh auth token --user <login>` からオンメモリで取得し、ディスクへ書き出しません
- コミット名義（`GIT_AUTHOR_*` / `GIT_COMMITTER_*`）はそのセッション配下のサブプロセスのみに適用されます

### 3. クイックアクションツールバー Mod（`quick-buttons`）

Claude Code のプロンプト下部に便利なワンクリックボタン群を追加します。

| ボタン | 機能 |
| --- | --- |
| **状態** | `git status` のブランチ名・変更件数・未追跡件数をトースト表示 |
| **スクショ** | macOS の最新スクリーンショットのパスをプロンプトへ自動挿入 |
| **コピー** | 直前の Claude の返答全文をクリップボードへコピー |
| **通知 / 🔔通知** | 応答完了時にサウンド（`Glass.aiff`）＋ macOS 通知センターで通知 |
| **圧縮** | `/compact` を実行（**3 秒以内の 2 回押し**で誤操作防止） |
| **☕応答中 / ☕常時 / ☕オフ** | `caffeinate -dims -w <CLAUDE_PID>` によるスリープ防止（既定は応答中だけオン） |
| **クリア** | `/clear` を実行（**3 秒以内の 2 回押し**で誤操作防止） |
| **Finder** | 現在の作業ディレクトリを Finder で開く |
| **端末** | 現在の作業ディレクトリで新しいターミナルを開く（`CC_TERMINAL_APP` で変更可、既定 `Ghostty`） |
| **メモリ** | 現在のプロジェクト（無ければホーム）の Claude メモリフォルダを開く |

### 4. Session Hub ダッシュボード & Ghostty ワンクリック再開

開いたまま放置してメモリを消費しがちな Ghostty タブを安全に退避（Park）し、必要なときにワンクリックで元のディレクトリ・プロファイル・UUID のまま再開できます。

- **タブタイトル自動ピン留め**: `claude` 終了時に該当セッションのタイトルを取得して Ghostty タブに `💤 <Title>` を固定表示（`cc-unpin` または `cd` で解除）
- **その場で再開（`ccr`）**: 終了直後のタブで `ccr` を打つだけで直前のプロファイル・UUID を即再開
- **HTML ダッシュボード（`cc-open` / `~/ClaudeSessions.html`）**:
  - 稼働中・退避中（Tracked）と最近の全履歴（Recent 100 件）を高速インデックス化（キャッシュヒット時 `< 0.05s`）
  - 検索、アカウントフィルタ（`CORP` / `PERS`）、ステータスフィルタ（稼働中・退避中・ピン留め・アーカイブ）、フォルダフィルタ
  - スター（ピン留め）、一言メモ、完了アーカイブをブラウザ `localStorage` に保存
  - **「▶ Ghostty で再開」** ボタンで `ghostty-claude://resume?...` を起動し、`GhosttyClaudeLauncher.app` 経由で Ghostty の新タブを開いて即 `--resume`
  - **「📋 コマンドをコピー」** ボタンで任意のターミナル用コマンドもコピー可能
- **一括安全退避（`cc-park`）**:
  - 稼働中の `claude` プロセスを検査し、`sessions.json` に退避登録済みのセッションだけを安全に `SIGTERM` 終了（未追跡セッションは保護スキップ）
  - 終了したタブには再開コマンドと `💤 <Title>` を TTY 出力

---

## アーキテクチャ

```mermaid
flowchart LR
  Z["zsh wrapper (cw / cp2 / claude)"] -->|"writes PID mark"| M["~/.cache/cc-active/<pid>"]
  C["Claude Code Hook (SessionStart / UserPromptSubmit)"] -->|"writes session_id"| M
  C -->|"async sync"| H["cc-hub"]
  M --> H
  J["~/.claude*/projects/*/*.jsonl"] -->|"head/tail seek parse"| H
  H -->|"writes atomic JSON"| D["~/.local/share/cc-hub/sessions.json"]
  H -->|"generates"| HTML["~/ClaudeSessions.html"]
  HTML -->|"ghostty-claude://resume?..."| L["GhosttyClaudeLauncher.app"]
  L -->|"open-url"| H
  H -->|"osascript (argv)"| G["Ghostty new tab (CC_LAUNCH_SID)"]
  G -->|"interactive zsh hook"| Z
  P["cc-park --close"] -->|"reads"| D
  P -->|"SIGTERM tracked only"| C
```

---

## 動作要件

- **macOS**（Ghostty AppleScript・`LaunchServices`・`caffeinate`・`osascript` を使用）
- **Ghostty**（AppleScript `new surface configuration` 対応バージョン / 1.3+）
- **Claude Code CLI**（`claude`）
- **Xcode Command Line Tools**（`clang` — `GhosttyClaudeLauncher.app` のビルドに必要）
- **Python 3**（標準ライブラリのみ使用、追加 pip パッケージ不要）
- **jq**（`statusline.sh` で必須: `brew install jq`）
- **GitHub CLI (`gh`)**（任意: `git-account` Mod で `GH_TOKEN` を切り替える場合: `brew install gh`）

---

## クイックスタート

```bash
git clone https://github.com/your-org/cc-session-hub.git
cd cc-session-hub

# 変更内容を事前確認したい場合
./install.sh --dry-run

# インストール実行
./install.sh
```

インストール後、シェルを再読み込みし、Git/GitHub アカウント設定ファイルを編集してください。

```zsh
source ~/.zshrc
```

`~/.config/cc-session-hub/accounts.json` を開いて、ご自身の GitHub ID とコミット用メールアドレスを設定します：

```json
{
  "corp": {
    "label": "CORP",
    "login": "your-work-github-id",
    "ident": {
      "name": "Your Work Name",
      "email": "12345678+your-work-github-id@users.noreply.github.com"
    }
  },
  "pers": {
    "label": "PERS",
    "login": "your-personal-github-id",
    "ident": null
  }
}
```

> **Tip:** `ident` を `null` にしたアカウントでは `~/.gitconfig` の `user.name` / `user.email` がそのまま使われます。設定を変更したら Claude Code 内で `/git-account reload` を実行すると即反映されます。

### 2 つ目の Claude アカウント（`cp2`）の初回ログイン

```zsh
cp2
```

初回起動時にブラウザ認証を行えば `~/.claude-personal` に別アカウントとしてログインが保存され、以降は `cw` / `cp2` で即座に切り替えられます。

---

## `install.sh` が行う変更（非破壊・自動バックアップ）

1. `~/.local/bin/{cc-hub,cc-park,cc-session-hook}` を配置
2. `~/.config/cc-session-hub/cc-session-hub.zsh` を配置し、`accounts.json` が未作成の場合のみサンプルから生成
3. `~/.zshrc` に `source "$HOME/.config/cc-session-hub/cc-session-hub.zsh"` を追記（未設定時のみ）
4. `~/.claude/statusline.sh` と `~/.claude/mods/{git-account,quick-buttons}` を配置
5. `~/.claude/settings.json` と `~/.claude-personal/settings.json` に既存の値を上書きせずに `hooks`・`statusLine`・`env.CLAUDE_CODE_PLUGIN_DIRS` をマージ（`keybindings.json` にも `ctrl+x g` をマージ）
6. `~/.config/ghostty/config` に `shell-integration-features = no-title` を追記（既存の `shell-integration-features` が無い場合のみ）
7. `~/Applications/GhosttyClaudeLauncher.app` を `clang` でコンパイルし、アドホック署名 & `lsregister` で `ghostty-claude://` を登録
8. `cc-hub sync` を実行して `~/ClaudeSessions.html` を初期生成

既存ファイルを変更する場合はすべて `*.bak-YYYYMMDD-HHMMSS` を作成してから更新します。

---

## カスタマイズ & Ghostty メモリ最適化

### 環境変数によるカスタマイズ

| 環境変数 | 既定値 | 説明 |
| --- | --- | --- |
| `CC_PERSONAL_DIR` | `$HOME/.claude-personal` | 個人用 Claude Code 設定ディレクトリ |
| `CC_HUB_HTML` | `$HOME/ClaudeSessions.html` | Session Hub HTML の出力先パス |
| `CC_GIT_ACCOUNTS_FILE` | `$HOME/.config/cc-session-hub/accounts.json` | `git-account` Mod が読み込む JSON パス |
| `CC_PROFILE_BADGE` | *(未設定)* | Statusline 左端バッジを任意の文字列（`CORP` / `PERS` 等）で強制上書き |
| `CC_TERMINAL_APP` | `Ghostty` | `quick-buttons` の「端末」ボタンで開くアプリ名 |
| `CC_SESSION_HUB_NO_ALIASES` | `0` | `1` にすると `cw` / `cp2` エイリアスの定義をスキップ |

### Ghostty のおすすめ設定（`config/ghostty.example.conf`）

長時間の Claude Code セッションでメモリ消費を抑えつつ、タブタイトルピン留め（`💤 <Title>`）を有効にするための推奨設定です：

```ini
# タブタイトルのピン留め（💤 <Title>）がシェル統合に上書きされないようにする
shell-integration-features = no-title

# 長時間セッション向けのメモリ上限チューニング
scrollback-limit = 2000000
image-storage-limit = 32000000
```

---

## コマンド & ショートカット一覧

| コマンド / キー | 説明 |
| --- | --- |
| `cw` | 仕事用（既定 `~/.claude`）で Claude Code を起動 |
| `cp2` | 個人用（`~/.claude-personal`）で Claude Code を起動 |
| `ccr` | 現在のタブで直前に終了したセッションを再開 |
| `cc-open` | `cc-hub sync` を実行して `~/ClaudeSessions.html` をブラウザで開く |
| `cc-unpin` | 現在のタブに固定された `💤 <Title>` ピン留めを解除 |
| `cc-park` | 稼働中の Claude プロセスのうち退避済み・未追跡を一覧表示 |
| `cc-park --close` | 退避済みの Claude プロセスのみ確認付きで安全終了（`--yes` で確認スキップ） |
| `cc-hub sync` | `sessions.json` と `~/ClaudeSessions.html` を手動再生成 |
| `Ctrl+X G` | （Claude Code 内）`git-account` をトグル切り替え |
| `/git-account [corp\|pers\|toggle\|off\|reload]` | （Claude Code 内）Git / GitHub アカウントの確認・切替・設定再読込 |

---

## セキュリティ設計

- **バックグラウンド常駐デーモンなし**: 常駐プロセスや HTTP サーバーは一切動かさず、フックとオンデマンド実行のみで完結します。
- **厳格な入力検証**: `ghostty-claude://resume` URL はスキーム・アクション・厳格な UUID 正規表現・プロファイル名・制御文字の有無・実ディレクトリ存在チェックを通過したものだけを受け付けます。
- **シェルインジェクション防止**: `osascript` はすべて `argv` 経由（`on run argv`）で引数を渡し、文字列結合によるコード実行を行いません。
- **重複起動ガード**: すでに稼働中のセッション UUID に対する URL 再開リクエストは新しいタブを開かず、既存の Ghostty へ通知してフォーカスします。
- **未追跡プロセス保護**: `cc-park --close` は `cc-active/<ppid>` と `sessions.json` の双方で UUID が確認できたプロセスにのみ `SIGTERM` を送信し、管理外プロセスはスキップ保護します。
- **原子的ファイル更新**: `sessions.json`・`cache.json`・`ClaudeSessions.html`・`settings.json` はすべて一時ファイル書き込み＋`os.replace()` とファイルロックで破損を防ぎます。

---

## アンインストール

```bash
./uninstall.sh --dry-run  # 削除対象を確認
./uninstall.sh            # アンインストール実行
```

`GhosttyClaudeLauncher.app`、`cc-hub` / `cc-park` / `cc-session-hook`、`~/.zshrc` の読み込み行、および `settings.json` 内のフック/Mod 参照をきれいに削除します。**Claude Code の会話履歴（`~/.claude/projects`・`~/.claude-personal/projects`）や `~/.config/cc-session-hub/accounts.json` は保持されます。**

---

## License

[MIT](./LICENSE)
