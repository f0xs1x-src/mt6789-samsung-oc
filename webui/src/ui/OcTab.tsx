import { OC_STATUS } from "../config/constants";
import { useStore } from "../hooks/useStore";
import {
  applyCpu,
  applyGpu,
  commitGpuInput,
  deviceStore,
  restoreCpu,
  restoreGpu,
  setGpuInput,
  toggleAutoCpu,
  toggleAutoGpu,
} from "../store/device";
import { openPicker, pickerStore } from "../store/picker";
import {
  cpuPresetLabel,
  fmtCpu,
  fmtGpu,
  getOcClockStatus,
  getOcCpuStatus,
  gkKhzFromInput,
  gpuPresetLabel,
} from "../utils/format";

function BusyContent() {
  return (
    <>
      <span class="btn-label">Applying.</span>
      <span class="btn-spinner" aria-hidden="true"></span>
    </>
  );
}

export function OcTab() {
  const state = useStore(deviceStore);
  const { kind } = useStore(pickerStore);
  const ready = state.ready;
  const gpuKhz = ready ? gkKhzFromInput(state.gpuInput) : 1100000;
  const gpuLabel = gpuPresetLabel(gpuKhz);
  const littleLabel = cpuPresetLabel("little", state.littleKhz);
  const bigLabel = cpuPresetLabel("big", state.bigKhz);
  const gpuLiveKhz = Number(state.params.live_gpu_max_khz) || 0;
  const littleLiveKhz = Number(state.params.live_cpu_little_max_khz) || 0;
  const bigLiveKhz = Number(state.params.live_cpu_big_max_khz) || 0;
  const gpuPill = ready
    ? OC_STATUS[getOcClockStatus("gpu", gpuLiveKhz, state.params.gpu_oc_result)]
    : { text: "-", className: "pill" };
  const cpuPill = ready
    ? OC_STATUS[getOcCpuStatus(littleLiveKhz, bigLiveKhz, state.params.cpu_oc_result)]
    : { text: "-", className: "pill" };
  const gpuReadout = ready ? fmtGpu(state.params.gpu_oc_result) : "reading.";
  const cpuReadout = ready ? fmtCpu(state.params.cpu_oc_result) : "reading.";

  return (
    <>
      <div class="card gpu">
        <div class="chead">
          <h2><span class="dot"></span> GPU Overclock</h2>
          <span class={gpuPill.className} id="gpuPill">{gpuPill.text}</span>
        </div>
        <div class="readout" id="gpuReadout">{gpuReadout}</div>

        <div class="switch-row">
          <span>Apply on boot</span>
          <button
            class="tg"
            id="autoGpu"
            role="switch"
            aria-checked={state.autoGpu ? "true" : "false"}
            onClick={() => { void toggleAutoGpu(); }}
          ></button>
        </div>

        <div class="row">
          <label>Validated presets</label>
          <button
            type="button"
            class={"picker-btn gpu-pick" + (kind === "gpu" ? " open" : "")}
            id="btnPickGpuPreset"
            data-value={String(gpuKhz)}
            onClick={() => openPicker("gpu")}
          >
            <span id="txtGpuPreset">{gpuLabel}</span>
            <svg viewBox="0 0 24 24"><path d="M7 10l5 5 5-5z" /></svg>
          </button>
        </div>

        <div class="row">
          <label for="gk">Target MHz</label>
          <input
            type="text"
            id="gk"
            inputMode="numeric"
            pattern="[0-9]*"
            maxLength={4}
            autoComplete="off"
            placeholder="1000 - 1650"
            value={state.gpuInput}
            onInput={(e) => {
              const el = e.currentTarget;
              el.value = setGpuInput(el.value);
            }}
            onChange={(e) => {
              const el = e.currentTarget;
              el.value = commitGpuInput(el.value);
            }}
          />
        </div>
        <div class="row">
          <label for="gv">Voltage raw</label>
          <input
            type="number"
            id="gv"
            readOnly
            step="625"
            min="50000"
            max="100000"
            value={state.gpuRaw ? String(state.gpuRaw) : ""}
          />
        </div>

        <div class="btns">
          <button
            class={"btn primary" + (state.gpuBusy === "apply" ? " busy" : "")}
            id="gpuApply"
            disabled={state.gpuBusy !== null}
            onClick={() => { void applyGpu(); }}
          >
            {state.gpuBusy === "apply" ? <BusyContent /> : "Apply GPU"}
          </button>
          <button
            class={"btn ghost" + (state.gpuBusy === "restore" ? " busy" : "")}
            id="gpuRestore"
            disabled={state.gpuBusy !== null}
            onClick={() => { void restoreGpu(); }}
          >
            {state.gpuBusy === "restore" ? <BusyContent /> : "Restore stock"}
          </button>
        </div>
      </div>

      <div class="card cpu">
        <div class="chead">
          <h2><span class="dot"></span> CPU Overclock</h2>
          <span class={cpuPill.className} id="cpuPill">{cpuPill.text}</span>
        </div>
        <div class="readout" id="cpuReadout">{cpuReadout}</div>

        <div class="switch-row">
          <span>Apply on boot</span>
          <button
            class="tg"
            id="autoCpu"
            role="switch"
            aria-checked={state.autoCpu ? "true" : "false"}
            onClick={() => { void toggleAutoCpu(); }}
          ></button>
        </div>

        <div class="row">
          <label>Little (100 MHz steps)</label>
          <button
            type="button"
            class={"picker-btn cpu-pick" + (kind === "little" ? " open" : "")}
            id="btnPickLittle"
            data-value={String(state.littleKhz)}
            onClick={() => openPicker("little")}
          >
            <span id="txtLittle">{littleLabel}</span>
            <svg viewBox="0 0 24 24"><path d="M7 10l5 5 5-5z" /></svg>
          </button>
        </div>
        <div class="row">
          <label>Big (100 MHz steps)</label>
          <button
            type="button"
            class={"picker-btn cpu-pick" + (kind === "big" ? " open" : "")}
            id="btnPickBig"
            data-value={String(state.bigKhz)}
            onClick={() => openPicker("big")}
          >
            <span id="txtBig">{bigLabel}</span>
            <svg viewBox="0 0 24 24"><path d="M7 10l5 5 5-5z" /></svg>
          </button>
        </div>

        <div class="hint">
          Little voltage is derived automatically and written once per 100 MHz step.
          2.5/2.6 GHz run but thermal/EEM policy drops the cluster to 1.9 GHz under sustained load.
          Big stays capped at 2.5 GHz.
        </div>

        <div class="btns">
          <button
            class={"btn primary" + (state.cpuBusy === "apply" ? " busy" : "")}
            id="cpuApply"
            disabled={state.cpuBusy !== null}
            onClick={() => { void applyCpu(); }}
          >
            {state.cpuBusy === "apply" ? <BusyContent /> : "Apply CPU"}
          </button>
          <button
            class={"btn ghost" + (state.cpuBusy === "restore" ? " busy" : "")}
            id="cpuRestore"
            disabled={state.cpuBusy !== null}
            onClick={() => { void restoreCpu(); }}
          >
            {state.cpuBusy === "restore" ? <BusyContent /> : "Restore stock"}
          </button>
        </div>
      </div>
    </>
  );
}
