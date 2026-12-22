import { MODULES_ROOT, MODULE_ID } from "../config/constants";

let modDir = `${MODULES_ROOT}/${MODULE_ID}`;

export const paths = {
  get modDir() {
    return modDir;
  },
  get moduleProp() {
    return `${modDir}/module.prop`;
  },
  get configProp() {
    return `${modDir}/config/config.prop`;
  },
  get applyScript() {
    return `${modDir}/scripts/apply_oc.sh`;
  },
  get restoreScript() {
    return `${modDir}/scripts/restore_oc.sh`;
  },
  get autoVoltScript() {
    return `${modDir}/scripts/gpu_auto_volt.sh`;
  },
  get rebootMarker() {
    return `${modDir}/state/reboot_required`;
  },
};

export function setModDir(dir: string): void {
  modDir = dir;
}
