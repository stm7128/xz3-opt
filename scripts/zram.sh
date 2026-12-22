#!/system/bin/sh
# Safe, reversible zram sizing and swappiness helper for Xperia XZ3 (4GB RAM).
# Usage: zram.sh {apply|restore|status}

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
MODDIR="${MODDIR:-$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)}"
export MODDIR
. "$SCRIPT_DIR/common.sh"

ZRAM_SYS="/sys/block/zram0"
ZRAM_DEV="/dev/block/zram0"
SWAPPINESS_NODE="/proc/sys/vm/swappiness"
BACKUP_FILE="$STATE_DIR/zram.bak"
# Require at least 512 MiB of free RAM headroom after decompressing swapped pages
HEADROOM_KB=524288

read_active_algo() {
    if [ ! -r "$ZRAM_SYS/comp_algorithm" ]; then
        echo ""
        return
    fi
    tr ' ' '\n' < "$ZRAM_SYS/comp_algorithm" | sed -n 's/^\[\(.*\)\]$/\1/p' | head -n 1
}

algo_supported() {
    want="$1"
    [ -n "$want" ] && [ -r "$ZRAM_SYS/comp_algorithm" ] || return 1
    tr ' ' '\n' < "$ZRAM_SYS/comp_algorithm" | sed 's/^\[//;s/\]$//' | grep -qx "$want"
}

zram_used_kb() {
    awk '$1=="/dev/block/zram0" {print $4}' /proc/swaps 2>/dev/null | head -n 1
}

mem_avail_kb() {
    awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null | head -n 1
}

save_backup() {
    [ -f "$BACKUP_FILE" ] && return 0
    orig_size="$(cat "$ZRAM_SYS/disksize" 2>/dev/null || echo 0)"
    orig_algo="$(read_active_algo)"
    orig_swap="$(cat "$SWAPPINESS_NODE" 2>/dev/null || echo '')"
    {
        echo "ORIG_DISKSIZE=$orig_size"
        echo "ORIG_ALGO=$orig_algo"
        echo "ORIG_SWAPPINESS=$orig_swap"
    } > "$BACKUP_FILE"
    log "[zram] backup saved: disksize=$orig_size algo=${orig_algo:-unknown} swappiness=${orig_swap:-unknown}"
}

check_swapoff_safe() {
    used="$(zram_used_kb)"
    is_uint "$used" || used=0
    [ "$used" -eq 0 ] && return 0

    avail="$(mem_avail_kb)"
    is_uint "$avail" || avail=0
    need="$(expr "$used" + "$HEADROOM_KB")"

    if [ "$avail" -lt "$need" ]; then
        used_mb="$(expr "$used" / 1024)"
        avail_mb="$(expr "$avail" / 1024)"
        need_mb="$(expr "$need" / 1024)"
        log "[zram] aborted to avoid freeze: zram used=${used_mb} MiB, MemAvailable=${avail_mb} MiB (need >= ${need_mb} MiB)."
        log "[zram] close background apps and retry, or apply right after reboot."
        return 1
    fi
    return 0
}

apply_swappiness() {
    val="$1"
    if [ -n "$val" ] && is_uint "$val" && [ -w "$SWAPPINESS_NODE" ]; then
        if [ "$val" -le 200 ]; then
            echo "$val" > "$SWAPPINESS_NODE" 2>/dev/null && \
                log "[zram] vm.swappiness -> $val"
        fi
    fi
}

configure_zram() {
    target_bytes="$1"
    target_algo="$2"

    if [ ! -d "$ZRAM_SYS" ] || [ ! -b "$ZRAM_DEV" ]; then
        log "[zram] /dev/block/zram0 not available; skipping."
        return 1
    fi

    cur_bytes="$(cat "$ZRAM_SYS/disksize" 2>/dev/null || echo 0)"
    cur_algo="$(read_active_algo)"
    if [ "$cur_bytes" = "$target_bytes" ] && { [ -z "$target_algo" ] || [ "$cur_algo" = "$target_algo" ]; }; then
        if [ "$target_bytes" = "0" ] || grep -q "$ZRAM_DEV" /proc/swaps 2>/dev/null; then
            log "[zram] disksize and algorithm already match; skipping swapoff."
            return 0
        fi
    fi

    if grep -q "$ZRAM_DEV" /proc/swaps 2>/dev/null; then
        check_swapoff_safe || return 1
        sync 2>/dev/null || true
        if [ -w /proc/sys/vm/drop_caches ]; then
            echo 1 > /proc/sys/vm/drop_caches 2>/dev/null || true
        fi
        log "[zram] running swapoff (may pause briefly)..."
        swapoff "$ZRAM_DEV" 2>/dev/null || {
            log "[zram] swapoff failed (RAM pressure?); aborting without changes."
            return 1
        }
    fi

    if [ -w "$ZRAM_SYS/reset" ]; then
        echo 1 > "$ZRAM_SYS/reset" 2>/dev/null || true
    fi

    if [ -n "$target_algo" ] && algo_supported "$target_algo" && [ -w "$ZRAM_SYS/comp_algorithm" ]; then
        if echo "$target_algo" > "$ZRAM_SYS/comp_algorithm" 2>/dev/null; then
            log "[zram] comp_algorithm -> $target_algo"
        else
            log "[zram] failed to set comp_algorithm=$target_algo; keeping default."
        fi
    elif [ -n "$target_algo" ]; then
        log "[zram] comp_algorithm '$target_algo' not supported; keeping $(read_active_algo)."
    fi

    if [ "$target_bytes" = "0" ]; then
        log "[zram] disksize set to 0 (disabled)."
        return 0
    fi

    if ! echo "$target_bytes" > "$ZRAM_SYS/disksize" 2>/dev/null; then
        log "[zram] failed to write disksize=$target_bytes."
        return 1
    fi

    if ! mkswap "$ZRAM_DEV" >/dev/null 2>&1; then
        log "[zram] mkswap failed."
        return 1
    fi

    if ! swapon "$ZRAM_DEV" 2>/dev/null; then
        log "[zram] swapon failed."
        return 1
    fi

    log "[zram] active: disksize=$target_bytes bytes ($(expr "$target_bytes" / 1048576) MiB) algo=$(read_active_algo)"
    return 0
}

cmd_apply() {
    size_mb="${ZRAM_SIZE_MB:-0}"
    if ! is_uint "$size_mb"; then
        log "[zram] invalid ZRAM_SIZE_MB='$size_mb'"
        return 1
    fi
    if [ "$size_mb" -eq 0 ]; then
        log "[zram] ZRAM_SIZE_MB=0; skipping."
        return 0
    fi
    if [ "$size_mb" -gt 4096 ]; then
        log "[zram] refusing ZRAM_SIZE_MB=$size_mb (> 4096 MiB safety cap)."
        return 1
    fi

    save_backup
    target_bytes="$(expr "$size_mb" \* 1048576)"
    if ! configure_zram "$target_bytes" "${ZRAM_ALGO:-}"; then
        return 1
    fi
    apply_swappiness "${VM_SWAPPINESS:-}"
}

cmd_restore() {
    if [ ! -f "$BACKUP_FILE" ]; then
        log "[zram] no backup file found; nothing to restore."
        return 0
    fi
    # shellcheck source=/dev/null
    . "$BACKUP_FILE"
    if [ -n "${ORIG_DISKSIZE:-}" ]; then
        configure_zram "$ORIG_DISKSIZE" "${ORIG_ALGO:-}" || return 1
    fi
    apply_swappiness "${ORIG_SWAPPINESS:-}"
}

cmd_status() {
    if [ ! -d "$ZRAM_SYS" ]; then
        log "[zram] not present"
        return 0
    fi
    cur_size="$(cat "$ZRAM_SYS/disksize" 2>/dev/null || echo 0)"
    cur_mb="$(expr "$cur_size" / 1048576 2>/dev/null || echo 0)"
    cur_algo="$(read_active_algo)"
    cur_swap="$(cat "$SWAPPINESS_NODE" 2>/dev/null || echo '?')"
    log "[zram] status: ${cur_mb} MiB, algo=${cur_algo:-?}, swappiness=${cur_swap}"
    if grep -q "$ZRAM_DEV" /proc/swaps 2>/dev/null; then
        log "[zram] $(grep "$ZRAM_DEV" /proc/swaps)"
    else
        log "[zram] swap inactive"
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
