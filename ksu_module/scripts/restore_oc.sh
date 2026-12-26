#!/system/bin/sh
# Restore stock GPU and/or CPU clocks for the current boot.
# CPU: the frequency goes back to stock first. The LUT voltage field is only
# written back when CPU_RESTORE_VOLT=1 (default 0): leaving the raised voltage
# in place until the next reboot is harmless (more voltage than needed), while
# every extra write to that field is the risk this module is trying to avoid.
# It does not disable auto-apply on the next boot; edit config/config.prop.
#
# Exit status: 0 = restored, 3 = something failed (an "ERR:" line says what).
#
# Usage: restore_oc.sh [gpu|cpu]
#   no argument  restore both
#   gpu          restore only the GPU
#   cpu          restore only the CPU

case "$0" in */*) _here=${0%/*} ;; *) _here=. ;; esac
MODDIR="$(cd "$_here/.." 2>/dev/null && pwd)"
[ -f "$MODDIR/scripts/oc_lib.sh" ] || { echo "ERR: scripts/oc_lib.sh missing, reinstall the module"; exit 1; }
. "$MODDIR/scripts/oc_lib.sh"
oc_state_init
LOG="$OC_STATE_DIR/load.log"
STATE="$OC_STATE_DIR/applied_state"
M="$OC_PARAMS"
CONFIG="$MODDIR/config/config.prop"
cfgval() { sed -n "s/^$1=//p" "$CONFIG" 2>/dev/null | tail -n 1; }

rc=0
fail() { rc=3; echo "ERR: $*"; log "ERR: $*"; }

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') [restore] $*" >> "$LOG" 2>/dev/null
}

if [ ! -d "$M" ]; then
    log "module parameters are missing; not loaded"
    exit 1
fi

oc_lock_acquire || { echo "ERR: another apply/restore is still running"; exit 3; }
trap 'oc_lock_release' EXIT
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
    gres="$(cat "$M/gpu_oc_result" 2>/dev/null)"
    log "GPU: $gres"
    case "$gres" in OK:*) ;; *) fail "GPU restore failed: $gres" ;; esac
    prev_gpu=none
fi

if [ "$do_cpu" = "1" ]; then
    echo 0 > "$M/cpu_volt_reassert"
    echo 0 > "$M/cpu_volt_write_enable"
    echo 1 > "$M/cpu_volt_follow"
    echo 0 > "$M/cpu_little_volt_raw"
    echo 0 > "$M/cpu_big_volt_raw"
    echo 0 > "$M/cpu_little_target_khz"
    echo 0 > "$M/cpu_big_target_khz"
    echo 1 > "$M/cpu_oc_apply"
    cres="$(cat "$M/cpu_oc_result" 2>/dev/null)"
    case "$cres" in OK:*) ;; *) fail "CPU restore failed: $cres" ;; esac
    if [ "$(cfgval CPU_RESTORE_VOLT)" = "1" ]; then
        echo 1 > "$M/cpu_volt_write_enable"
        echo 1 > "$M/cpu_oc_apply"
        echo 0 > "$M/cpu_volt_write_enable"
        cres="$(cat "$M/cpu_oc_result" 2>/dev/null)"
        case "$cres" in OK:*) ;; *) fail "CPU voltage restore failed: $cres" ;; esac
    else
        log "CPU: LUT voltage left as last written until the next reboot (CPU_RESTORE_VOLT=0)"
    fi
    echo 0 > "$M/cpu_volt_reassert"
    log "CPU: $cres"
    prev_cpu=none

    sr="$(cfgval CPU_STATS_REFRESH)"
    if [ "${sr:-1}" = "1" ] && [ -d "$M" ]; then
        echo 1 > "$M/cpu_stats_refresh" 2>/dev/null
        echo 2 > "$M/cpu_stats_refresh" 2>/dev/null
    fi
fi

printf '%s\n%s\n%s\n' "$prev_gpu" "$prev_cpu" "$(oc_instance_key 2>/dev/null)" > "$STATE" 2>/dev/null
exit "$rc"
