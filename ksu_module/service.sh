#!/system/bin/sh
# KernelSU loader for oc_mt6789.ko.
#

MODDIR=${0%/*}
KO="$MODDIR/oc_mt6789.ko"
KOPATCH="$MODDIR/bin/kopatch"
CONFIG="$MODDIR/config/config.prop"
LOG="$MODDIR/load.log"
COUNT="$MODDIR/boot_attempts"
FLASHED_FILE="$MODDIR/flashed_kernel"
DEVICE_PROFILE="$MODDIR/config/device_profile.prop"
EXTRA_CRCS="$MODDIR/config/extra_crcs.map"
[ -f "$MODDIR/common.sh" ] && . "$MODDIR/common.sh"

# Defaults; overridable by config/device_profile.prop
EXPECTED_MODEL="SM-A075*"
# Optional space-separated extra model globs (same MT6789/One UI 9 base).
EXPECTED_MODELS=""
EXPECTED_ONEUI_MAJOR="8.5"
REQUIRE_ONEUI=1

[ -f "$DEVICE_PROFILE" ] && . "$DEVICE_PROFILE"

mkdir -p "$MODDIR" 2>/dev/null

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG" 2>/dev/null
}

getprop_first() {
    for _p in "$@"; do
        _v="$(getprop "$_p" 2>/dev/null)"
        if [ -n "$_v" ]; then
            echo "$_v"
            return 0
        fi
    done
    return 1
}

check_target() {
    MODEL="$(getprop_first ro.product.model ro.vendor.product.model ro.product.system.model)"
    if [ -z "$MODEL" ]; then
        log "device model property is empty"
        return 1
    fi
    _model_ok=0
    for _pat in $EXPECTED_MODELS $EXPECTED_MODEL; do
        case "$MODEL" in
            $_pat) _model_ok=1; break ;;
        esac
    done
    if [ "$_model_ok" != "1" ]; then
        log "unsupported device model: $MODEL"
        return 1
    fi

    if [ "$REQUIRE_ONEUI" = "1" ]; then
        ONEUI="$(getprop_first \
            ro.build.version.oneui.release \
            ro.build.version.oneui \
            ro.system.build.version.oneui.release \
            ro.system.build.version.oneui)"
        if [ -z "$ONEUI" ]; then
            log "One UI version property not found"
            return 1
        fi
        case "$ONEUI" in
            "$EXPECTED_ONEUI_MAJOR"*) ;;
            *) log "unsupported One UI: $ONEUI (expected major $EXPECTED_ONEUI_MAJOR)"; return 1 ;;
        esac
    else
        log "One UI version check disabled by config"
    fi

    return 0
}

apply_profile() {
    if [ -f "$MODDIR/apply_oc.sh" ]; then
        sh "$MODDIR/apply_oc.sh" >> "$LOG" 2>&1
    fi
}

start_guard() {
    [ -f "$MODDIR/thermal_guard.sh" ] || return 0
    if command -v pgrep >/dev/null 2>&1; then
        pgrep -f "$MODDIR/thermal_guard.sh" >/dev/null 2>&1 && return 0
    else
        _pid="$(cat "$MODDIR/guard.pid" 2>/dev/null)"
        case "$_pid" in ''|*[!0-9]*) ;; *) kill -0 "$_pid" 2>/dev/null && return 0 ;; esac
    fi
    rm -f "$MODDIR/guard.pid" 2>/dev/null
    nohup sh "$MODDIR/thermal_guard.sh" >> "$LOG" 2>&1 < /dev/null &
}

# KernelSU/Magisk module flags.
[ -f "$MODDIR/disable" ] && { log "disabled flag present"; exit 0; }
if [ -f "$MODDIR/remove" ]; then
    # Being removed: hand the hardware back and try to drop the kernel module.
    # Files are deleted by uninstall.sh, not here, so undoing the removal in
    # the manager does not leave an empty module behind.
    log "remove flag present; restoring stock"
    oc_try_unload || log "kernel module still loaded; a reboot clears it"
    exit 0
fi

if [ ! -f "$KO" ]; then
    log "missing module file: $KO"
    exit 0
fi

if ! check_target; then
    exit 0
fi

CURRENT_KERNEL="$(uname -r)"

if [ "$(cat /proc/sys/kernel/modules_disabled 2>/dev/null)" != "0" ]; then
    log "modules_disabled is not 0"
    exit 0
fi

# Already loaded. /sys/module and the loaded code do not change until the
# phone reboots, so after an update (or a soft reboot) the module in memory can
# be an older build than the .ko on disk. Compare the two instead of assuming.
if oc_is_loaded; then
    LOADED_BUILD="$(oc_loaded_build)"
    DISK_BUILD="$(oc_disk_build)"
    if [ "$DISK_BUILD" != "unknown" ] && [ "$LOADED_BUILD" != "$DISK_BUILD" ]; then
        log "loaded build '${LOADED_BUILD:-?}' differs from installed '$DISK_BUILD'; trying to unload"
        if oc_try_unload; then
            log "old build unloaded; loading the installed one"
            rm -f "$MODDIR/applied_state" "$MODDIR/reboot_required"
        else
            log "old build cannot be unloaded; reboot needed to run '$DISK_BUILD'"
            printf 'loaded=%s installed=%s\n' "${LOADED_BUILD:-?}" "$DISK_BUILD" > "$MODDIR/reboot_required"
            start_guard
            apply_profile
            exit 0
        fi
    else
        rm -f "$MODDIR/reboot_required"
        log "already loaded (build ${LOADED_BUILD:-?})"
        start_guard
        apply_profile
        exit 0
    fi
fi

repatch_module() {
    if [ ! -x "$KOPATCH" ]; then
        log "kernel changed but $KOPATCH is missing or not executable"
        return 1
    fi

    rm -f "$KO.tmp"

    log "kernel changed; re-patching from current device modules"
    "$KOPATCH" patch "$KO" \
        --module-dir /vendor/lib/modules \
        --module-dir /vendor_dlkm/lib/modules \
        --extra-crcs "$EXTRA_CRCS" \
        --vermagic "$CURRENT_KERNEL" \
        --output "$KO.tmp" \
        --strict >> "$LOG" 2>&1
    rc=$?

    if [ "$rc" -eq 0 ] && [ -s "$KO.tmp" ]; then
        mv -f "$KO.tmp" "$KO"
        chmod 0644 "$KO" 2>/dev/null
        printf '%s\n' "$CURRENT_KERNEL" > "$FLASHED_FILE"
        log "re-patched OK for $CURRENT_KERNEL"
        return 0
    fi

    log "re-patch failed rc=$rc"
    rm -f "$KO.tmp"
    return 1
}

FLASHED_KERNEL="$(cat "$FLASHED_FILE" 2>/dev/null)"

if [ -z "$FLASHED_KERNEL" ] || [ "$FLASHED_KERNEL" != "$CURRENT_KERNEL" ]; then
    log "flashed_kernel='${FLASHED_KERNEL:-none}' current='$CURRENT_KERNEL'"

    if ! repatch_module; then
        log "cannot load: re-patch failed"
        exit 0
    fi
fi

# Wait for Android to finish booting.
i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 90 ]; do
    sleep 2
    i=$((i + 1))
done
if [ "$(getprop sys.boot_completed)" != "1" ]; then
    log "boot not completed after 180s; skipping"
    exit 0
fi

# Wait briefly for the MTK gpufreq interface.
i=0
while [ ! -e /proc/gpufreqv2/gpufreq_status ] && [ "$i" -lt 60 ]; do
    sleep 1
    i=$((i + 1))
done
[ -e /proc/gpufreqv2/gpufreq_status ] || log "warning: gpufreqv2 not present; loading anyway"

# Bootloop guard: persist the attempt BEFORE insmod.
attempts="$(cat "$COUNT" 2>/dev/null)"
case "$attempts" in
    ''|*[!0-9]*) attempts=0 ;;
esac
if [ "$attempts" -ge 2 ]; then
    log "skipping after $attempts prior attempts; remove $COUNT to retry"
    exit 0
fi
attempts=$((attempts + 1))
echo "$attempts" > "$COUNT"
sync

log "loading $KO (attempt $attempts; kernel $CURRENT_KERNEL)"
chmod 0644 "$KO" 2>/dev/null

insmod "$KO"
rc=$?
loader="insmod"

if [ "$rc" -ne 0 ] && [ -x /data/adb/ksu/bin/ksud ]; then
    log "insmod failed rc=$rc; trying ksud insmod"
    /data/adb/ksu/bin/ksud insmod "$KO"
    rc=$?
    loader="ksud insmod"
fi

if [ "$rc" -eq 0 ] && grep -q '^overclock_mt6789 ' /proc/modules 2>/dev/null; then
    log "loaded OK via $loader"
    # Fresh module = stock tables. Force the first apply of this boot even if
    # applied_state is left over from the previous boot.
    rm -f "$MODDIR/applied_state" "$MODDIR/reboot_required" \
          "$MODDIR/guard_state" "$MODDIR/guard_prev"
    start_guard
    apply_profile
    sleep 10
    echo 0 > "$COUNT"
    sync
    log "stable for 10s; attempt counter cleared"
else
    log "$loader failed rc=$rc"
fi

exit 0
