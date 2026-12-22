#!/system/bin/sh
# Cleanly stops background daemons and restores reversible settings on module removal.

MODDIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
export MODDIR
. "$MODDIR/scripts/common.sh"

log "=== xz3-opt uninstall.sh ==="

sh "$MODDIR/scripts/charge-limit.sh" stop
sh "$MODDIR/scripts/zram.sh" restore
sh "$MODDIR/scripts/cpu.sh" restore
sh "$MODDIR/scripts/font.sh" restore
sh "$MODDIR/scripts/display.sh" stock

if [ -s "$STATE_DIR/debloat-disabled.txt" ]; then
    log "[debloat] Restoring packages previously disabled by xz3-opt..."
    sh "$MODDIR/scripts/debloat.sh" restore
fi

log "=== xz3-opt uninstall.sh complete ==="
