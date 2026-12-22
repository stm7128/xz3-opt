#!/system/bin/sh
# xz3-opt: Start NeoZygisk + LSPosed (or Vector) cleanly on Android 10 APatch temproot (PC-free)
# Note: This script does NOT bundle NeoZygisk, LSPosed, or Vector binaries.
#       Install them first via APatch Manager / `apd module install` from the official releases.

MOD_ZYGISK="/data/adb/modules/zygisksu"
MOD_LSPOSED="/data/adb/modules/zygisk_lsposed"
MOD_VECTOR="/data/adb/modules/zygisk_vector"
UPD_ZYGISK="/data/adb/modules_update/zygisksu"
UPD_LSPOSED="/data/adb/modules_update/zygisk_lsposed"
UPD_VECTOR="/data/adb/modules_update/zygisk_vector"

log() {
    echo "[zygisk-xposed] $*"
}

require_root() {
    if [ "$(id -u)" != "0" ]; then
        log "ERROR: root required"
        exit 1
    fi
}

detect_framework() {
    if [ -d "$MOD_LSPOSED" ] || [ -d "$UPD_LSPOSED" ]; then
        FW_KIND="lsposed"
        FW_MOD="$MOD_LSPOSED"
        FW_UPD="$UPD_LSPOSED"
        FW_PROC="lspd"
        FW_MAIN="org.lsposed.lspd.Main"
        FW_LOG="/data/local/tmp/lspd.log"
    elif [ -d "$MOD_VECTOR" ] || [ -d "$UPD_VECTOR" ]; then
        FW_KIND="vector"
        FW_MOD="$MOD_VECTOR"
        FW_UPD="$UPD_VECTOR"
        FW_PROC="vectord"
        FW_MAIN="org.matrix.vector.daemon.VectorDaemon"
        FW_LOG="/data/local/tmp/vectord.log"
    else
        FW_KIND=""
    fi
}

promote_if_pending() {
    name="$1"
    upd="$2"
    dst="$3"
    if [ -d "$upd" ]; then
        log "promoting pending update: $name"
        rm -rf "$dst"
        mv "$upd" "$dst" 2>/dev/null || { cp -a "$upd" "$dst" && rm -rf "$upd"; }
        rm -f "$dst/update"
    fi
}

stop_by_name() {
    for p in $(ps -A -o PID,NAME 2>/dev/null | grep -E "zygisk-ptrace|zygiskd|lspd|vectord" | grep -v grep | awk '{print $1}'); do
        kill -9 "$p" 2>/dev/null || true
    done
}

unmount_fonts_if_needed() {
    # Single TTF bind-mounted onto NotoSansCJK-Regular.ttc breaks Zygote Typeface preload
    # on soft reboot (IllegalArgumentException: invalid font data).
    for f in /system/fonts/NotoSansCJK-Regular.ttc /system/fonts/Roboto-Regular.ttf /system/fonts/Roboto-Medium.ttf /system/fonts/Roboto-Bold.ttf; do
        if grep -q " $f " /proc/mounts 2>/dev/null; then
            log "unmounting font bind-mount before soft reboot: $f"
            umount "$f" 2>/dev/null || true
        fi
    done
}

cmd_status() {
    detect_framework
    echo "=== Framework ==="
    echo "${FW_KIND:-none}"
    echo "=== Daemons ==="
    ps -A -o PID,PPID,NAME 2>/dev/null | grep -E "zygisk-ptrace|zygiskd|lspd|vectord" | grep -v grep || echo "(none running)"
    if [ "$FW_KIND" = "vector" ] && [ -f "$FW_MOD/cli" ]; then
        echo "=== Vector CLI ==="
        sh "$FW_MOD/cli" status 2>&1 || true
        sh "$FW_MOD/cli" modules ls 2>&1 || true
    fi
    if [ "$FW_KIND" = "lsposed" ] && [ -d /data/adb/lspd/log ]; then
        echo "=== LSPosed Log (latest) ==="
        ls -t /data/adb/lspd/log/verbose_*.log 2>/dev/null | head -n 1 | xargs -r tail -n 15 2>/dev/null || true
    fi
}

cmd_stop() {
    log "stopping NeoZygisk + Xposed daemons..."
    stop_by_name
    sleep 1
    log "stopped"
}

cmd_start() {
    require_root
    promote_if_pending "zygisksu" "$UPD_ZYGISK" "$MOD_ZYGISK"
    detect_framework
    if [ -n "$FW_KIND" ]; then
        promote_if_pending "$FW_KIND" "$FW_UPD" "$FW_MOD"
    fi

    if [ ! -d "$MOD_ZYGISK" ] || [ -z "$FW_KIND" ] || [ ! -d "$FW_MOD" ]; then
        log "ERROR: install NeoZygisk (zygisksu) and LSPosed (zygisk_lsposed) or Vector (zygisk_vector) first."
        exit 1
    fi

    # Verify customize.sh actually ran (zygisk/*.so must exist)
    if [ ! -d "$FW_MOD/zygisk" ]; then
        log "ERROR: $FW_MOD/zygisk is missing (customize.sh did not run)."
        log "Re-install the module ZIP cleanly with: /data/adb/apd module install <zip>"
        exit 1
    fi

    # Avoid stale empty tmpfs masking /data/resource-cache idmaps (causes STATE_NO_IDMAP on RROs)
    umount -l /data/resource-cache 2>/dev/null || true

    # Prevent Zygote Typeface preload crash during soft reboot
    unmount_fonts_if_needed

    # Apply SELinux rules for both modules
    if [ -x /data/adb/apd ]; then
        [ -f "$MOD_ZYGISK/sepolicy.rule" ] && /data/adb/apd sepolicy --live --apply "$MOD_ZYGISK/sepolicy.rule" 2>/dev/null || true
        [ -f "$FW_MOD/sepolicy.rule" ] && /data/adb/apd sepolicy --live --apply "$FW_MOD/sepolicy.rule" 2>/dev/null || true
    fi

    # Stop any previous instances cleanly by PID (toybox pkill can miss renamed processes)
    stop_by_name
    rm -f /data/adb/lspd/lock 2>/dev/null || true
    sleep 1

    # 1. Start NeoZygisk monitor detached
    log "starting NeoZygisk..."
    sh "$MOD_ZYGISK/post-fs-data.sh" </dev/null >/data/local/tmp/neozygisk.log 2>&1 &
    sleep 2

    # 2. Start LSPosed/Vector daemon from its own directory WITHOUT Android 10-incompatible
    #    `unshare --propagation slave` (avoids contaminating global /data/resource-cache).
    log "starting $FW_KIND daemon ($FW_PROC)..."
    (
        cd "$FW_MOD" || exit 1
        setsid /system/bin/app_process \
            -Djava.class.path="$FW_MOD/daemon.apk" \
            /system/bin --nice-name="$FW_PROC" \
            "$FW_MAIN" \
            --system-server-max-retry=3 \
            </dev/null >"$FW_LOG" 2>&1 &
    )
    sleep 3

    # 3. Single soft reboot so zygote64 gets attached and daemon injects cleanly.
    #    Avoid repeated back-to-back soft reboots on 4.9 kernels (kswapd0 LRU risk).
    log "performing single soft reboot (stop; sleep 2; start)..."
    stop
    sleep 2
    start
    log "done. Wait ~20s then run: $0 status"
}

cmd_install_manager() {
    require_root
    detect_framework
    if [ -z "$FW_KIND" ] || [ ! -f "$FW_MOD/manager.apk" ]; then
        log "ERROR: manager.apk not found (detected framework: ${FW_KIND:-none})"
        exit 1
    fi
    # system_server cannot read /data/adb directly under SELinux Enforcing
    tmp_apk="/data/local/tmp/${FW_KIND}-manager.apk"
    cp "$FW_MOD/manager.apk" "$tmp_apk"
    chmod 644 "$tmp_apk"
    pm install -r "$tmp_apk"
    rm -f "$tmp_apk"
}

case "${1:-status}" in
    start)           cmd_start ;;
    stop)            cmd_stop ;;
    status)          cmd_status ;;
    install-manager) cmd_install_manager ;;
    *)
        echo "Usage: $0 {start|stop|status|install-manager}"
        exit 1
        ;;
esac
