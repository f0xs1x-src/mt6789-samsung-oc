#!/system/bin/sh
# Run by KernelSU/Magisk when the module is removed. Idempotent: it is safe if
# it runs more than once or after a partial removal.
#
# Removing only the module folder left the OC state behind: the loaded kernel
# module kept its patched tables while the files that track them were gone,
# and the next install then believed the profile was already applied.
# This script restores stock, tries to unload the kernel module and wipes
# every file this module ever created.

MODDIR=${0%/*}
[ -f "$MODDIR/common.sh" ] && . "$MODDIR/common.sh"

# 1. Put the hardware back to stock and try to drop the kernel module. If it
#    cannot be unloaded, a reboot clears it (nothing is applied at boot once
#    the module folder is gone).
if command -v oc_try_unload >/dev/null 2>&1; then
    oc_try_unload || echo "oc_mt6789: kernel module still in memory, reboot to clear it" >> /data/local/tmp/oc_mt6789_uninstall.log 2>/dev/null
fi

# 2. Stray copies of the kernel module outside the module folder.
rm -f /data/local/tmp/overclock_mt6789.ko /data/local/tmp/oc_mt6789.ko \
      /data/local/tmp/oc_mt6789.ko.patched /data/local/tmp/oc_selftest.log \
      /data/local/tmp/.oc_bench_stock /data/local/tmp/.oc_bench_oc 2>/dev/null

# 3. Leftover update staging for this module id.
MODID="$(sed -n 's/^id=//p' "$MODDIR/module.prop" 2>/dev/null | head -n 1)"
[ -n "$MODID" ] && rm -rf "/data/adb/modules_update/$MODID" 2>/dev/null

# 4. Everything inside the module folder: kernel module, config, state, logs.
#    The folder itself is removed by the root manager right after this script.
rm -f "$MODDIR/oc_mt6789.ko" "$MODDIR/oc_mt6789.ko".* 2>/dev/null
rm -rf "$MODDIR/config" "$MODDIR/bin" "$MODDIR/webroot" 2>/dev/null
for _f in $OC_STATE_FILES guard_state guard_prev guard.pid build_id apply_oc.sh restore_oc.sh gpu_auto_volt.sh \
          thermal_guard.sh verify.sh selftest.sh service.sh customize.sh; do
    rm -f "$MODDIR/$_f" 2>/dev/null
done

sync
exit 0
