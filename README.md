# OC MT6789 for Samsung G99 devices (One UI 9)

A KernelSU module that overclocks the GPU and CPU of Samsung phones built on
MediaTek MT6789 (Helio G99) with One UI 9 and Linux 6.12. Clocks change live
from a WebUI, so there is no reboot between tries.

Validated on the Galaxy A07 4G (SM-A075F), One UI 9, build `A075FXXU7DZJ5`,
kernel `6.12.69-android16-6-abA075FXXU7DZJ5-4k`. Regional variants (`SM-A075*`)
pass the install check.

## Supported devices

| Model | Device | Status |
|---|---|---|
| `SM-A075*` | Galaxy A07 4G | tested (development unit) |
| `SM-A155*` | Galaxy A15 4G | untested |
| `SM-A165*` | Galaxy A16 4G | untested |
| `SM-A175*` | Galaxy A17 4G | tested   |
| `SM-A245*` | Galaxy A24 4G | untested |

One build covers all of them, for three reasons:

- They are the same SoC generation, so the vendor drivers this module talks to
  (MediaTek cpufreq-hw LUT, mtk gpufreq working table, `fhctl`, GED) are the
  same drivers, and the module finds them by symbol name instead of a fixed
  address.
- `vermagic` and the symbol CRCs are not baked into the build. At install time,
  and again on every boot where `uname -r` changed, `bin/kopatch` rewrites both:
  CRCs are harvested from the `.ko` files already on that phone
  (`/vendor/lib/modules`, `/vendor_dlkm/lib/modules`). A module built for one
  A07 kernel has been loaded on an A155F kernel build with this mechanism.
- `kopatch` runs with `--strict`, so if even one imported symbol is missing on
  that device, the module is not installed instead of being half-patched.

What is *not* shared: DVFS tables and OPP counts, AVS/voltage offsets, EM/power
tables and the thermal policy. OPP tables are read at runtime, but the voltage
fallbacks (`CPU_BIG_STOCK_VOLT_RAW`, `GPU_TARGET_VOLT`) and every number in
[Limits](#limits) come from the A07 unit, not from your phone. Treat them as a
starting point, not as a guarantee.

`config/device_profile.prop` is where the model list lives. Set
`EXPECTED_MODELS=""` to restrict the module to the A07 4G again.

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

- **GPU**: pick a preset from 1.1 to 1.6 GHz and press Apply. The voltage is
  worked out for your chip and the clock is walked up in 100 MHz steps.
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
| GPU | 1.1 GHz, about 806 mV on the test unit | 1.1 to 1.6 GHz |
| CPU little | 2.4 GHz | 2.0 to 2.6 GHz |
| CPU big | 2.5 GHz | 2.2 to 2.5 GHz |

Stock on the A07 is 1.003 GHz for the GPU and 2.0 / 2.2 GHz for little / big.
The defaults are the validated sustained targets (little 2.4 / big 2.5 GHz,
1.1 GHz GPU); go higher from the WebUI within the per-cluster ceilings. CPU
clocks are rounded down to a 100 MHz step.

GPU voltage is not a fixed number per clock. `gpu_auto_volt.sh` takes the
vendor-signed worst-case table, compares it with your chip's own stock table to
get its silicon margin, and extrapolates from there (50 mV per 100 MHz above
1.1 GHz, rounded up to 6.25 mV). A chip with more margin ends up with a lower
voltage. The little cluster does the same with its own CPU LUT, and each 100 MHz
step is written together with that step's voltage. The big cluster stays on its
stock voltage.

Voltages in the config are raw units of 10 uV, so `85625` is 856.25 mV.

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
| `PROTECT_ENABLE`, `PROTECT_SOC_TEMP_C`, `PROTECT_SOC_RESUME_C` | Module-side SoC temperature guard (default on, trip 85 C, resume 75 C) |
| `PROTECT_BATTERY_PCT`, `PROTECT_BATTERY_RESUME_PCT` | Module-side battery guard (default trip 10%, resume 20%) |

`config/device_profile.prop` holds the model list and the One UI check, and
`config/extra_crcs.map` the symbols that cannot be read from vendor `.ko` files.

### Trimming voltage

Two chips of the same model do not need the same voltage. To save a little, lower
`GPU_VOLT_OFFSET_RAW` one step at a time (-625 is about 6 mV), run something heavy
on the GPU for 10 to 15 minutes, and check `dmesg` for Mali faults after each
step. When one shows up, go back two steps and stay there. Do the testing with
`AUTO_APPLY=0` and apply by hand, so a hang is fixed by a reboot. Leave the CPU
voltage alone unless you have a reason; a CPU that gets too little voltage
resets the phone without leaving a log.

`sh gpu_auto_volt.sh <khz> explain` prints the margin, slope and trim behind a
result.

### Power

The overclock only costs extra power while a core or the GPU is actually sitting
on the top OPP. Idle and light loads run on the stock OPPs, so idle drain should
not change noticeably. At full load, dynamic power goes roughly with voltage
squared times clock. For the GPU on the test unit, compared with stock
(1.003 GHz at 762 mV):

| GPU clock | Voltage | Clock | Power at full load |
|---|---|---|---|
| 1.1 GHz | 806 mV | x1.10 | about x1.2 |
| 1.2 GHz | 856 mV | x1.20 | about x1.5 |
| 1.3 GHz | 906 mV | x1.30 | about x1.8 |
| 1.4 GHz | 956 mV | x1.40 | about x2.2 |
| 1.6 GHz | 1000 mV | x1.60 | about x2.7 |

These are estimates from the voltages, not measurements. The point is that the
clock you pick matters far more than a voltage trim (12.5 mV off saves about
3%). For daily use stay at 1.1 or 1.2 GHz and keep 1.4 GHz and up for short
sessions. The CPU follows the same rule: each step up the little cluster costs
more than the one before it.

## Limits

Everything here comes from one A07 unit. A different device, or another chip of
the same model, may stop earlier or later.

- **GPU 1.5 and 1.6 GHz** both sit at the driver's 1.0 V ceiling. They held up in
  short WebGL runs on the test unit. 1.7 GHz reaches the clock and then throws
  Mali job faults (`0x4002`) and resets the GPU, so it is not offered.
- **Little 2.4 GHz and up** is burst speed. After a few seconds of heavy
  all-core load the cluster drops back to 1.9 GHz, even when the SoC is cool.
  That happens in firmware (EEM/MCUPM), below what this module can reach.
- **Big 2.6 GHz** hard-resets the phone, so big stops at 2.5 GHz. The module's
  absolute CPU cap is 2.704 GHz by default, but the caps are now **runtime
  module parameters**, not compile-time constants: `cpu_oc_max_percent`
  (`0` = percent cap off) and `cpu_oc_max_khz` (default 2704000, `0` = the
  4095 MHz LUT encoding ceiling). They live in `config/config.prop` as
  `CPU_OC_MAX_PERCENT` / `CPU_OC_MAX_KHZ` and can be pushed live from the
  WebUI. `config.prop` ships `CPU_OC_MAX_PERCENT=0` so no percentage cap can
  clamp the 2.4/2.5 GHz defaults; the 2.704 GHz ceiling stays as the hard rail.
  Raising them does **not** make higher clocks safe: big 2.6 GHz, GPU 1.7 GHz,
  and the EEM/MCUPM droop at 2.4+ GHz are hardware/firmware limits. The limits
  are only a guard rail, not a stability guarantee.
- The CPU voltage ceilings are also runtime parameters now: the validated
  absolute ceiling is `cpu_volt_abs_max_raw` (default 112000 raw = 1.12 V) with
  a hard clamp `cpu_volt_hard_max_raw` (default 115000 = 1.15 V, configurable
  up to 129375). Above 1.15 V is untested on the G99.
- The thermal policy starts pulling clocks down once the SoC is warm, normally
  around 45 to 50 C.

### Live CPU voltage tuning

The WebUI's **Live CPU voltage** card writes a cluster's LUT row 0 voltage
field directly (`cpu_volt_live_little_raw` / `cpu_volt_live_big_raw`, raw
10 uV units, `0` = stock/derived). It is a one-shot write via
`cpu_volt_live_apply=1`; the guardian reassert stays gated off unless you turn
on `CPU_VOLT_WRITE_ENABLE=1`. The little cluster's voltage write is the one
validated in testing (`vproc11` moved from 825 mV to 912.5 mV under load);
the big cluster's voltage field is EEM/MCUPM managed and writes do not move
`vproc12` on the test unit, so treat big-cluster voltage as experimental.
`cat /sys/module/overclock_mt6789/parameters/cpu_volt_status` shows the current
effective limits and per-policy LUT row 0 `hw_volt`.

### Thermal / battery guard

The module starts `thermal_guard.sh` from `service.sh` whenever the `.ko` is
loaded. It is a late safety net, separate from the stock firmware policy:

- It polls every `PROTECT_POLL_SEC` (default 5 s) and takes the hottest CPU /
  SoC / AP thermal zone.
- If the SoC reaches `PROTECT_SOC_TEMP_C` (default 85 C) or battery capacity
  drops to `PROTECT_BATTERY_PCT` (default 10%), it calls `restore_oc.sh` to put
  clocks back to stock and records what was applied.
- Once temperature falls to `PROTECT_SOC_RESUME_C` (default 75 C) and battery
  recovers to `PROTECT_BATTERY_RESUME_PCT` (default 20%), it re-applies the
  saved profile (`apply_oc.sh gpu` / `cpu`).
- `PROTECT_ENABLE=0` turns the guard off. Every threshold is editable in
  `config.prop` or the WebUI **Protection (temp / battery)** card; changes are
  picked up on the next poll without a reboot.

The guard does not override MediaTek EEM/MCUPM or Android's thermal HAL. The
occasional drop of the little cluster to ~1.9 GHz under sustained all-core load
is firmware thermal policy, not this module's guard or its OC limits.

## Check and restore

```sh
su -c "sh /data/adb/modules/oc_mt6789_g99/verify.sh"
su -c "tail -n 80 /data/adb/modules/oc_mt6789_g99/load.log"
```

A good boot shows `module: loaded`, `gpu_oc_result=OK: ...` and
`cpu_oc_result=OK: ...`. The `gpu_oc_apply` and `cpu_oc_apply` parameters always
read back `0`, so read the result strings instead.

```sh
su -c "sh /data/adb/modules/oc_mt6789_g99/restore_oc.sh"        # both
su -c "sh /data/adb/modules/oc_mt6789_g99/restore_oc.sh gpu"    # GPU only
su -c "sh /data/adb/modules/oc_mt6789_g99/restore_oc.sh cpu"    # CPU only
```

To test a build on your phone, run the self-test and send the log
(`/sdcard/oc_selftest.log`):

```sh
su -c "sh /data/adb/modules/oc_mt6789_g99/selftest.sh"          # read-only checks
su -c "sh /data/adb/modules/oc_mt6789_g99/selftest.sh apply"    # apply, time, record, restore
su -c "sh /data/adb/modules/oc_mt6789_g99/selftest.sh watch 60" # record while you run a game
```

`apply` raises clocks using `config/config.prop`, so keep `AUTO_APPLY=0` while
testing. Add `keep` to leave the overclock on afterwards.

Restore only lasts for the current boot. To stop applying at boot, set
`AUTO_APPLY=0`.

The loaded `.ko` is permanent and cannot be `rmmod`ed. Reboot to drop it from
memory, and disable or remove the module in KernelSU Manager so it does not load
again.

If the module fails to load twice in a row, the bootloop guard stops trying.
Delete `boot_attempts` in the module folder to let it try again after you have
fixed the cause.

## Build

The `.ko` has to be built against a kernel tree with the same GKI base, Clang and
CFI settings as the phone, and `vermagic` must match `uname -r`. The easy way is
the GitHub Actions workflow: run **Build (Samsung MT6789 / One UI 9 / Linux 6.12)**
with your phone's `uname -r` as `kernel_release`. It syncs the GKI
`common-android16-6.12` tree, configures it from `config/mt6789_6.12.69.config`
(the A07 unit's `/proc/config.gz`, used as the shared base), builds the module and
the `kopatch` tool, and uploads the flashable zip as an artifact.

Link-time CRCs come from `config/Module.symvers`, which is the `__versions` map
of a module that already loads on this device family, so the workflow skips the
30 to 50 minute `vmlinux` build and finishes in about 10 to 15 minutes. Those
values are only used by `modpost`; on the phone `kopatch` replaces them with the
CRCs of the running kernel anyway. If `modpost` reports an `undefined` symbol the
bundled map does not know, run the workflow with `refresh_symvers=true` to build
`vmlinux` and harvest a real map from that kernel tree.

To build by hand against your own tree:

```sh
make KDIR=~/OSS/common WORKSPACE=~/OSS
make check-clang KDIR=~/OSS/common WORKSPACE=~/OSS
```

`KDIR` must be a configured, prepared kernel tree, and `CONFIG_KALLSYMS_ALL=y` is
required. The zip is `ksu_module/` plus the built module renamed to
`oc_mt6789.ko`. More detail is in `ksu_module/README.md`, and the per-device test
data is in `PORT_NOTES_MT6789.md`.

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
