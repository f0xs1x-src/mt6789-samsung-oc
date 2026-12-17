# OC MT6789 (Samsung G99 / One UI 9) - module folder

This folder is what gets zipped into the KernelSU module. It carries an
unpatched `oc_mt6789.ko`; the CRC and `vermagic` patch happens on the phone.
Usage, defaults and limits are in the top-level `README.md`.

## Layout

| Path | Role |
|---|---|
| `customize.sh` | Install-time device check and `.ko` patch |
| `service.sh` | Boot-time loader (patch check, insmod, apply) |
| `apply_oc.sh` | Applies the configured GPU/CPU profile |
| `restore_oc.sh` | Puts GPU/CPU back to stock for this boot |
| `gpu_auto_volt.sh` | Derives the GPU voltage for a clock |
| `thermal_guard.sh` | SoC temperature / battery guard started by `service.sh` |
| `verify.sh` | Status dump |
| `uninstall.sh` | Run on removal: restores stock, tries to unload the `.ko`, deletes every file the module made |
| `common.sh` | Shared helpers (loaded-build check, instance key, unload) |
| `build_id` | Build id of the bundled `.ko`, written by the build |
| `bin/kopatch` | Patches symbol CRCs and `vermagic` in the `.ko` |
| `config/config.prop` | Clocks, voltage options, boot behaviour |
| `config/device_profile.prop` | Allowed models and One UI major |
| `config/extra_crcs.map` | CRC overrides for symbols the phone cannot provide |
| `webroot/` | The WebUI |

## Install

`customize.sh` runs as root while flashing:

1. Checks the model (`SM-A075*`, plus the A15/A16/A17/A24 4G globs in
   `EXPECTED_MODELS`) and One UI major (`9`).
2. Runs `bin/kopatch` on the bundled `.ko`, with CRCs read from
   `/vendor/lib/modules` and `/vendor_dlkm/lib/modules`, and
   `config/extra_crcs.map` taking priority.
3. Rewrites `vermagic` to the running `uname -r`.
4. Saves the patched file in the module folder and records the kernel in
   `flashed_kernel`.
5. Looks for older `.ko` builds (see below), replaces or removes them, and
   carries the previous `config.prop` values over.

### Old build detection

Every build carries an id (`version=` in the `.ko`, `build_id` in the zip).
The installer compares it with:

- the module **in kernel memory** (`/sys/module/overclock_mt6789/version`).
  An install cannot replace running code; it tries `rmmod`, and if the module
  cannot be unloaded it writes `reboot_required` and tells you to reboot;
- the `.ko` of the previous install, other module folders that ship the same
  `.ko` under a different id (disabled, their `.ko` removed), and stray copies
  in `/data/local/tmp`.

`service.sh` repeats the memory check on every boot, so a soft reboot after an
update no longer keeps running the old build silently. Safety limits
(`GPU_MAX_KHZ`, `CPU_*_MAX_KHZ`, voltage ceilings, `CPU_VOLT_WRITE_ENABLE`) are
never copied from the old config.

## Removal

`uninstall.sh` restores stock, tries to unload the kernel module, then deletes
the `.ko`, config, state files, logs and stray copies. `applied_state` is also
bound to the loaded module instance (boot id + load address) and to the
module's own `oc_status` parameter, so leftover state can no longer turn an
Apply into a no-op.

To change what the check accepts, edit `config/device_profile.prop`:

```sh
EXPECTED_MODEL="SM-A075*"
EXPECTED_MODELS="SM-A155* SM-A165* SM-A175* SM-A245*"
EXPECTED_ONEUI_MAJOR="9"
REQUIRE_ONEUI=1
```

Empty `EXPECTED_MODELS` restricts the module to the A07 4G again.

## Boot

`service.sh` on every boot:

1. Repeats the model and One UI check.
2. Re-patches the `.ko` if `uname -r` no longer matches `flashed_kernel`.
3. Waits for Android to finish booting and for `gpufreqv2`.
4. Counts the attempt in `boot_attempts`, then loads the module. After two
   failed attempts it stops trying.
5. Starts `thermal_guard.sh` (SoC temperature / battery guard, thresholds in
   `config.prop`), then runs `apply_oc.sh`, which only does something when
   `AUTO_APPLY=1`.

`apply_oc.sh` moves the GPU and both CPU clusters in 100 MHz steps. On the CPU
each step writes the clock and that step's derived little-cluster voltage in a
single LUT update, then switches the voltage writer off again.
`applied_state` remembers what was last applied, so repeated calls in one boot do
not rewrite the LUT.

`apply_oc.sh` (and `service.sh` on load) pushes the runtime CPU OC limits
(`CPU_OC_MAX_PERCENT`, `CPU_OC_MAX_KHZ`) and per-cluster live voltages
(`CPU_VOLT_LIVE_LITTLE_RAW`, `CPU_VOLT_LIVE_BIG_RAW`) into the module before
applying. The WebUI's Live CPU voltage card writes those parameters and triggers
`cpu_volt_live_apply=1` for an immediate one-shot LUT row 0 voltage write
without a reboot; `cpu_volt_status` reports the effective limits and the live
hardware voltage readback.

## Manual use

The WebUI calls the same scripts as boot:

```sh
su -c "sh /data/adb/modules/oc_mt6789_g99/apply_oc.sh gpu"
su -c "sh /data/adb/modules/oc_mt6789_g99/apply_oc.sh cpu"
su -c "sh /data/adb/modules/oc_mt6789_g99/restore_oc.sh [gpu|cpu]"
```

With no argument `apply_oc.sh` follows the boot rules (`AUTO_APPLY`, `AUTO_GPU`,
`AUTO_CPU`). The `gpu` and `cpu` arguments ignore those toggles, so a live apply
works with boot apply off.

## Notes

The module is force-loaded with rewritten symbol CRCs. A matching CRC does not
prove that kernel struct layouts match, so a different kernel build can crash or
misbehave. Keep a way to recover, and delete `boot_attempts` to retry after the
bootloop guard has stopped.
