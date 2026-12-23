import { useStore } from "../hooks/useStore";
import { deviceStore, refreshStatus } from "../store/device";
import { formatShortGHz } from "../utils/format";
import { OC_CLOCK_TABLE } from "../config/constants";

type ClockStatus = { text: string; className: string };
function clockStatus(actual: number, stock: number, ocClocks: number[], result: string): ClockStatus {
  if (actual > 0 && ocClocks.includes(actual)) {
    if (actual === stock) return { text: "Stock preset", className: "pill" };
    return { text: "Success", className: "pill on" };
  }
  if (actual === stock && result && !result.startsWith("OK")) return { text: "Failed", className: "pill fail" };
  if (actual === stock) return { text: "Not overclocked", className: "pill" };
  if (result && !result.startsWith("OK")) return { text: "Failed", className: "pill fail" };
  if (result.startsWith("OK") && actual !== stock) return { text: "Failed", className: "pill fail" };
  return { text: "Not overclocked", className: "pill" };
}

export function StatusTab() {
  const state = useStore(deviceStore);
  const ready = state.ready;
  const params = state.params;
  const gpuKhz = Number(params.live_gpu_max_khz) || 0;
  const littleKhz = Number(params.live_cpu_little_max_khz) || 0;
  const bigKhz = Number(params.live_cpu_big_max_khz) || 0;

  const gpuStatus = ready
    ? clockStatus(gpuKhz, OC_CLOCK_TABLE.gpu.stock, [...OC_CLOCK_TABLE.gpu.overclock], params.gpu_oc_result)
    : { text: "-", className: "pill" };
  const littleStatus = ready
    ? clockStatus(littleKhz, OC_CLOCK_TABLE.cpu.little.stock, [...OC_CLOCK_TABLE.cpu.little.overclock], params.cpu_oc_result)
    : { text: "-", className: "pill" };
  const bigStatus = ready
    ? clockStatus(bigKhz, OC_CLOCK_TABLE.cpu.big.stock, [...OC_CLOCK_TABLE.cpu.big.overclock], params.cpu_oc_result)
    : { text: "-", className: "pill" };
  const cpuStatus: ClockStatus = littleStatus.text === "Success" || bigStatus.text === "Success"
    ? { text: "Success", className: "pill on" }
    : littleStatus.text === "Failed" || bigStatus.text === "Failed"
      ? { text: "Failed", className: "pill fail" }
      : littleStatus.text === "Stock preset" || bigStatus.text === "Stock preset"
        ? { text: "Stock preset", className: "pill" }
        : { text: "Not overclocked", className: "pill" };

  const heroEnv = ready ? (state.live ? "ROOT OK" : "NO ROOT") : "CHECKING";
  const heroVer = ready ? "v" + state.version : "v-";
  const heroState = ready ? (state.loaded ? "Module Active" : "Module Inactive") : "Loading module status.";
  const heroSub = ready
    ? state.loaded
      ? "Kernel module is ready to configure."
      : state.live
        ? "Make sure the kernel module is installed correctly."
        : "Root access unavailable. Grant root permission to this WebUI in KernelSU Manager."
    : "Reading sysfs parameters and MT6789 OC configuration.";
  const infoVer = ready ? "v" + state.version : "-";
  const infoRoot = ready ? (state.live ? "Granted" : "Denied") : "-";
  const infoBoot = ready ? `${state.autoGpu ? "ON" : "OFF"} / ${state.autoCpu ? "ON" : "OFF"}` : "-";
  const gpuStatVal = ready && gpuKhz ? `${(gpuKhz / 1000).toFixed(0)} MHz` : "-";
  const cpuStatVal = ready && littleKhz && bigKhz
    ? `${formatShortGHz(littleKhz)} / ${formatShortGHz(bigKhz)} GHz`
    : "-";

  return (
    <>
      <div class="card hero">
        <div class="hero-top">
          <span class="hero-badge" id="heroEnv">{heroEnv}</span>
          <span class="hero-badge" id="heroVer">{heroVer}</span>
        </div>
        <h2 id="heroState">{heroState}</h2>
        <p id="heroSub">{heroSub}</p>
        <div class={"reboot-banner" + (state.rebootRequired ? " show" : "")} id="rebootBanner">
          A reboot is required to run the latest kernel module build.
        </div>
      </div>
      <div class="stat-grid">
        <div class="stat-tile">
          <div class="stat-label"><span class="dot"></span> GPU Clock</div>
          <div class="stat-val" id="stGpuVal">{gpuStatVal}</div>
          <div class="stat-sub"><span class={gpuStatus.className}>{gpuStatus.text}</span></div>
        </div>
        <div class="stat-tile">
          <div class="stat-label"><span class="dot" style={{ background: "var(--cpu)" }}></span> CPU Cluster</div>
          <div class="stat-val" id="stCpuVal">{cpuStatVal}</div>
          <div class="stat-sub"><span class={cpuStatus.className}>{cpuStatus.text}</span></div>
        </div>
      </div>
      <div class="card">
        <div class="chead"><h2>Module Info</h2></div>
        <div class="info-row"><span class="k">Module Name</span><span class="v">oc_mt6789_g99</span></div>
        <div class="info-row"><span class="k">Version</span><span class="v" id="infoVer">{infoVer}</span></div>
        <div class="info-row"><span class="k">SoC Target</span><span class="v">MediaTek MT6789 (Helio G99)</span></div>
        <div class="info-row"><span class="k">Root Access</span><span class="v" id="infoRoot">{infoRoot}</span></div>
        <div class="info-row"><span class="k">Boot Auto GPU / CPU</span><span class="v" id="infoBoot">{infoBoot}</span></div>
      </div>
      <button class="btn ghost" id="refreshBtn" style={{ width: "100%" }}
        disabled={state.refreshBusy} onClick={() => { void refreshStatus(); }}>
        Refresh Status
      </button>
    </>
  );
}
