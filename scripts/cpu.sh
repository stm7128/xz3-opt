#!/system/bin/sh
# Safe, reversible CPU max-frequency limiter for Xperia XZ3 (SDM845).
# Verified policies: policy0 (Silver 0-3, max 1766400 kHz), policy4 (Gold 4-7, max 2803200 kHz).
# Usage: cpu.sh {apply|restore|stock|balanced|saver|status}

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
MODDIR="${MODDIR:-$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)}"
export MODDIR
. "$SCRIPT_DIR/common.sh"

P0="/sys/devices/system/cpu/cpufreq/policy0"
P4="/sys/devices/system/cpu/cpufreq/policy4"
BACKUP_FILE="$STATE_DIR/cpu.bak"

save_backup() {
    [ -f "$BACKUP_FILE" ] && return 0
    o0="$(cat "$P0/cpuinfo_max_freq" 2>/dev/null || cat "$P0/scaling_max_freq" 2>/dev/null || echo '')"
    o4="$(cat "$P4/cpuinfo_max_freq" 2>/dev/null || cat "$P4/scaling_max_freq" 2>/dev/null || echo '')"
    {
        echo "ORIG_P0_MAX=$o0"
        echo "ORIG_P4_MAX=$o4"
    } > "$BACKUP_FILE"
    log "[cpu] backup saved: p0=${o0:-?} p4=${o4:-?}"
}

write_freq() {
    pol="$1"
    val="$2"
    label="$3"
    [ -n "$val" ] && is_uint "$val" || return 0
    node="$pol/scaling_max_freq"
    if [ ! -w "$node" ]; then
        log "[cpu] $node not writable (skipping)."
        return 1
    fi
    # Clamp to cpuinfo_min_freq..cpuinfo_max_freq when readable
    cmin="$(cat "$pol/cpuinfo_min_freq" 2>/dev/null || echo 300000)"
    cmax="$(cat "$pol/cpuinfo_max_freq" 2>/dev/null || echo 3000000)"
    if [ "$val" -lt "$cmin" ]; then val="$cmin"; fi
    if [ "$val" -gt "$cmax" ]; then val="$cmax"; fi
    if echo "$val" > "$node" 2>/dev/null; then
        mhz="$(expr "$val" / 1000)"
        log "[cpu] $label max -> ${mhz} MHz ($val kHz)"
        return 0
    fi
    log "[cpu] failed to write $val to $node"
    return 1
}

apply_profile() {
    prof="$1"
    save_backup
    case "$prof" in
        stock)
            cmd_restore
            ;;
        balanced)
            write_freq "$P0" 1516800 "silver"
            write_freq "$P4" 2092800 "gold"
            ;;
        saver)
            write_freq "$P0" 1228800 "silver"
            write_freq "$P4" 1536000 "gold"
            ;;
        custom)
            write_freq "$P0" "${CPU0_MAX_KHZ:-1766400}" "silver"
            write_freq "$P4" "${CPU4_MAX_KHZ:-2803200}" "gold"
            ;;
        *)
            log "[cpu] unknown profile: $prof"
            return 1
            ;;
    esac
}

cmd_restore() {
    o0="1766400"
    o4="2803200"
    if [ -f "$BACKUP_FILE" ]; then
        # shellcheck source=/dev/null
        . "$BACKUP_FILE"
        [ -n "${ORIG_P0_MAX:-}" ] && o0="$ORIG_P0_MAX"
        [ -n "${ORIG_P4_MAX:-}" ] && o4="$ORIG_P4_MAX"
    fi
    write_freq "$P0" "$o0" "silver"
    write_freq "$P4" "$o4" "gold"
}

cmd_status() {
    m0="$(cat "$P0/scaling_max_freq" 2>/dev/null || cat "$P0/cpuinfo_max_freq" 2>/dev/null || echo '')"
    m4="$(cat "$P4/scaling_max_freq" 2>/dev/null || cat "$P4/cpuinfo_max_freq" 2>/dev/null || echo '')"
    g0="$(cat "$P0/scaling_governor" 2>/dev/null || echo '?')"
    s0="?"
    s4="?"
    is_uint "$m0" && s0="$(expr "$m0" / 1000)"
    is_uint "$m4" && s4="$(expr "$m4" / 1000)"
    log "[cpu] status: silver=${s0}MHz gold=${s4}MHz gov=${g0}"
}

case "${1:-status}" in
    apply)    apply_profile "${CPU_PROFILE:-stock}" ;;
    stock)    apply_profile stock ;;
    balanced) apply_profile balanced ;;
    saver)    apply_profile saver ;;
    restore)  cmd_restore ;;
    status)   cmd_status ;;
    *)
        echo "Usage: $0 {apply|restore|stock|balanced|saver|status}" >&2
        exit 1
        ;;
esac
