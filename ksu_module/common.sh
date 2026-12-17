#!/system/bin/sh
# Shared helpers, sourced by customize.sh, service.sh, apply_oc.sh,
# restore_oc.sh and uninstall.sh. Not meant to be run on its own.

OC_MOD_NAME=overclock_mt6789
OC_SYS=/sys/module/$OC_MOD_NAME
OC_PARAMS=$OC_SYS/parameters

# 0 when the kernel module is in memory.
oc_is_loaded() {
    grep -q "^$OC_MOD_NAME " /proc/modules 2>/dev/null
}

# Build id of the module that is in memory (MODULE_VERSION). Empty when not
# loaded; old builds report a fixed "1.0.0".
oc_loaded_build() {
    cat "$OC_SYS/version" 2>/dev/null
}

# Build id shipped inside this module folder (written by the build).
oc_disk_build() {
    _d="${1:-$MODDIR}"
    _b="$(head -n 1 "$_d/build_id" 2>/dev/null)"
    echo "${_b:-unknown}"
}

# Identity of the *loaded instance*: boot id + module load address. It changes
# on every reboot and on every reload, so state saved for another instance can
# be recognised and thrown away.
oc_instance_key() {
    _boot="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
    _line="$(grep "^$OC_MOD_NAME " /proc/modules 2>/dev/null | head -n 1)"
    [ -n "$_line" ] || return 1
    set -- $_line
    echo "${_boot}:${6:-0}"
}

# Field from the module's own oc_status parameter (gpu_active, cpu_active...).
# Empty on builds that predate oc_status.
oc_status_field() {
    sed -n "s/.*$1=\([^ ]*\).*/\1/p" "$OC_PARAMS/oc_status" 2>/dev/null | head -n 1
}

# Best-effort unload. Returns 0 only if the module is really gone afterwards.
# A kernel module that cannot be removed (refcount, no force unload) simply
# stays; callers must then ask for a reboot instead of assuming it worked.
oc_try_unload() {
    oc_is_loaded || return 0
    if [ -f "${MODDIR:-.}/restore_oc.sh" ]; then
        sh "${MODDIR:-.}/restore_oc.sh" >/dev/null 2>&1
    fi
    rmmod "$OC_MOD_NAME" >/dev/null 2>&1
    sleep 1
    oc_is_loaded && return 1
    return 0
}

# Every runtime file this module creates next to its scripts.
OC_STATE_FILES="applied_state boot_attempts flashed_kernel installed_build reboot_required load.log selftest.log oc_mt6789.ko.patched oc_mt6789.ko.tmp"
