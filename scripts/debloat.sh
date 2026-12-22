#!/system/bin/sh
# Reversible debloat helper using `pm disable-user --user 0` (never uninstalls).
# Usage: debloat.sh {apply|restore|status}

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
MODDIR="${MODDIR:-$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)}"
export MODDIR
. "$SCRIPT_DIR/common.sh"

LIST_DIR="$MODDIR/lists"
RECORD_FILE="$STATE_DIR/debloat-disabled.txt"

pkg_installed() {
    pm path "$1" >/dev/null 2>&1
}

pkg_disabled() {
    pm list packages -d --user 0 2>/dev/null | grep -qx "package:$1"
}

cmd_apply() {
    touch "$RECORD_FILE"
    count=0
    for list in "$LIST_DIR"/*.txt; do
        [ -f "$list" ] || continue
        while IFS= read -r raw || [ -n "$raw" ]; do
            pkg="$(printf '%s' "$raw" | sed 's/#.*$//' | tr -d ' \t\r')"
            [ -n "$pkg" ] || continue
            if ! pkg_installed "$pkg"; then
                continue
            fi
            if pkg_disabled "$pkg"; then
                continue
            fi
            if pm disable-user --user 0 "$pkg" >/dev/null 2>&1; then
                if ! grep -qx "$pkg" "$RECORD_FILE" 2>/dev/null; then
                    echo "$pkg" >> "$RECORD_FILE"
                fi
                count=$((count + 1))
                log "[debloat] disabled: $pkg"
            else
                log "[debloat] failed to disable: $pkg"
            fi
        done < "$list"
    done
    if [ "$count" -gt 0 ]; then
        sync 2>/dev/null || true
    fi
    log "[debloat] apply complete (newly disabled: $count)"
    if [ "$count" -gt 0 ]; then
        log "[debloat] Note: pm disable-user persists across reboots. Restore with: sh $0 restore"
    fi
}

cmd_restore() {
    if [ ! -s "$RECORD_FILE" ]; then
        log "[debloat] no recorded disabled packages to restore."
        return 0
    fi
    restored=0
    tmp="$RECORD_FILE.tmp"
    : > "$tmp"
    while IFS= read -r pkg || [ -n "$pkg" ]; do
        [ -n "$pkg" ] || continue
        if pm enable "$pkg" >/dev/null 2>&1; then
            restored=$((restored + 1))
            log "[debloat] enabled: $pkg"
        else
            echo "$pkg" >> "$tmp"
            log "[debloat] failed to enable: $pkg (kept in record)"
        fi
    done < "$RECORD_FILE"
    mv "$tmp" "$RECORD_FILE"
    if [ "$restored" -gt 0 ]; then
        sync 2>/dev/null || true
    fi
    log "[debloat] restore complete (enabled: $restored)"
}

cmd_status() {
    if [ -s "$RECORD_FILE" ]; then
        n="$(wc -l < "$RECORD_FILE" | tr -d ' ')"
        log "[debloat] recorded disabled packages: $n ($RECORD_FILE)"
    else
        log "[debloat] recorded disabled packages: 0"
    fi
}

case "${1:-status}" in
    apply)   cmd_apply ;;
    restore) cmd_restore ;;
    status)  cmd_status ;;
    *)
        echo "Usage: $0 {apply|restore|status}" >&2
        exit 1
        ;;
esac
