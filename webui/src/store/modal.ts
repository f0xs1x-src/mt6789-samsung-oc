import { createStore } from "../utils/createStore";

export const modalStore = createStore({
  open: false,
  title: "Title",
  body: "Body",
});

export function openModal(title: string, body: string): void {
  modalStore.set({ open: true, title, body });
}

export function closeModal(): void {
  modalStore.set({ open: false });
}
