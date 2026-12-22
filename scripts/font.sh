#!/system/bin/sh
# Safe, reversible system font changer using bind mounts (works immediately under temproot).
# Scans /sdcard/Fonts, /sdcard/Download, and $MODDIR/fonts for .ttf / .otf / .ttc files.
# Usage: font.sh {list|apply-latin <path>|apply-jp <path>|fetch-google <family>|restore|status}

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
MODDIR="${MODDIR:-$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)}"
export MODDIR
. "$SCRIPT_DIR/common.sh"

FONT_STAGE="$STATE_DIR/fonts"
MOUNT_REC="$STATE_DIR/font-mounts.txt"
mkdir -p "$FONT_STAGE" 2>/dev/null

validate_font_file() {
    src="$1"
    if [ -z "$src" ] || [ ! -f "$src" ]; then
        log "[font] file not found: ${src:-<empty>}"
        return 1
    fi
    case "$src" in
        *.ttf|*.TTF|*.otf|*.OTF|*.ttc|*.TTC) return 0 ;;
        *)
            log "[font] unsupported extension (use .ttf / .otf / .ttc): $src"
            return 1
            ;;
    esac
}

record_mount() {
    tgt="$1"
    touch "$MOUNT_REC"
    if ! grep -qx "$tgt" "$MOUNT_REC" 2>/dev/null; then
        echo "$tgt" >> "$MOUNT_REC"
    fi
}

unmount_target() {
    tgt="$1"
    if grep -q " $tgt " /proc/mounts 2>/dev/null; then
        umount "$tgt" 2>/dev/null || umount -l "$tgt" 2>/dev/null || true
    fi
}

bind_font() {
    src="$1"
    tgt="$2"
    [ -f "$tgt" ] || return 0
    unmount_target "$tgt"
    if mount -o bind "$src" "$tgt" 2>/dev/null; then
        record_mount "$tgt"
        log "[font] bound $(basename "$src") -> $tgt"
        return 0
    fi
    log "[font] failed to bind-mount $tgt"
    return 1
}

stage_font() {
    src="$1"
    slot="$2"
    ext="${src##*.}"
    dst="$FONT_STAGE/${slot}.${ext}"
    cp -f "$src" "$dst" || {
        log "[font] failed to copy $src -> $dst"
        return 1
    }
    chmod 644 "$dst" 2>/dev/null || true
    chown 0:0 "$dst" 2>/dev/null || true
    if command -v chcon >/dev/null 2>&1; then
        chcon u:object_r:system_file:s0 "$dst" 2>/dev/null || true
    fi
    echo "$dst"
}

cmd_list() {
    for dir in "$MODDIR/fonts" "/sdcard/Fonts" "/sdcard/Download"; do
        [ -d "$dir" ] || continue
        find "$dir" -maxdepth 2 -type f \( -iname '*.ttf' -o -iname '*.otf' -o -iname '*.ttc' \) 2>/dev/null | sort
    done
}

cmd_apply_latin() {
    src="$1"
    validate_font_file "$src" || return 1
    staged="$(stage_font "$src" "latin")" || return 1
    bound=0
    for tgt in \
        /system/fonts/Roboto-Regular.ttf \
        /system/fonts/Roboto-Medium.ttf \
        /system/fonts/Roboto-Bold.ttf
    do
        if [ -f "$tgt" ]; then
            bind_font "$staged" "$tgt" && bound=$((bound + 1))
        fi
    done
    [ "$bound" -gt 0 ] || {
        log "[font] no matching Roboto targets found."
        return 1
    }
    echo "$src" > "$STATE_DIR/font-latin.txt"
    log "[font] latin font applied ($bound target(s)). Reopen apps to see changes."
}

cmd_apply_jp() {
    src="$1"
    validate_font_file "$src" || return 1
    staged="$(stage_font "$src" "jp")" || return 1
    bound=0
    for tgt in \
        /system/fonts/NotoSansCJK-Regular.ttc \
        /system/fonts/NotoSansJP-Regular.otf
    do
        if [ -f "$tgt" ]; then
            bind_font "$staged" "$tgt" && bound=$((bound + 1))
        fi
    done
    [ "$bound" -gt 0 ] || {
        log "[font] no matching CJK/JP font targets found."
        return 1
    }
    echo "$src" > "$STATE_DIR/font-jp.txt"
    log "[font] Japanese font applied ($bound target(s)). Reopen apps to see changes."
}

cmd_restore() {
    count=0
    if [ -f "$MOUNT_REC" ]; then
        while IFS= read -r tgt || [ -n "$tgt" ]; do
            [ -n "$tgt" ] || continue
            unmount_target "$tgt"
            count=$((count + 1))
            log "[font] unmounted $tgt"
        done < "$MOUNT_REC"
        rm -f "$MOUNT_REC"
    fi
    rm -f "$STATE_DIR/font-latin.txt" "$STATE_DIR/font-jp.txt"
    log "[font] restore complete (unmounted: $count). Reopen apps to see default fonts."
}

cmd_fetch_google() {
    family="$1"
    if [ -z "$family" ]; then
        log "[font] missing Google Fonts family name."
        return 1
    fi
    # Encode spaces as '+' for css2 API and build safe local filename
    encoded="$(printf '%s' "$family" | sed 's/  */+/g; s/[^A-Za-z0-9+._-]//g')"
    safe_name="$(printf '%s' "$family" | sed 's/  */_/g; s/[^A-Za-z0-9._-]//g')"
    if [ -z "$encoded" ] || [ -z "$safe_name" ]; then
        log "[font] invalid family name: $family"
        return 1
    fi
    css_url="https://fonts.googleapis.com/css2?family=${encoded}&display=swap"
    log "[font] fetching Google Fonts metadata: $family"

    css=""
    if command -v curl >/dev/null 2>&1; then
        css="$(curl -fsSL -A "Mozilla/4.0" --max-time 20 "$css_url" 2>/dev/null || true)"
    elif command -v wget >/dev/null 2>&1; then
        css="$(wget -qO- -U "Mozilla/4.0" "$css_url" 2>/dev/null || true)"
    else
        log "[font] neither curl nor wget is available."
        return 1
    fi

    if [ -z "$css" ]; then
        log "[font] failed to fetch CSS (check network or font family name)."
        return 1
    fi

    font_url="$(printf '%s\n' "$css" | sed -n 's/.*url(\(https:\/\/fonts\.gstatic\.com\/[^)]*\)).*/\1/p' | head -n 1)"
    if [ -z "$font_url" ]; then
        log "[font] no downloadable font URL found for '$family'."
        return 1
    fi

    ext="ttf"
    case "$font_url" in
        *.otf|*.OTF) ext="otf" ;;
        *.ttc|*.TTC) ext="ttc" ;;
    esac

    mkdir -p /sdcard/Fonts 2>/dev/null || true
    dst="/sdcard/Fonts/${safe_name}.${ext}"
    tmp="${dst}.tmp"
    rm -f "$tmp"

    log "[font] downloading -> $dst"
    ok=0
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL --max-time 45 "$font_url" -o "$tmp" 2>/dev/null && ok=1
    else
        wget -qO "$tmp" "$font_url" 2>/dev/null && ok=1
    fi

    if [ "$ok" -ne 1 ] || [ ! -s "$tmp" ]; then
        rm -f "$tmp"
        log "[font] download failed."
        return 1
    fi

    size="$(wc -c < "$tmp" | tr -d ' ')"
    if ! is_uint "$size" || [ "$size" -lt 4096 ]; then
        rm -f "$tmp"
        log "[font] downloaded file too small (${size} bytes); aborting."
        return 1
    fi

    mv -f "$tmp" "$dst"
    log "[font] saved: $dst (${size} bytes)"
    echo "SAVED=$dst"
}

cmd_status() {
    latin="$(cat "$STATE_DIR/font-latin.txt" 2>/dev/null || echo 'default')"
    jp="$(cat "$STATE_DIR/font-jp.txt" 2>/dev/null || echo 'default')"
    log "[font] status: latin=$(basename "$latin") jp=$(basename "$jp")"
}

case "${1:-status}" in
    list)         cmd_list ;;
    apply-latin)  cmd_apply_latin "${2:-}" ;;
    apply-jp)     cmd_apply_jp "${2:-}" ;;
    fetch-google) cmd_fetch_google "${2:-}" ;;
    restore)      cmd_restore ;;
    status)       cmd_status ;;
    *)
        echo "Usage: $0 {list|apply-latin <file>|apply-jp <file>|fetch-google <family>|restore|status}" >&2
        exit 1
        ;;
esac
