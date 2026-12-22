#!/system/bin/sh
# Common helper functions for xz3-opt module scripts.

MODDIR="${MODDIR:-$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)}"
CONFIG_FILE="${CONFIG_FILE:-$MODDIR/config.conf}"
STATE_DIR="${STATE_DIR:-$MODDIR/state}"
LOG_DIR="${LOG_DIR:-$MODDIR/logs}"
LOG_FILE="${LOG_FILE:-$LOG_DIR/xz3-opt.log}"

mkdir -p "$STATE_DIR" "$LOG_DIR" 2>/dev/null

if [ -f "$CONFIG_FILE" ]; then
    # shellcheck source=/dev/null
    . "$CONFIG_FILE"
fi

log() {
    ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 'time')"
    msg="[$ts] $*"
    printf '%s\n' "$msg"
    printf '%s\n' "$msg" >> "$LOG_FILE" 2>/dev/null || true
}

is_uint() {
    case "${1:-}" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}
