#!/system/bin/sh
# On-device self-test. Run as root and send the log back:
#
#   su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/selftest.sh"          # check
#   su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/selftest.sh apply"    # apply + test
#   su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/selftest.sh watch"    # record under load
#
# check  Read-only: files, config, module parameters, auto-voltage numbers,
#        guardian wake-up rate, a short CPU timing test. Changes nothing
#        (the drift test briefly lowers scaling_max_freq and puts it back).
# apply  Restores stock, times the CPU, applies the profile from
#        config/config.prop, then repeats the checks with the overclock on:
#        timing, guardian wake-ups, drift recovery, 25 s of all-core load with
#        a per-second clock/temperature timeline. Restores stock at the end
#        unless you add "keep".
# watch  Does not change clocks. Samples for 60 s (or the number you pass) so
#        you can start a game/benchmark yourself; add "load" to also run an
#        all-core busy loop.
#
# apply raises clocks. Test with AUTO_APPLY=0 so a hang is fixed by a reboot.
# The log is written next to the script and copied to /sdcard/oc_selftest.log.

case "$0" in */*) _here=${0%/*} ;; *) _here=. ;; esac
MODDIR="$(cd "$_here/.." 2>/dev/null && pwd)"
M=/sys/module/overclock_mt6789/parameters
mkdir -p "$MODDIR/state" 2>/dev/null
LOG="$MODDIR/state/selftest.log"
OUT=/sdcard/oc_selftest.log
CFG="$MODDIR/config/config.prop"
STATE="$MODDIR/state/applied_state"
MODE="${1:-check}"
KEEP=0
for a in "$@"; do [ "$a" = keep ] && KEEP=1; done

PASS=0; FAIL=0; WARN=0
: > "$LOG" 2>/dev/null || LOG=/data/local/tmp/oc_selftest.log
[ "$(id -u)" = 0 ] || { echo "run as root: su -c \"sh $0\""; exit 1; }
say()  { echo "$*"; echo "$*" >> "$LOG"; }
sec()  { say ""; say "=== $* ==="; }
pass() { PASS=$((PASS + 1)); say "[PASS] $*"; }
fail() { FAIL=$((FAIL + 1)); say "[FAIL] $*"; }
warn() { WARN=$((WARN + 1)); say "[WARN] $*"; }
info() { say "[INFO] $*"; }
flush() { sync 2>/dev/null; }
now_cs() {
    read -r u _ < /proc/uptime
    i="${u%.*}"; f="${u#*.}"; f="${f%${f#??}}"; f="${f#0}"; [ -n "$f" ] || f=0
    echo $((i * 100 + f))
}

rd() { [ -r "$1" ] && cat "$1" 2>/dev/null; }
rep_cpu() {
    _v="$(rd "$M/$1")"
    case "$_v" in ''|*[!0-9]*|4294967295) return 1 ;; esac
    echo "$_v"
}

fault_count() {
    c="$(dmesg 2>/dev/null | grep -ci 'mali.*\(fault\|0x4002\)\|gpu.*reset')"
    case "$c" in ''|*[!0-9]*) c=0 ;; esac
    echo "$c"
}

soc_temp() {
    for z in /sys/class/thermal/thermal_zone*; do
        t="$(rd "$z/type")"
        case "$t" in
            *ap*|*soc*|*cpu*|*mtktscpu*) echo "$(rd "$z/temp")"; return ;;
        esac
    done
    echo "$(rd /sys/class/thermal/thermal_zone0/temp)"
}

gpu_cur_freq() {
    for f in /sys/class/devfreq/*mali*/cur_freq /sys/class/devfreq/*gpu*/cur_freq; do
        [ -r "$f" ] && { cat "$f"; return; }
    done
    if [ -r /proc/gpufreqv2/gpufreq_status ]; then
        grep -m1 -i 'freq' /proc/gpufreqv2/gpufreq_status 2>/dev/null | tr -s ' ' | cut -c1-60
        return
    fi
    echo "n/a"
}

guard_pid() {
    for d in /proc/[0-9]*; do
        read -r c 2>/dev/null < "$d/comm" || continue
        [ "$c" = oc_mt6789_guard ] && { echo "${d#/proc/}"; return; }
    done
}

oc_active() {
    c="$(sed -n '2p' "$STATE" 2>/dev/null)"
    [ -n "$c" ] && [ "$c" != none ]
}

# ---------------------------------------------------------------- sections

header() {
    sec "Device"
    say "date:     $(date '+%Y-%m-%d %H:%M:%S')"
    say "mode:     $MODE keep=$KEEP"
    say "model:    $(getprop ro.product.model) / $(getprop ro.build.display.id)"
    say "oneui:    $(getprop ro.build.version.oneui)  android $(getprop ro.build.version.release)"
    say "kernel:   $(uname -r)"
    say "module:   $(sed -n 's/^version=//p' "$MODDIR/module.prop") (code $(sed -n 's/^versionCode=//p' "$MODDIR/module.prop"))"
    say "battery:  $(rd /sys/class/power_supply/battery/capacity)% $(rd /sys/class/power_supply/battery/status)"
}

check_files() {
    sec "Files and config"
    for f in config/config.prop config/device_profile.prop config/extra_crcs.map \
             scripts/oc_lib.sh scripts/apply_oc.sh scripts/restore_oc.sh \
             scripts/gpu_auto_volt.sh scripts/verify.sh scripts/selftest.sh \
             service.sh customize.sh uninstall.sh webroot/index.html system/bin/kopatch; do
        [ -e "$MODDIR/$f" ] && pass "present: $f" || fail "missing: $f"
    done
    [ -e "$MODDIR/config.sh" ] && fail "old config.sh still present" || pass "no old config.sh"
    for f in scripts/oc_lib scripts/apply_oc scripts/restore_oc scripts/gpu_auto_volt \
             scripts/verify scripts/selftest service customize uninstall; do
        sh -n "$MODDIR/$f.sh" 2>/dev/null && pass "syntax ok: $f.sh" || fail "syntax error: $f.sh"
    done
    say "-- config/config.prop (active keys)"
    grep -v '^[[:space:]]*#' "$CFG" 2>/dev/null | grep -v '^[[:space:]]*$' | while read -r l; do say "   $l"; done
    bad="$(grep -v '^[[:space:]]*#' "$CFG" | grep -v '^[[:space:]]*$' | grep -v '^[A-Z_0-9]*=-\{0,1\}[0-9]*$')"
    [ -z "$bad" ] && pass "config.prop is plain KEY=INTEGER" || { fail "non-integer config lines:"; say "$bad"; }
    for k in AUTO_APPLY GPU_TARGET_KHZ CPU_LITTLE_TARGET_KHZ CPU_BIG_TARGET_KHZ \
             GPU_VOLT_OFFSET_RAW GPU_FAULT_GUARD CPU_VOLT_OFFSET_RAW; do
        grep -q "^$k=" "$CFG" && pass "key present: $k" || fail "key missing: $k"
    done
    flush
}

check_module() {
    sec "Kernel module"
    if grep -q '^overclock_mt6789 ' /proc/modules 2>/dev/null; then
        pass "module loaded"
    else
        fail "module NOT loaded (rest of this section skipped)"
        say "-- load.log tail"; tail -n 25 "$MODDIR/state/load.log" 2>/dev/null | while read -r l; do say "   $l"; done
        return
    fi
    for p in gpu_opp_table gpu_signed_opp_table gpu_oc_result gpu_oc_apply \
             cpu_oc_result cpu_oc_apply cpu_lut_table cpu_volt_offset_raw \
             cpu_volt_follow cpu_volt_write_enable cpu_volt_reassert \
             cpu_little_target_khz cpu_big_target_khz; do
        [ -e "$M/$p" ] && pass "param: $p" || fail "param missing: $p"
    done
    say "gpu_oc_result:  $(rd $M/gpu_oc_result)"
    say "cpu_oc_result:  $(rd $M/cpu_oc_result)"
    say "cpu_volt_offset_raw=$(rd $M/cpu_volt_offset_raw) follow=$(rd $M/cpu_volt_follow) write_enable=$(rd $M/cpu_volt_write_enable) reassert=$(rd $M/cpu_volt_reassert)"
    say "applied_state: $(tr '\n' ' ' < "$STATE" 2>/dev/null)"
    say "-- gpu_opp_table (first 4)"; rd $M/gpu_opp_table | head -4 | while read -r l; do say "   $l"; done
    sg="$(rd $M/gpu_signed_opp_table)"
    if [ -n "$sg" ] && [ "$sg" != unavailable ]; then
        pass "gpu_signed_opp_table readable ($(echo "$sg" | wc -l) rows)"
    else
        warn "gpu_signed_opp_table: '$sg' (auto-voltage falls back to fixed anchors)"
    fi
    say "-- gpu_signed_opp_table (first 8)"; echo "$sg" | head -8 | while read -r l; do say "   $l"; done
    say "-- cpu_lut_table (first 12)"; rd $M/cpu_lut_table | head -12 | while read -r l; do say "   $l"; done
    say "-- cpufreq policies"
    for p in /sys/devices/system/cpu/cpufreq/policy*; do
        say "   $(basename $p) cur=$(rd $p/scaling_cur_freq) min=$(rd $p/scaling_min_freq) max=$(rd $p/scaling_max_freq) gov=$(rd $p/scaling_governor)"
    done
    flush
}

check_autovolt() {
    sec "GPU auto-voltage"
    if [ -f "$MODDIR/state/gpu_stock_anchor" ] || [ -f "$MODDIR/gpu_stock_anchor" ]; then
        for a in "$MODDIR/state/gpu_stock_anchor" "$MODDIR/gpu_stock_anchor"; do
            [ -f "$a" ] && { say "-- gpu_stock_anchor (${a#$MODDIR/}): $(cat "$a" 2>/dev/null)"; break; }
        done
    else
        say "-- gpu_stock_anchor: missing"
    fi
    table=""
    for t in "$MODDIR/state/gpu_stock_table" "$MODDIR/gpu_stock_table"; do
        [ -f "$t" ] && { table="$t"; break; }
    done
    if [ -n "$table" ]; then
        say "-- gpu_stock_table (${table#$MODDIR/}, freq stock_volt ...)"
        while read -r l; do say "   $l"; done < "$table"
        pass "stock snapshot exists"
    else
        warn "no gpu_stock_table (snapshot is taken on the first apply while the GPU is still stock)"
    fi
    prev=0; mono=1; shape=1
    for k in 1000000 1100000 1150000 1200000 1300000 1400000 1500000 1600000 1650000; do
        v="$(sh "$MODDIR/scripts/gpu_auto_volt.sh" "$k" explain 2>&1 | tr '\n' ' ')"
        say "   $k -> $v"
        v="$(sh "$MODDIR/scripts/gpu_auto_volt.sh" "$k" 2>/dev/null)"
        case "$v" in
            ''|*[!0-9]*) shape=0 ;;
            *)
                [ "$v" -ge 80000 ] && [ "$v" -le 100000 ] || shape=0
                [ $((v % 625)) -eq 0 ] || shape=0
                [ "$v" -ge "$prev" ] || mono=0
                prev="$v"
                ;;
        esac
    done
    [ "$shape" = 1 ] && pass "derived voltages in range and on the 625 raw step" || fail "derived GPU voltage out of range or off-step"
    [ "$mono" = 1 ] && pass "derived GPU voltage is monotonic" || fail "derived GPU voltage not monotonic"
    r="$(sh "$MODDIR/scripts/gpu_auto_volt.sh" 1700000 explain 2>&1 | tr '\n' ' ')"
    case "$r" in ERR:*) pass "1.7 GHz refused: $r" ;; *) fail "1.7 GHz should be refused: $r" ;; esac
    r="$(sh "$MODDIR/scripts/gpu_auto_volt.sh" 999999 explain 2>&1 | tr '\n' ' ')"
    case "$r" in ERR:*) pass "below 1.0 GHz refused: $r" ;; *) fail "below 1.0 GHz should be refused: $r" ;; esac
    say "reference on test unit (no trim): 1.0/1.1 GHz=80625 (806.25 mV), 1.2=85625, 1.3=90625, 1.4=95625, 1.5/1.6/1.65=100000 (1000.00 mV cap), 1.7=refused"
    flush
}

check_guardian() {
    sec "Guardian thread wake-ups"
    pid="$(guard_pid)"
    if [ -z "$pid" ]; then fail "oc_mt6789_guard thread not found"; return; fi
    pass "guardian thread pid $pid"
    a="$(sed -n 's/^voluntary_ctxt_switches:[[:space:]]*//p' /proc/$pid/status)"
    t0="$(now_cs)"; sleep 12
    b="$(sed -n 's/^voluntary_ctxt_switches:[[:space:]]*//p' /proc/$pid/status)"
    t1="$(now_cs)"
    case "$a$b" in ''|*[!0-9]*) warn "could not read context switches"; return ;; esac
    ms=$(( (t1 - t0) * 10 ))
    rate10=$(( (b - a) * 10000 / ms ))
    state=idle; oc_active && state=active
    say "state=$state wakeups=$((b - a)) in ${ms} ms -> $((rate10 / 10)).$((rate10 % 10))/s"
    if [ "$state" = idle ]; then
        say "expected about 0.5/s (2000 ms idle interval)"
        [ "$rate10" -le 12 ] && pass "idle wake-up rate low" || warn "idle rate higher than expected"
    else
        say "expected about 4/s (250 ms active interval)"
        if [ "$rate10" -ge 20 ] && [ "$rate10" -le 80 ]; then pass "active wake-up rate as expected"
        else warn "active rate outside 2-8/s"; fi
    fi
    flush
}

check_drift() {
    sec "Drift recovery (does the guardian re-pin policy max?)"
    lc="$(rep_cpu cpu_little_rep_cpu)" || { warn "module has no CPU policy mapping; drift test skipped"; return; }
    p=/sys/devices/system/cpu/cpufreq/policy$lc
    if ! oc_active; then info "CPU overclock not active, skipped"; return; fi
    orig="$(rd $p/scaling_max_freq)"
    case "$orig" in ''|*[!0-9]*) warn "cannot read scaling_max_freq"; return ;; esac
    echo 1500000 > $p/scaling_max_freq 2>/dev/null
    t0="$(now_cs)"; rec=-1; n=0
    while [ $n -lt 300 ]; do
        v="$(rd $p/scaling_max_freq)"
        if [ "$v" = "$orig" ]; then rec=$(( ($(now_cs) - t0) * 10 )); break; fi
        sleep 0.02; n=$((n + 1))
    done
    if [ "$rec" -ge 0 ]; then
        say "scaling_max_freq pushed to 1500000, guardian restored $orig after ~${rec} ms"
        [ "$rec" -le 700 ] && pass "recovered quickly (${rec} ms)" || warn "slow recovery (${rec} ms)"
    else
        warn "not restored within ~6 s (guardian did not re-pin); restoring by hand"
    fi
    echo "$orig" > $p/scaling_max_freq 2>/dev/null
    say "scaling_max_freq now $(rd $p/scaling_max_freq)"
    flush
}

bench_run() {
    best=999999; k=0
    while [ $k -lt 3 ]; do
        t0="$(now_cs)"
        taskset "$1" sh -c 'i=0; while [ $i -lt 300000 ]; do i=$((i+1)); done' 2>/dev/null
        d=$(( ($(now_cs) - t0) * 10 ))
        [ "$d" -lt "$best" ] && best="$d"
        k=$((k + 1))
    done
    echo "$best"
}

bench() {
    if ! command -v taskset >/dev/null 2>&1; then info "taskset missing, bench skipped"; return; fi
    lc="$(rep_cpu cpu_little_rep_cpu)" && bc="$(rep_cpu cpu_big_rep_cpu)" || { warn "module has no CPU policy mapping; bench skipped"; return; }
    sleep 2
    l="$(bench_run "$(printf '%x' $((1 << lc)))")"; b="$(bench_run "$(printf '%x' $((1 << bc)))")"
    say "bench[$1]: little(cpu${lc})=${l} ms  big(cpu${bc})=${b} ms   (lower is faster; best of 3)"
    echo "$l $b" > /data/local/tmp/.oc_bench_$1 2>/dev/null
}

bench_compare() {
    sec "Timing: stock vs overclock"
    s="$(cat /data/local/tmp/.oc_bench_stock 2>/dev/null)"; o="$(cat /data/local/tmp/.oc_bench_oc 2>/dev/null)"
    [ -n "$s" ] && [ -n "$o" ] || { info "need both stock and oc runs"; return; }
    sl="${s% *}"; sb="${s#* }"; ol="${o% *}"; ob="${o#* }"
    say "little: stock ${sl} ms -> oc ${ol} ms  (speed x$((sl * 100 / ol))/100)"
    say "big:    stock ${sb} ms -> oc ${ob} ms  (speed x$((sb * 100 / ob))/100)"
    say "ideal gain from clocks alone: little 2.1/2.0=x1.05, big 2.3/2.2=x1.05 (for the default profile)"
    rm -f /data/local/tmp/.oc_bench_stock /data/local/tmp/.oc_bench_oc
}

timeline() {
    tl="$(rep_cpu cpu_little_rep_cpu)" && tb="$(rep_cpu cpu_big_rep_cpu)" || { warn "module has no CPU policy mapping; timeline skipped"; return; }
    sec "Timeline ($1 s, load=$2)  t | cpu${tl} cur/max | cpu${tb} cur/max | gpu | soc temp | LUT row0"
    pids=""
    if [ "$2" = 1 ]; then
        n=0; while [ $n -lt 8 ]; do ( while :; do :; done ) & pids="$pids $!"; n=$((n + 1)); done
    fi
    t=0
    while [ $t -lt "$1" ]; do
        c0=/sys/devices/system/cpu/cpufreq/policy$tl; c6=/sys/devices/system/cpu/cpufreq/policy$tb
        lut="$(rd $M/cpu_lut_table | sed -n '1,3p' | tr '\n' '|' | cut -c1-70)"
        say "$t | $(rd $c0/scaling_cur_freq)/$(rd $c0/scaling_max_freq) | $(rd $c6/scaling_cur_freq)/$(rd $c6/scaling_max_freq) | $(gpu_cur_freq) | $(soc_temp) | $lut"
        sleep 1; t=$((t + 1))
    done
    for p in $pids; do kill $p 2>/dev/null; done
    wait 2>/dev/null
    say "if cpu cur drops to ~1900000 while max and LUT row0 stay at the OC value, the limit is outside this module (firmware)"
    flush
}

kernel_log() {
    sec "Kernel log (matching lines, last 60)"
    dmesg 2>/dev/null | grep -iE 'oc_mt6789|overclock_mt6789|mali|gpufreq|cpufreq|eem|mcupm|kprobe|panic|BUG:|WARN|fault|reset' | tail -n 60 | while read -r l; do say "$l"; done
    say "-- load.log (last 40)"
    tail -n 40 "$MODDIR/state/load.log" 2>/dev/null | while read -r l; do say "   $l"; done
    [ -r /sys/kernel/debug/kprobes/list ] && { say "-- kprobes"; head -20 /sys/kernel/debug/kprobes/list | while read -r l; do say "   $l"; done; }
    flush
}

summary() {
    sec "Summary"
    say "PASS=$PASS FAIL=$FAIL WARN=$WARN"
    cp "$LOG" "$OUT" 2>/dev/null && say "log copied to $OUT" || say "could not copy to $OUT; log is at $LOG"
    flush
}

# ---------------------------------------------------------------- modes

header
check_files
check_module
grep -q '^overclock_mt6789 ' /proc/modules 2>/dev/null || { summary; exit 1; }
check_autovolt
case "$MODE" in
    check)
        check_guardian
        check_drift
        bench "oc"
        kernel_log
        ;;
    apply)
        sec "Apply test"
        say "profile: $(grep -E '^(GPU_TARGET_KHZ|CPU_LITTLE_TARGET_KHZ|CPU_BIG_TARGET_KHZ)=' "$CFG" | tr '\n' ' ')"
        say "starting from stock"; sh "$MODDIR/scripts/restore_oc.sh" >/dev/null 2>&1; sleep 2
        say "gpu_oc_result after restore: $(rd $M/gpu_oc_result)"
        bench stock
        f0="$(fault_count)"
        say "applying GPU..."; flush
        sh "$MODDIR/scripts/apply_oc.sh" gpu >/dev/null 2>&1; sleep 2
        say "gpu_oc_result: $(rd $M/gpu_oc_result)"
        case "$(rd $M/gpu_oc_result)" in OK:*) pass "GPU apply OK" ;; *) fail "GPU apply: $(rd $M/gpu_oc_result)" ;; esac
        say "applying CPU..."; flush
        sh "$MODDIR/scripts/apply_oc.sh" cpu >/dev/null 2>&1; sleep 2
        say "cpu_oc_result: $(rd $M/cpu_oc_result)"
        case "$(rd $M/cpu_oc_result)" in OK:*) pass "CPU apply OK" ;; *) fail "CPU apply: $(rd $M/cpu_oc_result)" ;; esac
        f1="$(fault_count)"
        [ "$f1" -gt "$f0" ] && fail "new GPU fault lines after apply ($f0 -> $f1)" || pass "no new GPU fault lines ($f0 -> $f1)"
        say "applied_state: $(tr '\n' ' ' < "$STATE" 2>/dev/null)"
        sh "$MODDIR/scripts/verify.sh" 2>&1 | while read -r l; do say "   $l"; done
        flush
        bench oc
        check_guardian
        check_drift
        timeline 25 1
        bench_compare
        kernel_log
        if [ "$KEEP" = 1 ]; then info "keep: leaving the overclock applied"
        else sh "$MODDIR/scripts/restore_oc.sh" >/dev/null 2>&1; info "restored stock clocks"; fi
        ;;
    watch)
        secs="${2:-60}"; case "$secs" in ''|*[!0-9]*) secs=60 ;; esac
        ld=0; for a in "$@"; do [ "$a" = load ] && ld=1; done
        [ "$ld" = 0 ] && info "start your game/benchmark now"
        timeline "$secs" "$ld"
        kernel_log
        ;;
    *)
        say "usage: selftest.sh [check|apply [keep]|watch [seconds] [load]]"
        ;;
esac
summary
