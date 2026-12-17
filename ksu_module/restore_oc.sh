#!/system/bin/sh
# Restore stock GPU and/or CPU clocks for the current boot.
# This also restores the CPU LUT row 0 voltage written by the one-shot auto
# policy. It does not disable auto-apply on the next boot; edit config/config.prop.
#
# Usage: restore_oc.sh [gpu|cpu]
#   no argument  restore both
#   gpu          restore only the GPU
#   cpu          restore only the CPU

MODDIR=${0%/*}
M=/sys/module/overclock_mt6789/parameters
LOG="$MODDIR/load.log"
STATE="$MODDIR/applied_state"
[ -f "$MODDIR/common.sh" ] && . "$MODDIR/common.sh"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') [restore] $*" >> "$LOG" 2>/dev/null
}

if [ ! -d "$M" ]; then
    log "module parameters are missing; not loaded"
    exit 1
fi

mode="${1:-both}"
case "$mode" in
    ''|both) do_gpu=1; do_cpu=1 ;;
    gpu)     do_gpu=1; do_cpu=0 ;;
    cpu)     do_gpu=0; do_cpu=1 ;;
    *)
        log "unknown restore mode '$mode'"
        exit 1
        ;;
esac

prev_gpu="$(sed -n '1p' "$STATE" 2>/dev/null)"
prev_cpu="$(sed -n '2p' "$STATE" 2>/dev/null)"
[ -n "$prev_gpu" ] || prev_gpu=none
[ -n "$prev_cpu" ] || prev_cpu=none

if [ "$do_gpu" = "1" ]; then
    echo 0 > "$M/gpu_target_khz"
    echo 1 > "$M/gpu_oc_apply"
    log "GPU: $(cat "$M/gpu_oc_result" 2>/dev/null)"
    prev_gpu=none
fi

if [ "$do_cpu" = "1" ]; then
    # One-shot write with the stock override values: the module restores the
    # original frequency and voltage fields in LUT row 0, then the periodic
    # voltage writer is gated off again.
    echo 0 > "$M/cpu_volt_reassert"
    echo 0 > "$M/cpu_volt_write_enable"
    echo 1 > "$M/cpu_volt_follow"
    echo 0 > "$M/cpu_little_volt_raw"
    echo 0 > "$M/cpu_big_volt_raw"
    echo 0 > "$M/cpu_little_target_khz"
    echo 0 > "$M/cpu_big_target_khz"
    echo 1 > "$M/cpu_oc_apply"
    echo 1 > "$M/cpu_volt_write_enable"
    echo 1 > "$M/cpu_oc_apply"
    echo 0 > "$M/cpu_volt_write_enable"
    echo 1 > "$M/cpu_volt_reassert"
    log "CPU: $(cat "$M/cpu_oc_result" 2>/dev/null)"
    prev_cpu=none

    if [ -d "$M" ]; then
        echo 1 > "$M/cpu_stats_refresh" 2>/dev/null
        echo 2 > "$M/cpu_stats_refresh" 2>/dev/null
    fi
fi

# Keep the untouched domain's applied state, force the restored domains to
# re-apply on the next service call.
printf '%s\n%s\n%s\n' "$prev_gpu" "$prev_cpu" "$(oc_instance_key 2>/dev/null)" > "$STATE" 2>/dev/null

exit 0
