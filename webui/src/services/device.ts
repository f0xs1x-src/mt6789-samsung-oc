import { MODULES_ROOT, MODULE_ID, PARAMS_PATH } from "../config/constants";
import type { ParamState, ShellResult } from "../types";
import { sleep } from "../utils/async";
import { hasKsuExec, runShell } from "./bridge";
import { paths, setModDir } from "./paths";

export async function resolveModDir(): Promise<void> {
  for (let i = 0; i < 25 && !hasKsuExec(); i++) await sleep(200);
  if (!hasKsuExec()) return;
  try {
    if (window.ksu && typeof window.ksu.moduleInfo === "function") {
      const info = JSON.parse(window.ksu.moduleInfo());
      if (info && typeof info.moduleDir === "string" && /^\/[A-Za-z0-9_\/.-]+$/.test(info.moduleDir)) {
        setModDir(info.moduleDir);
        return;
      }
    }
  } catch {
    return;
  }
  const res = await runShell(
    `for d in ${MODULES_ROOT}/${MODULE_ID} ${MODULES_ROOT}/*; do [ -f "$d/scripts/apply_oc.sh" ] && { echo "$d"; break; }; done`,
    4000
  );
  const dir = (res.o || "").trim().split("\n")[0];
  if (dir && dir.startsWith(`${MODULES_ROOT}/`)) setModDir(dir);
}

export async function readParams(): Promise<ParamState> {
  const names: (keyof ParamState)[] = [
    "gpu_oc_result",
    "cpu_oc_result",
    "gpu_target_khz",
    "gpu_target_volt",
    "cpu_little_target_khz",
    "cpu_big_target_khz",
    "cpu_volt_write_enable",
    "cpu_volt_follow",
    "live_gpu_max_khz",
    "live_cpu_little_max_khz",
    "live_cpu_big_max_khz",
  ];
  const moduleNames = names.slice(0, 8);
  const r = await runShell(
    moduleNames.map((x) => `echo ${x}=$(cat ${PARAMS_PATH}/${x} 2>/dev/null)`).join("; ") +
      `; gl=$(sed -n 's/.*freq: *\\([0-9][0-9]*\\).*/\\1/p' /proc/gpufreqv2/gpu_working_opp_table 2>/dev/null | head -n 1)` +
      `; [ -n "$gl" ] || gl=$(sed -n 's/.*freq: *\\([0-9][0-9]*\\).*/\\1/p' /proc/gpufreqv2/gpu_opp_table 2>/dev/null | head -n 1)` +
      `; [ -n "$gl" ] || gl=$(sed -n '2s/^\\[[^]]*\\][^0-9]*\\([0-9][0-9]*\\).*/\\1/p' ${PARAMS_PATH}/gpu_opp_table 2>/dev/null | head -n 1)` +
      `; lr=$(cat ${PARAMS_PATH}/cpu_little_rep_cpu 2>/dev/null); case "$lr" in ''|*[!0-9]*) lr=0 ;; esac` +
      `; br=$(cat ${PARAMS_PATH}/cpu_big_rep_cpu 2>/dev/null); case "$br" in ''|*[!0-9]*) br=6 ;; esac` +
      `; lmax=$(cat /sys/devices/system/cpu/cpu$lr/cpufreq/cpuinfo_max_freq 2>/dev/null); [ -n "$lmax" ] || lmax=$(cat /sys/devices/system/cpu/cpu$lr/cpufreq/scaling_max_freq 2>/dev/null)` +
      `; bmax=$(cat /sys/devices/system/cpu/cpu$br/cpufreq/cpuinfo_max_freq 2>/dev/null); [ -n "$bmax" ] || bmax=$(cat /sys/devices/system/cpu/cpu$br/cpufreq/scaling_max_freq 2>/dev/null)` +
      `; echo live_gpu_max_khz=$gl; echo live_cpu_little_max_khz=$lmax; echo live_cpu_big_max_khz=$bmax`
  );
  const result = {} as ParamState;
  names.forEach((x) => {
    const match = r.o.match(new RegExp("^" + x + "=(.*)$", "m"));
    result[x] = match ? match[1].trim() : "";
  });
  return result;
}

export async function readModuleInfo(): Promise<{
  prop: string;
  config: string;
  params: ParamState;
  rebootRequired: boolean;
}> {
  const [prop, config, params, reboot] = await Promise.all([
    runShell(`cat ${paths.moduleProp}`),
    runShell(`cat ${paths.configProp}`),
    readParams(),
    runShell(`cat ${paths.rebootMarker} 2>/dev/null`),
  ]);
  return {
    prop: prop.o,
    config: config.o,
    params,
    rebootRequired: Boolean(reboot.o.trim()),
  };
}

export function writeConfig(pairs: Record<string, string | number>): Promise<ShellResult> {
  const cmd = Object.entries(pairs)
    .map(
      ([key, value]) =>
        `grep -q "^${key}=" ${paths.configProp} && sed -i "s/^${key}=.*/${key}=${value}/" ${paths.configProp} || echo "${key}=${value}" >> ${paths.configProp}`
    )
    .join("; ");
  return runShell(cmd);
}

export function revertConfig(prev: Record<string, string | number | undefined>): Promise<ShellResult | void> {
  const ok: Record<string, string | number> = {};
  Object.entries(prev).forEach(([key, value]) => {
    if (/^\d+$/.test(String(value))) ok[key] = value as string | number;
  });
  return Object.keys(ok).length ? writeConfig(ok) : Promise.resolve();
}
