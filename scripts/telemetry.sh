#!/system/bin/sh
# Emits a compact key=value telemetry snapshot for the WebUI.

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
MODDIR="${MODDIR:-$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)}"
STATE_DIR="${STATE_DIR:-$MODDIR/state}"

mem_total_kb="$(awk '/^MemTotal:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
mem_avail_kb="$(awk '/^MemAvailable:/ {print $2}' /proc/meminfo 2>/dev/null || echo 0)"
mem_total_mb="$(expr "${mem_total_kb:-0}" / 1024 2>/dev/null || echo 0)"
mem_avail_mb="$(expr "${mem_avail_kb:-0}" / 1024 2>/dev/null || echo 0)"

zram_size_b="$(cat /sys/block/zram0/disksize 2>/dev/null || echo 0)"
zram_size_mb="$(expr "${zram_size_b:-0}" / 1048576 2>/dev/null || echo 0)"
zram_used_kb="$(awk '$1=="/dev/block/zram0" {print $4}' /proc/swaps 2>/dev/null || echo 0)"
zram_used_mb="$(expr "${zram_used_kb:-0}" / 1024 2>/dev/null || echo 0)"
zram_algo="$(tr ' ' '\n' < /sys/block/zram0/comp_algorithm 2>/dev/null | sed -n 's/^\[\(.*\)\]$/\1/p' | head -n 1)"

bat_pct="$(cat /sys/class/power_supply/battery/capacity 2>/dev/null || echo '?')"
bat_status="$(cat /sys/class/power_supply/battery/status 2>/dev/null || echo '?')"
bat_temp_raw="$(cat /sys/class/power_supply/battery/temp 2>/dev/null || echo '')"
bat_temp_c="?"
case "$bat_temp_raw" in
    ''|*[!0-9-]*) ;;
    *)
        t_int="$(expr "$bat_temp_raw" / 10 2>/dev/null || echo 0)"
        t_dec="$(expr "$bat_temp_raw" % 10 2>/dev/null || echo 0)"
        [ "$t_dec" -lt 0 ] && t_dec="$(expr 0 - "$t_dec")"
        bat_temp_c="${t_int}.${t_dec}"
        ;;
esac

cpu_temp_c="?"
for z in /sys/class/thermal/thermal_zone*; do
    [ -r "$z/type" ] && [ -r "$z/temp" ] || continue
    zt="$(cat "$z/type" 2>/dev/null)"
    case "$zt" in
        cpu*-gold-usr|cpu*-silver-usr)
            tv="$(cat "$z/temp" 2>/dev/null)"
            case "$tv" in
                ''|*[!0-9-]*) ;;
                *)
                    ci="$(expr "$tv" / 1000 2>/dev/null || echo 0)"
                    cd="$(expr \( "$tv" % 1000 \) / 100 2>/dev/null || echo 0)"
                    [ "$cd" -lt 0 ] && cd="$(expr 0 - "$cd")"
                    cpu_temp_c="${ci}.${cd}"
                    break
                    ;;
            esac
            ;;
    esac
done

p0_max="$(cat /sys/devices/system/cpu/cpufreq/policy0/scaling_max_freq 2>/dev/null || cat /sys/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq 2>/dev/null || echo 0)"
p4_max="$(cat /sys/devices/system/cpu/cpufreq/policy4/scaling_max_freq 2>/dev/null || cat /sys/devices/system/cpu/cpufreq/policy4/cpuinfo_max_freq 2>/dev/null || echo 0)"
p0_mhz="$(expr "${p0_max:-0}" / 1000 2>/dev/null || echo 0)"
p4_mhz="$(expr "${p4_max:-0}" / 1000 2>/dev/null || echo 0)"

disp_size="$(wm size 2>/dev/null | tail -n 1 | sed 's/.*: //' | tr -d '\r')"
disp_density="$(wm density 2>/dev/null | tail -n 1 | sed 's/.*: //' | tr -d '\r')"

charge_running="0"
if [ -f "$STATE_DIR/charge-limit.pid" ]; then
    cpid="$(cat "$STATE_DIR/charge-limit.pid" 2>/dev/null || echo '')"
    case "$cpid" in
        ''|*[!0-9]*) ;;
        *) kill -0 "$cpid" 2>/dev/null && charge_running="1" ;;
    esac
fi

debloat_count="0"
if [ -s "$STATE_DIR/debloat-disabled.txt" ]; then
    debloat_count="$(wc -l < "$STATE_DIR/debloat-disabled.txt" | tr -d ' ')"
fi

echo "mem_total_mb=$mem_total_mb"
echo "mem_avail_mb=$mem_avail_mb"
echo "zram_size_mb=$zram_size_mb"
echo "zram_used_mb=$zram_used_mb"
echo "zram_algo=${zram_algo:-?}"
echo "bat_pct=$bat_pct"
echo "bat_status=$bat_status"
echo "bat_temp_c=$bat_temp_c"
echo "cpu_temp_c=$cpu_temp_c"
echo "cpu0_max_mhz=$p0_mhz"
echo "cpu4_max_mhz=$p4_mhz"
echo "disp_size=${disp_size:-?}"
echo "disp_density=${disp_density:-?}"
echo "charge_running=$charge_running"
echo "debloat_count=$debloat_count"
