import { ACCENTS, ACCENT_KEY, THEMES, THEME_KEY } from "../config/constants";
import type { AccentId, ThemeMode } from "../types";
import { createStore } from "../utils/createStore";
import { lsGet, lsSet } from "../utils/storage";

export const themeStore = createStore<{ theme: ThemeMode; accent: AccentId }>({
  theme: "system",
  accent: "teal",
});

function syncRoot(theme: ThemeMode, accent: AccentId): void {
  const root = document.documentElement;
  root.dataset.theme = theme;
  root.dataset.accent = accent;
}

export function applyTheme(theme: ThemeMode): void {
  const { accent } = themeStore.get();
  themeStore.set({ theme });
  syncRoot(theme, accent);
  lsSet(THEME_KEY, theme);
}

export function applyAccent(accent: AccentId): void {
  const { theme } = themeStore.get();
  themeStore.set({ accent });
  syncRoot(theme, accent);
  lsSet(ACCENT_KEY, accent);
}

export function initTheme(): void {
  const savedTheme = lsGet(THEME_KEY) || "system";
  const savedAccent = lsGet(ACCENT_KEY) || "teal";
  const theme = (THEMES as string[]).includes(savedTheme) ? (savedTheme as ThemeMode) : "system";
  const accent = ACCENTS.some((item) => item.id === savedAccent) ? (savedAccent as AccentId) : "teal";
  themeStore.set({ theme, accent });
  syncRoot(theme, accent);
}
