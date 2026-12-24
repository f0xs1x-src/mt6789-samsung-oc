import { ACCENTS } from "../config/constants";
import { useStore } from "../hooks/useStore";
import { deviceStore } from "../store/device";
import { openModal } from "../store/modal";
import { applyAccent, applyTheme, themeStore } from "../store/theme";

export function SettingsTab() {
  const device = useStore(deviceStore);
  const { theme, accent } = useStore(themeStore);

  const openDocs = () => {
    openModal(
      "OC MT6789 Documentation",
      "GPU voltage is always automatic and follows your chip's AVS trim. The CPU little-cluster voltage is derived and written once per 100 MHz step (one-shot); there is no persistent voltage writer. A new clock is saved to the config only after it applied successfully."
    );
  };

  const openAbout = () => {
    const infoVer = device.ready ? "v" + device.version : "-";
    openModal(
      "About OC MT6789",
      `Module: oc_mt6789_g99 (${infoVer}). WebUI for GPU/CPU clock & voltage control on MediaTek MT6789 through KernelSU Manager.`
    );
  };

  const openCoffee = () => {
    openModal(
      "Buy Me a Coffee",
      "Thank you for using OC MT6789! You can add your own Saweria / BuyMeACoffee link in the #btnCoffee handler inside index.html."
    );
  };

  return (
    <>
      <div class="card">
        <div class="chead"><h2>Theme</h2></div>
        <div class="theme-cards" id="themeGroup" role="radiogroup" aria-label="Theme">
          {(["light", "system", "dark"] as const).map((item) => {
            const active = theme === item;
            return (
              <button
                type="button"
                role="radio"
                class={"theme-card" + (active ? " active" : "")}
                data-mode={item}
                aria-checked={active ? "true" : "false"}
                onClick={() => {
                  if (theme === item) return;
                  applyTheme(item);
                }}
              >
                <span class="theme-thumb" aria-hidden="true"><i></i><i></i><i></i></span>
                <span>{item === "system" ? "Auto" : item === "light" ? "Light" : "Dark"}</span>
                <span class="theme-radio" aria-hidden="true"></span>
              </button>
            );
          })}
        </div>
      </div>

      <div class="card">
        <div class="chead"><h2>Accent Color</h2></div>
        <div class="swatches" id="accentGroup">
          {ACCENTS.map((item) => {
            const active = accent === item.id;
            return (
              <button
                type="button"
                class={"swatch" + (active ? " active" : "")}
                data-accent={item.id}
                style={{ background: item.color }}
                aria-label={item.label}
                aria-pressed={active ? "true" : "false"}
                onClick={() => {
                  if (accent === item.id) return;
                  applyAccent(item.id);
                }}
              >
                <svg viewBox="0 0 24 24">
                  <path
                    fill="none"
                    stroke="currentColor"
                    stroke-width="3.2"
                    stroke-linecap="round"
                    stroke-linejoin="round"
                    d="M5.5 12.5l4.2 4.2 8.8-9.2"
                  />
                </svg>
              </button>
            );
          })}
        </div>
      </div>

      <div class="card">
        <div class="chead"><h2>More</h2></div>
        <div class="menu-list">
          <button type="button" class="menu-item" id="btnDocs" onClick={openDocs}>
            <div class="menu-icon">
              <svg width="20" height="20" viewBox="0 0 24 24">
                <path d="M14 2H6c-1.1 0-2 .9-2 2v16c0 1.1.9 2 2 2h12c1.1 0 2-.9 2-2V8l-6-6zm2 16H8v-2h8v2zm0-4H8v-2h8v2zm-3-5V3.5L18.5 9H13z" />
              </svg>
            </div>
            <div class="menu-text">
              <b>Documentation</b>
              <span>Usage guide & safe OC limits</span>
            </div>
          </button>

          <button type="button" class="menu-item" id="btnAbout" onClick={openAbout}>
            <div class="menu-icon">
              <svg width="20" height="20" viewBox="0 0 24 24">
                <path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm1 15h-2v-6h2v6zm0-8h-2V7h2v2z" />
              </svg>
            </div>
            <div class="menu-text">
              <b>About</b>
              <span>About the OC MT6789 module</span>
            </div>
          </button>

          <button type="button" class="menu-item coffee" id="btnCoffee" onClick={openCoffee}>
            <div class="menu-icon">
              <svg width="20" height="20" viewBox="0 0 24 24">
                <path d="M20 3H4v10c0 2.21 1.79 4 4 4h6c2.21 0 4-1.79 4-4v-3h2c1.1 0 2-.9 2-2V5c0-1.1-.9-2-2-2zm0 5h-2V5h2v3zM4 19h16v2H4z" />
              </svg>
            </div>
            <div class="menu-text">
              <b>Buy Me a Coffee</b>
              <span>Support the development of this module</span>
            </div>
          </button>
        </div>
      </div>
    </>
  );
}
