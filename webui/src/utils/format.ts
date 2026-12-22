import { GPU_MAX_KHZ, PRESETS } from "../config/constants";
import type { ConfigMap, PickerKind } from "../types";

export function getParam(name: string, text: string): string | null {
  const match = (text || "").match(new RegExp("^" + name + "=(\\S+)", "m"));
  return match ? match[1] : null;
}

export function parseIni(text: string): ConfigMap {
  const result: ConfigMap = {};
  (text || "").split("\n").forEach((line) => {
    const match = line.trim().match(/^([A-Z_]+)=(\S+)/);
    if (match) result[match[1]] = match[2];
  });
  return result;
}

export function errorText(err: unknown): string {
  if (err instanceof Error) return err.message;
  if (typeof err === "string") return err;
  return String(err);
}

export function fmtMv(raw: number | string): string {
  return (+raw / 100).toFixed(2);
}

export function fmtGpu(res: string | undefined): string {
  if (!res) return "no result yet";
  if (res.startsWith("OK")) {
    const match = res.match(/freq=(\d+).*volt=(\d+).*vsram=(\d+)/);
    if (match) {
      return `${(+match[1] / 1000).toFixed(0)} MHz · ${(+match[2] / 100).toFixed(2)} mV · vsram ${(+match[3] / 100).toFixed(2)} mV`;
    }
  }
  return res;
}

export function fmtCpu(res: string | undefined): string {
  if (!res) return "no result yet";
  const match = res.match(/little=(-?\d+)\S*\s+big=(-?\d+)/);
  if (res.startsWith("OK") && match) {
    return `little ${formatShortGHz(+match[1])} GHz · big ${formatShortGHz(+match[2])} GHz`;
  }
  return res;
}

export function formatShortGHz(khz: number): string {
  return (+khz / 1e6).toFixed(2).replace(/0$/, "").replace(/\.$/, "");
}

export function gkKhzFromInput(value: string): number {
  const mhz = parseInt(String(value || "").replace(/\D/g, ""), 10);
  return Number.isFinite(mhz) ? mhz * 1000 : 0;
}

export function sanitizeGpuInput(value: string): string {
  let v = String(value || "").replace(/\D/g, "").slice(0, 4);
  if (v !== "" && +v > GPU_MAX_KHZ / 1000) v = String(GPU_MAX_KHZ / 1000);
  return v;
}

export function gpuPresetLabel(khz: number): string {
  const match = PRESETS.gpu.find((option) => option.val === +khz);
  if (match) return match.label;
  const numeric = Number(khz);
  return Number.isFinite(numeric) && numeric > 0
    ? `${(Math.floor(numeric / 100000) / 10).toFixed(1)} GHz`
    : "Custom target";
}

export function cpuPresetLabel(kind: Exclude<PickerKind, "gpu">, khz: number): string {
  const list = PRESETS[kind];
  const match = list.find((option) => option.val === +khz);
  return (match || list[0]).label;
}

export function gpuHint(raw: number, extra: string): string {
  const n = Number(raw);
  return Number.isFinite(n) && n > 0
    ? `${fmtMv(n)} mV (${(n / 100000).toFixed(5)} V)` + (extra ? ` · ${extra}` : "")
    : "No auto voltage calculated yet.";
}

export function worstCaseGpuVolt(khz: number): number {
  return Math.min(100000, Math.ceil((90000 + (khz - 1100000) * 5000 / 100000) / 625) * 625);
}

export function pillFor(result: string | undefined): { text: string; className: string } {
  if (!result) return { text: "Not overclocked", className: "pill" };
  const ok = result.startsWith("OK");
  return {
    text: ok ? "applied" : "failed",
    className: "pill" + (ok ? " on" : " fail"),
  };
}
