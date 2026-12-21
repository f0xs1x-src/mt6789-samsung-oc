#!/system/bin/sh
# KernelSU install-time script.
# Patches the bundled UNPATCHED oc_mt6789.ko exactly once, using CRC values
# harvested from the device it is being flashed on, and rewrites the module's
# vermagic to the running kernel.

DEVICE_PROFILE="$MODPATH/config/device_profile.prop"
MODDIR="$MODPATH"
if [ ! -f "$MODPATH/scripts/oc_lib.sh" ]; then
    abort "Missing scripts/oc_lib.sh"
fi
. "$MODPATH/scripts/oc_lib.sh"
oc_state_init

oc_say() { ui_print "- $*"; }
oc_load_profile "$DEVICE_PROFILE" || abort "Missing config/device_profile.prop"
ui_print "- OC MT6789 (Samsung G99, Kernel 6.12)"

if ! oc_check_target; then
    abort "Unsupported device or One UI version"
fi
if [ ! -f "$MODPATH/oc_mt6789.ko" ]; then
    abort "Missing unpatched oc_mt6789.ko"
fi
if [ ! -f "$OC_KOPATCH" ]; then
    abort "Missing system/bin/kopatch"
fi
if command -v set_perm >/dev/null 2>&1; then
    set_perm "$OC_KOPATCH" 0 0 0755 u:object_r:system_file:s0 2>/dev/null || chmod 0755 "$OC_KOPATCH"
else
    chmod 0755 "$OC_KOPATCH"
fi
if [ ! -x "$OC_KOPATCH" ]; then
    abort "kopatch could not be made executable"
fi

for _f in service.sh uninstall.sh scripts/oc_lib.sh scripts/apply_oc.sh scripts/restore_oc.sh \
          scripts/gpu_auto_volt.sh scripts/verify.sh scripts/selftest.sh; do
    [ -f "$MODPATH/$_f" ] && chmod 0755 "$MODPATH/$_f"
done

chmod 0644 "$MODPATH/config/config.prop" "$MODPATH/config/device_profile.prop" \
    "$MODPATH/config/extra_crcs.map" "$MODPATH/config/critical_syms.map" "$MODPATH/module.prop" 2>/dev/null
[ -f "$MODPATH/webroot/index.html" ] && chmod 0644 "$MODPATH/webroot/index.html"
ui_print "- Model: $(getprop ro.product.model)"
ui_print "- One UI: $(getprop_first ro.build.version.oneui.release ro.build.version.oneui)"
ui_print "- Kernel: $(uname -r)"
ui_print "- Harvesting CRCs from device modules"

ABI_ARGS="--critical $MODPATH/config/critical_syms.map"
[ "${ALLOW_ABI_DIFF:-0}" = "1" ] && ABI_ARGS="$ABI_ARGS --allow-abi-diff"
"$OC_KOPATCH" patch "$MODPATH/oc_mt6789.ko" \
    --module-dir /vendor/lib/modules \
    --module-dir /vendor_dlkm/lib/modules \
    --extra-crcs "$MODPATH/config/extra_crcs.map" \
    $ABI_ARGS \
    --vermagic "$(uname -r)" \
    --output "$MODPATH/oc_mt6789.ko.patched" \
    --strict \
    --prune-missing || abort "CRC/vermagic patch failed; module was not installed"

mv -f "$MODPATH/oc_mt6789.ko.patched" "$MODPATH/oc_mt6789.ko"
chmod 0644 "$MODPATH/oc_mt6789.ko"
printf '%s\n' "$(uname -r)" > "$OC_STATE_DIR/flashed_kernel"

MODID="$(sed -n 's/^id=//p' "$MODPATH/module.prop" | head -n 1)"
MODROOT=/data/adb/modules
OLD="$MODROOT/$MODID"
NEW_BUILD="$(oc_disk_build "$MODPATH")"
ui_print " "
ui_print "- Module build: $NEW_BUILD"

ko_build() {
    "$OC_KOPATCH" info "$1" version 2>/dev/null | head -n 1
}

if oc_is_loaded; then
    LOADED_BUILD="$(oc_loaded_build)"
    if [ "$NEW_BUILD" = "unknown" ]; then
        ui_print "- Kernel module is loaded (build ${LOADED_BUILD:-?}); no build id to compare"
    elif [ "$LOADED_BUILD" = "$NEW_BUILD" ]; then
        ui_print "- Loaded kernel module is already this build"
    else
        ui_print "- Old kernel module build in memory: ${LOADED_BUILD:-1.0.0 or older}"
        MODDIR="$OLD"
        if oc_try_unload; then
            ui_print "- Old kernel module unloaded; the new one loads on next boot"
        else
            printf 'loaded=%s installed=%s\n' "${LOADED_BUILD:-?}" "$NEW_BUILD" > "$OC_STATE_DIR/reboot_required"
            ui_print "- It cannot be unloaded live: REBOOT to run the new build"
        fi
        MODDIR="$MODPATH"
    fi
fi

if [ -f "$OLD/oc_mt6789.ko" ]; then
    OLD_BUILD="$(ko_build "$OLD/oc_mt6789.ko")"
    if [ "$OLD_BUILD" = "$NEW_BUILD" ] && [ "$NEW_BUILD" != "unknown" ]; then
        ui_print "- Installed kernel module is the same build; refreshed"
    else
        ui_print "- Replacing installed kernel module build ${OLD_BUILD:-unknown} -> $NEW_BUILD"
    fi
fi

if [ -d "$OLD" ]; then
    for _f in applied_state boot_attempts flashed_kernel installed_build reboot_required; do
        rm -f "$OLD/state/$_f" "$OLD/$_f" 2>/dev/null
    done
fi

for _d in "$MODROOT"/*/ /data/adb/modules_update/*/; do
    _d="${_d%/}"
    [ -d "$_d" ] || continue
    [ "$_d" = "$OLD" ] && continue
    [ "$_d" = "$MODPATH" ] && continue
    [ "$_d" = "/data/adb/modules_update/$MODID" ] && continue
    [ -f "$_d/oc_mt6789.ko" ] || continue
    ui_print "- Duplicate module folder found: ${_d##*/} (build $(ko_build "$_d/oc_mt6789.ko"))"
    rm -f "$_d/oc_mt6789.ko" 2>/dev/null
    touch "$_d/disable" 2>/dev/null
    ui_print "  removed its kernel module and disabled it"
done

for _f in /data/local/tmp/overclock_mt6789.ko /data/local/tmp/oc_mt6789.ko; do
    [ -f "$_f" ] || continue
    ui_print "- Removing stray kernel module copy: $_f"
    rm -f "$_f" 2>/dev/null
done

printf '%s\n' "$NEW_BUILD" > "$OC_STATE_DIR/installed_build"
migrate_config() {
    _old="$OLD/config/config.prop"
    _new="$MODPATH/config/config.prop"
    [ -f "$_old" ] && [ -f "$_new" ] || return 0
    _n=0
    _skip_rev=""
    grep -q '^CONFIG_REV=2$\|^CONFIG_REV=3$\|^CONFIG_REV=4$\|^CONFIG_REV=5$' "$_old" || _skip_rev="CPU_VOLT_AUTO CPU_BIG_STOCK_VOLT_RAW"
    if ! grep -q '^CONFIG_REV=3$\|^CONFIG_REV=4$\|^CONFIG_REV=5$' "$_old"; then
        _skip_rev="$_skip_rev AUTO_GPU AUTO_CPU CPU_VOLT_AUTO"
    fi
    if ! grep -q '^CONFIG_REV=4$\|^CONFIG_REV=5$' "$_old"; then
        _skip_rev="$_skip_rev GPU_VOLT_AUTO"
    fi
    if ! grep -q '^CONFIG_REV=5$' "$_old"; then
        _skip_rev="$_skip_rev GPU_TARGET_VOLT CPU_STATS_REFRESH CPU_VOLT_REASSERT"
    fi
    while IFS='=' read -r _k _v; do
        case "$_k" in
            ''|'#'*|*[!A-Z0-9_]*) continue ;;
            CONFIG_REV) continue ;;
            GPU_MAX_KHZ|CPU_LITTLE_MAX_KHZ|CPU_BIG_MAX_KHZ|CPU_VOLT_WRITE_ENABLE|\
            CPU_VOLT_ABS_MAX_RAW|CPU_VOLT_MAX_DELTA_RAW) continue ;;
        esac
        case "$_v" in ''|-|*[!0-9-]*|*?-*) continue ;; esac
        case " $_skip_rev " in *" $_k "*) continue ;; esac
        grep -q "^$_k=" "$_new" || continue
        sed -i "s/^$_k=.*/$_k=$_v/" "$_new" && _n=$((_n + 1))
    done < "$_old"
    ui_print "- Kept $_n setting(s) from the previous config"
}
migrate_config
ui_print "- CRC patch complete"
ui_print "- Patched kernel: $(uname -r | cut -d'-' -f1)"
ui_print "- Re-patch on boot if kernel changes"
