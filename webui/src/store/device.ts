import { GPU_MAX_KHZ, GPU_MIN_KHZ, PRESETS } from "../config/constants";
import { readModuleInfo, revertConfig, writeConfig } from "../services/device";
import { gpuAutoVolt, restoreOc, runApplyJob } from "../services/oc";
import type { BusyKind, ConfigMap, ParamState, PickerKind } from "../types";
import { createStore } from "../utils/createStore";
import {
  errorText,
  getParam,
  gkKhzFromInput,
  parseIni,
  sanitizeGpuInput,
  worstCaseGpuVolt,
} from "../utils/format";
import { showToast } from "./toast";

export interface DeviceState {
  live: boolean;
  ready: boolean;
  loaded: boolean;
  version: string;
  rebootRequired: boolean;
  params: ParamState;
  cfg: ConfigMap;
  gpuInput: string;
  gpuRaw: number;
  gpuExtra: string;
  gpuBusy: BusyKind;
  cpuBusy: BusyKind;
  refreshBusy: boolean;
  autoGpu: boolean;
  autoCpu: boolean;
  littleKhz: number;
  bigKhz: number;
}

const emptyParams: ParamState = {
  gpu_oc_result: "",
  cpu_oc_result: "",
  gpu_target_khz: "",
  gpu_target_volt: "",
  cpu_little_target_khz: "",
  cpu_big_target_khz: "",
  cpu_volt_write_enable: "",
  cpu_volt_follow: "",
  live_gpu_max_khz: "",
  live_cpu_little_max_khz: "",
  live_cpu_big_max_khz: "",
};

export const deviceStore = createStore<DeviceState>({
  live: false,
  ready: false,
  loaded: false,
  version: "",
  rebootRequired: false,
  params: emptyParams,
  cfg: {},
  gpuInput: "",
  gpuRaw: 0,
  gpuExtra: "",
  gpuBusy: null,
  cpuBusy: null,
  refreshBusy: false,
  autoGpu: false,
  autoCpu: false,
  littleKhz: 2100000,
  bigKhz: 2300000,
});

let gpuVoltSeq = 0;
let gpuDebounce = 0;
let lastGpuInfo = "";

function normalizePreset(kind: Exclude<PickerKind, "gpu">, value: unknown): number {
  const numeric = +value;
  const list = PRESETS[kind];
  const match = list.find((option) => option.val === numeric);
  return (match || list[0]).val;
}

export async function refreshGpuVolt(): Promise<void> {
  const seq = ++gpuVoltSeq;
  const khz = gkKhzFromInput(deviceStore.get().gpuInput);
  let volt: number | null = null;

  if (khz >= GPU_MIN_KHZ) {
    const result = await gpuAutoVolt(khz);
    if (seq !== gpuVoltSeq) return;
    lastGpuInfo = result.info;
    volt = result.volt;
  } else if (seq !== gpuVoltSeq) {
    return;
  }

  if (volt) {
    deviceStore.set({ gpuRaw: volt, gpuExtra: lastGpuInfo });
    return;
  }

  const wc = worstCaseGpuVolt(khz);
  const cfg = deviceStore.get().cfg;
  deviceStore.set({
    gpuRaw: Math.max(+cfg.GPU_TARGET_VOLT || 0, wc),
    gpuExtra: "worst-case fallback",
  });
  showToast(
    "Auto voltage failed" + (lastGpuInfo ? ": " + lastGpuInfo : "") + " - showing worst-case value",
    "warn"
  );
}

export async function loadDevice(): Promise<void> {
  const { prop, config, params, rebootRequired } = await readModuleInfo();
  const live = deviceStore.get().live;
  const cfg = parseIni(config);
  const version = getParam("version", prop) || "-";
  const loaded = Boolean(params.gpu_oc_result || params.cpu_oc_result);
  const autoGpu = (cfg.AUTO_GPU ?? "0") === "1";
  const autoCpu = (cfg.AUTO_CPU ?? "0") === "1";
  const gpuKhz = +cfg.GPU_TARGET_KHZ || +params.gpu_target_khz || 1100000;
  const gpuInput = String(Math.round(gpuKhz / 1000));
  const gpuRaw = Number(cfg.GPU_TARGET_VOLT || params.gpu_target_volt || 85000);
  const littleKhz = normalizePreset("little", cfg.CPU_LITTLE_TARGET_KHZ || params.cpu_little_target_khz || 2100000);
  const bigKhz = normalizePreset("big", cfg.CPU_BIG_TARGET_KHZ || params.cpu_big_target_khz || 2300000);

  deviceStore.set({
    live,
    ready: true,
    loaded,
    version,
    rebootRequired,
    params,
    cfg,
    gpuInput,
    gpuRaw,
    gpuExtra: "",
    autoGpu,
    autoCpu,
    littleKhz,
    bigKhz,
  });
  await refreshGpuVolt();
}

export async function refreshStatus(): Promise<void> {
  if (deviceStore.get().refreshBusy) return;
  deviceStore.set({ refreshBusy: true });
  try {
    await loadDevice();
    showToast("Status refreshed", "ok");
  } catch (err) {
    showToast("Refresh failed: " + errorText(err), "warn");
  } finally {
    deviceStore.set({ refreshBusy: false });
  }
}

export function setGpuInput(raw: string): string {
  const value = sanitizeGpuInput(raw);
  deviceStore.set({ gpuInput: value });
  window.clearTimeout(gpuDebounce);
  if (value.length === 4 && +value >= GPU_MIN_KHZ / 1000) {
    gpuDebounce = window.setTimeout(() => {
      void refreshGpuVolt();
    }, 250);
  }
  return value;
}

export function commitGpuInput(raw: string): string {
  let value = sanitizeGpuInput(raw);
  if (value !== "" && +value < GPU_MIN_KHZ / 1000) value = String(GPU_MIN_KHZ / 1000);
  deviceStore.set({ gpuInput: value });
  window.clearTimeout(gpuDebounce);
  void refreshGpuVolt();
  return value;
}

export async function selectGpuPreset(val: number, label: string): Promise<void> {
  deviceStore.set({ gpuInput: String(Math.round(val / 1000)) });
  showToast(`GPU preset ${label} selected`, "ok");
  await refreshGpuVolt();
}

export function selectCpuPreset(kind: Exclude<PickerKind, "gpu">, val: number, label: string): void {
  if (kind === "little") deviceStore.set({ littleKhz: normalizePreset("little", val) });
  else deviceStore.set({ bigKhz: normalizePreset("big", val) });
  showToast(`${kind === "little" ? "Little" : "Big"} set to ${label}`, "ok");
}

export async function toggleAutoGpu(): Promise<void> {
  const state = deviceStore.get();
  const on = !state.autoGpu;
  deviceStore.set({ autoGpu: on, cfg: { ...state.cfg, AUTO_GPU: on ? "1" : "0" } });
  showToast(on ? "GPU auto boot enabled" : "GPU auto boot disabled", "info");
  await writeConfig({ AUTO_GPU: on ? 1 : 0 });
}

export async function toggleAutoCpu(): Promise<void> {
  const state = deviceStore.get();
  const on = !state.autoCpu;
  deviceStore.set({ autoCpu: on, cfg: { ...state.cfg, AUTO_CPU: on ? "1" : "0" } });
  showToast(on ? "CPU auto boot enabled" : "CPU auto boot disabled", "info");
  await writeConfig({ AUTO_CPU: on ? 1 : 0 });
}

async function runBusy(
  kind: "gpu" | "cpu",
  action: "apply" | "restore",
  startup: string,
  fn: () => Promise<void>
): Promise<void> {
  if (kind === "gpu" && deviceStore.get().gpuBusy) return;
  if (kind === "cpu" && deviceStore.get().cpuBusy) return;

  if (kind === "gpu") deviceStore.set({ gpuBusy: action });
  else deviceStore.set({ cpuBusy: action });
  showToast(startup, "info");
  try {
    await fn();
  } catch (err) {
    showToast("Failed: " + errorText(err), "warn");
  } finally {
    if (kind === "gpu") deviceStore.set({ gpuBusy: null });
    else deviceStore.set({ cpuBusy: null });
  }
}

export async function applyGpu(): Promise<void> {
  if (!deviceStore.get().live) {
    showToast("Root access unavailable", "warn");
    return;
  }
  await runBusy("gpu", "apply", "Applying GPU.", async () => {
    const state = deviceStore.get();
    const khz = gkKhzFromInput(state.gpuInput);
    if (!khz || khz < GPU_MIN_KHZ || khz > GPU_MAX_KHZ) {
      showToast("Target must be between 1000 and 1650 MHz", "warn");
      return;
    }
    deviceStore.set({ gpuInput: String(Math.round(khz / 1000)) });
    const result = await gpuAutoVolt(khz);
    if (!result.volt) {
      showToast("Auto voltage unavailable", "warn");
      return;
    }
    deviceStore.set({ gpuRaw: result.volt, gpuExtra: result.info });
    const prev = {
      GPU_TARGET_KHZ: state.cfg.GPU_TARGET_KHZ,
      GPU_VOLT_AUTO: state.cfg.GPU_VOLT_AUTO,
      GPU_TARGET_VOLT: state.cfg.GPU_TARGET_VOLT,
      GPU_TARGET_VSRAM: state.cfg.GPU_TARGET_VSRAM,
    };
    await writeConfig({
      GPU_TARGET_KHZ: khz,
      GPU_VOLT_AUTO: 1,
      GPU_TARGET_VOLT: result.volt,
      GPU_TARGET_VSRAM: 0,
    });
    const response = await runApplyJob("gpu");
    if (response.e !== 0 || !response.o.startsWith("OK")) {
      await revertConfig(prev);
      throw new Error(response.o || "GPU OC failed");
    }
    showToast(response.o || "GPU OC applied", "ok");
    await loadDevice();
  });
}

export async function restoreGpu(): Promise<void> {
  if (!deviceStore.get().live) {
    showToast("Root access unavailable", "warn");
    return;
  }
  await runBusy("gpu", "restore", "Restoring GPU.", async () => {
    const response = await restoreOc("gpu");
    showToast(response.o.trim() || "GPU restored to stock", "ok");
    await loadDevice();
  });
}

export async function applyCpu(): Promise<void> {
  if (!deviceStore.get().live) {
    showToast("Root access unavailable", "warn");
    return;
  }
  await runBusy("cpu", "apply", "Applying CPU.", async () => {
    const state = deviceStore.get();
    const ll = state.littleKhz || 0;
    const bb = state.bigKhz || 0;
    const prev = {
      CPU_LITTLE_TARGET_KHZ: state.cfg.CPU_LITTLE_TARGET_KHZ,
      CPU_BIG_TARGET_KHZ: state.cfg.CPU_BIG_TARGET_KHZ,
    };
    await writeConfig({
      CPU_LITTLE_TARGET_KHZ: ll,
      CPU_BIG_TARGET_KHZ: bb,
      CPU_VOLT_AUTO: 1,
      CPU_VOLT_WRITE_ENABLE: 0,
    });
    const response = await runApplyJob("cpu");
    if (response.e !== 0 || !response.o.startsWith("OK")) {
      await revertConfig(prev);
      throw new Error(response.o || "CPU OC failed");
    }
    showToast(response.o || "CPU OC applied", "ok");
    await loadDevice();
  });
}

export async function restoreCpu(): Promise<void> {
  if (!deviceStore.get().live) {
    showToast("Root access unavailable", "warn");
    return;
  }
  await runBusy("cpu", "restore", "Restoring CPU.", async () => {
    const response = await restoreOc("cpu");
    showToast(response.o.trim() || "CPU restored to stock", "ok");
    await loadDevice();
  });
}
