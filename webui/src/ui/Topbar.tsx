import { useStore } from "../hooks/useStore";
import { navStore, togglePower } from "../store/nav";
import { deviceStore } from "../store/device";

export function Topbar() {
  const state = useStore(deviceStore);
  const { powerOpen } = useStore(navStore);
  const devline = !state.ready
    ? "MT6789 · loading."
    : state.loaded
      ? "MT6789 · module loaded"
      : "MT6789 · module not loaded";

  return (
    <header class="topbar">
      <div class="topbar-title">
        <h1>OC MT6789</h1>
        <span id="devline">{devline}</span>
      </div>
      <button
        class="icon-btn"
        id="reboot"
        aria-label="Power menu"
        title="Power menu"
        aria-haspopup="menu"
        aria-expanded={powerOpen ? "true" : "false"}
        onClick={togglePower}
      >
        <svg width="21" height="21" viewBox="0 0 24 24" fill="currentColor">
          <path d="M13 3h-2v10h2V3zm4.83 2.17-1.42 1.42A6.92 6.92 0 0 1 19 12c0 3.87-3.13 7-7 7s-7-3.13-7-7c0-2.27 1.08-4.28 2.76-5.56L6.34 5.02A8.95 8.95 0 0 0 3 12a9 9 0 0 0 18 0c0-2.74-1.23-5.18-3.17-6.83z" />
        </svg>
      </button>
    </header>
  );
}
