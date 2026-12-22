#!/system/bin/sh
# Live RRO overlay switcher for Android 10 (no reboot required).
# Controls: Gesture/Navbar mode, Accent color, Icon shape, Icon pack, Dark mode, Animation scale.
# Usage: theme.sh {navbar|accent|shape|iconpack|dark|anim|reset|status} [value]

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
MODDIR="${MODDIR:-$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)}"
export MODDIR
. "$SCRIPT_DIR/common.sh"

NAV_PKGS="
com.android.internal.systemui.navbar.threebutton
com.android.internal.systemui.navbar.twobutton
com.android.internal.systemui.navbar.gestural
com.android.internal.systemui.navbar.gestural_narrow_back
com.android.internal.systemui.navbar.gestural_wide_back
com.android.internal.systemui.navbar.gestural_extra_wide_back
"

ACCENT_PKGS="
com.android.theme.color.black
com.android.theme.color.cinnamon
com.android.theme.color.green
com.android.theme.color.ocean
com.android.theme.color.orchid
com.android.theme.color.purple
com.android.theme.color.space
"

SHAPE_PKGS="
com.android.theme.icon.roundedrect
com.android.theme.icon.square
com.android.theme.icon.squircle
com.android.theme.icon.teardrop
"

ICONPACK_GROUPS="rounded filled circular"

disable_all() {
    for p in $1; do
        cmd overlay disable "$p" >/dev/null 2>&1 || true
    done
}

cmd_navbar() {
    mode="${1:-gestural}"
    case "$mode" in
        threebutton)   target="com.android.internal.systemui.navbar.threebutton" ;;
        twobutton)     target="com.android.internal.systemui.navbar.twobutton" ;;
        gestural)      target="com.android.internal.systemui.navbar.gestural" ;;
        narrow)        target="com.android.internal.systemui.navbar.gestural_narrow_back" ;;
        wide)          target="com.android.internal.systemui.navbar.gestural_wide_back" ;;
        extrawide)     target="com.android.internal.systemui.navbar.gestural_extra_wide_back" ;;
        *)
            log "[theme] unknown navbar mode: $mode"
            return 1
            ;;
    esac
    disable_all "$NAV_PKGS"
    if cmd overlay enable-exclusive "$target" >/dev/null 2>&1 || cmd overlay enable "$target" >/dev/null 2>&1; then
        log "[theme] navbar -> $mode ($target)"
        echo "$mode" > "$STATE_DIR/theme-navbar.txt"
        return 0
    fi
    log "[theme] failed to enable $target"
    return 1
}

cmd_accent() {
    val="${1:-default}"
    disable_all "$ACCENT_PKGS"
    if [ "$val" = "default" ]; then
        log "[theme] accent -> default"
        rm -f "$STATE_DIR/theme-accent.txt"
        return 0
    fi
    target="com.android.theme.color.$val"
    if cmd overlay enable "$target" >/dev/null 2>&1; then
        log "[theme] accent -> $val"
        echo "$val" > "$STATE_DIR/theme-accent.txt"
        return 0
    fi
    log "[theme] failed to enable accent: $target"
    return 1
}

cmd_shape() {
    val="${1:-default}"
    disable_all "$SHAPE_PKGS"
    if [ "$val" = "default" ]; then
        log "[theme] icon shape -> default"
        rm -f "$STATE_DIR/theme-shape.txt"
        return 0
    fi
    target="com.android.theme.icon.$val"
    if cmd overlay enable "$target" >/dev/null 2>&1; then
        log "[theme] icon shape -> $val"
        echo "$val" > "$STATE_DIR/theme-shape.txt"
        return 0
    fi
    log "[theme] failed to enable icon shape: $target"
    return 1
}

cmd_iconpack() {
    val="${1:-default}"
    for g in $ICONPACK_GROUPS; do
        for sub in android settings systemui; do
            cmd overlay disable "com.android.theme.icon_pack.${g}.${sub}" >/dev/null 2>&1 || true
        done
    done
    if [ "$val" = "default" ]; then
        log "[theme] icon pack -> default"
        rm -f "$STATE_DIR/theme-iconpack.txt"
        return 0
    fi
    ok=0
    for sub in android settings systemui; do
        if cmd overlay enable "com.android.theme.icon_pack.${val}.${sub}" >/dev/null 2>&1; then
            ok=$((ok + 1))
        fi
    done
    log "[theme] icon pack -> $val ($ok overlay(s) enabled)"
    echo "$val" > "$STATE_DIR/theme-iconpack.txt"
}

cmd_dark() {
    val="${1:-yes}"
    case "$val" in
        yes|no|auto)
            cmd uimode night "$val" >/dev/null 2>&1 || true
            log "[theme] night mode -> $val"
            ;;
        *)
            log "[theme] unknown dark mode value: $val"
            return 1
            ;;
    esac
}

cmd_anim() {
    val="${1:-0.5}"
    case "$val" in
        0|0.25|0.5|1.0|1)
            settings put global window_animation_scale "$val" >/dev/null 2>&1
            settings put global transition_animation_scale "$val" >/dev/null 2>&1
            settings put global animator_duration_scale "$val" >/dev/null 2>&1
            log "[theme] animation scale -> ${val}x"
            ;;
        *)
            log "[theme] invalid animation scale: $val"
            return 1
            ;;
    esac
}

cmd_reset() {
    cmd_navbar threebutton || true
    cmd_accent default || true
    cmd_shape default || true
    cmd_iconpack default || true
    cmd_anim 1.0 || true
    log "[theme] reset all RRO overlays and animation scale to default."
}

cmd_status() {
    nav="$(cat "$STATE_DIR/theme-navbar.txt" 2>/dev/null || echo 'default')"
    acc="$(cat "$STATE_DIR/theme-accent.txt" 2>/dev/null || echo 'default')"
    shp="$(cat "$STATE_DIR/theme-shape.txt" 2>/dev/null || echo 'default')"
    ipk="$(cat "$STATE_DIR/theme-iconpack.txt" 2>/dev/null || echo 'default')"
    log "[theme] navbar=$nav accent=$acc shape=$shp iconpack=$ipk"
}

case "${1:-status}" in
    navbar)   cmd_navbar "${2:-}" ;;
    accent)   cmd_accent "${2:-}" ;;
    shape)    cmd_shape "${2:-}" ;;
    iconpack) cmd_iconpack "${2:-}" ;;
    dark)     cmd_dark "${2:-}" ;;
    anim)     cmd_anim "${2:-}" ;;
    reset)    cmd_reset ;;
    status)   cmd_status ;;
    *)
        echo "Usage: $0 {navbar|accent|shape|iconpack|dark|anim|reset|status} [value]" >&2
        exit 1
        ;;
esac
