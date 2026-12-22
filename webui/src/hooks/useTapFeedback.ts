import { useEffect } from "preact/hooks";

export function useTapFeedback(): void {
  useEffect(() => {
    let releaseTimer = 0;
    let pressedButton: HTMLButtonElement | null = null;

    const release = () => {
      if (!pressedButton) return;
      const el = pressedButton;
      pressedButton = null;
      el.classList.remove("tap-pressed");
      el.classList.add("tap-release");
      window.setTimeout(() => el.classList.remove("tap-release"), 410);
    };

    const onPointerDown = (e: PointerEvent) => {
      const target = e.target as Element | null;
      const btn = target && typeof target.closest === "function"
        ? (target.closest("button") as HTMLButtonElement | null)
        : null;
      if (!btn || btn.disabled) return;
      window.clearTimeout(releaseTimer);
      if (pressedButton && pressedButton !== btn) release();
      pressedButton = btn;
      btn.classList.remove("tap-release");
      btn.classList.add("tap-pressed");
    };

    const onPointerRelease = () => {
      window.clearTimeout(releaseTimer);
      releaseTimer = window.setTimeout(release, 90);
    };

    document.addEventListener("pointerdown", onPointerDown, { passive: true });
    ["pointerup", "pointercancel", "pointerleave"].forEach((type) => {
      document.addEventListener(type, onPointerRelease, { passive: true });
    });
    window.addEventListener("blur", release);

    return () => {
      window.clearTimeout(releaseTimer);
      document.removeEventListener("pointerdown", onPointerDown);
      ["pointerup", "pointercancel", "pointerleave"].forEach((type) => {
        document.removeEventListener(type, onPointerRelease);
      });
      window.removeEventListener("blur", release);
    };
  }, []);
}
