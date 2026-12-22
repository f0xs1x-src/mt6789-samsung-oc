import type { ToastType } from "../types";
import { createStore } from "../utils/createStore";

export const toastStore = createStore<{ message: string; type: ToastType; token: number }>({
  message: "",
  type: "info",
  token: 0,
});

export function showToast(message: string, type: ToastType = "info"): void {
  toastStore.set({
    message,
    type,
    token: toastStore.get().token + 1,
  });
}
