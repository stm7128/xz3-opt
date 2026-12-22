#!/system/bin/sh
# APatch Manager Action button entry point.
# Useful under temproot: applies config.conf in the current session and prints status.

MODDIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
export MODDIR
. "$MODDIR/scripts/common.sh"

log "=== xz3-opt action.sh ==="

if [ "${ENABLE_ZRAM:-0}" = "1" ]; then
    sh "$MODDIR/scripts/zram.sh" apply
fi
sh "$MODDIR/scripts/zram.sh" status

if [ "${ENABLE_CHARGE_LIMIT:-0}" = "1" ]; then
    sh "$MODDIR/scripts/charge-limit.sh" start
else
    sh "$MODDIR/scripts/charge-limit.sh" stop
fi
sh "$MODDIR/scripts/charge-limit.sh" status

if [ "${ENABLE_DEBLOAT:-0}" = "1" ]; then
    sh "$MODDIR/scripts/debloat.sh" apply
fi

if [ "${DISPLAY_MODE:-stock}" = "fhd" ]; then
    sh "$MODDIR/scripts/display.sh" fhd
fi
sh "$MODDIR/scripts/display.sh" status

if [ "${CPU_PROFILE:-stock}" != "stock" ]; then
    sh "$MODDIR/scripts/cpu.sh" apply
fi
sh "$MODDIR/scripts/cpu.sh" status

if [ -n "${FONT_LATIN_PATH:-}" ]; then
    sh "$MODDIR/scripts/font.sh" apply-latin "$FONT_LATIN_PATH"
fi
if [ -n "${FONT_JP_PATH:-}" ]; then
    sh "$MODDIR/scripts/font.sh" apply-jp "$FONT_JP_PATH"
fi

log "=== xz3-opt action.sh complete ==="
