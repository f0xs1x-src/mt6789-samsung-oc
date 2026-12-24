import type { AccentId, OcClockStatus, PickerKind, PresetOption, StatusDisplay, ThemeMode } from "../types";

export const MODULE_ID = "oc_mt6789_g99";
export const MODULES_ROOT = "/data/adb/modules";
export const PARAMS_PATH = "/sys/module/overclock_mt6789/parameters";
export const TAB_ORDER = ["tab-status", "tab-oc", "tab-settings"] as const;

export const GPU_MIN_KHZ = 1000000;
export const GPU_MAX_KHZ = 1650000;
export const TOAST_MS = 2100;
export const THEME_KEY = "oc_theme";
export const ACCENT_KEY = "oc_accent";

export const THEMES: ThemeMode[] = ["light", "dark", "system"];

export const OC_CLOCK_TABLE = {
  gpu: {
    stock: 1003000,
    overclock: [1100000, 1200000, 1300000, 1400000, 1500000, 1600000, 1650000],
  },
  little: {
    stock: 2000000,
    overclock: [2100000, 2200000, 2300000, 2400000, 2500000, 2600000],
  },
  big: {
    stock: 2200000,
    overclock: [2300000, 2400000, 2500000],
  },
} as const;

export const OC_STATUS = {
  stock: { text: "Not overclocked", className: "pill" },
  stockPreset: { text: "Stock preset", className: "pill" },
  failed: { text: "Failed", className: "pill fail" },
  success: { text: "Success", className: "pill on" },
} as const satisfies Record<OcClockStatus, StatusDisplay>;

export const ACCENTS: { id: AccentId; color: string; label: string }[] = [
  { id: "teal", color: "#2A9D8F", label: "Teal" },
  { id: "blue", color: "#3B82F6", label: "Blue" },
  { id: "purple", color: "#8B5CF6", label: "Purple" },
  { id: "amber", color: "#E09132", label: "Amber" },
  { id: "rose", color: "#E11D48", label: "Rose" },
];

export const PRESETS: Record<PickerKind, PresetOption[]> = {
  gpu: [
    { val: 1100000, label: "1.1 GHz" },
    { val: 1200000, label: "1.2 GHz" },
    { val: 1300000, label: "1.3 GHz" },
    { val: 1400000, label: "1.4 GHz" },
    { val: 1500000, label: "1.5 GHz" },
    { val: 1600000, label: "1.6 GHz" },
    { val: 1650000, label: "1.65 GHz", tag: "max" },
  ],
  little: [
    { val: 2000000, label: "2.0 GHz", tag: "stock" },
    { val: 2100000, label: "2.1 GHz" },
    { val: 2200000, label: "2.2 GHz" },
    { val: 2300000, label: "2.3 GHz" },
    { val: 2400000, label: "2.4 GHz" },
    { val: 2500000, label: "2.5 GHz", tag: "burst" },
    { val: 2600000, label: "2.6 GHz", tag: "burst" },
  ],
  big: [
    { val: 2200000, label: "2.2 GHz", tag: "stock" },
    { val: 2300000, label: "2.3 GHz" },
    { val: 2400000, label: "2.4 GHz" },
    { val: 2500000, label: "2.5 GHz" },
  ],
};
