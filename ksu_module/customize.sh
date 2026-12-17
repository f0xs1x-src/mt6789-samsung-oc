#!/system/bin/sh
# KernelSU install-time script.
# Patches the bundled UNPATCHED oc_mt6789.ko exactly once, using CRC values
# harvested from the device it is being flashed on, and rewrites the module's
# vermagic to the running kernel.

DEVICE_PROFILE="$MODPATH/config/device_profile.prop"

# Defaults; overridable by config/device_profile.prop
EXPECTED_MODEL="SM-A075*"
# Optional space-separated extra model globs (same MT6789/One UI 9 base).
EXPECTED_MODELS=""
EXPECTED_ONEUI_MAJOR="8.5"
REQUIRE_ONEUI=1

[ -f "$DEVICE_PROFILE" ] && . "$DEVICE_PROFILE"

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
        ui_print "- Device model property is empty"
        return 1
    fi
    _model_ok=0
    for _pat in $EXPECTED_MODELS $EXPECTED_MODEL; do
        case "$MODEL" in
            $_pat) _model_ok=1; break ;;
        esac
    done
    if [ "$_model_ok" != "1" ]; then
        ui_print "- Unsupported device: $MODEL"
        return 1
    fi

    if [ "$REQUIRE_ONEUI" = "1" ]; then
        ONEUI="$(getprop_first \
            ro.build.version.oneui.release \
            ro.build.version.oneui \
            ro.system.build.version.oneui.release \
            ro.system.build.version.oneui)"
        if [ -z "$ONEUI" ]; then
            ui_print "- One UI version property not found"
            return 1
        fi
        case "$ONEUI" in
            "$EXPECTED_ONEUI_MAJOR"*) ;;
            *) ui_print "- Unsupported One UI: $ONEUI (expected major $EXPECTED_ONEUI_MAJOR)"; return 1 ;;
        esac
    else
        ui_print "- One UI version check disabled by config"
    fi

    return 0
}

ui_print "- OC MT6789 (Samsung G99) install-time CRC + vermagic patch"

if ! check_target; then
    abort "Unsupported device or One UI version"
fi

if [ ! -f "$MODPATH/common.sh" ]; then
    abort "Missing common.sh"
fi
. "$MODPATH/common.sh"

if [ ! -f "$MODPATH/oc_mt6789.ko" ]; then
    abort "Missing unpatched oc_mt6789.ko"
fi

if [ ! -f "$MODPATH/bin/kopatch" ]; then
    abort "Missing bin/kopatch"
fi

chmod 0755 "$MODPATH/bin/kopatch"

if [ ! -x "$MODPATH/bin/kopatch" ]; then
    abort "bin/kopatch could not be made executable"
fi

# Ensure every script is executable regardless of how the zip was built.
for _f in apply_oc.sh restore_oc.sh gpu_auto_volt.sh service.sh verify.sh selftest.sh uninstall.sh common.sh thermal_guard.sh; do
    [ -f "$MODPATH/$_f" ] && chmod 0755 "$MODPATH/$_f"
done
chmod 0644 "$MODPATH/config/config.prop" "$MODPATH/config/device_profile.prop" \
    "$MODPATH/config/extra_crcs.map" "$MODPATH/module.prop" 2>/dev/null
[ -f "$MODPATH/webroot/index.html" ] && chmod 0644 "$MODPATH/webroot/index.html"

ui_print "- Model: $(getprop ro.product.model)"
ui_print "- One UI: $(getprop_first ro.build.version.oneui.release ro.build.version.oneui)"
ui_print "- Kernel: $(uname -r)"
ui_print "- Harvesting CRCs from device modules"

"$MODPATH/bin/kopatch" patch "$MODPATH/oc_mt6789.ko" \
    --module-dir /vendor/lib/modules \
    --module-dir /vendor_dlkm/lib/modules \
    --extra-crcs "$MODPATH/config/extra_crcs.map" \
    --vermagic "$(uname -r)" \
    --output "$MODPATH/oc_mt6789.ko.patched" \
    --strict || abort "CRC/vermagic patch failed; module was not installed"

mv -f "$MODPATH/oc_mt6789.ko.patched" "$MODPATH/oc_mt6789.ko"
chmod 0644 "$MODPATH/oc_mt6789.ko"

printf '%s\n' "$(uname -r)" > "$MODPATH/flashed_kernel"

# ---------------------------------------------------------------------------
# Old build detection. Runs only after the new .ko patched successfully, so a
# failed install never leaves the previous module without its kernel module.
# ---------------------------------------------------------------------------
MODID="$(sed -n 's/^id=//p' "$MODPATH/module.prop" | head -n 1)"
MODROOT=/data/adb/modules
OLD="$MODROOT/$MODID"
NEW_BUILD="$(oc_disk_build "$MODPATH")"
ui_print "- Module build: $NEW_BUILD"

ko_build() {
    "$MODPATH/bin/kopatch" info "$1" version 2>/dev/null | head -n 1
}

# 1. Is a different build running in kernel memory right now?
#    /sys/module is not refreshed by installing a new file; only an unload or
#    a reboot replaces the code.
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
            printf 'loaded=%s installed=%s\n' "${LOADED_BUILD:-?}" "$NEW_BUILD" > "$MODPATH/reboot_required"
            ui_print "- It cannot be unloaded live: REBOOT to run the new build"
        fi
        MODDIR="$MODPATH"
    fi
fi

# 2. Old .ko files on disk. The new patched one is in $MODPATH; every other
#    copy of an older build is replaced (the module folder itself) or removed.
if [ -f "$OLD/oc_mt6789.ko" ]; then
    OLD_BUILD="$(ko_build "$OLD/oc_mt6789.ko")"
    if [ "$OLD_BUILD" = "$NEW_BUILD" ] && [ "$NEW_BUILD" != "unknown" ]; then
        ui_print "- Installed kernel module is the same build; refreshed"
    else
        ui_print "- Replacing installed kernel module build ${OLD_BUILD:-unknown} -> $NEW_BUILD"
    fi
fi
# Stale runtime state of the previous install must not survive into this one.
if [ -d "$OLD" ]; then
    for _f in applied_state boot_attempts flashed_kernel installed_build reboot_required guard_state guard_prev guard.pid; do
        rm -f "$OLD/$_f" 2>/dev/null
    done
fi

# Same module shipped under another id: two loaders fight over one kernel
# module. Remove their copy and disable them so only this one remains.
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

# Hand-pushed copies (Makefile 'install' target, manual adb push).
for _f in /data/local/tmp/overclock_mt6789.ko /data/local/tmp/oc_mt6789.ko; do
    [ -f "$_f" ] || continue
    ui_print "- Removing stray kernel module copy: $_f"
    rm -f "$_f" 2>/dev/null
done

printf '%s\n' "$NEW_BUILD" > "$MODPATH/installed_build"

# 3. Keep the user's tuning across an update. Only keys that still exist in
#    the new config are copied, and the safety limits always come from the new
#    version, never from the old file.
migrate_config() {
    _old="$OLD/config/config.prop"
    _new="$MODPATH/config/config.prop"
    [ -f "$_old" ] && [ -f "$_new" ] || return 0
    _n=0
    while IFS='=' read -r _k _v; do
        case "$_k" in
            ''|'#'*|*[!A-Z0-9_]*) continue ;;
            GPU_MAX_KHZ|CPU_LITTLE_MAX_KHZ|CPU_BIG_MAX_KHZ|CPU_VOLT_WRITE_ENABLE|\
            CPU_VOLT_ABS_MAX_RAW|CPU_VOLT_MAX_DELTA_RAW) continue ;;
        esac
        case "$_v" in ''|-|*[!0-9-]*|*?-*) continue ;; esac
        grep -q "^$_k=" "$_new" || continue
        sed -i "s/^$_k=.*/$_k=$_v/" "$_new" && _n=$((_n + 1))
    done < "$_old"
    ui_print "- Kept $_n setting(s) from the previous config"
}
migrate_config

ui_print " "
ui_print "- CRC patch complete"
ui_print "- Patched kernel: $(uname -r | cut -d'-' -f1)"
ui_print "- Re-patch on boot if kernel changes"
