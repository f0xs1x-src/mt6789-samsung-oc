import { useStore } from "../hooks/useStore";
import { deviceStore } from "../store/device";
import { formatShortGHz } from "../utils/format";

export function StatusTab() {
  const state = useStore(deviceStore);
  const ready = state.ready;
  const params = state.params;
  const gpuKhz = Number(params.live_gpu_max_khz) || 0;
  const littleKhz = Number(params.live_cpu_little_max_khz) || 0;
  const bigKhz = Number(params.live_cpu_big_max_khz) || 0;

  const heroEnv = ready ? (state.live ? "ROOT OK" : "NO ROOT") : "CHECKING";
  const heroState = ready ? (state.loaded ? "Module Active" : "Module Inactive") : "Loading module status.";
  const heroSub = ready
    ? state.loaded
      ? "Kernel module overclock_mt6789 is ready to configure."
      : state.live
        ? "Make sure the kernel module is installed correctly."
        : "Root access unavailable. Grant root permission to this WebUI in KernelSU Manager."
    : "Reading sysfs parameters and MT6789 OC configuration.";
  const infoVer = ready ? "v" + state.version : "-";
  const infoRoot = ready ? (state.live ? "Granted" : "Denied") : "-";
  const infoBoot = ready
    ? `${state.autoGpu ? "ON" : "OFF"} / ${state.autoCpu ? "ON" : "OFF"}`
    : "-";

  const gpuStatVal = ready && gpuKhz > 0 ? `${(gpuKhz / 1000).toFixed(0)} MHz` : "-";
  const cpuStatVal = ready && littleKhz > 0 && bigKhz > 0
    ? `${formatShortGHz(littleKhz)} / ${formatShortGHz(bigKhz)} GHz`
    : "-";

  return (
    <>
      <div class="card hero">
        <div class="hero-top">
          <span class="hero-badge" id="heroEnv">{heroEnv}</span>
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
        </div>
        <div class="stat-tile">
          <div class="stat-label"><span class="dot" style={{ background: "var(--cpu)" }}></span> CPU Cluster</div>
          <div class="stat-val" id="stCpuVal">{cpuStatVal}</div>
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

    </>
  );
}
