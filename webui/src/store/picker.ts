import type { PickerKind } from "../types";
import { createStore } from "../utils/createStore";

export const pickerStore = createStore<{ kind: PickerKind | null }>({ kind: null });

export function openPicker(kind: PickerKind): void {
  pickerStore.set({ kind });
}

export function closePicker(): void {
  pickerStore.set({ kind: null });
}
