# OC MT6789 for Samsung G99 devices (One UI 9)

A KernelSU module that overclocks the GPU and CPU of Samsung phones built on
MediaTek MT6789 (Helio G99) with One UI 9 and Linux 6.12. Clocks change live
from a WebUI, so there is no reboot between tries.

Current target: Galaxy A07 4G (SM-A075F), One UI 9, build `A075FXXS7DZK3`,
kernel `6.12.69-android16-6-abA075FXXS7DZK3-4k`. Earlier builds were validated
on `A075FXXU7DZJ5`; regional variants (`SM-A075*`) pass the install check.

## Supported devices

| Model | Device | Status |
|---|---|---|
| `SM-A075*` | Galaxy A07 4G | tested (development unit) |
| `SM-A155*` | Galaxy A15 4G | untested |
| `SM-A165*` | Galaxy A16 4G | untested |
| `SM-A175*` | Galaxy A17 4G | untested |
| `SM-A245*` | Galaxy A24 4G | untested |

One build covers all of them, for three reasons:

- They are the same SoC generation, so the vendor drivers this module talks to
  (MediaTek cpufreq-hw LUT, mtk gpufreq working table, `fhctl`, GED) are the
  same drivers, and the module finds them by symbol name instead of a fixed
  address.
- `vermagic` and symbol CRCs are not baked into the build as fixed per-phone
  values. At install time, and again on every boot where `uname -r` changed,
  `system/bin/kopatch` rewrites both. CRCs are harvested from the `.ko` files
  already on that phone (`/vendor/lib/modules`, `/vendor_dlkm/lib/modules`),
  and the CRC compiled into the module is simply replaced, never compared
  against one firmware's value. Non-critical symbols that no stock module
  references have their version entry disabled (`--prune-missing`), so the
  kernel resolves them by name instead of forcing one firmware's CRC onto
  every phone. The symbols in `config/critical_syms.map` (including
  `module_layout`) must be present in the device harvest; if one is missing,
  `--strict` refuses install/load instead of pruning it. Values harvested from
  the device always win over `config/extra_crcs.map`, and that map cannot
  satisfy or override a critical symbol.

What is *not* shared: DVFS tables and OPP counts, AVS/voltage offsets, EM/power
tables and the thermal policy. OPP tables are read at runtime, but the voltage
fallbacks (`CPU_BIG_STOCK_VOLT_RAW`, `GPU_TARGET_VOLT`) and every number in
[Limits](#limits) come from the A07 unit, not from your phone. Treat them as a
starting point, not as a guarantee.

`config/device_profile.prop` is where the model list lives. Edit
`EXPECTED_MODELS` there to change the accepted models (set it to `SM-A075*` to
restrict the module to the A07 4G again).

## Install

1. Get `oc_mt6789_g99_ksu.zip` (a release, or the CI artifact, see
   [Build](#build)).
2. KernelSU Manager > Modules > Install from storage, pick the zip.
3. Reboot.
4. Open the module from KernelSU Manager to get the WebUI.

The installer only continues on one of the models above with One UI 9. During
install it patches the bundled `.ko` for your kernel (symbol CRCs and
`vermagic`, using the CRCs found in `/vendor` and `/vendor_dlkm`). If `uname -r`
changes later, `service.sh` redoes the patch on the next boot.

Root on the test phone is temproot. After a full reboot, run temproot again and
the module loads on its own. A soft reboot keeps root and the loaded module:

```sh
su -c "/data/adb/ksud soft-reboot"
```

## Using it

Open the module's WebUI from KernelSU Manager (not from a file manager, it needs
the KernelSU bridge).

- **GPU**: choose a validated preset or type a whole-number Target MHz
  (4 digits, 1000 to 1650, for example 1346) and press Apply. Anything typed above
  1650 snaps to 1650. The WebUI converts MHz to kHz (1346 MHz = 1346000 kHz) and
  the custom target is written exactly; the transition ramp may still pass
  through 100 MHz steps.
  Auto Voltage is recalculated for the exact target as you type.
- **CPU**: pick little and big clocks in 100 MHz steps and press Apply.
- **Restore**: puts GPU and CPU back to stock clocks for this boot.
- Every Apply also writes `config/config.prop`, so the same values are used
  next time.

Out of the box the module loads at stock clocks. To apply your profile on every
boot, set `AUTO_APPLY=1` in
`/data/adb/modules/oc_mt6789_g99/config/config.prop`. The folder name depends
on the zip; check `ls /data/adb/modules`. `AUTO_GPU` and `AUTO_CPU` (the
Apply-on-boot toggles in the WebUI) then choose which side is applied.

## Defaults

| | Default | Presets |
|---|---|---|
| GPU | 1.1 GHz, about 806.25 mV on the test unit | 1.1 to 1.65 GHz (custom 1000 to 1650 MHz) |
| CPU little | 2.1 GHz | 2.0 to 2.6 GHz |
| CPU big | 2.3 GHz | 2.2 to 2.5 GHz |

Stock on the A07 is 1.003 GHz for the GPU and 2.0 / 2.2 GHz for little / big, so
the defaults are a mild step up. Go higher from the WebUI. CPU clocks are
rounded down to a 100 MHz step.

GPU voltage is not a fixed number per clock. `gpu_auto_volt.sh` reads the
vendor driver's live per-chip signed table (ignoring row 0, which a live GPU OC
overwrites), extrapolates the chip's own AVS-trimmed voltage at 1.1 GHz from
the top remaining rows, and adds a proportional 50 mV / 100 MHz slope for the
exact target (not rounded to a 100 MHz bucket). If the chip table is steeper,
that measured slope is used instead, capped at 75 mV / 100 MHz. The result is
rounded upward to the 6.25 mV PMIC step. A chip with more AVS margin ends up
with a lower voltage. If the live table cannot be read, the helper falls back
to the saved stock snapshot against the vendor worst-case table. This is a
conservative estimate from the available vendor/device tables, not a guarantee
of stability on every chip. The little cluster does the same with its own CPU
LUT, and each 100 MHz step is written together with that step's voltage. The
big cluster stays on its stock voltage.

Voltages in the config are raw units of 10 uV, so `80625` is 806.25 mV. The
WebUI shows the derived voltage in mV and volts below the raw field.

## Config

Everything lives in `config/config.prop` and is plain `KEY=VALUE`. The ones you
will actually touch:

| Key | What it does |
|---|---|
| `AUTO_APPLY` | Apply the profile at boot (default `0`) |
| `AUTO_GPU`, `AUTO_CPU` | Which side the boot apply touches |
| `GPU_TARGET_KHZ` | GPU clock |
| `CPU_LITTLE_TARGET_KHZ`, `CPU_BIG_TARGET_KHZ` | CPU clocks |
| `GPU_VOLT_OFFSET_RAW` | Manual GPU voltage trim, -2500 to +6250 |
| `CPU_VOLT_OFFSET_RAW` | Manual little-cluster trim, +-5000 |
| `GPU_FAULT_GUARD` | Restore stock if Mali faults show up after an apply |

`config/device_profile.prop` holds the model list and the One UI check.
`config/extra_crcs.map` holds optional CRC overrides for a specific firmware;
it is empty for the shared build because values that exist on the phone are
harvested from stock modules.

### Trimming voltage

Two chips of the same model do not need the same voltage. To save a little, lower
`GPU_VOLT_OFFSET_RAW` one step at a time (-625 is about 6 mV), run something heavy
on the GPU for 10 to 15 minutes, and check `dmesg` for Mali faults after each
step. When one shows up, go back two steps and stay there. Do the testing with
`AUTO_APPLY=0` and apply by hand, so a hang is fixed by a reboot. Leave the CPU
voltage alone unless you have a reason; a CPU that gets too little voltage
resets the phone without leaving a log.

`sh scripts/gpu_auto_volt.sh <khz> explain` prints the margin, slope, trim,
source and mV values behind a result.

### Power

The overclock only costs extra power while a core or the GPU is actually sitting
on the top OPP. Idle and light loads run on the stock OPPs, so idle drain should
not change noticeably. At full load, dynamic power goes roughly with voltage
squared times clock. For the GPU on the test unit, compared with stock
(1.003 GHz at 762 mV):

| GPU clock | Voltage | Clock | Power at full load |
|---|---|---|---|
| 1.1 GHz | 806.25 mV | x1.10 | about x1.2 |
| 1.2 GHz | 856.25 mV | x1.20 | about x1.5 |
| 1.3 GHz | 906.25 mV | x1.30 | about x1.8 |
| 1.4 GHz | 956.25 mV | x1.40 | about x2.2 |
| 1.6 GHz | 1000.00 mV | x1.60 | about x2.7 |

These are estimates from the voltages, not measurements. The point is that the
clock you pick matters far more than a voltage trim (12.5 mV off saves about
3%). For daily use stay at 1.1 or 1.2 GHz and keep 1.4 GHz and up for short
sessions. The CPU follows the same rule: each step up the little cluster costs
more than the one before it.

## Limits

Everything here comes from one A07 unit. A different device, or another chip of
the same model, may stop earlier or later.

- **GPU 1.5 GHz and up** (to the 1.65 GHz limit) sit at the driver's 1.0 V ceiling. They held up in
  short WebGL runs on the test unit. 1.7 GHz reaches the clock and then throws
  Mali job faults (`0x4002`) and resets the GPU, so it is not offered.
- **Little 2.4 GHz and up** is burst speed. After a few seconds of heavy
  all-core load the cluster drops back to 1.9 GHz, even when the SoC is cool.
  That happens in firmware (EEM/MCUPM), below what this module can reach.
- **Big 2.6 GHz** hard-resets the phone, so big stops at 2.5 GHz. The module's
  absolute CPU cap is 2.704 GHz.
- The thermal policy starts pulling clocks down once the SoC is warm, normally
  around 45 to 50 C.

## Check and restore

```sh
su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/verify.sh"
su -c "tail -n 80 /data/adb/modules/oc_mt6789_g99/state/load.log"
```

A good boot shows `module: loaded`, `gpu_oc_result=OK: ...` and
`cpu_oc_result=OK: ...`. The `gpu_oc_apply` and `cpu_oc_apply` parameters always
read back `0`, so read the result strings instead.

```sh
su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/restore_oc.sh"        # both
su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/restore_oc.sh gpu"    # GPU only
su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/restore_oc.sh cpu"    # CPU only
```

To test a build on your phone, run the self-test and send the log
(`/sdcard/oc_selftest.log`):

```sh
su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/selftest.sh"          # read-only checks
su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/selftest.sh apply"    # apply, time, record, restore
su -c "sh /data/adb/modules/oc_mt6789_g99/scripts/selftest.sh watch 60" # record while you run a game
```

`apply` raises clocks using `config/config.prop`, so keep `AUTO_APPLY=0` while
testing. Add `keep` to leave the overclock on afterwards.

Restore only lasts for the current boot. To stop applying at boot, set
`AUTO_APPLY=0`.

The loaded `.ko` is permanent and cannot be `rmmod`ed. Reboot to drop it from
memory, and disable or remove the module in KernelSU Manager so it does not load
again.

If the module fails to load twice in a row, the bootloop guard stops trying.
Delete `state/boot_attempts` in the module folder to let it try again after you have
fixed the cause.

## Build

The `.ko` has to be built against a kernel tree with the same GKI base, Clang and
CFI settings as the phone. The easy way is the GitHub Actions workflow: run
**Build (Samsung MT6789 / One UI 9 / Linux 6.12)** with your phone's `uname -r`
as `kernel_release`. It syncs the GKI `common-android16-6.12-2026-03` tree
(Linux 6.12.69), configures it from `config/mt6789_6.12.69.config` (the A07
unit's `/proc/config.gz`, used as the shared base), builds the module and the
`kopatch` tool, and uploads the flashable zip as an artifact. It also builds
the WebUI from `webui/` (Preact + TypeScript + Vite) and copies `webui/dist`
into the module's `webroot/`. The Manrope and Roboto Mono fonts are bundled as
local WOFF2 assets, so the WebUI needs no network access.

The build does not run a vmlinux build and does not pin CRCs to one firmware.
`config/Module.symvers` is the module's imported-symbol table: it lets modpost
emit the `__versions` and extended version sections with one entry for every
kernel symbol the module uses. On the phone, `kopatch` replaces every CRC it
harvests from the device's own stock modules, prunes missing non-critical
entries and rewrites `vermagic` to `uname -r`; a critical entry missing from
the harvest fails the install. If you add a new kernel symbol to the module
source, add it to `config/Module.symvers` as well.

To build by hand against your own tree:

```sh
make KDIR=~/OSS/common WORKSPACE=~/OSS
make check-clang KDIR=~/OSS/common WORKSPACE=~/OSS
```

`KDIR` must be a configured, prepared kernel tree whose `Module.symvers` covers
the symbols listed in `config/Module.symvers`, and `CONFIG_KALLSYMS_ALL=y` is
required. The zip is `ksu_module/` plus the built module renamed to
`oc_mt6789.ko`, with `webroot/` populated from `webui/dist` (build it with
`npm install && npm run build` inside `webui/`). More detail is in
`ksu_module/README.md`, and the per-device test data is in
`PORT_NOTES_MT6789.md`.

## Source and license

Module source, `kopatch` and the WebUI are in this repo under GPL-2.0, see
`LICENSE`. Samsung publishes the A07 kernel source at the
[Samsung Open Source Release Center](https://opensource.samsung.com/uploadSearch?searchValue=SM-A075F);
the sibling models are listed the same way. Credits for the original module and
the 6.12 port are in `CREDITS.md`.

## Reporting bugs

Telegram [@f0xs1xsrc](https://t.me/f0xs1xsrc) or a GitHub issue. Please include
the phone model, One UI version and build number, `uname -r`, the model string
from `getprop ro.product.model`, the module version, the output of `verify.sh`,
the last 80 lines of `load.log`, the `cpu_lut_table` dump, and what you changed
in the WebUI.

## Disclaimer

This force-loads a kernel module that writes to live kernel structures and
hardware registers. Overclocking can cause instability, GPU hangs, data loss,
overheating or a bootloop. Change things in small steps, stress-test, and keep a
way to recover. The risk is yours.
