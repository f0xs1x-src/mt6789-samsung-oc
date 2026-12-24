export interface ShellResult {
  e: number;
  o: string;
}

export interface ConfigMap {
  [key: string]: string | undefined;
}

export interface ParamState {
  gpu_oc_result: string;
  cpu_oc_result: string;
  gpu_target_khz: string;
  gpu_target_volt: string;
  cpu_little_target_khz: string;
  cpu_big_target_khz: string;
  cpu_volt_write_enable: string;
  cpu_volt_follow: string;
  live_gpu_max_khz: string;
  live_cpu_little_max_khz: string;
  live_cpu_big_max_khz: string;
}

export interface PresetOption {
  val: number;
  label: string;
  tag?: string;
}

export type PickerKind = "gpu" | "little" | "big";
export type OcClockDomain = "gpu" | "little" | "big";
export type OcClockStatus = "stock" | "stockPreset" | "failed" | "success";
export type ThemeMode = "light" | "dark" | "system";
export type AccentId = "teal" | "blue" | "purple" | "amber" | "rose";
export type ToastType = "info" | "ok" | "warn";
export type BusyKind = "apply" | "restore" | null;

export interface StatusDisplay {
  text: string;
  className: string;
}

export interface GpuAutoResult {
  volt: number | null;
  info: string;
}

