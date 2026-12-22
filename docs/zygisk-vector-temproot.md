# Android 10 APatch `temproot` で NeoZygisk + LSPosed / Vector を起動する手順（PC 不要）

Xperia XZ3（`801SO` / Android 10 / API 29 / ブートローダーロック / APatch `temproot`）上で、**PC を経由せず端末単体で** **NeoZygisk + LSPosed（または Vector）** を安定稼働させるための知見まとめです。

> 本リポジトリは NeoZygisk / LSPosed / Vector 本体を再配布しません。公式リリースからご自身で導入してください。
> - `JingMatrix/NeoZygisk`（verified: `v2.4`）
> - **`JingMatrix/LSPosed`（推奨 / verified: `v1.11.0 (7209)` / API `100`）** — Manager GUI「有効化済み」・通知・モジュールすべて正常動作
> - `JingMatrix/Vector`（代替 / verified: `v2.2-3080` / API `102`） — CLI 運用は可能だが GUI は「未有効化」表示（後述）
> - **Zygisk 実装は必ず 1 つだけ**入れてください（複数同時は不可）。

---

## 1. 初回セットアップ（端末のみで完結）

1. APatch Manager（または `apd module install <zip>`）から `NeoZygisk` と **`LSPosed v1.11.0`**（または `Vector v2.2-3080`）の公式 Release ZIP をインストールします。
2. **`temproot` の起動前に、使いたい Xposed モジュール APK と Manager APK を先に `pm install` しておきます**（後述の `dex2oat wrapper` フリーズ回避）。
   - Manager APK を後から入れる場合も、必ずデーモン停止中に `zygisk-vector.sh install-manager` を使ってください。
3. 端末のターミナル（Termux 等）で root 権限を取得し、同梱スクリプトを実行します：

```sh
sh /data/adb/modules/xz3-opt/scripts/zygisk-vector.sh start
```

このスクリプトは `zygisk_lsposed`（優先）または `zygisk_vector` を自動検出し、以下を順番どおりに 1 回で実行します：
1. `modules_update/` にある保留モジュールを `/data/adb/modules/` へ昇格
2. `zygisk/` ディレクトリが存在するか検証（`customize.sh` 未実行の検出）
3. `/data/resource-cache` に残った不要な `tmpfs` マウントがあれば解除
4. `/system/fonts/*` のフォント bind-mount があればソフトリブート前に解除
5. `apd sepolicy --live --apply` で両モジュールの `sepolicy.rule` を適用
6. 既存の `zygisk-ptrace64` / `zygiskd64` / `lspd` / `vectord` を PID 指定で停止し、ロックファイルを掃除
7. `zygisksu/post-fs-data.sh` で `zygisk-ptrace64` を切り離し起動
8. `cd /data/adb/modules/<id>` したうえで `setsid app_process` でデーモン（`lspd` / `vectord`）を起動
9. **1 回だけ** `stop; sleep 2; start`（ソフトリブート）を実行

---

## 2. 動作確認

ソフトリブート後 20 秒ほど待ってから実行します：

```sh
sh /data/adb/modules/xz3-opt/scripts/zygisk-vector.sh status
```

### LSPosed `v1.11.0` の正常時（推奨）
- `zygisk-ptrace64` / `zygiskd64` / `lspd` が稼働中
- 通知に **`LSPosed の読み込み完了通知`** が表示
- Manager アプリ（またはパラサイトマネージャー）で **`有効化済み / 1.11.0 (7209) - Zygisk`**（`API バージョン 100`）が表示

### Vector `v2.2-3080` の正常時（代替）
- `zygisk-ptrace64` / `zygiskd64` / `vectord` が稼働中
- 公式 CLI（`/data/adb/modules/zygisk_vector/cli`）から管理可能：

```sh
CLI=/data/adb/modules/zygisk_vector/cli
sh "$CLI" modules ls
sh "$CLI" modules enable <package>
sh "$CLI" scope set <package> com.android.systemui/0
sh "$CLI" status
```

※ モジュールを有効化・更新したあとは、システム全体を再起動せず対象アプリだけ再起動すれば反映されます（例: `killall com.android.systemui`）。

---

## 3. 実機検証で判明した Android 10 `temproot` 固有の罠

| 症状 | 原因 | 対処 |
| :--- | :--- | :--- |
| `service.sh` を叩いても `lspd` / `vectord` が起動しない | Android 10 の `toybox unshare` が `--propagation slave` 非対応 | `service.sh` ではなく [zygisk-vector.sh](../scripts/zygisk-vector.sh) の `setsid app_process` を使う |
| RRO オーバーレイがすべて `STATE_NO_IDMAP`（`---`）で消える | `mount --make-rslave /` が効かない状態で `mount -t tmpfs tmpfs /data/resource-cache` が走り、グローバルの `/data/resource-cache` が空になる | `umount -l /data/resource-cache` してから再起動（スクリプトで自動対処） |
| `zygisk/` ディレクトリが無くモジュールが一切ロードされない | `apd module install` が途中で失敗し、`customize.sh`（`zygisk/*.so` 生成・`bin/dex2oat{32,64}` のパッチ）が未実行のまま残っている | システム正常起動後に `apd module install <zip>` をやり直し、`modules_update/` から昇格する |
| ソフトリブート後、`zygote` が落ち続けて `system_server` が上がらない | 単一 TTF（例: 日本語フォント）を `/system/fonts/NotoSansCJK-Regular.ttc` に bind-mount したままソフトリブートすると `Typeface` preload が `invalid font data` で失敗する | ソフトリブート前に必ず `umount` する（スクリプトで自動対処）。フォント適用は起動完了後に実施する |
| `resolve realpath for bin/dex2oat{32,64} failed` / `DEX fetch transaction failed` | デーモンが別ディレクトリから起動され、相対パスの `bin/`・`framework/*.dex` が見つからない | 必ず `cd /data/adb/modules/<id>` してから起動（スクリプトで自動対処） |
| デーモン稼働中に `pm install` すると端末がフリーズする | `dex2oat wrapper` と Android 10 SELinux `Enforcing` の競合（`avc: denied ... dex2oat_exec`） | APK のインストールは **デーモンを起動する前** に済ませる |
| 端末が突然ハードリブートする | 4.9 カーネルで短時間に `stop; start` を何度も繰り返すと `kswapd0`（`isolate_lru_pages` `BUG_ON`）を踏むことがある | 必要な設定を揃えてから **1 回だけ** `stop; sleep 2; start` する |
| `pm install manager.apk` で `avc: denied` | `/data/adb` 配下を `system_server` が直接読めない | `/data/local/tmp/` にコピーして `chmod 644` 後にインストール（`zygisk-vector.sh install-manager` で自動実行） |
| `pkill -9 lspd` で旧デーモンが残り新デーモンが起動しない | Android 10 `toybox` でプロセス名変更後の `pkill` が取りこぼすことがある | `ps -A -o PID,NAME` で PID を取得して `kill -9` する（スクリプトで自動対処） |

---

## 4. LSPosed と Vector の比較（`801SO` / Android 10）

| バージョン | フレームワーク & フック | Manager GUI | 通知から起動 | 備考 |
| :--- | :---: | :---: | :---: | :--- |
| **`LSPosed v1.11.0 (7209)`** | OK | **OK（有効化済み）** | **OK** | 推奨 |
| `Vector v2.2-3080` | OK | NG（未有効化表示） | NG | `Main.forkCommon` NPE。CLI 運用は可能 |
| `Vector v2.2-3120` | NG | NG | NG | Android 10 で `system_server` が上がらず不採用 |
