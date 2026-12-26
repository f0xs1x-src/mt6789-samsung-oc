#!/system/bin/sh
# Apply the configured overclock to the already-loaded module.

case "$0" in */*) _here=${0%/*} ;; *) _here=. ;; esac
MODDIR="$(cd "$_here/.." 2>/dev/null && pwd)"
CONFIG="$MODDIR/config/config.prop"
[ -f "$MODDIR/scripts/oc_lib.sh" ] || { echo "ERR: scripts/oc_lib.sh missing, reinstall the module"; exit 1; }
. "$MODDIR/scripts/oc_lib.sh"
oc_state_init
LOG="$OC_STATE_DIR/load.log"
STATE="$OC_STATE_DIR/applied_state"
M="$OC_PARAMS"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') [apply] $*" >> "$LOG" 2>/dev/null
}

sleep_ms() {
    ms="$1"
    case "$ms" in ''|*[!0-9]*) ms=0 ;; esac
    [ "$ms" -le 0 ] && return 0
    if sleep "$((ms / 1000)).$(printf '%03d' $((ms % 1000)))" 2>/dev/null; then
        return 0
    fi
    sleep $(( (ms + 999) / 1000 ))
}

is_uint() {
    case "$1" in
        ''|*[!0-9]*) return 1 ;;
        *) return 0 ;;
    esac
}

gpu_fault_count() {
    c="$(dmesg 2>/dev/null | grep -ci 'mali.*\(fault\|0x4002\)\|gpu.*reset')"
    is_uint "$c" || c=0
    echo "$c"
}

round_down() {
    step="$1"
    value="$2"
    [ "$step" -gt 0 ] || { echo "$value"; return; }
    echo $(( value / step * step ))
}

if [ ! -d "$M" ]; then
    log "module parameters are missing; not loaded"
    exit 1
fi

[ -f "$CONFIG" ] && . "$CONFIG"
GPU_VOLT_AUTO=1
CPU_VOLT_AUTO=1
CPU_VOLT_WRITE_ENABLE=0
rc=0
fail() {
    rc=3
    echo "ERR: $*"
    log "ERR: $*"
}

oc_lock_acquire || { echo "ERR: another apply/restore is still running"; exit 3; }
trap 'oc_lock_release' EXIT
mode="${1:-}"
case "$mode" in
    ''|both)
        apply_gpu="${AUTO_GPU:-0}"
        apply_cpu="${AUTO_CPU:-0}"
        ;;
    gpu)
        apply_gpu=1
        apply_cpu=0
        ;;
    cpu)
        apply_gpu=0
        apply_cpu=1
        ;;
    *)
        log "unknown apply mode '$mode'"
        exit 1
        ;;
esac

if [ "${AUTO_APPLY:-0}" != "1" ] && [ -z "$mode" ]; then
    log "AUTO_APPLY=0; leaving clocks stock"
    exit 0
fi

prev_gpu="$(sed -n '1p' "$STATE" 2>/dev/null)"
prev_cpu="$(sed -n '2p' "$STATE" 2>/dev/null)"
cur_key="$(oc_instance_key 2>/dev/null)"
stored_key="$(sed -n '3p' "$STATE" 2>/dev/null)"
if [ -z "$cur_key" ] || [ "$stored_key" != "$cur_key" ]; then
    [ -n "$prev_gpu$prev_cpu" ] && log "applied_state is from another module instance; ignoring it"
    prev_gpu=none
    prev_cpu=none
fi
if [ "$prev_gpu" != none ] && [ "$(oc_status_field gpu_active)" != 1 ]; then
    log "GPU state says applied but the module reports it inactive; re-applying"
    prev_gpu=none
fi
if [ "$prev_cpu" != none ] && [ "$(oc_status_field cpu_active)" != 1 ]; then
    log "CPU state says applied but the module reports it inactive; re-applying"
    prev_cpu=none
fi

case "$mode" in
    gpu) prev_gpu=none ;;
    cpu) prev_cpu=none ;;
esac
gpu_state="${prev_gpu:-none}"
cpu_state="${prev_cpu:-none}"

# ---------------- GPU ----------------
if [ "$apply_gpu" = "1" ]; then
    if ! is_uint "${GPU_TARGET_KHZ:-}"; then
        fail "invalid GPU_TARGET_KHZ; skipping GPU"
    elif [ "${GPU_TARGET_KHZ:-0}" -gt 0 ]; then
        gpu_khz="${GPU_TARGET_KHZ}"
        gpu_step="${GPU_STEP_KHZ:-100000}"
        is_uint "$gpu_step" && [ "$gpu_step" -gt 0 ] || gpu_step=100000
        gpu_max="${GPU_MAX_KHZ:-1650000}"
        if [ "$gpu_khz" -gt "$gpu_max" ]; then
            log "GPU target $gpu_khz clamped to validated ceiling $gpu_max"
            gpu_khz="$gpu_max"
        fi

        volt=""
        if [ "${GPU_VOLT_AUTO:-1}" = "1" ]; then
            volt="$(sh "$MODDIR/scripts/gpu_auto_volt.sh" "$gpu_khz" 2>/dev/null)"
            case "$volt" in
                ''|*[!0-9]*)
                    log "GPU auto voltage unavailable for $gpu_khz ($volt); using fallback"
                    volt=""
                    ;;
            esac
        fi
        if [ -z "$volt" ]; then
            volt="${GPU_TARGET_VOLT:-0}"
            if is_uint "$volt" && [ "$gpu_khz" -ge 1000000 ]; then
                if [ "$gpu_khz" -ge 1100000 ]; then
                    over=$((gpu_khz - 1100000))
                    wc=$(( 90000 + (over / 100000) * 5000 + ((over % 100000) * 5000 + 99999) / 100000 ))
                else
                    under=$((1100000 - gpu_khz))
                    wc=$(( 90000 - (under / 100000) * 5000 - ((under % 100000) * 5000 + 99999) / 100000 ))
                fi
                wc=$(( (wc + 624) / 625 * 625 ))
                [ "$wc" -gt 100000 ] && wc=100000
                if [ "$volt" -lt "$wc" ]; then
                    log "GPU fallback voltage $volt too low for $gpu_khz kHz; using worst-case $wc"
                    volt="$wc"
                fi
            fi
        fi
        if ! is_uint "$volt" || [ "$volt" -lt 50000 ] || [ "$volt" -gt 100000 ]; then
            fail "invalid GPU voltage '$volt'; skipping GPU"
        else
            vsram="${GPU_TARGET_VSRAM:-0}"
            if ! is_uint "$vsram" || [ "$vsram" -eq 0 ]; then
                vsram="$volt"
            fi
            desired="$gpu_khz $volt"
            if [ "$prev_gpu" = "$desired" ]; then
                log "GPU already applied: $gpu_khz kHz @ $volt raw"
                gpu_state="$desired"
            else
                faults_before="$(gpu_fault_count)"
                line="$(grep -m1 '^\[ *0\]' "$M/gpu_opp_table" 2>/dev/null)"
                cur="$(echo "$line" | sed -n 's/^\[ *0\][^0-9]*\([0-9][0-9]*\) KHz.*/\1/p')"
                is_uint "$cur" || cur=0
                if [ "$cur" -gt 0 ] && [ "$gpu_khz" -gt "$cur" ]; then
                    next=$(( (cur / gpu_step + 1) * gpu_step ))
                    while [ "$next" -lt "$gpu_khz" ]; do
                        iv="$(sh "$MODDIR/scripts/gpu_auto_volt.sh" "$next" 2>/dev/null)"
                        case "$iv" in ''|*[!0-9]*) iv="$volt" ;; esac
                        echo "$next" > "$M/gpu_target_khz"
                        echo "$iv"   > "$M/gpu_target_volt"
                        echo "$iv"   > "$M/gpu_target_vsram"
                        echo 1       > "$M/gpu_oc_apply"
                        log "GPU ramp: $next kHz @ $iv raw"
                        sleep_ms "${GPU_STEP_DELAY_MS:-300}"
                        next=$((next + gpu_step))
                    done
                fi

                echo "$gpu_khz" > "$M/gpu_target_khz"
                echo "$volt"    > "$M/gpu_target_volt"
                echo "$vsram"   > "$M/gpu_target_vsram"
                echo 1          > "$M/gpu_oc_apply"
                res="$(cat "$M/gpu_oc_result" 2>/dev/null)"
                log "GPU: $gpu_khz kHz @ $volt raw (auto=$([ "${GPU_VOLT_AUTO:-1}" = 1 ] && echo 1 || echo 0), vsram=$vsram)"
                log "GPU result: $res"
                case "$res" in
                    OK:*) gpu_state="$desired" ;;
                    *)    gpu_state="none"; fail "GPU apply failed: $res" ;;
                esac
                if [ "$gpu_state" != "none" ] && [ "${GPU_FAULT_GUARD:-1}" = "1" ]; then
                    sleep_ms "${GPU_FAULT_GUARD_MS:-3000}"
                    faults_after="$(gpu_fault_count)"
                    if [ "$faults_after" -gt "$faults_before" ]; then
                        log "GPU fault guard: new Mali fault/reset lines ($faults_before -> $faults_after) at $gpu_khz kHz @ $volt raw; restoring stock"
                        echo 0 > "$M/gpu_target_khz"
                        echo 1 > "$M/gpu_oc_apply"
                        log "GPU restore result: $(cat "$M/gpu_oc_result" 2>/dev/null)"
                        gpu_state="none"
                        fail "GPU fault guard: Mali faults at $gpu_khz kHz @ $volt raw, stock restored"
                    fi
                fi
            fi
        fi
    else
        log "GPU_TARGET_KHZ=0; leaving GPU stock"
    fi
fi

# ---------------- CPU ----------------
if [ "$apply_cpu" = "1" ]; then
    if ! is_uint "${CPU_LITTLE_TARGET_KHZ:-}"; then
        fail "invalid CPU_LITTLE_TARGET_KHZ; skipping CPU"
    elif ! is_uint "${CPU_BIG_TARGET_KHZ:-}"; then
        fail "invalid CPU_BIG_TARGET_KHZ; skipping CPU"
    else
        cpu_step="${CPU_STEP_KHZ:-100000}"
        is_uint "$cpu_step" && [ "$cpu_step" -gt 0 ] || cpu_step=100000

        ll="${CPU_LITTLE_TARGET_KHZ}"
        if [ "$ll" -gt 0 ]; then
            rounded="$(round_down "$cpu_step" "$ll")"
            if [ "$rounded" != "$ll" ]; then
                log "CPU little target $ll rounded down to $rounded (${cpu_step} kHz steps)"
                ll="$rounded"
            fi
            ll_max="${CPU_LITTLE_MAX_KHZ:-2600000}"
            if [ "${CPU_VOLT_AUTO:-1}" != "1" ] && [ "${CPU_VOLT_WRITE_ENABLE:-0}" != "1" ] \
               && [ "$ll_max" -gt "${CPU_NOVOLT_LITTLE_MAX_KHZ:-2100000}" ]; then
                ll_max="${CPU_NOVOLT_LITTLE_MAX_KHZ:-2100000}"
            fi
            if [ "$ll" -gt "$ll_max" ]; then
                log "CPU little target $ll clamped to validated ceiling $ll_max"
                ll="$ll_max"
            fi
        fi

        bb="${CPU_BIG_TARGET_KHZ}"
        if [ "$bb" -gt 0 ]; then
            rounded="$(round_down "$cpu_step" "$bb")"
            if [ "$rounded" != "$bb" ]; then
                log "CPU big target $bb rounded down to $rounded (${cpu_step} kHz steps)"
                bb="$rounded"
            fi
            bb_max="${CPU_BIG_MAX_KHZ:-2500000}"
            if [ "${CPU_VOLT_AUTO:-1}" != "1" ] && [ "${CPU_VOLT_WRITE_ENABLE:-0}" != "1" ] \
               && [ "$bb_max" -gt "${CPU_NOVOLT_BIG_MAX_KHZ:-2300000}" ]; then
                bb_max="${CPU_NOVOLT_BIG_MAX_KHZ:-2300000}"
            fi
            if [ "$bb" -gt "$bb_max" ]; then
                log "CPU big target $bb clamped to validated ceiling $bb_max"
                bb="$bb_max"
            fi
        fi

        eff_mode=1
        desired="$ll $bb $eff_mode"
        if [ "$prev_cpu" = "$desired" ]; then
            log "CPU already applied: little=$ll big=$bb voltage_mode=$eff_mode"
            cpu_state="$desired"
        else
            echo 0 > "$M/cpu_volt_reassert"
            echo 0 > "$M/cpu_volt_write_enable"
            echo 1 > "$M/cpu_volt_follow"
            case "${CPU_VOLT_OFFSET_RAW:-0}" in
                ''|-|*[!0-9-]*|*?-*) echo 0 > "$M/cpu_volt_offset_raw" 2>/dev/null ;;
                *) echo "${CPU_VOLT_OFFSET_RAW:-0}" > "$M/cpu_volt_offset_raw" 2>/dev/null ;;
            esac

            rep_l="$(cat "$M/cpu_little_rep_cpu" 2>/dev/null)"
            rep_b="$(cat "$M/cpu_big_rep_cpu" 2>/dev/null)"
            is_uint "$rep_l" && [ "$rep_l" -lt 64 ] || rep_l=0
            is_uint "$rep_b" && [ "$rep_b" -lt 64 ] || rep_b=6
            cur_l="$(cat /sys/devices/system/cpu/cpu$rep_l/cpufreq/cpuinfo_max_freq 2>/dev/null)"
            cur_b="$(cat /sys/devices/system/cpu/cpu$rep_b/cpufreq/cpuinfo_max_freq 2>/dev/null)"
            if ! is_uint "$cur_l" || ! is_uint "$cur_b"; then
                fail "CPU: cannot read cpuinfo_max_freq for cpu$rep_l/cpu$rep_b; refusing to guess a starting clock"
                printf '%s\n%s\n%s\n' "${gpu_state:-none}" "none" "$(oc_instance_key 2>/dev/null)" > "$STATE" 2>/dev/null
                exit 3
            fi
            l="$(round_down "$cpu_step" "$cur_l")"
            b="$(round_down "$cpu_step" "$cur_b")"
            ll_target="$ll"
            bb_target="$bb"
            [ "$ll_target" -eq 0 ] && ll_target="$l"
            [ "$bb_target" -eq 0 ] && bb_target="$b"

            echo 0                                > "$M/cpu_little_volt_raw"
            echo "${CPU_BIG_STOCK_VOLT_RAW:-0}" > "$M/cpu_big_volt_raw"
            echo 1 > "$M/cpu_volt_pin_nonlittle" 2>/dev/null
            echo "${CPU_GUARD_FORCE_MAX:-0}" > "$M/cpu_guard_force_max" 2>/dev/null
            echo "${CPU_GUARD_STALE_TOP:-1}" > "$M/cpu_guard_stale_top" 2>/dev/null
            echo "${CPU_OPP_INSERT:-0}" > "$M/cpu_opp_insert" 2>/dev/null

            guard=0
            while { [ "$l" -ne "$ll_target" ] || [ "$b" -ne "$bb_target" ]; } && [ "$guard" -lt 30 ]; do
                if [ "$l" -lt "$ll_target" ]; then
                    l=$((l + cpu_step)); [ "$l" -gt "$ll_target" ] && l="$ll_target"
                elif [ "$l" -gt "$ll_target" ]; then
                    l=$((l - cpu_step)); [ "$l" -lt "$ll_target" ] && l="$ll_target"
                fi
                if [ "$b" -lt "$bb_target" ]; then
                    b=$((b + cpu_step)); [ "$b" -gt "$bb_target" ] && b="$bb_target"
                elif [ "$b" -gt "$bb_target" ]; then
                    b=$((b - cpu_step)); [ "$b" -lt "$bb_target" ] && b="$bb_target"
                fi
                echo "$l" > "$M/cpu_little_target_khz"
                echo "$b" > "$M/cpu_big_target_khz"
                if [ "$eff_mode" = "1" ]; then
                    echo 1 > "$M/cpu_volt_write_enable"
                fi
                echo 1 > "$M/cpu_oc_apply"
                if [ "$eff_mode" = "1" ]; then
                    echo 0 > "$M/cpu_volt_write_enable"
                fi
                log "CPU ramp: little=$l big=$b voltage=$([ "$eff_mode" = "1" ] && echo written || echo untouched)"
                sleep_ms "${CPU_STEP_DELAY_MS:-400}"
                guard=$((guard + 1))
            done
            if [ "$guard" -eq 0 ]; then
                echo "$ll_target" > "$M/cpu_little_target_khz"
                echo "$bb_target" > "$M/cpu_big_target_khz"
                echo 1     > "$M/cpu_volt_write_enable"
                echo 1     > "$M/cpu_oc_apply"
                echo 0     > "$M/cpu_volt_write_enable"
                log "CPU: one-shot derived voltage at unchanged clocks"
            fi
            echo 0 > "$M/cpu_volt_write_enable"
            echo 0 > "$M/cpu_volt_reassert"
            log "CPU: one-shot auto voltage (written per step, big pinned stock)"
            res="$(cat "$M/cpu_oc_result" 2>/dev/null)"
            log "CPU result: $res"
            case "$res" in
                OK:*) cpu_state="$desired" ;;
                *)    cpu_state="none"; fail "CPU apply failed: $res" ;;
            esac
            if [ "${CPU_STATS_REFRESH:-1}" = "1" ]; then
                echo 1 > "$M/cpu_stats_refresh"
                echo 2 > "$M/cpu_stats_refresh"
                log "CPU stats: $(cat "$M/cpu_stats_refresh" 2>/dev/null)"
            fi
        fi
    fi
fi

printf '%s\n%s\n%s\n' "${gpu_state:-none}" "${cpu_state:-none}" "$(oc_instance_key 2>/dev/null)" > "$STATE" 2>/dev/null
exit "$rc"
