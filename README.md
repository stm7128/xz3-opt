# XZ3 Optimizer (`xz3-opt`)

[日本語版 README](README.ja.md)

Safe, reversible APatch module with a zero-dependency offline WebUI for **Sony Xperia XZ3 (801SO / Android 10)**. Designed to work smoothly under `temproot` sessions via APatch Manager's **WebUI** and **Action** buttons.

## Features

| Feature | Script | Description |
| :--- | :--- | :--- |
| **zram tuning** | `scripts/zram.sh` | Adjust zram size (default `2048` MiB, capped at `4096` MiB), algorithm (`lz4` with fallback), and `vm.swappiness` (`100`). Saves original values to `state/zram.bak` with `restore`. |
| **Charging limit** | `scripts/charge-limit.sh` | Pause charging at target % (default `80%`) and resume at hysteresis % (default `75%`). Auto-probes writable nodes (`input_suspend`, `charging_enabled`, `smart_charging_interruption`) and restores charging on stop/uninstall via `trap`. |
| **Display resolution** | `scripts/display.sh` | One-tap toggle between QHD+ (`1440x2880 @ 560 dpi`) and FHD+ (`1080x2160 @ 420 dpi`). Resettable anytime (`wm size reset` / `wm density reset`). |
| **CPU max clock** | `scripts/cpu.sh` | SDM845 profiles: `stock` (`1.77 / 2.80 GHz`), `balanced` (`1.52 / 2.09 GHz`), `saver` (`1.23 / 1.54 GHz`). Automatically resets on reboot. |
| **System font** | `scripts/font.sh` | Bind-mounts user-selected `.ttf`/`.otf`/`.ttc` fonts from `/sdcard/Fonts` or `/sdcard/Download` over Roboto / NotoSansCJK (no reboot required, resets on reboot). |
| **Live RRO & nav** | `scripts/theme.sh` | Instant no-reboot switcher for Android 10 gesture navigation (even with 3rd-party launchers), accent colors, icon shapes, icon packs, dark mode, and animation scale. |
| **Reversible debloat** | `scripts/debloat.sh` | Uses `pm disable-user --user 0` only (never uninstalls). Per-app WebUI toggles with impact notes (48 verified 801SO/optional apps), recording disabled packages in `state/debloat-disabled.txt` for `restore`. |
| **Live telemetry** | `scripts/telemetry.sh` | Displays free/total RAM, zram usage, battery % and temperature, CPU temperature and max clocks, display mode, and charging-limit state in the WebUI. |

## Build & Install

1. Package the module ZIP:
   ```powershell
   powershell.exe -NoProfile -ExecutionPolicy Bypass -File build-zip.ps1
   ```
2. Install the generated `xz3-opt-v0.1.0.zip` from **APatch Manager → Modules**.
3. Open **WebUI** to configure and apply settings, or tap **Action** to apply `config.conf`.

## Notes

- **zram / charging limit / CPU profiles** reset automatically on reboot.
- **Debloat** and **display resolution** persist in Android state across reboots; use **Restore All** / **QHD+** (or `uninstall.sh`) to revert.
- Under `temproot`, installing via `apd module install` stages files under `/data/adb/modules_update/xz3-opt/` awaiting reboot; copy them into `/data/adb/modules/xz3-opt/` (and remove `update`) to activate immediately in the current session.
- The WebUI is in Japanese (`801SO` is a Japan-exclusive SoftBank model).

## License

[MIT](LICENSE)
