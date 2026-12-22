import { PARAMS_PATH } from "../config/constants";
import type { GpuAutoResult, ShellResult } from "../types";
import { fmtMv } from "../utils/format";
import { runShell } from "./bridge";
import { paths } from "./paths";

export async function runApplyJob(kind: "gpu" | "cpu", timeout = 90000): Promise<ShellResult> {
  const stamp = Date.now() + "_" + Math.floor(Math.random() * 100000);
  const base = `/data/local/tmp/oc_ui_${kind}_${stamp}`;
  const done = base + ".done";
  const log = base + ".log";
  const start = await runShell(
    `rm -f '${done}' '${log}'; (sh '${paths.applyScript}' '${kind}' >'${log}' 2>&1; echo $? >'${done}') </dev/null >/dev/null 2>&1 & echo STARTED`,
    5000
  );
  if (start.e !== 0 || !start.o.includes("STARTED")) {
    throw new Error("Could not start background OC process");
  }
  const started = Date.now();
  while (Date.now() - started < timeout) {
    await new Promise((resolve) => setTimeout(resolve, 500));
    const check = await runShell(`[ -f '${done}' ] && { printf 'DONE:'; cat '${done}'; } || echo RUNNING`, 4000);
    if (check.o.startsWith("DONE:")) {
      const code = parseInt(check.o.slice(5).trim(), 10);
      const result = await runShell(
        `cat ${PARAMS_PATH}/${kind}_oc_result 2>/dev/null; echo '@@LOG@@'; grep '^ERR' '${log}' 2>/dev/null | tail -n 1; rm -f '${done}' '${log}'`,
        5000
      );
      const parts = result.o.split("@@LOG@@");
      const e = Number.isFinite(code) ? code : 1;
      const errLine = (parts[1] || "").trim();
      return { e, o: e !== 0 && errLine ? errLine : (parts[0] || "").trim() };
    }
    if (check.e !== 0) throw new Error("Lost connection while checking OC progress");
  }
  throw new Error("OC process is still running; check status before applying again");
}

export function restoreOc(kind: "gpu" | "cpu"): Promise<ShellResult> {
  return runShell(`sh ${paths.restoreScript} ${kind} 2>/dev/null; cat ${PARAMS_PATH}/${kind}_oc_result`, 45000);
}

export async function gpuAutoVolt(khz: number): Promise<GpuAutoResult> {
  const r = await runShell(`sh ${paths.autoVoltScript} ${khz} explain 2>&1`);
  const lines = (r.o || "")
    .split("\n")
    .map((line) => line.trim())
    .filter(Boolean);
  const last = lines[lines.length - 1] || "";
  const v = /^\d+$/.test(last) ? parseInt(last, 10) : NaN;
  const explain = lines.find((line) => line.startsWith("explain:"));
  const metrics = explain && explain.match(/avs_margin=(-?\d+) base_1\.1GHz=(\d+) step_per_100MHz=(\d+)/);
  const source = explain && explain.match(/source=([a-z]+)/);
  const info = metrics
    ? `AVS margin ${fmtMv(metrics[1])} mV · base ${fmtMv(metrics[2])} mV · step ${fmtMv(metrics[3])} mV/100 MHz` +
      (source ? ` · ${source[1]} table` : "")
    : lines.find((line) => line.startsWith("ERR")) || "";
  return {
    volt: Number.isFinite(v) && v >= 50000 && v <= 100000 ? v : null,
    info,
  };
}
