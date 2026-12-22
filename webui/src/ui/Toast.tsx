import { useEffect, useRef } from "preact/hooks";
import { useStore } from "../hooks/useStore";
import { toastStore } from "../store/toast";

function ToastIcon({ type }: { type: string }) {
  if (type === "ok") {
    return (
      <svg width="15" height="15" viewBox="0 0 24 24">
        <path fill="none" stroke="currentColor" stroke-width="3.2" stroke-linecap="round" stroke-linejoin="round" d="M5.5 12.5l4.2 4.2 8.8-9.2" />
      </svg>
    );
  }
  if (type === "warn") {
    return (
      <svg width="15" height="15" viewBox="0 0 24 24">
        <path d="M1 21h22L12 2 1 21zm12-3h-2v-2h2v2zm0-4h-2v-4h2v4z" />
      </svg>
    );
  }
  return (
    <svg width="15" height="15" viewBox="0 0 24 24">
      <path d="M12 2C6.48 2 2 6.48 2 12s4.48 10 10 10 10-4.48 10-10S17.52 2 12 2zm1 15h-2v-6h2v6zm0-8h-2V7h2v2z" />
    </svg>
  );
}

export function Toast() {
  const toast = useStore(toastStore);
  const ref = useRef<HTMLDivElement>(null);
  const animRef = useRef<Animation | null>(null);
  const holdRef = useRef(0);
  const genRef = useRef(0);

  useEffect(() => {
    if (!toast.token) return;
    const t = ref.current;
    if (!t) return;
    const gen = ++genRef.current;
    window.clearTimeout(holdRef.current);
    if (animRef.current) {
      animRef.current.cancel();
      animRef.current = null;
    }

    const wasVisible = parseFloat(getComputedStyle(t).opacity) > 0.15;
    const inFrames: Keyframe[] = wasVisible
      ? [
          { opacity: 0.55, filter: "blur(6px)", transform: "translate3d(-50%, 6px, 0) scale(0.95)" },
          { opacity: 1, filter: "blur(0px)", transform: "translate3d(-50%, -2px, 0) scale(1.025)", offset: 0.55 },
          { opacity: 1, filter: "blur(0px)", transform: "translate3d(-50%, 0, 0) scale(1)" },
        ]
      : [
          { opacity: 0, filter: "blur(10px)", transform: "translate3d(-50%, 14px, 0) scale(0.94)" },
          { opacity: 1, filter: "blur(0px)", transform: "translate3d(-50%, 0, 0) scale(1)" },
        ];

    animRef.current = t.animate(inFrames, {
      duration: wasVisible ? 320 : 360,
      easing: "cubic-bezier(0.22, 1, 0.36, 1)",
      fill: "forwards",
    });

    holdRef.current = window.setTimeout(() => {
      if (gen !== genRef.current) return;
      if (animRef.current) {
        animRef.current.cancel();
        animRef.current = null;
      }
      animRef.current = t.animate(
        [
          { opacity: 1, filter: "blur(0px)", transform: "translate3d(-50%, 0, 0) scale(1)" },
          { opacity: 0, filter: "blur(10px)", transform: "translate3d(-50%, 14px, 0) scale(0.94)" },
        ],
        {
          duration: 380,
          easing: "cubic-bezier(0.22, 1, 0.36, 1)",
          fill: "forwards",
        }
      );
    }, 2100);
  }, [toast.token]);

  useEffect(() => {
    return () => {
      window.clearTimeout(holdRef.current);
      if (animRef.current) animRef.current.cancel();
    };
  }, []);

  return (
    <div
      ref={ref}
      id="toast"
      class={toast.type === "info" ? "" : toast.type}
      role="status"
      aria-live="polite"
    >
      <span class="t-ico" id="toastIco">
        <ToastIcon type={toast.type} />
      </span>
      <span id="toastMsg">{toast.message}</span>
    </div>
  );
}
