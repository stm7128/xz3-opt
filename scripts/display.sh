#!/system/bin/sh
# Safe, reversible display resolution/DPI switcher for Xperia XZ3 (1440x2880@560 <-> 1080x2160@420).
# Usage: display.sh {fhd|stock|status}

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
MODDIR="${MODDIR:-$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)}"
export MODDIR
. "$SCRIPT_DIR/common.sh"

FHD_SIZE="1080x2160"
FHD_DENSITY="420"

cmd_fhd() {
    wm size "$FHD_SIZE" >/dev/null 2>&1 || {
        log "[display] failed to set wm size $FHD_SIZE"
        return 1
    }
    wm density "$FHD_DENSITY" >/dev/null 2>&1 || {
        log "[display] failed to set wm density $FHD_DENSITY"
        return 1
    }
    log "[display] set FHD+ (${FHD_SIZE} @ ${FHD_DENSITY} dpi). Note: persists across reboot; reset anytime."
}

cmd_stock() {
    wm size reset >/dev/null 2>&1 || true
    wm density reset >/dev/null 2>&1 || true
    log "[display] reset to physical default (1440x2880 @ 560 dpi)."
}

cmd_status() {
    sz="$(wm size 2>/dev/null | tail -n 1 | tr -d '\r')"
    dn="$(wm density 2>/dev/null | tail -n 1 | tr -d '\r')"
    log "[display] ${sz:-unknown} | ${dn:-unknown}"
}

case "${1:-status}" in
    fhd)    cmd_fhd ;;
    stock)  cmd_stock ;;
    reset)  cmd_stock ;;
    status) cmd_status ;;
    *)
        echo "Usage: $0 {fhd|stock|status}" >&2
        exit 1
        ;;
esac
