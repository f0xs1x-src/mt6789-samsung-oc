import { runShell } from "../services/bridge";
import { resolveModDir } from "../services/device";
import { paths } from "../services/paths";
import { loadDevice, deviceStore } from "./device";
import { showToast } from "./toast";

export async function initApp(): Promise<void> {
  await resolveModDir();
  const probe = await runShell("echo ok");
  let live = probe.o.includes("ok");
  if (live) {
    const check = await runShell(`test -f '${paths.applyScript}' && echo found`);
    if (!check.o.includes("found")) {
      live = false;
      showToast("Module folder not found: " + paths.modDir, "warn");
    }
  }
  deviceStore.set({ live });
  await loadDevice();
}
