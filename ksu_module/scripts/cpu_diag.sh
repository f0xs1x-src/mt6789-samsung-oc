#!/system/bin/sh
# Read-only CPU overclock diagnostics: what the module did, and what the kernel
# manager / governor actually see. Safe to run any time.
#   su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/cpu_diag.sh"
M=/sys/module/overclock_mt6789/parameters
C=/sys/devices/system/cpu/cpufreq

echo "== module (parameters)"
for k in cpu_oc_result cpu_little_target_khz cpu_big_target_khz cpu_opp_insert \
         cpu_guard_stale_top cpu_guard_force_max; do
    printf '%s=' "$k"; cat "$M/$k" 2>/dev/null || echo "(n/a)"
done

echo
echo "== QoS requests (a MAX request sitting on the old stock top pins the cluster)"
cat "$M/cpu_qos_dump" 2>/dev/null || echo "(cpu_qos_dump n/a: module not loaded or older build)"

for p in "$C"/policy*; do
    [ -d "$p" ] || continue
    echo
    echo "== $(basename "$p")"
    for f in cpuinfo_max_freq scaling_max_freq scaling_min_freq scaling_cur_freq \
             scaling_governor scaling_available_frequencies; do
        printf '%s: ' "$f"; cat "$p/$f" 2>/dev/null || echo "(n/a)"
    done
    echo "time_in_state (first rows):"
    head -n 4 "$p/stats/time_in_state" 2>/dev/null || echo "  (n/a)"
done

echo
echo "== kernel log"
dmesg 2>/dev/null | grep -i "oc_mt6789" | tail -n 30
