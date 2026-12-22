# OC MT6789 (Samsung G99 / One UI 9) - module folder

This folder is what gets zipped into the KernelSU module. It carries an
unpatched `oc_mt6789.ko`; the CRC and `vermagic` patch happens on the phone.
Usage, defaults and limits are in the top-level `README.md`.

## Layout

| Path | Role |
|---|---|
| `customize.sh` | Install-time device check and `.ko` patch |
| `service.sh` | Boot-time loader (patch check, insmod, apply) |
| `scripts/apply_oc.sh` | Applies the configured GPU/CPU profile |
| `scripts/restore_oc.sh` | Puts GPU/CPU back to stock for this boot |
| `scripts/gpu_auto_volt.sh` | Derives the GPU voltage per chip from the live signed OPP table (snapshot fallback) |
| `scripts/verify.sh` | Status dump |
| `scripts/selftest.sh` | Read-only checks, or apply + time + record |
| `uninstall.sh` | Run on removal: restores stock, tries to unload the `.ko`, deletes every file the module made |
| `scripts/oc_lib.sh` | Shared helpers, sourced only: loaded-build check, instance key, unload, device gate, `state/` path |
| `state/` | Everything created at runtime: `applied_state`, `boot_attempts`, `flashed_kernel`, `installed_build`, `reboot_required`, `load.log`, `selftest.log`, `gpu_stock_*` |
| `build_id` | Build id of the bundled `.ko`, written by the build |
| `system/bin/kopatch` | Patches symbol CRCs and `vermagic` in the `.ko`. Also callable as `kopatch` when your setup mounts module `system/` folders (official KernelSU 3.0+ needs a metamodule for that); the scripts never depend on the mount |
| `bin/` | kopatch C sources and Makefile (build only, not shipped in the zip) |
| `config/config.prop` | Clocks, voltage options, boot behaviour |
| `config/device_profile.prop` | Allowed models and One UI major |
| `config/extra_crcs.map` | Optional per-firmware CRC overrides; empty for the shared G99 build |
| `webroot/` | WebUI files, generated in CI from `webui/` (Preact + TypeScript + Vite, local offline fonts) |

## Install

`customize.sh` runs as root while flashing:

1. Checks the model (`SM-A075*`, plus the A15/A16/A17/A24 4G globs in
   `EXPECTED_MODELS`) and One UI major (`9`).
2. Runs `system/bin/kopatch` on the bundled `.ko`, with CRCs read from
   `/vendor/lib/modules` and `/vendor_dlkm/lib/modules`. The CRC values
   compiled into the `.ko` are replaced, not compared against the device.
   Optional entries in `config/extra_crcs.map` only fill in symbols the
   harvest did not find; harvested values win. Non-critical symbols absent
   from every stock module have their version entry disabled; critical
   symbols in `config/critical_syms.map` can only come from the hardware
   harvest and must be found there or install is refused.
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
EXPECTED_MODELS="SM-A075* SM-A155* SM-A165* SM-A175* SM-A245*"
EXPECTED_ONEUI_MAJOR="9"
REQUIRE_ONEUI=1
```

Edit `EXPECTED_MODELS` to restrict the module (for example to `SM-A075*`);
an empty list rejects every model.

These values exist only in `device_profile.prop`; `customize.sh` and `service.sh`
share one check (`oc_check_target` in `scripts/oc_lib.sh`) and keep no defaults of their own.
If the profile file is missing or has no `EXPECTED_MODELS`, the device is rejected.

## Boot

`service.sh` on every boot:

1. Repeats the model and One UI check.
2. Re-patches the `.ko` if `uname -r` no longer matches `flashed_kernel`.
3. Waits for Android to finish booting and for `gpufreqv2`.
4. Counts the attempt in `boot_attempts`, then loads the module. After two
   failed attempts it stops trying.
5. Runs `apply_oc.sh`, which only does something when `AUTO_APPLY=1`.

`apply_oc.sh` ramps GPU transitions in 100 MHz intervals but preserves the
exact final custom GPU target (entered in MHz in the WebUI, applied as kHz, up to 1650 MHz). CPU targets are rounded to 100 MHz steps. On the CPU
each step writes the clock and that step's derived little-cluster voltage in a
single LUT update, then switches the voltage writer off again.
`applied_state` remembers what was last applied, so repeated calls in one boot do
not rewrite the LUT.

## Manual use

The WebUI calls the same scripts as boot:

```sh
su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/apply_oc.sh gpu"
su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/apply_oc.sh cpu"
su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/restore_oc.sh [gpu|cpu]"
```

With no argument `apply_oc.sh` follows the boot rules (`AUTO_APPLY`, `AUTO_GPU`,
`AUTO_CPU`). The `gpu` and `cpu` arguments ignore those toggles, so a live apply
works with boot apply off.

## Notes

The module is force-loaded with rewritten symbol CRCs. A patched CRC does not
prove that kernel struct layouts match, so a different kernel build can crash or
misbehave. Keep a way to recover, and delete `state/boot_attempts` to retry after the
bootloop guard has stopped.
