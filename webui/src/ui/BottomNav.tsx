import type { ElementRef } from "../hooks/usePager";

interface BottomNavProps {
  navRef: ElementRef<HTMLElement>;
  thumbRef: ElementRef<HTMLSpanElement>;
  activeTab: number;
  goToTab: (idx: number) => void;
}

export function BottomNav({ navRef, thumbRef, activeTab, goToTab }: BottomNavProps) {
  return (
    <nav class="navbar" aria-label="Navigation" ref={navRef}>
      <span class="nav-thumb" id="navThumb" aria-hidden="true" ref={thumbRef}></span>
      <button
        type="button"
        class={"nav-btn" + (activeTab === 0 ? " active" : "")}
        data-tab="tab-status"
        data-idx="0"
        onClick={() => goToTab(0)}
      >
        <svg viewBox="0 0 24 24">
          <path d="M3 13h8V3H3v10zm0 8h8v-6H3v6zm10 0h8V11h-8v10zm0-18v6h8V3h-8z" />
        </svg>
        <span class="nav-label">Home</span>
      </button>
      <button
        type="button"
        class={"nav-btn" + (activeTab === 1 ? " active" : "")}
        data-tab="tab-oc"
        data-idx="1"
        onClick={() => goToTab(1)}
      >
        <svg viewBox="0 0 24 24">
          <path d="M13 2.05v2.02c3.95.49 7 3.85 7 7.93 0 3.21-1.92 6-4.72 7.28L13 17v5l5-5h-3c3.31 0 6-2.69 6-6 0-4.97-4.03-9-9-9zM4.26 18.32l1.43-1.43C4.63 15.54 4 13.84 4 12c0-4.08 3.05-7.44 7-7.93V2.05C5.95 2.55 2 6.81 2 12c0 2.39.85 4.58 2.26 6.32zM11 7v5.41l3.29 3.29 1.42-1.42L13 11.59V7h-2z" />
        </svg>
        <span class="nav-label">OC</span>
      </button>
      <button
        type="button"
        class={"nav-btn" + (activeTab === 2 ? " active" : "")}
        data-tab="tab-settings"
        data-idx="2"
        onClick={() => goToTab(2)}
      >
        <svg viewBox="0 0 24 24">
          <path d="M19.14 12.94c.04-.31.06-.63.06-.94s-.02-.63-.06-.94l2.03-1.58a.49.49 0 0 0 .12-.61l-1.92-3.32a.49.49 0 0 0-.59-.22l-2.39.96a7.03 7.03 0 0 0-1.62-.94l-.36-2.54A.48.48 0 0 0 14 2h-4a.48.48 0 0 0-.48.41l-.36 2.54c-.59.24-1.13.57-1.62.94l-2.39-.96a.49.49 0 0 0-.59.22L2.74 8.87a.48.48 0 0 0 .12.61l2.03 1.58c-.04.31-.06.63-.06.94s.02.63.06.94l-2.03 1.58a.49.49 0 0 0-.12.61l1.92 3.32c.12.22.37.29.59.22l2.39-.96c.5.38 1.03.7 1.62.94l.36 2.54c.05.24.24.41.48.41h4c.24 0 .44-.17.48-.41l.36-2.54c.59-.24 1.13-.56 1.62-.94l2.39.96c.22.08.47 0 .59-.22l1.92-3.32a.49.49 0 0 0-.12-.61l-2.01-1.58zM12 15.6A3.6 3.6 0 1 1 12 8.4a3.6 3.6 0 0 1 0 7.2z" />
        </svg>
        <span class="nav-label">Settings</span>
      </button>
    </nav>
  );
}
