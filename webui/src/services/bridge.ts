import type { ShellResult } from "../types";

let callbackSeq = 0;

export function hasKsuExec(): boolean {
  return typeof window !== "undefined" && !!window.ksu && typeof window.ksu.exec === "function";
}

export function runShell(cmd: string, timeoutMs = 8000): Promise<ShellResult> {
  return new Promise((resolve) => {
    if (!hasKsuExec()) {
      resolve({ e: -1, o: "" });
      return;
    }
    let settled = false;
    let timer = 0;
    const cb = "__c" + callbackSeq++;
    const finish = (args: any[]) => {
      if (settled) return;
      settled = true;
      if (timer) window.clearTimeout(timer);
      try {
        delete window[cb];
      } catch {
      }
      let e = 0;
      let o = "";
      if (args.length === 1) {
        try {
          const parsed = typeof args[0] === "string" ? JSON.parse(args[0]) : args[0];
          e = +(parsed.errno ?? 0);
          o = parsed.stdout || "";
        } catch {
          o = String(args[0]);
        }
      } else {
        e = +args[0];
        o = args[1] || "";
      }
      resolve({ e, o });
    };
    window[cb] = (...args: any[]) => finish(args);
    timer = window.setTimeout(() => finish([-1, ""]), timeoutMs);
    try {
      window.ksu!.exec(cmd, "{}", cb);
    } catch {
      finish([-1, ""]);
    }
  });
}
