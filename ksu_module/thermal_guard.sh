#!/system/bin/sh
# Configurable SoC temperature / battery guard for oc_mt6789.
# Started in the background by service.sh once the module is loaded.
# When the SoC gets too hot or the battery gets too low it restores stock
# clocks; after the hysteresis thresholds are crossed back it re-applies the
# profile that was active before the trip. All thresholds come from
# config/config.prop and are re-read every poll, so WebUI changes apply live.
#
# This guard does NOT override MediaTek EEM/MCUPM or Android's thermal HAL.

MODDIR=${0%/*}
M=/sys/module/overclock_mt6789/parameters
CONFIG="$MODDIR/config/config.prop"
LOG="$MODDIR/load.log"
STATEF="$MODDIR/guard_state"
RESTORE="$MODDIR/guard_prev"
PIDF="$MODDIR/guard.pid"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') [guard] $*" >> "$LOG" 2>/dev/null
}

once=0
[ "$1" = "--once" ] && once=1

echo $$ > "$PIDF" 2>/dev/null
trap 'rm -f "$PIDF" 2>/dev/null' 0 1 2 15

read_cfg() {
    _v="$(sed -n "s/^$1=//p" "$CONFIG" 2>/dev/null | head -n 1)"
    case "$_v" in
        ''|*[!0-9]*) echo "$2" ;;
        *) echo "$_v" ;;
    esac
}

soc_temp_c() {
    _max=-1000
    for _z in /sys/class/thermal/thermal_zone*; do
        [ -d "$_z" ] || continue
        _t="$(cat "$_z/type" 2>/dev/null)"
        case "$_t" in
            *cpu*|*CPU*|*soc*|*SOC*|*ap*|*AP*|*tscpu*) ;;
            *) continue ;;
        esac
        _v="$(cat "$_z/temp" 2>/dev/null)"
        case "$_v" in
            ''|*[!0-9-]*) continue ;;
        esac
        [ "$_v" -lt 0 ] && continue
        _c=$((_v / 1000))
        [ "$_c" -gt "$_max" ] && _max="$_c"
    done
    echo "$_max"
}

battery_pct() {
    _v="$(cat /sys/class/power_supply/battery/capacity 2>/dev/null)"
    case "$_v" in
        ''|*[!0-9]*) echo -1 ;;
        *) echo "$_v" ;;
    esac
}

throttled=0
[ -f "$STATEF" ] && grep -q '^throttled' "$STATEF" 2>/dev/null && throttled=1

while [ -d "$M" ]; do
    en="$(read_cfg PROTECT_ENABLE 1)"
    temp_lim="$(read_cfg PROTECT_SOC_TEMP_C 85)"
    temp_res="$(read_cfg PROTECT_SOC_RESUME_C 75)"
    bat_lim="$(read_cfg PROTECT_BATTERY_PCT 10)"
    bat_res="$(read_cfg PROTECT_BATTERY_RESUME_PCT 20)"
    poll="$(read_cfg PROTECT_POLL_SEC 5)"
    [ "$poll" -ge 1 ] 2>/dev/null || poll=5

    # Keep valid hysteresis even if config.prop is hand-edited badly: a resume
    # threshold at or past the trip point would re-apply immediately and flap.
    if [ "$temp_lim" -gt 0 ]; then
        if [ "$temp_res" -le 0 ] || [ "$temp_res" -ge "$temp_lim" ]; then
            temp_res=$((temp_lim - 10))
            [ "$temp_res" -lt 0 ] && temp_res=0
        fi
    fi
    if [ "$bat_lim" -gt 0 ]; then
        [ "$bat_res" -gt "$bat_lim" ] || bat_res=$((bat_lim + 5))
        [ "$bat_res" -gt 100 ] && bat_res=100
    fi

    t="$(soc_temp_c)"
    b="$(battery_pct)"

    hot=0
    low=0
    if [ "$en" = "1" ]; then
        [ "$temp_lim" -gt 0 ] && [ "$t" -ge 0 ] && [ "$t" -ge "$temp_lim" ] && hot=1
        [ "$bat_lim" -gt 0 ] && [ "$b" -ge 0 ] && [ "$b" -le "$bat_lim" ] && low=1
    fi

    if [ "$hot" = 1 ] || [ "$low" = 1 ]; then
        if [ "$throttled" != 1 ]; then
            prev_gpu="$(sed -n '1p' "$MODDIR/applied_state" 2>/dev/null)"
            prev_cpu="$(sed -n '2p' "$MODDIR/applied_state" 2>/dev/null)"
            printf '%s\n%s\n' "$prev_gpu" "$prev_cpu" > "$RESTORE" 2>/dev/null
            log "protection tripped: soc=${t}C (limit ${temp_lim}C) battery=${b}% (limit ${bat_lim}%); restoring stock"
            sh "$MODDIR/restore_oc.sh" >> "$LOG" 2>&1
            throttled=1
            echo "throttled soc=$t battery=$b" > "$STATEF" 2>/dev/null
        fi
    elif [ "$throttled" = 1 ]; then
        ok_temp=1
        if [ "$en" = "1" ] && [ "$temp_lim" -gt 0 ] && [ "$temp_res" -gt 0 ] && [ "$t" -ge 0 ] && [ "$t" -gt "$temp_res" ]; then
            ok_temp=0
        fi
        ok_bat=1
        if [ "$en" = "1" ] && [ "$bat_lim" -gt 0 ] && [ "$bat_res" -gt 0 ] && [ "$b" -ge 0 ] && [ "$b" -lt "$bat_res" ]; then
            ok_bat=0
        fi
        if [ "$en" != "1" ] || { [ "$ok_temp" = 1 ] && [ "$ok_bat" = 1 ]; }; then
            log "protection recovered: soc=${t}C battery=${b}%; re-applying profile"
            prev_gpu="$(sed -n '1p' "$RESTORE" 2>/dev/null)"
            prev_cpu="$(sed -n '2p' "$RESTORE" 2>/dev/null)"
            if [ -n "$prev_gpu" ] && [ "$prev_gpu" != none ]; then
                sh "$MODDIR/apply_oc.sh" gpu >> "$LOG" 2>&1
            fi
            if [ -n "$prev_cpu" ] && [ "$prev_cpu" != none ]; then
                sh "$MODDIR/apply_oc.sh" cpu >> "$LOG" 2>&1
            fi
            rm -f "$RESTORE" 2>/dev/null
            throttled=0
            echo "ok soc=$t battery=$b" > "$STATEF" 2>/dev/null
        fi
    fi

    [ "$once" = 1 ] && break
    sleep "$poll"
done

rm -f "$PIDF" 2>/dev/null
exit 0
