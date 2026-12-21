#!/system/bin/sh
# Shared helpers, sourced (never executed) by customize.sh, service.sh,
# uninstall.sh, scripts/apply_oc.sh and scripts/restore_oc.sh.
# The caller sets MODDIR to the module root before sourcing this file.
#
# The device gate (oc_load_profile / oc_check_target) lives here once. Its
# VALUES live only in config/device_profile.prop: no script keeps its own copy.
# The caller defines oc_say() to print a message (ui_print or log).

OC_MOD_NAME=overclock_mt6789
OC_SYS=/sys/module/$OC_MOD_NAME
OC_PARAMS=$OC_SYS/parameters

oc_is_loaded() {
    grep -q "^$OC_MOD_NAME " /proc/modules 2>/dev/null
}

oc_loaded_build() {
    cat "$OC_SYS/version" 2>/dev/null
}

oc_disk_build() {
    _d="${1:-$MODDIR}"
    _b="$(head -n 1 "$_d/build_id" 2>/dev/null)"
    echo "${_b:-unknown}"
}

oc_instance_key() {
    _boot="$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)"
    _line="$(grep "^$OC_MOD_NAME " /proc/modules 2>/dev/null | head -n 1)"
    [ -n "$_line" ] || return 1
    set -- $_line
    echo "${_boot}:${6:-0}"
}

oc_status_field() {
    sed -n "s/.*$1=\([^ ]*\).*/\1/p" "$OC_PARAMS/oc_status" 2>/dev/null | head -n 1
}

oc_try_unload() {
    oc_is_loaded || return 0
    if [ -f "${MODDIR:-.}/scripts/restore_oc.sh" ]; then
        sh "${MODDIR:-.}/scripts/restore_oc.sh" >/dev/null 2>&1
    elif [ -f "${MODDIR:-.}/restore_oc.sh" ]; then
        sh "${MODDIR:-.}/restore_oc.sh" >/dev/null 2>&1
    fi
    rmmod "$OC_MOD_NAME" >/dev/null 2>&1
    sleep 1
    oc_is_loaded && return 1
    return 0
}

OC_STATE_DIR="${MODDIR:-.}/state"
oc_state_init() { mkdir -p "$OC_STATE_DIR" 2>/dev/null; }
OC_KOPATCH="${MODDIR:-.}/system/bin/kopatch"
[ -f "$OC_KOPATCH" ] || [ ! -f "${MODDIR:-.}/bin/kopatch" ] || OC_KOPATCH="${MODDIR:-.}/bin/kopatch"
OC_LOCKDIR="${OC_STATE_DIR}/apply.lock"
oc_lock_acquire() {
    _n=0
    while ! mkdir "$OC_LOCKDIR" 2>/dev/null; do
        _lp="$(cat "$OC_LOCKDIR/pid" 2>/dev/null)"
        if [ -n "$_lp" ] && ! kill -0 "$_lp" 2>/dev/null; then
            rm -rf "$OC_LOCKDIR"
            continue
        fi
        _n=$((_n + 1))
        if [ "$_n" -ge 90 ]; then
            [ -z "$_lp" ] && { rm -rf "$OC_LOCKDIR"; mkdir "$OC_LOCKDIR" 2>/dev/null && { echo $$ > "$OC_LOCKDIR/pid"; return 0; }; }
            return 1
        fi
        sleep 1
    done
    echo $$ > "$OC_LOCKDIR/pid"
    return 0
}
oc_lock_release() {
    [ "$(cat "$OC_LOCKDIR/pid" 2>/dev/null)" = "$$" ] && rm -rf "$OC_LOCKDIR"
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

oc_load_profile() {
    if [ ! -f "$1" ]; then
        oc_say "device_profile.prop not found: $1"
        return 1
    fi
    . "$1"
}

oc_check_target() {
    if [ -z "$EXPECTED_MODEL$EXPECTED_MODELS" ]; then
        oc_say "device_profile.prop sets no EXPECTED_MODEL"
        return 1
    fi
    MODEL="$(getprop_first ro.product.model ro.vendor.product.model ro.product.system.model)"
    if [ -z "$MODEL" ]; then
        oc_say "device model property is empty"
        return 1
    fi
    _model_ok=0
    for _pat in $EXPECTED_MODELS $EXPECTED_MODEL; do
        case "$MODEL" in
            $_pat) _model_ok=1; break ;;
        esac
    done
    if [ "$_model_ok" != "1" ]; then
        oc_say "unsupported device model: $MODEL"
        return 1
    fi

    if [ "${REQUIRE_ONEUI:-1}" = "1" ]; then
        if [ -z "$EXPECTED_ONEUI_MAJOR" ]; then
            oc_say "device_profile.prop sets no EXPECTED_ONEUI_MAJOR"
            return 1
        fi
        ONEUI="$(getprop_first \
            ro.build.version.oneui.release \
            ro.build.version.oneui \
            ro.system.build.version.oneui.release \
            ro.system.build.version.oneui)"
        if [ -z "$ONEUI" ]; then
            oc_say "One UI version property not found"
            return 1
        fi
        case "$ONEUI" in
            "$EXPECTED_ONEUI_MAJOR"*) ;;
            *) oc_say "unsupported One UI: $ONEUI (expected major $EXPECTED_ONEUI_MAJOR)"; return 1 ;;
        esac
    else
        oc_say "One UI version check disabled by config"
    fi
    return 0
}
