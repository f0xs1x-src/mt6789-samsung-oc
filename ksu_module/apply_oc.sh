#!/system/bin/sh
# Apply the configured overclock to the already-loaded module.

MODDIR=${0%/*}
M=/sys/module/overclock_mt6789/parameters
CONFIG="$MODDIR/config/config.prop"
LOG="$MODDIR/load.log"
STATE="$MODDIR/applied_state"
[ -f "$MODDIR/common.sh" ] && . "$MODDIR/common.sh"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') [apply] $*" >> "$LOG" 2>/dev/null
}

# Sleep for a configurable number of milliseconds. Toybox sleep accepts a
# fractional argument; fall back to whole seconds if it does not.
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

# Count GPU fault lines in the kernel log (used to detect a bad voltage/clock
# right after an apply). Prints 0 if dmesg is unavailable.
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

# Push the runtime CPU OC limits and the live per-cluster voltage values from
# config.prop into the loaded module. These were compile-time constants in the
# original .ko; pushing them at every apply lets the WebUI change them live.
push_cpu_limits() {
    is_uint "${CPU_OC_MAX_PERCENT:-}" && echo "$CPU_OC_MAX_PERCENT" > "$M/cpu_oc_max_percent" 2>/dev/null
    is_uint "${CPU_OC_MAX_KHZ:-}" && echo "$CPU_OC_MAX_KHZ" > "$M/cpu_oc_max_khz" 2>/dev/null
    is_uint "${CPU_VOLT_HARD_MAX_RAW:-}" && echo "$CPU_VOLT_HARD_MAX_RAW" > "$M/cpu_volt_hard_max_raw" 2>/dev/null
    is_uint "${CPU_VOLT_ABS_MAX_RAW:-}" && echo "$CPU_VOLT_ABS_MAX_RAW" > "$M/cpu_volt_abs_max_raw" 2>/dev/null
    is_uint "${CPU_VOLT_MAX_DELTA_RAW:-}" && echo "$CPU_VOLT_MAX_DELTA_RAW" > "$M/cpu_volt_max_delta_raw" 2>/dev/null
    is_uint "${CPU_VOLT_LIVE_LITTLE_RAW:-}" && echo "$CPU_VOLT_LIVE_LITTLE_RAW" > "$M/cpu_volt_live_little_raw" 2>/dev/null
    is_uint "${CPU_VOLT_LIVE_BIG_RAW:-}" && echo "$CPU_VOLT_LIVE_BIG_RAW" > "$M/cpu_volt_live_big_raw" 2>/dev/null
    is_uint "${CPU_VOLT_LIVE_PRIME_RAW:-}" && echo "$CPU_VOLT_LIVE_PRIME_RAW" > "$M/cpu_volt_live_prime_raw" 2>/dev/null
}
push_cpu_limits

# Mode: no argument = boot path (honours AUTO_GPU/AUTO_CPU/AUTO_APPLY).
# "gpu" or "cpu" = manual WebUI apply for one domain, ignoring the boot
# toggles so a user can still apply live with Apply-on-boot turned off.
mode="${1:-}"
case "$mode" in
    ''|both)
        apply_gpu="${AUTO_GPU:-1}"
        apply_cpu="${AUTO_CPU:-1}"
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

if [ "${AUTO_APPLY:-1}" != "1" ] && [ -z "$mode" ]; then
    log "AUTO_APPLY=0; leaving clocks stock"
    exit 0
fi

prev_gpu="$(sed -n '1p' "$STATE" 2>/dev/null)"
prev_cpu="$(sed -n '2p' "$STATE" 2>/dev/null)"

# applied_state is only trusted when it was written for THIS loaded module
# instance (same boot, same load address) and the module itself still reports
# the overclock as active. A state file that outlived a reinstall, a soft
# reboot or an unload made the "already applied" shortcut skip the apply, so
# the clocks never changed until Restore was pressed.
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
# A manual Apply from the WebUI always writes the values, never skips.
case "$mode" in
    gpu) prev_gpu=none ;;
    cpu) prev_cpu=none ;;
esac
gpu_state="${prev_gpu:-none}"
cpu_state="${prev_cpu:-none}"

# ---------------- GPU ----------------
if [ "$apply_gpu" = "1" ]; then
    if ! is_uint "${GPU_TARGET_KHZ:-}"; then
        log "invalid GPU_TARGET_KHZ; skipping GPU"
    elif [ "${GPU_TARGET_KHZ:-0}" -gt 0 ]; then
        gpu_khz="${GPU_TARGET_KHZ}"
        gpu_step="${GPU_STEP_KHZ:-100000}"
        is_uint "$gpu_step" && [ "$gpu_step" -gt 0 ] || gpu_step=100000
        rounded="$(round_down "$gpu_step" "$gpu_khz")"
        if [ "$rounded" != "$gpu_khz" ]; then
            log "GPU target $gpu_khz rounded down to $rounded (${gpu_step} kHz steps)"
            gpu_khz="$rounded"
        fi

        gpu_max="${GPU_MAX_KHZ:-1600000}"
        if [ "$gpu_khz" -gt "$gpu_max" ]; then
            log "GPU target $gpu_khz clamped to validated ceiling $gpu_max"
            gpu_khz="$gpu_max"
        fi

        volt=""
        if [ "${GPU_VOLT_AUTO:-1}" = "1" ]; then
            volt="$(sh "$MODDIR/gpu_auto_volt.sh" "$gpu_khz" 2>/dev/null)"
            case "$volt" in
                ''|*[!0-9]*)
                    log "GPU auto voltage unavailable for $gpu_khz ($volt); using fallback"
                    volt=""
                    ;;
            esac
        fi
        if [ -z "$volt" ]; then
            volt="${GPU_TARGET_VOLT:-0}"
        fi
        if ! is_uint "$volt" || [ "$volt" -lt 50000 ] || [ "$volt" -gt 100000 ]; then
            log "invalid GPU voltage '$volt'; skipping GPU"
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
                        iv="$(sh "$MODDIR/gpu_auto_volt.sh" "$next" 2>/dev/null)"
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
                    *)    gpu_state="none" ;;
                esac

                # Fault guard: a clock/voltage this chip cannot hold shows up
                # as new Mali fault/reset lines within a moment. Fall back to
                # stock instead of leaving the GPU in a faulting state.
                if [ "$gpu_state" != "none" ] && [ "${GPU_FAULT_GUARD:-1}" = "1" ]; then
                    sleep_ms 1500
                    faults_after="$(gpu_fault_count)"
                    if [ "$faults_after" -gt "$faults_before" ]; then
                        log "GPU fault guard: new Mali fault/reset lines ($faults_before -> $faults_after) at $gpu_khz kHz @ $volt raw; restoring stock"
                        echo 0 > "$M/gpu_target_khz"
                        echo 1 > "$M/gpu_oc_apply"
                        log "GPU restore result: $(cat "$M/gpu_oc_result" 2>/dev/null)"
                        gpu_state="none"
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
        log "invalid CPU_LITTLE_TARGET_KHZ; skipping CPU"
    elif ! is_uint "${CPU_BIG_TARGET_KHZ:-}"; then
        log "invalid CPU_BIG_TARGET_KHZ; skipping CPU"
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
            if [ "$bb" -gt "$bb_max" ]; then
                log "CPU big target $bb clamped to validated ceiling $bb_max"
                bb="$bb_max"
            fi
        fi

        # The one-shot mode is only used when the persistent writer is off.
        if [ "${CPU_VOLT_AUTO:-1}" = "1" ] && [ "${CPU_VOLT_WRITE_ENABLE:-0}" != "1" ]; then
            eff_mode=1
        else
            eff_mode=0
        fi
        desired="$ll $bb $eff_mode"

        if [ "$prev_cpu" = "$desired" ]; then
            log "CPU already applied: little=$ll big=$bb voltage_mode=$eff_mode"
            cpu_state="$desired"
        else
            echo 0 > "$M/cpu_volt_reassert"
            echo 0 > "$M/cpu_volt_write_enable"
            echo 1 > "$M/cpu_volt_follow"
            # Per-chip trim on top of the LUT-derived voltage (default 0).
            case "${CPU_VOLT_OFFSET_RAW:-0}" in
                ''|-|*[!0-9-]*|*?-*) echo 0 > "$M/cpu_volt_offset_raw" 2>/dev/null ;;
                *) echo "${CPU_VOLT_OFFSET_RAW:-0}" > "$M/cpu_volt_offset_raw" 2>/dev/null ;;
            esac

            cur_l="$(cat /sys/devices/system/cpu/cpufreq/policy0/cpuinfo_max_freq 2>/dev/null)"
            cur_b="$(cat /sys/devices/system/cpu/cpufreq/policy6/cpuinfo_max_freq 2>/dev/null)"
            is_uint "$cur_l" || cur_l=2000000
            is_uint "$cur_b" || cur_b=2200000
            l="$(round_down "$cpu_step" "$cur_l")"
            b="$(round_down "$cpu_step" "$cur_b")"
            ll_target="$ll"
            bb_target="$bb"
            [ "$ll_target" -eq 0 ] && ll_target="$l"
            [ "$bb_target" -eq 0 ] && bb_target="$b"

            echo 0                                > "$M/cpu_little_volt_raw"
            echo "${CPU_BIG_STOCK_VOLT_RAW:-77500}" > "$M/cpu_big_volt_raw"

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

            if [ "$eff_mode" = "1" ]; then
                if [ "$guard" -eq 0 ]; then
                    echo "$ll_target" > "$M/cpu_little_target_khz"
                    echo "$bb_target" > "$M/cpu_big_target_khz"
                    echo 1     > "$M/cpu_volt_write_enable"
                    echo 1     > "$M/cpu_oc_apply"
                    echo 0     > "$M/cpu_volt_write_enable"
                    log "CPU: one-shot derived voltage at unchanged clocks"
                fi
                echo 1 > "$M/cpu_volt_reassert"
                log "CPU: one-shot auto voltage (written per step, big pinned stock)"
            else
                echo "${CPU_VOLT_FOLLOW:-1}"             > "$M/cpu_volt_follow"
                echo "${CPU_VOLT_MAX_DELTA_RAW:-20000}"  > "$M/cpu_volt_max_delta_raw"
                echo "${CPU_VOLT_ABS_MAX_RAW:-112000}"   > "$M/cpu_volt_abs_max_raw"
                echo "${CPU_VOLT_REASSERT:-1}"           > "$M/cpu_volt_reassert"
                echo "${CPU_VOLT_WRITE_ENABLE:-0}"       > "$M/cpu_volt_write_enable"
                echo "$ll"                               > "$M/cpu_little_target_khz"
                echo "$bb"                               > "$M/cpu_big_target_khz"
                echo 1                                   > "$M/cpu_oc_apply"
                log "CPU: configured voltage mode (write_enable=${CPU_VOLT_WRITE_ENABLE:-0})"
            fi

            res="$(cat "$M/cpu_oc_result" 2>/dev/null)"
            log "CPU result: $res"
            case "$res" in
                OK:*) cpu_state="$desired" ;;
                *)    cpu_state="none" ;;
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

exit 0
