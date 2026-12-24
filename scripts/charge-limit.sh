#!/system/bin/sh
# Safe charging-limit daemon with hysteresis and automatic restore on exit.
# Usage: charge-limit.sh {start|stop|status|probe|daemon}

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
MODDIR="${MODDIR:-$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)}"
export MODDIR
. "$SCRIPT_DIR/common.sh"

BAT_CAP_NODE="/sys/class/power_supply/battery/capacity"
BAT_STAT_NODE="/sys/class/power_supply/battery/status"
PID_FILE="$STATE_DIR/charge-limit.pid"
BACKUP_FILE="$STATE_DIR/charge.bak"

CTRL_NODE=""
STOP_VAL=""
RESUME_VAL=""

detect_ctrl_node() {
    if [ -n "${CHARGE_CTRL_NODE:-}" ]; then
        if [ -e "$CHARGE_CTRL_NODE" ]; then
            CTRL_NODE="$CHARGE_CTRL_NODE"
            STOP_VAL="${CHARGE_STOP_VAL:-1}"
            RESUME_VAL="${CHARGE_RESUME_VAL:-0}"
            return 0
        fi
        log "[charge] configured CHARGE_CTRL_NODE not found: $CHARGE_CTRL_NODE"
        return 1
    fi

    for spec in \
        "/sys/class/power_supply/battery/input_suspend:1:0" \
        "/sys/class/power_supply/battery/charging_enabled:0:1" \
        "/sys/class/power_supply/battery/battery_charging_enabled:0:1" \
        "/sys/class/power_supply/bms/charge_disable:1:0"
    do
        node="${spec%%:*}"
        rest="${spec#*:}"
        sval="${rest%%:*}"
        rval="${rest#*:}"
        if [ -f "$node" ] && [ -w "$node" ]; then
            CTRL_NODE="$node"
            STOP_VAL="$sval"
            RESUME_VAL="$rval"
            return 0
        fi
    done

    return 1
}

save_backup() {
    [ -f "$BACKUP_FILE" ] && return 0
    [ -n "$CTRL_NODE" ] && [ -r "$CTRL_NODE" ] || return 0
    orig_val="$(cat "$CTRL_NODE" 2>/dev/null || echo "$RESUME_VAL")"
    {
        echo "ORIG_NODE=$CTRL_NODE"
        echo "ORIG_VAL=$orig_val"
        echo "ORIG_RESUME_VAL=$RESUME_VAL"
    } > "$BACKUP_FILE"
    log "[charge] backup saved: $CTRL_NODE=$orig_val"
}

restore_charging() {
    target_node="$CTRL_NODE"
    target_val="$RESUME_VAL"
    if [ -f "$BACKUP_FILE" ]; then
        # shellcheck source=/dev/null
        . "$BACKUP_FILE"
        [ -n "${ORIG_NODE:-}" ] && target_node="$ORIG_NODE"
        [ -n "${ORIG_VAL:-}" ] && target_val="$ORIG_VAL"
    fi
    if [ -n "$target_node" ] && [ -w "$target_node" ] && [ -n "$target_val" ]; then
        echo "$target_val" > "$target_node" 2>/dev/null || true
        log "[charge] restored $target_node -> $target_val"
    fi
}

is_running() {
    [ -f "$PID_FILE" ] || return 1
    pid="$(cat "$PID_FILE" 2>/dev/null || echo '')"
    is_uint "$pid" || return 1
    kill -0 "$pid" 2>/dev/null
}

cmd_probe() {
    log "[charge] Probing /sys/class/power_supply/* charging control candidates:"
    for f in \
        /sys/class/power_supply/*/input_suspend \
        /sys/class/power_supply/*/charging_enabled \
        /sys/class/power_supply/*/battery_charging_enabled \
        /sys/class/power_supply/*/charge_disable \
        /sys/class/power_supply/*/charge_control_limit \
        /sys/class/power_supply/*/smart_charging_activation \
        /sys/class/power_supply/*/smart_charging_interruption \
        /sys/class/power_supply/*/constant_charge_current_max
    do
        if [ -e "$f" ]; then
            val="$(cat "$f" 2>/dev/null || echo '<unreadable>')"
            wr="ro"
            [ -w "$f" ] && wr="rw"
            log "[charge]   [$wr] $f = $val"
        fi
    done
    if detect_ctrl_node; then
        log "[charge] Selected node: $CTRL_NODE (stop=$STOP_VAL, resume=$RESUME_VAL)"
    else
        log "[charge] No auto-detected writable control node found. Set CHARGE_CTRL_NODE in config.conf after checking above."
    fi
}

cmd_daemon() {
    limit="${CHARGE_LIMIT_PCT:-80}"
    resume="${CHARGE_RESUME_PCT:-75}"
    poll="${CHARGE_POLL_SEC:-30}"

    if ! is_uint "$limit" || ! is_uint "$resume" || ! is_uint "$poll"; then
        log "[charge] invalid numeric config (limit=$limit resume=$resume poll=$poll)"
        return 1
    fi
    if [ "$limit" -lt 50 ] || [ "$limit" -gt 100 ]; then
        log "[charge] refusing CHARGE_LIMIT_PCT=$limit (allowed: 50..100)"
        return 1
    fi
    if [ "$resume" -ge "$limit" ]; then
        resume="$(expr "$limit" - 5)"
        log "[charge] adjusted CHARGE_RESUME_PCT -> $resume"
    fi
    if [ "$poll" -lt 5 ]; then
        poll=5
    fi

    if ! detect_ctrl_node; then
        log "[charge] no supported control node found; run 'charge-limit.sh probe'."
        return 1
    fi

    save_backup
    echo "$$" > "$PID_FILE"
    echo -1000 > "/proc/$$/oom_score_adj" 2>/dev/null || true
    trap 'restore_charging; rm -f "$PID_FILE"; exit 0' INT TERM EXIT

    paused=0
    log "[charge] daemon started (pid=$$, node=$CTRL_NODE, limit=${limit}%, resume=${resume}%, poll=${poll}s)"

    while :; do
        cap="$(cat "$BAT_CAP_NODE" 2>/dev/null || echo '')"
        if is_uint "$cap"; then
            if [ "$cap" -ge "$limit" ] && [ "$paused" -eq 0 ]; then
                if echo "$STOP_VAL" > "$CTRL_NODE" 2>/dev/null; then
                    paused=1
                    log "[charge] battery ${cap}% >= ${limit}% -> charging paused"
                else
                    log "[charge] failed to write stop value ($STOP_VAL) to $CTRL_NODE"
                fi
            elif [ "$cap" -le "$resume" ] && [ "$paused" -eq 1 ]; then
                if echo "$RESUME_VAL" > "$CTRL_NODE" 2>/dev/null; then
                    paused=0
                    log "[charge] battery ${cap}% <= ${resume}% -> charging resumed"
                else
                    log "[charge] failed to write resume value ($RESUME_VAL) to $CTRL_NODE"
                fi
            fi
        fi
        sleep "$poll"
    done
}

cmd_start() {
    if is_running; then
        log "[charge] daemon already running (pid=$(cat "$PID_FILE"))."
        return 0
    fi
    if ! detect_ctrl_node; then
        log "[charge] no supported control node found; run 'charge-limit.sh probe'."
        return 1
    fi
    nohup sh "$SCRIPT_DIR/charge-limit.sh" daemon >/dev/null 2>&1 &
    sleep 1
    if is_running; then
        log "[charge] started (pid=$(cat "$PID_FILE"))."
        return 0
    fi
    log "[charge] failed to start daemon."
    return 1
}

cmd_stop() {
    if is_running; then
        pid="$(cat "$PID_FILE")"
        kill "$pid" 2>/dev/null || true
        sleep 1
        if kill -0 "$pid" 2>/dev/null; then
            kill -9 "$pid" 2>/dev/null || true
        fi
        log "[charge] stopped daemon (pid=$pid)."
    fi
    rm -f "$PID_FILE"
    detect_ctrl_node >/dev/null 2>&1 || true
    restore_charging
}

cmd_status() {
    cap="$(cat "$BAT_CAP_NODE" 2>/dev/null || echo '?')"
    stat="$(cat "$BAT_STAT_NODE" 2>/dev/null || echo '?')"
    if is_running; then
        run_state="running (pid=$(cat "$PID_FILE"))"
    else
        run_state="stopped"
    fi
    if detect_ctrl_node; then
        cur="$(cat "$CTRL_NODE" 2>/dev/null || echo '?')"
        log "[charge] status: $run_state, battery=${cap}% ($stat), $CTRL_NODE=$cur"
    else
        log "[charge] status: $run_state, battery=${cap}% ($stat), ctrl_node=not_detected"
    fi
}

case "${1:-status}" in
    start)  cmd_start ;;
    stop)   cmd_stop ;;
    status) cmd_status ;;
    probe)  cmd_probe ;;
    daemon) cmd_daemon ;;
    *)
        echo "Usage: $0 {start|stop|status|probe|daemon}" >&2
        exit 1
        ;;
esac
