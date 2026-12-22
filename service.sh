#!/system/bin/sh
# APatch late_start service entry point (safe for temproot sessions too).

MODDIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
export MODDIR
. "$MODDIR/scripts/common.sh"

log "=== xz3-opt service.sh start ==="

if [ "${ENABLE_ZRAM:-0}" = "1" ]; then
    sh "$MODDIR/scripts/zram.sh" apply
fi

if [ "${ENABLE_CHARGE_LIMIT:-0}" = "1" ]; then
    sh "$MODDIR/scripts/charge-limit.sh" start
fi

if [ "${ENABLE_DEBLOAT:-0}" = "1" ]; then
    sh "$MODDIR/scripts/debloat.sh" apply
fi

if [ "${DISPLAY_MODE:-stock}" = "fhd" ]; then
    sh "$MODDIR/scripts/display.sh" fhd
fi

if [ "${CPU_PROFILE:-stock}" != "stock" ]; then
    sh "$MODDIR/scripts/cpu.sh" apply
fi

if [ -n "${FONT_LATIN_PATH:-}" ]; then
    sh "$MODDIR/scripts/font.sh" apply-latin "$FONT_LATIN_PATH"
fi
if [ -n "${FONT_JP_PATH:-}" ]; then
    sh "$MODDIR/scripts/font.sh" apply-jp "$FONT_JP_PATH"
fi

log "=== xz3-opt service.sh done ==="
