#!/system/bin/sh
# KernelSU loader for oc_mt6789.ko.
#

MODDIR=${0%/*}
KO="$MODDIR/oc_mt6789.ko"
CONFIG="$MODDIR/config/config.prop"
DEVICE_PROFILE="$MODDIR/config/device_profile.prop"
EXTRA_CRCS="$MODDIR/config/extra_crcs.map"
if [ ! -f "$MODDIR/scripts/oc_lib.sh" ]; then
    mkdir -p "$MODDIR/state" 2>/dev/null
    echo "$(date '+%Y-%m-%d %H:%M:%S') scripts/oc_lib.sh missing; not loading" >> "$MODDIR/state/load.log" 2>/dev/null
    exit 1
fi
. "$MODDIR/scripts/oc_lib.sh"
oc_state_init
KOPATCH="$OC_KOPATCH"
LOG="$OC_STATE_DIR/load.log"
COUNT="$OC_STATE_DIR/boot_attempts"
FLASHED_FILE="$OC_STATE_DIR/flashed_kernel"

log() {
    echo "$(date '+%Y-%m-%d %H:%M:%S') $*" >> "$LOG" 2>/dev/null
}
oc_say() { log "$*"; }

oc_load_profile "$DEVICE_PROFILE" || exit 0


PENDING="$OC_STATE_DIR/apply_pending"
ABI_ARGS="--critical $MODDIR/config/critical_syms.map"
[ "${ALLOW_ABI_DIFF:-0}" = "1" ] && ABI_ARGS="$ABI_ARGS --allow-abi-diff"
apply_profile() {
    if [ -f "$MODDIR/scripts/apply_oc.sh" ]; then
        if grep -q '^AUTO_APPLY=1' "$CONFIG" 2>/dev/null; then
            date '+%s' > "$PENDING" 2>/dev/null
            sync
            ( sleep 180; rm -f "$PENDING" ) >/dev/null 2>&1 &
        fi
        sh "$MODDIR/scripts/apply_oc.sh" >> "$LOG" 2>&1
        log "apply_oc.sh exit status $?"
    fi
}


[ -f "$MODDIR/disable" ] && { log "disabled flag present"; exit 0; }
if [ -f "$MODDIR/remove" ]; then
    log "remove flag present; restoring stock"
    oc_try_unload || log "kernel module still loaded; a reboot clears it"
    exit 0
fi

if [ ! -f "$KO" ]; then
    log "missing module file: $KO"
    exit 0
fi

if ! oc_check_target; then
    exit 0
fi

CURRENT_KERNEL="$(uname -r)"
if [ -f "$PENDING" ]; then
    log "previous boot did not stay up 180 s after its automatic apply; AUTO_APPLY set to 0"
    sed -i 's/^AUTO_APPLY=.*/AUTO_APPLY=0/' "$CONFIG" 2>/dev/null
    rm -f "$PENDING"
fi

if [ "$(cat /proc/sys/kernel/modules_disabled 2>/dev/null)" != "0" ]; then
    log "modules_disabled is not 0"
    exit 0
fi

if oc_is_loaded; then
    LOADED_BUILD="$(oc_loaded_build)"
    DISK_BUILD="$(oc_disk_build)"
    if [ "$DISK_BUILD" != "unknown" ] && [ "$LOADED_BUILD" != "$DISK_BUILD" ]; then
        log "loaded build '${LOADED_BUILD:-?}' differs from installed '$DISK_BUILD'; trying to unload"
        if oc_try_unload; then
            log "old build unloaded; loading the installed one"
            rm -f "$OC_STATE_DIR/applied_state" "$OC_STATE_DIR/reboot_required"
        else
            log "old build cannot be unloaded; reboot needed to run '$DISK_BUILD'"
            printf 'loaded=%s installed=%s\n' "${LOADED_BUILD:-?}" "$DISK_BUILD" > "$OC_STATE_DIR/reboot_required"
            apply_profile
            exit 0
        fi
    else
        rm -f "$OC_STATE_DIR/reboot_required"
        log "already loaded (build ${LOADED_BUILD:-?})"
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
        $ABI_ARGS \
        --vermagic "$CURRENT_KERNEL" \
        --output "$KO.tmp" \
        --strict \
        --prune-missing >> "$LOG" 2>&1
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

i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 90 ]; do
    sleep 2
    i=$((i + 1))
done
if [ "$(getprop sys.boot_completed)" != "1" ]; then
    log "boot not completed after 180s; skipping"
    exit 0
fi

i=0
while [ ! -e /proc/gpufreqv2/gpufreq_status ] && [ "$i" -lt 60 ]; do
    sleep 1
    i=$((i + 1))
done
[ -e /proc/gpufreqv2/gpufreq_status ] || log "warning: gpufreqv2 not present; loading anyway"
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

if [ "$rc" -eq 0 ] && oc_is_loaded; then
    log "loaded OK via $loader"
    rm -f "$OC_STATE_DIR/applied_state" "$OC_STATE_DIR/reboot_required"
    apply_profile
    sleep 10
    echo 0 > "$COUNT"
    sync
    log "stable for 10s; attempt counter cleared"
else
    log "$loader failed rc=$rc"
fi

exit 0
