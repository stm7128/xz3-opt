# XZ3 Optimizer (`xz3-opt`)

[English README](README.md)

Xperia XZ3（801SO / Android 10）向けの、**元に戻せる・安全な** APatch モジュール雛形です。
`temproot` 運用でも使えるよう、APatch Manager の **Action ボタン**（`action.sh`）からの手動適用を主経路にしています。

## 含まれる機能（すべて `config.conf` で ON/OFF・値変更可能）

| 機能 | スクリプト | 概要 |
| :--- | :--- | :--- |
| **zram 調整** | `scripts/zram.sh` | 4GB RAM 向けに zram サイズ（既定 `2048` MiB）・アルゴリズム（`lz4`）・`vm.swappiness`（`100`）を調整。初回適用時に `state/zram.bak` へ退避し、`restore` で復元。 |
| **充電制限** | `scripts/charge-limit.sh` | 指定％（既定 `80`%）で充電一時停止、`75`% 以下で再開（ヒステリシス付き）。終了・アンインストール時は `trap` で必ず充電を復帰。 |
| **不要アプリ整理** | `scripts/debloat.sh` | `pm disable-user --user 0` のみ使用（アンインストールしない）。WebUI から個別 ON/OFF 可。無効化したものだけ `state/debloat-disabled.txt` に記録し `restore` で復帰。 |
| **解像度・DPI** | `scripts/display.sh` | QHD+（`1440x2880@560`）↔ FHD+（`1080x2160@420`）のワンタップ切替（`wm size reset` で復帰）。 |
| **CPU 上限クロック** | `scripts/cpu.sh` | SDM845 向け `stock` / `balanced`（1516/2092 MHz） / `saver`（1228/1536 MHz）。再起動で自然復帰。 |
| **システムフォント** | `scripts/font.sh` | `/sdcard/Fonts` や `/sdcard/Download` の `.ttf`/`.otf`/`.ttc` を Roboto / NotoSansCJK へ bind mount 適用（再起動不要・再起動で自動復帰）。 |
| **RRO / ナビ切替** | `scripts/theme.sh` | 再起動なしでジェスチャナビ強制ON、アクセントカラー、アイコン形状、アイコンパック、ダークモード、アニメ速度を切替。 |
| **温度・メモリ表示** | `scripts/telemetry.sh` | WebUI の Status カードに RAM / zram / 電池温度 / CPU 温度・上限 / 解像度を表示。 |

## 使い方

1. `build-zip.ps1` を実行して `xz3-opt-v0.1.0.zip` を作成します。
   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File modules\xz3-opt\build-zip.ps1
   ```
2. APatch Manager の **Modules** から ZIP をインストールします。
3. **WebUI** ボタン（`webroot/index.html`）から、zram サイズ・充電制限％・不要アプリ整理の ON/OFF や状態確認・ログ表示を操作できます。
4. **Action** ボタンでも現在の `config.conf` を一括適用できます（`temproot` では再起動のたびに APatch 有効化後に実行）。

## 充電制御ノードの確認（重要）

Sony 4.9.186 カーネルの充電制御 sysfs パスは環境で異なる場合があるため、まずは以下で読み取り確認してください：

```sh
sh /data/adb/modules/xz3-opt/scripts/charge-limit.sh probe
```

自動検出されない場合は、表示されたノードを `config.conf` の `CHARGE_CTRL_NODE` / `CHARGE_STOP_VAL` / `CHARGE_RESUME_VAL` に設定します。

## 復元・注意点

- **zram / 充電制限**：再起動で自動的に元に戻ります。手動で戻す場合は `zram.sh restore` / `charge-limit.sh stop` を実行してください。
- **debloat**：`pm disable-user` は `/data` に保存されるため**再起動をまたいで残ります**。元に戻す場合は `sh scripts/debloat.sh restore` を実行してください（モジュール削除時は `uninstall.sh` も復元を試みます）。
- **ログ・状態**：すべてモジュール内の `logs/xz3-opt.log` と `state/` に保存されます。
