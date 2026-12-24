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

read_prop() {
    file="$1"
    key="$2"
    [ -f "$file" ] || return 0
    grep "^${key}=" "$file" 2>/dev/null | head -n 1 | cut -d= -f2-
}

http_get_text() {
    url="$1"
    if command -v curl >/dev/null 2>&1; then
        curl -fsSL -H "User-Agent: xz3-opt" "$url" 2>/dev/null
    elif [ -x /data/adb/ap/bin/busybox ]; then
        /data/adb/ap/bin/busybox wget -qO- "$url" 2>/dev/null
    elif command -v wget >/dev/null 2>&1; then
        wget -qO- "$url" 2>/dev/null
    else
        return 1
    fi
}

http_download() {
    url="$1"
    out="$2"
    if command -v curl >/dev/null 2>&1; then
        curl -fL -H "User-Agent: xz3-opt" -o "$out" "$url"
    elif [ -x /data/adb/ap/bin/busybox ]; then
        /data/adb/ap/bin/busybox wget -O "$out" "$url"
    elif command -v wget >/dev/null 2>&1; then
        wget -O "$out" "$url"
    else
        log "ERROR: neither curl nor wget is available"
        return 1
    fi
}

cmd_info() {
    detect_framework
    neo_inst=0; neo_ver=""
    if [ -d "$MOD_ZYGISK" ]; then
        neo_inst=1
        neo_ver=$(read_prop "$MOD_ZYGISK/module.prop" version)
    elif [ -d "$UPD_ZYGISK" ]; then
        neo_inst=1
        neo_ver="$(read_prop "$UPD_ZYGISK/module.prop" version) (pending)"
    fi

    fw_inst=0; fw_ver=""; fw_zygisk_ok=0; mgr_inst=0
    if [ -n "$FW_KIND" ]; then
        if [ -d "$FW_MOD" ]; then
            fw_inst=1
            fw_ver=$(read_prop "$FW_MOD/module.prop" version)
            [ -d "$FW_MOD/zygisk" ] && fw_zygisk_ok=1
        elif [ -d "$FW_UPD" ]; then
            fw_inst=1
            fw_ver="$(read_prop "$FW_UPD/module.prop" version) (pending)"
            [ -d "$FW_UPD/zygisk" ] && fw_zygisk_ok=1
        fi
    fi

    running=0
    if ps -A -o NAME 2>/dev/null | grep -qE "zygisk-ptrace|zygiskd" && \
       ps -A -o NAME 2>/dev/null | grep -qE "^(lspd|vectord)$"; then
        running=1
    fi

    if [ "$FW_KIND" = "lsposed" ]; then
        pm path org.lsposed.manager >/dev/null 2>&1 && mgr_inst=1
    elif [ "$FW_KIND" = "vector" ]; then
        pm path org.matrix.vector.manager >/dev/null 2>&1 && mgr_inst=1
    fi

    echo "neozygisk_installed=$neo_inst"
    echo "neozygisk_version=$neo_ver"
    echo "framework=${FW_KIND:-none}"
    echo "framework_installed=$fw_inst"
    echo "framework_version=$fw_ver"
    echo "framework_zygisk_ok=$fw_zygisk_ok"
    echo "daemons_running=$running"
    echo "manager_installed=$mgr_inst"
}

cmd_list_zips() {
    for dir in /sdcard/Download /data/local/tmp; do
        [ -d "$dir" ] || continue
        for f in "$dir"/*.zip; do
            [ -f "$f" ] || continue
            base=$(basename "$f")
            case "$base" in
                *[Zz]ygisk*|*[Ll][Ss][Pp]osed*|*[Vv]ector*|*[Rr]e[Zz]ygisk*)
                    echo "$f"
                    ;;
            esac
        done
    done
}

cmd_install_zip() {
    require_root
    zip="$1"
    if [ -z "$zip" ] || [ ! -f "$zip" ]; then
        log "ERROR: zip file not found: $zip"
        exit 1
    fi
    if [ ! -x /data/adb/apd ]; then
        log "ERROR: /data/adb/apd not found (APatch required)"
        exit 1
    fi
    log "installing module zip: $zip"
    /data/adb/apd module install "$zip" || exit 1
    promote_if_pending "zygisksu" "$UPD_ZYGISK" "$MOD_ZYGISK"
    promote_if_pending "zygisk_lsposed" "$UPD_LSPOSED" "$MOD_LSPOSED"
    promote_if_pending "zygisk_vector" "$UPD_VECTOR" "$MOD_VECTOR"
    log "install complete."
}

cmd_fetch_install() {
    require_root
    target="$1"
    case "$target" in
        neozygisk)
            api="https://api.github.com/repos/JingMatrix/NeoZygisk/releases/latest"
            match='release\.zip$'
            out="/data/local/tmp/NeoZygisk-latest.zip"
            ;;
        lsposed)
            api="https://api.github.com/repos/JingMatrix/LSPosed/releases/latest"
            match='zygisk-release\.zip$'
            out="/data/local/tmp/LSPosed-latest.zip"
            ;;
        vector)
            api="https://api.github.com/repos/JingMatrix/Vector/releases/latest"
            match='Release\.zip$'
            out="/data/local/tmp/Vector-latest.zip"
            ;;
        *)
            log "ERROR: unknown target '$target' (expected: neozygisk | lsposed | vector)"
            exit 1
            ;;
    esac

    log "fetching latest release metadata for $target..."
    json=$(http_get_text "$api")
    if [ -z "$json" ]; then
        log "ERROR: failed to query GitHub API ($api)"
        exit 1
    fi
    url=$(printf '%s\n' "$json" | grep -oE '"browser_download_url":[[:space:]]*"[^"]+"' | sed -E 's/.*"([^"]+)"$/\1/' | grep -iE "$match" | head -n 1)
    if [ -z "$url" ]; then
        # Fallback: first .zip asset
        url=$(printf '%s\n' "$json" | grep -oE '"browser_download_url":[[:space:]]*"[^"]+\.zip"' | sed -E 's/.*"([^"]+)"$/\1/' | head -n 1)
    fi
    if [ -z "$url" ]; then
        log "ERROR: no matching zip asset found in latest release of $target"
        exit 1
    fi

    log "downloading: $url"
    rm -f "$out"
    if ! http_download "$url" "$out"; then
        rm -f "$out"
        log "ERROR: download failed"
        exit 1
    fi
    cmd_install_zip "$out"
    rm -f "$out"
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
    #    Pass --system-server-max-retry=0 so the daemon does NOT race with our single
    #    detached soft reboot below.
    log "starting $FW_KIND daemon ($FW_PROC)..."
    (
        cd "$FW_MOD" || exit 1
        setsid /system/bin/app_process \
            -Djava.class.path="$FW_MOD/daemon.apk" \
            /system/bin --nice-name="$FW_PROC" \
            "$FW_MAIN" \
            --system-server-max-retry=0 \
            </dev/null >"$FW_LOG" 2>&1 &
    )
    sleep 2

    # 3. Single soft reboot so zygote64 gets attached and daemon injects cleanly.
    #    MUST run via setsid detached from caller (e.g. APatch WebUI / window.ksu.exec),
    #    otherwise `stop` kills the caller process group before `start` can run!
    #    Avoid repeated back-to-back soft reboots on 4.9 kernels (kswapd0 LRU risk).
    log "scheduling detached single soft reboot (stop; sleep 2; start)..."
    setsid /system/bin/sh -c 'sleep 1; /system/bin/stop; sleep 2; /system/bin/start' </dev/null >/dev/null 2>&1 &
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
    info)            cmd_info ;;
    list-zips)       cmd_list_zips ;;
    install-zip)     cmd_install_zip "$2" ;;
    fetch-install)   cmd_fetch_install "$2" ;;
    install-manager) cmd_install_manager ;;
    *)
        echo "Usage: $0 {start|stop|status|info|list-zips|install-zip <zip>|fetch-install <neozygisk|lsposed|vector>|install-manager}"
        exit 1
        ;;
esac
