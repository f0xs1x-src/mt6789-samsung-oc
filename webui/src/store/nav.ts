import { createStore } from "../utils/createStore";

export const navStore = createStore({ tab: 0, powerOpen: false });

export function setTab(tab: number): void {
  navStore.set({ tab });
}

export function togglePower(): void {
  navStore.set({ powerOpen: !navStore.get().powerOpen });
}

export function closePower(): void {
  navStore.set({ powerOpen: false });
}
